# =============================================================================
# nvel_dve.jl — NVEL's direct volume estimators (volume/NVEL/dvest.f) that key on an equation NUMBER: one Julia routine per
# Fortran routine, every equation of its table. Defaults use a few of them (IE/EM/CI aspen, birch, cottonwood, pinyon; AK's
# A00DVEW); VOLEQNUM reaches all.
#
#   r1kemp.f   102-106DVEW   nvel_r1kemp      r1allen.f  101DVEW        nvel_r1allen (R1ALLENB board, R1ALLENC cubic)
#   r2oldv.f   2xxDVEW       nvel_r2oldv      r6vol2.f   60xDVEW        nvel_r6vol2 (board call only)
#   r10d2h.f   A0xDVEW       nvel_r10d2h
#   r3d2hv.f / HANN_PP       cr_dve_vol (cr_dve_vol.jl)   r4d2h.f  r4d2h_vol1 (teton/volume.jl)   r5harv.f  nc_r5harv_vol
#
# Every routine returns `NvelVol`; VOL(2) and VOL(10) are ANINTed on the way out of DVEST (dvest.f:142-147; VOL(1)/VOL(4) not
# since 2025/05/07). `board` = the NATCRS board call (PROD '01', BFPFLG 1) against the cubic call (PROD '02', BFPFLG 0).
# =============================================================================

"One VOLINIT call: TVOL(1), (2), (4), (7), (10) and HT1PRD."
struct NvelVol
    v1::Float32
    v2::Float32
    v4::Float32
    v7::Float32
    v10::Float32
    ht1::Float32
end
const _NVEL_ZERO = NvelVol(0f0, 0f0, 0f0, 0f0, 0f0, 0f0)

"""
    nvel_dve(eq, d, h; board, live, mtopp, bark, fclass) -> NvelVol

DVEST (volume/NVEL/dvest.f) for the western equation numbers: the first character of VOLEQ is the region. `board` = the
PROD '01' / BFPFLG 1 call. FCLASS = 1 is a single-stem woodland tree (MSTEM). `length(eq) < 10` (blank VOLEQ) ⇒ zeros.
"""
function nvel_dve(eq::AbstractString, d::Float32, h::Float32; board::Bool = false, live::Bool = true,
                  mtopp::Float32 = 0f0, bark::Float32 = 0f0, fclass::Int = 0)::NvelVol
    (length(eq) < 10 || d < 1f0) && return _NVEL_ZERO
    c1 = eq[1]
    if c1 == '1'                                                               # dvest.f:28-69
        g = SubString(eq, 2, 3)
        g == "01" && return nvel_r1allen(eq, d, h, bark, mtopp, board)
        g in ("02", "03", "04", "05", "06") && return nvel_r1kemp(eq, d, h, live, board)
        return _NVEL_ZERO
    elseif c1 == '2'
        return nvel_r2oldv(eq, d, h, mtopp; fclass = fclass, prod01 = board)
    elseif c1 == '3'                                                           # dvest.f:73-82 UNIT 1 for PROD '01'
        v = cr_dve_vol(eq, d, h; unt = board ? 1 : 3, fclass = fclass)
        return NvelVol(v[1], v[2], v[4], v[7], v[10], 0f0)
    elseif c1 == '4'
        v1 = max(r4d2h_vol1(eq, d, h; mstem = fclass == 1 ? 1 : 0), 0f0)
        return NvelVol(v1, 0f0, v1, 0f0, 0f0, 0f0)
    elseif c1 == '5'
        intl = Ref(0f0)
        v1, v4, v2 = nc_r5harv_vol(eq, d, h, mtopp; intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], 0f0)
    elseif c1 == '6'
        return nvel_r6vol2(eq, d, h, board)
    elseif c1 == 'A'
        return nvel_r10d2h(eq, d, h, mtopp, board)
    end
    error("no NVEL direct volume estimator has the number $eq (VOLEQNUM accepts none: nvel_voleq_valid.jl)")
end

# dvest.f:142 `VOL(2) = ANINT(VOL(2))` — half away from zero.
@inline _dvest_anint(x::Float32)::Float32 = round(x, RoundNearestTiesAway)

# ---- R1KEMP ----------------------------------------------------------------------------------------------------------
# VOLEQ(8:10) → ISPEC (r1kemp.f:178-245) for the table VOLEQ(2:3) selects; 0 = ERRFLAG 1.
function _r1kemp_ispec(tab::AbstractString, spc::AbstractString)::Int
    (tab == "05" || tab == "06") && return 10
    i = spc == "746" ? 1 : spc == "740" ? 2 : spc == "017" ? 3 : spc == "019" ? 4 :
        (spc == "070" || spc == "073") ? 5 : (spc == "090" || spc == "093") ? 6 :
        spc == "101" ? 7 : spc == "108" ? 8 : spc == "119" ? 9 : spc == "122" ? 10 :
        spc == "202" ? 11 : (spc == "240" || spc == "242") ? 12 :
        (spc == "260" || spc == "263") ? 13 : spc == "060" ? 14 : spc == "106" ? 15 : 0
    tab == "03" && !(i in (7, 8, 10, 11)) && return 0
    tab == "04" && !(i in (8, 10)) && return 0
    return i
