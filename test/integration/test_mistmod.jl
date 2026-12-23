# test_mistmod.jl — MISTGMOD / MISTHMOD / MISTMORT (mistoe/misin.f options 7 / 2 / 5 → OPNEW activities 2005 / 2004 / 2003,
# folded by misdgf.f / mishgf.f / mismrt.f into DGPDMR / HGPDMR / DMMMLT) vs the strict FVS<v>_up oracles: the .sum rows
# and FVS_TreeList / FVS_DM_Stnd_Sum / FVS_DM_Spp_Sum hashed cell-for-cell.
#
# FVSjl accepted the three keywords inside a MISTOE block but ignored them (and the MISHGF height-growth multiplier was
# wired only into WS/CA/BC/OC), so on every infected western stand the diameter growth, height growth and dwarf-mistletoe
# mortality differed from live (e.g. IE 11855985010690 with MISTPINF: every infected record's DG/HtG/MortPA in 2015+).
# Ported: kw_mistmod!/kw_mistmort! → Control.acts.mismod; `_mis_mod_fold!` folds the cards due this cycle at the same
# seams FVS does (MISDGF/MISHGF first call of the cycle, MISMRT every call); `mis_hg_mult` added at each variant's
# htgf.f `HTG=HTG*MISHGF` (before TEMHTG/SIZCAP; OP's ORGANON records too, op/htgf.f:171 GO TO 161).
# Every case differs live from the same key without the cards (checked when the goldens were made).
# <v>_zero (AK/CI/IE/KT): a MISTGMOD proportion <= 0 zeroes DG and stock htgf.f traps on ALOG(0) (FVS bug,
# docs/FVS_SOURCE_BUGS.md); those goldens come from the guarded private builds (HTG = BIAS, AK 0.1), byte-identical to stock
# on every AK/CI/IE/KT tiered keyfile.
# Fixtures + generator: test/fixtures/mistmod/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _MM_DIR = joinpath(@__DIR__, "..", "fixtures", "mistmod")
const _MM_TABLES = ["FVS_TreeList" => "Year,TreeIndex", "FVS_DM_Stnd_Sum" => "Year", "FVS_DM_Spp_Sum" => "Year,SpeciesFVS"]
# BC writes the metric tables (goldens from FVSbc_up; the "1-ULP TreeList_Metric drift" seen earlier was the stale
# FVSbc_dbfix reference — jl == FVSbc_up on every row).
const _MM_TABLES_BC = ["FVS_TreeList_Metric" => "Year,TreeIndex", "FVS_DM_Stnd_Sum_Metric" => "Year",
                       "FVS_DM_Spp_Sum_Metric" => "Year,SpeciesFVS"]
const _MM_VAR = Dict("ak" => FVSjl.SoutheastAlaska(), "bm" => FVSjl.BlueMountains(), "ca" => FVSjl.CentralCalifornia(),
    "ci" => FVSjl.CentralIdaho(), "cr" => FVSjl.CentralRockies(), "ec" => FVSjl.EastCascades(), "em" => FVSjl.EasternMontana(),
    "ie" => FVSjl.InlandEmpire(), "kt" => FVSjl.Kootenai(), "nc" => FVSjl.Klamath(), "oc" => FVSjl.OregonCoast(),
    "op" => FVSjl.Olympic(), "pn" => FVSjl.PacificNorthwest(), "so" => FVSjl.SouthCentralOregon(), "tt" => FVSjl.Teton(),
    "ut" => FVSjl.Utah(), "wc" => FVSjl.WestCascades(), "ws" => FVSjl.WestSierra(), "bc" => FVSjl.BritishColumbia())
_mm_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_mm_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_mm_field(v::Integer) = string(v)
_mm_field(v::AbstractString) = String(v)
_mm_field(::Missing) = "N"

function _mm_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_mm_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _MM_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_MM_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _MM_GOLD[(String(c), String(t))] = String(h)
end
const _MM_CASES = sort(unique(first.(collect(keys(_MM_GOLD)))))

@test length(_MM_CASES) == 31
@testset "MISTGMOD/MISTHMOD/MISTMORT vs live: $c" for c in _MM_CASES
    v = String(split(c, '_')[1])
    d = mktempdir()
    own = joinpath(_MM_DIR, "$c.db")               # a case-specific stands DB (ie_nonhost), else the tiered stand
    cp(isfile(own) ? own : joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_MM_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = _MM_VAR[v])
    gold = _mm_rows(read(joinpath(_MM_DIR, "$c.sum.save"), String))
    @test length(gold) == 6
    @test _mm_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for (t, order) in (v == "bc" ? _MM_TABLES_BC : _MM_TABLES)
        @test (t, _mm_hash(dbo, t, order)) == (t, _MM_GOLD[(c, t)])
    end
    SQLite.close(dbo)
end
