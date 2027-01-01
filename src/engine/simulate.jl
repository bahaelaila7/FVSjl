# =============================================================================
# simulate.jl — the projection cycle loop (FVS / TREGRO orchestration)
#
# Ported from: base/fvs.f (cycle loop) + base/tregro.f (per-cycle driver).
#
# After initialization, FVS projects the stand cycle by cycle: recompute stand
# density, grow diameters and heights, apply mortality and regeneration, then
# recompute statistics. This is the skeleton; mortality (C4), regeneration (C4)
# and volume/output (C5) are wired in as those chunks land.
# =============================================================================

"""
    setup_growth!(state)

One-time growth setup after initialization (the FVS LSTART pass): compute the
site-dependent diameter-growth constants (DGCONS) and run the diameter-growth
calibration against the input measured growth (COR). Needs density set first.
"""
function setup_growth!(s::StandState)
    setup_schedule!(s)
    setup_calibrate!(s)
end
"Between INITRE and stop point 7 (fvs.f:95-196): the establishment points and the cycle and activity schedule."
function setup_schedule!(s::StandState)
    dbg_setup!(s)
    esplt2!(s)                           # INITRE's last step (initre.f:553): the establishment points and their site data
    build_cycle_schedule!(s)             # CYCLEAT/TIMEINT → cycle-boundary year array (IY)
    mr_schedule!(s)                      # OPEXPN, OPCYCL, OPLIST and OPCSET(1) (fvs.f:154-183): the main report only
    dbg_icyc!(s, 1)                      # fvs.f:179 ICYC=1 for CRATET, until :213
    s.control.acts.maxsp = Int32(nspecies(s.variant))
    # MISTOFF (misin.f:446 MISFLG=.FALSE.) ⇒ MISDAM loads no rating from the damage codes (misdam.f:64; FVS reads the
    # tree records after the keywords, so a MISTOFF anywhere in the stand's keyword set applies to every record).
    s.control.misflg || fill!(s.trees.dmr, Int32(0))
    save_growth_input!(s)
    return s
end
"From stop point 7 on (fvs.f:197): CRATET, which fills in missing values and calibrates the growth equations."
function setup_calibrate!(s::StandState)
    # OC ORGANON: the CRATET ORGANON section (oc/cratet.f:155-401) runs BEFORE the FVS-native
    # missing-value dubbing — it dubs valid-ORGANON trees' missing HT/CR via ORGANON PREPARE
    # (PRDHT/PRDCR) and computes ACALIB. A blank-height ORGANON tree gets its ORGANON dub here;
    # dub_missing_heights! then only dubs the NON-ORGANON records (their HT is still 0). No-op
    # for other variants and for OC stands without a big-6 tree.
    # {oc,op}/sitset.f:322-329 load the ORGANON RVARS(1:5) once: neither a SETSITE (grincr.f:117-196 changes SITEAR/SDIDEF) nor
    # cratet's SDICHK (raises SDIDEF on an over-dense inventory) reaches EXECUTE's SITE_1/2 and MSDI_1/2/3. MEASURED FVSoc
    # 645182389126144: A1 6.47888 live vs 6.5562 from the post-SDICHK SDIDEF.
    (s.variant isa OregonCoast || s.variant isa Olympic) && (s.calib.organon_rvars = _organon_rvars_sitset(s, s.variant))
    mr_rdtout_place!(s)
    dbg_sec!(s, :sdicls); dbg_sdicls!(s; dead = true)                    # fvs.f:206
    dbg_sec!(s, :cratet)
    dbg_findag_note!(s)
    s.calib.cal_sp_order = _cratet_iref(s)            # the order of the rows of FVS_CalibStats (dbscalib.f:124)
    if s.variant isa OregonCoast || s.variant isa Olympic                     # PREPARE and its text stand ahead of the calibration table
        ht0 = copy(s.trees.height); cr0 = copy(s.trees.crown_pct)             # the counts of missing ones include those PREPARE fills
        dbg_sec!(s, :sitear)
        s.variant isa OregonCoast ? oc_organon_prepare!(s) : op_organon_prepare!(s)     # {oc,op}/cratet.f: dub HT/CR of the ORGANON trees + ACALIB
        dbg_sec!(s, :cratet)
        mr_calibration_open!(s, ht0, cr0)
    else
        mr_calibration_open!(s)
    end
    (s.variant isa OregonCoast || s.variant isa Olympic) && (dbg_sec!(s, :heights); dbg_prepare_crowns!(s))
    s.control.crn_lstart_pass = cr_any_missing_crown(s)   # cratet.f MISSCR (live + cycle-0 dead ICR≤0), after PREPARE, before any dub
    s.control.crn_lstart_pass && ev_opeval!(s, :cratet)   # a CRNMULT list of cycle 1: CRATET's CROWN fetches it, ICYC = 1 (fvs.f:179, 207)
    crn_lstart_species!(s)
    dbg_sec!(s, :sitear)
    s.plot.site_index = _sitear_isisp(s)              # initre.f:444, before CRATET changes SITEAR
    s.variant isa Utah && ut_cratet_site_adjust!(s)   # ut/cratet.f:99-150 50-yr-base SITEAR (TEMCCF on NOTRE-expanded PROB)
    s.variant isa Teton && tt_cratet_site_adjust!(s)  # tt/cratet.f:99-148 the same conversion, same NOTRE-expanded TEMCCF
    s.variant isa CentralIdaho && ci_cratet_site_adjust!(s)   # ci/cratet.f:127-168 WB/LM/PY, same TEMCCF
    dbg_any(s) && dbg_maical!(s)
    s.variant isa BritishColumbia && bc_cratet_site_adjust!(s)   # canada/bc cratet.f:70-110 PY 50-yr-base SITEAR
    dbg_sec!(s, :heights)
    maical!(s)                                        # after the site conversions
    dub_missing_heights!(s)              # CRATET — dub HT=0 / resolve broken-top NORMHT
    apply_growth_input_types!(s)         # GROWTH IDG/IHTG=1/3 — past DBH/HT field ⇒ increment
    dbg_cratet_dense!(s)
    dbg_sec!(s, :setup)
    setup_volume_equations!(s)           # VOLEQDEF — per-species NVEL equation ids
    isempty(s.control.sp_bf_vol_eq) && (s.control.sp_bf_vol_eq = copy(s.species.vol_eq)) # VEQNNB = default
    apply_voleqnum_overrides!(s)         # VOLEQNUM — user cubic / board equation numbers
    rpt_quiet(() -> fiavbc_sitset!(s), s)     # FIAVBC: NVB_REGION_CHECK + NVBEQDEF (sitset.f, METHC 10) — no-op otherwise
    compute_forest_type!(s)              # FORTYP — needed by dgf!'s forest-type term
    s.plot.inv_forest_type = s.plot.forest_type   # fortyp.f:1166 IF(ICYC.EQ.0) IIFORTP=IFORTP — the inventory forest type
    compute_density!(s)
    # INADV=1 (estb/esinit.f:87 ENTRY ESEZCR) is an INVENTORY property: vbase/initre.f:280-289 calls ESEZCR only when
    # fewer than 1 projectable tree record was READ (IREC1<1 ⇒ NOTREES auto-invoked; also :2753 for the NOTREES
    # keyword, which reads no trees ⇒ the same n==0 here). It is NOT the cycle-1 ITRN after a harvest: a cycle-1
    # clearcut leaves ITRN=0 at ESTAB but INADV stays 0, so the disturbance tally still applies the ESB−ESB1 inventory
    # calibration (estab.f:319,511). jl formerly latched INADV inside the cycle-1 tally on the POST-CUT count ⇒ an IE
    # cycle-1 THINDBH clearcut lost its ESB shift (−2.1972−ESB1 ≈ −1.59 logit) ⇒ PROB1 0.9066 vs live 0.6651 ⇒
    # 2012 TPA 1318 vs live 971 (FVSie_up). Read by the estb ESTAB ports (ie_autoes_establish!: IE/EM/KT/CI) and AK.
    s.trees.n < 1 && (s.estab.inadv = true; s.estab.inv_bare = true)
    snapshot_esb_inputs!(s)              # ESFLTR (fvs.f:201): freeze the AUTOES ESB inventory-calibration inputs
    dbg_sec!(s, :esfltr)
    ak_esfltr!(s)                        # AK ESFLTR (fvs.f:201): inventory per-point overstory BAAINV/TPAAINV
    esfltr_best_trees!(s)                # ESFLTR best trees (esfltr.f:72-181): an inventory TALLYONE's IDSDAT + IESTAT flags
                                         # (small-tree TPACRE + per-point overstory BAAINV) BEFORE any growth
    dbg_sec!(s, :setup)
    root_disease_setup!(s)               # WRD fvs.f RDMN1 init seam — inert unless an RDIN block is active
    mpb_sdlp!(s)                         # fvs.f:173 MPSDLP — INVMORT's infested and dead trees from the damage codes
    dfb_setup!(s)                        # DFB fvs.f DFBSCH init seam — RANSCHED auto-schedule; inert unless a DFB block is active
    # The DG-constant + calibration pass is variant-specific. NE's DGCONS is trivial
    # (ne/dgf.f:188 zeros DGCON/ATTEN/SMCON; the DG model reads B1/B2/B3 + SITEAR directly),
    # and an uncalibrated NE stand (no measured-DG input) has COR=0 — so the SN LSTART
    # calibration (which needs SN-only coefficient columns) is skipped for NE.
    # NOTE: the LSTART calibration is the SHARED dgdriv.f framework — BOTH variants calibrate DG/HT to
    # the stand's measured past growth (ne/dgdriv.f:8-11), only the `dgf!(s, s.variant)` DDS prediction
    # differs — so it runs for NE too (it was wrongly skipped: net01 HAS measured DG ⇒ COR≠0). NE's DGCONS
    # is just the bark copy (ne/dgf.f:188 zeros DGCON/ATTEN); init_crown_ratios! is SN CRATET (NE DG uses BAL).
    dbg_sec!(s, :rcon)
    dfint = s.control.growth_fint
    # DG-calibration TERM scale = YR/FINT (dgdriv.f:325). YR = the variant's NATIVE measurement period
    # (htg_period: 5 SN, 10 NE/CS), NOT a hardcoded 5 — the old `5f0/dfint` under/over-scaled NE/CS explicit
    # GROWTH FINT (growth_fint10: NE 14300→17746 bit-exact). The GROWTH FINT struct-default is 5 ("native"), so
    # treat dfint==5 (or unset) as YR ⇒ scale 1 for ALL variants (keeps NE/CS DEFAULT stands bit-exact —
    # net01/cst01 have no GROWTH keyword); only an EXPLICIT non-native FINT scales. Mirrors the `meas_fint`
    # convention in diameter_growth!. `growth_dg_set` (set in kw_growth! when the GROWTH keyword gives FINT)
    # distinguishes an EXPLICIT NE/CS `GROWTH FINT=5` (non-native ⇒ scale 10/5=2, growth_idg1) from the struct
    # default 5 — a plain default of 0 was tried and regressed ~1637 tests (the 5 default is relied on elsewhere).
    yr = htg_period(s.variant)
    dgscale = (s.control.growth_dg_set && dfint > 0f0) ? yr / dfint : 1f0
    if s.variant isa Southern
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                        # sets bark_a/bark_b + the SN DGCON
        dbg_sec!(s, :crown)
        dbg_sec!(s, :crown)
        init_crown_ratios!(s)             # CRATET — dub inventory crown (DENSE backdated-dbh CCF) before calibrate
        eastern_cratet_dead_pct!(s)       # the cycle-0 dead records' PCT from CRATET's dead-inclusive DENSE (TreeList)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa Northeast
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # bark copy (BKRAT); DGCON/ATTEN = 0
        # D39: NE DG uses BAL not crown, so the inventory crown was never dubbed ⇒ the cycle-0 FVS_TreeList
        # reported PctCr=0 (live's NE CRATET dubs it). CRATET (crown dub + its backdated dead-inclusive DENSE) runs
        # BEFORE the DGDRIV calibration, which rewrites the measured DG the backdating reads — so dub first, as CS/LS do
        # (MEASURED live FVSne 259381087489998: dubbed after calibration every dead VP crown was 1 point high).
        dbg_sec!(s, :crown)
        init_crown_ratios!(s)
        eastern_cratet_dead_pct!(s)       # cycle-0 dead records' PCT from CRATET's dead-inclusive DENSE (ne/cratet.f, as SN)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa CentralStates
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # DGCON=0, ATTEN=OBSERV, bark copy (BKRAT)
        dbg_sec!(s, :crown)
        _cs_init_crowns!(s)               # CRATET: dub missing crowns (backdated-dbh BA) before calibrate — cs/dgf.f reads CR
        eastern_cratet_dead_pct!(s)       # cycle-0 dead records' PCT from CRATET's dead-inclusive DENSE (cs/cratet.f, as SN)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa LakeStates
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # DGCON=0, ATTEN=OBSERV, bark copy (BKRAT) — same as CS
        dbg_sec!(s, :crown)
        _ls_init_crowns!(s)               # CRATET: dub missing crowns (ls/dgf.f reads CR); no-op when inventory crowns present
        eastern_cratet_dead_pct!(s)       # cycle-0 dead records' PCT from CRATET's dead-inclusive DENSE (ls/cratet.f, as SN)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa CentralRockies
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # DGCON=0, ATTEN, bark inert; enables c.sigma=SIGMAR for DG serial-corr
        compute_density!(s)               # current-stand density before the CRATET DENSE/crown dub
        cr_misscr = cr_any_missing_crown(s)   # cratet.f:503-522 MISSCR, before the dub fills the crowns
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET dub of MISSING (ICR=0) inventory crowns (cr/crown.f);
                                          # eastern variants call init_crown_ratios! here. Without it, 0.1" seedlings keep
                                          # crown_pct=0 ⇒ VARMRT CRI=0 ⇒ EFFTR (100−CRI)/100 = 20× too high ⇒ seedling
                                          # over-kill cascades to the whole stand's mortality distribution.
        _cr_dub_ages!(s; misscr = cr_misscr)  # CRATET age dub (cratet.f:535-552 FINDAG, AFTER :522 CROWN): ABIRTH from
                                          # height for un-aged trees, reading the :175 DENSE's BA/RELDEN snapshot and
                                          # CROWN's BADIST. Before calibration (FVS CRATET→DGDRIV order). Without it
                                          # htgf's AP floors to 1 ⇒ tall trees over-grow height 2-3× (the TopHt drift).
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa Kootenai
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # KT DGCON (DGHAB+DGFOR+elev/slope-aspect), ATTEN=OBSERV, bark=BKRAT
        compute_density!(s)               # current-stand density (BA/AVH/PCCF/PCT) + RELDEN before the dub
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # kt/cratet.f:598 `IF(MISSCR)CALL CROWN` — KT scans the live AND the
                                          # cycle-0 dead records for a missing crown and dubs them, against the
                                          # SAME backdated dead-inclusive DENSE as every other variant
                                          # (kt/cratet.f:182-184 `LBKDEN = IDG.LT.2; CALL DENSE`). jl had NO LSTART
                                          # crown call for KT at all — the same defect OC had — so every
                                          # missing-crown inventory record kept crown_pct=0 and KT's PCR/DUBSCR
                                          # crown model ran off it. MEASURED on the KT WRD control fixture with the
                                          # live crowns blanked: worst |jl-live| was 31 TPA / 51 BA, the largest
                                          # LSTART-dub residual of any variant.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa InlandEmpire
        dbg_sec!(s, :sitear)
        ie_cratet_site_adjust!(s)         # ie/cratet.f:80-118 LM/PY 50-yr-base SITEAR (TEMCCF from the tree list), once
        dbg_sec!(s, :rcon)
        maical!(s)
        rcon_dgcons!(s, s.variant)                     # IE DGCON (DGHAB+DGFOR+MAPDSQ/MAPCCF+elev/slope-aspect+site adj), ATTEN=OBSERV
        compute_density!(s)               # current-stand density for the crown dub
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET dub of MISSING (ICR=0) inventory crowns (ie/crown.f).
                                          # Was MISSING (like EM; #137 sibling) ⇒ missing-CR seedlings kept crown_pct=0
                                          # ⇒ ie regent HTG1=beta1+beta2·cr loses the crown term ⇒ never cross 4.5'
                                          # ⇒ DBH skipped ⇒ QMD frozen. IE's crown model already dubs d<3 at lstart.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa EasternMontana
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # EM DGCON/DGDSQ/DGCCF (DGHAB+DGFOR+MAPDSQ+elev/slope-aspect+site adj), ATTEN=OBSERV
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # em/cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN:
                                          # dub of MISSING (ICR=0) inventory crowns + the cycle-0 DEAD records
                                          # (em/crown.f DO 79). The shared helper also supplies the fvs.f:196
                                          # SDICLS SDIAC, so the EM-specific crown_sdi line master carried while
                                          # EM was still calling crown_ratio_update! directly is no longer needed.
                                          # Was live-only current density ⇒ 0.1" seedlings kept
                                          # crown_pct=0 ⇒ _em_smhtgf beta2·cr term = 0 ⇒ HTGR under-predicts ⇒
                                          # never cross 4.5' ⇒ DBH growth skipped ⇒ QMD frozen ⇒ dense self-thin
                                          # holds at the tiny-QMD target (#137). Live dubs these to CR 51-79%.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
        em_regent_aspen_calib!(s)         # aspen/PB (12,17): dub ABIRTH from height (cratet→pothtg) + seed the
                                          # REGENT small-tree HEIGHT self-calib HCOR (regent.f:1298-1365). Without
                                          # both, tiny aspen ran ABIRTH=1 + CON=1 ⇒ HEIGHT over-grew ~2× ⇒ the
                                          # inflated hk fed the aspen inverse-Wykoff DK ⇒ BA cyc1 ~2× (stand
                                          # 373796912489998: oracle 68 → jl 123). Runs after calibrate (dbh restored,
                                          # ht_growth = measured increment). The shared per-cycle attenuation decays CON.
    elseif s.variant isa Teton
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # TT DGCON (DGSIC·XSITE + DGFOR + aspect/slope/elev), DGDSQ, DGCCF, ATTEN, bark
        _tt_dub_ages!(s)                  # NC/OH (sp15,18) GENGYM height needs ABIRTH dubbed from height (cratet FINDAG,
                                          # IMODTY=4); no-op unless the stand has NC/OH. Other TT species use SBB (no age).
        compute_density!(s)               # density for the crown dub (fresh scalars for the ndead=0 path + dub_ages)
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # tt/cratet.f (== bm core: :242 `LBKDEN=IDG.LT.2; CALL DENSE` over live+dead
                                          # → :639 CROWN) — the shared backdated dead-inclusive DENSE, so DUBSCR reads the
                                          # BACKDATED point CCF / BA and the pre-dub AVHT40. TT's own dead-inclusive-only
                                          # init skipped the LBKDEN backdating: FIA 2783239010690 seedling DUBSCR TPCCF
                                          # 353.42 vs live 355.27 ⇒ CR .52695 vs .525 ⇒ ICR 53 vs 52 ⇒ SMHTGF drift.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa Utah
        # NB: the CRATET age-50 site-curve conversion (ut/cratet.f) is ALREADY applied once in site_setup!
        # (ut_cratet_site_adjust!, site_index.jl). Calling ut_cratet_siteconv! here too DOUBLE-CONVERTED the
        # site index for the RM-29/RM-32/Meyer site species (1,2,4,5,7,8,9,10,23) — e.g. LP-site FIA stand
        # 3626079010690: raw 46 → 30 (correct=live) → 20.8 (wrong), dropping DGCON ~0.178 ⇒ conifer DG/BA
        # under-grew ~8%. utt01 masked it (DF site species, not in the conversion groups). Removed the dup call.
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # UT DGCON (DGSIC·XSITE + DGFOR + aspect/slope/elev), DGDSQ, DGCCF, ATTEN, bark
        compute_density!(s)               # density for the crown dub
        ut_misscr = ut_any_missing_crown(s)   # ut/cratet.f:622-644 MISSCR, before the dub fills the crowns
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET dub of MISSING crowns (ut/crown.f) — was MISSING
                                          # (EM #137 sibling): missing-CR seedlings kept crown_pct=0 ⇒ ut regent VIGOR(CR)
                                          # lost the crown term ⇒ QMD freeze. UT crown model already dubs missing at lstart.
        _ut_dub_ages!(s; misscr = ut_misscr)  # ut/cratet.f:677 FINDAG after CROWN, on the CRATET-DENSE BA + backdated BAU
                                          # (CR-surrogate 17:19,22 htgf + aspen/oak/MC ABIRTH); no-op without aged species.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa BlueMountains
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # BM DGCON + SMCON (habitat-group SMHAB) + DGDSQ/DGCCF/ATTEN, POWER bark
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)          # CRATET (before DGDRIV): dead-inclusive DENSE → DUBSCR dub of missing-CR
                                          # inventory crowns. Without it dense read 0.1" seedlings keep crown_pct=0 ⇒
                                          # VIGOR floors at 0.30 ⇒ HTGR under-predicts ⇒ never cross 4.5' ⇒ DBH growth
                                          # skipped ⇒ small-tree DG/BA ~2× low (#149). bm/crown.f reads BA/AVH/TPCCF/RMAI.
        _bm_dub_ages!(s)                  # CRATET age dub (bm/cratet.f:656 FINDAG): ABIRTH from height for un-aged
                                          # trees. BM height growth recomputes SITAGE fresh each cycle (doesn't read
                                          # ABIRTH), so this feeds ONLY the Climate-FVS DMORT BIRTHYR (clmorts.f:170);
                                          # inert for non-climate runs. Aged per-cycle at line ~861 (gradd.f:205).
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa CentralIdaho
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # CI DGCON (DGHAB via ICHBCL + DGFOR + elev/slope-aspect + site adj), ATTEN
        compute_density!(s)               # current-stand density for the crown dub
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET dub of MISSING (ICR=0) inventory crowns (ci/crown.f).
                                          # Without it, 0.1" seedlings keep crown_pct=0 ⇒ rcr=1 starves the REGENT
                                          # small-tree height-growth crown term (CI_RG_CRSQ·rcr²) ⇒ seedlings never
                                          # reach breast height (4.5') ⇒ DBH growth skipped ⇒ small-tree DG ~35× low
                                          # (0.024 vs live 0.833) ⇒ mortality g-term too low ⇒ rip too HIGH (logistic
                                          # decreasing in g) ⇒ multi-cycle small-tree OVER-KILL. Mirrors the CR branch.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa BritishColumbia
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # BC V3 DGCON (ZNKONST/SSKONST via BEC PrettyName match) — chunk 3, V3 zones only
        compute_density!(s)               # current-stand density before the dub
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # canada/bc/cratet.f:529+ `IF(MISSCR)CALL CROWN` over the live AND the
                                          # cycle-0 dead records, against the same backdated dead-inclusive DENSE
                                          # (bc/cratet.f:206 `LBKDEN = IDG.LT.2`). jl had NO LSTART crown call for BC
                                          # at all — the same defect KT and OC had. Records of 2 cm and more take the V3 PCR model, smaller ones
                                          # DUBSCR (britishcolumbia/crown.jl).
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
        dm_init!(s)                       # #196 C1: seed NEWSPRED per-tree initial DMR from damage codes (inert until C6)
    elseif s.variant isa Klamath
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # NC DGCON (DGFOR/MAPLOC default + DGLAT2 site sp2/6/9 + redwood ln SITEAR) — chunk 3
        # NC calibration SCALE = YR/FINT_meas: NC's DG MODEL basis is 5-yr (blkdat YR=5.0) but the measured past-DG
        # period defaults to IFINT=10 (nct01 "TALLY 2 AT 10 YEARS") ⇒ SCALE=5/10=0.5 (dgdriv.f:419,328 TERM·SCALE).
        # When a GROWTH keyword sets the remeasurement FINT, dgscale=yr/dfint IS that YR/FINT_meas already (so use
        # it directly); only the NO-GROWTH default (dgscale=1) needs the 10-yr-measurement 0.5. Other western
        # variants have YR=IFINT ⇒ scale 1; NC is the unique YR=5-with-10yr-default-measurement case.
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # CRATET DENSE (DEAD-INCLUSIVE) → DUBSCR/Weibull dub of MISSING (ICR=0)
                                          # inventory crowns (nc/crown.f). Was MISSING (like IE #137/EM) ⇒ 0.1"
                                          # seedlings kept crown_pct=0 ⇒ htgr5 CR² term=0 ⇒ QMD frozen. Now dubs
                                          # them; the dead-inclusive AVH (standing-dead heights enter AVHT40)
                                          # feeds DUBSCR's BCR8·AVH term ⇒ correct seedling crown (else AVH≈
                                          # seedling height ⇒ crown ~4pts high ⇒ htgr5 over-growth ⇒ over-mort).
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = s.control.growth_dg_set ? dgscale : 0.5f0)
    elseif s.variant isa SoutheastAlaska
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # AK DGCON (0 + ln COR2 if READCORD), ATTEN=OBSERV; AK bark via ak_bratio in the driver
        compute_density!(s)               # current-stand density for the crown dub (point BA/BAL/TPA + point-Zeide inputs)
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET/DUBSCR dub of MISSING (ICR=0) inventory crowns (ak/crown.f);
                                          # D<1 seedlings draw a bounded-normal crown (ak/dubscr.f, RNG-aligned via bachlo).
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa WestCascades
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # WC DGCON (DGFOR/MAPLOC + elev/aspect + King's-SI WO transform) — chunk 3
        compute_density!(s)               # current-stand density (RELDEN) for the crown dub SCALE
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET dub of MISSING (ICR=0) inventory crowns
                                          # (wc/crown.f). Missing-CR seedlings would keep crown_pct=0 ⇒ the regent/
                                          # mortality crown term starves (EM #137 class). wct01's inventory crowns are
                                          # all present ⇒ this lstart pass bypasses every tree (verified vs the live
                                          # LSTART CROWN dump: ICR array unchanged), but it is on the setup path and
                                          # gates real-FIA seedling stands. d<1" missing crowns → wc/dubscr.f (bachlo).
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa PacificNorthwest
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # PN DGCON (20-group; SS g18, WO King's-SI g19, no JFOR remap) — chunk 3
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # pn/cratet.f:162-164 DENSE over live+dead (LBKDEN) → CROWN: Weibull
                                          # dub of missing live crowns + DUBSCR of D<1 AND of the cycle-0 DEAD records
                                          # (pn/crown.f DO 79). Was live-only density + no dead dub ⇒ the dead-record
                                          # BACHLO draws were never consumed ⇒ the whole DGSCOR stream ran 3 draws
                                          # behind live FVS (WRD fixture S248112: ctrl BA +62 by 2090).
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa EastCascades
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # EC DGCON (32-species uncompressed; WO King's-SI sp28, MH/OS ×3.281) — chunk 3
        compute_density!(s)               # current-stand density (RELDEN) for the crown dub SCALE
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET/DUBSCR dub of MISSING (ICR=0) inventory crowns (ec/crown.f)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa CentralCalifornia
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # CA DGCON (50-species / 13-group-compressed; ln(SITEAR) form for GS/RW) — chunk 3
        compute_density!(s)               # current-stand density (RELDEN) for the crown dub SCALE
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. CRATET/DUBSCR dub of MISSING (ICR=0) inventory crowns (ca/crown.f)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa SouthCentralOregon
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # SO DGCON (33-species uncompressed; RMAI/maical + DGSIC/DGMAI Prognosis terms) — chunk 3
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # so/cratet.f:164-172 (identical to bm) backdated dead-inclusive DENSE →
                                          # CROWN: DUBSCR d<1 seedlings + the cycle-0 DEAD records (so/crown.f DO 79)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa WestSierra
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # WS DGCON (43-species uncompressed; ws/dgf.f ENTRY DGCONS) — chunk 3
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # ws/cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN: Weibull
                                          # dub of missing crowns, ws/dubscr.f for d<1 seedlings AND the cycle-0 DEAD
                                          # records (DO 79). RELDEN is set by compute_density! for every variant now.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)
    elseif s.variant isa OregonCoast
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # oc/cratet.f:461 RCON → oc/dgf.f ENTRY DGCONS (DGCON/DGDSQ, ATTEN=OBSERV)
        compute_density!(s)               # current-stand density (BA/AVH/PCCF/PCT) + RELDEN before the dub
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # oc/cratet.f:463-499 (== bm core) backdated dead-inclusive DENSE →
                                          # :856 `IF(MISSCR) CALL CROWN`. oc/crown.f LSTART dubs the records whose
                                          # crown is STILL missing after oc_organon_prepare! (which only reloads
                                          # HT/CR for IORG=1 trees): ca/dubscr.f for d<1, the rank-Weibull /
                                          # RW-GS logistic for d>=1, plus the cycle-0 DEAD records (DO 79 :448).
                                          # Was entirely MISSING ⇒ every IORG=0 seedling and every dead record kept
                                          # crown_pct=0, and the DO 79 DUBSCR draws were never consumed.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)   # oc/cratet.f:875 CALL DGDRIV (LSTART): the large-tree DG
                                          # self-calibration (oc/dgdriv.f:597-1080, == op/dgdriv.f but for the species
                                          # lists) — DO 105 inside-bark DG, DGF(WK3) on the backdated stand, COR/WCI/
                                          # SIGMA/VARDG. Was entirely MISSING ⇒ COR=0 for the FVS-native (IORG=0) trees
                                          # and the measured outside-bark DG kept in the cycle-0 tree list.
    elseif s.variant isa Olympic
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # op/dgf.f ENTRY DGCONS — per-species site DGCON (FVS-native IORG=0 trees)
        compute_density!(s)               # current-stand density (BA/AVH/PCCF/PCT) + RELDEN (op/ccfcal.f CCF)
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # cratet.f (== bm core) backdated dead-inclusive DENSE → CROWN. op/crown.f LSTART dub of MISSING inventory crowns
                                          # (Weibull rank d≥1; op/dubscr.f d<1); ORGANON-dubbed HT/CR already set by op_organon_prepare!.
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)     # op/dgdriv.f LSTART large-tree DG COR (SIGMAR/OBSERV/
                                          # PSIGSQ=0.0898, op_bratio in BOTH the backdating AND the TERM bark).
                                          # WF COR = +0.03379 bit-exact vs live FVSop_clean (op2c_dbg.out:344).
    elseif s.variant isa Ontario
        dbg_sec!(s, :rcon)
        rcon_dgcons!(s, s.variant)                     # canada/on/dgf.f ENTRY DGCONS: DGCON=0, SMCON=0, ATTEN=OBSERV; Penner
                                          # large-tree DG reads its coeffs directly, bark via on_bratio in the driver.
        compute_density!(s)               # current-stand density before the CRATET DENSE
        dbg_sec!(s, :crown)
        crown_init_lstart_dead_inclusive!(s)  # canada/on/cratet.f:159-161 `LBKDEN = IDG.LT.2; CALL DENSE` over the live
                                          # AND cycle-0 dead records (deleted only after it), then :501 `IF(MISSCR) CALL
                                          # CROWN` — the TWIGS dub (canada/on/crown.f, ON_BCR1..4) reads THAT density's
                                          # BA: backdated by the measured DG, dead-inclusive. jl dubbed on the current
                                          # live-only BA (FIA 245908831010661, 16 measured DG + 3 dead: seedling ICR 37/27
                                          # vs live 39/30) — the bm-core shared helper, as for every western variant.
        # That DENSE also leaves the cycle-0 dead records' BAPctile (cratet_dead_pct, backdated WK5 in the IND1-seeded
        # RDPSRT order); their PtBAL stays 0 — ptbal.f CASE('CS','LS','NE','ON') walks the live records only.
        fill!(s.calib.cratet_dead_ptbal, 0f0)
        dbg_sec!(s, :dgdriv)
        calibrate_diameter_growth!(s; scale = dgscale)   # canada/on/cratet.f → DGDRIV (LSTART, after CROWN/AVHT40):
                                          # dgdriv.f DO 155-202 — SIGMA=SIGMAR (on/blkdat.f), COR fit for measured-DG
                                          # species (FN≥FNMIN), else DO 191 OLDRN=BACHLO(0,SIGMA) bounded by DGSD·SIGMA
                                          # (RNG draws, species order), DO 195 VARDG=(e^{σ²}−1)e^{σ²}/VMLT. Was MISSING ⇒
                                          # VARDG=0 ⇒ SSIGMA=0 ⇒ the tripled records all grew at the expected DG (no
                                          # FU/FM/FL spread; ont01 cyc1 PW DG .0658 cm ×3 vs live .0615/.0795/.0509) and
                                          # the whole RNG stream sat ahead of live by the skipped OLDRN draws.
    end
    # HCOR is ONE array in FVS: the LSTART REGENT calibration stores the raw ln(CORNEW) in it, and dgdriv.f:186-207
    # overwrites it (WCI+CORMLT·DIFH) only for a species with records at that DGDRIV (`I1=ISCT(ISPC,1); IF(I1.EQ.0) GO TO
    # 50`). A species absent at the cycle-1 DGDRIV (every species after an inventory-year clearcut) keeps the RAW value,
    # and ESTAB's REGENT(LESTB) grows its new regen with CON=RHCON·EXP(HCOR_raw). jl kept the attenuated copy at 0 until
    # the first attenuation. MEASURED FVSem_up (THINDBH 1990 clearcut, ESGENT trace): DF regen HTG 0.13676834 = 0.1·1.37
    # (DF SMALL TREE HEIGHT scale factor 1.37), jl 0.1.
    copyto!(s.calib.htg_cor_small, s.calib.htg_cor_init)
    dbg_sec!(s, :rcon); dbg_rcon!(s)
    dbg_sec!(s, :regent); mr_calibration_htg!(s)
    dbg_sec!(s, :miscnt); dbg_any(s) && (_tr_misin_itype(s); _tr_miscnt(s))
    mr_calibration_mis!(s)
    cratet_findag_dub!(s)                 # cratet.f "ESTIMATE MISSING TOTAL TREE AGES" (FINDAG → ABIRTH) for the
                                          # variants whose own growth never reads ABIRTH (Climate-FVS BIRTHYR only)
    # SDICHK — reset the species SDImax when the inventory is over-dense. Every variant's cratet.f calls it LAST
    # (after the CROWN dub, the DGDRIV/REGENT calibration and the final DENSE), so the dub and the calibration read the
    # unreset SDIDEF. AK FIA 10708179010497: resetting first gave XMAXPT 711.63 vs live 614.10 ⇒ crowns 1-3 pts high.
    dbg_sec!(s, :miscnt)
    dbg_cratet_dense2!(s)
    sdi_max_check!(s)
    mr_orgtab!(s)                         # {oc,op}/cratet.f CALL ORGTAB
    dbg_cratet_end!(s)
    dbg_icyc!(s, 0)                       # fvs.f:213
    dbg_sec!(s, :cwidth)
    dbg_any(s) && dbg_cwidth!(s)
    cwidth!(s)                            # fvs.f:207 CWIDTH — initial CRWDTH(I) after CRATET (IE/EM stored)
    dbg_sec!(s, :vols)
    dbg_any(s) && dbg_volkey!(s)
    wpbr_setup!(s)                        # fvs.f:361-362 BRSETP + BRPR, after CRATET: BRHTBC reads the dubbed ICR; inert without BRUST
    return s
