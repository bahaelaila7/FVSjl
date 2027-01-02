# Which test protects what

One row for each thing FVSjl was made to do like FVS in the integration of December 2026 ([INTEGRATION_HISTORY.md](../status/INTEGRATION_HISTORY.md), first section), then one for each database table.
Source files are under `src/`. Test files are under `test/integration/`, unless they start with `unit/`; after the colon stand the cases (`*` for any text, `<v>` for a variant code).
The tables and pictures of the user guide are checked by `test/unit/test_guide.jl`. Keywords have their own list: [KEYWORDS.md](../guide/KEYWORDS.md) and `test/unit/test_keyword_docs.jl`. Split stands of landscape runs: `test_ppe_landscape_runs.jl`, cases s1 to s19.

What the last column says:

- **compares with live**: the test compares FVSjl's output with output of the FVS of today
- **2014 program**: with output of the landscape program, built from the source of 2014
- **repaired build**: with an FVS repaired by a patch in `docs/patches`, because stock FVS stops there or reads memory it never set
- **FVS with the rust sources linked**, **with the insect models linked**: stock source, but a build that includes these models
- **unit value from Fortran dump**: with numbers printed by the Fortran routine itself
- **fails when the line is broken**: the source line was changed on purpose and the test failed

## Command line, stop points, restart

| Item | Source | Test | How it protects |
|---|---|---|---|
| Arguments, questions for file names, exit status, names of the output files | api/session.jl `fvsSetCmdLine`, `_filopn!`, `fvs_main` | test_cmdline.jl: command \* | compares with live |
| Stop points 1 to 7 and -1, restart file | api/session.jl; io/summary.jl `sum_part1!` to `sum_part7!`; engine/simulate.jl `KeyRun` | test_cmdline.jl: stop \* | compares with live |
| Pause without a file, a stand read twice, a wrong restart file | api/session.jl | test_cmdline.jl: the session | compares with the run without a stop |
| Restart files of the Fortran program, reading and writing (`--stopformat=fvs`) | io/restart_\*.jl; data/restart | test_restart_fvs.jl | compares with live, both directions |
| DEBUG text of runs that stop and go on | io/debug_trace.jl `dbg_stop!`, `dbg_resume!`, `dbg_restored!` | test_debug_stop.jl | compares with live |
| SCREEN | io/report_screen.jl | test_cmdline.jl: run of \* | compares with live |
| Attributes of trees, species, fuels, SVS objects and the event monitor; units; faults | api/attributes.jl | test_api.jl: get_a, get_f, misc, set_\* | compares with the Fortran library |
| Trees and activities added by the caller, fvsCutNow | api/attributes.jl; engine/ppe_external.jl | test_api.jl: add_trees, activities, cut_now, cut_then | compares with the Fortran library |
| Tables in memory, C calling forms, threads and signals | api/tables.jl, api/library.jl, build/library | build/library/test_library.py, by hand | compares with the goldens of test_api.jl |
| A fresh installation on Linux, macOS and Windows | all | test/smoke.jl, on GitHub after each push to master | on Linux the summaries of snt01 and net01 equal live; elsewhere within 1 % or 2 units |
| Compiled code of single variants (`prepare_variant`, `load_variant`) | precompile.jl | units of variants: test/unit/test_precompile_units.jl, and test/app/container.sh for all 24 | same results as without |

## Main text report (.out)

