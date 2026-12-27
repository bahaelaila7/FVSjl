# FOFEM soil heating (fire/fofem/*.c, called by fire/vbase/fmsoilheat.f): the maximum soil temperature at 0-13 cm under a burning duff
# layer. REAL is C float there; every literal is a C double, so mixed expressions are evaluated in double and stored in single,
# as below. Only what FMSOILHEAT can reach is here:
#   * FMSOILHEAT passes at least 0.45 tons/acre of duff, and a zero duff depth is refused (_DuffChk), so SH_Mngr always takes the duff
#     simulation (SD_*); the zero-duff one (SE_*), the only reader of Burnup's fire times and intensities, never runs.
#   * Of Burnup (bur_brn.c) only BRN_CheckData's refusals and "did any fuel ignite" (Start) then matter. The parts l=0..k of a fuel k have
#     one diameter and shares xmat adding up to 1 (OverLaps), so k ignites as a whole and the sorting and overlaps drop out.
#   * The consumed loads (Herb, Shrub, crown) only enter the f_HSFCon range check.
_ff_f32(x::Float64) = Float32(x)
const _FF_LAYERS = 14                              # e_Layers = e_mplus1

struct FofemInput                                  # fofem_input(2:31) of FMSOILHEAT
    dw1::Float32; dw10::Float32; dw100::Float32
    snd::NTuple{4,Float32}; rot::NTuple{4,Float32} # 3-6, 6-9, 9-20, 20+ in
    duff::Float32; dufdep::Float32; lit::Float32; herb::Float32; shrub::Float32
    crofol::Float32; crobra::Float32; pccrobrn::Float32
    mdw10::Float32; mdw1k::Float32; mduff::Float32; msoil::Float32
    moistcond::Int                                 # 1 very dry, 2 dry, 3 moderate, 4 wet
    soiltype::Int                                  # 1 loamy-skeletal, 2 fine-silt, 3 fine, 4 coarse-silt, 5 coarse-loamy
    region::Int                                    # 1 interior west, 2 pacific west, 3 south-east, 4 north-east
    cover::Int                                     # 5 ponderosa, 7 red-jack pine, 8 balsam-spruce
end

_ff_tpa_to_kisq(x::Float32) = x / 4.46f0           # fof_util.c
_ff_kisq_to_tpa(x::Float32) = x * (1f0 / _ff_tpa_to_kisq(1f0))

