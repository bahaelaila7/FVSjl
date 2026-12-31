# The text tree lists: TREELIST, CUTLIST and ATRTLIST (vbase/prtrls.f, metric/vbase/prtrls.f), by default in <keyword file>.trl, and the
# stand and tree values of FVSSTAND (vbase/fvsstd.f; metric/vbase/fvsstd.f for BC and ON) in <keyword file>.fst.

"""
    ListUnits(kr, base)

The Fortran units of a run that the lists are written to while the stands run: `kr.units` are the connected ones (OPEN cards, and the files
this opened), `base` the keyword file's name without its extension.
"""
mutable struct ListUnits
    kr::KeywordReader
    base::String
    fst_open::Bool               # FSTOPEN (FVSSTDCM.F77)
    screen::Bool                 # the SCREEN keyword's table goes to the terminal (src/api/session.jl)
end
ListUnits(kr, base) = ListUnits(kr, base, false, false)

"The units of the run `s` belongs to; `nothing` when it writes no lists (no main report, or a trial of a landscape run)."
function _list_units(s)::Union{Nothing,ListUnits}
    lk = ppe_link(s); lk === nothing && return get(_mrep(s).e, :units, nothing)
    return lk.quiet ? nothing : lk.P.lists
end
"SAMWT and CISN of a list's first record: in a landscape run the stand's weight (PPWEIG, which has DEBUG text) and its internal number (PPISN)."
_list_weight(s) = (lk = ppe_link(s); lk === nothing ? (s.plot.sample_weight, " "^11) : (ppweig(lk.P, lk.istnd; tr = true), lk.P.st[lk.istnd].cisn))

"filopn.f:62-83: a run starts by deleting the lists that an earlier one left."
delete_old_lists!(u::ListUnits) = (for x in (".trl", ".fst", ".sng"); rm(u.base * x; force = true); end; u)

"A file stays connected between writes: the run's first write (or the first one after an OPEN card) replaces what it held."
function unit_write!(kr::KeywordReader, path::AbstractString, txt)
    path == "fort.0" && return print(stderr, txt)           # units 0 and 6 are connected from the start: the terminal
    path == "fort.6" && return print(stdout, txt)
    open(io -> print(io, txt), path, path in kr.written ? "a" : "w"); push!(kr.written, path)
    return
end

"""
openIfClosed (base/filopn.f:279-307), then the write: an unconnected unit gets <keyword file>.<sufx>, at its end. When two units have one file, FVS
loses text: gfortran keeps a buffer and a position for each. Here the file gets all of it, in the order it was written.
"""
function list_write!(s, unit::Int, sufx::String, txt::AbstractString; close::Bool = false)
    lu = _list_units(s)
    if unit == 16                                                           # JOSTND, the main report
        print(_mrep(s).out, txt); return
    elseif lu === nothing
        return
    end
    kr = lu.kr
    if unit in (0, 6) && !("closed $unit" in kr.written)                    # connected from the start: the terminal, until FMSOUT closes the unit
        close && push!(kr.written, "closed $unit")
        print(unit == 6 ? stdout : stderr, txt); return
    end
    path = get(kr.units, unit, nothing)
    if path === nothing
        path = string(lu.base, ".", sufx)
        kr.units[unit] = path; isfile(path) && push!(kr.written, path)      # POSITION='append'
    end
    unit_write!(kr, path, txt)
    close && delete!(kr.units, unit)
    return
end

# WRITE(unit,*): gfortran's list-directed record. A number is a blank and a field of its own width, a text follows a number after a blank
# and another text directly.
function _list_directed(items...)::String
    io = IOBuffer(); text = false; first = true
    for x in items
        if x isa AbstractString
            (first || !text) && print(io, ' '); print(io, x); text = true
        else
            print(io, ' '); text = false
            x isa Integer ? print(io, lpad(string(x), 11)) : print(io, _ld_real(Float32(x)))
        end
        first = false
    end
    println(io)
    return String(take!(io))
