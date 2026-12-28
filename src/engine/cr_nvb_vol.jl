# =============================================================================
# cr_nvb_vol.jl — CR volume, NVB method (NVEL nsvb.f, National-Scale Volume & Biomass).
#
# Total cubic (TCF) = Vtotib (total stem INSIDE-bark cubic) from Table S1 (s1_ib.csv) via
# CalcVOLWT eqn forms 1-5. Merch cubic (MCF) = the NVBC log-bucked sawlog cubic (VOL(4)) rescaled by
# VolFactor = (Vtotib·R(HTsaw) − Vtotib·R(stump)) / TOTLOGV (nsvb.f:470-484, NVEL 20260410). The merch
# heights come from the OUTSIDE-bark taper: MTOPP/Ib2ObRatio solved on Vob (Tables S3/S4,
# Ib2ObRatio = SQRT(Vtotib/(Vtotib+Vtotbk)) from Table S2; nsvb.f:303-341), and the log DIBs are
# NINT(DOB·Ib2ObRatio) (nsvb.f:362-366, 1140-1160). FVS passes MTOPP=MTOPS=TOPD as tracked, without
# ×BARK (fvsvol.f abe179c7), TOPD=4.0 (CR sitset IMODTY≠3), STUMP=1.0. Region-3 merch rule (mrules.f
# PROD 02): MAXLEN=16, MINLEN=MERCHL=10, TRIM=0.5, OPT=22, EVOD=2.
#
# The coefficient row is keyed by (SPCD, DIVISION, STDORG) parsed from VOLEQ the SPEQCOEF way
# (nsvb.f:903): SPCD=VOLEQ[8:10], DIVISION=int(VOLEQ[5:6])·10 (+1000 if VOLEQ[4]=='M'),
# STDORG = (len==11 && VOLEQ[11]=='P') ? 1 : 0 — with fallback to (SPCD, 0, STDORG).
# =============================================================================

const _NVB_S1 = Ref{Union{Nothing,Dict{Tuple{Int,Int,Int},NTuple{10,Float32}}}}(nothing)
const _NVB_S5 = Ref{Union{Nothing,Dict{Tuple{Int,Int,Int},NTuple{2,Float32}}}}(nothing)

function _nvb_load_table(fname::AbstractString)
    d = Dict{Tuple{Int,Int,Int},Vector{Float32}}()   # (spcd,div,stdorg) -> raw fields 4..13
    path = joinpath(@__DIR__, "..", "..", "data", "centralrockies", "nvb", fname)
    for (li, line) in enumerate(eachline(path))
        li == 1 && continue
        f = split(line, ',')
        length(f) < 13 && continue
        spcd = parse(Int, strip(f[1])); div = parse(Int, strip(f[2])); stdorg = parse(Int, strip(f[3]))
        eqn = round(Int, parse(Float32, f[4]))
        d[(spcd, div, stdorg)] = Float32[eqn, (parse(Float32, f[i]) for i in 5:13)...]  # eqn,a,a0,a1,b,b0,b1,b2,c,c1
    end
    return d
end

function _nvb_load_s1()
    _NVB_S1[] !== nothing && return _NVB_S1[]
    raw = _nvb_load_table("s1_ib.csv")
    d = Dict{Tuple{Int,Int,Int},NTuple{10,Float32}}()
    for (k, v) in raw; d[k] = ntuple(i -> v[i], 10); end
    _NVB_S1[] = d
    return d
end

function _nvb_load_s5()
    _NVB_S5[] !== nothing && return _NVB_S5[]
    raw = _nvb_load_table("s5_ratio.csv")
    d = Dict{Tuple{Int,Int,Int},NTuple{2,Float32}}()
    for (k, v) in raw; d[k] = (v[2], v[5]); end   # a (field5), b (field8)
    _NVB_S5[] = d
    return d
end

# NVEL 20260326 (nsvb.f, release 4fa39a0, in FVS NVEL pointer 8ab71d40): NVBC now converts the inside-bark merch top
# to outside bark (MTOPP/Ib2ObRatio, Ib2ObRatio = SQRT(Vtotib/(Vtotib+Vtotbk))) and finds the merch height and the
# log-end diameters on the OUTSIDE-bark taper (Table S3 Vob = NVB_Vob, Table S4 ratio coefs a,b = NVB_GetRatioCOEFob),
# converting back to inside bark by ×Ib2ObRatio. Total bark volume Vtotbk = Table S2 (NVB_Vbk).
const _NVB_S2 = Ref{Union{Nothing,Dict{Tuple{Int,Int,Int},NTuple{10,Float32}}}}(nothing)
const _NVB_S3 = Ref{Union{Nothing,Dict{Tuple{Int,Int,Int},NTuple{10,Float32}}}}(nothing)
const _NVB_S4 = Ref{Union{Nothing,Dict{Tuple{Int,Int,Int},NTuple{2,Float32}}}}(nothing)
const _NVB_JK = Ref{Union{Nothing,Dict{String,Dict{Int,NTuple{4,Float32}}}}}(nothing)
const _NVB_SPGRP = Ref{Union{Nothing,Dict{Int,Int}}}(nothing)

