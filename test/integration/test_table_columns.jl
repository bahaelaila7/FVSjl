# test_table_columns.jl — names, order and declared types of the columns of every output table vs live FVS. The other tests compare the rows
# of a table without its column names. The tables of the Westwide Pine Beetle, which no live program writes, are compared with the CREATE statements
# in the Fortran source, names only. Cases (keyword files of other tests) and generator: test/fixtures/table_columns/make_goldens.py.
using Test, FVSjl, SQLite

const _TCL_FIX = normpath(joinpath(@__DIR__, "..", "fixtures"))

"The tables that a case writes, as lines of columns.txt."
function _tcl_run(name, v, key, link)
    d = mktempdir(); src = joinpath(_TCL_FIX, dirname(key))
    for f in readdir(src)
        (any(e -> endswith(f, e), (".save", ".csv", ".py", ".key", ".key.in", ".sha256", ".gz")) || isdir(joinpath(src, f))) || cp(joinpath(src, f), joinpath(d, f))
    end
    own = joinpath(_TCL_FIX, first(split(key, ".key")) * ".tre"); isfile(own) && cp(own, joinpath(d, "zz.tre"); force = true)
    for i in 1:2:length(link); cp(joinpath(_TCL_FIX, link[i+1]), joinpath(d, link[i]); force = true); end
    write(joinpath(d, "zz.key"), replace(read(joinpath(_TCL_FIX, key), String), "@OUT@" => "out.db", "@DB@" => "stands.db"))
    cd(() -> FVSjl.run_keyfile("zz.key"; variant = FVSjl.variant_from_code(uppercase(v))), d)
    db = SQLite.DB(joinpath(d, isfile(joinpath(d, "out.db")) ? "out.db" : "FVSOut.db"))
    q(x) = [NamedTuple(r) for r in SQLite.DBInterface.execute(db, x)]
    out = [join([name; r.name; ["$(c.name):$(c.type)" for c in q("pragma table_info($(r.name))")]], '\t')
           for r in q("select name from sqlite_master where type='table' order by name")]
    SQLite.close(db); rm(d; recursive = true, force = true)
    return out
end

@testset "columns of the output tables vs FVS{v}" begin
    dir = joinpath(_TCL_FIX, "table_columns"); live = readlines(joinpath(dir, "columns.txt"))
    @test length(unique(split(l, '\t')[2] for l in live)) == 81
    for l in eachline(joinpath(dir, "cases.txt"))
        name, v, key = split(l)[1:3]
        got = _tcl_run(name, v, key, split(l)[4:end]); want = filter(startswith("$name\t"), live)
        @test (name, setdiff(want, got), setdiff(got, want)) == (name, String[], String[])
    end
    for (t, sql) in ("Main" => FVSjl._FVS_BM_MAIN_CREATE, "Tree" => FVSjl._FVS_BM_TREE_CREATE, "Vol" => FVSjl._FVS_BM_VOL_CREATE, "BKP" => FVSjl._FVS_BM_BKP_CREATE)
        db = SQLite.DB(); SQLite.execute(db, sql)
        got = [r.name for r in SQLite.DBInterface.execute(db, "pragma table_info(FVS_BM_$t)")]
        @test join(["source"; "FVS_BM_$t"; got], '\t') == only(filter(startswith("source\tFVS_BM_$t\t"), live))
    end
end
