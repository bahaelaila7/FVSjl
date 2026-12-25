# r8clark_vol.jl — R8 New Clark Volume Equations (R9CLARK path)
# Translated from:
#   r8dib.inc, r8clkcoef.inc, r8cfo.inc  — coefficient tables
#   r8prep.f  — coefficient lookup / DIB preparation
#   r9clark.f — cubic volume and board-feet computation
#   r9logs.f  — log segmentation
#   mrules.f  — R8 merchantability defaults (MAXLEN=8, TRIM=0.3, etc.)
#
# Entry point: R8CLARK_VOL(voleq, dbhOb, htTot, ispc) → vol[15]
# Used by NATCRS in fvsvol.jl when VEQNNC matches "8{d}1CLKE{sss}".

# R8 CLK/NVB MRULES log trim (NVEL mrules.f:360-364, REGN 8 branch). Upstream NVEL 8ab71d4 (vollib 20261210, the
# commit FVS 5fa2d247 pins) changed TRIM 0.5 → 0.3 "to make it same as R9 trim".
# One constant for every R8 consumer: the merch-length zeroing (MERCHL+STUMP+TRIM, r9clark.f:260/320), the
# R9LOGS sawlog bucking (Scribner / Intl ¼" / per-log ECON arrays) and fvsvol.f's HT2TD gate (volume.jl).
const _R8_MRULES_TRIM = 0.3f0

# ---------------------------------------------------------------------------
# Scribner Decimal C board-foot table (scrbnr[120]) from r9clark.f
# ---------------------------------------------------------------------------
# R8 Clark volume coefficient tables — bulky parameter blobs loaded from CSV (data/southern/volume/)
# rather than inlined, to keep them out of the source. Each CSV is row-major; the flat Float32 vector
# preserves the original `(row-1)*ncol + col` access. `value_col` reads only the 2nd column (for the
# 1-D Scribner lookup, whose CSV is index,value).
const _CLARK_DIR = joinpath(@__DIR__, "..", "..", "data", "southern", "volume")
function _load_clark_flat(file; value_col::Bool=false)
    vals = Float32[]
    for (k, line) in enumerate(eachline(joinpath(_CLARK_DIR, file)))
        k == 1 && continue
        toks = split(strip(line), ',')
        isempty(toks[1]) && continue
        if value_col
            push!(vals, parse(Float32, toks[2]))
        else
            for t in toks; push!(vals, parse(Float32, t)); end
        end
    end
    return vals
end

const _SCRBNR = _load_clark_flat("scribner_bdft.csv"; value_col=true)

# R8CF[182,18] — GEOA/SPCD inside-bark taper coefficients from r8dib.inc
const _R8CF = _load_clark_flat("r8clark_cf.csv"; value_col=false)
# Access: _R8CF[(row-1)*18 + col]  (1-based row/col)

# R8CFO[182,9] — outside-bark DIB17 coefficients from r8cfo.inc
const _R8CFO = _load_clark_flat("r8clark_cfo.csv"; value_col=false)

# DIBMEN[49,3] — col1=SPCD, col2=plp fixDI, col3=saw fixDI
const _DIBMEN = _load_clark_flat("r8clark_dibmen.csv"; value_col=false)

# TOTAL[49,7] — inside-bark taper coef: col1=SPCD, col2=R,C,E,P,B,A
const _TOTAL = _load_clark_flat("r8clark_total.csv"; value_col=false)

# OTOTAL[49,7] — outside-bark taper coef
const _OTOTAL = _load_clark_flat("r8clark_ototal.csv"; value_col=false)

# ---------------------------------------------------------------------------
# Accessor helpers (1-based row/col, row-major storage)
# ---------------------------------------------------------------------------
@inline _r8cf(row,col)  = _R8CF[(row-1)*18 + col]
@inline _r8cfo(row,col) = _R8CFO[(row-1)*9  + col]
@inline _dibmen(row,col)= _DIBMEN[(row-1)*3  + col]
@inline _total(row,col) = _TOTAL[(row-1)*7   + col]
@inline _ototal(row,col)= _OTOTAL[(row-1)*7  + col]

# ---------------------------------------------------------------------------
# R8CLARK species remapping (r8prep.f lines 99-116)
# ---------------------------------------------------------------------------
function _r8_remap_spec(spec::Int)
    (spec == 123 || spec == 197)          && return 100   # parens: && binds tighter than ||
    spec == 268                            && return 261
    spec ∈ (313,314,317,650,651,691,711,742,762,920,930,545,546) && return 300
    spec ∈ (521,550,580,601,602,318)      && return 500
    spec ∈ (804,817,820,823,825,826,830,834) && return 800
    return spec
end

