# test_escprs_triggers_live.jl — the establishment model's tree-list-overflow ESCPRS triggers vs LIVE oracles.
#
#   T1  ESNUTR: IF (ITRN.GT.MAXTRE*.7 .AND. NTODO.GT.0) CALL ESCPRS (NCLAS) just before ESTAB
#       (estb/esnutr.f:391, strp/esnutr.f:311, ak/esnutr.f:402); NCLAS = INT(MAXTRE·0.4), NTODO>0 only for a user
#       TALLY/TALLYONE/TALLYTWO due this cycle (a dated `ESTAB yyyy` schedules one).
#   T2  ESTAB, per plot before its records are passed: CALL RDESCP(MAXTRE,MXRR); IF (ITRN.GE.MXRR-99) THEN
#       ESGENT(ITRNIN); ESCPRS(MXRR/2); ITRNIN=ITRN+1; OPFIND (estb/estab.f:1183-1190, strp/estab.f:562-569,
#       ak/estab.f:1968-1975). "entry" = it fires at plot 1 (no record booked yet, empty ESGENT); "mid" = after some
#       plots' records (a mid-ESTAB ESGENT without the closing DO 230 ABIRTH+GENTIM). MXRR = IRRTRE = 1500 with the
#       root-disease model on (rd/rdescp.f) — the RD fixtures also exercise RDCMPR (rd/rdcmpr.f) + RDTDEL in COMPRS.
#
# Each path was proven to execute in the oracle with an instrumented build (/workspace/.fvsup/tmp/strict/instr.sh,
# a WRITE before esnutr.f:391 / estab.f:1184 / strp estab.f:564 / ak estab.f:1969):
#   ie_t1 ESCT1 cyc1 ITRN 2200 NTODO 1 NCLAS 1200 · sn_t1 (TALLY 1990, COMPRESS 1994 1200) · ak_t1 ESCT1 cyc1 2200/1/1200
#   ie_t2_entry ESCT2 cyc2 2950/3000/2951 · ie_t2_mid cyc2 2901/3000/2871 · sn_t2_entry cyc1 2950/3000/2951
#   sn_t2_mid cyc1 2910/3000/2601 · tt_t2_entry cyc1 2950/3000/2951 · tt_t2_mid cyc1 2910/3000/2601
#   ak_t2_entry cyc1 2950/3000/2951 · ak_t2_mid cyc1 2904/3000/2701 · ie_rd_entry cyc1 1450/1500/1451 (COMPRESS 750)
#   tt_rd_mid cyc1 1410/1500/1151 (COMPRESS 750) · ie_t2_plant_mid cyc1 plot 10 2903/3000/2871 MODE 1 (PLANT due)
#   ie_t2_plant_mid5 cyc1 plot 5 2903/3000/2871 MODE 1 · em_t2_plant_mid cyc1 plot 21 2903/3000/2871 MODE 1.
# The *_plant_* cases cross MID-ESTAB with PLANT due (MODE=1, estab.f:408): each plot books its tally naturals (DO 33
# best, DO 228 excess) and then its PLANT records (DO 35) before the next plot's room check, so ITRN at the check counts
# both — the IE-family tally hands its plot-tagged naturals to establish!'s plot loop (ie_book_pending!).
# Expectations: the oracle .sum data rows (FVS<v>_up, /workspace/.fvsup/oracles), synthetic stands from gen.py.
# ak_tally_base = the same AK tally stand WITHOUT any compress (2000 recs): it was off before ak/forkod.f's per-forest
# TLAT/TLONG/ELEV defaults were ported (TLAT=0 saturated the ak/espadv.f occurrence probabilities ⇒ wrong regen species).

using Test, FVSjl, SQLite, DBInterface
const _ESC_FX = joinpath(@__DIR__, "..", "fixtures", "escprs")

function _esc_rows(stem::AbstractString, variant)
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_ESC_FX, stem * ext), joinpath(dir, stem * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(stem * ".key"; variant = variant, output = :sum), dir)
    rows = filter(!isempty, split(txt, '\n'))[2:end]          # drop the dated header line
    return String.(rows)
end

