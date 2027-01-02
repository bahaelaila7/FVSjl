# test_short_parms_lists.jl — a PARMS( ) list that ends before the last field of its card is the plain card with these fields blank, and the full list with their
# defaults (Event Monitor manual, INT-GTR-275, p. 6, rule 4 and example 3). For every keyword that takes a list: three runs that differ in this card only.
# A list that cannot be computed (a variable that has no value yet) is the run without the card: FVS says that it ignores it (opget_failed_list.patch).
# The defaults are written here once more, from the FVS source (initre.f, fmin.f, esin.f, ffin.f), not taken from FVSjl. No values of FVS are needed.
using Test, FVSjl, SQLite, DBInterface

# keyword, packet, the fields that the card needs (from field 2; "." = blank), the defaults of all its fields, the variants besides SN, BC and ON (with "=": only these)
# units behind a number: d, D diameter; h, H height; B basal area; T trees; R relative density; W wind; C temperature; F fuel load; v surface to volume; q density;
# k heat; l load; d: 999 inches, in ON 999 cm; c: in cm in both; S: 999 converted twice in both, as FVS does on these two cards (docs/FVS_SOURCE_BUGS.md)
const _SPL = """
THINAUTO -      .              | 45 60 1
THINAUTO -      .              | 20 35 1                          | =TT UT
THINBTA  -      100T           | * 1 0 999d 0 999h
THINATA  -      100T           | * 1 0 999d 0 999h
THINBBA  -      60B            | * 1 0 999d 0 999h
THINABA  -      60B            | * 1 0 999d 0 999h
THINDBH  -      8.33D          | * 999d 1 0 0 0
THINHT   -      40H            | * 999x 1 0 0 0
THINSDI  -      120T           | * 0 0 0 999S 0
THINCC   -      50             | * 0 0 0 999d 0
THINRDEN -      25R            | * 0 0 0 999d 0
THINPT   -      60B            | * 0 0 0 999S 0
THINRDSL -      25R            | * 0 0 0 999d 0                   | =NE
THINMIST -      .              | 0 0 999d 1
THINQFA  -      4D             | * 24D 0 1.4 2D 0 0
THINPRSC -      .              | 1
SETPTHIN -      1 1            | * *
MINHARV  -      5B             | * 0 0 0
SPECPREF -      0 50           | * *
SPLEAVE  -      2              | * 1
TCONDMLT -      1              | * 0 0 0 0
YARDLOSS -      .5 .5          | * * 1
PRUNE    -      2 8H           | * * 0.5 0 0 99c
BAIMULT  -      0              | * 1
HTGMULT  -      0              | * 1
REGHMULT -      0              | * 1
REGDMULT -      0              | * 1
MORTMULT -      0 1.5          | * * 0 999d
FIXMORT  -      0 .5           | * * 0 999d 0 0
FIXDG    -      0 1.5          | * * 0 999d
FIXHTG   -      0 1.5          | * * 0 999d
FIXCW    -      0 1.5          | * * 0 999c
HTGSTOP  -      0 0 60H .5     | * * * * 1 0
TOPKILL  -      0 0 60H .5     | * * * * 0 0
CRNMULT  -      0 .7           | * * 0 0 0
CRNMULT  -      0              | * 1 0 0 0
SETSITE  -      0 150B         | * * 0 0 0 0
RESETAGE -      40             | *
CCADJ    -      .7             | *
PRMFROST -      1              | *                                | =AK
FERTILIZ -      200            | * 0 0 1
MCDEFECT -      0 .05 .1 .15 .2 .25 | * * * * * *
BFDEFECT -      0 .05 .1 .15 .2 .25 | * * * * * *
SALVSP   FMIN   2              | * 0
MOISTURE FMIN   4 4 5 10 15 65 | * * * * * * 65
SIMFIRE  FMIN   .              | 20W 1 70C 1 100 1
FLAMEADJ FMIN   2              | * -1H -1
SALVAGE  FMIN   4D             | * 999b 5 1 0.9 0
PILEBURN FMIN   1              | * 70 10 80 0
PILEBURN FMIN   2              | * 100 30 60 0
FUELTRET FMIN   1              | * 1 -1
DROUGHT  FMIN   5              | *
FUELMOVE FMIN   6 9            | * * 0 0 9999F 0
FUELMODL FMIN   8              | * 1
DEFULMOD FMIN   8              | * -1v -1v -1v -1v -1l -1l -1l -1l -1H -1 -1v -1l
FIRECALC FMIN   1              | * 2 2000v 1800v 1500v 0.1q 0.75q 8000k
FMODLIST FMIN   8              | * -1
FMORTMLT FMIN   .5             | * 0 0 999b
PLANT    ESTAB  2 300T         | * * 100 0 0 0                    | IE
NATURAL  ESTAB  2 300T         | * * 100 0 0 0                    | IE
SPECMULT ESTAB  0 2            | * *                              | IE
HTADJ    ESTAB  0 2H           | * *                              | IE
SPROUT   ESTAB  .              | 0 1 1 0 999c                     | IE
STOCKADJ ESTAB  .5             | *                                | =IE BC
MORTMULT CLIMATE 0 .5 .9       | * * *                           | =IE
AUTOESTB CLIMATE 40 200 4      | * * *                           | =IE
GROWMULT CLIMATE 0 .5          | * *                             | =IE
MXDENMLT CLIMATE .5            | *                               | =IE
"""
@testset "short PARMS lists" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "tiered"); STAND = Dict("SN" => ("200267456010854", 2002), "IE" => ("3027007010690", 1996), "NE" => ("9740818010661", 1993),
        "AK" => ("10709344010497", 1996), "TT" => ("5397515010690", 2005), "UT" => ("42642675010690", 2010), "BC" => ("YSM029-271", 2018), "ON" => ("64767919010661", 1999))
    unit = Dict('D' => 2.54, 'H' => .3048, 'B' => .2295684, 'T' => 2.4710538, 'R' => .2295684, 'W' => 1.609, 'F' => 2.2417, 'v' => 3.28084, 'q' => 16.018378, 'k' => 2.326, 'l' => 4.882408)
    num(x) = isinteger(x) ? string(Int(x)) : string(round(x; sigdigits = 8))
    "A number of the table in the units of the card."
    function value(t, v)
        u = t[end]; isletter(u) || return t
        x = parse(Float64, t[1:end-1]); v in ("BC", "ON") || return t[1:end-1]; on = v == "ON"
        num(u == 'd' ? (on ? x : x * 2.54) : u == 'b' ? x * 2.54 : u == 'c' ? x : u == 'h' ? (on ? x : x * .3048) : u == 'x' ? (on ? x * .3937 * .3048 : x * .3048) :
            u == 'S' ? (on ? x * .3937 : x) : u == 'C' ? (x - 32) / 1.8 : x * unit[u])
    end
    only = Regex(get(ENV, "SHORT_PARMS_ONLY", ""))
    cell(x) = x === missing || x === nothing ? "N" : x
    function tables(p)
        isfile(p) || return Any[]
        db = SQLite.DB(p); out = Any[]
        for t in sort!([String(r[1]) for r in DBInterface.execute(db, "select name from sqlite_master where type='table'")])
            t in ("FVS_Cases", "FVS_Error", "FVS_InvReference", "sqlite_sequence") && continue
            cols = [String(r.name) for r in DBInterface.execute(db, "pragma table_info($t)") if String(r.name) != "CaseID"]
            append!(out, [Any[t; [cell(r[k]) for k in 1:length(cols)]] for r in DBInterface.execute(db, "select " * join(("\"$c\"" for c in cols), ',') * " from $t order by rowid")])
        end
        close(db); return out
    end
    climate = split(read(joinpath(@__DIR__, "..", "harness", "sweep", "climate.json"), String), '"')      # header, and the attributes of two years
    head, r1, r2 = climate[findfirst(startswith("Stand_ID"), climate)], filter(x -> count(',', x) > 50 && !startswith(x, "Stand_ID"), climate)[1:2]...
    card(k, f) = rstrip(rpad(k, 10) * join(lpad.(f, 10)))
    "The summary, the tables and the activities done of a run with this card."
    function run(v, kw, packet, line; before = String[], name = "")
        cn, y = STAND[v]; met = v in ("BC", "ON"); u(x, c) = value("$x$c", v); L = ["STDIDENT", cn, "DATABASE", "DSNOUT", "out.db", "DSNIN", "stands.db", "STANDSQL",
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "ENDSQL", "TREESQL", "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "ENDSQL", "SUMMARY", "TREELIDB", "CUTLIDB",
            "FUELSOUT", "MORTREDB", "BURNREDB", "POTFIRDB", "SNAGSUDB", "END", "NUMCYCLE           3", "NOAUTOES", "TREELIST           0", "CUTLIST            0"]
        append!(L, before)
        kw == "THINPT" && push!(L, card("SETPTHIN", [y, 1, 1]))
        kw == "FMODLIST" && push!(L, "FMIN", card("FIRECALC", [y, 1]), "END")                 # the only logic that reads it (fmcfmd2.f)
        packet == "-" || push!(L, packet); isempty(line) || push!(L, line)
        packet == "CLIMATE" && append!(L, ["CLIMDATA", "CGCM3_A2", "*", head, "$cn,CGCM3_A2,1990,$r1", "$cn,CGCM3_A2,2100,$r2", "-999"]); packet == "-" || push!(L, "END")
        kw == "SETPTHIN" && push!(L, card("THINPT", [y, u(60, 'B')]))
        startswith(kw, "THIN") || kw == "SETPTHIN" || push!(L, card("THINBBA", [y, u(70, 'B'), 1, 0, 999, 0, 999]), card("THINDBH", [y + 20, u(4, 'D'), 999, .7, 0, 0, 0]))
        append!(L, ["FMIN", "FUELOUT", "MORTREPT", "BURNREPT", "POTFIRE", "SNAGSUM"]); kw == "SIMFIRE" || push!(L, card("SIMFIRE", [y + 10, u(8, 'W'), 2, u(70, 'C'), 1, 80, 1]))
        mktempdir() do d
            write(joinpath(d, "s.key"), join([L; "END"; "ECHOSUM"; "PROCESS"; "STOP"], '\n') * '\n'); cp(joinpath(dir, lowercase(v), "stands.db"), joinpath(d, "stands.db"))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(v)), stdout = devnull), d)
            keys = get(ENV, "SHORT_PARMS_KEYS", ""); isempty(name) || isempty(keys) || cp(d, joinpath(mkpath(keys), name); force = true)      # for a comparison with FVS
            rpt = readlines(joinpath(d, "s.out"))
            acts = [parse.(Float64, split(m[1])) for l in rpt for m in eachmatch(Regex("^ +[A-Z]+ +$(kw) +\\d+  (?:DONE IN +\\d+|DELETED OR CANCELED)([ 0-9.-]*)\$"), l)]
            (; sum = [l for l in eachline(joinpath(d, "s.sum")) if !startswith(l, "-999")], tab = tables(joinpath(d, "out.db")), acts, done = count(contains(Regex("^ +[A-Z]+ +$(kw) +\\d+  DONE IN")), rpt), msg = filter(l -> occursin(r"AS BLANK|IS NOT DONE|NOT VALID FOR|FVS\d\d ERROR", l), rpt))
        end
    end
    near(a, b, tol) = a isa Real && b isa Real ? isapprox(a, b; rtol = tol, atol = tol) : a == b
    same(a, b, tol) = length(a) == length(b) && all(length(x) == length(y) && all(near.(x, y, tol)) for (x, y) in zip(a, b))
    for l in split(chomp(_SPL), '\n')
        q = strip.(split(l, '|')); kw, packet, need... = split(q[1]); def = split(q[2]); need = need == ["."] ? String[] : need; more = length(q) > 2 ? q[3] : ""
        for v in (startswith(more, "=") ? split(more[2:end]) : ["SN"; split(more); any(t -> isletter(t[end]), [need; def]) || kw in ("MINHARV",) ? ["BC", "ON"] : String[]])
            name = "$v $kw $(join(need, ' '))"; occursin(only, name) || continue; y = STAND[v][2]; met = v in ("BC", "ON"); f = value.(need, v); kw == "PILEBURN" && (name *= " type")
            d = kw == "MINHARV" && !met ? [def; "0"] : def; full = [i <= length(f) ? f[i] : value(x, v) for (i, x) in enumerate(d)]
            short = isempty(f) ? full[1:1] : f; list(x) = (t = card(kw, [y]) * "  PARMS(" * join(x, ',') * ")"; length(t) < 80 ? t : (i = findprev(',', t, 70); t[1:i] * "&\n" * t[i+1:end]))
            kw in ("FIXCW", "FLAMEADJ", "MOISTURE") && (y += 10)                                 # in the year of the fire, and (the inventory's crown widths are computed before a list has values: opeval.f, cycle 0)
            plain = card(kw, [y; kw == "SETSITE" ? ["", f[2]] : f]) * (kw in ("THINQFA", "FUELMODL", "DEFULMOD") ? "\n" : "")
            P, S, F = run(v, kw, packet, plain), run(v, kw, packet, list(short)), run(v, kw, packet, list(full)); tol = met ? 2e-4 : 0.0
            ok = (S.sum == F.sum || met) && same(S.tab, F.tab, tol) && (kw == "FUELMODL" || same(S.acts, F.acts, met ? 2e-4 : 0.0)) && (S.sum == P.sum || met) && same(S.tab, P.tab, tol) &&
                 (kw in ("DEFULMOD", "FUELMODL") || same(S.acts, P.acts, met ? 2e-4 : 1e-4)) && length(S.sum) == 4
            a, b = length(short) + 2, length(full) + 1; msg = a > b || kw == "FUELMODL" ? String[] :
                a == b ? ["FIELD$(lpad(a, 3)) HAS NO VALUE AND IS TAKEN AS BLANK."] : ["FIELDS$(lpad(a, 3)) TO$(lpad(b, 3)) HAVE NO VALUE AND ARE TAKEN AS BLANK."]
            ok &= isempty(P.msg) && isempty(F.msg) && strip.(S.msg) == msg
            ok || println(name, ": acts ", P.acts, S.acts, F.acts, " msg ", P.msg, S.msg, F.msg, " sum ", S.sum == F.sum, S.sum == P.sum, " tab ", same(S.tab, F.tab, tol), same(S.tab, P.tab, tol), length(S.sum))
            isempty(S.acts) && println(name, ": not done")
            @testset "$name" begin @test ok end
            later = [card("COMPUTE", [y + 90]), "ZZ = 1", "END"]; id = "$(v)_$(kw)_$(packet == "-" ? "" : packet)$(length(need))"      # ZZ has no value in this run
            U = run(v, kw, packet, list([full[1:end-1]; "ZZ"]); before = later, name = id * "_list")
            N = run(v, kw, packet, kw == "SPROUT" ? card(kw, [y + 90]) : ""; before = later, name = id * "_none")                         # (any SPROUT card switches sprouting on)
            read = !((v, kw) in (("IE", "SPROUT"), ("BC", "SPROUT"), ("BC", "STOCKADJ")))                                              # not fetched in these runs, in FVS neither
            bad = U.sum == N.sum && same(U.tab, N.tab, 0.0) && U.done == 0 && any(contains("FVS21 ERROR"), U.msg) == read && isempty(N.msg)
            bad || println(name, " without a value: done ", U.done, " msg ", U.msg, N.msg, " sum ", U.sum == N.sum, " tab ", same(U.tab, N.tab, 0.0))
            @testset "$name, without a value" begin @test bad end
        end
    end
    for (kw, packet, x, n, k) in (("MCDEFECT", "-", "0,.05", 2, 6), ("BFDEFECT", "-", "0,.05,.1", 3, 6), ("MORTMULT", "CLIMATE", "0,.5", 2, 3), ("AUTOESTB", "CLIMATE", "40", 1, 3), ("GROWMULT", "CLIMATE", "0", 1, 2),
                                  ("SPECPREF", "-", "1", 1, 2), ("PLANT", "ESTAB", "1", 1, 2), ("HTADJ", "ESTAB", "1", 1, 2), ("SPECMULT", "ESTAB", "1", 1, 2), ("SETPTHIN", "-", "1", 1, 2))
        v = kw == "HTADJ" || packet == "CLIMATE" ? "IE" : "SN"; occursin(only, "$v $kw few") || continue; r = run(v, kw, packet, card(kw, [STAND[v][2]]) * "  PARMS($x)")      # too few: no activity, and the report says so
        @testset "$v $kw few" begin
            @test isempty(r.acts) && any(contains("THE LIST HAS$(lpad(n, 3)) VALUES, THE KEYWORD NEEDS$(lpad(k, 3)). THE ACTIVITY IS NOT DONE."), r.msg) && any(contains("FVS04 ERROR"), r.msg)
        end
    end
    if occursin(only, "SN THINRDSL")                                                       # NE only, with a list as without (initre.f:13600-13618)
        r = run("SN", "THINRDSL", "-", card("THINRDSL", [STAND["SN"][2]]) * "  PARMS(40)")
        @testset "SN THINRDSL" begin @test isempty(r.acts) && any(contains("THIS KEYWORD IS NOT VALID FOR THIS VARIANT. KEYWORD IGNORED."), r.msg) end
    end
end
