# test_west_tail4.jl — west-tail round 4, each fix checked against LIVE Fortran goldens in test/fixtures/west_tail4
# (goldens dumped from the oracle's out.db). Float32 bits / exact integers.
module WestTail4Test
using FVSjl, Test, SQLite, DBInterface
include(joinpath(@__DIR__, "..", "harness", "tiered", "tiered_runner.jl"))

const _W4_FX = joinpath(@__DIR__, "..", "fixtures", "west_tail4")

"Run west_tail4/<name>.key against west_tail4/<name>.stands.db for `variant`; returns the jl output DB path."
function _w4_run(name::AbstractString, variant)
    dir = mktempdir(); cp(joinpath(_W4_FX, "$(name).stands.db"), joinpath(dir, "stands.db"))
    key = [l == "out.db" ? joinpath(dir, "out.db") : l == "stands.db" ? joinpath(dir, "stands.db") : l
           for l in readlines(joinpath(_W4_FX, "$(name).key"))]
    write(joinpath(dir, "s.key"), join(key, '\n'))
    FVSjl.run_keyfile(joinpath(dir, "s.key"); variant = variant)
    return joinpath(dir, "out.db")
end

# BC V2 (LV2ATV) LSTART crown dub, canada/bc/crown.f. A V2 stand (KAM MSxk/01 -> MSdk/01) with half the inventory
# crowns blank: D<3in records go to label 58 (crown.f:578-597) = DUBSCR(LV2ATV) (bc/dubscr.f:62-69, RANN-bounded
# BACHLO error), larger ones get the PARM exp-form ICRI plus BACHLO(XCR,CRSD=6.35) (crown.f:510-512, CRSD crown.f:654),
# in the DO 70/DO 60 IND1 order. Label 58 also overwrites the species' XCRCON with CRCON+CRLNCCF*LOG(RELDEN)
# (crown.f:580; CRLNCCF=0 on V2), so every later large tree of that species is dubbed without the PARM(1..6) terms.
# Before: no V2 dub at all (D<3 kept 0, no BACHLO), and 273 of the 770 dubbed crowns were 40-50 points low.
# Golden: FVSbc_dbfix (/workspace/.bcwork/dbfix) cycle-0 FVS_TreeList_Metric PctCr, all 1540 records.
@testset "BC V2 LSTART crown dub: DUBSCR(LV2ATV), BACHLO error, label-58 XCRCON overwrite (bc/crown.f:510,580; dubscr.f)" begin
    db = _w4_run("bc_v2blank", FVSjl.BritishColumbia())
    gold = Dict{String,Int}()
    for l in readlines(joinpath(_W4_FX, "bc_v2blank.cyc0_PctCr.csv"))[2:end]
        a, b = split(l, ','); gold[a] = parse(Int, b)
    end
    d = SQLite.DB(db)
    jl = Dict(strip(String(r.TreeId)) => Int(r.PctCr)
              for r in DBInterface.execute(d, "SELECT TreeId, PctCr FROM FVS_TreeList_Metric WHERE Year = 2020"))
    SQLite.close(d)
    @test length(jl) == length(gold) == 1540
    bad = [k for (k, v) in gold if get(jl, k, -1) != v]
    @test isempty(bad)
end

# a tiered fixture case (goldens = the live oracle's, test/fixtures/tiered/<v>) compared whole, every .sum and DBS cell
function _w4_case(v, cn, r)
    txt, db, crashed, err = run_case(v, cn, r; dir = mktempdir())
    return (crashed = crashed, ms = crashed ? Mismatch[] : compare_case(v, cn, r, txt, db))
end

# kt/regent.f:620 `D=DBH(K)` at the end of each triple pass carries into the next copy (no re-read at GO TO 18, :663):
# copy 1 of a central whose HK<4.5 DBH was direct-set grows its DDS/DG from that new DBH. FVSkt relink (update.f,
# clauestb.f writes): copy 18 DG 3E5BF0DB live vs jl 3E5BF0DC (D=0.1) ⇒ FVS_Climate GF BA 2020 / GrowthMult 2030.
@testset "KT REGENT triple pass carries D=DBH(K) into the next copy (kt/regent.f:620,663)" begin
    c = _w4_case("KT", "1627650292290487", "climate")
    @test !c.crashed
    @test isempty(c.ms)
end

# so/bratio.f:108 juniper (sp 11) BRATIO = 0.9002 - 0.3089*(1/TEMD): the reciprocal is rounded first. jl's 0.3089/TEMD was
# 1 ULP off at DBH 0x410366C0 (FVSso dgdriv.f relink: D 40E2B0B3 live / 40E2B0B2 jl, WK2 1 ULP) => TreeList DG/TCuFt 2048
# and FVS_RD_Sum Live_Merch_CuFt 2058.
@testset "SO juniper BRATIO 0.9002-0.3089*(1/TEMD) (so/bratio.f:108)" begin
    for r in ("none", "rootdis")
        c = _w4_case("SO", "645126898126144", r)
        @test !c.crashed
        @test isempty(c.ms)
    end
end

# FVS keeps input-dead records at IREC2..MAXTRE, so a slot TREDEL frees keeps its last occupant's FMOLDC OLDHT/OLDCRL and
# FMSDIT-scaled OLDCRW, and an ESTAB record booked there inherits them at the next FMSDIT (fmsdit.f:103-119). jl's dead
# block (t.n+1:t.n+ndead) slid over those slots and wiped them. FVSak fmsdit.f relink, 10706662010497 salvage 2037
# record 280: OLDHT 1.6344 OLDCRL 1.3239 OLDCRW(1) 6.629e-4 live vs 0 jl => OLDCRW 2.74e-5 => FMEFF PBRNCR => Pot_Smoke_Mod.
@testset "Dead-record moves keep the slot's stale FMOLDC/OLDCRW fields (fmsdit.f:103-119, fminit.f:970)" begin
    c = _w4_case("AK", "10706662010497", "salvage")
    @test !c.crashed
    @test isempty(c.ms)
end

end # module
