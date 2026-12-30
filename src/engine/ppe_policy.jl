# =============================================================================
# ppe_policy.jl — PPE's multistand harvest policies: MSPOLICY (hvin.f, hvalid.f), the trial thinning and harvest of every stand and the
# selection at the start of a master cycle (hvaloc.f hvthn1.f hvhrv1.f hvsel.f), the split of stands (hvreps.f hvstsl.f hvupst.f
# hvfxlb.f) and the density of the neighbours (hvdnsl.f hvnedn.f).
# =============================================================================
"PPHVCM.F77 as HVINIT, PPINIT and BLOCK DATA leave it."
Base.@kwdef mutable struct PpeHarvest
    lhvall::Bool = false; lhvdeb::Bool = false; lprtct::Bool = true
    lhvmxc::Bool = false; hvmxcc::Float32 = 40f0
    lnedng::Bool = false; hxsize::Float32 = 1f0
    lhvunt::Bool = false; lhier::Bool = false; ihvext::Int = 0
    dctop::Float32 = 10f0; dctpa::Float32 = 60f0
    ixhrvp::Int = 0
    plab::Vector{String} = fill("", PPE_MXHRVP)                          # HVPLAB; LNHPLB(,2) is the length up to a period
    target::Vector{Any} = Any[nothing for _ in 1:PPE_MXHRVP]             # IHVTAB(,1:3): the compiled expressions
    priority::Vector{Any} = Any[nothing for _ in 1:PPE_MXHRVP]
    credit::Vector{Any} = Any[nothing for _ in 1:PPE_MXHRVP]
    lhvout::Vector{Bool} = fill(false, PPE_MXHRVP)
    johvds::Vector{Int} = zeros(Int, PPE_MXHRVP)
    trgets::Vector{Float32} = zeros(Float32, PPE_MXHRVP)
    trgsts::Matrix{Float32} = zeros(Float32, 9, PPE_MXHRVP)
    hvpart::Vector{Float32} = zeros(Float32, PPE_MXHRVP)
    iunlab::Vector{Int} = zeros(Int, PPE_MXHRVP)
    axx::NTuple{3,Float32} = (0f0, 0f0, 0f0)                             # AXXBA, AXXHT, AXXCCF
    more::Union{Nothing,Vector{String}} = nothing; imore::Int = 1        # PPE_MoreActivities.txt and the place reading has reached
    x::Dict{Any,Any} = Dict{Any,Any}()
end
"HVPRI, HVYLDS, HVTHIN of a stand, and HVDBA, HVDAHT, HVDCCF without and with the harvest."
struct PpeHvStand
    pri::Vector{Float32}; yld::Vector{Float32}; thin::Vector{Float32}
    ba::Vector{Float32}; aht::Vector{Float32}; ccf::Vector{Float32}
end
PpeHvStand() = PpeHvStand(zeros(Float32, PPE_MXHRVP), zeros(Float32, PPE_MXHRVP), zeros(Float32, PPE_MXHRVP), zeros(Float32, 2), zeros(Float32, 2),
                          zeros(Float32, 2))
ppe_hvs(t::PpeStand) = get!(PpeHvStand, t.hv, :hvs)::PpeHvStand
# `pri`: HVREPS gives a copy the priorities of its stand (hvreps.f:138), PPEVMI does not (ppevmi.f): they stay 0, which decides the order
# of equal priorities in RDPSRT
_ppe_hvcopy(hv; pri::Bool = true) = (d = copy(hv); haskey(d, :hvs) && (o = d[:hvs]; n = PpeHvStand(); pri && copyto!(n.pri, o.pri); d[:hvs] = n); d)
_plab2(h::PpeHarvest, k::Int) = (i = findfirst('.', h.plab[k]); (i === nothing || i <= 1) ? h.plab[k] : h.plab[k][1:i-1])