end

# CBVOLE(ISPEC,1:11), r1kemp.f:80-124 (aspen and cottonwood leave 9:11 unset ⇒ 0)
const _R1KEMP_CB = (
    (0.3482f0,-0.0384f0,0.001427f0,-0.842503f0,0.224f0,-0.343f0,0.217f0,1.071f0,0f0,0f0,0f0),
    (0.1064f0,-0.00778f0,0.000176f0,-0.265342f0,0.204f0,-0.749f0,0.194f0,4.285f0,0f0,0f0,0f0),
    (0.3386f0,-0.03359f0,0.001109f0,-0.918645f0,0.219f0,-0.563f0,0.197f0,9.969f0,0.2153f0,-0.00167f0,0.50f0),
    (0.4529f0,-0.052f0,0.002003f0,-1.113416f0,0.183f0,1.449f0,0.117f0,26.222f0,0.2153f0,0.00167f0,0.67f0),
    (0.4172f0,-0.04693f0,0.001782f0,-1.086592f0,0.17f0,-0.056f0,0.132f0,19.409f0,0.1922f0,0.09023f0,0.35f0),
    (0.2619f0,-0.02345f0,0.000671f0,-0.716502f0,0.214f0,0.48f0,0.174f0,19.041f0,0.2306f0,0.14528f0,0.35f0),
    (0.6808f0,-0.07974f0,0.003113f0,-1.692512f0,0.221f0,1.052f0,0.197f0,5.369f0,0.2306f0,0.14528f0,0.35f0),
    (0.6808f0,-0.07974f0,0.003113f0,-1.692512f0,0.221f0,1.052f0,0.197f0,5.369f0,0.2306f0,0.14528f0,0.35f0),
    (0.4544f0,-0.05119f0,0.001945f0,-1.14765f0,0.206f0,0.166f0,0.194f0,4.508f0,0.2306f0,0.14528f0,0.35f0),
    (0.4041f0,-0.04535f0,0.001726f0,-1.054732f0,0.203f0,-1.656f0,0.218f0,-9.637f0,0.2306f0,0.14528f0,0.25f0),
    (0.5125f0,-0.05817f0,0.002208f0,-1.320519f0,0.178f0,0.437f0,0.165f0,7.702f0,0.1795f0,0.16949f0,0.47f0),
    (0.3349f0,-0.03565f0,0.001273f0,-0.851441f0,0.174f0,1.141f0,0.146f0,8.931f0,0.1922f0,0.09023f0,0.67f0),
    (0.2213f0,-0.01913f0,0.000533f0,-0.635045f0,0.209f0,-0.991f0,0.210f0,2.544f0,0.2153f0,-0.00167f0,0.43f0),
    (0f0,0f0,0f0,0f0,0.211f0,-0.597f0,0.211f0,-0.597f0,0f0,0f0,0f0),
    (0f0,0f0,0f0,0f0,0.211f0,-0.597f0,0.211f0,-0.597f0,0f0,0f0,0f0))

# BFVOL(ISPEC,1,1:4), r1kemp.f:36-51
const _R1KEMP_BF1 = (
    (1.197f0,-18.544f0,1.216f0,-21.309f0),(1.046f0,-15.966f0,1.140f0,-46.735f0),
    (1.293f0,-34.127f0,1.218f0,10.603f0),(1.011f0,-11.403f0,0.694f0,124.425f0),
    (0.997f0,-29.790f0,0.841f0,85.150f0),(1.149f0,-11.851f0,1.158f0,1.620f0),
    (1.208f0,-8.085f0,1.103f0,14.111f0),(1.208f0,-8.085f0,1.103f0,14.111f0),
    (1.189f0,-26.729f0,1.181f0,-32.516f0),(1.201f0,-50.340f0,1.595f0,-298.784f0),
    (1.003f0,-25.332f0,1.011f0,-9.522f0),(0.878f0,-10.742f0,0.799f0,-4.064f0),
    (1.203f0,-37.314f0,1.306f0,-50.680f0),(1.208f0,-8.085f0,1.103f0,14.111f0),
    (0f0,0f0,0f0,0f0))

