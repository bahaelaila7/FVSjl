# =============================================================================
# nsvb.jl — NVEL NSVB (National Scale Volume & Biomass) as FVS runs it under the FIAVBC keyword (LFIANVB).
#
#   fvsvol.f NATCRS → VOLINITNVB (volinit.f:694-) → NVBC (nsvb.f:20-636)
#
# FIAVBC (initre.f:6164 opt 147) sets METHC=10 for every species; SITSET's NVBEQDEF (fiavbc/nvbeqdef.f) builds the
# 'NVB'//division//spcd equation; the CF call of NATCRS (fvsvol.f:281) passes CTYPE = CFCTYPE = 'I' (FIA merch rules,
# MRCHLMTS 0), and VOLINITNVB routes the NVB equation to NVBC, whose VOL(1)/VOL(4)/VOL(7) are the total / sawlog /
# topwood cubic and whose DRYBIO(15) are the biomass components vols.f stores (ie/vols.f:210-266, BIOMAS = BIODRYIN).
#
# The shared kernels (CALC_EQVW forms, CalcRatio, taper bisection, NUMLOG/SEGMNT bucking, table loaders) live in
# cr_nvb_vol.jl; this file adds the full-table first-match coefficient lookup (SPEQCOEF/JKEQCOEF/OTEQCOEF), the
# biomass tables S6-S9 + the WDBKWT species reference (NVB_RefSpcData), MRULES, and the NVBC orchestration.
# =============================================================================

# One NVEL coefficient table (tablesK.inc): SPcoef rows in DATA order + the 9 Jenkins-group rows.
struct _NsvbTable
    rows::Vector{NTuple{13,Float32}}          # SPCD, DIVISION, STDORGCD, equation, a, a0, a1, b, b0, b1, b2, c, c1
    byspcd::Dict{Int,Vector{Int}}             # row indices per SPCD, DATA order (SPEQCOEF scans in order)
    jk::Vector{NTuple{5,Float32}}             # JKcoef(9,5): SPGRPCD, equation, a, b, c
end

const _NSVB_TABLES = Dict{String,_NsvbTable}()
const _NSVB_LOCK = ReentrantLock()

function _nsvb_table(name::AbstractString)::_NsvbTable
    lock(_NSVB_LOCK) do
        get!(_NSVB_TABLES, name) do
            dir = joinpath(@__DIR__, "..", "..", "data", "centralrockies", "nvb")
            rows = NTuple{13,Float32}[]
            for (li, line) in enumerate(eachline(joinpath(dir, name * ".csv")))
                li == 1 && continue
                f = split(line, ',')
                push!(rows, ntuple(k -> parse(Float32, f[k]), 13))
            end
            by = Dict{Int,Vector{Int}}()
            for (k, r) in enumerate(rows); push!(get!(by, round(Int, r[1]), Int[]), k); end
            jk = NTuple{5,Float32}[]
            for (li, line) in enumerate(eachline(joinpath(dir, name * "_jk.csv")))
                li == 1 && continue
                f = split(line, ',')
                push!(jk, ntuple(k -> parse(Float32, f[k]), 5))
            end
            _NsvbTable(rows, by, jk)
        end
    end
end

# WDBKWT (wdbkwtdata.inc): FIA SPCD, soft(0)/hard(1), Jenkins SPGRPCD, wood dry wt (WDSG), …, carbon ratio (col 12).
const _NSVB_WDBKWT = Ref{Union{Nothing,Tuple{Vector{NTuple{12,Float32}},Int}}}(nothing)
function _nsvb_wdbkwt()
    r = _NSVB_WDBKWT[]
    r === nothing || return r
    lock(_NSVB_LOCK) do
        _NSVB_WDBKWT[] === nothing || return _NSVB_WDBKWT[]
        rows = NTuple{12,Float32}[]; cnt999 = 0
        for line in eachline(joinpath(@__DIR__, "..", "..", "data", "centralrockies", "nvb", "wdbkwt.csv"))
            if startswith(line, "#")
                m = match(r"CNT999=(\d+)", line); m === nothing || (cnt999 = parse(Int, m[1])); continue
            end
            startswith(line, "spcd") && continue
            f = split(line, ',')
            push!(rows, ntuple(k -> parse(Float32, f[k]), 12))
        end
        _NSVB_WDBKWT[] = (rows, cnt999)
    end
    return _NSVB_WDBKWT[]
end

# The WDBKWT binary search shared by NVB_RefSpcData / JKSPGRP / JENKINS (nsvb.f:1468-1481): HALF=(LAST−FIRST+1)/2+FIRST.
function _nsvb_wdbk_find(spcd::Int, first::Int, last::Int)::Int
    w, _ = _nsvb_wdbkwt()
    done = 0
    while done == 0
        half = (last - first + 1) ÷ 2 + first
        v = round(Int, w[half][1])
        if v == spcd
            done = half
        elseif first == last
            done = -1
        elseif v < spcd
            first = half
        else
            last = half - 1
        end
    end
    return done
end

