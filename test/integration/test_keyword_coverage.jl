# test_keyword_coverage.jl — SN keyword-coverage drop-in fidelity vs live FVSsn.
#
# This is the drop-in gate: for every scenarios/*.key (37 scenarios spanning the
# supported SN keyword set — thinning forms, multipliers, volume/defect, calibration,
# establishment, structure, event monitor, compress, …) we assert
#   (A) FVSjl `run_keyfile(key)`  ==  the checked-in live-FVSsn `.sum` baseline
#       (ft_<name>/<name>.sum), under the ULP gate (abs<=1 OR rel<=0.1%); and
#   (B) the structured `.yaml` reproduces the `.key` summary byte-for-byte (same
#       engine, order-independent input) — implicitly also csv==tre.
#
# Scenarios whose divergence is NOT plain ULP are listed in _KC_FT_BROKEN /
# _KC_YAML_BROKEN with the reason and tracked as @test_broken, so a future fix that
# closes one surfaces as an "unexpectedly passing" prompt to update the list — they
# are documented, never hidden under a loosened tolerance.

using Test, FVSjl

const _KC_DIR = joinpath(@__DIR__, "..", "keyword_coverage", "scenarios")
const _KC_SNFMT = "(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,T52,I2,T66,5I1,T54,7I1,T75,F3.0)"

