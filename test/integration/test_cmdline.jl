# test_cmdline.jl — the command line of FVS (cmdline.f, filopn.f, main.f90), its stop points and the restart (src/api/session.jl) vs FVS{v}_up.
# Cases and goldens: test/fixtures/cmdline/make_goldens.py. The runs cover thinnings, a fire with its reports, planting, sprouting, COMPUTE and IF with
# random numbers, open database tables, two stands a file, English and metric units. CMDLINE=<regex> runs a part of the stops and commands.

using Test, FVSjl, SQLite, SHA
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))

const _CL_DIR = joinpath(@__DIR__, "..", "fixtures", "cmdline")
const _CL_GOLD = rg_gold(joinpath(_CL_DIR, "tables.sha256"))
const _CL_RE = Regex(get(ENV, "CMDLINE", "."))
const _CL_CASES = sort([f[1:end-7] for f in readdir(_CL_DIR) if endswith(f, ".key.in")])
_cl_gz(f) = read(`gzip -dc $(joinpath(_CL_DIR, f * ".gz"))`, String)
_cl_mask(t) = rg_mask(replace(t, r"RV:\S+" => "RV:#", r" \d{8}(?= +\d+ *$)"m => "#"))
_cl_srt(t) = sort(split(t, '\n'))

# FVS prints an empty line where it uses list-directed output; blank lines at the end of the terminal text are not compared.
"Runs the program in `dir`: (exit status, terminal text)."
function _cl_run(dir, v, args; ask = "")
    f = tempname(); rc = 0
    cd(dir) do
        open(f, "w") do io
            redirect_stdio(stdout = io, stderr = devnull) do
                rc = fvs_main(args; variant = variant_from_code(uppercase(v)), ask = IOBuffer(ask))
            end
        end
    end
    return rc, rstrip(_cl_mask(read(f, String)), '\n')
end
function _cl_setup(case; key = "s.key", edit = identity)
    d = mktempdir(); v = case[1:2]; mkpath(dirname(joinpath(d, key)))
    write(joinpath(d, key), edit(read(joinpath(_CL_DIR, "$case.key.in"), String)))
    write(joinpath(d, "s.db"), read(joinpath(_CL_DIR, "..", "tiered", v, "stands.db")))
    return d, v
end
_cl_file(d, f) = (p = joinpath(d, f); isfile(p) ? _cl_mask(read(p, String)) : "")
function _cl_tables(d, case)
    db = SQLite.DB(joinpath(d, "out.db"))
    r = [t => rg_table_hash(db, t) for (t, _) in _CL_GOLD[case]]; SQLite.close(db)
    return r
end
"What differs between the files in `d` and those of FVS's run without a stop; the order of the lines counts when `ordered`."
function _cl_diff(d, case; ordered = true)
    bad = String[]; g = ordered ? identity : _cl_srt
    for k in ("out", "sum", "trl")
        (k == "sum" ? identity : g)(_cl_file(d, "s.$k")) == (k == "sum" ? identity : g)(_cl_gz("$case.$k")) || push!(bad, k)
    end
    for (a, b) in zip(_cl_tables(d, case), _CL_GOLD[case]); a == b || push!(bad, a[1]); end
    return bad
end

