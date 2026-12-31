# =============================================================================
# wwpb_ppe_drv.jl — the WWPB per-year BMDRV routines that consume the BMPPIN (PPE master
# keyfile) options: the GP-scheduled stressors of wwpb/bmdrv.f DO 40 (BMCWIN QWINDTH, BMLITE
# LIGHTN, BMOBB OTHERBB, BMDFOL QDEFOL, BMQMRT QMORT).
#
# Each routine is a transcription of its wwpb/src/<name>.f (cited by line), validated by state
# injection against the live FVSppbmp oracle: test/fixtures/wwpb_ppin/build_sdmp.sh brackets every
# BMDRV call with a BMCOM dump (bmsdmp.f); test/unit/test_wwpb_ppe_drv.jl loads each PRE state, runs
# the jl routine (carrying the routines' own SAVEd state, the GP lists and the BMRANN stream exactly as
# the Fortran does) and requires the PST state bit-for-bit.
#
# Fortran SAVE semantics that matter (all routines are compiled -fno-automatic / SAVE):
#   * ICNT counts calls; `IF (ICNT .GE. BMEND) ICNT = 0` with BMEND = the number of stocked stands, so
#     the GP fetch (GPGET2 at IYR) happens on the first stocked stand of each year only, and the
#     parameters then persist for every later stand and year until the window IYR2 passes.
#   * a window that runs past the master cycle is re-filed by GPADD for MIY(MICYC) (the next master
#     cycle's first year) with the remaining duration.
#   * BMCWIN's WINDW(NSCL,2) is only (re)written for the classes that qualify this call, but read for
#     every class with TREE>0 — a stale value from an earlier call is used (faithful).
#   * BMQMRT resets TSURV=1 before every GPGET2, so the kill only happens in the year the list is
#     fetched (NYR/NYEAR spread never progresses past year 1 of the window) — faithful.
# =============================================================================

const WWPB_V2T = 0.01f0     # BMPRM.F77 PARAMETER (V2T=0.01)

"""
    WwpbPpeCtx

Run-time context of the WWPB landscape driver in a PPE run: the BMPPIN state `p`, the master-cycle
calendar (MICYC, MIY), BMEND (stocked-stand count), per-stand areas (SPLAAR) and NYR, plus each
routine's SAVEd locals.
"""
mutable struct WwpbPpeCtx
    p::WwpbPpe
    micyc::Int
    miy::Vector{Int}                 # MIY(1:MNCYC+1) — MIY(MICYC) is the end (exclusive) of this master cycle
    bmend::Int
    sarea::Vector{Float32}           # SPLAAR(ISTD) — stand area (acres)
    nyr::Vector{Int32}               # NYR(MXSTND) — BMQMRT years into the outbreak
    # BMCWIN SAVE
    cw_icnt::Int; cw_iyr1::Int; cw_iyr2::Int; cw_prms::Vector{Float32}
    cw_mwinht::Float32; cw_thresh::Float32; cw_crash::Float32
    cw_windw::Matrix{Float32}
    # BMLITE SAVE
    li_icnt::Int; li_iyr1::Int; li_iyr2::Int; li_prms::Vector{Float32}
    # BMOBB SAVE
    ob_icnt::Int; ob_iyr1::Int; ob_iyr2::Int; ob_prms::Vector{Float32}
    ob_minsiz::Int; ob_thresh::Float32; ob_attkrt::Float32; ob_grfmax::Float32
    # BMDFOL SAVE
    df_icnt::Int; df_iyr1::Int; df_iyr2::Int; df_prms::Vector{Float32}
    df_pattck::Float32; df_minsiz::Int; df_maxsiz::Int
    # BMQMRT SAVE
    qm_icnt::Int; qm_iyr1::Int; qm_iyr2::Int; qm_prms::Vector{Float32}
    qm_ityp::Int; qm_minsiz::Int; qm_maxsiz::Int; qm_tsurv::Float32; qm_nyear::Int
    # landscape level (bmdrv.f:70-85)
    stock::Vector{Bool}              # STOCK(ISTD)
    dryon::Bool; sdd::Float32        # DRYON, SDD (BMCOM; SDD also feeds BMATCT)
    avhigh::Float32; sdhigh::Float32; avsdi::Float32; sdsdi::Float32; avwet::Float32; sdwet::Float32
    # BMDRGT SAVE
    dr_prms::Vector{Float32}; dr_preset::Int
    dr_kdbh::Float32; dr_khigh::Float32; dr_ksdi::Float32; dr_kwet::Float32
    # BMPSTC SAVE
    ps_prms::Vector{Float32}; ps_pspray::Float32
    # BMPHER/BMAPH (locals; -fno-automatic keeps PRMS between calls)
    ph_prms::Vector{Float32}
    # the existing per-stand kernels (bmcgrf!/bmcbkp!/bmcnum!/bmistd!/bmmort!) read a WwpbState + coeffs:
    # `w` mirrors PBSPEC/UPSIZ/ISCMIN and carries BMS0 across the kernel call (see _wwpb_w!)
    w::WwpbState
    coeffs::Any
    oldgrf::Vector{Float32}          # bmdrv.f local OLDGRF(NSCL)
    # BMCBKP SAVE + the bad-year BMCOM members it sets (BKPKILL, GP 317)
    bk_icnt::Int; bk_iyr1::Int; bk_iyr2::Int; bk_prms::Vector{Float32}
    bk_reprd::Float32; bk_reprdi::Float32
    lbad::Bool; badrep::Vector{Float32}
    # BMATCT: the landscape spatial state (WwpbLandscape) + its OW GP fetch PRMS
    xloc::Vector{Float32}; yloc::Vector{Float32}
    ls::Any
    at_prms::Vector{Float32}
    # BMSETP: PPE stand ids (STDIDS, 26-char) and the AREALOCS ids (SPLAEX), BMSDIX
    stdids::Vector{String}; locids::Vector{String}; bmsdix::Vector{Int}
    se_prms::Vector{Float32}
    # sanitation/salvage/slash (BMCOM MINSCS/MAXSCS/LOKS/LOKS1 + the routines' SAVEd PRMS)
    minscs::Int; maxscs::Int; loks::Bool; loks1::Bool
    sa_prms::Vector{Float32}; sa_minsc::Int; sa_maxsc::Int; sa_rvmax::Float32; sa_thrvol::Float32
    sa_effc::Float32; sa_tarvr::Float32
    sv_prms::Vector{Float32}; sv_minsc::Int; sv_maxsc::Int; sv_maxage::Int; sv_thrvol::Float32; sv_effc::Float32
    sm_prms::Vector{Float32}; sm_pslrem::Vector{Float32}
    # QFIRE: bmfire.f SAVE (ICNT/IYR1/IYR2/FMOIS/FDONE/PRMS and the never-reset SMALL/LARGE sums),
    # COMMON /BMFCOM/ (fuel model + moisture), bmfint.f/bmfmrt.f statics (-fno-automatic locals that are
    # read before being set on some paths: PHIS, MDCSA, PMORT, CSLP, ILS, IHS)
    fi_icnt::Int; fi_iyr1::Int; fi_iyr2::Int; fi_fmois::Int; fi_fdone::Bool; fi_prms::Vector{Float32}
    fi_small::Float32; fi_large::Float32
    fc_mois::Matrix{Float32}; fc_mps::Matrix{Int32}; fc_fwg::Matrix{Float32}; fc_mext::Vector{Float32}
    fc_depth::Float32; fc_atemp::Int32; fc_fwind::Float32; fc_flag::Vector{Int32}; fc_nd::Int; fc_nl::Int
    fn_phis::Float32; fn_mdcsa::Vector{Float32}
    fm_pmort::Matrix{Float32}; fm_cslp::Float32; fm_ils::Int32; fm_ihs::Int32
    # BMOUT (/BMPCOM/): STKACR (bmsetp), the landscape-year accumulators (JCNT, WTD_*/w_*, LS_*), the
    # per-stand master-cycle accumulators CB_*/CT_*/CY* (16 × stand), header flags, the .bml/.bmc files
    stkacr::Float32; tacres::Float32
    bo_jcnt::Int; bo_w::Vector{Float32}; bo_ls::Vector{Float32}; bo_cb::Matrix{Float32}
    lprhdbml::Bool; lprhdbmc::Bool; bml::IOBuffer; bmc::IOBuffer
    # bmsetp.f IBMMRT (BMCOM: years of dispersal this master cycle) and bmkill.f's SAVEd DMX
    ibmmrt::Int; kl_dmx::Float32
    # bmkill.f's local BTKL(MAXTRE) (the SVMORT(2,…) argument), static under -fno-automatic and NEVER zeroed: the
    # reset loop `DO I = 1, MAXTREE` (bmkill.f:88) bounds on an undeclared implicit-INTEGER MAXTREE (typo for MAXTRE)
    # = 0 (MEASURED FVSppbmp_sdmp 'X' dump: MAXTREE 0), so a record keeps the value the last call left at its index.
    btkl::Vector{Float32}
    # PPSPLA (ppbase sp*.f): the AREALOCS records (id, x, y, area; -99999 = blank field) and LAORD. BMSETP's
    # SPLAEX(BMSTDS, BMSTND) (bmsetp.f:248) rebuilds LAORD by BM-list position, zeroed up to MXSTND (spextr.f), and
    # LDAREA never runs again (ldarea.f: LAREAS), so every later SPLAAR/SPLALO/SPLADS(k) reads the record of BMSTDS(k):
    # `sarea`/`xloc`/`yloc` are then the MXSTND-long SPLAAR/SPLALO results and `locok[k]` SPLALO/SPLADS's IRC = 0
    # (`k ≤ NLAS`, a record, X ≠ -99999). `locs === nothing` keeps the caller-supplied tables (routine replays).
    locs::Any; locok::Vector{Bool}
    # IBEG, IEND, ISTP of the stand tables that BMIN asks for (bmsdit.f: MAINOUT, TREEOUT, BKPOUT, VOLOUT), by table and list place, the
    # tables themselves (.bmm, .bmt, .bmb, .bmv) and whether their heading is written
    bo_req::Dict{Tuple{Int,Int},NTuple{3,Int}}; bo_tab::Vector{IOBuffer}; bo_hd::Vector{Bool}
    db::Any                          # (table 1-4, stand, year, values) -> only the table is wanted; nothing = no DATABASE
    cancelled::Bool                  # this cycle's DISPERSE was called off (BMSETP, bmsetp.f:328)
    tr::Any                          # DEBUG of the BMPPIN block (LBMDEB): (format, values...) -> the PPE report; nothing = off
    tr_ph::Int; tr_sa::Int; tr_n::NTuple{3,Int}      # local ISTD of BMPHER and of BMSANI; BMSTKD, JSTK2NS, BMSTD0 (bmsetp.f)
end
_bmt(c::WwpbPpeCtx, f::String, x...) = (c.tr === nothing || c.tr(f, x...); nothing)

function WwpbPpeCtx(p::WwpbPpe; miy::AbstractVector{<:Integer}, sarea::AbstractVector{<:Real},
                    micyc::Integer = 2, bmend::Integer = length(sarea),
                    xloc::AbstractVector{<:Real} = zeros(Float32, length(sarea)),
                    yloc::AbstractVector{<:Real} = zeros(Float32, length(sarea)),
                    stdids::AbstractVector{<:AbstractString} = String[],
                    locids::AbstractVector{<:AbstractString} = String[], locs = nothing)
    z = () -> zeros(Float32, 7)
    WwpbPpeCtx(p, Int(micyc), Int.(miy), Int(bmend), Float32.(sarea), zeros(Int32, WWPB_MXSTND),
               0, 0, 0, zeros(Float32, 4), 0f0, 0f0, 0f0, zeros(Float32, WWPB_NSCL, 2),
               0, 0, 0, z(),
               0, 0, 0, z(), 0, 0f0, 0f0, 0f0,
               0, 0, 0, zeros(Float32, 4), 0f0, 0, 0,
               0, 0, 0, zeros(Float32, 6), 0, 0, 0, 0f0, 0,
               fill(true, length(sarea)), false, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0,
               zeros(Float32, 7), 0, 0f0, 0f0, 0f0, 0f0,
               zeros(Float32, 1), 0f0,
               zeros(Float32, 7),
               wwpb_defaults!(nothing), nothing, zeros(Float32, WWPB_NSCL),
               0, 0, 0, zeros(Float32, 7), 0f0, 0f0, false, zeros(Float32, 3),
               Float32.(xloc), Float32.(yloc), nothing, zeros(Float32, 7),
               [rpad(x, 26) for x in stdids], [rpad(x, 26) for x in locids], Int[], zeros(Float32, 7),
               0, 0, false, false,
               zeros(Float32, 7), 0, 0, 0f0, 0f0, 0f0, 0f0,
               zeros(Float32, 7), 0, 0, 0, 0f0, 0f0,
               zeros(Float32, 7), zeros(Float32, 2),
               0, 0, 0, 0, false, zeros(Float32, 7), 0f0, 0f0,
               zeros(Float32, 2, 3), zeros(Int32, 2, 3), zeros(Float32, 2, 7), zeros(Float32, 3),
               0f0, Int32(0), 0f0, zeros(Int32, 3), 0, 0,
               0f0, zeros(Float32, 2),
               zeros(Float32, WWPB_NSCL, 2), 0f0, Int32(0), Int32(0),
               0f0, 0f0, 0, zeros(Float32, 20), zeros(Float32, 18), zeros(Float32, 16, WWPB_MXSTND),
               false, false, IOBuffer(), IOBuffer(),
               0, 0f0, zeros(Float32, MAXTRE),
               locs, fill(true, length(sarea)),
               Dict{Tuple{Int,Int},NTuple{3,Int}}(), [IOBuffer() for _ in 1:4], fill(false, 4), nothing, false, nothing, 0, 0, (0, 0, 0))
end

# SPLAEX (bmsetp.f:248 → spextr.f) over the BM list `ids` = BMSTDS(1:BMSTND): LAORD(k) = the LAST AREALOCS record
# whose 26-character id equals ids[k] (DO 60 over the records), 0 past BMSTND. Fills the SPLAAR (area, 0 when no
# record or a blank area) and SPLALO (x, y, 0 when k > NLAS, no record or a blank X) tables up to MXSTND. Returns
# SPEXTR's IRC (1 when some id has no record) and whether every found record has an area (SPLAAR IRC = 0).
function _wwpb_splaex!(c::WwpbPpeCtx, ids::AbstractVector{<:AbstractString})
    locs = c.locs
    nlas = length(locs)
    m = WWPB_MXSTND
    resize!(c.sarea, m); resize!(c.xloc, m); resize!(c.yloc, m); resize!(c.locok, m)
    fill!(c.sarea, 0f0); fill!(c.xloc, 0f0); fill!(c.yloc, 0f0); fill!(c.locok, false)
    irc = 0; aok = true
    for k in eachindex(ids)
        id = rpad(ids[k], 26)
        r = 0
        for j in 1:nlas
            rpad(locs[j].id, 26) == id && (r = j)
        end
        if r == 0
            irc = 1
            continue
        end
        l = locs[r]
        l.area != -99999.0f0 ? (c.sarea[k] = l.area) : (aok = false)
        if k <= nlas && l.x != -99999.0f0
            c.xloc[k] = l.x; c.yloc[k] = l.y; c.locok[k] = true
        end
    end
    return irc, aok
end

# BMSTND (the DO 10/20/40/45 and landscape-routine bound) and STOCK(k) — a BMCOM LOGICAL(MXSTND) that bmsetp.f:174
# sets only for 1..BMSTND, so a GP stand-list entry past it reads .FALSE.
@inline _bm_nstd(c::WwpbPpeCtx, stands) = min(Int(c.p.bmstnd), length(stands))
@inline _stk(c::WwpbPpeCtx, k::Integer) = 1 <= k <= length(c.stock) && c.stock[k]

# Refresh the WwpbState mirror from the BMPPIN state and hand it the BMRANN stream; `_wwpb_w_back!`
# returns the stream after a kernel call. coeffs = the BMINIT tables of `p`.
function _wwpb_w!(c::WwpbPpeCtx)
    p = c.p; w = c.w
    w.pbspec = p.pbspec
    w.upsiz = Float32.(p.upsiz); w.iscmin = copy(p.iscmin)
    w.rng_s0 = p.rng_s0; w.rng_ss = p.rng_ss
    c.coeffs = (msba = p.msba, upba = p.upba, inc = p.inc, wpba = p.wpba, l2d = Int.(p.l2d))
    return w
end
_wwpb_w_back!(c::WwpbPpeCtx) = (c.p.rng_s0 = c.w.rng_s0; c)

# bmdrv.f DO 40 / DO 45 kernels on the PPE state (the one implementation each, in wwpb_landscape.jl)
bmmortf_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer) = (_bmt_be(c, () -> bmmort!(st, false), "MORT", iyr, istd); st)
bmmorts_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer) = (_bmt_be(c, () -> bmmort!(st, true), "MORT", iyr, istd); st)
_bmt_be(c, f, nm, iyr, istd) = (_bmt(c, "(' Begin BM" * nm * ": Year= ',I5, 'Stand= ', I6)", iyr, istd); f(); _bmt(c, "(' End BM" * nm * ": Year= ',I5, 'Stand= ', I6)", iyr, istd))
function bmcgrf_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    _bmt(c, "(' Begin BMCGRF: Year= ',I4, 'ISTD= ', I8)", iyr, istd)
    w = _wwpb_w!(c); bmcgrf!(st, w, c.oldgrf; lcdens = c.p.lcdens); _wwpb_w_back!(c)
    _bmt(c, "(' End BMCGRF: Year = ',I4)", iyr); st
