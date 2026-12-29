# test_guide.jl — the guide says what the program does: tables, listings and printed text of the tutorials, the function reference, and the
# keyword list are what their generators write now (docs/build_tutorials.jl, tools/gen_api_page.jl), and the glossary has no broken entry.
using Test, FVSjl
module GuideTools
include(joinpath(@__DIR__, "..", "..", "docs", "build_tutorials.jl"))
include(joinpath(@__DIR__, "..", "..", "tools", "gen_api_page.jl"))
end
const _GUIDE = joinpath(@__DIR__, "..", "..", "docs", "guide")

@testset "guide" begin
    @test GuideTools.Tutorials.main(["--check"]) == 0
    @test GuideTools.ApiPage.main(["--check"]) == 0
    terms = [m[1] for m in eachmatch(r"^### (.+)$"m, read(joinpath(_GUIDE, "GLOSSARY.md"), String))]
    @test length(terms) > 80 && allunique(lowercase.(terms))
    ids = Set(replace(replace(lowercase(t), r"[^a-z0-9 _-]" => ""), ' ' => '-') for t in terms); bad = String[]
    for (d, _, fs) in walkdir(_GUIDE), f in fs
        endswith(f, ".md") || continue
        for m in eachmatch(r"GLOSSARY\.md#([^)\s]+)\)", read(joinpath(d, f), String)); m[1] in ids || push!(bad, "$f: $(m[1])"); end
    end
    @test isempty(bad)
end
