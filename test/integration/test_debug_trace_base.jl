# test_debug_trace_base.jl — the DEBUG text of the base routines (main program, CRATET, density, crown, mortality, CUTS, SSTAGE, COMPRS, event monitor,
# option processor, HABTYP, SITSET) against live (docs/testing/DEBUG_TRACE_BASE.md).
#   <v>_b    one stand of each variant, two cycles          <v>_cut  thinning cards          <v>_fix  FIXMORT and TREESZCP
#   <v>_set  SETSITE and a scheduled SQLOUT                  <v>_str  STRCLASS and COMPRESS   <v>_ev   COMPUTE, IF and PARMS    <v>_fert  FERTILIZ
#   <v>_msb  MORTMSB                                         <v>_int  INTREE, the tree records as read
#   ie_cli, ie_cmx  Climate-FVS: SDICAL with CLMAXDEN    sn_hdb  HTDBH alone
#   <v>_tst  EVTSTV in a stand without event monitor cards
# The whole report is compared, 100 lines at a time. Where live stops with a run-time error inside its own trace ("stop"), FVSjl goes on and the
# comparison ends at that line. Goldens: test/fixtures/debug/base/make_goldens.py. FVS_DEBUG_CASES=ie_b,sn_ev runs a selection; FVS_DEBUG_DUMP=dir
# writes the compared lines there.
using Test, FVSjl, SHA

const _DGB_FIX = joinpath(@__DIR__, "..", "fixtures")
const _DGB_DIR = joinpath(_DGB_FIX, "debug", "base")

# the key file of make_goldens.py's `key`
function _dgb_key(src, cyc, ncyc, cards, names)
    s = replace(read(joinpath(_DGB_FIX, src), String), "\r" => "", "@OUT@" => "out.db", "@DB@" => "stands.db")
    out = String[]; seen = false
    for l in split(s, '\n')
        startswith(l, "NUMCYCLE") && (l = "NUMCYCLE  " * lpad(ncyc * ".0", 10))
        early = "INTREE" in names && cards == "-"                  # the trees are read inside the DATABASE block
        if uppercase(strip(l)) == (early ? "DATABASE" : "PROCESS") && !seen
            seen = true
            for q in Iterators.partition(names, 7)
                push!(out, "DEBUG     " * lpad(cyc == "-" ? "" : cyc, 10) * "         1", join(q, ' '))
            end
            cards == "-" || append!(out, split(rstrip(read(joinpath(_DGB_DIR, "cards", cards * ".txt"), String), '\n'), '\n'))
        end
        push!(out, l)
    end
    return join(out, '\n')
end

# make_goldens.py's `norm`
const _DGB_SUB = (r"\d\d-\d\d-20\d\dS? +\d\d:\d\d:\d\d" => "DATE", r"VERSION +[0-9a-f]{8}" => "VERSION", r"VERSION ON \([0-9a-f]{8}" => "VERSION ON (",
                  r"(VOLEQ,ERRFLAG= .*\S) +-?\d+$" => s"\1", r"(EQ I,XCHECK,X,P,RIP,FINT,WKI= +\d+) +\S+ *" => s"\1 ",
                  r"(ITODO,IDATE,IACTK,NP,PRM=(?: +\d+){4}(?: +\S+){4}) +\S+$" => s"\1")
function _dgb_norm(text)
    out = String[]
    for x in split(text, '\n')
        l = String(rstrip(x))
        for p in _DGB_SUB; l = replace(l, p); end
        push!(out, l)
    end
    while !isempty(out) && isempty(out[end]); pop!(out); end
    return out
end

function _dgb_run(v, key, cards = "-")
    d = mktempdir(); x = joinpath(_DGB_DIR, "cards", cards * ".inp"); isfile(x) && cp(x, joinpath(d, basename(x)))      # what an INPFILE card names
    cp(joinpath(_DGB_FIX, "tiered", v, "stands.db"), joinpath(d, "stands.db")); write(joinpath(d, "t.key"), key)
    out = cd(() -> run_keyfile("t.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
    sum = (isfile(joinpath(d, "t.sum")) ? read(joinpath(d, "t.sum"), String) : ""); rm(d; recursive = true)
    return out, sum
end
_dgb_hash(a) = [bytes2hex(sha256(join(a[i:min(i + 99, end)], '\n')))[1:8] for i in 1:100:length(a)]
_dgb_cases() = [String.(strip.(split(l, '|'))) for l in eachline(joinpath(_DGB_DIR, "cases.txt")) if !isempty(strip(l)) && l[1] != '#']

@testset "DEBUG text of the base routines vs FVS{v}_up" begin
    only = filter(!isempty, split(get(ENV, "FVS_DEBUG_CASES", ""), ',')); dump = get(ENV, "FVS_DEBUG_DUMP", "")
    n = 0
    for (case, v, src, cyc, ncyc, cards, names) in _dgb_cases()
        isempty(only) || case in only || continue
        n += 1
        g = readlines(joinpath(_DGB_DIR, case * ".gold")); stop = endswith(g[1], "stop"); len = parse(Int, first(split(g[1])))
        a = _dgb_norm(_dgb_run(v, _dgb_key(src, cyc, ncyc, cards, split(names)), cards)[1])
        isempty(dump) || write(joinpath(dump, case * ".jl"), join(a, '\n'))
        @testset "$case" begin
            stop ? (@test length(a) > len; a = a[1:min(len, end)]) : @test length(a) == len
            h = _dgb_hash(a); bad = findfirst(i -> get(h, i, "") != get(g, i + 1, ""), 1:max(length(h), length(g) - 1))
            bad === nothing || println("$case: first difference in the lines $(100bad - 99) to $(100bad)")
            @test bad === nothing
        end
    end
    @test n == (isempty(only) ? length(_dgb_cases()) : length(only))
end

@testset "a DEBUG card changes no result ($c)" for c in ("ie_cut", "sn_ev", "ie_fix")
    isempty(get(ENV, "FVS_DEBUG_CASES", "")) || continue
    (_, v, src, cyc, ncyc, cards, names) = _dgb_cases()[findfirst(x -> x[1] == c, _dgb_cases())]
    a = _dgb_run(v, _dgb_key(src, cyc, ncyc, cards, split(names)))[2]; b = _dgb_run(v, _dgb_key(src, cyc, ncyc, cards, String[]))[2]
    body(t) = split(t, '\n')[2:end]                                 # the first line holds the time
    @test body(a) == body(b)
end

@testset "NODEBUG ends the trace" begin
    (_, v, src, _, _, _, _) = _dgb_cases()[findfirst(x -> x[1] == "sn_b", _dgb_cases())]
    k = _dgb_key(src, "-", "1", "-", ["DENSE"]); q = replace(k, r"^PROCESS"m => "NODEBUG\nPROCESS"; count = 1)
    @test occursin(" IN DENSE;", _dgb_run(v, k)[1])
    @test !occursin(" IN DENSE;", _dgb_run(v, q)[1])
end
