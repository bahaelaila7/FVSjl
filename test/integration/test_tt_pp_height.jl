# test_tt_pp_height.jl — TT ponderosa pine losing height above ~290 ft2/ac of basal area (tt/regent.f:753 uses the unclamped HTGR;
# docs/FVS_SOURCE_BUGS.md). Where stock FVStt finishes, FVSjl equals it: heights that fall but stay above zero, and negative heights
# with a CWEQN for the species. Where stock stops with SIGFPE at cwcalc.f:1767 (from CWIDTH, or from ESTAB for a new record; `<case> stock 136`), FVSjl equals the build with
# docs/patches/livecrash_tt_pp_negative_height.patch: `tt_pp_height_floor!`. Every FVS_* table but FVS_Cases, cell for cell, and the
# exit status. Cases and generator: test/fixtures/tt_pp_height/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _TTPP_DIR = joinpath(@__DIR__, "..", "fixtures", "tt_pp_height")
_ttpp_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_ttpp_field(v) = v === missing ? "N" : string(v)
function _ttpp_tables(path)
    d = SQLite.DB(path); out = Dict{String,String}(); low = Inf
    for t in [String(r.name) for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table'")]
        (startswith(t, "FVS_") && t != "FVS_Cases") || continue
        cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($t)") if r.name != "CaseID"]
        ctx = SHA.SHA256_CTX()
        for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $t order by rowid")
            SHA.update!(ctx, Vector{UInt8}(join((_ttpp_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
        end
        out[t] = bytes2hex(SHA.digest!(ctx))
    end
    for r in SQLite.DBInterface.execute(d, "select min(Ht) as h from FVS_TreeList"); low = r.h; end
    close(d)
    return out, low
end

@testset "TT ponderosa pine height loss vs FVStt_up" begin
    gold = Dict{String,Dict{String,String}}()
    for l in eachline(joinpath(_TTPP_DIR, "tables.sha256"))
        c, t, h = String.(split(l)); get!(gold, c, Dict{String,String}())[t] = h
    end
    @test length(gold) == 15
    @test sort([c for (c, g) in gold if g["stock"] == "136"]) ==
          ["born_cweqn", "dense", "dense_small", "fixhtg_large", "nonstk", "plant", "plant_born", "timeint"]
    for c in sort(collect(keys(gold)))
        g = gold[c]
        mktempdir() do td
            cp(joinpath(_TTPP_DIR, "$c.tre"), joinpath(td, "$c.tre"))
            write(joinpath(td, "$c.key"), replace(read(joinpath(_TTPP_DIR, "$c.key.in"), String), "@OUT@" => "out.db"))
            st = Ref(-1)
            cd(() -> FVSjl.run_keyfile("$c.key"; variant = FVSjl.Teton(), status = st), td)
            got, low = _ttpp_tables(joinpath(td, "out.db"))
            @test (c, sort(collect(keys(got)))) == (c, sort([t for t in keys(g) if startswith(t, "FVS_")]))
            for (t, h) in sort(collect(got))
                @test (c, t, h) == (c, t, get(g, t, "absent"))
            end
            @test (c, string(st[])) == (c, g["rc"])
            @test (c, low <= 0) == (c, occursin("cweqn", c))      # only the CWEQN runs carry a height of zero or less, as stock does
        end
    end
end