# ── MSPOLICY ──────────────────────────────────────────────────────────────────────────────────────────────
function ppe_hvin!(P::PpeRun, r, k)
    h = P.hv; kr = P.kr; ms = P.ms; a = r.values
    h.lhvall = true
    h.lhvdeb = r.present[5]
    n = r.present[1] ? _ifix(a[1]) : 0
    if n > PPE_MXHRVP
        pw(P, "(/' ********   WARNING:  POLICY NUMBER ',I5,' IS GREATER THAN ',I5,' AND WILL BE CHANGED.')", n, PPE_MXHRVP)
        rcdset!(ms, 1); n = 0
    end
    if n <= 0
        n = something(findfirst(==(nothing), h.target), 0)
        n == 0 && return pperrp!(P, true, 16)
    end
    r.present[7] && (h.ihvext = _ifix(a[7]))
    f31 = "(/'********   ERROR:  EXTERNAL HARVEST SELCTION CAN NOT BE SIMULATED WHEN HIERARCHIES ARE BEING USED  OR WHEN MORE THAN ONE POLICY IS SPECIFIED.')"
    die(f) = (pw(P, f); rcdset!(ms, 4); throw(PpeStop()))
    (h.ihvext > 0 && (h.lhier || n > 1)) && die(f31)
    if h.lhier
        n > 2 && (h.lhier = false; die("(/'********   ERROR:  ONLY 2 POLICIES CAN BE SIMULATED WHEN HIERARCHIES ARE BEING USED.')"))
    else
        h.lhier = n == 1 && a[4] != 0f0
        (h.lhier && h.ihvext == 1) && die(f31)
    end
    h.lhvout[n] = r.present[2]
    pw(P, "(/1X,A8,'   DEFINE MULTISTAND TREATMENT POLICY',I2,'. ',A,' REPORTS WILL BE GENERATED FOR THIS POLICY.')", k, n, h.lhvout[n] ? " " : " NO")
    r.present[3] && (h.trgsts[9, n] = a[3]; pw(P, "(T13,'INITIAL VALUE OF OLDTARG =',E14.7)", a[3]))
    if r.present[6]
        h.johvds[n] = _ifix(a[6])
        pw(P, "(T13,'MACHINE READABLE OUTPUT WILL BE WRITTEN TO ','DATA SET REFERENCE NUMBER ',I3)", h.johvds[n])
    end
    if h.ihvext != 0
        pw(P, "(T13,'EXTERNAL SELECTION LOGIC SET TO METHOD ',I2)", h.ihvext)
        h.lprtct && (pw(P, "(T13,'THE \"EXACT\" OPTION HAS BEEN TURNED OFF.')"); h.lprtct = false)
    end
    pw(P, "(1X)")
    names = (P.prev === nothing ? ms : P.prev)                           # the user variables COMMON has now
    while true
        rec = Ref(""); st, cleft, cex = _algexp!(ms, kr; first_record = rec)
        st === :expr || break
        key = rpad(first(cleft, 8), 8)
        if key == "MSPLABEL"
            # hvin.f moves the text behind '=' to the front of the first 80 columns and starts LBGET1 at the second of them
            i = findfirst('=', first(rec[], 80))
            body = i === nothing ? rec[] : rec[][i+1:80] * rec[][81-i]              # (one old character stays behind it)
            lab, kode = _lb_policy_label(kr, body; n = 250, i = 1)
            kode == 1 && pw(P, "(/' ******** ERROR: MSPLABEL WAS TOO LONG; THE LABEL NOW READS:'/T13,'MSPLABEL = ',A)", rpad(lab, 40))
            kode == 2 && (errgro!(ms, 2; irecnt = kr.record_count); throw(PpeStop()))
            h.plab[n] = lab
            h.lhvdeb && pw(P, "(' IN HVIN: HVPLAB=',A,' LNHPLB(.,1:2)=',2I5)", rpad(lab, 40), length(lab), length(_plab2(h, n)))
            continue
        end
        slot = key == "TARGET  " ? h.target : key == "PRIORITY" ? h.priority : key in ("CREDIT  ", "UNITS   ") ? h.credit : nothing
        if slot === nothing
            pw(P, "(/' ******** ERROR: LEFT HAND SIDE OF EQUAL SIGN IS NOT A MSPOLICY KEYWORD.')"); rcdset!(ms, 1)
            continue
        end
        ast, irc, leaves = ev_compile(String(cex); s = ms)
        link = names.control.ev_x.ppe; names.control.ev_x.ppe = something(link, PpeLink(P, 0))
        for l in leaves; _ev_register_unknown!(names, l); end
        code = _tr_hvcode(P, h, ms, names, String(cex))
        names.control.ev_x.ppe = link
        irc > 0 ? (_algcmp_rpt(ms, ast); errgro!(ms, 12); slot[n] = nothing) :
                  (slot[n] = _ppe_slots(_ev_resolve_consts(ms, ast), names.control.compute_names); h.x[(:code, objectid(slot), n)] = code)
    end
    ppe_hvalid!(P, n)
    h.ixhrvp = something(findlast(!=(nothing), h.target), 0)
    h.lhvall = h.ixhrvp > 0
    h.lhvall || (h.lhier = false)
    h.lhier && _ppe_note_hier(P, h.ixhrvp, h.ixhrvp == 1)
    return
end
_ppe_note_hier(P, n, one) = pw(P, "(/' ********   NOTE:  POLICY HIERARCHY IN USE.  STANDS SELECTED UNDER POLICY',I3,' ',A)", n,
                               one ? "CAN NOT BE SELECTED UNDER ANY OTHER POLICY." : "ARE LIMITED TO STANDS NOT SELECTED UNDER POLICY 1.")

# ALGCMP turns the name of a user variable into its number in the list COMMON holds at that time; each stand has its own list. In a
# policy, "user variable k" is therefore variable k of the stand it is worked out for: kept as the name "#k".
function _ppe_walk(f, n)
    m = f(n); m === n || return m
    n isa EvCall && return EvCall(n.name, EvNode[_ppe_walk(f, a) for a in n.args])
    n isa EvTime && return EvTime(EvNode[_ppe_walk(f, a) for a in n.args])
    n isa EvBin && return EvBin(n.op, _ppe_walk(f, n.a), _ppe_walk(f, n.b))
    n isa EvUn && return EvUn(n.op, _ppe_walk(f, n.a))
    n isa EvFun && return EvFun(n.name, _ppe_walk(f, n.a), _ppe_walk(f, n.b))
    n isa EvPostfix && return EvPostfix(EvNode[_ppe_walk(f, a) for a in n.items])
    return n
end
_ppe_slots(ast, names) = _ppe_walk(ast) do n
    n isa EvVar || return n
    k = findfirst(==(n.name), names)
    return k === nothing ? n : EvVar("#$k")
end
_ppe_bind(ast, s) = _ppe_walk(ast) do n
    (n isa EvVar && startswith(n.name, '#')) || return n
    k = parse(Int, n.name[2:end])
    return EvVar(k <= length(s.control.compute_names) ? s.control.compute_names[k] : n.name)
end
_ppe_eval(s, ast; tr = nothing) = eval_event_rc(_ppe_bind(ast, s), EventCtx(Int(s.control.cycle) + 1, Int(current_cycle_year(s)), s); compute = true, tr)

const _PPE_AFTER = Set(["ATPA", "ATCUFT", "AMCUFT", "ABDFT", "ABA", "ACCF", "ATOPHT", "AADBH", "RTPA", "RTCUFT", "RMCUFT", "RBDFT", "ASDIMAX", "ASDI",
                        "ARDEN", "ADBHWTBA", "AHTWTBA", "ARDEN2", "ASCUFT", "RSCUFT", "ASDI2", "ASAWBIO", "ASAWCRB", "AMERBIO", "AMERCRB", "AABVBIO",
                        "AABVCRB", "AFOLBIO", "AFOLCRB", "RSAWBIO", "RSAWCRB", "RMERBIO", "RMERCRB", "RABVBIO", "RABVCRB", "RFOLBIO", "RFOLCRB", "AGMD"])
