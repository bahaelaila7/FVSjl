# test_dvee.jl — the R9 Gevorkiantz '90xDVEE' volume model (NVEL volume/NVEL/r9vol.f R9VOL, r9init.f R9_MHTS/R9INIT,
# voleqdef.f R9_EQN, dvest.f DVEST) as fvsvol.f NATCRS drives it for VOLUME field 7 METHC=5 / BFVOLUME field 7 METHB=5|9 in
# CS/LS/NE, vs the strict FVS<v>_up oracles: .sum rows + FVS_TreeList + FVS_InvReference hashed cell-for-cell.
#
# FVSjl had only the CS pulp/sawlog cubic keyed by the FIA code (no R9_EQN surrogate map: 33 CS / 41 NE / 4 LS species
# volume as another species), hardcoded BFMIND 9 / BFTOPD 7.6, a Float32 sawlog sum (R9VOL's term1..3 are REAL*8), no
# BFVOLUME METHB (board always Clark; METHB 9 ignored), only board TABLE B, no BFPFLG equation check, HT2TD 0 / Clark feet
# instead of R9_MHTS log counts, and no CFTOPK/BFTOPK/defect on DVEE trees. Cases reach board tables A-F (VOLEQ 900-906 by
# variant/forest), the separate DVEE board call (BFTOPD≠SCFTOPD, LS/NE), MTOPP<0.1, top-kill, defect, thinning.
# Also: the deprecated method 8 ⇒ 6 remap (FVS47/FVS48, every table hashed), and FFE under METHC 5 — fmsvol.f OCFVOL → TWIGCF
# with IMC(0) = IDTREE(MAXTRE) ∈ {0, 1, 2, ≥3} per variant (ff_*: every output table hashed). Stand DBs: dbsrc.txt.
# Fixtures + generator: test/fixtures/dvee/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _DV_DIR = joinpath(@__DIR__, "..", "fixtures", "dvee")
const _DV_VAR = Dict("cs" => FVSjl.CentralStates(), "ls" => FVSjl.LakeStates(), "ne" => FVSjl.Northeast())
_dv_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d[ -]", l)]   # STDINFO blank age ⇒ "1995-999"
_dv_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_dv_field(v::Integer) = string(v)
_dv_field(v::AbstractString) = String(v)
_dv_field(::Missing) = "N"
function _dv_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_dv_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _DV_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_DV_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _DV_GOLD[(String(c), String(t))] = String(h)
end
const _DV_CASES = sort(unique(first.(collect(keys(_DV_GOLD)))))
const _DV_DB = Dict(String(a) => String(b) for (a, b) in (split(l) for l in eachline(joinpath(_DV_DIR, "dbsrc.txt")) if !isempty(strip(l))))
_dv_order(d, t) = t == "FVS_TreeList" ? "Year,TreeIndex" : t == "FVS_InvReference" ? "SpeciesNum" :
    join([String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($t)") if r.name != "CaseID"], ',')

@test length(_DV_CASES) == 38
@testset "DVEE volumes vs live: $c" for c in _DV_CASES
    v = String(split(c, '_')[c[1:3] == "ff_" ? 2 : 1])
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", _DV_DB[c]), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_DV_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = _DV_VAR[v])
    gold = _dv_rows(read(joinpath(_DV_DIR, "$c.sum.save"), String))
    @test length(gold) == 5
    @test _dv_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for ((cc, t), h) in sort(collect(_DV_GOLD))
        cc == c || continue
        @test (t, _dv_hash(dbo, t, _dv_order(dbo, t))) == (t, h)
    end
    SQLite.close(dbo)
end
