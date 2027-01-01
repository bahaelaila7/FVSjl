# =============================================================================
# fire/cfim.jl — CFIM, the semi-physical crown fire initiation model of Cruz, Butler, Alexander and Viegas (2006), which the
# BC and ON builds link into FFE (FMIN keywords USECFIM and CFIMCALC). Every other build links fire/base/excfim.f, whose
# FMCFIM and FMCANC are empty, and its fmin.f does not know the two keywords (FVS01).
#
# Ported from: fire/cfim/{cfim,vegas,rebin,ran2,rk4,rkdumb}.cpp (the C++ model), canada/fire/bc/fmcfim.f (FMCFIM, the
# interface), canada/fire/bc/fmcanc.f (FMCANC, the crown fire behaviour) and the CFIM branches of canada/fire/bc/fmcons.f.
#
# The model: a surface fire of the given wind and fuel consumption makes a buoyant plume (six ODEs, 10000 fixed RK4 steps);
# a fuel particle at the canopy base is heated by the plume (convection) and by the flame (radiation) while the fire comes
# closer, one CFIMCALC time step after the other; the canopy ignites when the particle reaches 600 K, or at once when the
# flame reaches the canopy base.
#
# What FFE takes from it, per fuel model: Byram's intensity, the flame height and the rate of spread, which are closed
# formulas, and the ignition flag, which is the only result that depends on the radiation integral.
#
# DIVERGENCE (docs/FVS_SOURCE_BUGS.md): live evaluates that integral by Monte Carlo (Numerical Recipes VEGAS over ran2) and
# seeds ran2 with the wall clock at every time step (getrad: srand(t.time+t.millitm), idum = -((rand()%10000)+1)), so the
# flag of a stand near the ignition threshold changes from run to run. FVSjl runs the same VEGAS with the same generator from
# the fixed seed CFIM_IDUM = -1, one of the 10000 seeds live draws from; FVS built with
# docs/patches/livecrash_cfim.patch does the same and is what the goldens come from.
# =============================================================================

"ran2's seed at every GETRAD call (the live value is -1 … -10000, from the clock)."
const CFIM_IDUM = -1

const _CFIM_PI = 3.14159265358979324
const _CFIM_SB = 0.00000005669           # Stefan-Boltzmann
const _CFIM_RHOA = 1.177                 # Rhoa and rhoa, kg/m^3
const _CFIM_ALPHA = 0.16                 # plume entrainment
const _CFIM_BETA = 0.5
const _CFIM_G = 9.81
const _CFIM_CPDRY = 2100.0
const _CFIM_CPWATER = 4187.0
const _CFIM_LATENT = 2254000.0
const _CFIM_NSTEP = 10000
const _CFIM_TI = 800.0                   # initial plume temperature, K
const _CFIM_CP = 1.05
const _CFIM_LP = 0.001                   # particle length and width, flame width (m)
const _CFIM_WP = 0.001
const _CFIM_WF = 20.0
const _CFIM_ATTEN = 0.02

@inline _c_sqrt(x::Float64) = x < 0.0 ? NaN : sqrt(x)      # C sqrt: NaN, no exception
@inline _c_sq(x::Float64) = x * x                          # pow2

"""
    cfim_init!(c, v)

canada/fire/bc/fmvinit.f:428-451 for BC. ON links fire/ls/fmvinit.f, which does not know CFIM: its COMMON keeps the zeros of
the load, so USECFIM without CFIMCALC has a time step of 0 and no iterations (the canopy ignites only when the flame touches it),
and what a stand sets stays for the stands after it (`cfim_carry!`).
"""
function cfim_init!(c::CfimState, v::AbstractVariant)
    v isa BritishColumbia || return c
    c.bd = 80f0; c.dc = 300f0
    c.input[17] = 398f0; c.input[16] = 3092f0; c.input[19] = 5401f0; c.input[21] = 0.00074f0; c.input[23] = 0.10f0
    c.input[7] = 1f0; c.input[8] = 150f0; c.input[9] = 8f0
    return c
end

"What the stand before leaves: the C++ static x2 in both builds, and in ON all of /CFIMCOM/ that this stand's keywords did not set."
function cfim_carry!(c::CfimState, p::CfimState, v::AbstractVariant)
    c.x2 = p.x2; c.nfmods = p.nfmods; c.tp = p.tp; c.listed = p.listed
    v isa Ontario || return c
    if !c.set_use
        c.on = p.on; c.bd = p.bd; c.dc = p.dc
        for i in (16, 17, 19, 21, 23); c.input[i] = p.input[i]; end
    end
    c.set_calc || (for i in 7:9; c.input[i] = p.input[i]; end)
    return c
end