end
"""
    bmcbkp_ppe!(c, st, istd, iyr)

wwpb/bmcbkp.f on the PPE state: the SAVEd generation multipliers (bmcbkp.f:72-92; REPRDI keeps the
×SLINC of the previous call unless NIBGEN resets it), the BKPKILL bad-reproduction-year fetch (GP 317,
:94-136: first stocked stand of the year; LBAD stays on through IYR2; IBADBB=4 sets the main beetle
and Ips BADREP), then the brood kernel `bmcbkp!`.
"""
function bmcbkp_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p; w = _wwpb_w!(c)
    _bmt(c, "(' IN BMCBKP:  IYR=',I4, 'ISTD= ', I6)", iyr, istd)
    pbspec = Int(p.pbspec)
    nbgen = Int(p.nbgen); nibgen = Int(p.nibgen)
    nbgen == 1 && (c.bk_reprd = 1.0f0); nbgen == 2 && (c.bk_reprd = 1.5f0)
    nbgen == 3 && (c.bk_reprd = 2.0f0); nbgen > 3 && (c.bk_reprd = 2.5f0)
    (pbspec != 3 && !p.ipson) && (c.bk_reprdi = 0f0)
    nibgen == 1 && (c.bk_reprdi = 1.0f0); nibgen == 2 && (c.bk_reprdi = 1.5f0)
    nibgen == 3 && (c.bk_reprdi = 2.0f0); nibgen > 3 && (c.bk_reprdi = 2.5f0)
    if pbspec == 3
        c.bk_reprd != 0f0 && (c.bk_reprdi = c.bk_reprd)
        c.bk_reprd = 0f0
    end
    c.bk_icnt >= c.bmend && (c.bk_icnt = 0)
    c.bk_icnt += 1
    if c.bk_icnt == 1
        c.bk_iyr1 = iyr
        c.lbad = false
        if _wwpb_gpget2!(c.bk_prms, p.gp, 317, c.bk_iyr1, 7)
            c.lbad = true
            c.bk_iyr2 = c.bk_iyr1 + trunc(Int, c.bk_prms[1]) - 1
            p.ibadbb = Int32(trunc(Int, c.bk_prms[2]))
            if p.ibadbb == 4
                c.badrep[pbspec] = c.bk_prms[3]; c.badrep[3] = c.bk_prms[4]
            else
                c.badrep[p.ibadbb] = c.bk_prms[3]
            end
            _bmt(c, "(/' IN BMSETP: MICYC=', I5, 'IYR1=',I5,' BBTYPE=',I5)", c.micyc, c.bk_iyr1, p.ibadbb)          # sic
            c.bk_iyr2 = _wwpb_refile!(c, c.bk_prms, 4, c.bk_iyr2, 317; tr = _BM_NEXT("IN BMCBKP: \"BAD REPRODUCTION\" IS"))
        else
            iyr <= c.bk_iyr2 && (c.lbad = true)
        end
    end
    bmcbkp!(st, w, c.coeffs; ipson = p.ipson, ipsmin = Int(p.ipsmin), wpba = p.wpba, lfdbk = p.lfdbk,
            tfdbk = p.tfdbk, reprd_in = c.bk_reprd, reprdi_in = c.bk_reprdi,
            lbad = c.lbad, ibadbb = Int(p.ibadbb), badrep = c.badrep)
    c.bk_reprdi *= 5.0f0                                          # :288 REPRDI = REPRDI * SLINC (SAVEd)
    _bmt(c, "(' LEAVING BMCBKP:   IYR=',I4, 'ISTD= ', I6)", iyr, istd)
    _wwpb_w_back!(c); st
end

"""
    bmatct_ppe!(c, stands, iyr)

wwpb/bmatct.f on the PPE state: the Outside-World GP fetches (OWVALUES GP 310; OWIPSDV GP 311 when IPSON)
skipped when OUTOFF (:181-200), then the landscape dispersal kernel `bmatct_multi!` with the BMPPIN
ATTRACT/OW parameters, SDD/RVOD from the drought model and the bad-year LBAD/IBADBB/BADREP.
"""
function bmatct_ppe!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p; w = _wwpb_w!(c)
    _bmt(c, "(' Begin BMATCT: Year= ',I5)", iyr)
    n = _bm_nstd(c, stands)
    # BM arrays (NUMER/BKP/ATTC …, STOCK) at the list position CURR; the spatial data at SPLAAR/SPLALO/SPLADS
    # (BMSDIX(CURR)) — bmatct.f:241/277/409/422/572/604
    sp = [Int(c.bmsdix[i]) for i in 1:n]
    if c.ls === nothing
        c.ls = WwpbLandscape(c.xloc[sp], c.yloc[sp], c.sarea[sp], Bool[_stk(c, i) for i in 1:n];
                             cbkpo = p.cbkpo, cbaho = p.cbaho, cbaspo = p.cbaspo, cspo = p.cspo,
                             cbao = p.cbao, crvond = p.crvond)
        c.ls.acdone = p.acdone
    end
    ls = c.ls
    for i in 1:n
        ls.stock[i] = _stk(c, i)
        k = sp[i]; ls.xloc[i] = c.xloc[k]; ls.yloc[i] = c.yloc[k]; ls.area[i] = c.sarea[k]
        ls.locok[i] = k <= length(c.locok) && c.locok[k]
    end
    if !p.outoff
        if _wwpb_gpget2!(c.at_prms, p.gp, 310, iyr, 7)
            c.at_prms[1] >= 0f0 && (ls.cbkpo[1] = c.at_prms[1]); c.at_prms[2] >= 0f0 && (ls.cbaho[1] = c.at_prms[2])
            c.at_prms[3] >= 0f0 && (ls.cbaspo[1] = c.at_prms[3]); c.at_prms[4] >= 0f0 && (ls.cspo[1] = c.at_prms[4])
            c.at_prms[5] >= 0f0 && (ls.cbao = c.at_prms[5]); c.at_prms[6] >= 0f0 && (ls.crvond = c.at_prms[6])
        end
        if p.ipson && _wwpb_gpget2!(c.at_prms, p.gp, 311, iyr, 7)
            c.at_prms[1] >= 0f0 && (ls.cbkpo[2] = c.at_prms[1]); c.at_prms[2] >= 0f0 && (ls.cbaho[2] = c.at_prms[2])
            c.at_prms[3] >= 0f0 && (ls.cbaspo[2] = c.at_prms[3]); c.at_prms[4] >= 0f0 && (ls.cspo[2] = c.at_prms[4])
        end
    end
    for i in 1:n                                                   # ATTC/ATTBYK are BMCOM per stand
        ls.attc[:, i] .= stands[i].attc; ls.attbyk[:, i] .= stands[i].attbyk
    end
    t3(v) = (v[1], v[2], v[3])
    bmatct_multi!(ls, stands, w; usera = t3(p.usera), selfa = t3(p.selfa), userc = t3(p.userc),
                  urmax = t3(p.urmax), outoff = p.outoff, ufloat = p.ufloat, sdd = c.sdd, rvod = p.rvod,
                  stocko = p.stocko, lbad = c.lbad, ibadbb = Int(p.ibadbb), badrep = t3(c.badrep),
                  ipson = p.ipson, msba = p.msba)
    for i in 1:n
        stands[i].attc .= ls.attc[:, i]; stands[i].attbyk .= ls.attbyk[:, i]
    end
    p.acdone = ls.acdone
    _wwpb_w_back!(c)
    _bmt(c, "(' End BMATCT: Year= ',I5)", iyr)
    return stands
end
function bmcnum_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p; w = _wwpb_w!(c); f = "(' Begin BMCNUM: Year= ',I5, 'Stand= ', I6)"
    _bmt(c, f, iyr, istd)
    bmcnum!(st, w, c.coeffs; ipson = p.ipson, usera = (p.usera[1], p.usera[2], p.usera[3]), tr = c.tr === nothing ? nothing : (isiz, ipass) -> begin      # bmcspt.f
        _bmt(c, "(' Begin BMCSPT: Year= ',I5, 'Stand= ', I6,'Size class= ', I3, 'Pass= ', I2)", iyr, istd, isiz, ipass)
        _bmt(c, "(' End BMCSPT: Year= ',I5, 'Stand= ', I6)", iyr, istd)
    end)
    _bmt(c, f, iyr, istd)                                          # sic, 'Begin' (bmcnum.f:174)
    _wwpb_w_back!(c); st
end
function bmistd_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    w = _wwpb_w!(c)
    _bmt_be(c, () -> bmistd!(st, w, c.coeffs; sarea = c.sarea[istd], tr = c.tr === nothing ? nothing : a -> begin                                       # bmcbet.f
        _bmt(c, "(' Begin BMCBET:')"); _bmt(c, "('End BMCBET: A= ', F4.1, 'B= ', F4.1)", a, 2f0)
    end), "ISTD", iyr, istd)
    _wwpb_w_back!(c); st
end

# BMRANN on the PPE stream (COMMON /BMRNCM/ BMS0) — same generator as wwpb_rand!.
@inline function _wwpb_ppe_rand!(p::WwpbPpe)::Float32
    s1 = rem(16807.0 * p.rng_s0, 2147483647.0)
    p.rng_s0 = s1
    return Float32(s1 / 2147483648.0)
end

# `CALL GPGET2 (IACTK, IYR1, MAXPRM, NPRMS, PRMS, 1, I, DUM, LOK)` — fills the first min(NGPARM,MAXPRM)
# entries of `prms` (the rest keep their SAVEd values) and returns LOK.
function _wwpb_gpget2!(prms::Vector{Float32}, gp::WwpbGP, actk::Integer, iyr::Integer, maxprm::Integer)
    r = gp_get2!(gp, actk, iyr)
    r === nothing && return false
    n = min(length(r.prms), maxprm, length(prms))
    @inbounds for j in 1:n
        prms[j] = r.prms[j]
    end
    return true
end

# The common re-file step: `IF (IYR2.GE.MIY(MICYC)) THEN PRMS(1)=IYR2-MIY(MICYC)+1; CALL GPADD(KODE,
# MIY(MICYC),IACTK,NPRMS,PRMS,1,DUM); IYR2=MIY(MICYC)-1`. GPADD with one (dummy, DUM(1) unset = 0) stand.
function _wwpb_refile!(c::WwpbPpeCtx, prms::Vector{Float32}, nprms::Int, iyr2::Int, actk::Integer; tr::String = "")
    miyc = c.miy[c.micyc]
    if iyr2 >= miyc
        prms[1] = Float32(iyr2 - miyc + 1)
        gp_add!(c.p.gp, miyc, actk, prms[1:nprms], Int32[0])
        iyr2 = miyc - 1
        isempty(tr) || _bmt(c, tr, prms[1], iyr2)
    end
    return iyr2
end
_BM_NEXT(a; e = "DURATION WILL BE =',F5.0,'  NEW IYR2=") = "(/' " * a * " SCHEDULED FOR THE NEXT MASTER CYCLE. " * e * "',I5)"

# PCTILE (base/pctile.f) on Float32 arrays indexed by `idx`.
function _wwpb_pctile!(pct::Vector{Float32}, idx::Vector{Int}, ch::Vector{Float32}, n::Int)
    if n == 0
        pct[1] = 0f0; return 0f0
    end
    pct[1] = 100f0
    tot = ch[1]
    n <= 1 && return tot
    indn = idx[n]; pct[indn] = ch[indn]
    for i in 1:n-1
        j = n - i
        pct[idx[j]] = pct[idx[j+1]] + ch[idx[j]]
    end
    i1 = idx[1]; tot = pct[i1]; pct[i1] = tot / 100f0
    tot <= 0f0 && return tot
    p1 = pct[i1]
    for i in 2:n
        pct[idx[i]] = pct[idx[i]] / p1
    end
    pct[i1] = 100f0
    return tot
end

"""
    bmcwin!(c, st, istd, iyr)

wwpb/bmcwin.f — "quick" windthrow (QWINDTH, GP 305): the dominant stems (height percentile ≥ WDOM,
height ≥ MWINHT) blow down in proportion to WSUSC and crown, when CRASH × stems ≥ THRESH.
"""
function bmcwin!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    _bmt(c, "(' Begin BMCWIN: Year = ',I5, 'Stand = ', I6)", iyr, istd)
    wsusc11 = 0.028f0; wsusc21 = 0.111f0                    # bmcwin.f:95-96
    wdom = (80f0, 85f0)                                    # :97-98
    c.cw_icnt >= c.bmend && (c.cw_icnt = 0)                # :103
    c.cw_icnt += 1
    if c.cw_icnt == 1
        c.cw_iyr1 = iyr
        if _wwpb_gpget2!(c.cw_prms, p.gp, 305, c.cw_iyr1, 7)   # :108 (NPRMS 4, MAXPRM 7 into PRMS(4))
            c.cw_iyr2 = c.cw_iyr1 + trunc(Int, c.cw_prms[1]) - 1
            c.cw_mwinht = trunc(c.cw_prms[2]);                   # MWINHT is not declared in bmcwin.f: INTEGER
             c.cw_thresh = c.cw_prms[3]; c.cw_crash = c.cw_prms[4]
            _bmt(c, "(/' BMCWIN: MICYC=', I5,' IYR1=',I5,' IYR2=',I5,' CRASH=',F7.4,' THRESH=',F7.4)", c.micyc, c.cw_iyr1, c.cw_iyr2, c.cw_prms[4], c.cw_prms[3])
            c.cw_iyr2 = _wwpb_refile!(c, c.cw_prms, 4, c.cw_iyr2, 305; tr = _BM_NEXT("IN BMCWIN:  WINDTHROW HAS BEEN"; e = "DURATION WILL BE ',F5.0,' NEW IYR2="))
        end
        iyr > c.cw_iyr2 && (c.cw_crash = 0f0)              # :129
    end
    (iyr > c.cw_iyr2 || c.cw_crash <= 0f0) && return st   # :132
    s = wsusc11 + wsusc21                                  # :139
    wsusc = (wsusc11 / s, wsusc21 / s)
    temp = Vector{Float32}(undef, 2 * WWPB_NSCL); ipnt = collect(1:2 * WWPB_NSCL)
    ij = 0
    for ityp in 1:2, isiz in 1:WWPB_NSCL
        ij += 1; temp[ij] = st.hts[isiz, ityp]
    end
    iend = 2 * WWPB_NSCL - 1                               # :157 bubble sort (descending, strict <)
    for _ in 1:iend, i in 1:iend
        if temp[ipnt[i]] < temp[ipnt[i+1]]
            ipnt[i], ipnt[i+1] = ipnt[i+1], ipnt[i]
        end
    end
    tpct = zeros(Float32, 2 * WWPB_NSCL)
    _wwpb_pctile!(tpct, ipnt, temp, 2 * WWPB_NSCL)         # :170
    windsp = zeros(Float32, 2); stems = zeros(Float32, 2); rocr = zeros(Float32, 2)
    ij = 0
    for ityp in 1:2, isiz in 1:WWPB_NSCL                   # :175-193
        ij += 1
        if tpct[ij] >= wdom[ityp] && st.hts[isiz, ityp] >= c.cw_mwinht
            if st.tree[isiz, ityp] > 0f0
                stems[ityp] += st.tree[isiz, ityp]
                c.cw_windw[isiz, ityp] = (st.crs[isiz, ityp] / 100f0) * st.tree[isiz, ityp]
                rocr[ityp] += c.cw_windw[isiz, ityp]
            end
        end
    end
    tstems = 0f0; tbprob = 0f0
    for ityp in 1:2                                        # :199-203
        tstems += stems[ityp]
        windsp[ityp] = stems[ityp] * wsusc[ityp]
        tbprob += windsp[ityp]
    end
    windn = tstems * c.cw_crash                            # :208
    windn > tstems && (windn = tstems)
    if windn >= c.cw_thresh                                # :215
        for ityp in 1:2
            windsp[ityp] = windn * (windsp[ityp] / tbprob)
        end
        for isiz in 1:WWPB_NSCL, ityp in 1:2               # :225-251
            if st.tree[isiz, ityp] > 0f0 && rocr[ityp] > 0f0
                tt = windsp[ityp] * c.cw_windw[isiz, ityp] / rocr[ityp]
                tt > st.tree[isiz, ityp] * 0.95f0 && (tt = st.tree[isiz, ityp] * 0.95f0)
                j = Int(p.l2d[isiz])
                (ityp == 1 && j > 0) && (st.dwphos[2, j] += tt)
                st.oakill[isiz, ityp] = st.oakill[isiz, ityp] + tt / st.tree[isiz, ityp]
                tt = tt * st.tvol[isiz, ityp] * WWPB_V2T
                if j >= 1
                    st.ddwp[2, 1] += tt
                else
                    st.ddwp[1, 1] += tt
                end
            end
        end
    end
    _bmt(c, "(' End BMCWIN: Year = ',I5)", iyr)
    return st
end

"""
    bmlite!(c, st, istd, iyr)

wwpb/bmlite.f — lightning (LIGHTN, GP 306; default DENS=.002 strikes/acre/year from BMINIT): the
stand gets INT(DENS·SAREA) strikes plus one with probability of the remainder, each striking a
size class chosen in proportion to its host height (STRIKE += 1/SAREA/TREE).
"""
function bmlite!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p; done() = (_bmt(c, "(' End BMLITE: Year = ',I5,' Stand = ',I6)", iyr, istd); st)
    totht = 0f0
    _bmt(c, "(' Begin BMLITE: Year = ',I5,' Stand = ',I6)", iyr, istd)
    fill!(st.strike, 0f0)                                  # bmlite.f:61-63
    c.li_icnt >= c.bmend && (c.li_icnt = 0)                # :67
    c.li_icnt += 1
    if c.li_icnt == 1
        c.li_iyr1 = iyr
        if _wwpb_gpget2!(c.li_prms, p.gp, 306, c.li_iyr1, 7)   # :72 (MAXPRM=7)
            p.dens = c.li_prms[2]
            _bmt(c, "(/' BMLITE: MICYC=', I5, 'IYR1=',I5,'" * " "^18 * "      IYR2=',I5, 'Strikes/acre=', F7.4)", c.micyc, c.li_iyr1, c.li_iyr2, p.dens)
            c.li_iyr2 = c.li_iyr1 + trunc(Int, c.li_prms[1]) - 1
            c.li_iyr2 = _wwpb_refile!(c, c.li_prms, 2, c.li_iyr2, 306; tr = _BM_NEXT("IN BMLITE:  Lightning has been"; e = "DURATION WILL BE =',F5.0,'  NEW ILTYR2="))
        end
    end
    p.dens <= 0f0 && return st                             # :97
    x = _wwpb_ppe_rand!(p)                                 # :103
    sarea = c.sarea[istd]
    totstr = p.dens * sarea
    numstr = trunc(Int, totstr)
    remain = totstr - Float32(numstr)
    x <= remain && (numstr += 1)
    numstr == 0 && return done()
    for isiz in 1:WWPB_NSCL
        totht += st.hts[isiz, 1]
    end
    totht <= 1f-3 && return done()
    for i in 1:numstr                                      # :127-145
        x = _wwpb_ppe_rand!(p)
        (i == numstr && remain > 0f0) && (x = x / remain)
        pstrik = 0f0
        for isiz in 1:WWPB_NSCL
            pstrik += st.hts[isiz, 1] / totht
            if x <= pstrik && st.tree[isiz, 1] > 1f-6
                propn = (1f0 / sarea) / st.tree[isiz, 1]
                propn > 1f0 && (propn = 1f0)
                if st.strike[isiz] < 1f0
                    st.strike[isiz] += propn
                    break
                end
            end
        end
    end
    return done()
