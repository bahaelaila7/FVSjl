# =============================================================================
# volume.jl (inlandempire) — IE volume (chunk 8). Region-1 NVEL. Merch standards IDENTICAL to KT
# (ie/grinit.f: TOPD=4.5/DBHMIN=7, sp7=6; BFTOPD=4.5/BFMIND=7, sp7=6; stump=1). sp1-14,23 use Flewelling
# FW2 (I00FW2W<fia>, reuse cr_fw2_vol); sp15-22 (PM/RM/PY/AS/CO/MM/PB/OH) use DVE/Behre (reuse cr_dve_vol;
# Behre sp17 deferred). VOLEQ strings DUMPED from the live binary (VOLEQDEF VAR='IE', forest 118).
# NOTE: VOLEQDEF is forest-keyed; this is the forest-118 (iet01) default — a full voleqdef port covers all forests.
# =============================================================================

# IE per-species VOLEQ (dumped from live FVSie sitset VEQNNC, forest 118).
const IE_VOL_EQ = String[
    "I00FW2W119",  # sp1
    "I00FW2W073",  # sp2
    "I00FW2W202",  # sp3
    "I00FW2W017",  # sp4
    "I00FW2W260",  # sp5
    "I00FW2W242",  # sp6
    "I00FW2W108",  # sp7
    "I00FW2W093",  # sp8
    "I00FW2W019",  # sp9
    "I00FW2W122",  # sp10
    "I00FW2W260",  # sp11
    "I00FW2W012",  # sp12
    "I00FW2W073",  # sp13
    "I00FW2W019",  # sp14
    "102DVEW106",  # sp15
    "102DVEW106",  # sp16
    "616BEHW231",  # sp17
    "102DVEW746",  # sp18
    "102DVEW740",  # sp19
    "200DVEW746",  # sp20
    "101DVEW375",  # sp21
    "200DVEW746",  # sp22
    "I00FW2W260",  # sp23
]

# IE Colville NF (region-6, forest 621, IFOR==5) VOLEQ — VOLEQDEF is forest-keyed and Colville is IE's ONLY
# region-6 forest (ie/forkod.f JFOR: only 621 is R6; the other 10 are region-1). Region-6 assigns the INGY
# Flewelling subregion (I11/I12/I13 → GFSUB/PPSUB/WLSUB coefficients in cr_fw2_vol, applied via _fw2_ingy_frow)
# for the conifers and the region-6 GIRARD-form-class BEHRE equation (616BEHW###, → ie_behre_vol) for the
# minor species — NOT the region-1 FW2/DVE strings above. DUMPED verbatim from the live FVSie_g16 "NATIONAL
# VOLUME ESTIMATOR LIBRARY EQUATION NUMBERS" table for a forest-621 stand. (DF/LP/ES/AF resolve to the FW2 base
# row either way, so those were already bit-exact; WL/GF/WH/PP/MH pick up INGY subregion coefs, and every minor
# species — WB/LM/LL/PM/RM/PY/AS/CO/MM/PB/OH/OS — switches from FW2/DVE to Behre.)
const IE_VOL_EQ_COLVILLE = String[
    "I00FW2W119",  # sp1  WP
    "I11FW2W073",  # sp2  WL (WLSUB 11)
    "I11FW2W202",  # sp3  DF (base)
    "I11FW2W017",  # sp4  GF (GFSUB 11)
    "I11FW2W017",  # sp5  WH → GF equation (GFSUB 11)
    "I11FW2W242",  # sp6  RC
    "I11FW2W108",  # sp7  LP (base)
    "I13FW2W093",  # sp8  ES (base)
    "I11FW2W202",  # sp9  AF → DF equation (base)
    "I12FW2W122",  # sp10 PP (PPSUB 12)
    "I11FW2W017",  # sp11 MH → GF equation (GFSUB 11)
    "616BEHW101",  # sp12 WB Behre
    "616BEHW113",  # sp13 LM Behre
    "616BEHW072",  # sp14 LL Behre
    "616BEHW000",  # sp15 PM Behre
    "616BEHW066",  # sp16 RM Behre
    "616BEHW231",  # sp17 PY Behre
    "616BEHW746",  # sp18 AS Behre
    "616BEHW740",  # sp19 CO Behre
    "616BEHW321",  # sp20 MM Behre
    "616BEHW375",  # sp21 PB Behre
    "616BEHW998",  # sp22 OH Behre
    "616BEHW299",  # sp23 OS Behre
]