"USECFIM (metric/fire/base/fmin.f opt 55): seven fields, blank ⇒ default, negative ⇒ 0."
function cfim_usecfim!(c::CfimState, r)
    p = Float32[80, 300, 398, 3092, 5401, 0.00074f0, 0.10f0]
    for i in 1:7
        r.present[i] && (p[i] = Float32(r.values[i]))
        p[i] < 0f0 && (p[i] = 0f0)
    end
    c.on = true; c.set_use = true
    c.bd = p[1]; c.dc = p[2]
    c.input[17] = p[3]; c.input[16] = p[4]; c.input[19] = p[5]; c.input[21] = p[6]; c.input[23] = p[7]
    return c
end

"CFIMCALC (opt 56): time step (s), iterations, start position (m); blank ⇒ 1, 150, 8, less than 1 ⇒ 1."
function cfim_cfimcalc!(c::CfimState, r)
    p = Float32[1, 150, 8]
    for i in 1:3
        r.present[i] && (p[i] = Float32(r.values[i]))
        p[i] < 1f0 && (p[i] = 1f0)
        c.input[6 + i] = p[i]
    end
    c.set_calc = true
    return c
end

# ---- ran2 (Numerical Recipes: L'Ecuyer with a Bays-Durham shuffle) -----------------------------------------------------
mutable struct _Ran2
    idum::Int64
    idum2::Int64
    iy::Int64
    iv::Vector{Int64}
end
function _Ran2(seed::Integer)
    im1 = 2147483563; ia1 = 40014; iq1 = 53668; ir1 = 12211
    d = Int64(-seed < 1 ? 1 : -seed)
    r = _Ran2(d, d, 0, zeros(Int64, 32))
    for j in 39:-1:0
        k = r.idum ÷ iq1
        r.idum = ia1 * (r.idum - k * iq1) - k * ir1
        r.idum < 0 && (r.idum += im1)
        j < 32 && (r.iv[j + 1] = r.idum)
    end
    r.iy = r.iv[1]
    return r
end
function _ran2!(r::_Ran2)::Float64
    im1 = 2147483563; im2 = 2147483399; imm1 = im1 - 1
    k = r.idum ÷ 53668
    r.idum = 40014 * (r.idum - k * 53668) - k * 12211
    r.idum < 0 && (r.idum += im1)
    k = r.idum2 ÷ 52774
    r.idum2 = 40692 * (r.idum2 - k * 52774) - k * 3791
    r.idum2 < 0 && (r.idum2 += im2)
    j = r.iy ÷ (1 + imm1 ÷ 32)
    r.iy = r.iv[j + 1] - r.idum2
    r.iv[j + 1] = r.idum
    r.iy < 1 && (r.iy += imm1)
    t = (1.0 / im1) * r.iy
    return t > 1.0 - 1.2e-7 ? 1.0 - 1.2e-7 : t
end

# GETRAD reseeds before its two VEGAS calls, so every call sees the same numbers: 5 iterations of 4^4 cells x 3 points, then one
# of 8^4 cells x 2 points, four numbers a point.
const _CFIM_NRAN = 4 * (5 * 4^4 * 3 + 8^4 * 2)
_cfim_stream(seed::Integer) = (r = _Ran2(seed); Float64[_ran2!(r) for _ in 1:_CFIM_NRAN])
const _CFIM_RAN = _cfim_stream(CFIM_IDUM)

# ---- one CFIM run ------------------------------------------------------------------------------------------------------
struct _CfimRun
    ta::Float64; sh::Float64; alpha::Float64; igtemp::Float64; cbh::Float64; diameter::Float64
    ush::Float64               # windprofile's canopy-top wind
    ulow::Float64              # its value below 0.6 of the stand height
    ros::Float64; ibyram::Float64; taur::Float64
    flamedepth::Float64; flameheight::Float64
    maxflm::Float64
    # radflametemp's constants
    ig::Float64; decay::Float64
end

@inline function _cfim_wind(sh::Float64, alpha::Float64, ush::Float64, ulow::Float64, z::Float64)
    z >= 0.6 * sh ? ush * dexp(alpha * (z / sh - 1.0)) : ulow
end
@inline _cfim_wind(q::_CfimRun, z::Float64) = _cfim_wind(q.sh, q.alpha, q.ush, q.ulow, z)

@inline function _cfim_derivs(q::_CfimRun, y::NTuple{6,Float64})::NTuple{6,Float64}
    w = _cfim_wind(q, y[6] + q.flameheight)
    c = dcos(y[3]); s = dsin(y[3])
    e = _CFIM_RHOA * (_CFIM_ALPHA * (y[2] / y[1] - w * c) + _CFIM_BETA * w * s)
    return (e,
            e * w * c + ((y[1] * y[4] * _CFIM_G * s) / (y[2] * q.ta)),
            (-(e * w * s - ((y[1] * y[4] * _CFIM_G * c) / (y[2] * q.ta)))) / y[2],
            0.0 * y[1] * s, c, s)
end

