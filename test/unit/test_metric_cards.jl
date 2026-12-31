# test_metric_cards.jl — the table of units of the keyword cards in BC and ON (src/engine/metric_cards.jl): its factors are those of the repaired reference, and no
# card takes over the units of another one that has the same name.
using Test, FVSjl
@testset "units of the cards of BC and ON" begin
    F = FVSjl; dir = joinpath(@__DIR__, "..", "fixtures", "metric_cards")
    # Every activity whose name is in the table: meant, or a namesake that keeps its values. A new one has to be entered here after a look at its handler.
    meant = Dict(81 => "CRNMULT", 90 => "FIXCW", 94 => "MORTMULT", 97 => "FIXMORT", 98 => "FIXDG", 99 => "FIXHTG", 110 => "HTGSTOP", 111 => "TOPKILL", 120 => "SETSITE", 200 => "MINHARV",
        223 => "THINBTA", 224 => "THINATA", 225 => "THINBBA", 226 => "THINABA", 228 => "THINDBH", 230 => "THINSDI", 231 => "THINCC", 232 => "THINHT", 233 => "THINMIST", 234 => "THINRDEN",
        235 => "THINPT", 236 => "THINRDSL", 237 => "THINQFA", 249 => "PRUNE", 430 => "PLANT", 431 => "NATURAL", 442 => "HTADJ", 450 => "SPROUT", 490 => "NATURAL", 2401 => "SPREAD",
        2403 => "PSTUMP", 2414 => "WINDTHR", 2415 => "BBTYPE1", 2416 => "BBTYPE2", 2417 => "BBTYPE3", 2430 => "BORATE", 2431 => "SPORE", 2432 => "BBTYPE4", 2506 => "SIMFIRE",
        2507 => "FLAMEADJ", 2520 => "SALVAGE", 2521 => "FUELINIT", 2522 => "SNAGINIT", 2530 => "FUELMOVE", 2539 => "DEFULMOD", 2549 => "FIRECALC", 2553 => "FUELSOFT", 2554 => "FMORTMLT",
        2802 => "AUTOESTB")
    names = Dict(k => String(strip(F._act_key(true, k)[2])) for k in 1:3000 if haskey(F.METRIC_CARDS, strip(F._act_key(true, k)[2])))
    @test filter(p -> !(p[1] in F._NAMESAKES), names) == meant
    @test Set(k for k in keys(names) if k in F._NAMESAKES) == Set((1001, 2210, 2801))      # PRUNE of the rust model, WINDTHR of the beetle model, MORTMULT of Climate-FVS
    # The factors, for every activity: the REAL numbers of mcnvrt.f (test/fixtures/metric_cards/make_factors.py)
    gold = Dict{Tuple{Int,Int},Vector{Float32}}(); num(x) = occursin("0x", x) ? Float32(parse(Float64, x)) : parse(Float32, x)
    for l in eachline(joinpath(dir, "factors.txt")); startswith(l, '#') && continue; w = split(l); gold[(parse(Int, w[1]), parse(Int, w[2]))] = num.(w[3:end]); end
    bad = Tuple{Int,Int}[]
    for k in 1:3000, j in (k == 237 ? (0:2) : (0:0))
        p = zeros(Float32, 13); p[7] = j; x = ones(Float32, 13); for (i, u) in F.activity_units(k, p); x[i] = u.list; end
        x == get(gold, (k, j), ones(Float32, 13)) || push!(bad, (k, j))
    end
    @test isempty(bad); @test length(gold) == 51
    # Card => model => card (a restart file) gives the value back; PARMS( ) gives what the card gives, up to the rounding of the constants
    for (kw, us) in F.METRIC_CARDS, (f, u) in us, x in (0.7f0, 12f0, 640f0)
        @test F._card_value(F.to_model(u, x), u) ≈ x rtol = 3e-6
        @test u.add != 0f0 || isapprox(F.to_model(u, x), x / u.list; rtol = 2e-4)
    end
    for t in (-10f0, 0f0, 20f0, 37f0); p = Float32[20, 3, t, 1, 100, 1]; F.parms_to_us!(p, 2506); @test p[3] == 1.8f0 * t + 32f0; end      # the same degrees as on the card
    p = Float32[10, 50, 0, 1.4, 5, 12, 0]; q = copy(p); F.parms_to_us!(q, 237); @test q[6] ≈ 12 * 4.3560 rtol = 1e-3
    p[7] = 1; q = copy(p); F.parms_to_us!(q, 237); @test q[6] ≈ 12 / 2.471 rtol = 1e-3
    p[7] = 2; q = copy(p); F.parms_to_us!(q, 237); @test q[6] == 12
    p = Float32[0, 20, 0, 25, 1, 0]; F.parms_to_us!(p, 120); @test p[4] == 25                                                             # SETSITE: a percentage has no unit
end