end
# REAL*4: nine digits, as F with four blanks after it from 0.1 up to 1E9, else with an exponent
function _ld_real(x::Float32)::String
    isfinite(x) || return lpad(isnan(x) ? "NaN" : x > 0 ? "Infinity" : "-Infinity", 16)
    x == 0f0 && return lpad(signbit(x) ? "-0.00000000" : "0.00000000", 12) * "    "
    isfinite(x) || return lpad(isnan(x) ? "NaN" : x > 0 ? "Infinity" : "-Infinity", 16)
    a = abs(Float64(x)); e = parse(Int, split(@sprintf("%.8e", a), 'e')[2])       # the exponent after rounding to nine digits
    -1 <= e < 9 || return lpad(@sprintf("%.8E", Float64(x)), 16)
    return lpad(Printf.format(Printf.Format("%." * string(8 - e) * "f"), Float64(x)), 12) * "    "
end

const _TRL_LAB = ("TREE", "DEAD", "CUT ", "ATRT")
const _TRL_RULE = "'-------- ---- -- -- -- -- --- -------- -------- ----- ','----- ----- ---- -- ---- -- ------ ----- ------ ',"
const _TRL_HEAD = "/'COMPLETE ',A4,' LIST -- STAND: ',A26,T58,'MGMTID: ',A4,T72,A3,' CYCLE: ',I2,T87,'CYCLE LENGTH: ',I2,' YRS',T109,'YEAR: ',I4,T121,'PAGE: ',"
const _TRL_FMT10 = "(" * _TRL_HEAD * "I2/'  TREE   TREE SP SP TR SS PNT  ','TREES    MORTAL   CURR  DIB   CURR  HT',5X,'MAX',7X,'BA   ','POINT TOT CU MCH CU SAW CU SAW BD PW SL TRC',/," *
    "' NUMBER  INDX CD NO CL CD NUM PER ACRE PER ACRE  ','DIAM  INCR   HT  INCR CR  CW  MS ','%-TILE  BAL CU FT VL FT VOL FT VL  DF DF  HT',/," * _TRL_RULE * "'------ ------- -- -- ---')"
const _TRL_FMT11 = "(" * _TRL_HEAD * "I2/'  TREE   TREE SP SP TR SS PNT  ','TREES    MORTAL   CURR  DIAM  CURR  HT',5X,'MAX',7X,'BA   ','POINT TOT CU MCH CU SAW CU MCH BD MC BF TRC',/," *
    "' NUMBER  INDX CD NO CL CD NUM PER ACRE PER ACRE  ','DIAM  INCR   HT  INCR CR  CW  MS ','%-TILE  BAL  FT VOL FT VOL  FT VOL FT VOL DF DF  HT',/," * _TRL_RULE * "'------ ------- ------- -- -- ---')"
const _TRL_FMT10M = "(" * _TRL_HEAD * "I3/'  TREE   TREE SP SP TR SS PNT  ','TREES    MORTAL   CURR  DIB   CURR  HT',5X,'MAX',7X,'BA   ','POINT TOT MCH SAW CU SAW BD PW SL TRC',/," *
    "' NUMBER  INDX CD NO CL CD NUM PER HA   PER HA    ','DIAM  INCR   HT  INCR CR  CW  MS ','%-TILE  BAL CU M  VL M  VOL M  VL  DF DF  HT',/," * _TRL_RULE * "'------ ------- -- -- ---')"
const _TRL_FMT11M = "(" * _TRL_HEAD * "I3/'    TREE TREE SP SP TR SS PNT  ','  TREES   MORTAL  CURR  DIAM  CURR   HT',5X,'MAX',7X,' BA ','POINT TOT CU MCH CU         MC BF TRC',/," *
    "'  NUMBER INDX CD NO CL CD NUM   PER HA   PER HA  ','DIAM  INCR    HT INCR CR   CW MS ','%-TILE    BA  M VOL  M VOL     N/A DF DF  HT',/," * _TRL_RULE * "'------ ------- -- -- ---')"