function _nvb_load_vw(ref, fname)
    ref[] !== nothing && return ref[]
    raw = _nvb_load_table(fname)
    d = Dict{Tuple{Int,Int,Int},NTuple{10,Float32}}()
    for (k, v) in raw; d[k] = ntuple(i -> v[i], 10); end
    ref[] = d
    return d
end
_nvb_load_s2() = _nvb_load_vw(_NVB_S2, "s2_bk.csv")
_nvb_load_s3() = _nvb_load_vw(_NVB_S3, "s3_ob.csv")
function _nvb_load_s4()
    _NVB_S4[] !== nothing && return _NVB_S4[]
    raw = _nvb_load_table("s4_ratio_ob.csv")
    d = Dict{Tuple{Int,Int,Int},NTuple{2,Float32}}()
    for (k, v) in raw; d[k] = (v[2], v[5]); end
    _NVB_S4[] = d
    return d
end
# JKcoef(9,5) of each tablesN.inc (SPGRPCD, eqn, a, b, c) — JKEQCOEF fallback when SPEQCOEF finds no row.
function _nvb_load_jk(tag::AbstractString)
    _NVB_JK[] === nothing && (_NVB_JK[] = Dict{String,Dict{Int,NTuple{4,Float32}}}())
    haskey(_NVB_JK[], tag) && return _NVB_JK[][tag]
    d = Dict{Int,NTuple{4,Float32}}()
    for (li, line) in enumerate(eachline(joinpath(@__DIR__, "..", "..", "data", "centralrockies", "nvb", tag * "_jk.csv")))
        li == 1 && continue
        f = split(line, ','); length(f) < 5 && continue
        d[parse(Int, f[1])] = (parse(Float32, f[2]), parse(Float32, f[3]), parse(Float32, f[4]), parse(Float32, f[5]))
    end
    _NVB_JK[][tag] = d
    return d
end
# NVB_RefSpcData (nsvb.f): FIA species → Jenkins species group (wdbkwtdata.inc column 3, SPCD<=999 block).
function _nvb_spgrp(spcd::Int)::Int
    if _NVB_SPGRP[] === nothing
        d = Dict{Int,Int}()
        for (li, line) in enumerate(eachline(joinpath(@__DIR__, "..", "..", "data", "centralrockies", "nvb", "ref_spgrp.csv")))
            li == 1 && continue
            f = split(line, ','); d[parse(Int, f[1])] = parse(Int, f[2])
        end
        _NVB_SPGRP[] = d
    end
    return get(_NVB_SPGRP[], spcd, 0)
end

"SPEQCOEF (nsvb.f:903) — parse (SPCD, DIVISION, STDORG) from a VOLEQ string."
@inline function _nvb_voleq_key(voleq::AbstractString)
    spcd = tryparse(Int, voleq[8:10]); spcd === nothing && return (0, 0, 0)
    dc5 = voleq[5]; dc6 = voleq[6]
    d5 = (dc5 >= '0' && dc5 <= '9') ? (dc5 - '0') : 0
    d6 = (dc6 >= '0' && dc6 <= '9') ? (dc6 - '0') : 0
    div = (d5 * 10 + d6) * 10
    voleq[4] == 'M' && (div += 1000)
    stdorg = (length(voleq) >= 11 && voleq[11] == 'P') ? 1 : 0
    return (spcd, div, stdorg)
end

@inline function _nvb_lookup(tbl, spcd::Int, div::Int, stdorg::Int)
    row = get(tbl, (spcd, div, stdorg), nothing)
    row === nothing && (row = get(tbl, (spcd, 0, stdorg), nothing))
    return row
end

"CalcVOLWT (nsvb.f:862) — volume/weight from the equation form + coefficients."
@inline function _nvb_calcvolwt(spcd::Int, d::Float32, h::Float32, eqn::Int,
                                a, a0, a1, b, b0, b1, b2, c, c1, wdsg::Float32)::Float32
    eqn <= 0 && return 0f0
    if eqn == 1
        return a * fpow(d, b) * fpow(h, c)
    elseif eqn == 2
        k = spcd < 300 ? 9f0 : 11f0
        return d < k ? a0 * fpow(d, b0) * fpow(h, c) : a0 * fpow(k, b0 - b1) * fpow(d, b1) * fpow(h, c)
    elseif eqn == 3
        return a * fpow(d, a1 * fpow(1f0 - fexp(-b1 * d), c1)) * fpow(h, c)
    elseif eqn == 4
        return a * fpow(d, b) * fpow(h, c) * fexp(-(b2 * d))
    elseif eqn == 5
        return a * fpow(d, b) * fpow(h, c) * wdsg / 62.4f0
    end
    return 0f0
