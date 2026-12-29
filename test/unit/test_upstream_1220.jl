# test_upstream_1220.jl — the December 2026 upstream reconcile (docs/archive/audit/UPSTREAM_RECONCILE_2026-12.md), checked against
# goldens from the NEW oracles (/workspace/.fvsup/oracles/FVS{v}_up: FVS 5fa2d247 + NVEL 3d9780d).
#   tiered/<v>/  tiered-fixture cases (same keys + stands.db as test/fixtures/tiered) with the new-oracle goldens;
#                compared cell for cell by the tiered harness (compare_case), no allowlist.
#   kw/          private keyfiles (+ .tre) and the new-oracle .sum (rows compared field for field).
#   nsvb_grid.txt  NSVB (NVBC) kernel grid: inputs + VOLINITNVB outputs (hex Float32) from a driver linked against
#                the new NVEL objects.
module Upstream1220Test
using FVSjl, Test
include(joinpath(@__DIR__, "..", "harness", "kwcov_ffe", "runner.jl"))   # run_kcase (+ tiered_runner: run_case, compare_case)

const _U_FX = joinpath(@__DIR__, "..", "fixtures", "upstream_1220")

function _u_tiered(v::AbstractString, stem::AbstractString)
    cn, r = rsplit(stem, '_'; limit = 2)
    fx = joinpath(_U_FX, "tiered", lowercase(v))
    txt, db, crashed, err = run_case(v, cn, r; fx = fx)
    crashed && return [Mismatch(v, cn, r, "CRASH", "", "", "", err)]
    return compare_case(v, cn, r, txt, db; fx = fx)
end

# (variant, stem, what it pins)
const _U_CASES = [
    ("BM", "1127619588290487_none",   "fvsvol.f tops not ×BRATIO (abe179c7); InvReference LocationCode (60c3adeb)"),
    ("PN", "1127550283290487_none",   "fvsvol.f tops (abe179c7), BLM forest 709"),
    ("PN", "22404062010497_none",     "pn/sitset.f:202 LP (sp 11) SCFMIND 6 on R6 forest 609 (abe179c7)"),
    ("CR", "3026069010690_none",      "profile.f TAPERMODEL DIB cap (NVEL 20261216); fvsvol.f tops"),
    ("CR", "3026069010690_salvage",   "FFE FMSVL2→NATCRS no-cut merch through SF_HS (carbon Aboveground_Merch_Live)"),
    ("CR", "5278473010690_none",      "nsvb.f outside-bark merch heights + VolFactor + topwood (NVEL 20260326-20260415)"),
    ("CR", "2463020010690_climate",   "no FVS43 from dbsstandin.f (79e1b257); FVS14 text (58f1b2a4)"),
    ("OC", "15148784010497_none",     "oc PRGPRM MAXTRE 3000 (58f1b2a4); ORGANON/R6 volume tops"),
    ("OC", "24061836010900_none",     "bftopk.f:61-63 cone branch REAL**3. = powf (DF D=54.6 broken top, 2022 BdFt)"),
    ("OP", "12973618010497_none",     "op PRGPRM MAXTRE 3000 (58f1b2a4); OP volume tops"),
    ("CA", "23676707010900_mistletoe", "misintca.f AHGP species 11+ = 1.0 (5d725206)"),
    ("WS", "446847010497_mistletoe",  "misintws.f AHGP species 11+ = 1.0 (5d725206)"),
    ("SN", "156207237010854_none",    "mrules.f R8 TRIM 0.3 (NVEL 20261210)"),
    ("BC", "Fir.20_simfire",          "metric FVS_BurnReport/PotFire/PotFire_Cond _Metric tables (5315d09e)"),
    ("BC", "Fir.20_salvage",          "metric PotFire tables written outside the report window (5315d09e)"),
    ("ON", "21197892010661_simfire",  "ON potential fire: no fuel models outside a burn year (metric fmpofl.f, fmcfmd2.f)"),
    ("ON", "21769405010661_simfire",  "ON potential fire in the burn year keeps the burn's fuel models"),
]

_u_sumrows(txt) = [split(l) for l in split(txt, '\n')
                   if (f = split(l); length(f) >= 8 && (y = tryparse(Int, first(f)); y !== nothing && 1900 < y < 2100))]

const _U_VAR = Dict("cs" => FVSjl.CentralStates(), "ls" => FVSjl.LakeStates(), "ne" => FVSjl.Northeast())

