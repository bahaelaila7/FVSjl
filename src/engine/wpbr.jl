# =============================================================================
# White Pine Blister Rust (WPBR) model — wpbr/*.f
# =============================================================================
# Third port of the FVS insect/pathogen event-extension family (after DFB and
# DFTM). WPBR is a *canker* pathology model for 5-needle (white) pines: a stand
# rust index (RI) + per-tree growth index (GI) drive expected-canker generation
# (BRECAN), canker growth (BRCGRO), and canker-status → top-kill + mortality
# (BRTSTA/BRCGRO), feeding growth-loss + mortality back into the FVS treelist.
#
# FVS structure (wpbr/, 43 files):
#   * BRIN    (brin.f)   — the WPBR keyword-block reader (keywds.f option 75,
#                          keyword name "BRUST"; cf. DFB=100, DFTM=7, RD=101).
#                          18 sub-keywords → the BRCOM common. Ported `kw_brin!`.
#   * BRANN   (brann.f)  — the model's OWN double-precision Lehmer/MINSTD LCG:
#                          BRS1 = DMOD(16807·BRS0, 2147483647); SEL = BRS1/2^31.
#                          Default seed BRSS = 55329 (odd). ENTRY BRNSED reseeds
#                          (forces odd). IDENTICAL algorithm to DFB's DFBRAN and
#                          DFTM's TMRANN. Ported `wpbr_rand!`/`wpbr_seed!`. NEVER
#                          FFI'd.
#   * BRBLKD  (brblkd.f + brblkd{cr,ie,so}.f) — block data: RNG seed, host-species
#                          map BRSPM (variant-specific), alpha codes BRSPC, damage
#                          code IBRDAM=36, BRPI, RSF, canker-file format ICFMT.
#   * BRINIT  (brinit.f) — per-stand init of the keyword-settable defaults
#                          (pruning/excising specs, DFACT, RATINV, RIDEF, RIBUS,
#                          canker growth rates BRGRTH/BOGRTH, RESIST/PRPSTK) and a
#                          BRNSED(.FALSE.) RNG reset. Ported `wpbr_defaults!`.
#   * BRSETP  (brsetp.f) — per-tree init (ground diameter BRGD, height-to-crown);
#                          called from MAIN.  [later chunk]
#   * BRTREG  (brtreg.f) — the per-cycle driver (gradd.f:124, "begin simulation"),
#                          analogous to DFTMGO/DFBGO.  [later chunk]
#   * BRECAN/BRCANK/BRCINI/BRCGRO/BRCDEL/BRCREM/BRCSTA/BRTSTA/BRGI/BRTARG/BRIBA/
#     BRIBES/BRICAL — the canker/infection dynamics + growth/mortality kernels.
#     Randomness (CALL BRANN) enters in BRECAN (expected cankers), BRCINI (random
#     canker up/out/girdle), BRCGRO (mortality realization), BRCREM (prune/excise
#     success), BRSTYP (stock-type assignment).  [later chunks]
#
# LINKAGE: like DFB/DFTM, NO shipped binary runs WPBR — every FVS*_buildDir links
# the base/exbrus.f NO-OP stub (its entries BRIN/BRSETP/BRTREG/BRINIT/BRDAM/BRCMPR/
# BRESTB/BRTDEL/BRSOR/BRTRIP/BRPR/BRROUT/BRKEY all RETURN). A WPBR oracle must be
# relinked = a variant's .o set with the real wpbr/*.o swapped in for exbrus.o
# (see scratchpad/wpbr/build_ie_wpbr.sh).
#
# THIS PORT:
#  chunk 0 (keyword reader + RNG + defaults):
#   * `kw_brin!`  — faithful BRIN block reader → `s.wpbr` (WpbrState).
#   * `wpbr_rand!` / `wpbr_seed!` — the BRANN LCG + BRNSED reseed (bit-exact).
#   * `wpbr_defaults!` — BRINIT/BRBLKD defaults; `wpbr_brspm` variant host map.
#  dynamics (this chunk — the canker generation/growth/status/mortality MATH,
#  dump-replay bit-exact vs the relinked+g16-instrumented FVSie_wpbr oracle on the
#  IE goldens stand; see the kernel block near the end of this file and test_wpbr.jl):
#   * BRSETP init `wpbr_brgd`/`wpbr_brhtbc`; index `wpbr_brgi`/`wpbr_brstar`/
#     `wpbr_briba`/`wpbr_ri`; canker `wpbr_brecan_probs`/`wpbr_canker_place`/
#     `wpbr_bole_grow`/`wpbr_canker_status`.
#   The per-cycle BRTREG ENGINE SEAM is deliberately NOT wired: a stand carrying a
#   WpbrState still projects BYTE-IDENTICALLY to one without WPBR (validated by the
#   FVSjl suite + the relinked FVSie_wpbr oracle running WPBR-off ≡ stock). The
#   end-to-end WPBR .sum-DELTA is CORNERED by the IE #206 growth straddle (MEASURED:
#   FVSjl-off already ≠ FVSie_wpbr-off on the goldens stand), so the model math is
#   validated on EQUAL INPUTS (dump-replay), not on the diverged FVSjl trajectory.
#   Wiring the WK2/top-kill application with persistent per-record canker state is
#   the remaining chunk.
#
# Float32 discipline: WPBR's Fortran is REAL (Float32) except the RNG state (DOUBLE
# BRS0/BRS1/BRSS). Coefficient arrays and every ported arithmetic result are
# Float32 to stay bit-identical to the oracle; the LCG state is Float64.
# =============================================================================

const WPBR_DEFAULT_SEED = 55329.0f0   # BRBLKD: BRSS default (odd); BRS0 init 55329

# -----------------------------------------------------------------------------
# BRBLKD variant host-species map (BRSPM) + alpha codes (BRSPC).
# -----------------------------------------------------------------------------
# BRSPM(MAXSP): a non-zero value is the WPBR host index (1 or 2) of that FVS
# species; 0 = not a blister-rust host. NBRSP=2 host species per variant.
#   base/NI(IE 11-sp legacy): WP@1                         BRSPC = WP,SP
#   IE (23-sp):               WP@1, LM@13                  BRSPC = WP,LM
#   CR (38-sp):               LP@11, PP@13                 BRSPC = LP,PP
#   SO (33-sp):               WP@1, SP@2                   BRSPC = WP,SP
"""
    wpbr_brspm(variant) -> (brspm::Vector{Int}, brspc::NTuple{2,String})

FVS `BRBLKD` host-species map for a WPBR-linked variant: `brspm[i]` is the WPBR
host index (1/2) of FVS species `i`, 0 if not a host. Faithful transcription of
`brblkd{,ie,cr,so}.f`. Falls back to the base/NI single-host map (WP@1).
"""
function wpbr_brspm(variant)
    if variant isa InlandEmpire
        m = zeros(Int, 23); m[1] = 1; m[13] = 2
        return (m, ("WP", "LM"))
    elseif variant isa SouthCentralOregon
        m = zeros(Int, 33); m[1] = 1; m[2] = 2
        return (m, ("WP", "SP"))
    elseif variant isa CentralRockies
        m = zeros(Int, 38); m[11] = 1; m[13] = 2
        return (m, ("LP", "PP"))
    else
        m = zeros(Int, 11); m[1] = 1
        return (m, ("WP", "SP"))
    end
end

"""
    WpbrRec

Persistent per-tree-record WPBR state (the FVS `BRCOM` per-tree arrays, dimensioned
by tree record: `BRAGE`/`BRGD`/`BRHTBC`/`RI`/`GI`/`TSTARG`/`ESTCAN`/`UPMARK`/`BRPB`/
`ISTOTY`/`IBRSTAT`/`ITCAN`/`ILCAN`, plus the `(10,·)` canker arrays `DUP`/`DOUT`/
`GIRDL`/`ISTCAN`). One `WpbrRec` per host tree record, keyed in `WpbrState.recs` by
the record's stable `(plot_id, tree_id)` identity so it rides through mortality
compaction (FVS keeps BR arrays aligned to the physical slot via BRTDEL/BRCMPR;
keying by identity is the equivalent that survives FVSjl's copy_tree! compaction).
Cankers 1..`ilcan` are the active/tracked lethal cankers (max `WPBR_MAXCAN`=10).
"""
mutable struct WpbrRec
    brage::Float32             # BRAGE — tree age (accumulates 1/yr in BRTREG)
    brgd::Float32              # BRGD — ground diameter (cm); BRUPDT += DG·2.54/cyc
    brhtbc::Float32            # BRHTBC — height to base of crown (cm), monotone up
    ri::Float32                # RI — per-tree rust index
    gi::Float32                # GI — McDonald growth index (m)
    tstarg::Float32            # TSTARG — cumulative sum-target (needles·10³)
    estcan::Float32            # ESTCAN — expected cankers this cycle
    upmark::Float32            # UPMARK — lowest top-kill canker height (cm); 10000=none
    brpb::Float32              # BRPB — blister-rust mortality accumulator
    istoty::Int32              # ISTOTY — stock type (1..4; 5=planted pending BRSTYP)
    ibrstat::Int32             # IBRSTAT — tree infection status (0 clean,1 inf,4,7 dead,9 escape)
    itcan::Int32               # ITCAN — running total cankers (lethal+non)
    ilcan::Int32               # ILCAN — count of tracked (potentially-lethal) cankers
    dup::Vector{Float32}       # DUP(10) — canker distance up (cm)
    dout::Vector{Float32}      # DOUT(10) — canker distance out on branch (cm); 0=bole
    girdl::Vector{Float32}     # GIRDL(10) — bole-canker girdle %
    istcan::Vector{Int32}      # ISTCAN(10) — canker status code (−1 removed,0..7)
    icred::Int32               # ICRED — crown-reduction pending (BRCGRO top-kill sets 1; BRCRED applies + clears)
    lexmlt::Bool               # LEXMLT — >1 excisable (status-3) canker at the last BRCGRO/BRCSTA ⇒ BRCREM won't excise
end

const WPBR_MAXCAN = 10         # ILCAN array bound (BRCOM canker dimension)

WpbrRec() = WpbrRec(0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 10000f0, 0f0,        # UPMARK 10000 (brinit.f:237)
                    Int32(0), Int32(0), Int32(0), Int32(0),
                    zeros(Float32, WPBR_MAXCAN), zeros(Float32, WPBR_MAXCAN),
                    zeros(Float32, WPBR_MAXCAN), zeros(Int32, WPBR_MAXCAN), Int32(0), false)

"""
    WpbrState

White Pine Blister Rust model state — the FVS `BRCOM`/`DPCOM`/`RIBES` commons
(keyword-settable subset for chunk 0). Populated by `kw_brin!` and seeded with the
`BRINIT`/`BRBLKD` defaults by `wpbr_defaults!`. `active` mirrors "a BRUST block was
read" (BRYES); the future per-cycle engine seam is gated on it, so a stand without
a BRUST block projects byte-identically. NBRSP=2 host species.
"""
mutable struct WpbrState <: AbstractWpbrState
    active::Bool               # BRYES — a BRUST block was read (engine seam gate)
    # --- BRANN LCG state (DPCOM: DOUBLE BRS0/BRS1/BRSS) ---
    brs0::Float64              # BRS0 — current generator state (exact mod)
    brss::Float64              # BRSS — reseed default (BRNSED LSET=false resets to it)
    # --- host map (BRBLKD) ---
    brspm::Vector{Int}         # BRSPM — FVS-species → WPBR host index (0=non-host)
    brspc::NTuple{2,String}    # BRSPC — host alpha codes
    ibrdam::Int32              # IBRDAM — WPBR damage code (36)
    brpi::Float32              # BRPI  — 3.14159
    # --- pruning / excising specs (BRINIT), stored in FVS internal units (cm) ---
    srate::NTuple{2,Float32}   # SRATE — prune / excise success rate (0.9, 0.5)
    htprpr::Float32            # HTPRPR — max prunable ht as proportion of tree ht (0.50)
    exdmin::Float32            # EXDMIN — min DBH for excising, cm (3.0*2.54)
    htmax::NTuple{2,Float32}   # HTMAX — max prune / excise ht, cm (8*30.48, 6*30.48)
    girmax::Float32            # GIRMAX — max % girdle still excisable (50)
    girmrt::Float32            # GIRMRT — % girdle causing mortality/top-kill (100)
    htmin::Float32             # HTMIN — min bole-canker ht for excising, cm (3*2.54)
    outdst::Float32            # OUTDST — min dist-out for prunable canker, cm (6*2.54)
    outnld::Float32            # OUTNLD — dist-out defining non-lethal canker, cm (24*2.54)
    # --- rust / growth index (BRINIT) ---
    dfact::Matrix{Float32}     # DFACT(NBRSP,4) — stand deviation factor by sp/stock (0.33)
    ldfact::Bool               # LDFACT — DEVFACT/RUSTINDX supplied a static factor
    riaf::Vector{Float32}      # RIAF(NBRSP) — rust index adjustment factor (1.0)
    ratinv::NTuple{2,Float32}  # RATINV — canker inactivation rate branch/bole (0.05, 0.01)
    gidef::Float32             # GIDEF — default growth index (15.0)
    ridef::Float32             # RIDEF — default rust index (0.015)
    rimeth::Int32              # RIMETH — RI assignment method (0)
    ribprp::NTuple{3,Float32}  # RIBPRP — ribes species proportions (0, 0.5, 0.5)
    ribus::Matrix{Float32}     # RIBUS(2,3) — ribes bushes/acre old/new by species
    minri::Float32             # MINRI — RUSTINDX method 3/4 min RI
    maxri::Float32             # MAXRI — max RI
    pkage::Float32             # PKAGE — stand age at RI peak
    pkshp::Float32             # PKSHP — RI curve shape
    rsf::NTuple{3,Float32}     # RSF — ribes species calibration factors (2.3, 1.0, 0.64)
    # --- canker growth rates (BRINIT) ---
    brgrth::Matrix{Float32}    # BRGRTH(NBRSP,4) — branch canker radial growth cm (5.0)
    bogrth::Matrix{Float32}    # BOGRTH(NBRSP,4) — bole canker diameter growth cm (4.5)
    # --- stock (BRINIT) ---
    resist::Matrix{Float32}    # RESIST(NBRSP,4) — stock-type resistance (1, 0.33, 0.17, 0.11)
    prpstk::Matrix{Float32}    # PRPSTK(NBRSP,4) — stock-type proportions (1, 0, 0, 0)
    # --- report / IO control (BRINIT/BRBLKD) ---
    lbrsum::Bool               # LBRSUM — print stand summary stats (true)
    lbrdbh::Bool               # LBRDBH — print DBH-class stats (false)
    lmetric::Bool              # LMETRIC — canker data in cm (false)
    lpatpr::Bool               # LPATPR — pathological pruning (false)
    brtl::Bool                 # BRTL  — BRTLST tree-list output requested
    brcl::Bool                 # BRCL  — BRCLST canker-list output requested
    ckinit::Bool               # CKINIT — CANKDATA random canker generation
    icin::Int32                # ICIN  — canker-data logical unit (55)
    idtout::Int32              # IDTOUT — tree-list unit (56)
    idcout::Int32              # IDCOUT — canker-list unit (57)
    icfmt::String              # ICFMT — canker-data read format
    # --- scheduled activities (OPNEW) recorded for the future engine seam ---
    # each entry = (idt, iact, prms) — NOT acted on in the inert chunk.
    activities::Vector{Tuple{Int,Int,Vector{Float32}}}
    act_done::Vector{Bool}     # OPDONE flag per `activities` entry (brtreg.f:258)
    # --- per-cycle activity flags (brtreg.f:119-126, reset every BRTREG; set by due PRUNE/EXCISE/RIBES) ---
    lprgo::Bool                # LPRGO — a PRUNE activity is due this cycle
    lexgo::Bool                # LEXGO — an EXCISE activity is due this cycle
    lprun::Bool                # LPRUN — PRUNE field 3 = 1
    lclen::Bool                # LCLEN — PRUNE field 4 = 1 (clean-tree pruning)
    lredf::Bool                # LREDF — RIBES computed a rust-index reduction factor this cycle
    redfac::Float32            # REDFAC — that factor (BRIBES)
    # --- per-cycle BRTREG engine seam (live) ---
    slots::Vector{Union{Nothing,WpbrRec}}    # per PHYSICAL record slot I (the BRCOM arrays X(I)/X(10,I)): moved by
                                              # BRTDEL (TREDEL/COMCUP hook), BRTRIP (TRIPLE), set by BRSETP/BRESTB
    lexslot::Vector{Bool}                     # LEXMLT(MAXTRE) — per SLOT, never copied by BRTRIP/BRTDEL (a record
                                              # moved/tripled/established into slot k inherits slot k's LEXMLT)
    setup_done::Bool                          # BRSETP per-tree init has run
    thprob::NTuple{2,Float32}                 # THPROB — total host TPA per BR species (BRSTAT)
    tretn::NTuple{2,Float32}                  # TRETN — infected host TPA per BR species (BRECAN/BRSTAT)
    tbrhmr::NTuple{2,Float32}                 # TBRHMR — cumulative BR historical mortality per BR species
    pitca::NTuple{2,Float32}                  # PITCA — proportion of host trees infected per BR species
    estb_time::Float32                        # estab.f TIME at this cycle's ESTAB call (:792 FLOKDT−KDTOLD) — BRESTB arg
    brcmp::Bool                               # BRCMP — a COMPRS merged BR records (brcmpr.f:49); BRPR then runs BRCSTA
    cank::Vector{WpbrRec}                     # the per-tree arrays as BRCANK fills them at keyword time (slot = order of first ID)
    cankid::Vector{Int32}                     # IBRTID of those slots
    incan::Int                                # INCAN — unique tree IDs read (BRCANK)
    avtcpt::NTuple{2,Float32}                 # AVTCPT — mean cankers per host tree per acre (BRSTAT; BRTARG's DFACT)