"""NVB_RefSpcData (nsvb.f:1455-1512): (SFTHRD, SPGRPCD, WDSG, CF) for FIA species `spcd` (≥10); a miss uses the
species-999 row (CNT999)."""
function nsvb_refspc(spcd::Int)
    w, cnt999 = _nsvb_wdbkwt()
    first = 1; last = cnt999
    spcd > 999 && (first = cnt999 + 1; last = length(w))
    done = _nsvb_wdbk_find(spcd, first, last)
    r = done > 0 ? w[done] : w[cnt999]
    wdsg = r[4] == 0f0 ? w[cnt999][4] : r[4]
    return (round(Int, r[2]), round(Int, r[3]), wdsg, r[12])
end

"""vols.f:211-217 CARBFACTOR: the FIRST WDBKWT row whose SPCD equals the tree's FIA code (a linear scan over all
TOTSPC rows); `nothing` when no row matches (CARBFACTOR then keeps its previous value)."""
function nsvb_carbfactor(ifiasp::Int)
    w, _ = _nsvb_wdbkwt()
    @inbounds for r in w
        round(Int, r[1]) == ifiasp && return r[12]
    end
    return nothing
end

# SPEQCOEF (nsvb.f:963-1008) on the VOLEQ text: SPCD = VOLEQ(8:10); VOLEQ(5:7) non-digits read as '0'; DIVISION =
# VOLEQ(5:6)·10 (+1000 for 'M' in col 4); STDORG = 1 for an 11-char 'P' equation. First row with SPCD and (DIVISION,
# STDORG) or (0, STDORG), in DATA order.
function _nsvb_speqcoef(tbl::_NsvbTable, voleq::AbstractString)
    spcd = something(tryparse(Int, strip(voleq[8:10])), 0)
    dg(ch) = ('0' <= ch <= '9') ? Int(ch - '0') : 0
    div = (dg(voleq[5]) * 10 + dg(voleq[6])) * 10
    voleq[4] == 'M' && (div += 1000)
    stdorg = (length(rstrip(voleq)) == 11 && voleq[11] == 'P') ? 1 : 0
    idx = get(tbl.byspcd, spcd, nothing)
    idx === nothing && return nothing
    for k in idx
        r = tbl.rows[k]
        if (round(Int, r[2]) == div && round(Int, r[3]) == stdorg) || (r[2] == 0f0 && round(Int, r[3]) == stdorg)
            return r
        end
    end
    return nothing
end

# JKEQCOEF (nsvb.f:899): the first JKcoef row with SPGRPCD; `nothing` ⇒ equation 0.
function _nsvb_jkeqcoef(tbl::_NsvbTable, spgrpcd::Int)
    for r in tbl.jk
        round(Int, r[1]) == spgrpcd && return r
    end
    return nothing
end

# Coefficients CALC_EQVW / NVB_GetRatioCOEF use: SPEQCOEF, else the Jenkins group (eqn,a,b,c), else the table's LAST
# row (OTEQCOEF, species 999). Returns (eqn, a, a0, a1, b, b0, b1, b2, c, c1).
function _nsvb_coef(tbl::_NsvbTable, voleq::AbstractString, spgrpcd::Int)
    r = _nsvb_speqcoef(tbl, voleq)
    if r === nothing || round(Int, r[4]) == 0
        jk = _nsvb_jkeqcoef(tbl, spgrpcd)
        if jk !== nothing && round(Int, jk[2]) != 0
            return (round(Int, jk[2]), jk[3], 0f0, 0f0, jk[4], 0f0, 0f0, 0f0, jk[5], 0f0)
        end
        r = tbl.rows[end]
    end
    return (round(Int, r[4]), r[5], r[6], r[7], r[8], r[9], r[10], r[11], r[12], r[13])
end

"""CALC_EQVW (nsvb.f:813-855): volume/weight from table `name` for VOLEQ. Returns (VW, ERRFLG): D<1 ⇒ ERRFLG 3,
H<5 ⇒ 4 (VW untouched = 0); a Jenkins-group VOLEQ species (1..9) uses JKEQCOEF directly."""
function nsvb_eqvw(name::AbstractString, voleq::AbstractString, d::Float32, h::Float32, spgrpcd::Int, wdsg::Float32)
    d < 1f0 && return (0f0, 3)
    h < 5f0 && return (0f0, 4)
    tbl = _nsvb_table(name)
    spcd = something(tryparse(Int, strip(voleq[8:10])), 0)
    if 0 < spcd < 10
        jk = _nsvb_jkeqcoef(tbl, spcd)
        jk === nothing && return (0f0, 0)
        return (_nvb_calcvolwt(spcd, d, h, round(Int, jk[2]), jk[3], 0f0, 0f0, jk[4], 0f0, 0f0, 0f0, jk[5], 0f0, wdsg), 0)
    end
    e, a, a0, a1, b, b0, b1, b2, c, c1 = _nsvb_coef(tbl, voleq, spgrpcd)
    return (_nvb_calcvolwt(spcd, d, h, e, a, a0, a1, b, b0, b1, b2, c, c1, wdsg), 0)
end

# NVB_GetRatioCOEF (nsvb.f:1094) / NVB_GetRatioCOEFob (:1115): the ratio-equation (a, b) of table `name`.
function nsvb_ratio_coef(name::AbstractString, voleq::AbstractString, spgrpcd::Int)
    e, a, _, _, b, _ = _nsvb_coef(_nsvb_table(name), voleq, spgrpcd)
    return (a, b)