| Item | Source | Test | How it protects |
|---|---|---|---|
| Page heading, comments, STOP, the 55 error messages | io/main_report.jl `rpt`; io/errgro.jl; io/report_fire.jl (FOFEM's message) | test_report.jl: all cases; test_errgro_fatal.jl; test_forkod_fvs03.jl; test_exitstatus.jl | compares with live |
| Options selected by input: base and DATABASE keywords | io/echo_base.jl `echo_card!` | unit/test_report_echo_base.jl; test_report.jl | compares with live |
| Options selected by input: ESTAB, FMIN, RDIN, MISTOE, COVER, CLIMATE, ECON, ORGANON, insects, blister rust | io/echo_extensions.jl; engine/keyword_dispatch.jl | unit/test_report_echo_extensions.jl; test_report.jl | compares with live |
| Options selected by default | io/echo_base.jl `rpt_default1`, `rpt_default2` | unit/test_report_echo_base.jl; test_report.jl | compares with live |
| Quotes leave the title when the database case is written | engine/keyword_dispatch.jl | unit/test_report_echo_base.jl; test_dbscase.jl | compares with live |
| STOP or end of file inside a keyword block | io/echo_extensions.jl `blk_stop!` | unit/test_report_echo_extensions.jl; test_report.jl: keys~ie_stopcard, dbfail~ie_dbstop, dbfail~ie_dbeof | compares with live; fails when the line is broken |
| Calibration statistics | io/report_calibration.jl | test_report.jl: keys~\*_htcal, \*_nocalib, \*_dgnote; test_cheapo_files.jl: \*_cal | compares with live |
| Stand composition, sample trees, summary statistics | io/main_report.jl `mr_ontcur!`, `mr_ifst!`, `mr_sumout!` | test_report.jl; test_whole_runs.jl | compares with live |
| Activity schedule and activity summary, groups, order | io/opcom.jl; io/main_report.jl `mr_schedule!`, `mr_oplist!` | test_report.jl; test_whole_runs.jl; test_act_dates.jl | compares with live |
| DELOTAB 1 to 4 | io/main_report.jl `_table_off` | test_report.jl: keys~ie_delotab1-4, ie_delotaball | compares with live; fails when the line is broken |
| Regeneration, structure, climate tables | io/report_tables.jl | test_report.jl; test_whole_runs.jl | compares with live |
| Fire tables, soil heating | io/report_fire.jl | test_report.jl: keys~ie_ffe_cards and the FFE families; test_whole_runs.jl: \*-fi | compares with live |
| Soil heating model (FOFEM): temperatures, ignition, input limits and messages | engine/fire/fofem.jl | unit/test_fofem.jl | compares with FVS's own C source, called directly |
| Mistletoe tables | io/report_mistletoe.jl | test_report.jl; test_whole_runs.jl: ie_m_ms | compares with live |
| ECON tables; status of PLANTCST for a planting within a cycle | io/report_econ.jl; engine/econ_calc.jl | test_report.jl: keys~sn_econ_pl, sn_econ_pl_nt1, sn_econ_pl_nt2 | compares with live |
| COVER tables; COVER without the shrub table | engine/cover.jl | test_report.jl: \*_cover, keys~ie_nocovout, ie_noshbout; test_kwmethods.jl: ie_cov\*, ie_cvn\* | compares with live |
| ORGANON tables | io/report_calibration.jl `mr_orgtab!` | test_report.jl | compares with live |
| Root disease tables and the summary of the disease input (RDTOUT) | io/report_rootdis.jl `mr_rdtout!` | test_whole_runs.jl: ie_rd1, so_rd1, ie_r_ann12, bm_k_bb4; test_rdin_keywords.jl; test_report.jl | compares with live |
| Metric report of BC and ON, removal shares, stats of ON before defect | io/main_report.jl | test_report.jl: bc and on cases | compares with live |
| STATS tables | io/main_report.jl `mr_stats_row!` | test_report.jl; test_kwmethods.jl: bc_stats, on_stats, ie_stats | compares with live |
| REUSCORD, REUSCORH, REUSCORR over two stands | engine/init.jl (COR2, HCOR2, RCOR2) | test_report.jl: keys~ie_reuscord, ie_reuscorh, ie_reuscorr | compares with live; fails when the line is broken |
| Species codes of the variant after SPCODES | engine/species_translation.jl | test_report.jl: keys~nc_spcodes2; test_kwgap.jl | compares with live; fails when the line is broken |
| DEBUG text of the extensions, the DEBUG cards of insect blocks and of landscape runs | io/debug_trace_fire.jl, _svs, _rd, _mist, _cover, _clim, _ins, _ppe.jl | test_debug_trace_extensions.jl | compares with live, with FVS with the insect or rust sources linked, and with the 2014 program; fails when a line is broken (see [DEBUG_TRACE_EXTENSIONS.md](DEBUG_TRACE_EXTENSIONS.md)) |

## Text files

| Item | Source | Test | How it protects |
|---|---|---|---|
| CHEAPO: names, units, OPEN and CLOSE, several stands, cuts, activities, stands without trees | io/report_cheapo.jl `cheapo_vols!` | test_cheapo_files.jl: \*_persist, \*_acts, \*_bare, ie_close, ie_reopen, ie_switch, ie_open_out | compares with live |
| CALBSTAT in all 24 variants | io/report_cheapo.jl `calbstat_dg!`, `calbstat_htg!` | test_cheapo_files.jl: \<v>_cal | compares with live |
| CHEAPO, CALBSTAT and ECHOSUM on units FVS uses itself | io/report_cheapo.jl `_input_unit` | test_cheapo_files.jl: \*_unit\*, \*_jostnd_out | compares with live |
| The same on a unit FVS reads from (2, 8, 15) | io/report_cheapo.jl | test_cheapo_files.jl, second test set | own check: same text as on a free unit |
| CHEAPO and CALBSTAT in a landscape run | engine/ppe_run.jl; io/report_cheapo.jl | test_ppe_landscape_runs.jl: c1, c2 | 2014 program |
| A second OPEN of the same file | io/report_cheapo.jl; io/report_treelists.jl `unit_write!` | test_cheapo_files.jl: ie_reopen; test_tree_lists.jl: sn_open3 | compares with live |
| POPDYN's plot points (fort.20, unformatted) | io/report_cheapo.jl `mpb_point_file!` | test_insects_repaired.jl: \*_mq\* | repaired build |
| TREELIST, CUTLIST, ATRTLIST in \<key>.trl: fields, units, OPEN files | io/report_treelists.jl `prtrls_write!` | test_tree_lists.jl | compares with live |
| FVSSTAND in \<key>.fst | io/report_treelists.jl `fvsstd_write!` | test_tree_lists.jl: \*_forms, \*_main, \*_all | compares with live |
| Metric lists of BC and ON | io/report_treelists.jl | test_tree_lists.jl: bc_\*, on_\* | compares with live |
| Inventory ages in CS, LS and NE lists | io/report_treelists.jl | test_tree_lists.jl: cs_all, ls_all, ne_all | compares with live |
| Crowns of dead trees in ON with GROWTH type 1 | variants/ontario | test_tree_lists.jl: on_dead | compares with live |
| Estimated growth of dead trees in FVS_TreeList | variants/southern/diameter_growth.jl; engine/simulate.jl | test_tree_lists.jl: \*_ddg7; test_growth_periods.jl | compares with live |
| Tree lists of a landscape run and of split stands | io/report_treelists.jl; engine/ppe_run.jl | test_tree_lists.jl: land_\*; test_ppe_landscape_runs.jl: r1, r2 | 2014 program |
| SNAGOUT's text list (.sng) | io/report_snags.jl `mr_snag_list!` | test_snag_list.jl | compares with live |
| Blister rust reports BROUT, BRTLST, BRCLST, CANFMT | io/report_blister.jl | test_brust_reports.jl | FVS with the rust sources linked; fails when the line is broken |
| Text reports of the insect models, DEBUTREE, PUNCH | io/report_insects.jl; io/report_dftm.jl | test_insects_repaired.jl | repaired build |

## Dates and events

| Item | Source | Test | How it protects |
|---|---|---|---|
| 1 to 40 is a cycle, any other date a year (also 41 to 999) | engine/event_monitor.jl; engine/fire/ffe_acts.jl `act_year` | test_act_dates.jl: \*_early_\*, \*_zero_\* | compares with live |
| Activities added during a run with years of any size; runs from year 0 | engine/event_monitor.jl `_parms_store!`; engine/simulate.jl | test_act_dates.jl: \*_y0_\* | compares with live |
| A copy of a stand made in the first cycle keeps the growth measurement period | engine/ppe_run.jl | test_ppe_landscape_runs.jl: v_bm_alt | 2014 program with ppevmi_growth_period.patch; without it the report is another |
| Harvests without PCTSPEC, costs of PCTVRCST, present values over 400 years | engine/econ_calc.jl | test_repairs1230.jl: econ_example1a, econ_pct, econ_long | repaired reference; stock FVS differs |
| One run for each fault of FVS corrected before 2026-12-30 (ids A01 to D21), planting without a species (B24), stands with dead trees only in KT and WS (B37, B38) | the places named in docs/FVS_SOURCE_BUGS.md | test_faults_fvs.jl | repaired reference, all tables and text files; stock FVS differs in each case |
| Density in the calibration of a stand without living trees (ON); small-tree heights with dead trees (KT) | ontario/height_growth.jl `on_cratet_dead_density`; kootenai/height_growth.jl `kt_dub_missing_heights!` | test_faults_fvs.jl: B37 | repaired reference |
| Undefined last argument of an Event Monitor function | engine/event_monitor.jl | test_repairs1230.jl: evt_last | repaired reference; stock FVS differs |
| THINAUTO in NE with paper birch; pruned crowns in the fuels | engine/cuts.jl `_autstk_ne`, `_fmprun!` | test_repairs1230.jl: auto_ne, prune_ie | repaired reference; stock FVS differs |
| Diameter growth: bark factor (ON), limit of the stand diameter (CS, LS), weight of the model (PN, WC, OP); height growth of infected trees (BC) | variants/*/diameter_growth.jl; inlandempire/mistoe_coefficients.jl | test_repairs1230.jl: bark_on, qmd_\*, atten_\*, mist_bc | repaired reference; stock FVS differs |
| Crowns: limber pine (IE, CI), dead trees (TT), tripled copies (BM, SO) | variants/*/crown.jl, regent.jl, small_tree_growth.jl | test_repairs1230.jl: lm_site_*, tt_dead, copy_crown_* | repaired reference; stock FVS differs |
| Units of the keyword cards, of PARMS( ), of the list of activities and of cards from restart files (BC, ON) | engine/metric_cards.jl | test_metric_cards.jl (unit: factors and names; integration: each card against its sibling, PARMS( ), restart) | repaired reference; stock FVS differs |
| Best trees of the last point; other conifers in Kamloops (BC); diameter classes of the mistletoe report (BC) | engine/establishment.jl, britishcolumbia/v2_sei.jl, engine/mistletoe_report.jl | test_repairs1230.jl: best_trees, bc_oc, classes_bc | repaired reference; stock FVS differs |
| CRNMULT also acts on later stands | engine/keyword_dispatch.jl `crn_left`, `crn_state` | test_act_dates.jl: \*_zero_crn; test_crnmult_oracle.jl; test_ppe_landscape_runs.jl: t4, t5 | compares with live; 2014 program |
| TIMEINT for all cycles clears single cycle lengths | engine/keyword_dispatch.jl `kw_timeint!` | test_kwmethods.jl: ie_timeall; unit/test_report_echo_base.jl | compares with live; fails when the line is broken |
| A card with PARMS keeps its year | engine/event_monitor.jl `_parms_store!` | test_kwfin_parms.jl | compares with live; fails when the line is broken |
| Order of the cards of one date: undated cards, cards of events, activities with equal numbers | engine/keyword_dispatch.jl `opexpn_copies!`, `_op_order!`; io/opcom.jl | test_kwmethods.jl: \*_evmult, \*_evthin, \*_evparm, \*_evundt, \*_evlose, \*_evflam, \*_evmois | compares with live; the cases failed before the change |
| Cards of the extension models inside IF…THEN belong to the event | engine/event_monitor.jl `_ev_put!`; engine/keyword_dispatch.jl `_EV_KINDS` | test_insects_repaired.jl: \*_ev_\*; test_kwmethods.jl: \*_evfcal, \*_evftrt; test_ppe_beetle_runs.jl: s1e | compares with live, the insect models with the repaired build |
| Two fires in one cycle: the last one burns | engine/simulate.jl `_due_fire_index` | test_kwmethods.jl: \*_evfir2 | compares with live |
| `=`, `&` and `\|` alone in an expression are user variables | engine/event_monitor.jl | test_kwmethods.jl: ie_sym1-3 | compares with live; fails when the line is broken |
| ADDFILE with a unit number | engine/keyword_dispatch.jl | test_addfile.jl | compares with live |
| DEBUG card without a report | engine/keyword_dispatch.jl | test_report.jl; test_kw_numeric.jl | compares with live |

## Database

| Item | Source | Test | How it protects |
|---|---|---|---|
| A file that cannot be opened is reported, the run goes on | engine/keyword_dispatch.jl `_dbs_openable` | test_report.jl: dbfail~\* | compares with live |
| REAL cells of integer columns are cut off | io/fia_database.jl `_fia_int` | test_kwmethods.jl: ie_dbreal | compares with live; fails when the line is broken |
| FVS_Cases while the keywords are read | io/dbs_output.jl `write_dbs_cases!` | test_dbscase.jl; test_dbsql.jl; test_kwmethods.jl: ie_cas\* | compares with live |
| Table cards are valid for their own stand | io/dbs_output.jl | test_database_cards_per_stand.jl | own check: the second stand of a run = alone; stock FVS differs for two cards |
| SQLIN, SQLOUT, order of writing | io/dbs_sql.jl | test_dbsql.jl; test_dbs_timing.jl | compares with live |
| FVSJL_DB_NOSYNC=1 | io/dbs_output.jl | none (it changes no output) | see the end |

## Calibration and growth

| Item | Source | Test | How it protects |
|---|---|---|---|
| NOCALIB stops the small-tree height calibration (every variant) | variants/southern/diameter_growth.jl `_lhtcal`, used in each regent | test_cheapo_files.jl: \<v>_cal; test_report.jl: keys~ie_nocalib, ec_nocalib, sn_nocalib, cs_nocalib | compares with live; fails when the line is broken |
| NOCALIB in BC, ON and NC still estimates the variance | variants/southern/diameter_growth.jl | test_cheapo_files.jl: bc_nocal_out, on_nocal_out, nc_nocal_out | compares with live |
| Height calibration of ON near the maximum height | variants/ontario/small_tree_growth.jl | test_cheapo_files.jl: on_cal | compares with live |
| GROWTH periods and types with dead trees in the inventory | variants/southern/diameter_growth.jl `_lbkden`; engine/simulate.jl `purge_inventory_dead!` | test_growth_periods.jl: all 24 variants | compares with live; fails when the line is broken |
| Order of the trees in the first cycle after a dead tree in the inventory (BM) | variants/bluemountains/crown.jl `bm_cratet_ind!` | unit/test_fvsmodern.jl: bm_deadtie | compares with live; fails when the line is broken |
| Mean diameter in ON's growth is the stored one | variants/ontario/diameter_growth.jl | test_growth_periods.jl: on_\*; test_report.jl | compares with live; fails when the line is broken |
| READCORD in BC | variants/britishcolumbia/diameter_growth.jl | unit/test_report_echo_base.jl: readcord_bc | compares with live; fails when the line is broken |
| HTGSTOP and TOPKILL use the variant's bark ratio | engine/keyword_dispatch.jl | test_fiavbc.jl: \*_tk; test_htgstp.jl; test_kwfin_parms.jl: sn_htgstp\* | compares with live; fails when the line is broken |
| Planted trees in SN grow in cycles longer than 5 years | engine/establishment.jl | test_plant_midcycle.jl | compares with live; fails when the line is broken |
| Height cap, DBH cap in every variant | each variant's regent, dgdriv, htgf and morts; variants/southern/mortality.jl `size_cap_mortality!` | test_sizecap.jl: \<v>_cap\*, \<v>_dcap, \<v>_dlow | compares with live; fails when the line is broken |
| MORTMSB in every variant | variants/southern/mortality.jl `msb_mortality!` | test_sizecap.jl: \*_msb\*; test_mortmsb.jl; unit/test_fvsmodern.jl: nc_msbtie, on_msbtie | compares with live; fails when the line is broken |
| Mortality search VARMRT | variants/southern/mortality.jl `_varmrt!` | unit/test_varmrt_search.jl | unit value from Fortran dump |
| Height-diameter inverse, site curve, DGSM, OP habitat type (fvs-modern) | variants/klamath/regent.jl; variants/southeastalaska/regent.jl; engine/volume.jl `curtis_arney_dbh` | unit/test_fvsmodern.jl | compares with live; repaired build where stock FVS stops; fails when the line is broken |
| Redwoods taller than the height limit | variants NC, WS, CA | test_report.jl: \*_tallrw | compares with live |
| NUMTRIP in OC and OP: the copies' growth, ORGANON's results for them, mortality; NOTRIPLE with a NUMTRIP card; COR of a species that disappears and comes back | oregoncoast/organon_execute.jl `organon_trip_dg!`, `organon_regent_slots!`, `organon_orgtrip!`; oregoncoast/organon_hook.jl; olympic/organon_hook_op.jl; southern/diameter_growth.jl `dgdriv_attenuate_cor!`; engine/keyword_dispatch.jl | test_ocop_numtrip.jl | compares with live, for the copies of ORGANON trees with the build of docs/patches/organon_tripling.patch; fails when the code is broken |

## Thinning

| Item | Source | Test | How it protects |
|---|---|---|---|
| Diameter ranges and class bounds as given | engine/cuts.jl; engine/keyword_dispatch.jl `_thin_params` | test_report.jl: keys~\*_kw_ms\*, \*_kw_s\*; unit/test_thin_species.jl | compares with live |
| THINQFA with an SDI target after another thinning of the cycle: no direction, SDI of the trees that are left | engine/cuts.jl `_thin_qfa!` | test_thinqfa_direction.jl; test_report.jl: \*sdi_then_qfa | repaired FVS (fvs-60); 10 of 17 checks fail with the direction kept |
| THINQFA: target type from column 1 | engine/keyword_dispatch.jl `kw_thinqfa!` | test_report.jl: keys~\*_kw_qf2, \*_kw_wqf\* | compares with live; fails when the line is broken |
| THINAUTO with lower limit 0, or a stand of 1 sq ft or less | engine/cuts.jl `_thin_auto!` | test_cheapo_files.jl: ie_auto_out; test_thinauto.jl; test_act_dates.jl: \*_early_auto | compares with live |
| Efficiency written back into the activity | engine/cuts.jl (OPCHPR) | test_whole_runs.jl: \*-th; test_ppe_landscape_runs.jl | compares with live; 2014 program |
| Cut code of a reused slot | engine/establishment.jl; engine/sprout.jl; variants/\*/establishment.jl | test_whole_runs.jl: \*_prscnt | compares with live; fails when the line is broken |
| YARDLOSS alone, cancelled thinnings | engine/cuts.jl; io/main_report.jl `mr_cuts_cancel!` | test_tree_lists.jl: ie_yard; test_report.jl | compares with live |
| SETPTHIN and THINPT: status, place in the activity summary, a point or group that does not exist | engine/cuts.jl `_setpthin!`, `_thinpt_dispatch!` | test_point_status.jl | compares with live, 2 lines with the repaired reference; fails when the change is taken back |

## Planting and regeneration

| Item | Source | Test | How it protects |
|---|---|---|---|
| More than 99 trees on a plot: cancelled for later plots too | engine/establishment.jl; variants/inlandempire/establishment.jl; variants/southeastalaska/establishment.jl | test_report.jl: keys~ie_plant99n, \*_plant99; test_exitstatus.jl | compares with live; fails when the line is broken |
| PLANT and NATURAL cards in date order | the same three files | test_report.jl: keys~ie_plant_ordern, ie_plant_order, ak_plant_order | compares with live; fails when the line is broken |
| Planting inside a cycle, delay of ESSUBH | engine/establishment.jl | test_plant_midcycle.jl: every variant | compares with live; fails when the line is broken |
| NATURAL in EM varies the heights | engine/establishment.jl | test_report.jl: keys~em_natural | compares with live; fails when the line is broken |
| Third tally keeps the inventory calibration | variants/inlandempire/establishment.jl | test_insects_repaired.jl: \*-t5 | repaired build; fails when the line is broken |
| Stands with every species: canopy softwoods (CA), OLDPCT (EM), PULPV + SCFV (CS LS NE SN), plantation conifers (ON), more than 2000 records (OC OP) | engine/fire/fmburn.jl; engine/simulate.jl `_seed_cycle1_oldpct!`; engine/volume.jl, r9clark_vol.jl; data/ontario/fire_species_props.csv; variants/oregoncoast/organon_\*.jl | test_all_species.jl | live; ON and OC private build with the patch; no case for the same line of SN (volume.jl) |
| Snags of dead trees below 1 inch; SNAGINIT without heights | engine/fire/snag.jl | test_all_species.jl: \*_snag | live |
| Plot numbers of the stand before (IPVEC) | engine/init.jl | test_kwmethods.jl: ie_ipvec; test_kt_match.jl | compares with live; fails when the line is broken |
| Natural regeneration, tallies and COMPUTE from year 0 | engine/establishment.jl; engine/event_monitor.jl | test_act_dates.jl: \*_y0_estab, \*_y0_event | compares with live |
| ADDTREES: empty, foreign and unfinished answer files | engine/establishment.jl `read_es2!` | test_addtrees_answer.jl | compares with live |

## Tree input

| Item | Source | Test | How it protects |
|---|---|---|---|
| Conversion between .csv and .tre keeps every value | io/treedata.jl `tree_format_for` | test_io_formats.jl | trees read back equal the trees written |
| STOP or end of file without PROCESS reads no trees | engine/keyword_dispatch.jl | test_report.jl: keys~ie_stopcard, dbfail~ie_dbstop, ie_dbeof; test_exitstatus.jl | compares with live; fails when the line is broken |
| A second TREEDATA card keeps the dead trees and the reading order | engine/treeinput.jl `ingest_tree_records!` | test_report.jl: repaired~ie_treedata2 | repaired build (live stops here); fails when the line is broken |
| A rejected last record keeps its values in the slot | engine/treeinput.jl | test_kwmethods.jl: ws_rejslot | compares with live; fails when the line is broken |
| nX in a TREEFMT or CANFMT skips columns | io/treedata.jl | unit/test_fortran_format.jl; test_brust_reports.jl | compares with live; fails when the line is broken |
| FVS35, a stand without stockable plots | engine/standstats.jl | test_plotdata.jl; test_kwmethods.jl: ws_rejslot | compares with live; fails when the line is broken |
| The slot after a rejected last record, every value | core/trees.jl `carry_tree_slots!` | unit/test_undefined_memory.jl | unit value |
| Unknown species codes, unused species slots | engine/treeinput.jl; engine/species_translation.jl | unit/test_fvsmodern.jl; test_kwfin_misc.jl | compares with live; fails when the line is broken |
| A second read of the stand data keeps the habitat | io/fia_database.jl | test_stand_second_read.jl | compares with live; fails when the change is taken back |

## Root disease

| Item | Source | Test | How it protects |
|---|---|---|---|
| RDIN without a disease runs the model each cycle | engine/root_disease.jl `rd_linked` | test_rdin_keywords.jl: ie_i_type, ie_i_plant | compares with live; fails when the line is broken |
| RRTYPE 1 with 3 or 4 | engine/root_disease.jl | test_rdin_keywords.jl; test_whole_runs.jl: ie_r_ann12 | compares with live; fails when the line is broken |
| RDPR before cycle 1 | engine/root_disease.jl `_rd_inventory_pr!` | test_rdin_keywords.jl | compares with live; fails when the line is broken |
| RRTREIN: records deleted in a cycle that triples, with and without a fire | engine/root_disease.jl `rd_rdel!`; engine/simulate.jl | test_report.jl: ie_rdtrip\* | compares with live |

## Fire

| Item | Source | Test | How it protects |
|---|---|---|---|
| SNAGINIT roots in the carbon tables | engine/fire/snag.jl | test_report.jl: keys~ls_rootcarbon | compares with live; fails when the line is broken |
| Torching probability with metric plot limits | engine/fire/fmpofl.jl | test_cfim.jl: bc_\*, on_\*; test_report.jl | compares with live; fails when the line is broken |
| FUEL_MODEL of a database is a dated FUELMODL | engine/fire/ffe_acts.jl `ffe_schedule_db_fuels!` | test_report.jl: ec~1143391214290487_simfire, exitstatus~bm_plant100 | compares with live; fails when the line is broken |
| Decay rates of 1 or more | engine/fire/fuel_decay.jl | unit/test_fuel_decay.jl | own check: live stops here |
| A fire that does not carry: type, EXPOSR, crown fuels | engine/fire/fmburn.jl | test_fires.jl: \*_nocarry, \*_three, ie_pbscor; test_cfim.jl: \*_wet\* | compares with live; fails when the line is broken |
| Basal area of a sample point without trees (PTBAA) and the seedlings on it | engine/standstats.jl `point_basal_area!` | test_point_ba.jl | repaired FVS; live FVS differs in CI, WC, PN and OP |
| Background mortality and limits of large-tree growth of BC (zones ESSF, MS, PP) after a stop and a restart | io/restart_events.jl | test_sweep_trial.jl BC-00127, BC-00278 | repaired FVS; live FVS loses both |
| OC: forced mistletoe infection by height; snags and potential fire of a cycle with an insect model | variants/inlandempire/mistoe_coefficients.jl `dm_misinf!`; engine/simulate.jl `fmmain_late` | test_sweep_trial.jl OC-02421, OC-ins-7 | repaired FVS |
| Blister rust ahead of root disease in one cycle, with and without tripling and fire | engine/simulate.jl `grow_increments!` | test_sweep_trial.jl EM-ins-9, BC-both-0, BC-both-1, CI-both-0 | repaired FVS |
| Height of planted trees in a cycle of less than 5 years (WC, PN, OP) | engine/establishment.jl | test_sweep_trial.jl OP-00561 | repaired FVS |
| Running number of activities that root disease and the budworm schedule themselves | io/opcom.jl `op_copy!`; engine/wsbwe.jl | test_sweep_trial.jl IE-ins-6, KT-ins-6, test_insects.jl | repaired FVS |
| Two tree list requests of one year; both shrub calibrations in one run | io/dbs_output.jl `prtrls_requests!`; engine/cover.jl | test_sweep_trial.jl ON-00800, IE-00550 | repaired FVS |
| Crown of a dead tree in a picture after top kill, and the flames on it | engine/svs.jl `_svs_icr` | test_sweep_trial.jl CR-ins-1 | repaired FVS; live FVS does not end |
| Root disease behind the top kill of insects in a cycle that does not triple | engine/simulate.jl `grow_increments!` | test_sweep_trial.jl IE-ins-6, EM-ins-9 | repaired FVS |
| Trees per acre against the limit of the structure class; board feet of MINHARV in BC; warnings of FERTILIZ ahead of those of a fire | engine/structure_stage.jl; engine/keyword_dispatch.jl; io/debug_trace.jl `dbg_cycle!` | test_sweep_trial.jl LS-00961, BC-00158, NE-00581 | repaired FVS |
| Nothing of the stand before in a later stand of a run | engine/simulate.jl; the constructors in core/state.jl | test_sweep_trial.jl: BC-00031, BC-00201, BC-01721, BC-02431, CI-00731, NE-02121, SO-00051, BM-00891, IE-cover-2, IE-rootoutput-2, IE-budworm-2; test_bcv2sei.jl: carry_\*; test_ocop_clearcut.jl: \*c2s | repaired FVS, in which each later stand is what it is alone; live FVS differs |
| Total spread rate without a crown fire model, `POTSRATE(3)` and `POTSRATE(4)` in SN and CS | engine/fire/fmpofl.jl | test_sweep_trial.jl: SN-potsrate, CS-potsrate | repaired FVS; live FVS has 0 |
| Age of the shrubs after a year with a pile burn only (CA, NC, WS, OC) | engine/fire/fmpofl.jl; io/summary.jl | test_sweep_trial.jl: OC-03014-2 | equals FVS |
| Stumps after burned piles and a fire | engine/fire/fuel_additions.jl `fmkill_stumps!` | test_sweep_trial.jl: ON-03015 | equals FVS |
| Decay code of the dead trees of a tree file | engine/treeinput.jl | test_sweep_trial.jl: IE-deadfile | repaired FVS; live FVS has 0 |
| A fire ordered by an event, also one behind the cuts of the cycle; a fire whose list cannot be computed | io/summary.jl `sum_part5!`; engine/event_monitor.jl `ev_undefined_fires!` | test_event_fire.jl; test_short_parms_lists.jl | own check: the same as with a card, or as without; FVS agrees |
| PILEBURN and SIMFIRE in one year | engine/fire/consumption.jl | test_fires.jl: sn_pile, wc_pile, wc_pile_nocarry | compares with live; fails when the line is broken |
| FUELMODL and DEFULMOD: unreadable records, metric units | engine/keyword_dispatch.jl | test_fires.jl: ie_fuelmodl_\*, ie_defulmod_\*, on_defulmod | compares with live; fails when the line is broken |
| SO: first fuel load and activity fuels | engine/fire/fmcba.jl; engine/fire/fuel_additions.jl | test_fires.jl: so_yardloss, so_activity, so_nocarry; test_kwfields.jl | compares with live; fails when the line is broken |
| BC: salvage and cut fuels by the 8-argument volume call | engine/fire/carbon.jl; engine/fire/snag.jl | test_cfim.jl: bc_salvage | repaired build; fails when the line is broken |
| Quadratic mean diameter that selects the fuel model in EC | engine/fire/ec_fuel_model.jl | test_ec_fuel_qmd.jl | repaired FVS (fvs-135); live FVS differs in 6 of 24 rows |
| Moisture used for the fuel models in BC and ON | engine/fire/fmpofl.jl | test_cfim.jl: bc_pmsev, bc_multi | repaired build; fails when the line is broken |
| Crown lift uses the coming cycle's length | io/summary.jl; engine/fire/fuel_additions.jl `compute_crown_lift!` | test_whole_runs.jl: \*_u-fi, \*_v-fi | compares with live; fails when the line is broken |
| SNAGBRK by species group | engine/keyword_dispatch.jl | test_kwmethods.jl: \*_spfgrp1, \*_spbgrp, ie_spfgrp15 | compares with live; fails when the line is broken |
| USECFIM and CFIMCALC (BC and ON) | engine/fire/cfim.jl | test_cfim.jl: kernel (57 calls) and cases | unit value from Fortran dump; repaired build |
| CFIMdebug.txt | engine/fire/cfim.jl `_cfim_list!` | test_cfim.jl: cfimdebug.save | repaired build |
| Volume of a salvaged western snag | engine/fire/snag.jl | test_kwmethods.jl: {ut,ie,cr,ws}_salv | compares with live |
| SVIMAGES 1 | engine/svs.jl | test_svs_engine.jl: kt/simfire_1 | repaired build (live stops here) |

## Sites and zones

| Item | Source | Test | How it protects |
|---|---|---|---|
| BC: STDINFO, PV_CODE, ECOREGION change the zone only if readable | engine/keyword_dispatch.jl; io/fia_database.jl | test_report.jl: keys~bc_zones, bc_db_zones, bc_db_zones2 | compares with live; fails when the line is broken |
| Site species of KT from the trees | engine/simulate.jl `mbacal!` | test_tree_lists.jl: kt_\*; test_cheapo_files.jl: kt_cal, kt_site_out | compares with live; fails when the line is broken |
| STDINFO: habitat code with the code of its list, CA, OC, NC and SO | engine/keyword_dispatch.jl `r56_stdinfo_itype!` | test_sum_cases.jl: \*_pvref\* | compares with live; fails when the line is broken |
| SETSITE, habitat codes | engine/ev_habtype.jl | test_setsite_cuts.jl: ss_\*; test_plotdata.jl: ss_\* | compares with live |
| COVER in CI uses the mapped habitat | engine/cover.jl | test_report.jl: ci~12276084010690_cover | compares with live; fails when the line is broken |

## Crowns

| Item | Source | Test | How it protects |
|---|---|---|---|
| Empty species slot of CS, LS and NE | engine/crown_width.jl | test_report.jl: keys~cs_slot_first, cs_slot_pair, cs_slot_bare | compares with live; fails when the line is broken |
| A BC stand keeps the crown coefficient of the stand before | engine/init.jl `bc_crlnccf_left` | test_report.jl: bc cases | compares with live; fails when the line is broken |
| CR: crown update of a record without trees | variants/centralrockies/crown.jl | test_insects.jl: cr cases; unit/test_crown_zero_tpa.jl | compares with live |
| Negative crown codes | engine/simulate.jl | test_fiavbc.jl: \*_tk | compares with live; fails when the line is broken |

## Structure and density

| Item | Source | Test | How it protects |
|---|---|---|---|
| Structure class: stored maximum SDI | engine/structure_stage.jl | test_whole_runs.jl: \*_one, \*_u-fi, \*_v-fi | compares with live; fails when the line is broken |
| Stored trees per acre and mean diameter | engine/simulate.jl | test_insects.jl: \*_dfbw\*; test_thinauto.jl | compares with live; fails when the line is broken |

## Volume

| Item | Source | Test | How it protects |
|---|---|---|---|
| ORGANON volumes of red alder plantations | variants/oregoncoast/organon_orgvol.jl | unit/test_fvsmodern.jl: op_RA, op_RAbf; test_orgvols.jl | compares with live |
| Sawlog volume that a FIAVBC stand leaves | engine/legacy_vol.jl; core/trees.jl `carry_tree_slots!` | test_whole_runs.jl: \*_scf, ak_0_scfm | compares with live; fails when the line is broken |
| r6vol1 table end | variants/bluemountains/volume.jl | test_resweep.jl; unit/test_bm_resid.jl; unit/test_fvsmodern.jl: ca_CP | compares with live; repaired build where stock FVS stops; fails when the line is broken |
| Red alder on forest 612 in OP | variants/olympic/volume.jl | unit/test_fvsmodern.jl: op_\* | compares with live; fails when the line is broken |
| Nonstocked stands: both classes 5 | engine/forest_type.jl | unit/test_fvsmodern.jl: on_CH, on_RN | compares with live; fails when the line is broken |
| FIAVBC: SO species 478, AK larch, provinces | engine/fiavbc.jl; engine/nsvb.jl | test_fiavbc.jl; test_kwfin_misc.jl | compares with live; fails when the line is broken |
| JB2 equations (R1TAP) and the Honer maples 315 and 318 | engine/nvel_r1tap.jl; engine/nvel_dvee9.jl | test_legacyvol.jl: \*jb\*, \*hon\* | repaired build |
| BC trees of more than 50 logs | variants/britishcolumbia/volume.jl | test_fm140.jl: bc_tall, bc_pbs, bc_s606 | repaired build |
| Older volume methods (VOLUME, BFVOLUME field 7) | engine/legacy_vol.jl | test_legacyvol.jl | compares with live |
| Stand size and stocking, best trees, other rows of the sweeps | several | test_resweep.jl | compares with live |

## ECON

| Item | Source | Test | How it protects |
|---|---|---|---|
| Prices for a species group | engine/econ_calc.jl `_ec_group_members` | test_kwmethods.jl: ie_ecgrp\* | compares with live; fails when the line is broken |
| Revenue by log | engine/econ_calc.jl | test_econ_logs.jl | compares with live |

## Blister rust and insects

| Item | Source | Test | How it protects |
|---|---|---|---|
| Canker model and tables in IE, CR and SO | engine/wpbr.jl | test_brust.jl: 52 cases | repaired FVS with the rust sources linked (fvs-55, fvs-136); fails when the line is broken |
| Status of the second host species; DEVFACT and STOCK of a host above species 2; dated EXSPECS in inches; diameter classes of the report; central record of a tripled tree | engine/wpbr.jl; engine/svs.jl `svs_svtrip!` | test_brust.jl: cr_can, so_canf, cr_dev2, cr_stk2, ie_dev3, ie_exdm; test_brust_reports.jl: ie_b1, so_b1 | repaired FVS with the rust sources linked |
| Canker growth in cycles of any length | engine/wpbr.jl | test_brust.jl: ie_tint5, ie_grow | FVS with the rust sources linked; fails when the line is broken |
| New trees of strp/estab.f get their rust data | engine/simulate.jl `wpbr_brestb_new!` | test_brust.jl: \*_plnt, ie_nstk | FVS with the rust sources linked; fails when the line is broken |
| Beetles and budworm: decision before growth, damage on the tripled list | engine/insects.jl `insect_gradd!` | test_insects.jl: 48 cases | FVS with the insect models linked |
| Windthrow tables of BC, BM, CI, EC, TT and UT | engine/dfb.jl | test_insects.jl; unit/test_dfb.jl | FVS with the insect models linked; unit value from Fortran dump |
| Tussock moth, POPDYN, GENDEFOL, SETPRBIO | engine/dftm.jl; engine/lpmpb.jl; engine/wsbwe.jl | test_insects_repaired.jl | repaired build |
| Douglas-fir beetle in CR and KT; tussock moth, budworm and blister rust in KT | io/errgro.jl `linked_insects` | test_insects_repaired.jl: cr_\*_dfb\*, kt_\* | private build with the models linked |
| Lodgepole beetle in KT | engine/lpmpb.jl | test_insects.jl: kt cases | FVS with the insect models linked |
| Fire model after the insects | engine/simulate.jl | test_insects_repaired.jl: \*-fi, \*-fx; test_insects.jl | repaired build; fails when the line is broken |
| Host tables of the variants for which FVS has none; which models run where | data/insect_hosts.csv; engine/insect_hosts.jl; io/errgro.jl `linked_insects` | unit/test_insect_hosts.jl; test_insects_repaired.jl: \*_hosts\* | FVS's own tables of other variants; private build with the same tables; fails when a table is broken |
| Models without a host tree in the variant: FVS11 | io/errgro.jl | unit/test_insects_disabled.jl; test_kwcov_ext.jl | compares with live |
| BC mistletoe with DMCAP below 2 | variants/britishcolumbia/newspred.jl `dm_pushback` | test_bc_dmtune.jl: cap\* | repaired build (live stops here) |

## Landscape runs (PPE)

| Item | Source | Test | How it protects |
|---|---|---|---|
| Every master keyword | io/ppe_keywords.jl | test_ppe_landscape_runs.jl (list in PPE_PORT.md) | 2014 program |
| Harvest policies, outside selection, trial cuts | engine/ppe_policy.jl; engine/ppe_harvest.jl; engine/ppe_external.jl | test_ppe_landscape_runs.jl: p1-p9, m1-m3, q6, q7; test_ppe_harvest.jl | 2014 program; unit value from Fortran dump |
| Pause and restart | engine/ppe_run.jl `ppause!`, `ppeget!` | test_ppe_landscape_runs.jl: q8, q8b | 2014 program |
| Density of the neighbours | engine/ppe_density.jl | test_ppe_landscape_runs.jl: p8, v_\*_n, the second test set | 2014 program |
| Westwide Pine Beetle in an ordinary run | engine/wwpb_one.jl | test_ppe_beetle_runs.jl: "an ordinary run", "variants without a program of their own" | 2014 program; equals the landscape run of the stand |
| Westwide Pine Beetle, landscapes of one stand included | engine/wwpb.jl; engine/wwpb_landscape.jl | test_ppe_beetle_runs.jl; unit/test_wwpb\*.jl | 2014 program; unit value from Fortran dump |
| Reports, yields, stand tables | io/ppe_yields.jl; io/ppe_tables.jl | test_ppe_landscape_runs.jl | 2014 program |
| Database tables of a landscape run | engine/ppe_run.jl | test_ppe_landscape_dbs.jl | same rows as the single run |
| Beetle fields outside FVS's arrays, BMPARM without a beetle or with type 4 | engine/wwpb_ppin.jl; engine/wwpb_ppe_drv.jl | unit/test_undefined_memory.jl; test_ppe_beetle_runs.jl | FVS has no defined answer |

## Database tables

Names, order and types of the columns of every table: `test_table_columns.jl` (compares with live). The contents:

| Table | Tests that compare its rows with live |
|---|---|
| FVS_ATRTList | test_fiavbc.jl; test_errgro_fatal.jl |
| FVS_ATRTList_East_Metric | test_fiavbc.jl |
| FVS_ATRTList_Metric | test_fiavbc.jl |
| FVS_BurnReport | tiered suite, 22 variants; test_fires.jl; test_kwfin_parms.jl; test_dvee.jl; test_setsite_cuts.jl |
| FVS_BurnReport_Metric | tiered suite, BC, ON; test_cfim.jl; test_fm140.jl; test_fires.jl |
| FVS_CalibStats | test_growth_periods.jl; test_op_rwcal.jl |
| FVS_CanProfile | test_kwmethods.jl; test_errgro_fatal.jl |
| FVS_Carbon | tiered suite, 22 variants; test_legacyvol.jl; test_fires.jl; test_kwmethods.jl; test_westvol.jl |
| FVS_Carbon_Metric | tiered suite, BC, ON; test_cfim.jl; test_fires.jl |
| FVS_Cases | test_dbsql.jl; test_exitstatus.jl |
| FVS_Climate | tiered suite, 17 variants; test_kwfields.jl |
| FVS_Climate_Metric | tiered suite, BC; test_metric_cards.jl (repaired build: live leaves it empty) |
| FVS_Compute | test_fiavbc.jl; test_em_functions.jl; test_kwmethods.jl; test_dbssql.jl |
| FVS_Consumption | test_fires.jl; test_kwmethods.jl; test_kwfin_parms.jl; test_setsite_cuts.jl |
| FVS_Consumption_Metric | test_cfim.jl; test_fires.jl |
| FVS_CutList | tiered suite, 22 variants; test_fiavbc.jl; test_setsite_cuts.jl; test_kwmethods.jl; test_whole_runs.jl |
| FVS_CutList_East_Metric | test_setsite_cuts.jl; test_fiavbc.jl; test_kwmethods.jl |
| FVS_CutList_Metric | test_fiavbc.jl |
| FVS_DM_Spp_Sum | tiered suite, 18 variants; test_mistmod.jl; test_resweep.jl; test_kwfields.jl |
| FVS_DM_Spp_Sum_Metric | tiered suite, BC; test_bc_dmtune.jl; test_mistmod.jl; test_kwmethods.jl |
| FVS_DM_Stnd_Sum | tiered suite, 18 variants; test_mistmod.jl; test_resweep.jl; test_kwfields.jl |
| FVS_DM_Stnd_Sum_Metric | tiered suite, BC; test_bc_dmtune.jl; test_mistmod.jl; test_kwmethods.jl |
| FVS_DM_Sz_Sum | test_kwfields.jl |
| FVS_DM_Sz_Sum_Metric | test_kwmethods.jl |
| FVS_Down_Wood_Cov | test_fiavbc.jl; test_kwmethods.jl |
| FVS_Down_Wood_Cov_Metric | test_kwmethods.jl |
| FVS_Down_Wood_Vol | test_kwmethods.jl; test_dvee.jl; test_fiavbc.jl; test_kwfields.jl |
| FVS_Down_Wood_Vol_Metric | test_kwmethods.jl |
| FVS_EconHarvestValue | tiered suite, 22 variants; test_legacyvol.jl; test_fiavbc.jl; test_kwmethods.jl; test_setsite_cuts.jl |
| FVS_EconSummary | tiered suite, 22 variants; test_legacyvol.jl; test_fiavbc.jl; test_kwmethods.jl; test_plotdata.jl |
| FVS_Error | tiered suite, 23 variants; test_kwmethods.jl; test_setsite_cuts.jl; test_fiavbc.jl; test_dbsql.jl |
| FVS_FIAVBC_ATRTList | test_fiavbc.jl |
| FVS_FIAVBC_CutList | test_fiavbc.jl |
| FVS_FIAVBC_Summary | test_fiavbc.jl |
| FVS_FIAVBC_TreeList | test_fiavbc.jl |
| FVS_Fuels | test_fires.jl; test_kwmethods.jl; test_dvee.jl; test_fiavbc.jl |
| FVS_Fuels_Metric | test_cfim.jl; test_kwmethods.jl; test_fires.jl |
| FVS_Hrv_Carbon | tiered suite, 24 variants; test_cfim.jl; test_legacyvol.jl; test_fires.jl; test_kwmethods.jl |
| FVS_InvReference | tiered suite, 24 variants; test_legacyvol.jl; test_kwmethods.jl; test_plotdata.jl; test_setsite_cuts.jl |
| FVS_Mortality | tiered suite, 22 variants; test_kwmethods.jl; test_fires.jl; test_kwfin_parms.jl; test_dvee.jl |
| FVS_Mortality_Metric | tiered suite, BC, ON; test_cfim.jl; test_fm140.jl; test_fires.jl |
| FVS_PotFire | tiered suite, 20 variants; test_fires.jl; test_setsite_cuts.jl; test_fm140.jl; test_dvee.jl |
| FVS_PotFire_Cond | tiered suite, 22 variants; test_fires.jl; test_kwfin_parms.jl; test_dvee.jl; test_setsite_cuts.jl |
| FVS_PotFire_Cond_Metric | tiered suite, BC, ON; test_cfim.jl; test_fm140.jl; test_fires.jl |
| FVS_PotFire_East | tiered suite, CS, SN; test_kwfin_parms.jl; test_dvee.jl; test_errgro_fatal.jl; test_fires.jl |
| FVS_PotFire_East_Metric | tiered suite, ON; test_cfim.jl; test_fires.jl |
| FVS_PotFire_Metric | tiered suite, BC; test_cfim.jl; test_fm140.jl |
| FVS_RD_Beetle | test_rdin_keywords.jl |
| FVS_RD_Beetle_Metric | live never writes it: test_rdin_keywords.jl (bc_k_bbm) checks that |
| FVS_RD_Det | test_rdin_keywords.jl |
| FVS_RD_Det_Metric | test_rdin_keywords.jl |
| FVS_RD_Sum | tiered suite, 14 variants; test_rdin_keywords.jl; test_setsite_cuts.jl; test_kwmethods.jl |
| FVS_RD_Sum_Metric | tiered suite, BC; test_rdin_keywords.jl |
| FVS_Regen_HabType | test_plotdata.jl; test_regdb.jl |
| FVS_Regen_Ingrow | test_regdb.jl; test_plotdata.jl |
| FVS_Regen_SitePrep | test_plotdata.jl; test_regdb.jl |
| FVS_Regen_Sprouts | test_regdb.jl; test_plotdata.jl |
| FVS_Regen_Sprouts_Metric | test_plotdata.jl; test_regdb.jl |
| FVS_Regen_Tally | test_plotdata.jl; test_regdb.jl; test_tt_pp_height.jl |
| FVS_Regen_Tally_Metric | test_plotdata.jl; test_regdb.jl |
| FVS_SnagDet | test_kwmethods.jl; test_setsite_cuts.jl; test_fiavbc.jl; test_brust.jl |
| FVS_SnagDet_Metric | test_kwmethods.jl |
| FVS_SnagSum | test_legacyvol.jl; test_fires.jl; test_kwmethods.jl; test_kwfin_parms.jl |
| FVS_SnagSum_Metric | test_cfim.jl; test_kwmethods.jl; test_fires.jl |
| FVS_Stats_Species | test_kwmethods.jl |
| FVS_Stats_Species_Metric | test_kwmethods.jl |
| FVS_Stats_Stand | test_kwmethods.jl |
| FVS_StrClass | tiered suite, 22 variants; test_insects.jl; test_kwmethods.jl; test_growth_periods.jl; test_setsite_cuts.jl |
| FVS_StrClass_Metric | tiered suite, BC, ON; test_setsite_cuts.jl; test_kwmethods.jl; test_growth_periods.jl; test_kwfields.jl |
| FVS_Summary | tiered suite, 22 variants; test_kwmethods.jl; test_setsite_cuts.jl; test_westvol.jl; test_dbsql.jl |
| FVS_Summary2 | test_plotdata.jl; test_fiavbc.jl; test_regdb.jl; test_tt_pp_height.jl |
| FVS_Summary2_East_Metric | test_plotdata.jl; test_regdb.jl |
| FVS_Summary2_Metric | test_plotdata.jl; test_regdb.jl |
| FVS_Summary_East_Metric | tiered suite, ON; test_metric_cards.jl (repaired build: live leaves it empty) |
| FVS_Summary_Metric | tiered suite, BC; test_cfim.jl; test_fm140.jl; test_kwmethods.jl; test_dbsql.jl |
| FVS_TreeList | tiered suite, 22 variants; test_legacyvol.jl; test_sizecap.jl; test_plotdata.jl; test_rdin_keywords.jl |
| FVS_TreeList_East_Metric | tiered suite, ON; test_cfim.jl; test_setsite_cuts.jl; test_sizecap.jl; test_plotdata.jl |
| FVS_TreeList_Metric | tiered suite, BC; test_cfim.jl; test_plotdata.jl; test_sizecap.jl; test_kwmethods.jl |
| FVS_BM_Main, FVS_BM_Tree, FVS_BM_Vol, FVS_BM_BKP | test_ppe_beetle_runs.jl: the rows against the text of the 2014 program |

## Without a reference

| Item | Why | What is checked instead |
|---|---|---|
| `FVSJL_DB_NOSYNC=1` | changes no output, only how the file is written to disk | nothing of its own; the test runs for this map all had it on |
| FVS_RD_Beetle_Metric | live never writes it (rd/rdbout.f calls DBSRD3 only for US units) | that it is absent |
| FVS_BM_Main, FVS_BM_Tree, FVS_BM_Vol, FVS_BM_BKP | no program that writes them as SQLite tables exists | the numbers against the text files of the 2014 program, the column names against the CREATE statements in the source |
| CHEAPO and CALBSTAT on unit 2, 8 or 15 | stock FVS writes over its own input there | the same text as on a free unit |
| Decay rates of 1 or more (FUELMULT in SO, CA and OC) | live stops at the logarithm in fmcwd.f:117 | `unit/test_fuel_decay.jl`: what is left is soft |
| BC: a zone given in PV_CODE | live reads past the end of a ten-character variable, so its result depends on what is in memory | nothing; the rule is in FVS_SOURCE_BUGS.md |
| Database tables of a landscape run | the 2014 program has no SQLite output | the same rows as a run of the single stand |
| Rows marked **repaired build** | stock FVS stops or reads memory it never set | the repaired build |
