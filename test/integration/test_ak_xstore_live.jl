# AK cross-stand XSTORE (ak/estab.f:1121-1122): a no-stock TALLYONE writes no draw, so the stand's continuation tally reads
# the previous stand's XSTORE (never reset per stand). Goldens: test/fixtures/ak_xstore/make_goldens.py (FVSak_up only).
using Test, FVSjl

const _AKX_DIR = joinpath(@__DIR__, "..", "fixtures", "ak_xstore")
_akx_rows(t) = [l for l in split(t, '\n') if occursin(r"^\s*(19|20)\d\d ", l)]

@testset "AK XSTORE carries across stands vs FVSak_up" begin
    tre = rstrip(read(joinpath(_AKX_DIR, "stand.tre"), String), '\n') * "\n"
    got = Dict{String,Vector{String}}()
    for (case, t) in (("alone", tre), ("after", tre * "-999\n" * tre))
        gold = _akx_rows(read(joinpath(_AKX_DIR, case * ".sum.save"), String))
        jl = mktempdir() do td
            cp(joinpath(_AKX_DIR, case * ".key.in"), joinpath(td, "c.key"))
            write(joinpath(td, "c.tre"), t)
            cd(() -> _akx_rows(FVSjl.run_keyfile("c.key"; variant = FVSjl.SoutheastAlaska())), td)
        end
        got[case] = jl
        @testset "$case" begin
            @test length(gold) == (case == "alone" ? 4 : 8)
            @test jl == gold
        end
    end
    # the carry is visible: stand S2 differs alone vs after S1 (2010 TPA 142 vs 190)
    @test got["alone"] != got["after"][5:8]
end
