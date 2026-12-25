# live_sum_tl.jl — shared check for keyfile fixtures: run jl on <fx>/<k>.key (+ <k>.tre / <k>.db when present), compare the .sum data rows with
# <k>.live.sum and every FVS_TreeList TPA/DBH/Ht (Float32 as the oracle DB stores them) with <k>_tl_live.csv.
using Test, FVSjl, SQLite, DBInterface
function live_sum_tl_check(fx::String, k::String, variant)
    dir = mktempdir()
    for ext in (".key", ".tre", ".db")                   # .db: a DATABASE-input case's DSNin <k>.db
        isfile(joinpath(fx, k * ext)) && cp(joinpath(fx, k * ext), joinpath(dir, k * ext))
    end
    txt = cd(() -> FVSjl.run_keyfile(k * ".key"; variant = variant, output = :sum), dir)
    @test String.(filter(!isempty, split(txt, '\n'))[2:end]) == filter(!isempty, readlines(joinpath(fx, k * ".live.sum")))
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        tl = Dict((Int(r.Year), Int(r.TreeIndex)) => (Float64(r.TPA), Float64(r.DBH), Float64(r.Ht)) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,TPA,DBH,Ht FROM FVS_TreeList"))
        n = 0; bad = 0
        for ln in eachline(joinpath(fx, k * "_tl_live.csv"))
            startswith(ln, "#") && continue
            f = split(ln, ','); n += 1
            get(tl, (parse(Int, f[1]), parse(Int, f[2])), nothing) ==
                (parse(Float64, f[3]), parse(Float64, f[4]), parse(Float64, f[5])) || (bad += 1)
        end
        @test length(tl) == n
        @test bad == 0
    finally
        DBInterface.close!(db)
    end
    return dir                                           # the run directory (FVSOut.db) for callers checking more tables
end
