# =============================================================================
# cr_dve_vol.jl — CR volume, DVE method (NVEL volume/NVEL/r3d2hv.f, "R3 D2H").
#
# Volume from D2H = DBHOB²·HTTOT via per-(region+species) polynomials. Two families:
#   TIMBER (093,113, 300-122, 301-015, 301-202): ENTIRE (total cuft), GCUFT6 (to 6″),
#     GCUFT4 (to 4″), TWVOL (4-6″ topwood), INTBDFT/SCBDFT (board feet).
#   WOODLAND (060,106,800,999): DRC/D2HA-based, GCUFT4 only (no board), FCLASS branch.
# Returns VOL[1..15] (r3d2hv.f:505-546 fill): VOL1=ENTIRE, VOL4=GCUFT6(UNT1)|GCUFT4(UNT3),
# VOL7=TWVOL, VOL10=INTBDFT, VOL2=SCBDFT. `unt` = 1 for prod "01" (sawtimber), 3 for "02".
# CR uses only the 9 eq ids above (no HANN_PP — CR takes 300DVEW122, not 301/302).
#
# Math: **int→x*x/x^3, **frac→fpow, D^-n→1/D^n (openlibm ok — polynomial, no RNG).
# =============================================================================

@inline _k3h(k, h, dp) = (k * k * k * Float32(h)) / dp    # (k³·HTTOT)/DBHOB^p, p folded into dp arg

