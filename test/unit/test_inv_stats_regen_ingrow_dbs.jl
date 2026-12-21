# FVS_Stats_Stand / FVS_Stats_Species (STATS keyword + DATABASE INVSTATS: base/stats.f → dbsstats.f) and
# FVS_Regen_Ingrow (DATABASE REGREPTS: estab.f label 258 → dbsingrow.f) — live-golden, bit-exact.
#
# Goldens (test/fixtures/inv_stats/*.golden.csv) are the rows the UNMODIFIED live oracles
# /workspace/.fvsup/oracles/FVS<v>_up wrote to FVSOut.db for the same keyfile (2026-12-21): one CSV row per DB row,
# `table, <every column after CaseID/StandID>` (floats as Python repr ⇒ exact round-trip). Compared EXACTLY (==).
#   IE 1856038964290487 (4 plots)  — Stats_Stand + Stats_Species + Regen_Ingrow (11 rows, 2 ingrowth tallies)
#   EM 1806683137290487 (10 cycles) — Stats_Stand + Stats_Species + Regen_Ingrow (10 rows)
#   AK 44962796020004 (10 cycles)  — Stats_Species (single point ⇒ no Stats_Stand) + Regen_Ingrow (28 rows)
#   SN 11290893020004 (4 plots), NE 1225589875290487 — eastern Stats_Stand + Stats_Species
#   SN synthetic 2-plot (STATS 0.10 ⇒ TVALUE N=1 path) / 3-plot (STATS 1.50 ⇒ invalid ⇒ 0.05, N=2 path)
#   SN 158072208010854 (1 point, IPTINV=1) — species rows only, no Stats_Stand table at all
# Eastern variants never call DBSINGROW (only ak/ci/em/ie/kt estab.f do), so Regen_Ingrow is western/AK only.

using Test
using FVSjl
using SQLite, DBInterface

const _IS_FIX = joinpath(@__DIR__, "..", "fixtures", "inv_stats")
const _IS_WS = joinpath(@__DIR__, "..", "fixtures", "west_sweep")

function _is_key(standid, db; stats = "STATS", ncyc = 5)
    """STDIDENT
$standid
DATABASE
DSNin
$db
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
DATABASE
SUMMARY
INVSTATS
REGREPTS
END
$stats
NUMCYCLE  $(lpad(string(Float64(ncyc)), 10))
PROCESS
STOP
"""
end

function _is_rows(outdb)
    db = SQLite.DB(outdb)
    have = Set(t.name for t in SQLite.tables(db))
    out = Dict{String,Vector{Vector{Any}}}()
    for t in ("FVS_Stats_Stand", "FVS_Stats_Species", "FVS_Regen_Ingrow")
        t in have || continue
        rows = Vector{Vector{Any}}()
        for r in DBInterface.execute(db, "SELECT * FROM $t")
            push!(rows, Any[r[i] for i in 3:length(propertynames(r))])   # drop CaseID, StandID
        end
        out[t] = rows
    end
    SQLite.close(db)
    out
end

function _is_golden(path)
    out = Dict{String,Vector{Vector{String}}}()
    for ln in readlines(path)
        f = split(ln, ',')
        push!(get!(out, String(f[1]), Vector{Vector{String}}()), String.(f[2:end]))
    end
    out
end

_is_eq(v::AbstractFloat, g) = Float64(v) == parse(Float64, g)
_is_eq(v::Integer, g) = v == parse(Int, g)
_is_eq(v, g) = strip(string(v)) == strip(g)

const _IS_CASES = [
    # (label, variant, standid, input db, STATS line, NUMCYCLE, golden)
    ("IE 4-plot",          "IE", "1856038964290487", joinpath(_IS_WS, "ie_1856038964290487.db"), "STATS", 5, "ie_1856038964290487"),
    ("AK 1-point",         "AK", "44962796020004",   joinpath(_IS_WS, "ak_44962796020004.db"),   "STATS", 10, "ak_44962796020004"),
    ("EM 10-cycle",        "EM", "1806683137290487", joinpath(_IS_WS, "em_1806683137290487.db"), "STATS", 10, "em_1806683137290487"),
    ("SN 4-plot",          "SN", "11290893020004",   joinpath(_IS_FIX, "sn_11290893020004.db"),  "STATS", 5, "sn_11290893020004"),
    ("NE",                 "NE", "1225589875290487", joinpath(_IS_FIX, "ne_1225589875290487.db"), "STATS", 5, "ne_1225589875290487"),
    ("SN 2-plot a=0.10",   "SN", "11290893020004",   joinpath(_IS_FIX, "sn_11290893020004_2pt.db"), "STATS           0.10", 5, "sn_11290893020004_2pt"),
    ("SN 3-plot a=1.50",   "SN", "11290893020004",   joinpath(_IS_FIX, "sn_11290893020004_3pt.db"), "STATS           1.50", 5, "sn_11290893020004_3pt"),
    ("SN 1-point IPTINV=1", "SN", "158072208010854", joinpath(_IS_FIX, "sn_158072208010854.db"), "STATS", 5, "sn_158072208010854"),
]

@testset "STATS / Regen_Ingrow DBS tables (live-golden)" begin
    for (label, v, sid, indb, stats, ncyc, gold) in _IS_CASES
        @testset "$label" begin
            dir = mktempdir()
            outdb = joinpath(dir, "FVSOut.db")       # DSNout after DSNin is rejected (dbsin.f:116) ⇒ the default name
            key = joinpath(dir, "s.key")
            write(key, _is_key(sid, abspath(indb); stats = stats, ncyc = ncyc))
            cd(dir) do
                FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(v))
            end
            got = _is_rows(outdb)
            exp = _is_golden(joinpath(_IS_FIX, gold * ".golden.csv"))
            @test sort(collect(keys(got))) == sort(collect(keys(exp)))
            for (t, erows) in exp
                grows = get(got, t, Vector{Any}[])
                @test length(grows) == length(erows)
                nbad = 0
                for (gr, er) in zip(grows, erows)
                    ok = length(gr) == length(er) && all(_is_eq(a, b) for (a, b) in zip(gr, er))
                    ok || (nbad += 1; nbad <= 3 && @info "mismatch $label $t" got = gr expected = er)
                end
                @test nbad == 0
            end
            rm(dir; recursive = true, force = true)
        end
    end
end
