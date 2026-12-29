# Upstream reconcile, December 2026

> **Historical record** (measured 2026-12-20, checked again 2026-12-27). Kept for the reasoning and measurements. For the current
> state see [CERTIFICATION_STATUS.md](../../status/CERTIFICATION_STATUS.md) and [ROADMAP.md](../../status/ROADMAP.md).
>
> Two things changed later. The oracles described here were replaced on 2026-12-22 by builds with only the needed patches. Class d
> below lists parts that FVSjl did not model at the time; FIAVBC with its NSVB volume, biomass and carbon has been ported since.

FVSjl (master `154edcfb`) compared with new upstream Fortran:

- **FVS**: `ForestVegetationSimulator` `1cdc1412..5fa2d247` (origin/main), plus the pre-`1cdc1412` commits that the old
  oracle buildDirs did not contain: `abe179c7` (Fiavbc nfs fix), `79e1b257` (Fiavbc warning adjustment), `60c3adeb`
  (Loccode update). `66a5e14e` and `3ba07316` were already in the old buildDirs, so they are not part of this delta.
- **NVEL**: `volume/NVEL` from the old buildDir copies (pre-`4fa39a0`) and `38548071` up to `3d9780d` (vollib 20261210,
  20261216, the d-diaz warning fixes, and "Refix r9clark number out of range problem").

The new oracles are `/workspace/.fvsup/oracles/FVS{v}_up`. They were built from `/workspace/.fvsup` branch
`upstream-1220`, which is NVEL `3d9780d` plus the two existing local oracle patches: r9clark keeps cubic volume on
ERRFLG=12 when a tree has more than 20 logs, and the fia_rm LOG10 guard. The new goldens are in
`/workspace/.fvsup/goldens/<v>/`.

## Legend

| class | meaning |
|---|---|
| a | no-op for FVSjl: whitespace, declarations, dead or debug-only code, or object code that compiles identically |
| b | I/O, API or DB plumbing that FVSjl does not model (API stop points, in-memory DB, version strings, file-open retries) |
| c | semantic change in something FVSjl models: ported (or already matching) and measured |
| d | semantic change in something FVSjl does not model (FIAVBC/LFIANVB, ECOREG, NVB biomass, R6 zone-2 Behre) |

## Counts

The tables below have one row per file-level hunk group: 70 classified rows, plus one cross-reference row for the
NVEL pointer bump.

| class | rows |
|---|---|
| a | 27 (one of them, R4 Forest 17, measured inert) |
| b | 15 |
| c | 22 (all ported or confirmed already matching, and measured) |
| d | 6 (FIAVBC/LFIANVB ×3, ECOREG, NVB biomass, R6 zone-2 Behre) |

## Measurement

The **tiered fast tier** compared FVSjl at the branch tip with the new-oracle goldens. It used a scratch overlay of
`test/fixtures/tiered` with the new goldens copied over (`/workspace/.upport_scratch/tnew`). Results per variant are in
the section "Tiered vs new oracles" below.

The **kernel grids** ran private gfortran drivers linked against the new NVEL objects (old objects for the A/B). They
were compared with the FVSjl kernels bit for bit.

**Keyword cases** were private keyfiles, each run through `FVS{v}_up` and through FVSjl `run_keyfile`. The `.sum`
files were then diffed.

## FVS (1cdc1412..5fa2d247)

