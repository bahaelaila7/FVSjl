# =============================================================================
# volume.jl (bluemountains) — BM volume (bm VEQNNC). Chunk 8.
#   FW2W  → Flewelling FW2 (cr_fw2_vol, same as KT/EM/UT) — the main conifers WL/DF/GF/LP/ES/AF/PP.
#   616BEHW → region-6 Behre (minor species WP/MH/WJ/WB/LM/PY/YC/AS/CW/OS/OH — ported below).
# Merch (bm/grinit.f): TOPD=4.5, DBHMIN=7 (LP sp7=6), BFTOPD=4.5, BFMIND=7 (sp7=6).
# =============================================================================

function compute_volumes_bm!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq
    sd = s.coef.species; c = s.control
    bmmerch = west_merch(c)
    # Merch standards = the per-species VOLUME/BFVOLUME-changed copies (bm/grinit.f TOPD/BFTOPD 4.5, STMP/BFSTMP 1,
    # DBHMIN/BFMIND 7 — LP 6): fvsvol.f CF call on TOPD/STMP, BF call on BFTOPD/BFSTMP (IREGN 6 ⇒ BFPFLG 0), MCF gated
    # D ≥ DBHMIN, BBFV D ≥ BFMIND, ie/vols.f:351-363 board gate, CFTOPK/BFTOPK on the same standards. (Was hard-wired
    # 4.5/1/7: MEASURED FVSbm_up 22960873010497 VOLUME 10/7/1.5, BFVOLUME 12/8/1.5.)
    iforst = bm_kodfor_remap(Int(s.plot.user_forest_code)) % 100   # forkod-remapped R6 forest (619→616, 8117→614)
    ecl = econ_log_capture(s)                                       # ECVOL per-log arrays (ECON units 4/5), else nothing
    # HT2TD(:,1:2) = 0 for every record at VOLS entry (vols.f:86-90); NATCRS/FVSVOL then fills the merch-top
    # heights of live AND cycle-0 dead records (vols.f IPASS=2, IT=I) — FVS_TreeList/CutList/ATRTList Ht2TDBF/CF.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    htb = zeros(Float32, 2)
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        eq = veq[sp]; se = strip(eq); mdl = length(se) >= 7 ? se[4:6] : "   "
        # bm/vols.f:150-151 (called from update.f:108 BEFORE DBH is grown): BARK=BRATIO(ISPC,D_start,H) and
        # D=D_start+DG/BARK; that SAME start-of-cycle BARK goes into NATCRS (FW2 DBTBH / Behre DBTBH / merch-top
        # TOPDIAM). BM's POWER bark (BARK1·D^(BARK2−1)) depends on D, so the grown-DBH ratio drifted every
        # projected cycle (+0.3% PP cuft on 171243999020004 at 2017; cycle 0 exact). `vol_bark` is the stashed
        # BRATIO(D_start) (simulate.jl growth apply); 0 at cycle 0 ⇒ current-DBH bark = FVS's LSTART bark.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : bm_bratio(sd, sp, d)
        dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
        bfok = west_bf_ok(c, sp, d, i)                  # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        if mdl == "FW2"
            # Top-killed trees: full cubic uses NORMAL height (norm_ht), then cftopk trims (see r4_topkill; BM
            # TOPD=4.5). Missing this made a broken-top DF/PP ~3-4% low (stand 645243390).
            hv = (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) ? Float32(t.norm_ht[i]) / 100f0 : h
            # NVEL MRULES REGN 6 (mrules.f:302-319): COR='N' (ANINT raw Scribner per log, not ×10 decimal-C)
            # + OPT=23 bucking — the same R6 rules EC/SO/CA pass. Omitting them rounded BM board feet to
            # multiples of 10 and mis-bucked merch cubic (bmt01 cyc0 MCuFt 971 vs live 992, BdFt 4983 vs 5112).
            # sf_hs: MERLEN's merch-top height via the faithful SF_HS Newton (profile.f MERLEN → sf_hs.f).
            lbf = ecl === nothing ? nothing : NTuple{2,Float32}[]
            lft = ecl === nothing ? nothing : NTuple{2,Float32}[]
            tcf, mcf, bf, htcf, htbf = west_fw2_natcrs(eq, d, hv, c, sp, htb; bark = bark, iregn = 6,
                                                       board_cor = 'N', merch_opt = 23, lbf = lbf, lft = lft)
            # fvsvol.f:337-339 HT2TD(IT,2)=MAX(HT1PRD,HT2PRD) if D≥DBHMIN (HT2PRD=0: SPFLG=0 outside R8/R9/FIANVB);
            # fvsvol.f:362/484-487 BF call (BFPFLG=0 in R6) HT2TD(IT,1)=HT1PRD if D≥BFMIND, else 0.
            d >= dbhmin && (t.merch_top_cf[i] = htcf)
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(tcf, 0f0)
            mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
            bf  = (d >= bfmind && bfok) ? max(bf, 0f0) : 0f0
            tcf, mcf, bf = r4_topkill(t, i, sp, d, hv, bark, tcf, mcf, bf, bmmerch; sc = s.scratch)
            econ_log_store!(ecl, i, bf, mcf, lbf, lft)                # vols.f:341/426 ECVOL (BFV>0 / MCFV>0)
            t.cuft_vol[i] = max(tcf, 0f0); t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = max(bf, 0f0)
        else                                                 # 616BEHW (region-6 Behre)
            # Top-killed trees take the SAME path as FW2 (bm/vols.f:145-146,180-193): H=NORMHT into NATCRS, which
            # always returns VMAX=TCF with CTKFLG=BTKFLG=.TRUE. (fvsvol.f:509-532), then CFTOPK/BFTOPK trim to the
            # break. Missing this left broken-top minor species un-trimmed (171243999020004 WJ 12.5"/59' broken at
            # 39': jl TCF 14.795 vs live 14.03).
            hv = (t.trunc[i] > 0 && t.norm_ht[i] > 0 && h >= 4.5f0) ? Float32(t.norm_ht[i]) / 100f0 : h
            fclass = bm_formcl(sp, iforst, d; frmcls = c.sp_form_class[sp])                # form class keyed by BM species index (formcl.f)
            lbf = ecl === nothing ? nothing : NTuple{2,Float32}[]
            lft = ecl === nothing ? nothing : NTuple{2,Float32}[]
            # CF call on MTOPP=TOPD; the BF call re-bucks on MTOPP=BFTOPD (fvsvol.f:372-373; R6VOL takes no stump).
            v1, vol4, vol2, ht1, htbf = west_behre_natcrs(d, hv, bark, fclass, c, sp; lbf = lbf, lft = lft)
            d >= dbhmin && (t.merch_top_cf[i] = ht1)
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(v1, 0f0)
            mcf = d >= dbhmin ? max(vol4, 0f0) : 0f0         # MCF=VOL(4), D≥DBHMIN
            bf  = (d >= bfmind && bfok) ? max(vol2, 0f0) : 0f0   # BdFt=VOL(2) Scribner, D≥BFMIND
            tcf, mcf, bf = r4_topkill(t, i, sp, d, hv, bark, tcf, mcf, bf, bmmerch; sc = s.scratch)
            t.cuft_vol[i] = max(tcf, 0f0); t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0
            t.bdft_vol[i] = max(bf, 0f0)
            econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # vols.f:341/426 ECVOL
        end
    end
    return s
