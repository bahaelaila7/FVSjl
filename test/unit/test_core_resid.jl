# test_core_resid.jl — CORE (IE/EM/SN) tiered residual fixes, checked against the live-oracle goldens of the tiered
# fixtures (test/fixtures/tiered/<v>, built from FVS{v}_g16). Float32 bits compared (the golden CSVs hold FVS's REAL*4
# as text) unless a test states an upstream ULP residual that is still open.
using FVSjl, Test, SQLite, DBInterface

const _CR_VAR = Dict("ie" => FVSjl.InlandEmpire(), "em" => FVSjl.EasternMontana(), "sn" => FVSjl.Southern(),
                     "bm" => FVSjl.BlueMountains(), "kt" => FVSjl.Kootenai(), "ca" => FVSjl.CentralCalifornia())

"Run tiered fixture `<v>/<cn>_<rg>.key` through run_keyfile; returns the output DB path."
function _cr_run(v::AbstractString, cn::AbstractString, rg::AbstractString)
    fx = joinpath(@__DIR__, "..", "fixtures", "tiered", v)
    dir = mktempdir(); cp(joinpath(fx, "stands.db"), joinpath(dir, "stands.db"))
    key = [l == "out.db" ? joinpath(dir, "out.db") : l == "stands.db" ? joinpath(dir, "stands.db") : l
           for l in readlines(joinpath(fx, "$(cn)_$(rg).key"))]
    write(joinpath(dir, "s.key"), join(key, '\n'))
    FVSjl.run_keyfile(joinpath(dir, "s.key"); variant = _CR_VAR[v])
    return joinpath(dir, "out.db")
end

"Golden rows of table `t` (Vector of Dict col => text) and jl rows (Vector of Dict col => value)."
function _cr_table(v, cn, rg, db, t)
    fx = joinpath(@__DIR__, "..", "fixtures", "tiered", v)
    gl = readlines(joinpath(fx, "$(cn)_$(rg).$(t).csv")); hdr = split(gl[1], ',')
    gold = [Dict(zip(hdr, split(l, ','))) for l in gl[2:end]]
    d = SQLite.DB(db)
    jl = [Dict(String(k) => r[k] for k in propertynames(r)) for r in DBInterface.execute(d, "SELECT * FROM $t")]
    SQLite.close(d)
    return gold, jl
end
_cr_f32(x) = x isa AbstractString ? Float32(parse(Float64, x)) : Float32(x)

@testset "EM 684750664126144 cycle-0 dead aspen R1KEMP KLASS=1 + DVE CFTOPK (FVS_TreeList) vs live FVSem_g16" begin
    # em/vols.f:136-140 LIVEDEAD='D' ⇒ r1kemp.f KLASS=1 (cubic min 1.6, not 2.4) and NATCRS CTKFLG=.TRUE. for DVE
    # (fvsvol.f:531) ⇒ the broken-top trim (vols.f:194-196). Dead AS D6.1 TruncHt 26: live TCuFt 2.2532847; before 2.4.
    db = _cr_run("em", "684750664126144", "none")
    gold, jl = _cr_table("em", "684750664126144", "none", db, "FVS_TreeList")
    num = ["TPA", "MortPA", "DBH", "DG", "Ht", "HtG", "TCuFt", "MCuFt", "BdFt"]
    key(r) = (parse(Int, string(r["Year"])), parse(Int, string(r["TreeIndex"])))
    jd = Dict(key(r) => r for r in jl)
    @test length(jl) == length(gold)
    bad = [key(g) for g in gold if !haskey(jd, key(g)) || any(_cr_f32(jd[key(g)][c]) != _cr_f32(g[c]) for c in num)]
    @test isempty(bad)
    g = only(x for x in gold if x["Year"] == "2018" && x["TreeIndex"] == "2998")
    @test _cr_f32(jd[(2018, 2998)]["TCuFt"]) == _cr_f32(g["TCuFt"]) == 2.2532847f0
end

@testset "EM 684750664126144 salvage FVS_Carbon Standing_Dead (FMSVOL DVE CFTOPK) vs live FVSem_g16" begin
    # em/fmsvol.f:139-140 trims every equation family (CTKFLG from NATCRS): the inventory AS snag VOL2HT 2.3469481,
    # not the untrimmed 2.4 (Standing_Dead 2018 0.7333492 live vs 0.7350840 before).
    db = _cr_run("em", "684750664126144", "salvage")
    gold, jl = _cr_table("em", "684750664126144", "salvage", db, "FVS_Carbon")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    for g in gold
        y = parse(Int, g["Year"])
        @test _cr_f32(jd[y]["Standing_Dead"]) == _cr_f32(g["Standing_Dead"])
    end
end

@testset "IE 11855985010690 salvage FVS_PotFire Pot_Smoke_Sev — FMEFF CWD2B head on the FMPOFL-year pools" begin
    # fmmain.f:196 FMPOFL → FMEFF (ICALL=1) burns CRBURN of the waiting snag crowns CWD2B/CWD2B2 (fmeff.f:118-138)
    # BEFORE the year's FMCADD drops them (fmmain.f:241). Before: 2016 0.3109127 vs live 0.3129615 (head 0.0017 vs
    # 0.1941 t/ac). FMEFF adds each record's crown terms to BCROWN one at a time (fmeff.f:373-374/446-453), not as a
    # per-record subtotal: 2006 PBRNCR 6.144805 live vs 6.144801 (Pot_Smoke_Sev 0.27717915 vs 0.27717921). Bit-exact.
    db = _cr_run("ie", "11855985010690", "salvage")
    gold, jl = _cr_table("ie", "11855985010690", "salvage", db, "FVS_PotFire")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    for g in gold, c in ("Pot_Smoke_Sev", "Pot_Smoke_Mod")
        y = parse(Int, g["Year"])
        @test _cr_f32(jd[y][c]) == _cr_f32(g[c])
    end
end

