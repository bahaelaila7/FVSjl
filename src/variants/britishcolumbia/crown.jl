# =============================================================================
# crown.jl (britishcolumbia) — BC per-tree CCF + stand RELDEN (canada/bc/ccfcal.f). CHUNK 5 (CCF part).
#
# Standard western CCF (same form as KT): D≥10" → RD1(IC)+D·RD2(IC)+D²·RD3(IC); D<10" → RDA(IC)·D^RDB(IC);
# clamp ≥0.001; ×P (TPA). NI-derived RD arrays (11 IC classes) for sp1-10,14 (IC=sp for 1-10, IC=3=FD for 14).
# PN-derived (sp11-13,15) take the PN pnRD equations via INDCCF (BC_CCF_PN below, ccfcal.f:200-221). Crown width for
# FVS_TreeList is crown_width.jl (national cwcalc.f BCMAP; test/unit/test_bc_crwidth.jl).
# This CCF is the density SPINE: feeds RELDEN (dgf DGCCF term) + regent per-subcycle density (RDJ).
# =============================================================================

# NI-derived CCF coefficients, 11 IC classes (ccfcal.f:87-100).
const BC_CCF_RD1 = Float32[.03,.02,.11,.04,.03,.03,.01925,.03,.03,.03,.03]
const BC_CCF_RD2 = Float32[.0167,.0148,.0333,.0270,.0215,.0238,.01676,.0173,.0216,.0180,.0215]
const BC_CCF_RD3 = Float32[.00230,.00338,.00259,.00405,.00363,.00490,.00365,.00259,.00405,.00281,.00363]
const BC_CCF_RDA = Float32[0.009884,0.007244,0.017299,0.015248,0.011109,0.008915,0.009187,0.007875,0.011402,0.007813,0.011109]
const BC_CCF_RDB = Float32[1.6667,1.8182,1.5571,1.7333,1.7250,1.7800,1.7600,1.7360,1.7560,1.7680,1.7250]

"""IC species→coefficient-class map (ccfcal.f:162-171): sp1-10 → sp; sp14(OC) → 3(FD); the PN-derived species → 0."""
@inline function _bc_ccf_ic(sp::Integer)
    (1 <= sp <= 10) ? sp : (sp == 14 ? 3 : 0)
end

# ccfcal.f:200-221 — EP/AT/AC/OH (11-13, 15) take the PN CCF equations: IC = INDCCF(24) for EP/OH, INDCCF(26) for AT,
# INDCCF(27) for AC (INDCCF :139-143 ⇒ 17, 17, 18); pnRD1/2/3 entries 17 and 18 (:145-161).
const BC_CCF_PN = Dict(11 => (1.70887f-2, 2.13617f-2, 6.67579f-3), 15 => (1.70887f-2, 2.13617f-2, 6.67579f-3),
                       12 => (1.70887f-2, 2.13617f-2, 6.67579f-3), 13 => (4.50757f-4, 2.92090f-3, 4.73186f-3))

"""
    bc_tree_ccf(sp, d, p) -> per-tree CCF contribution (ccfcal.f MODE 1)

D in inches, P = trees/acre. NI equations for sp 1-10/14 (:175-183), PN equations for 11-13/15 (:213-220).
"""
@inline function bc_tree_ccf(sp::Integer, d::Real, p::Real)
    D = Float32(d)
    ic = _bc_ccf_ic(sp)
    if ic < 1
        haskey(BC_CCF_PN, Int(sp)) || return 0f0
        r1, r2, r3 = BC_CCF_PN[Int(sp)]
        ccf = D >= 1f0 ? r1 + r2 * D + r3 * fpow(D, 2.0f0) : D * (r1 + r2 + r3)   # ccfcal.f:215 pnRD3*D**2.0 (powf)
    else
        ccf = D >= 10f0 ? BC_CCF_RD1[ic] + D*BC_CCF_RD2[ic] + D*D*BC_CCF_RD3[ic] :
                          BC_CCF_RDA[ic] * fpow(D, BC_CCF_RDB[ic])          # ccfcal.f:179 RDA*(D**RDB) (powf)
    end
    ccf < 0.001f0 && (ccf = 0.001f0)
    return ccf * Float32(p)
end

