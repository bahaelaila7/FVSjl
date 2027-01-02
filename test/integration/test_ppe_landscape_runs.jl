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
    # p10 = p7 with a scale on NEIGHBOR, a border given twice and events with two alternatives: parts of a stand share its borders, and a part
    # that repeats its cycle must still find SELECTED defined up to the event that made it
    # p11 = p4 (hierarchy) with INTERACT; p12 a part of a stand is cut every cycle until there is no room for more parts; its policy reads a variable
    # of the stands inside an expression; p13 a policy variable that some stands do not have (FVS21); p14 the stands define their
    # variables in different orders; s21 undated cards with PARMS in a split stand
    # p9 a target of the landscape's own averages (AVBTPA, AVBBA, TOTALWT, MSPERIOD); m1-m3 three equal stands: m1 a clear cut of all, m2 the
    # order of a tie and a split stand, m2 and m3 a credit that depends on SELECTED, m3 activities with AGPLABEL
    # q2 output selection and grouping, labels and weights; q3 replications, automatic ids; q4 templates; q5 INTERACT, CYCLEAT
    # q8 PAUSE; q8b RESTORE of that run; q10 events with branches in both phases
    # s1-s11 a part of a split stand finds its activities by the pointers of the part before it (src/engine/ppe_dates.jl): s1 THIN, COMPUTE and multiplier
    # cards; s2 groups with several activities and delays; s3 an empty first group; s4 PARMS, SETSITE, YARDLOSS, FERTILIZ, TOPKILL, cycle numbers; s5 NATURAL,
    # one of them done twice; s6 two splits and a later event that puts the pointers right; s7 an event in the second phase; s8 a split in the last cycle;
    # s9 an event of the next cycle puts the pointers right before that cycle's activities are done; s10 two values of a COMPUTE variable; s11 undated cards;
    # s12-s14 dates that are no cycle numbers (41, 60, 100), and runs that start in year 10, where a date up to 40 may be either; s15 from year 1 in steps of 2
    # s22, s23: PLANT and RESETAGE cards found a cycle early; the planting delay and the new age count from the card's date
    # t2 WSBWALL; t3 OPEN, ADDFILE
    # t4, t5 CRNMULT: crown.f's multiplier, limits and flag are the same storage for all stands, which take turns (t5 with a policy)
    for c in ("p1", "p2", "p3", "p4", "p6", "p7", "p8", "p9", "p10", "p11", "p12", "p13", "p14", "m1", "m2", "m3", "q2", "q3", "q4", "q5", "q8", "q8b", "q9", "q10", "s1", "s2", "s3", "s4", "s5", "s6", "s7", "s8", "s9", "s10", "s11", "s12", "s13", "s14", "s15", "s21", "s22", "s23", "t2", "t3", "t4", "t5")
        a, b = ppe_land_pair(c)
        @test length(a) == length(b)
        @test ppe_land_diff(a, b) == []
    end
    # the example that users see: three stands, one harvest target
    x = joinpath(pkgdir(FVSjl), "examples", "landscape_harvest", "landscape")
    a, b = ppe_land_pair("example_harvest"; key = x * ".key", tre = x * ".tre")
    @test length(a) == length(b)
    @test ppe_land_diff(a, b) == []
    # p5: the weight of a branch by an expression. FVS keeps the expression of the stand before (IEVACT(,6) is never reset, evtact.f) and gives a
    # weight of 200 where none was given; the reference has that corrected (docs/FVS_SOURCE_BUGS.md)
    a, b = ppe_land_pair("p5")
    @test length(a) == length(b)
    @test ppe_land_diff(a, b) == []
    # q1: a policy on volumes: the numbers that come from volumes differ, the order of the report does not
    a, b = ppe_land_pair("q1")
    @test length(a) == length(b)
    vol(x) = [occursin(r"CUFT|BDFT", l) ? "" : occursin(r"^ {8,12}\d0 ", l) ? join(split(l)[3:end], ' ') : l for l in x]      # sample trees: the label is a volume class
    @test ppe_words.(vol(a)) == ppe_words.(vol(b))
    # q11: YIELDS and STNDTABS with everything switched off (PPE08) and with one kind of output at a time; SELISN with one number, two, and only the
    # second; the files of COPYSUM, COPYCOMP and LABWTS. Volumes, and the volume class of the sample trees, differ
    a, b = ppe_land_pair("q11")
    @test length(a) == length(b)
    @test ppe_words.(vol(a)) == ppe_words.(vol(b))
    @test filter(l -> occursin(r"PPE\d\d|FVS\d\d|SELISN|INTERNAL STAND", l), a) == filter(l -> occursin(r"PPE\d\d|FVS\d\d|SELISN|INTERNAL STAND", l), b)
    rec(p, keep) = [split(l)[keep] for l in readlines(p) if !startswith(l, "-999")]
    dq = PPE_LAND.dir["q11"]; ref(u) = joinpath(PPE_LAND.fix, "q11.u$u")
    k = [1:3; 7; 11:14; 17:19]; x = rec(ref(22), k)
    @test length(x) == 5 && rec(joinpath(dq, "f22"), k) == x
    x = rec(ref(21), [1:8; 12; 16:21; 25:26])                             # 26 numbers then, 28 now
    @test length(x) == 25 && rec(joinpath(dq, "f21"), [1:8; 13; 18:23; 27:28]) == x
    @test length(readlines(ref(23))) == 20 && split.(readlines(joinpath(dq, "f23"))) == split.(readlines(ref(23)))
    # p12: the order of the tree lists: a list is written when its cycle ends, before the stand is split
    x = [join(split(l)[[2:5; 12; 14]], ' ') for l in eachline(joinpath(PPE_LAND.dir["p12"], "e.trl")) if startswith(l, "-999")]
    @test length(x) == 82 && x == readlines(joinpath(PPE_LAND.fix, "p12.lists"))
    # q12: a template with a fire, for stands with and without fire cards (the fire is in the last cycle: FVS has changed its numbers since)
    a, b = ppe_land_pair("q12"); fl(x) = filter(l -> occursin(r"^ACT |^ROW (19|200|201)|^ROW 2020 90 ", l), x)
    @test length(fl(a)) == 58 && fl(a) == fl(b)
    fr(x) = [split(l)[[1:8; 10; 13]] for l in x if occursin(r"^2020 .*  SURFACE  ", l)]
    @test length(fr(a)) == 2 && fr(a) == fr(b)
    # t1: SYSTEM, CVOUTPUT, ENDFILE, CLOSE, PPSINIT and the NO... cards. FVS has changed crown widths since 2014 (today's program gives
    # FVSjl's cover, areas and volumes for this stand), so the cover table's numbers are left out
    a, b = ppe_land_pair("t1")
    cov(x) = [startswith(l, "ROW ") && length(split(l)) == 8 ? join(split(l)[[1:4; 6:8]], ' ') : replace(l, "CLOSURE" => "COVER", r" +" => " ")
              for l in x if !occursin(r"^ +(COVER|AREA|VOLUME) +\d", l)]
    @test length(a) == length(b) && cov(a) == cov(b)
    # CVNOHEAD's records with the inventory weight of the stand at the end (PPISN); without cover and crown areas
    nh(p) = [l[1:85] * l[91:107] * l[126:end] for l in readlines(p)]
    @test nh(joinpath(PPE_LAND.dir["t1"], "f31")) == nh(joinpath(PPE_LAND.fix, "t1.f31"))