"HVALID: the checks at the end of a MSPOLICY block."
function ppe_hvalid!(P::PpeRun, n::Int)
    h = P.hv; ok = true
    h.lhvdeb && pw(P, "(/' IN HVALID, NHRVP=',I3)", n)
    if isempty(h.plab[n])
        ok = false; pw(P, "(/' MSPLABEL IS BLANK.')")
    else
        for i in 1:h.ixhrvp
            i == n && continue
            f = (h.lhier && i == 1) ? _plab2 : (g, k) -> g.plab[k]
            f(h, n) == f(h, i) && (ok = false; pw(P, "(/' THE MSPLABEL MATCHES THE ONE SPECIFIED FOR POLICY ',I2)", i))
        end
    end
    logic(m) = (m isa EvUn && m.op === :not) || (m isa EvBin && m.op in (:and, :or, :eq, :ne, :gt, :ge, :lt, :le))
    for (what, slot, bad) in (
            ("TARGET", h.target, m -> logic(m) || (m isa EvCall && m.name in (:SUMSTAT, :DBHDIST, :SPMCDBH, :BCCFSP, :ACCFSP))),
            ("PRIORITY", h.priority, m -> logic(m) || (m isa EvVar && m.name in _PPE_AFTER)),
            ("CREDIT", h.credit, m -> logic(m) || (m isa EvVar && m.name in _EV_PPE7)))
        good = true
        if slot[n] === nothing
            good = false; pw(P, "(/' THE " * what * " EXPRESSION IS MISSING OR WAS INCORRECTLY SPECIFIED.')")
        else
            _ppe_walk(m -> (bad(m) && (good = false); m), slot[n])
            good || pw(P, "(/' " * what * " EXPRESSION " * (what == "TARGET" ? " " : "") * "USES ILLEGAL VARIABLES AND/OR OPERATORS.')")
        end
        ok &= good
    end
    if !ok
        pw(P, "(/' ******** ERROR: MULTISTAND TREATMENT POLICY IS IGNORED.')"); rcdset!(P.ms, 3)
        h.target[n] = h.priority[n] = h.credit[n] = nothing; h.plab[n] = ""
    end
    return
end

# ── the start of a master cycle ───────────────────────────────────────────────────────────────────────────
_ppe_slset(t::PpeStand) = something(t.s.control.stand_labels, String[])
function _ppe_setlab!(t::PpeStand, v::Vector{String})
    t.s.control.stand_labels = v; t.labels = copy(v)
    return
end
struct _PpeTrialEnd <: Exception end

# A trial run on a copy of the stand, up to the event monitor's second phase: `f(s, phase)` is called when EVMON 1 and 2 are done.
# Messages count, reports do not. The copy as it was left is returned: what COMMON holds then.
function _ppe_trial(f, P::PpeRun, t::PpeStand; labels = nothing, selected = nothing)
    ppe_svs_get!(P, t; load_only = true)
    s, run = ppe_clone(P, t.s, t.run); ppe_dbs_path!(s, run, _PPE_NODB)
    l = ppe_link(s); l.ippcl = 2; l.quiet = false; m = _mrep(s)           # PRTRLS (2, 3) of the trial's CUTS writes its lists
    _ppe_mute_copy!(s)
    labels === nothing || (s.control.stand_labels = labels)
    selected === nothing ? ev_unset4!(s, 9) : ev_set4!(s, 9, selected)
    s.svs = nothing; s.control.svs_on = false
    l.hook = (st, ph) -> begin
        ph == 0 && (m.sec = nothing; m.out = ppo(P); dbg_evmon_open!(st, 1); return)     # DEBUG text of a trial: as it comes
        f(st, ph)
        (ph == 2 && l.proj === nothing) && throw(_PpeTrialEnd())
        return
    end
    try
        sum_step!(run, t.icyc - 1)
    catch e
        e isa _PpeTrialEnd || rethrow()
    end
    rcdset!(P.ms, Int(s.control.error_code))
    l.hook = nothing; l.proj = nothing
    return s
end
function _ppe_mute_copy!(s)
    m = _mrep(s); m.out = IOBuffer(); m.e[:gen] = IOBuffer[]; m.e[:regt] = IOBuffer(); m.e[:prt_off] = true
    m.e[:genid] = Dict{Symbol,IOBuffer}(k => IOBuffer() for k in keys(_genids(s)))
    return
end
@inline function ppe_hook!(s, ph::Int)
    l = ppe_link(s); (l === nothing || l.hook === nothing) && return
    l.hook(s, ph)
    return
end
# EVMON (1,2) once more, with SELECTED = 0 (hvthn1.f)
function _ppe_evmon1!(s)
    yr = Int(current_cycle_year(s)); fc = Int(s.control.cycle) + 1
    dbg_evmon_open!(s, 1)
    _ev_load_g1!(s, fc, yr); _ppe_ev_run!(s, fc, yr)
    return
end

