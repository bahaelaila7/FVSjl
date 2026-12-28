# =============================================================================
# ppe_external.jl — PPE: stand selection by programs outside FVS (MSPOLICY field 7 = 1; hvaloc.f, hvsel.f, hvproj.f, oprdat.f,
# and the fire extension's fmpphv.f, which FVS deleted in 2013 and which the reference build has back).
#
#   hvproj.f   HVPROJ    ppe_hvproj!            growth of a trial run up to the fire model, one record per year of up to four years
#   fmpphv.f   FMPPHV    _ppe_fmpphv!           the fuels, fuel models and canopy of that year
#   hvaloc.f             ppe_hvext_open!, ppe_hvext_priority!      PPE_FFESelData.txt → ComputePriority → PPE_FFERdAccess.txt
#   hvsel.f              ppe_hvext_selected!    PPE_ActualSelections.txt → MakeNewActivities → PPE_MoreActivities.txt
#   oprdat.f   OPRDAT    ppe_oprdat!            the activities of that file go to their stands
# =============================================================================

const _PPE_SELDATA = "PPE_FFESelData.txt"
const _PPE_SELHEAD = join(string.('"', ("StandID", "Year", "SelCode", "CrBaseHt", "CrBlkDen", "CanCov", "TopHt", "PBAK", "PVolK", "FM1", "FM2", "FM3",
    "FM4", "WT1", "WT2", "WT3", "WT4", "1hrLoad", "10hrLoad", "100hrLoad", "1000hrLoad", "HabType", "ForTyp", "RTPA", "Fire", "FireYear"), '"'), ",")

ppe_hvext_open!(P::PpeRun) = (P.hv.x[:sel] = IOBuffer(); println(P.hv.x[:sel], _PPE_SELHEAD); nothing)

"HVALOC after the targets: ComputePriority reads the records and writes the priorities, in the form of the RDACCESS file."
function ppe_hvext_priority!(P::PpeRun)
    write(_PPE_SELDATA, take!(P.hv.x[:sel]))
    pnote(P, "(/' PPE Note: Year=',I4,' SYSTEM CALL ComputePriority')", P.miy[P.micyc-1])
    ppe_system(P, "ComputePriority")
    f = "PPE_FFERdAccess.txt"
    isfile(f) || return
    L = eachline(IOBuffer(replace(read(f, String), "\r\n" => "\n"))); it = Iterators.Stateful(L)
    sprdit!(P.sp)
    irc = sprdrd!(P.sp, 1f0, () -> isempty(it) ? nothing : popfirst!(it), [t.stdid for t in P.st])[2]
    irc <= 1 || return
    for t in P.st
        t.ihvsta[1] == 1 && (ppe_hvs(t).pri[1] = something(sprdis(P.sp, t.stdid), 0f0))
    end
    return
end

"HVSEL's end: MakeNewActivities gets the selections and may write new activities, which ppe_oprdat! hands out."
function ppe_hvext_selected!(P::PpeRun)
    P.isnsrt = sort(1:nostnd(P); by = i -> P.st[i].cisn)
    y = P.miy[P.micyc-1]
    open("PPE_ActualSelections.txt", "w") do io
        println(io, "\"StandID\",\"Year\",\"Selected\"")
        for i in P.isnsrt
            v = P.st[i].ihvsta[1]; v == 0 && continue
            n = max(1, v - 1); n > 2 && (n = 1)
            ffmt(io, "('\"',A,'\",',I5,',',I2)", rstrip(P.st[i].stdid), y, n)
        end
    end
    pnote(P, "(/' PPE Note: Year=',I4,' SYSTEM CALL MakeNewActivities')", y)
    ppe_system(P, "MakeNewActivities")
    f = "PPE_MoreActivities.txt"
    P.jexopt = isfile(f) ? 83 : -1
    P.hv.x[:more] = isfile(f) ? split(replace(read(f, String), "\r\n" => "\n"), '\n'; keepempty = true) : SubString{String}[]
    isfile(f) && isempty(last(P.hv.x[:more])) && pop!(P.hv.x[:more])
    P.hv.x[:more_at] = 1
    return
end