end

# --- NVBC taper + log-bucking kernels (nsvb.f) -------------------------------

# --- SCRIB Scribner board-foot (scrib.f) — shared by the NVB + FW2 board-feet paths ------------
include(joinpath(@__DIR__, "..", "..", "data", "centralrockies", "nvb", "scrib_tables.jl"))

"SCRIB (scrib.f): Scribner board feet (decimal-C, 10-bdft units) for a log of inch-class small-end
`dia` and length `len`. `cor`='Y' uses corrected table volumes (CR default). Returns decimal-C VOL."
function _scrib(dia::Float32, len::Float32, cor::Char = 'Y')::Float32
    dia < 1f0 && return 0f0
    dia > 120f0 && (dia = 120f0)
    q9 = trunc(Int, dia)
    if dia > 5f0 && dia <= 11f0
        (len > 15f0 && len < 32f0) && (q9 = trunc(Int, dia) + 115)
        (len > 31f0 && len < 41f0) && (q9 = trunc(Int, dia) + 121)
    end
    volfac = _SCRIB_FACTOR[q9]
    vol = cor == 'Y' ? Float32(trunc((len * volfac + 5f0) / 10f0)) : Float32(trunc(len * volfac + 0.5f0))
    if cor == 'Y'                                   # binary-search the exceptions, ±1 by even/odd
        ilow = 1; ihigh = 149; anum = len * 1000f0 + dia
        while true
            iscrpt = (ihigh + ilow) ÷ 2
            compar = trunc(_SCRIB_EXCEPT[iscrpt] / 10.0)
            if anum == compar
                xxx = (_SCRIB_EXCEPT[iscrpt] / 2.0) - trunc(_SCRIB_EXCEPT[iscrpt] / 2.0)
                vol += xxx > 0.0 ? 1f0 : -1f0
                break
            elseif ilow != ihigh - 1
                anum > compar ? (ilow = iscrpt) : (ihigh = iscrpt)
            else
                break
            end
        end
    end
    return vol
end

"CalcRatio (nsvb.f:891): merch-fraction R = (1-(1-h1/H)^a)^b for 0<h1<=H."
@inline function _nvb_calcratio(H::Float32, h1::Float32, a::Float32, b::Float32)::Float32
    (h1 > 0f0 && h1 <= H) ? fpow(1f0 - fpow(1f0 - h1 / H, a), b) : 0f0
end

"NVB_CalcDiaAtHT (nsvb.f:1010): inside-bark diameter at height ht2 given total cubic tcuft."
@inline function _nvb_diaatht(tcuft::Float32, a::Float32, b::Float32, tht::Float32, ht2::Float32)::Float32
    ht2 >= tht && return 0f0
    x = 1f0 - ht2 / tht
    v = (tcuft / 0.005454154f0 / tht) * (a * b * fpow(x, a - 1f0) * fpow(1f0 - fpow(x, a), b - 1f0))
    v <= 0f0 && return 0f0
    return sqrt(v)
end

"NVB_CalcHT2TOPD (nsvb.f:971): bisection for the height where inside-bark dia == topd."
function _nvb_ht2topd(tcuft::Float32, a::Float32, b::Float32, httot::Float32, topd::Float32)::Float32
    low = 0f0; hi = httot; diff = 1f0; mid = 0f0; loop = 0
    while abs(diff) > 0.001f0
        mid = (low + hi) / 2f0
        mid < 0.5f0 && (mid = 0f0; break)
        x = 1f0 - mid / httot
        arg = tcuft / 0.005454154f0 / httot * a * b * fpow(x, a - 1f0) * fpow(1f0 - fpow(x, a), b - 1f0)
        dia = arg <= 0f0 ? 0f0 : fpow(arg, 0.5f0)
        diff = topd - dia
        abs(diff) < 0.001f0 && break
        diff < 0f0 ? (low = mid) : (hi = mid)
        loop += 1; loop > 1000 && break
    end
    return mid
end

@inline _nint(x::Float32) = Float32(floor(Int, x + 0.5f0))    # Fortran NINT (x>=0 here)
@inline _anint10(x::Float32) = floor(x * 10f0 + 0.5f0) / 10f0  # ANINT(x*10)/10

"""NVEL max-20-logs guard (added 20250626) in front of every NUMLOG of the log-bucking routines: profile.f:378-382
(primary product) / :755-759 (topwood) / :1532-1536, profile2.f:415/770, blmvol.f:435 — `IF((LMERCH/(MAXLEN+TRIM)).GT.20)
THEN; ERRFLAG = 12; RETURN` (REAL*4 quotient vs 20): the routine returns before bucking, so that call's product volume
stays 0 (VOL(1) total cubic, computed earlier, is kept). R2/R3/R5/R6 rules (MAXLEN 16, TRIM .5) ⇒ a merch length > 330 ft."""
@inline _nvel_over20logs(lmerch::Float32, maxlen::Float32, trim::Float32) = lmerch / (maxlen + trim) > 20f0

