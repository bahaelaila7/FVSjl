# Top-level test entry. Run with: julia --project -e 'using Pkg; Pkg.test()'
#
# Tests are organized as:
#   unit/        — pure-kernel + struct tests (fast, no oracle)
#   integration/ — full-run parity vs Oracle A (snt01/snt02/sndb/sntest)
#
# As each chunk lands, its tests are added here. Integration tests are guarded so
# the suite stays green while the engine is still being built (they activate once
# the corresponding chunk is done).

using Test
using FVSjl

@testset "FVSjl" begin
    include("unit/test_core.jl")           # C0: state, rng, units, variant
    include("unit/test_species.jl")        # C2: SN species tables + blkdat defaults
    include("unit/test_crown_width.jl")    # C2: CSV-driven crown-width library
    include("unit/test_forest_type.jl")    # C3: FORTYP/STKVAL FIA forest-type
    include("unit/test_diameter_growth.jl")# C3: DGF/DGCONS equation core
    include("unit/test_growth.jl")         # C3: DG calibration + HTGF + cycle loop
    include("unit/test_bm_seedling.jl")    # BM dense-seedling regime: AVHT40 dead-inclusive crown dub + SMHTGF raw-SITEAR + LP HTDBH DG (3 small-tree over-growth fixes) vs live FVSbm_clean golden
    include("unit/test_mortality.jl")      # C4: MORTS density (Pretzsch) + SDICAL
    include("unit/test_varmrt_search.jl")  # VARMRT/TTMRT/UTMRT mortality-rate search (2026-12-25 guards; reported by Dr. Aaron Weiskittel, UMaine): direct random tree lists bit-exact vs the fixed Fortran routine, none short of the target
    include("unit/test_report_echo_extensions.jl")   # main report: OPTIONS SELECTED BY INPUT of the extension keyword blocks vs live
    include("unit/test_fvsmodern.jl")      # cases from fvs-modern issues/PRs: height-diameter inverse and site curve at their limits, NC/AK DGSM, OP red alder on 612, ON nonstocked, OP ITYPE, knobcone pine width
    include("unit/test_report_echo_base.jl")   # main report: OPTIONS SELECTED BY INPUT / BY DEFAULT of the base and DATABASE keywords vs live FVS{ie,sn,cr,bc,on}_up
    include("unit/test_root_disease.jl")   # WRD Chunk −1: RDIN reader + rdinit defaults + inert seam vs live FVSkt
    include("unit/test_rd_stub.jl")         # RDIN = exrd.f stub (FVS11, inert) where live does not link WRD (SN/CS/LS/NE/AK/CA/OC/OP/ON); SN rootdis was a SIGSEGV
    include("unit/test_dfb.jl")            # DFB: DFBIND/DFBDBH/DFBER/DFBPRB + DFBRAN/BACHLO/DFBMOD/DFBMRT bit-exact vs relinked FVSie_dfb g16 + gated DFBDRV mortality seam
    include("unit/test_dftm.jl")           # DFTM chunk 0: TMRANN RNG + TMOTPR + dftmin.f keyword reader bit-exact vs pristine dftm/*.f + INERT seam
    include("unit/test_wpbr.jl")           # WPBR chunk 0: BRANN RNG + brin.f keyword reader + BRINIT defaults bit-exact vs pristine wpbr/*.f + INERT seam
    include("unit/test_wwpb.jl") # WWPB: BMIN block, BMRANN, defaults and the routines of one stand, against small Fortran drivers
    include("unit/test_insects_disabled.jl") # insect models without a host tree in the variant raise FVS11 and change nothing
    include("unit/test_insect_hosts.jl")     # data/insect_hosts.csv against FVS's own host tables; a model runs where the variant has a host tree
    include("unit/test_wwpb_ppin.jl")      # WWPB multi-stand option processor (wwpb/bmppin.f, all 40 options) + PPE GP option lists: parse state == live FVSppbmp_dmp BMPPIN dump byte-for-byte (10 master keyfiles)
    include("unit/test_wwpb_ppe_drv.jl")   # WWPB BMDRV routines consuming BMPPIN options (bmcwin/bmlite/bmobb/bmdfol/bmqmrt + bmpher/bmaph/bmpstc/bmdrgt/bmavg; QWINDTH/LIGHTN/OTHERBB/QDEFOL/QMORT/RPHERO/APHERO/SPRAY/VARYRAIN/WETSCORE): STATE INJECTION vs live FVSppbmp_sdmp, every call bit-exact + moves vs no-keyword control
    include("unit/test_wwpb_bmatct_multi.jl") # WWPB: bmatct.f, the dispersal between stands, against a Fortran driver
    include("unit/test_ppe_composite_oracle.jl") # PPE: composite yield table (cmadds.f, cmprt2.f) from the stand tables of 2014
    include("integration/test_ppe_harvest.jl") # PPE: hvsel.f against a Fortran driver; HVCCUT, label sets, RDACCESS records
    include("integration/test_ppe_harvest_lhvmxc.jl") # PPE MXHRVP LHVMXC max-contiguous-clearcut: SPCNTG contiguous-acreage bit-exact vs gfortran-16 driver-golden (spcntg.f + stubbed SPLAAR/SPNBBD) + hvsel! contiguous-acre veto
    include("integration/test_ppe_harvest_ihvext.jl") # PPE MXHRVP IHVEXT=1 external-selection rule (hvsel.f:167-175: skip priority<=0, EXACT off) bit-exact vs gfortran-16 driver-golden
    include("integration/test_ppe_landscape_runs.jl") # PPE: run_landscape on 44 master keyword files (every master keyword), report line by line vs the EC program of 2014; neighbour density in KT/SO/IE/BM/CI; external selection; stands split by events with root disease and fire
    include("integration/test_ppe_beetle_runs.jl")    # PPE: run_landscape with the Westwide Pine Beetle in BM: .bml/.bmc/summary/SVS of drv/ and the BMIN tables, text and DATABASE, vs FVSppbmp
    include("integration/test_ppe_landscape_dbs.jl")  # PPE: DATABASE tables of a one-stand landscape run == those of run_keyfile; a split stand under one case
    include("unit/test_climate_spcalib.jl") # Climate-FVS SPCALIB first-cycle presence-calibration (clmorts.f chunk C): PP ViabMort series bit-exact vs oracle FVS_Climate (present low-viability species no longer over-die early)
    include("unit/test_climate_dbs.jl")     # FVS_Climate DBS table (dbsclsum.f, CLIMREDB): climate_report + write_dbs_climate! — Viability/ViabMort bit-exact vs FVSie_clean, BA/TPA/etc cornered on the OLDRN straddle
    include("unit/test_clim_iet_multistand.jl")   # clim_iet 4-stand keyfile vs live: MGMTID, cuts.f:1532 trivial-remainder cut, esplt2.f IPTIDS nonstockable point
    include("unit/test_climate_mortmult2.jl") # Climate MORTMULT field 4 = CLMRTMLT2 (clmorts.f:223/237): the SPMORT2/DMORT transfer-distance-mortality multiplier — dClimMort doubling bit-exact vs FVSie_clean (0.20628→0.41256), field4=1.0 inert
    include("unit/test_climate_west.jl")    # Climate-FVS western wiring (#252): UT/EC .sum + FVS_Climate exact, KT/OP climate columns exact vs live; AK exclim stubs ⇒ CLIMATE inert
    include("unit/test_dm_dbs.jl")          # FVS_DM_Stnd_Sum/Spp_Sum DBS tables (dbsmis.f, MISRPTS): mistletoe_report + write_dbs_dm_* — cyc0 bit-exact vs FVSie_clean .out (all columns incl DM mortality)
    include("unit/test_mistmult.jl")        # MISTMULT DM spread-probability multipliers (misin.f opt 1: YPLMLT/YNGMLT → cr_mistoe!/ie_mistoe!): mult=1.0 byte-identical (RNG-safe), cyc0 bit-exact vs FVScr_clean, inc=2.0 signed delta matches oracle (cyc1+ cornered on the DM-report AUTOES-regen projection straddle)
    include("unit/test_mistpinf.jl")        # MISTPINF forced initial DM infection (misin.f opt 10 → misinf.f MISINF, activity 2006 + MISRAN JRAN LCG): no-card byte-identical (RNG-safe), LEVEL=1 introduction cycle bit-exact vs FVScr_clean (all 3 methods), out-of-range cards rejected; LEVEL>1/partial-prop cornered on the central-record-DMR / tripled-treelist round-robin gap
    include("unit/test_open_keyword.jl")    # OPEN/CLOSE unit binding (keyopn.f/myopen.f) + TREEDATA ISTDAT unit and intree.f base-.tre fallback: 6 cases (FVS04 paths, UNBLNK, case-sensitive KCP, CLOSE) vs FVScr_up
    include("unit/test_opcycl_pre_inventory.jl")   # OPCYCL: activities dated before the inventory year run in cycle 1 (THINBBA/PLANT/SIMFIRE 2015 on a 2022 stand + cycle-number control) vs FVSop_up
    include("integration/test_d38_r9ht.jl")   # D38: the two SN FIA stands that SIGFPE'd FPE-trapping FVS in r9ht (short trees) run bit-exact vs strict FVSsn_up, 10 cycles (Summary + TreeList SHA-1)
    include("integration/test_cwcalc_bafloor.jl")   # vie/cwcalc.f BAREA floor (BA<=1 => 1) in the CR/CA crown-width kernels: sparse stand + post-fire dead records vs FVScr_up (TreeList SHA-256)
    include("integration/test_cr_r2woodland.jl")    # r2oldv.f `(…)**3.` = powf(X,3.0) in the CR/EM region-2 woodland volumes: Black Hills forest 207 vs FVScr_up (TreeList/Summary SHA-256)
    include("integration/test_em_metric.jl")        # metric/base/evldx.f (ON/BC): slot conversions, literal-constant IRC=2, metric function bounds/results, FFE FIRE vars + stale RFINAL vs FVS{on,bc,ls}_up
    include("unit/test_rd_dbs.jl")          # FVS_RD_Sum DBS table (dbsrd.f DBSRD1, RDSUM+RRDOUT): rd_sum_report (rdpr.f aggregation) — LIVE-oracle vs FVSkt_clean, ALL 20 cols (Ave_Pct_Root_Inf=PRINF + New_Inf_Prp_Ins/Exp/Tot=CORINF/EXPINF) BIT-EXACT at inventory+first projected cycle, cornered later (#206 WRD growth+spread straddle)
    include("unit/test_rd_det_dbs.jl")      # FVS_RD_Det DBS table (dbsrd.f DBSRD2, RDDETAIL+RRDOUT): rd_det_report (rddout.f RDPSRT→PCTILE→RDDST per-species percentile DBH) — LIVE-oracle vs FVSkt_clean, 1990 inventory row BIT-EXACT (102/102) + aggregates cornered (#206 WRD growth straddle; DBH-percentile cols amplify it)
    include("unit/test_canprofile_dbs.jl")  # FVS_CanProfile DBS table (dbsfmcanpr.f, CANFPROF): canopy_crfill + write_dbs_canprofile! — cyc0 profile bit-exact vs FVScr_clean (PRE-growth collection), multi-cycle cornered
    include("unit/test_strclass_dbs.jl")    # FVS_StrClass DBS table (dbsstrclass.f, STRCLSDB): structure_report + write_dbs_strclass! — cyc0 all-43-col bit-exact vs FVSoc_clean (+OC oc_cwcalc _ss_strata fix), later cycles cornered
    include("unit/test_calibstats_dbs.jl")  # FVS_CalibStats DBS table (dbscalib.f, CALBSTDB): captured DGSCOR calib stats + write_dbs_calibstats! — all 9 cols bit-exact vs FVScr_clean (WF/ES)
    include("unit/test_inv_stats_regen_ingrow_dbs.jl")  # FVS_Stats_Stand/Species (STATS+INVSTATS, stats.f→dbsstats.f) + FVS_Regen_Ingrow (REGREPTS, estab.f:258→dbsingrow.f) — exact vs live IE/AK/SN/NE goldens
    include("unit/test_oc_treelist_dg.jl")  # FVS_TreeList DG/HtG for OC: ORGANON clobbered diam_growth/ht_growth (0 on projected cycles); shared apply-loop now skips OC + keeps the increment (.sum-inert)
    include("unit/test_op_treelist_dg.jl")  # FVS_TreeList DG/HtG for OP: sibling ORGANON (cooperating driver) — confirms OP has NO OC-style clobber, live-tree DG/HtG bit-exact vs FVSop_clean
    include("unit/test_oc_snag_recruit.jl") # OC FFE snag pool: mortality!(::OregonCoast) was a no-op ⇒ ongoing ORGANON mortality never booked as snags; now books t.mort_pa (1998 SnagSum bit-exact vs FVSoc_clean 92.99)
    include("unit/test_oc_crown_change.jl") # OC FVS-native (IORG=0) crown-ratio CHANGE (oc/crown.f rank-Weibull): crown_ratio_update!(::OregonCoast) was a no-op ⇒ IORG=0 crowns frozen ⇒ LP height under-grew ~0.15 ft/cyc; now LP tree1 crown 35→53 + HT bit-exact vs FVSoc_clean all 10 cyc
    include("unit/test_ws_crwidth.jl")      # WS FVS_TreeList CrWidth via R5CRWD (ws_r5crwd) — R5 skips forest-BF ⇒ per-tree bit-exact (29/29 vs FVSws_clean), the 8th variant wired past the eastern 0.5 default
    include("unit/test_ca_crwidth.jl")      # CA FVS_TreeList CrWidth via ca_cwcalc + folded forest-610 BF (SP/LP/PP) — 29/29 bit-exact vs FVSca_clean, INERT on cat01_ffe .sum; 9th variant wired
    include("unit/test_bm_crwidth.jl")     # BM CRWDTH: faithful cwcalc.f BMMAP + per-forest R6 BF (national library) — TreeList 1261/1261 cyc0, COVER 120/120, THINCC PREM bit-exact vs FVSbm_g16
    include("unit/test_so_crwidth.jl")     # SO FVS_TreeList CrWidth: so_cwcalc forest-601 BF (present) + Hopkins-index fix (grinit lat/lon 42/121 default, init.jl _grinit_location!) — 33/33 vs FVSso_clean, 11th variant
    include("unit/test_nc_crwidth.jl")     # NC/Klamath FVS_TreeList CrWidth via R5CRWD reuse (nc_r5crwd→ws_r5crwd, NC→WS FIA map) — forest 505 R5, 29/29 vs FVSnc_clean, 12th variant
    include("unit/test_nc_mortality.jl")   # NC/Klamath NWCMRT density-mortality distribution (nc/nwcmrt.f) — percentile/tolerance concentration + QMD loop; fixes mature over-max-SDI TPA ~3× under-kill
    include("unit/test_nc_smalltree_crown.jl")  # NC/Klamath small-tree growth cascade (nc/htgr5.f CR scale + floor; nc/dubscr.f + LSTART crown dub) — fixes extreme-dense >10k-TPA seedling self-thin under-kill
    include("unit/test_nc_r6_volume.jl")   # NC/Klamath Region-6 (SISKIYOU IFOR 4) VEQNNC fix: westside Flewelling F06FW2W202 DF + INGY + Behre 616BEHW — fixes large-tree total-cubic over-prediction (+30% at D=54) vs FVSnc_g16 forest 611
    include("unit/test_wc_fia_volume.jl")    # WC FIA volume: VOLEQ by forest (voleqdef R6_EQN/R7_EQN table), broken-top NORMHT+CFTOPK/BFTOPK, all WCMAP crown-width eqns + R6 BF — cycle-0 treelist vs FVSwc_g16 (4 stands)
    include("unit/test_blm_pn_volume.jl")    # NVEL BLMVOL (WC 708-711, PN 708/709/712) + PN VOLEQ by forest/merch specs/cwcalc + NVB broken tops (PN RA, CR region 3) — cycle-0 treelist vs FVSwc/pn/cr live (13 stands)
    include("unit/test_nc_r7_blmvol.jl")   # NC/Klamath Region-7 (HOOPA IFOR 5, forest 705) VEQNNC fix: NVEL BLMVOL Behre-hyperbola BLM taper (blmtap.f) B00BEHW/B01BEHW — fixes cyc0 TCuFt +16-22% / BdFt −8-23% vs FVSnc_g16 forest 705 (57 stands)
    include("unit/test_westside_volume.jl") # NC/CA/SO/WS/EC cycle-0 per-tree volume vs live (westside-vol): R5HARV DVEST ANINT board + REAL precision + red alder/sequoia/VOL(7)≥0, profile.f NINT(TCVOL*10)*1E-1, CA VOLEQ by forest (518 R5, 710-712 BLMVOL), SO WJ/WB/AS Wykoff NORMHT dub, EC constant BARK1, CA R5CRWD/CAMAP CrWidth (24 stands)
    include("unit/test_ie_crwidth.jl")     # IE FVS_TreeList CrWidth via national cwcalc.f IEMAP dispatch (reuses EM forms + 8 IE codes) — 4399/4399 vs FVSie_clean, 13th variant
    include("unit/test_kt_crwidth.jl")     # KT FVS_TreeList CrWidth via national cwcalc.f KTMAP (= IEMAP[1:11]) → ie_cwcalc — 6132/6132 vs FVSkt_clean, 14th variant
    include("unit/test_ci_crwidth.jl")     # CI FVS_TreeList CrWidth via national cwcalc.f CIMAP (+4 codes 26305/01905/06405/47502) — 4000/4000 vs FVSci_clean, 15th variant
    include("unit/test_ci_regent_live.jl")  # CI REGENT/HTGF tripling/morts WK1/CRATET IND: 5 FIA stands, .sum rows + every 2029 FVS_TreeList record vs live FVSci_g16
    include("unit/test_tt_crwidth.jl")     # TT FVS_TreeList CrWidth via national cwcalc.f TTMAP (+4 codes 20205/09305/10805/31206) — 4000/4000 vs FVStt_clean, 16th variant
    include("unit/test_tt_mortality.jl")   # TT/Teton morts.f label-10 D10-recalibration self-thin loop (Zeide-SDI, like UT) — fixes dense conifer cyc1 self-thin under-fire (CN 388908802489998 2967→2682)
    include("unit/test_ut_crwidth.jl")     # UT FVS_TreeList CrWidth via national cwcalc.f UTMAP (+3 codes 01505/81402/10201) — 4000/4000 vs FVSut_clean, 17th variant
    include("unit/test_ut_mortality.jl")   # UT/Utah UTMRT density-mortality distribution (ut/utmrt.f) — percentile/tolerance concentration + QMD loop; fixes mature over-max-SDI TPA under-kill
    include("unit/test_pn_mortality.jl")   # PN/WC (vwc/morts.f ORGANON) habitat PV_CODE → PCOML KODTYP decode (pn/wc habtyp+pvref6+hbdecd) + SDIDEF(ISISP) seed; fixes dense over-max-SDI SDIMAX ~2× ⇒ TPA ~4× under-kill
    include("unit/test_ca_habitat.jl")     # CA (Wykoff-DDS) alpha plant-association PV_CODE → CA_PCOML KODTYP decode (ca habtyp+pvref6+hbdecd); fixes R6 SDIMAX 815→635 (CDH524/641→CDS511) density self-thin under-fire
    include("unit/test_so_habitat.jl")     # SO (Wykoff-DDS) alpha plant-association PV_CODE → SO_PCOML KODTYP decode (so habtyp+pvref6+hbdecd + ecocls PA SDImax seed); fixes non-default-PA SDIMAX (CWS313 285→810)
    include("unit/test_nc_habitat.jl")     # NC (Klamath Wykoff-DDS) alpha plant-association PV_CODE → NC_PCOML KODTYP decode + faithful nc/sitset.f ECOCLS PA SDImax seed + C6 fan; fixes R6 SDIMAX (default 720→815-fan, HTS221 830)
    include("unit/test_ec_fia_habitat.jl") # EC (EastCascades) FIA-DB PV_CODE decode (ec habtyp+pvref6+hbdecd) + omitted ec/sitset.f SDIDEF(ISEQ) seed; fixes FIA-stand SDIMAX (CDG131/626 uniform 331→530-fan) on the DB read path the keyword fix (70535053) never covered
    include("unit/test_east_sweep_mort.jl") # eastern FIA full-population re-sweep regression stands vs live .sum (morts.f IPASS loop: background pass must still run the QMD-convergence test)
    include("unit/test_readcord_west.jl")       # READCORD/LDCOR2 in NC/WC/CA/EC/PN/SO/OC/OP dgf (cor2_of, DGCONS tail, OP red alder) vs live upstream-1220
    include("unit/test_htdbh_inverse_band.jl")   # Curtis-Arney HT→DBH inverse: clamp only where upstream htdbh.f crashes (H-4.5 >= P2)
    include("unit/test_thinrden_boundary.jl")   # THINRDEN cuts.f DO 1100 boundary record (label 955 iterative RDCLS) + IND1/powf RDCLS + EFF default, vs live FVSsn_up
    include("unit/test_thinrdsl.jl")            # THINRDSL (ICFLAG 16) + THINPT attribute 6 SILVAH RD thin (sdical.f RDCLS2/RDSLTR/SILFTY), SETPTHIN point map, BRDEN2/SILVAHFT, vs live FVSne_up
    include("unit/test_thin_species.jl")        # THIN* species field = SPDECD (alpha / index / SPGROUP / rejected), initre.f defaults + rejections, SPECPREF/SPLEAVE/SPGROUP decode, STAGE-SDI THINSDI loop — NE/SN/IE vs live
    include("unit/test_thinmist.jl")            # THINMIST (cuts.f ICFLAG 13 label 450, MISGET DMR) + MISTPREF (miscpf.f PRFMIS cut priority) — IE/UT/WC acting, NE/SN/CS inert, vs live
    include("unit/test_crown_zero_tpa.jl")      # crown.f DO 60 has no PROB guard: zero-TPA (just-killed) records still get the crown update — IE Climate FVS_TreeList vs live
    include("unit/test_treeid.jl")              # FVS_TreeList TreeId: .tre ids read with BLANK=NULL (T1,I7 default TREEFMT) + ES/CM I6.6 overflow — vs live FVSem_up
    include("unit/test_dense_morts_ncut.jl") # NC/UT morts.f T>35000 clamp + no early IPASS exit on a background pass: synthetic dense stand vs live FVSnc_g16/FVSut_g16
    include("unit/test_ca_so_forkod_crash.jl") # CA/SO forest-index-overflow SIGSEGV: ca/so forkod.f "FOREST MAPPING CORRECTION" (CA 518→IFOR5, SO 514→4/702→8) remaps IFOR into the 1..10 array range; + SO WB(16) small-tree t.plot_id/point_ccf field fix. 3 previously-crashing FIA stands run end-to-end
    include("unit/test_forkod_default.jl")     # forkod.f KODFOR→IFOR vs a 346-code table extracted from the Fortran: not-found keeps grinit IFOR (was forced 1), CA/OC/SO BIA reservation codes
    include("unit/test_ak_crwidth.jl")     # AK FVS_TreeList CrWidth via national cwcalc.f AKMAP (+ '08' form _cw08 + R10 codes) — 3200/3200 vs FVSak_clean, 18th variant
    include("unit/test_ak_port.jl")        # AK ak/estab.f + esgent/regent (HTCALC small-tree growth) PLANT stand vs live FVSak_g16
    include("unit/test_sdichk_order.jl")   # SDICHK last in CRATET (all variants): over-dense BM/SN inventory crown dub vs live
    include("unit/test_bm_resid.jl")       # BM tiered residual fixes vs live FVSbm_g16 (record-exact FVS_TreeList)
    include("unit/test_bc_crwidth.jl")
    include("unit/test_metric_dbs.jl")      # #259: BC/ON metric DBS tables (Summary/TreeList/CutList/ATRTList *_Metric, East naming for ON) vs live FVSbc_clean/FVSon_g16
    include("unit/test_bc_brokentop.jl")    # BC TREFMT (bc/blkdat.f metric layout) + broken-top NORMHT volume (bc/vols.f:137) vs FVSbc_clean     # BC FVS_TreeList CrWidth via national cwcalc.f BCMAP (0 new codes; metric) — log-forms bit-exact vs FVSbc_clean, 19th (final western) variant
    include("unit/test_lpmpb.jl")          # LPMPB: COLDBH/COLIND/COLMOD/COLMRT/MPBER Cole rate-of-loss core + MPRANN seed 55329 bit-exact vs relinked FVSie_lpmpb g16 + gated MPBCUP mortality seam
    include("unit/test_lpopdy_chain.jl")   # LPMPB LPOPDY: BETIN/GARBEL/SURFCE/MPBMOD epidemic chain bit-exact vs FVSie_lpmpb (golden fixtures)
    include("unit/test_lpmpb_damage.jl")   # LPMPB INVMORT: treelist MPB damage-code GREINF, cycle-1 mortality delta vs FVSie_lpmpb
    include("unit/test_wsbwe.jl")          # WSBWE beachhead: BWERAN RNG seed 55329 bit-exact vs pristine wsbwe/bweran.f + WSBW keyword reader (keywds.f opt 8) + INERT seam
    include("unit/test_em_regent_dk.jl")   # EM regent: CRVAR/UTVAR small-tree height→diameter DK model (inverse-Wykoff HD) — dense aspen/cottonwood under-growth fix
    include("unit/test_kt_ktt01_live.jl")   # KT ktt01 every .sum row == live FVSkt (height dub, REGENT, crown, KTFCTR)
    include("unit/test_vol_start_bark.jl")  # vols.f:150-151 start-of-cycle BARK for merch tops (CR PP 300FW2W122 + UT 402MATW122 FIA stands vs live, every .sum column exact)
    include("unit/test_ind_lifecycle.jl")   # cycle-0 AVHT40/DENSE walk CRATET's IND in every variant (CR + EC FIA stands vs live, every .sum column exact)
    include("unit/test_pn_pnt01_live.jl")   # PN pnt01 non-volume .sum == live FVSpn (shared WC estab/esgent/regent/morts + PN data)
    include("unit/test_regcal_em_ie.jl")    # EM+IE LSTART REGCAL (small-tree HTG calibration) vs live per-species SUMS, all sub-models; EM 3-cycle .sum exact
    include("unit/test_regcal_west.jl")     # CR+UT+BM+NC LSTART REGCAL vs live per-species SUMS (all arms); BM 3-cycle .sum exact
    include("unit/test_cr_cyc1_heights.jl")  # CR cycle-1 heights vs live: FINDAG ABIRTH on CRATET-DENSE RELDEN; H30 HHE reset
    include("unit/test_em_wk1dub.jl")       # EM DO-220 WK1 dub from the post-COR (second) calibration DGF — calibrated added-species mortality G
    include("unit/test_em_autoes_tiered.jl") # EM AUTOES per record vs live FVSem_g16 tiered goldens: per-point PSLO/PASP topography for ESNSPE/ESPADV/ESPSUB/ESPXCS/ESADVH/ESSUBH (estab.f:474-479)
    include("unit/test_ie_resid_tiered.jl")  # IE per record vs live FVSie_g16 tiered goldens: KODFOR-region NVEL merch rules, AUTOES ingrowth PNN floor
    include("unit/test_west_shared_tiered.jl") # western shared fixes per record vs live western tiered goldens (TT/UT FMCROWW route, bare-stand COVINI, …)
    include("unit/test_west_kcwa_tiered.jl")  # KT/WS/CA/AK fixes vs live tiered goldens (KT glibc, REGENT copies, CCF/PCT order, BKRAT, MORTMULT, CA/WS FFE, DMFLAG)
    include("unit/test_ocopon_tiered.jl")     # OC/OP/ON vs live tiered goldens: ORGANON DGCALIB/CALIB decay/STOR/RVARS, OC DGDRIV calibration + mistletoe + REGENT, OP dgf.f/glibc
    include("unit/test_ontario_regent.jl")    # ON ONSTHG small-tree height + REGENT on a sub-12cm stand vs FVSon_g16
    include("unit/test_tt_regent_dg_blend.jl")# TT REGENT XMIN/XMAX DATA + DG-not-blended coupling
    include("unit/test_west_tail.jl")         # western tail round 1: post-activity fuel models, SO activity fuels, WS snags (vs live)
    include("unit/test_west_tail2.jl")        # western tail round 2: all-dead crown dub, BC TVOLI, estab GENTIM (vs live)
    include("unit/test_ocop_timeint10.jl")    # OC/OP at TIMEINT 10 (FINT≠5) vs live FVS{oc,op}_tiered: every .sum row + DBS table (19 stand/regime cases)
    include("unit/test_bc_port_live.jl")      # BC FFE / taper volume / DB plot id / NEWSI+DMCW / … vs the live BC tiered goldens (FVSbc_dbfix)
    include("unit/test_ffe_fmcrowe_west.jl") # FFE FMCROWE on a western variant (EM aspen): eastern-only small-tree bole/LILPCE terms off, REAL*4 SG/EXP/LOG/**/TAN/ATAN — CROWNW bit-exact vs FVSem_g16
    include("unit/test_core_resid.jl")      # CORE (IE/EM/SN) tiered residual fixes vs live FVS{ie,em,sn}_g16 goldens: EM DVE dead KLASS + CFTOPK, FMPOFL CWD2B head, …
    include("unit/test_sn_resid_tiered.jl")  # SN per record vs live FVSsn_g16 tiered goldens: RDPSRT crown ISORT, REAL*4 height dub / HTCALC age / HTDBH inverse, dense.f IND1 QMD, ptbal.f WK5 point BAL
    include("unit/test_cover.jl")          # COVER beachhead: CVCW crown-area (CRAREA=Σ CRWDTH²·PROB·0.785398) dump-replay bit-exact vs FVSem_g16 (report-only extension)
    include("unit/test_cvbcal.jl")         # COVER shrub CALIBRATION (cvbcal.f): BHTCF/BPCCF by-layer (SHRBLAYR) + by-species (SHRUBHT/SHRUBPC) correction factors + apply, Float32-hex dump-replay bit-exact vs FVSem_g16
    include("unit/test_ppe_sort.jl")       # PPE PPBASE C11SRT/C26SRT/CH8SRT character index QuickerSort (master stand ordering) — bit-exact vs gfortran-16 golden (recovered PPE source)
    include("unit/test_ppe_search.jl")     # PPE PPBASE C26BSR/CH8BSR/SPBSRX keyed binary search — bit-exact vs gfortran-16 golden
    include("unit/test_ppe_hxindx.jl")     # PPE PPBASE HXINDX hexagonal neighbor indexing — bit-exact vs gfortran-16 golden (Float32-sqrt boundaries)
    include("unit/test_ppe_spatial.jl")    # PPE: neighbours and shared borders (spnbbd.f, spnbex.f, splaar.f) of 60 random maps vs the 2014 routines (spnb_drv.f)
    include("unit/test_ppe_add1.jl")       # PPE PPBASE ADD1 internal-stand-number digit increment — bit-exact vs gfortran-16 golden
    include("unit/test_ontario.jl")        # ON (Ontario) beachhead: Penner large-tree DGF (annual diameter-increment, on/dgf.f) dump-replay bit-exact vs FVSon_g16
    include("unit/test_ontario_dgf_wired.jl")# ON: engine-WIRED dgf! (stand-context assembly + on_bratio + leftover-BARK DDS) WK2 bit-exact vs production FVSon_g16 on ont01 cyc0
    include("unit/test_ontario_growth_wired.jl")# ON: runnable growth — species table+translation (reader) + coefficients(::Ontario) standalone + DDS→DG on_bratio branch (d_ib/DDS/WKI) bit-exact vs FVSon_wkidump
    include("unit/test_ontario_htg.jl")    # ON: large-tree height growth (htgf.f/htont.f Penner diameter-height) — shipped height_growth!(::Ontario) per-tree HTG + HTONT bit-exact vs instrumented FVSon_g16 on ont01
    include("unit/test_ontario_volume.jl") # ON: per-tree volume (vols.f/varvol.f METHC=8 + volont.f ZAK/HONER + Mowraski cull) GTV/GMV/NMV + on_tree_age dump-replay bit-exact vs FVSon_g16
    include("unit/test_ontario_ccf.jl")    # ON: open-grown crown width (cwcalc.f) all species + stand CCF 1895 + FORTYP/size/stock classes vs FVSon_g16 (ont01 cyc0)
    include("unit/test_ontario_allspecies_dgf.jl")   # ON full-port: Penner large-tree DGF (on_penner_dds) bit-exact across ALL 72 species vs FVSon_g16 (72-tree ont_all stand)
    include("unit/test_ontario_allspecies_htg.jl")   # ON full-port: Penner diameter-height (on_htont) bit-exact across ALL 72 species vs FVSon_htdump
    include("unit/test_ontario_allspecies_vol.jl")   # ON full-port: cubic volume (on_zakvol/on_honer) bit-exact across ALL 72 species vs FVSon_voldump
    include("unit/test_ontario_allspecies_cw.jl")    # ON full-port: open-grown crown width (on_open_crown_width) bit-exact across ALL 72 species vs FVSon_cwdump (fixes CCF)
    include("unit/test_ontario_allspecies_mow.jl")   # ON full-port: Mowraski net-merch cull (on_mowraski) bit-exact across ALL 72 species vs FVSon_mowdump
    include("unit/test_ontario_missing_height.jl")  # ON full-port: missing/broken-top height dub crash fix (_on_htdbh_height) + bit-exact volume vs FVSon_g16
    include("unit/test_ontario_database_reader.jl") # ON DATABASE reader: metric cm->in/m->ft conversion (was BC-only gate; ON DB was ~2.5x off)
    include("unit/test_ontario_db_path_equiv.jl")   # ON DATABASE-read path == inline `.tre` path on the REAL ON DB (FVSDataHardwood.db, LD3001, 94 trees): tree ingestion bit-exact + stand attrs + blank-ELEVFT fallback (oracle DB-path blocked: gcc-16 dbstreesin segfault, gcc-15 unavailable)
    include("unit/test_ontario_cycle1_live.jl")      # ON growth cycle 1 per record vs LIVE FVSon_g16: ont01 TreeList (DG incl. TRIPLE copies, TPH/MortPH, DBH, Ht/HtG, TCuM/MCuM/CCum) + .sum rows of ont01/ont_all/ont_lite/ont_mh/ont_sm
    include("unit/test_ontario_multicycle_live.jl")  # ON 5-cycle projections vs LIVE FVSon_g16: .sum rows of 6 fixture stands + ont_all per-record TreeList (TPH/MortPH/DBH/Ht) + metric keyword THIN decode
    include("unit/test_ontario_thin_sprout_live.jl") # ON thinning + stump sprouting vs LIVE FVSon_g16: REGENT copies, ESUCKR sprouts, CUTS-entry TREDEL, SPESRT, DO-1700 cuts pass, per record + .sum
    include("unit/test_ontario_db_live.jl")          # ON DATABASE stand (FVSDataHardwood.db LD3001, TIMEINT 5) vs LIVE FVSon_g16: metric design factors, SITE_INDEX, FORKOD, gradd DG FINT scaling, canonical 10-cycle .sum
    include("unit/test_ontario_big_live.jl")         # ON ~1000-record stands vs LIVE FVSon_g16: MAXTRE=6000 tripling guard, VARMRT exhaustion (WK2+PROB), LTRIP on the pre-CUTS ITRN
    include("unit/test_variant_maxtre_live.jl")      # per-variant MAXTRE (PRGPRM.F77) vs live: BC 4000 tripling guard, OC/OP 2000 dead-record TreeIndex
    include("unit/test_escprs_triggers_live.jl")     # ESCPRS triggers: esnutr.f:391 (T1) + per-plot ESTAB room check estab.f:1184 (T2, incl. RD MXRR=1500 + RDCMPR) vs live
    include("unit/test_bc_htdub_live.jl")            # BC missing-height dub (cratet.f Wykoff, htgf.f HTCONS V3 HT1/HT2) vs live FVSbc_clean
    include("unit/test_bc_db_live.jl")               # BC DATABASE stand (SkyRanch-Control) vs live: metric BAF/INV_PLOT_SIZE/BRK_DBH, raw TREE_COUNT, IPTINV=IPTKNT
    include("unit/test_timeint5_live.jl")            # TIMEINT 5 in YR=10 variants (PN/EC/WC/BM/CI) vs live: gradd.f DG rescale after GRINCR
    include("unit/test_west_estab_live.jl")          # western PLANT establishment (SO/WS/CA/NC) vs live: tables, ESSUBH, ESGENT
    include("integration/test_plant_midcycle.jl")    # planting inside a 10-year cycle, every variant vs live
    include("unit/test_west_smhtgf_live.jl")         # CA/WS SMHTGF in expf/logf/powf + statement order vs live
    include("unit/test_kt_grinit_defaults.jl")       # KT grinit.f SLOPE 30% / ASPECT 45° defaults (FIA stands without them)
    include("unit/test_west_sprout_live.jl")         # PN/WC/CA/WS/AK ESUCKR sprout tables vs live (was KeyError :essprt_fsp)
    include("unit/test_west_ffe_crash_live.jl")      # EC/NC/CA/WS FFE salvage/SIMFIRE crash cases vs live .sum
    include("unit/test_west_fortyp_live.jl")         # FORTYP California mixed-conifer test + R5 grinit TLAT/TLONG (wst01/nct01) vs live
    include("unit/test_dvee_volume.jl")    # R9 Gevorkiantz DVEE kernels (R9_EQN, R9_MHTS, board tables)
    include("unit/test_ie_estock.jl")      # #143: IE AUTOES ESTOCK P(stocking) vs live FVSie
    include("unit/test_ie_esb_inventory.jl")# D1: IE/EM AUTOES ESB1 inventory-BAAOLD freeze (ESFLTR) + continuation reuse — post-thin re-stocking sign flip vs FVS{ie,em}_g16
    include("unit/test_oc_organon_setup.jl")# C2: OC ORGANON PREPARE calibration (TMPCAL) vs live FVSoc
    include("unit/test_op_organon_nwo.jl") # OP ORGANON NWO engine (DG/HG/CR/MORT + PREPARE ACALIB) vs live FVSop
    include("unit/test_op_native_growth.jl") # OP FVS-native large-tree DGF/HTGF (non-ORGANON species) vs live FVSop
    include("unit/test_op_site_and_volume.jl") # OP site-index fan + BLM Behre volume (chunk 2) vs live FVSop
    include("unit/test_op_multicycle_sum.jl") # OP end-to-end multi-cycle .sum (growth+total-cubic bit-exact, merch cornered) vs relinked FVSop_clean
    include("unit/test_oc_regent_smtree.jl") # OC REGENT small-tree height (smhtgf.f) — seedling +7ft bug fixed, vs live FVSoc_clean
    include("integration/test_op_native_mortality_rip.jl") # OP no-big-6 FVS-native RIP mortality (morts.f BM0..5 + Gould-Harrington) vs FVSop_clean
    include("integration/test_svs_chunk0.jl") # SVS chunk 0: cyc0 .svs object list bit-exact vs live FVSkt
    include("integration/test_svs_multicycle.jl") # SVS multi-cycle: end-of-projection + begin-cycle pictures vs live FVSkt
    include("integration/test_svs_snag.jl") # SVS mortality→snag: standing-dead aging + display bit-exact vs live FVSkt
    include("integration/test_svs_engine.jl") # SVS driven by run_keyfile: every .svs/index/.grd byte-identical to FVSkt/FVSie_up
    include("integration/test_svs_variants.jl") # SVS for the other 22 variants (+ SO California, OP MXSVOB overflow): SHA-256 vs FVS<v>_up
    include("integration/test_cuts_cycle1.jl") # cycle-1 thin crown/mortality seeds + dated YARDLOSS (activity 203) vs FVSkt/FVSie_up .sum
    include("integration/test_thinauto.jl")    # THINAUTO: AUTSTK per build, ONTCUR(7) STOCK, YARDLOSS in force, vs FVS<v>_up (kt cr cs sn ie on)
    include("integration/test_cr_simfire1.jl")  # CR cycle-1 SIMFIRE: Black Hills PP crown group 25 + fuel-model snag BD on current height vs FVScr_up
    include("integration/test_treedata.jl")# C1: .tre parser vs Oracle A
    include("integration/test_keyword.jl") # C1: keyword lexer vs Oracle A
    include("integration/test_io_formats.jl")# C1b: CSV/format-agnostic round-trips
    include("integration/test_dbs_summary.jl")# C6: DBS FVS_Summary SQLite table vs Fortran
    include("integration/test_dbs_treelist.jl")# C6: DBS FVS_TreeList per-tree table
    include("integration/test_dbs_compute.jl") # C6: DBS FVS_Compute event-monitor vars table
    include("integration/test_dbs_max_ba.jl")  # FVS_STANDINIT MAX_BA/MAX_SDI ⇒ BAMAX+LBAMAX / SDIDEF vs strict oracle
    include("integration/test_dbs_invref.jl")  # C6: DBS FVS_InvReference per-species reference table
    include("integration/test_dbs_cutlist.jl") # C6: DBS FVS_CutList removed-record table
    include("integration/test_dbs_atrtlist.jl")   # FVS_ATRTList (dbsatrtls.f, PRTRLS(3) gating) + DSNOUT redefinition (dbsin.f:116-122), live-verified
    include("unit/test_list_ht2td.jl")          # FVS_TreeList/CutList Ht2TDCF/BF (HT2TD: fvsvol.f HT1PRD) vs live BM
    include("integration/test_econ_summary.jl") # C8: ECON FVS_EconSummary/HarvestValue vs live FVS (ECCALC/DBSECSUM)
    include("integration/test_init.jl")    # C2: keyword dispatch + tree loading
    include("integration/test_snt01.jl")