end

# NBRSP host-species count (parameter in BRCOM.F77).
const WPBR_NBRSP = 2

"""
    wpbr_defaults!(variant) -> WpbrState

FVS `BRINIT` + `BRBLKD`: the WPBR per-stand run-time defaults, with the variant's
host-species map. Called when the first BRUST keyword is seen. The RNG state is
`BRS0 = BRSS = 55329` (BRINIT calls `BRNSED(.FALSE.)` which resets `BRS0` to the
`BRBLKD` default `BRSS`).
"""
function wpbr_defaults!(variant)
    brspm, brspc = wpbr_brspm(variant)
    n = WPBR_NBRSP
    dfact  = fill(0.33f0, n, 4)
    resist = Matrix{Float32}(undef, n, 4)
    prpstk = Matrix{Float32}(undef, n, 4)
    brgrth = fill(5.0f0, n, 4)
    bogrth = fill(4.5f0, n, 4)
    for i in 1:n
        resist[i, 1] = 1.00f0; resist[i, 2] = 0.33f0; resist[i, 3] = 0.17f0; resist[i, 4] = 0.11f0
        prpstk[i, 1] = 1.0f0;  prpstk[i, 2] = 0.0f0;  prpstk[i, 3] = 0.0f0;  prpstk[i, 4] = 0.0f0
    end
    ribus = Float32[0.0 200.0 200.0; 0.0 75.0 75.0]   # RIBUS(2,3): row1=old, row2=new
    return WpbrState(
        false,                                  # active (BRYES false until BRIN sets true)
        Float64(WPBR_DEFAULT_SEED), Float64(WPBR_DEFAULT_SEED),   # brs0, brss
        brspm, brspc, Int32(36), 3.14159f0,     # brspm, brspc, ibrdam, brpi
        (0.9f0, 0.5f0), 0.50f0,                 # srate, htprpr
        3.0f0 * 2.54f0,                         # exdmin
        (8.0f0 * 30.48f0, 6.0f0 * 30.48f0),     # htmax
        50.0f0, 100.0f0,                        # girmax, girmrt
        3.0f0 * 2.54f0, 6.0f0 * 2.54f0, 24.0f0 * 2.54f0,   # htmin, outdst, outnld
        dfact, false, fill(1.0f0, n),           # dfact, ldfact, riaf
        (0.05f0, 0.01f0), 15.0f0, 0.015f0, Int32(0),   # ratinv, gidef, ridef, rimeth
        (0.0f0, 0.5f0, 0.5f0), ribus,           # ribprp, ribus
        0.0f0, 0.0f0, 0.0f0, 0.0f0,             # minri, maxri, pkage, pkshp
        (2.3f0, 1.0f0, 0.64f0),                 # rsf
        brgrth, bogrth, resist, prpstk,         # brgrth, bogrth, resist, prpstk
        true, false, false, false,              # lbrsum, lbrdbh, lmetric, lpatpr
        false, false, false,                    # brtl, brcl, ckinit
        Int32(55), Int32(56), Int32(57),        # icin, idtout, idcout
        "(I7,1X,I1,1X,F3.0,1X,F5.1,1X,F5.1,1X,F4.0,1X,F4.0)",   # icfmt
        Tuple{Int,Int,Vector{Float32}}[],       # activities
        Bool[],                                 # act_done
        false, false, false, false, false, 0f0, # lprgo, lexgo, lprun, lclen, lredf, redfac
        Union{Nothing,WpbrRec}[], Bool[],       # slots, lexslot (BRINIT: LEXMLT(J)=.FALSE.)
        false,                                   # setup_done
        (0f0, 0f0), (0f0, 0f0), (0f0, 0f0), (0f0, 0f0),  # thprob, tretn, tbrhmr, pitca
        0f0,                                     # estb_time
        false,                                   # brcmp (brinit.f:80)
        WpbrRec[], Int32[], 0, (0f0, 0f0),       # cank, cankid, incan, avtcpt
    )
end

# -----------------------------------------------------------------------------
# BRANN (brann.f) — the WPBR model's own double-precision Lehmer/MINSTD LCG.
# -----------------------------------------------------------------------------
"""
    wpbr_rand!(w) -> Float32

FVS `BRANN`: `BRS1 = DMOD(16807·BRS0, 2147483647)`; `SEL = REAL(BRS1/2147483648)`;
`BRS0 = BRS1`. `BRS0`/`BRS1` are DOUBLE, so the modular step is exact integer
arithmetic; only the returned uniform `SEL` truncates to Float32. IDENTICAL to
DFB's DFBRAN and DFTM's TMRANN. Default seed 55329. NEVER FFI'd.
"""
@inline function wpbr_rand!(w::WpbrState)::Float32
    s1 = rem(16807.0 * w.brs0, 2147483647.0)   # DMOD (exact, values < 2^31)
    w.brs0 = s1
    return Float32(s1 / 2147483648.0)          # SEL = REAL(BRS1 / 2^31)
end

"""
    wpbr_seed!(w, seed, present)

FVS `BRNSED(LSET, SEED)` (brann.f ENTRY). BRSEED with a value (`present`): force an
ODD seed, store it as both the working state `BRS0` and the reseed default `BRSS`.
BRSEED with no value (`present=false`): reset `BRS0` to the current `BRSS`.
"""
function wpbr_seed!(w::WpbrState, seed::Float32, present::Bool)
    if !present
        w.brs0 = w.brss                          # LSET=false: SEED=BRSS; BRS0=SEED
        return nothing
    end
    (seed % 2.0f0 == 0.0f0) && (seed += 1.0f0)   # AMOD(SEED,2)==0 → SEED+1 (odd)
    w.brss = Float64(seed)
    w.brs0 = Float64(seed)
    return nothing
end

