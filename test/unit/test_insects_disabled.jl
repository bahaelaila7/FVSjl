# The insect models FVSjl rejects by default (errgro.jl disabled_insect_keywords): DFTM and BMIN whole, POPDYN in MPB, GENDEFOL and
# SETPRBIO in WSBW. Each raises FVS11 and changes nothing; with_disabled_insects switches them on. Live parity of the DFTM stub: test_kwmethods wc_dftm.
using Test, FVSjl

@testset "insect models rejected by default" begin
    fx = joinpath(@__DIR__, "..", "fixtures", "kwmethods"); d = mktempdir()
    cp(joinpath(fx, "wc_stands.db"), joinpath(d, "wc_stands.db"))
    base = read(joinpath(fx, "wc_dftm.key.in"), String)
    blk = r"DFTM\n.*?END\n"s
    function run(name, block; on = false)
        key = joinpath(d, "$name.key"); out = joinpath(d, "$name.db")
        write(key, replace(replace(base, blk => block; count = 1), "@OUT@" => out))
        f() = cd(d) do                                   # DSNin is read relative to the working directory
            s = first(FVSjl.each_stand(key; variant = FVSjl.WestCascades()))
            sum = FVSjl.run_keyfile(key; variant = FVSjl.WestCascades(), date = "x", time = "x")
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
end
