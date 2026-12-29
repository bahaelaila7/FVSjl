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

# BMSDIT for stand `i` at the end of its phase 1. Returns the species-major record order, which BMKILL walks too.
function ppe_bmsdit!(c, bm, i::Int, s, miy1::Int, hostf)
    p = c.p; t = s.trees; nstd = Int(p.bmstnd)
    # The BM arrays are indexed three ways, exactly as FVS does (docs/FVS_SOURCE_BUGS.md, WWPB under PPE item 1):
    # BMSDIT/BMKILL at the stand's DISPERSE-list position (OPBISR), the DO-40/45 routines at SINDX = BMSDIX(ISTD)
    # (a PPE stand number), BMHIST/stand-list keywords at the PPE stand number. They agree only when DISPERSE
    # lists the stands 1..N in order (a later layout needs the bmout.f ISTP=0 crash fix, livecrash_bmout_istp0).
    ind1 = _ind1_order(s)
    ord = Tuple{Int,Vector{Int}}[]
    for r in ind1
        sp = Int(t.species[r])
        (isempty(ord) || ord[end][1] != sp) && push!(ord, (sp, Int[]))
        push!(ord[end][2], r)
    end
    nstd > 0 || return ord                                            # bmsdit.f: BMSTND <= 0 => return
    ib = something(findfirst(==(i), view(c.bmsdix, 1:nstd)), 0)       # OPBISR
    (ib > 0 && c.stock[ib]) || return ord
    lbm = c.micyc == 2 ? Bool[bmdam(view(t.damage, :, r), Int(t.mort_code[r]); linvon = p.linvon,
                                     dedyrs = Int(p.dedyrs), miy1 = miy1,
                                     iy1 = Int(s.control.cycle_year[1])) for r in 1:t.n] : nothing
    bmsdit!(bm[ib], t, c.w, hostf; ispfll = p.ispfll, habtyp = Int(s.plot.habitat_code),
            slope = s.plot.slope, order = collect(ind1), lbmdam = lbm, micyc = c.micyc)
    for k in 1:4                                                      # the stand's own tables (BMIN), bmsdit.f:2000
        q = wwpb_table_due!(s, k); q === nothing && continue
        jyr, ny, incr = q
        c.bo_req[(k, ib)] = (jyr, trunc(Int, jyr + ny), max(trunc(Int, incr), 1))
    end
    _bmt(c, "(' IN BMSDIT: ISTND=',I4,'; IBMSTD=',I4,'; TOT BAH=',F10.3,'; TOT BANH=',F10.4)", i, ib, bm[ib].bah[WWPB_NSCL+1], bm[ib].banh[WWPB_NSCL+1])
    return ord
end
"Table `k` of BMIN (1 MAINOUT … 4 VOLOUT), if it is due in this cycle: its year, number of years and step. The activity is done then."
function wwpb_table_due!(s, k::Int)
    if _opcom(s) !== nothing
        n = op_find!(s, 2700 + k); n > 0 || return nothing
        _, jyr, pr = op_get(s, n); op_done!(s, n, jyr)
        return jyr, pr[1], pr[2]
    end
    s.wwpb === nothing && return nothing                                  # a run without the main report keeps no option store
    c = s.control; n = Int(c.cycle) + 1; y1, y2 = Int(c.cycle_year[n]), Int(c.cycle_year[n+1]); r = nothing
    for q in s.wwpb.outreqs
        q.myact == 2700 + k || continue
        d = q.idt > c.ncycle_eff && q.idt <= MAXCYC ? Int(q.idt) : expn_date(c, q.idt)
        (y1 <= d < y2 && (r === nothing || d < r[1])) && (r = (d, Float32(q.nyears), Float32(q.incr)))
    end
    return r
end
"The host test of bmsdit.f and bmkill.f (HSPEC, PBSPEC)."
ppe_hostf(pw) = sp -> begin
    pb = Int(pw.pbspec); h(j) = pw.hspec[j, sp] == 1
    ((pb == 1 || pb == 4) && h(1)) || ((pb == 2 || pb == 4) && h(2)) || (pb == 3 && h(3))
end

"The pine beetle's state in a landscape run: BMCOM's landscape part and the stand arrays."
struct PpeBeetle
    ctx::WwpbPpeCtx
    bm::Vector{WwpbStand}
    hostf::Any
end

"The beetle's state before the first cycle. `ids`: the stands; `las`: the records of AREALOCS."
function PpeBeetle(p::WwpbPpe, ids, las, miy, micyc::Int)
    c = WwpbPpeCtx(p; miy, micyc, bmend = 0, sarea = zeros(Float32, length(ids)), stdids = ids, locs = las)
    bm = [WwpbStand() for _ in 1:max(length(ids), WWPB_MXSTND)]
    for st in bm; st.grfstd = 0f0; st.rvdnst = 0f0; end                    # BMCOM starts zeroed
    return PpeBeetle(c, bm, ppe_hostf(p))