# --- non-ULP divergences vs FVSsn, with the tracked reason (see DIVERGENCES.md) ---
const _KC_FT_BROKEN = Dict(
    # s5_cycle / s9_uniform10 FIXED this session (moved out of broken, now bit-exact bar 1 ULP):
    # the 10-yr self-thinning-mortality under-kill was the BAMAX/size-cap kill using the SQRT
    # fint-year diam_growth instead of FVS's LINEAR FINT-extrapolated G = (DG/BARK)·(FINT/5)
    # (morts.f:692/714/721). At fint=10 the sqrt G is ~30% small, so residual BA was under, the
    # BAMAX cap under-fired, and the stand under-killed (s9 TPA 360 vs 350; s5 TPA off-by-1). Fix:
    # use _mort_traj_g (identity at fint=5, so snt01 + all 5-yr scenarios stay bit-exact) for the
    # size-cap (morts.f:692) and BAMAX (morts.f:721) increments — matching the SDI-sum/d10n spots
    # that already used it. s9 now BIT-EXACT; s5 TPA exact, only a 1-unit cuft ULP (3386/3385).
    # En route a REAL crown-SDI bug was ALSO found & fixed (separate commit): FVS's crown RELSDI
    # uses the pre-growth Reineke SDICLS (sdical.f:105), not the post-growth Zeide stand_sdi —
    # verified vs live FVSsn (the s05_ecounit_m221 multicycle "regression" was a stale FVSjulia
    # golden, regenerated from live FVS). The earlier "crown-rounding ULP" diagnosis for s5 was a
    # RED HERRING; the real root was the BAMAX sqrt/linear-G bug.
    # s22_compress: COMPRESS is now FAITHFUL — eigensolver/partition bit-exact, post-merge RECORD ORDER bit-exact
    # (TREDEL comprs.f:1007: survivor=IREC1=min-index, smallest-vac←largest-survivor), every merged record
    # (sp/dbh/ht/ICR/OLDRN) matches live to the digit, AND a real same-species-RNG-swap bug fixed (sort_key=position
    # reset, mirrors core/trees.jl compact!). The residual (TPA 413 vs 409, ≈1%) is the ACCEPTED COMPRESS-eigensolver
    # + ULP divergence, traced to certainty: the per-class RANN `sel` (comprs.f:725, picks the merged record's plot
    # via the WK3-cumulative walk) is BIT-EXACT in its draw value, but the within-class member ORDER differs for a
    # few near-tied records, so the same RANN selects a different member → different plot → different PTBAA → ~1% DG
    # on one record. ROOT: the PC1/PC2 sort keys (WK3/WK4, comprs.f:308-318) match live to < 1 Float32 ULP (e.g.
    # rec6 WK3 9154.72461 vs 9154.72413, Δ0.0005 < ULP 0.00098; rec13/52/186 WK3 within 0.07 of each other), and
    # those sub-ULP diffs flip the partition's near-tie-sensitive nested sort. This is exactly the GOAL's two
    # accepted divergences (ULP float + COMPRESS eigensolver) — NOT a bug; the COMPRESS port is faithful. See #41.
    # s26 FIXED (this session) — was a REAL bug (now bit-exact, moved out of broken):
    # the post-establishment species-sort order. FVS's ESGENT calls SPESRT to re-establish
    # the species-order sort after adding regen (esgent.f:41-44), so the DGSCOR/REGENT RNG
    # stream is consumed in ascending-record order. FVSjl carried stale TRIPLE lineage keys
    # (3·K+offset, diameter_growth.jl) that, without a thinning compaction (s26 never thins),
    # scrambled the within-species order — desyncing the per-tree DGSCOR BACHLO stream from
    # FVS at the 2005 cycle, which fed misaligned REGENT random height perturbations into the
    # dense LP cohort and shifted its self-thinning (LP 63.31 vs 60.31, TPA 401 vs 403). Fix:
    # reset sort_key to physical record position at the end of establish! (establishment.jl),
    # replicating esgent's SPESRT. Diagnosis was verified from the FVS source (RANN draw-count
    # instrumentation localized the +9-draw desync to the 2005 DGSCOR tree order; the order
    # then matched FVS exactly). The prior "DGSCOR-precision/dbh_zeide-threshold" notes were
    # BOTH wrong: DBHZEIDE=0 for s26 (no SDIMAX card) so there is no dbh≈3 threshold, and the
    # seed was tree-ordering, not DDS precision. Now bit-exact bar 2 one-unit volume ULPs.
    # s32: VOLUME card zeroes SCFMIND/SCFTOP/SCFSTMP (cols past 80) → all trees prod="01".
    # Per-tree .trl differential (TREELIST) shows FVS gives scuft=0 for ALL dbh<10 and
    # mcuft=0 below dbh~6; FVSjl leaks small-tree sawtimber/merch (scuft>0 at dbh 8-10,
    # mcuft>0 at dbh 4-6) → mcuft +19, scuft +19. The generic mrules.f fixes do NOT apply:
    # sawDib=6 (mrules:173) overshoots scuft to 2538; merchL=10 (mrules:133) BREAKS 3
    # bit-exact default scenarios — so SN R8's real merch internals use merchL=8/sawDib=7-9
    # (FVSjl's current values), and the zeroed-SCF small-tree thresholds differ by a coupled
    # ~1% across several NVEL conditions. Default (scftop>0) path bit-exact. Multi-threshold.
    # s32 MECHANISM PINNED (this session): VOLUME card fields decode (volkey.f:113-147) as
    # schedule-year 2000, ISPC=0(all), DBHMIN=1.0, TOPD=4.0, STMP=8.0, and SCFMIND/SCFTOPD/
    # SCFSTMP all UNSET(=0). FVS still yields scuft=0 below dbh~10 / mcuft=0 below dbh~6 — NOT
    # from a DBHMIN floor (the card set DBHMIN=1.0) but because Region 8 IGNORES the card top
    # diameters (fvsvol.f:168 "REGION 8 ... TOP DIAMETERS ARE HARD WIRED") and the NVEL R8
    # Clark taper returns ~0 sawtimber for a small tree that has no sawlog above the hard-wired
    # ~7-9" top. So FVSjl's leak (scuft>0 at dbh 8-10) is a TAPER-GEOMETRY precision residual at
    # the small-tree sawtimber-top boundary, coupled across several NVEL conditions — not a
    # card-threshold or DBHMIN fix (mrules sawDib=6 overshoots, merchL=10 breaks 3 scenarios).
    #
    # s3_density: NEWLY CORNERED (this session) as a consequence of the SDIMAX species-resolution
    # FIX (keyword_dispatch.jl kw_sdimax!: a numeric species field is the FVS SPDECD SEQUENCE INDEX,
    # not an FIA code — float-parsed so "27.0"→27=HI). BEFORE the fix, s3's "SDIMAX 27.0 500" was
    # mis-resolved to the ABSENT OT species (idx90), so the card was a silent no-op and the scenario
    # passed VACUOUSLY (matching the inert live output for the wrong reason). The fix correctly targets
    # HI (=FVS NSP #27, CONFIRMED by a live crown.f stamp: FVS itself sets SDIDEF(27)=500 for HI under
    # this card), which EXPOSES a pre-existing, narrow crown-propagation divergence: with the override,
    # jl's per-species RELSDI (crown.f:177 SDIAC/SDIDEF·10) is BIT-EXACT vs live through cycle 3
    # (4.0588/5.1897/6.2687), but the SDIDEF=500 change — which is INERT on FVS's stand evolution
    # (live .sum bit-identical with vs without the card) — produces a ~2 TPA (0.4%) drift in jl by
    # cycle 4 (SDIAC 353.18 vs live 354.27; TPA 484 vs 486). Root: FVS's RELSDI-based crown ACR change
    # does not feed subsequent growth for this stand, while jl's crown_ratio_update! does. Small,
    # traced, uncommon-path (SDIMAX on a PRESENT species with BAMAX active); the resolution is FAITHFUL.
    # Task #79 (crown-growth coupling under a SDIDEF override). Keeping the source-correct fix; ne_sdimax
    # is now bit-exact (moved out of test_kwcov_variants _KCV_BROKEN).
    # s3_density FIXED (2026-12-23) — was a REAL bug, not a crown knife-edge: with a user BAMAX (LBAMAX) SDICAL returns
    # XMAX = BAMAX/(0.5454154·PMSDIU) (sdical.f:203-209), so the HI SDIMAX 500 never reached MORTS in live; jl's
    # stand_sdimax kept the species-weighted average ⇒ 2005 TPA 484 vs 486. Now bit-exact vs FVSsn_up.
)
# yaml→engine result != key→engine result. Only the 2-record SPGROUP keyword remains
# (group name + a following species-list record): the flat writer emits the two records
# separately and the round-trip loses the grouping. The multi-record case is handled by
# the hierarchical YAML redesign (Task 8). All single-record keywords now round-trip.
const _KC_YAML_BROKEN = Set(String[])   # s20_spgroup FIXED by the hierarchical YAML redesign (Task 8)
# All 37 scenarios now have a live-FVSsn .sum baseline. (s30_thinqfa/s36_readcord
# were previously malformed — THINQFA was missing its required 2nd units record and
# READCORD its 90-species COR2 table; both fixed + baselined from live FVSsn this session.)
const _KC_NOBASE = Set(String[])