@testset "IE 11855985010690 simfire 2016 burn (FMCBA CRWDTH = last CWIDTH dims) vs live FVSie_g16" begin
    # ie/fmcba.f:244 CWIDTH=CRWDTH(I): the end-of-previous-cycle crown width TRIPLE copied, not one recomputed from the
    # seam DBH of this cycle's grown small trees. Before: TOTCRA 30163.06 vs 30151.213 ⇒ Midflame_Wind 1.66760 vs
    # 1.66796 and every FVS_Mortality fire-kill cell of the 2016 burn off (Bakill 132.00223 vs 132.00040).
    db = _cr_run("ie", "11855985010690", "simfire")
    for t in ("FVS_BurnReport", "FVS_Mortality")
        gold, jl = _cr_table("ie", "11855985010690", "simfire", db, t)
        @test length(jl) == length(gold)
        k(r) = (string(r["Year"]), string(get(r, "SpeciesFVS", "")))
        jd = Dict(k(r) => r for r in jl)
        cols = [c for c in keys(gold[1]) if !(c in ("StandID", "Year", "SpeciesFIA")) && tryparse(Float64, gold[1][c]) !== nothing]
        for g in gold, c in cols
            @test _cr_f32(jd[k(g)][c]) == _cr_f32(g[c])
        end
    end
end

@testset "EM 196378260020004 mistletoe stand: MISTOE (gradd.f:96) before FMMAIN (gradd.f:118) vs live FVSem_g16" begin
    # Non-fire tripling cycle: FMPTRH must draw after the post-TRIPLE mistletoe spread (live RANNGET 2036729867 at 2012;
    # jl sampled at 431495394 ⇒ PTorch_Mod 0.13873 vs 0.25494). SIMFIRE tripling cycle: the spread precedes the burn
    # (jl burned first ⇒ 2022 PTorch_Sev 0.23130 vs 0.18498, BA 45 vs 46 at 2042).
    db = _cr_run("em", "196378260020004", "salvage")
    gold, jl = _cr_table("em", "196378260020004", "salvage", db, "FVS_PotFire")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold, c in ("PTorch_Sev", "PTorch_Mod", "Torch_Index", "Crown_Index", "Mortality_BA_Sev")
        @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
    end
    db = _cr_run("em", "196378260020004", "simfire")
    gold, jl = _cr_table("em", "196378260020004", "simfire", db, "FVS_Summary")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold, c in ("Tpa", "BA", "SDI", "CCF", "TopHt", "QMD", "TCuFt", "MCuFt", "BdFt")
        @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
    end
    gold, jl = _cr_table("em", "196378260020004", "simfire", db, "FVS_PotFire")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold
        g["Year"] in ("2012", "2022") || continue
        @test _cr_f32(jd[g["Year"]]["PTorch_Sev"]) == _cr_f32(g["PTorch_Sev"])
        @test _cr_f32(jd[g["Year"]]["PTorch_Mod"]) == _cr_f32(g["PTorch_Mod"])
    end
end

@testset "EM 231908428020004 MISTPINF on an absent host: MISPRT DMFLAG from MISINF vs live FVSem_g16" begin
    # misinf.f:182 sets DMFLAG for any host species a MISTPINF card targets, even with no trees of it; MISPRT
    # (fvs.f:400) then writes one zero-infection FVS_DM_Stnd_Sum row and creates an empty FVS_DM_Spp_Sum; the next
    # MISTOE (mistoe.f:193) clears it. jl wrote neither table.
    db = _cr_run("em", "231908428020004", "mistletoe")
    gold, jl = _cr_table("em", "231908428020004", "mistletoe", db, "FVS_DM_Stnd_Sum")
    @test length(jl) == length(gold) == 1
    for c in keys(gold[1])
        c == "StandID" && continue
        @test _cr_f32(jl[1][c]) == _cr_f32(gold[1][c])
    end
    gold, jl = _cr_table("em", "231908428020004", "mistletoe", db, "FVS_DM_Spp_Sum")
    @test isempty(gold) && isempty(jl)
end

@testset "EM 231908428020004 econ: DBSECHARV_open creates FVS_EconHarvestValue on a non-PCT harvest vs live FVSem_g16" begin
    # eccalc.f:745-746 opens (creates) the table for every non-PCT harvest with IDBSECON=2, before any HRVRVN-valued
    # row; this stand's harvest has none, so live carries the empty table (jl omitted it).
    db = _cr_run("em", "231908428020004", "econ")
    d = SQLite.DB(db)
    tabs = [r[:name] for r in DBInterface.execute(d, "SELECT name FROM sqlite_master WHERE type='table'")]
    n = "FVS_EconHarvestValue" in tabs ? only(r[1] for r in DBInterface.execute(d, "SELECT COUNT(*) FROM FVS_EconHarvestValue")) : -1
    SQLite.close(d)
    @test n == 0
end

@testset "IE 3356357010690 / EM 196420598020004 thinbba FVS_StrClass after-thin cover: SSTAGE reads the stored CRWDTH" begin
    # sstage.f:238/276 WK6=CRWDTH(I), filled by CWIDTH at load / gradd.f:254 — the pre-thin stand BA in the Crookston
    # BAREA term, not the residual BA (after-thin Total_Cover 17 vs live 16 before; COVER 16.6095 vs 16.2964).
    for (v, cn) in (("ie", "3356357010690"), ("em", "196420598020004"))
        db = _cr_run(v, cn, "thinbba")
        gold, jl = _cr_table(v, cn, "thinbba", db, "FVS_StrClass")
        k(r) = (string(r["Year"]), string(r["Removal_Code"]))
        jd = Dict(k(r) => r for r in jl)
        @test length(jl) == length(gold)
        for g in gold, c in ("Stratum_1_Crown_Cover", "Stratum_2_Crown_Cover", "Total_Cover", "Structure_Class")
            @test string(jd[k(g)][c]) == g[c] || _cr_f32(jd[k(g)][c]) == _cr_f32(g[c])
        end
    end
end