# ---------------------------------------------------------------------------
# Coefficient lookup: returns (R,C,E,P,B,A, Ro,Co,Eo,Po,Bo,Ao,
#                               A4,B4,AFI,BFI, A17,B17, A17o,B17o,
#                               SPGRP, sppIdx, ptr, errFlg)
# for the htTot>0 case (always used from NATCRS).
# ---------------------------------------------------------------------------
function _r8clark_lookup(voleq::AbstractString)
    errFlg = 0
    geoa = 0
    spec = 0
    regn = 0
    # Parse voleq: "8{geoa}1CLKE{sss}" → geoa from pos 2, spec from pos 8-10. `tryparse` (returns nothing on
    # failure) is semantically identical to the old `parse`+try/catch but WITHOUT throwing — for a blank
    # voleq (snt01's default) the old code threw+caught an exception on EVERY per-tree volume call (the
    # dominant allocation here). `tryparse` uses the same whitespace-tolerant parse rules, so bit-identical.
    length(voleq) >= 10 || return nothing, 1
    # SubString views (not string(voleq[2]) / voleq[8:10], which each allocate a fresh String every per-tree,
    # per-cycle volume call) — tryparse on a SubString uses the same whitespace-tolerant parse ⇒ bit-identical,
    # allocation-free (the parse result is a per-species constant; this is the hot-path volume driver).
    geoa = tryparse(Int, SubString(voleq, 2, 2))
    spec = tryparse(Int, SubString(voleq, 8, 10))
    (geoa === nothing || spec === nothing) && return nothing, 6
    (geoa < 1 || geoa > 9 || geoa == 8) && return nothing, 1

    spec = _r8_remap_spec(spec)

    # Sequential search in DIBMEN for sppIdx
    sppIdx = 0
    for k in 1:49
        s = Int(_dibmen(k,1))
        if s == spec
            sppIdx = k; break
        elseif s > spec
            break
        end
    end
    sppIdx == 0 && return nothing, 1

    fixDI4  = _dibmen(sppIdx, 2)   # pulpwood min dib (unused here but kept)
    fixDI79 = _dibmen(sppIdx, 3)   # sawlog min dib

    # Binary search in _R8CF for (geoa*1000 + spec)
    gspec = geoa*1000 + spec
    first_, last_ = 1, 182
    ptr = 0
    done = false
    lastflag = false
    while !done
        if first_ == last_; lastflag = true; end
        half = ((last_ - first_ + 1) ÷ 2) + first_
        check = Int(_r8cf(half,1))*1000 + Int(_r8cf(half,2))
        if gspec == check
            ptr = half; done = true
        elseif gspec > check
            first_ = half
        else
            last_ = max(half - 1, first_)
        end
        if lastflag && !done
            if geoa == 9
                return nothing, 6
            else
                geoa = 9
                gspec = 9000 + spec
                first_ = 135; last_ = 182
                lastflag = false
            end
        end
    end
    ptr == 0 && return nothing, 6

    spgrp = round(Int, _r8cf(ptr, 3))
    (spgrp != 100 && spgrp != 300 && spgrp != 500) && return nothing, 6

    # Inside-bark taper coefficients from TOTAL
    R  = _total(sppIdx, 2)
    C  = _total(sppIdx, 3)
    E  = _total(sppIdx, 4)
    P  = _total(sppIdx, 5)
    B  = _total(sppIdx, 6)
    A  = _total(sppIdx, 7)

    # Outside-bark taper coefficients from OTOTAL
    Ro = _ototal(sppIdx, 2)
    Co = _ototal(sppIdx, 3)
    Eo = _ototal(sppIdx, 4)
    Po = _ototal(sppIdx, 5)
    Bo = _ototal(sppIdx, 6)
    Ao = _ototal(sppIdx, 7)

    # DBH → inside-bark DBH coefficients
    A4  = _r8cf(ptr, 4)
    B4  = _r8cf(ptr, 5)

    # Form class coefficients (inside-bark DIB17 from outside-bark DIB17)
    AFI = _r8cf(ptr, 6)
    BFI = _r8cf(ptr, 7)

    # A17/B17 for htTot > 0 case (inside-bark)
    A17  = _r8cf(ptr, 14)
    B17  = _r8cf(ptr, 15)

    # A17/B17 for htTot > 0 case (outside-bark, from R8CFO col 4-5)
    A17o = _r8cfo(ptr, 4)
    B17o = _r8cfo(ptr, 5)

    return (R=R, C=C, E=E, P=P, B=B, A=A,
            Ro=Ro, Co=Co, Eo=Eo, Po=Po, Bo=Bo, Ao=Ao,
            A4=A4, B4=B4, AFI=AFI, BFI=BFI,
            A17=A17, B17=B17, A17o=A17o, B17o=B17o,
            spgrp=spgrp, sppIdx=sppIdx, ptr=ptr), 0
end

# ---------------------------------------------------------------------------
# r9cuft: 3-segment Clark taper cubic volume integral
# Translated from r9clark.f lines 961-1113.
# Uses inside-bark coefficients: R,C,E,P,B,A,totHt,dbhIb,dib17
# Returns cubic feet.
# ---------------------------------------------------------------------------
# NVEL r9clark.f "number out of range" guard (NVEL 8ab71d4 r9ht + 3c9756a/3d9780d r9cuft/r9dib, vollib 20261216):
# `(1-h/totht)**p` is taken as 0 when `(totht-h) .LE. 0.2 .AND. p .GT. 16.0`, else powf. Replaces the 2023
# `(1-17.3/totht) .LT. 0.005748 .AND. p .GT. 14` form. One helper for every Clark Y/YL/YU term (r9cuft Y, YL, YU;
# r9ht Y; r9dib Y) in both the R8 (SN) and R9 (CS/LS/NE) kernels. All REAL*4 (0.2/16.0 single literals).
@inline _r9_ypow(h::Float32, totht::Float32, p::Float32)::Float32 =
    ((totht - h) <= 0.2f0 && p > 16f0) ? 0f0 : fpow(1f0 - h / totht, p)

function _r9cuft(r::Float32, c::Float32, e::Float32, p::Float32, b::Float32, a::Float32,
                 totht::Float32, dbhib::Float32, dib17::Float32,
                 lowrHt::Float32, upprHt::Float32)::Float32
    # R9CUFT (r9clark.f:961-1113) is REAL*4 throughout: Float32 literals, `**r`/`**p` = powf (fpow), integer
    # powers expanded. The old R8 copy computed in Float64 (Float64 literals promoted every term), which rounds
    # differently: mortmsb.key live FVSsn cycle 21 841CLKE531 D 38.292484 H 99.730515 saw cuft 290.63528 vs live
    # 290.63531 ⇒ topwood 293.1853−cfVol = 2.5500183 → NINT 2.6 vs live 2.549988 → 2.5. One kernel for R8 (SN) and
    # R9 (CS/LS/NE, `_r9_cuft`).
    upprHt <= 0f0 && return 0f0
    G = fpow(1f0 - 4.5f0 / totht, r)
    W = (c + e / dbhib^3) / (1f0 - G)
    X = fpow(1f0 - 4.5f0 / totht, p)
    Y = _r9_ypow(17.3f0, totht, p)                         # r9clark.f:1016-1020 (NVEL 3c9756a)
    Z = (dbhib^2 - dib17^2) / (X - Y)
    T = dbhib^2 - Z * X
    L1 = max(lowrHt, 0f0); U1 = min(upprHt, 4.5f0)
    L2 = max(lowrHt, 4.5f0); U2 = min(upprHt, 17.3f0)
    L3 = max(lowrHt, 17.3f0); U3 = min(totht, upprHt)
    YL = _r9_ypow(L2, totht, p); YU = _r9_ypow(U2, totht, p)   # r9clark.f:1031-1041 (NVEL 3d9780d)
    I1 = lowrHt < 4.5f0 ? 1f0 : 0f0
    I2 = lowrHt < 17.3f0 ? 1f0 : 0f0
    I3 = upprHt > 4.5f0 ? 1f0 : 0f0
    I4 = upprHt > 17.3f0 ? 1f0 : 0f0
    I5 = (L3 - 17.3f0) < a * (totht - 17.3f0) ? 1f0 : 0f0
    I6 = (U3 - 17.3f0) < a * (totht - 17.3f0) ? 1f0 : 0f0
    V1 = 0f0; V2 = 0f0; V3 = 0f0
    if I1 > 0f0
        V1 = I1 * dbhib^2 * ((1f0 - G * W) * (U1 - L1) +
             W * (fpow(1f0 - L1 / totht, r) * (totht - L1) -
                  fpow(1f0 - U1 / totht, r) * (totht - U1)) / (r + 1f0))
    end
    if I2 > 0f0 && I3 > 0f0
        V2 = T * (U2 - L2) + Z * (YL * (totht - L2) - YU * (totht - U2)) / (p + 1f0)   # r9clark.f:1094-1096 (3d9780d)
    end
    if I4 > 0f0
        V3 = dib17^2 * (b * (U3 - L3) - b * ((U3 - 17.3f0)^2 - (L3 - 17.3f0)^2) / (totht - 17.3f0) +
             (b / 3f0) * ((U3 - 17.3f0)^3 - (L3 - 17.3f0)^3) / (totht - 17.3f0)^2 +
             I5 * (1f0 / 3f0) * ((1f0 - b) / a^2) * (a * (totht - 17.3f0) - (L3 - 17.3f0))^3 / (totht - 17.3f0)^2 -
             I6 * (1f0 / 3f0) * ((1f0 - b) / a^2) * (a * (totht - 17.3f0) - (U3 - 17.3f0))^3 / (totht - 17.3f0)^2)
    end
    cfVol = 0.005454154f0 * (V1 + V2 + V3)
    return cfVol < 0f0 ? 0f0 : cfVol