end

"""
    build_cycle_schedule!(s)

Build the cycle-boundary year array (`control.cycle_year`, the FVS IY) from NUMCYCLE +
TIMEINT + CYCLEAT, mirroring base/fvs.f:106-135. Each cycle's length is its TIMEINT
per-cycle override (`cycle_lengths[k]`) or the uniform `control.year` (default 5); the
lengths are cumulated onto the inventory year (`cycle_year[1]`, INVYEAR) to give the
calendar year at each boundary. CYCLEAT then inserts each requested year as a NEW boundary
strictly inside the run (never extending the end or moving the start), bumping the effective
cycle count `ncycle_eff` (capped at MAXCYC). Idempotent: recomputes purely from the
immutable inputs (cycle_year[1], ncycle, cycle_lengths, cycleat_years), so the per-stand
double-call from setup is safe. For uniform cycles `cycle_year[k+1] == cycle_year[1] + k·per`
exactly, so routing the year derivations through this array is bit-exact for snt01.
"""
function build_cycle_schedule!(s::StandState)
    c = s.control
    if c.ev_x.ppe_iy !== nothing                        # a stand of a landscape run: INSTND's schedule (ppe_run.jl)
        copyto!(c.cycle_year, c.ev_x.ppe_iy); return s
    end
    isempty(c.iy_expn) || return s                      # the run has changed the cycles itself (set_cycles!)
    ncyc = Int(c.ncycle); ncyc < 1 && (ncyc = 1); ncyc > MAXCYC && (ncyc = MAXCYC)
    per = round(Int, c.year); per < 1 && (per = 5)
    iy = c.cycle_year
    @inbounds for k in 2:MAXCY1                         # cumulate per-cycle lengths → boundary years
        # the 40th cycle: GRINIT gives a length to IY(1:MAXCYC) and -1 to IY(MAXCY1), which fvs.f:112 makes 10, also in the variants whose cycles have 5 years; TIMEINT for all cycles sets it
        len = c.cycle_lengths[k] > 0 ? Int(c.cycle_lengths[k]) : k == MAXCY1 && !c.ev_x.timeint_all ? 10 : per
        iy[k] = iy[k-1] + Int32(len)
    end
    for yr in c.cycleat_years                           # CYCLEAT insert (fvs.f:116-135)
        (yr <= iy[1] || yr >= iy[ncyc+1]) && continue   # don't extend end / move start
        @inbounds for i in 1:ncyc
            if iy[i] < yr < iy[i+1]
                ncyc += 1; ncyc > MAXCYC && (ncyc = MAXCYC)
                for k in ncyc+1:-1:i+2; iy[k] = iy[k-1]; end
                iy[i+1] = Int32(yr)
                break
            end
        end
    end
    c.ncycle_eff = Int32(ncyc)
    return s
end

"""
Calendar year at the start of cycle `cyc` (0-based) from the IY schedule (build_cycle_schedule!).
Falls back to the uniform derivation `cycle_year[1] + cyc·per` when the schedule has not been
built yet (a boundary of 0), so direct callers that skip `setup_growth!` still get the right year.
"""
function cycle_year_at(c::Control, cyc::Integer)
    y = Int(c.cycle_year[cyc + 1])
    y > 0 && return y
    per = round(Int, c.year); per < 1 && (per = 5)
    return Int(c.cycle_year[1]) + Int(cyc) * per
end
# The date of an activity (base/opexpn.f:40-44, base/opcycl.f). Once, at the start of the run, OPEXPN turns a date from 1 to MAXCYC (40) into
# the year in which that cycle starts, and copies a date <= 0 into every cycle; every other date is a calendar year, also one from 41 to 999.
# OPCYCL then gives each activity to the first cycle that ends after its date, so cycle 1 also takes all dates before the inventory year.
# FVSjl keeps the date as written and asks `expn_date`. An activity added during the run (OPADD, OPSCHD, OPCOPY, OPREDT) has a year in FVS,
# whatever its size: in a run that starts in year 0 it may be below 41, and `run_dated` marks it so that `expn_date` leaves it alone.
const RUN_DATED = 8_000_000                              # (exact in a Float32)
"The date to store for an activity added during the run in calendar year `y`."
@inline run_dated(y::T) where {T<:Integer} = y <= MAXCYC ? T(y + RUN_DATED) : y
"The calendar year of the activity date `d` (> 0, or marked by `run_dated`)."
@inline expn_date(c::Control, d::Integer)::Int =
    d >= RUN_DATED ÷ 2 ? Int(d) - RUN_DATED : 1 <= d <= MAXCYC ? expn_year(c, d) : Int(d)

"""
    opexpn_due(c, d, cs, ce, fvscyc) -> Bool

OPFIND's test for an activity dated `d` in cycle `fvscyc` (1-based) = [cs, ce). MEASURED FVSie_up THINBBA / FERTILIZ / SIMFIRE / FMORTMLT / PLANT
dated 0.0: "DONE IN" every cycle; FVSop_up THINBBA 2015 on a 2022 inventory: "DONE IN 2022". OPEXPN ran on the cycles of that moment, so after a
later insertion (`set_cycles!`) an undated activity has no copy in the inserted cycle.
"""
@inline opexpn_due(c::Control, d::Integer, cs::Integer, ce::Integer, fvscyc::Integer) =
    d <= 0 ? (isempty(c.iy_expn) || any(k -> cs <= c.iy_expn[k] < ce, 1:Int(c.iy_expn[end]))) : opcycl_hit(expn_date(c, d), cs, ce, fvscyc)
"OPCYCL: the calendar year `y` falls in cycle `fvscyc` = [cs, ce)."
@inline opcycl_hit(y::Integer, cs::Integer, ce::Integer, fvscyc::Integer) = y < ce && (cs <= y || fvscyc == 1)

"""The year OPEXPN gave the cycle number `d` (1..MAXCYC). A cycle that starts in year 0 (no inventory year) leaves the number: year `d` (opexpn.f:41).
So does a cycle after the last one in a landscape run: there IY is 0 behind it (ppbase/sched.f), while a run of one stand fills all of IY."""
function expn_year(c::Control, d::Integer)
    y = !isempty(c.iy_expn) ? Int(c.iy_expn[min(Int(d), MAXCY1)]) : c.ev_x.ppe_iy !== nothing ? Int(c.ev_x.ppe_iy[d]) : cycle_year_at(c, d - 1)
    return y > 0 ? y : Int(d)
end

"""
    set_cycles!(s, iy, ncyc)

The run itself changes its cycles (INSCYC, or DFTMGO cancelling one): IY and NCYC, with the years OPEXPN used kept for the dated activities.
"""
function set_cycles!(s::StandState, iy::AbstractVector{<:Integer}, ncyc::Integer)
    c = s.control
    isempty(c.iy_expn) && (c.iy_expn = vcat(c.cycle_year[1:MAXCY1], Int32(max(c.ncycle_eff, 1))))   # the last entry: NCYC
    c.cycle_year[1:MAXCY1] .= iy[1:MAXCY1]; c.ncycle_eff = ncyc
    op_incr!(s, _op_iy(s), Int(c.cycle) + 1, _op_ncyc(s))              # OPCYCL, OPCSET
    return
end

"Calendar year at the start of the current cycle (`control.cycle`)."
current_cycle_year(s::StandState) = cycle_year_at(s.control, Int(s.control.cycle))
"Length in years of cycle `cyc` (0-based) = next boundary − this boundary."
cycle_period_at(c::Control, cyc::Integer) = Int(c.cycle_year[cyc + 2] - c.cycle_year[cyc + 1])

"""
    mbacal!(s)

base/mbacal.f, called by DENSE and CRATET: a stand with trees and no site species yet (ISISP = 0) takes the species with the most basal area;
of equal ones the last. Only KT gets here: every other variant's GRINIT or SITSET sets a species. Once set it stays, so BARANK is summed
once. LSITE (the first test of mbacal.f) is only set together with ISISP. STNDSI, the Event Monitor's SITE, is not computed again here:
it stays 0 until a SETSITE (`site_from_trees`).
"""
function mbacal!(s::StandState)
    p = s.plot; t = s.trees
    (t.n <= 0 || p.site_species > 0) && return s
    b = p.sp_ba_rank; fill!(b, 0f0)
    @inbounds for i in 1:t.n
        b[t.species[i]] += 0.005454154f0 * t.tpa[i] * t.dbh[i] * t.dbh[i]
    end
    mdx = 0; xmax = 0f0
    for k in 1:nspecies(s.variant)
        xmax > b[k] || (mdx = k; xmax = b[k])
    end
    p.site_species = Int32(mdx); s.control.site_from_trees = true
    return s
end

"""
    compute_density!(state)

Recompute the per-cycle stand density quantities the growth models read:
basal area, average dominant height (AVH), and per-point basal area (PTBAA).
"""
function compute_density!(s::StandState; cratet_ind::Bool = false, site::Bool = true)
    site && mbacal!(s)
    s.plot.basal_area = stand_ba(s)
    s.plot.avg_height = stand_top_height(s; cratet_ind = cratet_ind)
    # RMSQD (stand quadratic mean diameter, inches) — DENSE computes it into COMMON (dense.f:250) and the growth models read
    # THAT value, not a fresh sum: ON's Penner dgf! (p.qmd*ON_INtoCM), LS BALMOD, and every aspen DGFASP (REL=D/RMSQD,
    # GOFAD). The CUTS-entry TREDEL (cuts.f:255-275) drops last cycle's dead records WITHOUT a DENSE, so a fresh sum over
    # the compacted, re-sorted list rounds differently (MEASURED FVStt_up ttfs RRTYPE 3 + SIMFIRE 2002, instrumented
    # tt/dgf.f:566 cycle 2: RMSQD 0x411C9BC4 = the 1164-record DENSE, jl's fresh 1118-record sum 0x411C9BC3 ⇒ aspen DG
    # 8-16 ULP on 6 records).
    s.plot.qmd = stand_qmd(s); s.density.tprob = stand_tprob(s)
    point_basal_area!(s; cratet_ind = cratet_ind)
    point_density!(s)                  # PCCF/PTPA per point (regen crown ratio + TCONDMLT weights)
    stand_pct!(s; cratet_ind = cratet_ind)  # PCT = stand BA percentile (for DGF competition)
    # RELDEN = stand CCF, set by DENSE for EVERY variant (dense.f → CCFCAL sum). This was a per-variant whitelist
    # (KT IE EM TT UT BC BM CI EC SO WS OP); PN/WC/NC/CA read p.relative_density in crown.f SCALE (and NC in dgf!)
    # but were never set ⇒ RELDEN=0 ⇒ crown SCALE capped at 1.0 ⇒ every crown dubbed/updated high ⇒ one-directional
    # growth over-prediction (PN WRD fixture S248112: BA +59 by 2090). Engine consumers (LPMPB, COVER, DFTM,
    # establishment) likewise read 0 for any non-whitelisted variant. Set at whatever t.n is current: the backdated
    # calibration pass runs dead-inclusive (RELDM1), the growth-cycle pass live-only — FVS's DENSE→DGF/CROWN flow.
    # BC included: canada/bc links base dense.f (species-major RELDSP over IND1); its flat record-order bc_stand_ccf put
    # RELDEN 1-2 ULP off (MEASURED FVSbc_dbfix SkyRanch-Control cycle-2 REGENT RELDEN 4135C00A live / 4135C073 jl ⇒ every
    # small-tree HTGRL 1-3 ULP low).
    s.plot.relative_density = stand_ccf(s)
    s.variant isa SouthCentralOregon && s.fire !== nothing && _so_sngcoe_california(Int(s.plot.user_forest_code)) && _api_reldsp!(s)   # RELDSP: so/fmcfmd.f reads it
    return s
end

# DENSE's per-point CCF (point_density!) over the CURRENT records, leaving density.point_ccf/point_tpa untouched.
function _fresh_point_ccf(s::StandState)
    d = s.density; pccf = d.point_ccf; ptpa = d.point_tpa
    out = similar(pccf)
    d.point_ccf = out; d.point_tpa = resize!(s.scratch.pt_tpa_tmp, length(ptpa))
    point_density!(s)
    d.point_ccf = pccf; d.point_tpa = ptpa
    return out
end

"Number of early cycles that use deterministic record tripling (FVS ICL4)."
const TRIPLE_CYCLE_LIMIT = 2

# Western variants whose establishment runs the SHARED `estb/` model AND run the recurring AUTOES natural
# tally: estab.f:1493 calls ESGENT (esgent.f:49 → SPESRT) whenever new regen records were added this cycle,
# rebuilding IND1 in ascending physical order and DISCARDING the post-TRIPLE REASS lineage interleave. Without
# the reset, a stand that keeps adding AUTOES natural regen across tripled cycles mis-orders the per-tree
# DGSCOR/REGENT RNG draws (the IE `none` +BA over-production, fixed for IE at 80d96174). Only IE and EM run the
# recurring AUTOES tally in jl (`ie_autoes_establish!`, simulate.jl above; CI joined below), so only they exercise this gap —
# a stratified 120-stand `none` A/B vs FVSem_g16 measured EM at 42/47 changed stands improved (many
# −1 BA rel−25% → bit-exact), meanFinalBA bias −0.72→−0.41. UT/BM/TT do NOT run AUTOES: on `none` they add
# no records (reorder never fires) and on `plant` the one-shot bare-stand planting fires the gate only where
# sort_key is already ascending (measured `changed=false`), so the reorder is a measured no-op for them — they
# are deliberately EXCLUDED until a regime that exercises their tripled-lineage establishment is measured.
# CI links the same estb/esgent.f (FVSci_sourceList.txt): its stocked tally (STOCKADJ>0 on an IFORCD forest) adds natural
# regen in the continuation cycle too, so the tripled-cycle REASS order must be reset there as well (MEASURED FVSci_up
# forest 117 STOCKADJ 1 + PLANT DF: cycle-3 DGDRIV species walk 4,5,7,10,…,129,330 = ascending; jl's lineage 330,4,331).
uses_estab_spesrt(v) = v isa InlandEmpire || v isa EasternMontana || v isa Kootenai || v isa CentralIdaho

"""
    fertilizer_growth!(s; fint)

FERTILIZE / FFERT (ffert.f): the 200-lb-N fertilizer response — a multiplicative boost to each
tree's squared-diameter change (DDS) and height growth for up to 10 years after application,
applied for the `iflen` of the cycle's years that fall in that window and scaled by the application
efficacy. Carries over across cycles via `ifert_date`/`ifert_eff`. No-op until a FERTILIZE keyword
fires (so default stands are unchanged). SN is outside the model's calibrated DF/GF range — Fortran
warns but still applies the (species-agnostic) factor, so we match.
"""
function fertilizer_growth!(s::StandState; fint::Float32 = 5f0, prob::AbstractVector{Float32} = s.trees.tpa)
    c = s.control; l = ppe_link(s)
    l === nothing || ((c.ifert_date, c.ifert_eff) = c.cycle == 0 ? (Int32(-1), 0f0) : l.P.ffcom)     # one FFCOM for all stands of a landscape run
    (l === nothing && isempty(c.fertilize_events) && c.ifert_date < 0) && return s
    yr = cycle_year_at(c, Int(c.cycle))   # IY schedule (TIMEINT/CYCLEAT-aware) = cycle START
    # OPCYCL containing-cycle bucketing: a FERTILIZE at a mid-cycle date (1995 in a 10-yr NE cycle 1990→2000)
    # activates THIS cycle, and FVS sets IFFDAT=IY(ICYC) — the cycle-START year, NOT the keyword date (ffert.f:75)
    # — so `ifert_date = yr` here is correct (full-cycle effect from the cycle start). Boundary dates unchanged.
    ce = cycle_year_at(c, Int(c.cycle) + 1); ce <= yr && (ce = yr + 1)
    last = typemin(Int)
    @inbounds for ev in c.fertilize_events           # a fert scheduled this cycle becomes active (OPDONE)
        # (FERTILIZ with a blank date is IDT=1, ffin.f:9-10)
        opexpn_due(c, Int(ev.year), yr, ce, Int(c.cycle) + 1) || continue
        dt = act_year(s, ev.year)
        dt < last && continue                        # OPSORT: date, then input order — the last one done stands
        last = dt; c.ifert_date = Int32(yr); c.ifert_eff = ev.params[1]
    end
    l === nothing || (l.P.ffcom = (c.ifert_date, c.ifert_eff))
    c.ifert_date < 0 && return s
    ifint  = round(Int, fint)
    ifstrt = yr - Int(c.ifert_date)
    ifstrt > 10 && return s                          # > 10 yr since application ⇒ effect gone
    iflen  = min(ifstrt + ifint, 10) - ifstrt        # years of fertilizer effect within this cycle
    iflen <= 0 && return s
    # ffert.f:99-133 — three warnings that only raise the exit code (RCDSET 1): a partial-cycle effect, a habitat (ICL5)
    # other than 520/530, and DF+GF (species 3+4) under half of RELDEN (RELDSP is DENSE's: PROB from
    # before this cycle's mortality and fire, `prob`; a 0/0 is NaN and never warns).
    iflen != 10 && (rcdset!(s, 1); rpt(s, "(/' ***** WARNING: FERTILIZER EFFECT IS BEING APPLIED FOR ',I2,' OF ',I2,' YEARS.  BIASED ESTIMATES MAY RESULT.')", iflen, ifint))
    _ev_cur_icl5(s) in (520, 530) || (rcdset!(s, 1); rpt(s, "(/' ***** WARNING: HABITAT CODE:',I4,' IS OUTSIDE THE RANGE OF THE FERTILIZER MODEL.')", _ev_cur_icl5(s)))
    let rsp = _ev_reldsp(s, prob)
        (rsp[3] + rsp[4]) / s.plot.relative_density < 0.5f0 &&
            (rcdset!(s, 1); rpt(s, "(/' ***** WARNING: SPECIES COMPOSITION IS OUTSIDE THE RANGE OF THE FERTILIZER MODEL.')"))
    end
    feff = c.ifert_eff
    t = s.trees; ba = s.plot.basal_area
    yr = htg_period(s.variant)                       # /CONTRL/ YR (5 SN, 10 for the 10-yr-native variants)
    # OC grew DBH/HT inline in its DG driver (organon_apply_growth!): FFERT reads the pre-UPDATE DBH/HT (the stash), and the
    # fertilized DG/HTG are then re-applied by organon_ffert_update! (UPDATE + CROWN follow FFERT in FVS, gradd.f:180,250).
    oc = s.variant isa OregonCoast && length(s.calib.oc_dbh0) == t.n
    tr = dbg(s, "FFERT") ? Dict{Int,Tuple{Float32,Float32}}() : nothing
    @inbounds for i in 1:t.n
        d = oc ? s.calib.oc_dbh0[i] : t.dbh[i]; d <= 0f0 && continue
        # ffert.f:150 BARKS=BRATIO(ISPC,D,HT(I)) — the variant's own bark ratio. The linear bark_a/bark_b cache is only
        # SN-family's BRATIO: it is 0 (⇒ 0.80 floor) for CR, a 0.9 stand-in for NC redwood, 1 ULP off KT's BKRAT, ….
        dib = d * variant_bratio(s, Int(t.species[i]), d, oc ? reinterpret(Float32, s.calib.oc_ht0[i]) : t.height[i])
        bal = (1f0 - t.crown_ratio[i] / 100f0) * ba   # basal area in larger trees (PCT in crown_ratio)
        rdds = fexp(0.1108f0 * flog(d) + 0.003004f0 * bal / flog(d + 1f0))   # ffert.f EXP/ALOG = glibc expf/logf (fmath.jl)
        rdds > 2.6f0 && (rdds = 2.6f0)
        dg  = t.diam_growth[i]
        dds = 2f0 * dib * dg + dg * dg                # squared-diameter change this cycle
        ddsit = (dds / yr) * (rdds * iflen * feff + ifint - iflen)          # ffert.f:162 DDSIT=(DDS/YR)*(…)
        t.diam_growth[i] = sqrt(dib * dib + ddsit * yr / fint) - dib        # :163-164 DDSYR=DDSIT*YR/FINT
        htgit = (t.ht_growth[i] / yr) * (1.1626f0 * iflen * feff + ifint - iflen)
        t.ht_growth[i]   = htgit * yr / fint
        tr === nothing || (tr[i] = (d, rdds))
    end
    if tr !== nothing                                # ffert.f:173, in its species-major order
        for i in _ind1_order(s)
            haskey(tr, i) && rpt(s, "(' IN FFERT I=',I4,', ISPC=',I3,', DBH=',F7.2,', DG(I)=',F7.4,', HTG(I)=',F7.4,', RDDS=',F7.2)", i, t.species[i], tr[i][1],
                                 t.diam_growth[i], t.ht_growth[i], tr[i][2])
        end
    end
    oc && organon_ffert_update!(s, fint)
    return s
end

"""
    with_ffert_htg(f, s, fint)

Runs `f` with the height growth FFERT gives in this cycle: MISTOE (gradd.f:96, HTG at mistoe.f:309) comes after it (grincr.f:564), FVSjl's
`fertilizer_growth!` later. The height growth is put back afterwards.
"""
function with_ffert_htg(f, s::StandState, fint::Float32)
    c = s.control; l = ppe_link(s); t = s.trees
    date, eff = l === nothing ? (c.ifert_date, c.ifert_eff) : c.cycle == 0 ? (Int32(-1), 0f0) : l.P.ffcom
    (isempty(c.fertilize_events) && date < 0) && return f()
    yr = cycle_year_at(c, Int(c.cycle)); ce = max(cycle_year_at(c, Int(c.cycle) + 1), yr + 1); last = typemin(Int)
    for ev in c.fertilize_events
        opexpn_due(c, Int(ev.year), yr, ce, Int(c.cycle) + 1) || continue
        dt = act_year(s, ev.year); dt < last && continue
        last = dt; date = Int32(yr); eff = ev.params[1]
    end
    ifint = round(Int, fint); ifstrt = yr - Int(date); iflen = min(ifstrt + ifint, 10) - ifstrt
    (date < 0 || ifstrt > 10 || iflen <= 0) && return f()
    htg = t.ht_growth[1:t.n]; pr = htg_period(s.variant)
    for i in 1:t.n
        t.dbh[i] > 0f0 && (t.ht_growth[i] = (htg[i] / pr) * (1.1626f0 * iflen * eff + ifint - iflen) * pr / fint)
    end
    f()
    copyto!(t.ht_growth, 1, htg, 1, length(htg))
    return
end

"""
    _fire_due(s) -> Bool

A scheduled SIMFIRE is due THIS cycle iff the cycle's year range [cycle_start, cycle_end)
CONTAINS `fire.fire_year` — FVS OPCYCL (opcycl.f:58-64): an activity at date D is assigned to
the cycle with IY(i) ≤ D < IY(i+1), NOT only when D is a cycle boundary. So a SIMFIRE scheduled
at a non-boundary year fires in its containing cycle (on the cycle-start stand, the FMBURN basis).
For a boundary fire year this reduces EXACTLY to current_cycle_year == fire_year (boundary fires —
net01/snt01 — are unchanged), so it only ADDS mid-cycle support.
"""
function _fire_due(s::StandState)::Bool
    return _due_fire_index(s) != 0
end

# A cycle whose FMMAIN kills trees into FIRKIL — a due SIMFIRE or a PILEBURN with TRMORT (fmtret.f:138-166) — takes the
# fire seam (MORTS → TRIPLE → FMMAIN kill → FMKILL WK2 = MAX(WK2, FIRKIL)).
_ffe_kill_due(s::StandState)::Bool = _fire_due(s) || _pile_kill_due(s) || _fmtret_at_seam(s)

"""
    _due_fire_index(s) -> Int

Index into `s.fire.fire_schedule` of the SIMFIRE whose year falls in the current cycle's range
[cycle_start, cycle_end) (FVS OPCYCL bucketing), or 0 if none. Of several in one cycle the last one, by date and then by
sequence, sets the conditions (fmburn.f:275-291 fetches them all). Falls back to the legacy
scalar `fire_year` when no schedule list is present (defensive — every SIMFIRE now populates the list).
"""
function _due_fire_index(s::StandState)::Int
    (s.fire === nothing || !s.fire.active) && return 0
    cyc = Int(s.control.cycle)
    cs = current_cycle_year(s)
    ce = cycle_year_at(s.control, cyc + 1)
    ce <= cs && (ce = cs + 1)              # last/degenerate cycle ⇒ exact-match only
    sched = s.fire.fire_schedule
    if isempty(sched)
        fy = Int(s.fire.fire_year)
        return (fy != 0 && opcycl_hit(fy, cs, ce, cyc + 1)) ? -1 : 0   # -1 = legacy scalar path
    end
    best = 0                               # (the schedule holds years: opexpn_fire!)
    @inbounds for i in 1:length(sched)
        opcycl_hit(Int(sched[i][1]), cs, ce, cyc + 1) && (best == 0 || sched[i][1] >= sched[best][1]) && (best = i)
    end
    return best
end

# OPSTUS(2506,IY(ICYC),IY(ICYC+1),0,...) (gradd.f:151) reports the last SIMFIRE dated from this cycle's to the next cycle's first year,
# both included: with one that waits in the next cycle's first year LFIRE stays false although this cycle had a fire.
function _next_fire_waits(s::StandState)
    ce = cycle_year_at(s.control, Int(s.control.cycle) + 1)
    return any(f -> Int(f[1]) == ce, s.fire.fire_schedule)
end

# FMCONS's AUTOES disturbance seam (fmcons.f:247-258, ICALL≠1 — a fire that carries or a PILEBURN, fmtret.f:122): with
# LAUTAL the year is a disturbance ⇒ OPADD TALLY (427, PRMS(1)=IYR) + BurnPrep (491, PRMS(1)=EXPOSR). Gated to the AUTOES
# variants (IE/EM/KT/AK, which read 427 via ie_autoes_establish!). A BurnPrep of 0 % counts as well: every plot gets site
# preparation NONE (esetpr.f IALN(3)=1) instead of the ESPREP default.
_fmcons_lautal(s::StandState) = s.estab.lautal && (s.variant isa InlandEmpire || s.variant isa EasternMontana ||
                                                    s.variant isa Kootenai || s.variant isa CentralIdaho ||   # CI: links fire/ie/fmcons.f (FVSci_sourceList.txt)
                                                    s.variant isa SoutheastAlaska)
function _fmcons_autoes!(s::StandState, yr::Integer, exposr::Float32, rank::Integer)        # rank: FMTRET's or FMBURN's place in the activity list
    yr > 0 || return nothing                                               # OPADD refuses a date below 1 (opadd.f)
    d = Int32(run_dated(yr))
    push!(s.control.schedule, ScheduledActivity(d, Int32(427), (Float32(yr), 0f0, 0f0, 0f0, 0f0, 0f0)))
    op_add!(s, yr, 491, 0, (exposr,); rank); op_add!(s, yr, 427, 0, (yr,); rank)       # fmcons.f:253-257
    op_incr!(s, _op_iy(s), Int(s.control.cycle) + 1, _op_ncyc(s))
    push!(s.control.schedule, ScheduledActivity(d, Int32(491), (Float32(yr), exposr, 0f0, 0f0, 0f0, 0f0)))
    return nothing
end

"""
    _maybe_burn!(s, fint) -> fire_mort

Run a scheduled SIMFIRE if it is due this cycle (`_fire_due`, FMMAIN). Operates on the current
(post-MORTS, post-TRIPLE) records at cycle-start dimensions, and returns the periodic mortality
VOLUME of the fire-killed TPA (each record's lost TPA × its cycle-start cubic volume), for the
caller to add to OMORT. No-op (returns 0) otherwise.
"""
function _maybe_burn!(s::StandState, fint::Float32; fmcba::Bool = true)::Float32
    di = _due_fire_index(s)
    di == 0 && return 0f0
    if di > 0                                # load this scheduled event's conditions into the scalars
        ev = s.fire.fire_schedule[di]
        s.fire.fire_year = Int32(ev[1]); s.fire.swind = ev[2]; s.fire.fmois = Int32(ev[3])
        s.fire.atemp = ev[4]; s.fire.mortcode = Int32(ev[5]); s.fire.psburn = ev[6]
        s.fire.burnseas = Int32(ev[7])
    end
    yr = current_cycle_year(s)   # IY schedule (TIMEINT/CYCLEAT-aware); fire fires on this cycle's stand
    t = s.trees
    pre_tpa = Float32[t.tpa[i] for i in 1:t.n]
    pre_cfv = Float32[t.cuft_vol[i] for i in 1:t.n]
    # FLAMEADJ (fmburn.f:331-358): the activities scheduled for THIS cycle, in date order — the last one wins; blank/absent ⇒
    # FLAME=−1, FLMULT=1, CRBURN=−1, SCH=−1 (CRBURN is stored as a fraction once set, fmburn.f:345)
    fa_mult = 1f0; fa_flame = -1f0; fa_crb = -1f0; fa_sch = -1f0; fa_any = false
    for a in ffe_find(s, 2507)
        p = a.params
        fa_flame = p[2]; fa_mult = p[1]; fa_crb = p[3]
        fa_sch = length(p) >= 4 ? p[4] : -1f0
        fa_crb > -1f0 && (fa_crb = fa_crb * 0.01f0)
        fa_any = true; ffe_done!(s, a)
    end
    fmburn!(s; atemp = s.fire.atemp, wind = s.fire.swind, fmois = Int(s.fire.fmois),
            psburn = s.fire.psburn, mortcode = Int(s.fire.mortcode),
            burnseas = Int(s.fire.burnseas), flmult = fa_mult, crburn = fa_crb,
            flame_user = fa_flame, sch_user = fa_sch, flameadj = fa_any,
            year = yr, cyclen = fint, fmcba = fmcba)
    fm = 0f0
    @inbounds for i in 1:length(pre_tpa)
        fm += (pre_tpa[i] - t.tpa[i]) * pre_cfv[i]
    end
    # OPDONE for every SIMFIRE of the cycle (fmburn.f:280); resync the scalars to the next pending fire so a later cycle's
    # SIMFIRE (fire_repeat 2020 after 2000) still fires. Empty schedule ⇒ clear fire_year.
    di > 0 && (while (k = _due_fire_index(s)) > 0; deleteat!(s.fire.fire_schedule, k); isempty(s.fire.fire_schedule) && break; end)
    if isempty(s.fire.fire_schedule)
        s.fire.fire_year = Int32(0)
    else
        ev = s.fire.fire_schedule[1]
        s.fire.fire_year = Int32(ev[1]); s.fire.swind = ev[2]; s.fire.fmois = Int32(ev[3])
        s.fire.atemp = ev[4]; s.fire.mortcode = Int32(ev[5]); s.fire.psburn = ev[6]
        s.fire.burnseas = Int32(ev[7])
    end
    # no DENSE after FMBURN: BA, AVH, RELDEN and RMSQD stay the pre-fire ones until GRADD's (gradd.f:192)
    return fm