@testset "IE 1627682513290487 thinbba: no COR/HCOR attenuation for a species with no records (dgdriv.f IF(I1.EQ.0) GO TO 50)" begin
    # The 2031 thin removed every WH; dgdriv.f skips the attenuation for WH that cycle, so ESTAB's REGENT books the new
    # WH regeneration with the cycle-1 HCOR 0.00339259 (jl attenuated to 0.0059646 ⇒ HtG +0.26%, QMD off from 2051).
    db = _cr_run("ie", "1627682513290487", "thinbba")
    gold, jl = _cr_table("ie", "1627682513290487", "thinbba", db, "FVS_Summary")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold, c in ("Tpa", "BA", "QMD", "ATQMD", "TCuFt", "TopHt")
        @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
    end
    gold, jl = _cr_table("ie", "1627682513290487", "thinbba", db, "FVS_StrClass")
    k(r) = (string(r["Year"]), string(r["Removal_Code"]))
    jd2 = Dict(k(r) => r for r in jl)
    for g in gold, c in ("Stratum_1_DBH", "Stratum_2_DBH")
        @test _cr_f32(jd2[k(g)][c]) == _cr_f32(g[c])
    end
end

@testset "IE 3285544010690 thinbba: REGENT(LESTB) seedling crown on the pre-ESNUTR PCCF vs live FVSie_g16" begin
    # regent.f:301-319 CR=0.89722-0.0000461*PCCF reads the gradd.f:192 DENSE PCCF (before ESNUTR); jl's density had
    # the AUTOES cohort in it (point 2 178.16805 vs 177.69788) ⇒ ICR 89 vs 90 ⇒ QMD off at 2052.
    db = _cr_run("ie", "3285544010690", "thinbba")
    gold, jl = _cr_table("ie", "3285544010690", "thinbba", db, "FVS_Summary")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold, c in ("Tpa", "BA", "QMD", "ATQMD", "TCuFt", "TopHt")
        @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
    end
end

@testset "IE 374547584489998 (KODFOR 621) FFE live merch stem on the stand's NVEL region vs live FVSie_g16" begin
    # FMSVL2 → NATCRS uses IREGN=KODFOR/100 (fvsvol.f:90-96): the Colville's region-6 merch rules, as VOLS does.
    # Before: Aboveground_Merch_Live 39.71698 vs live 39.78778 at 2015 (region-1 rules).
    db = _cr_run("ie", "374547584489998", "salvage")
    gold, jl = _cr_table("ie", "374547584489998", "salvage", db, "FVS_Carbon")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold
        @test _cr_f32(jd[g["Year"]]["Aboveground_Merch_Live"]) == _cr_f32(g["Aboveground_Merch_Live"])
    end
end

@testset "EM 3087467010690 FFE live merch stem (FMSVL2 NATCRS SF_HS merch top) vs live FVSem_g16" begin
    # em_nocut_cuft ran the FW2 profile with the bisection merch top; NATCRS (as in VOLS) solves it with SF_HS
    # (PP D9.2199 H39.4966: MCF 5.5 live vs 5.8 ⇒ 2008 Aboveground_Merch_Live 11.94416 vs 11.94876).
    for rg in ("salvage", "simfire")
        db = _cr_run("em", "3087467010690", rg)
        gold, jl = _cr_table("em", "3087467010690", rg, db, "FVS_Carbon")
        jd = Dict(string(r["Year"]) => r for r in jl)
        for g in gold
            @test _cr_f32(jd[g["Year"]]["Aboveground_Merch_Live"]) == _cr_f32(g["Aboveground_Merch_Live"])
        end
    end
end

@testset "EM 196378260020004 rootdis RD_Sum Live_Merch_CuFt: WK1=DG for last cycle's regeneration too (dgdriv.f:144)" begin
    # RDPR CFVPA sums TCLAS·WK1(I); DGDRIV sets WK1(I)=DG(I) for every record, and a regenerated record's DG is its
    # birth DK (regent.f:941). jl zeroed those (record 393: 0 vs 0.5952508 ⇒ 2042 130.13326 vs 131.93132).
    db = _cr_run("em", "196378260020004", "rootdis")
    gold, jl = _cr_table("em", "196378260020004", "rootdis", db, "FVS_RD_Sum")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold
        g["Year"] in ("2022", "2032", "2042") || continue
        @test _cr_f32(jd[g["Year"]]["Live_Merch_CuFt"]) == _cr_f32(g["Live_Merch_CuFt"])
    end
end

@testset "IE 11855985010690 salvage FVS_Carbon: the non-fire FMMAIN pass runs after REGENT's direct small-tree DBH (gradd.f:118)" begin
    # FMCBA's TBA (fmcba.f:236-237) reads the seedlings' REGENT DBH (ie/regent.f:881) because FMMAIN follows GRINCR: sp-9 TBA
    # 21.4268 live vs 21.4036 from the start-of-cycle DBH ⇒ PRCL ⇒ the initial dead fuels 1 ULP (2006 Forest_Down_Dead_Wood
    # 14.608339 vs live 14.608341), drifting every later fuel/carbon row.
    db = _cr_run("ie", "11855985010690", "salvage")
    gold, jl = _cr_table("ie", "11855985010690", "salvage", db, "FVS_Carbon")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    @test length(jl) == length(gold)
    cols = ["Aboveground_Total_Live", "Aboveground_Merch_Live", "Belowground_Live", "Belowground_Dead", "Standing_Dead",
            "Forest_Down_Dead_Wood", "Forest_Floor", "Forest_Shrub_Herb", "Total_Stand_Carbon"]
    for g in gold, c in cols
        @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
    end
end

@testset "IE 11855985010690 salvage FVS_PotFire 2006 canopy: FMCROWW on glibc expf/logf/powf vs live FVSie_g16" begin
    # FMPOCR's crown fuel reads CROWNW from FMCROWW (fmcroww.f:384-405 AF, :925-946 ES): EXP/LOG/D**(-x) are glibc
    # expf/logf/powf; Julia's Float32 exp/log/^ gave ES/AF CROWNW(0) 1-3 ULP off ⇒ Canopy_Density 0.06280630 vs live
    # 0.06280629, Crown_Index 30.766708 vs 30.766710.
    db = _cr_run("ie", "11855985010690", "salvage")
    gold, jl = _cr_table("ie", "11855985010690", "salvage", db, "FVS_PotFire")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    for g in gold, c in ("Canopy_Density", "Crown_Index", "Canopy_Ht")
        @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
    end
    @test FVSjl.cr_crownw(18, 17.8f0, 92f0, 0, 70, 50f0, 0.33f0)[1] ==
          FVSjl.fexp(1.0404f0 + 1.7096f0 * FVSjl.flog(17.8f0)) * (0.5738f0 * FVSjl.fexp(-0.0325f0 * 17.8f0))