end

"""MRULES (mrules.f:18-458) for the NSVB call: (COR, EVOD, OPT, MAXLEN, MINLEN, MERCHL, MINLENT, TRIM, MTOPP, MTOPS,
STUMP) by region, with the ≤0 defaults and the final MTOPS≤MTOPP clamp. FVS passes MRULFLG=0 (no MRULEMOD override)."""
function nsvb_mrules(regn::Int, voleq::AbstractString, dbhob::Float32, mtopp::Float32, mtops::Float32,
                     stump::Float32, prod::AbstractString)
    mdl = voleq[4:6]; nvb = voleq[1:3] == "NVB"
    cor = 'Y'; evod = 2; opt = 22; maxlen = 16f0; minlen = 2f0; minlent = 2f0; trim = 0.5f0; merchl = 8f0
    if regn == 1
        if uppercase(mdl) in ("FW2", "FW3") || nvb
            minlent = 16f0
            stump <= 0f0 && (stump = 1f0); mtopp <= 0f0 && (mtopp = 5.6f0); mtops <= 0f0 && (mtops = 4f0)
            prod == "08" && (merchl = 16f0; minlen = 16f0)
        else
            maxlen = 20f0; minlen = 10f0; minlent = 2f0; opt = 12; merchl = 10f0
            stump <= 0f0 && (stump = 1f0); mtopp <= 0f0 && (mtopp = 5.6f0); mtops <= 0f0 && (mtops = 4f0)
        end
    elseif regn == 2 || regn == 4 || regn == 5
        stump <= 0f0 && (stump = 1f0); mtopp <= 0f0 && (mtopp = 6f0); mtops <= 0f0 && (mtops = 4f0)
    elseif regn == 3
        if prod == "01" || prod == "08"
            minlen = 10f0; minlent = 10f0
            (prod == "01" && stump <= 0f0) && (stump = 1f0)
            (prod == "01" && mtopp <= 0f0) && (mtopp = 6f0)
            mtops <= 0f0 && (mtops = 4f0)
            merchl = 10f0
            if prod == "08"
                stump <= 0f0 && (stump = 0.5f0); mtopp <= 0f0 && (mtopp = 4f0)
            end
        elseif prod == "14"
            minlen = 10f0; minlent = 10f0
            stump <= 0f0 && (stump = 0.5f0); mtopp <= 0f0 && (mtopp = 4f0); mtops <= 0f0 && (mtops = 1f0)
            merchl = 10f0
        elseif prod == "20"
            stump <= 0f0 && (stump = 0.5f0); mtopp <= 0f0 && (mtopp = 1f0); mtops <= 0f0 && (mtops = 1f0)
        elseif prod == "07"
            minlent = 4f0; minlen = 4f0
            stump <= 0f0 && (stump = 0.5f0); mtopp <= 0f0 && (mtopp = 2f0); mtops <= 0f0 && (mtops = 2f0)
        else
            minlen = 10f0; minlent = 10f0
            stump <= 0f0 && (stump = 0.5f0); mtopp <= 0f0 && (mtopp = 4f0); mtops <= 0f0 && (mtops = 4f0)
            merchl = 10f0
        end
        stump <= 0f0 && (stump = 1f0); mtopp <= 0f0 && (mtopp = 6f0); mtops <= 0f0 && (mtops = 4f0)
    elseif regn == 6 || regn == 11
        cor = 'N'; opt = 23
        stump <= 0f0 && (stump = 0f0); mtopp <= 0f0 && (mtopp = 2f0); mtops <= 0f0 && (mtops = 2f0)
    elseif regn == 7
        cor = 'N'; opt = 23
        stump <= 0f0 && (stump = 1f0)
        mtopp <= 0f0 && (mtopp = Float32(round(0.184f0 * dbhob + 2.24f0, RoundNearestTiesAway)))
        mtops <= 0f0 && (mtops = 2f0)
    elseif regn == 8 && (mdl == "CLK" || nvb)
        maxlen = 8f0; merchl = 8f0; prod == "08" && (merchl = 12f0)
        spp = something(tryparse(Int, strip(voleq[8:10])), 0)
        mtopp <= 0f0 && (mtopp = prod == "08" ? 0.1f0 : (spp < 300 ? 7f0 : 9f0))
        mtops <= 0f0 && (mtops = 4f0)
        trim = 0.3f0
        stump <= 0f0 && (stump = prod == "01" ? 1f0 : 0.5f0)
    elseif regn == 9 && (mdl == "CLK" || nvb)
        maxlen = 8f0; minlent = 4f0; merchl = 8f0
        spp = something(tryparse(Int, strip(voleq[8:10])), 0)
        mtopp <= 0f0 && (mtopp = spp < 300 ? 7.6f0 : 9.6f0)
        mtops <= 0f0 && (mtops = 4f0)
        trim = 0.3f0
        stump <= 0f0 && (stump = prod == "01" ? 1f0 : 0.5f0)
    elseif regn == 10
        minlen = 8f0; minlent = 8f0; opt = 23
        stump <= 0f0 && (stump = 1f0); mtopp <= 0f0 && (mtopp = 6f0); mtops <= 0f0 && (mtops = 4f0)
    else
        stump <= 0f0 && (stump = 1f0); mtopp <= 0f0 && (mtopp = 6f0); mtops <= 0f0 && (mtops = 4f0)
    end
    mtops > mtopp && (mtops = mtopp)                                   # mrules.f:456
    return (cor, evod, opt, maxlen, minlen, merchl, minlent, trim, mtopp, mtops, stump)
