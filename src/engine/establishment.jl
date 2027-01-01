# =============================================================================
# establishment.jl — regeneration / establishment (ESNUTR → ESTAB)
#
# Ported from: base/esnutr.f (cycle hook) + base/estab.f (tree creation) +
# base/estab_helpers.f (ESSUBH/ESTIME) + base/esinit.f.
#
# SN's PARTIAL (keyword-driven) establishment model: no auto-ingrowth. When an
# ESTAB packet scheduled PLANT(430)/NATURAL(431) activities are due, ESTAB creates
# the regen trees. A single bare plot (NPTIDS=1) is replicated MINREP=50 times: each
# replicate independently draws an established HEIGHT per species (ESSUBH height-at-
# age + a BACHLO draw on the establishment RNG), and contributes one record per
# species carrying plantedTPA·survival/100 / dupnpt TPA (400/50 = 8) ⇒ 50×2 = 100
# records, 800 TPA. The trees enter AFTER growth+mortality (GRADD order) so they're
# fresh (full TPA) this period; their DBH is derived from the established height.
# =============================================================================

# =============================================================================
# es_pasmax_xcsmax — PASSALL / PASMAX excess-tree cap (estab.f:1288,1318-1321).
#
# When a plot's per-species EXCESS regeneration count (integer-valued, incremented by
# 1.0 per non-"best" tree) is passed to the tree list it is broken into IBRKUP records
# (≈1 record per 5 excess trees), each carrying the SAME per-record excess XCSMAX. The
# PASSALL keyword's PASMAX caps that per-record count so the TOTAL excess passed for the
# species cannot exceed PASMAX (esin.f echo: "MAXIMUM NUMBER OF EXCESS TREES PASSED PER
# PLOT PER SPECIES"). The record PROB scales LINEARLY with XCSMAX, so this is a purely
# DETERMINISTIC post-draw scaling — it consumes NO RNG draw.
#
#   IBRKUP = INT(EXCESS/5.0 + 1.0)          (estab.f:1288)
#   XCSMAX = EXCESS/BRKUP                    (estab.f:1318)
#   FTEMP  = PASMAX/BRKUP                    (estab.f:1319)
#   IF (XCSMAX > FTEMP) XCSMAX = FTEMP       (estab.f:1320-1321)  ← the cap
#
# Returns (xcsmax, ibrkup). Faithful transcription; VALIDATED BIT-EXACT against the live
# instrumented FVSie oracle (single-.o estab.f dump swap) across EXCESS 1..6 × PASMAX
# {1,5}: e.g. (EXCESS=6,PASMAX=5)→BRK=2,XCS=2.5 (uncapped 3.0 → capped), (EXCESS=5,
# PASMAX=1)→BRK=2,XCS=0.5, (EXCESS=4,PASMAX=5)→BRK=1,XCS=4.0 (uncapped, 4<5). See
# test/unit/test_estab_passall.jl. Default PASMAX=5 (CONFID, esinit.f:50); the AUTOES
# ingrowth path overrides PASMAX=15 (estab.f:249, NTALLY==99). Called per plot × species by the
# estb tally (inlandempire/establishment.jl, the NOTE/EXCESS split) with est.pasmax (PASSALL).
# =============================================================================
function es_pasmax_xcsmax(excess::Real, pasmax::Real)
    exc = Float32(excess)
    ibrkup = trunc(Int, exc / 5f0 + 1f0)          # INT(EXCESS/5.0 + 1.0)
    brk = Float32(ibrkup)
    xcsmax = exc / brk                            # EXCESS/BRKUP
    ftemp = Float32(pasmax) / brk                 # PASMAX/BRKUP
    xcsmax > ftemp && (xcsmax = ftemp)            # cap
    return xcsmax, ibrkup
end

const _ES_MINREP = 50          # MINREP: target plot replication (esinit.f) — the DEFAULT for
                               # Establishment.minrep (state.jl); the live value is per-stand via the
                               # MINPLOTS keyword (esin.f opt 20), read at both idup call sites as est.minrep.

# XMIN: per-species establishment min height (blkdat.f) lives in
# data/southern/species_coefficients.csv as the `estab_min_ht` column (= sn/blkdat.f:67-76 DATA XMIN, all 90 species; LS = ls/blkdat.f:80-87).
# HHTMAX: per-species max establishment height (blkdat.f).
const _ES_HHTMAX = Float32[23.0,27.0,21.0,21.0,22.0,20.0,24.0,18.0,18.0,17.0,22.0,
    (20.0 for _ in 12:90)...]

# NE HHTMAX: per-species MAX established height (ne/blkdat.f DATA HHTMAX/, 108 values). A HARD cap on the
# grown establishment height (not the soft site-curve HTMAX) — e.g. YB(30)=22, WO(55)=16 are reached exactly
# by live (all trees clamped). The SN _ES_HHTMAX above is wrong for NE (it uses a 20-ft fill for sp≥12).
const _NE_ES_HHTMAX = Float32[
    20,24,18,16,18,16,16,18,20,14, 14,16,16,16,16,16,16,16,14,14,
    16,18,12,20,16,20,16,16,18,22, 20,18,18,18,14,14,14,14,18,14,
    24,24,18,24,28,24,18,20,20,24, 24,20,20,26,16,14,12,12,16,16,
    14,16,14,16,16,12,20,16,16,14, 16,12,12,12,12,12,12,18,20,12,
    20,20,20,20,16,16,16,24,14,24, 32,18,16,16,16,16,12,10,16,18,
    30,20,20,18,16,20,20,30]

# NE ESSUBH per-species reference age CARAGE (essubh.f DATA MAPNE/, 108 values — DISTINCT from the htcalc
# curve-index MAPNE). The planted base height is (NC-128 height at this age / this age) · min(5, TIME−DELAY).
const _NE_ESSUBH_REFAGE = Int[
    20,10,15,20,15,20,20,20, 5,20, 15,20,20,10,20,20,20,20,20,10,
    10,15,20,15,10,20,20,20,20,20, 20,20,20,20,20,20,20,20,20,20,
    20,20,20,35,35,20,10,20,20,20, 10,20,15,20,10,10,10,10,10,10,
    10,30,10,10,30,30,20,10,10,20, 10,10,10,20,10,10,10,20,20,10,
    25,25,10,25,25,10,10,20,10,10, 10,10,20,20,20,20,20,10,10,10,
    10,10,10,10,10,10,10,10]

# CS ESSUBH per-species reference age CARAGE (cs/essubh.f DATA MAPCS/, 96 values — DISTINCT from the
# htcalc curve-index MAPCS). Same NE-style base height = (NC-128 height at CARAGE / CARAGE)·min(5, TIME−DELAY).
const _CS_ESSUBH_REFAGE = Int[
    10,10,10,15,20,10,5,20,20,25, 25,25,25,20,20,20,20,20,20,20,
    20,10,20,20,20,35,20,15,20,10, 15,20,20,20,10,20,20,20,20,20,
    20,20,20,20,20,35,10,20,10,10, 10,10,10,30,10,30,10,10,10,10,
    20,10,35,30,10,10,20,10,10,20, 20,10,10,20,20,20,10,20,20,20,
    20,10,10,10,10,10,10,10,10,20, 10,20,25,20,10,10]

# CS planted/regen height cap HHTMAX (cs/blkdat.f DATA HHTMAX/, 96 species). Clamps the REPORTED
# seedling height (estab.f:496 / esgent.f:64); the DBH is taken from the UNCAPPED grown height.
const _CS_ES_HHTMAX = Float32[
    16,27,14,14,14,16,20,20,18,16, 20,20,16,14,14,14,18,14,14,14,
    14,14,14,14,18,28,20,24,20,16, 18,26,16,14,12,20,16,20,12,20,
    24,16,16,24,24,24,16,20,16,16, 16,20,12,16,14,12,12,20,16,20,
    14,14,20,16,20,14,20,20,18,20, 20,12,20,24,20,20,24,20,24,20,
    18,18,20,32,10,20,20,18,16,20, 12,20,20,20,20,16]

# LS planted/regen height cap HHTMAX (ls/blkdat.f DATA HHTMAX/, 68 species) + ESSUBH reference age CARAGE
# (ls/essubh.f DATA MAPLS/, 68 species — DISTINCT from the htcalc MAPLS curve map).
const _LS_ES_HHTMAX = Float32[14,20,18,18,20,18,18,20,16,24,16,16,16,16,18,24,24,18,20,26,16,12,20,22,16,16,16,14,24,16,16,14,12,20,16,20,20,14,14,20,20,24,18,20,18,20,20,24,10,16,18,20,20,20,12,18,16,20,16,24,30,20,20,20,32,20,18,20]
const _LS_ESSUBH_REFAGE = Int[20,15,20,20,5,15,15,20,20,10,20,20,10,10,20,35,15,15,20,20,20,20,20,20,20,20,20,20,20,10,30,10,10,20,10,10,20,20,20,20,20,20,20,20,20,20,10,10,10,10,10,10,10,20,10,10,10,10,25,20,10,10,10,10,10,10,10,10]
# canada/on/blkdat.f:54-72 DATA XMIN / HHTMAX (72 species; the first 68 HHTMAX = LS's). ON has no :estab_min_ht column
# in its species CSV, so an ON ESTAB/PLANT/STOCKADJ cycle crashed with KeyError :estab_min_ht.
const _ON_ES_XMIN = Float32[
 0.33,0.33,0.25,0.25,0.33,0.25,0.25,0.33,0.25,0.50, 0.33,0.25,0.25,0.33,0.33,0.42,0.42,0.42,1.00,0.42,
 0.33,0.33,0.50,0.42,0.33,0.25,0.25,0.25,0.42,0.33, 0.33,0.25,0.33,0.42,0.33,1.40,0.50,0.33,0.33,0.42,
 0.42,0.42,0.42,0.50,0.33,0.33,0.42,0.58,0.33,0.33, 0.25,2.10,0.42,0.50,0.25,0.25,0.25,0.42,0.33,0.58,
 0.33,2.10,0.33,4.70,1.00,2.10,0.50,2.10,0.33,0.33, 0.25,0.25]
const _ON_ES_HHTMAX = Float32[14,20,18,18,20,18,18,20,16,24,16,16,16,16,18,24,24,18,20,26,16,12,20,22,16,16,16,14,24,16,16,14,
 12,20,16,20,20,14,14,20,20,24,18,20,18,20,20,24,10,16,18,20,20,20,12,18,16,20,16,24,30,20,20,20,32,20,18,20,14,20,18,16]

# ESSUBH fixed base heights. ca/essubh.f == oc/essubh.f (GO TO labels 10/40→1.0, 20/50→2.0, 30→3.0);
# ws/essubh.f SELECT CASE (41 = the PY site form, handled inline).
const _CA_ESSUBH_HHT = Float32[2,2,2,2,1,1,2,2,1,3, 3,3,3,3,2,2,2,2,2,2, 3,2,2,1,2,2,2,2,2,1, 1,2,2,2,2,2,2,2,1,1,
                               2,2,2,2,2,2,2,2,2,2]
const _WS_ESSUBH_HHT = let h = zeros(Float32, 43)
    for i in (1, 11, 24, 3, 13, 4, 23, 5); h[i] = 2f0; end
    for i in (2, 22, 42); h[i] = 1f0; end
    for i in (28:33..., 40, 43, 34:39...); h[i] = 7f0; end
    h[6] = 0.8f0; h[7] = 5f0; h[8] = 4f0; h[18] = 4f0; h[9] = 3f0; h[10] = 3f0
    for i in (12, 14, 15, 16, 17, 19, 20, 25, 26, 27); h[i] = 3f0; end
    h[21] = 0.5f0
    h
end

# The establishment XMIN / HHTMAX of the variants whose species CSV has no :estab_min_ht column (their ESTAB/PLANT/
# NATURAL cycle crashed with KeyError :estab_min_ht — the stock tests/FVS<v> keys of KT, SO, CA, BC).
# kt/blkdat.f DATA XMIN / HHTMAX (MAXSP 11)
const _KT_ES_XMIN = Float32[1, 1, 1, 0.5, 0.5, 0.5, 1, 0.5, 0.5, 1, 0.5]
const _KT_ES_HHTMAX = Float32[23, 27, 21, 21, 22, 20, 24, 18, 18, 17, 22]
# so/blkdat.f DATA XMIN / HHTMAX (MAXSP 33)
const _SO_ES_XMIN = Float32[1, 1, 1.5, 1.5, 0.5, 0.5, 1.5, 0.5, 0.8, 1.3, 0.5, 1.5, 0.8, 0.5, 1, 1, 1, 0.5, 1, 1, 1, 1, 1, 6, 1, 1, 1.5, 1, 1, 1, 1, 1.5, 1]
const _SO_ES_HHTMAX = Float32[23, 27, 21, 21, 22, 20, 20, 18, 20, 17, 6, 21, 20, 21, 20, 23, 27, 22, 20, 20, 20, 50, 20, 16, 20, 20, 20, 20, 20, 20, 20, 21, 20]
# ws/blkdat.f DATA XMIN / HHTMAX (MAXSP 43)
const _WS_ES_XMIN = Float32[2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 2, 1, 2, 1, 1, 1, 1, 2, 1, 1, 0.5, 2, 2, 2, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 2, 2]
const _WS_ES_HHTMAX = Float32[27, 21, 21, 22, 20, 18, 18, 17, 20, 20, 27, 20, 21, 20, 20, 20, 20, 17, 20, 20, 9, 21, 22, 27, 20, 20, 20, 24, 24, 24, 24, 24, 24, 22, 22, 22, 22, 22, 22, 24, 20, 23, 24]
# ca/blkdat.f DATA XMIN / HHTMAX 50*20 (MAXSP 50)
const _CA_ES_XMIN = Float32[0.5, 0.5, 0.3, 0.8, 0.8, 0.8, 0.8, 0.3, 0.5, 1.2, 1, 1, 1, 1, 1, 0.8, 0.8, 1, 0.8, 1.2, 1, 0.5, 1, 0.3, 0.8, 1, 0.5, 1, 1, 0.8, 1, 0.8, 1, 0.5, 0.8, 0.8, 0.5, 0.8, 0.5, 0.8, 1, 0.5, 1, 1.2, 1.2, 1, 0.3, 0.5, 0.75, 1]
const _CA_ES_HHTMAX = Float32[20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20]
# oc/blkdat.f DATA XMIN / HHTMAX MAXSP*20 (MAXSP 50)
const _OC_ES_XMIN = Float32[0.5, 0.5, 0.3, 0.8, 0.8, 0.8, 0.8, 0.3, 0.5, 1.2, 1, 1, 1, 1, 1, 0.8, 0.8, 1, 0.8, 1.2, 1, 0.5, 1, 0.3, 0.8, 1, 0.5, 1, 1, 0.8, 1, 0.8, 1, 0.5, 0.8, 0.8, 0.5, 0.8, 0.5, 0.8, 1, 0.5, 1, 1.2, 1.2, 1, 0.3, 0.5, 0.75, 1]
const _OC_ES_HHTMAX = Float32[20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20]
# canada/bc blkdat.f:47-55 DATA XMIN / HHTMAX (MAXSP 15)
const _BC_ES_XMIN = Float32[1, 1, 1, 0.5, 0.5, 0.5, 1, 0.5, 0.5, 1, 1, 1, 1, 1, 1]
const _BC_ES_HHTMAX = Float32[23, 27, 21, 21, 22, 20, 24, 18, 18, 17, 20, 20, 20, 21, 20]

# Establishment min-height (XMIN) + max seedling height (HHTMAX) per species — from each variant's
# blkdat.f (VERIFIED: IE blkdat.f:62 XMIN == _IE_ES_XMIN). EM/BM/UT/CI had no establishment.jl ⇒ the dispatch
# fell to the missing `:estab_min_ht` coef ⇒ KeyError crash on ESTAB/PLANT-keyword stands (full utt01/emt01/
# bmt01). NOTE: blkdat.f XMIN (establishment), NOT regent.f XMIN (small-tree/regen — a DIFFERENT array).
const _EM_ES_XMIN   = Float32[1,1,1,1,0.5,0.5,1,0.5,0.5,1,3,6,3,3,3,3,6,0.5,3]
const _EM_ES_HHTMAX = Float32[23,27,21,27,18,6,24,18,18,17,16,16,16,16,16,16,16,22,16]
const _BM_ES_XMIN   = Float32[0.9,1.7,1,1,0.5,0.5,1.3,0.5,0.5,1,1,1,1,1,6,1,1,1]
const _BM_ES_HHTMAX = Float32[23,27,21,21,22,6,24,18,18,17,23,9,20,20,16,20,17,20]
const _UT_ES_XMIN   = Float32[1,1,1,0.5,0.5,6,1,0.5,0.5,1,0.5,0.5,0.5,0.5,0.5,0.5,0.5,3,3,0.5,0.5,3,0.5,0.5]
const _UT_ES_HHTMAX = Float32[9,9,10,7,7,16,10,7,7,10,6,6,10,6,6,6,9,16,16,6,6,16,9,10]
const _CI_ES_XMIN   = Float32[1,1,1,0.5,0.5,0.5,1,0.5,0.5,1,1,1,6,0.5,0.5,1,3,0.5,3]
const _CI_ES_HHTMAX = Float32[23,27,21,21,22,20,24,18,18,17,27,27,16,6,6,27,16,22,16]
# EC (East Cascades, MAXSP=32) establishment min height XMIN / max seedling height HHTMAX — ec/blkdat.f:140,153.
const _EC_ES_XMIN   = Float32[1,1,1,0.5,0.5,0.5,1,0.5,0.5,1,1,0.5,1,1,1,0.5,1.5,1,1,1,1,1,1,1,1,1,1,1,1,1,0.5,1]
const _EC_ES_HHTMAX = Float32[23,27,21,21,22,20,24,18,18,17,20,22,20,20,20,20,20,20,20,20,20,50,20,20,20,20,20,20,20,20,22,20]
# NC (Klamath) establishment per-species min height (XMIN) / max sprout height (HHTMAX) — nc/blkdat.f:73,80.
const _NC_ES_XMIN   = Float32[1,1,1,0.5,1,0.5,0.5,1,0.5,1,1,1]
const _NC_ES_HHTMAX = Float32[27,31,25,25,26,24,28,20,20,18,26,25]
# NC subsequent/planted base height (nc/essubh.f): a FIXED per-species table (no age/site/EMSQR),
# clamped [XMIN,HHTMAX] by the shared engine (like UT/TT).
const _NC_ESSUBH_HHT = Float32[1,1,1,1,7,1,7,7,1,0.8,7,2]
# OP (Olympic, MAXSP=39) establishment min height XMIN / max sprout height HHTMAX — op/blkdat.f:69-72
# (DATA XMIN/ 1.0, 2*1.5, 7*1.0, 1.4, 3*1.0, 1.3, 1.5, 13*1.0, 1.5, 9*1.0 /  and  HHTMAX/ 21*20.0,50.0,17*20.0 /).
# These are the ESCOMN establishment arrays (NOT regent.f XMIN). OP essubh.f builds its planted-seedling
# height from op/smhgdg.f (Gould–Harrington small-tree height growth), so there is no fixed ESSUBH_HHT table.
const _OP_ES_XMIN   = Float32[1.0, 1.5, 1.5, 1,1,1,1,1,1,1, 1.4, 1,1,1, 1.3, 1.5,
                              1,1,1,1,1,1,1,1,1,1,1,1,1, 1.5, 1,1,1,1,1,1,1,1,1]
const _OP_ES_HHTMAX = Float32[fill(20f0, 21)..., 50f0, fill(20f0, 17)...]

# BM (Blue Mountains) estab-model species → SUMSP slot map (esaddt.f:150-167): the .es1 payload
# reports per-species TPA<1" for these eight species. Non-BM variants just report 0 in every slot
# (the payload only matters to a real external BM model; the bridge's A/B rides on the .es2).
const _ES_ADDT_BMMAP = Dict{Int,Int}(4=>1, 9=>2, 2=>3, 7=>4, 1=>5, 8=>6, 10=>7)

# esaddt.f:126-176 — write the `.es1` stand summary the external regeneration model reads. The
# header (stand id, planting year IPYR, ADDTREES field-2 offset) is exact; the density block is a
# best-effort port of the Blue-Mountains payload (habitat/slope/aspect/elevation, pre/post SDI & BA
# over GROSPC, stand TPA>1", per-species TPA<1"). Fortran right-justifies A30/I30/F30.1 fields.
function write_es1(s::StandState, path::AbstractString, sid::AbstractString, ipyr::Int, iyr1::Int32)
    t = s.trees; p = s.plot
    grospc = p.gross_space > 0f0 ? p.gross_space : 1f0
    sumsp = zeros(Float32, 8); sum1 = 0f0
    # the copy of the strip-establishment variants (strp/esaddt.f:166) counts species 3 as PSME, that of the others (estb/esaddt.f:165) species 5
    psme = variant_code(s.variant) in ("AK", "CI", "EM", "IE", "KT") ? 5 : 3
    @inbounds for i in 1:t.n
        if t.dbh[i] > 1f0
            sum1 += t.tpa[i]
        else
            slot = Int(t.species[i]) == psme ? 8 : get(_ES_ADDT_BMMAP, Int(t.species[i]), 0)
            slot > 0 && (sumsp[slot] += t.tpa[i])
        end
    end
    open(path, "w") do io
        println(io, lpad(strip(String(sid)), 30))              # (1) StandID (A30)
        println(io, lpad(string(ipyr), 30))                    # (2) planting year IPYR (I30)
        println(io, lpad(string(Int(iyr1)), 30))               # (3) ADDTREES fld2 (I30)
        println(io, lpad(string(Int(s.control.ev_x.hab_kodtyp)), 30))     # (4) hab code KODTYP: as HABTYP leaves it, in KT the Inland Empire type
        println(io, lpad(string(Int(p.slope_raw)), 30))        # (5) slope ISLOP
        println(io, lpad(string(Int(p.aspect_deg)), 30))       # (6) aspect IASPEC
        _es1_f(io, p.elevation * 100f0)                        # (7) elev*100
        _es1_f(io, p.sdi_before_cut / grospc)                  # (8) bsdi
        _es1_f(io, p.sdi_after_cut / grospc)                   # (9) asdi
        _es1_f(io, (s.control.itrn_grincr_cycle == s.control.cycle ? s.control.grincr_oldba : p.old_ba) / grospc)      # (10) ba: OLDBA (grincr.f:293)
        _es1_f(io, p.at_ba / grospc)                           # (11) aba
        _es1_f(io, sum1)                                       # (12) stand TPA >1"
        for k in 1:8; _es1_f(io, sumsp[k]); end                # (13-20) spp TPA <1"
    end
    return nothing
end
_es1_f(io, x::Real) = println(io, lpad(string(round(Float32(x); digits=1)), 30))

# esaddt.f:181-195 + base/oprdat.f — read the external model's `.es2` activity block and OPADD-
# schedule its activities. Layout: line 1 = IKEEP (esaddt reads it, I10); then OPRDAT scans for a
# line equal to the stand id (NPLT), and reads `IACTK IDT NPRMS PRMS(1..NPRMS)` records (free-form)
# until an `End` line. Records with IDT ≥ the current cycle-start year are scheduled (oprdat.f:55).
# 431/430 (NATURAL/PLANT) route into the already-validated regen path (the `due` filter in
# establish!). Returns IKEEP so the caller can honor the delete/keep of the file (esaddt.f:191-195).
function read_es2!(s::StandState, path::AbstractString, sid::AbstractString)::Tuple{Int,Int}   # IKEEP, OPRDAT's KODE
    lines = readlines(path)
    isempty(lines) && return 0, -999                           # READ …,END=101
    ikeep = something(tryparse(Int, strip(lines[1])), 0)
    target = strip(String(sid))
    icyc_year = Int(current_cycle_year(s))                     # IY(ICYC)
    i = 2; n = length(lines); nadd = nfail = 0; kode = -999     # -999: no block of this stand
    new = ScheduledActivity[]
    while i <= n
        if strip(lines[i]) == target
            i += 1
            while i <= n && !startswith(lstrip(lines[i]), "End")
                toks = split(strip(lines[i]))
                if length(toks) >= 3
                    iactk = tryparse(Int, toks[1]); idt = tryparse(Int, toks[2])
                    nprms = tryparse(Int, toks[3])
                    if iactk !== nothing && idt !== nothing && nprms !== nothing
                        prms = Float32[something(tryparse(Float32, toks[3+j]), 0f0)
                                       for j in 1:min(nprms, length(toks) - 3)]
                        _metric_variant(s.variant) && parms_to_us!(prms, iactk)
                        # oprdat.f:55 IF (IDT.GE.IY(ICYC)): the dates are years; OPADD refuses one below 1
                        if idt >= icyc_year && idt > 0
                            pr = ntuple(k -> k <= length(prms) ? prms[k] : 0f0, 6)
                            push!(new, ScheduledActivity(Int32(run_dated(idt)), Int32(iactk), pr))
                            op_add!(s, idt, iactk, 0, prms); nadd += 1
                        elseif idt >= icyc_year
                            nfail += 1
                        end
                    end
                end
                i += 1
            end
            # A block without End: KODE is OPADD's last one, and no OPINCR: its activities are listed, but no cycle finds them.
            kode = i <= n ? (nfail == 0 ? nadd : -nfail) : nadd > 0 ? 0 : -999
            (i <= n && nadd > 0) || break
            append!(s.control.schedule, new); op_incr!(s, _op_iy(s), Int(s.control.cycle) + 1, _op_ncyc(s))
            break
        end
        i += 1
    end
    return ikeep, kode