"CR DVE per-tree volume (r3d2hv.f). `d`=DBHOB, `h`=HTTOT, `drc`=root-collar dia (0⇒use d), `fclass`=1 single/else
multistem, `unt`=1|3 (prod 01|02). Returns a 15-vec; caller reads [1]/[4]/[7]/[10] like the Clark path."
function cr_dve_vol(voleq::AbstractString, d::Float32, h::Float32; unt::Int = 1,
                    drc::Float32 = 0.0f0, fclass::Int = 0, httfll::Float32 = 0.0f0, ht1prd::Float32 = 0.0f0)
    vol = zeros(Float32, 15)
    (d < 1.0f0 && drc < 1.0f0) && return vol
    reg = voleq[1:3]; spc = voleq[8:10]
    d2h = d * d * h
    if reg[1] == '2'                                           # R2OLDV (nvel_dve.jl); a '01' call's VOL(4)/(7) split is not kept
        v = nvel_r2oldv(voleq, d, h, 0f0; fclass = fclass, drc = drc)
        vol[1] = v.v1; vol[2] = v.v2; vol[4] = v.v4; vol[10] = v.v10
        return vol
    end
    entire = 0.0f0; gcuft6 = 0.0f0; gcuft4 = 0.0f0; twvol = 0.0f0
    intbdft = 0.0f0; scbdft = 0.0f0; um4 = 0.0f0; um6 = 0.0f0
    # gfortran integer powers: DBHOB**2 = D*D (so C*DBHOB**2 = C·(D·D), not (C·D)·D), DBHOB**(-1) = 1/D,
    # DBHOB**(-2) = 1/(D·D), DBHOB**(-3) = 1/(D·(D·D)) — not products of 1/D. MEASURED FVScr_up r3d2hv.f 301DVEW202
    # GCUFT4 (grinit CR stand 2000: LP D 8.160954/24.000002 MCuFt 1 ULP).
    d1 = 1.0f0 / d; d2inv = 1.0f0 / (d * d); d3inv = 1.0f0 / (d * (d * d)); d15 = fpow(d, 1.5f0)

    if spc == "093"                                            # Engelmann spruce, etc.
        entire = 0.225466f0 + 0.002170f0 * d2h
        um6 = -0.2664752f0 + 0.006129f0 * ((6f0^3 * h) / d15) + 0.007431f0 * (d * d)
        gcuft6 = max(entire - um6, 0f0)
        intbdft = gcuft6 * (5.987363f0 - 9.847918f0 * d1 - (-300.812808f0) * d2inv - 2855.342454f0 * d3inv)
        scbdft = intbdft * (0.878454f0 - 15.998458f0 * d2inv)
        um4 = -0.2664752f0 + 0.006129f0 * ((4f0^3 * h) / d15) + 0.007431f0 * (d * d)
        gcuft4 = entire - um4; twvol = um6 - um4
    elseif spc == "113"                                        # SW white/bristlecone/limber/foxtail pine
        entire = 0.160889f0 + 0.002032f0 * d2h
        um6 = -0.213005f0 + 0.004912f0 * ((6f0^3 * h) / d15) + 0.006061f0 * (d * d)
        gcuft6 = max(entire - um6, 0f0)
        intbdft = gcuft6 * (6.691967f0 - 7.520114f0 * d1 - 216.348366f0 * d2inv)
        scbdft = intbdft * (1.006086f0 - 2.384660f0 * d1)
        um4 = -0.213005f0 + 0.004912f0 * ((4f0^3 * h) / d15) + 0.006061f0 * (d * d)
        gcuft4 = entire - um4; twvol = um6 - um4
    elseif spc == "122" && reg == "300"                        # ponderosa pine (R3 self-contained)
        if d2h <= 31629.91964f0
            scbdft = -1.786f0 + 0.00098814f0 * d2h
        else
            htf = httfll <= 0f0 ? 25.0f0 : httfll
            scbdft = -52.897f0 + 0.12826f0 * htf + 0.0017678f0 * d2h + 879120.0f0 / d2h
        end
        scbdft *= 10.0f0
        gcuft6 = d2h <= 33590.92207f0 ? (-1.7751f0 + 0.0018897f0 * d2h) : (-13.542f0 + 0.00224f0 * d2h)
        entire = 0.081072f0 + 0.001984f0 * d2h
        um4 = -0.125349f0 + 0.003604f0 * ((4f0^3 * h) / d15) + 0.005406f0 * (d * d)
        gcuft4 = entire - um4
        um6 = -0.125349f0 + 0.003604f0 * ((6f0^3 * h) / d15) + 0.005406f0 * (d * d)
        twvol = um6 - um4
        # NOTE: 122+300 leaves INTBDFT=0 (r3d2hv fills VOL(10)=INTBDFT=0; board = SCBDFT only)
    elseif spc == "015" && reg == "301"                        # white fir (R3-01)
        entire = 0.210904f0 + 0.001840f0 * d2h
        um6 = -0.182700f0 + 0.001248f0 * ((6f0^3 * h) / d) + 0.006245f0 * (d * d)       # NOTE: /D (^1.0), not /D^1.5
        gcuft6 = max(entire - um6, 0f0)
        intbdft = gcuft6 * (6.246875f0 - 7.019940f0 * d1 - 201.958728f0 * d2inv)
        scbdft = intbdft * (1.0f0 - 1.888144f0 * d1 - 8.851449f0 * d2inv)
        um4 = -0.182700f0 + 0.001248f0 * ((4f0^3 * h) / d) + 0.006245f0 * (d * d)
        gcuft4 = entire - um4; twvol = um6 - um4
    elseif spc == "202" && reg == "301"                        # Douglas-fir (R3-01)
        entire = 0.438374f0 + 0.001756f0 * d2h
        um6 = -0.083149f0 + 0.001219f0 * ((6f0^3 * h) / d) + 0.005417f0 * (d * d)       # /D (^1.0)
        gcuft6 = max(entire - um6, 0f0)
        intbdft = gcuft6 * (6.587353f0 - 0.892716f0 * d1 - 243.514909f0 * d2inv)
        scbdft = intbdft * (1.000897f0 - 4.100072f0 * fpow(d, -1.177748f0))
        um4 = -0.083149f0 + 0.001219f0 * ((4f0^3 * h) / d) + 0.005417f0 * (d * d)
        gcuft4 = entire - um4; twvol = um6 - um4
        scbdft *= 0.932f0
    elseif spc == "202" && reg == "302"                        # Douglas-fir (R3-02)
        entire = 0.341133f0 + 0.001918f0 * d2h
        um6 = -0.187631f0 + 0.006719f0 * ((6f0^3 * h) / d15) + 0.005364f0 * (d * d)
        gcuft6 = max(entire - um6, 0f0)
        intbdft = gcuft6 * (6.597174f0 - 0.894047f0 * d1 - 243.877967f0 * d2inv)
        scbdft = intbdft * (0.870260f0 - 19.495942f0 * d2inv)
        um4 = -0.187631f0 + 0.006719f0 * ((4f0^3 * h) / d15) + 0.005364f0 * (d * d)
        gcuft4 = entire - um4; twvol = um6 - um4
    elseif spc == "015" && reg == "302"                        # white fir (R3-02)
        entire = 0.157777f0 + 0.002009f0 * d2h
        um6 = -0.187563f0 + 0.006326f0 * ((6f0^3 * h) / d15) + 0.006041f0 * (d * d)
        gcuft6 = max(entire - um6, 0f0)
        intbdft = gcuft6 * (5.736445f0 - 1.720934f0 * d1 - 74.573790f0 * d2inv)
        scbdft = intbdft * (1.017248f0 - 1.870568f0 * d1 - 8.514451f0 * d2inv)
        um4 = -0.187563f0 + 0.006326f0 * ((4f0^3 * h) / d15) + 0.006041f0 * (d * d)
        gcuft4 = entire - um4; twvol = um6 - um4
    elseif spc == "746"                                        # aspen
        entire = 0.0327f0 + 0.002311f0 * d2h
        um6 = -0.236432f0 + 0.005802f0 * ((6f0^3 * h) / d15) + 0.006080f0 * (d * d)
        gcuft6 = max(entire - um6, 0f0)
        intbdft = gcuft6 * (6.688085f0 - (-1.276851f0 * d1) - (-4.504804f0 * d2inv) - 1423.985244f0 * d3inv)
        scbdft = intbdft * (0.887891f0 - 17.19374f0 * d2inv)
        um4 = -0.236432f0 + 0.005802f0 * ((4f0^3 * h) / d15) + 0.006080f0 * (d * d)
        gcuft4 = entire - um4; twvol = um6 - um4
    elseif spc == "122" && (reg == "301" || reg == "302")      # HANN_PP, TOPD 4.0 (r3d2hv.f:575-710)
        h < 4.5f0 && return vol                                # ERRFLAG 4
        if d < 21f0 && reg == "301"                            # blackjack, 301HAB0122
            entire = 0.0810724804f0 + 0.00198351037f0 * d2h
            um6 = -0.125349396f0 + 0.00360421889f0 * ((6f0^3 * h) / d15) + 0.00540634204f0 * (d * d)
            um4 = -0.125349396f0 + 0.00360421889f0 * ((fpowi(4f0, 3) * h) / d15) + 0.00540634204f0 * (d * d)
            gcuft6 = max(entire - um6, 0f0)
            intbdft = gcuft6 * (6.84751736f0 - 7.69491322f0 * d1 - 221.377226f0 * d2inv)
            scbdft = intbdft * (0.96579222f0 - 0.40579028f0 * d1 - 16.93678414f0 * d2inv)
        elseif d < 21f0                                        # 302HAB0122
            entire = 0.0483082948f0 + 0.00204968419f0 * d2h
            um6 = -0.133967845f0 + 0.00650174839f0 * ((6f0^3 * h) / d15) + 0.00490223789f0 * (d * d)
            um4 = -0.133967845f0 + 0.00650174839f0 * ((4f0^3 * h) / d15) + 0.00490223789f0 * (d * d)
            gcuft6 = max(entire - um6, 0f0)
            intbdft = gcuft6 * (7.58122078f0 - 8.51941410f0 * d1 - 245.097535f0 * d2inv)
            scbdft = intbdft * (0.993986685f0 - 1.463486622f0 * d1 - 12.40584877f0 * d2inv)
        else                                                   # old growth, 300HAB1122
            entire = 0.237204154f0 + 0.00221122919f0 * d2h
            um6 = 0.0185465259f0 + 0.000788175798f0 * ((6f0^3 * h) / d) + 0.00505513624f0 * (d * d)
            um4 = 0.0185465259f0 + 0.000788175798f0 * ((4f0^3 * h) / d) + 0.00505513624f0 * (d * d)
            gcuft6 = max(entire - um6, 0f0)
            intbdft = gcuft6 * (7.10051404f0 - 7.97921881f0 * d1 - 229.556497f0 * d2inv)
            scbdft = intbdft * (0.982101210f0 - 0.926027395f0 * d1 - 14.49443523f0 * d2inv)
        end
        gcuft4 = entire - um4; twvol = um6 - um4
    elseif spc == "310" || spc == "314"                        # maple: (a + b·D2H**0.3333 + c·single-stem)**3
        if d > 3f0 || drc > 3f0
            drc > 0f0 && (d2h = drc * drc * h)
            b = -0.29013f0 + 0.126114f0 * fpow(d2h, 0.3333f0) + 0.14489f0 * (fclass != 1 ? 0f0 : 1f0)
            gcuft4 = b * b * b
        end
        entire = gcuft4
        unt == 1 && (gcuft6 = gcuft4)
    elseif spc == "060" || spc == "106" || spc == "800" || spc == "999"   # WOODLAND (VOLEQU(2:3)="00" ⇒ INT-391)
        # r3d2hv.f:320-328/365/428-435/455-461 write the square term as (C*D2HA*D2HA) = (C·D2HA)·D2HA — not C·D2HA²
        # (MEASURED FVScr_clean 742164474290487 300DVEW060 OJ TCuFt 1-ULP, mixed sign, 40 cells).
        if d > 3.0f0 || drc > 3.0f0
            drc > 0f0 && (d2h = drc * drc * h)
            d2ha = d2h / 1000.0f0
            y(a, b, c) = a + b * d2ha + (c * d2ha) * d2ha
            z(a, b, c) = a + b * d2ha + c / d2ha
            g2 = SubString(reg, 2, 3); lo = d2ha <= 5f0
            if spc == "060" && g2 == "01"
                gcuft4 = lo ? y(-0.05f0, 2.48f0, 0.057f0) : z(4.24f0, 2.48f0, -14.29f0)
            elseif spc == "060" && g2 == "02"
                gcuft4 = fclass != 1 ? (lo ? y(-0.169f0, 1.9246f0, 0.053f0) : z(3.805f0, 1.9246f0, -13.249f0)) :
                                       (lo ? y(-0.002f0, 1.7385f0, 0.181f0) : z(13.572f0, 1.7385f0, -45.246f0))
            elseif spc == "106" && g2 == "01"
                gcuft4 = lo ? y(-0.07f0, 2.51f0, 0.098f0) : z(7.29f0, 2.51f0, -24.53f0)
            elseif spc == "106" && g2 == "02"
                gcuft4 = lo ? y(-0.073f0, 2.1608f0, 0.0804f0) : z(5.961f0, 2.1608f0, -20.112f0)
            elseif spc == "800" && g2 == "01"
                gcuft4 = fclass != 1 ? (lo ? y(-0.181f0, 2.1917f0, 0.0208f0) : z(-1.742f0, 2.1917f0, 5.205f0)) :
                                       (lo ? y(-0.02f0, 2.1896f0, 0.127f0) : z(9.502f0, 2.1896f0, -31.74f0))
            elseif spc == "060"
                bp = 6.0f0
                gcuft4 = fclass != 1 ?
                    (d2ha <= bp ? -0.129f0 + 2.0255f0 * d2ha + (0.1011f0 * d2ha) * d2ha : 10.786f0 + 2.0255f0 * d2ha - 43.663f0 / d2ha) :
                    (d2ha <= bp ? -0.032f0 + 2.1076f0 * d2ha + (0.1454f0 * d2ha) * d2ha : 15.675f0 + 2.1076f0 * d2ha - 62.827f0 / d2ha)
            elseif spc == "106"                                # no FCLASS branch, bp=3
                gcuft4 = d2ha <= 3.0f0 ? -0.060f0 + 2.5139f0 * d2ha + (0.1466f0 * d2ha) * d2ha :
                                          3.898f0 + 2.5139f0 * d2ha - 7.917f0 / d2ha
            elseif spc == "800"
                bp = 4.0f0
                gcuft4 = fclass != 1 ?
                    (d2ha <= bp ? -0.028f0 + 1.9545f0 * d2ha + (0.1400f0 * d2ha) * d2ha : 6.691f0 + 1.9545f0 * d2ha - 17.918f0 / d2ha) :
                    (d2ha <= bp ? -0.068f0 + 2.4048f0 * d2ha + (0.1383f0 * d2ha) * d2ha : 6.571f0 + 2.4048f0 * d2ha - 17.704f0 / d2ha)
            else                                               # 999 (mesquite/default), bp=2
                gcuft4 = fclass != 1 ?
                    (d2ha <= 2.0f0 ? 0.020f0 + 1.8972f0 * d2ha + (0.5756f0 * d2ha) * d2ha : 6.927f0 + 1.8972f0 * d2ha - 9.210f0 / d2ha) :
                    (d2ha <= 2.0f0 ? -0.043f0 + 2.3378f0 * d2ha + (0.8024f0 * d2ha) * d2ha : 9.586f0 + 2.3378f0 * d2ha - 12.839f0 / d2ha)
            end
        else
            gcuft4 = spc == "800" ? 0.1f0 : 0.0f0              # 800 floors to 0.1 (FIA match), others 0
        end
        entire = gcuft4
        unt == 1 && (gcuft6 = gcuft4)
    else                                                       # Smalian fallback (r3d2hv.f:495)
        gcuft4 = (d * d * 0.005454f0 + 16.0f0 * 0.005454f0) / 2.0f0 * ht1prd
        entire = gcuft4
        unt == 1 && (gcuft6 = gcuft4)
    end

    d < 9.0f0 && (scbdft = 0f0; intbdft = 0f0)                 # r3d2hv.f:508 DBH<9 ⇒ no board
    vol[1] = entire
    if unt == 1
        vol[2] = scbdft; vol[10] = intbdft; vol[4] = gcuft6; vol[7] = twvol
    elseif unt == 3
        vol[4] = gcuft4; vol[6] = vol[4] / 79.0f0
    end
    vol[15] = um4
    @inbounds for k in (1, 2, 4, 6, 7, 10, 15)
        vol[k] < 0f0 && (vol[k] = 0f0)
    end
    # dvest.f:142-147 (upstream NVEL: VOL(1)/VOL(4) no longer rounded, 2025/05/07) — VOL(2)=ANINT(VOL(2)),
    # VOL(6)/VOL(9) to 0.001, VOL(10)=ANINT(VOL(10)). MEASURED FVScr_up cr_ctl (forest 303, LP 301DVEW202): live
    # per-tree BdFt 14/37/72/122 vs jl 14.21/36.88/72.04/121.72 ⇒ stand BdFt 11856 vs 11854 (2000), 15661 vs 15663.
    vol[2]  = round(vol[2], RoundNearestTiesAway)
    vol[6]  = round(vol[6] * 1000f0, RoundNearestTiesAway) / 1000f0
    vol[9]  = round(vol[9] * 1000f0, RoundNearestTiesAway) / 1000f0
    vol[10] = round(vol[10], RoundNearestTiesAway)
    return vol
