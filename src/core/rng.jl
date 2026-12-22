# =============================================================================
# rng.jl — faithful Fortran random number generator state + draws
#
# Ported from: base/rann.f, base/bachlo.f, common/RANCOM.F77, common/ESRNCM.F77
#
# FVS uses a Park–Miller multiplicative LCG (multiplier 16807, modulus 2^31-1).
# There are TWO independent streams:
#   * the main stream (RANN)     — used by growth, mortality, tripling, ...
#   * the establishment stream   — seeded 55329, used only by regeneration height
#     (ESRANN), so that turning establishment on/off doesn't perturb the main draws.
#
# To stay bit-exact we keep the exact same Float64 accumulator + Float32 result
# arithmetic as the Fortran. The whole thing is bundled in one mutable struct so
# each `StandState` owns its own RNG — no global state, threads don't contend.
#
# Requirement #8: this is the faithful default. Swapping to a native Julia RNG
# later only means providing another type with `rann!`/`esrann!` methods.
# =============================================================================

const _RANN_MULT = 16807.0
const _RANN_MOD  = 2147483647.0   # 2^31 - 1
const _RANN_DIV  = 2147483648.0   # 2^31

"""
    FVSRng

Holds the two LCG streams. `s*` is the main stream (RANCOM /S0,S1,SS/), `es*` is
the establishment stream (ESRNCM /ESS0,ESS1,ESSS/). Construct fresh per stand.
"""
mutable struct FVSRng
    s0::Float64        # main stream current state          (RANCOM S0)
    s1::Float64        # main stream scratch                 (RANCOM S1)
    ss::Float32        # main stream saved seed              (RANCOM SS)
    es0::Float64       # establishment stream current state  (ESRNCM ESS0)
    es1::Float64       # establishment stream scratch        (ESRNCM ESS1)
    ess::Float32       # establishment stream saved seed     (ESRNCM ESSS)
    # SVS visualization stream (base/svrann.f, common SVRCOM /SVS0,SVS1,SVSS/). A THIRD Park–Miller
    # stream (16807/2^31-1) but with divisor 2^31 (NOT 2^31-1), seeded from the MAIN stream's current
    # s0 at the SVSTART seam (svstart.f:50 CALL RANNGET(SVS0)) so it tracks the RANNSEED keyword.
    svs0::Float64      # SVS stream current state             (SVRCOM SVS0)
    svs1::Float64      # SVS stream scratch                   (SVRCOM SVS1)
end

# ESBLKD block-data defaults: establishment stream seeded to 55329; SVS stream idle until svs_seed!.
FVSRng() = FVSRng(0.0, 0.0, 0.0f0, 55329.0, 0.0, 55329.0f0, 0.0, 0.0)

"""
    rann!(r::FVSRng) -> Float32

One draw from the main uniform(0,1) stream. Mirrors `rann.f`: advances S0 and
returns S1/2^31. (Caller variants that pass a Ref read the same value back.)
"""
@inline function rann!(r::FVSRng)::Float32
    r.s1 = _RANN_MULT * r.s0 % _RANN_MOD
    sel = Float32(r.s1 / _RANN_DIV)
    r.s0 = r.s1
    return sel
end

"""
    esrann!(r::FVSRng) -> Float32

One draw from the establishment uniform(0,1) stream (separate seed, `estab.f`).
"""
@inline function esrann!(r::FVSRng)::Float32
    r.es1 = _RANN_MULT * r.es0 % _RANN_MOD
    sel = Float32(r.es1 / _RANN_DIV)
    r.es0 = r.es1
    return sel
end

"""
    ranseed!(r, lset, seed) -> Float32

`RANSED` entry of rann.f. `lset=false` restarts the main stream from the saved
seed `ss`; `lset=true` installs `seed` (forced odd) as the new seed.
"""
function ranseed!(r::FVSRng, lset::Bool, seed::Float32)::Float32
    if !lset
        r.s0 = Float64(r.ss)
        return r.ss
    end
    s = seed
    if s % 2.0f0 == 0.0f0
        s += 1.0f0
    end
    r.ss = s
    r.s0 = Float64(s)
    return s
end

rannget(r::FVSRng)::Float64 = r.s0
rannput!(r::FVSRng, s0::Float64) = (r.s0 = s0; nothing)

