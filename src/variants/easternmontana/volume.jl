# =============================================================================
# volume.jl (easternmontana) — EM volume. Conifers = Region-1 Flewelling FW2 (I00FW2W<fia>, same kernel as
# KT via cr_fw2_vol). Non-conifers = NVEL direct volume estimators (nvel_dve): region-1 102DVEW → R1KEMP, 101DVEW →
# R1ALLEN, region-2 200DVEW746 → R2OLDV.
# =============================================================================

function compute_volumes_em!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; c = s.control
    merch = west_merch(c)
    # Merch standards = the per-species VOLUME/BFVOLUME-changed copies (em/grinit.f defaults TOPD/BFTOPD 4.5, STMP/BFSTMP
    # 1, DBHMIN/BFMIND 7 — LP 6): fvsvol.f NATCRS CF call on TOPD/STMP, BF call on BFTOPD/BFSTMP, MCF gated D ≥ DBHMIN,
    # BBFV D ≥ BFMIND; ie/vols.f:351-363 board gate; ie/cftopk.f / base/bftopk.f on the same standards. (Was hard-wired
    # 4.5/1/7: MEASURED FVSem_up 684750664126144 VOLUME 10/7/1.5, BFVOLUME 12/8/1.5.) The DVE equations here (R1KEMP,
    # R1ALLEN 375/740, R2OLDV 746) read no top or stump (dvest.f; r2oldv.f's PROD '01'·MTOPP≥6 split moves only VOL(4)/(7)).
    # vols.f:86-90 zeroes HT2TD for every record; FVSVOL/NATCRS then fills the FW2 merch-top heights.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    fill!(t.stale_ht2cf, 0f0); fill!(t.stale_ht2bf, 0f0)   # ie/vols.f:86-90 zeroes HT2TD in every MAXTRE slot
    htb = zeros(Float32, 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        # ie/vols.f:144-145 — TKILL = H≥4.5 and ITRUNC>0 ⇒ H = NORMHT/100: a top-killed tree's full volume (and the
        # CFTOPK/BFTOPK trim that follows) is on its NORMAL height. EM used the current height (measured: DF trc49
        # NORMHT 55.86 — live TCuFt 12.3, jl 12.1).
        (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) && (h = Float32(t.norm_ht[i]) / 100f0)
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
        eq = veq[sp]
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call (DVE ⇒ no logs)
        # em/sitset.f VOLEQDEF: on Custer (IFOR 2, forest 108 — also the not-found default) PP gets the Region-2
        # Black Hills 203FW2W122 instead of I00FW2W122; every other species/forest pair is forest-independent
        # (live tables for 102/108/109/111/112/115 compared). FVS still passes REGN=KODFOR/100=1 to VOLINIT.
        (sp == 10 && Int(s.plot.forest_idx) == 2) && (eq = "203FW2W122")
        # vols.f:132,150-151: BARK=BRATIO(ISPC,DBH_start,H) before `D=D+DG(I)/BARK` ⇒ projected cycles use the stashed
        # start-of-cycle bark (t.vol_bark) for the merch tops / DBTBH / CFTOPK; grown-DBH bark at cycle 0 / dead records.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : em_bratio(sp, d)
        bfmax = 0f0                                      # BFMAX (fvsvol.f:484) where the board call's TVOL(1) differs
        if startswith(eq, "I") || eq[4:6] == "FW2"   # conifers — Flewelling FW2 (same as KT)
            tcf, mcf, bf, htcf, htbf = west_fw2_natcrs(eq, d, h, c, sp, htb; bark = bark, iregn = 1,
                                                       lbf = lbf, lft = lft)   # SF_HS merch top + HT1PRD → HT2TD
            d >= dbhmin && (t.merch_top_cf[i] = htcf)
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(tcf, 0f0)
            mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
            bf  = d >= bfmind ? max(bf, 0f0) : 0f0
        elseif length(eq) >= 6 && eq[4:6] == "DVE"   # non-conifers — DVEW woodland
            # R1KEMP's KLASS needs LIVEDEAD (r1kemp.f:252-262: em/vols.f:136-140 'D' for a dead record ⇒ cubic minimum 1.6,
            # not 2.4: MEASURED FVSem_g16 684750664126144 cycle-0 dead AS D6.1 H35 VMAX 2.2993605). MCF is gated at DBHMIN
            # for every equation (fvsvol.f:505: MEASURED FVSem_up 1806683137290487 OH D4.7-6.7 MCuFt 0).
            v = nvel_dve(eq, d, h; live = i <= t.n, fclass = nvel_formclass(s, sp, d))
            tcf = max(v.v1, 0f0)
            mcf = d >= dbhmin ? max(v.v4 + v.v7, 0f0) : 0f0
            bf = 0f0
            if d >= bfmind
                vb = nvel_dve(eq, d, h; board = true, live = i <= t.n, fclass = nvel_formclass(s, sp, d))
                bf = max(vb.v2, 0f0); bfmax = vb.v1
            end
        else
            tcf = 0f0; mcf = 0f0; bf = 0f0
        end
        # em/vols.f:194-196,390-391: NATCRS ends with CTKFLG=BTKFLG=.TRUE. (fvsvol.f:531-532) for every equation,
        # DVE included ⇒ a top-killed (TKILL) woodland tree takes the CFTOPK/BFTOPK trim on its NORMHT volumes too
        # (MEASURED EM 684750664126144 cycle-0 dead AS D6.1 TruncHt 26: live TCuFt 2.2533, untrimmed jl 2.4).
        bfok = west_bf_ok(c, sp, d)                      # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        if t.trunc[i] > 0 && tcf > 0f0 && h >= 4.5f0
            vmax = tcf
            lv_note!(s.scratch, i, vmax, bark, h)
            tcf, mcf = cr_cftopk(tcf, mcf, d, h, vmax, bark, Int(t.trunc[i]), merch.stmp[sp], merch.topd[sp])
            bfok && (bf = cr_bftopk(bf, d, h, bfmax == 0f0 ? vmax : bfmax, bark, Int(t.trunc[i]), merch.bfstmp[sp], merch.bftopd[sp]))
        end
        t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = mcf
        t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = bfok ? max(bf, 0f0) : 0f0
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end

"""
    em_nocut_cuft(s, sp, d, h) -> (tcf, mcf)

EM NATCRS total and merchantable cubic on the given DBH/height with NO top-kill (FMSVOL/FMSVL2 call NATCRS
with XHT=−1 ⇒ LTKIL=F ⇒ no CFTOPK) — the same VOL(1)/VOL(4)+VOL(7) equations as `compute_volumes_em!`:
FW2 conifers ⇒ `cr_fw2_vol(iregn=1)` (PP on Custer ⇒ 203FW2W122; MCF gated at DBHMIN 6 LP / 7 else), DVE
hardwoods ⇒ R2OLDV aspen / R1KEMP / R1ALLEN (MCF = TCF at DBH ≥ 7).
"""
function em_nocut_cuft(s::StandState, sp::Int, d::Float32, h::Float32)::NTuple{2,Float32}
    (d < 1f0 || h <= 0f0 || sp < 1 || sp > length(s.species.vol_eq)) && return (0f0, 0f0)
    eq = s.species.vol_eq[sp]
    (sp == 10 && Int(s.plot.forest_idx) == 2) && (eq = "203FW2W122")
    if startswith(eq, "I") || eq[4:6] == "FW2"
        # the same NATCRS as VOLS: the merch top from the SF_HS Newton (MEASURED FVSem_g16 3087467010690 2008 FMCRBOUT, PP
        # D9.2199 H39.4966 MCF 5.5 live; the bisection merch top gave 5.8 ⇒ Aboveground_Merch_Live 11.94876 vs 11.94416).
        # NATCRS's CF call on the species' (VOLUME-changed) TOPD/STMP, MCF gated on DBHMIN (was hard-wired 4.5/1/7|6)
        c = s.control; c.merch_init || init_merch_standards!(s); tpd = c.sp_top_diam[sp]
        v = cr_fw2_vol(eq, d, h; bark = em_bratio(sp, d), topd = tpd, bftopd = tpd, stump = c.sp_stump_ht[sp], iregn = 1,
                       sf_hs = true)
        dbhmin = c.sp_dbh_min[sp]
        return (max(v[1], 0f0), d >= dbhmin ? max(v[4] + v[7], 0f0) : 0f0)
    elseif length(eq) >= 6 && eq[4:6] == "DVE"
        v = nvel_dve(eq, d, h; fclass = nvel_formclass(s, sp, d))
        return (max(v.v1, 0f0), d >= s.control.sp_dbh_min[sp] ? max(v.v4 + v.v7, 0f0) : 0f0)   # fvsvol.f:505 DBHMIN gate
    end
    return (0f0, 0f0)
end

"""
    em_snag_bole_cuft(s, sp, d, h) -> Float32

EM snag bole volume FMSVOL (em/fmsvol.f, non-eastern branch): `VOL2HT = MAX(0.005454154·H, TCF)`, TCF = the EM
total cubic (NATCRS) on the snag's DBH/height with no top-kill (XHT=−1 ⇒ LTKIL=F ⇒ no CFTOPK) — the same VOL(1)
equations as `compute_volumes_em!`: FW2 conifers ⇒ `cr_fw2_vol(iregn=1)[1]` (PP on Custer ⇒ 203FW2W122), DVE
hardwoods ⇒ R2OLDV aspen / R1KEMP / R1ALLEN cubic. Used for input snags (FMSADD), mortality and fire snags.
Without it EM fell through the R8-Clark path (0 for NVEL codes) ⇒ input snags booked the Jenkins whole-tree
(2012 Standing_Snag_ge3 19.96 vs live 12.38) and mortality snags the cone floor.
"""
function em_snag_bole_cuft(s::StandState, sp::Int, d::Float32, h::Float32)::Float32
    h <= 0f0 && return 0f0                       # D<1 ⇒ NATCRS TCF=0 ⇒ VOL2HT = the cone X (not 0)
    return max(0.005454154f0 * h, em_nocut_cuft(s, sp, d, h)[1])
end

"""
    em_snag_vol_at(s, sp, d, htd, htcur) -> Float32

EM FMSVOL(II, XHT=HTIH) (em/fmsvol.f): the snag's death-form tree (DBHS, HTDEAD) through NATCRS, then CFTOPK at
IHT = INT(XHT·100) — the fat lower bole below the broken top, NOT a short (d, htcur) tree — and
VOL2HT = MAX(0.005454154·HTDEAD, TCF). Every equation takes the CFTOPK trim (fmsvol.f:139-140 `CTKFLG .AND. LTKIL`;
NATCRS returns CTKFLG=.TRUE. for DVE too, fvsvol.f:531), not only the FW2 conifers.
"""
function em_snag_vol_at(s::StandState, sp::Int, d::Float32, htd::Float32, htcur::Float32)::Float32
    htd <= 0f0 && return 0f0                     # D<1 ⇒ NATCRS TCF=0 ⇒ VOL2HT = the cone X (not 0)
    x = 0.005454154f0 * htd
    tcf, mcf = em_nocut_cuft(s, sp, d, htd)
    if htcur < htd && tcf > 0f0
        tcf, _ = cr_cftopk(tcf, mcf, d, htd, tcf, em_bratio(sp, d), unsafe_trunc(Int, htcur * 100f0), 1f0, 4.5f0)
    end
    return max(x, tcf)
end

# em/fmvinit.f:180-420 HTX(I,1:4) per species (snag height-loss multiplier; equals FALLX for every EM species).
const EM_FM_HTX = Float32[0.9, 0.9, 0.9, 1.0, 1.0, 1.0, 1.1, 1.1, 1.1, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
