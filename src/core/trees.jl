# =============================================================================
# trees.jl — the per-tree record table, as a Structure-of-Arrays
#
# Ported from: common/ARRAYS.F77  (COMMON /ARRAYS/)
#
# FVS stores every tree attribute as a parallel array indexed 1..ITRN; this is
# already a Structure-of-Arrays, which is exactly what we want for cache-friendly,
# autovectorizable per-tree loops (requirement #4). We keep that layout, give the
# columns readable names, and preallocate every column to MAXTRE so the simulation
# hotpath never allocates (requirement #3).
#
# `n` is the number of active records (Fortran ITRN). Pure scratch columns
# (WK1..WK15, sort indices) live in `Scratch`, not here — this struct holds only
# genuine tree state.
#
# Each field comments its original ARRAYS name for cross-referencing the Fortran.
# =============================================================================

"""
    TreeList

Column-oriented tree records, all preallocated to `MAXTRE`. Only indices `1:n`
are active. Multi-valued attributes (damage codes, pest vars) are stored as
`(k, MAXTRE)` matrices so each tree's slice is contiguous.
"""
mutable struct TreeList
    n::Int                       # live record count                       (ITRN/IREC1)
    ndead::Int                   # dead records, stored at indices n+1:n+ndead (IREC2..)

    # --- identity / classification ---
    species   ::Vector{Int32}    # species index 1..MAXSP                  (ISP)
    plot_id   ::Vector{Int32}    # plot / point number the tree is on      (ITRE)
    tree_id   ::Vector{Int32}    # user tree id                            (IDTREE)
    history   ::Vector{Int32}    # tree history / status code              (IHISTY)
    mort_code ::Vector{Int32}    # mortality code                          (IMC)
    cut_code  ::Vector{Int32}    # cut/removal code                        (KUTKOD)
    special   ::Vector{Int32}    # special handling code                   (ISPECL)
    decay_code::Vector{Int32}    # decay class                             (DECAYCD)
    defect    ::Vector{Int32}    # defect code                             (DEFECT)
    trunc     ::Vector{Int32}    # truncation code                         (ITRUNC)
    norm_ht   ::Vector{Int32}    # normal-height flag                      (NORMHT)
    woodland_stems::Vector{Int32}# woodland stem count                     (WDLDSTEM)

    # --- core dimensions / growth ---
    dbh        ::Vector{Float32} # diameter at breast height (in)          (DBH)
    height     ::Vector{Float32} # total height (ft)                       (HT)
    tpa        ::Vector{Float32} # trees per acre (expansion factor)       (PROB)
    diam_growth::Vector{Float32} # periodic diameter growth (in)           (DG)
    ht_growth  ::Vector{Float32} # periodic height growth (ft)             (HTG)
    crown_pct  ::Vector{Int32}   # crown ratio as integer percent          (ICR)
    crown_ratio::Vector{Float32} # crown ratio as fraction 0..1            (PCT)
    crown_width::Vector{Float32} # crown width (ft)                        (CRWDTH)
    plot_size  ::Vector{Float32} # plot area the record represents (ac)    (PLTSIZ)

    # --- ages ---
    birth_age  ::Vector{Float32} # age at birth, if known                  (ABIRTH)
    age_known  ::Vector{Bool}    # age known (input or a variant site-age dub; growth uses it)
    lbirth     ::Vector{Bool}    # tree age was INPUT (intree.f:190-194 LBIRTH; set only there, TRIPLE copies it) —
                                 # the FVS_TreeList/ATRTList TreeAge gate (dbstrls.f: TREAGE = LBIRTH ? ABIRTH : 0)
    yard_loss  ::Vector{Float32} # in CUTS, the part of the record's cut lost in yarding, a proportion for FVSSTAND (YRDLOS, cuts.f:1393-1683)

    # --- volumes ---
    bdft_vol      ::Vector{Float32} # board-foot volume                    (BFV)
    cuft_vol      ::Vector{Float32} # total cubic-foot volume              (CFV)
    merch_cuft_vol::Vector{Float32} # merchantable cubic volume            (MCFV)
    saw_cuft_vol  ::Vector{Float32} # sawtimber cubic volume               (SCFV)
    prev_cuft     ::Vector{Float32} # the values after the CUTS of the cycle before (grincr.f:384-390): CFV  (PTOCFV)
    prev_merch    ::Vector{Float32} #                                      MCFV (PMRCFV)
    prev_saw      ::Vector{Float32} #                                      SCFV (PSCFV)
    prev_bdft     ::Vector{Float32} #                                      BFV  (PMRBFV)
    prev_dbh      ::Vector{Float32} # DBH; at the inventory the past DBH of GROWTH 1 or 3 (intree.f:536), 0 once FVSSTAND wrote it (PDBH)
    prev_ht       ::Vector{Float32} # HT, likewise                         (PHT)
    merch_top_bf  ::Vector{Float32} # board-foot merch top height          (HT2TD[,1])
    merch_top_cf  ::Vector{Float32} # cubic merch top height               (HT2TD[,2])
    cull          ::Vector{Float32} # cull fraction/volume                 (CULL)

    # --- biomass / carbon (per tree) ---
    abvgrd_bio ::Vector{Float32} # above-ground biomass                    (ABVGRD_BIO)
    merch_bio  ::Vector{Float32} # merchantable biomass                    (MERCH_BIO)
    cubsaw_bio ::Vector{Float32} # cubic sawtimber biomass                 (CUBSAW_BIO)
    foliage_bio::Vector{Float32} # foliage biomass                         (FOLI_BIO)
    abvgrd_carb::Vector{Float32} # above-ground carbon                     (ABVGRD_CARB)
    merch_carb ::Vector{Float32} #                                         (MERCH_CARB)
    cubsaw_carb::Vector{Float32} #                                         (CUBSAW_CARB)
    foliage_carb::Vector{Float32}#                                         (FOLI_CARB)
    carbon_frac::Vector{Float32} # carbon fraction by species              (CARB_FRAC)

    # --- per-tree state used by calibration / RNG ---
    mort_pa      ::Vector{Float32} # this period's mortality (trees/ac·GROSPC) for the record (FVS_TreeList MortPA)
    old_crown_pct::Vector{Float32} # crown % previous cycle                (OLDPCT)
    old_random   ::Vector{Float32} # tree's saved random deviate           (OLDRN)
    sort_key     ::Vector{Float64} # species-sort lineage key (FVS LNKCHN/TRIPLE order)
    # End-of-previous-cycle DBH/crown-% snapshot (snapshot_ffe_oldcrown!), carried by `copy_tree!`. Only
    # `compute_crown_lift!`'s no-FMCROW fallback reads it (OLDCRW from the old dims, with the FMOLDC fm_oldht) — reached
    # only through the standalone `write_carbon_report` driver, which never runs FMCROW. The crown lift itself reads the
    # FMOLDC fm_oldht/fm_oldcrl and every FFE crown-width reader the stored CRWDTH (`crown_width`, `stored_crwdth`), which
    # COMPRS merges — not dims rebuilt from this snapshot.
    ffe_olddbh::Vector{Float32}    # DBH previous cycle
    ffe_oldcr ::Vector{Float32}    # crown ratio % previous cycle           (→ OLDCRL, OLDCRW)
    # Bark ratio evaluated at the START-of-cycle DBH and stashed when DG is applied (simulate.jl:438).
    # CFTOPK/BFTOPK must use THIS bark (FVS vols.f:150 `BARK=BRATIO(D)` before line 151's `D=D+DG/BARK`),
    # NOT bark recomputed from the grown DBH — the difference is the broken-top cuft residual. 0 ⇒ not
    # yet grown (cycle-0 LSTART), in which case volume.jl falls back to BRATIO(current DBH) = FVS LSTART.
    vol_bark  ::Vector{Float32}    # BRATIO(D_start) for broken-top volume top-kill
    # Previous cycle's applied diameter growth (KT mortality WK1 — the growth that produced the current
    # DBH, used as the vigor proxy in the Hamilton RIP; kt/morts.f). Snapshotted at the DBH update
    # (simulate.jl) and carried through tripling/compaction. 0 ⇒ cycle-1 (no prior growth → DG override).
    dg_prev   ::Vector{Float32}    # previous-cycle DG                       (WK1)
    wk1       ::Vector{Float32}    # WK1 itself: DG(I) as DGDRIV loaded it, 0 on a record booked since (load_wk1!)

    # Dwarf mistletoe rating (Hawksworth 0-6), FVS MISCOM IMIST. Seeded from FIA damage codes
    # at setup (western variants only; 0 for non-DM variants). Carried through tripling/compaction.
    dmr       ::Vector{Int32}      # dwarf mistletoe rating 0..6              (IMIST)

    # Birth-cycle height-growth multiplier (live WK4=HTIMLT, estab.f:1063 HTIMLT=FTEMP/(GENTIM+0.0001)).
    # em_esgent!/*_esgent! scale the new tree's HTG by this the cycle it is established. 1.0 = full growth
    # (PLANT/existing, TRAGE≥GENTIM); AUTOES natural regen gets min(TRAGE,GENTIM)/(GENTIM+ε) < 1 (TRAGE=2 ⇒ 0.40
    # at FINT=10). Transient (used only in the birth cycle) but carried through tripling/compaction for safety.
    htimlt    ::Vector{Float32}    # birth-cycle HTG multiplier               (WK4)
    iestat     ::Vector{Int32}   # establishment 'best tree' mortality-immunity date (IESTAT; estab.f:1269 IDSDAT+20,
                                 # morts.f XCHECK; 0 = none). Carried by TRIPLE/COMPRS/TREMOV (triple.f:80, comprs.f:738).
    # Persistent per-tree small-tree height random deviate ZRAND (ie/regent.f:513-537, :1179-1200 — the TTVAR
    # BETA/ZRAND height model). −999 = "draw a fresh one": set at input (intree.f:369/607), for new establishment/
    # sprout records (estab.f:1245/1334/1424, esuckr.f:347) and COMPRS (comprs.f:973); drawn once (BACHLO(0,1),
    # |Z|≤2) in the growth OR the LSTART calibration pass and REUSED until an increment ≤0.1 resets it. Carried by
    # TRIPLE (triple.f:84) and record moves (tremov.f:46/110/153) via copy_tree!.
    zrand      ::Vector{Float32} # (ZRAND)

    # --- multi-valued attributes (k, MAXTRE) ---
    damage::Matrix{Int32}        # 6 damage-agent/severity pairs           (DAMSEV)
    # FFE per-year crown-lift OLDCRW(size 1-5) carried from the cycle it was computed (compute_crown_lift!)
    # so a tree DYING next cycle can add its YRSCYC·OLDCRW to the snag crown (FMSCRO, fmscro.f:147). idx 1=
    # size-1 … 5=size-5 (foliage excluded). 0 ⇒ no lift. Carried through tripling/compaction by copy_tree!.
    ffe_oldcrw::Matrix{Float32}  # 5 woody crown-lift sizes                (OLDCRW)
    # Per-SLOT (not per-record; never copied by copy_tree!) shadow of FVS's ICR storage ABOVE ITRN: the value
    # a vacated live slot keeps after TREDEL (tredel.f moves the last live record into a hole; the end slot's old
    # contents stay), 0 for a slot never used. bm/regent.f reads ICR(K) of a tripled copy's FUTURE slot K before
    # TRIPLE fills it (see small_tree_growth!(::BlueMountains)).
    stale_icr::Vector{Int32}
    # Same per-SLOT shadow for HT: htgf.f:292-307 caps a tripled copy's HTG against HT(ITFN) of its FUTURE slot
    # ITFN=ITRN+2I-1 before TRIPLE (grincr.f:543) writes it — i.e. the height TREDEL left there (0 if never used).
    stale_ht::Vector{Float32}
    # Same per-SLOT shadow for HTG: ws/htgf.f CASE(41) (MC) never writes HTG(ITFN)/HTG(ITFN+1), so REGENT's blend and
    # TRIPLE's copies read what the slot held — TREDEL's leftover, 0 if never used.
    stale_htg::Vector{Float32}
    # ... and for PCT: so/smhtgf.f:234 CASE(27) reads PCT(I) with I the SPECIES index (slot 27, whatever it holds).
    stale_pct::Vector{Float32}
    # ... and for WK1: rd/rdpr.f:215 (fvs.f:357, the inventory RDPR) reads it before the stand's first DGDRIV, so it is what
    # the previous stand of the run left (carry_tree_slots!).
    stale_wk1::Vector{Float32}
    # ... and for HT2TD(·,1/2) (merch_top_bf/cf): ak/estab.f's excess (:2122) and DO 24 (:2220) record blocks never write
    # HT2TD, so a reused slot reports its old occupant's FVS_TreeList Ht2TDBF/Ht2TDCF until the next VOLS.
    stale_ht2bf::Vector{Float32}
    stale_ht2cf::Vector{Float32}
    # Per-SLOT scratch: the UNCAPPED HTGF increment (htgf.f TEMHTG) of central record I, which htgf.f hands to both
    # tripled copies before capping each against its own stale slot height (consumed by triple_records!).
    temhtg::Vector{Float32}
    # FFE GROW flag + persistent CROWNW(0:5) (fmcrow.f:114-119, fmeff.f:494-506): a fire-scorched survivor keeps its
    # reduced crown TCROWN·(1−PROPCR) with GROW=−1; each FMSDIT→FMCROW increments GROW and recomputes CROWNW only once
    # GROW ≥ 1. Carried through tripling/moves (fmtrip.f:40, fmtdel.f:43). FMCROW (ffe_fmcrow!) fills it for every
    # variant at FMSDIT and every FFE crown read goes through _ffe_crownw.
    ffe_grow::Vector{Int32}
    ffe_crownw::Matrix{Float32}
    # FFE FMOLDC (fmoldc.f, the end of FMMAIN, gradd.f:118): OLDHT(I)=HT(I), OLDCRL(I)=HT(I)*(FMICR(I)/100) over the FMMAIN
    # list (TRIPLEd, pre-UPDATE, before ESTAB), which the next FMSDIT's crown lift reads (fmsdit.f:103-119). They move
    # with a record (FMTRIP fmtrip.f:38-39, FMTDEL fmtdel.f:41-42, via copy_tree!) but a record booked after FMMAIN
    # inherits whatever its slot held (0 for a never-used slot, fminit.f:970-971), so they are NOT permuted with the
    # newly established block (permute_records!).
    fm_oldht::Vector{Float32}
    fm_oldcrl::Vector{Float32}
    # FFE FMPROB (FMCOM): PROB as the fire model last stored it — FMSDIT (fmsdit.f:81-84, cycle start, before CUTS) and
    # FMMAIN (fmmain.f:109-113, post-TRIPLE pre-UPDATE) set FMPROB(I)=PROB(I) for I=1..ITRN, FMEFF (fmeff.f:547) subtracts
    # the fire kill. Moves with a record (FMTDEL fmtdel.f:38 / FMTRIP fmtrip.f:36, copy_tree!), but a slot vacated below
    # ITRN keeps it (move_dead_record! leaves it in place): the weight FMCMPR (fmcmpr.f) merges classes with, and what
    # ec/fmcfmd.f:171-176 reads at slot 14 when ITRN < 14. jl's FFE passes otherwise read PROB (t.tpa) directly.
    fm_prob::Vector{Float32}
    # Per-SLOT shadow of DBH above ITRN (like stale_ht): what TREDEL left in a slot it vacated (TREMOV swaps the records,
    # tremov.f), 0 for a slot never used — the DBH(14) ec/fmcfmd.f:171-176 reads when ITRN < 14.
    stale_dbh::Vector{Float32}
    # Per-SLOT shadow (like stale_ht) of the six FIAVBC arrays base/triple.f:94-99 writes to slot ITRN instead of ITFN
    # (FOLI_BIO, ABVGRD_CARB, MERCH_CARB, CUBSAW_CARB, FOLI_CARB, CARB_FRAC): a tripled copy keeps what its slot held —
    # TREDEL's leftover (TREMOV swaps, tremov.f:65/133/172), 0 if never used — until a VOLS recomputes it (PROB > 0).
    # Rows: 1 foliage_bio, 2 abvgrd_carb, 3 merch_carb, 4 cubsaw_carb, 5 foliage_carb, 6 carbon_frac.
    stale_fvb6::Matrix{Float32}
    # Per-SLOT shadow of SCFV above ITRN, the inventory-dead block at the top as in FVS (dead record k = slot MAXTRE+1−k).
    # Only the eastern vols.f and LFIANVB assign SCFV (ie/vols.f:207-208), so in a western stand without FIAVBC every
    # record keeps what a FIAVBC stand earlier in the run left in its slot (carry_tree_slots!, _compute_volumes_all!).
    stale_saw::Vector{Float32}
    # Per-SLOT LBIRTH (the TreeAge gate of dbstrls/dbscuts/dbsatrtls: TREAGE = LBIRTH(I) ? ABIRTH(I) : 0). FVS sets
    # LBIRTH only at input (intree.f:190-194, the IREC1 live slots) and in TRIPLE (triple.f:82 LBIRTH(ITFN)=LBIRTH(I));
    # TREMOV (tremov.f), COMPRS and ESTAB never touch it, so it stays with the SLOT: a record TREDEL moves into a hole
    # reports the hole's flag, and a cohort record booked in a reused slot reports the flag its old occupant left.
    # Never copied by copy_tree!. (The per-record `lbirth` is kept for the input-dead records, intree.f:564.)
    slot_lbirth::Vector{Bool}
    # Per-SLOT shadow of KUTKOD above ITRN: ESTAB and ESUCKR never set the THINPRSC code, so a new record has the code that
    # the slot's last occupant (TREMOV's swap, tremov.f:72/102/179; INTREE; an earlier stand) left there.
    stale_cut::Vector{Int32}
    stale_dg::Vector{Float32}     # ... and for DG: the trace of sn/dgf.f:377 lists DG(1:50), records or not
    ffe_oldcrw0::Vector{Float32}  # OLDCRW(I,0), the foliage of ffe_oldcrw: only the DEBUG trace shows it (fmscro.f:151)
