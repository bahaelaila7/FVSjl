# What ADDTREES does with the answer file (.es2) of the outside program, vs FVSie_up (test/fixtures/addtrees/make_goldens.py, which lists
# the cases): the main report with its activity list, and whether the file is kept (strp,estb/esaddt.f; base/oprdat.f).
using Test, FVSjl

@testset "ADDTREES answer files vs live" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "addtrees")
    @testset "$c" for c in ("empty", "other", "none", "ok", "two", "noend")
        want = split(read(`gzip -dc $(joinpath(dir, "$c.out.gz"))`, String), '\n')
        mktempdir() do d
            cp(joinpath(dir, "addtrees.key"), joinpath(d, "addtrees.key")); cp(joinpath(dir, "..", "tiered", "ie", "stands.db"), joinpath(d, "stands.db"))
            es2 = joinpath(d, "addtrees_3356357010690_2011_IE.es2"); cp(joinpath(dir, "$c.es2.in"), es2)
            out = cd(() -> FVSjl.run_keyfile("addtrees.key"; variant = FVSjl.InlandEmpire(), output = :mainout), d)
            got = [rstrip(l) for l in split(out, '\n') if !occursin(r"RV:|VERSION|\d\d-\d\d-\d{4}", l)]
            while isempty(got[end]); pop!(got); end
            pushfirst!(got, "kept " * (isfile(es2) ? "True" : "False"))
            k = findfirst(i -> get(want, i, "") != get(got, i, ""), 1:max(length(want), length(got)))
            @test (k, k === nothing ? "" : get(got, k, "")) == (nothing, "")
        end
    end
end