"HSF_Check + BCM_Check + BRN_CheckData: the message FMSOILHEAT prints, or \"\"."
function _ff_check(p::FofemInput, hsfcon::Float32)::String
    for (x, nm) in ((p.herb, "Herb"), (p.shrub, "Shrub"), (p.crofol, "Crown Foliage"), (p.crobra, "Crown Branch"))
        0f0 <= x <= 999f0 || return @sprintf("_ChkLim() %s Fuel Load %6.2f is out limit (%d -> %d )", nm, x, 0, 999)
    end
    0f0 <= p.pccrobrn <= 100f0 || return @sprintf("Percent of Crown Foliage Burn %6.2f is out of limit 0 -> 100", p.pccrobrn)
    lo = _ff_f32(0.1 * 100); hi = _ff_f32(1.972 * 100)
    if !(p.duff == 0f0 && p.dufdep == 0f0)
        (p.duff < 0.446 || p.duff > 356.79) && return @sprintf("Duff Fuel Load %6.2f is out limits (%6.2f -> %6.2f)", p.duff, 0.446, 356.79) *
                                                      "\n Duff load can only be set to 0 when duff depth is also set to 0"
        (p.dufdep < 0.0 || p.dufdep > 999.0) && return @sprintf("Duff Depth %6.2f is out limits (%6.2f -> %6.2f)", p.dufdep, 0.0, 999.0)
    end
    (p.mduff < lo || p.mduff > hi) && return @sprintf("Duff Moisture  %6.2f is out limits (%6.2f -> %6.2f)", p.mduff, lo, hi)
    if !(p.duff == 0f0 && p.dufdep == 0f0)
        p.duff == 0f0 && return "Duff Load is 0, Set Duff Load & Depth to 0 or both to non-zero values"
        p.dufdep == 0f0 && return "Duff Depth is 0, Set Duff Load & Depth to 0 or both to non-zero values"
    end
    # fof_bcm.c BCM_Check
    l = _ff_f32(0.01 * 100 + 0.02 * 100); h = _ff_f32(3.0 * 100 - 0.02 * 100)
    (p.mdw10 < l || p.mdw10 > h) && return @sprintf("Down Woody 10 Hour Moisture %6.2f is out of limits. ( %6.2f -> %6.2f )", p.mdw10, l, h)
    l = _ff_f32(0.01 * 100); h = _ff_f32(3.0 * 100)
    (p.mdw1k < l || p.mdw1k > h) && return @sprintf("Down Woody 1000 Hour Moisture %6.2f is out of limits. ( %6.2f -> %6.2f )", p.mdw1k, l, h)
    (hsfcon < 0f0 || hsfcon > 999f0) &&
        return @sprintf("Invalid Combined Herb, Shrub, Crown and Branch Foliage  %6.2f \n ( Limit: %6.2f -> %6.2f tons per acre)", hsfcon, 0.0, 999.0)
    if p.duff != 0f0
        l = _ff_kisq_to_tpa(0.1f0); h = _ff_kisq_to_tpa(80f0)
        (p.duff < l || p.duff > h) &&
            return @sprintf("_ChkDuff() - Duff Fuel Load %6.2f is out limit. (%6.2f -> %6.2f tons per acre)", p.duff, l, h)
    end
    for (x, nm) in ((p.lit, "Litter"), (p.dw1, "Down Woody 0 -> 1/4 inch (1 Hour)"), (p.dw10, "Down Woody 1/4 -> 1 inch (10 Hour)"),
                    (p.dw100, "Down Woody 1 -> 3 inch   (100 Hour)"), (p.snd[1], "Down Woody 3->6 inch Sound"),
                    (p.snd[2], "Down Woody 6->9 inch Sound"), (p.snd[3], "Down Woody 9->20 inch Sound"), (p.snd[4], "Down Woody 20+ inch Sound"),
                    (p.rot[1], "Down Woody 3->6 inch Rotten"), (p.rot[2], "Down Woody 6->9 inch Rotten"),
                    (p.rot[3], "Down Woody 9->20 inch Rotten"), (p.rot[4], "Down Woody 20+ inch Rotten"))
        0f0 <= x <= 999f0 || return @sprintf("The %s load (%6.2f)is out limits ( %4.0f -> %4.0f)", nm, x, 0.0, 999.0)
    end
    for f in _ff_fuels(p)                          # bur_brn.c BRN_CheckData
        (f.wdry <= 1e-8 || f.wdry >= 1e6) &&
            return @sprintf("Burnup: dry loading out of range (kg/m2): %8.2f, Low:%8.2f Up:%8.2f", f.wdry, 1e-8, 1e6)
        1 <= unsafe_trunc(Int32, _ff_f32(f.fmois * 100.0)) <= 300 ||
            return @sprintf("Burnup: fuel moisture out of range (fraction): %6.2f, (Limits:%6.2f ->%6.2f)", f.fmois, 0.01, 3.0)
    end
    wdf = Float64(_ff_tpa_to_kisq(p.duff)); dfm = Float64(p.mduff / 100f0)
    ((wdf < 0.1 || wdf > 80.0) && wdf != 0) &&
        return @sprintf("Burnup: duff dry weight loading, %6.2f is out of range (kg/m2), Limit: %6.2f -> %6.2f", wdf, 0.1, 80.0)
    (dfm < 0.1 || dfm > 1.972) && return "Burnup: duff moisture out of range (fraction)"
    return ""
end

