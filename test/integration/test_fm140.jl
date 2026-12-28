# test_fm140.jl — the Van Wagner scorch-height singularity SCH = 63/(140−T)·… (fire/vbase/fmburn.f:471/579,
# canada/fire/bc/fmburn.f:490/599, fire/vbase/fmpofl.f:162/190, metric/fire/vbase/fmpofl.f:198/233) and the FMKILL
# sprout age it exposed (fmkill.f:60-64), end to end vs live FVS on one IE and one BC tiered stand.
#
# Stock FVS divides by zero at T = 140 °F (SIGFPE on the strict build): SIMFIRE truncates the temperature
# (ATEMP = INT(PRMS(3))), so 140.x °F — BC 60.0 / 60.1 °C — trap; POTFTEMP is not truncated, so only exactly 140.0 does.
# Those cases are golden from the private guarded FVS{ie,bc}_fm140 (a zero denominator becomes 1, the 139 °F value;
# docs/patches/livecrash_fmburn_scorch140.patch, docs/FVS_SOURCE_BUGS.md); every neighbour (139, 141, 59.9 °C, the
# near-singular POTFTEMP 60.1 °C = 140.18 °F) is golden from stock FVS{ie,bc}_up and must stay stock.
#
# The neighbours exposed two jl bugs, fixed with this test: (1) a fire whose SCH ≤ PBSCOR (T > 140 ⇒ SCH < 0, or a high
# SNAGPBN PBSCOR) does not set BURNYR, so FMKILL ages the fire-killed sprouts IY(ICYC+1) − PBURNYR (−1 without a
# PILEBURN) — jl always used the cycle length; (2) BC never metric-converted the FMIN keywords of metric fmin.f
# (POTFTEMP °C, SNAGPBN m, …) — only ON did. Fixtures + generator: test/fixtures/fm140/make_goldens.py.
#
# BC downstream of the stock FMKILL fallback (bc_pbs, bc_s606; FMKILL itself stays stock — user rule: only crash patches):
# the ~1000 ft AT sprouts trap stock in canada/bc/htgf.f V3HTG (EXP/product underflow) and then regent.f:1401 (HTGRL
# overflow); FVSbc_fm140 guards both (0 growth exactly where stock traps; livecrash_bc_htgf_sproutage.patch) and jl ports
# the guards. Their 2048 trees have 81-89 logs, more than canada/bc/log.f's VLOG(50) and TDL(50) hold; these two cases and bc_tall
# (tall inventory trees) are golden from a build with larger arrays (docs/patches/divergence_bc_log_over50.patch).
# ie_p139w60/ie_p140w60 crown the potential fire (POTFWIND 60) so the fmpofl crown-fire scorch site is exercised.
using Test, FVSjl, SQLite, SHA

const _FM_DIR = joinpath(@__DIR__, "..", "fixtures", "fm140")
_fm_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_fm_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_fm_field(v::Integer) = string(v)
_fm_field(v::AbstractString) = String(v)
_fm_field(::Missing) = "N"