end

# FMCROWW SPIE 0 (fire/{wc,pn,op}/fmcrow.f ISPMAP 0: WC slots 6/38, PN/OP 38): no small-tree CASE matches (fmcroww.f:174-360),
# the large-tree SELECT sets nothing (:381-1148) and CASE DEFAULT (:1156-1214) adds LIVEWT/DEADWT·…, both zeroed at entry
# (:117-118) ⇒ every component 0. Not live-testable: those slots are blank JSP codes with no growth coefficients, so any run
# that reaches them (PLANT 6/38 via SPDECD) SIGFPEs first in vwc/smhgdg.f:279 (BETA = 0) — docs/FVS_SOURCE_BUGS.md.
@testset "cr_crownw SPIE 0 = zero crown (fmcroww.f, no group)" begin
    for d in (0.5f0, 1.5f0, 12f0, 45f0)
        @test FVSjl.cr_crownw(0, d, 40f0, 0, 50, 20f0, 0.4f0) == ntuple(_ -> 0f0, 6)
    end
end

@testset "EM 242065538010661 / 474187636489998 rootdis: RDEND reads WK2 itself (rdend.f:102 BACKGD=WK2/PROB)" begin
    # rdend.f's natural mortality NATIU=BACKGD·PROBIU (BACKGD=WK2/PROB) on the TRIPLEd copies reads WK2·WEIGHT (triple.f:69),
    # not PROB−(PROB−WK2): the ×.25 copies' PROBIU after RDEND 14.322094 live vs 14.322093 ⇒ rdgrow.f's HTG·(OUTNUM+PROBIU)/
    # BOTTOM 1 ULP ⇒ small-DF HtG drift from 2040 ⇒ 2060 QMD 2.2100935 vs live 2.2101290.
    for (cn, tabs) in (("242065538010661", ("FVS_Summary", "FVS_RD_Sum")), ("474187636489998", ("FVS_RD_Sum",)))
        db = _cr_run("em", cn, "rootdis")
        for tb in tabs
            gold, jl = _cr_table("em", cn, "rootdis", db, tb)
            jd = Dict(string(r["Year"]) => r for r in jl)
            @test length(jl) == length(gold)
            cols = tb == "FVS_Summary" ? ("Tpa", "BA", "QMD", "ATQMD", "TCuFt", "TopHt") :
                   ("UnInf_TPA", "Inf_TPA", "Live_Merch_CuFt", "Live_BA", "Stumps_per_Acre", "Stumps_BA", "Mort_TPA")
            for g in gold, c in cols
                @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
            end
        end
    end
end

@testset "IE 4769882010690 none FVS_TreeList: REGENT's (D*BARK)**2.0 is powf, not D·D (ie/regent.f:982)" begin
    # A REAL exponent compiles to glibc powf, which is not always the correctly rounded square: RC record 314's 2034 DG
    # 0.20906734 from (D·BARK)² vs live 0.20906758 from powf (same D/BARK/DDS) ⇒ DBH from 2034. Now bit-exact.
    db = _cr_run("ie", "4769882010690", "none")
    gold, jl = _cr_table("ie", "4769882010690", "none", db, "FVS_TreeList")
    key(r) = (parse(Int, string(r["Year"])), parse(Int, string(r["TreeIndex"])))
    jd = Dict(key(r) => r for r in jl)
    @test length(jl) == length(gold)
    num = ["TPA", "MortPA", "DBH", "DG", "Ht", "HtG", "TCuFt", "MCuFt", "BdFt"]
    bad = [key(g) for g in gold if !haskey(jd, key(g)) || any(_cr_f32(jd[key(g)][c]) != _cr_f32(g[c]) for c in num)]
    @test isempty(bad)
    x = reinterpret(Float32, 0x401E94E7)          # that record's D·BARK
    @test FVSjl.fpow(x, 2.0f0) != x * x            # the case where the two differ
end

@testset "SDICLS STAGE SDI (CROWN's SDIAC): DBH**2.0 is powf, the same pass as the reported Reineke SDI (sdical.f:275/327)" begin
    # sdical.f sums SDSQ=Σ(DBH(I)**2.0)·PROB and SDIC=Σ(A+B·DBH(I)**2.0)·PROB; a REAL exponent compiles to powf, which is not
    # always D·D. stand_sdi (the .sum Reineke column) and stand_sdi_reineke (SDIAC/SDIBC for CROWN) are that one pass.
    s = FVSjl.StandState(FVSjl.InlandEmpire()); t = s.trees
    d = reinterpret(Float32, UInt32(1065604403))         # 1.0299438: powf(d,2.0) ≠ d·d
    @test FVSjl.fpow(d, 2f0) != d * d
    t.n = 1; t.dbh[1] = d; t.tpa[1] = 1f0; t.species[1] = 3; t.height[1] = 40f0
    s.control.zeide_sdi = false
    @test FVSjl.stand_sdi_reineke(s) == FVSjl.stand_sdi(s) == 0.02603549f0
end

@testset "BM 12827438010497 salvage FVS_PotFire: FMCFMD STNDBA = Σ FMTBA over species (bm/fmcfmd.f:130-132)" begin
    # STNDBA sums the per-species FMTBA, not the records: the record-order total moved PRDF/PRPP ⇒ WT1 ⇒ EQWT(2)/(5) 2 ULP ⇒
    # FMDYN weights 5/2 3 ULP ⇒ the torching bisection (fmcfir.f:205-268) settled elsewhere: 2005 Torch_Index 69.88524 vs
    # live 69.88519.
    db = _cr_run("bm", "12827438010497", "salvage")
    gold, jl = _cr_table("bm", "12827438010497", "salvage", db, "FVS_PotFire")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    for g in gold, c in ("Torch_Index", "Surf_Flame_Sev", "Surf_Flame_Mod", "PTorch_Sev", "Fuel_Wt1", "Fuel_Wt2")
        @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
    end