end

"""
    west_behre_natcrs(d, h, bark, fclass, c, sp; lbf, lft) -> (tcf, mcf, bf, htcf, htbf)

fvsvol.f NATCRS for a region-6 Behre equation (616BEHW, NVEL R6VOL — `r6_behre_vol`) on the species' VOLUME/BFVOLUME
standards: the CF call bucks to MTOPP = TOPD (TVOL(1), TVOL(4), HT1PRD → `htcf`), the BF call to MTOPP = BFTOPD
(fvsvol.f:372-373: TVOL(2), HT1PRD → `htbf`); R6VOL takes no stump. One call when the two tops agree. Raw values —
the caller applies the DBHMIN/BFMIND gates and the vols.f board gate.
"""
function west_behre_natcrs(d::Float32, h::Float32, bark::Float32, fclass::Integer, c, sp::Integer;
                           lbf = nothing, lft = nothing)
    topd = c.sp_top_diam[sp]; bftopd = c.sp_bf_topd[sp]
    if bftopd == topd
        v1, vol2, vol4, ht1 = r6_behre_vol(d, h, bark, fclass, 0f0, lbf, lft; mtopp = topd)
        return v1, vol4, vol2, ht1, ht1
    end
    v1, _, vol4, ht1 = r6_behre_vol(d, h, bark, fclass, 0f0, nothing, lft; mtopp = topd)
    _, vol2, _, htbf = r6_behre_vol(d, h, bark, fclass, 0f0, lbf, nothing; mtopp = bftopd)
    return v1, vol4, vol2, ht1, htbf
end

