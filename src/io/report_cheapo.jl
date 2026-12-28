# =============================================================================
# report_cheapo.jl — the text files on the units of the CHEAPO and CALBSTAT cards (JOSUME, JOCALB) and the plot points of the mountain pine
# beetle's POPDYN (unit 20). Like the main report they are written only with `output = :mainout`; both cards may name one unit (13 by default).
# =============================================================================

"""
WRITE(unit,format) list, in a landscape run to `ppe_unit`. Unit 16 is the main report (JOSTND) and JOREGT (17) the regeneration report, which ESOUT
puts into the main one at the end of the stand; the others go to the file they are connected to (an OPEN card, a tree list, ECHOSUM), else to
fort.<unit>, which they then stay connected to. Unit 6 is the terminal. No file: 0 and 5 (the terminal's input), and a negative unit, which stops FVS.
Divergence from stock FVS: a unit that input is read from (the keyword file, 15; the tree data) is not written to: FVS cuts that file off at the
place it has read to. The text goes to fort.<unit>, as it does for unit 8, FVS's unformatted scratch file, where a formatted WRITE stops the run.
"""
function unit_w!(s, unit::Integer, f::String, list...)
    m = _mrep(s); m === nothing && return
    l = ppe_link(s)
    if l !== nothing                                                      # (17: the regeneration text of all stands, which _ppe_end_reports! deals with)
        get(m.e, :prt_off, false)::Bool && return
        io = ppe_unit(l.P, unit); ffmt(unit == _joregt(s) ? _rgt(s) : io, f, list...); return
    end
    unit == 16 && return rpt(s, f, list...)
    lu = _list_units(s); (lu === nothing || unit <= 0 || unit == 5) && return
    io = IOBuffer(); ffmt(io, f, list...); txt = String(take!(io)); kr = lu.kr
    if unit == 6
        print(stdout, txt)
    elseif unit == _joregt(s)
        s.control.es_iprint == 0 ? unit_write!(kr, _regen_file(lu), txt) : write(_rgt(s), txt)
    elseif _input_unit(kr, unit)
        unit_write!(kr, "fort.$unit", txt)
    else
        unit_write!(kr, get!(kr.units, Int(unit), "fort.$unit"), txt)
    end
    return
end
"A unit that keywords, tree data or plot data are read from."
_input_unit(kr::KeywordReader, u::Integer) = u == kr.iread || haskey(kr.streams, u) || haskey(kr.unit_pos, u)
"The file of JOREGT. OUTPUT 0 keeps ESOUT from reading and deleting it, so what is on it stays for the next stand, or after the run."
_regen_file(lu) = lu.base * "_RegenRpt.txt"

"VARACD, and VVER of the landscape programs: CR's has the name of the model type."
_vver(s) = ppe_link(s) !== nothing && s.variant isa CentralRockies ? ("SM", "SP", "BP", "SF", "LP")[clamp(Int(s.plot.model_type), 1, 5)] * " 6.31" :
           uppercase(variant_code(s.variant))
_cisn(s) = (l = ppe_link(s); l === nothing ? () : (l.P.st[l.istnd].cisn,))

# ── CALBSTAT ({v}/dgdriv.f, {v}/regent.f) ────────────────────────────────────────────────────────────────────────────
_jocalb(s) = (m = _mrep(s); m === nothing ? 0 : Int(get(m.e, :jocalb, 0)))

"DGDRIV's heading line, before the calibration."
function calbstat_head!(s)
    u = _jocalb(s); u > 0 || return
    p = s.plot; m = _mrep(s); is = Int(p.site_species)
    si = is <= 0 ? 0 : _metric_variant(s.variant) ? unsafe_trunc(Int, p.sp_site_index[is]) : _nt(p.sp_site_index[is])      # canada/{bc,on}: ISI=INT(SITEAR)
    unit_w!(s, u, "(' CALBSTAT ',A8,A10,1X,A8,1X,A26,1X,A4,1X,I3,1X,I2,1X,I3,1X,I3,1X,A)", rpad(_vver(s), 8), rpad(m.date, 10),
            rpad(m.time, 8), rpad(String(p.stand_id), 26), rpad(String(p.mgmt_id), 4), Int(s.control.ev_x.hab_kodtyp), is, si, Int(p.stand_age), FVS_VERSION_DATE)
    return