"NUMLOG (numlog.f): number of merch segments in a stem of length lmerch (OPT/EVOD merch rule)."
function _nvb_numlog(opt::Int, evod::Int, lmerch::Float32, maxlen::Float32, minlen::Float32, trim::Float32)::Int
    numseg = trunc(Int, lmerch / (maxlen + trim))
    leftov = lmerch - (maxlen + trim) * numseg
    if numseg > 0 || leftov >= minlen
        if opt < 20
            leftov >= trim + 0.5f0 && (numseg += 1)
        elseif opt == 21 || opt == 22
            evod == 1 && leftov >= trim + 0.5f0 && (numseg += 1)
            evod == 2 && leftov >= trim + 1.0f0 && (numseg += 1)
        elseif opt == 23
            leftov >= trim + minlen && (numseg += 1)
        elseif opt == 24
            leftov >= (maxlen + trim) / 4.0f0 && (numseg += 1)
        end
    else
        numseg = 0
    end
    numseg > 20 && (numseg = 20)
    return numseg
end

"SEGMNT (segmnt.f): per-segment lengths. Returns (loglen, numseg)."
function _nvb_segmnt(opt::Int, evod::Int, lmerch0::Float32, maxlen::Float32, minlen::Float32, trim::Float32, numseg::Int)
    loglen = zeros(Float32, 20)
    numseg == 0 && return (loglen, 0)
    lmerch = lmerch0 - numseg * trim
    lmerch = evod == 1 ? Float32(trunc(Int, lmerch + 0.5f0)) : Float32(trunc(Int, (lmerch + 1.0f0) / 2.0f0) * 2.0f0)
    lmerch > numseg * maxlen && (lmerch = Float32(numseg) * maxlen)
    if numseg == 1
        if opt == 24
            if lmerch < maxlen * 0.25f0
                loglen[1] = 0f0
            elseif lmerch <= maxlen * 0.75f0
                loglen[1] = maxlen / 2f0
            else
                loglen[1] = maxlen
            end
        elseif lmerch >= minlen
            lmerch > maxlen && (lmerch = maxlen)
            loglen[1] = lmerch
        else
            loglen[1] = 0f0
        end
        return (loglen, numseg)
    end
    if opt < 20
        # even/odd distribution (Region 1's OPT 12)
        avlen = trunc(Int, lmerch / numseg)
        leftov = lmerch - avlen * numseg
        for i in 1:numseg; loglen[i] = avlen; end
        if avlen > trunc(Int, avlen / 2f0) * 2
            for i in 1:numseg
                if numseg - 2i + 1 >= 1
                    loglen[i] += 1f0; loglen[numseg - i + 1] -= 1f0
                end
            end
        end
        if leftov > 0f0                                              # segmnt.f:98-153
            isodd(numseg) && for i in 1:numseg
                if leftov > 0f0 && loglen[i] > trunc(Int, loglen[i] / 2f0) * 2
                    loglen[i] += 1f0; leftov -= 1f0
                end
            end
            for _ in 1:501
                leftov > 0f0 || break
                for i in 1:numseg
                    (leftov > 0f0 && loglen[i] < maxlen) || continue
                    add = leftov >= 2f0 ? 2f0 : 1f0
                    if loglen[i] == loglen[numseg]
                        loglen[i] += add; leftov -= add
                    elseif loglen[i] > loglen[i+1]
                        loglen[i+1] += add; leftov -= add
                    end
                end
            end
        end
        return (loglen, numseg)
    end
    # nominal-log OPT>=20
    leftov = lmerch - trunc(Int, maxlen) * (numseg - 1)
    for i in 1:numseg; loglen[i] = maxlen; end
    if opt == 21
        if leftov >= maxlen / 2f0
            loglen[numseg] = leftov
        else
            loglen[numseg] = Float32(trunc(Int, (maxlen + leftov) / 2f0))
            loglen[numseg - 1] = maxlen + leftov - loglen[numseg]
            if loglen[numseg] == loglen[numseg - 1] && loglen[numseg] > trunc(Int, loglen[numseg] / 2f0) * 2f0
                loglen[numseg] -= 1f0; loglen[numseg - 1] += 1f0
            end
        end
    elseif opt == 22
        loglen[numseg] = Float32(trunc(Int, (maxlen + leftov) / 2f0))
        loglen[numseg - 1] = maxlen + leftov - loglen[numseg]
        if loglen[numseg] < minlen
            loglen[numseg] = 0f0; loglen[numseg - 1] = maxlen; numseg -= 1
        else
            if loglen[numseg] == loglen[numseg - 1] && loglen[numseg] > trunc(Int, loglen[numseg] / 2f0) * 2f0
                loglen[numseg] -= 1f0; loglen[numseg - 1] += 1f0
            end
        end
    elseif opt == 23
        if leftov >= minlen
            loglen[numseg] = leftov
        else
            loglen[numseg] = 0f0; numseg -= 1
        end
    elseif opt == 24
        if leftov < maxlen * 0.25f0
            loglen[numseg] = 0f0; numseg -= 1
        elseif leftov <= maxlen * 0.75f0
            loglen[numseg] = Float32(trunc(Int, maxlen * 0.5f0 + 0.5f0))
        else
            loglen[numseg] = maxlen
        end
    end
    return (loglen, numseg)
