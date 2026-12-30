# =============================================================================
# main_report.jl — FVS's main text report (unit JOSTND, the `.out` file).
#
# `MainReport` holds what DISPLY, DIST, COMP and EXTREE keep in COMMON /OUTCOM/ (+ IFST, TRM of /CONTRL/) for one stand, and the
# report text in the order FVS writes it. It exists only when the report is requested (`s.control.ev_x.mrep`); without it
# every hook below returns at once, and the simulation is the same either way. Layouts are the Fortran FORMATs (ffmt).
# =============================================================================

mutable struct MainReport
    out::IOBuffer                         # JOSTND
    ins::Vector{Int}                      # INS: the 6 sample tree records
    ifst::Int                             # IFST: 1 = pick new sample trees at the next DIST, 99 = just picked, 0 = shown
    trm::Float32                          # TRM: what tripling took from the sample trees' PROB
    comp::Dict{Symbol,NTuple{4,Tuple{Float32,String}}}   # OSP.. / IOSP..: species composition of each attribute
    samp::Any                             # EXTREE: IONSP DBHIO HTIO IOICR DGIO PCTIO PRBIO
    jotree::Vector{Any}                   # the records of scratch file JOTREE
    before::NTuple{5,Float32}             # ORMSQD OLDTPA OLDBA OLDAVH RELDM1 (grincr.f:291-295)
    after::NTuple{5,Float32}              # ATAVD ATTPA ATBA ATAVH ATCCF (grincr.f:322-329)
    ontrem::Float32                       # ONTREM(7)
    date::String
    time::String
    lkecho::Bool                          # LKECHO
    e::Any                                # values the keyword echo keeps for later sections
    sumrows::Vector{Any}                  # the .sum rows (SummaryRow)
    op::OpCom                             # the option processor's activity store (opcom.jl)
    dbstk::Any                            # DbStack once a DEBUG card came (debug_trace.jl)
    icyc::Int                             # ICYC, for the trace
    sec::Any                              # DbgSections while a traced cycle runs (debug_trace.jl)
    kr::Any                               # the reader: JOSTND outlives the stand
    parts::Vector{Tuple{Int,Vector{UInt8}}}  # (unit, text) before a DEBUG card moved JOSTND
end
const _NO_COMP = ntuple(_ -> (0f0, "---"), 4)
MainReport(date, time) = MainReport(IOBuffer(), zeros(Int, 6), 1, 1f0, Dict{Symbol,NTuple{4,Tuple{Float32,String}}}(), nothing, Any[],
                          ntuple(_ -> 0f0, 5), ntuple(_ -> 0f0, 5), 0f0, String(date), String(time), true, Dict{Symbol,Any}(), Any[], OpCom(), nothing, 0, nothing, nothing, Tuple{Int,Vector{UInt8}}[])

@inline """
    rpt(s, format, list...)

WRITE(JOSTND, format) list on the stand's main report; nothing when no report was asked for (`output = :mainout`). Guard with
`rpt_on(s)` where the list itself costs something.
"""
function rpt(s, f::String, list...)
    s === nothing && return
    m = _mrep(s); m === nothing && return
    ffmt(m.out, f, list...)
    return
end
rpt_on(s) = s !== nothing && _mrep(s) !== nothing
rpt_echo(s) = _mrep(s).lkecho                                             # LKECHO (ECHO / NOECHO keywords)

# keyrdr.f ENTRY KEYFN: the keyword file's name without its extension, at most 110 characters.
function _ckeyfn(path::AbstractString)
    n = endswith(lowercase(path), ".key") ? String(path[1:end-4]) : String(path)
    return length(n) > 110 ? first(n, 4) * "..." * last(n, 103) : n
end

# keyrdr.f:64-71: the page heading and FORMAT 12 before the stand's first keyword.
function rpt_options_heading(s, name::AbstractString)
    rpt_on(s) || return
    _grohed(_mrep(s).out, s)
    get(_mrep(s).e, :ppe, false)::Bool && rpt(s, "(/T39,'PARALLEL PROCESSING EXTENSION -- VERSION 1.0')")     # keyrdr.f, PPEATV
    rpt(s, "(/130('-')//T49,'OPTIONS SELECTED BY INPUT'//'KEYWORD FILE NAME: ',A/130('-')/'KEYWORD    PARAMETERS:'/'--------   ',119('-'))", name)
    return
end

_mrep(s) = s.control.ev_x.mrep::Union{Nothing,MainReport}
mr_triple!(s, tripled::Bool) = (m = _mrep(s); (m === nothing || !tripled) || (m.trm *= 0.6f0); nothing)       # triple.f:152
# esnutr.f: IFST=1 after CALL ESUCKR (LSPRUT and stumps to sprout) and after CALL ESTAB (here the variants whose ESNUTR
# decision estab_prep_esnutr! makes; IE/EM/KT/CI and AK set it in their own routines)
function mr_sprouts!(s)
    (_mrep(s) === nothing || !s.control.lsprut || isempty(s.control.cut_log)) && return
    mr_ifst!(s)
    for i in 1:op_find!(s, 450); op_done!(s, i, op_get(s, i)[2]); end     # esuckr.f:105-155
    return
end
mr_estab_call!(s) = (s.estab.cyc_ntally > 0 && s.estab.cyc_ntally_year == Int32(current_cycle_year(s))) ? (mr_ifst!(s); mr_op_plants!(s)) : nothing
mr_ifst!(s) = (m = _mrep(s); m === nothing || (m.ifst = 1); nothing)     # IFST=1: the record list changed

# One distribution attribute: PCTILE + DIST, stored where DBHDIST reads it; DIST also picks the sample trees while IFST = 1.
function _dist!(s, k::Int, n::Int, ind::AbstractVector{<:Integer}, ch::AbstractVector{Float32}, dbh::AbstractVector{Float32})
    m = _mrep(s)
    if m === nothing || m.ifst != 1 || n == 0
        _ev_setdist!(s.control.ev_x, k, _ev_pctile_dist(n, ind, ch, dbh))
        (m !== nothing && n == 0) && fill!(m.ins, 0)                      # dist.f:79-83
        return
    end
    _ev_setdist!(s.control.ev_x, k, _ev_pctile_dist(n, ind, ch, dbh; pick = m.ins))
    m.ifst = 99; m.trm = 1f0
    return
end

# NSP(species,class)(1:3): the 2-letter code and the tree class (blkdat.f of every variant; EM has NSP(9,2) = 'AF1').
function _nsp(s, sp::Int, c::Int)::String
    sp == 0 && return rpad(first(s.plot.stand_id, 26), 26)[23:25]          # NSP(0,1) is NPLT(23:26) (COMMON /PLTCHR/ NPLT,NSP): a PLANT card for no species
    a = first(s.species.alpha[sp], 2)                                      # NSP, which SPCODES leaves; coef.code_alpha is JSP
    (s.variant isa EasternMontana && sp == 9 && c == 2) && return "AF1"
    return (isempty(strip(a)) ? "__" : rpad(a, 2)) * string(c)
end

# COMP (base/comp.f): the four largest species-class sums, as per cent of the total.
function _comp(s, attr::Matrix{Float32}, itrn::Int)::NTuple{4,Tuple{Float32,String}}
    itrn <= 0 && return _NO_COMP
    nsp = size(attr, 1); n = 3nsp
    w1 = Vector{Float32}(undef, n); j = 0
    for i1 in 1:nsp, i2 in 1:3; j += 1; w1[j] = attr[i1, i2]; end
    ids = Vector{Int32}(undef, n); rdpsrt!(n, w1, ids, true)
    w2 = _pctile_all(n, ids, w1)
    return ntuple(4) do i
        j = Int(ids[i]); c = w2[j] - w2[ids[i+1]]
        jmc = j % 3; jmc == 0 && (jmc = 3)
        (c, c <= 0f0 ? "---" : _nsp(s, (j + 2) ÷ 3, jmc))
    end
end

# PCTILE (base/pctile.f), N > 1: the cumulative per cent of every entry (total 0: the raw sums).
function _pctile_all(n::Int, ind::AbstractVector{<:Integer}, ch::AbstractVector{Float32})::Vector{Float32}
    p = similar(ch, n)
    @inbounds begin
        p[ind[n]] = ch[ind[n]]
        for i in 1:n-1; j = n - i; p[ind[j]] = p[ind[j+1]] + ch[ind[j]]; end
        i1 = ind[1]; tot = p[i1]; p[i1] = tot / 100f0
        tot <= 0f0 && return p
        p1 = p[i1]
        for i in 2:n; p[ind[i]] = p[ind[i]] / p1; end
        p[i1] = 100f0
    end
    return p
end

_imc(t, i) = clamp(Int(t.mort_code[i]), 1, 3)