"""
    nvel_r1kemp(eq, d, h, live, board) -> NvelVol

R1KEMP (r1kemp.f): Kemp's Region-1 D²H cubic, VOL(1) = VOL(4), and Scribner VOL(2); no International. KLASS (:252-262) sets
the cubic minimum and the dead-lodgepole deductions: dead lodgepole 2, other dead 1, live '02' 3, live '01' 4.
"""
function nvel_r1kemp(eq::AbstractString, d::Float32, h::Float32, live::Bool, board::Bool)::NvelVol
    tab = SubString(eq, 2, 3)
    k = _r1kemp_ispec(tab, SubString(eq, 8, 10))
    k == 0 && return _NVEL_ZERO
    d2h100 = d * d * h / 100f0
    b = _R1KEMP_BF1[k]
    bf = if tab == "03" && (k == 7 || k == 8)                                  # BFVOL(·,2,·)
        d * d * h * 0.0135436f0 + -33.632f0
    elseif tab == "03" && k == 10
        fpow(10f0, 1.6399f0 * _r5_log10(d * d * h) + -1.01249f0 * _r5_log10(d) + -4.60157f0) * 10f0
    elseif tab == "03"
        0.848633f0 * d2h100 + 0.000102364f0 * (d2h100 * d2h100) + -9.84419f0
    elseif tab == "04" && k == 10                                              # BFVOL(·,3,·)
        fpow(10f0, 1.8422f0 * _r5_log10(d) + 1.11986f0 * _r5_log10(h) + -2.78156f0) * 10f0
    elseif tab == "04"
        1.1656f0 * d2h100 + -13.5219f0
    elseif tab == "05"                                                         # BFVOL(·,4,·)
        (d * d * 0.17148f0 + d * -1.97703f0 + 7.034f0) * 10f0
    elseif tab == "06"                                                         # BFVOL(·,5,·)
        (d * d * 0.13412f0 + d * -1.65764f0 + 7.4384f0) * 10f0
    elseif d < 21f0
        b[1] * d2h100 + b[2]
    else
        b[3] * d2h100 + b[4]
    end
    klass = live ? (board ? 4 : 3) : (k == 8 ? 2 : 1)
    deadlp = klass == 2
    deadlp && (bf -= 20f0)
    bf < 10f0 && (bf = 10f0)
    deadlp && bf < 30f0 && (bf = 30f0)
    c = _R1KEMP_CB[k]
    cb = if k >= 14
        d < 5f0 ? 0f0 : d <= 20.5f0 ? c[5] * d2h100 + c[6] : c[7] * d2h100 + c[8]
    elseif d < 5f0
        (c[9] * d2h100 + c[10]) * c[11]
    elseif d <= 9.5f0
        d2h100 * (c[1] * d + c[2] * (d * d) + c[3] * fpowi(d, 3) + c[4])        # DBHOB**3 = __powisf2 (x·x)·x order
    elseif d <= 20.5f0
        c[5] * d2h100 + c[6]
    else
        c[7] * d2h100 + c[8]
    end
    deadlp && (cb -= 3.8f0)
    cb = max(cb, klass == 2 ? 4.3f0 : klass == 1 ? 1.6f0 : klass == 3 ? 2.4f0 : 0.1f0)
    return NvelVol(cb, _dvest_anint(bf), cb, 0f0, 0f0, 0f0)
end

# ---- R1ALLEN ---------------------------------------------------------------------------------------------------------
function _r1allen_isp(spc::AbstractString)::Int
    return spc == "119" ? 1 : spc == "073" ? 2 : spc == "202" ? 3 : spc == "017" ? 4 :
           (spc == "263" || spc == "260") ? 5 : (spc == "242" || spc == "240") ? 6 : spc == "108" ? 7 :
           (spc == "093" || spc == "090") ? 8 : spc == "019" ? 9 : spc == "122" ? 10 : spc == "999" ? 11 :
           spc == "375" ? 12 : spc == "740" ? 13 : 0
end
const _R1AL_COFBVS = (0.01031f0, 0.008423f0, 0.008423f0, 0.009523f0, 0.009523f0, 0.008421f0, 0.01031f0, 0.009523f0,
                      0.009523f0, 0.008423f0, 0.009523f0)
const _R1AL_D2HBRK = (16917.1f0, 19231.8f0, 15763.5f0, 10016.7f0, 14883.9f0, 29922.0f0, 4567.8f0, 6024.9f0, 19425.9f0,
                      14034.0f0, 14883.9f0)
const _R1AL_HDRATM = Float32[10.0, 10.0, 9.0, 8.0, 7.8, 7.65, 7.5, 7.25, 7.0, 6.75, 6.5, 6.25, fill(6.0, 18)...,
    fill(5.5, 10)..., fill(5.0, 10)..., fill(4.5, 10)..., fill(4.0, 10)..., fill(3.5, 10)..., fill(3.0, 10)..., fill(2.5, 10)...]
# BFVEQS / BFVEQL (r1allen.f:236-276): only the constant and the D²H coefficient are non-zero
const _R1AL_BFS = ((-26.729f0,0.01189f0),(-29.790f0,0.00997f0),(-25.332f0,0.01003f0),(-34.127f0,0.01293f0),(-37.314f0,0.01203f0),
    (-10.742f0,0.00878f0),(-8.085f0,0.01208f0),(-11.851f0,0.01149f0),(-11.403f0,0.01011f0),(-50.340f0,0.01201f0),(-37.314f0,0.01203f0))