end

@testset "IE 3027007010690 / 39518122010690 simfire: FMOLDC at FMMAIN — regen booked later keeps its slot's OLDCRL (fmoldc.f)" begin
    # FMOLDC (fmmain.f:268) stores OLDHT/OLDCRL=HT·(FMICR/100) over FMMAIN's list, before ESTAB; the next FMSDIT's crown lift
    # (fmsdit.f:103-119) reads them, so a record established after FMMAIN (a fresh slot: 0, fminit.f:970) sheds no crown lift.
    # jl snapshotted after ESTAB (and as HT·ICR/100): 4769882010690's post-fire regeneration got OLDCRW > 0 ⇒ 2034
    # Aboveground_Total_Live 26.598488 vs live 26.598484.
    for cn in ("3027007010690", "39518122010690")
        db = _cr_run("ie", cn, "simfire")
        for tb in ("FVS_Carbon", "FVS_PotFire")
            gold, jl = _cr_table("ie", cn, "simfire", db, tb)
            jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
            @test length(jl) == length(gold)
            cols = tb == "FVS_Carbon" ? ("Aboveground_Total_Live", "Forest_Down_Dead_Wood", "Forest_Floor", "Total_Stand_Carbon") :
                   ("Surf_Flame_Sev", "Surf_Flame_Mod", "Torch_Index", "PTorch_Sev", "Pot_Smoke_Sev", "Pot_Smoke_Mod")
            for g in gold, c in cols
                @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
            end
        end
    end
end

@testset "EM 3087467010690 simfire FVS_PotFire canopy: FMPOCR's Black-Hills PP Weibull on glibc expf/powf (fmpocr.f:62-220)" begin
    # EM/IE/KT ponderosa (ISP 10) spread their crown by the Keyser-Smith truncated Weibull: (DCM/25.4)**1.6, EXP(-((10/WEIBB)
    # **WEIBC)) and the per-foot WPROP are REAL EXP/** ⇒ glibc expf/powf. Julia's exp/^ put 2008 Canopy_Density at 0.07557285
    # vs live 0.07557286 (Crown_Index 27.791910 vs 27.791908).
    db = _cr_run("em", "3087467010690", "simfire")
    gold, jl = _cr_table("em", "3087467010690", "simfire", db, "FVS_PotFire")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    for g in gold, c in ("Canopy_Density", "Crown_Index", "Torch_Index", "Canopy_Ht")
        @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
    end
end

@testset "OP DGDRIV: no COR attenuation for a species without records this cycle (op/dgdriv.f:494-495 IF(I1.EQ.0) GO TO 50)" begin
    s = FVSjl.StandState(FVSjl.Olympic()); t = s.trees; c = s.calib
    t.n = 2; t.species[1] = 3; t.species[2] = 3; t.dbh[1] = 10f0; t.dbh[2] = 12f0; t.tpa[1] = t.tpa[2] = 10f0
    c.dg_cor_goal[3] = 0.2f0; c.dg_cor[3] = 0.4f0                # present species: attenuated
    c.dg_cor_goal[5] = 0.1f0; c.dg_cor[5] = 0.17f0               # absent species: keeps its previous COR
    # One rule for every variant, `dgdriv_attenuate_cor!`: the COR a cycle uses is the one the DGDRIV before left, so the update
    # belongs to a species with records at that DGDRIV ({oc,op}/dgdriv.f:494-513; CORMLT=EXP(-0.02773·SFINT)).
    c.dg_cor_present[3] = true; c.dg_cor_present[5] = false
    m = FVSjl.fexp(-0.02773f0 * 25f0)
    FVSjl.dgdriv_attenuate_cor!(s, 25f0, 5f0)
    @test c.dg_cor[3] == 0.2f0 + m * 0.2f0
    @test c.dg_cor[5] == 0.17f0
    @test c.dg_cor_present[3] && !c.dg_cor_present[5]
end

@testset "IE 1627682513290487 simfire FVS_PotFire: FMPOCR TCLOAD summed layer by layer (fmpocr.f:236-239)" begin
    # TCLOAD = Σ CRFILL(1..400) in order; Julia's sum(::Vector) reassociates: post-fire 2012 TCLOAD 0.56985438 vs live
    # 0.56985432 (3356357010690) ⇒ FINTEN ⇒ Tot_Flame 81.63462 vs 81.63461; this stand's 18 PotFire/Carbon cells.
    db = _cr_run("ie", "1627682513290487", "simfire")
    gold, jl = _cr_table("ie", "1627682513290487", "simfire", db, "FVS_PotFire")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    for g in gold, c in ("Tot_Flame_Sev", "Tot_Flame_Mod", "Surf_Flame_Sev", "Torch_Index", "Canopy_Density", "PTorch_Sev")
        @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
    end
end

@testset "IE 3356357010690 climate/plant_cal .sum volumes: PCTILE totals in IND order (gradd.f:289-322, pctile.f)" begin
    # FVS's stand TPA/volume totals are PCTILE's cumulative sums walking IND (DBH-descending RDPSRT) from the smallest
    # tree, not a record-order sum: 2032 per-tree BdFt identical, record order Σ 81635.55 ⇒ 81635 vs live 81636.
    for rg in ("climate", "plant_cal")
        db = _cr_run("ie", "3356357010690", rg)
        gold, jl = _cr_table("ie", "3356357010690", rg, db, "FVS_Summary")
        jd = Dict(string(r["Year"]) => r for r in jl)
        @test length(jl) == length(gold)
        for g in gold, c in ("Tpa", "TCuFt", "MCuFt", "SCuFt", "BdFt")
            @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
        end
    end
end

