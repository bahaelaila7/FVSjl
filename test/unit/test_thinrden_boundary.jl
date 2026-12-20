# test_thinrden_boundary.jl — THINRDEN (ICFLAG 14) cut loop vs live FVSsn_up, every .sum row bit-for-bit.
#
# cuts.f DO 1100 (:1143-1395) cuts each record whole while XMORE = REMOVE − TOTCUT exceeds its RD share; the record
# where it does not goes through label 955: PREM rescaled, then the iterative RDCLS search (DIFF = REMOVE − residual
# SDIC, PREM stepped by ∓0.2), which in a normal thin drives PREM below 0 ⇒ that record is not cut, and nothing after
# it is (TOTCUT := REMOVE). jl used to cut every eligible record by CUTEFF (throughout) or clip the last record to the
# remaining budget (sorted) — s25 2015 SCuFt/BdFt 2471/12168 vs live 2472/12169; ICUT 1/2 off by 2 TPA, up to 79 BdFt.
# Also covered: RDCLS sums in IND1 order with DBHSTAGE and glibc powf (sdical.f:419-556), CRADIF in the target test,
# and the THINRDEN field-3 default PRMS(2) = EFF, zeroed for a throughout thin (initre.f option 124).
# Fixtures + provenance: test/fixtures/thinrden/ (PROVENANCE.toml).
using Test
using FVSjl

const TR_DIR = joinpath(@__DIR__, "..", "fixtures", "thinrden")
_tr_rows(text) = [rstrip(l) for l in split(text, '\n') if occursin(r"^ *(19|20)\d\d ", l)]

@testset "THINRDEN cut loop vs live FVSsn_up" begin
    for case in ("through", "below", "above", "below5", "thr10")
        dir = mktempdir()
        for ext in (".key", ".tre")
            cp(joinpath(TR_DIR, case * ext), joinpath(dir, case * ext))
        end
        live = _tr_rows(read(joinpath(TR_DIR, case * ".live.sum"), String))
        jl = cd(dir) do
            _tr_rows(FVSjl.run_keyfile(joinpath(dir, case * ".key"); variant = FVSjl.Southern()))
        end
        @testset "$case" begin
            @test length(live) == 6
            @test length(jl) == length(live)
            for (a, b) in zip(live, jl)
                @test a == b
            end
        end
    end
end