end

# ---------------------------------------------------------------------------
# r9ht: height from inside/outside-bark diameter.
# Translated from r9clark.f lines 1244-1358.
# For R8 we call this with outside-bark coefficients (Ro,Co,Eo,Po,Bo,Ao,
#   totHt, dbhOb, dob17) and stmDib = outside-bark top diameter.
# ---------------------------------------------------------------------------
# FVS R9HT (r9clark.f:1267-1360) — height to a given inside-bark diameter, Float32 (`REAL*4`) throughout
# to match Fortran's op sequence (real Clark powers via Float32 `^`, `**(1/r)`/`**(1/p)`/`**0.5`, integer
# exponents as exact multiplications). The `sawHt`/`plpHt` this returns drive the even-foot LOG segmentation
# (LEFTOV → INT rounding in R9LOGLEN); computing in Float64 and rounding once makes sawHt 1 ULP off FVS's
# Float32, which at large trees tips LEFTOV across an even-foot INT knife-edge → different log tops/DIBs →
# a whole Scribner board-foot step. Faithful Float32 keeps the segmentation bit-exact.
function _r9ht(R::Real, C::Real, E::Real, P::Real, B::Real, A::Real,
               totHt::Real, dbhIb::Real, dib17::Real, stmDib::Real)
    R = Float32(R); C = Float32(C); E = Float32(E); P = Float32(P); B = Float32(B); A = Float32(A)
    totHt = Float32(totHt); dbhIb = Float32(dbhIb); dib17 = Float32(dib17); stmDib = Float32(stmDib)
    G = fpow(1f0 - 4.5f0/totHt, R)                       # Clark real powers via gfortran companion (doctrine #8)
    W = (C + E/dbhIb^3) / (1f0 - G)
    X = fpow(1f0 - 4.5f0/totHt, P)
    Y = _r9_ypow(17.3f0, totHt, P)                       # r9clark.f:1310-1315 r9ht guard (NVEL 8ab71d4)
    Z = (X - Y) > 1f-10 ? (dbhIb^2 - dib17^2) / (X - Y) : 0.0f0

    Im = stmDib^2 > B*(A-1f0)^2*dib17^2 ? 1.0f0 : 0.0f0
    Qa =  B + Im*(1f0-B)/A^2
    Qb = -2f0*B - Im*2f0*(1f0-B)/A
    Qc =  B + (1f0-B)*Im - stmDib^2/dib17^2

    Is = stmDib >= dbhIb ? 1.0f0 : 0.0f0
    Ib = (stmDib < dbhIb && stmDib >= dib17) ? 1.0f0 : 0.0f0
    It = stmDib < dib17 ? 1.0f0 : 0.0f0

    stemHt = 0.0f0
    if Is > 0f0
        xxx = (stmDib^2/dbhIb^2 - 1f0)/W + G
        xxx > 0f0 && (stemHt = totHt*(1f0 - fpow(xxx, 1f0/R)))
    elseif Ib > 0f0
        xxx = X - (dbhIb^2 - stmDib^2)/Z
        xxx > 0f0 && (stemHt = totHt*(1f0 - fpow(xxx, 1f0/P)))
    else
        xxx = Qb^2 - 4f0*Qa*Qc
        xxx > 0f0 && (stemHt = 17.3f0 + (totHt - 17.3f0)*((-Qb - fpow(xxx, 0.5f0))/(2f0*Qa)))
    end
    return max(stemHt, 0.0f0)
end

# ---------------------------------------------------------------------------
# R8 form-class minimum DIB17 (r8prep.f lines 346-365)
# ---------------------------------------------------------------------------
function _r8_fcmin_adj(dib17::Float32, dbhOb::Float32, htTot::Float32, spgrp::Int, spec::Int)
    (spec == 221 || spec == 222 || spec == 544) && return dib17
    fcmin = if spgrp == 100
        htTot < 32.5 ? 56 : htTot < 37.5 ? 64 : htTot < 42.5 ? 66 : 67
    elseif spgrp == 300
        htTot < 32.5 ? 57 : htTot < 37.5 ? 60 : htTot < 42.5 ? 64 : 67
    else
        htTot < 32.5 ? 58 : htTot < 37.5 ? 65 : htTot < 42.5 ? 67 : 69
    end
    fcdib = dbhOb * Float32(fcmin) * 0.01f0
    htTot < 47.5f0 && dib17 < fcdib && return fcdib
    return dib17
end

