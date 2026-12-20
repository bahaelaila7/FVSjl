# test_thinrdsl.jl — THINRDSL (cuts.f ICFLAG 16) and THINPT SETPTHIN attribute 6 (ICFLAG 15, ITHNPA 6) vs live
# FVSne_up, every .sum row bit-for-bit.
#
# FVSjl silently ignored THINRDSL (no dispatch, no cut): live NE removed 242 TPA in 2000 on the net01 stand, jl 0.
# Ported (src/engine/cuts.jl): sdical.f RDCLS2 / RDSLTR / SILFTY (`silvah_rdcls2`, `silvah_treerd`,
# `silvah_forest_type`, NE-gated), the cuts.f:777-781 ISILFT = 0 cancel, the label-425 SDIC/REMOVE/CUTEFF setup, the
# DO 1100 loop head XLEFT > .0005, CUT = PREM·TREERD, XMORE = REMOVE − TOTCUT and the label-955 boundary record
# (PREM·XMORE/CUT then the RDCLS2 search) — `_thin_rdsl!`, shared by THINPT attribute 6 per point pass (×(PI−NONSTK),
# OPCHPR ratchet of PRMS(2), stale CUTEFF on a REMOVE = 0 LPTALL pass). Also: the option-136/129 keyword parse
# (EFF default, SPDECD species incl. SPGROUP names, DBH-high default/validation, NE-only), the SETPTHIN inventory-point
# mapping through IPVEC (ITHNPI, POINTREF), and the BRDEN2 / SILVAHFT event-monitor variables.
# Fixtures + provenance: test/fixtures/thinrdsl/ (PROVENANCE.toml).
using Test
using FVSjl

const RDSL_DIR = joinpath(@__DIR__, "..", "fixtures", "thinrdsl")
_rdsl_rows(text) = [rstrip(l) for l in split(text, '\n') if occursin(r"^ *(19|20)\d\d[ -]", l)]

@testset "THINRDSL / THINPT-6 vs live FVSne_up" begin
    cases = sort([splitext(f)[1] for f in readdir(RDSL_DIR) if endswith(f, ".key")])
    @test length(cases) == 40
    for case in cases
        dir = mktempdir()
        for ext in (".key", ".tre")
            src = joinpath(RDSL_DIR, case * ext)
            isfile(src) && cp(src, joinpath(dir, case * ext))
        end
        startswith(case, "db_") && cp(joinpath(RDSL_DIR, "stands.db"), joinpath(dir, "stands.db"))
        variant = startswith(case, "sn_") ? FVSjl.Southern() : FVSjl.Northeast()
        live = _rdsl_rows(read(joinpath(RDSL_DIR, case * ".live.sum"), String))
        @testset "$case" begin
            jl = cd(dir) do
                _rdsl_rows(FVSjl.run_keyfile(joinpath(dir, case * ".key"); variant = variant))
            end
            @test length(live) >= 5
            @test length(jl) == length(live)
            for (a, b) in zip(live, jl)
                @test a == b
            end
        end
    end
end
