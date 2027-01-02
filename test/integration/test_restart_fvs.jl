# test_restart_fvs.jl — restart files exchanged with the Fortran programs (src/io/restart_*.jl), one or more stands a variant, all stop points.
# Cases and goldens: test/fixtures/restart_fvs/make_goldens.py. RESTART_FVS=<regex> runs a part of them.
#  - FVSjl goes on from the file of FVS<v> and leaves the report, the summary and the tables FVS<v> leaves when it goes on from it.
#  - FVSjl writes the file at the same stop point. FVS<v> has gone on from that file, too, with the same result (make_goldens.py checks it); here the
#    variables of the file are compared with those of FVS's own, but for the ones that were different then.

using Test, FVSjl, SQLite, SHA
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))
include(joinpath(@__DIR__, "..", "helpers", "restart_names.jl"))

const _RF_DIR = joinpath(@__DIR__, "..", "fixtures", "restart_fvs")
_rf_gz(f) = read(`gzip -dc $(joinpath(_RF_DIR, f * ".gz"))`)
# FMD of FMPOFL: a local of FMMAIN without a value (test/harness/sweep/unset.tsv)
_rf_mask(t) = rg_mask(replace(t, r"RV:\S+" => "RV:#", r" \d{8}(?= +\d+ *$)"m => "#", r"(?<=ENTERING FMPOFL CYCLE = {2}\d IYR= \d{4} FMD=)[* \d]{4} *$"m => "#"))
_rf_file(f) = isfile(f) ? _rf_mask(read(f, String)) : ""
_rf_run(v, args) = redirect_stdio(() -> fvs_main(args; variant = variant_from_code(uppercase(v))); stdout = devnull, stderr = devnull)

"A folder with the keyword file and the stands of a case."
function _rf_case(v, stand, regime)
    T = joinpath(_RF_DIR, "..", "tiered", v); e = mktempdir(); write(joinpath(e, "s.db"), read(joinpath(T, "stands.db")))
    k = '/' in stand ? joinpath(_RF_DIR, "..", stand) : joinpath(T, "$(stand)_$regime")
    write(joinpath(e, "s.key"), replace(read(isfile("$k.key.in") ? "$k.key.in" : "$k.key", String), "\r" => "", "stands.db" => "s.db", "@DB@" => "s.db", "@OUTDB@" => "out.db", "@OUT@" => "out.db"))
    isfile("$k.tre") && write(joinpath(e, "s.tre"), read("$k.tre"))
    return e
end

@testset "restart files of FVS{v}_up, both ways" begin
    gold = rg_gold(joinpath(_RF_DIR, "tables.sha256")); re = Regex(get(ENV, "RESTART_FVS", "."))
    names = Dict(first(split(l)) => split(l)[2:end] for l in eachline(joinpath(_RF_DIR, "names.txt")))
    cases = [split(l) for l in eachline(joinpath(_RF_DIR, "cases.in")) if !startswith(l, "#")]
    @test length(cases) == length(names) == 38 && Set(c[1] for c in cases) == Set(FVSjl._RST_VARIANTS)
    @testset "$(v)_$(regime)_$code$dy" for (v, stand, regime, code, dy) in cases
        case = "$(v)_$(regime)_$code$dy"; occursin(re, case) || continue
        T = joinpath(_RF_DIR, "..", "tiered", v); d = mktempdir(); f = joinpath(d, "st.fvs")
        write(f, _rf_gz("$case.fvs")); write(joinpath(d, "s.db"), read(joinpath(T, "stands.db")))
        year = open(io -> FVSjl.read_header(io).year, f)
        @test cd(() -> _rf_run(v, ["--restart=st.fvs"]), d) in (0, 10, 20)
        # bm_crnmult: FVS forgets a CRNMULT that it carried out before the stop, FVSjl keeps it (docs/guide/RESTART_FILES.md): the summary of the run without a stop
        for k in (regime == "crnmult" ? ("sum",) : ("out", "sum")); @test _rf_file(joinpath(d, "s.$k")) == String(_rf_gz("$case.$k")); end
        db = SQLite.DB(joinpath(d, "out.db"))
        @test [t for (t, h) in get(gold, case, []) if rg_table_hash(db, t) != h] == []
        SQLite.close(db)
        # the other way
        e = _rf_case(v, stand, regime)
        cd(() -> _rf_run(v, ["--keywordfile=s.key", "--stopformat=fvs", "--stoppoint=$code,$year,st.fvs"]), e)
        @test setdiff(rf_names(f, joinpath(e, "st.fvs"), v), names[case]) == []
    end
