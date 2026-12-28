# test_tree_lists.jl — the text files of TREELIST, CUTLIST and ATRTLIST (prtrls.f, <key>.trl) and of FVSSTAND (fvsstd.f, <key>.fst): every variant, all
# fields of the cards, units and names, lists in the main report, more than one stand. Dates, times and the version are masked.
# Cases and goldens (live FVS): test/fixtures/tree_lists/make_goldens.py. TREE_LISTS_CASES (a regular expression) picks cases.
using Test, FVSjl

const _TRL_DIR = joinpath(@__DIR__, "..", "fixtures", "tree_lists")
_trl_mask(t) = replace(replace(t, r"(VERSION (?:(?:ON|BC) \()?)[0-9a-f]{8}" => s"\1########"),
                       r"\d\d-\d\d-20\d\d( +)\d\d:\d\d:\d\d" => s"##-##-####\1##:##:##")

function _trl_run(key::String, v; db = joinpath(_TRL_DIR, "..", "tiered", v, "stands.db"), out = false)
    d = mktempdir()
    cp(db, joinpath(d, "stands.db")); write(joinpath(d, "s.key"), key)
    rep = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
    out && write(joinpath(d, "s.out"), rep)
    got = join("==== $f\n" * _trl_mask(read(joinpath(d, f), String)) for f in sort(readdir(d)) if !(endswith(f, ".db") || f == "s.key"))
    rm(d; recursive = true, force = true)
    return got
end

@testset "tree list and stand table text files vs live" begin
    cases = sort([f[1:end-7] for f in readdir(_TRL_DIR) if endswith(f, ".key.in")])
    @test length(cases) == 54
    @test length(unique(first.(cases, 2))) == 24                                  # every variant
    for c in cases
        occursin(Regex(get(ENV, "TREE_LISTS_CASES", ".")), c) || continue
        want = read(`gzip -dc $(joinpath(_TRL_DIR, "$c.txt.gz"))`, String)
        got = _trl_run(read(joinpath(_TRL_DIR, "$c.key.in"), String), c[1:2]; out = occursin("==== s.out\n", want))
        x, y = split(got, '\n'), split(want, '\n')
        k = findfirst(i -> get(x, i, nothing) != get(y, i, nothing), 1:max(length(x), length(y)))
        k === nothing || println(c, " line ", k, "\n  live ", get(y, k, "(end)"), "\n  jl   ", get(x, k, "(end)"))
        @test k === nothing
    end
end