# ---------------------------------------------------------------------------
# Main entry point: compute vol[15] for one tree using R8 Clark equations.
# Called from NATCRS when VEQNNC[ispc] starts with '8' and contains "CLKE".
#
# Arguments:
#   voleq  — e.g. "841CLKE131"
#   dbhOb  — DBH outside bark (inches)
#   htTot  — total height (feet)
#   mTopp  — sawtimber top diam ob (inches); 0 → use default (7 softwood / 9 hardwood)
#   mTopS  — pulpwood top diam ob (inches); 0 → use default (4)
#   stump  — stump height (feet); 0 → use 1.0
#   prod   — '01' sawtimber, '02' pulpwood
# Returns vol[15] array (same indices as NVEL vol array).
# ---------------------------------------------------------------------------
function _R8CLARK_VOL(voleq::AbstractString, dbhOb::Float32, htTot::Float32,
                      mTopp::Float32, mTopS::Float32, stump::Float32,
                      prod::AbstractString; log_dib::Union{Nothing,Vector{NTuple{2,Float32}}} = nothing,
                      log_cuft::Union{Nothing,Vector{NTuple{2,Float32}}} = nothing,
                      intl_bf::Bool = false, spflg::Bool = true,
                      buf::Union{Nothing,Vector{Float32}} = nothing,
                      logbuf::Union{Nothing,Vector{Float32}} = nothing,
                      clk::Bool = true, ht1prd::Float32 = 0f0, ht2prd::Float32 = 0f0)
    # `clk` = false: VOLEQ(4:6) is not 'CLK' (ON, an 8xxDVEE number): mrules.f's default log rules. `ht1prd`/`ht2prd` = merch
    # heights given on entry (canada/on/varvol.f's second call): r9clark.f:239, :294 then use them instead of the taper.
    # `intl_bf`: report vol[10] as INTERNATIONAL ¼" board feet instead of Scribner. FVS volinit2.f:291-297
    # replaces vol(2) with vol(10) (International) for R8 National Forests IFORST∈{4,5,8,11,12,14,19,20,21,
    # 22,24,30}; other R8 forests keep Scribner. Same even-foot sawtimber bucking, different per-log rule.
    # `log_dib` / `log_cuft`: opt-in ECVOL per-log buffers (econ_log_bufs) — board logs via `_r8_ecvol_bf_logs!`,
    # cubic via `_r8_ecvol_ft3_logs!` (R9LGCFT, renormalized to VOL(4)+VOL(7)), filled in the sawtimber block with the
    # SAME merch params. nothing (all non-ECON callers) ⇒ no extra work; return arity unchanged.

    # Optional caller-supplied 15-vector (pillar-2: the hot volume path reuses a per-cycle buffer instead
    # of allocating a fresh vector per tree). Zeroed here so the fill logic is identical to zeros(15). The
    # caller must consume the result before the next call reusing the SAME buffer (volume.jl passes two
    # distinct buffers because v and vb have overlapping lifetimes). Default nothing ⇒ allocate (all other
    # callers unchanged).
    vol = buf === nothing ? zeros(Float32, 15) : fill!(buf, 0f0)
    # Returns (vol, sawHt, plpHt): the merch heights to the sawtimber and pulpwood
    # top diameters (= HT1PRD/HT2PRD in fvsvol.f), used to set HT2TD (merch top ht).
    dbhOb < 1.0f0 && return vol, 0.0f0, 0.0f0   # volinit.f 168: DBH<1 → no volume
    if _r8_oldclark(voleq)                      # VOLEQNUM's 8g4 / 8g7 / 8g8 / 8g9 CLKE numbers (r8vol.jl)
        scr, vol[4], vol[7], itl, ht1, ht2 = r8clark_old(voleq, dbhOb, htTot, mTopp, stump, prod == "01"; spflg = spflg,
                                                         log_dib = log_dib, log_cuft = log_cuft)
        vol[10] = intl_bf ? itl : scr
        return vol, ht1, ht2
    end

    # Short-tree handling (r8prep.f 328-340 / r9totHt): for htTot < 17.4 the
    # taper model uses topHt=17.4 and cubic volumes are scaled `cfVol*shrtHt/17.3`, left to right in REAL*4 (r9clark.f:227;
    # MEASURED SN 216863908010854 SU D1.41 H16.73: exactly 0.35 ⇒ live 0.3, the pre-divided ratio gave 0.4).
    short  = htTot < 17.4f0
    shrtHt = htTot

    coef, err = _r8clark_lookup(voleq)
    err != 0 && return vol, 0.0f0, 0.0f0

    (; R, C, E, P, B, A, Ro, Co, Eo, Po, Bo, Ao,
       A4, B4, AFI, BFI, A17, B17, A17o, B17o, spgrp, sppIdx, ptr) = coef

    spec = Int(_dibmen(sppIdx, 1))

    # Compute inside-bark DBH at 4.5', floored to species min FIXDI4 (r8prep.f 291)
    fixdi4 = _dibmen(sppIdx, 2)
    dbhIb = A4 + B4*dbhOb
    if dbhIb < fixdi4; dbhIb = fixdi4; end

    # totHt = htTot for normal trees; = 17.4 (topHt) for short trees (r9totHt)
    totHt = short ? 17.4f0 : htTot

    # DIB17: inside-bark diameter at 17.3' from dbhOb
    dib17 = dbhOb*(A17 + B17*(17.3f0/totHt)^2)
    dib17 = max(dib17, 0.1f0)

    # Form class minimum adjustment
    dib17 = _r8_fcmin_adj(dib17, dbhOb, totHt, spgrp, spec)

    # Secondary-coefficient DIB17 (COEFFSO%DIB17, r8prep.f:366 + the :507 floor). For 221/222/544
    # (baldcypress/pondcypress/green-ash) live SKIPS the (FCLSS−AFI)/BFI step (r8prep.f:346) so
    # COEFFSO%DIB17 stays 0 and the :507 floor sets it = COEFFS%DIB17 (=dib17); every other species
    # uses (dib17−AFI)/BFI. Applying the :507 floor unconditionally is faithful — it's a no-op for the
    # other species (BFI<1 ⇒ (dib17−AFI)/BFI > dib17) and yields dib17 for the special three.
    dob17 = (spec == 221 || spec == 222 || spec == 544) ? dib17 : (dib17 - AFI)/BFI
    dob17 = max(dob17, dib17)                # r8prep.f:507  COEFFSO%DIB17 = max(.., COEFFS%DIB17)
    dob17 = max(dob17, 0.1f0)

    # Merch defaults from R8 MRULES (mrules.f line 337-369)
    stump0 = stump
    stump  = stump > 0 ? stump : (prod == "01" ? 1.0f0 : 0.5f0)
    maxLen = 8.0f0
    minLen = 2.0f0
    merchL = prod == "08" ? 12.0f0 : 8.0f0   # min merch length (mrules.f 344-345)
    trim   = _R8_MRULES_TRIM                 # mrules.f:362 (NVEL 8ab71d4 vollib 20261210: 0.5 → 0.3, "same as R9 trim")
    sawDib = mTopp > 0 ? mTopp : (spec < 300 ? 7.0f0 : 9.0f0)
    plpDib = mTopS > 0 ? mTopS : 4.0f0

    if !clk
        maxLen, minLen, _, merchL, trim, sawDib, plpDib, stump = _r9_mrules(spec, prod, mTopp, mTopS, stump0, false)
    end

    isProd1 = prod == "01"

    # 1. Total cubic volume (stump to tip) — r9clark.f 221-227
    vol[1] = _r9cuft(R,C,E,P,B,A, totHt,dbhIb,dib17, stump, totHt)
    if short; vol[1] = vol[1]*shrtHt/17.3f0; end

    # 2. Pulpwood height (height to plpDib using outside-bark coefs)
    #    r9clark.f 260: zeroed if shorter than merchL+stump+trim
    plpHt = ht2prd > 0f0 ? ht2prd : min(_r9ht(Ro,Co,Eo,Po,Bo,Ao, totHt,dbhOb,dob17, plpDib), totHt)
    if plpHt < merchL + stump + trim
        plpHt = 0.0f0
    end

    sawHt = 0.0f0; rawSawHt = 0.0f0
    if isProd1
        # 3. Sawtimber height (height to sawDib using outside-bark coefs). `rawSawHt` is the
        # un-truncated height to the merch top (= VOLINIT's HT1PRD), needed by the caller for the
        # Region-8 "≥10 ft of product" rule (fvsvol.f); `sawHt` is the merch-length-zeroed version
        # used for the cubic/board volumes here.
        rawSawHt = ht1prd > 4.5f0 ? ht1prd : min(_r9ht(Ro,Co,Eo,Po,Bo,Ao, totHt,dbhOb,dob17, sawDib), totHt)
        sawHt = rawSawHt
        if sawHt < merchL + stump + trim   # r9clark.f 320
            sawHt = 0.0f0
        end

        # 4. Sawtimber cubic (vol[4]) — r9clark.f 349-354
        if sawHt > stump
            vol[4] = _r9cuft(R,C,E,P,B,A, totHt,dbhIb,dib17, stump, sawHt)
            if short; vol[4] = vol[4]*shrtHt/17.3f0; end
        end

        # 5. Topwood cubic (vol[7] = merch to plpHt minus saw part)
        if plpHt > sawHt && plpHt > stump
            plpCf = _r9cuft(R,C,E,P,B,A, totHt,dbhIb,dib17, stump, plpHt)
            if short; plpCf = plpCf*shrtHt/17.3f0; end
            vol[7] = max(plpCf - vol[4], 0.0f0)
        end
    else
        # Pulpwood only: vol[4] = total merch cubic — r9clark.f 264-276
        if plpHt - stump >= minLen
            vol[4] = _r9cuft(R,C,E,P,B,A, totHt,dbhIb,dib17, stump, plpHt)
            if short; vol[4] = vol[4]*shrtHt/17.3f0; end
        end
    end

    # 6. Board feet — Scribner by default, or International ¼" (vol(10)) for the R8 forests that use it.
    # SN's 8x1CLK equations run R9CLARK (volinit.f:397 VOLEQ(3:3)='1'), whose R9LOGS returns ERRFLG=12 when the stem needs
    # more than its 20 LOGLEN slots; r9clark.f:372-390 then keeps the rounded cubic, sets VOL(2)=0 and returns before
    # R9BDFT (VOL(10) 0) — the same `_r9_logs_overflow` test as the R9 path. PLPHT reaches R9LOGS only when the pulp
    # section ran (SPFLG=1, fvsvol.f:257-258 CF call); the separate board call (fvsvol.f:356-405) has SPFLG=0.
    # SN 161242846010854: AS D19.8 H262 ⇒ sawHt 175.06 ⇒ INT(174.06/8.3)=20 + a leftover log ⇒ JLOG 21 ⇒ no board feet.
    toomanylogs = isProd1 && _r9_logs_overflow(sawHt, spflg ? plpHt : 0f0, stump, minLen, maxLen, trim)
    if isProd1 && sawHt > stump && !toomanylogs
        vol[10] = intl_bf ?
            _r8_intlqtr_bf(R,C,E,P,B,A, totHt,dbhIb,dib17, sawHt, stump, minLen, maxLen, trim) :
            _r8_scribner_bf(R,C,E,P,B,A, totHt,dbhIb,dib17,
                                   sawHt, plpHt, stump, minLen, maxLen, trim; logbuf = logbuf)
        # R9LOGS buckets topwood to PLPHT only when the pulp section ran (SPFLG=1); the BFPFLG=0 board call
        # (fvsvol.f:356-405, SPFLG=0) bucks sawlogs only (MEASURED FVSsn_up BFVOLUME split: BFLDIA has no topwood logs).
        lplp = spflg ? plpHt : 0f0
        log_dib !== nothing && _r8_ecvol_bf_logs!(log_dib, R,C,E,P,B,A, totHt,dbhIb,dib17,
                                   sawHt, lplp, stump, minLen, maxLen, trim)
        log_cuft !== nothing && _r8_ecvol_ft3_logs!(log_cuft, R,C,E,P,B,A, totHt,dbhIb,dib17,
                                   sawHt, lplp, stump, minLen, maxLen, trim, vol[4] + vol[7])
    end

    # 7. Stump volume (vol[14]) and tip volume (vol[15])
    vol[14] = _r9cuft(R,C,E,P,B,A, totHt,dbhIb,dib17, 0.0f0, stump)

    # Round to match Fortran NINT() = round-half-AWAY-from-zero (NOT Julia round()'s ties-to-even).
    vol[1]  = Float32(round(vol[1]*10, RoundNearestTiesAway)/10)
    vol[4]  = Float32(round(vol[4]*10, RoundNearestTiesAway)/10)
    vol[7]  = Float32(round(vol[7]*10, RoundNearestTiesAway)/10)
    vol[10] = Float32(round(vol[10], RoundNearestTiesAway))
    vol[15] = max(vol[1] - vol[4] - vol[7], 0.0f0)   # r9clark.f:463-464 tip = the ROUNDED vol(1)−vol(4)−vol(7)

    return vol, rawSawHt, plpHt