"BCM_SetInputs + BRN_SetFuel: Burnup's fuels with a load."
function _ff_fuels(p::FofemInput)
    v = @NamedTuple{wdry::Float64, fmois::Float64, sigma::Float64, dendry::Float64, tpig::Float64}[]
    add(load, moi, sig, rot) = load > 0f0 && push!(v, (wdry = Float64(load), fmois = Float64(moi), sigma = Float64(sig),
                                                       dendry = rot ? 224.0 : 513.0, tpig = (rot ? 302.0 : 327.0) + 273.0))
    m10 = _ff_f32(p.mdw10 / 100.0); m1 = _ff_f32(m10 - 0.02)
    add(_ff_tpa_to_kisq(p.lit), m1, 8200f0, false)
    l = _ff_tpa_to_kisq(p.dw1); add(l == 0f0 ? 0.0000001f0 : l, m1, 1480f0, false)
    add(_ff_tpa_to_kisq(p.dw10), m10, 394f0, false)
    add(_ff_tpa_to_kisq(p.dw100), _ff_f32(m10 + 0.02), 105f0, false)
    ms = p.mdw1k / 100f0; mr = min(_ff_f32(ms * 2.5), 3f0)
    for (i, sig) in enumerate((39.4f0, 21.9f0, 12.7f0, 5.91f0))
        add(_ff_tpa_to_kisq(p.snd[i]), ms, sig, false); add(_ff_tpa_to_kisq(p.rot[i]), mr, sig, true)
    end
    return v
end

"bur_brn.c Start: does any fuel ignite under the 50 kW/m² igniting fire of 60 s (e_INTENSITY, e_IG_TIME)?"
function _ff_ignites(p::FofemInput)::Bool
    tamb = 27.0 + 273.0; dt = 60.0; tpdry = 353.0; ch2o = 4186.0; cheat = 2750.0; condry = Float64(0.133); depth = Float64(0.3f0)
    r = Float64(1.83f0) + 0.25 * Float64(0.40f0)
    term = r / (20.0 * 50.0); rlast = r; tf = 0.0                    # TempF
    while true
        den = 1.0 + term * (rlast + 1.0) * (rlast * rlast + 1.0)
        rnext = 0.5 * (rlast + 1.0 + r / den)
        abs(rnext - rlast) < 1e-4 && (tf = rnext * tamb; break)
        rlast = rnext
    end
    tf <= tpdry + 10.0 && return false
    function heatx(dia, ts, cond)                                    # HeatExchange → hbar, en
        hfm = 0.0
        if dia > 5.75e-05
            re = sqrt(0.53 * 9.8 * depth) * dia / 7.5e-05
            conair = 8.75e-03 + 5.75e-05 * tf
            hfm = max(0.344 * FMath.dpow(re, 0.56) * conair / dia, 0.382 * sqrt(sqrt(abs(tf - ts) / dia)))
        end
        hbar = hfm + 0.5 * 5.67e-08 * (tf + ts) * (tf * tf + ts * ts)
        return hbar, hbar * dia / cond
    end
    thd = (tpdry - tamb) / (tf - tamb)
    for f in _ff_fuels(p)
        dia = 4.0 / f.sigma; conwet = condry + 4.27e-04 * (f.dendry * f.fmois)
        _, en = heatx(dia, 0.5 * (tamb + tpdry), conwet)
        xl = 0.0; xh = 1.0; xm = 0.5                                 # DryTime
        for _ in 1:15
            xm = 0.5 * (xl + xh)
            xm * (0.4653628 - xm * (0.1282064 - xm)) - (1.0 - thd) / 0.7478556 < 0.0 ? (xl = xm) : (xh = xm)
        end
        x = (1.0 / xm - 1.0) / 0.47047
        dryt = (0.5 * dia)^2 / conwet * f.dendry * (cheat + f.fmois * ch2o) * (0.5 * x / en)^2
        dryt >= dt && continue
        hb, _ = heatx(dia, 0.5 * (tpdry + f.tpig), condry)
        tf <= f.tpig + 10.0 && continue
        lo = 0.0; hi = 1.0; xav = 0.5                                # TIgnite
        while true
            xav = 0.5 * (lo + hi)
            fav = -1.3371565 * (tf - f.tpig) / (tf - tamb) + xav * (0.4653628 + xav * (-0.1282064 + xav))
            abs(fav) > 1e-8 || break
            fav < 0.0 ? (lo = xav) : (hi = xav)
        end
        beta = 2.125534 * (1.0 - xav) / xav
        ratio = (2.177e+06 + 4186.0 * (tpdry - tamb)) / (cheat * (f.tpig - tamb))
        dtign = (beta / hb)^2 * (condry + 4.27e-04 * f.dendry * f.fmois) * (f.dendry * cheat * (1.0 + f.fmois * ratio))
        dt > dryt + dtign && return true
    end
    return false
