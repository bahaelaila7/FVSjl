# =============================================================================
# volume.jl (olympic) — OP BLM Behre-taper cubic + board volume. Chunk 2.
#
# OP's VOLEQDEF equations are BLM Behre (`B00/B01 BEHW`+FIA — dumped from the live FVSop_clean
# "NATIONAL VOLUME ESTIMATOR LIBRARY EQUATION NUMBERS" table, forest 708); `volinit.f:367` routes
# `VOLEQ(1:1)=='B'` to BLMVOL. The NVEL BLM kernel (blmvol.f + blmtap.f) is BYTE-IDENTICAL across the
# buildDirs; it is the one engine implementation `blm_vol` (src/engine/blm_vol.jl). Only the OP data differ:
#   • OP_VOLEQ    — op/voleqdef.f 39-species BLM Behre equations (DF = B01BEHW202).
#   • op_formcl   — op/formcl.f per-species BLM708 (Salem) form class (forest_idx 4; no DBH-class dep).
#   • op_bratio   — op/bratio.f bark (organon_nwo.jl), NOT oc_bratio.
#   • MTOPP = TOPD [×BARK until FVS abe179c7] with TOPD=5.0 (op/sitset.f IFOR 4,5,6 BLM CASE), vs OC's 4.5; DBHMIN=BFMIND=7.
#
# The reference-stand S248112 species (WF/ES/LP/SP/PP/DF) are all Behre; DF routes through the
# B01 (profile 1) branch, the rest through B00 (profile 10). VALIDATED BIT-EXACT per-tree (27/27
# records, TCF/MCF/BF to the F10.3 print) vs the live oracle: a WRITE was added to a temp copy of
# fvsvol.f (buildDir kept PRISTINE — marker 0), FVSop_dbg relinked, cyc0 D/HT/TCF/MCF/BF captured.
# The aggregate cyc0 .sum is TCuFt/MCuFt/BdFt = 1472/972/5003 (reached once CRATET/ORGANON height-
# dubbing supplies the two dubbed heights 66.31 DF / 62.39 LP — chunk 3). See test_op_site_and_volume.jl.
# =============================================================================

# op/voleqdef.f VOLEQDEF (VAR='OP', forest 708) per FVS species 1..39 — the authoritative table dumped
# from the live FVSop_clean NVEL equation-number listing.
const OP_VOLEQ = String[
    "B00BEHW011","B00BEHW015","B00BEHW017","B00BEHW015","B00BEHW021",   # SF WF GF AF RF
    "B00BEHW098","B00BEHW022","B00BEHW042","B00BEHW081","B00BEHW093",   # SS NF YC IC ES
    "B00BEHW108","B00BEHW116","B00BEHW117","B00BEHW119","B00BEHW122",   # LP JP SP WP PP
    "B01BEHW202","B00BEHW211","B00BEHW242","B00BEHW263","B00BEHW260",   # DF RW RC WH MH
    "B00BEHW312","B00BEHW351","B00BEHW361","B00BEHW631","B00BEHW431",   # BM RA MA TO GC
    "B00BEHW999","B00BEHW747","B00BEHW800","B00BEHW242","B00BEHW073",   # AS CW WO WJ LL
    "B00BEHW119","B00BEHW108","B00BEHW231","B00BEHW999","B00BEHW999",   # WB KP PY DG HT
    "B00BEHW999","B00BEHW999","B00BEHW999","B00BEHW999"]                # CH WI __ OT

# op/formcl.f BLM708 (Salem) per-species Girard form class (IFOR=4; single value, no DBH class).
const OP_FORMCL_BLM708 = Int[
    84,86,84,82,75, 80,84,73,73,77, 68,75,75,76,82, 80,75,76,88,72,
    84,88,70,70,75, 75,74,70,60,75, 82,82,60,70,70, 75,75,74,74]

# op/formcl.f BLM709 (Eugene) / BLM712 (Coos Bay) per-species form class.
const OP_FORMCL_BLM709 = Int[
    82,78,82,78,78, 78,78,78,70,78, 78,78,72,78,70, 78,78,72,80,78, 78,80,78,78,80, 78,82,78,78,78, 78,78,78,78,78, 78,78,78,78]
const OP_FORMCL_BLM712 = Int[
    80,84,86,80,75, 80,78,70,70,72, 80,75,76,80,80, 74,75,70,84,72, 82,82,82,70,82, 75,74,70,60,75, 82,82,82,70,70, 86,75,74,74]

