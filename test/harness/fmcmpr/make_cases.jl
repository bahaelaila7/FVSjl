# make_cases.jl — oracle goldens for the FFE tree-list compression / stale-slot fixtures (test/fixtures/fmcmpr/<v>/).
#
# Usage: julia --project=. test/harness/fmcmpr/make_cases.jl [v ...] [--only=stem1,stem2]
#
# Each case is one FIA stand (the tiered fixture's stands.db) projected with the FFE active and a COMPRESS (comcup.f →
# COMPRS → FMCMPR, fire/base/fmcmpr.f) or a record-deleting thin (EC: the ec/fmcfmd.f:171-176 QMD loop that reads slot
# I=14 past ITRN), plus the FFE reports + their DBS tables, so the compression's FFE per-tree merge (CROWNW/OLDCRW/OLDHT/
# OLDCRL/GROW) is compared through the fuel / snag / carbon / potential-fire / burn outputs and the .sum.
# Goldens = /workspace/.fvsup/oracles/FVS<v>_up (built exactly from /workspace/.fvsup/tmp/strict/fvs), run as
#   cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<stem>.key'
# Written to test/fixtures/fmcmpr/<v>/<stem>.{key,live.sum,<Table>.csv,tables} + stands.db; PROVENANCE.toml records the
# oracle path + sha256 + date.
using SHA
include(joinpath(@__DIR__, "..", "tiered", "tiered_common.jl"))

const ROOT = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "fmcmpr"))
# ESCPRS (strp/escprs.f, after FMMAIN) — the LS stand whose 1404 fire-killed stump sprouters overflow MAXTRE twice in the
# SIMFIRE cycle (esuckr.f:252-256), so COMPRS → FMCMPR runs with FMMAIN's post-fire FMPROB. Own sub-root (its stand DB).
const ESC_ROOT = joinpath(ROOT, "escprs")
const ESC_DB = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "east_sweep", "ls_21863944010661@simfire.db"))
const ORACLE = Dict(v => "/workspace/.fvsup/oracles/FVS$(v)_up" for v in ("sn", "ls", "ie", "ec"))
const STAND = Dict("sn" => "157577477010854", "ls" => "1536031362290487", "ie" => "4769882010690",
                   "ec" => "450445010497")

kw(name, vals...) = rpad(name, 10) * join([v === nothing ? " "^10 : lpad(string(v), 10) for v in vals])

const REPORTS = ["BURNREPT", "MORTREPT", "CARBREPT", "POTFIRE", "FUELOUT", "SNAGSUM", "DWDVLOUT"]
const TOGGLES = ["SUMMARY", "BURNREDB", "MORTREDB", "CARBREDB", "POTFIRDB", "FUELSOUT", "SNAGSUDB", "DWDVLDB"]

sf(c) = kw("SIMFIRE", "$(c).0", "10.00", 1, "50.0")
cmp(c, n, p = 50) = kw("COMPRESS", "$(c).0", "$(n).0", "$(p).0")
thindbh(c, lo, hi) = kw("THINDBH", "$(c).0", "$(lo).0", "$(hi).0", "1.0", "0.0", "0.0", "0.0")

# stem => (main-context cards, FMIn cards). Cycle-number dates; tripling runs in cycles 1-2 (ICL4=2), so a cycle-2
# COMPRESS still triples its own cycle (grincr.f:74 latches LTRIP before COMCUP) and a cycle-3 one does not.
# cases on another stand of the variant's stands.db
const SYNTH = "450445010497016"
const CASE_STAND = Dict("ec_synth_thin1_fire1" => SYNTH, "ec_synth_thin1_fire2" => SYNTH, "ec_synth_thin2_fire3" => SYNTH)

