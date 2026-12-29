# make_cases.jl — oracle goldens for the engine-driven SVS fixtures (test/fixtures/svs_engine/<v>/).
#
# Usage: julia --project=. test/harness/svs/make_cases.jl [v ...] [--only=case1,case2]
#
# Each case is one FIA stand (copied from the tiered fixture's stands.db) projected with the SVS keyword on, so every
# SVS picture (<case>_NNN.svs), the picture index (<case>_index.svs) and any SVGRND ground file (*.grd) is produced by
# the SVS seams the engine drives (SVSTART, GRINCR "Beginning of cycle", SVCUTS, SVMORT, SVESTB(1), SVTRIP, the
# fire pictures, "End of projection"). Goldens = /workspace/.fvsup/oracles/FVS<v>_up (built from
# /workspace/.fvsup/tmp/strict/fvs), run as
#   cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<case>.key'
# Written to test/fixtures/svs_engine/<v>/<case>.key + <file>.oracle for each SVS output + <case>.live.sum + stands.db.
# A case may run several stands (`more` blocks: the COMMON SVS/FFE state one stand hands the next), read its own input DB
# (`db`: stands.db with PHOTO_REF/PHOTO_CODE set, written as <db>), or have a directory named like its keyword file
# (`kwdir`: SVOUT/SVGRND then put the pictures in it, svout.f:195-214 — their goldens are stored flat, the test looks
# for them in <case>/).
using SHA, Dates, SQLite, DBInterface
include(joinpath(@__DIR__, "..", "cuts", "compute_rows.jl"))

const ROOT = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "svs_engine"))
const TIERED = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "tiered"))
const ORACLE = Dict(v => "/workspace/.fvsup/oracles/FVS$(v)_up" for v in ("kt", "ie"))
# stands: a 4-subplot stand with inventory dead trees per variant (SVGTPL subdivision, per-plot SVESTB/SVRMOV lotteries,
# the SVESTB dead-record branch), plus KT's 1-subplot stand.
const STAND = Dict("kt" => "196396140020004", "ie" => "3285544010690")
const INVYR = Dict("kt" => 2012, "ie" => 2002)

kw(name, vals...) = rpad(name, 10) * join([v === nothing ? " "^10 : lpad(string(v), 10) for v in vals])