end

# compute_volumes_cr! — CR per-tree volume (vols.f → NATCRS method dispatch). Dispatches each species' eq id
# (VEQNNC method chars 4:6, or "NVB" prefix) to the ported NVEL method, then applies the fvsvol.f return
# mapping (fvsvol.f:510-529): TCF=TVOL(1)≥0; MCF=TVOL(4)+TVOL(7) gated D≥DBHMIN; SCF=TVOL(4) ONLY for
# region 8/9/FIA-NVB (so 0 for CR region 2/3); BF gated D≥BFMIND. Merch specs are the CR sitset defaults
# (cr/sitset.f:520-555, by IMODTY): DBHMIN/TOPD/STUMP. DVE/NVB/FW2 all ported (cr_dve_vol/cr_nvb_vol/cr_fw2_vol);
# woodland FCLASS=0 (FIA multi-stem) fixed. Residuals: FW2 ~1.5% precision + size-dependent NVB/DVE taper on a few
# conifer stands (partly entangled with the dense self-thinning/DGSCOR tail); board-foot for NVB still partial.
# --- Behre form-class taper (base/behprm.f, base/behre.f) — used ONLY by CFTOPK for broken-top trees ---
"BEHPRM (behprm.f): Behre hyperbolic-taper params from the tree's form factor. Returns (AHAT,BHAT,LCONE)."
@inline function _behprm(vmax::Float32, d::Float32, h::Float32, bark::Float32)
    bhat = vmax / (0.00545415f0 * d * d * bark * bark * h)
    bhat > 0.95f0 && (bhat = 0.95f0)
    ahat = 0.44277f0 - 0.99167f0 / bhat - 1.43237f0 * flog(bhat) +
           1.68581f0 * sqrt(bhat) - 0.13611f0 * bhat * bhat
    lcone = false
    if abs(ahat) < 0.05f0
        lcone = true
        ahat = ahat < 0f0 ? -0.05f0 : 0.05f0
    end
    bhat = 1f0 - ahat
    bhat < 0.0001f0 && (bhat = 0.0001f0)
    return ahat, bhat, lcone
