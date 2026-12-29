# fvsjl export: stands of an inventory database as files. Each keeps the variant that the database gives, and gives the same summary as the database.
module ExportTool; include(joinpath(@__DIR__, "..", "..", "bin", "fvsjl-fia-export.jl")); end

@testset "fvsjl export" begin
    db = joinpath(@__DIR__, "..", "..", "docs", "guide", "tutorials", "files", "fia_sample.db")
    ids = ["1627625338290487", "1627634760290487"]; d = mktempdir(); said = joinpath(d, "said")
    run(args...) = open(io -> redirect_stdio(() -> ExportTool.main([db, join(ids, ","), d, args...]); stdout = io, stderr = io), said, "w")
    @test run("--format", "yaml", "--validate") == 0                         # 0: the files and the database give the same summary
    @test count("lines of the summary are the same as from the database", read(said, String)) == 2
    @test all(i -> startswith(read(joinpath(d, i * ".yaml"), String), "variant: IE\n"), ids)
    @test run("--variant", "em") == 0                                        # a variant that is asked for goes first
    @test count("(EM, ", read(said, String)) == 2 && all(i -> isfile(joinpath(d, i * ".tre")), ids)
    @test all(l -> strip(l[31:40]) == "16" && strip(l[41:end]) == "79", filter(startswith("LOCATE"), readlines(joinpath(d, ids[1] * ".key"))))   # a long longitude stays in its ten columns
    con = ExportTool.SQLite.DB(joinpath(d, "none.db"))                       # a database without the variant of a stand: nothing is assumed
    foreach(q -> ExportTool.DBInterface.execute(con, q), ["CREATE TABLE FVS_STANDINIT_COND (STAND_CN, VARIANT)", "CREATE TABLE FVS_TREEINIT_COND (STAND_CN)", "INSERT INTO FVS_STANDINIT_COND VALUES ('1', NULL)",
        "ALTER TABLE FVS_STANDINIT_COND ADD COLUMN INV_YEAR", "INSERT INTO FVS_STANDINIT_COND VALUES ('2', 'IE', 2010)"])
    ExportTool.SQLite.close(con); out = open(io -> redirect_stdio(() -> ExportTool.main([joinpath(d, "none.db"), "1,2", d]); stdout = io, stderr = io), said, "w")
    @test occursin("the database gives no variant", read(said, String)) && !isfile(joinpath(d, "1.key"))
    @test isfile(joinpath(d, "2.key"))                                       # a stand with hardly any data, such as no growth periods, does not stop the others
end
