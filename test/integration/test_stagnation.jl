# test_stagnation.jl — CR/TT/UT stagnation: SDIMAX field 7 sets ISTAGF per species (vbase/initre.f:2968-2995, VARACD
# CR/TT/UT only) and every DGF computes DSTAG = 3.33333·(1 − min(RELSDI, 0.85)) when RELSDI = STDSDI/SDICAL > 0.7
# (cr/dgf.f:108-165, tt/dgf.f:447-505, ut/dgf.f:452-507; while calibrating the QMD and SDICAL sums add the IMC-7 dead
# records at PROB/(FINT/FINTM)). A flagged species gets DIAGR·DSTAG (cr/gemdg.f:364, tt/dgf.f:622, ut/dgf.f:625) and
# HTG·(DSTAG+1)·0.5 (cr/htgf.f:300, tt/htgf.f:434, ut/htgf.f:428). FVSjl never read field 7 (DSTAG was always 1).
# Cases: <v>_stag (all species flagged, SDI 250), <v>_nostag (the same SDI, no flag — DSTAG computed, not applied),
# ut_stagsp / tt_stagsp (one species flagged by a second SDIMAX card with field 2 blank), ut_stag500 (RELSDI inside
# (0.7, 0.85] at the LSTART calibration, where the IMC-7 dead records move DSTAG and the NC/BE COR). FVS_TreeList per year + .sum vs
# the strict FVS<v>_up oracles. Fixtures + generator: test/fixtures/stagnation/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _ST_DIR = joinpath(@__DIR__, "..", "fixtures", "stagnation")
const _ST_VAR = Dict("ut" => FVSjl.Utah(), "tt" => FVSjl.Teton(), "cr" => FVSjl.CentralRockies())
_st_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_st_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_st_field(v::Integer) = string(v)
_st_field(v::AbstractString) = String(v)
_st_field(::Missing) = "N"

function _st_year_hashes(dbfile)
    d = SQLite.DB(dbfile)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info(FVS_TreeList)") if r.name != "CaseID"]
    out = Dict{String,String}()
    for y in [Int(r.Year) for r in SQLite.DBInterface.execute(d, "select distinct Year from FVS_TreeList order by Year")]
        ctx = SHA.SHA256_CTX()
        for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from FVS_TreeList where Year=$y order by TreeId,TreeIndex")
            SHA.update!(ctx, Vector{UInt8}(join((_st_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
        end
        out[string(y)] = bytes2hex(SHA.digest!(ctx))
    end
    SQLite.close(d)
    return out
end

const _ST_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_ST_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, y, h = split(l)
    _ST_GOLD[(String(c), String(y))] = String(h)
end
const _ST_CASES = sort(unique(first.(collect(keys(_ST_GOLD)))))

@test length(_ST_CASES) == 9
@testset "SDIMAX ISTAGF / DSTAG vs live: $c" for c in _ST_CASES
    v = String(split(c, '_')[1])
    d = mktempdir()
    cp(joinpath(_ST_DIR, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_ST_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = _ST_VAR[v])
    gold = _st_rows(read(joinpath(_ST_DIR, "$c.sum.save"), String))
    @test length(gold) == 6
    @test _st_rows(sum_jl) == gold
    hs = _st_year_hashes(out)
    ys = sort([y for (cc, y) in keys(_ST_GOLD) if cc == c])
    @test length(ys) == 6
    for y in ys
        @test (c, y, get(hs, y, "missing")) == (c, y, _ST_GOLD[(c, y)])
    end
end
# non-vacuity: the flag changes every variant's projection
@testset "stagnation non-vacuity" begin
    for v in ("ut", "tt", "cr")
        ys = sort([y for (cc, y) in keys(_ST_GOLD) if cc == "$(v)_stag"])
        @test _ST_GOLD[("$(v)_stag", ys[end])] != _ST_GOLD[("$(v)_nostag", ys[end])]
    end
end
