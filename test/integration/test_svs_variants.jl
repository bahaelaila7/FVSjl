# test_svs_variants.jl — engine-driven SVS output for every variant other than KT/IE (those carry the byte-level
# test_svs_engine.jl fixtures), checked byte-for-byte against the strict live oracle through SHA-256 goldens.
#
# Each test/fixtures/svs_variants/<v>_<case>.key is a tiered FIA stand (test/fixtures/tiered/<v>/stands.db) projected
# 3 cycles with SVS on; golden.txt (make_goldens.py, FVS<v>_up) lists every SVS file the oracle wrote with its SHA-256.
# The run must write exactly those files with those bytes. What the cases pin:
# - <v>_none: no FFE — FMVINIT's HTX defaults for FMSNGHT (fmvinit_snag_htx), the R6 FMR6HTLS draw inside SVSNAGE's
#   RANNGET/RANNPUT bracket (PN/WC/BM/EC/OP, SO Oregon), the R6 FMSFALL with the stand's ITYPE/KODFOR, and OC's SVMORT on
#   the cycle-start dims (ORGANON grew the records inline).
# - <v>_simfire: FMIN + a SIMFIRE in cycle 2 — the SVCWD FMSVL2 (eastern MAX(X,MCF)), the fire pictures, and FMPOFL's
#   scratch tripling kept away from the SVS objects (sn_ffe: FMIN alone).
# - so_canone/so_cafire/so_509none: SO California forests — SVSTART's SNGCOE without FFE (California FALLX/ALLDWN/DECAYX,
#   HTX 1/0/1/0) and FMSNGHT's CASE DEFAULT.
# - op_none/op_thin*/op_yard: a stand over MXSVOB = 15000 objects — SVESTB's RETURN at the full list (svestb.f:356-362)
#   and SVRMOV storing the extra trees in slot MXSVOB (svrmov.f:472-482) at an inventory-year thin.
# - ie_dead: the inventory's dead trees go over MXSVOB (svestb.f:694-700).
# - sn_fixcw: FIXCW in the inventory year changes the crown width of the dead trees of the inventory as well (cwidth.f:159-181).
using Test
using FVSjl
using SHA

const _SVSV_ROOT = joinpath(@__DIR__, "..", "fixtures", "svs_variants")
const _SVSV_TIERED = joinpath(@__DIR__, "..", "fixtures", "tiered")

function _svsv_golden()
    g = Dict{String,Vector{Tuple{String,String}}}()
    for l in eachline(joinpath(_SVSV_ROOT, "golden.txt"))
        isempty(l) && continue
        stem, f, h = split(l)
        push!(get!(g, String(stem), Tuple{String,String}[]), (String(f), String(h)))
    end
    return g
end

# rc.txt: the oracle's exit status per case (main.f90 STOP 10*ICCODE; 20 for the OP stands past MXSVOB, svestb.f:361)
const _SVSV_RC = Dict(String(a) => parse(Int, b) for (a, b) in (split(l) for l in eachline(joinpath(_SVSV_ROOT, "rc.txt"))))

@testset "SVS output == oracle, every variant" begin
    gold = _svsv_golden()
    @test sort(collect(keys(_SVSV_RC))) == sort(collect(keys(gold)))
    pat = Regex(get(ENV, "SVSV_ONLY", "."))
    for stem in sort(collect(keys(gold)))
        occursin(pat, stem) || continue
        v = split(stem, '_')[1]
        @testset "$stem" begin
            work = mktempdir()
            cp(joinpath(_SVSV_TIERED, v, "stands.db"), joinpath(work, "stands.db"))
            cp(joinpath(_SVSV_ROOT, "$stem.key"), joinpath(work, "case.key"))
            st = Ref(-1)
            cd(work) do
                FVSjl.run_keyfile("case.key"; variant = FVSjl.variant_from_code(uppercase(v)), status = st)
            end
            @test (stem, st[]) == (stem, _SVSV_RC[stem])
            got = sort(filter(f -> endswith(f, ".svs") || endswith(f, ".grd"), readdir(work)))
            want = gold[stem]
            @test got == [f for (f, _) in want]
            for (f, h) in want
                p = joinpath(work, f)
                @test isfile(p) && bytes2hex(open(sha256, p)) == h
            end
            rm(work; recursive = true, force = true)
        end
    end
end
