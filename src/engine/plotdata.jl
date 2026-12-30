# =============================================================================
# plotdata.jl — the establishment model's plot site data (slope, aspect, habitat, topographic position, site prep)
#
# Ported from estb/esplt1.f (ESPLT1), estb/esplt2.f (ESPLT2) — strp/ carries the same two routines — and option 10 of
# {estb,strp,metric/strp}/esin.f (PLOTINFO). State: `EshapPlots` (core/state.jl), at `s.estab.eshap`.
#
# Three inputs: the tree rows of a database (dbsqlite/dbstreesin.f:189-207, dbsin.f:361 IRDPLV=2), the last five plot fields
# of the tree records when TREEDATA field 2 is given (vbase/initre.f:614 IRDPLV=1), and the PLOTINFO keyword's cards.
# INTREE calls ESPLT1 on the first record of each plot; INITRE ends with ESPLT2, which matches the ids, drops the
# nonstockable plots, pads the missing ones and decodes the values. ESTAB reads them at NNID = IPTIDS(NN).
# =============================================================================

"""
    esplt1!(s, id, imc1, npnvrs, vars)

estb/esplt1.f, for a plot INTREE meets for the first time: `id` = ITREI, `imc1` = the record's IMC1 (8 = nonstockable plot),
`vars` = IPVARS(1:5). `npnvrs` ≤ 1: the plot fields are not being read.
"""
function esplt1!(s::StandState, id::Int32, imc1::Int32, npnvrs::Int, vars::NTuple{5,Int32})
    e = s.estab.eshap
    if e.ipinfo == 1                                          # :34 PLOTINFO gave the site data; only the stockability here
        imc1 == 8 || return nothing                           # :77
        for i in 1:Int(e.nptids)                              # :82-86
            e.iptids[i] == id && (e.ipprep[i] = Int32(-1); return nothing)
        end
        push!(e.nsid, id)                                     # :91-92
        return nothing
    end
    n = Int(e.nptids += Int32(1))
    if n > MAXPLT                                             # :42 (INTREE stops first: its own IPTKNT > MAXPLT test)
        errgro_fatal!(s, 13); return nothing
    end
    e.iptids[n] = id
    if imc1 == 8                                              # :54-57
        e.ipprep[n] = Int32(-1); return nothing
    end
    e.ipprep[n] = Int32(0)
    npnvrs <= 1 && return nothing                             # :62
    e.ipinfo = Int32(2)
    e.pslo[n] = Float32(vars[1]); e.pasp[n] = Float32(vars[2])
    e.iphab[n] = vars[3]; e.iphys[n] = vars[4]; e.ipprep[n] = vars[5]
    return nothing
end

# FORMAT(I10,I2,T11,A2,2I3,2I1) of a PLOTINFO card (esin.f:372)
const _PLOTINFO_ID = FormatField(1, 10, :int, 0)
const _PLOTINFO_SLO = FormatField(11, 12, :int, 0)
const _PLOTINFO_ASP = FormatField(13, 15, :int, 0)
const _PLOTINFO_HAB = FormatField(16, 18, :int, 0)
const _PLOTINFO_TOP = FormatField(19, 19, :int, 0)
const _PLOTINFO_PRP = FormatField(20, 20, :int, 0)

# A field of it: blank ⇒ 0 (BLANK='NULL' gives a wholly blank field 0); anything but an integer ends the run in the Fortran runtime
# (a card list without its negative id reads the next keyword as a card).
function _plotinfo_int(line::AbstractString, f::FormatField)::Int32
    v = replace(f.col1 > length(line) ? "" : line[f.col1:min(f.col2, length(line))], ' ' => "")
    isempty(v) && return Int32(0)
    k = tryparse(Int32, v)
    k === nothing && error("PLOTINFO: Fortran runtime error: Bad value during integer read (esin.f:371): \"$line\"")
    return k
end

