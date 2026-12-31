# make_cr_simfire1.jl — oracle goldens for test/fixtures/cr_simfire1/ (test_cr_simfire1.jl).
#
# Usage: julia --project=. test/harness/fire/make_cr_simfire1.jl [case ...]
#
# The simfire1 sweep regime (SIMFIRE 1.0 inside FMIn: a cycle-1 fire) on CR FIA stands, where jl under-killed:
#  * bh_crown / bh_207: Black Hills stands (KODFOR 203/207) — cr/fmcrow.f:106 puts ponderosa in crown group 25
#    (Keyser & Smith foliage/1-hr, fire/base/fmcroww.f:1105-1109, 1194-1201) ⇒ CBD/CBH ⇒ PASSIVE crowning;
#  * bh_snagbd: the PPCT fuel-model BD term reads each snag's CURRENT broken height (vut/fmcfmd.f:588-600), so an
#    inventory snag whose top broke below USHT selects model 5, not 2;
#  * latch / nonbh, latch_pp / pp: a stand of another forest after a Black Hills one, and alone: its ponderosa has group 13 in both. latch_empty: the Black Hills
#    stand has no trees. FVS keeps group 25 there (ISPMAP is DATA), so these three come from FVS with docs/patches/cr_fmcrow_black_hills_crowns.patch: FVS_REPAIRED=<folder of build.py>.
# Goldens: .sum data rows + the FVS_BurnReport/Mortality/Fuels/PotFire rows (cr_fire_dump.jl) from
# /workspace/.fvsup/oracles/FVScr_up, run as cd <dir> && sh -c 'ulimit -c 0; exec FVScr_up --keywordfile=<case>.key'.
# stands.db = the four stands copied read-only from the FIA master (FIA_MASTER, default below).
using SHA, Dates
include(joinpath(@__DIR__, "cr_fire_dump.jl"))

const ROOT = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "cr_simfire1"))
const ORACLE = haskey(ENV, "FVS_REPAIRED") ? ENV["FVS_REPAIRED"] * "/FVScr" : "/workspace/.fvsup/oracles/FVScr_up"
const MASTER = get(ENV, "FIA_MASTER", "/workspace/fia_restore/FIADB_FVS.db")
const STANDS = ("86134784010661", "77916881020004", "965570860290487", "11683209010690", "3518398010690")
# A crafted stand: 77916881020004 (its inventory snag breaks 34 → 23 ft, under USHT) + one 2.1-in, 12.5-ft live
# ponderosa (TREE_ID 900) in the understory, so the fuel-model BL ≈ BD.
const M5_STAND = "77916881020004M5"

kw(name, vals...) = rpad(name, 10) * join([lpad(string(v), 10) for v in vals])

function block(stand; ncyc = "3.0", notrees = false, wind = "10.00", treelist = false)
    join(["STDIDENT", stand, "DATABASE", "DSNin", "stands.db", "StandSQL",
          "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
          notrees ? "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = 'none'" :
                    "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL",
          "DSNOut", "FVSOut.db", "SUMMARY", "BURNREDB", "MORTREDB", "POTFIRDB", "FUELSOUT",
          (treelist ? ["TREELIDB"] : String[])..., "END",
          kw("NUMCYCLE", ncyc), "FMIn", kw("SIMFIRE", "1.0", wind, "1", "50.0"), "End",
          (treelist ? [kw("TREELIST", "0.0")] : String[])..., "ECHOSUM", "PROCESS"], "\n")
end
key(stands...) = join([block(s) for s in stands], "\n") * "\nSTOP\n"
# A Black Hills stand with no tree records ahead of a non-Black-Hills one (cr/fmcrow.f:106 comes before the ITRN.EQ.0 RETURN at :115).
key_empty_first(a, b) = block(a; notrees = true) * "\n" * block(b) * "\nSTOP\n"