# bm/NVEL formclas.f FORMCL_BM — R6 Blue Mountains form-class lookup. Binary search of the FIA
# code SPEC in FIAJSP (11 sorted codes), IFCDBH = (D−1)/10+1 clamped [1,5] (D>40.9→5), then
# FC = forest_table[ISPC, IFCDBH]. IFORST 4/7/14/16 → Malheur/Ochoco/Umatilla/Wallowa-Whitman;
# FULL 18-species form-class tables (bm/formcl.f DATA MALHFC/OCHOFC/UMATFC/WLWHFC, dimensioned MAXSP=18 × 5).
# Indexed by the BM SPECIES INDEX (1=WP 2=WL 3=DF 4=GF 5=MH 6=WJ 7=LP 8=ES 9=AF 10=PP 11=WB 12=LM 13=PY 14=YC
# 15=AS 16=CW 17=OS 18=OH), NOT a FIA subset — the earlier 11-col FIAJSP table left woodland minors (WJ/PY/YC/
# WB/LM/AS/CW/OH) defaulting to 80. Stored [ifcdbh(1..5), sp(1..18)]; column-major from Fortran.
# Forest→table (formcl.f): 604→MALH 607→OCHO 614→UMAT 616→WLWH (iforst = kodfor%100 = 4/7/14/16).
const BM_FCL_MALH = Int[78 78 78 76 75 60 80 77 78 78 80 80 56 56 77 76 60 77;
                        78 79 77 78 79 60 83 80 80 78 81 81 60 66 77 78 60 77;
                        79 80 77 77 79 60 83 82 80 80 81 81 60 68 77 78 60 77;
                        81 82 80 76 79 60 80 84 82 82 82 82 60 68 77 78 60 77;
                        78 77 77 76 78 60 80 84 82 83 82 82 60 68 76 78 60 76]
const BM_FCL_OCHO = Int[78 78 79 76 75 60 70 82 78 76 80 80 56 56 77 76 60 77;
                        80 78 79 78 78 60 75 82 76 78 81 81 60 66 77 78 60 77;
                        80 80 76 77 79 60 75 82 74 78 81 81 60 68 77 78 60 77;
                        82 80 76 74 79 60 75 82 74 80 82 82 60 68 77 78 60 77;
                        80 80 76 74 78 60 75 82 74 80 82 82 60 68 76 78 60 76]
const BM_FCL_UMAT = Int[78 78 77 76 75 60 86 77 74 78 80 80 56 56 77 76 60 77;
                        78 78 77 78 75 60 86 77 74 78 81 81 60 66 77 78 60 77;
                        80 78 77 77 75 60 86 75 74 80 81 81 60 68 77 78 60 77;
                        81 78 77 76 79 60 86 75 75 81 82 82 60 68 77 78 60 77;
                        81 78 77 76 78 60 86 75 75 81 82 82 60 68 76 78 60 76]
const BM_FCL_WLWH = Int[78 78 78 76 75 60 85 84 78 78 80 80 56 56 77 76 60 77;
                        78 82 77 78 79 60 86 84 79 78 81 81 60 66 77 78 60 77;
                        78 77 77 77 79 60 85 84 79 80 81 81 60 68 77 78 60 77;
                        78 75 77 76 79 60 85 84 79 82 82 82 60 68 77 78 60 77;
                        78 75 77 76 78 60 85 84 79 83 82 82 60 68 76 78 60 76]

function bm_formcl(sp::Integer, iforst::Int, d::Real; frmcls::Real = 0f0)::Int
    frmcls > 0 && return frmcls_ifix(frmcls)                         # formcl.f: FRMCLS(ISPC) > 0 ⇒ FC = FRMCLS
    (sp < 1 || sp > 18) && return 80
    ifcdbh = Int(floor((Float32(d) - 1f0) / 10f0 + 1f0))
    ifcdbh < 1 && (ifcdbh = 1)
    Float32(d) > 40.9f0 && (ifcdbh = 5)
    tbl = iforst == 4 ? BM_FCL_MALH : iforst == 7 ? BM_FCL_OCHO :
          iforst == 14 ? BM_FCL_UMAT : BM_FCL_WLWH
    return tbl[ifcdbh, sp]
end