# case => (stand or nothing (= STAND[v]), NUMCYCLE, SVS card, extra cards)
function cases(v)
    y = INVYR[v]
    y2 = y + 10                                         # cycle-2 start (10-yr cycles from FIA DG/MORT measure defaults)
    plant = [kw("ESTAB", "$(y2).0"), kw("PLANT", "$(y2).0", "DF", "300.0", "90.0"),
             kw("NATURAL", "$(y2).0", "LP", "200.0", "80.0"), "END"]
    Dict(
        "none"       => (nothing, 3, kw("SVS", "0.0", "0.0"), String[]),
        # SVS blank geometry = svinit.f IPLGEM 1 / IGRID 100; poles + subplot lines
        "geom1"      => (nothing, 2, kw("SVS", nothing, "10.0", "1.0", "1.0"), String[]),
        "geom2"      => (nothing, 1, kw("SVS", "2.0", "0.0", "1.0"), String[]),
        "geom3m"     => (nothing, 2, kw("SVS", "3.0", "0.0", "1.0", "1.0", nothing, "1.0"), String[]),
        # FFE on, no fire: SVSTART's FMCBA fuels + SVCWD CWD pieces at every picture, NYRS = cycle length (fmmain.f:65)
        "ffe"        => (nothing, 3, kw("SVS"), [kw("FMIN"), "END"]),
        # SIMFIRE in cycle 2: FMSVTOBJ, SVMORT(1), FMSVOUT's NFMSVPX=3 fire pictures with FMSVFL/FMSVTREE flames
        "simfire"    => (nothing, 3, kw("SVS", "1.0", "0.0"),
                         [kw("FMIN"), kw("SIMFIRE", "$(y2).0", "10.0", "1", "50.0"), "END"]),
        # two fires: the second fire's #PRE_FIRE_LOAD prints the first fire's FMCONS TCWD (fmcons.f:268-287, fmsvfl.f)
        "fire2"      => (nothing, 3, kw("SVS", "1.0", "0.0"),
                         [kw("FMIN"), kw("SIMFIRE", "$(y).0", "10.0", "1", "50.0"),
                          kw("SIMFIRE", "$(y2).0", "10.0", "1", "50.0"), "END"]),
        # round plots + SVIMAGES 4 ("During the fire" pictures, the round-plot flame line)
        "simfire_r"  => (nothing, 3, kw("SVS", "2.0", "0.0"),
                         [kw("FMIN"), kw("SVIMAGES", "4.0"), kw("SIMFIRE", "$(y2).0", "10.0", "1", "50.0"), "END"]),
        # one picture per fire: live divides by NFMSVPX-1 = 0; goldens from FVSkt_svs (docs/patches/fvs-90-fire-pictures-svimages-1.patch)
        "simfire_1"  => (nothing, 3, kw("SVS", "2.0", "0.0"),
                         [kw("FMIN"), kw("SVIMAGES", "1.0"), kw("SIMFIRE", "$(y2).0", "10.0", "1", "50.0"), "END"]),
        # a cycle-1 fire, then SALVAGE of its snags (FMSALV → SVSALV, cuts.f "Post salvage" picture); SALVAGE fields
        # 2-5 (fmin.f:1009-1020): any DBH, dead < 20 years (default 5 would miss the 10-year-old fire snags), hard or soft
        "salvage"    => (nothing, 3, kw("SVS", "1.0", "0.0"),
                         [kw("FMIN"), kw("SIMFIRE", "$(y).0", "10.0", "1", "50.0"), kw("SALVAGE", "$(y2).0", "0.0", "999.0", "20.0", "0.0"), "END"]),
        # a thin (SVCUTS: cut objects IOBJTP 3, "Post cutting") + PLANT/NATURAL regen placed by SVESTB(1)
        "plant_thin" => (nothing, 3, kw("SVS", "1.0", "0.0"),
                         vcat([kw("THINBBA", "$(y2).0", "60.0")], plant)),
        # YARDLOSS splits the cut into cut / downed-snag (−2) / standing-snag (−1) objects (svrmov.f:512-534, LYARD).
        # YARDLOSS is CUTS activity 203 (cuts.f:1325), processed in date-then-input order (opmerg.f → OPSORT) with
        # PRLOST/PRDSNG/PRCRWN reset at every CUTS entry (cuts.f:367-370) — so it must PRECEDE the thin to apply to it.
        # (Cycle 2: a cycle-1 thin of KT 196396140020004 diverges in the NEXT cycle's growth with SVS/YARDLOSS off —
        # an engine issue outside SVS, see the svs-engine resume notes.)
        "yardloss"   => (nothing, 3, kw("SVS", "1.0", "0.0"),
                         [kw("YARDLOSS", "$(y2).0", "0.4", "0.5", "0.7"), kw("THINBTA", "$(y2).0", "150.0")]),
        multi_cases(v)...,
    )
end