end

function TreeList(maxtre::Int = MAXTRE)
    iz()  = zeros(Int32,   maxtre)
    fz()  = zeros(Float32, maxtre)
    dz()  = zeros(Float64, maxtre)
    TreeList(
        0, 0,
        iz(), iz(), iz(), iz(), iz(), iz(), iz(), iz(), iz(), iz(), iz(), iz(),
        fz(), fz(), fz(), fz(), fz(), iz(), fz(), fz(), fz(),
        fz(), zeros(Bool, maxtre), zeros(Bool, maxtre), fz(),
        fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(),
        fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(), fz(),
        fz(),                                  # mort_pa
        fz(), fz(), dz(), fz(), fz(),
        fz(),                                  # vol_bark
        fz(),                                  # dg_prev
        fz(),                                  # wk1
        iz(),                                  # dmr
        ones(Float32, maxtre),                 # htimlt (WK4, default 1.0 = full birth-cycle growth)
        iz(),                                  # iestat
        fill(-999f0, maxtre),                  # zrand (−999 = draw on next use)
        zeros(Int32, 6, maxtre),
        zeros(Float32, 5, maxtre),              # ffe_oldcrw
        zeros(Int32, maxtre),                   # stale_icr
        zeros(Float32, maxtre),                 # stale_ht
        zeros(Float32, maxtre),                 # stale_htg
        zeros(Float32, maxtre),                 # stale_pct
        zeros(Float32, maxtre),                 # stale_wk1
        zeros(Float32, maxtre),                 # stale_ht2bf
        zeros(Float32, maxtre),                 # stale_ht2cf
        fill(-1f0, maxtre),                     # temhtg (−1 = not set by an HTGF cap pass this cycle)
        ones(Int32, maxtre),                    # ffe_grow (fminit.f:972 GROW=1)
        zeros(Float32, 6, maxtre),              # ffe_crownw
        zeros(Float32, maxtre),                 # fm_oldht
        zeros(Float32, maxtre),                 # fm_oldcrl
        zeros(Float32, maxtre),                 # fm_prob (fminit.f:947 FMPROB=0)
        zeros(Float32, maxtre),                 # stale_dbh
        zeros(Float32, 6, maxtre),              # stale_fvb6
        zeros(Float32, maxtre),                 # stale_saw
        zeros(Bool, maxtre),                    # slot_lbirth
        zeros(Int32, maxtre),                   # stale_cut
        zeros(Float32, maxtre),                 # stale_dg
        zeros(Float32, maxtre),                 # ffe_oldcrw0
    )
