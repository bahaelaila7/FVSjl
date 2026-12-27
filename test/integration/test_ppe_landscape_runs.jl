# Landscape runs (run_landscape) against the reports of the reference programs, line by line.
#
# test/fixtures/ppe/land: <case>.key, and <case>.ref = the report that the landscape program of 2014 writes for it (make_goldens.py).
# The stands grow alike in both, but FVS has changed since 2014 in things that are not part of PPE; `ppe_norm` takes them out of both reports:
# version headings, volume equations and volumes, the wording of the SDI lines, the KEYDMP format. What is still different is listed per case.
using Test, FVSjl
isdefined(@__MODULE__, :PPE_LAND) || include(joinpath(@__DIR__, "..", "ppe_land_tools.jl"))

@testset "PPE landscape runs, East Cascades" begin
    # same report
    # p1-p4 multistand policies: exact and inexact targets, two policies on overlapping sets, hierarchy, alternatives by label
    # p6 GP lists; p7 MXCLRCUT, DEFCCUT, AREALOCS, NEIGHBOR; p8 RDACCESS, CMUNIT, NBDENEFF, management ids
    # q2 output selection and grouping, labels and weights; q3 replications, automatic ids; q4 templates; q5 INTERACT, CYCLEAT
    # q8 PAUSE; q8b RESTORE of that run; q10 events with branches in both phases
    # t1 SYSTEM, CVOUTPUT, ENDFILE, CLOSE, PPSINIT and the NO... cards; t2 WSBWALL; t3 OPEN, ADDFILE
    for c in ("p1", "p2", "p3", "p4", "p6", "p7", "p8", "q2", "q3", "q4", "q5", "q8", "q8b", "q9", "q10", "t2", "t3")
        a, b = ppe_land_pair(c)
        @test length(a) == length(b)
        @test ppe_land_diff(a, b) == []
    end
    # p5: the weight of a branch by an expression. FVS keeps the expression of the stand before (IEVACT(,6) is never reset, evtact.f), so
    # weights of 200 appear where none was given (docs/FVS_SOURCE_BUGS.md).
    a, b = ppe_land_pair("p5")
    @test length(a) == length(b)
    d = ppe_land_diff(a, b)
    @test length(d) == PPE_P5_LINES && all(x -> occursin("200", x[2]) || occursin(r"E[+-]\d\d", x[2]), d)
    # q1: a policy on volumes: the numbers that come from volumes differ, the order of the report does not
    a, b = ppe_land_pair("q1")
    @test length(a) == length(b)
    @test ppe_words.(a) == ppe_words.(b)
end

@testset "PPE external selection (fire potential to a program, choice and activities back)" begin
    for c in ("q6", "q7")
        a, b = ppe_land_pair(c)
        f(x) = filter(l -> startswith(l, "ROW ") || startswith(l, "CMP") || occursin("MULTISTAND", l) || occursin("SELECTED", l) || startswith(l, "ACT "), x)
        @test !isempty(f(a)) && f(a) == f(b)
    end
    d = PPE_LAND.dir["q7"]; g = PPE_LAND.fix
    @test read(joinpath(d, "PPE_MoreActivities.txt"), String) == read(joinpath(g, "q7.PPE_MoreActivities.txt"), String)
    for i in 0:3
        @test read(joinpath(d, "act_$i.txt"), String) == read(joinpath(g, "q7.act_$i.txt"), String)
        # PPE_FFESelData.txt: the fire model of 2014 has other crown fuels and loads; same rows, numbers within 12 %
        x, y = (split.(readlines(p), ',') for p in (joinpath(d, "sel_$i.txt"), joinpath(g, "q7.sel_$i.txt")))
        @test length(x) == length(y) && all(((p, q),) -> length(p) == length(q) && strip.(p[1:3]) == strip.(q[1:3]), zip(x, y))
        @test all(((p, q),) -> all(((u, v),) -> (m = tryparse(Float64, u); n = tryparse(Float64, v);
                                                  m === nothing ? strip(u) == strip(v) : abs(m - n) <= max(1.0, 0.12abs(n))), zip(p, q)), zip(x, y))
    end