| file / hunk | commit | class | FVSjl | action / measurement |
|---|---|---|---|---|
| `oc,op/common/PRGPRM.F77` MAXTRE 2000→3000 | 58f1b2a4 | c | `olympic.jl`, `oregoncoast.jl` | override removed (b581c2a5); OC/OP TreeList row counts now match |
| other `*/common/PRGPRM.F77` whitespace | 58f1b2a4 | a | — | — |
| `vwc/morts.f:427` `IF((1.0-RIP).LT.0.001) RIP=0.001` | 58f1b2a4 | c | `westcascades/mortality.jl` | ported (1365f68b); WC/PN tiered exact |
| `vwc/morts.f`, `op/morts.f`, `ak/morts.f` WKIT2/PRM inits | 58f1b2a4 | a | — | WKIT2 is read only by the debug WRITE; PRM is set before every use |
| `ak/blkdat.f`, `ak/ccfcal.f`, `ak/estab.f` (comment, dummy args, DO restyle) | 58f1b2a4 | a | — | — |
| `ak/sitset.f` LOGICAL removal, `VOLEQ(11:11)=' '` | 58f1b2a4 | a | — | the VOLEQ is 10 chars; byte 11 is never read |
| `base/comprs.f` INT() casts | 58f1b2a4 | a | — | DECAYI is already INTEGER |
| `base/errgro.f` FVS14 text (one space after WARNING:) | 58f1b2a4 | c | `io/errgro.jl` | ported (97c4e551); FVS_Error Message cells match in 18 variants |
| `base/evmon.f`, `stats.f`, `intree.f`, `fvs.f`, `main.f` declarations | 58f1b2a4 | a | — | — |
| `cs/sitset.f`, `ie/cftopk.f`, `oc/dgf.f`, `organon/vols.f`, `fire/base/fmsvol.f` unused vars | 58f1b2a4 | a | — | — |
| `fire/base/fmcroww.f` LDDUM init | 58f1b2a4 | a | — | — |
| `vbase/disply.f` STD width | 58f1b2a4 | b | — | text header only |
| `vbase/initre.f` MRCHLMTS=INT(ARRAY(1)) | 58f1b2a4 | a | — | — |
| `vbase/initre.f` STDINFO ECOREG ADJUSTL + `(:4)`; `vdbsqlite/dbsstandin.f` ECOREG(:4) | 58f1b2a4 | d | — | FVSjl does not carry ECOREG (used only by FIAVBC/NVB_REGION_CHECK) |
| `vdbsqlite/dbsreference.f` declarations/addcol | 58f1b2a4 | b | — | — |
| `dbsqlite/dbs_fiavbc_trls.f`, `dbsatrtls.f`, `dbstreesin.f`, `dbstrls.f` declarations | 58f1b2a4 | a | — | — |
| `vvolume/fvsvol.f` declarations + FVSVOLCOM order | 58f1b2a4 | a | — | COMMON reorder only |
| `.gitignore`, build files | 58f1b2a4, 55031462, ba71d30e | a | — | — |
| `*/grohed.f`, `vbase/revise.f`, `canada/*/revise.f`, `common/INCLUDESVN.F77` | 7048505d | b | — | version and revision strings |
| `vbase/cuts.f` `DIST(ITRN,OMERCARBREM,PCT)` (was OMERBIOREM) | 7048505d | d | — | FIAVBC was not modeled then; ported since |
| `dbs/dbscase.f`, `dbsqlite/dbscase.f` SVN length | 7048505d | b | — | — |
| `base/main.f` | 7048505d, b76704fb | b | — | — |
| `base/grincr.f`, `canada/bc/grincr.f`, `base/fvs.f` TSTV1(1/2/13) refresh before stop points 1 and 7 | 1866f7ba | b | — | only the API stop/restart reads them between the refresh and the normal EVTSTV |
| `base/opexpn.f` year-0 activity copies share PARMS except COMPUTE | 1866f7ba | a | — | FVSjl copies parameters per activity; it has no shared PARMS capacity to exhaust |
| `base/apisubs.f` (1866f7ba, 5d725206, abe179c7, 60c3adeb) | several | b | — | API only |
| `common/VOLSTD.F77` + `vvolume/fvsvol.f` CFLDIA/CFLVOL/BFLDIA/BFLVOL; `ie/vols.f`, `organon/vols.f` per-tree zeroing and ECVOL logs | 1866f7ba | c | econ log capture | already matching: FVSjl takes cubic logs from the cubic call and board logs from the board call, cleared per tree; western `econ` tiered cases exact |
| `dbsqlite/DBSCOM.F77`, `dbsopen.f`, `dbsclose.f`, `dbsblkd.f`, `dbstables.f` (in-memory DB, table list) | 1866f7ba, 5315d09e | b | — | — |
| `base/version.f90`, `base/main.f90` | b76704fb, 5315d09e | b | — | — |
| `vbase/initre.f` STDINFO: KODFOR/FORKOD only if field 1 is non-blank | b76704fb | c | `keyword_dispatch.jl` STDINFO | ported (1841bc9b); private `cs_std2.key` 0 diffs (18 cells before) |
| `base/algcmp.f`, `base/evcomp.f`, `base/algkey.f` symbolic EM operators + trailing-`&` continuation | 5d725206 | c | `event_monitor.jl`, `kw_if!` | ported (99e76b16); private `cs_emsym1-4` 0 diffs (74 cells before) |
| `vbase/initre.f`, `metric/vbase/initre.f`, `canada/bc/initre.f` VOLUME/BFVOLUME always immediate + FVS55; VOLEQNUM in IF → FVS55 | 5d725206 | c | `kw_volume!`, `kw_bfvolume!`, `volume.jl` | ported (f3066c74); kwcov cs/ls/ne volume+bfvolume 0 diffs (27/27/27 and 1/1/1 before) |
| `base/volkey.f` drops 217/218; `base/oplist.f`, `metric/base/oplist.f` ITRSL | 5d725206 | c | `volume.jl` read-time replay | part of f3066c74 |
| `metric/base/mcnvrt.f` VOLUME/BFVOLUME conversion removed | 5d725206 | b | — | FVSjl BC/ON go through the same immediate path |
| `base/errgro.f` FVS55, FVS12 texts | 5d725206 | c | `io/errgro.jl` | f3066c74, 99e76b16 |
| `mistoe/misint{ca,oc,ws}.f` AHGP species 11..MAXSP = 1.0 (duplicate DATA removed) | 5d725206 | c | `inlandempire/mistoe_tables_west2.jl` | ported (529080cc); tables bit-equal to private MISINT dumps; CA/OC/WS mistletoe tiered exact |
| `vbase/initre.f`, `metric/vbase/initre.f`, `canada/bc/initre.f` MCDEFECT/BFDEFECT inside THEN..ENDIF scheduled (OPMODE LOPEVN) | 5315d09e | c | `kw_if!`, `cuts.jl` | ported (6a83f312); private `ifk` cs/ne 0 diffs (8/12/28 CS, 8/12/27 NE before) |
| `fire/base/fmdout.f`, `fire/vbase/fmfout.f`, `fire/vbase/fmpofl.f`, `fire/base/fmin.f` and metric copies: DB fire tables no longer gated on the text-report window | 5315d09e | c | `simulate.jl`, `dbs_output.jl`, `fmpofl.jl` | ported (da8e476c) |
| `metric/fire/*`, `metric/vdbsqlite/dbsfmpf.f` etc.: BC/ON `*_Metric` fire tables (Fuels, BurnReport, PotFire, PotFire_Cond) | 5315d09e | c | `dbs_output.jl` | ported (da8e476c); BC 90/90, ON 60/60 exact |
| `fire/base/common/FMFCOM.F77`, `fire/base/fminit.f`, `pg/fmppget.f`, `pg/fmppput.f` | 5315d09e | b | — | new flags and their save/restore |
| `fire/vbase/fmsoilheat.f` | 5315d09e | b | — | .out text report only |
| `fire/vbase/fmpocr.f` ICFPB gate | 5315d09e | a | — | the canopy profile is still computed every year |
| `fire/base/fmcrbout.f`, `fmchrvout.f` B==0 gates | 5315d09e | a | — | the default begin year is 9999, never 0 |
| README, Contributing | 5c81fcc2, c2105365, 5fa2d247 | a | — | — |
| `volume/NVEL` pointer | b76704fb, 5fa2d247 | — | — | see the NVEL table below |