const CASES = Dict(
    "bh_crown"  => key("86134784010661"),
    "bh_snagbd" => key("77916881020004"),
    "bh_207"    => key("965570860290487"),
    "nonbh"     => key("11683209010690"),
    "latch"     => key("86134784010661", "11683209010690"),
    "pp"        => key("3518398010690"),
    "latch_pp"  => key("86134784010661", "3518398010690"),
    "latch_empty" => key_empty_first("86134784010661", "11683209010690"),
    # 40-mph SIMFIRE ⇒ midflame FWIND 9.52 > 7 ⇒ the PPCT Y = 100·BD/(BD+BL) ≤ 50 test (vut/fmcfmd.f:604-618) picks model
    # 5 vs 6. BL 0.2128 (the added 2.1"/12.5' PP) sits between BD on the top-killed snag (0.2021, FMSVOL to HTIH 23 ft)
    # and the whole death-form bole (0.2204): FVS takes model 5.
    # Black Hills ponderosa volume 203FW2W122: SHP_BH's REAL*4 RHI2 = RHI1+RHLONGI (f_other.f) feeds SF_HS ⇒ HT1PRD ⇒
    # FVS_TreeList Ht2TDCF/Ht2TDBF bit-for-bit (a double-precision RHI2 is 1 ULP low on 86134784010661 PP D9.9/H26).
    "bh_treelist" => join([block(s; ncyc = "2.0", treelist = true) for s in ("86134784010661", "77916881020004")], "\n") *
                     "\nSTOP\n",
    "bd_magnitude" => join([block(M5_STAND; ncyc = "2.0", wind = "40.00")], "\n") * "\nSTOP\n",
)

function build_stands_db(out)
    isfile(out) && rm(out)
    db = SQLite.DB(out)
    DBInterface.execute(db, "ATTACH DATABASE 'file:$MASTER?mode=ro' AS m")
    inl = join(("'$s'" for s in STANDS), ",")
    for t in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND")
        DBInterface.execute(db, "CREATE TABLE main.$t AS SELECT * FROM m.$t WHERE STAND_CN IN ($inl)")
    end
    DBInterface.execute(db, "DETACH DATABASE m")
    cols(t) = [String(r.name) for r in DBInterface.execute(db, "PRAGMA table_info($t)")]
    sc = join(("\"$c\"" for c in cols("FVS_STANDINIT_COND") if c != "STAND_CN"), ",")
    DBInterface.execute(db, "INSERT INTO FVS_STANDINIT_COND (STAND_CN,$sc) SELECT '$M5_STAND',$sc FROM FVS_STANDINIT_COND " *
                            "WHERE STAND_CN = '77916881020004'")
    tc = join(("\"$c\"" for c in cols("FVS_TREEINIT_COND") if c != "STAND_CN"), ",")
    DBInterface.execute(db, "INSERT INTO FVS_TREEINIT_COND (STAND_CN,$tc) SELECT '$M5_STAND',$tc FROM FVS_TREEINIT_COND " *
                            "WHERE STAND_CN = '77916881020004'")
    one = DBInterface.execute(db, "SELECT rowid FROM FVS_TREEINIT_COND WHERE STAND_CN = '$M5_STAND' AND HISTORY = 1 " *
                                  "ORDER BY rowid LIMIT 1") |> first
    DBInterface.execute(db, "INSERT INTO FVS_TREEINIT_COND (STAND_CN,$tc) SELECT STAND_CN,$tc FROM FVS_TREEINIT_COND " *
                            "WHERE rowid = $(one.rowid)")
    DBInterface.execute(db, "UPDATE FVS_TREEINIT_COND SET TREE_ID = 900, TREE_CN = 'm5', DIAMETER = 2.1, HT = 12.5, " *
                            "CRRATIO = 50 WHERE rowid = last_insert_rowid()")
    close(db)
end

# main() rebuilds everything; `make_cr_simfire1.jl case ...` (re)generates only the named cases on the existing stands.db.
function main(only = String[])
    mkpath(ROOT)
    isempty(only) && build_stands_db(joinpath(ROOT, "stands.db"))
    for (c, k) in sort(collect(CASES); by = first)
        isempty(only) || c in only || continue
        work = mktempdir()
        cp(joinpath(ROOT, "stands.db"), joinpath(work, "stands.db"))
        write(joinpath(work, "$c.key"), k)
        # FVS ends with STOP 20 when it printed a run-time error (FMSOILHEAT on these stands) — the outputs stand
        run(Cmd(`sh -c "ulimit -c 0; exec $ORACLE --keywordfile=$c.key"`; dir = work, ignorestatus = true))
        cp(joinpath(work, "$c.sum"), joinpath(ROOT, "$c.live.sum"); force = true)
        write(joinpath(ROOT, "$c.live.fire.tsv"), join(cr_fire_dump(joinpath(work, "FVSOut.db")), "\n") * "\n")
        write(joinpath(ROOT, "$c.key"), k)
        rm(work; recursive = true)
        println("$c done")
    end
    isempty(only) || return
    write(joinpath(ROOT, "PROVENANCE.toml"),
          "[cr]\noracle = \"$ORACLE\"\nsha256 = \"$(bytes2hex(open(sha256, ORACLE)))\"\ndate = \"$(Dates.today())\"\n" *
          "stands = [$(join(("\"$s\"" for s in STANDS), ", "))]\n")
end

main(ARGS)
