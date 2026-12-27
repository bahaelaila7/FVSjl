# test_cfim.jl — the CFIM crown fire initiation model (FMIN keywords USECFIM and CFIMCALC, BC and ON).
#
# kernel.in / kernel.save: 53 calls of the C++ driver (fire/cfim/cfim.cpp with docs/patches/livecrash_cfim.patch), bit for bit.
# Cases, against the same patched build (make_goldens.py):
#   {bc,on}_real    an inventoried stand, both keywords at their defaults      {bc,on}_ladder  dry and windy, POTFWIND / POTFTEMP
#   {bc,on}_fields  every field of USECFIM and CFIMCALC                         {bc,on}_psburn  PSBURN 40 %, own BD and DC
#   {bc,on}_flame   FLAMEADJ with a flame length    bc_faall  FLAMEADJ sets flame, crowning and scorch: CFIM only in FMPOFL
#   {bc,on}_nopot   no POTFIRE: FMPOFL's CFIM calls still move the plume path of the next fire
#   {bc,on}_multi   five stands: ON keeps /CFIMCOM/ from stand to stand, BC sets it again
#   {bc,on}_wind0, bc_bare, bc_moist0, on_duffwet  no wind, no trees, moisture 0, negative consumption: the shipped code stops
#   bc_fmod2        two fuel models
#   {bc,on}_wet, cr_wet  a fire that does not carry: Fire_Type '*NOT_SET', EXPOSR of the last FMPOFL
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
    @test length(ins) == length(outs) == 53
    for (n, (a, b)) in enumerate(zip(ins, outs))
        v = parse.(Float64, split(a)); w = split(b); e = parse.(Float64, w[2:6])
        r = FVSjl.cfim_driver(Float32[v[1:25]; 0], Float32(v[26]), v[27])
        tp = r.flag == 1 || isnan(r.tp) ? 0.0 : r.tp
        @test (n, r.flag, r.ibyram, r.ros, r.flameheight, tp, r.x2) == (n, parse(Int, w[1]), e...)
    end
end

@testset "USECFIM / CFIMCALC, all tables vs FVS{bc,on}_cfim" begin
    @test length(_CFT_CASES) == 28
    d = mktempdir()
    types = Set{String}()
    for c in _CFT_CASES
        vc = split(c, '_')[1]; v = FVSjl.variant_from_code(uppercase(vc))
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_CFT_DIR, "$c.key.in"), String), "@OUT@" => out))
        cp(joinpath(vc in ("bc", "on") ? _CFT_DIR : joinpath(_CFT_DIR, "..", "kwmethods"), "$(vc)_stands.db"),
           joinpath(d, "$(vc)_stands.db"); force = true)
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        @test (c, _cft_rows(sum_jl)) == (c, _cft_rows(read(joinpath(_CFT_DIR, "$c.sum.save"), String)))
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