end

# NVB_HT2TOPDob (nsvb.f:677-694): height to the outside-bark top `topd` on the Table-S4 taper of Vob, floored at 5 ft
# (2025/05/02) when the top is below DBH.
function _nsvb_ht2topdob(voleq::AbstractString, dbhob::Float32, httot::Float32, vob::Float32, topd::Float32,
                         spgrpcd::Int)::Float32
    a, b = nsvb_ratio_coef("s4_ratio_ob", voleq, spgrpcd)
    ht2 = _nvb_ht2topd(vob, a, b, httot, topd)
    (ht2 < 5f0 && topd < dbhob) && (ht2 = 5f0)
    return ht2
end

# DecayDenProp (nsvb.f:1575-1614): (DenProp, DeadCF) for a dead tree's decay class (unchanged for a class outside 1-5).
function _nsvb_decay_denprop(sfthrd::Int, decaycd::Int, denprop::Float32, deadcf::Float32)
    if sfthrd == 0
        decaycd == 1 ? (0.97f0, 0.501f0) : decaycd == 2 ? (1f0, 0.504f0) : decaycd == 3 ? (0.92f0, 0.506f0) :
        decaycd == 4 ? (0.55f0, 0.52f0) : decaycd == 5 ? (0.55f0, 0.527f0) : (denprop, deadcf)
    else
        decaycd == 1 ? (0.99f0, 0.47f0) : decaycd == 2 ? (0.8f0, 0.473f0) : decaycd == 3 ? (0.54f0, 0.481f0) :
        decaycd == 4 ? (0.43f0, 0.48f0) : decaycd == 5 ? (0.43f0, 0.472f0) : (denprop, deadcf)
    end
end

const _NVB_ECOPROV = Ref{Union{Nothing,NTuple{3,Dict{Int,Int}}}}(nothing)
const _NVB_AVGCR = Ref{Union{Nothing,Vector{Tuple{Int,Float32,Float32}}}}(nothing)
_nvb_csv(f) = (split(l, ',') for l in Iterators.drop(eachline(joinpath(@__DIR__, "..", "..", "data", "centralrockies", "nvb", f)), 1))

# NVB_EcoProv (nsvb.f:1304-1376): the ecological province of a national forest district, else the forest's, else the region's, else 0.
function _nvb_ecoprov(regn::Int, forst::Int, dist::Int)::Int
    if _NVB_ECOPROV[] === nothing
        t = (Dict{Int,Int}(), Dict{Int,Int}(), Dict{Int,Int}())
        for r in _nvb_csv("ecoprov.csv")
            t[r[1] == "district" ? 1 : r[1] == "forest" ? 2 : 3][parse(Int, r[2])] = parse(Int, r[3])
        end
        _NVB_ECOPROV[] = t
    end
    d, f, r = _NVB_ECOPROV[]
    return get(d, regn * 10000 + forst * 100 + dist, get(f, regn * 100 + forst, get(r, regn, 0)))
end

# NVB_AvgCR (nsvb.f:1252-1277): the average crown ratio of the division (Table S11), last row for division 0 or one without a row.
function _nvb_avgcr(prov::Int, spcd::Int)::Float32
    _NVB_AVGCR[] === nothing &&
        (_NVB_AVGCR[] = [(parse(Int, r[1]), parse(Float32, r[2]), parse(Float32, r[3])) for r in _nvb_csv("avgcr.csv")])
    t = _NVB_AVGCR[]
    k = prov == 0 ? nothing : findfirst(x -> x[1] == prov, t)
    row = t[k === nothing ? length(t) : k]
    return (spcd < 300 ? row[3] : row[2]) / 100f0
end

# NVB_BrchRem (nsvb.f:1282-1302). FVS passes the live tree's ICR (0 ⇒ 1); it is negative after a top kill or a fire
# (htgstp.f:189, fmkill.f:92-94), which selects the average crown of the ecological province `prov`.
function _nsvb_brchrem(brkht::Float32, httot::Float32, cr::Float32, prov::Int, spcd::Int)::Float32
    if cr > 0f0
        cr >= 1f0 && (cr = cr / 100f0)
        crh = (httot - brkht * (1f0 - cr)) / httot
        br = (brkht - httot * (1f0 - crh)) / (httot * crh)
    else
        crh = _nvb_avgcr(prov, spcd)
        crownlen = httot * crh
        br = (crownlen - (httot - brkht)) / crownlen
    end
    br <= 0.01f0 && (br = 0f0)
    return br
end

# Fortran NINT / ANINT (round half away from zero) on REAL*4.
@inline _fvb_nint(x::Float32) = Float32(round(x, RoundNearestTiesAway))

