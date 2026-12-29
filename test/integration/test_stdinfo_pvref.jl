# STDINFO with a habitat code and the code of the list it comes from (field 7) on Region 6 forests of CA, OC, NC and SO: PVREF6 finds the variant's
# plant association ({ca,nc,so}/habtyp.f), whose site index and SDI maximum the stand grows with. Against FVS{v}_up (make_goldens.py).
using Test, FVSjl

@testset "STDINFO: habitat code with its reference code" begin
    fix = joinpath(@__DIR__, "..", "fixtures", "stdinfo_pvref")
    rows(t) = [rstrip(l) for l in split(t, '\n') if length(l) > 20][2:end]       # without the heading, which has the date
    for f in filter(endswith(".key"), readdir(fix))
        c = f[1:end-4]; d = mktempdir()
        for x in ("key", "tre"); cp(joinpath(fix, "$c.$x"), joinpath(d, "$c.$x")); end
        sum = cd(() -> FVSjl.run_keyfile(f; variant = variant_from_code(uppercase(c[1:2]))), d)
        @test (c, rows(sum)) == (c, rows(read(joinpath(fix, "$c.sum"), String)))
    end
end