# SVS visualization stream constants: SAME multiplier/modulus as the main stream, but the
# result divisor is 2^31 exactly (svrann.f:43 SEL=REAL(SVS1/2147483648D0)) — NOT 2^31-1.
const _SVS_DIV = 2147483648.0     # 2^31

"""
    svs_seed!(r::FVSRng)

Seed the SVS stream from the MAIN stream's current state (svstart.f:50 `CALL RANNGET(SVS0)`),
so the picture placement responds to RANNSEED exactly as the live model does. Call once at the
SVSTART seam (cycle-0 inventory picture) before any `svrann!`.
"""
svs_seed!(r::FVSRng) = (r.svs0 = r.s0; nothing)

"""
    svrann!(r::FVSRng) -> Float32

One draw from the SVS uniform(0,1) stream (`svrann.f`): advances SVS0 via the Park–Miller LCG
(16807 / 2^31-1) and returns SVS1/2^31. Independent of the main/establishment streams. Used only
by the SVS object placement (SVGTPT rectangle draws, SVESTB lottery start).
"""
@inline function svrann!(r::FVSRng)::Float32
    r.svs1 = _RANN_MULT * r.svs0 % _RANN_MOD
    sel = Float32(r.svs1 / _SVS_DIV)
    r.svs0 = r.svs1
    return sel
end

"""
    bachlo(r, xbar, stdev; stream=:main) -> Float32

`bachlo.f` — a draw from N(xbar, stdev) via Batchelor's composite rejection
(Tocher 1963), using the requested uniform stream. Establishment height uses the
`:estab` stream, the SVS fire pictures (fmsvout.f/fmsvfl.f/fmsvtree.f `BACHLO(…,SVRANN)`)
the `:svs` stream (ALOG = glibc logf there), everything else `:main`.
"""
function bachlo(r::FVSRng, xbar::Real, stdev::Real; stream::Symbol = :main)::Float32
    xbar_f  = Float32(xbar)
    stdev_f = Float32(stdev)
    stdev_f <= 0.0f0 && return xbar_f
    stream === :svs && return _bachlo_svs(r, xbar_f, stdev_f)
    draw = stream === :estab ? esrann! : rann!
    while true
        u  = draw(r)
        r1 = draw(r)
        r2 = draw(r)
        local x::Float32, z::Float32
        if u > Float32(2.0 / 3.0)
            zval = 3.0f0 * u - 2.0f0
            zval < 0.001f0 && continue
            # bachlo.f ALOG on REAL = glibc logf (`flog`); the uniform draws stay jl's own LCG. Julia's Float32 log differs by
            # 1 ULP on some z — MEASURED FVSbc_up BC V2 KAM-MSxk/01 cycle-4 REGENT ZZRAN BFB6BF20 live vs BFB6BF21, and FVSie_up
            # ie5c REGENT ZZRAN 0xBF99F473 vs 0xBF99F474 (record 2708 HTG). The SVS stream (_bachlo_svs) already used flog.
            x = 1.0f0 - 0.5f0 * flog(zval)
            z = 0.5f0 * (x - 2.0f0)^2
        else
            x = 1.5f0 * u
            z = 0.5f0 * x * x
        end
        y = -flog(r1)                                # bachlo.f:44 ALOG
        y <= z && continue
        r2 >= 0.5f0 && (x = -x)
        return x * stdev_f + xbar_f
    end
end

# BACHLO(XBAR, STDEV, SVRANN) (bachlo.f:23-48) on the SVS stream; ALOG → glibc logf (`flog`).
function _bachlo_svs(r::FVSRng, xbar::Float32, stdev::Float32)::Float32
    while true
        u = svrann!(r); r1 = svrann!(r); r2 = svrann!(r)
        local x::Float32, z::Float32
        if u <= 2f0 / 3f0
            x = 1.5f0 * u
            z = 0.5f0 * x * x
        else
            z = 3.0f0 * u - 2.0f0
            z < 0.001f0 && continue
            x = 1.0f0 - 0.5f0 * flog(z)
            z = 0.5f0 * (x - 2.0f0)^2
        end
        y = -flog(r1)
        y <= z && continue
        r2 >= 0.5f0 && (x = -x)
        return x * stdev + xbar
    end
end