@inline _cfim_step(y::NTuple{6,Float64}, h::Float64, d::NTuple{6,Float64}) = ntuple(i -> y[i] + h * d[i], Val(6))
@inline _cfim_rk4sum(y::NTuple{6,Float64}, h6::Float64, d1, d4, d3, d2) =
    ntuple(i -> y[i] + h6 * (d1[i] + d4[i] + 2.0 * (d3[i] + d2[i])), Val(6))

"Plume along its path (plumemodel + rkdumb/rk4): path length s, and temperature, speed, half-width, x, z, angle at each step."
struct _CfimPlume
    s::Vector{Float64}
    r::NTuple{6,Vector{Float64}}
end
_CfimPlume() = _CfimPlume(Vector{Float64}(undef, _CFIM_NSTEP), ntuple(_ -> Vector{Float64}(undef, _CFIM_NSTEP), 6))

function _cfim_plume!(p::_CfimPlume, q::_CfimRun, x2::Float64)
    up = dpow(((2.0 * _CFIM_G * q.ibyram) / (_CFIM_RHOA * _CFIM_CP * q.ta)), 1.0 / 3.0)
    m = (_CFIM_RHOA * (q.ta / _CFIM_TI)) * (q.flamedepth / 2.0)
    y = (m * up, m * dpow(up, 2.0), _CFIM_PI / 2.0, m * up * (_CFIM_TI - q.ta), 0.0, 0.0)
    h = (x2 - 0.0) / _CFIM_NSTEP; hh = h * 0.5; h6 = h / 6.0
    x = 0.0
    r1, r2, r3, r4, r5, r6 = p.r
    @inbounds for k in 1:_CFIM_NSTEP
        t = q.ta + y[4] / y[1]
        p.s[k] = x
        r1[k] = t
        r2[k] = y[2] / y[1]
        r3[k] = y[1] * y[1] / (y[2] * (_CFIM_RHOA * q.ta / t))
        r4[k] = y[5] - q.flamedepth / 2.0
        r5[k] = y[6] + q.flameheight
        r6[k] = y[3]
        k == _CFIM_NSTEP && break                      # the last step's row is never read
        dv = _cfim_derivs(q, y)                        # rk4
        dyt = _cfim_derivs(q, _cfim_step(y, hh, dv))
        dym = _cfim_derivs(q, _cfim_step(y, hh, dyt))
        dy4 = _cfim_derivs(q, _cfim_step(y, h, dym))
        y = _cfim_rk4sum(y, h6, dv, dy4, dym, dyt)
        x += h
    end
    return p
end

# Numerical Recipes locate, then the interval of linterp: x2[j] ≤ x < x2[j+1]; 0 when x lies before the first value.
function _cfim_locate(v::AbstractVector{Float64}, n::Int, x::Float64)::Int
    @inbounds begin
        jl = 0; ju = n + 1
        asc = v[n] >= v[1]
        while ju - jl > 1
            jm = (ju + jl) >> 1
            (x >= v[jm]) == asc ? (jl = jm) : (ju = jm)
        end
        x == v[1] && return 1
        x == v[n] && return n - 1
        return jl
    end
end
@inline function _cfim_ptinterp(x1::Float64, x2::Float64, y1::Float64, y2::Float64, xi::Float64)
    slope = (y2 - y1) / (x2 - x1)
    b = y1 - slope * x1
    return slope * xi + b
end
# linterp: an index outside the filled values (x = NaN, or an array of one value) reads memory live never set: NaN here.
@inline function _cfim_linterp(x::AbstractVector{Float64}, y::AbstractVector{Float64}, n::Int, xi::Float64)
    j = _cfim_locate(x, n, xi)
    (1 <= j < n) || return NaN
    return @inbounds _cfim_ptinterp(x[j], x[j + 1], y[j], y[j + 1], xi)
end

"The plume's horizontal profile at the canopy base (fillconvect0): x, air temperature, speed; both edges at ambient."
struct _CfimConvect
    left::Float64; right::Float64
    x::Vector{Float64}; t::Vector{Float64}; v::Vector{Float64}
end

# calc_xplumert's search for the downwind edge; 0 when the plume stays under the canopy base for the whole path (x2 += 2).
function _cfim_right_step(p::_CfimPlume, cbh::Float64)::Int
    r3 = p.r[3]; r5 = p.r[5]; r6 = p.r[6]
    @inbounds for j in 1:_CFIM_NSTEP
        (r5[j] - r3[j] * dcos(r6[j])) < cbh || return j
    end
    return 0
end