# -----------------------------------------------------------------------------
# kw_brin! (brin.f) — WPBR keyword-block reader (keywds.f option 75, "BRUST").
# -----------------------------------------------------------------------------
"""
    kw_brin!(s, rec, kr)

Parse the `BRUST … END` block (wpbr/brin.f). Faithfully sets the BRCOM-equivalent
state on `s.wpbr` and consumes sub-keyword records up to `END`, exactly as FVS
`BRIN` does. No per-cycle engine seam is wired yet, so this is INERT: a stand
carrying a WpbrState still projects byte-identically to one without WPBR.

Sub-keywords ported (option order 1..18): PRUNE, PRNSPECS, EXCISE, EXSPECS, RIBES,
INACT, END, COMMENT, GROWRATE, BRTLST, BRCLST, CANFMT, DEVFACT, RUSTINDX, BRSEED,
STOCK, CANKDATA, BROUT. Management activities (PRUNE/EXCISE/…) are recorded in
`w.activities` for the future engine seam but not acted on. Supplemental records
(COMMENT lines, CANFMT format, RUSTINDX method 3/4 params, BRTLST/BRCLST/CANKDATA
file names) are consumed to keep the reader byte-aligned. Canker-data reads
(CANKDATA → BRCANK) are deferred: the keyword is parsed and its supplemental
record consumed, but no canker file is opened in the inert chunk.
"""
function kw_brin!(s::StandState, rec, kr::KeywordReader)
    if s.wpbr === nothing                        # BRINIT; BRSS, ICFMT and ICIN are BLOCK DATA it never resets
        s.wpbr = wpbr_defaults!(s.variant)
        s.wpbr.brss = s.wpbr.brs0 = kr.br_seed   # brinit.f:38 BRNSED(.FALSE.): BRS0 = BRSS, the last BRSEED of the run
        isempty(kr.br_icfmt) || (s.wpbr.icfmt = kr.br_icfmt)
        kr.br_icin == 0 || (s.wpbr.icin = kr.br_icin)
    end
    w = s.wpbr
    w.active = true                              # BRYES = .TRUE.

    while true
        r = read_keyword!(kr)
        (r.status == KW_EOF || r.status == KW_STOP) && break
        k = strip(r.name)
        isempty(k) && continue
        if k == "END"                            # option 7
            break
        elseif k == "PRUNE"                       # option 1 — schedule pruning
            idt = (r.present[1] && r.values[1] > 0.0f0) ? trunc(Int, r.values[1]) : 1
            p1 = r.present[2] ? Float32(r.values[2]) : w.srate[1]
            # brin.f:173-175 — neither "prune" (field 3) nor "clean" (field 4) requested ⇒ error, NOT scheduled
            (trunc(Int, r.values[3]) == 0 && trunc(Int, r.values[4]) == 0) && continue
            _wpbr_sched!(w, idt, 1001, Float32[p1, Float32(r.values[3]), Float32(r.values[4]),
                                               (r.present[5] && r.values[5] != 0.0f0) ? 1.0f0 : 0.0f0])
        elseif k == "PRNSPECS"                     # option 2 — prune thresholds
            idt = r.present[1] ? trunc(Int, r.values[1]) : 0
            if idt == 0
                r.present[2] && (w.htprpr = Float32(r.values[2]))
                r.present[3] && (w.htmax = (Float32(r.values[3]) * 30.48f0, w.htmax[2]))
                r.present[4] && (w.outdst = Float32(r.values[4]) * 2.54f0)
                r.present[5] && (w.outnld = Float32(r.values[5]) * 2.54f0)
            else
                _wpbr_sched!(w, idt, 1002, _wpbr_prms(r, 2, Float32[w.htprpr, w.htmax[1] / 30.48f0,
                                                             w.outdst / 2.54f0, w.outnld / 2.54f0]))
            end
        elseif k == "EXCISE"                       # option 3 — schedule excising
            idt = r.present[1] ? trunc(Int, r.values[1]) : 1
            p1 = r.present[2] ? Float32(r.values[2]) : w.srate[2]
            _wpbr_sched!(w, idt, 1003, Float32[p1])
        elseif k == "EXSPECS"                      # option 4 — excise thresholds
            idt = r.present[1] ? trunc(Int, r.values[1]) : 0
            if idt == 0
                r.present[2] && (w.exdmin = Float32(r.values[2]) * 2.54f0)
                r.present[3] && (w.htmax = (w.htmax[1], Float32(r.values[3]) * 30.48f0))
                r.present[4] && (w.girmax = Float32(r.values[4]))
                r.present[5] && (w.girmrt = Float32(r.values[5]))
                r.present[6] && (w.htmin = Float32(r.values[6]) * 2.54f0)
            else
                _wpbr_sched!(w, idt, 1004, _wpbr_prms(r, 2, Float32[w.exdmin / 2.54f0, w.htmax[2] / 30.48f0,
                                                             w.girmax, w.girmrt, w.htmin / 2.54f0]))
            end
        elseif k == "RIBES"                        # option 5 — ribes populations → RI
            idt = r.present[1] ? trunc(Int, r.values[1]) : 1
            if idt == 0
                r.present[2] && (w.ribus[1, 1] = Float32(r.values[2]))
                r.present[3] && (w.ribus[2, 1] = Float32(r.values[3]))
                r.present[4] && (w.ribus[1, 2] = Float32(r.values[4]))
                r.present[5] && (w.ribus[2, 2] = Float32(r.values[5]))
                r.present[6] && (w.ribus[1, 3] = Float32(r.values[6]))
                r.present[7] && (w.ribus[2, 3] = Float32(r.values[7]))
                _wpbr_bribes!(w, 0)                  # brin.f:437 CALL BRIBES (ICYC=0 at keyword time ⇒ RIDEF)
            else
                _wpbr_sched!(w, idt, 1005, _wpbr_prms(r, 2, vec(copy(w.ribus))))   # RIBUS(1,1) (2,1) (1,2) …
            end
        elseif k == "INACT"                        # option 6 — canker inactivation rate
            idt = r.present[1] ? trunc(Int, r.values[1]) : 0
            if idt == 0
                r1 = r.present[2] ? Float32(r.values[2]) : w.ratinv[1]
                r2 = r.present[3] ? Float32(r.values[3]) : w.ratinv[2]
                w.ratinv = (r1, r2)
            else
                _wpbr_sched!(w, idt, 1006, _wpbr_prms(r, 2, Float32[w.ratinv...]))
            end
        elseif k == "COMMENT"                      # option 8 — comment lines until END
            while !eof(kr.io)
                rl = read_raw_line!(kr)
                startswith(uppercase(strip(String(rl))), "END") && break
            end
        elseif k == "GROWRATE"                     # option 9 — canker growth rates
            i3 = (r.present[1] && r.values[1] != 0.0f0) ? trunc(Int, r.values[1]) : 0
            i4 = (i3 >= 1 && i3 <= length(w.brspm)) ? w.brspm[i3] : 0
            (i3 < 0 || i3 > length(w.brspm) || (i4 == 0 && i3 != 0)) && continue   # invalid/non-host
            i5 = trunc(Int, r.values[2])
            (i5 < 0 || i5 > 4) && continue
            botmp = (r.present[3] && 0.1f0 <= r.values[3] <= 10.0f0) ? Float32(r.values[3]) : 0.0f0
            brtmp = (r.present[4] && 0.1f0 <= r.values[4] <= 10.0f0) ? Float32(r.values[4]) : 0.0f0
            _wpbr_growrate!(w, i4, i5, botmp, brtmp)
        elseif k == "BRTLST"                       # option 10 — tree-list output
            w.brtl = true
            r.present[2] && (w.idtout = Int32(trunc(Int, r.values[2])))
            r.present[3] && read_raw_line!(kr)     # supplemental file-name record
            _wpbr_sched!(w, r.present[1] ? trunc(Int, r.values[1]) : 0, 1007, Float32[])
        elseif k == "BRCLST"                       # option 11 — canker-list output
            w.brcl = true
            r.present[2] && (w.idcout = Int32(trunc(Int, r.values[2])))
            r.present[3] && read_raw_line!(kr)     # supplemental file-name record
            _wpbr_sched!(w, r.present[1] ? trunc(Int, r.values[1]) : 0, 1008, Float32[])
        elseif k == "CANFMT"                        # option 12 — canker read format
            eof(kr.io) || (w.icfmt = kr.br_icfmt = String(read_raw_line!(kr)))
        elseif k == "DEVFACT"                       # option 13 — deviation factors
            idt = r.present[1] ? trunc(Int, r.values[1]) : 0
            ksp = r.present[2] ? trunc(Int, r.values[2]) : 0
            # KSP = 0 passes: brin.f:1306 tests BRSPM(0), which is BRPI's storage (≠ 0)
            (ksp < 0 || ksp > length(w.brspm) || (ksp > 0 && w.brspm[ksp] == 0)) && continue
            ok(f) = r.present[f] && 0.01f0 <= r.values[f] <= 6.0f0
            # sic: DFACT(KSP,·) is indexed by the FVS species, but is dimensioned (NBRSP,4) — see _wpbr_dfact.
            if idt == 0
                w.ldfact = true
                for j in 1:4; ok(j + 2) && _wpbr_dfact!(w, ksp, j, Float32(r.values[j+2])); end
            else
                _wpbr_sched!(w, idt, 1010, Float32[ksp; [ok(j + 2) ? Float32(r.values[j+2]) : _wpbr_dfact(w, ksp, j) for j in 1:4]])
            end
        elseif k == "RUSTINDX"                       # option 14 — rust index settings
            r.present[1] && (w.ridef = Float32(r.values[1]))
            rimeth = w.rimeth
            if r.present[3]
                rm = trunc(Int, r.values[3])
                rimeth = (1 <= rm <= 4) ? Int32(rm) : Int32(0)
            end
            w.rimeth = rimeth
            if rimeth == 1 || rimeth == 2
                r.present[4] && (w.ribprp = (Float32(r.values[4]), w.ribprp[2], w.ribprp[3]))
                r.present[5] && (w.ribprp = (w.ribprp[1], Float32(r.values[5]), w.ribprp[3]))
                r.present[6] && (w.ribprp = (w.ribprp[1], w.ribprp[2], Float32(r.values[6])))
                w.ribprp = _wpbr_normprp(w.ribprp)
            elseif rimeth == 3 || rimeth == 4
                # Gaussian (3) / log (4) exposure-time RI: defaults, then a
                # supplemental record of 4 params (0 keeps the default).
                if rimeth == 3
                    w.minri = 1.238867f-3; w.maxri = 7.222711f-3; w.pkage = 23.34596387f0; w.pkshp = 4.078136888f0
                else
                    w.minri = 9.6f-5; w.maxri = 4.7f-3; w.pkage = 1.66f0; w.pkshp = 1.086f0
                end
                # READ(IREAD,*) ARRAY(1..4): a null value leaves the keyword's own field there
                v = Float32[x === nothing ? r.values[i] : x for (i, x) in enumerate(_rd_listread!(kr, 4))]
                v[1] > 0.0f0 && (w.minri = v[1]); v[2] > 0.0f0 && (w.maxri = v[2])
                v[3] > 0.0f0 && (w.pkage = v[3]); v[4] > 0.0f0 && (w.pkshp = v[4])
            end
        elseif k == "BRSEED"                          # option 15 — reseed the LCG
            wpbr_seed!(w, Float32(r.values[1]), r.present[1]); kr.br_seed = w.brss
        elseif k == "STOCK"                           # option 16 — stock-type mix
            idt = r.present[1] ? trunc(Int, r.values[1]) : 0
            itsp = trunc(Int, r.values[2]); icls = trunc(Int, r.values[3])
            (itsp < 0 || itsp > length(w.brspm) || icls < 1 || icls > 4 || (itsp > 0 && w.brspm[itsp] == 0)) && continue
            # sic: PRPSTK/RESIST(ITSP,·) are indexed by the FVS species — see _wpbr_prpstk!.
            if idt == 0
                r.present[4] && _wpbr_prpstk!(w, itsp, icls, Float32(r.values[4]))
                r.present[5] && _wpbr_resist!(w, itsp, icls, Float32(r.values[5]))
            else
                _wpbr_sched!(w, idt, 1009, Float32[r.values[2], r.values[3],
                    r.present[4] ? r.values[4] : _wpbr_prpstk(w, itsp, icls), r.present[5] ? r.values[5] : _wpbr_resist(w, itsp, icls)])
            end
        elseif k == "CANKDATA"                        # option 17 — read canker data
            r.present[1] && (w.icin = Int32(trunc(Int, r.values[1])))
            (r.present[2] && trunc(Int, r.values[2]) == 1) && (w.lmetric = true)
            (r.present[3] && trunc(Int, r.values[3]) == 1) && (w.ckinit = true)
            if w.icin == 15                               # records follow the keyword; ICIN = IREAD (15, initre.f)
                _wpbr_brcank!(w, kr.io)
            else
                eof(kr.io) && break
                f = replace(String(first(read_raw_line!(kr), 80)), ' ' => "")          # A80 + UNBLNK
                isempty(f) && (f = first(s.control.keyword_file, 76) * ".can")
                isfile(f) && open(io -> _wpbr_brcank!(w, io), f)                       # MYOPEN 'UNKNOWN': a new file is empty
            end
            kr.br_icin = w.icin
        elseif k == "BROUT"                            # option 18 — output control
            r.present[1] && (w.lbrsum = trunc(Int, r.values[1]) != 0)
            r.present[2] && (w.lbrdbh = trunc(Int, r.values[2]) != 0)
        else
            # BRUST sub-keyword not recognized — record it so it can't hide as a
            # silent gap (mirrors the DFTM/RD keyword-dispatch policy).
            (!isempty(k) && isletter(first(k))) && push!(s.control.unrecognized_keywords, k)
        end
    end
    return nothing
end

# Record a scheduled management activity (OPNEW) for the future engine seam.
@inline function _wpbr_sched!(w::WpbrState, idt::Integer, iact::Integer, prms::Vector{Float32})
    push!(w.activities, (Int(idt), Int(iact), prms)); push!(w.act_done, false)
    return nothing
end

# PRMS of a dated activity: fields lo, lo+1, … where given, else the value the variable has when the keyword is read
# (brin.f:198-201, 270-274, 338-343, 400-401).
_wpbr_prms(r, lo::Int, dflt::Vector{Float32}) =
    Float32[r.present[lo+i-1] ? Float32(r.values[lo+i-1]) : d for (i, d) in enumerate(dflt)]

# DEVFACT and STOCK at IDT = 0, and the defaults of their dated forms, index DFACT/PRPSTK/RESIST(NBRSP,4) by the FVS species
# number KSP (brin.f:1322-1349, :1604-1614): FVS writes and reads whatever COMMON/BRCOM/ holds KSP−1+2(J−1) words on. A
# species 1 or 2 is itself the BR host index (IE and SO white pine, SO sugar pine). Others miss: a DEVFACT for IE limber pine
# (13) or CR lodgepole / ponderosa (11, 13) lands in the canker array DOUT, a STOCK proportion in RESIST or RATINV.
@inline _wpbr_off(ksp::Int, j::Int) = ksp + 2(j - 1)                 # 1-based word of ARRAY(1,1)…; 0 = the word before
function _wpbr_dout_slot!(w::WpbrState, k::Int)                       # DOUT(10,MAXTRE) word k ⇒ (record, canker)
    i, c = fldmod1(k, WPBR_MAXCAN)
    while length(w.cank) < i; push!(w.cank, WpbrRec()); push!(w.cankid, Int32(0)); end
    return (w.cank[i], c)
end
function _wpbr_dfact(w::WpbrState, ksp::Int, j::Int)::Float32
    k = _wpbr_off(ksp, j)
    k < 1 && return 0f0                                                # D2WP(10)
    k <= 8 && return w.dfact[k]
    r, c = _wpbr_dout_slot!(w, k - 8); return r.dout[c]
end
function _wpbr_dfact!(w::WpbrState, ksp::Int, j::Int, v::Float32)
    k = _wpbr_off(ksp, j)
    k < 1 && return nothing                                            # D2WP(10): BRTREG zeroes it
    k <= 8 && (w.dfact[k] = v; return nothing)
    r, c = _wpbr_dout_slot!(w, k - 8); r.dout[c] = v
    return nothing
end
function _wpbr_prpstk(w::WpbrState, ksp::Int, j::Int)::Float32        # PRPSTK(8) RATINV(2) RESIST(8) RI(MAXTRE)
    k = _wpbr_off(ksp, j)
    return k < 1 ? w.pkshp : k <= 8 ? w.prpstk[k] : k <= 10 ? w.ratinv[k-8] : k <= 18 ? w.resist[k-10] : 0f0
end
function _wpbr_prpstk!(w::WpbrState, ksp::Int, j::Int, v::Float32)
    k = _wpbr_off(ksp, j)
    if k < 1;       w.pkshp = v
    elseif k <= 8;  w.prpstk[k] = v
    elseif k <= 10; w.ratinv = k == 9 ? (v, w.ratinv[2]) : (w.ratinv[1], v)
    elseif k <= 18; w.resist[k-10] = v
    end                                                                # RI(·): BRTARG sets it
    return nothing
end
function _wpbr_resist(w::WpbrState, ksp::Int, j::Int)::Float32
    k = _wpbr_off(ksp, j)
    return k < 1 ? w.ratinv[2] : k <= 8 ? w.resist[k] : 0f0
end
function _wpbr_resist!(w::WpbrState, ksp::Int, j::Int, v::Float32)
    k = _wpbr_off(ksp, j)
    k < 1 ? (w.ratinv = (w.ratinv[1], v)) : k <= 8 && (w.resist[k] = v)
    return nothing
end

# BRCANK (brcank.f): canker records (tree id, stock type, tree age, distance up / out, % girdle, canker count) to −999 or the
# end of the file. A record without a canker carries the tree's age, stock type and total count; at most 10 cankers a tree.
function _wpbr_brcank!(w::WpbrState, io::IO)
    flds = parse_tree_format(w.icfmt)
    while !eof(io)
        rec = first(readline(io), 80)
        startswith(rec, '!') && continue
        startswith(rec, '*') && continue                               # echoed to the main output
        fi(n) = n <= length(flds) ? _field_int(rec, flds[n]) : Int32(0)
        ff(n) = n <= length(flds) ? _field_float(rec, flds[n]) : 0f0
        id = fi(1); id == -999 && break
        istk = fi(2); cage = ff(3); cup = ff(4); cout = ff(5); gird = ff(6); cnt = ff(7)
        w.lmetric || (cup *= 30.48f0; cout *= 2.54f0)
        j = findfirst(==(id), view(w.cankid, 1:w.incan))
        if j === nothing
            j = (w.incan += 1)
            length(w.cank) < j && (push!(w.cank, WpbrRec()); push!(w.cankid, Int32(0)))
            w.cankid[j] = id
        end
        r = w.cank[j]
        if cup <= 0f0 && cout <= 0f0 && gird <= 0f0
            cage != 0f0 && (r.brage = cage)
            r.istoty = 1 <= istk <= 5 ? istk : Int32(5)
            cnt > 0f0 && (r.itcan = Int32(round(Int, cnt, RoundNearestTiesAway)))
            r.itcan < r.ilcan && (r.itcan = r.ilcan)
        elseif r.ilcan < WPBR_MAXCAN
            nn = Int(r.ilcan += Int32(1))
            r.dup[nn] = cup; r.dout[nn] = max(cout, 0f0); r.girdl[nn] = cout > 0f0 ? 0f0 : gird
        end
    end
    return nothing
end

# BRIN GROWRATE inner loops (brin.f stmt 900): set BOGRTH/BRGRTH over the selected
# species (i4==0 ⇒ all NBRSP) and stock types (i5==0 ⇒ all 4); only non-zero temps
# overwrite.
function _wpbr_growrate!(w::WpbrState, i4::Int, i5::Int, botmp::Float32, brtmp::Float32)
    sps = i4 == 0 ? (1:WPBR_NBRSP) : (i4:i4)
    sts = i5 == 0 ? (1:4) : (i5:i5)
    for sp in sps, st in sts
        botmp != 0.0f0 && (w.bogrth[sp, st] = botmp)
        brtmp != 0.0f0 && (w.brgrth[sp, st] = brtmp)
    end
    return nothing
end

