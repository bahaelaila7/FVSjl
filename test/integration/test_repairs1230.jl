# test_repairs1230.jl — small stands that reach faults of FVS which FVSjl corrects: harvests without PCTSPEC, the costs of PCTVRCST and the present value over
# long times (econ/eccalc.f),
# the last argument of an Event Monitor function (base/algevl.f), the bark factor in Ontario (canada/on/dgf.f), the bound of the quadratic mean diameter (cs/ls dgf.f), the weight of the base model in
# the calibration (pn/wc/op dgf.f), the crowns of dead trees (tt/crown.f), of tripled copies (bm/so regent.f) and of limber pine (ie/ci crown.f), other
# conifers in BC (canada/bc/becset.f), the height growth of infected trees (mistoe/misintbc.f), the diameter classes of the mistletoe report (metric/newmist/misprt.f) and the best trees of the last plot (estb/esfltr.f). See docs/FVS_SOURCE_BUGS.md.
# In one run of several stands a stand without trees has the fuel model of its own (stands_ws, stands_bm: fire/<v>/fmcba.f); no record loses more trees than it has
# (limit_ie: base/gradd.f); the net merchantable volume of the second summary table of Ontario (netvol_on: metric/vdbsqlite/dbssumry.f).
# Goldens: the repaired reference (test/harness/sweep/reference), test/fixtures/repairs1230/make_goldens.py, which also shows that stock FVS differs in each.
# REPAIRS_CASES=<regular expression> runs some cases only.
using Test, FVSjl, SQLite, DBInterface
@testset "faults of FVS corrected 2026-12-30" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "repairs1230")
    variant(n) = startswith(n, "econ") || n == "best_trees" ? "ie" : n == "evt_last" ? "sn" : n == "tt_dead" ? "tt" : (n == "bc_oc" || endswith(n, "_bc")) ? "bc" : String(last(split(n, '_')))
    cell(x) = x === missing || x === nothing ? "N" : x isa AbstractFloat ? Float64(x) : string(x)
    same(x, y) = x isa Float64 ? (occursin("0x", y) && x == parse(Float64, y)) : x == y
    cases = sort!([f[1:end-4] for f in readdir(dir) if endswith(f, ".txt") && occursin(Regex(get(ENV, "REPAIRS_CASES", "")), f)]); @test !isempty(cases)
    for n in cases
        gold = [split(l, '|') for l in eachline(joinpath(dir, n * ".txt"))]; out = Vector{Any}[]
        mktempdir() do td
            cp(joinpath(dir, n * ".key"), joinpath(td, "s.key")); db = occursin(r"^(stands|age)_", n) ? "tiered/" * variant(n) : n in ("bc_oc", "mist_bc", "classes_bc") ? "bcv2sei" : ""
            isempty(db) || cp(joinpath(dir, "..", db, "stands.db"), joinpath(td, "stands.db"))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(variant(n))), stdout = devnull), td)
            db = SQLite.DB(joinpath(td, "out.db"))
            for t in unique(first.(gold))
                cols = [String(r.name) for r in DBInterface.execute(db, "pragma table_info($t)") if lowercase(String(r.name)) != "caseid"]
                q = "select " * join(("\"$c\"" for c in cols), ',') * " from $t order by rowid"
                append!(out, [Any[t; [cell(r[k]) for k in 1:length(cols)]] for r in DBInterface.execute(db, q)])
            end
            close(db)
        end
        bad = [k for k in 1:min(length(out), length(gold)) if !(length(out[k]) == length(gold[k]) && all(same.(out[k], gold[k])))]
        isempty(bad) || println(n, ": ", length(bad), " of ", length(gold), " rows differ, first ", bad[1], ": ", first([(j, out[bad[1]][j], gold[bad[1]][j]) for j in 1:min(length(out[bad[1]]), length(gold[bad[1]])) if !same(out[bad[1]][j], gold[bad[1]][j])], 4))
        @testset "$n" begin @test length(out) == length(gold) && isempty(bad) end
    end
end