end

@inline ntrees(t::TreeList) = t.n

"A record that ESTAB or ESUCKR books has no values of the cycle before (estab.f:1238-1244, esuckr.f:340-346)."
@inline zero_prev!(t::TreeList, i::Int) = @inbounds (t.prev_cuft[i] = t.prev_merch[i] = t.prev_saw[i] = t.prev_bdft[i] = t.prev_dbh[i] = t.prev_ht[i] = 0f0; nothing)

"grincr.f:384-390, after CUTS and before COMCUP: what FVSSTAND and SPMCDBH's dead trees read as the cycle before."
function save_prev!(t::TreeList)
    n = t.n
    copyto!(t.prev_cuft, 1, t.cuft_vol, 1, n); copyto!(t.prev_merch, 1, t.merch_cuft_vol, 1, n)
    copyto!(t.prev_saw, 1, t.saw_cuft_vol, 1, n); copyto!(t.prev_bdft, 1, t.bdft_vol, 1, n)
    copyto!(t.prev_dbh, 1, t.dbh, 1, n); copyto!(t.prev_ht, 1, t.height, 1, n)
    return t
end

# Per-tree vector fields copied by `copy_tree!` (every Vector field of TreeList).
const _TREE_VEC_FIELDS = (
    :species, :plot_id, :tree_id, :history, :mort_code, :cut_code, :special,
    :decay_code, :defect, :trunc, :norm_ht, :woodland_stems,
    :dbh, :height, :tpa, :diam_growth, :ht_growth, :crown_pct, :crown_ratio,
    :crown_width, :plot_size, :birth_age, :age_known, :lbirth, :yard_loss,
    :bdft_vol, :cuft_vol, :merch_cuft_vol, :saw_cuft_vol, :prev_cuft, :prev_merch, :prev_saw,
    :prev_bdft, :prev_dbh, :prev_ht, :merch_top_bf,
    :merch_top_cf, :cull, :abvgrd_bio, :merch_bio, :cubsaw_bio, :foliage_bio,
    :abvgrd_carb, :merch_carb, :cubsaw_carb, :foliage_carb, :carbon_frac,
    :mort_pa, :old_crown_pct, :old_random, :sort_key,
    :ffe_olddbh, :ffe_oldcr, :vol_bark, :dg_prev, :wk1, :dmr, :htimlt, :iestat, :zrand, :ffe_grow, :fm_prob, :ffe_oldcrw0)