# RUSTINDX RIBPRP normalization (brin.f label 1405): clamp negatives to 0, then
# spread the 1.0-sum deficit across the three ribes proportions until within 1%.
function _wpbr_normprp(p::NTuple{3,Float32})::NTuple{3,Float32}
    a, b, c = max(p[1], 0.0f0), max(p[2], 0.0f0), max(p[3], 0.0f0)
    while true
        excess = 1.0f0 - a - b - c
        (excess > 0.01f0 || excess < -0.01f0) || break
        a += excess / 3.0f0; b += excess / 3.0f0; c += excess / 3.0f0
    end
    return (a, b, c)
end

# =============================================================================
# WPBR dynamics kernels — BRSETP per-tree init, BRGI/BRSTAR/BRTARG/BRIBA indices,
# and the BRECAN/BRCGRO/BRCSTA canker generation → growth → status → mortality.
# -----------------------------------------------------------------------------
# Every arithmetic result is Float32 in the EXACT Fortran evaluation order so the
# ported kernels reproduce the relinked FVSie_wpbr oracle BIT-FOR-BIT on equal
# inputs (dump-replay; goldens in scratchpad/wpbr, encoded in test_wpbr.jl).
# Validated bit-exact: BRGD/BRHTBC (BRSETP), GI/TSTARG (BRGI+BRSTAR), RI (BRTARG),
# RITEM/TNEWC/PLI/NUMTIM/CRLEN (BRECAN), TUP/TOUT/PLETH/bole-branch (BRECAN
# placement), BRCGRO bole GIRAMT/GROBOL/GIRD growth + status→WK2 kill.
#
# ENGINE SEAM STATUS: like WPBR chunk 0 (and unlike a bit-exact-end-to-end port),
# the per-cycle BRTREG driver is NOT wired into simulate.jl to alter the treelist:
# the FVSjl IE growth trajectory straddles the FVS oracle (#206 OLDRN self-thin;
# MEASURED — FVSjl-off 2040 TPA 29 vs FVSie_wpbr-off 25 on the goldens stand), so
# the end-to-end .sum-DELTA is CORNERED-by-growth-straddle and cannot be bit-exact
# validated against the oracle. The doctrine-valid check is dump-replay on equal
# inputs (all kernels above), which the driver pieces here pass. A stand carrying
# a WpbrState still projects byte-identically (inert seam preserved). Wiring the
# WK2/top-kill application (BRCGRO → t.tpa override + ITRUNC/NORMHT) with persistent
# per-record canker state through the cycle loop is the remaining chunk.
# =============================================================================

@inline _wf(x) = Float32(x)

"""
    wpbr_brgd(ht_ft, dbh_in) -> Float32

FVS `BRSETP` ground diameter (cm): `BRGD=(100·BRHT·BRDBH)/(100·(BRHT−1.14))`,
floored at `BRDBH`; `BRHT=HT·0.3048` (m), `BRDBH=DBH·2.54` (cm).
"""
@inline function wpbr_brgd(ht_ft::Real, dbh_in::Real)::Float32
    brht  = _wf(_wf(ht_ft) * 0.3048f0)
    brdbh = _wf(_wf(dbh_in) * 2.54f0)
    g = _wf(_wf(_wf(_wf(100f0 * brht) * brdbh)) / _wf(100f0 * _wf(brht - 1.14f0)))
    return g < brdbh ? brdbh : g
end

"""
    wpbr_brhtbc(ht_ft, icr_pct) -> Float32

FVS `BRSETP` height to base of crown (cm): `(BRHT−BRHT·CR)·100`, `BRHT=HT·0.3048`,
`CR=ICR/100`. (BRSETP form; BRTREG later re-raises it from the grown crown ratio.)
"""
@inline function wpbr_brhtbc(ht_ft::Real, icr_pct::Integer)::Float32
    brht = _wf(_wf(ht_ft) * 0.3048f0)
    return _wf(_wf(brht - _wf(brht * _wf(_wf(icr_pct) / 100f0))) * 100f0)
end

"""
    wpbr_brstar(ht_m) -> Float32

FVS `BRSTAR`: sum target area (thousands of needles) for a tree of height `ht_m`
(m). Below 5 m a correction factor CFA (ratio of two 4th/5th-order log
polynomials) is applied.
"""
function wpbr_brstar(ht_m::Real)::Float32
    ht = _wf(ht_m)
    lh = _wf(flog(ht))
    star = _wf(fexp(_wf(_wf(2.1717f0 + _wf(1.3633f0 * lh)) - _wf(0.13758f0 / _wf(ht * ht)))) + 0.02f0)
    if ht <= 5.0f0
        l2 = _wf(flog(_wf(ht * ht)))
        l3 = _wf(flog(_wf(_wf(ht * ht) * ht)))
        l4 = _wf(flog(_wf(_wf(_wf(ht * ht) * ht) * ht)))
        l5 = _wf(flog(_wf(_wf(_wf(_wf(ht * ht) * ht) * ht) * ht)))
        num = _wf(_wf(_wf(_wf(0.69f0 - _wf(3.58f0 * lh)) + _wf(12.3f0 * l2)) + _wf(19.7f0 * l3)) + _wf(7.76f0 * l4))
        den = _wf(_wf(_wf(_wf(_wf(1f0 - _wf(4.59f0 * lh)) + _wf(11.53f0 * l2)) + _wf(21.03f0 * l3)) + _wf(7.7f0 * l4)) + _wf(0.3f0 * l5))
        star = _wf(star * _wf(num / den))
    end
    return star
end

"""
    wpbr_brgi(iiag, hht_m) -> (gi::Float32, tstarg::Float32)

FVS `BRGI`: McDonald growth index `GI` (m, clamped 15.24–38.10) for a tree of age
`iiag` (≥2) and height `hht_m` (m), plus the cumulative sum-target `TBSUM`
(`Σ_{k=1}^{iiag} BRSTAR(0.05 + GI/GIBRK_k)`).
"""
function wpbr_brgi(iiag::Integer, hht_m::Real)
    hht = _wf(hht_m)
    giage = iiag <= 2 ? 2 : Int(iiag)
    # brgi.f:29-30 GIBR=0.466*(HHT-0.05)*(…)**(-2.071822): Fortran multiplies left to right, (0.466·(HHT−0.05))·powf
    gibr = _wf(_wf(0.466f0 * _wf(hht - 0.05f0)) *
           fpow(_wf(1f0 - _wf(1.024494f0 * fexp(_wf(-0.024202f0 * _wf(giage))))), -2.071822f0))
    gibr < 15.24f0 && (gibr = 15.24f0)
    gibr > 38.10f0 && (gibr = 38.10f0)
    tb = 0.0f0
    @inbounds for k in 1:Int(iiag)
        gibrk = _wf(0.466f0 * fpow(_wf(1f0 - _wf(1.024494f0 * fexp(_wf(-0.024202f0 * _wf(k))))), -2.071822f0))   # brgi.f:88
        hite = _wf(0.05f0 + _wf(gibr / gibrk))
        tb = _wf(tb + wpbr_brstar(hite))
    end
    return (gibr, tb)
end

"""
    wpbr_briba(ba, ribprp, rsf) -> Float32

FVS `BRIBA`: stand rust index `RIDEF` from basal area (McDonald INT-258). PFS =
`exp(−0.00459·BA)`; three ribes densities RD; weighted `Σ RSF·(0.499675+0.4·atan(RDP/150−3))`
over ribes species with `RIBPRP>0`.
"""
function wpbr_briba(ba::Real, ribprp::NTuple{3,Float32}, rsf::NTuple{3,Float32})::Float32
    pfs = _wf(fexp(_wf(-(_wf(0.00459f0 * _wf(ba))))))
    rd1 = _wf(_wf(0.05f0 + _wf(2.15f0 * fpow(pfs, 16.38f0))) / 2.47f0)
    rd2 = _wf(_wf(40.0f0 + _wf(190.0f0 * fpow(pfs, 10.96f0))) / 2.47f0)
    rd3 = _wf(_wf(40.0f0 + _wf(660.0f0 * fpow(pfs, 27.03f0))) / 2.47f0)
    rd = (rd1, rd2, rd3)
    ridef = 0.0f0
    @inbounds for i in 1:3
        if ribprp[i] > 0.0f0
            rdp = _wf(rd[i] * ribprp[i])
            bri = _wf(_wf(0.499675f0 + _wf(0.4f0 * fatan(_wf(_wf(rdp / 150.0f0) - 3.0f0)))) * rsf[i])
            ridef = _wf(ridef + bri)
        end
    end
    return ridef
end

"""
    wpbr_ri(ridef, resist, riaf) -> Float32

FVS `BRTARG`/`BRTREG` per-tree rust index `RI = RIDEF·RESIST(sp,stock)·RIAF(sp)`.
"""
@inline wpbr_ri(ridef::Real, resist::Real, riaf::Real)::Float32 =
    _wf(_wf(_wf(ridef) * _wf(resist)) * _wf(riaf))

"""
    wpbr_brecan_probs(hite_m, ri, sstar, dfact_sp_stock) -> (ritem, tnewc, pli, numtim)

FVS `BRECAN` deterministic per-year canker expectation. `RITEM` = the
height-tapered rust index (>25 m → ×0.1; 15–25 m → ×(1−0.09·(h−15)); else RI);
`TNEWC = RITEM·SSTAR`; probability of ≥1 lethal infection
`PLI = 1−exp(−TNEWC/(1+TNEWC·DFACT))`; `NUMTIM = INT(TNEWC)+1` Bernoulli trials.
"""
function wpbr_brecan_probs(hite_m::Real, ri::Real, sstar::Real, dfact::Real)
    hite = _wf(hite_m); rif = _wf(ri)
    ritem = hite > 25.0f0 ? _wf(rif * 0.1f0) :
            hite > 15.0f0 ? _wf(rif * _wf(1f0 - _wf(0.09f0 * _wf(hite - 15.0f0)))) : rif
    tnewc = _wf(ritem * _wf(sstar))
    pli = _wf(1f0 - fexp(_wf(-(_wf(tnewc / _wf(1f0 + _wf(tnewc * _wf(dfact))))))))
    numtim = Int(trunc(tnewc)) + 1
    return (ritem, tnewc, pli, numtim)
end

"""
    wpbr_crlen(sstht_m, brhtbc_cm) -> Float32

FVS `BRECAN` crown length (cm) this year: `SSTHT·100 − BRHTBC`.
"""
@inline wpbr_crlen(sstht_m::Real, brhtbc_cm::Real)::Float32 =
    _wf(_wf(_wf(sstht_m) * 100.0f0) - _wf(brhtbc_cm))

"""
    wpbr_canker_place(sstht_m, crlen, tup_draw) -> (tup, tout, pleth)

FVS `BRECAN` canker geometry: distance up `TUP=(100·SSTHT−CRLEN)+CRLEN·rand`,
distance out `TOUT=(35·√SSTHT·(100·SSTHT−TUP))/CRLEN`, and lethality probability
`PLETH` (near bole `0.97−0.0158·TOUT`; far `35.4/TOUT^(1+0.35·TOUT/50)`; ≥0).
"""
# TOUT + PLETH from a fixed distance-up TUP (the sub-piece with a clean golden).
function _wpbr_tout_pleth(sstht_m::Real, crlen::Real, tup::Real)
    sstht = _wf(sstht_m); cl = _wf(crlen)
    tout = _wf(_wf(_wf(35.0f0 * sqrt(sstht)) * _wf(_wf(100.0f0 * sstht) - _wf(tup))) / cl)
    return (tout, _wpbr_pleth(tout))
end
# Probability that a canker `tout` cm out reaches the bole (brecan.f PLETH, brcini.f PBOLE).
_wpbr_pleth(tout::Float32)::Float32 = max(0f0, tout < 50.0f0 ? _wf(0.97f0 - _wf(0.0158f0 * tout)) :
    _wf(35.4f0 / fpow(tout, _wf(1f0 + _wf(_wf(0.35f0 * tout) / 50.0f0)))))

function wpbr_canker_place(sstht_m::Real, crlen::Real, tup_draw::Real)
    sstht = _wf(sstht_m); cl = _wf(crlen)
    tup = _wf(_wf(_wf(100.0f0 * sstht) - cl) + _wf(cl * _wf(tup_draw)))
    tout, pleth = _wpbr_tout_pleth(sstht, cl, tup)
    return (tup, tout, pleth)
end

"""
    wpbr_bole_giramt(brpi, brgdy, hnew_ft, up) -> Float32

FVS `BRCGRO` stem circumference (cm) at bole-canker height `UP`:
`π·BRGDY·((HNEWCM−UP)/HNEWCM)`, `HNEWCM=HNEW·30.48`.
"""
@inline function wpbr_bole_giramt(brpi::Real, brgdy::Real, hnew_ft::Real, up::Real)::Float32
    hnewcm = _wf(_wf(hnew_ft) * 30.48f0)
    return _wf(_wf(_wf(brpi) * _wf(brgdy)) * _wf(_wf(hnewcm - _wf(up)) / hnewcm))
end

"""
    wpbr_bole_grow(gird, giramt, bogrth, dgprop, brpi) -> Float32

FVS `BRCGRO` one-year bole-canker girdle update (%). Growth `GROBOL=BOGRTH−DGPROP·π`
(0 if circumference < 1.25·BOGRTH; clamped 0..GIRAMT); new girdle
`GIRD+(GROBOL/GIRAMT)·100`, capped at 100.
"""
# Girdle-% update from a known circumference GIRAMT and one-year growth GROBOL
# (the sub-piece with a clean CGBOL golden).
function _wpbr_girdle_update(gird::Real, giramt::Real, grobol::Real)::Float32
    gir = _wf(gird); gr = _wf(giramt); gb = _wf(grobol)
    if !(gb == 0.0f0 || gr == 0.0f0)
        gir = _wf(gir + _wf(_wf(gb / gr) * 100.0f0))
    end
    gir > 100.0f0 && (gir = 100.0f0)
    return gir
end

function wpbr_bole_grow(gird::Real, giramt::Real, bogrth::Real, dgprop::Real, brpi::Real)::Float32
    gr = _wf(giramt)
    grobol = gr < _wf(_wf(bogrth) * 1.25f0) ? 0.0f0 : _wf(_wf(bogrth) - _wf(_wf(dgprop) * _wf(brpi)))
    grobol < 0.0f0 && (grobol = 0.0f0)
    grobol > gr && (grobol = gr)
    return _wpbr_girdle_update(gird, gr, grobol)
end