@testset "command line, stop points and restart vs FVS{v}_up" begin
    @test length(_CL_CASES) == 6
    @testset "run of $case" for case in _CL_CASES
        d, v = _cl_setup(case); (rc, scr) = _cl_run(d, v, ["--keywordfile=s.key"])
        (rc0, scr0) = split(_cl_gz("$case.scr"), '\n'; limit = 2)
        @test (rc, scr) == (parse(Int, rc0), rstrip(scr0, '\n'))
        @test _cl_diff(d, case) == []
    end

    # The restarted run gives what the run without a stop gives, also where FVS loses something of its state. The report has the parts of the stands in
    # another order; where FVS's own report is complete, it is the same.
    blocks = split(_cl_gz("stops.txt"), "\$ "; keepempty = false)
    @test length(blocks) == 28
    @testset "stop $(first(split(b, '\n')))" for b in filter(b -> occursin(_CL_RE, first(split(b, '\n'))), blocks)
        (hd, rcs, same, out, txt) = split(b, '\n'; limit = 5)
        (case, code, year) = split(hd); (scr1, scr2) = split(txt[3:end], "\n>\n"); s = split(same)[2:end]
        d, v = _cl_setup(case)
        r1 = _cl_run(d, v, ["--keywordfile=s.key", "--stoppoint=$code,$year,st.fvs"])
        r2 = _cl_run(d, v, ["--restart=st.fvs"])
        g1, g2 = parse.(Int, split(rcs)[2:3])
        @test r1 == (g1, rstrip(scr1, '\n'))
        g2 >= 0 && @test r2[1] == g2
        s[2] == "1" && @test r2[2] == rstrip(scr2, '\n')
        if case == "ie_nostop" && occursin("FVS turned off", r1[2])                                 # the example tree table is on in the run without a stop
            @test setdiff(_cl_srt(_cl_file(d, "s.out")), _cl_srt(_cl_gz("$case.out"))) == []
            @test _cl_file(d, "s.sum") == _cl_gz("$case.sum")
        else
            @test _cl_diff(d, case; ordered = false) == []
        end
        out == "out -" || @test bytes2hex(sha256(_cl_file(d, "s.out"))) == split(out)[2]
    end

    @testset "command $(first(split(b, '\n')))" for b in filter(b -> occursin(_CL_RE, first(split(b, '\n'))), split(_cl_gz("commands.txt"), "\$ "; keepempty = false))
        (hd, rc, files, txt) = split(b * "\n", '\n'; limit = 4)
        (case, key, args, ask) = split(hd, '|'); d, v = _cl_setup(case; key = String(key)); before = readdir(d)
        a = isempty(args) ? String[] : String.(split(args, ' '))
        g = parse(Int, split(rc)[2])
        if occursin("Fortran runtime error", txt)
            @test_throws ErrorException _cl_run(d, v, a)
            continue
        end
        r = _cl_run(d, v, a; ask = replace(String(ask), "\\n" => "\n"))
        if g == 124                                                                                   # FVS never ends; FVSjl asks for the file name
            @test r[1] == 20 && occursin("ENTER KEYWORD FILE NAME", r[2]); continue
        end
        @test r == (g, rstrip(txt, '\n'))
        # FVS leaves the scratch file of the regeneration report when it stops
        @test filter(f -> !(f in before) && !startswith(f, "fort."), readdir(d)) == filter(f -> !endswith(f, "_RegenRpt.txt"), split(files)[2:end])
    end
end

@testset "the session: pauses without a file, and what a restart file must be" begin
    d, v = _cl_setup("ie_fire"); IE = variant_from_code("IE")
    quiet(f) = redirect_stdio(f; stdout = devnull)
    cd(d) do
        ses = FvsSession(; variant = IE)
        @test fvsGetRtnCode(ses) == -1
        @test quiet(() -> fvsSetCmdLine(ses, "--keywordfile=s.key")) == 0
        @test fvsGetKeywordFileName(ses) == "s.key" && fvsGetKeywordFileName(ses, 3) == "s.k"
        fvsSetStoppointCodes(ses, -1, 0)
        @test fvsGetStoppointCodes(ses) == (-1, 0)
        seen = Tuple{Int,Int}[]; n = 0
        while quiet(() -> fvs_step!(ses)) == 0
            push!(seen, (fvsGetRestartCode(ses), Int(fvs_stand(ses).control.cycle))); n += 1
            n > 200 && break
        end
        # every stop point of every cycle, then the end of the stand
        cyc(n) = [(7, 0); [(k, c) for c in 0:n-1 for k in 1:6]; (100, n)]
        @test first.(seen) == first.([cyc(5); cyc(4)])
        @test fvsGetRtnCode(ses) == 2 && fvsGetRestartCode(ses) == 0
        @test _cl_diff(d, "ie_fire") == []                                  # and the pauses change nothing
        @test fvsRestartLastStand(ses) == 1                                 # it did not come from a restart file
    end
    # a stand stored and read twice
    d, v = _cl_setup("ie_plain")
    cd(d) do
        _cl_run(d, v, ["--keywordfile=s.key", "--stoppoint=2,2012,st.fvs"])
        ses = FvsSession(; variant = IE)
        @test quiet(() -> fvsSetCmdLine(ses, "--restart=st.fvs")) == 0
        @test quiet(() -> fvs_step!(ses)) == 0 && fvsGetRestartCode(ses) == -2      # read, not yet continued
        t0 = copy(fvs_stand(ses).trees.dbh)
        @test quiet(() -> fvs_step!(ses)) == 0 && fvsGetRestartCode(ses) == 100
        t1 = copy(fvs_stand(ses).trees.dbh)
        @test fvsRestartLastStand(ses) == 0 && fvs_stand(ses).trees.dbh == t0 != t1
        @test quiet(() -> fvs_step!(ses)) == 0 && fvs_stand(ses).trees.dbh == t1    # goes on at once (cmdline.f:308-310)

        b = read("st.fvs"); m = ncodeunits(FVSjl._RESTART_MAGIC)
        write("old.fvs", [b[1:m+8]; b[m+9] ⊻ 0x01; b[m+10:end]]); write("not.fvs", "something else"); write("cut.fvs", b[1:end÷2]); write("none.fvs", "")
        for (f, code, msg) in (("old.fvs", 20, "written by another version"), ("not.fvs", 20, "not a restart file of FVSjl"), ("none.fvs", 0, "Premature end of data"),
                               ("cut.fvs", 0, "Premature end of data"))
            (rc, scr) = _cl_run(d, v, ["--restart=$f"])
            @test (f, rc, occursin(msg, scr)) == (f, code, true)
        end
    end
    @test startswith(fvsGetVersion(), "5fa2d247")
    @test first.(split.(split(fvsGetBuildInfo(), '\n'), ':')) == ["Version", "Org", "Remote", "Branch", "Commit", "Date"]