end

# CR CUFT merch rule (mrules.f, PROD 02): MAXLEN/TRIM/OPT/EVOD are region-invariant; MINLEN/MERCHL
# vary by the STAND region (MRULES uses REGN, not the veq): region 3 → 10/10; region 2/4 → 2/8.
const _NVB_R3_MAXLEN = 16.0f0      # (name kept for the shared FW2 callers) MAXLEN
const _NVB_R3_TRIM   = 0.5f0
const _NVB_R3_OPT    = 22
const _NVB_R3_EVOD   = 2
@inline _cr_merch_minlen(iregn::Int) = iregn == 3 ? 10.0f0 : 2.0f0
@inline _cr_merch_merchl(iregn::Int) = iregn == 3 ? 10.0f0 : 8.0f0

# NVB_HT2TOPDob (nsvb.f:677, NVEL 20260326): merch height to the inside-bark top `mtop` on the OUTSIDE-bark taper —
# MTOPPob = MTOPP/Ib2ObRatio (CTYPE 'F', nsvb.f:325-331), bisection on Vtotob2 with Table S4 (a,b), then the
# 2025/05/02 floor `IF(HT2.LT.5.AND.TOPD.LT.DBHOB) HT2 = 5` (on the ob top). Gate `MTOPP.LT.DBHOB` uses the ib top.
@inline function _nvb_ht1prd_ob(d::Float32, h::Float32, mtop::Float32, ob)::Float32
    mtop < d || return 0f0
    vob, aob, bob, rat = ob
    topob = mtop / rat
    ht = _nvb_ht2topd(vob, aob, bob, h, topob)
    (ht < 5f0 && topob < d) && (ht = 5f0)
    return ht
end