"""NVB_CalcLOGVOL (nsvb.f:1140-1186), cubic leg: for logs I = LOGST+1 … LOGST+NUMSEG (lengths `loglen[I−LOGST]`), HT2 +=
TRIM + LOGLEN; DIB = NVB_CalcDiaAtHT(Vtotob2, aOB, bOB, HTTOT, HT2)·Ib2ObRatio; LOGDIA(I+1,1) = NINT(DIB);
LOGCV = .00272708·(DIBL²+DIBS²)·LOGLEN; TOTLOGV += LOGCV; LOGVOL(4,I) = ANINT(LOGCV·10)/10; DIBL = DIBS. (The Scribner /
International legs feed VOL(2)/(10)/(12), which FVS's NATCRS does not read from the NSVB cubic call.)
Returns (HT2, DIBL, TOTLOGV)."""
function _nvb_calclogvol!(ldia, lvol, logst::Int, numseg::Int, dibl::Float32, ht2::Float32, vob::Float32, trim::Float32,
                          httot::Float32, loglen, aob::Float32, bob::Float32, rat::Float32, totlogv::Float32)
    @inbounds for k in 1:numseg
        i = logst + k
        ht2 = ht2 + trim + loglen[k]
        dibs = _fvb_nint(_nvb_diaatht(vob, aob, bob, httot, ht2) * rat)
        ldia[i] = dibs
        logcv = 0.00272708f0 * (dibl * dibl + dibs * dibs) * loglen[k]
        totlogv = totlogv + logcv
        lvol[i] = Float32(round(logcv * 10f0, RoundNearestTiesAway)) / 10f0
        dibl = dibs
    end
    return (ht2, dibl, totlogv)
end