"HVALOC: what each stand yields when it is left alone and when it is selected, the targets, and the selection."
function hvaloc!(P::PpeRun)
    h = P.hv; mi = P.micyc; nx = h.ixhrvp; ext = h.ihvext == 1; ms = P.ms
    fill!(h.trgets, 0f0); h.trgsts[1:8, :] .= 0f0
    (mi == 2 && h.lhier && count(!=(nothing), h.target) <= 1) && (h.lhier = false)
    ext && ppe_hvext_open!(P)
    pnote(P, "(/' Note: MSPolicy logic is starting.')"); tr = h.lhvdeb
    tr && pw(P, "(/' IN HVALOC, NOSTND=',I5,' MICYC=',I3)", nostnd(P), mi)
    mem = nothing
    for (ist, t) in enumerate(P.st)
        P.istnd = ist; hs = ppe_hvs(t)
        pnote(P, "(' Note: MSPolicy processing stand',I7,' (ID: ',A,') of',I7)", ist, rstrip(t.stdid), nostnd(P))
        tr && pw(P, "(' IN HVALOC, ISTND=',I6,' ID= ',A)", ist, t.stdid)
        ppe_getstd!(P, t); mem = t.s
        if mi == 2
            for k in 1:nx; t.ihvsta[k] = (h.target[k] !== nothing && _plab2(h, k) in _ppe_slset(t)) ? 1 : 0; end
        end
        more = any(!=(0), @view t.ihvsta[1:nx])
        tr && pw(P, "(/' IN HVALOC, ISTND=',I6,' LMORE=',L2,' ICYC=',I3,' IHVSTA(ISTND,1:15)=',15I2)", ist, more, t.icyc, t.ihvsta[1:nx]...)
        more || continue
        # the trial thinning: the priorities are worked out before SELECTED is set to 0
        mem = _ppe_trial(P, t) do s, ph
            if ph == 1
                w = ppweig(P, ist; tr = true); d = s.control.ev_tstv; v(n) = (x = get(d, n, 0f0); isnan(x) ? 0f0 : x)
                for k in 1:nx
                    hs.pri[k] = 0f0
                    t.ihvsta[k] == 0 && continue
                    x, irc = _ppe_eval(s, h.priority[k]; tr = _tr_hvalg(P, h.priority, k, s))
                    if irc < 1
                        hs.pri[k] = x
                    elseif !ext
                        rcdset!(ms, 4); errgro!(s, 21); t.ihvsta[k] = 0
                    end
                    for (i, nm) in enumerate(("BTPA", "BTCUFT", "BMCUFT", "BBDFT", "BBA", "ACC", "MORT")); h.trgsts[i, k] += v(nm) * w; end
                    h.trgsts[8, k] += w
                    tr && pw(P, "(/' IN HVALOC, IHV=',I3,' IRC=',I2,' IHVSTA=',I4,' WEIGHT=',E15.7,' HVPRI=',E15.7/'   TRGSTS(1:8,IHV)=',8E14.7)", k, irc, t.ihvsta[k], w,
                             hs.pri[k], h.trgsts[1:8, k]...)
                end
                tr && pw(P, "(/' IN HVALOC CALLING HVTHN1')")
                ev_set4!(s, 9, 0f0)
                h.lhier && (s.control.stand_labels = _ppe_lbrnls(something(s.control.stand_labels, String[]), [_plab2(h, 1)]))
                _ppe_evmon1!(s)
                _ppe_no_econ!(s)
            else
                for k in 1:nx
                    hs.thin[k] = 0f0
                    (h.target[k] === nothing || t.ihvsta[k] == 0) && continue
                    x, irc = _ppe_eval(s, h.credit[k]; tr = _tr_hvalg(P, h.credit, k, s))
                    if irc > 0
                        pw(P, "(/' COMPUTING CREDIT FAILED.')"); errgro!(s, 21); rcdset!(ms, 3); t.ihvsta[k] = 0
                    else
                        hs.thin[k] = x
                    end
                    tr && pw(P, "(/' IN HVTHN1: ISTND=',I4,' IHV=',I2,' IRC=',I2,' HVTHIN=',E15.7)", ist, k, irc, hs.thin[k])
                end
                h.lnedng && _ppe_dens!(hs, 1, s)
                tr && h.lnedng && pw(P, "(/' IN HVTHN1: ISTND=',I4,' BA=',F8.2,'; AVH=',F8.2,'; RELDEN=',F8.2)", ist, hs.ba[1], hs.aht[1], hs.ccf[1])
                ext && ppe_hvproj!(P, t, s, 1)
            end
        end
        tr && pw(P, "(/' IN HVALOC CALLING GETSTD')")
        P.pdebug && _tr_econ(P, ist, t.s, t.icyc, "ECNGET")                    # the stand is read again (hvaloc.f:245)
        tr && pw(P, "(/' IN HVALOC CALLING HVHRV1')")
        mem = _ppe_hvhrv1!(P, t, hs, mem)
    end
    P.lptst1 = true
    P.ptstv1[10] = Float32(P.miy[mi] - P.miy[mi-1])
    mem === nothing || (mem = ppe_clone(P, mem, nothing)[1])
    for k in 1:nx
        h.target[k] === nothing && continue
        P.ptstv1[8] = h.trgsts[8, k]; P.ptstv1[9] = h.trgsts[9, k]
        for i in 1:7; P.ptstv1[i] = P.ptstv1[8] > 0f0 ? h.trgsts[i, k] / P.ptstv1[8] : 0f0; end
        mem.control.cycle_year[1] = P.miy[1]                              # ALGEVL (…, MIY(1), MIY(MICYC-1))
        x, irc = eval_event_rc(_ppe_bind(h.target[k], mem), EventCtx(Int(mem.control.cycle) + 1, P.miy[mi-1], mem); compute = true,
                               tr = _tr_hvalg(P, h.target, k, mem; iy = (P.miy[1], P.miy[mi-1])))
        if irc >= 1
            rcdset!(ms, 3); errgro!(ms, 21); h.trgets[k] = 0f0
        else
            h.trgets[k] = x < 1f-20 ? 0f0 : x
        end
        h.trgsts[9, k] = h.trgets[k]
        tr && pw(P, "(/' IN HVALOC, IHV=',I3,' IRC=',I3,' TRGETS(IHV)=',E14.5)", k, irc, h.trgets[k])
    end
    ext && ppe_hvext_priority!(P)
    tr && pw(P, "(/' IN HVALOC CALLING HVSEL')")
    ppe_hvsel!(P)
    tr && pw(P, "(/' IN HVALOC CALLING HVDNSL')")
    ppe_hvdnsl!(P)
    return
end
_ppe_dens!(hs::PpeHvStand, i::Int, s) = (dn = _ev_dense(s); hs.ba[i] = dn.ba; hs.aht[i] = dn.avh; hs.ccf[i] = dn.relden; nothing)
_ppe_no_econ!(s) = (s.econ === nothing || (s.econ.active = false); nothing)       # LECON=.FALSE.

