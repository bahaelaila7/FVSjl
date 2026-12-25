# =============================================================================
# PPE mode-2 LIVE interstand-beetle coupling — the master-cycle LOCKSTEP BARRIER.
#
# ppe_run_landscape_live! (src/engine/ppe_landscape.jl) steps N stands in lockstep:
# every member is projected by the ordinary per-stand engine (each_stand → setup_growth!
# → write_sum_file → grow_cycle!) but PAUSES at the WWPB seam (simulate.jl, post-MORTS/
# pre-GRADD, un-tripled) via the `wwpb_barrier` hook. When all stands reach that seam for
# a master cycle, ONE landscape bmdrv_multi! dispersal runs across the placed neighbors
# (SPLALO geometry), and each stand's beetle kill is handed back (bmkill! → WK2 → t.tpa)
# before it resumes. The barrier is a cooperative Julia-Task + Channel rendezvous; the
# BMRANN RNG is advanced ONLY inside the coordinator (bmdrv_multi!/bmistd!) in fixed stand
# order, so the run is deterministic. `wwpb_barrier === nothing` on ordinary runs keeps the
# single-stand path byte-identical (guard test_multicycle stays 339/11).
#
# The dispersal KERNELS (bmsdit!/bmdrv_multi!/bmatct_multi!/bmkill!) are ALREADY bit-exact
# vs pristine Fortran (test_wwpb_bmatct_multi.jl). This suite proves the NEW ORCHESTRATION
# PLUMBING (the lockstep barrier + state extraction at the seam + kill handback) adds ZERO
# divergence, oracle-free but rigorously:
#
#   (A) EQUIVALENCE — the LIVE in-flight-coupled run == a PREMADE-decisions run bit-exact:
#       * ppe_standalone_decisions recomputes every per-cycle dispersal decision OUTSIDE the
#         engine, feeding the ALREADY-VALIDATED standalone bmdrv_multi! cascade the exact
#         per-cycle barrier treelists the LIVE run recorded → bit-exact to the LIVE kills.
#       * ppe_landscape_replay re-projects each stand INDEPENDENTLY (no Tasks, no channel, no
#         coupling) injecting those fixed decisions at the seam → byte-identical .sum to LIVE.
#       Two paths, differing in MECHANISM (in-flight lockstep vs pre-computed injection),
#       sharing the bit-exact kernels ⇒ equality proves the barrier/extraction/handback.
#   (B) COLLAPSE — MXSTND=1 live-coupled == the single-stand DISPERSE path (run_keyfile /
#       wwpb_apply!) BYTE-IDENTICAL (bmdrv_multi! degenerates to bmatct_single!).
#   (C) USE-CASE — an outbreak seeded in ONE stand disperses to its adjacent neighbor over
#       master cycles (neighbor beetle mortality > 0, and > the neighbor projected in
#       isolation; monotone with the seed), while a stand beyond the dispersal radius is
#       unaffected (zero beetle mortality, identical to isolation).
# =============================================================================
using Test
using FVSjl
const F = FVSjl

