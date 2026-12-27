# ADDFILE with a unit number (vbase/initre.f option 22): keywords from another file, live FVSsn_up.
# Cases and generator: test/fixtures/addfile/make_goldens.py.
using Test, FVSjl
@testset "ADDFILE: keywords from another unit" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "addfile")
    for l in eachline(joinpath(dir, "rc.txt"))
        c = String(split(l)[1])
        got = mktempdir() do d
            for f in readdir(dir); (startswith(f, c * ".") && endswith(f, ".kcp")) && cp(joinpath(dir, f), joinpath(d, f)); end
            cp(joinpath(dir, c * ".key"), joinpath(d, "s.key")); cp(joinpath(dir, "sn.tre"), joinpath(d, "s.tre"))
            cd(() -> run_keyfile("s.key"; variant = FVSjl.Southern()), d)
        end
        @test [r for r in split(got, "\n") if occursin(r"^[12]", r)] == readlines(joinpath(dir, c * ".sum.save"))
    end
end
