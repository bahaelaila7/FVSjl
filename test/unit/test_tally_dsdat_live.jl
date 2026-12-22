# test_tally_dsdat_live.jl — TALLY / TALLYONE / TALLYTWO date of disturbance vs LIVE oracles (FVS<v>_up).
#
# esin.f opt 11/12/16 (:2105-2150): field 1 = the activity date/cycle; field 2 = the DATE OF DISTURBANCE, stored as the
# activity's PRMS(1) — blank ⇒ the packet's ESTAB date (IDSDAT, −1 for an undated ESTAB ⇒ "ARRAY(2).LT.0" ⇒ FVS04, keyword
# ignored). ESNUTR reads it as IDSDAT (estb/strp/ak esnutr.f:181/:232): TIME since disturbance, the 20-yr staleness
# cancel, the TALLYTWO→TALLYONE downgrade. A packet holding a user tally (LTALLY) schedules no 427 at its ESTAB date and
# leaves IDSDAT=−1 (esin.f:142 → :1080/:202). estb esnutr.f:157-252: TALLYONE (else TALLYTWO, the last one due) first;
# LONE ⇒ NTALLY=0 after ESTAB (:421), so no automatic 20-yr continuation follows it; a stale tally is cancelled (GOTO
# 300: no ESTAB, no automatic rule) and the other tallies due that cycle are deleted.
#
#   ie_tallyone_dsd               ESTAB / TALLYONE 2012 2008      oracle "TALLY 1 AT 14 YEARS" (2022−2008), jl had 2012
#   ie_dated_estab_tallyone       ESTAB 2005 / TALLYONE 2012      field 2 blank ⇒ 2005; no 427 at 2005 (LTALLY)
#   ie_tallytwo_stale             + TALLYTWO 2022 2008            KDT+1−IDSDAT = 24 > 20 ⇒ cancelled (oracle message)
#   ie_tallyone_undated_err       ESTAB / TALLYONE 2012           field 2 blank, IDSDAT=−1 ⇒ FVS04, ignored
#   ie_tallyone_tallytwo_samecyc  TALLYONE 2012 + TALLYTWO 2017   same cycle: TALLYONE runs, TALLYTWO "DELETED OR CANCELED"
#   ie_noautoes_tallyone          NOAUTOES + the ie_tallyone_dsd packet: the user tally still runs (esnutr.f:157-252
#                                 precede the LAUTAL/LINGRW rules), at STOADJ=0
#   ie_tallyone_lone              ESTAB / TALLYONE 2002 2002      LONE ⇒ NTALLY=0 (:416): no automatic TALLY 2 in 2012-21
#                                 although KDT−IDSDAT = 19 (:291); ak_tallyone_lone the same through ak/esnutr.f:427
#   ie_tallytwo_alone             ESTAB / TALLYTWO 2012 2008      no TALLYONE in [IDSDAT,KDT] ⇒ "TALLYTWO CHANGED TO
#                                 TALLYONE" (OPSTUS, :200-212) ⇒ "TALLY 1 AT 14 YEARS"
#   ie_tallyone_then_two          TALLYONE 2002 2002 + TALLYTWO 2012 2002: the TALLYONE is DONE IN 2011 > IDSDAT ⇒ TALLY 2
#   ie_tallyone_late              ESTAB / TALLYONE 2032 2030      outside the ESFLTR ±20 window ⇒ IDSDAT=−1 ⇒ the LINGRW
#                                 ingrowth fires in 2002-11 but NOT in 2022-31 (a tally is due next cycle, :312-323)
#   tt_* (strp esnutr.f via estab_prep_esnutr!/establish!) and ak_* (ak/esnutr.f) — the same two keyword layouts.
# Synthetic stands from gen.py (300 records, 10 plots); the expectations are the oracle .sum data rows.

using Test, FVSjl
const _TD_FX = joinpath(@__DIR__, "..", "fixtures", "tally_dsdat")