end

# FMMAIN's DEBUG text at a seam behind MORTS, MISTOE and the insect models
_tr_fmm_late(s, fint::Float32) = (dbg_any(s) && _oc_with_pre_dims(() -> tr_fmmain!(s, nothing, fint), s); nothing)

# FMKILL's ICR=-FMICR travels with the record in FVS (the sign is part of ICR). jl keeps the kept crown %
# in s.fire.crown_bypass, so a COMCUP swap-from-end must carry it too (composed with the RDTDEL hook).
function _record_move_hook(s::StandState)
    h = _record_move_hook1(s)
    (dbg_any(s) && s.variant isa BritishColumbia && dbg(s, "MISPUT")) || return h
    return (iv, ir) -> (_tr_misput(s); _tr_misput(s); h === nothing || h(iv, ir))        # tremov.f:194-195 MISPUT
end
function _record_move_hook1(s::StandState)
    rd = rd_tdel_hook(s)
    # BRTDEL (tredel.f, alongside RDTDEL): WPBR per-slot state follows the moved record.
    br = (s.wpbr !== nothing && (s.wpbr isa WpbrState) && (s.wpbr::WpbrState).active) ? true : nothing
    # SVCMP2/SVCMP3 (tredel.f:101/105): SVS objects follow the moved record (svs_project! only).
    sv = s.svs === nothing ? nothing : true
    # The LSTART DO-220 DG (dgdriv.f DO 220) is DG(I) — a tree attribute TREMOV moves (tremov.f) — which the cycle-1
    # DGDRIV copies into WK1 (dgdriv.f DO 5 WK1(I)=DG(I)). jl derives it per record from the calibration stash
    # calib.dub_wk2/dub_wk3 (do220_dg & co.), so the stash must follow its record through TREDEL/COMCUP too; trimmed
    # to the survivors by _dub_stash_trim! (only while it still covers exactly the pre-compaction record set).
    dub = _dub_stash_live(s) ? s.calib : nothing
    byp = s.fire === nothing ? nothing : s.fire.crown_bypass
    # TREMOV's MISGET/MISPUT (tremov.f:190-195): the BC NISI per-record DM pools (dm_tdel!).
    dm = _bc_newsi(s) ? true : nothing
    if byp === nothing || isempty(byp)
        br === nothing && sv === nothing && dub === nothing && dm === nothing && return rd
        return (iv, ir) -> (rd === nothing || rd(iv, ir); br === nothing || wpbr_tdel!(s, iv, ir);
                            sv === nothing || svs_move!(s, iv, ir); dub === nothing || _dub_stash_move!(dub, iv, ir);
                            dm === nothing || dm_tdel!(s, iv, ir))
    end
    return (iv, ir) -> begin
        rd === nothing || rd(iv, ir)
        dm === nothing || dm_tdel!(s, iv, ir)
        br === nothing || wpbr_tdel!(s, iv, ir)
        sv === nothing || svs_move!(s, iv, ir)
        dub === nothing || _dub_stash_move!(dub, iv, ir)
        if ir <= length(byp)
            iv <= length(byp) && (byp[iv] = byp[ir])
            byp[ir] = Int32(0)
        end
    end
end

# The calibration DO-220 stash still indexes exactly the current live records (no compaction/append since).
_dub_stash_live(s::StandState) =
    (n = s.trees.n; n > 0 && length(s.calib.dub_wk2) == n && length(s.calib.dub_wk3) == n)
@inline function _dub_stash_move!(c, iv::Integer, ir::Integer)
    c.dub_wk2[iv] = c.dub_wk2[ir]; c.dub_wk3[iv] = c.dub_wk3[ir]
    return
end
# After a TREDEL/COMCUP that moved the stash (`was_live` = _dub_stash_live before it), drop the deleted tail so the
# cycle-1 DO-220 loads (simulate.jl, rd_cycle_start!) see a stash matching the compacted list.
function _dub_stash_trim!(s::StandState, was_live::Bool)
    c = s.calib; n = s.trees.n
    (was_live && length(c.dub_wk2) > n) || return
    resize!(c.dub_wk2, n); resize!(c.dub_wk3, n)
    return
end

# Drop bypass entries past the compacted record count, so regen appended later never inherits one.
function _trim_crown_bypass!(s::StandState)
    s.fire === nothing && return
    byp = s.fire.crown_bypass
    length(byp) > s.trees.n && resize!(byp, s.trees.n)
    return
end

"""
    crown_ratio_update_fvs!(s; kwargs...)

CROWN with FVS's negative-ICR bypass (every variant's crown.f: "IF ICR(I) IS NEGATIVE, CROWN RATIO CHANGE WAS
COMPUTED IN A PEST DYNAMICS EXTENSION. SWITCH THE SIGN ON ICR(I) AND BYPASS CHANGE CALCULATIONS"). The bypassed
records keep the value FMKILL set (s.fire.crown_bypass). They reach no random draw in any variant's update
(draws are only on the ICR=0 / DBH≤0 / LSTART dub paths), so running the update and restoring them is exact.
"""
function crown_ratio_update_fvs!(s::StandState; kwargs...)
    byp = s.fire === nothing ? nothing : s.fire.crown_bypass
    t = s.trees
    # every crown.f (sn/crown.f:100-107 …): ITRN > 0 with TPROB ≤ 0 — the whole stand died this cycle (a FIXMORT kill-all) —
    # only ICR=ABS(ICR), then RETURN: no crown change. MEASURED FVSsn_up FIXMORT 2020 ×1.5 all-kill: 2025 dead PctCr 31 (jl 32).
    dbg_any(s) && dbg_crown!(s, get(kwargs, :crown_sdi, 0f0), false)
    bare = !any(i -> t.tpa[i] > 0f0, 1:t.n)
    bare && push!(s.control.ev_x.crn_bare, Int(s.control.cycle))
    if t.n > 0 && bare
        c = s.calib                                       # OC has taken the ORGANON crown already in a cycle that triples nothing: ICR is still that of before
        s.variant isa OregonCoast && oc_inline(s) && length(c.oc_cr0) == t.n && copyto!(t.crown_pct, 1, c.oc_cr0, 1, t.n)
        if byp !== nothing && !isempty(byp)
            @inbounds for j in 1:min(length(byp), t.n); byp[j] != 0 && (t.crown_pct[j] = byp[j]); end
            empty!(byp)
        end
        @inbounds for i in 1:t.n; t.crown_pct[i] = abs(t.crown_pct[i]); end
        return
    end
    # HTGSTP's TOPKILL and the insect models store the reduced crown as -ICR on the record itself (htgstp.f:189): same bypass.
    neg = any(i -> t.crown_pct[i] < 0, 1:t.n) ? Int32[min(t.crown_pct[i], Int32(0)) for i in 1:t.n] : nothing
    neg === nothing || @inbounds for i in 1:t.n; t.crown_pct[i] = abs(t.crown_pct[i]); end
    dbg_any(s) && dbg_crown_neg!(s, _dbg_crown_neg(s, byp === nothing ? nothing : copy(byp), neg))
    crown_ratio_update!(s, s.variant; kwargs...)
    neg === nothing || @inbounds for i in eachindex(neg); neg[i] < 0 && (t.crown_pct[i] = -neg[i]); end
    (byp === nothing || isempty(byp)) && return dbg_crown_end!(s)
    t = s.trees
    @inbounds for j in 1:min(length(byp), t.n)
        byp[j] != 0 && (t.crown_pct[j] = byp[j])
    end
    empty!(byp); dbg_crown_end!(s)
    return
end

"""
    mortality_and_fire!(s; fint) -> StandState

Apply this cycle's MORTS background/density mortality and, if a SIMFIRE is scheduled for the
current year, the fire kill — on the cycle-start (pre-growth) stand, mirroring FVS GRINCR(MORTS→WK2)
→ GRADD/FMKILL(WK2=MAX(WK2,FIRKIL)). A tree dies from whichever is LARGER (density MORTS or fire),
not both summed (fmkill.f:86); the EXCESS density kill over the fire kill is booked to snags
(fmkill.f:135). Non-fire cycles are byte-identical to a plain `mortality!` (fk≡0 ⇒ kill = mk).

Factored out of `grow_cycle!` so the fire half can also be driven from the report path at the FVS
sample phase (FMBURN before FMCRBOUT/annual loop) — see docs/archive/audit/BACKLOG.md item 8 (#28).
"""
# OC's ORGANON hook (organon_apply_growth!) applies DBH/HT/CR growth INLINE, so by the time FFE runs the stand is already
# post-growth; in FVS, FMMAIN (FMBURN/FMEFF, FMCBA, the annual fuel loop) runs inside GRADD BEFORE UPDATE grows the trees
# (MEASURED live FVSoc DEBUG FMEFF 30193600010497 2013: DBH 7.87 / HT 56.8, jl saw 8.65 / 65.5 ⇒ PMORT 0.329 vs 0.588).
# Swap the cycle-start DBH/HT/ICR in for the FFE pass and restore the grown values after; a record whose crown FMKILL handed
# back (ICR=-FMICR, crown_bypass) keeps the fire value (crown.f:233-236 bypasses the ORGANON CR2 for it).
function _oc_with_pre_dims(f, s::StandState; keep_crown_bypass::Bool = false)
    c = s.calib; t = s.trees
    if !(s.variant isa OregonCoast) || length(c.oc_dbh0) != t.n || length(c.oc_ht0) != t.n
        return f()
    end
    n = t.n
    gd = copy(view(t.dbh, 1:n)); gh = copy(view(t.height, 1:n)); gc = copy(view(t.crown_pct, 1:n))
    @inbounds for i in 1:n
        t.dbh[i] = c.oc_dbh0[i]; t.height[i] = reinterpret(Float32, c.oc_ht0[i]); t.crown_pct[i] = c.oc_cr0[i]
    end
    was = c.oc_pre; c.oc_pre = true
    try
        return f()
    finally
        c.oc_pre = was
        # The grown values go back on the records they were taken from. Records the pass appended (index > n) never had a
        # pre-growth value and stay as they are; a pass that SHRANK the list cannot be mapped back by position, so it is
        # an error instead of silently leaving the whole stand at its cycle-start dimensions.
        t.n < n && error("_oc_with_pre_dims: the FFE pass shrank the record list ($n -> $(t.n)); grown DBH/HT/CR cannot be restored")
        byp = (keep_crown_bypass && s.fire !== nothing) ? s.fire.crown_bypass : Int32[]
        if c.oc_pest == 2               # the insect models changed the growth: the grown values are new
            fcr = copy(view(t.crown_pct, 1:n)); c.oc_pest = 0
            copyto!(t.crown_pct, 1, c.oc_cr0, 1, n)
            _oc_redo_update!(s, s.control.gradd_dg_done ? 5f0 : Float32(cycle_year_at(s.control, Int(s.control.cycle) + 1) - cycle_year_at(s.control, Int(s.control.cycle))))
            copyto!(gd, 1, t.dbh, 1, n); copyto!(gh, 1, t.height, 1, n); copyto!(gc, 1, t.crown_pct, 1, n)
            copyto!(t.crown_pct, 1, fcr, 1, n)
        end
        @inbounds for i in 1:n
            t.dbh[i] = gd[i]; t.height[i] = gh[i]
            (length(byp) >= n && byp[i] != 0) || (t.crown_pct[i] = gc[i])
        end
    end
end

# PROB at SVMORT. The survivors plus the mortality can be an ULP off PROB, so where the cycle's own PROB (TRIPLE's shares of it)
# is that number, take it; after a fire or a deletion of records the sum stands. PROB does not grow within a cycle: a larger sum
# comes from a record with more deaths than trees (WK2 > PROB), whose survivors are cut off at 0 here.
function _svmort_prob(t, old_tpa::Vector{Float32}, tripled::Bool)::Vector{Float32}
    p = Float32[t.tpa[i] + t.mort_pa[i] for i in 1:t.n]; n = tripled ? t.n ÷ 3 : t.n
    length(old_tpa) == n && (!tripled || t.n == 3n) || return p
    set(k, x) = (p[k] > x || abs(p[k] - x) <= 1f-6 * x) && (p[k] = x)
    for i in 1:n
        tripled ? (set(i, old_tpa[i] * 0.60f0); set(n + 2i - 1, old_tpa[i] * 0.25f0); set(n + 2i, old_tpa[i] * 0.15f0)) : set(i, old_tpa[i])
    end
    return p
end

function _ffe_fmmain_fmprob!(s::StandState, old_tpa::Vector{Float32}, nlive::Int, tripled::Bool)
    (s.fire === nothing || !s.fire.active) && return nothing
    fp = s.trees.fm_prob
    @inbounds for i in 1:nlive
        p = old_tpa[i]
        if tripled
            fp[i] = p * 0.60f0; fp[nlive + 2i - 1] = p * 0.25f0; fp[nlive + 2i] = p * 0.15f0
        else
            fp[i] = p
        end
    end
    return nothing
end

mortality_and_fire!(s::StandState; kwargs...) =
    _oc_with_pre_dims(() -> _mortality_and_fire!(s; kwargs...), s; keep_crown_bypass = true)

function _mortality_and_fire!(s::StandState; fint::Float32 = 5f0,
                             stash = nothing,
                             post_fire::Union{Nothing,Function} = nothing,
                             book_snags::Bool = true,
                             mis_fire::Bool = false,
                             insects::Bool = false, beetles = nothing,
                             full_prob_out::Union{Nothing,Vector{Float32}} = nothing,
                             fkv_out::Union{Nothing,Vector{Float32}} = nothing)
    t = s.trees; ba0 = s.plot.basal_area
    fire_now = _ffe_kill_due(s)   # OPCYCL: fires in the cycle whose range contains fire_year (incl. mid-cycle)
    if !fire_now
        # Non-fire cycle with a deferred FFE annual loop (R6 variants, summary.jl): FMMAIN runs after GRINCR's
        # increment draws and before FMKILL/UPDATE apply the mortality (FMPROB = PROB), so run it here, ahead of the
        # mortality booking. jl's MORTS draws no main-stream RANN, so the state is FVS's FMMAIN state.
        dbg_sec!(s, :fmmain)
        post_fire === nothing || post_fire(s)
        dbg_any(s) && _mrep(s) !== nothing && (_mrep(s).e[:tr_morts] = true)
        dbg_sec!(s, :morts)
        mortality!(s, s.variant; fint = fint, book_snags = book_snags)   # MORTS (FVS GRINCR order)
        dbg_any(s) && _tr_fmkill_idle(s, book_snags)
        return (0f0, false)        # non-fire OMORT is computed by the caller (pre-TRIPLE originals)
    end
    # FIRE CYCLE — FVS order: MORTS (GRINCR, on the ORIGINAL ITRN records — VARMRT distributes a stand
    # total over records, so it MUST see the UN-tripled set) → TRIPLE (triple.f, splits TPA+WK2 .60/.25/
    # .15) → FMBURN (GRADD fire draws an independent XRAN per TRIPLED record) → FMKILL WK2=MAX(MORTS,FIRKIL).
    nrec = t.n
    pre  = Float32[t.tpa[i] for i in 1:nrec]
    # gradd.f:96 MISTOE's MISMRT (mistoe.f:522) runs after the post-TRIPLE spread, on the tripled full-PROB records and
    # the POST-spread DMR — not inside MORTS. On a fire tripling cycle (mis_fire) keep MORTS from applying the DM kill
    # and MAX-combine it into WK2 after the spread below (MEASURED FVSec_g16 1287295274290487 SIMFIRE 2032: WL DMR 4→5,
    # live kill 13.7% = rate(DMR 5), jl 8.0% = rate(DMR 4) from the pre-spread combine inside MORTS).
    dm_prev = s.control.dm_mrt_defer
    (mis_fire || insects) && (s.control.dm_mrt_defer = true)
    dbg_sec!(s, :morts)
    mortality!(s, s.variant; fint = fint, book_snags = false)  # MORTS on the un-tripled stand
    s.control.dm_mrt_defer = dm_prev
    mk   = _morts_wk2(s, pre, nrec)                            # per-ORIGINAL density+bkgd+cap kill (MORTS WK2 itself)
    @inbounds for i in 1:nrec; t.tpa[i] = pre[i]; end          # restore PROB for the fire pass
    tripled = stash !== nothing
    if tripled                                                 # split TPA + the MORTS kill onto the 3 records
        dbg_sec!(s, :triple)
        triple_records!(s, stash)                              # central=i, upper=nrec+2i-1, lower=nrec+2i
        mks = zeros(Float32, t.n)
        @inbounds for i in 1:nrec
            mks[i]         = mk[i] * 0.60f0
            mks[nrec+2i-1] = mk[i] * 0.25f0
            mks[nrec+2i]   = mk[i] * 0.15f0
        end
        mk = mks
    end
    # gradd.f:96 MISTOE (spread → MISINF) runs on the tripled, full-PROB records BEFORE gradd.f:118 FMMAIN's burn, so its
    # draws precede FMBURN/FMEFF's (MEASURED FVSem_g16 196378260020004 SIMFIRE 2022: jl spread after the burn ⇒ the
    # burn and FMPTRH drew from a shifted stream, PTorch_Sev 0.23130 vs live 0.18498, every later cycle off).
    if insects                                                 # gradd.f:63-108 MPBCUP … MISTOE … BWECUP on WK2
        spread = mis_fire ? (() -> (with_ffert_htg(() -> _dm_spread!(s; fint = fint), s, fint); dm_misinf!(s))) : nothing
        oc_pest_stage!(() -> insect_gradd!(s, mk, fint; mistoe = spread, beetles = beetles), s, fint)
    elseif mis_fire
        with_ffert_htg(() -> _dm_spread!(s; fint = fint), s, fint)
        dm_misinf!(s)
        # mistoe.f:522 MISMRT → mismrt.f:191 WK2 = MAX(WK2, PROB·rate(post-spread DMR)) on the tripled full-PROB list
        if (_dm_effects_on(s) || s.variant isa CentralRockies) && !_dm_mismrt_off(s)
            @inbounds for c in 1:min(t.n, length(mk))
                dmr = Int(t.dmr[c]); dmr == 0 && continue
                pr = t.tpa[c]; pr <= 0f0 && continue
                wki = pr * _dm_mortality_rate(s, Int(t.species[c]), dmr, t.dbh[c], fint)
                mk[c] < wki && (mk[c] = wki)
            end
        end
    end
    n   = t.n
    pre = Float32[t.tpa[i] for i in 1:n]                       # cycle-start TPA on the (now tripled) set
    full_prob_out === nothing || (resize!(full_prob_out, n); copyto!(full_prob_out, pre))   # the WRD fire seam's RDTREG PROB
    empty!(s.fire.fmicr)                                       # FMICR of THIS burn only (set by fmburn!)
    # FIRKIL = 0 at FMMAIN entry (fmmain.f:112); FMTRET's pile kill and FMEFF add to it. A seam cycle that kills nothing (a burn
    # that never reaches FMEFF, a first-cycle FUELMOVE) keeps WK2 = MAX(MORTS, 0) = MORTS itself as MortPA — not the PROB−survivor
    # difference (MEASURED FVSsn_up FUELMOVE 1990: FVS_TreeList MortPA off by the survivor's ULP).
    resize!(s.fire.firkil, n); fill!(s.fire.firkil, 0f0)
    dbg_sec!(s, :fmmain)
    trd = dbg_any(s) && tr_fmmain!(s, nothing, fint)
    cba = trd ? tr_hold(() -> ffe_fmmain_acts!(s, fint), s, true) : ffe_fmmain_acts!(s, fint)                            # FMCBA/FMTRET/FMFMOV (fmmain.f:139-162, before FMBURN): PILEBURN kill → FIRKIL
    trd ? tr_hold(() -> _maybe_burn!(s, fint; fmcba = !cba), s, true) : _maybe_burn!(s, fint; fmcba = !cba)                        # FMBURN/FIRKIL — independent XRAN per record
    # FVS FMMAIN order: FMBURN (just done) → FMCRBOUT carbon report → annual fuel loop (FMSNAG/FMCWD/
    # FMCADD) — all BEFORE FMKILL's WK2 combine below. `post_fire` runs the carbon sample + the FFE annual
    # fuel update here so they see the post-fire, start-of-cycle fuel pools + fresh fire snags (#28).
    dbg_sec!(s, :fmmain)
    post_fire === nothing || post_fire(s)
    # FMPROB as FMMAIN leaves it (fmmain.f:110 FMPROB=PROB on the tripled list, fmeff.f:547-548 less the fire kill, which
    # jl took off t.tpa) — what an ESCPRS compression later this cycle weights the FFE merge with (FMCMPR).
    if s.fire !== nothing && s.fire.active
        @inbounds for j in 1:t.n; t.fm_prob[j] = t.tpa[j]; end
    end
    dbg_sec!(s, :fmkill1)
    extra = Vector{Float32}(undef, n)
    fkv   = zeros(Float32, n)                                  # FIRKIL per record as FMSADD still sees it
    mort  = 0f0
    akfk = length(s.fire.firkil) >= min(n, t.n)
    dbg_any(s) && _tr_fmkill1(s, pre, mk, s.fire.firkil, s.fire.fmicr)
    @inbounds for j in 1:min(n, t.n)
        fk = pre[j] - t.tpa[j]                                 # fire kill (FIRKIL) on this record
        # FMKILL(1) reads FIRKIL itself (clamped ≤ PROB, fmkill.f:75) and WK2 = MAX(WK2,FIRKIL) is MortPA — not the
        # PROB−survivor difference, which rounds (akffe 2013 FVS_TreeList MortPA 1.6238010 live vs 1.6238011).
        akfk && (fk = min(s.fire.firkil[j], pre[j]))
        t.tpa[j] = max(0f0, pre[j] - max(mk[j], fk))           # WK2 = MAX(MORTS, fire), per fmkill.f:86; limited to PROB in UPDATE (update.f:73-76)
        extra[j] = max(0f0, mk[j] - fk)                        # regular snags = WK2 − FIRKIL (fmkill.f:135)
        fkv[j] = fk
        m = akfk ? max(mk[j], fk) : pre[j] - t.tpa[j]
        mort += min(m, pre[j]) * t.cuft_vol[j]                 # OMORT on the cycle-start per-record CFV
        t.mort_pa[j] = m                                       # FVS_TreeList MortPA (post-TRIPLE)
    end
    # WPBR BRTREG (gradd.f:126) follows FMKILL(1) (:122): on a FIRE tripling cycle it runs here, on the tripled
    # records at full PROB (`pre`), reading WK2 = MAX(MORTS, fire) (a canker kill overrides WK2=PROB·0.99999).
    fm = s.fire.fmicr
    if tripled && s.wpbr !== nothing && (s.wpbr::WpbrState).active
        fm = copy(fm)                                          # (BRCRED takes its trees off the crown hand-back below)
        surv = Float32[t.tpa[j] for j in 1:n]
        dbg_sec!(s, :brtreg)
        wpbr_brtreg!(s, fint, pre; ba = ba0, wk2_hint = Float32[pre[j] - surv[j] for j in 1:n])
        @inbounds for j in 1:n
            d = surv[j] - t.tpa[j]
            d != 0f0 && (mort += d * t.cuft_vol[j]; t.mort_pa[j] = _brtreg_wk2(pre[j], t.tpa[j]))
        end
    end
    # FMKILL(2) (fmkill.f:129-143) books WK2−FIRKIL from the WK2 RDTREG's RDEND (gradd.f:131) leaves: a WRD stand hands
    # FIRKIL back (`fkv_out`) and the caller books after RDEND; otherwise book the EXCESS MORTS here.
    if fkv_out === nothing
        book_mortality_snags!(s, extra, n, fint; firkil = fkv)     # FMSDIT snags for the EXCESS MORTS only (FMKILL)
    else
        resize!(fkv_out, n); copyto!(fkv_out, fkv)
    end
    # FMKILL crown hand-back (fmkill.f:92-94): IF(FMICR<1) FMICR=1; IF(FMICR<|ICR|) ICR=-FMICR. The negative
    # ICR makes the next CROWN keep FMICR instead of recomputing (crown.f "ICR(I) WAS CALCULATED ELSEWHERE");
    # jl stores the kept value in crown_bypass, applied by crown_ratio_update_fvs!.
    # FMOLDC (fmoldc.f, fmmain.f:268) closes the fire cycle's FMMAIN AFTER FMBURN: OLDCRL = HT·FMICR/100 with the fire-
    # shortened FMICR (FMKILL's ≥1 floor comes later), so the next FMSDIT crown lift of a scorched survivor starts from its
    # post-fire crown base (MEASURED private FMCADD trace, SN 238813815010854 SIMFIRE: 2010 crown-lift size 1 0.0131616 live
    # vs 0.0116946 from the pre-fire ICR).
    if length(fm) == n
        @inbounds for j in 1:n; t.ffe_oldcr[j] = Float32(fm[j]); end
    end
    ffe_fmoldc!(s; fmicr = fm)                                 # FMOLDC, the fire cycle's FMMAIN on the burned list
    if length(fm) == n
        byp = s.fire.crown_bypass
        resize!(byp, n); fill!(byp, Int32(0))
        @inbounds for j in 1:n
            f = max(s.fire.fmicr[j], Int32(1))
            if f < abs(t.crown_pct[j])
                t.crown_pct[j] = f
                byp[j] = f
            end
        end
    end
    empty!(s.fire.fmicr)
    return (mort, tripled)
end

# Cycle 1's WK1 = the DG(I) CRATET's LSTART DO 220 leaves on each record (dgdriv.f DO 5 WK1(I)=DG(I), read by MORTS' vigor
# term): put on dg_prev from the calibration stash calib.dub_wk2/dub_wk3, which follows its record through the CUTS/COMCUP
# TREDELs (_record_move_hook — TREMOV moves DG(I)), so grow_cycle! seeds it after the cycle-1 thin. Returns true when this
# variant's DO-220 seed applies (IE: false ⇒ grow_cycle!'s measured-DG fallback). The per-record value is
# _cycle1_do220_dg (also the cycle-1 CutList/ATRTList DG, dbsatrtls.f:209 DGI=DG(I)).
function _seed_cycle1_wk1!(s::StandState)::Bool
    t = s.trees; v = s.variant
    @inbounds for i in 1:t.n
        x = _cycle1_do220_dg(s, i)
        x === nothing || (t.dg_prev[i] = x)
    end
    return v isa InlandEmpire ? (length(s.calib.dub_wk2) == t.n && length(s.calib.dub_wk3) == t.n) : true
end

# dgdriv.f DO 5 (every variant): WK1(I)=DG(I) for 1:ITRN at the top of DGDRIV — cycle 1's is the DO-220 calibration DG.
# Kept with its record (TRIPLE, TREMOV) and in its slot (stale_wk1); records booked later carry 0 (estab.f:1255, esuckr.f:326).
function load_wk1!(s::StandState)
    t = s.trees; first = Int(s.control.cycle) == 0
    @inbounds for i in 1:t.n
        x = first ? _cycle1_do220_dg(s, i) : nothing
        t.wk1[i] = x === nothing ? t.diam_growth[i] : x
    end
    return s
end

"WK2 in the calibration stash of a record whose DG(I) already holds the result of the DO 220."
const DG_DONE = -100f0
"The DG of all records is that of the DO 220 (COMPRS has merged it, or it comes from a stop file)."
dg_done!(s::StandState) = (n = s.trees.n; s.calib.dub_wk2 = fill(DG_DONE, n); s.calib.dub_wk3 = s.trees.dbh[1:n]; nothing)

# DG(I) on record i as cycle 1 starts — CRATET's LSTART DO 220 result from the calibration stash (`nothing` ⇒ this
# variant's cycle-1 WK1 is not taken from it: dg_prev stays, IE falls back to the measured DG in grow_cycle!).
function _cycle1_do220_dg(s::StandState, i::Integer)::Union{Nothing,Float32}
    t = s.trees; v = s.variant; c = s.calib
    full = length(c.dub_wk2) == t.n
    full2 = full && length(c.dub_wk3) == t.n
    full && c.dub_wk2[i] == DG_DONE && return t.diam_growth[i]           # COMPRS or a restart: DG(I) is already that of the DO 220
    sp = Int(t.species[i])
    # EM: the .tre carries a measured past DG (intree.f:151 reads DG(I) into diam_growth); FVS's cycle-1 WK1 is that
    # value verbatim (oracle FVSem_g16 WK1={1.0,2.3,0.6,0.7} == em_LM.tre DG field) unless the DO 220 replaced it
    # (em/dgdriv.f DO 220 precedence, em_do220_dg). ON: the same dgdriv.f DO 5 `WK1(I)=DG(I)` — ON's MORTS does not read
    # it, but a record MORTS empties keeps it: VOLS skips P≤0 (vols.f:125), so its FVS_TreeList MCuM (WK1·FT3toM3) is this
    # DG (compute_volumes_on!).
    # BC: canada/bc dgdriv.f DO 5 WK1(I)=DG(I) — at cycle 1 the DO-220 calibration DG (dgdriv.f:741-781), read by the V2
    # MORTS vigor term (morts.f:558-568). After an RDMN1 compression the record set changed and DG already holds that DG.
    v isa BritishColumbia && return full ? do220_dg(s, Int(i), t.dbh[i], bc_bratio(sp)) : t.diam_growth[i]
    v isa Ontario && return full ? on_do220_dg(s, Int(i)) : t.diam_growth[i]
    v isa EasternMontana && return full2 ? em_do220_dg(s, Int(i)) : t.diam_growth[i]
    # IE: same ie/morts.f Hamilton path (WK1=DG at dgdriv.f:142). The faithful cycle-1 WK1 is ie/dgdriv.f's DO-220 result
    # (from the calibration's DGF(WK3) re-call and the calibration OLDRN — so BEFORE diameter_growth! advances OLDRN);
    # without that stash grow_cycle! falls back to the measured DG + its post-DGDRIV dub (see there).
    v isa InlandEmpire && return full2 ? ie_do220_dg(s, Int(i)) : nothing
    # CI: ci/dgdriv.f:169-172 WK1(I)=DG(I) at the top of DGDRIV — at cycle 1 that is the DO-220 calibration DG (the
    # measured increment, capped at the inside-bark DBH when IDG<2; 0 at HT≤4.5; else the DGF dub), which ci/morts.f
    # reads as the vigor term G=WK1/(BARK·OLDFNT). jl fed its own cycle-1 prediction: FIA 753188889290487 LP (past DBH
    # 6.8→8.0, DG_MEASURE 10) WK1 0.47 vs live ~1.13 ⇒ G halved ⇒ LP cycle-1 kill 1.152 vs live 0.568 of 6.
    v isa CentralIdaho && return full ? ci_do220_dg(s, Int(i), t.dbh[i]) : nothing
    # KT: the same kt/dgdriv.f:130-132 WK1(I)=DG(I) — cycle 1 reads the DO-220 calibration DG (kt/dgdriv.f:716-741), the
    # kt/morts.f:259-264 vigor G=WK1/(BARK·OLDFNT) of every record whose DG≤0.5 (the :268 override covers the rest).
    # MEASURED FVSkt_up 196396140020004 THINBTA 2012: without a stash that follows the thin's TREDEL, WK1 was all 0 ⇒ 84
    # vs 69 mort.
    v isa Kootenai && return full ? kt_do220_dg(s, Int(i), t.dbh[i]) : nothing
    # TT: the same tt/dgdriv.f WK1(I)=DG(I) — tt/morts.f:543-552 (PP, CASE 10) reads it as G=WK1/(BARK·OLDFNT).
    v isa Teton && return full ? tt_do220_dg(s, Int(i), t.dbh[i]) : nothing
    # OC/OP/CA: {v}/dgdriv.f DO 220 (the shared form: cap at D, DGBND = ie/wc dgbnd.f SIZCAP only; SCALE = 1/(YR/FINT),
    # YR = 5), BARK = ca/pn bratio.f. Read by cycle 1's COMPRS and CUTS (FVS_CutList DG, dbscuts.f:207 DGI=DG(I)). MEASURED FVSoc_up
    # oct01 S248112 1990 THINDBH: DF 1.2"/1.9" with blank DG and HTG 4.2/4.7 report DG 0.854885/0.893382 (jl 0).
    (v isa OregonCoast || v isa Olympic || v isa CentralCalifornia) &&
        return full2 ? do220_dg(s, Int(i), t.dbh[i], variant_bratio(s, t.species[i], t.dbh[i], t.height[i])) : nothing
    # BM/CR/UT/SO/WS/EC/NC/WC/PN/AK: {v}/dgdriv.f `215 CALL DGF(WK3)` → DO 220, the shared form (as COMPRESS and the WRD RDPR
    # read it, cycle0_do220_dg / rd_cycle_start!) — cycle 1's DG(I) as the CUTS lists bind it (dbscuts.f:207,
    # dbsatrtls.f:209 DGI=DG(I)). MEASURED FVSpn_up 22404062010497 THINBTA 2012 and FVSut_up 2402179010690 THINBTA 2008:
    # FVS_CutList / FVS_ATRTList DG 0.2166, 0.4409, … where jl reported the input increment (0).
    (v isa CentralRockies || v isa Utah || v isa SouthCentralOregon || v isa WestSierra || v isa EastCascades ||
     v isa Klamath || v isa WestCascades || v isa PacificNorthwest || v isa BlueMountains || v isa SoutheastAlaska) &&
        return full2 ? do220_dg(s, Int(i), t.dbh[i], variant_bratio(s, t.species[i], t.dbh[i], t.height[i])) : nothing
    # SN/CS/LS/NE: dgdriv.f DO 220 (eastern_do220_dg) — cycle 1's DG(I) for the event monitor and the CutList DG.
    (v isa Southern || v isa CentralStates || v isa LakeStates || v isa Northeast) &&
        return full2 ? eastern_do220_dg(s, Int(i)) : nothing
    return nothing