end

"BEHRE (behre.f): Behre-profile cubic volume between relative heights L1 and L2 (AHAT/BHAT from BEHPRM)."
@inline function _behre(l1::Float32, l2::Float32, ahat::Float32, bhat::Float32)::Float32
    alb1 = ahat * l1 + bhat
    alb2 = ahat * l2 + bhat
    return alb2 - alb1 - 2f0 * bhat * (flog(alb2) - flog(alb1)) - bhat * bhat / alb2 + bhat * bhat / alb1
end

"""
    cr_cftopk(tcf, mcf, d, h, vmax, bark, itht, stmp, topd) -> (tcf, mcf)

CFTOPK (base/cftopk.f): reduce the FULL-height cubic volumes of a BROKEN-TOP tree to the standing broken
stem, using the Behre form-class taper. `h` = NORMHT (full predicted height), `itht` = break height ×100
(t.trunc), `vmax` = the full cubic (the un-reduced TCF). SCF omitted (CR region 2/3 → SCF=0).
"""
function cr_cftopk(tcf::Float32, mcf::Float32, d::Float32, h::Float32, vmax::Float32,
                   bark::Float32, itht::Int, stmp::Float32, topd::Float32)
    ahat, bhat, lcone = _behprm(vmax, d, h, bark)
    # next to no volume (UT juniper of 1.1 in, 2 ft: 9E-11): BHAT = 1 - AHAT is rounded and FVS divides by zero
    (tcf > 0f0 && ahat + bhat <= 0f0) && return (0f0, 0f0)
    htrunc = Float32(itht) / 100f0
    pht = 1f0 - htrunc / h; pht < 0f0 && (pht = 0f0)
    dtrunc = pht / (ahat * pht + bhat)
    if tcf > 0f0
        if !lcone
            volt = _behre(0f0, 1f0, ahat, bhat)
            voltk = _behre(pht, 1f0, ahat, bhat)
            tcf = tcf * voltk / volt
        else
            tcf = tcf * (1f0 - pht * pht * pht)
        end
    end
    if mcf > 0f0
        stump = 1f0 - stmp / h
        dmrch = topd / d
        htmrch = (bhat * dmrch) / (1f0 - ahat * dmrch)
        if !lcone
            if dtrunc > dmrch
                volt = _behre(htmrch, stump, ahat, bhat)
                voltk = _behre(pht, stump, ahat, bhat)
                mcf = pht < stump ? mcf * voltk / volt : 0f0       # broken below the stump (cftopk)
            end
        else
            s3 = stump * stump * stump
            volm = s3 - htmrch * htmrch * htmrch
            if dtrunc > dmrch
                voltk = s3 - pht * pht * pht
                mcf = mcf * voltk / volm
            end
        end
        mcf > tcf && (mcf = tcf)
        mcf < 0f0 && (mcf = 0f0)
    end
    return tcf, mcf