# HVPROJ after EVMON phase 2 of a trial run: the stand goes on through COMCUP, DGDRIV, HTGF and REGENT, and TRIPLE; `grow_cycle!` stops there and
# calls `l.proj`. FMSDIT has not been called before CUTS in such a run (sum_step! leaves it out), only here.
function ppe_hvproj!(P::PpeRun, t::PpeStand, s::StandState, icall::Int)
    ppe_link(s).proj = (st, stash, fint) -> begin
        fs = st.fire; on = fs !== nothing && fs.active
        iy0 = Int(current_cycle_year(st)); iy1 = iy0 + round(Int, fint)
        ctx = EventCtx(Int(st.control.cycle) + 1, iy0, st)
        val(nm) = ((v, irc) = eval_event_rc(EvVar(nm), ctx); irc == 0 && !isnan(v) ? v : 0f0)
        fire = val("FIRE")
        nyrs = st.control.cycle < 1 ? 1 : Int(st.control.cycle_year[st.control.cycle+1] - st.control.cycle_year[st.control.cycle])
        _oc_with_pre_dims(st) do
            on && (ffe_snapshot_hpct!(st); ffe_fmsdit_fmprob!(st); ffe_fmcrow!(st))
            _pofl_with_fmmain_trees(st, stash) do
                for y in iy0:min(iy0 + 3, iy1 - 1)
                    r = _ppe_fmpphv!(P, st, y, y == iy0, fint, nyrs)
                    ffmt(P.hv.x[:sel], "('\"',A,'\",',I4,',',I2,',',F5.1,',',F8.5,',',F5.0,',',F5.0,',',F5.2,',',F7.0,',',4(I2,','),4(F5.3,',')," *
                                       "4(F8.2,','),2(I4,','),F7.1,',',I2,',',I4)", rstrip(t.stdid), y, icall, r.cbh, r.cbd, r.cov,
                         st.plot.avg_height, r.pokl, r.povk, r.fm..., r.wt..., r.load..., _ifix(val("HABTYPE")), _ifix(val("FORTYP")), val("RTPA"),
                         _ifix(fire), _ifix(val("FIREYEAR")))
                end
            end
        end
        throw(_PpeTrialEnd())
    end
    return
end

ppe_hvproj_trial(s::StandState) = (l = ppe_link(s); l.hook !== nothing && l.P.hv.ihvext == 1)

# FMPPHV (fmpphv.f), one year. It leaves NYRS alone, which FMMAIN sets to 1 only while it works: from the second cycle on, every one of
# these years decays the down wood by as many years as the last cycle had (`nyrs`), and FMCADD brings down that share of the debris in waiting.
# POKILL and POVOLK are those of the last FMPOFL of any stand (they are not kept by stand).
function _ppe_fmpphv!(P::PpeRun, s::StandState, yr::Int, first::Bool, fint::Float32, nyrs::Int = 1)
    fs = s.fire
    (fs === nothing || !fs.active) && return (cbh = 0f0, cbd = 0f0, cov = 0f0, pokl = 0f0, povk = 0f0, fm = zeros(Int, 4), wt = zeros(Float32, 4),
                                              load = zeros(Float32, 4))
    (first || s.variant isa Southern) && fmcba!(s)
    fmsnag_year!(s, yr); fmcwd!(s, nyrs)
    nb = length(fs.burn_reports)
    if first
        done = ffe_fmmain_acts!(s, fint)
        _maybe_burn!(s, fint; fmcba = !done)
    end
    cf = canopy_bulk_density(s; fmicr = length(fs.fmicr) == s.trees.n ? fs.fmicr : nothing)
    m = length(fs.burn_reports) > nb ? [(Int(x[1]), Float32(x[2])) for x in fs.burn_reports[end].models] :
        [(Int(x[1]), Float32(x[2])) for x in select_fuel_models(s, fuel_moisture(1, s.variant); year = yr, shrub_phase = 1, actcbh = cf.actcbh)]
    fmcadd!(s; nyrs)
    fs.cwd2b .+= fs.cwd2b2; fill!(fs.cwd2b2, 0f0)
    function load(lo, hi)                                                 # FMEVCWD
        r = 0f0
        for j in lo:hi, k in 1:2, l in 1:4; r += fs.cwd[j, k, l]; end
        return r
    end
    at(i, j, z) = i <= length(m) ? m[i][j] : z
    return (cbh = Float32(cf.actcbh), cbd = cf.cbd, cov = fs.percov, pokl = P.pokl, povk = P.povk, fm = [at(i, 1, 0) for i in 1:4],
            wt = Float32[at(i, 2, 0f0) for i in 1:4], load = Float32[load(10, 10)+load(1, 1), load(2, 2), load(3, 3), load(4, 9)])