"""NVBC merch cubic (VOL(4)) to the inside-bark top `mtop` (nsvb.f, NVEL 20260326 + 20260410 release 4fa39a0).
`ob = (Vtotob2, aOB, bOB, Ib2ObRatio)`: merch height and log-end DIBs come from the outside-bark taper ×Ib2ObRatio;
`(a,b)` are the inside-bark Table S5 ratio coefs used for Vmerch. The per-log Smalian cubics (0.1-rounded,
NINT DIBs) are rescaled by VolFactor = Vmerch/TOTLOGV (Σ unrounded log cubic) so VOL(4) lines up with the
stump→HTmrch volume Vtotib·Rmrch − Vstumpib (nsvb.f:470-484). `minlen`/`merchl` are the region MRULES mins."""
function _nvb_merch_cuft(d::Float32, h::Float32, vtotib::Float32, stump::Float32, mtop::Float32,
                         a::Float32, b::Float32, minlen::Float32, merchl::Float32, ob; opt::Int = _NVB_R3_OPT,
                         brkht::Float32 = 0f0, ht_out = nothing, logs = nothing)::Float32
    # `logs` ← ECVOL cubic pairs (LOGDIA(I+1,1), LOGVOL(4,I)·VolFactor) — nsvb.f:478-481 rescales each LOGVOL(4,I)
    vtotib <= 0f0 && return 0f0
    ht1prd = _nvb_ht1prd_ob(d, h, mtop, ob)
    (brkht > 0f0 && brkht < ht1prd) && (ht1prd = brkht)     # nsvb.f:340 broken top caps the merch height
    ht1prd < stump && (ht1prd = stump)
    # fvsvol.f:332 HT2TD(IT,2) = MAX(HT1PRD, HT2PRD). The CF call passes the same top as MTOPS (fvsvol.f:191,293), so
    # the raw HT2PRD equals HT1PRD, but nsvb.f:424 `IF(HT2PRD.LT.HTsaw) HT2PRD=HTsaw` lifts it to the top of the bucked
    # logs, HTsaw = STUMP + Σ(TRIM+LOGLEN) (nsvb.f:370-392), which can exceed HT1PRD. MEASURED FVScr_clean 5278473010690
    # NVB0000746 aspen 6.1": Ht2TDCF 17.5 (= 1+0.5+16) live vs HT1PRD 17.2988 jl.
    # Topwood (VOL(7)) in the CF call: nsvb.f:427 now also needs HT2PRD > MERCHL+STUMP+TRIM, so with HT2PRD = HT1PRD it
    # is only the post-bucking leftover (< MINLENT / < one OPT-23 segment) ⇒ no topwood logs ⇒ VOL(7) = 0.
    ht_out === nothing || (ht_out[] = ht1prd)
    lmerch = ht1prd - stump
    lmerch < 0f0 && (lmerch = 0f0)
    lmerch < merchl && return 0f0
    vob, aob, bob, rat = ob
    dibl = _nint(_nvb_diaatht(vob, aob, bob, h, 4.5f0) * rat)          # nsvb.f:362-366 DIBL = NINT(DOB(4.5)·ratio)
    numseg = _nvb_numlog(opt, _NVB_R3_EVOD, lmerch, _NVB_R3_MAXLEN, minlen, _NVB_R3_TRIM)
    numseg == 0 && return 0f0
    loglen, numseg = _nvb_segmnt(opt, _NVB_R3_EVOD, lmerch, _NVB_R3_MAXLEN, minlen, _NVB_R3_TRIM, numseg)
    # NVB_CalcLOGVOL (nsvb.f:1140): DIB = DOB·Ib2ObRatio, LOGVOL(4,I) = ANINT(LOGCV·10)/10, TOTLOGV += LOGCV.
    # Two identical bucking passes (no per-tree buffer): pass 1 → TOTLOGV + HTsaw, pass 2 → Σ LOGVOL(4,I)·VolFactor.
    dibl0 = dibl; ht2 = stump; totlogv = 0f0
    @inbounds for i in 1:numseg
        ht2 = ht2 + _NVB_R3_TRIM + loglen[i]
        dibs = _nint(_nvb_diaatht(vob, aob, bob, h, ht2) * rat)
        totlogv += 0.00272708f0 * (dibl * dibl + dibs * dibs) * loglen[i]
        dibl = dibs
    end
    htsaw = ht2
    (ht_out !== nothing && htsaw > ht_out[]) && (ht_out[] = htsaw)
    # nsvb.f:470-484: HTmrch = HTsaw (no topwood); Vmerch = Vtotib·Rmrch − Vstumpib; VolFactor rescales every log.
    vstumpib = vtotib * _nvb_calcratio(h, stump, a, b)
    vmerch = vtotib * _nvb_calcratio(h, htsaw, a, b) - vstumpib
    vf = (totlogv > 0f0 && vmerch > 0f0) ? vmerch / totlogv : 1f0
    vol4 = 0f0; dibl = dibl0; ht2 = stump
    @inbounds for i in 1:numseg
        ht2 = ht2 + _NVB_R3_TRIM + loglen[i]
        dibs = _nint(_nvb_diaatht(vob, aob, bob, h, ht2) * rat)
        logcv = 0.00272708f0 * (dibl * dibl + dibs * dibs) * loglen[i]
        lv4 = _anint10(logcv) * vf
        vol4 += lv4
        logs === nothing || push!(logs, (Float32(dibs), lv4))
        dibl = dibs
    end
    return vol4 < 0f0 ? 0f0 : vol4                                    # nsvb.f:523 IF(VOL(4).LT.0.0) VOL(4)=0
end