end

"""
    cr_bftopk(bbfv, d, h, vmax, bark, itht, bfstmp, bftopd) -> bbfv

BFTOPK (base/bftopk.f): board-foot analog of CFTOPK — reduce a broken-top tree's board-foot volume to
the standing broken stem via the Behre taper. `vmax` = the full cubic (BFMAX). Board specs BFSTMP=1, BFTOPD=6.
"""
function cr_bftopk(bbfv::Float32, d::Float32, h::Float32, vmax::Float32, bark::Float32,
                   itht::Int, bfstmp::Float32, bftopd::Float32)::Float32
    bbfv <= 0f0 && return bbfv
    ahat, bhat, lcone = _behprm(vmax, d, h, bark)
    htrunc = Float32(itht) / 100f0
    pht = 1f0 - htrunc / h
    dtrunc = pht / (ahat * pht + bhat)
    if dtrunc > bftopd / d
        htmrch = (bhat * bftopd / d) / (1f0 - ahat * bftopd / d)
        stump = 1f0 - bfstmp / h
        if lcone
            # base/bftopk.f:61-62 VOLM = STUMP**3-HTMRCH**3. ; VOLTK = STUMP**3. - PHT**3. — the integer **3 is a
            # multiply, every **3. is powf (not the cftopk.f integer-**3 cube)
            volm = stump * stump * stump - fpow(htmrch, 3f0)
            voltk = fpow(stump, 3f0) - fpow(pht, 3f0)
            bbfv = bbfv * voltk / volm
        else
            voltk = _behre(pht, stump, ahat, bhat)
            bbfv = bbfv * voltk / _behre(htmrch, stump, ahat, bhat)
        end
    end
    return bbfv
