# ECON per-log revenue (HRVRVN units 4/5): ECVOL (ecvol.f) per-record log slots filled by every variant's volume kernel
# (econ_log_store!) + ECHARV (echarv.f) log-grade pricing + FVS_EconSummary/FVS_EconHarvestValue, all columns, vs the
# oracle of each case in test/fixtures/econ_logs/cases.toml (goldens: make_goldens.jl — never hand-edited).
# Covers 22 variants + slot-semantics cases: "ra" = harvests that leave records behind (stale slot kept when ECVOL is
# not called; dead records never alias a live slot), AK R10VOL SECGRO single log, SN R8 Scribner / International /
# BFVOLUME split board call (no topwood logs), ORGANON ORGVOLS (ECVOL zeroes the slot), WC R10HTS RH>1 (patched oracle).
using Test, FVSjl, TOML
include(joinpath(@__DIR__, "..", "fixtures", "econ_logs", "econ_golden_rows.jl"))

@testset "ECON per-log revenue (ECVOL/ECHARV) vs oracle" begin
    fix = joinpath(@__DIR__, "..", "fixtures", "econ_logs")
    cases = TOML.parsefile(joinpath(fix, "cases.toml"))
    for case in sort(collect(keys(cases)))
        v = variant_from_code(uppercase(cases[case]["variant"]))
        gold = readlines(joinpath(fix, "$case.golden.txt"))
        got = mktempdir() do d
            cp(joinpath(fix, "$case.key"), joinpath(d, "$case.key")); cp(joinpath(fix, "$case.tre"), joinpath(d, "$case.tre"))
            cd(() -> redirect_stdout(devnull) do; FVSjl.run_keyfile("$case.key"; variant = v); end, d)
            econ_golden_rows(d, case)
        end
        @testset "$case" begin
            @test length(got) == length(gold)
            @test any(startswith("H|"), gold) == any(startswith("H|"), got)
            bad = [(g, j) for (g, j) in zip(gold, got) if g != j]
            isempty(bad) || foreach(((g, j),) -> @info("$case\n  live $g\n  jl   $j"), first(bad, 3))
            @test isempty(bad)
        end
    end
end
