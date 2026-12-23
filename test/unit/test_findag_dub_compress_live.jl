# test_findag_dub_compress_live.jl — the COMCUP FINDAG dub (base/comcup.f:174-189) in BM and EM vs the live oracles.
#
# After COMPRS merges a class, the class record keeps IREC1's ABIRTH but takes the PROB-weighted HT; comcup then runs the
# variant's FINDAG on every record with ABIRTH<=0. That is reachable at an inventory-year COMPRESS (before gradd.f:205
# first adds FINT) for a record whose CRATET FINDAG returned SITAGE=0 at its own height:
#   bm_comcup_dub       BM WB/LM at 84.6/85.4 ft (HTMAX 85, bm/findag.f:95-99): IREC1 at 84.6 has SITAGE=0; the merged
#                       85.0 gives AGMAX=400. Instrumented comcup.f:187 (live): records 1,4,6,9,11 SITAGE 400.0; gradd.f:205
#                       (live, bm_comcup_dub_abirth_live.txt): ABIRTH 410 on those + their triples. Without the dub jl has 10.
#                       (BM reads ABIRTH only in Climate-FVS; here it is checked directly.)
#   em_comcup_dub_clim  EM ES/AF at 92/84 ft, SITECODE ES 90 (+Climate-FVS GROWMULT): IREC1 at 92 ≥ SI100 ⇒ em/pothtg.f
#                       returns before setting ABIRTH; the merged 88 sets EFAGE 243.76 (instrumented comcup.f:188, live).
#                       Climate-FVS reads it (clgmult BIRTHYR); without the dub 1978 TreeList / 25 Summary cells differ.
# UT/TT/CR: their FINDAGs give SITAGE>0 for every non-default species at any height (FNDAG floored at 1; the SO-curve
# iteration returns AG>=2), so a CRATET-aged record never reaches the COMCUP dub with ABIRTH<=0 — implemented, unreachable.

using Test, FVSjl, SQLite, DBInterface
const _FDC_FX = joinpath(@__DIR__, "..", "fixtures", "findag_dub_compress")
include(joinpath(@__DIR__, "live_sum_tl.jl"))

@testset "COMCUP FINDAG dub — BM / EM (live)" begin
    @testset "em_comcup_dub_clim" begin
        live_sum_tl_check(_FDC_FX, "em_comcup_dub_clim", FVSjl.EasternMontana())
    end
    @testset "bm_comcup_dub" begin
        live_sum_tl_check(_FDC_FX, "bm_comcup_dub", FVSjl.BlueMountains())
        live = Dict{Int,Float32}()
        for ln in eachline(joinpath(_FDC_FX, "bm_comcup_dub_abirth_live.txt"))   # GAB I ISP HT ABIRTH PROB (gradd.f:205, ICYC=1)
            f = split(ln); live[parse(Int, f[2])] = parse(Float32, f[5])
        end
        got = Dict{Int,Float32}()
        cd(_FDC_FX) do
            s = first(FVSjl.each_stand("bm_comcup_dub.key"; variant = FVSjl.BlueMountains()))
            FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s)
            hook = (st, yr, pl, cy) -> begin
                cy == 1 || return
                t = st.trees
                for i in 1:t.n
                    Int(t.species[i]) in (11, 12) && (got[i] = t.birth_age[i])
                end
            end
            FVSjl.write_sum_file(IOBuffer(), s; cycle_hook = hook)
        end
        @test got == live
    end
end