# Σ of f(i) by species and tree class over the records in `order`.
function _spsum(f, s, order)::Matrix{Float32}
    t = s.trees; a = zeros(Float32, nspecies(s.variant), 3)
    @inbounds for i in order; a[t.species[i], _imc(t, i)] += f(Int(i)); end
    return a
end

# ONTCUR and its composition: cratet.f:588-603, gradd.f:270-292, comcup.f:149-198 (SPCNT in record order).
function mr_ontcur!(s, ind, prob = s.trees.tpa)
    m = _mrep(s); m === nothing && return
    t = s.trees; n = t.n
    _dist!(s, 3, n, ind, view(prob, 1:n), t.dbh)
    m.comp[:ct] = _comp(s, _spsum(i -> prob[i], s, 1:n), n)
    return
end

# VOLS' species sums of the current volumes (vols.f, record order): total and merchantable cubic, sawlog cubic, board feet.
# BC/ON: MCFV and SCFV are never loaded; their merchantable sum is Σ WK1·P (canada/{bc,on}/vols.f).
function mr_vols_comp!(s)
    m = _mrep(s); m === nothing && return
    t = s.trees; n = t.n; ord = s.control.lorgvols ? (1:0) : (1:n)          # DO 200 I=ILOW,IHI; organon/vols.f:277: ORGVOLS trees skip the species sums
    vn = s.variant isa Ontario ? get(m.e, :onvn, t.cuft_vol) : t.cuft_vol             # ON sums VN before the defect
    length(vn) >= n || (vn = t.cuft_vol)
    m.comp[:cv] = _comp(s, _spsum(i -> vn[i] * t.tpa[i], s, ord), n)
    m.comp[:bv] = _comp(s, _spsum(i -> t.bdft_vol[i] * t.tpa[i], s, ord), n)
    m.comp[:mc] = _comp(s, _spsum(i -> t.merch_cuft_vol[i] * t.tpa[i], s, ord), n)
    m.comp[:sc] = _comp(s, _spsum(i -> t.saw_cuft_vol[i] * t.tpa[i], s, ord), n)
    return
end

# UPDATE / VOLS: the compositions of mortality (update.f:61-75, IND1 order) and accretion (vols.f, record order).
function mr_accmort_comp!(s, wk5::Vector{Float32}, wk6::Vector{Float32})
    m = _mrep(s); m === nothing && return
    n = s.trees.n
    m.comp[:mo] = _comp(s, _spsum(i -> wk6[i], s, _ind1_order(s)), n)
    m.comp[:ac] = _comp(s, _spsum(i -> wk5[i], s, s.control.lorgvols ? (1:0) : (1:n)), n)
    return
end

# CUTS (cuts.f:1704-1768): the compositions of the removal and the residual, summed in DO 1700's order over IND2.
function mr_cut_comp!(s, wk3::AbstractVector{Float32}, prem2::AbstractVector{Float32})
    m = _mrep(s); m === nothing && return
    t = s.trees; n = t.n; ord = s.control.cuts.ind2
    cut = [i for i in ord if wk3[i] > 0f0]
    m.comp[:tt] = _comp(s, _spsum(i -> wk3[i], s, cut), n)
    m.comp[:tv] = _comp(s, _spsum(i -> wk3[i] * t.cuft_vol[i], s, cut), n)
    m.comp[:br] = _comp(s, _spsum(i -> prem2[i] * t.bdft_vol[i], s, cut), n)
    met = _metric_variant(s.variant)                                      # MCFV and SCFV stay 0 in the metric builds
    m.comp[:mr] = _comp(s, _spsum(i -> met ? 0f0 : prem2[i] * t.merch_cuft_vol[i], s, cut), n)
    m.comp[:sr] = _comp(s, _spsum(i -> met ? 0f0 : prem2[i] * t.saw_cuft_vol[i], s, cut), n)
    m.comp[:rt_sum] = _NO_COMP
    m.samp = _spsum(i -> t.tpa[i], s, ord)                                # SPCRES, used after TREDEL (cuts.f:1848)
    return
end

# CUTS after TREDEL (cuts.f:1837-1848): new sample trees if records went, ONTRES and its composition.
function mr_residual!(s, deleted::Bool)
    m = _mrep(s); m === nothing && return
    t = s.trees; n = t.n
    deleted && (m.ifst = 1)
    _dist!(s, 11, n, _mr_ind(s), view(t.tpa, 1:n), t.dbh)
    m.comp[:rt] = _comp(s, m.samp::Matrix{Float32}, n)
    return
end

# IND as the current cycle's PCTILE calls read it (see _cuts_pctile_removals!).
function _mr_ind(s)
    n = s.trees.n; ind = Vector{Int32}(undef, n)
    n == 0 && return ind
    (s.control.cycle == Int32(0) && !s.density.ind_resorted && _fvs_ind_lifecycle(s.variant)) ? bm_cratet_ind!(s, ind) :
        rdpsrt!(n, s.trees.dbh, ind, true)
    return ind
end

# The current volume distributions (fvs.f:244-251, gradd.f:316-323: OCVCUR, OBFCUR, OMCCUR, OSCCUR), then EXTREE.
function mr_volcur!(s, ind)
    m = _mrep(s); m === nothing && return
    t = s.trees; n = t.n; met = _metric_variant(s.variant)
    v(f) = Float32[f[i] * t.tpa[i] for i in 1:n]
    _dist!(s, 4, n, ind, v(t.cuft_vol), t.dbh)
    _dist!(s, 6, n, ind, v(t.bdft_vol), t.dbh)
    _dist!(s, 5, n, ind, met ? zeros(Float32, n) : v(t.merch_cuft_vol), t.dbh)
    _dist!(s, 12, n, ind, met ? zeros(Float32, n) : v(t.saw_cuft_vol), t.dbh)
    return
end

function mr_extree!(s; lstart::Bool = false)                              # base/extree.f
    m = _mrep(s); m === nothing && return
    t = s.trees
    dg0 = lstart ? cycle0_do220_dg(s) : nothing                           # the inventory: DG as dgdriv.f DO 220 leaves it
    dg(i) = dg0 === nothing ? t.diam_growth[i] : dg0[i]
    m.samp = t.n == 0 ? [("---", 0f0, 0f0, 0, 0f0, 0f0, 0f0) for _ in 1:6] :
        [(_nsp(s, Int(t.species[i]), _imc(t, i)), t.dbh[i], t.height[i], abs(Int(t.crown_pct[i])), dg(i),
          t.crown_ratio[i], t.tpa[i] / m.trm) for i in m.ins]
    return
end

# ── page headings ────────────────────────────────────────────────────────────────────────────────────────────────────
# {v}/grohed.f: what follows the version on the page heading (CR: by model type IMODTY 1-5, else the last one).
const _GROHED_NAME = Dict{String,Vector{String}}(
    "AK" => [" -- ALASKA "],
    "BC" => [" -- BC "],
    "BM" => [" -- BLUE MOUNTAINS PROGNOSIS"],
    "CA" => [" -- INLAND CALIFORNIA / SOUTHERN CASCADES"],
    "CI" => [" -- CENTRAL IDAHO PROGNOSIS"],
    "CR" => [" -- CEN. ROCKIES SW MIXED CONIFERS GENGYM", " -- CEN. ROCKIES SW PONDEROSA PINE GENGYM", " -- CEN. ROCKIES BLACK HILLS/NEBR GENGYM", " -- CEN. ROCKIES SPRUCE-FIR GENGYM        ", " -- CEN. ROCKIES LODGEPOLE PINE GENGYM    ", " -- CENTRAL ROCKIES                         "],
    "CS" => [" -- CENTRAL STATES"],
    "EC" => [" -- EAST CASCADES PROGNOSIS "],
    "EM" => [" -- EASTERN MONTANA PROGNOSIS"],
    "IE" => [" -- INLAND EMPIRE EXPANDED "],
    "KT" => [" -- KOOTENAI, KANIKSU, TALLY LAKE PROGNOSIS"],
    "LS" => [" -- LAKE STATES"],
    "NC" => [" -- KLAMATH MOUNTAINS PROGNOSIS"],
    "NE" => [" -- NORTHEAST"],
    "OC" => [" ORGANON SWO"],
    "ON" => [") -- ONTARIO"],
    "OP" => [" � ORGANON NWO&SMC"],
    "PN" => [" -- PACIFIC NW COAST PROGNOSIS"],
    "SN" => [" -- SOUTHERN U.S. PROGNOSIS"],
    "SO" => [" -- S. CEN. OREGON/N.E. CALIF. PROGNOSIS"],
    "TT" => [" -- EASTERN IDAHO - WESTERN WYOMING PROGNOSIS"],
    "UT" => [" -- UTAH PROGNOSIS"],
    "WC" => [" -- WESTSIDE CASCADES PROGNOSIS"],
    "WS" => [" -- WEST SIDE SIERRA NEVADA PROGNOSIS"],
)
# The FVS source FVSjl reproduces: base/version.f90 FVSVER_VERSION (32 characters) and FVSVER_DATE.
const FVS_VERSION_STRING = rpad("5fa2d247", 32)
const FVS_VERSION_DATE = rpad("20261220", 10)