# HVHRV1: the trial harvest, once for each group of policies with the same first part of the label.
function _ppe_hvhrv1!(P::PpeRun, t::PpeStand, hs::PpeHvStand, mem)
    h = P.hv; nx = h.ixhrvp; ms = P.ms
    for k in 1:nx
        h.iunlab[k] = h.target[k] === nothing ? 0 : something(findfirst(i -> h.plab[i] != "" && _plab2(h, i) == _plab2(h, k), 1:k), k)
    end
    tr = h.lhvdeb; ist = P.istnd; tr && pw(P, "(/' IN HVHRV1, IUNLAB=',15I3)", h.iunlab[1:nx]...)
    done = fill(false, nx); iapply = 0
    for q in 1:nx
        (h.iunlab[q] <= 0 || done[q]) && continue
        if t.ihvsta[q] == 0
            hs.yld[q] = 0f0
            continue
        end
        iapply == h.iunlab[q] && continue
        (iapply > 0 && P.pdebug) && _tr_econ(P, P.istnd, t.s, t.icyc, "ECNGET")     # and for each further policy (hvhrv1.f:98)
        iapply = h.iunlab[q]
        lab = _ppe_slset(t)
        tr && pw(P, "(' IN HVHRV1: INQ=',I3,' IAPPLY=',I3,' ISTND=',I5,' CISNUM= ',A10,' HVPLAB=',A/T13,'SLSET=',A)", q, iapply, ist, t.cisn, h.plab[q], _ppe_lab(lab))
        for k in 1:nx; h.iunlab[k] == iapply || (lab = _ppe_lbrnls(lab, isempty(h.plab[k]) ? String[] : [_plab2(h, k)])); end
        tr && pw(P, "(' IN HVHRV1: NEW SLSET=',A)", _ppe_lab(lab))
        mem = _ppe_trial(P, t; labels = lab, selected = 1f0) do s, ph
            ph == 1 && return _ppe_no_econ!(s)
            d = s.control.ev_tstv
            icc = hvccut(Float32(get(d, "ATPA", 0f0)), Float32(get(d, "ATOPHT", 0f0)), h.dctpa, h.dctop)
            tr && pw(P, "(' IN HVCCUT, TSTV2(1&7)=',2F10.3,' DCTPA,DCTOP=',2F10.3,' IMCCUT=',I2)", Float32(get(d, "ATPA", 0f0)), Float32(get(d, "ATOPHT", 0f0)), h.dctpa,
                     h.dctop, icc)
            for k in q:nx
                if t.ihvsta[k] == 0
                    hs.yld[k] = 0f0
                elseif !done[k] && h.iunlab[k] == iapply
                    x, irc = _ppe_eval(s, h.credit[k]; tr = _tr_hvalg(P, h.credit, k, s))
                    if irc > 0
                        rcdset!(ms, 3); errgro!(s, 21); hs.yld[k] = 0f0
                    else
                        hs.yld[k] = x; t.ihvsta[k] = icc
                    end
                    done[k] = true
                    tr && pw(P, "(/' IN HVHRV1: ISTND=',I4,' IHV=',I2,'; IRC=',I2,'; IHVSTA=',I4,'; HVYLDS=',E15.7)", ist, k, irc, t.ihvsta[k], hs.yld[k])
                end
            end
            h.lnedng && _ppe_dens!(hs, 2, s)
            h.ihvext == 1 && ppe_hvproj!(P, t, s, 2)
        end
    end
    tr && h.lnedng && pw(P, "(/' IN HVHRV1: ISTND=',I4,' BA=',F8.2,'; AVH=',F8.2,'; RELDEN=',F8.2)", ist, hs.ba[2], hs.aht[2], hs.ccf[2])
    return mem
end

"HVSEL: the selection for each policy and its report."
function ppe_hvsel!(P::PpeRun)
    h = P.hv; n = nostnd(P); nx = h.ixhrvp; ms = P.ms; st = P.st
    h.lhvdeb && pw(P, "(/' IN HVSEL: LHIER,LHVMXC,LHVUNT=',3L2)", h.lhier, h.lhvmxc, h.lhvunt)
    y = _metric_variant(P.variant) ? FT3PACRE_TO_M3PHA : 1f0                # metric/ppbase/hvsel.f: every credit is printed as cubic metres per hectare
    f10 = "(/' ********  ERROR: MAX CONTIGUOUS CLEARCUT " * (y == 1f0 ? "ACRES" : "HECTARES") * " CONSTRAINT NO LONGER BEING USED.  ',A,' DATA ERROR.')"
    if h.lhvmxc
        ids = [t.stdid for t in st]; ix = _c26sort(ids)
        what = ppe_splaex!(P.sp, ids, ix) != 0 ? "AREAS" : ppe_spnbex!(P.sp, ids, ix) != 0 ? "NEIGHBORS" : ""
        isempty(what) || (pw(P, f10, what); rcdset!(ms, 2); h.lhvmxc = false)
    end
    (h.lhvmxc || h.lhier) && (h.lprtct = false)
    ord = Int32.(1:n); lod = true
    for k in 1:nx
        h.target[k] === nothing && continue
        sta = [t.ihvsta[k] for t in st]; pri = [ppe_hvs(t).pri[k] for t in st]
        yld = [ppe_hvs(t).yld[k] for t in st]; thn = [ppe_hvs(t).thin[k] for t in st]
        icprt = 0
        areas = h.lhvmxc ? Float32[something(ppe_splaar(P.sp, i), NaN32) for i in 1:n] : nothing
        _, part, hrv, thy = hvsel!(sta, pri, yld, thn, h.trgets[k]; lprtct = h.lprtct, lhvmxc = h.lhvmxc, hvmxcc = h.hvmxcc, areas,
                                   border = (i, j) -> something(ppe_spnbbd(P.sp, i, j), -1f0), ihvext = h.ihvext == 1, isnsrt = ord, lodsrt = lod,
                                   units = h.lhvunt ? [t.mgmid for t in st] : nothing,
                                   policy1 = (h.lhier && k > 1) ? [t.ihvsta[1] for t in st] : nothing, on_split = i -> (icprt = i),
                                   on_cntg_error = () -> (pw(P, f10, "AREAS OR NEIGHBORS"); rcdset!(ms, 2); h.lhvmxc = false),
                                   tr = h.lhvdeb ? (P, k) : nothing)
        h.lhvdeb && pw(P, "(/' IN HVSEL: IHV=',I3,' NOSTND=',I4,' LHVOUT(IHV)=',L1)", k, n, h.lhvout[k])
        lod = false; h.hvpart[k] = part
        for i in 1:n; st[i].ihvsta[k] = sta[i]; end
        P.isnsrt = Int.(ord)
        (h.lhvdeb || h.lhvout[k]) && ((hrv, thy) = _ppe_hvrep(P, k, ord, sta, pri, yld, thn, part, icprt, hrv, thy))
        if h.johvds[k] > 0
            io = ppe_unit(P, h.johvds[k])
            ffmt(io, "('-9MS1',2I5,2I3,L2,4(1X,A)/'-9MS2',4E14.7)", count(!=(0), sta), P.miy[P.micyc-1], P.micyc - 1, k, h.lhier,
                 rpad(variant_code(P.variant), 7), P.date, P.time, h.plab[k], h.trgets[k] * y, hrv * y, thy * y, part)
            for i in ord
                sta[i] == 0 && continue
                ffmt(io, "(A26,1X,A4,2E11.4,1X,A1)", st[i].stdid, st[i].mgmid, pri[i], (sta[i] == 2 ? thn[i] : yld[i]) * y, string("ENYP"[sta[i]]))
            end
        end
        h.ihvext == 1 ? ppe_hvext_selected!(P) : (P.jexopt = -1)
    end
    return
