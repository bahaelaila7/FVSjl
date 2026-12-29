# =============================================================================
# volume.jl (westsierra) — WS volume (ws VEQNNC). Chunk 8. R5 California, forest 500.
#
# WS VEQNNC (dumped from FVSws_g16 wst01 sitset VOLEQDEF): conifers = "500WO2W<fia>" (R5 Wensel/Krumland
# taper, r5tap.f) ; hardwoods/woodland = "500DVEW<fia>" (R5 California hardwood D²H, r5harv.f). These are the
# SAME two profile kernels NC/Klamath ported (nc_r5tap_dib taper + nc_r5harv_vol). WS reuses the shared
# R5TAP taper (nc_r5tap_dib) + the R6/R3 log-bucking helpers (nc_wo2w_merch, _fw2_board, _fw2_tcubic).
#
# ★★ MEASURE CATCH (fvsvol.f:168-205 + grinit.f:160-170, PROVEN vs FVSws_g16 per-tree MCF/BBFV dump):
#   the R5 merch TOP DIAMETERS are NOT a fixed 6" — they are TOPD/BFTOPD (DOB) × BRATIO (species bark, DIB):
#     • cubic merch VOL(4):  top = TOPD(=4.5) as is (fvsvol.f TOPDIAM=TOPD; ×BARK dropped by FVS abe179c7)
#     • board  Scribner VOL(2): top = BFTOPD(=6.0) as is (fvsvol.f MTOPP=BFTOPD; abe179c7)
#   e.g. SP(bark 0.8863): cubic 4.5·0.8863=3.99, board 6.0·0.8863=5.318. Using a flat 6" top under-counts
#   merch ~50% on small trees. Merch bucking rules = R3/R5 (mrules REGN 5): OPT=22, EVOD=2, MAXLEN=16,
#   MINLEN=2, TRIM=0.5, MERCHL=8, STUMP=1. Gates (grinit.f): DBHMIN=7 (MCF=0 below), BFMIND=10 (board=0).
#   SPFLG=0 on wst01 ⇒ MCF=VOL(4) only (no VOL(7) topwood). MEASURED bit-exact vs FVSws_g16 gated MCF/BBFV.
# =============================================================================

# ws/sitset.f VEQNNC (dumped from FVSws_g16), index = ISPC.
const WS_VOL_EQ = String[
  "500WO2W117","500WO2W202","500WO2W015","500DVEW212","500WO2W081",   # SP DF WF GS IC
  "500WO2W116","500WO2W020","500WO2W122","500WO2W108","500WO2W108",   # JP RF PP LP WB
  "500WO2W117","500WO2W116","500WO2W015","500WO2W108","500WO2W108",   # WP PM SF KP FP
  "500WO2W108","500WO2W108","500WO2W108","500WO2W108","500WO2W117",   # CP LM MP GP WE
  "500WO2W108","500WO2W202","500WO2W211","500WO2W015","500DVEW060",   # GB BD RW MH WJ
  "500DVEW060","500DVEW060","500DVEW801","500DVEW805","500DVEW807",   # UJ CJ LO CY BL
  "500DVEW818","500DVEW821","500DVEW839","500DVEW631","500DVEW431",   # BO VO IO TO GC
  "500DVEW818","500DVEW981","500DVEW361","500DVEW807","500DVEW312",   # AS CL MA DG BM
  "500DVEW801","500WO2W108","500DVEW821"]                             # MC OS OH

const WS_VOL_TOPD  = 4.5f0     # grinit.f:160 TOPD  (cubic merch top DOB)
const WS_VOL_BFTOPD = 6.0f0    # grinit.f:166 BFTOPD (board top DOB)
const WS_VOL_DBHMIN = 7.0f0    # grinit.f:161 DBHMIN (cubic merch gate)
const WS_VOL_BFMIND = 10.0f0   # grinit.f:167 BFMIND (board gate)

function compute_volumes_ws!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; sd = s.coef.species; c = s.control
    # The species' VOLUME/BFVOLUME-changed standards (ws/grinit.f:159-170 defaults TOPD 4.5 / BFTOPD 6, STMP/BFSTMP 1,
    # DBHMIN 7 / BFMIND 10) drive the R5 NATCRS calls (nvel_r5_vol: CF call TOPD/STMP, BF call BFTOPD/BFSTMP), the
    # DBHMIN/BFMIND gates (fvsvol.f:503-520), the ie/vols.f:351-363 board gate and CFTOPK/BFTOPK. (Was the grinit
    # constants WS_VOL_*.)
    merch = west_merch(c)
    # vols.f:86-90 zeroes HT2TD for every record; NATCRS stores the WO2W MERLEN HT1PRD (profile.f:342): the cubic
    # call's if D ≥ DBHMIN, the board call's if D ≥ BFMIND. R5HARV (DVE) sets none.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    htb = zeros(Float32, 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        if d < 1f0 || sp < 1 || sp > 43
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        eq = WS_VOL_EQ[sp]
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call (DVE ⇒ no logs)
        hv = (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) ? Float32(t.norm_ht[i]) / 100f0 : h
        # vols.f:150 BARK=BRATIO(ISPC,D,H) is taken at the START-of-cycle DBH (before D=D+DG/BARK) — the stashed
        # vol_bark; the grown-DBH bark only at cycle 0 / for dead records.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : ws_bratio(sd, sp, d)                       # DIB/DOB (fvsvol BARK=BRATIO)
        dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
        tcf, mcf, bf = nvel_r5_vol(eq, d, hv, bark, c, sp; ht2td = htb, log_bf = lbf, log_ft3 = lft)
        d >= dbhmin && (t.merch_top_cf[i] = htb[1])
        d >= bfmind && (t.merch_top_bf[i] = htb[2])
        d >= dbhmin || (mcf = 0f0)
        bfok = west_bf_ok(c, sp, d, i)                      # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        (d >= bfmind && bfok) || (bf = 0f0)
        # vols.f CFTOPK/BFTOPK: a broken/killed top's NORMHT volume is trimmed back to the break. It was missing
        # (measured vs FVSws_g16 treelist: DF trc49 D16.7 jl 53.8 vs live 42.5 cuft; SP trc56 50.0 vs 43.1).
        tcf, mcf, bf = r4_topkill(t, i, sp, d, hv, bark, tcf, mcf, bf, merch; sc = s.scratch)
        t.cuft_vol[i] = max(tcf, 0f0)
        t.merch_cuft_vol[i] = max(mcf, 0f0)
        t.saw_cuft_vol[i] = 0f0
        t.bdft_vol[i] = max(bf, 0f0)
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end