function _grohed(io, s)
    m = _mrep(s); code = uppercase(variant_code(s.variant)); nm = _GROHED_NAME[code]
    im = s.plot.model_type == 0 ? get(m.e, :imodty, 0) : Int(s.plot.model_type)          # the first heading precedes GRINIT
    name = length(nm) == 1 ? nm[1] : 1 <= im <= 5 ? nm[im] : nm[end]
    t0 = s.variant isa WestSierra ? "T10" : "T6"
    if s.variant isa Ontario
        ffmt(io, "(//T6,'FOREST VEGETATION SIMULATOR',5X,'VERSION ',A,' (',A,') -- ONTARIO',T98,'RV:',A,T111,A,2X,A)", "ON",
             FVS_VERSION_STRING, FVS_VERSION_DATE, rpad(m.date, 10), rpad(m.time, 8))
    else
        ffmt(io, "(//$t0,'FOREST VEGETATION SIMULATOR',5X,'VERSION ',A,A,T97,'RV:',A,T112,A,2X,A)", FVS_VERSION_STRING, name,
             FVS_VERSION_DATE, rpad(m.date, 10), rpad(m.time, 8))
    end
    return
end

_istlnb(x) = max(1, length(rstrip(x)))
function _heads_id(io, s)                                                 # gheads.f FORMAT 5
    ffmt(io, "(/'STAND ID: ',A26,4X,'MGMT ID: ',A4,4X,A/)", rpad(String(s.plot.stand_id), 26), rpad(String(s.plot.mgmt_id), 4),
         first(rpad(s.control.title, 72), _istlnb(s.control.title)))
    l = ppe_link(s); l === nothing || ppe_pplabs(l.P, l.istnd, io)        # CALL PPLABS (JOSTND)
end

function mr_gheads_stand(io, s)                                           # gheads.f FORMATs 10 / 20 (metric/vbase: per ha, cm)
    _grohed(io, s); _heads_id(io, s)
    met = _metric_variant(s.variant)
    ffmt(io, "(/T41,'STAND COMPOSITION (BASED ON STOCKABLE AREA)'/122('-')/T29,'PERCENTILE POINTS IN THE'/" *
         "T22,'DISTRIBUTION OF STAND ATTRIBUTES BY DBH " * (met ? "      TOTAL/HA" : "     TOTAL/ACRE") * "'/" *
         "T9,'STAND',7X,41('-'),6X,'OF STAND',9X," *
         "'DISTRIBUTION OF STAND ATTRIBUTES BY'/'YEAR  ATTRIBUTES',6X,'10     30     50     70     90    100',7X," *
         "'ATTRIBUTES',7X,'SPECIES AND 3 USER-DEFINED SUBCLASSES'/,4('-'),2X,11('-'),3X,6(6('-'),1X),2X,14('-'),2X,42('-')/" *
         "T34,'(DBH IN " * (met ? "CM)" : "INCHES)") * "')")
    return
end

const _TREE_RULE = "'----',2X,2(7('-'),1X),2(8('-'),1X),6('-'),1X,9('-'),1X,7('-'),1X,6('-'),2X,5('-'),2X,9('-'),3X,6('-'),1X,2(9('-'),1X),7('-'))"
const _TREE_TOP = "(/126('-')/T22,'ATTRIBUTES OF SELECTED SAMPLE TREES',16X,' ADDITIONAL STAND ATTRIBUTES (BASED ON STOCKABLE AREA)'/" *
                  "6X,65('-'),2X,53('-')/6X,'INITIAL',"
function mr_gheads_tree(io, s)                                            # gheads.f FORMATs 35 / 40
    _grohed(io, s); _heads_id(io, s)
    twigs = s.variant isa CentralStates || s.variant isa LakeStates || s.variant isa Northeast
    ffmt(io, _TREE_TOP * (
        s.variant isa Ontario ?
        "27X,'  LIVE  PAST DBH   BASAL  TREES',9X,'QUADRATIC    TREES',4X,' BASAL    TOP HT       '/6X,'TREE/HA',12X,'  DBH   HEIGHT'," *
        "2X,'CROWN    GROWTH    AREA    PER  STAND   MEAN DBH      PER',5X,' AREA   LARGEST        '/'YEAR    %TILE SPECIES     (CM)  '," *
        "'    (M)  RATIO      (CM)   %TILE     HA    AGE       (CM)',6X,' HA   (M2/HA)     40/HA            '/" :
        s.variant isa BritishColumbia ?
        "27X,'  LIVE  PAST DBH   BASAL  TREES',9X,'QUADRATIC    TREES',4X,' BASAL     TOPHT   CROWN'/5X,' TREE/HA',12X,'  DBH   HEIGHT'," *
        "2X,'CROWN    GROWTH    AREA    PER  STAND   MEAN DBH      PER',5X,' AREA   LARGEST    COMP'/'YEAR    %TILE SPECIES     (CM) '," *
        "'     (M)  RATIO      (CM)   %TILE     HA    AGE       (CM)',4X,'   HA   (M2/HA)     40/HA  FACTOR'/" :
        "27X,'LIVE   PAST DBH  BASAL   TREES',10X,'QUADRATIC   TREES',4X,'BASAL  TOP HEIGHT  " * (twigs ? "     " : "CROWN") *
        "'/6X,'TREES/A',12X,'DBH    HEIGHT',2X,'CROWN   GROWTH   AREA     PER    STAND   MEAN DBH    PER',5X,'AREA     LARGEST   " *
        (twigs ? "    " : "COMP") * "'/'YEAR   %TILE  SPECIES (INCHES)','  (FEET)  RATIO  (INCHES)  %TILE    ACRE   AGE     (INCHES)'," *
        "4X,'ACRE   (SQFT/A) 40/A (FT)  " * (twigs ? "      " : "FACTOR") * "'/") * _TREE_RULE)
    return
end

# ── DISPLY (vbase/disply.f, metric/vbase/disply.f) ───────────────────────────────────────────────────────────────────
_flatcomp(c) = [(x[1], x[2]) for x in c]
_FMT_PCT = "3(F5.0,'% ',A3,','),F5.0,'% ',A3"

function _mr_volume_block(io, s, ks::NTuple{4,Int}, cs::NTuple{4,Symbol})
    m = _mrep(s); d = s.control.ev_x.dist; c = s.control
    a14(x) = first(rpad(x, 14), 10)
    if _metric_variant(s.variant)                                         # metric/vbase/disply.f FORMATs 9005 / 9008
        bc = s.variant isa BritishColumbia; rem = ks[1] == 8
        lab = !bc ? ("GTV", "GMV", "NMV") : c.do_cuft_vol ? ("USER TOTAL", "USER MERCH") : ("TOTAL", "MERCH")
        lm = "8X,A10,5F7.1,F8.1,F9.0,' CU M    '," * _FMT_PCT
        dm(k, kt = k) = ([d[j, k] * IN_TO_CM for j in 1:6], d[7, kt] * FT3PACRE_TO_M3PHA)
        c1 = get(m.comp, cs[1], _NO_COMP); c2 = get(m.comp, cs[2], _NO_COMP); c3 = get(m.comp, cs[4], _NO_COMP)
        # the removal block prints the total volume's species beside the merchantable shares, and in ON OMCREM(7) for NMV
        list = Any[a14(lab[1]), dm(ks[1]), _flatcomp(c1), a14(lab[2]), dm(ks[2]),
                   rem ? [(c2[i][1], c1[i][2]) for i in 1:4] : _flatcomp(c2)]
        bc || (append!(list, (a14(lab[3]), dm(ks[4], rem ? ks[2] : ks[4]))); rem || push!(list, _flatcomp(c3)))
        ffmt(io, "(6X,A9/" * lm * "/" * lm * (bc ? ")" : "/" * lm * ")"), "VOLUME:  ", list...)
        return
    end
    std = (c.do_cuft_vol ? ("USER TOTAL", "USER MERCH", "USER CUBIC SAW") : ("TOTAL", "MERCH", "CUBIC SAW"))
    std4 = c.do_bdft_vol ? "USER MERCH" : "MERCH"
    l(u) = "8X,A10,5F7.1,F8.1,F9.0,' " * u * "    '," * _FMT_PCT
    ffmt(io, "(6X,A9/" * l("CUFT") * "/" * l("CUFT") * "/" * l("CUFT") * "/" * l("BDFT") * ")", "VOLUME:  ",
         [(a14(lab), d[1:7, k], _flatcomp(get(m.comp, sy, _NO_COMP))) for (lab, k, sy) in zip((std..., std4), ks, cs)])
    return