end

module _FvsRunner; include(joinpath(@__DIR__, "..", "..", "bin", "fvsjl-run.jl")); end

# base/filopn.f:296, base/intree.f:170, vbase/sumout.f:102: FVS cuts the last letter of a keyword file's name without ".k" (docs/patches/filopn_name_without_extension.patch).
@testset "a keyword file without extension: names of the output files, and the tree file" begin
    T = joinpath(_CL_DIR, "..", "timeint5"); k = "akt01_t5.key"
    d = mktempdir(); e = mktempdir()
    for (x, key) in ((d, "stand"), (e, "stand.key")); cp(joinpath(T, k), joinpath(x, key)); cp(joinpath(T, splitext(k)[1] * ".tre"), joinpath(x, "stand.tre")); end
    @test _cl_run(d, "ak", ["--keywordfile=stand"])[1] == _cl_run(e, "ak", ["--keywordfile=stand.key"])[1]
    @test setdiff(readdir(d), ["stand"]) == setdiff(readdir(e), ["stand.key"]) && "stand.sum" in readdir(d) && !any(startswith("stan."), readdir(d))
    @test _cl_file(d, "stand.sum") == _cl_file(e, "stand.sum") && parse(Int, split(first(filter(l -> occursin(r"^\d{4} ", l), split(_cl_file(d, "stand.sum"), '\n'))))[3]) > 0
end

@testset "bin/fvsjl-run.jl and bin/FVS" begin
    d, _ = _cl_setup("ie_nostop"); root = normpath(joinpath(@__DIR__, "..", ".."))
    run_(name, args...) = (f = tempname(); g = tempname(); rc = 0;
        withenv(() -> cd(() -> open(o -> open(e -> redirect_stdio(() -> rc = _FvsRunner.main(collect(String, args)); stdout = o, stderr = e, stdin = devnull), g, "w"), f, "w"), d),
                "FVSJL_PROGRAM" => name);
        (rc, read(f, String), read(g, String)))
    out() = (o = _cl_file(d, "s.out"); rm(joinpath(d, "s.out"); force = true); rm(joinpath(d, "out.db"); force = true); o)
    want = _cl_gz("ie_nostop.out")
    # the program FVS: the variant from the name or from --variant
    r = run_("FVSie", "--keywordfile=s.key"); @test (r[1], out() == want, occursin("STOP 20", r[3])) == (20, true, true)
    r = run_("fvsjl-run.jl", "--variant", "IE", "--keywordfile=s.key"); @test (r[1], out() == want) == (20, true)
    r = run_("fvsjl-run.jl", "--keywordfile=s.key", "--variant=ie"); @test (r[1], out() == want) == (20, true)
    @test occursin("IE FVS VARIANT", run_("FVSie")[2]) && occursin("BC FVS METRIC VARIANT", run_("x", "--variant", "BC")[2]); out(); foreach(u -> rm(joinpath(d, "fort.$u"); force = true), 15:16)
    @test run_("FVSie", "--version")[1:2] == (0, fvsGetVersion() * "\n")
    r = run_("FVSie", "--keywordfile=s.key", "--stoppoint=2"); @test r[1] == 2 && occursin("error:", r[3]); out()
    # its own arguments, also under the name of a variant
    rows(t) = split(_cl_mask(t), '\n')[2:end]                                 # run_keyfile's header has no revision date
    r = run_("fvsjl-run.jl", "s.key", "--variant", "IE"); @test (r[1], rows(r[2]) == rows(_cl_gz("ie_nostop.sum"))) == (0, true)
    r = run_("FVSie", "s.key", "--output", "csv", "-o", "x.csv"); @test r[1] == 0 && startswith(read(joinpath(d, "x.csv"), String), "StandID,")
    r = run_("fvsjl-run.jl"); @test r[1] == 1 && occursin("usage:", r[3])
    @test run_("fvsjl-run.jl", "none.key")[1] == 1
    # the wrapper follows the link and passes the name on
    ln = joinpath(d, "FVSbc"); symlink(joinpath(root, "bin", "FVS"), ln); js = joinpath(d, "julia"); write(js, "#!/bin/sh\necho \"\$FVSJL_PROGRAM\" \"\$@\"\n"); chmod(js, 0o755)
    a = split(withenv(() -> read(`$ln --keywordfile=x.key`, String), "JULIA" => js))
    @test (a[1], a[end], samefile(a[end-1], joinpath(root, "bin", "fvsjl-run.jl"))) == ("FVSbc", "--keywordfile=x.key", true)
end
