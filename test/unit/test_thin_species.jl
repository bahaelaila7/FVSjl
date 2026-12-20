# test_thin_species.jl — the species field (and the other initre.f defaults/rejections) of every THIN* keyword, plus
# SPECPREF / SPLEAVE / SPGROUP, vs live FVSne_up / FVSsn_up / FVSie_up, every .sum row bit-for-bit.
#
# FVSjl read the field-4 species of THINSDI / THINCC / THINRDEN / THINQFA (and field 2 of SPECPREF / SPLEAVE) as a
# plain number, so an alpha code ("SM") or an SPGROUP name became 0 = ALL species: live NE THINRDEN RD 20 on SM is
# cancelled (SM alone is below the target) and live THINSDI cuts SM only, jl thinned the whole stand. Fixed
# (src/engine/keyword_dispatch.jl): `spdecd` = base/spdecd.f + sgdecd.f (first-two-character alpha match, index,
# SPGROUP name, ISP = −999 ⇒ keyword ignored); `_thin_params` = the initre.f parse of options 23-29/35/112/115/122/124/
# 129/136 (EFF default captured when the keyword is read, DBH-high 999, required residual, PRMS(5) ≤ PRMS(4) rejected,
# THINDBH/THINHT TPA-over-BA residual, THINBTA-family empty class); `_spmod_params` (SPECPREF/SPLEAVE); THINQFA SPDECD(4)
# (−999 ⇒ the supplemental record is not consumed); SPGROUP members through SPDECD (+ '&' continuation). Found on the
# way and fixed (src/engine/cuts.jl): THINSDI / THINPT-3 / THINQFA-SDI ran a Zeide-only closed form — now the cuts.f
# DO 1100 LSDI loop with SDICLS (`_sdicls`, STAGE A/B for LZEIDE = .FALSE. variants such as IE) and the label-955
# ±0.05 search; THINSDI/THINCC ICUT > 0 now honour CUTEF1 < CUTEFF (cuts.f:890-895).
# Fixtures + provenance: test/fixtures/thin_species/ (PROVENANCE.toml).
using Test
using FVSjl

const THSP_DIR = joinpath(@__DIR__, "..", "fixtures", "thin_species")
const THSP_VAR = Dict("ne" => FVSjl.Northeast(), "sn" => FVSjl.Southern(), "ie" => FVSjl.InlandEmpire())
_thsp_rows(text) = [rstrip(l) for l in split(text, '\n') if occursin(r"^ *(19|20)\d\d[ -]", l)]

@testset "THIN* species field / initre defaults vs live FVS" begin
    cases = sort([splitext(f)[1] for f in readdir(THSP_DIR) if endswith(f, ".key")])
    @test length(cases) == 59
    for case in cases
        dir = mktempdir()
        key = read(joinpath(THSP_DIR, case * ".key"), String)
        write(joinpath(dir, case * ".key"), key)
        src = joinpath(THSP_DIR, case * ".tre")
        isfile(src) && cp(src, joinpath(dir, case * ".tre"))
        # FIA-database cases read the tiered IE stands (test/fixtures/tiered/ie/stands.db), opened read-only by the reader
        occursin("DSNin", key) && cp(joinpath(@__DIR__, "..", "fixtures", "tiered", "ie", "stands.db"), joinpath(dir, "stands.db"))
        variant = THSP_VAR[split(case, '_')[1]]
        live = _thsp_rows(read(joinpath(THSP_DIR, case * ".live.sum"), String))
        @testset "$case" begin
            jl = cd(dir) do
                _thsp_rows(FVSjl.run_keyfile(joinpath(dir, case * ".key"); variant = variant))
            end
            @test length(live) >= 5
            @test length(jl) == length(live)
            for (a, b) in zip(live, jl)
                @test a == b
            end
        end
    end
end