const _R1AL_BFL = ((-32.516f0,0.01181f0),(85.150f0,0.00841f0),(-9.522f0,0.01011f0),(10.603f0,0.01218f0),(-50.680f0,0.01306f0),
    (-4.064f0,0.00799f0),(14.111f0,0.01103f0),(1.620f0,0.01158f0),(124.425f0,0.00694f0),(-298.784f0,0.01595f0),(-50.680f0,0.01306f0))
# TOTVOL (r1allen.f:463-540): constant, D·H, D²H, and lodgepole's 0.002782·D**1.9041·H**1.0488; ponderosa switches at D²H 6000
function _r1allen_totvol(i::Int, d::Float32, h::Float32, d2h::Float32)::Float32
    i == 7 && return 0.002782f0 * fpow(d, 1.9041f0) * fpow(h, 1.0488f0)
    (i == 3 || i == 8 || i == 9) && return 0.003865f0 * d * h + 0.001714f0 * d2h
    i == 10 && return d2h < 6000f0 ? 0.030288f0 + 0.002213f0 * d2h : -1.557103f0 + 0.002474f0 * d2h
    return (i == 1 ? 0.00233f0 : i == 2 ? 0.00184f0 : i == 4 ? 0.00234f0 : i == 6 ? 0.00205f0 : 0.00219f0) * d2h
end

"""
    nvel_r1allen(eq, d, h, bark, mtopp, board) -> NvelVol

R1ALLENC (cubic) and, on the board call at D ≥ 7 (lodgepole 6), R1ALLENB (Allen-Adams-Prausa/Kemp Scribner; none for birch and
cottonwood). DVEST passes R1ALLENC the BTR that NATCRS built as BARK*100 (fvsvol.f:313), and R1ALLENC squares it as a ratio
(r1allen.f:110-113): the form factor is 1e-4 of its intended size, so the Behre merchantable share is that of a needle-shaped
stem. Reproduced as is; the default 101DVEW species (birch 375, cottonwood 740) do not read it.
"""
function nvel_r1allen(eq::AbstractString, d::Float32, h::Float32, bark::Float32, mtopp::Float32, board::Bool)::NvelVol
    i = _r1allen_isp(SubString(eq, 8, 10))
    i == 0 && return _NVEL_ZERO
    d2h = d * d * h
    if i == 12                                                                 # paper birch (North Central eq.)
        v = d < 5f0 ? 0f0 : d < 11f0 ? 0.988264f0 + 0.002732f0 * d2h : 2.512836f0 + 0.002446f0 * d2h
        return NvelVol(v, 0f0, v, 0f0, 0f0, 0f0)
    elseif i == 13                                                             # cottonwood (RM-351)
        v = 0.00142526f0 * fpow(d2h, 1.0636f0)
        return NvelVol(v, 0f0, v, 0f0, 0f0, 0f0)
    end
    bf = 0f0
    if board && d >= (i == 7 ? 6f0 : 7f0)
        bf = _r1allen_board(i, d, h, d2h, mtopp)
        mtopp < 1f0 && (mtopp = 6f0)                                           # R1ALLENB's default goes back to DVEST, for R1ALLENC
    end
    vmax = _r1allen_totvol(i, d, h, d2h)
    vmax < 0f0 && return NvelVol(0f0, _dvest_anint(bf), 0f0, 0f0, 0f0, 0f0)
    btr = bark * 100f0
    ahat, bhat, lcone = _behprm(vmax, d, h, btr)
    (d < 6f0 || d < mtopp) && return NvelVol(vmax, _dvest_anint(bf), 0f0, 0f0, 0f0, 0f0)
    stump = 1f0 - 1f0 / h                                                      # DVEST: STUMP = 1.0
    dmrch = mtopp / d
    htmrch = (bhat * dmrch) / (1f0 - ahat * dmrch)
    v4 = if lcone
        vmax * (fpowi(stump, 3) - fpowi(htmrch, 3))
    else
        vmax * _behre(htmrch, stump, ahat, bhat) / _behre(0f0, 1f0, ahat, bhat)
    end
    return NvelVol(vmax, _dvest_anint(bf), v4, 0f0, 0f0, 0f0)
end

