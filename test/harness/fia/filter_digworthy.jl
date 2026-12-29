# filter_digworthy.jl — extract the DIG-WORTHY discrepancy rows from a cycle ledger CSV, EXCLUDING stands
# whose (ECOREGION-prefix, signature) has already been cornered as an accepted taxonomy class
# (test/harness/fia/state/fia_cornered_clusters.tsv). This lets the full-population coverage sweep advance to NEW strata instead
# of re-pausing every ~200 stands on an already-cornered cluster (e.g. the Appalachian 221H compounded-ULP /
# count-straddle cluster). ESCALATION GUARD: an UNCLASSIFIED signature, or a STRUCTURE/density blow-up
# (worst_col ∈ density/structure cols with max_rel ≥ 15%), is NEVER dropped — it re-surfaces for a manual trace
# even inside a cornered cluster, so a genuinely new bug in that geography still pauses the sweep.
#
# Usage: julia --project=. test/harness/fia/filter_digworthy.jl <cycle.csv> <VARIANT> [cornered.tsv]
#   prints the dig-worthy CSV rows (no header) to stdout; the orchestrator appends them to the dig-queue.
import SQLite, DBInterface
const MASTER = get(ENV, "FIA_MASTER", "/workspace/fia_restore/FIADB_FVS.db")

# base dig-worthy rule (same as run_expand_cycle.sh's historical awk): a MATERIAL, potentially-real-bug class.
const DIG_SIGS = Set(["UNCLASSIFIED", "volume_persistent", "structure_densephase",
                      "count_divergence_UNVERIFIED"])   # count divergence is a dig CANDIDATE, not auto-benign:
# it shares the signature of a real seed-invariant count/height bug (2026-09-04 IE re-diagnosis). Material ones
# (is_escalation) always surface for a SEED-TEST; sub-material ones can still be cornered by an explicit
# (ecoregion, signature) cluster taxonomy below — but never auto-dropped on the raw signature alone.
# structure/density cols whose MATERIAL divergence signals a real structure bug. TopHt is DELIBERATELY EXCLUDED
# — dig-session #2c empirically cornered the AVHT40 top-height tie-break as a ULP primitive (no global single/
# double RDPSRT sort is bit-exact; stand-dependent), and TopHt divergences with density preserved ARE that
# primitive. A TopHt-worst row in a cornered ecoregion is dropped; in a NEW ecoregion it still surfaces.
const STRUCT_ESCALATE_COLS = Set(["TPA", "BA", "SDI", "CCF", "QMD"])
const ESCALATE_REL = 15.0
# A structure blow-up must ALSO be material in ABSOLUTE terms, not just relative. The signature
# `structure_densephase` does NOT by itself imply a large absolute move: its materiality can come from a small
# 2-unit cell (e.g. CCF 56 vs 58 = 3.4%) while the row's worst_col/max_rel comes from a DIFFERENT tiny-base cell
# (BA 2 vs 3 = 33%, a ±1-unit ULP straddle). A genuine structure bug (covtyp/FORKOD/DGSCOR) moves BA/SDI/CCF by
# tens of units. struct_max_abs (ledger col 16) = the largest absolute diff among the structure cols; require it
# ≥ this floor before escalating a structure %. Both-sides-traced on CN 202567027010854 (SN 221Hb, age 3): worst
# structure abs move ≈5 units across all 10 cycles, tracks live within ±1-5, converges (BA 105=105 @2056) ⇒
# compounded-ULP small-base straddle, not a bug. Floor 10 clears it while surfacing any real ≥10-unit move.
# (Legacy 15-col rows lack the field ⇒ struct_abs=+Inf ⇒ still escalate — the conservative default is preserved.)
const STRUCT_ABS_FLOOR = 10.0
# TCuFt volume net also needs an ABSOLUTE floor (mirror of sweep_db dig_class): a real volume-equation bug moves
# 1000s of cuft; a 15% on a tiny/degenerate stand (62 cuft on 412) is not. vol_max_abs is the TCuFt-column-only
# absolute diff (ledger col 17). Also drop CNs a dig CORNERED to a named primitive (test/harness/fia/state/fia_cornered_stands.txt).
const VOL_ABS_FLOOR = 300.0
const CORNERED_STANDS_FILE = "/workspace/FVSjl/test/harness/fia/state/fia_cornered_stands.txt"
function _cornered_cns()
    s = Set{String}(); isfile(CORNERED_STANDS_FILE) || return s
    for l in eachline(CORNERED_STANDS_FILE)
        t = strip(split(l, '#')[1]); isempty(t) || push!(s, String(t))
    end
    s
end

is_dig(sig, worst_col, struct_pct, max_rel) =
    sig in DIG_SIGS || (worst_col == "TCuFt" && struct_pct < 1.0 && max_rel >= 5.0)

