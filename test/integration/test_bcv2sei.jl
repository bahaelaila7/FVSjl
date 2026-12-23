# test_bcv2sei.jl — BC V2 (ESSF/MS/PP, LV2ATV) SEI recalibration (canada/bc/becset.f) vs the strict oracle FVSbc_up.
#
# BECSET resolves the stand's BEC site series into (IBEC, IBECX, IBECY) — from the KAM/CAR or NEL table, or CASE
# DEFAULT (MSdk/01, renamed) — giving LLTDGOK, SEICON, JBECY and the ITYPE override. These feed:
#   - DGCONS: DGCON = DGCON1(NI-average site) + DGCON2(SEI site terms); V2SEICOR = EXP(DGCON2) (dgf.f:2026-2070);
#   - DGF: CONSPP gets SEICCF (dgf.f:1869-1871);
#   - DGDRIV: DG ×= SEIMORT(JBECY) (dgdriv.f:236-239);
#   - MORCON: GMULT/REIN per species at POT(IPDG(ITYPE,IFOR)) and POT(IPDG2(ITYPE,IFOR)), × V2SEICOR
#     (morts.f:1004-1031);
#   - REGENT: RHCON += LOG(V2SEICOR) (regent.f:2032-2035); crown, htgf and regent use MAPHAB(ITYPE).
# Nine stands in fixtures/bcv2sei/stands.db. The first six share one 1540-tree list of small FD (trees from the
# V2-blank fixture, crowns filled from the oracle's cycle-0 PctCr) and differ only in BEC series and site:
#   msxk01   KAM-MSxk/01    0% 0° 1150 m   DEFAULT ⇒ renamed MSdk, ITYPE stays 4, JBECY = MSdk
#   kamdk03  KAM-MSdk/03   35% 210° 1300 m  matched ⇒ ITYPE 11
#   nelwm01  NEL-ESSFwm/01 20% 135° 1600 m  NEL table ⇒ ITYPE 19, JBECY = ESSFwm
#   carkdc   CAR-ESSFdc1/03 45% 300° 1500 m CAR uses the KAM table ⇒ ITYPE 27; ESSFdc1 not parameterised ⇒ JBECY 0
#   neldef   NEL-MSdm1/05  10% 90° 900 m    NEL DEFAULT ⇒ renamed MSdk
#   kamdk01s KAM-MSdk/01   30% 45° 1250 m   matched ⇒ ITYPE 21
# The other three use other tree sets:
#   bigmsdk / bigwm  KAM-MSdk/01 / NEL-ESSFwm/01 with 300 FD/LW/PL/SE/BL trees at 20-100 cm. They span every MORTMOD
#                    SEIMORT ramp; the small-FD stands never reach one, so a dropped SEIMORT survived there. They also
#                    exercise the unfloored backdated OLDPCT (crown.f:471).
#   pysi             the small-FD list with every 7th tree PY and PY site index 20 m: cratet.f:97-103 50-yr PY SITEAR
#                    (feet), reported in FVS_InvReference (hashed per stand).
# Goldens (make_goldens.py, 2026-12-23 FVSbc_up): each .sum, plus a SHA-256 per stand×year over every
# FVS_TreeList_Metric column (CaseID excepted) at full Float64 bits, and one over FVS_InvReference. So a 1-ULP difference in any tree record fails.
# Both bit-level fixes the oracle measured are therefore locked:
#   - the decimal POT literals (carkdc: .70 = 0x3F333333);
#   - BACHLO's ALOG = logf (msxk01: REGENT ZZRAN).

using Test, FVSjl, SQLite, SHA

const _V2S_DIR = joinpath(@__DIR__, "..", "fixtures", "bcv2sei")
const _V2S_STANDS = ["msxk01" => "V2blank", "kamdk03" => "V2blank", "nelwm01" => "V2blank", "carkdc" => "V2blank",
                     "neldef" => "V2blank", "kamdk01s" => "V2blank", "bigmsdk" => "V2big", "bigwm" => "V2big",
                     "pysi" => "V2py"]
_v2s_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_v2s_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_v2s_field(v::Integer) = string(v)
_v2s_field(v::AbstractString) = String(v)
_v2s_field(::Missing) = "N"

