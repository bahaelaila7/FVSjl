# =============================================================================
# organon_volume.jl — OC (Oregon Coast) BLM cubic volume (chunk C10a).
#
# The NVEL BLM kernel (blmvol.f + blmtap.f) lives in src/engine/blm_vol.jl (`blm_vol`, one implementation
# shared by OC/OP/NC/WC/PN); VOLEQDEF gives OC BLM Behre equations (`B00/B01 BEHW`+FIA) and volinit.f routes
# `VOLEQ(1:1)=='B'` to BLMVOL. This file holds only the OC data: OC_VOLEQ and oc_formcl (oc/formcl.f).
#
# MEASURED vs FVSoc_clean TREELIST (ocmin cyc0): per-tree total cuft (e.g. DF D12.7/H67 → 30.1,
# GF D6.2/H38 → 6.7, LP D11.5/H73 → 16.9). Board-foot (SCRIB) is C10b. See docs/OC_VARIANT_PORT_AUDIT.md.
# =============================================================================

# oracle VOLEQDEF table (VAR='OC', REGN 7, FORST 11) — per FVS species index 1..50.
const OC_VOLEQ = String[
    "B00BEHW081","B00BEHW081","B00BEHW242","B00BEHW017","B00BEHW021","B00BEHW021","B01BEHW202",
    "B00BEHW263","B00BEHW260","B00BEHW119","B00BEHW108","B00BEHW108","B00BEHW108","B00BEHW108",
    "B00BEHW116","B00BEHW117","B00BEHW119","B00BEHW122","B00BEHW108","B00BEHW108","B00BEHW242",
    "B00BEHW093","B00BEHW211","B00BEHW231","B00BEHW999","B00BEHW800","B00BEHW800","B00BEHW800",
    "B00BEHW800","B00BEHW800","B00BEHW800","B00BEHW800","B00BEHW800","B00BEHW312","B00BEHW800",
    "B00BEHW351","B00BEHW361","B00BEHW431","B00BEHW999","B00BEHW312","B00BEHW999","B00BEHW631",
    "B00BEHW800","B00BEHW999","B00BEHW747","B00BEHW999","B00BEHW231","B00BEHW631","B00BEHW999",
    "B00BEHW211"]

# oc/formcl.f BLM711 (Medford) per-species form class.
const OC_FORMCL_BLM711 = Float32[
    70.,78.,78.,91.,78.,78.,87.,91.,70.,73.,68.,68.,68.,68.,70.,84.,76.,85.,68.,68.,
    70.,74.,70.,76.,70.,80.,80.,80.,80.,80.,80.,80.,80.,84.,80.,88.,81.,83.,83.,84.,
    83.,84.,80.,72.,72.,75.,76.,84.,70.,75.]

# OC VEQNNC on the Region-5 forests (oc/sitset.f VOLEQDEF IREGN=5 → voleqdef.f R5_EQN, forest-independent): CA's R5
# table except GF (FIA 017, OC's species 4, where CA has WF 015) — MEASURED live FVSoc_up FVS_InvReference, KODFOR 505.
const OC_R5_VOL_EQ = String[
    "500WO2W081", "500WO2W081", "500WO2W081", "I15FW2W017", "500WO2W020", "500WO2W020", "500WO2W202", "500WO2W015",
    "500WO2W015", "500WO2W108", "500WO2W108", "500WO2W108", "500WO2W108", "500WO2W108", "500WO2W116", "500WO2W117",
    "500WO2W117", "500WO2W122", "500WO2W108", "500WO2W108", "500DVEW060", "500WO2W015", "500DVEW212", "500WO2W108",
    "500WO2W108", "500DVEW801", "500DVEW805", "500DVEW807", "500DVEW811", "500DVEW815", "500DVEW818", "500DVEW821",
    "500DVEW839", "500DVEW312", "500DVEW807", "500DVEW351", "500DVEW361", "500DVEW431", "500DVEW807", "500DVEW807",
    "500DVEW818", "500DVEW631", "500DVEW818", "500DVEW818", "500DVEW818", "500DVEW807", "500DVEW807", "500DVEW981",
    "500DVEW801", "500WO2W211"]

