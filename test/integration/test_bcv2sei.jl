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
# Thirteen stands in fixtures/bcv2sei/stands.db. The first six share one 1540-tree list of small FD (trees from the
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
# Four V3 (LV2ATV false) stands, all kamdk01s's site under another BEC (2026-12-24):
#   sbsmm    KAM-SBSmm/03 on SBS15 (the small list, species cycling through all 15): the SBS logistic small-tree HTG over
#            the SBSCC CCF partition (regent.f:1249-1268, 1342-1393); DGCONS with no SSKONST block for any SBS series
#            ⇒ zero DG slopes (dgf.f:2194 GOTO 11); EP/OH's CASE (11,15) leaving DDS as the previous record's
#            (dgf.f:1950-1964); species without an ST_COEF fit still in REGENT's DO 30 (ZZRAN, XWT blend, DBH dub)
#   sbsdk    KAM-SBSdk/01 (no SBSdk series anywhere ⇒ every lookup falls to SBS/all) on the small-FD list
#   sbsmmh   sbsmm on SBS15h (a measured HTG on every record): the V3 small-tree height calibration (regent.f:1775-1925),
#            SBS form without the CCFL floor ⇒ FVS_CalibStats 'SM' rows
#   ichh     NEL-ICHmw2/01 on SBS15h: the same calibration with the log-linear ST_COEF EDH (regent.f:1836-1841)
# Five more (2026-12-24 gaps-1224):
#   sbpsmk / sbsdw1  CAR-SBPSmk/01 / CAR-SBSdw1/01 on SBS15. Stock FVSbc_up traps (SIGFPE) on both — SBPS takes the log-linear
#            HTGRL with the Zumrawi logistic constants (regent.f:1401 EXP overflow: INDEX('SBPS','SBS')=0) and the SBSdw1
#            logistic exponent underflows (:1392). Goldened from the private patched oracle FVSbc_sthgzone (SBPS routed to the
#            logistic model + the underflow guard; byte-identical to FVSbc_up wherever stock completes), see
#            docs/FVS_SOURCE_BUGS.md and docs/patches/livecrash_bc_sthgzone.patch.
#   sbsmmh10 / ichh10 / msdkh10  GROWTH FINTH 10 ⇒ NPER 2 in the small-tree height calibration (regent.f:1705-1734 DO 49
#            BA/CCF projection from the measured DG + the per-subcycle EDH loop :1816-1863), in SBS / ICH / V2 MSdk;
#            ichh10/msdkh10 on SBS15hd (SBS15h + measured DG).
# Four more (2026-12-24 fu-1224), from the private oracle FVSbc_calib (stock FVSbc_up traps on all four, docs/FVS_SOURCE_BUGS.md):
#   sbscal / sbscal10 / sbscal5  KAM-SBSmm/03 on SBS15hd (measured DG): the large-tree calibration aborts AT/AC (POOR SELECTION,
#            WCI 0 ⇒ stock dbscalib.f:180 LOG(1)/0; their FVS_CalibStats rows), then EP/OH's runaway DG drives an OH height
#            negative (stock htgf.f V3HTG HTM**x); default periods, GROWTH 0 10 0 10 10, and GROWTH 0 5 0 10 5 (FINT 5 +
#            FINTH 10: IFINT 5 = the inventory TreeList PrdLen, canada/bc/initre.f:2300).
#   sbsepoh  KAM-SBSmm/03 on BIGEPOH (EP/OH only, 20-100 cm): the dgf.f CASE (11,15) DDS is read before any record of the call
#            set it (stock: an undefined stack value ⇒ dgf.f:1987 trap; private: DATA DDS/0.0/, kept across calls) and
#            morts.f:660 (1−RIPP)**FINT underflows.
# Multi-stand keyfiles (cross-stand COMMON nothing resets between stands): carry_ich_sbs = ichh then sbsmm on SBS15 (the
# ICH /DGCOEFFS/ slopes reach SBS's DGCONS-skipped species, dgf.f:2191 GOTO 11; STG%SD regent.f:2093-2106; the ICH-slope
# heights reach the htgf.f:1656 SIZCAP); carry_v2_sbs = bigmsdk then sbsmm on BIGDG (V2big + measured DG: the V2
# ATTEN reaches SBS's DGDRIV XNOB; bigmsdk's COR hits the BC-only dgdriv.f:611 ln(4) cap).
# carry_ich_epoh / carry_v2_epoh (private oracle): ichh on SBS15 / bigmsdk on V2big, then sbsmm on EPOH / BIGEPOH — the
# EP/OH-only SBS stand's first DGF record reads the DDS the previous stand's last record left (V3 and V2 branches alike).
# Goldens (make_goldens.py, FVSbc_up 2026-12-23; V3 stands + CalibStats 2026-12-24): each .sum, plus a SHA-256 per stand×year over every
# FVS_TreeList_Metric column (CaseID excepted) at full Float64 bits, one over FVS_InvReference and one over FVS_CalibStats. So a 1-ULP difference in any tree record fails.
# Both bit-level fixes the oracle measured are therefore locked:
#   - the decimal POT literals (carkdc: .70 = 0x3F333333);
#   - BACHLO's ALOG = logf (msxk01: REGENT ZZRAN).