# --- crown-RATIO update (canada/bc/crown.f, V3/CRNMD) — chunk 5b. Coeffs in crown_coefficients.jl. ---
"""
    crown_ratio_update!(s, ::BritishColumbia; fint, lstart, crown_sdi, ...)

BC V3 crown ratio (crown.f). Per-cycle CRNMD logistic PCR/DCR change: `XCRCON = CRCON(sp) +
CRLNCCF·log(RELDEN)`; `EXPPCR = CRNMD(...)`; backdated `EXPDCR` (D-DG/BARK, H-HTG, OLDPCT, OLDBA, RDM1);
`CHG = EXPPCR−EXPDCR` bounded ±1%/yr; `ICRI = ICR + CHG·100`; clamp [5,95]. Trees with backdated D<3in
keep their (regent-set) crown (GOTO 60). No CRMAX cap (BC source has it commented out). V2 (LV2ATV) stands go to
`bc_v2_crown_ratio_update!` (PARM exp form + the LSTART DUBSCR(LV2ATV) dub, test/unit/test_west_tail4.jl).
"""
function crown_ratio_update!(s::StandState, ::BritishColumbia; fint::Float32 = 10.0f0, lstart::Bool = false,
                             crown_sdi::Float32 = 0.0f0, kwargs...)
    p, t, c = s.plot, s.trees, s.calib
    zone, series = bc_stand_zone(s)
    if t.n == 0
        # canada/bc/crown.f:285 IF((ITRN.LE.0).AND.(IREC2.LT.MAXTP1)) GO TO 74: an all-dead inventory still dubs the dead
        # records' crowns (DO 79, V3 CRNMD form). V2 (LV2ATV) uses bc_v2_dead_crown_dub! (DUBSCR LVER form).
        if lstart && t.ndead > 0
            if bc_lv2atv(zone)
                bc_v2_dead_crown_dub!(s)
            else
                crcon, crhtdbh, crht, crdbh2, crbal, crlnccf, _ = bc_crcons!(s)
                bc_dead_crown_dub!(s, crcon, crhtdbh, crht, crdbh2, crbal, crlnccf)
            end
        end
        return s
    end
    bc_lv2atv(zone) && return bc_v2_crown_ratio_update!(s; fint = fint, lstart = lstart)
    crcon, crhtdbh, crht, crdbh2, crbal, crlnccf, crsd = bc_crcons!(s)
    ba = p.basal_area; relden = p.relative_density
    reldm1 = p.relative_density_prev; oba = p.old_ba; rdm1 = reldm1
    if reldm1 < 100f0; oba = ba; rdm1 = relden; end
    lnrd = flog(max(0.01f0, relden))
    ba_a = c.bark_a; ba_b = c.bark_b
    bc_lmhtdub = nothing
    dgsd = s.control.dg_sd
    # crown.f DO 70 ISPC / DO 60 I3 / I=IND1(I3): species-major IND1 — the order of the LSTART BACHLO draws below.
    cur_year = current_cycle_year(s)   # canada/bc/crown.f:312-336 CRNMULT block overwrites CRNMLT/DLOW/DHI per species
    @inbounds for i in (lstart ? species_major_order(s) : (1:t.n))
        # crown.f DO 60 has no PROB guard: a record whose PROB this cycle's mortality drove to 0 (still in ITRN until
        # TREDEL) gets its crown updated too — measured IE clim_iet (Climate kills every ES; FVS_TreeList 2070 PctCr).
        icr = Int(t.crown_pct[i])
        (lstart && icr > 0) && continue
        dbg_any(s) && dbg_crow!(s, i)
        icr < 0 && (t.crown_pct[i] = Int32(-icr); continue)
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        d <= 0f0 && continue
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, cur_year; lstart = lstart)
        inband = cdlow <= d < cdhi                             # canada/bc/crown.f:505,589 `.GE. DLOW .AND. .LT. DHI`
        if d * BC_INtoCM < 2f0                                 # crown.f:434 <2cm (V3) → statement 58
            lstart || continue                                 # crown.f:579 IF(.NOT.LSTART) GO TO 60
            # crown.f:580-587: XCRCON; BAL=(1-PCT/100)*BA; DUBSCR(V3) → CRNMD(…,YSD=0); CR∈[0.05,0.95]; ICRI=INT(CR*100+.5)
            xcd = crcon[sp] + crlnccf[sp] * lnrd
            bald = (1f0 - (t.crown_ratio[i] / 100f0)) * ba
            lmd = bc_lmhtdub === nothing ? (bc_lmhtdub = bc_ht_coefs(s)[3]) : bc_lmhtdub
            crd = bc_crnmd_sub2cm(xcd, crhtdbh[sp], crht[sp], crdbh2[sp], crbal[sp], s.calib.ht_dbh_aa[sp], lmd[sp], bald)
            crd < 0.05f0 && (crd = 0.05f0); crd > 0.95f0 && (crd = 0.95f0)   # dubscr.f bounds
            icrd = trunc(Int, crd * 100.0f0 + 0.5f0)
            dbg_any(s) && dbg_crown_dub!(s, i, crd)
            inband && (icrd = trunc(Int, Float32(icrd) * cmult))           # crown.f:589-590 CRNMLT on the dubbed value
            icrd > 95 && (icrd = 95); (icrd < 5 && cmult == 1f0) && (icrd = 5)   # crown.f:596-597
            t.crown_pct[i] = Int32(icrd)
            continue
        end
        bark = bc_bratio(sp)                                   # crown.f:422 BRATIO(ISPC,D,H) = canada/bc/bratio.f BARK1
        (!lstart && (d - t.diam_growth[i]/bark) < 3f0) && continue   # backdated D<3in: keep regent crown (GOTO 60)
        pp = t.crown_ratio[i]; pp < 0.01f0 && (pp = 0.01f0)
        balf = (1f0 - pp/100f0) * ba
        xcrcon = crcon[sp] + crlnccf[sp] * lnrd
        exppcr = bc_crnmd(xcrcon, crhtdbh[sp], crht[sp], crdbh2[sp], crbal[sp], d, h, balf)
        expdcr = 0f0
        if !lstart
            db = d - t.diam_growth[i]/bark; db <= 0f0 && (db = d)
            hb = h - t.ht_growth[i]; hb <= 0f0 && (hb = h)
            # crown.f:469-470 OLDPCT fallback: ≤0, or >PCT in a cycle that removed trees (ONTREM(7)>0)
            pb = t.old_crown_pct[i]
            (pb <= 0f0 || (pb > t.crown_ratio[i] && s.control.total_removal > 0f0)) && (pb = t.crown_ratio[i])
            # crown.f:471 P=OLDPCT(I) is NOT floored (only the current P=PCT(I) is, crown.f:442). MEASURED FVSbc_up V2
            # KAM-MSdk/01 LW record with 2030 PCT 0.0039: ICR 46 live vs 45 with a 0.01 floor.
            balb = (1f0 - pb/100f0) * p.old_ba               # crown.f:472 BAL uses OLDBA itself, not the RDM1<100 OBA fallback
            # V3 backdated CR reuses XCRCON (crown.f:486) — DCRCON is the V2-only branch; density term not re-backdated.
            expdcr = bc_crnmd(xcrcon, crhtdbh[sp], crht[sp], crdbh2[sp], crbal[sp], db, hb, balb)
        end
        dbg_any(s) && dbg_crown_exp!(s, i, icr, exppcr, expdcr, bark, lstart)
        chg = exppcr - expdcr
        if !lstart || icr > 0
            pdifpy = chg / Float32(icr) / fint * 100f0
            pdifpy > 0.01f0  && (chg = Float32(icr) * 0.01f0 * fint / 100f0)
            pdifpy < -0.01f0 && (chg = Float32(icr) * (-0.01f0) * fint / 100f0)
        end
        icri = trunc(Int, Float32(icr) + (inband ? cmult*chg*100f0 : chg*100f0) + 0.50005f0)   # crown.f:505-509 CRNMULT band
        # canada/bc/crown.f:510-512: at LSTART (with DGSD ≥ 1) the dubbed ratio gets a random error,
        # ICRI = INT(BACHLO(XCR=ICRI, CRSD(ISPC), RANN)). MEASURED FVSbc_dbfix SkyRanch-Control: CRATET draws 207 RANN
        # numbers before the calibration DGDRIV (61 ≥2-cm records with no CrRatio); jl drew none ⇒ every later draw shifted.
        (lstart && dgsd >= 1f0) && (icri = trunc(Int, bachlo(s.rng, Float32(icri), crsd[sp])))
        # canada/bc/crown.f:564 statement 55 — top-killed inventory records re-expressed on the normal
        # height. The sub-2cm records `continue` above, so only this (PCR) path reaches the bounds.
        dbg_any(s) && dbg_crown_cut!(s, i, icri, lstart)
        lstart && (icri = topkill_icri(t, i, icri))
        icri > 95 && (icri = 95)
        (icri < 5 && cmult == 1f0) && (icri = 5)                     # crown.f:597 (CRNMLT==1 lower bound)
        t.crown_pct[i] = Int32(icri)
    end
    lstart && bc_dead_crown_dub!(s, crcon, crhtdbh, crht, crdbh2, crbal, crlnccf)
    return s
