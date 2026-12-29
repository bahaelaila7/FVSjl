# test_cfim.jl — the CFIM crown fire initiation model (FMIN keywords USECFIM and CFIMCALC, BC and ON).
#
# kernel.in / kernel.save: 53 calls of the C++ driver (fire/cfim/cfim.cpp with docs/patches/livecrash_cfim.patch), bit for bit.
# Cases, against the same patched build (make_goldens.py):
#   {bc,on}_real    an inventoried stand, both keywords at their defaults      {bc,on}_ladder  dry and windy, POTFWIND / POTFTEMP
#   {bc,on}_lowdc   drought code 20: the other branch of the buildup index
#   {bc,on}_fields  every field of USECFIM and CFIMCALC                         {bc,on}_psburn  PSBURN 40 %, own BD and DC
#   {bc,on}_flame   FLAMEADJ with a flame length    bc_faall  FLAMEADJ sets flame, crowning and scorch: CFIM only in FMPOFL
#   {bc,on}_nopot   no POTFIRE: FMPOFL's CFIM calls still move the plume path of the next fire
#   {bc,on}_multi   five stands: ON keeps /CFIMCOM/ from stand to stand, BC sets it again
#   {bc,on}_wind0, bc_bare, bc_moist0, on_duffwet  no wind, no trees, moisture 0, negative consumption: the shipped code stops
#   bc_fmod2        two fuel models
#   {bc,on}_wet, cr_wet, sn_wet  a fire that does not carry: Fire_Type '*NOT_SET', EXPOSR of the last FMPOFL
#   bc_wetps, cr_wetpm  the same with PSBURN 50 % (USECFIM) and with POTFMOIS different in the two scenarios
#   bc_hot, bc_hotpot  45 C, POTFTEMP 5 C, steps chosen so that the fire (hot) or the severe potential fire (hotpot) ignites the
#                   canopy at 45 C but not at 21 C or 5 C: FMPOFL gives CFIM the temperature of the fire (fmpofl.f)
#   bc_lastmodel    FLAG(1) is the last fuel model's (fmfint.f:185)
#   bc_pmsev        POTFMOIS for the severe scenario only: FVS_PotFire_Cond_Metric keeps the defaults (metric fmpofl.f:324)
#   bc_salvage, bc_bare, bc_lastmodel  BC's 8-argument FMSVL2 in FMSCUT and FMSALV
#   ie_unknown      the other variants do not know the two keywords: FVS01

using Test, FVSjl, SQLite, SHA

const _CFT_DIR = joinpath(@__DIR__, "..", "fixtures", "cfim")
const _CFT_CASES = sort([f[1:end-7] for f in readdir(_CFT_DIR) if endswith(f, ".key.in")])
_cft_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_cft_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_cft_field(v::Integer) = string(v)
_cft_field(v::AbstractString) = String(v)
_cft_field(::Missing) = "N"

function _cft_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    q = join(("\"$c\"" for c in cols), ',')
    order = table == "FVS_Error" ? "rowid" : q
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $q from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_cft_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _CFT_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_CFT_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_CFT_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "CFIM driver vs the patched C++" begin
    ins = readlines(joinpath(_CFT_DIR, "kernel.in")); outs = readlines(joinpath(_CFT_DIR, "kernel.save"))
    @test length(ins) == length(outs) == 57     # 54-57: the particle inside the plume, whose profile points are more than 2 cm apart
    for (n, (a, b)) in enumerate(zip(ins, outs))
        v = parse.(Float64, split(a)); w = split(b); e = parse.(Float64, w[2:6])
        r = FVSjl.cfim_driver(Float32[v[1:25]; 0], Float32(v[26]), v[27])
        tp = r.flag == 1 || isnan(r.tp) ? 0.0 : r.tp
        @test (n, r.flag, r.ibyram, r.ros, r.flameheight, tp, r.x2) == (n, parse(Int, w[1]), e...)
    end
end

# FMCFIM's inputs (fmcfim.f:60-130) as the patched FVSbc passed them to the driver: a fire of 30 km/h and 25 C, and one of 10 km/h and 35 C.
@testset "FMCFIM inputs" begin
    s = FVSjl.StandState(FVSjl.variant_from_code("BC")); s.fire = FVSjl.FireState(); s.plot.slope = 0.2f0
    FVSjl.cfim_init!(s.control.cfim, s.variant)
    kmh(x) = Float32(x) * 0.6214f0
    for (wind, atemp, cbh, m, live) in (
            (kmh(30), 77f0, 3, (0.12f0, 0.12f0, 0.14f0, 1.5f0, 1.5f0), (0x1.0a9f3ep+3, 0x1.2a1ba6p+8, 0x1.d42c3cp-1)),
            (kmh(10), 95f0, -1, (0.04f0, 0.04f0, 0.05f0, 0.7f0, 0.7f0), (0x1.637efap+1, 0x1.34147ap+8, -0x1.381d7ep-2)))
        mois = zeros(Float32, 2, 5); mois[1, 1:3] .= m[1:3]; mois[2, 1:2] .= m[4:5]
        r = FVSjl.fmcfim!(s, Tuple{Int,Float32}[], mois, wind, cbh, 50f0, atemp)
        p = s.control.cfim.input
        @test (p[1], p[3], p[20]) == Float32.(live)
        @test p[[2, 4, 5, 6, 7, 8, 9]] == Float32[0.2, 50f0 * 0.3048f0, 1, 600, 1, 150, 8]
        @test p[11:15] == collect(Float32, m)
        @test p[16:19] == Float32[3092, 398, 18600, 5401] && p[21:24] == Float32[0.00074, 1, 0.1, 398]
        @test (r.byram, r.flame, r.ros, r.canburn) == (0f0, 0f0, 0f0, 0)
    end
    # Two models: here 4 ignites a canopy at 4 ft and 8 does not; one is enough, whatever the order (fmcfim.f:186). The CANCALC foliar
    # moisture is input 22, in fractions.
    mois = zeros(Float32, 2, 5); mois[1, 1:3] .= (0.06f0, 0.06f0, 0.07f0); mois[2, 1:2] .= 1f0
    s.fire.user.folmc = 80f0
    for (models, flag) in (([(4, 1f0)], 1), ([(8, 1f0)], 0), ([(4, 0.5f0), (8, 0.5f0)], 1), ([(8, 0.5f0), (4, 0.5f0)], 1))
        s.control.cfim.input[25] = 1f0; s.control.cfim.input[8] = 60f0; s.control.cfim.x2 = 0.0
        @test FVSjl.fmcfim!(s, models, mois, 15f0, 4, 50f0, 77f0).canburn == flag
    end
    @test s.control.cfim.input[22] == 0.8f0