end

"fof_duf.c, natural fuels and the entire-duff moisture (what FMSOILHEAT asks for): inches of duff consumed."
function _ff_duff_red(p::FofemInput)::Float32
    d = p.dufdep; m = p.mduff
    red = if p.region == 4 && (p.cover == 7 || p.cover == 8)         # Equ_15_PerRed
        rdd = _ff_f32(-0.791 + 0.004 * m + 0.8 * d + 0.56 * (p.cover == 7 ? 1 : 0))
        d - rdd
    elseif p.region == 3                                             # Equ_16_Per
        wpre = p.lit + p.duff + p.dw10 + p.dw1
        w = wpre > 0f0 ? _ff_f32(3.4958 + 0.3833 * wpre - 0.0237 * m - 5.6075 / wpre) : 0f0
        l = p.lit + p.dw10 + p.dw1
        per = w <= l || wpre - l == 0f0 ? 0f0 : max(100f0 * ((w - l) / (wpre - l)), 0f0)
        (d * per) / 100f0
    else
        _ff_f32(0.8811 - 0.0096 * m + 0.439 * d)                     # Equ_6_Red
    end
    red = min(max(red, 0f0), d)
    return d <= 0f0 ? 0f0 : red
end

"Herb + shrub + crown consumed (HSF_Mngr), tons/acre."
function _ff_hsfcon(p::FofemInput)::Float32
    pct = if p.region == 3                                           # Calc_Shrub 234, else 23
        wpre = p.lit + p.duff + p.dw10 + p.dw1
        w = wpre == 0f0 ? 0f0 : _ff_f32(3.4958 + 0.3833 * wpre - 0.0237 * p.mduff - 5.6075 / wpre)
        (w == 0f0 || wpre == 0f0 || p.shrub == 0f0) ? 0f0 :
            clamp(_ff_f32(((3.2484 + 0.4322 * wpre + 0.6765 * p.shrub - 0.0276 * p.mduff - 5.0796 / wpre) - w) / p.shrub), 0f0, 100f0)
    else
        0f0
    end
    shr = p.region == 3 ? p.shrub * pct : _ff_f32(p.shrub * 0.60)
    f = p.pccrobrn / 100f0
    return p.herb + min(shr, p.shrub) + p.crofol * f + _ff_f32(p.crobra * 0.50 * f)
end

# fof_soi.c — the coupled heat and water vapour simulation (Campbell et al.) ---------------------------------------------------------------
_ff_pow(x::Float32, y::Float32) = (x = abs(x); x == 0f0 ? 0f0 : _ff_f32(FMath.dexp(Float64(y * _ff_f32(FMath.dlog(Float64(x)))))))
_ff_sqr(x::Float32) = x * x
_ff_hv(t::Float32) = _ff_f32(2.508e6 - 2670f0 * t)
function _ff_kvap(t::Float32, p::Float32)
    tk = t + 273.15f0
    dv = 2.12f-5 * (101300f0 / 92000f0) * _ff_pow(tk / 273.15f0, 1.75f0)
    st = 1f0 - p / 92000f0
    st < 0.3 && (st = 0.3f0)
    return 0.018f0 * dv / (8.3143f0 * tk * st)
end
function _ff_vapor(tin::Float32)                                     # vaporpressure
    t = 1f0 - 373150f0 / (tin * 1000f0 + 273150f0)
    r1 = _ff_f32(t * (13.3016 + t * (-2.042 + t * (0.26 + t * 2.69))))
    return 101325f0 * _ff_f32(FMath.dexp(Float64(r1)))
end
function _ff_slope(t::Float32, p::Float32)
    tk = t + 273.15f0; t = _ff_f32(1 - 373.15 / tk)
    dydt = _ff_f32(373.15 / _ff_sqr(tk))
    return _ff_f32((p * dydt) * (13.3015 + t * (-4.082 + t * (0.78 + t * 10.76))))