end

# Cycle 1's OLDPCT (IE/EM/KT/BC cratet.f OLDPCT=PCT of the backdating DENSE) on each record — seeded before CUTS moves
# records (TREMOV carries OLDPCT), else grow_cycle! seeds it as before. Returns whether this variant seeds OLDPCT.
function _seed_cycle1_oldpct!(s::StandState)::Bool
    t = s.trees; v = s.variant; cp = s.calib.cratet_pct
    if v isa InlandEmpire || v isa EasternMontana
        # cratet.f:513 (em/cratet.f:481) saves the PCT of the :219 backdating DENSE, which crown_init_lstart_dead_inclusive! already
        # built (c.cratet_pct) over CRATET's IND1-seeded RDPSRT(.FALSE.) order; ie_seed_backdated_oldpct!'s own
        # identity-seeded sort swapped every equal-DBH pair's OLDPCT (FIA 3027007010690: three tied pairs ⇒ crown
        # ICR ±1 ⇒ cycle-2 DDS ±0.0154 on 11 records).
        length(cp) == t.n ? copyto!(t.old_crown_pct, 1, cp, 1, t.n) : ie_seed_backdated_oldpct!(s; bratio = v isa EasternMontana ? em_bratio : nothing)
    elseif v isa Kootenai || v isa BritishColumbia
        length(cp) == t.n && copyto!(t.old_crown_pct, 1, cp, 1, t.n)
    else
        return false
    end
    return true
end

# … while the records are still those of CRATET: before CUTS, and before a caller adds trees (their OLDPCT is 0).
function _preseed_oldpct!(s::StandState)
    c = s.control; rd = s.root_disease
    c.cycle == Int32(0) && !c.oldpct_preseeded && !(rd isa RootDiseaseState && rd.setp_deferred) && (c.oldpct_preseeded = _seed_cycle1_oldpct!(s))
    return nothing
end

# Cycle-1 OLDBA/RELDM1 for the IE-family crown backdating: grincr.f:293-294 latches them from the last DENSE just
# before CUTS. The .sum driver runs CUTS ahead of grow_cycle! (after latch_itrn_grincr!), so a cycle-1 thin must not
# leak into them: MEASURED FVSkt_up 196396140020004 THINBTA 2012 150 — the post-thin BA here gave every 2022 ICR 1-2
# low, 2012-22 accretion 112 vs 114 and mortality 84 vs 69.
_seed_cycle1_oldba!(s::StandState) = (latch_itrn_grincr!(s); c = s.control;
    s.plot.old_ba = c.grincr_oldba; s.plot.relative_density_prev = c.grincr_reldm1; nothing)

function latch_itrn_grincr!(s::StandState)
    c = s.control
    if c.itrn_grincr_cycle != c.cycle
        c.itrn_grincr = Int32(s.trees.n); c.itrn_grincr_cycle = c.cycle
        c.grincr_oldba = s.plot.basal_area; c.grincr_reldm1 = s.plot.relative_density   # grincr.f:293-294
        isempty(s.estab.addtrees) || (s.plot.sdi_before_cut = stand_sdi_reineke(s))      # grincr.f:244 SDIBC, for ESADDT
        # bc/grincr.f:288 OLDTPA=TPROB, just before CUTS: BC NISI DMSHAP reads TPA = MAX(TPROB, OLDTPA) (dmshap.f:209), so a
        # thinned cycle keeps the PRE-thin density. Latched here, not in grow_cycle!, because the .sum driver runs CUTS ahead
        # of grow_cycle! — MEASURED FVSbc_up YSM029-265 THINBTA 2 150: cycle-2 DMSHAP TPROB 60.70, OLDTPA 284.16 (jl had
        # 60.70/60.70 ⇒ a different crown-shape score, DMINF off from cycle 2, 2048 .sum Ht/MCuFt off).
        s.plot.old_tpa = stand_oldtpa(s); s.plot.old_qmd = s.plot.qmd                    # grincr.f:291/295 OLDTPA=TPROB, ORMSQD=RMSQD
        _bc_newsi(s) && dm_oldtpa!(s)
        # Cycle 1's OLDPCT (cratet.f OLDPCT=PCT) is a per-record value CUTS/COMCUP then MOVE (TREMOV), so it is put on the
        # records here, while they are still in inventory order. (Not ahead of a pending RDMN1 compression, which runs
        # at fvs.f:346 before the cycle loop: rd_mn1_compress! seeds it on the inventory records just before its COMPRS,
        # leaving oldpct_preseeded set — or, for a variant with no backdated OLDPCT, _seed_cycle1_oldpct! is a no-op.)
        # Cycle 1's WK1 (the DO-220 DG) needs no pre-seed: its stash follows the records (_record_move_hook) and
        # grow_cycle! seeds it.
        _preseed_oldpct!(s)
    end
    return c.itrn_grincr
end

"""
    purge_inventory_dead!(s)

base/fvs.f:349-352 "DONE WITH DEAD TREES THAT WERE PRESENT IN THE INVENTORY. PURGE THEM FROM THE LIST": IREC2=MAXTP1 after the
inventory reports (PRTRLS(1), SVSTART, FVSSTD), ahead of RDMN1(2) and the first cycle. From here on the whole MAXTRE list
belongs to the live records: MEASURED FVSca_up, 981 live + 73 inventory dead records triple in cycle 2 (981 ≤ 1000).
"""
function purge_inventory_dead!(s::StandState)
    t = s.trees
    if t.ndead > 0
        s.density.inv_dead = true; t.ndead = 0
    end
    return s
end

# IFINT at the inventory: DG_MEASURE of the database (dbsstandin.f:702) or grinit's value (10; 5 in SN/OC/OP); the GROWTH
# keyword changes FINT only.
inventory_ifint(s::StandState) = s.control.dbs_ifint >= 0 ? Int(s.control.dbs_ifint) :
    (s.variant isa Southern || s.variant isa OregonCoast || s.variant isa Olympic) ? 5 : 10

"WK2 of a record whose survivor BRTREG set: PROB·0.99999 itself for a canker kill, else PROB−survivor."
_brtreg_wk2(p::Float32, q::Float32)::Float32 = (k = p * 0.99999f0; q == p - k ? k : p - q)

"""
    grow_cycle!(state; fint=5f0) -> (; accretion, mortality)

Advance the stand by one growth cycle: recompute density, grow diameters/heights
(with record tripling), apply mortality, update dimensions, and recompute volumes.
Returns the period's per-acre annual cubic accretion and mortality: OACC(7)/OMORT(7), the PCTILE totals (UPDATE's IND
order) of WK5 = (newCFV−oldCFV)·survivingTPA/fint (vols.f:279-283) and WK6 = MIN(WK2,PROB)·oldCFV/fint (update.f:72-93),
both ÷ gross area. Requires the cycle-start
volumes to be present in `trees.cuft_vol` (run `compute_volumes!` once at setup).
"""
# The MORTS kill WK2 per original record, EXACT: the applied kill buffer (mortality! leaves `killed` in
# s.scratch.mort_killed and sets tpa = max(0, P − killed)) when it reproduces the observed survivor bit-for-bit, else
# the old−new difference. Recovering WK2 by subtraction alone is inexact (P − fl(P−W) ≠ W), and the tripling seams need
# the exact WK2 because FVS forms survivors as PROB·w − WK2·w (triple.f:30-32/75-76, then UPDATE).
function _morts_wk2(s::StandState, old_tpa::Vector{Float32}, nlive::Int)::Vector{Float32}
    t = s.trees; kb = s.scratch.mort_killed
    w = Vector{Float32}(undef, nlive)
    @inbounds for i in 1:nlive
        k = i <= length(kb) ? kb[i] : -1f0
        w[i] = (k >= 0f0 && t.tpa[i] == max(0f0, old_tpa[i] - k)) ? k : old_tpa[i] - t.tpa[i]
    end
    return w
end

"""
    estab_esgent_chain!(s, nstart, c; fint)

The variant ESGENT (esgent.f → REGENT(.TRUE.,ITRNIN)) of the records ESTAB booked at nstart+1:t.n, with the REGENT(LESTB)
inputs snapshotted in grow_cycle! (`c`, the gradd.f:192 DENSE + grincr.f ATAVH/ATBA/ATCCF). Called at the end of the ESNUTR
seam (estab.f:1493) and, when the list fills, MID-ESTAB before ESCPRS (estab.f:1183-1189, strp :562-568). The eastern
SN/NE/CS/LS and OC/OP ESGENT runs inside establish! (its phase 2); AK's inside ak_estab!.
"""
function estab_esgent_chain!(s::StandState, nstart::Int, c::NamedTuple; fint::Float32)
    s.wpbr === nothing || wpbr_brestb_new!(s, nstart)   # BRESTB (estb estab.f:1265/1355/1445, strp :661) seeds the new hosts before ESGENT
    ak = s.variant isa SoutheastAlaska                    # its trace of ESGENT is in ak_esgent!
    ak || _phase2_esgent(s.variant) || esgent_head!(s, nstart + 1)
    # CR-only: esgent.f grows the just-established regen IN their creation cycle via REGENT (eastern leaves them
    # ungrown per GRADD order — bit-exact). Fixes the ESTAB 1-cycle-offset (TopHt lag) on cr_estab.
    s.variant isa CentralRockies && cr_esgent!(s, nstart; fint = fint, atavh = c.at_avh, atrelden = c.at_relden,
        relden_pre = c.tu_relden, avh_pre = c.tu_avh, pccf_pre = c.tu_pccf)   # cr/esgent.f → REGENT(LESTB)
    s.variant isa Teton && tt_esgent!(s, nstart; fint = fint,
        atavh = c.at_avh, atba = c.at_ba, atrelden = c.at_relden,
        relden_pre = c.tu_relden, ba_pre = c.tu_ba, pccf_pre = c.tu_pccf)   # TT: tt/esgent.f → REGENT(LESTB)
    (s.variant isa WestCascades || s.variant isa PacificNorthwest) && wc_esgent!(s, nstart; fint = fint, atavh = c.at_avh,
        avh_pre = c.wc_avh, ptba_pre = c.wc_ptba, pccf_pre = c.wc_pccf)   # WC: wc/esgent.f → REGENT(LESTB)
    s.variant isa EastCascades && ec_esgent!(s, nstart; fint = fint,
        atavh = c.at_avh, atrelden = c.at_relden,
        relden_pre = c.bm_relden, avh_pre = c.bm_avh, pccf_pre = c.pccf)   # EC western: grow birth-cycle regen (ec/esgent.f)
    s.variant isa EasternMontana && em_esgent!(s, nstart; fint = fint,
        atba = c.at_ba, atccf = c.at_relden, atavh = c.at_avh,
        relden_pre = c.em_relden, ba_pre = c.em_ba, pccf_pre = c.em_pccf)   # EM: em/esgent.f -> REGENT(LESTB) (#137)
    s.variant isa Utah && ut_esgent!(s, nstart; fint = fint,
        atavh = c.at_avh, atrelden = c.at_relden,
        relden_pre = c.tu_relden, avh_pre = c.tu_avh, pccf_pre = c.tu_pccf)   # UT western: grow birth-cycle regen (ut/esgent.f, #184); #194-class start-of-cycle ATAVH/ATCCF blend for PCTRED
    s.variant isa SouthCentralOregon && so_esgent!(s, nstart; fint = fint, atavh = c.at_avh, atrelden = c.at_relden,
        relden_pre = c.st_relden, avh_pre = c.st_avh, ba_pre = c.st_ba, pccf_pre = c.pccf)   # so/esgent.f (strp)
    s.variant isa WestSierra && ws_esgent!(s, nstart; fint = fint, atavh = c.at_avh, atrelden = c.at_relden,
        relden_pre = c.st_relden, avh_pre = c.st_avh, ba_pre = c.st_ba, pccf_pre = c.pccf)   # ws/esgent.f (strp)
    s.variant isa CentralCalifornia && ca_esgent!(s, nstart; fint = fint, avh_pre = c.st_avh, ba_pre = c.st_ba,
        pccf_pre = c.pccf)                                                                                  # ca/esgent.f (strp)
    s.variant isa Klamath && nc_esgent!(s, nstart; fint = fint, avh_pre = c.st_avh, ba_pre = c.st_ba,
        pccf_pre = c.pccf)                                                                                  # nc/esgent.f (strp)
    s.variant isa Ontario && on_esgent!(s, nstart; fint = fint, avh_pre = c.st_avh, ba_pre = c.st_ba, pccf_pre = c.pccf)   # strp esgent.f → canada/on/regent.f LESTB
    s.variant isa BritishColumbia && bc_esgent!(s, nstart; fint = fint, atba = c.at_ba, atccf = c.at_relden,
        atavh = c.at_avh, ba_pre = c.st_ba, relden_pre = c.st_relden, pccf_pre = c.pccf)   # strp/esgent.f → bc/regent.f LESTB
    s.variant isa CentralIdaho && ci_esgent!(s, nstart; fint = fint, atavh = c.at_avh, atba = c.at_ba,
        atccf = c.at_relden, relden_pre = c.wc_relden, ba_pre = c.wc_ba, avh_pre = c.wc_avh,
        pccf_pre = c.wc_pccf, ptba_pre = c.wc_ptba)   # CI: ci/esgent.f → REGENT(LESTB) (_ci_regent!)
    s.variant isa BlueMountains && bm_esgent!(s, nstart; fint = fint,
        atavh = c.at_avh, atrelden = c.at_relden,
        relden_pre = c.bm_relden, avh_pre = c.bm_avh, pccf_pre = c.pccf)   # BM western: grow birth-cycle regen (bm/esgent.f, #185); #194-class start-of-cycle ATAVH/ATCCF blend for PCTRED
    s.variant isa Kootenai && kt_esgent!(s, nstart; fint = fint, atavh = c.at_avh, atba = c.at_ba,
        atrelden = c.at_relden, relden_pre = c.st_relden, ba_pre = c.st_ba, pccf_pre = c.pccf)   # kt: estb/esgent.f
    s.variant isa InlandEmpire && ie_esgent!(s, nstart; fint = fint,
        atavh = c.at_avh, atba = c.at_ba, atrelden = c.at_relden,
        relden_pre = c.ie_relden, ba_pre = c.ie_ba, pccf_pre = c.pccf)   # IE western: grow birth-cycle regen (ie/esgent.f, #186; NIVAR). #194-class: start-of-cycle TEMAHT/TEMBA/TEMCCF for DADJ
    ak || esgent_records!(s, nstart + 1)
    (_strp_abirth(s.variant) || s.variant isa _EAST) && esgent_add_gentim!(s, nstart, fint)   # strp/estab.f:707 (after ESGENT) ABIRTH += GENTIM
    return nothing
end

# grow_cycle!'s result once a fatal ERRGRO (errgro_fatal!) stopped the cycle: the caller (write_sum_file) stops the stand there.
const _FATAL_GROW = (; accretion = 0f0, mortality = 0f0)

# A stand cycle in mode 2 of the landscape program: ppmain.f stops every stand after GRINCR, i.e. after MORTS and TRIPLE, runs the pine
# beetle over all of them and raises WK2 (BMKILL) before GRADD. `kill(s, prob, wk2)` is that stop: the (tripled) records are at full PROB
# and `wk2` is their mortality, raised in place. It takes the place of the other beetle models, which GRINCR does not ask in mode 2.
# `cvrem()` (asked by write_sum_file once per grown cycle) returns that cycle's BMKILL OCVREM(7) addends
# (CVOLREM(·,1), CVOLREM(·,2)) — `nothing` when BMKILL took its early exit. `phase1(s)` is called where ppmain.f's
# phase-1 loop would GETSTD the stand (write_sum_file, just before GRINCR's SVS picture): the PPE SVS common swap.
struct PPEWwpbSeam
    kill::Function
    cvrem::Function
    phase1::Function
end
PPEWwpbSeam(kill::Function) = PPEWwpbSeam(kill, () -> nothing, s -> nothing)

"""
    grow_cycle!(s; fint, hooks...) -> (; accretion, mortality)

TREGRO: one growth cycle of the stand.
"""
function grow_cycle!(s::StandState; kwargs...)
    g = grow_increments!(s; kwargs...)
    g === nothing && return _FATAL_GROW
    grow_update!(s, g)
    return grow_establish!(s, g)
end