## FVS commits before 1cdc1412 that the old oracles lacked

| file / hunk | commit | class | FVSjl | action / measurement |
|---|---|---|---|---|
| `vvolume/fvsvol.f:164-198,373` merch tops TOPD/BFTOPD passed to NVEL without ×BRATIO | abe179c7 | c | every western NVEL caller (see 68415801) | ported (68415801); all western tiered exact except 1 OC cell |
| `pn/sitset.f:202` LP (sp 11) SCFMIND=6 | abe179c7 | c | `engine/volume.jl` | ported (50dc3b9d); PN 110/110 |
| `ci/regent.f` small-tree DG (SDHCN) | abe179c7 | a | — | FVSjl already per-species (as 3ba07316); CI tiered exact |
| `ci,estb,strp/esinit.f`, `esout.f` file-open retry loops | abe179c7 | b | — | — |
| `base/errgro.f` FORMAT whitespace | abe179c7 | a | — | only the texts already ported changed |
| `vbase/revise.f`, INCLUDESVN | abe179c7, 79e1b257 | b | — | — |
| `vbase/initre.f` FIAVBC field-2 (cruise type) removal | abe179c7, 79e1b257 | d | — | FIAVBC was not modeled then; ported since |
| `vbase/setcubicdflts.f` FIAVBC NFS merch limits (LS, NE, PN) | abe179c7, 79e1b257 | d | — | only under FIAVBC MRCHLMTS=1 |
| `vdbsqlite/dbsstandin.f` NVB_REGION_CHECK call removed (no FVS43 on DB read) | 79e1b257 | c | `io/fia_database.jl`, `io/errgro.jl` | ported (97c4e551); CR FVS_Error ROWCOUNT exact |
| `vdbsqlite/dbsreference.f` LocationCode column | 60c3adeb | c | `io/dbs_output.jl` | ported (23d49a4c); all variants except BC |
| `vbase/evtstv.f` TSTV1(60)=KODFOR, `base/algkey.f` LOCCODE | 60c3adeb | c | `event_monitor.jl` | ported (23d49a4c); private `cs_loccode{,2}.key` 0 diffs vs FVScs_up |

## NVEL

| file / hunk | NVEL rev | class | FVSjl | action / measurement |
|---|---|---|---|---|
| `nsvb.f` outside-bark taper merch heights, `Ib2ObRatio`, VolFactor log rescale, DIBL/log DIB = NINT(DOB·ratio), topwood gate HT2PRD>MERCHL+STUMP+TRIM, BF no-sawlog topwood → VOL(2) | 20260326/20260410/20260415 (4fa39a0) | c | `engine/cr_nvb_vol.jl` + `data/centralrockies/nvb/s3_ob,s4_ratio_ob,*_jk,ref_spgrp.csv` | ported (3f1b83dd); 9,800-row kernel grid bit-equal (VOL1, VOL4+7, VOL2, Ht2TDCF, Ht2TDBF); CR 110/110 |
| `profile.f` TAPERMODEL `IF(DIB.GT.DBHOB*1.5) DIB=DBHOB` | 20261216 (3c9756a) | c | `cr_fw2_vol.jl` `_nvel_taper_cap` + FW2/F32/CUR/R5TAP callers | ported (a8c330d6); 25,118-row grid: cap changes VOL1 on 1,716 rows; jl+cap = new NVEL, jl-nocap = old NVEL |
| `profile.f` MINLENT revert | 20261210 | a | — | kernel 0 diffs |
| `mrules.f` R8 TRIM 0.5→0.3 | 20261210 | c | `r8clark_vol.jl` | ported (e8e60792); 162,624-row SN grid 0 diffs; SN tiered exact |
| `r9clark.f` Y/YL/YU out-of-range guards | 3d9780d | c | `r9clark_vol.jl` `_r9_ypow` | ported (82485f73); inert on all fixtures (0 rows differ) |
| `r9clark.f` / `r9logs.f` more than 20 logs | — | a | `r9clark_vol.jl` | no upstream change: upstream still zeroes VOL on ERRFLG=12. Both the old and the new oracle carry the local patch that keeps cubic; FVSjl keeps cubic too, so nothing diverges |
| `r9logs.f` NOLOGP=JLOG | 20261210 | a | — | R9LOGLEN increments NUMSEG and JLOG together |
| `f_alaska.f`, `f_other.f`, `r10tap.f`, `r10vol1.f`, `sf_zero.f` warning fixes | d-diaz PRs | a | — | identical object code |
| `f_west.f` FDBT_C1 init | d-diaz PR | a | — | caller `calcdia.f` only uses JSP 3-5 |
| `f_west.f` COR_WS JSPR / BH=4.5 | 20261210 | a | — | upper-stem-measurement path only |
| `r8init.f` R8_MHTS species mapping | 20261210 | a | — | only non-CLK R8 equations with CTYPE='F' and HT1PRD≤0; FVS uses Clark |
| `r6vol1.f` 32-ft Behre butt log (IAPZ=2) | 20261210 | d | — | reachable only through VOLEQNUM 632BEHW; FVSjl has no zone-2 Behre (pre-existing gap) |
| `volinit.f` Region 4 Forest 17 → PROFILE (R4MATTAPER, REGN=5 merch rules) for MAT equations | 20260223 (uncommented in 4fa39a0) | a (measured) | — | see "R4 Forest 17" |
| `volinit.f` VOLINITNVB biomass / weight; `fia_rm.f` DRYBIO(1); `regndftdata` weight factors | 20261210/20261216 | d | — | FVSjl does not compute NVB biomass |
| `getvoleq.f`, `vernum.f` (FSVegGETVOLEQ API, version) | 20261216 | b | — | — |
| licence / repo files | db4fa43, f7d4cf3 | a | — | — |