# bm/NVEL r6vol3.f — Behre total-cubic profile (VOLEQ 616BEH*** → ZONE 1). Smalian-integrated taper
# DR = HRATIO/(0.62·HRATIO+0.38). Inputs: DBHOB, DBTBH (=D·(1-bark)), FCLASS (form class), HTTOT.
# Used for the BM minor species (WP/MH/WJ/WB/LM/PY/YC/AS/CW/OS/OH) whose VEQNNC = 616BEHW.
function bm_r6vol3(dbhob::Float32, dbtbh::Float32, fclass::Int, httot::Float32, zone::Int)::Float32
    topd = 4.0f0
    d17 = Float32(fclass) / 100.0f0 * dbhob
    h17 = zone == 1 ? 17.3f0 : 33.6f0
    dbhib = dbhob - dbtbh
    (dbhib <= 0f0 || dbhib > dbhob) && (dbhib = dbhob)
    if dbhib < topd                                            # whole stem below top diam
        return 0.00272708f0 * (dbhib * dbhib) * httot                # r6vol3.f:24 0.00272708*(DBHIB*DBHIB)*HTTOT
    elseif d17 < topd                                          # two-log: butt (H17) + upper cylinder
        v = 0.00272708f0 * (dbhib * dbhib + d17 * d17) * h17
        v += 0.00272708f0 * (d17 * d17) * (httot - h17)
        return v
    end
    a = 0.62f0; b = 1.0f0 - a
    D = zeros(Float32, 21)
    vol = 0.00272708f0 * (dbhib * dbhib + d17 * d17) * h17     # butt log stump→17.3ft
    htup = httot - h17
    D[1] = d17
    s = 0.0f0; goto100 = false; goto130 = false; iexit = 21
    i = 2
    while i <= 20
        hratio = (htup - ((i - 1) * 16.3f0)) / htup
        if hratio <= 0.0f0; iexit = i; goto100 = true; break; end
        dr = hratio / (a * hratio + b)
        D[i] = dr * D[1]
        if D[i] < topd; iexit = i; goto100 = true; break; end
        vol += 0.00272708f0 * (D[i-1] * D[i-1] + D[i] * D[i]) * 16.3f0
        if D[i] == topd; s = 16.3f0; iexit = i; goto130 = true; break; end
        i += 1
    end
    if !goto130                                                # label 100 (incl. natural loop end, iexit=21)
        goto100 || (iexit = 21)
        dr = topd / d17
        hx = (dr * b * htup) / (1.0f0 - (a * dr))
        hh = (iexit - 2) * 16.3f0
        s = htup - hx - hh
        vol += 0.00272708f0 * (D[iexit-1] * D[iexit-1] + topd * topd) * s
    end
    htup2 = httot - (16.3f0 * (iexit - 2) + h17) - s           # label 130: top-of-tree cone
    vol += 0.00272708f0 * (topd * topd) * htup2
    return vol
end

# Fortran ANINT (round half away from zero); all volumes here are ≥0.
bm_anint(x::Real)::Float32 = Float32(floor(Float32(x) + 0.5f0))

# bm/NVEL r6vol1.f IFTR — Scribner board-foot table (132 log small-end-diameter entries), loaded once.
const BM_IFTR = let
    rows = readlines(joinpath(BM_DATADIR, "r6vol1_iftr.csv"))
    Int[parse(Int, strip(l)) for l in rows[2:end]]
end

# bm/NVEL r6dibs.f — ZONE-1 (16.3-ft log), A=0.62, total-height (TLH=0) log-bucking path
# (labels 70→140): Behre taper DR=HR/(A·HR+B), bucked to merch top MTOPP. Returns (XLOGS number
# of logs incl. fractional, LOGDIA(:,1) integer small-end diameters, length 21). DBHOB=outside-bark.
function bm_r6dibs(dbhob::Float32, fclass::Int, mtopp::Float32, th::Float32)
    a = 0.62f0; b = 1.0f0 - a; fc16 = Float32(fclass) / 100.0f0
    ld2 = zeros(Float32, 21); sl = zeros(Float32, 20); xl = zeros(Float32, 20)
    ld2[1] = dbhob * fc16
    sl[1] = 16.3f0; xl[1] = 16.3f0
    xlogs = 0.0f0; goto130 = false; goto100 = false; iat = 0
    if ld2[1] <= mtopp                                         # single log to top
        ld2[1] = mtopp; xlogs = 1.0f0; goto130 = true
    else
        h1 = th - 16.3f0
        i = 2
        while i <= 19
            hx = h1 - ((i - 1) * 16.3f0); hr = hx / h1
            if hr <= 0.0f0
                ld2[i] = 1.0f0; iat = i; goto100 = true; break
            end
            dr = hr / (a * hr + b); ld2[i] = dr * ld2[1]
            sl[i] = 16.3f0; xl[i] = 16.3f0
            if ld2[i] < mtopp
                iat = i; goto100 = true; break
            elseif ld2[i] > mtopp
                i += 1; continue
            else                                              # exactly at top → whole logs
                xlogs = Float32(i - 1); sl[i] = 16.3f0; xl[i] = 16.3f0; goto130 = true; break
            end
        end
        if !goto130 && !goto100                               # loop ran to i=19 → fall through, i=20
            iat = 20; goto100 = true
        end
        if goto100                                            # label 100: fractional top log
            i = iat
            dr = mtopp / ld2[1]
            hx = (dr * b * h1) / (1.0f0 - (a * dr))
            hh = Float32(i - 2) * 16.3f0
            s = h1 - hx - hh
            if s < 4.0f0                                      # <4ft stub → drop
                xlogs = Float32(i - 1); ld2[i] = 0.0f0; sl[i] = 0.0f0; xl[i] = s
            elseif s <= 12.0f0                                # 4–12ft → half log
                xlogs = Float32(i - 1) + 0.5f0; ld2[i] = mtopp; sl[i] = 8.0f0; xl[i] = s
            else                                              # >12ft → full log
                xlogs = Float32(i); ld2[i] = mtopp; sl[i] = 16.3f0; xl[i] = s
            end
        end
    end
    ld1 = zeros(Int, 21)
    for i in 1:20; ld1[i] = Int(floor(ld2[i] + 0.5f0)); end    # LOGDIA(:,1)=INT(LOGDIA(:,2)+0.5)
    return xlogs, ld1, xl, ld2, sl                             # xl = XL(1:20) (r6vol.f XLEN → HT1PRD); ld2 = LOGDIA(:,2), sl = SCALEN (DEBUG text)