end

# ---------------------------------------------------------------------------
# International ¼" board feet (r9bdft vol(10), r9clark.f:1482) over the SAWTIMBER section [stump, sawHt].
# Same even-foot bucking as `_r8_scribner_bf` (R9LOGLEN) + the R8 Clark log-top DIB, but the per-log board
# is the International rule (`_r9_intl_log`, shared with the R9/NE path) instead of the Scribner table.
# FVS uses this (volinit2.f:296 VOL(2)=VOL(10)) for R8 National Forests {4,5,8,11,12,14,19,20,21,22,24,30}.
# ---------------------------------------------------------------------------
function _r8_intlqtr_bf(R, C, E, P, B, A, totHt, dbhIb, dib17,
                        sawHt, stump, minLen, maxLen, trim)
    lmerch = sawHt - stump
    nlogp  = clamp(floor(Int, lmerch / (maxLen + trim)), 0, 39)
    leftov = lmerch - (maxLen + trim) * nlogp - trim
    logLen = zeros(Float32, 40); tlogs = 0
    if !(lmerch < minLen + trim || (nlogp == 0 && leftov < minLen + trim))
        for i in 1:nlogp; logLen[i] = maxLen; end
        if leftov >= minLen + trim
            nlogp += 1; logLen[nlogp] = leftov
        end
        if nlogp == 1
            logLen[1] = Float32(floor(Int, logLen[1]) ÷ 2 * 2)
        elseif leftov < minLen
            logLen[nlogp] = Float32(floor(Int, logLen[nlogp]) ÷ 2 * 2)
        else
            combined = maxLen + leftov
            logLen[nlogp]   = Float32(floor(Int, combined / 2) ÷ 2 * 2)
            logLen[nlogp-1] = Float32((floor(Int, combined - logLen[nlogp]) ÷ 2) * 2)
        end
        tlogs = nlogp
    end
    tlogs == 0 && return 0f0
    bf = 0f0; ht = stump
    for i in 1:tlogs
        len = logLen[i]
        ht = ht + trim + len                                        # R9LOGDIB r9logs.f:334 HT=HT+TRIM+LOGLEN(I) = (HT+TRIM)+LOGLEN, left-assoc
        idib = trunc(Int, _r9dib_clark(R,C,E,P,B,A, totHt,dbhIb,dib17, ht) + 0.499f0)  # r9logdib INT(DIB+0.499)
        bf += _r9_intl_log(len, idib)
    end
    return round(bf, RoundNearestTiesAway)                          # r9bdft:1499 vol(10)=NINT