### R4 Forest 17

In the old buildDir `volinit.f` this block was commented out ("no R4 official notice yet (20260209)"). NVEL
20260223 enables it: a MAT equation with REGN=4 and FORST='17' goes through PROFILE (`R4MATTAPER` taper with R5
merch rules) instead of R4VOL.

Only UT (KODFOR 417 = IFOR 9) and WS (IFOR 13) can carry forest 417. WS uses R5 equations, and its fixture stand
at 417 (`0602051846471`) is exact against the new goldens. The UT fixture stand at 417 is bare, so I tested
privately in `/workspace/.upport_scratch/r4f17`. I moved UT stand 286789233489998 (MAT equations, MCuFt about
1,600) from 409 to 417 and ran it through `FVSut_up`, `FVSut_ctl` and FVSjl:

- The new oracle at 417 gives the same `.sum` as the new oracle at 409.
- FVSjl gives 0 of 6 `.sum` rows different and 0 of 98 FVS_TreeList records different (TCuFt, MCuFt, BdFt,
  Ht2TDCF) against `FVSut_up`.

So the change is inert for FVS's MAT calls. One limit: this stand has no board feet.

## FVSjl defects that the new inputs surfaced (not upstream changes)

| Fortran | FVSjl | fix | measurement |
|---|---|---|---|
| `bftopk.f:61-63` cone branch: `STUMP**3-HTMRCH**3.` and `STUMP**3. - PHT**3.` use REAL exponents, so they call powf | `engine/volume.jl` `bftopk` used x*x*x for all four | 2980602c | OC 24061836010900 none 2022 DF BdFt 5520.8574 → 5520.8564, equal to the new oracle (the old inputs never hit a cone case that rounded differently) |
| FFE FMSVL2 → NATCRS no-cut merch uses SF_HS (`fmsvol.f`) | `cr_dve_vol.jl` `cr_nocut_cuft` FW2 used a bisection surrogate | 3f1b83dd | CR 3026069010690 salvage: a tree at the 76.5 ft bucking cliff gave MCF 41.2 vs NVEL 40.5 once tops stopped being ×BARK; 7 Carbon cells now exact |
| ON potential fire: `metric/fire/vbase/fmpofl.f:154-161` and `fmcfmd2.f:654-661` leave 'ON' out of FMCFMD; only `canada/fire/bc/fmburn.f:396-404` selects ON fuel models | `fire/fmpofl.jl` re-selected models every year | da8e476c | the tables are new in 5315d09e: ON 720 PotFire_East_Metric cells → 0 |
| ON potential fire with FUELMODL in force (`fmcfmd2.f:85` LUSRFM return) or FIRECALC 1/2 (`fmcfmd2.f:528,662`): models are selected as in every variant | the da8e476c ON rule applied to these too | 34776a0b | kwcov_on re-goldened with FVSon_up: 139/150 → 150/150 |
| `metric/fire/base/fmin.f:2009` CANCALC field 2 `CANMHT = ARRAY(2)*MtoFT` | `keyword_dispatch.jl` read metres as feet for BC/ON | 34776a0b | kwcov_on `ffe_cancalc` Canopy_Ht/Canopy_Density now exact |
| FVSjl THINRDEN proportional cut TPA is a few ulp off FVS (identical in the old and new oracles) | — | **CLOSED 2026-12-20** (`rden-fix`: cuts.f DO 1100 boundary record) | SN scenario `s25_thinrden` 2015: SCuFt/BdFt 2471/12168 vs FVSsn_up 2472/12169. It matched the old .sum, and the R8 TRIM change moved the sum across a rounding boundary |

