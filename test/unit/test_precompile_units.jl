# src/precompile.jl: compiled code of single variants. The compilation itself (minutes) is tried in the container test, test/app/container.sh.
using Test, FVSjl
@testset "units of variants" begin
    codes = FVSjl.VARIANT_CODES
    @test length(codes) == 24 && all(v -> FVSjl.variant_code(variant_from_code(String(v))) == v, codes)
    ids = [Base.UUID(FVSjl._unit_uuid(v)) for v in codes]                    # valid and different
    @test allunique(ids) && all(id -> endswith(string(id), r"[0-9a-f]{4}"), ids)
    @test FVSjl._unit_code("sn") == "SN" == FVSjl._unit_code(Southern())
    @test_throws "There is no variant XX" load_variant("XX")
    @test_throws "There is no variant XX" prepare_variant("XX")
    @test issubset(FVSjl.prepared_variants(), codes)
    free = setdiff(codes, FVSjl.prepared_variants())
    isempty(free) || @test !load_variant(first(free))                        # nothing stored: the run compiles it
    # the list of the shell script is the same
    m = match(r"^known=\" (.*) \"$"m, read(joinpath(@__DIR__, "..", "..", "bin", "fvsjl"), String))
    @test split(m[1]) == codes
end
