# =============================================================================
# Western Root Disease (WRD) extension — port of FVS rd/*.f
# =============================================================================
#
# Scope of THIS file (Chunk −1, infrastructure + keyword reader + inert seam):
#   * RD parameter constants        (rd/RDPARM.F77)
#   * RootDiseaseState               (the reduced-path members of /RDCOM/ /RDADD/
#                                     /RDCRY/ /RDARRY/ — commons ported as Julia state)
#   * rd_init_defaults!              (rd/rdinit.f — the scalar / small-array defaults)
#   * kw_rdin!                       (rd/rdin.f entry RDKEY — the RRTYPE / RRINIT /
#                                     SAREA / BBCLEAR / END subset)
#   * rd_active                      (rd/rdatv.f gate  L = RRTINV .OR. RRMAN)
#   * root_disease_setup! / _mn2! / _treg!  — the fvs.f/grincr.f/gradd.f engine seams,
#                                     wired GATED + INERT (early-return unless active);
#                                     the cycle work is in the rd_* functions further down.
#   * the rdblk1.f tables, the RD random numbers (rdrani/rdrann/rdranp), the center, spread, infection, mortality and
#     growth routines (rdsetp, rdcloc, rdinoc, rdarea, rdinf, rdmort, rdend, rdgrow, ...) and the reports.
#
# All references are to /workspace/ForestVegetationSimulator/rd/.

# --- rd/RDPARM.F77 PARAMETERs -------------------------------------------------
const RD_DSO    = 1        # dead standing outside center
const RD_DSII   = 2        # dead standing inside, infected
const RD_DSIU   = 3        # dead standing inside, uninfected
const RD_IRRTRE = 1500     # max FVS tree records RD dimensions for
const RD_ITOTSP = 40       # total species across all WRD variants
const RD_ITOTRR = 4        # number of modeled root diseases

# Disease index → name (rd/rdin.f RRTYPE echo; 1=P-annosus 2=S-annosus 3=Armillaria
# 4=Phellinus). RRTYPE 3 in the turnkey oracle echoes "ARMILLARIA".
const RD_DISEASE_NAMES = ("ANNOSUS-P", "ANNOSUS-S", "ARMILLARIA", "PHELLINUS")
const RD_DISEASE_CODES = ('P', 'S', 'A', 'W')   # rd/rdpr.f CHTYPE

# AbstractRootDiseaseState is forward-declared in core/state.jl (StandState field type).

"""
    RootDiseaseState

Julia port of the FVS Western Root Disease common-block state, reduced to the
members exercised by the center-init (RRINIT) reduced mortality path. Populated by
`rd_init_defaults!` then `kw_rdin!`. `active` mirrors the rd/rdatv.f gate.
"""
mutable struct RootDiseaseState <: AbstractRootDiseaseState
    # ---- activation / gate (rd/RDADD.F77 /RDADD/, rd/rdatv.f) ----
    iroot::Int32              # RD model on flag (rdinit 0 → RDIN sets 1)
    rrman::Bool               # manual (keyword) init used  → RRINIT
    rrtinv::Bool              # treelist init used          → RRTREIN (not in chunk 0)
    lrtype::Bool              # RRTYPE keyword was given
    lbbon::Bool               # bark beetles default-on unless BBCLEAR (rdin END handler)
    bbclear::Bool             # BBCLEAR seen → suppress default bark beetles

    # ---- disease selection (rd/rdin.f RRTYPE) ----
    minrr::Int32              # lowest active disease number
    maxrr::Int32              # highest active disease number

    # ---- stand geometry (rd/RDCOM.F77) ----
    sarea::Float32            # stand area, acres
    dimen::Float32            # stand square dimension, ft = sqrt(SAREA)*208.7
    irhab::Int32              # habitat flag (1 default; 2 after IRGEN(8) year)
    istep::Int32              # time-slot counter (= ICYC+1); advanced in rdmn2

    # ---- per-disease init parameters (dim RD_ITOTRR) ----
    ncents::Vector{Int32}     # number of disease centers
    parea::Vector{Float32}    # diseased patch area, acres
    ooarea::Vector{Float32}   # previous-cycle PAREA
    lyarea::Vector{Float32}   # rd/rdpr.f LYAREA: PAREA at the last RDPR (zeroed at ICYC 0; oracle patch fvs-15 SAVEs it)
    prkill::Vector{Float32}   # infected trees/acre in diseased area (RRINIT fld3)
    prun::Vector{Float32}     # uninfected trees/acre in diseased area (RRINIT fld4)
    rrincs::Vector{Float32}   # initial proportion of roots infected (RRINIT fld5)
    rrnew::Vector{Float32}    # mean proportion roots infected for a NEW infection (rdinit RRNEW)
    lparea::Vector{Bool}      # PAREA set by keyword (do not default to 0.25·SAREA)
    lonect::Vector{Int32}     # 0 unassigned / 1 stand-is-one-center / 2 multiplot
    ipcflg::Vector{Int32}     # 0 random centers / 1 centers read explicitly

    # ---- mortality-curve constants (rd/rdinit.f; RRTYPE-independent) ----
    xxinf::NTuple{5,Float32}  # DBH knots of the years-to-kill curve (TEMP16)
    yyinf::NTuple{5,Float32}  # years-to-kill knots (TEMP17)
    nninf::Int32              # number of active knots (=3)
    stcut::NTuple{5,Float32}  # stump size-class breakpoints
    xminkl::Vector{Float32}   # min time-to-kill offset per disease (=0)
    xminlf::Vector{Float32}   # min inoculum lifespan per disease ({1,1,1,20})

    # ---- RD random-number generator (rd/RDADD.F77 /RRANN/ + rd/rdin.f RSEED) ----
    #   The WRD model uses its OWN Park–Miller stream (16807, mod 2147483647), seeded
    #   from DSEED, kept SEPARATE from the base FVS `rann` stream. rd/rdrani.f init,
    #   rd/rdrann.f draw. DSEED default 889347.0 (rd/rdinit.f); RSEED keyword overrides.
    dseed::Float64            # RD seed (rd/rdinit.f DSEED; RSEED keyword sets it)
    rd_s0::Float64            # /RRANN/ S0 — current generator state
    rd_s1::Float64            # /RRANN/ S1 — last-produced state
    rd_ss::Float64            # /RRANN/ SS — seed state (odd-forced INT(DSEED))
    # ---- rd/rdranp.f binomial random-proportion memo (/RDCOM/ OLDPRP,CDF) ----
    rd_oldprp::Float32        # last PROPIN (skips CDF rebuild when unchanged)
    rd_cdf::Vector{Float32}   # cumulative distribution buffer (size 1001 in FVS)

    # ---- disease-center geometry (rd/RDCOM.F77 PCENTS/IRRSP; rd/rdcloc.f, rd/rdarea.f) ----
    irrsp::Int32                     # current disease type being placed (rdsetp DO-600 loop)
    pcents::Array{Float32,3}         # PCENTS(ITOTRR,100,3): (x,y,radius) ft, per center
    yincpt::Float32                  # SDI→roots effect intercept (rdsetp)
    sdislp::Float32                  # SDI slope (rdinit −0.0033)
    sdnorm::Float32                  # SDI normal (rdinit 369.0)

    # ---- host-species crosswalk + per-disease density normalizer (rd/rdsetp.f) ----
    irtspc::Vector{Int32}     # host-species → base-RD-species crosswalk (rdblk1.f IRTSPC)
    rrgen1::Vector{Float32}   # RRGEN(idi,1): infected+uninfected density → normalized to 1

    # ---- per-record initial-infection state (rd/rdsetp.f tree loop) ----
    #   Sized to the tree list at rd_setp!; the reduced RRINIT manual-init path.
    probi::Vector{Float32}    # PROBI(I,1,1)  infected TPA inside patches
    probiu::Vector{Float32}   # PROBIU(I)     uninfected TPA inside patches
    fprob::Vector{Float32}    # FPROB(I)      TPA outside patches
    propi::Vector{Float32}    # PROPI(I,1,1)  proportion of roots infected (RDRANP draw)
    probl::Vector{Float32}    # PROBL(I) = PROB(I)
    propn::Vector{Float32}    # PROPN(I)      per-record infected proportion (rdiprp)

    # ---- per-cycle driver working state (RDDriver; lazily built at LSTART) ----
    #   Holds the 3-D PROBI/PROPI, PROBIT, FFPROB, ROOTL, RRKILL, the per-center
    #   RRATES, the stump lists (PROBDA/DBHDA/ROOTDA), and the RDEND/RDGROW carry
    #   arrays. Typed `Any` so the struct need not forward-declare RDDriver.
    driver::Any               # ::Union{Nothing,RDDriver}
    wk1::Vector{Float32}      # WK1(I) = DG(I) at the start of this cycle's DGDRIV (dgdriv.f:161); RDPR CFVPA reads it
    icyc::Int32               # RD cycle counter (FVS ICYC; 0 at LSTART, +1 per grow cycle)
    sum_rows::Vector{Any}     # RDSUM accumulator: (year, rd_sum_report) per cycle (FVS_RD_Sum / dbsrd.f DBSRD1)
    det_rows::Vector{Any}     # RDDETAIL accumulator: (year, rd_det_report) per cycle (FVS_RD_Det / dbsrd.f DBSRD2)
    corinf::Matrix{Float32}   # CORINF(ITOTRR,2): (1)=new-infected TPA / (2)=exposed TPA inside patch (rdinsd.f)
    expinf::Matrix{Float32}   # EXPINF(ITOTRR,2): (1)=new-infected / (2)=new TPA by area expansion (rdinf.f); zeroed each report
    prinf::Vector{Float32}    # PRINF(1:ITOTRR) — weighted-average proportion of infected roots per disease type, as last
                              # set by RDSETP (:2200-2500) or RDCNTL DO 800 (after RDMORT); RDPR/RDDOUT report this value
    prinf_sp::Vector{Float32} # PRINF(KSP+ITOTRR) — the same per host species
    oldtpa::Float32           # OLDTPA / ORMSQD as GRINCR saves them at the cycle start (grincr.f:281/285: DENSE's TPROB and
    ormsqd::Float32           # RMSQD = SQRT(ΣD·(D·P)/TPROB), species-major IND1); RDROOT's SDI effect reads them. −1 = unset

    ircomp::Int32             # IRCOMP — RDMN1(2) compression target (rdinit.f:699 400; RRCOMP keyword, rdin.f option 19)
    pr_due::Bool              # the inventory RDPR (fvs.f:347) is still to come: rd_mn1_compress!
    setp_deferred::Bool       # manual init with ITRN>IRRTRE: RDMN1(2) compresses, then RDSETP (fvs.f:346), at cycle start
    skip_dense::Bool          # RDMN1 compressed without a DENSE: cycle 1's GRINCR (no thin) keeps the inventory DENSE
    inflag::Int32             # INFLAG (rdinit.f:697 0): stand-entry carryover flag — RDSTR sets 1 (3 = nested cut at AGECUR)
    agecur::Float32           # AGECUR (rdinit.f:663 0.0): carryover year (IY(ICYC+IRGEN(1))), 3000 = none
    rrjinc::Vector{Float32}   # RRJINC(ITOTRR) (rdinit.f:460 0): RDJUMP's ROOTL·outside-density mean, the next jump's increment
    mn2_cyc::Int32            # control.cycle of the last RDMN2 (the .sum driver runs it ahead of CUTS, grincr.f:225 < :302)
    iyear::Int32              # IYEAR (rdinit.f:718 0; rdmn2.f:59 += INT(FINT)): years simulated, dates the spore centers
    spprop::Vector{Float32}   # SPPROP(ITOTRR) (rdinit.f:409 0): share of center area (Σr²) that is spore-initiated
    jcensp::Matrix{Int32}     # JCENSP(ITOTRR,100): IYEAR a spore center was made (rdspl2.f:91); RDZERO does NOT shift it
    lspflg::Vector{Bool}      # LSPFLG(3) (rdinit.f:384): spore-stump cohort slot in use (1 = this entry, 2/3 = older)
    isdate::Vector{Int32}     # ISDATE(3): the cohort's entry year IY(ICYC)
    spst::Array{Float32,5}    # (k,IDI,wood,ISL,slot): k = 1 STOUT 2 DBHOUT 3 RTOUT 4 STUIN 5 DBHUIN 6 RTUIN (RDADD.F77)
    stnew::Float32            # rdspor.f STNEW — a SAVEd local (-fno-automatic): kept when DIAM < SPDBH skips its assignment
    spinf::Vector{Float32}    # SPINF(ITOTRR)  (rdinit.f:772-775 .1/.1/0/0): proportion of cut stumps spore-infected  — SPORE
    spdbh::Vector{Float32}    # SPDBH(ITOTRR)  (rdinit.f:408 14.0): minimum stump DBH to spore-infect / found a center — SPORE
    spytk::Vector{Float32}    # SPYTK(ITOTRR)  (rdinit.f:410 3.0): time-to-death multiplier on spore centers           — SPORE
    sptran::Vector{Float32}   # SPTRAN(ITOTRR) (rdinit.f:411 0.5): infection-probability multiplier on spore centers   — SPORE
    irspty::Int32             # IRSPTY (rdinit.f:708 1): 0 static RRRSET spread, 1 dynamic per-center RRATES, 2 dynamic mean — SPREAD
    rrrset::Vector{Float32}   # RRRSET(ITOTRR) (rdinit.f:461 1.0): the static spread rate, ft/yr                       — SPREAD
    nmont::Int32              # NMONT (rdinit.f:738 10): RDSPRD Monte-Carlo spread simulations                         — SPREAD
    lborax::Vector{Bool}      # LBORAX(2) (rdinit.f:723-724): (1) a BORATE keyword was read, (2) 2430 looked up this cycle
    botrt::Float32            # BOTRT (rdinit.f:668 0.95): proportion of stumps ≥ BODBH borate-treated (RDSPUP ADJBOR)
    bodbh::Float32            # BODBH (rdinit.f:669 12.0)
    crnsto::Array{Float32,3}  # CRNSTO(ITOTRR,2,5) (rdinit.f:476 0): PROBD as the entry cycle's RDTREG left it (rdtreg.f:225-230),
                              # the stumps RDCENT turns into the carryover centers (rdcntl.f:403-405)
    itype3_pend::Bool         # RDCNTL's carryover ran this cycle: ITYPE = 3 from ESNUTR on (`rd_commit_itype!`)
    treg_on::Bool             # this cycle's RDTREG passed its TPAREA/LSPFLG gate (rdtreg.f:38-42 GOTO 300 skips :10000)
    acts::Vector{Tuple{Int,Int,Vector{Float32}}}   # OPNEW (date, activity code, PRMS) of the RD keywords: 2401 SPREAD,
    act_done::Vector{Bool}                          # 2430 BORATE, 2431 SPORE (rdin.f); act_done = OPDONE
    # ---- the coefficient tables and switches the RDIN keywords change (rd/rdinit.f defaults, one copy per stand) ----
    habfac::Array{Float32,3}  # HABFAC(ITOTSP,ITOTRR,2) time-to-death multipliers — TTDMULT (ihab 2 = after IRGEN(8))
    pninf::Matrix{Float32}    # PNINF(ITOTSP,ITOTRR) probability of infection — INFMULT
    sssfac::Matrix{Float32}   # SSSFAC (rdinit.f:527 1.0): the dated-INFMULT factor RDTREG applies to PNINF in IRGEN(9)
    pkills::Matrix{Float32}   # PKILLS proportion of roots infected at death — INFKILL
    pcolo::Matrix{Float32}    # PCOLO proportion of roots colonized after death — INFCOLO
    idityp::Vector{Int32}     # IDITYP(ITOTSP) annosus type of each host (0 non-host) — RRHOSTS
    decfn::Array{Float32,3}   # DECFN(ITOTRR,2,2) / RSITFN(ITOTRR,2) / YRSITF(ITOTRR,2,2) inoculum decay — INOCLIFE
    rsitfn::Matrix{Float32}
    yrsitf::Array{Float32,3}
    tnjump::Vector{Float32}   # TNJUMP(ITOTRR) (rdinit.f:777-780) post-entry jump radii — RRJUMP
    irgen4::Int32             # IRGEN(4) (rdinit.f ITEMP3 3000): year the TDISTN spatial distribution starts flipping
    irgen8::Int32             # IRGEN(8) (3000): year RDTREG switches to HABFAC(·,·,2) (IRHAB 2) — dated TTDMULT
    irgen9::Int32             # IRGEN(9) (3000): year RDTREG multiplies PNINF by SSSFAC — dated INFMULT
    irstyp::Int32             # IRSTYP (rdinit.f:709 0): RDSPRD tree placement 0 random / 1 lattice — TDISTN
    rrsfrn::Float32           # RRSFRN (rdinit.f:798 1.0): lattice jitter — TDISTN
    ninsim::Int32             # NINSIM (rdinit.f:737 1): RDINSD simulations — INFSIMS
    reinek::Vector{Float32}   # REINEK(4) (rdinit.f:790-793 0,0,0,−1.605): RDCSD type-1 beetle density method — DNSCALC
    dedage::Vector{Int32}     # DEDAGE(5) (rdinit.f:673-677): years dead of inventory stumps (RDPRIN, RRTREIN only) — TIMEDEAD
    irdplt::Matrix{Int32}     # IRDPLT(ITOTRR,50) (rdinit.f:422 0): diseased sub-plot ids — PLREAD (RDSETP NDPLTS)
    idobb::Int32              # IDOBB (rdinit.f:690 0): bark-beetle events scheduled (END schedules the defaults if ≤ 0)
    bb1go::Bool; bb2go::Bool; wingo::Bool; reingo::Bool   # rdin.f: BBTYPE1, BBTYPE2, WINDTHR, DNSCALC seen (END's warnings)
    ibbout::Bool              # IBBOUT > 0 (BBOUT, rdin.f:2611): RDOAGM calls RDBOUT ⇒ FVS_RD_Beetle (DBSRD3) + the .out table
    bbout_lines::Vector{String}   # RDBOUT's general-report records as GENPRT prints them into the .out (genrpt.f: '(1X,I5,1X,A)'
                                  # read back, TRIM(RECORD(1:133)) written), in write order; empty until RDBOUT's ISTEP=2 GETID
    bbout_id::Bool            # IDRDOUT(3) ≠ 0: RDBOUT's GETID ran (ISTEP = 2) — rdinit.f:693 resets it per stand
    isdout::Int32             # ISDOUT (rdin.f:1096 INFSIMS; NOT reset by rdinit.f): RDIOUT's output unit, 0 = off
    isd_path::String          # the file ISDOUT is connected to (OPEN-bound name, else fort.<ISDOUT>)
    isd_lines::Vector{String} # RDIOUT records this stand (rdiout.f), appended to isd_path by run_keyfile
    det_lines::Vector{String} # RDDOUT's detail table (IDRDOUT(2), RRDOUT) as GENPRT prints it into the .out
    pr_lines::Vector{String}  # RDPR's summary table (IDRDOUT(1)) as GENPRT prints it into the .out
    genrpt::Vector{Symbol}    # the RD general reports in GETID order (:det RDDOUT, :pr RDPR, :bb RDBOUT): GENPRT prints by id
    irgen2::Int32             # IRGEN(2) (rdinit.f:182,588 24; RRECHO field 1): RDPR's machine-readable output unit
    irgen7::Bool              # IRGEN(7) = 1 (RRECHO, rdin.f:1911; rdinit.f:588 0): RDPR writes FORMAT 4099 to IRGEN(2)
    rrecho_path::String       # the file IRGEN(2) is connected to (OPEN-bound name, else fort.<IRGEN(2)>)
    rrecho_lines::Vector{String}  # RDPR FORMAT 4099 records this stand
    imcout::Int32             # IMCOUT (SMCOUT rdin.f:2576-2577, default unit 26; COMMON, never reset): RDSOUT's unit, 0 = off
    smc_path::String          # the file IMCOUT is connected to
    smc_lines::Vector{String} # RDSOUT records this stand (rdsout.f)
    smc_firstl::Bool          # rdsout.f FIRSTL (DATA .FALSE.; .TRUE. at the ISTEP-2 head, .FALSE. after the first labelled rows)
    sdrate::Vector{Float32}   # SDRATE(ITOTRR): RDSPRD's s.d. of the Monte-Carlo spread rates (rdsprd.f:567-572)
    mc_rate::Matrix{Float32}  # MCRATE(ITOTRR,50): RDSPRD's per-simulation spread rates (rdsprd.f:552-557)
    mc_tree::Matrix{Int32}    # MCTREE(ITOTRR,50): trees in each simulation (rdsprd.f:332)
    sprqmd::Matrix{Float32}   # SPRQMD(ITOTRR,50): QMD of each simulation's trees (rdsprd.f:328-331)
    anuinf::Matrix{Float32}   # ANUINF(ITOTRR,50) (rdinit.f:419 0): new infections per RDINSD simulation
    infisd::Matrix{Int32}     # INFISD(ITOTRR,50) (rdinit.f:421 0): inoculum sources (IRINCS) per RDINSD simulation
    irdout::Bool              # IRDOUT (rdinit.f:700 0; RRDOUT rdin.f:1395 = 1): RDPR calls RDDOUT ⇒ FVS_RD_Det (DBSRD2)
    bb_rows::Vector{Any}      # RDBOUT rows (year, species, MRTIN(7), …) for FVS_RD_Beetle
    fringe::Vector{Float32}   # FRINGE(ITOTRR): RDBB4's patch-expansion fringe area (zeroed per RDOAGM for MINRR..MAXRR)
    lplinf::Bool              # LPLINF: PLOTINF used (rdin.f option 36)
    ianplt::Matrix{Int32}     # IANPLT(ITOTRR,50): PLOTINF sub-plot ids
    plprop::Matrix{Float32}   # PLPROP(ITOTRR,50): PLOTINF proportion infected per sub-plot
    iprfl::Vector{Int32}      # IPRFL(record) from RDDAM (live 1..n, dead n+1..n+ndead)
    idplot::Vector{Int32}     # IDPLOT(record) from RDDAM (PLOTINF)
    rowibp2::Float32          # ROWIBP(·,2): 1 (rdinit.f:508) until RDOWI (RDOAGM cycle 1) sets ROWIBP(·,1)/Σ_MAXSP ROWIBP(·,1)
    stread_pend::Vector{Any}  # STREAD stumps (IDI, IS, ISL, IST, DEN, DIAM, ROTD, JRAGED) replayed into the driver at RDSETP
    backing::Any              # ::Union{Nothing,RDDriver} — the per-record RD COMMON image past the live records: FVS's
                              # arrays are fixed-size, so a slot freed by TREDEL/COMPRS keeps its last values until a new
                              # record reuses it (RDESTB resets only part of it). See _rd_resize_driver!.
    tr::Any                   # the stand, for the DEBUG trace (`_rdt`), or nothing
    yrri::Vector{Float32}     # YRRI(1:3), RDINSD's last tree positions: RDSLP's trace shows them behind YHT and YDBH
    testag::Float32           # RDCNTL's TESTAG, a saved local: only its last trace line reads it
    RootDiseaseState() = rd_init_defaults!(new())
end

"""
    rd_init_defaults!(rd) -> rd

Port of rd/rdinit.f: the RD common-block default initialization (the members the
reduced center-init mortality path reads). Values verified against the live FVSkt
oracle's RDIN option echo.
"""
function rd_init_defaults!(rd::RootDiseaseState)
    rd.tr = nothing; rd.testag = 0f0; rd.yrri = zeros(Float32, 3)
    rd.prinf = zeros(Float32, RD_ITOTRR); rd.prinf_sp = Float32[]
    rd.oldtpa = -1f0; rd.ormsqd = -1f0
    rd.inflag = Int32(0); rd.agecur = 0f0; rd.rrjinc = zeros(Float32, RD_ITOTRR); rd.mn2_cyc = Int32(-1)
    rd.iyear = Int32(0); rd.spprop = zeros(Float32, RD_ITOTRR); rd.jcensp = zeros(Int32, RD_ITOTRR, 100)
    rd.lspflg = fill(false, 3); rd.isdate = zeros(Int32, 3); rd.spst = zeros(Float32, 6, 2, 2, 5, 3); rd.stnew = 0f0
    rd.spinf = copy(RD_SPINF); rd.spdbh = copy(RD_SPDBH); rd.spytk = fill(RD_SPYTK0, RD_ITOTRR); rd.sptran = fill(RD_SPTRAN, RD_ITOTRR)
    rd.irspty = Int32(1); rd.rrrset = ones(Float32, RD_ITOTRR); rd.nmont = Int32(10)
    rd.lborax = [false, false]; rd.botrt = 0.95f0; rd.bodbh = 12.0f0
    rd.acts = Tuple{Int,Int,Vector{Float32}}[]; rd.act_done = Bool[]
    rd.crnsto = zeros(Float32, RD_ITOTRR, 2, 5); rd.treg_on = false; rd.itype3_pend = false
    rd.habfac = copy(RD_HABFAC); rd.pninf = copy(RD_PNINF); rd.sssfac = ones(Float32, RD_ITOTSP, RD_ITOTRR)
    rd.pkills = copy(RD_PKILLS); rd.pcolo = copy(RD_PCOLO); rd.idityp = copy(RD_IDITYP)
    rd.decfn = copy(RD_DECFN); rd.rsitfn = copy(RD_RSITFN); rd.yrsitf = copy(RD_YRSITF); rd.tnjump = copy(RD_TNJUMP)
    rd.irgen4 = Int32(3000); rd.irgen8 = Int32(3000); rd.irgen9 = Int32(3000)
    rd.irstyp = Int32(0); rd.rrsfrn = 1.0f0; rd.ninsim = Int32(1)
    rd.reinek = Float32[0, 0, 0, -1.605]; rd.dedage = Int32[5, 10, 15, 15, 15]
    rd.irdplt = zeros(Int32, RD_ITOTRR, 50); rd.idobb = Int32(0); rd.ibbout = false; rd.irdout = false; rd.bb_rows = Any[];
    rd.bbout_lines = String[]; rd.bbout_id = false; rd.isdout = Int32(0); rd.isd_path = ""; rd.isd_lines = String[]
    rd.det_lines = String[]; rd.pr_lines = String[]; rd.genrpt = Symbol[]
    rd.irgen2 = Int32(24); rd.irgen7 = false; rd.rrecho_path = ""; rd.rrecho_lines = String[]
    rd.imcout = Int32(0); rd.smc_path = ""; rd.smc_lines = String[]; rd.smc_firstl = false
    rd.sdrate = zeros(Float32, RD_ITOTRR); rd.mc_rate = zeros(Float32, RD_ITOTRR, 50)
    rd.mc_tree = zeros(Int32, RD_ITOTRR, 50); rd.sprqmd = zeros(Float32, RD_ITOTRR, 50)
    rd.anuinf = zeros(Float32, RD_ITOTRR, 50); rd.infisd = zeros(Int32, RD_ITOTRR, 50); rd.fringe = zeros(Float32, RD_ITOTRR); rd.stread_pend = Any[]; rd.rowibp2 = 1.0f0
    rd.lplinf = false; rd.ianplt = zeros(Int32, RD_ITOTRR, 50); rd.plprop = zeros(Float32, RD_ITOTRR, 50)
    rd.iprfl = Int32[]; rd.idplot = Int32[]
    rd.iroot  = Int32(0)
    rd.rrman  = false
    rd.rrtinv = false
    rd.lrtype = false
    rd.lbbon  = true
    rd.bbclear = false; rd.bb1go = false; rd.bb2go = false; rd.wingo = false; rd.reingo = false

    rd.minrr = Int32(1)       # rdinit MINRR=1, MAXRR=2 (annosus) — overwritten by RRTYPE
    rd.maxrr = Int32(2)

    rd.sarea = 100.0f0
    rd.dimen = 2087.0f0       # sqrt(100)*208.7
    rd.irhab = Int32(1)
    rd.istep = Int32(1)
    rd.ircomp = Int32(400)    # rdinit.f:699
    rd.setp_deferred = false; rd.pr_due = false
    rd.skip_dense = false

    n = RD_ITOTRR
    rd.ncents = fill(Int32(20), n)      # rdinit NCENTS=20
    rd.parea  = fill(25.0f0, n)         # rdinit PAREA=25
    rd.ooarea = zeros(Float32, n)
    rd.lyarea = zeros(Float32, n)
    rd.prkill = fill(0.5f0, n)          # rdinit PRKILL=0.5
    rd.prun   = fill(0.5f0, n)          # rdinit PRUN=0.5
    rd.rrincs = fill(0.1f0, n)          # rdinit RRINCS=0.1
    rd.rrnew  = Float32[0.001, 0.001, 0.05, 0.05]   # rdinit RRNEW (Annosus 0.001; Armillaria/Phellinus 0.05)
    rd.lparea = fill(false, n)
    rd.lonect = fill(Int32(0), n)
    rd.ipcflg = fill(Int32(0), n)

    rd.xxinf = (0.0f0, 3.9f0, 35.4f0, 0.0f0, 0.0f0)     # TEMP16
    rd.yyinf = (0.0f0, 5.0f0, 40.0f0, 0.0f0, 0.0f0)     # TEMP17
    rd.nninf = Int32(3)
    rd.stcut = (0.0f0, 12.0f0, 24.0f0, 48.0f0, 100.0f0)
    rd.xminkl = fill(0.0f0, n)
    rd.xminlf = Float32[1.0, 1.0, 1.0, 20.0]            # TEMP15

    rd.dseed = 889347.0                                 # rd/rdinit.f DSEED = 889347.0
    rd.rd_oldprp = -1.0f0                                # forces first CDF build
    rd.rd_cdf = Float32[]
    rd_rani!(rd, rd.dseed)                               # seed the RD stream (rd/rdrani.f)

    rd.irrsp  = Int32(0)
    rd.pcents = zeros(Float32, RD_ITOTRR, 100, 3)
    rd.yincpt = 1.0f0
    rd.sdislp = -0.0033f0                                # rd/rdinit.f SDISLP = -0.0033
    rd.sdnorm = 369.0f0                                  # rd/rdinit.f SDNORM = 369.0

    rd.irtspc = copy(RD_IRTSPC_KT)                       # rdblk1.f IRTSPC (NI/CI/KT base crosswalk)
    rd.rrgen1 = zeros(Float32, n)                        # rdinit RRGEN(IDI,1) = 0
    rd.probi  = Float32[]
    rd.probiu = Float32[]
    rd.fprob  = Float32[]
    rd.propi  = Float32[]
    rd.probl  = Float32[]
    rd.propn  = Float32[]
    rd.driver = nothing
    rd.backing = nothing
    rd.wk1    = Float32[]
    rd.icyc   = Int32(0)
    rd.sum_rows = Any[]
    rd.det_rows = Any[]
    rd.corinf = zeros(Float32, RD_ITOTRR, 2)
    rd.expinf = zeros(Float32, RD_ITOTRR, 2)
    return rd
end

# -----------------------------------------------------------------------------
# rd_sum_report (rd/rdpr.f DBSRD1 aggregation) — the FVS_RD_Sum "1st report":
# summary statistics for a root-disease area, per active disease type, aggregated
# from the driver (per-record PROBIU/PROBIT/RDKILL, stump PROBDA/DBHDA, spread
# RRRATE) + the tree list (CFV/DBH), ALL per-acre-in-disease-area. Reads state
# post-`rd_end_apply!` — additive, does not touch the WRD kernels. Values are the
# METRIC form DBSRD1 emits (PAREA·ACRtoHA, RRRATE·FTtoM, /ACRtoHA, ·FT2/FT3pACR…).
# The 4 new-infection columns (New_Inf_Prp_Ins/Exp/Tot) + Ave_Pct_Root_Inf need
# the CORINF/EXPINF/PRINF accumulators. Validated bit-exact-or-cornered vs FVSkt_clean (11-row rdsum_oracle).
# -----------------------------------------------------------------------------
const _RD_ACRtoHA        = 0.4046945f0    # base/PRGPRM.F77 PARAMETERs
const _RD_HAtoACR        = 2.471f0        # METRIC.F77 HAtoACR (rdin.f LMTRIC keyword-field conversions)
const _RD_MtoFT          = 3.28084f0      # METRIC.F77 MtoFT  (rdin.f SPREAD static rates)
const _RD_CMtoIN         = 0.3937f0       # METRIC.F77 CMtoIN (rdin.f SPORE/BORATE minimum DBH)
const _RD_FTtoM          = 0.3048f0
const _RD_FT2pACRtoM2pHA = 0.2295643f0
const _RD_FT3pACRtoM3pHA = 0.0699713f0
const _RD_TYPE_CHAR = ("P", "S", "A", "W") # CHTYPE (rd/rdpr.f DATA CHTYPE/'P','S','A','W'/); idi 3=Armillaria='A'

# RDPR's per-cycle control (rd/rdpr.f:73-79,162-165,275-290,312), run whenever RD is active (fvs.f:357/414, IROOT≠0) —
# not only when FVS_RD_Sum is requested. With no diseased area (PAREA≤0) there is no DBSRD1 row; if the area was
# positive at the previous RDPR (LYAREA>0) the 6000 branch zeroes the spread rate RRRATE. LYAREA ← PAREA afterwards.
# (LYAREA is an un-SAVEd local upstream — oracle patch fvs-15 adds SAVE LYAREA, which -fno-automatic used to give.)
#
# The same call writes RDPR's general-report summary table (rdpr.f:111-139 head at ISTEP 1 + GETID(IDRDOUT(1)); FORMAT
# 2098 rows for a diseased type, 2199 when the area just vanished, a 130-dash line after the types when one 2098 row was
# written and MINRR ≠ MAXRR), RDDOUT's detail table first when RRDOUT is on (rdpr.f:107), and with RRECHO a FORMAT 4099
# record per type to unit IRGEN(2). (rdpr.f:134-137 never prints its note on combined pest models: only mpbin.f and
# dfbin.f call TXNOTE, each for its own LXNOTE; RDCOM's is never set.)
function rd_pr!(rd::RootDiseaseState, s::StandState, yr::Integer, iage::Integer)
    d = rd.driver::RDDriver
    lm = _rd_lmtric(s)
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr)
    firstl = true                                            # rdpr.f:83
    rpt_on(s) && (_mrep(s).e[:rd_unit] = true)               # GETLUN (rdpr.f:113): not reached without trees (rdpr.f:81)
    tr = _rdt(rd, "RDPR")
    for idi in minrr:maxrr                                   # rdpr.f DO 5000 IRRSP = MINRR,MAXRR: one row per type
        rd.irdout && _rd_dout_text!(rd, s, idi, yr)          # rdpr.f:107 IF (IRDOUT .NE. 0) CALL RDDOUT
        tr && _rdp(rd, "('IN RDPR ISTEP=',I5)", rd.istep)
        if Int(rd.istep) == 1 && idi == minrr                # rdpr.f:111 GETID(IDRDOUT(1)) + the table head
            (push!(rd.genrpt, :pr); gen_id!(s, :pr)); _rd_pr_head!(rd, s, lm)
        elseif tr
            _rdp(rd, "('IN RDPR:ISTEP ICYC JYR=',3I5)", rd.istep, dbg_icyc(s), yr)
        end
        tr && rd.parea[idi] > 0f0 && _tr_rdpr(rd, s, idi)
        L = (:pr in rd.genrpt) ? rd.pr_lines : String[]      # IDRDOUT(1) = 0 (no GETID yet) ⇒ GENPRT never prints them
        parea = rd.parea[idi]
        rr = idi <= length(d.rrrate) ? d.rrrate[idi] : 0f0
        ncent = idi <= length(rd.ncents) ? Int(rd.ncents[idi]) : 0
        ty = 1 <= idi <= 4 ? _RD_TYPE_CHAR[idi] : "A"
        a  = lm ? parea * _RD_ACRtoHA : parea
        ech = nothing                                        # FORMAT 4099's TSTMPS..TPRINF, CORE/EXPAND/TOTINF (0 off the 2098 path)
        if parea <= 0f0
            if rd.lyarea[idi] > 0f0                          # rdpr.f:6000 — FORMAT 2199, then RRRATE = 0
                push!(L, _rd_genprt(_rdI(yr, 4) * _rdI(iage, 6) * "    " * ty * _rdI(ncent, 4) * _rdF(a, 8, 2) *
                                    _rdF(lm ? rr * _RD_FTtoM : rr, 8, 2)))
                idi <= length(d.rrrate) && (d.rrrate[idi] = 0f0)
                rr = 0f0
            end
        else
            rec = rd_sum_report(rd, s, yr, iage, idi)
            s.control.dbs_rd_sum && push!(rd.sum_rows, (yr, rec))
            push!(L, _rd_genprt(_rdI(yr, 4) * _rdI(iage, 6) * "    " * ty * _rdI(ncent, 4) * _rdF(rec.RD_Area, 8, 2) *
                                _rdF(rec.Spread, 8, 2) * _rdF(rec.Stumps, 8, 1) * _rdF(rec.Stumps_BA, 8, 1) *
                                _rdF(rec.Mort_TPA, 8, 1) * _rdF(rec.Mort_CuFt, 8, 1) * "   " * _rdF(rec.UnInf_TPA, 8, 1) *
                                _rdF(rec.Inf_TPA, 8, 1) * _rdF(rec.Ave_Pct_Root_Inf, 8, 1) *
                                _rdF(rec.Live_Merch_CuFt, 8, 0) * _rdF(rec.Live_BA, 7, 0) * " " *
                                _rdF(rec.New_Inf_Prp_Ins, 5, 3) * "   " * _rdF(rec.New_Inf_Prp_Exp, 5, 3) * "   " *
                                _rdF(rec.New_Inf_Prp_Tot, 5, 3)))
            firstl = false
            ech = rec
        end
        if rd.irgen2 > 0 && rd.irgen7                        # rdpr.f:290-305 FORMAT 4099 to unit IRGEN(2)
            darea = parea - rd.lyarea[idi]
            z = 0f0
            push!(rd.rrecho_lines, _rdI(yr, 4) * _rdI(iage, 6) * "    " * ty * _rdI(ncent, 4) * _rdF(a, 8, 2) *
                  _rdF(lm ? rr * _RD_FTtoM : rr, 8, 2) *
                  _rdF(ech === nothing ? z : ech.Stumps, 8, 1) * _rdF(ech === nothing ? z : ech.Stumps_BA, 8, 1) *
                  _rdF(ech === nothing ? z : ech.Mort_TPA, 8, 1) * _rdF(ech === nothing ? z : ech.Mort_CuFt, 8, 1) * "   " *
                  _rdF(ech === nothing ? z : ech.UnInf_TPA, 8, 1) * _rdF(ech === nothing ? z : ech.Inf_TPA, 8, 1) *
                  _rdF(ech === nothing ? z : ech.Ave_Pct_Root_Inf, 8, 1) * _rdF(lm ? darea * _RD_ACRtoHA : darea, 8, 2) * " " *
                  _rdF(ech === nothing ? z : ech.New_Inf_Prp_Ins, 5, 3) * "   " *
                  _rdF(ech === nothing ? z : ech.New_Inf_Prp_Exp, 5, 3) * "   " *
                  _rdF(ech === nothing ? z : ech.New_Inf_Prp_Tot, 5, 3))
        end
        rd.lyarea[idi] = parea
        rd.corinf[idi, 1] = 0.0f0; rd.corinf[idi, 2] = 0.0f0   # rdpr.f:316-319 (every path reaches 7300)
        rd.expinf[idi, 1] = 0.0f0; rd.expinf[idi, 2] = 0.0f0
    end
    (!firstl && minrr != maxrr && :pr in rd.genrpt) && push!(rd.pr_lines, _rd_genprt("-"^130))   # rdpr.f:324-325
    return nothing
end

_rd_stars130() = _rd_genprt("* "^65)
_rd_standid_line(s::StandState) = _rd_genprt(" "^33 * "STAND ID= " * first(rpad(s.plot.stand_id, 26), 26) * " "^5 *
                                             "MANAGEMENT ID= " * first(rpad(s.plot.mgmt_id, 4), 4))

# rdpr.f:113-139 — '(2(/1X,I5))' (an id-less empty record, then two blank lines) and FORMATs 1100-1155 / 1250-1255
function _rd_pr_head!(rd::RootDiseaseState, s::StandState, lm::Bool)
    L = rd.pr_lines
    push!(L, "", "", "", _rd_stars130(), _rd_genprt(" "^50 * "WESTERN ROOT DISEASE MODEL"), _rd_stars130(),
          _rd_standid_line(s),
          _rd_genprt(" "^25 * "SUMMARY STATISTICS FOR ROOT DISEASE AREAS (PER ACRE BASED ON DISEASED AREA ONLY)"),
          _rd_genprt("-"^130),
          _rd_genprt(" "^16 * "DISEASE STATISTICS" * " "^9 * "DEAD TREE CHARACTERISTICS" * " "^8 * "LIVE TREE CHARACTERISTICS"),
          _rd_genprt(" "^42 * "STUMPS" * " "^6 * "LOSSES FROM DISEASE"),
          _rd_genprt(" "^11 * "-"^26 * " "^3 * "-"^12 * " "^2 * "-"^19 * " " * "-"^35),
          _rd_genprt(" "^40 * "   " * " "^31 * "UNINF" * " "^4 * "INFECTED" * " "^9 * "OVERALL"),
          _rd_genprt(" "^55 * "NO OF" * " "^3 * "VOLUME"),
          _rd_genprt(" "^17 * "NO" * " "^3 * "DISEASE" * " "^2 * "SPREAD" * " "^10 * "BA/" * " "^4 * "TREES" * " "^3 *
                     "LOSSES" * " "^5 * "NO OF" * " "^3 * "NO OF" * " "^4 * "AVE" * " "^3 * "MERCH" * " "^4 * "BA/" * " "^3 *
                     "NEWLY INFECTED"))
    if lm
        push!(L, _rd_genprt(" "^17 * "OF" * " "^4 * "AREA" * " "^5 * "RATE" * " "^3 * "TOTAL" * " "^3 * "HA  " * " "^4 *
                            "KILLED" * " "^2 * "CU M " * " "^6 * "TREES" * " "^3 * "TREES" * " "^2 * "%ROOTS" * " "^2 *
                            "CU M " * " "^2 * " HA " * " "^5 * "PROPORTION"),
                 _rd_genprt("YEAR" * " "^3 * "AGE" * " TYPE" * " CENTS" * " "^2 * " HA  " * " "^3 * " M/YR" * " "^3 *
                            " /HA " * " "^2 * "SQ M" * " "^4 * " /HA " * " "^3 * " /HA " * " "^3 * (" "^3 * " /HA ")^2 *
                            " INFECTED" * "  /HA " * " "^3 * "SQ M" * " INSIDE" * " "^2 * "EXPAND" * " "^2 * "TOTAL"))
    else
        push!(L, _rd_genprt(" "^17 * "OF" * " "^4 * "AREA" * " "^5 * "RATE" * " "^3 * "TOTAL" * " "^3 * "ACRE" * " "^4 *
                            "KILLED" * " "^2 * "CU FT" * " "^6 * "TREES" * " "^3 * "TREES" * " "^2 * "%ROOTS" * " "^2 *
                            "CU FT" * " "^2 * "ACRE" * " "^5 * "PROPORTION"),
                 _rd_genprt("YEAR" * " "^3 * "AGE" * " TYPE" * " CENTS" * " "^2 * "ACRES" * " "^3 * "FT/YR" * " "^3 *
                            "/ACRE" * " "^2 * "SQFT" * " "^4 * "/ACRE" * " "^3 * "/ACRE" * " "^3 * (" "^3 * "/ACRE")^2 *
                            " INFECTED" * " /ACRE" * " "^3 * "SQFT" * " INSIDE" * " "^2 * "EXPAND" * " "^2 * "TOTAL"))
    end
    push!(L, _rd_genprt("-"^130))
    return nothing
end

# rd/rddout.f (RRDOUT) — the detail table's general-report records for disease type `idi`: at ISTEP ≤ 1 for MINRR the
# GETID(IDRDOUT(2)) + head (FORMATs 1100-1145 / 1230-1240), then FORMAT 2105 (year, type, area) for MINRR or 2106 for the
# next type, then a 130-dash line and nothing else when PAREA = 0, else one FORMAT 2110 row per host species with records
# (the same values as DBSRD2, _rd_det_rows). The closing 2121/2120 WRITEs carry no id (IR = 0): GENPRT never prints them.
function _rd_dout_text!(rd::RootDiseaseState, s::StandState, idi::Int, yr::Integer)
    s.trees.n == 0 && return                                 # rddout.f:180 IF (ITRN .EQ. 0) RETURN
    lm = _rd_lmtric(s)
    minrr = Int(rd.minrr)
    if !(Int(rd.istep) > 1 || idi != minrr)                  # rddout.f:205-226
        (push!(rd.genrpt, :det); gen_id!(s, :det))
        push!(rd.det_lines, "", "", "", _rd_stars130(), _rd_genprt(" "^50 * "WESTERN ROOT DISEASE MODEL"), _rd_stars130(),
              _rd_standid_line(s),
              _rd_genprt(" "^32 * "DETAILED OUTPUT OF STAND ATTRIBUTES INSIDE ROOT DISEASE PATCHES"),
              _rd_genprt("-"^130),
              _rd_genprt(" "^7 * "ROOT" * " "^18 * "KILLED TREES" * " "^33 * "ALIVE TREES"),
              lm ? _rd_genprt(" "^6 * "DISEASE" * " "^3 * (" "^6 * " %TILE POINTS BY DBH (CM)       TOTAL")^2 * "       TOTAL") :
                   _rd_genprt(" "^6 * "DISEASE" * " "^3 * (" "^6 * "%TILE POINTS BY DBH (INCHES)    TOTAL")^2 * "       TOTAL"),
              _rd_genprt(" "^5 * "-"^9 * " "^8 * "-"^28 * "    KILLED" * " "^5 * "-"^28 * "   UNINFECTED  INFECTED" * " "^4 *
                         "% ROOTS"),
              lm ? _rd_genprt("YEAR TYPE AREA  SP" * (" "^5 * "10   30   50   70" * "   90  100   TREES/HA ")^2 * "  TREES/HA  " *
                              " "^2 * "INFECTED") :
                   _rd_genprt("YEAR TYPE AREA  SP" * (" "^5 * "10   30   50   70" * "   90  100  TREES/ACRE")^2 * " TREES/ACRE" *
                              " "^2 * "INFECTED"),
              _rd_genprt("---- ---------  --" * (" "^3 * " ----"^6 * " ----------")^2 * " ----------"^2))
    end
    :det in rd.genrpt || return                              # IDRDOUT(2) = 0: GENPRT never prints these records
    L = rd.det_lines
    parea = rd.parea[idi]
    ty = 1 <= idi <= 4 ? _RD_TYPE_CHAR[idi] : "A"
    a = lm ? parea * _RD_ACRtoHA : parea
    push!(L, _rd_genprt(idi == minrr ? _rdI(yr, 4) * "  " * ty * _rdF(a, 7, 1) :     # FORMAT 2105 / 2106
                                       " "^6 * ty * _rdF(a, 7, 1)))
    parea == 0f0 && (push!(L, _rd_genprt("-"^130)); return)                   # rddout.f:233-236 FORMAT 2120
    codes = s.coef.code_alpha
    for r in _rd_det_rows(rd, s, idi)                        # FORMAT 2110
        jsp = first(rpad(codes[r.species], 2), 2)
        line = " "^16 * jsp * "   "
        for v in r.Mort_pct; line *= _rdF(v, 5, 1); end
        line *= "  " * _rdF(r.Mort_TPA, 6, 1) * "   " * "   "
        for v in r.Live_pct; line *= _rdF(v, 5, 1); end
        line *= "  " * _rdF(r.UnInf_TPA, 6, 1) * "   " * "  " * _rdF(r.Inf_TPA, 6, 1) * _rdF(r.Pct_Roots_Inf, 10, 2)
        push!(L, _rd_genprt(line))
    end
    return nothing
end

# rd/rdsout.f (SMCOUT) — RDCNTL's `IF (IRSPTY .GE. 1) CALL RDSOUT` (rdcntl.f:201), after the DO 75 spread loop: the
# Monte-Carlo spread-rate table, written straight to unit IMCOUT (not the general report). At ISTEP 2 the head; per type
# with PAREA > 0 a FORMAT 2099 row dated IY(ISTEP)−1 (NMONT, the mean and s.d. of MCRATE, the stand's FFPROB density of the
# type's hosts, MCRATE(1:10)), the per-simulation tree counts and QMDs (labelled once per head, FIRSTL), and from ISTEP 2 on
# a ' ' separator.
function rd_sout!(rd::RootDiseaseState, s::StandState)
    (rd.iroot == 0 || rd.imcout <= 0) && return              # rdsout.f:62-63
    d = rd.driver::RDDriver; t = s.trees; lm = _rd_lmtric(s)
    L = rd.smc_lines; istep = Int(rd.istep)
    if istep == 2                                            # rdsout.f:67-85
        push!(L, "* "^53, " "^43 * "WESTERN ROOT DISEASE MODEL", "* "^53,
              " "^33 * "STAND ID= " * first(rpad(s.plot.stand_id, 26), 26) * " "^5 * "MANAGEMENT ID= " *
              first(rpad(s.plot.mgmt_id, 4), 4),
              " "^35 * "SPREAD RATE MONTE CARLO SIMULATION RESULTS", "-"^106,
              "YEAR  TYPE  NUM  AVG   SD   DENS    " * join("    #" * _rdI(n, 2) for n in 1:10), "-"^106)
        rd.smc_firstl = true
    end
    jyr = cycle_year_at(s.control, istep - 1) - 1            # IY(ISTEP) − 1
    nmont = Int(rd.nmont)
    for irrsp in Int(rd.minrr):Int(rd.maxrr)
        rd.parea[irrsp] <= 0f0 && continue
        sumx = 0f0
        for ij in 1:nmont; sumx += rd.mc_rate[irrsp, ij]; end
        avg = sumx / Float32(nmont)
        sfprob = 0f0
        for i in 1:t.n                                        # DO 130 I = 1,ITRN (record order)
            idi = irrsp < 3 ? Int(rd.idityp[Int(rd.irtspc[Int(t.species[i])])]) : irrsp
            idi == irrsp && (sfprob += d.ffprob[i, 1])
        end
        ty = 1 <= irrsp <= 4 ? _RD_TYPE_CHAR[irrsp] : "A"
        ft = lm ? _RD_FTtoM : 1f0
        line = _rdI(jyr, 4) * "    " * ty * "   " * _rdI(nmont, 2) * "  " * _rdF(lm ? avg * ft : avg, 4, 2) * "  " *
               _rdF(lm ? rd.sdrate[irrsp] * ft : rd.sdrate[irrsp], 4, 2) * "  " * _rdF(lm ? sfprob / _RD_ACRtoHA : sfprob, 6, 2) *
               "  " * join("   " * _rdF(lm ? rd.mc_rate[irrsp, j] * ft : rd.mc_rate[irrsp, j], 4, 2) for j in 1:10)
        push!(L, line)
        q(j) = lm ? rd.sprqmd[irrsp, j] * 2.54f0 : rd.sprqmd[irrsp, j]
        # FORMAT 2210/2199 10(3X,I2,2X): the trailing 2X of the last item is never written (gfortran emits X only before
        # further output), so the record ends at the tenth count
        cnt = chop(join("   " * _rdI(rd.mc_tree[irrsp, j], 2) * "  " for j in 1:10); tail = 2)
        if rd.smc_firstl
            push!(L, "   NUM TREES IN MC SIM." * " "^13 * cnt,
                     "   QMD OF TREES IN SIM." * " "^13 * join("   " * _rdF(q(j), 4, 1) for j in 1:10))
            rd.smc_firstl = false
        else
            push!(L, " "^36 * cnt,
                     " "^36 * join("   " * _rdF(q(j), 4, 1) for j in 1:10))
        end
        istep != 1 && push!(L, " ")
    end
    return nothing
end

function rd_sum_report(rd::RootDiseaseState, s::StandState, year::Integer, iage::Integer, idi::Int = Int(rd.minrr))
    d = rd.driver::RDDriver; t = s.trees; n = t.n
    # rdpr.f DIVIDES every term by (PAREA(IRRSP)+1.0E-9) — not a multiply by its reciprocal (rounds differently)
    parea = rd.parea[idi]; pden = parea + 1.0f-9
    # stumps (PROBDA/DBHDA over 2 pools × 5 size × up-to-41 age slots)
    tstmps = 0.0f0; bastpa = 0.0f0
    istep = max(1, Int(rd.istep))
    @inbounds for m in 1:istep, k in 1:5, l in 1:2
        p = d.probda[idi, l, k, m]
        tstmps += p / pden
        dd = d.dbhda[idi, l, k, m]
        bastpa += p * (3.141593f0 * (dd / 24.0f0)^2) / pden
    end
    # live tree list restricted to the disease area AND the active-disease-type host
    # species. rdpr.f DO-800 (rdpr.f:186-216) walks by species (ISCT) and SKIPS any species
    # whose disease type IDITYP(IRTSPC(KSP)) ≠ IRRSP when IRRSP<3 (rdpr.f:187-188) — so the
    # per-record TUN/TIN/TDIE/BAPA/CFVPA sums span ONLY the active-type hosts, NOT every record.
    # RDSETP loads PROBIU/PROBIT onto every host record via IDI=MAXRR (the IDITYP remap at
    # rdsetp.f:249 is disabled), so a non-active-type host (e.g. a Douglas-fir seedling cohort in
    # a P-type-Annosus stand) carries a large PROBIU that RDSETP set but RDPR must EXCLUDE. Without
    # this filter jl over-reported UnInf_TPA by the whole off-type population (flagship 24505254010900:
    # jl 3187 vs live oracle 535 — measured via an instrumented rdpr.o). The INFECTION kernel already
    # walks the filtered host set (_rd_host_order skips IDI≠MAXRR), so this only aligns the DBS report.
    tun = 0.0f0; tin = 0.0f0; tdie = 0.0f0; tdvol = 0.0f0; bapa = 0.0f0; cfvpa = 0.0f0
    irt = rd.irtspc
    # rdpr.f DO 800/750 walks species 1..MAXSP and, within each, IND1(ISCT(KSP,1):ISCT(KSP,2)) — the species-major
    # IND1 order, not record order (Float32 sums: MEASURED FVSem_g16 196378260020004 rootdis 2012 UnInf_TPA live
    # 310.47278, record-order 310.47272).
    @inbounds for i in _ind1_order(s)
        ksp = Int(t.species[i]); ksp == 0 && continue
        idi_rec = idi < 3 ? Int(rd.idityp[Int(irt[ksp])]) : idi      # rdpr.f:186-187 tests IRRSP, not MAXRR (RRTYPE 1 with 3 or 4)
        (idi_rec <= 0 || idi_rec != idi) && continue         # rdpr.f:188 IDI≠IRRSP ⇒ skip
        tclas = d.probiu[i] + d.probit[i]
        tun   += d.probiu[i] / pden
        tin   += d.probit[i] / pden
        tdie  += d.rdkill[i] / pden
        # CFV as RDPR sees it: GRADD converts CFV to per-acre (CFV·PROB) for the percentile tables
        # and divides back only IF PROB>0 (gradd.f DO 160/170) ⇒ a record left with PROB=0 reads CFV=0.
        p_i   = t.tpa[i]
        cfv_i = p_i > 0.0f0 ? (t.cuft_vol[i] * p_i) / p_i : 0.0f0
        tdvol += d.rdkill[i] * cfv_i / pden
        bapa  += tclas * (3.14159f0 * (t.dbh[i] / 24.0f0)^2) / pden
        # rdpr.f:213 TCLAS·WK1(I): WK1 = the start-of-cycle DG (dgdriv.f) in the US builds, whose vols.f:198 `WK1(I)=VM` is
        # commented out; BC's canada/bc/vols.f:167/221 still loads WK1 with the defect-corrected merch cubic, and VOLS runs
        # after DGDRIV (fvs.f:211 at inventory, GRADD each cycle) ⇒ BC's RDPR sums the merch volume (MEASURED FVSbc_dbfix
        # YSM029-250 rootdis 2018 Live_Merch_CuM 10.595 live, 0 with the DG snapshot).
        wk1 = s.variant isa BritishColumbia ? t.merch_cuft_vol[i] :
              isempty(rd.wk1) ? t.wk1[i] :              # the inventory RDPR (fvs.f:357): the previous stand's WK1
              (i <= length(rd.wk1) ? rd.wk1[i] : 0.0f0)
        cfvpa += tclas * wk1 / pden
    end
    rrrate = idi <= length(d.rrrate) ? d.rrrate[idi] : 0.0f0
    ncent  = idi <= length(rd.ncents) ? Int(rd.ncents[idi]) : 0
    rdtype = 1 <= idi <= 4 ? _RD_TYPE_CHAR[idi] : "A"
    # DBSRD1 units: rdpr.f emits the METRIC form (·ACRtoHA etc.) only under LMTRIC (BC/ON,
    # rdinit.f:728 VARACD BC/ON), else the RAW imperial values.
    m = (s.variant isa BritishColumbia) || (s.variant isa Ontario)
    conv(x, f) = m ? x * f : x
    div_(x, f) = m ? x / f : x
    prinf_idi = 1 <= idi <= length(rd.prinf) ? rd.prinf[idi] : 0f0   # PRINF(IRRSP) as RDSETP/RDCNTL left it
    # New-infection proportions (rdpr.f:220-227): CORE = corridor (inside-patch) new-inf fraction,
    # EXPAND = area-expansion new-inf fraction, TOTINF = combined. Zeroed after the report (rdpr.f:316-319).
    cor1 = rd.corinf[idi, 1]; cor2 = rd.corinf[idi, 2]
    exp1 = rd.expinf[idi, 1]; exp2 = rd.expinf[idi, 2]
    core   = cor2 > 0.0f0 ? cor1 / cor2 : 0.0f0
    expand = exp2 > 0.0f0 ? exp1 / exp2 : 0.0f0
    tot    = exp2 + cor2
    totinf = tot > 0.0f0 ? (exp1 + cor1) / tot : 0.0f0
    rd.corinf[idi, 1] = 0.0f0; rd.corinf[idi, 2] = 0.0f0     # rdpr.f:316-319 reset for next interval
    rd.expinf[idi, 1] = 0.0f0; rd.expinf[idi, 2] = 0.0f0
    return (Year = Int(year), Age = Int(iage), RD_Type = rdtype, Num_Centers = ncent,
            RD_Area = conv(parea, _RD_ACRtoHA), Spread = conv(rrrate, _RD_FTtoM),
            Stumps = div_(tstmps, _RD_ACRtoHA), Stumps_BA = conv(bastpa, _RD_FT2pACRtoM2pHA),
            Mort_TPA = div_(tdie, _RD_ACRtoHA), Mort_CuFt = conv(tdvol, _RD_FT3pACRtoM3pHA),
            UnInf_TPA = div_(tun, _RD_ACRtoHA), Inf_TPA = div_(tin, _RD_ACRtoHA),
            Ave_Pct_Root_Inf = 100.0f0 * prinf_idi,          # TPRINF = PRINF(IRRSP)·100 (rdpr.f:241)
            Live_Merch_CuFt = conv(cfvpa, _RD_FT3pACRtoM3pHA), Live_BA = conv(bapa, _RD_FT2pACRtoM2pHA),
            New_Inf_Prp_Ins = core, New_Inf_Prp_Exp = expand, New_Inf_Prp_Tot = totinf)
end

# rd_prinf (rd/rdcntl.f DO-800) — weighted-average proportion of infected roots.
#   PRINF(KSP+ITOTRR) = Σ_{i∈KSP,IT,IP: PROPI>0} PROBI·PROPI / (Σ_{i∈KSP,IT,IP} PROBI + 1e-6)
#   PRINF(IDI)        = Σ over ALL host species of the same disease type, divided ONCE.
# The numerator gates on PROPI>0; the denominator (PRPTOT) sums every PROBI. For Armillaria
# (IRRSP≥3, KT) IDI=IRRSP for all host species (no IDITYP remap), so the IDI accumulation
# spans every infected record. Non-host records carry PROBI=0 ⇒ contribute nothing. Returns
# (PRINF(IDI), per-variant-species PRINF vector) — shared by FVS_RD_Sum (stand total) and
# FVS_RD_Det (per species). Read from the live 3-D PROBI/PROPI at the report collection point.
function rd_prinf(rd::RootDiseaseState, s::StandState)
    d = rd.driver::RDDriver; t = s.trees; n = t.n
    istep = max(1, Int(rd.istep))
    nsp = length(s.coef.code_alpha)
    num_sp = zeros(Float32, nsp); den_sp = zeros(Float32, nsp)
    num_idi = 0.0f0; den_idi = 0.0f0
    @inbounds for i in 1:n
        sp = Int(t.species[i])
        (1 <= sp <= nsp) || continue
        for it in 1:istep, ip in 1:2
            pb = d.probi[i, it, ip]
            pp = d.propi[i, it, ip]
            if pp > 0.0f0
                num_sp[sp] += pb * pp
                num_idi    += pb * pp
            end
            den_sp[sp] += pb
            den_idi    += pb
        end
    end
    prinf_sp = num_sp ./ (den_sp .+ 1.0f-6)
    prinf_idi = num_idi / (den_idi + 1.0f-6)
    return prinf_idi, prinf_sp
end

"""
    rd_prinf_store!(rd, s, probi, propi, nit, nip)

PRINF as RDCNTL DO 800 (rdcntl.f:487-526, after RDMORT) or RDSETP DO 2400 (rdsetp.f:488-535, `nit=nip=1`) forms it:
species 1..MAXSP in IND1 order, IDI = IDITYP(IRTSPC(KSP)) when MAXRR<3 (MAXRR otherwise) and a non-host (IDI≤0) skipped,
PRINF(KSP+ITOTRR) = ΣPROBI·PROPI (PROPI>0) / (ΣPROBI+1E-6) per species, PRINF(IDI) summed over its host species and divided
once. Stored in `rd.prinf`/`rd.prinf_sp`; the reports read the stored value (RDPR TPRINF = PRINF(IRRSP)·100), not one
recomputed on the end-of-cycle PROBI/PROPI after RDEND/RDGROW.
"""
function rd_prinf_store!(rd::RootDiseaseState, s::StandState, probi, propi, nit::Int, nip::Int)
    t = s.trees
    nsp = length(s.coef.code_alpha)
    maxrr = Int(rd.maxrr); minrr = Int(rd.minrr)
    num = zeros(Float32, RD_ITOTRR); den = zeros(Float32, RD_ITOTRR)
    psp = zeros(Float32, nsp)
    ord = _ind1_order(s)
    k = 1; nord = length(ord)
    @inbounds while k <= nord
        ksp = Int(t.species[ord[k]]); kend = k
        while kend < nord && Int(t.species[ord[kend + 1]]) == ksp; kend += 1; end
        idi = maxrr < 3 ? Int(rd.idityp[Int(rd.irtspc[ksp])]) : maxrr
        if idi > 0
            ns = 0f0; ds = 0f0
            for kk in k:kend
                i = Int(ord[kk])
                i <= size(probi, 1) || continue
                for it in 1:nit, ip in 1:nip
                    pb = probi[i, it, ip]; pp = propi[i, it, ip]
                    if pp > 0f0
                        ns = ns + pb * pp; num[idi] = num[idi] + pb * pp
                    end
                    ds = ds + pb; den[idi] = den[idi] + pb
                end
            end
            1 <= ksp <= nsp && (psp[ksp] = ns / (ds + 1f-6))
        end
        k = kend + 1
    end
    for idi in minrr:maxrr
        rd.prinf[idi] = num[idi] / (den[idi] + 1f-6)
    end
    rd.prinf_sp = psp
    return rd
end

# -----------------------------------------------------------------------------
# FVS_RD_Det (dbs/dbsrd.f DBSRD2, via rd/rddout.f) — per-species detail of the
# stand attributes inside root-disease patches: the DBH at the 10/30/50/70/90/100
# percentile points of the killed-tree and live(in-patch)-tree distributions, plus
# the per-species mortality / uninfected / infected TPA and mean %-roots-infected.
# The percentile pipeline is a faithful port of RDPSRT (descending-DBH sort) →
# PCTILE (cumulative-from-smallest percentile) → RDDST (binary search for the point
# DBH). Because tied trees share a DBH, the sort tie-order does not affect the
# emitted (discrete) DBH values, so a stable descending sort reproduces RDDST.
# -----------------------------------------------------------------------------

# PCTILE (base/pctile.f): percentile of each record within the weighted distribution.
# `ord` indexes the records in DESCENDING order of the sort key (ord[1] = largest DBH);
# `wt` is the per-record weight (density). Returns PERCNT indexed by record: the largest
# tree → 100, each smaller tree → 100·(cumulative weight from the smallest up to it)/total.
function _rd_pctile(ord::Vector{Int}, wt::AbstractVector{Float32})
    N = length(ord)
    percnt = zeros(Float32, N)
    N == 0 && return percnt
    if N == 1
        percnt[ord[1]] = 100.0f0
        return percnt
    end
    percnt[ord[N]] = wt[ord[N]]
    @inbounds for I in 1:(N - 1)
        J = N - I
        percnt[ord[J]] = percnt[ord[J + 1]] + wt[ord[J]]
    end
    tot = percnt[ord[1]]
    percnt[ord[1]] = tot / 100.0f0
    tot <= 0.0f0 && return percnt
    pctin1 = percnt[ord[1]]
    @inbounds for I in 2:N
        percnt[ord[I]] /= pctin1
    end
    percnt[ord[1]] = 100.0f0
    return percnt
end

# RDDST (rd/rddst.f): DBH at the 10/30/50/70/90 percentile points (RATTR[1:5], via a
# binary search over the descending-percentile array) + the largest tree's DBH (RATTR[6]).
function _rd_dst(ord::Vector{Int}, percnt::Vector{Float32}, dbh::AbstractVector{Float32})
    rattr = zeros(Float32, 6)
    N = length(ord)
    N == 0 && return rattr
    N1 = N + 1
    itop = 1
    pctage = 90.0f0
    @inbounds for I in 1:5
        J = 6 - I
        if itop != N
            ibot = N1
            while true
                iptr = (ibot + itop) ÷ 2
                midptr = ord[iptr]
                if percnt[midptr] < pctage
                    ibot = iptr
                else
                    itop = iptr
                end
                (itop + 1 < ibot) || break
            end
        end
        rattr[J] = dbh[ord[itop]]
        pctage -= 20.0f0
    end
    rattr[6] = dbh[ord[1]]
    return rattr
end

# Percentile-DBH vector for one attribute: compact (dbh,wt) → descending sort → PCTILE → RDDST.
function _rd_pctile_dbh(dbh::Vector{Float32}, wt::Vector{Float32})
    isempty(dbh) && return zeros(Float32, 6)
    ord = collect(1:length(dbh)); rdpsrt!(length(dbh), dbh, ord, false)   # its order of equal DBHs decides how PCTILE's sums round
    percnt = _rd_pctile(ord, wt)
    return _rd_dst(ord, percnt, dbh)
end

# rd_det_report (rd/rddout.f) — one NamedTuple per variant species with a tree record in
# the patch. Reads the same per-record driver state (probit/probiu/rdkill) + tree DBH as
# rd_sum_report, grouped by species. Values are the DBSRD2 units the build emits: raw
# imperial for KT, or (BC/ON) DBH·INTOCM, X·/ACRtoHA, area·ACRtoHA under LMTRIC.
function rd_det_report(rd::RootDiseaseState, s::StandState, year::Integer)
    # rdpr.f:91 DO 5000 IRRSP=MINRR,MAXRR … :107 CALL RDDOUT — one block of rows per disease type, in IRRSP order
    # (MEASURED FVSie_up RRTYPE 1 2: P rows then S rows each report year).
    rows = Any[]
    for idi in Int(rd.minrr):Int(rd.maxrr)
        append!(rows, _rd_det_rows(rd, s, idi))
    end
    return rows
end

function _rd_det_rows(rd::RootDiseaseState, s::StandState, idi::Int)
    d = rd.driver::RDDriver; t = s.trees; n = t.n
    parea = rd.parea[idi]; pdiv = parea + 1.0f-9
    rdtype = 1 <= idi <= 4 ? _RD_TYPE_CHAR[idi] : "A"
    prinf_sp = length(rd.prinf_sp) >= length(s.coef.code_alpha) ? rd.prinf_sp : rd_prinf(rd, s)[2]
    nsp = length(s.coef.code_alpha)
    metric = (s.variant isa BritishColumbia) || (s.variant isa Ontario)
    intocm = 2.54f0
    istep = max(1, Int(rd.istep))
    rows = Any[]
    parea == 0.0f0 && return rows                  # rddout.f:102-105 PAREA(IRRSP) = 0 ⇒ "no disease area", RETURN (no DBSRD2)
    # ISCT(KSP,1:2): each species' contiguous range of IND1 (species-sorted record order)
    ord = _ind1_order(s)
    first = zeros(Int, nsp); last = zeros(Int, nsp)
    @inbounds for k in eachindex(ord)
        sp = Int(t.species[ord[k]]); (1 <= sp <= nsp) || continue
        first[sp] == 0 && (first[sp] = k); last[sp] = k
    end
    for sp in 1:nsp
        # rddout.f:246-249: IDI = IRRSP, remapped to the species' annosus type IDITYP(IRTSPC(KSP)) when IRRSP < 3 — a species
        # with no records (ISCT(KSP,1) = 0) or not a host of this disease type is skipped (MEASURED FVSie_up RRTYPE 1: only the
        # P-type hosts LP/PP get rows; GF/RC/DF/... none).
        first[sp] == 0 && continue
        (idi < 3 && Int(rd.idityp[Int(rd.irtspc[sp])]) != idi) && continue
        oprobi = 0.0f0; oprobu = 0.0f0; orrkil = 0.0f0
        dkl = Float32[]; wkl = Float32[]      # killed: dbh, density
        dlv = Float32[]; wlv = Float32[]      # live-in-patch: dbh, density
        @inbounds for k in first[sp]:last[sp]  # DO 750 J=I1,I2; I=IND1(J)
            i = Int(ord[k])
            tmpi = 0.0f0
            for l in 1:istep                   # DO 760: TMPI = Σ PROBI(I,L,1) + PROBI(I,L,2)
                tmpi += d.probi[i, l, 1]
                tmpi += d.probi[i, l, 2]
            end
            tmpi > 0.0f0 && (oprobi += tmpi)
            if d.probiu[i] > 0.0f0
                oprobu += d.probiu[i]
                push!(dlv, t.dbh[i]); push!(wlv, (d.probiu[i] + tmpi) / pdiv)
            end
            if d.rdkill[i] > 0.0f0
                orrkil += d.rdkill[i]
                push!(dkl, t.dbh[i]); push!(wkl, d.rdkill[i] / pdiv)
            end
        end
        mort_pct = _rd_pctile_dbh(dkl, wkl)    # ONDTRE/ONLTRE: zero for N = 0 (rddout.f DO 790 zeroes them after each species)
        live_pct = _rd_pctile_dbh(dlv, wlv)
        x1 = orrkil / pdiv; x2 = oprobu / pdiv; x3 = oprobi / pdiv
        x4 = 100.0f0 * prinf_sp[sp]
        if metric
            mort_pct = mort_pct .* intocm
            live_pct = live_pct .* intocm
            x1 /= _RD_ACRtoHA; x2 /= _RD_ACRtoHA; x3 /= _RD_ACRtoHA
        end
        area = metric ? parea * _RD_ACRtoHA : parea
        push!(rows, (species = sp, RD_Type = rdtype, RD_Area = area,
                     Mort_pct = mort_pct, Mort_TPA = x1,
                     Live_pct = live_pct, UnInf_TPA = x2, Inf_TPA = x3,
                     Pct_Roots_Inf = x4))
    end
    return rows
end

# -----------------------------------------------------------------------------
# RD random-number generator (rd/rdrani.f, rd/rdrann.f) — the WRD model's OWN
# Park–Miller minimal-standard stream (16807, mod 2^31−1), SEPARATE from the base
# `rann` stream. Ported faithfully (never FFI). Validated bit-exact against the
# live relinked FVSkt oracle: 2000 draws, 0 mismatches on both the integer state
# S1 and the Float32 return value.
# -----------------------------------------------------------------------------

"""
    rd_rani!(rd, sseed)

Port of rd/rdrani.f: seed the RD generator. `ISEED = INT(SSEED)`, forced odd,
`SS = S0 = FLOAT(ISEED)`.
"""
function rd_rani!(rd::RootDiseaseState, sseed::Real)
    iseed = trunc(Int, sseed)
    iseed % 2 == 0 && (iseed += 1)          # rdrani: force odd
    rd.rd_ss = Float64(iseed)
    rd.rd_s0 = rd.rd_ss
    rd.rd_s1 = 0.0
    return rd
end

"""
    rd_rann!(rd) -> Float32

Port of rd/rdrann.f: one uniform draw. `S1 = DMOD(16807·S0, 2147483647)` in double
precision; returns `REAL(S1 / 2147483648)` (Float32); advances `S0 = S1`.
"""
function rd_rann!(rd::RootDiseaseState)
    rd.rd_s1 = rem(16807.0 * rd.rd_s0, 2147483647.0)     # DMOD (double precision)
    val = Float32(rd.rd_s1 / 2147483648.0)               # REAL(...) — Float32
    rd.rd_s0 = rd.rd_s1
    return val
end

"""
    rd_ranp!(rd, prop) -> Float32

Port of rd/rdranp.f: a random proportion drawn from a truncated binomial CDF with
mean `prop`, using the RD stream. All arithmetic in Float32 (matches the 2014 REAL
CDF). `OLDPRP`/`CDF` memoization is carried in `rd`; the RESULT is a pure function of
`(PROPIN, INTNUM, RANNUM)`, so a rebuild produces identical values. Validated
bit-exact against the live FVSkt oracle: 297 calls, 0 mismatches.
"""
function rd_ranp!(rd::RootDiseaseState, prop::Real)
    # PROP ≤ 0 (INFKILL 0 ⇒ RDSETP TPROP = 0): rdranp.f's NINT(5/PROPIN) divides by zero (SIGFPE, FVS bug — docs/
    # FVS_SOURCE_BUGS.md). The patched oracle returns the PROP → 0+ limit, 0.7/INTNUM with INTNUM = 100, after the same
    # RDRANN draw(s) (docs/patches/livecrash_rd_pkills0.patch).
    if Float32(prop) <= 0.0f0
        while rd_rann!(rd) == 0.0f0; end
        return 0.7f0 * (1.0f0 / 100.0f0)
    end
    intnum, lrev = _rd_ranp_setup!(rd, prop)             # adjusts PROPIN + builds CDF
    rannum = rd_rann!(rd)                                 # rdranp.f label 300: RANNUM>0
    while rannum == 0.0f0
        rannum = rd_rann!(rd)
    end
    return _rd_ranp_walk(rd.rd_cdf, intnum, lrev, rannum)
end

# rdranp.f labels 100–200: adjust PROPIN and (re)build the truncated-binomial CDF into
# rd.rd_cdf, memoized on OLDPRP. Returns (INTNUM, LREV).
function _rd_ranp_setup!(rd::RootDiseaseState, prop::Real)
    propin = Float32(prop)
    intnum = round(Int, 5.0f0 / propin, RoundNearestTiesAway)   # NINT(5/PROPIN) (ties away from zero)
    intnum > 100 && (intnum = 100)
    intnum < 10  && (intnum = 10)

    L = 0                                                # rdranp.f label 100
    while true
        exprop = propin / (1.0f0 - fpowi(1.0f0 - propin, intnum))   # REAL**INTEGER ⇒ __powisf2
        if abs(propin - exprop) > (1.0f0 / Float32(intnum)) && L < 10
            propin = propin - (0.5f0 * (propin - exprop))
            L += 1
        else
            break
        end
    end

    lrev = false
    if propin > 0.5f0                                    # use lower half, reverse later
        propin = 1.0f0 - propin
        lrev = true
    end

    if propin != rd.rd_oldprp                            # rebuild only when changed
        rd.rd_oldprp = propin
        length(rd.rd_cdf) < intnum + 1 && (rd.rd_cdf = zeros(Float32, max(intnum + 1, 1001)))
        cdf = rd.rd_cdf
        pdf = fpowi(1.0f0 - propin, intnum)
        cdf[1] = pdf
        @inbounds for k in 1:intnum
            pdf = pdf > 1.0f-15 ?
                pdf * (propin / (1.0f0 - propin) * Float32(intnum - k + 1)) / Float32(k) :
                0.0f0
            cdf[k+1] = cdf[k] + (pdf / (1.0f0 - cdf[1]))
        end
    end
    return intnum, lrev
end

# rdranp.f label 400: walk the CDF with a given draw. Pure (used by rd_ranp! and tests).
function _rd_ranp_walk(cdf::Vector{Float32}, intnum::Int, lrev::Bool, rannum::Float32)
    res = 0.7f0 * (1.0f0 / Float32(intnum))
    k = 1
    @inbounds while rannum >= cdf[k+1] && k <= intnum
        res = Float32(k + 1) / Float32(intnum)
        k += 1
    end
    lrev && (res = 1.0f0 - res)
    return res
end

# Test/validation entry: RDRANP evaluated for a supplied RANNUM (no stream draw), with a
# fresh CDF rebuild. Pure function of (prop, rannum) — matches the live oracle bit-exact.
function rd_ranp_from(rd::RootDiseaseState, prop::Real, rannum::Real)
    intnum, lrev = _rd_ranp_setup!(rd, prop)
    return _rd_ranp_walk(rd.rd_cdf, intnum, lrev, Float32(rannum))
end

# -----------------------------------------------------------------------------
# RD disease-center placement (rd/rdcloc.f) + patch-area grid sampling (rd/rdarea.f).
# rdcloc lays NCENTS non-overlapping circles at random (RD-stream) locations; rdarea
# grids them on a 75×75 mesh and, during LSTART, grows the radii to match the target
# input area. Validated bit-exact vs the live FVSkt oracle (dominant-signal keyfile,
# S-annosus, 20 centers): all 20 PCENTS (x,y,radius) and PAREA/OOAREA at LSTART.
# -----------------------------------------------------------------------------

"""
    rd_cloc!(rd)

Port of rd/rdcloc.f: place `NCENTS[IRRSP]` disease centers. LONECT==1 ⇒ a single stand-
covering center (deterministic). Otherwise each center gets radius
`sqrt(PAREA/(3.14159·NCENTS))·208.7` and a random (x,y) = `RDRANN·DIMEN`, rejected (≤20
tries) if it overlaps a prior center's x- or y-extent. Advances the RD stream.
"""
function rd_cloc!(rd::RootDiseaseState)
    irrsp = Int(rd.irrsp)
    nc    = Int(rd.ncents[irrsp])
    dimen = sqrt(rd.sarea) * 208.7f0
    rd.dimen = dimen
    P = rd.pcents
    if rd.lonect[irrsp] == 1
        P[irrsp,1,3] = dimen
        P[irrsp,1,1] = 0.5f0 * dimen
        P[irrsp,1,2] = 0.5f0 * dimen
        return rd
    end
    ax1 = zeros(Float32, nc); ax2 = zeros(Float32, nc)
    ay1 = zeros(Float32, nc); ay2 = zeros(Float32, nc)
    r0  = sqrt(rd.parea[irrsp] / (3.14159f0 * nc)) * 208.7f0
    ii = 1
    @inbounds while ii <= nc
        P[irrsp,ii,3] = r0
        ntry = 0
        while true                                   # rdcloc.f label 101
            ntry += 1
            ntry > 20 && break                       # abandon center (GOTO 100)
            P[irrsp,ii,1] = rd_rann!(rd) * dimen
            P[irrsp,ii,2] = rd_rann!(rd) * dimen
            x = P[irrsp,ii,1]; y = P[irrsp,ii,2]; r = P[irrsp,ii,3]
            ax2[ii] = x + r; ax1[ii] = x - r
            ay2[ii] = y + r; ay1[ii] = y - r
            ii == 1 && break                         # first center: accept (GOTO 100)
            overlap = false
            for jj in 1:ii-1
                if (x < ax2[jj] && x > ax1[jj]) || (y < ay2[jj] && y > ay1[jj])
                    overlap = true; break            # GOTO 101 (retry)
                end
            end
            overlap || break                         # accepted
        end
        ii += 1
    end
    return rd
end

"""
    rd_area!(rd, lstart) -> Float32

Port of rd/rdarea.f: grid-sample the `NCENTS[IRRSP]` circles on a 75×75 mesh and set
`PAREA[IRRSP] = SAREA·(IN/75²)`. During `lstart` (and unless PAREA==−1, user-supplied
centers) iteratively grow every radius toward the input-area target within `TOLER`
(≤25 passes). Sets `OOAREA[IRRSP]` when `lstart`. Uses Fortran IFIX truncation.
"""
function rd_area!(rd::RootDiseaseState, lstart::Bool)
    irrsp = Int(rd.irrsp)
    nc    = Int(rd.ncents[irrsp])
    P     = rd.pcents
    igrid = 75
    toler = 0.01f0
    itrn1(v, s) = trunc(Int, (v * s) + 0.5f0)        # rdarea.f ITRN1 = IFIX(r*s+0.5)
    itrn0(v, s) = trunc(Int, (v * s) - 0.3f0)        # rdarea.f ITRN0 = IFIX(r*s-0.3)
    areai = rd.parea[irrsp]
    artem = areai
    tr = _rdt(rd, "RDAREA")
    tr && _rdp(rd, "(' AREAI ARTEM=',2F9.2)", areai, artem)
    if nc <= 0
        rd.parea[irrsp] = 0.0f0
        tr && _rdp(rd, "(' NO PATCHES IN RDAREA ')")
        return 0.0f0
    end
    tr && _rdp(rd, "(' IN RDAREA: PATCH INFORMATION '/I5,(3E15.7))", nc, (P[irrsp, i, j] for i in 1:nc for j in 1:3)...)
    ntry  = 0
    arcal = 0.0f0
    lmem  = falses(igrid, igrid)
    while true                                        # rdarea.f label 6
        fill!(lmem, false)
        scl = Float32(igrid) / sqrt(rd.sarea * 43560.0f0)
        @inbounds for ipat in 1:nc
            cx = P[irrsp,ipat,1]; cy = P[irrsp,ipat,2]; cr = P[irrsp,ipat,3]
            ixc = itrn1(cx, scl); iyc = itrn1(cy, scl)
            ix1 = itrn0(cx - cr, scl); ix2 = itrn1(cx + cr, scl)
            iy1 = itrn0(cy - cr, scl); iy2 = itrn1(cy + cr, scl)
            if !(iyc <= 0 || iyc > igrid)
                for ix in ix1:ix2
                    (ix > 0 && ix <= igrid) && (lmem[ix, iyc] = true)
                end
            end
            if !(ixc <= 0 || ixc > igrid)
                for iyy in iy1:iy2
                    (iyy > 0 && iyy <= igrid) && (lmem[ixc, iyy] = true)
                end
            end
            ix1b = ixc + 1; ix3 = ix2 - 1
            if ix1b <= ix2
                for ix in ix1b:ix3
                    ixx = ixc + ixc - ix
                    x = Float32(ix - ixc) / scl
                    x > cr && continue
                    y2 = sqrt((cr * cr) - (x * x))
                    iy2b = iyc + itrn0(y2, scl)
                    iy1b = iyc - itrn1(y2, scl)
                    iy1b <= 0 && (iy1b = 1)
                    iy1b > iy2b && continue
                    for iyr in iy1b:iy2b
                        iyr > igrid && continue
                        (ix  >= 1 && ix  <= igrid) && (lmem[ix,  iyr] = true)
                        (ixx >= 1 && ixx <= igrid) && (lmem[ixx, iyr] = true)
                    end
                end
            end
        end
        IN = count(lmem)
        arcal = rd.sarea * (Float32(IN) / Float32(igrid * igrid))
        lstart || break
        rd.parea[irrsp] == -1.0f0 && break            # user centers: no target
        perdif = (areai - arcal) / areai
        delta  = artem - arcal
        (abs(perdif) <= toler || abs(delta) < toler) && break
        arinc = artem * perdif
        artar = artem + artem * perdif                # ARINC=ARTEM·PERDIF; ARTAR=ARTEM+ARINC
        artem = artar
        artar = artar * 43560.0f0 / Float32(nc)
        tr && _rdp(rd, "(' ARCAL ARINC ARTAR ARTEM=',2(2X,F9.2),2(2X,F12.2))", arcal, arinc, artar, artem)
        # Circles covering more than twice the target (one too small for the 75×75 grid) make ARTAR negative and upstream
        # SQRT traps (FVSie_up SIGFPE, RRINIT 1 center of 0.05 ac on SAREA 100): keep the area reached, as after 25 tries
        # (docs/patches/livecrash_rdarea_sqrt.patch).
        artar < 0f0 && break
        rnurad = sqrt(artar / 3.14159f0)
        @inbounds for k in 1:nc
            P[irrsp,k,3] = rnurad
        end
        ntry += 1
        ntry > 25 && break
    end
    rd.parea[irrsp] = arcal
    lstart && (rd.ooarea[irrsp] = arcal)
    tr && _rdp(rd, "(' READY TO LEAVE - DTYPE=', I1, '  PAREA=',F9.2)", irrsp, arcal)
    return arcal
end

"""
    rd_place_centers!(rd, lstart)

Port of the rd/rdsetp.f disease-area section (DO-600 loop): set DIMEN and YINCPT, then
for each active disease place its centers (rd_cloc!) and compute its patch area
(rd_area!). Manual-RRINIT / random-center path (IPCFLG==0); PLOTINF sub-plot init is a
later chunk. Populates `rd.pcents`, `rd.parea`, `rd.ooarea`.
"""
function rd_place_centers!(rd::RootDiseaseState, lstart::Bool)
    rd.yincpt = (rd.sdislp == 0.0f0 || rd.sdnorm == 0.0f0) ?
                1.0f0 : 1.0f0 - (rd.sdnorm * rd.sdislp)
    rd.dimen = rd.sarea != 0.0f0 ? sqrt(rd.sarea) * 208.7f0 : 0.0f0
    @inbounds for idi in Int(rd.minrr):Int(rd.maxrr)
        rd.irrsp = Int32(idi)
        if rd.ipcflg[idi] == 1
            rd_area!(rd, lstart)                      # user-assigned centers
        elseif rd.parea[idi] > 0.0f0
            rd_cloc!(rd); rd_area!(rd, lstart)
        else
            # rdsetp.f:174  PAREA = SAREA·NDPLTS/PI. Manual-RRINIT init has no diseased
            # sub-plots (IRDPLT all 0 ⇒ NDPLTS=0 ⇒ PAREA=0); the PLOTINF sub-plot path
            # that sets NDPLTS>0 is a later chunk.
            rd.parea[idi] = 0.0f0
            rd_cloc!(rd)
        end
    end
    return rd
end

"""
    rd_active(rd) -> Bool

Port of rd/rdatv.f: L = RRTINV .OR. RRMAN. True once RD has been activated by an
RRINIT (manual) or RRTREIN (treelist) keyword.
"""
rd_active(rd::RootDiseaseState) = rd.rrtinv || rd.rrman
rd_active(::Nothing) = false

"""
    rd_linked(rd) -> Bool

IROOT ≠ 0: an RDIN block was read. RDMN2, RDTREG, RDPR, RDESTB, RDTRIP and RDSTR test only this, so a block that
activates nothing ("NEITHER TREELIST OR MANUAL INITIALIZATION SPECIFIED. ROOT DISEASE NOT ACTIVATED") still runs them on
the RDINIT state (PAREA 25 acres, 20 centers, no infection); only RDMN1, RDTRP, RDCMPR and RDTDEL ask RDATV. The first
cycle's RDAREA then sets the area to 0, and a cut can start real disease from its stumps.
"""
rd_linked(rd::RootDiseaseState) = rd.iroot != 0
rd_linked(::Nothing) = false

# -----------------------------------------------------------------------------
# Host-species coefficient tables (rd/rdinit.f DATA blocks TEMP4/TEMP6/TEMP7,
# ITEMP2; rd/rdblk1.f IRTSPC). Variant-GENERIC base RD tables (NI/CI/KT share the
# base IRTSPC). Stored column-major exactly as the Fortran DATA order (KSP fastest),
# so `reshape` reproduces the Fortran (KSP,IDI,IHAB) indexing directly.
#   HABFAC(ksp,idi,ihab) — relative time-to-death           (TEMP4, 40×4×2)
#   PNINF(ksp,idi)       — probability of infection         (TEMP7, 40×4)
#   PKILLS(ksp,idi)      — proportion roots infected at death(TEMP6, 40×4; RRTREIN path)
#   IDITYP(ksp)          — annosus host type 0/1/2           (ITEMP2, 40)
#   IRTSPC_KT            — KT host-species → base-RD-species  (rdblk1.f)
# -----------------------------------------------------------------------------
const RD_HABFAC_FLAT = Float32[1.0f0, 1.0f0, 1.0f0, 1.5f0, 1.75f0, 1.0f0, 1.5f0, 1.0f0, 1.5f0, 0.5f0, 1.75f0, 1.0f0, 1.5f0, 1.75f0, 1.5f0, 1.5f0, 1.5f0, 1.0f0, 99.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 99.0f0, 1.0f0, 0.5f0, 1.0f0, 1.75f0, 99.0f0, 1.0f0, 0.5f0, 99.0f0, 1.0f0, 1.5f0, 2.0f0, 1.5f0, 1.0f0, 1.5f0, 1.5f0, 99.0f0, 1.0f0, 1.0f0, 1.0f0, 1.5f0, 1.75f0, 1.0f0, 1.5f0, 1.0f0, 1.5f0, 0.5f0, 1.75f0, 1.0f0, 1.5f0, 1.75f0, 1.5f0, 1.5f0, 1.5f0, 1.0f0, 99.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 99.0f0, 1.0f0, 0.5f0, 1.0f0, 1.75f0, 99.0f0, 1.0f0, 0.5f0, 99.0f0, 1.0f0, 1.5f0, 2.0f0, 1.5f0, 1.0f0, 1.5f0, 1.5f0, 99.0f0, 1.8f0, 2.0f0, 1.0f0, 0.75f0, 0.9f0, 1.2f0, 1.8f0, 1.1f0, 0.75f0, 1.8f0, 0.9f0, 1.8f0, 0.75f0, 0.9f0, 0.75f0, 0.75f0, 1.8f0, 0.9f0, 0.9f0, 1.1f0, 0.75f0, 1.8f0, 1.8f0, 0.9f0, 1.1f0, 0.9f0, 0.75f0, 0.9f0, 0.9f0, 0.9f0, 1.8f0, 0.9f0, 0.9f0, 0.2f0, 10.0f0, 1.1f0, 10.0f0, 0.2f0, 0.75f0, 99.0f0, 3.0f0, 1.5f0, 1.0f0, 1.0f0, 1.5f0, 10.0f0, 3.0f0, 1.1f0, 1.0f0, 3.0f0, 1.5f0, 3.0f0, 1.0f0, 1.5f0, 1.0f0, 1.0f0, 3.0f0, 1.5f0, 1.5f0, 1.1f0, 1.0f0, 3.0f0, 3.0f0, 1.5f0, 1.1f0, 1.5f0, 1.0f0, 1.5f0, 1.5f0, 1.5f0, 3.0f0, 1.5f0, 1.5f0, 10.0f0, 10.0f0, 1.5f0, 10.0f0, 10.0f0, 1.0f0, 99.0f0, 1.0f0, 1.0f0, 1.0f0, 1.5f0, 1.75f0, 1.0f0, 1.5f0, 1.0f0, 1.5f0, 0.5f0, 1.75f0, 1.0f0, 1.5f0, 1.75f0, 1.5f0, 1.5f0, 1.5f0, 1.0f0, 99.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 99.0f0, 1.0f0, 0.5f0, 1.0f0, 1.75f0, 99.0f0, 1.0f0, 0.5f0, 99.0f0, 1.0f0, 1.5f0, 2.0f0, 1.5f0, 1.0f0, 1.5f0, 1.5f0, 99.0f0, 1.0f0, 1.0f0, 1.0f0, 1.5f0, 1.75f0, 1.0f0, 1.5f0, 1.0f0, 1.5f0, 0.5f0, 1.75f0, 1.0f0, 1.5f0, 1.75f0, 1.5f0, 1.5f0, 1.5f0, 1.0f0, 99.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 99.0f0, 1.0f0, 0.5f0, 1.0f0, 1.75f0, 99.0f0, 1.0f0, 0.5f0, 99.0f0, 1.0f0, 1.5f0, 2.0f0, 1.5f0, 1.0f0, 1.5f0, 1.5f0, 99.0f0, 1.8f0, 2.0f0, 1.0f0, 0.75f0, 0.9f0, 1.2f0, 1.8f0, 1.1f0, 0.75f0, 1.8f0, 0.9f0, 1.8f0, 0.75f0, 0.9f0, 0.75f0, 0.75f0, 1.8f0, 0.9f0, 0.9f0, 1.1f0, 0.75f0, 1.8f0, 1.8f0, 0.9f0, 1.1f0, 0.9f0, 0.75f0, 0.9f0, 0.9f0, 0.9f0, 1.8f0, 0.9f0, 0.9f0, 0.2f0, 10.0f0, 1.1f0, 10.0f0, 0.2f0, 0.75f0, 99.0f0, 3.0f0, 1.5f0, 1.0f0, 1.0f0, 1.5f0, 10.0f0, 3.0f0, 1.1f0, 1.0f0, 3.0f0, 1.5f0, 3.0f0, 1.0f0, 1.5f0, 1.0f0, 1.0f0, 3.0f0, 1.5f0, 1.5f0, 1.1f0, 1.0f0, 3.0f0, 3.0f0, 1.5f0, 1.1f0, 1.5f0, 1.0f0, 1.5f0, 1.5f0, 1.5f0, 3.0f0, 1.5f0, 1.5f0, 10.0f0, 10.0f0, 1.5f0, 10.0f0, 10.0f0, 1.0f0, 99.0f0]
const RD_PNINF_FLAT = Float32[0.4f0, 0.4f0, 0.4f0, 0.5f0, 0.5f0, 0.0f0, 0.4f0, 0.4f0, 0.5f0, 0.5f0, 0.5f0, 0.4f0, 0.5f0, 0.5f0, 0.5f0, 0.5f0, 0.5f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.4f0, 0.0f0, 0.0f0, 0.4f0, 0.4f0, 0.45f0, 0.5f0, 0.0f0, 0.0f0, 0.5f0, 0.0f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.0f0, 0.4f0, 0.4f0, 0.4f0, 0.5f0, 0.5f0, 0.0f0, 0.4f0, 0.4f0, 0.5f0, 0.5f0, 0.5f0, 0.4f0, 0.5f0, 0.5f0, 0.5f0, 0.5f0, 0.5f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.4f0, 0.0f0, 0.0f0, 0.0f0, 0.4f0, 0.45f0, 0.5f0, 0.0f0, 0.0f0, 0.5f0, 0.0f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.0f0, 0.1f0, 0.05f0, 0.5f0, 0.6f0, 0.1f0, 0.1f0, 0.2f0, 0.5f0, 0.5f0, 0.2f0, 0.1f0, 0.1f0, 0.6f0, 0.1f0, 0.5f0, 0.6f0, 0.1f0, 0.1f0, 0.1f0, 0.5f0, 0.6f0, 0.1f0, 0.1f0, 0.1f0, 0.5f0, 0.1f0, 0.6f0, 0.1f0, 0.1f0, 0.1f0, 0.2f0, 0.1f0, 0.1f0, 0.1f0, 0.1f0, 0.1f0, 0.1f0, 0.1f0, 0.4f0, 0.0f0, 0.1f0, 0.2f0, 0.4f0, 0.4f0, 0.2f0, 0.02f0, 0.1f0, 0.2f0, 0.4f0, 0.1f0, 0.4f0, 0.1f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.1f0, 0.4f0, 0.4f0, 0.2f0, 0.4f0, 0.1f0, 0.1f0, 0.4f0, 0.2f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.4f0, 0.1f0, 0.4f0, 0.4f0, 0.02f0, 0.02f0, 0.4f0, 0.1f0, 0.02f0, 0.4f0, 0.0f0]
const RD_PKILLS_FLAT = Float32[0.6f0, 0.9f0, 0.9f0, 0.8f0, 0.8f0, 1.0f0, 0.5f0, 0.9f0, 0.8f0, 0.5f0, 0.8f0, 0.6f0, 0.8f0, 0.9f0, 0.8f0, 0.8f0, 0.8f0, 1.0f0, 0.0f0, 1.0f0, 1.0f0, 0.6f0, 1.0f0, 0.0f0, 0.9f0, 0.5f0, 0.75f0, 0.9f0, 0.0f0, 1.0f0, 0.5f0, 0.0f0, 0.7f0, 0.8f0, 0.8f0, 0.8f0, 0.7f0, 0.8f0, 0.8f0, 1.0f0, 0.6f0, 0.9f0, 0.9f0, 0.8f0, 0.8f0, 1.0f0, 0.5f0, 0.9f0, 0.8f0, 0.5f0, 0.8f0, 0.6f0, 0.8f0, 0.9f0, 0.8f0, 0.8f0, 0.8f0, 1.0f0, 0.0f0, 1.0f0, 1.0f0, 0.6f0, 1.0f0, 0.0f0, 0.9f0, 0.5f0, 0.75f0, 0.9f0, 0.0f0, 1.0f0, 0.5f0, 0.0f0, 0.7f0, 0.8f0, 0.8f0, 0.8f0, 0.7f0, 0.8f0, 0.8f0, 1.0f0, 0.3f0, 1.0f0, 0.8f0, 0.8f0, 0.8f0, 0.75f0, 0.3f0, 0.75f0, 0.8f0, 0.3f0, 0.8f0, 0.3f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.3f0, 0.8f0, 0.8f0, 0.75f0, 0.8f0, 0.3f0, 0.3f0, 0.8f0, 0.75f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 1.0f0, 0.85f0, 0.75f0, 0.8f0, 0.6f0, 0.8f0, 0.85f0, 0.85f0, 0.65f0, 0.6f0, 0.85f0, 0.8f0, 0.85f0, 0.6f0, 0.8f0, 0.6f0, 0.6f0, 0.85f0, 0.8f0, 0.8f0, 0.65f0, 0.6f0, 0.85f0, 0.85f0, 0.8f0, 0.65f0, 0.8f0, 0.6f0, 0.8f0, 0.8f0, 0.8f0, 0.85f0, 0.8f0, 0.8f0, 0.85f0, 0.85f0, 0.8f0, 0.85f0, 0.85f0, 0.6f0, 1.0f0]
const RD_IDITYP = Int32[1, 2, 2, 2, 2, 2, 1, 2, 2, 1, 2, 1, 2, 1, 2, 2, 1, 0, 0, 2, 1, 1, 1, 0, 2, 1, 1, 2, 0, 1, 1, 0, 1, 2, 2, 2, 1, 1, 2, 0]
const RD_IRTSPC_KT = Int32[1,2,3,4,5,6,7,8,9,10,30]
# rdblk1ie.f IRTSPC — Inland Empire 23-species → base-RD-species crosswalk.
# IE species order: WP WL DF GF WH RC LP ES AF PP MH WB LM LL PI JU PY AS CO MM PB OH OS.
# MM(20) and PB(21) have no RD host ⇒ mapped to RD "Other" (30). The host tables
# (HABFAC/PNINF/PKILLS/IDITYP/PCOLO in rd/rdinit.f) are byte-identical across
# variants — only this IRTSPC index differs (verified: IE vs KT rdinit.f identical).
const RD_IRTSPC_IE = Int32[1,2,3,4,5,6,7,8,9,10,11,22,23,36,33,26,38,19,24,30,30,18,17]

# ---------------------------------------------------------------------------
# Remaining WRD variants (rd/rdblk1<v>.f DATA IRTSPC, transcribed byte-for-byte
# from each variant's linked rdblk1 in bin/FVS<v>_buildDir). Each variant's RD
# block-data differs from the base in EXACTLY the IRTSPC host-species crosswalk;
# the host tables HABFAC/PNINF/PKILLS/IDITYP/PCOLO/RRPSWT (rd/rdinit.f) are
# byte-identical across ALL 15 base-rd variants (md5 7e6ea38e… verified for the
# 13 buildDir rdinit.f). length(IRTSPC) == that variant's MAXSP.
# ---------------------------------------------------------------------------
# rdblk1bc.f — British Columbia, MAXSP=15
const RD_IRTSPC_BC = Int32[1,2,3,4,5,6,7,8,9,10,40,19,24,3,40]
# rdblk1bm.f — Blue Mountains, MAXSP=18
const RD_IRTSPC_BM = Int32[1,2,3,4,11,26,7,8,9,10,22,23,38,34,19,24,17,18]
# rdblk1ci.f — Central Idaho, MAXSP=19
const RD_IRTSPC_CI = Int32[1,2,3,4,5,6,7,8,9,10,22,38,19,26,40,23,24,17,18]
# rdblk1cr.f — Central Rockies, MAXSP=38
const RD_IRTSPC_CR = Int32[9,21,3,4,13,11,6,2,33,23,7,33,10,22,1,26,20,8,25,19,
                           24,24,18,29,18,29,29,40,26,26,26,26,33,33,33,10,17,18]
# rdblk1ec.f — East Cascades, MAXSP=32
const RD_IRTSPC_EC = Int32[1,2,3,16,6,4,7,8,9,10,5,11,38,22,39,13,36,34,26,40,
                           40,40,40,40,40,19,40,40,40,40,17,18]
# rdblk1em.f — Eastern Montana, MAXSP=19
const RD_IRTSPC_EM = Int32[22,2,3,23,36,26,7,8,9,10,18,19,24,24,24,24,18,17,18]
# rdblk1nc.f — Klamath (VARACD NC), MAXSP=12
const RD_IRTSPC_NC = Int32[27,12,3,13,30,14,29,32,15,10,18,35]
# rdblk1pn.f — Pacific Northwest, MAXSP=39
const RD_IRTSPC_PN = Int32[16,13,4,9,15,8,39,34,14,8,7,31,12,1,10,3,35,6,5,11,
                           40,40,40,40,40,19,40,40,26,36,22,37,38,40,40,40,40,40,40]
# rdblk1so.f — South-Central Oregon / NE California, MAXSP=33
const RD_IRTSPC_SO = Int32[1,12,3,13,11,14,7,8,15,10,26,4,9,16,39,22,2,6,5,38,
                           40,40,40,19,24,40,40,40,40,40,40,17,18]
# rdblk1tt.f — Teton, MAXSP=18
const RD_IRTSPC_TT = Int32[22,23,3,33,20,19,7,8,9,10,26,26,40,40,24,40,17,18]
# rdblk1ut.f — Utah, MAXSP=24
const RD_IRTSPC_UT = Int32[22,23,3,13,20,19,7,8,9,10,33,26,18,33,26,26,33,24,24,40,40,40,17,18]
# rdblk1wc.f — West Cascades, MAXSP=39 (same as PN except FVS-sp 6 → RD 40 not 8)
const RD_IRTSPC_WC = Int32[16,13,4,9,15,40,39,34,14,8,7,31,12,1,10,3,35,6,5,11,
                           40,40,40,40,40,19,40,40,26,36,22,37,38,40,40,40,40,40,40]
# rdblk1ws.f — West Sierra Nevada, MAXSP=43
const RD_IRTSPC_WS = Int32[12,3,13,28,14,31,15,10,7,22,1,33,16,37,37,37,23,10,37,37,33,3,
                           35,11,26,26,26,29,29,29,29,29,29,32,32,19,40,40,40,40,40,17,18]

# Builds without the WRD extension link rd/exrd.f's stubs instead (FVS{sn,cs,ls,ne,ak,ca,oc,op,on}_buildDir carry
# exrd.f and no rdin.f): RDIN → ERRGRO(.TRUE.,11) "REQUESTED EXTENSION IS NOT PART OF THIS PROGRAM", nothing is
# consumed or activated, and the block's sub-keywords fall to the main reader as invalid keywords. Running the WRD
# model there indexed the KT species crosswalk with the variant's own species codes (SN rootdis: SIGSEGV).
rd_extension_linked(::AbstractVariant) = true
rd_extension_linked(::Union{Southern,CentralStates,LakeStates,Northeast,SoutheastAlaska,CentralCalifornia,
                            OregonCoast,Olympic,Ontario}) = false

"""
    rd_irtspc_for(variant) -> Vector{Int32}

Per-variant IRTSPC host-species crosswalk dispatch (the ONLY variant-specific RD
block-data; rd/rdblk1<v>.f). Default = the base NI/CI/KT table (rd/rdblk1.f).
"""
rd_irtspc_for(::AbstractVariant)     = RD_IRTSPC_KT
rd_irtspc_for(::InlandEmpire)        = RD_IRTSPC_IE
rd_irtspc_for(::BritishColumbia)     = RD_IRTSPC_BC
rd_irtspc_for(::BlueMountains)       = RD_IRTSPC_BM
rd_irtspc_for(::CentralIdaho)        = RD_IRTSPC_CI
rd_irtspc_for(::CentralRockies)      = RD_IRTSPC_CR
rd_irtspc_for(::EastCascades)        = RD_IRTSPC_EC
rd_irtspc_for(::EasternMontana)      = RD_IRTSPC_EM
rd_irtspc_for(::Klamath)             = RD_IRTSPC_NC
rd_irtspc_for(::PacificNorthwest)    = RD_IRTSPC_PN
rd_irtspc_for(::SouthCentralOregon)  = RD_IRTSPC_SO
rd_irtspc_for(::Teton)               = RD_IRTSPC_TT
rd_irtspc_for(::Utah)                = RD_IRTSPC_UT
rd_irtspc_for(::WestCascades)        = RD_IRTSPC_WC
rd_irtspc_for(::WestSierra)          = RD_IRTSPC_WS
const RD_HABFAC = reshape(RD_HABFAC_FLAT, RD_ITOTSP, RD_ITOTRR, 2)   # HABFAC(ksp,idi,ihab)
const RD_PNINF  = reshape(RD_PNINF_FLAT,  RD_ITOTSP, RD_ITOTRR)      # PNINF(ksp,idi)
const RD_PKILLS = reshape(RD_PKILLS_FLAT, RD_ITOTSP, RD_ITOTRR)      # PKILLS(ksp,idi)
# RRPSWT (rd/rdinit.f) defaults to 1.0 for every species; only the RRPSWT keyword
# (not in the chunk-0b-2 turnkey path) changes it, so the const default is faithful here.
const RD_RRPSWT = ones(Float32, RD_ITOTSP)

# rd/rdinit.f TEMP5 — PCOLO(ksp,idi): proportion of roots colonized after tree death
# (used by the RDSPRD spread simulation when an infection reaches the lethal radius).
const RD_PCOLO_FLAT = Float32[0.8f0, 0.95f0, 0.95f0, 0.9f0, 0.9f0, 1.0f0, 0.75f0, 0.95f0, 0.9f0, 0.75f0, 0.9f0, 0.8f0, 0.9f0, 0.95f0, 0.9f0, 0.9f0, 0.9f0, 1.0f0, 0.0f0, 1.0f0, 1.0f0, 0.8f0, 1.0f0, 0.0f0, 0.95f0, 0.75f0, 0.9f0, 0.95f0, 0.0f0, 0.86f0, 0.75f0, 0.0f0, 0.9f0, 0.95f0, 0.95f0, 0.95f0, 0.9f0, 0.95f0, 0.95f0, 0.0f0, 0.8f0, 0.95f0, 0.95f0, 0.9f0, 0.9f0, 1.0f0, 0.75f0, 0.95f0, 0.9f0, 0.75f0, 0.9f0, 0.8f0, 0.9f0, 0.95f0, 0.9f0, 0.9f0, 0.9f0, 1.0f0, 0.0f0, 1.0f0, 1.0f0, 0.8f0, 1.0f0, 0.0f0, 0.95f0, 0.75f0, 0.9f0, 0.95f0, 0.0f0, 0.86f0, 0.75f0, 0.0f0, 0.9f0, 0.95f0, 0.95f0, 0.95f0, 0.9f0, 0.95f0, 0.95f0, 0.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 1.0f0, 0.8f0, 0.6f0, 0.3f0, 0.85f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.75f0, 0.65f0, 0.8f0, 0.6f0, 0.3f0, 0.85f0, 0.3f0, 0.85f0, 0.8f0, 0.8f0, 0.75f0, 0.65f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0, 0.8f0]
const RD_PCOLO = reshape(RD_PCOLO_FLAT, RD_ITOTSP, RD_ITOTRR)   # PCOLO(ksp,idi)

"""
    rd_slp(x, xx, yy, n) -> Float32

Port of rd/rdslp.f: piecewise-linear interpolation of `x` on the knot series
`(xx, yy)` (xx strictly increasing, `n` active knots). Clamped to the end values.
"""
function rd_slp(x::Float32, xx, yy, n::Int)
    x < xx[1] && return Float32(yy[1])
    x > xx[n] && return Float32(yy[n])
    i = 1
    @inbounds while x > xx[i+1]
        i += 1
    end
    @inbounds return yy[i] + (yy[i+1] - yy[i]) / (xx[i+1] - xx[i]) * (x - xx[i])
end

"""
    rd_root(dbh, ht, proot, rslop, sdislp, yincpt, oldtpa, grospc, ormsqd, ba) -> Float32

Port of rd/rdroot.f: the live-tree ROOT RADIUS (feet), the first routine of the
RDTREG/RDCNTL spread chain (called per record from rd/rdtreg.f DO-1001). Deterministic
(consumes no RD random draws).

The SDI EFFECT (`SDINEW = (OLDTPA/GROSPC)·(ORMSQD/10)^1.605`; `EFFECT = SDISLP·SDINEW
+ YINCPT`, clamped to [0.5, 1.5]) scales the species-typical root radius. Trees ≥ 3.5"
DBH use `EFFECT·RSLOP·PROOT·DBH/12`; sub-3.5" trees use a height/BA allometry
(`exp(0.61157·ln HT + 0.04032·ln BA − 0.80815)·EFFECT`), falling back to 0.01 when HT
or BA is zero. `PROOT`/`RSLOP` are the per-base-RD-species tables (rd/rdblk1kt.f),
indexed `IRTSPC(ISP)` by the caller. All arithmetic in Float32 (matches the FVS REAL
path; g16 bit-exact, incl. the `^1.605` / exp / log rounding).
"""
function rd_root(dbh::Float32, ht::Float32, proot::Float32, rslop::Float32,
                 sdislp::Float32, yincpt::Float32, oldtpa::Float32,
                 grospc::Float32, ormsqd::Float32, ba::Float32)::Float32
    sdinew = (oldtpa / grospc) * fpow(ormsqd / 10.0f0, 1.605f0)   # rdroot.f:54 REAL**REAL ⇒ powf
    effect = sdinew > 0.0f0 ? sdislp * sdinew + yincpt : 1.0f0
    effect = min(effect, 1.5f0)
    effect = max(effect, 0.5f0)
    if dbh < 3.5f0
        ans = 0.01f0
        if ht != 0.0f0 && ba != 0.0f0
            ans = fexp(0.61157f0 * flog(ht) + 0.04032f0 * flog(ba) - 0.80815f0)   # rdroot.f:77 EXP/ALOG ⇒ expf/logf
            ans = ans * effect
        end
        return ans
    else
        return effect * rslop * proot * dbh / 12.0f0
    end
end

"""
    rd_iprp!(rd, s, noplot, pran)

Port of rd/rdiprp.f: compute the per-record infected proportion `PROPN` for the
manual-RRINIT init (NOPLOT=0). Distributes `PRAN[idi]·TOTREE` infected trees over
the host species by their relative value (PNINF × average years-to-kill), capping
each species at proportion 1.0 and redistributing the overflow (labels 1750–1900).
All arithmetic in Float32 (matches the FVS REAL path). Writes `rd.propn` (size ITRN).
"""
_rd_idplot(rd::RootDiseaseState, i::Int) = i <= length(rd.idplot) ? Int(rd.idplot[i]) : 0
function rd_iprp!(rd::RootDiseaseState, s::StandState, noplot::Int, pran::Vector{Float32})
    t   = s.trees
    nsp = nspecies(s.variant)
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr)
    irt = rd.irtspc; ihab = Int(rd.irhab)
    xxinf = rd.xxinf; yyinf = rd.yyinf; nninf = Int(rd.nninf)

    totval = zeros(Float32, RD_ITOTRR); totinf = zeros(Float32, RD_ITOTRR)
    totree = zeros(Float32, RD_ITOTRR); inumsp = zeros(Int, RD_ITOTRR)
    sstval = zeros(Float32, RD_ITOTRR); numful = zeros(Int, RD_ITOTRR)
    yessp  = falses(nsp); full = falses(nsp)
    totsp  = zeros(Float32, nsp); totytk = zeros(Float32, nsp)
    treeno = zeros(Float32, nsp); relval = zeros(Float32, nsp); tmpprp = zeros(Float32, nsp)

    # DO 1500 — totals by species (ITRN = t.n; no recently-dead at LSTART init).
    idi = maxrr
    @inbounds for i in 1:t.n
        ((_rd_idplot(rd, i) == noplot) || (noplot == 0)) || continue     # rdiprp.f:103 (IDPLOT from RDDAM/PLOTINF)
        t.species[i] == 0 && continue
        ksp = Int(t.species[i])
        maxrr < 3 && (idi = Int(rd.idityp[irt[ksp]]))
        idi <= 0 && continue
        totnum = t.tpa[i] * rd.parea[idi]
        totsp[ksp] += totnum
        habsp = rd.habfac[irt[ksp], idi, ihab]
        ytk = _rd_slpt(rd, t.dbh[i], xxinf, yyinf, nninf)
        if ytk > rd.xminkl[idi]
            ytk = (ytk - rd.xminkl[idi]) * habsp * RD_RRPSWT[irt[ksp]] + rd.xminkl[idi]
        end
        totytk[ksp] += ytk * totnum
        (!yessp[ksp] && totsp[ksp] > 0.0f0) && (yessp[ksp] = true)
    end

    # DO 1600 — relative value + per-disease totals.
    idi = maxrr
    @inbounds for ksp in 1:nsp
        totsp[ksp] > 0.0f0 || continue
        maxrr < 3 && (idi = Int(rd.idityp[irt[ksp]]))
        idi <= 0 && continue
        avgytk = totytk[ksp] / totsp[ksp]
        relval[ksp] = rd.pninf[irt[ksp], idi] * avgytk
        totval[idi] += relval[ksp]
        totree[idi] += totsp[ksp]
        yessp[ksp] && (inumsp[idi] += 1)
    end

    # DO 1699 — TOTINF target + SSTVAL normalizer.
    @inbounds for id2 in minrr:maxrr
        totinf[id2] = pran[id2] * totree[id2]
        for ksp in 1:nsp
            totval[id2] > 0.0f0 && (sstval[id2] += relval[ksp] * totsp[ksp] / totval[id2])
        end
    end

    # DO 1700 — trees-to-infect by species.
    idi = maxrr
    @inbounds for ksp in 1:nsp
        maxrr < 3 && (idi = Int(rd.idityp[irt[ksp]]))
        idi <= 0 && continue
        if totsp[ksp] > 0.0f0 && totval[idi] > 0.0f0 && sstval[idi] > 0.0f0
            treeno[ksp] = totinf[idi] * totsp[ksp] * relval[ksp] / sstval[idi] / totval[idi]
        end
    end

    # DO 1900 with the 1750 redistribution restart (GOTO 1750 restarts the whole
    # MINRR..MAXRR loop, carrying OVER; OVER is zeroed at each 1850 exit).
    over = 0.0f0
    restart = true
    @inbounds while restart
        restart = false
        for irrsp in minrr:maxrr
            if inumsp[irrsp] > numful[irrsp]
                addon = over / Float32(inumsp[irrsp] - numful[irrsp]); over = 0.0f0
                idi3 = irrsp
                for ksp in 1:nsp
                    irrsp < 3 && (idi3 = Int(rd.idityp[irt[ksp]]))
                    idi3 != irrsp && continue
                    if yessp[ksp] && !full[ksp]
                        treeno[ksp] += addon
                        tmpprp[ksp] = treeno[ksp] / totsp[ksp]
                        if tmpprp[ksp] > 1.0f0
                            tmpprp[ksp] = 1.0f0; full[ksp] = true; numful[irrsp] += 1
                            over += treeno[ksp] - totsp[ksp]
                        end
                    end
                end
                if numful[irrsp] != inumsp[irrsp] && over > 0.0f0 && numful[irrsp] < inumsp[irrsp]
                    restart = true; break          # GOTO 1750
                end
            end
            over = 0.0f0                            # 1850 CONTINUE
        end
    end

    # DO 2000 — PROPN by record from the species proportion.
    # PROPN is RDSETP's array: a per-plot call (PLOTINF) sets only that plot's records and keeps the others
    (noplot == 0 || length(rd.propn) != t.n) && (resize!(rd.propn, t.n); fill!(rd.propn, 0.0f0))
    @inbounds for ii in 1:t.n
        ((_rd_idplot(rd, ii) == noplot) || (noplot == 0)) || continue
        ksp = Int(t.species[ii])
        ksp == 0 && continue
        rd.propn[ii] = tmpprp[ksp]
    end
    return rd
end

"""
    rd_inoc!(rd, s, licall)

Port of rd/rdinoc.f: decompose infected root systems in the dead-tree/stump list.
At LSTART init (`licall=true`) FVS decays any stumps carried in from a treelist/STREAD
init. In the chunk-0b-2 manual-RRINIT turnkey there are NO initialized stumps (the
PROBDA/DBHDA stump-decay arrays are all zero), so every guarded branch is skipped and
this is a verified no-op that does not touch PROBI/PROBIU/FPROB/PROPI. The full
stump-decay body activates once stumps exist (RRTREIN treelist-init / per-cycle
mortality) — a later chunk. See the port report for the validated boundary.
"""
function rd_inoc!(rd::RootDiseaseState, s::StandState, licall::Bool)
    # No stump-root inoculum records at manual-RRINIT LSTART ⇒ nothing to decay. (`rd_build_driver!` decays an inventory's stumps.)
    _rdt(rd, "RDINOC") && _tr_rdinoc(rd, s.trees.n, licall)
    return nothing
end

"""
    rd_setp!(rd, s)

Port of rd/rdsetp.f (manual-RRINIT init path): place disease centers, normalize the
per-disease infected/uninfected densities, distribute infection over species
(rd_iprp!), then set the per-record initial-infection state PROBI/PROBIU/FPROB/PROPI
and PROBL. Called once at LSTART from `root_disease_setup!`. Advances the RD stream
(center placement + one RDRANP draw per host record).
"""
function rd_setp!(rd::RootDiseaseState, s::StandState)
    t = s.trees; p = s.plot
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr)
    rd_dam!(rd, s)                                 # initre.f:298 DAMPRO → RDDAM (IPRFL / IDPLOT)
    rd.rrtinv && rd_prin!(rd, s)                   # notre.f:87 RDPRIN (RRTREIN: PROB → FPROB/PROBI/PROBIU, dead stumps)

    tr = _rdt(rd, "RDSETP")
    tr && _rdp(rd, "(' ENTER RDSETP: CYCLE=',I4,' MINRR=',I1,' MAXRR=',I1)", dbg_icyc(s), minrr, maxrr)
    # rdsetp.f DO 300/200: NDPLTS = the non-zero diseased sub-plot ids PLREAD stored in IRDPLT (else 0).
    ndplts = zeros(Int, RD_ITOTRR)
    @inbounds for idi in minrr:maxrr, k in 1:50
        rd.irdplt[idi, k] != 0 && (ndplts[idi] += 1)
    end
    iipi = trunc(Int, p.pi)                        # IIPI = INT(PI) (points inventoried)
    @inbounds for idi in minrr:maxrr
        if iipi == ndplts[idi]
            rd.lonect[idi] = Int32(1); rd.parea[idi] = rd.sarea
        end
        rd.lonect[idi] == 1 && (ndplts[idi] = 1)
    end

    # SDI-effect intercept + stand square dimension.
    rd.yincpt = (rd.sdislp == 0.0f0 || rd.sdnorm == 0.0f0) ? 1.0f0 : 1.0f0 - (rd.sdnorm * rd.sdislp)
    rd.dimen  = rd.sarea != 0.0f0 ? sqrt(rd.sarea) * 208.7f0 : 0.0f0

    # DO 600 — place centers (rd_cloc!/rd_area!) and normalize RRGEN densities.
    @inbounds for irrsp in minrr:maxrr
        rd.irrsp = Int32(irrsp)
        if rd.ipcflg[irrsp] == 1
            rd_area!(rd, true)                     # user-assigned centers
        elseif rd.parea[irrsp] > 0.0f0
            rd_cloc!(rd); rd_area!(rd, true)
        else
            rd.parea[irrsp] = rd.sarea * Float32(ndplts[irrsp]) / p.pi   # rdsetp.f:174 (PI = points)
            rd_cloc!(rd)
        end
        tr && _rdp(rd, "(' IN RDSETP: PAREA=',4F10.2)", rd.parea[1:4]...)
        # RRGEN normalization (.NOT. RRTINV .AND. .NOT. LPLINF): PRKILL/PRUN densities → proportions; PLOTINF ⇒ 1.
        if !rd.rrtinv && !rd.lplinf
            rd.rrgen1[irrsp] = rd.prkill[irrsp] + rd.prun[irrsp]
            if rd.rrgen1[irrsp] > 0.0f0
                rd.prkill[irrsp] = rd.prkill[irrsp] / rd.rrgen1[irrsp]
                rd.prun[irrsp]   = rd.prun[irrsp]   / rd.rrgen1[irrsp]
                rd.rrgen1[irrsp] = 1.0f0
            end
        elseif !rd.rrtinv && rd.lplinf
            rd.rrgen1[irrsp] = 1.0f0
        end
        tr && _rdp(rd, "(' IN RDSETP: PI NDPLTS=',F3.0,4I5)", p.pi, ndplts[1:4]...)
    end

    # Distribute infection over species → PROPN by record (rdsetp.f:213-236): whole stand, or plot by plot (PLOTINF).
    if !rd.rrtinv && !rd.lplinf
        rd_iprp!(rd, s, 0, rd.prkill)
    elseif !rd.rrtinv && rd.lplinf
        tmp = zeros(Float32, RD_ITOTRR)
        for idi in minrr:maxrr
            idi > minrr && (tmp[idi-1] = 0.0f0)
            for ik in 1:50
                rd.ianplt[idi, ik] <= 0 && break
                tmp[idi] = rd.plprop[idi, ik]
                rd_iprp!(rd, s, Int(rd.ianplt[idi, ik]), tmp)
            end
        end
    end

    # Per-record initial-infection state (RRTREIN: RDPRIN's values, scaled below).
    nrec = t.n
    if !rd.rrtinv
        rd.probi  = zeros(Float32, nrec); rd.probiu = zeros(Float32, nrec); rd.fprob = zeros(Float32, nrec)
    end
    rd.propi  = zeros(Float32, nrec)
    rd.probl  = zeros(Float32, nrec)

    idi = maxrr
    @inbounds for i in 1:t.n
        if maxrr < 3 && minrr != maxrr
            idi = Int(rd.idityp[rd.irtspc[t.species[i]]])
        end
        idi <= 0 && continue                       # non-host record: skip (GOTO 2100)
        prob_i = t.tpa[i]                           # FVS PROB(I)
        if rd.rrtinv && !rd.lplinf
            # rdsetp.f:266-363 RRTREIN: infected records draw their root infection from PKILLS × 0.1/0.65/0.75
            f = rd.iprfl[i]; base = Int(rd.irtspc[t.species[i]])
            if 1 <= f <= 3
                tprop = rd.pkills[base, idi] * (f == 1 ? 0.1f0 : f == 2 ? 0.65f0 : 0.75f0)
                tr && _rdl(rd, f == 1 ? "# Severity Code 1." : f == 2 ? "# Severity Code 2." : "# Severity Code 3.")
                rd.propi[i] = rd_ranp!(rd, tprop)
            else
                tr && _rdl(rd, "# No Infection.")
            end
            pa = rd.parea[idi]; sa = rd.sarea
            if rd.lonect[idi] == 1 || sa == pa
                tr && _rdp(rd, "(' # Run as 1 center, set PROBIU and PROBI.')")
                rd.probiu[i] = rd.probiu[i] * pa; rd.probi[i] = rd.probi[i] * pa; rd.fprob[i] = 0.0f0
            elseif rd.lonect[idi] == 0
                tr && _rdp(rd, "(' # No knowledge of patches, set PROBIU and PROBI.')")
                tr && _rdp(rd, pa == sa ? "(' # No knowledge of patches, PAREA = SAREA.')" : "(' # No knowledge of patches, PAREA /= SAREA.')")
                rd.probiu[i] = rd.probiu[i] * pa; rd.probi[i] = rd.probi[i] * pa
                rd.fprob[i] = pa == sa ? 0.0f0 : (prob_i * sa - (rd.probiu[i] + rd.probi[i])) / (sa - pa)
            elseif rd.lonect[idi] == 2
                tr && _rdp(rd, "(' # Run as multiple plots, set PROBIU, PROBI, and FPROB.')")
                rd.probiu[i] = rd.probiu[i] * sa; rd.probi[i] = rd.probi[i] * sa
                rd.fprob[i] = rd.fprob[i] * (sa / (sa - pa))
            end
            tr && _tr_rdsetp(rd, s, i, "BEFORE-1")
        elseif !rd.lplinf || _rd_idplot(rd, i) > 0
            # Manual-RRINIT path / a PLOTINF plot ((.NOT. LPLINF .OR. IDPLOT>0) .AND. IDI≠0)
            tr && _rdp(rd, "(' # Using only RRINIT, or tree record inside infected plot specified by PLOTINF set PROBIU, PROBI, and FPROB.')")
            rd.parea[idi] > 0.0f0 && (rd.propi[i] = rd_ranp!(rd, rd.rrincs[idi]))
            denom = rd.rrgen1[idi] + 0.00001f0
            rd.probi[i]  = rd.propn[i] * prob_i * rd.parea[idi] / denom
            rd.probiu[i] = (1.0f0 - rd.propn[i]) * prob_i * rd.parea[idi] / denom
            rd.fprob[i]  = prob_i
            tr && _tr_rdsetp(rd, s, i, "BEFORE-2")
        else
            # rdsetp.f:425-441 a record outside the PLOTINF plots is outside the centers
            tr && _rdp(rd, "(' # Using PLOTINF, this tree is in plot which is outside disease centers, set FPROB.')")
            rd.probi[i] = 0.0f0; rd.probiu[i] = 0.0f0
            rd.fprob[i] = (prob_i * rd.sarea - rd.probiu[i] - rd.probi[i]) / (rd.sarea - rd.parea[idi])
            tr && _tr_rdsetp(rd, s, i, "BEFORE-2")
        end
        rd.probl[i]  = prob_i                       # PROBL(I) = PROB(I)
        tr && _tr_rdsetp(rd, s, i, "AFTER   ")
    end

    rd_inoc!(rd, s, true)                           # rd/rdinoc.f (.TRUE.) — inert (no stumps)
    rd_prinf_store!(rd, s, reshape(rd.probi, :, 1, 1), reshape(rd.propi, :, 1, 1), 1, 1)   # rdsetp.f DO 2400 PROBI/PROPI(I,1,1)
    tr && _rdl(rd, "EXIT RDSETP")
    return rd
end

# -----------------------------------------------------------------------------
# kw_rdin! — RDIN keyword block reader (rd/rdin.f entry RDKEY subset)
# -----------------------------------------------------------------------------
"""
    kw_rdin!(s, rec, kr)

Parse the `RDin … End` block (rd/rdin.f). Chunk-0 subset: RRTYPE, RRINIT, SAREA,
BBCLEAR, END (RRDOUT/BBOUT recognized no-ops). Populates `s.root_disease`.
"""
function kw_rdin!(s::StandState, rec, kr::KeywordReader)
    if s.root_disease === nothing
        s.root_disease = RootDiseaseState()
        # IBBOUT / ISDOUT are not reset by rdinit.f, so a stand inherits the previous stands' BBOUT / INFSIMS output requests
        s.root_disease.ibbout = kr.rd_ibbout; s.root_disease.isdout = kr.rd_isdout
        s.root_disease.imcout = kr.rd_imcout
    end
    rd = s.root_disease
    rd.irtspc = copy(rd_irtspc_for(s.variant))  # rdblk1<v>.f — per-variant host crosswalk
    rd.iroot = Int32(1)                     # rdin.f: entry sets IROOT=1

    while true
        r = read_keyword!(kr; ldebug = "RDIN")
        blk_bad!(s, kr, r) && continue
        r.status == KW_EOF && break
        k = strip(r.name)
        isempty(k) && continue
        if k == "END"
            rd_in_end!(rd, s, r)            # rd/rdin.f option 9 (END)
            break
        elseif k == "RRTYPE"                # rd/rdin.f option 42
            rd_in_rrtype!(rd, s, r)
        elseif k == "RRINIT"                # rd/rdin.f option 5
            rd_in_rrinit!(rd, s, r, kr; lmtric = _rd_lmtric(s))
        elseif k == "SAREA"                 # rd/rdin.f option 10
            rd_in_sarea!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "RRCOMP"                # rd/rdin.f option 19: 0 < target ≤ 400, else 400
            v1 = r.present[1] ? r.values[1] : 0f0
            if v1 > 400f0 || v1 <= 0f0
                rd.ircomp = Int32(400)
                xw(s, :rdin, 1911, v1)          # the list lacks KEYWRD: A8 gets ARRAY(1)'s bytes and the record ends at F5.0
            else
                rd.ircomp = Int32(trunc(Int, v1))
                xe(s, :rdin, 1921, r.name, rd.ircomp)
            end
        elseif k == "RSEED"                 # rd/rdin.f option 25 — reseed the RD RNG
            if r.present[1]                 # rdin.f:2130-2131: 0 asks GETSED for a seed from the clock
                rd.dseed = Float64(r.values[1] == 0f0 ? getsed() : r.values[1])
                rd_rani!(rd, rd.dseed)      # RDMN1(1) reseeds from DSEED after parse
            end
            xe(s, :rdin, 2501, r.name, Float32(rd.dseed))
        elseif k == "BBCLEAR"               # rd/rdin.f option 41 — suppress default bark beetles
            rd.bbclear = true; rd.lbbon = false
            xe(s, :rdin, 4101, r.name)
        elseif k == "SPREAD"                # rd/rdin.f :308-407 (activity 2401)
            rd_in_spread!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "SPORE"                 # rd/rdin.f option 31 :2349-2388 (activity 2431)
            rd_in_spore!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "BORATE"                # rd/rdin.f option 30 :2301-2347 (activity 2430)
            rd_in_borate!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "TTDMULT"               # rd/rdin.f option 6 :809-936
            rd_in_ttdmult!(rd, s, r, kr)
        elseif k == "INFMULT"               # rd/rdin.f option 7 :938-1078
            rd_in_infmult!(rd, s, r, kr)
        elseif k == "INFSIMS"               # rd/rdin.f option 8 :1081-1114: NINSIM (≤ 50); field 2 ⇒ ISDOUT (RDIOUT report only)
            r.present[1] && (rd.ninsim = Int32(trunc(Int, r.values[1])))
            rd.ninsim > 50 && (rd.ninsim = Int32(50))
            # rdin.f:1096-1100: ISDOUT = 0, or (field 2 non-blank) 25 / INT(field 3) when field 3 > 0 — RDIOUT's unit
            rd.isdout = Int32(0)
            r.present[2] && (rd.isdout = Int32(25); (r.present[3] && r.values[3] > 0f0) && (rd.isdout = Int32(trunc(Int, r.values[3]))))
            kr.rd_isdout = rd.isdout
            xe(s, :rdin, 801, r.name, rd.ninsim)
            rd.isdout > 0 && xe(s, :rdin, 802, rd.isdout)
        elseif k == "INFKILL"               # rd/rdin.f option 13 :1403-1495
            rd_in_infkill!(rd, s, r, kr)
        elseif k == "BBTYPE1"               # rd/rdin.f option 15 :1530-1658 (activity 2415)
            rd_in_bbtype!(rd, s, r, kr, 1; lmtric = _rd_lmtric(s))
        elseif k == "BBTYPE3"               # rd/rdin.f option 17 :1755-1854 (activity 2417)
            rd_in_bbtype!(rd, s, r, kr, 3; lmtric = _rd_lmtric(s))
        elseif k == "BBTYPE4"               # rd/rdin.f option 32 :2392-2508 (activity 2432)
            rd_in_bbtype!(rd, s, r, kr, 4; lmtric = _rd_lmtric(s))
        elseif k == "INOCSPAN"              # rd/rdin.f option 18 :1856-1876: XMINLF(IDI) = field IDI when given
            for idi in 1:RD_ITOTRR
                r.present[idi] || continue
                rd.xminlf[idi] = r.values[idi]
                xe(s, :rdin, 1830, r.name, _RD_DISTYP[idi+1], rd.xminlf[idi])
            end
        elseif k == "TDISTN"                # rd/rdin.f option 22 :2035-2065
            r.values[1] > 0f0 && (rd.irgen4 = Int32(trunc(Int, r.values[1])))
            (r.values[2] == 0f0 || r.values[2] == 1f0) && (rd.irstyp = Int32(trunc(Int, r.values[2])))
            r.present[3] && (rd.rrsfrn = r.values[3])
            xe(s, :rdin, rd.irstyp == 0 ? 2200 : 2201, r.name)
            rd.irgen4 == 3000 || xe(s, :rdin, 2202, rd.irgen4)
            (rd.irstyp == 1 || rd.irgen4 != 3000) && xe(s, :rdin, 2231, rd.rrsfrn)
        elseif k == "RRJUMP"                # rd/rdin.f option 23 :2067-2100: TNJUMP(IDI) = field IDI when given
            xe(s, :rdin, 2301, r.name)
            for idi in 1:RD_ITOTRR
                r.present[idi] || continue
                rd.tnjump[idi] = r.values[idi]
                xe(s, :rdin, 2312, _RD_DISTYP[idi+1], rd.tnjump[idi])
            end
        elseif k == "RRMINK"                # rd/rdin.f option 24 :2102-2122: XMINKL(IDI) = field IDI when given
            for idi in 1:RD_ITOTRR
                r.present[idi] || continue
                rd.xminkl[idi] = r.values[idi]
                xe(s, :rdin, 2401, r.name, rd.xminkl[idi], _RD_DISTYP[idi+1])
            end
        elseif k == "PLREAD"                # rd/rdin.f option 26 :2139-2181
            rd_in_plread!(rd, s, r, kr)
        elseif k == "INFCOLO"               # rd/rdin.f option 29 :2213-2299
            rd_in_infcolo!(rd, s, r, kr)
        elseif k == "DNSCALC"               # rd/rdin.f option 33 :2510-2567
            rd_in_dnscalc!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "SDIRMULT"              # rd/rdin.f option 37 :2705-2736: SDNORM/SDISLP reset to 369/−0.0033, then fields
            lm = _rd_lmtric(s)
            rd.sdnorm = 369.0f0; rd.sdislp = -0.0033f0
            r.values[1] > 0f0 && (rd.sdnorm = lm ? r.values[1] / _RD_HAtoACR : r.values[1])
            r.present[2] && (rd.sdislp = lm ? r.values[2] * _RD_HAtoACR : r.values[2])
            lm ? xe(s, :rdin, 3701, r.name, rd.sdnorm / ACRE_TO_HA, rd.sdislp * ACRE_TO_HA) : xe(s, :rdin, 3701, r.name, rd.sdnorm, rd.sdislp)
        elseif k == "TIMEDEAD"              # rd/rdin.f option 38 :2738-2770: DEDAGE(1:5) — read only by RDPRIN (RRTREIN)
            for j in 1:5; r.present[j] && (rd.dedage[j] = Int32(trunc(Int, r.values[j]))); end
            xe(s, :rdin, _rd_lmtric(s) ? 3811 : 3801, r.name, rd.dedage[1:5])
        elseif k == "RRHOSTS"               # rd/rdin.f option 39 :2772-2875
            rd_in_rrhosts!(rd, s, r, kr)
        elseif k == "INOCLIFE"              # rd/rdin.f option 40 :2877-2958
            rd_in_inoclife!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "BBTYPE2"               # rd/rdin.f option 16 :1660-1753 (activity 2416)
            rd_in_bbtype2!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "WINDTHR"               # rd/rdin.f option 14 :1505-1528 (activity 2414)
            rd_in_windthr!(rd, s, r)
        elseif k == "PSTUMP"                # rd/rdin.f option 3 :481-536 (activity 2403)
            rd_in_pstump!(rd, s, r; lmtric = _rd_lmtric(s))
        elseif k == "STREAD"                # rd/rdin.f option 21 :1925-2033
            rd_in_stread!(rd, s, r)
        elseif uppercase(k) == "--RDV3--"
            # the reader upper-cases the card, the TABLE has '--RDv3--': FNDKEY misses it like any unknown name
            xnokey!(s, r, kr)
        elseif k == "CARRY"
            # rd/rdin.f option 2 :411-479 CARRY — every statement is commented out (GOTO 90): a no-op that reads nothing
        elseif k == "OPEN"                  # rd/rdin.f option 4 :538-556: blank fields ⇒ 24, 0, 3, 132, then base KEYOPN
            ro = KeywordRecord(r.name, r.raw, copy(r.fields), copy(r.values), copy(r.present), r.nfields, r.status, r.parms_field)
            for (j, dv) in ((1, 24f0), (2, 0f0), (3, 3f0), (4, 132f0))
                ro.present[j] || (ro.values[j] = dv; ro.present[j] = true)
            end
            kw_open!(s, ro, kr)
        elseif k == "RRTREIN"               # rd/rdin.f option 28 :2197-2211: RRTINV — initialize from the tree list
            rd.rrtinv = true
            xe(s, :rdin, 2856, r.name)
        elseif k == "PLOTINF"               # rd/rdin.f option 36 :2618-2703
            rd_in_plotinf!(rd, s, r, kr)
        elseif k == "BBOUT"                 # rd/rdin.f option 35 :2587-2616: IBBOUT = 999 ⇒ RDOAGM calls RDBOUT
            rd.ibbout = true; kr.rd_ibbout = true
            xe(s, :rdin, 3501, r.name)
        elseif k == "RRDOUT"                # rd/rdin.f option 12 :1395: IRDOUT = 1 ⇒ RDPR calls RDDOUT (rdpr.f:107) ⇒ DBSRD2
            rd.irdout = true
            xe(s, :rdin, 1201, r.name)
        elseif k == "RRECHO"                # rd/rdin.f option 20 :1910-1911: IRGEN(2) = unit (field 1 > 0), IRGEN(7) = 1
            (r.present[1] && r.values[1] > 0f0) && (rd.irgen2 = Int32(trunc(Int, r.values[1])))
            rd.irgen7 = true
            xe(s, :rdin, 2001, r.name, rd.irgen2)
        elseif k == "SMCOUT"                # rd/rdin.f option 34 :2576-2577: IMCOUT = 26, or field 1 when > 0
            rd.imcout = Int32(26)
            (r.present[1] && r.values[1] > 0f0) && (rd.imcout = Int32(trunc(Int, r.values[1])))
            kr.rd_imcout = rd.imcout
            xe(s, :rdin, 3401, r.name, rd.imcout)
        elseif k == "COMMENT"               # rd/rdin.f option 11 :1361-1387: echo records up to one starting with 'END '
            xe(s, :rdin, 1101, r.name)
            while !eof(kr.io)
                l = rpad(read_raw_line!(kr), 80)
                if uppercase(l[1:4]) == "END "
                    xe(s, :rdin, 1105, l[1:4]); break
                end
                xe(s, :rdin, 1106, first(l, 80))
            end
        else
            xnokey!(s, r, kr)                            # rdin.f:271-280 FNDKEY miss
        end
    end
    # RDIOUT writes to unit ISDOUT: the file an OPEN bound to it, else gfortran's implicit connection fort.<unit>
    rd.isd_path = rd.isdout > 0 ? get(kr.units, Int(rd.isdout), "fort.$(rd.isdout)") : ""
    rd.rrecho_path = rd.irgen2 > 0 ? get(kr.units, Int(rd.irgen2), "fort.$(rd.irgen2)") : ""
    rd.smc_path = rd.imcout > 0 ? get(kr.units, Int(rd.imcout), "fort.$(rd.imcout)") : ""
    return nothing
end

# OPNEW for an RD keyword: IDT = ARRAY(1) if given, else 1 (cycle 1); kept raw, resolved at OPFIND time (expn_date).
_rd_opnew!(rd::RootDiseaseState, s::StandState, r, iact::Int, prms::Vector{Float32}) =
    _rd_opnew!(rd, s, r.present[1] ? trunc(Int, r.values[1]) : 1, iact, prms)
_rd_opnew!(rd::RootDiseaseState, s::StandState, idt::Int, iact::Int, prms::Vector{Float32}) =
    (op_new!(s, idt, iact, prms); push!(rd.acts, (idt, iact, prms)); push!(rd.act_done, false); rd)

# rdin.f:162-184 DISTYP(0:ITOTRR) and RRJSP
const _RD_DISTYP = ("NON-HOST    ", "P-TYPE ANOS.", "S-TYPE ANOS.", "ARMILLARIA  ", "PHELLINUS   ")
const _RD_RRJSP = lpad.(("WHITE PINE", "WESTERN LARCH", "DOUGLAS-FIR", "GRAND FIR", "WESTERN HEMLOCK", "W. REDCEDAR", "LODGEPOLE PINE",
    "ENGELMANN SPRUCE", "SUBALPINE FIR", "PONDEROSA PINE", "MOUNTAIN HEMLOCK", "SUGAR PINE", "WHITE FIR", "INCENSE CEDAR", "RED FIR",
    "P. SILVER FIR", "OTHER SOFTWOOD", "OTHER HARDWOOD", "ASPEN", "BLUE SPRUCE", "CORKBARK FIR", "WHITEBARK PINE", "LIMBER PINE",
    "COTTONWOOD", "WHITE SPRUCE", "JUNIPER", "OTHER CONIFERS", "GIANT SEQUOIA", "BLACK OAK", "OTHER", "JEFFREY PINE", "TANOAK/CHINKAPIN",
    "PINYON PINE", "YELLOW CEDAR", "REDWOOD", "SUBALPINE LARCH", "KNOBCONE PINE", "PACIFIC YEW", "NOBLE FIR", "NON-HOST"), 16)

# The per-species tables of TTDMULT, INFMULT, INFKILL and INFCOLO: a line per disease type, then every species' value.
function _rd_echo_table(s::StandState, rd::RootDiseaseState, f1::Int, f2::Int, f3::Int, irmin::Int, irmax::Int, val)
    rpt_on(s) || return
    for idi in irmin:irmax
        xe(s, :rdin, f1, _RD_DISTYP[idi+1]); xe(s, :rdin, f2)
        for ksp in 1:nspecies(s.variant); b = Int(rd.irtspc[ksp]); xe(s, :rdin, f3, _RD_RRJSP[b], val(b, idi)); end
    end
    return
end

_kard3(f) = rpad(first(lstrip(f), 3), 3)                                    # KARD(I) of a field SPDECD could not decode
# The species of a BBTYPE card (rdin.f:1551-1580): KARD(2) and ISPC as the echo shows them; a bad species ⇒ message, the default host.
function _rd_bb_species!(s::StandState, r, typ::Int, prms::Vector{Float32})
    isp = Int(RD_RROBTS[typ]); dflt() = rpad(first(s.species.alpha[isp], 2), 3)
    r.present[2] || return dflt(), isp
    j = spdecd(s, r.fields[2]; kw = "BBTYPE$typ")
    (j !== nothing && 1 <= j <= nspecies(s.variant)) && (prms[1] = Float32(j); return spkard(s, r.fields[2], j), Int(j))
    xw(s, :rdin, 1510, j === nothing ? _kard3(r.fields[2]) : spkard(s, r.fields[2], j), something(j, -999))
    return dflt(), isp
end

# OPFIND: the not-yet-done activities `iact` dated in this cycle (cycle numbers 1..MAXCYC are cycles, other dates calendar
# years in the cycle whose window holds them), in date then scheduling order.
function _rd_opfind(rd::RootDiseaseState, s::StandState, iact::Int)
    icyc = Int(s.control.cycle) + 1
    due = Int[]
    @inbounds for (k, (idt, ia, _)) in enumerate(rd.acts)
        (rd.act_done[k] || ia != iact) && continue
        _ec_cycle_of(s, expn_date(s.control, idt)) == icyc && push!(due, k)
    end
    sort!(due; by = k -> (expn_date(s.control, rd.acts[k][1]), k))
    return due
end

# rd/rdin.f :308-407 SPREAD. Field 6 picks the disease (IPOINT, default MINRR; 0 ⇒ both annosus types), field 2 the
# model: 1 dynamic (IRSPTY 1), 2 dynamic-mean (IRSPTY 2), else static (IRSPTY 0) at fields 3/4 ft/yr (metric ×MTOFT);
# field 5 = NMONT, clamped to [0,50]. IRSPTY itself is set here, at read time; the 2401 activity (RDCNTL :158-170) later
# loads IRSPTY, RRRSET(MINRR), RRRSET(MAXRR) and NMONT from PRMS.
function rd_in_spread!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    v = r.values; pr = r.present
    ipoint = Int(rd.minrr)
    pr[6] && (ipoint = trunc(Int, v[6]))
    irmin = Int(rd.minrr); irmax = Int(rd.maxrr)
    if ipoint > 2
        irmin = ipoint; irmax = ipoint
    elseif ipoint == 0
        irmin = 1; irmax = 2
    end
    prms = Float32[rd.irspty, rd.rrrset[irmin], rd.rrrset[irmax], rd.nmont]
    pr[5] && (prms[4] = v[5])
    prms[4] < 0f0 && (prms[4] = 0f0)
    prms[4] > 50f0 && (prms[4] = 50f0)
    pr[2] && (prms[1] = v[2])
    a2 = pr[2] ? v[2] : 0f0
    idt = pr[1] ? trunc(Int, v[1]) : 1
    if a2 == 1f0
        rd.irspty = Int32(1)
        xe(s, :rdin, 101, r.name, idt, _ifix(prms[4]))
    elseif a2 == 2f0
        rd.irspty = Int32(2)
        xe(s, :rdin, 102, r.name, idt, _ifix(prms[4]))
    else
        rd.irspty = Int32(0)
        pr[3] && (prms[2] = lmtric ? v[3] * _RD_MtoFT : v[3])
        pr[4] && (prms[3] = lmtric ? v[4] * _RD_MtoFT : v[4])
        u = lmtric ? FT_TO_M : 1f0
        xe(s, :rdin, 100, r.name, idt)
        if irmin == irmax
            xe(s, :rdin, lmtric ? 113 : 103, _RD_DISTYP[irmin+1], prms[2] * u)
        elseif irmax == irmin + 1
            xe(s, :rdin, lmtric ? 114 : 104, _RD_DISTYP[irmin+1], prms[2] * u, _RD_DISTYP[irmax+1], prms[3] * u)
        end
    end
    _rd_opnew!(rd, s, r, 2401, prms)
    return nothing
end

# rd/rdin.f option 31 :2349-2388 SPORE: disease = INT(ARRAY(6)) (≠ 2 ⇒ 1); fields 2-5 = SPINF, SPDBH (metric ×CMTOIN),
# SPYTK, SPTRAN, defaulting to the current values; PRMS(5) = the disease.
function rd_in_spore!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    v = r.values; pr = r.present
    idi = trunc(Int, pr[6] ? v[6] : 0f0); idi != 2 && (idi = 1)
    prms = Float32[rd.spinf[idi], rd.spdbh[idi], rd.spytk[idi], rd.sptran[idi], idi]
    pr[2] && (prms[1] = v[2]); pr[3] && (prms[2] = v[3]); pr[4] && (prms[3] = v[4]); pr[5] && (prms[4] = v[5])
    (lmtric && pr[3]) && (prms[2] = v[3] * _RD_CMtoIN)
    _rd_opnew!(rd, s, r, 2431, prms)
    xe(s, :rdin, 3100, r.name, pr[1] ? trunc(Int, v[1]) : 1, prms[1], lmtric ? prms[2] * IN_TO_CM : prms[2], prms[3:5])
    return nothing
end

# rd/rdin.f option 30 :2301-2347 BORATE: ignored unless an annosus type is active; fields 2/3 = BOTRT, BODBH (metric
# ×CMTOIN), defaulting to the current values; sets LBORAX(1).
function rd_in_borate!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    (rd.minrr > 2 && rd.maxrr > 2) && (xw(s, :rdin, 3002); return nothing)
    v = r.values; pr = r.present
    prms = Float32[rd.botrt, rd.bodbh]
    pr[2] && (prms[1] = v[2]); pr[3] && (prms[2] = v[3])
    (lmtric && pr[3]) && (prms[2] = v[3] * _RD_CMtoIN)
    _rd_opnew!(rd, s, r, 2430, prms)
    xe(s, :rdin, 3010, r.name, pr[1] ? trunc(Int, v[1]) : 1, prms[1], lmtric ? prms[2] * IN_TO_CM : prms[2])
    rd.lborax[1] = true
    return nothing
end

# rd/rdin.f option 42 — RRTYPE: pick the active disease number(s) from ARRAY.
function rd_in_rrtype!(rd::RootDiseaseState, s::StandState, r)
    rd.lrtype = true
    minrr = 0; maxrr = 0
    @inbounds for idi in 1:min(RD_ITOTRR, length(r.values))
        if r.present[idi]
            ipoint = trunc(Int, r.values[idi])
            (ipoint < minrr || minrr == 0) && (minrr = ipoint)
            ipoint > maxrr && (maxrr = ipoint)
        end
    end
    minrr <= 0 && (minrr = 1)
    minrr = clamp(minrr, 1, RD_ITOTRR)
    maxrr = clamp(maxrr, 1, RD_ITOTRR)
    maxrr < minrr && (maxrr = minrr)
    # only one disease type modeled at a time, except the P+S annosus pair (1,2)
    if maxrr != minrr && minrr != 1 && maxrr != 2                  # rdin.f:3022: 1 with 3 or 4 passes, and IRRSP runs over 1..3/4
        maxrr = minrr
        xw(s, :rdin, 4209)
    end
    rd.minrr = Int32(minrr)
    rd.maxrr = Int32(maxrr)
    if minrr == maxrr
        xe(s, :rdin, 4210, r.name, _RD_DISTYP[minrr+1])
    elseif maxrr == minrr + 1
        xe(s, :rdin, 4215, r.name, _RD_DISTYP[minrr+1], _RD_DISTYP[maxrr+1])
    end
    return nothing
end

# rd/rdin.f option 5 — RRINIT: manual center-init. Fields (ARRAY):
#   1 = center-placement flag (<1 ⇒ random), 2 = #centers, 3 = infected TPA/acre,
#   4 = uninfected TPA/acre, 5 = proportion roots infected, 6 = disease area acres,
#   7 = disease type (else MINRR).
# rdinit.f:728-731: LMTRIC = VARACD 'BC' or 'ON' — the metric builds read the RD keyword fields in metric units
# (ha, trees/ha, m) and rdin.f converts them to the imperial internals (the same flag rdpr.f uses for the metric report).
_rd_lmtric(s::StandState) = (s.variant isa BritishColumbia) || (s.variant isa Ontario)

function rd_in_rrinit!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader; lmtric::Bool = false)
    v = r.values; pr = r.present
    idi = pr[7] ? clamp(trunc(Int, v[7]), 1, RD_ITOTRR) : Int(rd.minrr)
    rd.rrman = true
    ln(n, list...) = xe(s, :rdin, n, list...)
    pr[2] && (rd.ncents[idi] = Int32(trunc(Int, v[2])))
    assigned = v[1] >= 1f0
    if v[2] > 100f0
        xw(s, :rdin, assigned ? 503 : 521); rd.ncents[idi] = Int32(100)
    end
    nc = Int(rd.ncents[idi])
    if assigned                                             # rdin.f:591-634: a (3F7.1) record per center: X, Y, radius
        for ic in 1:nc
            line = rpad(eof(kr.io) ? "" : readline(kr.io), 21)
            for k in 1:3; rd.pcents[idi, ic, k] = _rd_fread(line[7k-6:7k], 1) * (lmtric ? _RD_MtoFT : 1f0); end
            for k in 1:2
                rd.pcents[idi, ic, k] <= rd.dimen && continue
                xw(s, :rdin, k == 1 ? 507 : 508, ic, rd.dimen); rd.pcents[idi, ic, k] = rd.dimen
            end
        end
        rd.parea[idi] = -1f0; rd.lparea[idi] = true; rd.ipcflg[idi] = Int32(1)
    else
        if pr[6]
            rd.parea[idi] = lmtric ? v[6] * _RD_HAtoACR : v[6]   # rdin.f:651-655
            rd.lparea[idi] = true
        end
        rd.ipcflg[idi] = Int32(0)
        (nc == 1 && rd.parea[idi] == rd.sarea) && (rd.lonect[idi] = Int32(1))
    end
    # rdin.f:670-679: PRKILL/PRUN only when BOTH fields are given (LINIT); metric trees/ha ÷ HAtoACR.
    linit = pr[3] && pr[4]; f = lmtric ? _RD_HAtoACR : 1f0
    if linit
        v[3] >= 0f0 && (rd.prkill[idi] = lmtric ? v[3] / f : v[3])
        v[4] >= 0f0 && (rd.prun[idi]   = lmtric ? v[4] / f : v[4])
    end
    (pr[5] && 0f0 <= v[5] <= 1f0) && (rd.rrincs[idi] = v[5])
    ln(assigned ? 551 : 541, r.name, _RD_DISTYP[idi+1])
    if linit
        lmtric ? ln(572, nc, rd.prkill[idi] / ACRE_TO_HA, rd.prun[idi] / ACRE_TO_HA) : ln(542, nc, rd.prkill[idi], rd.prun[idi])
    else
        ln(543, nc); ln(lmtric ? 575 : 576)
        (pr[3] || pr[4]) && (assigned ? ln(544) : xw(s, :rdin, 544))
    end
    if assigned
        ln(552, rd.rrincs[idi]); ln(553); ln(554)
        for ic in 1:nc; ln(555, rd.pcents[idi, ic, :] .* (lmtric ? FT_TO_M : 1f0)); end
    else
        if rd.parea[idi] < 0f0
            ln(571, rd.rrincs[idi])
        else
            lmtric ? ln(585, rd.rrincs[idi], rd.parea[idi] * ACRE_TO_HA) : ln(545, rd.rrincs[idi], rd.parea[idi])
        end
        rd.lonect[idi] == 1 && ln(547)
    end
    return nothing
end

# rd/rdin.f option 10 — SAREA: stand area (acres). DIMEN = sqrt(SAREA)*208.7.
function rd_in_sarea!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    if r.present[1] && r.values[1] > 0.0f0
        rd.sarea = lmtric ? Float32(r.values[1]) * _RD_HAtoACR : Float32(r.values[1])   # rdin.f:1344-1345 (ha → acres)
        rd.dimen = sqrt(rd.sarea) * 208.7f0
        lmtric ? xe(s, :rdin, 1012, r.name, rd.sarea * ACRE_TO_HA) : xe(s, :rdin, 1002, r.name, rd.sarea)
    else
        lmtric ? xw(s, :rdin, 1011, rd.sarea * ACRE_TO_HA) : xw(s, :rdin, 1001, rd.sarea)
    end
    return nothing
end

# rd/rdin.f option 9 — END: defaults not-set patch areas and finalizes LONECT.
# (The default bark beetles are enabled via lbbon.)
function rd_in_end!(rd::RootDiseaseState, s::StandState, r)
    xe(s, :rdin, 901, r.name)
    if !(rd.rrtinv || rd.rrman)                         # rdin.f:1133-1141 neither init method ⇒ GOTO 9000 (RD not activated)
        xw(s, :rdin, 905); errgro!(s, 4); return nothing
    end
    rd.lrtype || xw(s, :rdin, 907)
    # rdin.f:1157-1247: no bark beetle scheduled (IDOBB ≤ 0) and no BBCLEAR ⇒ OPNEW types 1, 3 and 4 in cycle 1 with the
    # RROB* defaults (type 4's PRMS(6:8) = 0.3, 0.15, 0.01), every one repeating (ONLY1X 0).
    if rd.idobb <= 0 && rd.lbbon
        lm = _rd_lmtric(s)
        xw(s, :rdin, 911)
        m(p) = lm ? Float32[p[1]; p[2] * IN_TO_CM; p[3] / ACRE_TO_HA; p[4:end]] : p
        p = Float32[RD_RROBTS[1], RD_RROBSC[1], RD_RROBOL[1], RD_RROBMR[1], 0]
        rd.idobb += Int32(1); _rd_opnew!(rd, s, 1, 2415, p); xe(s, :rdin, lm ? 952 : 912, m(p)[1:4])
        p = Float32[RD_RROBTS[3], RD_RROBSC[3], RD_RROBOL[3], RD_RROBMR[3], RD_RROBRD[3], 0]
        rd.idobb += Int32(1); _rd_opnew!(rd, s, 1, 2417, p); xe(s, :rdin, lm ? 954 : 914, m(p)[1:5])
        p = Float32[RD_RROBTS[4], RD_RROBSC[4], RD_RROBOL[4], RD_RROBMR[4], RD_RROBRD[4], 0.3, 0.15, 0.01, 0]
        rd.idobb += Int32(1); _rd_opnew!(rd, s, 1, 2432, p); xe(s, :rdin, lm ? 956 : 916, m(p)[1:8])
    end
    rd.bb2go && !rd.wingo && xw(s, :rdin, 920)
    rd.idobb > 3 * nspecies(s.variant) && xw(s, :rdin, 919)
    rd.reingo && !rd.bb1go && xw(s, :rdin, 921)
    @inbounds for idi in Int(rd.minrr):Int(rd.maxrr)
        rd.lparea[idi] || (rd.parea[idi] = 0.25f0 * rd.sarea)
        if rd.lonect[idi] == 0 && rd.ncents[idi] == 1 && rd.parea[idi] == rd.sarea
            rd.lonect[idi] = Int32(1)
            rpt_echo(s) && rpt(s, "(' ')"); xe(s, :rdin, 547)
        end
    end
    return nothing
end

# ----------------------------------------------------------------------------------------------------------------------
# The rd/rdin.f table / model-option keywords. IRMIN..IRMAX = the disease types a keyword changes: MINRR..MAXRR as RRTYPE
# left them when the keyword is read, or the one type the keyword names (a type > ITOTRR ⇒ message, all active types).
# Species fields go through SPDECD (one species / 0 = all, read from a supplemental list-directed record / else ignored).
# ----------------------------------------------------------------------------------------------------------------------

# (The records RDIN reads itself do not count in IRECNT, except COMMENT's.)
# A list-directed READ (IREAD,*) of `n` values (rdin.f TTDMULT/INFMULT/INFKILL/INFCOLO/RRHOSTS supplemental records):
# values separated by blanks or commas, continued onto further records until `n` are read; `r*v` repeats v r times, an
# empty value (`,,` or `r*`) leaves that element unchanged (`nothing`), `/` ends the read.
function _rd_listread!(kr::KeywordReader, n::Int)
    out = Union{Nothing,Float64}[]
    while length(out) < n && !eof(kr.io)
        line = readline(kr.io)
        stop = false
        i = 1; L = length(line); lastsep_comma = true          # a leading comma is a null value
        chars = collect(line)
        while i <= L && length(out) < n
            c = chars[i]
            if c == ' ' || c == '\t'
                i += 1; continue
            elseif c == ','
                lastsep_comma && push!(out, nothing)
                lastsep_comma = true; i += 1; continue
            elseif c == '/'
                stop = true; break
            end
            j = i
            while j <= L && !(chars[j] in (' ', '\t', ',', '/')); j += 1; end
            tok = String(chars[i:j-1]); i = j
            k = findfirst('*', tok)
            if k === nothing
                push!(out, something(tryparse(Float64, replace(tok, r"[dD]" => "e")), 0.0))
            else
                r = something(tryparse(Int, tok[1:k-1]), 1); v = tok[k+1:end]
                val = isempty(v) ? nothing : something(tryparse(Float64, replace(v, r"[dD]" => "e")), 0.0)
                for _ in 1:r; length(out) < n && push!(out, val); end
            end
            # a separator comma directly after this value is not a null
            while i <= L && (chars[i] == ' ' || chars[i] == '\t'); i += 1; end
            if i <= L && chars[i] == ','
                i += 1
            end
            lastsep_comma = false
            # the next comma (after blanks) with no value in between is a null
            while i <= L && (chars[i] == ' ' || chars[i] == '\t'); i += 1; end
            (i <= L && chars[i] == ',') && (lastsep_comma = true)
        end
        stop && break
    end
    while length(out) < n; push!(out, nothing); end
    return out
end

# IRMIN..IRMAX for a keyword whose disease-type field is `v`/`present` (rdin.f TTDMULT :823-848, INFMULT, INFKILL, INFCOLO,
# INOCLIFE): IPOINT = INT(field) when given; INT(field) > ITOTRR ⇒ message + IPOINT 0; IPOINT > 0 ⇒ that type only.
function _rd_irange(rd::RootDiseaseState, present::Bool, v::Float32, msg = () -> nothing)
    ipoint = present ? trunc(Int, v) : 0
    trunc(Int, v) > RD_ITOTRR && (ipoint = 0; msg())
    ipoint > 0 ? (ipoint, ipoint) : (Int(rd.minrr), Int(rd.maxrr))
end

# rdin.f option 6 TTDMULT :809-936: field 1 blank ⇒ report only. Field 1 > 0 ⇒ IRGEN(8) = that year and the HABFAC(·,·,2)
# table (used from IRGEN(8) on, rdtreg.f:99) is changed, else HABFAC(·,·,1). Field 3 one species ⇒ field 4; 0 ⇒ MAXSP
# values from the next record(s) for IRMIN, copied to IRMIN+1..IRMAX; other ⇒ keyword ignored.
function rd_in_ttdmult!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader)
    function echo(irmin, irmax)
        xe(s, :rdin, 620, r.name); xe(s, :rdin, 621); xe(s, :rdin, 622); xe(s, :rdin, 623); xe(s, :rdin, 624)
        _rd_echo_table(s, rd, 680, 681, 631, irmin, irmax, (b, i) -> rd.habfac[b, i, 1])
        rd.irgen8 == 3000 && return
        xe(s, :rdin, 641, rd.irgen8); xe(s, :rdin, 623); xe(s, :rdin, 624)
        _rd_echo_table(s, rd, 680, 681, 631, irmin, irmax, (b, i) -> rd.habfac[b, i, 2])
        return
    end
    r.present[1] || (echo(Int(rd.minrr), Int(rd.maxrr)); return nothing)
    r.values[1] > 0f0 && (rd.irgen8 = Int32(trunc(Int, r.values[1])))
    ihb = rd.irgen8 != 3000 ? 2 : 1
    irmin, irmax = _rd_irange(rd, r.present[2], r.values[2], () -> (xw(s, :rdin, 602); xw(s, :rdin, 603)))
    isp = spdecd(s, length(r.fields) >= 3 ? r.fields[3] : ""; kw = "TTDMULT")
    (isp === nothing || isp < 0) && (xw(s, :rdin, 610, r.name); return nothing)
    irt = rd.irtspc; nsp = nspecies(s.variant)
    if 1 <= isp <= nsp
        for idi in irmin:irmax; rd.habfac[irt[isp], idi, ihb] = r.values[4]; end
    elseif isp == 0
        vals = _rd_listread!(kr, nsp)
        for ksp in 1:nsp; vals[ksp] === nothing || (rd.habfac[irt[ksp], irmin, ihb] = Float32(vals[ksp])); end
        for idi in irmin+1:irmax, ksp in 1:nsp
            rd.habfac[irt[ksp], idi, ihb] = rd.habfac[irt[ksp], irmin, ihb]
        end
    end
    echo(irmin, irmax)
    return nothing
end

# rdin.f option 7 INFMULT :938-1078: as TTDMULT, field 1 > 0 ⇒ IRGEN(9). Undated (IRGEN(9) = 3000) the value replaces
# PNINF; dated, SSSFAC = value / PNINF and RDTREG multiplies PNINF by SSSFAC in IRGEN(9) (rdtreg.f:100-106). The all-
# species read then divides SSSFAC by PNINF for every type IRMIN..IRMAX (also when undated: SSSFAC 1 ⇒ 1/PNINF).
function rd_in_infmult!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader)
    function echo(irmin, irmax)
        xe(s, :rdin, 721, r.name); xe(s, :rdin, 722); xe(s, :rdin, 723)
        _rd_echo_table(s, rd, 780, 781, 725, irmin, irmax, (b, i) -> rd.pninf[b, i])
        rd.irgen9 == 3000 && return
        xe(s, :rdin, 726, rd.irgen9); xe(s, :rdin, 722); xe(s, :rdin, 723)
        _rd_echo_table(s, rd, 780, 781, 725, irmin, irmax, (b, i) -> rd.pninf[b, i] * rd.sssfac[b, i])
        return
    end
    r.present[1] || (echo(Int(rd.minrr), Int(rd.maxrr)); return nothing)
    r.values[1] > 0f0 && (rd.irgen9 = Int32(trunc(Int, r.values[1])))
    irmin, irmax = _rd_irange(rd, r.present[2], r.values[2], () -> (xw(s, :rdin, 702); xw(s, :rdin, 703)))
    isp = spdecd(s, length(r.fields) >= 3 ? r.fields[3] : ""; kw = "INFMULT")
    (isp === nothing || isp < 0) && (xw(s, :rdin, 610, r.name); return nothing)
    irt = rd.irtspc; nsp = nspecies(s.variant); undated = rd.irgen9 == 3000
    if 1 <= isp <= nsp
        b = irt[isp]
        for idi in irmin:irmax
            if undated
                rd.pninf[b, idi] = r.values[4]
            else
                rd.sssfac[b, idi] = r.values[4] / rd.pninf[b, idi]
            end
        end
    elseif isp == 0
        vals = _rd_listread!(kr, nsp)
        tab = undated ? rd.pninf : rd.sssfac
        for ksp in 1:nsp; vals[ksp] === nothing || (tab[irt[ksp], irmin] = Float32(vals[ksp])); end
        for idi in irmin:irmax, ksp in 1:nsp
            b = irt[ksp]
            idi > irmin && (tab[b, idi] = tab[b, irmin])
            rd.pninf[b, idi] > 0f0 && (rd.sssfac[b, idi] = rd.sssfac[b, idi] / rd.pninf[b, idi])
        end
    end
    echo(irmin, irmax)
    return nothing
end

# rdin.f option 13 INFKILL :1403-1495: field 2 blank ⇒ report only; field 1 the disease type; field 2 species (SPDECD):
# one species ⇒ PKILLS = field 3 when given; 0 ⇒ MAXSP values (supplemental) for IRMIN, copied to the other types.
function rd_in_infkill!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader)
    function echo(irmin, irmax)
        xe(s, :rdin, 1331, r.name); xe(s, :rdin, 1332); xe(s, :rdin, 1333)
        _rd_echo_table(s, rd, 1365, 1366, 1335, irmin, irmax, (b, i) -> rd.pkills[b, i])
    end
    r.present[2] || (echo(Int(rd.minrr), Int(rd.maxrr)); return nothing)
    irmin, irmax = _rd_irange(rd, r.present[1], r.values[1], () -> (xw(s, :rdin, 1302, RD_ITOTRR, r.values[1]); xw(s, :rdin, 1303)))
    isp = spdecd(s, r.fields[2]; kw = "INFKILL")
    (isp === nothing || isp < 0) && (xw(s, :rdin, 610, r.name); return nothing)
    irt = rd.irtspc; nsp = nspecies(s.variant)
    if 1 <= isp <= nsp
        r.present[3] && for idi in irmin:irmax; rd.pkills[irt[isp], idi] = r.values[3]; end
    elseif isp == 0
        vals = _rd_listread!(kr, nsp)
        for ksp in 1:nsp; vals[ksp] === nothing || (rd.pkills[irt[ksp], irmin] = Float32(vals[ksp])); end
        for idi in irmin+1:irmax, ksp in 1:nsp; rd.pkills[irt[ksp], idi] = rd.pkills[irt[ksp], irmin]; end
    end
    echo(irmin, irmax)
    return nothing
end

# rdin.f option 29 INFCOLO :2213-2299: field 1 blank ⇒ report only; field 3 the disease type; field 1 species: one species
# ⇒ PCOLO = field 2 when given; ANY other SPDECD result (0, a group, invalid) ⇒ MAXSP values (supplemental) for IRMIN.
function rd_in_infcolo!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader)
    function echo(irmin, irmax)
        xe(s, :rdin, 2931, r.name); xe(s, :rdin, 2932); xe(s, :rdin, 2933)
        _rd_echo_table(s, rd, 2971, 2972, 2935, irmin, irmax, (b, i) -> rd.pcolo[b, i])
    end
    r.present[1] || (echo(Int(rd.minrr), Int(rd.maxrr)); return nothing)
    irmin, irmax = _rd_irange(rd, r.present[3], r.values[3], () -> xw(s, :rdin, 2960, r.name, r.values[3], RD_ITOTRR))
    isp = something(spdecd(s, r.fields[1]; kw = "INFCOLO"), -999)
    irt = rd.irtspc; nsp = nspecies(s.variant)
    if 1 <= isp <= nsp
        r.present[2] && for idi in irmin:irmax; rd.pcolo[irt[isp], idi] = r.values[2]; end
    else
        vals = _rd_listread!(kr, nsp)
        for ksp in 1:nsp; vals[ksp] === nothing || (rd.pcolo[irt[ksp], irmin] = Float32(vals[ksp])); end
        for idi in irmin+1:irmax, ksp in 1:nsp; rd.pcolo[irt[ksp], idi] = rd.pcolo[irt[ksp], irmin]; end
    end
    echo(irmin, irmax)
    return nothing
end

# rdin.f option 39 RRHOSTS :2772-2875: field 1 blank ⇒ report only. One species: field 2 = its annosus type (blank ⇒ 1);
# outside 0..ITOTRR ⇒ message, unchanged; else IDITYP = type only while MAXRR < 3. Species 0 ⇒ MAXSP integers from the
# next record(s), each valid one (0..ITOTRR) stored whatever MAXRR is. Other species codes ⇒ keyword ignored.
function rd_in_rrhosts!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader)
    irt = rd.irtspc; nsp = nspecies(s.variant)
    if r.present[1]
        isp = something(spdecd(s, r.fields[1]; kw = "RRHOSTS"), -999)
        if 1 <= isp <= nsp
            idi = r.present[2] ? trunc(Int, r.values[2]) : 1; b = Int(irt[isp])
            if 0 <= idi <= RD_ITOTRR
                rd.maxrr < 3 && (rd.idityp[b] = Int32(idi))
            else
                xw(s, :rdin, 3965, _RD_RRJSP[b], idi)
                d = rd.maxrr < 3 ? Int(rd.idityp[b]) : Int(rd.maxrr)
                xw(s, :rdin, 3966, d, _RD_DISTYP[d+1])
            end
        elseif isp == 0
            vals = _rd_listread!(kr, nsp)
            for ksp in 1:nsp
                val = vals[ksp]; val === nothing && continue
                idi = trunc(Int, val); b = Int(irt[ksp])
                if 0 <= idi <= RD_ITOTRR
                    rd.idityp[b] = Int32(idi)
                else
                    xw(s, :rdin, 3965, _RD_RRJSP[b], idi)
                    xw(s, :rdin, 3966, rd.idityp[b], _RD_DISTYP[rd.idityp[b]+1])
                end
            end
        else                                                            # KARD(1) and ARRAY(1) as SPDECD left them
            xw(s, :rdin, 3961, r.name, isp == -999 ? _kard3(r.fields[1]) : spkard(s, r.fields[1], isp),
               isp == -999 ? _ifix(_raw_field(r, 1)) : isp)
        end
    end
    if rpt_on(s)
        xe(s, :rdin, 3971, r.name); xe(s, :rdin, 3972); xe(s, :rdin, 3973)
        for ksp in 1:nsp
            b = Int(irt[ksp]); xe(s, :rdin, 3975, _RD_RRJSP[b], _RD_DISTYP[(rd.maxrr < 3 ? Int(rd.idityp[b]) : Int(rd.maxrr))+1])
        end
    end
    return nothing
end

# rdin.f option 40 INOCLIFE :2877-2958: field 7 the disease type; fields 1-6 = DECFN(·,1,1), DECFN(·,2,1), RSITFN(·,1),
# RSITFN(·,2), YRSITF(·,1,1), YRSITF(·,2,1) when given, fields 1, 2, 5, 6 also to the DBH > 12 class (·,·,2). Metric
# builds convert: ×MTOFT, ×MTOFT/CMTOIN, ÷CMTOIN.
function rd_in_inoclife!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    irmin, irmax = _rd_irange(rd, r.present[7], r.values[7], () -> (xw(s, :rdin, 4010); xw(s, :rdin, 4020)))
    v = r.values; pr = r.present
    a2 = lmtric ? v[2] * _RD_MtoFT : v[2]
    a3 = lmtric ? v[3] * _RD_MtoFT / _RD_CMtoIN : v[3]
    a4 = lmtric ? v[4] * _RD_MtoFT : v[4]
    a5 = lmtric ? v[5] / _RD_CMtoIN : v[5]
    a6 = lmtric ? v[6] * _RD_MtoFT : v[6]
    for idi in irmin:irmax
        pr[1] && (rd.decfn[idi, 1, 1] = v[1]; rd.decfn[idi, 1, 2] = v[1])
        pr[2] && (rd.decfn[idi, 2, 1] = a2; rd.decfn[idi, 2, 2] = a2)
        pr[3] && (rd.rsitfn[idi, 1] = a3)
        pr[4] && (rd.rsitfn[idi, 2] = a4)
        pr[5] && (rd.yrsitf[idi, 1, 1] = a5; rd.yrsitf[idi, 1, 2] = a5)
        pr[6] && (rd.yrsitf[idi, 2, 1] = a6; rd.yrsitf[idi, 2, 2] = a6)
    end
    for idi in irmin:irmax
        e = Float32[rd.decfn[idi, 1, 2], rd.decfn[idi, 2, 2], rd.rsitfn[idi, 1], rd.rsitfn[idi, 2], rd.yrsitf[idi, 1, 2], rd.yrsitf[idi, 2, 2]]
        lmtric && (e = Float32[e[1], e[2] * FT_TO_M, e[3] * FT_TO_M / IN_TO_CM, e[4] * FT_TO_M, e[5] / CM_TO_IN, e[6] * FT_TO_M])
        xe(s, :rdin, 4050, r.name, _RD_DISTYP[idi+1], e)
    end
    return nothing
end

# rdin.f option 26 PLREAD :2139-2181: field 1 the disease type (blank ⇒ MINRR); LONECT = 2; diseased sub-plot ids are read
# list-directed, one READ per id (the rest of each record is skipped), until −999. RDSETP counts the non-zero ids (NDPLTS).
function rd_in_plread!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader)
    idi = r.present[1] ? trunc(Int, r.values[1]) : Int(rd.minrr)
    rd.lonect[idi] = Int32(2)
    k = 0
    while !eof(kr.io)
        v = _rd_listread!(kr, 1)[1]
        id = v === nothing ? 0 : trunc(Int, v)
        id == -999 && break
        k += 1
        k <= 50 && (rd.irdplt[idi, k] = Int32(id))
    end
    p = rd.irdplt[idi, 1:min(k, 50)]
    xe(s, :rdin, 2611, r.name, _RD_DISTYP[idi+1], p[1:min(k, 25)])
    k > 25 && (xe(s, :rdin, 2612); xe(s, :rdin, 2613, p[26:end]))
    return nothing
end

# DNSCALC, rdin.f option 33 :2510-2567: REINGO; fields 1-3 (when given) set REINEK(1:3), each then 0 or 1 (method SDI /
# outside-patch space / living + dead); field 4 the SDI slope when given and in [−2.5, −0.5] (metric ÷HAtoACR÷CMTOIN).
function rd_in_dnscalc!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    for i in 1:3
        r.present[i] && (rd.reinek[i] = r.values[i])
        rd.reinek[i] != 0f0 && (rd.reinek[i] = 1f0)
    end
    a4 = lmtric ? (r.values[4] / _RD_HAtoACR) / _RD_CMtoIN : r.values[4]
    (r.present[4] && a4 <= -0.5f0 && a4 >= -2.5f0) && (rd.reinek[4] = a4)
    q = rd.reinek; rd.reingo = true
    xe(s, :rdin, 3302, r.name)
    xe(s, :rdin, 3303, q[1] == 0f0 ? "TREES/ACRE" : "REINEKE STAND DENSITY INDEX (SDI)")
    xe(s, :rdin, 3303, q[2] == 0f0 ? "ENTIRE STAND" : "ONLY CLEAN (OUTSIDE DISEASE PATCHES)")
    xe(s, :rdin, 3303, q[3] == 0f0 ? "ONLY LIVING TREES" : "ALL TREES (LIVING AND STANDING DEAD)")
    q[1] != 0f0 && xe(s, :rdin, 3306, lmtric ? (q[4] / ACRE_TO_HA) / IN_TO_CM : q[4])
    return nothing
end

# rdin.f option 16 BBTYPE2 :1660-1753 (activity 2416): as BBTYPE1 — PRMS = (host, min DBH, min windthrown stems/acre,
# mortality, ONLY1X) defaulting to RROB*(2); field 5 mortality, 6 once, 3/4 DBH and threshold (metric ×CMTOIN, ÷HAtoACR).
function rd_in_bbtype2!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    v = r.values; pr = r.present
    idt = pr[1] ? trunc(Int, v[1]) : 1
    prms = Float32[RD_RROBTS[2], RD_RROBSC[2], RD_RROBOL[2], RD_RROBMR[2], 0]
    rd.idobb += Int32(1)
    rd.bb2go = true
    kd, isp = _rd_bb_species!(s, r, 2, prms)
    pr[5] && (prms[4] = v[5]); pr[6] && (prms[5] = v[6])
    pr[3] && (prms[2] = lmtric ? v[3] * _RD_CMtoIN : v[3])
    pr[4] && (prms[3] = lmtric ? v[4] / _RD_HAtoACR : v[4])
    _rd_opnew!(rd, s, idt, 2416, prms)
    xe(s, :rdin, lmtric ? 1611 : 1601, r.name, idt, kd, isp, lmtric ? prms[2] * IN_TO_CM : prms[2],
       lmtric ? prms[3] / ACRE_TO_HA : prms[3], prms[4])
    xe(s, :rdin, prms[5] == 1f0 ? 1560 : 1570)
    return nothing
end

# rdin.f option 14 WINDTHR :1505-1528 (activity 2414): PRMS = (proportion of eligible stems windthrown [ROWIND = 0],
# minimum windthrown stems/acre for the event [ROWMIN = 0]); field 1 the date (blank ⇒ cycle 1).
function rd_in_windthr!(rd::RootDiseaseState, s::StandState, r)
    v = r.values; pr = r.present
    idt = pr[1] ? trunc(Int, v[1]) : 1
    prms = Float32[0, 0]
    pr[2] && (prms[1] = v[2]); pr[3] && (prms[2] = v[3])
    rd.wingo = true
    _rd_opnew!(rd, s, idt, 2414, prms)
    xe(s, :rdin, 1401, r.name, idt, prms)
    return nothing
end

# rdin.f option 3 PSTUMP :481-536 (activity 2403): PRMS = (stump-pushing efficiency [PPUSH = 1], minimum stump DBH
# [PRREM = 0]); field 2 replaces the efficiency only when in (0, 1], field 3 the DBH only when in (0, 999] (metric ×CMTOIN).
# The activity is scheduled even when field 2 is out of bounds (message only).
function rd_in_pstump!(rd::RootDiseaseState, s::StandState, r; lmtric::Bool = false)
    v = r.values; pr = r.present
    idt = pr[1] ? trunc(Int, v[1]) : 1
    prms = Float32[1, 0]
    (v[2] <= 1f0 && v[2] > 0f0) && (prms[1] = v[2])
    (v[3] > 0f0 && v[3] <= 999f0) && (prms[2] = lmtric ? v[3] * _RD_CMtoIN : v[3])
    _rd_opnew!(rd, s, idt, 2403, prms)
    if v[2] <= 1f0 && v[2] > 0f0
        xe(s, :rdin, lmtric ? 304 : 303, r.name, idt, prms[1], lmtric ? prms[2] * IN_TO_CM : prms[2])
    else
        xw(s, :rdin, 302, r.name, v[2], 1f0)
    end
    return nothing
end

# rdin.f option 21 STREAD :1925-2033: one stump class of inventory stumps. Fields 1-4 must all be given (else ignored);
# field 1 species (SPDECD, must be one species), 2 the stump class 1-5, 3 stumps/acre ≥ 0, 4 the disease type 1..ITOTRR,
# 5 years since death ≥ 0 (blank 0). Sets IRGEN(3) = 1 (first) and IRRSP = the type. The stump: DIAM = STCUT(ISL) + 6,
# root radius RDROOT(ISPC, DIAM, …, HT 0) = EFFECT·RSLOP·PROOT·DIAM/12 (DIAM ≥ 6 > 3.5), added by RDSTP with ISTFLG = 1
# (type IRRSP) to class (IRRSP, ISPS, ISL, max(1,ISTEP)); JRAGED(…, ISL, 1) = −JAGE when JAGE ≠ IYEAR (0 before the run).
# The driver (stump arrays) is built at RDSETP, so the stump is kept as a pending RDSTP and replayed there in order.
function rd_in_stread!(rd::RootDiseaseState, s::StandState, r)
    all(i -> r.present[i], 1:4) || (xw(s, :rdin, 2101); return nothing)
    isp = something(spdecd(s, r.fields[1]; kw = "STREAD"), -999)
    kd = isp == -999 ? _kard3(r.fields[1]) : spkard(s, r.fields[1], isp)
    (1 <= isp <= nspecies(s.variant)) || (xw(s, :rdin, 2102, kd, isp); return nothing)
    isl = trunc(Int, r.values[2]); (1 <= isl <= 5) || (xw(s, :rdin, 2103, isl); return nothing)
    den = r.values[3]; den < 0f0 && (xw(s, :rdin, 2104, den); return nothing)
    irrsp = trunc(Int, r.values[4]); (1 <= irrsp <= RD_ITOTRR) || (xw(s, :rdin, 2105, irrsp); return nothing)
    jage = r.present[5] ? trunc(Int, r.values[5]) : 0
    jage < 0 && (xw(s, :rdin, 2106, jage); return nothing)
    xe(s, :rdin, 2131, r.name, kd, isp, isl, den, _RD_DISTYP[irrsp+1], jage)
    rd.irrsp = Int32(irrsp)
    base = Int(rd.irtspc[isp])
    diam = rd.stcut[isl] + 6.0f0
    # RDROOT: SDINEW from the cycle-start OLDTPA/GROSPC/ORMSQD — not yet set while keywords are read ⇒ EFFECT = 1
    rtd = 1.0f0 * RD_RSLOP[base] * RD_PROOT * diam / 12.0f0
    push!(rd.stread_pend, (irrsp, Int(RD_ISPS[base]), isl, max(1, Int(rd.istep)), den, diam,
                           rtd * rd.pcolo[base, irrsp], jage != 0 ? Int32(-jage) : typemin(Int32)))
    return nothing
end

# Replay the pending STREAD stumps into a freshly built driver (RDSTP arithmetic, then the JRAGED override).
function _rd_apply_stread!(rd::RootDiseaseState, d)
    @inbounds for (idi, is, isl, ist, den, diam, rotd, jr) in rd.stread_pend
        if den > 0f0
            old = d.probda[idi, is, isl, ist]; tst = old + den
            d.dbhda[idi, is, isl, ist]  = ((d.dbhda[idi, is, isl, ist] * old) + (diam * den)) / tst
            d.rootda[idi, is, isl, ist] = ((d.rootda[idi, is, isl, ist] * old) + (rotd * den)) / tst
            d.probda[idi, is, isl, ist] = old + den
        end
        jr != typemin(Int32) && (d.jraged[idi, is, isl, 1] = jr)
    end
    return
end

# rd/rdpush.f (RDTREG, after RDOAGM/RDTIM, before RDCNTL): the LAST PSTUMP activity due this cycle (OPGET(NTODO)) is done
# and removes the proportion PRMS(1) of every stump class of DBH ≥ PRMS(2); an emptied class is cleared.
function rd_push!(rd::RootDiseaseState, s::StandState, d)
    due = _rd_opfind(rd, s, 2403)
    isempty(due) && return
    k = due[end]; _rd_done!(rd, s, k)
    pr = rd.acts[k][3]; prop = pr[1]; diam = pr[2]
    @inbounds for idi in Int(rd.minrr):Int(rd.maxrr), i in 1:2, j in 1:5, k2 in 1:Int(rd.istep)
        d.dbhda[idi, i, j, k2] >= diam && (d.probda[idi, i, j, k2] = d.probda[idi, i, j, k2] * (1 - prop))
        d.probda[idi, i, j, k2] != 0.0f0 && continue
        d.dbhda[idi, i, j, k2] = 0.0f0; d.rootda[idi, i, j, k2] = 0.0f0; d.jraged[idi, i, j, k2] = Int32(0)
    end
    return
end

# rd/rdowin.f (RDOAGM, before the beetles): a WINDTHR activity due this cycle (the LAST one's PRMS: CRASH, THRESH) blows
# down the proportion CRASH of the eligible stems — records with PCT ≥ ROWDOM (80) of a host — when CRASH·stems/acre ≥
# THRESH; else the activity is re-dated to the next cycle (OPREDT). The windthrow is split per species between the
# uninfected (outside + inside-uninfected, weight ICR·PROBUN) and infected (weight ICR·PROBI·(1+PROPI)) stems, booked as
# OAKL (RDEND applies it) and, for infected stems, removed from PROBI into RRKILL. Returns the WINDSP/ISTEML/… RDBB2 reads.
function rd_owin!(rd::RootDiseaseState, s::StandState, d, ind1::Vector{Int})
    nsp = nspecies(s.variant)
    windsp = zeros(Float32, nsp, 4)
    t = s.trees; n = t.n
    due = _rd_opfind(rd, s, 2414)
    (n <= 0 || isempty(due)) && return nothing
    kact = due[end]; crash = rd.acts[kact][3][1]; thresh = rd.acts[kact][3][2]
    maxrr = Int(rd.maxrr); irt = rd.irtspc; istep = Int(rd.istep); sarea = rd.sarea
    stemsl = zeros(Float32, nsp); stemsi = zeros(Float32, nsp); rocrl = zeros(Float32, nsp); rocri = zeros(Float32, nsp)
    probun = zeros(Float32, n); windwl = zeros(Float32, n); windwi = zeros(Float32, n)
    isteml = Int[]; istemi = Int[]
    @inbounds for ispi in 1:nsp
        rrtype = maxrr
        for i in ind1
            Int(t.species[i]) == ispi || continue
            t.crown_ratio[i] < 80.0f0 && continue                          # PCT(I) < ROWDOM(IRTSPC(ISPI)) = 80
            maxrr < 3 && (rrtype = Int(rd.idityp[Int(irt[ispi])]))
            rrtype <= 0 && continue
            zarea = sarea - rd.parea[rrtype]
            probun[i] = d.probiu[i] + d.fprob[i] * zarea
            if probun[i] != 0.0f0
                push!(isteml, i)
                stemsl[ispi] += probun[i]
                windwl[i] = Float32(t.crown_pct[i]) * probun[i]
                rocrl[ispi] += windwl[i]
            end
            ifl = false; rrtems = 0.0f0
            for ik in 1:istep, ip in 1:2
                d.probi[i, ik, ip] == 0.0f0 && continue
                ifl = true
                stemsi[ispi] += d.probi[i, ik, ip]
                rrtems += Float32(t.crown_pct[i]) * d.probi[i, ik, ip] * (1 + d.propi[i, ik, ip])
            end
            ifl || continue
            push!(istemi, i)
            rocri[ispi] += rrtems
            windwi[i] = rrtems
        end
    end
    tstems = 0.0f0; tbprob = 0.0f0
    @inbounds for ispi in 1:nsp
        windsp[ispi, 3] = stemsl[ispi] + stemsi[ispi]
        tstems += windsp[ispi, 3]
        windsp[ispi, 3] = windsp[ispi, 3] * rd.rowibp2                     # ROWIBP(IRTSPC(ISPI),2)
        tbprob += windsp[ispi, 3]
    end
    windn = tstems * crash
    windn > tstems && (windn = tstems)
    if (windn / sarea) < thresh
        fill!(windsp, 0.0f0)
        # OPREDT(2414, IY(ICYC), IY(ICYC+1)): the not-done activities dated IY(ICYC) move to the next cycle
        icyc = Int(s.control.cycle) + 1
        y1 = Int(cycle_year_at(s.control, icyc - 1)); y2 = Int(cycle_year_at(s.control, icyc))
        for k in eachindex(rd.acts)
            idt, ia, pr = rd.acts[k]
            (ia == 2414 && !rd.act_done[k] && expn_date(s.control, idt) == y1) && (rd.acts[k] = (run_dated(y2), ia, pr))
        end
        op_redt!(s, 2414, y1, y2)
        return (windsp = windsp, isteml = isteml, istemi = istemi, windwl = windwl, windwi = windwi)
    end
    _rd_done!(rd, s, kact)
    @inbounds for ispi in 1:nsp
        windsp[ispi, 3] = windn * (windsp[ispi, 3] / tbprob)
        (rocrl[ispi] == 0 && rocri[ispi] == 0) && continue
        windsp[ispi, 1] = windsp[ispi, 3] * (rocrl[ispi] / (rocrl[ispi] + rocri[ispi]))
        windsp[ispi, 2] = windsp[ispi, 3] - windsp[ispi, 1]
    end
    rrtype = maxrr
    @inbounds for i in isteml
        ispi = Int(t.species[i])
        tt = windsp[ispi, 1] * windwl[i] / rocrl[ispi]
        ttiu = tt * d.probiu[i] / probun[i]
        ttiu > d.probiu[i] * 0.95f0 && (ttiu = d.probiu[i] * 0.95f0)
        d.oakl[RD_DSIU, i] += ttiu
        maxrr < 3 && (rrtype = Int(rd.idityp[Int(irt[ispi])]))
        rrtype <= 0 && continue
        zarea = sarea - rd.parea[rrtype]
        zarea <= 0.0f0 && (zarea = 1.0f-6)
        tto = (tt - ttiu) / zarea
        tto > d.fprob[i] * 0.95f0 && (tto = d.fprob[i] * 0.95f0)
        d.oakl[RD_DSO, i] += tto * zarea
        zarea > 1.0f-6 && (d.ffprob[i, 2] = d.ffprob[i, 2] - (d.oakl[RD_DSO, i] / zarea))
    end
    @inbounds for i in istemi
        ispi = Int(t.species[i])
        for ik in 1:istep, ip in 1:2
            d.probi[i, ik, ip] == 0 && continue
            rn = d.probi[i, ik, ip]
            remno = windsp[ispi, 2] * windwi[i] / rocri[ispi]
            remno > rn * 0.95f0 && (remno = rn * 0.95f0)
            d.probi[i, ik, ip] = rn - remno
            d.rrkill[i] += remno
            d.oakl[RD_DSII, i] += remno
        end
    end
    return (windsp = windsp, isteml = isteml, istemi = istemi, windwl = windwl, windwi = windwi)
end

# A Fortran F<w>.<d> field read (no decimal point ⇒ implied <d> decimals; blank ⇒ 0; not a number ⇒ `bad`).
function _rd_fread(f::AbstractString, d::Int; bad = 0.0f0)
    s = replace(f, ' ' => ""); isempty(s) && return 0.0f0         # BLANK='NULL'
    occursin('.', s) && return something(tryparse(Float32, s), Some(bad))
    v = tryparse(Int, s); v === nothing && return bad
    return Float32(v) / Float32(10^d)
end

# rdin.f option 36 PLOTINF :2618-2703: field 1 the disease type (blank ⇒ MINRR); LONECT = 2, LPLINF; then records
# (I4,F5.2) = sub-plot id and its proportion infected, until id −999 or 50 stored (the record that finds K = 50 is read
# and dropped). RDDAM marks the trees on those plots (IDPLOT); RDSETP infects them by RDIPRP per plot.
function rd_in_plotinf!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader)
    idi = r.present[1] ? trunc(Int, r.values[1]) : Int(rd.minrr)
    rd.lonect[idi] = Int32(2); rd.lplinf = true
    k = 0
    while !eof(kr.io)
        line = rpad(readline(kr.io), 9)
        id = trunc(Int, _rd_fread(line[1:4], 0)); prp = _rd_fread(line[5:9], 2)
        (id == -999 || k == 50) && break
        k += 1
        rd.ianplt[idi, k] = Int32(id); rd.plprop[idi, k] = prp
    end
    m = min(k, 25)
    xe(s, :rdin, 3611, r.name, _RD_DISTYP[idi+1], rd.ianplt[idi, 1:m])
    k > 25 && (xe(s, :rdin, 3612); xe(s, :rdin, 3613, rd.ianplt[idi, 26:k]))
    xe(s, :rdin, 3621, rd.plprop[idi, 1:m])
    k > 25 && (xe(s, :rdin, 3622); xe(s, :rdin, 3633, rd.plprop[idi, 26:k]))
    return nothing
end

# rd/rddam.f (DAMPRO, every live then dead record, before RDSETP): the record's disease type IRRSP (IDITYP of the host,
# MAXRR for 3/4; 0 ⇒ nothing); PLOTINF ⇒ IDPLOT = its plot when listed (else 0); PLREAD (LONECT 2) ⇒ only records on
# the listed plots go on. Dead records (history 6-9, IMC 7/9) with the type's or the unknown-root-disease damage code
# (IDAMC 64/64/61/62, 60; FIA 21010/21010/21001/21017, 21000) in fields 1/3/5, or 0 < HT ≤ 1.5 ⇒ IPRFL 4 (a stump).
# Live: the first code pair J = 1,3,5 of the type: severity 1 & DBH ≤ 5 ⇒ 5 (uninfected inside); severity ≤ 1 & DBH > 5
# ⇒ 1; 2 ⇒ 2; 3 ⇒ 3 (infected, rising root infection); none and PAREA > 0 ⇒ 5. IPRFL drives RRTREIN's RDPRIN/RDSETP.
const RD_IDAMC   = Int32[64, 64, 61, 62, 60]
const RD_IFIADAM = Int32[21010, 21010, 21001, 21017, 21000]
function rd_dam!(rd::RootDiseaseState, s::StandState)
    t = s.trees; ntot = t.n + Int(t.ndead)
    rd.iprfl = zeros(Int32, ntot); rd.idplot = zeros(Int32, ntot)
    maxrr = Int(rd.maxrr)
    @inbounds for ii in 1:ntot
        ksp = Int(t.species[ii]); ksp == 0 && continue
        irrsp = maxrr < 3 ? Int(rd.idityp[Int(rd.irtspc[ksp])]) : maxrr
        irrsp == 0 && continue
        if rd.lplinf
            for k in 1:50
                t.plot_id[ii] == rd.ianplt[irrsp, k] && (rd.idplot[ii] = t.plot_id[ii]; break)
            end
        end
        if rd.lonect[irrsp] == 2
            any(k -> t.plot_id[ii] == rd.irdplt[irrsp, k], 1:50) || continue
        end
        c = ntuple(j -> Int32(t.damage[j, ii]), 6)
        ism(x) = x == RD_IDAMC[irrsp] || x == RD_IDAMC[5] || x == RD_IFIADAM[irrsp] || x == RD_IFIADAM[5]
        if ii > t.n                                              # IMC 7/9: inventory dead (history 6-9)
            if ism(c[1]) || ism(c[3]) || ism(c[5]) || (t.height[ii] > 0 && t.height[ii] <= 1.5f0)
                rd.iprfl[ii] = Int32(4)
            end
        else
            done = false
            for j in (1, 3, 5)
                ism(c[j]) || continue
                sev = c[j+1]
                if sev == 1 && t.dbh[ii] <= 5.0f0
                    rd.iprfl[ii] = Int32(5)
                elseif sev <= 1 && t.dbh[ii] > 5.0f0
                    rd.iprfl[ii] = Int32(1)
                elseif sev == 2
                    rd.iprfl[ii] = Int32(2)
                elseif sev == 3
                    rd.iprfl[ii] = Int32(3)
                else
                    continue
                end
                done = true; break
            end
            (!done && rd.parea[irrsp] > 0.0f0) && (rd.iprfl[ii] = Int32(5))
        end
    end
    return nothing
end

# rd/rdprin.f (NOTRE, each record, RRTREIN only): IPRFL 0 ⇒ FPROB = PROB; 1-3 ⇒ PROBI(I,1,1) = PROB; 5 ⇒ PROBIU = PROB;
# 4 (a dead record — the only kind past IRRTRE processed) ⇒ a stump of PROBB = (PROB/GROSPC/(FINT/FINTM))·SAREA in its
# size class (RDSTP, PROB = the NOTRE dead expansion, ×FINT/FINTM) aged JRAGED = −DEDAGE(ISL). Root radius RDROOT with
# EFFECT 1: SDINEW = OLDTPA/GROSPC·(ORMSQD/10)^1.605 is 0 because every variant's GRINIT zeroes ORMSQD (ie/grinit.f:241)
# before NOTRE (fvs.f:165) and nothing sets it before fvs.f:447. Below 3.5" the radius is 0.01 when BA = 0 — always so in a
# run's first stand — else EXP(…ALOG(HHT)…) of rdprin.f's HHT, an unassigned automatic local. MEASURED FVSie_up, second
# of two identical RRTREIN stands: HHT = 2.1E-19 (stack), BA = 75.14 (the previous stand's) ⇒ 2.0E-12, the whole stand-2
# projection off. jl follows the patched rdprin.f (HHT = 0 ⇒ 0.01; docs/FVS_SOURCE_BUGS.md "HHT").
function rd_prin!(rd::RootDiseaseState, s::StandState)
    t = s.trees; n = t.n; ntot = n + Int(t.ndead); maxrr = Int(rd.maxrr)
    rd.probi = zeros(Float32, n); rd.probiu = zeros(Float32, n); rd.fprob = zeros(Float32, n)
    fintr = dead_fintr(s)
    gros = s.plot.gross_space
    @inbounds for i in 1:ntot
        (i > RD_IRRTRE && rd.iprfl[i] != 4) && continue
        f = rd.iprfl[i]
        if f == 0
            i <= n && (rd.fprob[i] = t.tpa[i])
        elseif 1 <= f <= 3
            i <= n && (rd.probi[i] = t.tpa[i])
        elseif f == 5
            i <= n && (rd.probiu[i] = t.tpa[i])
        elseif f == 4
            ksp = Int(t.species[i]); base = Int(rd.irtspc[ksp])
            dbh = t.dbh[i]
            rtd = dbh < 3.5f0 ? 0.01f0 : 1.0f0 * RD_RSLOP[base] * RD_PROOT * dbh / 12.0f0
            prob = i > n ? dead_prob(s, i, n) : t.tpa[i]
            probb = (prob / gros / fintr) * rd.sarea
            isl = _rd_ssiz(dbh, rd.stcut)
            idi = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
            idi <= 0 && continue
            push!(rd.stread_pend, (idi, Int(RD_ISPS[base]), isl, max(1, Int(rd.istep)), probb, dbh,
                                   rtd * rd.pcolo[base, idi], Int32(-rd.dedage[isl])))
        end
    end
    return nothing
end

"""
    rd_rdel!(rd, s, extra) -> number of records deleted

rd/rdrdel.f (RDTREG after RDEND, RRTREIN only): walking the species-major IND1 order, a record with PROBIU = PROBIT =
FPROB = 0, RDKILL ≤ 0 and Σ OAKL ≤ 0 gets PROB = 0 and is deleted (TREDEL swap-from-end, RDTDEL moving the RD rows —
`_record_move_hook`; `extra` per-record vectors follow the moves). The SPESRT/RDPSRT re-sort follows (sort_key reset by
tredel_compact!, IND re-sorted). Of the PCTILE/DIST/COMP refresh (rdrdel.f:138-140) only ONTCUR(7) is read before
gradd.f:289 redoes it — by ESNUTR's LAUTAL removal fraction — so that is what is mirrored (`last_xtes`, below).
"""
rd_rdel!(rd::RootDiseaseState, s::StandState, extra::AbstractVector{Float32}...) = _tr_rd_hold(() -> _rd_rdel!(rd, s, extra...), s)::Int
function _rd_rdel!(rd::RootDiseaseState, s::StandState, extra::AbstractVector{Float32}...)
    rd.rrtinv || return 0
    d = rd.driver; d === nothing && return 0
    t = s.trees; n = min(t.n, (d::RDDriver).n)
    ivac = 0; tr = _rdt(rd, "RDRDEL")
    ind1 = species_major_order(s)
    tr && _tr_rdrdel1(rd, s, d)
    tr && (ind1 = copy(ind1))
    @inbounds for (jj, it) in enumerate(ind1)
        it <= n || continue
        if d.probiu[it] == 0.0f0 && d.probit[it] == 0.0f0 && d.fprob[it] == 0.0f0
            toakl = d.oakl[1, it] + d.oakl[2, it] + d.oakl[3, it]
            if d.rdkill[it] <= 0.0f0 && toakl <= 0.0f0
                t.tpa[it] = -1.0f0; ivac += 1                 # PROB(IT) = 0, IND1(J) = −IT (marked for TREDEL)
                tr && (ind1[jj] = -it)
            end
        end
    end
    if tr
        _rdp(rd, "(' IN RDRDEL BEFORE DELETE: IVAC = ',I4/((' ITREE = ',I4,'; IND1(ITREE) = ',I4)))", ivac, (x for i in 1:t.n for x in (i, ind1[i]))...)
        ivac == 0 && _tr_rdrdel3(rd, s, extra...)
    end
    ivac == 0 && return 0
    h = _record_move_hook(s)
    mv = (iv, ir) -> (h === nothing || h(iv, ir); for v in extra; (ir <= length(v) && iv <= length(v)) && (v[iv] = v[ir]); end)
    dbg_vols_del!(s, -0.5f0)
    svs_tdel!(s, -0.5f0)                                      # SVTDEL (tredel.f:73): their pictures' objects go
    tredel_compact!(t; thresh = -0.5f0, onmove = mv)
    _trim_crown_bypass!(s)                                    # trees ESTAB adds this cycle do not take over the crowns of burned ones
    # the RD arrays are fixed-size COMMON: the driver now covers t.n records, the slots past it keep what RDTDEL left there
    # (an ESTAB record booked into one this cycle gets RDESTB's resets on top — `_rd_resize_driver!`)
    rd_truncate_driver!(s, t.n)
    @inbounds for k in (t.n + 1):(t.n + ivac); t.tpa[k] < 0f0 && (t.tpa[k] = 0f0); end
    s.density.ind_resorted = true
    mr_ifst!(s); (rpt_on(s) && t.n > 0) && mr_ontcur!(s, _ev_dbh_order(s), isempty(extra) ? t.tpa : extra[1])     # :137-140 new sample trees
    # rdrdel.f:138-140 PCTILE/DIST/COMP after the RDPSRT: ONTCUR(1:7), WK3 and OSPCT are recomputed for the post-deletion
    # stand. Of these only ONTCUR(7) has a reader before gradd.f:289 recomputes them all: ESNUTR's LAUTAL removal fraction
    # XTPA = ONTREM(7)/ONTCUR(7) (esnutr.f:272, gradd.f:229). WK3 is next written by UPDATE's PCTILE (update.f:93) before any
    # read; ONTCUR(1:6)/OSPCT are read only by DISPLY/EVLDX after gradd.f:289. ONTCUR(7) = PCTILE's TOTAL: Σ PROB over IND
    # (DBH descending, RDPSRT) of the pre-UPDATE PROB (the deleted records' PROB = 0) — jl's `extra[1]` (old_tpa, moved with
    # the records). A cycle without a thin has ONTREM(7) = 0 ⇒ XTPA = 0 either way, so only a stashed thin is re-formed.
    est = s.estab
    if est.last_xtes > 0f0 && est.last_ontrem > 0f0
        n = t.n; pre = isempty(extra) ? t.tpa : extra[1]
        ind = Vector{Int32}(undef, n); _rdpsrt!(view(t.dbh, 1:n), ind)
        tot = pctile_total(n, ind, Float32[i <= length(pre) ? pre[i] : t.tpa[i] for i in 1:n])
        xtpa = tot > 0f0 ? est.last_ontrem / tot : 0f0
        est.last_xtes = max(xtpa, est.last_xcuf)
        dbg_any(s) && (_mrep(s).e[:esn_xtpa] = xtpa)
    end
    tr && _tr_rdrdel2(rd, s); tr && _tr_rdrdel3(rd, s, extra...)
    return ivac
end

# rdinit.f DATA TEMP12/11/9/8/10 — the default bark beetle of each type: RROBTS host (variant species index), RROBSC
# minimum DBH, RROBOL eligible-stem threshold, RROBMR mortality rate, RROBRD minimum proportion of roots infected.
const RD_RROBTS = Float32[10, 3, 4, 10]
const RD_RROBSC = Float32[8, 0, 10, 4]
const RD_RROBOL = Float32[150, 10, 10, 1]
const RD_RROBMR = Float32[0.1, 0.88, 0.88, 0.75]
const RD_RROBRD = Float32[0.0, 0.0, 0.3, 0.4]

# rdin.f options 15/17/32 BBTYPE1/3/4 (:1530-1658, :1755-1854, :2392-2508): IDOBB += 1; OPNEW(field 1, else cycle 1) of
# activity 2415/2417/2432 with PRMS = (host, min DBH, threshold, mortality, [min infection], [IU/F/O rates], ONLY1X)
# defaulting to the RROB* of the type. Field 2 species (SPDECD; invalid ⇒ the default host); fields 3/4 DBH and threshold
# (metric ×CMTOIN, ÷HAtoACR). BBTYPE1: 5 mortality, 6 once. BBTYPE3/4: 5 min infection, 6 once, 7 mortality; BBTYPE4
# reads a supplemental (3A10) record: G10.0 IU, fringe and outside rates when non-blank.
function rd_in_bbtype!(rd::RootDiseaseState, s::StandState, r, kr::KeywordReader, typ::Int; lmtric::Bool = false)
    v = r.values; pr = r.present
    idt = pr[1] ? trunc(Int, v[1]) : 1
    prms = typ == 1 ? Float32[RD_RROBTS[1], RD_RROBSC[1], RD_RROBOL[1], RD_RROBMR[1], 0] :
           typ == 3 ? Float32[RD_RROBTS[3], RD_RROBSC[3], RD_RROBOL[3], RD_RROBMR[3], RD_RROBRD[3], 0] :
                      Float32[RD_RROBTS[4], RD_RROBSC[4], RD_RROBOL[4], RD_RROBMR[4], RD_RROBRD[4], 0.3, 0.15, 0.01, 0]
    rd.idobb += Int32(1)
    kd, isp = _rd_bb_species!(s, r, typ, prms)
    if typ == 1
        rd.bb1go = true
        pr[5] && (prms[4] = v[5]); pr[6] && (prms[5] = v[6])
    end
    pr[3] && (prms[2] = lmtric ? v[3] * _RD_CMtoIN : v[3])
    pr[4] && (prms[3] = lmtric ? v[4] / _RD_HAtoACR : v[4])
    if typ == 3
        pr[5] && (prms[5] = v[5]); pr[6] && (prms[6] = v[6]); pr[7] && (prms[4] = v[7])
    elseif typ == 4
        pr[5] && (prms[5] = v[5]); pr[6] && (prms[9] = v[6]); pr[7] && (prms[4] = v[7])
        line = eof(kr.io) ? "" : readline(kr.io)                          # READ (IREAD,3202) T1,T2,T3 (3A10)
        for (j, k) in enumerate((6, 7, 8))
            f = j * 10 <= length(line) ? line[(j-1)*10+1:j*10] : (length(line) > (j-1)*10 ? line[(j-1)*10+1:end] : "")
            isempty(strip(f)) || (prms[k] = something(_g10_read(f), 0f0))
        end
    end
    _rd_opnew!(rd, s, idt, typ == 1 ? 2415 : typ == 3 ? 2417 : 2432, prms)
    d = lmtric ? prms[2] * IN_TO_CM : prms[2]; o = lmtric ? prms[3] * ACRE_TO_HA : prms[3]      # types 3 and 4 multiply (rdin.f:1828, 2475)
    if typ == 1
        lmtric && (o = prms[3] / ACRE_TO_HA)
        xe(s, :rdin, rd.reingo ? (lmtric ? 1550 : 1540) : (lmtric ? 1530 : 1520), r.name, idt, kd, isp, d, o, prms[4])
    elseif typ == 3
        xe(s, :rdin, lmtric ? 1711 : 1701, r.name, idt, kd, isp, d, o, prms[4], prms[5])
    else
        xe(s, :rdin, lmtric ? 3213 : 3203, r.name, idt, kd, isp, d, o, prms[5], prms[4], prms[6:8])
    end
    xe(s, :rdin, prms[typ == 1 ? 5 : typ == 3 ? 6 : 9] == 1f0 ? 1560 : 1570)
    return nothing
end

# -----------------------------------------------------------------------------
# Per-cycle mortality kernel (rd/rdmort.f + rd/rdsum.f) — Chunk 0b-3.
#
# RDMORT ages the infected root systems of every live host record through one FVS
# cycle and kills the record's infected TPA (into RRKILL/RDKILL) once the modeled
# proportion of infected roots reaches the species' lethal threshold PKILLS. It is
# the FIRST .sum-visible WRD effect (RDEND later applies RRKILL to WK2 mortality).
#
# Ported faithfully from rd/rdmort.f and validated BIT-EXACT (0-ULP) against the
# LIVE relinked FVSkt oracle: a single-.o instrumentation swap of rdmort.f dumped
# every record's PROBI/PROPI entry state and RRKILL/RDKILL/PROPI exit state for all
# 10 cycles of the turnkey scenario (RRType 3 Armillaria, RRInit 0 10 10 20 0.1 10 3,
# SArea 100; the instrumented .sum stayed byte-identical to FVSkt_clean). Driving the
# kernel with the oracle's dumped entry state reproduces every exit value bit-exact.
#
# This is the mortality kernel. The state it reads comes from RDCNTL (RDINSD inside-patch aging into slot IT=ISTEP,IP=1
# + RDINF new infection into slot IT=ISTEP,IP=2, driven by RDSPRD/RDAREA); RDEND/RDGROW apply its RRKILL.
# -----------------------------------------------------------------------------

# rd/rdinit.f spore-model per-disease defaults (no spore centers in the turnkey path,
# so SPPROP stays 0 ⇒ the HABSP spore multiplier is identically 1). Kept as the faithful
# defaults; the SPORE keyword that changes them is a later chunk.
const RD_SPPROP0 = 0.0f0
const RD_SPYTK0  = 3.0f0

"""
    rd_sum!(probit, probi, istep)

Port of rd/rdsum.f: `PROBIT(I) = Σ_{IT=1..ISTEP, IP=1..2} PROBI(I,IT,IP)` — the total
infected TPA per record, summed over all time-slots and both infection pathways.
"""
function rd_sum!(probit::Vector{Float32}, probi::Array{Float32,3}, istep::Int)
    nrec = size(probi, 1)
    @inbounds for i in 1:nrec
        s = 0.0f0
        for it in 1:istep, ip in 1:2
            s += probi[i, it, ip]
        end
        probit[i] = s
    end
    return probit
end

"""
    rd_mort_kernel!(rd, probi, propi, rrkill, rdkill, dbh, isp, istep, fint;
                    spprop, spytk)

Port of the rd/rdmort.f per-record body. Mutates `probi` (killed slots zeroed) and
`propi` (aged), accumulates the killed infected TPA into `rrkill`/`rdkill` (both are
the same running total within a cycle; `rdkill` is zeroed here per RDMORT, `rrkill`
is the cycle accumulator zeroed by RDMN2). Returns `rdkill`.

Faithful to rd/rdmort.f:
  YTKILL = RDSLP(DBH) then, if > XMINKL, scaled by HABSP·RRPSWT (+XMINKL);
  CURAGE = PROPI·YTKILL/PKILLS; PROPI ← (CURAGE+FINT)·PKILLS/YTKILL;
  when PROPI ≥ PKILLS the slot's PROBI is killed (added to RRKILL/RDKILL, then zeroed).
HABSP = HABFAC(base,IDI,IRHAB)·(SPPROP·SPYTK + (1−SPPROP)). IDI = MAXRR unless the
annosus case (MAXRR<3) selects it by IDITYP(base). Non-host records (IDI≤0) skip.
"""
function rd_mort_kernel!(rd::RootDiseaseState,
                         probi::Array{Float32,3}, propi::Array{Float32,3},
                         rrkill::Vector{Float32}, rdkill::Vector{Float32},
                         dbh::AbstractVector{<:Real}, isp::AbstractVector{<:Integer},
                         istep::Int, fint::Real;
                         spprop::Union{Nothing,Float32} = nothing, spytk::Union{Nothing,Float32} = nothing)
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); irhab = Int(rd.irhab)
    irt = rd.irtspc; xxinf = rd.xxinf; yyinf = rd.yyinf; nninf = Int(rd.nninf)
    fintf = Float32(fint)
    nrec = length(dbh)

    # rdmort.f DO 100/150: RDKILL zeroed for the ITRN records only — a slot past ITRN (vacated by RDRDEL's TREDEL, which
    # RDTDEL does not clear) keeps its kill, and a record ESTAB books there reports it (rdpr.f:208 TDIE)
    @inbounds for i in 1:min(nrec, length(rdkill)); rdkill[i] = 0.0f0; end

    tarea = 0.0f0                                 # rdmort.f DO 410
    @inbounds for idi in minrr:maxrr
        tarea += rd.parea[idi]
    end
    (tarea <= 0.0f0 || nrec == 0) && return rdkill

    @inbounds for i in 1:nrec
        ksp = Int(isp[i]); ksp == 0 && continue
        base = Int(irt[ksp])
        idi = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
        idi <= 0 && continue                      # non-host: skip (rdmort GOTO 500)
        sp_ = spprop === nothing ? rd.spprop[idi] : spprop   # rdmort.f:110 SPPROP(IDI)
        sy = spytk === nothing ? rd.spytk[idi] : spytk                # rdmort.f:110 SPYTK(IDI)
        habsp = rd.habfac[base, idi, irhab] * ((sp_ * sy) + (1.0f0 - sp_))   # spore time-to-death multiplier
        pk = rd.pkills[base, idi]
        xmk = rd.xminkl[idi]
        for it in 1:istep, ip in 1:2
            probi[i, it, ip] <= 0.0f0 && continue
            ytk = rd_slp(Float32(dbh[i]), xxinf, yyinf, nninf)
            if ytk > xmk
                ytk = (ytk - xmk) * habsp * RD_RRPSWT[base] + xmk
            end
            # PKILLS = 0 (INFKILL 0): rdmort.f:147 CURAGE = PROPI·YTKILL/0 traps (FVS bug); the patched oracle kills at once
            # (PROPI ≥ 0 = PKILLS), PROPI untouched (docs/patches/livecrash_rd_pkills0.patch)
            if pk > 0.0f0
                curage = propi[i, it, ip] * ytk / pk
                propi[i, it, ip] = (curage + fintf) * pk / ytk
                propi[i, it, ip] < pk && continue     # not yet lethal
            end
            rrkill[i] += probi[i, it, ip]
            rdkill[i] += probi[i, it, ip]
            probi[i, it, ip] = 0.0f0
        end
    end
    return rdkill
end

# -----------------------------------------------------------------------------
# Downstream .sum-application kernels (rd/rdmn2.f, rd/rdend.f, rd/rdgrow.f) —
# Chunk 0b-3b. These are the pieces that make the RD signal .sum-VISIBLE:
#   * RDMN2  advances the time-slot counter and re-sums PROBI each cycle.
#   * RDEND  reconciles the RD infected-tree deaths (RRKILL) into the FVS
#     per-record mortality WK2 — the mortality the `.sum` reports.
#   * RDGROW reduces the per-record diameter/height growth DG/HTG in proportion
#     to the infected roots (PROPI) — the compounding BA growth-loss.
# The .sum-visible arithmetic (the WK2 reconciliation and the DG/HTG combine)
# is factored into the pure helpers `rd_end_newwk2` / `rd_grow_newg`, validated
# BIT-EXACT (0-ULP Float32) against the live relinked FVSkt oracle: a single-.o
# instrumentation swap of rdend.f/rdgrow.f dumped every record's entry state and
# WK2/DG exit value for all 10 cycles of the turnkey scenario (RRType 3 Armillaria,
# RRInit 0 10 10 20 0.1 10 3, SArea 100; the instrumented .sum stayed byte-identical
# to FVSkt_clean). Driving the helpers with the oracle's dumped entry state
# reproduces every WK2 (270/270 records) and DG (270/270 records) bit-exact.
#
# SCOPE BOUNDARY (see the port report): these consume the per-record infection
# ENTRY state (PROBI/PROPI slots, PROBIT, PROBIU, FPROB, RRKILL, PAREA) that is
# BUILT upstream by the RDCNTL Monte-Carlo spread chain (RDSPRD center-radius
# growth → RDAREA new PAREA → RDINF new-area infection + RDINSD inside-patch
# infection). That upstream chain — and the engine seam-reorder that runs RDEND
# after FVS MORTS computes WK2 — are the remaining 0b-3b sub-chunks, so the
# engine seam below stays INERT (the 0b-2/0b-3 no-RD/RD byte-identical guarantee
# is preserved). The kernels here are validated as pure functions against the
# oracle dumps, exactly as the 0b-3 RDMORT kernel was.
# -----------------------------------------------------------------------------

# OAKL/BBKILL "dead-tree" second-index codes (rd/rdend.f DATA DRR/DBB/DWND/DNAT).
const RD_DRR  = 1        # root disease
const RD_DBB  = 2        # bark beetle
const RD_DWND = 3        # windthrow
const RD_DNAT = 4        # natural

"""
    rd_end_newwk2(wk2, prob, rrkill, probit, tdiun, tdieou, sarea) -> Float32

The rd/rdend.f WK2 reconciliation (the `.sum`-visible mortality). `BACKGD = WK2/PROB`
is the background mortality fraction; `TDIEN = AMAX1(RRKILL, BACKGD·(PROBIT+RRKILL))`
is the infected-tree death (always ≥ the RD kill); `WMESS = (TDIEOU+TDIEN+TDIUN)/SAREA`
is the combined RD mortality, and the new `WK2 = AMAX1(WMESS, WK2)` capped at `PROB`.
All Float32. Validated bit-exact vs the live FVSkt oracle (270/270 records).
"""
function rd_end_newwk2(wk2::Float32, prob::Float32, rrkill::Float32, probit::Float32,
                       tdiun::Float32, tdieou::Float32, sarea::Float32)
    backgd = wk2 / prob
    tdien  = max(rrkill, backgd * (probit + rrkill))
    wmess  = (tdieou + tdien + tdiun) / sarea
    w = max(wmess, wk2)
    w > prob && (w = prob)
    return w
end

"""
    rd_grow_newg(g, gtot, outnum, probiu, probit, diff) -> Float32

The rd/rdgrow.f per-record growth (DG or HTG) reduction. Weighted average of the
UNaffected trees (outside `OUTNUM` + inside-uninfected `PROBIU`, full growth) and the
infected trees (`PROBIT`, growth scaled by `GTOT`), over `BOTTOM=OUTNUM+PROBIU+PROBIT`.
Reproduces rdgrow.f including the `GOTO 999` skip (`DIFF≤1e-3 ∧ PROBIU≤1e-3 ∧ PROBIT≤1e-3`
⇒ growth unchanged) and the 0.0001 floor. All Float32. Validated bit-exact vs the live
FVSkt oracle (270/270 records, DG). `gtot` = Σ RDSLP(max(PROPI,0))·PROBI/(PROBIT+1e-6).
"""
function rd_grow_newg(g::Float32, gtot::Float32, outnum::Float32, probiu::Float32,
                      probit::Float32, diff::Float32)
    if diff <= 1.0f-3 && probiu <= 1.0f-3 && probit <= 1.0f-3
        return max(g, 0.0001f0)                       # rdgrow.f GOTO 999 (growth unchanged)
    end
    bottom = outnum + probiu + probit
    bottom <= 1.0f-6 && return 0.0001f0
    g2 = (g * (outnum + probiu) + g * gtot * probit) / bottom
    return max(g2, 0.0001f0)
end

"""
    rd_grow_gtot(rd, probi, propi, i, isp, xknot, yknot, ifac) -> Float32

The rd/rdgrow.f inner DGTOT/HTTOT accumulator for record `i`: sum over all infection
slots (IT=1..ISTEP, IP=1..2) of `RDSLP(max(PROPI,0), xknot, yknot, 2)·IFAC·PROBI /
(PROBIT+1e-6)`, skipping slots with PROBI ≤ 1e-3. `RDSLP` is the (already bit-exact)
piecewise-linear reduction curve; XDBH/YDBH=(0,0.5)/(1,0) for diameter, XHT/YHT for
height. IFAC = DBIFAC/HTIFAC (both 1.0 by default). Negative PROPI (infection not yet
at the tree center) ⇒ PRADI=0 ⇒ no growth loss.
"""
function rd_grow_gtot(probi::Array{Float32,3}, propi::Array{Float32,3}, i::Int,
                      istep::Int, probit_i::Float32,
                      xknot, yknot, ifac::Float32)
    gtot = 0.0f0
    @inbounds for j in 1:istep, ip in 1:2
        probi[i, j, ip] <= 1.0f-3 && continue
        pradi = propi[i, j, ip]
        pradi < 0.0f0 && (pradi = 0.0f0)
        gimp = rd_slp(pradi, xknot, yknot, 2) * ifac
        gtot += gimp * probi[i, j, ip] / (probit_i + 1.0f-6)
    end
    return gtot
end

# rd/rdgrow.f XDBH/YDBH + XHT/YHT growth-reduction knots (rdinit.f). PRADI∈[0,0.5]
# ⇒ linear 1→0; PRADI≥0.5 ⇒ 0 (an infected-to-the-center tree stops growing).
const RD_XDBH = (0.0f0, 0.5f0)
const RD_YDBH = (1.0f0, 0.0f0)
const RD_XHT  = (0.0f0, 0.5f0)
const RD_YHT  = (1.0f0, 0.0f0)
# rdinit.f DBIFAC/HTIFAC default 1.0 for every species (only the DBIFAC/HTIFAC keyword,
# not in the turnkey path, changes them) — kept as the faithful const default.
const RD_DBIFAC = 1.0f0
const RD_HTIFAC = 1.0f0

"""
    rd_mn2_advance!(rd, rrkill, probit, probi, fint)

Port of the .sum-relevant body of rd/rdmn2.f (called from GRINCR each cycle BEFORE
tripling): advance the time-slot counter ISTEP, add the cycle length to IYEAR, zero
the per-record RRKILL accumulator (RDKILL is NOT zeroed — it carries to next cycle as
PRANKL), then re-sum PROBI into PROBIT. Inert when RD is inactive or has no trees.
(RDSHST's history ROOTH/XMTH has no reader but RDCMPR, which only merges it, and PROBIN is
set again before every use, rdcntl.f:313: both left out.)
"""
function rd_mn2_advance!(rd::RootDiseaseState, rrkill::Vector{Float32},
                         probit::Vector{Float32}, probi::Array{Float32,3}, fint::Real)
    rd.iroot == 0 && return rd
    rd.istep += Int32(1)
    _rdt(rd, "RDMN2") && _rdp(rd, "(' RDMN2 :  ICYC ISTEP=',2I5)", dbg_icyc(rd.tr), rd.istep)
    # rdmn2.f:61-66: no disease area left (TPAREA = 0) ⇒ return after ISTEP/IYEAR — RRKILL kept, no RDSUM/RDSHST
    tparea = 0f0
    @inbounds for idi in Int(rd.minrr):Int(rd.maxrr); tparea += rd.parea[idi]; end
    tparea == 0f0 && return rd
    fill!(rrkill, 0.0f0)
    rd_sum!(probit, probi, Int(rd.istep))
    return rd
end

"""
    rd_end_kernel!(rd, wk2, prob, rrkill, rdkill, probit, probiu, fprob, probi, propi,
                   isp, rootl, wk22, rroott, dprob, oakl, bbkill)

Port of the rd/rdend.f per-record body. Mutates `wk2` (the FVS per-record mortality
the `.sum` reports) via `rd_end_newwk2`, then applies the rd/rdend.f state updates:
the RROOTT/WK22 root-radius weighted average, the natural-mortality reallocation to
inside-uninfected `probiu`, the outside-tree `fprob` reduction, the `dprob` dead-tree
bookkeeping (by agent), and the DIENAT natural-mortality redistribution over the
infection slots `probi` (accumulated into `rrkill`). Finishes with RDSUM(→`probit`).
`oakl`/`bbkill` are the (3×n) other-agent / bark-beetle kill densities — all zero in
the turnkey scenario (no active bark beetles), so TDIUN/TDIEOU and the DPROB agent
splits are zero there; the code is faithful for the general case. Returns `wk2`.
"""
function rd_end_kernel!(rd::RootDiseaseState,
                        wk2::Vector{Float32}, prob::Vector{Float32},
                        rrkill::Vector{Float32}, rdkill::Vector{Float32},
                        probit::Vector{Float32}, probiu::Vector{Float32},
                        fprob::Vector{Float32}, probi::Array{Float32,3},
                        propi::Array{Float32,3}, isp::AbstractVector{<:Integer},
                        rootl::Vector{Float32}, wk22::Vector{Float32},
                        rroott::Vector{Float32}, dprob::Array{Float32,3},
                        oakl::Array{Float32,2}, bbkill::Array{Float32,2};
                        probda = nothing, dbhda = nothing, rootda = nothing,
                        dbh = nothing, driver = nothing)
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); irt = rd.irtspc
    istep = Int(rd.istep); sarea = rd.sarea
    n = length(prob)
    fill!(dprob, 0.0f0)                              # rdend.f DO 27
    tr = _rdt(rd, "RDEND")
    tparea = 0.0f0
    @inbounds for idi in minrr:maxrr; tparea += rd.parea[idi]; end
    (n == 0 || tparea == 0.0f0) && return wk2
    @inbounds for i in 1:n
        ksp = Int(isp[i]); ksp == 0 && continue
        base = Int(irt[ksp])
        idi = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
        idi <= 0 && continue                         # non-host: skip (rdend GOTO 1000)
        backgd = wk2[i] / prob[i]
        tdien  = max(rrkill[i], backgd * (probit[i] + rrkill[i]))
        tdiun  = min(probiu[i] * 0.95f0, oakl[RD_DSIU, i])
        diff   = sarea - rd.parea[idi]
        test   = diff > 0.0f0 ? oakl[RD_DSO, i] / diff : 0.0f0
        pmort  = min(fprob[i] * 0.95f0, test)
        tdieou = pmort * diff
        wmess  = (tdieou + tdien + tdiun) / sarea
        wk2[i] = rd_end_newwk2(wk2[i], prob[i], rrkill[i], probit[i], tdiun, tdieou, sarea)
        tr && _rdp(rd, "(' IN RDEND :  I WK2 PROB=',I4,2E15.8)", i, wk2[i], prob[i])
        # RROOTT/WK22 weighted root-radius average (next-cycle inoculum bookkeeping).
        rroott[i] = (rroott[i] * wk22[i] + rootl[i] * wk2[i]) /
                    (wk22[i] + wk2[i] + 0.00001f0)
        wk22[i] += wk2[i]
        # Natural-mortality reallocation to inside-uninfected trees.
        die = tdiun; natiu = 0.0f0; unapp = 0.0f0
        if wmess < wk2[i]
            unapp = (wk2[i] - wmess) * sarea
            unapp = unapp - (backgd * fprob[i] * diff - tdieou)
            natiu = backgd * probiu[i]
            natiu > unapp && (natiu = max(unapp, 0.0f0))
            natiu > tdiun && (die = natiu)
        end
        probiu[i] = probiu[i] - die
        (fprob[i] - pmort > 1.0f-6) && (fprob[i] = fprob[i] - pmort)
        # DPROB dead-tree bookkeeping by agent (all zero when oakl/bbkill are zero).
        if oakl[RD_DSO, i] > 0.0f0
            pbb = bbkill[RD_DSO, i] / oakl[RD_DSO, i]
            dprob[i, RD_DBB,  RD_DSO] = tdieou * pbb
            dprob[i, RD_DWND, RD_DSO] = tdieou * (1.0f0 - pbb)
        end
        if oakl[RD_DSIU, i] > 0.0f0
            pbb = bbkill[RD_DSIU, i] / oakl[RD_DSIU, i]
            dprob[i, RD_DBB,  RD_DSO]  = tdiun * pbb
            dprob[i, RD_DWND, RD_DSO]  = tdiun * (1.0f0 - pbb)
            dprob[i, RD_DNAT, RD_DSO]  = die - tdiun
        end
        dprob[i, RD_DBB,  RD_DSII] = bbkill[RD_DSII, i]
        dprob[i, RD_DWND, RD_DSII] = oakl[RD_DSII, i] - bbkill[RD_DSII, i]
        dprob[i, RD_DRR,  RD_DSII] = rdkill[i]
        dprob[i, RD_DWND, RD_DSII] < 0.0f0 && (dprob[i, RD_DWND, RD_DSII] = 0.0f0)
        # DIENAT: natural mortality of infected trees, redistributed over the slots.
        dienat = tdien - rrkill[i]
        dienat <= 1.0f-6 && (dienat = 0.0f0)
        for j in 1:istep
            broke = false
            for ip in 1:2
                if probi[i, j, ip] <= 0.0f0
                    broke = true; break              # rdend GOTO 900 (next J, skips IP=2)
                end
                d = probi[i, j, ip] * dienat / probit[i]
                probi[i, j, ip] -= d
                rrkill[i] += d
                dprob[i, RD_DNAT, RD_DSII] += d
                probi[i, j, ip] <= 1.0f-6 && (probi[i, j, ip] = 0.0f0)
            end
            broke && continue
        end
        # RDSSIZ/RDSTP stump update: natural mortality of infected trees (DIENAT>0)
        # feeds next cycle's inoculum (rdend.f:248). Active only when the driver +
        # stump arrays are supplied (the live seam); the pure-function tests omit them.
        if dienat > 0.0f0 && driver !== nothing
            rd_stp!(rd, driver, ksp, Float32(dbh[i]), rootl[i], dienat)
        end
    end
    rd_sum!(probit, probi, istep)                    # rdend.f final RDSUM
    return wk2
end

"""
    rd_grow_kernel!(rd, dg, htg, prob, probit, probiu, fprob, probi, propi, isp)

Port of the rd/rdgrow.f per-record body: reduce each infected host record's diameter
`dg` and height `htg` growth by the infected-root proportion. For each record it builds
DGTOT/HTTOT (`rd_grow_gtot`) from the infection slots and combines via `rd_grow_newg`.
Non-host records and records with no diseased area (`PAREA[idi] ≤ 0`) are unchanged.
Mutates `dg`/`htg`. Validated bit-exact vs the live FVSkt oracle (270/270 records, DG).
"""
function rd_grow_kernel!(rd::RootDiseaseState,
                         dg::Vector{Float32}, htg::Vector{Float32},
                         prob::Vector{Float32}, probit::Vector{Float32},
                         probiu::Vector{Float32}, fprob::Vector{Float32},
                         probi::Array{Float32,3}, propi::Array{Float32,3},
                         isp::AbstractVector{<:Integer})
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); irt = rd.irtspc
    istep = Int(rd.istep); sarea = rd.sarea
    n = length(prob)
    tparea = 0.0f0
    @inbounds for idi in minrr:maxrr; tparea += rd.parea[idi]; end
    (n == 0 || tparea == 0.0f0) && return dg
    rd_sum!(probit, probi, istep)                    # rdgrow.f leading RDSUM
    @inbounds for i in 1:n
        ksp = Int(isp[i]); ksp == 0 && continue
        base = Int(irt[ksp])
        idi = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
        idi <= 0 && continue
        rd.parea[idi] <= 0.0f0 && continue
        dgtot = rd_grow_gtot(probi, propi, i, istep, probit[i], RD_XDBH, RD_YDBH, RD_DBIFAC)
        httot = rd_grow_gtot(probi, propi, i, istep, probit[i], RD_XHT,  RD_YHT,  RD_HTIFAC)
        diff   = sarea - rd.parea[idi]
        outnum = fprob[i] * (sarea - rd.parea[idi])
        dg[i]  = rd_grow_newg(dg[i],  dgtot, outnum, probiu[i], probit[i], diff)
        htg[i] = rd_grow_newg(htg[i], httot, outnum, probiu[i], probit[i], diff)
    end
    return dg
end

# -----------------------------------------------------------------------------
# UPSTREAM Monte-Carlo spread chain (rd/rdsprd.f + rd/rdrate.f + rd/rdinf.f) —
# Chunk 0b-3d. These are the per-cycle routines (called from RDCNTL) that BUILD
# the per-record PROBI/PROPI entry state which the already-ported downstream
# kernels (RDMORT/RDEND/RDGROW) consume:
#   * RDSPRD runs an explicit small-stand Monte-Carlo simulation of disease
#     spread and returns the per-Monte spread rate MCRATE + its mean RRRATE.
#   * RDRATE distributes the Monte-Carlo rates across the disease centers into
#     the per-center RRATES (and recomputes RRRATE from the applied rates).
#   * RDINF converts a newly-infected AREA (from center growth) into equivalent
#     infected TPA per host record, drawing the initial root-infection proportion
#     PROPI(I,ISTEP,2)=RDRANP(RRNEW) and adding PROBI(I,ISTEP,2)/PROBIU(I).
# All three are the RD-RNG consumers of the cycle: per the g16 trace, RDINSD then
# RDSPRD then RDINF (RDINF = exactly 1 RDRANP per host record). Validated by
# DUMP-REPLAY against the live relinked FVSkt oracle: a single-.o instrumentation
# swap of rdsprd.f/rdrate.f/rdinf.f dumped each routine's full ENTRY state + the
# RD-RNG S0 consumption for all 10 cycles of the turnkey scenario (RRType 3
# Armillaria, RRInit 0 10 10 20 0.1 10 3, SArea 100; the instrumented .sum stayed
# byte-identical to FVSkt_clean). Replaying the dumped entry state reproduces
# MCRATE/RRRATE/RRATES (===) and the exact draw counts (SPRD 1510, INF 27 for
# cycle 1). The RD RNG (rd_rann!/rd_ranp!) is kept faithful — never FFI'd.
#
# SCOPE BOUNDARY: these consume the per-record FFPROB/DBH/ROOTL/HABSP list and the
# center PAREA/RRATES state that RDCNTL/RDTREG assemble each cycle (via RDROOT for
# ROOTL, RDOAGM for FFPROB, RDAREA for PAREA, the DO-300 center-radius growth for
# PCENTS). The remaining upstream piece before the engine seam can go live is
# RDINSD (the inside-patch MC, the biggest RNG consumer) plus the RDCNTL glue that
# threads ISCT/IND1/FFPROB/AREANU between them; the seam therefore stays INERT.
# -----------------------------------------------------------------------------

"""
    rd_sprd!(rd, idi; nmont, irsnyr, nrstep, irstyp, rrsfrn, pint, fint,
             rrsare, rrsdim, xminkl, dbh, rootl, ffprob, ksp, habsp, rrpswt)
        -> (mcrate::Vector{Float32}, rrrate::Float32)

Port of the rd/rdsprd.f Monte-Carlo spread-rate model (the pre-RDRATE result).
Runs `nmont` independent simulations of disease spread through a small explicit
stand of trees selected in proportion to the outside-center density `ffprob`, and
returns the per-Monte spread rate `mcrate` (ft/yr) and its mean `rrrate`.

Faithful to rd/rdsprd.f for the reduced turnkey path (`irstyp==0` random spacing,
`EFFSDI≡1`, `UPDATE=UPLTD=1`, `YTKX=1`): the RD-RNG draw ORDER is reproduced
exactly — per Monte: one `rd_rann!` per host record in the tree-selection loop,
then two `rd_rann!` per placed tree (x,y), then per timestep one `rd_rann!` per
baseline-infection test + one per infected pal-contact test + one per
update-limited internal-spread increment. Records are supplied in the ISCT/IND1
species-sorted processing order; `ksp` indexes the per-species coefficient tables
via `rd.irtspc`. `habsp`/`rrpswt` are the per-record time-to-death multipliers
assembled upstream (RDCNTL). Validated bit-exact (mcrate ===, draw-count ==) vs
the live FVSkt oracle. Does not consume `parea`/`sarea` directly — the caller has
already reduced them into `rrsare`/`rrsdim`.
"""
function rd_sprd!(rd::RootDiseaseState, idi::Int;
                  mctree = nothing, sprqmd = nothing,
                  nmont::Int, irsnyr::Int, nrstep::Int, irstyp::Int,
                  rrsfrn::Float32, pint::Real, fint::Real,
                  rrsare::Float32, rrsdim::Float32, xminkl::Float32,
                  dbh::AbstractVector{Float32}, rootl::AbstractVector{Float32},
                  ffprob::AbstractVector{Float32}, ksp::AbstractVector{<:Integer},
                  habsp::AbstractVector{Float32}, rrpswt::AbstractVector{Float32}, trrec = nothing)
    tr = trrec !== nothing && _rdt(rd, "RDSPRD")
    irt = rd.irtspc; xxinf = rd.xxinf; yyinf = rd.yyinf; nninf = Int(rd.nninf)
    rpint = Float32(pint); fintf = Float32(fint); nrf = Float32(nrstep)
    nrec = length(ffprob)
    NMAX = 50
    # local per-simulation arrays (Fortran DIMENSION 50)
    rrsdbh = zeros(Float32, NMAX); rrsrad = zeros(Float32, NMAX)
    irssp  = zeros(Int, NMAX);     ytk    = zeros(Float32, NMAX)
    trurad = zeros(Float32, NMAX); rkills = zeros(Float32, NMAX)
    xrrs   = zeros(Float32, NMAX); yrrs   = zeros(Float32, NMAX)
    distnc = zeros(Float32, NMAX, NMAX)
    sick   = zeros(Int, NMAX);     sine   = zeros(Float32, NMAX)
    numpal = zeros(Int, NMAX);     idpal  = zeros(Int, NMAX, NMAX)
    radnow = zeros(Float32, NMAX); radnew = zeros(Float32, NMAX)
    ifix(v) = trunc(Int, v)

    mcrate = zeros(Float32, nmont)
    rrrate = 0.0f0
    @inbounds for _jt in 1:nmont
        # --- select trees for the simulated area (rdsprd.f DO 100/90/80) ---
        ntrees = 0
        for k in 1:nrec
            tr && _rdp(rd, "(' PROBI PROBIU PROBIT FFPROB',4F10.2)", trrec(k)..., ffprob[k])
            ffprob[k] == 0.0f0 && continue
            rrsmen = ffprob[k] * rrsare
            numtre = ifix(rrsmen)
            ptre   = rrsmen - Float32(numtre)
            r      = rd_rann!(rd)
            r <= ptre && (numtre += 1)
            tr && _rdp(rd, "(' FFPROB=',F10.2,'NUMTRE=',I4)", ffprob[k], numtre)
            numtre == 0 && continue
            for _kk in 1:numtre
                ntrees += 1
                if ntrees > NMAX
                    ntrees = NMAX
                    break                         # rdsprd.f GOTO 90 (next record)
                end
                rrsdbh[ntrees] = dbh[k]
                rrsrad[ntrees] = rootl[k]
                irssp[ntrees]  = k                 # store record index (ksp via ksp[k])
                y0 = _rd_slpt(rd, dbh[k], xxinf, yyinf, nninf)
                tr && _rdp(rd, "(' RRSDBH,YTK=',2F10.2)", dbh[k], y0)
                ytk[ntrees] = (y0 - xminkl) * habsp[k] * rrpswt[k] + xminkl
            end
        end
        ntrees == 0 && (mcrate[_jt] = 0.0f0; continue)
        if sprqmd !== nothing && _jt <= length(sprqmd)        # rdsprd.f:328-332 SPRQMD / MCTREE (RDSOUT's table)
            q = 0.0f0
            for i in 1:ntrees; q += rrsdbh[i]^2; end
            sprqmd[_jt] = sqrt(q / Float32(ntrees))
            mctree[_jt] = Int32(ntrees)
        end

        # --- root radius crowding + kill radius (DO 105); EFFSDI≡1, YTKX=1 ---
        for i in 1:ntrees
            trurad[i] = rrsrad[i]                   # * EFFSDI(=1)
            base = Int(irt[ksp[irssp[i]]])
            rkills[i] = trurad[i] * rd.pkills[base, idi]
            # ytk[i] = 1 * ytk[i]  (YTKX=1)
        end

        # --- tree positions: DO 150 random (IRSTYP ≠ 1), else DO 175/170 an ITREES² lattice (ITREES = IFIX(SQRT(NTREES)))
        #     jittered by ±RRSFRN, which drops the selected trees past ITREES² (NTREES = KT) — TDISTN ---
        if irstyp != 1
            for it in 1:ntrees
                xrrs[it] = rd_rann!(rd) * rrsdim
                yrrs[it] = rd_rann!(rd) * rrsdim
            end
        else
            itrees = ifix(sqrt(Float32(ntrees)))
            kt = 0
            for it in 1:itrees, jt in 1:itrees
                kt += 1
                xrrs[kt] = (Float32(it) - 0.5f0) * rrsdim / Float32(itrees) + (rd_rann!(rd) * 2f0 - 1f0) * rrsfrn
                yrrs[kt] = (Float32(jt) - 0.5f0) * rrsdim / Float32(itrees) + (rd_rann!(rd) * 2f0 - 1f0) * rrsfrn
            end
            ntrees = kt
        end

        # --- pairwise distances (DO 205/200) ---
        for i in 1:ntrees, j in (i+1):ntrees
            d = sqrt((xrrs[i]-xrrs[j])^2 + (yrrs[i]-yrrs[j])^2)
            distnc[i,j] = d; distnc[j,i] = d
        end

        # --- (re)initialize tree variables (DO 210) ---
        for i in 1:ntrees
            sick[i] = 0; radnow[i] = -trurad[i]; radnew[i] = -trurad[i]
            numpal[i] = 0; sine[i] = 0.0f0
        end

        # --- find contact-trees / pals (DO 225/220) ---
        for i in 1:ntrees, j in (i+1):ntrees
            if trurad[i] + trurad[j] >= distnc[i,j]
                numpal[i] += 1; idpal[i, numpal[i]] = j
                numpal[j] += 1; idpal[j, numpal[j]] = i
            end
        end

        # --- spread simulation over time steps (DO 300) ---
        room = 1; jyears = 0
        for irstep in 1:irsnyr
            if room > 0
                jyears += nrstep
                for in_ in 1:ntrees
                    kk = irssp[in_]                 # record index
                    base = Int(irt[ksp[kk]])
                    if radnow[in_] < rkills[in_]
                        pnsp = rd.pninf[base, idi]
                        # baseline infection test
                        if sick[in_] == 0 && yrrs[in_] <= trurad[in_]
                            r = rd_rann!(rd)
                            pnin = irstep == 1 ? pnsp : 1.0f0 - fpow(1.0f0 - pnsp, nrf/rpint)   # rdsprd.f:425 powf
                            if r <= pnin
                                sick[in_] = 1; radnew[in_] = -yrrs[in_]; sine[in_] = 1.0f0
                            end
                        end
                        # infection by contact with spreading neighbours
                        if irstep > 1 && (sick[in_] == 0 || radnow[in_] < 0.0f0)  # UPDATE=1,UPLTD=1
                            for ii in 1:numpal[in_]
                                it = idpal[in_, ii]
                                if radnow[it] > 0.0f0
                                    if radnew[in_] < -(distnc[it,in_] - radnow[it])
                                        r = rd_rann!(rd)
                                        pnin = 1.0f0 - fpow(1.0f0 - pnsp, nrf/fintf)   # rdsprd.f:460 powf
                                        if r <= pnin
                                            sick[in_] = 1
                                            radnew[in_] = -(distnc[it,in_] - radnow[it])
                                            if distnc[in_,it] > 0.0f0
                                                sine[in_] = (yrrs[in_]-yrrs[it]) / distnc[it,in_]
                                            else
                                                sine[in_] = 1.0f0
                                            end
                                        end
                                    end
                                end
                            end
                            if radnew[in_] > 0.0f0                # UPLTD==1
                                irstp = ifix(rd_rann!(rd) * nrf)
                                irstp == nrstep && (irstp = nrstep - 1)
                                radnew[in_] = Float32(irstp) * rrsrad[in_] *
                                              rd.pkills[base, idi] / ytk[in_]
                            end
                        end
                        # spread rot through infected roots
                        if sick[in_] == 1
                            radnew[in_] += nrf * rrsrad[in_] * rd.pkills[base, idi] / ytk[in_]
                            if radnew[in_] >= rkills[in_]
                                radnew[in_] = rd.pcolo[base, idi] * trurad[in_]
                            end
                        end
                        (yrrs[in_] + radnew[in_]) > rrsdim && (room = 0)
                    end
                end
            end
            if room > 0
                for i in 1:ntrees; radnow[i] = radnew[i]; end
            end
        end

        # --- maximum spread of infection (DO 330) → MCRATE ---
        ydmax = 0.0f0; yforwd = 0.0f0
        for in_ in 1:ntrees
            if sick[in_] > 0
                if radnow[in_] > 0.0f0
                    yforwd = yrrs[in_] + radnow[in_]
                elseif sine[in_] > 0.0f0
                    yforwd = yrrs[in_] - (sine[in_] * (-radnow[in_]))
                end
                yforwd > ydmax && (ydmax = yforwd)
            end
        end
        if room > 0
            mcrate[_jt] = ydmax / Float32(jyears)
        else
            mcrate[_jt] = jyears > nrstep ? ydmax / Float32(jyears - nrstep) :
                                            rrsdim / Float32(jyears)
        end
        rrrate += mcrate[_jt]
    end
    rrrate /= Float32(nmont)
    return mcrate, rrrate
end

"""
    rd_rate!(mcrate, ncents, nscen, rrates, shcent2, icensp) -> (rrates_out, rrrate)

Port of rd/rdrate.f: distribute the Monte-Carlo spread rates `mcrate` (length
`nsim = length(mcrate)`) across the `ncents` disease centers, returning the updated
per-center rate vector `rrates_out` (length `ncents`) and the mean applied rate
`rrrate`. `GCENTS = ncents - nscen` non-shrinking centers receive rates: when
`GCENTS ≤ nsim` each center is the average of `nsim/GCENTS` consecutive Monte
rates; otherwise each Monte rate is applied to one-or-more centers. Zero rates are
floated to the top and, via the `IPNT` pointer built from `shcent2`/`rrates`/
`icensp`, assigned to shrinking / previously-zero / spore centers. Faithful REAL
(Float32) arithmetic. Validated bit-exact vs the live FVSkt oracle.
"""
function rd_rate!(mcrate::AbstractVector{Float32}, ncents::Int, nscen::Int,
                  rrates::AbstractVector{Float32}, shcent2::AbstractVector{Float32},
                  icensp::AbstractVector{<:Integer}; rd = nothing, idi::Int = 0)
    nsim  = length(mcrate)
    rout  = Float32.(collect(rrates[1:ncents]))
    gcents = ncents - nscen
    tr = rd !== nothing && _rdt(rd, "RDRATE")
    tr && (_rdl(rd, "BEGIN RDRATE:  IRRSP=", idi, " NCENTS=", ncents); _rdl(rd, "IN RDRATE: GCENTS=", gcents, " NSIM=", nsim))
    gcents <= 0 && (tr && _rdl(rd, "EXIT RDRATE: RRRATE=", 0f0); return rout, 0.0f0)

    rra  = zeros(Float32, 100)
    ipnt = collect(1:100)
    lzero = false
    rem   = 0.0f0
    k = 1
    if gcents <= nsim
        div = Float32(nsim) / (Float32(gcents) + 1.0f-9)
        for i in 1:gcents
            num = trunc(Int, div + rem)
            rem = div + rem - Float32(num)
            for _j in 1:num
                rra[i] += mcrate[k]
                k += 1
                k > nsim && (num = _j)
            end
            rra[i] = rra[i] / (Float32(num) + 1.0f-9)
            (!lzero && rra[i] == 0.0f0) && (lzero = true)
        end
    else
        i = 1
        div = Float32(gcents) / Float32(nsim)
        while true
            num = trunc(Int, div + rem)
            rem = div + rem - Float32(num)
            # rdrate.f:121-125 DO 250, with the PATCHED-oracle boundary guard (/workspace/.fvsup/tmp/rdrate_oob/rdrate.f):
            # the accumulated NUM can overshoot GCENTS (Float32 REM: e.g. NSIM 3, GCENTS 100 ⇒ NUM 34 on the 4th pass ⇒ I up
            # to 133), and the post-increment test reads RRA(GCENTS+1) = RRA(101) at GCENTS = 100 — out of RRA(100): live
            # FVStt_up/FVSie_up SIGFPE at rdrate.f:124. Stop at the last center; the read is skipped past GCENTS. LZERO is
            # unaffected: the first pass already reads the unassigned RRA(2) = 0 (GCENTS ≥ 2 here) ⇒ LZERO = .TRUE.
            for _j in 1:num
                i > gcents && (tr && i <= 100 ? (rra[i] = mcrate[k]; i += 1; continue) : break)      # the surplus is only printed
                rra[i] = mcrate[k]
                i += 1
                (i <= gcents && !lzero && rra[i] == 0.0f0) && (lzero = true)
            end
            k = min(nsim, k + 1)
            i <= gcents || break
        end
    end

    if lzero
        # bubble the zeros to the top (other values stay unsorted) — DO 350/300
        for i in 1:gcents
            if rra[i] == 0.0f0
                for j in i:-1:2
                    if rra[j-1] > 0.0f0
                        rra[j], rra[j-1] = rra[j-1], rra[j]
                    else
                        break
                    end
                end
            end
        end
        # pointer array: shrinking centers to bottom, zero/spore to top — DO 450
        for i in 1:ncents
            if shcent2[i] > 0.0f0
                for j in i:ncents-1
                    ipnt[j] = ipnt[j+1]
                end
                ipnt[ncents] = i
            elseif rout[i] == 0.0f0 && icensp[i] == 0
                for j in i:-1:2
                    ipnt[j] = ipnt[j-1]
                end
                ipnt[1] = i
            end
        end
    end

    tr && (_rdl(rd, "IN RDRATE: MCRATE=", rd.mc_rate); _rdl(rd, "IN RDRATE: RRA=", rra))
    trr = 0.0f0
    for i in 1:gcents
        rout[ipnt[i]] = rra[i]
        trr += rra[i]
    end
    rrrate = trr / (Float32(gcents) + 1.0f-9)
    tr && (_rdl(rd, "IN RDRATE: TRR=", trr, " GCENTS=", gcents); _rdl(rd, "EXIT RDRATE: RRRATE=", rrrate))
    return rout, rrrate
end

"""
    rd_inf_pnsp(rd, ksp, idi, fint, pint) -> Float32

The rd/rdinf.f per-species probability-of-infection `PNSP`:
`PNSP = 1 - (1-PNINF(base,idi))^(FINT/PINT)`, then modified for the spore-initiated
fraction `PNSP *= SPPROP·SPTRAN + (1-SPPROP)`. `base = irtspc(ksp)`. Float32.
"""
function rd_inf_pnsp(rd::RootDiseaseState, ksp::Integer, idi::Int, fint::Real, pint::Real;
                     spprop::Float32 = rd.spprop[idi], sptran::Float32 = 0.5f0)
    base = Int(rd.irtspc[ksp])
    pnsp = 1.0f0 - fpow(1.0f0 - rd.pninf[base, idi], Float32(fint)/Float32(pint))   # rdinf.f:73 powf
    return pnsp * (spprop * sptran + (1.0f0 - spprop))
end

"""
    rd_inf_kernel!(rd, idi, areanu, ksp, fprob, probi_in, probiu_in; fint, pint, sptran)
        -> (propi, probi_out, probiu_out)

Port of the rd/rdinf.f per-record body: convert a newly-infected area `areanu`
(acres, from disease-center growth) into equivalent infected TPA. For each host
record with `fprob > 0` (supplied in ISCT/IND1 order) it draws the initial
root-infection proportion `PROPI(I,ISTEP,2) = RDRANP(RRNEW(idi))` from the RD
stream, then adds `ADDINF = areanu·fprob·PNSP` to the infected TPA and
`areanu·fprob·(1-PNSP)` to the inside-uninfected TPA. Reproduces the exact draw
sequence (1 `rd_ranp!` per processed host record). The OAKL/RDMREC dead-tree
re-bookkeeping is skipped when OAKL≡0 (BBCLEAR + no windthrow). Validated bit-exact
(=== outputs, draw-count == records) vs the live FVSkt oracle. Returns the parallel
output vectors in processing order.
"""
function rd_inf_kernel!(rd::RootDiseaseState, idi::Int, areanu::Float32,
                        ksp::AbstractVector{<:Integer}, fprob::AbstractVector{Float32},
                        probi_in::AbstractVector{Float32}, probiu_in::AbstractVector{Float32};
                        fint::Real, pint::Real, sptran::Float32 = 0.5f0)
    n = length(fprob)
    propi     = zeros(Float32, n)
    probi_out = copy(collect(probi_in))
    probiu_out = copy(collect(probiu_in))
    areanu <= 0.0f0 && return propi, probi_out, probiu_out
    rrnew = rd.rrnew[idi]
    @inbounds for k in 1:n
        fprob[k] <= 0.0f0 && continue             # rdinf.f FPROB(I) .LE. 0 → GOTO 400 (no draw)
        pnsp   = rd_inf_pnsp(rd, ksp[k], idi, fint, pint; sptran = sptran)
        nuinsd = areanu * fprob[k]
        addinf = nuinsd * pnsp
        propi[k]      = rd_ranp!(rd, rrnew)        # PROPI(I,ISTEP,2)
        probi_out[k]  = probi_in[k]  + addinf
        probiu_out[k] = probiu_in[k] + nuinsd * (1.0f0 - pnsp)
        rd.expinf[idi, 1] += addinf                # rdinf.f:110 EXPINF(IDI,1) (# trees newly infected)
        rd.expinf[idi, 2] += nuinsd                # rdinf.f:111 EXPINF(IDI,2) (# new trees in expanded area)
    end
    return propi, probi_out, probiu_out
end

"""
    rd_insd!(rd, idi, rriare, rridim, parea, irinit, itrn, ninsim,
             ksp, rootl, probiu, probi, propi; fint, pint, sptran) -> (rrninf, polp)

Port of the rd/rdinsd.f inside-patch infection Monte-Carlo (the reduced turnkey
path: `ninsim==1`, and NO stumps — PROBD≡0, verified for cycle 1 where inoculum is
purely live-infected roots). It is the FIRST RD-RNG consumer of the cycle and the
biggest. For each simulation it (1) selects live-infected inoculum sources — one
`rd_rann!` per (record, slot) with `PROPI > 0`, radius `ROOTL·PROPI`; (2) places
each inoculum at a random (x,y) — two `rd_rann!` each; (3) for every uninfected
host record throws `NUMTRE = min(IRINIT/ITRN, INT(PROBIU))` trial trees — two
`rd_rann!` each — and tallies root-contact overlaps to get the average infection
probability `AVGINF`, accumulating `RRNINF += PROBIU·AVGINF` and the mean
before-center overlap into `POLP` (`PROPI(I,ISTEP,1) = -POLP` downstream, a NEGATIVE
proportion flagging "before center"). The RD-RNG draw ORDER (selection → placement
→ contact) is reproduced exactly. `ksp` indexes `rd.irtspc`; `idi` is the disease.
Validated by dump-replay vs the live FVSkt oracle: RRNINF/POLP === per record AND
exact RD-RNG final S0 (cycle 1: 7949 draws = 27 selection + 62 placement + 7860
contact). Returns the raw (pre-`/NINSIM`) accumulators. The stump branch (PROBD/
ROOTD) activates once prior-cycle mortality creates stumps — a later sub-chunk.
"""
# gfortran `REAL**INTEGER` (_gfortran_pow_r4_i4) integer-power: right-to-left binary
# exponentiation squaring the base in Float32 each step. Matches the RDINSD `(1-PNSP)
# **ITROLP` rounding bit-exact (Julia's generic `^` associates differently on Float32).
@inline function rd_powi(x::Float32, n::Integer)
    n == 0 && return 1.0f0
    b = x; r = 1.0f0; m = Int(n)
    while true
        (m & 1) == 1 && (r *= b)
        m >>= 1
        m == 0 && break
        b *= b
    end
    return r
end

function rd_insd!(rd::RootDiseaseState, idi::Int, rriare::Float32, rridim::Float32,
                  parea::Float32, irinit::Int, itrn::Int, ninsim::Int,
                  ksp::AbstractVector{<:Integer}, rootl::AbstractVector{Float32},
                  probiu::AbstractVector{Float32}, probi::Array{Float32,3},
                  propi::Array{Float32,3}; fint::Real, pint::Real, sptran::Float32 = 0.5f0,
                  probd::Union{Nothing,AbstractMatrix{Float32}} = nothing,
                  rootd::Union{Nothing,AbstractMatrix{Float32}} = nothing,
                  anuinf::Union{Nothing,AbstractVector{Float32}} = nothing,
                  infisd::Union{Nothing,AbstractVector{Int32}} = nothing)
    n = length(ksp); istep = size(probi, 2)
    rrninf = zeros(Float32, n); polp = zeros(Float32, n)
    (itrn == 0 || parea == 0.0f0) && return rrninf, polp

    tr = _rdt(rd, "RDINSD")
    @inbounds for _sim in 1:ninsim
        anuinf === nothing || (anuinf[_sim] = 0.0f0)          # rdinsd.f:130 ANUINF(IRRSP,NSIMS) = 0
        # --- select live-infected inoculum sources (DO 100/95/90/85/80) ---
        rrirad = Float32[]
        irincs = 0
        capped = false
        for k in 1:n
            for it in 1:istep, ip in 1:2
                pp = propi[k, it, ip]
                pp <= 0.0f0 && continue
                rrimen = probi[k, it, ip] * rriare / (parea + 1.0f-6)
                rrimen == 0.0f0 && continue
                numtre = trunc(Int, rrimen)
                ptre   = rrimen - Float32(numtre)
                r      = rd_rann!(rd)
                r < ptre && (numtre += 1)          # rdinsd.f: R .LT. PTRE
                tr && _rdp(rd, "(' RDINSD:  NUMTRE=',I6)", numtre)
                numtre <= 0 && continue
                for _kk in 1:numtre
                    irincs += 1
                    tr && _rdp(rd, "(' RDINSD:  IRINCS=',I6)", irincs)
                    if irincs > RD_IRRTRE
                        irincs = RD_IRRTRE; capped = true; break
                    end
                    push!(rrirad, rootl[k] * pp)
                end
                capped && break
            end
            capped && break
        end
        # --- select infected dead trees / stumps (rdinsd.f DO 605/600) ---
        # RRIMEN = PROBD(irrsp,i,j)·RRIARE/(PAREA+1e-6); one rd_rann! per (i,j) with
        # PROBD>0, radius ROOTD(irrsp,i,j). PROBD≡0 at cycle 1 (no stumps) ⇒ no draws;
        # cyc2+ stumps (from RDMORT/RDEND, RDINUP-averaged) add inoculum here.
        capped = false                             # rdinsd.f:184 GOTO 110: a full list goes on to the first class with stumps
        if probd !== nothing
            for i in 1:2, j in 1:5
                rrimen = probd[i, j] * rriare / (parea + 1.0f-6)
                rrimen == 0.0f0 && continue
                numtre = trunc(Int, rrimen)
                ptre   = rrimen - Float32(numtre)
                r      = rd_rann!(rd)
                r < ptre && (numtre += 1)
                numtre <= 0 && continue
                for _kk in 1:numtre
                    irincs += 1
                    if irincs > RD_IRRTRE
                        rd.tr === nothing || rpt(rd.tr::StandState, "(' TOO MANY TREES AND STUMPS IN INSIDE                             SIMULATION')")
                        irincs = RD_IRRTRE; capped = true; break
                    end
                    push!(rrirad, rootd[i, j])
                end
                capped && break
            end
        end
        infisd === nothing || (infisd[_sim] = Int32(irincs))  # rdinsd.f:233 INFISD(IRRSP,NSIMS) = IRINCS
        irincs == 0 && continue

        # --- place inoculum randomly (DO 650) ---
        xrri = Vector{Float32}(undef, irincs); yrri = Vector{Float32}(undef, irincs)
        for it in 1:irincs
            xrri[it] = rd_rann!(rd) * rridim
            yrri[it] = rd_rann!(rd) * rridim
            it <= 3 && (rd.yrri[it] = yrri[it])
        end

        # --- infect uninfected trees by simulated contact (DO 1000/900/800/750) ---
        numtre_base = trunc(Int, Float32(irinit) / (Float32(itrn) + 1.0f-6))
        for k in 1:n
            pnsp = rd_inf_pnsp(rd, ksp[k], idi, fint, pint; sptran = sptran)
            numtre = numtre_base
            Float32(numtre) > probiu[k] && (numtre = trunc(Int, probiu[k]))
            numtre <= 0 && continue
            numolp = 0; disolp = 0.0f0; pniolp = 0.0f0
            rl = rootl[k]
            for _it in 1:numtre
                xtry = rd_rann!(rd) * rridim
                ytry = rd_rann!(rd) * rridim
                itrolp = 0
                for in_ in 1:irincs
                    dist = sqrt((xtry - xrri[in_])^2 + (ytry - yrri[in_])^2)
                    dist > (rrirad[in_] + rl) && continue
                    itrolp += 1
                    overlp = rrirad[in_] + rl - dist
                    overlp > rl && (overlp = rl)
                    disolp += overlp
                end
                if itrolp > 0
                    pniolp += rd_powi(1.0f0 - pnsp, itrolp)
                else
                    pniolp += 1.0f0
                end
                numolp += itrolp
            end
            avginf = 1.0f0 - (pniolp / (Float32(numtre) + 1.0f-6))
            rrninf[k] += probiu[k] * avginf
            anuinf === nothing || (anuinf[_sim] += probiu[k] * avginf)   # rdinsd.f:349 (the RDIOUT report)
            numolp <= 0 && continue
            temp = 1.0f0 - (disolp / Float32(numolp)) / (rl + 1.0f-6)
            temp <= 0.0f0 && (temp = -0.001f0)
            polp[k] += temp
        end
    end
    return rrninf, polp
end

# =============================================================================
# WRD 0b-3e — the per-cycle DRIVER (rd/rdtreg.f + rd/rdcntl.f) + stump lifecycle
# (rd/rdstp.f, rd/rdssiz.f, rd/rdinup.f, rd/rdinoc.f) + the LIVE engine seam.
#
# `rd_control!` runs the kernels in the RDTREG→RDCNTL call order; in the simplest case:
#
#   RDTREG: FPROB (outside density) · ROOTL (rd_root) · RDOAGM (FFPROB min-carry;
#           OAKL≡0) · RDCNTL{ DO525 RDINUP+RDINSD · DO75 RDSPRD+RDRATE · DO300
#           grow-centers+RDZERO+RDAREA+RDINF · RDMORT(+RDSTP stumps) } · RDSUM
#   [seam] RDEND (→ WK2 mortality, at FVS MORTS time) · RDGROW (→ DG/HTG) · RDINOC
#
# Bark beetles, windthrow, stump pushing and the stand-entry carryover have their own functions (rd_push!, _rd_carryover!, ...).
# =============================================================================

# rd/rdinit.f ISPS (wood type 1=resinous/2=non) + RSLOP (root-radius slope);
# PROOT≡1.0 (rdinit.f:504). Base-RD-species indexed (via IRTSPC).
const RD_ISPS = Int32[1, 1, 1, 2, 2, 1, 1, 2, 2, 1, 2, 1, 2, 2, 2, 2, 1, 2, 2, 2,
                      2, 1, 1, 2, 2, 2, 2, 1, 1, 2, 1, 1, 2, 1, 1, 2, 2, 2, 2, 2]
const RD_RSLOP = Float32[14.26, 14.26, 14.26, 14.26, 14.5, 9.35, 14.26, 14.26, 14.26, 14.26,
                         14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26,
                         14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26,
                         14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26, 14.26]
const RD_PROOT = 1.0f0
# rd/rdinit.f DECFN/YRSITF/RSITFN (idi,i,j) stump-decay coefficients + DSFAC.
# Column-major (idi fastest) exactly as the Fortran DATA fills TEMP1/2/3.
const RD_DECFN  = reshape(Float32[0.02212,0.02212,0.0,0.0,  1.2032,1.2032,1.6045,1.2834,
                                  0.02212,0.02212,0.03214,0.03214,  1.2032,1.2032,1.1459,0.9167],
                          RD_ITOTRR, 2, 2)                         # DECFN(idi,i,j)
const RD_YRSITF = reshape(Float32[2.0,2.0,1.1111,1.1111,  0.0,0.0,0.0,0.0,
                                  2.0,2.0,0.5556,0.5556,   0.0,0.0,6.6667,6.6667],
                          RD_ITOTRR, 2, 2)                         # YRSITF(idi,i,j)
const RD_RSITFN = reshape(Float32[0.166667,0.166667,0.297,0.2377,  0.0,0.0,0.0,0.0],
                          RD_ITOTRR, 2)                            # RSITFN(idi,i)
const RD_DSFAC  = Float32[1.0, 0.75]
const RD_SPYTK  = 3.0f0
const RD_SPTRAN = 0.5f0
const RD_ISTEP_MAX = 41                        # rd/RDARRY.F77 PROBI(IRRTRE,41,2)

# rd/rdssiz.f — stump size class from DBH vs STCUT breakpoints.
@inline function _rd_ssiz(a::Float32, stcut)
    @inbounds for j in 2:5
        (a < stcut[j-1] || a > stcut[j]) && continue
        return j - 1
    end
    return 5
end

# rd/rdstp.f — add DEN infected stumps of record ISP (dbh, live root radius RTD)
# to the PROBDA/DBHDA/ROOTDA stump lists (weighted-average DBHDA/ROOTDA). ISTFLG=0
# ⇒ idi is the record's disease type. Shared by RDMORT (RDKILL) and RDEND (DIENAT).
function rd_stp!(rd::RootDiseaseState, d,
                 isp::Integer, dbh::Float32, rtd::Float32, den::Float32)
    tr = _rdt(rd, "RDSTP")
    tr && _rdp(rd, "(' Begin RDSTP : ICYC, ISL, IISP, DEN, DIAM, RTD = ',I5,I5,I5,F8.3,F8.3,F8.3)", dbg_icyc(rd.tr),
               _rd_ssiz(dbh, rd.stcut), isp, den, dbh, rtd)
    den <= 0.0f0 && return
    base = Int(rd.irtspc[isp])
    maxrr = Int(rd.maxrr)
    idi = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
    idi <= 0 && return
    ist = max(1, Int(rd.istep))
    is  = Int(RD_ISPS[base])
    isl = _rd_ssiz(dbh, rd.stcut)
    rotd = rtd * rd.pcolo[base, idi]
    old  = d.probda[idi, is, isl, ist]
    tst  = old + den
    tr && _rdp(rd, "(' In RDSTP : IST, IS, ROTD, TST = ',2(' ',I5), 3(' ', F8.3))", ist, is, rotd, tst)
    @inbounds begin
        d.dbhda[idi, is, isl, ist]  = ((d.dbhda[idi, is, isl, ist]  * old) + (dbh  * den)) / tst
        d.rootda[idi, is, isl, ist] = ((d.rootda[idi, is, isl, ist] * old) + (rotd * den)) / tst
        d.probda[idi, is, isl, ist] = old + den
        if tr
            _rdp(rd, "(' In RDSTP : IDI, IS, ISL, IST = ', 4I5)", idi, is, isl, ist)
            _rdp(rd, "(' End RDSTP : DBHDA, ROOTDA, PROBDA = ', 3(' ',F10.5))", d.dbhda[idi, is, isl, ist], d.rootda[idi, is, isl, ist],
                 d.probda[idi, is, isl, ist])
        end
    end
    return
end

"""
    RDDriver

The per-cycle working state for the WRD driver — the 3-D PROBI/PROPI (record order),
PROBIT/PROBIU/FPROB/FFPROB/ROOTL, RRKILL/RDKILL, per-center RRATES, the stump lists
(PROBDA/DBHDA/ROOTDA/DECRAT/JRAGED + the RDINUP-averaged PROBD/DBHD/ROOTD), and the
RDEND carry arrays (WK22/RROOTT/DPROB + the all-zero OAKL/BBKILL). Sized to the tree
list at `rd_build_driver!`; rebuilt if the record count changes (COMCUP).
"""
mutable struct RDDriver
    n::Int
    probi::Array{Float32,3}
    propi::Array{Float32,3}
    probit::Vector{Float32}
    probiu::Vector{Float32}
    fprob::Vector{Float32}
    ffprob::Matrix{Float32}       # (n,2)
    rootl::Vector{Float32}
    rrkill::Vector{Float32}
    rdkill::Vector{Float32}
    wk22::Vector{Float32}
    rroott::Vector{Float32}
    rrates::Matrix{Float32}       # (ITOTRR,100)
    rrrate::Vector{Float32}       # (ITOTRR)
    areanu::Vector{Float32}       # (ITOTRR)
    shcent::Array{Float32,3}      # (ITOTRR,100,3)
    nscen::Vector{Int32}          # (ITOTRR)
    icensp::Matrix{Int32}         # (ITOTRR,100)
    probda::Array{Float32,4}      # (ITOTRR,2,5,41)
    dbhda::Array{Float32,4}
    rootda::Array{Float32,4}
    decrat::Array{Float32,4}
    jraged::Array{Int32,4}
    probd::Array{Float32,3}       # (ITOTRR,2,5)
    dbhd::Array{Float32,3}
    rootd::Array{Float32,3}
    oakl::Matrix{Float32}         # (3,n) — all zero (no bark beetles/windthrow)
    bbkill::Matrix{Float32}
    dprob::Array{Float32,3}       # (n,4,3)
end

# Build the driver from the LSTART per-record state (rd.probi/propi/probiu/fprob are
# in record order; slot (1,1) holds the initial infection). PROBIT via RDSUM.
function rd_build_driver!(rd::RootDiseaseState, n::Int)
    R = RD_ITOTRR; S = RD_ISTEP_MAX
    d = RDDriver(n,
        zeros(Float32, n, S, 2), zeros(Float32, n, S, 2),
        zeros(Float32, n), zeros(Float32, n), zeros(Float32, n),
        zeros(Float32, n, 2), zeros(Float32, n),
        zeros(Float32, n), zeros(Float32, n), zeros(Float32, n), zeros(Float32, n),
        zeros(Float32, R, 100), zeros(Float32, R), zeros(Float32, R),
        zeros(Float32, R, 100, 3), zeros(Int32, R), zeros(Int32, R, 100),
        zeros(Float32, R, 2, 5, S), zeros(Float32, R, 2, 5, S), zeros(Float32, R, 2, 5, S),
        zeros(Float32, R, 2, 5, S), zeros(Int32, R, 2, 5, S),
        zeros(Float32, R, 2, 5), zeros(Float32, R, 2, 5), zeros(Float32, R, 2, 5),
        zeros(Float32, 3, n), zeros(Float32, 3, n), zeros(Float32, n, 4, 3))
    @inbounds for i in 1:min(n, length(rd.probi))
        d.probi[i, 1, 1] = rd.probi[i]
        d.propi[i, 1, 1] = rd.propi[i]
        d.probiu[i]      = rd.probiu[i]
        d.fprob[i]       = rd.fprob[i]
    end
    rd_sum!(d.probit, d.probi, Int(rd.istep))
    _rd_apply_stread!(rd, d)                         # STREAD inventory stumps (rdin.f option 21)
    isempty(rd.stread_pend) || _rd_mute(() -> rd_inoc_decay!(rd, d, 0; licall = true), rd)   # rdsetp.f RDINOC(.TRUE.) on those stumps
    return d
end

# Host records of the ACTIVE disease type (IDITYP==IRRSP), in FVS ISCT/IND1 processing
# order: species ascending, stable within species by record index. The RD-RNG consumers
# (RDINSD/RDSPRD/RDINF) run INSIDE the RDCNTL DO-525/75/300 `IRRSP=MINRR,MAXRR` loop and
# each skip records of a different disease type (`IF (IDI .NE. IRRSP) GOTO ...`,
# rdinsd.f:94/139/278/373, rdsprd.f, rdinf.f). For the single-disease turnkey MINRR=MAXRR,
# the active type is `idi = MAXRR` (rd_control!). Records of an INACTIVE host disease type
# (IDITYP≠MAXRR when MAXRR<3) carry PROBIU sized by that type's default PAREA (=25 ≫ SAREA),
# so including them here inflates the RDINSD inoculum-density denominator (SMIU) — collapsing
# RRIARE and, with it, all inside-patch infection (and it desynchronises the RD-RNG stream by
# drawing for records the oracle never visits). MAXRR≥3 ⇒ IDI≡MAXRR ⇒ every host record kept.
# The non-RNG kernels (RDMORT/RDEND/RDGROW) run ONCE outside that loop over ALL records, each
# using the record's own IDITYP, so they are unaffected by this filter.
_rd_host_order(rd::RootDiseaseState, s::StandState) = _rd_host_order(rd, s, Int(rd.maxrr))
function _rd_host_order(rd::RootDiseaseState, s::StandState, irrsp::Int)
    t = s.trees; maxrr = Int(rd.maxrr); irt = rd.irtspc
    order = Int[]
    @inbounds for i in 1:t.n
        ksp = Int(t.species[i]); ksp == 0 && continue
        base = Int(irt[ksp])
        idi = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
        (idi <= 0 || idi != irrsp) && continue      # skip non-host + other-type (IDI≠IRRSP)
        push!(order, i)
    end
    # FVS IND1 order (setup.f/spesrt.f): species-major, then within species by the LNKCHN/TRIPLE
    # lineage key — NOT the physical record index. After TRIPLE (reass.f) the chain is the U,C,L
    # interleave [nlive+2p-1, p, nlive+2p] per parent p, which `t.sort_key` encodes (triple_records!:
    # upper=3kk, central=3kk+1, lower=3kk+2). The RD-RNG consumers (RDINSD/RDSPRD) walk this exact IND1
    # order, so the record→draw mapping must too — else the inside-infection RRNINF distributes to the
    # wrong DBH class ⇒ wrong stump DBHDA ⇒ the inoculum decays away instead of sustaining the disease.
    sort!(order; by = i -> (Int(t.species[i]), t.sort_key[i]))
    return order
end

# rd/rdinup.f — weighted-average the per-timestep stump lists into PROBD/DBHD/ROOTD.
function rd_inup!(rd::RootDiseaseState, d::RDDriver, idi::Int)
    istep = Int(rd.istep)
    @inbounds for i in 1:2, j in 1:5
        pd = 0.0f0; db = 0.0f0; rt = 0.0f0
        for k in 1:istep
            p = d.probda[idi, i, j, k]
            p <= 0.0f0 && continue
            pd += p
            db += d.dbhda[idi, i, j, k]  * p
            rt += d.rootda[idi, i, j, k] * p
        end
        d.probd[idi, i, j] = pd
        d.dbhd[idi, i, j]  = db / (pd + 1.0f-6)
        d.rootd[idi, i, j] = rt / (pd + 1.0f-6)
    end
    return
end

# rd/rdzero.f — remove centers whose radius shrank to ≤0.01 (never fires when
# every center grows; ported faithfully). Compacts PCENTS/RRATES/SHCENT/ICENSP.
function rd_zero_centers!(rd::RootDiseaseState, d::RDDriver, idi::Int)
    P = rd.pcents
    _rdt(rd, "RDZERO") && _rdp(rd, "(' STARTING RDZERO')")
    icent = Int(rd.ncents[idi])
    @inbounds for icen in icent:-1:1
        P[idi, icen, 3] > 0.01f0 && continue
        rd.ncents[idi] -= Int32(1)
        d.shcent[idi, icen, 2] > 0.0f0 && (d.nscen[idi] -= Int32(1))
        for jcen in icen:icent-1
            for k in 1:3
                P[idi, jcen, k] = P[idi, jcen+1, k]
                d.shcent[idi, jcen, k] = d.shcent[idi, jcen+1, k]
            end
            d.icensp[idi, jcen] = d.icensp[idi, jcen+1]
            d.rrates[idi, jcen] = d.rrates[idi, jcen+1]
        end
        if Int(rd.ncents[idi]) == icent - 1
            d.icensp[idi, icent] = Int32(0); d.rrates[idi, icent] = 0.0f0
            for k in 1:3
                P[idi, icent, k] = 0.0f0; d.shcent[idi, icent, k] = 0.0f0
            end
        end
    end
    return
end

# rd/rdinoc.f (LICALL=.FALSE.) — decay the stump root radius each cycle.
# LICALL=.TRUE. (RDSETP, the inventory stumps): each class decays over JINT = |JRAGED| years (its years since death,
# STREAD/RDPRIN store −age) and JRAGED restarts at 0.
function rd_inoc_decay!(rd::RootDiseaseState, d::RDDriver, fint::Real; licall::Bool = false)
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); istep = Int(rd.istep)
    jint = trunc(Int, Float32(fint))
    tr = _rdt(rd, "RDINOC")
    tr && _rdp(rd, "(' Begin RDINOC, Cycle = ', I5,' LICALL=',L)", dbg_icyc(rd.tr), licall)
    @inbounds for idi in minrr:maxrr, i in 1:2, j in 1:5, k in 1:istep
        tr && _rdl(rd, "IN RDINOC: IDI=", idi, " I=", i, " J=", j, " K=", k)
        (d.probda[idi,i,j,k] == 0.0f0 || d.dbhda[idi,i,j,k] == 0.0f0) && continue
        if licall                                   # JINT carries to later classes (rdinoc.f:110-113)
            jint = abs(Int(d.jraged[idi,i,j,k])); d.jraged[idi,i,j,k] = Int32(0)
        end
        dbhda = d.dbhda[idi,i,j,k]
        rotsit = rd.rsitfn[idi,1] * dbhda + rd.rsitfn[idi,2]
        d.rootda[idi,i,j,k] < rotsit && (d.rootda[idi,i,j,k] = rotsit)
        jrsit = dbhda <= 12.0f0 ?
            trunc(Int, rd.yrsitf[idi,1,1]*dbhda + rd.yrsitf[idi,2,1]) :
            trunc(Int, rd.yrsitf[idi,1,2]*dbhda + rd.yrsitf[idi,2,2])
        tr && _rdl(rd, "IN RDINOC: DBHDA=", dbhda, " JINT=", jint, " JRAGED=", d.jraged[idi,i,j,k], " ROTSIT=", rotsit, " JRSIT=", jrsit,
                   "PROBDA=", d.probda[idi,i,j,k], " RSITFN1=", rd.rsitfn[idi,1], " RSITFN2=", rd.rsitfn[idi,2])
        if d.jraged[idi,i,j,k] <= 0
            if d.decrat[idi,i,j,k] <= 0.0f0
                d.decrat[idi,i,j,k] = dbhda <= 12.0f0 ?
                    (rd.decfn[idi,1,1]*d.rootda[idi,i,j,k] + rd.decfn[idi,2,1]) / RD_DSFAC[i] :
                    (rd.decfn[idi,1,2]*d.rootda[idi,i,j,k] + rd.decfn[idi,2,2]) / RD_DSFAC[i]
                droots = d.rootda[idi,i,j,k] - rotsit
                tminlf = Float32(jrsit) + droots / d.decrat[idi,i,j,k]
                tr && _rdl(rd, "IN RDINOC: DECRAT=", d.decrat[idi,i,j,k], " ROOTDA=", d.rootda[idi,i,j,k], " DROOTS=", droots,
                           " TMINLF=", tminlf, " XMINLF=", rd.xminlf[idi])
                tminlf < rd.xminlf[idi] &&
                    (d.decrat[idi,i,j,k] = droots / (rd.xminlf[idi] - Float32(jrsit)))
            end
            rtodec = d.decrat[idi,i,j,k] * Float32(jint)
            rtrem  = d.rootda[idi,i,j,k] - rtodec
            if rtrem < rotsit
                rtodec = d.rootda[idi,i,j,k] - rotsit
                rtodec < 0.0f0 && (rtodec = 0.0f0)
                d.jraged[idi,i,j,k] = jint - trunc(Int, rtodec / d.decrat[idi,i,j,k])
                rtrem = rotsit
            end
            d.rootda[idi,i,j,k] = rtrem
        else
            d.jraged[idi,i,j,k] += jint
        end
        if d.jraged[idi,i,j,k] > jrsit
            d.probda[idi,i,j,k] = 0.0f0; d.dbhda[idi,i,j,k] = 0.0f0
            d.jraged[idi,i,j,k] = Int32(0); d.rootda[idi,i,j,k] = 0.0f0
        end
    end
    tr && _rdp(rd, "(' End RDINOC, Cycle = ', I5)", dbg_icyc(rd.tr))
    return
end

# =============================================================================
# rd/rdoagm.f + rd/rdbb1.f/rdbb3.f/rdbb4.f (+ rd/rdcsd.f) + rd/rdbbdo.f — the bark beetles. The BBTYPE1/3/4 keywords
# (rdin.f options 15/17/32) schedule activities 2415/2417/2432; with none scheduled and no BBCLEAR, RDIN END schedules the
# three defaults in cycle 1 (rdin.f:1157-1247). Each cycle RDOAGM (inside RDTREG, before RDCNTL) runs RDBB1, RDBB3 and
# RDBB4: each OPFINDs its activities due this cycle and, per activity ("race"), tests its outbreak criterion — RDBB1 the
# host's stand density by RDCSD (stems/acre, or Reineke SDI after DNSCALC), RDBB3 the infected host stems per diseased
# acre, RDBB4 those plus the last two years' dead (and PCOLO ≥ the minimum infection) — and, when met, OPDONEs it and
# appends a beetle (HOST, MINDBH, MININF, ORATE, OFRATE, IURATE, IIRATE) to the NUMBB list (≤ 3·MAXSP). Unless one of
# the races is ONLY1X, every activity of that type dated IY(ICYC) — done or not — is OPCOPYed to IY(ICYC+1), so the
# beetle is tried again next cycle (an activity dated mid-cycle is never copied). RDBBDO then kills, per record, the
# MAX rate of the listed beetles of its species with MINDBH ≤ DBH: inside-infected (IIRATE, or IURATE below MININF),
# inside-uninfected (IURATE) and outside (ORATE, fringe OFRATE) stems, booking OAKL/BBKILL/RRKILL/RROBNK and stumps.
# HOST is the variant species index (rdinit.f RROBTS defaults are indices: 10, 3, 4, 10).
# =============================================================================

# OPDONE / OPDEL1 of activity `k`, here and in the report's store.
_rd_done!(rd::RootDiseaseState, s::StandState, k::Int; del::Bool = false, rank::Int = _OP_OWN) =
    (rd.act_done[k] = true; op_act!(s, rd.acts[k][2], rd.acts[k][3], del ? -1 : Int(current_cycle_year(s)); rank); nothing)

# OPCOPY(iact, IY(ICYC), IY(ICYC+1)) (base/opadd.f:95-139): every activity `iact` whose date is IY(ICYC), done or not,
# is copied (not done) to IY(ICYC+1).
function _rd_opcopy!(rd::RootDiseaseState, s::StandState, iact::Int)
    icyc = Int(s.control.cycle) + 1
    y1 = Int(cycle_year_at(s.control, icyc - 1)); y2 = Int(cycle_year_at(s.control, icyc))
    @inbounds for k in 1:length(rd.acts)
        idt, ia, pr = rd.acts[k]
        (ia == iact && expn_date(s.control, idt) == y1) || continue
        push!(rd.acts, (run_dated(y2), ia, pr)); push!(rd.act_done, false)
    end
    op_copy!(s, iact, y1, y2)
    return
end

# The IND1 records of species `isp` (ISCT(ISP,1)..ISCT(ISP,2)); empty ⇔ ISCT(ISP,1) = 0.
_rd_sp_records(s::StandState, ind1::Vector{Int}, isp::Int) = Int[i for i in ind1 if Int(s.trees.species[i]) == isp]

# rd/rdcsd.f — the RDBB1 outbreak test: is host `ispi`'s density ≥ THRESH? REINEK (DNSCALC) picks METHOD stems/acre or
# Reineke SDI (REINEK(1)), SPACE whole stand or outside the patches (REINEK(2)) and DTYPE living or living + the last two
# years' dead (REINEK(3)); REINEK(4) = the SDI slope. The stem method sums the host's DBH ≥ DBHLIM records (IND1 order);
# the SDI method ALL records (record order), with PROBL (PROB at RDSETP/RDESTB) for the whole-stand space.
function _rd_csd(rd::RootDiseaseState, s::StandState, d, ispi::Int, dbhlim::Float32, thresh::Float32, fintf::Float32,
                 proakl::Matrix{Float32}, prankl::Vector{Float32}, recs::Vector{Int})
    t = s.trees; n = t.n; maxrr = Int(rd.maxrr); sarea = rd.sarea
    sdi = rd.reinek[1] != 0f0; outsde = rd.reinek[2] != 0f0; allx = rd.reinek[3] != 0f0
    reislp = rd.reinek[4]
    rrtype = maxrr < 3 ? Int(rd.idityp[Int(rd.irtspc[ispi])]) : maxrr
    parea_t = rrtype > 0 ? rd.parea[rrtype] : 0f0
    tr = _rdt(rd, "RDCSD")
    if tr
        _rdl(rd, "ENTER RDCSD: ISPI=", ispi, " DBHLIM=", dbhlim, "THRESH=", thresh, " CRIT=", false)
        _rdl(rd, "IN RDCSD: METHOD=", sdi ? 2 : 1, " SPACE=", outsde ? 1 : 0, " DTYPE=", allx ? 0 : 1, " REISLP=", reislp)
        _rdl(rd, "IN RDCSD: RRTYPE=", rrtype, " PAREA=", parea_t, " SAREA=", sarea)
    end
    (outsde && parea_t >= sarea) && (tr && _rdl(rd, "EXIT: RDCSD"); return false)
    twf = 2f0 / fintf
    tr && _rdl(rd, sdi ? "IN RDCSD: CALC METHOD 2 - SDI" : "IN RDCSD: CALC METHOD 1 - STEMS")
    if !sdi
        nsum = 0f0; dosum = 0f0
        @inbounds for i in recs
            t.dbh[i] < dbhlim && continue
            dosum += d.fprob[i]
            allx && (nsum += twf * proakl[RD_DSO, i])
            if !outsde
                nsum = nsum + d.probit[i] + d.probiu[i]
                allx && (nsum += twf * (proakl[RD_DSII, i] + proakl[RD_DSIU, i] + prankl[i]))
            end
        end
        totden = !outsde ? (nsum + dosum * (sarea - parea_t)) / sarea : dosum + nsum / (sarea - parea_t)
        tr && (_rdl(rd, "IN RDCSD: DOSUM=", dosum, " NSUM=", nsum, " TOTDEN=", totden, " CRIT=", totden >= thresh); _rdl(rd, "EXIT: RDCSD"))
        return totden >= thresh
    end
    nsum = 0f0; basum = 0f0
    piby4 = 0.785398163f0; piaby4 = piby4 * sarea
    tr && _rdl(rd, outsde ? "IN RDCSD: SPACE = OUTSIDE" : "IN RDCSD: SPACE = ALL")
    if !outsde
        @inbounds for i in 1:n
            pl = i <= length(rd.probl) ? rd.probl[i] : 0f0
            d2 = t.dbh[i] * t.dbh[i]
            nsum += pl * sarea
            basum += pl * piaby4 * d2
            if allx
                temp = twf * (proakl[RD_DSO, i] + proakl[RD_DSII, i] + proakl[RD_DSIU, i] + prankl[i])
                nsum += temp; basum += temp * piby4 * d2
            end
        end
        totden = nsum / sarea
    else
        rrfree = sarea
        for rt in Int(rd.minrr):maxrr; rrfree -= rd.parea[rt]; end
        @inbounds for i in 1:n
            d2 = t.dbh[i] * t.dbh[i]
            temp = d.fprob[i] * rrfree
            nsum += temp; basum += temp * piby4 * d2
            if allx
                rt = maxrr < 3 ? Int(rd.idityp[Int(rd.irtspc[Int(t.species[i])])]) : maxrr
                pa = rt > 0 ? rd.parea[rt] : 0f0
                temp = twf * proakl[RD_DSO, i] * rrfree / (sarea - pa)
                nsum += temp; basum += temp * piby4 * d2
            end
        end
        totden = nsum / rrfree
    end
    if !(nsum > 0f0)
        tr && (_rdl(rd, "IN RDCSD: NSUM=", nsum, " ASD=", 0f0, " SDIVAL=", 0f0, " CRIT=", false); _rdl(rd, "EXIT: RDCSD"))
        return false
    end
    asd = sqrt(basum / (nsum * piby4))
    sdival = powf(10f0, (log10f(totden) - (reislp * log10f(asd))) + reislp)
    tr && (_rdl(rd, "IN RDCSD: NSUM=", nsum, " ASD=", asd, " SDIVAL=", sdival, " CRIT=", sdival >= thresh); _rdl(rd, "EXIT: RDCSD"))
    return sdival >= thresh
end

"""
    rd_bark_beetles!(rd, s, fint, proakl, prankl, rrobnk)

rd/rdoagm.f RDBB1 → RDBB3 → RDBB4 → RDBBDO on the (already-tripled) tree list, inside RDTREG before RDINSD: the scheduled
beetles' outbreak tests (OPFIND/OPDONE/OPCOPY of activities 2415/2417/2432) and their mortality. Reduces PROBI, books
OAKL/BBKILL (for RDEND), RRKILL, RROBNK (per species) and the stumps. `proakl` = the previous cycle's OAKL (3×n),
`prankl` its RDKILL.
"""
function rd_bark_beetles!(rd::RootDiseaseState, s::StandState, fint::Real,
                          proakl::Matrix{Float32}, prankl::Vector{Float32}, rrobnk::Vector{Float32})
    d = rd.driver::RDDriver; t = s.trees; n = t.n
    n == 0 && return                                   # RDBB1 GOTO 1000 / RDBB3, RDBB4 RETURN: no OPFIND, no OPCOPY
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); irt = rd.irtspc; nsp = nspecies(s.variant)
    istep = max(1, Int(rd.istep)); sarea = rd.sarea; fintf = Float32(fint)
    twf = 2.0f0 / fintf
    iyc = Int(s.control.cycle_year[Int(s.control.cycle) + 1])
    _rrtype(sp) = maxrr < 3 ? Int(rd.idityp[Int(irt[sp])]) : maxrr
    @inbounds for idi in minrr:maxrr; rd.fringe[idi] = 0f0; end          # rdoagm.f DO 750
    ind1 = species_major_order(s)
    wnd = rd_owin!(rd, s, d, ind1)                     # rdoagm.f: CALL RDOWIN (WINDTHR) before the beetles
    bbs = NTuple{7,Float32}[]                          # (HOST, MINDBH, MININF, ORATE, OFRATE, IURATE, IIRATE)
    addbb!(b) = (length(bbs) < 3 * nsp ? push!(bbs, b) : (bbs[end] = b))   # NUMBB capped at 3·MAXSP (overwrites the last)

    for (iact, typ) in ((2415, 1), (2416, 2), (2417, 3), (2432, 4))
        tr = typ == 1 && _rdt(rd, "RDBB1")
        tr && _rdl(rd, "ENTER RDBB1")
        due = _rd_opfind(rd, s, iact)
        isempty(due) && (tr && _rdl(rd, "EXIT RDBB1"); continue)       # NTODO ≤ 0 ⇒ RETURN before OPCOPY
        nocopy = false
        for (kr, k) in enumerate(due)
            pr = rd.acts[k][3]
            tr && _rdl(rd, "IN RDBB1: RACE=", kr, " PRMS=", pr[1:5])
            ispi = trunc(Int, pr[1]); dbhlim = pr[2]; thresh = pr[3]
            once = trunc(Int, (typ == 1 || typ == 2) ? pr[5] : typ == 3 ? pr[6] : pr[9]) == 1
            recs = 1 <= ispi <= nsp ? _rd_sp_records(s, ind1, ispi) : Int[]
            if !isempty(recs)                          # ISCT(ISPI,1) ≠ 0
                if typ == 2                            # rdbb2.f: the stems windthrown this cycle (RDOWIN's WINDSP)
                    (wnd === nothing || !(wnd.windsp[ispi, 3] > 0.0f0)) && @goto next_race
                    clsuml = 0f0; clsumi = 0f0; spsuml = 0f0; spsumi = 0f0
                    for i in wnd.isteml
                        Int(t.species[i]) == ispi || continue
                        spsuml += wnd.windwl[i]
                        t.dbh[i] < dbhlim && continue
                        clsuml += wnd.windwl[i]
                    end
                    for i in wnd.istemi
                        Int(t.species[i]) == ispi || continue
                        spsumi += wnd.windwi[i]
                        t.dbh[i] < dbhlim && continue
                        clsumi += wnd.windwi[i]
                    end
                    spsuml < 1f-3 && (spsuml = 1f-3); spsumi < 1f-3 && (spsumi = 1f-3)
                    clcnt = (wnd.windsp[ispi, 1] * clsuml / spsuml) + (wnd.windsp[ispi, 2] * clsumi / spsumi)
                    (clcnt / sarea) < thresh && @goto next_race
                    _rd_done!(rd, s, k)
                    clkill = clcnt * pr[4]
                    tdens = 0f0
                    for i in recs; t.dbh[i] < dbhlim && continue; tdens += rd.probl[i]; end
                    tstem = tdens * sarea
                    mort = clkill < tstem ? clkill / tstem : 1.0f0
                    addbb!((Float32(ispi), dbhlim, 0f0, mort, mort, mort, mort))
                elseif typ == 1                        # rdbb1.f
                    crit = _rd_csd(rd, s, d, ispi, dbhlim, thresh, fintf, proakl, prankl, recs)
                    tr && _rdl(rd, "IN RDBB1: CRIT=", crit)
                    if crit
                        _rd_done!(rd, s, k)
                        addbb!((Float32(ispi), dbhlim, 0f0, pr[4], pr[4], pr[4], pr[4]))
                        tr && _rdl(rd, "IN RDBB1: NUMBB=", length(bbs))
                    end
                else                                   # rdbb3.f / rdbb4.f
                    rrtype = _rrtype(ispi)
                    pa = rrtype > 0 ? rd.parea[rrtype] : 0f0
                    rrotex = pr[5]
                    ok = pa > 0f0 && (typ == 3 || rd.pcolo[Int(irt[ispi]), rrtype] >= rrotex)
                    if ok
                        stems = 0f0
                        for i in recs
                            t.dbh[i] < dbhlim && continue
                            for ik in 1:istep, ip in 1:2
                                d.propi[i, ik, ip] < rrotex && continue
                                stems = typ == 3 ? stems + d.probi[i, ik, ip] : stems + (twf * d.probi[i, ik, ip])
                            end
                            typ == 4 && (stems = stems + (twf * (proakl[RD_DSII, i] + prankl[i])))
                        end
                        if (stems / pa) >= thresh
                            _rd_done!(rd, s, k)
                            if typ == 3
                                addbb!((Float32(ispi), dbhlim, rrotex, 0f0, 0f0, 0f0, pr[4]))
                            else
                                addbb!((Float32(ispi), dbhlim, rrotex, pr[8], pr[7], pr[6], pr[4]))
                                # rdbb4.f:171-212: the first outbreak of the cycle on this type sizes the FRINGE — the area
                                # the centers would add if every radius grew by 2·RRJINC (RDAREA), PAREA/OOAREA restored.
                                if rd.fringe[rrtype] <= 0f0 && rd.ncents[rrtype] != 0
                                    preva = copy(rd.parea); prevb = copy(rd.ooarea)
                                    xxxx = 2.0f0 * rd.rrjinc[rrtype]
                                    for ic in 1:Int(rd.ncents[rrtype])
                                        rd.pcents[rrtype, ic, 3] <= 0 && continue
                                        rd.pcents[rrtype, ic, 3] += xxxx
                                    end
                                    rd.irrsp = Int32(rrtype)
                                    rd_area!(rd, false)
                                    rd.fringe[rrtype] = max(0f0, rd.parea[rrtype] - preva[rrtype])
                                    rd.parea .= preva; rd.ooarea .= prevb
                                    for ic in 1:Int(rd.ncents[rrtype])
                                        rd.pcents[rrtype, ic, 3] <= 0 && continue
                                        rd.pcents[rrtype, ic, 3] -= xxxx
                                    end
                                end
                            end
                        end
                    end
                end
            end
            @label next_race
            once && (nocopy = true)
        end
        nocopy || _rd_opcopy!(rd, s, iact)
        tr && _rdl(rd, "EXIT RDBB1")
    end
    isempty(bbs) && return
    tr = _rdt(rd, "RDBBDO")
    tr && _rdl(rd, "ENTER: RDBBDO")
    _ = iyc

    # --- RDBBDO: per record the MAX rate over the listed beetles of its species with MINDBH ≤ DBH ---
    @inbounds for i in 1:n
        ispi = Int(t.species[i]); ispi == 0 && continue
        rrtype = _rrtype(ispi)
        dbhi = t.dbh[i]
        tr && _rdl(rd, "IN: RDBBDO I=", i, " ISPI=", ispi, " RRTYPE=", rrtype)
        totded = 0.0f0
        for ik in 1:istep, ip in 1:2
            d.probi[i, ik, ip] == 0.0f0 && continue
            maxkl = 0.0f0
            for b in bbs
                (Int(b[1]) == ispi && b[2] <= dbhi) || continue
                if b[3] <= d.propi[i, ik, ip]
                    b[7] > maxkl && (maxkl = b[7])
                else
                    b[6] > maxkl && (maxkl = b[6])
                end
            end
            maxkl > 0.0f0 || continue
            numded = d.probi[i, ik, ip] * maxkl
            d.probi[i, ik, ip] -= numded
            d.oakl[RD_DSII, i]   += numded
            d.bbkill[RD_DSII, i] += numded
            d.rrkill[i]          += numded
            rrobnk[ispi]         += numded
            totded += numded
        end
        totded > 0.0f0 && rd_stp!(rd, d, ispi, dbhi, d.rootl[i], totded)
        if d.probiu[i] != 0.0f0
            maxkl = 0.0f0
            for b in bbs
                (Int(b[1]) == ispi && b[2] <= dbhi && b[6] > maxkl) && (maxkl = b[6])
            end
            tr && _rdl(rd, "IN: RDBBDO PROBIU=", d.probiu[i], " MAXKL=", maxkl, " KILL INSIDE UNINFECTED")
            if maxkl > 0.0f0
                numded = d.probiu[i] * maxkl
                d.oakl[RD_DSIU, i]   += numded
                d.bbkill[RD_DSIU, i] += numded
                rrobnk[ispi]         += numded
                tr && _rdl(rd, "IN: RDBBDO NUMDED=", numded, " DSIU=", RD_DSIU, " OAKL=", d.oakl[RD_DSIU, i], " BBKILL=",
                           d.bbkill[RD_DSIU, i], " RROBNK=", rrobnk[ispi])
            end
        end
        if d.fprob[i] != 0.0f0
            maxkl = 0.0f0; maxfkl = 0.0f0
            for b in bbs
                (Int(b[1]) == ispi && b[2] <= dbhi) || continue
                b[4] > maxkl  && (maxkl  = b[4])
                b[5] > maxfkl && (maxfkl = b[5])
            end
            if maxkl > 0.0f0 || maxfkl > 0.0f0
                fr = rrtype > 0 ? rd.fringe[rrtype] : 0f0
                pa = rrtype > 0 ? rd.parea[rrtype] : 0f0
                numdef = d.fprob[i] * fr * maxfkl
                numded = d.fprob[i] * (sarea - pa - fr) * maxkl + numdef
                d.bbkill[RD_DSO, i] += numded
                d.oakl[RD_DSO, i]   += numded
                rrobnk[ispi]        += numded
                d.ffprob[i, 2] -= d.ffprob[i, 2] * maxfkl
            end
        end
    end
    rd_sum!(d.probit, d.probi, istep)                  # rdbbdo.f: CALL RDSUM
    tr && _rdl(rd, "EXIT: RDBBDO")
    return
end

# rd/rdbout.f (BBOUT) → dbsqlite/dbsrd.f DBSRD3 (RDBBMORT): after RDBBDO, per species the beetle kill by 5-inch DBH
# class (BBKILL(DSII/DSIU/DSO), record order), its per-acre totals over the patch (inside) / the rest of the stand
# (outside), the stems alive before the attack, and the stand total — one row per species with RROBNK > 0, dated
# IY(ICYC+1). The metric (BC) RDBOUT writes no DBSRD3 rows.
# Fortran edit descriptors for the RD text reports: Fw.d (gfortran rounds the exact binary value half-to-even, like C's
# printf; w.0 prints the trailing '.'; a value too wide for w prints w asterisks) and Iw.
function _rdF(x::Real, w::Int, d::Int)
    t = @sprintf("%.*f", d, Float64(x))
    d == 0 && (t *= ".")
    length(t) > w && startswith(t, "0.") && (t = t[2:end])
    length(t) > w && startswith(t, "-0.") && (t = "-" * t[3:end])
    return length(t) > w ? "*"^w : lpad(t, w)
end
_rdI(n::Integer, w::Int) = (t = string(n); length(t) > w ? "*"^w : lpad(t, w))
# genrpt.f GENPRT: each general-report record, written '(1X,I5,…)', is read back '(1X,I5,1X,A)' into CHARACTER*140 RECORD and
# written TRIM(RECORD): column 8 on (≤ 140 chars), trailing blanks dropped. `body` is the record from column 8.
_rd_genprt(body::AbstractString) = rstrip(first(body, 140))

"""
    rd_bout!(rd, s, rrobnk)

rd/rdbout.f (RDOAGM, `IF (IBBOUT .GT. 0) CALL RDBOUT`): the bark-beetle mortality report. At ISTEP = 2 (its first call)
GETID gives it a general-report id and the table head is written; then, if IROOT ≠ 0, one block per species the beetles
killed (RROBNK > 0): the kills by 5-inch DBH class (7 classes) inside infected / inside uninfected / outside the patches,
the row totals, the species total and the trees before the attack, per acre of the respective area — or `no beetle kill`.
The records go to the general report (rd.bbout_lines, as GENPRT prints them into the .out); the imperial run also sends
each species block to FVS_RD_Beetle (DBSRD3, rd.bb_rows, when DATABASE RDBBMORT is on). The metric (BC/ON) run writes
the same table per hectare (/ACRtoHA, FORMATs 1215/1225/1235) and no database rows.
"""
function rd_bout!(rd::RootDiseaseState, s::StandState, rrobnk::Vector{Float32})
    lm = _rd_lmtric(s)
    L = rd.bbout_lines
    if Int(rd.istep) == 2                               # rdbout.f:114-149 GETID + the table head
        rd.bbout_id = true; (push!(rd.genrpt, :bb); gen_id!(s, :bb))
        push!(L, "", "")                                # '(2(/1X,I5))' — the leading empty record has no id (IR = 0)
        stars = _rd_genprt("* "^63)
        push!(L, stars, _rd_genprt(" "^50 * "WESTERN ROOT DISEASE MODEL"), stars)
        push!(L, _rd_genprt(" "^33 * "STAND ID= " * first(rpad(s.plot.stand_id, 26), 26) * " "^5 * "MANAGEMENT ID= " *
                            first(rpad(s.plot.mgmt_id, 4), 4)))
        push!(L, lm ? _rd_genprt(" "^36 * "TREES PER HA KILLED BY BARK BEETLES IN EACH TIME PERIOD") :
                      _rd_genprt(" "^35 * "TREES PER ACRE KILLED BY BARK BEETLES IN EACH TIME PERIOD"))
        dash = _rd_genprt("-"^126)
        push!(L, "", dash)
        push!(L, lm ? _rd_genprt("Period   Tree    General " * " "^25 * "DBH Class (in cm)  " * " "^27 * "     Row     Species   Total") :
                      _rd_genprt("Period   Tree    General " * " "^23 * "DBH Class (in inches)" * " "^27 * "     Row     Species   Total"))
        push!(L, _rd_genprt("Start   Species  Status   " * "-"^69 * "     Total     Total    Before"))
        push!(L, lm ? _rd_genprt("(year)" * " "^20 * "    0-<13    13-<25 " * "   25-<38    38-<51    51-<64    64-<76       76+" *
                                 " "^24 * "Attack") :
                      _rd_genprt("(year)" * " "^20 * "     0-<5     5-<10 " * "   10-<15    15-<20    20-<25    25-<30       30+" *
                                 " "^24 * "Attack"))
        push!(L, dash)
    end
    rd.iroot == 0 && return                             # rdbout.f:151 IF (IROOT .EQ. 0) GOTO 1000
    # records written under IDRDOUT(3) = 0 (no GETID yet: RDBOUT first ran past ISTEP 2) are never printed by GENPRT
    L = rd.bbout_id ? rd.bbout_lines : String[]
    d = rd.driver::RDDriver; t = s.trees; n = t.n; nsp = length(rrobnk)
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); sarea = rd.sarea; irt = rd.irtspc
    rowsum = zeros(Float32, 3, nsp); sumliv = zeros(Float32, 3, nsp); totspc = zeros(Float32, nsp)
    clkill = zeros(Float32, 3, nsp, 7)
    _pa(idi) = idi > 0 ? rd.parea[idi] : 0f0
    idi = maxrr
    @inbounds for i in 1:n
        sp = Int(t.species[i])
        (maxrr < 3 && minrr != maxrr) && (idi = Int(rd.idityp[Int(irt[sp])]))
        cl = min(trunc(Int, t.dbh[i] / 5.0f0) + 1, 7)
        for j in 1:3
            rowsum[j, sp] += d.bbkill[j, i]
            clkill[j, sp, cl] += d.bbkill[j, i]
        end
        sumliv[2, sp] = sumliv[2, sp] + d.probit[i] + d.bbkill[2, i]
        sumliv[3, sp] += d.probiu[i]
        sumliv[1, sp] += d.fprob[i] * (sarea - _pa(idi))
    end
    yr = Int(s.control.cycle_year[Int(s.control.cycle) + 2])        # JYR = IY(ICYC+1)
    idi = maxrr
    nokill = true; toldyr = false
    a2h = lm ? Float32(_RD_ACRtoHA) : 1f0
    fmt9(x) = _rdF(lm ? x / a2h : x, 9, 2)
    rowcl(j, sp) = join(fmt9(clkill[j, sp, k]) * " " for k in 1:7)
    db = s.control.dbs_rd_bbmort && !lm
    @inbounds for sp in 1:nsp
        rrobnk[sp] <= 0f0 && continue
        nokill = false
        (maxrr < 3 && minrr != maxrr) && (idi = Int(rd.idityp[Int(irt[sp])]))
        pa = _pa(idi)
        # rdbout.f:211-218: SUMLIV/ROWSUM(2:3)/PAREA(IDI). A non-host of the two annosus types (IDI = 0) read PAREA(0) out of
        # bounds = ORATE(3·MAXSP), normally 0 ⇒ 0/0 SIGFPE (MEASURED FVSie_up RRTYPE 1 2 + BBTYPE1 on AS regen). No patch area,
        # no inside-patch density: 0 (the patched rdbout.f, docs/FVS_SOURCE_BUGS.md "PAREA(0)").
        for j in 2:3
            sumliv[j, sp] = pa > 0f0 ? sumliv[j, sp] / pa : 0f0
            rowsum[j, sp] = pa > 0f0 ? rowsum[j, sp] / pa : 0f0
            totspc[sp] = totspc[sp] + (rowsum[j, sp] * (pa / sarea))
        end
        if pa < sarea
            sumliv[1, sp] /= (sarea - pa)
            rowsum[1, sp] /= (sarea - pa)
            totspc[sp] = totspc[sp] + (rowsum[1, sp] * ((sarea - pa) / sarea))
        else
            sumliv[1, sp] = 0f0; rowsum[1, sp] = 0f0
        end
        for icl in 1:7
            clkill[2, sp, icl] = pa > 0f0 ? clkill[2, sp, icl] / pa : 0f0
            clkill[3, sp, icl] = pa > 0f0 ? clkill[3, sp, icl] / pa : 0f0
            pa < sarea && (clkill[1, sp, icl] /= (sarea - pa))
        end
        jsp = first(rpad(s.coef.code_alpha[sp], 3), 3)
        # FORMATs 2001 (first species of the year) / 2011, 2002, 2004, 1111
        lead = toldyr ? " "^10 * jsp : " " * _rdI(yr, 4) * " "^5 * jsp
        toldyr = true
        push!(L, _rd_genprt(lead * "    in-inf   " * rowcl(2, sp) * " " * fmt9(rowsum[2, sp]) * " "^11 * fmt9(sumliv[2, sp])))
        push!(L, _rd_genprt(" "^17 * "in-uninf " * rowcl(3, sp) * " " * fmt9(rowsum[3, sp]) * " "^11 * fmt9(sumliv[3, sp])))
        push!(L, _rd_genprt(" "^17 * "outside  " * rowcl(1, sp) * " " * fmt9(rowsum[1, sp]) * " " * fmt9(totspc[sp]) * " " *
                            fmt9(sumliv[1, sp])))
        push!(L, "")
        db && push!(rd.bb_rows, (yr, sp, ntuple(k -> clkill[2, sp, k], 7), rowsum[2, sp], sumliv[2, sp],
                                 ntuple(k -> clkill[3, sp, k], 7), rowsum[3, sp], sumliv[3, sp],
                                 ntuple(k -> clkill[1, sp, k], 7), rowsum[1, sp], sumliv[1, sp], totspc[sp]))
    end
    nokill && push!(L, _rd_genprt(" " * _rdI(yr, 4) * " "^21 * "no beetle kill"))   # FORMAT 2000
    push!(L, "")                                                                      # FORMAT 1111
    return
end

"""
    rd_iout!(rd, s)

rd/rdiout.f (RDCNTL, after the DO 525 RDINSD loop): the inside-center infection Monte-Carlo report INFSIMS field 2
requests, written straight to unit ISDOUT (not the general report). Cycle 1 writes the head; then per disease type with
PAREA > 0 one row — JYR = IY(ISTEP) − 1, the type, NINSIM, the new inside infections CORINF(·,1), their spread SD =
√Σ(ANUINF − AVG)² / (NINSIM − 1), the uninfected trees CORINF(·,2), ANUINF of the first min(NINSIM,10) simulations — and
under it their inoculum counts INFISD; a ' ' record ends the cycle. A format whose item list runs out stops at its next
data descriptor, so the literal '    #' after the last '#nn' is written but the trailing X positionings are not.
"""
function rd_iout!(rd::RootDiseaseState, s::StandState)
    (rd.iroot == 0 || rd.isdout <= 0) && return
    ninsim = Int(rd.ninsim); maxsim = min(ninsim, 10)
    L = rd.isd_lines
    if Int(rd.icyc) == 1
        stars = " " * "* "^53
        push!(L, stars, " " * " "^43 * "WESTERN ROOT DISEASE MODEL", stars)
        push!(L, " " * " "^33 * "STAND ID= " * first(rpad(s.plot.stand_id, 26), 26) * " "^5 * "MANAGEMENT ID= " *
                 first(rpad(s.plot.mgmt_id, 4), 4))
        push!(L, " " * " "^35 * "INSIDE CENTER INFECTION SIMULATION RESULTS", " " * "-"^106)
        push!(L, " YEAR  TYPE  NUM  AVG   SD   #UNINF " * join("    #" * _rdI(k, 2) for k in 1:maxsim) *
                 (maxsim < 10 ? "    #" : ""))
        push!(L, " " * "-"^106)
    end
    jyr = Int(s.control.cycle_year[Int(rd.istep)]) - 1
    for irrsp in Int(rd.minrr):Int(rd.maxrr)
        rd.parea[irrsp] <= 0.0f0 && continue
        avg = rd.corinf[irrsp, 1]; uinum = rd.corinf[irrsp, 2]
        sumx = 0.0f0; sd = 0.0f0
        for isim in 1:ninsim; sumx = sumx + (rd.anuinf[irrsp, isim] - avg)^2; end
        ninsim > 1 && (sd = sqrt(sumx) / Float32(ninsim - 1))
        push!(L, " " * _rdI(jyr, 4) * "    " * _RD_TYPE_CHAR[irrsp] * "   " * _rdI(ninsim, 2) * "  " * _rdF(avg, 4, 0) *
                 "  " * _rdF(sd, 4, 0) * "  " * _rdF(uinum, 6, 0) * (maxsim > 0 ? "  " : "") *
                 join("   " * _rdF(rd.anuinf[irrsp, j], 4, 0) for j in 1:maxsim))
        push!(L, maxsim > 0 ? " "^37 * join("    " * _rdI(rd.infisd[irrsp, j], 2) * (j < maxsim ? " " : "") for j in 1:maxsim) : "")
    end
    push!(L, " ")
    return
end

# rd/rdmrec.f — move other-agent (beetle) kills between the outside / inside-infected / inside-uninfected pools of record
# `i`: OAKL −= OAMOVE(DSO), += OAMOVE(DSII/DSIU) (with BBKILL moved in the proportion BBKILL/OAKL of the source pool —
# taken AFTER the OAKL update), RRKILL += OAMOVE(DSII) and an infected stump of OAMOVE(DSII). ITYP=1 (RDINSD): PREVKL
# beetle-killed uninfected trees became infected, OAMOVE = (0, PREVKL, −PREVKL). ITYP=2 (RDINF): the patch grew over
# outside stems the beetles killed, OAMOVE = PROPN·(NUINSD, ADDINF, NUINSD − ADDINF).
function rd_mrec!(rd::RootDiseaseState, d::RDDriver, i::Int, ksp::Int, dbh::Float32,
                  oamove_dso::Float32, oamove_dsii::Float32, oamove_dsiu::Float32)
    d.oakl[RD_DSO, i]  -= oamove_dso
    d.oakl[RD_DSII, i] += oamove_dsii
    d.oakl[RD_DSIU, i] += oamove_dsiu
    if oamove_dsiu < 0.0f0 && d.oakl[RD_DSIU, i] > 0.0f0
        d.bbkill[RD_DSII, i] += oamove_dsii * (d.bbkill[RD_DSIU, i] / d.oakl[RD_DSIU, i])
        d.bbkill[RD_DSIU, i] += oamove_dsiu * (d.bbkill[RD_DSIU, i] / d.oakl[RD_DSIU, i])
    elseif oamove_dsiu >= 0.0f0 && d.oakl[RD_DSO, i] > 0.0f0
        d.bbkill[RD_DSII, i] += oamove_dsii * (d.bbkill[RD_DSO, i] / d.oakl[RD_DSO, i])
        d.bbkill[RD_DSIU, i] += oamove_dsiu * (d.bbkill[RD_DSO, i] / d.oakl[RD_DSO, i])
        d.bbkill[RD_DSO, i]  -= (d.bbkill[RD_DSO, i] / d.oakl[RD_DSO, i]) * oamove_dso
    end
    d.rrkill[i] += oamove_dsii
    rd_stp!(rd, d, ksp, dbh, d.rootl[i], oamove_dsii)
    return
end
rd_mrec!(rd::RootDiseaseState, d::RDDriver, i::Int, ksp::Int, dbh::Float32, prevkl::Float32) =
    prevkl <= 0.0f0 ? nothing : rd_mrec!(rd, d, i, ksp, dbh, 0.0f0, prevkl, -prevkl)

"""
    rd_control!(rd, s, fint)

Port of the per-cycle RDTREG→RDCNTL spread chain (up to and including RDMORT), for
the manual-RRINIT turnkey. Reads the stand's PRE-growth DBH/HT (FVS runs RDTREG in
GRADD before UPDATE) and the stand aggregates (OLDTPA/GROSPC/ORMSQD/BA). Produces the
per-record RRKILL + the aged PROBI/PROPI/PROBIU/FPROB the downstream RDEND/RDGROW
(`rd_end_apply!`/`rd_grow_apply!`) consume. Advances the RD RNG stream (RDINSD then
RDSPRD then RDINF). Mutates `rd.driver`.
"""
# RDINF (rd/rdinf.f) applied to the host records in IND1 order: new infections from the area increment AREANU (RETURN when
# AREANU ≤ 0, rdinf.f:26). Shared by RDCNTL DO 300 and RDJUMP's post-entry jump (rdjump.f:93).
function _rd_inf_apply!(rd::RootDiseaseState, d::RDDriver, t, idi::Int, areanu::Float32, order::Vector{Int},
                        istep::Int, fintf::Float32, pint::Float32)
    (areanu > 0.0f0 && !isempty(order)) || return
    ksp_o   = Int[Int(t.species[i]) for i in order]
    fprob_o = Float32[d.fprob[i] for i in order]
    pin_o   = Float32[d.probi[i, istep, 2] for i in order]
    piu_o   = Float32[d.probiu[i] for i in order]
    propi_new, probi_new, probiu_new =
        rd_inf_kernel!(rd, idi, areanu, ksp_o, fprob_o, pin_o, piu_o;
                       fint = fintf, pint = pint, sptran = rd.sptran[idi])   # SPTRAN(IDI) (rdinf.f:79)
    tr = _rdt(rd, "RDINF")
    @inbounds for (kk, i) in enumerate(order)
        d.propi[i, istep, 2] = propi_new[kk]
        d.probi[i, istep, 2] = probi_new[kk]
        d.probiu[i]          = probiu_new[kk]
        # rdinf.f:123-132: outside stems beetles killed this cycle now inside the grown patch ⇒ RDMREC(2)
        if d.fprob[i] > 0.0f0 && d.oakl[RD_DSO, i] > 0.0f0
            pnsp   = rd_inf_pnsp(rd, ksp_o[kk], idi, fintf, pint; sptran = rd.sptran[idi])
            nuinsd = areanu * d.fprob[i]
            addinf = nuinsd * pnsp
            propn  = d.oakl[RD_DSO, i] / (d.fprob[i] * (rd.sarea - rd.parea[idi] + areanu))
            rd_mrec!(rd, d, i, ksp_o[kk], t.dbh[i], propn * nuinsd, propn * addinf, propn * (nuinsd - addinf))
        end
        tr && d.fprob[i] > 0.0f0 && _rdp(rd, "(' IN RDINF PROBI PROBIU',2F10.2)", d.probi[i, istep, 2], d.probiu[i])
    end
    return
end

# rdinit.f:777-780 TNJUMP — the post-entry jump multiplier per disease type (P-, S-type annosus, Armillaria, Phellinus).
const RD_TNJUMP = Float32[0.0, 0.0, 1.0, 0.0]

# rd/rdjump.f (RDCNTL DO 75, after RDINUP): after a stand entry (INFLAG=1, set by RDSTR) every live center's radius grows by
# 2·RRJINC·TNJUMP — RRJINC from the PREVIOUS call — then RDAREA, AREANU and RDINF (labels 700-650); SPPROP is reset to 0 and
# recomputed from the centers. Every call then refreshes RRJINC = Σ ROOTL·TRENUM / (Σ TRENUM + 1E-6), TRENUM =
# FPROB·(SAREA − PAREA), over the host records in IND1 order (DO 500/400).
function _rd_jump!(rd::RootDiseaseState, d::RDDriver, t, idi::Int, order::Vector{Int}, istep::Int,
                   fintf::Float32, pint::Float32)
    rd.parea[idi] == 0.0f0 && return                     # rdjump.f:56
    rd.inflag == 1 && (rd.spprop[idi] = 0.0f0)            # rdjump.f:63
    if rd.inflag == 1 && rd.ncents[idi] != 0 && rd.tnjump[idi] > 0.0f0
        inc = 2 * rd.rrjinc[idi] * rd.tnjump[idi]
        spcen = 0.0f0; totcen = 0.0f0
        @inbounds for i in 1:Int(rd.ncents[idi])
            rd.pcents[idi, i, 3] <= 0.0f0 && continue
            rd.pcents[idi, i, 3] += inc
            d.icensp[idi, i] != 0 && (spcen += rd.pcents[idi, i, 3]^2)
            totcen += rd.pcents[idi, i, 3]^2
        end
        rd.spprop[idi] = spcen / (totcen + 1.0f-6)
        rd_area!(rd, false)
        areanu = rd.parea[idi] - rd.ooarea[idi]
        rd.parea[idi] <= 0.0f0 && (areanu = 0.0f0)
        areanu < 0.0f0 && (areanu = 0.0f0)
        d.areanu[idi] = areanu
        rd.ooarea[idi] = rd.parea[idi]
        _rd_inf_apply!(rd, d, t, idi, areanu, order, istep, fintf, pint)
    end
    rd.rrjinc[idi] = 0f0
    isempty(order) && return                              # rdjump.f:105 ITRN = 0
    xjpinc = 0f0; xtrenu = 0f0
    @inbounds for i in order
        trenum = d.fprob[i] * (rd.sarea - rd.parea[idi])
        xjpinc += d.rootl[i] * trenum
        xtrenu += trenum
    end
    rd.rrjinc[idi] = xjpinc / (xtrenu + 1.0f-6)
    return
end

# rd/rdinit.f:405-411 spore defaults (SPINF, SPDBH) — the initial rd.spinf/rd.spdbh, which the SPORE keyword (activity
# 2431) changes; the wood type ISPS is RD_ISPS (rdinit.f:503).
const RD_SPINF = Float32[0.1, 0.1, 0.0, 0.0]
const RD_SPDBH = Float32[14.0, 14.0, 14.0, 14.0]

# rd/rdspup.f: book a cut record's spore-infected stumps into cohort slot 1 — outside the patches DENOUT = FPROB·(1−TP)·
# (SAREA−PAREA)·SPINF, inside (uninfected) DENUIN = PROBIU·(1−TP)·SPINF — for trees ≥ SPDBH, with DBH/ROOTL weighted means.
function rd_spup!(rd::RootDiseaseState, d, s::StandState, i::Integer, isl::Integer, iisp::Integer, tp::Float32, diam::Float32,
                  rtd::Float32)
    idi = Int(rd.maxrr)
    base = Int(rd.irtspc[iisp])
    Int(rd.maxrr) < 3 && (idi = Int(rd.idityp[base]))
    is = Int(RD_ISPS[base])
    adjbor = 0.0f0
    rd.lspflg[1] = true
    rd.isdate[1] = Int32(s.control.cycle_year[Int(s.control.cycle) + 1])   # ISDATE(1) = IY(ICYC)
    # rdspup.f:97-137, once per cycle (LBORAX(2), reset by RDTREG only when LBORAX(1)): the first BORATE (2430) due this
    # cycle sets BOTRT/BODBH (the others are deleted, OPDEL1) and is done; every SPORE (2431) due sets SPINF/SPDBH (RDCNTL
    # marks those done). Without a BORATE keyword LBORAX(2) is never reset, so only the first entry ever reads SPORE here.
    if !rd.lborax[2]
        if rd.lborax[1]
            due = _rd_opfind(rd, s, 2430)
            if !isempty(due)
                for k in due[2:end]; _rd_done!(rd, s, k; del = true); end       # OPDEL1
                pr = rd.acts[due[1]][3]
                rd.botrt = pr[1]; rd.bodbh = pr[2]
                _rd_done!(rd, s, due[1]; rank = 23)                     # OPDONE, within CUTS
            end
        end
        rd.lborax[2] = true
        for k in _rd_opfind(rd, s, 2431)
            pr = rd.acts[k][3]; jr = trunc(Int, pr[5])
            rd.spinf[jr] = pr[1]; rd.spdbh[jr] = pr[2]
        end
    end
    (rd.lborax[1] && diam >= rd.bodbh) && (adjbor = rd.botrt)         # rdspup.f:139
    tr = _rdt(rd, "RDSPUP")
    diam < rd.spdbh[idi] && (tr && _tr_rdspup(rd, d, i, isl, iisp, tp, diam, rtd, idi, is, adjbor, 0f0, 0f0, 0f0, 0f0); return)
    st = rd.spst; outtot = 0.0f0
    denout = d.fprob[i] * (1.0f0 - tp) * (rd.sarea - rd.parea[idi]) * rd.spinf[idi] * (1.0f0 - adjbor)
    if denout > 1.0f-4
        outtot = denout + st[1, idi, is, isl, 1]
        st[2, idi, is, isl, 1] = (st[2, idi, is, isl, 1] * st[1, idi, is, isl, 1] + diam * denout) / outtot
        st[3, idi, is, isl, 1] = (st[3, idi, is, isl, 1] * st[1, idi, is, isl, 1] + rtd * denout) / outtot
        st[1, idi, is, isl, 1] = st[1, idi, is, isl, 1] + denout
    end
    denuin = d.probiu[i] * (1.0f0 - tp) * rd.spinf[idi] * (1.0f0 - adjbor)
    denuin <= 1.0f-4 && (tr && _tr_rdspup(rd, d, i, isl, iisp, tp, diam, rtd, idi, is, adjbor, denout, outtot, denuin, 0f0); return)
    uintot = denuin + st[4, idi, is, isl, 1]
    st[5, idi, is, isl, 1] = (st[5, idi, is, isl, 1] * st[4, idi, is, isl, 1] + diam * denuin) / uintot
    st[6, idi, is, isl, 1] = (st[6, idi, is, isl, 1] * st[4, idi, is, isl, 1] + rtd * denuin) / uintot
    st[4, idi, is, isl, 1] = st[4, idi, is, isl, 1] + denuin
    tr && _tr_rdspup(rd, d, i, isl, iisp, tp, diam, rtd, idi, is, adjbor, denout, outtot, denuin, uintot)
    return
end

# rd/rdspl2.f: RCEN spore-infected outside stumps start INT(RCEN) (+1 with probability RCEN−INT(RCEN)) new spore centers of
# radius RTD/2 at random points outside every existing center (20 tries; on failure, or at 100 centers, the LAST center
# grows to √(R1² + (RTD/2)²) if that is < 2·DIMEN).
function _rd_spl2!(rd::RootDiseaseState, d, rcen::Float32, idi::Int, diam::Float32, rtd::Float32)
    diam < rd.spdbh[idi] && return
    rd.dimen = sqrt(rd.sarea) * 208.7f0
    dimen = rd.dimen
    ncen = trunc(Int, rcen)
    remcen = rcen - Float32(ncen)
    rd_rann!(rd) < remcen && (ncen += 1)
    ncen < 1 && return
    for _ in 1:ncen
        placed = false
        for _ in 1:20
            xc = rd_rann!(rd) * dimen
            yc = rd_rann!(rd) * dimen
            inside = false
            @inbounds for jj in 1:Int(rd.ncents[idi])
                xdif = rd.pcents[idi, jj, 1] - xc
                ydif = rd.pcents[idi, jj, 2] - yc
                sqrt((xdif * xdif) + (ydif * ydif)) > rd.pcents[idi, jj, 3] && continue
                inside = true; break
            end
            inside && continue
            if rd.ncents[idi] < 100
                rd.ncents[idi] += Int32(1); nc = Int(rd.ncents[idi])
                d.icensp[idi, nc] = Int32(1)
                rd.jcensp[idi, nc] = rd.iyear
                rd.pcents[idi, nc, 1] = xc
                rd.pcents[idi, nc, 2] = yc
                rd.pcents[idi, nc, 3] = 0.5f0 * rtd
                placed = true
            end
            break
        end
        placed && continue
        nc = Int(rd.ncents[idi])                            # label 550
        r1 = rd.pcents[idi, nc, 3]
        r2 = 0.5f0 * rtd
        r3 = sqrt((r1 * r1) + (r2 * r2))
        r3 < 2 * dimen && (rd.pcents[idi, nc, 3] = r3)
    end
    return
end

# rd/rdspor.f (RDCNTL, after the DO 525 RDINSD loop, when any LSPFLG): RDINUP for every disease; then each cohort older than
# 5 years (slots 3, 2) is released — inside stumps (≥ SPDBH, > 1E-4) join the current stump class (ROOTDA gets ½·RTUIN), outside
# stumps seed new spore centers (RDSPL2) and, when ≥ 1, also join the stump class; SPPROP and PAREA are refreshed. Finally the
# cohorts age one slot (1→2, 2→3).
function rd_spor!(rd::RootDiseaseState, d, cyear::Int32)
    ist = max(1, Int(rd.istep))
    for irrsp in Int(rd.minrr):Int(rd.maxrr)
        rd_inup!(rd, d, irrsp)
    end
    st = rd.spst; tr = _rdt(rd, "RDSPOR")
    for ispint in 3:-1:2
        (rd.lspflg[ispint] && (cyear - rd.isdate[ispint]) > 5) || continue
        rd.lspflg[ispint] = false
        @inbounds for idi in 1:2, i in 1:2, j in 1:5
            den = st[4, idi, i, j, ispint]
            diam = st[5, idi, i, j, ispint]
            if !(diam < rd.spdbh[idi]) && !(den <= 1.0f-4)
                tr && (_rdl(rd, "RDSPOR : SAME TYPE, INS STUMPS"); _rdl(rd, "IDI I J DEN", idi, i, j, den))
                tst = d.probda[idi, i, j, ist] + den
                d.dbhda[idi, i, j, ist] = (d.dbhda[idi, i, j, ist] * d.probda[idi, i, j, ist] + diam * den) / tst
                d.rootda[idi, i, j, ist] = (d.rootda[idi, i, j, ist] * d.probda[idi, i, j, ist] + 0.5f0 *
                                            st[6, idi, i, j, ispint] * den) / tst
                d.probda[idi, i, j, ist] = d.probda[idi, i, j, ist] + den
            end
            rcen = st[1, idi, i, j, ispint]                  # label 650
            if rcen > 1.0f-4
                diam = st[2, idi, i, j, ispint]
                rtd = st[3, idi, i, j, ispint]
                if tr
                    _rdl(rd, "RDSPOR :  BEFORE RRSPL2"); _rdl(rd, "IDI I J", idi, i, j)
                    _rdl(rd, "DIAM RTD RCEN NCENTS(IDI)", diam, rtd, rcen, rd.ncents[idi])
                end
                _rd_spl2!(rd, d, rcen, idi, diam, rtd)
                if tr
                    _rdl(rd, "RDSPOR :  AFTER RRSPL2"); _rdl(rd, "NCENTS(IDI)", rd.ncents[idi]); _rdl(rd, "PCENTS 1,2,3 ICENSP")
                    for jj in 1:Int(rd.ncents[idi]); _rdl(rd, rd.pcents[idi, jj, 1:3], d.icensp[idi, jj]); end
                end
                diam >= rd.spdbh[idi] && (rd.stnew = rcen)
                stnew = rd.stnew
                if !(stnew < 1)
                    tst = d.probda[idi, i, j, ist] + stnew
                    d.dbhda[idi, i, j, ist] = (d.dbhda[idi, i, j, ist] * d.probda[idi, i, j, ist] +
                                               st[2, idi, i, j, ispint] * stnew) / tst
                    d.rootda[idi, i, j, ist] = (d.rootda[idi, i, j, ist] * d.probda[idi, i, j, ist] + 0.5f0 *
                                                st[3, idi, i, j, ispint] * stnew) / tst
                    d.probda[idi, i, j, ist] = d.probda[idi, i, j, ist] + stnew
                end
            end
            for k in 1:6; st[k, idi, i, j, ispint] = 0.0f0; end   # label 770
        end
        irrsp_cur = rd.irrsp
        for irrsp in 1:2                                      # DO 950
            rd.irrsp = Int32(irrsp)                           # IRRSP is the COMMON index RDAREA reads (rdarea.f:31-39)
            if rd.ncents[irrsp] != 0
                spcen = 0.0f0; totcen = 0.0f0
                @inbounds for i in 1:Int(rd.ncents[irrsp])
                    d.icensp[irrsp, i] != 0 && (spcen += rd.pcents[irrsp, i, 3]^2)
                    totcen += rd.pcents[irrsp, i, 3]^2
                end
                rd.spprop[irrsp] = 0.0f0
                (spcen > 1.0f-4 && totcen > 1.0f-4) && (rd.spprop[irrsp] = spcen / totcen)
            end
            tr && _rdl(rd, "RDSPOR :  BEF PAREA", irrsp, rd.parea[irrsp])
            rd_area!(rd, false)
            tr && _rdl(rd, "RDSPOR :  AFT PAREA", irrsp, rd.parea[irrsp])
            (rd.lonect[irrsp] == 0 && rd.parea[irrsp] > 0) && (rd.lonect[irrsp] = Int32(2))
        end
        rd.irrsp = irrsp_cur                                  # RDCNTL DO 75 (rdcntl.f:173) re-sets IRRSP next
    end
    for ispint in 2:-1:1                                      # DO 1400: age the cohorts
        rd.lspflg[ispint] || continue
        @inbounds for idi in 1:2, i in 1:2, j in 1:5, k in 1:6
            st[k, idi, i, j, ispint + 1] = st[k, idi, i, j, ispint]
            st[k, idi, i, j, ispint] = 0.0f0
        end
        # rdspor.f:249-250 stand inside the loops over the classes: the second of the 20 passes copies the 0 of the first, so an aged cohort
        # has the date 0 and is released at the next call, however short the cycle.
        rd.isdate[ispint + 1] = Int32(0); rd.isdate[ispint] = Int32(0)
        rd.lspflg[ispint + 1] = rd.lspflg[ispint]
        rd.lspflg[ispint] = false
    end
    return
end

"""
    rd_str!(s, it, prem, preprb)

Port of rd/rdstr.f, called for every cut record from cuts.f:1718 (`CALL RDSTR(IT,PREM,P+PREM)`, after ESTUMP): the stand
entry removes the fraction 1−TP (TP = 1 − PREM/PREPRB) of the record's infected and uninfected trees inside and outside
the patches, books the removed infected trees as stumps (RDSADD → RDSSIZ + RDSTP, DEN = PROBIT·(1−TP)), carries the cut
trees' roots into the dead-root pool (RROOTT/WK22), and arms the carryover flag (INFLAG/AGECUR). For annosus (SPINF(IDI) > 0)
the removed trees ≥ SPDBH also become spore-infected stumps (RDSSIZ + RDSPUP), released by RDSPOR (rd_spor!) > 5 years on.
"""
function rd_str!(s::StandState, it::Integer, prem::Float32, preprb::Float32)
    rd = s.root_disease
    dbg_any(s) && dbg(s, "RDSTR") && rd_extension_linked(s.variant) && (rpt(s, "(' ENTER RDSTR: CYCLE=',I5)", dbg_icyc(s));
        ((rd isa RootDiseaseState && rd_linked(rd) && preprb != 0.0f0 && rd.driver !== nothing) || rptl(s, "EXIT RDSTR")))
    (rd isa RootDiseaseState && rd_linked(rd) && preprb != 0.0f0) || return   # rdstr.f:57
    d = rd.driver
    d === nothing && return
    t = s.trees
    (d::RDDriver).n < t.n && (rd.driver = d = _rd_resize_driver!(rd, d::RDDriver, t.n, s))
    d = d::RDDriver
    it > d.n && return
    tp = 1.0f0 - (prem / preprb)
    jj = Int(t.species[it]); base = Int(rd.irtspc[jj])
    if d.rootl[it] == 0.0f0                                # rdstr.f:72-76 RDROOT dub (OLDTPA/ORMSQD/BA of the cycle start)
        d.rootl[it] = rd_root(t.dbh[it], t.height[it], RD_PROOT, RD_RSLOP[base], rd.sdislp, rd.yincpt,
                              rd.oldtpa, s.plot.gross_space, rd.ormsqd, s.plot.basal_area)
    end
    xxx = tp * preprb
    d.rroott[it] = (d.rroott[it] * d.wk22[it] + d.rootl[it] * xxx) / (xxx + d.wk22[it] + 0.0001f0)
    idi = Int(rd.maxrr) < 3 ? Int(rd.idityp[base]) : Int(rd.maxrr)     # rdstr.f:90-91
    if idi > 0 && rd.spinf[idi] > 0.0f0                                 # rdstr.f:123-126 RDSSIZ + RDSPUP
        rd_spup!(rd, d, s, it, _rd_ssiz(t.dbh[it], rd.stcut), jj, tp, t.dbh[it], d.rootl[it])
    end
    d.probiu[it] = d.probiu[it] * tp
    d.fprob[it]  = d.fprob[it] * tp
    d.wk22[it]   = d.wk22[it] + xxx
    istep = Int(rd.istep)
    @inbounds for i in 1:istep
        d.probi[it, i, 1] = d.probi[it, i, 1] * tp
        d.probi[it, i, 2] = d.probi[it, i, 2] * tp
    end
    rd_stp!(rd, d, jj, t.dbh[it], d.rootl[it], d.probit[it] * (1.0f0 - tp))   # RDSADD (rdsadd.f): DEN = PROBIT·(1−TP)
    pt = 0.0f0                                             # RDSUM(IT,…): PROBIT(IT) = Σ PROBI(IT,1:ISTEP,1:2)
    @inbounds for i in 1:istep, ip in 1:2; pt += d.probi[it, i, ip]; end   # rd_sum! order
    d.probit[it] = pt
    icyc = Int(s.control.cycle) + 1
    testag = Float32(s.control.cycle_year[icyc])           # IY(ICYC)
    tr = _rdt(rd, "RDSTR")
    tr && _rdp(rd, "(' IN RDSTR: TESTAG AGECUR INFLAG=',2F6.0,I5)", testag, rd.agecur, rd.inflag)
    (testag == rd.agecur && rd.inflag != 0) && (rd.inflag = Int32(3))
    rd.inflag != 0 && (tr && _rdl(rd, "EXIT RDSTR"); return)
    rd.inflag = Int32(1)
    tr && _rdp(rd, "(' IN RDSTR: SET INFLAG=1')")
    irg = icyc + 4                                         # IRGEN(1) = 4 (rdinit.f ITEMP3)
    ncyc = s.control.ncycle_eff > 0 ? Int(s.control.ncycle_eff) : Int(s.control.ncycle)
    irg <= ncyc && (rd.agecur = Float32(s.control.cycle_year[irg]))
    tr && _rdp(rd, "(' IN RDSTR: AGECUR=',F6.0)", rd.agecur)
    tr && _rdl(rd, "EXIT RDSTR")
    return
end

# rd/rdshrk.f (RDCNTL DO 75, ahead of RDSPRD when IRSPTY ≥ 1): when the host density on the patches TCLAS = Σ(PROBIU+PROBIT)
# (IND1 walk over the type's hosts) falls below the number of centers, ISHR = NCENTS − INT(TCLAS) centers shrink. New
# shrinkers are taken smallest-radius first (bubble sort of IPNT on PCENTS(·,3); none when every center shrinks): their
# inoculum SHCENT(·,1) = ROOTM − ROTSIT and decay rate SHCENT(·,2) = (DECFN·ROOTM + DECFN₂)/DSFAC from the largest stump class
# holding stumps (PROBD/DBHD/ROOTD from RDINUP), with the XMINLF lifespan floor and the JRSIT lag SHCENT(·,3). When TCLAS
# recovers, the largest shrinkers stop (rate 0). Each shrinking center then loses REDAMT = SHCENT(·,2)·FINT of inoculum,
# RRATES = −REDAMT/FINT; once its inoculum is gone it waits out SHCENT(·,3) years and then collapses (RRATES = −radius/FINT).
# NSCEN feeds RDSPRD's GCENTS and RDRATE; RDZERO drops collapsed centers.
function rd_shrk!(rd::RootDiseaseState, d::RDDriver, idi::Int, order::Vector{Int}, fintf::Float32)
    ncents = Int(rd.ncents[idi]); P = rd.pcents; sh = d.shcent; tr = _rdt(rd, "RDSHRK")
    tr && _rdp(rd, "(' Begin RDSHRK, Cycle = ', I5)", dbg_icyc(rd.tr))
    tclas = 0.0f0
    @inbounds for i in order; tclas += d.probiu[i] + d.probit[i]; end     # rdshrk.f DO 800/750 (I=IND1(J))
    if tclas >= Float32(ncents)
        if d.nscen[idi] > 0
            @inbounds for icen in 1:ncents
                if sh[idi, icen, 2] > 0.0f0
                    sh[idi, icen, 1] = 0.0f0; sh[idi, icen, 2] = 0.0f0; sh[idi, icen, 3] = 0.0f0
                    d.rrates[idi, icen] = 0.0f0
                end
            end
            d.nscen[idi] = Int32(0)
        end
        tr && _rdp(rd, "(' End RDSHRK, Cycle = ', I5)", dbg_icyc(rd.tr))
        return
    end
    ishr = ncents - trunc(Int, tclas)
    nscen = Int(d.nscen[idi])
    ipnt = collect(1:ncents)
    if ishr > nscen
        if ishr < ncents                                                 # ascending radius (rdshrk.f DO 2100/2000)
            @inbounds for _ in 1:ncents-1, i in 1:ncents-1
                if P[idi, ipnt[i], 3] > P[idi, ipnt[i+1], 3]
                    ipnt[i], ipnt[i+1] = ipnt[i+1], ipnt[i]
                end
            end
        end
        dbhm = 0.0f0; rootm = 0.0f0; tstu = 0.0f0; rsfac = 1.0f0
        @inbounds for j in 5:-1:1, i in 1:2                              # DO 500/400: the largest class with stumps
            if d.probd[idi, i, j] != 0.0f0
                dbhm += d.dbhd[idi, i, j] * d.probd[idi, i, j]
                rootm += d.rootd[idi, i, j] * d.probd[idi, i, j]
                rsfac = RD_DSFAC[i]
                tstu += d.probd[idi, i, j]
                tstu > 0.0f0 && @goto found
            end
        end
        @label found
        dbhm = dbhm / (tstu + 1.0f-6)
        rootm = rootm / (tstu + 1.0f-6)
        rotsit = rd.rsitfn[idi, 1] * dbhm + rd.rsitfn[idi, 2]
        jrsit = dbhm <= 12.0f0 ? trunc(Int, rd.yrsitf[idi, 1, 1] * dbhm + rd.yrsitf[idi, 2, 1]) :
                                 trunc(Int, rd.yrsitf[idi, 1, 2] * dbhm + rd.yrsitf[idi, 2, 2])
        knt = 1
        @inbounds for _ in 1:(ishr - nscen)                              # DO 300: the next non-shrinking center
            icen = ipnt[knt]; knt += 1
            while sh[idi, icen, 2] != 0.0f0
                icen = ipnt[knt]; knt += 1
            end
            sh[idi, icen, 1] = rootm - rotsit
            sh[idi, icen, 3] = Float32(jrsit)
            sh[idi, icen, 2] = dbhm <= 12.0f0 ? (rd.decfn[idi, 1, 1] * rootm + rd.decfn[idi, 2, 1]) / rsfac :
                                                (rd.decfn[idi, 1, 2] * rootm + rd.decfn[idi, 2, 2]) / rsfac
            sh[idi, icen, 1] < 0.0f0 && (sh[idi, icen, 1] = 0.0f0)
            tminlf = Float32(jrsit) + sh[idi, icen, 1] / sh[idi, icen, 2]
            tminlf < rd.xminlf[idi] && (sh[idi, icen, 2] = sh[idi, icen, 1] / (rd.xminlf[idi] - Float32(jrsit)))
        end
        d.nscen[idi] = Int32(ishr)
    elseif ishr < nscen
        if ishr > 0                                                      # descending radius (DO 5100/5000)
            @inbounds for _ in 1:ncents-1, i in 1:ncents-1
                if P[idi, ipnt[i], 3] < P[idi, ipnt[i+1], 3]
                    ipnt[i], ipnt[i+1] = ipnt[i+1], ipnt[i]
                end
            end
        end
        knt = 1
        tr && _rdl(rd, "IN RDSHRK: ISHR=", ishr, " NDIF=", nscen - ishr, " NSCEN(IDI)=", nscen, " (AT 700 LOOP)")
        # NSCEN can be larger than NCENTS: rdshrk.f:258 then reads IPNT beyond the centers and with it SHCENT anywhere (FVSbm_up stops with a segmentation fault); there is no center to clear
        @inbounds for _ in 1:min(nscen - ishr, ncents)                   # DO 700
            icen = ipnt[knt]
            tr && _rdl(rd, "IN RDSHRK: I=", knt, " KNT=", knt, " ICEN=", icen)
            knt += 1
            if sh[idi, icen, 2] > 0.0f0
                sh[idi, icen, 1] = 0.0f0; sh[idi, icen, 2] = 0.0f0; sh[idi, icen, 3] = 0.0f0
                d.rrates[idi, icen] = 0.0f0
                d.nscen[idi] -= Int32(1)
            end
        end
    end
    tr && _rdl(rd, "IN RDSHRK: NCENTS(IDI)=", ncents, " (AT 900 LOOP)")
    @inbounds for i in 1:ncents                                          # DO 900
        sh[idi, i, 2] == 0.0f0 && continue
        if sh[idi, i, 1] > 0.0f0
            redamt = sh[idi, i, 2] * fintf
            if sh[idi, i, 1] < redamt
                redamt = sh[idi, i, 1]
                yrem = fintf - sh[idi, i, 1] / sh[idi, i, 2]
                sh[idi, i, 3] = sh[idi, i, 3] - yrem
            end
            sh[idi, i, 1] = sh[idi, i, 1] - redamt
            sh[idi, i, 1] = max(sh[idi, i, 1], 0.0f0)
            d.rrates[idi, i] = -redamt / fintf
        else
            d.rrates[idi, i] = 0.0f0
            sh[idi, i, 3] = sh[idi, i, 3] - fintf
            sh[idi, i, 3] <= 0.0f0 && (d.rrates[idi, i] = -P[idi, i, 3] / fintf)
        end
    end
    tr && _rdp(rd, "(' End RDSHRK, Cycle = ', I5)", dbg_icyc(rd.tr))
    return
end

# rd/rdcent.f: replace disease IRRSP's centers by new ones grown from the stored stump classes CRNSTO (RDCNTL passes CRNSTO
# as RDCENT's PROBD). NSTUMP = Σ INT(NSTUMP + CRNSTO·PROBIN) (≤ 100), PISIZE = √(PAREA·WSTUMP/(π·NSTUMP))·208.7; every 75×75
# grid cell inside an old center gets INT(PCELL) centers plus one more when RDRANN ≤ the fraction (one draw per cell), each
# placed with two more draws, radius PISIZE; NCENTS stops at 100. IRFLAG = 0 (rdinit.f:701) ⇒ PCELL = NSTUMP/NCELLS.
function _rd_cent!(rd::RootDiseaseState, d::RDDriver, irrsp::Int, probin::Float32)
    nhash = 75
    dimen = sqrt(rd.sarea) * 208.7f0
    nstump = 0; tstump = 0.0f0
    @inbounds for i in 1:2, j in 1:5
        tstump += rd.crnsto[irrsp, i, j]
        nstump = trunc(Int, Float32(nstump) + rd.crnsto[irrsp, i, j] * probin)
    end
    wstump = Float32(nstump) / (tstump + 1.0f-6)
    cell = dimen / Float32(nhash)
    inside = falses(nhash, nhash); ncells = 0
    P = rd.pcents; nc = Int(rd.ncents[irrsp])
    @inbounds for i in 1:nhash, j in 1:nhash
        nc == 0 && continue
        xp = cell * (Float32(i) - 0.5f0); yp = cell * (Float32(j) - 0.5f0)
        for it in 1:nc
            dist = sqrt((xp - P[irrsp, it, 1])^2 + (yp - P[irrsp, it, 2])^2)
            dist > P[irrsp, it, 3] && continue
            ncells += 1; inside[i, j] = true
            break
        end
    end
    tr = _rdt(rd, "RDCENT")
    if tr                                                # PROBIN and PROBD (= CRNSTO) whole, in storage order
        pin = Float32[Int(rd.minrr) <= k <= Int(rd.maxrr) ? probin : 0f0 for k in 1:RD_ITOTRR, _ in 1:2, _ in 1:5]
        _rdp(rd, "(' IN RDCENT : PROBIN = ',(4E15.7))", pin...)
        _rdp(rd, "(' IN RDCENT : PROBD = ',(4E15.7))", rd.crnsto...)
        _rdp(rd, "(' IN RDCENT : NCELLS=',I5)", ncells)
    end
    nstump > 100 && (nstump = 100)                       # rdcent.f:100 (IRFLAG ≠ 1)
    pcell = Float32(nstump) / (Float32(ncells) + 1.0f-6)
    pisize = sqrt(rd.parea[irrsp] * wstump / (3.14159f0 * Float32(nstump) + 1.0f-6)) * 208.7f0
    if tr
        _rdp(rd, "(' RDCENT : IRRSP PCELL PISIZE=',I2,2E15.8)", irrsp, pcell, pisize)
        _rdp(rd, "(' RDCENT : NSTUMP NNCENT WSTUMP PAREA',2I5,2F15.8)", nstump, 3, wstump, rd.parea[irrsp])
    end
    rd.ncents[irrsp] = Int32(0); rd.spprop[irrsp] = 0.0f0
    @inbounds for i in 1:nhash, j in 1:nhash
        inside[i, j] || continue
        npcell = trunc(Int, pcell)
        r = rd_rann!(rd)
        r > pcell - Float32(trunc(Int, pcell)) || (npcell += 1; tr && _rdp(rd, "(' RDCENT : NPCELL=',I5)", npcell))
        npcell < 1 && continue
        for _ in 1:npcell
            rd.ncents[irrsp] >= 100 && return
            rd.ncents[irrsp] += Int32(1); k = Int(rd.ncents[irrsp])
            P[irrsp, k, 1] = cell * (Float32(i) - rd_rann!(rd))
            P[irrsp, k, 2] = cell * (Float32(j) - rd_rann!(rd))
            P[irrsp, k, 3] = pisize
            d.icensp[irrsp, k] = Int32(0)
        end
    end
    tr && _rdp(rd, "(' RDCENT : NCENTS=',I5)", rd.ncents[irrsp])
    return
end

# rd/rdcntl.f:262-447 — the post-entry carryover. RDSTR arms INFLAG = 1 (AGECUR = IY(ICYC+IRGEN(1)), IRGEN(1) = 4); it
# survives that cycle's RDCNTL only while MRAT < 0 (both annosus types shrinking), and RDTREG's label 10000 then makes it 2
# and stores CRNSTO. In the AGECUR cycle, once MRAT ≥ RRGEN(1,7) = 0 (rdinit.f:401; its keyword is commented out,
# rdin.f:452), every type's centers are rebuilt from CRNSTO (RDCENT + RDAREA), the area lost is moved out of PROBIU/FPROB
# and the stump arrays PROBDA, and INFLAG/AGECUR are rearmed (INFLAG 3, a cut in the AGECUR cycle) or cleared.
# IFRRC = 0 (rdinit.f:694) ⇒ PROBIN = PINSET = 1.0 (rdinit.f:749); its OPADD 2402 record is only for the activity summary.
function _rd_carryover!(rd::RootDiseaseState, s::StandState, d::RDDriver, mrat::Float32, orders, istep::Int,
                        fintf::Float32, pint::Float32)
    tr = _rdt(rd, "RDCNTL")
    tr && _rdp(rd, "(' RDCNTL : INFLAG=',I4)", rd.inflag)
    rd.inflag == 0 && return                                         # rdcntl.f:262
    icyc = Int(s.control.cycle) + 1
    rd.testag = Float32(s.control.cycle_year[icyc])
    tr && _rdp(rd, "(' RDCNTL : TESTAG AGECUR=',2F9.2)", rd.testag, rd.agecur)
    rd.agecur != Float32(s.control.cycle_year[icyc]) && return       # :265-270 TESTAG = IY(ICYC)
    tr && _rdp(rd, "(' RDCNTL : RRRATE 1&2  RRGEN(1,7) =',3F9.2)", d.rrrate[1], d.rrrate[2], 0f0)
    mrat < 0.0f0 && return                                           # :273 MRAT < RRGEN(1,7)
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr)
    for irrsp in minrr:maxrr                                         # DO 411
        rd.irrsp = Int32(irrsp)
        _rd_cent!(rd, d, irrsp, 1.0f0)
        tr && _rdp(rd, "(' RDCNTL AFTER CALL TO RDCENT: IRRSP NCENTS NNCENT',3I5)", irrsp, rd.ncents[irrsp], 3)
        rd_area!(rd, false)
        tr && _rdp(rd, "(' RDCNTL AFTER CALL TO RDAREA: IRRSP, PAREA=',I2,E15.7)", irrsp, rd.parea[1])
    end
    op_add!(s, trunc(Int, rd.agecur), 2402, trunc(Int, rd.agecur), (1f0, 3f0, 4f0))      # :304-308 PINSET, NNCENT, IRGEN(1) (rdinit.f)
    if rd.inflag == 3                                                # :416-427
        rd.inflag = Int32(1)
        irg = icyc + 4
        ncyc = s.control.ncycle_eff > 0 ? Int(s.control.ncycle_eff) : Int(s.control.ncycle)
        rd.agecur = irg <= ncyc ? Float32(s.control.cycle_year[irg]) : 3000.0f0
    else
        rd.agecur = 3000.0f0; rd.inflag = Int32(0)
    end
    t = s.trees; n = t.n; irt = rd.irtspc
    for irrsp in minrr:maxrr                                         # DO 482
        rradec = rd.ooarea[irrsp] - rd.parea[irrsp]
        if rradec <= 0.0f0                                           # 8865: RDINF again on this cycle's AREANU
            rd.irrsp = Int32(irrsp)
            _rd_inf_apply!(rd, d, t, irrsp, d.areanu[irrsp], orders[irrsp], istep, fintf, pint)
            rd.ooarea[irrsp] = rd.parea[irrsp]
            continue
        end
        n == 0 && continue                                           # :440 GOTO 482 (skips the OOAREA update)
        tr && _rdp(rd, "(' RDCNTL : IRRSP  CARRYOVER AREA REDUCTION ',I2, E16.8)", irrsp, rradec)
        @inbounds for i in 1:n                                       # DO 420, record order
            idi = irrsp
            if irrsp < 3
                ksp = Int(t.species[i]); idi = ksp == 0 ? 0 : Int(rd.idityp[Int(irt[ksp])])
            end
            idi != irrsp && continue
            ptmove = d.probiu[i] * rradec / (rd.ooarea[irrsp] + 1.0f-6)
            d.probiu[i] = d.probiu[i] - ptmove
            tr && _rdp(rd, "(' IN RDCNTL : PROBIU',F10.2)", d.probiu[i])
            diff = rd.sarea - rd.parea[irrsp]
            if diff <= 1.0f-3
                d.fprob[i] = 0.0f0
                continue
            end
            d.fprob[i] = (d.fprob[i] * (rd.sarea - rd.ooarea[irrsp]) + ptmove) / (rd.sarea - rd.parea[irrsp] + 1.0f-6)
        end
        @inbounds for idi in minrr:maxrr, ityp in 1:2, isz in 1:5, it in 1:40   # DO 463
            d.probda[idi, ityp, isz, it] = d.probda[idi, ityp, isz, it] * rd.parea[idi] / (rd.ooarea[idi] + 1.0f-6)
        end
        # DO 462 runs on ITYPE — not a local of rdcntl.f (rdcntl.f:59 INCLUDE 'PLOT.F77') but the /PLOT/ habitat-type
        # index — so it leaves the stand's ITYPE = 3 for its later readers. RDTREG follows FMMAIN in the cycle (gradd.f:118 /
        # :131) while jl runs it before the fire model, so the 3 is only put in force by `rd_commit_itype!`, after the fire.
        rd.itype3_pend = true
        rd.ooarea[irrsp] = rd.parea[irrsp]
    end
    return
end

"""
    rd_commit_itype!(s)

Put the ITYPE = 3 of this cycle's RDCNTL carryover (rd/rdcntl.f:404) in force: after FMMAIN (gradd.f:118), before ESNUTR (:229).
HABTYP's index comes back only with a SETSITE habitat (`setsite_habitat!`), and the constants RCON resolved from ITYPE keep the
old one until the next RCON (`con_itype`; MEASURED FVSie_up rdin_kw ie_o_vanish 2042).
"""
function rd_commit_itype!(s::StandState)
    rd = s.root_disease
    (rd === nothing || !rd.itype3_pend) && return nothing
    rd.itype3_pend = false
    s.plot.rd_itype3 || snag_latch_hard!(s, cycle_year_at(s.control, Int(s.control.cycle) + 1))
    s.plot.rd_itype3 = true
    return nothing
end

function rd_control!(rd::RootDiseaseState, s::StandState, fint::Real)
    t = s.trees; p = s.plot; n = t.n
    d = rd.driver::RDDriver
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr)
    irt = rd.irtspc; irhab = Int(rd.irhab); istep = Int(rd.istep)
    sarea = rd.sarea; fintf = Float32(fint); pint = 10.0f0

    trt = _rdt(rd, "RDTREG"); tr = _rdt(rd, "RDCNTL")
    # TPAREA gate (rdtreg.f:38-42): no patch area AND no pending spore cohort ⇒ RDTREG returns. ITRN = 0 (a clearcut) does
    # NOT return: rdtreg.f:136 GOTO 9999 skips FPROB/ROOTL (empty loops here) and RDOAGM/RDTIM (skipped below) and still
    # runs RDPUSH + RDCNTL (spore release, shrinking centers, RDZERO/RDAREA) on the empty tree list.
    tparea = 0.0f0
    @inbounds for id in minrr:maxrr; tparea += rd.parea[id]; end
    rd.treg_on = false
    (tparea == 0.0f0 && !any(rd.lspflg)) && return
    rd.treg_on = true                                       # RDTREG ran past its gate: the :10000 INFLAG/CRNSTO block runs
    # rdtreg.f:99-106: from IRGEN(8) on (dated TTDMULT) the time to death uses HABFAC(·,·,2); in exactly IRGEN(9) (dated
    # INFMULT) PNINF is multiplied by SSSFAC — once per variant species, so a base species two codes map to gets it twice.
    iyc = Int(s.control.cycle_year[Int(s.control.cycle) + 1])
    iyc >= rd.irgen8 && (rd.irhab = Int32(2)); irhab = Int(rd.irhab)
    if iyc == rd.irgen9
        idi9 = maxrr
        @inbounds for i in 1:nspecies(s.variant)
            b = Int(irt[i]); maxrr < 3 && (idi9 = Int(rd.idityp[b]))
            idi9 > 0 && (rd.pninf[b, idi9] = rd.sssfac[b, idi9] * rd.pninf[b, idi9])
        end
    end
    # rdtreg.f:109-133: carry the BORATE (2430) values into a cycle with no entry (RDSPUP looks them up when there is one)
    if rd.lborax[1]
        if !rd.lborax[2]
            due = _rd_opfind(rd, s, 2430)
            if !isempty(due)
                pr = rd.acts[due[1]][3]; rd.botrt = pr[1]; rd.bodbh = pr[2]; _rd_done!(rd, s, due[1])
            end
        else
            rd.lborax[2] = false
        end
    end

    # --- FPROB: outside-center density (rdtreg.f DO 839/841/843/844) ---
    # DO 839: DIFF(idi)=SAREA-PAREA(idi) for idi in MINRR..MAXRR, breaking (GOTO 841) at
    # the FIRST DIFF>0; DIFF starts at 0 for every disease (rdtreg.f DO 10). If NO DIFF is
    # >0 (e.g. the single-center turnkey where PAREA==SAREA) FVS does GOTO 844 — it SKIPS
    # the recompute entirely, leaving FPROB at its RDSETP value (=PROB). The record loop
    # (DO 843) indexes DIFF by the per-species disease IDITYP, which is 0 for any disease
    # not reached before the break. (An earlier port wrongly zeroed FPROB when DIFF(MAXRR)
    # ≤ 0, killing the RDGROW OUTNUM=FPROB·(SAREA-PAREA) suppression of non-active-type
    # host species — whose PAREA defaults to 25 > SAREA.)
    diff4 = zeros(Float32, RD_ITOTRR)
    anypos = false
    @inbounds for idd in minrr:maxrr
        diff4[idd] = sarea - rd.parea[idd]
        if diff4[idd] > 0.0f0
            anypos = true
            break                                     # rdtreg.f GOTO 841
        end
    end
    if anypos
        @inbounds for i in 1:n
            ksp = Int(t.species[i]); ksp == 0 && continue
            base = Int(irt[ksp]); di = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
            di <= 0 && continue
            if diff4[di] >= 1.0f-6
                fp = (t.tpa[i] * sarea - d.probiu[i] - d.probit[i]) / diff4[di]
                fp <= 1.0f-6 && (fp = 0.0f0)
                d.fprob[i] = fp
            else
                d.fprob[i] = 0.0f0
            end
        end
    end
    # else: rdtreg.f GOTO 844 — FPROB unchanged (kept from RDSETP / previous cycle)

    # --- ROOTL: live-tree root radius (RDTREG DO 1001, rd_root) ---
    yincpt = rd.yincpt                                       # RDSETP's (rdinit.f:786 1.0 in a model never activated)
    # rdtreg.f:168 RDLOAD(PROBL, PROB, ITRN): PROBL = the records' current PROB (RDCSD's SDI, RDBB2, RDCMPR read it)
    length(rd.probl) < n && append!(rd.probl, zeros(Float32, n - length(rd.probl)))
    @inbounds for i in 1:n; rd.probl[i] = t.tpa[i]; end
    # RDROOT stand aggregates (PLOT.F77 OLDTPA/ORMSQD/BA/GROSPC). FVSjl's compute_density!
    # does not populate old_tpa/old_qmd, so derive them from the (pre-growth) tree list:
    # OLDTPA = Σ TPA, ORMSQD = quadratic mean diameter (matches the g16 RDROOT dump).
    tpa_sum = 0.0f0; dsq_sum = 0.0f0
    @inbounds for i in 1:n
        tpa_sum += t.tpa[i]; dsq_sum += t.tpa[i] * t.dbh[i] * t.dbh[i]
    end
    oldtpa = tpa_sum
    ormsqd = tpa_sum > 0.0f0 ? sqrt(dsq_sum / tpa_sum) : 0.0f0
    rd.ormsqd >= 0f0 && (oldtpa = rd.oldtpa; ormsqd = rd.ormsqd)   # GRINCR's cycle-start OLDTPA/ORMSQD (root_disease_mn2!)
    grospc = p.gross_space; ba = p.basal_area
    @inbounds for i in 1:n
        ksp = Int(t.species[i]); ksp == 0 && (d.rootl[i] = 0.0f0; continue)
        base = Int(irt[ksp])
        d.rootl[i] = rd_root(t.dbh[i], t.height[i], RD_PROOT, RD_RSLOP[base],
                             rd.sdislp, yincpt, oldtpa, grospc, ormsqd, ba)
        trt && _rdp(rd, "(' IN RDTREG: I PROB PROBI PROBIU FPROB',I5,4(1X,F8.2), ' ITR HT DBH ROOTL ', I4,3(1X,F7.3))", i, t.tpa[i], d.probi[i, 1, 1],
                    d.probiu[i], d.fprob[i], i, t.height[i], t.dbh[i], d.rootl[i])
    end

    # rdtreg.f:136 `IF (ITRN .LE. 0) GOTO 9999`: no records (a clearcut) ⇒ RDOAGM (FFPROB, RDOWI in cycle 1, the OAKL/BBKILL
    # reset, windthrow, beetles, RDBOUT) and RDTIM do not run — MEASURED FVSie_up rdin_kw ie_o_vanish (THINBTA 0 in cycle 1):
    # no beetle table in the live .out (RDBOUT never sees ISTEP = 2) and ROWIBP(·,2) never set.
    if n > 0
        # --- RDOAGM: FFPROB min-carry (cyc1 = FPROB; else min(FFPROB2,FPROB)); OAKL≡0 ---
        icyc = Int(rd.icyc)
        @inbounds for i in 1:n
            dff = d.fprob[i] - d.ffprob[i, 2]
            d.ffprob[i, 1] = (dff <= 1.0f-4 || icyc == 1) ? d.fprob[i] : d.ffprob[i, 2]
            d.ffprob[i, 2] = d.fprob[i]
        end
        # rdoagm.f: IF (ICYC .EQ. 1) CALL RDOWI — the windthrow species weights ROWIBP(·,2) = 1 / Σ_{ISPI=1..MAXSP} 1
        if icyc == 1
            sumx = 0.0f0
            for _ in 1:nspecies(s.variant); sumx += 1.0f0; end
            rd.rowibp2 = 1.0f0 / sumx
        end
        # RDOAGM DO 200: snapshot the PREVIOUS-cycle beetle/RD kills (PROAKL/PRANKL) BEFORE
        # zeroing OAKL — they feed RDBB4's "stems that died in the last two years" density.
        proakl = d.oakl[:, 1:n]
        prankl = Float32[d.rdkill[i] for i in 1:n]
        fill!(d.oakl, 0.0f0); fill!(d.bbkill, 0.0f0)
        rrobnk = zeros(Float32, nspecies(s.variant))       # rdoagm.f DO 233 RROBNK = 0
        rd_bark_beetles!(rd, s, fintf, proakl, prankl, rrobnk)  # RDOAGM → RDBB1/3/4 → RDBBDO
        # rdoagm.f: IF (IBBOUT > 0) CALL RDBOUT — the .out beetle table + the FVS_RD_Beetle rows (DBSRD3; none metric)
        rd.ibbout && rd_bout!(rd, s, rrobnk)
        rd_sum!(d.probit, d.probi, istep)
    end

    rd.tr !== nothing && dbg_any(s) && _tr_rdtim(rd, s)
    rd_push!(rd, s, d)                                 # rdtreg.f:196 RDPUSH (PSTUMP) — runs also when ITRN = 0
    tr && _rdp(rd, "(' IN RDCNTL CYCLE=',I4)", dbg_icyc(s))
    # rdcntl.f:100-111: SPORE (2431) activities due this cycle set SPINF/SPDBH/SPYTK/SPTRAN of disease PRMS(5)
    @inbounds for k in _rd_opfind(rd, s, 2431)
        pr = rd.acts[k][3]; jr = trunc(Int, pr[5])
        rd.spinf[jr] = pr[1]; rd.spdbh[jr] = pr[2]; rd.spytk[jr] = pr[3]; rd.sptran[jr] = pr[4]
        _rd_done!(rd, s, k)
    end
    # Each disease type works on its own hosts (IDI = IDITYP(IRTSPC(ISP)) for the annosus pair, rdinsd/rdinf/rdjump/
    # rdshrk/rdsprd `IF (IDI .NE. IRRSP)`), in IND1 order; DO 525/75/300 run IRRSP = MINRR..MAXRR.
    orders = [_rd_host_order(rd, s, idi) for idi in 1:RD_ITOTRR]
    # ==== RDCNTL DO 525 — RDINUP + RDINSD (inside-patch infection) ====
    # rdcntl.f:125-138: first, spore-created centers ≥ 10 years old become ordinary centers, and SPPROP is refreshed. TOTCEN
    # is zeroed once per RDCNTL (rdcntl.f:83), not per disease, so a second type's SPPROP divides by both types' Σr².
    totcen = 0.0f0
    for idi in minrr:maxrr
        rd.irrsp = Int32(idi); order = orders[idi]; m = length(order)
        spcen = 0.0f0
        @inbounds for icen in 1:Int(rd.ncents[idi])
            if d.icensp[idi, icen] > 0 && rd.jcensp[idi, icen] < rd.iyear
                (rd.iyear - rd.jcensp[idi, icen]) >= 10 && (d.icensp[idi, icen] = Int32(0))
            end
            d.icensp[idi, icen] != 0 && (spcen += rd.pcents[idi, icen, 3]^2)
            totcen += rd.pcents[idi, icen, 3]^2
        end
        rd.spprop[idi] = spcen / (totcen + 1.0f-6)
        tr && _rdp(rd, "(' RDCNTL BEFORE CALL TO RDINSD: IRRSP PAREA=',I2,E15.7)", idi, rd.parea[idi])
        rd_inup!(rd, d, idi)
        tri = _rdt(rd, "RDINSD")
        tri && _rdl(rd, " ENTER RDINSD: ICYC=", dbg_icyc(s))
        # rdinsd.f:32 returns only on ITRN = 0 or PAREA = 0: with no host of this type the stump classes (DO 605/600, PROBD)
        # still draw the RD stream (MEASURED FVStt_up clearcut + non-host regen, cycle 2: S0 advanced in RDINSD; jl skipped it)
        if rd.parea[idi] != 0.0f0 && n > 0
            smbi = 0.0f0; smiu = 0.0f0
            # rdinsd.f DO 443 I=1,ITRN: RECORD order (not IND1) over the active-type hosts — the Float32 sums feed RRIDIM
            # (MEASURED FVSbm_g16 177426703020004 rootdis cycle 2 RRIDIM 111.155777 live, 111.155792 in IND1 order)
            @inbounds for i in sort(order); smbi += d.probit[i]; smiu += d.probiu[i]; end
            tri && _rdp(rd, "(' IN RDINSD:  SMIU SMBI PAREA=',3E15.7)", smiu, smbi, rd.parea[1:4]...)
            dennew = (smiu + smbi) / rd.parea[idi]
            @inbounds for i in 1:2, j in 1:5
                dennew += d.probd[idi, i, j] / (rd.parea[idi] + 1.0f-9)
            end
            if dennew > 0.0f0
                rriare = 100.0f0 / (dennew + 1.0f-9)          # RRGEN(idi,9)=100
                rridim = sqrt(rriare) * 208.7f0
                tri && _rdp(rd, "(' RDINSD: RRIARE RRIDIM RRGEN(9) DENNEW=',4F12.3)", rriare, rridim, 100f0, dennew)
                ksp_o   = Int[Int(t.species[i]) for i in order]
                rootl_o = Float32[d.rootl[i] for i in order]
                probiu_o = Float32[d.probiu[i] for i in order]
                probi_o = zeros(Float32, m, RD_ISTEP_MAX, 2); propi_o = zeros(Float32, m, RD_ISTEP_MAX, 2)
                @inbounds for (kk, i) in enumerate(order), it in 1:istep, ip in 1:2
                    probi_o[kk, it, ip] = d.probi[i, it, ip]
                    propi_o[kk, it, ip] = d.propi[i, it, ip]
                end
                rrninf, polp = rd_insd!(rd, idi, rriare, rridim, rd.parea[idi],
                                        10 * variant_maxtre(s.variant), n, Int(rd.ninsim), ksp_o, rootl_o, probiu_o,   # IRINIT=10*MAXTRE (rdinit.f:703); NINSIM (INFSIMS)
                                        probi_o, propi_o; fint = fintf, pint = pint,
                                        sptran = rd.sptran[idi],          # SPTRAN(IDI) (rdinsd.f:276)
                                        probd = @view(d.probd[idi, :, :]),
                                        rootd = @view(d.rootd[idi, :, :]),
                                        anuinf = @view(rd.anuinf[idi, :]), infisd = @view(rd.infisd[idi, :]))
                # rdinsd.f DO 1050: apply averaged results (NINSIM=1).
                @inbounds for (kk, i) in enumerate(order)
                    rd.corinf[idi, 2] += d.probiu[i]            # rdinsd.f:398 CORINF(IDI,2) += PROBIU (before infection, ALL records)
                    rrninf[kk] <= 1.0f-4 && continue
                    # rdinsd.f:404-405 RRNINF/(REAL(NINSIM)+1E-6), POLP/(REAL(NINSIM)+1E-6): NINSIM=1, but 1.0+1E-6 is
                    # 1.00000095 in REAL, so the division moves both by ~1E-6 (MEASURED FVSbm_g16 177426703020004 rootdis
                    # cycle 1 PROBI(9,2,1) 0.821117043 live, 0.821117818 undivided)
                    nk = rrninf[kk] / (Float32(rd.ninsim) + 1.0f-6)
                    pl = polp[kk] / (Float32(rd.ninsim) + 1.0f-6)
                    d.probiu[i] -= nk; d.probiu[i] < 0.0f0 && (d.probiu[i] = 0.0f0)
                    d.probi[i, istep, 1] += nk
                    d.propi[i, istep, 1] = -pl
                    rd.corinf[idi, 1] += nk                     # rdinsd.f:415 CORINF(IDI,1) += RRNINF (new infection inside core)
                    # rdinsd.f:417-423 RDMREC — a beetle-killed UNINFECTED tree (OAKL[DSIU])
                    # that RDINSD has now infected becomes an INFECTED-dead stump. Mortality-
                    # neutral (OAKL DSIU→DSII), but adds RRKILL + stump inoculum. PROPN uses
                    # the post-subtraction PROBIU (clamped) + RRNINF.
                    if d.oakl[RD_DSIU, i] > 0.0f0
                        propn  = d.oakl[RD_DSIU, i] / (d.probiu[i] + nk + 1.0f-6)
                        prevkl = propn * nk
                        rd_mrec!(rd, d, i, Int(t.species[i]), t.dbh[i], prevkl)
                    end
                end
                rd_sum!(d.probit, d.probi, istep)
            end
        end
        tri && _rdl(rd, " EXIT RDINSD")
    end
    rd_iout!(rd, s)                                     # rdcntl.f:147 RDIOUT (INFSIMS field 2: the inside-center file)
    # rdcntl.f:151-153: after a recent stand entry, move the spore-infected stumps into the stump list / new centers
    any(rd.lspflg) && rd_spor!(rd, d, Int32(s.control.cycle_year[Int(s.control.cycle) + 1]))   # IY(ICYC)
    # rdcntl.f:158-170: the SPREAD (2401) activity — the last one due this cycle — loads IRSPTY, RRRSET(MINRR), RRRSET(MAXRR)
    # and NMONT (rdin.f set IRSPTY already when the keyword was read).
    due = _rd_opfind(rd, s, 2401)
    if !isempty(due)
        pr = rd.acts[due[end]][3]
        rd.irspty = trunc(Int32, pr[1]); rd.rrrset[minrr] = pr[2]; rd.rrrset[maxrr] = pr[3]; rd.nmont = trunc(Int32, pr[4])
        _rd_done!(rd, s, due[end])
    end
    nmont = Int(rd.nmont)
    # ==== RDCNTL DO 75 — RDINUP, RDJUMP (rdjump.f), then the spread (or shrink) rate per center: LONECT = 1 ⇒ RRRATE = 0
    # (rdcntl.f:183-186); IRSPTY 0 (static SPREAD) ⇒ RRRATE = RRRSET (rdcntl.f:188-190); else RDSHRK + RDSPRD (+ RDRATE when
    # IRSPTY = 1, rdsprd.f:576-582).
    for idi in minrr:maxrr
        rd.irrsp = Int32(idi); order = orders[idi]; m = length(order)
        rd_inup!(rd, d, idi)                                    # rdcntl.f:175 (RDSPOR may have added stumps since DO 525)
        _rd_jump!(rd, d, t, idi, order, istep, fintf, pint)
        ncents = Int(rd.ncents[idi])
        if rd.lonect[idi] == 1
            d.rrrate[idi] = 0.0f0                               # rdcntl.f:183-186
            continue
        elseif rd.irspty < 1
            d.rrrate[idi] = rd.rrrset[idi]                      # rdcntl.f:188-190 static spread
            continue
        end
        rd_shrk!(rd, d, idi, order, fintf)
        trs = _rdt(rd, "RDSPRD")
        trs && _rdl(rd, "ENTER RDSPRD")
        gcents = ncents - Int(d.nscen[idi])
        d.rrrate[idi] = 0.0f0                                   # rdsprd.f:29
        rd.sdrate[idi] = 0.0f0                                  # rdsprd.f:161-168 (RDSOUT's MC table)
        for jt in 1:min(nmont, 50)
            rd.mc_rate[idi, jt] = 0.0f0; rd.mc_tree[idi, jt] = Int32(0); rd.sprqmd[idi, jt] = 0.0f0
        end
        if gcents <= 0 || rd.parea[idi] == 0.0f0
            # rdsprd.f:37-45: no growing center (or no area) ⇒ RRRATE = the mean of the per-center RRATES (RDSHRK's shrink
            # rates), no RDRATE
            if ncents > 0
                @inbounds for icen in 1:ncents; d.rrrate[idi] += d.rrates[idi, icen]; end
                d.rrrate[idi] = d.rrrate[idi] / Float32(ncents)
            end
        elseif (sarea - rd.parea[idi]) > 1.0f-3
            newden = 0.0f0
            # rdsprd.f DO 30 I=1,ITRN: RECORD order (not IND1), as RDINSD's sums above — in IND1 order NEWDEN came out
            # 1 ULP off ⇒ RRSARE 4 ULP (live 0x3EED2264, jl 0x3EED2268; instrumented rdsprd.f, TT ttrb cycle 1) ⇒ RRRATE.
            # rdsprd.f:197-205 TDISTN: from IY(ICYC) ≥ IRGEN(4) on, EVERY RDSPRD call that gets here flips IRSTYP 0 ↔ 1
            if iyc >= rd.irgen4
                itm = rd.irstyp
                itm == 0 && (rd.irstyp = Int32(1))
                itm == 1 && (rd.irstyp = Int32(0))
            end
            @inbounds for i in sort(order); newden += d.ffprob[i, 1]; end
            # rdsprd.f:225-230 RRGEN(IRRSP,2) = 20: random RRSARE = 20/NEWDEN; lattice ITREES = IFIX(SQRT(20.)) = 4 ⇒ 4**2
            rrsare = rd.irstyp == 0 ? 20.0f0 / (newden + 1.0f-9) :
                     Float32(trunc(Int, sqrt(20.0f0))^2) / (newden + 1.0f-9)
            mcrate = zeros(Float32, nmont)                      # rdsprd.f:31-35; NEWDEN ≤ 0 ⇒ GOTO 1020: RDRATE on zero MCRATE
            if newden > 0.0f0
                rrsdim = sqrt(rrsare) * 208.7f0
                trs && _rdp(rd, "(' RRSARE RRGEN(IRRSP,2),RRGEN(IRRSP,1)',4F10.2)", rrsare, 20f0, _tr_rrgen(rd)[idi])
                ksp_o   = Int[Int(t.species[i]) for i in order]
                dbh_o   = Float32[t.dbh[i] for i in order]
                rootl_o = Float32[d.rootl[i] for i in order]
                ffp_o   = Float32[d.ffprob[i, 1] for i in order]
                # rdsprd.f:256-262 HABSP = HABFAC·((SPPROP·SPYTK) + (1−SPPROP))
                habsp_o = Float32[rd.habfac[Int(irt[Int(t.species[i])]), idi, irhab] *
                                  ((rd.spprop[idi] * rd.spytk[idi]) + (1.0f0 - rd.spprop[idi])) for i in order]
                rrps_o  = ones(Float32, m)
                mcrate, mrate = rd_sprd!(rd, idi; nmont = nmont, irsnyr = 20, nrstep = 5, irstyp = Int(rd.irstyp),
                                     rrsfrn = rd.rrsfrn, pint = pint, fint = fintf,
                                     rrsare = rrsare, rrsdim = rrsdim, xminkl = rd.xminkl[idi],
                                     dbh = dbh_o, rootl = rootl_o, ffprob = ffp_o, ksp = ksp_o,
                                     habsp = habsp_o, rrpswt = rrps_o,
                                     mctree = @view(rd.mc_tree[idi, :]), sprqmd = @view(rd.sprqmd[idi, :]),
                                     trrec = trs ? (k -> (d.probi[order[k], 1, 1], d.probiu[order[k]], d.probit[order[k]])) : nothing)
                d.rrrate[idi] = mrate                           # rdsprd.f:565 the Monte-Carlo mean (IRSPTY 2 keeps it)
                sd = 0.0f0                                      # rdsprd.f:567-572 SDRATE
                for jt in 1:nmont
                    jt <= 50 && (rd.mc_rate[idi, jt] = mcrate[jt])
                    sd += (mcrate[jt] - mrate)^2
                end
                rd.sdrate[idi] = sqrt(sd / Float32(nmont - 1))
            end
            if rd.irspty == 1
                rout, rrate = rd_rate!(mcrate, ncents, Int(d.nscen[idi]),   # rdsprd.f:576-582 RDRATE(NMONT)
                                       @view(d.rrates[idi, 1:ncents]),
                                       @view(d.shcent[idi, 1:ncents, 2]),
                                       @view(d.icensp[idi, 1:ncents]); rd = rd, idi = idi)
                @inbounds for i in 1:ncents; d.rrates[idi, i] = rout[i]; end
                d.rrrate[idi] = rrate
            end
        end
        trs && _rdp(rd, "(' EXIT RDSPRD:  RRRATE=',F9.2)", d.rrrate[idi])
    end
    rd.irspty >= 1 && rd_sout!(rd, s)                        # rdcntl.f:201 IF (IRSPTY .GE. 1) CALL RDSOUT
    tr && _rdp(rd, "(' RDCNTL: INFLAG RRRATE=',I3,4F9.2)", rd.inflag, d.rrrate[1:4]...)
    # rdcntl.f:206-214: MRAT = the larger of RRRATE(1), RRRATE(2); a stand-entry carryover (INFLAG 1/3, set by RDSTR) is
    # cancelled unless MRAT < 0 — with one type the other's RRRATE stays 0, so only RRTYPE 1 2 can carry over.
    mrat = d.rrrate[1]
    d.rrrate[2] < mrat || (mrat = d.rrrate[2])
    ((rd.inflag == 1 || rd.inflag == 3) && mrat >= 0f0) && (rd.agecur = 3000f0; rd.inflag = Int32(0))
    # ==== RDCNTL DO 300 — grow centers, RDZERO, RDAREA, AREANU, RDINF ====
    for idi in minrr:maxrr
        rd.irrsp = Int32(idi); order = orders[idi]; ncents = Int(rd.ncents[idi])
        rd.spprop[idi] = 0.0f0                                  # rdcntl.f:221-244
        if ncents != 0
            spcen = 0.0f0; totcen = 0.0f0
            @inbounds for i in 1:ncents
                rd.pcents[idi, i, 3] <= 0.0f0 && continue
                rd.pcents[idi, i, 3] += (rd.irspty == 1 ? d.rrates[idi, i] : d.rrrate[idi]) * fintf   # rdcntl.f:231-237
                d.icensp[idi, i] != 0 && (spcen += rd.pcents[idi, i, 3]^2)
                totcen += rd.pcents[idi, i, 3]^2
            end
            rd.spprop[idi] = spcen / (totcen + 1.0f-6)
        end
        rd_zero_centers!(rd, d, idi)
        tr && _rdp(rd, "(' RDCNTL BEFORE CALL TO RDAREA TYPE=', I1, ' PAREA=',E15.7)", idi, rd.parea[idi])
        rd_area!(rd, false)                                     # recompute PAREA from grown radii
        tr && _rdp(rd, "(' RDCNTL AFTER CALL TO RDAREA TYPE=', I1, ' PAREA=',E15.7)", idi, rd.parea[idi])
        areanu = rd.parea[idi] - rd.ooarea[idi]
        rd.parea[idi] <= 0.0f0 && (rd.parea[idi] = 0.0f0)
        areanu <= 0.0f0 && (areanu = 0.0f0)
        rd.ooarea[idi] = rd.parea[idi]
        d.areanu[idi] = areanu
        _rd_inf_apply!(rd, d, t, idi, areanu, order, istep, fintf, pint)
    end
    _rd_carryover!(rd, s, d, mrat, orders, istep, fintf, pint)

    # ==== RDMORT (+ RDSTP stump creation) ====
    isp_rec = Int[Int(t.species[i]) for i in 1:n]
    dbh_rec = Float32[t.dbh[i] for i in 1:n]
    rd.tr !== nothing && dbg_any(s) && _tr_rdmort(rd, s, d, istep, fintf)
    rd_mort_kernel!(rd, d.probi, d.propi, d.rrkill, d.rdkill, dbh_rec, isp_rec, istep, fintf)
    # rdmort.f:112-177 books each killed record's stump (RDSTP) inside its species-major `DO 400 J=ISCT(KSP,1),ISCT(KSP,2);
    # I=IND1(J)` walk, so the stump-class weighted means (rdstp.f DBHDA/ROOTDA) accumulate in IND1 order, not record order
    # (MEASURED FVSem_g16 3087467010690 rootdis 1998: same 464 RDSTP calls, record order ⇒ Stumps_BA 28.005869 vs live 28.005877).
    tr0 = rd.tr; rd.tr = nothing                                # RDSTP's text is in `_tr_rdmort`'s
    @inbounds for i in species_major_order(s)
        (i <= n && d.rdkill[i] > 0.0f0) && rd_stp!(rd, d, isp_rec[i], dbh_rec[i], d.rootl[i], d.rdkill[i])
    end
    rd.tr = tr0
    rd_prinf_store!(rd, s, d.probi, d.propi, istep, 2)          # RDCNTL DO 800 (rdcntl.f:487-526), right after RDMORT
    rd_sum!(d.probit, d.probi, istep)
    tr && _rdp(rd, "(' LEAVING RDCNTL : INFLAG, TESTAG, AGECUR = ',I5,2X,2F7.0)", rd.inflag, rd.testag, rd.agecur)
    return
end

"""
    rd_end_apply!(rd, s, old_tpa)

Port of rd/rdend.f applied at FVS MORTS time: reconcile the RD infected-tree kill
(RRKILL) with the FVS per-record background mortality (`WK2 = old_tpa − t.tpa`, since
`mortality!` has already applied it), then re-apply the RD-adjusted WK2 to `t.tpa`.
Updates the driver PROBIU/FPROB/PROBI/PROBIT (natural-mortality reallocation) that
RDGROW reads, and creates DIENAT stumps. `old_tpa` is the cycle-start PROB (record
order). Gated: only the non-tripled, non-fire turnkey path calls this.
"""
function rd_end_apply!(rd::RootDiseaseState, s::StandState, old_tpa::Vector{Float32};
                       wk2_in::Union{Nothing,Vector{Float32}} = nothing)
    dbg_sec!(s, :rdtreg)
    d = rd.driver::RDDriver; t = s.trees; n = t.n
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); istep = Int(rd.istep)
    tparea = 0.0f0
    @inbounds for id in minrr:maxrr; tparea += rd.parea[id]; end
    (n == 0 || tparea == 0.0f0) && return nothing
    prob = Vector{Float32}(undef, n); wk2 = Vector{Float32}(undef, n)
    # WK2 itself when the caller has it (`wk2_in`: MORTS's kill, or TRIPLE's WK2·WEIGHT, triple.f:69) — rdend.f's
    # BACKGD=WK2/PROB and NATIU=BACKGD·PROBIU read that array, not PROB−(PROB−WK2), which rounds to the survivor's ULP
    # (MEASURED FVSem_g16 242065538010661 rootdis 2020: the ×.25 copies' PROBIU after RDEND 14.322094 live vs 14.322093).
    @inbounds for i in 1:n
        prob[i] = old_tpa[i]
        wk2[i]  = (wk2_in !== nothing && i <= length(wk2_in)) ? wk2_in[i] : old_tpa[i] - t.tpa[i]   # MORTS kill already applied
    end
    dbg_any(s) && dbg(s, "FMKILL") && (_mrep(s).e[:tr_wk2] = copy(wk2))      # FMKILL(1) comes before RDTREG (gradd.f:122, :131)
    isp_rec = Int[Int(t.species[i]) for i in 1:n]
    dbh_rec = Float32[t.dbh[i] for i in 1:n]
    # rd_end_kernel! mutates wk2 + driver PROBIU/FPROB/PROBI/PROBIT; OAKL/BBKILL≡0.
    _tr_rd_hold(s) do
        rd_end_kernel!(rd, wk2, prob, d.rrkill, d.rdkill, d.probit, d.probiu, d.fprob,
                       d.probi, d.propi, isp_rec, d.rootl, d.wk22, d.rroott, d.dprob,
                       d.oakl, d.bbkill; probda = d.probda, dbhda = d.dbhda, rootda = d.rootda,
                       dbh = dbh_rec, driver = d)
    end
    @inbounds for i in 1:n
        t.tpa[i] = old_tpa[i] - wk2[i]
        t.tpa[i] < 0.0f0 && (t.tpa[i] = 0.0f0)
    end
    return wk2                                             # RDEND's WK2 (what UPDATE subtracts and OMORT/MortPA read)
end

"""
    rd_grow_apply!(rd, s, stash)

Port of rd/rdgrow.f + the tail rd/rdinoc.f decay, applied to the stashed DG/HTG right
before the DBH/HT update. Reduces each infected host record's diameter and height
growth by the infected-root proportion (post-RDEND PROBIU/FPROB/PROBIT), then decays
the stump root radii for next cycle. Mutates `t.diam_growth`/`t.ht_growth`.
"""
rd_grow_apply!(rd::RootDiseaseState, s::StandState, fint::Real) = _tr_rd_hold(() -> _rd_grow_apply!(rd, s, fint), s)
function _rd_grow_apply!(rd::RootDiseaseState, s::StandState, fint::Real)
    d = rd.driver::RDDriver; t = s.trees; n = t.n
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr)
    tparea = 0.0f0
    @inbounds for id in minrr:maxrr; tparea += rd.parea[id]; end
    if !(n == 0 || tparea == 0.0f0)
        isp_rec = Int[Int(t.species[i]) for i in 1:n]
        dg  = Float32[t.diam_growth[i] for i in 1:n]
        htg = Float32[t.ht_growth[i]   for i in 1:n]
        rd.tr !== nothing && dbg_any(s) && _tr_rdgrow(rd, d, isp_rec)
        rd_grow_kernel!(rd, dg, htg, Float32[t.tpa[i] for i in 1:n], d.probit, d.probiu,
                        d.fprob, d.probi, d.propi, isp_rec)
        @inbounds for i in 1:n
            t.diam_growth[i] = dg[i]
            t.ht_growth[i]   = htg[i]
        end
    end
    # rdtreg.f:220-232 (label 10000, after RDEND/RDGROW, before RDINOC): the first RDTREG after an entry that kept the
    # carryover (INFLAG 1: MRAT < 0) moves it to 2 and saves the stump classes PROBD as CRNSTO for RDCENT.
    if rd.treg_on && rd.inflag == 1
        rd.inflag = Int32(2)
        @inbounds for idi in Int(rd.minrr):Int(rd.maxrr), i in 1:2, j in 1:5
            rd.crnsto[idi, i, j] = d.probd[idi, i, j]
        end
    end
    on = rd.treg_on; rd.treg_on = false
    # rdtreg.f:76-95 GOTO 300 (no patch area, no spores due) passes over RDINOC as well: the stumps are not aged in such a cycle
    on && rd_inoc_decay!(rd, d, fint)                      # rd/rdinoc.f (.FALSE.)
    return
end

# -----------------------------------------------------------------------------
# Engine seams (rd/rdmn1.f, rd/rdmn2.f, rd/rdtreg.f) — wired GATED + LIVE.
# A stand with no RD keyword is byte-identical (s.root_disease === nothing ⇒
# every seam early-returns). A stand WITH an active RDIN block runs the full
# per-cycle mortality/spread/growth-loss driver, .sum-visible.
# -----------------------------------------------------------------------------

"The inventory call of RDPR (rdmn1.f, fvs.f:347)."
function _rd_inventory_pr!(rd::RootDiseaseState, s::StandState)
    rd.icyc = Int32(0)
    fill!(rd.lyarea, 0f0)                                   # rdpr.f:73-77 ICYC 0 (before the ITRN test)
    if s.trees.n > 0
        d = rd.driver::RDDriver
        rd_sum!(d.probit, d.probi, max(1, Int(rd.istep)))
        yr = Int(s.control.cycle_year[1]); iage = Int(s.plot.stand_age)
        rd_pr!(rd, s, yr, iage)
        (rd.irdout && s.control.dbs_rd_detail) && push!(rd.det_rows, (yr, rd_det_report(rd, s, yr)))   # rdpr.f:107 IF (IRDOUT .NE. 0) CALL RDDOUT
    end
    return nothing
end

"""
    root_disease_setup!(s)

fvs.f RDMN1 at stand set-up: RDSETP (center placement and initial infection). Nothing without a root disease block.
"""
function root_disease_setup!(s::StandState)
    rd = s.root_disease; rd_tr!(rd, s)
    trn = dbg_any(s) && rd_extension_linked(s.variant)
    trn && _tr_rd_mn1(s, 1, true)
    trn && !rd_linked(rd) && _tr_rd_mn1(s, 1, false)
    rd_linked(rd) || return nothing
    r = _root_disease_setup!(rd, s)
    trn && _tr_rd_mn1(s, 1, false)
    return r
end
function _root_disease_setup!(rd::RootDiseaseState, s::StandState)
    if !rd_active(rd)                                        # rdmn1.f:98 .NOT. LGO: no RDRANI, no RDSETP, only RDPR's report
        rd.rd_s0 = rd.rd_ss = 55329.0                          # never seeded: rdinit.f:801-802
        rd.driver = rd_build_driver!(rd, s.trees.n)
        rd.pr_due = true
        return nothing
    end
    # rd/rdmn1.f (fvs.f:346 RDMN1(2)): a MANUAL init (not RRTREIN) with ITRN > IRRTRE first COMPRS(IRCOMP,0.5) — only the
    # FVS tree variables, the RD arrays cannot hold the list — and runs RDSETP on the compressed list. That happens after the
    # inventory .sum row and tree list (fvs.f:340 PRTRLS(1)), so jl defers it to the first cycle start (rd_mn1_compress!).
    if !rd.rrtinv && s.trees.n > RD_IRRTRE && sum(rd.parea) != 0f0
        rd.setp_deferred = true
        mr_rdtout!(s)                               # rdmn1.f:80 (RDMN1(1), before RDSETP)
        return nothing
    end
    # RDSETP → RDCLOC/RDAREA (center placement) + RDIPRP + per-record PROBI/PROBIU/
    # FPROB/PROPI + RDINOC(true) — the initial-infection state (LSTART, ISTEP=1).
    _tr_rd_setp(() -> rd_setp!(rd, s), rd, s)
    mr_rdtout!(s)                                   # rdmn1.f:80: before RDSETP, which writes nothing and leaves RDDAM's and STREAD's lists
    rd.driver = rd_build_driver!(rd, s.trees.n)     # 3-D PROBI/PROPI + stump lists
    rd.icyc = Int32(0)
    # rdmn1.f:31-37 RRTREIN: RDSETP ran at RDMN1(1); RDMN1(2) then COMPRS(IRCOMP, 0.5) when ITRN > IRCOMP (RDCMPR merges
    # the RD rows — the driver exists) and RDPR reports the compressed list — deferred to the first cycle start as above.
    if rd.rrtinv && s.trees.n > Int(rd.ircomp) && sum(rd.parea) != 0f0
        rd.setp_deferred = true
        return nothing
    end
    # RDSUM: the inventory (1990/icyc=0) FVS_RD_Sum row — RDPR#1 at fvs.f:347, before the cycle
    # loop, after the inventory's volumes and mistletoe table: rd_mn1_compress! (pre-projection: rdkill/probda/rrrate=0
    # ⇒ Mort/Stumps/Spread=0, Inf/UnInf/BA from the initial infection). Populate PROBIT (=Σ PROBI) first, as RDPR would.
    # rdpr.f:79 IF (ITRN .EQ. 0) RETURN — no tree records ⇒ no RDPR report row (a bare stand writes no FVS_RD_Sum).
    rd.pr_due = true
    return nothing
end

"""
    rd_mn1_compress!(s)

rd/rdmn1.f:136-162 (INUM=2, manual init, ITRN > IRRTRE): zero WK2, COMPRS(IRCOMP, 0.5), book activity 250 as done
(OPADD), SPESRT, then RDSETP (statement 222) and the inventory RDPR row (fvs.f:347) on the compressed list. Runs once,
at the first cycle start (after the inventory outputs); COMPRS here leaves NOTRIP alone (only COMCUP sets it).
MEASURED FVSbc_dbfix Fir.20 rootdis: 1540 records ⇒ "COMPRESS DONE IN 2020" to 400 (2030 tree list 1200 rows).
"""
function rd_mn1_compress!(s::StandState)
    trn = dbg_any(s) && rd_extension_linked(s.variant) && !haskey(_mrep(s).e, :tr_rdmn12)      # the cycle driver may call this twice
    trn && (_mrep(s).e[:tr_rdmn12] = true; _tr_rd_mn1(s, 2, true))
    rd = s.root_disease
    trn && !(rd isa RootDiseaseState && rd.setp_deferred) && _tr_rd_mn1(s, 2, false)
    rd isa RootDiseaseState || return nothing
    rd.pr_due && (rd.pr_due = false; _rd_inventory_pr!(rd, s))
    rd.setp_deferred || return nothing
    rd.setp_deferred = false
    # COMPRS classifies on DG(I) (comprs.f:166), which at fvs.f:346 still holds the LSTART dgdriv.f DO 220 DG: the measured
    # increment, 0 at HT≤4.5, else the calibration-DGF dub (MEASURED FVSbc_instr Fir.20: 0.555/0.980/… live vs jl 0).
    t = s.trees
    # (every variant: the DO 220 DG is what DG holds at fvs.f:346 whichever variant runs; RRTREIN compresses here too)
    dg0 = cycle0_do220_dg(s)
    dg0 === nothing || copyto!(t.diam_growth, 1, dg0, 1, t.n)
    # OLDPCT is CRATET's (cratet.f:513, LSTART) when COMPRS merges it (comprs.f:839/898/955): seed it on the inventory
    # records first, so compress! merges it as FVS does (seeding after the compression lost the backdated percentile).
    s.control.oldpct_preseeded = s.control.oldpct_preseeded || _seed_cycle1_oldpct!(s)
    compress!(s, Int(rd.ircomp), 0.5)
    mr_ifst!(s); mr_ontcur!(s, _ev_dbh_order(s))             # rdmn1.f:201-206
    y1 = Int(s.control.cycle_year[1]); op_add!(s, y1, 250, y1, (Int(rd.ircomp), 0.5f0); rank = -4)      # rdmn1.f:160-163
    # No DENSE follows (unlike COMCUP, comcup.f:91), and GRINCR re-DENSEs only after a thin (grincr.f:304): cycle 1's
    # DGF reads the inventory DENSE's BA/RELDEN/AVH and the PCT COMPRS merged (comprs.f:925). MEASURED FVSbc_instr Fir.20
    # rootdis cycle-1 DGDRIV WK2 ~1% off on all 400 records when jl re-DENSEd the compressed list.
    rd.skip_dense = true
    if !rd.rrtinv                                           # rdmn1.f:166 LTEE .AND. INUM 2 ⇒ GOTO 225 (no second RDSETP)
        rd_setp!(rd, s)
        rd.driver = rd_build_driver!(rd, s.trees.n)
    end
    trn && _tr_rd_mn1(s, 2, false)
    rd.icyc = Int32(0)
    _rd_inventory_pr!(rd, s)
    return nothing
end

"""
    root_disease_mn2!(s, fint)

grincr.f RDMN2 seam (each cycle, before tripling). Advances the time-slot counter
ISTEP, zeroes the RRKILL accumulator, and re-sums PROBIT (rd/rdmn2.f). Live when RD
is active. RDSHST: see rd_mn2_advance!.
"""
function root_disease_mn2!(s::StandState, fint::Real)
    rd = s.root_disease
    rd_linked(rd) || return nothing
    d = rd.driver
    d === nothing && return nothing
    s.trees.n == 0 && return nothing
    rd.mn2_cyc == s.control.cycle && return nothing          # already run this cycle (ahead of the driver's CUTS)
    rd.mn2_cyc = s.control.cycle
    rd.icyc += Int32(1)
    # rdmn2.f:59 IYEAR = IYEAR + INT(XFINT), XFINT = OLDFNT (grincr.f:225): the length of the cycle BEFORE, in cycle 1 its own (grincr.f:63-67)
    _ic = Int(s.control.cycle) + 1
    rd.iyear += Int32(_ic > 1 ? cycle_year_at(s.control, _ic - 1) - cycle_year_at(s.control, _ic - 2) : trunc(Int, Float32(fint)))
    # grincr.f:281/285 OLDTPA=TPROB, ORMSQD=RMSQD from the cycle-start DENSE (just run by compute_density!) — before CUTS,
    # REGENT's small-tree DBH and the tripling; rd_control!'s RDROOT reads these, not a sum over its (grown) records.
    let t = s.trees, tp = 0f0, sd2 = 0f0, ind1 = _dense_ind1(s.variant)
        @inbounds for i in _dense_order(s)
            p = t.tpa[i]; dd = t.dbh[i]
            tp += p; sd2 += ind1 ? dd * (dd * p) : p * dd^2
        end
        rd.oldtpa = tp; rd.ormsqd = tp > 0f0 ? sqrt(sd2 / tp) : 0f0
    end
    # rebuild the driver if the record count changed (COMCUP dropped PROB≤1e-5 records)
    d.n == s.trees.n || (d = rd.driver = _rd_resize_driver!(rd, d, s.trees.n, s))
    rd_mn2_advance!(rd, d.rrkill, d.probit, d.probi, fint)
    return nothing
end

"""
    root_disease_treg!(s, fint)

gradd.f RDTREG seam (each cycle, after growth increments, on the PRE-growth DBH — FVS
runs RDTREG in GRADD before UPDATE). Runs the full per-cycle spread chain
(`rd_control!`: FPROB/ROOTL/RDOAGM → RDCNTL RDINSD/RDSPRD/RDRATE/RDAREA/RDINF/RDMORT),
producing RRKILL + the aged PROBI/PROPI. The downstream RDEND (→ WK2 mortality) runs
at FVS MORTS time via `rd_end_apply!`, and RDGROW (→ DG/HTG) via `rd_grow_apply!`
just before the DBH update — both woven into `grow_cycle!`.
"""
function root_disease_treg!(s::StandState, fint::Real)
    rd = s.root_disease
    dbg_any(s) && rd_extension_linked(s.variant) && _tr_rdtreg(s, true)
    rd_linked(rd) || return nothing
    rd.driver === nothing && return nothing
    _tr_rd_hold(() -> rd_control!(rd, s, fint), s)
    return nothing
end

# COMCUP compaction of the driver: FVS does not compress the RD arrays for the
# manual-RRINIT path (RDRDEL is treelist-only), so a dropped record desyncs. Best-
# effort guard — copy the overlapping record prefix from the old driver (stumps carry
# through unchanged). For the turnkey no record reaches PROB≤1e-5 within 10 cycles, so
# this never fires there; it exists so an unrelated stand cannot crash the seam.
# Copy the per-record rows 1:nr of `src` into `dst` (the fields _rd_resize_driver! carries).
function _rd_copy_rows!(dst::RDDriver, src::RDDriver, nr::Int)
    @inbounds for i in 1:nr
        for it in 1:RD_ISTEP_MAX, ip in 1:2
            dst.probi[i,it,ip] = src.probi[i,it,ip]; dst.propi[i,it,ip] = src.propi[i,it,ip]
        end
        dst.probit[i] = src.probit[i]; dst.probiu[i] = src.probiu[i]; dst.fprob[i] = src.fprob[i]
        dst.ffprob[i,1] = src.ffprob[i,1]; dst.ffprob[i,2] = src.ffprob[i,2]
        dst.rootl[i] = src.rootl[i]; dst.wk22[i] = src.wk22[i]; dst.rroott[i] = src.rroott[i]
        dst.rdkill[i] = src.rdkill[i]; dst.rrkill[i] = src.rrkill[i]
        for k in 1:3; dst.oakl[k,i] = src.oakl[k,i]; dst.bbkill[k,i] = src.bbkill[k,i]; end
    end
    return dst
end

function _rd_resize_driver!(rd::RootDiseaseState, old::RDDriver, n::Int, s::Union{StandState,Nothing} = nothing)
    d = rd_build_driver!(rd, n)
    m = min(n, old.n)
    # FVS's per-record RD arrays are fixed-size COMMON: a slot past ITRN keeps its last values (TREDEL/RDTDEL move a record
    # down and mark only WK22/RROOTT −1 at the old slot; rd_truncate_driver! after COMPRS). Keep that image in rd.backing
    # (refreshed from `old` here) and seed every row the new driver covers from it; RDESTB below then resets its fields on
    # the rows past old.n. A record booked into a reused slot so inherits the slot's ROOTL/RRKILL/RDKILL/OAKL/FFPROB(,1).
    bk = rd.backing
    if bk === nothing || size(bk.fprob, 1) <= size(old.fprob, 1)
        bk = rd.backing = deepcopy(old)
    else
        _rd_copy_rows!(bk, old, size(old.fprob, 1))
    end
    live = old                                           # the stand-level arrays below come from the live driver
    old = bk
    mc = min(n, size(old.fprob, 1))
    @inbounds for i in 1:mc
        for it in 1:RD_ISTEP_MAX, ip in 1:2
            d.probi[i,it,ip] = old.probi[i,it,ip]; d.propi[i,it,ip] = old.propi[i,it,ip]
        end
        d.probit[i] = old.probit[i]; d.probiu[i] = old.probiu[i]; d.fprob[i] = old.fprob[i]
        d.ffprob[i,1] = old.ffprob[i,1]; d.ffprob[i,2] = old.ffprob[i,2]
        d.rootl[i] = old.rootl[i]; d.wk22[i] = old.wk22[i]; d.rroott[i] = old.rroott[i]
        # carry the prev-cycle other-agent/beetle kills (RDBB4 STEMS reads PROAKL(DSII)
        # + PRANKL = last cycle's OAKL/RDKILL) and the RDKILL itself.
        d.rdkill[i] = old.rdkill[i]
        for k in 1:3; d.oakl[k,i] = old.oakl[k,i]; d.bbkill[k,i] = old.bbkill[k,i]; end
    end
    d.rrates .= live.rrates; d.rrrate .= live.rrrate; d.areanu .= live.areanu
    d.shcent .= live.shcent; d.nscen .= live.nscen; d.icensp .= live.icensp
    d.probda .= live.probda; d.dbhda .= live.dbhda; d.rootda .= live.rootda
    d.decrat .= live.decrat; d.jraged .= live.jraged
    d.probd .= live.probd; d.dbhd .= live.dbhd; d.rootd .= live.rootd
    # RDESTB (rd/rdestb.f, called from estab.f for each newly-established regen record):
    # FVS runs the RD model on a REGENERATING stand by entering each new tree into the
    # disease area as UNINFECTED-in-patch (PROBIU = PROB·PAREA[idityp], FPROB = PROB,
    # PROBI = 0). Records [m+1 : n] are the ones that establishment appended since the
    # driver was last sized. On a BARE stand (0 inventory trees) EVERY record is new, so
    # without this the driver stays all-zero and the disease effect (rd/rdgrow.f growth
    # floor) never fires. TPAREA gate mirrors rdestb.f:52. ROOTL/RROOTT are left to the
    # per-cycle rd_control! recompute (it rebuilds rootl for ALL records). FPROB/FFPROB are set for
    # every new record (MEASURED FVSie_up e_bbas: a BBTYPE1 on non-host AS regen kills from that
    # outside pool); PROBIU only for a host disease type (idi ≥ 1, below).
    if s !== nothing && n > m
        t = s.trees; irt = rd.irtspc; maxrr = Int(rd.maxrr); minrr = Int(rd.minrr)
        tparea = 0.0f0
        @inbounds for id in minrr:maxrr; tparea += rd.parea[id]; end
        if tparea != 0.0f0
            itst = clamp(Int(rd.istep), 1, RD_ISTEP_MAX)
            length(rd.probl) < n && append!(rd.probl, zeros(Float32, n - length(rd.probl)))
            @inbounds for i in (m+1):n
                rd.probl[i] = t.tpa[i]                      # rdestb.f:67 PROBL(N) = ANS (every new record; RDCSD SDI reads it)
                if i <= mc                                  # a reused post-COMPRS slot: rdestb.f:66-72,:79 resets
                    for it in 1:itst; d.probi[i,it,1] = 0f0; d.probi[i,it,2] = 0f0; end
                    d.wk22[i] = 0f0
                end
                ans = t.tpa[i]                              # RDESTB ANS = PROB(N)
                d.fprob[i]    = ans                         # rdestb.f:56 FPROB(N)  = ANS — every record, host or not
                d.ffprob[i,2] = ans                         # rdestb.f:57 FFPROB(N,2)= ANS
                ksp = Int(t.species[i]); ksp == 0 && continue
                base = Int(irt[ksp])
                idi = maxrr < 3 ? Int(rd.idityp[base]) : maxrr
                # rdestb.f:68 PROBIU(N) = ANS·PAREA(IDI). A non-host of the annosus types has IDI = IDITYP = 0, and PAREA(0) is
                # an out-of-bounds read: the word before PAREA in /RDCOM/, ORATE(3·MAXSP) — 0 unless a cycle had 3·MAXSP
                # eligible bark-beetle events (MEASURED private FVSie rdestb print: 69 BBTYPE1 events ⇒ ORATE(69) = 0.05 ⇒
                # PROBIU 0.27 for AS/OH regen). A non-host is in no patch: PROBIU = 0 (the patched rdestb.f,
                # docs/FVS_SOURCE_BUGS.md "rd/rdestb.f:68 PAREA(0)").
                if idi <= 0
                    d.probiu[i] = 0.0f0
                    continue
                end
                d.probiu[i]   = ans * rd.parea[idi]         # PROBIU(N) = ANS·PAREA(IDI)
                # PROBI(N,·,·) already 0 from rd_build_driver!; WK22 already 0.
            end
            rd_sum!(d.probit, d.probi, Int(rd.istep))       # PROBIT = Σ PROBI (unchanged; new PROBI=0)
        end
    end
    return d
end

"""
    rd_cycle_start!(s)

Start-of-cycle WRD bookkeeping, at the DGDRIV seam (before `diameter_growth!` overwrites
`diam_growth`):
1. Size the RD driver to the tree list. Records appended by last cycle's establishment were
   entered into the disease area by RDESTB at establishment time (estab.f → rdestb.f), so they
   must carry that state BEFORE this cycle's TRIPLE (RDTRIP splits it). Resizing here (with the
   RDESTB init in `_rd_resize_driver!`) instead of first at the RD seam keeps them from being
   tripled with zero disease state; on a non-tripling cycle it is the same RDESTB init on the same
   pre-mortality PROB, just earlier.
2. Snapshot WK1(I) = DG(I) (bm/dgdriv.f:161 and the other variants' dgdriv WK1=DG), the value
   RDPR's CFVPA sums; records added since the last sizing are establishment records, whose DG
   FVS zeroes at birth (estab.f:645, esuckr.f:318) ⇒ WK1 = 0.
"""
function rd_cycle_start!(s::StandState)
    rd = s.root_disease
    (rd === nothing || !rd_linked(rd) || rd.driver === nothing) && return
    t = s.trees; n = t.n
    d = rd.driver::RDDriver
    m = d.n
    m == n || (rd.driver = _rd_resize_driver!(rd, d, n, s))
    # dgdriv.f:144 WK1(I)=DG(I) runs over EVERY record, last cycle's regeneration included (tt/dgdriv.f:149-151 DO 5
    # I=1,ITRN, the same in every western dgdriv): ESTAB zeroes a booked record's WK1 (estab.f:650/1255) but its closing
    # ESGENT → REGENT(LESTB) then gives it a DG — EM/IE regent.f:941 DG(K)=DK (carried in dg_prev), tt/regent.f:935-962
    # (≤DGMX) + strp/esgent.f:57-62 — which the next DGDRIV copies. Only an ESUCKR sprout keeps DG=0 (esuckr.f:322).
    # (MEASURED FVSem_g16 196378260020004 rootdis, RD_Sum 2042: record 393 WK1 0.5952508 live vs 0 jl ⇒ Live_Merch_CuFt
    # 131.93132 vs 130.13326; FVStt_up TTRB PLANT LP 2005, RD_Sum 2022 Live_Merch_CuFt 262.808 live vs 23.734 when the
    # cycle-1 regen was held at WK1=0.)
    # WK1 is DGDRIV's start-of-cycle DG (dgdriv.f:144). At cycle 1 that is the calibration's DO-220 value — the measured
    # increment, 0 at HT≤4.5, else the DGF dub — which EM/IE carry in dg_prev (em_cycle0_wk1!/ie_cycle0_wk1!, already
    # applied here); afterwards dg_prev == diam_growth. The raw input DG left every unmeasured tree at 0 (MEASURED
    # FVSem_g16 3087467010690 rootdis 1998: Live_Merch_CuFt = ΣTCLAS·WK1 live 472.71, jl 0).
    # BM: bm/dgdriv.f:161 WK1(I)=DG(I) reads the same DO-220 array (:746-769), which bm_cycle0_dg rebuilds from the
    # calibration stash — a MEASURED increment (DG>0, HT>4.5; inside-bark after the IDG=1/3 DO-105 BRATIO) is KEPT,
    # only the unmeasured records get the DGF dub. (The old dub-only overwrite in diameter_growth! replaced measured
    # DG too: FVSbm_g16 177426703020004 rootdis 2022 Live_Merch_CuFt live 14.767031, jl 7.051225 ⇒ 14.767029.)
    # TT/CI: cycle 1's WK1 is likewise the DO-220 DG the calibration left (tt|ci/dgdriv.f WK1(I)=DG(I); 0 at HT<=4.5), which
    # simulate.jl loads into dg_prev (tt_do220_dg/ci_do220_dg) just before this; t.diam_growth still holds the input DG, -1 for
    # a missing increment (MEASURED FVStt_g16 1856089798290487 rootdis: a 1.01-ft LP seedling at 1349 TPA carried WK1=-1 ⇒
    # Live_Merch_CuFt -1109.86 jl vs 10.205 live).
    # KT: kt/dgdriv.f:131 WK1(I)=DG(I) after the kt/dgdriv.f:716-742 DO-220 calibration — the same seam (kt_do220_dg).
    _do220_c0 = (s.variant isa Teton || s.variant isa CentralIdaho || s.variant isa Kootenai) && Int(s.control.cycle) == 0 &&
                length(t.dg_prev) >= n
    # CR/UT/SO/WS/EC/NC/WC/PN: the same dgdriv.f `WK1(I)=DG(I)` (e.g. nc/dgdriv.f:131, wc/dgdriv.f:128) — at cycle 1 the
    # DO-220 DG of each build's LSTART calibration (do220_dg, the variant's BRATIO(ISPC,DBH,HT)), not the input increment
    # or its −1 missing sentinel (tiered NC 15303130010497 rootdis 2015 Live_Merch_CuFt 115.76 live / 0 jl).
    _west_c0 = (s.variant isa CentralRockies || s.variant isa Utah || s.variant isa SouthCentralOregon ||
                s.variant isa WestSierra || s.variant isa EastCascades || s.variant isa Klamath ||
                s.variant isa WestCascades || s.variant isa PacificNorthwest) && Int(s.control.cycle) == 0 &&
               length(s.calib.dub_wk2) == n                 # (not the driver's size, which is still that before a thinning of this cycle)
    wsrc = (s.variant isa EasternMontana || s.variant isa InlandEmpire || _do220_c0) ? t.dg_prev :
           (s.variant isa BlueMountains && Int(s.control.cycle) == 0) ? bm_cycle0_dg(s) :
           _west_c0 ? Float32[do220_dg(s, i, t.dbh[i], variant_bratio(s, t.species[i], t.dbh[i], t.height[i])) for i in 1:n] :
           t.diam_growth
    rd.wk1 = Float32[(i <= length(wsrc) ? wsrc[i] : 0.0f0) for i in 1:n]
    return
end

"""
    rd_tdel!(rd, ivac, irec)

rd/rdtdel.f — called by TREDEL (base/tredel.f:95) right after TREMOV moves tree record
IREC into the vacancy IVAC: move the WRD per-record state with it so the disease
bookkeeping stays attached to the same tree. Without this a swap-from-end compaction
(COMCUP each cycle, TREDEL after a thin) leaves each moved tree carrying the DELETED
record's (≈0) PROBIU/PROBIT/FPROB, and its own state is truncated away when the driver is
next resized — the surviving stems drop out of the disease area and escape RD and bark-
beetle mortality. Moves exactly RDTDEL's set (WK22, RROOTT, ROOTL, RRKILL, FPROB, PROBIU,
PROBIT, PROBL, FFPROB, PROBI/PROPI over 1:ISTEP); RDKILL/OAKL/BBKILL are NOT moved (as in
FVS). ROOTH/XMTH are not carried by the jl driver. Gate = RDATV LGO + TPAREA≠0 (rdtdel.f).
"""
function rd_tdel!(rd::RootDiseaseState, ivac::Int, irec::Int)
    (irec <= length(rd.wk1) && ivac <= length(rd.wk1)) && (rd.wk1[ivac] = rd.wk1[irec])   # TREMOV WK1 (tremov.f:94)
    _rdt(rd, "RDTDEL") && _tr_rdtdel(rd.tr, rd)
    rd_active(rd) || return                           # RDATV: LGO = RRTINV .OR. RRMAN
    d = rd.driver
    d === nothing && return
    tparea = 0.0f0
    @inbounds for idi in Int(rd.minrr):Int(rd.maxrr); tparea += rd.parea[idi]; end
    tparea == 0.0f0 && return
    (irec > d.n || ivac > d.n) && return
    itstp = max(1, Int(rd.istep))
    @inbounds begin
        d.wk22[ivac]   = d.wk22[irec];   d.wk22[irec]   = -1.0f0
        d.rroott[ivac] = d.rroott[irec]; d.rroott[irec] = -1.0f0
        d.rootl[ivac]  = d.rootl[irec]
        d.rrkill[ivac] = d.rrkill[irec]
        d.fprob[ivac]  = d.fprob[irec]
        d.probiu[ivac] = d.probiu[irec]
        d.probit[ivac] = d.probit[irec]
        (irec <= length(rd.probl) && ivac <= length(rd.probl)) && (rd.probl[ivac] = rd.probl[irec])
        d.ffprob[ivac,1] = d.ffprob[irec,1]
        d.ffprob[ivac,2] = d.ffprob[irec,2]
        for jinf in 1:itstp, ip in 1:2
            d.probi[ivac,jinf,ip] = d.probi[irec,jinf,ip]
            d.propi[ivac,jinf,ip] = d.propi[irec,jinf,ip]
        end
    end
    return
end

"""
    rd_tdel_hook(s) -> Union{Nothing,Function}

The `onmove` callback for `tredel_compact!`/`comcup!`: `rd_tdel!` bound to the stand's
root-disease state when an RD driver exists, else `nothing` (no-RD stands unaffected).
"""
rd_tdel_hook(s) = (s.root_disease !== nothing && rd_linked(s.root_disease) &&
                   s.root_disease.driver !== nothing) ?
                  ((iv, ir) -> rd_tdel!(s.root_disease, iv, ir)) :
                  dbg_any(s) && rd_extension_linked(s.variant) && dbg(s, "RDTDEL") ? ((_, _) -> _tr_rdtdel(s, s.root_disease)) : nothing

"""
    rd_cmpr!(s, classes, wk2)

rd/rdcmpr.f — COMPRS (base/comprs.f:672) hands the root-disease model the classes before the tree records merge: for
each class with more than one member, the survivor IREC1 = IND(I1) (the class's smallest record after comprs.f DO 210)
takes the SUM of FPROB/PROBIT/PROBIU/PROBL/RRKILL/RDKILL/WK22/FFPROB(·,1:2)/OAKL(1:3) and of PROBI(·,J,IP) over
J=1..IENDYR (IENDYR=ICYC+1), the PROB-weighted mean of ROOTL/RROOTT (PROB = WK5 = PROB+WK2, comprs.f:665-667), and
PROPI = Σ PROPI·PROBI / (Σ PROBI + 1E-5). Sums run IREC1 first, then the rest in class order (REAL). XMTH/ROOTH are
not carried by the jl driver (as rd_tdel!). Gate: RDATV LGO, TPAREA≠0 (rdcmpr.f:57-66).
"""
function rd_cmpr!(s::StandState, classes::Vector{Vector{Int}}, wk2::Bool)
    rd = s.root_disease
    rd isa RootDiseaseState || return
    # rd.wk1 mirrors the base WK1 (dgdriv.f DO 5), which COMPRS itself merges for every multi-member class with TXP≠0:
    # WK1(IREC1) = Σ WK1·WK5 / TXP, IREC1 first (comprs.f:841/900/957). RDPR's Live_Merch_CuFt reads it.
    if !isempty(rd.wk1)
        tw = s.trees
        # Records booked since the cycle-start snapshot are this cycle's sprouts/regeneration, whose WK1 FVS zeroes at
        # birth (esuckr.f:318, estab.f:650); ESCPRS merges them like any member (MEASURED FVStt_up ttfs RRTYPE 3 +
        # SIMFIRE 2002: the cycle-1 sprout ESCPRS classes holding a sprout kept their IREC1 WK1 ⇒ 2012 Live_Merch_CuFt
        # 29.32 jl vs 28.37 live).
        length(rd.wk1) < tw.n && append!(rd.wk1, zeros(Float32, tw.n - length(rd.wk1)))
        nw = length(rd.wk1)
        for mem_in in classes
            length(mem_in) == 1 && continue
            mem = copy(mem_in)
            @inbounds for ii in 2:length(mem)
                mem[1] > mem[ii] && ((mem[1], mem[ii]) = (mem[ii], mem[1]))
            end
            any(r -> r > nw, mem) && continue
            @inbounds begin
                xp = tw.tpa[mem[1]] + (wk2 ? tw.mort_pa[mem[1]] : 0f0)
                txp = xp; wk1i = rd.wk1[mem[1]] * xp
                for k in 2:length(mem)
                    r = mem[k]; xr = tw.tpa[r] + (wk2 ? tw.mort_pa[r] : 0f0)
                    txp += xr; wk1i += rd.wk1[r] * xr
                end
                txp == 0f0 || (rd.wk1[mem[1]] = wk1i / txp)
            end
        end
    end
    (rd_active(rd) && rd.driver !== nothing) || return
    tparea = 0.0f0
    @inbounds for idi in Int(rd.minrr):Int(rd.maxrr); tparea += rd.parea[idi]; end
    tparea == 0.0f0 && return
    d = rd.driver::RDDriver; t = s.trees
    iend = clamp(Int(rd.istep), 1, RD_ISTEP_MAX)
    np = length(rd.probl)
    txp8 = zeros(Float32, iend, 2); prop1 = zeros(Float32, iend, 2)
    txp15 = zeros(Float32, 3)
    for mem_in in classes
        length(mem_in) == 1 && continue
        mem = copy(mem_in)
        @inbounds for ii in 2:length(mem)                 # comprs.f DO 210: IND(I1) = the class's smallest record
            mem[1] > mem[ii] && ((mem[1], mem[ii]) = (mem[ii], mem[1]))
        end
        any(r -> r > d.n, mem) && continue                # records the driver does not hold (never for a sized driver)
        r1 = mem[1]
        w(r) = t.tpa[r] + (wk2 ? t.mort_pa[r] : 0f0)      # WK5
        @inbounds begin
            txp = w(r1)
            txp1 = d.fprob[r1]; txp2 = d.probit[r1]; txp3 = d.probiu[r1]
            txp4 = r1 <= np ? rd.probl[r1] : 0f0
            txp5 = d.rrkill[r1]; txp7 = d.rdkill[r1]; txp10 = d.wk22[r1]
            f1 = d.ffprob[r1,1]; f2 = d.ffprob[r1,2]
            for j in 1:3; txp15[j] = d.oakl[j,r1]; end
            for j in 1:iend, ip in 1:2; txp8[j,ip] = d.probi[r1,j,ip]; end
            for k in 2:length(mem)
                r = mem[k]
                txp += w(r)
                txp1 += d.fprob[r]; txp2 += d.probit[r]; txp3 += d.probiu[r]
                r <= np && (txp4 += rd.probl[r])
                txp5 += d.rrkill[r]; txp7 += d.rdkill[r]; txp10 += d.wk22[r]
                f1 += d.ffprob[r,1]; f2 += d.ffprob[r,2]
                for j in 1:3; txp15[j] += d.oakl[j,r]; end
                for j in 1:iend, ip in 1:2; txp8[j,ip] += d.probi[r,j,ip]; end
            end
            xp = w(r1)
            root1 = d.rootl[r1] * xp; root3 = xp * d.rroott[r1]
            for j in 1:iend, ip in 1:2; prop1[j,ip] = d.propi[r1,j,ip] * d.probi[r1,j,ip]; end
            for k in 2:length(mem)
                r = mem[k]; xr = w(r)
                root1 += d.rootl[r] * xr; root3 += d.rroott[r] * xr
                for j in 1:iend, ip in 1:2; prop1[j,ip] += d.propi[r,j,ip] * d.probi[r,j,ip]; end
            end
            d.rootl[r1] = txp == 0f0 ? 0f0 : root1 / txp
            d.fprob[r1] = txp1; d.probit[r1] = txp2; d.wk22[r1] = txp10
            d.ffprob[r1,1] = f1; d.ffprob[r1,2] = f2
            for j in 1:3; d.oakl[j,r1] = txp15[j]; end
            d.rroott[r1] = txp == 0f0 ? 0f0 : root3 / txp
            d.probiu[r1] = txp3
            r1 <= np && (rd.probl[r1] = txp4)
            d.rrkill[r1] = txp5; d.rdkill[r1] = txp7
            for j in 1:iend, ip in 1:2
                d.probi[r1,j,ip] = txp8[j,ip]
                d.propi[r1,j,ip] = prop1[j,ip] / (txp8[j,ip] + 0.00001f0)
            end
        end
    end
    return
end

"""
    rd_estb_sync!(s)

ESTAB calls RDESTB for each record as it books it (estb/estab.f:1247/1336/1426, strp/estab.f:640): enter the records
booked since the driver was last sized (rows d.n+1:ITRN, WK1=0 as estab.f sets) before a mid-ESTAB ESCPRS, so RDCMPR
merges their disease state the way the oracle's COMMON holds it. jl otherwise applies RDESTB lazily at the next sizing.
"""
function rd_estb_sync!(s::StandState)
    rd = s.root_disease
    (rd isa RootDiseaseState && rd_linked(rd) && rd.driver !== nothing) || return
    d = rd.driver::RDDriver
    n = s.trees.n
    d.n < n || return
    @inbounds for i in (d.n + 1):min(n, length(rd.wk1)); rd.wk1[i] = 0f0; end
    rd.driver = _rd_resize_driver!(rd, d, n, s)
    return
end

"""
    rd_sprout_sync!(s)

ESUCKR (estb/strp esuckr.f) books its stump/root sprouts WITHOUT calling RDESTB — only ESTAB's record blocks do
(estb estab.f:1247/1336/1426, strp :640, ak, ls, canada/bc) — so a sprout is never entered into the disease area as
uninfected-in-patch: its PROBIU/FPROB/FFPROB/PROBI/WK22 are whatever its slot already holds (the fixed-size RD COMMON;
0 in a never-used slot). Size the driver over the sprouts booked so far WITHOUT the RDESTB reset, so a later
rd_estb_sync!/resize does not treat them as ESTAB records; RDCMPR in a following ESCPRS then merges them as FVS does.
WK1 of a sprout is 0 (esuckr.f:326).
"""
function rd_sprout_sync!(s::StandState)
    rd = s.root_disease
    (rd isa RootDiseaseState && rd_linked(rd) && rd.driver !== nothing) || return
    d = rd.driver::RDDriver
    n = s.trees.n
    d.n < n || return
    @inbounds for i in (d.n + 1):min(n, length(rd.wk1)); rd.wk1[i] = 0f0; end
    rd.driver = _rd_resize_driver!(rd, d, n, nothing)       # s = nothing ⇒ no RDESTB on rows d.n+1:n
    return
end

"""
    rd_truncate_driver!(s, n)

After a COMPRS compaction to `n` records (comprs.f:1007 TREDEL): the driver now holds `n` live records, but — as in
FVS, whose RD arrays are fixed-size COMMON — the rows past `n` keep what TREDEL left there (RDTDEL moves a survivor
down and marks only WK22/RROOTT −1 at its old slot). A record ESTAB/ESUCKR later books into such a slot gets RDESTB's
resets (FPROB/FFPROB(,2)/PROBI/PROBIU/WK22, rdestb.f) on top of the slot's stale ROOTL/RRKILL/RDKILL/OAKL/FFPROB(,1)
— `_rd_resize_driver!` copies those stale rows and applies RDESTB past `d.n`. WK1 of a booked record is 0 (estab.f WK1=0).
"""
function rd_truncate_driver!(s::StandState, n::Int)
    rd = s.root_disease
    rd isa RootDiseaseState || return
    @inbounds for i in (n + 1):length(rd.wk1); rd.wk1[i] = 0f0; end
    rd.driver === nothing && return
    d = rd.driver::RDDriver
    d.n > n && (d.n = n)
    return
end

# -----------------------------------------------------------------------------
# RDTRIP (rd/rdtrip.f, called from prgnos/triple.f) — triple the RD per-record
# arrays when the FVS tree list is TRIPLEd. In FVS growth order (tregro.f) GRINCR
# runs TRIPLE (grincr.f:543) BEFORE GRADD runs RDTREG→RDGROW (rdtreg.f:217), so
# RDGROW (and the downstream volume) operate on the ALREADY-tripled list. triple.f
# calls RDTRIP(ITFN,I,WEIGHT) for each split child, scaling the parent's infection
# state by WEIGHT (PROBI/PROBIT/PROBIU/FPROB/FFPROB/WK22/RRKILL/RDKILL/OAKL) and
# copying PROPI/ROOTL/RROOTT unchanged. FVSjl's triple_records! splits each parent
# i into central=i·0.60 + upper=(nlive+2i-1)·0.25 + lower=(nlive+2i)·0.15; this
# routine extends the RD driver to 3·nlive and applies the same split, so the RD
# driver stays sized to the tree list. Without it rd_grow_apply!/rd_end_apply! read
# past the nlive-sized driver (garbage ⇒ nondeterministic growth-loss + volume
# InexactError crashes). Called from grow_cycle! right after triple_records!.
function rd_triple_driver!(rd::RootDiseaseState, nlive::Int)
    rd_linked(rd) || return
    d = rd.driver
    d === nothing && return
    nlive <= 0 && return
    tparea = 0.0f0
    @inbounds for idi in Int(rd.minrr):Int(rd.maxrr); tparea += rd.parea[idi]; end
    tparea == 0.0f0 && return                       # rdtrip.f TPAREA gate
    istep = Int(rd.istep)
    newn  = 3 * nlive
    dn = rd_build_driver!(rd, newn)
    # Copy the parent records (1..nlive) intact + all center/stump (non-record) arrays.
    m = min(nlive, d.n)
    @inbounds for i in 1:m
        for it in 1:RD_ISTEP_MAX, ip in 1:2
            dn.probi[i,it,ip] = d.probi[i,it,ip]; dn.propi[i,it,ip] = d.propi[i,it,ip]
        end
        dn.probit[i]=d.probit[i]; dn.probiu[i]=d.probiu[i]; dn.fprob[i]=d.fprob[i]
        dn.ffprob[i,1]=d.ffprob[i,1]; dn.ffprob[i,2]=d.ffprob[i,2]
        dn.rootl[i]=d.rootl[i]; dn.rrkill[i]=d.rrkill[i]; dn.rdkill[i]=d.rdkill[i]
        dn.wk22[i]=d.wk22[i]; dn.rroott[i]=d.rroott[i]
        for k in 1:3; dn.oakl[k,i]=d.oakl[k,i]; dn.bbkill[k,i]=d.bbkill[k,i]; end
        for a in 1:4, b in 1:3; dn.dprob[i,a,b]=d.dprob[i,a,b]; end
    end
    dn.rrates .= d.rrates; dn.rrrate .= d.rrrate; dn.areanu .= d.areanu
    dn.shcent .= d.shcent; dn.nscen .= d.nscen; dn.icensp .= d.icensp
    dn.probda .= d.probda; dn.dbhda .= d.dbhda; dn.rootda .= d.rootda
    dn.decrat .= d.decrat; dn.jraged .= d.jraged
    dn.probd .= d.probd; dn.dbhd .= d.dbhd; dn.rootd .= d.rootd
    # RDTRIP split: children copy from the (unscaled) parent, then the central record is
    # scaled in place — matching triple.f (two RDTRIP children, then RDTRIP(I,I,0.6)).
    @inbounds for i in 1:nlive
        u = nlive + 2i - 1; l = nlive + 2i
        rd_trip_rec!(dn, u, i, 0.25f0, istep)
        rd_trip_rec!(dn, l, i, 0.15f0, istep)
        rd_trip_rec!(dn, i, i, 0.60f0, istep)       # rdtrip.f WEIGHT=0.6, ITFN=I (in place)
    end
    # triple.f:68 WK1(ITFN)=WK1(I): both children carry the parent's WK1 unweighted.
    if length(rd.wk1) >= nlive
        w1 = zeros(Float32, newn)
        @inbounds for i in 1:nlive
            w1[i] = rd.wk1[i]; w1[nlive + 2i - 1] = rd.wk1[i]; w1[nlive + 2i] = rd.wk1[i]
        end
        rd.wk1 = w1
    end
    rd.driver = dn
    return
end

# rd/rdtrip.f record body. Scale the parent's infection state by WEIGHT into record
# `itfn` (PROBI/PROBIT/PROBIU/FPROB/FFPROB/WK22/RRKILL/RDKILL/OAKL); copy PROPI, ROOTL
# and RROOTT unchanged. `itfn==i` scales the parent in place (the 0.60 central split).
@inline function rd_trip_rec!(d::RDDriver, itfn::Int, i::Int, w::Float32, istep::Int)
    d.fprob[itfn]    = d.fprob[i]    * w
    d.ffprob[itfn,1] = d.ffprob[i,1] * w
    d.ffprob[itfn,2] = d.ffprob[i,2] * w
    d.rroott[itfn]   = d.rroott[i]                  # copy (no weight)
    d.wk22[itfn]     = d.wk22[i]     * w
    d.rootl[itfn]    = d.rootl[i]                   # copy
    d.rrkill[itfn]   = d.rrkill[i]   * w
    d.rdkill[itfn]   = d.rdkill[i]   * w
    d.probit[itfn]   = d.probit[i]   * w
    d.probiu[itfn]   = d.probiu[i]   * w
    @inbounds for ityp in 1:3
        d.oakl[ityp,itfn] = d.oakl[ityp,i] * w
    end
    @inbounds for jinf in 1:istep
        d.probi[itfn,jinf,1] = d.probi[i,jinf,1] * w
        d.propi[itfn,jinf,1] = d.propi[i,jinf,1]    # copy (no weight)
        d.probi[itfn,jinf,2] = d.probi[i,jinf,2] * w
        d.propi[itfn,jinf,2] = d.propi[i,jinf,2]
    end
    return
end
