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
end

function WwpbPpeCtx(p::WwpbPpe; miy::AbstractVector{<:Integer}, sarea::AbstractVector{<:Real},
                    micyc::Integer = 2, bmend::Integer = length(sarea),
                    xloc::AbstractVector{<:Real} = zeros(Float32, length(sarea)),
                    yloc::AbstractVector{<:Real} = zeros(Float32, length(sarea)),
                    stdids::AbstractVector{<:AbstractString} = String[],
                    locids::AbstractVector{<:AbstractString} = String[])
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
               [rpad(x, 26) for x in stdids], [rpad(x, 26) for x in locids], Int[], zeros(Float32, 7))
end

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
bmmortf_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer) = (bmmort!(st, false); st)
bmmorts_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer) = (bmmort!(st, true); st)
function bmcgrf_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    w = _wwpb_w!(c); bmcgrf!(st, w, c.oldgrf; lcdens = c.p.lcdens); _wwpb_w_back!(c); st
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
            c.bk_iyr2 = _wwpb_refile!(c, c.bk_prms, 4, c.bk_iyr2, 317)
        else
            iyr <= c.bk_iyr2 && (c.lbad = true)
        end
    end
    bmcbkp!(st, w, c.coeffs; ipson = p.ipson, ipsmin = Int(p.ipsmin), wpba = p.wpba, lfdbk = p.lfdbk,
            tfdbk = p.tfdbk, reprd_in = c.bk_reprd, reprdi_in = c.bk_reprdi,
            lbad = c.lbad, ibadbb = Int(p.ibadbb), badrep = c.badrep)
    c.bk_reprdi *= 5.0f0                                          # :288 REPRDI = REPRDI * SLINC (SAVEd)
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
    n = length(stands)
    if c.ls === nothing
        c.ls = WwpbLandscape(c.xloc[1:n], c.yloc[1:n], c.sarea[1:n], c.stock[1:n];
                             cbkpo = p.cbkpo, cbaho = p.cbaho, cbaspo = p.cbaspo, cspo = p.cspo,
                             cbao = p.cbao, crvond = p.crvond)
        c.ls.acdone = p.acdone
    end
    ls = c.ls
    ls.stock .= c.stock[1:n]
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
    return stands
end
function bmcnum_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p; w = _wwpb_w!(c)
    bmcnum!(st, w, c.coeffs; ipson = p.ipson, usera = (p.usera[1], p.usera[2], p.usera[3]))
    _wwpb_w_back!(c); st
end
function bmistd_ppe!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    w = _wwpb_w!(c); bmistd!(st, w, c.coeffs; sarea = c.sarea[istd]); _wwpb_w_back!(c); st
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
function _wwpb_refile!(c::WwpbPpeCtx, prms::Vector{Float32}, nprms::Int, iyr2::Int, actk::Integer)
    miyc = c.miy[c.micyc]
    if iyr2 >= miyc
        prms[1] = Float32(iyr2 - miyc + 1)
        gp_add!(c.p.gp, miyc, actk, prms[1:nprms], Int32[0])
        iyr2 = miyc - 1
    end
    return iyr2
end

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
    wsusc11 = 0.028f0; wsusc21 = 0.111f0                    # bmcwin.f:95-96
    wdom = (80f0, 85f0)                                    # :97-98
    c.cw_icnt >= c.bmend && (c.cw_icnt = 0)                # :103
    c.cw_icnt += 1
    if c.cw_icnt == 1
        c.cw_iyr1 = iyr
        if _wwpb_gpget2!(c.cw_prms, p.gp, 305, c.cw_iyr1, 7)   # :108 (NPRMS 4, MAXPRM 7 into PRMS(4))
            c.cw_iyr2 = c.cw_iyr1 + trunc(Int, c.cw_prms[1]) - 1
            c.cw_mwinht = c.cw_prms[2]; c.cw_thresh = c.cw_prms[3]; c.cw_crash = c.cw_prms[4]
            c.cw_iyr2 = _wwpb_refile!(c, c.cw_prms, 4, c.cw_iyr2, 305)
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
    return st