end

# esnutr.f:59 CALL ESADDT(1) — the ADDTREES external-regeneration bridge (estb/esaddt.f). For each
# scheduled activity-432 due this cycle: write the `.es1` summary, run the external command, read the
# `.es2` activity block, and OPADD-schedule its activities. Runs at the top of the ESNUTR seam so the
# `due` filter in establish! creates the returned PLANT/NATURAL regen the SAME cycle.
function addtrees_bridge!(s::StandState, yr::Int32, per::Int; trace::Bool = true)
    fvscyc = Int(s.control.cycle) + 1
    kdt = cycle_year_at(s.control, Int(s.control.cycle) + 1) - 1   # IY(ICYC+1)-1 (end of cycle)
    tr = trace && dbg(s, "ESADDT")
    tr && dbg_sec!(s, :esnutr)
    tr && rpt(s, "('IN ESADDT: OPTS NTODO=',I2)", count(at -> !at.fired && opexpn_due(s.control, Int(at.idt), yr, yr + per, fvscyc), s.estab.addtrees))
    stem = replace(s.control.keyword_file, " " => "")
    sid  = strip(s.plot.stand_id)
    var  = replace(String(s.control.variant_code), " " => "")
    for at in s.estab.addtrees
        at.fired && continue
        idt = Int(at.idt)
        opexpn_due(s.control, idt, yr, yr + per, fvscyc) || continue
        at.fired = true
        op_find!(s, 432)                           # the report: done when the .es2 file was read, else deleted
        op_del!(s, 1)
        tr && rpt(s, "('IN ESADDT, IMETH=',I2)", 1)
        isempty(strip(at.cmdln)) && continue
        ipyr = Int(at.iyr1) + kdt
        # esaddt.f:73-107 — filename stem <KWDFIL>_<NPLT>_<KDT>_<VARACD>, spaces removed from each part.
        base = string(stem, "_", replace(String(sid), " " => ""), "_", kdt, "_", var)
        es1 = base * ".es1"; es2 = base * ".es2"
        write_es1(s, es1, sid, ipyr, at.iyr1)
        # esaddt.f:116-124,177 — the command is the CMDLN with the .es1 filename appended, then SYSTEM.
        cmd = string(at.cmdln, " ", es1)
        try
            run(pipeline(Cmd(Sys.iswindows() ? ["cmd", "/C", cmd] : ["/bin/sh", "-c", cmd]); stdout=devnull, stderr=devnull))      # CALL SYSTEM: the command goes to the shell
        catch
            # A failed external command mirrors FVS's CALL SYSTEM returning nonzero: the .es2 may be
            # absent (nothing scheduled). Do not abort the run.
        end
        isfile(es2) || continue
        ikeep, kode = read_es2!(s, es2, sid)
        kode >= 0 && op_done!(s, 1, expn_date(s.control, idt))      # esaddt.f:184, else OPDEL1
        ikeep == 1 || (try; rm(es2); catch; end)   # esaddt.f:191-195 IKEEP≠1 ⇒ delete
    end
    return nothing
end

"""
    snapshot_esb_inputs!(state)

Freeze the AUTOES ESB1 BAAOLD at stand SETUP, mirroring FVS `base/fvs.f:201 CALL ESFLTR`
(which runs once, before any growth cycle): the inventory per-point OVERSTORY (D≥REGNBK=2.999)
basal area BAAINV(1), used as ESB1 = ESTOCK(BAAOLD=BAAINV). ESFLTR is never re-called after a
harvest, so this stays the INVENTORY value even when the first regen tally fires after a cycle-2
thin — the key to matching the post-thin re-stocking magnitude. (ESB's small-tree TPACRE is NOT
frozen — estab.f:301-322 reads the live tally-time small-tree TPA.) estb variants (IE/EM/KT/CI) only.
Idempotent. The per-point BA uses the same PTBAA scale as `point_basal_area!` (validated vs live
BAAA), filtered to point-1 overstory records.
"""
function snapshot_esb_inputs!(s::StandState)
    # CI links the same estb/esfltr.f (FVSci_sourceList.txt) and base/fvs.f:201 calls it for every estb variant.
    (s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai ||
     s.variant isa CentralIdaho) || return s
    isnan(s.estab.inv_baaold) || return s              # snapshot once (setup)
    p, t = s.plot, s.trees
    scale = p.gross_space > 0f0 ? p.pi / p.gross_space : 1f0   # PTBAA scale (= point_basal_area!)
    # PER-INVENTORY-POINT OVERSTORY BAAINV(NNID) (esfltr.f:67, D≥REGNBK): each stockable point accumulates its own
    # frozen inventory overstory BA. ESB1(NCOUNT)=ESTOCK(BAAINV(NNID)) is per-point in estab.f, so the ESB−ESB1
    # actual-vs-predicted stocking correction is per-point — a single stand/point-1 value over-corrects the open
    # points of a heterogeneous multi-point stand (dense point 1 ⇒ +4 logit ⇒ the open points' ingrowth PROB1
    # saturates ⇒ ~4× AUTOES over-production on M333 subalpine stands). MEASURED FVSie_g16 1856003217290487.
    # BAAINV is indexed by the internal point ITRE (esfltr.f:67); estab.f reads it at NNID=IPTIDS(NN) — size it to cover
    # every establishment point (a nonstockable point shifts the later stockable ones past IPTINV−NONSTK).
    iptids = estab_iptids(s)
    ptbaold = zeros(Float32, max(length(iptids), maximum(iptids)))
    # esfltr.f:61-68 (record order): PIX=PI−FLOAT(NONSTK); BAAINV(N)=BAAINV(N)+0.005454154*D*D*ZPROB*PIX, evaluated
    # left to right (((c·D)·D)·PROB)·PIX — MEASURED FVSie_g16 3356357010690 point 4 BAAINV 4397AE6E; the former
    # P·c·D·D·(PI/GROSPC) form rounded ESB1(4) 4 ULP off (C0084734 vs C0084738) ⇒ PROB1 ⇒ every cohort record's TPA.
    pix = p.pi - Float32(p.nonstockable)
    @inbounds for i in 1:t.n
        d = t.dbh[i]
        d >= 2.999f0 || continue                              # OVERSTORY (D≥REGNBK)
        pid = Int(t.plot_id[i])
        (1 <= pid <= length(ptbaold)) && (ptbaold[pid] += 0.005454154f0 * d * d * t.tpa[i] * pix)
    end
    s.estab.inv_point_baaold = ptbaold
    dbg_any(s) && (_estb(s).tpacre = foldl((a, i) -> t.dbh[i] < 2.999f0 ? a + t.tpa[i] : a, 1:t.n; init = 0f0))      # esfltr.f:71 TPACRE, for the trace
    s.estab.inv_baaold = ptbaold[iptids[1]]                   # the first establishment point (scalar path / EM)
    return s
end

"PDEN REGNBK — the regeneration/overstory break DBH (blkdat.f DATA REGNBK: ak 1.000, cr 0.499, every other build 2.999)."
_regnbk(v) = v isa SoutheastAlaska ? 1.0f0 : v isa CentralRockies ? 0.499f0 : 2.999f0

# esfltr.f:63-181 for one plot's noted small trees note[1:nn]: choose up to four best, set IESTAT. Returns (IHOLD, KT).
function _esfltr_choose!(t, note, ichois, null, itall, tall, nn::Int, nsp::Int, idsdat::Int, sv::Tuple{Int,Int})
    ihold, kt = sv
    nnn = 0
    done = false
    for _ in 1:2                                            # DO 65 J=1,2 — the two tallest; their species NULLed
        nnn >= nn && (done = true; break)
        chek = 0.001f0
        for i in 1:nn
            ichois[i] == 1 && continue
            h = t.height[note[i]]
            h < chek && continue
            chek = h; kt = Int(t.species[note[i]]); ihold = i
        end
        null[kt] = 1; ichois[ihold] = 1; nnn += 1
    end
    if !done
        for j in 1:nsp                                      # DO 71: the tallest of each other species
            null[j] == 1 && continue
            for i in 1:nn
                (Int(t.species[note[i]]) == j && ichois[i] != 1) || continue
                h = t.height[note[i]]
                h < tall[j] && continue
                tall[j] = h; itall[j] = i
            end
        end
        for j in 1:nsp                                      # DO 80
            (null[j] == 1 || itall[j] == 0) && continue
            ichois[itall[j]] = 1; nnn += 1
        end
        while nnn < nn && nnn < 4                           # 90-100: the tallest remaining, up to four
            chek = 0.001f0
            for i in 1:nn
                ichois[i] == 1 && continue
                h = t.height[note[i]]
                h < chek && continue
                chek = h; ihold = i
            end
            ichois[ihold] = 1; nnn += 1
        end
    end
    @inbounds for i in 1:nn                                 # 180-181
        t.iestat[note[i]] = Int32(ichois[i] * (idsdat + 20))
    end
    return (ihold, kt)
end

"""
    esfltr_best_trees!(s)

The "best tree" half of ESFLTR (estb/esfltr.f:72-181 = strp/esfltr.f:66-175; base/fvs.f:211, once, after CRATET), linked by
every variant. When a TALLYONE (428) is pending with a date in [IY(1)−20, IY(1)+20] (OPGET2 ISQNUM=1: the first in IOPSRT
order), its PRMS(1) — the keyword's date of disturbance, IFIX'ed, no cycle-number conversion — becomes IDSDAT, and the
inventory's small trees (DBH < REGNBK) are screened plot by plot: the records are ordered by plot with IAPSRT (an
ascending Quickersort ≡ RDPSRT on the negated key, so equal plots keep its partition order), the first ≤30 small trees of
each plot are NOTEd, and up to four "best" are chosen — the two tallest (NULLing their species), then the tallest of every
other species present, then the tallest remaining until four (or all) are chosen; height ties go to the later tree
(`IF (HEIGHT.LT.CHEK) skip`). IESTAT = IDSDAT+20 for a chosen tree, 0 for the others noted; morts.f then exempts it from
mortality until IY(ICYC) ≥ IESTAT. A plot is worked out when the next one starts, the last one at the last record, whatever
its diameter (docs/patches/esfltr_last_plot.patch: in FVS a last record with DBH ≥ REGNBK leaves out the last plot).
"""
# morts.f "FROM HERE TO STATEMENT 29 IS ESTABLISHMENT MODEL CODE" — the ESFLTR best trees (IESTAT = disturbance date + 20)
# are immune: IESTAT is cleared once IY(ICYC) reaches it, else X = X·(1−XCHECK), XCHECK = clamp((IESTAT−IY(ICYC))/FINT, 0, 1).
# Every western morts.f reading IESTAT carries it verbatim (ie/morts.f:301-311, em, kt, ci, tt, ak, wc/pn, op/morts.f:464-471,
# canada/bc/morts.f:649-655). `x` is the MORTMULT window factor already applied (X=XMORT inside [D1,D2)).
@inline function besttree_mort_x!(t, i::Int, x::Float32, iyc::Integer, fint::Float32)::Float32
    t.iestat[i] > 0 || return x
    iy = Int32(iyc)
    iy >= t.iestat[i] && (t.iestat[i] = Int32(0))
    return x * (1f0 - clamp(Float32(t.iestat[i] - iy) / fint, 0f0, 1f0))
end

function esfltr_best_trees!(s::StandState)
    t = s.trees; n = t.n
    n < 1 && return s
    iy1 = Int(cycle_year_at(s.control, 0))
    pick = 0; pd = typemax(Int)
    for (i, a) in enumerate(s.control.schedule)            # OPGET2(428,IDT,IY(1)-20,IY(1)+20,1,…): pending, first by date
        (a.icflag == Int32(428) && !haskey(s.estab.tally_status, i)) || continue
        d = _prep_date(s, a)
        (iy1 - 20 <= d <= iy1 + 20 && d < pd) && (pd = d; pick = i)
    end
    pick == 0 && return s
    idsdat = trunc(Int, s.control.schedule[pick].params[1])
    s.estab.idsdat = Int32(idsdat)
    regnbk = _regnbk(s.variant)
    key = Float32[-Float32(t.plot_id[i]) for i in 1:n]      # IAPSRT(ITRN,IPLOT,IDENWK,.TRUE.) ascending ≡ RDPSRT(−IPLOT)
    idenwk = Vector{Int}(undef, n)
    rdpsrt!(n, key, idenwk, true)
    nsp = nspecies(s.variant)
    note = zeros(Int, 30); ichois = zeros(Int, 30)
    null = zeros(Int, nsp); itall = zeros(Int, nsp); tall = fill(0.001f0, nsp)
    sv = (0, 0)                                             # (IHOLD, KT): SAVEd locals (-fno-automatic), carried over
    ibgin = Int(t.plot_id[idenwk[1]]); nn = 0
    for iii in 1:n
        rec = idenwk[iii]
        if Int(t.plot_id[rec]) != ibgin                     # a new plot: label 62
            if nn > 0                                       # 63-181, then 183-186
                sv = _esfltr_choose!(t, note, ichois, null, itall, tall, nn, nsp, idsdat, sv)
                nn = 0; fill!(ichois, 0); fill!(null, 0); fill!(itall, 0); fill!(tall, 0.001f0)
            end
            ibgin = Int(t.plot_id[rec])
        end
        nn <= 29 && t.dbh[rec] < regnbk && (nn += 1; note[nn] = rec)      # label 190
        (iii == n && nn > 0) &&                             # 195: IFLAG=1, GO TO 62 → 63-181
            (sv = _esfltr_choose!(t, note, ichois, null, itall, tall, nn, nsp, idsdat, sv))
    end
    return s
end

"""
    establish!(state; fint=5f0) -> Bool

Create scheduled PLANT/NATURAL regen for the current cycle (ESNUTR/ESTAB). Runs at
the end of `grow_cycle!` (GRADD order). Idempotent per year. Returns whether any
tree was created. No-op unless an ESTAB packet is active.
"""
# estb_planted_height — IE/EM (estb/estab.f) DO 322 height of ONE PLANT/NATURAL keyword tree (estab.f:1010-1041):
# ESSUBH base height from the plot's EMSQR and DILATE=FIRST(2,sp), then a user height TREEHT≥0.1 replaces it with a
# lognormal BACHLO(ln TREEHT, 0.5) redrawn until within [0.5,2]·TREEHT (:1026-1034, :estab draws from the CURRENT
# s.rng.es0 — the caller positions it at the plot's post-ESAVE state), +HTADJ, floor 0.05 (else +HTADJ, floor XMIN),
# cap HHTMAX. Shared by the AUTOES tally (NBEST ranks the planted trees at these heights, :1090-1144) and by
# establish! (which books them), so both see identical values.
# `pt` = the plot group NN (its point's BAAA/PSLO/PASP/IPHAB/IPHYS, estab.f:473-493, from s.estab.es_pt_hin; 0 ⇒ stand values),
# `iprep` = the plot's site prep (IPREP=ITYPEP), `gentim` = estab.f's running GENTIM at this call (NaN ⇒ :448 FINT−5).
function estb_planted_height(s::StandState, a, per::Int, yr::Int, emsqr::Float32, dil::Float32;
                             pt::Int = 0, iprep::Int = 1, gentim::Float32 = NaN32)::Float32
    sp = round(Int, a.params[1])
    pyr = _plant_year(s, a)
    delay = pyr - yr
    gent = isnan(gentim) ? Float32(max(per - 5, 0)) : gentim
    trage = a.params[4] < 0.5f0 ? 2f0 : a.params[4]; trage > 10f0 && (trage = 10f0)
    # essubh.f (TIME=FINT, estab.f:1020): N=INT(DELAY+.5)≥−3; DELAY=N, or TIME when N>ITIME; AGE=TIME−DELAY−GENTIM;
    # IAGE=INT(AGE+.5)≥1; AGE=AGE+TRAGE≥1; BNORM=BNORML(IAGE).
    nd = delay < -3 ? -3 : delay
    dd = nd > per ? Float32(per) : Float32(nd)
    age0 = Float32(per) - dd - gent
    iage = trunc(Int, age0 + 0.5f0); iage < 1 && (iage = 1); iage > 20 && (iage = 20)
    age = age0 + trage; age < 1f0 && (age = 1f0)
    hin = s.estab.es_pt_hin
    baa, xc, xs, slo, ihts, iphy = (1 <= pt <= length(hin)) ? hin[pt] :
        (clamp(s.plot.basal_area, 1f0, 400f0), s.plot.slope*fcos(s.plot.aspect), s.plot.slope*fsin(s.plot.aspect),
         s.plot.slope, estb_ihtser(s), 3)
    ipr = clamp(iprep, 1, 4)
    disp = emsqr * dil * _IE_ES_BNORML[iage]
    bwp = s.estab.bw_plant[iprep == 2 ? 2 : iprep == 3 ? 3 : 1]     # /ESWSBW/ (BWB4, BWAF) at :1023 (estab.f:631-637)
    hht = if s.variant isa InlandEmpire || s.variant isa Kootenai   # kt/essubh.f = ie/essubh.f's species 1-11
        ie_essubh(sp, age, baa, ihts, ipr, iphy, xc, xs, slo, s.plot.elevation, disp; bwb4 = bwp[1], bwaf = bwp[2])
    elseif s.variant isa CentralIdaho                               # ci/essubh.f (BNORML = ci/blkdat.f, = IE's)
        ci_essubh(sp, age, baa, ihts, ipr, iphy, xc, xs, slo, s.plot.elevation, disp; bwb4 = bwp[1], bwaf = bwp[2])
    else
        em_essubh(sp, age, baa, ihts, ipr, iphy, xc, xs, slo, s.plot.elevation, disp; bwb4 = bwp[1], bwaf = bwp[2])   # em/essubh.f (EM species map)
    end
    hadj = isempty(s.estab.ht_adj) ? 0f0 : get(s.estab.ht_adj, Int32(sp), 0f0)
    treeht = a.params[5]
    if treeht >= 0.1f0
        hht = treeht; xh = flog(hht)
        while true
            xxh = fexp(bachlo(s.rng, xh, 0.5f0; stream = :estab))
            (0.5f0 * hht <= xxh <= 2f0 * hht) && (hht = xxh; break)
        end
        hht += hadj; hht < 0.05f0 && (hht = 0.05f0)
    else
        hht += hadj
        xmn = s.variant isa InlandEmpire ? _IE_ES_XMIN[sp] : s.variant isa Kootenai ? _KT_ES_XMIN[sp] :
              s.variant isa CentralIdaho ? _CI_ES_XMIN[sp] : _EM_ES_XMIN[sp]
        hht < xmn && (hht = xmn)
    end
    hmx = s.variant isa InlandEmpire ? _IE_ES_HHTMAX[sp] : s.variant isa Kootenai ? _KT_ES_HHTMAX[sp] :
          s.variant isa CentralIdaho ? _CI_ES_HHTMAX[sp] : _EM_ES_HHTMAX[sp]
    hht > hmx && (hht = hmx)
    return hht
end

# estab.f's GENTIM as the DO 322 ESSUBH of PLANT k on plot NCOUNT n reads it: :448 sets FINT−5 before the plot loop and
# every PLANT resets it after its ESSUBH (:1053-1058, FINT−DELAY<5 ? 0 : FINT−DELAY−5 with essubh.f's clamped DELAY),
# so it carries from the previous PLANT — of this plot, or the last one of the previous plot.
function estb_plant_gentim(s::StandState, acts, k::Int, n::Int, per::Int, yr::Int)::Float32
    (n == 1 && k == 1) && return Float32(max(per - 5, 0))
    a = acts[k == 1 ? length(acts) : k - 1]
    pyr = _plant_year(s, a)
    nd = pyr - yr; nd < -3 && (nd = -3)
    dd = nd > per ? Float32(per) : Float32(nd)
    return (Float32(per) - dd) < 5f0 ? 0f0 : Float32(per) - dd - 5f0
end

# strp estab.f:174-270 (TT/UT) head of an ESTAB call with tally number `ntally`: NTALLY==1 draws a fresh ESDRAW off the
# running ESRANN stream (:174-178), every call reseeds ESRNSD(ESDRAW) (:179) and fills WK6 (:202-205). On NTALLY==1 the
# per-plot site prep IPPREP (:207-270) is sampled without replacement off WK6 — MECHPREP/BURNPREP %-of-plots (esetpr.f)
# or, with neither keyword, strp/esprep.f's flat 0.75/0.20/0.05 — and later tallies reuse it. Each point's replicates
# are processed grouped by prep type (DO 202 ITYPEP), so replicate slot k of a point takes the k-th smallest prep of its
# block (ie_esetpr_sample). Only TT's PP essubh reads it (UPRE(IPREP), tt/essubh.f:57,123).
function _strp_estab_rng!(s::StandState, ntally::Integer, nptids::Integer, idup::Integer, yr::Integer, per::Integer)
    ntally == 1 && (s.estab.es_seed = trunc(esrann!(s.rng) * 100000f0 + 0.5f0))
    esd = s.estab.es_seed
    (esd % 2f0 == 0f0) && (esd += 1f0)                                   # ESRNSD odd-force (esrann.f:56)
    s.rng.es0 = Float64(esd)
    s.wpbr === nothing || wpbr_strp_prep!(s, ntally)
    wk6 = Float32[esrann!(s.rng) for _ in 1:(nptids * idup)]
    api_wk6!(s, wk6)
    # The site preps IPPREP feed only TT's PP ESSUBH UPRE(IPREP) (tt/essubh.f) among the strp builds.
    # strp/estab.f:94-98: a call more than 20 yr past the inventory (KDT+1−IY(1)>20) clears LOAD for good.
    # The regeneration report prints them for every variant (no draw: WK6 is filled anyway).
    Int(yr) + per - Int(s.control.cycle_year[1]) > 20 && (s.estab.load = false)
    if ntally == 1
        ep = esetpr_current(s)                     # strp/estab.f:157 ESETPR over [IDSDAT, KDT] (estab_prep_esnutr!)
        # ESETPR (strp/esetpr.f): a MECHPREP/BURNPREP in the window sets IP=LOAD=0 (:28/:58).
        (ep.ialn2 == 1 || ep.ialn3 == 1) && (s.estab.load = false)
        if s.estab.load
            # strp/estab.f:207-226 LOAD=1: IPPREP replicated from the plot data — esplt1.f:73 IPVARS(5) (the tree records'
            # SITEPREP), esplt2.f:229 anything outside 1..4 ⇒ 1 (NONE); FIA SITEPREP is NULL ⇒ every plot 1. No ESPREP
            # sampling. MEASURED FVStt_up 2780339010690 PLANT PP: IPREP 1 on all 50 plots (jl sampled ESPREP 0.75/0.20/0.05 ⇒ 13 plots IPREP 2|3).
            s.estab.es_ipprep = es_load_ipprep!(s, idup)
            return s
        end
        sumup = if ep.ialn2 == 1 || ep.ialn3 == 1
            ie_esetpr_normalize(0f0, ep.pmech, ep.pburn, ep.ialn2, ep.ialn3)
        else
            ie_esetpr_normalize(0.75f0, 0.20f0, 0.05f0, 0, 0)
        end
        s.estab.es_ipprep = es_sample_ipprep!(s, sumup, wk6, idup)
    end
    return s
end

# ---------------------------------------------------------------------------------------------------------------------------
# The regeneration summary's DBS rows (DATABASE REGREPTS: DBSSITEPREP / DBSPLOTHAB / DBSTALLY). Every ESTAB zeroes its
# accumulators at entry (estb/estab.f:160-180, strp :107-116, ak, metric/strp), books them while it passes trees to the list,
# ESGENT adds SUMPX/SUMPI (strp|estb|ak/esgent.f: IMC=1 records, after the height update), and the report section after
# the closing ESGENT (estb :1509-1600, strp :712-790, ls :716-795, metric/strp :705-815, ak :2340-2428) emits the rows.
# `regen_rpt_open!` starts one (only when REGREPTS is on), `regen_rpt_esgent!` is the ESGENT accumulation,
# `regen_rpt_emit!` the report section.

"""
    regen_rpt_open!(s, family, kdt, ntally, idup, dupnpt) -> Union{Nothing,RegenRpt}

Start the regeneration-summary accumulators of an ESTAB call (all zero, estab.f entry). `nothing` unless DATABASE
REGREPTS is on (nothing else reads them).
"""
function regen_rpt_open!(s::StandState, family::Symbol, kdt::Integer, ntally::Integer, idup::Integer, dupnpt::Real)
    (s.control.dbs_regrepts || rpt_on(s)) || (s.estab.rpt = nothing; return nothing)
    r = RegenRpt(family, kdt, ntally, idup, dupnpt, MAXSP)
    s.estab.rpt = r
    return r
end

"""
    regen_rpt_inventory!(r, s)

strp/estab.f:184-197 DO 177 (ls :188-201, metric/strp :194-207, estb :335-347, ak): the inventory records below the
regeneration break DBH (REGNBK) count as "trees < REGNBK being projected": PASTPA(ISP) += PROB, TCROP2 += PROB, in record
order over 1..ITRN at ESTAB entry.
"""
function regen_rpt_inventory!(r::RegenRpt, s::StandState)
    t = s.trees; regnbk = _regnbk(s.variant)
    @inbounds for i in 1:t.n
        t.dbh[i] >= regnbk && continue
        sp = Int(t.species[i]); (1 <= sp <= length(r.pastpa)) || continue
        r.pastpa[sp] += t.tpa[i]; r.tcrop2 += t.tpa[i]
    end
    return r