@testset "PPE mode-2 LIVE interstand coupling (lockstep barrier)" begin
    V = F.variant_from_code("EM")
    tre = "/workspace/ForestVegetationSimulator/tests/FVSem/emt01.tre"
    @assert isfile(tre)
    dir = mktempdir()

    # a member keyfile; TREEDATA reads <stem>.tre, so give each member its own copy.
    mkkey(name, disperse) = begin
        cp(tre, joinpath(dir, "$name.tre"); force = true)
        p = joinpath(dir, "$name.key")
        open(p, "w") do io
            print(io, """
SCREEN
NOAUTOES
NOTRIPLE
STDIDENT
$name
DESIGN                                        11.0       1.0
STDINFO        112.0     260.0      60.0     315.0      30.0      54.0
INVYEAR       1990.0
NUMCYCLE         3.0
BMIN
DISPERSE$disperse
END
TREEFMT
(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,
T52,I2,T66,5I1,T54,7I1,T75,F3.0)
TREEDATA
ECHOSUM
PROCESS
STOP
""")
        end
        p
    end
    # DISPERSE start=1 dur=3 class=6; seeded stand tpa=40, neighbors tpa=0 (receive only).
    seeded = "         1.0       3.0       6.0      40.0"
    noseed = "         1.0       3.0       6.0       0.0"
    kA = mkkey("standA", seeded)   # outbreak seeded here
    kB = mkkey("standB", noseed)   # adjacent neighbor (500 m — within URMAX=15 mi)
    kC = mkkey("standC", noseed)   # far stand (40 km — beyond the dispersal radius)

    mk(k, x, tpa) = F.PPELiveMember(k; area = 100.0, xloc = x, yloc = 0.0,
                                    seed_class = 6, seed_tpa = tpa)
    members = [mk(kA, 0.0, 40.0), mk(kB, 500.0, 0.0), mk(kC, 40000.0, 0.0)]

    res = F.ppe_run_landscape_live!(members; variant = V, iyr1 = 1, iyr2 = 3)
    @test res.ncyc == 3
    @test length(res.sums) == 3
    @test all(!isempty, res.sums)

    hxv(v) = UInt32[reinterpret(UInt32, x) for x in v]        # Float32-exact comparison

    # ---- (A) EQUIVALENCE — standalone-decisions == in-flight kills (bit-exact) ----------
    sd = F.ppe_standalone_decisions(res; variant = V)
    @test all(length(sd[i]) == res.ncyc for i in 1:3)
    @test all(all(hxv(sd[i][c]) == hxv(res.kills[i][c]) for c in 1:res.ncyc) for i in 1:3)

    # ---- (A) EQUIVALENCE — independent replay of the fixed decisions == LIVE (byte-id) --
    rep = F.ppe_landscape_replay(members, sd; variant = V)
    @test rep == res.sums                                    # every stand's .sum byte-identical
    # and replay off the LIVE-recorded kills agrees too (the handback is the recorded WK2).
    @test F.ppe_landscape_replay(members, res.kills; variant = V) == res.sums

    # ---- (B) COLLAPSE — MXSTND=1 live == single-stand run_keyfile DISPERSE (byte-id) ----
    D = "01-01-2026"; Tm = "12:00:00"
    ref1 = F.with_disabled_insects(() -> F.run_keyfile(kA; variant = V, date = D, time = Tm))
    res1 = F.ppe_run_landscape_live!([mk(kA, 0.0, 40.0)]; variant = V, iyr1 = 1, iyr2 = 3,
                                     date = D, time = Tm)
    @test res1.sums[1] == ref1

    # ---- (C) USE-CASE — spread to the neighbor, none to the far stand -------------------
    # beetle-attributable mortality = the WK2 excess over the FVS density/background baseline.
    bexc(r, i) = sum(sum(max.(r.kills[i][c] .- r.fvsmort[i][c], 0f0)) for c in 1:r.ncyc)

    excA = bexc(res, 1); excB = bexc(res, 2); excC = bexc(res, 3)
    resB0 = F.ppe_run_landscape_live!([mk(kB, 0.0, 0.0)]; variant = V, iyr1 = 1, iyr2 = 3)
    excB_iso = bexc(resB0, 1)

    @test excA > 0f0                       # the seeded stand has an outbreak
    @test excB_iso == 0f0                  # the neighbor, in ISOLATION + unseeded, has no beetle kill
    @test excB > 0f0                       # ...but in the landscape it DOES — dispersed from A
    @test excB > excB_iso                  # the spread is the coupling (not a local artifact)
    @test excC == 0f0                      # the far stand (beyond URMAX) is UNAFFECTED

    # monotone: a stronger seed at A raises the neighbor's dispersed mortality.
    res2 = F.ppe_run_landscape_live!([mk(kA, 0.0, 80.0), mk(kB, 500.0, 0.0),
                                      mk(kC, 40000.0, 0.0)]; variant = V, iyr1 = 1, iyr2 = 3)
    @test bexc(res2, 2) > excB             # neighbor mortality grows with the seed
    @test bexc(res2, 3) == 0f0             # far stand still unaffected
end

