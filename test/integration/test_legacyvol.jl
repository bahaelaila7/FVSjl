# test_legacyvol.jl — VOLUME/BFVOLUME field 7 off NVEL (legacy_vol.jl) vs the strict FVS<v>_up oracles, every vbase
# variant (BC and ON have their own VOLS): a legacy cubic method (CFVOL) leaves VOLS's TCF/MCF at 0 (ie/vols.f:195-208),
# a legacy board method is <v>/bfvol.f — the CUBRDS regression with the Allen-Adams-Prausa top, or METHB 5's <v>/logs.f
# log rule — behind the board gate, with BFTOPK on BFMAX = VMAX; HT2TD and FVS_InvReference's equation columns go blank
# where sitset.f leaves VEQNNC/VEQNNB blank. Cases (stand, card) in test/fixtures/legacyvol/make_goldens.py:
#   <v>_b9 / _b9s (BFVOLUME 9 = NVEL International 1/4", TVOL(10); nvel_natcrs.jl; _b9s at BFMIND 1", BFTOPD 4"),
#   <v>_c0 / _c9 (VOLUME 0 / 9), <v>_b10 / _b5 (BFVOLUME 10 / 5), <v>_c0b10, <v>_b10s/_b5s (BFMIND 1", small BFTOPD),
#   ie_c2/_c3/_b3/_b4 (remapped to 6, FVS48/47),
#   ie_dfb10 (one species). .sum rows + FVS_TreeList + FVS_InvReference hashed cell-for-cell.
#   <v>_e* (ECON per-log pricing, 10 cycles on the econ_logs stands): .sum rows + FVS_EconSummary/FVS_EconHarvestValue.
#   <v>_f0 / cr,nc,ie_f5, cr_f5sw/_f5fa/_f5df (FFE FMSVOL's own CFVOL/OCFVOL, 4 cycles): .sum rows + FVS_Carbon/FVS_SnagSum/FVS_Hrv_Carbon.
using Test, FVSjl, SQLite, SHA

const _LV_DIR = joinpath(@__DIR__, "..", "fixtures", "legacyvol")
_lv_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_lv_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_lv_field(v::Integer) = string(v)
_lv_field(v::AbstractString) = String(v)
_lv_field(::Missing) = "N"

function _lv_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_lv_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _LV_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_LV_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _LV_GOLD[(String(c), String(t))] = String(h)
end
# ECON cases (case => (variant, econ_logs stand)): the econ_logs .key with the card before ECON, its .tre, 10 cycles
const _LV_ECON = Dict(String(a) => (String(b), String(c)) for (a, b, c) in
                      (split(l) for l in eachline(joinpath(_LV_DIR, "econ_cases.txt")) if !isempty(strip(l))))
const _LV_CASES = filter(c -> isempty(get(ENV, "LV_ONLY", "")) || any(p -> startswith(c, p), split(ENV["LV_ONLY"], ',')),
                         sort(unique(first.(collect(keys(_LV_GOLD))))))

@testset "legacy volume methods" begin
isempty(get(ENV, "LV_ONLY", "")) && @test length(_LV_CASES) == 210
@testset "legacy volume methods vs live: $c" for c in _LV_CASES
    v = String(split(c, '_')[1])
    d = mktempdir()
    if haskey(_LV_ECON, c)                                   # ECON per-log pricing on an econ_logs stand
        ev, base = _LV_ECON[c]
        cp(joinpath(_LV_DIR, "$c.key"), joinpath(d, "$c.key"))
        cp(joinpath(@__DIR__, "..", "fixtures", "econ_logs", "$base.tre"), joinpath(d, "$c.tre"))
        sum_jl = cd(() -> redirect_stdout(devnull) do; FVSjl.run_keyfile("$c.key"; variant = FVSjl.variant_from_code(ev)); end, d)
        gold = _lv_rows(read(joinpath(_LV_DIR, "$c.sum.save"), String))
        @test length(gold) == 11
        @test _lv_rows(sum_jl) == gold
        dbp = isfile(joinpath(d, "$c.db")) ? joinpath(d, "$c.db") : joinpath(d, "FVSOut.db")
        dbo = SQLite.DB(dbp)
        for tab in ("FVS_EconSummary", "FVS_EconHarvestValue")
            @test _lv_hash(dbo, tab, "rowid") == _LV_GOLD[(c, tab)]
        end
        SQLite.close(dbo)
        continue
    end
    dbsrc = joinpath(_LV_DIR, "$c.db")                     # a derived one-stand DB (make_goldens.py DERIVED_DB)
    isfile(dbsrc) || (dbsrc = joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"))
    cp(dbsrc, joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_LV_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(v))
    gold = _lv_rows(read(joinpath(_LV_DIR, "$c.sum.save"), String))
    @test length(gold) == (occursin(r"_f\d", c) ? 5 : 4)
    @test _lv_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    tabs = sort([t for (cc, t) in keys(_LV_GOLD) if cc == c])
    @test length(tabs) == (occursin(r"_f\d", c) ? 3 : 2)
    for tab in tabs
        @test _lv_hash(dbo, tab, tab == "FVS_TreeList" ? "Year,TreeIndex" : "rowid") == _LV_GOLD[(c, tab)]
    end
    SQLite.close(dbo)
end
end