end

"""
    regen_rpt_plant!(r, sp, ftemp)

strp/estab.f:591-596 (ls :595-600, metric/strp :601-606, estb :1376-1381, ak): a PLANT/NATURAL tree passed to the list
counts as all, best and projected: TOTTPA/PASTPA/BESTPA(I) += FTEMP, TCROP1/TCROP2/TTOTTP += FTEMP.
"""
function regen_rpt_plant!(r::RegenRpt, sp::Int, ftemp::Float32)
    r.tottpa[sp] += ftemp; r.pastpa[sp] += ftemp; r.bestpa[sp] += ftemp
    r.tcrop1 += ftemp; r.tcrop2 += ftemp; r.ttottp += ftemp
    return r
end

"""
    regen_rpt_esgent!(s, lo, hi)

esgent.f (strp :52-54, estb :75-77, ak :78-80): after the REGENT/WK4 height update of records ITRNIN..ITRN, every IMC=1
record adds SUMPX(ISP) += PROB·HT and SUMPI(ISP) += PROB. Run after each ESGENT of an ESTAB call — the closing one and a
mid-call one before ESCPRS.
"""
function regen_rpt_esgent!(s::StandState, lo::Int, hi::Int)
    r = s.estab.rpt; r isa RegenRpt || return
    t = s.trees
    @inbounds for i in lo:hi
        t.mort_code[i] == Int32(1) || continue
        sp = Int(t.species[i]); (1 <= sp <= length(r.sumpx)) || continue
        r.sumpx[sp] += t.tpa[i] * t.height[i]; r.sumpi[sp] += t.tpa[i]
    end
    return
end

"""
    _strp_rpt_open!(s, ntally, nptids, idup)

Open the report accumulators of a strp/ls/metric-strp ESTAB call (strp/estab.f:107-116 zeroing + the DO 177 inventory
pass, :184-197) — the family is :metric for BC/ON (metric/strp/estab.f: per-hectare rows + DBSSITEPREP), else :strp.
"""
function _strp_rpt_open!(s::StandState, ntally::Integer, nptids::Integer, idup::Integer)
    (s.control.dbs_regrepts || rpt_on(s)) || return nothing
    fam = (s.variant isa BritishColumbia || s.variant isa Ontario) ? :metric : :strp
    kdt = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1)) - 1       # KDT = IY(ICYC+1)−1 (esnutr.f)
    r = regen_rpt_open!(s, fam, kdt, ntally, idup, nptids * idup)
    regen_rpt_inventory!(r, s)
    return r
end

"""
    _strp_rpt_siteprep!(s, nptids, idup)

metric/strp/estab.f's site-prep summary inputs (strp/estab.f the same, unreported): each plot's SUMPRE(IPREP) += 1 and
SUMPRE(5) += 1 (:669-670; IPREP = IPPREP of the plot, outside 1..4 ⇒ 1, :333-336), ZHARV = IDSDAT (:87), and ESETPR's
ZMECH/ZBURN floored at ZHARV (:158-160). After the NTALLY=1 IPPREP sampling (`_strp_estab_rng!`).
"""
function _strp_rpt_siteprep!(s::StandState, nptids::Integer, idup::Integer)
    r = s.estab.rpt; r isa RegenRpt || return
    r.zharv = Float32(s.estab.prep_idsdat)
    r.ntally == 1 || return
    ip = s.estab.es_ipprep
    for k in 1:(nptids * idup)
        p = k <= length(ip) ? Int(ip[k]) : 1; (1 <= p <= 4) || (p = 1)
        r.sumpre[p] += 1f0; r.sumpre[5] += 1f0
    end
    ep = esetpr_current(s)
    r.zmech = ep.zmech < r.zharv ? r.zharv : ep.zmech
    r.zburn = ep.zburn < r.zharv ? r.zharv : ep.zburn
    return
end

"""
    regen_rpt_replay!(r)

Apply the estb/AK per-plot bookings (`r.ev`) in estab.f order: plot by plot (NCOUNT), its excess trees (DO 228:
PASTPA/TCROP2), its PLANT/NATURAL trees (DO 35: all six sums), then its naturals (DO 215: TOTTPA/TTOTTP, and for a best
tree NOTE=1 BESTPA/TCROP1/PASTPA/TCROP2) — each in booking order.
"""
function regen_rpt_replay!(r::RegenRpt)
    isempty(r.ev) && return r
    for (_, ph, sp, v, best) in sort(r.ev; by = e -> (e[1], e[2]), alg = Base.Sort.DEFAULT_STABLE)
        if ph == 1
            r.pastpa[sp] += v; r.tcrop2 += v
        elseif ph == 2
            regen_rpt_plant!(r, sp, v)
        else
            r.tottpa[sp] += v; r.ttottp += v
            if best
                r.bestpa[sp] += v; r.tcrop1 += v; r.pastpa[sp] += v; r.tcrop2 += v
            end
        end
    end
    empty!(r.ev)
    return r
end

_rpt_nint(x::Float32) = Int(round(x, RoundNearestTiesAway))

"""
    regen_rpt_emit!(s)

The report section of the ESTAB call whose accumulators are open (IPRINT ≠ 0): on the first tally (NTALLY=1) the site-prep
summary SUMPRE(I)=SUMPRE(I)/SUMPRE(5)·100 and the habitat-group plot counts IHABT(I)/IDUP, then per species
AVEHT=SUMPX/(SUMPI+1e-5) (0 when BESTPA<0.5) and the %-of-total columns, and the rows: DBSSITEPREP(J,K,L,N,NN,ITEMP) +
DBSPLOTHAB for each group with plots (estb/AK, NTALLY=1; metric/strp DBSSITEPREP only), DBSTALLY per species with any
trees (WTAVEHT = Σ AVEHT·BESTPA in species order) and the "ALL" row (WTAVEHT/TCROP1). strp/ls pass SUMPRB=1.1 (no
ProbStock column), estb/AK the plots' mean stocking probability (0 when STOCKADJ<0.0001), metric/strp the per-hectare /
metre conversions (TPA/ACRtoHA, HT·FTtoM).
"""
function regen_rpt_emit!(s::StandState)
    r = s.estab.rpt; s.estab.rpt = nothing
    r isa RegenRpt || return
    c = s.control
    c.es_iprint != 0 || return
    regen_rpt_replay!(r)
    if r.ntally == 99                                        # INGRO=1: estb/estab.f label 258, ak :2433-2454
        mr_regen_ingrowth!(s, r)
        c.dbs_regrepts && push!(c.regen_ingrow, (r.kdt, r.ttottp, Tuple{Int,Float32}[(m, r.tottpa[m]) for m in 1:Int(nspecies(s.variant)) if r.tottpa[m] > 0f0]))
        return
    end
    rows = c.regen_rows; db = c.dbs_regrepts; lines = Tuple{Int,NTuple{7,Float32}}[]
    fam = r.family; met = fam === :metric
    prbstk = if fam === :estb || fam === :ak
        p = r.sumprb / r.dupnpt                              # SUMPRB=SUMPRB/DUPNPT
        s.estab.stoadj < 0.0001f0 ? 0f0 : p
    elseif met && !c.ev_x.sumprb_set
        0f0                                                  # metric/strp/estab.f:779: SUMPRB keeps 0 until a species has trees
    else
        1.1f0
    end
    n = nn = itemp = k = l = 0; j = unsafe_trunc(Int, r.zharv + 0.5f0)
    if r.ntally == 1
        sp = r.sumpre
        for i in 1:4; sp[i] = (sp[i] / sp[5]) * 100f0; end
        n = unsafe_trunc(Int, sp[1] + 0.5f0); nn = unsafe_trunc(Int, sp[2] + sp[4] + 0.5f0)
        itemp = unsafe_trunc(Int, sp[3] + 0.5f0)
        (m = _mrep(s)) === nothing || (m.e[:regen_site] = (n, nn, itemp))
        k = unsafe_trunc(Int, r.zmech + 0.5f0); l = unsafe_trunc(Int, r.zburn + 0.5f0)
        if fam !== :strp && db
            push!(rows, (:siteprep, (j, k, l, n, nn, itemp)))
            if fam !== :metric
                for m in 1:16
                    h = r.ihabt[m] ÷ r.idup
                    h > 0 && push!(rows, (:habtype, (h, m)))
                end
            end
        end
    elseif (m = _mrep(s)) !== nothing                        # SUMPRE holds the percentages from the first tally on; only PPE prints them
        (n, nn, itemp) = get(m.e, :regen_site, (0, 0, 0))
        k = unsafe_trunc(Int, r.zmech + 0.5f0); l = unsafe_trunc(Int, r.zburn + 0.5f0)
    end
    ttp = r.ttottp + 0.00001f0; tc1 = r.tcrop1 + 0.00001f0; tc2 = r.tcrop2 + 0.00001f0
    wtaveht = 0f0
    acr = 0.4046945f0; ftm = 0.3048f0                       # METRIC.F77 ACRtoHA, FTtoM
    for i in eachindex(r.tottpa)
        (r.tottpa[i] <= 0f0 && r.bestpa[i] <= 0f0 && r.pastpa[i] <= 0f0) && continue
        met && (prbstk = 1.1f0; c.ev_x.sumprb_set = true)
        aveht = r.sumpx[i] / (r.sumpi[i] + 0.00001f0)
        r.bestpa[i] < 0.5f0 && (aveht = 0f0)
        totpct = (r.tottpa[i] / ttp) * 100f0
        bespct = (r.bestpa[i] / tc1) * 100f0
        paspct = (r.pastpa[i] / tc2) * 100f0
        wtaveht = aveht * r.bestpa[i] + wtaveht
        tot, bes, pas, ah = met ? (r.tottpa[i] / acr, r.bestpa[i] / acr, r.pastpa[i] / acr, aveht * ftm) :
                                  (r.tottpa[i], r.bestpa[i], r.pastpa[i], aveht)
        push!(lines, (i, (tot, totpct, bes, bespct, ah, pas, paspct)))
        db && push!(rows, (:tally, (prbstk = prbstk, ntally = r.ntally, sp = i, iyear = r.kdt + 1,
                              sumtpa = _rpt_nint(tot), sumpct = _rpt_nint(totpct), besttpa = _rpt_nint(bes),
                              bestpct = _rpt_nint(bespct), aveht = ah, pastpa = _rpt_nint(pas),
                              paspct = _rpt_nint(paspct))))
    end
    r.tcrop1 > 0f0 && (wtaveht = wtaveht / r.tcrop1)
    tt, t1, t2, wa = met ? (r.ttottp / acr, r.tcrop1 / acr, r.tcrop2 / acr, wtaveht * ftm) :
                           (r.ttottp, r.tcrop1, r.tcrop2, wtaveht)
    mr_regen!(s, r, (j, k, l, n, nn, itemp), prbstk, lines, (tt, t1, t2))
    db && push!(rows, (:tally, (prbstk = prbstk, ntally = r.ntally, sp = 0, iyear = r.kdt + 1,
                          sumtpa = _rpt_nint(tt), sumpct = 100, besttpa = _rpt_nint(t1), bestpct = 100, aveht = wa,
                          pastpa = _rpt_nint(t2), paspct = 100)))
    return
end

# estab.f:1496-1505 (IE/EM, after ESGENT): ABIRTH(I)=ABIRTH(I)+GENTIM for every record established this cycle,
# GENTIM being estab.f's final value this cycle (the last PLANT's :1053-1058 reset, else :448's FINT−5).
# Not after a MID-ESTAB ESGENT (s.estab.esgent_mid): DO 230 follows only the closing ESGENT (estab.f:1493-1505).
function esgent_add_gentim!(s::StandState, nstart::Int, fint::Float32)
    s.estab.esgent_mid && return s
    gentim = s.estab.gentim_cyc == Int32(s.control.cycle) ? s.estab.gentim_post : max(fint - 5f0, 0f0)
    @inbounds for i in (nstart+1):s.trees.n; s.trees.birth_age[i] += gentim; end
    return s
end

# The strp/estab.f variants (BC: metric/strp) whose closing DO 230 (:707) is applied at the end of estab_esgent_chain!;
# CR/TT/UT/ON call esgent_add_gentim! from their own ESGENT.
const _EAST = Union{Southern,Northeast,CentralStates,LakeStates}
_strp_abirth(v) = v isa BlueMountains || v isa Klamath || v isa PacificNorthwest || v isa WestCascades || v isa EastCascades ||
                  v isa SouthCentralOregon || v isa CentralCalifornia || v isa WestSierra || v isa OregonCoast ||
                  v isa Olympic || v isa BritishColumbia