# FORMATs 21, 23 and 24 (20 is broken, see below). `p`: decimals of the two densities; `v`: the cubic volumes of a record.
_trl_fmt(east, p, v) = "(A8,1X,I4,1X,A2," * (east ? "I3,2(1X,I2)" : "3(1X,I2)") * ",1X,I3,1X,F8.$p,1X,F8.$p,1X,F5.1,1X,F5.2,1X,F5.1,1X,F4.1,1X,I2,1X,F4.1,1X,I2,1X,F6.2,1X,I5," *
                      "1X,F6.1,"^v * "1X,F7.1,1X,I2,1X,I2,1X,I3)"
const _TRL_FMT21 = _trl_fmt(true, 3, 3);  const _TRL_FMT23 = _trl_fmt(false, 3, 3);  const _TRL_FMT20 = _trl_fmt(true, 2, 3);  const _TRL_FMT24 = _trl_fmt(false, 2, 3)
const _TRL_FMT21M = _trl_fmt(true, 3, 2); const _TRL_FMT23M = _trl_fmt(false, 3, 2); const _TRL_FMT24M = _trl_fmt(false, 2, 2); const _TRL_FMT20M = _trl_fmt(true, 2, 2)

_i8(n) = (x = string(n); length(x) > 8 ? "*"^8 : lpad(x, 8))
_nint32(x::Float32) = round(Int, x, RoundNearestTiesAway)

# What a list record shows, in the order of PRTRLS's WRITE, from a `_treelist_row` `r` of record `i`.
function _trl_values(s, r, i::Integer, tid::String, p::Float32, dp::Float32, dg::Float32, ptbal::Float32, met::Bool)
    f(k) = Float32(r[k]); t = s.trees; sp = Int(t.species[i])
    id = (tid, r[2], _nsp(s, sp, 1)[1:2], sp, r[6], r[7], r[28])
    met || return (id..., p, dp, f(11), dg, f(13), f(14), r[15], f(16), r[17], f(18), Int(r[19]), f(20), f(21), f(22), f(23), r[24], r[25], r[26])
    return (id..., p / ACRE_TO_HA, dp / ACRE_TO_HA, f(11) * IN_TO_CM, dg * IN_TO_CM, f(13) * FT_TO_M, f(14) * FT_TO_M, r[15], f(16) * FT_TO_M, r[17], f(18),
            _nint32(ptbal * FT2PACRE_TO_M2PHA), f(20) * FT3_TO_M3, f(21) * FT3_TO_M3, f(23) * FT3_TO_M3, r[24], r[25],
            _nint32(Float32(t.trunc[i] + 5) * 0.01f0 * FT_TO_M))
end
_list_tid(id::Integer) = id > 10000000 ? _fvs_tree_id(id) : _i8(id)
_list_ptbal(s, i) = i <= length(s.density.point_bal) ? s.density.point_bal[i] : 0f0

# IFINT as the lists print it: the length of the cycle grown or cut; at the inventory what the stand's data left in it.
_list_ifint(s, iwho::Int, icyc::Int) = icyc == 0 ? inventory_ifint(s) : cycle_period_at(s.control, icyc - 1)

