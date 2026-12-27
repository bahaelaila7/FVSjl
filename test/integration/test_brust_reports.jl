# test_brust_reports.jl — the text reports of the blister rust model: BROUT's tables in the main report, the tree list
# (BRTLST) and canker list (BRCLST) files, CANFMT. Whole files are compared by hash, with date, time and version masked.
# Cases and goldens: test/fixtures/brust/make_report_goldens.py. BRUST_CASES=<regex> runs a part.

using Test, FVSjl, SHA

const _BRR_DIR = joinpath(@__DIR__, "..", "fixtures", "brust")
const _BRR_MASK = r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|VERSION [0-9a-f]{8}|RV:\S+"
const _BRR_GOLD = Dict{String,Dict{String,String}}()
for l in eachline(joinpath(_BRR_DIR, "reports.sha256"))
    c, f, h = split(l)
    get!(Dict{String,String}, _BRR_GOLD, String(c))[String(f)] = String(h)
end

function _brr_key(id)                        # as key() of make_report_goldens.py
    set, c = split(id, '/')
    set == "reports" && return read(joinpath(_BRR_DIR, "reports", "$c.key.in"), String)
    t = replace(read(joinpath(_BRR_DIR, "$c.key.in"), String), "@OUT@" => "out.db")
    return replace(t, r"^(BRUST.*)$"m => s"\1\nBROUT\nBRTLST           0.0\nBRCLST           0.0")
end

@testset "BRUST text reports vs the wpbr-linked strict oracle" begin
    @test length(_BRR_GOLD) == 79
    given = filter(f -> endswith(f, ".db") || endswith(f, ".can"), readdir(_BRR_DIR))
    pick = Regex(get(ENV, "BRUST_CASES", "."))
    for id in sort!(collect(keys(_BRR_GOLD)); by = x -> (split(x, '/')[2], x))
        occursin(pick, id) || continue
        v = split(id, '/')[2][1:2]
        mktempdir() do d
            for f in given; cp(joinpath(_BRR_DIR, f), joinpath(d, f)); end
            cp(joinpath(_BRR_DIR, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
            id == "./so_canf" && cp(joinpath(_BRR_DIR, "so_canf.can"), joinpath(d, "s.can"))     # <keyword file>.can
            write(joinpath(d, "s.key"), _brr_key(id))
            cd(() -> write("s.out", FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout)), d)
            for (f, h) in _BRR_GOLD[id]
                p = joinpath(d, f)
                ok = isfile(p) && bytes2hex(sha256(replace(String(read(p)), _BRR_MASK => "#"))) == h
                ok || @info "BRUST report differs" id f isfile(p)
                @test ok
            end
            made = filter(f -> !(f in given) && !endswith(f, ".db") && !(f in ("s.key", "s.can", "s.sum", "s.trl")), readdir(d))
            @test issubset(made, keys(_BRR_GOLD[id]))
        end
    end
end