end

"""
    bmlite!(c, st, istd, iyr)

wwpb/bmlite.f — lightning (LIGHTN, GP 306; default DENS=.002 strikes/acre/year from BMINIT): the
stand gets INT(DENS·SAREA) strikes plus one with probability of the remainder, each striking a
size class chosen in proportion to its host height (STRIKE += 1/SAREA/TREE).
"""
function bmlite!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    totht = 0f0
    fill!(st.strike, 0f0)                                  # bmlite.f:61-63
    c.li_icnt >= c.bmend && (c.li_icnt = 0)                # :67
    c.li_icnt += 1
    if c.li_icnt == 1
        c.li_iyr1 = iyr
        if _wwpb_gpget2!(c.li_prms, p.gp, 306, c.li_iyr1, 7)   # :72 (MAXPRM=7)
            p.dens = c.li_prms[2]
            c.li_iyr2 = c.li_iyr1 + trunc(Int, c.li_prms[1]) - 1
            c.li_iyr2 = _wwpb_refile!(c, c.li_prms, 2, c.li_iyr2, 306)
        end
    end
    p.dens <= 0f0 && return st                             # :97
    x = _wwpb_ppe_rand!(p)                                 # :103
    sarea = c.sarea[istd]
    totstr = p.dens * sarea
    numstr = trunc(Int, totstr)
    remain = totstr - Float32(numstr)
    x <= remain && (numstr += 1)
    numstr == 0 && return st
    for isiz in 1:WWPB_NSCL
        totht += st.hts[isiz, 1]
    end
    totht <= 1f-3 && return st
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
    return st
end

"""
    bmobb!(c, st, istd, iyr)

wwpb/bmobb.f — other bark beetles (OTHERBB, GP 323): when the host TPA of classes ≥ MINSIZ with
GRF ≤ GRFMAX reaches THRESH, those classes get OTHATT += ATTKRT (capped at 1).
"""
function bmobb!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    clsumi = 0f0
    fill!(st.othatt, 0f0)                                  # bmobb.f:58-60
    c.ob_icnt >= c.bmend && (c.ob_icnt = 0)
    c.ob_icnt += 1
    if c.ob_icnt == 1
        c.ob_iyr1 = iyr
        if _wwpb_gpget2!(c.ob_prms, p.gp, 323, c.ob_iyr1, 7)   # :70
            c.ob_iyr2 = c.ob_iyr1 + trunc(Int, c.ob_prms[1]) - 1
            c.ob_minsiz = trunc(Int, c.ob_prms[2]); c.ob_thresh = c.ob_prms[3]
            c.ob_attkrt = c.ob_prms[4]; c.ob_grfmax = c.ob_prms[5]
            c.ob_iyr2 = _wwpb_refile!(c, c.ob_prms, 5, c.ob_iyr2, 323)
        else
            iyr > c.ob_iyr2 && (c.ob_attkrt = 0f0)          # :95
        end
    end
    c.ob_attkrt <= 0f0 && return st                       # :99
    st.bah[WWPB_NSCL+1] <= 0f0 && return st
    for isiz in c.ob_minsiz:WWPB_NSCL
        st.grf[isiz] > c.ob_grfmax && continue
        clsumi += st.tree[isiz, 1]
    end
    clsumi < c.ob_thresh && return st
    for isiz in c.ob_minsiz:WWPB_NSCL
        st.grf[isiz] > c.ob_grfmax && continue
        st.othatt[isiz] += c.ob_attkrt
        st.othatt[isiz] = min(st.othatt[isiz], 1f0)
    end
    return st
end

