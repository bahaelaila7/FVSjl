# make_thinauto.jl — oracle goldens for test/fixtures/thinauto/<v>/ (test_thinauto.jl).
#
# Usage: julia --project=. test/harness/cuts/make_thinauto.jl [v ...]
#
# THINAUTO (cuts.f label 150, :1950-1956): REMOVE = STOCK − AUTMIN%·FULSTK with STOCK = ONTCUR(7) (the PCTILE-order stand
# TPA, cuts.f:460) and FULSTK = the build's AUTSTK (ie/cutstk.f for SN + the western variants, cr/cutstk.f, cs/ls/canada-on
# cutstk.f normal-yield groups). Each case is a FIA stand (the tiered fixture's stands.db) projected 4 cycles with
# THINAUTO from cycle 1 (AUTMIN 40, AUTMAX 55); `auto` writes RTPA/RTCUFT/ATPA per cycle to FVS_Compute (not ON: its
# event-monitor variables are per hectare, a separate gap). kt/auto_yl_ffe: THINAUTO + a YARDLOSS dated inside cycle 2
# (the auto thin runs after the whole activity list, so it is in force) with FFE fuels (FVS_Fuels).
# Goldens = /workspace/.fvsup/oracles/FVS<v>_up, run as cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<case>.key'.
using SHA, Dates
include(joinpath(@__DIR__, "compute_rows.jl"))

const ROOT = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "thinauto"))
const TIERED = normpath(joinpath(@__DIR__, "..", "..", "fixtures", "tiered"))
const STAND = Dict("kt" => "196396140020004", "cr" => "46279527020004", "cs" => "66519757010661",
                   "sn" => "157577477010854", "ie" => "3285544010690", "on" => "21769405010661")

kw(name, vals...) = rpad(name, 10) * join([lpad(string(v), 10) for v in vals])

function key_text(stand, extra; compute = true, fuels = false)
    lines = String["STDIDENT", stand, "DATABASE", "DSNin", "stands.db", "StandSQL",
                   "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
                   "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL",
                   "DSNOut", "FVSOut.db", (compute ? ["COMPUTDB"] : String[])..., (fuels ? ["FUELSOUT"] : String[])..., "END",
                   "NOAUTOES", kw("NUMCYCLE", "4.0"),
                   (compute ? ["COMPUTE            0", "A1 = RTPA", "A2 = RTCUFT", "A3 = ATPA", "END"] : String[])...,
                   extra..., (fuels ? ["FMIn", "End"] : String[])..., "ECHOSUM", "PROCESS", "STOP"]
    return join(lines, "\n") * "\n"
end

function cases(v)
    c = Dict("auto" => (key_text(STAND[v], [kw("THINAUTO", "1.0", "40.0", "55.0")]; compute = v != "on"),
                        v == "on" ? String[] : ["FVS_Compute"]))
    v == "kt" && (c["auto_yl_ffe"] = (key_text(STAND[v], [kw("THINAUTO", "2012.0"), kw("YARDLOSS", "2025.0", "0.4", "0.5", "0.7")];
                                               fuels = true), ["FVS_Compute", "FVS_Fuels"]))
    return c
end

function main(args)
    vs = isempty(args) ? sort(collect(keys(STAND))) : collect(args)
    prov = String["# test/fixtures/thinauto — generated $(Dates.now()) by test/harness/cuts/make_thinauto.jl"]
    for v in vs
        dir = joinpath(ROOT, v); mkpath(dir)
        cp(joinpath(TIERED, v, "stands.db"), joinpath(dir, "stands.db"); force = true)
        for (c, (key, tables)) in sort(collect(cases(v)); by = first)
            work = mktempdir()
            cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
            write(joinpath(work, "$c.key"), key)
            # FVS ends STOP 20 here (FVS16: DSNOut inside this DATABASE block is reported; output is FVSOut.db anyway)
            run(Cmd(`sh -c "ulimit -c 0; exec /workspace/.fvsup/oracles/FVS$(v)_up --keywordfile=$c.key"`; dir = work,
                    ignorestatus = true))
            cp(joinpath(work, "$c.key"), joinpath(dir, "$c.key"); force = true)
            cp(joinpath(work, "$c.sum"), joinpath(dir, "$c.live.sum"); force = true)
            for tb in tables
                write(joinpath(dir, "$c.live.$tb.tsv"), join(db_rows(joinpath(work, "FVSOut.db"), tb), "\n") * "\n")
            end
            push!(prov, "[\"$v/$c\"]\noracle = \"/workspace/.fvsup/oracles/FVS$(v)_up\"\n" *
                        "oracle_sha256 = \"$(bytes2hex(open(sha256, "/workspace/.fvsup/oracles/FVS$(v)_up")))\"\n" *
                        "stand = \"$(STAND[v])\"")
            println("$v/$c done")
        end
    end
    isempty(args) && write(joinpath(ROOT, "PROVENANCE.toml"), join(prov, "\n") * "\n")
end

main(ARGS)