# Canker status classification shared by BRCSTA (init) and BRCGRO (growth).
# Returns the ISTCAN code: 1 non-lethal, 2 prunable, 3 excisable, 4 non-salvable,
# 5 top-kill, 7 tree-kill. `out==0` ⇒ bole canker (uses `gird`); else branch.
function wpbr_canker_status(out::Real, up::Real, gird::Real, dnewcm::Real;
                            exht::Real, htmin::Real, exdmin::Real, girmax::Real,
                            girmrt::Real, htbcr::Real, phtst::Real,
                            outnld::Real, outdst::Real)::Int
    o = _wf(out); u = _wf(up); g = _wf(gird); d = _wf(dnewcm)
    if o == 0.0f0                                   # bole canker
        if u <= _wf(exht) && u >= _wf(htmin) && d >= _wf(exdmin)
            if g <= _wf(girmax)
                return 3
            elseif g >= _wf(girmrt)
                return u <= _wf(htbcr) ? 7 : 5
            else
                return 4
            end
        else
            if g >= _wf(girmrt)
                return u <= _wf(htbcr) ? 7 : 5
            else
                return 4
            end
        end
    elseif o >= _wf(outnld)                         # far out — non-lethal
        return 1
    elseif o >= _wf(outdst)                         # prunable band
        return u <= _wf(phtst) ? 2 : 4
    else                                            # too close to bole — treat as bole excise test
        return (u <= _wf(exht) && u >= _wf(htmin) && d >= _wf(exdmin)) ? 3 : 4
    end
end

# =============================================================================
# WPBR engine seam — BRSETP per-tree init + BRTREG per-cycle driver.
# -----------------------------------------------------------------------------
# Wires the validated canker kernels into the FVS cycle. FVS calls BRSETP once
# from MAIN (fvs.f:351) to seed the per-tree BR arrays, then BRTREG each cycle
# from GRADD (gradd.f:126, after MORTS/MISTOE — the DFB/DFTM seam neighborhood)
# to age cankers, generate/grow them, and apply canker mortality (BRCGRO sets
# WK2=PROB·0.99999 for a killed tree) + top-kill (ITRUNC/NORMHT/ICR via BRCRED).
#
# The seam is BRUST-keyword-gated (w.active) and a no-host stand does nothing, so
# a run without a BRUST block — or with no 5-needle-pine host — is BYTE-IDENTICAL.
# Per-record canker state lives in `w.slots`, indexed by the PHYSICAL record slot exactly like FVS's BRCOM
# arrays: TREDEL/COMCUP moves carry it (BRTDEL, via _record_move_hook), TRIPLE copies it (BRTRIP, incl.
# triple.f's BRTRIP(ITFN,I,0.6) re-copy of the lower copy), establishment seeds it (BRESTB).
#
# NOTE ON VALIDATION: the FVSjl growth trajectory straddles the FVS oracle on the
# goldens stand (#206 OLDRN; FVSjl-off 2040 TPA 29 vs FVSie_wpbr-off 25), so the
# end-to-end WPBR .sum-DELTA is CORNERED. The doctrine-valid check is dump-replay:
# feed the oracle's per-cycle pre-BRTREG state (incl. the BRANN RNG state) into
# `wpbr_brtreg!` and reproduce the WK2 kill bit-for-bit (test_wpbr.jl).
# =============================================================================

# Host-species record blocks, in FVS BRTREG order: species outer (ascending FVS
# species code among BR hosts), trees inner in IND1 order (sort_key-ascending
# physical lineage). Returns a Vector of (br_index, Vector{record}) pairs.
function _wpbr_host_blocks(s::StandState, w::WpbrState)
    t = s.trees; n = t.n
    blocks = Tuple{Int,Vector{Int}}[]
    nsp = length(w.brspm)
    for sp in 1:nsp
        w.brspm[sp] == 0 && continue
        recs = Int[i for i in 1:n if Int(t.species[i]) == sp]
        isempty(recs) && continue
        sort!(recs; by = i -> t.sort_key[i])
        push!(blocks, (w.brspm[sp], recs))
    end
    return blocks
end

# Fetch (creating + BRSETP-initializing on first sight) the persistent WpbrRec for
# tree record `i`. FVS BRSETP seeds BRGD/BRHTBC/BRAGE/ISTOTY once per record from MAIN;
# a record first seen mid-run (regen/tripling, absent under NOTRIPLE/NOAUTOES) is
# seeded here identically.
function _wpbr_rec!(s::StandState, w::WpbrState, i::Int)::WpbrRec
    _wpbr_slots!(w, i)
    r = w.slots[i]
    r !== nothing && return r
    r = WpbrRec()
    _wpbr_brsetp_rec!(r, s, i)
    r.lexmlt = w.lexslot[i]
    w.slots[i] = r
    return r
end

# Grow the per-slot arrays to cover slot `i` (new slots: no record, LEXMLT .FALSE. per BRINIT).
@inline function _wpbr_slots!(w::WpbrState, i::Int)
    while length(w.slots) < i; push!(w.slots, nothing); end
    while length(w.lexslot) < i; push!(w.lexslot, false); end
    return nothing
end

# Place record state `r` into slot `k`: LEXMLT is a per-SLOT array neither BRTRIP nor BRTDEL copies, so the
# arriving record takes slot k's current (possibly stale) LEXMLT.
@inline function _wpbr_put!(w::WpbrState, k::Int, r::Union{Nothing,WpbrRec})
    _wpbr_slots!(w, k)
    r === nothing || (r.lexmlt = w.lexslot[k])
    w.slots[k] = r
    return nothing
end

# Record the current per-record LEXMLT back into its slot (after BRCGRO/BRCSTA wrote it).
function _wpbr_sync_lex!(s::StandState, w::WpbrState)
    for (_, recs) in _wpbr_host_blocks(s, w), i in recs
        r = w.slots[i]; r === nothing && continue
        _wpbr_slots!(w, i); w.lexslot[i] = r.lexmlt
    end
    return nothing
end

# BRTRIP (brtrip.f) — copy the BR state of record `i` into slot `inut`, BRPB scaled by WT (single precision).
# Canker arrays beyond ILCAN are never read before being rewritten, so a full copy is equivalent.
function _wpbr_tripcopy(r::WpbrRec, wt::Float32)::WpbrRec
    return WpbrRec(r.brage, r.brgd, r.brhtbc, r.ri, r.gi, r.tstarg, r.estcan, r.upmark, _wf(r.brpb * wt),
                   r.istoty, r.ibrstat, r.itcan, r.ilcan, copy(r.dup), copy(r.dout), copy(r.girdl),
                   copy(r.istcan), r.icred, false)
end

"""
    wpbr_brtrip!(s, nrec)

TRIPLE's BRTRIP calls (triple.f): for each original record I (1:nrec) the upper copy (slot nrec+2I−1) gets
BRTRIP(ITFN,I,0.25), the lower copy (nrec+2I) BRTRIP(ITFN,I,0.15) and then — label 20 — BRTRIP(ITFN,I,0.6)
AGAIN on that same lower slot, so the lower copy ends with BRPB(I)·0.6 while BRPB(I) itself is never scaled.
Inert unless a BRUST block is active and set up.
"""
function wpbr_brtrip!(s::StandState, nrec::Int)
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active || !w.setup_done) && return nothing
    _wpbr_slots!(w, 3nrec)
    for i in 1:nrec
        r = w.slots[i]
        _wpbr_put!(w, nrec + 2i - 1, r === nothing ? nothing : _wpbr_tripcopy(r, 0.25f0))
        _wpbr_put!(w, nrec + 2i,     r === nothing ? nothing : _wpbr_tripcopy(r, 0.6f0))
    end
    return nothing
end

"""
    wpbr_tdel!(s, ivac, irec)

BRTDEL (brtdel.f): TREDEL moved record IREC into vacancy IVAC — carry its BR state (all per-tree arrays; not
LEXMLT). Called through `_record_move_hook`. Inert unless BRUST is active.
"""
function wpbr_tdel!(s::StandState, iv::Int, ir::Int)
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active) && return nothing
    ir <= length(w.slots) || return nothing
    r = w.slots[ir]
    _wpbr_put!(w, iv, r)
    w.slots[ir] = nothing
    return nothing
end

"""
    br_cmpr!(s, classes, wk2)

BRCMPR (wpbr/brcmpr.f, comprs.f:677 — after RDCMPR, before FMCMPR and the base merge): each COMPRS class (members in
the post-DO-210 IND order, survivor IREC1 = the lowest record) folded into IREC1 with PROB2 = WK5 = PROB+WK2 weights
(`wk2` as for the merge). Member counts ITRCNT: UPMARK, BRHTBC, BRAGE = plain means; GI, RI, BRGD, ESTCAN, TSTARG =
WK5-weighted means; BRPB summed; ITCAN = INT(Σ ITCAN·WK5 / ITRCNT) (sic: weighted sum over a count); ISTOTY = 5,
ICRED = 0. Cankers: IREC1's first ILCAN slots, then each other member's 1..ILCAN, are binned by position among that
tree's own live (ISTCAN ≠ −1) bole (OUT = 0, UP > 0) or branch (OUT > 0) cankers — TXP12/TXP13 (bole UP/GIRDL) and
TXP14/TXP15 (branch UP/OUT) at that tree-local index, BOLCNT/BRACNT counting all of them; IREC1 gets
BOLAVE = BOLCNT÷ITRCNT bole cankers (mean UP/GIRDL = slot sum / BOLCNT) then BRAAVE = BRACNT÷ITRCNT branch cankers,
status 0, ILCAN = BOLAVE+BRAAVE, IBRSTAT = ILCAN > 0. Sets BRCMP so the cycle's BRPR re-runs BRCSTA (brpr.f:51-54).
A slot jl has no BR record for (a non-host) enters with the BRINIT defaults (brinit.f:236-262).
"""
function br_cmpr!(s::StandState, classes::Vector{Vector{Int}}, wk2::Bool = false)
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active) && return nothing      # BRATV (brcmpr.f:43)
    w.brcmp = true
    t = s.trees
    blank = WpbrRec()
    rec(i) = (i <= length(w.slots) && w.slots[i] !== nothing) ? w.slots[i]::WpbrRec : blank
    for mem0 in classes
        length(mem0) < 2 && continue
        mem = copy(mem0)
        @inbounds for ii in 2:length(mem)                       # comprs.f DO 210: IND(I1) = the lowest record
            mem[1] > mem[ii] && ((mem[1], mem[ii]) = (mem[ii], mem[1]))
        end
        all(i -> i > length(w.slots) || w.slots[i] === nothing, mem) && continue
        r1i = mem[1]
        txp12 = zeros(Float32, WPBR_MAXCAN); txp13 = zeros(Float32, WPBR_MAXCAN)
        txp14 = zeros(Float32, WPBR_MAXCAN); txp15 = zeros(Float32, WPBR_MAXCAN)
        bolcnt = 0; bracnt = 0; itrcnt = 0
        txp = 0f0; t2 = 0f0; t3 = 0f0; t4 = 0f0; t5 = 0f0; t6 = 0f0; t7 = 0f0; t8 = 0f0; t9 = 0f0; t10 = 0f0; t16 = 0f0
        @inbounds for (k, i) in enumerate(mem)
            r = rec(i)
            xp = t.tpa[i] + (wk2 ? t.mort_pa[i] : 0f0)
            itrcnt += 1
            if k == 1
                txp = xp; t2 = r.upmark; t3 = r.brhtbc; t4 = r.gi * xp; t5 = r.ri * xp; t6 = r.brgd * xp
                t7 = r.estcan * xp; t8 = r.tstarg * xp; t9 = r.brage; t10 = r.brpb; t16 = Float32(r.itcan) * xp
            else
                txp += xp; t2 += r.upmark; t3 += r.brhtbc; t4 += r.gi * xp; t5 += r.ri * xp; t6 += r.brgd * xp
                t7 += r.estcan * xp; t8 += r.tstarg * xp; t9 += r.brage; t10 += r.brpb; t16 += Float32(r.itcan) * xp
            end
            i3 = 0; i4 = 0
            nl = Int(r.ilcan)
            # IREC1: DO 50 J=1,10 skipping J > ILCAN (brcmpr.f:76-102); the others: DO 80 J=1,ILCAN (:131-152)
            for j in 1:min(nl, WPBR_MAXCAN)
                up = r.dup[j]; out = r.dout[j]; gird = r.girdl[j]
                if r.istcan[j] == -1
                    continue
                elseif out == 0f0 && up > 0f0
                    bolcnt += 1; i3 += 1
                    txp12[i3] = k == 1 ? up : txp12[i3] + up
                    txp13[i3] = k == 1 ? gird : txp13[i3] + gird
                elseif out > 0f0
                    bracnt += 1; i4 += 1
                    txp14[i4] = k == 1 ? up : txp14[i4] + up
                    txp15[i4] = k == 1 ? out : txp15[i4] + out
                end
            end
        end
        _wpbr_slots!(w, r1i)
        r1 = w.slots[r1i]
        if r1 === nothing                                        # a non-host IREC1: FVS writes its (BRINIT) arrays
            r1 = WpbrRec(); r1.lexmlt = w.lexslot[r1i]; w.slots[r1i] = r1
        end
        ic = Float32(itrcnt)
        r1.upmark = t2 / ic; r1.brhtbc = t3 / ic
        r1.gi = t4 / txp; r1.ri = t5 / txp; r1.brgd = t6 / txp; r1.estcan = t7 / txp; r1.tstarg = t8 / txp
        r1.brage = t9 / ic; r1.brpb = t10
        r1.itcan = Int32(unsafe_trunc(Int, t16 / ic))
        r1.istoty = Int32(5); r1.icred = Int32(0)
        bolave = bolcnt ÷ itrcnt; braave = bracnt ÷ itrcnt
        r1.ilcan = Int32(bolave + braave)
        r1.ibrstat = Int32(r1.ilcan > 0 ? 1 : 0)
        @inbounds for i in 1:bolave
            r1.dup[i] = txp12[i] / Float32(bolcnt); r1.dout[i] = 0f0
            r1.girdl[i] = txp13[i] / Float32(bolcnt); r1.istcan[i] = Int32(0)
        end
        @inbounds for i in 1:braave
            j = bolave + i
            r1.dup[j] = txp14[i] / Float32(bracnt); r1.dout[j] = txp15[i] / Float32(bracnt)
            r1.girdl[j] = 0f0; r1.istcan[j] = Int32(0)
        end
    end
    return nothing
end