end

function compute_volumes_cr!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; c = s.control; sd = s.coef.species
    imodty = Int(s.plot.model_type)
    # CR volume merch standards = the species' VOLUME/BFVOLUME-changed Control.sp_* (defaults cr/sitset.f:
    # IMODTY 3 DBHMIN 9 / TOPD 6, else 5 / 4; BFMIND 9 (IMODTY 3) / 7 (IFOR<IGFOR) / 9; BFTOPD 6; STMP/BFSTMP 1).
    # fvsvol.f CF call on TOPD/STMP, BF call on BFTOPD/BFSTMP (fvsvol.f:164-167/371-373), MCF gated D ≥ DBHMIN, BBFV
    # D ≥ BFMIND, ie/vols.f:351-363 board gate, CFTOPK/BFTOPK on the same. (Was hard-wired by IMODTY/IFOR.)
    iregn  = Int(s.plot.user_forest_code) ÷ 100    # stand region (MRULES keys merch bucking on REGN)
    # vols.f:86-90 zeroes HT2TD for every record; NATCRS (fvsvol.f:337-339 / 484-487) refills it from the NVEL
    # HT1PRD of the cubic (TOPD·BARK) and board (BFTOPD·BARK) calls. DVE (dvest.f) returns no HT1PRD ⇒ 0.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    htb = zeros(Float32, 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    # Include the DEAD partition (t.n+1 : t.n+ndead) so the cycle-0 FVS_TreeList dead records carry volume
    # (dbstrls.f emits input dead trees with volume). Dead slots never feed stand totals (summary iterates
    # 1:t.n), so this is side-effect-free for the .sum; it only fills the otherwise-unused dead vol slots.
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        # cr/vols.f:145-146 TKILL (H>=4.5 and ITRUNC>0): the volume and the CFTOPK/BFTOPK trim both run on the
        # NORMAL height NORMHT/100, not the height to the break (a DF broken at 49 ft: TCuFt 12.5 vs live 13.3).
        (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) && (h = Float32(t.norm_ht[i]) / 100f0)
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        eq = veq[sp]
        mdl = length(eq) >= 6 ? eq[4:6] : "   "
        nvb = startswith(eq, "NVB")
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call (DVE ⇒ no logs)
        # vols.f:132,150-151: BARK=BRATIO(ISPC,DBH_start,H) before `D=D+DG(I)/BARK` ⇒ projected cycles use the stashed
        # start-of-cycle bark (t.vol_bark) for the merch tops / DBTBH / CFTOPK; grown-DBH bark at cycle 0 / dead records.
        vbark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : cr_bratio(sd, sp, d, imodty)
        dbhmin = c.sp_dbh_min[sp]; topd = c.sp_top_diam[sp]; stump = c.sp_stump_ht[sp]
        bfmind = c.sp_bf_dbhmin[sp]; bftopd = c.sp_bf_topd[sp]; bfstmp = c.sp_bf_stump[sp]
        v = if mdl == "DVE"
            # fvsvol.f:164,194-199: the CF call runs PROD='02' (UNT 3 ⇒ VOL(4)=GCUFT4) — PROD='01' only for region
            # 8/9 or LFIANVB at D≥SCFMIND; the BF call (PROD='01', UNT 1) supplies only VOL(2), fvsvol.f:497-499
            # restores TVOL(4)/TVOL(7) from the CF call.
            cr_dve_vol(eq, d, h; unt = 3, fclass = nvel_formclass(s, sp, d))
        elseif nvb
            # fvsvol.f:87-90: a LIVE (vols.f:135 IMC<6) top-killed tree passes BRKHT=ITRNC/100 ⇒ NSVB trims VOL(1)
            # by CalcRatio and caps HT1PRD itself (nsvb.f:218-221,331); vols.f:191 then skips CFTOPK for 'NVB'.
            brk = (i <= t.n && t.trunc[i] > 0 && h >= 4.5f0) ? Float32(t.trunc[i]) / 100f0 : 0f0
            if bfstmp == stump
                cr_nvb_vol(eq, d, h; bark = vbark, topd = bf_call_mtops(c, sp, d), stump = stump, bftopd = bftopd, iregn = iregn,
                           brkht = brk, ht2td = htb, log_bf = lbf, log_ft3 = lft)   # TCF+MCF+board
            else                                       # the BF call's STUMP = BFSTMP (fvsvol.f:371)
                vc = cr_nvb_vol(eq, d, h; bark = vbark, topd = topd, stump = stump, bftopd = bftopd, iregn = iregn,
                                brkht = brk, ht2td = htb, log_ft3 = lft)
                hcf = htb[1]
                vb = cr_nvb_vol(eq, d, h; bark = vbark, topd = topd, stump = bfstmp, bftopd = bftopd, iregn = iregn,
                                brkht = brk, ht2td = htb, log_bf = lbf)
                htb[1] = hcf; vc[2] = vb[2]; vc
            end
        elseif mdl == "FW2"                            # TCF+MCF+board; MERLEN via SF_HS (profile.f:203)
            tf, mf, bff, htb[1], htb[2] = west_fw2_natcrs(eq, d, h, c, sp, htb; bark = vbark, iregn = iregn,
                                                          board_cor = 'Y', merch_opt = _NVB_R3_OPT, lbf = lbf, lft = lft)
            vv = zeros(Float32, 15); vv[1] = tf; vv[4] = mf; vv[2] = bff; vv
        else
            zeros(Float32, 15)
        end
        if nvb || mdl == "FW2"
            d >= dbhmin && (t.merch_top_cf[i] = htb[1])      # HT2TD(IT,2) = MAX(HT1PRD,HT2PRD)
            d >= bfmind && (t.merch_top_bf[i] = htb[2])      # HT2TD(IT,1) = board-call HT1PRD
        end
        tcf = max(v[1], 0f0)
        mcf = d >= dbhmin ? max(v[4] + v[7], 0f0) : 0f0
        scf = 0f0                              # CR is region 2/3: fvsvol.f sets SCF only for region 8/9
        # BdFt = BBFV = TVOL(2) Scribner for CR (METHB=6≠9), gated D≥BFMIND. DVE/NVB/FW2 all fill VOL(2).
        bf  = d >= bfmind ? (mdl == "DVE" ? cr_dve_vol(eq, d, h; unt = 1, fclass = nvel_formclass(s, sp, d))[2] : v[2]) : 0f0
        bfok = west_bf_ok(c, sp, d, i)                    # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        bfok || (bf = 0f0)
        # CFTOPK/BFTOPK (vols.f:145-196,394): broken-top trees (TKILL = H≥4.5 & ITRUNC=trunc>0) get their
        # FULL-height cubic + board volumes reduced to the standing broken stem via the Behre taper. VMAX=full
        # cubic (v[1]); H=t.height=NORMHT; board specs BFSTMP=1/BFTOPD=6 (grinit.f:91, sitset.f:527).
        # NVB (vols.f:191): no CFTOPK; BFTOPK (vols.f:390) still runs with BFMAX = the NSVB-truncated TVOL(1).
        if t.trunc[i] > 0 && tcf > 0f0 && h >= 4.5f0
            bk = vbark; vmax = tcf
            lv_note!(s.scratch, i, vmax, bk, h)
            nvb || ((tcf, mcf) = cr_cftopk(tcf, mcf, d, h, vmax, bk, Int(t.trunc[i]), stump, topd))
            bfok && (bf = cr_bftopk(bf, d, h, vmax, bk, Int(t.trunc[i]), bfstmp, bftopd))
        end
        t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = mcf
        t.saw_cuft_vol[i] = scf; t.bdft_vol[i] = bf
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end

