# test_sizecap.jl — TREESZCP and MORTMSB. The height cap (initre.f option 123 → SIZCAP(ISPC,4)) vs the strict FVS<v>_up oracles, every
# variant: each large/small-tree height-growth routine ends with IF(HT+HTG > SIZCAP(ISPC,4)) HTG = max(SIZCAP−HT, 0.1)
# for the record and for each tripled copy, including the trees that skip the growth model with HTG=0 (a tree already
# above the cap still gets 0.1). A copy is capped against HT(ITFN), the slot it is about to fill — TRIPLE has not yet
# copied the height, so it is the slot's stale record (0 if never used).
#   <v>_cap        a cap below many of the stand's trees, default tripling
#   <v>_capnt      the same with NOTRIPLE
#   <v>_capthin    + a thin from above at the second tripling cycle: the copies' slots hold the cut tall records
#   ut_capwd/_capmc  UT woodland stands (HTG=0 species still capped, then REGENT-blended; the MC MCBI model)
#   em_caprm       EM RM juniper, which never reaches the cap (em/htgf.f:231)
#   {nc,cr}_caplow a cap just above the regeneration in REGENT's XWT window: each copy blends its own HTG(K)
#   ie_cap0        a 0 cap is a real cap
#   <v>_dcap, _dcapf, _dlow  the DBH cap (fields 2-4): dgbnd.f in DGDRIV and REGENT, the size-cap kill of morts.f
#   <v>_msb1..3    MORTMSB (morts.f MSBMRT), the self-thinning from below, from above or throughout
#   ie_capsp       alpha species codes (SPDECD) and an invalid card (proportion 2 ⇒ KEYDMP + FVS04, ignored)
# .sum rows + FVS_TreeList hashed cell-for-cell. Fixtures + generator: test/fixtures/sizecap/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _SC_DIR = joinpath(@__DIR__, "..", "fixtures", "sizecap")
_sc_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_sc_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_sc_field(v::Integer) = string(v)
_sc_field(v::AbstractString) = String(v)
_sc_field(::Missing) = "N"

function _sc_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_sc_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _SC_GOLD = Dict{String,Tuple{String,String}}()   # case => (table, hash)
for l in eachline(joinpath(_SC_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, tb, h = split(l)
    _SC_GOLD[String(c)] = (String(tb), String(h))
end
const _SC_CASES = filter(c -> isempty(get(ENV, "SC_ONLY", "")) || startswith(c, ENV["SC_ONLY"]), sort(collect(keys(_SC_GOLD))))

@testset "TREESZCP caps and MORTMSB" begin
isempty(get(ENV, "SC_ONLY", "")) && @test length(_SC_CASES) == 154
@testset "TREESZCP or MORTMSB vs live: $c" for c in _SC_CASES
    v = String(split(c, '_')[1])
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_SC_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(v))
    gold = _sc_rows(read(joinpath(_SC_DIR, "$c.sum.save"), String))
    @test length(gold) == 6
    @test _sc_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    @test _sc_hash(dbo, _SC_GOLD[c][1], "Year,TreeIndex") == _SC_GOLD[c][2]
    SQLite.close(dbo)
end
end
