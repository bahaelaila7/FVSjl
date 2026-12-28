# =============================================================================
# nvel_tarif.jl — PNWTARIF (volume/NVEL/pnwtarif.f): the FIA PNW tarif volume equations, VOLEQ(4:6) = 'TRF'.
#
#   616/632TRFW<fia>  Region-6 species: CVTS from the FIA equation, TARIF from CVTS (GET_TARIF_FROM_CVTS), CV4 and CVT from it;
#                     a species without an equation is ERRFLAG 1, every volume 0.
#   516/532TRFW<fia>  Region-5 softwoods: CV4 from a cubic form factor, TARIF / CVT from CV4; 060 (juniper) is R5HARV.
#
# GET_MERCH_VOL then splits CV4 at a 6" or 8" top (VOL(4)/VOL(7)) and sets Scribner VOL(2) and International VOL(10) for DBH >= 9 and
# MTOPP >= 6 only: below that top every board volume is 0. VOLEQ(2:3) = 32 scales the 16-ft Scribner to 32-ft logs. Nothing is
# rounded, no HT1PRD, no log arrays.
# =============================================================================

# BROWNE_CVTS (pnwtarif.f:338-342)
@inline _trf_browne(d::Float32, h::Float32, a::Float32, b::Float32, c::Float32)::Float32 = fpow(10f0, a) * fpow(d, b) * fpow(h, c)

# CVTS of a Region-6 equation; -1 = no equation (ERRFLAG 1). 351 (red alder) is not here: it starts from CVT.
function _trf_cvts6(spc::AbstractString, l32::Bool, d::Float32, h::Float32)::Float32
    ld = log10f(d); lh = log10f(h)
    if spc == "202"
        l32 && return fpow(10f0, -3.21809f0 + 0.04948f0 * ld * lh - 0.15664f0 * (ld * ld) + 2.02132f0 * ld + 1.63408f0 * lh -
                                 0.16185f0 * (lh * lh))
        return fexp(-6.110493f0 + 1.81306f0 * flog(d) + 1.083884f0 * flog(h))
    elseif spc == "122"
        return fexp(-8.521558f0 + 1.977243f0 * flog(d) - 0.105288f0 * (flog(h) * flog(h)) + 136.0489f0 / (h * h) + 1.99546f0 * flog(h))
    elseif spc == "263"
        return fpow(10f0, -2.72170f0 + 2.00857f0 * ld + 1.08620f0 * lh - 0.00568f0 * d)
    elseif spc == "242"
        return l32 ? _trf_browne(d, h, -2.379642f0, 1.682300f0, 1.039712f0) : _trf_browne(d, h, -2.464614f0, 1.701993f0, 1.067038f0)
    end
    spc == "019" && return _trf_browne(d, h, -2.502332f0, 1.864963f0, 1.004903f0)
    spc == "011" && return _trf_browne(d, h, -2.575642f0, 1.806775f0, 1.094665f0)
    spc == "094" && return _trf_browne(d, h, -2.539944f0, 1.841226f0, 1.034051f0)
    spc == "098" && return _trf_browne(d, h, -2.700574f0, 1.754171f0, 1.164531f0)
    spc == "108" && return _trf_browne(d, h, -2.615591f0, 1.847504f0, 1.085772f0)
    spc == "264" && return 0.001106485f0 * fpow(d, 1.8140497f0) * fpow(h, 1.2744923f0)
    spc == "073" && return _trf_browne(d, h, -2.624325f0, 1.847123f0, 1.044007f0)
    spc == "211" && return fexp(-6.2597f0 + 1.9967f0 * flog(d) + 0.9642f0 * flog(h))
    spc == "746" && return _trf_browne(d, h, -2.635360f0, 1.946034f0, 1.024793f0)
    spc == "747" && return _trf_browne(d, h, -2.945047f0, 1.803973f0, 1.238853f0)
    spc == "998" && return 0.0016144f0 * (d * d) * h
    return -1f0
end

