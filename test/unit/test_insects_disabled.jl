# The insect models FVSjl rejects by default (errgro.jl disabled_insect_keywords): DFTM and BMIN whole, POPDYN in MPB, GENDEFOL and
# SETPRBIO in WSBW; and every model in the variants no FVS program linked it in (errgro.jl linked_insects). Each raises FVS11 and changes nothing; with_disabled_insects switches them on. Live parity of the DFTM stub: test_kwmethods wc_dftm.
using Test, FVSjl

@testset "insect models rejected by default" begin
    fx = joinpath(@__DIR__, "..", "fixtures", "kwmethods"); d = mktempdir()
    cp(joinpath(fx, "wc_stands.db"), joinpath(d, "wc_stands.db"))
    base = read(joinpath(fx, "wc_dftm.key.in"), String)
    blk = r"DFTM\n.*?END\n"s
    function run(name, block; on = false, variant = FVSjl.SouthCentralOregon())   # SO had all of MPB, WSBW and DFTM
        key = joinpath(d, "$name.key"); out = joinpath(d, "$name.db")
        write(key, replace(replace(base, blk => block; count = 1), "@OUT@" => out))
        f() = cd(d) do                                   # DSNin is read relative to the working directory
            s = first(FVSjl.each_stand(key; variant))
            sum = FVSjl.run_keyfile(key; variant, date = "x", time = "x")
            (s, filter(l -> !startswith(l, "-999"), split(sum, '\n')))
        end
        on ? FVSjl.with_disabled_insects(f) : f()
    end
    n11(s) = count(startswith("FVS11"), s.control.error_msgs)
    s0, plain = run("plain", "")
    @test n11(s0) == 0
    for (name, block) in ("dftm" => "DFTM\nMANSTART\nEND\n", "bmin" => "BMIN\nMAINOUT\nEND\n",
                          "gendefol" => "WSBW\nGENDEFOL         1.0\nEND\n",
                          "setprbio" => "WSBW\nSETPRBIO         1.0       0.0       0.0      50.0\nEND\n")
        s, rows = run(name, block)
        @test n11(s) == 1
        @test s.dftm === nothing && s.wwpb === nothing
        @test rows == plain
    end
    @test !run("gd", "WSBW\nGENDEFOL         1.0\nEND\n")[1].wsbwe.lbudl
    s, rows = run("popdyn", "MPB\nMPBSTART         1.0\nPOPDYN\nEND\n")
    @test n11(s) == 1 && !s.mpb.lpopdy
    @test rows == run("mpb", "MPB\nMPBSTART         1.0\nEND\n")[2]
    son, _ = run("dftm_on", "DFTM\nMANSTART\nEND\n"; on = true)
    @test son.dftm !== nothing && n11(son) == 0
    @test run("dftm_off", "DFTM\nMANSTART\nEND\n")[1].dftm === nothing       # the switch does not outlive its block
    # A model the variant never had: FVS11 and the block goes to the base reader, FVS01 for each of its names (exdfb.f, exmpb.f, exbrus.f);
    # the budworm's stub (exbudl.f) gives no FVS11. MEASURED FVSie_up, FVSwc_up.
    n01(s) = count(startswith("FVS01"), s.control.error_msgs)
    for (v, name, block, e11, e1) in ((FVSjl.SouthCentralOregon(), "dfb", "DFB\nMANSTART\nMANSCHED           2\nEND\n", 1, 3),
                                      (FVSjl.WestCascades(), "mpb", "MPB\nMPBSTART         1.0\nEND\n", 1, 2),
                                      (FVSjl.WestCascades(), "brust", "BRUST\nDEVFACT\nEND\n", 1, 2),
                                      (FVSjl.WestCascades(), "wsbw", "WSBW\nDEFOL              1.\nEND\n", 0, 2))
        key = joinpath(d, "un_$name.key"); write(key, "STDIDENT\nUNLINKED\nNOTREES\nNUMCYCLE         1.0\n" * block * "PROCESS\nSTOP\n")
        s = first(FVSjl.each_stand(key; variant = v))
        @test (n11(s), n01(s)) == (e11, e1)
        @test s.dfb === nothing && s.mpb === nothing && s.wpbr === nothing && s.wsbwe === nothing
    end
end