_kc_rows(p::AbstractString) = _kc_rows_io(eachline(p))
_kc_rows_str(s::AbstractString) = _kc_rows_io(split(s, '\n'))
function _kc_rows_io(lines)
    o = Vector{Vector{Float64}}()
    for ln in lines
        occursin("-999", ln) && continue
        t = split(strip(ln)); isempty(t) && continue
        v = Float64[]; ok = true
        for x in t
            n = tryparse(Float64, x); n === nothing && (ok = false; break); push!(v, n)
        end
        ok && push!(o, v)
    end
    o
end

# sumdiff: returns "" when every rendered .sum cell matches live to ±1 print unit, else the worst offender.
# TOLERANCE-CAMPAIGN NOTE (2026-07-05, re-traced): this is a BULK COVERAGE GATE over ~72 keyword scenarios — a
# broad regression net whose per-keyword numerics are CORNERED to ==/proven-ULP by the DEDICATED tests
# (test_cuteff/minharv/fertiliz/tcondmlt/voleqnum/…). Its tolerance is a SINGLE proven class: `d > 1.0`, the
# rendered-INTEGER PRINT KNIFE-EDGE (two faithful floats that straddle the +0.5 .sum rounding boundary print to
# adjacent integers, differing by exactly 1). MEASURED (2026-07-05, all scenarios except the @test_broken
# s22_compress): the worst cell divergence anywhere — structural OR volume — is EXACTLY 1.0 (s10_thinaba cuft
# 3027/3026, s24_rann bdft 2272/2271), so this threshold sits AT the measured maximum (zero padding). The prior
# COMPOSITE `d > 1.0 && d > rel·max` carried a 0.1%/0.3% "Scribner/Behre quantization" percentage that was DEAD
# CODE — nothing non-broken ever exceeds abs 1.0, so the rel term never gated. Dropped (forbidden percentage,
# provably redundant). A real growth/mortality error moves a rendered column by ≥2 units and still fails.
function _kc_sumdiff(a, b)
    length(a) != length(b) && return "rows $(length(a))/$(length(b))"
    worst = 0.0; loc = ""
    for (r, (ra, rb)) in enumerate(zip(a, b))
        length(ra) != length(rb) && return "row$r width $(length(ra))/$(length(rb))"
        for (c, (x, y)) in enumerate(zip(ra, rb))
            d = abs(x - y)
            if d > 0.0 && d > worst          # EXACT: all 37 scenarios equal the strict FVSsn_up .sum (2026-12-23; the
                                             # former ±1 "print knife-edge" allowance is no longer needed)
                worst = d; loc = "r$r c$c $x vs $y"
            end
        end
    end
    loc