# Red alder CVT (pnwtarif.f:125-141, FIA equation 25)
function _trf_alder_cvt(d::Float32, h::Float32)::Float32
    th = h < 18f0 ? 18f0 : h
    z = (th - 0.5f0 - d / 24f0) / (th - 4.5f0)
    z25 = fpow(z, 2.5f0); z4 = fpowi(z, 4); z33 = fpowi(z, 33); rt = fpow(th, 0.5f0)
    f = 0.3651f0 * z25 - 7.9032f0 * z25 * d / 1000f0 + 3.295f0 * z25 * th / 1000f0 - 1.9856f0 * z25 * th * d / 100000f0 -
        2.9668f0 * z25 * (th * th) / 1000000f0 + 1.5092f0 * z25 * rt / 1000f0 + 4.9395f0 * z4 * d / 1000f0 -
        2.05937f0 * z4 * th / 1000f0 + 1.5042f0 * z33 * th * d / 1000000f0 - 1.1433f0 * z33 * rt / 10000f0 +
        1.809f0 * fpowi(z, 41) * (th * th) / 10000000f0
    return 0.00545415f0 * (d * d) * (th - 4.5f0) * f
end

# The Region-5 cubic form factor CF4 at diameter `x` (pnwtarif.f:203-262); -1 = no equation.
function _trf_cf4(spc::AbstractString, x::Float32, h::Float32)::Float32
    spc == "081" && return max(0.225786f0 + 4.44236f0 * (1f0 / h), 0.27f0)
    cf = if spc == "202"
        0.248569f0 + 0.0253524f0 * (h / x) - 0.0000560175f0 * (h * h / x)
    elseif spc == "122" || spc == "116"
        0.402060f0 - 0.899914f0 * (1f0 / x)
    elseif spc == "108"
        0.422709f0 - 0.0000612236f0 * (h * h / x)
    elseif spc == "021" || spc == "020"
        0.231237f0 + 0.028176f0 * (h / x)
    elseif spc == "117" || spc == "119"
        0.358550f0 - 0.488134f0 * (1f0 / x)
    elseif spc == "015"
        0.299039f0 + 1.91272f0 * (1f0 / h) + 0.0000367217f0 * (h * h / x)
    else
        return -1f0
    end
    return min(max(cf, 0.3f0), 0.4f0)                              # CHECK_CF
end

# GET_MERCH_VOL (pnwtarif.f:270-318) → NvelVol
function _trf_merch(d::Float32, mtopp::Float32, l32::Bool, cv4::Float32, cvt::Float32, vol4::Float32, tarif::Float32)::NvelVol
    (d >= 9f0 && mtopp >= 6f0) || return NvelVol(cvt, 0f0, vol4, 0f0, 0f0, 0f0)
    rc6 = 0.993f0 - 0.993f0 * fpow(0.62f0, d - 6f0)
    cv6 = min(rc6 * cv4, cv4)
    t9 = tarif / 0.912733f0; lt = log10f(t9)
    sv = fpow(10f0, 0.174439f0 + 0.117594f0 * log10f(d) * lt - 8.210585f0 / (d * d) + 0.236693f0 * lt - 0.00001345f0 * (t9 * t9) -
                    0.00001937f0 * (d * d)) * cv6
    v2 = sv
    l32 && (v2 = (1.001491f0 - 6.924097f0 / tarif + 0.00001351f0 * (d * d)) * sv)
    xint = (-2.904154f0 + 3.466328f0 * log10f(d * tarif) - 0.02765985f0 * d - 0.00008205f0 * (tarif * tarif) + 11.29598f0 / (d * d)) * cv6
    mtopp >= 8f0 || return NvelVol(cvt, v2, cv6, max(cv4 - cv6, 0f0), xint, 0f0)
    cv8 = cv4 * (0.983f0 - 0.983f0 * fpow(0.65f0, d - 8.6f0))      # an 8" top takes the 16-ft Scribner whatever VOLEQ(2:3) is
    return NvelVol(cvt, (0.99f0 - 0.58f0 * fpow(0.484f0, d - 9.5f0)) * sv, cv8, max(cv4 - cv8, 0f0),
                   xint * (0.99f0 - 0.55f0 * fpow(0.485f0, d - 9.5f0)), 0f0)