# Unrolled, type-stable copy of every per-tree vector field. The old `for f in _TREE_VEC_FIELDS`
# loop passed a RUNTIME Symbol to `getfield(t, f)`, whose result type is `Any` — so each copied
# value was boxed and dispatched dynamically (per field, per call: the tripling hot path's scattered
# allocations). This @generated body expands to `t.species[dst]=t.species[src]; …` with CONSTANT
# symbols → fully type-stable, zero allocation. Auto-derived from _TREE_VEC_FIELDS so it stays in sync.
@generated function _copy_tree_vecs!(t::TreeList, dst::Int, src::Int)
    assigns = [:(getfield(t, $(QuoteNode(f)))[dst] = getfield(t, $(QuoteNode(f)))[src])
               for f in _TREE_VEC_FIELDS]
    quote
        @inbounds begin
            $(assigns...)
        end
        nothing
    end
end

"""
    copy_tree!(t, dst, src)

Copy every per-tree attribute from record `src` to record `dst` (all vector
fields plus the `damage` matrix columns). Used by record tripling.
"""
@inline function copy_tree!(t::TreeList, dst::Int, src::Int)
    _copy_tree_vecs!(t, dst, src)
    @inbounds begin
        for k in 1:6; t.damage[k, dst]    = t.damage[k, src];    end
        for k in 1:5; t.ffe_oldcrw[k, dst] = t.ffe_oldcrw[k, src]; end
        for k in 1:6; t.ffe_crownw[k, dst] = t.ffe_crownw[k, src]; end
        t.fm_oldht[dst] = t.fm_oldht[src]; t.fm_oldcrl[dst] = t.fm_oldcrl[src]
    end
    return t