end
function _ppe_hvrep(P::PpeRun, k, ord, sta, pri, yld, thn, part, icprt, hrv, thy)
    h = P.hv; st = P.st; y = _metric_variant(P.variant) ? FT3PACRE_TO_M3PHA : 1f0; sel = ("ERROR", "  NO ", "  YES", "**YES")
    pw(P, "(//' YEAR=',I5,'  MASTER CYCLE=',I2,'  POLICY=',I2,'  TARGETED RESOURCE=',E15.7,'  MSPLABEL= ',A)", P.miy[P.micyc-1], P.micyc - 1, k,
       h.trgets[k] * y, h.plab[k])
    h.lhier && pw(P, "(' NOTE:  POLICY HIERARCHY IN USE.  STANDS SELECTED UNDER POLICY',I3,' ',A)", k,
                  k == 1 ? "CAN NOT BE SELECTED UNDER ANY OTHER POLICY." : "ARE LIMITED TO STANDS NOT SELECTED UNDER POLICY 1.")
    thy = max(thy, 0f0); hrv = max(hrv, 0f0)
    if h.trgets[k] <= 0f0
        pw(P, "(' SELECTED RESOURCE=',E14.7,'  NON-SELECTED RESOURCE SUPPLY=',E14.7,'  TOTAL=',E14.7)", hrv * y, thy * y, (hrv + thy) * y)
        return hrv, thy
    end
    pw(P, "(2(1X,60('-'),1X)/2(' STDIDENT',19X,'MGMT  PRIORITY    CREDIT   SELECT ')/2(' ',26('-'),   ' ---- ---------- ---------- ------ '))")
    rows = Any[]
    for i in ord
        sta[i] == 0 && continue
        append!(rows, Any[st[i].stdid, st[i].mgmid == "NONE" ? "    " : st[i].mgmid, pri[i], (sta[i] == 2 ? thn[i] : yld[i]) * y, sel[sta[i]]])
        length(rows) == 10 && (pw(P, "(2(1X,A26,1X,A4,2E11.4,1X,A5,2X))", rows...); empty!(rows))
    end
    isempty(rows) || pw(P, "(2(1X,A26,1X,A4,2E11.4,1X,A5,2X))", rows...)
    icprt > 0 && pw(P, "(/' **YES= ',F5.1,' PERCENT OF STAND ',A,' WILL BE SELECTED.  THE REMAINING PORTION IS NOT SELECTED.')", part * 100f0, st[icprt].stdid)
    pw(P, "(1X)")
    pw(P, "(' SELECTED RESOURCE=',E14.7,'  NON-SELECTED RESOURCE SUPPLY=',E14.7,'  TOTAL=',E14.7,:,'  PERCENT OF TARGET=',F6.1)", hrv * y, thy * y, (hrv + thy) * y,
       ((hrv + thy) / h.trgets[k]) * 100f0)
    return hrv, thy
end

"HVDNSL: the average density over all stands, each as it will be after its harvest."
function ppe_hvdnsl!(P::PpeRun)
    h = P.hv; h.lnedng || return
    a = b = c = 0f0
    for (i, t) in enumerate(P.st)
        hs = ppe_hvs(t)
        h.lhvdeb && pw(P, "(' IN HVDNSL, I=',I4,'; IHVSTA(I,1)=',I3,'; HVDBA(I,1:2)=',2F8.2,'; HVDAHT(I,1:2)=',2F8.2,'; HVDCCF(I,1:2)=',2F8.2)", i, t.ihvsta[1],
                       hs.ba[1], hs.ba[2], hs.aht[1], hs.aht[2], hs.ccf[1], hs.ccf[2])
        t.ihvsta[1] == 3 && (hs.ba[1] = hs.ba[2]; hs.aht[1] = hs.aht[2]; hs.ccf[1] = hs.ccf[2])
        a += hs.ba[1]; b += hs.aht[1]; c += hs.ccf[1]
    end
    f = Float32(nostnd(P)); h.axx = (a / f, b / f, c / f)
    h.lhvdeb && pw(P, "(' IN HVDNSL, AXXBA=',F8.2,'; AXXHT=',F8.2,'; AXXCCF=',F8.2,'; NOSTND=',I6)", h.axx..., nostnd(P))
    return
end

"HVNEDN: PDBAN and PDCCFN, what the six neighbours on a hexagon grid add to the density of a stand."
function ppe_hvnedn!(P::PpeRun, t::PpeStand, ist::Int)
    h = P.hv; x = t.s.control.ev_x
    x.ppe_dens = nothing                                                 # LNEDNS=.FALSE.
    h.lnedng || return
    sl = t.s.plot.slope; as = t.s.plot.aspect
    xmn = 0.4f0 * sl; xmx = 0.6f0 + xmn; xmn = 0.6f0 - xmn
    b = (xmx - xmn) * 0.5f0
    p = (xmn + b) + (b * fcos(as))
    b = (p - 0.2f0) * 0.5f0
    r = sqrt(13865.58f0 * h.hxsize)
    sx = fexp(-(0.3f0 * h.hxsize)^3)
    pc = pb = 0f0; aht0 = ppe_hvs(t).aht[1]
    for (nei, dir) in enumerate((-1f0, -0.5f0, 0.5f0, 1f0, 0.5f0, -0.5f0))
        q = ppe_hxindx(nei, ist, nostnd(P))
        ba, aht, ccf = q == 0 ? h.axx : (g = ppe_hvs(P.st[q]); (g.ba[1], g.aht[1], g.ccf[1]))
        wh = max(0f0, aht - aht0)
        eff = ((1 - fpow(10f0, -wh / r)) * sx) * ((0.2f0 + b) + (b * dir)) * 0.166667f0
        pc += eff * ccf; pb += eff * ba
        h.lhvdeb && pw(P, "(' IN HVNEDN, ISTND=',I4,'; NEIPTR=',I4,'; XXBA=',F8.2,'; XXCCF=',F8.2,'; XXWH=',F8.2,'; EFF=',F8.4)", ist, q, ba, ccf, wh, eff)
    end
    h.lhvdeb && pw(P, "(' IN HVNEDN, ISTND=',I4,'; PDCCFN=',F8.2,'; PDBAN=',F8.2)", ist, pc, pb)
    x.ppe_dens = (pb, pc)
    return