function _r1allen_board(i::Int, d::Float32, h::Float32, d2h::Float32, topd::Float32)::Float32
    vt = 0f0
    if topd != 8f0
        hdrata = h / d
        id = min(trunc(Int, d - 0.5f0), 100)
        topd < 1f0 && (topd = 6f0)
        itd = min(trunc(Int, topd - 0.5f0), 100)
        itd < 1 && (itd = 1)                                                   # (TOPD < 1.5 reads HDRATM(0) in Fortran)
        cof = _R1AL_COFBVS[i]
        if !(d2h > _R1AL_D2HBRK[i])
            vt = -cof * (fpowi(topd, 3) * _R1AL_HDRATM[itd] - 80f0) * sqrt(hdrata / _R1AL_HDRATM[id]) -
                 (topd * topd - 4f0) * 0.12153f0
            return max(cof * d2h + vt, 10f0)
        end
        dtopk = clamp(0.4f0 * d, 4f0, 8f0)
        ivtd = trunc(Int, dtopk - 0.5f0)
        vt = cof * sqrt(hdrata / _R1AL_HDRATM[id]) * (fpowi(dtopk, 3) * _R1AL_HDRATM[ivtd] - fpowi(topd, 3) * _R1AL_HDRATM[itd]) -
             (dtopk * dtopk - topd * topd) * 0.12153f0
    end
    c = d >= 20.5f0 ? _R1AL_BFL[i] : _R1AL_BFS[i]
    return max(vt + c[1] + c[2] * d2h, 10f0)
end