"""op/formcl.f FORMCL for the BLM forests (IFOR 4 = 708 Salem, 5 = 709 Eugene, 6 = 712 Coos Bay); any other index takes
the Salem table (the BLM kernel is only reached for 7xx)."""
@inline op_formcl(sp::Int, ifor::Int = 4; frmcls::Real = 0f0) = frmcls > 0 ? frmcls_ifix(frmcls) :   # pn/formcl.f FRMCLS > 0
    (ifor == 5 ? OP_FORMCL_BLM709 : ifor == 6 ? OP_FORMCL_BLM712 : OP_FORMCL_BLM708)[sp]

"VEQNNC of OP species `sp` on BLM forest index `ifor` (voleqdef.f R7_EQN: DF B02BEHW202 on Coos Bay, FORNUM 12)."
@inline op_blm_voleq(sp::Int, ifor::Int = 4) = (sp == 16 && ifor == 6) ? "B02BEHW202" : OP_VOLEQ[sp]

"blmvol.f BLMVOL total-cubic driver for OP (mirror of oc_tree_cuft, MTOPP=TOPD=5.0 — no ×BARK since FVS abe179c7)."
function op_tree_cuft(sp::Int, dbh::Float32, ht::Float32; topd::Float32 = 5.0f0, topbark::Float32 = -1f0,
                      ifor::Int = 4, frmcls::Real = 0f0)
    dbh < 1f0 && return 0f0     # volinit.f:168 DBHOB<1 (.AND. DRCOB<1) ⇒ ERRFLAG 3, no volume
    # MTOPP = TOPD [×BARK until FVS abe179c7] with BARK = BRATIO at the START-of-cycle DBH (vols.f:150-151, `BARK=BRATIO(D)`
    # BEFORE `D=D+DG/BARK`). Pass the stashed `vol_bark` via `topbark`; fall back to the grown-DBH bark
    # (cyc0 / no stash, where pre-growth==current). The 0.001 pre-vs-grown bark difference flips a Scribner
    # log class on broken-top trees (op2c tree 19: last log 16ft/dib4 vs the oracle's 14ft/dib5).
    # fvsvol.f (FVS abe179c7): MTOPP = TOPD itself — no longer ×BARK, so `topbark` (the start-of-cycle BRATIO the
    # old TOPD [×BARK until FVS abe179c7] top used) no longer enters the volume.
    mtopp = topd
    return blm_vol(op_blm_voleq(sp, ifor), mtopp, ht, dbh, op_formcl(sp, ifor; frmcls = frmcls))[1]
end

"blmvol.f BLM merch-cubic VOL(4) + Scribner VOL(2) for OP (mirror of oc_tree_mvol, TOPD=5.0)."
function op_tree_mvol(sp::Int, dbh::Float32, ht::Float32; topd::Float32 = 5.0f0, topbark::Float32 = -1f0,
                      ht_out = nothing, ifor::Int = 4, log_bf = nothing, log_ft3 = nothing, frmcls::Real = 0f0)
    ht_out === nothing || (ht_out[] = 0f0)
    dbh < 1f0 && return (0f0, 0f0)   # volinit.f:168 DBHOB<1 ⇒ no volume
    mtopp = topd                                    # fvsvol.f MTOPP = TOPD (abe179c7; was TOPD·BRATIO(D_start))
    _, v2, v4 = blm_vol(op_blm_voleq(sp, ifor), mtopp, ht, dbh, op_formcl(sp, ifor; frmcls = frmcls); bfpflg = true, ht_out = ht_out,
                        log_bf = log_bf, log_ft3 = log_ft3)
    return (v4, v2)
end

