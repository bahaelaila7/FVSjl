# make_cycle1_yardloss.jl — oracle .sum goldens for test/fixtures/cuts_cycle1/<v>/ (test_cuts_cycle1.jl).
#
# Usage: julia --project=. test/harness/cuts/make_cycle1_yardloss.jl [v ... | v/case ...]
#
# Two engine seams, each a FIA stand (the tiered fixture's stands.db) projected 3 cycles:
#  * a cycle-1 thin (thin1_bta, thin1_bba): CUTS runs ahead of jl's grow_cycle!, so the cycle-1 crown/mortality seeds
#    that FVS latches before CUTS — OLDBA/RELDM1 (grincr.f:291-294), OLDPCT (cratet.f) and WK1 = CRATET's DO-220 DG
#    (dgdriv.f, read by MORTS) — must not see the thinned / TREDEL-compacted list;
#  * YARDLOSS as the dated CUTS activity 203 (initre.f:3463-3512): reset at every CUTS entry (cuts.f:367-370) and applied
#    only to the cut methods after it in date-then-input order (opmerg.f OPSORT; cuts.f:1457-1463).
# Goldens = /workspace/.fvsup/oracles/FVS<v>_up, run as cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<case>.key'.
using SHA, Dates
include(joinpath(@__DIR__, "compute_rows.jl"))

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
        # event-monitor removal variables (COMPUTE → FVS_Compute): a thin from above before YARDLOSS and a thin to a BA after
        # it in one cycle ⇒ RMCUFT/RSCUFT/RBDFT = PCTILE of WK5/WK7/WK6 = PREM2·vol, PREM2 = PREM − DSNG − SSNG with each
        # method's own PRLOST (cuts.f:1681-1691, 1772-1786)
        "ev_yl_mixed" => [kw("THINATA", "$(y2).0", "1000.0"), yl("$(y2 + 3).0"), kw("THINBBA", "$(y2 + 5).0", "40.0")],
        # cycle-1 thin with FVS_CutList/ATRTList/TreeList: the cut rows' DG is CRATET's DO-220 DG (dbsatrtls.f:209 DGI=DG(I)),
        # from the calibration stash that follows its records through the thin's TREDEL
        "lst_bta" => [kw("THINBTA", "$(y).0", "150.0"), "CUTLIST", "ATRTLIST", kw("TREELIST", "0.0")],
    )
end

# `ev_*` cases also write the event monitor's removal variables to FVS_Compute (COMPUTDB); `lst_*` cases the cut / after-
# treatment / tree lists. Each such table is dumped to <case>.live.<table>.tsv (db_rows).
const EV_COMPUTE = ["COMPUTE            0", "A1 = RTPA", "A2 = RTCUFT", "A3 = RMCUFT", "A4 = RSCUFT", "A5 = RBDFT", "END"]
case_tables(c) = startswith(c, "ev_") ? ["FVS_Compute"] :
                 startswith(c, "lst_") ? ["FVS_CutList", "FVS_ATRTList", "FVS_TreeList"] : String[]

function key_text(stand, extra; c = "")
    ev = startswith(c, "ev_"); lst = startswith(c, "lst_")
    lines = String["STDIDENT", stand, "DATABASE", "DSNin", "stands.db", "StandSQL",
                   "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
                   "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL",
                   (ev || lst ? ["DSNOut", "FVSOut.db"] : String[])..., (ev ? ["COMPUTDB"] : String[])...,
                   (lst ? ["CUTLIDB", "ATRTLIDB", "TREELIDB"] : String[])..., "END",
                   kw("NUMCYCLE", "3.0"), (ev ? EV_COMPUTE : String[])...]
    append!(lines, extra)
    append!(lines, ["ECHOSUM", "PROCESS", "STOP"])
    return join(lines, "\n") * "\n"
end

# main([v ...]) regenerates every case; `v/case` arguments (e.g. kt/ev_yl_mixed) regenerate just those, keeping the rest.
function main(args)
    only = [a for a in args if occursin('/', a)]
    vs = isempty(only) ? (isempty(args) ? sort(collect(keys(STAND))) : collect(args)) : unique(first.(split.(only, '/')))
    prov = String[]
    for v in vs
        dir = joinpath(ROOT, v); mkpath(dir)
        isempty(only) && cp(joinpath(TIERED, v, "stands.db"), joinpath(dir, "stands.db"); force = true)
        for (c, extra) in sort(collect(cases(v)); by = first)
            isempty(only) || "$v/$c" in only || continue
            work = mktempdir()
            cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
            tabs = case_tables(c)
            key = key_text(STAND[v], extra; c = c)
            write(joinpath(work, "$c.key"), key)
            # ev_/lst_ cases end STOP 20 (FVS16: DSNOut inside this DATABASE block is reported; output is FVSOut.db anyway)
            run(Cmd(`sh -c "ulimit -c 0; exec $(ORACLE[v]) --keywordfile=$c.key"`; dir = work, ignorestatus = !isempty(tabs)))
            cp(joinpath(work, "$c.sum"), joinpath(dir, "$c.live.sum"); force = true)
            for tb in tabs
                write(joinpath(dir, "$c.live.$tb.tsv"), join(db_rows(joinpath(work, "FVSOut.db"), tb), "\n") * "\n")
            end
            write(joinpath(dir, "$c.key"), key)
            rm(work; recursive = true)
            println("$v/$c done")
        end
        isempty(only) || continue
        push!(prov, "[$v]\noracle = \"$(ORACLE[v])\"\nsha256 = \"$(bytes2hex(open(sha256, ORACLE[v])))\"\n" *
                    "date = \"$(Dates.today())\"\n")
    end
    isempty(only) && write(joinpath(ROOT, "PROVENANCE.toml"), join(prov, "\n"))
end

main(ARGS)