# KT only: several stands in one run, an own input DB, a KWDFIL directory.
function multi_cases(v)
    v == "kt" || return Pair{String,Any}[]
    y = INVYR[v]
    fire(yr) = [kw("FMIN"), kw("SIMFIRE", "$(yr).0", "20.0", "1", "80.0"), "END"]
    svs = kw("SVS", "1.0", "0.0")
    # stand 2s: 3021216010690 (inventory 1989, 4 subplots), 1627650292290487 (2020, 7 records)
    b2 = ("3021216010690", 3, svs, fire(1999))
    b3 = ("1627650292290487", 3, svs, fire(2030))
    return Pair{String,Any}[
        # stand 1's 80 % fire leaves no live BA in its fire pictures (SVCWD's AVGV2T = mean V2T over MAXSP, svcwd.f:420);
        # stand 2's first fire prints stand 1's FMCONS TCWD as #PRE_FIRE_LOAD (COMMON, never reset; fmsvfl.f:46)
        "ms_tcwd"   => (nothing, 3, svs, fire(y + 10), (more = [b2],)),
        # stand 2's SVESTB overlap test reads ITRE/DBH through snag slots above its ITRN: stand 1's records (svestb.f:326)
        "ms_shadow" => (nothing, 3, svs, fire(y + 10), (more = [b3],)),
        # stand 1 SVS field 7 (JSVOUT = −1, svkey.f:82): processed, no files, no NIMAGE (svout.f:123); stand 2 normal
        "ms_jsv"    => (nothing, 3, kw("SVS", "1.0", "0.0", nothing, nothing, nothing, nothing, "1.0"), fire(y + 10),
                        (more = [b2],)),
        # stand 1 without SVS: its FMCONS still sets TCWD and its TREDELs still leave ITRE/DBH for stand 2
        "ms_nosvs"  => (nothing, 3, "", fire(y + 10), (more = [b3],)),
        # PHOTO_REF/PHOTO_CODE (dbsstandin.f:1008-1065 → FUELFOTO 2548): stand 1 "2-mf4" (FMPHOTOCODE leaves "2mF4",
        # no match ⇒ ignored), stand 2 " 9a" ⇒ reference 1 photo 8; FMCBA's photo fuels show in the SVCWD pieces and in
        # FVS_Fuels — FUELSOUT alone in its DATABASE block (no DSNOUT) writes to DBSINIT's default FVSOut.db
        "photo"     => (nothing, 2, kw("SVS", "1.0", "0.0"), [kw("FMIN"), "END", "DATABASE", "FUELSOUT", "END"],
                        (more = [("3021216010690", 2, kw("SVS", "1.0", "0.0"),
                                  [kw("FMIN"), "END", "DATABASE", "FUELSOUT", "END"])],
                         db = ("photo.db", [("196396140020004", "7.0", "2-mf4"), ("3021216010690", "1", " 9a")]),
                         tables = ["FVS_Fuels"])),
        # a PILEBURN's FMCONS (fmtret.f:122, ICALL 0) sets TCWD over the unpiled then the piled pool (fmcons.f:268-287) —
        # the next fire's #PRE_FIRE_LOAD — and marks a disturbance (TALLY + BurnPrep, fmcons.f:247-258); the fire in the
        # last cycle leaves FMEFF's FMPROB for the "End of projection" SVCWD (no FMSDIT after it).
        "pileburn"  => (nothing, 3, svs, [kw("FMIN"), kw("PILEBURN", "$(y + 10).0", "1.0", "50.0", "30.0", "70.0", "0.0"),
                                          kw("SIMFIRE", "$(y + 20).0", "20.0", "1", "80.0"), "END"]),
        # an inventory-year PILEBURN burns the dead fuels FMMAIN's FMCBA has just loaded (fmmain.f:139 then :158)
        "pileburn0" => (nothing, 3, svs, [kw("FMIN"), kw("PILEBURN", "$(y).0", "1.0", "50.0", "30.0", "70.0", "0.0"),
                                          kw("SIMFIRE", "$(y + 10).0", "20.0", "1", "80.0"), "END"]),
        # a directory named like the keyword file: pictures and the fire's ground file go in it, the index names them so
        "kwdir"     => (nothing, 3, kw("SVS", "1.0", "10.0"), fire(y + 10), (kwdir = true,)),
    ]
end

function key_text(v, stand, ncyc, svs, extra; more = (), db = "stands.db")
    lines = String[]
    for (st, nc, sv, ex) in ((stand, ncyc, svs, extra), more...)
        append!(lines, ["STDIDENT", st, "DATABASE", "DSNin", db, "StandSQL",
                        "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
                        "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "END",
                        kw("NUMCYCLE", "$(nc).0")])
        isempty(sv) || push!(lines, sv)
        append!(lines, ex)
        append!(lines, ["ECHOSUM", "PROCESS"])
    end
    push!(lines, "STOP")
    return join(lines, "\n") * "\n"