end

# ---------------------------------------------------------------------------
# Scribner board-foot volume using r9logs segmentation + r9bdft table lookup.
# Translated from r9logs.f and r9clark.f r9bdft subroutine.
# ---------------------------------------------------------------------------
function _r8_scribner_bf(R, C, E, P, B, A, totHt, dbhIb, dib17,
                          sawHt, plpHt, stump, minLen, maxLen, trim;
                          logbuf::Union{Nothing,Vector{Float32}} = nothing)
    # Segment sawtimber section into logs
    lmerch = sawHt - stump
    nlogp  = floor(Int, lmerch / (maxLen + trim))
    # Guard against a degenerate sawHt (no real tree exceeds the 40-slot/340-ft
    # capacity; the Fortran fixed-size LOGLEN array relies on the same). Clamp so
    # the indexing below (incl. the nlogp+1 at line ~960) cannot overflow.
    nlogp  = clamp(nlogp, 0, 39)
    leftov = lmerch - (maxLen + trim)*nlogp - trim

    # Compute log lengths (even-length trimmed); 40-slot array handles trees up to 340 ft sawHt.
    # Optional caller buffer (pillar-2: reused per-cycle). Zeroed ⇒ identical fill to zeros(40).
    logLen = logbuf === nothing ? zeros(Float32, 40) : fill!(logbuf, 0f0)
    tlogs = 0

    if !(lmerch < minLen + trim || (nlogp == 0 && leftov < minLen + trim))
        for i in 1:nlogp
            logLen[i] = maxLen
        end
        if leftov >= minLen + trim
            nlogp += 1
            logLen[nlogp] = leftov
        end
        # Round last/second-to-last to even feet
        if nlogp == 1
            logLen[1] = Float32(floor(Int, logLen[1]) ÷ 2 * 2)
        elseif leftov < minLen
            logLen[nlogp] = Float32(floor(Int, logLen[nlogp]) ÷ 2 * 2)
        else
            combined = maxLen + leftov
            logLen[nlogp]   = Float32(floor(Int, combined/2) ÷ 2 * 2)
            logLen[nlogp-1] = Float32((floor(Int, combined - logLen[nlogp]) ÷ 2) * 2)
        end
        tlogs = nlogp
    end

    tlogs == 0 && return 0.0f0

    # vol[2] = Scribner board feet (r9bdft). For SN, METHB=6 → bbfv = vol(2)
    # Scribner (vol(10) International is only used when METHB==9). The log-end
    # DIB is ROUNDED to the nearest inch: INT(DIB+0.499) (r9logdib.f 344), then
    # bf per log = nint(len*scrbnr(iDib)). Height accumulates stump + Σ(trim+len).
    bf_total = 0.0f0
    ht = stump
    for i in 1:tlogs
        len = logLen[i]
        ht_top = ht + trim + len
        dib_top = _r9dib_clark(R,C,E,P,B,A, totHt,dbhIb,dib17, ht_top)
        idib = trunc(Int, dib_top + 0.499f0)   # r9logdib: LOGDIA = INT(DIB+0.499)
        if idib >= 1 && idib <= 120
            bf_total += round(len * Float32(_SCRBNR[idib]), RoundNearestTiesAway)
        end
        ht = ht_top
    end
    return bf_total
end