end

"DGDRIV's lines, a species each in IREF order: `rows` = (species, NUMCAL, CORTEM, STDRAT, WCI)."
function calbstat_dg!(s, rows)
    u = _jocalb(s); u > 0 || return
    k = 0
    for (sp, n, cor, std, wci) in rows
        (cor != 1f0 || Float32(n) >= s.control.cal_fnmin) || continue
        unit_w!(s, u, "(' CAL: LD',1X,I2,1X,A2,1X,I4,3(1X,F6.3))", sp, _nsp(s, sp, 1)[1:2], n, cor, std, wci); k += 1
    end
    k == 0 && unit_w!(s, u, "(' NO LD VALUES COMPUTED')")
    return
end

"REGENT's lines: `rows` = (species, NUMCAL, CORTEM)."
function calbstat_htg!(s, rows)
    u = _jocalb(s); u > 0 || return
    k = 0
    for (sp, n, cor) in rows
        (cor != 1f0 || n >= s.control.cal_ncalht) || continue
        unit_w!(s, u, "(' CAL: SH',1X,I2,1X,A2,1X,I4,1X,F6.3)", sp, _nsp(s, sp, 1)[1:2], n, cor); k += 1
    end
    k == 0 && unit_w!(s, u, "(' NO SH VALUES COMPUTED')")
    unit_w!(s, u, "(' CALBSTAT END')")
    return
end

"A stand without live trees gets DGDRIV's heading alone (both return where ITRN is 0); CRATET calls DGDRIV twice when there are dead ones."
function calbstat_bare!(s)
    for _ in 1:(s.trees.ndead > 0 ? 2 : 1); calbstat_head!(s); end
    return
end

# ── CHEAPO (base/ecvols.f, base/ecopls.f) ────────────────────────────────────────────────────────────────────────────
_lecon(s) = (m = _mrep(s); m !== nothing && get(m.e, :lecon, false)::Bool)

"IND (records by decreasing DBH) as ECVOLS finds it at the start of CUTS: after the TREDEL of the records without trees, which FVSjl may do later."
function _ec_entry_order(s)
    t = s.trees; n = t.n; p = collect(1:n)
    any(i -> t.tpa[i] <= 1f-10, 1:n) || return _mr_ind(s)
    i = 1; k = n                                                          # TREDEL fills each gap with the last record left
    while true
        while i <= n && t.tpa[p[i]] > 1f-10; i += 1; end
        while k >= 1 && t.tpa[p[k]] <= 1f-10; k -= 1; end
        i < k || break
        p[i], p[k] = p[k], p[i]
    end
    resize!(p, k); ind = Vector{Int32}(undef, k)
    k > 0 && rdpsrt!(k, t.dbh[p], ind, true)
    return p[ind]
end