"GRINCR, and GRADD as far as stop point 5: increments, mortality, tripling, insects, fire and disease. `nothing` after a fatal error."
function grow_increments!(s::StandState; fint::Float32 = 5f0,
                     carbon_hook::Union{Nothing,Function} = nothing,
                     pofl_hook::Union{Nothing,Function} = nothing,
                     fuel_period::Union{Nothing,Real} = nothing,
                     wwpb_barrier::Union{Nothing,PPEWwpbSeam} = nothing,
                     fmmain_hook::Union{Nothing,Function} = nothing)
    dbg_icyc(s) == s.control.cycle + 1 || dbg_cycle!(s, Int(s.control.cycle) + 1)           # ICYC=ICYC+1; the .sum driver does it before SETSITE
    s.svs isa SVSState && empty!(s.svs.prob_pile)
    s.fire === nothing || empty!(s.fire.prob_prefire)                                       # the densities before a burn hold for its cycle only (FMPROB=PROB, fmmain.f:109)
    s.control.cycle == Int32(0) && (purge_inventory_dead!(s); rd_mn1_compress!(s))   # rd/rdmn1.f RDMN1(2) (fvs.f:356): RD's >IRRTRE compression + RDSETP
    # BM: the first grow cycle's DGDRIV reads the PCT that CRATET's DENSE (cratet.f:692) built over CRATET's IND
    # (IND1-seeded RDPSRT, see bm_cratet_ind!), not a fresh gradd.f:186-style sort; a thin re-sorts (cuts.f:302).
    _rd_nodense = s.root_disease isa RootDiseaseState && s.root_disease.skip_dense   # rd_mn1_compress! (no DENSE)
    _cratet_ind = s.control.cycle == Int32(0) && !s.density.ind_resorted
    _rd_nodense ? (s.root_disease.skip_dense = false) :
    compute_density!(s; cratet_ind = _cratet_ind)   # CI: ci/cratet.f:230-233/:337 → :732 DENSE, same as BM
    # ... and the first cycle's UPDATE (update.f:93) / VOLS PCTILE sums OMORT(7)/OACC(7) over that same CRATET IND: no
    # RDPSRT(DBH,IND) runs between CRATET and the first GRADD unless CUTS deleted records (ind_resorted). An unstable
    # IND1-seeded sort orders equal-DBH records differently from a fresh one (SN 238813815010854: Mort 1 ULP).
    _cratet_ind0 = _cratet_ind ? bm_cratet_ind!(s, Vector{Int32}(undef, s.trees.n)) : nothing
    let x = s.control.ev_x.api_dense
        (x isa NamedTuple && length(x.ind) == s.trees.n) && (_cratet_ind0 = copy(x.ind))
    end
    s.density.ind_resorted = false
    # The driver's CUTS-entry TREDEL (cuts!, activities due) compacted the list without a following DENSE: FVS's cycle then reads
    # the last DENSE's PTBALT by slot (TREMOV does not move it), not this fresh recomputation over the compacted records.
    let d = s.density
        d.ptbal_stale_n >= 0 || empty!(d.dense_stale)         # a thin removed trees: DENSE ran again
        if d.ptbal_stale_n >= 0
            copyto!(d.point_bal, 1, d.ptbal_stale, 1, d.ptbal_stale_n); d.ptbal_stale_n = -1
            # ... and its PCT, summed over the uncompacted list (another order among equal diameters ⇒ 1 ULP)
            ((s.control.cycle > 0 || s.control.ev_x.api_dense !== nothing) && length(d.pct_stale) == s.trees.n) && copyto!(s.trees.crown_ratio, 1, d.pct_stale, 1, s.trees.n)
        end
        if !isempty(d.dense_stale)
            p = s.plot; x = d.dense_stale; np = length(d.point_ba)
            p.basal_area, p.avg_height, p.qmd, p.relative_density, d.tprob = x[1], x[2], x[3], x[4], x[5]
            copyto!(d.point_ba, 1, x, 6, np); copyto!(d.point_ccf, 1, x, 6 + np, np); copyto!(d.point_tpa, 1, x, 6 + 2np, np)
        end
        empty!(d.pct_stale); empty!(d.dense_stale)
    end
    # ECON: ECSETP (fvs.f:148, once before cycling — default STRTECON at IY(1), revenue-class sort) then
    # ECSTATUS(…,0) (grincr.f:273, cycle start before CUTS). Inert unless an ECON block is active.
    econ_cycle_start!(s)
    root_disease_mn2!(s, fint)           # WRD grincr.f RDMN2 seam (cycle start) — inert unless an RDIN block is active
    mults_managed!(s)                    # dgdriv.f MULTS(7,…): a dated MANAGED (activity 82) sets MANAGD before DGF
    # clgmult.f runs every cycle inside DGDRIV even with ITRN=0 (SPWTS=0 ⇒ SPGMULT=1); jl skips growth on a bare
    # stand, so start each cycle at 1 (climate_growth_wk4! overwrites it when it runs) and clear last cycle's report.
    (s.climate !== nothing && s.climate.active) &&
        (fill!(s.climate.spgmult, 1f0); s.climate.pending_report = nothing; clim_acts!(s, 2804))   # grincr.f:243 SDICAL: CLMAXDEN
    # Climate SPCALIB (clmorts.f:57-75 ICYC==1): set at cycle 0 from INVENTORY presence, BEFORE establishment
    # adds regen — so an empty-at-cycle-1 establishment stand correctly gets SPCALIB=−1 (matches the oracle),
    # not a mis-calibration from a later cycle's established cohort. Inert unless CLIMATE is active.
    (s.climate !== nothing && s.climate.active && s.control.cycle == Int32(0)) && init_climate_spcalib!(s)
    # IE crown OLDPCT init (cratet.f:513): at the first grow cycle, seed OLDPCT from the BACKDATED percentile that
    # the initial-CRATET backdating DENSE (cratet.f:217-219) computes — NOT the plain inventory PCT. The backdating
    # runs over the un-deleted inventory (dead-inclusive) with each live diameter backdated to start-of-growth; see
    # ie_seed_backdated_oldpct!. Later cycles get OLDPCT from the post-crown snapshot (crown_ratio) below.
    # EM runs the same cratet.f:481 OLDPCT=PCT after the same backdating DENSE (em/dense.f ≡ ie/dense.f), with em/bratio.f.
    if s.variant isa EasternMontana && s.control.cycle == Int32(0)
        s.control.oldpct_preseeded || _seed_cycle1_oldpct!(s)
        _seed_cycle1_oldba!(s)                                   # cycle-1 OBA/RDM1 = inventory density (as IE)
    end
    if s.variant isa InlandEmpire && s.control.cycle == Int32(0)
        # cratet.f:513 saves the PCT of the :219 backdating DENSE, which crown_init_lstart_dead_inclusive! already
        # built (c.cratet_pct) over CRATET's IND1-seeded RDPSRT(.FALSE.) order; ie_seed_backdated_oldpct!'s own
        # identity-seeded sort swapped every equal-DBH pair's OLDPCT (FIA 3027007010690: three tied pairs ⇒ crown
        # ICR ±1 ⇒ cycle-2 DDS ±0.0154 on 11 records).
        s.control.oldpct_preseeded || _seed_cycle1_oldpct!(s)
        ie_dub_aspen_birthage!(s)   # cratet.f:544-563 CALL FINDAG: dub ABIRTH=SITAGE for sp18/20/21 (AS/MM/PB)
        # IE crown DCR backdates against OLDBA/RELDM1 = the PREVIOUS cycle's stand BA/RELDEN (dense.f:239-240,
        # threaded start-of-cycle; crown.f:277-281 reads them for DCRCON). Seed cycle-1's pair from the
        # inventory (pre-growth) density — analog of the OLDPCT seed above (matches oracle OBA[1]=inventory BA).
        _seed_cycle1_oldba!(s)
    end
    # KT: kt/cratet.f:578 OLDPCT=PCT right before the LSTART CROWN — the PCT of the backdating DENSE, which the shared
    # crown_init_lstart_dead_inclusive! snapshots as cratet_pct — and cycle-1 OBA/RDM1 = inventory density (kt/crown.f
    # is IE's crown model; same seeds as IE above).
    # BC: canada/bc/cratet.f:531 the same OLDPCT=PCT before the LSTART CROWN, and the same dense.f:239-240/274 OLDBA/RELDM1
    # that canada/bc/crown.f:344-349 backdates against (V3 BAL=(1-OLDPCT/100)*OLDBA). jl left OLDPCT 0 (⇒ PCT) and OLDBA
    # unthreaded (MEASURED FVSbc_dbfix Fir.20 cycle-1 CROWN: OLDPCT 84.65 / BAL 8.50 live, jl PCT / current BA ⇒ ICR ±1-4).
    if (s.variant isa Kootenai || s.variant isa BritishColumbia) && s.control.cycle == Int32(0)
        s.control.oldpct_preseeded || _seed_cycle1_oldpct!(s)
        _seed_cycle1_oldba!(s)
    end
    mr_op_cycle!(s)
    ev_opeval!(s, :grincr)                                 # PARMS SETSITE/PRMFROST (top of GRINCR, grincr.f:92/206) — once per
                                                           # cycle: normally already done by EVMON (evmon!), on the stale registers
    apply_setsite!(s)                                      # SETSITE (act 120): mid-run site change (RCON), before growth
    mr_op_setsite!(s)
    s.control.ev_x.api === nothing && apply_permafrost!(s) # PRMFROST (act 445, grincr.f:206-221): LPERM
    # FVS latches LTRIP (grincr.f:74) at cycle start from the CURRENT NOTRIP, BEFORE COMCUP (:391) may set
    # NOTRIP=.TRUE. So capture NOTRIP here: a COMPRESS this cycle suppresses tripling only from NEXT cycle.
    notrip_start = s.control.no_tripling
    # grincr.f:74 evaluates LTRIP's ITRN.LE.(MAXTRE/3) at GRINCR entry — BEFORE CUTS (grincr.f:292) TREDELs the zero-PROB
    # records the previous cycle's mortality left (cuts.f:255-275) and before COMCUP. Latched by the .sum driver ahead
    # of its own CUTS call (latch_itrn_grincr!), else here.
    itrn_grincr = Int(latch_itrn_grincr!(s))
    # ECON on (ECSTATUS after CUTS below)
    econ_on = s.econ !== nothing && s.econ.active
    # Zero-PROB record deletion happens at the START of the next cycle in FVS, not at the end of the cycle that killed
    # them: cuts.f:255-275 ("THEY GET HERE WITH ZERO PROB FROM PREVIOUS CYCLE MORTALITY") TREDELs PROB≤1E-10 on CUTS
    # entry, and COMCUP (grincr.f:391, after CUTS, before growth) TREDELs PROB≤1E-5. A record killed outright this
    # cycle (MORTS/FMKILL via UPDATE in GRADD) therefore survives THROUGH this cycle's ESNUTR, so new regen/sprouts are
    # appended AFTER it and the next cycle's swap-from-end TREDEL moves them into its slot. jl formerly ran COMCUP at
    # the end of growth (before ESNUTR), appending regen to an already-compacted list ⇒ a different physical record
    # order ⇒ different per-record REGENT/DGSCOR ZZRAN assignment. MEASURED FVSie_g16 24829032010900 post-SIMFIRE:
    # fire-killed ingrowth stubs (TPA 0) persist in the 2024 treelist; 193/193 regen height increments desynced.
    cover_on = s.cover !== nothing && s.cover.active
    cover_on && cover_grincr!(s.cover, s)                   # (a repeat after the .sum driver's own CUTS changes nothing)
    svs_grincr!(s)                                          # grincr.f:287 SVOUT "Beginning of cycle" (ICYC>1), before CUTS
    cuts_entry_tredel!(s)                                   # cuts.f:255-275 CUTS-entry zero-PROB TREDEL (+RDTDEL, +FMKILL crown carry)
    dbg_sec!(s, :cuts)
    rem = cuts!(s; fint = fint)                             # CUTS — thin (accrues econ per cut tree; stashes AUTOES XTES)
    # grincr.f:305-320: CUTS, then DENSE only if a thin removed trees (ONTREM(7)>0), THEN ATAVH=AVH / ATBA=BA / ATCCF=RELDEN are
    # saved — all BEFORE COMCUP (grincr.f:391), whose DENSE (NDEL>0, comcup.f:103-140) refreshes the common AVH/BA/RELDEN. ESTAB's
    # REGENT(LESTB) reads the saved trio (TEMAHT/TEMBA/TEMCCF). MEASURED FVSkt_g16 196396140020004 simfire cycle 3: ATAVH 4.3969569 /
    # ATCCF 0.31797519 (the 517-record list) vs jl 4.3966694 / 0.3178981 (the 461 records left after COMCUP dropped 56 PROB<=1E-5 stubs).
    api_stale = s.control.ev_x.api_dense !== nothing        # the API has changed the trees after the last DENSE: it stays the last one
    dbg_sec!(s, :dense_cut)
    (rem.tpa > 0f0 && !api_stale) && (compute_density!(s; cratet_ind = s.control.cycle == Int32(0) && !s.density.ind_resorted); s.control.ev_x.rd_dense = nothing)
    es_at_avh = s.plot.avg_height; es_at_ba = s.plot.basal_area; es_at_relden = s.plot.relative_density
    s.plot.at_avg_ht = es_at_avh; s.plot.at_ba = es_at_ba
    isempty(s.estab.addtrees) || (s.plot.sdi_after_cut = stand_sdi_reineke(s))          # grincr.f:333 SDIAC
    dbg_any(s) && (_mrep(s).e[:rg_at] = (es_at_ba, es_at_relden, es_at_avh))           # for REGENT's trace
    cover_on && rem.tpa > 0f0 && (k0 = dbg_sec!(s, :cvcut); cover_post_thin!(s.cover, s, rem.cuft, fint); dbg_sec!(s, k0))     # grincr.f:334-339, behind SILFTY
    dbg_grincr_sdi!(s, true)                                # grincr.f:332-338
    api_sdiac = s.control.ev_x.api_dense isa NamedTuple ? s.control.ev_x.api_dense.sdiac : NaN32
    crown_sdi = isnan(api_sdiac) ? stand_sdi_reineke(s) : api_sdiac   # SDIAC (grincr.f:333), CROWN's RELSDI: saved with them, before COMCUP's deletions / COMPRESS
    s.density.sdiac = crown_sdi; s.density.atsdix = sdical_xmax(s); s.density.tprobac = s.density.tprob; s.density.sdi_cycle = s.control.cycle
    save_prev!(s.trees)                                     # grincr.f:384-390
    s.variant isa BritishColumbia && copyto!(s.trees.prev_merch, 1, s.trees.wk1, 1, s.trees.n)          # canada/bc/grincr.f:381 PMRCFV = WK1
    # comcup.f:103-140 (identical in every variant build, called from the shared grincr.f:391): when COMCUP deletes
    # records (NDEL>0) it re-runs SPESRT … DENSE, so the growth DGF reads fresh density for the moved records (TREMOV
    # does not carry PTBALT/PCT). AK FIA 644916319126144 cycle 4 — 25 PROB≤1E-5 records deleted, ES020605 moved into
    # slot 511, live PBAL 255.53 (its own) vs jl 351.94 (the deleted slot-511 record's) ⇒ WK2 −1.930 vs −2.002.
    ncomcup = count(i -> s.trees.tpa[i] <= 1f-5, 1:s.trees.n)
    dbg_sec!(s, :comcup); cup = dbg(s, "COMCUP")
    cup && rpt(s, "(/' IN COMCUP (TOP): ITRN,NDEL=',2I6)", ncomcup == s.trees.n ? 0 : s.trees.n, ncomcup)
    svs_tdel!(s, 1f-5)                                      # SVTDEL (tredel.f:73) of the COMCUP deletions
    _dl = _dub_stash_live(s)
    dbg_vols_del!(s, 1f-5)
    comcup!(s.trees; onmove = _record_move_hook(s))         # COMCUP (grincr.f:391): PROB≤1E-5, after CUTS, before growth
    _bc_newsi(s) && dm_sync_rows!(s)                        # BC NISI DM rows follow the COMCUP record count (+ post-COMCUP TPROB)
    _dub_stash_trim!(s, _dl)
    # comcup.f:72-95: the COMPRESS (act 250) request runs on the list that TREDEL just compacted — after the CUTS-entry
    # (cuts.f:255-275) and the COMCUP (comcup.f:56-70) deletions, after the thin and after ATAVH/ATBA/ATCCF were saved
    # (grincr.f:322-326) — LCMPRS = ITARG < ITRN counting the survivors only. Then, when it compressed or deleted
    # (comcup.f:100-140): SPESRT, the FINDAG dub of a missing ABIRTH, DENSE.
    cup && dbg_comcup!(s)
    mr_op_compress!(s)
    compressed = !_ppe_from2(s) && apply_compress!(s)
    if ncomcup > 0 || compressed
        mr_ifst!(s); mr_ontcur!(s, _ev_dbh_order(s))        # comcup.f:196-198
        dbg_findag_all!(s, "COMCUP")
        findag_dub_missing!(s)                              # comcup.f:174-189 FINDAG → ABIRTH where ABIRTH ≤ 0
        compute_density!(s)                                 # comcup.f:139 DENSE
        dbg_any(s) && dbg_dense!(s, _ev_dbh_order(s))
        s.control.ev_x.api_dense = s.control.ev_x.rd_dense = nothing; api_stale = false
    end
    cup && rpt(s, "(/' IN COMCUP (BOT): ITRN,NDEL=',2I6)", s.trees.n, ncomcup)
    _trim_crown_bypass!(s)
    (rem.tpa > 0f0 && !api_stale) && compute_density!(s)    # recompute post-thin density
    s.control.ev_x.api_dense = s.control.ev_x.rd_dense = nothing
    if s.fire !== nothing && s.fire.active
        s.control.ev_x.fmmain_cycle = s.control.cycle
        ev_opeval!(s, :fmmain)                             # PARMS FFE activities: their OPGETs in FMMAIN (after EVMON phase 2)
        ffe_cycle_acts!(s)                                 # FMBURN/FMUSRFM activities of this cycle (DROUGHT, DEFULMOD, FUELMODL, FUELTRET, FIRECALC)
        apply_salvage!(s)                                  # SALVAGE (act 2520) — remove snags (FMSALV from CUTS)
        if !_fmtret_at_seam(s)                             # (a first-FFE-cycle FMTRET/FMFMOV waits for FMMAIN's own FMCBA load)
            apply_pileburn!(s)                             # PILEBURN (act 2523) — pile/jackpot burn (FMTRET, fmmain.f:158)
            apply_fuelmove!(s)                             # FUELMOVE (act 2530) — transfer fuel between pools (FMFMOV, fmmain.f:162)
            fmfmov_slchng!(s)                              # end of FMFMOV: SMALL/LARGE + SLCHNG (the post-activity fuel-model trigger)
        end
        # FVS runs the cut-phase FFE activities (FMSALV/FMTRET, in cuts.f) BEFORE FMMAIN's FMBURN, so the
        # salvaged snags' released CWD2B crown debris (and any fuel moved) is part of the down-wood the fire
        # samples. The summary driver stashes `fire_smlg` at the cycle START (pre-salvage); nothing between
        # then and here touches `cwd`, so on a fire cycle re-stash it to reflect the post-salvage down wood.
        fuel_period !== nothing && (s.fire.fire_smlg = _small_large_fuel(s.fire))
        # (A non-fire cycle's FMMAIN pass — FMCBA's one-time dead-fuel load on the post-cut stand included — runs at the
        # FMMAIN seam below, `fmmain_hook`.)
    end
    econ_on && !_ppe_from2(s) && econ_status!(s, Int(s.control.cycle) + 1, 1)   # ECSTATUS(…,1) after CUTS (grincr.f:370)
    # FFE: the standing-snag falldown (update_snags!) now runs in ffe_fuel_update!'s annual loop
    # INTERLEAVED with the FMCWD decay (FVS FMMAIN order FMSNAG→FMCWD→FMCADD), so the freshly-fallen
    # bole decays in the year it falls. ffe_fuel_update! is called every cycle before grow_cycle! with
    # the same current_cycle_year, so the snag year-accounting is unchanged. (Was here as a single
    # nyrs-at-once call, which let the fresh bole skip its cycle's decay → the DDW size-4/5 overshoot.)
    apply_volume_overrides!(s)               # VOLUME/BFVOLUME merch-standard overrides (volkey.f)
    t = s.trees
    nlive = t.n                              # ORIGINAL live records (pre-tripling)
    # The DBH key of FVS's last RDPSRT(ITRN,DBH,IND,.TRUE.) (gradd.f:186 / esnutr.f:325 of the previous cycle, or this
    # cycle's CUTS / COMCUP re-sort): REGENT (below) moves sub-4.5 ft seedling DBHs (ut/regent.f:383-385 DBH=D+0.001·HK)
    # before UPDATE, which sums OMORT(7)/OACC(7) in that IND — so UPDATE's IND is the sort of THIS key, not of the nudged
    # DBH. MEASURED FVSut_up 2390216010690 (ut_tally) ICYC 5: Mort 0.40635580 live vs 0.40635577 on the nudged order.
    ind_key = Float32[t.dbh[i] for i in 1:nlive]
    # MSBMRT walks the same IND: with MORTMSB, and always in ON (canada/on/morts.f:35-353 has its own default boundary)
    s.density.morts_ind = s.control.msb_slope != 0f0 || s.variant isa Ontario ?
        _ev_update_ind(s, nlive, nlive; ind0 = _cratet_ind0, key = ind_key) : Int32[]
    # Cycle-start TPA of the originals, for the period accounting.
    old_tpa = Float32[t.tpa[i]      for i in 1:nlive]
    # Tripling is active only for the first ICL4 cycles (s.control.icl4; default 2, 0 in OC and OP, n by NUMTRIP),
    # never after NOTRIPLE (no_tripling); afterwards growth is the stochastic serial-correlation path.
    # grincr.f:31 LTRIP = (ICYC.LE.ICL4 .AND. ITRN.LE.(MAXTRE/3) .AND. .NOT.NOTRIP): the ITRN≤MAXTRE/3 guard is
    # LOAD-BEARING — without it a stand whose (tripled) record count would exceed MAXTRE overflows the MAXTRE-sized
    # tree arrays (intermittent SIGSEGV in the volume loop `1:(t.n+t.ndead)`, e.g. dense ttt01 realizations at ~1000+
    # live records × 3). The inventory dead records are gone by now (purge_inventory_dead!), as in FVS.
    _ppe_from2(s) && (itrn_grincr = 0)                                    # GRINCR is entered a second time, after CUTS
    trip = !notrip_start && Int(s.control.cycle) < Int(s.control.icl4) && max(nlive, itrn_grincr) <= variant_maxtre(s.variant) ÷ 3   # (ON MAXTRE=6000) NOTRIP (prior-cycle COMPRESS) suppresses tripling
    # rd/rdtrp.f (grincr.f:220 CALL RDTRP(LTRIP)): with root disease active (RDATV LGO) LTRIP is REPLACED by
    # ICYC.LE.ICL4 .AND. ITRN.LE.IRRTRE/3 .AND. .NOT.NOTRIP — RD's PROBI/PROPI arrays hold IRRTRE=1500 records, so a
    # stand of >500 records is not tripled. ITRN there is the PRE-CUTS count: RDTRP is grincr.f:226, CUTS is :302 (so the
    # grincr-start ITRN latched by latch_itrn_grincr!, as in the base gate). MEASURED FVSbc_instr SkyRanch-Control
    # rootdis (≈1100 records): live RDMORT walks the untripled records (PROBI 1.109), jl the tripled ones (0.6×).
    # MEASURED FVSie_up rdin_kw ie_k_jctl (464 records tripled to 1392 in cycle 1, THINBBA 2012 leaves ≈330): live does
    # not triple cycle 2 (ITRN 1392 > 500 at :226); gating on the post-thin count tripled it (2022 RD_Area 39.72 vs 39.22).
    (s.root_disease isa RootDiseaseState && rd_active(s.root_disease)) &&
        (trip = !notrip_start && Int(s.control.cycle) < Int(s.control.icl4) && max(nlive, itrn_grincr) <= RD_IRRTRE ÷ 3)
    s.control.tripling = trip                                             # LTRIP
    # grincr.f:240/322 SDICAL(0,…) sets the common BAMAX = XMAX·0.5454154·PMSDIU every cycle (sdical.f:203-204, unless the
    # user BAMAX); MORTS's SDICAL overwrites it later, but a stand with no records at MORTS (bare-ground PLANT, cycle 1)
    # keeps this value for the cycle-end CROWN's PP RELSDI=BA/BAMAX (tt/crown.f:179-181). There CRATET skipped SDICHK
    # (cratet.f:731 ITRN≤0 ⇒ GO TO 500), so PMSDIU is still the grinit PERCENT (85) until cycle-1 MORTS divides it
    # (morts.f:194-195): XMAX=1 (no BA) ⇒ BAMAX=46.36. MEASURED FVStt_g16 bare PLANT cycle 1: CROWN sp10 RELSDI 0.2016 =
    # BA 9.3441/46.36; jl left BAMAX 0 ⇒ the SDI form ⇒ RELSDI 0 ⇒ top-rank PP crowns 90 vs live 84.
    # CI the same, for every species but CASE(11:16) (ci/crown.f:211-219): a stand cut to nothing in cycle 1 and planted has BAMAX =
    # 1·0.5454154·0.85 = 0.4636 (it had records at CRATET ⇒ SDICHK has made PMSDIU a fraction). MEASURED FVSci_up, 200 DF + 100 WL
    # planted 2005: WL RELSDI 1.08 ⇒ ACRNEW 3.53 ⇒ the two top-ranked larch have crowns 77/81; with the sitset BAMAX 85/88.
    if s.variant isa Union{Teton,CentralIdaho} && s.control.ba_max <= 0f0
        pm = s.plot.pct_sdimax_mort_hi > 0f0 ? s.plot.pct_sdimax_mort_hi : 0.85f0
        (Int(s.control.cycle) == 0 && itrn_grincr == 0) && (pm = pm * 100f0)
        s.control.sdical_bamax = stand_sdimax(s) * 0.5454154f0 * pm
    end
    # BC/EM V2 mortality WK1 (morts.f) = DG(I) at the START of dgdriv (dgdriv.f:141/144 WK1=DG), i.e. the PRE-prediction
    # DG: the measured input increment at cycle 1, or the previous cycle's DG later. Snapshot it before
    # diameter_growth! overwrites diam_growth. Without it WK1=0 ⇒ the Hamilton G collapses to the DGT floor ⇒
    # RIP over-predicts ⇒ over-kill. (KT/IE/TT/CI use the post-update snapshot at :791, which misses cycle-1's measured DG.)
    # Cycle 1: the per-variant DO-220 WK1 (_seed_cycle1_wk1!, from the record-following calibration stash).
    (s.variant isa BritishColumbia || s.variant isa EasternMontana || s.variant isa Ontario) &&
        (@inbounds for i in 1:t.n; t.dg_prev[i] = t.diam_growth[i]; end)
    _ie_wk1_do220 = Int(s.control.cycle) == 0 && _seed_cycle1_wk1!(s)
    (s.variant isa InlandEmpire && Int(s.control.cycle) == 0 && !_ie_wk1_do220) &&
        (@inbounds for i in 1:t.n; t.dg_prev[i] = t.diam_growth[i]; end)
    load_wk1!(s)
    seam = wwpb_barrier === nothing ? nothing : wwpb_barrier.kill
    noins = seam !== nothing || _ppe_from2(s)
    ins = !noins ? insect_go!(s, fint, trip) : insects_off!(s)   # MPBGO, DFBGO, BWEGO (grincr.f:413-426); not in PPE mode 2 (:378)
    rd_cycle_start!(s)                     # WRD: size driver (RDESTB for last cycle's regen) + WK1=DG snapshot (dgdriv.f)
    mr_op_growth!(s); mr_op_mist!(s)
    dbg_any(s) && (dbg_saved(s)[:wk4_dgf] = copy(dbg_wk4(s)))            # DGF runs before CLGMULT (dgdriv.f:136-142)
    s.variant isa Union{Southern,Northeast,CentralStates,LakeStates,Ontario,SoutheastAlaska} ||
        dbg_wk4!(s, _ -> 1f0, Int(s.trees.n))                            # dgdriv.f CLGMULT(WK4)
    dbg_sec!(s, :dgdriv)
    stash = diameter_growth!(s, s.variant; tripling = trip, sfint = fint)  # DGs only; no records yet
    stash === nothing || t.n == 0 || (dbg_line!(s, :triple, "(' CALLING TRIPLE, CYCLE=',I2)", dbg_icyc(s)); s.variant isa BritishColumbia || dbg_line!(s, :triple, "(' CALLING REASS, CYCLE=',I2)", dbg_icyc(s)))
    # IE cycle-1 WK1 dub (dgdriv.f:755-795 LSTART "DUB IN DBH INCREMENT FOR TREES ON WHICH IT WAS NOT
    # MEASURED"): the calibration pass sets DG(I) per dgdriv.f:774-795, and that value becomes cycle-1 WK1
    # (dgdriv.f:142 WK1(I)=DG(I) before DGF recomputes DG). The FVS precedence, EXACTLY:
    #   • HT≤4.5 (seedling)          ⇒ DG(I)=0  (dgdriv.f:784-785) ⇒ WK1=0   [unconditional — the keep-measured
    #                                   branch at :774 requires HT>4.5, so a sub-breast-height tree is ALWAYS zeroed]
    #   • HT>4.5, measured DG>0       ⇒ WK1 = measured DG           (dgdriv.f:774-782)
    #   • HT>4.5, no measured DG      ⇒ WK1 = DGF dub                (dgdriv.f:786-792)
    # The snapshot above (665-666) copied `diam_growth` = the measured input DG, which for a FIA/no-remeasurement
    # stand is the −1 MISSING sentinel (apply_growth_input_types!, IDG=1). jl's own DGF prediction (diam_growth
    # just filled by diameter_growth!) is the faithful analog of the FVS dub for the HT>4.5 unmeasured case.
    # ★ The HT≤4.5 ⇒ 0 branch is LOAD-BEARING for dense seedling stands: a sub-breast-height FIA seedling carries a
    # nominal DBH (~0.1") but HT<4.5, so FVS gives it WK1=0 ⇒ Hamilton G collapses to the DGT floor (0.05/BARK) ⇒
    # HIGH cycle-1 mortality. Without this branch jl fed WK1=predicted-DG (often >0.5 for a vigorous DF seedling),
    # inflating 11.2007·G + 6.07129·G/D ⇒ RIP collapses ⇒ massive under-kill (oracle 39607788010690 cyc-1 drop
    # 1614 vs jl 344). Verified vs FVSie_g16: all 3 cyc-1 seedling records HT=1.01 ⇒ WK1=0 ⇒ mortG≈0.079. CYCLE-0 only.
    (s.variant isa InlandEmpire && Int(s.control.cycle) == 0 && !_ie_wk1_do220) &&
        (@inbounds for i in 1:t.n
            if t.height[i] <= 4.5f0
                t.dg_prev[i] = 0f0                                   # dgdriv.f:784-785
            elseif t.dg_prev[i] <= 0f0
                t.dg_prev[i] = t.diam_growth[i]                      # dgdriv.f:786-792 (DGF dub analog)
            end
        end)
    # IE REGENT(LESTB) (ie_esgent!) reads the START-of-cycle (post-thin, pre-growth) stand density as TEMAHT/
    # TEMBA/TEMCCF (grincr.f:316-320 ATAVH/ATBA/ATCCF → regent.f:218-222; regent.f:326-328 AH=TEMAHT,R=TEMCCF;
    # :1082-1083 BANEXT=TEMBA,RDNEXT=TEMCCF) — NOT the post-growth density. Capture it here (the same values
    # small_tree_growth! reads) before growth+establishment recompute avg_height upward; ie_esgent! uses it for
    # the DADJ AH-vs-4.5 relh clamp (else on a stand whose trees grew past 4.5 ft, relh<0⇒0 ⇒ DADJ=0.65 instead
    # of the pre-growth all-seedling relh=1 ⇒ DADJ=0.65−DELMAX≈0.77: every crossing seedling's dubbed DBH ~0.12"
    # too small, halving the birth-cohort BA — the dominant plant-regime residual). Same #194 ATAVH class CI
    # already fixed. IE-only (only ie_esgent! consumes this trio; every other variant path is unchanged).
    # (es_at_avh / es_at_ba / es_at_relden = grincr.f:316-320 ATAVH/ATBA/ATCCF, captured right after CUTS above)
    @inbounds for i in 1:t.n; t.temhtg[i] = -1f0; end   # TEMHTG: set by each height_growth! at its LTRIP block
    dbg_sec!(s, :htgf)
    height_growth!(s, s.variant; scale = fint / htg_period(s.variant))   # HTG scaled to cycle (YR: SN=5, NE=10)
    dbg_any(s) && _tr_mishgf_end(s)
    htgf_triple_cap!(s, stash)   # htgf.f LTRIP: copies take TEMHTG under the size cap of their record
    # IE htgf.f (317-347) recomputes each TRIPLED large-tree copy's HTG from the copy's spread DG (the
    # NI-section species); height_growth! only computed the central record's HTG, leaving the copies flat.
    # Deterministic (no RNG) ⇒ stream untouched. Restores the copy height spread the oracle produces.
    s.variant isa InlandEmpire && ie_triple_htg!(s, stash; scale = fint / htg_period(s.variant))
    s.variant isa EasternMontana && em_triple_htg!(s, stash; scale = fint / htg_period(s.variant))
    s.variant isa CentralIdaho && ci_triple_htg!(s, stash; scale = fint / htg_period(s.variant))
    s.variant isa Kootenai && kt_triple_htg!(s, stash; scale = fint / htg_period(s.variant))
    s.variant isa WestSierra && ws_triple_htg!(s, stash)   # ws/htgf.f:921-956 copy HTG = TEMHTG·DG(copy)/DG
    dbg_htgf_copies!(s, stash)
    dbg_sec!(s, :regent)
    small_tree_growth!(s, stash, s.variant; fint = fint)  # REGENT overrides DG/HTG for small trees (SN <3", NE <5")
    let l = ppe_link(s); (l === nothing || l.proj === nothing) || l.proj(s, stash, fint); end     # HVPROJ (ppe_external.jl) ends the trial run here
    dbg_sec!(s, :fixdg)
    apply_fixes!(s, stash, fint)   # FIXDG/FIXHTG, after all growth, before MORTS (grincr.f:451)
    # CR dwarf mistletoe spread/intensification (mistoe.f MISTOE, gradd.f:96 — after growth+FIXHTG, before
    # UPDATE; uses HTG). Updates per-tree DMR, drawing rann! in ISCT order (RNG-aligned to FVS). No-op for
    # non-CR and for mistletoe-free stands (SMR=0 ⇒ zero draws). The DM mortality it enables is max-combined
    # in mortality! (below); the DM diameter growth-loss is applied in diameter_growth!.
    # (CR joins the IE-family seam below: the spread runs here only on a NON-tripling cycle.)
    # MISTOE TRIPLING SEAM (mirrors the RD rd_post_triple pattern below). FVS runs MISTOE at gradd.f:96 —
    # in GRADD, AFTER GRINCR's MORTS+TRIPLE (grincr.f:535/543) — so on a TRIPLING cycle the spread draws its
    # per-infected-tree rann! on the ALREADY-TRIPLED record list (ITRN×3), not the un-tripled ITRN. jl ran
    # ie_mistoe! here (pre-mortality/pre-triple), so on a tripling cycle it drew 1/3 of FVS's mistletoe draws
    # (measured stand 1143092700290487: jl 2 vs oracle 6 at cyc0, jl 6 vs oracle 18 at cyc1) — desyncing the
    # SHARED main rann! stream for every downstream DGSCOR/REGENT draw (the #206 straddle). DEFER the spread to
    # the post-triple block (right after mortality_and_fire!) when this cycle triples; the pre-mortality dmr is
    # unchanged for the DM growth-loss (start-of-cycle, applied at diameter_growth!). DM mortality is NOT part of
    # MORTS: MISMRT is called inside MISTOE after the spread and MISINF (mistoe.f:517-522), so on a tripling cycle
    # it too moves post-triple (mis_post below). Non-tripling cycles keep the existing seam (MORTS/TRIPLE draw no
    # rann!, and spread → MISINF → DM max-combine in mortality! is the FVS order) — byte-identical there.
    # CR (cr/mistoe.f + mismrt.f + misinf.f, the same GRADD MISTOE call) takes the same seam: MEASURED live FVScr
    # 5278473010690 MISTPINF 1 0 1.0 3.0 — MISINF's MISRAN visits the 27 TRIPLED records (live MistCD round-robin
    # 1,2,3 over the post-REASS physical index); jl ran it pre-TRIPLE on 9 records and the copies inherited the
    # parent's DMR (2015 DMR1 16.8 vs live 102 TPA, Mort 16 vs 17).
    mis_defer = (_base_mistoe_on(s) || s.variant isa CentralRockies || _bc_newsi(s)) && (stash !== nothing)   # + BC (west-kcwa-2)
    # mis_post: on a NON-fire tripling cycle the WHOLE GRADD MISTOE call (mistoe.f: spread → MISINF :517 →
    # MISMRT :522) runs post-TRIPLE on the tripled records at full pre-UPDATE PROB (the post-triple block
    # below) — not just the spread. MISINF must follow the spread (else the spread intensifies the
    # freshly-forced DMR in the same cycle) and MISMRT must read the post-spread DMR on the tripled PROB
    # (else the DM kill uses the pre-spread DMR). dm_mrt_defer keeps MORTS from applying the DM kill.
    # Fire cycles triple inside mortality_and_fire! and keep the previous order.
    mis_post = mis_defer && !_ffe_kill_due(s)
    dbg_sec!(s, :mistoe)
    if !mis_defer
        _tr_mistoe(s)
        # MISTOE (gradd.f:96) runs on the pre-UPDATE stand: OC's ORGANON hook has already grown HT/DBH/ICR inline, and the spread compares
        # DMTALL*0.7 against HT(I) (mistoe.f:402) — MEASURED FVSoc_tiered 645182389126144 TIMEINT 10: tree 52 takes the 2nd RANN (+3 ⇒ DMR 6)
        # on the pre-growth heights, jl (post-growth) took the else branch and desynced the stream.
        _base_mistoe_on(s) && _oc_with_pre_dims(() -> with_ffert_htg(() -> ie_mistoe!(s; fint = fint), s, fint), s)   # western MISTOE spread (mistoe.f) — shared across N-Rockies Wykoff + BC
        s.variant isa CentralRockies && with_ffert_htg(() -> cr_mistoe!(s; fint = fint), s, fint)   # CR MISTOE spread (cr links the same mistoe.f; 38-sp DATA)
        _bc_newsi(s) && with_ffert_htg(() -> bc_newsi_mistoe!(s; fint = fint), s, fint)   # BC NEWSI: DMTREG + DMMDMR (canada/newmist/mistoe.f:252-253)
    end
    mis_defer || dm_misinf!(s)   # MISTPINF forced initial DM infection (misinf.f MISINF, mistoe.f:517 — after spread, before DM mortality); inert w/o a card
    # The report driver's hook onto the FMMAIN point (gradd.f:118 — after REGENT's direct small-tree DBH/ICR, GRINCR's
    # TRIPLE and gradd.f:96 MISTOE, before UPDATE): a non-fire cycle's whole FMMAIN pass (FMCBA, the FFE reports, the annual
    # fuel loop), run on the TRIPLEd list (`stash`) when the cycle triples. On a mis_post cycle the spread runs post-TRIPLE,
    # so the pass waits for it there (fmm_late): FMSNAG's FMR6HTLS draws follow the spread's (MEASURED FVSso_g16
    # 374286168489998 SALVAGE cycle 0: the seam annual loop ran before the spread ⇒ 2025 Standing_Dead 3.243 vs live 3.783).
    # The insect models too (TMCOUP and BWECUP, gradd.f:101-108) come before it: FMMAIN sees their top-kill and crowns.
    seam_late = mis_post || (ins && !_ffe_kill_due(s))
    dbg_sec!(s, :fmmain)
    fmm_late = seam_late && fmmain_hook !== nothing
    if dbg_any(s) && !seam_late && !_ffe_kill_due(s)
        _oc_with_pre_dims(s) do
            done = tr_hold(() -> tr_fmmain!(s, stash, fint), s)
            fmmain_hook === nothing || tr_hold(() -> fmmain_hook(s, stash), s, done)
        end
    else
    fmm_late || fmmain_hook === nothing || _oc_with_pre_dims(() -> fmmain_hook(s, stash), s)
    end
    s.control.fatal && return nothing            # gradd.f:118-120 FMMAIN's fatal ERRGRO ⇒ GRADD/TREGRO/FVS RETURN
    # WRD RDTREG seam ORDERING. FVS runs the ENTIRE root-disease chain (RDCNTL: RDINSD/RDSPRD/RDINF/RDMORT/
    # RDSTP, then RDEND, then RDGROW) in GRADD (gradd.f:131) AFTER GRINCR's TRIPLE (grincr.f:543). MORTS only
    # sets the WK2 kill array (PROB is untouched); TRIPLE (triple.f:67/129) splits PROB *and* WK2 proportionally;
    # RDTREG's RDINSD/RDMORT/RDSTP therefore see the ALREADY-tripled records at FULL pre-mortality PROB, and
    # UPDATE (gradd.f:180) subtracts WK2 only afterwards. Running the chain on the un-tripled list (ITRN, not
    # ITRN×3) coarsens RDINSD's NUMTRE=INT(IRINIT/ITRN) Monte-Carlo (rdinsd.f:290) → over-infection → an
    # undersized cyc-1 stump the faithful rd_inoc_decay! destroys → disease fizzles. So when this cycle BOTH
    # triples (stash) AND has no SIMFIRE, DEFER the whole chain to the post-triple block below (rd_post_triple);
    # otherwise (no tripling, or a fire cycle) FVS's RDTREG also runs un-tripled, so keep the pre-triple call.
    rd_stand = (s.root_disease !== nothing) && rd_linked(s.root_disease) &&
               s.root_disease.iroot != 0 && s.root_disease.driver !== nothing
    rd_post_triple = rd_stand && (stash !== nothing) && !_ffe_kill_due(s)
    # A FIRE tripling cycle triples inside mortality_and_fire! (MORTS → TRIPLE → FMBURN → FMKILL(1)); FVS's RDTREG
    # (gradd.f:131) follows FMKILL(1) on those tripled full-PROB records with WK2 = MAX(MORTS, FIRKIL), so the chain is
    # deferred to just after it (rd_fire_post). jl ran RDCNTL here on the un-tripled list, then skipped RDEND, RDGROW and
    # the RD report and never RDTRIPped the driver (the report-time resize booked the tripled parts as RDESTB regen).
    rd_fire_post = rd_stand && (stash !== nothing) && _ffe_kill_due(s)
    dbg_sec!(s, :rdtreg)
    if !(rd_post_triple || rd_fire_post)                             # WRD gradd.f RDTREG seam — inert unless an RDIN block is active
        rpt_on(s) && (_mrep(s).e[:gen_rdtreg] = (Int(s.control.cycle), length(get(_mrep(s).e, :gen, ()))))     # FMMAIN comes before RDTREG (gradd.f:118/131): see `gen_id_fmmain!`
        root_disease_treg!(s, fint)
    end
    # FFE SIMFIRE this cycle? FVS computes MORTS (GRINCR) on the FULL pre-fire stand into WK2,
    # then GRADD's FMKILL sets WK2(I)=MAX(WK2(I),FIRKIL(I)) (fmkill.f:86) — a tree dies from
    # whichever is LARGER, density/background MORTS or fire, NOT both summed. The old code ran
    # fire FIRST (density mortality then saw the thinned post-fire stand → under-kill on a dense
    # burn, fire_fuel9 2010 TPA 155 vs FVSsn 143). Replicate the MAX combine, each kill measured
    # on the same pre-fire stand. Non-fire path is byte-identical (fk≡0 ⇒ kill = mk).
    # FFE fire cycle: the carbon report (carbon_hook, FVS FMCRBOUT) and the deferred FFE annual fuel update
    # (fuel_period, the FMSNAG/FMCWD/FMCADD loop) run inside mortality_and_fire! right after FMBURN and
    # before the WK2 combine — the FVS fmmain.f order (FMBURN:170 → FMCRBOUT:206 → annual loop:228 → FMKILL).
    # So the fire consumes/snags the START-of-cycle fuels (the report driver withholds the pre-grow
    # ffe_fuel_update! for the fire cycle and hands its period here). Non-fire cycles pass neither ⇒ no-op.
    # `pofl_hook(st, stash)`: an FMMAIN-time sampler (the PotFire torching probability) — it sees FVS's FMMAIN RNG
    # state and, in a non-fire cycle, the stash of the TRIPLE that FVS has already applied by then (grincr.f:543).
    # (`fmmain_hook`, above, ran the rest of the non-fire FMMAIN pass: FMCBA, the reports, the annual fuel loop.)
    # gradd.f:96 MISTOE precedes gradd.f:118 FMMAIN: on a non-fire tripling cycle whose MISTOE runs post-TRIPLE
    # (mis_post) the PotFire sampler waits for the spread's draws and runs in that block on the tripled full-PROB
    # list (MEASURED FVSem_g16 196378260020004 2012 FMPTRH: RANNGET 2036729867 = jl's state after the spread, jl ran
    # at 431495394 before it ⇒ PTorch_Mod 0.13873 vs live 0.25494).
    pofl_late = seam_late && pofl_hook !== nothing
    # The deferred FFE annual loop (fuel_period: FMSNAG/FMCWD/FMCADD, fmmain.f:228) is part of the same gradd.f:118
    # FMMAIN, so on a mis_post cycle it too waits for MISTOE's spread draws and runs on the tripled full-PROB list:
    # FMSNAG's FMR6HTLS draws start from the main-stream state AFTER the spread (MEASURED FVSso_g16 374286168489998
    # SALVAGE cycle 1: live Y 0.61/0.76 = jl's stream 275 spread draws past the pre-TRIPLE seam where jl drew 0.920/0.025).
    # On a mis_post cycle the post-TRIPLE block runs it (fuel_late); any other non-fire tripling cycle runs it here on the
    # scratch tripled copy (core-resid-2 8986b2eb).
    pf_fire_cyc = _ffe_kill_due(s)          # (fixed before the burn; the burn itself retires the SIMFIRE)
    fuel_late = seam_late && fuel_period !== nothing
    pf = (carbon_hook !== nothing || fuel_period !== nothing || pofl_hook !== nothing) ?
         (st -> (pofl_hook === nothing || pofl_late || pofl_hook(st, _fire_due(st) ? nothing : stash);
                 carbon_hook === nothing || carbon_hook(st);
                 fuel_period === nothing || fuel_late ||
                     # FMMAIN's annual loop walks the TRIPLEd list (FMCADD over ITRN after grincr.f:543): a fire cycle is
                     # already tripled here; a non-fire (R6-deferred) tripling cycle runs it on the scratch tripled copy.
                     ((pf_fire_cyc || stash === nothing) ? ffe_fuel_update!(st, fuel_period; burnt = pf_fire_cyc) :
                      _pofl_with_fmmain_trees(() -> ffe_fuel_update!(st, fuel_period), st, stash)))) : nothing
    # FIRE cycle (FVS): MORTS on the originals → TRIPLE → fire on the tripled set → FMKILL MAX-combine.
    # mortality_and_fire! does that internally and returns its OMORT + `tripled` so we don't TRIPLE twice;
    # the NON-fire path keeps MORTS-then-TRIPLE here (VARMRT must see the un-tripled ITRN records).
    s.control.dm_mrt_defer = mis_post || ins
    # MISTOE post-TRIPLE seam (mis_post, below): FVS books the cycle's snags at FMKILL(2) (gradd.f → FMSADD(YEAR,4))
    # from the FINAL post-TRIPLE WK2 — AFTER MISMRT has MAX-combined the dwarf-mistletoe kill (mistoe.f:522). Booking
    # inside mortality! (pre-TRIPLE, pre-MISMRT) dropped every DM-killed tree from the snag pools (EM 196378260020004
    # cycle 1: LP snags 11.77 vs live 15.38 TPA — the 3.6 TPA MISMRT added). Defer the booking to that seam.
    # Every NON-fire tripling cycle books its snags the same way (#277): FMKILL(2) (fmkill.f:129-143) hands FMSADD each
    # TRIPLED record's WK2 (the per-original MORTS kill ·.60/.25/.15, after MISMRT/BRTREG/RDEND), in record order — not
    # the un-tripled kill inside MORTS. FMSADD's zero-initialized class means (fmsadd.f:334-340) round differently on
    # the three parts (MEASURED SN carbon_jenkins: a 12" record's DBHS 11.999999 from the whole kill, 12.0 from the parts).
    fire_cyc = _ffe_kill_due(s)
    cover_on && (s.cover.lfire = fire_cyc && !_next_fire_waits(s))                  # gradd.f:143-154
    # A non-fire, non-tripling cycle on an active WRD stand books the same way: FMKILL(2) (gradd.f:135) follows
    # RDTREG (gradd.f:131), whose RDEND (rd/rdend.f) raises WK2 by the RD kill — booking inside MORTS dropped every
    # RD-killed tree from the snag pools (MEASURED FVStt_up TT RRTYPE 3 + SNAGOUDB, 2021 deaths: 9.9497 snags/ac live
    # vs 9.1908 jl; RD_Sum Mort_TPA 0.996). Gated on rd_stand so a no-RD stand keeps its MORTS-time booking.
    post_book = !fire_cyc && (stash !== nothing || rd_stand || ins)
    # Fire cycle on a WRD stand: FMKILL(2) books SNGNEW = WK2−FIRKIL (fmkill.f:119-123) with RDEND's WK2, so the
    # booking waits for RDEND too (FIRKIL per record handed back in rd_fk).
    rd_fk = (fire_cyc && rd_stand) ? Float32[] : nothing
    # BRUST likewise: BRTREG (gradd.f:126) raises WK2 between FMKILL(1) and FMKILL(2), so its kills are booked there too.
    br_on = s.wpbr !== nothing && (s.wpbr::WpbrState).active
    if br_on
        fire_cyc ? (rd_fk = Float32[]) : (post_book = true)
    end
    rd_fp = rd_fire_post ? Float32[] : nothing
    rd_prob = old_tpa               # PROB at RDTREG, by record: TRIPLE's split of it in a cycle that triples
    rd_ba0 = s.plot.basal_area      # PLOT BA as DENSE left it at the cycle start; mortality_and_fire! re-DENSEs post-fire
    dbg_sec!(s, :morts)
    (_, tripled) = mortality_and_fire!(s; fint = fint, stash = stash, post_fire = pf, book_snags = !post_book,
                                           mis_fire = mis_defer && !mis_post, insects = ins, beetles = seam, full_prob_out = rd_fp, fkv_out = rd_fk)
    s.control.fatal && return nothing            # FMBURN's fatal (FMMAIN, gradd.f:118-120) ⇒ the cycle stops
    if rd_fire_post && tripled
        # gradd.f:131 RDTREG on the tripled list: RDTRIP the driver (triple.f), RDCNTL on the full pre-UPDATE PROB, then
        # RDEND folds the RD kill into WK2 (= MAX(MORTS, FIRKIL) [+ BRTREG], fmkill.f:86) and re-applies it; RDGROW below.
        rd_triple_driver!(s.root_disease, stash.nlive)
        n2 = t.n
        surv = Float32[t.tpa[c] for c in 1:n2]
        wk2f = Float32[t.mort_pa[c] for c in 1:n2]
        @inbounds for c in 1:n2; t.tpa[c] = rd_fp[c]; end
        # RDROOT's small-tree radius reads PLOT BA (rdroot.f:72); FVS has not re-DENSEd yet at gradd.f:131 (MEASURED
        # instrumented rdtreg.f DO 1001, TT ttfs cycle 1: BA 68.99 = the cycle-start BA, not jl's post-fire 49.85).
        ba_post = s.plot.basal_area; s.plot.basal_area = rd_ba0
        root_disease_treg!(s, fint)
        s.plot.basal_area = ba_post
        @inbounds for c in 1:n2; t.tpa[c] = surv[c]; end
        wk2r = Float32[t.tpa[c] == rd_fp[c] - wk2f[c] ? wk2f[c] : rd_fp[c] - t.tpa[c] for c in 1:n2]
        wk2e = rd_end_apply!(s.root_disease, s, rd_fp; wk2_in = wk2r)
        if wk2e !== nothing
            @inbounds for c in 1:n2
                m = t.tpa[c] == rd_fp[c] - wk2e[c] ? wk2e[c] : rd_fp[c] - t.tpa[c]
                t.mort_pa[c] = m
            end
        end
    end
    s.control.dm_mrt_defer = false
    if ins && !fire_cyc && stash === nothing     # untripled cycle: the insect kill goes into MORTS' WK2 (mort_killed) before RDEND
        wk2i = _morts_wk2(s, old_tpa, nlive)
        @inbounds for i in 1:nlive; t.tpa[i] = old_tpa[i]; end
        oc_pest_stage!(() -> insect_gradd!(s, wk2i, fint; beetles = seam), s, fint)
        seam_late && _tr_fmm_late(s, fint)
        fmm_late && (dbg_sec!(s, :fmmain); _oc_with_pre_dims(() -> fmmain_hook(s, nothing), s))
        pofl_late && pofl_hook(s, nothing)
        s.control.fatal && return nothing
        fuel_late && ffe_fuel_update!(s, fuel_period; burnt = pf_fire_cyc)
        kb = s.scratch.mort_killed
        length(kb) < nlive && resize!(kb, nlive)
        @inbounds for i in 1:nlive; kb[i] = wk2i[i]; t.tpa[i] = max(0f0, old_tpa[i] - wk2i[i]); end
    end
    # WRD rd/rdend.f: reconcile the RD infected-tree kill (RRKILL) with FVS's just-applied
    # MORTS WK2 (= old_tpa − t.tpa) and re-apply the RD-adjusted WK2 — FVS runs RDEND at
    # MORTS time (GRINCR MORTS → GRADD RDTREG/RDEND). Non-fire, non-tripled RD path only;
    # gated so a no-RD stand is byte-identical (root_disease === nothing ⇒ no-op).
    rd_wk2 = nothing
    if !tripled && !rd_post_triple && (s.root_disease !== nothing) && rd_linked(s.root_disease) &&
       s.root_disease.iroot != 0 && s.root_disease.driver !== nothing
        # RDEND reads WK2 itself: on a fire cycle FMKILL(1)'s MAX(MORTS, FIRKIL) (fmkill.f:86), which
        # mortality_and_fire! left in t.mort_pa — PROB−survivor rounds to the survivor's ULP.
        wk2_rd = fire_cyc ? Float32[t.mort_pa[c] for c in 1:t.n] : _morts_wk2(s, old_tpa, t.n)
        rd_wk2 = rd_end_apply!(s.root_disease, s, old_tpa; wk2_in = wk2_rd)   # RDEND (un-tripled path only; tripled RD runs post-triple below)
    end
    # WPBR wpbr/brtreg.f (BRTREG, gradd.f:126): after MORTS/MISTOE (and the DFB/DFTM
    # couplers), grow this cycle's blister-rust cankers and impose canker mortality —
    # a fully girdled bole canker sets WK2=PROB·0.99999 (t.tpa override), a top-kill
    # canker lowers ITRUNC/NORMHT and reduces the crown. Per-record canker state
    # persists across cycles in w.recs. Non-fire, non-tripled path only; inert
    # (byte-identical) unless a BRUST block is active with a host pine present.
    # On a TRIPLING cycle FVS's BRTREG (gradd.f:126) runs AFTER GRINCR's TRIPLE, on the tripled records at full
    # pre-UPDATE PROB (BRANN draws per tripled record) — see the post-triple blocks below (br_post).
    br_post = br_on && !tripled && stash !== nothing
    if !tripled && br_on && !br_post
        dbg_sec!(s, :brtreg)
        oc_pest_stage!(() -> wpbr_brtreg!(s, fint, old_tpa; ba = rd_ba0), s, fint)
    end
    # tripled MORTS WK2 per record (triple.f WEIGHT split of the per-original kill) — BRTREG's WK2 input
    _wk2_trip(wk2_u, nl) = (v = zeros(Float32, 3nl);
                            @inbounds(for i in 1:nl; v[i] = wk2_u[i] * 0.60f0; v[nl+2i-1] = wk2_u[i] * 0.25f0;
                                                     v[nl+2i] = wk2_u[i] * 0.15f0; end); v)
    g = s.plot.gross_space
    # Per-record period mortality WK2 (t.mort_pa): MORTS deaths AND the fire kill (the MAX per record). OMORT is formed
    # from it after VOLS (update_accmort_wk + pctile_total). Fire cycle: set inside mortality_and_fire! (tripled set).
    if !tripled
        # FVS_TreeList MortPA (dbstrls.f DP=WK2/GROSPC) and OMORT (Σ WK2·CFV) read MORTS's WK2 itself, not the
        # PROB−(PROB−WK2) difference, which rounds to the survivor's ULP (±10-20 ULP of WK2 on small kills).
        wk2_0 = _morts_wk2(s, old_tpa, nlive)
        # A fire cycle that did not TRIPLE: mortality_and_fire! already set mort_pa to FMKILL(1)'s
        # WK2 = MAX(MORTS, FIRKIL) (fmkill.f:86). Past the fire the PROB−survivor recovery above rounds FIRKIL (OC oct01
        # FFE stand 2008 MortPA 1.4498478 live vs 1.4498476), so keep that WK2 where nothing after FMKILL re-killed it.
        if fire_cyc && s.fire !== nothing && length(s.fire.firkil) >= nlive
            @inbounds for i in 1:nlive
                t.tpa[i] == max(0f0, old_tpa[i] - t.mort_pa[i]) && (wk2_0[i] = t.mort_pa[i])
            end
        end
        if rd_wk2 !== nothing                  # RDEND's WK2 where nothing after it re-killed the record
            @inbounds for i in 1:min(nlive, length(rd_wk2))
                t.tpa[i] == max(0f0, old_tpa[i] - rd_wk2[i]) && (wk2_0[i] = rd_wk2[i])
            end
        end
        br_on && @inbounds for i in 1:nlive
            wk2_0[i] == old_tpa[i] - t.tpa[i] && (wk2_0[i] = _brtreg_wk2(old_tpa[i], t.tpa[i]))
        end
        @inbounds for i in 1:nlive
            t.mort_pa[i] = wk2_0[i]            # per-record period mortality (FVS_TreeList MortPA), pre-TRIPLE
        end
        if mis_post && !rd_post_triple
            # ==== FVS-faithful MISTOE seam on a tripling cycle (gradd.f:96, after MORTS+TRIPLE, before UPDATE):
            # recover the MORTS kill (WK2), restore full PROB, TRIPLE (splitting PROB), run the spread and MISINF on
            # the tripled full-PROB records, then survivors = PROB − WK2·weight and MISMRT MAX-combines the DM kill.
            wk2_u = _morts_wk2(s, old_tpa, nlive)
            @inbounds for i in 1:nlive; t.tpa[i] = old_tpa[i]; end
            dbg_sec!(s, :triple)
            triple_records!(s, stash)
            n2 = t.n
            full_prob = Float32[t.tpa[i] for i in 1:n2]
            # PPE BMPPIN: BMSDIT (end of GRINCR) and BMKILL (before GRADD) see the tripled full-PROB records
            wk2s = ins ? _wk2_trip(wk2_u, nlive) : nothing
            spread = () -> (with_ffert_htg(() -> _dm_spread!(s; fint = fint), s, fint);   # mistoe.f spread (rann! over ITRN×3)
                            dm_misinf!(s))                 # mistoe.f:517 MISINF
            ins ? insect_gradd!(s, wk2s, fint; mistoe = spread, beetles = seam) : spread()
            seam_late && _tr_fmm_late(s, fint)
            fmm_late && (dbg_sec!(s, :fmmain); _oc_with_pre_dims(() -> fmmain_hook(s, nothing), s))  # gradd.f:118 FMMAIN pass after MISTOE, on the tripled full-PROB list
            pofl_late && pofl_hook(s, nothing)   # gradd.f:118 FMMAIN (FMPOFL) after MISTOE, FMPROB = full PROB
            s.control.fatal && return nothing                        # gradd.f:119-120
            fuel_late && ffe_fuel_update!(s, fuel_period; burnt = pf_fire_cyc)   # fmmain.f:228 annual loop (same FMMAIN), tripled full PROB
            if wk2s === nothing
            @inbounds for i in 1:nlive
                t.tpa[i]          = max(0f0, full_prob[i]          - wk2_u[i] * 0.60f0)   # update.f:73-75 (OC: WK2 may exceed PROB)
                t.tpa[nlive+2i-1] = max(0f0, full_prob[nlive+2i-1] - wk2_u[i] * 0.25f0)
                t.tpa[nlive+2i]   = max(0f0, full_prob[nlive+2i]   - wk2_u[i] * 0.15f0)
            end
            else
                @inbounds for c in 1:3nlive; t.tpa[c] = max(0f0, full_prob[c] - wk2s[c]); end
            end
            wk2t = wk2s === nothing ? _wk2_trip(wk2_u, nlive) : wk2s   # triple.f WK2·WEIGHT per record (+ BMKILL)
            ie_dm_mismrt_post!(s, full_prob, fint; wk2 = wk2t)   # mistoe.f:522 MISMRT → WK2=MAX(WK2,PROB·rate)
            br_post && wpbr_brtreg!(s, fint, full_prob; ba = rd_ba0, wk2_hint = ins ? copy(wk2t) : _wk2_trip(wk2_u, nlive))   # gradd.f:126 BRTREG
            @inbounds for c in 1:n2
                # MortPA/OMORT = WK2; a record BRTREG re-killed falls back to the survivor difference
                m = t.tpa[c] == max(0f0, full_prob[c] - wk2t[c]) ? wk2t[c] : _brtreg_wk2(full_prob[c], t.tpa[c])
                t.mort_pa[c] = m
            end
        elseif rd_post_triple
            # ==== FVS-faithful WRD seam: the whole RD chain on the TRIPLED, FULL pre-mortality PROB list ====
            # Mirror gradd.f: MORTS set WK2 (jl applied it eagerly → t.tpa are survivors); TRIPLE splits FULL
            # PROB and WK2 proportionally; RDTREG (RDCNTL RDINSD/RDMORT/RDSTP) runs on the tripled full-PROB
            # records; RDEND combines RRKILL into WK2; UPDATE subtracts WK2. Reconstruct here: recover the
            # MORTS kill, restore t.tpa→full PROB, triple, RDTRIP the driver, run RDCNTL on full PROB, then
            # re-apply the (proportionally-tripled) WK2 and let RDEND fold in the RD kill.
            wk2_u = _morts_wk2(s, old_tpa, nlive)                          # per-original MORTS kill (WK2)
            @inbounds for i in 1:nlive; t.tpa[i] = old_tpa[i]; end       # restore full pre-mort PROB
            dbg_sec!(s, :triple)
            triple_records!(s, stash)                                    # splits FULL PROB .60/.25/.15
            rd_triple_driver!(s.root_disease, stash.nlive)               # RDTRIP: split RD per-record arrays
            n2 = t.n
            full_prob = Float32[t.tpa[i] for i in 1:n2]                  # tripled pre-mort PROB (= RDTREG input)
            rd_prob = full_prob
            spread = mis_post ? (() -> (with_ffert_htg(() -> _dm_spread!(s; fint = fint), s, fint); dm_misinf!(s))) : nothing   # gradd.f:96 MISTOE precedes :131 RDTREG
            wk2i = ins ? insect_gradd!(s, _wk2_trip(wk2_u, nlive), fint; mistoe = spread, beetles = seam) : nothing
            ins || spread === nothing || spread()
            seam_late && _tr_fmm_late(s, fint)
            fmm_late && (dbg_sec!(s, :fmmain); _oc_with_pre_dims(() -> fmmain_hook(s, nothing), s))  # gradd.f:118 FMMAIN pass after MISTOE
            pofl_late && pofl_hook(s, nothing)                           # gradd.f:118 FMMAIN, before :131 RDTREG
            s.control.fatal && return nothing                        # gradd.f:119-120
            fuel_late && ffe_fuel_update!(s, fuel_period; burnt = pf_fire_cyc)                # fmmain.f:228 annual loop (same FMMAIN)
            root_disease_treg!(s, fint)                                  # RDCNTL RDINSD/RDMORT/RDSTP on full PROB
            @inbounds for i in 1:nlive                                   # survivors = PROB − WK2 (triple.f WEIGHT split)
                t.tpa[i]          = max(0f0, full_prob[i]          - wk2_u[i] * 0.60f0)   # update.f:73-75 (OC: WK2 may exceed PROB)
                t.tpa[nlive+2i-1] = max(0f0, full_prob[nlive+2i-1] - wk2_u[i] * 0.25f0)
                t.tpa[nlive+2i]   = max(0f0, full_prob[nlive+2i]   - wk2_u[i] * 0.15f0)
            end
            wk2t = ins ? wk2i : _wk2_trip(wk2_u, nlive)
            ins && @inbounds(for c in 1:n2; t.tpa[c] = max(0f0, full_prob[c] - wk2t[c]); end)
            mis_post && ie_dm_mismrt_post!(s, full_prob, fint; wk2 = wk2t)   # MISMRT into WK2 before RDEND
            br_post && wpbr_brtreg!(s, fint, full_prob; ba = rd_ba0, wk2_hint = ins ? copy(wk2t) : _wk2_trip(wk2_u, nlive))   # gradd.f:126 BRTREG (before RDTREG's RDEND)
            # RDEND reads WK2 itself: TRIPLE's WK2·WEIGHT, or MISMRT/BRTREG's raised kill where they re-killed the record
            wk2r = Float32[t.tpa[c] == max(0f0, full_prob[c] - wk2t[c]) ? wk2t[c] : full_prob[c] - t.tpa[c] for c in 1:n2]
            wk2e = rd_end_apply!(s.root_disease, s, full_prob; wk2_in = wk2r)   # RDEND: fold RRKILL into WK2, re-apply
            wk2e === nothing || (wk2t = wk2e)                            # OMORT/MortPA read RDEND's WK2
            @inbounds for c in 1:n2                                      # OMORT + MortPA from the final tripled kill
                # WK2 where BRTREG/RDEND left the record's kill untouched; else the survivor difference
                m = t.tpa[c] == max(0f0, full_prob[c] - wk2t[c]) ? wk2t[c] : _brtreg_wk2(full_prob[c], t.tpa[c])
                t.mort_pa[c] = m
            end
        elseif stash !== nothing
            # gradd.f order: MORTS sets WK2 (jl applied it eagerly), TRIPLE splits PROB and WK2 SEPARATELY
            # (triple.f:30-32,75-76 PROB·w, WK2·w), UPDATE then subtracts ⇒ survivor = PROB·w − WK2·w. Splitting the
            # already-reduced TPA, (PROB−WK2)·w, rounds differently (1 ULP on ~40% of records — MEASURED vs live DENSE
            # PROB bits, bare-PLANT IE stand cycle 2). WK2 = the applied MORTS kill (scratch buffer) when it matches the
            # observed reduction, else recovered from old−new TPA.
            wk2_u = _morts_wk2(s, old_tpa, nlive)
            @inbounds for i in 1:nlive; t.tpa[i] = old_tpa[i]; end
            dbg_sec!(s, :triple)
            triple_records!(s, stash)          # TRIPLE splits the FULL pre-mortality PROB
            full_prob_p = br_post ? Float32[t.tpa[i] for i in 1:t.n] : Float32[]
            wk2i = nothing
            if ins                             # the kill of the insect models raises WK2 before UPDATE
                full = Float32[t.tpa[i] for i in 1:3nlive]
                wk2t = _wk2_trip(wk2_u, nlive)
                wk2i = insect_gradd!(s, wk2t, fint; beetles = seam)
                seam_late && _tr_fmm_late(s, fint)
                fmm_late && (dbg_sec!(s, :fmmain); _oc_with_pre_dims(() -> fmmain_hook(s, nothing), s))
                pofl_late && pofl_hook(s, nothing)
                s.control.fatal && return nothing
                fuel_late && ffe_fuel_update!(s, fuel_period; burnt = pf_fire_cyc)
                @inbounds for c in 1:3nlive
                    t.tpa[c] = max(0f0, full[c] - wk2t[c]); t.mort_pa[c] = wk2t[c]
                end
            else
            @inbounds for i in 1:nlive
                t.tpa[i]          = max(0f0, t.tpa[i]          - wk2_u[i] * 0.60f0)
                t.tpa[nlive+2i-1] = max(0f0, t.tpa[nlive+2i-1] - wk2_u[i] * 0.25f0)
                t.tpa[nlive+2i]   = max(0f0, t.tpa[nlive+2i]   - wk2_u[i] * 0.15f0)
                t.mort_pa[i] = wk2_u[i] * 0.60f0; t.mort_pa[nlive+2i-1] = wk2_u[i] * 0.25f0; t.mort_pa[nlive+2i] = wk2_u[i] * 0.15f0
            end
            end
            if (s.root_disease !== nothing) && rd_linked(s.root_disease) &&
               s.root_disease.iroot != 0 && s.root_disease.driver !== nothing
                rd_triple_driver!(s.root_disease, stash.nlive)
            end
            if br_post                         # gradd.f:126 BRTREG on the tripled full-PROB records
                surv = Float32[t.tpa[i] for i in 1:t.n]
                dbg_sec!(s, :brtreg)
                wpbr_brtreg!(s, fint, full_prob_p; ba = rd_ba0, wk2_hint = wk2i === nothing ? _wk2_trip(wk2_u, nlive) : copy(wk2i))
                @inbounds for c in 1:t.n       # a BR canker kill (WK2=PROB·0.99999) adds to OMORT/MortPA
                    d = surv[c] - t.tpa[c]
                    d != 0f0 && (t.mort_pa[c] = _brtreg_wk2(full_prob_p[c], t.tpa[c]))
                end
            end
        else
            dbg_sec!(s, :triple)
            triple_records!(s, stash)          # TRIPLE after mortality (splits surviving TPA)
            # RD driver must be tripled in lockstep (rd/triple.f RDTRIP): FVS RDGROW runs on the
            # already-tripled list, so the RD per-record arrays are split .60/.25/.15 to match.
            if stash !== nothing && (s.root_disease !== nothing) && rd_linked(s.root_disease) &&
               s.root_disease.iroot != 0 && s.root_disease.driver !== nothing
                rd_triple_driver!(s.root_disease, stash.nlive)
            end
        end
    end
    # FMOLDC (fmmain.f:268) closes a non-fire cycle's FMMAIN on its list: TRIPLEd, heights and ICR not yet UPDATEd, before
    # ESTAB books this cycle's regeneration (a fire cycle ran it after FMBURN, inside mortality_and_fire!).
    # BRTREG's crown cuts (BRCRED, gradd.f:126) come after FMMAIN (:118): FMOLDC takes the crown before them.
    fire_cyc || _oc_with_pre_dims(() -> ffe_fmoldc!(s; fmicr = br_on ? (s.wpbr::WpbrState).icr0 : nothing), s)   # OC: OLDHT/OLDCRL are the PRE-growth HT/ICR (FMMAIN precedes UPDATE)
    # FMKILL(1) on a cycle without a fire: FMICR = ICR (fmmain.f:111), so a crown TMCOUP or BWECUP left negative (a top-killed tree)
    # is below 1 and comes back as ICR = -1 (fmkill.f:92-94).
    if !fire_cyc && s.fire !== nothing && s.fire.active
        @inbounds for i in 1:t.n; t.crown_pct[i] < 0 && (t.crown_pct[i] = Int32(-1)); end
    end
    # FMMAIN's FMPROB(I)=PROB(I) (fmmain.f:109-113) on a non-fire cycle: the pre-mortality PROB, split by TRIPLE (triple.f:67/130
    # PROB·.25/.15, PROB·.60) when the cycle triples — the weight of an ESCPRS compression's FFE merge (FMCMPR) later this cycle.
    fire_cyc || _ffe_fmmain_fmprob!(s, old_tpa, nlive, stash !== nothing)
    if !insect_dg_done!(s)                 # (TMCOUP and BWECUP need both done, so those cycles ran them there)
    dbg_sec!(s, :ffert)
    fertilizer_growth!(s; fint = fint, prob = old_tpa)     # FFERT fertilizer DG/HTG boost (grincr.f:564, after TRIPLE)
    dbg_sec!(s, :gradd)
    gradd_dg_scale!(s, fint)   # gradd.f:79-90 DG → FINT basis (after GRINCR, before MISTOE)
    end
    # WRD rd/rdgrow.f (+ tail rd/rdinoc.f decay): reduce the per-record DG/HTG by the infected-
    # root proportion, on the PRE-DBH-update increments (FVS RDGROW runs in RDTREG before UPDATE,
    # after RDEND). Non-tripled RD path only; no-RD stand is byte-identical (no-op).
    if (!tripled || rd_fire_post) && (s.root_disease !== nothing) && rd_linked(s.root_disease) &&
       s.root_disease.iroot != 0 && s.root_disease.driver !== nothing
        # rdtreg.f:213 IF (RRTINV) CALL RDRDEL — between RDEND and RDGROW: records left with no RD state are deleted
        rd_fire_post && tripled && (rd_prob = rd_fp)
        if rd_rdel!(s.root_disease, s, rd_prob) > 0        # UPDATE goes on with the records that are left and RDRDEL's new DBH sort; its DIST set TRM = 1 after TRIPLE
            nlive = t.n; old_tpa = resize!(rd_prob, nlive); ind_key = Float32[]; _cratet_ind0 = nothing
        end
        rd_grow_apply!(s.root_disease, s, fint)
    end
    dbg_any(s) && rd_extension_linked(s.variant) && _tr_rdtreg(s, false)
    # FMKILL(2) (fmkill.f:135-143): the non-fire tripling cycle's snags from the final post-TRIPLE WK2 per record — the
    # WK2 array itself (t.mort_pa), not PROB−survivor, which rounds to the survivor's ULP (FMSADD's density-weighted
    # HTDEAD then drifts: akffe YC 8.4"×5' ⇒ 4.9999995 live).
    # Behind RDRDEL (RDTREG comes before FMKILL(2)): the kill of a record deleted there makes no snag.
    post_book && book_mortality_snags!(s, Float32[t.mort_pa[c] for c in 1:t.n], t.n, fint)
    # fmkill.f:119-123: SNGNEW = WK2 − FIRKIL where FIRKIL < WK2, WK2 after RDEND. RDRDEL has already deleted records: TREMOV moves WK2 with
    # its record, FMTDEL does not move FIRKIL, so a record that filled a gap is compared with the fire kill of the deleted one.
    if rd_fk !== nothing
        nb = min(t.n, length(rd_fk))
        bas = Float32[t.mort_pa[c] > rd_fk[c] ? t.mort_pa[c] - rd_fk[c] : 0f0 for c in 1:nb]
        book_mortality_snags!(s, bas, nb, fint; firkil = rd_fk)
    end
    # MISTOE post-triple seam. FVS runs MISTOE at gradd.f:96 — in GRADD, AFTER GRINCR's MORTS+TRIPLE — so on a
    # TRIPLING cycle the spread draws its per-host-tree rann! on the ALREADY-TRIPLED record list (ITRN×3). jl
    # ran ie_mistoe! before TRIPLE (the pre-mortality seam above), so on a tripling cycle it drew only 1/3 of
    # FVS's mistletoe draws — measured stand 1143092700290487 (2 DMR-6 western-larch trees): jl drew 2 vs the
    # oracle's 6 at cyc0, 6 vs 18 at cyc1 — desyncing the SHARED main rann! stream for every downstream
    # DGSCOR/REGENT draw (the #206 straddle). `mis_defer` (set at the pre-mortality seam) deferred the spread on
    # a tripling cycle. On a NON-fire tripling cycle (mis_post) the whole MISTOE call — spread, MISINF and MISMRT —
    # already ran in the post-triple mortality block above (MISMRT is called INSIDE MISTOE at mistoe.f:522, so it
    # reads the POST-spread DMR). Only a FIRE tripling cycle still runs the spread here. The DM growth-loss
    # (start-of-cycle DMR, applied at diameter_growth!) is unchanged. Non-tripling cycles keep the pre-mortality
    # seam (MORTS/TRIPLE draw no rann! ⇒ identical RNG position) — byte-identical there.
    # (A fire tripling cycle runs it inside mortality_and_fire!, ahead of the burn — `mis_fire`.)
    dbg_sec!(s, :htgstp)
    ev_opeval!(s, :gradd)                  # PARMS HTGSTOP/TOPKILL/CRNMULT/FIXCW: their OPGETs in GRADD (after FMMAIN)
    apply_defect_changes!(s)               # MCDEFECT/BFDEFECT: VOLKEY, in UPDATE's VOLS
    htgstp!(s; fint = fint)                # HTGSTOP/TOPKILL top damage (gradd.f:158, before UPDATE)
    # SVMORT(0,WK2,IY(ICYC)) (gradd.f:164, after HTGSTP, before UPDATE): this cycle's mortality → SVS snags, on the
    # pre-UPDATE dims. PROB there is the pre-mortality PROB; jl's t.tpa already holds the survivors.
    # OC grew its records inline (organon_apply_growth!): SVSNAD sizes the snags on the cycle-start DBH/HT/ICR as FVS does.
    dbg_sec!(s, :svmort)
    (s.svs isa SVSState || dbg_any(s)) && _oc_with_pre_dims(() -> svs_svmort!(s, 0, t.mort_pa, current_cycle_year(s); prob = _svmort_prob(t, old_tpa, stash !== nothing)), s)
    return GrowCycle(fint, nlive, old_tpa, ind_key, _cratet_ind0, tripled, rd_fire_post, cover_on, es_at_avh, es_at_ba, es_at_relden,
                     crown_sdi, 0f0, 0f0)
