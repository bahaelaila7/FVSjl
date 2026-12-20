# test_htdbh_inverse_band.jl — Curtis-Arney HT→DBH inverse (sn/cs/ne/ls htdbh.f, the IF(H.GE.HAT3) branch).
# Upstream: D = EXP(ALOG((ALOG(H-4.5)-ALOG(P2))/(-1.*P3)) * 1./P4) — no clamp. Only H-4.5 >= P2 (ALOG of a
# non-positive ratio, the live SIGFPE) has no upstream value; jl and the private oracles' crash guard
# (FVS upstream-1220 9f4c056d) clamp there to 0.9999*P2. Heights in [0.9999*P2, P2) must take the upstream formula.
using Test
using FVSjl

@testset "htdbh inverse: clamp only where upstream crashes" begin
    p2, p3, p4, db = 100f0, 5f0, -0.6940f0, 0.5f0
    sd = Dict(:htdbh_p2 => [p2], :htdbh_p3 => [p3], :htdbh_p4 => [p4], :htdbh_db => [db])
    upstream(hm) = FVSjl.fexp((FVSjl.flog((FVSjl.flog(hm) - FVSjl.flog(p2)) / (-1f0 * p3)) * 1f0) / p4)
    clamped = upstream(0.9999f0 * p2)
    # inside the band [0.9999*P2, P2): upstream value, not the clamp
    h = 4.5f0 + 0.99995f0 * p2
    @test 0.9999f0 * p2 < h - 4.5f0 < p2
    @test FVSjl._htdbh_dbh(sd, 1, h) == upstream(h - 4.5f0)
    @test FVSjl._htdbh_dbh(sd, 1, h) != clamped
    # at/above the asymptote (upstream SIGFPE): the crash-guard clamp
    @test FVSjl._htdbh_dbh(sd, 1, 4.5f0 + p2) == clamped
    @test FVSjl._htdbh_dbh(sd, 1, 4.5f0 + 1.2f0 * p2) == clamped
    # below the band: unchanged
    h2 = 4.5f0 + 0.9f0 * p2
    @test FVSjl._htdbh_dbh(sd, 1, h2) == upstream(h2 - 4.5f0)
end