end

"""
    move_dead_record!(t, dst, src)

Move an input-dead record (jl keeps them at t.n+1:t.n+ndead) to slot `dst`. FVS keeps those records at
IREC2..MAXTRE, so the slots jl slides them over are, in FVS, free slots still holding their last live occupant's
FMOLDC values (OLDHT/OLDCRL, fmoldc.f) and its FMSDIT-scaled OLDCRW (fmsdit.f:103-119) — which a record ESTAB later
books there inherits (fminit.f:970-971 zeroes them only once). So everything but those per-slot FFE fields moves:
`dst` keeps its fm_oldht/fm_oldcrl/ffe_oldcrw and its FMPROB (fm_prob: FMTDEL copies, never clears, fmtdel.f:38). No FFE pass reads a dead record's (they walk 1:t.n).
"""
@inline function move_dead_record!(t::TreeList, dst::Int, src::Int)
    oh = t.fm_oldht[dst]; ol = t.fm_oldcrl[dst]; fp = t.fm_prob[dst]; o0 = t.ffe_oldcrw0[dst]
    @inbounds o1 = t.ffe_oldcrw[1, dst]; o2 = t.ffe_oldcrw[2, dst]; o3 = t.ffe_oldcrw[3, dst]
    @inbounds o4 = t.ffe_oldcrw[4, dst]; o5 = t.ffe_oldcrw[5, dst]
    copy_tree!(t, dst, src)
    t.fm_oldht[dst] = oh; t.fm_oldcrl[dst] = ol; t.fm_prob[dst] = fp; t.ffe_oldcrw0[dst] = o0
    @inbounds t.ffe_oldcrw[1, dst] = o1; t.ffe_oldcrw[2, dst] = o2; t.ffe_oldcrw[3, dst] = o3
    @inbounds t.ffe_oldcrw[4, dst] = o4; t.ffe_oldcrw[5, dst] = o5
    return t