end

"""
    bmobb!(c, st, istd, iyr)

wwpb/bmobb.f — other bark beetles (OTHERBB, GP 323): when the host TPA of classes ≥ MINSIZ with
GRF ≤ GRFMAX reaches THRESH, those classes get OTHATT += ATTKRT (capped at 1).
"""
function bmobb!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p; done() = (_bmt(c, "(' End BMOBB :  Year=',I5, ' Stand= ',I6)", iyr, istd); st)
    clsumi = 0f0
    _bmt(c, "(' Begin BMOBB:  Year=',I5, ' Stand= ',I6)", iyr, istd)
    fill!(st.othatt, 0f0)                                  # bmobb.f:58-60
    c.ob_icnt >= c.bmend && (c.ob_icnt = 0)
    c.ob_icnt += 1
    if c.ob_icnt == 1
        c.ob_iyr1 = iyr
        if _wwpb_gpget2!(c.ob_prms, p.gp, 323, c.ob_iyr1, 7)   # :70
            c.ob_iyr2 = c.ob_iyr1 + trunc(Int, c.ob_prms[1]) - 1
            c.ob_minsiz = trunc(Int, c.ob_prms[2]); c.ob_thresh = c.ob_prms[3]
            c.ob_attkrt = c.ob_prms[4]; c.ob_grfmax = c.ob_prms[5]
            _bmt(c, "(/' IN BMOBB: IYR1=',I5,' MINSIZ=',I5,' THRESHOLD=',F7.4,' ATTACK RATE= ',F6.4,' MAX RV=',F4.2)", c.ob_iyr1, c.ob_minsiz, c.ob_thresh, c.ob_attkrt, c.ob_grfmax)
            c.ob_iyr2 = _wwpb_refile!(c, c.ob_prms, 5, c.ob_iyr2, 323; tr = _BM_NEXT("IN BMOBB: OTHER BARK BEETLES ARE"))
        else
            iyr > c.ob_iyr2 && (c.ob_attkrt = 0f0)          # :95
        end
    end
    c.ob_attkrt <= 0f0 && return st                       # :99
    st.bah[WWPB_NSCL+1] <= 0f0 && return done()
    for isiz in c.ob_minsiz:WWPB_NSCL
        st.grf[isiz] > c.ob_grfmax && continue
        clsumi += st.tree[isiz, 1]
    end
    clsumi < c.ob_thresh && return done()
    for isiz in c.ob_minsiz:WWPB_NSCL
        st.grf[isiz] > c.ob_grfmax && continue
        st.othatt[isiz] += c.ob_attkrt
        st.othatt[isiz] = min(st.othatt[isiz], 1f0)
    end
    return done()
end

"""
    bmdfol!(c, st, istd, iyr)

wwpb/bmdfol.f — defoliator rating (QDEFOL, GP 314): RVDFOL = 1 everywhere, 1−PATTCK in
MINSIZ:MAXSIZ while the window is open.
"""
function bmdfol!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    _bmt(c, "(' Begin BMDFOL: Year= ',I5, 'Stand= ', I6)", iyr, istd)
    c.df_icnt >= c.bmend && (c.df_icnt = 0)
    c.df_icnt += 1
    if c.df_icnt == 1
        c.df_iyr1 = iyr
        if _wwpb_gpget2!(c.df_prms, p.gp, 314, c.df_iyr1, 7)   # bmdfol.f:62
            c.df_iyr2 = c.df_iyr1 + trunc(Int, c.df_prms[1]) - 1
            c.df_pattck = c.df_prms[2]
            c.df_minsiz = trunc(Int, c.df_prms[3]); c.df_maxsiz = trunc(Int, c.df_prms[4])
            _bmt(c, "(/' IN BMDFOL: IYR1=',I5,' PATTCK=',F5.3,' MINSIZE=',I4,' MAXSIZE=',I4)", c.df_iyr1, c.df_pattck, c.df_minsiz, c.df_maxsiz)
            c.df_iyr2 = _wwpb_refile!(c, c.df_prms, 4, c.df_iyr2, 314; tr = _BM_NEXT("IN BMDFOL: DEFOLIATORS ARE"))
        else
            iyr > c.df_iyr2 && (c.df_pattck = 0f0)
        end
    end
    fill!(st.rvdfol, 1f0)                                  # :95-97
    c.df_pattck <= 0f0 && return st
    for isiz in c.df_minsiz:c.df_maxsiz
        st.rvdfol[isiz] = 1f0 - c.df_pattck
    end
    _bmt(c, "(' End BMDFOL: Year= ',I5, 'Stand= ', I6)", iyr, istd)
    return st
end

"""
    bmqmrt!(c, st, istd, iyr)

wwpb/bmqmrt.f — "quick" mortality (QMORT, GP 307): type-ITYP trees of MINSIZ:MAXSIZ die at
YMORT = 1 − R^NYR, R = TSURV^(1/ΣNYEAR); the killed host volume goes to SDWP/DWPHOS.
"""
function bmqmrt!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    _bmt(c, "(' Begin BMDFOL: Year= ',I5, 'Stand= ', I6)", iyr, istd)      # sic (bmqmrt.f:58)
    c.qm_icnt >= c.bmend && (c.qm_icnt = 0)
    c.qm_icnt += 1
    if c.qm_icnt == 1
        c.qm_iyr1 = iyr
        c.qm_tsurv = 1f0                                   # bmqmrt.f:68
        if _wwpb_gpget2!(c.qm_prms, p.gp, 307, c.qm_iyr1, 7)
            c.qm_iyr2 = c.qm_iyr1 + trunc(Int, c.qm_prms[1]) - 1
            c.qm_ityp = trunc(Int, c.qm_prms[2])
            c.qm_minsiz = trunc(Int, c.qm_prms[3]); c.qm_maxsiz = trunc(Int, c.qm_prms[4])
            c.qm_tsurv = 1 - c.qm_prms[5]
            c.qm_nyear = trunc(Int, c.qm_prms[6])
            _bmt(c, "(/' IN BMQMRT: IYR1=',I5,' NYEAR=',I4,' MINSIZE=',I4,' MAXSIZE=',I4,' SPECIES=',I3,' SURVIVAL=',F5.3)", c.qm_iyr1, c.qm_nyear, c.qm_minsiz, c.qm_maxsiz, c.qm_ityp, c.qm_tsurv)
            c.qm_iyr2 = _wwpb_refile!(c, c.qm_prms, 6, c.qm_iyr2, 307; tr = _BM_NEXT("IN BMQMRT: QUICK MORTALITY"))
        else
            iyr > c.qm_iyr2 && (c.qm_tsurv = 1f0)
        end
    end
    c.qm_tsurv >= 1f0 && return st                        # :101
    ityp = c.qm_ityp
    any(isiz -> st.tree[isiz, ityp] > 0f0, c.qm_minsiz:c.qm_maxsiz) || return st
    c.nyr[istd] += 1                                       # :111
    s = 0f0
    for i in 1:c.qm_nyear
        s += Float32(i)
    end
    r = powf(c.qm_tsurv, 1f0 / s)                          # :118 REAL**REAL
    ymort = 1f0 - fpowi(r, c.nyr[istd])                    # :119 REAL**INTEGER
    ymort = min(ymort, 1f0); ymort = max(ymort, 0f0)
    for isiz in c.qm_minsiz:c.qm_maxsiz
        st.tree[isiz, ityp] <= 0f0 && continue
        tkill = st.tree[isiz, ityp] * ymort
        st.oakill[isiz, ityp] += ymort
        j = Int(p.l2d[isiz])
        (ityp == 1 && j > 0) && (st.dwphos[1, j] += tkill)
        j += 1
        k = Int(st.iqptyp[ityp])
        st.sdwp[k, j, 1] = st.sdwp[k, j, 1] + tkill * st.tvol[isiz, 1]
    end
    c.nyr[istd] == c.qm_nyear && (c.nyr[istd] = 0)
    _bmt(c, "(' End BMQMRT: Year= ',I5, 'Stand= ', I6)", iyr, istd)
    return st
end

# =============================================================================
# Landscape-level routines (bmdrv.f:70-85: called once per year with all stands). `stands[i]` is the
# BMCOM slot of stand i (BMSDIX(ISTD) = ISTD in a PPE run whose stands are all in the dispersal list).
# =============================================================================

# GPGET2 with a stand list (MAXSTD = MXSTND): returns the list's stands or nothing.
function _wwpb_gpget2_stands!(prms::Vector{Float32}, gp::WwpbGP, actk::Integer, iyr::Integer, maxprm::Integer)
    r = gp_get2!(gp, actk, iyr)
    r === nothing && return nothing
    n = min(length(r.prms), maxprm, length(prms))
    @inbounds for j in 1:n
        prms[j] = r.prms[j]
    end
    return r.stands
end

"""
    bmpher!(c, stands, iyr)

wwpb/bmpher.f BMPHER — repelling pheromone (RPHERO, GP 302): REPPHE = 1 for every stocked stand, then
1 − PRMS(1)/100 for the listed MPB stands larger than 2.5 acres with infestation ≤ 10%.
"""
function bmpher!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p; done() = (_bmt(c, "(' End BMPHERO: Year= ',I5, 'Stand= ', I6)", iyr, c.tr_ph); stands)
    _bmt(c, "(' Begin BMPHERO: Year= ',I5, 'Stand= ', I6)", iyr, c.tr_ph); c.tr_ph = Int(p.bmstnd) + 1
    for i in 1:_bm_nstd(c, stands)
        _stk(c, i) && (stands[i].repphe = 1f0)              # bmpher.f:58-68 DO 15 ISTD = 1, BMSTND
    end
    lst = _wwpb_gpget2_stands!(c.ph_prms, p.gp, 302, iyr, 7)   # :73
    lst === nothing && return done()
    propeff = c.ph_prms[1] / 100f0                          # :76
    propeff <= 0f0 && return stands
    for istd in lst
        c.tr_ph = Int(istd)
        (istd <= 0 || istd > length(stands) || !_stk(c, istd)) && continue   # :82 (STOCK(ISTD) .OR. ISTD.LE.0)
        st = stands[istd]
        infest = 0f0; totree = 0f0
        for isiz in 1:WWPB_NSCL
            infest += st.pbkill[isiz]
            totree += st.tree[isiz, 1]
        end
        if totree > 0f0
            if p.pbspec == 1 && c.sarea[istd] > 2.5f0 && infest / (infest + totree) <= 0.1f0
                st.repphe = 1f0 - propeff                    # :99
            else
                _bmt(c, "('  IN BMPHERO: Conditions not right for',' repelling pheromone.')")
            end
        end
    end
    return done()
end

"""
    bmaph!(c, stands, iyr)

wwpb/bmpher.f ENTRY BMAPH — attracting pheromone (APHERO, GP 303): ATRPHE = 0 for every stocked stand,
PRMS(1)·0.01 for the listed ones.
"""
function bmaph!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p; c.tr_ph = Int(p.bmstnd) + 1; done() = (_bmt(c, "('Did BMAPHER: Year= ',I5)", iyr); stands)
    for i in 1:_bm_nstd(c, stands)
        _stk(c, i) && (stands[i].atrphe = 0f0)              # bmpher.f:119-128 DO 100 ISTD = 1, BMSTND
    end
    lst = _wwpb_gpget2_stands!(c.ph_prms, p.gp, 303, iyr, 7)   # :133 (shares BMPHER's PRMS)
    lst === nothing && return done()
    x = c.ph_prms[1] * 0.01f0
    for istd in lst
        c.tr_ph = Int(istd)
        (istd > 0 && istd <= length(stands) && _stk(c, istd)) && (stands[istd].atrphe = x)
    end
    return done()
end

"""
    bmpstc!(c, stands, iyr)

wwpb/bmpstc.f — pesticide (SPRAY, GP 304): SPRAY(·,1) ← SPRAY(·,2), SPRAY(·,2) ← 0 each year; listed
stands with NO beetle-killed class get SPRAY = PRMS(1) for this and next year. (BMPPIN's SPRAY stand-list
read tests a stale SUPLRECS — see kw_bmppin! — so in FVS the list is always empty and SPRAY is inert;
the routine still runs the yearly shift.)
"""
function bmpstc!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p
    for i in 1:_bm_nstd(c, stands)
        if _stk(c, i)                                         # bmpstc.f:44-49 DO 3 ISTD = 1, BMSTND
            stands[i].spray = stands[i].spray2
            stands[i].spray2 = 0f0
        end
    end
    done() = (_bmt(c, "(' End BMPSTC: Year = ',I5)", iyr); stands)
    _bmt(c, "(' Begin BMPSTC: Year = ',I5)", iyr)
    lst = _wwpb_gpget2_stands!(c.ps_prms, p.gp, 304, iyr, 7)
    lst === nothing && return done()
    c.ps_pspray = c.ps_prms[1]
    for istd in lst
        (istd <= 0 || istd > length(stands) || !_stk(c, istd)) && continue
        st = stands[istd]
        if any(>(0f0), st.pbkill)                            # :76-82 INFEST
            _bmt(c, "(' Pests present in stand ',I5,' so no pesticide was applied')", istd)
            continue
        end
        st.spray = c.ps_pspray; st.spray2 = c.ps_pspray
    end
    return done()
end

"""
    bmavg!(c, stands, kdbh, khigh, ksdi, kwet)

wwpb/bmavg.f — stand-area-weighted landscape means/SDs of HIGH, WTSC, BMSDI and the per-stand
BA-weighted size-class DBH (SCDBH/AVDBH/SDDBH) for the drought model. HIGH is never set by any WWPB
routine (stays 0); WTSC is indexed by WETSCORE record order, not stand (wtsc[sindx]) — both faithful.
"""
function bmavg!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, kdbh::Float32, khigh::Float32, ksdi::Float32, kwet::Float32)
    p = c.p
    tarea = 0f0; thigh = 0f0; tsdi = 0f0; twet = 0f0
    tba = zeros(Float32, length(stands))
    wtsc(i) = i <= length(p.wtsc) ? p.wtsc[i] : 0f0
    nstd = _bm_nstd(c, stands)
    # STOCK at the list position ISTD; the BM arrays, SPLAAR and WTSC at SINDX = BMSDIX(ISTD) (bmavg.f:81-85)
    for istd in 1:nstd                                        # bmavg.f DO 500
        _stk(c, istd) || continue
        i = Int(c.bmsdix[istd])
        st = stands[i]; sarea = c.sarea[i]
        sarea == 0f0 && continue
        tarea += sarea
        tba[i] = 0f0
        khigh != 0f0 && (thigh += sarea * st.high)
        kwet != 0f0 && (twet += sarea * wtsc(i))
        if kdbh != 0f0
            st.avdbh = 0f0
            for isiz in 1:WWPB_NSCL
                ba = st.bah[isiz] + st.banh[isiz]
                if ba <= 0f0
                    st.scdbh[isiz] = 0f0; continue
                end
                xd = st.tree[isiz, 1] + st.tree[isiz, 2]
                if xd <= 0f0
                    st.scdbh[isiz] = 0f0; continue
                end
                tba[i] += ba
                st.scdbh[isiz] = 12f0 * sqrt(1.273239545f0 * ba / xd)
                st.avdbh = st.avdbh + ba * st.scdbh[isiz]
            end
            tba[i] > 0f0 && (st.avdbh = st.avdbh / tba[i])
        end
        if ksdi != 0f0
            totden = 0f0; ba = 0f0
            for isiz in 1:WWPB_NSCL
                totden = totden + st.tree[isiz, 1] + st.tree[isiz, 2]
                tba[i] == 0f0 && (ba = ba + st.bah[isiz] + st.banh[isiz])
            end
            tba[i] == 0f0 && (tba[i] = ba)
            if tba[i] <= 0f0
                st.bmsdi = 0f0
            else
                asd = 12f0 * sqrt(1.273239545f0 * tba[i] / totden)
                slope = -1.605f0
                st.bmsdi = powf(10f0, log10f(totden) - (slope * log10f(asd)) + slope)
                tsdi += sarea * st.bmsdi
            end
        end
    end
    tarea == 0f0 && return stands
    khigh != 0f0 && (c.avhigh = thigh / tarea)
    kwet != 0f0 && (c.avwet = twet / tarea)
    ksdi != 0f0 && (c.avsdi = tsdi / tarea)
    thigh = 0f0; tsdi = 0f0; twet = 0f0
    for istd in 1:nstd                                        # DO 900
        _stk(c, istd) || continue
        i = Int(c.bmsdix[istd])
        st = stands[i]; sarea = c.sarea[i]
        sarea == 0f0 && continue
        khigh != 0f0 && (d = c.avhigh - st.high; thigh += sarea * (d * d))
        kwet != 0f0 && (d = c.avwet - wtsc(i); twet += sarea * (d * d))
        ksdi != 0f0 && (d = c.avsdi - st.bmsdi; tsdi += sarea * (d * d))
        if kdbh != 0f0
            st.sddbh = 0f0
            for isiz in 1:WWPB_NSCL
                ba = st.bah[isiz] + st.banh[isiz]
                d = st.avdbh - st.scdbh[isiz]
                st.sddbh = st.sddbh + ba * (d * d)
            end
            tba[i] > 0f0 && (st.sddbh = sqrt(st.sddbh / tba[i]))
        end
    end
    khigh != 0f0 && (c.sdhigh = sqrt(thigh / tarea))
    kwet != 0f0 && (c.sdwet = sqrt(twet / tarea))
    ksdi != 0f0 && (c.sdsdi = sqrt(tsdi / tarea))
    return stands
