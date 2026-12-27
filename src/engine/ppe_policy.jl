# =============================================================================
# ppe_policy.jl — PPE's multistand harvest policies.
# =============================================================================
"PPHVCM.F77 as HVINIT, PPINIT and BLOCK DATA leave it."
Base.@kwdef mutable struct PpeHarvest
    lhvall::Bool = false; lhvdeb::Bool = false; lprtct::Bool = true
    lhvmxc::Bool = false; hvmxcc::Float32 = 40f0
    lnedng::Bool = false; hxsize::Float32 = 1f0
    lhvunt::Bool = false; lhier::Bool = false; ihvext::Int = 0
    dctop::Float32 = 10f0; dctpa::Float32 = 60f0
    ixhrvp::Int = 0
    plab::Vector{String} = String[]
    target::Vector{Any} = Any[]
    x::Dict{Symbol,Any} = Dict{Symbol,Any}()
end
ppe_hvin!(P, r, k) = error("todo")
hvaloc!(P) = error("todo")
hvreps!(P, t) = nothing
hvfxlb!(P, i) = nothing
ppe_oprdat!(P, t) = nothing
ppe_interact!(P, m) = error("todo")
ppe_step!(P, t, c; seam = nothing) = sum_step!(t.run, c; wwpb_barrier = seam)
_ppe_flush_reports!(P, s) = nothing
ppe_template_load!(P, s) = nothing
ppe_template_store!(P, s) = nothing
