# Insect outbreak stages shared by DFB, LPMPB and WSBWE.
#
# FVS decides the outbreaks in GRINCR before growth (grincr.f:402-426: DFTMGO, MPBGO, DFBGO, BWEGO) and applies them in GRADD, on the
# TRIPLEd list at full PROB, by raising WK2 (and, for the budworm, cutting DG, HTG, HT): MPBCUP, DFBWIN, DFBDRV (gradd.f:63-75), DG scaling (:79),
# MISTOE (:96), BWECUP (:108), then FMMAIN, FMKILL, BRTREG, RDTREG and UPDATE. (DFTM keeps its own seam.)

insects_on(s::StandState) = (s.mpb !== nothing && (s.mpb::MpbState).active) || (s.dfb !== nothing && (s.dfb::DfbState).active) ||
                            (s.wsbwe !== nothing && (s.wsbwe::WsbweState).active)

"""Records of species `sp` in IND1 order, from the last `species_sort!`."""
function insect_sp_records(s::StandState, sp::Int)::Vector{Int}
    isct = s.control.sp_count_tab
    isct[sp, 1] == 0 && return Int[]
    return Int[Int(s.scratch.idx1[k]) for k in isct[sp, 1]:isct[sp, 2]]
end

"""
    insect_go!(s, fint) -> Bool

The GRINCR stage. True when some insect model may act in this cycle's GRADD (a scheduled windthrow counts).
"""
function insect_go!(s::StandState, fint::Real)::Bool
    insects_on(s) || return false
    species_sort!(s)
    mpb_go!(s); dfb_go!(s); wsbwe_go!(s, fint)
    d = s.dfb
    return (s.mpb !== nothing && s.mpb.go) || (s.wsbwe !== nothing && s.wsbwe.go) ||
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
    s.mpb !== nothing && s.mpb.active && s.mpb.go && mpb_cup!(s, prob, wk2, fint)
    if s.dfb !== nothing && s.dfb.active
        dfb_win!(s, prob, wk2)
        s.dfb.go && dfb_drv!(s, prob, wk2, fint)
    end
    mistoe === nothing || mistoe()
    ie_dm_mismrt_post!(s, prob, fint; wk2 = wk2)           # mistoe.f:522
    copyto!(t.tpa, 1, prob, 1, t.n)
    w = s.wsbwe
    if w !== nothing && w.active && w.go
        fertilizer_growth!(s; fint = fint)                 # grincr.f:564 FFERT and gradd.f:79 come before BWECUP
        gradd_dg_scale!(s, fint)
        w.grad_done = true
        wsbwe_cup!(s, prob, wk2, fint)
    end
    return wk2
end
