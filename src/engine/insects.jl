# Insect outbreak stages shared by DFB, LPMPB and WSBWE.
#
# FVS decides the outbreaks in GRINCR before growth (grincr.f:402-426: DFTMGO, MPBGO, DFBGO, BWEGO) and applies them in GRADD, on the
# TRIPLEd list at full PROB, by raising WK2 (and, for the budworm, cutting DG, HTG, HT): MPBCUP, DFBWIN, DFBDRV (gradd.f:63-75), DG scaling (:79),
# MISTOE (:96), TMCOUP (:103), BWECUP (:108), then FMMAIN, FMKILL, BRTREG, RDTREG and UPDATE.

insects_on(s::StandState) = (s.mpb !== nothing && (s.mpb::MpbState).active) || (s.dfb !== nothing && (s.dfb::DfbState).active) ||
                            (s.wsbwe !== nothing && (s.wsbwe::WsbweState).active) || (s.dftm !== nothing && (s.dftm::DftmState).active)

"""Records of species `sp` in IND1 order, from the last `species_sort!`."""
function insect_sp_records(s::StandState, sp::Int)::Vector{Int}
    isct = s.control.sp_count_tab
    (sp == 0 || isct[sp, 1] == 0) && return Int[]
    return Int[Int(s.scratch.idx1[k]) for k in isct[sp, 1]:isct[sp, 2]]
end

"""
    insect_go!(s, fint, ltrip) -> Bool

The GRINCR stage (`ltrip`: this cycle triples the list); DFTMGO, which may change the length of the cycle, has run before (`dftm_go!`). True when some insect model may act in this cycle's GRADD (a scheduled windthrow counts).
"""
function insect_go!(s::StandState, fint::Real, ltrip::Bool)::Bool
    insects_on(s) || return false
    species_sort!(s)
    tm = s.dftm !== nothing && s.dftm.active && s.dftm.cyc_go
    dbg_sec!(s, :mpbgo); mpb_go!(s); dbg_sec!(s, :dfbgo); dfb_go!(s); dbg_sec!(s, :bwego); wsbwe_go!(s, fint)
    tm && dbg_line!(s, :tmbmas, "(' CALLING TMBMAS, CYCLE=',I2)", dbg_icyc(s))
    dbg_sec!(s, :tmbmas)
    tm && dftm_biomass!(s, ltrip)
    d = s.dfb
    return tm || (s.mpb !== nothing && s.mpb.go) || (s.wsbwe !== nothing && s.wsbwe.go) ||
           (d !== nothing && (d.go || dfb_activity_due((a[1] for a in d.windthr), s)))
end

"PPE mode 2: GRINCR asks none of the insect models. Returns true, the cycle has the kill of the landscape's pine beetle to add."
function insects_off!(s::StandState)::Bool
    s.mpb === nothing || (s.mpb.go = false)
    s.dfb === nothing || (s.dfb.go = false)
    s.wsbwe === nothing || (s.wsbwe.go = false)
    s.dftm === nothing || (s.dftm.cyc_go = false)
    return true
end

"""
    insect_gradd!(s, wk2, fint; mistoe = nothing, beetles = nothing)

The GRADD stage. `t.tpa` holds the full PROB of the (tripled) list and `wk2` its mortality; `wk2` is raised in place and `t.tpa` left alone.
`beetles` is the pine beetle of a landscape run (PPEWwpbSeam). `mistoe` runs the caller's MISTOE spread between the beetles and the budworm; MISMRT's kill is combined here.
"""
function insect_gradd!(s::StandState, wk2::Vector{Float32}, fint::Float32; mistoe = nothing, beetles = nothing)
    t = s.trees
    prob = Float32[t.tpa[i] for i in 1:t.n]
    beetles === nothing || beetles(s, prob, wk2)           # ppmain.f: BMDRV and BMKILL, before GRADD
    species_sort!(s)                                       # REASS: IND1/ISCT of the tripled list
    s.mpb !== nothing && s.mpb.active && s.mpb.go && dbg_line!(s, :gradd, "(' CALLING MPBCUP, CYCLE=',I2)", dbg_icyc(s))
    dbg_sec!(s, :gradd)
    s.mpb !== nothing && s.mpb.active && s.mpb.go && mpb_cup!(s, prob, wk2, fint)
    if s.dfb !== nothing && s.dfb.active
        dfb_win!(s, prob, wk2)
        s.dfb.go && dfb_drv!(s, prob, wk2, fint)
    end
    dbg_sec!(s, :mistoe)
    mistoe === nothing || mistoe()
    ie_dm_mismrt_post!(s, prob, fint; wk2 = wk2)           # mistoe.f:522
    copyto!(t.tpa, 1, prob, 1, t.n)
    w = s.wsbwe; bw = w !== nothing && w.active && w.go; tm = s.dftm !== nothing && s.dftm.active && s.dftm.cyc_go
    if bw || tm
        dbg_sec!(s, :ffert)
        fertilizer_growth!(s; fint = fint, prob = prob)                 # grincr.f:564 FFERT and gradd.f:79 come before TMCOUP and BWECUP
        dbg_sec!(s, :gradd)
        gradd_dg_scale!(s, fint)
        s.control.gradd_dg_done = true
        dbg_sec!(s, :tmcoup)
        tm && (dbg_line!(s, :tmcoup, "(' CALLING TMCOUP, CYCLE=',I2)", dbg_icyc(s)); dftm_cup!(s, prob, wk2, fint))
        bw && dbg_line!(s, :tmcoup, "(' CALLING BWECUP, CYCLE=',I2)", dbg_icyc(s))
        bw && wsbwe_cup!(s, prob, wk2, fint)
    end
    return wk2