# ie/formcl.f COLVFC — Colville NF (IFOR=5, forest 621, a Region-6 forest) Girard form-class table,
# [IFCDBH 1..5, ISPC 1..23]. Column-major Fortran DATA transcribed to [ifcdbh, sp]. Region-1 IE forests
# ignore form class (their FW2/DVE routines don't use it) and get FC=80; Colville feeds it to the R6 Behre
# routine. A VOLUME/BFVOLUME field-6 FRMCLS > 0 replaces the table (ie/formcl.f:56-62).
const IE_COLVFC = permutedims(Float32[
    78 78 78 76 76 64 80 77 78 78 75 81 75 78 56 56 56 77 76 70 70 70 75
    80 78 76 78 78 65 82 79 76 80 78 82 75 76 56 56 60 77 78 70 70 70 78
    80 80 75 77 80 66 82 80 74 80 79 82 75 74 56 56 60 77 78 70 70 70 79
    82 80 74 76 80 66 80 80 74 82 79 80 74 74 56 56 60 77 78 70 70 70 79
    80 80 74 76 82 66 80 81 74 80 78 80 74 74 56 56 60 77 78 70 70 70 78])

# ie/formcl.f FORMCL: Region-6 Colville (IFOR=5) uses COLVFC; all other IE forests default FC=80.
@inline function ie_formcl(sp::Integer, ifor::Int, d::Real; frmcls::Real = 0f0)::Int
    frmcls > 0 && return frmcls_ifix(frmcls)                         # formcl.f: FRMCLS(ISPC) > 0 ⇒ FC = FRMCLS
    (ifor == 5 && sp >= 1 && sp <= 23) || return 80
    ifcdbh = Int(floor((Float32(d) - 1f0) / 10f0 + 1f0))
    ifcdbh < 1 && (ifcdbh = 1); Float32(d) > 40.9f0 && (ifcdbh = 5)
    return Int(IE_COLVFC[sp, ifcdbh])
end

# IE sp17 (PY, VEQNNC 616BEHW231) region-6 Behre volume — reuses the validated BM/SO R6 machinery
# (bm_r6vol3/bm_r6dibs/bm_r6vol1) with the IE form class. IE TOPD=BFTOPD=4.5 ⇒ MTOPP=4.5 [×BARK until FVS abe179c7] (fvsvol.f).
function ie_behre_vol(sp::Int, ifor::Int, d::Float32, h::Float32, bark::Float32; lbf = nothing, lft = nothing,
                      mtopp::Float32 = 4.5f0, frmcls::Real = 0f0)
    # R6VOL (616BEHW) via the one shared kernel r6_behre_vol (bluemountains/volume.jl); lbf/lft = ECVOL per-log capture.
    # `mtopp`: the NATCRS call's MTOPP — TOPD(ISPC) for the cubic call, BFTOPD(ISPC) for the board one (fvsvol.f:372-373).
    v1, vol2, vol4, ht1 = r6_behre_vol(d, h, bark, ie_formcl(sp, ifor, d; frmcls = frmcls), 0f0, lbf, lft; mtopp = mtopp)
    return (max(v1, 0f0), max(vol4, 0f0), max(vol2, 0f0), ht1)   # 4th = HT1PRD (fvsvol.f → HT2TD)
end

# IE's aspen, cottonwood, birch, pinyon and mountain-mahogany equations (102/101/200DVEW…) are NVEL direct volume estimators:
# nvel_dve (nvel_dve.jl) → R1KEMP, R1ALLENC, R2OLDV.

