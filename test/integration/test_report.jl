# The main report (<base>.out) line by line against live FVS. Cases and generator: test/fixtures/report/make_goldens.py.
# REPORT_VARIANTS=ie,kt runs some variants only; REPORT_OUT=<dir> keeps FVSjl's report of each case that differs.
using Test, FVSjl
include(joinpath(@__DIR__, "..", "harness", "tiered", "tiered_common.jl"))
const _RP_FIX = normpath(joinpath(@__DIR__, "..", "fixtures")); const _RP_DIR = joinpath(_RP_FIX, "report")
_rp_mask(t) = replace(replace(t, r"VERSION ((?:ON|BC) \()?[0-9a-f]{8}" => s"VERSION \1########"),
                      r"RV:[ 0-9]{8}([ A-Z]+)\d\d-\d\d-\d{4}[ A-Z]{2,4}\d\d:\d\d:\d\d" => s"RV:########\1##-##-####  ##:##:##")

function _rp_run(v, key, link)
    d = mktempdir(); src = joinpath(_RP_FIX, dirname(key))
    try
        for f in readdir(src)
            (any(e -> endswith(f, e), (".save", ".csv", ".py", ".key", ".key.in", ".sha256", ".gz")) || isdir(joinpath(src, f))) || symlink(joinpath(src, f), joinpath(d, f))
        end
        own = joinpath(_RP_FIX, replace(key, r"\.key(\.in)?$" => ".tre")); isfile(own) && symlink(own, joinpath(d, "zz.tre"))
        for i in 1:2:length(link); q = joinpath(d, link[i]); rm(q; force = true); symlink(joinpath(_RP_FIX, link[i+1]), q); end
        write(joinpath(d, "zz.key"), replace(read(joinpath(_RP_FIX, key), String), "@OUT@" => "out.db", "@OUTDB@" => "out.db", "@DB@" => "stands.db", "@IN@" => "stands.db"))
        return _rp_mask(cd(() -> FVSjl.run_keyfile("zz.key"; variant = VAR[uppercase(v)], output = :mainout, date = "01-01-2026", time = "00:00:00"), d))
    finally
        rm(d; recursive = true, force = true)
    end
end

@testset "main report vs live" begin
    want = split(get(ENV, "REPORT_VARIANTS", ""), ','; keepempty = false); keep = get(ENV, "REPORT_OUT", ""); only = Regex(get(ENV, "REPORT_CASES", ""))
    @testset "$(split(l)[1])" for l in eachline(joinpath(_RP_DIR, "cases.txt"))
        name, v, key = split(l)[1:3]
        ((isempty(want) || v in want) && occursin(only, name)) || continue
        live = split(read(`gzip -dc $(joinpath(_RP_DIR, "live", name * ".out.gz"))`, String), '\n')
        got = split(_rp_run(v, key, split(l)[4:end]), '\n')
        k = findfirst(i -> get(live, i, nothing) != get(got, i, nothing), 1:max(length(live), length(got)))
        k === nothing || println(name, " line ", k, "\n  live ", get(live, k, "(end)"), "\n  jl   ", get(got, k, "(end)"))
        (k === nothing || isempty(keep)) || write(joinpath(mkpath(keep), name * ".out"), join(got, '\n'))
        @test k === nothing
    end
end

@testset "files that stay beside the keyword file vs live" begin      # make_goldens.py `left`: GENRPT's and ESINIT's files, the stand pictures' titles, the case of a stand cut off by STOP
    for f in filter(startswith("left_"), readdir(joinpath(_RP_DIR, "keys")))
        k = f[1:end-4]; v = split(k, '_')[2]; d = mktempdir()
        cp(joinpath(_RP_DIR, "keys", f), joinpath(d, "s.key")); symlink(joinpath(_RP_FIX, "tiered", v, "stands.db"), joinpath(d, "stands.db"))
        cd(() -> FVSjl.run_keyfile("s.key"; variant = VAR[uppercase(v)], output = :mainout), d)
        t = ""
        for g in sort(readdir(d)); p = joinpath(d, g)
            if endswith(g, r"pt\.txt|_index\.svs"); t *= "==== $g\n" * read(p, String)
            elseif endswith(g, ".svs"); t *= "==== $g\n" * readline(p; keep = true)
            elseif g == "out.db"; t *= "==== $g cases $(length(collect(FVSjl.DBInterface.execute(FVSjl.SQLite.DB(p), "SELECT 1 FROM FVS_Cases"))))\n"; end
        end
        @test (k, split(t, '\n')) == (k, split(read(`gzip -dc $(joinpath(_RP_DIR, "live", k * ".txt.gz"))`, String), '\n'))
        rm(d; recursive = true, force = true)
    end
end