end

"""
    mr_display!(s, jyr, ifint; lstart, last)

DISPLY: the stand composition block of the cycle just grown (removal, residual, accretion, mortality, then the current stand) and
the JOTREE records PRTEXM prints at the end. `last` is the closing call (ICL6 = −99): only the density record.
"""
function mr_display!(s, jyr::Int, ifint::Int, ioage::Int; lstart::Bool = false, last::Bool = false)
    m = _mrep(s); m === nothing && return
    get(m.e, :ppe, false)::Bool && return ppe_stoprt!(s, jyr, ifint, ioage; lstart, last)
    io = m.out; met = _metric_variant(s.variant)
    d = met ? copy(s.control.ev_x.dist) : s.control.ev_x.dist
    if met
        d[1:6, :] .*= IN_TO_CM
        for k in (3, 7, 11); d[7, k] = d[7, k] / ACRE_TO_HA; end
        for k in (1, 2); d[7, k] *= FT3PACRE_TO_M3PHA; end
    end
    c(k) = _flatcomp(get(m.comp, k, _NO_COMP))
    if !last && !_table_off(s, 1)
        f1 = "(6X,A9,3X,5F7.1,F8.1,F9.0,' TREES   '," * _FMT_PCT * ")"
        f2 = "(6X,A9,3X,5F7.1,F8.1,F9.0,'" * (met ? " CU M/YR " : " CUFT/YR ") * "'," * _FMT_PCT * ")"
        if !lstart
            if m.ontrem > 0f0
                ffmt(io, "(/)"); ffmt(io, f1, "REMOVAL  ", d[1:7, 7], c(:tt))
                _mr_volume_block(io, s, (8, 9, 13, 10), (:tv, :mr, :sr, :br))
                ffmt(io, "(/)"); ffmt(io, f1, "RESIDUAL ", d[1:7, 11], c(:rt))
            end
            ffmt(io, "(/)"); ffmt(io, f2, "ACCRETION", d[1:7, 1], c(:ac))
            ffmt(io, f2, s.control.mort_on ? "USER MORT" : "MORTALITY", d[1:7, 2], c(:mo))
        end
        ffmt(io, "(/)")
        ffmt(io, "(/I4,'  TREES',T19,5F7.1,F8.1,F9.0,' TREES   '," * _FMT_PCT * ")", jyr, d[1:7, 3], c(:ct))
        _mr_volume_block(io, s, (4, 5, 12, 6), (:cv, :mc, :sc, :bv))
    end
    (last && !_table_off(s, 2)) || dbg_fortyp!(s)                                                # disply.f:219
    if !lstart
        dens(a) = met ? (a[1] * IN_TO_CM, a[2] / ACRE_TO_HA, a[3] * FT2PACRE_TO_M2PHA, a[4] * FT_TO_M, a[5]) : a
        push!(m.jotree, m.ontrem > 0f0 ? (2, ioage, dens(m.before), dens(m.after)) : (1, ioage, dens(m.before)))
        last && return
    end
    y = jyr
    if m.ifst != 0
        m.ifst = 0; lstart || (y = -y)
    end
    push!(m.jotree, (4, y, ifint, !met ? m.samp : [(x[1], x[2] * IN_TO_CM, x[3] * FT_TO_M, x[4], x[5] * IN_TO_CM, x[6],
                                                    x[7] / ACRE_TO_HA) for x in m.samp]))
    return
end

function mr_prtexm!(s)                                                    # vbase/prtexm.f
    m = _mrep(s); (m === nothing || _table_off(s, 2)) && return
    io = m.out
    mr_gheads_tree(io, s)
    east = s.variant isa CentralStates || s.variant isa LakeStates || s.variant isa Northeast || s.variant isa Ontario
    renew = false
    for r in m.jotree
        if r[1] == 4
            y = r[2]
            if y >= 0
                ffmt(io, "(/I4,42X,'(',I3,' YRS)'/)", y, r[3])
            else
                renew = true; ffmt(io, "(/I4,' **',39X,'(',I3,' YRS)'/)", -y, r[3])
            end
            ffmt(io, "(7X,I3,5X,A3,5X,F6.2,3X,F6.2,3X,I3,3X,F6.2,4X,F5.1,1X,F7.2)",
                 [(p, x) for (p, x) in zip((10, 30, 50, 70, 90, 100), r[4])])
        else
            tail(a) = east ? a[1:4] : a
            x = east ? ")" : ",3X,F6.1)"
            ffmt(io, "(73X,I3,6X,F4.1,4X,F6.0,4X,F5.0,6X,F5.1" * x, r[2], tail(r[3]))
            r[1] == 2 && ffmt(io, "(69X,'RESIDUAL:',4X,F4.1,4X,F6.0,4X,F5.0,6X,F5.1" * x, tail(r[4]))
        end
    end
    renew && ffmt(io, "(/'** NOTE:  DUE TO HARVEST, COMPRESSION, OR REGENERATION ESTABLISHMENT, NEW SAMPLE TREES WERE SELECTED.')")
    return
end

# The inventory (fvs.f:211-331): CRATET's ONTCUR, VOLS' compositions, the volume distributions, EXTREE, heading and DISPLY.
function mr_inventory!(s, year::Int, ifint::Int)
    m = _mrep(s); m === nothing && return
    ind = _mr_ind(s)
    mr_ontcur!(s, ind); mr_vols_comp!(s); mr_volcur!(s, ind); mr_extree!(s; lstart = true)
    d = _mr_dens(s, _ev_dense(s; cycle0 = true).tprob)                    # cycle 1's OLDTPA ... = this DENSE (RDMN1 makes none)
    m.before = (d[1], d[2], d[3], _mr_avh(s, ind), d[5])
    (get(m.e, :ppe, false)::Bool || _table_off(s, 1)) || mr_gheads_stand(m.out, s)
    mr_display!(s, year, ifint, 0; lstart = true)
    (told = pop!(m.e, :fortyp_told, false); pop!(m.e, :fortyp, false) && !told) && ffmt(m.out, _FORTYP_WARN)      # fortyp.f:1146-1153, from DISPLY
    pop!(m.e, :svsfull, false) && rpt(s, "(//'********   STAND VISUALIZATION ERROR: TOO MANY OBJECTS')")
    mr_op_inventory!(s)
    m.e[:displayed] = true; pop!(m.e, :fmcba, false) && mr_fmcba_warn!(s)
    return
end

# STATS (base/stats.f:139-190, metric/base/stats.f:120-176): the species rows, then the heading of the rows for the sample points.
function mr_stats_species!(s, species, npt::Int)
    m = _mrep(s); m === nothing && return
    io = m.out; met = _metric_variant(s.variant)
    ffmt(io, "(/)"); ffmt(io, "(T9,'GENERAL SPECIES SUMMARY FOR THE CRUISE (PER " * (met ? "HECTARE" : "ACRE") * ")')")
    met ? ffmt(io, "(/2X,'SPECIES',T18,'NMV (CU M)',T31,'GTV (CU M)',T52,'TREES',T61,'BASAL AREA',/,'" * "-"^73 * "')") :
          ffmt(io, "(/2X,'SPECIES',T23,'TREES',T35,'BASAL AREA',T52,'CUBIC FEET',T69,'BOARD FEET',T86,'ABOVE GROUND BIOMASS',T113,'ABOVE GROUND CARBON'/,'" * "-"^131 * "')")
    for (sp, tpa, ba, cf, bf, bio, carb) in species
        nm = (_jsp4(s, sp), _nsp2(s, sp))
        # NMV is TOTBF taken as cubic feet, where FVS_Stats_Species gets TOTBF*0.
        met ? ffmt(io, "(1X,A4,'=',A4,T18,F10.1,T31,F10.1,T47,F10.1,T61,F10.1)", nm..., bf * FT3PACRE_TO_M3PHA, cf * FT3PACRE_TO_M3PHA, tpa / ACRE_TO_HA, ba * FT2PACRE_TO_M2PHA) :
              ffmt(io, "(1X,A4,'=',A4,T18,F10.1,T35,F10.1,T52,F10.1,T68,F10.1,T96,F10.1,T122,F10.1)", nm..., tpa, ba, cf, bf, bio, carb)
    end
    if npt <= 1
        ffmt(io, "(' DISTRIBUTION OF ATTRIBUTES AMONG SAMPLE POINTS',' CANNOT BE COMPUTED WITH ONE SAMPLE POINT.'/)")
        return
    end
    ffmt(io, "(//T19,'DISTRIBUTION OF STAND ATTRIBUTES AMONG SAMPLE',' POINTS'/)")
    ffmt(io, "(T31,'STANDARD  COEFF OF SAMPLE',T67,I4,'%',T83,'SAMPLING ERROR IN')", unsafe_trunc(Int32, 100f0 - 100f0 * s.control.stats_alpha + 0.5f0))
    ffmt(io, "('" * (met ? " " : "") * "CHARACTERISTIC',T25,'MEAN DEVIATION VARIATION   SIZE','     CONFIDENCE  LIMITS    PERCENT     UNITS',/," *
             "'----------------',3X,'---------',1X,'---------',1X,'---------',1X,'------',1X,'----------------------',4X,'-----------------')")
    return
