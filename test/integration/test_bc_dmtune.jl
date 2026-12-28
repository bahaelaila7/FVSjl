# test_bc_dmtune.jl — BC NEWSPRED (NISI spatial dwarf-mistletoe, canada/newmist) end to end vs live FVSbc: the base model on
# four tiered BC stands and the tuning keywords of metric/newmist/misin.f options 13-30 — DMCRTHRD (DMDMR crown-third
# split), DMSED (DMRNSD seed), DMOPAQ (DMOPAQ, x DMOPQM), DMKTUNE (DMKTUN source loop), DMSTUNE/DMITUNE/DMETUNE (DMOTHR
# FacS/FacI), DMLIGHT (DMLtRx/DMLtnp light curves of DMCYCL), DMDEATH (DMDETH -> DMSURV), DMCAP (DMCYCL pushback),
# DMCLUMP / DMAUTO (DMOPTS activities 2008 / 2009), DMOPQMLT (DMOPQM), DMFLOWER (DMFLWR delay), DMBCI (BC agent records) —
# with the .sum rows and FVS_DM_Stnd_Sum_Metric / FVS_DM_Spp_Sum_Metric / FVS_Error hashed cell-for-cell.
#
# Before this port the jl NEWSPRED run itself was off from 2028 (DMTREG pre-TRIPLE, no DMOPQM opacity scaling, no 30-year
# spin-up, DMINF seeded at init, no MISFIT/DMKTUN/MISDGF/DMOPTS, slope 0, MISMRT not gated by DMFLAG, DMSHAP stand TPA 0,
# openlibm exp/log/atan/cos) and every tuning keyword except DMAUTO was FVS01-ignored. Each keyword case differs live from
# `ns` (the same key without the card) except the parse/error cases crthrdbad/opaqbad (ERRGRO 4, model unchanged) and bci
# (DMBCI agents only act through activity 2010, which no keyword schedules — DMBCA files 2004). DMTABLE (LDETAIL, no
# consumer), DMBCA and a 0 DMSED (clock seed) have no case; see the port notes in src/variants/britishcolumbia/newspred.jl.
# Goldens: strict FVSbc_up, cap0, cap01, cap05, cap1, cap15 and bci from the private FVSbc_dmfix (stock traps on DMCAP 0 and dies on DMBCI; docs/
# FVS_SOURCE_BUGS.md). FVS_TreeList_Metric is compared in test_tiered.jl.
# Fixtures + generator: test/fixtures/bcdm/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _BD_DIR = joinpath(@__DIR__, "..", "fixtures", "bcdm")
const _BD_TABLES = ["FVS_DM_Stnd_Sum_Metric" => "Year", "FVS_DM_Spp_Sum_Metric" => "Year,SpeciesFVS", "FVS_Error" => "rowid"]
_bd_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_bd_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_bd_field(v::Integer) = string(v)
_bd_field(v::AbstractString) = String(v)
_bd_field(::Missing) = "N"

function _bd_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_bd_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _BD_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_BD_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _BD_GOLD[(String(c), String(t))] = String(h)
end
const _BD_CASES = sort(unique(first.(collect(keys(_BD_GOLD)))))

@test length(_BD_CASES) == 39
@testset "BC NEWSPRED + DM tuning vs live: $c" for c in _BD_CASES
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", "tiered", "bc", "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_BD_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.BritishColumbia())
    gold = _bd_rows(read(joinpath(_BD_DIR, "$c.sum.save"), String))
    @test length(gold) == 6
    @test _bd_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for (t, order) in _BD_TABLES
        @test (t, _bd_hash(dbo, t, order)) == (t, _BD_GOLD[(c, t)])
    end
    SQLite.close(dbo)
end

# DMCYCL pushback guard (dm_pushback = FVSbc_dmfix's dmcycl.f): the stock value until the loading is more than 1000·DMCAP,
# then DMCAP (stock goes on to an EXP overflow); DMCAP 0, where stock divides by 0.
@testset "dm_pushback guard" begin
    pb = FVSjl.dm_pushback
    stock(cap, xp, xn) = xp + (cap - xp) * (1f0 - FVSjl.FMath.fexp((-1f0 / cap) * (xn - xp)))
    for (cap, xp, xn) in ((3f0, 2000.6f0, 2000.2f0), (3f0, 4f0, 3.8f0), (3f0, 0.5f0, 0.9f0), (6f0, 10f0, 12f0), (1f0, 0.2f0, 0.17f0))
        @test pb(cap, xp, xn) === stock(cap, xp, xn)
    end
    @test pb(1f0, 2744.6f0, 2530.8f0) === 1f0           # EXP(213.8) overflows
    @test pb(3f0, 2744.6f0, 2530.8f0) === 3f0           # stock 2.5e34
    @test pb(3f0, 2744.6f0, 2744.2f0) === 3f0           # stock 3135.8, above 1000 times DMCAP
    @test pb(0f0, 5f0, 7f0) === 0f0                     # DMCAP 0, growth: EXP(−Inf) = 0 → xPrv + (0 − xPrv)
    @test pb(0f0, 5f0, 4f0) === 4f0                     # DMCAP 0, decline: overflow regime
    @test pb(0f0, 5f0, 5f0) === 5f0                     # no change: EXP(0) = 1 (stock: (−Inf)·0 = NaN)
    @test pb(2f0, 0f0, 400f0) === 2f0                   # EXP(−200) underflows → 1 − EXP = 1 exactly
end
