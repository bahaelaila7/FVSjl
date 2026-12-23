# test_westvol.jl — the western VOLUME / BFVOLUME per-species merch standards (DBHMIN/TOPD/STMP, BFMIND/BFTOPD/BFSTMP) as
# every western volume driver reads them, vs the strict FVS<v>_up oracles: .sum rows + FVS_Summary*/FVS_TreeList*/
# FVS_InvReference hashed cell-for-cell.
#
# FVSjl's KT, EM, UT, BM, CA, EC, CI, SO, WS, NC, OC, OP, CR, BC kernels hard-coded the grinit/sitset defaults (TOPD 4.5|5|6,
# STMP 1, DBHMIN 7|9, BFTOPD = TOPD, CFTOPK tops by forest), ran ONE NATCRS call where fvsvol.f makes a separate board call
# on BFTOPD/BFSTMP (fvsvol.f:356-499), gated board volume on DBHMIN, skipped the ie/vols.f:351-363 (organon/vols.f:473-477)
# board gate D < BFMIND .OR. D <= BFTOPD ⇒ BFV = 0 (no BFTOPK), and missed the BFMIND/BFTOPD >= 2.0 clamp at VOLS entry
# (ie/vols.f:116-119, organon/vols.f:127-128, canada/bc/vols.f:107-108; not canada/on). Western VOLUME fields 8-10 are read
# only for CS/LS/NE/SN (initre.f). BC's CFVOL (canada/bc/cfvol.f:53-55) reads STMP/TOPD/DBHMIN, set by the metric VOLUME card.
# VOLUME/BFVOLUME/MCDEFECT/BFDEFECT decode an alpha species code through SPDECD (jl took NINT(field) = 0 = ALL species);
# canada/on/sitset.f:344-359 resets DBHMIN/BFMIND by KODFOR after the cards.
# FFE fmsvol.f FMSVOL/FMSVL2 run NATCRS on the same standards (FVS_Carbon Aboveground_Merch_Live = the CF call MCF).
# Fixtures + generator: test/fixtures/westvol/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _WV_DIR = joinpath(@__DIR__, "..", "fixtures", "westvol")
_wv_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d[ -]", l)]
_wv_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_wv_field(v::Integer) = string(v)
_wv_field(v::AbstractString) = String(v)
_wv_field(::Missing) = "N"
function _wv_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_wv_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end
_wv_order(t) = startswith(t, "FVS_TreeList") ? "Year,TreeIndex" : t == "FVS_InvReference" ? "SpeciesNum" : "Year"

const _WV_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_WV_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _WV_GOLD[(String(c), String(t))] = String(h)
end
const _WV_CASES = sort(unique(first.(collect(keys(_WV_GOLD)))))

@test length(_WV_CASES) == 67
@testset "western merch standards vs live: $c" for c in _WV_CASES
    v = String(split(c, '_')[1])
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_WV_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(v))
    gold = _wv_rows(read(joinpath(_WV_DIR, "$c.sum.save"), String))
    @test length(gold) == 4
    @test _wv_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for ((cc, t), h) in sort(collect(_WV_GOLD))
        cc == c || continue
        @test (t, _wv_hash(dbo, t, _wv_order(t))) == (t, h)
    end
    SQLite.close(dbo)
end
