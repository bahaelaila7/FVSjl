# =============================================================================
# volume.jl (utah) — UT volume (ut VEQNNC). Chunk 8. Three families, all reused:
#   400/402MATW → R4 Matney taper (r4vol_volumes/r4vol_board, same as TT)
#   407FW2W     → Flewelling FW2 (cr_fw2_vol, same as KT/EM; BS/ES only)
#   400/300DVEW → Chojnacky INT-339 D2H woodland (r4d2h_vol1, same as TT; PJ species)
# Merch standards (ut/grinit.f): TOPD=6, DBHMIN=8 (sp7 LP=7), BFTOPD=6, BFMIND=8 (sp7=7).
# =============================================================================

# R3D2HV (volume/NVEL/r3d2hv.f): Region-3 woodland D2H. UT routes geocode-300 DVEW here (dvest.f:71).
# UT's only 300DVEW species is GO (300DVEW800 → oak). FCLASS=FRMCLS default 80 ≠ 1 ⇒ MSTEM/"multistem"
# branch; PROD='02' (fvsvol.f:184) ⇒ UNT=3 ⇒ VOL(1)=VOL(4)=GCUFT4 (entire = merch cubic). DBH<1 ⇒ 0;
# DBH≤3 ⇒ 0.1 floor (r3d2hv.f:441-442). Returns VOL(1). Bit-exact match to live GO 0.1-floor saplings.
@inline function r3d2hv_vol1(eq::AbstractString, d::Float32, h::Float32)::Float32
    d < 1f0 && return 0f0
    code = strip(eq)[8:10]
    d2h = d * d * h
    if code == "800"          # Oaks (INT-391 Juniper/Pinyon/Oak/Mesquite; VOLEQ(2:3)="00")
        d <= 3f0 && return 0.1f0
        d2ha = d2h / 1000f0
        g = d2ha <= 4f0 ? -0.028f0 + 1.9545f0 * d2ha + 0.1400f0 * d2ha * d2ha :
                           6.691f0 + 1.9545f0 * d2ha - 17.918f0 / d2ha
        return max(g, 0f0)
    end
    return 0f0
end

function compute_volumes_ut!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; c = s.control
    utmerch = west_merch(c)
    # Merch standards = the per-species VOLUME/BFVOLUME-changed copies (ut/grinit.f TOPD/BFTOPD 6, STMP/BFSTMP 1,
    # DBHMIN/BFMIND 8 — LP 7): fvsvol.f CF call MTOPP=TOPD, BF call MTOPP=BFTOPD/STUMP=BFSTMP, MCF gated D ≥ DBHMIN, BBFV
    # D ≥ BFMIND, ie/vols.f:351-363 board gate, CFTOPK/BFTOPK on the same standards. (Was hard-wired 6/1/8.)
    # vols.f:86-90 zeroes HT2TD for every record; NATCRS refills it from the FW2 PROFILE/MERLEN HT1PRD (fvsvol.f:
    # 337-339 cubic, 484-487 board). R4VOL (MATW) and DVE leave HT1PRD at its input 0.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    htb = zeros(Float32, 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        eq = veq[sp]; se = strip(eq); mdl = length(se) >= 7 ? se[4:6] : "   "
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call (DVE ⇒ no logs)
        # ut/vols.f:132,150-151: BARK=BRATIO(ISPC,D,H) with D=DBH(I) BEFORE `D=D+DG(I)/BARK`, so a projected cycle's
        # volumes use the START-of-cycle bark (stashed vol_bark); the grown-DBH bark only at cycle 0 / dead records.
        # It sets the merch top MTOPS=TOPD [×BARK until FVS abe179c7] (fvsvol.f:172) — e.g. PP D9.90 (D_start 8.30) merch 5.1 → live 5.4.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : ut_bratio(s.coef.species, sp, d)
        dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
        bfok = west_bf_ok(c, sp, d)                  # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        # Top-killed trees: full cubic (VMAX) uses the NORMAL height (norm_ht), then r4_topkill trims (see TT).
        hv = (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) ? Float32(t.norm_ht[i]) / 100f0 : h
        if mdl == "MAT"
            tcf, mcf = r4vol_volumes(eq, d, hv, c.sp_top_diam[sp], 0f0; logs = lft)
            mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
            bf = (d >= bfmind && bfok) ? r4vol_board(eq, d, hv, c.sp_bf_topd[sp], 0f0; logs = lbf) : 0f0
            tcf, mcf, bf = r4_topkill(t, i, sp, d, hv, bark, max(tcf, 0f0), mcf, bf, utmerch; sc = s.scratch)
            t.cuft_vol[i] = max(tcf, 0f0); t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = max(bf, 0f0)
        elseif mdl == "FW2"
            tcf, mcf, bf, htcf, htbf = west_fw2_natcrs(eq, d, hv, c, sp, htb; bark = bark, iregn = 4,
                                                       lbf = lbf, lft = lft)
            d >= dbhmin && (t.merch_top_cf[i] = htcf)
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(tcf, 0f0)
            mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
            bf  = (d >= bfmind && bfok) ? max(bf, 0f0) : 0f0
            tcf, mcf, bf = r4_topkill(t, i, sp, d, hv, bark, tcf, mcf, bf, utmerch; sc = s.scratch)
            t.cuft_vol[i] = max(tcf, 0f0); t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = max(bf, 0f0)
        else                                                 # DVE woodland — dvest.f geocode dispatch
            # geocode '3' → Region-3 R3D2HV (GO); '4' → Region-4 R4D2H (PJ). (dvest.f:71/86)
            # ut/vols.f:57-58,190-193: a top-killed record's NATCRS call takes H = NORMHT, and NATCRS returns CTKFLG=.TRUE.
            # with VMAX = TCF for every equation (fvsvol.f:509-531) — the DVE woodland included — so CFTOPK trims TCF/MCF
            # to the break as for MAT (MEASURED FVSut_g16 286785821489998 2013: UJ D11.3 HT 7 NORMHT 8.29 ITRUNC 6 TCuFt
            # 1.781 live, jl 1.538 at HT untrimmed; UJ D8.6 HT 10 NORMHT 10.05 ITRUNC 9 1.2416 live, jl 1.2440).
            vol1 = se[1] == '3' ? r3d2hv_vol1(eq, d, hv) : r4d2h_vol1(eq, d, hv)
            tcf = max(vol1, 0f0); mcf = d >= dbhmin ? tcf : 0f0
            tcf, mcf, _ = r4_topkill(t, i, sp, d, hv, bark, tcf, mcf, 0f0, utmerch; sc = s.scratch)
            t.cuft_vol[i] = max(tcf, 0f0)
            t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0
        end
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end