# =============================================================================
# (D) PPE MASTER KEYFILE RUNNER (ppe_run_keyfile → ppe_run_landscape_live!(…; master)) END TO END vs the live
# FVSppbmp oracle (PPE + Blue Mountains + WWPB, test/fixtures/wwpb_ppin/build_fvsppbmp.sh). The BMPPIN options run
# with FVS defaults (OUTOFF=F, UFLOAT=1, DENS .002 …) through ALSTD1 (GPLOAD+BMSETP), BMSDIT at the end of
# GRINCR (post-TRIPLE on a tripling cycle), BMDRV and BMKILL before GRADD, the BM arrays persisting across master
# cycles. The .bml/.bmc files the run writes (yearly + per-cycle landscape/stand WWPB tables: BKP, RV, BA, TPA,
# volumes, kills, Ips slash, sanitation, salvage) must equal the oracle's byte for byte (goldens: make_goldens.py).
# d_land and d_out keep surviving trees into the third master cycle: there the Prognosis MORTS WK2 of cycle 2
# (before BMKILL) differs from the 2013 historical BM by <= 1e-6 relative (identical BMSDIT tree inputs through
# 2000, WK2 off on every record; the historical morts.f calls the old SDICAL(SDIMAX)) — a BM-version residual,
# not WWPB: their files are compared through the second master cycle.
# =============================================================================
const _PPE_DRV = joinpath(@__DIR__, "..", "fixtures", "wwpb_ppin", "drv")
function _ppe_master_run(case; edit = identity)
    d = mktempdir()
    for f in ("ppst.tre", "dmst.tre", "gfst.tre"); cp(joinpath(_PPE_DRV, f), joinpath(d, f)); end
    cp(joinpath(_PPE_DRV, "..", "lpst.tre"), joinpath(d, "lpst.tre"))
    write(joinpath(d, "$case.key"), edit(read(joinpath(_PPE_DRV, "$case.key"), String)))
    try
        r = F.ppe_run_keyfile(joinpath(d, "$case.key"); variant = F.variant_from_code("BM"), period = 10)
        svs = Dict(f => read(joinpath(d, f), String) for f in readdir(d) if startswith(f, "$(case)_"))
        return merge(r, (files = svs,))
    finally
        rm(d; recursive = true, force = true)
    end
end
_ppe_gold(case, ext) = (f = joinpath(_PPE_DRV, "$case.$ext"); isfile(f) ? read(f, String) : "")
_ppe_upto(txt, col, y) = join([l for l in split(txt, '\n') if (v = tryparse(Int, strip(rpad(l, col.stop)[col]))) === nothing || v < y], '\n')
# Per-stand summary rows: the oracle writes them only through COPYSUM + YIELDS after PROJECT (<case>.ysum, see
# make_goldens.py) in the historical .sum layout (3 volume columns; jl writes the current 4 + 4). Compared: year age
# TPA BA SDI CCF top-height QMD total-cuft | removed TPA, removed total cuft (OCVREM(7): CUTS + BMKILL's WWPB
# sanitation/salvage, ldsum.f:181) | after-treatment BA SDI CCF top-height QMD | period accretion mortality | forest
# type, size-stocking class. Not compared: merch cuft / board feet / MAI (the historical BM volume library).
const _YS_OR = [1:9; 12; 13; 16:23; 25:26]
const _YS_JL = [1:9; 13; 14; 18:25; 27:28]
_ys_rows(txt, idx, y = typemax(Int)) = [split(l)[idx] for l in split(txt, '\n')
                                        if !isempty(strip(l)) && !startswith(l, "-999") && parse(Int, split(l)[1]) < y]
# SVS pictures: every field but the four crown diameters (the historical BM crown-width equation: 4.0 ft where the
# current FVSbm_g16 single-stand run of the same stand draws 5.0, as jl does)
_svs_cmp(t) = [occursin(r"^[A-Z][A-Z0-9] ", l) ? (f = split(l); f[[11, 13, 15, 17]] .= "_"; join(f, ' ')) : l
               for l in split(t, '\n')]

