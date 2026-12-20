# test_thinmist.jl — THINMIST (cuts.f ICFLAG 13, label 450; initre.f option 122) vs live FVS<v>_up, every .sum row
# bit-for-bit.
#
# FVSjl had no THINMIST at all (the keyword fell through): on the tiered IE FIA stand 11855985010690 with MISTOE +
# MISTPINF, live FVSie_up removes 46 TPA in 2016 and jl removed 0 (226 TPA apart by 2056). Ported: the option-122
# parse (`_thin_params`, icflag 13: IDMCUT outside 0..6 ⇒ 0, DBH low < 0 ⇒ 0, DBH high blank 999 and ≤ low ⇒ ERRGRO 4,
# EFF default) and `_thin_mist!` (cuts.f:935-940 label 450, DO 850 LNOCUT at cuts.f:1048-1057 with MISGET's IDMR, the
# LSPECL identity DO 1100 PREM = WK4·CUTEFF, the shared DO 1700). MISGET is the real mistoe/misget.f only in the 19
# variants that link the mistoe/ model (`_dm_report_variant`); NE/SN/CS/LS/ON link base/exmist.f (IDMR = 0) ⇒ the
# keyword is inert there even with MISTOE/MISTPINF and mistletoe damage codes (measured: ne/sn/cs cases unchanged).
# MISTPREF (mistoe/misin.f option 4, a two-record keyword jl did not know — its preference record was then read as a
# keyword) is ported with it: `kw_mistpref!` → Control.mistpref, MISCPF `_miscpf!` (PRFMST = pref·MISFIT at CUTS entry)
# and the cuts.f:1080 WK2 term PRFMIS(IS,IDMR) in `_cut_pref_wt` (non-LSPECL thins, IDMR > 0, mistoe/ variants only).
# Fixtures + provenance: test/fixtures/thinmist/ (PROVENANCE.toml).
using Test
using FVSjl

const TMIS_DIR = joinpath(@__DIR__, "..", "fixtures", "thinmist")
const TMIS_VAR = Dict("ie" => FVSjl.InlandEmpire(), "ut" => FVSjl.Utah(), "wc" => FVSjl.WestCascades(),
                      "ne" => FVSjl.Northeast(), "sn" => FVSjl.Southern(), "cs" => FVSjl.CentralStates())
_tmis_rows(text) = [rstrip(l) for l in split(text, '\n') if occursin(r"^ *(19|20)\d\d[ -]", l)]

@testset "THINMIST vs live FVS" begin
    cases = sort([splitext(f)[1] for f in readdir(TMIS_DIR) if endswith(f, ".key")])
    @test length(cases) == 31
    for case in cases
        dir = mktempdir()
        key = read(joinpath(TMIS_DIR, case * ".key"), String)
        write(joinpath(dir, case * ".key"), key)
        src = joinpath(TMIS_DIR, case * ".tre")
        isfile(src) && cp(src, joinpath(dir, case * ".tre"))
        occursin("DSNin", key) && cp(joinpath(@__DIR__, "..", "fixtures", "tiered", "ie", "stands.db"), joinpath(dir, "stands.db"))
        variant = TMIS_VAR[split(case, '_')[1]]
        live = _tmis_rows(read(joinpath(TMIS_DIR, case * ".live.sum"), String))
        @testset "$case" begin
            jl = cd(dir) do
                _tmis_rows(FVSjl.run_keyfile(joinpath(dir, case * ".key"); variant = variant))
            end
            @test length(live) >= 4
            @test length(jl) == length(live)
            for (a, b) in zip(live, jl)
                @test a == b
            end
        end
    end
end