function _v2s_table_hash(d, table, cond, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table $cond order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_v2s_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

# make_goldens.py's SHA-256s: per year over FVS_TreeList_Metric (rows by TreeId,TreeIndex), and "inv" over
# FVS_InvReference (by SpeciesNum); CaseID dropped.
function _v2s_year_hashes(dbfile)
    d = SQLite.DB(dbfile)
    years = [Int(r.Year) for r in SQLite.DBInterface.execute(d,
             "select distinct Year from FVS_TreeList_Metric order by Year")]
    out = Dict{String,String}()
    for y in years
        out[string(y)] = _v2s_table_hash(d, "FVS_TreeList_Metric", "where Year=$y", "TreeId,TreeIndex")
    end
    out["inv"] = _v2s_table_hash(d, "FVS_InvReference", "", "SpeciesNum")
    SQLite.close(d)
    return out
end

const _V2S_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_V2S_DIR, "treelist.sha256"))
    st, y, h = split(l)
    _V2S_GOLD[(String(st), String(y))] = String(h)
end

# The oracle's own BECSET report ("LARGE-TREE DIAMETER-GROWTH RE-PARAMETERIZATION IS NOT AVAILABLE FOR …", FVSbc_up
# main output, one run per stand) gives the species WITHOUT LLTDGOK. CAR-ESSFdc1/03 lists all 15.
const _V2S_SPP = ["PW", "LW", "FD", "BG", "HW", "CW", "PL", "SE", "BL", "PY", "EP", "AT", "AC", "OC", "OH"]
@testset "BC V2 SEI: BECSET resolution (becset.f case tables, LLTDGOK, JBECY, ITYPE)" begin
    # (ecoregion, ITYPE, JBECY = index into BC_SEI_SZN with 0 = not parameterised, species NOT available)
    for (eco, itype, jbecy, na) in (
            ("KAM-MSxk/01", 4, 6, "PW,HW,CW,PY,EP,AT,AC,OC,OH"),
            ("KAM-MSdk/03", 11, 6, "PW,HW,CW,PY,EP,AT,AC,OC,OH"),
            ("NEL-ESSFwm/01", 19, 5, "PW,LW,FD,HW,CW,PL,PY,EP,AT,AC,OC,OH"),
            ("CAR-ESSFdc1/03", 27, 0, "PW,LW,FD,BG,HW,CW,PL,SE,BL,PY,EP,AT,AC,OC,OH"),
            ("NEL-MSdm1/05", 4, 6, "PW,HW,CW,PY,EP,AT,AC,OH"),
            ("KAM-MSdk/01", 21, 6, "PW,HW,CW,PY,EP,AT,AC,OC,OH"))
        s = FVSjl.StandState(FVSjl.BritishColumbia())
        s.plot.eco_unit = eco; s.plot.elevation = 12f0; s.plot.slope = 0.3f0; s.plot.aspect = 1f0
        c = FVSjl.bc_v2_bec!(s)
        @test (eco, c.bc_itype) == (eco, itype)
        @test (eco, c.bc_jbecy) == (eco, jbecy)
        @test (eco, join([_V2S_SPP[i] for i in 1:15 if !c.bc_lltdgok[i]], ",")) == (eco, na)
        @test all(c.bc_v2seicor[i] != 1f0 for i in 1:15 if c.bc_lltdgok[i])
        @test all(c.bc_v2seicor[i] == 1f0 for i in 1:15 if !c.bc_lltdgok[i])
    end
end

@testset "BC V2 SEI vs strict oracle: .sum + every TreeList record + InvReference, 5 cycles × 9 stands" begin
    tmpl = read(joinpath(_V2S_DIR, "stand.key.in"), String)
    d = mktempdir()
    cp(joinpath(_V2S_DIR, "stands.db"), joinpath(d, "stands.db"))
    nyears = 0
    for (st, trees) in _V2S_STANDS
        key = joinpath(d, "$st.key"); out = joinpath(d, "$st.out.db")
        write(key, replace(tmpl, "@STAND@" => st, "@TREES@" => trees, "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
        sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.BritishColumbia())
        gold = _v2s_rows(read(joinpath(_V2S_DIR, "$st.sum.save"), String))
        @test length(gold) == 6
        @test _v2s_rows(sum_jl) == gold
        hs = _v2s_year_hashes(out)
        for y in ["2020", "2030", "2040", "2050", "2060", "2070", "inv"]
            @test (st, y, get(hs, y, "missing")) == (st, y, _V2S_GOLD[(st, y)])
            nyears += 1
        end
    end
    @test nyears == 63
    # non-vacuity: the nine stands really produce nine different projections
    @test length(unique(_V2S_GOLD[(st, "2070")] for (st, _) in _V2S_STANDS)) == 9
end
