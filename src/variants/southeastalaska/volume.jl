# =============================================================================
# volume.jl (southeastalaska) — AK Region-10 volume (ak/sitset.f VOLEQDEF, IREGN=10). Chunk 8.
#
# AK assigns NVEL equations via VOLEQDEF(VAR='AK',IREGN=10): three families (see
# data/southeastalaska/volume_coefficients.jl). akt01 is 100% F32 (A00F32W###), the Region-10
# Flewelling 2-point profile that dispatches through the SAME NVEL PROFILE routine as the INGY/CR
# FW2 path jl already ports (cr_fw2_vol / _fw2_* kernels) — only the coefficient table (SHP_AK) and
# the bark→DBHIB conversion (FDBT_AK) are AK-specific. So this reuses the shared kernels
# (_fw2_shp_core / _fw2_sf_taper / _fw2_sf_yhat / _fw2_tcubic / _fw2_hs / _nvb_numlog / _nvb_segmnt /
# _scrib) with AK coefficients + Region-10 merch rules (mrules.f REGN.EQ.10).
#
# Merch rules (mrules.f REGN.EQ.10): COR='Y' EVOD=2 MAXLEN=16 MINLEN=8 OPT=23 STUMP=1 MTOPP=6 MTOPS=4
# TRIM=0.5 MERCHL=8 MINBFD=1. Merch top (MERLEN F-branch, profile.f:1004: SF_HS with DS=MTOPP) is the
# INSIDE-bark profile diameter = MTOPP directly (the F/Flewelling profile is inside bark — no ·bark).
#
# DVE (woodland → DVEST/R10D2H) and CUR (AD/RA → A32CURW351 R10TAP profile) are ported below.
# akt01 is 100% F32, so cyc0 is a full F32-path validation; DVE/CUR validated on synthetic all-species
# stands. VALIDATED BIT-EXACT vs live FVSak_clean akt01 TREELIST cyc0 (total + merch cubic + board).
# =============================================================================

