# Keywords whose effect was only checked in the option echo before: every cell of every output table against live FVS{v}_up.
#   so/ca/oc: FUELMULT, FUELDCAY and DUFFPROD, whose rates start unset there (fmcba.f so:856-877, ca/oc:703-722)
#   ie:       RRINIT with assigned centres (rdin.f:591-634), RRTYPE 1 with 3 or 4 (rdin.f:3022, rdpr.f:186-187), MISTMULT by species code
# Goldens: test/fixtures/kw_numeric/make_goldens.py.
using Test, FVSjl, SQLite, DBInterface
@testset "keyword effects against live: $c" for (c, v) in (
        ("so_fuelmult", FVSjl.SouthCentralOregon()), ("so_fuelmix", FVSjl.SouthCentralOregon()),
        ("ca_fuelmult", FVSjl.CentralCalifornia()), ("ca_fuelmix", FVSjl.CentralCalifornia()),
        ("oc_fuelmult", FVSjl.OregonCoast()), ("oc_fuelmix", FVSjl.OregonCoast()),
        ("ie_rrinit_centers", FVSjl.InlandEmpire()), ("ie_rrtype_1_3", FVSjl.InlandEmpire()),
        ("ie_rrtype_1_4", FVSjl.InlandEmpire()), ("ie_mistmult", FVSjl.InlandEmpire()))
    fx = joinpath(@__DIR__, "..", "fixtures", "kw_numeric")
    mktempdir() do d
        cp(joinpath(fx, "stands.db"), joinpath(d, "stands.db")); cp(joinpath(fx, c * ".key"), joinpath(d, "z.key"))
        cd(() -> run_keyfile("z.key"; variant = v), d)
        db = SQLite.DB(joinpath(d, "out.db")); want = Dict{String,Vector{Vector{String}}}(); t = ""
        for l in eachline(joinpath(fx, c * ".golden"))
            startswith(l, "#") ? (p = split(l[2:end], '\t'); t = String(p[1]); want[t] = [String.(p[2:end])]) : push!(want[t], String.(split(l, '\t')))
        end
        @test !isempty(want)
        cell(x) = x === missing ? "NULL" : x isa AbstractFloat ? x : string(x)
        same(a, b) = a isa AbstractFloat ? (b != "NULL" && Float32(a) == Float32(parse(Float64, b))) : a == b
        for (t, w) in want
            got = [collect(Any, map(cell, values(NamedTuple(r)))) for r in DBInterface.execute(db, "SELECT $(join(w[1], ',')) FROM $t")]
            @test length(got) == length(w) - 1
            @test [i for i in 1:min(length(got), length(w) - 1) if !all(splat(same), zip(got[i], w[i+1]))] == Int[]
        end
        DBInterface.close!(db)
    end
end
