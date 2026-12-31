# =============================================================================
# fmath.jl — exp, log, power and the trigonometric functions as FVS computes them
#
# gfortran turns EXP, ALOG, `**`, SIN … into calls of the C library's functions: glibc's on Linux. Julia's own exp/log/^ differ from them in the last bit for
# some inputs (exp 6.3 %, log 0.11 %, pow 0.17 %), and over the cycles of a run such differences reach the printed numbers. So FVSjl calls the same functions.
# (Until 0.3 it called them through a small Fortran library. That gave the same bits: exp and log compared on all 2^32 inputs, pow on 450 million, 2026-12-29.)
# `sqrt` is rounded exactly everywhere and needs nothing.
# =============================================================================
module FMath

# The C library's math functions, by name: glibc's on Linux, which are the ones FVS uses. macOS and Windows do not have it; there Julia's own openlibm takes its
# place, and the last printed digit can differ from FVS.
const _LIBM = Sys.islinux() ? "libm.so.6" : Base.Math.libm

# REAL*4 EXP, ALOG and REAL**REAL. powf takes a negative base with a whole exponent, as in the R4D2H woodland cubic `(a+b·D2H^⅓)**3.`, and gives NaN for others.
@inline fexp(x::Float32) = ccall((:expf, _LIBM), Float32, (Float32,), x)
@inline flog(x::Float32) = ccall((:logf, _LIBM), Float32, (Float32,), x)
"""
`ln(x)`, and 0 where there is nothing yet: a stand without basal area or density, to which a caller has added trees. FVS has this guard in bm/dgf.f:370,
nc/dgf.f:307, ws/dgf.f:632 and ws/htgf.f:293. It has none in bm/dgf.f:528, ca:387, ci:490, kt:343, oc:385, op:470, pn:470, so:719, tt:520 and wc:437, and
computes with -Infinity there: growth of 990 inches or NaN (docs/FVS_SOURCE_BUGS.md).
"""
@inline flog0(x::Float32) = x > 0f0 ? flog(x) : 0f0
_sum_in_order(v)::Float32 = foldl(+, v; init = 0f0)          # a REAL*4 sum as a DO loop or SUM() makes it (`sum` regroups 16 terms and more)
@inline fpow(x::Float32, p::Float32) = ccall((:powf, _LIBM), Float32, (Float32, Float32), x, p)

# SIN/COS of REAL*4: gfortran calls glibc sinf/cosf (libm), which can differ from Julia's native Float32
# sin/cos by 1 ULP. Used in the per-species DG/HTG site constants (dgf.f DGCON/SMCON aspect terms).
@inline fsin(x::Float32) = ccall((:sinf, _LIBM), Float32, (Float32,), x)
@inline fcos(x::Float32) = ccall((:cosf, _LIBM), Float32, (Float32,), x)
# TAN/ATAN of REAL*4 likewise (FFE FMCROWE's bole-tip cone angle, fmcrowe.f:381/433)
@inline ftan(x::Float32) = ccall((:tanf, _LIBM), Float32, (Float32,), x)
@inline fatan(x::Float32) = ccall((:atanf, _LIBM), Float32, (Float32,), x)
# ASIN/ACOS of REAL*4 (event-monitor ARCSIN/ARCCOS, algevl.f:81-82) likewise glibc asinf/acosf.
@inline fasin(x::Float32) = ccall((:asinf, _LIBM), Float32, (Float32,), x)
@inline facos(x::Float32) = ccall((:acosf, _LIBM), Float32, (Float32,), x)

"""
    fpowi(x::Float32, m::Integer) -> Float32

Fortran `REAL**INTEGER` exactly as gfortran compiles it: a call to libgcc `__powisf2` (libgcc2.c) — binary
square-and-multiply carried out in SINGLE precision (y = x if m odd else 1; repeatedly x=x*x, y=y*x on set bits;
1/y for m<0). Julia's `Float32^Int` instead evaluates in Float64 and rounds once, which differs by 1 ULP on a
large share of inputs; inside a cancellation such as VARMRT's `1-(1-EFFTR)**NPASS` that ULP becomes a ~1e-5
relative error in the kill (measured vs FVSsn, treeszcp_cap cycle 1).
"""
@inline function fpowi(x::Float32, m::Integer)
    n = unsigned(abs(m)); y = isodd(n) ? x : 1f0
    while (n >>= 1) != 0
        x = x * x
        isodd(n) && (y = y * x)
    end
    return m < 0 ? 1f0 / y : y
end

# REAL*8 intrinsics as gfortran emits them: DEXP/DLOG/`**` (REAL*8 operands) are direct calls to glibc libm
# exp/log/pow. Julia's Float64 exp/log/^ are its own implementations and can differ in the last bit, and
# `x^3` lowers to x*x*x (two roundings) where Fortran `X**3.` is one correctly-rounded pow. Used by the
# double-precision NVEL kernels (Flewelling SHP_C2/SHP_OT, SF_TAPER) so their REAL*4 outputs round the same.
# The same three under a second name. The library is named on purpose: a bare `ccall(:expf)` finds whichever libm Julia loaded first (openlibm under Julia 1.13),
# which differs by one unit in the last place (test_lpmpb PROTBK 3C10C78F vs live 3C10C78E; ON Penner DDS).
const expf = fexp
const logf = flog
const powf = fpow
@inline log10f(x::Float32) = ccall((:log10f, _LIBM), Float32, (Float32,), x)
@inline dexp(x::Float64) = ccall((:exp, _LIBM), Float64, (Float64,), x)
@inline dlog(x::Float64) = ccall((:log, _LIBM), Float64, (Float64,), x)
@inline dpow(x::Float64, y::Float64) = ccall((:pow, _LIBM), Float64, (Float64, Float64), x, y)
@inline dlog10(x::Float64) = ccall((:log10, _LIBM), Float64, (Float64,), x)
@inline dsin(x::Float64) = ccall((:sin, _LIBM), Float64, (Float64,), x)
@inline dcos(x::Float64) = ccall((:cos, _LIBM), Float64, (Float64,), x)
@inline dtan(x::Float64) = ccall((:tan, _LIBM), Float64, (Float64,), x)

end # module FMath
