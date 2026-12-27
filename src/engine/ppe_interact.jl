# =============================================================================
# ppe_interact.jl — PPE mode 2: master cycles in which the stands act on each other (ppmain.f, gpload.f, alstd1.f, alstd2.f; the
# Westwide Pine Beetle model bmsetp.f, bmsdit.f, bmdrv.f, bmkill.f), and option templates (mstrpt.f, mstrgt.f).
#
# In mode 2 a stand grows one cycle in two parts: GRINCR (phase 1), then, when every stand has done its phase 1 and the beetle has run
# over the landscape, GRADD (phase 2). FVS stores the stand in between; here its cycle is a task that waits at PPEWwpbSeam.
# =============================================================================

"One stand's cycle in mode 2. `at`: it has reached the end of GRINCR (or has finished without); `go`: BMDRV is done, GRADD may start."
mutable struct PpeCycleTask
    ist::Int
    task::Any
    at::Channel{Nothing}
    go::Channel{Nothing}
    order::Any                       # the record order of BMSDIT, used by BMKILL
    cv::Any                          # BMKILL's OCVREM(7) addends
end

"The pine beetle's state in a landscape run: BMCOM's landscape part and the stand arrays."
struct PpeBeetle
    ctx::WwpbPpeCtx
    bm::Vector{WwpbStand}
    hostf::Any
end

"BMSETP (alstd1.f), once per master cycle, whatever the modes of its stands."
function ppe_bmsetp!(P::PpeRun)
    P.wwpb === nothing && return
    ids = [rpad(t.stdid, 26) for t in P.st]
    if P.wctx === nothing
        c = WwpbPpeCtx(P.wwpb; miy = P.miy, micyc = P.micyc, bmend = 0, sarea = zeros(Float32, length(ids)), stdids = ids, locs = P.sp.las)
        bm = [WwpbStand() for _ in 1:max(length(ids), WWPB_MXSTND)]
        for st in bm; st.grfstd = 0f0; st.rvdnst = 0f0; end                # BMCOM starts zeroed
        P.wctx = PpeBeetle(c, bm, _ppe_hostf(P.wwpb))
    end
    b = P.wctx::PpeBeetle; c = b.ctx
    c.stdids = ids; c.miy = copy(P.miy); c.micyc = P.micyc
    bmsetp!(c, b.bm)
    if c.cancelled
        if P.wwpb.pbspec == 4                                             # not in FVS, see _wwpb_species!
            pw(P, "(/' ******** ERROR:  MPB/WPB/I DISPERSAL',' MODEL RUN SCHEDULED FOR ',I4,' WAS CANCELLED '/T19," *
                  "'BEETLE SPECIES CODE 4 CANNOT BE SIMULATED.')", P.miy[P.micyc-1])
        else
            pw(P, "(/' ******** ERROR:  MPB/WPB/I DISPERSAL',' MODEL RUN SCHEDULED FOR ',I4,' WAS CANCELLED '/T19," *
                  "'DUE TO A LACK OF REQUIRED SPATIAL DATA.')", P.miy[P.micyc-1])
        end
        rcdset!(P.ms, 2)
    end
    _wwpb_w!(c)
    return
end

"Phase 1 of stand `t` in mode 2: GETSTD, GRINCR, BMSDIT, PUTSTD."
function ppe_phase1!(P::PpeRun, t::PpeStand)
    x = PpeCycleTask(P.istnd, nothing, Channel{Nothing}(1), Channel{Nothing}(1), nothing, nothing)
    b = P.wctx::Union{Nothing,PpeBeetle}
    seam = PPEWwpbSeam(function (s, prob, wk2)
            b === nothing || (x.order = _ppe_bmsdit!(b.ctx, b.bm, x.ist, s, P.miy[1], b.hostf))
            ppe_svs_put!(P, t)
            put!(x.at, nothing); take!(x.go)
            ppe_svs_get!(P, t)
            b === nothing && return
            x.cv = bmkill_ppe!(b.ctx, b.bm, x.ist, s.trees, wk2; order = x.order, hspec = b.ctx.p.hspec)
            (x.cv === nothing || !(s.svs isa SVSState)) ||
                svs_svmort!(s, 2, b.ctx.btkl[1:s.trees.n], P.miy[P.micyc-1]; prob = prob)    # bmkill.f:309
        end, () -> x.cv, s -> nothing)
    ppe_svs_get!(P, t)
    x.task = @async try
        ppe_cycle!(P, t; seam)
    finally
        isready(x.at) || put!(x.at, nothing)
    end
    take!(x.at)
    istaskfailed(x.task) && fetch(x.task)
    t.hv[:cycle] = x
    return
end