"Add the SYNTH stand to the EC fixture stands.db (a copy): 450445010497's stand row, its 16 largest live trees ×8 TPA as
western larch (ec/fmcfmd.f cover type WLCT: the fuel-model weights are an ALGSLP of QMD itself, fmcfmd.f:463-477)."
function add_synth!(path)
    db = SQLite.DB(path)
    DBInterface.execute(db, "DELETE FROM FVS_STANDINIT_COND WHERE STAND_CN = '$SYNTH'")
    DBInterface.execute(db, "DELETE FROM FVS_TREEINIT_COND WHERE STAND_CN = '$SYNTH'")
    DBInterface.execute(db, "CREATE TEMP TABLE s AS SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '450445010497'")
    DBInterface.execute(db, "UPDATE s SET STAND_CN = '$SYNTH'")
    DBInterface.execute(db, "INSERT INTO FVS_STANDINIT_COND SELECT * FROM s")
    DBInterface.execute(db, "CREATE TEMP TABLE t AS SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '450445010497' " *
                            "AND HISTORY = 1 ORDER BY DIAMETER DESC, TREE_CN LIMIT 16")
    DBInterface.execute(db, "UPDATE t SET STAND_CN = '$SYNTH', TREE_COUNT = TREE_COUNT * 8, TREE_CN = TREE_CN || 'S', " *
                            "SPECIES = '73'")
    DBInterface.execute(db, "INSERT INTO FVS_TREEINIT_COND SELECT * FROM t")
    SQLite.close(db)
end
# SN stand with an FVS_STANDINIT FUEL_* row (dbsstandin.f:396-458 → FUELINIT 2521 / FUELSOFT 2553 activities, :1069-1075):
# 157577477010854's stand + trees under a new STAND_CN, with hard 1-3"/3-6"/litter and soft 3-6" loads set.
const FUELROW = "157577477010854F"
function add_fuelrow!(path)
    db = SQLite.DB(path)
    DBInterface.execute(db, "DELETE FROM FVS_STANDINIT_COND WHERE STAND_CN = '$FUELROW'")
    DBInterface.execute(db, "DELETE FROM FVS_TREEINIT_COND WHERE STAND_CN = '$FUELROW'")
    DBInterface.execute(db, "CREATE TEMP TABLE s AS SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '157577477010854'")
    DBInterface.execute(db, "UPDATE s SET STAND_CN = '$FUELROW', FUEL_1_3_H = 4.5, FUEL_3_6_H = 7.25, FUEL_LITTER = 3.0, " *
                            "FUEL_3_6_S = 2.5")
    DBInterface.execute(db, "INSERT INTO FVS_STANDINIT_COND SELECT * FROM s")
    DBInterface.execute(db, "CREATE TEMP TABLE t AS SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '157577477010854'")
    DBInterface.execute(db, "UPDATE t SET STAND_CN = '$FUELROW', TREE_CN = TREE_CN || 'F'")
    DBInterface.execute(db, "INSERT INTO FVS_TREEINIT_COND SELECT * FROM t")
    SQLite.close(db)