end

# canada/bc/crown.f:606-628 `DO 79 I=IREC2,MAXTRE`: cycle-0 dead records with no crown. P = the record's PCT from cratet's
# backdating DENSE (dense.f:244), BAL = (1-P/100)*OLDBA and XCRCON = CRCON + CRLNCCF*LOG(MAX(0.01,RELDM1)) with the
# OLDBA/RELDM1 that DENSE leaves (dense.f:259-264, the FINTH/FINT interpolation), then V3 DUBSCR = CRNMD(..., YSD=0)
# (bc/dubscr.f:60) bounded [0.05,0.95], ICRI = INT(CR*100+.5), the top-kill restatement and [10,95] (dub_dead_crowns!).
function bc_dead_crown_dub!(s::StandState, crcon, crhtdbh, crht, crdbh2, crbal, crlnccf)
    t = s.trees; c = s.calib
    t.ndead > 0 || return s
    # Without LBKDEN (IDG 2/3) DENSE leaves OLDBA at grinit.f:243's 0 and sets RELDM1 = RELDEN (dense.f: IF(LSTART) RELDM1=RELDEN).
    oldba = c.cratet_oldba; reldm1 = c.cratet_reldm1
    lnr = flog(max(0.01f0, reldm1))
    lmd = nothing
    dub_dead_crowns!(s) do i
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        k = i - t.n
        pp = k <= length(c.cratet_dead_pct) ? c.cratet_dead_pct[k] : t.crown_ratio[i]
        bal = (1f0 - (pp / 100f0)) * oldba
        xc = crcon[sp] + crlnccf[sp] * lnr
        cr = if d * BC_INtoCM < 2f0
            lmd === nothing && (lmd = bc_ht_coefs(s)[3])
            bc_crnmd_sub2cm(xc, crhtdbh[sp], crht[sp], crdbh2[sp], crbal[sp], c.ht_dbh_aa[sp], lmd[sp], bal)
        else
            bc_crnmd(xc, crhtdbh[sp], crht[sp], crdbh2[sp], crbal[sp], d, h, bal)
        end
        cr < 0.05f0 && (cr = 0.05f0); cr > 0.95f0 && (cr = 0.95f0)
        icri_round(cr)
    end
    return s