# CR NATCRS total + merch cubic for an ARBITRARY (dbh, ht) with NO top-kill — the fmsvol.f→NATCRS path (XHT=−1 ⇒
# LTKIL=F): the same DVE/NVB/FW2 kernels as compute_volumes_cr! minus the CFTOPK trim, MCF gated at DBHMIN
# (IMODTY 3: 9", else 5"). `_R8CLARK_VOL` cannot produce it — CR vol_eq are NVEL codes, not R8-Clark. The FFE
# snag bole / live-carbon stem take TCF (fmsvol.f VOL2HT=MAX(X,TCF), fmdout.f:247); merch carbon takes MCF
# (fmcrbout.f:127). Verified vs live crt01.sng CURR VOLUME: TCF matches, MCF ran ~15-18% low.
function cr_nocut_cuft(s::StandState, sp::Int, d::Float32, h::Float32)::NTuple{2,Float32}
    (d < 1f0 || h <= 0f0) && return (0f0, 0f0)
    c = s.control; sd = s.coef.species; c.merch_init || init_merch_standards!(s)
    imodty = Int(s.plot.model_type)
    topd = c.sp_top_diam[sp]; stump = c.sp_stump_ht[sp]      # NATCRS CF call: the species' (VOLUME-changed) TOPD/STMP
    iregn = Int(s.plot.user_forest_code) ÷ 100
    eq = s.species.vol_eq[sp]
    mdl = length(eq) >= 6 ? eq[4:6] : "   "
    v = if mdl == "DVE"
            cr_dve_vol(eq, d, h; unt = 3, fclass = nvel_formclass(s, sp, d))                     # the CF call's PROD='02' (fvsvol.f:164)
        elseif startswith(eq, "NVB")
            cr_nvb_vol(eq, d, h; bark = cr_bratio(sd, sp, d, imodty), topd = topd, stump = stump, bftopd = c.sp_bf_topd[sp],
                       iregn = iregn)
        elseif mdl == "FW2"
            cr_fw2_vol(eq, d, h; bark = cr_bratio(sd, sp, d, imodty), topd = topd, stump = stump, iregn = iregn,
                       bftopd = c.sp_bf_topd[sp], merch_opt = _NVB_R3_OPT, sf_hs = true)   # as compute_volumes_cr! (FMSVL2)
        else
            return (0f0, 0f0)
        end
    return (max(v[1], 0f0), d >= c.sp_dbh_min[sp] ? max(v[4] + v[7], 0f0) : 0f0)
end

"CR total cubic on (d, h) with no top-kill (the FMCFMD oak-brush live bole basis)."
function cr_snag_bole_cuft(s::StandState, sp::Int, d::Float32, h::Float32)::Float32
    lg = h > 0f0 ? fmsvol_legacy(s, sp, d, h) : nothing    # METHC off NVEL: FMSVOL's CFVOL (legacy_vol.jl)
    lg === nothing || return lg[1]
    return cr_nocut_cuft(s, sp, d, h)[1]
end