end

@testset "buildup index" begin                        # canada/fire/bc/fmcons.f:104-116 compiled alone (gfortran-16): moisture, DC, BUI
    for (m, dc, bui) in ((0.2f0, 20f0, 0x4385ABCE), (0.8f0, 50f0, 0x42845550), (1f0, 300f0, 0x4295F3B2), (1.5f0, 100f0, 0x4211BABA),
                         (2f0, 20f0, 0x41974D26))
        @test FVSjl._cfim_bui(m, dc) === reinterpret(Float32, bui)
    end
end

@testset "USECFIM / CFIMCALC limits" begin          # metric/fire/base/fmin.f options 55 and 56
    c = FVSjl.CfimState(); FVSjl.cfim_init!(c, FVSjl.variant_from_code("BC"))
    FVSjl.cfim_cfimcalc!(c, (; present = [true, true, true], values = [0.5, -3.0, 0.0]))
    @test c.input[7:9] == Float32[1, 1, 1]
    FVSjl.cfim_cfimcalc!(c, (; present = [false, false, false], values = zeros(3)))
    @test c.input[7:9] == Float32[1, 150, 8]
    FVSjl.cfim_usecfim!(c, (; present = [true, false, true, false, false, false, true], values = [-5.0, 0, 410, 0, 0, 0, -1]))
    @test (c.on, c.bd, c.dc) == (true, 0f0, 300f0) && c.input[[17, 16, 19, 21, 23]] == Float32[410, 3092, 5401, 0.00074, 0]
end

# What the next stand of the run starts from: the C++ static x2, and in ON all of /CFIMCOM/ that its own keywords do not set.
@testset "CFIM carry between stands" begin
    for vc in ("BC", "ON")
        v = FVSjl.variant_from_code(vc)
        p = FVSjl.CfimState(); p.on = true; p.bd = 60f0; p.dc = 200f0; p.input .= 1:26; p.x2 = 18.0; p.tp = 431.5; p.listed = true
        c = FVSjl.CfimState(); FVSjl.cfim_init!(c, v); FVSjl.cfim_carry!(c, p, v)
        @test c.x2 == 18.0 && (c.tp, c.listed) == (431.5, true)
        @test (c.on, c.bd, c.dc) == (vc == "ON" ? (true, 60f0, 200f0) : (false, 80f0, 300f0))
        @test c.input[7:9] == (vc == "ON" ? Float32[7, 8, 9] : Float32[1, 150, 8])
        c = FVSjl.CfimState(); FVSjl.cfim_init!(c, v); c.set_use = c.set_calc = true; c.bd = 70f0; c.input[7] = 3f0
        FVSjl.cfim_carry!(c, p, v)
        @test (c.on, c.bd, c.input[7], c.x2) == (false, 70f0, 3f0, 18.0)
    end
end

@testset "USECFIM / CFIMCALC, all tables vs FVS{bc,on}_cfim" begin
    @test length(_CFT_CASES) == 35
    d = mktempdir()
    types = Set{String}()
    dbg = Dict(String(l[1:findfirst('\n', l)-1]) => String(l[findfirst('\n', l)+1:end]) for l in split(read(joinpath(_CFT_DIR, "cfimdebug.save"), String), "== "; keepempty = false))
    for c in _CFT_CASES
        rm(joinpath(d, "CFIMdebug.txt"); force = true)
        vc = split(c, '_')[1]; v = FVSjl.variant_from_code(uppercase(vc))
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_CFT_DIR, "$c.key.in"), String), "@OUT@" => out))
        cp(joinpath(vc in ("bc", "on") ? _CFT_DIR : joinpath(_CFT_DIR, "..", "kwmethods"), "$(vc)_stands.db"),
           joinpath(d, "$(vc)_stands.db"); force = true)
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        @test (c, _cft_rows(sum_jl)) == (c, _cft_rows(read(joinpath(_CFT_DIR, "$c.sum.save"), String)))
        f = joinpath(d, "CFIMdebug.txt")
        @test (c, isfile(f) ? read(f, String) : "") == (c, get(dbg, c, ""))
        db = SQLite.DB(out)
        for (t, h) in _CFT_GOLD[c]
            @test (c, t, _cft_table_hash(db, t)) == (c, t, h)
        end
        if any(p -> first(p) == "FVS_BurnReport_Metric", _CFT_GOLD[c])
            for r in SQLite.DBInterface.execute(db, "select Fire_Type from FVS_BurnReport_Metric"); push!(types, r.Fire_Type); end
        end
        SQLite.close(db)
    end
    @test issubset(["SURFACE", "PASSIVE", "ACTIVE", "USER_DEF", "*NOT_SET"], types)
    rm(d; recursive = true, force = true)
end