function _td_rows(stem::AbstractString, variant)
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_TD_FX, stem * ext), joinpath(dir, stem * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(stem * ".key"; variant = variant, output = :sum), dir)
    return String.(filter(!isempty, split(txt, '\n'))[2:end])
end

const _TD_CASES = (
    ("ie_tallyone_dsd",              FVSjl.InlandEmpire()),
    ("ie_dated_estab_tallyone",      FVSjl.InlandEmpire()),
    ("ie_tallytwo_stale",            FVSjl.InlandEmpire()),
    ("ie_tallyone_undated_err",      FVSjl.InlandEmpire()),
    ("ie_tallyone_tallytwo_samecyc", FVSjl.InlandEmpire()),
    ("ie_noautoes_tallyone",         FVSjl.InlandEmpire()),
    ("tt_tallyone_dsd",              FVSjl.Teton()),
    ("tt_dated_estab_tallyone",      FVSjl.Teton()),
    ("ak_tallyone_dsd",              FVSjl.SoutheastAlaska()),
    ("ak_dated_estab_tallyone",      FVSjl.SoutheastAlaska()),
    ("ie_tallyone_lone",             FVSjl.InlandEmpire()),
    ("ie_tallytwo_alone",            FVSjl.InlandEmpire()),
    ("ie_tallyone_then_two",         FVSjl.InlandEmpire()),
    ("ie_tallyone_late",             FVSjl.InlandEmpire()),
    ("ak_tallyone_lone",             FVSjl.SoutheastAlaska()),
)

@testset "TALLYONE/TALLYTWO date of disturbance — .sum == live oracle" begin
    for (stem, v) in _TD_CASES
        @testset "$stem" begin
            live = filter(!isempty, readlines(joinpath(_TD_FX, stem * ".live.sum")))
            jl = _td_rows(stem, v)
            @test length(jl) == length(live)
            for (k, (a, b)) in enumerate(zip(live, jl))
                @test (stem, k, b) == (stem, k, a)
            end
        end
    end
end

# The reader itself: field 2 is the activity's PRMS(1); blank ⇒ the ESTAB date; LTALLY suppresses the END 427.
@testset "TALLYONE keyword reader — PRMS(1) = field 2 (esin.f:2105-2150, :142)" begin
    kwl(kw, f...) = rpad(kw, 10) * join(lpad.(string.(f), 10)) * "\n"
    function sched(packet)
        s = FVSjl.StandState(FVSjl.InlandEmpire()); FVSjl.init_blockdata!(s, s.variant)
        kr = FVSjl.KeywordReader(IOBuffer(packet))
        FVSjl.kw_estab!(s, FVSjl.read_keyword!(kr), kr)
        return ([(Int(a.icflag), Int(a.year), a.params[1]) for a in s.control.schedule if 427 <= a.icflag <= 429], Int(s.estab.idsdat))
    end
    @test sched("ESTAB\n" * kwl("TALLYONE", 2012, 2008) * "END\n") == ([(428, 2012, 2008f0)], -1)
    @test sched(kwl("ESTAB", 2005) * kwl("TALLYONE", 2012) * "END\n") == ([(428, 2012, 2005f0)], -1)
    @test sched(kwl("ESTAB", 2005) * kwl("TALLYTWO", 2022, 2008) * "END\n") == ([(429, 2022, 2008f0)], -1)
    @test sched("ESTAB\n" * kwl("TALLYONE", 2012) * "END\n") == (Tuple{Int,Int,Float32}[], -1)          # FVS04
    @test sched(kwl("ESTAB", 2005) * kwl("TALLYONE", 2012, -3) * "END\n") == ([(427, 2005, 2005f0)], -9999)  # FVS04, no LTALLY
    @test sched(kwl("ESTAB", 2005) * "END\n") == ([(427, 2005, 2005f0)], -9999)                         # no LTALLY
end