end
function mr_stats_row!(s, k::Int, v...)                                   # a characteristic without a sum gets two values only
    m = _mrep(s); m === nothing && return
    met = _metric_variant(s.variant)
    ffmt(m.out, (met ? "(A16" : "(A19") * ",T19,3(1X,F9.2),1X,I6,1X,F9.2,4X,F9.2,4X,F6.1,1X,F10.1)", rpad((met ? STATS_LABELS_METRIC : STATS_LABELS)[k], met ? 16 : 19), v...)
    return
end

# One cycle (gradd.f:266-323, fvs.f:398-405): the grown stand's distributions, EXTREE, DISPLY.
function mr_cycle!(s, year::Int, ifint::Int, ioage::Int)
    m = _mrep(s); m === nothing && return
    ind = _ev_dbh_order(s)
    br_before_brpr(s) do
        mr_ontcur!(s, ind); mr_volcur!(s, ind); mr_extree!(s)
        mr_display!(s, year, ifint, ioage)
    end
    mr_fiavbc_warn!(s)
    mr_op_cycle_end!(s, Int(s.control.cycle))
    return
end

# grincr.f:291-333: the densities before and after CUTS.
_mr_dens(s, tpa::Float32, avh::Float32 = stand_top_height(s)) = (stand_qmd(s), tpa, stand_ba(s), avh, stand_ccf(s))
# dense.f's AVH: the mean height of the 40 largest trees per acre (100 per ha in BC and ON) in IND order.
function _mr_avh(s, ind)
    t = s.trees; targ = _metric_variant(s.variant) ? 100f0 / 2.471f0 : 40f0
    avh = 0f0; ssumn = 0f0
    for i in ind
        p = t.tpa[i]; ssumn + p > targ && (p = targ - ssumn)
        ssumn += p; avh += t.height[i] * p
        ssumn >= targ && break
    end
    return ssumn > 0f0 ? avh / ssumn : 0f0
end
function mr_before!(s, oldtpa::Float32)
    m = _mrep(s); m === nothing && return
    x = s.control.ev_x.api_dense                                            # the caller of the API has changed the trees since the last DENSE
    s.control.cycle == Int32(0) || (m.before = x isa NamedTuple ? (x.rmsqd, oldtpa, x.ba, x.avh, x.relden) : _mr_dens(s, oldtpa))
    m.ontrem = 0f0
    return
end
function mr_after!(s, rem_tpa::Float32)
    m = _mrep(s); (m === nothing || rem_tpa <= 0f0) && return
    m.ontrem = rem_tpa; m.after = _mr_dens(s, _ev_dense(s).tprob, s.plot.avg_height)      # the post-thin DENSE's ATAVH
    return
end

# The closing calls (fvs.f:434-454): DISPLY with ICL6 = -99, then PRTEXM.
function mr_final!(s, ioage::Int)
    m = _mrep(s); m === nothing && return
    m.ontrem = 0f0; m.before = _mr_dens(s, _ev_dense(s).tprob)
    mr_display!(s, 0, 0, ioage; last = true)
    get(m.e, :ppe, false)::Bool && return                                 # PPE's own YIELDS and STNDTABS print the rest
    mr_prtexm!(s)
    cheapo_vols!(s, :last)
    mr_sumout!(s)
    mr_oplist!(s, false)
    cheapo_label!(s)
    mr_fiavbc_warn!(s)
    dbg_sstage_out!(s)                                                    # fvs.f:459, ahead of ESOUT
    mr_tables!(s)
    return
end

# sn/morts.f:669-677 (canada/on/morts.f: one column further right)
mr_msb_eff!(s, eff::Float32, temeff::Float32, b::String) =
    rpt(s, "(/,2('" * b * "***************'/),'" * b * "WARNING: FOR ALTERNATE MORTALITY, MORTALITY EFFICIENCY OF ',F8.4,' IS TOO LOW TO REACH THE ADDITIONAL MORTALITY LEVEL. '," *
           "/," * string(9 + length(b)) * "X,'MORTALITY EFFICIENCY RESET TO ',F8.4,' FOR FURTHER PROCESSING.',/2('" * b * "***************'/),/)", eff, temeff)

# DBSCARBBIOSUMRY at the end of every DISPLY but the inventory's (disply.f:428): VBCSUMDB without FIAVBC
mr_fiavbc_warn!(s) = (_mrep(s) !== nothing && s.control.fvb.sumdb != 0 && !s.control.fia_nvb) && _errgro_report(s, 52, 0, 0, 0)

# fire/{v}/fmcba.f: a stand without basal area in the first year gets a default cover type.
function mr_fmcba_warn!(s; once::Bool = false)
    m = _mrep(s); m === nothing && return
    once && (get(m.e, :fmcba_told, false)::Bool && return; m.e[:fmcba_told] = true)         # the trace runs FMMAIN's first year on a copy as well
    haskey(m.e, :displayed) || (m.e[:fmcba] = true; return)               # SVSTART (fvs.f:343) and FMMAIN come after the inventory's DISPLY
    v = s.variant
    east = v isa Southern || v isa CentralStates || v isa LakeStates || v isa Northeast || v isa Ontario      # ON links ls/fmcba.f
    cov = v isa SoutheastAlaska ? "WESTERN HEMLOCK" : (v isa Southern || v isa CentralStates) ? "RED OAK" : (v isa LakeStates || v isa Ontario) ? "RED PINE" :
          v isa Northeast ? "BALSAM FIR" : (v isa CentralRockies || v isa Teton || v isa Utah) ? "LODGEPOLE PINE" :
          v isa WestSierra ? "PONDEROSA PINE" : "DOUGLAS-FIR"
    ffmt(m.out, "(/1X,'*** FFE MODEL WARNING: NO INITIAL ','" * (east ? "BASAL AREA" : v isa SoutheastAlaska ? "BASAL AREA:" :
         "BASAL AREA AND NO VALID HABITAT INFORMATION:") * "',/1X,'*** COVER TYPE SET TO " * cov * "',/1X)")
    return
end

# ── SUMOUT (vbase/sumout.f, metric/vbase/sumout.f): the summary table, from the rows of the .sum file ─────────────────
const _SUMOUT_HEAD = "(//41X,'SUMMARY STATISTICS (PER ACRE OR STAND BASED ON TOTAL STAND AREA)',/,146('-'),/22X,'START OF SIMULATION PERIOD',23X,'REMOVALS',15X,'AFTER TREATMENT',5X,'GROWTH THIS PERIOD',/9X,51('-'),1X,29('-'),1X,21('-'),2X,18('-'),3X,'MAI  ------',/9X,'NO OF',14X,'TOP',6X,'TOTAL MERCH SAWLG MERCH NO OF TOTAL MERCH SAWLG MERCH',14X,'TOP  RES  PERIOD ACCRE MORT   MERCH FOR SS',/,'YEAR AGE TREES  BA  SDI CCF HT  QMD  CU FT CU FT CU FT BD FT TREES CU FT CU FT CU FT BD FT  BA  SDI CCF HT   QMD  YEARS   PER  YEAR   CU FT TYP ZT',/'---- --- ----- --- ---- --- --- ---- ',9('----- '),'--- ---- --- --- ----  ------ ---- -----   ----- ------')"
const _SUMOUT_HEAD_ON = "(//32X,'SUMMARY STATISTICS (PER HA OR STAND BASED ON TOTAL   STAND AREA)',/,134('-'),/15X,'START OF SIMULATION PERIOD',21X,'REMOVALS',13X,'AFTER TREATMENT',4X,'GROWTH THIS PERIOD',/9X,45('-'),1X,23('-'),1X,21('-'),2X,18('-'),3X,' MAI ------',/9X,'NO OF',14X,'TOP',6X,'  GTV   GMV   NMV NO OF   GTV   GMV   NMV',14X,'TOP  RES PERIOD  ACCRE MORT     GTV FOR SS',/,'YEAR AGE TREES  BA  SDI CCF  HT  QMD  CU M  CU M  CU M TREES  CU M  CU M  CU M  BA  SDI CCF  HT  QMD  YEARS   PER  YEAR    CU M TYP ZT',/'---- --- ----- --- ---- --- --- ---- ',7('----- '),'--- ---- --- --- ----  ------ ---- -----   ----- ------')"
const _SUMOUT_HEAD_BC = "(//32X,'SUMMARY STATISTICS (PER HA OR STAND BASED ON TOTAL   STAND AREA)',/,134('-'),/15X,'START OF SIMULATION PERIOD',21X,'REMOVALS',12X,'AFTER TREATMENT',5X,'GROWTH THIS PERIOD',/9X,45('-'),1X,23('-'),1X,21('-'),2X,18('-'),2X,'  MAI ------',/9X,'NO OF',14X,'TOP',6X,'TOTAL MERCH   N/A NO OF TOTAL MERCH   N/A',14X,'TOP  RES  PERIOD ACCRE MORT   TOTAL FOR SS',/,'YEAR AGE TREES  BA  SDI CCF  HT  QMD  CU M  CU M       TREES  CU M  CU M        BA  SDI CCF  HT  QMD   YEARS  PER  YEAR    CU M TYP ZT',/'---- --- ----- --- ---- --- --- ---- ',7('----- '),'--- ---- --- --- ----  ------ ---- -----   ----- ------')"