"""NVB Scribner board VOL(2) (nsvb.f NVBC/CalcLOGVOL board leg): buck stump→board-top HT1PRD (outside-bark taper,
NVEL 20260326) and sum SCRIB(NINT(DOB·Ib2ObRatio), len) per log."""
function _nvb_board(d::Float32, h::Float32, vtotib::Float32, stump::Float32, bftop::Float32,
                    a::Float32, b::Float32, minlen::Float32, merchl::Float32, ob; opt::Int = _NVB_R3_OPT,
                    cor::Char = 'Y', brkht::Float32 = 0f0, ht_out = nothing, mtops::Float32 = bftop,
                    logs = nothing, intl = nothing)::Float32
    # `logs` ← ECVOL board pairs (LOGDIA(I+1,1), LOGVOL(1,I)) of EVERY log NVB_CalcLOGVOL bucked in this call — the
    # sawlogs and, after them, the topwood logs to MTOPS (booked to VOL(12), not VOL(2), but ECVOL copies them all)
    vtotib <= 0f0 && return 0f0
    ht1prd = _nvb_ht1prd_ob(d, h, bftop, ob)
    (brkht > 0f0 && brkht < ht1prd) && (ht1prd = brkht)     # nsvb.f:340
    ht1prd < stump && (ht1prd = stump)
    ht_out === nothing || (ht_out[] = ht1prd)
    lmerch = ht1prd - stump
    if lmerch < merchl
        # No sawlog: the BF call's secondary top MTOPS (= the cubic TOPD, nsvb.f MTOPS≤MTOPP) still bucks topwood
        # from HTsaw=STUMP (nsvb.f:398-457), and with LOGST=0 NVB_CalcLOGVOL books those logs as PRIMARY ⇒ their
        # Scribner board feet land in VOL(2) (nsvb.f:1185-1188). NVEL 20260326 gates it on HT2PRD > MERCHL+STUMP+TRIM;
        # SEGMNT takes MINLENT (= MINLEN for every MRULES region/product FVS passes here).
        mtops < d || return 0f0
        ht2prd = _nvb_ht1prd_ob(d, h, mtops, ob)
        (brkht > 0f0 && brkht < ht2prd) && (ht2prd = brkht)
        ht2prd < stump && (ht2prd = stump)
        lmerch = ht2prd - stump
        (lmerch >= minlen && ht2prd > merchl + stump + _NVB_R3_TRIM) || return 0f0
        sawlogs = false
    else
        sawlogs = true
    end
    numseg = _nvb_numlog(opt, _NVB_R3_EVOD, lmerch, _NVB_R3_MAXLEN, minlen, _NVB_R3_TRIM)
    (numseg == 0 || numseg > 20) && return 0f0
    loglen, numseg = _nvb_segmnt(opt, _NVB_R3_EVOD, lmerch, _NVB_R3_MAXLEN, minlen, _NVB_R3_TRIM, numseg)
    vob, aob, bob, rat = ob
    ht2 = stump; vol2 = 0f0
    @inbounds for i in 1:numseg
        ht2 += _NVB_R3_TRIM + loglen[i]
        dibs = _nint(_nvb_diaatht(vob, aob, bob, h, ht2) * rat)
        # nsvb.f:1176-1181 NVB_CalcLOGVOL: COR='Y' → LOGV·10 (decimal-C); COR='N' → ANINT(LOGV)
        logv = _scrib(dibs, loglen[i], cor)
        lv1 = cor == 'Y' ? logv * 10f0 : Float32(round(logv, RoundNearestTiesAway))
        vol2 += lv1
        intl_add!(intl, Float32(dibs), loglen[i])            # NVB_CalcLOGVOL: VOL(10) with LOGST = 0, as VOL(2)
        logs === nothing || push!(logs, (Float32(dibs), lv1))
    end
    (logs === nothing || !sawlogs) && return vol2
    # nsvb.f:398-457 topwood of the board call: HT2PRD to MTOPS (broken-top capped, ≥ HTsaw), bucked from HTsaw when
    # LMERCH ≥ MINLENT and HT2PRD > MERCHL+STUMP+TRIM, LOGST+NUMSEG ≤ 20; NUMLOG on MINLEN, SEGMNT on MINLENT (= MINLEN).
    mtops < d || return vol2
    ht2prd = _nvb_ht1prd_ob(d, h, mtops, ob)
    (brkht > 0f0 && brkht < ht2prd) && (ht2prd = brkht)
    ht2prd < ht2 && (ht2prd = ht2)
    lmt = ht2prd - ht2
    (lmt >= minlen && ht2prd > merchl + stump + _NVB_R3_TRIM) || return vol2
    nt = _nvb_numlog(opt, _NVB_R3_EVOD, lmt, _NVB_R3_MAXLEN, minlen, _NVB_R3_TRIM)
    nt == 0 && return vol2
    loglt, nt = _nvb_segmnt(opt, _NVB_R3_EVOD, lmt, _NVB_R3_MAXLEN, minlen, _NVB_R3_TRIM, nt)
    numseg + nt > 20 && return vol2
    @inbounds for i in 1:nt
        ht2 += _NVB_R3_TRIM + loglt[i]
        dibs = _nint(_nvb_diaatht(vob, aob, bob, h, ht2) * rat)
        logv = _scrib(dibs, loglt[i], cor)
        push!(logs, (Float32(dibs), cor == 'Y' ? logv * 10f0 : Float32(round(logv, RoundNearestTiesAway))))
    end
    return vol2
end

# CALC_EQVW (nsvb.f:813) on a volume table: SPEQCOEF row, else the Jenkins group (JKEQCOEF: eqn,a,b,c), else the
# table's last row (OTEQCOEF, species 999).
function _nvb_eqvw(tbl, tag::AbstractString, spcd::Int, div::Int, stdorg::Int, spg::Int, d::Float32, h::Float32,
                   wdsg::Float32)::Float32
    r = _nvb_lookup(tbl, spcd, div, stdorg)
    if r === nothing
        jk = get(_nvb_load_jk(tag), spg, nothing)
        jk !== nothing && return _nvb_calcvolwt(spcd, d, h, round(Int, jk[1]), jk[2], 0f0, 0f0, jk[3], 0f0, 0f0, 0f0,
                                                jk[4], 0f0, wdsg)
        r = get(tbl, (999, 0, 0), nothing)
        r === nothing && return 0f0
    end
    return _nvb_calcvolwt(spcd, d, h, round(Int, r[1]), r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], wdsg)
end
_nvb_last_row_ratio() = get(_nvb_load_s4(), (999, 0, 0), (0f0, 0f0))

