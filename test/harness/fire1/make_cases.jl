# make_cases.jl — oracle goldens for the first-cycle SIMFIRE fixtures (test/fixtures/fire1/<v>/).
#
# Usage: julia --project=. test/harness/fire1/make_cases.jl [v ...]
#
# One FIA stand per variant (from the variant's tiered stands.db), NUMCYCLE 4, SIMFIRE in cycle 1 and every FFE report +
# DBS table. A cycle-1 fire is the burn whose FMMAIN also makes the one-time dead-fuel load (fmmain.f:80 FMCBA, the
# fmcba.f IYR = IY(1) block): it splits STFUEL by the species BA of the list FMMAIN sees (post-TRIPLE, REGENT's
# small-tree DBH) and FMTRET's SMALL/LARGE (fmtret.f:372-389) is taken after it. The stands are the ones (two per
# variant tried) where a load on the cycle-start list missed — 1 to 101 cells per stand. SN's own case (the post-fire
# FMCBA re-entry, fmburn.f:588-589) is test/fixtures/fmcmpr/sn/sn_fire1_only.
# Goldens = /workspace/.fvsup/oracles/FVS<v>_up, run as cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<stem>.key'.
# Written to test/fixtures/fire1/<v>/<stem>.{key,live.sum,<Table>.csv,tables} + stands.db; PROVENANCE.toml records the
# oracle paths + sha256 + date.
using SHA
include(joinpath(@__DIR__, "..", "tiered", "tiered_common.jl"))

const ROOT = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "fire1"))
const STAND = Dict("bm" => "12827438010497", "ca" => "15320267010497", "cs" => "1813567613290487",
                   "ec" => "1287295274290487", "em" => "196378260020004", "kt" => "196396140020004",
                   "ls" => "104685266010661", "nc" => "15303130010497", "ne" => "17955726010661",
                   "on" => "1803293564290487", "so" => "15184869010497", "tt" => "1589567497290487",
                   "ut" => "2402179010690", "ws" => "15353585010497")
oracle(v) = "/workspace/.fvsup/oracles/FVS$(v)_up"

kw(name, vals...) = rpad(name, 10) * join([lpad(string(v), 10) for v in vals])
const REPORTS = ["BURNREPT", "MORTREPT", "CARBREPT", "POTFIRE", "FUELOUT", "SNAGSUM", "DWDVLOUT"]
const TOGGLES = ["SUMMARY", "BURNREDB", "MORTREDB", "CARBREDB", "POTFIRDB", "FUELSOUT", "SNAGSUDB", "DWDVLDB"]

function casekey(stand)
    L = String["STDIDENT", stand, "DATABASE", "DSNout", "out.db", "DSNin", "stands.db", "StandSQL",
               "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
               "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "END", kw("NUMCYCLE", "4.0"),
               "FMIn", kw("SIMFIRE", "1.0", "10.00", 1, "50.0")]
    append!(L, REPORTS); push!(L, "End", "DATABASE"); append!(L, TOGGLES); push!(L, "END", "ECHOSUM", "PROCESS", "STOP")
    join(L, "\n") * "\n"
end

function main()
    vs = isempty(ARGS) ? sort(collect(keys(STAND))) : ARGS
    for v in vs
        dir = joinpath(ROOT, v); mkpath(dir)
        cp(joinpath(TIERED_ROOT, v, "stands.db"), joinpath(dir, "stands.db"); force = true)
        chmod(joinpath(dir, "stands.db"), 0o644)
        stem = "$(v)_$(STAND[v])_fire1"; work = mktempdir()
        write(joinpath(work, stem * ".key"), casekey(STAND[v])); cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
        run(pipeline(Cmd(`sh -c "ulimit -c 0; exec $(oracle(v)) --keywordfile=$(stem).key"`; dir = work, ignorestatus = true),
                     stdout = devnull, stderr = devnull))
        sumf = joinpath(work, stem * ".sum")
        isfile(sumf) || (@warn "NO live .sum" stem; continue)
        cp(joinpath(work, stem * ".key"), joinpath(dir, stem * ".key"); force = true)
        cp(sumf, joinpath(dir, stem * ".live.sum"); force = true)
        tabs = db_tables(joinpath(work, "out.db"))
        for t in tabs
            hdr, rows = db_table_rows(joinpath(work, "out.db"), t)
            write_csv(joinpath(dir, "$(stem).$(t).csv"), hdr, rows)
        end
        write(joinpath(dir, stem * ".tables"), join(tabs, "\n") * "\n")
        println("$stem: $(length(tabs)) tables")
        rm(work; recursive = true, force = true)
    end
    open(joinpath(ROOT, "PROVENANCE.toml"), "w") do io
        println(io, "# fire1 goldens — LIVE oracle: upstream strict builds (/workspace/.fvsup/tmp/strict/fvs = FVS 5fa2d247 + NVEL 3d9780de + patches)")
        println(io, "date = \"", Base.Libc.strftime("%Y-%m-%d", time()), "\"")
        for v in sort(collect(keys(STAND)))
            println(io, "oracle_$(v) = \"$(oracle(v))\"\nsha256_$(v) = \"", bytes2hex(open(sha256, oracle(v))), "\"")
        end
        println(io, "command = \"cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<stem>.key'  (generator: test/harness/fire1/make_cases.jl)\"")
    end
end
main()