# R9LOGLEN (r9logs.f:207) — assign even-foot log lengths for one stem segment. Fills `logLen[ilog..]`
# (maxLen logs + a rounded leftover) and returns the last index used. `numseg` is the segment's log
# count (NOLOGP for sawtimber, NOLOGS for topwood); `leftov` the residual merch length past the full logs.
function _r9loglen!(logLen::Vector{Float32}, ilog::Int, jlog::Int, numseg::Int,
                    minLen::Float32, maxLen::Float32, trim::Float32, leftov::Float32)::Int
    if jlog > 0
        for i in ilog:jlog; logLen[i] = maxLen; end
    end
    if leftov >= minLen + trim
        numseg += 1; jlog += 1; logLen[jlog] = leftov
    end
    if numseg == 1                                                   # single log → whole even feet
        logLen[ilog] = Float32(trunc(Int, trunc(Int, logLen[ilog]) / 2) * 2)
    elseif leftov < minLen                                          # short leftover folded into last log
        logLen[jlog] = Float32(trunc(Int, trunc(Int, logLen[jlog]) / 2) * 2)
    else                                                            # resegment top two logs to even feet
        logLen[jlog]   = Float32(trunc(Int, (maxLen + leftov) / 2))
        logLen[jlog]   = Float32(trunc(Int, logLen[jlog] / 2) * 2)
        logLen[jlog-1] = Float32(trunc(Int, maxLen + leftov - logLen[jlog]))
        logLen[jlog-1] = Float32(trunc(Int, logLen[jlog-1] / 2) * 2)
    end
    return jlog
end

# ECVOL board logs of an R8 CLARK call (ecvol.f via fvsvol.f BFLDIA/BFLVOL): R9LOGS (sawtimber + topwood segmentation,
# r9logs.f) → R9LOGDIB (class LOGDIA(I+1,1) = INT(DIB+0.499)) → R9BDFT (r9clark.f:1433) LOGVOL(1) = NINT(LEN·SCRBNR(INT(DIB)))
# for EVERY bucked log (saw AND pulp, to the pulpwood top) when NUMSEG = NOLOGP > 0. REGN 8 ⇒ no r9cor. Unlike
# `_r8_scribner_bf` (only the sawtimber logs = net vol[10]) the topwood logs are included, so Σ = ECHARV `treeVol`, the
# defProp numerator. Pushes (class DIB, bf) per log; stops at the first class DIB <= 0 (ecvol.f loop).
function _r8_ecvol_bf_logs!(logs, R, C, E, P, B, A, totHt, dbhIb, dib17,
                            sawHt, plpHt, stump, minLen, maxLen, trim)
    out = logs
    sawHt > 0f0 || return out
    logLen = zeros(Float32, 40)
    # --- Sawtimber segmentation (r9logs.f:74-102) ---
    lmerch = sawHt - stump
    nologp = clamp(trunc(Int, lmerch / (maxLen + trim)), 0, 39)
    leftov = lmerch - (maxLen + trim) * nologp - trim
    if !(lmerch < minLen + trim || (nologp == 0 && leftov < minLen + trim))
        nologp = _r9loglen!(logLen, 1, nologp, nologp, minLen, maxLen, trim, leftov)
    else
        nologp = 0
    end
    # --- Topwood (pulpwood) segmentation (r9logs.f:107-145) ---
    nologs = 0
    if plpHt > 0f0 && plpHt > sawHt
        sawTop = stump
        for i in 1:nologp; sawTop = sawTop + logLen[i] + trim; end   # r9logs.f:73 SAWHT=SAWHT+LOGLEN(I)+TRIM (left-assoc)
        lmerchp = plpHt - sawTop
        nologs = trunc(Int, lmerchp / (maxLen + trim))
        leftovp = lmerchp - (maxLen + trim) * nologs - trim
        if lmerchp < minLen + trim || (nologs == 0 && leftovp < minLen + trim)
            nologs = 0
        end
        if nologs > 0 || leftovp > minLen + trim
            ilog = nologp + 1
            jlog = ilog + nologs - 1
            if jlog <= 39
                jlog = _r9loglen!(logLen, ilog, jlog, nologs, minLen, maxLen, trim, leftovp)
                nologs = jlog - nologp
            else
                nologs = 0
            end
        end
    end
    tlogs = nologp + nologs
    (tlogs == 0 || nologp == 0) && return out                        # R9BDFT: IF(NUMSEG.GT.0)
    # --- R9LOGDIB + R9BDFT: DIB at each log top, round, gross Scribner per log ---
    ht = stump
    for i in 1:tlogs
        len = logLen[i]
        ht = ht + trim + len                                         # r9logs.f:334 HT=(HT+TRIM)+LOGLEN(I)
        dc = Float32(trunc(Int, _r9dib_clark(R,C,E,P,B,A, totHt,dbhIb,dib17, ht) + 0.499f0))  # LOGDIA(I+1,1)
        dc > 0f0 || break
        idib = trunc(Int, dc)                                        # R9BDFT iDib = int(dib)
        push!(out, (dc, round(len * Float32(_SCRBNR[min(idib, 120)]), RoundNearestTiesAway)))
    end
    return out
end