"""
    bmdfol!(c, st, istd, iyr)

wwpb/bmdfol.f — defoliator rating (QDEFOL, GP 314): RVDFOL = 1 everywhere, 1−PATTCK in
MINSIZ:MAXSIZ while the window is open.
"""
function bmdfol!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
    c.df_icnt >= c.bmend && (c.df_icnt = 0)
    c.df_icnt += 1
    if c.df_icnt == 1
        c.df_iyr1 = iyr
        if _wwpb_gpget2!(c.df_prms, p.gp, 314, c.df_iyr1, 7)   # bmdfol.f:62
            c.df_iyr2 = c.df_iyr1 + trunc(Int, c.df_prms[1]) - 1
            c.df_pattck = c.df_prms[2]
            c.df_minsiz = trunc(Int, c.df_prms[3]); c.df_maxsiz = trunc(Int, c.df_prms[4])
            c.df_iyr2 = _wwpb_refile!(c, c.df_prms, 4, c.df_iyr2, 314)
        else
            iyr > c.df_iyr2 && (c.df_pattck = 0f0)
        end
    end
    fill!(st.rvdfol, 1f0)                                  # :95-97
    c.df_pattck <= 0f0 && return st
    for isiz in c.df_minsiz:c.df_maxsiz
        st.rvdfol[isiz] = 1f0 - c.df_pattck
    end
    return st
end

"""
    bmqmrt!(c, st, istd, iyr)

wwpb/bmqmrt.f — "quick" mortality (QMORT, GP 307): type-ITYP trees of MINSIZ:MAXSIZ die at
YMORT = 1 − R^NYR, R = TSURV^(1/ΣNYEAR); the killed host volume goes to SDWP/DWPHOS.
"""
function bmqmrt!(c::WwpbPpeCtx, st::WwpbStand, istd::Integer, iyr::Integer)
    p = c.p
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
            c.qm_iyr2 = _wwpb_refile!(c, c.qm_prms, 6, c.qm_iyr2, 307)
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
    p = c.p
    for i in eachindex(stands)
        c.stock[i] && (stands[i].repphe = 1f0)              # bmpher.f:66-68
    end
    lst = _wwpb_gpget2_stands!(c.ph_prms, p.gp, 302, iyr, 7)   # :73
    lst === nothing && return stands
    propeff = c.ph_prms[1] / 100f0                          # :76
    propeff <= 0f0 && return stands
    for istd in lst
        (istd <= 0 || istd > length(stands) || !c.stock[istd]) && continue   # :82 (STOCK(ISTD) .OR. ISTD.LE.0)
        st = stands[istd]
        infest = 0f0; totree = 0f0
        for isiz in 1:WWPB_NSCL
            infest += st.pbkill[isiz]
            totree += st.tree[isiz, 1]
        end
        if totree > 0f0
            if p.pbspec == 1 && c.sarea[istd] > 2.5f0 && infest / (infest + totree) <= 0.1f0
                st.repphe = 1f0 - propeff                    # :99
            end
        end
    end
    return stands
end