end

"""
    nvel_tarif(eq, d, h, mtopp; rest) -> NvelVol

PNWTARIF for one tree (`eq` = 516/532/616/632TRFW<fia>). `rest`, for the DEBUG text, takes CVTS, CVT and the CV4 of the last lines, which
make the stump and tip volumes (pnwtarif.f:272-276).
"""
function nvel_tarif(eq::AbstractString, d::Float32, h::Float32, mtopp::Float32; rest = nothing)::NvelVol
    d < 1f0 && return _NVEL_ZERO
    spc = SubString(eq, 8, 10); l32 = SubString(eq, 2, 3) == "32"
    ba = d * d * 0.005454154f0
    if eq[1] == '6'
        if spc == "351"
            cvt = _trf_alder_cvt(d, h)
            # GET_TARIF_FROM_CVT
            tarif = cvt * 0.912733f0 / ((0.9679f0 - 0.1051f0 * fpow(0.5523f0, d - 1.5f0)) *
                    ((1.033f0 * (1f0 + 1.382937f0 * fexp(-4.015292f0 * d / 10f0))) * (0.005454154f0 * (d * d) + 0.087266f0) - 0.174533f0))
            tarif <= 0f0 && (tarif = 0.01f0)
            ba = 0.005454154f0 * d * d
            cvts = cvt / (0.9679f0 - 0.105f0 * fpow(0.5525f0, d - 1.5f0))
        else
            cvts = _trf_cvts6(spc, l32, d, h)
            cvts == -1f0 && return _NVEL_ZERO
            # GET_TARIF_FROM_CVTS
            tarif = (cvts * 0.912733f0) / ((1.033f0 * (1f0 + 1.382937f0 * fexp(-4.015292f0 * (d / 10f0)))) *
                    (0.005454f0 * (d * d) + 0.087266f0) - 0.174533f0)
            cvt = cvts * (0.9679f0 - 0.105f0 * fpow(0.5525f0, d - 1.5f0))
        end
        cv4 = tarif * (ba - 0.087266f0) / 0.912733f0
        rest === nothing || (rest .= (cvts, cvt, cv4))
        return _trf_merch(d, mtopp, l32, cv4, cvt, cv4, tarif)
    end
    if spc == "060"
        intl = Ref(0f0)
        v1, v4, v2 = nc_r5harv_vol(eq, d, h, mtopp; intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], 0f0)
    end
    td = d < 6f0 ? 6f0 : d
    bat = td * td * 0.005454154f0
    cf4 = _trf_cf4(spc, d, h)
    cf4 == -1f0 && return _NVEL_ZERO
    term = (1.033f0 * (1f0 + 1.382937f0 * fexp(-4.015292f0 * (d / 10f0)))) * (ba + 0.087266f0) - 0.174533f0
    cv4 = cf4 * ba * h
    if d >= 6f0
        tarif = (cv4 * 0.912733f0) / (ba - 0.087266f0)
        tarif <= 0f0 && (tarif = 0.01f0)
        cvt = tarif * (0.9679f0 - 0.1051f0 * fpow(0.5523f0, d - 1.5f0)) * term / 0.912733f0
        cvts = (cv4 * term) / (ba - 0.087266f0)
    else
        tt = (_trf_cf4(spc, td, h) * bat * h * 0.912733f0) / (bat - 0.087266f0)
        tt <= 0f0 && (tt = 0.01f0)
        tarif = 0.5f0 * ((td - d) * (td - d)) + (1f0 + 0.063f0 * ((td - d) * (td - d))) * tt
        tarif <= 0f0 && (tarif = 0.01f0)
        cvt = tarif * (0.9679f0 - 0.1051f0 * fpow(0.5523f0, d - 1.5f0)) * term
        cvts = tarif * term
    end
    rest === nothing || (rest .= (cvts, cvt, d < 5f0 ? 0f0 : cv4))
    return _trf_merch(d, mtopp, l32, d < 5f0 ? 0f0 : cv4, cvt, cv4, tarif)
end