end

# --- V2 (LV2ATV) crown ratio (crown.f LV2ATV branches) — exp-form logistic, PARM(sp,14) + CRHAB. ---
# XCRCON = CRCON + PARM1·BA + PARM2·BA² + PARM3·ln(BA) + PARM4·RELDEN + PARM5·RELDEN² + PARM6·ln(RELDEN);
# PCR = XCRCON + PARM7·D + PARM8·D² + PARM9·ln(D) + PARM10·H + PARM11·H² + PARM12·ln(H) + PARM13·P + PARM14·ln(P);
# EXPPCR = exp(PCR); backdated DCR uses OBA/RDM1/X1/X2 + backdated D/H/OLDPCT. CRCON = CRHAB(MAPHAB(ITYPE,sp),sp)
# (habitat intercept; ITYPE=4 grinit default). Small-tree bypass D<3in. Post-EXPPCR (chg bound ±1%/yr, ICRI
# [5,95]) is shared with V3. Coeffs = crown.f DATA PARM(MAXSP,14) + CRHAB(14,MAXSP), extracted col-major.
const BC_CR_PARM = ([  # [sp][1..14]
    Float32[0.0,0.0,-0.34566,0.0,0.0,0.0,0.03882,-0.0007,0.0,0.0,0.0,-0.21217,0.00301,0.0],
    Float32[-0.00204,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.30066,0.0,0.0,-0.59302,0.0,0.19558],
    Float32[0.0,0.0,0.0,0.0,0.0,-0.15334,0.0,0.0,0.3384,0.0,0.0,-0.59685,0.0,0.16488],
    Float32[-0.00183,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.24293,0.0,0.0,-0.25601,0.0,0.0726],
    Float32[0.0,-1.902f-6,0.0,0.0,0.0,0.0,0.03027,-0.00055,0.0,0.0,0.0,-0.25776,0.0,0.06887],
    Float32[0.0,0.0,0.17479,-0.00183,0.0,0.0,-0.0056,0.0,0.0,0.0,0.0,0.0,0.0,0.1105],
    Float32[0.0,0.0,0.0,0.0,0.0,-0.18555,0.0,0.0,0.53172,-0.02989,0.00011,0.0,0.0042,0.0],
    Float32[-0.00203,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.29699,0.0,0.0,-0.38334,0.0,0.09918],
    Float32[-0.0019,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.23372,0.0,0.0,-0.28433,0.001903,0.0],
    Float32[-0.002165,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.26558,0.0,0.0,-0.31555,0.0,0.16072],
    Float32[-0.00264,0.0,0.0,0.0,5.116f-6,0.0,0.0,0.0,0.0,0.0,0.0,-0.25138,0.0,0.0514],
    Float32[-0.00264,0.0,0.0,0.0,5.116f-6,0.0,0.0,0.0,0.0,0.0,0.0,-0.25138,0.0,0.0514],
    Float32[-0.00264,0.0,0.0,0.0,5.116f-6,0.0,0.0,0.0,0.0,0.0,0.0,-0.25138,0.0,0.0514],
    Float32[0.0,0.0,0.0,0.0,0.0,-0.15334,0.0,0.0,0.3384,0.0,0.0,-0.59685,0.0,0.16488],
    Float32[-0.00264,0.0,0.0,0.0,5.116f-6,0.0,0.0,0.0,0.0,0.0,0.0,-0.25138,0.0,0.0514],
]...,)
# crown.f has its OWN MAPHAB(30,MAXSP) (DISTINCT from dgf.f's) — ICRHAB=MAPHAB(ITYPE,sp). ITYPE=4 (grinit
# default; CRHAB14 instrument: sp14→ICRHAB=2→CRHAB(2,14)=0.7271). One row per species, ITYPE 1:30.
const BC_CROWN_MAPHAB = (
    Int[2,2,2,2,2,2,2,2,2,2,2,2,3,4,4,4,5,5,5,6,6,1,6,1,7,1,6,6,6,6],
    Int[2,2,2,2,2,2,2,3,2,4,4,5,6,7,7,7,8,8,4,1,10,9,10,1,11,1,1,1,1,2],
    Int[2,2,2,4,4,4,6,7,4,8,8,5,9,10,10,10,11,11,8,1,12,12,13,1,3,1,3,1,1,1],
    Int[2,2,2,2,2,2,2,2,2,1,1,2,3,4,4,4,5,5,6,1,7,7,7,1,8,1,7,1,1,1],
    Int[1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1],
    Int[1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,2,2,1,1,1,1,1,1,1,1,1,1,1],
    Int[2,2,2,2,2,2,4,5,5,2,2,6,7,8,8,8,9,9,10,11,11,12,11,1,13,1,14,3,3,11],
    Int[2,2,2,2,2,2,2,3,2,1,1,2,4,5,5,5,6,6,7,8,8,9,8,10,11,1,1,12,12,8],
    Int[2,2,2,2,2,2,2,2,2,2,2,2,2,3,4,4,4,4,5,6,6,7,6,1,8,1,9,10,10,6],
    Int[2,2,4,1,1,1,5,6,1,1,1,8,7,9,9,9,3,3,3,1,1,1,1,1,1,1,1,1,1,1],
    Int[1,1,1,1,1,1,1,1,1,1,1,1,2,2,2,2,3,3,4,1,1,1,5,1,6,1,1,1,1,1],
    Int[1,1,1,1,1,1,1,1,1,1,1,1,2,2,2,2,3,3,4,1,1,1,5,1,6,1,1,1,1,1],
    Int[1,1,1,1,1,1,1,1,1,1,1,1,2,2,2,2,3,3,4,1,1,1,5,1,6,1,1,1,1,1],
    Int[2,2,2,2,2,2,2,3,2,4,4,5,6,7,7,7,8,8,4,1,10,9,10,1,11,1,1,1,1,2],
    Int[1,1,1,1,1,1,1,1,1,1,1,1,2,2,2,2,3,3,4,1,1,1,5,1,6,1,1,1,1,1])   # [sp][ITYPE] (crown.f DATA MAPHAB(30,MAXSP))