"""
    prtrls_write!(s, iwho, icyc, tem)

One TREELIST (`iwho` 1), CUTLIST (2) or ATRTLIST (3) request of FVS cycle `icyc` (0 at the inventory) with the parameters `tem`.
"""
function prtrls_write!(s, iwho::Int, icyc::Int, tem::Vector{Float32})
    t = s.trees; g = s.plot.gross_space; met = _metric_variant(s.variant); wk3 = s.control.ev_wk3
    vara = uppercase(variant_code(s.variant)); east = vara in ("CS", "LS", "NE", "SN", "ON")
    itplab = iwho == 1 ? (tem[4] > 0f0 ? 2 : 1) : iwho + 1
    jyr = Int(_op_iy(s)[iwho == 1 ? icyc + 1 : icyc]); ifint = _list_ifint(s, iwho, icyc)
    shown(i) = itplab == 3 ? wk3[i] : t.tpa[i]                               # CUTLIST has WK3 > 0, ATRTLIST PROB > 0
    ip = itplab <= 2 ? t.n : count(i -> shown(i) > 0f0, 1:t.n)
    koli = unsafe_trunc(Int32, tem[1]); lformt = koli > 0
    lhd = lformt && tem[2] == 0f0; lrc = !lformt || tem[2] >= 0f0
    io = IOBuffer(); rec(fmt, v) = lformt ? ffmt(io, fmt, v...) : print(io, _list_directed(v...))
    if !lhd && lrc
        (dat, tim) = (rpad(_mrep(s).date, 10), rpad(_mrep(s).time, 8)); samwt, cisn = _list_weight(s)
        rec("('-999',3I5,6(1X,A),I3,E14.7,2(1X,A))", (ip, icyc, jyr, rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4), vara, dat, tim, _TRL_LAB[itplab][1:1], ifint,
            samwt, FVS_VERSION_DATE, cisn))
    end
    page = 0; kntrec = 0; ltree = false
    head(fmt) = (_grohed(io, s); ffmt(io, fmt, _TRL_LAB[itplab], rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4), iwho == 1 ? "END" : "CUT", icyc, ifint, jyr, page))
    fhead = met ? (east ? _TRL_FMT10M : _TRL_FMT11M) : east ? _TRL_FMT10 : _TRL_FMT11
    fsmall = met ? (east ? _TRL_FMT21M : _TRL_FMT23M) : east ? _TRL_FMT21 : _TRL_FMT23
    # FORMAT 20 has an integer field where the species code goes, so FVS stops there; FVSjl writes FORMAT 21 with the densities of 24.
    fbig = met ? (east ? _TRL_FMT21M : _TRL_FMT24M) : east ? _TRL_FMT20 : _TRL_FMT24
    big(p, dp) = !(p < 9999.9995f0 && dp < 9999.9995f0)
    for i in _ind1_order(s)
        ltree = true
        if lhd
            if kntrec == 0; page += 1; head(fhead); kntrec = 1; end
            (itplab <= 2 || shown(i) > 0f0) && (kntrec += 1)
            kntrec > 50 && (kntrec = 0)
        end
        p = itplab == 2 ? 0f0 : shown(i) / g
        dp = (itplab <= 2 && icyc > 0) ? t.mort_pa[i] / g : 0f0
        (itplab > 2 && p <= 0f0) && continue
        r = _treelist_row(s, i, 0.0, 0.0; cycle0 = icyc == 0 && tem[6] == 0f0, cuts1 = icyc == 0 || (iwho > 1 && icyc == 1))
        rec(big(p, dp) ? fbig : fsmall, _trl_values(s, r, i, _list_tid(t.tree_id[i]), p, dp, Float32(r[12]), _list_ptbal(s, i), met))
    end
    if itplab != 3 && icyc == 0                                              # the inventory's dead trees
        for i in (t.n + t.ndead):-1:(t.n + 1)
            if !ltree && lformt && lhd; head(met ? _TRL_FMT11M : _TRL_FMT11); ltree = true; end
            r, bal = _treelist_dead_row(s, i; estimated = tem[6] != 0f0); dp = Float32(r[10])
            rec(big(0f0, dp) ? (met ? _TRL_FMT20M : _TRL_FMT20) : met ? _TRL_FMT21M : _TRL_FMT21, _trl_values(s, r, i, _i8(t.tree_id[i]), 0f0, dp, Float32(r[12]), bal, met))
        end
    end
    list_write!(s, abs(Int(koli)), "trl", String(take!(io)))
    return
end

