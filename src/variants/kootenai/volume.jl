# =============================================================================
# volume.jl (kootenai) — KT volume (chunk 8). Region-1 Flewelling FW2 (NVEL), the SAME kernel CR uses
# (cr_fw2_vol) — KT's VOLEQ "I00FW2W<FIA>" maps through _fw2_jsp's 'I'/INGY geocode branch (already ported).
# Merch standards from kt/grinit.f: cubic TOPD=4.5/DBHMIN=7 (sp7 lodgepole=6); board BFTOPD=4.5/BFMIND=7
# (sp7=6); stump=1. KT bark = bark_ratio(KT_BKRAT) (kt/bratio.f), NOT cr_bratio.
# =============================================================================
# kt/ktfctr.f — merch-to-total cubic ratio for top-killed trees (0 ⇒ fall back to the Behre trim).
const KT_RCF1 = Float32[0.620, 1.133, 0.709, 0.592, 0.0, 0.0, 0.688, 0.0, 0.0, 1.047, 0.0]
const KT_RCF2 = Float32[3.358, 3.561, 3.475, 3.595, 0.0, 0.0, 3.580, 0.0, 0.0, 3.450, 0.0]
const KT_RCF3 = Float32[3.137, 3.418, 3.229, 3.329, 0.0, 0.0, 3.405, 0.0, 0.0, 3.290, 0.0]
kt_ktfctr(sp::Int, dtop::Float32, d::Float32)::Float32 =
    (sp <= 4 || sp == 7 || sp == 10) ? 1f0 - (KT_RCF1[sp] * fpow(dtop, KT_RCF2[sp]) / fpow(d, KT_RCF3[sp])) : 0f0

