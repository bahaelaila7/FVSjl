# =============================================================================
# volume.jl (teton) — TT volume (chunk 8, COMPLETE). VOLEQ = 400MATW<code> (Region-4 Matney = r4vol) for
# conifers + 400DVEW/401DVEW (Chojnacky INT-339 D2H = R4D2H) for the woodland species PM/RM/MC/OH/UJ.
# Conifer cubic (total CF0 + merch CFGRS via r4vol_volumes) + board-foot Scribner (r4vol_board) validated
# bit-exact-or-cornered. Woodland R4D2H (r4d2h_vol1 below) validated per-tree BIT-EXACT vs FVStt: .sum
# MC/RM/OH bit-exact, PM/UJ ±1-2 cuft cornered (Float32 tpa/accumulation tail); NO Behre/CFTOPK trim.
# =============================================================================

# TT VOLEQ per species (ttt01.out; VOLCODE ≠ FIA — e.g. WB uses 108). geocode 400/401.
const TT_VOL_EQ = String[
    "400MATW108", "400MATW108", "400MATW202", "400DVEW133", "400MATW093", "400MATW746",
    "400MATW108", "400MATW093", "400MATW019", "400MATW122", "401DVEW065", "400DVEW066",
    "400MATW108", "400MATW108", "400MATW108", "400DVEW475", "400MATW108", "400DVEW998"]

# R4D2H (volume/NVEL/r4d2h.f): Chojnacky INT-339 D2H woodland cubic. VOL(1)=(a+b·D2H^⅓+c·MSTEM)³,
# D2H=DBH²·HTTOT (DRC=0 in the FVS call ⇒ DBH used), MSTEM=0 (FCLASS=0 ⇒ c-term drops). UJ/PM get a
# 0.1 floor for DBH<3. Returns VOL(1) (= the entire-cubic TCF; VOL(4)=VOL(1)). eq = 10-char VOLEQ.
@inline function r4d2h_vol1(eq::AbstractString, d::Float32, h::Float32; mstem::Int = 0)
    (d <= 0f0 || h <= 0f0) && return 0f0
    d2h = d * d * h
    c = fpow(d2h, 1f0 / 3f0)                                 # D2H**(1./3.) via gfortran powf (doctrine #8)
    # NB: Fortran writes `(...)**3.` — a REAL exponent ⇒ powf(x,3.0), NOT x*x*x; match via fpow(.,3f0).
    # latent bug #3 guard: the DVEW branch keys off eq chars 8:10 — a malformed <10-char VOLEQ would
    # BoundsError here. Real TT DVEW eqs are 10 chars (e.g. "401065   "); guard the untested short path.
    se = strip(eq)
    length(se) < 10 && return 0f0
    code = se[8:10]
    # r4d2h.f:54-58 MSTEM = 1 when FCLASS = 1 (single stem) else 0; the variant VOLS pass a non-1 form class (MSTEM 0 ⇒
    # every `k·MSTEM` term adds an exact 0); FIAVBC passes FCLASS = WDLDSTEM (fvsvol.f:124).
    ms = Float32(mstem)
    if code == "064"          # Western Juniper (WJ) — r4d2h.f:63-65 (no DBH<3 floor)
        return fpow(-0.22048f0 + 0.125468f0 * c + 0.100092f0 * ms, 3f0)
    elseif code == "106"      # Pinyon Pine (PI) — r4d2h.f:101-103 (no DBH<3 floor)
        return fpow(-0.20296f0 + 0.150283f0 * c + 0.054178f0 * ms, 3f0)
    elseif code == "066"      # Rocky Mountain Juniper (RM)
        return fpow(0.02434f0 + 0.119106f0 * c, 3f0)
    elseif code == "065"      # Utah Juniper (UJ) — TT uses 401 ⇒ VOLEQ(2:3)="01" (W.CO/E.UT/WY)
        v = se[2:3] == "01" ? fpow(-0.08728f0 + 0.135420f0 * c - 0.019587f0 * ms, 3f0) :
            se[2:3] == "02" ? fpow(-0.03655f0 + 0.135689f0 * c - 0.018476f0 * ms, 3f0) :
            se[2:3] == "03" ? fpow( 0.04829f0 + 0.114358f0 * c - 0.045779f0 * ms, 3f0) :
                                     fpow(-0.13386f0 + 0.133726f0 * c + 0.036329f0 * ms, 3f0)
        return d < 3f0 ? 0.1f0 : v
    elseif code == "133"      # Single-leaf Pinyon Pine (PM)
        v = fpow(-0.14240f0 + 0.148190f0 * c - 0.016712f0 * ms, 3f0)
        return d < 3f0 ? 0.1f0 : v
    elseif code == "475"      # Curl-leaf Mtn-Mahogany (MC)
        return fpow(-0.13363f0 + 0.128222f0 * c + 0.080208f0 * ms, 3f0)
    elseif code == "998"      # Other Hardwoods (OH)
        return fpow(-0.13822f0 + 0.121850f0 * c, 3f0)
    end
    return 0f0
end