end
"BMSETP for the cycle that ends in MIY(`micyc`); `say(format, items...)` prints its message on the stand's or the landscape's report."
function ppe_bmsetp!(b::PpeBeetle, ids, miy, micyc::Int, say, s)
    c = b.ctx; c.stdids = ids; c.miy = miy; c.micyc = micyc
    c.tr = c.p.lbmdeb ? say : nothing
    bmsetp!(c, b.bm)
    if c.cancelled
        say("(/' ******** ERROR:  MPB/WPB/I DISPERSAL',' MODEL RUN SCHEDULED FOR ',I4,' WAS CANCELLED '/T19," *
            "'DUE TO A LACK OF REQUIRED SPATIAL DATA.')", miy[micyc-1])
        rcdset!(s, 2)
        _bmt_setp(c)
    end
    _wwpb_w!(c)
    return
end
"BMSETP (alstd1.f), once per master cycle, whatever the modes of its stands."
function ppe_bmsetp!(P::PpeRun)
    P.wwpb === nothing && return
    ids = [rpad(t.stdid, 26) for t in P.st]
    if P.wctx === nothing
        P.wctx = PpeBeetle(P.wwpb, ids, P.sp.las, P.miy, P.micyc)
        P.wctx.ctx.db = (a...) -> ppe_dbs_bm!(P, a...)
    end
    ppe_bmsetp!(P.wctx::PpeBeetle, ids, copy(P.miy), P.micyc, (f, a...) -> pw(P, f, a...), P.ms)
    return
end