function _cfim_convect(q::_CfimRun, p::_CfimPlume, jr::Int)::_CfimConvect
    n = _CFIM_NSTEP; cbh = q.cbh; s = p.s
    r1, r2, r3, r4, r5, r6 = p.r
    empty = _CfimConvect(NaN, NaN, Float64[], Float64[], Float64[])
    jr <= 1 && return empty                            # a plume of NaNs (no surface fuel): no profile, the particle never ignites
    @inbounds begin
        err(j) = (r5[j] - r3[j] * dcos(r6[j])) - cbh
        srt = _cfim_ptinterp(err(jr - 1), err(jr), s[jr - 1], s[jr], 0.0)
        right = _cfim_linterp(s, r3, n, srt) * dsin(_cfim_linterp(s, r6, n, srt)) + _cfim_linterp(s, r4, n, srt)
        hp = _CFIM_PI / 2.0                            # calc_xplumelt: the upwind edge
        up(j) = r5[j] + r3[j] * dsin(hp - r6[j])
        jl = 1
        while jl < n && up(jl) < cbh; jl += 1; end
        jl <= 1 && return empty
        slt = _cfim_ptinterp(up(jl - 1) - cbh, up(jl) - cbh, s[jl - 1], s[jl], 0.0)
        left = _cfim_linterp(s, r4, n, slt) - _cfim_linterp(s, r3, n, slt) * dcos(hp - _cfim_linterp(s, r6, n, slt))
        j1 = _cfim_locate(s, n, slt) + 1; j2 = _cfim_locate(s, n, srt) + 1
        xs = Float64[left]; ts = Float64[q.ta]; vs = Float64[0.0]
        n1 = 1.35; maxsize = 0.02
        for j in j1:(j2 - 1)
            x = (cbh - r5[j] - r4[j] / dtan(r6[j])) * dtan(r6[j]) * (-1.0)
            d = dpow(_c_sq(r4[j] - x) + _c_sq(cbh - r5[j]), 0.5)
            g = dexp(-(_c_sq(d) / _c_sq(r3[j])))
            t = q.ta + n1 * (r1[j] - q.ta) * g
            v = n1 * r2[j] * g
            x0 = xs[end]; t0 = ts[end]; v0 = vs[end]
            diff = x - x0
            if diff > maxsize                          # points no more than 2 cm apart
                split = ceil(Int, diff / maxsize); size = diff / split
                for _ in 1:(split - 1)
                    xk = xs[end] + size
                    push!(xs, xk)
                    push!(ts, _cfim_ptinterp(x0, x, t0, t, xk))
                    push!(vs, _cfim_ptinterp(x0, x, v0, v, xk))
                end
            end
            push!(xs, x); push!(ts, t); push!(vs, v)
        end
        # The downwind edge. Live allocates this column (NPTS+1) but never sets it, and interpolates into it when the particle is
        # between the last point and the edge (docs/FVS_SOURCE_BUGS.md); closed here as the upwind edge is.
        push!(xs, right); push!(ts, q.ta); push!(vs, 0.0)
    end
    return _CfimConvect(left, right, xs, ts, vs)
end

"getconvectflux: convective heat flux (W/m²) into a particle at temperature `tp`, `dx` m ahead of the flame's leading edge."
function _cfim_convectflux(q::_CfimRun, c::_CfimConvect, dx::Float64, tp::Float64)::Float64
    if dx <= c.left || dx >= c.right
        tair = q.ta; vair = _cfim_wind(q, q.cbh)
    else
        n = length(c.x) - 1                            # NPTS; the closing edge is column NPTS+1
        j = n < 1 || isnan(dx) ? 0 : _cfim_locate(c.x, n, dx)
        (1 <= j <= n) || return NaN
        @inbounds tair = _cfim_ptinterp(c.x[j], c.x[j + 1], c.t[j], c.t[j + 1], dx)
        @inbounds vair = _cfim_ptinterp(c.x[j], c.x[j + 1], c.v[j], c.v[j + 1], dx)
    end
    tf = (tair + tp) / 2.0
    rhoair = 358.98 * dpow(tf, -1.0046)
    tf3 = dpow(tf, 3.0)
    visco = 1.0e-14 * tf3 - 4.0 * 1.0e-11 * _c_sq(tf) + 7.0 * 1.0e-8 * tf + 8.0 * 1.0e-7
    kinemvis = visco / rhoair
    thermcond = 2.0 * 1.0e-11 * tf3 - 6.0 * 1.0e-8 * _c_sq(tf) + 0.0001 * tf - 0.0015
    re = (vair * q.diameter) / kinemvis
    nusselt = 0.1417 * dpow(re, 0.6053)
    h = nusselt * thermcond / q.diameter
    return h * (tair - tp)
end

@inline function _cfim_flametemp(q::_CfimRun, x::Float64)::Float64
    t = x / q.ros
    return t + q.ig < 0.0 ? 1.0 * dexp(-1.0 * dpow(t + q.ig, 2.0) / 64.0) * (q.maxflm - q.ta) + q.ta :
                            1.0 * dexp(-1.0 * (q.decay * (t + q.ig))) * (q.maxflm - q.ta) + q.ta
