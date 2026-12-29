# =============================================================================
# treeinput.jl — load tree records into the stand (INTREE)
#
# Ported from: base/intree.f  (the record→array assignment + per-tree fixups).
#
# Reads the `.tre` data (via the current tree FORMAT), resolves each species code
# to an index, and fills the `TreeList` columns, applying the same per-record
# fixups FVS does: crown-class code → percent, birth-age flag, and the subplot
# index (IPVEC) used later for per-plot expansion.
#
# Also ported here: site-tree detection / off-plot site-tree drop (intree.f:218-285), the DATASCRN/TREEDATA DBH-species
# screen (LDELTR, intree.f:476-490). The DBS read path (dbstreesin.f) builds the same TreeRecords in io/fia_database.jl.
# =============================================================================

# FIA Arceuthobium (dwarf mistletoe) damage-agent codes (mistoe/misdam.f). Used to seed the
# per-tree DMR at input; the value read here is only consumed by the CentralRockies DM model.
const _DM_FIA_CODES = (23005,23006,23007,23008,23009,23010,23011,23012,23013,23014,23015,
    23016,23017,23021,23023,23024)

"""
    load_trees!(state, trepath; kr, inline, irdplv) -> Int

Read tree records from `trepath` using `state.control.tree_format`, appending them
to `state.trees`. Returns the number of trees loaded. Mirrors intree.f. With the keyword reader `kr` the file is read from
where the unit ISTDAT stands (`unit_reader`); `inline`: without a file (or with ISTDAT = the keyword file) the records follow the
keyword. `irdplv` = INTREE's IRDPLV: > 0 ⇒ the records' plot site fields (`TreeRecord.plot_vars`) are read.
"""
function load_trees!(s::StandState, trepath::AbstractString; kr = nothing, inline::Bool = kr !== nothing, irdplv::Integer = 0)
    # Source the records from the modern self-describing `.csv` when one sits beside
    # the `.tre` (named columns → no TREEFMT needed), else parse the fixed-column `.tre`
    # with the current TREEFMT. Both yield the same `Vector{TreeRecord}`.
    csvpath = first(splitext(trepath)) * ".csv"
    local records::Vector{TreeRecord}
    if isfile(csvpath)
        records = read_trees_csv(csvpath)
    else
        path = isfile(trepath) ? trepath :
               (isfile(uppercase(trepath)) ? uppercase(trepath) : trepath)
        fields = parse_tree_format(s.control.tree_format)
        isempty(fields) && !inline && return _dbg_no_trees(s, irdplv)
        dbg_any(s) && (dbg_saved(s)[:istdat] = kr === nothing ? 2 : Int(kr.istdat); dbg_saved(s)[:intree_stars] = [0])
        # Line source: the external `.tre` file if present, else INLINE records that follow
        # TREEDATA in the .key itself (initre.f: TREEDATA with no separate file ⇒ records embedded
        # in the keyword stream, read until -999). `kr` is the keyword reader; consuming its `io`
        # here advances it past the records + terminator so the outer keyword loop resumes correctly.
        lines = if isfile(path) && !(inline && kr.istdat == kr.iread)
            kr === nothing ? eachline(path) : _unit_lines(unit_reader(kr, kr.istdat, path))
        elseif inline
            ls = String[]
            while !eof(kr.io)
                pos = position(kr.io)
                l = readline(kr.io)
                occursin("-999", l) && break
                # intree.f:181-184 ends inline tree data on -999/EOF only, so a well-formed block
                # always carries -999. But a malformed block that omits it (e.g. an empty TREEDATA
                # followed straight by keywords) would otherwise swallow the following ECHOSUM/PROCESS/
                # STOP as garbage records (species-90, DBH-0 phantoms → a NaN crash in crown_ratio).
                # A valid tree record begins with a numeric tree id (col 1 is I-format); an FVS keyword
                # begins with a letter. Stop at the next keyword WITHOUT consuming it — leave it for the
                # keyword loop, matching live's net behavior (empty stand + keywords still processed).
                st = lstrip(l)
                if !isempty(st) && isletter(first(st))
                    seek(kr.io, pos)
                    break
                end
                push!(ls, l)
            end
            ls
        else
            return _dbg_no_trees(s, irdplv)
        end
        isempty(fields) && return 0                                     # a blank TREEFMT: the records up to -999 are gone all the same
        records = TreeRecord[]
        for line in lines
            startswith(line, '*') && (dbg_any(s) && (dbg_saved(s)[:intree_stars][end] += 1); continue)                        # intree.f:180 RECORD(1:1); a blank record is read like any other
            occursin("-999", line) && break
            rec = parse_tree_record(fields, line)
            rec === nothing && break
            push!(records, rec); dbg_any(s) && push!(dbg_saved(s)[:intree_stars], 0)
        end
    end

    # BC and ON (metric variants) `.tre` DBH/DG are cm, HT/HTG are m — convert to US units on
    # input (metric/base/intree.f:302-306). US-FIA DB ingest stays imperial (metric defaults false).
    return ingest_tree_records!(s, records; metric = s.variant isa BritishColumbia ||
                                                     s.variant isa Ontario, irdplv = irdplv)
