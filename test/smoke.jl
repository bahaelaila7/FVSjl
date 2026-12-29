# A short check of a fresh installation, also on macOS and Windows (.github/workflows/test.yml):
#
#   julia --project test/smoke.jl
#
# It runs stands of three variants with everything they write: summary, database, text report, pictures, readable files. On Linux the summaries must equal FVS's.
# Other systems have other math functions, so a value there may be off by 1 % or by 2 units.
using Test, FVSjl, SQLite
using SQLite.DBInterface: execute

const ROOT = pkgdir(FVSjl)
rows(t) = [split(l) for l in split(t, '\n') if !isempty(strip(l)) && !startswith(l, "-999")]
near(a, b) = a == b || (x = tryparse(Float64, a); y = tryparse(Float64, b); x !== nothing && y !== nothing && !Sys.islinux() && abs(x - y) <= max(2.0, 0.01 * abs(y)))
same(a, b) = length(a) == length(b) && all(length(x) == length(y) && all(near.(x, y)) for (x, y) in zip(a, b))
function in_folder(f, files...)
    mktempdir() do d
        for x in files; cp(x, joinpath(d, basename(x))); end
        cd(f, d)
    end
end

@testset "smoke test on $(Sys.KERNEL)" begin
    for (stem, v) in (("snt01", "SN"), ("net01", "NE"))
        d = joinpath(ROOT, "test", "fixtures", "canonical")
        in_folder(joinpath(d, "$stem.key"), joinpath(d, "$stem.tre")) do
            t = FVSjl.run_keyfile("$stem.key"; variant = variant_from_code(v)); @test same(rows(t), rows(read(joinpath(d, "$stem.live.sum"), String)))
        end
    end
    g = joinpath(ROOT, "docs", "guide", "tutorials", "files")
    in_folder(joinpath(g, "grow.yaml"), joinpath(g, "grow.csv")) do
        jl(script, a...) = read(`$(Base.julia_cmd()) --startup-file=no --project=$ROOT $(joinpath(ROOT, "bin", script)) $a`, String)
        t = jl("fvsjl-run.jl", "grow.yaml"); r = rows(t); last_ = r[findlast(x -> x[1] == "2125", r)]
        @test near(last_[2], "145") && near(last_[3], "95") && near(last_[9], "11278")
        @test isfile("grow_001.svs")
        jl("fvsjl-svs.jl", "--variant", "IE", "grow_index.svs"); @test any(endswith(".svg"), readdir())
        jl("fvsjl-translate.jl", "grow.yaml", "again.key"); @test occursin("STDIDENT", read("again.key", String))
    end
    in_folder(joinpath(g, "database.yaml"), joinpath(g, "database.csv")) do
        FVSjl.run_keyfile("database.yaml"); db = SQLite.DB("FVSOut.db"); count_(t) = first(execute(db, "SELECT count(*) FROM $t"))[1]
        @test count_("FVS_Summary") == 11 && count_("FVS_Carbon") == 10 && count_("FVS_TreeList") > 1000; close(db)
    end
end