# oc/formcl.f BLM710 (Roseburg) / BLM712 (Coos Bay) per-species form class.
const OC_FORMCL_BLM710 = Float32[
    73.,86.,80.,87.,76.,76.,89.,91.,76.,80.,80.,80.,80.,80.,80.,91.,80.,88.,80.,80.,
    76.,76.,76.,76.,76.,80.,80.,80.,80.,80.,80.,80.,80.,84.,80.,88.,81.,83.,83.,84.,
    83.,84.,80.,76.,76.,75.,76.,84.,76.,75.]
const OC_FORMCL_BLM712 = Float32[
    70.,78.,78.,91.,75.,75.,87.,92.,72.,80.,80.,80.,80.,80.,75.,91.,80.,88.,80.,80.,
    60.,76.,75.,70.,74.,80.,80.,80.,80.,80.,80.,80.,80.,84.,80.,91.,86.,86.,83.,84.,
    83.,86.,80.,75.,74.,75.,70.,86.,74.,75.]

"""oc/formcl.f FORMCL for the BLM forests (IFOR 8 = 710 Roseburg, 9 = 711 Medford, 10 = 712 Coos Bay), INT-truncated;
any other forest index takes the Medford table (the BLM kernel is only reached for 7xx)."""
@inline oc_formcl(sp::Int, ifor::Int = 9; frmcls::Real = 0f0) = frmcls > 0 ? frmcls_ifix(frmcls) :   # ca/formcl.f FRMCLS > 0
    trunc(Int, (ifor == 8 ? OC_FORMCL_BLM710 : ifor == 10 ? OC_FORMCL_BLM712 : OC_FORMCL_BLM711)[sp])

"""VEQNNC of OC species `sp` on BLM forest index `ifor`: voleqdef.f R7_EQN — DF (FIA 202) is B02BEHW202 on Coos Bay (FORNUM
12, voleqdef.f R7_EQN DONE=42), B01BEHW202 elsewhere; every other species keys on FIA alone (OC_VOLEQ)."""
@inline oc_blm_voleq(sp::Int, ifor::Int = 9) = (sp == 7 && ifor == 10) ? "B02BEHW202" : OC_VOLEQ[sp]

"""
    oc_tree_cuft(sp, dbh, ht) -> total cubic feet

blmvol.f BLMVOL total-cubic driver for OC. Small trees (total ht ≤ 17.8 or SMD_17 < MTOPP) use the
closed form `0.00272708·DBHIB²·TTH`; larger trees use `BLMTCUB` (Behre-taper Smalian). TTH = HT+1.5.
"""
function oc_tree_cuft(sp::Int, dbh::Float32, ht::Float32; ifor::Int = 9, frmcls::Real = 0f0)
    dbh < 1f0 && return 0f0     # volinit.f:168 DBHOB<1 (.AND. DRCOB<1) ⇒ ERRFLAG 3, no volume
    # fvsvol MTOPP = TOPD(=4.5, sitset.f:244 IFOR 6-10) — no longer ×BARK (FVS abe179c7)
    return blm_vol(oc_blm_voleq(sp, ifor), 4.5f0, ht, dbh, oc_formcl(sp, ifor; frmcls = frmcls))[1]
end