end

@testset "PPE: CHEAPO and CALBSTAT, a file for all stands" begin
    # c1: p1's stands with both cards. Each class line carries the stand's internal number, the activities are left out (oplist.f), and the stands take
    # turns. The three volume columns and the revision date are left out: volumes have changed since 2014.
    a, b = ppe_land_pair("c1")
    @test ppe_land_diff(a, b) == [] && length(a) == length(b)
    f(l) = occursin(r"^\d{4} +\d+ +\d+ +\d+ +\d+ +\d+ ", l) ? l[1:13] * l[36:end] : replace(l, r"\d\d-\d\d-\d{4} \d\d:\d\d:\d\d" => "#", r"11/20/13  |20\d{6}  " => "#", r"11/20/13$|20\d{6}$" => "#")
    x, y = (f.(rstrip.(readlines(p))) for p in (joinpath(PPE_LAND.fix, "c1.f13"), joinpath(PPE_LAND.dir["c1"], "f13")))
    @test length(x) == 440 && count(startswith("-999"), x) == 12 && [(i, p, q) for (i, (p, q)) in enumerate(zip(x, y)) if p != q] == [] && length(x) == length(y)
    # c2: the same on unit 17, the regeneration report, with OUTPUT 1: ESOUT copies it into the main report at the end of the run
    g(l) = replace(f(l), r"^(ROW \d{4} +\d+ +\d+) +\d+ +\d+ +\d+( .* STAND\d)" => s"\1\2")
    x, y = map(v -> g.(v), ppe_land_pair("c2"))
    @test length(x) == length(y) && count(startswith("-999"), x) == 12 && [(i, p, q) for (i, (p, q)) in enumerate(zip(x, y)) if p != q] == []