end
for c in ("sn_dbfuel_fire1", "sn_dbfuel_finit_fire1", "sn_dbfuel_finit_fire2"); CASE_STAND[c] = FUELROW; end
# (root, stand, stands.db source, NUMCYCLE)
const CASE_SRC = Dict("escprs/ls" => (ESC_ROOT, "21863944010661", ESC_DB, 5))
const CASES = Dict(
    "escprs/ls" => ["sprout_fire2" => (String[], [sf(2)]),
                    "sprout_fire2_cmp3" => ([cmp(3, 1500)], [sf(2)])],
    "sn" => [# SIMFIRE in the first cycle (no COMPRESS): FMCBA's first-cycle down-wood load + the cycle-1 fire
             "fire1_only" => (String[], [sf(1)]),
             # FUELFOTO (fmin.f:2256 OPNEWs only a valid ref+code) and the first-year FMCBA activity pick (sn/fmcba.f:290-369:
             # the LAST not-done card of each kind, OPDONE'd; fmburn.f:588's FMCBA(IYR,0) re-entry applies the earlier one)
             "foto_bad_fire1" => (String[], [kw("FUELFOTO", 1, 99), sf(1)]),
             "foto_two_fire1" => (String[], [kw("FUELFOTO", 1, 5), kw("FUELFOTO", 3, 20), sf(1)]),
             "foto_badlast_fire1" => (String[], [kw("FUELFOTO", 1, 5), kw("FUELFOTO", 1, 99), sf(1)]),
             "finit_two_fire1" => (String[], [kw("FUELINIT", nothing, "5.0", nothing, nothing, nothing, "2.0"),
                                              kw("FUELINIT", "1.5", nothing, "8.0"), sf(1)]),
             "finit_two_fire2" => (String[], [kw("FUELINIT", nothing, "5.0", nothing, nothing, nothing, "2.0"),
                                              kw("FUELINIT", "1.5", nothing, "8.0"), sf(2)]),
             "fsoft_two_fire1" => (String[], [kw("FUELSOFT", nothing, nothing, "3.0", "4.0"),
                                              kw("FUELSOFT", "0.5", nothing, nothing, nothing, "6.0"), sf(1)]),
             "foto_finit_fire1" => (String[], [kw("FUELFOTO", 3, 20), kw("FUELINIT", nothing, "5.0"), sf(1)]),
             "dbfuel_fire1" => (String[], [sf(1)]),
             "dbfuel_finit_fire1" => (String[], [kw("FUELINIT", nothing, nothing, "9.0"), sf(1)]),
             "dbfuel_finit_fire2" => (String[], [kw("FUELINIT", nothing, nothing, "9.0"), sf(2)]),
             "cmp2_fire2" => ([cmp(2, 20)], [sf(2)]),
             # COMCUP order: the records a cycle-2 fire killed outright reach cycle 3 with PROB 0 and are TREDELed at CUTS
             # entry (cuts.f:255-275) before COMCUP's COMPRS (comcup.f:118) classifies the list (IE: 846 → 819 records)
             "fire2_cmp3" => ([cmp(3, 25)], [sf(2)]),
             "cmp3_fire3" => ([cmp(3, 25)], [sf(3)]),
             "cmp3_fire4" => ([cmp(3, 25)], [sf(4)])],
    "ls" => ["cmp2_fire2" => ([cmp(2, 30)], [sf(2)]),
             "cmp3_fire3" => ([cmp(3, 40)], [sf(3)]),
             "cmp3_fire4" => ([cmp(3, 40)], [sf(4)])],
    "ie" => ["fire1_only" => (String[], [sf(1)]),
             "cmp2_fire2" => ([cmp(2, 30)], [sf(2)]),
             "fire2_cmp3" => ([cmp(3, 40)], [sf(2)]),
             "cmp3_fire3" => ([cmp(3, 40)], [sf(3)]),
             "cmp3_fire4" => ([cmp(3, 40)], [sf(4)])],
    "ec" => ["cmp2_fire2" => ([cmp(2, 30)], [sf(2)]),
             "cmp3_fire3" => ([cmp(3, 40)], [sf(3)]),
             "cmp3_fire4" => ([cmp(3, 40)], [sf(4)]),
             # ITRN < 14 after a cycle-3 COMPRESS (no tripling from then on): ec/fmcfmd.f QMD reads FMPROB(14)/DBH(14)
             "cmp3to10_fire3" => ([cmp(3, 10)], [sf(3)]),
             "cmp3to10_fire4" => ([cmp(3, 10)], [sf(4)]),
             # ITRN < 14 after a record-deleting thin (CUTS → TREDEL, tremov.f swaps): NOTRIPLE keeps the list at 78
             # records; cutting every tree below 10" leaves fewer than 14 before the FMMAIN fuel-model passes
             "notrip_thin1_fire2" => (["NOTRIPLE", thindbh(1, 0, 10)], [sf(2)]),
             "notrip_thin2_fire2" => (["NOTRIPLE", thindbh(2, 0, 10)], [sf(2)]),
             "thin3_fire3" => ([thindbh(3, 0, 16)], [sf(3)]),
             # SYNTH stand (add_synth!): the 16 largest live trees of 450445010497 at 8× their TREE_COUNT, as larch; the
             # cut leaves 11 records of a WLCT cover type, whose fuel-model weights are a function of QMD, so the stale
             # slot-14 QMD (FMPROB(14) from FMSDIT, DBH(14) from the thin's TREMOV swap) decides the fuel models
             "synth_thin1_fire1" => (["NOTRIPLE", thindbh(1, 0, 9)], [sf(1)]),
             "synth_thin1_fire2" => (["NOTRIPLE", thindbh(1, 0, 9)], [sf(2)]),
             "synth_thin2_fire3" => (["NOTRIPLE", thindbh(2, 0, 9)], [sf(3)])],
)