end

"INTREE without a readable data set: only its DEBUG text."
function _dbg_no_trees(s::StandState, irdplv::Integer)::Int
    dbg_any(s) && (dbg_intree_open!(s, irdplv, false); dbg_intree_last!(s, false, false, 0); dbg_intree_leave!(s, 0, 0, false, false))
    return 0
end

# The rest of a unit, one READ at a time: the reader stops at the -999 record, and the unit stays just after it.
_unit_lines(next!) = Iterators.takewhile(!isnothing, (next!() for _ in Iterators.countfrom()))

"OP: a tree code without a crosswalk target overwrites ITYPE with the code format (`spctrn_no_target`); the last one stays."
@inline function spctrn_itype!(s::StandState, code, idx::Integer, fmt::Integer)
    s.variant isa Olympic && idx == other_species(s.variant) || return nothing
    spctrn_no_target(isempty(strip(code)) ? "OT" : code, s.variant, s.species, s.coef) && (s.plot.spctrn_itype = Int32(fmt))
    return nothing
end

"""
    ingest_tree_records!(s, records; metric, db, irdplv, org) -> Int

Assign a `Vector{TreeRecord}` into the stand's `TreeList`, applying the intree.f
per-record fixups (subplot/IPVEC numbering, dead-tree partition, species resolution,
crown/defect/topkill/birth-age). Shared by the `.tre`/`.csv` file loader and the DBS
database-input path (`fia_database.jl`) so both produce byte-identical tree state.
`irdplv` > 0 (IRDPLV) hands each new plot's site fields to ESPLT1; `org` = vorganon/org_intree.f (no plot fold, NPNVRS=1), `rows` the
record numbers of `records` in that file and the number of all, as the screen drops trees before they come here.
Returns the number of live trees appended.
"""
function ingest_tree_records!(s::StandState, records::Vector{TreeRecord}; metric::Bool = false, db::Bool = false,
                              irdplv::Integer = 0, org::Bool = false, rows::Vector{Int} = Int[])
    t = s.trees
    p = s.plot
    # intree.f:103 / :327-328: a second read of the stand starts after the points of the first and matches only its own
    npt0 = Int(s.control.lstknt)
    npnvrs = irdplv > 0 ? 5 : 1   # intree.f:113-114
    plot_ids = Int32[]            # unique record plot numbers of this read (IPVEC(LSTKNT:IPTKNT))
    dead = Tuple{Any,Int32,Int32,Int32,Bool,Int32,Bool}[]  # (record, species idx, subplot, input seq, dub01, DECAYCD, first) for dead trees
    n0 = t.n
    live_seq = Int32[]; seqc = Int32(0)   # intree read order of the KEPT records (see Calibration.input_seq)
    tail = Int8(-1)               # LBIRTH left in slot IREC1+1 by the records after the last live one (Control.intree_tail)

    # (ICR, HT, HTG, DBH) left in that slot: a rejected record's own values, 0 after a dead one (intree.f:591-610)
    slot = nothing
    function reject!(rec; site = false)
        icr = rec.crown_pct
        (site || icr <= 0) || (icr = icr < 10 ? icr * Int32(10) - Int32(5) : min(icr, Int32(99)))   # label 34
        d, h, hg = rec.dbh, rec.height, rec.ht_growth
        (metric && !site) && (d *= 0.3937f0; h *= 3.28084f0; hg *= 3.28084f0)
        (!site && rec.mort_code != 8 && h > 0f0 && h < 4.5f0 && d == 0f0) && (d = 0.1f0)
        return (Int32(icr), h, hg, d, Int32(rec.cut_code))
    end

    # intree.f:149-161: the DECAYCD correction follows DBSTREESIN, which for a tree FILE returns at once (dbstreesin.f:38-41)
    # leaving ITH = the PREVIOUS record's history (a SAVEd local, 0 before the first read of the run) and DECAYCD(I) = the
    # fresh slot's 0; the file READ that follows does not read DECAYCD (intree.f:189 commented out). So a file record's
    # DECAYCD is 3 exactly when the record read before it was dead (ITH > 5), else 0; a database record is corrected on its
    # own ITH. The first record of a later stand sees the previous stand's last ITH — applied by carry_intree_commons!.
    prev_ith = Int32(0); first = true
    fvb = s.control.fvb; fvb.first_slot = 0
    # intree.f:128-138 / :344-345: before each read (label 10, reached at entry and after every STORED live or dead record —
    # the GO TO 30 skips of nonstockable/screened records bypass it) the live slots IREC1 and the dead slots MAXTP1−IREC2 must
    # leave room for one more (IREC1+1 < IREC2), and a new plot must not be the (MAXPLT+1)th; else ERRGRO(.FALSE.,13) with
    # IRECRD records read and PLOT COUNT LSTKNT=IPTKNT. Fatal ⇒ the run stops (MEASURED FVSsn_up: 3000 live records ⇒
    # "NUMBER READ =  3000; PLOT COUNT =  1" though the file ends there; 2999 run; 501 one-tree plots ⇒ "501; …=501").
    maxtre = variant_maxtre(s.variant); ndead0 = Int(t.ndead); irecrd = Int(s.control.irecrd); irec0 = irecrd
    # intree.f:328-338 IPTINV=1: every plot folds onto the first one met, whose IPVEC becomes 1 when a second id appears (ESPLT1
    # has the first id by then); metric/base/intree.f:325 reads every id as 1.
    fold1 = !org && s.control.iptinv_set && p.points_inv == 1
    room() = t.n + length(dead) + ndead0 < maxtre
    noted = String[]; iscrn = 0                                 # INTREE's notes on the main report (io/echo_base.jl)
    dbg_any(s) && dbg_intree_open!(s, irdplv, org); tr = dbg_any(s) && dbg(s, org ? "ORG_INTREE" : "INTREE", 0)
    room() || (errgro_fatal!(s, 13; irecrd = irecrd, irec1 = Int(s.control.lstknt)); return 0)   # MORDAT re-entry
    # a second read of the stand (TREEDATA twice): the dead records of the first wait at the end of the list, as in IREC2..MAXTRE
    seq0 = s.calib.input_seq; hold = 0
    if ndead0 > 0 && !isempty(records)
        hold = length(t.dbh) - ndead0
        for k in ndead0:-1:1; move_dead_record!(t, hold + k, n0 + k); end
    end
    for (krec, rec) in enumerate(records)
        irecrd = org ? irec0 + rows[krec] : irecrd + 1; s.control.irecrd = Int32(irecrd)
        tr && (org ? dbg_org_rows!(s, t.n + 1, irec0, krec == 1 ? 1 : rows[krec-1] + 1, rows[krec]) : dbg_intree_rec!(s, rec, krec, irecrd, db, npnvrs))
        rec.id > 9999999 && rpt(s, metric ? "(' IN INTREE: TREE ID NUMBER IS LARGER THAN MAXIMUM',' ALLOWED')" : "('IN INTREE: TREE ID NUMBER IS LARGER THAN MAXIMUM',' ALLOWED')")
        if db
            dec = rec.decay
            rec.history > 5 ? ((dec < 1 || dec > 5) && (dec = Int32(3))) : (dec = Int32(0))
        else
            dec = prev_ith > 5 ? Int32(3) : Int32(0)
        end
        rec_first = first && !db; first = false
        prev_ith = rec.history
        # intree.f:218-285: a SITE TREE (damage agent 28 in pair 1, 2 or 3) is stored in SITETR while NSITET ≤ MAXSTR (only the
        # INITRE site-tree echo reads it). Its severity codes age/plot: 1,3 total age, 2,4 breast-height age; 1,2 ON the plot,
        # 3,4 OFF — an off-plot site tree is then dropped (IAXE ⇒ GO TO 30) ahead of the plot count and every other screen.
        # Past MAXSTR (intree.f:234 GO TO 34) it stays a tree whatever its severity.
        ihit = rec.damage[1] == 28 ? 1 : rec.damage[3] == 28 ? 2 : rec.damage[5] == 28 ? 3 : 0
        if ihit > 0
            p.n_site_trees += Int32(1)
            if p.n_site_trees <= MAXSTR
                k = Int(p.n_site_trees)
                sidx, sfmt = resolve_species(rec.species_code, s.variant, s.species, s.coef)   # intree.f:235-260 (JSPIN/JSPINDEF)
                p.sp_format[sidx] = sfmt
                spctrn_itype!(s, rec.species_code, sidx, sfmt)
                p.sp_format_default <= 0 && (p.sp_format_default = sfmt)
                p.site_trees[k, 1] = Float32(sidx); p.site_trees[k, 2] = rec.dbh
                p.site_trees[k, 3] = rec.height;    p.site_trees[k, 4] = rec.birth_age
                sev = rec.damage[2 * ihit]
                (sev == 1 || sev == 3) && (p.site_trees[k, 5] = 1f0)
                (sev == 2 || sev == 4) && (p.site_trees[k, 5] = 2f0)
                (sev == 1 || sev == 2) && (p.site_trees[k, 6] = 1f0)
                if sev == 3 || sev == 4
                    p.site_trees[k, 6] = 2f0
                    tail = Int8(rec.birth_age > 0f0)          # LBIRTH(I) of the slot the next record overwrites
                    slot = reject!(rec; site = true)
                    continue
                end
            end
        end
        # Subplot index (IPVEC/ITRE) is assigned to EVERY record before the dead /
        # non-stockable exclusions (intree.f: plot counting precedes those checks),
        # so the numbering matches FVS even when some records aren't kept.
        itrei = fold1 && metric ? Int32(1) : rec.plot
        pj = findfirst(==(itrei), plot_ids)
        if pj === nothing && fold1 && !isempty(plot_ids)
            pj = 1; plot_ids[1] = Int32(1)
        elseif pj === nothing
            if npt0 + length(plot_ids) >= MAXPLT                      # intree.f:344-345 IPTKNT > MAXPLT ⇒ GO TO 15
                errgro_fatal!(s, 13; irecrd = irecrd, irec1 = npt0 + length(plot_ids) + 1)
                return t.n - n0
            end
            push!(plot_ids, itrei); pj = length(plot_ids)
            esplt1!(s, itrei, rec.mort_code, npnvrs, rec.plot_vars)   # intree.f:353
        end
        pj += npt0

        # IMC1 == 8 marks a non-stockable plot record — not a tree (intree.f:358-362 NSTKNT=NSTKNT+1)
        rec.mort_code == 8 && (s.control.nstknt += Int32(1); tail = Int8(rec.birth_age > 0f0); slot = reject!(rec); continue)

        idx, fmt = resolve_species(rec.species_code, s.variant, s.species, s.coef)
        p.sp_format[idx] = fmt
        spctrn_itype!(s, rec.species_code, idx, fmt)
        p.sp_format_default <= 0 && (p.sp_format_default = fmt)
        rpt_on(s) && rpt_species_note(s, noted, rec.species_code, Int(idx), Int(fmt))

        # intree.f:457-490: a seedling record with no DBH (0 < HT < 4.5) is dubbed DBH 0.1; then LDELTR drops a
        # record with DBH < 0.0001, or one of the screened species (ISDSP 0 = all, >0 one, <0 a SPGROUP) outside
        # the DATASCRN/TREEDATA screen [SDLO, SDHI). On the cm/m metric input the test is on the converted inches.
        dq = metric ? rec.dbh * 0.3937f0 : rec.dbh
        hq = metric ? rec.height * 3.28084f0 : rec.height
        dub01 = hq > 0f0 && hq < 4.5f0 && dq == 0f0
        dub01 && (dq = 0.1f0)
        c = s.control
        lincl = sp_field_matches(c, c.scrn_sp, idx)
        (dq < 0.0001f0 || (lincl && (dq < c.scrn_lo || dq >= c.scrn_hi))) &&
            (dq >= 0.0001f0 && (iscrn += 1); tail = Int8(rec.birth_age > 0f0); slot = reject!(rec); continue)

        # Dead trees (history/ITH 6-9) are partitioned out of the live stand (intree.f:516):
        # collected here, stored after the live records so live stats use 1:n but the dead
        # remain available (mortality reporting; backdated calibration BA at current dbh).
        seqc += Int32(1)
        if 6 <= rec.history <= 9
            push!(dead, (rec, idx, Int32(pj), seqc, dub01, dec, rec_first))
            tail = Int8(0)                  # intree.f:609 LBIRTH(I)=.FALSE. after moving the record to IREC2
            slot = (Int32(0), 0f0, 0f0, 0f0, Int32(0))
            room() || (errgro_fatal!(s, 13; irecrd = irecrd, irec1 = npt0 + length(plot_ids)); return t.n - n0)
            continue
        end

        i = t.n + 1
        i > length(t.dbh) && break          # MAXTRE (the variant's allocated capacity)
        _store_tree!(t, i, rec, idx, Int32(pj); metric=metric, bc=s.variant isa BritishColumbia)
        _wdldstem!(s, i, idx)
        t.decay_code[i] = dec; rec_first && (fvb.first_slot = i)
        dub01 && (t.dbh[i] = 0.1f0)
        t.slot_lbirth[i] = t.lbirth[i]          # intree.f:190-194 sets LBIRTH of live slot IREC1
        tail = Int8(-1)
        # intree.f:621-623 (label 100): a live record's IMC = IMC1 clamped to 1..3 (blank/0 ⇒ 1).
        imc = t.mort_code[i]; t.mort_code[i] = imc > 3 ? Int32(3) : imc <= 0 ? Int32(1) : imc
        t.n = i
        push!(live_seq, seqc)
        room() || (errgro_fatal!(s, 13; irecrd = irecrd, irec1 = npt0 + length(plot_ids)); return t.n - n0)   # GO TO 10 check
    end

    if org
        tr && dbg_org_rows!(s, t.n + 1, irec0, isempty(records) ? 1 : rows[end-1] + 1, rows[end])
        irecrd = irec0 + rows[end]; s.control.irecrd = Int32(irecrd)
    end
    tr && dbg_intree_last!(s, db, org, org ? rows[end] : length(records))
    if tail >= 0 && slot !== nothing && t.n < length(t.dbh)
        k = t.n + 1
        t.stale_icr[k], t.stale_ht[k], t.stale_htg[k], t.stale_dbh[k], t.stale_cut[k] = slot
    end
    # append the dead records after the live ones (indices n+1 : n+ndead)
    isempty(records) || (hold > 0 && for k in 1:ndead0; move_dead_record!(t, t.n + k, hold + k); end)
    dead_seq = Int32[]
    for (rec, idx, pj, sq, dub, dec, rfirst) in dead
        i = t.n + t.ndead + 1
        i > length(t.dbh) && break          # MAXTRE (the variant's allocated capacity)
        _store_tree!(t, i, rec, idx, pj; metric=metric, bc=s.variant isa BritishColumbia)
        _wdldstem!(s, i, idx)
        t.decay_code[i] = dec; rfirst && (fvb.first_slot = i)   # intree.f:567 DECAYCD(IREC2)=DECAYCD(I)
        dub && (t.dbh[i] = 0.1f0)
        # intree.f:561-562: an input dead record gets IMC 7 (history 6,7 recent) or 9 (8,9 older).
        t.mort_code[i] = (rec.history == 8 || rec.history == 9) ? Int32(9) : Int32(7)
        t.ndead += 1
        push!(dead_seq, sq)
    end
    for (k, (rec,)) in enumerate(dead)                          # intree.f:544-564 LBIRTH(IREC2), filled from MAXTRE down
        k < length(t.slot_lbirth) - t.n && (t.slot_lbirth[end + 1 - k] = rec.birth_age > 0f0)
    end
    # intree.f:544-546: the first dead record read goes to IREC2 = MAXTRE (IREC2 restarts at MAXTP1 for every read,
    # intree.f:88), so IDTREE(MAXTRE) = its id — kept until another load files a dead record there.
    t.ndead > 0 && (s.control.idtree_maxtre = Int32(t.tree_id[t.n + 1]))
    # record read order for the BM cratet.f:163-166 IND1 seed
    if n0 + ndead0 == 0
        s.calib.input_seq = vcat(live_seq, dead_seq)
    elseif !isempty(records)                                    # LNKCHN goes on from the first read's records
        q0 = Int32(n0 + ndead0)
        s.calib.input_seq = length(seq0) == q0 ? vcat(seq0[1:n0], live_seq .+ q0, seq0[n0+1:end], dead_seq .+ q0) : Int32[]
    end

    s.control.ntrees_active = Int32(t.n)
    npts = npt0 + length(plot_ids)
    s.control.lstknt = Int32(npts)               # IPTKNT (intree.f:637)
    # Save the IPVEC (internal point index → inventory point number) so outputs that report the actual
    # inventory point can map it (FVS_TreeList ActPt = IPVEC(ITRE), dbstrls.f:292). plot_id holds the
    # internal index (1..NPTS); plot_ids[plot_id] is the original .tre point number.
    for k in 1:length(plot_ids); s.control.ipvec[npt0 + k] = plot_ids[k]; end
    s.control.intree_npts = Int32(npts)
    isempty(records) || (s.control.intree_tail = tail)
    isempty(records) || (fvb.last_ith = prev_ith)
    iscrn > 0 && rpt(s, "(/,T12,'**** NOTE: ',I5,' TREE RECORDS HAVE BEEN',' SCREENED OUT BY THE DIAMETER SCREEN.')", iscrn)
    db && ke(s, "(T12,'NUMBER ROWS PROCESSED:',I5)", irecrd)
    dbg_any(s) && dbg_intree_leave!(s, irecrd, npts, db, org)
    return t.n - n0