end

# ---- VEGAS (vegas.cpp, rebin.cpp) for the 4-dimensional flame-to-particle radiation integral --------------------------
struct _CfimVegas
    d::Matrix{Float64}         # d[cell, dimension]
    xi::Matrix{Float64}        # grid, xi[cell, dimension]
    r::Vector{Float64}
    xin::Vector{Float64}
end
_CfimVegas() = _CfimVegas(zeros(50, 4), zeros(50, 4), zeros(50), zeros(50))

function _cfim_rebin!(rc::Float64, nd::Int, r::Vector{Float64}, xin::Vector{Float64}, xi::AbstractVector{Float64})
    k = 0; dr = 0.0; xn = 0.0; xo = 0.0
    @inbounds for i in 1:(nd - 1)
        while rc > dr
            k += 1
            k > nd && return false                     # rounding ran past the last cell (live reads on)
            dr += r[k]
        end
        k == 0 && return false                         # NaN weights
        k > 1 && (xo = xi[k - 1])
        xn = xi[k]
        dr -= rc
        xin[i] = xn - (xn - xo) * dr / r[k]
    end
    @inbounds for i in 1:(nd - 1); xi[i] = xin[i]; end
    xi[nd] = 1.0
    return true
end

"""
VEGAS as GETRAD calls it: 5 iterations of 1000 points that shape the grid, then one of 10000 whose estimate is returned.
`ran` is ran2's stream from the seed on.
"""
function _cfim_vegas!(w::_CfimVegas, q::_CfimRun, dxp::Float64, ran::Vector{Float64})::Float64
    nd = 50; alph = 1.5; tiny = 1.0e-30
    lo = (-q.flamedepth, -_CFIM_WF / 2.0, dxp - _CFIM_LP / 2.0, -_CFIM_WP / 2.0)
    hi = (0.0, _CFIM_WF / 2.0, dxp + _CFIM_LP / 2.0, _CFIM_WP / 2.0)
    del = (hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3], hi[4] - lo[4])
    d = w.d; xi = w.xi; r = w.r
    @inbounds for j in 1:4                             # init = 0: the uniform grid
        fill!(r, 1.0); xi[1, j] = 1.0
        _cfim_rebin!(1.0 / nd, nd, r, w.xin, view(xi, :, j))
    end
    ir = 0; tgral = 0.0
    c2 = dpow(q.cbh, 2.0)
    @inbounds for (ng, npg, itmx) in ((4, 3, 5), (8, 2, 1))
        calls = Float64(npg) * Float64(ng^4)
        dxg = 1.0 / ng
        dv2g = 1.0; for _ in 1:4; dv2g *= dxg; end
        dv2g = (calls * dv2g) * (calls * dv2g) / npg / npg / (npg - 1.0)
        dxg *= nd
        xjac = 1.0 / calls
        for j in 1:4; xjac *= del[j]; end
        si = 0.0; swgt = 0.0
        for it in 1:itmx
            ti = 0.0; tsi = 0.0
            fill!(d, 0.0)
            for k1 in 1:ng, k2 in 1:ng, k3 in 1:ng, k4 in 1:ng
                kg = (k1, k2, k3, k4)
                fb = 0.0; f2b = 0.0
                for _ in 1:npg
                    wgt = xjac
                    ia = (0, 0, 0, 0); x = (0.0, 0.0, 0.0, 0.0)
                    for j in 1:4
                        ir += 1
                        xn = (kg[j] - ran[ir]) * dxg + 1.0
                        a = max(min(unsafe_trunc(Int, xn), 50), 1)
                        if a > 1
                            xo = xi[a, j] - xi[a - 1, j]
                            rc = xi[a - 1, j] + (xn - a) * xo
                        else
                            xo = xi[a, j]
                            rc = (xn - a) * xo
                        end
                        ia = Base.setindex(ia, a, j)
                        x = Base.setindex(x, lo[j] + rc * del[j], j)
                        wgt *= xo * nd
                    end
                    # fxn
                    trad = _cfim_flametemp(q, -x[1])
                    s = dpow(dpow(x[4] - x[2], 2.0) + c2 + dpow(x[1] - x[3], 2.0), 0.5)
                    ans = (1.0 * _CFIM_SB * dpow(trad, 4.0) * dexp(-_CFIM_ATTEN * s) * dpow(q.cbh / s, 2.0)) /
                          (_CFIM_PI * dpow(s, 2.0))
                    f = wgt * ans
                    f2 = f * f
                    fb += f; f2b += f2
                    for j in 1:4; d[ia[j], j] += f2; end
                end
                f2b = _c_sqrt(f2b * npg)
                f2b = (f2b - fb) * (f2b + fb)
                f2b <= 0.0 && (f2b = tiny)
                ti += fb; tsi += f2b
            end
            tsi *= dv2g
            wgt = 1.0 / tsi
            si += wgt * ti
            swgt += wgt
            tgral = si / swgt
            itmx == 1 && break                         # the grid is not used again
            for j in 1:4                               # refine the grid
                xo = d[1, j]; xn = d[2, j]
                d[1, j] = (xo + xn) / 2.0
                dt = d[1, j]
                for i in 2:(nd - 1)
                    rc = xo + xn
                    xo = xn
                    xn = d[i + 1, j]
                    d[i, j] = (rc + xn) / 3.0
                    dt += d[i, j]
                end
                d[nd, j] = (xo + xn) / 2.0
                dt += d[nd, j]
                rc = 0.0
                for i in 1:nd
                    d[i, j] < tiny && (d[i, j] = tiny)
                    r[i] = dpow((1.0 - d[i, j] / dt) / (dlog(dt) - dlog(d[i, j])), alph)
                    rc += r[i]
                end
                _cfim_rebin!(rc / nd, nd, r, w.xin, view(xi, :, j)) || return NaN
            end
        end
    end
    return tgral
