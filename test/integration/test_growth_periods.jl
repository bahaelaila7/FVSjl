# test_growth_periods.jl — GROWTH measurement periods and types on an inventory with dead trees, every variant vs live FVS.
#
#   <v>_fint7   GROWTH 0 7 0 7 5: 7-year measured growth, 5-year mortality period (dead PROB x 7/5, notre.f:122), backdated density,
#               7-year cycles (OC's WK2 = MORTEXP x 7/5 passes PROB ⇒ base/update.f:72's cap in the .sum mortality)
#   <v>_idg2    GROWTH 2 5 2 5 5: past diameter given ⇒ LBKDEN = IDG.LT.2 is false (cratet.f), so nothing is backdated, the older
#               dead keep their DBH in the calibration density, and PCT ranks over the live + dead IND (dense.f:268)
#   both        fvs.f:352 purges the inventory dead before cycle 1 (CA: 981 live + 73 dead still triple, ITRN <= MAXTRE/3)
#
# Goldens: test/fixtures/growth_periods/make_goldens.py — the .sum + SHA-256 of every output table.

using Test, FVSjl, SQLite, SHA

const _GRP_DIR = joinpath(@__DIR__, "..", "fixtures", "growth_periods")
const _GRP_CASES = sort([f[1:end-7] for f in readdir(_GRP_DIR) if endswith(f, ".key.in")])
_grp_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_grp_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_grp_field(v::Integer) = string(v)
_grp_field(v::AbstractString) = String(v)
_grp_field(::Missing) = "N"

function _grp_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    order = table == "FVS_Error" ? "rowid" : join(cols, ',')
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_grp_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _GRP_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_GRP_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_GRP_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

# GROWTH_PERIODS_VARIANTS=AK,BC… runs part of the variants (one process per part when the suite is split)
const _GRP_ONLY = lowercase.(filter(!isempty, split(get(ENV, "GROWTH_PERIODS_VARIANTS", ""), ',')))

@testset "GROWTH measurement periods with inventory dead vs FVS{v}_up" begin
    @test length(_GRP_CASES) == 48
    d = mktempdir()
    for c in _GRP_CASES
        vc = String(split(c, '_')[1])
        isempty(_GRP_ONLY) || vc in _GRP_ONLY || continue
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_GRP_DIR, "$c.key.in"), String), "@OUT@" => out))
        cp(joinpath(_GRP_DIR, "$(vc)_dead.db"), joinpath(d, "$(vc)_dead.db"); force = true)
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(uppercase(vc))), d)
        sv = joinpath(_GRP_DIR, "$c.sum.save")
        @test (c, _grp_rows(sum_jl)) == (c, _grp_rows(read(sv, String)))
        db = SQLite.DB(out)
        for (t, h) in _GRP_GOLD[c]
            @test (c, t, _grp_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