end

# <db>: stands.db with FVS_STANDINIT_COND PHOTO_REF / PHOTO_CODE set per stand (text cells, as a hand-edited DB holds them)
function make_photo_db(dir, name, rows)
    cp(joinpath(dir, "stands.db"), joinpath(dir, name); force = true)
    db = SQLite.DB(joinpath(dir, name))
    for (st, ref, code) in rows
        DBInterface.execute(db, "UPDATE FVS_STANDINIT_COND SET PHOTO_REF = ?, PHOTO_CODE = ? WHERE STAND_CN = ?", (ref, code, st))
    end
    close(db)
end

function main(args)
    only = nothing
    vs = String[]
    for a in args
        startswith(a, "--only=") ? (only = split(a[8:end], ",")) : push!(vs, a)
    end
    isempty(vs) && (vs = sort(collect(keys(STAND))))
    prov = String[]
    for v in vs
        dir = joinpath(ROOT, v); mkpath(dir)
        cp(joinpath(TIERED, v, "stands.db"), joinpath(dir, "stands.db"); force = true)
        for (c, spec) in sort(collect(cases(v)); by = first)
            (only === nothing || c in only) || continue
            st, ncyc, svs, extra = spec[1:4]
            opt = length(spec) >= 5 ? spec[5] : NamedTuple()
            work = mktempdir()
            cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
            dbname = "stands.db"
            if haskey(opt, :db)
                dbname = opt.db[1]
                make_photo_db(dir, dbname, opt.db[2])
                cp(joinpath(dir, dbname), joinpath(work, dbname))
            end
            key = key_text(v, something(st, STAND[v]), ncyc, svs, extra; more = get(opt, :more, ()), db = dbname)
            write(joinpath(work, "$c.key"), key)
            get(opt, :kwdir, false) && mkdir(joinpath(work, c))
            # photo: stand 1's unmatched code is FMPHOTOCODE's "INCORRECT PHOTO REFERENCE OR PHOTO CODE" ⇒ RCDSET(2) ⇒ STOP 20
            run(Cmd(`sh -c "ulimit -c 0; exec $(c == "simfire_1" ? "/workspace/.fvsup/tmp/svs1228/FVSkt_svs" : ORACLE[v]) --keywordfile=$c.key"`; dir = work, ignorestatus = haskey(opt, :db)))
            for f in readdir(dir)                       # drop this case's previous goldens (the file set may change)
                occursin(Regex("^\\Q$(c)\\E_(\\d+\\.svs|index\\.svs|g\\d+_c\\d+(_\\d+)?\\.grd)\\.oracle\$"), f) && rm(joinpath(dir, f))
            end
            for d in (get(opt, :kwdir, false) ? (work, joinpath(work, c)) : (work,)), f in readdir(d)
                (endswith(f, ".svs") || endswith(f, ".grd")) || continue
                cp(joinpath(d, f), joinpath(dir, f * ".oracle"); force = true)
            end
            cp(joinpath(work, "$c.sum"), joinpath(dir, "$c.live.sum"); force = true)
            for tb in get(opt, :tables, ())                # oracle FVSOut.db table rows (compute_rows.jl rendering)
                write(joinpath(dir, "$c.live.$tb.tsv"), join(db_rows(joinpath(work, "FVSOut.db"), tb), "\n") * "\n")
            end
            write(joinpath(dir, "$c.key"), key)
            rm(work; recursive = true)
            println("$v/$c done")
        end
        push!(prov, "[$v]\noracle = \"$(ORACLE[v])\"\nsha256 = \"$(bytes2hex(open(sha256, ORACLE[v])))\"\n" *
                    "date = \"$(Dates.today())\"\n")
    end
    only === nothing && write(joinpath(ROOT, "PROVENANCE.toml"), join(prov, "\n"))   # a partial (--only) run keeps it
end

main(ARGS)