const _FST_FMT = "(1X,A8,1X,I4,1X,A2,I3,2(1X,I2),1X,I3,1X,F8.3,1X,F8.3,1X,F5.1,1X,F5.2,1X,F5.1,1X,F4.1,1X,I2,1X,F4.1,1X,I2,1X,F6.2,1X,I5,1X,F6.1,1X,F6.1,1X,F7.1,1X,I2,1X,I2," *
                 "1X,I3,1X,F5.1,1X,F5.1,1X,F6.1,1X,F6.1,1X,F7.1,1X,I2,1X,I2,1X,F7.5,1X,I5,1X,F6.0,1X,I8)"
const _FST_FMT_BIG = replace(_FST_FMT, "F8.3" => "F8.2")

"FVSSTD opens its file at the first FVSSTAND request of the run, also when that is one for later: MYOPEN(KOLIST = 27, STATUS='REPLACE')."
function fvsstd_open!(s)
    lu = _list_units(s); (lu === nothing || lu.fst_open) && return
    path = lu.base * ".fst"
    lu.kr.units[27] = path; delete!(lu.kr.written, path); unit_write!(lu.kr, path, ""); lu.fst_open = true
    return
end

"FVSSTD(iwho) for one request: the stand's values and a line for each tree; `iwho` 2 is the call in CUTS, with the trees cut."
function fvsstd_write!(s, iwho::Int, icyc::Int)
    m = _mrep(s); lu = _list_units(s); lu === nothing && return
    t = s.trees; c = s.control; g = s.plot.gross_space; v = s.variant; wk3 = c.ev_wk3; iy = _op_iy(s)
    vara = uppercase(variant_code(v)); east = vara in ("CS", "LS", "NE", "SN"); met = _metric_variant(v)
    jyr = Int(iy[iwho == 1 ? icyc + 1 : icyc]); io = IOBuffer(); (dat, tim) = (rpad(_mrep(s).date, 10), rpad(_mrep(s).time, 8))
    ip = iwho == 1 ? t.n : count(i -> wk3[i] > 0f0, 1:t.n)
    ba = s.plot.basal_area
    if iwho == 2
        ba = 0f0
        for i in 1:t.n; ba += 0.0054542f0 * t.dbh[i] * t.dbh[i] * t.tpa[i]; end
    end
    iba = _nint32((met ? ba * FT2PACRE_TO_M2PHA : ba) / g)
    sdi = stand_sdi_reineke(s); ksdi = unsafe_trunc(Int32, (met ? sdi / ACRE_TO_HA : sdi) / g + 0.5f0)
    isisp = Int(s.plot.site_species); site = isisp > 0 ? s.plot.sp_site_index[isisp] : 0f0      # none in a KT stand that never had trees
    isite = unsafe_trunc(Int32, met ? site * FT_TO_M : site)
    kage = icyc == 0 ? Int(s.plot.stand_age) : stand_age_at(s, jyr)              # IAGE as RESAGE left it
    kodfor = v isa Kootenai ? stand_kodfor(s) ÷ 100000 : stand_kodfor(s)
    samwt, cisn = _list_weight(s)
    ffmt(io, "(' -999',3I5,3(1X,A),5X,3(1X,A),I3,E14.7,2(1X,A),5X,I4,12X,I9,1X,A3,I5,I2,I3,I5)", ip, icyc, jyr, rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4), vara, dat, tim,
         iwho == 1 ? "T" : "C", _list_ifint(s, iwho, icyc), samwt, FVS_VERSION_DATE, cisn, kage, kodfor,
         isisp > 0 ? _fiajsp3(s.coef.code_fia[isisp]) : "   ", isite, Int(s.plot.points_inv), iba, ksdi)
    function line(r, i, tid, p, dp, dg, bal, pd, ph)
        x = _trl_values(s, r, i, tid, p, dp, dg, bal, met); k = met ? FT3_TO_M3 : 1f0
        nm = met ? _nint32(Float32(t.norm_ht[i] + 5) * 0.01f0 * FT_TO_M) : (Int(t.norm_ht[i]) + 5) ÷ 100
        a, b = east ? (t.prev_merch[i], t.prev_saw[i]) : (t.prev_cuft[i], v isa Ontario ? 0f0 : t.prev_merch[i])     # ON's VOLS leaves MCFV 0: the merchantable volume is WK1
        vol = met ? x[19:21] : east ? x[20:22] : (x[19] * k, x[20] * k, x[22])
        ffmt(io, p < 9999.9995f0 && dp < 9999.9995f0 ? _FST_FMT : _FST_FMT_BIG, x[1:6]..., r[8], x[8:18]..., vol..., x[end-2:end]..., met ? pd * IN_TO_CM : pd,
             met ? ph * FT_TO_M : ph, a * k, b * k, met ? t.prev_bdft[i] * FT3_TO_M3 : t.prev_bdft[i], x[end-2], x[end-1], t.yard_loss[i], nm, t.birth_age[i], r[28])
    end
    idg = c.growth_idg; ihtg = c.growth_ihtg
    for i in _ind1_order(s)
        p = (iwho == 1 ? t.tpa[i] : wk3[i]) / g; dp = iwho == 1 && icyc > 0 ? t.mort_pa[i] / g : 0f0
        (iwho == 2 && p <= 0f0) && continue
        r = _treelist_row(s, i, 0.0, 0.0; cycle0 = icyc == 0, cuts1 = iwho == 2 && icyc == 1)
        d = t.dbh[i]; h = t.height[i]; dgi = Float32(r[12]); dg = icyc == 0 ? something(_cycle1_do220_dg(s, i), t.diam_growth[i]) : dgi
        pd = t.prev_dbh[i]; ph = t.prev_ht[i]
        if idg == 0 || idg == 2
            bark = variant_bratio(s, Int(t.species[i]), d - dg, h)
            pd = (dgi > 0f0 && dgi / bark < d) ? d - dg / bark : 0f0
        end
        (ihtg == 0 || ihtg == 2) && (ph = t.ht_growth[i] > 0f0 ? h - t.ht_growth[i] : 0f0)
        t.prev_dbh[i] = 0f0; t.prev_ht[i] = 0f0
        line(r, i, _list_tid(t.tree_id[i]), p, dp, dgi, _list_ptbal(s, i), pd, ph)
    end
    if iwho == 1 && icyc == 0
        for i in (t.n + t.ndead):-1:(t.n + 1)
            r, bal = _treelist_dead_row(s, i)
            line(r, i, _i8(t.tree_id[i]), 0f0, Float32(r[10]), Float32(r[12]), bal, 0f0, 0f0)
        end
    end
    unit_write!(lu.kr, get(lu.kr.units, 27, "fort.27"), String(take!(io)))
    return