function establish!(s::StandState; fint::Float32 = 5f0, pccf_pre::Union{Nothing,Vector{Float32}} = nothing,
                    esg::Union{Nothing,NamedTuple} = nothing)::Bool
    s.estab.active || return false
    # AK (SoutheastAlaska) runs its own full establishment model (ak/estab.f via ak_esnutr!, simulate.jl), which
    # books the PLANT/NATURAL keyword trees inside the regen-plot tally; the shared path does not apply.
    s.variant isa SoutheastAlaska && return false
    t = s.trees; sd = s.coef.species
    es_xmin = s.variant isa CentralRockies ? _CR_ES_XMIN :
              s.variant isa InlandEmpire ? _IE_ES_XMIN :
              s.variant isa Teton ? _TT_ES_XMIN :
              s.variant isa EasternMontana ? _EM_ES_XMIN :
              s.variant isa BlueMountains ? _BM_ES_XMIN :
              s.variant isa Utah ? _UT_ES_XMIN :
              s.variant isa CentralIdaho ? _CI_ES_XMIN :
              s.variant isa EastCascades ? _EC_ES_XMIN :
              s.variant isa Klamath ? _NC_ES_XMIN :
              s.variant isa Olympic ? _OP_ES_XMIN :
              (s.variant isa WestCascades || s.variant isa PacificNorthwest) ? _OP_ES_XMIN :   # wc/pn blkdat.f:70-71 XMIN = op/blkdat.f DATA
              s.variant isa Ontario ? _ON_ES_XMIN :
              s.variant isa Kootenai ? _KT_ES_XMIN : s.variant isa SouthCentralOregon ? _SO_ES_XMIN :
              s.variant isa WestSierra ? _WS_ES_XMIN : s.variant isa CentralCalifornia ? _CA_ES_XMIN :
              s.variant isa OregonCoast ? _OC_ES_XMIN : s.variant isa BritishColumbia ? _BC_ES_XMIN :
              sd[:estab_min_ht]   # per-species establishment min height (eastern SN/NE/CS/LS have this column)
    es_hhtmax = s.variant isa Northeast ? _NE_ES_HHTMAX :
                s.variant isa CentralStates ? _CS_ES_HHTMAX :
                s.variant isa LakeStates ? _LS_ES_HHTMAX :
                s.variant isa Ontario ? _ON_ES_HHTMAX :
                s.variant isa Kootenai ? _KT_ES_HHTMAX : s.variant isa SouthCentralOregon ? _SO_ES_HHTMAX :
                s.variant isa WestSierra ? _WS_ES_HHTMAX : s.variant isa CentralCalifornia ? _CA_ES_HHTMAX :
                s.variant isa OregonCoast ? _OC_ES_HHTMAX : s.variant isa BritishColumbia ? _BC_ES_HHTMAX :
                s.variant isa CentralRockies ? _CR_ES_HHTMAX :
                s.variant isa InlandEmpire ? _IE_ES_HHTMAX :
                s.variant isa Teton ? _TT_ES_HHTMAX :
                s.variant isa EasternMontana ? _EM_ES_HHTMAX :
                s.variant isa BlueMountains ? _BM_ES_HHTMAX :
                s.variant isa Utah ? _UT_ES_HHTMAX :
                s.variant isa CentralIdaho ? _CI_ES_HHTMAX :
                s.variant isa EastCascades ? _EC_ES_HHTMAX :
                s.variant isa Klamath ? _NC_ES_HHTMAX :
                s.variant isa Olympic ? _OP_ES_HHTMAX :
                (s.variant isa WestCascades || s.variant isa PacificNorthwest) ? _OP_ES_HHTMAX : _ES_HHTMAX   # wc/pn blkdat.f:73 = op
    per = round(Int, fint)
    yr = Int32(current_cycle_year(s))   # IY schedule; yr+per below = next boundary (fint is per-cycle)
    # esnutr.f:59 CALL ESADDT(1): the ADDTREES external-regen bridge runs at the TOP of the ESNUTR
    # seam, before the tally. It may OPADD-schedule PLANT/NATURAL activities (from the external
    # model's .es2) that the `due` filter below then creates THIS cycle. Runs before the years_done
    # guard so a 432 fires exactly once per cycle it is due, independent of the regen idempotency.
    isempty(s.estab.addtrees) || addtrees_bridge!(s, yr, per; trace = false)
    yr in s.estab.years_done && return false
    estab_ipinfo4(s) && return false        # esnutr.f:376-381 (strp :296): every plot nonstockable ⇒ GOTO 300, no ESTAB (PLANT too)
    # estb/esnutr.f:192/244 (strp :179/:231): a user tally whose disturbance is more than 20 years back ⇒ GOTO 300 as well: no ESTAB at all.
    # MEASURED FVSie (IE-1-51): TALLYONE 2030 2003, PLANT 2023-2025 ⇒ no trees. The estb seam has closed the tally already (tally_stale).
    _ut = s.estab.tally_stale == yr ? nothing : esnutr_user_tally(s, Int(s.control.cycle) + 1, Int(yr) + per - 1)
    (s.estab.tally_stale == yr || (_ut.chosen > 0 && _ut.stale)) && return false
    fvscyc = Int(s.control.cycle) + 1
    due = [a for a in s.control.schedule
           if (a.icflag == Int32(430) || a.icflag == Int32(431)) &&
              opexpn_due(s.control, Int(a.year), yr, yr + per, fvscyc)]
    sort!(due; by = a -> act_year(s, a.year), alg = MergeSort)              # OPFIND's list is in date order, not in card order

    # NPTIDS (esplt2.f): the establishment points (normally IPTINV − NONSTK), not the raw plot count. Driving
    # DUPNPT/IDUP and so the regen record count + its per-record RNG draws.
    nptids = Int(esplt2!(s).estab.eshap.nptids)
    idup   = estab_idup(nptids, s.estab.minrep)         # MINPLOTS keyword (esin.f MINREP; default 50)
    dupnpt = Float32(nptids * idup)
    # strp ESNUTR/ESTAB (TT/UT): ESTAB runs whenever esnutr.f schedules a tally (estab_prep_esnutr! →
    # est.cyc_ntally), not only when a PLANT/NATURAL is due. A new ESTAB date restarts NTALLY=1 (fresh ESDRAW off the
    # running ESRANN stream + fresh site preps); the ≤19-yr continuation (NTALLY+1) with nothing to plant still
    # reseeds with ESDRAW and burns the WK6 fill and every plot's EMSQR/ESAVE draws (estab.f:174-205,394-417,528),
    # which moves the stream the NEXT NTALLY=1 draws its ESDRAW from. MEASURED FVStt_g16 (ESTAB 1992 + ESTAB 2012
    # PLANTs): live ESTAB 2012 runs NTALLY=1 with ESDRAW 73599; jl kept counting (NTALLY=3, the 1992 seed) ⇒ every
    # 2012 seedling height off.
    # Every build whose ESTAB is strp/estab.f, ls/estab.f (CS/LS/NE) or metric/strp/estab.f (BC/ON) has this preamble
    # (strp :174-205, ls :179-209, metric :184-214); only the estb (IE/EM/KT/CI) and AK ESTABs run their own tally.
    # (Was TT/UT/ON only: MEASURED FVSsn_up PLANT cycle 2 + PLANT cycle 4 — the cycle-4 tally is fresh, KDT−IDSDAT = 29,
    # but jl's fallback counted NTALLY=2 and reused the cycle-2 ESDRAW ⇒ every cycle-4 SU height = the cycle-2 one.)
    strp = !_estab_own_tally(s.variant)
    ncard = length(due)                                 # NTODO of the first OPFIND (strp/estab.f:275)
    # A card without trees or survival is deleted ahead of the plot loop (strp/estab.f:279-291), before any draw for it.
    filter!(a -> a.params[2] > 0.001f0 && a.params[3] > 0.001f0, due)                                    # estb/estab.f:411-420 the same
    strp_nt = (strp && s.estab.cyc_ntally_year == yr) ? Int(s.estab.cyc_ntally) : -1
    if isempty(due)
        # A tally / continuation ESTAB call with no PLANT/NATURAL due (esnutr.f decision: est.cyc_ntally) still runs the
        # per-plot room check (strp/estab.f:562-568): it books nothing, so only plot 1 can fire — ESGENT(ITRNIN) of no
        # records, ESCPRS(MXRR/2), ITRNIN=ITRN+1. The estb/AK ESTAB calls are ie_autoes_establish!/ak_estab!.
        strp_nt > 0 && _strp_rpt_open!(s, strp_nt, nptids, idup)   # DO 177 precedes the plot loop's room check
        roomtxt = nothing
        if s.estab.cyc_ntally_year == yr && s.estab.cyc_ntally > 0 && !_estab_own_tally(s.variant)
            mxrr0 = _rdescp(s)
            if s.trees.n >= mxrr0 - 99
                aside = dbg_any(s) ? rpt_aside!(s) : nothing
                escprs!(s, mxrr0 ÷ 2; rank = 119, debug = dbg(s, "ESTAB"))
                roomtxt = rpt_aside!(s, aside)
                s.estab.itrnin = Int32(s.trees.n + 1)
            end
        end
        if strp_nt > 0
            _strp_estab_rng!(s, strp_nt, nptids, idup, yr, per)
            _strp_rpt_siteprep!(s, nptids, idup)
            T = estab_trace_open!(s, strp_nt, per, Int(yr), nptids, idup, ncard, 0)
            for k in 1:(nptids * idup)                               # estab.f:394-417 EMSQR ×2, ESAVE, then :528 reseed
                _e1 = esrann!(s.rng); _e2 = esrann!(s.rng)
                _esave = trunc(esrann!(s.rng) * 100000f0 + 0.5f0)
                if T !== nothing
                    ip = _es_iprep(s, k); nn = (k - 1) ÷ idup + 1
                    estab_trace_plot!(s, T, nn, ip, (k - 1) % idup == 0 || ip != _es_iprep(s, k - 1), _e1 < 0.5f0 ? -_e2 : _e2)
                    estab_trace_end!(s, T, nn, ip, k, _esave)
                    k == 1 && roomtxt !== nothing && rpt_append(s, roomtxt)
                end
                (_esave % 2f0 == 0f0) && (_esave += 1f0); s.rng.es0 = Float64(_esave)
            end
            T === nothing || estab_trace_booked!(s, T, Int(s.estab.itrnin))
            s.estab.ntally = Int32(strp_nt)
            push!(s.estab.years_done, yr)
        end
        return false
    end
    # ESSUBH base height from age uses the variant's site-curve: SN Chapman-Richards (ht_curve_b*),
    # NE NC-128 (ne_htcalc_height). bc is SN-only (NE has no ht_curve_b* coefs).
    bc = (s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates ||
          s.variant isa CentralRockies || s.variant isa InlandEmpire || s.variant isa Teton ||
          s.variant isa EasternMontana || s.variant isa BlueMountains || s.variant isa Utah ||
          s.variant isa CentralIdaho || s.variant isa EastCascades ||
          s.variant isa Klamath || s.variant isa Olympic || s.variant isa WestCascades ||
          s.variant isa PacificNorthwest || s.variant isa Kootenai || s.variant isa SouthCentralOregon ||
          s.variant isa WestSierra || s.variant isa CentralCalifornia || s.variant isa OregonCoast ||
          s.variant isa BritishColumbia || s.variant isa Ontario) ? nothing :   # western variants use a fixed/XMIN base, not the SN ht-curve
         (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5])
    montane = !isempty(s.plot.eco_unit) && s.plot.eco_unit[1] == 'M'
    ifor = Int(s.plot.forest_idx)
    # Natural-height random-draw acceptance window (estab.f:482-483 SN/CS vs :489-490 NE). FVS draws
    # RAN~N(0.5,0.25) and REDRAWS until RAN falls in the window; the window is VARIANT-SPECIFIC:
    # NE accepts [-2.5, 2.5]; SN and CS accept [0.0, 1.5]. The narrower SN/CS window truncates the
    # tails (no negative RAN ⇒ fewer trees pinned to the XMIN floor, a longer upper tail) AND rejects
    # more draws, so it also changes how many :estab draws each replicate consumes — a different window
    # desyncs the whole establishment RNG stream (and, downstream, the shared small-tree growth RANN
    # stream), which is the bare_natural sawtimber-tail divergence (D10). jl previously hardcoded the
    # NE window on the shared path.
    # Establishment default-height RAN acceptance window (estab.f:483/490): SN = [0,1.5] (sn/estab.f:486);
    # NE, CS, AND LS all = [-2.5,2.5] (ne/cs/ls estab.f:490). The old `Northeast ? … : (0,1.5)` wrongly gave
    # CS AND LS the SN window [0,1.5], which REJECTS the low tail (RAN<0) ⇒ biased the planted-seedling
    # heights HIGH (esp. the smallest, whose small-RAN draws live accepts) — the BARE-PLANT over-sizing.
    ran_lo, ran_hi = (s.variant isa Southern || s.variant isa CentralRockies || s.variant isa InlandEmpire || s.variant isa Teton || s.variant isa Utah || s.variant isa EastCascades || s.variant isa Olympic || s.variant isa WestCascades || s.variant isa PacificNorthwest || s.variant isa BlueMountains ||
                      s.variant isa SouthCentralOregon || s.variant isa WestSierra || s.variant isa CentralCalifornia ||
                      s.variant isa OregonCoast || s.variant isa BritishColumbia || s.variant isa Klamath ||
                      s.variant isa Ontario) ? (0f0, 1.5f0) : (-2.5f0, 2.5f0)   # CR/IE/TT/UT/EC/OP/WC/PN/BM/SO/WS/CA/OC/NC = SN window (strp/estab.f:486 RAN∈[0,1.5]; BC canada/bc/estab.f:466)
    # gentim/delay/trage timing (esnutr/estab/essubh): age = FINT − delay − gentim + trage.
    # estab.f:448-449 — GENTIM = FINT−5 (clamped ≥0), depends ONLY on FINT, never IDSDAT/calendar
    # year. (Was `yr − idsdat`, a confirmed bandaid B5; masked today by the es_xmin height floor.)
    gentim = max(per - 5, 0)
    # Each new regen tree's crown ratio uses the per-point CCF computed by DENSE from the EXISTING (pre-regen)
    # overstory: regent.f:178 `CR=0.89722−0.0000461·PCCF(IPCCF)` with `IPCCF=ITRE(I)` (the tree's point). We now
    # carry that exact per-point value (`density.point_ccf`, filled by `point_density!` at start-of-cycle) and
    # index it by each record's point below — replacing the prior whole-stand `stand_ccf` approximation. The
    # coefficient is tiny (4.6e-5), so a bare/sparse stand (CCF≈0) is unchanged to print resolution.
    created = false
    nstart = t.n        # tree count before establishment (phase-2 crown pass starts here)
    # Plot group NN books its trees on inventory point NNID=IPTIDS(NN) (estab.f:313 / strp, ls alike): nonstockable points are
    # not in the list, so NN itself put regen on one and read the wrong `density.point_ccf`.
    iptids = estab_iptids(s)
    # REGENT-LESTB's BALMOD competition uses the PRE-establishment density — the new seedlings do NOT compete
    # in their own creation cycle (live FVSne debug: GMOD=1.0 / AVH=0 for a BARE stand; the DENSE/BAL the cycle
    # uses predates the regen). Snapshot the BAL over the existing overstory (1:nstart) NOW, before any seedling
    # is added; computing it AFTER (over the cohort, the old code) over-counted the seedlings' own BA and
    # under-grew the established cohort ~4% (dbh 1.12 vs live 1.17 ⇒ the cyc-1 SDI/CCF deficit).
    ebau_pre = zeros(Float32, 50)
    _ds = s.estab.dense_snap                     # non-nothing ⇒ esnutr.f:391 compressed: DENSE values predate the merge
    s.variant isa Northeast && (_ds === nothing ? ne_badist!(ebau_pre, s) : copyto!(ebau_pre, _ds.ebau))
    # LS ls_balmod reads RMSQD from the DENSE common, which for the establishment cohort is the
    # PRE-establishment stand QMD (live FMEFF stamp: BARE stand → RMSQD=0, so ls_balmod takes the
    # rmsqd≤0 → omega=b4 branch, GM 0.745 for jack pine). Snapshot it BEFORE the seedlings are added;
    # `stand_qmd(s)` recomputed after would include the cohort (0.626) and flip ls_balmod to the else
    # branch (GM 1.0) ⇒ the cohort over-grows (the BARE-PLANT seedling over-sizing).
    _ov = (esg !== nothing && hasproperty(esg, :ov)) ? esg.ov : nothing   # the pre-ESUCKR gradd.f:192 DENSE (simulate.jl)
    rmsqd_pre = _ds !== nothing ? _ds.qmd : _ov !== nothing ? _ov.qmd : stand_qmd(s)
    # CS REGENT-LESTB BALMOD needs the POST-growth OVERSTORY BA/AVH (pre-seedling) — same snapshot pattern as
    # ebau_pre/rmsqd_pre above. plot.basal_area/avg_height are STALE here (set pre-growth at cycle start;
    # compute_density! refreshes them only AFTER establish!, simulate.jl:463), and stand_ba/stand_top_height
    # computed later in the phase-2 loop would over-count the new seedlings' own BA (breaks the BARE-GROUND case).
    # Recompute NOW over the overstory (1:nstart, no seedlings yet): cs_estab overstory 134.1/70.2; bare stand 0/0.
    ov_ba_pre = _ds !== nothing ? _ds.ba : _ov !== nothing ? _ov.ba : stand_ba(s)
    ov_avh_pre = _ds !== nothing ? _ds.avh : _ov !== nothing ? _ov.avh : stand_top_height(s)
    # OP REGENT(LESTB) with FINT>5 runs SMHGDG, whose PTBAA(ITRE(IT)) is the per-point BA of GRADD's post-growth, PRE-regen DENSE (a fresh
    # tally over the overstory; density.point_ba is still the cycle-start one here). Computed into a local so density.* stays untouched.
    local ptba_op = Float32[]
    if s.variant isa Olympic && per > 5
        pb0 = copy(s.density.point_ba); bal0 = copy(s.density.point_bal)
        point_basal_area!(s); ptba_op = copy(s.density.point_ba)
        copyto!(s.density.point_ba, pb0); copyto!(s.density.point_bal, bal0)
        _ds === nothing || (ptba_op = copy(_ds.ptba))
    end
    # estab.f:175-205 — pre-replicate :estab RNG setup, consumed BEFORE any per-replicate height draw.
    # On the FIRST tally (NTALLY==1) FVS draws once to derive ESDRAW = INT(DRAW·1e5+0.5) and SAVEs it;
    # every tally then reseeds the establishment stream with ESRNSD(.TRUE.,ESDRAW) (odd-forced) and
    # consumes IDUP·NPTIDS draws filling the WK6 site-prep vector. Both advance the :estab stream ahead
    # of the height draws, so jl MUST consume them or every replicate's BACHLO height is off — which
    # (D10) shifts the sp3 seedling sizes, hence the cycle each crosses 3" DBH into the large-tree DGF,
    # which desyncs the sp13 DGSCOR serial-correlation stream and spreads the sawtimber tail.
    # IE/EM (estb/estab.f): the PLANT/NATURAL trees are booked INSIDE the tally's per-plot loop (DO 322, estab.f:975),
    # each plot NCOUNT drawing its planted heights from the post-ESAVE state of its OWN body (:967) before the
    # ESRNSD(ESAVE) reseed (:1075). ie_autoes_establish! (same ESNUTR seam, just before) computed those states from
    # the tally's seed chain; use them verbatim and leave ESS0 at the post-tally ESAVE it set. No ESTAB call this
    # cycle (no states) ⇒ the replicate chain below.
    es_ps = s.estab.es_plot_state
    use_ps = (s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai ||
              s.variant isa CentralIdaho) &&
             s.estab.es_plot_year == yr && length(es_ps) == nptids * idup
    es0_post_tally = s.rng.es0
    pl_plot = Int32[]                  # plot NCOUNT of each record this pass creates (use_ps mode)
    # The tally already ran ESTAB's preamble (NTALLY bookkeeping, ESDRAW, WK6 fill) for this same ESTAB call; the
    # keyword trees are part of that call, not a second one ⇒ skip it (an extra NTALLY increment would e.g. turn a
    # LONE tally's NTALLY=0 into 1 and fire a spurious 20-yr continuation next cycle).
    if !use_ps
        if strp
            _strp_estab_rng!(s, strp_nt > 0 ? strp_nt : 1, nptids, idup, yr, per)
            s.estab.ntally = Int32(strp_nt > 0 ? strp_nt : 1)
            _strp_rpt_open!(s, strp_nt > 0 ? strp_nt : 1, nptids, idup)
            _strp_rpt_siteprep!(s, nptids, idup)
        else
            s.estab.ntally += Int32(1)
            if s.estab.ntally == Int32(1)
                s.estab.es_seed = trunc(esrann!(s.rng) * 100000f0 + 0.5f0)   # fresh ESDRAW (NTALLY==1)
            end
            esd = s.estab.es_seed
            (esd % 2f0 == 0f0) && (esd += 1f0)                               # ESRNSD odd-force (esrann.f:56)
            s.rng.es0 = Float64(esd)
            api_wk6!(s, Float32[esrann!(s.rng) for _ in 1:(nptids * idup)])  # WK6 site-prep fill (estab.f:202-205)
        end
    end
    _strp_ipprep = (s.variant isa Teton && length(s.estab.es_ipprep) == nptids * idup) ? s.estab.es_ipprep : Int32[]
    # estab.f outer loop: `for nn in 1:NPTIDS` (each inventory point) × `idup` replicates
    # → NPTIDS·idup records total. For a BARE stand every point is identical (BAAA=0,
    # uniform slope/aspect/habitat), so the per-point variables don't vary; only the
    # record count and the ESRANN draw count scale with NPTIDS. (ptree already divides by
    # dupnpt = NPTIDS·idup, so the planted TPA is conserved across all the records.)
    _ie_first2 = Dict{Int,Float32}()   # IE PLANT-height DILATE = FIRST(2,sp) accumulator (estab.f:181 init 0.1, :1039 sqrt); IE branch only
    # strp estab.f (all its variants): GENTIM=FINT−5 once before the plot loop (:317); each PLANT resets it to FINT−DELAY−5
    # (:508-512) AFTER its ESSUBH call, so the next PLANT's ESSUBH AGE (essubh.f:70) reads the previous one's value.
    _gchain = Float32(gentim)
    _gch_e = Float32(max(per - 5, 0))  # IE/EM estab.f GENTIM chain (:448 FINT−5, reset after every PLANT :1053-1058)
    _tt_first2 = Dict{Int,Float32}()   # TT FIRST(2,sp) DILATE accumulator (estab.f:104 init 0.1, :467/:491 sqrt)
    # The plot's BAA = BAAA(NNID) clamped [1,400], NNID=IPTIDS(NN) (strp/estab.f:349-352, estb/estab.f:482-484,
    # ls/estab.f:355-357), BAAA from the gradd.f:192 DENSE: read by the TT PP ESSUBH and by the PLANT/NATURAL shade code.
    _shade = any(a -> (i = unsafe_trunc(Int, a.params[6]); i == 1 || i == 2), due)
    _pl_baaa = (s.variant isa Teton || _shade) ? estab_dense_baaa(s) : Float32[]
    # Shade sums, once per ESTAB call (strp/estab.f:293-310, estb/estab.f:426-443, ls/estab.f:300-313):
    # SUM1 = Σ TBAAA, SUM2 = Σ SUM1/TBAAA over the inventory points, TBAAA = max(BAAA(IPTIDS(NN)), 1) (no 400 cap).
    _sh_sum1 = 0f0; _sh_sum2 = 0f0
    if _shade
        for nid in iptids
            tb = nid <= length(_pl_baaa) ? _pl_baaa[nid] : 0f0; tb < 1f0 && (tb = 1f0); _sh_sum1 += tb
        end
        for nid in iptids
            tb = nid <= length(_pl_baaa) ? _pl_baaa[nid] : 0f0; tb < 1f0 && (tb = 1f0); _sh_sum2 += _sh_sum1 / tb
        end
    end
    # MXRR (RDESCP, rd/rdescp.f): IRRTRE when root disease is active, else MAXTRE; ITRNIN = the first record still to be
    # grown by this call's closing ESGENT (estab.f:156). use_ps: the IE-family tally (ie_autoes_establish!) owns the
    # ESTAB call — its room check runs there, over its plot-major booking.
    mxrr = _rdescp(s)
    room = !use_ps || isempty(s.estab.es_aut_plot)     # IE-family tally that booked naturals (no PLANT/NATURAL due): checked
                                                       # in ie_autoes_establish!; with PLANT/NATURAL due they are booked below
    itrnin = use_ps ? Int(s.estab.itrnin) : t.n + 1
    compressed = false
    T = strp ? estab_trace_open!(s, strp_nt > 0 ? strp_nt : 1, per, Int(yr), nptids, idup, ncard, length(due)) : nothing
    filter!(a -> _estab_species_ok(s, a), due)
    trE = dbg(s, "ESTAB")
    @inbounds for nn in 1:nptids, rep in 1:idup
        # strp/estab.f:562-568 (ls/estab.f:566-572, metric/strp :572-578): before this plot's PLANT/NATURAL records are
        # passed to the list, IF(ITRN.GE.MXRR-99): ESGENT(ITRNIN) grows the records booked so far, ESCPRS(MXRR/2),
        # ITRNIN=ITRN+1, and OPFIND(2,MYACTS,NTODO) re-arms the PLANT/NATURAL OPGET list that ESCPRS's OPADD(250)
        # invalidated (jl iterates `due` directly — nothing to re-arm). No ESRANN draw is involved, so checking at the
        # top of the plot body keeps the establishment stream order.
        roomtxt = nothing
        if room && t.n >= mxrr - 99
            T === nothing || (roomtxt = rpt_aside!(s))
            use_ps && estb_trace_flush!(s, (nn - 1) * idup + rep)
            if t.n >= itrnin
                _estab_phase2!(s, collect(itrnin:t.n), per, yr, ifor, pccf_pre, ov_ba_pre, ov_avh_pre, rmsqd_pre, ptba_op)
                estab_esgent_mid!(s, itrnin, esg, fint)
            end
            rd_estb_sync!(s)                                   # RDESTB of the records booked so far (strp/estab.f:640)
            escprs!(s, mxrr ÷ 2; rank = 119, debug = trE)                  # ITEMP=MXRR/2; CALL ESCPRS(ITEMP,DEBUG)
            itrnin = t.n + 1; compressed = true
            T === nothing || (roomtxt = rpt_aside!(s, roomtxt))
        end
        # estb/estab.f:1199-1359: this plot's tally naturals (DO 33 best, DO 228 excess) precede its PLANT/NATURAL
        # records (DO 35) — the IE-family tally hands them over when PLANT/NATURAL is due (ie_book_pending!).
        ie_book_pending!(s, (nn - 1) * idup + rep) && (created = true)
        # per-replicate establishment RNG draws (estab.f:216-221): two for emsqr
        # (previously discarded on the no-treeht path), one for esdraw (the re-seed value).
        # estab.f:646-650 EMSQR = ±DRAW2 (sign from DRAW1<0.5). These two draws align with the live oracle only
        # for the FIRST plot; from plot 2 on, live's per-plot ESRANN count is inflated by the AUTOES natural-regen
        # tally (STOADJ block + species tally, estab.f:651+), which runs where `use_ps` holds, below. The IE PLANT
        # branch below now USES these two draws to form EMSQR (RNG-NEUTRAL — the draws were already taken); the CI
        # essubh disp stays 0 (#143-entangled, .sum-inert on cit01). The essubh MEAN (PN) is bit-exact vs live.
        _emd1 = esrann!(s.rng); _emd2 = esrann!(s.rng)
        _emsqr = (_emd1 < 0.5f0 ? -1f0 : 1f0) * _emd2          # estab.f:646-650 (consumed here whether or not used)
        esdraw = trunc(esrann!(s.rng) * 100000f0 + 0.5f0)
        if use_ps                                              # plot NCOUNT = (nn-1)·IDUP + rep (estab.f NCOUNT order)
            ncount = (nn - 1) * idup + rep
            s.rng.es0 = es_ps[ncount]; _emsqr = s.estab.es_plot_emsqr[ncount]
        end
        if T !== nothing
            _tn = (nn - 1) * idup + rep; _tip = _es_iprep(s, _tn)
            estab_trace_plot!(s, T, nn, _tip, rep == 1 || _tip != _es_iprep(s, _tn - 1), _emsqr)
        end
        _kph = 0                                               # PLANT index within this plot (DO 322 order)
        _kdo = 0                                               # ITODO: every due activity counts (estab.f:978)
        # this plot's ITPP at DO 322 (estab.f:679-682; 0 on the no-stocking branch :959 or without a stocked tally)
        _itpp_pl = (use_ps && length(s.estab.es_plot_itpp) == nptids * idup) ?
                   Int(s.estab.es_plot_itpp[(nn - 1) * idup + rep]) : 0
        _ncan = 0
        for a in due
            _kdo += 1
            # estab.f:979-984 (strp :427-432, ls :432): a plot holds at most 99 tally + PLANT/NATURAL records; a request past
            # that is OPDEL1'd, so it is gone for every later plot too. The cancelled ones are always this list's tail.
            if _itpp_pl + _kdo > 99
                _kdo -= 1; _ncan += 1
                continue
            end
            sp = round(Int, a.params[1]); (1 <= sp <= MAXSP) || continue
            ptree = a.params[2] * (a.params[3] / 100f0) / dupnpt
            ptree <= 0f0 && continue
            # PLANT/NATURAL field 7 shade code ISHADE=IFIX(PRMS(6)) (strp/estab.f:441-462, estb/estab.f:992-1014,
            # ls/estab.f:446-467): FTEMP = the plot's BAA (already in [1,400]); 1 ⇒ PTREE·NPTIDS·FTEMP/SUM1 (more on the
            # denser plots), 2 ⇒ PTREE·NPTIDS·(SUM1/FTEMP)/SUM2 (more on the open plots); the stand total is conserved.
            ish = unsafe_trunc(Int, a.params[6]); _pt0 = ptree
            if ish == 1 || ish == 2
                _nidh = iptids[nn]
                ftemp = clamp(_nidh <= length(_pl_baaa) ? _pl_baaa[_nidh] : 0f0, 1f0, 400f0)
                ptree = ish == 1 ? ptree * nptids * ftemp / _sh_sum1 : ptree * nptids * (_sh_sum1 / ftemp) / _sh_sum2
            end
            _kph += 1
            # a cycle number resolves to the calendar year at that cycle (cycle_year_at) before the
            # DELAY offset — else `delay = 2 - 2016 = -2014` ⇒ age≈2019 ⇒ grossly over-sized "seedlings". A
            # calendar-year date carries its own sub-cycle offset unchanged. The date is FVS's 1-BASED cycle number
            # (the `due` filter matches a.year == control.cycle+1) while cycle_year_at takes the 0-based cycle ⇒
            # a.year−1. Passing a.year gave the NEXT cycle's start year (DELAY=FINT ⇒ AGE clamped to 1 ⇒ ~1-ft
            # seedlings); live FVSbm_g16 gives `PLANT 2.0` output identical to the calendar `PLANT <IY(2)>`.
            pyr    = _plant_year(s, a)
            delay  = pyr - Int(yr)
            trage  = a.params[4] < 0.5f0 ? 2f0 : a.params[4]; trage > 10f0 && (trage = 10f0)
            age = Float32(per) - Float32(delay) - Float32(gentim) + trage; age < 1f0 && (age = 1f0)
            if _strp_abirth(s.variant) || s.variant isa Southern
                # {sn,bm,ec,so,ws,strp}/essubh.f: DELAY rounded, -3..TIME; AGE=TIME-DELAY-GENTIM+TRAGE with the GENTIM that the
                # PLANT before this one left (strp/estab.f:317, 508-512). MEASURED FVSec_up: planted in year 3 of a 10-year cycle.
                age = Float32(per) - Float32(clamp(delay, -3, per)) - _gchain + trage; age < 1f0 && (age = 1f0)
            end
            si  = s.plot.sp_site_index[sp]
            # ESSUBH base height (essubh.f:73-82). NE uses its OWN formula — NOT the site-curve height at the
            # tree age: a per-species reference age CARAGE (essubh.f MAPNE, distinct from the htcalc curve map),
            # H = NC-128 site-curve height at CARAGE, then HHT = (H/CARAGE)·min(5, TIME−DELAY) (avg juvenile rate
            # × available time). The `age` above is FVS's REGENT-start AGE (essubh.f:93), used by growth, not the
            # planted height. SN keeps the Curtis-Arney htcalc_height(age).
            _dil_last = get(_ie_first2, sp, 0.1f0)                 # FIRST(2,sp) this tree reads (IE branch advances it)
            hht = if s.variant isa Northeast
                carage = Float32(_NE_ESSUBH_REFAGE[sp])
                (ne_htcalc_height(sp, si, carage) / carage) * min(5f0, Float32(per) - Float32(delay))
            elseif s.variant isa CentralStates
                # CS ESSUBH (cs/essubh.f:72-81): identical NE-style base height with the CS refage map +
                # the CS NC-128 forward curve — H at CARAGE, then (H/CARAGE)·min(5, TIME−DELAY).
                carage = Float32(_CS_ESSUBH_REFAGE[sp])
                (cs_htcalc_height(sp, si, carage) / carage) * min(5f0, Float32(per) - Float32(delay))
            elseif s.variant isa LakeStates
                # LS ESSUBH (ls/essubh.f:68-77): identical NE/CS-style base height — carage from ls/essubh.f's
                # own MAPLS map, H via the LS NC-128 curve (htcalc IVAR=1), then (H/CARAGE)·min(5, TIME−DELAY).
                carage = Float32(_LS_ESSUBH_REFAGE[sp])
                (ls_htcalc_height(sp, si, carage) / carage) * min(5f0, Float32(per) - Float32(delay))
            elseif s.variant isa CentralRockies
                _CR_ESSUBH_HHT[sp]        # cr/essubh.f: a FIXED per-species base height (not a height-at-age curve)
            elseif s.variant isa InlandEmpire || s.variant isa Kootenai
                # KT: kt/essubh.f is ie/essubh.f's first 11 species verbatim (same PN/SIG/UHAB/UPRE/UPHY; OT(11) = the WH form).
                # IE NATURAL/PLANT base height (ie/essubh.f) — the subsequent/planted-tree height model
                # HHT = EXP(PN + EMSQR·DILATE·BNORM·SIG). IHTSER from the shared estab MYGRUP→MYHTS bracket
                # (estb_ihtser); IPREP=1 (NONE) / IPHY=3 defaults (esplt2.f:191-192); BAA = overstory competition
                # clamp[1,400]; XCOS/XSIN = cos/sin(aspect)·slope. disp = EMSQR·DILATE·BNORM (estab.f:646-650 +
                # essubh.f:118), the log-normal dispersion realized per PLANT record — same form the IE tally path
                # uses (inlandempire/establishment.jl:1002-1005). Restores the planted-height SPREAD: the median
                # EXP(PN) (disp=0) was biased LOW (Jensen: E[exp(disp·σ)]>1, plus the XMIN floor lifts the low
                # tail) ⇒ the cohort out-grows/crosses breast height too slowly ⇒ the BA/CCF/SDI under-bias.
                # LIMITATION (distribution-level, NOT per-record bit-exact): FVS draws EMSQR once per plot and
                # advances FIRST(2,sp) in the tally block BEFORE the PLANT block WITHIN the same plot; jl runs the
                # whole tally then the whole PLANT block, so neither the per-plot EMSQR nor the FIRST(2,sp)
                # accumulator is threaded between the two — this reproduces the aggregate (seed-invariant) spread,
                # not the exact per-record heights. Used ONLY when the keyword gives no AVE.HEIGHT (the treeht≥0.1
                # branch below overrides it with the user height + lognormal BACHLO draw). XMIN floor applied below.
                let _slo = s.plot.slope
                    _iage = trunc(Int, (Float32(per) - Float32(delay) - Float32(gentim)) + 0.5f0)   # essubh.f AGE=TIME-DELAY-GENTIM; IAGE=INT(AGE+.5)
                    _iage < 1 && (_iage = 1); _iage > 20 && (_iage = 20)
                    _dil = get(_ie_first2, sp, 0.1f0); _ie_first2[sp] = sqrt(_dil)                   # FIRST(2,sp): 0.1 → sqrt per use (estab.f:1039)
                    ie_essubh(sp, age, clamp(s.plot.basal_area, 1f0, 400f0),
                              estb_ihtser(s), 1, 3,
                              _slo*fcos(s.plot.aspect), _slo*fsin(s.plot.aspect), _slo, s.plot.elevation,
                              _emsqr * _dil * _IE_ES_BNORML[_iage])
                end
            elseif s.variant isa Teton
                # tt/essubh.f: a fixed per-species base height, except PP (10) which takes the CI PP subsequent-height
                # model (essubh.f:123-125) HHT=EXP(PN+EMSQR·DILATE·BNORM·0.49076), PN=−1.99480+1.53946·ln(AGE)
                # −0.00402·BAA −0.14710 +UPRE(IPREP) −0.01155·ELEV; AGE=TIME−DELAY−GENTIM+TRAGE (TIME=FINT, the
                # rounded/clamped DELAY, the GENTIM chain), IAGE=INT(AGE+.5). DILATE=FIRST(2,sp) (estab.f:467), then
                # FIRST(2,sp)=SQRT(DILATE) (:491) for every PLANT species. IPREP=1 (UPRE=0). Clamped [XMIN,HHTMAX].
                _dil_tt = get(_tt_first2, sp, 0.1f0); _tt_first2[sp] = sqrt(_dil_tt)
                if sp == 10
                    _pdt = Float32(clamp(delay, -3, per))
                    _aget = Float32(per) - _pdt - _gchain + trage; _aget < 1f0 && (_aget = 1f0)
                    _iaget = clamp(trunc(Int, _aget + 0.5f0), 1, length(_IE_ES_BNORML))
                    _ipr = isempty(_strp_ipprep) ? 1 : Int(_strp_ipprep[(nn - 1) * idup + rep])
                    _upre = _ipr == 2 ? 0.20729f0 : _ipr == 3 ? 0.18491f0 : _ipr == 4 ? 0.11864f0 : 0f0
                    # BAA = BAAA(NNID) clamped [1,400] (strp/estab.f:349-352): the plot's post-growth OVERSTORY
                    # (D≥REGNBK) basal area ×PI/GROSPC (dense.f:212-213) — not the stand BA, which is stale here (the
                    # cycle-start value) and counts the sub-REGNBK trees. MEASURED FVStt_up 2780339010690 PLANT 2 PP:
                    # BAA 155.805 (stand BA 133.654) ⇒ HHT 0.44445 vs jl 0.48585 for the first record.
                    _nid = iptids[nn]
                    _baa = clamp(_nid <= length(_pl_baaa) ? _pl_baaa[_nid] : 0f0, 1f0, 400f0)
                    _pnt = -1.99480f0 + 1.53946f0 * flog(_aget) - 0.00402f0 * _baa -
                           0.14710f0 + _upre - 0.01155f0 * s.plot.elevation
                    fexp(_pnt + _emsqr * _dil_tt * _IE_ES_BNORML[_iaget] * 0.49076f0)
                else
                    _TT_ESSUBH_HHT[sp]
                end
            elseif s.variant isa CentralIdaho
                # CI subsequent/planted base height (ci/essubh.f, HHT=EXP(PN + disp·SIG)). IHTSER from the
                # shared estb habitat-bracket chain (estb_ihtser, the shared estab MYGRUP→MYHTS map, estab.f:493);
                # IPREP=1/IPHY=3 defaults (esplt2.f:191-192). BAA=overstory competition clamp[1,400]; XCOS/XSIN=
                # cos/sin(aspect)·slope (estab.f:480). disp = EMSQR·DILATE·BNORM (per-stand 2-draw EMSQR × per-species
                # sqrt-shrink DILATE × deterministic BNORML[IAGE]); MEASUREMENT PASS uses disp=0 (deterministic mean),
                # validated .sum-inert on cit01 (planted seedlings stay sub-threshold, never enter the summary TPA).
                # With the estb plot chain (use_ps) the height is re-derived below by estb_planted_height from the
                # plot's EMSQR and FIRST(2,sp) — advance FIRST(2,sp)=SQRT(DILATE) here (estab.f:1039), as the IE branch does.
                _ie_first2[sp] = sqrt(get(_ie_first2, sp, 0.1f0))
                let _slo = s.plot.slope
                    ci_essubh(sp, age, clamp(s.plot.basal_area, 1f0, 400f0),
                              estb_ihtser(s), 1, 3,
                              _slo*fcos(s.plot.aspect), _slo*fsin(s.plot.aspect), _slo, s.plot.elevation, 0f0)
                end
            elseif s.variant isa BlueMountains
                # BM base height (bm/essubh.f): HHT = SMHTGF(sp, MODE=0, DTIME=AGE) = the small-tree height-at-total-
                # age curve. Deterministic — NO EMSQR/DILATE/ELEV (bm/essubh.f discards them). SI = per-species SITEAR.
                bm_essubh_hht(sp, si, age)
            elseif s.variant isa Utah
                # UT base height (ut/essubh.f): a FIXED per-species table (no age/site/EMSQR), clamped [XMIN,HHTMAX]
                # by the shared engine. (The UT stump-sprout subsystem — the strp/esuckr.f + vstrp/essprt.f
                # CASE('UT') Crouch aspen model — is ported and dispatched in sprout.jl; utt01 runs end-to-end
                # with no crash and is bit-exact-or-cornered vs FVSut_g16, the residual being the pre-existing
                # UT growth straddle #206, which is present even in the unthinned control stand.)
                _UT_ESSUBH_HHT[sp]
            elseif s.variant isa EasternMontana
                # EM subsequent/planted base height (em/essubh.f, deterministic EXP(PN)). IHTSER from the habitat
                # code bracket search; IPHY=3 / IPREP=1 defaults (esplt2.f). BAA=overstory competition BA clamp[1,400].
                _ie_first2[sp] = sqrt(get(_ie_first2, sp, 0.1f0))      # FIRST(2,sp), as in CI (NATURAL cards: no tally dilations)
                _slo = s.plot.slope
                em_essubh_hht(sp, flog(age), clamp(s.plot.basal_area, 1f0, 400f0),
                              _slo*fcos(s.plot.aspect), _slo*fsin(s.plot.aspect), _slo, s.plot.elevation,
                              estb_ihtser(s), 3, 1)
            elseif s.variant isa Klamath
                _NC_ESSUBH_HHT[sp]        # nc/essubh.f fixed per-species base height; clamped [XMIN,HHTMAX]
            elseif s.variant isa EastCascades
                # EC base height (ec/essubh.f → ec/smhtgf.f MODE=0): the small-tree height-at-total-age
                # curve HHT = SMHTGF(sp, AGE) with SI = the species' SITEAR. Deterministic (no EMSQR/DILATE/
                # ELEV). The PLANT-no-height branch below then adds the [0,1.5] RAN draw (ec/estab.f:485).
                ec_essubh_hht(sp, si, age)
            elseif s.variant isa WestCascades || s.variant isa PacificNorthwest
                # WC/PN base height (wc/essubh.f == pn/essubh.f == op/essubh.f): a 1.0-ft, 0.1" seedling grown 5 yr by SMHGDG MODE=0
                # (CR=0.5, PTBAL=PTBA=0, AVHT=(5/FINT)·AVH+((FINT−5)/FINT)·ATAVH, smhgdg.f:182-190); HHT=1+HG5,
                # ×FINT/5 when FINT<5 (essubh.f:75-91). Redwood (sp 17) is HHT=2.0 flat. Deterministic.
                if sp == 17
                    2f0
                else
                    avht = (5f0 / Float32(per)) * ov_avh_pre +            # the gradd.f DENSE's AVH, as in OP: 0 on a bare stand
                           ((Float32(per) - 5f0) / Float32(per)) * s.plot.at_avg_ht
                    hg5, _ = _rg_smhgdg(s.variant, sp, 1f0, 0.1f0, 0.5f0, 0f0, 0f0, si, avht)   # PN: no DF King SI
                    hht_wc = 1f0 + hg5
                    per < 5 && (hht_wc *= Float32(per) / 5f0)
                    hht_wc
                end
            elseif s.variant isa Olympic
                # OP base height (op/essubh.f): a 1.0-ft seedling grown 5 yr by op/smhgdg.f (Gould–Harrington
                # small-tree HG5). ESSUBH-mode (MODE=0) forces CR=0.5, PTBA=PTBAL=0, RELHT=H/AVHT with
                # AVHT=(5/FINT)·AVH+((FINT−5)/FINT)·ATAVH (smhgdg.f:234-242). AVH is the gradd.f:192 DENSE's (after growth, before regen). HHT=1+HG5, scaled ·FINT/5 when FINT<5
                # (essubh.f:75-91). Redwood (sp 17) is assigned HHT=2.0 flat (no SMHGDG). Deterministic — no draw.
                if sp == 17
                    2f0
                else
                    avht = (5f0 / Float32(per)) * ov_avh_pre +
                           ((Float32(per) - 5f0) / Float32(per)) * s.plot.at_avg_ht
                    hg5, _ = op_smhgdg(sp, 1f0, 0.1f0, 0.5f0, 0f0, 0f0, avht, si)
                    hht_op = 1f0 + hg5
                    per < 5 && (hht_op *= Float32(per) / 5f0)
                    hht_op
                end
            elseif s.variant isa SouthCentralOregon
                # so/essubh.f: SH/WO (9,27) HHT=1, AS (24) HHT=5, else SMHTGF(MODE=0) — the small-tree height at total
                # AGE (MODE0 is an unset -fno-automatic local ⇒ 0; H likewise 0; CR=0; SI=SITEAR(I)).
                sp == 9 || sp == 27 ? 1f0 : sp == 24 ? 5f0 :
                    so_smhtgf(sp, 0f0, 0f0, 0f0, Float32(age), 0; si = si, ba = s.plot.basal_area, pct = 0f0,
                              avh = s.plot.avg_height)
            elseif s.variant isa WestSierra
                sp == 41 ? ((1.47043f0 + 0.23317f0 * si) / (31.56252f0 - 0.05586f0 * si)) * Float32(age) :   # ws/essubh.f
                           _WS_ESSUBH_HHT[sp]
            elseif s.variant isa CentralCalifornia || s.variant isa OregonCoast
                _CA_ESSUBH_HHT[sp]        # ca/essubh.f == oc/essubh.f: a fixed per-species base height (GO TO table)
            elseif s.variant isa BritishColumbia || s.variant isa Ontario
                1f0                       # canada/bc essubh.f and strp/essubh.f (ON): HHT=1.0 for every species
            else
                htcalc_height(bc, sp, si, age, montane)
            end
            treeht = a.params[5]; _hsub = hht
            # HTADJ (esin.f opt 15 → esnutr.f 442): per-species height adjustment added to HHT BEFORE the
            # XMIN/0.05 floor and HHTMAX clamp (estab.f:932/1033/1036). Default 0 (empty dict) ⇒ inert.
            hadj = isempty(s.estab.ht_adj) ? 0f0 : get(s.estab.ht_adj, Int32(sp), 0f0)
            _nph = Int(s.estab.es_plot_nph)
            if use_ps                                               # IE/EM: the tally's exact DO 322 height
                _ncnt = (nn - 1) * idup + rep
                _dl = (_nph > 0 && length(s.estab.es_plot_dil) == nptids * idup * _nph && _kph <= _nph) ?
                      s.estab.es_plot_dil[(_ncnt - 1) * _nph + _kph] :
                      _dil_last          # no tally dilations (no-stocking branch): planted-only FIRST(2) chain
                hht = estb_planted_height(s, a, per, Int(yr), _emsqr, _dl; pt = nn,
                                          iprep = length(s.estab.es_ipprep) >= _ncnt ? Int(s.estab.es_ipprep[_ncnt]) : 1,
                                          gentim = _gch_e)
                let _nd = delay < -3 ? -3 : delay, _dd = _nd > per ? Float32(per) : Float32(_nd)
                    _gch_e = (Float32(per) - _dd) < 5f0 ? 0f0 : Float32(per) - _dd - 5f0
                end
            elseif treeht >= 0.1f0                                  # PLANT specified a height
                hht = treeht; xh = flog(hht)
                while true
                    xxh = fexp(bachlo(s.rng, xh, 0.5f0; stream = :estab))
                    (0.5f0 * hht <= xxh <= 2f0 * hht) && (hht = xxh; break)
                end
                hht += hadj                                        # estab.f:1033 HHT=HHT+HTADJ (before the 0.05 floor)
                hht < 0.05f0 && (hht = 0.05f0)                      # PLANT floor 0.05 (estab.f:1034)
            elseif s.variant isa EasternMontana || s.variant isa CentralIdaho ||
                   s.variant isa InlandEmpire || s.variant isa Kootenai   # KT: the same estb/estab.f
                # (BM is NOT in this group: FVSbm is built from strp/estab.f, whose no-user-height PLANT path
                # (estab.f:485-489) DOES draw RAN=BACHLO(0.5,0.25) in [0,1.5] and adds it — live FVSbm_g16
                # debug: ESSUBH 7.805 → HHT 8.41 for WL. BM takes the default RAN branch below.)
                # Shared estb/estab.f:1035-1037 PLANT (no user height): HHT = essubh + HTADJ(default 0), floor XMIN —
                # NO RAN draw. Only the user-specified-height branch (treeht≥0.1, estab.f:1026-1034) draws the lognormal
                # BACHLO perturbation. jl already consumes the per-replicate EMSQR/ESDRAW draws (line ~218) for stream
                # sync, so skipping this extra RAN keeps the :estab stream aligned vs the live oracle. EM validated;
                # CI added #154 (was wrongly taking the else RAN-branch below → +~0.5 ft spurious height + a stream
                # desync). NOTE (CR/IE/TT): same shared-source no-draw applies, latent behind their essubh branches
                # (their validation used no-PLANT DB stands); fold them in when a PLANT .key is validated per variant.
                hht += hadj                                        # estab.f:1036 HHT=HHT+HTADJ (before the XMIN floor)
                hht < es_xmin[sp] && (hht = es_xmin[sp])
            else                                                   # default: RAN~N(0.5,0.25), accept RAN∈[ran_lo,ran_hi]
                while true
                    ran = bachlo(s.rng, 0.5f0, 0.25f0; stream = :estab)
                    (ran_lo <= ran <= ran_hi) && (hht += ran; break)  # estab.f:483/490 (variant-specific window)
                end
                hht += hadj                                        # estab.f:932 HEIGHT(N)=HHT+HTADJ (before the XMIN floor)
                hht < es_xmin[sp] && (hht = es_xmin[sp])           # default/natural floor XMIN (estab.f:1037)
            end
            hht > es_hhtmax[sp] && (hht = es_hhtmax[sp])
            T === nothing || estab_trace_card!(s, T, nn, a, sp, _pt0, ptree, delay, trage, _hsub, hht)
            if s.variant isa Teton || s.variant isa Utah || s.variant isa Ontario || s.variant isa Southern || _strp_abirth(s.variant)   # strp estab.f:508-512 GENTIM reset (chain)
                _pdg = Float32(clamp(delay, -3, per))
                _gchain = (Float32(per) - _pdg) < 5f0 ? 0f0 : Float32(per) - _pdg - 5f0
            end
            _rpt = s.estab.rpt                                  # estab.f DO 35 TOTTPA… += FTEMP (estb/AK: in plot order)
            if _rpt isa RegenRpt
                _rpt.family === :estb ? push!(_rpt.ev, ((nn - 1) * idup + rep, 2, sp, ptree, true)) :
                                        regen_rpt_plant!(_rpt, sp, ptree)
            end
            ibrkup = floor(Int, ptree / 10f0 + 1f0); brk = Float32(ibrkup)
            # Establishment DBH from the grown seedling height (esgent.f:55-62). A seedling still BELOW
            # breast height (HT < 4.5 ft) has no real DBH — FVS assigns the nominal `DBH = 0.1 + 0.001·HT`
            # (esgent.f:56), NOT the HTDBH⁻¹ inverse. jl previously ran HTDBH⁻¹ for every seedling, which
            # over-sized sub-breast-height regen (bare_natural: DBH 0.225 vs live 0.10 at HT~3.4 ft),
            # inflating stand BA ~0.26% and biasing large-tree DGF growth (D10). Only HT ≥ 4.5 uses the
            # inverse, floored to the species min DIAM + the height-proportional add.
            if !(s.variant isa Southern)
                # Every estab.f (strp :626, estb :1412, {cs,ls,ne} :630, metric/strp :620) books DBH(ITRN)=0.1 whatever the
                # height; REGENT(LESTB) reads that D (HK≤4.5 ⇒ DBH=D+0.001·HK, the BALMOD class, D ≥ BREAK) and assigns the
                # dubbed DK. MEASURED: the inverse here booked a tall CR NC/PW at D ≥ BREAK (1.0), so REGENT skipped its
                # calibrated DK (cr/regent.f:342); 1.3"/2.7" planted WL/PP in BM; CS 3276147010661 LESTB D 0.1 vs 0.97.
                dbh = 0.1f0
            elseif hht <= 4.5f0
                dbh = 0.1f0 + 0.001f0 * hht
            else
                # SN REGENT(LESTB) (strp/esgent.f:48 → sn/regent.f:294-332) done here: a NOHTDREG-calibrated species takes the
                # Wykoff DKK (LHTDRG ∧ IABFLG≠1), otherwise the inventory HTDBH inverse; DBH(K)<DIAM ⇒ DIAM (:329).
                w = regent_wykoff_dk(regent_wykoff_ctx(s), sp, 0f0, 0f0, hht)
                w === nothing && dbg_htdbh_dk(s, sp, 0f0, hht)
                dbh = w === nothing ? _htdbh_dbh(sd, sp, hht, ifor) : w[2]
                dbh < sd[:regent_min_diam][sp] && (dbh = sd[:regent_min_diam][sp])
                dbh += 0.001f0 * hht
            end
            for _ in 1:ibrkup
                n = t.n + 1; n + Int(t.ndead) > length(t.dbh) && break   # leave room for the dead block (t.n+1…t.n+ndead); else the volume loop `1:(t.n+ndead)` overruns the MAXTRE arrays (intermittent SIGSEGV on dense ESTAB stands with inventory dead records)
                t.n = n
                use_ps && push!(pl_plot, Int32((nn - 1) * idup + rep))
                t.iestat[n]      = Int32(0)  # estab.f:1438 PLANT/NATURAL records: IESTAT=0 (slot may be reused)
                t.zrand[n]       = -999f0    # estab.f:1424 ZRAND(ITRN)=-999.
                begin   # every linked estab.f clears these on a PLANT/NATURAL record (strp :640-660, ls, metric/strp :636-650)
                    # estb/estab.f:1427-1439: DG=HTG=0, OLDPCT=OLDRN=0, WK1=WK2=0, MISPUTZ(ITRN,0) — clear a reused slot.
                    # {sn,cs,ls,ne}/estab.f:644-660 the same; western strp (TT/UT/CR/...) and BC/ON too — MEASURED FVStt_up
                    # entry-ESCPRS PLANT (records into slots ESCPRS freed): stale OLDRN ⇒ cycle-2 DGSCOR draws desynced. MEASURED FVSsn_up 212263919010854 PLANT 2016: the 52 planted
                    # records reuse slots 565-616 that COMCUP freed; live DGSCOR enters cycle 4 with OLDRN 0 (2280 draws),
                    # jl with the stale slot OLDRN (0.7303…) ⇒ 2301 draws ⇒ every later DG desynced (2031 TPA 1450 vs 1335).
                    t.diam_growth[n] = 0f0; t.ht_growth[n] = 0f0
                    t.old_crown_pct[n] = 0f0; t.old_random[n] = 0f0
                    t.dg_prev[n] = 0f0; t.wk1[n] = 0f0; t.mort_pa[n] = 0f0; t.dmr[n] = Int32(0)
                    dbg_any(s) && _tr_misput(s, true)     # MISPUTZ(ITRN,0)
                end
                t.tree_id[n]     = Int32(10000000 + (Int(s.control.cycle) + 1) * 10000 + n)   # IDTREE=IDCMP1+ICYC*10000+ITRN (estab.f:164-165,1440) ⇒ TreeList "ES" id
                # IMC (TreeVal): estb/estab.f:1385-1386 — 1, but 2 for a planted tree NOT ranked best (NOTE≠1) while
                # STOADJ>0; strp/estab.f:600 always 1. NOTE comes from the tally's NBEST pass (es_plot_note, plot-major).
                _note = (use_ps && _nph > 0 && length(s.estab.es_plot_note) == nptids * idup * _nph && _kph <= _nph) ?
                        s.estab.es_plot_note[((nn - 1) * idup + rep - 1) * _nph + _kph] : 1
                t.mort_code[n]   = (_note != 1 && s.estab.stoadj > 0f0) ? Int32(2) : Int32(1)
                t.species[n]     = Int32(sp)
                t.dbh[n]         = dbh
                t.height[n]      = hht
                t.tpa[n]         = ptree / brk
                (s.wpbr === nothing || !strp) || wpbr_strp_time!(s, n, (kp = (nn - 1) * idup + rep; ip = s.estab.es_ipprep;
                                                                       kp <= length(ip) ? Int(ip[kp]) : 1))       # TIME of BRESTB (strp/estab.f:661)
                # WK4 = HTIMLT (estb/estab.f:1436). IE/EM (estb): DO 322 calls ESSUBH (TIME=FINT) BEFORE the HTIMLT
                # block, and ie|em/essubh.f MODIFIES its arguments: DELAY → NINT, floored at −3, capped at TIME
                # (:49-53), and TRAGE → TIME−DELAY (:61). Then estab.f:1055-1063 GENTIM = FINT−DELAY<5 ? 0 :
                # FINT−DELAY−5, HTIMLT = min(TRAGE,GENTIM)/(GENTIM+1e-4) — so a standard PLANT gets 5/5.0001 =
                # 0.99998 (MEASURED live FVSie esgent WK4), NOT 1.0: <1 sends a sub-breast-height seedling down
                # esgent.f:60-62 (DBH=0.1+0.001·HT, DG=0) instead of REGENT's 0.1+DIAM·0.01+0.001·HK.
                # Other variants keep the full birth-cycle HTG (1.0; guards slot reuse). #193
                # TT/UT (strp estab.f:506-516, same shape after tt|ut/essubh.f:64-69 rounds/clamps DELAY and sets
                # TRAGE=TIME−DELAY): HTIMLT = min(TRAGE,GENTIM)/(GENTIM+1e-4) = 0.99998 for a start-of-cycle PLANT.
                t.htimlt[n]      = if s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai ||
                                      s.variant isa CentralIdaho ||    # ci/estab.f == estb estab.f; ci/essubh.f the same DELAY/TRAGE rewrite
                                      s.variant isa EastCascades ||    # ec/estab.f:510-516 (ec/essubh.f:52-58 DELAY→INT(+.5), TRAGE=TIME−DELAY)
                                      s.variant isa Teton || s.variant isa Utah || s.variant isa CentralRockies ||
                                      s.variant isa WestCascades || s.variant isa PacificNorthwest ||   # wc/pn estab.f:508-516
                                      s.variant isa BlueMountains ||   # bm/estab.f:508-516 (bm/essubh.f DELAY→INT(+.5), TRAGE=TIME−DELAY)
                                      s.variant isa Olympic ||  # op/estab.f == wc's (0.99998 for a PLANT); inert until OP ESGENT exists
                                      s.variant isa SouthCentralOregon || s.variant isa WestSierra ||   # so/ws/ca/oc estab.f == wc's
                                      s.variant isa CentralCalifornia || s.variant isa OregonCoast ||   # (:516); bc/estab.f:526 the same
                                      s.variant isa BritishColumbia || s.variant isa Klamath ||   # nc estab.f = strp's
                                      s.variant isa Ontario ||      # metric/strp/estab.f:626-631
                                      s.variant isa CentralStates || s.variant isa LakeStates ||   # {cs,ls,ne}/estab.f:508-520 after
                                      s.variant isa Northeast ||    # {cs,ls,ne}/essubh.f DELAY→INT(+.5)≥−3, TRAGE=TIME−DELAY
                                      s.variant isa Southern        # sn/essubh.f:53-61 the same, strp/estab.f:508-516
                    _pd = Float32(clamp(delay, -3, per))
                    _pgen = (Float32(per) - _pd) < 5f0 ? 0f0 : Float32(per) - _pd - 5f0
                    min(Float32(per) - _pd, _pgen) / (_pgen + 0.0001f0)
                else
                    1.0f0
                end
                # ABIRTH = AGEPL + GENTIM (estab.f:628/707) — the REGENT-start `age` already computed above IS
                # FVS's tree age (essubh.f:93). jl left birth_age=0 ⇒ established trees ran ~AGEPL+GENTIM (=7 for a
                # default PLANT) years too YOUNG ⇒ htgf's even-aged site curve (steeper when young) over-predicted
                # height growth as planted stands approached the site asymptote (late-cycle TopHt jl-high). CR-gated:
                # the eastern variants share this latent gap but are separately validated (avoid unvalidated churn).
                # CR/TT: western even-aged htgf reads birth_age. IE joins for CLIMATE ONLY: IE growth does NOT
                # read birth_age (only the Climate-FVS BIRTHYR does — climate_growth_wk4! + inlandempire/regent.jl
                # clim_treemult), so setting it is byte-identical for climate-off IE but gives established regen the
                # correct BIRTHYR=THISYR-ABIRTH so the Leites XDF/XPP/XWL transfer distance is nonzero (was: birth_age
                # =0 ⇒ BIRTHYR=now ⇒ XRELGR≡1 ⇒ under-grown diameter/volume under CLIMATE — matches oracle ABIRTH 5-8).
                # EM builds the identical estab.f (FVSem_buildDir/estab.f == FVSie's): ABIRTH=AGADSB/AGEXC/AGEPL (:1235/
                # :1324/:1414) + GENTIM (:1504). EM reads it in Climate-FVS BIRTHYR and the aspen REGENT (HITE1=f(ABIRTH));
                # birth_age=0 gave EM AutoEstb regen BIRTHYR=THISYR ⇒ DF GrowthMult 1.133 vs live 1.045 (stand 5352355010661).
                # #252: every western variant whose estab.f carries ABIRTH(ITRN)=AGEPL… + ABIRTH(I)=ABIRTH(I)+GENTIM
                # (the strp estab.f of UT/NC/PN/WC/EC/SO/CA/WS/OC/OP, the IE-family one of CI/KT, and BC's) — needed by
                # Climate-FVS BIRTHYR (clgmult/clmorts) now that those variants are climate-wired. BM keeps its own
                # measured AGEPL form below; IE/EM take the per-record AGEPL form below.
                # IE/EM: ABIRTH is AGEPL = FINT−DELAY+TRAGE at creation (estab.f:1064/1414, the ESSUBH-clamped DELAY
                # and the ORIGINAL TRAGE of :990) — what REGENT(LESTB) reads for aspen SITAGE (ie/regent.f:572; em
                # HITE1=f(ABIRTH)) — and esgent_add_gentim! adds the cycle's final GENTIM afterwards (estab.f:1504).
                # jl had stored AGE−GENTIM(FINT−5): IE planted aspen then grew from SITAGE 2 instead of live's 7
                # (DBH 0.7728 vs 0.7812).
                # CI: ci/estab.f is not in FVSci_sourceList.txt — CI links this same estb/estab.f (:1414 ABIRTH=AGEPL, :1504
                # +GENTIM after ESGENT). MEASURED FVSci_up forest 402 PLANT 1990 AS: ci/regent.f:671 LESTB SITAGE=ABIRTH=12
                # (FINT 10 − DELAY 0 + TRAGE 2), 17 next cycle; jl stored AGE=FINT−DELAY−GENTIM+TRAGE=7 and never added GENTIM
                # ⇒ planted aspen 2000 DBH 1.4765 vs live 1.5222.
                if s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai ||
                   s.variant isa CentralIdaho
                    _pdi = Float32(clamp(delay, -3, per))
                    t.birth_age[n] = Float32(per) - _pdi + trage
                    # AGEPL cross-index (estab.f:990 AGEPL(ITODO)=TRAGE, :1064 AGEPL(ITPP+ITODO)=FINT−DELAY+AGEPL(ITODO)):
                    # a later activity m=ITPP+ITODO (≤NTODO) re-stores AGEPL(m)=TRAGE_m over this tree's slot, so DO 35
                    # (:1414 ABIRTH=AGEPL(ITPP+JJ)) books TRAGE_m. MEASURED FVSci_up 402 PLANT WB/AS/CW, ITPP=2 plots:
                    # the first planted record (WB) enters ESGENT with ABIRTH 2 (=TRAGE of activity 3), AS/CW 12.
                    _mdo = _itpp_pl + _kdo
                    if _itpp_pl >= 1 && _mdo <= min(length(due), 99 - _itpp_pl)
                        _tm = due[_mdo].params[4]; _tm < 0.5f0 && (_tm = 2f0); _tm > 10f0 && (_tm = 10f0)
                        t.birth_age[n] = _tm
                    end
                    s.estab.gentim_post = (Float32(per) - _pdi) < 5f0 ? 0f0 : Float32(per) - _pdi - 5f0
                    s.estab.gentim_cyc = Int32(s.control.cycle)
                end
                # TT/UT (strp estab.f:517,628): ABIRTH = AGEPL = FINT−DELAY+TRAGE with the essubh-rounded DELAY and the
                # ORIGINAL TRAGE (:438) — read by REGENT(LESTB) as SITAGE for aspen/MM (tt/smhtgf.f:45, tt|ut/regent.f
                # LESTB). esgent_add_gentim! adds the call's final GENTIM after ESGENT (estab.f:707).
                # Every other western variant links the same strp/estab.f (BC/ON metric/strp :622/:700). They used to get the
                # REGENT-start AGE (7 for a default 10-yr PLANT) and no GENTIM: SO planted aspen grew from SITAGE 7 where
                # so/regent.f:321 reads ABIRTH=12 (HTGR 18.6457 live, PLANT 24 in 2020), and Climate BIRTHYR was 10 yr late.
                if s.variant isa Teton || s.variant isa Utah || s.variant isa CentralRockies ||  # cr/estab.f == tt's
                   s.variant isa Ontario || _strp_abirth(s.variant) || s.variant isa _EAST     # {strp,ls}/estab.f:628, :632
                    _pdi = Float32(clamp(delay, -3, per))
                    t.birth_age[n] = Float32(per) - _pdi + trage
                    s.estab.gentim_post = (Float32(per) - _pdi) < 5f0 ? 0f0 : Float32(per) - _pdi - 5f0
                    s.estab.gentim_cyc = Int32(s.control.cycle)
                end
                # Records go on inventory point `nn` (estab.f:313 ITRE=IPTIDS[nn]).
                # point_ba scales each point's raw BA by PI/GROSPC with PI=NPTIDS, so with
                # the planted TPA spread evenly over NPTIDS points each point_ba comes back
                # to the full stand BA — matching the oracle's pba=ba_v fallback (PTBAA≤0)
                # for fresh establishment, for any NPTIDS (NPTIDS=1 ⇒ this is point 1).
                t.plot_id[n]     = Int32(iptids[nn])
                t.crown_pct[n]   = Int32(0)            # crown set in phase 2 (REGENT lestb)
                t.crown_ratio[n] = 0f0
                t.norm_ht[n]     = Int32(0)
                # estab.f:604-623 clears these on every new record; the slot may hold a deleted/dead record
                # (a stale ITRUNC>0 with NORMHT=0 sent r4_topkill's cftopk/bftopk to NaN board feet). Same
                # reset the sprout path does (sprout.jl). All are 0 on a never-used slot ⇒ inert there.
                t.trunc[n]       = Int32(0)
                t.defect[n]      = Int32(0); t.special[n] = Int32(0)
                t.cut_code[n]    = t.stale_cut[n]      # KUTKOD(ITRN) is not set: the slot's old code
                t.lbirth[n]      = false               # its age was not read with the tree
                t.cull[n]        = 0f0; t.decay_code[n] = Int32(0); t.woodland_stems[n] = Int32(0)
                zero_prev!(t, n); zero_fiavbc_bio!(t, n)   # estab.f:1216-1224 / esuckr.f: ABVGRD_BIO … FOLI_CARB, CARB_FRAC = 0
                t.sort_key[n]    = Float64(n)
                # Newly-established trees carry NO volume in their birth cycle (FVS: VOLS runs BEFORE the new
                # records are inserted — see grow_cycle! note "regen first gets volume from the next cycle's
                # VOLS"). Zero the volume fields so the post-ESTAB .sum does not sum a STALE value inherited from
                # this array slot's prior occupant — a DEAD inventory tree (compute_volumes! writes cuft_vol over
                # 1:(n+ndead), so slots n+1…n+ndead hold real dead-tree volume) or a removed record. Without this,
                # an all-dead-inventory (HISTORY=6) + heavy-ESTAB stand (EM/IE) over-reports TCuFt/MCuFt/BdFt by
                # the reused slot's volume (a 0.1" seedling summing 22 cuft ⇒ 2600 cuft/acre). Correct volume is
                # filled by next cycle's compute_volumes!.
                t.cuft_vol[n]       = 0f0; t.merch_cuft_vol[n] = 0f0
                t.saw_cuft_vol[n]   = 0f0; t.bdft_vol[n]       = 0f0
                t.merch_top_cf[n] = 0f0; t.merch_top_bf[n] = 0f0        # estb/estab.f DO 35 does not set HT2TD: docs/patches/esuckr_ht2td_unset.patch
                created = true
            end
        end
        if _ncan > 0                                           # estab.f:1067-1071 "… REQUESTS WERE CANCELED BECAUSE THERE
            resize!(due, length(due) - _ncan); plants_cancelled!(s, _ncan)   # WERE TOO MANY" (RCDSET 1); OPDEL1 ⇒ later plots skip them
        end
        if T !== nothing
            T.ntodo -= _ncan
            estab_trace_end!(s, T, nn, _tip, _tn, esdraw)
            roomtxt === nothing || rpt_append(s, roomtxt)
        end
        es = esdraw; (es % 2f0 == 0f0) && (es += 1f0); s.rng.es0 = Float64(es)  # ESRNSD(true,esdraw)
    end
    use_ps && (s.rng.es0 = es0_post_tally)             # ESS0 = the tally's post-ESAVE reseed (estab.f:1075, last plot)
    # FVS books all of a plot's records inside the per-plot loop — best (estab.f:1255) → excess (:1344) → PLANT/
    # NATURAL (:1436) — before the next plot. jl's AUTOES tally booked its naturals (all plots) just before this
    # pass; interleave so plot k's planted records follow plot k's naturals. Storage order drives the REGENT(LESTB)
    # crown-dub draw order (regent.f:301, I=ITRNIN..ITRN) and the SPESRT species-major IND1 used for every later
    # per-record draw, so the block must match the oracle's layout, not just its contents.
    aplot = s.estab.es_aut_plot
    created_pos = collect((compressed ? itrnin : nstart + 1):t.n)   # storage positions of the records THIS pass created (tracked
                                                       # through the interleave below — PHASE 2 must crown-dub these)
    if use_ps && !isempty(pl_plot) && !isempty(aplot) && Int(s.estab.es_aut_first) + length(aplot) - 1 == nstart &&
       all(>(0), aplot)
        lo = Int(s.estab.es_aut_first)
        srcs = vcat(collect(lo:nstart), collect((nstart + 1):t.n))
        tags = vcat(aplot, pl_plot)
        cat_ = vcat(zeros(Int, length(aplot)), ones(Int, length(pl_plot)))   # 0 = natural, 1 = planted
        order = sortperm(collect(1:length(srcs)); by = k -> (tags[k], cat_[k], k))
        perm = srcs[order]
        if perm != srcs
            permute_records!(t, lo, perm)
            @inbounds for i in lo:t.n; t.sort_key[i] = Float64(i); end
            # FVS stamps IDTREE=IDCMP1+ICYC*10000+ITRN at the slot where it CREATES each record (estab.f:1260/1350/
            # 1440); after re-laying jl's block into that slot order, re-stamp so the TreeList "ES" ids match.
            icyc_id = (Int(s.control.cycle) + 1) * 10000
            @inbounds for i in lo:t.n; t.tree_id[i] = Int32(10000000 + icyc_id + i); end
            # the created (PLANT/NATURAL keyword) records now sit wherever the interleave put them — not at
            # nstart+1:t.n (those slots may now hold the tally's naturals). Follow them so EM's PHASE-2 crown dub
            # hits the new keyword records, as before the interleave (IE's own esgent crown-dubs every new record).
            created_pos = [lo + k - 1 for k in eachindex(perm) if perm[k] > nstart]
        end
    end
    T === nothing || estab_trace_booked!(s, T, itrnin)
    # PHASE 2 — ESGENT → REGENT(lestb): assign each new tree its open-grown crown in
    # SPESRT (species-then-record) order (regent.f:107-116). cr = 0.89722 −
    # 0.0000461·PCCF + 0.07985·N(0,1)[±1], clamp [0.20,0.90]; the crown draw uses the
    # MAIN RANN stream (separate from the ESRANN heights). The per-cycle CROWN
    # (crown_ratio_update!, run after) then applies its ±1%/yr change limit (~85).
    if created
        _estab_phase2!(s, created_pos, per, yr, ifor, pccf_pre, ov_ba_pre, ov_avh_pre, rmsqd_pre, ptba_op)
        # ESGENT calls SPESRT to RE-ESTABLISH the species-order sort after adding
        # regen (esgent.f:41-44). SPESRT/LNKCHN visit records in ascending-record
        # order, so reset the lineage key to the physical record position: otherwise
        # stale TRIPLE lineage keys (3·K+offset) from earlier cycles, which are never
        # reconciled without a thinning compaction, scramble the post-establishment
        # species_sort! order and desync the per-tree DGSCOR RNG stream from FVS.
        @inbounds for i in 1:t.n
            t.sort_key[i] = Float64(i)
        end
        compute_density!(s)
    end
    compressed && (s.estab.itrnin = Int32(itrnin))     # estab.f:1188 ITRNIN=ITRN+1 ⇒ the closing ESGENT's (simulate.jl) nstart
    push!(s.estab.years_done, yr)
    return created
