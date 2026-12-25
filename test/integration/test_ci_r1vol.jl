# test_ci_r1vol.jl — CI on its one REGION-1 forest (Nez Perce, KODFOR 117) vs FVSci_up.
#
# ci/sitset.f:185-210 calls VOLEQDEF with IREGN = KODFOR/100, so 117 gets NVEL voleqdef.f R1_EQN — INGY Flewelling
# I00FW2W* for the conifers (WB → I00FW2W012, LM → 073, OS → 260), R6 Behre 616BEHW231 for PY, R1 Kemp 102DVEW746/060/740
# for AS/WJ/CW, R2 aspen 200DVEW746 for OH, R4 woodland 400DVEW475 for MC — and fvsvol.f passes IREGN 1 to VOLINIT.
# FVSjl used the region-4 table (400MATW / I15FW2W) on every CI forest: forest-117 MCuFt 758 vs 725, BdFt 3633 vs 3162.
#
#   nezperce  30-tree conifer stand (incl. dead-top 96 / broken-top 97 records), 6 cycles: .sum + full FVS_TreeList /
#             FVS_Summary / FVS_InvReference.
#   allsp     every CI species at DBH 3-31 + top-killed / broken-top / standing-dead records, FFE CARBREPT + SNAGSUM:
#             .sum + full FVS_TreeList + Summary / InvReference / FVS_Carbon / FVS_SnagSum (the FFE FMSVOL path,
#             ffe_west_nocut → ci_natcrs).
#   allsp412  the same list on region-4 forest 412 (allsp.tre). The full TreeList pins (a) the MC 47502 / CW,OH 74902
#             Bechtold crown widths, whose Hopkins index comes from the ci/grinit.f:233-234 TLAT/TLONG 44/114 default
#             (jl had 0/0 ⇒ HI clamped, CrWidth off up to 2.7 ft), and (b) the ci/dgf.f:422 BAL = ((1−PCT/100)·BA)/100
#             evaluation order for WB/PY/LM (jl's (1−PCT/100)·(BA/100) left LM/WB DBH 1 ULP off ⇒ one LM TPA/MortPA).
#   woodbig   WJ / MC at DBH 92-112 (gen_trees.py woodbig): ci/regent.f XMIN/XMAX 90/99 leave them to ci/htgf.f CASE(14)
#             (HTG=0.1) and CASE(15) (MC: FINDAG + SO-variant POTHTG·HTGMOD, HGMDCR (ICR/100)**3.0 powf, H≥HTMAX=20 ⇒ 0.1).
#             FVSjl ran both through the NI-conifer EXP(CON+HDGCOF·ALOG(DG))+BIAS form.
# Goldens: make_goldens.py (FVSci_up 2026-12-23; woodbig 2026-12-24), SHA-256 over the table rows, full Float64 bits.

using Test, FVSjl, SQLite, SHA

const _CIR1_DIR = joinpath(@__DIR__, "..", "fixtures", "ci_r1vol")
const _CIR1_CASES = [
    "nezperce" => [("FVS_TreeList", nothing, "Year,TreeId,TreeIndex"), ("FVS_Summary", nothing, "Year"),
                   ("FVS_InvReference", nothing, "rowid")],
    "allsp" => [("FVS_TreeList", nothing, "Year,TreeId,TreeIndex"), ("FVS_Summary", nothing, "Year"),
                ("FVS_InvReference", nothing, "rowid"), ("FVS_Carbon", nothing, "Year"), ("FVS_SnagSum", nothing, "Year")],
]
push!(_CIR1_CASES, "allsp412" => _CIR1_CASES[2][2])
push!(_CIR1_CASES, "woodbig" => [("FVS_TreeList", nothing, "Year,TreeId,TreeIndex"), ("FVS_Summary", nothing, "Year")])
const _CIR1_TRE = Dict("allsp412" => "allsp")   # case → tree-data stem (make_goldens.py TRE)
_cir1_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_cir1_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_cir1_field(v::Integer) = string(v)
_cir1_field(v::AbstractString) = String(v)
_cir1_field(::Missing) = "N"