end

"""
    carry_intree_commons!(s, prev)

The intree COMMON FVS carries from the previous stand of the same run into `s` (called once the new stand is read,
before it is projected): IPVEC beyond the points `s` read (Control.ipvec, the reported ActPt) and LBIRTH of every slot
above ITRN (TreeList.slot_lbirth, the reported TreeAge of the records that later occupy those slots — ESTAB and TRIPLE
never set it). Slot ITRN+1 instead takes Control.intree_tail when a record was read after the last live one.
MEASURED FVSkt_up, 10 FIA stands in one keyfile: the bare stand 22404917010497 after 196396140020004 reports ActPt 2
(the previous stand's IPVEC(1)) and its ES records the ages of the slots the previous stand left LBIRTH on; FVSjl wrote
0/0 (single-stand runs: 0/0 on both). The input-dead records leave theirs at MAXTRE, MAXTRE−1, …
"""
function carry_intree_commons!(s::StandState, prev::StandState)
    c = s.control; pc = prev.control
    @inbounds for k in (Int(c.intree_npts) + 1):min(length(c.ipvec), length(pc.ipvec))
        c.ipvec[k] = pc.ipvec[k]
    end
    t = s.trees; pt = prev.trees; lo = t.n + 1
    # intree.f:157-158: the stand's first FILE record saw the previous stand's last ITH (SAVEd) ⇒ DECAYCD 3 after a dead one
    carry_eshap!(s, prev)                  # /ESHAP/ plot arrays (esinit.f does not reset them)
    fs = c.fvb.first_slot
    (fs > 0 && prev.control.fvb.last_ith > 5) && (t.decay_code[fs] = Int32(3))
    @inbounds for k in lo:min(length(t.slot_lbirth), length(pt.slot_lbirth))
        t.slot_lbirth[k] = (k == lo && c.intree_tail >= 0) ? c.intree_tail == 1 : pt.slot_lbirth[k]
    end
    return s