include("integration/test_net01.jl")   # C5: .sum cycle-0 bit-exact + cycle-1 tracking
include("integration/test_western_simfire.jl") # FFE: IE/EM Wykoff SIMFIRE crown-fire kill vs live (FMCROWW crown-biomass + FM10 RACT regression guard)
include("integration/test_cst01.jl")   # CS: cst01 cycle-0 stand columns bit-exact (GROSPC<1 path)
include("integration/test_lst01_ffe.jl")  # LS: FFE fire behavior (fmcfmd model 10 + fmmois) + fire mortality vs live FVSls
include("integration/test_lst01_estab.jl") # LS: BARE-plant establishment stand BIT-EXACT vs live FVSls (RAN-window fix)
include("integration/test_lst01_fire_sprout.jl") # LS: post-fire stump sprouting (fmkill.f:80 fire-kill→ESTUMP→ESUCKR) vs live FVSls
include("integration/test_allspecies.jl")# CS+NE+SN+LS: all-species coverage vs live (per-species coefficient rows; caught the BW crown-width gap)
include("integration/test_canonical_multistand.jl")# SN/NE/CS/LS: full reference multi-stand scenarios (thin/shelterwood/fire/plant) vs live
include("integration/test_ls_sitesweep.jl")# LS: site-productivity sweep — deterministic growth bit-exact across site indices vs live
include("integration/test_r8clark_special.jl")# D7: R8 Clark COEFFSO%DIB17 cypress/green-ash merch volume vs live FVSsn
include("integration/test_simfire_schedule.jl")# D9: SIMFIRE date/cycle default + multiple-fire scheduling vs live FVSsn
include("integration/test_compress_tripling.jl")# COMPRESS still triples its own cycle (merch volume) vs live FVSsn
include("integration/test_r8_intl_board.jl")# D11: R8 International 1/4in board feet for GW-JF/Ouachita/Ozark forests vs live FVSsn
    include("integration/test_multicycle.jl")# C3/C4/C5: multi-cycle regression vs oracle golden
    include("integration/test_tiered_east.jl")   # CS/LS/NE/ON/OC/OP fixes vs live tiered goldens
    include("integration/test_em_bare_ingrowth.jl")  # EM bare-stand AUTOES ingrowth (EZCRUISE INADV=1)
    include("integration/test_tiered.jl")    # TIERED fast tier: variants × regimes × outputs vs committed live-oracle goldens (test/harness/tiered/README.md)
    include("integration/test_cuts_coverage.jl")# C3: CUTS keyword coverage + gap tracker (decision flow)
    include("integration/test_regen_coverage.jl")# C4: regen/ESTAB coverage + gap tracker (bare stands)
    include("integration/test_fortbragg_coverage.jl")# C5: Fort Bragg (forest 701) KODFOR remap → nonzero volume
    include("integration/test_multistand.jl")# C2/C8: multi-stand driver (each_stand) — TREFMT persist + default INTREE
    include("integration/test_hcor_calib.jl")# C3: REGENT small-tree HCOR calibration vs Fortran
    include("integration/test_multipliers.jl")# C3: growth/mortality keyword multipliers (BAIMULT/HTGMULT/MORTMULT) vs Fortran
    include("integration/test_treeszcp.jl")   # C3: per-species size cap (TREESZCP/SIZCAP) vs Fortran
    include("integration/test_fix_scalers.jl") # C3: FIXDG/FIXHTG one-shot growth scalers vs Fortran
    include("integration/test_htgstp.jl")      # C4: HTGSTOP/TOPKILL top-damage events vs Fortran
    include("integration/test_fixmort.jl")     # C4: FIXMORT forced-mortality override vs Fortran
    include("integration/test_crnmult.jl")     # C3: CRNMULT crown-ratio-change multiplier vs Fortran
    include("integration/test_spgroup.jl")     # C2: SPGROUP species groups (ISPCC<0 refs) vs Fortran
    include("integration/test_tripling.jl")    # C3: NOTRIPLE/NUMTRIP tripling control (ICL4) vs Fortran
    include("integration/test_timeint.jl")     # C3: TIMEINT cycle calendar (period scaling) vs Fortran
    include("integration/test_compute.jl")     # C4: COMPUTE event-monitor user variables vs Fortran
    include("integration/test_volume_override.jl")# C5: VOLUME merch-standard override (DBHMIN gate) vs Fortran
    include("integration/test_mcdefect.jl")     # C5: MCDEFECT/BFDEFECT defect curves vs Fortran
    include("integration/test_pertree_defect.jl")# C5: per-tree DEFECT (damage-code) input vs Fortran
    include("integration/test_voleqnum.jl")     # C5: VOLEQNUM cubic volume-equation override vs Fortran
    include("integration/test_bfvolume.jl")     # C5: BFVOLUME board-foot override + Region-8 vs Fortran
    include("integration/test_minharv.jl")      # C3: MINHARV minimum-harvest cancel gate vs Fortran
    include("integration/test_spleave.jl")      # C3: SPLEAVE/LEAVESP leave-species-during-thin vs Fortran
    include("integration/test_fertiliz.jl")     # C3: FERTILIZE/FFERT fertilizer growth response vs Fortran
    include("integration/test_tcondmlt.jl")     # C3: TCONDMLT tree-condition cut weight vs Fortran
    include("integration/test_bc_dmntrd.jl")    # #196: BC NEWSPRED DMNTRD crown-third remap + tripling DMR carry
    include("integration/test_bc_dmtune.jl")    # BC NEWSPRED base model + DM tuning keywords (misin.f opts 13-30) vs live FVSbc_up
    include("integration/test_fm140.jl")       # scorch-height 140 F singularity (fmburn/fmpofl) + FMKILL sprout age + BC FMIN metric decode vs live/guarded oracles
    include("integration/test_tfixarea.jl")     # C2: TFIXAREA fixed-plot-area expansion vs Fortran
    include("integration/test_cuteff.jl")       # C3: CUTEFF default cutting efficiency vs Fortran
    include("integration/test_managed.jl")      # C3: MANAGED → DGF planted/managed growth term vs Fortran
    include("integration/test_bamax.jl")         # C3: BAMAX → SDImax self-thinning cap vs Fortran
    include("integration/test_sdimax.jl")     # C3/C4: SDIMAX per-species SDImax + PMSDIL/PMSDIU vs Fortran
    include("integration/test_rannseed.jl")   # RNG: RANNSEED reseed of the main stochastic stream vs Fortran
    include("integration/test_compress.jl")    # COMPRESS keyword recognition + scheduling (algorithm = chunk plan)
    include("integration/test_structure_stage.jl") # SSTAGE structural-stage class (1-6) vs Fortran
    include("integration/test_carbon.jl")          # Stand Carbon Report Jenkins live pools vs Fortran
    include("integration/test_fire.jl")            # FFE fire stand (SIMFIRE) end-to-end vs Fortran
    include("integration/test_growth.jl")       # GROWTH keyword recognition + param capture
    include("integration/test_dgstdev.jl")     # DGSCOR: DGSTDEV DGSD bound on stochastic DG variation vs Fortran
    include("integration/test_nocalib.jl")     # NOCALIB disable DG self-calibration (LDGCAL) vs Fortran
    include("integration/test_serlcorr.jl")    # DGSCOR: SERLCORR ARMA(1,1) phi/theta vs Fortran
    include("integration/test_resetage.jl")    # RESETAGE rebase stand age (resage.f) vs Fortran
    include("integration/test_sdicalc.jl")     # SDICALC SDI method (Zeide/Reineke) + thresholds vs Fortran
    include("integration/test_ccadj.jl")       # CCADJ (act 444): dispatched activity, .sum-inert without a cover consumer (SN)
    include("integration/test_cycleat.jl")      # CYCLEAT extra cycle boundary (non-uniform IY schedule) vs Fortran
    include("integration/test_readcor.jl")      # READCOR/REUSCOR growth-constant corrections (COR2/HCOR2/RCOR2) vs Fortran
    include("integration/test_setsite.jl")      # SETSITE scheduled mid-run site-index change (act 120) vs Fortran
    include("integration/test_nohtdreg.jl")     # NOHTDREG HT-DBH (LHTDRG) calibration: keyword control + invoke form vs strict oracle (SN/CS/LS/NE)
    include("integration/test_orgoff.jl")       # ORGANON ORGOFF (OC/OP FVS-native for every species) + op/morts.f PASS loop vs strict oracles
    include("integration/test_crnmult_oracle.jl")   # CRNMULT, 24 variants vs strict oracles (schedule replay, MISSCR-gated DUB FLAG, BC/ON cm)
    include("integration/test_bcv2sei.jl")  # BC V2 SEI recalibration (becset.f LLTDGOK/SEICON/JBECY/ITYPE → DGCONS/DGF/SEIMORT/MORCON/REGENT) vs FVSbc_up: 6 BEC/site stands, .sum + per-year SHA-256 of every FVS_TreeList_Metric column, 5 cycles
    include("integration/test_op_rwcal.jl")  # OP redwood LESTB DBH + LSTART small-tree HTG calibration (FVS27, FVS_CalibStats SM rows in IREF order, CALBSTAT FNMIN/NCALHT) vs FVSop_up: 7 cases, .sum + SHA-256 of TreeList/StrClass/CalibStats/Error
    include("integration/test_op_smc.jl")   # OP ORGANON SMC (ORGINFO 3: SMC tables, DG ADJ, PM DF form, CRNGROW CALIB(2), morts.f DF RIP override) + NWO F_H40 (WH HT40), clearcut thin/OSTORY gates: 32 cases vs FVSop_up (Summary + TreeList/CutList SHA-1)
    include("integration/test_kt_match.jl")  # estb MATCH tally (TALLY 1 >20 yr after inventory: PLPROB→NSTORE, ESPROB·NEWTPP/ITPP) + IPVEC/LBIRTH COMMON carried across stands vs FVSkt_up: .sum + SHA-256 of TreeList/Summary/Error
    include("integration/test_ci_r1vol.jl")  # CI region-1 Nez Perce (117): ci/sitset.f IREGN=KODFOR/100 ⇒ voleqdef.f R1_EQN (I00FW2W / 616BEHW / 102DVEW R1KEMP / 200DVEW R2OLDV) vs FVSci_up: .sum + full TreeList/Summary/InvReference/Carbon/SnagSum SHA-256, + forest 412 (grinit TLAT/TLONG Hopkins crown widths, dgf BAL order), WJ/MC D>=90 htgf CASE(14)/(15)
    include("integration/test_grinit_location.jl")  # grinit.f TLAT/TLONG/ELEV defaults on 18 western builds (blank-location keyword stands, Hopkins-index crown widths + elevation terms) + BM/CR blank-forest forkod defaults vs FVS<v>_up: TreeList/Summary SHA-256
    include("integration/test_oc_firemort.jl")  # OC multi-stand: non-tripling fire cycle MortPA = FMKILL WK2 MAX(MORTS,FIRKIL) + carried IPVEC vs FVSoc_up: .sum + SHA-256 of TreeList/Summary
    include("integration/test_orgvols.jl")      # ORGANON ORGVOLS/OSUCFVOL/OSUBFVOL volumes (OC SWO, OP NWO) vs strict oracles + fvs-17/fvs-20 guards
    include("integration/test_forkod_fvs03.jl")   # FORKOD FVS03 per variant + DBSERROR/DBSREFERENCE case, DSNOUT refusal/carry vs FVS{v}_up
    include("integration/test_forest_codes.jl")   # forest-code FORKOD/SITSET/volume paths (SN 701/905/908, KT 621, OP 800, SO 799 …) vs live .sum
    include("integration/test_mortmsb.jl")       # MORTMSB/MSBMRT alternate mature-stand-breakup mortality vs live FVS
    include("integration/test_sprout_table.jl")  # SPROUT per-species/DBH-range multiplier table (esuckr act 450) vs live FVS
    include("integration/test_estab_pccf.jl")     # regen crown ratio uses stand CCF (PCCF), not 0 — vs live FVS
    include("integration/test_estab_rng_d10.jl")  # D10: establishment :estab RNG stream (RAN window + WK6/NTALLY draws) vs live FVS
    include("integration/test_ie_addtrees.jl")    # ADDTREES (ESTAB opt 28, esaddt.f): external-regen bridge — writes .es1, runs CMDLN, reads back a .es2 activity block (OPRDAT) and schedules 430/431 into the validated PLANT path. Staged-read A/B vs live FVSie: bridge==direct PLANT keyword bit-exact (both sides) + null-bridge inert bit-exact (both sides)
    include("integration/test_addtrees_answer.jl")   # ADDTREES: empty, foreign and unfinished answer files, report vs FVSie_up
    include("integration/test_thinprsc_fragment_d14.jl")  # D14: THINPRSC residual≤0.0005 whole-tree deletion (cuts.f:1632) vs live FVS
    include("integration/test_thinprsc_kutnow.jl")  # THINPRSC NPS=2 KUTNOW selection (cuts.f:1108-1121) through DO 1100/1700 (TCUT, WK3) vs FVSie_up
    include("integration/test_mistmod.jl")
    include("integration/test_resweep.jl")  # rerun of the earlier sweeps' problem stands (12 variants), 7 stands live cannot finish, odd GROWTH/TIMEINT periods
    include("integration/test_fire_rng_restore_d15.jl")  # D15: FMEFF RANNGET/RANNPUT RNG save-restore (post-fire growth) vs live FVS
    include("integration/test_mcfdln.jl")       # C5: MCFDLN/BFFDLN form-model coefs (no Fortran oracle — FPE)
    include("unit/test_sprout.jl")              # ESUCKR-B: NSPREC/SPRTHT/ESSPRT sprout sub-routines + Wykoff DBH + cut-log
    include("unit/test_ut_sprout.jl")           # #155 UT stump-sprout: NSPREC/ESSPRT/SPRTHT CASE('UT') + ISPSPE gate + esuckr! aspen dispatch
    include("integration/test_sprout_regen.jl") # ESUCKR-C/D: stump-sprout regen generation loop vs live Fortran
    include("integration/test_thindbh_cycledate.jl") # cuts: blank-date THINDBH = cycle-number date (initre.f:1189)
    include("unit/test_fire_biomass.jl")        # FFE-F1/F2/F3: biomass, crown fuels, surface fuels
    include("unit/test_fire_effects.jl")        # FFE-F6: fire-caused mortality (FMEFF/FMBRKT)
    include("unit/test_fofem.jl")               # FOFEM soil heating: 258 calls of FVS's own C source, ignition and every input limit
    include("unit/test_rothermel.jl")           # FFE-F5: Rothermel surface fire behavior (FMFINT)
    include("unit/test_fmburn.jl")              # FFE-F5b: fire event driver (FMBURN/FMEFF) → kill TPA
    include("unit/test_carbon.jl")              # FFE-F8: standing live-tree carbon pools (FMCRBOUT)
    include("unit/test_fuel_decay.jl")          # FFE-F3: surface-fuel decay (FMCWD)
    include("unit/test_crown_lift.jl")          # FFE-F3: crown-lift rate X for down-wood additions (FMSDIT)
    include("unit/test_fmcmpr.jl")              # FMCMPR (fmcmpr.f) FFE merge on COMPRS/ESCPRS + EC fmcfmd slot-14 QMD read past ITRN, vs live FVS{sn,ls,ie,ec}_up
    include("unit/test_estab_specmult_htadj.jl")  # ESTAB-packet SPECMULT (XESMLT occ mult) + HTADJ (height adj) — activities 95/442, esnutr_opts!, occ-scaling
    include("integration/test_dvee.jl")    # R9 DVEE VOLUME/BFVOLUME METHC/METHB 5|9 (tables A-F, R9_EQN map, BFPFLG, HT2TD) + forkod geo / sitset ≤0 vs FVS{cs,ls,ne}_up
    include("integration/test_east_ulp.jl")   # eastern 1-ULP: essprt.f CS 52 / NE 81 left-to-right PREM*1./(…), cs/ne regent.f (D*BARK)**2.0 powf vs FVS{cs,ne}_up
    include("integration/test_westvol.jl") # western VOLUME/BFVOLUME per-species merch standards (NATCRS CF/BF calls, BFMIND/BFTOPD gates + clamp, CFTOPK/BFTOPK, BC CFVOL) vs FVS{v}_up
    include("integration/test_point_ba.jl")   # a point that a thinning has emptied has no basal area; CI, PN, WC against the corrected FVS
    include("integration/test_event_fire.jl")   # SIMFIRE and PILEBURN by a card, by an event before the cuts and by one behind them: one result; a list that cannot be computed: no fire
    include("integration/test_act_dates.jl")   # dates on keyword cards: 1-40 is a cycle number, any other a year (opexpn.f:40-44), vs live
    include("integration/test_addfile.jl")  # ADDFILE with a unit number vs FVSsn_up
    include("integration/test_kw_numeric.jl")  # ADDFILE with a unit number vs FVSsn_up
    include("integration/test_esopts.jl")  # SPECMULT/HTADJ dated 95/442 + PARMS, strp ESDRAW, SN/LS XMIN, ESPLT2 NPTIDS, dated MANAGED, ESRANSD, TT planted PP ESSUBH BAAA/LOAD vs FVS{ie,ut,ak,sn,ls,em,tt}_up
    include("integration/test_stagnation.jl")  # CR/TT/UT SDIMAX field 7 ISTAGF + DGF DSTAG (QMD/SDICAL RELSDI; LSTART IMC-7 dead) on DG/HTG vs FVS{ut,tt,cr}_up
    include("integration/test_dbssql.jl")  # DBS user SQL SQLIN/SQLOUT (dbsin.f 16/3, DBSIN_GETCMD, DBSEXECSQL, DBSPRSSQL, acts 101/102) vs FVSsn_up
    include("integration/test_dbs_timing.jl")  # DBS per-table write timing: dated SQLOUT snapshots of every table (phase 1/2, FMMAIN EVTSTV(IYR), stand 2) vs FVSsn_up/FVSie_up
    include("integration/test_database_cards_per_stand.jl")   # the table cards of DATABASE are valid for their own stand: the second stand of a run = alone
    include("unit/test_dbs_unusable.jl")       # a text file or a read-only folder as output database: the run goes on without tables
    include("integration/test_table_columns.jl")   # names, order and types of the columns of every FVS_* table vs FVS{v}_up; the FVS_BM_* tables vs their CREATE statements
    include("integration/test_dbsql.jl")   # StandSQL/TreeSQL: %token% substitution, empty queries, %Stand_CN%, GRINIT slope/aspect without a stand row vs FVS<v>_up
    include("integration/test_plotdata.jl")   # per-plot slope/aspect/habitat/topography/site prep: DB tree rows, TREEDATA field 2, PLOTINFO cards → ESPLT2 → ESTAB + FVS_Regen_HabType/SitePrep; SETSITE habitats (ITYPE 17) vs FVS<v>_up
    include("integration/test_tt_pp_height.jl")   # TT ponderosa pine under dense stands: no loss of height
    include("integration/test_report.jl")  # the whole main report (.out), line by line, vs live FVS{v}_up: 423 cases over 22 variants
    include("integration/test_regdb.jl")   # DBS FVS_Regen_SitePrep/HabType/Tally[_Metric]/Sprouts[_Metric] (ESTAB/ESUCKR reports) + FVS_Summary2[_Metric|_East_Metric] vs FVS{ie,em,kt,ci,ak,tt,ut,sn,ls,ne,cs,bc,on}_up
    include("unit/test_estab_minplots.jl")        # ESTAB-packet MINPLOTS (esin.f MINREP → DUPNPT plot replication) — parse+clamp + bit-exact DUPNPT-scaled ESAVE draw chain vs live FVSie
    include("unit/test_estab_stockadj.jl")   # STOCKADJ field-position fix (esin.f opt 13: field1=date/field2=mult, scheduled at activity 440) vs live FVSie echo
    include("unit/test_estab_mechprep.jl")        # ESTAB-packet MECHPREP/BURNPREP site prep (esetpr.f + estab.f:382-399 WK6 IPPREP sampler) — kernel + live IPPREP vs FVSie_estabdump
    include("unit/test_estab_passall.jl")         # ESTAB-packet PASSALL (esin.f opt 18 → CONFID → PASMAX excess-tree cap) — parse+clamp + es_pasmax_xcsmax kernel bit-exact vs live FVSie + WIRED end-to-end (cap moves TPA)
    include("unit/test_ie_estab_discrete.jl")     # IE discrete-establishment PASMAX cap wired into ie_autoes_tally (IE-gated): uncapped byte-identical + low PASMAX moves the tally
    include("unit/test_ie_estab_cohort_wk4.jl")   # IE AUTOES cohort HEIGHT-CLASS/WK4 partition (emit path): faithful 3-class split (advance 0.60 dominant / subsequent 0.20 / excess 0.00) locked vs FVSie_g16 DO 33/228; residual = #206 straddle (measured)
    include("unit/test_ie_default_prep.jl")       # IE DEFAULT site-prep (ESPREP) + per-plot PROB1 by IPREP on the bare dated-ESTAB tally — closes the 572→555 baseline (IE-gated; is_ie=false byte-identical)
    include("unit/test_ec_hbdecd_estab.jl")       # EC STDINFO alpha plant-association decode (ec/hbdecd.f → habitat 129/CWS222/GF/SI 103 vs FVSec_g16) + EC PLANT ESTAB path no longer KeyError-crashes (ec/blkdat XMIN/HHTMAX + ec/essubh SMHTGF)
    include("unit/test_ec_volume_topkill.jl")     # EC broken-top TOTAL-cubic CFTOPK trim (ect01 cyc0 bit-exact vs FVSec_g16; closed the TCuFt +2 corner via r4_topkill in the FW2 branch)
    include("unit/test_snag.jl")                # FFE-F7: snag falldown + decay dynamics (FMSFALL)
    include("unit/test_consumption.jl")         # FFE-F7/F8: fire fuel consumption + carbon release (FMCONS)
    include("unit/test_econ.jl")                # C8: ECON keyword block + log-graded harvest revenue (ecin.f / echarv.f)
    include("integration/test_econ_logs.jl")    # ECON per-log HRVRVN 4/5: ECVOL slots + ECHARV vs oracle, 38 cases / 22 variants (fixtures/econ_logs)
    include("integration/test_longrun.jl")# C4: COMCUP zero-PROB record deletion (long unthinned run)
    include("integration/test_event_monitor.jl")# C4: event monitor (IF/THEN/ENDIF) evaluator + firing
    include("integration/test_em_functions.jl") # event-monitor functions (ALGEVL register machine, EVLDX SUMSTAT/DBHDIST/STRSTAT/CCFSP/…, FMEVMON FFE functions, CLSPVIAB) + SPMCDBH/TREEBIO/ECON/PARMS/ORGANON vars vs FVS{v}_up: 27 cases (oc_org40/op_org40: dense big-6 stands past the HTFORTY 40-TPA cut; oc_h40w/op_h40w: a class ending at 40.5 TPA), .sum + SHA-256 of FVS_Compute/Summary/Error
    include("integration/test_kwfin_parms.jl")  # OPNEWC activity keywords plain + PARMS (FIXDG/FIXHTG/HTGSTOP/TOPKILL/FIXMORT/CRNMULT/RESETAGE/YARDLOSS/PRUNE/FIXCW/SETSITE/CCADJ/THINQFA/PRMFROST) vs FVS{sn,ak}_up + PARMS in FMIN/ESTAB: 48 cases, .sum + SHA-256 of every output table
    include("integration/test_kwfin_misc.jl")   # FFE/ESTAB/DM keywords outside their block ⇒ FVS01 (sn_offblk) + HABTYP FVS14/FVS03 order (ca/nc/so/oc/ws/bc) vs FVS{v}_up
    include("integration/test_growth_periods.jl")  # GROWTH measurement types/periods on an inventory with dead trees (IDG 0 with FINT 7 / FINTM 5, IDG 2), all 24 variants vs live: .sum + SHA-256 of every output table
    include("integration/test_insects.jl")  # DFB / MPB / WSBW DEFOL outbreaks (11 western variants) vs FVS with the insect models linked: .sum + SHA-256 of every output table
    include("integration/test_all_species.jl")       # stands with every species of a variant: fire, volume, OLDPCT, ORGANON with more than 2000 records, small snags
    include("integration/test_pilot_cases.jl")       # stands on which the pilot of the final sweep found a fault: a random mix of keywords each
    include("integration/test_insects_repaired.jl")  # tussock moth, beetle POPDYN, budworm GENDEFOL and SETPRBIO vs FVS with docs/patches/insects_*.patch: reports, text files and tables
    include("integration/test_kwfields.jl")    # MODTYPE / StandInit forest + model type, CLIMATE cards, COMPRESS, MORTMULT groups, INPFILE type, SNAGCLAS/SNAGOUT, MISTPRT vs FVS{v}_up
    include("integration/test_kwmethods.jl")    # SDICALC / PARMS / slot carry-over / metric tables / COVER vs FVS{v}_up
    include("unit/test_metric_cards.jl")          # the table of units of the cards of BC and ON: names and factors
    include("integration/test_short_parms_lists.jl")  # every keyword that takes PARMS( ): short list = card with blank fields = full list
    include("integration/test_metric_cards.jl")   # cards of BC and ON whose units FVS gets wrong: card = PARMS( ) = sibling card = repaired reference
    include("integration/test_repairs1230.jl")   # faults of FVS (economics, growth, crowns, best trees) vs the repaired reference
    include("integration/test_faults_fvs.jl")              # one run for each fault of FVS that FVSjl corrects
    include("integration/test_ec_fuel_qmd.jl")  # EC: the fuel model of spruce and larch stands uses the quadratic mean diameter
    include("integration/test_thinqfa_direction.jl")  # THINQFA with an SDI target after another thinning of the cycle, against the repaired reference
    include("integration/test_brust.jl")        # BRUST (white pine blister rust) options in IE / CR / SO vs the wpbr-linked strict oracle
    include("integration/test_whole_runs.jl")  # main report and tables of 45 runs vs FVS{v}_up: when FVS updates what it keeps between routines; RDTOUT; SCFV left over
    include("integration/test_brust_reports.jl")  # its text reports: BROUT, BRTLST, BRCLST, CANFMT
    include("integration/test_api.jl")        # base/apisubs.f: attributes, activities, added trees, stop points vs the shared libraries FVS{ie,sn,cs,bc}.so, 44 cases
    include("integration/test_api_stops.jl")  # values read and trees changed or added at the stop points, vs the shared libraries of the repaired FVS, 41 cases
    include("integration/test_tree_lists.jl") # TREELIST, CUTLIST, ATRTLIST (.trl) and FVSSTAND (.fst) text files: every variant, all fields, units and OPEN, several stands, metric lists
    include("integration/test_snag_list.jl")  # FMIN SNAGOUT text file: names, units, years, metric
    include("integration/test_cheapo_files.jl")  # CHEAPO and CALBSTAT text files in all 24 variants: units, OPEN/CLOSE, cuts, activities
    include("integration/test_cfim.jl")         # USECFIM / CFIMCALC: the CFIM driver bit for bit, BC / ON tables, wet fires
    include("integration/test_fires.jl")        # several SIMFIREs, PILEBURN + SIMFIRE, FUELMODL / DEFULMOD records vs FVS{v}_up
    include("integration/test_errgro_fatal.jl")  # fatal ERRGRO(.FALSE.,n) stops the run: FVS02/04/10/13/38/39 (sn/ie/bc) vs FVS{v}_up
    include("integration/test_fiavbc.jl")       # FIAVBC NSVB volume/biomass/carbon (east/west/woodland/FFE/ECON/MRCHLMTS 1/OC/OP/BC/ON: .sum + every table) vs FVS{v}_up + NVBC driver
    include("integration/test_debug_trace_growth_volume.jl")   # DEBUG text of DGF, DGDRIV, FINDAG, HTDBH, HTGF, VOLS, FVSVOL, CFVOL, NBOLT (24 variants) vs FVS{v}_up; no .sum changes
    include("integration/test_fmshrub.jl")      # FFE FMSHRUB shrub delay (NC/WS/CA/OC) + FMCFMD pre-fire FMTBA + exit status vs FVSws_up
    include("integration/test_exitstatus.jl")   # exit status (STOP 10*ICCODE) + FFERT/ESTAB/DBS-SQL/label/photo/COVER/CLIMDATA warning paths vs FVS{ie,bm}_up
    include("integration/test_dbscase.jl")   # FVS_Cases/FVS_Error rows: early DBSCASE(1) case, US DBSCASE(2) update, BC no update + no FVS38, pre-DBSINIT ERRGRO
    include("integration/test_ev_habtype.jl")   # Event Monitor HABTYPE = ICL5 (evtstv.f:310) vs FVS{v}_up: every variant, STDINFO/SETSITE/PROCESS/DB paths
    include("integration/test_sum_cases.jl")   # summaries of small keyword files vs FVS{v}_up: STDINFO habitat + reference code; a stand without trees
    include("integration/test_keyword_coverage.jl")# C8: SN keyword-coverage drop-in (37 scenarios) vs live FVSsn + yaml==key
    include("integration/test_translate.jl")# C8: YML/CSV<->.key/.tre conversion tool round-trips (translate_io)
    include("integration/test_parallel.jl") # pillar-3: multi-stand parallel run == serial, bit-identical, all variants
    include("integration/test_allocation.jl") # pillar-2: grow_cycle! per-cycle allocation floor guard (net01 NE)
    include("integration/test_kwcov_variants.jl") # pillar-1: NE/CS/LS keyword-isolation coverage vs live Fortran
    include("integration/test_kwgap.jl")         # kw-gap: CWEQN/DEFECT/SPCODES/ALSOTRY/PTGROUP/DATASCRN/LOCATE/labels vs live
    include("integration/test_kwcov_east_ffe.jl") # eastern FFE keyword-isolation vs the stock-flag live oracle (kwcov_ffe fixtures)
    include("integration/test_kwcov_on.jl")       # ON (metric) keyword-isolation vs the stock-flag live oracle (kwcov_on fixtures)
    include("integration/test_kwcov_ext.jl")      # CS/LS/NE/ON extension-stub parity vs the stock-flag live oracles (kwcov_ext fixtures)
    include("integration/test_fia_reader.jl") # FIA "FVS-ready" DATABASE/DSNIN reader: cycle-0 bit-exact vs live
    include("integration/test_ocop_do220.jl")    # OC/OP cycle-1 CUTS DG = CRATET LSTART DO 220 dub (dgdriv.f:1055-1081, dbscuts.f:207) vs FVSoc_up/FVSop_up: .sum + SHA-256 CutList/TreeList/Summary
    include("integration/test_ocop_clearcut.jl")  # OC/OP ORGANON after a clearcut + PLANT: CRATET slot IORG, bare-ground INDS(4)/INDS(11) SUBMAX, no thin booking when ORGANON skips; .sum + SHA-256 TreeList/StrClass vs FVSoc_up/FVSop_up
    include("integration/test_ocop_numtrip.jl")   # NUMTRIP in OC/OP (30 cases: ORGANON or not, REGENT, thinning, SIMFIRE, mistletoe, PLANT, TIMEINT 10, over MAXTRE/3), NOTRIPLE + NUMTRIP in IE, COR of a species that comes back; .sum + tables + DEBUG text vs FVS{oc,op,ie}
    include("unit/test_west_tail3.jl")      # west-tail round 3: live-fixture regressions (FUELDCAY SETDECAY semantics, all-dead crown dub, ...) vs FVS{v}_g16 goldens
    include("unit/test_west_tail4.jl")      # west-tail round 4: live-fixture regressions (BC V2 LSTART crown dub, ...) vs live goldens
    include("unit/test_upstream_1220.jl")   # Dec 2026 upstream reconcile (FVS 5fa2d247 + NVEL 3d9780d): tiered cases, keyfiles and the NSVB kernel grid vs the NEW oracles
    # Live-oracle regressions (FVS{v}_up) that were written but never registered (checklist (h), 2026-12-22):
    include("unit/test_fire1.jl")                      # SIMFIRE in cycle 1, end to end, one FIA stand per variant (bm/ca/cs)
    include("unit/test_rd_sprout.jl")                  # stump sprouts enter the root disease model as established trees do (RDESTB)
    include("unit/test_tally_dsdat_live.jl")           # TALLY/TALLYONE/TALLYTWO date of disturbance (esin.f, esnutr.f)
    include("unit/test_besttree_immunity_live.jl")     # OP/BC ESFLTR best-tree mortality immunity + BC MORTMULT window
    include("unit/test_climate_abirth_live.jl")        # Climate-FVS BIRTHYR from ABIRTH (ESTAB/ESCPRS/COMCUP FINDAG dub) vs FVSie_up
    include("unit/test_compress_cycle0_live.jl")       # cycle-1 COMCUP compression classifies on the DO-220 DG
    include("unit/test_do220_tredel_live.jl")          # the LSTART DO-220 DG follows its record through an inventory-year TREDEL
    include("unit/test_findag_dub_compress_live.jl")   # COMCUP FINDAG dub in BM and EM (comcup.f:174-189)
    include("unit/test_rd_regen_wk1_live.jl")          # WRD RDPR Live_Merch_CuFt of last cycle's regen (FVS_RD_Sum vs FVStt_up)
    include("unit/test_rd_stand_entry_live.jl")        # WRD stand entry RDSTR (cuts.f:1718) + RDSHRK vs FVStt_up
    include("unit/test_sitecode_live.jl")              # SITECODE (initre.f:9600-9634) vs FVSem_up
    include("unit/test_tt_invyear_thin_live.jl")       # TT inventory-year thin vs FVStt_up
    include("unit/test_tt_rd_simfire_live.jl")         # WRD on a SIMFIRE tripling cycle (TT RRTYPE 3 + SIMFIRE 2002)
    include("unit/test_tt_regent_rdnext_live.jl")      # TT REGENT subcycle RDNEXT(J+1) (tt/regent.f:581-586)
    include("unit/test_dunn_live.jl")       # DUNN Dunning site class (SITECODE / DB SITE_INDEX ≤ 7) in CA/NC/SO/WS/OC/ON vs FVS<v>_up: .sum, TreeList, InvReference SiteIndex
    include("unit/test_rd_keywords_live.jl") # WRD RRTYPE 1 2 two-type annosus + RDCNTL carryover (RDCENT), SPREAD/SPORE/BORATE vs FVStt_up: .sum, TreeList, RD_Sum
    include("integration/test_rdin_keywords.jl") # WRD: the 28 rdin.f keywords jl dropped (TTDMULT..PLOTINF, RRTREIN) + DATABASE RDBBMORT FVS_RD_Beetle vs FVS{ie,bm,bc}_up: .sum, TreeList, RD_Sum, RD_Beetle + byte-exact BBOUT .out table / INFSIMS file, multi-stand carry, non-host PAREA(0) (patched oracle)
    include("integration/test_setsite_cuts.jl") # SETSITE → HABTYP + RCON (18 variants, with and without the WRD carryover ITYPE=3), fire vs carryover order, several cut methods in one year vs FVS<v>_up: .sum + every DBS table
    include("unit/test_rd_snag_live.jl")    # WRD RDEND kill booked into the FFE snag pools at FMKILL(2) (after RDTREG) vs FVStt_up: SnagSum/SnagDet/RD_Sum/TreeList
    include("unit/test_estab_clearcut_inadv_live.jl")  # cycle-1 clearcut + AUTOES: INADV is an inventory property (initre.f:280-289) vs FVSie_up
    include("unit/test_rd_spore_rdrate_live.jl")       # WRD SPORE/BORATE + rdrate.f 100-center boundary vs the patched FVS{tt,ie}_rdrate
    include("unit/test_ci_stoadj_live.jl")             # CI STOCKADJ on forests 406/413/414 (outside IFORCD): estab.f:217 STOADJ=0 vs FVSci_up
    include("unit/test_fortran_format.jl")
    include("unit/test_undefined_memory.jl")           # places where FVS reads unset values or outside its arrays: SVS, landscape beetles, slot ITRN+1
    include("unit/test_keyword_docs.jl")                # every keyword of the FVS option tables has an entry in docs/guide/KEYWORDS.md
    include("unit/test_guide.jl")        # the tables and listings of the tutorials, the function reference and the glossary links are up to date
    include("unit/test_export.jl")       # fvsjl export: files from an inventory database
    include("unit/test_precompile_units.jl")  # stored code of single variants: codes, UUIDs, errors
    include("integration/test_debug_trace_base.jl")     # DEBUG text of the base routines (docs/testing/DEBUG_TRACE_BASE.md) vs FVS{v}_up
    include("integration/test_debug_neutral.jl")  # DEBUG for all routines changes no result, 24 variants, with fire, root disease, COVER, planting and changes at every stop point
    include("integration/test_debug_trace_regeneration.jl")  # DEBUG text of REGENT, ESTAB and sprouting (docs/testing/DEBUG_TRACE_REGENERATION.md) vs FVS<v>_up, 24 variants
    include("integration/test_debug_stop.jl")           # DEBUG text of runs that stop at points 1-6 and go on from the restart file vs FVS{ie,sn}_up
    include("integration/test_cmdline.jl")              # command line, stop points 1-7 and restart (cmdline.f, fvs.f) vs FVS{ie,sn,cs,bc}_up
    include("integration/test_stand_second_read.jl")    # stand data read twice, the second time without the habitat (dbsstandin.f:577) vs FVS{ie,bm,pn,wc}_up
    include("integration/test_point_status.jl")         # SETPTHIN / THINPT: status and place in the activity summary vs FVS{ie,bm}_up
    include("integration/test_sweep_trial.jl")          # 260 stands on which the sweep trial found a fault, every table and output file, vs FVS{v}_up or the repaired reference
    include("integration/test_summary2_rows.jl")        # FVS_Summary2: each row belongs to its year (last row = a run with one cycle more, classes = FVS_Summary)
    include("integration/test_restart_fvs.jl")          # restart files exchanged with the Fortran programs, both ways, 24 variants (pg/putstd.f, getstd.f)
    include("integration/test_ci_stocktally_live.jl")  # CI stocked tally: STOCKADJ on IFORCD forests 117/402/412 (+ 413/414 controls) vs FVSci_up: .sum + TreeList/Summary SHA-256
    include("integration/test_ak_xstore_live.jl")      # AK cross-stand XSTORE (ak/estab.f:1121-1122): no-stock TALLYONE skips the draw write; continuation reads the previous stand's vs FVSak_up
    include("integration/test_sizecap.jl")             # TREESZCP height cap SIZCAP(ISPC,4) in all 24 variants (central, tripled copies vs stale slots, NOTRIPLE, post-thin) vs FVS<v>_up: .sum + TreeList SHA-256
    include("integration/test_legacyvol.jl")           # VOLUME/BFVOLUME field 7 off NVEL (CFVOL ⇒ zero cubic; BFVOL regression/Allen + LOGS; blank VEQNNC/VEQNNB) in the 22 vbase variants vs FVS<v>_up: .sum + TreeList + InvReference SHA-256
    include("integration/test_debug_trace_extensions.jl")  # DEBUG text of the extensions: fire, SVS, root disease, mistletoe, COVER, climate, insects, blister rust, landscape runs
end