function compute_volumes!(s::StandState, ::InlandEmpire)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq
    ifor = Int(s.plot.forest_idx)
    c = s.control
    # The merch standards (ie/grinit.f:90-135 defaults: TOPD/BFTOPD 4.5, STMP/BFSTMP 1, DBHMIN/BFMIND 7 — LP 6 — as
    # changed by VOLUME/BFVOLUME) reach NATCRS per species; the Behre/DVE paths below keep their fixed tops.
    # `c.fvb.raw_bf` (FIAVBC's board call, _fiavbc_kernel_bf!) leaves out ie/vols.f:351-363's BFMIND/BFTOPD gate,
    # which _fiavbc_override! applies with the NSVB SCFV.
    rawbf = c.fia_nvb && c.fvb.raw_bf
    # fvsvol.f:90-96 IREGN = KODFOR/100 (KODFOR/10000 for a 5-digit code) — the NVEL region VOLINIT receives, whose
    # mrules.f merch rules the FW2 volumes follow: REGN 1 (FW2) COR='Y' (Scribner ×10 decimal-C), OPT 22; REGN 6 (the
    # Colville, KODFOR 621) COR='N' (raw Scribner, ANINT), OPT 23. jl hard-wired region 1 (MEASURED FVSie_g16
    # 374547584489998, KODFOR 621, 2015: RC 11.8" BdFt live 76 / jl 80, LP 12.6" MCuFt 36.9 / 36.6).
    iregn = fvsvol_iregn(s)
    bcor, mopt = iregn == 6 ? ('N', 23) : ('Y', 22)
    # vols.f:86-90 zeroes HT2TD for every record; FVSVOL/NATCRS then fills the FW2 merch-top heights.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    fill!(t.stale_ht2cf, 0f0); fill!(t.stale_ht2bf, 0f0)   # ie/vols.f:86-90 zeroes HT2TD in every MAXTRE slot
    htb = zeros(Float32, 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
        topd = c.sp_top_diam[sp]; stump = c.sp_stump_ht[sp]
        bftopd = c.sp_bf_topd[sp]; bfstmp = c.sp_bf_stump[sp]
        # ie/vols.f:351-363: D < BFMIND or D ≤ BFTOPD ⇒ BFV = 0 (label 150; SCFV is 0 outside FIAVBC)
        bfgate(bf) = (!rawbf && (d < bfmind || d <= bftopd)) ? 0f0 : bf
        # vols.f:132,150-151: BARK=BRATIO(ISPC,DBH_start,H) before `D=D+DG(I)/BARK` ⇒ projected cycles use the stashed
        # start-of-cycle bark (t.vol_bark) for the merch tops / DBTBH / CFTOPK; grown-DBH bark at cycle 0 / dead records.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : ie_bratio(sp, d)
        eq = veq[sp]
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call (DVE ⇒ no logs)
        if occursin("BEH", eq)                            # region-6 Behre (sp17 PY, 616BEHW231)
            # Broken/dead-top trees (trunc = break-ht·100, norm_ht = predicted full ht·100): FVS builds the
            # full-bole volume at NORMHT then trims to the break via the Behre form-class taper (cftopk/bftopk),
            # exactly as the FW2 variants do. (Validated vs FVSie_g16 treelist: D=11.7 broken tree 9.16/7.44/29.5
            # vs live 9.2/7.4/29.5.)
            broken = h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0
            hbase = broken ? Float32(t.norm_ht[i]) / 100f0 : h
            # fvsvol.f:245-251/356-373: IREGN 1 ⇒ BFPFLG = 0 ⇒ the board feet come from a second VOLINIT (MTOPP =
            # BFTOPD, STUMP = BFSTMP — R6VOL takes no stump — HT1PRD reset) whenever D ≥ BFMIND; the CF call runs on
            # TOPD. One call when the two tops agree (identical result). MEASURED FVSie_up ie_bfvol2 (BFVOLUME 7/14,
            # VOLUME TOPD 5): yew 15.3" BdFt 114 / Ht2TDBF 17.3 (jl had the 4.5" top: 249 / 83.4).
            if bftopd == topd
                tcf, mcf, bf, ht1 = ie_behre_vol(sp, ifor, d, hbase, bark; lbf = lbf, lft = lft, mtopp = topd, frmcls = s.control.sp_form_class[sp])
                htbf = ht1
            else
                tcf, mcf, _, ht1 = ie_behre_vol(sp, ifor, d, hbase, bark; lft = lft, mtopp = topd, frmcls = s.control.sp_form_class[sp])
                _, _, bf, htbf = ie_behre_vol(sp, ifor, d, hbase, bark; lbf = lbf, mtopp = bftopd, frmcls = s.control.sp_form_class[sp])
            end
            d >= dbhmin && (t.merch_top_cf[i] = ht1)           # fvsvol.f:337-339 (CF call)
            d >= bfmind && (t.merch_top_bf[i] = htbf)          # fvsvol.f:484-487 (BF call)
            if broken && tcf > 0f0 && hbase >= 4.5f0           # ie/cftopk.f:72-73 STMP/TOPD, bftopk.f:46-55 BFSTMP/BFTOPD
                vmax = tcf
                lv_note!(s.scratch, i, vmax, bark, hbase)
                tcf, mcf = cr_cftopk(tcf, mcf, d, hbase, vmax, bark, Int(t.trunc[i]), stump, topd)
                bf = cr_bftopk(bf, d, hbase, vmax, bark, Int(t.trunc[i]), bfstmp, bftopd)
            end
            t.cuft_vol[i] = max(tcf, 0f0)
            t.merch_cuft_vol[i] = d >= dbhmin ? max(mcf, 0f0) : 0f0
            t.saw_cuft_vol[i] = 0f0
            t.bdft_vol[i] = bfgate(d >= bfmind ? max(bf, 0f0) : 0f0)
            econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
            continue
        end
        if startswith(eq, "I")                            # Flewelling FW2 (sp1-14,23)
            # Broken/dead-top trees (vols.f:145-146,193): the full cubic/board is built at the
            # PREDICTED FULL HEIGHT (NORMHT), then trimmed to the standing broken stem via the
            # Behre taper (CFTOPK/BFTOPK, TOPD=4.5). Mirrors the Behre/DVE branches below and KT's
            # FW2 path. (Validated vs FVSie_g16 vols dump: D=15.04 NORMHT=57.81 ITRUNC=16 broken
            # redcedar VMAX 27.3 → TCF 14.84 / MCF 10.61.)
            broken = h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0
            hbase = broken ? Float32(t.norm_ht[i]) / 100f0 : h
            # sf_hs: MERLEN's merch-top height via the faithful SF_HS Newton (profile.f MERLEN → sf_hs.f), which also
            # supplies HT1PRD → HT2TD (fvsvol.f:337-339 cubic, :484-487 board).
            # fvsvol.f:355: a second VOLINIT (BF only, MTOPP = BFTOPD, STUMP = BFSTMP) when the board top or stump
            # differs from the cubic ones (BFPFLG = 0); one call otherwise.
            if bfstmp == stump
                v = cr_fw2_vol(eq, d, hbase; bark = bark, topd = topd, bftopd = bftopd, stump = stump, iregn = iregn,
                               board_cor = bcor, merch_opt = mopt, sf_hs = true, ht2td = htb,
                               log_bf = lbf, log_ft3 = lft)
                bfv = v[2]; htbf = htb[2]
            else
                v = cr_fw2_vol(eq, d, hbase; bark = bark, topd = topd, bftopd = topd, stump = stump, iregn = iregn,
                               board_cor = bcor, merch_opt = mopt, sf_hs = true, ht2td = htb, log_ft3 = lft)
                htcf = htb[1]
                vb = cr_fw2_vol(eq, d, hbase; bark = bark, topd = bftopd, bftopd = bftopd, stump = bfstmp, iregn = iregn,
                                board_cor = bcor, merch_opt = mopt, sf_hs = true, ht2td = htb, log_bf = lbf)
                bfv = vb[2]; htbf = htb[2]; htb[1] = htcf
            end
            d >= dbhmin && (t.merch_top_cf[i] = htb[1])
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(v[1], 0f0)
            mcf = d >= dbhmin ? max(v[4] + v[7], 0f0) : 0f0
            bf  = d >= bfmind ? bfv : 0f0
            if broken && tcf > 0f0 && hbase >= 4.5f0
                vmax = tcf
                lv_note!(s.scratch, i, vmax, bark, hbase)
                tcf, mcf = cr_cftopk(tcf, mcf, d, hbase, vmax, bark, Int(t.trunc[i]), stump, topd)
                bf = cr_bftopk(bf, d, hbase, vmax, bark, Int(t.trunc[i]), bfstmp, bftopd)   # bftopk.f BFSTMP/BFTOPD
            end
            t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = bfgate(max(bf, 0f0))
        else                                              # region-1/2 NVEL DVE (aspen/cottonwood/mm/birch/pinyon)
            # FVS routes these by VOLEQ prefix (R1KEMP / R1ALLENC / R2OLDV): PROD '02' cubic call, '01' board call.
            broken = h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0
            hbase = broken ? Float32(t.norm_ht[i]) / 100f0 : h
            v = nvel_dve(eq, d, hbase; live = i <= t.n, fclass = nvel_formclass(s, sp, d))
            vb = d >= bfmind ? nvel_dve(eq, d, hbase; board = true, live = i <= t.n, fclass = nvel_formclass(s, sp, d)) : _NVEL_ZERO
            tcf = max(v.v1, 0f0)
            mcf = d >= dbhmin ? max(v.v4 + v.v7, 0f0) : 0f0
            bf  = max(vb.v2, 0f0)
            # CFTOPK/BFTOPK (vols.f:191-193): broken-top trees have their full-height cubic + board
            # reduced to the standing broken stem via the Behre taper (ie/cftopk.f STMP/TOPD, bftopk.f BFSTMP/BFTOPD).
            if broken && tcf > 0f0 && hbase >= 4.5f0
                vmax = tcf
                lv_note!(s.scratch, i, vmax, bark, hbase)
                tcf, mcf = cr_cftopk(tcf, mcf, d, hbase, vmax, bark, Int(t.trunc[i]), stump, topd)
                # BFMAX = the board call's TVOL(1) (fvsvol.f:484): R1KEMP's '01' minimum is 0.1, not the cubic call's 2.4
                bf = cr_bftopk(bf, d, hbase, vb.v1 == 0f0 ? vmax : vb.v1, bark, Int(t.trunc[i]), bfstmp, bftopd)
            end
            t.cuft_vol[i] = max(tcf, 0f0); t.merch_cuft_vol[i] = max(mcf, 0f0)
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = bfgate(max(bf, 0f0))
        end
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end
