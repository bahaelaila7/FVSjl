# =============================================================================
# WWPB multi-stand option processor (wwpb/bmppin.f, "BMPPIN … END" in a PPE master keyfile).
#
# Oracle: FVSppbmp_dmp — the live PPE + Blue Mountains + WWPB link (bc6e2377^, bin/oldmakefile
# FVSppbmp) with bmppin.f label 900 calling BMPDMP, which dumps every variable BMPPIN can set plus
# the PPE global-option (GP) lists. test/fixtures/wwpb_ppin/make_goldens.py regenerates <case>.dump.
# FVSjl reads the same master keyfile (ppin! → kw_bmppin!) and must reproduce the dump
# byte-for-byte, one section per BMPPIN block.
#   p01 every option with all fields blank (defaults)     p06 LIGHTN before DISPERSE (control)
#   p02 explicit values (all 40 options)                  p07 stand-list keywords before any stand;
#   p03 clamps / edge values / repeated keywords               Ips main beetle; BKPKILL PBSPEC=3
#   p04 supplemental lists: BMHIST/WETSCORE/NONSTOCK/     p08 BMOUT/COMMENT/unknown kw/BMTOTALS/NOTOTAL
#       RPHERO/SANITIZE (list-directed quirks)            p09 BMHIST BLANK='ZERO' formatted reads + RANNSEED
#   p05 GPCLOS quirk: LIGHTN after DISPERSE closes it     p10 BMPARM PBSPEC=4 HSPEC column-major aliasing
# =============================================================================
using Test
using FVSjl
isdefined(@__MODULE__, :PPE_LAND) || include(joinpath(@__DIR__, "..", "ppe_land_tools.jl"))
const _WPDIR = joinpath(@__DIR__, "..", "fixtures", "wwpb_ppin")

@testset "WWPB BMPPIN parse state vs FVSppbmp dump" begin
    cases = sort([f[1:end-4] for f in readdir(_WPDIR) if endswith(f, ".key")])
    @test length(cases) >= 10
    for c in cases
        m = ppe_beetle_keys(joinpath(_WPDIR, "$c.key"))
        want = read(joinpath(_WPDIR, "$c.dump"), String)
        got = join(m.dumps)
        if got != want
            wl = split(want, '\n'); gl = split(got, '\n')
            i = findfirst(k -> k > length(gl) || k > length(wl) || wl[k] != gl[k], 1:max(length(wl), length(gl)))
            @info "BMPPIN dump mismatch" c i want = (i <= length(wl) ? wl[i] : "<eof>") got = (i <= length(gl) ? gl[i] : "<eof>")
        end
        @test got == want
    end
end