end

"""
    compact_live!(t)

Drop live records whose TPA has fallen to ≤0 (e.g. removed by a thin), compacting
the remaining live records (order preserved) and shifting the dead partition to
follow. The FVS `TREDEL` after `CUTS`: removed records must not linger, else the
per-tree serial-correlation RNG sequence in the next growth pass diverges.
"""
function compact_live!(t::TreeList)
    w = 0
    @inbounds for i in 1:t.n
        if t.tpa[i] > 0f0
            w += 1
            w != i && copy_tree!(t, w, i)
        end
    end
    if t.ndead > 0 && w < t.n
        @inbounds for k in 1:t.ndead
            move_dead_record!(t, w + k, t.n + k)
        end
    end
    t.n = w
    return t
end

"""
    tredel_compact!(t)

FVS `TREDEL` (tredel.f): delete tpa≤0 records by SWAP-FROM-END — fill the
smallest-index vacancy with the largest-index survivor, repeat until the vacancy
and survivor pointers cross. Unlike `compact_live!` this does NOT preserve order;
it reproduces the oracle's exact post-thin physical record layout, which any
physical-order-dependent pass (mortality kill distribution) then walks identically.
`onmove(ivac, irec)`, when given, is called after each record move — the hook through which
extensions that keep their own per-record arrays follow TREDEL (tredel.f:95 RDTDEL).
"""
@inline function _stale_slot!(t::TreeList, k::Int, src::Int)
    @inbounds begin
        t.stale_icr[k] = t.crown_pct[src]; t.stale_ht[k] = t.height[src]
        t.stale_htg[k] = t.ht_growth[src]; t.stale_pct[k] = t.crown_ratio[src]; t.stale_dbh[k] = t.dbh[src]
        t.stale_wk1[k] = t.wk1[src]; t.stale_saw[k] = t.saw_cuft_vol[src]; t.stale_cut[k] = t.cut_code[src]
        t.stale_dg[k] = t.diam_growth[src]
        t.stale_ht2bf[k] = t.merch_top_bf[src]; t.stale_ht2cf[k] = t.merch_top_cf[src]
        t.stale_fvb6[1, k] = t.foliage_bio[src];  t.stale_fvb6[2, k] = t.abvgrd_carb[src]
        t.stale_fvb6[3, k] = t.merch_carb[src];   t.stale_fvb6[4, k] = t.cubsaw_carb[src]
        t.stale_fvb6[5, k] = t.foliage_carb[src]; t.stale_fvb6[6, k] = t.carbon_frac[src]
    end
    return t
end