# ---- R2OLDV ----------------------------------------------------------------------------------------------------------
"""
    nvel_r2oldv(eq, d, h, mtopp; fclass, drc) -> NvelVol

R2OLDV (r2oldv.f): the Region-2 D²H equations. '200'/'203'/'212' give total (VOL(1)), 4"-top (VOL(4)) and board (D > 7)
volumes; the '210'/'213' "total" forms fill VOL(4) only, so NATCRS's total cubic is 0 for them. VOL(10) is not floored here.
"""
function nvel_r2oldv(eq::AbstractString, d::Float32, h::Float32, mtopp::Float32; fclass::Int = 0, drc::Float32 = 0f0,
                     prod01::Bool = false)::NvelVol
    h <= 0f0 && return _NVEL_ZERO
    spc = SubString(eq, 8, 10); g = SubString(eq, 1, 3)
    d2h = (d * d) * h
    tc = 0f0; gc = 0f0; bf = 0f0; bi = 0f0; saw = d > 7f0
    split = (0f0, 0f0, 0f0, 0f0)                                               # the '01' sawlog share: >42", a, b, exponent
    if spc == "746" && g == "200"                                              # aspen RM-232
        tc = d2h <= 12470f0 ? 0.002219f0 * d2h : 0.001896f0 * d2h + 4.0267f0
        if saw
            bf = d2h <= 2500f0 ? 8f0 : d2h <= 8850f0 ? 0.011389f0 * d2h - 20.5112f0 : 0.010344f0 * d2h - 11.2615f0
            bi = d2h <= 11460f0 ? 0.013472f0 * d2h - 25.5968f0 : 0.011989f0 * d2h - 8.6015f0
        end
        gc = d2h <= 11800f0 ? 0.002195f0 * d2h - 0.9076f0 : 0.001837f0 * d2h + 3.3075f0
        split = (0.96f0, 0.92f0, 0.22f0, 1.4f0)
    elseif spc == "746" && g == "201"                                          # aspen, Peterson 1961: 4" top cubic only
        # A stem under 4" inside bark has no merch volume; r2oldv.f:111 takes the LOG10 of a negative number and stops
        # (docs/patches/livecrash_nvel_r2oldv_aspen_top.patch).
        x1 = (0.8954f0 * d) + 0.3168f0 - 4f0; x2 = h - 4.5f0
        if x1 > 0f0 && x2 > 0f0
            x1 = _r5_log10(x1); x2 = _r5_log10(x2)
            gc = fpow(10f0, (0.0827f0 * x1) + (0.4045f0 * x2) + (0.6593f0 * (x1 * x2)) - 0.4721f0) + 0.3f0
        end
    elseif spc == "746" && g == "210"
        gc = d2h <= 12470f0 ? 0.002219f0 * d2h : 0.001896f0 * d2h + 4.0267f0
    elseif spc == "108" && g == "200"                                          # lodgepole RM-6 / RM-157
        tc = d2h <= 7000f0 ? 0.002777f0 * d2h + 0.027967f0 : 0.002332f0 * d2h + 3.446454f0
        if saw
            bf = d2h <= 22800f0 ? 0.01202f0 * d2h - 6.00933f0 : 0.01263f0 * d2h - 19.76641f0
            if mtopp >= 8f0
                bf = d2h <= 15000f0 ? 0.012535f0 * d2h - 20.19057f0 : 0.012893f0 * d2h - 29.24566f0
                bi = d2h <= 15000f0 ? 0.015097f0 * d2h - 26.28782f0 : 0.013766f0 * d2h - 6.30999f0
            end
        end
        gc = d2h <= 7000f0 ? 0.002798f0 * d2h - 1.04578f0 : 0.002256f0 * d2h + 2.836222f0
        split = (0.95f0, 0.98f0, 0.10f0, 4f0)
    elseif spc == "108" && g == "210"
        gc = d2h <= 7000f0 ? 0.002777f0 * d2h + 0.027967f0 : 0.002332f0 * d2h + 3.446454f0
    elseif spc == "122" && g == "203"                                          # Black Hills ponderosa, Prosser
        tc = d2h < 6000f0 ? 0.0024506f0 * d2h + 0.3470564f0 : 0.0022325f0 * d2h + 3.2829984f0
        saw && (bf = d2h < 16000f0 ? 0.0132429f0 * d2h - 26.0553842f0 : 0.0127305f0 * d2h - 15.5653183f0)
        gc = d2h <= 6700f0 ? 0.002297f0 * d2h - 1.032297f0 : 0.002407f0 * d2h - 2.257724f0
    elseif spc == "122" && g == "213"
        gc = d2h <= 6000f0 ? 0.002213f0 * d2h + 0.030288f0 : 0.002474f0 * d2h - 1.557103f0
    elseif spc == "122" && g == "200"                                          # Front Range ponderosa RM-218
        tc = 0.00226f0 * d2h
        if saw
            bf = d2h <= 2830f0 ? 8f0 : 0.01149f0 * d2h - 24.5404f0
            bi = d2h <= 2535f0 ? 9f0 : 0.01286f0 * d2h - 23.5932f0
        end
        gc = 0.00216f0 * d2h - 0.44670f0
        split = (0.93f0, 0.95f0, 0.26f0, 7f0)
    elseif spc == "122" && g == "210"
        gc = 0.00226f0 * d2h
    elseif spc == "093" && g == "200"                                          # Engelmann spruce RM-95
        tc = d2h <= 22500f0 ? 0.00239f0 * d2h + 0.06439f0 : 0.00193f0 * d2h + 10.41663f0
        if saw
            bf = d2h <= 12200f0 ? 0.01097f0 * d2h - 15.14466f0 : 0.01202f0 * d2h - 27.91343f0
            bi = d2h <= 27300f0 ? 0.01391f0 * d2h - 25.61022f0 : 0.01235f0 * d2h + 17.02079f0
        end
        gc = d2h <= 27900f0 ? 0.00232f0 * d2h - 0.83010f0 : 0.00182f0 * d2h + 13.11320f0
        split = (0.98f0, 0.96f0, 0.15f0, 3f0)
    elseif spc == "093" && g == "210"
        gc = d2h <= 22500f0 ? 0.00239f0 * d2h + 0.06439f0 : 0.00193f0 * d2h + 10.41663f0
    elseif spc == "122" && g == "212"                                          # Black Hills ponderosa, Myers RM-8
        tc = d2h <= 6000f0 ? 0.002213f0 * d2h + 0.030288f0 : 0.002474f0 * d2h - 1.557103f0
        if saw
            bf = d2h <= 16000f0 ? 0.012331f0 * d2h - 34.167170f0 : 0.016318f0 * d2h - 99.212720f0
            bi = d2h <= 13000f0 ? 0.015011f0 * d2h - 44.36046f0 : 0.016991f0 * d2h - 68.7502f0
        end
        gc = d2h <= 6700f0 ? 0.002297f0 * d2h - 1.032297f0 : 0.002407f0 * d2h - 2.257724f0
        split = (0.93f0, 0.95f0, 0.26f0, 7f0)
    else
        # Chojnacky INT-339 woodland cubes (a+b·(D²H)^⅓+c·MSTEM)**3. on DRC if present; MSTEM = 1 for FCLASS 1. The `**3.` is
        # a REAL exponent ⇒ powf, not X·X·X (MEASURED FVScr_up forest 207 PI D 7.0 H 14: TCuFt 1.4141792 = powf).
        drc > 0f0 && (d2h = drc * drc * h)
        c = fpow(d2h, 1f0 / 3f0); ms = fclass == 1 ? 1f0 : 0f0
        b = spc == "065" ? -0.08728f0 + 0.135420f0 * c - 0.019587f0 * ms :
            spc == "066" ? 0.02434f0 + 0.119106f0 * c :
            spc == "069" ? -0.19321f0 + 0.136101f0 * c + 0.038187f0 * ms :
            spc == "106" ? -0.20296f0 + 0.150283f0 * c + 0.054178f0 * ms :
            spc == "475" ? -0.13363f0 + 0.128222f0 * c + 0.080208f0 * ms :
            spc == "814" ? -0.13600f0 + 0.145743f0 * c :
            spc == "823" ? 0.12853f0 + 0.105885f0 * c :
            spc == "998" ? -0.13822f0 + 0.121850f0 * c : return _NVEL_ZERO
        tc = fpow(b, 3f0)
        spc == "475" && drc < 3f0 && d < 3f0 && (tc = 0.1f0)                   # FIA <3" floor (r2oldv.f:447)
        gc = tc
    end
    v7 = 0f0
    if prod01 && mtopp >= 6f0 && split[1] > 0f0                                # r2oldv.f:89-103 (and :162, :252, :310, :369)
        spf = d < 11f0 ? 0f0 : d > 42f0 ? split[1] : split[2] - (split[3] * fpow((42f0 - d) / 33f0, split[4]))
        cv6 = spf * gc
        cv6 > 0f0 && (v7 = gc - cv6; gc = cv6)
    end
    return NvelVol(max(tc, 0f0), _dvest_anint(max(bf, 0f0)), max(gc, 0f0), v7, _dvest_anint(bi), 0f0)
