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
#   ie_t1 ESCT1 cyc1 ITRN 2200 NTODO 1 NCLAS 1200 · sn_t1 (TALLY 1990, COMPRESS 1994 1200) · ak_t1 n/a (see below)
#   ie_t2_entry ESCT2 cyc2 2950/3000/2951 · ie_t2_mid cyc2 2901/3000/2871 · sn_t2_entry cyc1 2950/3000/2951
#   sn_t2_mid cyc1 2910/3000/2601 · tt_t2_entry cyc1 2950/3000/2951 · tt_t2_mid cyc1 2910/3000/2601
#   ak_t2_entry cyc1 2950/3000/2951 · ak_t2_mid cyc1 2904/3000/2701 · ie_rd_entry cyc1 1450/1500/1451 (COMPRESS 750)
#   tt_rd_mid cyc1 1410/1500/1151 (COMPRESS 750).
# Expectations: the oracle .sum data rows (FVS<v>_up, /workspace/.fvsup/oracles), synthetic stands from gen.py.
# (AK T1 is not here: the synthetic AK tally stand is already off WITHOUT any compress — a pre-existing AK tally gap.)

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
    ("ak_t2_entry", FVSjl.SoutheastAlaska(), "T2 ak/estab.f:1969 entry — NOAUTOES PLANT at 2950 recs"),
    ("ak_t2_mid",   FVSjl.SoutheastAlaska(), "T2 ak/estab.f:1969 mid — PLANT 3000 crosses at a later plot"),
    ("ie_rd_entry", FVSjl.InlandEmpire(),    "T2 with root disease (MXRR=IRRTRE=1500) entry + RDCMPR"),
    ("tt_rd_mid",   FVSjl.Teton(),           "T2 with root disease (MXRR=1500) mid + RDCMPR + RDESTB before ESCPRS"),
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
@testset "ie_t1: 2012 TreeList (TPA/DBH/Ht/PctCr per record) == live — pre-ESCPRS DENSE for the T1 ESTAB" begin
    dir = mktempdir(); stem = "ie_t1"
    out = String[]
    for ln in eachline(joinpath(_ESC_FX, stem * ".key"))
        startswith(ln, "TREEDATA") && append!(out, ["TREELIST           0", "DATABASE", "DSNOUT", "$stem.db", "TREELIDB           2", "END"])
        push!(out, ln)
    end
    write(joinpath(dir, stem * ".key"), join(out, "\n") * "\n")
    cp(joinpath(_ESC_FX, stem * ".tre"), joinpath(dir, stem * ".tre"))
    cd(() -> FVSjl.run_keyfile(stem * ".key"; variant = FVSjl.InlandEmpire(), output = :sum), dir)
    db = SQLite.DB(joinpath(dir, stem * ".db"))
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
