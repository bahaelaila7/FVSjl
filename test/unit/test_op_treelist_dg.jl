# FVS_TreeList DG/HtG for OP (Olympic) — companion to the OC clobber regression (2026-08-22).
# OP is the sibling ORGANON variant (NWO). Unlike OC (single-authority diameter_growth! that applied DBH/HT inline
# and used to zero diam_growth/ht_growth), OP uses the COOPERATING driver: diameter_growth!(::Olympic) FILLS
# t.diam_growth and height_growth!(::Olympic) FILLS t.ht_growth, and the SHARED grow_cycle! apply-loop grows the
# stand — so the applied increment SURVIVES into the report. This test confirms OP does NOT have the OC clobber:
# the projected-cycle FVS_TreeList DG/HtG are populated AND every TreeList row is bit-exact vs FVSop_up.

using Test
using FVSjl
using SQLite, DBInterface

@testset "FVS_TreeList DG/HtG bit-exact for OP live trees (no OC-style clobber)" begin
    fix = joinpath(@__DIR__, "..", "fixtures", "optreelist")
    dir = mktempdir()
    # jl derives the TREEDATA .tre name from the keyfile basename, so name both "optreelist".
    cp(joinpath(fix, "optreelist.tre"), joinpath(dir, "optreelist.tre"))
    key = joinpath(dir, "optreelist.key")
    outdb = joinpath(dir, "out.db")
    open(key, "w") do io
        for ln in readlines(joinpath(fix, "optreelist.key"))
            println(io, strip(ln) == "optl_oracle.db" ? outdb : ln)
        end
    end
    FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code("OP"))
    db = SQLite.DB(outdb)
    @test "FVS_TreeList" in [t.name for t in SQLite.tables(db)]

    # every FVS_TreeList row (all years, every tree) == the strict FVSop_up run of the same key
    # (fixtures/optreelist/make_goldens.py → optreelist_treelist.csv); was ΣDG/ΣHtG per year within ±0.05
    gold = Dict{Tuple{Int,String},NTuple{7,Float64}}()
    for l in Iterators.drop(eachline(joinpath(fix, "optreelist_treelist.csv")), 1)
        f = split(l, ","); v = parse.(Float64, f[3:9])
        gold[(parse(Int, f[1]), String(f[2]))] = Tuple(v)
    end
    got = Dict{Tuple{Int,String},NTuple{7,Float64}}()
    for r in DBInterface.execute(db, "SELECT Year, TreeId, DBH, DG, Ht, HtG, PctCr, CrWidth, TPA FROM FVS_TreeList")
        got[(Int(r.Year), String(strip(r.TreeId)))] = (r.DBH, r.DG, r.Ht, r.HtG, Float64(r.PctCr), r.CrWidth, r.TPA)
    end
    @test sort(collect(keys(got))) == sort(collect(keys(gold)))
    for k in sort(collect(keys(gold)))
        @test (k, get(got, k, nothing)) == (k, gold[k])
    end
    for yr in (1995, 2000)                       # the projected cycles are POPULATED (the OC bug was exactly 0 here)
        @test sum(abs(v[2]) for (k, v) in got if k[1] == yr) > 1.0
        @test sum(abs(v[4]) for (k, v) in got if k[1] == yr) > 1.0
    end

    # CrWidth: OP (ORGANON, westside R6) uses op_cwcalc — real forest-grown crown widths, not the eastern 0.5
    # default. Full-column A/B vs FVSop_clean is bit-exact (worst |Δ|=0.0); assert real values present + 0.5 floor.
    allcw = [Float64(r.CrWidth) for r in DBInterface.execute(db, "SELECT CrWidth FROM FVS_TreeList WHERE Year=1990")]
    @test !isempty(allcw) && maximum(allcw) > 5.0 && all(>=(0.5), allcw)
end
