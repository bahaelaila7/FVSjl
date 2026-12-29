# DEBUG text of the growth and volume routines

What a DEBUG card makes FVS write to the main report in the large-tree growth routines and in the volume routines, and what FVSjl writes.
Counts are the WRITE statements to JOSTND in the Fortran sources the programs are built from (comments left out); a file several variants link counts once.

Code: `src/io/debug_growth.jl`, `src/io/debug_findag.jl`, `src/io/debug_volume.jl` (VOLS, FVSVOL, CFVOL, NBOLT, Ontario), `src/io/debug_nvel.jl` (what VOLINIT
returns: every log array and volume), and `D = dbg(s, "…")` lines in `src/variants/*/{diameter_growth,height_growth}.jl`.
Test: `test/integration/test_debug_trace_growth_volume.jl`, cases in `test/fixtures/debug/growth_volume/cases.txt`.
"Compared" means: whole report against FVS<v>_up, no differing line except those named below.

## Growth

DBCHK name: the routine's own, except where "caller" is given.

| Routine | Files | Statements | Ported | Compared in | Not ported, why |
|---|---|---|---|---|---|
| DGF | one per variant (24) | 248 | 245 | all variants | on/dgf.f:539, :541 (LHYBRID is set .FALSE. in :404); ws/dgf.f:558 (ISTAGF is always 0 there) |
| DGDRIV | 23 files; wc/dgdriv.f also in PN | 438 | 438 | all variants | |
| DGFASP | ut/dgfasp.f (BM CI EM IE SO TT UT); caller DGF | 1 | 1 | the variants with aspen in the test stand | |
| FINDAG | 20 files; caller HTGF | 93 | 93 | through HTGF, all variants | FINDAG called by CRATET and REGENT prints there under the caller's name: with those routines |
| HTONT | canada/on/htont.f; called by HTGF twice a tree | 1 | 1 | ON | the calls of CRATET (height dubbing) are with CRATET: one line a dubbed tree, under the name HTONT |
| HTCALC | ak bm ca on ec ls nc pn sn so wc ws; caller HTGF, FINDAG | 126 | 126 | through HTGF | the calls of SITSET (BM EC NC OP PN SO WC WS): with SITSET |
| HTDBH | cs ls ne on sn (elsewhere it has no trace) | 24 | 24 | CS LS NE ON SN | the calls of CRATET (height dubbing) are with CRATET, see below |
| HTGF | 23 files; wc/htgf.f also in PN | 301 | 300 | all variants | ut/htgf.f:627 stands behind a GO TO and is never reached |

## Volume

| Routine | Files | Statements | Ported | Compared in | Not ported, why |
|---|---|---|---|---|---|
| VOLS | ie/vols.f (20 variants), organon/vols.f (OC OP), canada/bc, canada/on | 24 | 24 | all variants; ORGVOLS in OC, and in OP up to live's stop | |
| FVSVOL | vvolume/fvsvol.f (all but BC, ON): NATCRS 28, OCFVOL 4, OBFVOL 4, GETEQN 4 | 40 | 32 | all 22 variants; FIAVBC in IE SN CR NE UT; methods 0, 2, 5 of VOLUME and BFVOLUME | OBFVOL: METHB 8 becomes 6 at the keyword, nobody else calls it; GETEQN: its only caller NATCRZ is linked in BC and ON, not here |
| CFVOL | ls/cfvol.f (CS LS NE ON SN) | 5 | 5 | CS LS NE SN ON | |
| MIN | canada/bc/min.f; caller CFVOL (BC) | 13 | 13 | BC | |
| CFVOL | ie/cfvol.f, kt/cfvol.f | 4 | 0 | | not DEBUG text (a message about SMDIA > 120, METHC 2 or 3, which the keyword turns into 6) |
| NBOLT | cs ls ne sn, canada/on/nbolt.f; caller CFVOL, VARVOL | 30 | 30 | CS LS NE SN ON | |
| VARVOL | canada/on/varvol.f | 18 | 18 | ON; NATCRS (method 6) in the same private program | |
| GVRVOL | ls/gvrvol.f; name VARVOL | 15 | 15 | ON with method 5 in a private program with docs/patches/livecrash_on_nvel_call_args.patch; FVSon stops at its R9VOL call | CS LS NE link it and never call it |
| VOLONT | canada/on/volont.f | 6 | 6 | ON | |
| OLDGRO | volume/fvsoldgro.f | 1 | 0 | | called by OBFVOL only, which no run reaches (METHB 8 becomes 6 at the keyword) |
| ECVOLS | base/ecvols.f | 2 | 2 | CHEAPO cases of the report test | under LECBUG of the CHEAPO card, not under DEBUG; written by io/report_cheapo.jl |
| ORGFERT | organon/orgfert.f | 3 | 0 | | nobody calls it |
| LOGS | nc/logs.f | 1 | 0 | | a message without DEBUG; its caller BFVOL runs for METHB 2 or 3 only |
| CUTQFA, VOLKEY, COVOLP, ORG_INTREE | base/, vorganon/ | 35 | | | with the base routines, see DEBUG_TRACE_BASE.md |

organon/start2.f, mortality.f and htgrowth.f write only `SYSTEM OVERFLOW` to the terminal; fiavbc/ has no statement for JOSTND.

NVEL (volume/NVEL) writes to unit LUDBG, the file Debug.txt, under flags of its own (`DEBUG%MODEL`, `ANY_DEBUG`). They are set only through the entries for outside
callers (VOLLIB09, VOLAPSS), never by FVS, so no run can switch them on: blmtap 4, blmvol 8, profile 10, profile2 4, r4d2h 4, r9clark 38, r9clarkdib 4, r9logs 21,
volapss 6, volinit 12, volinit2 2, vollib09 6, vollibcs 4 statements.