"""
    cheapo_vols!(s, kind)

ECVOLS at the start of CUTS (`:start`), ECREMS after a cut (`:cut`, the trees removed) and ECEND at the end of the run (`:last`, closed by -999): a
line for each DBH class of one inch and species, largest class first. The volumes and basal area are FVS's own in every variant: cubic
and board feet, inches, acres.
"""
function cheapo_vols!(s, kind::Symbol)
    _lecon(s) || return
    e = _mrep(s).e; c = s.control; p = s.plot; t = s.trees; cyc = Int(c.cycle)
    if kind === :start                                                    # the run asks CUTS twice for one cycle
        get(e, :ec_cycle, -1) == cyc && return
        e[:ec_cycle] = cyc
    end
    ind = kind === :start ? _ec_entry_order(s) : _mr_ind(s)
    prob = kind === :cut ? c.ev_wk3 : t.tpa
    yr = Int(_op_iy(s)[cyc+1]); u = Int(e[:josume]); g = p.gross_space; nsp = nspecies(s.variant)
    age = stand_age_at(s, yr)
    met = _metric_variant(s.variant)                                      # MCFV stays 0 in BC and ON
    a = zeros(Float32, 5, nsp); icl = 0
    id = (rpad(String(p.stand_id), 26), rpad(String(p.mgmt_id), 4))
    line(k, icl) = (r(x, m) = unsafe_trunc(Int32, (x / g) * m + 0.5f0);
        unit_w!(s, u, kind === :cut ? _ECVOLS_CUT : _ECVOLS_STAND, yr, k, icl, r(a[1, k], 10f0), r(a[2, k], 10f0), r(a[3, k], 10f0), r(a[4, k], 100f0),
                r(a[5, k], 100f0), age, id..., _cisn(s)...))
    bug() = get(e, :lecbug, false)::Bool && rpt(s, "(' IN **ECVOLS** ','  JOSUME=',I3,' LECON=',L1,' ICLASS=',I3,' LREMOV=',L1/((1X,F6.1,2X,F6.1,2X,F6.1,2X,F8.2,2X,F6.2/)))",
                                                u, true, icl, kind === :cut, a)
    for (q, i0) in enumerate(ind)
        i = Int(i0); x = max(prob[i], 0f0); d = t.dbh[i]; k = unsafe_trunc(Int, d); sp = Int(t.species[i])
        if q > 1 && k != icl
            bug()
            for j in 1:nsp; a[4, j] > 0f0 && line(j, icl); end
            fill!(a, 0f0)
        end
        icl = k
        x <= 0f0 && continue
        a[1, sp] += t.cuft_vol[i] * x; met || (a[2, sp] += t.merch_cuft_vol[i] * x); a[3, sp] += t.bdft_vol[i] * x
        a[4, sp] += x; a[5, sp] += x * d * d * 0.005454f0
    end
    isempty(ind) || bug()
    for j in 1:nsp; (a[4, j] > 0f0 || (j == nsp && isempty(ind))) && line(j, icl); end
    kind === :last && unit_w!(s, u, "('-999')")
    return
end
const _ECVOLS_STAND = "(I4,1X,I3,2X,I3,2X,I5,2X,I5,2X,I6,2X,I7,2X,I5,2X,'1',2X,I6,' 1 ',A26,1X,A4,:,T81,A)"
const _ECVOLS_CUT = replace(_ECVOLS_STAND, "'1'" => "'2'")

"ECOPLS: an accomplished activity CHEAPO knows, called by OPLIST for each line of the activity summary. Parameters as FVS stores them (no metric conversion)."
function cheapo_activity!(s, kw::AbstractString, done::Int, parms::AbstractVector{Float32})
    (_lecon(s) && ppe_link(s) === nothing && done > 0 && rstrip(kw) in ("MECHPREP", "BURNPREP", "PLANT", "NPV2", "NPV3", "CHEMICAL", "PRUNE")) || return
    unit_w!(s, _mrep(s).e[:josume], "(A8,I6,6F10.2)", rpad(kw, 8), done, first(parms, 6)...)
    return
end

"ECLBL: the label of the stand. T10 puts the management id, the variant and the revision over what
follows column 9 of the stand id (the 1X between them does write a blank there with gfortran)."
cheapo_label!(s) = _lecon(s) ? unit_w!(s, _mrep(s).e[:josume], "('-999'/A26,T10,A4,2(' ',A),:,T83,A)", rpad(String(s.plot.stand_id), 26),
                                       rpad(String(s.plot.mgmt_id), 4), ppe_link(s) === nothing ? _vver(s) : rpad(_vver(s), 7), FVS_VERSION_DATE, _cisn(s)...) : nothing

# ── POPDYN's plot points (lpmpb/ptary.f, unit 20) ────────────────────────────────────────────────────────────────────
"""
PTARY's unformatted records, XAXIS and SAV(1:10), each between gfortran's 4-byte lengths. PTPLT rewinds the unit after it has printed a plot, so the
next epidemic starts the file again, and its last one is what the file holds.
"""
function mpb_point_file!(s, p)
    (rpt_on(s) && p.first <= length(p.rows)) || return
    lu = _list_units(s); lu === nothing && return
    io = IOBuffer(); n = htol(Int32(44))
    for (x, v) in view(p.rows, p.first:length(p.rows)); write(io, n, htol(x), htol.(v), n); end
    delete!(lu.kr.written, "fort.20"); unit_write!(lu.kr, "fort.20", String(take!(io)))
    p.first = length(p.rows) + 1
    return
end