end
function _ff_water(p::Float32, xo::Float32)                          # watercontent → w, dw/dp
    p >= 0f0 && (p = -0.001f0)
    return _ff_f32(xo * (1 - FMath.dlog(Float64(-p)) / 13.82f0)), -xo / (13.82f0 * p)
end
function _ff_humid(p::Float32, t::Float32)                           # humidity → h, dh/dp
    tk = t + 273.15f0
    h = _ff_f32(FMath.dexp(Float64(0.018f0 * p / (8.3143f0 * tk))))
    return h, 0.018f0 * h / (8.3143f0 * tk)
end
function _ff_tcond(t::Float32, xw::Float32, xs::Float32, ls::Float32, ga::Float32, xwo::Float32, cop::Float32, p::Float32, s::Float32)
    xa = (1f0 - xs) - xw
    if t < 100f0
        lw = _ff_f32(0.554 + t * (2.24e-3 - 9.87e-6 * t)); tc = _ff_sqr(_ff_sqr((t + 273f0) / 303f0))
    else
        lw = 0.68f0; tc = 2.3f0
    end
    lda = _ff_f32(0.024 + t * (7.73e-5 - 2.6e-8 * t))
    wf = xw < 0.01 * xwo ? 0f0 : 1f0 / (1f0 + _ff_pow(xw / xwo, -cop * tc))
    la = lda + wf * _ff_hv(t) * s * _ff_kvap(t, p)
    gc = 1f0 - 2f0 * ga
    lf = la + (lw - la) * wf
    k(x) = (2f0 / (1f0 + (x / lf - 1f0) * ga) + 1f0 / (1f0 + (x / lf - 1f0) * gc)) / 3f0
    ka = k(la); kw = k(lw); ks = k(ls)
    tc = (kw * lw * xw + ka * la * xa + ks * ls * xs) / (kw * xw + ka * xa + ks * xs)
    return (tc > 0f0 && tc < 5f0 ? tc : 1f0), (1f0 + 2f0 * wf) * ka
end

const _FF_SOIL = (                                                   # fof_sd2.h: bd, pd, xo, ls, ga, xwo, cop
    (0.8f6, 2.13f6, 0.321f0, 1.03f0, 0.13f0, 0.133f0, 6.08f0), (1.3f6, 2.35f6, 0.207f0, 2.31f0, 0.071f0, 0.148f0, 4.14f0),
    (1.15f6, 2.35f6, 0.202f0, 2.21f0, 0.084f0, 0.152f0, 4.63f0), (1.23f6, 2.35f6, 0.157f0, 2.53f0, 0.103f0, 0.218f0, 3.43f0),
    (1.3f6, 2.35f6, 0.102f0, 2.57f0, 0.106f0, 0.127f0, 2.93f0))