end

# FMPOFL → FMPPHV_REPORT: the potential kill (severe case) of the stand that went through FMMAIN last.
function ppe_fmpofl!(P::PpeRun, t::PpeStand)
    P.hv.ihvext == 1 || return
    pf = _mrep(t.s).e[:ffe].pf
    (pf === nothing || isempty(pf)) && return
    r = pf[end][2]
    P.pokl = r.ev.potkil[1]; P.povk = r.povolk_sev
    return
end

# ── OPRDAT ───────────────────────────────────────────────────────────────────────────────────────────────────
# The keyword whose activity has code `c`: `_parms_store!` files the parameters as that keyword's own activity.
const _PPE_CODE_KW = Ref{Dict{Int,String}}()
function _ppe_code_kw()
    isassigned(_PPE_CODE_KW) ||
        (_PPE_CODE_KW[] = Dict(_parms_code(k) => k for d in (_ESTAB_PARMS, _ECON_PARMS, _CLIM_PARMS, _FMIN_PARMS, _PARMS_KW) for k in keys(d)))
    return _PPE_CODE_KW[]
end

"An activity by its number, as OPADD does it: with its parameters as given, in the store the model takes it from."
function ppe_opadd!(s::StandState, idt::Int, code::Int, prms::Vector{Float32})
    op_add!(s, idt, code, 0, prms); idt = run_dated(idt)
    s.control.acts.seq += 1
    kw = get(_ppe_code_kw(), code, "")
    code in (427, 428, 429, 430, 431) && (s.estab.active = true)          # ESNUTR looks for them in every stand (gradd.f:229)
    if code in (850, 851)                                                 # looked up in the option store itself (ppe_mode!)
    elseif kw != ""
        _parms_store!(s, kw, _parms_spec(kw)[2], idt, prms; pos = Int(typemax(Int32)), seq = Int(s.control.acts.seq))
    elseif code == 229                                                    # SALVAGE's old number works as THINPRSC (cuts.f:643)
        _parms_store!(s, "", Int32(9), idt, prms; pos = Int(typemax(Int32)))
    elseif 2501 <= code <= 2599
        s.fire === nothing || ffe_schedule!(s, code, idt, prms)
    else
        p(i) = i <= length(prms) ? prms[i] : 0f0
        push!(s.control.schedule, ScheduledActivity(Int32(idt), Int32(code), ntuple(p, 6), p(7)))
    end
    return
end

function ppe_oprdat!(P::PpeRun, t::PpeStand)
    P.jexopt > 0 || return
    L = P.hv.x[:more]; id = rstrip(t.stdid); s = t.s; at = P.hv.x[:more_at]::Int
    iy = Int(s.control.cycle_year[t.icyc]); n = 0
    for pass in 1:2
        while at <= length(L)
            mine = rstrip(L[at]) == id; at += 1
            while at <= length(L) && !startswith(L[at], "End")
                if mine
                    f = split(replace(strip(L[at]), ',' => ' '))
                    code, idt, np = parse.(Int, f[1:3])
                    prms = Float32[parse(Float32, replace(uppercase(x), 'D' => 'E')) for x in f[4:3+min(np, 10)]]
                    idt >= iy && (ppe_opadd!(s, idt, code, prms); n += 1)
                end
                at += 1
            end
            at > length(L) && break                                       # END=30
            at += 1
            if mine
                n > 0 && op_incr!(s, _op_iy(s), t.icyc, Int(s.control.ncycle_eff))
                P.hv.x[:more_at] = at
                return
            end
        end
        at = 1                                                            # REWIND, once
    end
    P.hv.x[:more_at] = at
    return
end