function casekey(v, name, main, fmin, toggles = TOGGLES)
    stand, ncyc = haskey(CASE_SRC, v) ? (CASE_SRC[v][2], CASE_SRC[v][4]) :
                  (get(CASE_STAND, "$(basename(v))_$(name)", STAND[v]), 6)
    L = String["STDIDENT", stand, "DATABASE", "DSNout", "out.db", "DSNin", "stands.db", "StandSQL",
               "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
               "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "END",
               kw("NUMCYCLE", "$(ncyc).0")]
    append!(L, main)
    fmin === nothing || (push!(L, "FMIn"); append!(L, fmin); append!(L, REPORTS); push!(L, "End"))
    push!(L, "DATABASE"); append!(L, toggles); push!(L, "END")
    append!(L, ["ECHOSUM", "PROCESS", "STOP"])
    join(L, "\n") * "\n"
end

function main()
    vs = [a for a in ARGS if !startswith(a, "--")]; isempty(vs) && (vs = ["sn", "ls", "ie", "ec", "escprs/ls"])
    only = [split(replace(a, "--only=" => ""), ",") for a in ARGS if startswith(a, "--only=")]
    only = isempty(only) ? nothing : only[1]
    for v in vs
        dir = joinpath(ROOT, v); mkpath(dir)
        cp(haskey(CASE_SRC, v) ? CASE_SRC[v][3] : joinpath(TIERED_ROOT, v, "stands.db"), joinpath(dir, "stands.db"); force = true)
        chmod(joinpath(dir, "stands.db"), 0o644)
        v == "ec" && add_synth!(joinpath(dir, "stands.db"))
        v == "sn" && add_fuelrow!(joinpath(dir, "stands.db"))
        ov = basename(v)
        for (name, spec) in CASES[v]
            stem = "$(ov)_$(name)"
            only !== nothing && !(stem in only) && continue
            work = mktempdir()
            write(joinpath(work, stem * ".key"), casekey(v, name, spec...))
            cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
            run(pipeline(Cmd(`sh -c "ulimit -c 0; exec $(ORACLE[ov]) --keywordfile=$(stem).key"`; dir = work,
                             ignorestatus = true), stdout = devnull, stderr = devnull))
            sumf = joinpath(work, stem * ".sum")
            isfile(sumf) || (@warn "NO live .sum" stem; continue)
            cp(joinpath(work, stem * ".key"), joinpath(dir, stem * ".key"); force = true)
            cp(sumf, joinpath(dir, stem * ".live.sum"); force = true)
            for f in readdir(dir); startswith(f, stem * ".") && endswith(f, ".csv") && rm(joinpath(dir, f)); end
            tabs = db_tables(joinpath(work, "out.db"))
            for t in tabs
                hdr, rows = db_table_rows(joinpath(work, "out.db"), t)
                write_csv(joinpath(dir, "$(stem).$(t).csv"), hdr, rows)
            end
            write(joinpath(dir, stem * ".tables"), join(tabs, "\n") * "\n")
            outf = joinpath(work, stem * ".out")
            errs = isfile(outf) ? [strip(l) for l in eachline(outf) if occursin(r"ERROR|\*\*\*\*\*\*|FVS\d\d ", l)] : String[]
            println("$stem: $(length(tabs)) tables", isempty(errs) ? "" : "  FVS messages: " * join(unique(first.(errs, 90)), " | "))
            rm(work; recursive = true, force = true)
        end
    end
    open(joinpath(ROOT, "PROVENANCE.toml"), "w") do io
        println(io, "# fmcmpr goldens — LIVE oracle: upstream strict builds (/workspace/.fvsup/tmp/strict/fvs = FVS 5fa2d247 + NVEL 3d9780de + patches)")
        println(io, "date = \"", Base.Libc.strftime("%Y-%m-%d", time()), "\"")
        for v in sort(collect(keys(ORACLE)))
            isfile(ORACLE[v]) && println(io, "oracle_$(v) = \"$(ORACLE[v])\"\nsha256_$(v) = \"", bytes2hex(open(sha256, ORACLE[v])), "\"")
        end
        println(io, "command = \"cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<stem>.key'  (generator: test/harness/fmcmpr/make_cases.jl)\"")
    end
end
main()