end

"""
    bmdrgt!(c, stands, iyr)

wwpb/bmdrgt.f — drought rating values (VARYRAIN, GP 309; WETSCORE feeds KWET): a landscape drought
deviate RVDL (Box-Muller from two BMRANN draws when PRESET = 0, else 1+SDD) adjusted per stand/class
by the standardized HIGH/SDI/WET/DBH effects; RVDSC = smoothed TRURVD clamped to [0.01, 1]; RVOD = the
area-weighted host-BA mean. VARYRAIN with PRESET −1 turns the model off (RVDSC = 1 everywhere).
"""
function bmdrgt!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p
    if _wwpb_gpget2!(c.dr_prms, p.gp, 309, iyr, 7)          # bmdrgt.f:73
        c.dr_preset = trunc(Int, c.dr_prms[1])
        if c.dr_prms[1] != -1f0
            c.dryon = true
            c.sdd = c.dr_prms[2]; c.dr_kdbh = c.dr_prms[3]; c.dr_khigh = c.dr_prms[4]
            c.dr_ksdi = c.dr_prms[5]; c.dr_kwet = c.dr_prms[6]
        else
            c.dryon = false
            c.sdd = 0f0; c.dr_kdbh = 0f0; c.dr_khigh = 0f0; c.dr_ksdi = 0f0; c.dr_kwet = 0f0
        end
        _bmt(c, "(/' IN BMDRGT: MICYC=', I5, 'IYR1= ',I4,'Off/Fixed/Variable (-1/0/1) = ',I1,'SD= ', F7.4 )", c.micyc, iyr, trunc(Int, c.dr_prms[1]), c.dr_prms[2])
    end
    if !c.dryon                                               # :104-113 (all MXSTND slots)
        p.wasdry = false
        p.rvod = 1f0
        for st in stands
            fill!(st.rvdsc, 1f0)
        end
        return stands
    end
    bmavg!(c, stands, c.dr_kdbh, c.dr_khigh, c.dr_ksdi, c.dr_kwet)   # :117
    p.rvod = 0f0
    tarea = 0f0
    if c.dr_preset == 0                                       # :126-133
        rnd1 = _wwpb_ppe_rand!(p)
        rnd2 = _wwpb_ppe_rand!(p)
        rvdl = 1f0 + c.sdd * sqrt(-2f0 * logf(rnd1)) * fcos(2f0 * 3.141592654f0 * rnd2)
    else
        rvdl = 1f0 + c.sdd
    end
    wtsc(i) = i <= length(p.wtsc) ? p.wtsc[i] : 0f0
    for istd in 1:_bm_nstd(c, stands)                         # DO 900: STOCK(ISTD), the rest at SINDX = BMSDIX(ISTD)
        _stk(c, istd) || continue
        i = Int(c.bmsdix[istd])
        st = stands[i]
        rvdst = 0f0; stdeff = 0f0
        (c.dr_khigh != 0f0 && c.sdhigh != 0f0) && (stdeff = stdeff + c.dr_khigh * (st.high - c.avhigh) / c.sdhigh)
        (c.dr_ksdi != 0f0 && c.sdsdi != 0f0) && (stdeff = stdeff + c.dr_ksdi * (st.bmsdi - c.avsdi) / c.sdsdi)
        (c.dr_kwet != 0f0 && c.sdwet != 0f0) && (stdeff = stdeff + c.dr_kwet * (wtsc(i) - c.avwet) / c.sdwet)
        for isiz in 1:WWPB_NSCL
            if c.dr_kdbh != 0f0 && st.sddbh != 0f0
                toteff = stdeff + c.dr_kdbh * (st.scdbh[isiz] - st.avdbh) / st.sddbh
            else
                toteff = stdeff
            end
            rvtemp = rvdl + abs(1f0 - rvdl) * toteff
            if p.wasdry
                st.trurvd[isiz] = (st.trurvd[isiz] + rvtemp) / 2f0
            else
                st.trurvd[isiz] = (1f0 + rvtemp) / 2f0
            end
            st.rvdsc[isiz] = st.trurvd[isiz]
            st.rvdsc[isiz] < 0.01f0 && (st.rvdsc[isiz] = 0.01f0)
            st.rvdsc[isiz] > (1f0 + abs(c.sdd)) && (st.rvdsc[isiz] = 1f0 + abs(c.sdd))
            st.rvdsc[isiz] > 1f0 && (st.rvdsc[isiz] = 1f0)
            rvdst = rvdst + st.rvdsc[isiz] * st.bah[isiz]
        end
        if st.bah[WWPB_NSCL+1] > 0f0
            rvdst = rvdst / st.bah[WWPB_NSCL+1]
            tarea += c.sarea[i]
            p.rvod = p.rvod + rvdst * c.sarea[i]
        end
    end
    p.rvod = tarea > 0f0 ? p.rvod / tarea : 1f0
    p.wasdry = true
    return stands
end

"""
    bmagdw!(c, st, istd, iyr)

wwpb/bmagdw.f — age the dead-wood pools once a year (bmdrv.f DO 45, last call per stand): standing pools
decay (SDECRT) and fall (FALLRT, into the downed pool as V2T tons), downed pools decay (DDECRT), every
pool moves PTRANS(K) of its content to the next age class (oldest first), and DWPHOS is cleared.
"""
function bmagdw!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    _bmt(c, "(' Begin BMAGDW: Year = ',I5, 'Stand = ', I6)", iyr, istd)
    ptrans = (1f0 / 1f0, 1f0 / 1f0, 1f0 / 3f0, 1f0 / 5f0)          # bmagdw.f:50-53
    sdwp = st.sdwp; ddwp = st.ddwp
    for j in 1:(WWPB_MXDWHZ + 1)                                   # DO 200
        jj = min(j, WWPB_MXDWSZ)
        for k in 1:5                                               # MXDWAG
            fall = 0f0
            for i in 1:3                                           # MXDWPC
                sdwp[i, j, k] = sdwp[i, j, k] * p.sdecrt[jj]
                fall = fall + sdwp[i, j, k] * p.fallrt[i]
                sdwp[i, j, k] = sdwp[i, j, k] * (1f0 - p.fallrt[i])
            end
            j <= WWPB_MXDWSZ && (ddwp[j, k] = ddwp[j, k] * p.ddecrt[j])
            ddwp[jj, k] = ddwp[jj, k] + fall * WWPB_V2T
        end
    end
    for j in 1:(WWPB_MXDWHZ + 1)                                   # DO 300
        for k in 4:-1:1
            for i in 1:3
                x = sdwp[i, j, k] * ptrans[k]
                sdwp[i, j, k] = sdwp[i, j, k] - x
                sdwp[i, j, k+1] = sdwp[i, j, k+1] + x
            end
            if j <= WWPB_MXDWSZ
                x = ddwp[j, k] * ptrans[k]
                ddwp[j, k] = ddwp[j, k] - x
                ddwp[j, k+1] = ddwp[j, k+1] + x
            end
        end
    end
    fill!(st.dwphos, 0f0)                                          # DO 500
    _bmt(c, "(' End BMAGDW: Year = ',I5, 'Stand = ', I6)", iyr, istd)
    return st
end

# bmsetp.f:339
_bmt_setp(c::WwpbPpeCtx) = (p = c.p; _bmt(c, "(/' IN BMSETP: BMSTD0=',I5,'; MIY(MICYC-1)=',I5,'; LBMSPR=',L2,'; LBMSETP=',l2,'; IBMYR1=',I5,'; IBMYR2=',I5,/" *
    "'  bmstnd= ',i5,'; nsstnd=',i5,'; bmstkd=',i5,'; bmend=',i5,'; jstk2ns= ',i5,'; TACRES=',F7.2,'; STKACRE=',F7.2)", c.tr_n[3], c.miy[c.micyc-1], p.lbmspr, p.lbmsetp,
    p.ibmyr1, p.ibmyr2, p.bmstnd, p.nsstnd, c.tr_n[1], c.bmend, c.tr_n[2], c.tacres, c.stkacr))

# Without a BMPARM card FVS runs with PBSPEC = 0, which its BLOCK DATA promises to be 1 but nothing sets: every array by beetle species is
# read one element before its start. Here it is 1, the mountain pine beetle, also in the BKPKILL options that took it over. A 4 ("both"), which BMPARM
# accepts, reads the same arrays one element past their end, and the hosts of its cards go to the next tree species of beetle 1.
function _wwpb_species!(p::WwpbPpe)
    p.pbspec == 4 && return _wwpb_both!(p)
    p.pbspec == 0 || return
    p.pbspec = Int32(1)
    for l in p.gp.lists; l.actk == 317 && l.prms[2] == 0f0 && (l.prms[2] = 1f0); end
    return
end

# PBSPEC = 4, the mountain and the western pine beetle: where FVS has a rule for it, a tree is a host when it is one of either beetle (bmsdit.f:120-123,
# bmkill.f:99-102, bmslsh.f:75-78) and the smallest attacked size class is the smaller of the two (bmsdit.f:102). FVS follows one main
# beetle, so they are one population here: beetle 1 with those hosts and that size class, and the mean of the two for every other
# parameter (they start equal; ATTRACT, REPRODN and BKPKILL can change them). Cards of type 4 give hosts and history to both.
function _wwpb_both!(p::WwpbPpe)
    for (k, old, _, _) in Iterators.reverse(p.both_hosts); k == 0 ? (p.ibadbb = old) : (p.hspec[k] = old); end
    for (_, _, j, v) in p.both_hosts; p.hspec[1, j] = p.hspec[2, j] = v; end
    for j in 1:p.maxsp; p.hspec[2, j] == 1 && (p.hspec[1, j] = Int32(1)); end
    for (i, a, b) in p.both_hist; p.bmini[i, 1, 1] = a; p.bmini[i, 1, 2] = b; end
    p.iscmin[1] = min(p.iscmin[1], p.iscmin[2])
    for v in (p.usera, p.selfa, p.userc, p.urmax); v[1] == v[2] || (v[1] = (v[1] + v[2]) / 2f0); end
    for k in 1:WWPB_NSCL; p.inc[1, k] == p.inc[2, k] || (p.inc[1, k] = (p.inc[1, k] + p.inc[2, k]) / 2f0); end
    p.pbspec = Int32(1)
    return
end

"""
    bmsetp!(c, stands)

wwpb/bmsetp.f — the master-cycle WWPB setup (ppbase alstd1.f, after GPLOAD). First master cycle: the
BMHIST seeds (PBKILL, or ALLKLL for Ips; + Ips ALLKLL when IPSON) into the PPE stands found by C26BSR.
Then the DISPERSE list (GPGET 301, any date in this master cycle): first time only, BMSTDS/STOCK from the
listed stands, NONSTOCK marks listed stands unstockable or appends supplemental unstocked slots,
BMEND = BMSTND − NSSTND, SPLAEX (every BMSTDS id needs an AREALOCS record) decides LBMSPR. Every cycle:
IBMYR1/IBMYR2, re-filing the remainder of a window that runs past MIY(MICYC) (strict >, :300).
`stands` are the PPE stands (index = PPE stand number); supplemental slots exist only in `c.stock`.
"""
function bmsetp!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer = 0)
    p = c.p; c.cancelled = false
    _wwpb_species!(p)
    nostnd = length(c.stdids)
    pbspec = Int(p.pbspec); bmstd0 = 0
    done() = (_bmt_setp(c); stands); c.tr_n = (c.tr_n[1], c.tr_n[2], 0)
    c.micyc == 2 && _bmt(c, "(' IN BMSETP, BMCNT= ',I4)", p.bmcnt)
    if c.micyc == 2 && p.bmcnt > 0                                  # bmsetp.f:58-95
        iord = collect(1:nostnd); ppe_index_qsort!(iord, c.stdids; lseq = true)
        ip = 0
        for i in 1:p.bmcnt
            j = trunc(Int, p.bmini[i, pbspec, 1])
            if j > 0 && j <= WWPB_NSCL
                ip = ppe_c26bsr(c.stdids, iord, rpad(p.bmstds[i], 26))
                if ip > 0
                    pbspec < 3 && (stands[ip].pbkill[j] = p.bmini[i, pbspec, 2])
                    _bmt(c, "(' IN BMSETP, CYCLE1 BMHIST DATA: ',1x,I6,1X,a26,i5,I3,F4.0,2(1X,F5.2))", i, rpad(p.bmstds[i], 26), ip, j, p.bmini[i, pbspec, 1],
                         p.bmini[i, pbspec, 2], stands[ip].pbkill[j])
                    pbspec == 3 && (stands[ip].allkll[j] = p.bmini[i, pbspec, 2])
                end
            end
            if p.ipson && ip > 0                                    # IP is stale when J was out of range
                j = trunc(Int, p.bmini[i, 3, 1])
                (j > 0 && j <= WWPB_NSCL) && (stands[ip].allkll[j] = p.bmini[i, 3, 2])
            end
        end
    end
    p.ibmyr1 = 0
    r = gp_get!(p.gp, 301)                                          # :98 GPGET(...,MXSTND,BMSTD0,BMSDIX)
    if r !== nothing
        n = min(length(r.prms), 7); c.se_prms[1:n] .= r.prms[1:n]
        p.ibmyr1 = Int32(r.date); bmstd0 = length(r.stands)
        length(c.bmsdix) < bmstd0 && resize!(c.bmsdix, bmstd0)
        c.bmsdix[1:bmstd0] .= r.stands                              # slots past BMSTD0 keep their values
        c.tr_n = (c.tr_n[1], c.tr_n[2], bmstd0)
    end
    p.ibmyr1 <= 0 && return done()
    c.tr === nothing || _bmt(c, "(/' IN BMSETP: MICYC=',I5,' BMSTD0=',I5,' IBMYR1=',I5,' BMSDIX IS...'/((1X,10I5)))", c.micyc, bmstd0, p.ibmyr1, c.bmsdix[1:bmstd0])
    if !p.lbmsetp                                                   # :106-265
        resize!(c.bmsdix, bmstd0)
        resize!(p.bmstds, max(length(p.bmstds), bmstd0 + length(p.nsstds)))
        for i in 1:bmstd0
            p.bmstds[i] = (1 <= c.bmsdix[i] <= nostnd) ? c.stdids[c.bmsdix[i]] : rpad("", 26)
        end
        bmstnd = bmstd0; js = 0
        _bmt(c, "(/' in bmsetp: bmstd0=',i5,'nsstnd=',i4)", bmstd0, p.nsstnd)
        c.stock = fill(true, bmstnd)
        iord = collect(1:bmstnd); bmstnd > 0 && ppe_index_qsort!(iord, p.bmstds[1:bmstnd]; lseq = true)
        nsst = Int(p.nsstnd)
        for i in 1:nsst
            id = rpad(p.nsstds[i], 26)
            ip = ppe_c26bsr(p.bmstds[1:bmstd0], iord, id)
            if ip > 0
                c.stock[ip] = false; js += 1
            else
                bmstnd += 1
                bmstnd > WWPB_MXSTND && break
                push!(c.bmsdix, bmstnd); p.bmstds[bmstnd] = id; push!(c.stock, false)
            end
        end
        c.bmend = bmstnd - nsst                                     # :244
        c.tr_n = (bmstd0 - js, js, bmstd0)
        p.bmstnd = Int32(bmstnd)
        if c.locs === nothing
            p.lbmspr = all(id -> id in c.locids, p.bmstds[1:bmstnd])    # SPLAEX + SPLAAR (:250-262)
        else
            irc, aok = _wwpb_splaex!(c, p.bmstds[1:bmstnd])
            _bmt(c, "(/' IN BMSETP: LBMSPR=',L2)", irc == 0)
            p.lbmspr = irc == 0 && aok                                  # :248-250, DO 50 SPLAAR IRC (a blank area)
        end
        if p.lbmspr                                                  # :263-272 TACRES / STKACR
            c.tacres = 0f0; c.stkacr = 0f0
            for i in 1:min(bmstnd, length(c.sarea))  # (a supplemental NONSTOCK stand only adds to TACRES,
                c.tacres += c.sarea[i]                # which nothing reads)
                c.stock[i] && (c.stkacr += c.sarea[i])
            end
            c.locs === nothing || _bmt(c, "(/' IN BMSETP: LNEAR=',L2)", false)      # :287; its SPNBEX gets the count K, which nothing sets
        end
        if !p.lbmspr
            p.ibmyr1 = 0; p.bmstnd = 0; c.cancelled = true          # :310-315 "... CANCELLED ..."
            return stands                                              # (the caller prints the message, then `_bmt_setp`)
        end
        p.lbmsetp = true
    end
    p.ibmyr2 = Int32(p.ibmyr1 + trunc(Int, c.se_prms[1]) - 1)      # :296
    c.ibmmrt = Int(p.ibmyr2 - p.ibmyr1 + 1)                         # :303
    _bmt(c, "(/' IN BMSETP: IBMYR1=',I5,' IBMYR2=',I5)", p.ibmyr1, p.ibmyr2)
    miyc = c.miy[c.micyc]
    if p.ibmyr2 > miyc
        c.se_prms[1] = Float32(p.ibmyr2 - miyc + 1)
        gp_add!(p.gp, miyc, 301, c.se_prms[1:1], Int32.(c.bmsdix[1:bmstd0]))
        p.ibmyr2 = Int32(miyc - 1)
        c.ibmmrt = Int(p.ibmyr2 - p.ibmyr1 + 1)                     # :316
        _bmt(c, "(/' IN BMSETP:  AN OUTBREAK IS SCHEDULED FOR THE ','NEXT MASTER CYCLE. DURATION WILL BE =',F5.0,'  NEW IBMYR2=',I5)", c.se_prms[1], p.ibmyr2)
    end
    return done()
end

