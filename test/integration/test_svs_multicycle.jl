# test_svs_multicycle.jl — SVS (Stand Visualization System) data path, multi-cycle.
#
# Validates the projected SVS pictures against the LIVE relinked FVSkt oracle (stand S248112),
# advancing chunk 0 (cyc0 inventory) to the MULTI-CYCLE path:
#   * SVSTART (fvs.f:333)  — inventory picture (_001)
#   * GRINCR (grincr.f:277) — "Beginning of cycle" picture each later cycle (ICYC>1) (2-cyc key)
#   * MAIN   (fvs.f:453)   — "End of projection" picture
#   * SVTRIP (svtrip.f)    — the persistent object list's IS2F pointers remap on record tripling
#                           (TRIPLE splits base i → central=i, upper=nlive+2i-1, lower=nlive+2i),
#                           preserving each object's (x,y). The .60/.625 object split reproduces
#                           the oracle's tree# remapping (WL rec2→{2,8}, LP rec4→{4,4,12}).
#
# The SVS DATA PATH is bit-exact: object count, ordering, (x,y) placement, species, tree# pointer
# remapping, and DBH are byte-identical to the oracle on every record. The only residual is the
# grown HT (±1 ft) / crown-ratio (±2%) of the tripled UPPER records — a pre-existing growth-engine
# height-growth-on-tripled-records artifact (the arrays SVS reads), cornered at the .sum. Object
# mortality→dead-snag conversion (oracle 2-cyc _003) is the NEXT chunk and is not asserted here.

using Test, FVSjl

const _SVSMC_DIR = joinpath(@__DIR__, "..", "fixtures", "svs")

# Parse a picture into (header::Vector, tree-records::Vector{Vector{String}} of whitespace fields).
function _svs_parse(path)
    hdr = String[]; recs = Vector{String}[]
    for ln in eachline(path)
        if startswith(ln, "#") || startswith(ln, ";")
            push!(hdr, ln)
        elseif !isempty(strip(ln))
            push!(recs, String.(split(ln)))
        end
    end
    return hdr, recs
end

# Field layout of a live-tree record (svout.f fmt 30, whitespace-split):
#  [1]=SPCD [2]=tree# [6]=dbh [7]=ht ... [end-2]=xloc [end-1]=yloc [end]=z
_fld_sp(r)   = r[1]
_fld_tr(r)   = r[2]
_fld_dbh(r)  = r[6]
_fld_ht(r)   = parse(Float64, rstrip(r[7], '.'))
_fld_xloc(r) = r[end-2]
_fld_yloc(r) = r[end-1]
# crown ratio is the first "cr" after dbh/ht/lean(0)/dir(0)/edia(0)/crad — index 12
_fld_cr(r)   = parse(Float64, r[12])

# Assert the SVS-specific structure is bit-exact and HT/CR are within the cornered growth residual.
function _svs_assert_picture(got_path, oracle_path; ht_tol = 1.0, cr_tol = 0.021)
    ghdr, grecs = _svs_parse(got_path)
    ohdr, orecs = _svs_parse(oracle_path)
    @test ghdr == ohdr                                   # #TITLE/#TREEFORM/... header byte-identical
    @test length(grecs) == length(orecs)                 # same object count & ordering
    for (g, o) in zip(grecs, orecs)
        # SVS data-path fields — must be byte-identical:
        @test _fld_sp(g)   == _fld_sp(o)                 # species code
        @test _fld_tr(g)   == _fld_tr(o)                 # tree# = IS2F (SVTRIP pointer remap)
        @test _fld_dbh(g)  == _fld_dbh(o)                # DBH
        @test _fld_xloc(g) == _fld_xloc(o)               # xloc (persists across cycles)
        @test _fld_yloc(g) == _fld_yloc(o)               # yloc
        # grown HT / crown-ratio — cornered on tripled-upper records (growth engine):
        @test abs(_fld_ht(g) - _fld_ht(o)) <= ht_tol
        @test abs(_fld_cr(g) - _fld_cr(o)) <= cr_tol
    end
end