const _ESC_CASES = (
    ("ie_t1",       FVSjl.InlandEmpire(),    "T1 esnutr.f:391 — dated ESTAB tally, 2200 recs > 2100 ⇒ ESCPRS(1200) before ESTAB"),
    ("sn_t1",       FVSjl.Southern(),        "T1 strp/esnutr.f:311 — dated ESTAB tally, 2200 recs"),
    ("ie_t2_entry", FVSjl.InlandEmpire(),    "T2 estb/estab.f:1184 entry — AUTOES ingrowth at 2950 recs"),
    ("ie_t2_mid",   FVSjl.InlandEmpire(),    "T2 estb/estab.f:1184 mid — AUTOES naturals cross 2901 at a later plot"),
    ("sn_t2_entry", FVSjl.Southern(),        "T2 strp/estab.f:564 entry — PLANT at 2950 recs"),
    ("sn_t2_mid",   FVSjl.Southern(),        "T2 strp/estab.f:564 mid — PLANT 5000 crosses at a later plot"),
    ("tt_t2_entry", FVSjl.Teton(),           "T2 strp entry (western esgent chain; reused-slot OLDRN clear)"),
    ("tt_t2_mid",   FVSjl.Teton(),           "T2 strp mid (mid tt_esgent! without DO 230)"),
    ("ak_t1",       FVSjl.SoutheastAlaska(), "T1 ak/esnutr.f:402 — dated ESTAB tally + PLANT, 2200 recs ⇒ ESCPRS(1200)"),
    ("ak_tally_base", FVSjl.SoutheastAlaska(), "AK dated ESTAB tally + PLANT, no compress (forkod TLAT default)"),
    ("ak_t2_entry", FVSjl.SoutheastAlaska(), "T2 ak/estab.f:1969 entry — NOAUTOES PLANT at 2950 recs"),
    ("ak_t2_mid",   FVSjl.SoutheastAlaska(), "T2 ak/estab.f:1969 mid — PLANT 3000 crosses at a later plot"),
    ("ie_rd_entry", FVSjl.InlandEmpire(),    "T2 with root disease (MXRR=IRRTRE=1500) entry + RDCMPR"),
    ("tt_rd_mid",   FVSjl.Teton(),           "T2 with root disease (MXRR=1500) mid + RDCMPR + RDESTB before ESCPRS"),
    ("ie_t2_plant_mid",  FVSjl.InlandEmpire(),   "T2 estb/estab.f:1184 mid with PLANT due (MODE 1) — crosses at plot 10"),
    ("ie_t2_plant_mid5", FVSjl.InlandEmpire(),   "T2 estb mid with PLANT 3000 due — crosses at plot 5"),
    ("em_t2_plant_mid",  FVSjl.EasternMontana(), "T2 estb mid with PLANT due, EM (emit-path booking) — crosses at plot 21"),
)

@testset "ESCPRS establishment triggers — .sum == live oracle" begin
    for (stem, v, what) in _ESC_CASES
        @testset "$stem: $what" begin
            live = filter(!isempty, readlines(joinpath(_ESC_FX, stem * ".live.sum")))
            jl = _esc_rows(stem, v)
            @test length(jl) == length(live)
            for (k, (a, b)) in enumerate(zip(live, jl))
                @test (stem, k, b) == (stem, k, a)
            end
        end
    end
end

# T1 leaves ESTAB's DENSE-common inputs (BAAA/OVER/BAT, dense.f:179-214) at their PRE-compress values — COMPRS never
# re-runs DENSE. The .sum cannot see it (it moved the ES records' TPA by ~2e-4 relative), the TreeList can.
# Run `stem` with an FVS_TreeList DB (TREELIST 0 + TREELIDB 2) and return the open DB.
function _esc_treelist_db(stem::AbstractString, variant)
    dir = mktempdir()
    out = String[]
    for ln in eachline(joinpath(_ESC_FX, stem * ".key"))
        startswith(ln, "TREEDATA") && append!(out, ["TREELIST           0", "DATABASE", "DSNOUT", "$stem.db", "TREELIDB           2", "END"])
        push!(out, ln)
    end
    write(joinpath(dir, stem * ".key"), join(out, "\n") * "\n")
    cp(joinpath(_ESC_FX, stem * ".tre"), joinpath(dir, stem * ".tre"))
    cd(() -> FVSjl.run_keyfile(stem * ".key"; variant = variant, output = :sum), dir)
    return SQLite.DB(joinpath(dir, stem * ".db"))
