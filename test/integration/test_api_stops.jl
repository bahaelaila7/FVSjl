# test_api_stops.jl — scripts of library calls in which a caller stops, reads and changes trees where FVSjl had a value of another place in the cycle, against the
# shared libraries of the repaired FVS. Goldens: test/fixtures/api_stops/make_goldens.py. API_STOPS="^(SO|OC)-" runs a part.
#   <V>-e3                                 trees added to a stand without trees, at stop points 2 and 6: density 0 in the growth equations
#   PN-43-19, NE-43-19, WS-43-16           the same, with other keywords; WS: with root disease, where RDMN2 does not run in a cycle that begins without trees
#   NC-43-3, NC-43-11, EC-43-16, BC-51-11  trees added to a stand with root disease; BC: OLDPCT of the added trees, second stand at stop point 7
#   AK-43-17, EM-43-0                      crown width in the tree lists after a change of the crown ratio or height
#   ON-43-21                               `mort` after a cut that removes nothing
#   SO-43-22                               many reads in SO; `fallyrs` are not compared there: without the fire model FVS has no values
#   SN-spm, IE-spm, BC-spm                 SPMCDBH after a thinning that is rejected (2020) and one that cuts (2030): dead, cut and residual trees; no caller
#   SO-falltimes                           fall times of dead crowns set at stop point 1 of the first cycle
#   SO-43-3                                RDMN2 before stop point 1: OLDTPA and ORMSQD of before the caller's change
#   SO-two7                                two stands of 40 cycles with root disease in one run, read at stop point 7
#   OC-k*, OC-n*, OC-c*                    crown ratios of OC at stop point 6, after a fire that kills every tree, and changed by the caller
#   NC-e4, SO-e4                           trees of a named species added to a stand without trees: average height 0 and basal area 0 in the height growth
#   NC-est                                 trees added at stop point 1 behind trees that ESTAB has planted, with root disease
#   OC-43-1                                trees added before a thinning: OLDTPA is that of the last DENSE (COVER)
#   CI-43-10, BC-51-10                     COVER after stop point 6; two TREELIST units on one file in a metric variant
#   OC-43-11                               DEBUG for all routines in a stand where ORGANON has no crown ratio for a record: a 0 in the text, and no stop
#   <V>-s6                                 trees added at stop point 6, before ESTAB and the sprouts
#   SO-e4s, NC-e4s                         a caller gives trees another species: the growth has its coefficients at once
#   IE-rust, IE-rustb                      BRUST: every third tree becomes a host at stop point 2; trees added in the second cycle
#   SO-auto, SN-auto                       THINAUTO with trees added before the thinning
using Test, FVSjl
include(joinpath(@__DIR__, "..", "helpers", "api_script.jl"))
include(joinpath(@__DIR__, "..", "helpers", "api_goldens.jl"))

const _AST_FX = joinpath(@__DIR__, "..", "fixtures", "api_stops")
function _ast_run(c)
    mktempdir() do d
        for (x, name) in ((".key", "s.key"), (".kcp", "added.kcp"), (".tre", "s.tre")); f = joinpath(_AST_FX, c * x); isfile(f) && cp(f, joinpath(d, name)); end
        write(joinpath(d, "stands.db"), read(`gzip -dc $(joinpath(_AST_FX, "stands.db.gz"))`))
        cd(() -> vcat(_api_short.(api_trace(FVSjl.variant_from_code(String(first(split(c, '-')))), readlines(joinpath(_AST_FX, c * ".txt")))), _api_files(d; tables = true)), d)
    end
end

_ast_keep(c, l) = _api_keep(l) && !(c == "OC-43-11" && startswith(l, "file s.out ")) &&     # the results are compared, not the text of DEBUG in the main report
                  !(c in ("SO-43-22", "SO-two7") && startswith(l, "ffe fallyrs"))               # docs/testing/FINAL_SWEEP.md, Known differences

@testset "API: values at the stop points and trees changed there, against FVS<v>.so" begin
    FVSjl._CASE_UUID[] = true
    try
        cases = [f[1:end-4] for f in readdir(_AST_FX) if endswith(f, ".key")]
        @test length(cases) == 51 && all(c -> isfile(joinpath(_AST_FX, c * ".gold.gz")), cases)
        for c in cases
            occursin(Regex(get(ENV, "API_STOPS", ".")), c) || continue
            want = filter(l -> _ast_keep(c, l), split(read(`gzip -dc $(joinpath(_AST_FX, c * ".gold.gz"))`, String), '\n')); got = filter(l -> _ast_keep(c, l), _ast_run(c))
            @testset "$c" begin
                @test length(got) == length(want)
                @test [(w, g) for (w, g) in zip(want, got) if w != g] == Tuple{String,String}[]
            end
        end
    finally
        FVSjl._CASE_UUID[] = false
    end
end