# ECVOL cubic logs of an R8 CLARK call (fvsvol.f CFLDIA/CFLVOL): R9LOGS (segmentation, shared with the board path) →
# R9LOGDIB (boundary DIBs) → R9LGCFT (r9logs.f:364). Each log's cubic is the Smalian estimate
# 0.00272708·(Dbot²+Dtop²)·len over the predicted (index-2) boundary DIBs, then ALL logs are renormalized
# so Σ = `cfvol` (= VOL(4)+VOL(7), the gross merch cubic; r9clark.f:428) = ECHARV `treeVol`. Pushes
# (class DIB, cuft) per log, class = the log-top scaling DIB INT(DIB+0.499); same bucking as `_r8_ecvol_bf_logs!`.
function _r8_ecvol_ft3_logs!(logs, R, C, E, P, B, A, totHt, dbhIb, dib17,
                             sawHt, plpHt, stump, minLen, maxLen, trim, cfvol)
    out = logs
    (sawHt > 0f0 && cfvol > 0f0) || return out
    logLen = zeros(Float32, 40)
    # --- segmentation identical to _r8_ecvol_bf_logs! (R9LOGS sawtimber + topwood) ---
    lmerch = sawHt - stump
    nologp = clamp(trunc(Int, lmerch / (maxLen + trim)), 0, 39)
    leftov = lmerch - (maxLen + trim) * nologp - trim
    if !(lmerch < minLen + trim || (nologp == 0 && leftov < minLen + trim))
        nologp = _r9loglen!(logLen, 1, nologp, nologp, minLen, maxLen, trim, leftov)
    else
        nologp = 0
    end
    nologs = 0
    if plpHt > 0f0 && plpHt > sawHt
        sawTop = stump
        for i in 1:nologp; sawTop = sawTop + logLen[i] + trim; end   # r9logs.f:73 SAWHT=SAWHT+LOGLEN(I)+TRIM (left-assoc)
        lmerchp = plpHt - sawTop
        nologs = trunc(Int, lmerchp / (maxLen + trim))
        leftovp = lmerchp - (maxLen + trim) * nologs - trim
        if lmerchp < minLen + trim || (nologs == 0 && leftovp < minLen + trim)
            nologs = 0
        end
        if nologs > 0 || leftovp > minLen + trim
            ilog = nologp + 1
            jlog = ilog + nologs - 1
            if jlog <= 39
                jlog = _r9loglen!(logLen, ilog, jlog, nologs, minLen, maxLen, trim, leftovp)
                nologs = jlog - nologp
            else
                nologs = 0
            end
        end
    end
    tlogs = nologp + nologs
    tlogs == 0 && return out
    # --- R9LOGDIB boundary DIBs (index-2 predicted) + R9LGCFT Smalian, then renormalize to cfvol ---
    # boundary 1's DIB is at 4.5 ft (R9LOGDIB:24-26), NOT the stump; boundary I+1 at the cumulative log top.
    dib_bot = _r9dib_clark(R,C,E,P,B,A, totHt,dbhIb,dib17, 4.5f0)            # LOGDIA(1,2)
    sm = zeros(Float32, tlogs); idibs = zeros(Int, tlogs)
    tlogvol = 0f0
    ht = stump
    for i in 1:tlogs
        len = logLen[i]
        ht = ht + trim + len                                                # R9LOGDIB r9logs.f:334 HT=HT+TRIM+LOGLEN(I) = (HT+TRIM)+LOGLEN
        dib_top = _r9dib_clark(R,C,E,P,B,A, totHt,dbhIb,dib17, ht)           # LOGDIA(I+1,2)
        sm[i] = 0.00272708f0 * (dib_bot^2 + dib_top^2) * len                # R9LGCFT:392
        tlogvol += sm[i]
        idibs[i] = trunc(Int, dib_top + 0.499f0)                            # LOGDIA(I+1,1) = grading scaling-DIB
        dib_bot = dib_top
    end
    tlogvol > 0f0 || return out
    for i in 1:tlogs
        idibs[i] > 0 || break                                               # ecvol.f: while LOGDIA(log+1,1) > 0
        push!(out, (Float32(idibs[i]), sm[i] / tlogvol * cfvol))            # R9LGCFT:407 renormalize to cfvol
    end
    return out
end

# ---------------------------------------------------------------------------
# r9dib: inside-bark diameter at height stemHt.
# Translated from r9clark.f lines 1116-1241.
# ---------------------------------------------------------------------------
# FVS R9DIB (r9clark.f:1155-1226) — the Clark stem inside-bark diameter at a height. Computed ENTIRELY
# in Float32 (`REAL*4`), matching Fortran's op sequence: the real-exponent Clark powers (`**R`, `**P`,
# `**0.5`) use Float32 `^`, the integer exponents (`**2`,`**3`) are exact Float32 multiplications, and the
# final `(Ds+Db+Dt)**0.5` is `^0.5f0` (NOT `sqrt`) to match FVS's literal `**0.5`. Computing in Float64
# and rounding once at the end (the earlier form) makes the DIB *more* precise than FVS, which tips the
# `INT(DIB+0.499)` Scribner-bucket at log tops whose raw DIB sits ≈x.50 (the .499 knife-edge) → a whole
# Scribner-row board-foot step (~16 bf on a large tree). Faithful Float32 keeps the bucket bit-exact.
function _r9dib_clark(R::Real, C::Real, E::Real, P::Real, B::Real, A::Real,
                       totHt::Real, dbhIb::Real, dib17::Real, stemHt::Real)
    stemHt = Float32(stemHt)
    stemHt <= 0f0 && return 0.0f0
    R = Float32(R); C = Float32(C); E = Float32(E); P = Float32(P); B = Float32(B); A = Float32(A)
    totHt = Float32(totHt); dbhIb = Float32(dbhIb); dib17 = Float32(dib17)

    # Trap near-tip math errors
    if R < 0f0 && abs(stemHt - totHt) < 0.00001f0
        stemHt = stemHt - 0.1f0
    end

    Is = stemHt < 4.5f0
    Ib = stemHt >= 4.5f0 && stemHt <= 17.3f0
    It = stemHt > 17.3f0
    Im = stemHt < (17.3f0 + A*(totHt - 17.3f0))

    StTot = stemHt/totHt
    if flog(max(1f0 - StTot, 1f-20)) < (-20f0/abs(R))
        StTot = 1.0f0
    end

    Ds, Db, Dt = 0.0f0, 0.0f0, 0.0f0

    if Is
        Ds = dbhIb^2 * (1f0 + (C + E/dbhIb^3)*
             (fpow(1f0-StTot, R) - fpow(1f0-4.5f0/totHt, R)) /
             (1f0 - fpow(1f0-4.5f0/totHt, R)))
    end
    if Ib
        Db = dbhIb^2 - (dbhIb^2 - dib17^2)*
             (fpow(1f0-4.5f0/totHt, P) - fpow(1f0-stemHt/totHt, P)) /
             (fpow(1f0-4.5f0/totHt, P) - _r9_ypow(17.3f0, totHt, P))   # r9clark.f:1231-1240 r9dib Y (NVEL 3c9756a)
    end
    if It
        Dt = dib17^2*(B*(((stemHt-17.3f0)/(totHt-17.3f0))-1f0)^2
             + (Im ? ((1f0-B)/A^2)*(A-(stemHt-17.3f0)/(totHt-17.3f0))^2 : 0.0f0))
    end

    val = Ds + Db + Dt
    val > 0f0 || return 0.0f0
    return fpow(val, 0.5f0)
end