# BRCSTA (brcsta.f) — canker statuses of every tree with cankers, run by BRPR after a COMPRS (BRCMP). The tree loop is
# DO J=ISCT(1,1),ISCT(1,2) — the records of FVS species 1 (sic, not I3), once per BR host species: per tree,
# UPMARK = ITRUNC/100·30.48 for a top-killed record, PHTST = min(HTPRPR·HT·30.48, HTMAX(1)), and each canker classified
# exactly as BRCGRO does (`wpbr_canker_status` with BRDBH = DBH·2.54), LEXMLT = more than one excisable (3) canker.
function _wpbr_brcsta!(s::StandState, w::WpbrState)
    t = s.trees
    t.n == 0 && return nothing
    any(!=(0), w.brspm) || return nothing
    prht = w.htmax[1]; exht = w.htmax[2]
    for i in 1:t.n
        Int(t.species[i]) == 1 || continue
        (i <= length(w.slots) && w.slots[i] !== nothing) || continue
        r = w.slots[i]::WpbrRec
        nl = Int(r.ilcan); nl == 0 && continue
        htbcr = r.brhtbc
        t.trunc[i] > 0 && (r.upmark = _wf(_wf(Float32(t.trunc[i]) / 100f0) * 30.48f0))
        phtst = _wf(_wf(w.htprpr * t.height[i]) * 30.48f0); phtst > prht && (phtst = prht)
        brdbh = _wf(t.dbh[i] * 2.54f0)
        excnct = 0; r.lexmlt = false
        for l in 1:nl
            st = wpbr_canker_status(r.dout[l], r.dup[l], r.girdl[l], brdbh;
                                    exht = exht, htmin = w.htmin, exdmin = w.exdmin, girmax = w.girmax,
                                    girmrt = w.girmrt, htbcr = htbcr, phtst = phtst,
                                    outnld = w.outnld, outdst = w.outdst)
            r.istcan[l] = Int32(st)
            if st == 3
                excnct += 1; r.lexmlt = excnct > 1
            end
        end
        _wpbr_slots!(w, i); w.lexslot[i] = r.lexmlt
    end
    return nothing
end

"""
    wpbr_brestb!(s, i, time)

BRESTB (brestb.f) — seed the BR state of a newly established record in slot `i` (estab.f:1265/1355/1445, called
right after the record's birth attributes are set: HT=HHT, DBH=0.1, ICR=0). `time` is estab.f's TIME at that
point (the :792 height-section TIME=FLOKDT−KDTOLD). Non-hosts are left untouched (FVS writes nothing).
"""
function wpbr_brestb!(s::StandState, i::Int, time::Real; dbh::Real = s.trees.dbh[i], icr::Integer = s.trees.crown_pct[i])
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active) && return nothing
    t = s.trees
    sp = Int(t.species[i])
    (1 <= sp <= length(w.brspm) && w.brspm[sp] > 0) || return nothing
    r = WpbrRec()
    tm = Float32(time)
    r.upmark = 10000f0; r.ri = 0f0; r.brpb = 0f0; r.estcan = 0f0
    r.itcan = Int32(0); r.ilcan = Int32(0)
    r.brage = tm
    iiago = trunc(Int, tm)                                   # IIAGO=IFIX(TIME)
    r.istoty = Int32(5); r.icred = Int32(0); r.ibrstat = Int32(0)
    brht = _wf(t.height[i] * 0.3048f0)
    brdbh = _wf(Float32(dbh) * 2.54f0)
    if brht < 2f0
        r.brgd = brdbh
    else
        g = _wf(_wf(_wf(100f0 * brht) * brdbh) / _wf(100f0 * _wf(brht - 1.14f0)))
        r.brgd = g < brdbh ? brdbh : g
    end
    icr = Int(icr)
    if icr > 0
        crlen = _wf(brht * _wf(Float32(icr) / 100f0))
        r.brhtbc = _wf(_wf(brht - crlen) * 100f0)
    else
        r.brhtbc = 0f0
    end
    (gibr, tbsum) = wpbr_brgi(iiago, brht)
    r.gi = gibr; r.tstarg = tbsum
    _wpbr_put!(w, i, r)
    return nothing
end

"""
    wpbr_brestb_new!(s, nstart)

The three estab.f BRESTB calls (:1265 best, :1355 excess, :1445 planted) for this cycle's new records
`nstart+1:t.n` (IE/EM estab.f; called after the ESNUTR record layout is final and BEFORE ESGENT grows them).
At each call site FVS has just set DBH(ITRN)=0.1 and ICR(ITRN)=0, HT(ITRN)=HHT; TIME is the ESTAB call's
height-section TIME (`w.estb_time`). Inert unless BRUST is active.
"""
function wpbr_brestb_new!(s::StandState, nstart::Int)
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active) && return nothing
    for i in (nstart + 1):s.trees.n
        wpbr_brestb!(s, i, w.estb_time; dbh = 0.1f0, icr = 0)
    end
    return nothing
end

# BRSETP (brsetp.f) per-record initialization: ground diameter, height-to-crown,
# age default, stock-type default (5 = planted-pending; BRSTYP finalizes to 1 when
# no STOCK mix). BRGI/BRSTAR/RI (BRTARG) are seeded lazily on first BRTREG year.
function _wpbr_brsetp_rec!(r::WpbrRec, s::StandState, i::Int)
    t = s.trees
    ht = t.height[i]; dbh = t.dbh[i]; icr = Int(t.crown_pct[i])
    r.brgd   = wpbr_brgd(ht, dbh)
    r.brhtbc = wpbr_brhtbc(ht, icr)
    r.brage == 0f0 && (r.brage = Float32(s.plot.stand_age))   # brsetp.f:92: the canker data's age, else IAGE (never ABIRTH)
    r.istoty == 0 && (r.istoty = Int32(5))   # brsetp.f:85: the canker data's stock type, else 5 (BRSTYP assigns)
    r.ibrstat = Int32(0)
    return r
end

# I4PSRT (wpbr/i4psrt.f): index of the ids in ascending order; the order of equal ids is the one its partition leaves.
function _i4psrt(a::Vector{Int32})
    n = length(a); ix = collect(1:n)
    todo = Tuple{Int,Int}[]
    il, iu = 1, n
    while true
        if iu > il + 1
            ip = (il + iu) ÷ 2; indil = ix[il]; indip = ix[ip]; t = a[indip]
            ix[ip] = indil; kl = il; ku = iu
            while true
                kl += 1
                kl > ku && break
                a[ix[kl]] <= t && continue
                while ku >= kl && a[ix[ku]] >= t; ku -= 1; end
                ku < kl && break
                ix[kl], ix[ku] = ix[ku], ix[kl]; ku -= 1
            end
            ix[il] = ix[ku]; ix[ku] = indip
            if ku <= ip
                push!(todo, (ku + 1, iu)); iu = ku - 1
            else
                push!(todo, (il, ku - 1)); il = ku + 1
            end
            continue
        end
        iu == il + 1 && a[ix[il]] > a[ix[iu]] && ((ix[il], ix[iu]) = (ix[iu], ix[il]))
        isempty(todo) && return ix
        il, iu = pop!(todo)
    end
end

# I4PBSR (wpbr/i4pbsr.f): the binary search for id `f` ⇒ its record, 0 if absent (which of several equal ids depends on the path).
function _i4pbsr(a::Vector{Int32}, ord::Vector{Int}, f::Int32)::Int
    n = length(a); n == 0 && return 0
    hit(m) = a[ord[m]] == f ? ord[m] : 0
    f <= a[ord[1]] && return hit(1)
    f >= a[ord[n]] && return hit(n)
    top = 1; bot = n
    while true
        m = (bot + top) ÷ 2
        if f > a[ord[m]]
            top = m + 1
            f < a[ord[top]] && return hit(m)
        else
            bot = m - 1
            f > a[ord[bot]] && return hit(m)
        end
    end
end

# BRSOR (brsor.f, TRESOR at the end of INITRE): move each tree's canker data from the slot BRCANK gave it to its tree record,
# swapping with what is there. Ids without a tree are dropped.
function _wpbr_brsor!(s::StandState, w::WpbrState)
    t = s.trees
    ids = Int32[t.tree_id[i] for i in 1:t.n]; ord = _i4psrt(ids)
    while length(w.cank) < max(t.n, w.incan); push!(w.cank, WpbrRec()); push!(w.cankid, Int32(0)); end
    k = 1
    while k <= w.incan
        id = w.cankid[k]
        id <= 0 && (k += 1; continue)
        pos = _i4pbsr(ids, ord, id)
        if pos == 0
            w.cank[k] = WpbrRec(); w.cankid[k] = Int32(0); k += 1
        elseif pos == k
            k += 1
        else
            w.cank[k], w.cank[pos] = w.cank[pos], w.cank[k]
            w.cankid[k], w.cankid[pos] = w.cankid[pos], id
        end
    end
    return nothing
end

# BRCINI (brcini.f, CANKDATA field 3): random position and girdle for the ITCAN−ILCAN cankers that were only counted.
function _wpbr_brcini!(w::WpbrState, r::WpbrRec, ht_ft::Float32)
    hite = _wf(ht_ft * 0.3048f0)
    crlen = _wf(_wf(hite * 100f0) - r.brhtbc)
    for _ in 1:(r.itcan - r.ilcan)
        r.ilcan < WPBR_MAXCAN || break                                  # no draws past 10
        m = Int(r.ilcan += Int32(1))
        x = wpbr_rand!(w)
        tup = _wf(_wf(100f0 * hite) * x)
        tout = tup < r.brhtbc ? 0f0 :
               _wf(_wf(_wf(_wf(35f0 * sqrt(hite)) * _wf(_wf(100f0 * hite) - tup)) / crlen) * x)
        if _wpbr_pleth(tout) >= wpbr_rand!(w)
            r.dout[m] = 0f0; r.girdl[m] = _wf(wpbr_rand!(w) * 50f0)
        else
            r.dout[m] = tout; r.girdl[m] = 0f0
        end
        r.dup[m] = tup; r.istcan[m] = Int32(0)
    end
    return nothing
end

# BRTARG (brtarg.f): GI and the cumulative target of every host; from them and the canker counts the rust-index adjustment
# RIAF (not when RIMETH = 0) and, for a stand with canker data or aged 10 and over, the deviation factor DFACT(·,1).
function _wpbr_brtarg!(s::StandState, w::WpbrState)
    t = s.trees
    for (bri, recs) in _wpbr_host_blocks(s, w)
        arisum = 0f0
        for i in recs
            r = _wpbr_rec!(s, w, i)
            r.brage == 0f0 && continue
            (r.gi, r.tstarg) = wpbr_brgi(trunc(Int, r.brage), _wf(t.height[i] * 0.3048f0))
            r.tstarg > 0f0 && (arisum = _wf(arisum + _wf(Float32(r.itcan) / r.tstarg)))
        end
        if w.rimeth != 0
            w.riaf[bri] = _wf(_wf(arisum / Float32(length(recs))) / w.ridef)
            w.riaf[bri] == 0f0 && (w.riaf[bri] = 1f0)
        end
        for i in recs
            r = _wpbr_rec!(s, w, i)
            r.ri = wpbr_ri(w.ridef, w.resist[bri, Int(r.istoty)], w.riaf[bri])
        end
        if !w.ldfact && (w.incan > 0 || s.plot.stand_age >= 10)
            v = -_wf(flog(_wf(1f0 - w.pitca[bri])))
            dfd = _wf(w.avtcpt[bri] * v)
            dfd > 0f0 && (w.dfact[bri, 1] = _wf(_wf(w.avtcpt[bri] - v) / dfd))
        end
        w.dfact[bri, 1] < 0.01f0 && (w.dfact[bri, 1] = 0.01f0)
    end
    return nothing
end

"""
    wpbr_setup!(s)

FVS `BRSOR` (tresor.f:21, the end of INITRE) and `BRSETP` + `BRPR` (fvs.f:361-362, after CRATET): canker data to its tree
records, then per host BRGD / BRAGE / stock type / BRHTBC (+ BRCINI), BRSTYP, BRCSTA, BRSTAT, BRIBA (RIMETH ≠ 0), BRTARG and
the cycle-0 BRTSTA. Inert unless a BRUST block is active. Called at the end of `setup_growth!`.
"""
function wpbr_setup!(s::StandState)
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active) && return nothing
    w.setup_done = true
    t = s.trees; t.n == 0 && return nothing                              # brsetp.f:57
    if !isempty(w.cank)
        _wpbr_brsor!(s, w)
        for i in 1:t.n                                                   # non-hosts keep theirs (BRCMPR reads any slot)
            r = w.cank[i]
            (r.ilcan > 0 || r.itcan > 0 || r.brage != 0f0 || r.istoty != 0) && _wpbr_put!(w, i, r)
        end
        empty!(w.cank)
    end
    for (_, recs) in _wpbr_host_blocks(s, w), i in recs
        had = i <= length(w.slots) && w.slots[i] !== nothing
        r = _wpbr_rec!(s, w, i)                                          # a new record runs BRSETP's body there
        had && _wpbr_brsetp_rec!(r, s, i)
        w.ckinit && _wpbr_brcini!(w, r, t.height[i])
    end
    _wpbr_brstyp!(s, w, t.tpa)
    _wpbr_brcsta!(s, w)
    _wpbr_brstat!(s, w)                                                  # BRCRED next: no ICRED at setup
    w.rimeth != 0 && (w.ridef = wpbr_briba(s.plot.basal_area, w.ribprp, w.rsf))
    _wpbr_brtarg!(s, w)
    _wpbr_brtsta!(s, w, 0)          # BRPR at LSTART: BRTSTA only (BRSTAT skipped, brpr.f:64)
    return nothing
end

# BRSTAT (brstat.f) — stand infection statistics, recomputed from the current tree list (PROB, ITCAN) every
# BRPR (and once in BRSETP): THPROB = Σ host PROB, TRETN = Σ PROB of hosts with ≥1 tracked canker (ILCAN>0 and ITCAN>0),
# dead (IBRSTAT 7) hosts excluded; PITCA = (TRETN+TBRHMR)/(THPROB+TBRHMR) capped 0.999 (0 when THPROB=0),
# AVTCPT = Σ ITCAN·PROB / THPROB.
# Sums run species-outer / IND1-inner, the host-block order. (TRELN/PILCA/AVLCPT/AVECPT are report-only.)
function _wpbr_brstat!(s::StandState, w::WpbrState)
    t = s.trees
    th = [0f0, 0f0]; tr = [0f0, 0f0]; nt = [0f0, 0f0]
    for (bri, recs) in _wpbr_host_blocks(s, w), i in recs
        r = _wpbr_rec!(s, w, i)
        r.ibrstat == 7 && continue
        p = t.tpa[i]
        th[bri] = _wf(th[bri] + p)
        r.ilcan == 0 && continue                  # brstat.f:164 IF(NLCAN.EQ.0) GO TO 30 — before the TRETN sum
        r.itcan > 0 && (tr[bri] = _wf(tr[bri] + p))
        nt[bri] = _wf(nt[bri] + _wf(Float32(r.itcan) * p))
    end
    pit = [0f0, 0f0]; avt = [0f0, 0f0]
    for b in 1:2
        if th[b] > 0f0
            v = _wf(_wf(tr[b] + w.tbrhmr[b]) / _wf(th[b] + w.tbrhmr[b]))
            pit[b] = v > 0.999f0 ? 0.999f0 : v
            avt[b] = _wf(nt[b] / th[b])
        end
    end
    w.thprob = (th[1], th[2]); w.tretn = (tr[1], tr[2]); w.pitca = (pit[1], pit[2])
    w.avtcpt = (avt[1], avt[2])
    return nothing