end

# r6vol1.f IFTR(K), K = KD+6 for a log diameter KD of 12 in or more. Entries 18-126 are for 12-120 in, 127-132 for 8-ft logs of 6-11 in.
# KD 121-126 therefore reads a half-log entry (live bug, reproduced); KD > 126 reads past the array in live (undefined, the board feet
# print as asterisks). There FVSjl uses the last diameter in the table, 120 in (docs/patches/livecrash_r6vol1_table_end.patch).
@inline _r6_iftr(k::Int) = k < 1 ? 0 : BM_IFTR[k > 132 ? 126 : k]

# bm/NVEL r6vol1.f — ZONE-1 (IAPZ=1) per-log volumes from log small-end diameters:
#   LOGVOL(1,i) Scribner board (IFTR integer table, (IFTR·16+500)÷1000), LOGVOL(4,i) merch cubic
#   (butt log = 0.06239·D²·(FC/100)²+0.025624·D²; rest Smalian F=0.005454154). Skips INTL14
#   International (feeds VOL(10), not the .sum). Returns (logvol1, logvol4) length 20.
function bm_r6vol1(dbhob::Float32, fclass::Int, xlogs::Float32, ld1::Vector{Int})
    logs = Int(floor(xlogs)); lv1 = zeros(Float32, 20); lv4 = zeros(Float32, 20)
    for i in 1:logs
        kd = ld1[i]; k = kd <= 11 ? kd : kd + 6
        k >= 1 && (lv1[i] = Float32((_r6_iftr(k) * 16 + 500) ÷ 1000))
    end
    x = xlogs - Float32(logs)
    if x != 0.0f0                                             # fractional (8-ft) top log
        kd = ld1[logs+1]
        k = kd < 6 ? kd : (kd >= 12 ? kd + 6 : kd + 121)      # sequential-IF mapping (r6vol1.f:42-44)
        k >= 1 && (lv1[logs+1] = Float32((_r6_iftr(k) * 8 + 500) ÷ 1000))
    end
    f = 0.005454154f0
    lv4[1] = 0.06239f0 * dbhob^2 * (Float32(fclass) / 100f0)^2 + 0.025624f0 * dbhob^2
    if x != 0.0f0
        lv4[logs+1] = (Float32(ld1[logs+1])^2 * f + Float32(ld1[logs])^2 * f) / 2f0 * 8f0
    end
    for i in 2:logs
        lv4[i] = (Float32(ld1[i])^2 * f + Float32(ld1[i-1])^2 * f) / 2f0 * 16f0
    end
    return lv1, lv4
end