end

"""
    estab_dense_baaa(s) -> Vector{Float32}

BAAA(IP) as ESTAB reads it (dense.f:139-141 zeroed, :212-213 accumulated): per internal inventory point IP (ITRE), the
OVERSTORY (D ≥ REGNBK) basal area BAAA(IP) += BATREE·PI/GROSPC with BATREE = 0.005454154·WK5, WK5 = D·(D·P), walked in
the IND1 order of the gradd.f:192 DENSE that precedes ESTAB (`estab_dense_view`). Unclamped; ESTAB indexes it by
NNID = IPTIDS(NN) and clamps BAA to [1,400] (strp/estab.f:349-352, estb/estab.f:482-484). A point past the last record's
ITRE reads 0.
"""
function estab_dense_baaa(s::StandState)::Vector{Float32}
    p = s.plot
    ord, dbh, tpa, pid, _ = estab_dense_view(s)
    np = 0
    @inbounds for i in ord; np = max(np, Int(pid[i])); end
    baaa = zeros(Float32, np)
    regnbk = _regnbk(s.variant)
    @inbounds for i in ord
        d = dbh[i]; d < regnbk && continue                                   # dense.f:212 IF(D.LT.REGNBK) GO TO 10
        ip = Int(pid[i]); ip >= 1 || continue
        baaa[ip] += 0.005454154f0 * (d * (d * tpa[i])) * p.pi / p.gross_space   # dense.f:184-190,213
    end
    return ppe_baaa!(s, baaa)