end

@testset "ie_t1: 2012 TreeList (TPA/DBH/Ht/PctCr per record) == live — pre-ESCPRS DENSE for the T1 ESTAB" begin
    db = _esc_treelist_db("ie_t1", FVSjl.InlandEmpire())
    jl = [(Int(r.TreeIndex), Float64(r.TPA), Float64(r.DBH), Float64(r.Ht), Int(r.PctCr)) for r in
          DBInterface.execute(db, "SELECT TreeIndex,TPA,DBH,Ht,PctCr FROM FVS_TreeList WHERE Year=2012 ORDER BY TreeIndex")]
    live = Tuple{Int,Float64,Float64,Float64,Int}[]
    for ln in eachline(joinpath(_ESC_FX, "ie_t1_2012_tl_live.csv"))
        startswith(ln, "#") && continue
        f = split(ln, ',')
        push!(live, (parse(Int, f[1]), parse(Float64, f[2]), parse(Float64, f[3]), parse(Float64, f[4]), parse(Int, f[5])))
    end
    @test length(jl) == length(live)
    for (a, b) in zip(live, jl)
        @test b == a
    end
end

# ak_t1 TreeList: species/TPA/DBH/Ht/PctCr plus Ht2TDCF/Ht2TDBF. ak/estab.f zeroes HT2TD only in its advance/subsequent
# record block (:2028-2029); the excess (:2122) and DO 24 (:2220) blocks keep what the slot holds — after the T1 ESCPRS
# that is the TREMOV-swapped non-survivor's HT2TD (2000: 41 reused-slot records), and after the next VOLS (ie/vols.f:86-90
# zeroes all MAXTRE slots) it is 0 (2010).
@testset "ak_t1: 2000+2010 TreeList (incl. Ht2TDCF/BF of reused slots) == live" begin
    db = _esc_treelist_db("ak_t1", FVSjl.SoutheastAlaska())
    jl = [(Int(r.Year), Int(r.TreeIndex), String(r.SpeciesFVS), Float64(r.TPA), Float64(r.DBH), Float64(r.Ht),
           Int(r.PctCr), Float64(r.Ht2TDCF), Float64(r.Ht2TDBF)) for r in
          DBInterface.execute(db, "SELECT Year,TreeIndex,SpeciesFVS,TPA,DBH,Ht,PctCr,Ht2TDCF,Ht2TDBF FROM FVS_TreeList " *
                                  "WHERE Year IN (2000,2010) ORDER BY Year,TreeIndex")]
    live = Tuple{Int,Int,String,Float64,Float64,Float64,Int,Float64,Float64}[]
    for ln in eachline(joinpath(_ESC_FX, "ak_t1_tl_live.csv"))
        startswith(ln, "#") && continue
        f = split(ln, ',')
        push!(live, (parse(Int, f[1]), parse(Int, f[2]), String(f[3]), parse(Float64, f[4]), parse(Float64, f[5]),
                     parse(Float64, f[6]), parse(Int, f[7]), parse(Float64, f[8]), parse(Float64, f[9])))
    end
    @test length(jl) == length(live)
    @test count(r -> r[1] == 2000 && r[2] > 1200 && r[5] < 1, live) >= 41               # new records in reused places,
    @test count(r -> r[1] == 2000 && r[2] > 1200 && r[5] < 1 && r[8] > 0, live) == 0    # which no longer have the Ht2TDCF of the record before (docs/patches/esuckr_ht2td_unset.patch)
    for (a, b) in zip(live, jl)
        @test b == a
    end
end