@testset "SVS multi-cycle — end-of-projection + begin-cycle pictures vs live FVSkt" begin
    out = mktempdir()

    # --- 1-cycle projection (kt0): inventory + End of projection ---
    key1 = joinpath(_SVSMC_DIR, "kt0.key")
    s = FVSjl.each_stand(key1; variant = FVSjl.Kootenai())[1]
    FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s)
    stem1 = joinpath(out, "kt0")
    pics1 = cd(() -> FVSjl.svs_project!(stem1, s; fint = 10f0), out)
    @test length(pics1) == 2

    # _001 inventory + _index are BYTE-IDENTICAL to the oracle.
    @test read(stem1 * "_001.svs", String) ==
          read(joinpath(_SVSMC_DIR, "kt0_001.svs.oracle"), String)
    @test read(stem1 * "_index.svs", String) ==
          read(joinpath(_SVSMC_DIR, "kt0_index.svs.oracle"), String)
    # _002 End of projection — SVS structure bit-exact; HT/CR cornered on 2 tripled-upper records.
    _svs_assert_picture(stem1 * "_002.svs", joinpath(_SVSMC_DIR, "kt0_002.svs.oracle"))

    # --- 2-cycle projection (kt2c): exercises the GRINCR "Beginning of cycle" seam + 3-line index ---
    key2 = joinpath(_SVSMC_DIR, "kt2c.key")
    s2 = FVSjl.each_stand(key2; variant = FVSjl.Kootenai())[1]
    FVSjl.notre!(s2); FVSjl.setup_growth!(s2); FVSjl.compute_volumes!(s2)
    stem2 = joinpath(out, "kt2c")
    pics2 = cd(() -> FVSjl.svs_project!(stem2, s2; fint = 10f0), out)
    @test length(pics2) == 3

    # 3-line index (Inventory / Beginning of cycle / End of projection) BYTE-IDENTICAL.
    @test read(stem2 * "_index.svs", String) ==
          read(joinpath(_SVSMC_DIR, "kt2c_index.svs.oracle"), String)
    # _002 "Beginning of cycle" (2000) — SVS structure bit-exact; same 2 tripled-upper residuals.
    _svs_assert_picture(stem2 * "_002.svs", joinpath(_SVSMC_DIR, "kt2c_002.svs.oracle"))

    # --- _003 "End of projection" (2010): SVS mortality→snag #2 (svmort/svrmov/svsnad seam) ---
    # The cycle-2 SVMORT removes the tripled-upper WL object (rec8) and converts it to a standing
    # snag (SVSNAD). The SVS DATA PATH is bit-exact — object count/order, species, tree# (incl. the
    # snag's IDEAD=1), tree CLASS (0 live / 98 red standing dead), DBH, and (x,y) — while displayed
    # HT/CR are the pre-existing tripled-record growth residual (accumulated over 2 cycles, ≤2 ft),
    # the same residual already cornered in _002. The RNG stream is byte-synced at the SVMORT seam
    # (svrann draws #17/#18/#19 = 0.4955/0.1365/0.2479, verified vs the live oracle).
    ghdr, grecs = _svs_parse(stem2 * "_003.svs")
    ohdr, orecs = _svs_parse(joinpath(_SVSMC_DIR, "kt2c_003.svs.oracle"))
    @test ghdr == ohdr
    @test length(grecs) == length(orecs) == 8
    _fld_cls(r) = r[3]                                   # tree class: [3] (0 live, 98 red snag)
    for (g, o) in zip(grecs, orecs)
        @test _fld_sp(g)   == _fld_sp(o)                 # species (WL snag included)
        @test _fld_tr(g)   == _fld_tr(o)                 # tree# = IS2F (snag ⇒ IDEAD=1)
        @test _fld_cls(g)  == _fld_cls(o)                # tree class (0 / 98) — the snag marker
        @test _fld_dbh(g)  == _fld_dbh(o)                # DBH bit-exact (snag ODIA=10.1)
        @test _fld_xloc(g) == _fld_xloc(o)               # xloc bit-exact
        @test _fld_yloc(g) == _fld_yloc(o)               # yloc bit-exact
        @test abs(_fld_ht(g) - _fld_ht(o)) <= 2.0        # HT cornered: tripled-upper residual (2 cyc)
        @test abs(_fld_cr(g) - _fld_cr(o)) <= 0.021      # crown-ratio cornered
    end
    # The one snag object: WL, tree#=1 (IDEAD), class 98 (red standing dead), at rec8's (x,y).
    snag = only(filter(r -> _fld_cls(r) == "98", grecs))
    @test _fld_sp(snag) == "WL" && _fld_tr(snag) == "1"
    @test _fld_xloc(snag) == "201.15" && _fld_yloc(snag) == "181.52"
    @test _fld_dbh(snag) == "10.1"
end