"""
    bmaph!(c, stands, iyr)

wwpb/bmpher.f ENTRY BMAPH — attracting pheromone (APHERO, GP 303): ATRPHE = 0 for every stocked stand,
PRMS(1)·0.01 for the listed ones.
"""
function bmaph!(c::WwpbPpeCtx, stands::Vector{WwpbStand}, iyr::Integer)
    p = c.p
    for i in eachindex(stands)
        c.stock[i] && (stands[i].atrphe = 0f0)              # bmpher.f:126-128
    end
    lst = _wwpb_gpget2_stands!(c.ph_prms, p.gp, 303, iyr, 7)   # :133 (shares BMPHER's PRMS)
    lst === nothing && return stands
    x = c.ph_prms[1] * 0.01f0
    for istd in lst
        (istd > 0 && istd <= length(stands) && c.stock[istd]) && (stands[istd].atrphe = x)
    end
    return stands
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
    for i in eachindex(stands)
        if c.stock[i]                                         # bmpstc.f:44-49
            stands[i].spray = stands[i].spray2
            stands[i].spray2 = 0f0
        end
    end
    lst = _wwpb_gpget2_stands!(c.ps_prms, p.gp, 304, iyr, 7)
    lst === nothing && return stands
    c.ps_pspray = c.ps_prms[1]
    for istd in lst
        (istd <= 0 || istd > length(stands) || !c.stock[istd]) && continue
        st = stands[istd]
        any(>(0f0), st.pbkill) && continue                   # :76-82 INFEST
        st.spray = c.ps_pspray; st.spray2 = c.ps_pspray
    end
    return stands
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
    for i in eachindex(stands)                                # bmavg.f DO 500
        c.stock[i] || continue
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
    for i in eachindex(stands)                                # DO 900
        c.stock[i] || continue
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
    for i in eachindex(stands)                                # DO 900
        c.stock[i] || continue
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
    return st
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
    p = c.p
    nostnd = length(c.stdids)
    pbspec = Int(p.pbspec)
    if c.micyc == 2 && p.bmcnt > 0                                  # bmsetp.f:58-95
        iord = collect(1:nostnd); ppe_index_qsort!(iord, c.stdids; lseq = true)
        ip = 0
        for i in 1:p.bmcnt
            j = trunc(Int, p.bmini[i, pbspec, 1])
            if j > 0 && j <= WWPB_NSCL
                ip = ppe_c26bsr(c.stdids, iord, rpad(p.bmstds[i], 26))
                if ip > 0
                    pbspec < 3 && (stands[ip].pbkill[j] = p.bmini[i, pbspec, 2])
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
    bmstd0 = 0
    r = gp_get!(p.gp, 301)                                          # :98 GPGET(...,MXSTND,BMSTD0,BMSDIX)
    if r !== nothing
        n = min(length(r.prms), 7); c.se_prms[1:n] .= r.prms[1:n]
        p.ibmyr1 = Int32(r.date); bmstd0 = length(r.stands)
        length(c.bmsdix) < bmstd0 && resize!(c.bmsdix, bmstd0)
        c.bmsdix[1:bmstd0] .= r.stands                              # slots past BMSTD0 keep their values
    end
    p.ibmyr1 <= 0 && return stands
    if !p.lbmsetp                                                   # :106-265
        resize!(c.bmsdix, bmstd0)
        resize!(p.bmstds, max(length(p.bmstds), bmstd0 + length(p.nsstds)))
        for i in 1:bmstd0
            p.bmstds[i] = (1 <= c.bmsdix[i] <= nostnd) ? c.stdids[c.bmsdix[i]] : rpad("", 26)
        end
        bmstnd = bmstd0
        c.stock = fill(true, bmstnd)
        iord = collect(1:bmstnd); bmstnd > 0 && ppe_index_qsort!(iord, p.bmstds[1:bmstnd]; lseq = true)
        nsst = Int(p.nsstnd)
        for i in 1:nsst
            id = rpad(p.nsstds[i], 26)
            ip = ppe_c26bsr(p.bmstds[1:bmstd0], iord, id)
            if ip > 0
                c.stock[ip] = false
            else
                bmstnd += 1
                bmstnd > WWPB_MXSTND && break
                push!(c.bmsdix, bmstnd); p.bmstds[bmstnd] = id; push!(c.stock, false)
            end
        end
        c.bmend = bmstnd - nsst                                     # :244
        p.bmstnd = Int32(bmstnd)
        p.lbmspr = all(id -> id in c.locids, p.bmstds[1:bmstnd])    # SPLAEX + SPLAAR (:250-262)
        if !p.lbmspr
            p.ibmyr1 = 0; p.bmstnd = 0                              # :310-315 "... CANCELLED ..."
            return stands
        end
        p.lbmsetp = true
    end
    p.ibmyr2 = Int32(p.ibmyr1 + trunc(Int, c.se_prms[1]) - 1)      # :296
    miyc = c.miy[c.micyc]
    if p.ibmyr2 > miyc
        c.se_prms[1] = Float32(p.ibmyr2 - miyc + 1)
        gp_add!(p.gp, miyc, 301, c.se_prms[1:1], Int32.(c.bmsdix[1:bmstd0]))
        p.ibmyr2 = Int32(miyc - 1)
    end
    return stands
end