end

"""
    cfim_driver(input, fuel1, x2; ran) -> NamedTuple

CFIM_DRIVER for one fuel model: `input` = CFIM_INPUT(1:25), `fuel1` = FMINFO(1), its 1-hour fuel load (tons/acre); no other
fuel-model value reaches a result (the BEHAVE spread rate, its fireline intensity and the burn-out time reaction_time are
computed and then replaced). Returns the ignition `flag`, `ibyram` (kW/m), `taur` (s), `ros` (m/s), `flamedepth`, `flameheight`,
`flamelength` (m), the last particle temperature `tp` (NaN if no particle was heated) and the `x2` the next call starts from. The
heating goes on after the ignition, as in FVS: CFIMdebug.txt shows the last temperature.
"""
function cfim_driver(input::Vector{Float32}, fuel1::Float32, x2::Float64; ran::Vector{Float64} = _CFIM_RAN)
    d(i) = Float64(input[i])
    u10 = d(1); ta = d(3); sh = d(4); alpha = d(5); igtemp = d(6); tstep = d(7); iters = unsafe_trunc(Int, input[8]); xstart = d(9)
    hc = d(18); cbh = d(20); diameter = d(21); fmc = d(22); len = d(23); rho_can = d(24); surfuel = d(25)
    ush = u10 * ((dlog((sh - 0.64 * sh) / (0.13 * sh))) / (dlog(((10.0 + sh) - 0.64 * sh) / (0.13 * sh))))
    ulow = ush * dexp(alpha * (sh * 0.6 / sh - 1.0))
    # Live stops (SIGFPE) for a stand without trees (0/0 in the wind profile), a 1-hr moisture of 0 and a negative consumption;
    # FVSjl and the patch use the open wind, 1 % and 0.
    ucantop = sh <= 0.0 ? u10 : _cfim_wind(sh, alpha, ush, ulow, sh)
    umid = sh <= 0.0 ? u10 : _cfim_wind(sh, alpha, ush, ulow, 0.1 * sh)
    ukm = Float32(u10 * 60.0 * 60.0 / 1000.0)
    rosmin = Float32(0.4666 + 0.0703 * ukm + 0.0044 * ukm * ukm)               # m/min
    ros = rosmin / 60.0
    load = 0.2242 * Float64(fuel1)
    maxflm = 300.0 + 300.684 * load + 136.791 * dpow(umid, 0.506) + 100.448 * dpow(d(11) > 0.0 ? d(11) : 0.01, -0.531)
    ibyram = 0.85 * ros * load * hc
    flamelength = 0.0775 * dpow(ibyram, 0.46)
    taur = 0.39 * dpow(surfuel > 0.0 ? surfuel : 0.0, 0.25) * dpow(ucantop, 1.51) / ros
    flamedepth = ros * taur
    flameheight = umid > 0.0 ? ibyram / (385.0 * umid) : flamelength   # calm: live stops (0 divisor); an upright flame is as high as long
    res(flag, tp, x2) = (; flag, ibyram, taur, ros, flamedepth, flameheight, flamelength, tp, x2)
    flameheight >= cbh && return res(1, NaN, x2)       # the flame touches the canopy
    # No flame depth (nothing to burn on the ground, a negative consumption or no wind): live divides 0/0 in the plume, a SIGFPE
    # in the shipped build; without the trap every temperature is NaN and the canopy does not ignite.
    flamedepth > 0.0 || return res(0, NaN, x2)
    a600 = (igtemp - ta) / (maxflm - ta)
    ig = -_c_sqrt(-1.0 * dpow(8.0, 2.0) * dlog(a600))
    decay = (-1.0 * dlog(a600)) / (taur + ig)
    q = _CfimRun(ta, sh, alpha, igtemp, cbh, diameter, ush, ulow, ros, ibyram, taur, flamedepth, flameheight, maxflm, ig, decay)
    part_vol = _CFIM_PI * _c_sq(diameter) / 4.0 * len
    psa = _CFIM_PI * diameter * len
    p = _CfimPlume(); jr = 0
    while true
        _cfim_plume!(p, q, x2)
        jr = _cfim_right_step(p, cbh)
        jr == 0 || break
        x2 += 2.0
    end
    iters < 1 && return res(0, ta, x2)
    conv = _cfim_convect(q, p, jr)
    xpos = xstart - ros * tstep
    tp = ta
    c = ((_CFIM_CPDRY + fmc * _CFIM_CPWATER) * (373.0 - ta) + (fmc * _CFIM_LATENT) + _CFIM_CPDRY * (igtemp - 373.0)) / (igtemp - ta)
    veg = _CfimVegas()
    flag = 0
    for _ in 1:iters
        xpos = xpos - ros * tstep
        convect = _cfim_convectflux(q, conv, xpos, tp) * psa
        i12 = _cfim_vegas!(veg, q, xpos, ran) / (_CFIM_WP * _CFIM_LP)
        rad = i12 * 1.0 * psa * 0.5 - psa * (1.0 * _CFIM_SB * dpow(tp, 4.0) - _CFIM_SB * dpow(ta, 4.0))
        qtotal = tstep * (rad + convect)
        tp = tp + qtotal / (rho_can * part_vol * c)
        tp >= igtemp && (flag = 1)
        isnan(tp) && break                             # NaN stays NaN
    end
    return res(flag, tp, x2)