`FVSVOL` shows everything VOLINIT returns, also arrays the simulation never uses. `nvel_out` computes them a second time for the trace, by equation family:
R9CLARK (8xx and 9xxCLKE), PROFILE (FW2, F32, WO2, CZ2, CUR, DEM), R4VOL, R6VOL, BLMVOL, R10VOL, DVEST with its regional equations, R9VOL (9xxDVEE), NVBC and the woodland
equations. The families that only a VOLEQNUM card reaches have cases of their own:

| Equations | Case | What VOLINIT returns |
|---|---|---|
| old R8CLARK, 8x4 8x7 8x8 8x9 CLKE (r8vol2.f:1605) | sn_ck1, sn_ck2, sn_ck3 | volumes, merch heights and all log arrays |
| 100JB2W (profile.f with r1tap.f) | ie_jb, ie_jb2 | volumes, merch height and all log arrays |
| 5xx and 6xxTRFW | wc_trf, ca_trf | volumes only: PNWTARIF has no log array or merch height among its arguments (volinit.f:302), and live prints zeros |
| 8xxDVEE (r8vol.f) | cs_r8v | volumes and the merch height, no logs |
| 200CZ3W, 203CZ3W | cr_cz3 | error 9, no volume: the equation needs a diameter up the stem, which FVS does not give (profile.f:239) |
| H00SN2W, H01SN2W | ca_trf | error 4, no volume: the equation needs a merch height, which FVS does not give (r12vol.f:38) |
| 223DVEW122 | cr_cz3 | not reached: voleqdef.f does not know the number, so the VOLEQNUM card is refused and BH_NonSawPP (r2oldv.f:485) never runs |

ie_jb and ie_jb2 are compared with a private FVSie with docs/patches/livecrash_nvel_jb2_dib_unset.patch, sn_ck3 with a private FVSsn with
livecrash_nvel_r8clark_old.patch; the plain programs stop at the first such tree (profile.f:1403, r8vol2.f:1806).

TOTHT (r8vol2.f:889) sets its height argument to 47.49 for a tree of 47.5 ft and more that is thinner than the class top and below the minimum form
class. The argument is VOLS's H, so the board call, "BOARD SECTION" and "NORMAL HT" show 47.49 (sn_ck3, cs_r8v). The volumes use it too (`natcrs_h` and
`r8_call_h`, src/engine/r8vol.jl; VOLEQNUM cases sn_80804_y_thin, cs_905_y_thin, cs_905_y_thinv).

## Values live never sets

FVSjl writes the value given here; the test leaves them out.

| Where | Value | Live | FVSjl |
|---|---|---|---|
| fvsvol.f, "HTTYPE,H,I1 =" | I1 | a leftover number | 0 |
| ie/vols.f, first "ENTERING NATCRS" line of a call | CTKFLG, BTKFLG | mostly what the call before left; F F, T T or T F at the first call, different from stand to stand; F F again in a KT stand | T T in CI, T F in UT and TT, else F F at the first call, then what the call before left |
| organon/vols.f:287 under ORGVOLS | VM | 0 at the inventory, then a leftover number; stops the program in OP | 0 |
| fvsvol.f, "OCFVOL IN:" | VN, VM, VMAX | leftover numbers | 0 |
| organon/vols.f under ORGVOLS, after an error of ORGANON's volume routine | BBFV | a leftover number, then live stops | 0 |
| ws/htgf.f:307 | ITLAT | a leftover number | 0 |
| pn, wc htgf.f | MAPPHD where no group applies | a leftover number | 0 (OP: live's own value) |

## Where live stops in its own trace

Live ends with a run-time error or a floating-point trap; FVSjl writes the line and goes on.

- Format 9650 of bm, ci, em, so, tt and ut htgf.f prints the integer IXAGE with F5.0.
- tt/dgf.f:639 (format 9003) prints CR, which is not set for species whose equation has no crown term.
- ws/htgf.f:902 (HGUESS, XMOD) and :905 (MAXHTG), not set for some species.
- op/dgf.f:475 (format 8000) for red alder: CR and BAL not set.
- organon/vols.f:287 in OP (VM).

These lines were compared with private copies of the live programs in which the unset variable or the format was put right; HTGF of BM, CI, EM, SO, TT, UT
and WS and DGF of TT and OP went through that way.

## Calls in other routines

- Height dubbing (CRATET) calls HTDBH ahead of its own line "INVENTORY EQN DUBBING" in CS, LS, NE, ON and SN: written there, compared by
  test_debug_trace_base.jl.
- FMSVOL and FMSVL2 (fire model) call NATCRS, OCFVOL or CFVOL each time, whether or not FMSVOL's own line is asked for. `dbg_fmsvol!(s, sp, d, h, xht; dead)` writes the text of
  that call ahead of FMSVOL's line when FVSVOL or CFVOL is on. Callers: FMCROWE, FMCFMD (UT, TT, CR), FMCWD (CWD1, CWD2, CWD3), FMSALV, FMSCUT, FMSOUT, FMDOUT, FMCRBOUT, SVCWD and the Event
  Monitor functions SNAGS, SALVVOL and TREEBIO. Compared in test_debug_trace_extensions.jl, ie_vol_1 and sn_vol_1. FMHIDE is linked, but nothing calls it; the calls in FMSVOUT are
  behind `if (i.lt.0)`.
- REGENT, ESSUBH and ESCPRS pass their own DEBUG to HTCALC, BALMOD and FINDAG. These calls are made (src/io/debug_regen.jl, escprs!) and compared by
  test_debug_trace_regeneration.jl.