"""
    bmips!(c, st, istd, iyr)

wwpb/bmips.f — Ips (pine engraver) attack (bmdrv.f:170, when PBSPEC=3 or IPSON): the Ips BKP first
colonizes host slash (PSLASH, up to PFSLSH per pool), then is spread over host classes IPSMIN:MAXISZ in
proportion to TREE/GRF (whole-tree kills ≤ IPSMAX into ALLKLL, top-kills above into TOPKLL), the
remainder tree by tree by BMRANN draws on the cumulative PSCALE; ALLKLL ends as stems killed and their
volume enters SDWP. Faithful quirks: DO 425 zeroes PSCALE(IPSMIN) itself (class IPSMIN is never drawn
when IPSMIN > 1); DO 625 accumulates TOTSCL per class (TEMP = TEMP + TOTSCL).
"""
function bmips!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    _bmt(c, "(' Begin BMIPS: Year= ',I5, 'Stand= ', I6)", iyr, istd)
    msba = p.msba; ipsmin = Int(p.ipsmin); ipsmax = Int(p.ipsmax)
    check = 0
    full = zeros(Int, WWPB_NSCL); pscale = zeros(Float32, WWPB_NSCL)
    for isiz in 1:WWPB_NSCL
        st.topkll[isiz] = 0f0
    end
    bkpip = st.bkpips
    if bkpip > 1f-6
        @goto body
    end
    @goto done
    @label body
    carea = c.sarea[istd]
    for idsiz in 1:WWPB_MXDWSZ                                          # DO 100
        for idtyp in 1:2
            bkpip > 1f-6 || @goto done
            temp = bkpip - (st.dwphos[idtyp, idsiz] * p.wpba[idsiz] * p.pfslsh)
            if temp > 0f0
                st.pslash[idtyp, idsiz] = p.pfslsh
                st.dwphos[idtyp, idsiz] == 0f0 && (st.pslash[idtyp, idsiz] = 0f0)
                bkpip = temp
            else
                st.pslash[idtyp, idsiz] = bkpip / (st.dwphos[idtyp, idsiz] * p.wpba[idsiz])
                bkpip = 0f0
            end
        end
        bkpip <= 1f-6 && @goto done
    end
    totscl = 0f0; avklba = 0f0; maxisz = 0
    for isiz in ipsmin:WWPB_NSCL                                         # DO 300
        if st.tree[isiz, 1] == 0f0
            check += 1; continue
        end
        isiz > maxisz && (maxisz = isiz)
        pscale[isiz] = st.tree[isiz, 1] / st.grf[isiz]
        totscl += pscale[isiz]
        avklba += pscale[isiz] * msba[ipsmin]
    end
    totscl < 1f-4 && @goto done
    avklba = avklba / totscl
    totkl = bkpip * carea / avklba
    numsiz = WWPB_NSCL - check - (ipsmin - 1)
    while true                                                           # 330
        for isiz in ipsmin:maxisz
            if pscale[isiz] > 1f-4
                host = st.tree[isiz, 1] * (1 - st.allkll[isiz] - st.topkll[isiz])
                sckl = trunc(Int32, totkl * pscale[isiz] / totscl)
                if Float32(sckl) >= host * carea
                    attprp = host / st.tree[isiz, 1]
                    bkpuse = host * msba[ipsmin]
                else
                    attprp = Float32(sckl) / (st.tree[isiz, 1] * carea)
                    bkpuse = (Float32(sckl) / carea) * msba[ipsmin]
                end
                bkpip = bkpip - bkpuse
                if isiz > ipsmax
                    st.topkll[isiz] += attprp; st.topkll[isiz] > 1f0 && (st.topkll[isiz] = 1f0)
                else
                    st.allkll[isiz] += attprp; st.allkll[isiz] > 1f0 && (st.allkll[isiz] = 1f0)
                end
            end
        end
        for isiz in ipsmin:maxisz                                        # DO 500
            if st.topkll[isiz] + st.allkll[isiz] >= 1f0
                pscale[isiz] = 0f0; full[isiz] = 1
            end
        end
        totscl = 0f0; avklba = 0f0
        for isiz in ipsmin:maxisz
            totscl += pscale[isiz]
            avklba += pscale[isiz] * msba[ipsmin]
        end
        if totscl > 1f-4
            avklba = avklba / totscl
            totkl = bkpip * carea / avklba
        else
            bkpip = 0f0; totkl = 0f0
        end
        totkl >= Float32(2 * numsiz) || break
    end
    attp = 1f0 / carea                                                   # 555
    _bmips_cum! = function ()
        if ipsmin == 1
            pscale[1] = pscale[1] / totscl; imin = 2
        else
            imin = ipsmin
        end
        for isz in imin:WWPB_NSCL
            pscale[isz] = pscale[isz-1] + pscale[isz] / totscl
        end
    end
    if ipsmin == 1
        pscale[1] = pscale[1] / totscl; imin = 2
    else
        for isiz in 1:ipsmin
            pscale[isiz] = 0f0
        end
        imin = ipsmin
    end
    for isiz in imin:WWPB_NSCL
        pscale[isiz] = pscale[isiz-1] + pscale[isiz] / totscl
    end
    while bkpip > 1f-6                                                   # 400
        x = _wwpb_ppe_rand!(p)
        isiz = maxisz + 1
        for k in ipsmin:maxisz
            if x < pscale[k]
                isiz = k; break
            end
        end
        isiz > maxisz && (isiz = maxisz)
        if st.tree[isiz, 1] > 0f0
            attprp = attp / st.tree[isiz, 1]
            add = msba[ipsmin] * attp
            need = add * st.grf[isiz]
            if bkpip >= need
                bkpip = bkpip - add
                if isiz > ipsmax
                    st.topkll[isiz] += attprp; st.topkll[isiz] > 1f0 && (st.topkll[isiz] = 1f0)
                else
                    st.allkll[isiz] += attprp; st.allkll[isiz] > 1f0 && (st.allkll[isiz] = 1f0)
                end
            else
                bkpip = 0f0
            end
            if st.topkll[isiz] + st.allkll[isiz] >= 1f0 && full[isiz] == 0
                full[isiz] = 1; check += 1; pscale[isiz] = 0f0
                temp = 0f0
                for isz in ipsmin:WWPB_NSCL                              # DO 625 (TEMP += TOTSCL)
                    pscale[isz] = pscale[isz] * totscl
                    temp = temp + totscl
                end
                totscl = temp
                _bmips_cum!()
            end
            check == (WWPB_NSCL - ipsmin + 1) && (bkpip = 0f0)
        end
    end
    for isiz in 1:WWPB_NSCL                                              # DO 600
        st.topkll[isiz] > 1f0 && (st.topkll[isiz] = 1f0)
        st.allkll[isiz] > 1f0 && (st.allkll[isiz] = 1f0)
        st.allkll[isiz] = st.allkll[isiz] * st.tree[isiz, 1]
        j = Int(p.l2d[isiz]) + 1
        k = Int(st.iqptyp[1])
        st.sdwp[k, j, 1] = st.sdwp[k, j, 1] + st.allkll[isiz] * st.tvol[isiz, 1]
    end
    @label done
    st.bkpips = 0f0
    _bmt(c, "(' End BMIPS: Stand= ', I6)", istd)
    return st
end

const _WWPB_T2STEM = (12f0, 1.4f0, 0.33f0)                       # bmslsh.f DATA T2STEM
const _WWPB_PSLSH = Float32[0.1 0.3 0.6 0.0; 0.7 0.2 0.2 0.0]     # DATA ((PSLSH(I,J),J=1,4),I=1,2)

"""
    bmslsh!(c, st, ispc, ttree, tvl; istd_given = true, lx_host = false)

wwpb/bmslsh.f — slash from a removal: NEWSL = 0.005·TTREE·TVL tons; host slash (DWPHOS, stems per
T2STEM) when the pool type is the stand's host type, downed DDWP and standing SDWP pools by PSLSH.
`istd_given` = the WWPB management call (ISPC is the dead-wood pool type IPC); otherwise the FVS cuts.f
entry (ISTD=0): ISPC is the FVS species, IPC = ISPFLL(ISPC), host-ness from HSPEC (`lx_host`).
"""
function bmslsh!(c::WwpbPpeCtx, st::WwpbStand, ispc::Integer, ttree::Float32, tvl::Float32;
                 istd_given::Bool = true, lx_host::Bool = false)
    p = c.p
    pdown = 0.95f0
    volcut = ttree * tvl
    if istd_given
        ipc = Int(ispc); lx = ipc == st.iqptyp[1]
    else
        ipc = Int(p.ispfll[ispc]); lx = lx_host
    end
    newsl = 0.005f0 * volcut
    z = 1.0f0 - pdown
    if lx
        for i in 1:WWPB_MXDWHZ
            j = i + 1
            st.dwphos[2, i] = st.dwphos[2, i] + newsl * _WWPB_PSLSH[2, j] * pdown * _WWPB_T2STEM[i]
            st.dwphos[1, i] = st.dwphos[1, i] + newsl * _WWPB_PSLSH[1, j] * z * _WWPB_T2STEM[i]
        end
    end
    for i in 1:(WWPB_MXDWHZ + 1)
        jsc = min(WWPB_MXDWSZ, i)
        st.ddwp[jsc, 1] = st.ddwp[jsc, 1] + newsl * _WWPB_PSLSH[2, i] * pdown
        st.sdwp[ipc, i, 1] = st.sdwp[ipc, i, 1] + newsl * _WWPB_PSLSH[1, i] * z / WWPB_V2T
    end
    return st
end

"""
    bmsani!(c, stands, iyr)

wwpb/bmsani.f — sanitation cut (SANITIZE, GP 308) of the listed stands whose salvageable volume reaches
THRVOL: 90% of the beetle-attacked stems (PBKILL/ALLKLL) and EFFC of the low-RV (GRF ≤ RVMAX) host are
removed in MINSC:MAXSC; the standing dead pools lose the attacked volume, the removal becomes slash
(bmslsh!), GRFSTD is recomputed. The TARVR block (bmsani.f:180-244) is unreachable (GO TO 35) — not
ported. LOKS/LOKS1/MYLSTS/MINSCS/MAXSCS are the bookkeeping BMKILL/BMOUT read.
"""
function bmsani!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p
    _bmt(c, "(' Begin BMSANI: Year= ',I5, 'Stand= ', I6)", iyr, c.tr_sa)
    for st in stands                                                 # DO 11 (all MXSTND)
        st.volrem[1] = 0f0; fill!(st.aarems, 0f0)
    end
    r = gp_get2!(p.gp, 308, iyr)
    lok = r !== nothing
    c.loks = lok; lok && (c.loks1 = true); c.loks1 && (c.loks = true)
    mylst = Int[]
    if lok
        n = min(length(r.prms), 7); c.sa_prms[1:n] .= r.prms[1:n]; mylst = Int.(r.stands)
        c.sa_minsc = trunc(Int, c.sa_prms[1]); c.sa_maxsc = trunc(Int, c.sa_prms[2])
        c.sa_rvmax = c.sa_prms[3]; c.sa_thrvol = c.sa_prms[4]; c.sa_effc = c.sa_prms[5]; c.sa_tarvr = c.sa_prms[6]
        c.minscs = c.sa_minsc; c.maxscs = c.sa_maxsc
        ij0 = 1                                                      # DO 19: fill the empty MYLSTS slots
        for st in stands
            st.mylsts != 0 && continue
            st.mylsts = ij0 <= length(mylst) ? Int32(mylst[ij0]) : Int32(0)
            ij0 += 1
        end
        _bmt(c, "(' BMSANI: MICYC=', I5,' IYR1=',I5,' MINSC=',I4,' MAXSC=',I4,' RVMAX=',F5.2,' THRVOL=',F8.0,' EFFC=',F5.3)", c.micyc, iyr, c.sa_minsc, c.sa_maxsc,
             c.sa_rvmax, c.sa_thrvol, c.sa_effc)
    else
        c.sa_effc = 0f0
    end
    c.sa_effc <= 0f0 && return stands
    minsc = c.sa_minsc; maxsc = c.sa_maxsc; rvmax = c.sa_rvmax; effc = c.sa_effc
    for istd in mylst
        c.tr_sa = Int(istd)
        (istd <= 0 || istd > length(stands) || !_stk(c, istd)) && continue
        st = stands[istd]
        ipc = Int(st.iqptyp[1])
        vremov = 0f0; sm = 0f0
        for isiz in minsc:maxsc                                      # DO 20
            sm = sm + (st.pbkill[isiz] + st.allkll[isiz]) * st.tvol[isiz, 1] * 0.90f0
            st.grf[isiz] <= rvmax && (sm = sm + st.tree[isiz, 1] * st.tvol[isiz, 1] * effc)
        end
        sm < c.sa_thrvol && continue
        for isiz in minsc:maxsc                                      # DO 40
            rempb = st.pbkill[isiz] * 0.90f0
            st.pbkill[isiz] = st.pbkill[isiz] - rempb
            remips = st.allkll[isiz] * 0.90f0
            st.allkll[isiz] = st.allkll[isiz] - remips
            # bmsani.f:421 REMBKP(ISTD) += REMPB·MSBA: REMBKP is declared in BMPCOM.F77 but absent from its
            # COMMON statement, so it is a routine-local array — the sum is never seen (bmout prints its own 0).
            if st.grf[isiz] <= rvmax
                remlrv = st.tree[isiz, 1] * effc
                st.arems[isiz] = st.arems[isiz] + remlrv
                st.aarems[isiz] = remlrv
                st.bah[isiz] = st.bah[isiz] * (1 - effc)
                st.tree[isiz, 1] = st.tree[isiz, 1] - remlrv
            else
                remlrv = 0f0
            end
            remove = remlrv + rempb + remips
            vremov = vremov + remove * st.tvol[isiz, 1]
            jsc = Int(p.l2d[isiz]) + 1
            jj = min(jsc, WWPB_MXDWSZ)
            st.sdwp[ipc, jsc, 2] = st.sdwp[ipc, jsc, 2] - (remove - remlrv) * st.tvol[isiz, 1] * p.sdecrt[jj]
            st.sremov = st.sremov + remove
        end
        st.volrem[1] = st.volrem[1] + vremov                         # 50
        st.cvolrem[1] = st.cvolrem[1] + vremov
        bmslsh!(c, st, ipc, 1.0f0, vremov)
        total = 0f0; st.grfstd = 0f0
        for icls in 1:WWPB_NSCL
            x = st.bah[icls]
            total = total + x
            st.grfstd = st.grfstd + st.grf[icls] * x
        end
        st.grfstd = total > 1.0f-9 ? st.grfstd / total : 1.0f0
        _bmt(c, "(' End BMSANI: Year= ',I5, 'Stand= ', I6)", iyr, istd)
    end
    return stands
end

"""
    bmsalv!(c, stands, iyr)

wwpb/bmsalv.f — salvage (SALVAGE, GP 318): EFFC of the standing dead pools of dead-wood size classes
MINSC:MAXSC and ages 1:MAXAGE is removed (as slash) where the salvageable volume reaches THRVOL, and the
beetle-killed stems of the matching live classes (L2D) are cut by EFFC.
"""
function bmsalv!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p
    maxliv = -1; minliv = -1; done() = (_bmt(c, "(' End BMSALV: Year= ',I5)", iyr); stands)
    _bmt(c, "(' Begin BMSALV: Year= ',I5)", iyr)
    r = gp_get2!(p.gp, 318, iyr)
    r === nothing && return done()
    n = min(length(r.prms), 7); c.sv_prms[1:n] .= r.prms[1:n]
    c.sv_minsc = trunc(Int, c.sv_prms[1]); c.sv_maxsc = trunc(Int, c.sv_prms[2])
    c.sv_maxage = trunc(Int, c.sv_prms[3]); c.sv_thrvol = c.sv_prms[4]; c.sv_effc = c.sv_prms[5]
    c.sv_effc > 1f0 && (c.sv_effc = 1f0); c.sv_effc < 0f0 && (c.sv_effc = 0f0)
    c.sv_effc == 0f0 && return stands
    effc = c.sv_effc
    for isiz in 1:WWPB_NSCL                                          # DO 22
        (p.l2d[isiz] == c.sv_minsc && minliv == -1) && (minliv = isiz)
        (p.l2d[isiz] == c.sv_maxsc && maxliv == -1) && (maxliv = isiz)
    end
    for istd in Int.(r.stands)
        (istd <= 0 || istd > length(stands) || !_stk(c, istd)) && continue
        st = stands[istd]
        sm = 0f0
        for ipc in 1:3, isc in c.sv_minsc:c.sv_maxsc, iag in 1:c.sv_maxage
            sm = sm + st.sdwp[ipc, isc, iag]
        end
        sm = sm * effc
        sm < c.sv_thrvol && continue
        for ipc in 1:3                                               # DO 50
            vremov = 0f0
            for isc in c.sv_minsc:c.sv_maxsc, iag in 1:c.sv_maxage
                remove = st.sdwp[ipc, isc, iag] * effc
                vremov = vremov + remove
                st.sdwp[ipc, isc, iag] = st.sdwp[ipc, isc, iag] - remove
            end
            bmslsh!(c, st, ipc, 1.0f0, vremov)
            st.volrem[2] = st.volrem[2] + vremov
        end
        # No live size class has the smallest dead-wood class of the card: bmsalv.f:117 starts at PBKILL(ISTD,-1), outside the
        # array; FVSjl starts at the first live class whose wood is in the card's range (docs/FVS_SOURCE_BUGS.md).
        minliv < 1 && (minliv = something(findfirst(>=(c.sv_minsc), @view p.l2d[1:WWPB_NSCL]), WWPB_NSCL + 1))
        for isiz in minliv:maxliv                                    # DO 52
            st.pbkill[isiz] = st.pbkill[isiz] * (1 - effc)
            st.allkll[isiz] = st.allkll[isiz] * (1 - effc)
        end
    end
    return done()
end

"""
    bmsmgt!(c, stands, iyr)

wwpb/bmsmgt.f — slash management (SLASHMGT, GP 315): the listed stands lose PSLREM(2) of their host
downed slash (DWPHOS(2,·)) and PSLREM(size) of the fresh downed pools DDWP(·,1).
"""
function bmsmgt!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p
    done() = (_bmt(c, "(' End BMSMGT: Year= ',I5)", iyr); stands)
    _bmt(c, "(' Begin BMSMGT: Year= ',I5)", iyr)
    r = gp_get2!(p.gp, 315, iyr)
    r === nothing && return done()
    n = min(length(r.prms), 7, 2); c.sm_prms[1:n] .= r.prms[1:n]
    c.sm_pslrem[1] = c.sm_prms[1]; c.sm_pslrem[2] = c.sm_prms[2]
    for istd in Int.(r.stands)
        (istd <= 0 || istd > length(stands) || !_stk(c, istd)) && continue
        st = stands[istd]
        for isc in 1:WWPB_MXDWHZ
            jsc = min(isc, WWPB_MXDWSZ)
            st.dwphos[2, isc] = st.dwphos[2, isc] * (1 - c.sm_pslrem[2])
            isc <= WWPB_MXDWSZ && (st.ddwp[isc, 1] = st.ddwp[isc, 1] * (1 - c.sm_pslrem[jsc]))
        end
    end
    return done()