"""
    oc_tree_mvol(sp, dbh, ht) -> (merch_cuft, bdft)

BLM merchantable cubic (VOL(4), Smalian on rounded log DIBs) and Scribner board-foot (VOL(2)) for OC.
Shares one 16-ft bucking (BLMMLEN→NUMLOG→SEGMNT→BLMGDIB) between the two products, since fvsvol's cubic
and board-foot VOLINIT calls use the same MTOPP=4.5 (no ×BARK since FVS abe179c7), D17, STUMP=1 here. The fvsvol DBHMIN/BFMIND
gates are applied by the caller. Small trees / merch length < 8 ft ⇒ (0,0).
"""
function oc_tree_mvol(sp::Int, dbh::Float32, ht::Float32; ht_out = nothing, ifor::Int = 9, log_bf = nothing, log_ft3 = nothing, frmcls::Real = 0f0)
    ht_out === nothing || (ht_out[] = 0f0)
    dbh < 1f0 && return (0f0, 0f0)   # volinit.f:168 DBHOB<1 ⇒ no volume
    _, v2, v4 = blm_vol(oc_blm_voleq(sp, ifor), 4.5f0, ht, dbh, oc_formcl(sp, ifor; frmcls = frmcls); bfpflg = true,
                        ht_out = ht_out, log_bf = log_bf, log_ft3 = log_ft3)   # HT1PRD (blmvol.f:427), the same for the cubic and board calls
    return (v4, v2)
end