end

"""
    estab_dense_view(s) -> (order, dbh, tpa, plot_id, species)

The record view ESTAB's DENSE-common sums (BAAA/OVER/BAT, dense.f:179-214, IND1 order) read: the pre-ESCPRS snapshot when
ESNUTR compressed before this ESTAB (esnutr.f:391; COMPRS does not re-run DENSE), else the live list — walked in the
gradd.f:192 IND1 (`dense_ind1`) when ESNUTR's sprout SPESRT re-sorted the chains in between (esnutr.f:119-125).
"""
function estab_dense_view(s::StandState)
    ds = s.estab.dense_snap
    if ds === nothing
        o = s.estab.dense_ind1
        return (isempty(o) ? _ind1_order(s) : view(o, 1:length(o)), s.trees.dbh, s.trees.tpa, s.trees.plot_id, s.trees.species)
    end
    return (view(ds.order, 1:length(ds.order)), ds.dbh, ds.tpa, ds.plot_id, ds.species)
end

"""
    estab_room!(s, itrnin, mxrr, esg, fint) -> itrnin

The per-plot tree-list room check of ESTAB (estb/estab.f:1183-1189, strp :562-568, ls :566-572, metric/strp :572-578),
for the variants whose ESGENT is the `*_esgent!` chain: IF(ITRN.GE.MXRR-99) THEN ESGENT(ITRNIN) (the records booked
so far this call — none at plot 1), ESCPRS(MXRR/2) (integer ITEMP), ITRNIN=ITRN+1, OPFIND(2,MYACTS,NTODO). The OPFIND
only re-arms the PLANT/NATURAL OPGET cursor that ESCPRS's OPADD(250) invalidated; jl iterates the activities directly.
"""
function estab_room!(s::StandState, itrnin::Int, mxrr::Int, esg, fint::Float32; plot::Int = 1)::Int
    s.trees.n >= mxrr - 99 || return itrnin
    estb_trace_flush!(s, plot)
    s.trees.n >= itrnin && estab_esgent_mid!(s, itrnin, esg, fint)
    rd_estb_sync!(s)                                    # RDESTB of the records booked so far (estab.f, per record)
    escprs!(s, mxrr ÷ 2; rank = 119, debug = dbg(s, "ESTAB"))
    return s.trees.n + 1
end

# WK1(I)=DG(I) for the records ESGENT just grew (lo:hi). dgdriv.f:142 (kt/ci dgdriv.f:169-172) copies WK1=DG over ALL
# records at the START of the next DGDRIV, so a record born this cycle enters the next MORTS (ie/kt/ci/tt morts.f
# reads WK1) with its ESGENT DG. jl copies dg_prev in the growth-apply loop, before establishment, so the new records
# get it here: after the closing ESGENT (simulate.jl) and after each MID-ESTAB ESGENT, before that ESCPRS merges DG
# (comprs.f:800-929 weights DG; dg_prev rides the same weights ⇒ merged WK1 = merged DG). Without the mid copy the
# records booked before a mid-ESTAB crossing kept WK1=0 ⇒ the morts.f:273 `WK1.EQ.0` vigor branch.
function estab_wk1_copy!(s::StandState, lo::Int, hi::Int)
    (s.variant isa InlandEmpire || s.variant isa Teton || s.variant isa Kootenai || s.variant isa CentralIdaho) || return
    t = s.trees
    @inbounds for i in max(lo, 1):hi
        t.dg_prev[i] = t.diam_growth[i]
    end
    return
end

# A MID-ESTAB ESGENT(ITRNIN) (estab.f:1185, strp :565, ls :569) through the variant `*_esgent!` chain — without the
# closing DO 230 ABIRTH+=GENTIM, which esgent_add_gentim! skips while esgent_mid is set.
function estab_esgent_mid!(s::StandState, itrnin::Int, esg, fint::Float32)
    esg === nothing && error("mid-ESTAB ESGENT needs the grow_cycle! ESGENT context (esg)")
    s.estab.esgent_mid = true
    try
        estab_esgent_chain!(s, itrnin - 1, esg; fint = fint)
    finally
        s.estab.esgent_mid = false
    end
    regen_rpt_esgent!(s, itrnin, s.trees.n)             # esgent.f SUMPX/SUMPI of the records this ESGENT grew
    estab_wk1_copy!(s, itrnin, s.trees.n)               # their WK1=DG, before the ESCPRS that follows merges DG
    return nothing
end

# The estb (IE/EM/KT/CI) and AK establishment calls are decided and run by their own tally code (ie_autoes_establish!,
# ak_esnutr!), not by estab_prep_esnutr!'s strp/ls decision.
# The variants linking estb/estab.f (bin/FVS{ie,em,kt,ci}_sourceList.txt).
_estb_estab(v) = v isa InlandEmpire || v isa EasternMontana || v isa Kootenai || v isa CentralIdaho
_estab_own_tally(v) = v isa InlandEmpire || v isa EasternMontana || v isa Kootenai || v isa CentralIdaho || v isa SoutheastAlaska

