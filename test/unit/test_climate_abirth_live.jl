# test_climate_abirth_live.jl — ABIRTH (tree age) under Climate-FVS vs FVSie_up: the per-tree BIRTHYR = THISYR − ABIRTH
# read by CLGMULT (clgmult.f:133, the Leites transfer-distance TREEMULT) and CLMORTS (clmorts.f:170, dClimMort).
#
# What sets ABIRTH on the IE path (estb): ESTAB books AGADSB/AGEXC/AGEPL (estab.f:1235/1324/1414); after the CLOSING
# ESGENT every record of the cycle gets +GENTIM (estab.f:1493-1505; not after a mid-ESTAB ESGENT); an ESCPRS or COMCUP
# compression dubs every record still at ABIRTH≤0 — any species — with the variant FINDAG (escprs.f:73-90,
# comcup.f:174-189; ie/findag.f Sheppard), while the inventory CRATET dub is gated to the aspen group (ie/cratet.f:544-563);
# GRADD ages every record +FINT (gradd.f:205).
#
#   ie5c  CLIMATE GROWMULT 1.1, CGCM3_A2 with pSite + DE* columns, no keywords (AUTOES regen; ESCPRS in ESTAB).
#   ie5e  ie5c + COMPRESS 2002 (target 100): the cycle-1 COMCUP compression runs before any ESCPRS, so the COMCUP dub
#         (comcup.f:174-189) is the one that ages the inventory records; COMPRS also classifies on the DO-220 DG.
#   ie5d  as ie5c without pSite (XGSITE≡1 so XRELGR is never masked by MIN(XGSITE,…)), + ESTAB PLANT 2005 PP 300.
#         Before the escprs/comcup FINDAG dub was ported for IE, four AF records carried ABIRTH 10 instead of
#         11.88/12.44/12.13/11.72 at the 2022 CLGMULT ⇒ FVS_Climate 2022 AF GrowthMult 1.01495 vs live 1.01629 and 895
#         TreeList rows ~1e-6 off in 2032.
#
# Expectations: the oracle .sum rows, every numeric FVS_Climate column (all years × species) and TreeList TPA/DBH/Ht for
# every record of every year. (ie5c 2012 TreeIndex 2708 — DF regen DBH/Ht 1 ULP — was BACHLO's ALOG: jl used Julia's Float32
# log, FVS glibc logf; MEASURED ie/regent.f ZZRAN 0xBF99F473 live vs 0xBF99F474 jl. Closed in core/rng.jl.)

using Test, FVSjl, SQLite, DBInterface
const _AB_FX = joinpath(@__DIR__, "..", "fixtures", "climate_abirth")
const _AB_OPEN = Dict("ie5c" => Set{Tuple{Int,Int}}(), "ie5d" => Set{Tuple{Int,Int}}(), "ie5e" => Set{Tuple{Int,Int}}())

function _ab_csv(path)
    rows = Vector{Vector{SubString{String}}}()
    for ln in eachline(path)
        (isempty(ln) || startswith(ln, "#")) && continue
        push!(rows, split(ln, ','))
    end
    return rows
end

@testset "Climate ABIRTH (CLGMULT/CLMORTS BIRTHYR) == FVSie_up: $k" for k in ("ie5c", "ie5d", "ie5e")
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_AB_FX, k * ext), joinpath(dir, k * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(k * ".key"; variant = FVSjl.InlandEmpire(), output = :sum), dir)
    @test String.(filter(!isempty, split(txt, '\n'))[2:end]) == filter(!isempty, readlines(joinpath(_AB_FX, k * ".live.sum")))
    db = SQLite.DB(joinpath(dir, k * ".db"))
    try
        cl = [NamedTuple(r) for r in DBInterface.execute(db, "SELECT * FROM FVS_Climate ORDER BY Year, SpeciesFVS")]
        live = _ab_csv(joinpath(_AB_FX, k * "_climate_live.csv"))
        cols = (:Viability, :BA, :TPA, :ViabMort, :dClimMort, :GrowthMult, :SiteMult, :MxDenMult, :AutoEstbTPA)
        @test length(cl) == length(live)
        nbad = 0
        for (r, f) in zip(cl, live)
            (r.Year == parse(Int, f[1]) && r.SpeciesFVS == f[2]) || (nbad += 1; continue)
            for (j, c) in enumerate(cols)
                Float64(getproperty(r, c)) == parse(Float64, f[2+j]) || (nbad += 1)
            end
        end
        @test nbad == 0
        tl = Dict((Int(r.Year), Int(r.TreeIndex)) => (Float64(r.TPA), Float64(r.DBH), Float64(r.Ht)) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,TPA,DBH,Ht FROM FVS_TreeList"))
        ltl = _ab_csv(joinpath(_AB_FX, k * "_tl_live.csv"))
        @test length(tl) == length(ltl)
        bad = Tuple{Int,Int}[]
        for f in ltl
            key = (parse(Int, f[1]), parse(Int, f[2]))
            get(tl, key, nothing) == (parse(Float64, f[3]), parse(Float64, f[4]), parse(Float64, f[5])) || push!(bad, key)
        end
        @test Set(bad) == _AB_OPEN[k]
    finally
        DBInterface.close!(db)
    end
end