function _cir1_table_hash(d, table, cols, order)
    tbl = split(table, ':')[1]
    cl = cols === nothing ?
        [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($tbl)") if r.name != "CaseID"] :
        split(cols, ',')
    isempty(cl) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cl, ',')) from $tbl order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_cir1_field(getproperty(r, Symbol(c))) for c in cl), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _CIR1_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_CIR1_DIR, "tables.sha256"))
    c, t, h = split(l)
    _CIR1_GOLD[(String(c), String(t))] = String(h)
end

_cir1_q(d, sql) = [Tuple(r) for r in SQLite.DBInterface.execute(d, sql)]

@testset "CI region-1 Nez Perce (117) volume equations vs FVSci_up" begin
    @test FVSjl.ci_vol_eq_table(1) == FVSjl.CI_VOL_EQ_R1 && FVSjl.ci_iregn(1) == 1
    @test all(FVSjl.ci_iregn(i) == 4 for i in 2:6)
    d = mktempdir()
    for (c, tables) in _CIR1_CASES
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        cp(joinpath(_CIR1_DIR, "$(get(_CIR1_TRE, c, c)).tre"), joinpath(d, "$c.tre"); force = true)
        write(key, replace(read(joinpath(_CIR1_DIR, "$c.key.in"), String), "@OUT@" => out))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.CentralIdaho()), d)
        gold = _cir1_rows(read(joinpath(_CIR1_DIR, "$c.sum.save"), String))
        @test length(gold) >= 4
        @test (c, _cir1_rows(sum_jl)) == (c, gold)
        db_out = SQLite.DB(out)
        for (t, cols, order) in tables
            @test (c, t, _cir1_table_hash(db_out, t, cols, order)) == (c, t, _CIR1_GOLD[(c, t)])
        end
        # non-vacuity: the region-1 equations are the ones reported, and the families under test carry volume
        eqs = Dict(_cir1_q(db_out, "select SpeciesFVS, CFVolEq from FVS_InvReference"))
        if c == "woodbig"    # ci/htgf.f CASE(14)/(15) executed: WJ HTG 0.1 and MC HTG > 0.1 (FINDAG growth) at D >= 99 (no REGENT blend)
            @test only(only(_cir1_q(db_out, "select count(*) from FVS_TreeList where Year = 2000 and SpeciesFVS = 'WJ' and DBH >= 99 and HtG = 0.10000000149011612"))) >= 1
            @test only(only(_cir1_q(db_out, "select count(*) from FVS_TreeList where Year = 2000 and SpeciesFVS = 'MC' and DBH >= 99 and HtG > 0.5"))) >= 2
            SQLite.close(db_out); continue
        end
        if c == "allsp412"   # region-4 table on 412; non-vacuity of the Hopkins-index crown widths (MC/CW/OH off cap)
            @test eqs["DF"] == "I15FW2W202" && eqs["MC"] == "400DVEW475" && eqs["OH"] == "400MATW108"
            @test only(only(_cir1_q(db_out, "select count(*) from FVS_TreeList where Year = 1990 and SpeciesFVS in ('MC','CW','OH') and CrWidth < 35 and CrWidth <> 29"))) >= 20
            SQLite.close(db_out); continue
        end
        @test eqs["DF"] == "I00FW2W202" && eqs["PY"] == "616BEHW231" && eqs["WJ"] == "102DVEW060" && eqs["OH"] == "200DVEW746"
        if c == "nezperce"   # top-killed / broken-top conifers volumed through FW2 + CFTOPK/BFTOPK
            @test only(only(_cir1_q(db_out, "select count(*) from FVS_TreeList where Year = 1990 and TruncHt > 0 and BdFt > 0"))) >= 1
        else                 # every non-FW2 family: Behre PY, R1 Kemp AS/WJ/CW, R2 aspen OH board + merch at cycle 0
            for sp in ("PY", "AS", "WJ", "CW", "OH")
                @test only(only(_cir1_q(db_out, "select count(*) from FVS_TreeList where Year = 1990 and SpeciesFVS = '$sp' and BdFt > 0 and MCuFt > 0"))) >= 5
            end
            @test only(only(_cir1_q(db_out, "select count(*) from FVS_TreeList where Year = 1990 and TruncHt > 0 and SpeciesFVS in ('PY','AS','WJ','CW','OH')"))) == 10
        end
        SQLite.close(db_out)
    end
end