# (file stem, what it pins)
const _U_KW = [
    ("cs_volume",   "VOLUME dated → immediate + FVS55 (initre.f/volkey.f 5d725206)"),
    ("ls_volume",   "VOLUME immediate (LS)"),
    ("ne_volume",   "VOLUME immediate (NE; R9 stump = SCFSTMP for D ≥ SCFMIND, fvsvol.f:163/196)"),
    ("cs_bfvolume", "BFVOLUME immediate"),
    ("ls_bfvolume", "BFVOLUME immediate (LS)"),
    ("ne_bfvolume", "BFVOLUME immediate (NE)"),
    ("cs_ifmcdef",  "MCDEFECT inside IF/THEN scheduled (OPMODE LOPEVN, 5315d09e)"),
    ("cs_ifbfdef",  "BFDEFECT inside IF/THEN scheduled"),
    ("cs_ifvolume", "VOLUME inside IF/THEN → immediate + FVS55"),
    ("ne_ifmcdef",  "MCDEFECT inside IF/THEN (NE)"),
    ("ne_ifbfdef",  "BFDEFECT inside IF/THEN (NE)"),
    ("ne_ifvolume", "VOLUME inside IF/THEN (NE)"),
    ("cs_std2",     "STDINFO with blank forest keeps KODFOR (initre.f b76704fb)"),
    ("cs_emsym1",   "Event Monitor symbolic operators (algcmp/evcomp 5d725206)"),
    ("cs_emsym2",   "Event Monitor symbolic operators"),
    ("cs_emsym3",   "Event Monitor symbolic operators"),
    ("cs_emsym4",   "Event Monitor invalid symbolic run → FVS12, IF ignored"),
    ("cs_loccode",  "LOCCODE event-monitor variable (evtstv.f/algkey.f 60c3adeb), thinning fires"),
    ("cs_loccode2", "LOCCODE, no match ⇒ no thinning"),
]

@testset "upstream 1220" begin
@testset "upstream 1220: tiered cases vs new oracles" begin
    for (v, stem, what) in _U_CASES
        ms = _u_tiered(v, stem)
        @testset "$v $stem — $what" begin
            isempty(ms) || foreach(m -> println("  ", key_str(m), "  gold=", m.gold, "  got=", m.got), ms[1:min(end, 8)])
            @test isempty(ms)
        end
    end
end

@testset "upstream 1220: keyfile cases vs new-oracle .sum" begin
    for (stem, what) in _U_KW
        dir = mktempdir()
        for ext in (".key", ".tre"); cp(joinpath(_U_FX, "kw", stem * ext), joinpath(dir, stem * ext)); end
        jl = FVSjl.run_keyfile(joinpath(dir, stem * ".key"); variant = _U_VAR[stem[1:2]], output = :sum)
        J = _u_sumrows(jl); L = _u_sumrows(read(joinpath(_U_FX, "kw", stem * ".live.sum"), String))
        @testset "$stem — $what" begin
            @test length(J) == length(L)
            @test J == L
        end
    end
end

@testset "upstream 1220: ON FFE keyword cases vs new-oracle metric tables" begin
    # The ON metric PotFire/BurnReport tables are new in 5315d09e, so ON potential fire is checked against an oracle for the first time:
    # FUELMODL and FIRECALC 1/2 select fuel models as in every variant (fmcfmd2.f), CANCALC field 2 is metres (metric fmin.f:2009).
    for stem in ("on_21769405010661_ffe_cancalc", "on_21769405010661_ffe_fuelmodl", "on_21769405010661_ffe_firecalc",
                 "on_21769405010661_ffe_firecalc_ml")
        ms, crashed, err = run_kcase(joinpath(_U_FX, "kwcov_on"), "on", stem)
        @testset "$stem" begin
            isempty(ms) || foreach(m -> println("  ", key_str(m), "  gold=", m.gold, "  got=", m.got), ms[1:min(end, 8)])
            @test isempty(ms)
        end
    end
end

@testset "upstream 1220: NSVB kernel grid vs new NVEL VOLINITNVB" begin
    # nsvb_grid.txt: VOLEQ REGN D H TOPCF TOPBF STUMP BRKHT | ERRFLG VOL1 VOL4 VOL7 HT1PRD(cf) HT2PRD(cf) VOL2 HT1PRD(bf)
    # (CTYPE 'F', FVS's two calls: CF with MTOPP=MTOPS=TOPCF PROD '02'; BF with MTOPP=TOPBF, MTOPS=TOPCF PROD '01').
    f(s) = reinterpret(Float32, parse(UInt32, s; base = 16))
    nrow = 0; bad = Dict{String,Int}()
    for l in eachline(joinpath(_U_FX, "nsvb_grid.txt"))
        a = split(l)
        parse(Int, a[9]) == 0 || continue
        eq = String(a[1]); regn = parse(Int, a[2])
        d, h, tc, tb, st, brk = (parse(Float32, a[i]) for i in 3:8)
        h2 = zeros(Float32, 2)
        v = FVSjl.cr_nvb_vol(eq, d, h; topd = tc, stump = st, bftopd = tb, iregn = regn, brkht = brk, ht2td = h2)
        nrow += 1
        for (nm, x, y) in (("VOL1", v[1], f(a[10])), ("VOL4+7", v[4], f(a[11]) + f(a[12])),
                           ("Ht2TDCF", h2[1], max(f(a[13]), f(a[14]))), ("VOL2", v[2], f(a[15])),
                           ("Ht2TDBF", h2[2], f(a[16])))
            x == y || (bad[nm] = get(bad, nm, 0) + 1)
        end
    end
    @test nrow > 9000
    isempty(bad) || println("  NSVB grid mismatches: ", bad)
    @test isempty(bad)
end

end # upstream 1220

end # module