"""
    kw_plotinfo!(s, rec, kr)

PLOTINFO (esin.f option 10, estb :358-430; strp and metric/strp the same): one card per plot — id, slope %, aspect, habitat code,
topographic position, site prep — from the keyword file, or from the unit in field 1, up to a negative id. IPINFO=1.
"""
function kw_plotinfo!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    e = s.estab.eshap
    unit = rec.present[1] ? unsafe_trunc(Int, rec.values[1]) : 0        # I=IFIX(ARRAY(1)); I<1 ⇒ IREAD
    next! = unit >= 1 && unit != IREAD ? unit_reader(kr, unit) : () -> eof(kr.io) ? nothing : read_raw_line!(kr)
    n = 0; ippr = Int32[]
    e.ipinfo = Int32(1)
    while true
        line = next!()
        if line === nothing                                   # END=80
            errgro_fatal!(s, 2; irecnt = kr.record_count); return nothing
        end
        unit >= 1 && unit != IREAD && (kr.record_count += 1)  # :373 (read_raw_line! counts the keyword file's own)
        id = _plotinfo_int(line, _PLOTINFO_ID)                # one READ: every field converts before any is used
        slo = _plotinfo_int(line, _PLOTINFO_SLO); asp = _plotinfo_int(line, _PLOTINFO_ASP)
        hab = _plotinfo_int(line, _PLOTINFO_HAB); top = _plotinfo_int(line, _PLOTINFO_TOP); ipr = _plotinfo_int(line, _PLOTINFO_PRP)
        id < 0 && break
        n += 1
        if n > MAXPLT                                         # :406-412 LSTKNT=N
            errgro_fatal!(s, 13; irec1 = n, irecrd = s.control.irecrd); return nothing
        end
        if e.nptids <= 0                                      # TREEDATA still to come
            e.ipprep[n] = ipr
        else                                                  # :382-391 the tree records' nonstockable plots keep −1
            i = findfirst(k -> s.control.ipvec[k] == id, 1:Int(e.nptids))
            push!(ippr, i !== nothing && e.ipprep[i] == -1 ? Int32(-1) : ipr)
        end
        e.iptids[n] = id
        # :395-396 ISLBK is CHARACTER*1 read with A2 — column 12: blank there ⇒ the stand slope, whatever column 11 holds
        e.pslo[n] = get(line, 12, ' ') == ' ' ? -1f0 : Float32(slo)
        e.pasp[n] = Float32(asp)
        e.iphab[n] = hab; e.iphys[n] = top
    end
    if e.nptids > 0
        copyto!(e.ipprep, ippr)                               # :422-425
    else
        e.nptids = Int32(n)                                   # :430
    end
    return n
end

"The 1-16 establishment habitat group of habitat code `code` (esplt2.f:46-53 / :231-238 IEND, MYGRUP; above 799 ⇒ 16)."
function estab_habitat_group(code::Integer)::Int32
    @inbounds for j in 1:33
        code <= ESPLT2_IEND[j] && return Int32(ESPLT2_MYGRUP[j])
    end
    return Int32(16)
end
const ESPLT2_IEND = (269, 299, 319, 335, 385, 394, 399, 499, 509, 515, 519, 522, 523, 524, 529, 564, 579, 584, 589, 599, 634,
                     637, 644, 649, 659, 669, 689, 699, 709, 719, 739, 744, 799)
const ESPLT2_MYGRUP = (3, 1, 4, 2, 4, 3, 4, 3, 8, 6, 8, 7, 5, 7, 8, 9, 10, 6, 8, 5, 13, 16, 11, 14, 16, 12, 15, 12, 14, 15, 11,
                       15, 14)

"ICL5 as ESPLT2 reads it. Outside the estb builds and AK (999, ak/habtyp.f:42) only the DEBUG trace shows IPHAB."
esplt2_icl5(s::StandState)::Int32 =
    s.variant isa Union{InlandEmpire,EasternMontana,Kootenai,CentralIdaho} ? Int32(estb_habitat_code(s)) : Int32(ev_icl5(s))

"""
    carry_eshap!(s, prev)

Give the /ESHAP/ plot slots stand `s` did not write the values the previous stand of the run left there (its projection
included): esinit.f does not reset them. `prev === nothing`: the first stand, zero.
"""
function carry_eshap!(s::StandState, prev::Union{Nothing,StandState})
    e = s.estab.eshap; p = prev === nothing ? nothing : prev.estab.eshap
    @inbounds for k in 1:MAXPLT
        isnan(e.pslo[k]) && (e.pslo[k] = p === nothing ? 0f0 : p.pslo[k])
        isnan(e.pasp[k]) && (e.pasp[k] = p === nothing ? 0f0 : p.pasp[k])
        e.iphab[k] == ESHAP_UNSET && (e.iphab[k] = p === nothing ? Int32(0) : p.iphab[k])
        e.iphys[k] == ESHAP_UNSET && (e.iphys[k] = p === nothing ? Int32(0) : p.iphys[k])
        e.ipprep[k] == ESHAP_UNSET && (e.ipprep[k] = p === nothing ? Int32(0) : p.ipprep[k])
    end
    return s
end