_table_off(s, k::Int) = (t = get(_mrep(s).e, :itable, nothing); t !== nothing && t[k] == 1)       # ITABLE (DELOTAB keyword)

function mr_sumout!(s)                                                    # disply.f:398-411
    m = _mrep(s); m === nothing && return
    io = m.out
    _grohed(io, s)
    if s.control.lbsets                                                 # LBSPLW (base/lbsplw.f): 100 characters a line
        l = collect(join(get(m.e, :slset, String[]), ", "))
        for (k, i) in enumerate(1:100:length(l))
            ffmt(io, k == 1 ? "(/'STAND POLICIES:',T19,A)" : "(T19,A)", String(l[i:min(i + 99, length(l))]))
        end
    end
    if !_table_off(s, 3)
        ffmt(io, "(/'STAND ID: ',A26,4X,'MGMT ID: ',A4,4X,A/)", rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4),
             String(rstrip(first(s.control.title, 72))))
        ffmt(io, s.variant isa Ontario ? _SUMOUT_HEAD_ON : s.variant isa BritishColumbia ? _SUMOUT_HEAD_BC : _SUMOUT_HEAD)
        for r in m.sumrows; write_sum_row(io, r; metric = _metric_variant(s.variant)); end
    end
    josum = get(m.e, :josum, 0)                                           # ECHOSUM: LSUMRY and the unit JOSUM
    josum > 0 && ffmt(io, "(/'NOTE:',I3,' LINES OF SUMMARY DATA HAVE BEEN WRITTEN TO THE FILE REFERENCED BY LOGICAL UNIT',I3)", length(m.sumrows), josum)
    josum > 0 && _echosum!(s, josum)
    return
end
"ECHOSUM's table on the unit JOSUM: without an OPEN card or earlier text on the unit, a new <keyword file>.sum."
function _echosum!(s, josum::Int)
    lu = _list_units(s); lu === nothing && return
    m = _mrep(s); p = s.plot; b = IOBuffer(); w = p.sample_weight
    write_sum_header(b, length(m.sumrows), rpad(first(strip(p.stand_id), 26), 26), rpad(first(p.mgmt_id, 4), 4), w <= 0f0 ? 1f0 : w, variant_code(s.variant), m.date, m.time, Int(p.pi))
    for r in m.sumrows; write_sum_row(b, r; metric = _metric_variant(s.variant)); end
    josum in (6, 16, _joregt(s)) || _input_unit(lu.kr, josum) || get!(lu.kr.units, josum, lu.base * ".sum")
    unit_w!(s, josum, "(A)", rstrip(String(take!(b)), '\n'))
    return
end

# ── OPLIST (base/oplist.f, metric/base/oplist.f): ACTIVITY SCHEDULE before the run, ACTIVITY SUMMARY after it ─────────
# The dummy extensions (base/exrd.f, excov.f, exclim.f, exmist.f) and the variants that link them (bin/FVS<v>_sourceList.txt): MISKEY, RDKEY … give this
# name. Only a caller of the library can put such an activity there.
const _OPLIST_DUMMY = Dict("RDIS" => ("*NO RROT", split("AK CA CS LS NE OC ON OP SN")), "COVR" => ("*NO COVR", split("BC CS LS NE ON SN")),
                           "CLIM" => ("*NO CLIM", split("AK CS LS NE ON SN")), "MIST" => ("*NO MIST", split("CS LS NE ON SN")))
function _oplist_key(v::AbstractVariant, code::Int)
    k = _metric_variant(v) ? get(_OPLIST_KEY_METRIC, code, nothing) : nothing
    k === nothing && (k = get(_OPLIST_KEY, code, ("BASE", "*UNKNOWN")))
    d = get(_OPLIST_DUMMY, k[1], nothing)
    return d !== nothing && uppercase(variant_code(v)) in d[2] ? (k[1], d[1]) : k
end

"""
    parms_to_us!(vals, code or keyword)

metric/base/opfind.f:102-128 and oprdat.f:60: the values of PARMS( ) and of an `.es2` file are metric in BC and ON; they are multiplied
by 1/X of MCNVRT, the factors with which OPLIST prints the activity. MCDEFECT (215) has the factors of the THINQFA case there
(metric/base/mcnvrt.f:104); its seventh value is that of the list. SIMFIRE's temperature gets the factor 0.554 without the 32 degrees.
"""
function parms_to_us!(vals::Vector{Float32}, code::Integer)
    x = get(_OPLIST_METRIC_X, code == 215 && length(vals) >= 7 && vals[7] > 1f0 ? -215 : Int(code), nothing); x === nothing && return vals
    for j in 1:min(length(x), length(vals)); vals[j] *= 1f0 / x[j]; end
    return vals
end
parms_to_us!(vals::Vector{Float32}, kw::AbstractString) = parms_to_us!(vals, _parms_code(kw))

function mr_oplist!(s, lfirst::Bool, iy = _op_iy(s), ncyc::Int = _op_ncyc(s))
    m = _mrep(s); m === nothing && return
    o = m.op; io = m.out; met = _metric_variant(s.variant); b = met ? " " : ""
    lfirst && _table_off(s, 4) && return
    n = o.imgl - 1
    (!lfirst && n == 0) && return
    lfirst || ffmt(io, "(/)")
    ffmt(io, "(//T54,'ACTIVITY ',A8//'" * b * "STAND ID= ',A26,'    MGMT ID= ',A4,4X,A72//130('-'))", lfirst ? "SCHEDULE" : "SUMMARY ",
         rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4), rpad(first(s.control.title, 72), 72))
    if lfirst
        ffmt(io, "(/'" * b * "CYCLE  DATE  EXTENSION  KEYWORD   DATE  PARAMETERS:'/'" * b * "-----  ----  ---------  --------  ----  ',90('-'))")
    else
        ffmt(io, "(/'" * b * "CYCLE  DATE  EXTENSION  KEYWORD   DATE  ACTIVITY DISPOSITION  PARAMETERS:'/'" * b *
                 "-----  ----  ---------  --------  ----  ',20('-'),2X,68('-'))")
        d0 = o.idate[1:n]                                                 # listed by the date done, when done
        for i in 1:n; o.iact[i, 4] > 0 && (o.idate[i] = o.iact[i, 4]); o.iopsrt[i] = i; end
        # the running numbers, given out again in the order FVS reaches the consumers
        num = [i for i in 1:n if o.phase[i] != (0, 0)]; ord = get(m.e, :evt_ord, nothing); seq = sort(o.iseq[num])
        sort!(num; by = i -> (o.phase[i], ord === nothing ? 0 : get(ord, i, 9998), o.iseq[i]), alg = MergeSort)
        o.iseq[num] = seq
        _op_sort!(o, o.iopsrt, n)
        _op_cycl!(o, ncyc, iy)
        copyto!(o.idate, d0)
    end
    line = true
    for icy in 1:ncyc
        i1 = Int(o.imgpts[icy, 1])
        if i1 <= 0
            line && ffmt(io, "()")
            line = false
            ffmt(io, "(I4,I7)", icy, Int(iy[icy]))
            continue
        end
        line = true
        ffmt(io, "(/I4,I7)", icy, Int(iy[icy]))
        for ii in i1:Int(o.imgpts[icy, 2])
            i = Int(o.iopsrt[ii]); code = Int(o.iact[i, 1]); idt = Int(o.idate[i])
            j1 = Int(o.iact[i, 2]); j2 = Int(o.iact[i, 3])
            (ext, kw) = _oplist_key(s.variant, code)
            if code == 33                                                 # COMPUTE: the variable's name, its first parameter
                k = trunc(Int, o.parms[j1+1]); k > 500 && (k -= 500)
                ext = "CMPU"; kw = rpad(get(get(m.e, :ctstv5, Dict{Int,String}()), k, ""), 8); j2 = j1
            end
            p = j1 > 0 ? o.parms[j1:j2] : Float32[]
            if met && !isempty(p)
                x = get(_OPLIST_METRIC_X, code == 215 && o.parms[7] > 1f0 ? -215 : code, nothing)       # MCNVRT reads PARMS(7) of the store
                x === nothing || (p = Float32[p[j] * (j <= length(x) ? x[j] : 1f0) for j in eachindex(p)])
            end
            if lfirst
                ffmt(io, "(T16,A4,T25,A8,I6,((T41,8F11.4)))", ext, kw, idt, p...)
            else
                id = Int(o.iact[i, 4])
                id > 0 ? ffmt(io, "(T16,A4,T25,A8,I6,'  DONE IN',I5,((T63,6F11.4)))", ext, kw, idt, id, p...) :
                         ffmt(io, "(T16,A4,T25,A8,I6,2X,A20,((T63,6F11.4)))", ext, kw, idt, id == -1 ? "DELETED OR CANCELED " : "NOT DONE            ", p...)
                cheapo_activity!(s, kw, id, j1 > 0 ? o.parms[j1:j2] : Float32[])
            end
        end
    end
    ffmt(io, "(130('-'))")
    return