end

# BRTSTA (brtsta.f) — tree status = the highest canker status (1 if it ever had a canker, else 0), capped at 4
# in cycle 0; escape trees (9) keep their status; a girdled/top-killed tree (5) gets tree value class IMC=3.
function _wpbr_brtsta!(s::StandState, w::WpbrState, icyc::Int)
    t = s.trees
    for (_, recs) in _wpbr_host_blocks(s, w), i in recs
        r = _wpbr_rec!(s, w, i)
        maxno = r.itcan > 0 ? 1 : 0
        @inbounds for m in 1:Int(r.ilcan)
            r.istcan[m] > maxno && (maxno = Int(r.istcan[m]))
        end
        (icyc == 0 && maxno > 4) && (maxno = 4)
        r.ibrstat != 9 && (r.ibrstat = Int32(maxno))
        r.ibrstat == 5 && (t.mort_code[i] = Int32(3))
    end
    return nothing
end

"""
    wpbr_brpr!(s)

FVS `BRPR` (fvs.f:408, every cycle after TREGRO/DISPLY): BRCSTA only after a COMPRESS (BRCMP, set by `br_cmpr!`), BRTSTA tree statuses, BRSTAT stand statistics (BRSUM/BRCOUT/BRTOUT are report-only). Inert unless a
BRUST block is active and set up.
"""
function wpbr_brpr!(s::StandState)
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active || !w.setup_done) && return nothing
    w.brcmp && (_wpbr_brcsta!(s, w); w.brcmp = false)          # brpr.f:51-54: canker statuses after a COMPRS
    _wpbr_brtsta!(s, w, Int(s.control.cycle) + 1)
    _wpbr_brstat!(s, w)
    return nothing
end

# BRCREM (brcrem.f) — at the top of BRTREG, per live host in IND1 order: drop inactive (−1) and non-lethal (1)
# cankers; if an EXCISE activity is due (LEXGO) excise each excisable (3) canker of a tree with status ≤3 unless
# the tree carries >1 excisable canker (LEXMLT) — BRANN < SRATE(2) removes it, else the canker is left fully
# girdled (GIRDL=1.0); if a PRUNE activity is due (LPRGO) prune each prunable (2) canker (BRANN < SRATE(1) removes
# it) and, for a clean-pruning request (LCLEN), prune clean (status-0) trees and trees with an excisable canker.
# A pruned tree's crown base rises to min(HT·HTPRPR, HTMAX(1)) unless pathological pruning (LPATPR). BRANN draws
# are consumed in exactly this order (brcrem.f:79-181).
function _wpbr_brcrem!(s::StandState, w::WpbrState)
    icndx = zeros(Int, WPBR_MAXCAN)
    t = s.trees
    for (_, recs) in _wpbr_host_blocks(s, w), i in recs
        r = _wpbr_rec!(s, w, i)
        pruned = false; ivac = 0
        hite = t.height[i]
        nl = Int(r.ilcan); itstat = Int(r.ibrstat)
        if itstat == 7
            continue
        elseif itstat == 0 && w.lprgo && w.lclen
            pruned = true
        else
            fill!(icndx, 0)
            @inbounds for m in 1:nl
                icndx[m] = m
                ic = Int(r.istcan[m])
                if ic == -1 || ic == 1
                    ivac += 1; icndx[m] = -m
                elseif ic == 3 && w.lexgo && itstat <= 3
                    if !r.lexmlt
                        if wpbr_rand!(w) < w.srate[2]
                            ivac += 1; icndx[m] = -m
                        else
                            r.girdl[m] = 1.0f0
                        end
                    end
                    (w.lprgo && w.lclen) && (pruned = true)
                elseif ic == 2 && w.lprgo && itstat <= 3
                    pruned = true
                    if wpbr_rand!(w) < w.srate[1]
                        ivac += 1; icndx[m] = -m
                    end
                end
            end
        end
        if pruned && !w.lpatpr
            prht = w.htmax[1]
            prhtst = _wf(_wf(hite * w.htprpr) * 30.48f0)
            prhtst > prht && (prhtst = prht)
            r.brhtbc < prhtst && (r.brhtbc = prhtst)
        end
        ivac > 0 && _wpbr_brcdel!(r, ivac, icndx)
    end
    return nothing
end

# BRIBES (bribes.f) — rust index from ribes bush counts: per bush row (old/new) Σ over the 3 ribes species of
# RSF·(0.499675+0.4·ATAN(RIBUS/150−3))/0.2652. With no old bushes (or at keyword time, ICYC=0) the new-row sum
# becomes the stand rust index RIDEF; otherwise REDFAC = new/old is applied to tree and stand RI (LREDF).
function _wpbr_bribes!(w::WpbrState, icyc::Int)
    w.redfac = 0f0; w.lredf = false
    ribsum = (0f0, 0f0)
    rs = [0f0, 0f0]
    for ib in 1:2, ityp in 1:3
        f = _wf(_wf(w.rsf[ityp] * _wf(0.499675f0 + _wf(0.4f0 * fatan(_wf(_wf(w.ribus[ib, ityp] / 150f0) - 3f0))))) / 0.2652f0)
        rs[ib] = _wf(rs[ib] + f)
    end
    nold = _wf(_wf(w.ribus[1, 1] + w.ribus[1, 2]) + w.ribus[1, 3])
    if nold == 0f0 || icyc == 0
        w.ridef = rs[2]
    else
        w.redfac = _wf(rs[2] / rs[1]); w.lredf = true
    end
    return nothing
end

# BRTREG activity section (brtreg.f:119-259): reset the per-cycle flags, then apply every not-yet-done WPBR
# activity (1001-1010) dated in this cycle (OPFIND: cycle numbers 1..MAXCYC are cycles, other dates calendar
# years assigned to the cycle whose window contains them; date then scheduling order), marking each done.
function _wpbr_activities!(s::StandState, w::WpbrState)
    w.lprgo = false; w.lexgo = false; w.lpatpr = false; w.lprun = false; w.lclen = false; w.lredf = false
    icyc = Int(s.control.cycle) + 1
    due = Int[]
    for (k, (idt, iact, _)) in enumerate(w.activities)
        (w.act_done[k] || !(1001 <= iact <= 1010)) && continue
        _ec_cycle_of(s, _ec_date(s, idt)) == icyc && push!(due, k)
    end
    sort!(due; by = k -> (_ec_date(s, w.activities[k][1]), k))
    for k in due
        (_, iact, pr) = w.activities[k]
        prm(j) = j <= length(pr) ? pr[j] : 0f0
        if iact == 1001                                   # PRUNE
            w.srate = (prm(1), w.srate[2]); w.lprgo = true
            trunc(Int, prm(2)) == 1 && (w.lprun = true)
            trunc(Int, prm(3)) == 1 && (w.lclen = true)
            trunc(Int, prm(4)) == 1 && (w.lpatpr = true)
        elseif iact == 1002                               # PRNSPECS
            w.htprpr = prm(1); w.htmax = (_wf(prm(2) * 30.48f0), w.htmax[2])
            w.outdst = _wf(prm(3) * 2.54f0); w.outnld = _wf(prm(4) * 2.54f0)
        elseif iact == 1003                               # EXCISE
            w.srate = (w.srate[1], prm(1)); w.lexgo = true
        elseif iact == 1004                               # EXSPECS
            w.exdmin = prm(1); w.htmax = (w.htmax[1], _wf(prm(2) * 30.48f0))   # sic: EXDMIN=PRMS(1) in inches (brtreg.f:183)
            w.girmax = prm(3); w.girmrt = prm(4); w.htmin = _wf(prm(5) * 2.54f0)
        elseif iact == 1005                               # RIBES
            w.ribus[1, 1] = prm(1); w.ribus[2, 1] = prm(2); w.ribus[1, 2] = prm(3)
            w.ribus[2, 2] = prm(4); w.ribus[1, 3] = prm(5); w.ribus[2, 3] = prm(6)
            _wpbr_bribes!(w, Int(s.control.cycle) + 1)
        elseif iact == 1006                               # INACT
            w.ratinv = (prm(1), prm(2))
        elseif iact == 1007                               # BRTLST (report-only)
            w.brtl = true
        elseif iact == 1008                               # BRCLST (report-only)
            w.brcl = true
        elseif iact == 1009                               # STOCK: 1-species 2-stock 3-proportion 4-resistance
            i4 = w.brspm[trunc(Int, prm(1))]; icls = trunc(Int, prm(2))
            w.prpstk[i4, icls] = prm(3); w.resist[i4, icls] = prm(4)
        elseif iact == 1010                               # DEVFACT
            i4 = w.brspm[trunc(Int, prm(1))]
            for j in 1:4; w.dfact[i4, j] = prm(j + 1); end
        end
        w.act_done[k] = true
    end
    return nothing
end

# BRCDEL (brcdel.f): sort the first ILCAN index entries ascending (vacated slots are −M), then fill vacancies
# from the highest surviving slots down (NOT order-preserving), and shrink ILCAN by IVACT.
function _wpbr_brcdel!(r::WpbrRec, ivact::Int, indx::Vector{Int})
    nl = Int(r.ilcan)
    v = sort(indx[1:nl])
    iv = ivact + 1; ir = nl + 1
    while true
        iv -= 1; iv < 1 && break
        ir -= 1; ir <= ivact && break
        ivac = -v[iv]; irec = v[ir]
        ivac > irec && break
        r.dup[ivac] = r.dup[irec]; r.dout[ivac] = r.dout[irec]
        r.girdl[ivac] = r.girdl[irec]; r.istcan[ivac] = r.istcan[irec]
    end
    r.ilcan = Int32(nl - ivact)
    return nothing
end

# BRSTYP (brstyp.f) — stock types of the records still at 5. Proportions summing to more than 1 are reset to all wild, a
# deficit goes to stock 1. One type at 1.0 ⇒ every record gets it; a mix is drawn by BRANN, redrawing when the type drawn already
# has its share of the PROB (`prob`: the PROB array at the call).
function _wpbr_brstyp!(s::StandState, w::WpbrState, prob::AbstractVector{Float32})
    p = w.prpstk
    for sp in eachindex(w.brspm)
        b = w.brspm[sp]; b == 0 && continue
        ss = 0f0; for m in 1:4; ss = _wf(ss + p[b, m]); end
        if ss > 1f0
            p[b, 1] = 1f0; p[b, 2] = p[b, 3] = p[b, 4] = 0f0
        elseif ss < 1f0
            p[b, 1] = _wf(p[b, 1] + _wf(1f0 - ss))
        end
    end
    for (b, recs) in _wpbr_host_blocks(s, w)
        one = findfirst(m -> p[b, m] == 1f0, 1:4)
        if one !== nothing
            for i in recs
                r = _wpbr_rec!(s, w, i); r.istoty == 5 && (r.istoty = Int32(one))
            end
            continue
        end
        txp = 0f0
        for i in recs; _wpbr_rec!(s, w, i).istoty == 5 && (txp = _wf(txp + prob[i])); end
        cap = ntuple(m -> _wf(p[b, m] * txp), 4); got = zeros(Float32, 4)
        c1 = p[b, 1]; c2 = _wf(c1 + p[b, 2]); c3 = _wf(c2 + p[b, 3]); c4 = _wf(c3 + p[b, 4])
        for i in recs
            r = _wpbr_rec!(s, w, i); r.istoty == 5 || continue
            # every type full (records of PROB 0, rounding): brstyp.f:176 GOTO 35 redraws for ever ⇒ wild stock here
            j = any(m -> got[m] < cap[m], 1:4) ? 0 : 1
            while j == 0
                x = wpbr_rand!(w)
                m = x <= c1 ? 1 : x <= c2 ? 2 : x <= c3 ? 3 : x <= c4 ? 4 : 5
                m == 5 && (j = 1; break)
                got[m] < cap[m] && (got[m] = _wf(got[m] + prob[i]); j = m)
            end
            r.istoty = Int32(j)
        end
    end
    return nothing
end

# BRECAN (brecan.f) for one tree-year. Draws the BRANN stream in FVS order and
# appends new cankers to the record's canker arrays. `dfact_sp` = DFACT(br,ISTOTY).
# Returns the expected-canker count (ESTCAN increment); mutates `r` and `w` RNG.
function _wpbr_brecan_step!(w::WpbrState, r::WpbrRec, brhnu::Float32, sstar::Float32,
                            sstht::Float32, dfact_sp::Float32, pimax::Float32, bri::Int,
                            prob::Float32)
    # Clean-tree escape / infection bookkeeping (only fires for IBRSTAT==0).
    if r.ibrstat == 0
        if w.pitca[bri] < pimax
            r.ibrstat = Int32(1)
            w.tretn = _wpbr_settuple(w.tretn, bri, _wf(w.tretn[bri] + prob))
            w.pitca = _wpbr_settuple(w.pitca, bri, _wf(w.tretn[bri] / w.thprob[bri]))   # brecan.f:89
        else
            r.ibrstat = Int32(9); r.estcan = 0f0; r.itcan = Int32(0)
            return 0f0
        end
    end
    (ritem, tnewc, pli, numtim) = wpbr_brecan_probs(brhnu, r.ri, sstar, dfact_sp)
    crlen = wpbr_crlen(sstht, r.brhtbc)
    @inbounds for _ in 1:numtim
        xbran = wpbr_rand!(w)
        if pli >= xbran
            r.itcan += Int32(1)
            xup = wpbr_rand!(w)
            (tup, tout, pleth) = wpbr_canker_place(sstht, crlen, xup)
            xb = wpbr_rand!(w)
            if r.ilcan < WPBR_MAXCAN
                r.ilcan += Int32(1)
                ic = Int(r.ilcan)
                r.dout[ic]  = (pleth >= xb) ? 0f0 : tout
                r.dup[ic]   = tup
                r.girdl[ic] = 0f0
                r.istcan[ic] = Int32(0)
            end
        end
    end
    return tnewc                                   # EXPC = TNEWC
end