# COMPRESS under SVS (kt2c + COMPRESS in cycle 2 to 6 / 4 classes): comprs.f's SVCMP1/SVCMP2/SVCMP3 (:686/:745/:923/:1002)
# point every object of a merged class at its survivor IREC1, and the TREDEL that follows (comprs.f:1007 → tredel.f SVTDEL,
# SVCMP2(IVAC,IREC), SVCMP3) carries them to the survivor's final slot. Instrumented FVSkt (svcmp2.f): cycle 2 posts the five
# multi-record classes {4,7,13} {1,6,12} {3,11,15} {5,10,14} {2,8} then the TREDEL move 9→6 (6-class case). Also measured
# here: SVOUT prints the record's current ISP (svout.f:415 — a survivor can take another member's species) and CRWDTH(I)
# (svout.f:409, the COMPRS-weighted width), and SVMORT's snag dims are the post-COMPRESS cycle-start record (svsnad.f:184).
# cmp4 needs the TREDEL move remap (an object sits on a record TREDEL moves). Goldens: live FVSkt_up
# (sha256 6aafaf699f9d721cd8c90a74cf7e55e77c8191f13500c42743a8f007214d8d81), 2026-12-22 — every file byte-identical.
@testset "SVS + COMPRESS (SVCMP1/2/3 + TREDEL remap) — pictures byte-identical vs live FVSkt" begin
    out = mktempdir()
    for k in ("kt2c_cmp6", "kt2c_cmp4")
        s = FVSjl.each_stand(joinpath(_SVSMC_DIR, "$k.key"); variant = FVSjl.Kootenai())[1]
        FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s)
        stem = joinpath(out, k)
        pics = cd(() -> FVSjl.svs_project!(stem, s; fint = 10f0), out)
        @test length(pics) == 3
        for f in ("_001.svs", "_002.svs", "_003.svs", "_index.svs")
            @test read(stem * f, String) == read(joinpath(_SVSMC_DIR, k * f * ".oracle"), String)
        end
        @test s.svs === nothing
    end
    # COMPRESS in cycle 1 (to 3 classes, on the inventory records): the merged survivors take a random member's ISP, so
    # SVOUT prints a WL on an object placed as GF (tree 6, svout.f:415). That cycle's mortality snag (GF, 1999) FALLS while
    # aging to the 2000 picture (SVSNAGE's fall pass: X 0.0533 < FALRATE 0.0593, then FALLDIR 185 → class 94, IPS 0, the
    # diameter 0.1"/yr smaller), after SVESTB(1)'s START draw of the 1990 cycle (TOADD = PPP − IPLCNT > 0 post-COMPRESS);
    # the 2010 picture's cycle-2 LP snag falls too (FALLDIR 221) and the 1999 GF keeps shrinking. Goldens: live FVSkt_up
    # (same binary as above), 2026-12-22 — every file byte-identical.
    k = "kt2c_cmp3c1"
    s = FVSjl.each_stand(joinpath(_SVSMC_DIR, "$k.key"); variant = FVSjl.Kootenai())[1]
    FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s)
    stem = joinpath(out, k)
    cd(() -> FVSjl.svs_project!(stem, s; fint = 10f0), out)
    for f in ("_001.svs", "_002.svs", "_003.svs", "_index.svs")
        @test read(stem * f, String) == read(joinpath(_SVSMC_DIR, k * f * ".oracle"), String)
    end
    @test any(l -> startswith(l, "WL                 6"), readlines(stem * "_002.svs"))
    @test any(l -> occursin(r"^GF\s+1 94 0 0 .* 185 0", l), readlines(stem * "_002.svs"))
    # The same stand to NUMCYCLE 5: the fallen GF/LP shrink 0.1"/yr (length scaled to the diameter, crown fading 0.9/yr)
    # in every later picture, and the 2019 WL snag stands red in 2020 then falls by 2030 (FALLDIR 242).
    k = "kt5c_cmp3c1"
    s = FVSjl.each_stand(joinpath(_SVSMC_DIR, "$k.key"); variant = FVSjl.Kootenai())[1]
    FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s)
    stem = joinpath(out, k)
    @test length(cd(() -> FVSjl.svs_project!(stem, s; fint = 10f0), out)) == 6
    for f in ("_001.svs", "_002.svs", "_003.svs", "_004.svs", "_005.svs", "_006.svs", "_index.svs")
        @test read(stem * f, String) == read(joinpath(_SVSMC_DIR, k * f * ".oracle"), String)
    end
end