"""
    _estab_phase2!(s, created_pos, per, yr, ifor, pccf_pre, ov_ba_pre, ov_avh_pre, rmsqd_pre, ptba_op)

establish!'s PHASE 2 — the ESGENT → REGENT(.TRUE.,ITRNIN) of the records `created_pos` booked by this ESTAB call, for the
variants whose ESGENT is not a separate `*_esgent!` (SN crown dub; NE/CS/LS/OC/OP crown + birth-cycle growth). Run at the
end of the call (estab.f:1493) and, when the list fills, mid-call before ESCPRS (strp/estab.f:562-565, ls :566-569).
The inputs are the pre-establishment snapshots establish! takes before booking (the gradd.f:192 DENSE stand values).
"""
function _estab_phase2!(s::StandState, created_pos::Vector{Int}, per::Int, yr, ifor::Int,
                        pccf_pre, ov_ba_pre, ov_avh_pre, rmsqd_pre, ptba_op::Vector{Float32})
    t = s.trees; sd = s.coef.species
    !_phase2_esgent(s.variant) || isempty(created_pos) || esgent_head!(s, minimum(created_pos))
    rt = s.variant isa _EAST && !isempty(created_pos) && dbg(s, "REGENT")     # REGENT(.TRUE.,ITRNIN)
    rt && rg_head(s, s.variant, 0f0, 0f0, Float32(per))
    ro = s.variant isa OregonCoast && !isempty(created_pos) && dbg(s, "REGENT")
    rp = s.variant isa Olympic && !isempty(created_pos) && dbg(s, "REGENT")
    (ro || rp) && (rg_head(s, s.variant, 0f0, 0f0); oc_rg_start!(s))
    ro && ca_rg_scale!(s, Float32(per > 5 ? per - 5 : per), 5f0)
    newidx = sort(created_pos; by = i -> (Int(t.species[i]), i))
    # NE only: REGENT(LESTB) also GROWS each new seedling its creation cycle (esgent.f:48). SN's
    # essubh assigns the full height-at-age directly, so SN needs no growth here; NE's essubh gives
    # a BASE height that this grows to the cycle-end height (the BARE-stand TopHt fix). XWT=0 for LESTB.
    # CS shares NE's REGENT(LESTB) shape: ESSUBH gives a BASE height that this grows to the cycle-end
    # height, with the CS NC-128 increment + CS balmod (cs/regent.f:118-340, FNT=FINT−5).
    ne_estab = s.variant isa Northeast
    cs_estab = s.variant isa CentralStates
    ls_estab = s.variant isa LakeStates
    oc_estab = s.variant isa OregonCoast; op_estab = s.variant isa Olympic   # {oc,op}/regent.f REGENT(LESTB) DBH step (FINT≤5)
    sn_estab = s.variant isa Southern
    sn_rdiam = sn_estab ? sd[:regent_min_diam] : Float32[]
    sn_dlo = sn_estab ? sd[:dg_bound_dbh_lo] : nothing; sn_dhi = sn_estab ? sd[:dg_bound_dbh_hi] : nothing
    local ebau_e, b3_e, avh_e, scale_e, rdiam_e, rnd_e
    local cb1_e, cb2_e, cb3_e, ba_e
    local lcheck_e, lb1_e, lb2_e, lb3_e, lb4_e, lc1_e, lc2_e, lbamax_e, rmsqd_e
    if ne_estab
        # ne/regent.f LESTB BALMOD reads /TWIGCOM/ EBAU, last filled by THIS cycle's DGF (ne/dgf.f:109 BADIST, cycle-
        # start DBH) — not a post-growth recount. MEASURED (TREELIST A/B) NE 68474457010538 plant: WS HtG 5.605 live vs
        # 4.894 with the post-growth BAL.
        ebau_e = s.scratch.ne_ebau
        b3_e = sd[:dg_b3]; avh_e = ov_avh_pre                # post-growth overstory AVH (as CS/LS), not the stale plot.*
        # REGENT LESTB period: FNT = FINT−5 (regent.f:118-124; LSKIPH ⇒ no ht growth when FINT≤5).
        scale_e = per > 5 ? Float32(per - 5) / NE_REGENT_REGYR : 0f0   # FNT/REGYR
        rdiam_e = sd[:regent_min_diam]
        rnd_e = s.control.dg_stddev_bound >= 1f0        # DGSD random ±10%
    elseif cs_estab
        cb1_e = sd[:balmod_b1]; cb2_e = sd[:balmod_b2]; cb3_e = sd[:balmod_b3]
        avh_e = ov_avh_pre                             # POST-growth overstory (pre-seedling snapshot above) —
        ba_e = ov_ba_pre                               # NOT the stale plot.* (regent.f end-of-cycle regen timing)
        scale_e = per > 5 ? Float32(per - 5) / 10f0 : 0f0   # FNT/REGYR, REGYR=10
        rdiam_e = sd[:htdbh_db]                         # DIAM floor (= cs/regent.f DIAM == htdbh_db)
        rnd_e = s.control.dg_stddev_bound >= 1f0        # DGSD random ±10%
    elseif ls_estab
        # LS shares NE/CS's REGENT(LESTB) shape: ESSUBH gives a BASE height (5-yr) that this grows to the
        # cycle-end height via the LS NC-128 increment (MAPLS) + ls_balmod (ls/regent.f). BARE stand: BA≈0,
        # RMSQD≈0 ⇒ ls_balmod omega=b4/gm≈1 and AVH=0 ⇒ no competition suppression (live FVSls GMOD=1).
        lcheck_e = sd[:balmod_check]; lb1_e = sd[:balmod_b1]; lb2_e = sd[:balmod_b2]; lb3_e = sd[:balmod_b3]
        lb4_e = sd[:balmod_b4]; lc1_e = sd[:balmod_c1]; lc2_e = sd[:balmod_c2]; lbamax_e = sd[:balmod_bamax1]
        # ls/regent.f LESTB BALMOD(ISPC,D,BA,RMSQD,…) + RELHTA=HT/AVH read the POST-growth overstory BA/AVH (the same
        # snapshot as CS, not the stale cycle-start plot.*): MEASURED live FVSls 301218549489998 plant 2024 RN:
        # REGENT(LESTB) BA=131.574 (jl plot.basal_area 62.375 ⇒ GMOD 0.639 vs 0.505 ⇒ planted HT 12.59 vs 11.30).
        avh_e = ov_avh_pre; ba_e = ov_ba_pre; rmsqd_e = rmsqd_pre  # pre-establishment RMSQD (DENSE)
        scale_e = per > 5 ? Float32(per - 5) / 10f0 : 0f0   # FNT/REGYR, REGYR=10
        rdiam_e = sd[:htdbh_db]
        rnd_e = s.control.dg_stddev_bound >= 1f0
    end
    if oc_estab || op_estab
        # {oc,op}/regent.f LESTB: FNT=FINT−5 (FINT>5; LSKIPH ⇒ no growth when FINT≤5), SCALE=FNT/REGYR (REGYR=5).
        # BA/AVH = the post-growth overstory (pre-seedling snapshot, as NE/CS/LS); a new record has PCT(I)=0 (estab.f:647) ⇒ BAL=BA.
        avh_e = ov_avh_pre; ba_e = ov_ba_pre
        scale_e = per > 5 ? Float32(per - 5) / 5f0 : 0f0
    end
    # IE has its OWN esgent (ie_esgent!, run after this) which does the REGENT(LESTB) crown-dub in the
    # faithful ie/regent.f DO-13 STORAGE order for ALL new records (PLANT + AUTOES). Drawing it here too
    # (in SPESRT species order) would DOUBLE-consume the main stream for IE PLANT/NATURAL records and use
    # the wrong (eastern) order. So skip the crown-dub draw for IE — ie_esgent! is the sole IE crown-dub.
    # BM likewise: bm/regent.f LESTB draws the crown RAN (regent.f:257-264) and the height ZZRAN (:358-360)
    # INTERLEAVED per record on the main stream, so bm_esgent! owns the crown draw too.
    # EM likewise: em/regent.f LESTB draws each new record's crown in STORAGE order (DO 13) before its ZRANDs.
    # TT (tt/regent.f:302-316 DO 13, storage order, before the SMHTGF ZRANDs) and UT (ut/regent.f:230-241, inside
    # the species-major record loop, interleaved with ZZRAN) likewise draw the crown in their own esgent.
    _ie_own_esgent = s.variant isa InlandEmpire || s.variant isa BlueMountains || s.variant isa EasternMontana ||
                     s.variant isa Kootenai ||   # KT: kt/regent.f DO 13 (kt_esgent!)
                     s.variant isa EastCascades || s.variant isa Teton || s.variant isa Utah ||
                     s.variant isa WestCascades || s.variant isa CentralRockies ||   # CR: cr_esgent! (regent.f:247-261)
                     s.variant isa PacificNorthwest ||   # WC/PN: regent.f LESTB draws the crown (wc_esgent!)
                     s.variant isa SouthCentralOregon ||   # SO/WS/CA: regent.f LESTB crown inside the species loop;
                     s.variant isa WestSierra || s.variant isa CentralCalifornia ||   # NC: regent.f DO 13, storage order
                     s.variant isa Klamath ||               # (so_/ws_/ca_/nc_esgent!)
                     s.variant isa CentralIdaho ||          # CI: ci/regent.f DO 13 (storage order) in _ci_regent!(lestb)
                     s.variant isa Ontario ||               # ON: canada/on/regent.f LESTB crown in the species loop (on_esgent!)
                     s.variant isa BritishColumbia          # BC: canada/bc/regent.f DO 13 in bc_esgent!
    @inbounds for i in newidx
        _ie_own_esgent && continue
        ran_cr = 0f0
        while true
            ran_cr = bachlo(s.rng, 0f0, 1f0)
            -1f0 <= ran_cr <= 1f0 && break
        end
        pccf = (pccf_pre === nothing ? s.density.point_ccf : pccf_pre)[Int(t.plot_id[i])]   # PCCF(IPCCF), IPCCF=ITRE(I) (regent.f:160,178), gradd.f:192 DENSE
        cr = clamp(0.89722f0 - 0.0000461f0 * pccf + 0.07985f0 * ran_cr, 0.20f0, 0.90f0)
        icr0 = floor(Int32, cr * 100f0 + 0.5f0)
        t.crown_pct[i]   = icr0
        t.crown_ratio[i] = Float32(icr0)
        # {oc,op}/regent.f:215 IORG(I)=0 for every record REGENT(LESTB) grows (a new seedling is not a valid ORGANON tree); IORG is a
        # SLOT-indexed COMMON, so without this a new record inherits the slot's stale flag (a planted RC read IORG=1, CR2=0 ⇒ ICR 1).
        (oc_estab || op_estab) && i <= length(s.calib.op_iorg) && (s.calib.op_iorg[i] = Int32(0))
        if sn_estab && per > 5
            # sn/regent.f:105-113, 134 LESTB with FINT > 5: the new record grows for FNT = FINT-5 years (SCALE = FNT/REGYR), XWT = 0,
            # one height draw (:208-222), then the DBH step from the booked D = 0.1 (:236-277), DGBND, and strp/esgent.f:51-65.
            # MEASURED FVSsn_up, planted in a 10-year cycle: 13.7 ft of growth after the 20 ft of ESSUBH; none was given here.
            sp = Int(t.species[i]); h = t.height[i]; si = s.plot.sp_site_index[sp]
            bc = (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5])
            montane = !isempty(s.plot.eco_unit) && s.plot.eco_unit[1] == 'M'
            htmax_e = htcalc_htmax(bc, sp, si, montane)
            htgr = 0.1f0; incr = 0f0
            if htmax_e - h > 1f0
                rhcon = (s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0) ? s.control.regh_cor2[sp] : 1f0
                con = rhcon * fexp(s.calib.htg_cor_small[sp])
                incr = htcalc_incr(bc, sp, si, htcalc_age(bc, sp, si, h, montane), montane)
                htgr = max(incr * con * (Float32(per - 5) / 5f0) * active_multiplier(s.control, :regh, sp, Int(yr)), 0.1f0)
            end
            hs = hr = htgr
            if s.control.dg_stddev_bound >= 1f0
                rh = 0f0
                while true; rh = bachlo(s.rng, 0f0, 1f0); -1f0 <= rh <= 1f0 && break; end
                hr = htgr + rh * 0.1f0 * htgr; htgr = max(hr, 0.1f0)
            end
            (h + htgr) > s.control.sp_size_cap[sp, 4] && (htgr = max(s.control.sp_size_cap[sp, 4] - h, 0.1f0))
            hk = h + htgr; d0 = 0.1f0
            rt && east_rg_estab!(s, i, per, h, d0, 0f0, ov_ba_pre, ov_avh_pre, htmax_e - h <= 1f0, incr, 0f0, 0f0, 0f0, hs, hr, htgr, pccf)
            if hk <= 4.5f0
                dgk = 0f0; dbhk = d0 + 0.001f0 * hk
            else
                w = regent_wykoff_dk(regent_wykoff_ctx(s), sp, d0, h, hk)
                rt || w !== nothing || dbg_htdbh_dk(s, sp, h, hk)
                dbhk = w === nothing ? _htdbh_dbh(sd, sp, hk, ifor) : w[2]
                dbhk < sn_rdiam[sp] && (dbhk = sn_rdiam[sp])
                dbhk += 0.001f0 * hk; dgk = dbhk
                (dbhk + dgk) < sn_rdiam[sp] && (dgk = sn_rdiam[sp] - dbhk)
            end
            t.dbh[i] = dbhk
            t.diam_growth[i] = dg_bound(sn_dlo, sn_dhi, sp, dbhk, dgk, s.control.sp_size_cap)
            rt && rpt(s, _EA_9987, i, sp, h, htgr, hk, dbhk, t.diam_growth[i], t.diam_growth[i])
            esgent_finish!(t, i, htgr, _ES_HHTMAX[sp])
        elseif sn_estab
            # sn/regent.f LESTB DG: HK>4.5 ⇒ DG(K)=DBH(K) (the dubbed DBH, already booked), DIAM floor, DGBND (regent.f
            # :160-165,:186); HK≤4.5 ⇒ DG=0. Then strp/esgent.f:20-27: WK4<1 with HT≥4.5 ⇒ DG=DBH·(HT/HTEMP) = DBH (HTG=0,
            # LSKIPH). Only the reported DG and ESCPRS's COMPRS class variable 5 (comprs.f:186) read it before the next
            # DGDRIV overwrites it. MEASURED FVSsn_up TreeList (PLANT 1990 LP, 20 ft): ES records DG = DBH = 2.5609.
            rt && east_rg_estab!(s, i, per, t.height[i], 0.1f0, 0f0, ov_ba_pre, ov_avh_pre, false, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, pccf)
            rt && t.height[i] <= 4.5f0 && rpt(s, _EA_9987, i, Int(t.species[i]), t.height[i], 0f0, t.height[i], t.dbh[i], 0f0, 0f0)
            if t.height[i] > 4.5f0
                spx = Int(t.species[i]); dbh_e = t.dbh[i]; dg_e = dbh_e
                (dbh_e + dg_e) < sn_rdiam[spx] && (dg_e = sn_rdiam[spx] - dbh_e)
                dg_e = dg_bound(sn_dlo, sn_dhi, spx, dbh_e, dg_e, s.control.sp_size_cap)
                rt && rpt(s, _EA_9987, i, spx, t.height[i], 0f0, t.height[i], dbh_e, dg_e, dg_e)
                t.htimlt[i] < 1f0 && (dg_e = dbh_e)
                t.diam_growth[i] = dg_e
            end
        end
        if ne_estab || cs_estab || ls_estab                # REGENT(LESTB) (+ ESGENT) for the new record
            # {ne,cs,ls}/regent.f LESTB: CR dub (above), HTG over FNT=FINT−5 (LSKIPH ⇒ HTG=0 when FINT≤5, no draw),
            # SIZCAP(·,4) cap, HK=H+HTG; HK≤4.5 ⇒ DG=0, DBH=D+0.001·HK (:291-294), else DBH=HTDBH⁻¹(HK) floored to DIAM,
            # +0.001·HK, DG=DBH (:337-341); DGBND (:390). Then ESGENT (esgent.f:50-66): HTG·=WK4(=HTIMLT), HT+=HTG,
            # WK4<1 rescales DBH/DG, HT capped at HHTMAX. MEASURED live FVSls 301218549489998 (plant 2024): WK4=0.99998
            # ⇒ HtG 3.735136 = REGENT HTGR 3.735211·WK4; TreeList DG=DBH.
            sp = Int(t.species[i]); h = t.height[i]; si = s.plot.sp_site_index[sp]
            xrhgro = active_multiplier(s.control, :regh, sp, Int(yr))   # REGHMULT (regent.f HTGR·XRHGRO)
            hs = hr = ht1 = g0 = g1 = incr = 0f0; flat = false
            if per <= 5                                    # LSKIPH: HTG(K)=0 and GO TO 4 (no BALMOD, no RAN draw)
                htgr = 0f0
            else
                htmax_e = ne_estab ? ne_htcalc_htmax(sp, si) : cs_estab ? cs_htcalc_htmax(sp, si) : ls_htcalc_htmax(sp, si)
                if htmax_e - h <= 1f0                      # HTMAX−H ≤ 1 ⇒ HTGR=0.1
                    htgr = 0.1f0; flat = true
                else
                    # {ne,cs,ls}/regent.f:224-225 HTGR = HTCALC·CON·SCALE·HGADJ·XRHGRO (HGADJ ≡ 1), CON = RHCON·EXP(HCOR)
                    # (regent.f:147, the same CON as the cycle REGENT). CS used to drop CON — MEASURED FVScs_up 66696633010661
                    # PLANT 2012 SP: REGENT(LESTB) HTCALC 22.2402·0.5 ⇒ 12.2875 before GMOD (CON 1.105, HCOR 0.0998) vs jl 11.12.
                    rhcon = (s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0) ? s.control.regh_cor2[sp] : 1f0
                    con = rhcon * fexp(s.calib.htg_cor_small[sp])
                    incr = ne_estab ? ne_htcalc_incr(sp, si, ne_htcalc_age(sp, si, h)) :
                           cs_estab ? cs_htcalc_incr(sp, si, cs_htcalc_age(sp, si, h)) :
                                      ls_htcalc_incr(sp, si, ls_htcalc_age(sp, si, h))
                    htgr = incr * con * scale_e * xrhgro
                end
                gmod = if ne_estab
                    ne_balmod(b3_e[sp], ebau_e, t.dbh[i])
                elseif cs_estab
                    # regent.f:156 BAL=(1-PCT/100)·BA; a new seedling (D=0.1) is the smallest ⇒ PCT≈0 ⇒ BAL≈BA
                    cs_balmod(cb1_e[sp], cb2_e[sp], cb3_e[sp], ba_e, ba_e, t.dbh[i])
                else
                    ls_balmod(sp, t.dbh[i], ba_e, rmsqd_e, lcheck_e, lb1_e, lb2_e, lb3_e, lb4_e, lc1_e, lc2_e, lbamax_e)
                end
                relht = avh_e > 0f0 ? min(h / avh_e, 1f0) : 0f0
                g0 = gmod; g1 = 1f0 - (1f0 - gmod) * (1f0 - relht)
                ht1 = htgr * g1; htgr = max(ht1, 0.1f0); hs = hr = htgr
                if rnd_e
                    rh = 0f0
                    while true; rh = bachlo(s.rng, 0f0, 1f0); -1f0 <= rh <= 1f0 && break; end
                    hr = htgr + rh * 0.1f0 * htgr; htgr = max(hr, 0.1f0)
                end
                (h + htgr) > s.control.sp_size_cap[sp, 4] && (htgr = max(s.control.sp_size_cap[sp, 4] - h, 0.1f0))
            end
            hk = h + htgr
            rt && east_rg_estab!(s, i, per, h, t.dbh[i], 0f0, ov_ba_pre, ov_avh_pre, flat, incr, ht1, g0, g1, hs, hr, htgr, pccf; qmd = ls_estab ? rmsqd_e : 0f0)
            if hk <= 4.5f0
                dgk = 0f0; dbhk = t.dbh[i] + 0.001f0 * hk
            else
                # {cs,ls,ne}/regent.f LESTB: DBH(K)=DKK — the Wykoff DKK for a NOHTDREG-calibrated species (LHTDRG ∧ IABFLG≠1).
                w = regent_wykoff_dk(regent_wykoff_ctx(s), sp, t.dbh[i], h, hk)
                rt || w !== nothing || dbg_htdbh_dk(s, sp, h, hk)
                dbhk = w === nothing ? _htdbh_dbh(sd, sp, hk, ifor; isne = s.variant isa Northeast) : w[2]
                dbhk < rdiam_e[sp] && (dbhk = rdiam_e[sp])
                dbhk += 0.001f0 * hk; dgk = dbhk
            end
            t.dbh[i] = dbhk
            t.diam_growth[i] = dg_bound(nothing, nothing, sp, dbhk, dgk, s.control.sp_size_cap)
            rt && rpt(s, _EA_9987, i, sp, h, htgr, hk, dbhk, t.diam_growth[i], t.diam_growth[i])
            esgent_finish!(t, i, htgr, ne_estab ? _NE_ES_HHTMAX[sp] : cs_estab ? _CS_ES_HHTMAX[sp] : _LS_ES_HHTMAX[sp])
        elseif oc_estab || op_estab
            # {oc,op}/regent.f REGENT(LESTB) for a new record. FINT≤5: LSKIPH ⇒ DGR=HTG(K)=0 (regent.f:234-238, no SMHTGF/SMHGDG, no
            # draw with DGSD=0), HK=H. FINT>5 (FNT=FINT−5, SCALE=FNT/REGYR=FNT/5, XWT=0 for LESTB, no draw with DGSD<1):
            #   OC regent.f:200-243: HTGR=SMHTGF(CR=ICR/10, BA, BAL=BA (PCT=0), SI, RELHT=min(H/AVH,1.05))·CON·XRHGRO·SCALE;
            #   OP regent.f:263-298: SMHGDG(MODE=1: CR=ICR/100, PTBALT(I), PTBAA(ITRE), RELHT=min(H/AVHT,1.5), AVHT=(5·AVH+(FINT−5)·ATAVH)/FINT)
            #   → HTGR=(HG5·XRHGRO·SCALE·CON·WK4(I)); then HTG=max(HTGR,0.1), SIZCAP(·,4) (the new record's WK4 = HTIMLT).
            # The DBH step (OC regent.f:285-345, OP regent.f:325-406):
            #   HK≤4.5 (OC) / HK<4.5 (OP): DG=0, DBH=D+0.001·HK;
            #   OC HK>4.5: DBH=HTDBH⁻¹(HK) floored to DIAM, +0.001·HK, DG=DBH;
            #   OP HK≥4.5: DG=DGR5·SCALE·WK4, DBH=DG floored to DIAM(sp).
            # then DGBND, then ESGENT (esgent.f:20-34: HTG·=WK4; WK4<1 rescales DBH/DG).
            sp = Int(t.species[i]); h = t.height[i]; d = t.dbh[i]
            if rp
                pb = ptba_op[Int(t.plot_id[i])]; fi = Float32(per); fnt = per > 5 ? fi - 5f0 : fi
                wc_rg_tree!(s, i, i, sp, d, h, true, per <= 5, pb, pb, ov_avh_pre, (5f0 / fi) * ov_avh_pre + ((fi - 5f0) / fi) * s.plot.at_avg_ht, fi, fnt,
                            _rhcon(s, sp) * fexp(s.calib.htg_cor_small[sp]), t.htimlt[i], active_multiplier(s.control, :regh, sp, Int(yr)), active_multiplier(s.control, :regd, sp, Int(yr)),
                            0f0, 0f0, sp == 17 && per > 5 ? _rg_peek_zz(s) : 0f0, h; pct = 0f0)
            end
            if op_estab && sp == 17
                # op/regent.f redwood under LESTB (:247-262, :310-352): FINT>5 ⇒ HG5 from vwc/smhgdg.f's RW site curve (DGR5=0),
                # HTGR=(HG5+0.1·ZZRAN)·XRHGRO·SCALE·CON·WK4, XWT=0 (the RW double blend is then HTGR); FINT≤5 ⇒ LSKIPH, HTG=0.
                # HK≥4.5 ⇒ DK = HTDBH⁻¹(HK) (IFOR), DBH = max(DK, DIAM) + 0.001·HK, DG = DBH; HK<4.5 ⇒ DG=0, DBH=D+0.001·HK.
                # The same regent.f pieces as WC/PN (the non-LESTB RW path _op_rw_regent! uses them too). jl had sent RW through
                # the non-RW SMHGDG logistic + DBH=DG5·SCALE ⇒ a planted RW past 4.5 ft kept DBH=DIAM 0.2 (live 0.33-0.83).
                ifor_e = Int(s.plot.forest_idx); (ifor_e < 1 || ifor_e > 6) && (ifor_e = 1)
                wk4_e = t.htimlt[i]
                if per > 5
                    rhcon_e = (s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0) ? s.control.regh_cor2[sp] : 1f0
                    hg5_e, _ = wc_smhgdg(sp, h, d, 0f0, 0f0, 0f0, s.plot.sp_site_index[sp], 0f0)
                    htg_e, dbhk, dgk, _ = _wc_regent_slot(s.variant, s, sp, h, d, hg5_e, 0f0, 0f0,
                                                          rhcon_e * fexp(s.calib.htg_cor_small[sp]), wk4_e, scale_e, 1f0,
                                                          true, ifor_e, active_multiplier(s.control, :regh, sp, Int(yr)))
                else
                    htg_e, dbhk, dgk, _ = _wc_regent_dg(s.variant, s, sp, h, d, 0f0, 0f0, wk4_e, scale_e, 1f0, true, ifor_e)
                end
                t.dbh[i] = dbhk; t.diam_growth[i] = dgk
                rp && oc_rg_keep!(s, i, 0f0, h, 0f0, 0f0, htg_e, dgk, dbhk, false, true)
                esgent_finish!(t, i, htg_e, _OP_ES_HHTMAX[sp])
                continue
            end
            htg_e = 0f0; dg5_e = 0f0; cr_e = si_e = relht_e = htgrr = 0f0
            if per > 5
                si_e = s.plot.sp_site_index[sp]
                xrhgro = active_multiplier(s.control, :regh, sp, Int(yr))
                if oc_estab
                    cr_e = Float32(t.crown_pct[i]) / 10f0
                    relht_e = avh_e > 0f0 ? min(h / avh_e, 1.05f0) : 1f0
                    htgrr = oc_smhtgf(sp, d, h, cr_e, ba_e, ba_e, si_e, relht_e)
                    htg_e = ((htgrr * fexp(s.calib.htg_cor_small[sp])) * xrhgro) * scale_e
                else
                    finf = Float32(per)
                    avht_e = (5f0 / finf) * avh_e + ((finf - 5f0) / finf) * s.plot.at_avg_ht
                    pt_e = Int(t.plot_id[i])
                    ptba_e = (1 <= pt_e <= length(ptba_op)) ? ptba_op[pt_e] : 0f0
                    ptbal_e = ptba_e                      # estab.f:655 PTBALT(ITRN)=PTBAA(NNID): a new record's BAL is its point's whole BA
                    hg5, dg5_e = op_smhgdg(sp, h, d, Float32(t.crown_pct[i]) * 0.01f0, ptbal_e, ptba_e, avht_e, si_e)
                    htg_e = ((((hg5 * xrhgro) * scale_e) * fexp(s.calib.htg_cor_small[sp])) * t.htimlt[i])
                end
                htg_e < 0.1f0 && (htg_e = 0.1f0)
                if (h + htg_e) > s.control.sp_size_cap[sp, 4]
                    htg_e = s.control.sp_size_cap[sp, 4] - h
                    htg_e < 0.1f0 && (htg_e = 0.1f0)
                end
            end
            hk_e = h + htg_e
            if ro
                per > 5 && ca_smhtgf_trace!(s, sp, d, h, cr_e, ba_e, ba_e, si_e, relht_e, htgrr, false)
                ca_rg_tree!(s, i, i, sp, d, h, true, per <= 5, per > 5 ? htgrr : 0f0, fexp(s.calib.htg_cor_small[sp]), 0f0, active_multiplier(s.control, :regh, sp, Int(yr)),
                            active_multiplier(s.control, :regd, sp, Int(yr)), scale_e, 0f0, 0f0, 0f0, 0f0, oc_bratio(sp, d), htg_e)
            end
            if oc_estab
                if hk_e <= 4.5f0
                    dgk = 0f0; dbhk = d + 0.001f0 * hk_e
                else
                    dbhk = ht_calibrated(s, sp) ? calibrated_dk_dkk(s, sp, d, h, hk_e)[1] : oc_hd_diam(sp, hk_e)
                    dbhk < OC_REG_DIAM[sp] && (dbhk = OC_REG_DIAM[sp])
                    dbhk += 0.001f0 * hk_e; dgk = dbhk
                end
                if (dbhk + dgk) > s.control.sp_size_cap[sp, 1] && s.control.sp_size_cap[sp, 3] < 1.5f0   # oc/dgbnd.f
                    dgk = s.control.sp_size_cap[sp, 1] - dbhk
                    dgk < 0.01f0 && (dgk = 0.01f0)
                end
            else
                if hk_e < 4.5f0
                    dgk = 0f0; dbhk = d + 0.001f0 * hk_e
                else
                    dgk = (dg5_e * scale_e) * t.htimlt[i]; dbhk = dgk
                    dbhk < OP_REG_DIAM[sp] && (dbhk = OP_REG_DIAM[sp])
                end
                dgk = wc_dgbnd(sp, dbhk, dgk, s.control.sp_size_cap[sp, 1], s.control.sp_size_cap[sp, 3])
            end
            t.dbh[i] = dbhk; t.diam_growth[i] = dgk
            ro && (t.ht_growth[i] = htg_e; rw_end!(s, i))
            (ro || rp) && oc_rg_keep!(s, i, 0f0, h, 0f0, 0f0, htg_e, dgk, dbhk, false, true)
            esgent_finish!(t, i, htg_e, oc_estab ? _OC_ES_HHTMAX[sp] : _OP_ES_HHTMAX[sp])
        end
    end
    (rt || ro || rp) && rpt(s, _RG_9995, dbg_icyc(s))
    (ro || rp) && oc_rg_list!(s, s.calib.op_iorg)
    return nothing
end

# =============================================================================
# ESTAB site-prep activity bookkeeping (BURNPREP 491 / MECHPREP 493) — the IACT(,4) status that ECON's
# MECHCST/BURNCST reads (eccalc.f OPSTUS/OPGET3). Pure status bookkeeping: it never changes establishment.
# =============================================================================

"Resolved date of a scheduled activity (a date in 1..MAXCYC is a cycle number ⇒ IY(date), OPEXPN)."
_prep_date(s::StandState, a) = act_year(s, a.year)
# IPYEAR of a PLANT or NATURAL card (strp|estb/estab.f, OPGET), from which DELAY is counted: the card's date, also in a part of a split stand
# that finds the card a cycle early (then DELAY is the length of the cycle or more).
_plant_year(s::StandState, a) = act_card_date(s, Int(a.icflag), Int(act_year(s, a.year)), a.params)

# OPFIND(1,IACTK) in cycle `icyc`: the PENDING activities (IACT(,4)=0 ⇒ no est.tally_status entry) of code `code` that
# OPCYCL assigns to that cycle, in IOPSRT order (date, then input order). Returns their schedule indices.
function _esnutr_opfind(s::StandState, code::Int32, icyc::Integer)
    st = s.estab.tally_status
    v = Tuple{Int,Int}[]
    for (i, a) in enumerate(s.control.schedule)
        (a.icflag == code && !haskey(st, i)) || continue
        d = _prep_date(s, a)
        _ec_cycle_of(s, d) == icyc && push!(v, (d, i))
    end
    sort!(v)
    return Int[i for (_, i) in v]
end