end

# fvs.f:154-183: the activities get their years and cycles, and are listed.
_op_ncyc(s) = max(Int(s.control.ncycle_eff), 1)
_op_iy(s) = s.control.cycle_year
function mr_schedule!(s)
    _mrep(s) === nothing && return
    iy = _op_iy(s); n = _op_ncyc(s)
    op_setup_acts!(s, iy)
    op_expand!(s, n, iy)
    mr_oplist!(s, true)
    op_cset!(s, 1)
    n40 = pop!(_mrep(s).e, :notre, nothing); n40 === nothing || write(_mrep(s).out, n40)      # NOTRE's FVS40 warnings
    return
end

# ── what became of each activity (OPFIND … OPDONE / OPDEL1), for the ACTIVITY SUMMARY ────────────────────────────────
# A new cycle (grincr.f: OPCSET) and the activities GRINCR reads before EVMON; once per cycle.
function mr_op_cycle!(s)
    m = _mrep(s); m === nothing && return
    ic = Int(s.control.cycle) + 1
    get(m.e, :op_cycle, 0) == ic && return
    m.e[:op_cycle] = ic
    op_cset!(s, ic)
    (m.op.stale || !isempty(m.op.moved)) && ppe_redate!(s)
    return
end
# GRINCR's SETSITE and PRMFROST, before EVMON: one an event schedules into its own cycle is never done.
function mr_op_setsite!(s)
    m = _mrep(s); m === nothing && return
    ic = Int(s.control.cycle) + 1
    get(m.e, :op_setsite, 0) == ic && return
    m.e[:op_setsite] = ic
    op_done_all!(s, Int(current_cycle_year(s)), 120)
    op_done_all!(s, Int(current_cycle_year(s)), 445)
    return
end
# EVMON's OPSCHD + OPINCR of one fired event (its first activity group)
function mr_op_event!(s, c, yr::Int)
    m = _mrep(s); m === nothing && return
    g = findfirst(x -> x === c, get(m.e, :events, s.control.conditionals)); g === nothing && return      # its place in the keyword file
    op_schd!(s, yr, _op_event_group(m.op, g))
    op_incr!(s, _op_iy(s), Int(s.control.cycle) + 1, _op_ncyc(s))
    return
end
# the first group (IEVACT row) of the g-th event
_op_event_group(o::OpCom, g::Int) = something(findfirst(x -> x[1] == g, o.ievact), 0)

# CUTS (cuts.f:397-429): the IACT row of each engine activity, matched code by code in date order.
_op_cut_code(ic::Integer) = ic == 1 ? 222 : ic < 200 ? 220 + Int(ic) : Int(ic)
# CUTS's entry (cuts.f:403-423), also in a cycle without cuts: the last MINHARV, then MISCPF
function mr_op_cuts_entry!(s)
    _mrep(s) === nothing && return
    yr = Int(current_cycle_year(s)); n = op_find!(s, 200); n > 0 && op_done!(s, n, yr)
    _op_mist(s) && op_done_all!(s, yr, 2002)
    return
end
function mr_cuts_open!(s, acts, yr::Integer)
    o = _opcom(s); o === nothing && return Int[]
    op_find!(s, 201, 202, 203, 206, (222:237)..., 248)
    idx = zeros(Int, length(acts)); seen = Dict{Int,Int}()
    for (i, a) in enumerate(acts)
        c = _op_cut_code(a.icflag); k = seen[c] = get(seen, c, 0) + 1
        for r in o.iptodo
            Int(o.iact[r, 1]) == c || continue
            k -= 1; k == 0 && (idx[i] = r; break)
        end
    end
    return idx
end
function mr_cut_done!(s, ops::Vector{Int}, i::Int, act, yr::Integer, ok::Bool, eff::Float32 = NaN32, opdone::Bool = false)
    (isempty(ops) || ops[i] == 0) && return
    o = _opcom(s); r = ops[i]; ic = Int(act.icflag)
    for q in o.iptodo; q == r && break; Int(o.iact[q, 1]) == 222 && Int(o.iact[q, 4]) == 0 && _op_mark!(o, Int(q), yr); end
    if !isnan(eff) && o.iact[r, 2] > 0                                    # OPCHPR (…,6,PRMS): PRMS as OPGET gave them, one changed
        j = (ic == 8 || ic == 12) ? 3 : 2
        p = zeros(Float32, 6); n = min(6, Int(o.iact[r, 3] - o.iact[r, 2]) + 1)
        for q in 1:n; p[q] = o.parms[o.iact[r, 2] + q - 1]; end
        p[j] = eff
        o.iact[r, 2] = o.impl; for v in p; o.parms[o.impl] = v; o.impl += 1; end; o.iact[r, 3] = o.impl - 1
    end
    (ok || ic == 1 || opdone) && _op_mark!(o, r, yr)                      # OPDONE; nothing cut then: OPDEL1 (cuts.f:1526)
    ok || ic == 1 || (o.iact[r, 4] = -1)
    ic == 1 && opdone && !ok && !isempty(o.iptodo) && (o.iact[o.iptodo[1], 4] = -1)      # the automatic pass has KUT = 1 (cuts.f:1849-1856, :1526)
    return
end
"THINAUTO is done once its parameters are saved (cuts.f:549-556), in its turn among the activities, also when another cut keeps it from thinning."
mr_op_autos!(s) = op_done_all!(s, Int(current_cycle_year(s)), 222)
function mr_cuts_cancel!(s, ops::Vector{Int})
    o = _opcom(s); o === nothing && return
    for r in ops; (r > 0 && o.iact[r, 1] > 222) && (o.iact[r, 4] = -1); end
    return
end

# EVTSTV (evtstv.f:576-645): the k-th COMPUTE definition of the engine is done (its first parameter becomes the value) or deleted.
function mr_op_compute!(s, code::Integer, k::Int, yr::Union{Nothing,Integer}, v::Float32; fm::Bool = false)
    m = _mrep(s); m === nothing && return
    o = m.op; rank = fm ? 99 : s.control.ev_phase == Int32(2) ? 50 : 10    # EVMON(1), EVMON(2) or FMMAIN's EVTSTV(IYR)
    # EVTSTV works through the COMPUTE and SQL cards of the cycle together, in date and card order (evtstv.f:579-645)
    if get(m.e, :evt_key, nothing) != (o.cyc, rank)
        m.e[:evt_key] = (o.cyc, rank); op_find!(s, 33, 101, 102)
        m.e[:evt_todo] = Dict{Int,Int}(Int(k) => j for (j, k) in enumerate(o.iptodo) if o.phase[k] != (o.cyc, rank))   # not what an event of this call scheduled
    end
    n = op_find!(s, code); n == 0 && return
    i = 1
    if code == 33
        nm = String(s.control.compute_defs[k][2]); tab = get(m.e, :ctstv5, Dict{Int,String}())
        i = something(findfirst(j -> (x = trunc(Int, o.parms[o.iact[o.iptodo[j], 2]+1]); rstrip(get(tab, x > 500 ? x - 500 : x, "")) == nm), 1:n), 0)
        i == 0 && return
    end
    yr === nothing && (op_del!(s, i); return)                              # a run may start in year 0
    code == 33 && (o.parms[o.iact[o.iptodo[i], 2]] = v)
    a = Int(o.iptodo[i]); op_done!(s, i, yr; rank)
    get!(() -> Dict{Int,Int}(), m.e, :evt_ord)[a] = get(m.e[:evt_todo], a, 9998)
    return