"""
    compute_volumes_oc!(s)

OC BLM volume (Behre taper). Fills `cuft_vol` (total cubic, `oc_tree_cuft`), `merch_cuft_vol`
(VOL(4), gated D≥DBHMIN) and `bdft_vol` (VOL(2) Scribner, gated D≥BFMIND) for every record.
The `.sum` aggregates `vol·tpa/GROSPC` in the shared reporter.
"""
function compute_volumes_oc!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    c = s.control
    t = s.trees
    merch = west_merch(c)                           # CFTOPK/BFTOPK standards (raw TOPD/STMP, NOT ×BARK)
    # vols.f:104 zeroes HT2TD for every record; NATCRS (fvsvol.f:337-339 / 484-487) stores BLMVOL's HT1PRD.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    ecl = econ_log_capture(s)                       # organon/vols.f:461/546 ECVOL per-log arrays (ECON units 4/5)
    @inbounds for i in 1:(t.n + t.ndead)
        sp = Int(t.species[i])
        if 1 <= sp <= 50
            d = t.dbh[i]; h = t.height[i]
            lbf, lft = econ_log_bufs(ecl)
            if d < 1f0          # volinit.f:168 DBHOB<1 (.AND. DRCOB<1) ⇒ ERRFLAG 3: NVEL returns no volume (BLM and R6 alike)
                t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; t.saw_cuft_vol[i] = 0f0
                continue
            end
            # Broken/dead-top trees (ITRUNC>0, H≥4.5): build the profile from the dubbed NORMAL
            # height, then truncate back to the break with CFTOPK/BFTOPK (vols.f:164-165, cftopk.f).
            tkill = h >= 4.5f0 && t.trunc[i] > 0
            htap = tkill ? Float32(t.norm_ht[i]) / 100f0 : h   # vols.f:165 H=NORMHT(I)/100.0
            eq = r6_voleq_oc_op(s, sp)
            kodfor = Int(s.plot.user_forest_code)
            500 <= kodfor < 600 && (eq = OC_R5_VOL_EQ[sp])   # R5 forests (505…518): VOLEQDEF IREGN=5 → R5_EQN
            # Every family reads the species' VOLUME/BFVOLUME-changed standards: fvsvol.f CF call on TOPD/STMP, BF call
            # on BFTOPD/BFSTMP, MCF gated D ≥ DBHMIN, BBFV D ≥ BFMIND, organon/vols.f:473-477 board gate (SCFV = 0
            # westside ⇒ GO TO 150), CFTOPK/BFTOPK on the same standards. (Was: BLM/INGY/Behre tops hard-wired 4.5, stump 1.)
            bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : oc_bratio(sp, d)
            htb = zeros(Float32, 2)
            if eq === nothing
                # BLM forests (710/711/712 …): the NVEL BLMVOL Behre-taper path (VEQNNC B0xBEHW…).
                bifor = Int(s.plot.forest_idx)
                tcf, v4, v2 = _blm_natcrs(oc_blm_voleq(sp, bifor), oc_formcl(sp, bifor; frmcls = c.sp_form_class[sp]), d, htap, bark,
                                          c.sp_top_diam[sp], c.sp_bf_topd[sp], c.sp_bf_dbhmin[sp];
                                          ht2td = htb, log_bf = lbf, log_ft3 = lft)
            else
                # Region-6 national forests (610 Rogue River / 611 Siskiyou): organon/vols.f → NATCRS on the R6_EQN
                # VEQNNC — westside Flewelling FW2 (F06 DF/WH), INGY FW2 (I00 WF/PP) or Behre 616BEHW (ca/formcl.f form
                # class, which OC links) — the same NVEL kernels CA uses for these forests (MEASURED live FVSoc 610/611:
                # VEQNNC 616BEHW… / F06FW2W202 / I00FW2W073; the BLM-only port gave cyc-0 TCuFt 18506 vs live 12329).
                se = strip(eq); mdl = length(se) >= 7 ? se[4:6] : "   "
                if se[1] == '5'                         # R5_EQN WO2W/DVE (NVEL R5 kernels, as compute_volumes_ca!)
                    tcf, v4, v2 = nvel_r5_vol(eq, d, htap, bark, c, sp; ht2td = htb, log_bf = lbf, log_ft3 = lft)
                elseif mdl == "FW2" && 500 <= kodfor < 600   # R5 GF I15FW2W017: mrules.f REGN 5 — COR='Y', OPT=22
                    tcf, v4, v2, htb[1], htb[2] = west_fw2_natcrs(eq, d, htap, c, sp, htb; bark = bark, iregn = 5,
                                                                  board_cor = 'Y', merch_opt = 22, lbf = lbf, lft = lft)
                elseif mdl == "FW2" && (se[1] == 'F' || se[1] == 'f')
                    tcf, v4, v2, htb[1], htb[2] = west_fw2w_natcrs(eq, d, htap, bark, c, sp, htb; lbf = lbf, lft = lft)
                elseif mdl == "FW2"
                    tcf, v4, v2, htb[1], htb[2] = west_fw2_natcrs(eq, d, htap, c, sp, htb; bark = bark, iregn = 6,
                                                                  board_cor = 'N', merch_opt = 23, lbf = lbf, lft = lft)
                else
                    ifor = Int(s.plot.forest_idx)
                    tcf, v4, v2, htb[1], htb[2] = west_behre_natcrs(d, htap, bark, ca_formcl(sp, ifor, d; frmcls = c.sp_form_class[sp]), c, sp;
                                                                    lbf = lbf, lft = lft)
                end
            end
            tcf = max(tcf, 0f0); v4 = max(v4, 0f0); v2 = max(v2, 0f0)
            d >= c.sp_dbh_min[sp]   && (t.merch_top_cf[i] = htb[1])
            d >= c.sp_bf_dbhmin[sp] && (t.merch_top_bf[i] = htb[2])
            mcf = d >= c.sp_dbh_min[sp]  ? v4 : 0f0
            bfok = west_bf_ok(c, sp, d, i)                 # organon/vols.f:473-477 (else BFV = 0, no BFTOPK)
            bf  = (d >= c.sp_bf_dbhmin[sp] && bfok) ? v2 : 0f0
            if tkill && tcf > 0f0
                vmax = tcf
                lv_note!(s.scratch, i, vmax, bark, htap)
                tcf, mcf, _ = cftopk(merch, sp, d, htap, tcf, mcf, 0f0, vmax, bark, Int(t.trunc[i]))
                bfok && (bf = bftopk(merch, sp, d, htap, bf, vmax, bark, Int(t.trunc[i])))
            end
            t.cuft_vol[i] = tcf
            t.merch_cuft_vol[i] = mcf
            t.bdft_vol[i] = bf
            econ_log_store!(ecl, i, bf, mcf, lbf, lft)   # organon/vols.f:461 (MCFV>0) / :546 (BFV>0) ECVOL
        else
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0
        end
        t.saw_cuft_vol[i] = 0f0
    end
    return s
end
