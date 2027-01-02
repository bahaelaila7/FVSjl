# ADDFILE with a unit number (vbase/initre.f option 22): keywords from another file, live FVSsn_up.
# Cases and generator: test/fixtures/addfile/make_goldens.py. b_nested, an ADDFILE in an added file, ends with error FVS02 in FVS, which keeps one unit only;
# FVSjl goes back from each file to the one before: the run equals that of one file with all cards.
using Test, FVSjl
@testset "ADDFILE: keywords from another unit" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "addfile")
    for l in eachline(joinpath(dir, "rc.txt"))
        c = String(split(l)[1]); c == "b_nested" && continue
        got = mktempdir() do d
            for f in readdir(dir); (startswith(f, c * ".") && endswith(f, ".kcp")) && cp(joinpath(dir, f), joinpath(d, f)); end
            cp(joinpath(dir, c * ".key"), joinpath(d, "s.key")); cp(joinpath(dir, "sn.tre"), joinpath(d, "s.tre"))
            cd(() -> run_keyfile("s.key"; variant = FVSjl.Southern()), d)
        end
        @test [r for r in split(got, "\n") if occursin(r"^[12]", r)] == readlines(joinpath(dir, c * ".sum.save"))
    end
    mktempdir() do d
        k = read(joinpath(dir, "b_nested.key"), String); f(i) = read(joinpath(dir, "b_nested.$i.kcp"), String); card(u) = rpad("ADDFILE", 16) * "$u.0\n"
        flat = replace(replace(k, card(31) => f(1)), card(32) => f(2)); flat = replace(flat, card(32) => f(2))
        flat = replace(flat, r"OPEN .*\n.*\n" => ""); @test !occursin("ADDFILE", flat) && count("THINBBA", flat) == 2
        run(key) = cd(d) do
            write("s.key", key); cp(joinpath(dir, "sn.tre"), "s.tre"; force = true); for i in 1:2; write("b_nested.$i.kcp", f(i)); end
            [r for r in split(run_keyfile("s.key"; variant = FVSjl.Southern()), "\n") if occursin(r"^[12]", r)]
        end
        a = run(k); @test length(a) > 3 && a == run(flat)
    end
end