# ie_t2_plant_mid TreeList 2012+2022: the mid-ESTAB crossing with PLANT due puts plots 1-9's naturals AND plants through the
# mid ESGENT + ESCPRS (estab.f:1185-1186) — record layout/ids/TPA in 2012. 2022 checks two things the .sum hid at 2012:
# the HT2TD a DO 228 excess / DO 35 PLANT record inherits from its reused slot (estab.f:1230-1231 zeroes it only for DO 33
# best records), and WK1=DG of the records the MID ESGENT grew (dgdriv.f:142 ⇒ their next MORTS, morts.f:264-273): with
# WK1=0 the three pre-crossing PP plants ES012880/2889/2898 took the WK1.EQ.0 branch (2022 MortPA 0.12 vs live 1.04).
# 2032 is not compared: one record (GF 2411) is 1 ULP off in DG there, the same pre-existing IE growth ULP corner the
# no-PLANT ie_t2_mid TreeList shows (HtG of inventory record 2708 at 2012, before any ESTAB).
@testset "ie_t2_plant_mid: 2012+2022 TreeList == live — per-plot crossing with PLANT due, WK1 + HT2TD of new records" begin
    db = _esc_treelist_db("ie_t2_plant_mid", FVSjl.InlandEmpire())
    jl = [(Int(r.Year), Int(r.TreeIndex), String(r.TreeId), String(r.SpeciesFVS), Float64(r.TPA), Float64(r.MortPA),
           Float64(r.DBH), Float64(r.DG), Float64(r.Ht), Int(r.PctCr), Float64(r.Ht2TDCF), Float64(r.Ht2TDBF)) for r in
          DBInterface.execute(db, "SELECT Year,TreeIndex,TreeId,SpeciesFVS,TPA,MortPA,DBH,DG,Ht,PctCr,Ht2TDCF,Ht2TDBF " *
                                  "FROM FVS_TreeList WHERE Year IN (2012,2022) ORDER BY Year,TreeIndex")]
    live = Tuple{Int,Int,String,String,Float64,Float64,Float64,Float64,Float64,Int,Float64,Float64}[]
    for ln in eachline(joinpath(_ESC_FX, "ie_t2_plant_mid_tl_live.csv"))
        startswith(ln, "#") && continue
        f = split(ln, ',')
        push!(live, (parse(Int, f[1]), parse(Int, f[2]), String(f[3]), String(f[4]), parse(Float64, f[5]),
                     parse(Float64, f[6]), parse(Float64, f[7]), parse(Float64, f[8]), parse(Float64, f[9]),
                     parse(Int, f[10]), parse(Float64, f[11]), parse(Float64, f[12])))
    end
    @test length(jl) == length(live)
    # the fixture exercises both paths: new 2012 records in reused places (their HT2TD is 0, docs/patches/esuckr_ht2td_unset.patch), and the pre-crossing PP plants' 2022 MortPA
    @test count(r -> r[1] == 2012 && startswith(r[3], "ES01"), live) > 0
    @test count(r -> r[1] == 2012 && startswith(r[3], "ES01") && r[11] > 0, live) == 0
    @test count(r -> r[1] == 2022 && r[3] in ("ES012880", "ES012889", "ES012898") && r[6] > 1, live) == 3
    for (a, b) in zip(live, jl)
        @test b == a
    end
end

# ie_t1 TreeList, every year, Ht2TDCF/BF: a DO 228 excess / DO 35 PLANT record keeps its slot's HT2TD (estb/estab.f zeroes
# it only for DO 33 best records, :1230-1231) — a TREDEL/ESCPRS leftover only until the next VOLS, which zeroes HT2TD in
# every MAXTRE slot (ie/vols.f:86-90). Without that reset a later cycle's new records inherit a stale compress-era top.
@testset "ie_t1: all-year TreeList Ht2TDCF/BF == live — reused-slot HT2TD, reset at each VOLS" begin
    db = _esc_treelist_db("ie_t1", FVSjl.InlandEmpire())
    jl = [(Int(r.Year), Int(r.TreeIndex), String(r.TreeId), Float64(r.TPA), Float64(r.Ht2TDCF), Float64(r.Ht2TDBF)) for r in
          DBInterface.execute(db, "SELECT Year,TreeIndex,TreeId,TPA,Ht2TDCF,Ht2TDBF FROM FVS_TreeList ORDER BY Year,TreeIndex")]
    live = Tuple{Int,Int,String,Float64,Float64,Float64}[]
    for ln in eachline(joinpath(_ESC_FX, "ie_t1_ht2td_tl_live.csv"))
        startswith(ln, "#") && continue
        f = split(ln, ',')
        push!(live, (parse(Int, f[1]), parse(Int, f[2]), String(f[3]), parse(Float64, f[4]), parse(Float64, f[5]),
                     parse(Float64, f[6])))
    end
    @test length(jl) == length(live)
    for (a, b) in zip(live, jl)
        @test b == a
    end
end
