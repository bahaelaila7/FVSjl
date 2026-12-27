# Planting inside a cycle (PLANT 2, 3, 4 or 6 years after the cycle starts, 10-year cycles, no inventory trees): the summary
# table of every variant against the reference programs. Goldens: test/fixtures/plant_midcycle/gen.py.
# What it holds down: the age of a planted tree in ESSUBH counts from its own planting date and from the GENTIM that the
# PLANT before it left; the PLANTs are taken in date order; SN grows a new record for FINT-5 years; the dilation of the
# planted heights moves on from one replicate to the next (EM without the automatic establishment).
using Test, FVSjl

@testset "planting inside a cycle, against the reference programs" begin
    n = 0
    for blk in split(read(joinpath(@__DIR__, "..", "fixtures", "plant_midcycle", "goldens.txt"), String), "== "; keepempty = false)
        head, rest = split(blk, '\n'; limit = 2)
        v, c = split(head)
        key, gold = split(rest, "-- sum\n")
        kp = joinpath(mktempdir(), "k.key"); write(kp, key)
        got = FVSjl.run_keyfile(kp; variant = FVSjl.variant_from_code(uppercase(v)))
        rows(t) = [strip(l) for l in split(t, '\n') if !isempty(strip(l)) && !startswith(l, "-999")]
        @testset "$v $c" begin; @test rows(got) == rows(gold); end
        n += 1
    end
    @test n == 52
end