function compute_volumes_kt!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; c = s.control
    iregn = kt_iregn(s)                          # Region 1, or 6 on Colville 621 (fvsvol.f:89-95 IREGN=KODFOR/100)
    r6 = iregn == 6
    # The merch standards are the per-species VOLUME/BFVOLUME-changed copies (kt/grinit.f defaults TOPD/BFTOPD 4.5,
    # STMP/BFSTMP 1, DBHMIN/BFMIND 7 — LP 6): fvsvol.f NATCRS CF call on TOPD/STMP, BF call on BFTOPD/BFSTMP,
    # MCF gated D ≥ DBHMIN, BBFV D ≥ BFMIND; ie/vols.f:351-363 board gate; kt/cftopk.f + KTFCTR on TOPD(ISPC).
    # (Was hard-wired 4.5/1/7: MEASURED FVSkt_up 196396140020004 VOLUME 10/7/1.5 + BFVOLUME 12/8/1.5.)
    # vols.f:86-90 zeroes HT2TD for every record; FVSVOL/NATCRS then fills the FW2 merch-top heights.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    fill!(t.stale_ht2cf, 0f0); fill!(t.stale_ht2bf, 0f0)   # ie/vols.f:86-90 zeroes HT2TD in every MAXTRE slot
    htb = zeros(Float32, 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        # ie/vols.f:144-145 (KT compiles ie/vols.f) — top-killed: H = NORMHT/100 for the full volume + CFTOPK trim.
        (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) && (h = Float32(t.norm_ht[i]) / 100f0)
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
        topd = c.sp_top_diam[sp]; stump = c.sp_stump_ht[sp]
        bftopd = c.sp_bf_topd[sp]; bfstmp = c.sp_bf_stump[sp]
        # vols.f:132,150-151: BARK=BRATIO(ISPC,DBH_start,H) before `D=D+DG(I)/BARK` ⇒ projected cycles use the stashed
        # start-of-cycle bark (t.vol_bark) for the merch tops / DBTBH / CFTOPK; grown-DBH bark at cycle 0 / dead records.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : KT_BKRAT[sp]   # kt/bratio.f BRATIO = BKRAT(IS)
        lbf, lft = econ_log_bufs(ecl)
        if startswith(veq[sp], "I")
            # Region 6 (Colville): NVEL MRULES REGN 6 — COR='N' + OPT=23 bucking, as BM/EC/SO (mrules.f:302-319)
            tcf, mcf, bf, htcf, htbf = west_fw2_natcrs(veq[sp], d, h, c, sp, htb; bark = bark, iregn = iregn,
                                                       board_cor = r6 ? 'N' : 'Y', merch_opt = r6 ? 23 : 22,
                                                       lbf = lbf, lft = lft)
            # fvsvol.f:337-339 cubic / :484-487 board HT1PRD → HT2TD
            d >= dbhmin && (t.merch_top_cf[i] = htcf)
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(tcf, 0f0)
            mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
            bf  = d >= bfmind ? max(bf, 0f0) : 0f0
        elseif startswith(veq[sp], "616BEHW")
            # Colville OT (616BEHW999): NVEL R6VOL Behre with FC = KT's FRMCLS (default 80, kt/grinit.f:86; base/formcl.f FC=FRMCLS). The
            # BF call buckles on MTOPP=BFTOPD (fvsvol.f:372-373); R6VOL takes no stump. One call when the tops agree.
            v1, vol2, vol4, ht1 = r6_behre_vol(d, h, bark, frmcls_ifix(c.sp_form_class[sp]), 0f0, lbf, lft; mtopp = topd)
            htbf = ht1
            bftopd == topd || ((_, vol2, _, htbf) = r6_behre_vol(d, h, bark, frmcls_ifix(c.sp_form_class[sp]), 0f0, nothing, nothing; mtopp = bftopd))
            d >= dbhmin && (t.merch_top_cf[i] = ht1)
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(v1, 0f0)
            mcf = d >= dbhmin ? max(vol4, 0f0) : 0f0
            bf  = d >= bfmind ? max(vol2, 0f0) : 0f0
        else
            tcf = 0f0; mcf = 0f0; bf = 0f0
        end
        bfok = west_bf_ok(c, sp, d)                      # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        if t.trunc[i] > 0 && tcf > 0f0 && h >= 4.5f0     # broken-top reduction (Behre taper)
            vmax = tcf
            lv_note!(s.scratch, i, vmax, bark, h)
            mcf0 = mcf
            # kt/cftopk.f:52-58 — KT's own merch ratio for a top-killed tree: KTFCTR(ISPC,TOPD(ISPC),D)'s RCF (LP/WL/DF/
            # GF/WH/… sp 1-4,7,10) replaces the Behre merch trim, MCF=RCF·TCF(trimmed). ktt01 WL/DF broken tops: MCF
            # 7.000 vs live 6.767 without it. Otherwise the Behre trim, WITHOUT ie/cftopk.f's MCF ≤ TCF / ≥ 0 clamps.
            tcf, mcf = kt_cftopk(tcf, mcf, d, h, vmax, bark, Int(t.trunc[i]), stump, topd)
            if mcf0 > 0f0
                rcf = kt_ktfctr(sp, topd, d)
                rcf > 0f0 && (mcf = rcf * tcf)
            end
            bfok && (bf = cr_bftopk(bf, d, h, vmax, bark, Int(t.trunc[i]), bfstmp, bftopd))
        end
        t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = mcf
        t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = bfok ? max(bf, 0f0) : 0f0
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end

# kt/cftopk.f: ie/cftopk.f's TCF/MCF Behre trim without the `IF (MCF.GT.TCF) MCF=TCF; IF (MCF.LT.0.) MCF=0` clamps
# (the KTFCTR replacement is applied by the caller).
function kt_cftopk(tcf::Float32, mcf::Float32, d::Float32, h::Float32, vmax::Float32, bark::Float32, itht::Int,
                   stmp::Float32, topd::Float32)
    ahat, bhat, lcone = _behprm(vmax, d, h, bark)
    pht = 1f0 - (Float32(itht) / 100f0) / h; pht < 0f0 && (pht = 0f0)
    dtrunc = pht / (ahat * pht + bhat)
    if tcf > 0f0
        tcf = lcone ? tcf * (1f0 - pht * pht * pht) : tcf * _behre(pht, 1f0, ahat, bhat) / _behre(0f0, 1f0, ahat, bhat)
    end
    if mcf > 0f0
        stump = 1f0 - stmp / h
        dmrch = topd / d
        htmrch = (bhat * dmrch) / (1f0 - ahat * dmrch)
        if dtrunc > dmrch
            if !lcone
                mcf = mcf * _behre(pht, stump, ahat, bhat) / _behre(htmrch, stump, ahat, bhat)
            else
                s3 = stump * stump * stump
                mcf = mcf * (s3 - pht * pht * pht) / (s3 - htmrch * htmrch * htmrch)
            end
        end
    end
    return tcf, mcf
end
