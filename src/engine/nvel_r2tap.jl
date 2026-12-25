# =============================================================================
# nvel_r2tap.jl — R2TAP (volume/NVEL/r2tap.f), Czaplewski's Region-2 two-point taper: VOLEQ 200/203CZ2W<fia>. Max and Burkhart's segmented
# polynomial, then the second-stage factor. The DATA constants are default REAL, held in REAL*8 arrays. The three-point form
# (CZ3) needs an upper-stem measurement that FVS never passes: PROFILE returns no volume for it.
# =============================================================================

_r2f(t) = Float64.(t)
const _R2MBB = _r2f.(((-5.18995f0, 2.57262f0, -3.85160f0, 117.934f0), (-3.65010f0, 1.45492f0, -2.20082f0, 52.058f0),   # 746, 108
                      (-2.59737f0, 0.96927f0, -1.43195f0, 50.867f0), (-3.80739f0, 1.75784f0, -3.56366f0, 55.776f0),    # 122 (203 / 200)
                      (-2.91187f0, 1.26772f0, -3.76391f0, 58.596f0), (-3.11638f0, 1.46021f0, -2.63725f0, 105.472f0),   # 015, 019
                      (-2.26300f0, 0.92540f0, -0.80682f0, 382.694f0), (-5.86345f0, 2.98778f0, -4.12919f0, 82.838f0)))  # 093, 202
const _R2MBA = _r2f.(((0.69f0, 0.09f0), (0.77f0, 0.11f0), (0.75f0, 0.11f0), (0.62f0, 0.13f0), (0.50f0, 0.13f0), (0.55f0, 0.09f0),
                      (0.65f0, 0.05f0), (0.72f0, 0.12f0)))
const _R2CZC = _r2f.(((1f0, 0f0), (1.0876f0, -0.0080764f0), (1.1331f0, -0.0095335f0), (1.1251f0, -0.0082315f0), (1f0, 0f0), (1f0, 0f0),
                      (1.1263f0, -0.0080396f0), (1f0, 0f0)))

function _r2tap_sp(eq::AbstractString)::Int
    f = SubString(eq, 8, 10)
    f == "122" && return SubString(eq, 1, 3) == "203" ? 3 : SubString(eq, 1, 3) == "200" ? 4 : 0
    return f == "746" ? 1 : f == "108" ? 2 : f == "015" ? 5 : f == "019" ? 6 : f == "093" ? 7 : f == "202" ? 8 : 0
end

# Inside-bark diameter at HTUP (r2tap.f:171-211).
function r2tap_dib(sp::Int, dbhob::Float32, httot::Float32, ht::Float32)::Float32
    dbh = Float64(dbhob); th = Float64(httot); hu = min(Float64(ht), th)
    b = _R2MBB[sp]; a = _R2MBA[sp]; r = hu / th
    t1 = b[1] * (r - 1); t2 = b[2] * ((hu * hu) / (th * th) - 1)
    t3 = r < a[1] ? b[3] * ((a[1] - r) * (a[1] - r)) : b[3] * 0.0
    t4 = r < a[2] ? b[4] * ((a[2] - r) * (a[2] - r)) : b[4] * 0.0
    x = t1 + t2 + t3 + t4
    up = x < 0 ? 0.0 : dbh * sqrt(x)
    return Float32(up * (_R2CZC[sp][1] + _R2CZC[sp][2] * dbh))
end

"VOLEQ 200/203CZ2W<fia> through PROFILE → (VOL1, VOL4, VOL2); same arguments as `nc_wo2w_vol`."
function nvel_cz2_vol(eq::AbstractString, d::Float32, h::Float32; mtopp::Float32, stump::Float32, ht2td, log_bf = nothing, log_ft3 = nothing,
                      intl = nothing, opt::Int = 22, cor::Char = 'Y', r7::Bool = false)
    ht2td[1] = 0f0; ht2td[2] = 0f0
    sp = _r2tap_sp(eq)
    (d < 1f0 || h < 5f0 || sp == 0) && return (0f0, 0f0, 0f0)
    dibat = ht -> _nvel_taper_cap(r2tap_dib(sp, d, h, Float32(ht)), d)
    return nvel_taper_vol(dibat, h, false; mtopp, bftop = mtopp, stump, bfstmp = stump, ht2td, log_bf, log_ft3, intl, opt, cor, r7)
end