"""
    carry_tree_slots!(t, prev; own_tail = false)

/ARRAYS/ between the stands of one run: nothing zeroes HT, HTG, ICR, PCT, WK1, DBH, HT2TD, SCFV or the FIAVBC arrays when a new
stand starts (initre.f:479 clears DEFECT only), so every slot this stand has not written yet still holds what the previous
stand left there: its record's value for a slot ≤ its final ITRN, else its own leftover. The per-slot shadows (`stale_*`)
start with that. `own_tail`: INTREE used slot ITRN+1 for a last record that did not stay live, and left there (`ingest_tree_records!`)
0 for a dead one (intree.f:591-610), a rejected one's own HT, HTG, ICR and DBH (GO TO 30).
Readers: ws/htgf.f CASE(41) (HTG), rd/rdpr.f:215 (WK1), dbstrls.f's dead rows (PCT), {bm,so}/regent.f (ICR), htgf.f's SIZCAP
test (HT), so/smhtgf.f:234 (PCT), fmcba's DBH(14), western VOLS (SCFV).
"""
function carry_tree_slots!(t::TreeList, prev::TreeList; own_tail::Bool = false)
    n = prev.n; lo = t.n + 1
    keep = own_tail && lo <= length(t.stale_ht) ? (t.stale_ht[lo], t.stale_htg[lo], t.stale_dbh[lo], t.stale_icr[lo], t.stale_cut[lo]) : nothing
    for (d, live, old) in ((t.stale_ht, prev.height, prev.stale_ht), (t.stale_htg, prev.ht_growth, prev.stale_htg),
                           (t.stale_pct, prev.crown_ratio, prev.stale_pct), (t.stale_wk1, prev.wk1, prev.stale_wk1),
                           (t.stale_dbh, prev.dbh, prev.stale_dbh), (t.stale_ht2bf, prev.merch_top_bf, prev.stale_ht2bf),
                           (t.stale_ht2cf, prev.merch_top_cf, prev.stale_ht2cf), (t.stale_saw, prev.saw_cuft_vol, prev.stale_saw),
                           (t.stale_dg, prev.diam_growth, prev.stale_dg))
        m = min(length(d), length(old))
        copyto!(d, 1, old, 1, m); copyto!(d, 1, live, 1, min(n, m))
    end
    copyto!(t.stale_icr, 1, prev.stale_icr, 1, min(length(t.stale_icr), length(prev.stale_icr)))
    copyto!(t.stale_icr, 1, prev.crown_pct, 1, min(n, length(t.stale_icr)))
    copyto!(t.stale_cut, 1, prev.stale_cut, 1, min(length(t.stale_cut), length(prev.stale_cut)))
    copyto!(t.stale_cut, 1, prev.cut_code, 1, min(n, length(t.stale_cut)))
    f6 = (prev.foliage_bio, prev.abvgrd_carb, prev.merch_carb, prev.cubsaw_carb, prev.foliage_carb, prev.carbon_frac)
    @inbounds for k in 1:min(size(t.stale_fvb6, 2), size(prev.stale_fvb6, 2)), j in 1:6
        t.stale_fvb6[j, k] = k <= n ? f6[j][k] : prev.stale_fvb6[j, k]
    end
    # WK1 belongs to the record in that slot until DGDRIV loads it: COMPRS merges it and TREMOV moves it before the
    # inventory RDPR reads it (rd/rdmn1.f:155 squeezes the stand to IRCOMP records at RD initialization).
    copyto!(t.wk1, 1, t.stale_wk1, 1, min(t.n, length(t.stale_wk1)))
    # SCFV: INTREE never sets it. A previous stand that ran no cycle still has its inventory-dead block (purge_inventory_dead!).
    # (Its live records were laid over the shadow above; the dead slots sit at the top.)
    top = length(t.stale_saw) + 1
    @inbounds for k in 1:prev.ndead; t.stale_saw[top - k] = prev.saw_cuft_vol[n + k]; end
    copyto!(t.saw_cuft_vol, 1, t.stale_saw, 1, t.n)
    @inbounds for k in 1:t.ndead; t.saw_cuft_vol[t.n + k] = t.stale_saw[top - k]; end
    keep === nothing || ((t.stale_ht[lo], t.stale_htg[lo], t.stale_dbh[lo], t.stale_icr[lo], t.stale_cut[lo]) = keep)
    return t
end

"""
    triple_fvb6_slot!(t, dst, src)

Set the six FIAVBC fields base/triple.f:94-99 addresses through slot ITRN (FOLI_BIO, ABVGRD_CARB, MERCH_CARB,
CUBSAW_CARB, FOLI_CARB, CARB_FRAC) of record `dst` from record `src` when `src > 0`, else from `dst`'s stale slot
shadow (`stale_fvb6`).
"""
@inline function triple_fvb6_slot!(t::TreeList, dst::Int, src::Int)
    @inbounds if src > 0
        t.foliage_bio[dst] = t.foliage_bio[src]; t.abvgrd_carb[dst] = t.abvgrd_carb[src]
        t.merch_carb[dst] = t.merch_carb[src];   t.cubsaw_carb[dst] = t.cubsaw_carb[src]
        t.foliage_carb[dst] = t.foliage_carb[src]; t.carbon_frac[dst] = t.carbon_frac[src]
    else
        t.foliage_bio[dst] = t.stale_fvb6[1, dst]; t.abvgrd_carb[dst] = t.stale_fvb6[2, dst]
        t.merch_carb[dst] = t.stale_fvb6[3, dst];  t.cubsaw_carb[dst] = t.stale_fvb6[4, dst]
        t.foliage_carb[dst] = t.stale_fvb6[5, dst]; t.carbon_frac[dst] = t.stale_fvb6[6, dst]
    end
    return t