"""
    esnutr_opts!(s)

ESNUTR's SPECMULT/HTADJ step (strp/esnutr.f:50-91 = estb/esnutr.f:60-104 = ak/esnutr.f:72-118): OPFIND the activities 95
(SPECMULT) and 442 (HTADJ) of this cycle, in IOPSRT order, and set XESMLT / HTADJ to PRMS(2) for J = IFIX(PRMS(1)): a group
(J < 0), every species (J = 0) or one species. The values persist (esinit.f:43-44 set 1.0 / 0.0 once per stand). Activity 440
(STOCKADJ, the same OPFIND) is applied by the IE-family and AK ESNUTRs, the only builds whose ESTAB reads STOADJ.
"""
function esnutr_opts!(s::StandState)
    icyc = Int(s.control.cycle) + 1
    op_done_all!(s, Int(current_cycle_year(s)), 95, 440, 442)
    est = s.estab
    for code in (Int32(95), Int32(442))
        tgt = code == Int32(95) ? est.spec_mult : est.ht_adj
        for i in _esnutr_opfind(s, code, icyc)
            a = s.control.schedule[i]
            j = unsafe_trunc(Int, a.params[1]); v = a.params[2]
            if j < 0
                g = -j
                (1 <= g <= length(s.control.sp_groups)) && for sp in s.control.sp_groups[g]; tgt[Int32(sp)] = v; end
            elseif j == 0
                for sp in 1:nspecies(s.variant); tgt[Int32(sp)] = v; end
            else
                tgt[Int32(j)] = v
            end
        end
    end
    return s
end

"The variants whose tallies ie_autoes_establish! or ak_establish! schedules (`estab.ntally`); the others go through estab_prep_esnutr!."
_own_esnutr(v) = v isa InlandEmpire || v isa EasternMontana || v isa Kootenai || v isa SoutheastAlaska || v isa CentralIdaho
const _ESN_STALE = "(/'REGENERATION MODEL CANNOT PREDICT REGENERATION TALLIES BEYOND 20 YEARS FROM DATE OF DISTURBANCE',/,'DISTURBANCE DATE=',I6,'  TALLY DATE=',I6,'  TALLY=',I3)"
"A message of ESNUTR on the main report. The tally decision is evaluated more than once in a cycle; FVS makes it once."
function _esn_msg(s, icyc::Integer, f::String, list...)
    rpt_on(s) || return
    e = _mrep(s).e; key = (Int(icyc), f)
    get(e, :esn_msg, nothing) == key && return
    e[:esn_msg] = key; rpt(s, f, list...)
    return
end
_esn_nostock(s, icyc, kdt) = _esn_msg(s, icyc, "(/'NOTE: NONE OF THE PLOTS ARE STOCKABLE.  STAND ID: ',A,'; YEAR=',I5)", rpad(first(strip(s.plot.stand_id), 26), 26), kdt)

"""
    esnutr_user_tally(s, icyc, kdt) -> (chosen, ntodo, ntally, idsdat, stale, lone)

The user-tally selection every ESNUTR build shares (estb/esnutr.f:163-252 = strp/esnutr.f:150-239 = ak/esnutr.f:174-
263), with KDT = IY(ICYC+1)−1:
  * OPFIND(1,428) — none ⇒ OPFIND(1,429): OPGET(NTODO) = the LAST one found; NTALLY = IACTK−427, IDSDAT = IFIX(PRMS(1))
    (the keyword's field 2; a cycle number ⇒ IY(IDSDAT)), LONE = .TRUE. A TALLYTWO becomes NTALLY = 1 when
    OPSTUS(428,IDSDAT,KDT,0,…) finds no TALLYONE dated in [IDSDAT, KDT] (KD > 0) or the last one's status IST ≤ IDSDAT
    (pending 0, deleted −1, or done no later than IDSDAT) (:200-212). OPSTUS walks every activity, done/deleted included.
  * else OPFIND(1,427): the one with the greatest PRMS(1) (strict >, first in IOPSRT order; ISQ = its position ⇒ NTODO)
    ⇒ IDSDAT, NTALLY = 1, LONE unchanged (.FALSE.).
  * KDT+1−IDSDAT > 20 ⇒ "CANNOT PREDICT…" GOTO 300 (`stale`): no ESTAB and no automatic rule this cycle; IDSDAT keeps
    the value just read (NTALLY too for a TALLYONE/TWO; a TALLY sets NTALLY only after the check).
`chosen` = the schedule index of the activity ESNUTR executes (0 ⇒ no user tally due ⇒ the automatic rules).
"""
function esnutr_user_tally(s::StandState, icyc::Integer, kdt::Integer)
    ctl = s.control; sched = ctl.schedule; st = s.estab.tally_status
    # esnutr.f:186/241 IF((IDSDAT.LT.1000).AND.(IDSDAT.GE.1)) IDSDAT=IY(IDSDAT), its own limit and also for the year of an event or a fire.
    # From 42 on that reads beyond IY, and in a run from year 0 IY(year) lies in the future (SQRT of a negative time): the year stands.
    ydate(d) = 1 <= d <= MAXCYC && (y = expn_year(ctl, d); y <= kdt || ctl.cycle_year[1] >= 1000) ? Int(y) : d
    f = _esnutr_opfind(s, Int32(428), icyc)
    isempty(f) && (f = _esnutr_opfind(s, Int32(429), icyc))
    if !isempty(f)
        chosen = f[end]; a = sched[chosen]
        ntally = Int(a.icflag) - 427
        idsdat = ydate(trunc(Int, a.params[1]))
        stale = kdt + 1 - idsdat > 20
        if !stale && ntally == 2                                   # OPSTUS(428,IDSDAT,KDT,ISQ=0,…): the last in IOPSRT order
            best = (typemin(Int), 0)
            for (j, b) in enumerate(sched)
                b.icflag == Int32(428) || continue
                d = _prep_date(s, b)
                (idsdat <= d <= kdt && (d, j) > best) && (best = (d, j))
            end
            ifind = best[2]
            (ifind == 0 || Int(get(st, ifind, Int32(0))) <= idsdat) && (ntally = 1)   # KD.GT.0 .OR. IST.LE.IDSDAT
            ntally == 1 && _esn_msg(s, icyc, "(/'TALLYTWO CHANGED TO TALLYONE. YEAR=',I4)", kdt)
        end
        stale && (s.estab.tally_stale = Int32(current_cycle_year(s)); _esn_msg(s, icyc, _ESN_STALE, idsdat, kdt, ntally))
        return (chosen = chosen, ntodo = length(f), ntally = ntally, idsdat = idsdat, stale = stale, lone = true)
    end
    f = _esnutr_opfind(s, Int32(427), icyc)
    best = -1; isq = 0
    for (k, i) in enumerate(f)
        d = trunc(Int, sched[i].params[1]); d > best && (best = d; isq = k)
    end
    isq == 0 && return (chosen = 0, ntodo = 0, ntally = 0, idsdat = 0, stale = false, lone = false)
    idsdat = ydate(best)
    kdt + 1 - idsdat > 20 && (s.estab.tally_stale = Int32(current_cycle_year(s)))
    kdt + 1 - idsdat > 20 && _esn_msg(s, icyc, _ESN_STALE, idsdat, kdt, Int(_own_esnutr(s.variant) ? s.estab.ntally : s.estab.prep_ntally))   # NTALLY as the last tally left it
    return (chosen = f[isq], ntodo = isq, ntally = 1, idsdat = idsdat, stale = kdt + 1 - idsdat > 20, lone = false)
end

"""
    esnutr_close_tallies!(s, icyc, chosen, kdt)

estb/esnutr.f:387 + :417-425 (strp :307/:337, ak :398/:428) — OPDONE(NTODO,KDT) of the executed user tally (`chosen`; 0 when the call was not a user tally,
was stale, or every plot is nonstockable), then OPFIND(3,IESTB) + OPDEL1: every other 427/428/429 still pending in this
cycle is deleted. Status kept in est.tally_status (index ⇒ KDT done / −1 deleted), which OPFIND/OPSTUS read.
"""
function esnutr_close_tallies!(s::StandState, icyc::Integer, chosen::Integer, kdt::Integer)
    st = s.estab.tally_status
    mark(i, y) = (a = s.control.schedule[i]; op_dated!(s, a.icflag, _prep_date(s, a), (a.params[1],), y))      # the report's copy
    chosen > 0 && (st[chosen] = Int32(kdt); mark(chosen, kdt))
    for code in (Int32(427), Int32(428), Int32(429)), i in _esnutr_opfind(s, code, icyc)
        st[i] = Int32(-1); mark(i, -1)
    end
    return
end

"""
    esnutr_tallies_next_cycle(s, icyc) -> Bool

estb/esnutr.f:313-323 (= ak/esnutr.f:324-334; strp has no LINGRW rule), the LINGRW ingrowth rule's first test: with IFINT ≤ 20, OPCSET(ICYC+1) +
OPFIND(3,IESTB,KEEP) — a TALLY/TALLYONE/TALLYTWO pending in the NEXT cycle ⇒ GOTO 400: no ingrowth ESTAB, and the
PLANT/NATURAL catch-all below it is skipped too.
"""
esnutr_tallies_next_cycle(s::StandState, icyc::Integer) =
    any(code -> !isempty(_esnutr_opfind(s, code, icyc + 1)), (Int32(427), Int32(428), Int32(429)))

"""
    esetpr_mark!(s, idsdat, kdt)

ESETPR (estb/esetpr.f = strp/esetpr.f, the ONE implementation for every ESTAB build): for BURNPREP then MECHPREP, walk
the PENDING activities (OPGET2: IACT(,4)=0) dated in [IDSDAT, KDT] in date order (IOPSRT; ties = input order); the LAST
one found is marked done in its own year (OPDON2(…,IDT,…,I)), every earlier one is deleted (OPDON2(…,−1,…)). Returns
ESETPR's outputs: ZBURN|ZMECH = that last activity's date (0 if none), PBURN|PMECH = its PRMS(1)/100, IALN(3|2) = 1.
The "no-parameter BURNPREP ⇒ METH=3, RETURN before MECHPREP" branch is inert: ESPRIN always stores the %-of-plots
parameter (OPNEW(…,1,ARRAY(2)), esprin.f:40). `mark = false`: the outputs only.
"""
function esetpr_mark!(s::StandState, idsdat::Integer, kdt::Integer; mark::Bool = true)
    st = s.estab.prep_status
    zm = 0f0; zb = 0f0; pm = 0f0; pb = 0f0; a2 = 0; a3 = 0
    for code in (Int32(491), Int32(493))
        pend = Tuple{Int,Int}[]
        for (i, a) in enumerate(s.control.schedule)
            a.icflag == code || continue
            haskey(st, i) && continue
            d = _prep_date(s, a)
            (idsdat <= d <= kdt) && push!(pend, (d, i))
        end
        isempty(pend) && continue
        sort!(pend)
        mark && for k in length(pend):-1:1                               # the last one first (esetpr.f:47-54)
            d, i = pend[k]
            st[i] = k == length(pend) ? Int32(d) : Int32(-1)
            op_dated!(s, code, d, (s.control.schedule[i].params[2],), k == length(pend) ? d : -1; don2 = true)
        end
        d, i = pend[end]; p = s.control.schedule[i].params[2] / 100f0     # PRMS(1)/100.
        code == Int32(491) ? (zb = Float32(d); pb = p; a3 = 1) : (zm = Float32(d); pm = p; a2 = 1)
    end
    return (zmech = zm, zburn = zb, pmech = pm, pburn = pb, ialn2 = a2, ialn3 = a3)
end

"""
    estab_plants_done!(s; ncan = 0)

The status ESTAB gives this cycle's PLANT and NATURAL requests, which ECON's PLANTCST asks for: done in the year of the card (strp/estab.f:683-690
= estb/estab.f:1480-1487 = ak/estab.f:2311-2318), deleted without trees or survival (strp/estab.f:284-290). `ncan`: the last requests of the list
that were cancelled instead (strp/estab.f:426-433).
"""
function estab_plants_done!(s::StandState; ncan::Int = 0)
    (s.econ === nothing || !s.econ.active) && return
    y1 = Int(current_cycle_year(s)); y2 = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1)); st = s.estab.prep_status
    due = Tuple{Int,Int}[]
    for (i, a) in enumerate(s.control.schedule)
        (a.icflag == Int32(430) || a.icflag == Int32(431)) || continue
        d = _prep_date(s, a); opcycl_hit(d, y1, y2, Int(s.control.cycle) + 1) || continue
        ncan == 0 && haskey(st, i) && continue
        (a.params[2] <= 0.001f0 || a.params[3] <= 0.001f0 || !_estab_species_ok(s, a)) ? (st[i] = Int32(-1)) : push!(due, (d, i))
    end
    sort!(due)
    for (k, (d, i)) in enumerate(due); st[i] = k > length(due) - ncan ? Int32(-1) : Int32(d); end
    return
end

"ESETPR's outputs for this cycle's ESTAB call (ESETPR_NONE when no NTALLY=1 ESTAB ran ESETPR this cycle)."
esetpr_current(s::StandState) =
    s.estab.esetpr_year == Int32(current_cycle_year(s)) ? s.estab.esetpr : ESETPR_NONE

"""
    estab_prep_cancel_cycle!(s)

estab.f `IF(NTALLY.GT.1) CALL OPFIND(2,MYACTS(3),NTODO) … OPDEL1`: a continuation / ingrowth tally deletes the
pending BURNPREP/MECHPREP activities due THIS cycle.
"""
function estab_prep_cancel_cycle!(s::StandState)
    y1 = Int(current_cycle_year(s)); y2 = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1))
    st = s.estab.prep_status
    for (i, a) in enumerate(s.control.schedule)
        (a.icflag == Int32(491) || a.icflag == Int32(493)) || continue
        haskey(st, i) && continue
        d = _prep_date(s, a)
        opcycl_hit(d, y1, y2, Int(s.control.cycle) + 1) && (st[i] = Int32(-1); op_dated!(s, a.icflag, d, (a.params[2],), -1))
    end
    return
end

"""
    estab_prep_tally!(s, ntally, idsdat, kdt)

The site-prep effect of one ESTAB call (estab.f): NTALLY>1 (continuation, or ESTB/AK ingrowth 99) cancels this
cycle's preps; NTALLY=1 runs ESETPR over [IDSDAT, KDT]. Idempotent per cycle (ESNUTR runs once per cycle in FVS).
"""
function estab_prep_tally!(s::StandState, ntally::Integer, idsdat::Integer, kdt::Integer)
    yr = Int32(current_cycle_year(s))
    yr in s.estab.prep_years_done && return
    push!(s.estab.prep_years_done, yr)
    if ntally > 1
        estab_prep_cancel_cycle!(s)
    elseif ntally == 1
        s.estab.esetpr = esetpr_mark!(s, idsdat, kdt); s.estab.esetpr_year = yr
    end
    return
end

"""
    estab_prep_esnutr!(s)

ESNUTR's ESTAB-call decision (strp/ls esnutr.f:145-290) for the variants whose establishment is not jl's IE/EM
AUTOES tally — replicated ONLY to drive the site-prep status (ESETPR / NTALLY>1 cancel). Per cycle, KDT=IY(ICYC+1)−1:
  1. a TALLYONE(428) — else TALLYTWO(429) — due this cycle (the last one, OPGET(NTODO)): NTALLY=IACTK−427,
     IDSDAT=PRMS(1), LONE=.TRUE.; >20 yr stale ⇒ canceled (no ESTAB); a TALLYTWO whose TALLYONE was not done after
     IDSDAT becomes NTALLY=1 (OPSTUS(428,IDSDAT,KDT,0,…));
  2. else a TALLY(427) due this cycle: the latest disturbance date PRMS(1) ⇒ IDSDAT, NTALLY=1 (stale ⇒ canceled);
  3. else the 20-yr continuation: NTALLY>0 ∧ KDT−IDSDAT≤19 ⇒ NTALLY+1;
  4. else a PLANT/NATURAL due this cycle: NTALLY=1 (STRP/LS) or 99 (ESTB CI/KT, AK), IDSDAT=IY(ICYC+1)−20.
Then ESTAB (site-prep effect) and `IF (LONE) NTALLY=0`; the chosen tally is OPDONE'd at KDT, the other tallies due
this cycle are deleted (esnutr.f:300-310). IDSDAT −9999 ⇒ IY(1)−20 (esnutr.f:100).
"""
function estab_prep_esnutr!(s::StandState)
    sched = s.control.schedule
    # TT/UT also take the tally number from here (est.cyc_ntally) to drive the strp ESTAB RNG (establish!).
    # Run for every strp/ls variant: est.cyc_ntally also tells establish! that ESTAB is called this cycle (its per-plot
    # room check, strp/estab.f:562-568, runs even when no PLANT/NATURAL is due). The site-prep/status side effects act on
    # 491/493/427-429 activities only, so a stand without them is unaffected.
    est = s.estab
    yr = Int32(current_cycle_year(s))
    yr in est.prep_years_done && return
    icyc = Int(s.control.cycle) + 1
    y2 = Int(cycle_year_at(s.control, icyc)); kdt = y2 - 1
    est.prep_idsdat == Int32(-99999) && (est.prep_idsdat = est.idsdat)
    est.prep_idsdat == Int32(-9999) && (est.prep_idsdat = Int32(Int(cycle_year_at(s.control, 0)) - 20))
    ut = esnutr_user_tally(s, icyc, kdt)
    ntally = 0; lone = ut.lone; chosen = 0
    if ut.chosen > 0
        est.prep_idsdat = Int32(ut.idsdat)
        ut.stale || (ntally = ut.ntally; chosen = ut.chosen)
    else
        if est.prep_ntally > 0 && kdt - Int(est.prep_idsdat) <= 19
            ntally = Int(est.prep_ntally) + 1
            esn_op_add!(s, kdt, (Int(est.prep_idsdat), ntally))      # strp/esnutr.f:254-262
        else
            y1 = Int(current_cycle_year(s))
            npnats = count(a -> (a.icflag == Int32(430) || a.icflag == Int32(431)) &&
                                (opexpn_due(s.control, Int(a.year), y1, y2, icyc)), sched)
            if npnats > 0
                estb_like = s.variant isa CentralIdaho || s.variant isa Kootenai || s.variant isa SoutheastAlaska
                ntally = estb_like ? 99 : 1
                est.prep_idsdat = Int32(y2 - 20)
            end
        end
    end
    (ntally > 0 && estab_ipinfo4(s)) && _esn_nostock(s, icyc, kdt)
    estab_ipinfo4(s) && (ntally = chosen = 0)           # strp/esnutr.f:296 GOTO 300: no ESTAB, the tally deleted, not done
    est.cyc_ntally = Int32(ntally); est.cyc_ntally_year = yr
    if ntally > 0
        est.prep_ntally = Int32(ntally)
        estab_prep_tally!(s, ntally, Int(est.prep_idsdat), kdt)
        lone && (est.prep_ntally = Int32(0))
    else
        push!(est.prep_years_done, yr)
    end
    esnutr_close_tallies!(s, icyc, chosen, kdt)       # strp/esnutr.f:307 OPDONE + :337-345 delete the rest
    return
end

"""
    esnutr_tally_ntodo(s) -> Int

ESNUTR's NTODO when it reaches the ESTAB call (estb/esnutr.f:163-252 = strp/esnutr.f = ak/esnutr.f): positive only when a
user tally activity is due THIS cycle (OPFIND(1,…), the cycle window [IY(ICYC), IY(ICYC+1)−1], cycle-number dates
mapped) and is not stale:
  * TALLYONE(428), else TALLYTWO(429): NTODO = the number found; IDSDAT = PRMS(1) of the LAST one (OPGET(NTODO)), a
    cycle number converted to IY(IDSDAT); KDT+1−IDSDAT > 20 ⇒ GOTO 300 (no ESTAB) ⇒ 0.
  * else TALLY(427): IDSDAT = the latest PRMS(1) (ISQ = its index); stale ⇒ 0; else NTODO = ISQ.
  * every other ESTAB call (AUTOTALLY OPADD, the ≤19-yr continuation, INGROW, the PLANT/NATURAL catch-all) runs with
    NTODO = 0 (esnutr.f:262).
All plots nonstockable (IPINFO ≥ 4, esplt2.f:198-201) ⇒ GOTO 300 (esnutr.f:376-381) ⇒ 0.
"""
function esnutr_tally_ntodo(s::StandState)::Int
    icyc = Int(s.control.cycle) + 1
    kdt = Int(cycle_year_at(s.control, icyc)) - 1                 # KDT = IY(ICYC+1)−1
    ut = esnutr_user_tally(s, icyc, kdt)
    (ut.chosen > 0 && !ut.stale) || return 0
    estab_ipinfo4(s) && return 0                                    # IPINFO ≥ 4 ⇒ GOTO 300
    return ut.ntodo
end

"""
    estab_dense_snap(s, order; ov = nothing) -> EstabDenseSnap

The tree list as the DENSE of gradd.f:192 saw it, in its IND1 `order`, for the establishment: kept ahead of ESCPRS, which merges records without a new DENSE
(esnutr.f:391), and of a change that the caller of the API makes at stop point 6 (swap_dense_trees!). `ov`: BA, AVH and RMSQD, if they are known.
"""
function estab_dense_snap(s::StandState, order::Vector{Int32}; ov = nothing)::EstabDenseSnap
    t = s.trees; n = t.n
    ebau = Float32[]
    s.variant isa Northeast && (ebau = zeros(Float32, 50); ne_badist!(ebau, s))
    ptba = Float32[]
    if s.variant isa Olympic
        pb0 = copy(s.density.point_ba); bal0 = copy(s.density.point_bal)
        point_basal_area!(s); ptba = copy(s.density.point_ba)
        copyto!(s.density.point_ba, pb0); copyto!(s.density.point_bal, bal0)
    end
    return EstabDenseSnap(order, t.dbh[1:n], t.tpa[1:n], t.plot_id[1:n], t.species[1:n],
                          ov === nothing ? stand_ba(s) : ov.ba, ov === nothing ? stand_top_height(s) : ov.avh,
                          ov === nothing ? stand_qmd(s) : ov.qmd, ebau, ptba)
end

"""
    esnutr_escprs!(s) -> Bool

esnutr.f:389-391 (estb :391, strp :311, ak :402), after the tally's OPDONE and just before CALL ESTAB:
`IF (ITRN.GT.MAXTRE*.7 .AND. NTODO.GT.0) CALL ESCPRS (NCLAS,DEBUG)` — "make sure there is room in the treelist to hold
new trees". MAXTRE*.7 is a REAL product (3000 ⇒ 2100.0, BC 4000 ⇒ 2800.0, ON 6000 ⇒ 4200.0) compared with ITRN
promoted to REAL; NCLAS = INT(REAL(MAXTRE)*0.4) (the esnutr.f PARAMETER: 1200 / 1600 / 2400). Fires only for a
user tally (NTODO > 0, esnutr_tally_ntodo). Returns whether it compressed.
"""
function esnutr_escprs!(s::StandState; ov = nothing)::Bool
    maxtre = variant_maxtre(s.variant)
    Float32(s.trees.n) > Float32(maxtre) * 0.7f0 || return false
    esnutr_tally_ntodo(s) > 0 || return false
    s.control.ev_x.api_trees === nothing &&
        (s.estab.dense_snap = estab_dense_snap(s, isempty(s.estab.dense_ind1) ? collect(_ind1_order(s)) : copy(s.estab.dense_ind1); ov = ov))
    escprs!(s, trunc(Int, Float32(maxtre) * 0.4f0); debug = dbg(s, "ESNUTR"))
    return true
end

"IE/EM with the AUTOES tally switched off: the PLANT/NATURAL catch-all ESTAB call is NTALLY=99 (estb esnutr.f:355)."
# A PLANT or NATURAL card can name all species (0) or a group (< 0), a PARMS expression any number. Live makes trees of that number and
# writes before and past the ends of its species arrays (IPLANT, TOTTPA …: strp/estab.f:438-691); FVSjl cancels the request.
_estab_species_ok(s::StandState, a)::Bool = isempty(a.params) || 1f0 <= a.params[1] < nspecies(s.variant) + 1

function estab_prep_npnats_estb!(s::StandState)
    any(a -> a.icflag == Int32(491) || a.icflag == Int32(493), s.control.schedule) || return
    icyc = Int(s.control.cycle) + 1
    y1 = Int(current_cycle_year(s)); y2 = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1))
    any(a -> (a.icflag == Int32(430) || a.icflag == Int32(431)) &&
             (opexpn_due(s.control, Int(a.year), y1, y2, icyc)), s.control.schedule) || return
    estab_prep_tally!(s, 99, y2 - 20, y2 - 1)
    return
end

# strp/esgent.f and estb/esgent.f DO 100 (after REGENT(.TRUE.,ITRNIN)) for one new record i whose REGENT height
# increment is `htg` (DBH/DG already set by REGENT): HTEMP=HT+HTG; HTG=HTG·WK4; HT=HT+HTG; when WK4<1 (a partial
# birth cycle) HT<4.5 ⇒ DBH=0.1+0.001·HT, DG=0, else DBH=DBH·(HT/HTEMP), DG=DBH·(HT/HTEMP) (the rescaled DBH, as
# written); HT capped at HHTMAX(sp). WK4 = HTIMLT (t.htimlt).
function esgent_finish!(t, i::Int, htg::Float32, hhtmax::Float32)
    h = t.height[i]
    wk4 = t.htimlt[i]
    htemp = h + htg
    htg = htg * wk4
    hn = h + htg
    if wk4 < 1f0
        if hn < 4.5f0
            t.dbh[i] = 0.1f0 + 0.001f0 * hn; t.diam_growth[i] = 0f0
        else
            t.dbh[i] = t.dbh[i] * (hn / htemp); t.diam_growth[i] = t.dbh[i] * (hn / htemp)
        end
    end
    t.ht_growth[i] = htg
    hn > hhtmax && (hn = hhtmax)
    t.height[i] = hn
    return nothing
end
