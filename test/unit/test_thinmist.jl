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
# rw-smalltree additions (AUTOES after a cut; CR board feet), each failing on integ-1220c:
#  * ie_bta / ie_dbh / ie_dbhsp — AUTOES on: the post-cut ESPREP prep mix (estab.f:369 ISER=MYTYPE(ITYPE), esprep.f
#    stand ASPECT/SLOPE/DENSE BA) → `_autoes_prep_sumup!` (2020 TPA 339 vs live 340).
#  * ie_tma_ffe — THINMIST + SIMFIRE with AUTOES: an uncalibrated fresh tally zeroes ESB/ESB1 (estab.f:282-288), so
#    its NTALLY=2 continuation must not reuse the earlier thin's shift (2030 TPA 446 vs 553).
#  * ie_db_c3 — sub-THRES1 cut ⇒ ingrowth tally TIME=SHORTY (estab.f:250-253), not 1.
#  * ie_db_ffe — first-cycle SIMFIRE with moisture code 0 burns on never-set MOIS (fmmois.f no-op ⇒ FMCONS EXPOSR
#    66.27%), and every fresh NTALLY=1 tally recomputes ESB/NSTORE (estab.f:319).
#  * cr_* — dvest.f:142 VOL(2)=ANINT(VOL(2)) for the CR DVE board feet (no-thin control cr_ctl too).
#  * em_* (crown-resid) — em/habtyp.f:113-115 falls through to the label-21 default for KODTYP ≥ JTYPE(118) (STDINFO
#    habitat 1010 ⇒ IEMTYP 29, SDI MAX 696), not IEMTYP 118 (SDIDEF 775): the Weibull crown RELSDI was off, so the
#    no-thin control em_ctl already differed (LP/PP crowns in 2000, MCuFt/BdFt from 2010).
using Test
using FVSjl

const TMIS_DIR = joinpath(@__DIR__, "..", "fixtures", "thinmist")
const TMIS_VAR = Dict("ie" => FVSjl.InlandEmpire(), "ut" => FVSjl.Utah(), "wc" => FVSjl.WestCascades(),
                      "ne" => FVSjl.Northeast(), "sn" => FVSjl.Southern(), "cs" => FVSjl.CentralStates(),
                      "cr" => FVSjl.CentralRockies(), "em" => FVSjl.EasternMontana())
_tmis_rows(text) = [rstrip(l) for l in split(text, '\n') if occursin(r"^ *(19|20)\d\d[ -]", l)]

@testset "THINMIST vs live FVS" begin
    cases = sort([splitext(f)[1] for f in readdir(TMIS_DIR) if endswith(f, ".key")])
    @test length(cases) == 50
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