end

@testset "PPE: FVS's own example ECPP.KEY" begin
    # x: ADDSTAND, PROJECT, YIELDS; a thinned stand, a shelterwood and a planted stand. The planted stand is today's program's for all 15
    # cycles; that program moved by about 1% from 2014 after the fourth cycle, and the composites follow.
    f(x, k) = filter(l -> startswith(l, k), x)
    a, b = ppe_land_pair("x")
    @test length(f(b, "ACT ")) > 30 && f(a, "ACT ") == f(b, "ACT ")
    for k in ("ROW ", "CMP"), (x, y) in zip(f(a, k), f(b, k))
        x == y && continue
        p, q = split(x), split(y)
        @test length(p) == length(q) && parse(Int, p[2]) >= 2030
        @test all(((u, v),) -> u == v || abs(parse(Float64, u) - parse(Float64, v)) <= 4, zip(p, q))
    end
    @test length(f(a, "ROW ")) == length(f(b, "ROW ")) && length(f(a, "CMP")) == length(f(b, "CMP"))
    @test count(f(a, "ROW ") .!= f(b, "ROW ")) <= 12
end

@testset "PPE external selection (fire potential to a program, choice and activities back)" begin
    # q6: a program gives the priorities; q7: another one also sends activities back, among them a fire in 2005, whose mortality FVS has
    # changed since 2014: the stands with it are compared up to there
    f(x) = filter(l -> startswith(l, "ROW ") || startswith(l, "CMP") || startswith(l, "ACT "), x)
    a, b = ppe_land_pair("q6")
    @test length(f(a)) == 51 && f(a) == f(b)
    a, b = ppe_land_pair("q7")
    late(l) = occursin(r"^(ROW|CMP) 20[123]0", l)
    @test f(a)[.!late.(f(a))] == f(b)[.!late.(f(b))]
    @test count(f(a) .!= f(b)) == 12 && all(((x, y),) -> x == y || late(x), zip(f(a), f(b)))
    d = PPE_LAND.dir["q7"]; g = PPE_LAND.fix
    @test read(joinpath(d, "PPE_MoreActivities.txt"), String) == read(joinpath(g, "q7.PPE_MoreActivities.txt"), String)
    for i in 0:3
        @test read(joinpath(d, "act_$i.txt"), String) == read(joinpath(g, "q7.act_$i.txt"), String)
        # PPE_FFESelData.txt: the same stands, years and selection codes in the same order
        x, y = (split.(readlines(p), ',') for p in (joinpath(d, "sel_$i.txt"), joinpath(g, "q7.sel_$i.txt")))
        @test length(x) == length(y) && all(((p, q),) -> length(p) == length(q) && strip.(p[1:3]) == strip.(q[1:3]), zip(x, y))
        # Before the first choice the stands are equal too: top height, basal area and volume killed, habitat, forest type, trees removed,
        # fire flags are equal; the fuel loads differ by at most 5 %, crown base by 1 ft, cover by 3 %, bulk density by 12 % (the fire model
        # changed after 2014; today's program gives FVSjl's values for STAND1). Fuel models and weights changed and are not compared.
        i == 0 || continue
        v(l) = parse.(Float64, l)
        for (p, q) in zip(x[2:end], y[2:end])
            @test v(p[[7:9; 22:26]]) == v(q[[7:9; 22:26]])
            @test all(isapprox.(v(p[18:21]), v(q[18:21]); rtol = 0.05, atol = 0.011))
            @test abs(v(p[4:4])[1] - v(q[4:4])[1]) <= 1 && isapprox(v(p[5:5])[1], v(q[5:5])[1]; rtol = 0.12) && abs(v(p[6:6])[1] - v(q[6:6])[1]) <= 3
        end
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
    @test length(f(a)) == length(f(b))
    d = [(split(x), split(y)) for (x, y) in zip(f(a), f(b)) if x != y]           # one row: 57 trees cut where FVSjl has 56 (fire mortality)
    @test length(d) == 1 && findall(d[1][1] .!= d[1][2]) == [10]
    ys(x) = [split(l)[1] for l in x if occursin(r"^\d{4} +\d+\.\d\d +\d+\.\d ", l)]                 # the years of the fuels report, stand by stand
    @test length(ys(a)) == 11 && ys(a) == ys(b)
    # litter, which the fuels take over from the crowns after each branch (ppe_again!: 4.94 and 0.00 without it); FVS changed the rest since
    lit(x) = [parse(Float64, split(l)[2]) for l in x if occursin(r"^\d{4} +\d+\.\d\d +\d+\.\d ", l)]
    @test all(abs.(lit(a) .- lit(b)) .<= 0.021)