function compute_volumes_tt!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; c = s.control
    merch = west_merch(c)
    # Merch standards = the per-species VOLUME/BFVOLUME-changed copies (tt/grinit.f:102-113,142-144 TOPD/BFTOPD 6,
    # STMP/BFSTMP 1, DBHMIN/BFMIND 8 — LP 7): CF call MTOPP=TOPD, BF call MTOPP=BFTOPD (fvsvol.f:164-167/372-374), MCF
    # gated D ≥ DBHMIN, BBFV D ≥ BFMIND (fvsvol.f:503-520), ie/vols.f:351-363 board gate, CFTOPK/BFTOPK on the same
    # standards. (Was hard-wired 6/8, woodland DBHMIN 8 for every species.)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        # FVS volumes only trees with DBH ≥ 1 (measured: the FVStt volume loop never calls r4d2h for a
        # sub-inch record — a DBH-0.5 PM never reaches r4d2h, while DBH-2.0/2.5 do and take the 0.1 floor).
        # So the DVEW 0.1 floor (r4d2h.f:92/98, DBH<3) applies only to volumed trees, i.e. 1 ≤ DBH < 3.
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        eq = veq[sp]; mdl = length(strip(eq)) >= 7 ? strip(eq)[4:6] : "   "
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call (DVE ⇒ no logs)
        if mdl == "MAT"
            # TT merch cubic top = TOPD = 6.0 UNCONDITIONALLY (NOT 6·bark). TT's fvsvol.f (line 192) is a newer
            # version: "MTOPS AND TOPDIAM BOTH EQUAL THE TOPD" — no bark multiply. This DIFFERS from CI/UT whose
            # fvsvol uses MTOPS=TOPD*BARK for NFS equations (so CI/UT keep 6·bark; both bit-exact). Using 6·bark
            # here made TT small-tree MAT merch ~2-4% high (WB D=11.8: 9.70 vs live 9.30). DBHMIN=8 (sp7=7).
            dbhmin = c.sp_dbh_min[sp]
            # A top-killed tree's FULL cubic (VMAX for CFTOPK) is computed at the NORMAL predicted height
            # (norm_ht, cratet.f), not the standing/broken height — then r4_topkill trims it to the break.
            # (Large trees where norm_ht==height were unaffected; small ones like LP D7.1 norm_ht 56.7≠height 38
            # were ~13% low.) fvsvol passes HTTOT=NORMHT for TKILL trees.
            hv = (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) ? Float32(t.norm_ht[i]) / 100f0 : h
            tcf, mcf = r4vol_volumes(eq, d, hv, c.sp_top_diam[sp], 0f0; logs = lft)   # (total CF0, merch CFGRS) — bit-exact
            mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
            bfmind = c.sp_bf_dbhmin[sp]                      # board DBHMIN (BFMIND, tt/grinit.f)
            bf = (d >= bfmind && west_bf_ok(c, sp, d, i)) ?
                 r4vol_board(eq, d, hv, c.sp_bf_topd[sp], 0f0; logs = lbf) : 0f0   # BFGRS Scribner (M=1), MTOPP=BFTOPD
            # Broken/killed-top reduction (r4_topkill → CFTOPK/BFTOPK): a top-killed tree over-volumes without
            # it — this WAS the TT forest-405 .sum residual (one AF idx-11 broke at 40ft: jl 53.2 vs live 44.0
            # ⇒ +55 TCuFt; TCuFt now bit-exact). Latent in CI/UT too (same MAT/FW2 path); no-op for un-killed.
            tcf, mcf, bf = r4_topkill(t, i, sp, d, hv, tt_bratio(sp, d), max(tcf, 0f0), mcf, bf, merch; sc = s.scratch)
            t.cuft_vol[i] = max(tcf, 0f0)
            t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = max(bf, 0f0)
        else
            # DVEW (PM/UJ/RM/MC/OH) — TT woodland volume = R4D2H (Chojnacky INT-339 D2H regression,
            # volume/NVEL/r4d2h.f), routed via GROSSVOL→DVEST (region 4). VOL(1)=VOL(4)=entire cubic;
            # NO Behre trim inside NVEL's DVE path (grossvol.f:172 + dvest.f:90). fvsvol.f NATCRS then maps
            # TCF=VOL(1), MCF=(D≥DBHMIN)·VOL(4) [VOL(7)=0], SCF=0 (region-4, not R8/R9), BdFt=0 (DVE has no
            # board-foot: fvsvol.f:411 skips DVE, BFPFLG=0 for R4). DRCOB=0 passed ⇒ D2H uses DBH not DRC;
            # MSTEM = 1 for a form class of 1 only (VOLUME field 6), else the c-coefficient term drops. Earlier CR region-2 Chojnacky was ~5× high.
            # A top-killed record: tt/vols.f passes H = NORMHT to NATCRS, which returns CTKFLG=.TRUE., VMAX = TCF for the
            # DVE equations too (fvsvol.f:509-517) ⇒ vols.f's CFTOPK trims TCF/MCF to the break, as for MAT.
            hv = (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) ? Float32(t.norm_ht[i]) / 100f0 : h
            vol1 = r4d2h_vol1(eq, d, hv; mstem = nvel_formclass(s, sp, d) == 1 ? 1 : 0)
            dbhmin = c.sp_dbh_min[sp]                        # tt/grinit.f DBHMIN(I)=8 (woodland: no override)
            tcf = max(vol1, 0f0); mcf = d >= dbhmin ? tcf : 0f0
            tcf, mcf, _ = r4_topkill(t, i, sp, d, hv, tt_bratio(sp, d), tcf, mcf, 0f0, merch; sc = s.scratch)
            t.cuft_vol[i] = max(tcf, 0f0)
            t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0
        end
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end