end

# Fill all per-tree fields of record `rec` (resolved species `idx`, subplot `pj`)
# into TreeList slot `i`. Shared by the live and dead partitions of the loader.
# intree.f:432-442 / 566-580: WDLDSTEM is kept (0 ⇒ 1) only for the NSVB woodland species (FIAJSP read I4), else 0.
function _wdldstem!(s::StandState, i::Int, idx::Integer)
    t = s.trees
    fia = something(tryparse(Int, strip(rpad(s.coef.code_fia[idx], 4)[1:4])), 0)
    if fia in _FIAVBC_WOODLAND
        t.woodland_stems[i] == 0 && (t.woodland_stems[i] = Int32(1))
    else
        t.woodland_stems[i] = Int32(0)
    end
    return
end

function _store_tree!(t::TreeList, i::Int, rec, idx::Integer, pj::Int32; metric::Bool = false, bc::Bool = false)
    t.species[i]     = idx
    t.tree_id[i]     = rec.id
    t.tpa[i]         = rec.tpa
    t.history[i]     = rec.history
    t.dbh[i]         = rec.dbh
    t.diam_growth[i] = rec.diam_growth
    t.height[i]      = rec.height
    t.ht_growth[i]   = rec.ht_growth
    # metric-variant input: cm→in (DBH, DG), m→ft (HT, HTG) — metric/base/intree.f:302-306.
    # BEFORE the topkill/THT block below (intree.f order); THT converted inline there.
    if metric
        t.dbh[i]         *= 0.3937f0     # CMtoIN
        t.diam_growth[i] *= 0.3937f0
        t.height[i]      *= 3.28084f0    # MtoFT
        t.ht_growth[i]   *= 3.28084f0
    end
    t.mort_code[i]   = rec.mort_code
    t.cut_code[i]    = rec.cut_code
    @inbounds for k in 1:6; t.damage[k, i]    = rec.damage[k];    end

    # Dwarf mistletoe rating from FIA damage codes (mistoe/misdam.f). Legacy FVS agents 30-34 carry
    # the severity directly; FIA Arceuthobium agents map to severity (1-6) or default 3. The last such code of the three wins; BC (canada/newmist/misdam.f) knows only 30-34.
    # 0 for non-mistletoe codes ⇒ inert for variants without a DM model. DM-reading variants: CR + the N-Rockies Wykoff cluster IE/KT/EM/BM/UT/TT/CI (shared mistoe.f model).
    @inbounds begin
        dm = Int32(0)
        for j in (1, 3, 5)
            ag = rec.damage[j]; sv = Int(rec.damage[j+1])
            if 30 <= ag <= 34
                dm = Int32(clamp(sv, 0, 6))
            elseif ag in _DM_FIA_CODES && !bc
                dm = Int32((1 <= sv <= 6) ? sv : 3)
            end
        end
        t.dmr[i] = dm
    end

    # Per-tree volume defect from the damage codes (basdam.f): agent 25 = percent defect for
    # BOTH cubic and board, 26 = cubic only, 27 = board only; the paired value (clamped 0-99)
    # is the percent. Packed as CF·1e6 + BF·1e4 to match DEFECT (digits 11=CF%, 22=BF%); the
    # volume model reads ICDF=DEFECT/1e6 and IBDF=DEFECT/1e4 mod 100.
    defcf = 0; defbf = 0; ispecl = 0
    @inbounds for j in (1, 3, 5)
        ag = rec.damage[j]
        (ag == 25 || ag == 26) && (defcf += clamp(Int(rec.damage[j+1]), 0, 99))
        (ag == 25 || ag == 27) && (defbf += clamp(Int(rec.damage[j+1]), 0, 99))
        ag == 55 && (ispecl = clamp(Int(rec.damage[j+1]), 0, 99))   # special status code (basdam.f)
    end
    t.defect[i] = Int32(defcf * 1000000 + defbf * 10000)
    t.special[i] = Int32(ispecl)

    # Topkill / broken-top detection (intree.f:479-502): damage agent 96 or 97 in
    # any agent slot (odd positions), or an explicit broken-top height THT. Flag
    # with norm_ht=-1 (resolved to the predicted full height later, in CRATET);
    # trunc = break height ×100. A measured height at/below the break is dropped.
    t.trunc[i] = Int32(0); t.norm_ht[i] = Int32(0)
    topkilled = rec.damage[1] == 96 || rec.damage[1] == 97 ||
                rec.damage[3] == 96 || rec.damage[3] == 97 ||
                rec.damage[5] == 96 || rec.damage[5] == 97
    tht = metric ? rec.top_height * 3.28084f0 : rec.top_height   # THT m→ft (intree.f:305)
    if topkilled || tht > 0f0
        t.norm_ht[i] = Int32(-1)
        if tht > 0f0
            t.trunc[i] = unsafe_trunc(Int32, tht * 100f0 + 0.5f0)   # intree.f:517 ITRUNC=INT(THT*100.0+0.5) (INT truncates)
            t.height[i] <= tht && (t.height[i] = 0f0)
        end
    end

    # crown-class code → crown ratio percent (intree.f:311)
    icr = rec.crown_pct
    if icr > 0
        icr = icr < 10 ? icr * Int32(10) - Int32(5) : min(icr, Int32(99))
    end
    t.crown_pct[i] = icr
    t.crown_ratio[i] = Float32(icr)        # PCT (working crown ratio, percent)

    # birth-age flag (intree.f:190)
    if rec.birth_age <= 0f0
        t.birth_age[i] = 0f0; t.age_known[i] = false; t.lbirth[i] = false
    else
        t.birth_age[i] = rec.birth_age; t.age_known[i] = true; t.lbirth[i] = true
    end
    t.plot_id[i] = pj
    # intree.f:155 CULL as read (a database tree table only); DECAYCD (intree.f:157-161) is set by ingest_tree_records!.
    # intree.f:432-442 / 566-580: WDLDSTEM is kept (0 ⇒ 1) only for the NSVB woodland species, else 0.
    t.cull[i] = rec.cull
    t.decay_code[i] = Int32(0)          # set by ingest_tree_records! (intree.f:157-161, see there)
    t.woodland_stems[i] = rec.wdld_stems
    return t
end
