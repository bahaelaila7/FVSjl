# make_cycle1_yardloss.jl — oracle .sum goldens for test/fixtures/cuts_cycle1/<v>/ (test_cuts_cycle1.jl).
#
# Usage: julia --project=. test/harness/cuts/make_cycle1_yardloss.jl [v ...]
#
# Two engine seams, each a FIA stand (the tiered fixture's stands.db) projected 3 cycles:
#  * a cycle-1 thin (thin1_bta, thin1_bba): CUTS runs ahead of jl's grow_cycle!, so the cycle-1 crown/mortality seeds
#    that FVS latches before CUTS — OLDBA/RELDM1 (grincr.f:291-294), OLDPCT (cratet.f) and WK1 = CRATET's DO-220 DG
#    (dgdriv.f, read by MORTS) — must not see the thinned / TREDEL-compacted list;
#  * YARDLOSS as the dated CUTS activity 203 (initre.f:3463-3512): reset at every CUTS entry (cuts.f:367-370) and applied
#    only to the cut methods after it in date-then-input order (opmerg.f OPSORT; cuts.f:1457-1463).
# Goldens = /workspace/.fvsup/oracles/FVS<v>_up, run as cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<case>.key'.
using SHA, Dates

const ROOT = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "cuts_cycle1"))
const TIERED = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "tiered"))
const ORACLE = Dict(v => "/workspace/.fvsup/oracles/FVS$(v)_up" for v in ("kt", "ie"))
const STAND = Dict("kt" => "196396140020004", "ie" => "3285544010690")
const INVYR = Dict("kt" => 2012, "ie" => 2002)

kw(name, vals...) = rpad(name, 10) * join([v === nothing ? " "^10 : lpad(string(v), 10) for v in vals])

function cases(v)
    y = INVYR[v]; y2 = y + 10
    yl(d) = kw("YARDLOSS", d, "0.4", "0.5", "0.7")
    Dict(
        "thin1_bta"  => [kw("THINBTA", "$(y).0", "150.0")],
        "thin1_bba"  => [kw("THINBBA", "$(y).0", "60.0")],
        "yl_before"  => [yl("$(y2).0"), kw("THINBTA", "$(y2).0", "150.0")],
        "yl_after"   => [kw("THINBTA", "$(y2).0", "150.0"), yl("$(y2).0")],          # same date, later in input order
        "yl_prevcyc" => [yl("$(y).0"), kw("THINBTA", "$(y2).0", "150.0")],           # reset at the next CUTS entry
        "yl_blank"   => [yl(nothing), kw("THINBTA", "$(y).0", "150.0")],             # blank date = cycle 1
        "yl_between" => [kw("THINBTA", "$(y2).0", "150.0"), yl("$(y2 + 3).0"), kw("THINBBA", "$(y2 + 5).0", "90.0")],
    )
end

function key_text(stand, extra)
    lines = String["STDIDENT", stand, "DATABASE", "DSNin", "stands.db", "StandSQL",
                   "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
                   "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "END",
                   kw("NUMCYCLE", "3.0")]
    append!(lines, extra)
    append!(lines, ["ECHOSUM", "PROCESS", "STOP"])
    return join(lines, "\n") * "\n"
end

function main(args)
    vs = isempty(args) ? sort(collect(keys(STAND))) : collect(args)
    prov = String[]
    for v in vs
        dir = joinpath(ROOT, v); mkpath(dir)
        cp(joinpath(TIERED, v, "stands.db"), joinpath(dir, "stands.db"); force = true)
        for (c, extra) in sort(collect(cases(v)); by = first)
            work = mktempdir()
            cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
            key = key_text(STAND[v], extra)
            write(joinpath(work, "$c.key"), key)
            run(Cmd(`sh -c "ulimit -c 0; exec $(ORACLE[v]) --keywordfile=$c.key"`; dir = work))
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