"""
    esplt2!(s)

estb/esplt2.f, INITRE's last step (vbase/initre.f:553): from what ESPLT1 / PLOTINFO stored to the establishment point list
IPTIDS(1:NPTIDS) (inventory point indices) and the decoded PSLO (fraction), PASP (radians), IPHAB (group), IPHYS, IPPREP at those
indices. Runs once per stand, at the head of `setup_growth!` (after `carry_eshap!`).
"""
function esplt2!(s::StandState)
    e = s.estab.eshap
    e.decoded && return s
    e.decoded = true
    carry_eshap!(s, nothing)
    p = s.plot; c = s.control
    icl5 = esplt2_icl5(s)
    ihtype = estab_habitat_group(icl5)
    xxslp = Float32(p.slope_raw) * 0.01f0                     # ISLOP, IASPEC
    xxasp = Float32(p.aspect_deg) * 0.0174533f0
    irec1 = s.trees.n
    iptknt = Int(c.lstknt)                                    # IPTKNT; 0 when no projectable tree was read (_process_errgro!)
    extra = Int(p.points_inv) - Int(p.nonstockable)           # IPTINV−NONSTK
    non = Int32[]
    nstand = 0                                                # NM: first entry of IPTIDS that takes the stand values (0: none)
    decode = false
    tr = dbg(s, "ESPLT2")
    tr && rpt(s, "(/'IN ESPLT2: IPINFO=',I3,' IPTKNT=',I4,' IPTINV=',I4,' NPTIDS=',I4,' NONSTK=',I4,' IHTYPE=',I3,' XXSLP=',F5.2,' XXASP=',F5.2)",
              e.ipinfo, iptknt, p.points_inv, e.nptids, p.nonstockable, ihtype, xxslp, xxasp)
    if iptknt <= 0                                            # :73-89
        (e.nptids <= 0 || irec1 == 0) && (e.nptids = Int32(max(extra, 1)))
        for i in 1:Int(e.nptids); e.iptids[i] = Int32(i); end
        e.ipinfo != 0 ? (decode = true) : (nstand = 1)
    elseif e.ipinfo == 1                                      # :97-165 match the PLOTINFO ids with the tree plots
        ids = e.iptids[1:Int(e.nptids)]
        new = Int32[]
        prep, phys, phab, slo, asp = (v[eachindex(ids)] for v in (e.ipprep, e.iphys, e.iphab, e.pslo, e.pasp))
        for j in 1:iptknt
            me = c.ipvec[j]
            if !(me in ids)
                me in e.nsid || push!(non, Int32(j))
            else                                              # the data of the card go to the place of the plot (:129 reads them
                i = findfirst(==(me), ids)                    # with J, the number of the tree plot: docs/patches/plotinfo_card_order.patch)
                prep[i] == -1 && continue
                push!(new, Int32(j))
                e.ipprep[j] = prep[i]; e.iphys[j] = phys[i]; e.iphab[j] = phab[i]; e.pslo[j] = slo[i]; e.pasp[j] = asp[i]
            end
        end
        if !isempty(new)
            e.nptids = Int32(length(new)); copyto!(e.iptids, new)
            decode = true
        elseif isempty(non)
            e.ipinfo = Int32(4)
        else
            e.nptids = Int32(length(non)); copyto!(e.iptids, non)
            e.ipinfo = Int32(5); nstand = 1
            empty!(non)
        end
    else                                                      # :171-211
        n = Int(e.nptids); k = 0
        for i in 1:n
            e.ipprep[i] >= 0 && (e.iptids[k += 1] = Int32(i))
        end
        # :184-193 plots counted by the design but absent from the tree data. NPTIDS, not the next free point index, names
        # them: after a nonstockable plot the new slot is a real plot's, whose data it overwrites (and both entries decode it).
        for _ in 1:(extra - n)
            k += 1
            e.iptids[k] = Int32(k); e.pslo[k] = -1f0; e.pasp[k] = -1f0
            e.iphab[k] = icl5; e.ipprep[k] = Int32(1); e.iphys[k] = Int32(3)
        end
        e.nptids = Int32(k)
        k == 0 ? (e.ipinfo = Int32(4)) : e.ipinfo == 2 ? (decode = true) : (nstand = 1)
    end
    if decode                                                 # :216-240
        for k in 1:Int(e.nptids)
            i = Int(e.iptids[k])
            e.pslo[i] = e.pslo[i] < 0f0 ? xxslp : e.pslo[i] * 0.01f0
            1 <= e.iphys[i] <= 5 || (e.iphys[i] = Int32(3))
            e.pasp[i] = e.pasp[i] < 0f0 ? xxasp : e.pasp[i] * 0.0174533f0
            1 <= e.ipprep[i] <= 4 || (e.ipprep[i] = Int32(1))
            e.iphab[i] = estab_habitat_group(e.iphab[i] == 0 ? icl5 : e.iphab[i])
        end
        if !isempty(non)                                      # :246-253 stockable tree plots without a card
            nstand = Int(e.nptids) + 1
            for j in non; e.iptids[Int(e.nptids += Int32(1))] = j; end
            e.ipinfo = Int32(3)
        end
    elseif e.ipinfo == 4                                      # :254-257 every plot nonstockable: one plot, the stand's
        e.iptids[1] = Int32(1); e.nptids = Int32(1); nstand = 1
    end
    if nstand > 0                                             # :262-269
        for k in nstand:Int(e.nptids)
            i = Int(e.iptids[k])
            e.pslo[i] = xxslp; e.pasp[i] = xxasp
            e.iphab[i] = ihtype; e.ipprep[i] = Int32(1); e.iphys[i] = Int32(3)
        end
    end
    s.estab.load = e.ipinfo > 0 && e.ipinfo != 5              # :274-275
    e.ipinfo == 5 && (e.ipinfo = Int32(3))
    if tr                                                     # :276-288
        rpt(s, _ESPLT2_180, e.ipinfo, e.nptids)
        for k in 1:Int(e.nptids)
            i = Int(e.iptids[k])
            rpt(s, "(I5,4I6,2F7.2)", k, i, e.ipprep[i], e.iphys[i], e.iphab[i], e.pasp[i], e.pslo[i])
        end
    end
    return s
