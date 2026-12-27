# The insect models FVSjl rejects: BMIN (the Westwide pine beetle, which needs the landscape model), and every model in a variant no FVS
# program linked it in (errgro.jl linked_insects). Each raises FVS11 and changes nothing. Live parity of the stubs: test_kwmethods wc_dftm.
using Test, FVSjl

@testset "insect models rejected" begin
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
    s, rows = run("bmin", "BMIN\nMAINOUT\nEND\n")
    @test n11(s) == 1 && s.wwpb === nothing
    @test rows == plain
    @test run("bmin_on", "BMIN\nMAINOUT\nEND\n"; on = true)[1].wwpb !== nothing
    @test run("bmin_off", "BMIN\nMAINOUT\nEND\n")[1].wwpb === nothing          # the switch does not outlive its block
    # What docs/patches/insects_*.patch repairs is accepted (compared with FVS in integration/test_insects_repaired.jl)
    s, _ = run("dftm", "DFTM\nMANSTART\nEND\n");                    @test n11(s) == 0 && s.dftm !== nothing
    s, _ = run("popdyn", "MPB\nMPBSTART         1.0\nPOPDYN\nEND\n"); @test n11(s) == 0 && s.mpb.lpopdy
    s, _ = run("setprbio", "WSBW\nSETPRBIO         1.0       0.0       0.0      50.0\nEND\n")
    @test n11(s) == 0 && s.wsbwe !== nothing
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