@testset "IE 374547584489998 climate: FW2 GETDIB log dibs on SF_YHAT's mixed REAL/REAL*8 kernel (sf_yhat.f)" begin
    # sf_yhat.f forms X and the coefficient sub-terms in REAL, Y in REAL*8: the all-Float64 kernel put the WL 12.05"×107'
    # 83.5-ft log dib at 4.5010004 vs live 4.5009999 — across GETDIB's 0.501 class cut (profile.f) ⇒ 2035 MCuFt 29.8 /
    # BdFt 154 vs live 29.3 / 148 ⇒ .sum BdFt 42867 vs 42865.
    db = _cr_run("ie", "374547584489998", "climate")
    gold, jl = _cr_table("ie", "374547584489998", "climate", db, "FVS_Summary")
    jd = Dict(string(r["Year"]) => r for r in jl)
    for g in gold, c in ("TCuFt", "MCuFt", "BdFt")
        @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
    end
end

@testset "EM 3087467010690 / 474157097489998 rootdis: RDMORT books stumps in species-major IND1 order (rdmort.f:112-177)" begin
    # RDSTP's per-class weighted means (rdstp.f DBHDA/ROOTDA) accumulate in RDMORT's ISCT/IND1 walk; jl booked them in
    # record order after the kernel (same 464 calls, different order ⇒ 1998 Stumps_BA 28.005869 vs live 28.005877).
    for cn in ("3087467010690", "474157097489998")
        db = _cr_run("em", cn, "rootdis")
        gold, jl = _cr_table("em", cn, "rootdis", db, "FVS_RD_Sum")
        jd = Dict(string(r["Year"]) => r for r in jl)
        @test length(jl) == length(gold)
        for g in gold, c in ("Stumps_per_Acre", "Stumps_BA", "Ave_Pct_Root_Inf", "Live_BA", "Live_Merch_CuFt", "Inf_TPA")
            @test _cr_f32(jd[g["Year"]][c]) == _cr_f32(g[c])
        end
    end
end

@testset "BM 12827438010497 climate FVS_Climate ViabMort: SPCALIB survival via ALGSLP's own form (clmorts.f:97)" begin
    # ALGSLP(XV,VS*X*2.,SR,2) = Y(1)+((Y(2)-Y(1))/(X(2)-X(1)))*(XX-X(1)): (1/(HI-LO))·(XV-LO), not (XV-LO)/(HI-LO)
    # (2025 ViabMort 0.0319396853 vs live 0.0319397449, one ULP of the survival near 1).
    db = _cr_run("bm", "12827438010497", "climate")
    gold, jl = _cr_table("bm", "12827438010497", "climate", db, "FVS_Climate")
    k(r) = (string(r["Year"]), string(r["SpeciesFVS"]))
    jd = Dict(k(r) => r for r in jl)
    @test length(jl) == length(gold)
    for g in gold, c in ("ViabMort", "Viability", "dClimMort", "GrowthMult")
        @test _cr_f32(jd[k(g)][c]) == _cr_f32(g[c])
    end
end

@testset "KT 4718785010690 salvage: FMCBA crown cover from the last CWIDTH dims, not the FMMAIN-time list (kt/fmcba.f:193)" begin
    # CWIDTH=CRWDTH(I): the width CWIDTH stored at load / end of cycle. With the FMMAIN pass at gradd.f:118 the seam's REGENT-
    # grown small-tree DBH moved the inventory PERCOV (2004 Forest_Shrub_Herb 0.16690 vs live 0.15348).
    db = _cr_run("kt", "4718785010690", "salvage")
    gold, jl = _cr_table("kt", "4718785010690", "salvage", db, "FVS_Carbon")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    g = only(x for x in gold if x["Year"] == "2004")
    @test _cr_f32(jd[2004]["Forest_Shrub_Herb"]) == _cr_f32(g["Forest_Shrub_Herb"])
end

@testset "BM 177426703020004 / 12827438010497 salvage: the R6-deferred annual fuel loop walks the TRIPLEd list (fmcadd.f)" begin
    # FMMAIN (gradd.f:118) runs after TRIPLE, so FMCADD's litterfall/breakage/crown-lift sums visit the .60/.25/.15 parts;
    # BM's annual loop (deferred to the FMMAIN point for FMR6HTLS) summed the untripled records ⇒ Forest_Down_Dead_Wood
    # 1 ULP from the second tripling cycle (177426703020004 2032 0.35850239 vs live 0.35850218).
    for cn in ("177426703020004", "12827438010497")
        db = _cr_run("bm", cn, "salvage")
        gold, jl = _cr_table("bm", cn, "salvage", db, "FVS_Carbon")
        jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
        for g in gold, c in ("Forest_Down_Dead_Wood", "Forest_Floor", "Total_Stand_Carbon")
            @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
        end
    end
end

@testset "MORTMSB TPACLS: TPACLS=TPACLS+PROB(I)-WK2(I) accumulates left to right (sn/morts.f:647, em:832, on:751)" begin
    # Live FVSsn mortmsb.key cycle 7 (instrumented morts.f): TPACLS 111.83524 / TEMEFF 0.93748903 with identical
    # PROB/WK2/DG/DBH inputs; the jl form TPACLS+(PROB−WK2) gave 111.83521 / 0.93748927 ⇒ every MSBMRT kill moved
    # ⇒ 2075 TCuFt 1172 vs live 1173 (test_mortmsb). The kernel on a 3-record list where the association matters:
    # The association itself (the accumulator is inlined at each morts site; test_mortmsb asserts the end-to-end rows):
    tpacls = 0f0
    for (p, w) in ((0.1f0, 0f0), (3f0, 2.9f0)); tpacls = (tpacls + p) - w; end
    @test tpacls === (0.1f0 + 3f0) - 2.9f0
    @test tpacls !== 0.1f0 + (3f0 - 2.9f0)
end

@testset "R8 Clark R9CUFT is REAL*4 (r9clark.f:961-1113): mortmsb 841CLKE531 topwood vs live FVSsn" begin
    # Instrumented FVSsn (r9clark.f dump at :365) on harness/scenarios/mortmsb.key cycle 21, LP D 38.29248428
    # H 99.73051453: tcfVol 293.1853027, saw cfVol 290.6353149 ⇒ VOL(7) 2.549987793 → NINT 2.5. The Float64 kernel
    # gave saw 290.63528 ⇒ topwood 2.5500183 → 2.6.
    v, ht1, ht2 = FVSjl._R8CLARK_VOL("841CLKE531", 38.29248428f0, 99.73051453f0, 9f0, 4f0, 1f0, "01")
    @test v[1] == 293.4f0 && v[4] == 290.6f0
    @test v[7] == 2.5f0
    @test ht1 == 79.10056305f0
    @test v[15] == max(v[1] - v[4] - v[7], 0f0)   # r9clark.f:463 tip from the ROUNDED volumes
