# The DEBUG trace of the regeneration and small-tree routines (docs/DEBUG_TRACE_REGENERATION.md): the main output of a run with a DEBUG card
# naming those routines, against the strict FVS builds. The goldens (test/fixtures/debug/regeneration/<id>.sha, make_goldens.py) hold the
# number of lines of the output and a hash of every 100 lines, so a difference is reported as the first differing block.
using Test, FVSjl, SHA, SQLite

@testset "DEBUG trace: regeneration and small trees" begin
    H = joinpath(@__DIR__, "..", "fixtures", "debug", "regeneration"); T = joinpath(@__DIR__, "..", "fixtures", "tiered")
    names0 = match(r"NAMES = '([^']*)'", read(joinpath(H, "make_goldens.py"), String))[1]
    head = replace(match(r"HEAD = \"\"\"(.*?)\"\"\""s, read(joinpath(H, "make_goldens.py"), String))[1], "%%" => "%")

    # cases.txt: '== id  variant  stand  [names]', '-- sql' lines changing the copy of the data, keyword lines
    cases = NamedTuple[]
    for l in eachline(joinpath(H, "cases.txt"))
        if startswith(l, "== ")
            f = split(l[4:end]); push!(cases, (id = f[1], v = f[2], stand = f[3], names = isempty(f[4:end]) ? names0 : join(f[4:end], ' '), sql = String[], key = String[]))
        elseif startswith(l, "-- "); push!(cases[end].sql, l[4:end])
        elseif !isempty(l) && !startswith(l, "#"); push!(cases[end].key, l)
        end
    end

    # as mask() of make_goldens.py
    function mask(t)
        for (a, b) in (r"\n *\n CARD NUM = +\d+; KEYWORD FIELD.*\n.*PARAMETERS ARE.*\n +COL 11.*" => "", r"\n +FNDKEY.*" => "",
                       r"(\n  HTMAX) +-?\d\.\d+(E[-+]\d+)? *(?=\n)" => s"\1 #",
                       r"(ESTAB: IDT=)(\s+0|[3-9]\d{3}|\d{5}|-\d+|\*+);" => s"\1 #;",
                       r"(IN ESSUBH \(1\) DELAY=.{10,20}? N=) *-?\d+" => s"\1 #",
                       r"(LOOPING BY NTIMES.*ITPP=) *-?\d+" => s"\1 #",
                       r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON .)?[0-9a-f]{8}" => "#")
            t = replace(t, a => b)
        end
        out = String[]; unset = true
        for l in split(t, '\n')
            occursin("ENTERING SUBROUTINE REGENT", l) ? (unset = true) : occursin("IN HTCALC AGET=", l) ? (unset = false) :
                unset && occursin(",HTG1,AGET=", l) && (l = chop(l; tail = 34))
            push!(out, String(rstrip(l)))
        end
        return out
    end
    sha(x) = [string(length(x)); [bytes2hex(sha256(join(view(x, i:min(i + 99, length(x))), '\n')))[1:8] for i in 1:100:length(x)]]

    function trace(c; debug = true)
        mktempdir() do d
            db = joinpath(d, "s.db"); cp(joinpath(T, c.v, "stands.db"), db); chmod(db, 0o644)
            if !isempty(c.sql)
                q = SQLite.DB(db); foreach(x -> SQLite.execute(q, x), c.sql); close(q)
            end
            write(joinpath(d, "s.key"), replace(head, "%s" => c.stand; count = 1), debug ? "DEBUG                        1\n$(c.names)\n" : "",
                  join(c.key, '\n'), "\nECHOSUM\nPROCESS\nSTOP\n")
            cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(c.v)), output = :mainout), d)
        end
    end

    @test length(cases) == length(filter(endswith(".sha"), readdir(H)))
    only = split(get(ENV, "FVSJL_TRACE_VARIANTS", ""), ',')                # e.g. IE,SN; all without it
    for c in cases
        (only == [""] || uppercase(c.v) in only) || continue
        want = readlines(joinpath(H, c.id * ".sha")); got = sha(mask(trace(c)))
        k = findfirst(i -> get(want, i, "") != get(got, i, ""), 2:max(length(want), length(got)))
        k === nothing || @info "$(c.id): first difference in lines $(100k - 99) to $(100k)"
        @test (c.id, got) == (c.id, want)
    end

    # the trace changes nothing else: the output without the DEBUG card is the output with it less the trace's lines
    for c in cases
        c.id in ("ie_plant", "ak_prep", "sn_thr7") && (only == [""] || uppercase(c.v) in only) || continue
        a = mask(trace(c; debug = false)); b = mask(trace(c)); j = 1
        for l in b; j <= length(a) && l == a[j] && (j += 1); end
        @test j > length(a)
    end
end
