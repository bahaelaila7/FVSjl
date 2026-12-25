# test_orgoff.jl — ORGANON ORGOFF (vorganon/orin.f:700, LORGANON=.FALSE.) for OC and OP vs the strict oracles.
#
# Under ORGOFF:
#   - CRATET skips the ORGANON PREPARE ({oc,op}/cratet.f:146/139 GO TO 261);
#   - DGDRIV skips the whole ORGANON sequence (dgdriv.f:172/167 GO TO 262), so IORG stays 0 for every record;
#   - every IORG=1 branch (crown, htgf, regent, morts) is dead, and the crown ICRI<10 bumps (crown.f:385/429) apply to
#     every tree.
# Fixtures:
#   (1) the shipped oct01/opt01 keys with an ORGANON/ORGOFF/END block in each stand;
#   (2) the 10 OC + 10 OP tiered FIA stands (test/fixtures/tiered/{oc,op}/stands.db), NUMCYCLE 10 + ORGOFF, goldens
#       test/fixtures/orgoff_fia = FVSoc_up/FVSop_up .sum (2026-12-23).
# Set (2) catches each of: no crown <10 bumps (2 OC stands), PREPARE not skipped (7), and no op/morts.f PASS loop
# (1 dense OP seedling stand, 34k TPA).
# The OC key leaves out oct01's ORGANON-on "FFE TEST" stand: after it, live FVS reads that stand's stale MORTEXP in the
# next ORGOFF stand (upstream report fvs-16); FVSjl, like FVS on the stand alone, does not.

using Test, FVSjl

const _ORGOFF_DIR = joinpath(@__DIR__, "..", "harness", "scenarios")
const _ORGOFF_SHIPPED = "/workspace/ForestVegetationSimulator/tests"
_orgoff_rows(t) = [split(strip(l)) for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", strip(l))]

@testset "ORGANON ORGOFF vs strict oracle (OC, OP)" begin
    for (name, v, shipped) in (("orgoff_oc", FVSjl.OregonCoast(), "FVSoc/oct01.tre"),
                               ("orgoff_op", FVSjl.Olympic(), "FVSop/opt01.tre"))
        key = joinpath(_ORGOFF_DIR, name * ".key"); sav = joinpath(_ORGOFF_DIR, name * ".sum.save")
        tre = joinpath(_ORGOFF_DIR, name * ".tre")
        !isfile(tre) && isfile(joinpath(_ORGOFF_SHIPPED, shipped)) && cp(joinpath(_ORGOFF_SHIPPED, shipped), tre)
        if !isfile(key) || !isfile(sav) || !isfile(tre)
            @test_skip "$name fixture not available"
            continue
        end
        @testset "$name" begin
            jl = _orgoff_rows(FVSjl.run_keyfile(key; variant = v))
            ft = _orgoff_rows(read(sav, String))
            @test length(jl) == length(ft) > 0
            @test all(jl[k] == ft[k] for k in 1:min(length(jl), length(ft)))
            # non-vacuous: the same key with ORGANON on projects differently
            on = joinpath(mktempdir(), name * ".key")
            write(on, replace(read(key, String), r"ORGANON\nORGOFF\nEND\n" => ""))
            cp(tre, replace(on, ".key" => ".tre"))
            @test _orgoff_rows(FVSjl.run_keyfile(on; variant = v)) != jl
        end
    end
end

const _ORGOFF_FIA = joinpath(@__DIR__, "..", "fixtures", "orgoff_fia")
const _ORGOFF_TIERED = joinpath(@__DIR__, "..", "fixtures", "tiered")

@testset "ORGANON ORGOFF on FIA stands vs strict oracle (10 OC + 10 OP)" begin
    if !isdir(_ORGOFF_FIA)
        @test_skip "orgoff_fia goldens not available"
    else
        for sav in sort(filter(f -> endswith(f, ".sum.save"), readdir(_ORGOFF_FIA)))
            v, cn = split(replace(sav, ".sum.save" => ""), "_"; limit = 2)
            db = joinpath(_ORGOFF_TIERED, v, "stands.db")
            isfile(db) || (@test_skip "$v stands.db missing"; continue)
            key = joinpath(mktempdir(), "$cn.key")
            write(key, """
STDIDENT
$cn
DATABASE
DSNin
$(abspath(db))
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE        10.0
ORGANON
ORGOFF
END
ECHOSUM
PROCESS
STOP
""")
            @testset "$v $cn" begin
                jl = _orgoff_rows(FVSjl.run_keyfile(key; variant = v == "oc" ? FVSjl.OregonCoast() : FVSjl.Olympic()))
                ft = _orgoff_rows(read(joinpath(_ORGOFF_FIA, sav), String))
                @test length(jl) == length(ft) > 0
                @test all(jl[k] == ft[k] for k in 1:min(length(jl), length(ft)))
            end
        end
    end
end
