# test_sitecode_live.jl — SITECODE keyword (vbase/initre.f:9600-9634) vs FVSem_up.
#
# Field 1 is decoded by SPDECD (alpha/numeric/group/ALL); the site species is the FIRST SITECODE species (ISISP set only
# while still 0); field 2 is stored for that species alone. jl read field 1 numerically only, so `SITECODE ES 90` decoded
# to 0 ⇒ every species got SITEAR=90 and ISISP stayed the SITSET default (DF): the synthetic EM stand's DF/PP/AF height
# growth then ran on SI 90 instead of the converted 49/76 ⇒ 2012 TopHt 85 vs 84, TCuFt 1724 vs 1698 (38 Summary cells).
#
#   em_sitecode_es     synthetic EM stand (forest 102, hab 250), `SITECODE ES 90`  — live: ES=90, DF=49, others 76/57…, ISISP=ES
#   em_sitecode_df_es  same + `SITECODE DF 60` first                                 — live: DF=60, ES=90, ISISP=DF (first card)

using Test, FVSjl, SQLite, DBInterface
const _SC_FX = joinpath(@__DIR__, "..", "fixtures", "sitecode")

include(joinpath(@__DIR__, "live_sum_tl.jl"))

@testset "SITECODE alpha species + first-card site species (FVSem_up)" begin
    for k in ("em_sitecode_es", "em_sitecode_df_es")
        @testset "$k" begin
            live_sum_tl_check(_SC_FX, k, FVSjl.EasternMontana())
        end
    end
    @testset "parse: ISISP / SITEAR as initre.f leaves them" begin
        cd(_SC_FX) do
            s = first(FVSjl.each_stand("em_sitecode_df_es.key"; variant = FVSjl.EasternMontana()))
            @test s.plot.site_species == 3                 # DF — the first SITECODE card (initre.f:9625)
            @test s.plot.sp_site_index[3] == 60f0 && s.plot.sp_site_index[8] == 90f0
        end
    end
end
