# test_fires.jl — several SIMFIREs in a run, PILEBURN before a SIMFIRE, and FUELMODL / DEFULMOD records, against FVS<v>_up
# (test/fixtures/fires/make_goldens.py): .sum and every output table.
#   ie_three, ie_psburn40, ie_duffwet, ie_nocarry  the BurnPrep of the tally after a fire is the EXPOSR of the fire's own FMCONS
#                   (MOISTURE card, PSBURN 40 %, 0 % at 180 % duff moisture); a fire that does not carry books none
#   ie_latewet      the same 0 % BurnPrep more than 20 years after the inventory, where the default site preparation would apply without it
#   cr_three, sn_three  the last fire does not carry: BURNYR, and with it the fast fall of old snags, stays at the fire before
#   ls_three        suckers written to slots an ESCPRS vacated keep its HT2TD (Ht2TDCF / Ht2TDBF)
#   sn_moist25      1000-hour moisture 25 %: a fuel model with weight 1E-7 is reported and decides FLAG(1); _severe: the same in the severe potential fire, which does not list it
#   so_nocarry, so_activity  EXPOSR of the last FMPOFL in SO, natural and activity fuels (without a POTFIRE request)
#   so_yardloss  the crowns of trees a first-cycle thin leaves standing (YARDLOSS): before the first FMCBA they add no debris in SO
#   ie_pbscor    a fire whose scorch height is below SNAGPBN field 5 does not set BURNYR: no fast fall of old snags
#   sn_pile, wc_pile, wc_pile_nocarry  FVS_Consumption and FVS_Carbon: the PILEBURN of the year is added to the fire (one that carries, one that does not)
#   ie_fuelmodl_bad, _norec  unreadable supplemental record / the next keyword in its place: FVS04, the card is dropped
#   ie_fuelmodl_order  weights not in descending order, date 1.7
#   ie_defulmod_*   unreadable record, model 300, no model, S/V < 0, moisture of extinction 1.5: FVS04; ok: applied
#   on_defulmod     ON and BC give S/V, loads and depth in metric units

using Test, FVSjl, SQLite, SHA

const _FRT_DIR = joinpath(@__DIR__, "..", "fixtures", "fires")
const _FRT_CASES = sort([f[1:end-7] for f in readdir(_FRT_DIR) if endswith(f, ".key.in")])
_frt_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_frt_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_frt_field(v::Integer) = string(v)
_frt_field(v::AbstractString) = String(v)
_frt_field(::Missing) = "N"

function _frt_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    q = join(("\"$c\"" for c in cols), ',')
    order = table == "FVS_Error" ? "rowid" : q
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $q from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_frt_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _FRT_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_FRT_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_FRT_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "successive fires, PILEBURN + SIMFIRE, fuel model records vs FVS<v>_up" begin
    @test length(_FRT_CASES) == 27
    d = mktempdir()
    for c in _FRT_CASES
        vc = split(c, '_')[1]; stands = "$(vc)_stands.db"
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_FRT_DIR, "$c.key.in"), String), "@OUT@" => out))
        own = joinpath(_FRT_DIR, stands)
        cp(isfile(own) ? own : joinpath(_FRT_DIR, "..", "kwmethods", stands), joinpath(d, stands); force = true)
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(uppercase(vc))), d)
        @test (c, _frt_rows(sum_jl)) == (c, _frt_rows(read(joinpath(_FRT_DIR, "$c.sum.save"), String)))
        db = SQLite.DB(out)
        for (t, h) in _FRT_GOLD[c]
            @test (c, t, _frt_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