end

@testset "PPE: a stand that splits while activities of the extensions are still to come" begin
    # s16-s20 are s1's stands with cards of mistletoe and COVER, of fire, of ECON, of root disease and of climate. The part for the label EAST has no group of its
    # own and finds its activities a cycle early, by the pointers of the part before it. The activity summaries say what was done and when.
    act(x) = filter(l -> occursin(r"^ACT .* (DONE IN|NOT DONE|DELETED OR) ", l), x); rows(x) = filter(l -> (startswith(l, "ROW ") && length(split(l)) < 17) || startswith(l, "CMP"), x)
    # s16: the cover card's format (F8.2 in 2014) and, in the mistletoe table, the volumes and the basal area of infected and dead trees differ, nothing
    # else (today's program gives FVSjl's numbers for this stand without the split). The parts share the mistletoe tables: their rows come in the order
    # in which the cycles were completed (ppe_row_end!).
    a, b = ppe_land_pair("s16"); d = ppe_land_diff(a, b)
    @test length(a) == length(b) && length(act(a)) == 71 && act(a) == act(b)
    mis((_, x, y)) = (p = split(x); q = split(y); length(p) == length(q) == 18 && p[[1:5; 7; 10; 13; 15; 17:18]] == q[[1:5; 7; 10; 13; 15; 17:18]])
    @test length(d) == 16 && count(mis, d) == 10 && all(x -> mis(x) || strip(x[2]) == "0.40" && strip(x[3]) == "0.4000", d)
    # s17: a fire of 2020 burns the third part in 2010. FVS has changed the fire model's numbers since.
    a, b = ppe_land_pair("s17")
    @test length(act(a)) == 56 && act(a) == act(b)
    @test length(rows(a)) == 27 && rows(a) == rows(b)
    burn(x) = [(f = split(l); (f[1], f[10], f[13])) for l in x if occursin(r"^\d{4} .*  SURFACE  ", l)]     # year, slope, fire type
    @test length(burn(a)) == 3 && burn(a) == burn(b)
    pot(x) = [split(l)[1] for l in x if occursin(r"^\d{4} +-?\d+\.\d +-?\d+\.\d +-?\d+ +-?\d+ [SPCN] +[SPCN] ", l)]
    @test length(pot(a)) == 10 && pot(a) == pot(b)
    # s18: MECHPREP and BURNPREP are looked up by their dates and keep them; PRETEND is found early but keeps its card's date (act_card_date).
    # The program of 2014 saves ECON's cards by stand but not its state (ecnput.f), so PRETEND of stand A stops the cuts of stand B, too: the
    # activities of stand B, the last eleven, are not compared (docs/design/PPE_PORT.md).
    a, b = ppe_land_pair("s18"); k = findlast(startswith("ACT BASE THINBBA 1991"), act(a))
    @test length(act(a)) == 55 && k == 45 && act(a)[1:k+5] == act(b)[1:k+5]
    @test count(startswith("ACT ECON PRETEND 2010 DONE IN 2010"), act(b)) == 3 && count(startswith("ACT ESTB BURNPREP 2020 NOT DONE"), act(b)) == 3
    # s19: the layout of the root disease model's reports has changed since 2014. In the part without a group of its own the program of 2014 lists the bark
    # beetles of 2020 behind the thinning of that year: the fault of OPCOPY's running number (docs/patches/opcopy_running_number.patch; the corrected
    # program of today has FVSjl's order for this part as a stand of its own).
    a, b = ppe_land_pair("s19"); x = act(a); k = findfirst(i -> x[i] != act(b)[i], eachindex(x))
    @test length(x) == 86 && k == 69 && startswith(x[k], "ACT BASE THINBBA 2020 DONE IN 2020 90.0") && startswith(x[k+1], "ACT RDIS BBTYPE4 2020 NOT DONE")
    x[k:k+1] = x[k+1:-1:k]
    @test x == act(b)
    @test length(rows(a)) == 27 && rows(a) == rows(b)
    # s20: climate cards. The program of 2014 has one climate state for all stands (it never calls CLPUT and CLGET), so the stands grow differently;
    # both stands have climate data, or the last one read would switch the model off for all. When each card was carried out is the same.
    a, b = ppe_land_pair("s20"); cl(x) = filter(startswith("ACT CLIM"), act(x))
    @test length(cl(a)) == 9 && cl(a) == cl(b) && count(l -> occursin(r"2010 DONE IN 2000|2020 DONE IN 2010", l), cl(b)) == 2
