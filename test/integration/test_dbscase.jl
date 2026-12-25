# FVS_Cases / FVS_Error rows vs the strict FVS{ie,bc}_up oracles: a case row forced during the keyword read keeps the values
# DBSCASE(1) INSERTed (dbscase.f:266-279), the US INITRE then rewrites StandID/SamplingWt/Groups (vbase/initre.f:342) unless
# FVS38 stopped it, BC has no such update (nor the FVS38 check); each FVS_Error row carries NPLT when it was raised
# (dbserror.f:31). Fixtures + generator: test/fixtures/dbscase/make_goldens.py.
using Test, FVSjl, SQLite

const _DC_DIR = joinpath(@__DIR__, "..", "fixtures", "dbscase")
const _DC_TRE = Dict("ie" => joinpath(_DC_DIR, "..", "rdin_kw", "big.tre"), "bc" => joinpath(_DC_DIR, "..", "rdin_kw", "bcrd.tre"))
_dc_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_dc_field(v::Integer) = string(v)
_dc_field(v::AbstractString) = String(v)
_dc_field(::Missing) = "N"

function _dc_dump(case, dbpath, rc)
    out = ["$case|rc|$rc"]
    isfile(dbpath) || return push!(out, "$case|tables|")
    d = SQLite.DB(dbpath)
    try
        tabs = sort([String(r.name) for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table'")])
        push!(out, "$case|tables|" * join(tabs, ','))
        cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info(FVS_Cases)")
                if !(r.name in ("CaseID", "Version", "RV", "RunDateTime"))]
        for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from FVS_Cases order by rowid")
            push!(out, "$case|FVS_Cases|" * join((_dc_field(getproperty(r, Symbol(c))) for c in cols), '|'))
        end
        if "FVS_Error" in tabs
            for r in SQLite.DBInterface.execute(d, "select StandID, Message from FVS_Error order by rowid")
                push!(out, "$case|FVS_Error|" * _dc_field(r.StandID) * "|" * _dc_field(r.Message))
            end
        end
    finally
        SQLite.close(d)
    end
    return out
end

const _DC_GOLD = [l for l in eachline(joinpath(_DC_DIR, "golden.txt")) if !isempty(l)]
const _DC_CASES = unique(first.(split.(_DC_GOLD, '|')))
@test length(_DC_CASES) == 8

@testset "FVS_Cases/FVS_Error rows vs FVS{v}_up ($c)" for c in _DC_CASES
    v = String(first(c, 2))
    mktempdir() do td
        cp(joinpath(_DC_DIR, "$c.key"), joinpath(td, "$c.key"))
        cp(_DC_TRE[v], joinpath(td, "$c.tre"))
        st = Ref(-1)
        cd(td) do
            redirect_stdout(devnull) do
                FVSjl.run_keyfile("$c.key"; variant = FVSjl.variant_from_code(uppercase(v)), status = st)
            end
        end
        got = _dc_dump(c, joinpath(td, "FVSOut.db"), st[])
        want = [l for l in _DC_GOLD if startswith(l, "$c|")]
        @test length(got) == length(want)
        for (g, w) in zip(got, want)
            @test g == w
        end
    end
end