end

"""
    bmfire!(c, st, istd, iyr)

wwpb/bmfire.f — prescribed/wild fire (QFIRE, GP 313; bmdrv.f:98). On the year's first stocked stand the
option is fetched (FMOIS = moisture class 1-4, PRMS(1) = years until the next fire). Per stand: SCORCH is
zeroed; the fuel model (8/9 by HABTYP, 10/12/13 by the downed-wood loads SMALL/LARGE — SAVEd sums that
bmfire never resets, so they accumulate over every stand and year: a faithful quirk) feeds the Rothermel
intensity (bmfint!); a fire that carries (FLAG(1)=0) burns the dead-wood pools and kills trees
(bmfmrt!). On the last stand the option is re-filed: the next fire PRMS(1) years on if any stand burned,
otherwise next year.
"""
function bmfire!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    _bmt(c, "(' Begin BMFIRE: Year= ',I5, 'Stand= ', I6)", iyr, istd)
    c.fi_icnt >= c.bmend && (c.fi_icnt = 0)                          # :96
    c.fi_icnt += 1
    if c.fi_icnt == 1
        c.fi_iyr1 = iyr
        c.fi_fmois = 0
        c.fi_fdone = false
        if _wwpb_gpget2!(c.fi_prms, p.gp, 313, c.fi_iyr1, 7)          # :107 (NPRMS=2)
            c.fi_iyr2 = c.fi_iyr1 + trunc(Int, c.fi_prms[1])
            c.fi_fmois = trunc(Int, c.fi_prms[2])
            _bmt(c, "(/' IN BMFIRE: IYR1=',I5,' FMOIS=',I4)", c.fi_iyr1, c.fi_fmois)
        end
    end
    fill!(st.scorch, 0f0)                                            # DO 203
    c.fi_fmois <= 0 && return st
    c.fc_nd = 3; c.fc_nl = 0
    mois = c.fc_mois
    if c.fi_fmois == 1
        mois[1, 1] = 0.04f0; mois[1, 2] = 0.05f0; mois[1, 3] = 0.05f0; mois[2, 1] = 0.7f0
        c.fc_atemp = 90; c.fc_fwind = 20.0f0 * 0.3f0
    elseif c.fi_fmois == 2
        mois[1, 1] = 0.08f0; mois[1, 2] = 0.08f0; mois[1, 3] = 0.1f0; mois[2, 1] = 1.1f0
        c.fc_atemp = 70; c.fc_fwind = 10.0f0 * 0.3f0
    elseif c.fi_fmois == 3
        mois[1, 1] = 0.12f0; mois[1, 2] = 0.12f0; mois[1, 3] = 0.14f0; mois[2, 1] = 1.5f0
        c.fc_atemp = 70; c.fc_fwind = 4.0f0 * 0.3f0
    elseif c.fi_fmois == 4
        mois[1, 1] = 0.16f0; mois[1, 2] = 0.16f0; mois[1, 3] = 0.18f0; mois[2, 1] = 1.5f0
        c.fc_atemp = 70; c.fc_fwind = 6.0f0 * 0.3f0
    end
    for iag in 1:5                                                   # DO 100 (SMALL/LARGE never reset)
        c.fi_small = c.fi_small + st.ddwp[1, iag]
        c.fi_large = trunc(c.fi_large + st.ddwp[2, iag])               # LARGE is not declared in bmfire.f: INTEGER, cut off at each addition
    end
    small = c.fi_small; large = c.fi_large
    fmd = st.habtyp <= 0 ? 8 : st.habtyp < 400 ? 9 : 8
    (small <= 6 && large > 15) && (fmd = 10)
    (small > 6 && small <= 15 && large <= 20) && (fmd = 10)
    (small > 6 && small <= 15 && large > 20) && (fmd = 12)
    (small > 15 && small <= 30 && large <= 25) && (fmd = 12)
    (small > 15 && small <= 30 && large > 25) && (fmd = 13)
    (small > 30 && large >= 30) && (fmd = 13)
    mps = c.fc_mps; fwg = c.fc_fwg
    if fmd == 8
        mps[1, 1] = 2000; mps[1, 2] = 109; mps[1, 3] = 30
        fwg[1, 1] = 0.069f0; fwg[1, 2] = 0.046f0; fwg[1, 3] = 0.115f0
        c.fc_depth = 0.2f0; c.fc_mext[1] = 0.3f0
    elseif fmd == 9
        mps[1, 1] = 2500; mps[1, 2] = 109; mps[1, 3] = 30
        fwg[1, 1] = 0.134f0; fwg[1, 2] = 0.019f0; fwg[1, 3] = 0.007f0
        c.fc_depth = 0.2f0; c.fc_mext[1] = 0.25f0
    elseif fmd == 10
        mps[1, 1] = 2000; mps[1, 2] = 109; mps[1, 3] = 30; mps[2, 1] = 1500
        fwg[1, 1] = 0.138f0; fwg[1, 2] = 0.092f0; fwg[1, 3] = 0.23f0
        mps[2, 1] = 0                       # bmfire.f:290 `MPS(2,1) = .092` — INTEGER MPS ⇒ 0 (typo for FWG)
        c.fc_depth = 1.0f0; c.fc_mext[1] = 0.25f0
        c.fc_nl = 1
    elseif fmd == 12
        mps[1, 1] = 1500; mps[1, 2] = 109; mps[1, 3] = 30
        fwg[1, 1] = 0.184f0; fwg[1, 2] = 0.644f0; fwg[1, 3] = 0.759f0
        c.fc_depth = 2.3f0; c.fc_mext[1] = 0.2f0
    elseif fmd == 13
        mps[1, 1] = 1500; mps[1, 2] = 109; mps[1, 3] = 30
        fwg[1, 1] = 0.322f0; fwg[1, 2] = 1.058f0; fwg[1, 3] = 1.288f0
        c.fc_depth = 3f0; c.fc_mext[1] = 0.25f0
    end
    byram, _flame = bmfint!(c, st)
    byram = byram / 60.0f0
    sh = (63.0f0 / (140.0f0 - Float32(c.fc_atemp))) * (powf(byram, 7.0f0 / 6.0f0) /
          powf(byram + powf(c.fc_fwind, 3.0f0), 0.5f0))
    if c.fc_flag[1] == 0
        c.fi_fdone = true
        smburn = (fmd == 10 || fmd == 12 || fmd == 13) ? 0.2f0 : 0.35f0
        lgburn = 0.5f0
        for iage in 1:5                                              # DO 1000
            st.ddwp[1, iage] = st.ddwp[1, iage] * smburn
            for i in 2:WWPB_MXDWSZ
                st.ddwp[i, iage] = st.ddwp[i, iage] * lgburn
            end
            for ipc in 1:3
                st.sdwp[ipc, 1, iage] = st.sdwp[ipc, 1, iage] * smburn
                for i in 2:(WWPB_MXDWHZ + 1)
                    st.sdwp[ipc, i, iage] = st.sdwp[ipc, i, iage] * lgburn
                end
            end
        end
        for ipc in 1:2, i in 1:WWPB_MXDWHZ                           # DO 2000
            st.dwphos[ipc, i] = st.dwphos[ipc, i] * lgburn
        end
        _bmt(c, "(' Begin BMFMRT: Stand = ', I8,' Year = ',I5)", istd, iyr)
        bmfmrt!(c, st, istd, iyr, sh, fmd)
        _bmt(c, "(' End BMFMRT: Stand = ', I8,' Year = ',I5)", istd, iyr)
    end
    if c.fi_icnt >= c.bmend && c.fi_fdone
        gp_add!(p.gp, c.fi_iyr2, 313, c.fi_prms[1:2], Int32[0])
        _bmt(c, "(/' IN BMFIRE: FIRE OCCURRED AND IS RESCHEDULED ','FOR ',I5)", c.fi_iyr2)
    elseif c.fi_icnt >= c.bmend
        gp_add!(p.gp, iyr + 1, 313, c.fi_prms[1:2], Int32[0])
        _bmt(c, "(/' IN BMFIRE: FIRE DID NOT OCCUR AND IS RESCHEDULED ','FOR NEXT YEAR:',I5)", iyr + 1)
    end
    _bmt(c, "(' End BMFIRE :  Year=',I5, ' Stand= ',I6)", iyr, istd)
    return st
end

"""
    bmfint!(c, st) -> (BYRAM, FLAME)

wwpb/bmfint.f — Rothermel/Albini fire intensity from the BMFCOM fuel model (MPS/FWG/DEPTH/MEXT/MOIS,
FWIND, slope SLP). Sets FLAG(1)=1 when the fine dead fuel is too wet to carry (MDCSA(1) ≤ 0), FLAG(2/3)
wind diagnostics, MEXT(2) live-fuel moisture of extinction. All single precision with glibc libm.
"""
function bmfint!(c::WwpbPpeCtx, st::WwpbStand)
    mps = c.fc_mps; fwg = c.fc_fwg; mois = c.fc_mois; mext = c.fc_mext
    tthet = st.slp > 1.0f0 ? st.slp / 100.0f0 : st.slp
    rhop = 32f0; lhv = 8000f0; stc = 0.0555f0; se = 0.01f0
    large1 = c.fc_nd; large2 = c.fc_nl
    ifines = (1, c.fc_nl > 0 ? 1 : 0)
    noclas = Float32[c.fc_nd, c.fc_nl]
    bulk = zeros(Float32, 2, 7); isize = zeros(Int, 2, 7)
    g = zeros(Float32, 2, 7); a = zeros(Float32, 2, 7); f = zeros(Float32, 2, 7)
    wo = zeros(Float32, 2, 7); qig = zeros(Float32, 2, 7); gs = zeros(Float32, 2, 7)
    ai = zeros(Float32, 2); mcsa = zeros(Float32, 2); bse = zeros(Float32, 2); sigma1 = zeros(Float32, 2)
    wo1 = zeros(Float32, 2); ir = zeros(Float32, 2); barns = zeros(Float32, 2); fx = zeros(Float32, 2)
    mdcsa = c.fn_mdcsa
    for i in 1:2, j in 1:7
        bulk[i, j] = fwg[i, j] / c.fc_depth
        isize[i, j] = j
    end
    byram = 0f0; sigma = 0f0; gamma = 0f0; lhv1 = 0f0
    c.fc_flag[1] = 0; c.fc_flag[2] = 0; c.fc_flag[3] = 0
    sum1 = 0f0; sum2 = 0f0; sum3 = 0f0; sum4 = 0f0
    for i in 1:2                                                     # DO 200: sort by MPS, descending
        jmax = trunc(Int, noclas[i])
        if jmax > 1
            for j in 1:(jmax - 1), k in 1:(jmax - j)
                ida = isize[i, k]; idb = isize[i, k + 1]
                if Float32(mps[i, ida]) < Float32(mps[i, idb])
                    isize[i, k + 1] = ida; isize[i, k] = idb
                end
            end
        end
    end
    for i in 1:2                                                     # DO 205: drop SAV < 16
        kmax = trunc(Int, noclas[i])
        kmax < 1 && continue
        for k in 1:kmax
            j = isize[i, k]
            if !(mps[i, j] >= 16)
                noclas[i] = Float32(k - 1); break
            end
        end
    end
    n1 = trunc(Int, noclas[1]); n2 = trunc(Int, noclas[2])
    noclas[1] = Float32(min(large1, n1)); noclas[2] = Float32(min(large2, n2))
    for i in 1:2                                                     # DO 300
        kmin = ifines[i]; kmax = trunc(Int, noclas[i])
        if kmax != 0 && kmin <= kmax
            for k in kmin:kmax
                j = isize[i, k]
                gs[i, j] = Float32(mps[i, j]) / rhop
                a[i, j] = fwg[i, j] * gs[i, j]
                gs[i, j] = expf(-138.0f0 / (Float32(mps[i, j]) + 1f-9))
                ai[i] = ai[i] + a[i, j]
                wo[i, j] = fwg[i, j] * (1 - stc)
            end
            for k in kmin:kmax
                j = isize[i, k]
                ai[i] != 0 && (f[i, j] = a[i, j] / ai[i])
            end
        end
    end
    at = ai[1] + ai[2]
    fx[1] = ai[1] / (at + 1f-9)
    fx[2] = 1 - fx[1]
    fined = 0f0; finel = 0f0; wdfmn = 0f0; findm = 0f0
    for i in 1:2                                                     # DO 400
        n = ifines[i]; jm = trunc(Int, noclas[i])
        (jm > 0 && n <= jm) || continue
        for j in n:jm
            jj = isize[i, j]
            sa = Float32(mps[i, jj])
            if i == 1
                ep = sa != 0 ? expf(-138.0f0 / sa) : 0f0
                wtfac = fwg[i, jj] * ep
                wmfac = wtfac * mois[i, jj]
                fined = fined + wtfac
                wdfmn = wdfmn + wmfac
            else
                ep = sa != 0 ? expf(-500.0f0 / sa) : 0f0
                finel = finel + fwg[i, jj] * ep
            end
        end
        (i == 1 && fined != 0) && (findm = wdfmn / fined)
    end
    if finel != 0.0f0
        factor = fined / finel
        xmoisl = 2.9f0 * factor * (1 - findm / (mext[1] + 1f-9)) - 0.226f0
        xmoisl < mext[1] && (xmoisl = mext[1])
    else
        xmoisl = 100f0
    end
    mext[2] = xmoisl
    for i in 1:2                                                     # DO 500
        aa1 = 0f0; aa2 = 0f0; aa3 = 0f0; aa4 = 0f0; aa5 = 0f0
        jm = trunc(Int, noclas[i]); n = ifines[i]
        (jm != 0 && n <= jm) || continue
        for k in n:jm
            j = isize[i, k]
            ax = f[i, j]; sigm = Float32(mps[i, j])
            if sigm < 48.0f0
                aa5 += a[i, j]
            elseif sigm < 96.0f0
                aa4 += a[i, j]
            elseif sigm < 192.0f0
                aa3 += a[i, j]
            elseif sigm < 1200.0f0
                aa2 += a[i, j]
            else
                aa1 += a[i, j]
            end
            qig[i, j] = 250.0f0 + 1116.0f0 * mois[i, j]
            mcsa[i] = mcsa[i] + ax * mois[i, j]
            bse[i] = bse[i] + ax * se
            sigma1[i] = sigma1[i] + ax * Float32(mps[i, j])
            lhv1 = lhv1 + ax * lhv
            sum4 = sum4 + bulk[i, j] * fwg[i, j]
            sum1 = sum1 + fwg[i, j]
            sum2 = sum2 + fwg[i, j] / rhop
            sum3 = sum3 + fx[i] * f[i, j] * qig[i, j] * gs[i, j]
        end
        for k in n:jm
            j = isize[i, k]
            sigm = Float32(mps[i, j])
            ai[i] != 0.0f0 && (ai[i] = ai[i] + 1f-9)                 # :265 (re-added per class)
            g[i, j] = (sigm < 48.0f0 ? aa5 : sigm < 96.0f0 ? aa4 : sigm < 192.0f0 ? aa3 :
                       sigm < 1200.0f0 ? aa2 : aa1) / ai[i]
            wo1[i] = wo1[i] + g[i, j] * wo[i, j]
        end
        beta = mcsa[i] / (mext[i] + 1f-9)
        mdcsa[i] = 1 - beta * (2.59f0 - beta * (5.11f0 - beta * 3.52f0))
        mext[i] < mcsa[i] && (mdcsa[i] = 0f0)
        bse[i] != 0.0f0 && (barns[i] = 0.174f0 / powf(bse[i], 0.19f0))
        barns[i] > 1.0f0 && (barns[i] = 1.0f0)
        sigma = sigma + fx[i] * sigma1[i]
        ir[i] = wo1[i] * lhv1 * mdcsa[i] * barns[i]
    end
    mdcsa[1] <= 0.0f0 && (c.fc_flag[1] = 1)
    if mdcsa[1] > 0.0f0
        rhop1 = sum4 / (sum1 + 1f-9)
        beta1 = sum2 * rhop1 / (sum1 + 1f-9)
        sigma == 0.0f0 && (sigma = 1f-9)
        best = 3.348f0 / powf(sigma, 0.8189f0)
        rat = beta1 / (best + 1f-9)
        a1 = 133.0f0 / powf(sigma, 0.7913f0)
        v = powf(sigma, 1.5f0)
        gamma = (v * powf(rat, a1) * expf(a1 * (1 - rat))) / (495.0f0 + 0.0594f0 * v)
        ir[1] = gamma * ir[1]; ir[2] = gamma * ir[2]
        xir = ir[1] + ir[2]
        rhobqig = rhop1 * sum3
        b = (0.792f0 + 0.681f0 * sqrt(sigma)) * (0.1f0 + beta1)
        xio = (xir * expf(b)) / (192.0f0 + 0.2595f0 * sigma)
        beta1 != 0.0f0 && (c.fn_phis = 5.275f0 * tthet * tthet / powf(beta1, 0.3f0))
        xm1 = 0.02526f0 * powf(sigma, 0.54f0)
        xn1 = 0.715f0 * expf(-0.000359f0 * sigma)
        c1 = 7.47f0 * expf(-0.133f0 * powf(sigma, 0.55f0))
        rat != 0.0f0 && (c1 = c1 / powf(rat, xn1))
        wmax = 0.9f0 * xir
        w = c.fc_fwind * 88.0f0
        phiw = c1 * powf(w, xm1)
        r = xio * (1.0f0 + c.fn_phis + phiw) / (rhobqig + 1f-9)
        byram = xir * r * 384.0f0 / sigma
        (w != 0.0f0 && sigma < 175.0f0) && (c.fc_flag[3] = 1)
        w > wmax && (c.fc_flag[2] = 1)
    end
    flame = 0.45f0 * powf(byram / 60.0f0, 0.46f0)
    return byram, flame