using Test, FVSjl, SQLite, SHA

const _V2S_DIR = joinpath(@__DIR__, "..", "fixtures", "bcv2sei")
const _V2S_STANDS = ["msxk01" => "V2blank", "kamdk03" => "V2blank", "nelwm01" => "V2blank", "carkdc" => "V2blank",
                     "neldef" => "V2blank", "kamdk01s" => "V2blank", "bigmsdk" => "V2big", "bigwm" => "V2big",
                     "pysi" => "V2py", "sbsmm" => "SBS15", "sbsdk" => "V2blank", "sbsmmh" => "SBS15h", "ichh" => "SBS15h",
                     "sbpsmk" => "SBS15", "sbsdw1" => "SBS15", "sbsmmh10" => "SBS15h", "ichh10" => "SBS15hd",
                     "msdkh10" => "SBS15hd", "sbscal" => "SBS15hd", "sbscal10" => "SBS15hd", "sbscal5" => "SBS15hd",
                     "sbsepoh" => "BIGEPOH"]
const _V2S_EXTRA = Dict(k => "GROWTH             0        10         0        10        10\n"
                        for k in ("sbsmmh10", "ichh10", "msdkh10", "sbscal10"))
_V2S_EXTRA["sbscal5"] = "GROWTH             0         5         0        10         5\n"
const _V2S_MULTI = ["carry_ich_sbs" => ["ichh" => "SBS15", "sbsmm" => "SBS15"],
                    "carry_v2_sbs" => ["bigmsdk" => "BIGDG", "sbsmm" => "BIGDG"],
                    "carry_ich_epoh" => ["ichh" => "SBS15", "sbsmm" => "EPOH"],
                    "carry_v2_epoh" => ["bigmsdk" => "V2big", "sbsmm" => "BIGEPOH"]]
_v2s_key(tmpl, st, trees, db, out) = replace(tmpl, "@STAND@" => st, "@TREES@" => trees, "@DB@" => db, "@OUT@" => out,
                                             "@EXTRA@\n" => get(_V2S_EXTRA, st, ""))
_v2s_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_v2s_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_v2s_field(v::Integer) = string(v)
_v2s_field(v::AbstractString) = String(v)
_v2s_field(::Missing) = "N"

