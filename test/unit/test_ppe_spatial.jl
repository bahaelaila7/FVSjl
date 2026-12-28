# Borders between stands: 60 cases of NEIGHBOR records in any order, a pair given twice, names that are no stand's, and several parts of one stand,
# against the 2014 routines spnbrd.f, c26srt.f, spnbex.f and spnbbd.f (test/fixtures/ppe/spnb_drv.f linked with their objects:
# drv < spnb.txt > spnb.ref). FVS sees only some of a stand's parts as such: K in spnbex.f counts on over the next stands.
using Test, FVSjl

@testset "PPE: stand borders" begin
    F = FVSjl; d = joinpath(@__DIR__, "..", "fixtures", "ppe"); out = String[]
    io = open(joinpath(d, "spnb.txt"))
    while !eof(io)
        h = readline(io); n = parse(Int, h[6:10]); ids = [rpad(readline(io), 26) for _ in 1:n]
        sp = F.PpeSpace(); nrec, irc = F.spnbrd!(sp, parse(Float32, h[11:20]), () -> eof(io) ? nothing : readline(io))
        srt = zeros(Int, n); F.ppe_index_qsort!(srt, ids; lseq = true)
        push!(out, "CASE" * join(lpad.((nrec, irc, F.ppe_spnbex!(sp, ids, srt)), 5)))
        for i in 1:n, j in 1:n
            x = F.ppe_spnbbd(sp, i, j)
            x === nothing || push!(out, lpad(i, 5) * lpad(j, 5) * chomp(F.ffmt("(F10.2)", x)))
        end
    end
    close(io); ref = readlines(joinpath(d, "spnb.ref"))
    @test count(startswith("CASE"), ref) == 60 && length(ref) == 456
    @test out == ref
end