# r6dibs.f ZONE 2 (IAPZ=2, VOLEQ 632BEHW), total height with DBHOB sighting (labels 500-570; the BTR branch at 600 is behind a
# GO TO no path reaches): 16.3-ft half logs, LOGDIA(2,2) = DBHOB·FC32 at 32.6 ft and the taper above it. Same returns.
function r6dibs_zone2(dbhob::Float32, fclass::Int, mtopp::Float32, th::Float32)
    a = 0.62f0; b = 1.0f0 - a
    ld2 = zeros(Float32, 21); xl = zeros(Float32, 20)
    xl[1] = 16.3f0; xl[2] = 16.3f0
    xlogs = 0f0
    ld2[2] = dbhob * (Float32(fclass) / 100.0f0)
    h1 = th - 16.3f0; hr = (h1 - 16.3f0) / h1
    if !(ld2[2] > mtopp)                                       # height conflicts with LOGDIA(2,2)
        xlogs = 2f0; ld2[2] = mtopp; ld2[1] = mtopp + 1.0f0
        if !(th >= 40.0f0)
            ld2[2] = 0f0; xl[2] = 0f0; xlogs = 1f0; ld2[1] = mtopp
        end
    elseif !(hr > 0f0)
        # label 510: LOGDIA(2,1) = 0 only; LOGDIA(2,2) keeps its value and the rounding loop at 560 restores (2,1)
        xl[2] = 0f0; xlogs = 1f0; ld2[1] = mtopp
    else
        ld2[1] = Float32(trunc(Int, ld2[2] / (hr / (a * hr + b)) + 0.5f0))
        h1 = th - 32.6f0
        i = 3; topped = false
        while i <= 19
            hr = (h1 - Float32(i - 2) * 16.3f0) / h1
            if !(hr > 0f0); xlogs = Float32(i - 1); break; end
            ld2[i] = (hr / (a * hr + b)) * ld2[2]
            xl[i] = 16.3f0
            if ld2[i] <= mtopp; topped = true; break; end
            i += 1
        end
        if topped || i == 20                                   # label 550: the short piece at the top
            xlogs = Float32(i); ld2[i] = mtopp
            dr = mtopp / ld2[2]
            st = h1 - (dr * b * h1) / (1.0f0 - (a * dr)) - Float32(i - 3) * 16.3f0
            xl[i] = st
            if !(st >= 8.0f0); xlogs = Float32(i - 1); ld2[i] = 0f0; end
        end
    end
    ld1 = zeros(Int, 21)
    for i in 1:20; ld1[i] = trunc(Int, ld2[i] + 0.5f0); end
    if ld1[1] > dbhob                                          # r6vol.f:128-139 small-tree correction (ZONE 2 only)
        ld2[1] = ld2[2] + 1.0f0; ld1[1] = trunc(Int, ld2[1] + 0.5f0)
        if th < 40.0f0
            ld2[2] = 0f0; ld1[2] = 0; xlogs = 1f0
            ld2[1] = mtopp; ld1[1] = trunc(Int, ld2[1] + 0.5f0)
        end
    end
    return xlogs, ld1, xl
end

# r6vol1.f ZONE 2: 32-ft Scribner per pair of 16-ft logs, prorated onto the halves (integer truncation as written), a single top
# or butt log at its 16-ft scale; International 1/4" once per pair (32 ft) or single log (16 ft). `intl` ⇒ VOL(10).
function r6vol1_zone2(dbhob::Float32, xlogs::Float32, ld1::Vector{Int}, intl)
    logs = trunc(Int, xlogs); lv1 = zeros(Float32, 20); lv4 = zeros(Float32, 20)
    for i in 1:2:logs
        bot = (_r6_iftr(ld1[i] <= 11 ? ld1[i] : ld1[i] + 6) * 16 + 500) ÷ 1000
        kd = ld1[i + 1]
        if kd == 0
            lv1[i] = Float32(bot); intl_add!(intl, Float32(ld1[i]), 16f0)
            break
        end
        top = (_r6_iftr(kd <= 11 ? kd : kd + 6) * 16 + 500) ÷ 1000
        r = Float32(top) / (Float32(top) + Float32(bot))
        v32 = (_r6_iftr(kd >= 6 ? kd + 6 : kd) * 32 + 500) ÷ 1000
        intl_add!(intl, Float32(kd), 32f0)
        t = trunc(Int, Float32(v32) * r + 0.5f0)
        lv1[i + 1] = Float32(t); lv1[i] = Float32(v32 - t)
    end
    f = 0.005454154f0
    lv4[1] = 0.005454f0 * 16.0f0 * (0.294f0 * (dbhob * dbhob) + 0.715f0 * (Float32(ld1[1]) * Float32(ld1[1])))
    for i in 2:logs
        lv4[i] = (Float32(ld1[i])^2 * f + Float32(ld1[i-1])^2 * f) / 2f0 * 16f0
    end
    return lv1, lv4
end