## Tiered vs new oracles

FVSjl at the branch tip, run on every tiered fixture case and compared with the new-oracle goldens:

| variants | cases | exact |
|---|---|---|
| AK 90, BC 90, BM 132, CA 100, CI 110, CR 110, EC 110, EM 132, IE 132, KT 110, NC 110, OC 100, OP 100, PN 110, SO 110, TT 110, UT 110, WC 110, WS 110 (tip 2980602c) | 2,086 | 2,086 |
| CS 70, LS 70, NE 70, SN 132 (measured at da8e476c; the later source changes are BFTOPK, western-only, and the ON/BC fire fixes in 34776a0b) | 342 | 342 |
| ON 60, BC 90 re-run at 34776a0b | 60 (+ BC counted above) | 60 |

All 2,488 cases are exact. No allowlist was used; every table, column and row was compared.

Starting points before this round of ports, measured against the same new goldens:

- CR: 339 cells.
- ON: 720 PotFire_East_Metric cells.
- BC: 50 table-presence cells.
- OC: 1 cell (the BFTOPK powf case).
- Western volumes before the bark port: most western cases differed in MCuFt, BdFt, Ht2TD*, Carbon and Econ.

## Expected divergences of the committed tiered goldens (old oracles)

These are measured, not inferred. The tip was run through the committed tiered harness against the committed (old-oracle)
goldens for every variant (`TIERED_VARIANTS=ALL`; raw mismatches, before any KNOWN_RESIDUALS allowlist). Since
the tip equals the new goldens in every case, each divergence is a cell where the old and new oracles differ.
The committed goldens, allowlist and tests were left unchanged.

| variant | cases diverging | cells | cells by file |
|---|---|---|---|
| AK | 90/90 | 11,007 | FVS_TreeList 8535, FVS_Summary 904, sum 874, FVS_CutList 508, FVS_InvReference 90, FVS_Carbon 58, FVS_EconHarvestValue 33, FVS_EconSummary 5 |
| BC | 20/90 | 50 | FVS_PotFire_Cond_Metric 20, FVS_PotFire_Metric 20, FVS_BurnReport_Metric 10 |
| BM | 132/132 | 17,677 | FVS_TreeList 14173, FVS_Summary 1264, sum 1193, FVS_CutList 776, FVS_InvReference 132, FVS_Carbon 62, FVS_EconHarvestValue 39, FVS_Error 33, FVS_EconSummary 5 |
| CA | 100/100 | 22,965 | FVS_TreeList 19128, FVS_Summary 1130, FVS_CutList 1122, sum 1064, FVS_DM_Stnd_Sum 131, FVS_InvReference 100, FVS_Error 90, FVS_DM_Spp_Sum 85, FVS_Carbon 57, FVS_EconHarvestValue 54, FVS_EconSummary 4 |
| CI | 110/110 | 3,512 | FVS_TreeList 2020, FVS_Summary 610, sum 608, FVS_InvReference 110, FVS_CutList 74, FVS_Carbon 43, FVS_Error 33, FVS_EconHarvestValue 12, FVS_EconSummary 2 |
| CR | 110/110 | 20,589 | FVS_TreeList 17581, FVS_CutList 1123, FVS_Summary 837, sum 793, FVS_InvReference 110, FVS_Carbon 54, FVS_Error 44, FVS_EconHarvestValue 22, FVS_PotFire 21, FVS_EconSummary 4 |
| CS | 70/70 | 70 | FVS_InvReference 70 |
| EC | 110/110 | 16,356 | FVS_TreeList 13413, FVS_Summary 1068, sum 985, FVS_CutList 648, FVS_InvReference 110, FVS_Carbon 52, FVS_Error 44, FVS_EconHarvestValue 32, FVS_EconSummary 4 |
| EM | 132/132 | 17,833 | FVS_TreeList 14879, FVS_Summary 1050, sum 985, FVS_CutList 655, FVS_InvReference 132, FVS_Carbon 54, FVS_Error 44, FVS_EconHarvestValue 29, FVS_EconSummary 5 |
| IE | 132/132 | 38,217 | FVS_TreeList 32268, FVS_CutList 1926, FVS_Summary 1910, sum 1772, FVS_InvReference 132, FVS_Carbon 99, FVS_EconHarvestValue 90, FVS_Error 11, FVS_EconSummary 9 |
| KT | 110/110 | 12,345 | FVS_TreeList 9654, FVS_Summary 1035, sum 912, FVS_CutList 521, FVS_InvReference 110, FVS_Carbon 50, FVS_Error 33, FVS_EconHarvestValue 26, FVS_EconSummary 4 |
| LS | 70/70 | 140 | FVS_Error 70, FVS_InvReference 70 |
| NC | 110/110 | 8,285 | FVS_TreeList 6043, FVS_Summary 837, sum 776, FVS_CutList 341, FVS_Error 110, FVS_InvReference 110, FVS_Carbon 42, FVS_EconHarvestValue 23, FVS_EconSummary 3 |
| NE | 70/70 | 70 | FVS_InvReference 70 |
| OC | 100/100 | 5,330 | FVS_TreeList 2408, FVS_Summary 1185, sum 1059, FVS_CutList 311, FVS_InvReference 100, FVS_DM_Stnd_Sum 81, FVS_Carbon 66, FVS_Error 60, FVS_EconHarvestValue 40, FVS_DM_Spp_Sum 16, FVS_EconSummary 4 |
| ON | 20/60 | 50 | FVS_PotFire_Cond_Metric 20, FVS_PotFire_East_Metric 20, FVS_BurnReport_Metric 10 |
| OP | 100/100 | 5,096 | FVS_TreeList 2544, FVS_Summary 1034, sum 1011, FVS_CutList 277, FVS_InvReference 100, FVS_Carbon 51, FVS_Error 50, FVS_EconHarvestValue 25, FVS_EconSummary 4 |
| PN | 110/110 | 37,359 | FVS_TreeList 32157, FVS_CutList 1892, FVS_Summary 1492, sum 1480, FVS_InvReference 165, FVS_Carbon 71, FVS_EconHarvestValue 51, FVS_Error 44, FVS_EconSummary 7 |
| SN | 132/132 | 2,575 | FVS_TreeList 1332, FVS_Summary 545, sum 536, FVS_InvReference 132, FVS_CutList 20, FVS_Carbon 8, FVS_PotFire_East 2 |
| SO | 110/110 | 36,104 | FVS_TreeList 31665, FVS_CutList 1558, FVS_Summary 1361, sum 1248, FVS_InvReference 110, FVS_Carbon 62, FVS_EconHarvestValue 49, FVS_Error 44, FVS_EconSummary 7 |
| TT | 22/110 | 22 | FVS_Error 22 |
| UT | 110/110 | 1,858 | FVS_TreeList 1201, FVS_Summary 252, sum 207, FVS_InvReference 110, FVS_CutList 46, FVS_Carbon 20, FVS_Error 11, FVS_EconHarvestValue 9, FVS_EconSummary 2 |
| WC | 110/110 | 18,526 | FVS_TreeList 15113, FVS_Summary 1170, sum 1129, FVS_CutList 830, FVS_InvReference 110, FVS_Error 66, FVS_Carbon 59, FVS_EconHarvestValue 45, FVS_EconSummary 4 |
| WS | 110/110 | 23,917 | FVS_TreeList 20093, FVS_Summary 1202, sum 1120, FVS_CutList 1111, FVS_Error 110, FVS_InvReference 110, FVS_EconHarvestValue 69, FVS_Carbon 56, FVS_DM_Stnd_Sum 29, FVS_DM_Spp_Sum 11, FVS_EconSummary 6 |
| **all** | **2,290/2,488** | **299,953** | |