end

"GRADD between stop points 5 and 6: UPDATE with its VOLS, and the ages."
function grow_update!(s::StandState, gc::GrowCycle)
    (; fint, nlive, old_tpa, ind_key) = gc
    _cratet_ind0 = gc.cratet_ind0; t = s.trees
    # Per-record cycle-start CFV (tripled records inherit the originals' cycle-0 vol).
    n = t.n
    old_cfv2 = Float32[t.cuft_vol[i] for i in 1:n]
    # UPDATE's IND: OACC(7)/OMORT(7) (the .sum accretion/mortality) are PCTILE totals summed in this DBH order
    # (update.f:93, vols.f PCTILE). DBHDIST 1-2 also need the start-of-cycle DBH, only when an expression reads DBHDIST.
    ev_dd = :DBHDIST in s.control.ev_x.uses || _mrep(s) !== nothing
    dbg_sec!(s, :update)
    mr_triple!(s, n == 3nlive && nlive > 0)
    dbg_any(s) && dbg_update!(s, update_accmort_wk(s, old_cfv2, old_tpa, fint, true)[2])
    upd_ind = _ev_update_ind(s, nlive, n; ind0 = _cratet_ind0, key = ind_key)
    # (OC grew DBH in EXECUTE already; UPDATE and ORGVOLS still see the cycle-start DBH)
    ev_dbh0 = ev_dd ? _oc_with_pre_dims(() -> Float32[t.dbh[i] for i in 1:n], s) : Float32[]
    sd = s.coef.species
    bark_a = s.calib.bark_a; bark_b = s.calib.bark_b
    _cr_up = s.variant isa CentralRockies; _cr_up_imod = _cr_up ? Int(s.plot.model_type) : 0
    _tt_up = s.variant isa Teton   # TT bark = tt_bratio (PP sp10 IMAP=4 power model)
    _bm_up = s.variant isa BlueMountains   # BM bark = bm_bratio (POWER model, per-species groups)
    _wc_up = s.variant isa WestCascades   # WC bark = wc_bratio (POWER a·Dᵇ for bark_imap=1; linear cannot express it)
    _pn_up = s.variant isa PacificNorthwest   # PN bark = wc_bratio (POWER, all imap=1) — same as WC
    _ec_up = s.variant isa EastCascades   # EC bark = wc_bratio (per-species bark_imap POWER/linear)
    _op_up = s.variant isa Olympic        # OP bark = op_bratio (op/bratio.f 3-path); the DDS→DG conversion used it,
                                          # so the DBH += DG/bark apply MUST use the same bark (else the round-trip breaks)
    _ak_up = s.variant isa SoutheastAlaska # AK bark = ak_bratio (3-type: power/linear/power)
    _ut_up = s.variant isa Utah    # UT ages ABIRTH (gradd.f:205); CR-surrogate (17:19,22) htgf reads it
    _ie_up = s.variant isa InlandEmpire   # IE ages ABIRTH (gradd.f:205) — needed by Climate-FVS BIRTHYR; IE reads
                                          # birth_age nowhere else ⇒ inert for climate-off IE runs (bit-exact).
    _on_up = s.variant isa Ontario        # ON update.f: HT updated before the DBH bark (see below)
    _oc_done = s.variant isa OregonCoast && oc_inline(s)
    _em_up = s.variant isa EasternMontana # EM ages ABIRTH (gradd.f:205, ALL trees): aspen/PB (12,17) regent reads
                                          # it (HITE1/HITE2); em/dgf.f computes AGERNG but never uses it.
    @inbounds for i in 1:n
        _tt_up && (t.ht_growth[i] = tt_pp_height_floor!(s, i, t.ht_growth[i], 1f0, false))
        # DG is the INSIDE-bark increment; outside-bark DBH grows by DG/bark, with
        # bark evaluated at the pre-growth DBH (update.f:115 / update.jl:75). CR uses the GENGYM
        # BRATIO (cr/bratio.f = cr_bratio): its bark_a/bark_b are 0, so bark_ratio would floor to 0.80
        # and over-apply DG/bark (~0.89→0.80 ⇒ ~11% too much outside-bark DBH per cycle).
        # ON: canada/on/update.f DO 90 adds HTG to HT for every record BEFORE DO 110 `DBH=DBH+DG/BRATIO(IS,DBH,HT)`,
        # so ON's metric H/D bark (bratio.f: maple group/black spruce/cedar) reads the END-of-cycle height (vols.f:131
        # likewise). HT is ignored by every other variant's BRATIO, so the pre-growth height stays for them.
        bark = variant_bratio(s, t.species[i], t.dbh[i],
                              _on_up ? t.height[i] + t.ht_growth[i] : t.height[i])   # update.f:115 — the SAME BRATIO as dgdriv's DDS→DG
        # OC stashes its own oc_bratio(D_start) in the ORGANON hook (this generic bark_ratio floors to
        # 0.80 for OC's unset bark_a/bark_b → wrong CFTOPK/BFTOPK truncation on broken-top trees).
        _oc_done || (t.vol_bark[i] = bark)   # stash BRATIO(D_start) for CFTOPK/BFTOPK (vols.f:150)
        (s.variant isa Kootenai || s.variant isa InlandEmpire || s.variant isa Teton ||
         s.variant isa CentralIdaho || s.variant isa EasternMontana) &&
            (t.dg_prev[i] = t.diam_growth[i])   # KT/IE/TT/CI/EM mortality WK1 (this cycle's applied DG → next cycle's
                                                # vigor). dgdriv.f:161 WK1(I)=DG(I). CI/EM were OMITTED ⇒ their
                                                # mortality read WK1=0 forever ⇒ wrong vigor G ⇒ mis-calibrated
                                                # mortality on mature real-FIA stands (the multi-cycle blow-up).
        # OC applied DBH/HT/NORMHT inline in organon_apply_growth! (ORGANON does growth+mort+crown in one
        # EXECUTE) and KEEPS diam_growth/ht_growth for the FVS_TreeList DG/HtG report — so this shared
        # apply-loop must SKIP OC (else it double-applies). Provably .sum-inert: OC previously zeroed
        # diam_growth/ht_growth so these lines already added 0 (the norm_ht trunc(N+0.5)=N was a no-op).
        # (A cycle that triples applies nothing inline, so OC takes this loop then.)
        _oc_done && continue   # (OC's ABIRTH is aged with the others after VOLS, gradd.f:205)
        _dstart = t.dbh[i]
        t.dbh[i]    += t.diam_growth[i] / bark
        t.height[i] += t.ht_growth[i]
        # Broken-top trees: the full (NORMHT) height grows by the same increment as the standing
        # height. MATCH FVS update.f:67 op order EXACTLY — `INT(REAL(NORMHT)+(HTG*100.+.5))`: the
        # (HTG*100+0.5) is grouped and evaluated in Float32 FIRST, then added to NORMHT. The old
        # `(norm_ht + htg*100) + 0.5` grouping is non-associatively different in Float32 and accretes
        # a ~0.05-ft NORMHT error over cycles for topkill trees (the broken-top cuft ±1 residual).
        t.norm_ht[i] > 0 &&
            (t.norm_ht[i] = trunc(Int32, Float32(t.norm_ht[i]) + (t.ht_growth[i] * 100f0 + 0.5f0)))
        # canada/on/vols.f:127-131: a top-killed record's VOLS BARK is BRATIO(ISPC, D_start, NORMHT/100) — ON's H/D bark
        # reads the height — with the NORMHT update.f:66-67 just made.
        if _on_up && t.trunc[i] > 0 && t.height[i] >= 4.5f0
            t.vol_bark[i] = on_bratio(Int(t.species[i]), _dstart, Float32(t.norm_ht[i]) / 100f0)
            s.scratch.vol_dstart[i] = _dstart
        end
    end
    compute_volumes!(s)                     # end-of-period volumes
    _on_up && fill!(view(s.scratch.vol_dstart, 1:n), 0f0)
    # gradd.f:205 `ABIRTH(I)=ABIRTH(I)+FINT` — AFTER UPDATE and its VOLS (above), so an age-dependent volume (ON's
    # Mowraski NMV) uses the pre-increment age this cycle.
    @inbounds(for i in 1:n; t.birth_age[i] += fint; end)
    # OACC(7)/OMORT(7): PCTILE totals of the per-record WK5 = (TCF−CFV)·P/FINT (vols.f:279-283; 0 when the volume shrank,
    # and OC/OP ORGVOLS leaves WK5 = 0, organon/vols.f:121) and WK6 = MIN(WK2,PROB)·CFV/FINT (update.f:72-75), summed in
    # UPDATE's IND order — each record divided by FINT first. Σ(record order)/FINT rounds differently once the total is
    # large: 2999 trees on one BAF-40 point accrete 18255.5 ⇒ live 18256, the record-order sum 18255.
    wk5, wk6 = update_accmort_wk(s, old_cfv2, old_tpa, fint, _lorgvols(s))
    dbg_vols!(s, wk5)
    acc_tot = pctile_total(n, upd_ind, wk5)
    mort_tot = pctile_total(n, upd_ind, wk6)
    ev_dd && ev_accmort_dists!(s, upd_ind, ev_dbh0, wk5, wk6)
    mr_accmort_comp!(s, wk5, wk6); mr_vols_comp!(s)
    gc.acc_tot = acc_tot; gc.mort_tot = mort_tot
    _grow_dense!(s, gc.cover_on)
    return