"""
    bm_snag_bole_cuft(s, sp, d, h) -> Float32

BM snag bole volume FMSVOL (fmsvol.f, non-eastern branch): `VOL2HT = MAX(0.005454154·H, TCF)`, TCF = the BM
total cubic (NATCRS, METHC 6) on the snag's DBH/height with no top-kill (XHT=−1 ⇒ LTKIL=F ⇒ no CFTOPK) — the
same equations as `compute_volumes_bm!` VOL(1): FW2 ⇒ `cr_fw2_vol(iregn=6)[1]`; 616BEHW ⇒ the ≤17.3 ft
cylinder guard or `bm_r6vol3` zone 1. Used for input snags (FMSADD) and mortality snags; without it BM fell
through the R8-Clark path (0 for NVEL codes) ⇒ input snags booked the Jenkins whole-tree (~5× over) and
mortality snags the cone floor (~40× under).
"""
# NATCRS (TCF, MCF) of a BM tree at (d, h) with NO top-kill — compute_volumes_bm!'s FW2 / 616BEHW kernels minus the
# r4_topkill trim, on the current-DBH bark BRATIO(ISPC,D,H) that FMSVOL/FMSVL2 pass (fmsvol.f). The western FFE layer
# (`ffe_west_nocut`, fmsvol.f non-eastern) volumes BM snags and live stems with it.
function bm_nocut_cuft(s::StandState, sp::Int, d::Float32, h::Float32)
    (d < 1f0 || h <= 0f0 || sp < 1) && return (0f0, 0f0)
    eq = s.species.vol_eq[sp]; se = strip(eq); mdl = length(se) >= 7 ? se[4:6] : "   "
    # NATCRS's CF call on the species' (VOLUME-changed) TOPD/STMP, MCF gated on DBHMIN (was hard-wired 4.5/1/7|6)
    c = s.control; c.merch_init || init_merch_standards!(s)
    bark = bm_bratio(s.coef.species, sp, d); dbhmin = c.sp_dbh_min[sp]; tpd = c.sp_top_diam[sp]
    if mdl == "FW2"
        v = cr_fw2_vol(eq, d, h; bark = bark, topd = tpd, bftopd = tpd, stump = c.sp_stump_ht[sp], iregn = 6,
                       board_cor = 'N', merch_opt = 23, sf_hs = true)
        return (max(v[1], 0f0), d >= dbhmin ? max(v[4] + v[7], 0f0) : 0f0)
    end
    iforst = bm_kodfor_remap(Int(s.plot.user_forest_code)) % 100
    fclass = bm_formcl(sp, iforst, d; frmcls = c.sp_form_class[sp])
    dbtbh = d * (1f0 - bark); dbhib = d - dbtbh
    h <= 17.3f0 && return (max(0.00272708f0 * (dbhib * dbhib) * h, 0f0), 0f0)
    tcf = bm_r6vol3(d, dbtbh, fclass, h, 1)
    vol4 = 0f0
    mtopp = tpd
    if d >= dbhmin && dbhib >= mtopp
        xlogs, ld1, _ = bm_r6dibs(d, fclass, mtopp, h)
        _, lv4 = bm_r6vol1(d, fclass, xlogs, ld1)
        nlog = Int(floor(xlogs)); nacc = (xlogs - nlog) > 0f0 ? nlog + 1 : nlog
        for k in 1:nacc; vol4 += bm_anint(lv4[k] * 10f0) / 10f0; end
    end
    return (max(tcf, 0f0), d >= dbhmin ? max(vol4, 0f0) : 0f0)
end

"FMSVOL VOL2HT = MAX(0.005454154·H, TCF) of an intact BM stem (fmsvol.f:150)."
function bm_snag_bole_cuft(s::StandState, sp::Int, d::Float32, h::Float32)::Float32
    (d < 1f0 || h <= 0f0 || sp < 1) && return 0f0
    return max(0.005454154f0 * h, bm_nocut_cuft(s, sp, d, h)[1])
end