end

"IPTIDS(1:NPTIDS): the inventory point NNID of each establishment plot group NN (estab.f:429/473)."
estab_iptids(s::StandState)::Vector{Int} = (e = esplt2!(s).estab.eshap; Int[e.iptids[k] for k in 1:Int(e.nptids)])

"IPINFO = 4 (esplt2.f): no stockable plot — ESNUTR skips the tally (GOTO 300)."
estab_ipinfo4(s::StandState)::Bool = esplt2!(s).estab.eshap.ipinfo >= 4

"""
    estab_idup(nptids, minrep) -> Int

ESTAB's plot replication (estb/estab.f:199-208; strp :122-131, ls, ak the same): the smallest IDUP with NPTIDS·IDUP ≥ MINREP,
stopping where one more replicate would pass MAXPLT.
"""
estab_idup(nptids::Integer, minrep::Integer)::Int = clamp(cld(Int(minrep), Int(nptids)), 1, max(1, MAXPLT ÷ Int(nptids)))

"""
    es_load_ipprep!(s, idup) -> Vector{Int32}

ESTAB's LOAD=1 site preps (estb/estab.f:338-352, strp/estab.f:207-221, ak :609-622): IPPREP(NN)=IPPREP(IPTIDS(NN)) in place, then
IPPREP(I·NPTIDS+N)=IPPREP(N) for I=1..IDUP. In place matters: after a nonstockable plot a second NTALLY=1 call compresses the
already compressed array again. Returned: the plots in processing order (`_es_prep_order`).
"""
function es_load_ipprep!(s::StandState, idup::Integer)::Vector{Int32}
    e = s.estab.eshap; np = Int(e.nptids); di = Int(idup)
    @inbounds for nn in 1:np; e.ipprep[nn] = e.ipprep[e.iptids[nn]]; end
    if di >= 2
        @inbounds for i in 1:di, n in 1:np
            j = i * np + n; j <= MAXPLT && (e.ipprep[j] = e.ipprep[n])
        end
    end
    return _es_prep_order(e.ipprep, np, di)
end

"""
    es_sample_ipprep!(s, sumup, wk6, idup) -> Vector{Int32}

ESTAB's sampled site preps (estab.f:372-399): IPPREP(1:NPTIDS·IDUP) drawn without replacement from the proportions `sumup` with the
uniforms `wk6`. Returned in processing order.
"""
es_sample_ipprep!(s::StandState, sumup, wk6::AbstractVector, idup::Integer)::Vector{Int32} =
    (e = s.estab.eshap; Int32.(ie_esetpr_sample(sumup, wk6, Int(e.nptids), idup; raw = e.ipprep)))

# DO 39 / DO 202 (estab.f:447-467): plot group NN reads IPPREP((NN−1)·IDUP+1 : NN·IDUP) and runs its replicates by ascending prep.
function _es_prep_order(ipprep::AbstractVector{<:Integer}, np::Int, di::Int)::Vector{Int32}
    f = Int32[1 <= ipprep[j] <= 4 ? ipprep[j] : 1 for j in 1:(np * di)]
    if di > 1
        for b in 0:(np - 1); sort!(view(f, b * di + 1:(b + 1) * di)); end
    end
    return f
end
