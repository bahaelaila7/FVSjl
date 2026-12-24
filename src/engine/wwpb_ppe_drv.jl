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
end

function WwpbPpeCtx(p::WwpbPpe; miy::AbstractVector{<:Integer}, sarea::AbstractVector{<:Real},
                    micyc::Integer = 2, bmend::Integer = length(sarea))
    z = () -> zeros(Float32, 7)
    WwpbPpeCtx(p, Int(micyc), Int.(miy), Int(bmend), Float32.(sarea), zeros(Int32, WWPB_MXSTND),
               0, 0, 0, zeros(Float32, 4), 0f0, 0f0, 0f0, zeros(Float32, WWPB_NSCL, 2),
               0, 0, 0, z(),
               0, 0, 0, z(), 0, 0f0, 0f0, 0f0,
               0, 0, 0, zeros(Float32, 4), 0f0, 0, 0,
               0, 0, 0, zeros(Float32, 6), 0, 0, 0, 0f0, 0)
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