"""
    nvbc_fia!(drybio, voleq, regn, dbhob, httot, mtopp, mtops, stump, prod, brkht, live, cr, cull, decaycd, fiaspcd)
        -> (vol1, vol4, vol7, ht1prd, ht2prd)

NVBC (nsvb.f:20-636) called from VOLINITNVB with HT1PRD = HT2PRD = 0 and BRKHTD = 0 (fvsvol.f:281-287), for the cruise
type `ctype` = CFCTYPE: 'I' (FIA, FIAVBC field 1 = 0: the stump-to-top ratio volumes, nsvb.f:346/416/504) or 'F' (FVS,
field 1 = 1: the merch tops converted to outside bark and VOL(4)/VOL(7) = the VolFactor-rescaled log sums); 'B' is what
VOLINITNVB makes of 'F' behind a non-NVB equation (ratio volumes, outside-bark tops). Fills `drybio`
(DRYBIO(1:15), dry lb) and returns the sound total / sawlog / topwood cubic (VOL(1), VOL(4), VOL(7)) and the merch
heights. `prov` = NVB_EcoProv (nsvb.f:226, VOLEQ carries none). `logs` (optional) receives ECVOL's cubic pairs (LOGDIA(k+1,1), LOGVOL(4,k)) of the bucked logs (ecvol.f:42-50).
A CALC_EQVW failure (D < 1 or H < 5) returns all zeros, as FVS's ERRFLG RETURN does.
"""
function nvbc_fia!(drybio::AbstractVector{Float32}, voleq::AbstractString, regn::Int, dbhob::Float32, httot::Float32,
                   mtopp::Float32, mtops::Float32, stump::Float32, prod::AbstractString, brkht::Float32, live::Char,
                   cr::Float32, cull::Float32, decaycd::Int, fiaspcd::Int; ctype::Char = 'I', logs = nothing, prov::Int = 0, out = nothing)
    fill!(drybio, 0f0)
    logs === nothing || empty!(logs)
    z = (0f0, 0f0, 0f0, 0f0, 0f0)
    voleq = rpad(voleq, 11)
    voleq[1:3] == "NVB" || return z                                   # nsvb.f:66 ERRFLG 1
    # nsvb.f:71-78: an EcoProv digit in col 7 is read then zeroed (NVBEQDEF's division always ends in '0')
    voleq[7] != '0' && (voleq = voleq[1:6] * "0" * voleq[8:end])
    all(i -> '0' <= voleq[i] <= '9', 7:10) || return z               # nsvb.f:79-84
    fiaspcd == 2042 && (fiaspcd = 42); fiaspcd == 2098 && (fiaspcd = 98)
    fiaspcd == 2242 && (fiaspcd = 242); fiaspcd == 2263 && (fiaspcd = 263)
    # nsvb.f:150-163: SPCD = FIASPCD, else from VOLEQ — cols 8-11 when col 11 is a digit (a 4-digit species), else 8-10
    eq4 = length(rstrip(voleq)) == 11 && '0' <= voleq[11] <= '9'
    spcd = fiaspcd > 0 ? fiaspcd : something(tryparse(Int, strip(eq4 ? voleq[8:11] : voleq[8:10])), 0)
    spcd == 204 && (spcd = 202)
    spcd < 10 && return z                                             # ERRFLG 6 (Jenkins SPGRP needs the FIA code)
    (live == 'D' && decaycd == 0) && (decaycd = 3)                    # nsvb.f:172
    sfthrd, spgrpcd, wdsg, cf = nsvb_refspc(spcd)
    if eq4                                                            # nsvb.f:181-195: reset a 4-digit-species VOLEQ
        if spcd > 999                                                 # 'NVB000000'//JKSPGRP (I1: a group ≥ 10 → '*')
            voleq = rpad("NVB000000" * (0 <= spgrpcd <= 9 ? string(spgrpcd) : "*"), 11)
        else                                                          # SPC = I3 of SPCD (≥ 10 here)
            spc = lpad(string(spcd), 3)
            voleq = rpad(spcd < 100 ? voleq[1:7] * "0" * spc[2:3] : voleq[1:7] * spc, 11)
        end
    end
    cor, evod, opt, maxlen, minlen, merchl, minlent, trim, mtopp, mtops, stump =
        nsvb_mrules(regn, voleq[1:10], dbhob, mtopp, mtops, stump, prod)
    mtops > mtopp && (mtops = mtopp)                                  # nsvb.f:200
    httot <= 0f0 && return z                                          # ERRFLG 4 (BRKHTD = 0 from FVS)
    brkht < 4.5f0 && (brkht = 0f0)
    rrem = 1f0; brchrem = 1f0
    if brkht > 0f0
        a5, b5 = nsvb_ratio_coef("s5_ratio", voleq, spgrpcd)
        rrem = _nvb_calcratio(httot, brkht, a5, b5)
        (live == 'L' && cr == 0f0) && (cr = 1f0)
        brchrem = _nsvb_brchrem(brkht, httot, cr, prov, spcd)
    end
    culldenprop = sfthrd == 0 ? 0.92f0 : 0.54f0                       # nsvb.f:238-240
    denprop = 1f0; rembkprop = 1f0; rembrchprop = 1f0; deadcf = 0f0
    (live == 'L' && decaycd > 0) && (decaycd = 0)
    if decaycd > 0
        decaycd == 2 && (rembkprop = 0.8f0; rembrchprop = 0.5f0)
        decaycd == 3 && (rembkprop = 0.5f0; rembrchprop = 0.1f0)
        decaycd == 4 && (rembkprop = 0.2f0; rembrchprop = 0f0)
        decaycd == 5 && (rembkprop = 0f0; rembrchprop = 0f0)
        denprop, deadcf = _nsvb_decay_denprop(sfthrd, decaycd, denprop, deadcf)
    end
    # (1) total stem wood volume inside bark
    vtotib, err = nsvb_eqvw("s1_ib", voleq, dbhob, httot, spgrpcd, wdsg)
    err > 0 && return z
    vtotib <= 0f0 && return z
    cullk = 1f0 - cull / 100f0
    vtotibsound = vtotib * rrem * cullk
    vibmiss = vtotib * (1f0 - rrem)
    # (2)/(3) bark and outside-bark totals
    vtotbk, _ = nsvb_eqvw("s2_bk", voleq, dbhob, httot, spgrpcd, wdsg)
    vbkmiss = vtotbk * (1f0 - rrem)
    vtotbksound = vtotbk * rrem
    vtotob = vtotib + vtotbk
    vtotob2, _ = nsvb_eqvw("s3_ob", voleq, dbhob, httot, spgrpcd, wdsg)
    # (4) stump
    a, b = nsvb_ratio_coef("s5_ratio", voleq, spgrpcd)
    rstump = _nvb_calcratio(httot, stump, a, b)
    vstumpib = vtotib * rstump
    vstumpob = vtotob * rstump
    vstumpbk = vstumpob - vstumpib
    vstumpibsound = vstumpib * cullk
    # Ib2ObRatio (nsvb.f:309) and the outside-bark taper of the log-end diameters (NVB_GetRatioCOEFob, nsvb.f:362)
    rat = sqrt(vtotib / (vtotib + vtotbk))
    aob, bob = nsvb_ratio_coef("s4_ratio_ob", voleq, spgrpcd)
    fia = ctype == 'I'; ratio = fia || ctype == 'B'
    # (5) sawlog: FIA ('I') takes the top outside bark as given, FVS ('F') converts MTOPP to outside bark (nsvb.f:327-339)
    ht1prd = 0f0
    if mtopp < dbhob
        ht1prd = _nsvb_ht2topdob(voleq, dbhob, httot, vtotob2, fia ? mtopp : mtopp / rat, spgrpcd)
        (brkht > 0f0 && brkht < ht1prd) && (ht1prd = brkht)
    end
    ht1prd < stump && (ht1prd = stump)
    rsaw2 = 0f0; vsawib2 = 0f0; vsawob2 = 0f0; vsawbk2 = 0f0
    if ratio                                                          # nsvb.f:346-351 (CTYPE 'I' or 'B')
        rsaw2 = _nvb_calcratio(httot, ht1prd, a, b)
        vsawib2 = vtotib * rsaw2 - vstumpib
        vsawob2 = vtotob * rsaw2 - vstumpob
        vsawbk2 = vsawob2 - vsawib2
    end
    lmerch = ht1prd - stump
    lmerch < 0f0 && (lmerch = 0f0)
    logst = 0; nologp = 0; totlogv = 0f0; htsaw = stump
    vsawib = 0f0; vsawob = 0f0; vsawbk = 0f0; vtwib = 0f0; vtwob = 0f0; vtwbk = 0f0
    # LOGDIA(1,1) = NINT(DIB at 4.5 ft) is the butt log's large end (nsvb.f:361-369)
    dibl = _fvb_nint(_nvb_diaatht(vtotob2, aob, bob, httot, 4.5f0) * rat)
    ldia = zeros(Float32, 20); lvol = zeros(Float32, 20)              # LOGDIA(2:21,1), LOGVOL(4,1:20) (nsvb.f:95-96)
    ht2 = stump
    out === nothing || _nv_nvb_open!(out, _nvb_diaatht(vtotob2, aob, bob, httot, 4.5f0) * rat, stump, mtopp)   # out: DEBUG text (debug_nvel.jl)
    if lmerch >= merchl
        numseg = _nvb_numlog(opt, evod, lmerch, maxlen, minlen, trim)
        loglen, numseg = _nvb_segmnt(opt, evod, lmerch, maxlen, minlen, trim, numseg)
        ht2, dibl, totlogv = _nvb_calclogvol!(ldia, lvol, 0, numseg, dibl, ht2, vtotob2, trim, httot, loglen, aob, bob,
                                              rat, totlogv)
        logst = numseg; nologp = numseg
        htsaw = ht2
        out === nothing || _nv_nvb_logs!(out, 0, numseg, loglen, stump, trim, cor, h -> _nvb_diaatht(vtotob2, aob, bob, httot, h) * rat)
        rsaw = _nvb_calcratio(httot, htsaw, a, b)                     # nsvb.f:383-387
        vsawib = vtotib * rsaw - vstumpib
        vsawob = vtotob * rsaw - vstumpob
        vsawbk = vsawob - vsawib
    end
    htmrch = htsaw
    ht1prd <= 0f0 && (ht1prd = htsaw)
    # (6) topwood: HT2PRD to the secondary top (outside bark for 'I', MTOPS/Ib2ObRatio for 'F')
    ht2prd = 0f0
    if mtops < dbhob
        ht2prd = _nsvb_ht2topdob(voleq, dbhob, httot, vtotob2, fia ? mtops : mtops / rat, spgrpcd)
        (brkht > 0f0 && brkht < ht2prd) && (ht2prd = brkht)
    end
    rmrch2 = 0f0; vtwib2 = 0f0; vtwbk2 = 0f0
    if ratio                                                          # nsvb.f:416-424
        rmrch2 = _nvb_calcratio(httot, ht2prd, a, b)
        vmrchib2 = vtotib * rmrch2 - vstumpib
        vmrchob2 = vtotob * rmrch2 - vstumpob
        vtwib2 = vmrchib2 - vsawib2
        vtwob2 = vmrchob2 - vsawob2
        vtwbk2 = vtwob2 - vtwib2
    end
    ht2prd < htsaw && (ht2prd = htsaw)
    lmerch = ht2prd - htsaw
    if lmerch >= minlent && ht2prd > merchl + stump + trim
        numseg = _nvb_numlog(opt, evod, lmerch, maxlen, minlen, trim)
        loglent, numseg = _nvb_segmnt(opt, evod, lmerch, maxlen, minlent, trim, numseg)
        out === nothing || (out.nologs = numseg; logst + numseg > 20 && (out.ierr = 12); logst + numseg <= 20 && _nv_nvb_logs!(out, logst, numseg, loglent, ht2, trim, cor, h -> _nvb_diaatht(vtotob2, aob, bob, httot, h) * rat))
        if logst + numseg <= 20                                       # nsvb.f:440-450 (LOGST+NUMSEG > 20: ERRFLG2 12)
            ht2, dibl, totlogv = _nvb_calclogvol!(ldia, lvol, logst, numseg, dibl, ht2, vtotob2, trim, httot, loglent,
                                                  aob, bob, rat, totlogv)
            logst += numseg
        end
        htmrch = ht2
        rmrch = _nvb_calcratio(httot, htmrch, a, b)                   # nsvb.f:451-457
        vmrchib = vtotib * rmrch - vstumpib
        vmrchob = vtotob * rmrch - vstumpob
        vtwib = vmrchib - vsawib
        vtwob = vmrchob - vsawob
        vtwbk = vtwob - vtwib
    elseif ctype == 'B'                                               # nsvb.f:461-468
        vtwib2 = 0f0; vtwbk2 = 0f0; htmrch = ht1prd
    end
    ht2prd <= 0f0 && (ht2prd = htmrch)
    # nsvb.f:470-481: the logs are rescaled to Vmerch = Vtotib·R(HTmrch) − Vstumpib (VolFactor) and summed into VOL(4)
    # (the NOLOGP sawlogs) / VOL(7)
    rmrch = _nvb_calcratio(httot, htmrch, a, b)
    vmerch = vtotib * rmrch - vstumpib
    volfactor = (totlogv > 0f0 && vmerch > 0f0) ? vmerch / totlogv : 1f0
    vol4 = 0f0; vol7 = 0f0
    @inbounds for i in 1:20
        lvol[i] = lvol[i] * volfactor
        i <= nologp ? (vol4 = vol4 + lvol[i]) : (vol7 = vol7 + lvol[i])
    end
    # tip: 'I' R = Rmrch2, else Rmrch (nsvb.f:489-493)
    r = fia ? rmrch2 : rmrch
    vtipib = vtotib * (1f0 - r)
    vtipob = vtotob * (1f0 - r)
    vtipbk = vtipob - vtipib
    vtipibsound = (vtipib - vibmiss) * cullk
    vtipbksound = vtipbk - vbkmiss
    vtipibsound < 0f0 && (vtipibsound = 0f0)
    vtipbksound < 0f0 && (vtipbksound = 0f0)
    if ratio                                                          # nsvb.f:504-512: FIA does not use the logs
        vol4 = vsawib2 * cullk
        vol7 = vtwib2 * cullk
        vsawib = vsawib2; vsawbk = vsawbk2; vtwib = vtwib2; vtwbk = vtwbk2
    end
    # nsvb.f:518 LOGVOL = LOGVOL·(1−CULL/100) (the original CULL; VOL(4)/(7) of 'F' keep the gross log sum)
    @inbounds for i in 1:20; lvol[i] = lvol[i] * cullk; end
    if logs !== nothing                                               # ECVOL (ecvol.f:42-50): while LOGDIA(k+1,1) > 0
        empty!(logs)
        @inbounds for k in 1:20
            ldia[k] > 0f0 || break
            push!(logs, (ldia[k], lvol[k] > 0f0 ? lvol[k] : 0f0))
        end
    end
    out === nothing || _nv_nvb_close!(out, lvol, cullk, vtotibsound, vstumpibsound, vtipibsound, max(vol4, 0f0), max(vol7, 0f0), nologp, regn, ht1prd, ht2prd)
    vsawibsound = vsawib * cullk
    vtwibsound = vtwib * cullk
    vsawibsound < 0f0 && (vsawibsound = 0f0)
    vtwibsound < 0f0 && (vtwibsound = 0f0)
    vol4 < 0f0 && (vol4 = 0f0)
    vol7 < 0f0 && (vol7 = 0f0)
    # (7)-(10) weights; CULL is not deducted again for a dead tree
    live == 'D' && (cull = 0f0)
    wtotib = vtotib * wdsg
    wtotibred = wtotib * rrem * (1f0 - cull / 100f0 * (1f0 - culldenprop)) * denprop
    wtotbk, _ = nsvb_eqvw("s6_wbk", voleq, dbhob, httot, spgrpcd, wdsg)
    wtotbkred = wtotbk * rrem * denprop * rembkprop
    wbrch, _ = nsvb_eqvw("s7_wbrch", voleq, dbhob, httot, spgrpcd, wdsg)
    wbrchred = wbrch * denprop * rembrchprop * brchrem
    agbpred, _ = nsvb_eqvw("s8_agb", voleq, dbhob, httot, spgrpcd, wdsg)
    agbcompred = wtotibred + wtotbkred + wbrchred
    agbred = agbcompred / (wtotib + wtotbk + wbrch)
    agbpredred = agbpred * agbred
    agbdiff = agbpredred - agbcompred
    woodr = wtotibred / agbcompred
    barkr = wtotbkred / agbcompred
    brchr = wbrchred / agbcompred
    woodharm = wtotibred + agbdiff * woodr
    barkharm = wtotbkred + agbdiff * barkr
    brchharm = wbrchred + agbdiff * brchr
    # (11) foliage
    wfol, _ = nsvb_eqvw("s9_wfo", voleq, dbhob, httot, spgrpcd, wdsg)
    wfolrem = wfol * brchrem
    live == 'D' && (wfolrem = 0f0)
    # (12)-(13) density-adjusted component weights
    wdsgadj = woodharm / vtotibsound
    bksgadj = barkharm / vtotbksound
    wsawib = vsawibsound * wdsgadj
    wsawbk = vsawbk * bksgadj
    wtwib = vtwibsound * wdsgadj
    wtwbk = vtwbk * bksgadj
    wtwbk < 0f0 && (wtwbk = 0f0)
    wtipib = vtipibsound * wdsgadj
    wtipbk = vtipbksound * bksgadj
    wstumpib = vstumpibsound * wdsgadj
    wstumpbk = vstumpbk * bksgadj
    # (14) DRYBIO
    @inbounds begin
        drybio[1] = agbpredred; drybio[2] = woodharm; drybio[3] = barkharm
        drybio[4] = wstumpib; drybio[5] = wstumpbk; drybio[6] = wsawib; drybio[7] = wsawbk
        drybio[8] = wtwib; drybio[9] = wtwbk; drybio[10] = wtipib; drybio[11] = wtipbk
        drybio[12] = brchharm; drybio[13] = wfolrem
        drybio[14] = agbpredred - wstumpib - wstumpbk - wsawib - wsawbk - wtwib - wtwbk
    end
    (live == 'D' && decaycd > 0) && (cf = deadcf)
    cf = Float32(round(cf * 1000f0, RoundNearestTiesAway)) / 1000f0   # ANINT(CF*1000)/1000
    drybio[15] = drybio[1] * cf
    return (vtotibsound, vol4, vol7, ht1prd, ht2prd)
end