"""
    r6_behre_vol(d, hv, bark, fclass, dbhmin, lbf, lft; mtopp = 4.5f0) -> (VOL1, VOL2, VOL4, HT1PRD)

NVEL R6VOL (VOLEQ 616BEHW***, region-6 Behre) as FVS's NATCRS calls it: total cubic VOL(1) (r6vol3 ZONE 1, or the
TTH≤17.3 cylinder), Scribner VOL(2) = Σ ANINT(log), merch cubic VOL(4) = Σ ANINT(10·log)/10 on the R6DIBS bucking to
TOPDIAM `mtopp` (= the variant's grinit TOPD: 4.5 BM/KT, 6.0 CI), and HT1PRD = 1 + Σ XLEN (0 when not bucked).
`lbf`/`lft` collect the per-log ECVOL pairs (or `nothing`). Shared by BM (minor species), KT on its region-6 forest
(Colville 621) and CI on its region-1 forest (Nez Perce 117, PY 616BEHW231). volinit.f:350-358 passes MTOPP straight
to R6VOL (no MRULES region dependence on this path).
"""
function r6_behre_vol(d::Float32, hv::Float32, bark::Float32, fclass::Integer, dbhmin::Float32, lbf, lft;
                      mtopp::Float32 = 4.5f0, intl = nothing, zone::Int = 1, pnwfix::Bool = false)
    d < 1f0 && return 0f0, 0f0, 0f0, 0f0              # r6vol.f:48 ERRFLAG 3
    ht1 = 0f0
    dbtbh = d * (1f0 - bark)                          # double bark thickness (fvsvol.f:153)
    dbhib = d - dbtbh
    vol2 = 0f0; vol4 = 0f0
    v1 = if hv <= (zone == 1 ? 17.3f0 : 33.6f0)       # R6VOL short-tree guard (TTH≤FC_HT):
        0.00272708f0 * (dbhib * dbhib) * hv          # r6vol.f:104 VOL(1)=0.00272708*(DBHIB*DBHIB)*TTH (NOT (K·d)·d)
    elseif dbhib < mtopp                              # r6vol.f:107-110: only the total cubic (R6VOL3) — no R6DIBS, so no
        bm_r6vol3(d, dbtbh, fclass, hv, zone)        # logs, VOL(2) = VOL(4) = 0, HT1PRD = 0 (R6DIBS would cut one log to
    else                                              # the top: FVSie_up ie_bft2 BFTOPD 14, yew 10.96": BdFt 0, jl had 114)
        v = bm_r6vol3(d, dbtbh, fclass, hv, zone)    # total cubic → VOL(1)
        # TOPDIAM = TOPD (no ×BARK, FVS abe179c7) (fvsvol.f) — the `mtopp` keyword
        xlogs, ld1, xl = zone == 1 ? bm_r6dibs(d, fclass, mtopp, hv) : r6dibs_zone2(d, fclass, mtopp, hv)   # log bucking → small-end diams
        # r6vol.f:121-125: HT1PRD = 1.0 + Σ XLEN(1:20) (TTH>0), identical for the CF and BF NATCRS calls
        # (same MTOPP=TOPD [×BARK until FVS abe179c7]); the TTH≤FC_HT cylinder branch above never reaches here (HT1PRD=0).
        if d >= dbhmin                                   # (DBHIB < MTOPP returned above, r6vol.f:107-110)
            ht1 = 1.0f0
            for k in 1:20; ht1 += xl[k]; end
        end
        lv1, lv4 = zone == 1 ? bm_r6vol1(d, fclass, xlogs, ld1) : r6vol1_zone2(d, xlogs, ld1, intl)   # per-log Scribner (VOL2) + merch cubic (VOL4)
        if pnwfix                                    # r6fix.f (628BEHW, R6VOL's PNW appraisal fix), total height given
            bf3216 = 0.1909f0 + (0.0006f0 * d) + (0.1349f0 * flog(hv)) - (0.0002f0 * Float32(fclass))
            for k in 1:20; lv1[k] = bm_anint(lv1[k] * bf3216); end
        end
        nlog = Int(floor(xlogs)); nacc = (xlogs - nlog) > 0f0 ? nlog + 1 : nlog
        for k in 1:nacc
            vol2 += bm_anint(lv1[k])                  # r6vol.f:176 VOL(2)=Σ ANINT(LOGVOL(1))
            # r6vol1.f (ZONE 1) INTBF: INTL14(LOGDIA(I,1), 16.0), the fractional top log at 8.0 ft → VOL(10) (r6vol.f:178)
            zone == 1 && intl_add!(intl, Float32(ld1[k]), k <= nlog ? 16f0 : 8f0)
            vol4 += bm_anint(lv4[k] * 10f0) / 10f0    # r6vol.f:174 VOL(4)=Σ round(LOGVOL(4)·10)/10
            # ECVOL (ecvol.f): per log k, r6vol.f:169-189 leaves LOGVOL(1,k)=ANINT, LOGVOL(4,k)=ANINT(·10)/10
            # and LOGDIA(k+1,1) = R6DIBS LOGDIA(k,1) (the 600-loop shift) = ld1[k].
            lbf === nothing || push!(lbf, (Float32(ld1[k]), bm_anint(lv1[k])))
            lft === nothing || push!(lft, (Float32(ld1[k]), bm_anint(lv4[k] * 10f0) / 10f0))
        end
        v
    end
    return v1, vol2, vol4, ht1
end