"CR NVB per-tree volume. `voleq`=NVB eq id (division/stdorg parsed from it). `bark`=DIB/DOB ratio,
`topd`=cubic top DOB (4.0), `stump`=stump ht, `bftopd`=board top DOB (6.0). Returns a 15-vec:
VOL[1]=Vtotib=TCF, VOL[4]=merch cubic, VOL[2]=Scribner board feet."
function cr_nvb_vol(voleq::AbstractString, d::Float32, h::Float32; bark::Float32 = 1f0,
                    topd::Float32 = 4f0, stump::Float32 = 1f0, bftopd::Float32 = 6f0,
                    iregn::Int = 3, wdsg::Float32 = 0f0, brkht::Float32 = 0f0, ht2td = nothing,
                    fiaspcd::Int = 0, log_bf = nothing, log_ft3 = nothing, intl = nothing)
    # `ht2td` (optional 2-slot buffer) ← [HT1PRD of the cubic call, HT1PRD of the board call] (nsvb.f:322-333)
    ht2td === nothing || (ht2td[1] = 0f0; ht2td[2] = 0f0)
    vol = zeros(Float32, 15)
    (d < 1f0 || h < 5f0) && return vol
    spcd, div, stdorg = _nvb_voleq_key(voleq)
    spcd == 0 && return vol
    r1 = _nvb_lookup(_nvb_load_s1(), spcd, div, stdorg)
    r1 === nothing && return vol
    eqn = round(Int, r1[1])
    vib = _nvb_calcvolwt(spcd, d, h, eqn, r1[2], r1[3], r1[4], r1[5], r1[6], r1[7], r1[8], r1[9], r1[10], wdsg)
    vol[1] = vib
    # Broken top (nsvb.f:218-221 + VOL(1)=Vtotib·Rrem): fvsvol.f NATCRS passes BRKHT=ITRNC/100 for LIVE top-killed trees
    # (vols.f:191 then skips CFTOPK for 'NVB'); below 4.5 ft it is ignored. Rrem = CalcRatio(HTTOT,BRKHT).
    brkht < 4.5f0 && (brkht = 0f0)
    r5b = brkht > 0f0 ? _nvb_lookup(_nvb_load_s5(), spcd, div, stdorg) : nothing
    r5b !== nothing && (vol[1] = vib * _nvb_calcratio(h, brkht, r5b[1], r5b[2]))
    # merch cubic (VOL(4)): CUFT call top = TOPD as is (fvsvol.f, FVS abe179c7: no ×BARK). Region-aware bucking mins.
    r5 = _nvb_lookup(_nvb_load_s5(), spcd, div, stdorg)
    if r5 !== nothing && vib > 0f0
        # nsvb.f:303-314 (NVEL 20260326): Vtotbk (S2), Ib2ObRatio = SQRT(Vtotib/(Vtotib+Vtotbk)), Vtotob2 (S3), and the
        # outside-bark ratio coefs (S4, NVB_GetRatioCOEFob) — each with the CALC_EQVW/JKEQCOEF Jenkins-group fallback.
        spg = _nvb_spgrp(fiaspcd > 0 ? fiaspcd : spcd)
        vbk = _nvb_eqvw(_nvb_load_s2(), "s2_bk", spcd, div, stdorg, spg, d, h, wdsg)
        vob = _nvb_eqvw(_nvb_load_s3(), "s3_ob", spcd, div, stdorg, spg, d, h, wdsg)
        r4 = _nvb_lookup(_nvb_load_s4(), spcd, div, stdorg)
        if r4 === nothing
            jk = get(_nvb_load_jk("s4_ratio_ob"), spg, nothing)
            r4 = jk === nothing ? _nvb_last_row_ratio() : (jk[2], jk[3])
        end
        rat = sqrt(vib / (vib + vbk))
        ob = (vob, r4[1], r4[2], rat)
        minl = _cr_merch_minlen(iregn); merl = _cr_merch_merchl(iregn)
        # mrules.f region 6/11: OPT=23, COR='N' (MAXLEN 16, MINLEN 2, TRIM .5, MERCHL 8 as the non-R3 defaults);
        # region 3 keeps OPT=22, COR='Y'.
        opt = (iregn == 6 || iregn == 11) ? 23 : _NVB_R3_OPT
        cor = (iregn == 6 || iregn == 11) ? 'N' : 'Y'
        hc = Ref(0f0); hb = Ref(0f0)
        vol[4] = _nvb_merch_cuft(d, h, vib, stump, topd, r5[1], r5[2], minl, merl, ob; opt = opt, brkht = brkht,
                                 ht_out = hc, logs = log_ft3)
        vol[2] = _nvb_board(d, h, vib, stump, bftopd, r5[1], r5[2], minl, merl, ob; opt = opt, cor = cor,
                            brkht = brkht, ht_out = hb, mtops = min(topd, bftopd), logs = log_bf, intl = intl)
        ht2td === nothing || (ht2td[1] = hc[]; ht2td[2] = hb[])
    end
    return vol
end