end
# DGDRIV, HTGF, REGENT, GRINCR's FIXDG / FIXHTG, MORTS and FFERT (grincr.f:440-575): every request of the cycle is used.
function mr_op_growth!(s)
    m = _mrep(s); m === nothing && return
    yr = Int(current_cycle_year(s))
    for c in (82, 91, 92, 93, 96, 98, 99, 94, 97); op_done_all!(s, yr, c); end
    n = op_find!(s, 260); n > 0 && (op_done!(s, n, yr); for i in 1:n-1; op_del!(s, i); end)
    op_done_all!(s, yr, 110, 111)
    return
end
# CROWN (each activity in its own year) and CWIDTH at the end of GRADD
function mr_op_crown!(s)
    _mrep(s) === nothing && return
    # mistoe.f:522 `IF(DMFLAG) CALL MISMRT`: a MISTMORT card due while no host is infected is neither done nor taken
    (get(_mrep(s).e, :mistoe, -1) == Int(s.control.cycle) && s.control.dm_flag) &&
        op_done_all!(s, Int(current_cycle_year(s)), 2003)
    t = s.trees; live = t.n > 0 && any(i -> t.tpa[i] > 0f0, 1:t.n)         # crown.f returns first when ITRN = 0 or TPROB ≤ 0
    live && for i in 1:op_find!(s, 81); op_done!(s, i, op_get(s, i)[2]); end
    return
end
# The dwarf mistletoe model (mistoe/): misdgf.f / mishgf.f at the first tree of DGDRIV / HTGF, then mistoe.f → misinf.f → mismrt.f
# (nothing without trees, mistoe.f ITRN = 0). `mr_op_mist!` runs before the growth.
_op_mist(s) = _mrep(s) !== nothing && _dm_report_variant(s.variant)
function mr_op_mist!(s)
    (_op_mist(s) && s.trees.n > 0) || return
    yr = Int(current_cycle_year(s))
    for c in (2005, 2004, 2001, 2006); op_done_all!(s, yr, c); end
    _mrep(s).e[:mistoe] = Int(s.control.cycle)
    return
end
# COMCUP (comcup.f:75-132): the last COMPRESS counts, when it asks for fewer records than there are
function mr_op_compress!(s)
    _mrep(s) === nothing && return
    n = op_find!(s, 250); n == 0 && return
    for i in 1:n-1; op_del!(s, i); end
    trunc(Int, op_get(s, n)[3][1]) < s.trees.n ? op_done!(s, n, Int(current_cycle_year(s))) : op_del!(s, n)
    return
end
# ESTAB's PLANT and NATURAL requests (estab.f:406-420, :972-984, :1478-1487)
function mr_op_plants!(s)
    estab_plants_done!(s)
    _mrep(s) === nothing && return
    o = _opcom(s); n = op_find!(s, 430, 431); mode = false; ops = Tuple{Int,Int,Any,Int}[]
    for i in 1:n
        (_, idt, p) = op_get(s, i)
        ((length(p) >= 2 ? p[2] : 0f0) <= 0.001f0 || (length(p) >= 3 ? p[3] : 0f0) <= 0.001f0) && (op_del!(s, i); continue)
        mode = true; k = Int(o.iptodo[i])
        1f0 <= p[1] < nspecies(s.variant) + 1 || (op_del!(s, i); continue)       # estab.f:438 no such species: cancelled
        push!(ops, (k, Int(o.iseq[k]), o.phase[k], unsafe_trunc(Int, p[1])))
        op_done!(s, i, idt)
    end
    _mrep(s).e[:plant_ops] = ops; _mrep(s).e[:plant_mode] = mode
    return _mr_iplant!(s)
end
# IPLANT(species)=1 (MODE=1); all species (0) and a group (< 0) set no IPLANT of the list
_mr_iplant!(s) = (e = _mrep(s).e; e[:plants] = (e[:plant_mode], sort!(unique!([q[4] for q in e[:plant_ops] if 1 <= q[4] <= nspecies(s.variant)]))); nothing)
"The last `ncan` PLANT/NATURAL requests were cancelled on a plot with 99 trees (estab.f:979-984 OPDEL1, :1067-1071)."
function plants_cancelled!(s::StandState, ncan::Int)
    rcdset!(s, 1)
    s.variant isa Union{BritishColumbia,Ontario} && rpt(s, "(/' ******** WARNING:',I4,' PLANT OR NATURAL REQUESTS WERE CANCELED BECAUSE THERE WERE TOO MANY.')", ncan)
    s.variant isa Union{BritishColumbia,Ontario} || rpt(s, "(/'******** WARNING:',I4,' PLANT OR NATURAL REQUESTS WERE CANCELED BECAUSE THERE WERE TOO MANY.')", ncan)
    estab_plants_done!(s; ncan)
    _mrep(s) === nothing && return
    o = _opcom(s); ops = _mrep(s).e[:plant_ops]
    for _ in 1:min(ncan, length(ops)); (k, q, ph, _) = pop!(ops); o.iact[k, 4] = -1; o.iseq[k] = q; o.phase[k] = ph; end
    return _mr_iplant!(s)
end
# PRTRLS (prtrls.f:88-192) for TREELIST (1), CUTLIST (2), ATRTLIST (3); FVSSTD(1), with (3) FVSSTD(2) (fvsstd.f:103-156).
function mr_op_lists!(s, iwho::Int, icyc::Int; lstart::Bool = false)
    m = _mrep(s); m === nothing && return
    c = s.control; iy = _op_iy(s); jyr = Int(iwho == 1 ? iy[lstart ? 1 : icyc+1] : iy[icyc])
    tem = get!(() -> zeros(Float32, 6), m.e, :prtrls_tem); fill!(tem, 0f0)
    n = op_find!(s, (80, 199, 198)[iwho]); seen = Any[]; due = Vector{Float32}[]; nfst = 0
    dbonly = iwho == 1 ? (c.dbs_treelist && c.dbs_treelist_mode == 2) : iwho == 2 ? (c.dbs_cutlist && c.dbs_cutlist_mode == 2) :
             (c.dbs_atrtlist && c.dbs_atrtlist_mode == 2)
    for i in 1:n
        p = op_get(s, i)[3]; np = length(p)
        for j in 1:min(np, 6); tem[j] = p[j]; end
        if n > 1
            key = (tem[1], tem[2], tem[3], tem[4], tem[6])
            key in seen && continue
            length(seen) < 5 && push!(seen, key)
        end
        k3 = np >= 3 ? tem[3] : 0f0
        if lstart
            k3 == 1f0 && continue
            k3 == 2f0 && op_done!(s, i, jyr; rank = -6)                       # before the options of cycle 1
        else
            k3 == 2f0 && continue
            op_done!(s, i, iwho == 1 ? jyr - 1 : jyr)
        end
        dbonly && break
        push!(due, copy(tem))
    end
    nreq = iwho == 2 ? 0 : op_find!(s, 204)
    for i in 1:nreq
        p = op_get(s, i)[3]; k = isempty(p) ? 0f0 : p[1]
        k == (lstart ? 1f0 : 2f0) || (nfst += 1)
        iwho == 1 && (lstart ? (k == 2f0 && op_done!(s, i, jyr; rank = -5)) : (k == 2f0 || op_done!(s, i, jyr - 1)))
    end
    m.e[:lists_due] = (due, nfst, iwho != 2 && nreq > 0)                          # written by mr_tree_lists!
    return
end
# After GRADD (fvs.f:404-427): RESAGE, then the lists
function mr_op_cycle_end!(s, icyc::Int)
    _mrep(s) === nothing && return
    n = op_find!(s, 443); n > 0 && op_done!(s, n, Int(_op_iy(s)[icyc+1]) - 1)
    mr_op_lists!(s, 1, icyc)
    return
end
# CRATET's CROWN call for missing crowns runs with the cycle-1 pointers set (fvs.f:179)
function mr_op_inventory!(s)
    _mrep(s) === nothing && return
    if s.control.crn_lstart_pass && s.trees.n > 0
        for i in 1:op_find!(s, 81); op_done!(s, i, op_get(s, i)[2]; rank = -9); end
    end
    # MISPRT's MISMRT(.FALSE.) (fvs.f:337, ICYC = 0): the MISTMORT cards of cycle 1 are done in IY(0), which is ITRN in COMMON /CONTRL/
    (_op_mist(s) && any(i -> s.trees.dmr[i] > 0, 1:s.trees.n)) && op_done_all!(s, s.trees.n, 2003; rank = -7)
    mr_op_lists!(s, 1, 1; lstart = true)
    return
end