end

"Whether `insect_gradd!` or `wpbr_brtreg!` has already run this cycle's FFERT and DG scaling."
insect_dg_done!(s::StandState)::Bool = (done = s.control.gradd_dg_done; s.control.gradd_dg_done = false; done)

"""
    garbel!(ipt, prob, attrs, weights, nclas, pn1) -> (probs, means1, means2, lo, hi)

GARBEL with GRPSUM and GRCLAS (dftm/garbel.f = lpmpb/garbel.f): groups the records `ipt` into `nclas` classes on the weighted sum of two
standardised attributes. `pn1` of the classes end at the largest gaps of the sorted sums; the others come from halving the class with the
most records (all classes by gaps unless there are more than 5 records to spare). `ipt` comes back sorted, class `i` = `ipt[lo[i]:hi[i]]`.
The differences start at -1, not 0 as in stock FVS, whose class ends stay unset when fewer sums differ than classes are wanted
(docs/FVS_SOURCE_BUGS.md, "Insect models").
"""
function garbel!(ipt::AbstractVector{Int}, prob::AbstractVector{Float32}, attrs::NTuple{2,AbstractVector{Float32}}, weights::NTuple{2,Float32},
                 nclas::Int, pn1::Float32)
    n = length(ipt); xn = Float32(n)
    p = zeros(Float32, maximum(ipt; init = 0))
    for (a, wt) in zip(attrs, weights)
        ave = 0f0; sd = 0f0
        for i in ipt; ave = ave + a[i]; sd = sd + a[i]^2; end
        sd = (sd - ave * ave / xn) / xn; sd = sd > 0.000000001f0 ? sqrt(sd) : 1f0
        ave = ave / xn
        for i in ipt; p[i] = p[i] + wt * (a[i] - ave) / sd; end
    end
    n1 = max(trunc(Int, nclas * pn1 + 0.5f0), 1)
    n - nclas > 5 || (n1 = nclas)
    rdpsrt!(n, p, ipt, false)
    gap = fill(-1f0, n1); last = zeros(Int, nclas)                     # `last`: first the start of the next class, then the end
    for i in 2:n
        x = p[ipt[i-1]] - p[ipt[i]]; j = 1
        while j < n1 && x > gap[j+1]; gap[j] = gap[j+1]; last[j] = last[j+1]; j += 1; end
        gap[j] = x; last[j] = i
    end
    last[1] = n + 1
    sort!(view(last, 1:n1)); last[1:n1] .-= 1
    len = zeros(Int, nclas); for j in 1:n1; len[j] = last[j] - (j == 1 ? 0 : last[j-1]); end
    for k in n1+1:nclas
        i = argmax(view(len, 1:k-1)); m = trunc(Int, Float32(len[i]) / 2f0 + 0.5f0)
        last[k] = last[i]; last[i] -= m; len[k] = m; len[i] -= m
    end
    sort!(last)
    lo = Int[j == 1 ? 1 : last[j-1] + 1 for j in 1:nclas]
    zp = zeros(Float32, nclas); means = (zeros(Float32, nclas), zeros(Float32, nclas))
    for j in 1:nclas
        for k in lo[j]:last[j]; zp[j] = zp[j] + prob[ipt[k]]; end
        for (m, a) in zip(means, attrs)
            for k in lo[j]:last[j]; m[j] = m[j] + a[ipt[k]] * prob[ipt[k]]; end
            zp[j] > 1f-30 && (m[j] = m[j] / zp[j])
        end
    end
    return (zp, means[1], means[2], lo, last)
end
