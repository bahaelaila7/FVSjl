# test_ocop_numtrip.jl — NUMTRIP in OC and OP (ICL4 = 0 there, so only this card triples: base/grincr.f:77), NOTRIPLE with a NUMTRIP card in IE
# (initre.f:2251 NOTRIP) and the attenuation of COR in OC and OP for a species that disappears and comes back ({oc,op}/dgdriv.f:494-513).
# {oc,op}sd_*: DGSTDEV, 0 by default there: the random part of the growth ({oc,op}/dgdriv.f DGSCOR, regent.f label 3) with planting, tripling,
# ORGANON off and the DEBUG text. OCOP_CASES=<regular expression> runs some cases only.
# Goldens: test/fixtures/ocop_numtrip/make_goldens.py. Where an ORGANON tree triples they come from FVS with docs/patches/organon_tripling.patch.
using Test, FVSjl, SHA, SQLite

@testset "NUMTRIP in OC and OP, NOTRIPLE + NUMTRIP, COR attenuation" begin
    F = joinpath(@__DIR__, "..", "fixtures", "ocop_numtrip")
    sums = readlines(joinpath(F, "sums.txt")); tabs = split.(readlines(joinpath(F, "tables.txt")))
    field(v) = v === missing || v === nothing ? "N" : v isa AbstractFloat ? bytes2hex(reinterpret(UInt8, [hton(Float64(v))])) : string(v)
    function table(db, t)
        cols = [r.name for r in SQLite.DBInterface.execute(db, "pragma table_info($t)") if r.name != "CaseID"]
        isempty(cols) && return 0, "absent"
        io = IOBuffer(); n = 0
        for r in SQLite.DBInterface.execute(db, "select $(join(string.('"', cols, '"'), ',')) from $t order by rowid")
            n += 1; println(io, join((field(r[i]) for i in 1:length(cols)), '|'))
        end
        return n, bytes2hex(sha256(take!(io)))
    end
    function debug_text(name, out)
        ls = rstrip.(split(out, '\n'))
        ls = occursin("c_", name) ? filter(l -> occursin(r"NEW DGCOR|^( +-?[0-9]+[.][0-9]{5}){1,11}$", l), ls) :
                                    ls[findfirst(l -> occursin(r"AFTER DGF|ENTERING|IN DGDRIV", l), ls):end]
        return filter(l -> !occursin("VERSION ", l) && !occursin("PROCESSED", l), ls)
    end
    for block in split("\n" * read(joinpath(F, "cases.txt"), String), "\n== ")[2:end]
        head, key = split(block, '\n'; limit = 2); name, v, _ = split(head)
        occursin(Regex(get(ENV, "OCOP_CASES", "")), name) || continue
        @testset "$name" begin
            mktempdir() do d
                write(joinpath(d, "s.key"), rstrip(key, '\n') * "\n")
                cp(joinpath(F, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
                run_it(o) = cd(() -> run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = o), d)
                got = [name * " " * rstrip(l) for l in split(run_it(:sum), '\n') if !isempty(l) && !startswith(l, "-999")]
                @test got == filter(startswith(name * " "), sums)
                db = SQLite.DB(joinpath(d, "out.db"))
                for r in filter(r -> r[1] == name, tabs)
                    @test (r[2], table(db, r[2])...) == (r[2], parse(Int, r[3]), r[4])
                end
                close(db)
                gz = joinpath(F, name * ".txt.gz")
                if isfile(gz)
                    want = split(chomp(read(`gzip -dc $gz`, String)), '\n')
                    text = debug_text(name, run_it(:mainout)); isempty(last(text)) && pop!(text)
                    @test length(text) == length(want)
                    @test count(i -> get(text, i, "") != want[i], eachindex(want)) == 0
                end
            end
        end
    end
end