"SD_Init + SD_Mngr + SO_Load: (message, 14 maximum temperatures °C, deepest layer over 60 °C, over 275 °C; −1 = none)."
function _ff_soil(p::FofemInput, post::Float32)
    msg(m) = (m, zeros(Int32, _FF_LAYERS), Int32(-1), Int32(-1))
    con = p.dufdep - post
    con > 50.0 && return msg(@sprintf("Consumed duff depth (%f) exceeds limit (%f). \n", con, 50.0) *
                             @sprintf("Consumed duff depth is the difference of prefire and postfire, %f - %f", p.dufdep, post))
    (p.msoil > 25f0 || p.msoil < 0f0) && return msg(@sprintf("Soil Moisture %6.2f is out of range (%3.0f to %3.0f)", p.msoil, 0.0, 25.0))
    burntime, midburn = p.moistcond == 4 ? (240, 300) : p.moistcond == 3 ? (120, 200) : (80, 150)
    bd, pd, xo, ls, ga, xwo, cop = _FF_SOIL[p.soiltype]
    con == 0f0 && (con = 0.1f0)
    x = post / 39.37f0 * 100f0                                       # SD_HeatAdj
    q = _ff_f32(-1.6996f0 + 32.7652f0 * FMath.dexp(Float64(-7.4601f0 * x)) + 68.9349f0 * FMath.dexp(Float64(-0.6077f0 * x)))
    duffheat = 18.4f6 * _ff_f32(clamp(q, 0f0, 100f0) * 0.01)
    qo = duffheat * (con / 39.37f0) * 180f0
    qm = _ff_f32(0.57 * qo / (burntime * 60))
    rabs0 = _ff_f32(5.67e-8 * _ff_sqr(_ff_sqr(_ff_f32(21f0 + 273.0))))
    n = _FF_LAYERS; m = n - 1; dt = 60f0                             # arrays are 0:14 in C: index +1 here
    v0() = zeros(Float32, n + 1)
    z = v0(); for i in 0:n; z[i+1] = Float32(max(i - 1, 0) * 10) / 1000f0; end
    v = v0(); for i in 1:m; v[i+1] = _ff_f32(0.5 * (z[i+2] - z[i])); end
    xs = bd / pd; xws = 1f0 - xs
    w = fill(p.msoil / 100f0, n + 1); wn = copy(w); t = fill(21f0, n + 1); tn = copy(t)
    pp = v0(); dwdp = v0(); h = v0(); dhdp = v0(); u = v0(); psat = v0(); kev = v0(); hvap = v0(); s = v0(); ke = v0(); kh = v0(); kv = v0()
    cp = v0(); conv = v0(); vcon = v0(); enh = v0(); airpor = v0(); airpor[1] = 1f0
    for i in 1:n+1                                                   # soiltemp_initprofile
        pp[i] = _ff_f32(-FMath.dexp(13.82 * (1f0 - w[i] / xo)))
        w[i], dwdp[i] = _ff_water(pp[i], xo); h[i], dhdp[i] = _ff_humid(pp[i], t[i])
    end
    tmax = zeros(Float32, n); deg1 = Int32(-1); deg2 = Int32(-1)
    time = 0f0
    while time < 1000f0
        rabs = _ff_f32(rabs0 + qm * FMath.dexp(Float64(-_ff_sqr((midburn - time) / burntime))))
        tn[1] = 20f0; its = 0                                        # soiltemp_step
        @inbounds while true
            seh = 0f0; sev = 0f0
            ke[1] = 0f0; kev[1] = _ff_f32(6.2e-9 * 20f0)
            psat[1] = _ff_vapor(tn[1]); h[1] = 1000f0 / psat[1]; psat[2] = _ff_vapor(tn[2])
            wav = _ff_f32(0.5 * (wn[2] + wn[3]))
            s[2] = _ff_slope(tn[2], psat[2]); hvap[2] = _ff_hv(tn[2])
            kh[2], enh[2] = _ff_tcond(tn[2], wav, xs, ls, ga, xwo, cop, h[2] * psat[2], s[2])
            airpor[2] = xws - wav
            kv[2] = enh[2] * airpor[2] * 0.66f0 * _ff_kvap(t[2], psat[2] * h[2])
            for i in 2:m+1
                cp[i] = _ff_f32(v[i] * (0.87 * bd + 4.18e6 * wn[i]) / dt)
                psat[i+1] = _ff_vapor(tn[i+1])
                if i < m + 1
                    wav = _ff_f32(0.5 * (wn[i+1] + wn[i+2])); tav = _ff_f32(0.5 * (tn[i+1] + tn[i+2]) + 273)
                else
                    wav = wn[n+1]; tav = tn[i+1] + 273f0
                end
                conv[i] = _ff_f32(0.5 * (u[i-1] + u[i]) * 1200 * 293 / tav)
                vcon[i] = conv[i] * 0.018f0 / (8.3143f0 * 1200f0 * 293f0)
                s[i+1] = _ff_slope(tn[i+1], psat[i+1]); hvap[i+1] = _ff_hv(tn[i+1])
                kh[i+1], enh[i+1] = _ff_tcond(tn[i+1], wav, xs, ls, ga, xwo, cop, h[i+1] * psat[i+1], s[i+1])
                ke[i] = kh[i] / (z[i+1] - z[i]) + conv[i]
                airpor[i+1] = xws - wav
                kv[i+1] = enh[i+1] * airpor[i+1] * 0.66f0 * _ff_kvap(t[i+1], psat[i+1] * h[i+1])
                kev[i] = (kv[i] + kv[i+1]) / (2f0 * (z[i+1] - z[i])) + vcon[i]
                djv = kev[i-1] * (psat[i] * h[i] - psat[i-1] * h[i-1]) - kev[i] * (psat[i+1] * h[i+1] - psat[i] * h[i])
                djvdt = s[i] * h[i] * (kev[i-1] + kev[i])
                djvdp = psat[i] * (kev[i-1] + kev[i]) * dhdp[i]
                dc = ke[i-1] * (tn[i] - tn[i-1]) - ke[i] * (tn[i+1] - tn[i]) + cp[i] * (tn[i] - t[i]) - hvap[i] * 1000f0 * v[i] * (wn[i] - w[i]) / dt
                dv = djv + 1000f0 * v[i] * (wn[i] - w[i]) / dt
                dcdp = -hvap[i] * 1000f0 * v[i] * dwdp[i] / dt
                dvdp = djvdp + 1000f0 * v[i] * dwdp[i] / dt
                dcdt = ke[i] + ke[i-1] + cp[i]
                if i == 2
                    tk = tn[2] + 273f0; tk3 = tk * tk * tk
                    dc = _ff_f32((dc - rabs) + 5.67e-8 * tk * tk3)
                    dcdt = _ff_f32(dcdt + 4 * 5.67e-8 * tk3)
                end
                sev = sev + abs(dv); seh = seh + abs(dc)
                dtn = (dv * dcdp - dc * dvdp) / (dcdp * djvdt - dcdt * dvdp)
                dtn < -100f0 && (dtn = -100f0)
                tn[i] = tn[i] - dtn
                dtn = (dv - djvdt * dtn) / dvdp
                pp[i] = pp[i] - dtn
                pp[i] > 0f0 && (pp[i] = (pp[i] + dtn) * 0.5f0)
                pp[i] < -1e20 && (pp[i] = -1f20)
                wn[i], dwdp[i] = _ff_water(pp[i], xo)
                h[i], dhdp[i] = _ff_humid(pp[i], tn[i])
            end
            (its += 1) >= 50 && return msg("Soil Simulation Failed")
            sev < 1f-5 && seh < 100f0 && break
        end
        u[m+1] = 0f0
        for i in m+1:-1:2
            gv = 1000f0 * v[i] * 8.3143f0 * (tn[i] + 273f0) * (w[i] - wn[i]) / (dt * airpor[i] * 0.018f0 * 92000f0)
            u[i-1] = u[i] + (gv < 0f0 ? 0f0 : gv)
        end
        for i in 2:n+1
            ch = wn[i] - w[i]; w[i] = wn[i]; wn[i] = w[i] + ch
            ch = tn[i] - t[i]; t[i] = tn[i]; tn[i] = t[i] + ch
        end
        time = time + 1f0                                            # i_simdt/60; SHA_Put, SO_Load read minutes 1..999
        time < 1000f0 && for i in 1:n
            x = tn[i+1]
            x > tmax[i] && (tmax[i] = x)
            x > 60f0 && (deg1 = max(deg1, Int32(i - 1)))
            x > 275f0 && (deg2 = max(deg2, Int32(i - 1)))
        end
    end
    return "", Int32[unsafe_trunc(Int32, x) for x in tmax], deg1, deg2
end

"FM_FOFEM: (message, temperatures, depth over 60 °C, depth over 275 °C). A message is cut to 100 characters (fofem_input(1))."
function fm_fofem(p::FofemInput)
    none(m) = (first(m, 100), zeros(Int32, _FF_LAYERS), Int32(-1), Int32(-1))
    m = _ff_check(p, _ff_hsfcon(p))
    m == "" || return none(m)
    _ff_ignites(p) || return none("")                                # cr_BrnIg "NO": SHA_Init_0
    m, tmp, d1, d2 = _ff_soil(p, p.dufdep - _ff_duff_red(p))
    return first(m, 100), tmp, d1, d2
end
