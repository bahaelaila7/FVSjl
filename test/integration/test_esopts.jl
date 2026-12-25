# test_esopts.jl — ESTAB SPECMULT / HTADJ (estb/esin.f options 7 / 15 → OPNEW activities 95 / 442, fetched by ESNUTR when due:
# strp/esnutr.f:50-91, estb/esnutr.f:60-104, ak/esnutr.f:72-118) vs the strict FVS<v>_up oracles: .sum rows + FVS_TreeList
# hashed cell-for-cell.
#
# FVSjl set XESMLT / HTADJ at keyword time, ignoring the date (a cycle-3 HTADJ already raised the cycle-2 plantings), took a
# blank value as the default (FVS: KEYDMP + FVS04, card ignored) and had no PARMS form for either. Ported: the cards schedule
# 95 / 442 (SPDECD species, the value), `esnutr_opts!` applies those due in IOPSRT order at the top of the ESNUTR seam
# (group / all / one species; the values persist), and PARMS evaluates at the ESTAB OPGET phase (:mult).
# BUDWORM (esin.f option 8): the IBWHST windows ESTIME (estb/estime.f) turns into BWB4/BWAF/SQBWAF/REGT/SQREGT at each of
# estab.f's five sites (:532/:567/:609/:642/:795) with that site's own (IEVTYR, KDT, TIME) — FVSjl had no BUDWORM keyword
# (ESTAB treated it as unknown) and fed every model BWB4=BWAF=0. *_bwtally/*_bwlong (IE/EM/KT dated tallies: ESDLAY's
# BBW1/BBW2/BBW branches), ie_budworm (AUTOES ingrowth), ie_bwcards (blank/0/inverted windows, the 21st window), ci_bwplant
# (CI's STOCKADJ-0 branch: planted LP ESSUBH reads :642). ie_lateprep*: site preps dated after the disturbance — IPREP 2|3
# plots run at TIME=FLOKDT+1−ZMECH|ZBURN (/ESHAP/, persisting into the TALLYTWO); FVSjl used ZHARV (2026 TPA 228 vs 208).
# tt_pp*: TT planted ponderosa pine (tt/essubh.f CASE(10)) into occupied stands — its PN reads the plot's BAAA(NNID)
# (strp/estab.f:349-352; FVSjl used the stale stand BA, record ES020424 start height 4.3706 vs live 4.3293) and UPRE(IPREP)
# with IPPREP from the plot data under LOAD=1 (strp/estab.f:207-226; FVSjl always sampled ESPREP's 75/20/5): single-point,
# 4-point, padded-point, >20-yr (LOAD cleared, :94-98) and MECHPREP/BURNPREP (ESETPR) stands.
# ie_ezcruise / ie_ezcruise_t / em_ezcruise / ie_ezcruise_na (automatic tallies off: not a bare stand): EZCRUISE (esin.f option 9, INADV=1 on a stand WITH inventory trees) — no ESB
# inventory-stocking calibration in the AUTOES ingrowth / dated TALLYONE (estab.f:319/511); FVSjl ignored the card.
# ie_design5 / kt_design5: a DESIGN card after the DATABASE block declaring 5 points for 4 tree-data points — the padded record-less
# point's PSLO/PASP are the stand slope/aspect (esplt2.f:184-193, :216-227); FVSjl sized the per-point topography at TreeSQL time
# and fed that point plot 1's (IE 2016 TPA 2410 vs 2378). Fixed in finalize_design! (standstats.jl).
# ie_ezcruise_d5: the same + EZCRUISE — INADV=1 but IPTKNT>0 (only an inventory with no projectable tree latches LSTKNT,
# initre.f:280-292), so the padded point keeps the stand slope; the separate estab.inv_bare latch is what does that.
# *_shade*: PLANT field 7 shade code 1/2 rescales each plot's planted TPA by its BAAA (strp/estab.f:441-462, estb/estab.f:992-1014,
# ls/estab.f:446-467); FVSjl ignored the field in every variant but AK.
# Fixtures + generator: test/fixtures/esopts/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _EO_DIR = joinpath(@__DIR__, "..", "fixtures", "esopts")
const _EO_VAR = Dict("ie" => FVSjl.InlandEmpire(), "ut" => FVSjl.Utah(), "ak" => FVSjl.SoutheastAlaska(),
                     "sn" => FVSjl.Southern(), "ls" => FVSjl.LakeStates(), "em" => FVSjl.EasternMontana(),
                     "kt" => FVSjl.Kootenai(), "ci" => FVSjl.CentralIdaho(), "tt" => FVSjl.Teton(),
                     "ne" => FVSjl.Northeast(), "cs" => FVSjl.CentralStates())
_eo_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_eo_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_eo_field(v::Integer) = string(v)
_eo_field(v::AbstractString) = String(v)
_eo_field(::Missing) = "N"

function _eo_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_eo_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _EO_GOLD = Dict{String,String}()
for l in eachline(joinpath(_EO_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, _, h = split(l)
    _EO_GOLD[String(c)] = String(h)
end
const _EO_CASES = sort(collect(keys(_EO_GOLD)))

@test length(_EO_CASES) == 50
@testset "SPECMULT/HTADJ vs live: $c" for c in _EO_CASES
    v = String(split(c, '_')[1])
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_EO_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = _EO_VAR[v])
    gold = _eo_rows(read(joinpath(_EO_DIR, "$c.sum.save"), String))
    @test length(gold) == 6
    @test _eo_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    @test _eo_hash(dbo, "FVS_TreeList", "Year,TreeIndex") == _EO_GOLD[c]
    SQLite.close(dbo)
end