"""
    compute_volumes_op!(s)

OP BLM volume (Behre taper). Fills `cuft_vol` (total cubic, `op_tree_cuft`), `merch_cuft_vol`
(VOL(4), gated D≥DBHMIN) and `bdft_vol` (VOL(2) Scribner, gated D≥BFMIND) for every record — the
exact structure of `compute_volumes_oc!` with the OP data + TOPD=5.0 (op/sitset.f BLM CASE).
"""
function compute_volumes_op!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    c = s.control
    t = s.trees
    merch = west_merch(c)
    # vols.f zeroes HT2TD for every record; NATCRS (fvsvol.f:337-339 / 484-487) stores BLMVOL's HT1PRD.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    ecl = econ_log_capture(s)                       # organon/vols.f:461/546 ECVOL per-log arrays (ECON units 4/5)
    @inbounds for i in 1:(t.n + t.ndead)
        sp = Int(t.species[i])
        if 1 <= sp <= 39
            d = t.dbh[i]; h = t.height[i]
            lbf, lft = econ_log_bufs(ecl)
            if d < 1f0          # volinit.f:168 DBHOB<1 (.AND. DRCOB<1) ⇒ ERRFLAG 3: NVEL returns no volume (BLM and R6 alike)
                t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; t.saw_cuft_vol[i] = 0f0
                continue
            end
            tkill = h >= 4.5f0 && t.trunc[i] > 0
            htap = tkill ? Float32(t.norm_ht[i]) / 100f0 : h   # vols.f:165 H=NORMHT(I)/100.0
            # Merch-top bark = BRATIO(D_start) (vols.f:150) — the stashed `vol_bark` (0 at cyc0 ⇒ grown-DBH bark).
            topbark = t.vol_bark[i] > 0f0 ? t.vol_bark[i] : op_bratio(sp, d)
            eq = r6_voleq_oc_op(s, sp)
            # Every family reads the species' VOLUME/BFVOLUME-changed standards: fvsvol.f CF call on TOPD/STMP, BF call
            # on BFTOPD/BFSTMP, MCF gated D ≥ DBHMIN, BBFV D ≥ BFMIND, organon/vols.f:473-477 board gate, CFTOPK/BFTOPK
            # on the same standards. (Was: BLM top = species-1 TOPD for every species and the board call; Behre one MTOPP.)
            htb = zeros(Float32, 2)
            nvb = eq !== nothing && startswith(strip(eq), "NVB")   # red alder on the Siuslaw (612)
            if eq === nothing
                # BLM forests (708/709/712): the NVEL BLMVOL Behre-taper path.
                bifor = Int(s.plot.forest_idx)
                tcf, v4, v2 = _blm_natcrs(op_blm_voleq(sp, bifor), op_formcl(sp, bifor; frmcls = c.sp_form_class[sp]), d, htap, topbark,
                                          c.sp_top_diam[sp], c.sp_bf_topd[sp], c.sp_bf_dbhmin[sp];
                                          ht2td = htb, log_bf = lbf, log_ft3 = lft)
            else
                # Region-6 national forests (609 Olympic, 612 Siuslaw, …): organon/vols.f → NATCRS on the R6_EQN VEQNNC
                # (MEASURED live FVSop 609: F03FW2W202 DF, F00FW2W263 WH, F03FW2W263 SS, 616BEHW… — not BLMVOL) — the
                # same NVEL kernels PN uses, with pn/formcl.f (which OP links, indexed by the OP species number).
                ifor = Int(s.plot.forest_idx)
                se = strip(eq); mdl = length(se) >= 7 ? se[4:6] : "   "
                if nvb
                    tcf, v4, v2 = r6_nvb_natcrs(eq, d, htap, topbark, c, sp, htb, (tkill && i <= t.n) ? Int(t.trunc[i]) : 0;
                                                lbf = lbf, lft = lft)
                elseif mdl == "FW2" && (se[1] == 'F' || se[1] == 'f')
                    tcf, v4, v2, htb[1], htb[2] = west_fw2w_natcrs(eq, d, htap, topbark, c, sp, htb; lbf = lbf, lft = lft)
                elseif mdl == "FW2"
                    tcf, v4, v2, htb[1], htb[2] = west_fw2_natcrs(eq, d, htap, c, sp, htb; bark = topbark, iregn = 6,
                                                                  board_cor = 'N', merch_opt = 23, lbf = lbf, lft = lft)
                else
                    tcf, v4, v2, htb[1], htb[2] = west_behre_natcrs(d, htap, topbark, pn_formcl(sp, ifor, d; frmcls = c.sp_form_class[sp]), c, sp;
                                                                    lbf = lbf, lft = lft)
                end
            end
            tcf = max(tcf, 0f0); v4 = max(v4, 0f0); v2 = max(v2, 0f0)
            d >= c.sp_dbh_min[sp]   && (t.merch_top_cf[i] = htb[1])
            d >= c.sp_bf_dbhmin[sp] && (t.merch_top_bf[i] = htb[2])
            mcf = d >= c.sp_dbh_min[sp]   ? v4 : 0f0
            bfok = west_bf_ok(c, sp, d, i)                 # organon/vols.f:473-477 (else BFV = 0, no BFTOPK)
            bf  = (d >= c.sp_bf_dbhmin[sp] && bfok) ? v2 : 0f0
            if tkill && tcf > 0f0
                bark = t.vol_bark[i] > 0f0 ? t.vol_bark[i] : op_bratio(sp, d)
                vmax = tcf
                lv_note!(s.scratch, i, vmax, bark, htap)
                # organon/vols.f:334: no CFTOPK for 'NVB' (BFTOPK still runs)
                nvb || ((tcf, mcf, _) = cftopk(merch, sp, d, htap, tcf, mcf, 0f0, vmax, bark, Int(t.trunc[i])))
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