@testset "PPE master keyfile runner (BMPPIN WWPB) end to end vs FVSppbmp" begin
    cases = sort([splitext(f)[1] for f in readdir(_PPE_DRV) if endswith(f, ".key")])
    @test length(cases) >= 22
    for case in cases
        res = _ppe_master_run(case)
        gb = _ppe_gold(case, "bml"); gc = _ppe_gold(case, "bmc")
        ys = _ppe_gold(case, "ysum"); ylim = case in ("d_land", "d_out") ? 2010 : typemax(Int)
        jy = _ys_rows(join(res.sums), _YS_JL, ylim); oy = _ys_rows(ys, _YS_OR, ylim)
        jy == oy || @info "PPE master runner per-stand .sum mismatch" case
        @test length(jy) == length(oy) >= 2 * 2
        @test jy == oy
        gsv = sort([f for f in readdir(_PPE_DRV) if startswith(f, "$(case)_")])   # SVS case d_svs
        @test sort(collect(keys(res.files))) == gsv
        for f in gsv
            a = _svs_cmp(res.files[f]); b = _svs_cmp(read(joinpath(_PPE_DRV, f), String))
            a == b || @info "PPE SVS picture mismatch" case f findfirst(i -> a[i] != b[i], 1:min(length(a), length(b)))
            @test a == b
        end
        if case in ("d_land", "d_out")                       # BM-version MORTS residual from the third cycle
            @test _ppe_upto(res.bml, 2:5, 2010) == _ppe_upto(gb, 2:5, 2010)
            @test _ppe_upto(res.bmc, 7:10, 2010) == _ppe_upto(gc, 7:10, 2010)
            @test res.bml != gb || res.bmc != gc             # (flips when the residual is resolved: tighten then)
        else
            res.bml == gb && res.bmc == gc || @info "PPE master runner E2E mismatch" case
            @test res.bml == gb
            @test res.bmc == gc
        end
    end
    # OCVREM(7): the WWPB sanitation volume reaches the removed-cuft column (d_year: 2514 / 2512 in 1990, no tree cut)
    res = _ppe_master_run("d_year")
    @test [split(l)[14] for l in split(join(res.sums), '\n') if startswith(l, "1990")] == ["2514", "2512"]
    @test res.cvrem[1][1] !== nothing && res.cvrem[1][1][1] > 0f0
    # SVS under PPE (d_svs = d_year + SVS in both stands): the six pictures (inventory, then the "Beginning of cycle"
    # ones of 2000 and 2010, in PPE stand order) and the index; status 90 = BMKILL's SVMORT(2, BTKL) snags, and
    # STAND2's snag slots past STAND1's leftovers (tree# 486..970) = the PPE stand swap of the SVS commons
    sv = _ppe_master_run("d_svs")
    @test length(sv.files) == 8              # 6 pictures + index + ground file, compared in the case loop above
    s90 = [split(l)[1] for l in split(sv.files["d_svs_004.svs"], '\n') if occursin(r"^[A-Z][A-Z0-9] +\d+ 90 ", l)]
    @test length(s90) == 342
    @test count(==("GF"), s90) == 1         # a non-host WWPB snag: STAND1's stale BTKL at a STAND2 grand-fir record
    @test maximum(parse(Int, split(l)[2]) for l in split(sv.files["d_svs_004.svs"], '\n') if occursin(r"^[A-Z][A-Z0-9] ", l)) == 970
    # the WWPB outbreak moves the FVS projection: the same landscape without DISPERSE (no dispersal run, BMSETP
    # leaves IBMYR1 = 0) writes no WWPB files and projects the stands differently (no beetle kill in WK2)
    ctl = _ppe_master_run("d_year"; edit = t -> replace(t, r"\nDISPERSE[^\n]*" => ""))
    @test isempty(ctl.bml) && isempty(ctl.bmc)
    @test ctl.sums != res.sums
    @test any(res.kills[i][c] != res.fvsmort[i][c] for i in 1:2 for c in 1:res.ncyc)
    @test all(ctl.kills[i][c] == ctl.fvsmort[i][c] for i in 1:2 for c in 1:ctl.ncyc)
end