end

# A session of the library runs FMSDIT ahead of stop point 1 (grincr.f:230), the command line after stop point 2: GROW counts the FMCROW since the fire.
@testset "a library session writes and reads the same: $v $code" for (v, stand, code, year) in (("ie", "11855985010690", 1, 2026), ("sn", "156207237010854", 2, 1989))
    (d, e) = (_rf_case(v, stand, "simfire") for _ in 1:2); a = ["--keywordfile=s.key", "--stopformat=fvs", "--stoppoint=$code,$year,st.fvs"]
    lib(args) = redirect_stdio(; stdout = devnull, stderr = devnull) do
        ses = FvsSession(; variant = variant_from_code(uppercase(v))); fvsSetCmdLine(ses, join(args, ' ')); while fvs_step!(ses) == 0; end
    end
    cd(() -> _rf_run(v, a), d); cd(() -> lib(a), e)
    @test setdiff(rf_names(joinpath(d, "st.fvs"), joinpath(e, "st.fvs"), v), ["FLIVE", "ICAGE", "TSTV1", "TSTV2", "TSTV3"]) == []      # what FMSDIT, and the loading of the test variables, leave
    r = map((args -> _rf_run(v, args), lib)) do run
        g = mktempdir(); cp(joinpath(d, "st.fvs"), joinpath(g, "st.fvs")); cp(joinpath(d, "s.db"), joinpath(g, "s.db")); cd(() -> run(["--restart=st.fvs"]), g)
        (_rf_file(joinpath(g, "s.out")), _rf_file(joinpath(g, "s.sum")))
    end
    @test r[1] == r[2] && !isempty(r[1][2])
end

# The dub flag (field 7) of a CRNMULT confines it to the crowns of the inventory that have no value (19 of the 44 trees of this stand). The file does not say that this has happened.
# FVSie gives the same with and without the stop. Year 0: a card for every cycle, it applies again in each one; 2006: the first year only.
@testset "CRNMULT with a dub flag ($date): a run with a stop = the run without one" for date in (0, 2006)
    sql(t) = "SELECT * FROM FVS_$(t)INIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\n"
    key = "STDIDENT\n11855985010690\nDATABASE\nDSNIN\ns.db\nSTANDSQL\n$(sql("STAND"))TREESQL\n$(sql("TREE"))END\nNUMCYCLE         4.0\nCRNMULT   $(lpad(date, 10))       ALL       0.7       0.0      90.0       1.0\nECHOSUM\nPROCESS\nSTOP\n"
    e = mktempdir(); write(joinpath(e, "s.db"), read(joinpath(_RF_DIR, "..", "tiered", "ie", "stands.db"))); write(joinpath(e, "s.key"), key)
    sums(args...) = (foreach(a -> cd(() -> _rf_run("ie", a), e), args); _rf_file(joinpath(e, "s.sum")))
    whole = sums(["--keywordfile=s.key"]); @test count(r"^\d{4} "m, whole) == 5
    for (code, year) in ((2, 2006), (4, 2006), (6, 2006), (2, 2016), (6, 2016)); @test sums(["--keywordfile=s.key", "--stopformat=fvs", "--stoppoint=$code,$year,st.fvs"], ["--restart=st.fvs"]) == whole; end
end

# FVS keeps the stumps of a cycle in memory only (ISHAG and the like are not in putstd.f): FVSjl says so when there are some. The stand (oaks, elm) is thinned in 2003.
@testset "stumps of the cycle of the stop" begin
    function says(code, year)
        e = _rf_case("sn", "210838699010854", "thinbba"); o = joinpath(e, "stdout.txt")
        open(io -> cd(() -> redirect_stdio(() -> fvs_main(["--keywordfile=s.key", "--stopformat=fvs", "--stoppoint=$code,$year,st.fvs"]; variant = variant_from_code("SN")); stdout = io, stderr = devnull), e), o, "w")
        return count("no place for cut stumps", read(o, String))
    end
    @test [says(c, y) for (c, y) in ((2, 2003), (5, 2003), (5, 1998))] == [0, 1, 0]
end