end

# CFIMdebug.txt (cfim.cpp:210-235, :324-328), which every run with USECFIM writes in its folder: a header, then one line a call.
function _cfim_list!(c::CfimState, r)
    p = c.input
    open("CFIMdebug.txt", c.listed ? "a" : "w") do io
        c.listed || print(io, "wind\t slope\t temp\t StandHeight\t", "Moisture\t "^4, "Moisture\t", "CanBaseHt\t FMC\t SurfFuel\t",
                          "Tp\t flag\t Byram\t taur\t ROS\t", "flamedepth\t flameheight\t FlameLength\n")
        for i in (1:4..., 11:15..., 20, 22, 25); @printf(io, "%f\t", Float64(p[i])); end
        @printf(io, "%f\t%d\t%f\t%f\t%f\t%f\t%f\t%f\n", c.tp, r.flag, r.ibyram, r.taur, r.ros, r.flamedepth, r.flameheight, r.flamelength)
    end
    c.listed = true
    return
end

# ---- the Fortran side ---------------------------------------------------------------------------------------------------

"""
    fmcfim!(s, models, mois, uwind, actcbh, avh, atemp) -> (byram, flame, canburn, ros)

FMCFIM: CFIM for each weighted fuel model; `uwind` = the 20-ft wind (mi/h), `actcbh` the canopy base (ft, -1 = none, which any
flame reaches). Returns what replaces FMFINT's results: Byram's intensity (Btu/ft/min), the flame length (ft), the ignition flag
(any fuel model) and the rate of spread (ft/min). FVS converts the intensity as if it were Btu/m/min and takes the flame height
for the length (bc_cfim_units.patch).
"""
function fmcfim!(s, models, mois::AbstractMatrix{Float32}, uwind::Float32, actcbh::Integer, avh::Float32, atemp::Float32)
    dbgr(s, "FMCFIM") && trf(s, "(' FMCFIM cycle=',i2,' iyr=',i5)", dbg_icyc(s), Int(current_cycle_year(s)))
    c = s.control.cfim; p = c.input
    mtoft = 3.28084f0; fttom = 0.3048f0
    p[6] = 600f0; p[18] = 18600f0
    p[1] = uwind * 1.609f0 * 1000f0 / (60f0 * 60f0)
    p[2] = s.plot.slope
    p[3] = atemp * 0.554f0 + (-17.7f0) + 273.15f0      # FtoC1, FtoC2
    p[4] = avh * fttom
    p[5] = 1f0
    p[11] = mois[1, 1]; p[12] = mois[1, 2]; p[13] = mois[1, 3]; p[14] = mois[2, 1]; p[15] = mois[2, 2]
    p[20] = Float32(actcbh) * fttom
    p[22] = s.fire.user.folmc / 100f0
    p[24] = 398f0
    flame = 0f0; byram = 0f0; ros = 0f0; canburn = 0
    for (fm, w) in models
        (fm == 0 || w <= 0f0) && continue
        load = fmgfmv(s, fm, mois)[1]
        r = cfim_driver(p, load[1, 1] * 43560f0 / 2000f0, c.x2)
        c.x2 = r.x2; isnan(r.tp) || (c.tp = r.tp)
        _cfim_list!(c, r)
        canburn == 0 && (canburn = r.flag)
        flame = flame + Float32(r.flamelength) * w
        byram = byram + Float32(r.ibyram) * w
        ros = ros + Float32(r.ros) * w
    end
    return (; byram = byram / 3.461469f0 * 60f0, flame = flame * mtoft, canburn, ros = ros / 0.00508f0)