What drives each divergence:

- **TreeList, CutList, Summary, sum, Carbon, Econ** (western volume columns MCuFt, BdFt, Ht2TDCF, Ht2TDBF, MAI,
  RMCuFt and the merch carbon): the fvsvol tops change (abe179c7). CR also has the NSVB change and the taper cap
  (TCuFt). SN has R8 TRIM (BdFt).
- **InvReference**: LocationCode in every variant except BC and TT, plus PN CFSawMinDBH for LP.
- **Error**: the FVS14 text in the western variants and LS, and the dropped FVS43 rows in CR.
- **DM tables** (CA, OC, WS): mistletoe AHGP.
- **Metric fire tables** (BC, ON): the new tables count as PRESENCE mismatches.
- **TreeList row counts** (OC, OP): MAXTRE.

Pkg.test runs only the CORE set of `test_tiered.jl` (BM, EM, IE, SN), so its tiered testset is expected to show the
BM, EM, IE and SN rows above.


## Gates (tip 1add8408)

| gate | result |
|---|---|
| `test/unit/test_upstream_1220.jl` | 61/61 pass: 17 tiered cases, 19 keyfile cases, 4 ON FFE keyword cases, NSVB grid |
| test_multicycle + test_allocation | 366/366 pass |
| full `Pkg.test()` | 136,366 pass / 5,681 fail / 1 error / 32 broken (142,080). Master 154edcfb in the same environment: 142,011 / 0 / 1 / 7 |

The single error appears on master too: `test_em_bare_ingrowth` gets "no such table: FVS_STANDINIT_COND" because the shared FIA database lost that table. It is environmental. The database is opened read-only.

Broken rose by 25 in "SN all-species coverage". That test has a tolerance branch, and the R8 TRIM 0.3 change moves BdFt into it. The other new broken test is in `s3_density`.

### What the 5,681 failures are

They come from 768 unique failing test name/locations, all assertions against values from the old oracles. The failing set at 1add8408 is identical to the one at fcc2e5cd.

- 540 are in the kwcov, keyword_coverage and tiered harnesses. Each of these cases was re-run with the new oracles and compared table by table:
  - kwcov_east_ffe: 192/192 exact.
  - kwcov_on: 150/150 exact, after 34776a0b.
  - kwcov_ext: 116/116 exact.
  - kwcov_variants volume/bfvolume: exact (the same keys as the `_U_KW` cases).
  - keyword_coverage SN scenarios: 35/36 exact. The other one is `s25_thinrden`, a pre-existing THINRDEN TPA ulp drift. See the defects table.
  - Tiered: 2,488/2,488 exact.
- 228 are hard-coded old-oracle values in other unit and integration tests. Their mismatches fall in the categories below. They were not each re-run on a new oracle.

Mismatch tuples by category:

| category | count |
|---|---|
| InvReference LocationCode | 342 |
| sum MCuFt | 273 |
| sum BdFt | 273 |
| MAI | 172 |
| BC/ON metric FFE table presence: PotFire_Cond | 102 |
| BC/ON metric FFE table presence: Fuels | 93 |
| BC/ON metric FFE table presence: PotFire_East | 93 |
| BC/ON metric FFE table presence: BurnReport | 84 |
| OC/OP TreeList ROWCOUNT (MAXTRE) | 77 |
| Carbon merch | 32 |
| FVS_Error Message (FVS14/FVS43) | 28 |

Also present, without a count: FVS_Summary and TreeList volume and Ht2TD columns.

The committed goldens and tests were not edited and no allowlist entry was added. Re-goldening them from the new oracles is a separate, reviewable step.

### Revert checks

Each fix was reverted on its own in a scratch worktree, then `test_upstream_1220.jl` was run. These reverts make it fail:

| revert | failing tests |
|---|---|
| western bark | 9 |
| PN SCFMIND | 1 |
| MAXTRE | 2 |
| errgro FVS14/FVS43 | 3 + 11 |
| LocationCode | 13 |
| fire metric tables | 4 |
| BFTOPK | 1 |
| R8 TRIM | 1 |
| TAPERMODEL cap | 2 |
| mistletoe AHGP | 2 |
| VOLUME/BFVOLUME immediate | 6 |
| volume keywords inside IF | 6 |
| STDINFO blank forest | 1 |
| EM symbolic ops | 1 |
| NSVB | 1 |
| SF_HS | 1 |
| ON potfire/CANCALC | 4 |

Two fixes cannot be made to fail. The r9clark guards (82485f73) and the WC/PN RIP guard (1365f68b) are unreachable with valid inputs, which matches their upstream purpose.

## Re-bless from the new oracles (2026-12-20)

This is the intentional oracle change. Every re-blessed value was produced by running the case's own key on a new
oracle, `/workspace/.fvsup/oracles/FVS<v>_up` (FVS 83498542 = upstream 5fa2d247 + the build fixes, NVEL efa131c,
`/workspace/.fvsup/tools/build_up.sh`). None comes from jl output. Before installing a value, the same case was run on the
control build of the OLD source, `/workspace/.fvsup/oracles/control/FVS<v>_ctl`, and that run had to reproduce the
previously committed value. Files whose new-oracle output is unchanged were left as they were.

| category | commit | what | check |
|---|---|---|---|
| tiered fixtures (24 variants) | 63a54b51 | every output file from `/workspace/.fvsup/goldens/<v>`; 100 new BC/ON metric fire tables; `PROVENANCE.toml` per variant (oracle path + sha256, build script, FVS/NVEL commits) | byte-identical to the independent `/workspace/.upport_scratch/tnew` regeneration: 15,876 files, 0 differ |
| kwcov / keyword_coverage | f2c2a456 | kwcov_ffe (CS/LS/NE 192), kwcov_on 150, kwcov_ext 116, kwcov 198 `.live.sum`, 37 SN `keyword_coverage/scenarios/ft_*/*.sum` (now tracked) | ctl reproduced 198/198 kwcov and 37/37 SN baselines |
| other fixtures and scenario goldens | 916bdb0b, 28ab86da | 271 files in 29 groups, listed with oracle paths, sha256 and recipes in `test/fixtures/REBLESS_2026-12-20.toml`; WPBR in `test/fixtures/wpbr/PROVENANCE.toml` | ctl reproduced every previous file |
| hard-coded literals | aa17839f | 27 test files (literal edits, plus provenance notes on fixture-based tests); each edited value carries a `RE-BLESSED 2026-12-20 from FVS<v>_up` comment | ctl reproduced every previous literal |

Recipes worth knowing:

- **WPBR.** The shipped IE oracle links the `exbrus.f` stub. The WPBR goldens therefore come from a private relink:
  FVSie_up's own objects, with the real `/workspace/.fvsup/wpbr` compiled in
  (`/workspace/.upport_scratch/rebless/wpbr/build_wpbr.sh`). The same relink of FVSie_ctl's objects reproduces all 8
  previous goldens. On the 3 non-BRUST keys the new relink equals FVSie_up.
- **NC Region-7 BLMVOL tuples** (`test_nc_r7_blmvol.jl`). These come from the standalone `/workspace/.ncwork/blmdrv.f` driver, run with
  MTOPP = 5 as the new `fvsvol.f` passes it (abe179c7, no ×BARK), linked from FVSnc_up's objects. Run with
  MTOPP = 5·BARK, the old driver gives the previous tuples on both the old and the new objects, so BLMVOL itself is
  unchanged.
- **OC/OP MAXTRE** (`test_variant_maxtre_live.jl`). Upstream raised MAXTRE from 2000 to 3000, so the inventory-dead TreeIndex moves
  from 1996-2000 to 2996-3000.
- **VOLUME override** (`test_volume_override.jl`). The old assertion "cycle-0 untouched" encoded the deleted `volkey.f`
  ICYC.EQ.0 skip. FVSsn_up gives 1990 merch cubic 885 with VOLUME and 1149 without; the test now asserts those values.
- **SCREEN keys** (`dead_fint`) write no `.sum`. Their rows were taken from the new oracle's `.out`.

