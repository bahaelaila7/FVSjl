# D38 (docs/FVS_SOURCE_BUGS.md): two SN FIA stands whose short trees used to SIGFPE live FVS inside R9 Clark r9ht
# (`(1-17.3/totHt)**p`, r9clark.f) — the FPE-trapping oracle builds aborted with no output, so these stands were
# excluded from every comparison. The strict FVSsn_up oracle runs them to completion; jl must match it bit-exact over
# 10 cycles: every FVS_Summary row and a per-year SHA-1 of FVS_TreeList (golden.txt from make_goldens.sh).
using Test
using FVSjl
using FVSjl: run_keyfile, Southern
using SQLite, DBInterface, SHA

const _D38_FIX = joinpath(@__DIR__, "..", "fixtures", "d38_r9ht")

_d38_enc(v) = v isa AbstractFloat ? string(reinterpret(UInt64, Float64(v)); base = 16, pad = 16) :
              (v === missing || v === nothing) ? "" : string(v)

function _d38_rows(d, sql)
    out = Vector{Vector{String}}(); cols = Symbol[]
    for r in DBInterface.execute(d, sql)
        isempty(cols) && (cols = [k for k in propertynames(r) if !(k in (:CaseID, :StandID))])
        push!(out, [_d38_enc(getproperty(r, k)) for k in cols])
    end
    return cols, out
end

@testset "D38 r9ht short-tree stands (SN) vs FVSsn_up" begin
    golden = filter(!isempty, readlines(joinpath(_D38_FIX, "golden.txt")))
    for s in ("1152014964290487", "1224249623290487")
        mktempdir() do dir
            cp(joinpath(_D38_FIX, "stands.db"), joinpath(dir, "stands.db"))
            key = replace(read(joinpath(_D38_FIX, "case.key"), String), r"^STANDID$"m => s, r"^OUTDB$"m => "o.db")
            write(joinpath(dir, "c.key"), key)
            cd(() -> run_keyfile("c.key"; variant = Southern()), dir)
            d = SQLite.DB(joinpath(dir, "o.db"))
            got = String[]
            _, rs = _d38_rows(d, "SELECT * FROM FVS_Summary ORDER BY Year")
            for r in rs; push!(got, "$s|S|" * join(r, "|")); end
            cols, rs = _d38_rows(d, "SELECT * FROM FVS_TreeList ORDER BY Year, TreeId")
            yi = findfirst(==(:Year), cols); by = Dict{String,Vector{String}}()
            for r in rs; push!(get!(by, r[yi], String[]), join(r, "|")); end
            for y in sort(collect(keys(by)); by = x -> parse(Int, x))
                push!(got, "$s|T|$y|$(length(by[y]))|" * bytes2hex(sha1(join(by[y], "\n"))))
            end
            SQLite.close(d)
            want = filter(l -> startswith(l, s * "|"), golden)
            @test length(want) == 22
            @test got == want
        end
    end
end