end

"""
    fmcanc(cbd, canburn, ros, fwind, m1; fuel = 0, tcload = 0) -> (cftype, crburn, rfinal, fcls)

FMCANC: the crown fire of a canopy that ignites (`canburn`), after Cruz: active when the crown fire's rate of spread `CROSA`
is over the critical 3/CBD, else passive. `fwind` = the midflame wind (mi/h), `m1` = MOIS(1,1). `fcls` = FCLS, the class 1-6 of
the crown fire's intensity from the surface fuel burned (`fuel` = CFIM_INPUT(25)) and the crown load `tcload`; 0 for a surface
fire. Only the text report prints it.
"""
function fmcanc(cbd::Float32, canburn::Integer, ros::Float32, fwind::Float32, m1::Float32; fuel::Float32 = 0f0, tcload::Float32 = 0f0)
    (cbd <= 0f0 || canburn == 0) && return (; cftype = "SURFACE", crburn = 0f0, rfinal = ros, fcls = 0, cac = 0f0, crosa = 0f0)
    mwind = fwind * 1.609f0 * 1000f0 / (60f0 * 60f0)
    ccr = 3f0 / cbd
    crosa = 11.021f0 * fpow(mwind * 3.6f0, 0.8966f0) * fpow(cbd, 0.1901f0) * fexp(-0.1714f0 * m1)
    cac = crosa / ccr
    ta2kgm2 = (0.90718f0 / 0.4046945f0) * (1000f0 / 10000f0)
    cls(rate, crb) = (x = 300f0 * rate * (fuel + tcload * ta2kgm2 * crb); x < 10f0 ? 1 : x < 500f0 ? 2 : x < 2000f0 ? 3 : x < 4000f0 ? 4 : x < 10000f0 ? 5 : 6)
    cac > 1f0 && return (; cftype = "ACTIVE", crburn = 1f0, rfinal = crosa * 3.28084f0, fcls = cls(crosa, 1f0), cac, crosa)
    rosp = crosa * fexp(-cac)
    cfb = 1f0 - fexp(-0.23f0 * (crosa - (ros * 0.3048f0)))
    return (; cftype = "PASSIVE", crburn = cfb, rfinal = rosp * 3.28084f0, fcls = cls(rosp, cfb), cac, crosa)
end

"The Canadian buildup index of FMCONS from the duff moisture and the drought code."
function _cfim_bui(m5::Float32, dc::Float32)::Float32
    dmc = m5 > 0.20f0 ? 244.7f0 - 43.4f0 * flog(100f0 * m5 - 20f0) : 244.7f0 - 43.4f0 * flog(0.5f0)
    dmc <= 0f0 && (dmc = 0f0)
    dmc <= 0.4f0 * dc && return 0.8f0 * dmc * dc / (dmc + 0.4f0 * dc)
    return dmc - ((1f0 - (0.8f0 * dc) / (dmc + 0.4f0 * dc)) * (0.92f0 + fpow(0.0114f0 * dmc, 1.7f0)))
end

"""
    cfim_prburn!(c, burnz, pr, mois) -> NTuple{11,Float32}

canada/fire/bc/fmcons.f:174-196 and :255-274 (USECFIM): the consumed fractions of the fuels under 1 inch (WFC) and of litter and
duff (FFC) from the buildup index, in place of `pr`'s; their sum (kg/m²) is CFIM_INPUT(25), the fuel CFIM's surface fire burns.
FFC is negative for a wet duff or a high USECFIM bulk density; live then has a negative consumption, and so has FVSjl.
"""
function cfim_prburn!(c::CfimState, burnz::NTuple{11,Float32}, pr::NTuple{11,Float32}, mois::AbstractMatrix{Float32})
    ta2kgm2 = (0.90718f0 / 0.4046945f0) * (1000f0 / 10000f0)
    bui = _cfim_bui(mois[1, 5], c.dc)
    frac(want, have) = have > 0f0 ? (want <= have ? want / have : 1f0) : 0f0
    actwfc = (burnz[1] + burnz[2]) * ta2kgm2
    ps = frac(1.5f0 * (1f0 - fexp(-0.0201f0 * bui)), actwfc)
    c.input[25] = ps * actwfc
    actffc = (burnz[11] + burnz[10]) * ta2kgm2
    pd = frac(-0.216f0 * 0.009f0 * c.bd + 0.014f0 * bui, actffc)
    c.input[25] = c.input[25] + pd * actffc
    return ntuple(i -> i <= 2 ? ps : i >= 10 ? pd : pr[i], 11)
end