end

@testset "EM 231908428020004 simfire FVS_PotFire: FMCFMD PERCOV weight is ALGSLP's (1/20)·(PERCOV−30) (em/fmcfmd.f, algslp.f)" begin
    # WT1(2)=ALGSLP(PERCOV,[30,50],[0,1]) = Y(1)+((Y(2)-Y(1))/(X(2)-X(1)))*(XX-X(1)). jl formed (PERCOV−30)/20 ⇒ the
    # collinear model-2/8 EQWT 0.51203900/0.48796099 vs live 0.51203895/0.48796102 (instrumented fmdyn.f) ⇒ 2013
    # BYRAM 15023.779 vs 15023.777 ⇒ Surf_Flame_Sev 5.7092805 vs live 5.70928 (and 2033/2043 Tot_Flame/Torch_Index).
    db = _cr_run("em", "231908428020004", "simfire")
    gold, jl = _cr_table("em", "231908428020004", "simfire", db, "FVS_PotFire")
    jd = Dict(parse(Int, string(r["Year"])) => r for r in jl)
    @test length(jl) == length(gold)
    for g in gold, c in ("Surf_Flame_Sev", "Surf_Flame_Mod", "Tot_Flame_Sev", "Tot_Flame_Mod", "Torch_Index", "PTorch_Sev")
        @test _cr_f32(jd[parse(Int, g["Year"])][c]) == _cr_f32(g[c])
    end
end

# Compare every cell of `tables` for one tiered case against its live golden (Float32 bits); returns the mismatch count.
function _cr_case_mismatches(v, cn, rg, tables)
    db = _cr_run(v, cn, rg); nbad = 0
    for tb in tables
        gold, jl = _cr_table(v, cn, rg, db, tb)
        length(gold) == length(jl) || (nbad += 1; continue)
        key(r) = (string(r["Year"]), string(get(r, "Removal_Code", "")), strip(string(get(r, "SpeciesFVS", ""))))
        jd = Dict(key(r) => r for r in jl)
        for g in gold, (c, x) in g
            r = get(jd, key(g), nothing); r === nothing && (nbad += 1; continue)
            (c in ("StandID", "CaseID") || !haskey(r, c)) && continue
            y = r[c]
            gx = tryparse(Float64, x)
            (gx === nothing || !(y isa Real)) ? (strip(string(y)) == strip(x) || (nbad += 1)) :
                                                (_cr_f32(y) == Float32(gx) || (nbad += 1))
        end
    end
    return nbad
end

@testset "BM 12827438010497 thinbba FVS_StrClass: SSTAGE WK6 = the stored CRWDTH (bm sstage.f:238/276, cwidth.f)" begin
    # The after-thin SSTGHP crown areas are the last CWIDTH call's (pre-thin BA); a recompute on the residual BA put records
    # 1/2's WK4 717.31/717.59 in the other order ⇒ the 70th-percentile window ⇒ Stratum_1_DBH 28.502727 vs live 28.502726.
    @test _cr_case_mismatches("bm", "12827438010497", "thinbba", ("FVS_StrClass",)) == 0
end

@testset "IE 3285544010690 / 3356357010690 salvage: FMSNAG falls and breaks each record before the next (fmsnag.f:121-287)" begin
    # CWD1 then CWD2 per snag record; all falls first re-ordered the REAL*4 pool sums (CWD(1,4,2,4) 2015 4.022011757 live vs
    # 4.0220113) ⇒ 2022 LARGE ⇒ FMDYN weights ⇒ Surf_Flame/Torch_Index/PTorch ULPs, Forest_Down_Dead_Wood.
    @test _cr_case_mismatches("ie", "3285544010690", "salvage", ("FVS_PotFire", "FVS_Carbon")) == 0
    @test _cr_case_mismatches("ie", "3356357010690", "salvage", ("FVS_PotFire", "FVS_Carbon")) == 0
end

@testset "BM 22960873010497 salvage: FMCWD TOSOFT on logf, (1-DKR)**NYRS on powi (fmcwd.f:117)" begin
    # Julia's log(1-DKR) vs glibc logf: CWD(1,4,1,2) after the first FMCWD 2.55130029 live vs 2.5513005 ⇒ Pot_Smoke / DDW ULPs.
    @test _cr_case_mismatches("bm", "22960873010497", "salvage", ("FVS_PotFire", "FVS_Carbon")) == 0
end

@testset "EM 684750664126144 simfire: FMSDIT scales the OLDCRW a slot still holds (fmoldc.f, fmsdit.f:103-119)" begin
    # Records 143/144 were booked after the 2028 fire, beyond that FMMAIN's ITRN: FMOLDC never refreshed their OLDCRW, so
    # cycle 4's FMSDIT scaled the slot's stale value (1.0077E-2 → 5.7E-7); jl rebuilt it from CROWNW (7.8E-5) ⇒ 2048 BIOLIVE.
    @test _cr_case_mismatches("em", "684750664126144", "simfire", ("FVS_PotFire", "FVS_Carbon")) == 0
end

@testset "SN 156207237010854 simfire FVS_Carbon: FMSVL2's fresh NATCRS MCF, not the round-tripped MCFV (fmcrbout.f:127)" begin
    # record 2 VT 15.9 live; the cached MCFV·PROB/PROB 15.899999 ⇒ 1984 Aboveground_Merch_Live 5.1446066 vs live 5.1446075.
    @test _cr_case_mismatches("sn", "156207237010854", "simfire", ("FVS_Carbon",)) == 0
    @test _cr_case_mismatches("sn", "238813815010854", "simfire", ("FVS_Carbon",)) == 0
end

