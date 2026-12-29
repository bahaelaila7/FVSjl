# Cases found while going through the issues, pull requests and source of fvs-modern (Aaron R. Weiskittel and contributors, University of
# Maine; https://github.com/advanced-forestry-systems/fvs-modern, doi:10.5281/zenodo.19802673), and our own finds on the way. Who raised
# what: docs/FVS_SOURCE_BUGS.md, "Faults found through the fvs-modern repository".
# Goldens: test/fixtures/fvsmodern/make_goldens.py. The cases marked CRASH there stop the live oracle with SIGFPE; their
# goldens come from the same source with the guards of docs/patches/livecrash_{htdbh_inverse_west,smhtgf_effage}.patch
# (ca_CP: live finishes on a read past a table; livecrash_r6vol1_table_end.patch).
using Test, FVSjl

@testset "fvs-modern cases vs FVS" begin
    fx = joinpath(@__DIR__, "..", "fixtures", "fvsmodern")
    body(x) = [rstrip(l) for l in split(x, '\n') if !startswith(l, "-999") && !isempty(strip(l))]
    num(x) = x === missing || x === nothing ? "" : x isa AbstractString ? strip(x) : x isa Integer ? string(x) : string(reinterpret(UInt32, Float32(x)); base = 16)
    gold(x) = isempty(x) ? "" : occursin(r"^-?\d+$", x) ? x : string(reinterpret(UInt32, Float32(parse(Float64, x))); base = 16)
    function run_case(name)
        dir = mktempdir()
        for e in (".key", ".tre"); cp(joinpath(fx, name * e), joinpath(dir, name * e)); end
        cd(dir) do
            sum = FVSjl.run_keyfile(name * ".key"; variant = FVSjl.variant_from_code(uppercase(name[1:2])))
            sql = joinpath(fx, name * ".csv")
            rows = isfile(sql) ? [[num(r[i]) for i in 1:length(r)] for r in FVSjl.DBInterface.execute(FVSjl.SQLite.DB("OUT.db"), readline(sql))] : nothing
            (body(sum), rows)
        end
    end
    function check(name)
        sum, rows = run_case(name)
        @test sum == body(read(joinpath(fx, name * ".sum"), String))
        rows === nothing && return
        g = [[strip(c, '\'') for c in split(l, ',')] for l in readlines(joinpath(fx, name * ".csv"))[2:end]]
        @test rows == [[gold(c) for c in r] for r in g]
    end

    @testset "tree at the asymptote of the height-diameter curve: $n" for n in ("bm_DF", "ca_BO", "oc_BO", "ec_OH", "nc_MA", "nc_BO",
                                                                                "so_WA", "ws_WB", "on_RN", "tt_BI", "ut_BI")
        check(n)
    end
    @testset "tree above its site curve (SMHTGF effective age): $n" for n in ("bm_WP", "ec_WP", "so_WP", "so_RC"); check(n); end
    @testset "DGSM of the previous tree when DK or DKK is negative: $n" for n in ("nc_stout0", "nc_stout16", "nc_stout30", "nc_stout38", "ak_stout21"); check(n); end
    @testset "OP: red alder on the Siuslaw takes the NSVB equation"          begin check("op_RA") end
    @testset "red alder on the Siuslaw with its own board-foot stump and top: $n" for n in ("op_RAbf", "pn_RAbf"); check(n); end
    @testset "ON: a stand without a forest type group is nonstocked (5, 5)"  begin check("on_CH") end
    @testset "OP: tree codes without an OP species overwrite ITYPE: $n" for n in ("op_WA", "op_352", "op_OT"); check(n); end
    @testset "knobcone pine crown width (`**` across the continuation): $n" for n in ("pn_KP", "ca_KP"); check(n); end

    @testset "default DBH cap: a tree that reaches 999 in dies: $n" for n in ("ca_DG", "oc_DG"); check(n); end
    @testset "PN, WC: the code of the unused slots, `__`, is no species: $n" for n in ("pn_unused", "wc_unused"); check(n); end
    @testset "MORTMSB among trees of the same DBH (IND of the first cycle): $n" for n in ("nc_msbtie", "on_msbtie"); check(n); end
    @testset "BM: trees of the same DBH in a stand with a dead tree (IND of the first cycle)" begin check("bm_deadtie") end
    @testset "r6vol1: logs beyond the end of the Scribner table" begin
        check("ca_CP")
        # 120 in is the last diameter (entry 126); 121-126 read the entries of 8-ft logs, as live; beyond 126 the 120-in factor
        @test FVSjl._r6_iftr.([126, 127, 132, 133, 400]) == [695011, 1160, 3749, 695011, 695011]
    end

    @testset "curtis_arney_dbh and smhtgf_effage at the edges" begin
        p2, p3, p4 = 100f0, 5f0, -0.5f0
        ref(h) = FVSjl.fexp((FVSjl.flog((FVSjl.flog(h) - FVSjl.flog(p2)) / (-1f0 * p3)) * 1f0) / p4)
        @test all(h -> FVSjl.curtis_arney_dbh(h, p2, p3, p4) === ref(h), (1f0, 20f0, 80f0, 99.9f0))
        @test all(h -> FVSjl.curtis_arney_dbh(h, p2, p3, p4) === -1f0, (p2, nextfloat(p2), 1f6))
        @test FVSjl.smhtgf_effage(0.5f0, -0.02f0) === FVSjl.flog(0.5f0) / -0.02f0
        @test FVSjl.smhtgf_effage(0f0, -0.02f0) === FVSjl.smhtgf_effage(-0.1f0, -0.02f0) === 100f0
    end
end