end

"""
    bmfmrt!(c, st, istd, iyr, sh, fmd)

wwpb/bmfmrt.f — fire mortality from scorch height SH: crown-scorch % by class, PMORT by the Ryan-Reinhardt
bark-thickness model (ISPH=10: the Peterson/Arbaugh ponderosa-pine logistic); OAKILL += PMORT, the beetle
ledgers PBKILL/ALLKLL are cut by the survivors, killed trees enter DWPHOS/SDWP, SCORCH = 1−PMORT where the
(last computed) CSLP > 25. Faithful quirks: the dummy FM is implicitly REAL while BMFIRE passes the INTEGER
fuel model, so `FM .NE. 1/8/9` always holds (a denormal) ⇒ every tree ≤ 1" DBH dies; PMORT, CSLP, ILS, IHS
are static locals (classes with no trees reuse the last stand's PMORT).
"""
function bmfmrt!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer, sh::Float32, fmd::Integer)
    p = c.p
    upsiz = p.upsiz
    fm = reinterpret(Float32, Int32(fmd))         # INTEGER actual read through a REAL dummy
    pmort = c.fm_pmort
    dbh = zeros(Float32, WWPB_NSCL)
    dbh[1] = Float32(upsiz[1]) / 2.0f0
    for isiz in 2:WWPB_NSCL
        dbh[isiz] = Float32(upsiz[isiz-1]) + (Float32(upsiz[isiz]) - Float32(upsiz[isiz-1])) / 2.0f0
    end
    seas = -1f0
    _bth(isp, d) = isp == 1 ? 0.054f0 + 0.025f0 * d : isp == 2 ? -0.045f0 + 0.0629f0 * d :
                   isp == 3 ? 0.065f0 * d : isp == 4 ? 0.043f0 * d : isp == 5 ? 0.022f0 + 0.043f0 * d :
                   isp == 6 ? -0.152f0 + 0.021f0 * d : isp == 7 ? 0.0271f0 + 0.0143f0 * d :
                   isp == 8 ? 0.126f0 + 0.025f0 * d : isp == 9 ? 0.015f0 * d :
                   isp == 10 ? -0.0376f0 + 0.0584f0 * d : 0.0271f0 + 0.022f0 * d
    _bth1(isp) = isp == 1 ? 0.054f0 + 0.025f0 : isp == 2 ? -0.045f0 + 0.0629f0 : isp == 3 ? 0.065f0 :
                 isp == 4 ? 0.043f0 : isp == 5 ? 0.022f0 + 0.043f0 : isp == 6 ? -0.152f0 + 0.021f0 :
                 isp == 7 ? 0.0271f0 + 0.0143f0 : isp == 8 ? 0.126f0 + 0.025f0 : isp == 9 ? 0.015f0 :
                 isp == 10 ? -0.0376f0 + 0.0584f0 : 0.0271f0 + 0.022f0
    for ityp in 1:2, isiz in 1:WWPB_NSCL                             # DO 100 / 110
        st.tree[isiz, ityp] > 0.0f0 || continue
        isp = st.isph[ityp]
        crl = st.hts[isiz, ityp] * (st.crs[isiz, ityp] / 100.0f0)
        sl = sh - (st.hts[isiz, ityp] - crl)
        sl < 0.0f0 && (sl = 0.0f0)
        sl > crl && (sl = crl)
        c.fm_cslp = 100.0f0 * (sl / crl)
        cslp = c.fm_cslp
        if dbh[isiz] > 1.0f0
            if isp == 10
                if cslp < 90.0f0
                    c.fm_ils = 1; c.fm_ihs = 0
                elseif cslp < 100.0f0
                    c.fm_ils = 0; c.fm_ihs = 1
                elseif cslp == 100.0f0
                    c.fm_ils = -1; c.fm_ihs = -1
                end
                d = dbh[isiz] <= 4.5f0 ? 3f0 : dbh[isiz] <= 7.5f0 ? 6f0 : dbh[isiz] <= 10.5f0 ? 9f0 : 12f0
                pmort[isiz, ityp] = 1.0f0 / (1 + expf(-1.16f0 + 1.04f0 * seas + 1.94f0 * Float32(c.fm_ils) -
                                     0.12f0 * Float32(c.fm_ihs) + 0.14f0 * 2.54f0 * d))
            else
                c.fm_cslp = 100.0f0 * (sl * (2.0f0 * crl - sl) / (crl * crl))
                cslp = c.fm_cslp
                bth = _bth(isp, dbh[isiz])
                x = expf(-1.941f0 + 6.316f0 * (1 - expf(-bth)) - 0.000535f0 * cslp * cslp)
                pmort[isiz, ityp] = 1 / (1 + x)
            end
        else
            if cslp > 50 || (fm != 1f0 && fm != 8f0 && fm != 9f0) || st.hts[isiz, ityp] < 3
                pmort[isiz, ityp] = 1.0f0
            else
                if isp == 10
                    p1 = 1.0f0 / (1.0f0 + expf(-1.16f0 + 1.04f0 * seas + 1.94f0 + 0.14f0 * 2.54f0 * 3.0f0))
                else
                    p1 = 1.0f0 / (1.0f0 + expf(-1.941f0 + 6.316f0 * (1.0f0 - expf(-_bth1(isp))) -
                                               0.000535f0 * cslp * cslp))
                end
                h1 = 6.0f0
                pmort[isiz, ityp] = p1 + (1.0f0 - p1) * (1.0f0 - (st.hts[isiz, ityp] - 3.0f0) / (h1 - 3.0f0))
                pmort[isiz, ityp] < 0.0f0 && (pmort[isiz, ityp] = 0.0f0)
            end
        end
    end
    for ityp in 1:2, isiz in 1:WWPB_NSCL                             # DO 200 / 210
        st.oakill[isiz, ityp] = st.oakill[isiz, ityp] + pmort[isiz, ityp]
        if ityp == 1
            st.pbkill[isiz] = st.pbkill[isiz] * (1 - pmort[isiz, 1])
            st.allkll[isiz] = st.allkll[isiz] * (1 - pmort[isiz, 1])
        end
        j = Int(p.l2d[isiz])
        (ityp == 1 && j > 0) && (st.dwphos[1, j] = st.dwphos[1, j] + pmort[isiz, ityp] * st.tree[isiz, ityp])
        j = j + 1
        jj = max(Int(st.iqptyp[ityp]), 1)                            # 0 = never set: bmfmrt.f:203 writes outside SDWP
        add = pmort[isiz, ityp] * st.tree[isiz, ityp] * st.tvol[isiz, ityp]
        st.sdwp[jj, j, 1] = st.sdwp[jj, j, 1] + add
        (ityp == 1 && c.fm_cslp > 25.0f0) && (st.scorch[isiz] = 1.0f0 - pmort[isiz, ityp])
    end
    return st
end

# ---------------------------------------------------------------------------------------------------------
# gfortran Fw.d edit descriptor for a REAL: the exact binary value rounded to d decimals (an exact tie goes
# to even: 0.125 -> 0.12, 0.375 -> 0.38, as gfortran-16 prints them), a leading "0" only when it fits, a "-" kept on negatives that round to zero, '*'×w on overflow.
function _fortran_f(x::Real, w::Int, d::Int)
    xf = Float32(x)
    isnan(xf) && return lpad("NaN", w)
    if isinf(xf)
        s = w >= 8 ? "Infinity" : "Inf"
        xf < 0 && (s = "-" * s)
        return length(s) <= w ? lpad(s, w) : "*"^w
    end
    v = round(BigInt, abs(Rational{BigInt}(xf)) * big(10)^d, RoundNearest)  # exact; ties to even
    digs = string(v)
    if d > 0
        digs = lpad(digs, d + 1, '0')
        s = digs[1:end-d] * "." * digs[end-d+1:end]
    else
        s = digs * "."
    end
    signbit(xf) && (s = "-" * s)
    if length(s) > w
        s2 = replace(s, r"^(-?)0\." => s"\1.")
        s = s2
    end
    return length(s) <= w ? lpad(s, w) : "*"^w
end
_fortran_i(x::Integer, w::Int) = (s = string(x); length(s) <= w ? lpad(s, w) : "*"^w)

"""
    bmout!(c, st, istd, iyr)

wwpb/bmout.f — per-stand output step (bmdrv.f:179, every stocked stand every year): with BMOUT/BMTOTALS
(LBMLPY ⇒ `<keyfile>.bml`, LBMCYC ⇒ `<keyfile>.bmc`) it accumulates the year's stand statistics; once all
BMEND stocked stands are in, the acre-weighted landscape averages go to .bml (one line per year), and at
each master cycle's last year one .bmc line per stand carries the cycle-begin state and the cycle's kills,
sanitation and salvage. The tables of one stand (BMIN: MAINOUT, TREEOUT, BKPOUT, VOLOUT) go to .bmm, .bmt, .bmb and .bmv
in the years IBEG, IBEG + ISTP, … IEND of the stand (`bo_req`). Faithful quirks: the JCNT reset zeroes an undeclared `w_SPCL`, so the COMMON
`w_SPCLT` (landscape #SPCL) accumulates over the whole run; REMBKP is never in COMMON (0); BKPOUT tests its years with
ISTP(3,1), the first stand's step; the other three tables are skipped in their last year when none of them reaches further and
neither BMOUT nor BMTOTALS is given (`IYEAR .LT. IEND` before the sums, `.GT.` before the tables).
"""
function bmout!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    due(k, step = get(c.bo_req, (k, Int(istd)), (-1, -1, -1))[3]) = begin
        b, e, _ = get(c.bo_req, (k, Int(istd)), (-1, -1, -1))
        iyr <= e && (iyr == b || rem(iyr - b, step) == 0)
    end
    trq(k, f, u) = _bmt(c, f, get(c.bo_req, (k, Int(istd)), istd > c.bmend ? (0, 0, 0) : (-1, -1, -1))..., u, istd)      # :634, :705, :766, :830
    if !(p.lbmlpy || p.lbmcyc) && !any(k -> iyr < get(c.bo_req, (k, Int(istd)), (-1, -1, -1))[2] && due(k), (1, 2, 4))      # :180-196 → 800
        trq(3, "(' IN BMOUT--BKPOUT: IBEG=',I5,' IEND=',I5,' ISTP=',I5,' JBMBKP UNIT # =',I3,' BM STAND INDEX=',I5)", 28)
        due(3, get(c.bo_req, (3, 1), (-1, -1, -1))[3]) && _bmout_bkp(c, st, istd, iyr)
        return st
    end
    sc = zeros(Float32, WWPB_NSCL, 7)                               # TPA_SC TPAH_SC TPAKLL SPCL_TRE TVOL_SC HVOL_SC VOLK_SC
    msba = p.msba
    bak_yr = 0f0; tpa_yr = 0f0; tpak_yr = 0f0; vol_yr = 0f0; volh_yr = 0f0; volk_yr = 0f0
    ba_sp = 0f0; spcl_tpa = 0f0; sanbarem = 0f0; sanitrem = 0f0; ips_slsh = 0f0
    for isiz in 1:WWPB_NSCL                                         # DO 20
        tpakll = st.pbkill[isiz] + st.allkll[isiz]
        prophkld = st.tree[isiz, 1] > 1f-6 ? tpakll / st.tree[isiz, 1] : 0f0
        bak_sc = st.bah[isiz] * prophkld
        tpa_sc = st.tree[isiz, 1] + st.tree[isiz, 2]
        tvol_sc = st.tvol[isiz, 1] * st.tree[isiz, 1] + st.tvol[isiz, 2] * st.tree[isiz, 2]
        hvol_sc = st.tvol[isiz, 1] * st.tree[isiz, 1]
        volk_sc = tpakll * st.tvol[isiz, 1]
        spcl_tre = st.spclt[isiz, 1] * st.tree[isiz, 1]
        sc[isiz, :] .= (tpa_sc, st.tree[isiz, 1], tpakll, spcl_tre, tvol_sc, hvol_sc, volk_sc)
        bak_yr += bak_sc; tpa_yr += tpa_sc; tpak_yr += tpakll
        vol_yr += tvol_sc; volh_yr += hvol_sc; volk_yr += volk_sc
        ba_sp = ba_sp + st.tree[isiz, 1] * msba[isiz] * st.spclt[isiz, 1]
        spcl_tpa += spcl_tre
        sanbarem = sanbarem + st.aarems[isiz] * msba[isiz]
        sanitrem += st.aarems[isiz]
    end
    for j in 1:2, k in 1:WWPB_MXDWHZ                                # DO 300
        ips_slsh += st.dwphos[j, k]
    end
    cb = view(c.bo_cb, :, istd)
    # BKPA(MXSTND) is written by BMATCT at the list positions 1..BMSTND only; BMOUT reads it at SINDX
    bkpa = (c.ls === nothing || istd > length(c.ls.bkpa)) ? 0f0 : c.ls.bkpa[istd]
    if p.lbmcyc
        if iyr == c.miy[c.micyc - 1]
            cb[1] = bkpa; cb[2] = st.grfstd; cb[3] = st.bastd; cb[4] = st.bah[WWPB_NSCL+1]
            cb[5] = st.tree[WWPB_NSCL+1, 1] + st.tree[WWPB_NSCL+1, 2]; cb[6] = st.tree[WWPB_NSCL+1, 1]
            cb[7] = vol_yr; cb[8] = volh_yr; cb[9] = ips_slsh
            cb[10:16] .= 0f0
        end
        cb[10] += bak_yr; cb[11] += tpak_yr; cb[12] += volk_yr; cb[13] += sanbarem
        cb[14] += st.sremov; cb[15] += st.volrem[1]; cb[16] += st.volrem[2]
    end
    if p.lbmlpy                                                     # 400
        w = c.bo_w; ls = c.bo_ls
        c.bo_jcnt >= c.bmend && (c.bo_jcnt = 0)
        if c.bo_jcnt == 0
            for k in 1:20
                k == 13 && continue        # `w_SPCL = 0.0` (an undeclared local) — COMMON w_SPCLT is never reset
                w[k] = 0f0
            end
            fill!(ls, 0f0)
        end
        c.bo_jcnt += 1
        acres = c.sarea[istd]; acres <= 0f0 && (acres = 1.0f0)
        w[1] += st.oldbkp * acres; w[2] += st.grfstd * acres; w[3] += st.bastd * acres
        w[4] += st.bah[WWPB_NSCL+1] * acres; w[5] += bak_yr * acres; w[6] += tpa_yr * acres
        w[7] += st.tree[WWPB_NSCL+1, 1] * acres; w[8] += tpak_yr * acres; w[9] += vol_yr * acres
        w[10] += volh_yr * acres; w[11] += volk_yr * acres; w[12] += ba_sp * acres
        w[13] += spcl_tpa * acres; w[14] += ips_slsh * acres
        if st.sremov > 0
            w[15] += acres; w[16] += sanbarem * acres; w[17] += st.sremov * acres; w[18] += st.volrem[1] * acres
        end
        if st.volrem[2] > 0
            w[19] += acres; w[20] += st.volrem[2] * acres
        end
        if c.bo_jcnt >= c.bmend
            stk = c.stkacr
            for k in 1:14
                ls[k] = w[k] / stk
            end
            if w[15] > 0
                ls[15] = w[16] / w[15]; ls[16] = w[17] / w[15]; ls[17] = w[18] / w[15]
            end
            w[19] > 0 && (ls[18] = w[20] / w[19])
            io = c.bml
            if !c.lprhdbml
                print(io, " YEAR     BKP   RV    BA   BAH   BAK    TPA   TPAH   TPAK  TOTVOL    VOLH  VOLKLD BASPCL ",
                      " #SPCL IPSSLSH BASAN TPASAN  VOLSAN SANACRE  VOLSAL SALACRE STKACRE\n")
                c.lprhdbml = true
            end
            F = _fortran_f
            print(io, " ", _fortran_i(iyr, 4), " ", F(ls[1], 7, 3), " ", F(ls[2], 4, 2),
                  " ", F(ls[3], 5, 1), " ", F(ls[4], 5, 1), " ", F(ls[5], 5, 1),
                  " ", F(ls[6], 6, 1), " ", F(ls[7], 6, 1), " ", F(ls[8], 6, 1),
                  " ", F(ls[9], 7, 1), " ", F(ls[10], 7, 1), " ", F(ls[11], 7, 1),
                  " ", F(ls[12], 6, 2), " ", F(ls[13], 6, 2), " ", F(ls[14], 7, 2),
                  " ", F(ls[15], 5, 1), " ", F(ls[16], 6, 2), " ", F(ls[17], 7, 2), " ", F(w[15], 7, 1),
                  " ", F(ls[18], 7, 2), " ", F(w[19], 7, 1), " ", F(stk, 7, 1), "\n")
        end
    end
    if iyr == c.miy[c.micyc] - 1 && p.lbmcyc                        # 500
        acres = c.sarea[istd]; acres <= 0f0 && (acres = 1.0f0)
        io = c.bmc
        if !c.lprhdbmc
            print(io, " YR_B YR_E STAND ID                     BKP  RV    BA   BAH   BAK    TPA   TPAH   TPAK  TOTVOL ",
                  "   VOLH  VOLKLD IPSSLSH BASAN TPASAN  VOLSAN  VOLSAL TOTACRE\n")
            c.lprhdbmc = true
        end
        F = _fortran_f
        print(io, " ", _fortran_i(c.miy[c.micyc - 1], 4), " ", _fortran_i(iyr, 4), " ", (istd <= length(p.bmstds) ? rpad(p.bmstds[istd], 26)[1:26] : "\0"^26),
              F(cb[1], 6, 2), " ", F(cb[2], 3, 1), " ", F(cb[3], 5, 1), " ", F(cb[4], 5, 1), " ", F(cb[10], 5, 1),
              " ", F(cb[5], 6, 1), " ", F(cb[6], 6, 1), " ", F(cb[11], 6, 1),
              " ", F(cb[7], 7, 1), " ", F(cb[8], 7, 1), " ", F(cb[12], 7, 1), " ", F(cb[9], 7, 2),
              " ", F(cb[13], 5, 1), " ", F(cb[14], 6, 2), " ", F(cb[15], 7, 2), " ", F(cb[16], 7, 2),
              " ", F(acres, 6, 1), "\n")
    end
    id = istd <= length(p.bmstds) ? rpad(p.bmstds[istd], 26)[1:26] : "\0"^26; y = Int(iyr); hd(k) = c.bo_hd[k] || (c.bo_hd[k] = true; false)
    db!(k, r) = c.db === nothing ? false : c.db(k, Int(istd), y, r)
    trq(1, "(' IN BMOUT--MAINOUT: IBEG=',I5,' IEND=',I5,' ISTP=',I5,'JBMAIN UNIT # =',I3,'FOR BM STAND INDEX=',I5)", 26)
    if due(1) && !db!(1, (PreDispBKP = st.oldbkp, PostDispBKP = bkpa, StandRV = st.grfstd, StandBA = st.bastd, BAH = st.bah[WWPB_NSCL+1], BA_BtlKld = bak_yr,
                          TPA = tpa_yr, TPAH = st.tree[WWPB_NSCL+1, 1], TPA_BtlKld = tpak_yr, StandVol = vol_yr, VolHost = volh_yr, VolBtlKld = volk_yr,
                          BA_Special = ba_sp, Ips_Slash = ips_slsh, BA_San_Remv = sanbarem, BKP_San_Remv = 0f0, TPA_SanRemvLv = sanitrem,
                          TPA_SanRemLvDd = st.sremov, VolRemSan = st.volrem[1], VolRemSalv = st.volrem[2]))
                                                                    # MAINOUT (ACRES keeps the value of an earlier call when BMTOTALS is off: the stand's own is printed)
        a = c.sarea[istd]; a <= 0f0 && (a = 1f0)
        io = c.bo_tab[1]
        hd(1) || ffmt(io, "(1X,'STAND ID                   YEAR   BKP1   BKP2 ',' RV     BA   BAH   BAK    TPA   TPAH   TPAK ',' TOTVOL    VOLH  VOLKLD SP_BA  #SPCL  IPSLSH BASAN',' TRSAN1 TRSAN2  VOLSAN  VOLSAL REMBKP  ACRES')")
        ffmt(io, "(1X,A26,1X,I4,2(1X,F6.2),1X,F3.1,1X,3(1X,F5.1),3(1X,F6.1),3(1X,F7.1),1X,F5.1,1X,F6.1,1X,F7.2,1X,F5.1,2(1X,F6.2),2(1X,F7.2),1X,F6.2,1X,F6.1)",
             id, y, st.oldbkp, bkpa, st.grfstd, st.bastd, st.bah[WWPB_NSCL+1], bak_yr, tpa_yr, st.tree[WWPB_NSCL+1, 1], tpak_yr, vol_yr, volh_yr,
             volk_yr, ba_sp, spcl_tpa, ips_slsh, sanbarem, sanitrem, st.sremov, st.volrem[1], st.volrem[2], 0f0, a)
    end
    trq(2, "(' IN BMOUT--TREEOUT: IBEG=',I5,' IEND=',I5,' ISTP=',I5,' JBMTRE UNIT # =',I3,' BM STAND INDEX=',I5)", 27)
    if due(2) && !db!(2, (tpa_sc = sc[:, 1], host_sc = sc[:, 2], tkld_sc = sc[:, 3], spcl_sc = sc[:, 4], san_sc = st.aarems[1:WWPB_NSCL]))     # TREEOUT
        io = c.bo_tab[2]
        hd(2) || ffmt(io, "(1X,'STAND ID                   YEAR   TPA_1   TPA_2 ',' TPA_3  TPA_4  TPA_5  TPA_6  TPA_7  TPA_8  TPA_9 TPA_10 '," *
            "'  TPAH1   TPAH2  TPAH3  TPAH4  TPAH5  TPAH6  TPAH7  TPAH8 ',' TPAH9 TPAH10   TPAK1   TPAK2  TPAK3  TPAK4  TPAK5  TPAK6 '," *
            "' TPAK7  TPAK8  TPAK9 TPAK10   SPCL1   SPCL2  SPCL2  SPCL4 ',' SPCL5  SPCL6  SPCL7  SPCL8  SPCL9 SPCL10    SAN1    SAN2 '," *
            "'  SAN3   SAN4   SAN5   SAN6   SAN7   SAN8   SAN9  SAN10')")
        ffmt(io, "(1X,A26,1X,I4,5(2(1X,F7.2),8(1X,F6.2)))", id, y, sc[:, 1:4], st.aarems[1:WWPB_NSCL])
    end
    trq(4, "(' IN BMOUT--VOLOUT: IBEG=',I5,' IEND=',I5,' ISTP=',I5,' JBMVOL UNIT #=',I3,'BM STAND INDEX=',I5)", 30)
    if due(4) && !db!(4, (tvol_sc = sc[:, 5], hvol_sc = sc[:, 6], volk_sc = sc[:, 7]))     # VOLOUT
        io = c.bo_tab[4]
        hd(4) || ffmt(io, "(1X,'STAND ID                   YEAR   TV_SC1   TV_SC2','   TV_SC3   TV_SC4   TV_SC5   TV_SC6   TV_SC7   TV_SC8   TV_SC9'," *
            "'    TV_10   HV_SC1   HV_SC2   HV_SC3   HV_SC4   HV_SC5   HV_SC6','   HV_SC7   HV_SC8   HV_SC9    HV_10   VK_SC1   VK_SC2   VK_SC3'," *
            "'   VK_SC4   VK_SC5   VK_SC6   VK_SC7   VK_SC8   VK_SC9    VK_10')")
        ffmt(io, "(1X,A26,1X,I4,30(1X,F8.2))", id, y, sc[:, 5:7])
    end
    trq(3, "(' IN BMOUT--BKPOUT: IBEG=',I5,' IEND=',I5,' ISTP=',I5,' JBMBKP UNIT # =',I3,' BM STAND INDEX=',I5)", 28)
    due(3, get(c.bo_req, (3, 1), (-1, -1, -1))[3]) && _bmout_bkp(c, st, istd, iyr)
    return st