Values no oracle can produce: none were found. Every literal that changed under the new oracles was traced to a
keyfile run on FVS<v>_up, an object-level driver linked from FVS<v>_up's own objects (BLMVOL), or the private WPBR
relink. Literals that are synthetic, hand-computed or FVSjulia-derived did not change under the new oracles and were
left alone.

### Regression fixed while re-blessing: STDINFO blank forest (1841bc9b)

1841bc9b stopped STDINFO from running FORKOD on a blank forest field (`vbase/initre.f:887-890`). It did not port the
matching `initre.f:383 IF(KODFOR .EQ. 0) CALL FORKOD` at PROCESS. As a result, `sn.key` (blank-forest STDINFO) kept KODFOR 0 and
printed zero volumes. FVSsn_up stamps KODFOR 80106 and writes the FVS03 warning. The fix (`keyword_dispatch.jl`
`_stdinfo_forkod!`, called at PROCESS when the forest code is still 0) makes all 44 `sn.key` summary rows (4 stands)
equal FVSsn_up's, and fixes `test_io_formats` D19.

### Gates after the re-bless (tip aa17839f; the snapshot and doc commits on top change no source)

| gate | result |
|---|---|
| full `Pkg.test()` | 142,072 pass / 0 fail / 1 error / 7 broken (142,080) |
| tiered `TIERED_VARIANTS=ALL` (committed new-oracle goldens) | 2,488/2,488 cases exact; 24,941,334 cells compared, 0 mismatches; KNOWN_RESIDUALS empty, 0 stale |
| test_allocation + test_multicycle | 366/366 pass |
| `snapshot.jl` (BM, EM, IE, SN; jl-vs-jl) | before: 528/528 cases differ, all at the first kind `sum` (expected: the new-oracle goldens of every BM/EM/IE/SN tiered case differ from the old ones, and jl now equals the new ones). Re-blessed via snapshot.jl's own `bless` path at aa17839f (TIERED_THREADS=1), then `check` at TIERED_THREADS=4: bit-identical, 528 cases |

The error is the same one master shows: `test_em_bare_ingrowth` gets "no such table: FVS_STANDINIT_COND" from the shared
FIA database (environmental; the coordinator's FIA-DB branch fixes it).

The 7 broken tests are exactly master's 7, one by one:

- `test_growth.jl:30`: DG COR 6-decimal stamp.
- `test_dbs_compute.jl`: 2, MYBA = BBA.
- `test_nohtdreg.jl:92`: HT-DBH fit tail.
- `test_fire_biomass.jl:180`: CWD per-class re-sum.
- `test_rothermel.jl:151`: fuel-load accumulation order.
- `s22_compress` in the SN keyword-coverage drop-in.

All of them are doctrine #9 sum-order or final-rounding ULP cases that predate this branch. The 25 SN all-species
tolerance-branch cases and the `s3_density` case that were broken at 1add8408 now pass strictly: their goldens are the new
oracle's. No Unexpected Pass error was raised.

## Open items

- **`s25_thinrden` THINRDEN per-tree TPA ulp drift** (SN `keyword_coverage` scenario). (Closed later, see below.) This was a real jl drift. It is
  not an allowlist entry. The proportional THINRDEN cut leaves per-tree TPA a few ulp off FVS, in both the old and the new
  oracle. Against the new baseline, 2015 SCuFt/BdFt is 2471/12168 (jl) vs 2472/12169 (FVSsn_up). The test was **not**
  marked `@test_broken`: `test_keyword_coverage` compares `.sum` cells within ±1 rendered unit (`_kc_sumdiff`, fail only
  if d > 1), so the case passes, and a `@test_broken` would be reported as an Unexpected Pass error.

## Addendum 2026-12-20 — local crash guards narrowed (9f4c056d)

The one oracle delta with no upstream cause (FIA CS 286469543489998, every column from 2044) came from our own July
crash patch 05309d9c, re-applied in 68f35a95: `varmrt.f` `IF(TEMSUM .LE. 0.)` (SN/NE/CS/LS/CR) also skipped upstream's
NPASS step-down for a negative TEMSUM (cycle 4: TEMSUM −4.904, upstream ADJUST −0.4232, NEW NPASS −42 ⇒ 2054 TPA 483;
guarded build 490). The previous eastern sweep oracles predate that recompile, which is why they agreed with jl. The
`htdbh.f` guard `MIN(H-4.5,0.9999*P2)` likewise clamped heights in [0.9999·P2, P2) where upstream is finite, and jl had
copied it. Both now fire only at the upstream crash point; sn/ne/cs/ls/cr rebuilt, their tiered goldens regenerate
byte-identically, and the corrected FVSls_up reproduces `east_sweep/ls_18655882010661`, which the guarded build could not.

## Update 2026-12-20 (evening)

`s25_thinrden` is closed: the drift was FVSjl's THINRDEN cut loop, not ulp noise. FVSjl skipped the cuts.f DO 1100 label-955
boundary record (PREM rescaled by XMORE/CUT, then the iterative RDCLS search) and summed RDCLS out of IND1 order with Julia
`^` instead of powf. Fixed on `rden-fix` (merged through integ-1220b); test_thinrden_boundary covers through/below/above/eff 0.5/
DBH-window cases against FVSsn_up.
