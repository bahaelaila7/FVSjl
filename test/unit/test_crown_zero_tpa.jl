# crown.f DO 60 (every variant's crown routine) has no PROB guard: a record whose PROB this cycle's mortality drove to
# 0 — still in ITRN until the next TREDEL — gets its crown updated like any other. jl skipped tpa ≤ 0 records, so their
# FVS_TreeList PctCr/CrWidth froze at the previous cycle's value. Fixture: test/fixtures/climate/clim_iet_tl (IE stand
# S248112 with Climate-FVS CGCM3_A2, NUMCYCLE 8; Climate kills every ES record in 2060-2070). Golden = FVS_TreeList from
# live FVSie_up (upstream-1220). The WL broken-top record 6 (damage 96, THT 56) is recoded sound (00, THT 0) in the .tre
# so this fixture isolates the crown path; the uncalibrated broken-top NORMHT dub is covered on branch ut-dub.
# Before: 26 ES records' 2070 PctCr/CrWidth differed (e.g. TreeIndex 25 PctCr 56 vs live 53).
using Test
using FVSjl
using SQLite, DBInterface

@testset "zero-TPA records still get the crown update (IE clim_iet_tl FVS_TreeList)" begin
    fix = joinpath(@__DIR__, "..", "fixtures", "climate")
    dir = mktempdir()
    cp(joinpath(fix, "clim_iet_tl.tre"), joinpath(dir, "clim_iet_tl.tre"))
    key = joinpath(dir, "clim_iet_tl.key")
    write(key, replace(read(joinpath(fix, "clim_iet_tl.key"), String), "FVSOut.db" => joinpath(dir, "FVSOut.db")))
    cd(dir) do
        FVSjl.run_keyfile(key; variant = FVSjl.InlandEmpire())
    end
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    lines = readlines(joinpath(fix, "clim_iet_tl.live.treelist.csv"))
    cols = split(lines[1], ',')
    jl = Dict{Tuple{Int,Int},Any}()
    for r in DBInterface.execute(db, "SELECT $(join(cols, ',')) FROM FVS_TreeList")
        jl[(Int(r.Year), Int(r.TreeIndex))] = Dict(Symbol(c) => r[Symbol(c)] for c in cols)
    end
    @test length(jl) == length(lines) - 1
    nbad = 0
    for ln in lines[2:end]
        f = split(ln, ',')
        k = (parse(Int, f[1]), parse(Int, f[2]))
        haskey(jl, k) || (nbad += 1; continue)
        r = jl[k]
        for (j, c) in enumerate(cols)
            v = r[Symbol(c)]
            ok = v isa AbstractString ? v == f[j] : v isa Integer ? v == parse(Int, f[j]) :
                 Float32(v) == Float32(parse(Float64, f[j]))
            ok || (nbad += 1; nbad <= 5 && @info "TreeList mismatch" k c live = f[j] jl = v)
        end
    end
    @test nbad == 0
end