end

# ---- R6VOL2 ----------------------------------------------------------------------------------------------------------
# r6vol2.f, reached only with BFPFLG = 1 (volinit.f:360): Scribner alone; the cubic call of a 60xDVEW number is ERRFLAG 1.
function nvel_r6vol2(eq::AbstractString, d::Float32, h::Float32, board::Bool)::NvelVol
    board || return _NVEL_ZERO
    spc = SubString(eq, 8, 10); g = SubString(eq, 1, 3)
    if spc == "122"
        v = -2.9815f0 + (-0.2013f0 * d * d) + (0.000141f0 * fpowi(d, 3) * h) + (0.0084f0 * d * d * h)
        return NvelVol(0f0, v, 0f0, 0f0, 0f0, 0f0)
    end
    c = g == "601" && spc == "205" ? (0f0, 1.9510920f0, -0.1313649f0, -0.3926337f0, 0.0115273f0) :
        g == "601" && spc == "263" ? (-38.6517248f0, 14.7619230f0, -0.2773275f0, -1.3283856f0, 0.0142368f0) :
        g == "601" && spc == "015" ? (-50.9378600f0, 21.4280400f0, -0.4476645f0, -2.1493860f0, 0.0203710f0) :
        g == "602" && spc == "204" ? (0f0, 3.9434930f0, -0.3229676f0, -0.5601420f0, 0.0144415f0) :
        g == "602" && spc == "015" ? (-50.9602199f0, 21.9511399f0, -0.5506570f0, -2.3294660f0, 0.0247944f0) :
        g == "602" && spc == "108" ? (8.7f0, 0f0, 0f0, -0.76f0, 0.02f0) : return _NVEL_ZERO
    return NvelVol(0f0, c[1] + c[2] * d + c[3] * h + c[4] * d * d + c[5] * d * d * h, 0f0, 0f0, 0f0, 0f0)
end