end

# ── the split of the selected stands ──────────────────────────────────────────────────────────────────────
"HVUPST: IHVSTA of a new branch from the stand it came from and its own labels."
function hvupst!(P::PpeRun, iorg::Int, inew::Int)
    h = P.hv; a = P.st[iorg].ihvsta; t = P.st[inew]; lab = something(t.labels, String[])
    tr = h.lhvdeb; tr && pw(P, "(/' IN HVUPST, LHIER= ',L2,' IORGST=',I5,' INEWST=',I5)", h.lhier, iorg, inew)
    tr && pw(P, "(' IN HVUPST.1 IHVSTA=',15I3)", a[1:h.ixhrvp]...)
    for k in 1:h.ixhrvp
        v = h.target[k] === nothing ? 0 : a[k]
        if v != 0 && (!h.lhier || k > 1)
            v = (v >= 1 && _plab2(h, h.iunlab[k]) in lab) ? 1 : 0
        end
        t.ihvsta[k] = v
    end
    tr && pw(P, "(' IN HVUPST.2 IHVSTA=',15I3)", t.ihvsta[1:h.ixhrvp]...)
    return
end

"HVSTSL: SELECTED for the coming cycles."
function ppe_hvstsl!(P::PpeRun, t::PpeStand, ist::Int)
    h = P.hv; v = t.ihvsta; nx = h.ixhrvp; s = t.s
    tr(k) = h.lhvdeb && pw(P, (k == 1 ? "(/' IN HVSTSL.1" : "(' IN HVSTSL.2") * " LHIER= ',L2,' ISTND=',I5,' IHVSTA(ISTND,1:15)=',15I2)", h.lhier, ist, v[1:nx]...)
    tr(1)
    if h.lhier
        if v[1] == 3
            ev_set4!(s, 9, 1f0)
            for k in 2:nx; v[k] == 2 && (v[k] = 1); end
        elseif v[1] == 2
            ev_set4!(s, 9, 0f0)
            for k in 2:nx
                v[k] == 3 && ev_set4!(s, 9, 1f0)
                v[k] >= 2 && (v[k] = 1)
            end
        end
    else
        k = findfirst(>=(2), @view v[1:nx])
        k === nothing ? ev_unset4!(s, 9) : ev_set4!(s, 9, v[k] == 2 ? 0f0 : 1f0)
        for i in 1:nx; v[i] >= 2 && (v[i] = 1); end
    end
    tr(2)
    ppe_hvnedn!(P, t, ist)
    return
end