end

"DENSE and CVBROW (gradd.f:192-200), ahead of stop point 6."
function _grow_dense!(s::StandState, cover_on::Bool)
    dbg_sec!(s, :dense); dbg_any(s) && dbg_dense!(s, _ev_dbh_order(s))
    dbg_sec!(s, :cvbrow)
    cover_on && dbg_line!(s, :cvbrow, "(' CALLING CVBROW, CYCLE=',I2)", dbg_icyc(s))
    cover_on && dbg_line!(s, :cvcnop, "(' CALLING CVCNOP, CYCLE=',I3)", dbg_icyc(s))
    cover_on && dbg_any(s) && tr_slot!(s, :cvcnop)
    cover_on && cover_cvbrow!(s.cover, s, stand_ba(s), stand_ccf(s))
    return
end

"GRADD after stop point 6: establishment, DENSE, CROWN, and the bookkeeping that ends the cycle."
function grow_establish!(s::StandState, gc::GrowCycle)
    (; fint, tripled, rd_fire_post, cover_on, crown_sdi, acc_tot, mort_tot) = gc
    es_at_avh = gc.at_avh; es_at_ba = gc.at_ba; es_at_relden = gc.at_relden; g = s.plot.gross_space
    # GRADD order (gradd.f): UPDATE → DENSE → ESNUTR → DENSE → CROWN → VOLS. Establish
    # scheduled regen AFTER growth+mortality (fresh, full TPA this period) but BEFORE
    # CROWN, so the new trees' crown ratio (ICR) is computed this cycle (not carried
    # bogus into next cycle's DGF/mortality).
    rd_commit_itype!(s)                                    # the WRD carryover's ITYPE = 3 (rd/rdcntl.f:404)
    # esnutr.f:59 CALL ESADDT(1) is the FIRST thing ESNUTR does — before the sprout logic (:121) and before every
    # OPFIND 430/431 (:63/:163/:218/:320/:348 NPNATS) and the ESTAB tally (:401). The ADDTREES bridge must therefore
    # schedule its .es2 PLANT/NATURAL here, so the AUTOES tally (ie_autoes_establish!, NPNATS rule 6 + the NBEST
    # plant pool) sees them exactly like a keyword PLANT, and the .es1 summary excludes this cycle's sprouts.
    # (establish!'s own call is then a no-op: each 432 carries a `fired` guard.)
    (isempty(s.estab.addtrees) && !dbg_any(s)) || addtrees_bridge!(s, Int32(current_cycle_year(s)), round(Int, fint))
    n_es0 = Int(s.trees.n)
    # IE REGENT(LESTB) height growth reads RDNEXT/BANEXT = RELDEN/BA of the gradd.f:192 DENSE (regent.f:288-295 with
    # NTYR=5 ⇒ RDNEXT(1)=RELDEN): post-growth, BEFORE ESNUTR adds sprouts/AUTOES/PLANT (post-regen DENSE is :244).
    # establish! recomputes density WITH the new cohort, so snapshot it here (same pattern as BM below).
    es_ie_relden_pre, es_ie_ba_pre = s.variant isa InlandEmpire ? (stand_ccf(s), stand_ba(s)) : (-1f0, -1f0)
    # WC: gradd.f:192 DENSE (post-UPDATE, pre-ESNUTR). ESTAB's ESSUBH reads AVH from it and ESGENT (called inside
    # ESTAB, before gradd.f:244's DENSE) reads its PCCF/PTBAA/AVH — the post-growth PRE-regen values.
    es_wc_ptba = Float32[]; es_wc_pccf = Float32[]; es_wc_avh = 0f0   # set below for WC/PN/CI only
    es_wc_relden = -1f0; es_wc_ba = -1f0
    if s.variant isa WestCascades || s.variant isa PacificNorthwest ||   # PN compiles the same gradd/estab/esgent
       s.variant isa CentralIdaho                                        # CI REGENT(LESTB) reads the same DENSE (ci/regent.f)
        compute_density!(s)
        es_wc_ptba = copy(s.density.point_ba); es_wc_pccf = ppe_pccf!(s, copy(s.density.point_ccf))
        es_wc_avh = s.plot.avg_height; es_wc_relden = s.plot.relative_density; es_wc_ba = s.plot.basal_area
    end
    # TT/UT REGENT(LESTB) likewise reads GRADD's post-growth, PRE-regen DENSE: RELDEN/BA/AVH and the per-point PCCF
    # (tt/regent.f:160-180,274-330; ut/regent.f:162-171,233). establish! re-DENSEs with the seedlings and jl's
    # density.point_ccf is still the start-of-cycle one here, so recompute the point CCF over the current records.
    es_tu_relden_pre, es_tu_ba_pre, es_tu_avh_pre, es_tu_pccf_pre = (s.variant isa Teton || s.variant isa Utah ||
                                                                      s.variant isa CentralRockies || s.variant isa Klamath) ?
        (stand_ccf(s), stand_ba(s), stand_top_height(s), ppe_pccf!(s, _fresh_point_ccf(s))) : (-1f0, -1f0, -1f0, Float32[])
    # EM likewise: em/esgent.f → REGENT(LESTB) runs inside ESTAB, before gradd.f:244's post-regen DENSE, so its RELDEN/
    # BA (RDNEXT/BANEXT, PPCCF) and the per-point PCCF (TPCCF for SMHTGF/SMDGF, the seedling crown dub) are the
    # gradd.f:192 DENSE's — post-growth, PRE-ESNUTR. jl's AUTOES booking re-DENSEs with the new cohort first
    # (MEASURED FVSem_g16 196378260020004 @2031: live RELDEN 109.1242 / point-1 PCCF 88.5849 vs jl post-regen
    # 109.1673 / 88.6849 ⇒ every birth-cycle HTGRR ~2e-4 low).
    es_em_relden_pre, es_em_ba_pre, es_em_pccf_pre = s.variant isa EasternMontana ?
        (stand_ccf(s), stand_ba(s), ppe_pccf!(s, _fresh_point_ccf(s))) : (-1f0, -1f0, Float32[])
    # The shared ESGENT→REGENT(LESTB) crown (establish! phase 2, regent.f:178 CR=0.89722−0.0000461·PCCF) reads the
    # gradd.f:192 DENSE PCCF — post-UPDATE, before ESNUTR adds sprouts or regen (no DENSE between ESUCKR and ESTAB).
    # jl's density.point_ccf was still the start-of-cycle one (MEASURED FVSsn_g16 161035853010854 PLANT cycle 2:
    # PCCF 105.02 live vs 78.60 ⇒ planted crowns 87/86 vs 88/87).
    # In CS, LS and NE an empty species slot below every real species has no crown width equation in this DENSE (the growth routines ran
    # since the last CWCALC), so its trees add nothing to PCCF (measured: FVScs_up, two PLANT dates, case keys~cs_slot_bare).
    cwr = s.control.cw_regen; s.control.cw_regen = true
    es_pccf_pre = ppe_pccf!(s, _fresh_point_ccf(s))
    s.control.cw_regen = cwr
    # estb/esprep.f (estab.f:370 default site-prep proportions) reads /PLOT/ BA — the gradd.f:192 DENSE's, before ESNUTR's
    # ESUCKR adds this cycle's stump/root sprouts (esnutr.f:132; no DENSE until gradd.f:244). MEASURED FVSem_up THINDBH
    # 1990 clearcut: ESPREP BA 0.0 while jl summed the fresh aspen sprouts (9.54) ⇒ PNONE/PMECH/PBURN .631/.249/.120 vs
    # live .467/.286/.247 ⇒ point 1's 5th plot IPREP 1 instead of 2 ⇒ its ADV/SUBS draw, height and WK4.
    es_gradd_ba = (s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai ||
                   s.variant isa CentralIdaho) ? _estb_dense_ba(s) : 0f0
    # SO/WS/CA/NC (strp esgent): REGENT(LESTB) reads that same gradd.f:192 DENSE for RELDEN/BA/AVH too (post-growth,
    # before ESUCKR's sprouts and the new regen — ESGENT runs inside ESTAB, before gradd.f:244's post-regen DENSE).
    _strp_esg = s.variant isa SouthCentralOregon || s.variant isa WestSierra || s.variant isa CentralCalifornia ||
                s.variant isa Klamath || s.variant isa Kootenai ||   # KT: kt_esgent! (estb/esgent.f → kt/regent.f)
                s.variant isa Ontario ||                             # ON: strp esgent → canada/on/regent.f LESTB
                s.variant isa BritishColumbia                        # BC: bc_esgent! (strp/esgent.f → canada/bc/regent.f)
    es_st_relden_pre, es_st_ba_pre, es_st_avh_pre = _strp_esg ? (stand_ccf(s), stand_ba(s), stand_top_height(s)) :
                                                    (0f0, 0f0, 0f0)
    # AK ESTAB reads BAAA/PTPAA/PRDA of the gradd.f:192 DENSE — they do not hold ESUCKR's sprouts (FVSak_g16 10709344010497
    # simfire: DENSE ITRN 396 / PTPAA 200.54 vs 432 / 210.06 at ESTAB entry; ESTOCK XTPA 200.54).
    if s.variant isa SoutheastAlaska
        ak_st = _ak_es_state(s); ak_st.dense_n = s.trees.n
        ak_st.dense_ind1 = Int32.(_ind1_order(s))
    end
    # NE/CS/LS/OC/OP REGENT(LESTB) (establish! phase 2) reads BA/AVH/RMSQD of that gradd.f:192 DENSE too — taken before
    # ESUCKR's sprouts join the list (no DENSE between ESUCKR and ESTAB). MEASURED FVSne_up 259381087489998 THINBTA 30 +
    # PLANT RM in cycle 2: the post-thin overstory is < 40 TPA, so counting the sprouts lowered AVHT40 ⇒ RELHT up ⇒
    # planted RM 2033 AverageHt 19.13 vs live 18.94.
    es_ov = (s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates ||
             s.variant isa OregonCoast || s.variant isa Olympic || s.variant isa WestCascades || s.variant isa PacificNorthwest) ?   # WC/PN: ESSUBH's AVH
            (ba = stand_ba(s), avh = stand_top_height(s), qmd = stand_qmd(s)) : nothing
    # Climate-FVS AutoEstb (clauestb.f) runs BEFORE ESNUTR (gradd.f:223 < :229), so without this cycle's sprouts: schedule NATURAL regen off the
    # current (post-growth) density + species viability, for a year WITHIN this cycle (IY(ICYC+1)-1) so the
    # establish! immediately below picks it up SAME cycle. Inert unless a CLIMATE block parsed AutoEstb.
    # FVS_Climate rows are written INSIDE CLAUESTB (clauestb.f:196-216) — post-growth/mortality/aging, pre-ESTAB — so
    # snapshot them here (the summary writer emits this snapshot; building the row after grow_cycle! counted this
    # cycle's regen and the post-aging ABIRTH).
    s.climate === nothing || clim_acts!(s, 2803)    # a bare stand never reached the growth driver's or mortality's own look
    (s.climate !== nothing && s.climate.active) && clim_acts!(s, 2801)
    (dbg_any(s) && !dbg(s, "CLAUESTB") && s.climate !== nothing && s.climate.active) && (k0 = dbg_sec!(s, :clauestb); dbg_sdical!(s, 0); dbg_sec!(s, k0))      # clauestb.f:53
    (s.climate !== nothing && s.climate.active) &&
        (tr_sec(() -> _tr_clauestb(s, Int(s.control.cycle) + 1, fint), s, :clauestb);
         s.climate.pending_report = tr_quiet(() -> climate_report(s; report_year = Int(current_cycle_year(s)), fint = fint), s);
         mr_climate!(s, Int(current_cycle_year(s)), s.climate.pending_report))      # here, ahead of ECCALC: the reports are printed in the order of their first rows (gradd.f:223, :239)
    # clauestb.f:53 CALL SDICAL(0,XMAX) runs for EVERY Climate-FVS cycle (only LCLIMATE gates it), so the common BAMAX
    # the cycle-end CROWN reads (ci/crown.f:219, tt/crown.f:179-181 RELSDI=BA/BAMAX) is re-set here from the post-growth,
    # post-mortality species BA mix (sdical.f:204, before CLMAXDEN) — not MORTS's pre-growth one. FIA CI 3371393010690
    # climate 2017: live BAMAX 273.4998 vs jl 274.3418 ⇒ AF CRNEW 55.498 vs 55.521 ⇒ ICR 55 vs 56.
    if s.climate !== nothing && s.climate.active && s.control.ba_max <= 0f0 &&
       (s.variant isa CentralIdaho || s.variant isa Teton)
        pm = s.plot.pct_sdimax_mort_hi > 0f0 ? s.plot.pct_sdimax_mort_hi : 0.85f0
        s.control.sdical_bamax = stand_sdimax(s) * 0.5454154f0 * pm
    end
    dbg_sec!(s, :clauestb)
    (s.climate !== nothing && s.climate.active) && tr_quiet(() -> clim_autoestb!(s, Int(s.control.cycle) + 1, fint), s)
    s.climate === nothing || (s.climate.dense6 = nothing)
    dbg_sec!(s, :esnutr)
    # BM/EC REGENT(LESTB) reads RELDEN/AVH of that same DENSE: before ESUCKR's sprouts and the new regeneration (measured:
    # FVSec_up, stand 248652369489998, THINBTA and TALLYONE in cycle 2: CCF 6.0315, with the cycle's sprouts it was 7.1633).
    es_bm_relden_pre, es_bm_avh_pre = (s.variant isa BlueMountains || s.variant isa EastCascades) ?
        (stand_ccf(s), stand_top_height(s)) : (0f0, 0f0)
    dbg_sec!(s, :esnutr)
    esn_trace_head!(s)
    mr_sprouts!(s)
    esuckr!(s; fint = fint)                 # ESNUTR — stump/root sprouts (LSPRUT; before ESTAB)
    es_avh_pre = s.plot.avg_height           # #194: ci/regent.f ATAVH = PRE-regen avg height (0 on bare) for the
                                             # CIVAR esgent RELHT; establish! recomputes avg_height WITH the new regen.
    # The ESGENT context: the per-variant REGENT(LESTB) inputs snapshotted above (the gradd.f:192 DENSE, the grincr.f ATAVH/
    # ATBA/ATCCF). ESTAB calls ESGENT at its end (estab.f:1493) and also MID-CALL when the list fills (estab.f:1183-1189,
    # strp :562-568, ak :1968-1974, before ESCPRS) — so establish!/ie_autoes_establish!/the chain below share it.
    es_ctx = (at_avh = es_at_avh, at_ba = es_at_ba, at_relden = es_at_relden,
              tu_relden = es_tu_relden_pre, tu_ba = es_tu_ba_pre, tu_avh = es_tu_avh_pre, tu_pccf = es_tu_pccf_pre,
              wc_ptba = es_wc_ptba, wc_pccf = es_wc_pccf, wc_avh = es_wc_avh, wc_relden = es_wc_relden, wc_ba = es_wc_ba,
              em_relden = es_em_relden_pre, em_ba = es_em_ba_pre, em_pccf = es_em_pccf_pre, pccf = es_pccf_pre,
              st_relden = es_st_relden_pre, st_ba = es_st_ba_pre, st_avh = es_st_avh_pre,
              bm_relden = es_bm_relden_pre, bm_avh = es_bm_avh_pre, ie_relden = es_ie_relden_pre, ie_ba = es_ie_ba_pre,
              gradd_ba = es_gradd_ba, ov = es_ov)
    # esnutr.f:391 (strp :311): a user tally due this cycle (NTODO>0) with ITRN > MAXTRE*.7 compresses the list to NCLAS
    # before CALL ESTAB. AK runs its own ESNUTR (ak_esnutr!, ak/esnutr.f:402) after establish!.
    dbg_sec!(s, :esnutr)
    esnutr_opts!(s)                         # SPECMULT/HTADJ due this cycle (esnutr.f:60-104, before the tallies)
    esn_trace_decide!(s)
    s.variant isa SoutheastAlaska || esnutr_escprs!(s; ov = es_ov)
    s.variant isa SoutheastAlaska || esn_trace_call!(s)
    es_gradd_ba === nothing || estb_trace!(s, Float32(es_gradd_ba), Float32(fint))
    s.estab.itrnin = Int32(s.trees.n + 1)   # ITRNIN=ITRN+1 at ESTAB entry (estab.f:156); establish!/ie_autoes/ak advance it
    # AUTOES (IE/EM): the AUTOMATIC natural tally (esnutr.f scheduler → estab.f DO-99, indices 1..ITPP) must run
    # BEFORE establish! appends any scheduled PLANT/NATURAL trees (estab.f appends those at ITPP+1..ITPP+ITODO, AFTER
    # the natural tally). estab.f is ONE call — the natural tally's ESB small-tree stocking (estab.f:301-322 TPACRE)
    # is therefore computed from the PRE-plant treelist; running establish! first would let the just-planted
    # seedlings inflate ESB and suppress the natural cohort (the plant-regime ~½-ingrowth bug). esnutr.f:345-359
    # ALSO fires this tally in a PLANT cycle via the rule-6 PLANT/NATURAL-in-case catch-all (ie_autoes_schedule!).
    # For a NON-plant cycle establish! finds no due activity and returns early (engine/establishment.jl:340) with no
    # side effects or RNG draws, so this reordering is INERT outside the plant/natural regime — the certified `none`
    # floor and the ie_autoes RNG stream are unchanged.
    (s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai || s.variant isa CentralIdaho) &&
        ie_autoes_establish!(s; fint = fint, esg = es_ctx)   # KT: the same estb estab/esnutr (kt es* = ie first 11 species); CI: estb estab.f/esnutr.f (no-stocking default)
    # ESTAB site-prep status for the non-AUTOES variants' PLANT/NATURAL catch-all ESTAB call (esnutr.f) — bookkeeping
    # only (ECON MECHCST/BURNCST); IE/EM record it inside ie_autoes_establish!.
    _own_esnutr(s.variant) || estab_prep_esnutr!(s)
    mr_estab_call!(s)
    establish!(s; fint = fint, pccf_pre = es_pccf_pre, esg = es_ctx)   # ESNUTR — adds scheduled PLANT/NATURAL regen (ICR=0), recomputes density
    ie_flush_pending!(s)                    # IE-family naturals establish! did not reach (none when its plot loop ran)
    # AK: estb/esnutr.f + ak/estab.f (natural tally + PLANT/NATURAL) + ak/esgent.f, one ESNUTR call per cycle.
    s.variant isa SoutheastAlaska && ak_esnutr!(s; fint = fint)
    es_nstart = Int(s.estab.itrnin) - 1                 # ITRNIN−1: the records ESTAB booked since its last ESCPRS (estab.f:1188/1493)
    s.estab.dense_snap = nothing                        # the esnutr.f:391 pre-ESCPRS DENSE view serves this ESTAB call only
    empty!(s.estab.dense_ind1)                          # likewise the pre-sprout-SPESRT IND1
    estb_trace_booked!(s, es_nstart + 1)
    estab_esgent_chain!(s, es_nstart, es_ctx; fint = fint)   # ESGENT (estab.f:1493 IF(ITRN.GE.ITRNIN) CALL ESGENT(ITRNIN))
    estab_trace_close!(s)
    regen_rpt_esgent!(s, es_nstart + 1, s.trees.n)          # esgent.f SUMPX/SUMPI (the closing ESGENT's records)
    regen_rpt_emit!(s)                                      # the ESTAB report section (DBS REGREPTS rows)
    espsum_trace!(s)
    # dgdriv.f:142 WK1(I)=DG(I) runs at the START of the next cycle's DGDRIV over ALL records, so a tree born this
    # cycle enters next cycle's MORTS with WK1 = its birth-cycle DG (regent.f:941 LESTB NIVAR: DG(K)=DK). jl copies
    # dg_prev in the growth-apply loop above, which runs BEFORE establishment — so the new records kept WK1=0 and
    # took the morts.f `WK1.EQ.0 ⇒ G=DG/(BARK·10)` vigor branch (e.g. bare PLANT stand: a seedling past 4.5 ft
    # got RIPP 0.00024 vs live 0.0104 ⇒ ~40× under-kill). Copy for the new IE records now.
    # TT morts reads WK1 too (teton/mortality.jl) ⇒ the same copy for its birth-cycle DG (tt_esgent!).
    # CI: ci/dgdriv.f:169-172 WK1(I)=DG(I), read by ci/morts.f:315-325 (MEASURED FVSci_g16 3159852010690 PLANT: ESGENT leaves
    # the 2002 DF records DG 0.68 = WK1 at the 2012 MORTS, 0.509 of 8 TPA dying vs jl's WK1=0 override branch 0.153).
    estab_wk1_copy!(s, es_nstart + 1, s.trees.n)
    s.control.cw_regen = s.trees.n > es_nstart
    # estab.f:1490-1493 — "IF NEW TREES HAVE BEEN ADDED TO THE TREELIST" the establishment
    # model calls ESGENT, which calls SPESRT (esgent.f:49), rebuilding IND1 in ASCENDING
    # physical order and DISCARDING the post-TRIPLE REASS (U,C,L) lineage interleave
    # (grincr.f:553). So a cycle that ADDS regen enters the next cycle's DGSCOR in ascending
    # order, not lineage order; a cycle with NO new trees leaves the REASS lineage intact.
    # jl only reset `sort_key` inside the TREDEL removal path (tredel_compact!); it never
    # modeled this establishment SPESRT, so the stale REASS lineage key mis-ordered the
    # per-tree DGSCOR/REGENT RNG draws from cyc3 on (IE none over-grows BA +3/+4 vs oracle).
    # Gate on "records were added this cycle" (t.n > es_nstart) — mirrors estab.f:1493 exactly;
    # NOT the coarse AUTOES-active flag (which over-fires on no-establishment cycles and moves
    # otherwise-bit-exact stands off the oracle). Applied to the AUTOES western variants IE + EM
    # (both measured bit-exact-or-improving vs FVS{ie,em}_g16); SN/eastern lineage sort unchanged.
    # See uses_estab_spesrt above for the per-variant measurement (UT/BM/TT measured-inert, excluded; CI included).
    uses_estab_spesrt(s.variant) && s.trees.n > es_nstart && spesrt_reorder!(s.trees)
    # SVESTB(1) (gradd.f:235): SVS objects for the records established this cycle (after ESNUTR, before ECCALC).
    dbg_any(s) && dbg_wk4_new!(s, n_es0)                     # WK4 of the records ESNUTR booked (estab.f:1257/1346/1436, esuckr.f:328)
    dbg_sec!(s, :svestb)
    (s.svs isa SVSState || dbg_any(s)) && svs_svestb!(s, 1; icyc = Int(s.control.cycle) + 1)
    # ECCALC (gradd.f:239): after ESNUTR, before DENSE — this cycle's ECON cash flows + FVS_EconSummary row.
    dbg_sec!(s, :eccalc)
    (s.econ !== nothing && s.econ.active) && econ_calc!(s, Int(s.control.cycle) + 1)
    compute_density!(s)                     # gradd.f DENSE-before-CROWN: refresh the POST-growth stand BA the
                                            # NE/CS crown model reads (was stale pre-growth ⇒ CS crown/DG drift).
                                            # SN's crown uses the pre-growth crown_sdi captured above, so unaffected.
    dbg_sec!(s, :dense2); dbg_any(s) && dbg_dense!(s, _ev_dbh_order(s))
    dbg_sec!(s, :crown)
    crown_ratio_update_fvs!(s; fint = fint, crown_sdi = crown_sdi)  # CROWN — pre-growth Reineke RELSDI
    mr_op_crown!(s)
    dbg_sec!(s, :cwidth)
    dbg_any(s) && dbg_cwidth!(s)
    op_done_all!(s, Int(current_cycle_year(s)), 90)
    cwidth!(s)                              # gradd.f:254 CWIDTH — CRWDTH(I) after DENSE/CROWN (IE/EM stored)
    # gradd.f:267 — snapshot PCT into OLDPCT AFTER crown, so next cycle's crown DCR reads this cycle's PCT.
    # (IE crown uses OLDPCT in the backdated DCR term; other variants approximate OLDPCT≈PCT so this is inert.)
    if s.variant isa InlandEmpire || s.variant isa BritishColumbia || s.variant isa EasternMontana ||
       s.variant isa Kootenai
        @inbounds for i in 1:s.trees.n; s.trees.old_crown_pct[i] = s.trees.crown_ratio[i]; end
    end
    # IE: snapshot the crown-time (current) stand BA/RELDEN into OLDBA/RELDM1 so NEXT cycle's CROWN backdates
    # DCRCON against them (dense.f threads RELDM1/OLDBA as the prior-cycle density; oracle OBA[N]=BA[N-1],
    # RDM1[N]=RELDEN[N-1]). Previously never assigned ⇒ OBA==BA, RDM1==RELDEN ⇒ DCRCON==XCRCON ⇒ EDCR too low
    # ⇒ CHG (=EXPPCR−EXPDCR) too high ⇒ ICR +1..3 too high every cycle. Verified vs FVSie_g16 on 3307603010690:
    # per-tree ICR at CROWN goes from 33/39 one-directional +diffs to ~5 mixed ±1 (residual = a small stand-BA gap).
    if s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai ||   # EM/KT: same crown.f OBA/RDM1
       s.variant isa BritishColumbia                                                             # BC: canada/bc/crown.f:344
        s.plot.old_ba = s.plot.basal_area
        s.plot.relative_density_prev = s.plot.relative_density
    end
    # NOTE: newly-established trees get NO volume in their birth cycle. The oracle's
    # VOLS in the establishment cycle runs before the records are inserted, so a planted
    # stand reports CFV=0 at cyc1 (verified: bare_plant 1997 cuft=0) and the regen first
    # gets volume from the next cycle's VOLS (next grow_cycle!'s compute_volumes!). The
    # crown pass above DOES set the new trees' ICR this cycle (DGF/mortality read it next).
    # WPBR BRPR (fvs.f:408, after TREGRO/DISPLY): BRTSTA tree statuses + BRSTAT stand statistics that the
    # next cycle's BRCREM/BRECAN read. Inert (no-op) unless a BRUST block is active with host pines.
    dbg_sec!(s, :tregro)
    resage!(s, s.control.cycle)              # fvs.f:406 RESAGE (after TREGRO/DISPLY, before MISPRT/RDPR/BRPR)
    s.wpbr !== nothing && wpbr_brpr!(s)
    s.control.total_removal = 0f0            # fvs.f:432 ONTREM(7)=0 for the next cycle
    # RDSUM: FVS_RD_Sum row (rdpr.f at fvs.f:404, after TREGRO — so after GRADD's ESNUTR). estab.f:1247/1336/1426 call
    # RDESTB for every record ESTAB books, entering it into the disease area (PROBIU=PROB·PAREA, FPROB=PROB): size the
    # driver over this cycle's regen HERE, then report — post DBH-UPDATE (grown DBH for Live_BA), post the end-of-period
    # VOLS, post rd_grow_apply!→rdinoc decay. jl reported before establishment and entered the regen only at the next
    # cycle start (MEASURED FVSem_g16 196378260020004 rootdis 2032: UnInf_TPA live 341.25, jl 284.12 — the 2031 cohort).
    if (!tripled || rd_fire_post) && s.root_disease !== nothing && rd_linked(s.root_disease) &&
       s.root_disease.driver !== nothing
        let rd = s.root_disease, d = rd.driver::RDDriver
            d.n != s.trees.n && (rd.driver = _rd_resize_driver!(rd, d, s.trees.n, s))
        end
        if s.trees.n > 0                                                            # rdpr.f:79 ITRN=0 ⇒ RETURN
            yr = cycle_year_at(s.control, Int(s.control.cycle) + 1)
            iage = stand_age_at(s, yr)
            _tr_late(rd_pr!, s, :tr_rdpr, s.root_disease, s, yr, iage)
            (s.root_disease.irdout && s.control.dbs_rd_detail) &&                  # rdpr.f:107 IF (IRDOUT .NE. 0) CALL RDDOUT
                push!(s.root_disease.det_rows, (yr, rd_det_report(s.root_disease, s, yr)))
        end
    end
    dbg_sec!(s, :tregro); _dbg_end_tregro(s)
    s.control.cycle += Int32(1)
    return (; accretion = acc_tot / g, mortality = mort_tot / g)
