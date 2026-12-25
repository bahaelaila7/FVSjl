# test_regdb.jl — the establishment model's regeneration reports and FVS_Summary2 vs the strict FVS<v>_up oracles:
#   FVS_Regen_SitePrep (DBSSITEPREP), FVS_Regen_HabType (DBSPLOTHAB), FVS_Regen_Tally[_Metric] (DBSTALLY) — the ESTAB
#   report after the closing ESGENT (strp/estab.f:712-790, estb/estab.f:1509-1600, ls/estab.f, ak/estab.f:2337-2428,
#   metric/strp/estab.f:705-815); FVS_Regen_Sprouts[_Metric] (DBSSPRT, esuckr.f:350-379); FVS_Summary2[_Metric|_East_Metric]
#   (DBSSUMRY2, disply.f:427; SUMMARY field 1 = 2).
# Every FVS_Regen_* / FVS_Summary2* table FVSjl writes must be the set the oracle wrote, each hashed cell-for-cell in row
# order. Cases (estb IE/EM/KT/CI, AK, strp TT/UT/SN, ls LS/NE/CS, metric BC/ON, sprouts, Summary2 plain/thinned, and the
# *_siteprep runs whose TreeSQL supplies a per-plot SITEPREP — the LOAD=1 plot-data site preps incl. ROAD) and the hash
# scheme: test/fixtures/regdb/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _RD_DIR = joinpath(@__DIR__, "..", "fixtures", "regdb")
const _RD_VAR = Dict("ie" => FVSjl.InlandEmpire(), "em" => FVSjl.EasternMontana(), "kt" => FVSjl.Kootenai(),
                     "ci" => FVSjl.CentralIdaho(), "ak" => FVSjl.SoutheastAlaska(), "tt" => FVSjl.Teton(),
                     "ut" => FVSjl.Utah(), "sn" => FVSjl.Southern(), "ls" => FVSjl.LakeStates(), "ne" => FVSjl.Northeast(),
                     "cs" => FVSjl.CentralStates(), "bc" => FVSjl.BritishColumbia(), "on" => FVSjl.Ontario())
_rd_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_rd_field(v::Integer) = string(v)
_rd_field(v::AbstractString) = String(v)
_rd_field(::Missing) = "N"

function _rd_hashes(path)
    d = SQLite.DB(path)
    out = Dict{String,String}()
    try
        names = [String(r.name) for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table'")]
        for t in names
            (startswith(t, "FVS_Regen_") || startswith(t, "FVS_Summary2")) || continue
            cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($t)") if r.name != "CaseID"]
            ctx = SHA.SHA256_CTX()
            for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $t order by rowid")
                SHA.update!(ctx, Vector{UInt8}(join((_rd_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
            end
            out[t] = bytes2hex(SHA.digest!(ctx))
        end
    finally
        close(d)
    end
    return out
end

const _RD_GOLD = Dict{String,Dict{String,String}}()
for l in eachline(joinpath(_RD_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    g = get!(_RD_GOLD, String(c), Dict{String,String}())
    t == "-" || (g[String(t)] = String(h))
end
const _RD_CASES = sort(collect(keys(_RD_GOLD)))

@test length(_RD_CASES) == 34
@testset "regen reports / Summary2 vs live: $c" for c in _RD_CASES
    v = String(split(c, '_')[c[1:2] == "s2" ? 2 : 1])
    d = mktempdir()
    cp(joinpath(_RD_DIR, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "out.db")
    write(key, replace(read(joinpath(_RD_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    FVSjl.run_keyfile(key; variant = _RD_VAR[v])
    got = _rd_hashes(out)
    gold = _RD_GOLD[c]
    @test sort(collect(keys(got))) == sort(collect(keys(gold)))
    for t in sort(collect(keys(gold)))
        @test (c, t, get(got, t, "absent")) == (c, t, gold[t])
    end
    rm(d; recursive = true, force = true)
end