end

function tredel_compact!(t::TreeList; thresh::Float32 = 0f0, onmove = nothing)
    n = t.n; ndel = 0
    @inbounds for i in 1:n; t.tpa[i] <= thresh && (ndel += 1); end
    ndel == 0 && return t
    newn = n - ndel
    # Slots newn+1:n end up holding stale records (FVS keeps the dead at MAXTRE, so they are not reused until the next
    # TRIPLE/ESTAB). A slot no survivor leaves keeps its own (deleted) record; TREMOV (tremov.f:36-150) SWAPS the two
    # records, so a slot a survivor leaves holds the DELETED record from the vacancy it filled (set in the loop).
    @inbounds for k in (newn + 1):n; _stale_slot!(t, k, k); end
    iv = 1; ir = n
    @inbounds while true
        while iv <= n && t.tpa[iv] > thresh; iv += 1; end
        while ir >= 1 && t.tpa[ir] <= thresh; ir -= 1; end
        iv >= ir && break
        _stale_slot!(t, ir, iv)                     # TREMOV swap: slot IREC now holds record IVAC
        copy_tree!(t, iv, ir)                       # TREMOV(IVAC,IREC)
        onmove === nothing || onmove(iv, ir)        # extension per-record moves (RDTDEL, tredel.f:95)
        t.tpa[ir] = 0f0; iv += 1; ir -= 1
    end
    if t.ndead > 0
        @inbounds for k in 1:t.ndead; move_dead_record!(t, newn + k, n + k); end   # slots keep their stale FMOLDC fields
    end
    t.n = newn
    # A TREDEL removal triggers Fortran's species-sort REBUILD (spesrt→lnkchn→setup),
    # which re-lists each species in ASCENDING PHYSICAL record index — and crucially
    # does NOT re-run REASS (the post-TRIPLE U,C,L interleave, grincr.f:553), so the
    # tripled lineage order is discarded after a thin/comcup and replaced by physical
    # order. Reset sort_key to the compacted physical position so species_sort! (and
    # thus the DGSCOR per-tree RNG assignment) tracks the oracle post-removal.
    @inbounds for i in 1:newn; t.sort_key[i] = Float64(i); end
    return t
end

"""
    comcup!(t)

COMCUP (comcup.f, top half): each cycle, delete live records whose expansion factor
`PROB` (tpa) has fallen to ≤ 1e-5 — suppressed trees whittled to ~0 by mortality.
Uses the same swap-from-end TREDEL as a thin. Keeping them is harmless to the `.sum`
(they contribute ~0), but they would consume an extra per-tree DGSCOR random deviate
next cycle, drifting the RNG from the oracle. (The COMPRESS-keyword compression in the
bottom half of comcup.f is a management option: compress.jl.)
"""
comcup!(t::TreeList; onmove = nothing) = tredel_compact!(t; thresh = 1f-5, onmove = onmove)

"""
    permute_records!(t, lo, perm)

Reorder the contiguous record block `lo:lo+length(perm)-1` so that position `lo+k-1` receives the record that
was at `perm[k]` (every per-tree vector field plus the damage/ffe_oldcrw columns). `perm` must be a
permutation of that block. Used to lay newly established records out in FVS's per-plot booking order.
"""
function permute_records!(t::TreeList, lo::Int, perm::Vector{Int})
    hi = lo + length(perm) - 1
    for f in _TREE_VEC_FIELDS
        v = getfield(t, f)
        tmp = v[perm]
        @inbounds for k in eachindex(perm); v[lo + k - 1] = tmp[k]; end
    end
    t.damage[:, lo:hi]     = t.damage[:, perm]
    t.ffe_oldcrw[:, lo:hi] = t.ffe_oldcrw[:, perm]
    t.ffe_crownw[:, lo:hi] = t.ffe_crownw[:, perm]
    return t
end

"""
    spesrt_reorder!(t)

Reset the species-sort lineage key (`sort_key`) to each record's ascending physical
index — the effect of FVS's `SPESRT` rebuild (spesrt.f→lnkchn.f→setup.f), which
re-lists every species in ASCENDING PHYSICAL record order and DISCARDS the post-TRIPLE
`REASS` (upper,central,lower) lineage interleave (grincr.f:553). FVS calls SPESRT
whenever the tree list is modified: after a TREDEL removal (already handled inside
`tredel_compact!`) and — crucially — unconditionally after the establishment model
generates records (esgent.f:49, esnutr.f:138). A stand with active establishment
therefore enters the NEXT growth cycle's DGSCOR in ascending physical order, NOT the
REASS lineage order. (For a NOAUTOES stand no establishment SPESRT fires, so the REASS
interleave survives to the next cycle — which is why the eastern/NOAUTOES stochastic-DG
path keeps needing `species_sort!`'s lineage sort.)
"""
function spesrt_reorder!(t::TreeList)
    @inbounds for i in 1:t.n; t.sort_key[i] = Float64(i); end
    return t
end
