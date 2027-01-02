# test_tt_pp_height.jl: TT ponderosa pine under dense stands, equal to the corrected FVS (tt_regent_height_growth.patch; docs/FVS_SOURCE_BUGS.md): no tree
# loses height, also where stock FVStt lets them fall or stops at a height of zero. Every FVS_* table but FVS_Cases, cell for cell, and the
# exit status. Cases and generator: test/fixtures/tt_pp_height/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _TTPP_DIR = joinpath(@__DIR__, "..", "fixtures", "tt_pp_height")
_ttpp_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_ttpp_field(v) = v === missing ? "N" : string(v)
function _ttpp_tables(path)
    d = SQLite.DB(path); out = Dict{String,String}(); low = 0.0
    for t in [String(r.name) for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table'")]
        (startswith(t, "FVS_") && t != "FVS_Cases") || continue
        cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($t)") if r.name != "CaseID"]
        ctx = SHA.SHA256_CTX()
        for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $t order by rowid")
            SHA.update!(ctx, Vector{UInt8}(join((_ttpp_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
        end
        out[t] = bytes2hex(SHA.digest!(ctx))
    end
    # the largest loss of height of a tree from one list to the next
    q = "select max(0, max(a.Ht - b.Ht)) as h from FVS_TreeList a join FVS_TreeList b on a.TreeId = b.TreeId and a.TreeIndex = b.TreeIndex and a.PtIndex = b.PtIndex " *
        "and b.Year = (select min(Year) from FVS_TreeList where Year > a.Year) where a.TreeVal = b.TreeVal and a.SpeciesFVS = b.SpeciesFVS"
    for r in SQLite.DBInterface.execute(d, q); low = r.h === missing ? 0.0 : Float64(r.h); end
    close(d)
    return out, low
end

@testset "TT ponderosa pine under dense stands" begin
    gold = Dict{String,Dict{String,String}}()
    for l in eachline(joinpath(_TTPP_DIR, "tables.sha256"))
        c, t, h = String.(split(l)); get!(gold, c, Dict{String,String}())[t] = h
    end
    @test length(gold) == 15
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
            @test (c, low) == (c, 0.0)
        end
    end
end