# AK species (1..23) → internal Flewelling JSP (fwinit.f GEOCODE 'A'); 0 = not an F32 species (DVE/CUR).
# SF AF YC TA WS LS BE SS LP RC WH MH OS AD RA PB AB BA AS CW WI SU OH
const _AK_VOL_JSP = Int[34, 34, 31, 0, 0, 0, 0, 33, 34, 32, 34, 34, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

# AK species (1..23) → R10D2H equation group = the voleq(8:10) FIA code that VOLEQDEF assigns
# (MEASURED from the live FVSak_clean VOLEQHEAD table: TA/WS/LS/BE/OS=094, PB/AB/AS=375,
# BA/CW/WI/SU/OH=747). 0 = F32 (conifers) or CUR (AD/RA → A32CURW351, follow-on). These are the
# `A00DVEW###` woodland/interior species that dispatch grossvol MDL='DVE' → DVEST → R10D2H.
# SF AF YC  TA WS LS BE  SS LP RC WH MH  OS  AD RA  PB  AB  BA  AS  CW  WI  SU  OH
const _AK_DVE_GRP = Int[0, 0, 0, 94, 94, 94, 94, 0, 0, 0, 0, 0, 94, 0, 0, 375, 375, 747, 375, 747, 747, 747, 747]

# voleqdef.f R10_EQN TONEQN (FORST '05', Tongass) per AK species 1..23 — the equation id FVS_InvReference reports as
# CFVolEq/BFVolEq (FORST '04' Chugach swaps SF/AF/LP/RC/MH to A01DEMW000 and YC to A00DVEW094 — see _ak_forst04).
const AK_INVREF_VOLEQ = String[
    "A00F32W260", "A00F32W260", "A00F32W042", "A00DVEW094", "A00DVEW094", "A00DVEW094", "A00DVEW094", "A00F32W098",
    "A00F32W260", "A00F32W242", "A00F32W260", "A00F32W260", "A00DVEW094", "A32CURW351", "A32CURW351", "A00DVEW375",
    "A00DVEW375", "A00DVEW747", "A00DVEW375", "A00DVEW747", "A00DVEW747", "A00DVEW747", "A00DVEW747"]

# f_alaska.f:82-96 F(10:47,4)
const _AK_VOL_F4 = (0.57392551e+00, 0.52192881e+00, 0.72540826e-03, -0.36763113e+01, 0.27363686e+00, -0.27523803e+00, 0.0, 0.0,
    0.64635211e+03, -0.27845408e+03, 0.80008578e+03, 0.61787943e+00, 0.19381343e+01, 0.83437003e-01, 0.16607331e-01, 0.39548950e+01,
    -0.23516392e+01, 0.81537829e+01, -0.13385701e+01, 0.7e+01, 0.11598864e+02, -0.26234962e+01, -0.18689695e+01, 0.10535631e-01,
    0.16926399e+01, -0.22896149e+00, -0.61712415e+00, 0.14818512e+00, 0.64572326e+03, -0.25009909e+03, 0.13805138e+03,
    -0.13979034e+03, 0.46307044e+00, 0.22407584e+01, 0.0, 0.10050000e+01, -0.36363974e+00, -0.38757500e+01)

# JSP → F-coefficient column (31=YC/F1, 32=RC/F2, 33=spruce/F3, 34=spruce+hemlock share/F3).
@inline function _ak_vol_fcoef(jsp::Int)
    jsp == 31 && return _AK_VOL_F1
    jsp == 32 && return _AK_VOL_F2
    (jsp == 35 || jsp == 36) && return _AK_VOL_F4              # A02 spruce / hemlock (second growth)
    return _AK_VOL_F3          # jsp 33, 34
end

# NOTE on bark: FVS does NOT use the NVEL FDBT_AK bark for the F32 profile — the volume driver passes
# DBT_USER = DBHOB−DBHOB·BRATIO(ISPC) from the AK VARIANT bark (ak/bratio.f, = ak_bratio), so SF_SHP's
# `IF(DBT_USER.LE.0.)FDBT_AK` branch is bypassed. MEASURED bit-exact vs live SF2PT DBH_IB: DBHIB =
# D·ak_bratio(sp,d) for YC/SS/LP/WH/MH/RC (e.g. SS D5.8 → 5.16169; FDBT_AK would give 5.517, wrong).
# So the profile is scaled to — and the merch tops converted with — the AK variant bark, not FDBT_AK.

# AK merch standards (setcubicdflts.f, VARACD 'AK', AKMERCHCAT by KODFOR). akt01 KODFOR=1005 → CAT 3:
#   DBHMIN=9, TOPD=7 (cubic top), SCFMIND=9, SCFTOPD=7 (board top), STMP=1, SCFSTMP=1.
# The cubic/board merch tops are OUTSIDE-bark diameters converted to the inside-bark profile via ·bark
# (bark = DBHIB/DBHOB from FDBT_AK), matching CI's validated FW2 merch (cr_fw2_vol topd·bark). Bucking
# uses the Region-10 NUMLOG/SEGMNT rules (mrules.f REGN.EQ.10).
const _AK_VOL_DBHMIN = 9.0f0   # min DBH for cubic merch (cfvol.f:150 D<DBHMIN ⇒ not merch)
const _AK_VOL_TOPD   = 7.0f0   # cubic merch top diameter (outside bark)
const _AK_VOL_SCFMIND = 9.0f0  # min DBH for board feet
const _AK_VOL_SCFTOPD = 7.0f0  # board merch top diameter (outside bark)
const _AK_VOL_STUMP = 1.0f0
const _AK_VOL_MINLEN = 8.0f0
const _AK_VOL_MAXLEN = 16.0f0
const _AK_VOL_MERCHL = 8.0f0
const _AK_VOL_TRIM = 0.5f0
const _AK_VOL_OPT = 23
const _AK_VOL_EVOD = 2

# NVEL region the AK volume driver hands VOLINIT (fvsvol.f:89-95): IREGN = KODFOR/100 (KODFOR ≤ 10000), FORST =
# its last two digits — NOT the IREGN=10 / FORST '05'|'04' that ak/sitset.f:154-160 substitutes ONLY for its
# VOLEQDEF equation-number lookup. So the equations (A00F32W###, A32CURW351, A00DVEW###, A01DEMW000) are the
# Region-10 ones on every AK forest, but the merchandising rules (mrules.f, called from profile.f:127) and the
# region-gated profile.f/volinit.f branches follow the forest's own region:
#   KODFOR 1004/1005 (1002/1003 remap) → REGN 10    mrules.f:398  COR 'Y', MINLEN 8, OPT 23
#   KODFOR 703/713/720                 → REGN 7     mrules.f:321  COR 'N', MINLEN 2, OPT 23; profile.f:485/496
#   KODFOR 74xx / 81xx                 → REGN 74/81 mrules.f ELSE COR 'Y', MINLEN 2, OPT 22
# (EVOD 2, MAXLEN 16, TRIM .5, MERCHL 8, MINBFD 1 in all three.) FIA AK plots on the Olympic peninsula carry
# LOCATION 703 (WA, region 7): live FVS_TreeList BdFt 48/58/122/176/235 (COR 'N' whole board feet) where the
# REGN-10 port gave 50/60/140/170/230 (decimal-C ×10) — FIA 44962796020004 2011 MCuFt 4787 vs 4692.
@inline function _ak_vol_region(kodfor::Integer)
    k = Int(kodfor)
    iregn = k > 10000 ? k ÷ 10000 : k ÷ 100                 # fvsvol.f:89-95
    iregn == 10 && return (r10 = true,  r7 = false, cor = 'Y', minlen = 8f0, opt = 23)
    iregn == 7  && return (r10 = false, r7 = true,  cor = 'N', minlen = 2f0, opt = 23)
    return (r10 = false, r7 = false, cor = 'Y', minlen = 2f0, opt = 22)   # mrules.f default (ELSE) rules
end
const _AK_RG10 = _ak_vol_region(1005)

# AK merch bucking (profile.f MERLEN→NUMLOG/SEGMNT→GETDIB). Returns (VOL4 merch cubic, VOL2 Scribner
# board, or (0,0) if not merch). `mtop` = inside-bark merch top (= TOPD·bark). Faithful to profile.f:
#  • F3/A32 MINLEN reset (line 367-372): N16SEG=INT(LMERCH/(MAXLEN+TRIM)); if odd, MINLEN=2 (else mrules MINLEN:
#    8 in REGN 10, 2 in REGN 7 and the default rules).
#  • GETDIB: per-log endpoint DIB is raw dibat; the top log's DIB is forced ≥ MTOPP; LOGDIA(,1)=inch
#    class (INT, +1 if frac>0.501) for cubic; LOGDIA(,2)=raw (INT-floored) for the 32-ft board.
#  • VOL(4) cubic (line 573-587): butt = dib-class at 4.5; Σ ANINT(.00272708·(DIBL²+DIBS²)·LEN·10)/10.
#  • VOL(2) board (line 464-542, 32-ft rule for VOLEQ(4:5)='F3' / VOLEQ(2:3)='32'): pair 16-ft logs into 32-ft,
#    DIB=INT(raw small-end of the pair's top), LEN=LOGLEN(2k)+LOGLEN(2k-1), LOGV=SCRIB(DIB,LEN,COR); odd top log
#    kept as a 16-ft. fvsvol.f passes HTLOG=0, so the line-497 REGN-10/HTLOG-32 branch is never taken and the pair
#    volume is PRORATED into the two 16-ft halves (line 520-538) — the halves sum back to the pair LOGV exactly
#    (SCRIB returns whole numbers): REGN 7 ANINT(LV/2)+(LV−ANINT(LV/2)) = LV, COR 'N' ⇒ no ×10; other regions
#    ANINT(LV·R)+ANINT(LV−ANINT(LV·R)) = LV, COR 'Y' ⇒ ×10. Odd top log: REGN 7 with LENGTH<16 ⇒ 0 (line 485).
function _ak_buck_lm(dibat, lmerch::Float32, mtop::Float32, stump::Float32, rg = _AK_RG10;
                     log_bf = nothing, log_ft3 = nothing, intl = nothing, l32::Bool = true)
    # `l32` = profile.f:368 (VOLEQ(4:5) 'F3', or VOLEQ(2:3) 61/62/32); else 16-ft board logs and no MINLEN reset
    lmerch < _AK_VOL_MERCHL && return (0f0, 0f0)
    n16 = trunc(Int, lmerch / (_AK_VOL_MAXLEN + _AK_VOL_TRIM))   # F3/A32 reset (pre-SEGMNT LMERCH)
    n16 > 20 && return (0f0, 0f0)                                # profile.f:377 ERRFLAG 12
    minlen = l32 && isodd(n16) ? 2.0f0 : rg.minlen
    numseg = _nvb_numlog(rg.opt, _AK_VOL_EVOD, lmerch, _AK_VOL_MAXLEN, minlen, _AK_VOL_TRIM)
    numseg == 0 && return (0f0, 0f0)
    loglen, numseg = _nvb_segmnt(rg.opt, _AK_VOL_EVOD, lmerch, _AK_VOL_MAXLEN, minlen, _AK_VOL_TRIM, numseg)
    numseg == 0 && return (0f0, 0f0)
    # per-log endpoint raw DIBs (GETDIB TAPERMODEL); butt = dib at 4.5; top log forced ≥ MTOPP
    rawdib = zeros(Float32, numseg + 1)
    rawdib[1] = dibat(4.5f0)
    ht2 = stump
    @inbounds for i in 1:numseg
        ht2 += _AK_VOL_TRIM + loglen[i]
        rawdib[i + 1] = dibat(ht2)
    end
    rawdib[numseg + 1] < mtop && (rawdib[numseg + 1] = mtop)
    # VOL(4) cubic: inch-class DIBs, per-log Smalian, 0.1-rounded
    dibl = _fw2_dclass(rawdib[1]); vol4 = 0f0
    @inbounds for i in 1:numseg
        dibs = _fw2_dclass(rawdib[i + 1])
        logv = 0.00272708f0 * (dibl * dibl + dibs * dibs) * loglen[i]
        lv4 = floor(logv * 10f0 + 0.5f0) / 10f0
        vol4 += lv4
        log_ft3 === nothing || push!(log_ft3, (dibs, lv4))   # ECVOL: (LOGDIA(I+1,1), LOGVOL(4,I))
        intl_add!(intl, dibs, loglen[i])     # profile.f:447-449 VOL(10): the 16-ft logs, not the 32-ft pairs
        dibl = dibs
    end
    mult = rg.cor == 'Y' ? 10f0 : 1f0
    vol2 = 0f0
    if !l32                                                 # profile.f:432-442, 16-ft logs on LOGDIA(I+1,1)
        @inbounds for i in 1:numseg
            dcl = _fw2_dclass(rawdib[i + 1]); lv = _scrib(dcl, loglen[i], rg.cor) * mult
            vol2 += lv
            log_bf === nothing || push!(log_bf, (dcl, lv))
        end
        return (vol4, vol2)
    end
    # VOL(2) board: 32-ft-log Scribner (pairs of 16-ft logs); DIB=INT(raw), LEN=pair sum
    @inbounds for i in 2:2:numseg
        dib = Float32(floor(rawdib[i + 1]))                 # INT(LOGDIA(I+1,2))
        len = loglen[i] + loglen[i - 1]
        vol2 += _scrib(dib, len, rg.cor) * mult
    end
    if isodd(numseg)                                        # top 16-ft log
        dib = Float32(floor(rawdib[numseg + 1]))
        len = loglen[numseg]
        (rg.r7 && len < 16f0) || (vol2 += _scrib(dib, len, rg.cor) * mult)   # profile.f:485 REGN 7 short top log = 0
    end
    log_bf === nothing || _ak_bf_logs!(log_bf, rawdib, loglen, numseg, rg)
    return (vol4, vol2)
end
# `stump` = the NATCRS call's STUMP (STMP cubic / BFSTMP board, fvsvol.f:164/371; mrules.f REGN 10 keeps a passed > 0).
_ak_buck(dibat, h::Float32, mtop::Float32; hs_solver = nothing, rg = _AK_RG10, log_bf = nothing, log_ft3 = nothing,
         intl = nothing, stump::Float32 = _AK_VOL_STUMP, l32::Bool = true) =
    _ak_buck_lm(dibat, (hs_solver === nothing ? _fw2_hs(dibat, mtop, h) : hs_solver(mtop)) - stump,
                mtop, stump, rg; log_bf = log_bf, log_ft3 = log_ft3, intl = intl, l32 = l32)

# ECVOL board logs of the F32 profile (profile.f:433-541, FVS passes HTLOG=0 ⇒ never the REGN-10 HTLOG=32 return):
# LOGVOL(1,I) first holds the 16-ft Scribner on LOGDIA(I+1,1) (×10 if COR='Y', else ANINT); each 32-ft pair's
# SCRIB(INT(raw DIB), len pair) is then prorated back onto its two 16-ft logs — REGN 7 halves it (ANINT), otherwise by
# the 16-ft ratio R = top/(top+bot) (INT if R = 0.5 else ANINT, ≥1; the butt gets ANINT(V32 − top), both ×10 if 'Y');
# an odd top log takes its own 32-ft-pass value. ECVOL keeps LOGVOL(1,I) only when > 0 (ecvol.f), which the
# per-log ANINT(V32 − top) can make ≤ 0 — so a non-positive log is stored as 0 and ends ECHARV's log walk.
function _ak_bf_logs!(logs, rawdib::Vector{Float32}, loglen, numseg::Int, rg)
    anint(x) = Float32(round(x, RoundNearestTiesAway))
    cy = rg.cor == 'Y'
    dcl = Float32[_fw2_dclass(rawdib[i + 1]) for i in 1:numseg]                  # LOGDIA(I+1,1)
    lv = Float32[(v = _scrib(dcl[i], loglen[i], rg.cor); cy ? v * 10f0 : anint(v)) for i in 1:numseg]
    @inbounds for i in 2:2:numseg
        v32 = _scrib(Float32(floor(rawdib[i + 1])), loglen[i] + loglen[i - 1], rg.cor)   # LOGVOL32(LCNT)
        if rg.r7
            lv[i - 1] = anint(v32 / 2f0); lv[i] = v32 - lv[i - 1]
        else
            top = lv[i]; bot = lv[i - 1]; r = top / (top + bot)
            lv[i] = r == 0.5f0 ? Float32(trunc(v32 * r)) : anint(v32 * r)
            lv[i] <= 0f0 && (lv[i] = 1f0)
            lv[i - 1] = anint(v32 - lv[i])
            cy && (lv[i - 1] *= 10f0; lv[i] *= 10f0)
        end
    end
    if isodd(numseg)
        len = loglen[numseg]
        v32 = (rg.r7 && len < 16f0) ? 0f0 : _scrib(Float32(floor(rawdib[numseg + 1])), len, rg.cor)
        lv[numseg] = cy ? v32 * 10f0 : v32
    end
    @inbounds for i in 1:numseg
        push!(logs, (dcl[i], lv[i] > 0f0 ? lv[i] : 0f0))
    end
    return logs
end

# f_alaska.f SHP_AK: the SHP_OT model form (same U1..U9 → R1..R5/A3/RHI1/RHI2/RHC tail, no lodgepole branch), but
# DMEDIAN and DFORM are declared REAL*4 there (REAL*8 in SHP_OT): DMEDIAN = F10·(HT−4.5)**(F11+F12·HT) is rounded to
# single, DFORM = DBHIB/DMEDIAN − 1.0D0 is a SINGLE division widened for the double subtract, then rounded to single.
# Through the shared double kernel RFLW(2)/RFLW(4) came out 1 ULP off (RC 10.5"/50': 3F164684/3F473A3F vs live
# 3F164685/3F473A40) ⇒ TAPCOE/F off ⇒ SF_HS merch-top height (FVS_TreeList Ht2TD) 24.78582 vs 24.785955.
function _ak_shp_core(f, d::Float32, h::Float32)
    @inline ff(i) = f[i - 9]
    H = Float64(h); lnH = Float64(flog(h))
    dmedian = Float32(ff(10) * dpow(Float64(h - 4.5f0), ff(11) + ff(12) * H))
    dform = Float64(Float32(Float64(d / dmedian) - 1.0))
    D = Float64(d)
    u7 = ff(13) + ff(14) * lnH + ff(15) * dform
    u9t = clamp(ff(18) + ff(19) * lnH + ff(20) * dform, -7.0, 7.0)
    u9 = ff(16) * dexp(u9t) / (1.0 + dexp(u9t))
    u8 = ff(21) + ff(22) * H + ff(23) * lnH + ff(24) * dform
    u1 = ff(25) + ff(26) * lnH + ff(27) * dform + ff(28) * dform * lnH
    u2 = ff(29) + ff(30) * dform + ff(31) * lnH + ff(32) * dform * lnH + ff(33) * D
    u3 = ff(34) + ff(35) * dform + ff(36) * lnH + ff(37) * lnH * dform
    u4 = ff(38) + ff(39) * dform + ff(40) * lnH + ff(41) * D
    u5 = ff(42) + ff(43) * lnH
    u6 = ff(45) + ff(46) * dform + ff(47) * lnH
    u1 = clamp(u1, -7.0, 7.0); u2 = clamp(u2, -7.0, 7.0)
    u3 = clamp(u3, -7.0, 7.0); u4 = clamp(u4, -7.0, 7.0)
    u5 = clamp(u5, -7.0, 7.1)
    u6 = u6 < Float64(1.005f0) ? 1.005 : (u6 > 10.0 ? 10.0 : u6)
    u7 = clamp(u7, -7.0, 7.0)
    u8 > Float64(0.99f0) && (u8 = Float64(0.99f0))
    u9 = u9 > 0.3 ? 0.3 : (u9 < 0.0 ? 0.0 : u9)
    r1 = dexp(u1) / (1.0 + dexp(u1)); r2 = dexp(u2) / (1.0 + dexp(u2))
    r3 = dexp(u3) / (1.0 + dexp(u3)); r4 = dexp(u4) / (1.0 + dexp(u4))
    r5 = u5 <= 7.0 ? 0.5 + 0.5 * dexp(u5) / (1.0 + dexp(u5)) : 1.0
    rhi1 = Float32(dexp(u7) / (1.0 + dexp(u7))); rhi1 > 0.5f0 && (rhi1 = 0.5f0)
    rhlongi = Float32(u9)
    rhi2 = rhi1 + rhlongi
    rhc = Float32(u8)
    rhc < rhi2 + 0.01f0 && (rhc = min(rhi2 + 0.01f0, (rhi2 + 1.0f0) / 2.0f0))
    return (Float32(r1), Float32(r2), Float32(r3), Float32(r4), Float32(r5), Float32(u6)), (rhi1, rhi2, rhc, rhlongi)
end

# Per-tree AK F32 volume (2-point Flewelling, inside-bark profile). Returns (total_cuft, merch_cuft, bdft).
# `m` = AK merch standards (ak_merch): cubic top TOPD / board top BFTOPD (outside bark, ·bark inside the
# kernel), DBHMIN / BFMIND gates. fvsvol.f makes the cubic VOLINIT call with MTOPP=TOPD [×BARK until FVS abe179c7] and, for
# D>=BFMIND, a separate board call with MTOPP=BFTOPD [×BARK until FVS abe179c7].
function _ak_f32_vol(sp::Int, jsp::Int, d::Float32, h::Float32, m = _AK_MERCH_CAT3, bk::Float32 = -1f0;
                     ht2td = nothing, rg = _AK_RG10, log_bf = nothing, log_ft3 = nothing, intl = nothing, l32::Bool = true)
    # profile.f:126-131 PROFILE returns no volume for DBHOB<1 or HTTOT<5 (HT1PRD=0) — not H≤4.5: a 4.9999995-ft snag
    # (FMSADD's density-weighted HTDEAD of three 5.0-ft records) has TCF 0 in live, so FMDOUT's SNVIH = 0.005454154·H.
    (d < 1f0 || h < 5f0) && return (0f0, 0f0, 0f0)
    fcoef = _ak_vol_fcoef(jsp)
    rflw, rhfw = _ak_shp_core(fcoef, d, h)              # f_alaska.f SHP_AK (SHP_OT form, REAL*4 DMEDIAN/DFORM)
    tapcoe = _fw2_sf_taper(rhfw, rflw)
    bark = bk > 0f0 ? bk : ak_bratio(sp, d)             # AK variant bark (ak/bratio.f) = DBT_USER path (vols.f BARK)
    # sf_shp.f:30 DBHIB = DBHOB − DBTBH with DBTBH = DBT_USER = D·(1−BARK) (fvsvol.f DBTBH) — not D·BARK: the two
    # round differently (FIA 38178692010760 2069 RC rec 8: TCuFt 28.6 live vs 28.7 through D·BARK).
    dbhib = d - d * (1f0 - bark)
    # sf_2pt.f:63-66 F = DBH_IB / SF_YHAT(4.5/TOTALH) through sf_yhat.f's own precision (as cr_fw2_vol)
    yhat_bh = _fw2_sf_yhat_f(4.5f0 / h, tapcoe, rhfw, rflw, 1.0f0, h, false)[1]
    yhat_bh == 0f0 && return (0f0, 0f0, 0f0)
    f = dbhib / yhat_bh
    # inside-bark section diameter = TAPERMODEL → SF_DS(INEEDSL=0) → SF_YHAT at sf_yhat.f's OWN precision (REAL X /
    # REAL sub-terms, REAL*8 Y) — `_fw2_sf_yhat_f`, not the all-Float64 kernel: FIA 38178692010760 2069 RC 13.9"×65'
    # TCVOL live 28.649929 (41E5330E) = _f, the Float64 kernel gave 28.650032 ⇒ NINT(·10) 28.7 vs 28.6.
    dibraw = ht -> _fw2_sf_yhat_f(ht / h, tapcoe, rhfw, rflw, f, h, false)[1]
    dibat = ht -> _nvel_taper_cap(dibraw(ht), d)          # TAPERMODEL clamp (NVEL 3c9756a, profile.f:1403)
    stump_dib = h <= 15f0 ? _fw2_fwsmall(jsp, h, dibraw(1.0f0), dbhib) : -1f0   # FWSMALL: unclamped SF_DS
    tcf = _nint(_fw2_tcubic(dibat, h; stump_dib = stump_dib) * 10.0f0) * 1f-1   # profile.f:293 NINT(TCVOL*10.0)*1E-1
    # Merch cubic (VOL4) + Scribner board (VOL2) share ONE bucking to the MTOPP=TOPD·bark top
    # (profile.f: board reuses the cubic logs). FVS-side gates: DBHMIN=9 (cubic), SCFMIND=9 (board).
    # MERLEN (profile.f:1004, VOLEQ(4:4)='F'): merch-top height from SF_HS — the Newton/bisection solver itself,
    # not a diameter-tolerance bisection (the two straddle an even-foot SEGMNT boundary, e.g. YC 22.5"×59').
    hs_solver = top -> _fw2_sf_hs(tapcoe, rhfw, rflw, f, h, top)
    # HT1PRD (fvsvol.f:338/485 → HT2TD): profile.f:335-342 MERLEN F-branch LMERCH = HS−STUMP (≥0, profile.f:1052),
    # HT1PRD = LMERCH+STUMP — of the cubic call (MTOPP=TOPD [×BARK until FVS abe179c7]) and of the board call (MTOPP=BFTOPD [×BARK until FVS abe179c7]).
    # cubic call STUMP = STMP, board call STUMP = BFSTMP (fvsvol.f:164/371 — the VOLUME/BFVOLUME-changed standards)
    stp = m.stump > 0f0 ? m.stump : 1f0; bstp = m.bfstump > 0f0 ? m.bfstump : 1f0   # mrules.f:406 STUMP≤0 ⇒ 1
    if ht2td !== nothing
        _ht1prd(top, st) = (lm = hs_solver(top) - st; lm < 0f0 && (lm = 0f0); lm + st)
        ht2td[1] = _ht1prd(m.topd, stp); ht2td[2] = _ht1prd(m.bftopd, bstp)
    end
    if m.bftopd == m.topd && bstp == stp
        mcf, bf = _ak_buck(dibat, h, m.topd; hs_solver = hs_solver, rg = rg, log_bf = log_bf, log_ft3 = log_ft3,
                           stump = stp, intl = intl, l32 = l32)
    else                                              # cubic call (TOPD/STMP) and board call (BFTOPD/BFSTMP) buck separately
        mcf, bf = _ak_buck(dibat, h, m.topd; hs_solver = hs_solver, rg = rg, log_ft3 = log_ft3, stump = stp, l32 = l32)
        bf = _ak_buck(dibat, h, m.bftopd; hs_solver = hs_solver, rg = rg, log_bf = log_bf, stump = bstp, intl = intl, l32 = l32)[2]
    end
    d < m.dbhmin && (mcf = 0f0)
    d < m.bfmind && (bf = 0f0)
    return (tcf, mcf, bf)
end

# R10D2H (ak/r10d2h.f) — Region-10 direct D²H volume estimators (Larsen & Winterberger, PNW-RN-478/495;
# board Scribner from PNW-RN-495 eq.6). Coastal AK path EQN='00' (VOLEQ 'A00DVEW###', the only variant
# used per the VOLEQHEAD crosswalk — A01 interior-NW/A02 statewide are not assigned to any AK forest).
# DBHOB is the tree's OUTSIDE-bark dbh — no bark conversion (unlike the F32 profile). Returns
# (total_cuft VOL(1), merch_cuft VOL(4), bdft VOL(2)). dvest.f rounds ONLY VOL(2)=ANINT (2025/05/07:
# VOL(1)/VOL(4) left unrounded for biomass); r10d2h clamps every VOL<0 → 0.
#
# The FVS driver (fvsvol.f NATCRS→VOLINIT) applies the AK merch STANDARDS after r10d2h returns:
# TCF=VOL(1) unconditionally, but **MCF=VOL(4) only if DBHOB≥DBHMIN and BBFV=VOL(2) only if DBHOB≥BFMIND**
# (fvsvol.f:512/519), with the per-forest ak/sitset.f standards (`ak_merch`: DBHMIN 9/9/6/5 for MERCHCAT
# 3/4/1/2, BFMIND 9). r10d2h's own D>4 / D>6 inner gates still hold underneath.
function _ak_dve_vol(grp::Int, d::Float32, h::Float32, m = _AK_MERCH_CAT3)
    v = nvel_r10d2h(grp == 94 ? "A00DVEW094" : grp == 375 ? "A00DVEW375" : "A00DVEW747", d, h, m.topd, true)   # nvel_dve.jl
    return (v.v1, d >= m.dbhmin ? v.v4 : 0f0, d >= m.bfmind ? v.v2 : 0f0)          # fvsvol.f:505,512 DBHMIN / BFMIND gates
end

# =============================================================================
# CUR (AD/RA → A32CURW351) — Region-10 red-alder taper (R10TAP DVREDA) via the shared PROFILE
# machinery (grossvol MDL='CUR' → PROFILE). Both hardwoods use the SAME NVEL equation A32CURW351
# (MEASURED from the live FVSak_clean VOLEQHEAD table). MDL='CUR' with VOLEQ(1:3)='A32' dispatches
# to PROFILE (not R10VOL) only for the large-tree branch; the FVS driver (volinit.f:466) routes
# DBHOB<9 (REGN 10) to R10VOL instead. So the CUR path is TWO routines:
#   • D≥9  → PROFILE: total cubic = TCUBIC 4-ft Smalian of the R10TAP profile; merch length from
#            R10HTS (Newton solve DVREDA(RH)=TOP²/D²); A32 32-ft-log bucking (VOL4 cubic, VOL2 board).
#   • D<9  → R10VOL small-tree: FSTGRO (D≤3.5 or H<18) / SECGRO cubic estimators, total cubic only.
# DBHOB is OUTSIDE-bark; R10TAP red-alder taper carries NO bark (BK=0 for RA), so profile diameters
# are used directly. Merch top MTOPP = BFTOPD·bark = 7·ak_bratio(sp,D) (fvsvol.f:382). Merch/board
# gated to D≥DBHMIN=9 by the driver. VALIDATED per-tree bit-exact vs live FVSak_clean on all-AD/all-RA
# synthetic stands (akAD/akRA .trl cyc0): merch cubic + Scribner board bit-exact for ALL trees; total
# cubic bit-exact except the damage-97 broken-top tree (0.1 cuft — the same synthetic broken-top height
# artifact documented for the DVE chunk) and Float32 0.1-cuft summation straddles on tall dead trees.
# =============================================================================

# DVREDA (r10tap.f/r10hts.f red-alder statement function): the inside-bark taper RATIO at relative
# height RH (before √·D), evaluated in REAL*4 exactly as written (`_r10tap_dvreda`, with the `**` REAL
# powers as powf).
@inline _ak_cur_dvreda(rh::Float32, rh32::Float32, rh40::Float32, h::Float32, d::Float32)::Float32 =
    _r10tap_dvreda(rh, rh32, rh40, h, d)

# R10TAP / R10HTS pick the taper by VOLEQ(8:10): red alder (DVREDA), the two cedars up to 38" / 56", else spruce-hemlock (DD2MI).
@enum R10Tap R10_NONE R10_RA R10_SS R10_AC R10_RC
@inline _r10_kind(spc::AbstractString) = spc == "351" ? R10_RA : spc == "098" ? R10_SS : spc == "042" ? R10_AC : spc == "242" ? R10_RC : R10_NONE

# r10tap.f DVA / BKAC (Alaska yellow cedar) and DVR / BKWR (western redcedar), statement functions
@inline function _r10_dva(rh::Float32, r32::Float32, h::Float32, d::Float32)::Float32
    p15 = fpow(rh, 1.5f0)
    return p15 + (p15 - fpowi(rh, 3)) * (-(0.02834001f0 * d) + 0.00007123f0 * (h * h) + 0.06709114f0 * h / d) +
           (p15 - fpowi(r32, 32)) * (0.00282021f0 * d - 0.00002277f0 * (h * h) + 1.06064717f0 / (d * d) - 0.00528349f0 * h / d)
end
@inline _r10_bkac(d::Float32, h::Float32) = 0.95866817f0 + 0.00064402f0 * d - 3.1299972f0 / h
@inline function _r10_dvr(rh::Float32, r32::Float32, h::Float32, d::Float32)::Float32
    p15 = fpow(rh, 1.5f0)
    return p15 + (p15 - fpowi(rh, 3)) * (5.17703194f0 / (d * d) - 0.12516819f0 * d + 0.02537037f0 * h - 0.00004193f0 * (h * h) +
           0.00155481f0 * (d * d)) + (p15 - fpowi(r32, 32)) * (-(0.00002070f0 * (h * h)) + 0.24125235f0 / (d * d))
end
@inline _r10_bkwr(d::Float32, h::Float32) = 0.86031485f0 + 0.00059638f0 * h - 0.18335961f0 / d

@inline function _r10_cedar_dib(rc::Bool, d::Float32, h::Float32, htup::Float32)::Float32
    rh = (h - htup) / (h - 4.5f0)
    rh <= 0f0 && return 0f0
    r32 = rh < 0.078f0 ? 0.078f0 : rh
    x = rc ? _r10_dvr(rh, r32, h, d) : _r10_dva(rh, r32, h, d)
    x < 0f0 && (x = 0f0)
    return fpow(x * (rc ? _r10_bkwr(d, h) : _r10_bkac(d, h)), 0.5f0) * d
end

# R10TAP (r10tap.f:118-207): inside-bark diameter at `htup`.
@inline function _r10tap_dib(k::R10Tap, d::Float32, h::Float32, htup::Float32)::Float32
    k == R10_RA && return _ak_cur_dib(d, h, htup)
    k == R10_AC && d < 38.01f0 && return _r10_cedar_dib(false, d, h, htup)
    k == R10_RC && d < 56.01f0 && return _r10_cedar_dib(true, d, h, htup)
    return _r10tap_dem(d, h, htup)
end

# R10TAP red-alder inside-bark section diameter at height `htup` (RH clamp per r10tap.f:169-196).
@inline function _ak_cur_dib(d::Float32, h::Float32, htup::Float32)::Float32
    rh = (h - htup) / (h - 4.5f0)
    rh <= 0f0 && return 0f0
    rh32 = rh; rh40 = rh
    if rh < 0.078f0
        rh40 = 0.15f0; rh32 = 0.078f0
    elseif rh < 0.15f0
        rh40 = 0.15f0
    end
    d2 = _ak_cur_dvreda(rh, rh32, rh40, h, d)
    d2 < 0f0 && (d2 = 0f0)
    return fpow(d2, 0.5f0) * d                              # (D2)**.5*D — powf, not sqrt
end

# RH clamp for the R10HTS Newton iteration (RA rules). `rh13` selects the RH40=0.13 quirk that the
# initial-RH clamp uses (r10hts.f:1863) — RXL and inner-loop clamps use 0.15 (rh13=false).
@inline function _ak_cur_clamp(rh::Float32, rh13::Bool)
    rh <= 0f0 && return (0f0, 0f0, 0f0)
    rh < 0.078f0 && return (rh, 0.078f0, 0.15f0)
    rh < 0.15f0 && return (rh, rh, rh13 ? 0.13f0 : 0.15f0)
    return (rh, rh, rh)
end

# R10HTS (profile.f:1642, total height given) → LMERCH, 0 where it sets none. Red alder, spruce (098) and cedars above 38" / 56": Newton
# solve for the relative height RH where the taper ratio equals TOP²/(BK·D²) (BK only for DD2MI), LMERCH = (H − RH·(H−4.5)) − STUMP. Smaller
# cedars: `_r10hts_cedar`. ISP is set for those four species only; any other equation (A16CURW260, A32CURW000) leaves at label 900
# without a length once H clears one 16.3-ft log, and a shorter tree is searched on the yellow-cedar taper.
function _r10hts_lmerch(k::R10Tap, d::Float32, h::Float32, top::Float32, stump::Float32)::Float32
    (k == R10_NONE || (k == R10_AC && !(d > 38.01f0)) || (k == R10_RC && !(d > 56.01f0))) && return _r10hts_cedar(k, d, h, top, stump)
    ra = k == R10_RA
    @inline taperf(rh, rh32, rh40) = (x = ra ? _r10tap_dvreda(rh, rh32, rh40, h, d) : _r10_dd2mi(rh, rh32, d, h); x < 0f0 ? 0f0 : x)
    limd = top
    xll = 1f0 - (2f0/3f0) * (limd / d)
    hh = h * xll
    rh = (h - hh) / (h - 4.5f0)
    # A top above 1.5*(1-4.5/H)*DBH starts the search at RH > 1 (below breast height, outside the taper's domain). Stock
    # searches on, and that result stands; only where RH40**40 would overflow (live SIGFPE profile.f:1936) does the
    # guarded R10HTS (docs/patches/livecrash_nvel_r10hts_rh_cap.patch) put RH back to 1.
    rh = _r10hts_rhguard(rh, h)
    rh, rh32, rh40 = _ak_cur_clamp(rh, true)
    dst = ra ? (limd * limd) / (d * d) : (limd * limd) / (_r10_bb(d, h) * (d * d))
    dslo = dst - 0.0001f0; dshi = dst + 0.0001f0
    ds = taperf(rh, rh32, rh40)
    rxl = 0.9f0 * rh
    rxl, rh32x, rh40x = _ak_cur_clamp(rxl, false)
    taper = (ds - taperf(rxl, rh32x, rh40x)) / (0.1f0 * rh)
    @inbounds for _ in 1:10
        (ds > dslo && ds < dshi) && break
        rh = taper != 0f0 ? rh + (dst - ds) / taper : rh
        rh = _r10hts_rhguard(rh, h)
        rh, rh32, rh40 = _ak_cur_clamp(rh, false)
        ds = taperf(rh, rh32, rh40)
    end
    return h - rh * (h - 4.5f0) - stump
end

# profile.f:1960-2047: up in 16.3-ft logs while the log's top is at least TOP, then in steps of 1, 0.1, 0.01 ... ft to within 0.001" of it.
function _r10hts_cedar(k::R10Tap, d::Float32, h::Float32, top::Float32, stump::Float32)::Float32
    rc = k == R10_RC
    lupd = top + 0.001f0; lowd = top - 0.001f0
    hitop = stump + 16.3f0
    while hitop <= h
        k == R10_NONE && return 0f0
        _r10_cedar_dib(rc, d, h, hitop) >= top || break
        hitop += 16.3f0
    end
    hitop -= 16.3f0
    c = 1f0
    while true
        hitop += c
        dsi = _r10_cedar_dib(rc, d, h, hitop)
        (dsi > lowd && dsi < lupd) && break
        dsi > top && continue
        hitop -= c
        c *= 0.1f0
        # A stem already thinner than TOP at the start never comes within 0.001": stock halves on until C underflows (SIGFPE). The guarded
        # R10HTS (docs/patches/livecrash_nvel_r10hts_cedar_search.patch) stops at C < 1E-7 with the height reached.
        c < 1f-7 && break
    end
    return hitop - stump
end
@inline _r10hts_rhguard(rh::Float32, h::Float32) = rh > 1f0 && 40f0 * flog(rh) + 2f0 * flog(h) > 86f0 ? 1f0 : rh

# HT1PRD of a PROFILE R10 red-alder tree (CUR, R10TAP) — shared by AK (A32CURW351) and WC (A16CURW351): R10HTS returns
# LMERCH but leaves HT1PRD unset (profile.f:225-228, the assignment is commented out); only an LMERCH <= 0 runs MERLEN,
# which sets HT1PRD = LMERCH + STUMP (profile.f:322-342). Live FVSak synthetic AD/RA 3-29": Ht2TDCF/BF 0 on all 118
# records with MCuFt > 0.
_cur_ht1prd(d::Float32, h::Float32, top::Float32, stump::Float32, k::R10Tap = R10_RA)::Float32 =
    _r10hts_lmerch(k, d, h, top, stump) > 0f0 ? 0f0 : _r10_merlen(k, d, h, top, stump) + stump
_r10_merlen(k::R10Tap, d::Float32, h::Float32, top::Float32, stump::Float32)::Float32 =
    _cur_merlen(ht -> _nvel_taper_cap(_r10tap_dib(k, d, h, Float32(ht)), d), h, top, stump)
# LMERCH as PROFILE bucks it: R10HTS's, or MERLEN's where that is <= 0 (profile.f:322-339).
function _cur_lmerch(d::Float32, h::Float32, top::Float32, stump::Float32, k::R10Tap = R10_RA)::Float32
    lm = _r10hts_lmerch(k, d, h, top, stump)
    return lm > 0f0 ? lm : _r10_merlen(k, d, h, top, stump)
end

# R10VOL small-tree branch (r10vol.f:~60-80): taken by volinit.f for every A01/A02 (DEM) tree and for CUR trees
# with (HTTYPE F and HTTOT<=40) or DBHOB<9 (REGN 10). FSTGRO (D<=3.5 or H<18) sets VOL(1) only; SECGRO sets
# VOL(1)=VOL(4)=ANINT(CUBVOL*10.0)/10.0 (the driver's DBHMIN gate then decides MCF). REAL arithmetic as written.
# FSTGRO (r10vol.f) = FVSOLDFST (volume/fvsoldfst.f): cubic volume of a tree with D <= 3.5 or H < 18, unrounded.
function _ak_fstgro(d::Float32, h::Float32)::Float32
    h <= 4.5f0 && return 0f0
    if h <= 18f0
        t1 = ((h - 0.9f0) * (h - 0.9f0)) / ((h - 4.5f0) * (h - 4.5f0))
        t2 = t1 * (h - 0.9f0) / (h - 4.5f0)
        form = 0.406098f0 * t1 - 0.0762998f0 * d * t2 + 0.00262615f0 * d * h * t2
    else
        form = 0.480961f0 + 42.46542f0 / (h * h) - 10.99643f0 * d / (h * h) - 0.107809f0 * d / h - 0.00409083f0 * d
    end
    return max(0.005454154f0 * form * d * d * h, 0f0)
end
function _ak_r10vol_small(d::Float32, h::Float32)
    local cub::Float32
    if d <= 3.5f0 || h < 18f0                 # FSTGRO
        cub = _ak_fstgro(d, h)
        v1 = round(cub * 10.0f0, RoundNearestTiesAway) / 10.0f0        # VOL(1) = ANINT(CUBVOL*10.0)/10.0 (ties away)
        return (max(v1, 0f0), 0f0)
    else                                       # SECGRO
        cub = fexp(-5.577f0 + 1.9067f0 * flog(d) + 0.9416f0 * flog(h))
        v = round(cub * 10.0f0, RoundNearestTiesAway) / 10.0f0
        return (max(v, 0f0), max(v, 0f0))       # VOL(1) = VOL(4)
    end
end
@inline _ak_r10_is_small(d::Float32, h::Float32) = h <= 40f0 || d < 9.0f0   # volinit.f R10VOL routing (HTTYPE 'F')

# ECVOL logs of the R10VOL small-tree branch: SECGRO (D>3.5 and H>=18) writes one log, LOGVOL(4,1) = VOL(4) at
# LOGDIA(2,1) = MTOPP (r10vol.f SECGRO block; MTOPP<=0 ⇒ 6.0); FSTGRO writes none. Cubic call MTOPP = TOPD.
@inline function _ak_r10vol_small_log!(log_ft3, d::Float32, h::Float32, v4::Float32, mtopp::Float32)
    (log_ft3 === nothing || d <= 3.5f0 || h < 18f0) && return
    push!(log_ft3, (mtopp <= 0f0 ? 6f0 : mtopp, v4))
    return
end

# A32 bucking for the CUR profile — the same profile.f bucking as the F32 trees (`_ak_buck_lm`, VOLEQ(2:3)='32'
# takes the same MINLEN reset and 32-ft board rule) with the R10HTS-derived merch length (`lmerch`).
_ak_cur_buck(dibat, lmerch::Float32, mtop::Float32, stump::Float32, rg = _AK_RG10; log_bf = nothing, log_ft3 = nothing,
             intl = nothing, l32::Bool = true) =
    _ak_buck_lm(dibat, lmerch, mtop, stump, rg; log_bf = log_bf, log_ft3 = log_ft3, intl = intl, l32 = l32)

# Per-tree AK CUR volume (AD/RA), and every other CUR / A16, A32, A61 DEM equation (`k`, `l32`: volinit.f:461-470). Returns (total_cuft, merch_cuft, bdft).
function _ak_cur_vol(sp::Int, d::Float32, h::Float32, m = _AK_MERCH_CAT3, bk::Float32 = -1f0; ht2td = nothing,
                     rg = _AK_RG10, log_bf = nothing, log_ft3 = nothing, intl = nothing, k::R10Tap = R10_RA, l32::Bool = true)
    (d < 1f0 || h < 5f0) && return (0f0, 0f0, 0f0)          # PROFILE DBHOB<1 / HTTOT<5 guard
    # volinit.f:463-466 routes a CUR tree to R10VOL only when (H<=40 or D<9) .AND. REGN.EQ.10; on a REGN-7/74/81
    # forest every CUR tree runs PROFILE (TCUBIC of R10TAP + R10HTS merch length).
    if rg.r10 && _ak_r10_is_small(d, h)
        v1, v4 = _ak_r10vol_small(d, h)
        _ak_r10vol_small_log!(log_ft3, d, h, v4, m.topd)
        return (v1, d >= m.dbhmin ? v4 : 0f0, 0f0)
    end
    bark = bk > 0f0 ? bk : ak_bratio(sp, d)
    # the call's STUMP (STMP cubic / BFSTMP board, fvsvol.f:164/371) sets LMERCH in R10HTS/MERLEN; GETDIB's stump fix
    # (profile.f:1144-1147, D>36 ⇒ STUMP=DBHOB/36) comes after it and only moves the log-end heights
    stump = m.stump > 0f0 ? m.stump : 1f0
    bstump = m.bfstump > 0f0 ? m.bfstump : 1f0
    ht2 = st -> d > 36f0 ? d / 36f0 : st
    dibat = ht -> _nvel_taper_cap(_r10tap_dib(k, d, h, Float32(ht)), d)   # TAPERMODEL→R10TAP + clamp (NVEL 3c9756a)
    tcf = _nint(_fw2_tcubic(dibat, h) * 10f0) * 1f-1                   # profile.f:293 NINT(TCVOL*10.0)*1E-1
    mtop = m.topd                                    # cubic call MTOPP = TOPD (no ×BARK, FVS abe179c7)
    if ht2td !== nothing                                    # HT1PRD of the cubic and the board call (fvsvol.f HT2TD)
        ht2td[1] = _cur_ht1prd(d, h, mtop, stump, k); ht2td[2] = _cur_ht1prd(d, h, m.bftopd, bstump, k)
    end
    same = m.bftopd == m.topd && bstump == stump
    mcf, bf = _ak_cur_buck(dibat, _cur_lmerch(d, h, mtop, stump, k), mtop, ht2(stump), rg;
                           log_bf = same ? log_bf : nothing, log_ft3 = log_ft3,
                           intl = same ? intl : nothing, l32 = l32)
    if !same                                                # board call MTOPP = BFTOPD (no ×BARK, FVS abe179c7)
        btop = m.bftopd
        bf = _ak_cur_buck(dibat, _cur_lmerch(d, h, btop, bstump, k), btop, ht2(bstump), rg; log_bf = log_bf, intl = intl, l32 = l32)[2]
    end
    d < m.dbhmin && (mcf = 0f0)
    d < m.bfmind && (bf = 0f0)
    return (tcf, mcf, bf)
end

# =============================================================================
# DEM (A01DEMW000 — Demars/Schmidt Chugach equation; FORST '04' SF/AF/LP/RC/MH). volinit.f sends every A01/A02
# equation to R10VOL: the small-tree FSTGRO/SECGRO branch (`_ak_r10vol_small`) when HTTOT<=40 or DBHOB<9, else
# R10VOLO — R10TAPO (Demars taper, height-type 'F') locates the merch top and the 16.3-ft log breaks, VOL(4) is the
# Smalian sum over ANINT log diameters, VOL(2) the Chugach 16-ft Scribner table (BFCHUG, 'A01'), and VOL(1) is
# R10TCO's 4-ft Smalian integral of R10TAP (unrounded). All REAL*4 as written; `**` with a REAL exponent is powf.
# =============================================================================

# r10tap.f: CHARACTER*2 ISP is assigned only for TAPEQU(8:10) '042'/'242'/'098'/'351'; upstream reads it unset for
# the DEM equation ('…000') — a stale 'RA' under -fno-automatic, stack garbage otherwise. Oracle patch nvel-03 sets
# ISP='  ' first, so a DEM tree always takes the BB·DD2MI Demars taper.

# DD2MI (r10tapo.f:409 FUNCTION / r10tap.f statement function — same expression) and BB.
@inline function _r10_dd2mi(rh::Float32, r32::Float32, d::Float32, h::Float32)::Float32
    p15 = fpow(rh, 1.5f0)
    a = ((-(0.0052554f0 * h)) + 0.000034947f0 * (h * h)) + (0.104477f0 * h) / d
    b = (7.76807f0 / (d * d) - 0.0000094852f0 * (h * h)) - (0.011351f0 * h) / d
    return (p15 + a * (p15 - fpowi(rh, 3))) + b * (p15 - fpowi(r32, 32))
end
@inline _r10_bb(d::Float32, h::Float32) = (0.8467f0 + 0.0009144f0 * d) + 0.0003568f0 * h

# r10tap.f DVREDA statement function (REAL*4 operands; 10**(-2.) etc. are folded constants).
@inline function _r10tap_dvreda(rh::Float32, rh32::Float32, rh40::Float32, h::Float32, d::Float32)::Float32
    p15 = fpow(rh, 1.5f0); p3 = fpow(rh, 3f0)
    r32 = fpow(rh32, 32f0); r40 = fpow(rh40, 40f0)
    t1 = 0.91274f0 * p15
    t2 = (1.9758f0 * (p15 - p3)) * (d * 0.01f0)
    t3 = ((8.2375f0 * (p15 - p3)) * h) * 0.001f0
    t4 = ((4.964f0 * (p15 - r32)) * (h * d)) * 1f-5
    t5 = ((3.773f0 * (p15 - r32)) * fpow(h, 0.5f0)) * 0.001f0
    t6 = ((7.417f0 * (p15 - r40)) * (h * h)) * 1f-6
    return ((((t1 - t2) + t3) - t4) + t5) - t6
end

# R10TAP (r10tap.f) for a DEM equation (ISP blank): inside-bark diameter at HTUP, Demars taper.
function _r10tap_dem(d::Float32, h::Float32, htup::Float32)::Float32
    bk = _r10_bb(d, h)
    rh = (h - htup) / (h - 4.5f0)
    rh <= 0f0 && return 0f0
    if rh < 0.078f0
        rh40 = 0.15f0; rh32 = 0.078f0
    elseif rh < 0.15f0
        rh40 = 0.15f0; rh32 = rh
    else
        rh40 = rh; rh32 = rh
    end
    d2 = _r10_dd2mi(rh, rh32, d, h)
    d2 < 0f0 && (d2 = 0f0)
    return fpow(d2 * bk, 0.5f0) * d
end

# R10TCO (r10volo.f:312): 1-ft stump cylinder + 4-ft Smalian sections + Smalian tip, from R10TAP.
function _r10tco(d::Float32, h::Float32)::Float32
    htloop = trunc(Int, (h - 1f0) / 4f0)
    ht2 = 1f0
    d2 = _r10tap_dem(d, h, ht2)
    r = d2 / 2f0
    tcvol = ((3.1416f0 * r) * r) / 144f0
    for _ in 1:htloop
        d2old = d2
        ht2 += 4f0
        d2 = _r10tap_dem(d, h, ht2)
        tcvol += (0.00272708f0 * (d2old * d2old + d2 * d2)) * 4f0
    end
    (h - ht2) > 0f0 && (tcvol += (0.00272708f0 * (d2 * d2)) * (h - ht2))
    return tcvol
end

@inline _r10_rhclamp(rh::Float32) = rh <= 0f0 ? (0f0, 0f0) : rh < 0.078f0 ? (rh, 0.078f0) : (rh, rh)

# R10TAPO (r10tapo.f, LTYPE 'F' branch, TOPDIA(1)=MTOPP) + R10VOLO's LOGDIA/LOGSPAN fill. Returns
# (nlog, logdia (ANINT, 1..nlog+1, top clamped ≥ MTOPP), logspan (1..nlog), CL).
function _r10tapo_logs(d::Float32, h::Float32, mtop::Float32)
    st = d > 36f0 ? d / 36f0 : 1f0
    bk = _r10_bb(d, h)
    dst = (mtop * mtop) / (bk * (d * d))
    dslo = dst - 0.00001f0; dshi = dst + 0.00001f0
    xll = 1f0 - (2f0 / 3f0) * (mtop / d)
    hh = h * xll
    rh, r32 = _r10_rhclamp((h - hh) / (h - 4.5f0))
    ds = _r10_dd2mi(rh, r32, d, h)
    rxl, r32x = _r10_rhclamp(0.9f0 * rh)
    dxl = _r10_dd2mi(rxl, r32x, d, h)
    taper = (ds - dxl) / (0.1f0 * rh)
    for _ in 1:10
        (ds > dslo && ds < dshi) && break
        rh, r32 = _r10_rhclamp(rh + (dst - ds) / taper)
        ds = _r10_dd2mi(rh, r32, d, h)
    end
    hh1 = h - rh * (h - 4.5f0)
    nn = 21
    for n in 1:21
        if 16.3f0 * Float32(n) + st >= hh1
            nn = n; break
        end
    end
    kbd = nn - 1
    cl = (hh1 - 16.3f0 * Float32(kbd)) - st
    sh = Vector{Float32}(undef, nn + 1)
    sh[1] = 4.5f0
    for kb in 1:kbd
        sh[kb + 1] = st + Float32(kb) * 16.3f0
    end
    sh[kbd + 2] = hh1
    logdia = Vector{Float32}(undef, nn + 1)
    for jj in 1:(nn + 1)
        rhj, r32j = _r10_rhclamp((h - sh[jj]) / (h - 4.5f0))
        dib = _r10_dd2mi(rhj, r32j, d, h)
        dib < 0f0 && (dib = 0f0)
        logdia[jj] = round(fpow(dib * bk, 0.5f0) * d, RoundNearestTiesAway)
    end
    sh[1] = 1f0                                            # HTSEG(1)=1.0; D>36 stump correction (08/19/2021)
    d > 36f0 && (sh[1] = sh[2] - 16.3f0)
    logspan = Float32[(sh[i + 1] - sh[i]) - 0.3f0 for i in 1:nn]
    logdia[nn + 1] < mtop && (logdia[nn + 1] = mtop)
    return nn, logdia, logspan, cl
end

# r10volo.f TAB16: (bd.ft.)/10 Scribner for 16-ft logs, 5" to 70" small-end diameter.
const _R10_TAB16 = Float32[2, 2, 3, 3, 4, 6, 7, 8, 10, 11, 14, 16, 18, 21, 24, 28, 30, 33, 38, 40, 46, 50, 55, 58,
    61, 66, 71, 74, 78, 80, 88, 92, 103, 107, 112, 120, 127, 134, 140, 148, 152, 159, 166, 173, 180, 187, 195, 202,
    210, 218, 227, 235, 244, 252, 261, 270, 280, 289, 299, 309, 319, 329, 339, 350, 361, 372]

# TAB16/TAB32(DI1-4) has no bounds check: a small end below 5" (a 4" board top) or of 70" and more reads the word beside
# the table, which is 0 in the built FVSak (5 words before and 6 after each table; the top log's look-up is overwritten).
_r10_tab(tab::Vector{Float32}, i::Int)::Float32 = checkbounds(Bool, tab, i) ? tab[i] : 0f0

# R10VOLO board, EQNUM 'A01' ⇒ VOL(2)=BFCHUG: per 16.3-ft log, 16-ft Scribner interpolated on the small-end
# diameter, the top log replaced by 20·CL/16.3, each rounded to whole board feet.
function _r10_bfchug(nlog::Int, logdia::Vector{Float32}, cl::Float32; logs = nothing)::Float32
    bfchug = 0f0
    for i in 1:nlog
        di = logdia[i + 1]
        di1 = trunc(Int, di)
        w2 = 10f0 * (di - Float32(di1)); w1 = 10f0 - w2
        bf1 = w1 * _r10_tab(_R10_TAB16, di1 - 4) + w2 * _r10_tab(_R10_TAB16, di1 - 3)
        i == nlog && (bf1 = (20f0 * cl) / 16.3f0)
        bf1 = Float32(trunc(Int, bf1 + 0.5f0))               # JBF = BF1+0.5; later ITEMP=BF1+0.5 (already whole)
        lv1 = round(bf1 * 10f0, RoundNearestTiesAway) / 10f0
        bfchug += lv1
        logs === nothing || push!(logs, (logdia[i + 1], lv1))   # ECVOL: (LOGDIA(I+1,1), LOGVOL(1,I)) r10volo.f:219
    end
    return bfchug
end

# r10volo.f TAB32: the same for 32-ft logs.
const _R10_TAB32 = Float32[3, 5, 6, 7, 9, 12, 14, 16, 19, 23, 28, 32, 37, 43, 48, 56, 61, 67, 75, 81, 92, 100, 110, 116,
    122, 131, 142, 147, 157, 160, 175, 185, 206, 214, 224, 241, 254, 269, 279, 296, 304, 317, 331, 346, 359, 374, 389,
    405, 421, 437, 453, 470, 487, 505, 523, 541, 560, 578, 597, 618, 637, 658, 678, 699, 722, 744]

# R10VOLO board, EQNUM 'A02' ⇒ VOL(2)=BFTONG (r10volo.f:126-223): each pair of 16.3-ft logs is scaled as one 32-ft log
# (BF2 at the pair's small end) and shared in proportion to the 16-ft scales BF1; an odd top log keeps BF1.
function _r10_bftong(nlog::Int, logdia::Vector{Float32}, cl::Float32; logs = nothing)::Float32
    bf(tab, i) = begin
        di = logdia[i + 1]; di1 = trunc(Int, di)
        w2 = 10f0 * (di - Float32(di1))
        (10f0 - w2) * _r10_tab(tab, di1 - 4) + w2 * _r10_tab(tab, di1 - 3)
    end
    whole(x) = Float32(trunc(Int, x + 0.5f0))
    bftong = 0f0; bf1p = 0f0
    for i in 1:nlog
        bf1 = whole(i == nlog ? (20f0 * cl) / 16.3f0 : bf(_R10_TAB16, i))
        if isodd(i)
            bf1p = bf1
            i == nlog || continue
            v = whole(bf1)                                       # ELSEIF(I.EQ.TLOGS): DBF = BF2 = BF1
            bftong += v
            logs === nothing || push!(logs, (logdia[i + 1], v))
        else
            bf2 = whole(i == nlog ? (50f0 * (16.3f0 + cl)) / 32.6f0 : bf(_R10_TAB32, i))
            dbf1 = bf1p / (bf1p + bf1) * bf2
            dbf2 = bf2 - dbf1
            r1 = whole(dbf1); r2 = whole(dbf2)                   # DO 140: a pair that rounds past BF2 gives one back
            r1 + r2 != bf2 && (r2 = whole(r2 - 1f0))
            bftong += r1; bftong += r2
            logs === nothing || (push!(logs, (logdia[i], r1)); push!(logs, (logdia[i + 1], r2)))
        end
    end
    return bftong
end

# Per-tree DEM volume. Returns (total_cuft, merch_cuft, bdft) after the driver's DBHMIN/BFMIND gates.
function _ak_dem_vol(sp::Int, d::Float32, h::Float32, m, bk::Float32 = -1f0; log_bf = nothing, log_ft3 = nothing,
                     intl = nothing, a02::Bool = false)
    (d < 1f0 || h <= 0f0) && return (0f0, 0f0, 0f0)
    if _ak_r10_is_small(d, h)                              # r10vol.f small-tree branch
        v1, v4 = _ak_r10vol_small(d, h)
        _ak_r10vol_small_log!(log_ft3, d, h, v4, m.topd)
        return (v1, d >= m.dbhmin ? v4 : 0f0, 0f0)
    end
    bark = bk > 0f0 ? bk : ak_bratio(sp, d)
    nlog, logdia, logspan, _ = _r10tapo_logs(d, h, m.topd)   # cubic call: MTOPP = TOPD (no ×BARK, FVS abe179c7)
    vol4 = 0f0; dibl = logdia[1]
    for i in 1:nlog
        dibs = logdia[i + 1]
        logv = (0.00272708f0 * (dibl * dibl + dibs * dibs)) * logspan[i]
        lv4 = round(logv * 10f0, RoundNearestTiesAway) / 10f0
        vol4 += lv4
        log_ft3 === nothing || push!(log_ft3, (dibs, lv4))        # ECVOL: (LOGDIA(I+1,1), LOGVOL(4,I)) r10volo.f:256
        dibl = dibs
    end
    vol4 = max(vol4, 0f0)
    vol1 = _r10tco(d, h)                               # D>=9 and H>40 here
    vol2 = 0f0
    if d >= m.bfmind                                       # board call: MTOPP = BFTOPD (no ×BARK, FVS abe179c7)
        nb, ldb, lsb, clb = _r10tapo_logs(d, h, m.bftopd)
        vol2 = a02 ? _r10_bftong(nb, ldb, clb; logs = log_bf) : _r10_bfchug(nb, ldb, clb; logs = log_bf)
        for i in 1:nb
            intl_add!(intl, ldb[i + 1], lsb[i])            # r10volo.f INTL14(LOGDIA(I+1,1), LOGSPAN(I)) → VOL(10)
        end
    end
    return (max(vol1, 0f0), d >= m.dbhmin ? vol4 : 0f0, vol2)
end

# ak/sitset.f merch standards: MERCHCDS maps KODFOR → MERCHCAT (a code not in the table ⇒ 3), and DBHMIN/BFMIND/
# TOPD/BFTOPD/SCFMIND/SCFTOPD are filled by category where still ≤ 0 (grinit.f zeroes them; stumps 1).
#   cat 1 (713):              DBHMIN 6, TOPD 4, BFTOPD 6        cat 2 (720, 7400-7408): DBHMIN 5, TOPD 4, BFTOPD 6
#   cat 3 (1005, 703, 81xx):  DBHMIN 9, TOPD 7, BFTOPD 7        cat 4 (1004):           DBHMIN 9, TOPD 6, BFTOPD 6
# BFMIND = SCFMIND = 9 in every category; SCFTOPD = BFTOPD. jl hard-coded category 3 for every forest.
const _AK_MERCHCDS = Dict(713 => 1, 720 => 2, 7400 => 2, 7401 => 2, 7402 => 2, 7403 => 2, 7404 => 2, 7405 => 2,
                          7406 => 2, 7407 => 2, 7408 => 2, 703 => 3, 1005 => 3, 8134 => 3, 8135 => 3, 8112 => 3,
                          1004 => 4)
@inline function _ak_merch_cat(cat::Int)
    dbhmin = cat == 1 ? 6f0 : cat == 2 ? 5f0 : 9f0
    topd   = (cat == 1 || cat == 2) ? 4f0 : cat == 4 ? 6f0 : 7f0
    bftopd = cat == 3 ? 7f0 : 6f0
    return (dbhmin = dbhmin, topd = topd, bfmind = 9f0, bftopd = bftopd, scfmind = 9f0, scftopd = bftopd, stump = 1f0,
            bfstump = 1f0)
end
const _AK_MERCH_CAT3 = _ak_merch_cat(3)
ak_merch_cat(kodfor::Integer) = get(_AK_MERCHCDS, Int(kodfor), 3)

# The per-stand standards as the volume kernels see them: the Control merch arrays (init_merch_standards! fills
# them from ak/sitset.f; VOLUME/BFVOLUME keywords override them there).
function ak_merch(s::StandState, sp::Int)
    s.control.merch_init || init_merch_standards!(s)
    c = s.control
    return (dbhmin = c.sp_dbh_min[sp], topd = c.sp_top_diam[sp], bfmind = c.sp_bf_dbhmin[sp],
            bftopd = c.sp_bf_topd[sp], scfmind = c.sp_scf_dbhmin[sp], scftopd = c.sp_scf_topd[sp],
            stump = c.sp_stump_ht[sp], bfstump = c.sp_bf_stump[sp])
end
# AK merch-cubic min DBH (DBHMIN) for species `sp` (FMCROWE's DBHMIN(SPIYV)).
ak_merch_dbhmin(s::StandState, sp::Int)::Float32 = ak_merch(s, sp).dbhmin

# ak/sitset.f: KODFOR 713, 720 and the 74xx reservations (and 1004 itself, INTFOR 4) run VOLEQDEF with FORST='04'
# (Chugach), everything else '05' (Tongass). Live FVSak_g16 equation tables: on FORST '04' SF/AF/LP/RC/MH take
# A01DEMW000 (R10VOL Demars) and YC A00DVEW094; on '05' those are A00F32W260/242/042. The rest are identical.
@inline _ak_forst04(kodfor::Integer) = kodfor == 1004 || kodfor == 713 || kodfor == 720 || kodfor ÷ 100 == 74
@inline _ak_is_dem04(sp::Int) = sp == 1 || sp == 2 || sp == 9 || sp == 10 || sp == 12

# Per-tree AK NVEL volume (TCF, MCF, BF) at DBH `d`, height `h` — the NATCRS result before any broken-top trim
# (also FFE's FMSVL2 volume for FMCROWE's DBHMIN tree).
function ak_tree_vol(s::StandState, sp::Int, d::Float32, h::Float32, bk::Float32 = -1f0; ht2td = nothing,
                     log_bf = nothing, log_ft3 = nothing)
    (1 <= sp <= 23) || return (0f0, 0f0, 0f0)
    m = ak_merch(s, sp)
    if _ak_forst04(Int(s.plot.user_forest_code))
        _ak_is_dem04(sp) && return _ak_dem_vol(sp, d, h, m, bk; log_bf = log_bf, log_ft3 = log_ft3)
        sp == 3 && return _ak_dve_vol(94, d, h, m)          # YC → A00DVEW094 on FORST '04'
    end
    jsp = _AK_VOL_JSP[sp]; grp = _AK_DVE_GRP[sp]
    iscur = (sp == 14 || sp == 15)                            # AD/RA → A32CURW351
    (d < 1f0 || (jsp == 0 && grp == 0 && !iscur)) && return (0f0, 0f0, 0f0)
    rg = _ak_vol_region(s.plot.user_forest_code)             # fvsvol.f:89-95 VOLINIT region (not sitset's 10)
    return jsp != 0 ? _ak_f32_vol(sp, jsp, d, h, m, bk; ht2td = ht2td, rg = rg, log_bf = log_bf, log_ft3 = log_ft3) :
           iscur    ? _ak_cur_vol(sp, d, h, m, bk; ht2td = ht2td, rg = rg, log_bf = log_bf, log_ft3 = log_ft3) :
                      _ak_dve_vol(grp, d, h, m)
end

# The kernel of an AK equation family (VOLEQ(4:6)) with the caller's merch standards `m` (nvel_natcrs.jl).
function ak_eq_vol(s::StandState, sp::Int, eq::AbstractString, d::Float32, h::Float32, m, bk::Float32; ht2td, log_bf,
                   log_ft3, intl)
    mdl = SubString(eq, 4, 6)
    g = SubString(eq, 1, 3); l32 = SubString(eq, 2, 3) in ("61", "62", "32")
    mdl == "DEM" && (g == "A01" || g == "A02") && return _ak_dem_vol(sp, d, h, m, bk; log_bf = log_bf, log_ft3 = log_ft3, intl = intl,
                                                                     a02 = g == "A02")
    rg = _ak_vol_region(s.plot.user_forest_code)
    spc = SubString(eq, 8, 10)
    (mdl == "CUR" || mdl == "DEM") && return _ak_cur_vol(sp, d, h, m, bk; ht2td = ht2td, rg = rg, log_bf = log_bf, log_ft3 = log_ft3,
                                                         intl = intl, k = _r10_kind(spc), l32 = l32)
    a02 = g == "A02"                                           # fwinit.f:237-259 region-10 JSP by VOLEQ(8:10) and VOLEQ(2:3)
    jsp = spc == "042" ? 31 : spc == "242" ? 32 : spc == "098" ? (a02 ? 35 : 33) : (a02 ? 36 : 34)
    return _ak_f32_vol(sp, jsp, d, h, m, bk; ht2td = ht2td, rg = rg, log_bf = log_bf, log_ft3 = log_ft3, intl = intl,
                       l32 = SubString(eq, 4, 5) == "F3" || l32)
end

function compute_volumes_ak!(s::StandState)
    t = s.trees
    htb = zeros(Float32, 2)
    # ie/vols.f:86-90 (linked by FVSak) zeroes HT2TD over ALL MAXTRE slots, so the per-slot stale HT2TD a TREDEL/ESCPRS
    # left above ITRN (read by ak/estab.f's :2122/:2220 record blocks) survives only until the next VOLS (MEASURED
    # FVSak_up escprs ak_t1: cycle-1 reused slots report the compress leftover, cycle-2 ones 0).
    fill!(t.stale_ht2bf, 0f0); fill!(t.stale_ht2cf, 0f0)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        # vols.f:88 zeroes HT2TD for every record, then vols.f:110 `IF(P.LE.0.0) GO TO 200` skips a record MORTS zeroed
        # this cycle — its CFV/MCFV/BFV keep the previous VOLS values (FIA 38178692010760 2049: 15 WH seedlings killed
        # at D≈1.4" report TCuFt 0.0, their pre-growth volume; jl re-volumed them at 0.1).
        t.merch_top_cf[i] = 0f0; t.merch_top_bf[i] = 0f0
        (i <= t.n && t.tpa[i] <= 0f0) && continue
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        # ak/vols.f:145-146 (== ca/vols.f): a top-killed tree (H≥4.5, ITRUNC>0) is volumed at its NORMAL height
        # NORMHT, then vols.f:193/391 trim it back to the break with CFTOPK/BFTOPK (NATCRS sets CTKFLG=BTKFLG=.TRUE.
        # for every NVEL family — F32, DVE and CUR alike; VMAX=BFMAX=TCF). jl volumed the broken stem at its
        # standing height with no trim.
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        hv = tkill ? Float32(t.norm_ht[i]) / 100f0 : Float32(h)
        # vols.f:150-151: BARK=BRATIO(ISPC,D,H) is taken on the START-of-cycle DBH, THEN D=D+DG/BARK; NVEL gets
        # DBTBH=D·(1−BARK) (fvsvol.f:131/159/337) and the merch tops TOPD [×BARK until FVS abe179c7] with that start bark. jl volumes the
        # grown DBH, so use the BRATIO(D_start) the DBH update stashed (vol_bark); cycle 0 (LSTART) has none ⇒ current.
        bk = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : -1f0
        # HT2TD (vols.f:88 zeroes both for every record; fvsvol.f:337-339/484-487 then set them for the live IT>0
        # records): CF = the cubic call's HT1PRD if D≥DBHMIN, BF = the board call's if D≥BFMIND. Only the PROFILE
        # families return one (F32, large CUR); R10D2H (DVE), R10VOLO (DEM) and the small-tree R10VOL leave it 0.
        htb[1] = 0f0; htb[2] = 0f0
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call
        tcf, mcf, bf = ak_tree_vol(s, sp, d, hv, bk; ht2td = htb, log_bf = lbf, log_ft3 = lft)
        if 1 <= sp <= 23                                     # live (IT=I) and the cycle-0 dead records alike
            m = ak_merch(s, sp)
            t.merch_top_cf[i] = d >= m.dbhmin ? htb[1] : 0f0
            t.merch_top_bf[i] = d >= m.bfmind ? htb[2] : 0f0
        end
        bfok = (1 <= sp <= 23) && west_bf_ok(s.control, sp, d)   # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        bfok || (bf = 0f0)
        if tkill && tcf > 0f0 && 1 <= sp <= 23
            bark = bk > 0f0 ? bk : ak_bratio(sp, d)          # vols.f:150 BARK=BRATIO(ISPC,D,H)
            vmax = tcf
            lv_note!(s.scratch, i, vmax, bark, hv)
            m = ak_merch(s, sp)                              # CFTOPK: STMP/TOPD; BFTOPK: BFSTMP/BFTOPD (per forest)
            tcf, mcf = cr_cftopk(tcf, mcf, d, hv, vmax, bark, Int(t.trunc[i]), m.stump, m.topd)
            bfok && (bf = cr_bftopk(bf, d, hv, vmax, bark, Int(t.trunc[i]), m.bfstump, m.bftopd))
        end
        t.cuft_vol[i] = max(tcf, 0f0)
        t.merch_cuft_vol[i] = max(mcf, 0f0)
        t.saw_cuft_vol[i] = 0f0
        t.bdft_vol[i] = max(bf, 0f0)
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end