end

@testset "PPE: stands that events split, with root disease and with fire" begin
    # r1, r2: branches of phase 1 and phase 2; a new stand goes through RDMN2, RDTRP and FMSDIT a second time (grincr.f:206-215, 400)
    a, b = ppe_land_pair("r1")
    f(x) = filter(l -> startswith(l, "ROW ") || startswith(l, "CMP"), x)
    @test f(a) == f(b)
    # RDPR's table without its year (2014 took it from the root disease step counter) and without the two volume columns
    pr(x) = [(t = split(l[findfirst("   A   3 ", l)[1]:end]); join(t[[1:7; 9:11; 13:end]], ' ')) for l in x if occursin(r"^ *-?\d+ +-?\d+ +A   3 ", l)]
    @test length(pr(a)) == 12 && pr(a) == pr(b)
    det(x) = [l for l in x if occursin(r"^ +(DF|GF|ES|LP|AF|WL|PP|WP) +\d+\.\d ", l)]
    @test !isempty(det(a)) && det(a) == det(b)
    a, b = ppe_land_pair("r2")
    @test f(a) == f(b)
    ys(x) = [split(l)[1] for l in x if occursin(r"^\d{4} +\d+\.\d\d +\d+\.\d ", l)]                 # the years of the fuels report, stand by stand
    @test length(ys(a)) == 11 && ys(a) == ys(b)
end

@testset "PPE density of the neighbours in the variants that had it" begin
    # PPDGF and PPREGT change the growth in KT, SO, IE, BM and CI (nowhere else). Half-acre hexagons, one policy that leaves stands of very
    # different height: without NBDENEFF 26 to 138 lines of these reports are other. The program of 2014 prints the Reineke index
    # where FVS now prints Zeide's, so the two index columns are left out; the volume columns of the composites are too.
    num(l) = (f = split(l); length(f) == 16 ? join(f[[1:5; 7:11; 13:16]], ' ') : length(f) == 19 ? join(f[[1:5; 7:8; 10:11]], ' ') : l)
    for (v, tre) in (("KT", "ktpp.tre"), ("SO", "sopp.tre"), ("IE", "iepp.tre"), ("BM", "bmpp.tre"))
        a, b = ppe_land_pair("v_$(lowercase(v))_n"; variant = variant_from_code(v), tre = tre)
        f(x) = [num(l) for l in x if startswith(l, "ROW 2")]
        @test length(f(a)) >= 20 && f(a) == f(b)
        g(x) = [l for l in x if occursin(r"  YES   |SELECTED RESOURCE", l)]
        @test !isempty(g(a)) && g(a) == g(b)
    end
end

@testset "PPDGF and PPREGT of CI, call by call" begin
    # CI stands grow differently now than in 2014 (other mortality), so its two routines are compared alone: the calls the program of 2014 made
    s = StandState(CentralIdaho()); h(x) = reinterpret(Float32, parse(UInt32, x; base = 16)); t = s.trees; t.n = 1
    n = [0, 0]
    for l in eachline(joinpath(PPE_LAND.fix, "ci_neighbours.txt"))
        f = split(l)
        if f[1] == "D"
            d, pct, pba, ba, rd, x, pb, pc = h.(f[3:10])
            t.species[1] = parse(Int, f[2]); t.dbh[1] = d; t.crown_ratio[1] = pct; t.plot_id[1] = 1
            s.density.point_ba = Float32[pba]; s.plot.basal_area = ba; s.plot.relative_density = rd; s.control.ev_x.ppe_dens = (pb, pc)
            @test FVSjl.ppe_dds(s, s.variant)[1] == x; n[1] += 1
        elseif f[1] == "R"
            bao, balo, brht, bsba, bbal, pb, x = h.(f[2:8]); s.control.ev_x.ppe_dens = (pb, 0f0)
            @test FVSjl.ppe_regt_ci(s, bao, balo, brht, bsba, bbal) == x; n[2] += 1
        end
    end
    @test n == [160, 11]
end