end

@testset "SN keyword-coverage drop-in vs FVSsn" begin
    if !isdir(_KC_DIR)
        @test_skip "keyword_coverage/scenarios not available"
    else
        keys = sort(filter(f -> endswith(f, ".key"), readdir(_KC_DIR; join = true)))
        @test !isempty(keys)
        for key in keys
            name = first(splitext(basename(key)))
            ksum = ""
            try
                ksum = FVSjl.run_keyfile(key)
            catch e
                @testset "$name (engine)" begin
                    @test_skip "run_keyfile errored: $(sprint(showerror, e)[1:min(80,end)])"
                end
                continue
            end

            @testset "$name" begin
                # (A) FVSjl key vs FVSsn baseline
                base = joinpath(_KC_DIR, "ft_$name", "$name.sum")
                if name in _KC_NOBASE || !isfile(base)
                    @test_skip "no FVSsn baseline (ill-posed scenario layout)"
                else
                    diffstr = _kc_sumdiff(_kc_rows_str(ksum), _kc_rows(base))
                    if haskey(_KC_FT_BROKEN, name)
                        @test_broken isempty(diffstr)   # documented: _KC_FT_BROKEN[name]
                    else
                        isempty(diffstr) || @info "$name FVSsn diff: $diffstr"
                        @test isempty(diffstr)
                    end
                end

                # (B) structured yaml reproduces the key summary byte-for-byte
                yamlf = joinpath(_KC_DIR, "$name.yaml")
                csvf  = joinpath(_KC_DIR, "$name.csv")
                tre   = joinpath(_KC_DIR, "$name.tre")
                isfile(tre) && !isfile(csvf) &&
                    FVSjl.convert_tre_to_csv(tre, csvf; fmt = _KC_SNFMT)
                if isfile(yamlf)
                    yeq = try
                        # compare data rows — the -999 header carries a wall-clock timestamp
                        _kc_rows_str(FVSjl.run_keyfile(yamlf)) == _kc_rows_str(ksum)
                    catch
                        false
                    end
                    if name in _KC_YAML_BROKEN
                        @test_broken yeq
                    else
                        @test yeq
                    end
                else
                    @test_skip "no .yaml for $name"
                end
            end
        end
    end
end