"Phase 1 of stand `t` in mode 2: GETSTD, GRINCR, BMSDIT, PUTSTD."
function ppe_phase1!(P::PpeRun, t::PpeStand)
    x = PpeCycleTask(P.istnd, nothing, Channel{Nothing}(1), Channel{Nothing}(1), nothing, nothing)
    b = P.wctx::Union{Nothing,PpeBeetle}
    seam = PPEWwpbSeam(function (s, prob, wk2)
            b === nothing || (x.order = ppe_bmsdit!(b.ctx, b.bm, x.ist, s, P.miy[1], b.hostf))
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
        P.pdebug && pw(P, "(/' IN MAIN, PHASE 2; IPMODI=',I2,'; LEORUN=',L2,'; ISTND=',I6)", md, P.leorun, ist)
        x = pop!(t.hv, :cycle)::PpeCycleTask
        put!(x.go, nothing); fetch(x.task)
        P.hv.lhvall && hvfxlb!(P, ist)
        P.leorun ? ppe_groend!(P, t) : (ppe_svs_put!(P, t); _tr_putstd(P, ist, t))
    end
    return
end

# ── option templates ─────────────────────────────────────────────────────────────────────────────────────────
# MSTRPT keeps the whole option store (COMMON OPCOM) of a stand and MSTRGT gives it to every stand that is read after it: activities,
# events with their activity groups and labels, the stand's own labels, and the names of the COMPUTE variables.

"MSTRPT. LBDSET has given the groups without a label the stand's labels by then."
function ppe_template_store!(P::PpeRun, s::StandState)
    c = s.control; x = c.ev_x
    P.template = deepcopy((
        lists = map(v -> v === nothing ? nothing : copy(v), _ev_containers(s)),
        conds = c.conditionals, names = c.compute_names, vars = c.compute_vars, ag = [g === nothing || isempty(g) ? c.stand_labels : g for g in c.ag_groups], lbsets = c.lbsets, labels = c.stand_labels,
        seq = c.acts.seq, uses = x.uses, ievt = x.ievt, code = x.code, op = _mrep(s).op, ctstv5 = get(_mrep(s).e, :ctstv5, nothing),
        econ = s.econ === nothing || s.econ.calc === nothing ? nothing : s.econ.calc.events))
    return
end

"""
MSTRGT, before the stand's keywords are read. Activities of extensions (`_EV_EXT` and economics) are put in by `ppe_template_merge!`
when the keywords are read, if the stand uses the extension: FVS keeps them in the same store, but nothing looks at them otherwise.
"""
function ppe_template_load!(P::PpeRun, s::StandState)
    P.template === nothing && return nothing
    tm = deepcopy(P.template); c = s.control; x = c.ev_x
    for (k, v, w) in zip(_EV_KINDS, _ev_containers(s), tm.lists)
        (k in _EV_EXT || v === nothing || w === nothing) || append!(v, w)
    end
    append!(c.conditionals, tm.conds); append!(c.compute_names, tm.names); merge!(c.compute_vars, tm.vars)
    append!(c.ag_groups, tm.ag); c.lbsets = tm.lbsets; c.stand_labels = tm.labels
    c.acts.seq = tm.seq; union!(x.uses, tm.uses); x.ievt = tm.ievt; x.code = tm.code
    m = _mrep(s); m.op = tm.op; tm.ctstv5 === nothing || (m.e[:ctstv5] = tm.ctstv5)
    return tm
end
function ppe_template_merge!(s::StandState, tm)
    tm === nothing && return
    for (k, v, w) in zip(_EV_KINDS, _ev_containers(s), tm.lists)
        (k in _EV_EXT && v !== nothing && w !== nothing) || continue
        prepend!(v, w)
        k === :fire && _fire_sync!(s.fire)
        k === :rd && (fill!(resize!(s.root_disease.act_done, length(v)), false); opexpn_acts!(s, v, s.root_disease.act_done))
        if k === :dftm
            append!(s.dftm.acts, [(Int(expn_date(s.control, y)), 810, false) for y in w if y > 0]); sort!(s.dftm.acts; by = first, alg = MergeSort)
        end
        k === :wpbr && (fill!(resize!(s.wpbr.act_done, length(v)), false); opexpn_acts!(s, v, s.wpbr.act_done))
    end
    (s.econ === nothing || s.econ.calc === nothing || tm.econ === nothing) || prepend!(s.econ.calc.events, tm.econ)
    return
end

# Reports of extensions that FVS writes to its general report file or to a file of their own while the stand runs, and that this engine keeps with
# the stand. They are printed again after every cycle and what is new since the last time goes out: the lines of the stands of a branch, which share
# a report, come in the order in which the stands were grown, and a copy does not repeat what the stand before the split has written.
function _ppe_ext_reports(s::StandState)
    r = Pair{Any,String}[]
    if s.fire !== nothing && s.fire.active && haskey(_mrep(s).e, :ffe)
        o = _mrep(s).e[:ffe]
        for (key, (f!, kw)) in pairs(_FM_REPORTS)
            (gen_has(s, key) && !mr_dbonly(s, kw)) || continue
            rows = key in (:burn, :cons, :mort) ? s.fire.burn_reports : key === :pot ? o.pf : key === :hrv ? o.hc : o.carb
            (rows === nothing || isempty(rows)) || push!(r, key => (b = IOBuffer(); f!(b, s, rows); String(take!(b))))
        end
    end
    rd = s.root_disease
    if rd isa RootDiseaseState
        ls(x) = join(l * "\n" for l in x)
        for g in rd.genrpt; push!(r, g => ls(g === :det ? rd.det_lines : g === :pr ? rd.pr_lines : rd.bbout_lines)); end
        for (path, x) in ((rd.isd_path, rd.isd_lines), (rd.rrecho_path, rd.rrecho_lines), (rd.smc_path, rd.smc_lines)); isempty(x) || push!(r, path => ls(x)); end
    end
    return r
end
function _ppe_flush_reports!(P::PpeRun, s::StandState; print::Bool = true)
    _ppe_insect_files!(P, s, print)
    old = get!(() -> Dict{Any,String}(), _mrep(s).e, :ppe_ext)::Dict{Any,String}
    for (k, t) in _ppe_ext_reports(s)
        a = get(old, k, ""); old[k] = t
        print || continue
        n = startswith(t, a) ? t[nextind(t, 0, length(a) + 1):end] : t
        isempty(n) && continue
        k isa Symbol ? Base.print(gen_open!(s, k), n) : ppe_write_file!(P, k, n)
    end
    return
end
"""
The files of the insect models' own output (MPBECHO, DFBECHO, the budworm's OUTPUT), as far as they are written. `run_keyfile` writes them at the
end of a stand, after the models' closing tables; GROEND calls none of those (MPBOUT, DFBOUT, BWEOUT, BRROUT), so a landscape run has no such tables.
"""
function _ppe_insect_files!(P::PpeRun, s::StandState, print::Bool)
    put(f, t) = (print && !isempty(f) && !isempty(t)) && ppe_write_file!(P, f, t)
    for x in (s.mpb, s.dfb)
        (x === nothing || !x.active || x.out.xio === nothing) || put(x.out.xpath, String(take!(x.out.xio)))
    end
    w = s.wsbwe
    if w isa WsbweState && w.active
        for (f, t) in w.com.closed; put(f, t); end
        empty!(w.com.closed)
        for (io, f) in zip(w.com.p, w.com.pname); put(f, String(take!(io))); end
    end
    return
end
"A file that stays open for the whole run: the first text replaces what was there, later ones are added."
ppe_write_file!(P::PpeRun, path::AbstractString, txt::AbstractString) =
    (open(io -> print(io, txt), path, path in P.written ? "a" : "w"); push!(P.written, path); nothing)
