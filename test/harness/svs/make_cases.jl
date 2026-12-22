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
using SHA, Dates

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
    )
end

function key_text(v, stand, ncyc, svs, extra)
    lines = String["STDIDENT", stand, "DATABASE", "DSNin", "stands.db", "StandSQL",
                   "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
                   "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "END",
                   kw("NUMCYCLE", "$(ncyc).0"), svs]
    append!(lines, extra)
    append!(lines, ["ECHOSUM", "PROCESS", "STOP"])
    return join(lines, "\n") * "\n"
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
        for (c, (st, ncyc, svs, extra)) in sort(collect(cases(v)); by = first)
            (only === nothing || c in only) || continue
            work = mktempdir()
            cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
            key = key_text(v, something(st, STAND[v]), ncyc, svs, extra)
            write(joinpath(work, "$c.key"), key)
            run(Cmd(`sh -c "ulimit -c 0; exec $(ORACLE[v]) --keywordfile=$c.key"`; dir = work))
            for f in readdir(dir)                       # drop this case's previous goldens (the file set may change)
                occursin(Regex("^\\Q$(c)\\E_(\\d+\\.svs|index\\.svs|g\\d+_c\\d+\\.grd)\\.oracle\$"), f) && rm(joinpath(dir, f))
            end
            for f in readdir(work)
                (endswith(f, ".svs") || endswith(f, ".grd")) || continue
                cp(joinpath(work, f), joinpath(dir, f * ".oracle"); force = true)
            end
            cp(joinpath(work, "$c.sum"), joinpath(dir, "$c.live.sum"); force = true)
            write(joinpath(dir, "$c.key"), key)
            rm(work; recursive = true)
            println("$v/$c done")
        end
        push!(prov, "[$v]\noracle = \"$(ORACLE[v])\"\nsha256 = \"$(bytes2hex(open(sha256, ORACLE[v])))\"\n" *
                    "date = \"$(Dates.today())\"\n")
    end
    write(joinpath(ROOT, "PROVENANCE.toml"), join(prov, "\n"))
end

main(ARGS)