end
# The BKPOUT table of bmout.f.
function _bmout_bkp(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p; ls = c.ls; io = c.bo_tab[3]
    has = ls !== nothing && istd <= length(ls.bkpa); g(m) = has ? m[1, istd] : 0f0
    bkpa, bkps = has ? (ls.bkpa[istd], ls.bkps[istd]) : (0f0, 0f0)
    out = g(ls === nothing ? zeros(Float32, 1, 0) : ls.bkpout); inn = g(ls === nothing ? zeros(Float32, 1, 0) : ls.bkpin); self = g(ls === nothing ? zeros(Float32, 1, 0) : ls.selfbkp)
    to_ls = st.oldbkp - out - self; frm_ls = (bkpa / bkps) - inn - self
    (c.db !== nothing && c.db(3, Int(istd), Int(iyr), (PreDispBKP = st.oldbkp, PostDispBKP = bkpa, flux = (self, to_ls, frm_ls, inn, out, bkps), StandRV = st.grfstd,
                                                       bkp_strp = st.final[1], bkp_strp_sc = st.final[2], bkp_dvrv = st.dvrv, bkp_fastk = st.fastk))) && return
    if !c.bo_hd[3]
        ffmt(io, "(1X,'STAND ID                   YEAR  BKP1  BKP2',' BSTAY TO_LS FRMLS FRMOW TO_OW %SRV BSTRP SC BREMV   RV'," *
            "'  RV1  RV2  RV3  RV4  RV5  RV6  RV7  RV8  RV9',' TKlFst BAKFs VolKFs')")
        c.bo_hd[3] = true
    end
    ffmt(io, "(1X,A26,1X,I4,7(1X,F5.2),1x,F4.2,1X,F5.1,1X,I2,1X,F5.2,1X,F4.2,9(1X,F4.2),1X,F6.2,1X,F5.1,1X,F6.1)",
         istd <= length(p.bmstds) ? rpad(p.bmstds[istd], 26)[1:26] : "\0"^26, Int(iyr), st.oldbkp, bkpa, self, to_ls,
         frm_ls, inn, out, bkps, st.final[1], trunc(Int, st.final[2]), 0f0, st.grfstd, st.dvrv[1:9], st.fastk[1], st.fastk[3], st.fastk[2])
    return
end

# ---------------------------------------------------------------------------------------------------------
"""
    bmdrv_ppe_year!(c, stands, iyr)

One year of wwpb/bmdrv.f (DO 30 body) on the PPE landscape state: the landscape routines (BMPHER, BMAPH,
BMPSTC, BMSALV, BMSANI, BMSMGT, BMDRGT), the DO-40 pass over the stocked stands (BMCWIN, BMLITE, BMFIRE,
BMOBB, BMDFOL, BMQMRT, fast BMMORT, BMCGRF, BMCBKP, BMCNUM), the dispersal BMATCT, and the DO-45 pass (BMIPS
when PBSPEC=3 or IPSON, BMISTD unless PBSPEC=3, BMOUT, slow BMMORT, BMAGDW). `stands[i]` is the BM stand
of BMSDIX index i; stand i is skipped when `c.stock[i]` is false.
"""
function bmdrv_ppe_year!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p
    bmpher!(c, stands, iyr); bmaph!(c, stands, iyr); bmpstc!(c, stands, iyr)
    bmsalv!(c, stands, iyr); bmsani!(c, stands, iyr); bmsmgt!(c, stands, iyr)
    bmdrgt!(c, stands, iyr)
    nstd = Int(p.bmstnd)
    # the DO 40 / DO 45 routines get SINDX = BMSDIX(ISTD) (the PPE stand number) while STOCK is indexed by
    # the DISPERSE-list position ISTD (bmdrv.f:90-92, 158-160); BMSDIT/BMKILL index BM arrays by that
    # position (OPBISR). The two agree when DISPERSE lists every PPE stand (the normal layout).
    for i in 1:nstd                                                  # DO 40
        c.stock[i] || continue
        k = Int(c.bmsdix[i]); st = stands[k]
        bmcwin!(c, st, k, iyr); bmlite!(c, st, k, iyr); bmfire!(c, st, k, iyr)
        bmobb!(c, st, k, iyr); bmdfol!(c, st, k, iyr); bmqmrt!(c, st, k, iyr)
        bmmortf_ppe!(c, st, k, iyr)
        bmcgrf_ppe!(c, st, k, iyr); bmcbkp_ppe!(c, st, k, iyr); bmcnum_ppe!(c, st, k, iyr)
    end
    bmatct_ppe!(c, stands, iyr)
    for i in 1:nstd                                                  # DO 45
        c.stock[i] || continue
        k = Int(c.bmsdix[i]); st = stands[k]
        (p.pbspec == 3 || p.ipson) && bmips!(c, st, k, iyr)
        p.pbspec != 3 && bmistd_ppe!(c, st, k, iyr)
        bmout!(c, st, k, iyr)
        bmmorts_ppe!(c, st, k, iyr)
        bmagdw!(c, st, k, iyr)
    end
    return stands
end

# bmdrv.f DO 10 / DO 20: the master cycle's sanitation/salvage ledgers and the cycle-start host TPA
function bmdrv_ppe_reset!(c::WwpbPpeCtx, stands::Vector{WwpbStand})
    for i in 1:Int(c.p.bmstnd)
        st = stands[i]
        st.cvolrem[1] = 0f0; st.cvolrem[2] = 0f0; st.sremov = 0f0; st.mylsts = 0
        for k in 1:(WWPB_NSCL + 1)
            st.atreei[k] = st.tree[k, 1]; st.arems[k] = 0f0
        end
    end
    return stands
end

"""
    bmdrv_ppe!(c, stands)

wwpb/bmdrv.f for one master cycle: when dispersal is on (LBMSPR, IBMYR1 > 0 — set by bmsetp!), reset the
cycle's sanitation/salvage ledgers (CVOLREM, SREMOV, MYLSTS; AREMS, ATREEI = host TREE) of every BM stand,
then run bmdrv_ppe_year! for IBMYR1:IBMYR2.
"""
function bmdrv_ppe!(c::WwpbPpeCtx, stands::Vector{WwpbStand})
    p = c.p
    _bmt(c, "(/' IN BMDRV: LBMSPR=',L2,'; IBMYR1,IBMYR2=',2I6)", p.lbmspr, p.ibmyr1, p.ibmyr2)
    (p.lbmspr && p.ibmyr1 > 0) || return stands
    bmdrv_ppe_reset!(c, stands)
    for iyr in Int(p.ibmyr1):Int(p.ibmyr2)
        bmdrv_ppe_year!(c, stands, iyr)
    end
    return stands
end

"""
    bmkill_ppe!(c, stands, istnd, trees, wk2; order, hspec, ispfll) -> ocvrem7

wwpb/bmkill.f (ppmain.f:314, phase 2 before GRADD): hand the master cycle's WWPB kill back to FVS. The BM
stand is IBMSTD = the position of PPE stand `istnd` in BMSDIX (OPBISR); nothing happens when dispersal
is off (IBMYR1 = 0) or the stand is not stocked. Per tree, in FVS's species-major ISCT/IND1 `order`:
fast/slow/beetle kill = min(TPBK·1/OTPA, 1)·PROB (host or nonhost row by HSPEC); when they exceed the
Prognosis WK2 the slow part gives way, otherwise the extra Prognosis mortality goes to the standing and
down dead-wood pools over IBMMRT years (SDECRT/DDECRT/FALLRT, the SAVEd DMX carries over trees and calls,
never reset); WK2 ≤ PROB − 1e-6; and on a sanitation (LOKS) stand listed in MYLSTS the host classes
MINSCS..MAXSCS add AREMS/ATREEI·PROB. A host record's SVS share goes to `c.btkl` (bmkill.f:285-297: the final WK2
when the Prognosis WK2 did not exceed it, else MBTL); other records keep whatever an earlier call left there (see
`btkl`). Returns `nothing` when the stand takes the early exit (:66/:83 — no SVMORT(2) and no OCVREM(7) update),
else (CVOLREM(IBMSTD,1), CVOLREM(IBMSTD,2)), the two OCVREM(7) addends of bmkill.f:318 (the caller adds them left to
right and runs SVMORT(2, BTKL, MIY(ICYC)), bmkill.f:309).
"""
function bmkill_ppe!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, istnd::Integer, trees, wk2::AbstractVector{Float32};
                     order, hspec::AbstractMatrix{<:Integer}, ispfll::AbstractVector{<:Integer} = c.p.ispfll)
    p = c.p
    nstd = Int(p.bmstnd)
    ibmstd = 0; done(x) = (_bmt(c, "(/' IN BMKILL: ISTND=',I4,' BMSTND=',I4,' IBMSTD=',I4)", istnd, nstd, ibmstd); x)      # :321 (after SVMORT, which prints nothing)
    p.ibmyr1 == 0 && return done(nothing)                            # :66
    for j in 1:nstd                                                  # OPBISR (BMSDIX ascending)
        c.bmsdix[j] == istnd && (ibmstd = j; break)
    end
    (ibmstd <= 0 || !c.stock[ibmstd]) && return done(nothing)        # :83
    st = stands[ibmstd]
    pb = Int(p.pbspec)
    upage = (0, 1, 5, 10, 300)
    ups = Float32.(p.upsiz)
    for (isp, idx) in order                                          # DO 20 / DO 10
        h(j) = hspec[j, isp] == 1
        lx = ((pb == 1 || pb == 4) && h(1)) || ((pb == 2 || pb == 4) && h(2)) ||
             (pb == 2 && h(2)) || (pb == 3 && h(3))
        for i in idx
            k = wwpb_dbh_class(ups, trees.dbh[i])
            ty = lx ? 1 : 2
            x = st.otpa[k, ty] > 1.0f-9 ? 1.0f0 / st.otpa[k, ty] : 1.0f9
            prob = trees.tpa[i]
            mfast = min(st.tpbk[k, ty, 1] * x, 1.0f0) * prob
            mslow = min(st.tpbk[k, ty, 2] * x, 1.0f0) * prob
            mbtl  = min(st.tpbk[k, ty, 3] * x, 1.0f0) * prob
            msum = mfast + mslow + mbtl
            mprg = wk2[i]
            basmrt = wk2[i]                                          # :143 BASMRT (the Prognosis WK2)
            if msum > mprg
                if (mfast + mbtl) < mprg
                    mslow = mslow - (msum - mprg)
                else
                    mprg = mfast + mbtl
                end
            else                                                     # :160-198 extra Prognosis kill -> dead wood
                dif = c.ibmmrt
                mex = (mprg - msum) * trees.cuft_vol[i]
                smx = mex / Float32(dif)
                iag = 1
                isc = Int(p.l2d[k]) + 1
                jsc = min(isc, 2)
                ipc = Int(ispfll[isp])
                for j in 1:dif
                    j > upage[iag] && (iag += 1)
                    smx = smx * p.sdecrt[jsc]
                    c.kl_dmx < 1.0f-6 && (c.kl_dmx = 1.0f-6)
                    c.kl_dmx = c.kl_dmx * p.ddecrt[jsc]
                    c.kl_dmx = c.kl_dmx + smx * p.fallrt[ipc] * WWPB_V2T
                    smx = smx * (1 - p.fallrt[ipc])
                    st.sdwp[ipc, isc, iag] = st.sdwp[ipc, isc, iag] + smx
                    st.ddwp[jsc, iag] = st.ddwp[jsc, iag] + c.kl_dmx
                end
            end
            wk2[i] = mprg
            (prob - wk2[i]) < 1.0f-6 && (wk2[i] = prob - 1.0f-6)
            if c.loks                                                # :232-260 sanitation removals
                c.loks1 = false
                if lx && any(j -> stands[j].mylsts == ibmstd, 1:nstd) && c.minscs <= c.maxscs &&
                   c.minscs <= k <= c.maxscs && st.atreei[k] > 1.0f-6
                    wk2[i] = wk2[i] + st.arems[k] / st.atreei[k] * prob
                    (prob - wk2[i]) <= 1.0f-5 && (wk2[i] = prob - 1.0f-6)
                end
            end
            lx && (c.btkl[i] = basmrt <= wk2[i] ? wk2[i] : mbtl)      # :291-297
        end
    end
    return done((st.cvolrem[1], st.cvolrem[2]))
end