"ALSTD2 and phase 2 of every stand in mode 2."
function ppe_interact!(P::PpeRun)
    b = P.wctx::Union{Nothing,PpeBeetle}
    b === nothing || bmdrv_ppe!(b.ctx, b.bm)
    pnote(P, "(/' Note: Starting phase 2 processing for cycle',I3)", P.micyc - 1)
    md = P.st[P.istnd].ipmode                                             # IPMODI is still that of phase 1's last stand
    for (k, ist) in enumerate(copy(P.isnsrt))
        t = P.st[ist]
        haskey(t.hv, :cycle) || continue
        P.istnd = ist; ppe_getstd!(P, t)
        _ppe_note_stand(P, k, t, 2; mode = md)
        x = pop!(t.hv, :cycle)::PpeCycleTask
        put!(x.go, nothing); fetch(x.task)
        P.hv.lhvall && hvfxlb!(P, ist)
        P.leorun ? ppe_groend!(P, t) : ppe_svs_put!(P, t)
    end
    return
end

# ── option templates ─────────────────────────────────────────────────────────────────────────────────────────
# MSTRPT keeps the whole option store (COMMON OPCOM) of a stand and MSTRGT gives it to every stand that is read after it: activities,
# events with their activity groups and labels, the stand's own labels, and the names of the COMPUTE variables.

"MSTRPT. LBDSET has given the groups without a label the stand's labels by then."
function ppe_template_store!(P::PpeRun, s::StandState)
    c = s.control; x = c.ev_x; fs = s.fire
    P.template = deepcopy((
        lists = map(v -> v === nothing ? nothing : copy(v), _ev_containers(s)),
        conds = c.conditionals, names = c.compute_names, vars = c.compute_vars, ag = [g === nothing || isempty(g) ? c.stand_labels : g for g in c.ag_groups], lbsets = c.lbsets, labels = c.stand_labels,
        seq = c.acts.seq, uses = x.uses, ievt = x.ievt, op = _mrep(s).op, ctstv5 = get(_mrep(s).e, :ctstv5, nothing),
        ffe = fs === nothing ? nothing : fs.acts, econ = s.econ === nothing || s.econ.calc === nothing ? nothing : s.econ.calc.events))
    return
end

"""
MSTRGT, before the stand's keywords are read. Activities of extensions (fire, climate, economics) are put in by `ppe_template_merge!`
when the keywords are read, if the stand uses the extension: FVS keeps them in the same store, but nothing looks at them otherwise.
"""
function ppe_template_load!(P::PpeRun, s::StandState)
    P.template === nothing && return nothing
    tm = deepcopy(P.template); c = s.control; x = c.ev_x
    for (k, v, w) in zip(_EV_KINDS, _ev_containers(s), tm.lists)
        (k in (:fire, :climate) || v === nothing || w === nothing) || append!(v, w)
    end
    append!(c.conditionals, tm.conds); append!(c.compute_names, tm.names); merge!(c.compute_vars, tm.vars)
    append!(c.ag_groups, tm.ag); c.lbsets = tm.lbsets; c.stand_labels = tm.labels
    c.acts.seq = tm.seq; union!(x.uses, tm.uses); x.ievt = tm.ievt
    m = _mrep(s); m.op = tm.op; tm.ctstv5 === nothing || (m.e[:ctstv5] = tm.ctstv5)
    return tm
end
function ppe_template_merge!(s::StandState, tm)
    tm === nothing && return
    i = findfirst(==(:fire), _EV_KINDS); j = findfirst(==(:climate), _EV_KINDS)
    fs = s.fire
    if fs !== nothing
        tm.lists[i] === nothing || prepend!(fs.fire_schedule, tm.lists[i])
        tm.ffe === nothing || prepend!(fs.acts, tm.ffe)
        _fire_sync!(fs)
    end
    (s.climate === nothing || tm.lists[j] === nothing) || prepend!(s.climate.acts, tm.lists[j])
    (s.econ === nothing || s.econ.calc === nothing || tm.econ === nothing) || prepend!(s.econ.calc.events, tm.econ)
    return
end

"""
Reports of extensions that FVS writes to its general report file or to a file of their own while the stand runs and that this engine keeps
with the stand.
"""
function _ppe_flush_reports!(P::PpeRun, s::StandState)
    s.control.fatal || mr_fire_tables!(s)
    rd = s.root_disease
    rd isa RootDiseaseState || return
    for g in rd.genrpt, l in (g === :det ? rd.det_lines : g === :pr ? rd.pr_lines : rd.bbout_lines); println(gen_open!(s, g), l); end
    for (path, lines) in ((rd.isd_path, rd.isd_lines), (rd.rrecho_path, rd.rrecho_lines), (rd.smc_path, rd.smc_lines))
        isempty(lines) || ppe_write_file!(P, path, join(l * "\n" for l in lines))
    end
    return
end
"A file that stays open for the whole run: the first text replaces what was there, later ones are added."
ppe_write_file!(P::PpeRun, path::AbstractString, txt::AbstractString) =
    (open(io -> print(io, txt), path, path in P.written ? "a" : "w"); push!(P.written, path); nothing)
