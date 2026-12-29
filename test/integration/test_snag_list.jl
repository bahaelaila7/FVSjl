# test_snag_list.jl — the text file of FMIN's SNAGOUT (fmsout.f): file name and unit, report years, headings, SNAGOUDB 2, metric units, two stands.
# Cases and goldens (live FVS): test/fixtures/snag_list/make_goldens.py.
using Test, FVSjl

const _SNL_DIR = joinpath(@__DIR__, "..", "fixtures", "snag_list")

@testset "snag list text file vs live" begin
    cases = sort([f[1:end-7] for f in readdir(_SNL_DIR) if endswith(f, ".key.in")])
    @test length(cases) == 7
    for c in cases
        d = mktempdir(); v = c[1:2]
        cp(joinpath(_SNL_DIR, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db")); cp(joinpath(_SNL_DIR, "$c.key.in"), joinpath(d, "s.key"))
        cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
        got = join("==== $f\n" * read(joinpath(d, f), String) for f in sort(readdir(d)) if !(endswith(f, ".db") || f in ("s.key", "s.sum")))
        want = read(`gzip -dc $(joinpath(_SNL_DIR, "$c.txt.gz"))`, String)
        x, y = split(got, '\n'), split(want, '\n')
        k = findfirst(i -> get(x, i, nothing) != get(y, i, nothing), 1:max(length(x), length(y)))
        k === nothing || println(c, " line ", k, "\n  live ", get(y, k, "(end)"), "\n  jl   ", get(x, k, "(end)"))
        @test k === nothing
        rm(d; recursive = true, force = true)
    end
end
