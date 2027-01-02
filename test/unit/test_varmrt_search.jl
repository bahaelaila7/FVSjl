# VARMRT mortality-rate search vs the FIXED Fortran routine, called directly on random tree lists.
#
# test/fixtures/varmrt_search/<v>.in is a driver input (the exact REAL*4 bits of AVH, TOKILL and each record's ISP, ICR,
# HT, PCT, PROB; ON also BA, DQ10, SITEAR and DBH); <v>.out is what cs/varmrt.f, tt/ttmrt.f, ut/utmrt.f and
# canada/on/varmrt.f return for it (SUMKIL and every WK2), built
# from the oracle source with the 2026-12-25 search guards (docs/patches/livecrash_varmrt_search.patch); <v>.tags says
# what the unfixed routine did with the case ('same', 'diff' = a different kill, 'hang' = never finished; built without
# FP traps). Regenerate with test/fixtures/varmrt_search/make_goldens.py. The three Julia search loops are checked bit for
# bit: _varmrt! (CS here; also SN/NE/LS/CR/CA/OC/EC/WS/NC/SO/UT/AK/BM), _tt_ttmrt! (TT), _varmrt! with Utah's EFFTR and with
# Ontario's (Penner; on.out also has docs/patches/mortality_limit.patch: no record loses more trees than it has).
# Every case must also reach its target: SUMKIL = min(TOKILL, the TPA left) to float rounding. The search defects were
# reported by Dr. Aaron Weiskittel (University of Maine).
using Test, FVSjl

const _VS_DIR = joinpath(@__DIR__, "..", "fixtures", "varmrt_search")
_vs_f(x::AbstractString) = reinterpret(Float32, parse(Int32, x))
_vs_h(x::AbstractString) = reinterpret(Float32, parse(UInt32, x; base = 16))

function _vs_cases(v)
    inl = split(read(joinpath(_VS_DIR, "$v.in"), String), '\n'; keepempty = false)
    outl = split(read(joinpath(_VS_DIR, "$v.out"), String), '\n'; keepempty = false)
    tags = split(read(joinpath(_VS_DIR, "$v.tags"), String), '\n'; keepempty = false)
    nc = parse(Int, inl[1]); p = 2; q = 1; cases = []
    for k in 1:nc
        h = split(inl[p]); p += 1
        n = parse(Int, h[1]); avh = _vs_f(h[2]); tokill = _vs_f(h[3])
        ba, dq10 = length(h) > 3 ? (_vs_f(h[4]), _vs_f(h[5])) : (0f0, 0f0)
        sitear = length(h) > 3 ? (p += 1; _vs_f.(split(inl[p - 1]))) : Float32[]
        recs = [let f = split(inl[p + i - 1])
                    (parse(Int, f[1]), parse(Int, f[2]), _vs_f(f[3]), _vs_f(f[4]), _vs_f(f[5]), length(f) > 5 ? _vs_f(f[6]) : 5f0)
                end for i in 1:n]
        p += n
        sumkil = _vs_h(split(outl[q])[3]); q += 1
        wk2 = Float32[]
        while length(wk2) < n
            append!(wk2, _vs_h.(split(outl[q]))); q += 1
        end
        push!(cases, (; avh, tokill, ba, dq10, sitear, recs, sumkil, wk2, tag = tags[k]))
    end
    return cases
end

function _vs_trees(recs)
    t = FVSjl.TreeList(length(recs))
    for (i, (isp, icr, ht, pct, prob, dbh)) in enumerate(recs)
        t.species[i] = Int32(isp); t.height[i] = ht; t.tpa[i] = prob
        t.crown_ratio[i] = pct; t.crown_pct[i] = Int32(icr); t.dbh[i] = dbh
    end
    t.n = length(recs)
    return t
end