@testset "IE/KT NOAUTOES + PLANT: the esnutr.f catch-all ESTAB (NTALLY=99) plot chain vs live (esin.f ESNOAU, esnutr.f:345-359)" begin
    # NOAUTOES ⇒ LAUTAL=LINGRW=.FALSE., STOADJ=0 (esin.f:784-788): a PLANT still reaches estb estab.f through the
    # catch-all, whose no-stocking plot loop gives the planted trees their per-plot EMSQR heights. jl used establish!'s
    # replicate chain (QMD from 2022, TPA 723 vs 724 on IE 11855985010690 2056). Goldens: FVSie_g16 / FVSkt_clean, the
    # tiered plant_cal keys with NOAUTOES added.
    gl = readlines(joinpath(@__DIR__, "..", "harness", "scenarios", "noautoes_plant.live.csv")); hdr = split(gl[1], ',')
    rows = [Dict(zip(hdr, split(l, ','))) for l in gl[2:end]]
    vmap = Dict("ie" => FVSjl.InlandEmpire(), "kt" => FVSjl.Kootenai())
    for (v, cn) in unique([(r["Variant"], r["Stand"]) for r in rows])
        fx = joinpath(@__DIR__, "..", "fixtures", "tiered", v)
        dir = mktempdir(); cp(joinpath(fx, "stands.db"), joinpath(dir, "stands.db"))
        key = String[]
        for l in readlines(joinpath(fx, "$(cn)_plant_cal.key"))
            l == "ESTAB" && push!(key, "NOAUTOES")
            push!(key, l == "out.db" ? joinpath(dir, "out.db") : l == "stands.db" ? joinpath(dir, "stands.db") : l)
        end
        write(joinpath(dir, "s.key"), join(key, '\n'))
        FVSjl.run_keyfile(joinpath(dir, "s.key"); variant = vmap[v])
        d = SQLite.DB(joinpath(dir, "out.db"))
        jl = Dict(Int(r.Year) => Dict(String(c) => r[c] for c in propertynames(r))
                  for r in DBInterface.execute(d, "SELECT * FROM FVS_Summary"))
        nbad = 0
        for g in rows
            (g["Variant"] == v && g["Stand"] == cn) || continue
            r = get(jl, parse(Int, g["Year"]), nothing); r === nothing && (nbad += 1; continue)
            for c in hdr[3:end]
                Float32(r[String(c)]) == Float32(parse(Float64, g[c])) || (nbad += 1)
            end
        end
        @test nbad == 0
    end
end

@testset "KT 4718785010690 rootdis FVS_RD_Sum: cycle-1 WK1 = the DO-220 calibration DG (kt/dgdriv.f:131, 716-742)" begin
    # kt/dgdriv.f WK1(I)=DG(I) at the top of DGDRIV reads the DO-220 DG at cycle 1 (as TT/CI, 4cfc9e1e), not the input
    # increment / −1 sentinel; WRD RDPR's CFVPA reads WK1. 4 KT rootdis cases (1 cell each) → 0.
    @test _cr_case_mismatches("kt", "4718785010690", "rootdis", ("FVS_RD_Sum",)) == 0
end

@testset "CA 23742358010900 simfire: FMBURN's FMCFIR is fmcfir.f (analytic OINIT1 start, INT(SWIND)) (fmburn.f:510)" begin
    # The burn path bisected [0,999] from scratch, compared the fire type against the REAL wind and (CA/NE) took RACT from
    # the selected models at OACT1: 230 cells (FVS_Summary/Mortality/BurnReport/Carbon/PotFire) → 57; the burn tables exact.
    @test _cr_case_mismatches("ca", "23742358010900", "simfire", ("FVS_BurnReport", "FVS_Mortality", "FVS_Summary")) == 0
end

@testset "FMCONS activity fuels: (IYR-HARVYR) <= 5 consumption fractions (fmcons.f:121-170) — thin + SIMFIRE in one cycle vs live" begin
    # A THINBBA leaving slash and a fire/PotFire within 5 years take FMCONS's activity-fuel PRBURN (1-3" from the 0.25-1"
    # moisture, DIARED 4.35-0.096·M%). Goldens: FVSie_g16 / FVSem_g16 on the tiered stands with THINBBA + SIMFIRE at cycle 2.
    gl = readlines(joinpath(@__DIR__, "..", "harness", "scenarios", "thin_fire_activity.live.csv")); hdr = split(gl[1], ',')
    rows = [Dict(zip(hdr, split(l, ','))) for l in gl[2:end]]
    for (v, cn) in unique([(r["Variant"], r["Stand"]) for r in rows])
        fx = joinpath(@__DIR__, "..", "fixtures", "tiered", v)
        dir = mktempdir(); cp(joinpath(fx, "stands.db"), joinpath(dir, "stands.db"))
        k = read(joinpath(fx, "$(cn)_thinbba.key"), String)
        k = replace(k[1:findfirst("NUMCYCLE", k).start - 1], "out.db" => joinpath(dir, "out.db"),
                    "stands.db" => joinpath(dir, "stands.db")) *
            "NUMCYCLE         5.0\nTHINBBA          2.0      40.0\nFMIn\nSIMFIRE          2.0     10.00         1      50.0\n" *
            "BURNREPT\nCARBREPT\nPOTFIRE\nEnd\nDATABASE\nSUMMARY\nPOTFIRDB\nBURNREDB\nCARBREDB\nEND\nECHOSUM\nPROCESS\nSTOP\n"
        write(joinpath(dir, "s.key"), k)
        FVSjl.run_keyfile(joinpath(dir, "s.key"); variant = _CR_VAR[v])
        d = SQLite.DB(joinpath(dir, "out.db"))
        jl = Dict(Int(r.Year) => Dict(String(c) => r[c] for c in propertynames(r))
                  for r in DBInterface.execute(d, "SELECT * FROM FVS_PotFire"))
        nbad = 0
        for g in rows
            (g["Variant"] == v && g["Stand"] == cn) || continue
            r = get(jl, parse(Int, g["Year"]), nothing); r === nothing && (nbad += 1; continue)
            for c in hdr[3:end]
                x = g[c]; y = r[String(c)]
                gx = tryparse(Float64, x)
                gx === nothing ? (string(y) == x || (nbad += 1)) : (Float32(y) == Float32(gx) || (nbad += 1))
            end
        end
        @test nbad == 0
    end
end