const BC_CR_CRHAB = ([  # [sp][1..14 habitat]
    Float32[0.8884,0.7309,0.9347,0.9888,0.9945,1.1126,1.0263,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
    Float32[0.06533,0.03441,0.2307,0.1661,-0.1253,-0.05018,0.11005,0.08113,0.1782,0.03919,0.2107,0.0,0.0,0.0],
    Float32[0.8643,0.7271,0.984,0.8127,0.8874,0.7055,0.7708,0.7849,0.8038,0.8742,0.8232,0.8415,0.9759,0.0],
    Float32[-0.2304,-0.5421,-0.4343,-0.3759,-0.4129,-0.4879,-0.2674,-0.1941,0.0,0.0,0.0,0.0,0.0,0.0],
    Float32[-0.2413,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
    Float32[-1.6053,-1.7128,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
    Float32[-0.3785,-0.4142,-0.3985,-0.2987,-0.381,-0.4087,-0.3577,-0.2994,-0.2486,-0.2863,-0.1968,-0.4931,-0.2676,-0.5625],
    Float32[0.05351,-0.05031,0.1075,-0.1872,0.01729,0.03667,0.01885,0.09102,0.1371,0.08368,0.123,-0.02365,0.0,0.0],
    Float32[0.09453,-0.0774,0.07113,0.2039,0.06176,0.1513,0.09086,0.158,0.09229,0.01551,0.0,0.0,0.0,0.0],
    Float32[-0.9436,-0.8654,-0.8849,-0.9067,-0.8783,-1.0103,-1.0268,-1.005,-1.0301,0.0,0.0,0.0,0.0,0.0],
    Float32[0.4649,0.3211,0.197,0.2295,0.3383,0.345,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
    Float32[0.4649,0.3211,0.197,0.2295,0.3383,0.345,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
    Float32[0.4649,0.3211,0.197,0.2295,0.3383,0.345,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
    Float32[0.8643,0.7271,0.984,0.8127,0.8874,0.7055,0.7708,0.7849,0.8038,0.8742,0.8232,0.8415,0.9759,0.0],
    Float32[0.4649,0.3211,0.197,0.2295,0.3383,0.345,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0],
]...,)

# canada/bc/dubscr.f DUBSCR(LVER=.TRUE.) — the V2 crown dub: CR = BCR0+BCR1·D+BCR2·H+BCR3·BAX with a bounded RANN error
# (|FCR| ≤ SD=CRSDX, redrawn otherwise, only when DGSD ≥ 1), CR = 1/(1+EXP(CR+FCR)) ∈ [0.05, 0.95]. XC and BAL are unused.
const BC_V2_DUB_BCR0 = Float32[-0.44316,-0.83965,-0.89122,-0.62646,-0.49548, 0.11847, -0.32466,-0.92007,-0.89014,-0.17561, 0.11847, 0.11847, 0.11847,-0.89122, 0.11847]
const BC_V2_DUB_BCR1 = Float32[-0.48446,-0.16106,-0.18082,-0.06141, 0.00012,-0.39305, -0.20108,-0.22454,-0.18026,-0.33847,-0.39305,-0.39305, -0.39305,-0.18082,-0.39305]
const BC_V2_DUB_BCR2 = Float32[0.05825, 0.04161, 0.05186, 0.02360, 0.00362, 0.02783, 0.04219, 0.03248, 0.02233, 0.05699, 0.02783, 0.02783, 0.02783, 0.05186, 0.02783]
const BC_V2_DUB_BCR3 = Float32[0.00513, 0.00602, 0.00454, 0.00505, 0.00456, 0.00626, 0.00436, 0.00620, 0.00614, 0.00692, 0.00626, 0.00626, 0.00626, 0.00454, 0.00626]
const BC_V2_DUB_CRSDX = Float32[0.9476, 0.7396, 0.8706, 0.9203, 0.9450, 0.8012, 0.7707, 0.9721, 0.8871, 0.8866, 0.8012, 0.8012, 0.8012, 0.8706, 0.8012]
function bc_v2_dubscr(s::StandState, sp::Int, d::Float32, h::Float32, bax::Float32)::Float32
    cr = BC_V2_DUB_BCR0[sp] + BC_V2_DUB_BCR1[sp]*d + BC_V2_DUB_BCR2[sp]*h + BC_V2_DUB_BCR3[sp]*bax
    sd = BC_V2_DUB_CRSDX[sp]
    fcr = 0f0
    while true
        fcr = 0f0
        s.control.dg_sd >= 1f0 && (fcr = bachlo(s.rng, 0f0, sd))
        abs(fcr) > sd || break
    end
    abs(cr + fcr) >= 86f0 && (cr = 86f0)
    cr = 1f0 / (1f0 + fexp(cr + fcr))
    cr < 0.05f0 && (cr = 0.05f0); cr > 0.95f0 && (cr = 0.95f0)
    return cr
end

# canada/bc/crown.f:606-628 DO 79 for the V2 stand: dead cycle-0 records with no crown, DUBSCR(LV2ATV) with the stand BA.
function bc_v2_dead_crown_dub!(s::StandState)
    t = s.trees; ba = s.plot.basal_area
    t.ndead > 0 || return s
    dub_dead_crowns!(s) do i
        icri_round(bc_v2_dubscr(s, Int(t.species[i]), t.dbh[i], t.height[i], ba))
    end
    return s
end

"""BC V2 crown ratio (crown.f LV2ATV) — PARM exp-form PCR/DCR. CRCON=CRHAB(MAPHAB(4,sp),sp); D<3in bypass."""
function bc_v2_crown_ratio_update!(s::StandState; fint::Float32 = 10.0f0, lstart::Bool = false)
    p, t = s.plot, s.trees
    t.n == 0 && return s
    ba = p.basal_area; relden = p.relative_density
    reldm1 = p.relative_density_prev; oba = p.old_ba; rdm1 = reldm1
    if reldm1 < 100f0; oba = ba; rdm1 = relden; end          # crown.f:344-348 (no density impact if RDM1<100)
    lnba = flog(ba); lnrd = flog(relden)
    x1 = oba > 0f0 ? flog(oba) : 0f0; x2 = rdm1 > 0f0 ? flog(rdm1) : 0f0
    ba_a = s.calib.bark_a; ba_b = s.calib.bark_b
    it = bc_v2_bec!(s).bc_itype                                # BECSET's ITYPE (crown.f:652 MAPHAB(ITYPE,I))
    dgsd = s.control.dg_sd
    # crown.f:580 (label 58, LSTART only) re-assigns the species-loop XCRCON = CRCON(ISPC) + CRLNCCF(ISPC)*LOG(MAX(0.01,RELDEN))
    # before its DUBSCR call, and XCRCON is NOT recomputed until the next DO 70 species: every later large tree of that
    # species in IND1 order gets PCR from that V3-form value. CRLNCCF (/CRCOEFFS/) is set only by the V3 CRCONS branch
    # (crown.f:687/717), so on a V2 stand it is 0, or what the last V3 stand of the run left (`bc_crlnccf_left`), and XCRCON becomes
    # CRCON plus that term — the PARM(1..6) density terms drop.
    # MEASURED (FVSbc_dbfix CROWN debug, V2 MSxk/01 FD stand): XCRCON 0.095 printed, then after the first D<3 DUBSCR
    # EXPPCR 1.221 = EXP(CRCON + tree terms) ⇒ ICRI 95.
    xc_reset_sp = 0; crl = s.control.bc_crlnccf
    cur_year = current_cycle_year(s)   # canada/bc/crown.f:312-336 CRNMULT block overwrites CRNMLT/DLOW/DHI per species
    @inbounds for i in (lstart ? species_major_order(s) : (1:t.n))   # crown.f DO 70 ISPC / DO 60 I3: IND1 order at LSTART (the RANN draws)
        # crown.f DO 60 has no PROB guard: a record whose PROB this cycle's mortality drove to 0 (still in ITRN until
        # TREDEL) gets its crown updated too — measured IE clim_iet (Climate kills every ES; FVS_TreeList 2070 PctCr).
        icr = Int(t.crown_pct[i])
        (lstart && icr > 0) && continue
        dbg_any(s) && dbg_crow!(s, i)
        icr < 0 && (t.crown_pct[i] = Int32(-icr); continue)
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        d <= 0f0 && continue
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, cur_year; lstart = lstart)
        inband = cdlow <= d < cdhi                             # canada/bc/crown.f:505,589 `.GE. DLOW .AND. .LT. DHI`
        if d < 3f0                                            # V2 small-tree: label 58 (crown.f:432)
            lstart || continue                                # crown.f:579 IF(.NOT.LSTART) GO TO 60
            crd = bc_v2_dubscr(s, sp, d, h, ba); icrd = trunc(Int, crd * 100f0 + 0.5f0)   # crown.f:580-585 DUBSCR(LV2ATV,…,BA,…); ICRI=INT(CR*100+.5)
            dbg_any(s) && dbg_crown_dub!(s, i, crd)
            inband && (icrd = trunc(Int, Float32(icrd) * cmult))               # crown.f:589-590
            icrd > 95 && (icrd = 95); (icrd < 5 && cmult == 1f0) && (icrd = 5) # crown.f:596-597
            t.crown_pct[i] = Int32(icrd)
            xc_reset_sp = sp
            continue
        end
        bark = bc_bratio(sp)                                   # crown.f:422 BRATIO(ISPC,D,H) = canada/bc/bratio.f BARK1
        (!lstart && (d - t.diam_growth[i]/bark) < 3f0) && continue   # backdated D<3in → keep (crown.f:440)
        prm = BC_CR_PARM[sp]
        crcon = BC_CR_CRHAB[sp][BC_CROWN_MAPHAB[sp][it]]     # crown's own MAPHAB(ITYPE,sp) (crown.f:652), NOT dgf's
        xcrcon = xc_reset_sp == sp ? (isempty(crl) ? crcon : crcon + crl[sp] * flog(max(0.01f0, relden))) :   # crown.f:580 overwrite, see above
                 crcon + prm[1]*ba + prm[2]*ba*ba + prm[3]*lnba +
                 prm[4]*relden + prm[5]*relden*relden + prm[6]*lnrd
        pp = t.crown_ratio[i]; pp < 0.01f0 && (pp = 0.01f0)
        pcr = xcrcon + prm[7]*d + prm[8]*d*d + prm[9]*flog(d) + prm[10]*h + prm[11]*h*h +
              prm[12]*flog(h) + prm[13]*pp + prm[14]*flog(pp)
        exppcr = fexp(pcr)
        expdcr = 0f0
        if !lstart
            dcrcon = crcon + prm[1]*oba + prm[2]*oba*oba + prm[3]*x1 +
                     prm[4]*rdm1 + prm[5]*rdm1*rdm1 + prm[6]*x2
            db = d - t.diam_growth[i]/bark; db <= 0f0 && (db = d)
            hb = h - t.ht_growth[i]; hb <= 0f0 && (hb = h)
            pb = t.old_crown_pct[i]                                          # crown.f:469-470 (see above)
            (pb <= 0f0 || (pb > t.crown_ratio[i] && s.control.total_removal > 0f0)) && (pb = t.crown_ratio[i])
            # (no 0.01 floor on the backdated P — crown.f:471; see the V3 branch above)
            dcr = dcrcon + prm[7]*db + prm[8]*db*db + prm[9]*flog(db) + prm[10]*hb + prm[11]*hb*hb +
                  prm[12]*flog(hb) + prm[13]*pb + prm[14]*flog(pb)
            expdcr = fexp(dcr)
        end
        dbg_any(s) && dbg_crown_exp!(s, i, icr, exppcr, expdcr, bark, lstart)
        chg = exppcr - expdcr
        if !lstart || icr > 0
            pdifpy = chg / Float32(icr) / fint * 100f0
            pdifpy > 0.01f0  && (chg = Float32(icr) * 0.01f0 * fint / 100f0)
            pdifpy < -0.01f0 && (chg = Float32(icr) * (-0.01f0) * fint / 100f0)
        end
        icri = trunc(Int, Float32(icr) + (inband ? cmult*chg*100f0 : chg*100f0) + 0.50005f0)   # crown.f:505-509 CRNMULT band
        # crown.f:510-512 (V2 too): at LSTART with DGSD ≥ 1 the dubbed ratio gets a random error, ICRI = INT(BACHLO(XCR=ICRI, CRSD, RANN)); V2's CRSD = 6.35
        (lstart && dgsd >= 1f0) && (icri = trunc(Int, bachlo(s.rng, Float32(icri), 6.35f0)))
        dbg_any(s) && dbg_crown_cut!(s, i, icri, lstart)
        lstart && (icri = topkill_icri(t, i, icri))           # statement 55 — top-killed inventory records re-expressed on the normal height
        icri > 95 && (icri = 95)
        (icri < 5 && cmult == 1f0) && (icri = 5)                     # crown.f:597
        t.crown_pct[i] = Int32(icri)
    end
    lstart && bc_v2_dead_crown_dub!(s)                        # crown.f:606-628 DO 79
    return s
end
