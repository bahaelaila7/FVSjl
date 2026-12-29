# An output database that cannot be used: every statement of FVS fails, the run goes on and ends as usual without tables. Seen in FVSie_up with a text file as DSNOUT:
# exit status 0, the summary of the ordinary run, the file unchanged (2026-12-29). In a folder without write permission FVSie_up itself stops, at its scratch files.
using Test, FVSjl

@testset "output database that cannot be used" begin
    g = joinpath(@__DIR__, "..", "..", "docs", "guide", "tutorials", "files")
    run_in(d) = cd(() -> split(FVSjl.run_keyfile("database.yaml"), '\n')[2:end], d)          # without the first line: it holds the time
    folder() = (d = mktempdir(); for f in ("database.yaml", "database.csv"); cp(joinpath(g, f), joinpath(d, f)); end; d)
    d = folder(); want = run_in(d); @test length(want) > 5; @test filesize(joinpath(d, "FVSOut.db")) > 0
    text = "this is no database, only text\n"^50
    d = folder(); write(joinpath(d, "FVSOut.db"), text); @test run_in(d) == want; @test read(joinpath(d, "FVSOut.db"), String) == text
    d = folder(); write(joinpath(d, "FVSOut.db"), "short"); @test run_in(d) == want; @test read(joinpath(d, "FVSOut.db"), String) == "short"
    d = folder(); touch(joinpath(d, "FVSOut.db")); @test run_in(d) == want; @test filesize(joinpath(d, "FVSOut.db")) > 0       # an empty file is filled
    if !Sys.iswindows() && ccall(:geteuid, Cuint, ()) != 0
        d = folder(); chmod(d, 0o555); try; @test run_in(d) == want; finally; chmod(d, 0o755); end; @test !isfile(joinpath(d, "FVSOut.db"))
        d = folder(); touch(joinpath(d, "FVSOut.db")); chmod(d, 0o555); try; @test run_in(d) == want; finally; chmod(d, 0o755); end; @test filesize(joinpath(d, "FVSOut.db")) == 0
    end
end