function _fm_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by rowid")
        SHA.update!(ctx, Vector{UInt8}(join((_fm_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _FM_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_FM_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    push!(get!(_FM_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end
const _FM_VARIANT = Dict("ie" => FVSjl.InlandEmpire(), "bc" => FVSjl.BritishColumbia())

@test length(_FM_GOLD) == 21
@testset "scorch 140 F / FMKILL sprout age vs live: $c" for c in sort(collect(keys(_FM_GOLD)))
    v = c[1:2]
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_FM_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = _FM_VARIANT[v])
    gold = _fm_rows(read(joinpath(_FM_DIR, "$c.sum.save"), String))
    @test length(gold) == 4
    @test _fm_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for (t, h) in _FM_GOLD[c]
        @test (t, _fm_hash(dbo, t)) == (t, h)
    end
    SQLite.close(dbo)
end

# The guard itself: every T ≠ 140 °F is the stock denominator (incl. T > 140 ⇒ negative); 140 alone becomes the 139 value.
@testset "scorch denominator guard" begin
    for t in (70f0, 139f0, 139.5f0, 139.99f0, 140.18f0, 141f0, 150f0)
        @test FVSjl._sch_den(t) === 140f0 - t
    end
    @test FVSjl._sch_den(140f0) === 1f0
    @test isfinite(FVSjl._scorch_finten(100f0, 140f0, 5f0))
    @test FVSjl._scorch_finten(100f0, 140f0, 5f0) === FVSjl._scorch_finten(100f0, 139f0, 5f0)
end

# V3HTG / small-tree HTGRL live-crash guards (livecrash_bc_htgf_sproutage.patch): ordinary trees keep the stock value
# bit-exact; 0 growth exactly where stock traps (EXP argument < -87.33654, |product| < floatmin; EXP(HTGRL)·MtoFT overflow).
# End to end these are invisible in jl (a subnormal HTG vanishes into a ~1000 ft height), so they are pinned here directly.
@testset "BC V3HTG underflow / small-tree HTGRL overflow guards" begin
    B = FVSjl
    function v3stock(sp, ip, ht, dbh, dg)        # htgf.f:2101-2109 unguarded: (a, b, b·EXP(a))
        L = B.BC_LTHG[ip]
        HTM = Float32(ht) * B.BC_FTtoM; D = Float32(dbh) * B.BC_INtoCM; DGM = Float32(dg) * B.BC_INtoCM
        if sp in (7, 8, 11, 12, 13, 15)
            b = (L.CN + L.CNSI + (L.DG*DGM + L.DG2*DGM*DGM)) * B.fpow(HTM, L.DBH1 + L.DBH2*D); a = L.HT2*HTM*HTM
        else
            b = (B.BC_LTSP[sp,1] + L.SI) * B.fpow(HTM, B.BC_LTSP[sp,2] + B.BC_LTSP[sp,3]*D + L.B3*DGM); a = L.C*HTM*HTM
        end
        return a, b, b * B.fexp(a)
    end
    ht_at(coef, a) = sqrt(a / coef) / B.BC_FTtoM            # height (ft) whose EXP argument is ≈ a
    thr = -87.33654f0
    @test B.fexp(thr) >= floatmin(Float32) && B.fexp(prevfloat(thr)) < floatmin(Float32)
    # NEW model (AT = 12)
    ipn = findfirst(L -> 12 in L.spp && L.HT2 < 0f0, B.BC_LTHG)
    @test ipn !== nothing
    a, b, p = v3stock(12, ipn, 60f0, 8f0, 0.2f0)
    @test B.bc_v3_htg(12, ipn, 60f0, 8f0, 0.2f0) === p * 3.28084f0 * 1f0
    h = Float32(ht_at(B.BC_LTHG[ipn].HT2, -88f0))
    dg = findfirst(g -> (r = v3stock(12, ipn, h, 4f0, g); r[1] < thr && abs(Float64(r[2]) * Float64(B.fexp(r[1]))) >= floatmin(Float32)),
                   Float32[1, 2, 5, 10, 20, 50, 100, 200, 500, 1000])
    @test dg !== nothing                                      # an unguarded product would be a normal, nonzero growth
    @test B.bc_v3_htg(12, ipn, h, 4f0, Float32[1, 2, 5, 10, 20, 50, 100, 200, 500, 1000][dg]) === 0f0
    h = Float32(ht_at(B.BC_LTHG[ipn].HT2, -86f0))
    a, b, p = v3stock(12, ipn, h, 4f0, 0.05f0)
    @test a >= thr && 0 < abs(p) < floatmin(Float32)            # EXP normal, product subnormal
    @test B.bc_v3_htg(12, ipn, h, 4f0, 0.05f0) === 0f0
    # OLD model
    ipo = findfirst(L -> any(s -> !(s in (7, 8, 11, 12, 13, 15)), L.spp) && L.C < 0f0, B.BC_LTHG)
    @test ipo !== nothing
    spo = first(s for s in B.BC_LTHG[ipo].spp if !(s in (7, 8, 11, 12, 13, 15)))
    a, b, p = v3stock(spo, ipo, 60f0, 8f0, 0.2f0)
    @test B.bc_v3_htg(spo, ipo, 60f0, 8f0, 0.2f0) === p * 3.28084f0 * 1f0
    h = Float32(ht_at(B.BC_LTHG[ipo].C, -95f0))
    @test v3stock(spo, ipo, h, 8f0, 0.2f0)[1] < thr
    @test B.bc_v3_htg(spo, ipo, h, 8f0, 0.2f0) === 0f0
    # small-tree HTGRL (regent.f:1401): the guard threshold is exactly where EXP(x)·MtoFT stops being finite
    x = Float32(B._BC_STHG_OVF)
    while Float64(x) > B._BC_STHG_OVF; x = prevfloat(x); end
    @test isfinite(B.fexp(x) * 3.28084f0) && !isfinite(B.fexp(nextfloat(x)) * 3.28084f0)
    ips = findfirst(c -> c.CCF < 0f0, B.BC_STCOEF)
    @test ips !== nothing
    @test B.bc_v3_sthg(12, ips, 1000f0, 0f0, -82948.85f0, 0f0, 0f0, 0f0) === 0f0   # measured RDJ of test case bc_pbs
    g = B.bc_v3_sthg(12, ips, 10f0, 20f0, 1.5f0, 0f0, 0f0, 0f0)
    @test isfinite(g) && g > 0f0
end
