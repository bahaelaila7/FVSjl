# Regenerate the ECON per-log goldens (<case>.golden.txt) by running each case's ORACLE on <case>.key/.tre.
# The goldens come from the repaired reference (test/harness/sweep/reference), which counts harvests without PCTSPEC and the cost PCTVRCST (D28, D29 in
# docs/FVS_SOURCE_BUGS.md) and has SO's height growth percentiles (so_smhtgf_percentile): FVS_ORACLES=<folder with its programs as FVS<v>_up>.
#   julia --project=<repo> test/fixtures/econ_logs/make_goldens.jl [case ...]
# Without FVS_ORACLES: oracle per case = cases.toml `oracle` (default /workspace/.fvsup/oracles/FVS<variant>_up). Private patched oracles are
# used only where the stock build crashes on the case (see cases.toml notes + docs/FVS_SOURCE_BUGS.md).
using SQLite, DBInterface, TOML
include(joinpath(@__DIR__, "econ_golden_rows.jl"))
const HERE = @__DIR__
const CASES = TOML.parsefile(joinpath(HERE, "cases.toml"))
for (case, c) in sort(collect(CASES); by = first)
    (isempty(ARGS) || case in ARGS) || continue
    exe = haskey(ENV, "FVS_ORACLES") ? ENV["FVS_ORACLES"] * "/FVS$(c["variant"])_up" : get(c, "oracle", "/workspace/.fvsup/oracles/FVS$(c["variant"])_up")
    mktempdir() do d
        cp(joinpath(HERE, "$case.key"), joinpath(d, "$case.key")); cp(joinpath(HERE, "$case.tre"), joinpath(d, "$case.tre"))
        run(ignorestatus(Cmd(`bash -c "ulimit -c 0; $exe --keywordfile=$case.key > /dev/null 2>&1"`; dir = d)))
        rows = econ_golden_rows(d, case)
        write(joinpath(HERE, "$case.golden.txt"), join(rows, "\n") * "\n")
        println(case, ": ", length(rows), " rows from ", basename(exe))
    end
end