end

"The lists that `mr_op_lists!` found due: PRTRLS(iwho), and FVSSTD(1) after PRTRLS(1) (fvs.f:339-347, 423-427) or FVSSTD(2) after PRTRLS(3) (cuts.f:1735-1745)."
function mr_tree_lists!(s, iwho::Int, icyc::Int)
    m = _mrep(s); m === nothing && return
    iwho == 1 && icyc == 0 && pop!(m.e, :inv_lists_out, false) && return mr_lists_written!(s)
    tems, nfst, fst = pop!(m.e, :lists_due, (Vector{Float32}[], 0, false))
    for tem in tems; prtrls_write!(s, iwho, icyc, tem); end
    fst && fvsstd_open!(s)
    for _ in 1:nfst; fvsstd_write!(s, iwho == 1 ? 1 : 2, icyc); end
    return
end

"The lists that are due have been written from a copy of the stand (`ppe_cycle_lists!`); FVSSTD leaves the earlier diameters and heights 0 (fvsstd.f:262, 274)."
function mr_lists_written!(s)
    _, nfst, _ = pop!(_mrep(s).e, :lists_due, (nothing, 0, false)); t = s.trees
    nfst > 0 && (fill!(view(t.prev_dbh, 1:t.n), 0f0); fill!(view(t.prev_ht, 1:t.n), 0f0))
    return
end