end

@testset "PPE density of the neighbours in the variants that had it" begin
    # PPDGF and PPREGT change the growth in KT, SO, IE, BM and CI (nowhere else). Half-acre hexagons, one policy that leaves stands of very
    # different height: without NBDENEFF 26 to 138 lines of these reports are other. The program of 2014 prints the Reineke index
    # where FVS now prints Zeide's, so the two index columns are left out; the volumes of the mistletoe table are too, and its dead basal area (3 and 4 in one row of BM, all else equal).
    num(l) = (f = split(l); length(f) == 16 ? join(f[[1:5; 7:11; 13:16]], ' ') : length(f) == 18 ? join(f[[1:5; 7:8; 10; 13; 15; 17:18]], ' ') : l)
    for (v, tre) in (("KT", "ktpp.tre"), ("SO", "sopp.tre"), ("IE", "iepp.tre"), ("BM", "bmpp.tre"))
        a, b = ppe_land_pair("v_$(lowercase(v))_n"; variant = variant_from_code(v), tre = tre)
        f(x) = [num(l) for l in x if startswith(l, "ROW 2")]
        @test length(f(a)) >= 20 && f(a) == f(b)
        g(x) = [l for l in x if occursin(r"  YES   |SELECTED RESOURCE", l)]
        @test !isempty(g(a)) && g(a) == g(b)
    end
end

@testset "PPE alternatives in the first cycle keep the growth measurement period" begin
    # Cycles of 5 years, measurement of 10: a copy of the stand made in the first cycle must not take the 5 years for it (D22, ppbase/ppevmi.f:260;
    # reference with docs/patches/ppevmi_growth_period.patch). The variant and the columns are those of the test above.
    num(l) = (w = split(l); length(w) == 16 ? join(w[[1:5; 7:11; 13:16]], ' ') : length(w) == 18 ? join(w[[1:5; 7:8; 10; 13; 15; 17:18]], ' ') : l)
    a, b = ppe_land_pair("v_bm_alt"; variant = variant_from_code("BM"), tre = "bmpp.tre")
    f(x) = [num(l) for l in x if startswith(l, "ROW ")]
    @test length(f(b)) >= 20 && f(a) == f(b)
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

@testset "PPE: the landscape averages a policy reads, against the stands' own tables" begin
    # PTSTV1(1:8) (hvaloc.f:212-223) of the last master cycle, 2020: weighted means of the stands' summary lines (whole numbers, so within 0.5).
    # The volumes differ from those of 2014, so there is no reference report for a target made of them.
    P = FVSjl.run_landscape(joinpath(PPE_LAND.dir["p1"], "e.key"); variant = EastCascades()).run
    w = [FVSjl.ppweig(P, i) for i in eachindex(P.st)]; rows = [Dict(r.year => r for r in FVSjl._mrep(t.s).sumrows) for t in P.st]
    m(f, y) = sum(w[i] * f(rows[i][y]) for i in eachindex(w)) / sum(w)
    @test P.miy[P.mncyc] == 2020 && P.ptstv1[8] ≈ sum(w)
    for (k, f, y) in ((1, r -> r.tpa, 2020), (2, r -> r.cuft, 2020), (3, r -> r.mcuft, 2020), (4, r -> r.bdft, 2020), (5, r -> r.ba, 2020),
                      (6, r -> r.accretion, 2010), (7, r -> r.mortality, 2010))
        @test abs(P.ptstv1[k] - m(f, y)) <= 0.51 && P.ptstv1[k] > 0
    end
end
