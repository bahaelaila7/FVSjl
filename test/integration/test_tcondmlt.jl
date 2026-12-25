# test_tcondmlt.jl — TCONDMLT tree-condition cut weights (cuts.f:1074/1424) vs live Fortran.
#
# TCONDMLT sets two weights added to the RDPSRT cut-priority key:
#   WK2 = ±DBH + IORDER(SPECPREF) + TCWT·IMC + SPCLWT·ISPECL
# TCWT (PRM 1) weights the mortality/condition code IMC (1..3 live); SPCLWT (PRM 2) weights the
# special-status code ISPECL (damage code 55). A positive weight removes the flagged trees first,
# regardless of size. Two scenarios, each marking the sugar maples and thinning from below (THINBBA):
#   * tcondmlt — IMC=3 + TCWT=100 (condition weight);
#   * spclwt   — special-status code 55 (ISPECL=9) + SPCLWT=100 (special-status weight).
# Each must (1) differ from the same thin without the TCONDMLT line, and (2) match live Fortran on
# TPA/BA/cubic columns (board feet within Scribner noise).

using Test, FVSjl

const _TC_DIR = joinpath(@__DIR__, "..", "harness", "scenarios")
_tc_rows(txt) = [split(l) for l in split(txt, "\n")
                 if length(split(l)) >= 12 && tryparse(Int, first(split(l))) !== nothing]
_tc_base(path) = [split(l) for l in eachline(path)
                  if length(split(l)) >= 12 &&
                     (y = tryparse(Int, first(split(l))); y !== nothing && 1900 < y < 2100)]
_tccol(r, c) = parse(Float64, r[c])

@testset "TCONDMLT condition-weighted thin vs Fortran" begin
    for stem in ("tcondmlt", "spclwt")
        key = joinpath(_TC_DIR, stem * ".key"); sav = joinpath(_TC_DIR, stem * ".sum.save")
        tre = joinpath(_TC_DIR, stem * ".tre")
        if !isfile(key) || !isfile(sav)
            @test_skip "$stem scenario not available"; continue
        end
        @testset "$stem" begin
            jl = _tc_rows(FVSjl.run_keyfile(key; faithful = true))

            # 1. NON-VACUOUS: without TCONDMLT the thin ranks by size only → a different cut.
            notc = tempname() * ".key"
            write(notc, join(filter(l -> !startswith(l, "TCONDMLT"), readlines(key)), "\n") * "\n")
            cp(tre, replace(notc, ".key" => ".tre"); force = true)
            @test jl != _tc_rows(FVSjl.run_keyfile(notc; faithful = true))

            # 2. matches live Fortran (cubic columns bit-exact; board feet within Scribner noise).
            ft = _tc_base(sav)
            @test length(jl) == length(ft)
            if length(jl) == length(ft)
                for i in 1:length(jl)
                    @test _tccol(jl[i], 3) == _tccol(ft[i], 3)   # TPA — BIT-EXACT
                    @test _tccol(jl[i], 4) == _tccol(ft[i], 4)   # BA  — BIT-EXACT
                    for c in (10, 11)                           # MCuFt/SCuFt — BIT-EXACT (measured Δ0 both scenarios)
                        @test _tccol(jl[i], c) == _tccol(ft[i], c)
                    end
                    # TCuFt + BdFt: measured — the tcondmlt stem is BIT-EXACT (Δ0 both cols, all cycles); the
                    # spclwt stem carries a genuine 1-step rendered-integer residual (exposed below the loop).
                    if stem != "spclwt"
                        @test _tccol(jl[i], 9)  == _tccol(ft[i], 9)            # TCuFt — BIT-EXACT (tcondmlt stem, measured Δ0)
                        @test _tccol(jl[i], 12) == _tccol(ft[i], 12)           # BdFt  — BIT-EXACT (tcondmlt stem, measured Δ0)
                    end
                end
                # spclwt stem: TCuFt/BdFt are BIT-EXACT (green ==). The former 1-step render residual was FIXED by
                # the cftopk pre-growth-bark fix (vols.f:150 BRATIO(D_start)); it was NEVER a tree-SUM-order issue —
                # the stale "non-associative sum-order @test_broken" label was wrong (same misattribution class as
                # mortmsb/fixmort). No residual here now.
                if stem == "spclwt"
                    @test all(_tccol(jl[i], 9)  == _tccol(ft[i], 9)  for i in 1:length(jl))  # TCuFt — bit-exact (cftopk pre-growth bark, FVS vols.f:150)
                    @test all(_tccol(jl[i], 12) == _tccol(ft[i], 12) for i in 1:length(jl))  # BdFt  — bit-exact (cftopk pre-growth bark, FVS vols.f:150)
                end
            end
        end
    end
end

@testset "TCONDMLT point weights (PBAWT/PCCFWT/PTPAWT) vs live FVS" begin
    # cuts.f:1074: + PBAWT·PTBAA(IP) + PCCFWT·PCCF(IP) + PTPAWT·PTPA(IP). CUTS reads its activities in date, then input order, so a
    # TCONDMLT filed after the thin of the same year misses that thin. The scenario used to have it there, and the test called the
    # weights inert. More cases (all three weights, six variants, tables): test/fixtures/kwmethods, *_tcond*.
    pw = joinpath(_TC_DIR, "tcond_pw.key"); sav = joinpath(_TC_DIR, "tcond_pw.sum.save")     # FVSsn_up
    base = _tc_rows(FVSjl.run_keyfile(joinpath(_TC_DIR, "tcond_base.key"); faithful = true))
    jl = _tc_rows(FVSjl.run_keyfile(pw; faithful = true))
    @test jl != base
    @test jl == _tc_base(sav)
    L = readlines(pw); card = findfirst(startswith("TCONDMLT"), L)
    late = tempname() * ".key"
    write(late, join(vcat(L[1:card-1], L[card+1], L[card], L[card+2:end]), "\n") * "\n")      # the card after the THINBBA
    cp(joinpath(_TC_DIR, "tcond_pw.tre"), replace(late, ".key" => ".tre"))
    @test _tc_rows(FVSjl.run_keyfile(late; faithful = true)) == base
end
