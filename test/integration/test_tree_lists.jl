# test_tree_lists.jl — the text files of TREELIST, CUTLIST and ATRTLIST (prtrls.f, <key>.trl) and of FVSSTAND (fvsstd.f, <key>.fst): every variant, all
# fields of the cards, units and names, lists in the main report, more than one stand. Dates, times and the version are masked.
# Cases and goldens (live FVS): test/fixtures/tree_lists/make_goldens.py. TREE_LISTS_CASES (a regular expression) picks cases.
using Test, FVSjl, SQLite, DBInterface

const _TRL_DIR = joinpath(@__DIR__, "..", "fixtures", "tree_lists")
_trl_mask(t) = replace(replace(t, r"(VERSION (?:(?:ON|BC) \()?)[0-9a-f]{8}" => s"\1########"),
                       r"\d\d-\d\d-20\d\d([ A-Z]*)\d\d:\d\d:\d\d" => s"##-##-####\1##:##:##")

function _trl_run(look, key::String, v; out = false)
    d = mktempdir()
    cp(joinpath(_TRL_DIR, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db")); write(joinpath(d, "s.key"), key)
    rep = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
    out && write(joinpath(d, "s.out"), rep)
    got = join("==== $f\n" * _trl_mask(read(joinpath(d, f), String)) for f in sort(readdir(d)) if !(endswith(f, ".db") || f == "s.key"))
    look(d)
    rm(d; recursive = true, force = true)
    return got
end

@testset "tree list and stand table text files vs live" begin
    cases = sort([f[1:end-7] for f in readdir(_TRL_DIR) if endswith(f, ".key.in")])
    @test length(cases) == 57
    @test length(unique(first.(cases, 2))) == 24                                  # every variant
    @testset "$c" for c in filter(c -> occursin(Regex(get(ENV, "TREE_LISTS_CASES", ".")), c), cases)
        want = read(`gzip -dc $(joinpath(_TRL_DIR, "$c.txt.gz"))`, String)
        got = _trl_run(read(joinpath(_TRL_DIR, "$c.key.in"), String), c[1:2]; out = occursin("==== s.out\n", want)) do d
            endswith(c, "_ddg7") || return                                        # FVS_TreeList has the growth of the text list, dead trees too
            db = SQLite.DB(joinpath(d, "out.db"))
            tab = first([r[1] for r in DBInterface.execute(db, "SELECT name FROM sqlite_master WHERE name LIKE 'FVS_TreeList%'")])
            dg = Float64[r[1] for r in DBInterface.execute(db, "SELECT DG FROM $tab WHERE Year = (SELECT min(Year) FROM $tab) ORDER BY rowid")]
            SQLite.close(db)
            pages = split(split(want, "==== s.trl\n")[2], "CYCLE:  1 "; limit = 2)[1]        # the inventory
            txt = [parse(Float64, l[55:59]) for l in split(pages, '\n') if occursin(r"^[ \w]{8} [ \d]{4} [A-Z]{2} ", l)]
            @test length(dg) == length(txt) && all(i -> abs(dg[i] - txt[i]) <= 0.00501, eachindex(dg))
        end
        x, y = split(got, '\n'), split(want, '\n')
        k = findfirst(i -> get(x, i, nothing) != get(y, i, nothing), 1:max(length(x), length(y)))
        k === nothing || println(c, " line ", k, "\n  live ", get(y, k, "(end)"), "\n  jl   ", get(x, k, "(end)"))
        @test k === nothing
    end
    @testset "landscape run $n" for n in filter(n -> occursin(Regex(get(ENV, "TREE_LISTS_CASES", ".")), n), ["land_m1", "land_p3", "land_r6"])
        d = mktempdir(); cp(joinpath(_TRL_DIR, "$n.key"), joinpath(d, "e.key")); cp(joinpath(_TRL_DIR, "..", "ppe", "land", "ecpp.tre"), joinpath(d, "e.tre"))
        cd(() -> FVSjl.run_landscape("e.key"; variant = FVSjl.variant_from_code("EC"), system = false), d)
        got = String[]; on = false
        for l in eachline(joinpath(d, "e.trl"))
            if startswith(l, "-999")
                on = true; push!(got, join((last(rstrip(l), 8), split(l)[3], match(r" ([TC]) +\d+ 0\.", l)[1]), ' ') * ":")
            elseif occursin("LIST --", l); on = false
            elseif on && occursin(r"^[ \w]{8} +\d+ [A-Z]{2} ", l); got[end] *= " " * strip(l[1:8])
            end
        end
        rm(d; recursive = true, force = true)
        # The untreated part of a replication split by an event: the program of 2014 marks its TREELIST of 2020 as done in 2019, and then has none for the last cycle
        n == "land_r6" && (k = findall(startswith(r"(11300000|12130000|12230000) 4 T"), got); @test length(k) == 3; deleteat!(got, k))
        @test got == readlines(joinpath(_TRL_DIR, "$n.txt"))
    end
end
