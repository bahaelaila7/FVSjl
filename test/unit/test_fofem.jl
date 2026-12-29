# FOFEM soil heating: fm_fofem against FVS's own C source, called directly (test/fixtures/fofem/make_goldens.py): random fuel beds, fuels
# that do or do not ignite, and both sides of every input limit with its message.
using Test, FVSjl

@testset "fm_fofem vs fire/fofem/*.c" begin
    for (n, l) in enumerate(eachline(joinpath(@__DIR__, "..", "fixtures", "fofem", "cases.txt")))
        bits, want = split(l, " | "; limit = 2)
        x = [reinterpret(Float32, parse(UInt32, b; base = 16)) for b in split(bits)]
        p = FVSjl.FofemInput(x[1:3]..., Tuple(x[4:7]), Tuple(x[8:11]), x[12:23]..., Int(x[24]), Int(x[25]), Int(x[28]), Int(x[30]))
        msg, tmp, d60, d275 = FVSjl.fm_fofem(p)
        got = msg == "" ? "T " * join(vcat(tmp, d60, d275), ' ') : "M " * replace(msg, "\n" => "\\n")
        @test (n, got) == (n, want)
    end
end
