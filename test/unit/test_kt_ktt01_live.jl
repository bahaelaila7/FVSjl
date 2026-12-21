# KT ktt01 (S248112) vs the live FVSkt_clean oracle: every .sum data row 1990-2050 must equal live.
# Locks the KT chain measured bit-exact on 2026-09-26: kt/cratet.f √D height dub + SMHTRG, htgf.f tripled-copy HTG,
# REGENT subcycle density feedback / IND1 walk / DNEW≥3 DUBSCR re-dub, crown.f OLDPCT/OBA/RDM1, cftopk.f KTFCTR.
using Test, FVSjl

@testset "KT ktt01 .sum == live FVSkt" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "kootenai", "ktt01live")
    gold = [l for l in readlines(joinpath(dir, "ktt01.live.sum")) if !startswith(l, "-999")]
    out = mktempdir()
    cp(joinpath(dir, "ktt01.key"), joinpath(out, "ktt01.key")); cp(joinpath(dir, "ktt01.tre"), joinpath(out, "ktt01.tre"))
    jl = cd(out) do
        [l for l in split(FVSjl.run_keyfile("ktt01.key"; variant = FVSjl.Kootenai(), output = :sum), '\n')
         if !isempty(strip(l)) && !startswith(l, "-999")]
    end
    @test length(jl) == length(gold)
    for (g, j) in zip(gold, jl)
        @test rstrip(j) == rstrip(g)
    end
end

# kt/cratet.f IERRCK (oracle patch fvs-13): upstream never initialises it, so once one species' √D crossover has no real
# root (STEP1≤0) it stays 1 for every later species (and, under -fno-automatic, every later stand). Synthetic stand:
# WP measured on H=5√D (STEP1<0 ⇒ IERRCK=1 dubbing the 3.5" WP), then WL measured on H=2+10√D — its unmeasured 4.0"/4.5"
# trees lie between SOLN (0.11) and SMDBH (5.84), so they take the √D dub (22 ft), not the linear one a leaked IERRCK
# forces (34 ft; jl with the leak: 1990 TopHt 31 vs 25). Golden from FVSkt_strict.
@testset "KT cratet IERRCK resets per species (.sum == strict FVSkt)" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "kootenai", "ierrck")
    gold = [rstrip(l) for l in readlines(joinpath(dir, "ierrck.live.sum")) if !isempty(strip(l))]
    out = mktempdir()
    cp(joinpath(dir, "ierrck.key"), joinpath(out, "ierrck.key")); cp(joinpath(dir, "ierrck.tre"), joinpath(out, "ierrck.tre"))
    jl = cd(out) do
        [rstrip(l) for l in split(FVSjl.run_keyfile("ierrck.key"; variant = FVSjl.Kootenai(), output = :sum), '\n')
         if !isempty(strip(l)) && !startswith(l, "-999")]
    end
    @test jl == gold
end
