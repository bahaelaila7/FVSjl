# =============================================================================
# debug_trace_ppe.jl — the trace of the landscape extension's DEBUG card (PDEBUG; ppbase/*.f). Not here: the lines about the records of
# FVS's direct access files (GETSTD, PUTSTD, STASH, DSTASH, CHDSTH, CHSTSH, MSTRPT, MSTRGT, SPARLS, PPAUSE, PPEGET, GETPRT), which FVSjl does
# not have (left out by the user's decision of 2026-12-28).
# =============================================================================

# Where the program of 2014 stores a stand or reads it back: putstd.f:161, ecnput.f:33, :50, ecnget.f:33, :50 (ECON's counts of cards)
function _tr_putstd(P, i::Int, s::StandState, icyc::Int)
    P.pdebug || return
    c = s.control; lab = _ppe_lab(c.stand_labels)
    c.lbsets && !isempty(lab) && pw(P, "(' IN PUTSTD: ','SLSET=',A)", lab)
    _tr_econ(P, i, s, icyc, "ECNPUT")
    return
end
function _tr_econ(P, i::Int, s::StandState, icyc::Int, name::String)
    pw(P, "(/' IN ',A,': ISTND,ICYC=',I7,I4)", name, i, icyc)
    e = s.econ === nothing ? nothing : s.econ.calc
    pw(P, "(' IN ',A,': INTS=',I7,51I8)", name, e === nothing ? [0, 0, 9999, 0, 0, 0, 0, 0, 0] :
       Int[length(e.ann_cost), length(e.ann_rev), abs(e.econ_start_year), length(e.fix_hrv), length(e.fix_pct), e.pct_min_units, length(e.plant),
           length(e.var_hrv), length(e.var_pct)])
    return
end
_tr_putstd(P, i::Int, t) = _tr_putstd(P, i, t.s, t.icyc)

# ppweig.f:40-53
function _tr_ppweig(P, i::Int, w::Float32)
    a(f) = [k <= nostnd(P) ? f(P.st[k]) : 0f0 for k in 1:5]
    o = ppo(P); l(x...) = print(o, list_directed(x...))
    l(" IN PPWEIGH AREAS(1-5)= ", a(t -> P.lareas ? t.area : 0f0)); l("           SAMWTS(1-5)= ", a(t -> t.samwt))
    l("LEAVING PPWEIGH I,BRCHWT,WEIGHT= ", i, P.st[i].brchwt, w)
    return
end
# inscyc.f:46-50, :146-151; tr: the run, ICYC and IFINT
function _tr_inscyc!((P, icyc, ifint), iy, ncyc::Int, ifrom::Int, ibound::Int)
    p(n) = pw(P, "(/,' INSCYC:IY= ',20I6,/,6X,21I6)", iy[1:n+1])
    p(ncyc); spot, n = ppe_inscyc!(iy, ncyc, ifrom, ibound)
    pw(P, "(' INSCYC: BEFORE RETURN:',/,' IFROM    IBOUND     ISPOT     LCHFNT     ICYC     NCYC      IFINT     LMORE',/,I5,2I10,L10,3I10,L10)",
       ifrom, ibound, spot, false, icyc, n, ifint, false)
    p(n)
    return spot, n
end
# sched.f:207-215
function _tr_sched2(P, iy, ncyc::Int, incyc::Int, icyc::Int, mode::Int)
    pw(P, "(/' IN SCHED2: MNCYC=',I2,' NCYC=',I2,' MICYC=',I2,' INCYC= ',I2,' ICYC= ',I2,' IPMODI=',I2)", P.mncyc, ncyc, P.micyc, incyc, icyc, mode)
    pw(P, "(' MIY=',20I5/5X,21I5)", P.miy[1:P.mncyc+1]); ncyc > 0 && pw(P, "('  IY=',20I5/5X,21I5)", iy[1:ncyc+1])
    return
end
# stoprt.f:62, :95, :135; NAVPRT counted here, as a stand's record is made when its next cycle begins
function _tr_stoprt(P, what::String, n::Int)
    P.navprt < 0 && return
    e = _mrep(P.ms).e; k = get(e, :tr_nav, 1)::Int; e[:tr_nav] = k + n
    pw(P, "(/' IN STOPRT: WRITING ',A,' DATA, RECORD =',I8)", what, k)
    return
end
# pparps.f:65, :108
function _tr_pparps(P, i::Int)
    t = P.st[i]
    pw(P, "(/' IN PPARPS, ISTND=',I4,'; STDIDS=',A,'; CISNUM=',A,' BRCHWT=',F6.3,'; ISNKEY(ISTND,1:4)=',4I5)", i, t.stdid, t.cisn, t.brchwt, 0, 0, 0, t.phase)
    return
end
# ppmain.f:179
_tr_ppmain55(P, k::Int) = pw(P, "(/' IN PPMAIN, IIISTN=',I4,'; NOSTND=',I7,'; LEORUN=',L2,'; MNCYC=',I3,'; MICYC=',I3)", k, nostnd(P), P.leorun, P.mncyc, P.micyc)

# MSPOLICY with field 5 (LHVDEB): ALGCMP's text for an expression of the policy, and its instructions for ALGEVL's (hvin.f:241-287).
# IPEXCD and PTSTV3 are tables of their own.
mutable struct PpeCode; con::Vector{Float32}; icod::Int; codes::Dict{Any,Any}; end
function _tr_hvcode(P, h, ms, names, expr::String)
    tab = get!(() -> PpeCode(Float32[], 1, Dict{Any,Any}()), h.x, :tab)::PpeCode
    return algcmp_code!(ms, h.lhvdeb, expr, false, expr; tab, names) == 0 ? nothing : tab.codes[expr]
end
function _tr_hvalg(P, slot, k::Int, s; iy = (cycle_year_at(s.control, 0), current_cycle_year(s)))
    h = P.hv; h.lhvdeb || return nothing
    x = get(h.x, (:code, objectid(slot), k), nothing); x === nothing && return nothing
    pw(P, "(/' IN ALGEVL: MXL=',I5,'; MXX=',I5,'; MXCD=',I5,'; IYR1=',I5,'; IYRCUR=',I5)", 400, 400, 300 - x[1] + 1, iy...)
    return DbgAlg(P.ms, true, dbg(s, "EVLDX"), x[2], x[1], 0)
end