end

"The FVS_TreeList rows of a stand, collected at the end of each cycle."
struct TreeListRows
    rows::Vector{Tuple}
end
function (h::TreeListRows)(st, yr, pl, cy)
    pl_eff = cy == 0 ? inventory_ifint(st) : pl
    for tem in prtrls_requests!(st, 1, cy == 0 ? 1 : cy; lstart = cy == 0)
        push!(h.rows, treelist_snapshot(st, yr, pl_eff; cycle = cy, estimated = tem[6] != 0f0))   # dbstrls.f:216
    end
end

"""
    stand_collect!(s, stats_res; case, keypath, date, time, all_rows, all_pf, has_db) -> (; kw, dbo)

What a stand's projection collects for the DATABASE tables and the text reports (`kw`, for `sum_begin` / `write_sum_file`), and the
tables themselves (`dbo`). With a database the stand's case and the tables of the inventory are written here.
"""
function stand_collect!(s::StandState, stats_res; case::Int, keypath::AbstractString = "", date::AbstractString = "", time::AbstractString = "",
                        kwfile::AbstractString = isempty(keypath) ? "" : first(splitext(basename(keypath))),
                        all_rows::Bool = false, all_pf::Bool = false, has_db::Bool = true)
    has_db && s.control.case_snap === nothing && _dbs_openable(isempty(s.control.dbs_out_file) ? "FVSOut.db" : s.control.dbs_out_file) && case_unquote!(s)   # DBSREFERENCE, below; a card that comes after the case was opened keeps its apostrophe
    sid = strip(s.plot.stand_id); mid = String(strip(s.plot.mgmt_id))
    # DBS output (DATABASE block): collect this stand's summary rows and/or per-cycle tree
    # snapshots and append them to the DSNOUT database, in addition to the text `.sum`.
    # EVERY stand has a case: fvs.f:321 CALL DBSREFERENCE → dbsreference.f:25 DBSCASE(1) (forced) opens DSNOUT — the
    # run-level file carried from earlier stands, else the DBSINIT default 'FVSOut.db' — and writes FVS_Cases +
    # FVS_InvReference (+ the stand's FVS_Error rows) even with no DATABASE block (MEASURED FVScr_up cr_ctl.key: no
    # DATABASE keyword ⇒ FVSOut.db with FVS_Cases/FVS_InvReference/FVS_Error). Tables still need their keywords.
    # (A landscape run reaches DBSCASE through INSTND only, instnd.f:227 `CALL DBSCASE (0)`: a case for stands that ask for a table.)
    has_db && isempty(s.control.dbs_out_file) && (s.control.dbs_out_file = "FVSOut.db")
    sum_on = s.control.dbs_summary && has_db
    tl_on = s.control.dbs_treelist && has_db
    cp_on = s.control.dbs_compute && has_db && !isempty(s.control.compute_names)
    cl_on = s.control.dbs_cutlist && has_db
    al_on = s.control.dbs_atrtlist && has_db
    rows = (sum_on || all_rows) ? SummaryRow[] : nothing   # also collected for CSV output
    tl_cycles = tl_on ? Tuple[] : nothing
    cp_rows = cp_on ? Tuple[] : nothing
    cl_cycles = cl_on ? Tuple[] : nothing
    al_cycles = al_on ? Tuple[] : nothing
    # FFE Stand Carbon Report (CARBREPT) / Potential Fire (POTFIRE): collect per cycle, same simulation.
    # FVS_Fuels gate: the FUELSOUT toggle alone — FVS 5315d09e removed fmdout.f's FUELOUT report window (IFLALB/IFLALE)
    # from the LPRINT test, and metric fmdout's `IF (IFLALB .GT. 0) LPRINT = .FALSE.` (BC/ON now write FVS_Fuels_Metric).
    _fuels_db = s.control.dbs_fuels
    # fmmain.f runs FMSOUT/FMSSUM/FMPOFL/FMDOUT/FMCRBOUT/FMCHRVOUT every FFE year; each DBS table is written only
    # when its DATABASE toggle is set (and, for the snag/down-wood tables, its FMIN report keyword).
    ctl0 = s.control
    # FVS 5315d09e: fmdout.f LPRINT2/LPRINT3 no longer test the DWDVLOUT/DWDCVOUT windows ⇒ the DB toggles alone.
    _ffe_tbls = has_db && (ctl0.dbs_carbrept || (ctl0.dbs_snagsum && ctl0.ffe_snagsum) ||
                           (ctl0.dbs_snagdet && ctl0.ffe_snagout) || ctl0.dbs_dwdvol || ctl0.dbs_dwdcov)
    carb_rows = ((ctl0.carbon_report_on || (rpt_on(s) && (ctl0.ffe_snagsum || ctl0.ffe_snagout)) || mr_unasked(s) || mr_wants(s, :fuels, :dwv, :dwc) || _fuels_db || _ffe_tbls) && s.fire !== nothing && s.fire.active) ? Tuple[] : nothing
    # FVS 5315d09e: fmpofl.f no longer returns outside the POTFIRE window (IPFLMB/IPFLME) ⇒ DBSFMPF/DBSFMPFC run every
    # FMPOFL call; POTFIRDB alone requests the tables.
    # With stand pictures too: its FMCFIR leaves the FIRTYPE that a fire without a canopy is drawn with (fmsvfl.f:71).
    pf_rows = ((s.control.potfire_report_on || mr_unasked(s) || all_pf || s.svs isa SVSState || (has_db && s.control.dbs_potfire)) && s.fire !== nothing &&
               s.fire.active) ? Tuple[] : nothing
    hc_rows = (((has_db && ctl0.dbs_carbrept) || mr_unasked(s) || mr_wants(s, :hrv)) && s.fire !== nothing && s.fire.active) ? Tuple[] : nothing
    rpt_on(s) && (_mrep(s).e[:ffe] = (; carb = carb_rows, pf = pf_rows, hc = hc_rows))
    clim_rows = (s.control.dbs_climate && s.climate !== nothing && s.climate.active) ? Tuple[] : nothing
    cprof_rows = (s.control.dbs_canprofile && s.fire !== nothing && s.fire.active) ? Tuple[] : nothing
    # DBSSTRCLASS is reached only from SSTAGE with LCALC (STRCLASS keyword, ksstag.f:32; sstage.f:119 RETURN
    # otherwise; the FFE FMSSTAGE entry returns at sstage.f:603 before the DB write) ⇒ STRCLSDB alone writes nothing.
    strcl_rows = (s.control.dbs_strclass && s.control.strclass_on) ? Tuple[] : nothing
    dm_rows = (s.control.dbs_mistoe && _dm_report_variant(s.variant)) ? Tuple[] : nothing
    sum2_rows = (s.control.dbs_summary2 && has_db) ? Tuple[] : nothing   # DBSSUMRY2 (ISUMARY = 2)
    dm_top4 = Int[]
    # PRTRLS(1) (fvs.f:328 pre-projection with the cycle-1 options, fvs.f:412 at each cycle end): one
    # FVS_TreeList block per TREELIST request accomplished this cycle (none without a TREELIST activity).
    # PrdLen = IFINT (dbstrls.f): per cycle grincr.f:65 sets it to the cycle just grown; the inventory list sees
    # the DB DG_MEASURE IFIX(FINT) (dbsstandin.f:702) or else grinit's IFINT (10; 5 in SN/OC/OP) — the GROWTH
    # keyword changes FINT only (initre.f:829 has the IFINT line commented out).
    hook = tl_on ? TreeListRows(tl_cycles) : nothing
    invref_snap = has_db && !(s.variant isa BritishColumbia) ? invref_rows(s) : nothing   # dbsreference.f: at stand init
    # The stand's DBS tables, each written at its FVS call point (dbs_write!, io/dbs_output.jl). The case is assigned and
    # the pre-projection tables written now — CRATET's DBSCALIB, STATS (fvs.f:317) and DBSREFERENCE (fvs.f:321: FVS_Cases +
    # FVS_InvReference), ahead of any SQLOUT the projection runs.
    caseid = isempty(s.control.dbs_caseid) ? dbs_new_caseid(s, case) : s.control.dbs_caseid
    met = _metric_variant(s.variant)
    dbo = DbsStandOut(s.control.dbs_out_file, caseid, String(sid), mid, s; met = met, east = s.variant isa Ontario,
                      sum_on = sum_on, tl_on = tl_on, cp_on = cp_on, cl_on = cl_on, al_on = al_on, fuels_db = _fuels_db,
                      rows = rows, tl = tl_cycles, cp = cp_rows, cl = cl_cycles, al = al_cycles, carb = carb_rows,
                      pf = pf_rows, hc = hc_rows, clim = clim_rows, cprof = cprof_rows, strcl = strcl_rows, dm = dm_rows,
                      sum2 = sum2_rows, stats = stats_res)
    if has_db
        csid, cmid, ctitle, cwt, cgrp = case_fields(s)   # the row's values: INSERT time, then the US DBSCASE(2) update
        write_dbs_cases!(s.control.dbs_out_file, caseid, csid;
                         mgmt_id = cmid, variant = variant_code(s.variant),
                         title = ctitle,                                # TRIM(ADJUSTL(ITITLE)) after REMOVEQUOTES (dbscase.f:258,273)
                         keyword_file = kwfile, sampling_wt = cwt,
                         stand_cn = something(s.control.case_cn, s.control.stand_cn),   # DBCN at DBSCASE(1) (dbscase.f:270)
                         groups = cgrp,                                 # SLSET
                         run_datetime = strip(string(date, " ", time)))
        # FVS_InvReference (vdbsqlite/dbsreference.f, LocationCode upgrade) — every variant incl. BC/ON (oracle patch
        # fvs-07 adds dbsreference.f + the FIA-VBC writers to the BC/ON source lists, as in every US list).
        write_dbs_invref!(s.control.dbs_out_file, caseid, String(sid), s; rows = invref_snap)
        dbo.done[:error] = s.control.dbs_err_done
        dbs_write!(dbo, _DBS_INIT)
    end
    return (; kw = (; collect_rows = rows, cycle_hook = hook, compute_collect = cp_rows,
                    cutlist_collect = cl_cycles, atrtlist_collect = al_cycles, carbon_collect = carb_rows, potfire_collect = pf_rows,
                    hrvcarbon_collect = hc_rows, climate_collect = clim_rows, dm_collect = dm_rows, dm_top4 = dm_top4,
                    canprof_collect = cprof_rows, strclass_collect = strcl_rows, summary2_collect = sum2_rows, dbs_out = has_db ? dbo : nothing), dbo)
end

"""
    KeyRun(keypath, outfmt; variant, faithful, period, date, time)

A run through a keyword file (fvs.f and main.f90), in the pieces between which it may stop: `run_next!` reads a stand (INITRE),
`run_schedule!` goes on to stop point 7, `run_start!` to the first cycle, `sum_step!` or `sum_advance!` on `K.run` project the stand and
`run_finish!` ends it. Nothing is suspended between two calls: the whole object can be written to a file (src/api/session.jl).
"""
mutable struct KeyRun
    keypath::String
    base::String                         # KWDFIL: the keyword file's name without its extension, for the names of the output files
    kwfile::String                       # the name FVS_Cases has
    outfmt::Symbol
    period::Int
    date::String
    time::String
    reader::StandReader
    lists::Union{Nothing,ListUnits}
    out::IOBuffer                        # the .sum text
    rep::IOBuffer                        # .out report text (FFE carbon report, COVER statistics) — never in the .sum
    csv_stands::Union{Nothing,Vector{Tuple}}       # (stand_id, mgmt_id, SummaryRows) per stand
    case::Int
    svs_nimage::Int; svs_index_open::Bool          # SVS NIMAGE / the open _index.svs persist across stands (svout.f)
    cover_mem::Dict{Int,CoverRow}        # /CVCOM/ CVSUM arrays, kept from stand to stand (cover_run_rows!)
    cover_ind::CoverInd                  # and SHOWSHRB's
    prev::Union{Nothing,StandState}      # the stand projected before, for what COMMON carries over
    icc::Int32                           # ICCODE (errgro.f / rcdset.f): one value for the whole run, never reset — the max over the stands' raises
    s::Union{Nothing,StandState}         # the stand that is running
    col::Any                             # its `stand_collect!`
    sio::IOBuffer                        # its .sum text, kept only when the projection completes
    run::Union{Nothing,SumRun}
    svs_left::Any                        # /SVDATA/ and /SVDEAD/ as the last stand with SVS left them (svs_start!)
end
function KeyRun(keypath::AbstractString, outfmt::Symbol; variant = nothing, faithful::Bool = true, date::AbstractString = "", time::AbstractString = "", kw...)
    want_rep = outfmt === :mainout ? (String(date), String(time)) : nothing
    reader = StandReader(keypath; variant = variant, faithful = faithful, report = want_rep)
    lists = want_rep === nothing ? nothing : delete_old_lists!(ListUnits(reader.kr, reader.base))
    stem = isempty(keypath) ? "" : first(splitext(keypath))
    return KeyRun(reader, lists, keypath, stem, basename(stem), outfmt; date = date, time = time, kw...)
end
KeyRun(reader::StandReader, lists, keypath::AbstractString, base::AbstractString, kwfile::AbstractString, outfmt::Symbol; period::Integer = 5,
       date::AbstractString = "", time::AbstractString = "") =
    KeyRun(keypath, base, kwfile, outfmt, Int(period), date, time, reader, lists, IOBuffer(), IOBuffer(), outfmt === :csv ? Tuple[] : nothing, 0, 0, false,
           Dict{Int,CoverRow}(), CoverInd(0, Dict{Tuple{Int,Int},ShrubInd}()), nothing, Int32(0), nothing, nothing, IOBuffer(), nothing, nothing)

"The number of SVS pictures so far; `K.s.svs` still has those of a stand that was left at a stop point."
svs_pictures(K::KeyRun) = max(K.svs_nimage, K.s !== nothing && K.s.svs isa SVSState ? K.s.svs.nimage : 0)
"ICCODE as it is now."
run_code!(K::KeyRun) = (K.s === nothing || (K.icc = max(K.icc, K.s.control.error_code)); K.icc)

svs_stem(K::KeyRun, s) = !isempty(s.control.svs_keystem) ? s.control.svs_keystem : isempty(K.keypath) ? "svs" : K.base
"The SVS keyword makes the list of the pictures (svkey.f:92-110), so it is there also when the stand ends or pauses before its first picture."
function svs_open_index!(K::KeyRun, s)
    (s.control.svs_on && !K.svs_index_open) || return
    svs_new_index(svs_stem(K, s)); K.svs_index_open = true
    return
end

"Reads the next stand: `:stand`, `:skipped` (its keywords ended at STOP or the end of the file; there may be no stand after it) or `:end`."
function run_next!(K::KeyRun)::Symbol
    s = next_stand!(K.reader)
    s === nothing && (K.icc = max(K.icc, K.reader.code); return :end)
    rpt_on(s) && (_mrep(s).e[:units] = K.lists)
    (rpt_on(s) && K.s !== nothing && rpt_on(K.s)) && (_mrep(s).e[:svs_left] = _tr_svold(K.s))
    K.s !== nothing && K.s.svs isa SVSState && (K.svs_left = K.s.svs)
    run_code!(K); K.svs_nimage = svs_pictures(K); old = K.s; K.s = s; K.run = nothing; K.col = nothing
    svs_open_index!(K, s)
    if s.control.unprocessed                      # keywords ended at STOP/EOF: never projected (each_stand)
        rpt_on(s) && (mr_left_open!(s, K.reader.kr); write(K.rep, mr_take!(s)))
        if !s.control.ev_x.kw_found && old !== nothing       # no DBSINIT: CASEID and the open database are the last stand's (dbscase.f:96)
            id = isempty(old.control.dbs_caseid) ? dbs_new_caseid(old, K.case) : old.control.dbs_caseid; p = old.control.dbs_out_file
            if dbs_has_case(p, id)
                write_dbs_error!(p, id, "", s.control.error_msgs; sids = s.control.error_sids)
                return :skipped
            end
        end
        K.case += 1
        usid = String(strip(s.plot.stand_id)); ucid = isempty(s.control.dbs_caseid) ? dbs_new_caseid(s, K.case) : s.control.dbs_caseid
        isempty(s.control.dbs_out_file) && (s.control.dbs_out_file = "FVSOut.db")
        csid, cmid, ctitle, cwt, _ = case_fields(s)
        write_dbs_cases!(s.control.dbs_out_file, ucid, csid; mgmt_id = cmid,
                         variant = variant_code(s.variant), title = ctitle,
                         keyword_file = K.kwfile,
                         sampling_wt = cwt, stand_cn = something(s.control.case_cn, s.control.stand_cn),
                         groups = "", run_datetime = strip(string(K.date, " ", K.time)))
        k = s.control.dbs_err_done + 1                # those before it went out with an immediate SQLOUT
        write_dbs_error!(s.control.dbs_out_file, ucid, usid, s.control.error_msgs[k:end]; sids = s.control.error_sids[k:end])
        return :skipped
    end
    return :stand
end

"The stand up to stop point 7: what COMMON carries over from the stand before it, NOTRE and the schedule."
function run_schedule!(K::KeyRun)
    s = K.s::StandState; prev = K.prev
    prev === nothing || dbg_statics_carry!(s, prev)
    if prev !== nothing                       # COMMON carried from the previous stand of the run
        pc = prev.control
        ev_carry!(s, prev)    # OPCOM XREG (algevl.f)
        copyto!(s.control.fm_tcwd, pc.fm_tcwd)        # FMCOM TCWD (fmcons.f:268)
        s.control.fm_mois[1] < 0f0 && copyto!(s.control.fm_mois, fm_mois_left(prev))
        fm_sav11_carry!(s, prev)
        cfim_carry!(s.control.cfim, pc.cfim, s.variant)   # /CFIMCOM/ (ON) and the plume path length of cfim.cpp
        copyto!(s.control.svs_shplot, pc.svs_shplot); copyto!(s.control.svs_shdbh, pc.svs_shdbh)   # ITRE/DBH > ITRN
        carry_tree_slots!(s.trees, prev.trees; own_tail = s.control.intree_tail)
        op_carry_iseq!(s, prev)
        carry_intree_commons!(s, prev)
        # /ORGANON/ DGRO/HGRO/CR2/MORTEXP: no per-stand reset ({oc,op}/grinit.f zeroes only STOR, :420-427), so an
        # EDIT_RUN-error cycle of this stand copies back what the previous stand's last EXECUTE left (organon_common_growth).
        s.calib.organon_com = [copy(v) for v in prev.calib.organon_com]
        # ESCOMN XSTORE(NCOUNT) (estb/estab.f:676-677, ak/estab.f:1121-1122): no esinit resets it, so a continuation tally
        # that reads a slot this stand never wrote (a STOADJ=0 fresh tally skips :676) gets the previous stand's draw.
        append!(empty!(s.estab.es_xstore), prev.estab.es_xstore)
        pak = prev.estab.ak_state
        pak === nothing || copyto!(_ak_es_state(s).xstore, pak.xstore)
        if s.variant isa BritishColumbia
            # BC COMMON no per-stand init resets: ATTEN and /DGCOEFFS/ (dgf.f:2191 DGCONS GOTO 11 leaves a skipped species'
            # values), STG%SD (regent.f:2093-2106 loads only fit species), and DGF's local DDS (dgf.f:1950-1964 EP/OH
            # outside IDF/ICH). MEASURED FVSbc_up: KAM-SBSmm/03 after NEL-ICHmw2/01 in one keyfile 2070 TPH 907 vs 2200 alone.
            pcb = prev.calib
            copyto!(s.calib.atten, pcb.atten); copyto!(s.calib.bc_dg_ip, pcb.bc_dg_ip)
            copyto!(s.calib.bc_stg_ip, pcb.bc_stg_ip); s.calib.bc_dgf_dds = pcb.bc_dgf_dds
        end
    end
    K.prev = s
    K.case += 1
    notre!(s)
    setup_schedule!(s)
    return
end

"From stop point 7 to the first cycle: CRATET, the first volumes and statistics, and the tables of the inventory."
function run_start!(K::KeyRun)
    s = K.s::StandState
    setup_calibrate!(s)
    compute_volumes!(s); dbg_vols!(s)
    mr_screen_head!(s)
    # STATS (fvs.f:317): inventory cruise statistics on the post-VOLS tree list. BC and ON have
    # their own stats.f: 4 characteristics, metric units, no biomass.
    dbg_inventory!(s)
    stats_res = hold_stats(() -> inventory_stats(s), s)
    # SVSTART seam (fvs.f:343, gated JSVOUT≠0): object placement + the "Inventory conditions" picture at the
    # inventory state (post-setup, pre-growth). The engine then drives every later SVS seam (svs.jl header);
    # "End of projection" follows the projection below. Only stands with an SVS keyword (svs_on) write files.
    s.control.svs_on && _tr_late(() -> svs_start!(s, svs_stem(K, s); nimage0 = K.svs_nimage, new_index = false, left = K.svs_left), s, :tr_svstart)
    col = stand_collect!(s, stats_res; case = K.case, kwfile = K.kwfile, date = K.date, time = K.time, all_rows = K.outfmt === :csv)
    sid = strip(s.plot.stand_id)
    mid = String(strip(s.plot.mgmt_id))   # MGMID (grinit.f:212 default NONE; MGMTID initre.f:2592) — dbscase.f:272 TRIM(ADJUSTL)
    K.col = col; K.sio = IOBuffer()
    K.run = sum_begin(K.sio, s; period = K.period, stand_id = String(sid), mgmt_id = mid, variant = variant_code(s.variant), date = K.date,
                      time = K.time, col.kw...)
    return
end

"After the last cycle, or a fatal error (then `false`: no later stand is read)."
function run_finish!(K::KeyRun)::Bool
    s = K.s::StandState; dbo = K.col.dbo; rows = K.col.kw.collect_rows; carb_rows = K.col.kw.carbon_collect
    sid = strip(s.plot.stand_id); mid = String(strip(s.plot.mgmt_id))
    # A file on a Fortran unit stays connected across stands: the run's first write truncates it, later ones append.
    write_unit(path, txt) = unit_write!(K.reader.kr, path, txt)
    sum_finish!(K.run)
    # A fatal ERRGRO during the projection (errgro_fatal!, e.g. FFE fmgfmv.f:130): fvs.f:387-388 RETURNs before the final
    # DISPLY/SUMOUT, so the stand has no .sum header or rows and no FVS_Summary/FVS_Compute (both written at the end);
    # the per-cycle tables keep what was written before the fatal, and no later stand runs (MEASURED FVSsn_up FUELMODL 15).
    fatal = s.control.fatal
    fatal || write(K.out, take!(K.sio))
    if (s.svs isa SVSState || dbg_any(s)) && !fatal && !(dbg_any(s) && pop!(_mrep(s).e, :tr_svsend, false))   # MAIN's "End of projection" picture (fvs.f:463)
        svs_end!(s)
    end
    if s.svs isa SVSState && !fatal
        K.svs_nimage = (s.svs::SVSState).nimage; K.svs_left = s.svs; rpt_on(s) && (_mrep(s).e[:svs_left] = _tr_svold(s))
        s.control.ev_x.api === nothing && (s.svs = nothing)
    end
    rpton = rpt_on(s); rpton && write(K.rep, mr_take!(s))
    svs_shadow_end_stand!(s)                  # this stand's final ITRE/DBH, as the next stand finds them
    # FMCRBOUT's Stand Carbon Report (fmcrbout.f FORMATs 700-800) and COVER's CVOUT "CANOPY COVER STATISTICS" go to
    # JOSTND, the .out — FVS's .sum holds only the -999 header + summary rows (MEASURED every FVS*_g16 tiered .live.sum:
    # no report lines). They are rendered into `rep`, returned by output = :out.
    (fatal || carb_rows === nothing || rpt_on(s)) ||
        write_carbon_report_block(K.rep, carb_rows; stand_id = String(sid), mgmt_id = mid)
    if s.root_disease isa RootDiseaseState
        rd = s.root_disease
        # RDIOUT (ISDOUT), RDPR's RRECHO records (IRGEN(2)) and RDSOUT (IMCOUT) went straight to their units as they
        # were written, so ahead of COVER's records on the same unit (24 by default for both); a unit stays connected across stands
        for (path, lines) in ((rd.isd_path, rd.isd_lines), (rd.rrecho_path, rd.rrecho_lines), (rd.smc_path, rd.smc_lines))
            isempty(lines) || write_unit(path, join(l * "\n" for l in lines))
        end
    end
    if !fatal && s.cover !== nothing && s.cover.active     # CVOUT: CVNOHD's records, then the report on JOSHRB
        cv = s.cover::CoverState; cio = isempty(cv.rep_path) ? K.rep : IOBuffer()
        cover_run_rows!(K.cover_mem, cv, s.control.cycle_year[1:Int(s.control.ncycle_eff)+1]); cover_run_ind!(K.cover_ind, cv)
        cover_report(cv, cio, String(sid), mid, rstrip(s.control.title); s = s)
        nh = join(l * "\n" for l in cover_nohead_lines(cv, String(sid), mid))
        for (path, txt) in ((cv.nohead_path, nh), (cv.rep_path, cio === K.rep ? "" : String(take!(cio))))
            (isempty(path) || isempty(txt)) && continue
            write_unit(path, txt)
        end
    end
    if s.root_disease isa RootDiseaseState
        rd = s.root_disease
        # fvs.f:474 GENPRT: the RD general reports in GETID order — RDDOUT's detail table, RDPR's summary, RDBOUT's
        # beetle table
        fatal || for g in rd.genrpt
            io = rpton ? gen_open!(s, g) : K.rep
            for l in (g === :det ? rd.det_lines : g === :pr ? rd.pr_lines : rd.bbout_lines); println(io, l); end
        end
    end
    for (x, report) in ((s.mpb, mr_mpb!), (s.dfb, mr_dfb!), (s.dftm, mr_dftm!))   # fvs.f:467-469 MPBOUT, DFBOUT, TMOUT
        (x !== nothing && x.active) || continue
        fatal || report(s, x)
        r = x.out                                         # the file of MPBECHO, DFBECHO or DFTMECHO
        r.xio === nothing || write_unit(r.xpath, String(take!(r.xio)))
    end
    if s.wsbwe isa WsbweState && s.wsbwe.active
        fatal || mr_wsbwe!(s, s.wsbwe)                    # fvs.f:470 BWEOUT
        for (f, txt) in s.wsbwe.com.closed; write_unit(f, txt); end
        for (io, f) in zip(s.wsbwe.com.p, s.wsbwe.com.pname); b = take!(io); (isempty(f) || isempty(b) && startswith(f, "fort.")) || write_unit(f, String(b)); end
    end
    fatal || s.wwpb === nothing || wwpb_one_files!(s, K.base, write_unit)
    if s.wpbr isa WpbrState && s.wpbr.active
        fatal || mr_blister!(s, s.wpbr)                   # fvs.f:472 BRROUT
        br_write_lists(s.wpbr)
    end
    rpton && fatal && (mr_fire_tables!(s; stopped = get(_mrep(s).e, :ffe_stop, 0)::Int); mr_left_open!(s, K.reader.kr))
    (rpton && !fatal) && (mr_genprt!(s); write(K.rep, mr_take!(s)))     # fvs.f:474 GENPRT
    fatal || K.csv_stands === nothing || push!(K.csv_stands, (String(sid), mid, strip(s.control.title), rows))
    # Stand end: FVS_Summary / FVS_Compute (disply.f:410-412 SUMOUT/OPLIST at the final DISPLY), the final SSTAGE
    # (fvs.f:459) and every row not yet written — a fatal's per-cycle tables keep exactly what came before it.
    dbs_write!(dbo, _DBS_ALL; final = true)
    return !fatal                            # main.f90: `IF (rtnCode .NE. 0) EXIT` — no later stand
end

"""
    run_keyfile(keypath; variant = nothing, output = nothing, status = nothing, ...) -> String

Run every stand of a keyword file (`.key` or `.yaml`) and return the results as text. The tree file has the same name and lies beside it.

- `variant`: for example `InlandEmpire()`. Without it the `variant:` line of the `.yaml` file counts, else Southern.
- `output`: what is returned
  - `:sum`: FVS's summary, one line per cycle (the default)
  - `:csv`: the same as a table with headings
  - `:mainout`: FVS's main report (`.out`). The text files of TREELIST, CUTLIST, ATRTLIST (`.trl`), FVSSTAND (`.fst`) and SNAGOUT (`.sng`) are written next
    to the keyword file
  - `:out`: only the carbon, cover and bark beetle tables of the report
- `status`: a `Ref(0)` that receives FVS's exit code: 0, 10 after a warning, 20 after an error, 30 after a severe one
- `report`: a stream that receives the text of `:out` as well
- `date`, `time`: the stamp in the header, for runs that must give the same text again

Database tables, pictures and other files are written where the keywords say. Stands share nothing, so several calls can run at the same time in
different threads.
"""
function run_keyfile(keypath::AbstractString;
                     variant::Union{AbstractVariant,Nothing} = nothing,
                     output::Union{Symbol,AbstractString,Nothing} = nothing,
                     faithful::Bool = true, period::Integer = 5,
                     date::AbstractString = "", time::AbstractString = "",
                     report::Union{IO,Nothing} = nothing,
                     status::Union{Base.RefValue{Int},Nothing} = nothing)
    # Output format: :sum (legacy fixed-column, the default) or :csv (named columns). Resolution
    # mirrors `variant` — an explicit `output=` wins; else the YAML's `output_format:`; else :sum.
    outfmt = _resolve_output(keypath, output)
    # FVS stamps the run date/time into the .sum -999 header (MM-DD-YYYY / HH:MM:SS); mirror
    # that when the caller didn't supply them, so the header carries a timestamp like FVSsn's
    # (its value is wall-clock and so won't byte-match a separate run — the data rows do).
    # `Base.Libc.strftime`/`Base.time` avoid a Dates stdlib dependency. (`time` is the kwarg.)
    isempty(date) && (date = Base.Libc.strftime("%m-%d-%Y", Base.time()))
    isempty(time) && (time = Base.Libc.strftime("%H:%M:%S", Base.time()))
    K = KeyRun(keypath, outfmt; variant = variant, faithful = faithful, period = period, date = date, time = time)
    while (k = run_next!(K)) !== :end
        k === :stand || continue
        run_schedule!(K); run_start!(K)
        r = K.run::SumRun
        while r.c <= r.kw.ncyc
            sum_step!(r, r.c) || break
        end
        run_finish!(K) || break
    end
    status === nothing || (status[] = fvs_exit_status(run_code!(K)))   # main.f90:39-53 STOP 10·ICCODE
    if outfmt === :csv
        cio = IOBuffer(); write_sum_csv(cio, K.csv_stands); return String(take!(cio))
    end
    report === nothing || write(report, take!(copy(K.rep)))   # the .out report text alongside a :sum/:csv run
    write(K.rep, K.reader.tail)
    outfmt in (:out, :mainout) && return String(take!(K.rep))
    return String(take!(K.out))
end