# escalation: never dropped even in a cornered cluster. Three principled classes:
#   • UNCLASSIFIED — always needs a manual trace.
#   • a MATERIAL structure blow-up — worst_col a structure col, signature==structure_densephase, max_rel≥15% AND
#     struct_max_abs≥FLOOR (a real ≥10-unit BA/SDI/CCF move, not a tiny-base %-inflated ±1 straddle; see above).
#   • a volume-EQUATION bug — worst_col==TCuFt (threshold-FREE total cubic) ≥15%, any signature (cf slice-41
#     FORKOD zero-vol). BdFt/SCuFt/MCuFt (merch/board step-fns) are NOT here — their large % is threshold-crossing.
#   • a MATERIAL count divergence — signature==count_divergence_UNVERIFIED (density preserved, TPA/QMD moves), same
#     gate as structure_densephase. This is NOT auto-cornered because it shares the signature of a real
#     seed-invariant count/height bug (2026-09-04 IE re-diagnosis); it must be SEED-TESTED (seed_test.jl) first.
is_escalation(sig, worst_col, max_rel, struct_abs, vol_abs) =
    sig == "UNCLASSIFIED" ||
    (sig in ("structure_densephase", "count_divergence_UNVERIFIED") && worst_col in STRUCT_ESCALATE_COLS && max_rel >= ESCALATE_REL && struct_abs >= STRUCT_ABS_FLOOR) ||
    (worst_col == "TCuFt" && max_rel >= ESCALATE_REL && vol_abs >= VOL_ABS_FLOOR)

function load_cornered(path)
    corners = Set{Tuple{String,String}}()
    isfile(path) || return corners
    for l in eachline(path)
        (isempty(strip(l)) || startswith(strip(l), "#")) && continue
        f = split(l, '\t')
        length(f) >= 2 && push!(corners, (strip(f[1]), strip(f[2])))
    end
    corners
end

function main(csv, v, cornerfile)
    corners = load_cornered(cornerfile)
    cornered_cns = _cornered_cns()
    # parse candidate rows first (cheap), collect their CNs for a single ecoregion lookup
    rows = String[]; cand = Tuple{Int,String,String,String,Float64,Float64,Float64}[]  # (idx,cn,sig,worst_col,max_rel,struct_abs,vol_abs)
    for (i, l) in enumerate(eachline(csv))
        i == 1 && continue
        f = split(l, ',')
        length(f) < 15 && continue
        cn = f[3]; worst_col = f[7]; sig = strip(f[15])
        sig == "live_crash" && continue                 # FVS-UB (jl projected, live crashed) — not dig-worthy
        String(cn) in cornered_cns && continue          # dig-CORNERED to a named primitive (fia_cornered_stands.txt)
        max_rel = something(tryparse(Float64, f[9]), 0.0)
        struct_pct = something(tryparse(Float64, f[11]), 0.0)
        # struct_max_abs is col 16, vol_max_abs (TCuFt-only) is col 17; legacy rows lack them ⇒ +Inf (still escalate).
        struct_abs = length(f) >= 16 ? something(tryparse(Float64, f[16]), Inf) : Inf
        vol_abs    = length(f) >= 17 ? something(tryparse(Float64, f[17]), Inf) : Inf
        is_dig(sig, worst_col, struct_pct, max_rel) || continue
        push!(rows, l); push!(cand, (length(rows), cn, sig, worst_col, max_rel, struct_abs, vol_abs))
    end
    isempty(cand) && return
    # one ecoregion lookup for all candidate CNs
    eco = Dict{String,String}()
    if !isempty(corners)
        inlist = join(["'" * replace(c[2], "'"=>"''") * "'" for c in cand], ",")
        db = SQLite.DB(MASTER)
        for r in DBInterface.execute(db, "SELECT STAND_CN,ECOREGION FROM FVS_STANDINIT_COND WHERE VARIANT='$v' AND STAND_CN IN ($inlist)")
            (r.STAND_CN === missing || r.ECOREGION === missing) && continue
            eco[String(r.STAND_CN)] = String(r.ECOREGION)
        end
        SQLite.close(db)
    end
    for (idx, cn, sig, worst_col, max_rel, struct_abs, vol_abs) in cand
        drop = false
        if !is_escalation(sig, worst_col, max_rel, struct_abs, vol_abs)
            e = get(eco, cn, "")
            for (pfx, csig) in corners
                # pfx "*" = GLOBAL (all ecoregions) — the taxonomy signatures verified SN-model-universal
                # (dig #1/#2/#2d: 221 Appalachian-hardwood + 223 interior-broadleaf identical); the escalation
                # guard (is_escalation) still surfaces genuine real-bug candidates regardless.
                if csig == sig && (pfx == "*" || startswith(e, pfx)); drop = true; break; end
            end
        end
        drop || println(rows[idx])
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) >= 2 || error("usage: filter_digworthy.jl <cycle.csv> <VARIANT> [cornered.tsv]")
    main(ARGS[1], ARGS[2], length(ARGS) >= 3 ? ARGS[3] : "test/harness/fia/state/fia_cornered_clusters.tsv")
end