# BRCGRO (brcgro.f) for one tree-year over the NLCAN pre-existing cankers. Grows/
# inactivates cankers (drawing BRANN per active canker), classifies status, and on a
# lethal canker returns the kill/top-kill effect. `prob` = PROB(K) (cycle-start TPA).
# Returns (wk2, killed, topkill, itrunc, normht) where wk2>0 ⇒ this record is killed.
function _wpbr_brcgro_step!(w::WpbrState, r::WpbrRec, prob::Float32, prop::Float32,
                            brht::Float32, brhtg::Float32, brdg::Float32, nlcan::Int,
                            hnew::Float32, dnew::Float32, htj::Float32,
                            itrunc0::Int, normht0::Int, bri::Int)
    brgrth = w.brgrth[bri, Int(r.istoty)]; bogrth = w.bogrth[bri, Int(r.istoty)]
    ratinv1 = w.ratinv[1]; ratinv2 = w.ratinv[2]
    exht = w.htmax[2]; dnewcm = _wf(dnew * 2.54f0)
    htbcr = r.brhtbc
    htmin = w.htmin; exdmin = w.exdmin; girmax = w.girmax; girmrt = w.girmrt
    outnld = w.outnld; outdst = w.outdst; brpi = w.brpi
    prht = w.htmax[1]; phtst = _wf(w.htprpr * _wf(hnew * 30.48f0)); phtst > prht && (phtst = prht)
    potst = _wf(12f0 * 2.54f0)
    htgprp = _wf(_wf(brhtg * prop) * 100f0)
    brhyr = _wf(_wf(brht * 100f0) + htgprp)
    dgprop = _wf(brdg * prop)
    brgdy = _wf(r.brgd + dgprop)
    bcl = _wf(brhyr - htbcr)
    itrunc = itrunc0; normht = normht0; killed = false; topkill = false; wk2 = 0f0
    excnct = 0; r.lexmlt = false                                   # brcgro.f:200-201
    @inbounds for ncan in 1:nlcan
        jcstat = Int(r.istcan[ncan]); up = r.dup[ncan]; out = r.dout[ncan]; gird = r.girdl[ncan]
        if jcstat != -1
            if up > r.upmark || up > brhyr
                r.istcan[ncan] = Int32(-1); jcstat = -1
            elseif out > 0f0 && up < htbcr
                if out <= potst
                    out = 0f0; r.dout[ncan] = 0f0; gird = 0f0; r.girdl[ncan] = 0f0
                else
                    r.istcan[ncan] = Int32(-1); jcstat = -1
                end
            end
        end
        (0 <= jcstat <= 4) || continue
        xran = wpbr_rand!(w)
        if out > 0f0 && xran < ratinv1
            r.istcan[ncan] = Int32(-1); continue
        elseif out == 0f0 && xran < ratinv2
            r.istcan[ncan] = Int32(-1); continue
        end
        if out > 0f0                                      # branch canker: grow inward
            out = _wf(out - _wf(brgrth - _wf(0.5f0 * dgprop)))
            out < 0f0 && (out = 0f0); r.dout[ncan] = out
        else                                              # bole canker: girdle growth
            giramt = wpbr_bole_giramt(brpi, brgdy, hnew, up)
            gird = wpbr_bole_grow(gird, giramt, bogrth, dgprop, brpi)
            r.girdl[ncan] = gird
        end
        st = wpbr_canker_status(out, up, gird, dnewcm;
                                exht = exht, htmin = htmin, exdmin = exdmin, girmax = girmax,
                                girmrt = girmrt, htbcr = htbcr, phtst = phtst,
                                outnld = outnld, outdst = outdst)
        r.istcan[ncan] = Int32(st)
        if st == 5                                        # top-kill
            if up < r.upmark
                r.upmark = up
                itrunc = Int(trunc(_wf(_wf(_wf(up / 30.48f0) * 100f0) + 1f0)))
                normht <= 0 && (normht = Int(trunc(_wf(_wf(htj * 100f0) + 0.5f0))))
                topkill = true
            end
            rcl = _wf(up - htbcr); pctrem = _wf(_wf(rcl / bcl) * 100f0)
            if pctrem <= 25f0
                wk2 = _wf(prob * 0.99999f0); r.brpb = _wf(r.brpb + prob)
                w.tbrhmr = _wpbr_settuple(w.tbrhmr, bri, w.tbrhmr[bri] + prob)
                r.istcan[ncan] = Int32(7); r.ibrstat = Int32(7)
                killed = true
                return (wk2, killed, topkill, itrunc, normht)
            end
        elseif st == 7                                    # tree kill (canker below crown)
            if up <= htbcr
                wk2 = _wf(prob * 0.99999f0); r.brpb = _wf(r.brpb + prob)
                w.tbrhmr = _wpbr_settuple(w.tbrhmr, bri, w.tbrhmr[bri] + prob)
                r.ibrstat = Int32(7)
                killed = true
                return (wk2, killed, topkill, itrunc, normht)
            end
        end
        if r.istcan[ncan] == 3                            # brcgro.f:544-547
            excnct += 1; r.lexmlt = excnct > 1
        end
    end
    return (wk2, killed, topkill, itrunc, normht)
end

@inline function _wpbr_settuple(tp::NTuple{2,Float32}, i::Int, v::Float32)
    i == 1 ? (v, tp[2]) : (tp[1], v)
end

"""
    wpbr_brtreg!(s, fint, old_tpa)

FVS `BRTREG` (brtreg.f, gradd.f:126) — the per-cycle WPBR driver. For each host
species (outer), each year of the cycle (middle), each host record (inner, IND1
order), it ages cankers, calls `BRECAN` (new cankers) and `BRCGRO` (grow + realize
mortality), threading the single BRANN stream in FVS order. A record whose canker
girdles it (BRCGRO status 5/7) is killed: `WK2 = PROB·0.99999`, applied as a t.tpa
OVERRIDE; top-kill sets ITRUNC/NORMHT and reduces the crown (BRCRED). Cankers persist
in `w.recs` for next cycle; BRUPDT grows each record's ground diameter at cycle end.

`old_tpa` is the cycle-start TPA (FVS PROB, pre-MORTS). Inert unless BRUST is active
with hosts present.
"""
function wpbr_brtreg!(s::StandState, fint::Real, old_tpa::Vector{Float32}; wk2_hint = nothing)
    w = s.wpbr
    (w === nothing || !(w isa WpbrState) || !w.active) && return nothing
    t = s.trees; n = t.n; n == 0 && return nothing
    w.setup_done || wpbr_setup!(s)
    blocks = _wpbr_host_blocks(s, w)
    ifint = max(1, Int(round(fint)))

    # brtreg.f:298-316 — BRCREM, BRSTYP, then the rust-index update: BRIBA (RIMETH=2, stand BA) or BRICAL
    # (RIMETH≥3, exposure-time curve at stand age NAGE=IAGE+IY(ICYC+1)−IY(1)). THPROB/TRETN/PITCA are the
    # previous BRPR's BRSTAT values (w.*), not recomputed here.
    _wpbr_activities!(s, w)            # brtreg.f:119-259 — due PRUNE/EXCISE/RIBES/… (sets LPRGO/LEXGO/LREDF…)
    _wpbr_brcrem!(s, w)
    _wpbr_brstyp!(s, w, old_tpa)
    if w.rimeth == 2
        w.ridef = wpbr_briba(s.plot.basal_area, w.ribprp, w.rsf)
    elseif w.rimeth >= 3
        nage = Float32(s.plot.stand_age) + Float32(cycle_year_at(s.control, Int(s.control.cycle) + 1) - cycle_year_at(s.control, 0))
        x = _wf(nage - w.pkage)
        # RIMETH 4 at NAGE ≤ PKAGE: LOG of a non-positive number stops FVS (brical.f:63); the curve's limit there is MINRI
        z = w.rimeth == 3 ? _wf(x / w.pkshp) : x > 0f0 ? _wf(flog(x) / w.pkshp) : Inf32
        w.ridef = _wf(w.minri + _wf(w.maxri * fexp(_wf(-0.5f0 * _wf(z * z)))))
    end
    # MORTS WK2 per record (exact applied kill when it reproduces the survivor; brtreg.f:490 TBRHMR+=WK2)
    # (tripled cycles pass the exact tripled WK2 = MORTS kill·weight as `wk2_hint`)
    kb = wk2_hint === nothing ? s.scratch.mort_killed : wk2_hint
    mwk2(i) = (k = i <= length(kb) ? min(kb[i], old_tpa[i]) : -1f0;
               (k >= 0f0 && t.tpa[i] == max(0f0, old_tpa[i] - k)) ? k : old_tpa[i] - t.tpa[i])
    pimax = _wf(1f0 - fexp(_wf(-(_wf(100f0 / _wf(1f0 + _wf(100f0 * w.dfact[1, 1])))))))

    for (bri, recs) in blocks
        for K in 1:ifint
            prop = _wf(Float32(K) / Float32(ifint))
            for i in recs
                r = _wpbr_rec!(s, w, i)
                r.brage += 1f0
                nlcan = Int(r.ilcan)
                brdg = _wf(t.diam_growth[i] * 2.54f0)
                K == 1 && (r.estcan = 0f0)
                (r.ibrstat == 7 || r.ibrstat == 77) && continue
                # RI(J) = RIDEF·RESIST(sp,stock)·RIAF (goldens: 0.05·1·1)
                r.ri = wpbr_ri(w.ridef, w.resist[bri, Int(r.istoty)], w.riaf[bri])
                w.lredf && (r.ri = _wf(r.ri * w.redfac))                # brtreg.f:394
                htj = t.height[i]; htgj = t.ht_growth[i]; dbhj = t.dbh[i]; dgj = t.diam_growth[i]
                icrj = _wpbr_icr(s, i); itrunc0 = Int(t.trunc[i]); normht0 = Int(t.norm_ht[i])
                hnew = _wf(htj + _wf(htgj * prop))
                dnew = _wf(dbhj + _wf(dgj * prop))
                if itrunc0 == 0
                    brht = _wf(htj * 0.3048f0); brhin = _wf(htgj * 0.3048f0)
                    brhnu = _wf(brht + brhin); brhtol = brht
                    stht = _wf(brhtol + _wf(brhin * prop))
                else
                    brht = _wf(_wf(Float32(itrunc0) / 100f0) * 0.3048f0); brhin = 0f0
                    brhnu = brht; stht = brht
                end
                cratio = _wf(Float32(icrj) / 100f0)
                htbc = _wf(_wf(hnew * 30.48f0) * _wf(1f0 - cratio))
                r.brhtbc < htbc && (r.brhtbc = htbc)
                iiag = Int(trunc(r.brage))
                (gibr, _tb) = wpbr_brgi(iiag, stht)
                r.gi = gibr
                star = wpbr_brstar(stht)
                r.tstarg = _wf(r.tstarg + star)
                if r.ibrstat == 9                          # GO TO 36
                    (K == ifint) && (w.tbrhmr = _wpbr_settuple(w.tbrhmr, bri, _wf(w.tbrhmr[bri] + mwk2(i))))
                    continue
                end
                expc = _wpbr_brecan_step!(w, r, brhnu, star, stht,
                                          w.dfact[bri, Int(r.istoty)], pimax, bri, old_tpa[i])
                r.estcan = _wf(r.estcan + expc)
                if nlcan > 0
                    (wk2, killed, topkill, itr, nht) =
                        _wpbr_brcgro_step!(w, r, old_tpa[i], prop, brht, brhin, brdg, nlcan,
                                           hnew, dnew, htj, itrunc0, normht0, bri)
                    if topkill                            # ITRUNC/NORMHT now; crown reduction deferred (ICRED → BRCRED)
                        t.trunc[i] = Int32(itr); t.norm_ht[i] = Int32(nht)
                        r.icred = Int32(1)
                    end
                    if killed
                        nt = old_tpa[i] - wk2; nt < 0f0 && (nt = 0f0)
                        t.tpa[i] = nt
                    end
                end
                # label 36 (brtreg.f:485-494): on the last year a still-live host adds its WK2 to TBRHMR
                (K == ifint && r.ibrstat != 7) &&
                    (w.tbrhmr = _wpbr_settuple(w.tbrhmr, bri, _wf(w.tbrhmr[bri] + mwk2(i))))
            end
        end
    end
    w.lredf && (w.ridef = _wf(w.ridef * w.redfac))                  # brtreg.f:522
    # BRCRED (brtreg.f:526, once after the year loops): crown reduction of live hosts top-killed this cycle.
    for (_, recs) in blocks, i in recs
        r = _wpbr_rec!(s, w, i)
        (r.ibrstat == 7 || t.trunc[i] == 0 || r.icred == 0) && continue
        _wpbr_brcred!(s, i)
        r.icred = Int32(0)
    end
    # BRUPDT (brupdt.f): grow each host record's ground diameter for next cycle.
    for (_, recs) in blocks
        for i in recs
            r = _wpbr_rec!(s, w, i)
            r.brgd = _wf(r.brgd + _wf(t.diam_growth[i] * 2.54f0))
        end
    end
    _wpbr_sync_lex!(s, w)                          # LEXMLT(K) written by BRCGRO lives in the slot
    return nothing
end

# BRCRED (brcred.f): reduce a top-killed tree's crown ratio from NORMHT/ITRUNC.
function _wpbr_brcred!(s::StandState, i::Int)
    t = s.trees
    (t.trunc[i] == 0 || t.norm_ht[i] <= 0) && return nothing
    iccr = _wpbr_icr(s, i)
    hn = Float32(t.norm_ht[i]) / 100f0
    hd = _wf(hn - _wf(Float32(t.trunc[i]) / 100f0))
    cl = _wf(_wf(_wf(Float32(iccr) / 100f0) * hn) - hd)
    iici = Int(trunc(_wf(_wf(_wf(cl * 100f0) / hn) + 0.5f0)))
    iici < 5 && (iici = 5); iici > 95 && (iici = 95)
    t.crown_pct[i] = Int32(iici)
    f = s.fire                                     # ICR is positive again: CROWN no longer keeps the fire's value
    f === nothing || i > length(f.crown_bypass) || (f.crown_bypass[i] = Int32(0))
    return nothing
end

# ICR as BRTREG (brtreg.f:437) and BRCRED read it: FMKILL(1) (gradd.f:122, fmkill.f:92-94) left −FMICR on a tree whose crown
# the fire shortened, so its BRHTBC comes out above the tree top. On a tripling fire cycle BRTREG runs before jl's hand-back
# (FMICR still in fire.fmicr), else after it (fire.crown_bypass).
function _wpbr_icr(s::StandState, i::Int)::Int
    c = Int(s.trees.crown_pct[i]); f = s.fire
    f === nothing && return c
    if !isempty(f.fmicr)
        i <= length(f.fmicr) || return c
        m = max(Int(f.fmicr[i]), 1)
        return m < abs(c) ? -m : c
    end
    return i <= length(f.crown_bypass) && f.crown_bypass[i] != 0 ? -Int(f.crown_bypass[i]) : c
end