"HVREPS: a stand selected in part, or under some policies and not under others, is split."
function hvreps!(P::PpeRun, t0::PpeStand)
    h = P.hv; nx = h.ixhrvp; ist0 = P.istnd; v0 = t0.ihvsta
    cnt = zeros(Int, 4); ntot = 0; node = 0; tr = h.lhvdeb
    final(i) = (tr && pw(P, "(' IN HVREPS: NTOTRS=',I4,' ISTND=',I4)", ntot, i); ppe_hvstsl!(P, t0, ist0))
    tr && pw(P, "(/' IN HVREPS: LHIER,ISTND=',L2,I5,' NPLT=',A8/T13,'SLSET=',A)", h.lhier, ist0, first(rpad(t0.stdid, 8), 8), _ppe_lab(something(t0.labels, _ppe_slset(t0))))
    while true
        fill!(cnt, 0)
        for k in (h.lhier ? 2 : 1):nx
            (h.target[k] !== nothing && 0 < v0[k] <= 4) && (cnt[v0[k]] += 1)
        end
        tr && pw(P, "(' IN HVREPS: NHVRPS(1:4)=',4I4,' IHVSTA(',I5,',1:15)=',15I2)", cnt..., ist0, v0[1:nx]...)
        cnt[1] > 0 && (ev_unset4!(t0.s, 9); return)
        ntot = (cnt[2] > 0) + (cnt[3] > 0) + cnt[4] * 2
        tr && pw(P, "(' IN HVREPS: NTOTRS=',I4)", ntot)
        (h.lhier && ntot == 1) && break
        ntot <= 1 && return final(ist0)
        node = ppe_ritcol(t0.cisn[5:11])
        tr && pw(P, "(' IN HVREPS: NOSTND=',I5,' NODE=',I5,' LPRTCT=',L2)", nostnd(P), node, h.lprtct)
        (nostnd(P) + ntot - 1 > PPE_MXSTND || ntot > 9 || node >= 7) || break
        pw(P, "(/' REQUESTED REPS (MAX IS 9)=',I3,' TARGET STAND COUNT (MAX IS ',I4,')=',I4,' NODE COUNT (MAX IS 7)=',I2)", ntot, PPE_MXSTND,
           nostnd(P) + ntot - 1, node)
        f50 = "(/' ******** ',A,':  ',A,' HAS BEEN STOPPED DUE TO A LACK OF SPACE FOR STAND REPLICATES.')"
        if h.lprtct && cnt[4] > 0
            h.lprtct = false; rcdset!(P.ms, 3); pw(P, f50, "WARNING", "SELECTING PORTIONS OF STANDS")
            for k in 1:nx; v0[k] == 4 && (v0[k] = h.hvpart[k] > 0.5f0 ? 3 : 2); end
        else
            rcdset!(P.ms, 4); pw(P, f50, "ERROR", "MULTISTAND POLICY SCHEDULING"); h.lhvall = false
            return
        end
    end
    lab0 = copy(_ppe_slset(t0)); pnt = [ist0]; nrp = 0
    if h.lhier && ntot == 1
        v0[1] == 3 && (cnt[3] = 1; cnt[2] = 0)
    else
        ppe_misprt!(P, t0)
        nrp = 1; node += 1
        cisn = t0.cisn = ppe_add1(t0.cisn, node); t0.phase = 0
        for _ in 2:ntot
            cisn = ppe_add1(cisn, node)
            u = ppe_copy_stand(P, t0); u.cisn = cisn
            push!(P.st, u); push!(P.isnsrt, nostnd(P)); push!(pnt, nostnd(P)); ppe_link(u.s).istnd = nostnd(P)
        end
    end
    tr && pw(P, "(' IN HVREPS: IRPNT(1:',I3,')=',9I7)", ntot, pnt...)
    for itr in 2:4
        tr && pw(P, "(' IN HVREPS: NHVRPS(',I2,')=',I4)", itr, cnt[itr])
        cnt[itr] == 0 && continue
        last = 0; k = 0; skip = false
        while (k += 1) <= nx && !skip
            irp4 = 0; i4 = 0
            while true                                                   # 110
                nrp += 1; nrp > ntot && (nrp = 1)
                ist = last = pnt[nrp]; t = P.st[ist]; v = t.ihvsta
                tr && pw(P, "(' IN HVREPS: NRP,ISTND=',2I5)", nrp, ist)
                if itr == 4
                    if v[k] != 4
                        nrp -= 1; break                                  # GOTO 190: the next policy
                    end
                    irp4 += 1
                    if irp4 > 1                                          # 180: the part that is not selected
                        t.brchwt *= 1f0 - h.hvpart[k]
                        v[1:nx] .= 0; v[k] = 2
                        tr && pw(P, "(' IN HVREPS: ISTND=',I4,' I4ST1=',I4)", ist, i4)
                        _ppe_setlab!(t, copy(_ppe_slset(P.st[i4]))); ist == ist0 || _tr_putstd(P, ist, t)
                        skip = true; last = 0                            # GOTO 220
                        break
                    end
                    i4 = ist
                    del = [v[j] <= 1 ? 0 : j == k ? -j : j for j in 1:nx]
                else
                    del = [v[j] <= 1 ? 0 : v[j] == itr ? -j : j for j in 1:nx]
                end
                if tr
                    pw(P, "(' IN HVREPS: ITRPS,IHV=',2I3,' IDELAB(1:',I2,')=',15I3)", itr, k, nx, del...); pw(P, "(T13,'IUNLAB(1:',I2,')=',15I3)", nx, h.iunlab[1:nx]...)
                end
                gone = (h.lhier && itr == 2 && v[1] == 2) ? [1] : Int[]
                for q in 1:nx
                    del[q] > 0 || continue
                    any(j -> h.iunlab[q] == h.iunlab[j] && del[j] < 0, 1:nx) && continue
                    h.iunlab[q] in gone || push!(gone, h.iunlab[q])
                end
                lab = copy(lab0)
                for g in gone; lab = _ppe_lbrnls(lab, [_plab2(h, g)]); end
                _ppe_setlab!(t, lab)
                if tr
                    pw(P, "(' IN HVREPS: NDLB=',I2)", length(gone)); isempty(gone) || pw(P, "(T13,'IDLB(1:NDLB)=',9I4)", gone...)
                    pw(P, "(' IN HVREPS: SLSETS(ISTND)=',A)", _ppe_lab(lab)); pw(P, "(' IN HVREPS: SLSET=',A)", _ppe_lab(lab))
                    pw(P, "(' IN HVREPS: BRCHWT=',F10.6)", t.brchwt); pw(P, "(' IN HVREPS: HVPART=',F10.6)", h.hvpart[k])
                end
                ist == ist0 || _tr_putstd(P, ist, t)
                itr == 4 || (skip = true; break)                         # GOTO 200
                t.brchwt *= h.hvpart[k]
                v[1:nx] .= 0; v[k] = 3
            end
        end
        last == 0 && continue
        v = P.st[last].ihvsta                                            # 200
        if h.lhier
            v[1] == 2 && (for j in 2:nx; v[j] == itr || (v[j] = 0); end)
        else
            for j in 1:nx; v[j] == itr || (v[j] = 0); end
        end
        tr && pw(P, "( ' IN HVREPS: ISTND=',I5,' IHVSTA(ISTND,1:15)=',15I2)", last, v[1:nx]...)
    end
    ntot > 1 && ppe_sort!(P)
    final(ist0)
    return
end

"HVFXLB: with a hierarchy, the labels a stand lost for this master cycle are given back."
function hvfxlb!(P::PpeRun, ist::Int)
    h = P.hv
    t = P.st[ist]; v = t.ihvsta; lab = _ppe_slset(t)
    tr(f) = h.lhvdeb && (pw(P, f * " LHIER= ',L2/T14,'SLSET=',A)", h.lhier, _ppe_lab(lab)); pw(P, "(T14,'IHVSTA=',15I3)", v[1:h.ixhrvp]...))
    tr("(/' IN HVFXLB.1")
    h.lhier || return
    function add(k)
        u = _lb_union(copy(lab), [_plab2(h, k)])
        _plab2(h, k) in u ? (lab = u) :                                  # LBUNIN ran out of space
            (h.lhvdeb = true; pw(P, k == 1 ? "(' IN HVFXLB, IRC=',I2)" : "(' IN HVFXLB, IHV,IRC=',2I2)", (k == 1 ? (1,) : (k, 1))...))
        return
    end
    if v[1] == 2
        add(1); v[1] = 1
    elseif v[1] == 3
        for k in 2:h.ixhrvp; v[k] == 1 && add(k); end
        v[1] = 1
    end
    tr("(' IN HVFXLB.2")
    _ppe_setlab!(t, lab)
    return
end