function _vs_run(v, c)
    n = length(c.recs)
    killed = zeros(Float32, n)
    if v == "tt"
        s = StandState(Teton()); s.trees = _vs_trees(c.recs)
        FVSjl._tt_ttmrt!(killed, c.tokill, s, n)
        return sum(killed; init = 0f0), killed, missing
    end
    efftr = zeros(Float32, n); temwk2 = zeros(Float32, n)
    if v == "on"
        s = StandState(FVSjl.Ontario()); s.plot.basal_area = c.ba
        resize!(s.plot.sp_site_index, length(c.sitear)); s.plot.sp_site_index .= c.sitear
        t = _vs_trees(c.recs); s.trees = t
        sk = FVSjl._varmrt!(killed, efftr, temwk2, s, s.variant, t, n, c.tokill, c.dq10)
    elseif v == "cs"
        s = StandState(CentralStates()); FVSjl.init_blockdata!(s, s.variant); s.plot.avg_height = c.avh
        t = _vs_trees(c.recs); s.trees = t
        sk = FVSjl._varmrt!(killed, efftr, temwk2, s, s.variant, t, n, c.tokill)
    else
        t = _vs_trees(c.recs)
        sk = FVSjl._varmrt!(killed, efftr, temwk2, nothing, Utah(), t, n, c.tokill)
    end
    return sk, killed, sk
end

@testset "VARMRT search vs fixed Fortran (direct, random tree lists): $v" for v in ("cs", "tt", "ut", "on")
    cases = _vs_cases(v)
    @test length(cases) >= 100
    @test count(c -> c.tag != "same", cases) >= 20          # cases where the unfixed search went wrong
    @test any(c -> c.tag == "hang", cases)                  # ... including searches that never ended
    nbad = 0; nshort = 0
    for (k, c) in enumerate(cases)
        _, killed, sk = _vs_run(v, c)
        ok = reinterpret(UInt32, killed) == reinterpret(UInt32, c.wk2) &&
             (sk === missing || reinterpret(UInt32, sk) == reinterpret(UInt32, c.sumkil))
        ok || (nbad += 1; nbad <= 3 && @info "VARMRT $v case $k ($(c.tag)) differs" c.tokill)
        want = min(c.tokill, sum(r[5] for r in c.recs))
        (want - sum(Float64.(killed))) > 1e-4 * want && (nshort += 1)
    end
    @test nbad == 0
    @test nshort == 0
end

# PASS1 = Σ PROB·EFFTR − EFFTR of each used-up record cancels to 0 or to a rounding residue: `IFIX(SHORT/PASS1)` (cs/varmrt.f:257)
# divides by zero or leaves INTEGER*4. The search-guarded Fortran still stops with SIGFPE on each of these two-record lists
# (constructed: PROB, TOKILL chosen so that PASS1 cancels), so there is no golden; jl must reach the target with finite kills.
@testset "VARMRT search: PASS1 cancels to about 0" begin
    inl = split(read(joinpath(_VS_DIR, "pass1_cancel.in"), String), '\n'; keepempty = false); p = Ref(2)
    for _ in 1:parse(Int, inl[1])
        h = split(inl[p[]]); n = parse(Int, h[1])
        recs = [(parse(Int, f[1]), parse(Int, f[2]), _vs_f(f[3]), _vs_f(f[4]), _vs_f(f[5]), 5f0) for f in split.(inl[p[]+1:p[]+n])]
        p[] += n + 1
        c = (; avh = _vs_f(h[2]), tokill = _vs_f(h[3]), recs)
        _, killed, _ = _vs_run("cs", c)
        @test all(isfinite, killed) && all(i -> 0f0 <= killed[i] <= recs[i][5], 1:n)
        @test isapprox(sum(killed), c.tokill; rtol = 1f-4)
    end
    @test FVSjl._varmrt_passes(3f0, 0f0) == 0 && FVSjl._varmrt_passes(3f0, 1f-20) == 0 && FVSjl._varmrt_passes(3f0, 0.7f0) == 5
    @test FVSjl._varmrt_step_up(3f0, 0f0, 0f0, 2) == 2 && FVSjl._varmrt_step_up(3f0, 1f0, 0.1f0, 2) == 19 + 1
end