function _v2s_table_hash(d, table, cond, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table $cond order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_v2s_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

# make_goldens.py's SHA-256s: per year over FVS_TreeList_Metric (rows by TreeId,TreeIndex), and "inv" over
# FVS_InvReference (by SpeciesNum); CaseID dropped.
function _v2s_year_hashes(dbfile, stand = "")
    d = SQLite.DB(dbfile)
    w = isempty(stand) ? "" : "StandID='$stand' and "
    years = [Int(r.Year) for r in SQLite.DBInterface.execute(d,
             "select distinct Year from FVS_TreeList_Metric where $(w)1 order by Year")]
    out = Dict{String,String}()
    for y in years
        out[string(y)] = _v2s_table_hash(d, "FVS_TreeList_Metric", "where $(w)Year=$y", "TreeId,TreeIndex")
    end
    wc = isempty(stand) ? "" : "where StandID='$stand'"
    out["inv"] = _v2s_table_hash(d, "FVS_InvReference", wc, "SpeciesNum")
    out["cal"] = _v2s_table_hash(d, "FVS_CalibStats", wc, "rowid")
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

@testset "BC V2 SEI + V3 SBS vs strict oracle: .sum + every TreeList record + InvReference + CalibStats, 5 cycles × 22 stands" begin
    tmpl = read(joinpath(_V2S_DIR, "stand.key.in"), String)
    d = mktempdir()
    cp(joinpath(_V2S_DIR, "stands.db"), joinpath(d, "stands.db"))
    nyears = 0
    for (st, trees) in _V2S_STANDS
        key = joinpath(d, "$st.key"); out = joinpath(d, "$st.out.db")
        write(key, _v2s_key(tmpl, st, trees, joinpath(d, "stands.db"), out))
        sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.BritishColumbia())
        gold = _v2s_rows(read(joinpath(_V2S_DIR, "$st.sum.save"), String))
        @test length(gold) == 6
        @test _v2s_rows(sum_jl) == gold
        hs = _v2s_year_hashes(out)
        for y in ["2020", "2030", "2040", "2050", "2060", "2070", "inv", "cal"]
            @test (st, y, get(hs, y, "missing")) == (st, y, _V2S_GOLD[(st, y)])
            nyears += 1
        end
    end
    @test nyears == 8 * 22
    # non-vacuity: the 22 stands really produce 22 different projections; the measured-HTG stands write
    # FVS_CalibStats 'SM' rows (the others an empty table) and FINTH 10 changes them (sbsmmh vs sbsmmh10); the measured-DG
    # SBS stands add the 'LG' rows incl. the POOR SELECTION AT/AC rows (sbscal*), and IFINT 5 moves the inventory PrdLen
    @test length(unique(_V2S_GOLD[(st, "2070")] for (st, _) in _V2S_STANDS)) == 22
    @test length(unique(_V2S_GOLD[(st, "cal")] for (st, _) in _V2S_STANDS)) == 9
    @test _V2S_GOLD[("sbsmmh", "cal")] != _V2S_GOLD[("sbsmmh10", "cal")]
    @test _V2S_GOLD[("sbscal", "2020")] != _V2S_GOLD[("sbscal5", "2020")]
end

@testset "BC cross-stand COMMON carry: multi-stand keyfiles mixing BEC zones vs strict oracle" begin
    tmpl = read(joinpath(_V2S_DIR, "stand.key.in"), String)
    d = mktempdir()
    cp(joinpath(_V2S_DIR, "stands.db"), joinpath(d, "stands.db"))
    for (case, stands) in _V2S_MULTI
        key = joinpath(d, "$case.key"); out = joinpath(d, "$case.out.db")
        write(key, join(replace(_v2s_key(tmpl, st, trees, joinpath(d, "stands.db"), out), "STOP\n" => "")
                        for (st, trees) in stands) * "STOP\n")
        sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.BritishColumbia())
        @test (case, _v2s_rows(sum_jl)) == (case, _v2s_rows(read(joinpath(_V2S_DIR, "$case.sum.save"), String)))
        for (st, _) in stands
            hs = _v2s_year_hashes(out, st)
            for y in ["2020", "2030", "2040", "2050", "2060", "2070", "inv", "cal"]
                @test (case, st, y, get(hs, y, "missing")) == (case, st, y, _V2S_GOLD[("$case:$st", y)])
            end
        end
    end
    # non-vacuity: the carried state changes the second stand (vs the same stand run alone)
    @test _V2S_GOLD[("carry_ich_sbs:sbsmm", "2070")] != _V2S_GOLD[("sbsmm", "2070")]
    # the EP/OH-only SBS stand reads the DDS the previous stand's last DGF record left (V3 ICH / V2 MSdk), not its own 0
    @test _V2S_GOLD[("carry_v2_epoh:sbsmm", "2070")] != _V2S_GOLD[("sbsepoh", "2070")]
end
