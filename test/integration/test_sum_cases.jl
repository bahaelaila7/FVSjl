# Small keyword files whose summary is compared with FVS{v}_up (test/fixtures/sum_cases, make_goldens.py):
# *_pvref*: STDINFO with a habitat code and the code of the list it comes from (field 7) on Region 6 forests of CA, OC, NC and SO: PVREF6 finds the
#   variant's plant association ({ca,nc,so}/habtyp.f), whose site index and SDI maximum the stand grows with.
# ie_no_trees: a stand without trees has size and stocking class 0 when its forest type is given for the whole run (stkval.f:360-362, fortyp.f:190),
#   and the apostrophes of its ids become blanks (dbscase.f:255-258).
using Test, FVSjl

@testset "summaries of small keyword files" begin
    fix = joinpath(@__DIR__, "..", "fixtures", "sum_cases")
    # the heading of a stand without the version, date and time at its end
    rows(t) = [startswith(l, "-999") ? l[1:59] * l[80:end] : rstrip(l) for l in split(t, '\n') if !isempty(strip(l))]
    for f in filter(endswith(".key"), readdir(fix))
        c = f[1:end-4]; d = mktempdir()
        for x in ("key", "tre"); p = joinpath(fix, "$c.$x"); isfile(p) && cp(p, joinpath(d, "$c.$x")); end
        sum = cd(() -> FVSjl.run_keyfile(f; variant = variant_from_code(uppercase(c[1:2]))), d)
        @test (c, rows(sum)) == (c, rows(read(joinpath(fix, "$c.sum"), String)))
    end
end