# ---- R10D2H ----------------------------------------------------------------------------------------------------------
"""
    nvel_r10d2h(eq, d, h, mtopp, board) -> NvelVol

R10D2H (r10d2h.f), Alaska: '…00…' coastal (Larson & Winterberger), '…01…' interior (NOR-5/6), 'A02DVEW094' statewide spruce
(Malone), and Brackett's tarif form for lodgepole, birch 310, red alder and 660. DBHOB is outside bark. The caller applies
DBHMIN/BFMIND.
"""
function nvel_r10d2h(eq::AbstractString, d::Float32, h::Float32, mtopp::Float32, board::Bool)::NvelVol
    (d <= 1f0 || h <= 0f0) && return _NVEL_ZERO                               # ERRFLAG 3 / 4
    c3 = eq[3]; coastal = c3 == '0' || c3 == 'O' || c3 == 'o'
    interior = c3 == '1' || c3 == 'l' || c3 == 'I' || c3 == 'L' || c3 == 'i'
    (coastal || interior || SubString(eq, 2, 3) == "02") || return _NVEL_ZERO
    spc = SubString(eq, 8, 10); d2h = d * d * h
    v1 = 0f0; v2 = 0f0; v4 = 0f0; v7 = 0f0; v10 = 0f0
    small(a) = d < 6f0 ? a * (1f0 - fpowi(d / 6f0, 3)) : 0f0
    if spc == "094" || spc == "095"
        if coastal
            v1 = 0.65559f0 + 0.00191f0 * d2h
            d < 6f0 && (v1 -= small(0.65559f0))
            d > 4f0 && (v4 = -0.21849f0 + 0.00189f0 * d2h)
            d > 6f0 && (v2 = 0.000136f0 * fpow(d2h, 1.40338f0); v10 = 0.00078f0 * fpow(d2h, 1.26485f0))
        elseif interior
            v1 = -1.1843f0 + 0.205f0 * d + 0.01639f0 * h + 0.00187f0 * d2h
            d > 4f0 && (v4 = -2.0555f0 + (0.2982f0 * d) + (0.00181f0 * d2h))
            if d > 6f0
                v2 = 98.7701f0 + (0.02022f0 * d2h) - 0.77651f0 * (d * d) - 1.63023f0 * h
                v10 = -67.1116f0 + (0.013663011f0 * d2h) + (3344.33f0 / (d * d))
            end
        else
            v1 = fexp(-6.1352f0 + 1.8517f0 * flog(d) + 1.069f0 * flog(h))
            v4 = mtopp < 3f0 ? -0.987f0 + 0.948f0 * v1 + 0.0825f0 * d + 0.0138f0 * h :
                 mtopp < 5f0 ? -1.96f0 + 0.941f0 * v1 + 0.144f0 * d + 0.0116f0 * h :
                               -5.14f0 + 0.92f0 * v1 + 0.386f0 * d - 0.00095f0 * h
            v4 > v1 && (v4 = v1)
        end
    elseif spc == "375" || spc == "746" || spc == "920"
        if coastal
            v1 = 0.64456f0 + 0.00206f0 * d2h
            d < 6f0 && (v1 -= small(0.64456f0))
            d > 4f0 && (v4 = -0.7126f0 + 0.00211f0 * d2h)
            d > 6f0 && (v2 = 0.000081f0 * fpow(d2h, 1.48459f0); v10 = 0.00043f0 * fpow(d2h, 1.34294f0))
        else
            v1 = -0.01408f0 * (d * d) + 0.00815f0 * h + 0.00227f0 * d2h
            d > 4f0 && (v4 = -1.02411f0 + (0.0022034075f0 * d2h))
            d > 6f0 && (v2 = -27.163f0 + (0.00995f0 * d2h); v10 = -29.8848f0 + (0.011913048f0 * d2h))
        end
    elseif spc == "747"
        if coastal
            v1 = 0.9864f0 + 0.00181f0 * d2h
            d < 6f0 && (v1 -= small(0.9864f0))
            d > 4f0 && (v4 = -1.39764f0 + 0.00188f0 * d2h)
            d > 6f0 && (v2 = -28.0674f0 + 0.00937f0 * d2h; v10 = -17.4877f0 + (0.01119f0 * d2h))
        else
            v1 = 0.00806f0 * h + 0.00175f0 * d2h
            d > 4f0 && (v4 = -0.8722f0 + (0.001811522f0 * d2h))
            d > 6f0 && (v2 = -46.7415f0 + (0.00956f0 * d2h); v10 = -49.1199f0 + (0.010941441f0 * d2h))
        end
    elseif spc == "108" || spc == "310" || spc == "351" || spc == "660"
        a, b, c = spc == "108" ? (-2.615591f0, 1.847504f0, 1.085772f0) : spc == "351" ? (-2.672775f0, 1.920617f0, 1.074024f0) :
                                 (-2.770324f0, 1.885813f0, 1.119043f0)
        hw = spc != "108"
        ba = 0.005454154f0 * (d * d)
        v1 = fpow(10f0, a) * fpow(d, b) * fpow(h, c)
        cv4 = 0f0; cv6 = 0f0; cv8 = 0f0; sv6 = 0f0; iv6 = 0f0; sv8 = 0f0; iv8 = 0f0
        if d > 4f0
            tats = 0.912733f0 / ((1.033f0 * (1f0 + 1.382937f0 * fexp(-4.015292f0 * (d / 10f0)))) * (ba + 0.087266f0) - 0.174533f0)
            tarif = v1 * tats
            cv4 = tarif * ((ba - 0.087266f0) / 0.912733f0)
            if d > 6f0
                cv6 = cv4 * (0.993f0 - 0.993f0 * fpow(0.62f0, d - 6f0))
                if d >= (hw ? 11f0 : 9f0)
                    b4 = tarif / 0.912733f0
                    lb = _r5_log10(b4)
                    sv6 = cv6 * fpow(10f0, 0.174439f0 + 0.117594f0 * _r5_log10(d) * lb - 8.210585f0 / (d * d) +
                                           0.236693f0 * lb - 0.00001345f0 * (b4 * b4) - 0.00001937f0 * (d * d))
                    iv6 = cv6 * (-2.904154f0 + 3.466328f0 * _r5_log10(d * tarif) - 0.02765985f0 * d -
                                 0.00008205f0 * (tarif * tarif) + 11.29598f0 / (d * d))
                    cv8 = cv4 * (0.983f0 - 0.983f0 * fpow(0.65f0, d - 8.6f0))
                    sv8 = sv6 * (0.99f0 - 0.58f0 * fpow(0.484f0, d - 9.5f0))
                    iv8 = iv6 * (0.99f0 - 0.55f0 * fpow(0.485f0, d - 9.5f0))
                end
            end
        end
        v4 = hw ? cv8 : cv6; v2 = hw ? sv8 : sv6; v10 = hw ? iv8 : iv6
        v7 = cv4 - v4
    end
    board || (v2 = 0f0; v10 = 0f0)
    return NvelVol(max(v1, 0f0), _dvest_anint(max(v2, 0f0)), max(v4, 0f0), max(v7, 0f0), _dvest_anint(max(v10, 0f0)), 0f0)
end
