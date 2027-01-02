# =============================================================================
# io/debug_trace_cuts.jl — the DEBUG text of vbase/cuts.f, canada/on/cuts.f and base/cutqfa.f (docs/testing/DEBUG_TRACE_BASE.md).
#
# FVSjl has one routine per cut method, CUTS one loop with 50 labels and a WRITE at most of them. What CUTS writes up to the
# comparison with the harvest minimums (cuts.f:250-1564) is therefore worked out here, by the statements of cuts.f, on a copy of
# PROB, ahead of the cut itself. Nothing here changes the stand.
# =============================================================================

mutable struct DbgCuts
    key::Tuple{UInt,Int}                                   # the run's state and ICYC: CUTS is called once a cycle
    salv::Bool; trial::Bool
    ptbaa::Vector{Float32}; pccf::Vector{Float32}; ptpa::Vector{Float32}
    tcut::Float32
    tpafac::Float32; diamfac::Float32
    ind2::Vector{Int32}
    wk4::Vector{Float32}; dsng::Vector{Float32}; ssng::Vector{Float32}; yrd::Vector{Float32}
    icflag::Int; lyard::Bool; prlost::Float32
    nprob::Vector{Float32}; done::Bool; ivac::Int
    ithnpa::Int                                            # ITHNPA as the activities of the cycle leave it
end
_dbg_cuts(s) = !dbg_any(s) ? nothing : (x = get(dbg_saved(s), :cuts, nothing); x isa DbgCuts && x.key == (objectid(s), dbg_icyc(s)) ? x : nothing)

_dbg_cuts_on(s) = dbg_any(s) && any(x -> dbg(s, x), ("CUTS", "SDICLS", "CCCLS", "RDCLS", "RDCLS2", "RDSLTR"))
"base/cutqfa.f:86-90, which needs no DEBUG."
function rpt_qfa_classes(s, vmin::Float32, vmax::Float32, w::Float32, nd::Int)
    rpt_on(s) && nd > 0 && mod((vmax - vmin) / w, Float32(nd)) > 0.01f0 &&
        rpt(s, "('******THINQFA KEYWORD DIAMETER CLASSES NOT EQUAL, SMALLEST DIAMETER CLASS REMOVED')")
    return
end

"CUTS as entered: the lines ahead of FMSALV. The second call of a cycle writes nothing."
function dbg_cuts_open!(s, text::Bool = true)
    dbg_any(s) || return
    _dbg_cuts_on(s) || return
    _dbg_cuts(s) === nothing || return
    t = s.trees; n = t.n; d = s.density; k = s.control.cuts
    k0 = (copy(k.ptbaa), copy(k.pccf), copy(k.ptpa)); _cut_point_density!(s, nothing)
    x = DbgCuts((objectid(s), dbg_icyc(s)), false, false, k.ptbaa, k.pccf, k.ptpa, 0f0, 0f0, 0f0, Int32[], Float32[], Float32[], Float32[], Float32[], 0, false, 0f0,
                Float32[], false, 0, Int(s.control.ithnpa))
    k.ptbaa, k.pccf, k.ptpa = k0
    dbg_saved(s)[:cuts] = x
    (text && dbg(s, "CUTS")) || return
    rpt(s, "(/' IN CUTS: VALUES OF PROB (15/LINE):'/)")
    rpt(s, "(1X,12F10.4)", view(t.tpa, 1:n)...)
    n > 0 && rpt(s, "(/' IN CUTS, TOTALLY DEAD TREES=',I5,'; TOT TREES=',I5)", count(i -> t.tpa[i] <= 1f-10, 1:n), n)
    any(<=(1f-10), view(t.tpa, 1:n)) && (evmon!(s); cuts_entry_tredel!(s; save_ptbal = true))      # cuts.f:274 TREDEL, with its text, follows here
    rptl(s, "ECON PRETEND MODE= ", _ec_cut_on(s) && s.econ.calc.is_pretend_active)
    return
end
"cuts.f:386: after FMSALV, `salvtpa` = what it took."
function dbg_cuts_salv!(s, salvtpa::Float32)
    x = _dbg_cuts(s); (x === nothing || x.salv) && return
    x.salv = true; dbg_saved(s)[:salvtpa] = salvtpa
    dbg(s, "CUTS") && rpt(s, "(' ','IN CUTS, FOLLOWING FMSALV CALL: SALVTPA=',F7.2)", salvtpa)
    return
end

const _MYACTS = Int32[200, 201, 202, 203, 206, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 248, 249]

# The local variables of CUTS that live through its loop over the activities.
Base.@kwdef mutable struct _CutsLoc
    jpnum::Int = 0; lptall::Bool = false; lptgroup::Bool = false; jptgrp::Int = 0; jpt::Int = 0
    ispcut::Int = 0; lpdbh::Bool = true; dbhlo::Float32 = 0f0; dbhhi::Float32 = 0f0; htlo::Float32 = 0f0; hthi::Float32 = 0f0
    valmin::Float32 = 0f0; valmax::Float32 = 0f0; cuteff::Float32 = 0f0; cutef1::Float32 = 0f0; csdi::Float32 = 0f0; ctpa::Float32 = 0f0; cba::Float32 = 0f0
    icut::Int = 0; qfatar::Int = 0; kutnow::Int = 0; idmcut::Int = 0; sdic::Float32 = 0f0; stagea::Float32 = 0f0; stageb::Float32 = 0f0
    tsumd2::Float32 = 0f0; tclknt::Float32 = 0f0; lbelow::Bool = false; lspecl::Bool = false; lbarea::Bool = false; lsdi::Bool = false; lqfa::Bool = false
    stock::Float32 = 0f0; rstock::Float32 = 0f0; remove::Float32 = 0f0; nps::Int = 0
    cfcut::Float32 = 0f0; bfcut::Float32 = 0f0; bacut::Float32 = 0f0; tcut::Float32 = 0f0; cmcut::Float32 = 0f0; sccut::Float32 = 0f0
    prlost::Float32 = 0f0; prdsng::Float32 = 0f0; prcrwn::Float32 = 1f0; lyard::Bool = false
    iorder::Vector{Int} = Int[]; leave::Vector{Bool} = Bool[]; tcwt::Float32 = 0f0; spclwt::Float32 = 0f0; pbawt::Float32 = 0f0; pccfwt::Float32 = 0f0; ptpawt::Float32 = 0f0
    itn::Int = 0; ithnpa::Int = 0; qfa::Any = nothing
end

"cuts.f:391-1564 and base/cutqfa.f on a copy of PROB."
function dbg_cuts_trial!(s)
    x = _dbg_cuts(s); (x === nothing || x.trial) && return
    x.trial = true; D = dbg(s, "CUTS"); t = s.trees; n = t.n; c = s.control; on = s.variant isa Ontario
    codes = _MYACTS; m = length(codes)
    yr = Int(current_cycle_year(s))
    lnoaut = op_find!(s, codes[7]:237...) > 0
    ntodo = op_find!(s, codes[2:m-1]...)
    todo = [op_get(s, i) for i in 1:ntodo]
    D && rpt(s, "(' IN CUTS:  NTODO=',I4,'; MYACTS=',22I5)", ntodo, codes[2:end]...)
    x.nprob = t.tpa[1:n]; x.wk4 = t.tpa[1:n]; x.dsng = zeros(Float32, n); x.ssng = zeros(Float32, n); x.yrd = zeros(Float32, n); x.ind2 = Int32.(1:n)
    trees = _ontcur_tpa(s); lv = copy(c.leave_species)
    try
        ntodo > 0 && _dbg_cuts_loop!(s, x, todo, trees, D)
        lnoaut || n == 0 || _dbg_cuts_auto!(s, x, trees, D)
    finally
        copyto!(c.leave_species, lv)
    end
    return
end
function _dbg_cuts_loop!(s, x::DbgCuts, todo, trees::Float32, D::Bool)
    t = s.trees; n = t.n; c = s.control
    if D
        for i in eachindex(x.ptbaa)
            x.ptbaa[i] == 0f0 && x.pccf[i] == 0f0 && x.ptpa[i] == 0f0 && continue
            rptl(s, " I,IPVEC(I),PTBAA,PCCF,PTPA = ", i, i <= length(c.ipvec) ? c.ipvec[i] : 0, x.ptbaa[i], x.pccf[i], x.ptpa[i])
        end
    end
    q = _CutsLoc(; iorder = Int[c.cut_pref[i] for i in 1:MAXSP], leave = c.leave_species, tcwt = c.total_wt, spclwt = c.special_wt,
                 pbawt = c.thin_ba_wt, pccfwt = c.thin_ccf_wt, ptpawt = c.thin_tpa_wt, itn = Int(c.ithnpn), ithnpa = Int(c.ithnpa))
    ctc = zeros(Float32, n); wk2 = zeros(Float32, n); lno = fill(false, n)
    for (iactk, kdt, p0) in todo
        prms = zeros(Float32, 7); for j in 1:min(7, length(p0)); prms[j] = p0[j]; end
        q.nps = min(7, length(p0)); dbg_parms_at!(s, :cuts, Int(iactk))
        D && rpt(s, "(' IN CUTS:  KDT=',I5,'; IACTK=',I4,'; NPS=',I2,'; PRMS=',10F8.2)", kdt, iactk, q.nps, prms[1:q.nps]...)
        _dbg_cuts_act!(s, x, q, iactk, prms, trees, ctc, wk2, lno, D)
    end
    _dbg_cuts_min!(s, x, q, trees, D)
    return
end
"cuts.f:1535-1564"
function _dbg_cuts_min!(s, x::DbgCuts, q::_CutsLoc, trees::Float32, D::Bool)
    x.tcut = q.tcut; t = s.trees; c = s.control; n = t.n
    if q.tcut > 0f0
        rem = trees - q.tcut
        if rem > 0f0 && rem < 0.01f0
            for i in 1:n
                w = x.wk4[i]; w > 0f0 || continue
                q.cfcut += w * t.cuft_vol[i]; q.cmcut += w * t.merch_cuft_vol[i]; q.sccut += w * t.saw_cuft_vol[i]; q.bfcut += w * t.bdft_vol[i]
                q.bacut += w * t.dbh[i] * t.dbh[i] * _BA_PER_TREE; q.tcut += w; x.wk4[i] = 0f0
            end
        end
        D && rpt(s, "(' IN CUTS: BACUT,BAMIN=',2F10.3,'; CMCUT,CFMIN=',2F10.2,';'/,10x,'BFCUT,BFMIN=',2F10.2,'; CFCUT,TCFMIN=',2F10.2)",
                 q.bacut, c.ba_min, q.cmcut, c.cf_min, q.bfcut, c.bf_min, q.cfcut, c.tcf_min)
    end
    x.lyard = q.lyard; x.prlost = q.prlost; x.ithnpa = q.ithnpa
    return
end
"THINAUTO, tried after the cuts of the cycle (cuts.f:1850-1856 and :571-597)."
function _dbg_cuts_auto!(s, x::DbgCuts, trees::Float32, D::Bool)
    a = _dbg_autos(s); a === nothing && return
    t = s.trees; n = t.n
    D && rpt(s, "(' CUTS: THINAUTO IS BEING ATTEMPTED')")
    c = s.control; x.wk4 = t.tpa[1:n]; x.icflag = 1; x.tcut = 0f0
    q = _CutsLoc(; iorder = Int[c.cut_pref[i] for i in 1:MAXSP], leave = c.leave_species, tcwt = c.total_wt, spclwt = c.special_wt, pbawt = c.thin_ba_wt,
                 pccfwt = c.thin_ccf_wt, ptpawt = c.thin_tpa_wt, lbelow = true, stock = trees, lyard = x.lyard, prlost = x.prlost, ithnpa = x.ithnpa)
    q.cuteff = a[3]; full = _fulstk(s, t, x.wk4, n)
    (isnan(full) || q.stock < (a[2] / 100f0) * full) && return
    q.rstock = (a[1] / 100f0) * full; q.remove = q.stock - q.rstock; q.remove <= 0f0 && return
    D && rpt(s, "(' ICFLAG  STOCK  AUTMIN  AUTMAX  CUTEFF  FULSTK  RMSQD  REMOVE  RSTOCK  LBELOW'/1X,I5,8F8.2,L8)", 1, q.stock, a[1], a[2], q.cuteff, full, s.plot.qmd, q.remove, q.rstock, true)
    _dbg_cuts_1100!(s, x, q, 1, zeros(Float32, n), zeros(Float32, n), fill(false, n), 1f0, c.zeide_sdi, nothing, D)
    D && rptl(s, "LPTALL,JPNUM,IPTINV,LQFA=", false, 0, s.plot.points_inv, false)
    _dbg_cuts_min!(s, x, q, trees, D)
    return
end
# AUTMIN, AUTMAX and AUTEFF of the THINAUTO in force (cuts.f:549-556), nothing without one
function _dbg_autos(s)
    c = s.control; ce = Int32(cycle_year_at(c, Int(c.cycle) + 1)); y = Int32(current_cycle_year(s)); ce <= y && (ce = y + Int32(1)); r = nothing; k = (typemin(Int), false)
    for a in c.schedule
        a.icflag == Int32(1) && (a.year <= 0 || expn_date(c, a.year) < ce) || continue
        kk = (Int(act_year(s, a.year)), a.year <= 0); kk >= k && (k = kk; r = a.params)
    end
    return r
end

function _dbg_cuts_act!(s, x::DbgCuts, q::_CutsLoc, iactk::Int, prms::Vector{Float32}, trees::Float32, ctc, wk2, lno, D::Bool)
    t = s.trees; n = t.n; c = s.control; grps = c.sp_groups; p = s.plot; v = s.variant; on = v isa Ontario
    q.lbelow = false; q.lspecl = false; q.lbarea = false; q.lsdi = false; q.lqfa = false
    ngrp(g) = length(grps[g]); ptg = c.ptgroup_assign; iptinv = Int(p.points_inv)
    if iactk == 248
        q.jpnum = prms[1] >= 0f0 ? unsafe_trunc(Int, prms[1] + 0.5f0) : unsafe_trunc(Int, prms[1] - 0.5f0)
        if q.jpnum == 0
            q.lptall = true
        else
            if q.jpnum < 0; q.lptgroup = true; q.jpt = 1; q.jptgrp = -q.jpnum; q.jpnum = Int(ptg[q.jptgrp, 2]); end
            k = _pt_seq_index(s, q.jpnum); k == 0 && return
            q.jpnum = k
        end
        prms[1] >= 0f0 && (q.itn = unsafe_trunc(Int, prms[1])); prms[2] > 0f0 && (q.ithnpa = unsafe_trunc(Int, prms[2]))
        D && rptl(s, " SETPTHIN PROCESSING ITHNPN,ITHNPA,JPNUM,IPTINV= ", q.itn, q.ithnpa, q.jpnum, iptinv)
        return
    end
    icflag = iactk - 220; x.icflag = icflag
    icflag == 15 || (q.jpnum = 0)
    if icflag <= 0                                                                                 # label 1150
        if iactk == 202
            q.tcwt, q.spclwt, q.pbawt, q.pccfwt, q.ptpawt = prms[1:5]
        elseif iactk == 201
            sp = unsafe_trunc(Int, prms[1])
            for j in (sp < 0 ? grps[-sp] : sp == 0 ? (1:MAXSP) : (sp:sp)); q.iorder[j] = unsafe_trunc(Int, prms[2]); end
        elseif iactk == 203
            q.lyard = true; q.prlost, q.prdsng, q.prcrwn = prms[1:3]
        elseif iactk == 206
            on_ = unsafe_trunc(Int, prms[2] + 0.5f0) > 0
            if unsafe_trunc(Int, prms[1] - 0.5f0) < 0
                for j in grps[unsafe_trunc(Int, -prms[1])]; q.leave[j] = on_; end
            elseif unsafe_trunc(Int, prms[1] + 0.5f0) == 0
                fill!(q.leave, false)
            else
                q.leave[unsafe_trunc(Int, prms[1] + 0.5f0)] = on_
            end
        end
        return
    end
    (icflag > 28 || icflag == 2 || n <= 0) && return
    z = c.zeide_sdi; pins = Float32(p.points_inv) - Float32(p.nonstockable)
    target = max(0f0, prms[1]); q.nps > 1 && (q.cuteff = prms[2]); q.stock = trees - q.tcut
    clsstk(jt, sp, a, b, hl, hu, jp) = _dbg_clsstk(s, x.wk4, q.leave, jt, sp, a, b, hl, hu, jp, pins)
    sdicls!(iw = 2) = begin
        dbg_sdicls!(s, q.ispcut, q.valmin, q.valmax, iw, q.jpnum; wk = x.wk4)
        a, b, q.stagea, q.stageb = _sdicls(s, x.wk4, q.ispcut, q.valmin, q.valmax; jpnum = q.jpnum, pins, grps); q.sdic = z ? b : a
    end
    cccls!() = begin
        dbg_cccls!(s, q.ispcut, q.valmin, q.valmax, 2, q.jpnum; wk = x.wk4); a = 0f0
        for i in _ind1_order(s)
            d = t.dbh[i]; (d <= 0f0 || (q.jpnum > 0 && t.plot_id[i] != q.jpnum)) && continue
            _cut_eligible(s, i, q.ispcut, q.valmin, q.valmax, 0f0, 999f0, grps) || continue
            w = q.jpnum > 0 ? x.wk4[i] * pins : x.wk4[i]; cw = stored_crwdth(s, i); a += cw * cw * w
        end
        q.sdic = a
    end
    rdcls!() = begin
        dbg_rdcls!(s, q.ispcut, q.valmin, q.valmax, 2, q.jpnum; wk = x.wk4)
        q.sdic, x.tpafac, x.diamfac, a, b = _rdcls(s, x.wk4, q.ispcut, q.valmin, q.valmax, grps; jpnum = q.jpnum, pins); (a, b)
    end
    rdcls2!() = begin
        dbg_rdcls2!(s, q.ispcut, q.valmin, q.valmax, 2, q.jpnum; wk = x.wk4)
        q.sdic = silvah_rdcls2(s, x.wk4, q.ispcut, q.valmin, q.valmax; jpnum = q.jpnum, pins, grps)
    end
    # labels 400 and 425: false = the activity ends
    function lab425!()
        D && rptl(s, "IN CUTS: ICFLAG=", icflag, " CSDI=", q.csdi)
        pt(k) = icflag == 15 && q.ithnpa == k
        class!(first) = begin
            if icflag == 10 || pt(3) || (icflag == 17 && q.qfatar == 2)
                sdicls!()
            elseif icflag == 11 || pt(4)
                if first
                    q.csdi < 100f0 || return false
                    q.csdi = (43560f0 * flog(1f0 - (q.csdi / 100f0)) / 0.785398f0) * (-1f0)
                    D && rptl(s, "IN CUTS: RECALCULATED CSDI=", q.csdi)
                    cccls!()
                    D && rptl(s, "IN CUTS: CCCLS RETURN-ISPCUT,VALMIN,VALMAX,SDIC,JPNUM=", q.ispcut, q.valmin, q.valmax, q.sdic, q.jpnum)
                else
                    cccls!()
                end
            elseif icflag == 14 || pt(5)
                q.tsumd2, q.tclknt = rdcls!()
            elseif icflag == 16 || pt(6)
                rdcls2!()
            elseif pt(1) || pt(2)
                q.sdic = clsstk(q.ithnpa, q.ispcut, q.valmin, q.valmax, 0f0, 999f0, q.jpnum); pt(2) && (q.lbarea = true)
            end
            true
        end
        if q.csdi > 0f0
            class!(true) || return false
            D && rptl(s, "ISPCUT,VALMIN,VALMAX,SDIC,CSDI,ICFLAG JPNUM= ", q.ispcut, q.valmin, q.valmax, q.sdic, q.csdi, icflag, q.jpnum)
            D && rptl(s, " CUTEFF, CUTEF1= ", q.cuteff, q.cutef1)
            ccc = 1f0; c.cc_coef != 1f0 && (ccc = c.cc_coef); c.cc_coef2 != 1f0 && (ccc = c.cc_coef2)
            clc1 = 100f0 * q.csdi * 0.785398f0 / 43560f0; clc21 = 100f0 * (1f0 - fexp(-(ccc / 100f0) * clc1)); clc21 > clc1 && (clc21 = clc1)
            cct = 100f0 * (1f0 - fexp(-0.01f0 * (100f0 * q.csdi * 0.785398f0 / 43560f0)))
            cs = flog(1f0 + (-cct / 100f0)) / (ccc / 100f0) * (-1f0); cradif = abs((((cs / 100f0) / 0.785398f0) * 43560f0) - q.csdi)
            D && rptl(s, "CCC,CCCLC21,CCT,CCCSDI,CRADIF=", c.cc_coef, clc21, cct, cs, cradif)
            if q.sdic + cradif > q.csdi
                q.rstock = icflag == 11 && ccc < 1f0 ? q.csdi + cradif : icflag == 11 && ccc > 1f0 ? q.csdi - cradif : q.csdi
                q.remove = q.sdic - q.rstock
                D && rptl(s, " RSTOCK,REMOVE,ICUT,CCCDIF,CCCLC1=", q.rstock, q.remove, q.icut, 0f0, clc1)
                q.cuteff = min(q.remove / q.sdic, 1f0)
                q.cutef1 < q.cuteff ? (prms[2] = max(0f0, q.cuteff)) : q.icut > 0 && (q.cuteff = q.cutef1)
            else
                q.remove = 0f0
            end
        else
            class!(false); q.remove = q.sdic; q.rstock = 0f0; q.cuteff = 1f0
        end
        D && rptl(s, " CUTTING EFFICIENCY =", q.cuteff)
        return true
    end
    function lab400!()
        D && rptl(s, " AFTER STATEMENT 400-JPNUM= ", q.jpnum)
        (s.variant isa Northeast ? silvah_forest_type(s) : 0) == 0 && (icflag == 16 || (icflag == 15 && q.ithnpa == 6)) && return false
        q.csdi = max(0f0, prms[1]); q.cutef1 = prms[2]; q.ispcut = unsafe_trunc(Int, prms[3]); q.valmin = q.dbhlo = prms[4]; q.valmax = q.dbhhi = prms[5]
        q.icut = unsafe_trunc(Int, prms[6]); q.htlo = 0f0; q.hthi = 999f0; q.rstock = 0f0; q.remove = 99999f0; q.lsdi = true; q.lpdbh = true
        q.lspecl = q.icut <= 0; q.icut == 1 && (q.lbelow = true)
        return lab425!()
    end
    class = icflag
    if class == 3 || class == 4 || class == 5 || class == 6
        class in (3, 5) && (q.lbelow = true); class in (5, 6) && (q.lbarea = true)
        q.dbhlo, q.dbhhi, q.htlo, q.hthi = prms[3:6]
        class in (3, 4) && (q.lpdbh = q.dbhhi - q.dbhlo <= q.hthi - q.htlo)
        q.rstock = target; q.remove = clsstk(class in (3, 4) ? 1 : 2, 0, q.dbhlo, q.dbhhi, q.htlo, q.hthi, 0) - q.rstock
    elseif class == 7 || class == 9
        q.cuteff = prms[1]; q.rstock = 0f0; q.remove = 99999f0; q.lspecl = true; q.nps > 1 && (q.kutnow = unsafe_trunc(Int, prms[2]))
    elseif class == 8 || class == 12
        q.valmin = prms[1]; q.valmax = prms[2] < prms[1] ? 9999f0 : prms[2]; q.cuteff = prms[3]; q.ispcut = unsafe_trunc(Int, prms[4])
        q.ctpa = max(0f0, prms[5]); q.cba = max(0f0, prms[6]); q.rstock = 0f0; q.remove = 99999f0; q.lspecl = true
        _dbg_cuts_355!(s, q, class, clsstk, D)
    elseif class == 13
        q.idmcut = unsafe_trunc(Int, prms[1]); q.dbhlo = prms[2]; q.dbhhi = prms[3] < prms[2] ? 9999f0 : prms[3]; q.cuteff = prms[4]
        q.rstock = 0f0; q.remove = 99999f0; q.lspecl = true
    elseif class == 17
        D && rptl(s, " PRMS= ", prms...)
        q.ispcut = unsafe_trunc(Int, prms[3]); q.qfatar = unsafe_trunc(Int, prms[7]); tar = max(0f0, prms[6])
        D && rptl(s, " QFATAR= ", q.qfatar)
        q.ctpa = q.cba = q.csdi = 0f0
        q.qfatar <= 0 ? (q.cba = tar) : q.qfatar <= 1 ? (q.ctpa = tar) : q.qfatar <= 2 && (q.csdi = tar; q.lsdi = true)
        q.cuteff = 1f0; q.cutef1 = 1f0; q.rstock = 0f0; q.remove = 99999f0; q.lspecl = true
        D && rptl(s, " ICFLAG,TARQFA,CTPA,CBA,CSDI,QFATAR= ", 17, tar, q.ctpa, q.cba, q.csdi, q.qfatar)
        dbg_cutqfa!(s, x, q, prms, D) || return
    elseif class == 15
        ((q.itn == 0 && !q.lptall) || q.ithnpa == 0 || q.ithnpa > 7) && return
        if q.lptall
            q.jpnum += 1
        elseif q.lptgroup && q.jpt <= Int(ptg[q.jptgrp, 1])
            q.jpt += 1; k = _pt_seq_index(s, Int(ptg[q.jptgrp, q.jpt])); k == 0 ? (q.jpnum = Int(ptg[q.jptgrp, q.jpt])) : (q.jpnum = k)
        end
        lab400!() || return
    elseif class in (10, 11, 14, 16)
        lab400!() || return
    end
    this = 0f0
    while true
        if icflag == 17                                                                              # labels 352 and 355
            _dbg_cycqfa!(s, q, D)
            q.qfatar == 2 ? (lab425!() || return) : _dbg_cuts_355!(s, q, 17, clsstk, D)
        end
        D && rpt(s, "(' IN CUTS, CYCLE=',I3,' ICFLAG=',I2,' STOCK=',F8.1,' RSTOCK=',F8.1,' REMOVE=',F8.1,' LBAREA=',L1,' LBELOW=',L1,' LSPECL=',L1,' KUTNOW=',I2,' JPNUM=',I5)",
                 dbg_icyc(s), icflag, q.stock, q.rstock, q.remove, q.lbarea, q.lbelow, q.lspecl, q.kutnow, q.jpnum)
        q.remove > 0f0 || (q.lptall && q.jpnum < iptinv) || (q.lptgroup && q.jpt < Int(ptg[q.jptgrp, 1])) || return
        this = _dbg_cuts_1100!(s, x, q, icflag, ctc, wk2, lno, pins, z, (; sdicls!, rdcls!, rdcls2!), D)
        D && rptl(s, "LPTALL,JPNUM,IPTINV,LQFA=", q.lptall, q.jpnum, iptinv, q.lqfa)
        if q.lptall
            if q.jpnum < iptinv; q.jpnum += 1; lab400!() || return; continue; end
            q.lptall = false
        elseif q.lptgroup && q.jpt <= Int(ptg[q.jptgrp, 1])
            q.jpt += 1; k = _pt_seq_index(s, Int(ptg[q.jptgrp, q.jpt]))
            if k > 0; q.jpnum = k; lab400!() || return; continue; end
        end
        q.lqfa || break
    end
    return
end

# CLSSTK (cutstk.f) with the point argument
function _dbg_clsstk(s, wk4, leave, jtyp, ispcut, dl, du, hl, hu, jp, pins)::Float32
    t = s.trees; cs = 0f0
    for i in 1:t.n
        (jp > 0 && t.plot_id[i] != jp) && continue
        _cut_eligible(s, i, ispcut, dl, du, hl, hu, s.control.sp_groups) || continue
        w = jp > 0 ? wk4[i] * pins : wk4[i]
        cs += jtyp == 2 ? w * (t.dbh[i] * t.dbh[i] * _BA_PER_TREE) : w
    end
    return cs
end

# cuts.f:734-759
function _dbg_cuts_355!(s, q::_CutsLoc, icflag::Int, clsstk, D::Bool)
    if !(q.ctpa == 0f0 && q.cba == 0f0)
        jt = q.cba > 0f0 ? 2 : 1
        cs = icflag == 12 ? clsstk(jt, q.ispcut, 0f0, 999f0, q.valmin, q.valmax, 0) : clsstk(jt, q.ispcut, q.valmin, q.valmax, 0f0, 999f0, 0)
        if cs > 0f0
            q.rstock = q.ctpa + q.cba; q.remove = cs - q.rstock; q.cba > 0f0 && (q.lbarea = true)
            q.cuteff = min(q.remove / cs, 1f0)
        end
    end
    D && rpt(s, "(' IN CUTS: CTPA=',F8.2,' CBA=',F8.2)", q.ctpa, q.cba)
    return
end

# cuts.f:1015-1407: the priorities and the pass over the records
function _dbg_cuts_1100!(s, x::DbgCuts, q::_CutsLoc, icflag::Int, ctc, wk2, lno, pins::Float32, z::Bool, f, D::Bool)::Float32
    t = s.trees; n = t.n; c = s.control; wk4 = x.wk4; ncls = icflag in (10, 11, 14, 15, 16) || (icflag == 17 && q.qfatar == 2)
    mis = _dm_report_variant(s.variant); pt(k) = icflag == 15 && q.ithnpa == k
    for i in 1:n
        sp = Int(t.species[i]); d = t.dbh[i]; val = icflag == 12 ? t.height[i] : d; lno[i] = false; ip = Int(t.plot_id[i])
        inc = !(q.jpnum > 0 && ip != q.jpnum) && !q.leave[sp] && _sp_in_cut(c.sp_groups, q.ispcut, sp)
        idmr = mis ? Int(t.dmr[i]) : 0
        if icflag == 13
            lno[i] = d < q.dbhlo || d >= q.dbhhi || (idmr != q.idmcut && q.idmcut != 0) || idmr == 0; wk2[i] = lno[i] ? 0f0 : 1f0
        elseif !q.lspecl
            xsz = q.lpdbh ? d : t.height[i]; q.lbelow && (xsz = -xsz); imc = clamp(Int(t.mort_code[i]), 1, 3)
            g(a) = ip <= length(a) ? a[ip] : 0f0; b, cc, tp = g(x.ptbaa), g(x.pccf), g(x.ptpa)
            wk2[i] = xsz + Float32(q.iorder[sp]) + q.tcwt * Float32(imc) + q.spclwt * Float32(t.special[i]) + q.pbawt * b + q.pccfwt * cc + q.ptpawt * tp
            D && rptl(s, " I,WK2,XSZ,IORDER,IS,TCWT,IMC,SPCLWT,ISPECL,IP,PBAWT,PTBAA,PCCFWT,PCCF,PTPAWT,PTPA= ", i, wk2[i], xsz, q.iorder[sp], sp, q.tcwt, imc,
                      q.spclwt, t.special[i], ip, q.pbawt, b, q.pccfwt, cc, q.ptpawt, tp)
            idmr > 0 && (wk2[i] += c.prfmst[sp, idmr])
            icflag == 1 && continue
            lno[i] = d < q.dbhlo || d >= q.dbhhi || t.height[i] < q.htlo || t.height[i] >= q.hthi || (ncls && !inc) || q.leave[sp]
            D && rptl(s, " I,WK2(),LNOCUT()= ", i, wk2[i], lno[i])
        else
            wk2[i] = 1f0
            if icflag == 8 || icflag == 12 || (icflag == 17 && q.qfatar <= 1) || q.lsdi
                (val < q.valmin || val >= q.valmax || !inc) && (wk2[i] = 0f0)
            elseif q.nps == 1
                t.cut_code[i] < 2 && (wk2[i] = 0f0)
            elseif q.kutnow == -1                                            # WK6, the shares of a caller (cuts.f:1116)
                w6 = s.control.ev_x.api; wk2[i] = w6 === nothing || i > length(w6.wk6) ? 0f0 : w6.wk6[i]
            else
                q.kutnow != t.cut_code[i] && (wk2[i] = 0f0)
            end
        end
    end
    q.lspecl || (x.ind2 = Vector{Int32}(undef, n); _rdpsrt!(wk2, x.ind2))
    totcut = 0f0; xleft = 999999f0; this = 0f0; a_, b_ = 0f0, 0f0
    sdil = icflag == 10 || (icflag == 17 && q.qfatar == 2) || pt(3)
    for k in 1:n
        q.lspecl && (x.ind2[k] = k)
        it = Int(x.ind2[k]); d = t.dbh[it]; xmore = 0f0
        D && rptl(s, " LSDI,ICFLAG,XLEFT,REMOVE,TOTCUT= ", q.lsdi, icflag, xleft, q.remove, totcut)
        go = q.lsdi && (icflag == 10 || icflag == 16 || (icflag == 17 && q.qfatar == 2) || pt(3) || q.ithnpa == 5 || q.ithnpa == 6) ? xleft > 0.0005f0 :
             q.remove - totcut > 0f0
        go || (wk2[it] = 0f0; continue)
        (wk2[it] <= 0f0 && q.lspecl) && continue
        lno[it] && continue
        prem = q.kutnow == -1 ? wk4[it] * wk2[it] : wk4[it] * q.cuteff
        prem > wk4[it] && (prem = wk4[it]); prem <= 0f0 && continue
        cut = prem; q.lbarea && (cut = prem * d * d * _BA_PER_TREE); (pt(1) || pt(2)) && (cut = cut * pins)
        xleft = q.remove - (totcut + cut); trd = 0f0
        if q.lsdi
            if sdil
                f.sdicls!()
                D && rptl(s, " SDI THINNING, TREE= ", it, " DBH= ", d, " RANGE= ", q.valmin, q.valmax, " WK4= ", wk4[it], " CUTEFF= ", q.cuteff, " PREM= ", prem,
                          " EXISTING SDI IN CLASS= ", q.sdic, " PARAMETERS= ", q.stagea, q.stageb)
                cut = z ? prem * fpow(d / 10f0, 1.605f0) : prem * (q.stagea + q.stageb * d * d); pt(3) && (cut = cut * pins)
                xleft = q.sdic - (q.csdi + cut)
            elseif icflag == 11 || pt(4)
                cw = stored_crwdth(s, it); cut = prem * cw * cw; pt(4) && (cut = cut * pins); xleft = q.remove - (totcut + cut)
            elseif icflag == 14
                cut = (x.tpafac + x.diamfac * fpow(d, 2f0)) * prem; xleft = q.remove - (totcut + cut)
            elseif pt(5)
                tm = q.tsumd2 - prem * d * d; cut = q.sdic - (tm * 0.0054542f0) / fpow(tm / (q.tclknt - prem), 0.25f0); cut = cut * pins; xleft = q.sdic - (q.csdi + cut)
            elseif icflag == 16 || pt(6)
                dbg_rdsltr!(s, Int(t.species[it]), it); trd = silvah_treerd(s, t.species[it], d); cut = prem * trd; pt(6) && (cut = cut * pins)
                D && rptl(s, " CUT,PI,PREM,TREERD= ", cut, Float32(s.plot.points_inv), prem, trd)
                xleft = q.remove - (totcut + cut)
            end
        end
        D && rptl(s, " IT,WK4,CUTEFF,PREM,REMOVE,TOTCUT,CUT,XLEFT= ", it, wk4[it], q.cuteff, prem, q.remove, totcut, cut, xleft)
        last = xleft < 0f0
        if q.lsdi && (sdil || icflag == 14 || icflag == 16 || pt(5) || pt(6))
            xmore = q.sdic - q.csdi
            D && rptl(s, " SDIC, CSDI, XMORE=", q.sdic, q.csdi, xmore)
            if icflag == 14 || icflag == 16 || pt(6)
                xmore = q.remove - totcut; D && rptl(s, " IT,XMORE,REMOVE,TOTCUT= ", it, xmore, q.remove, totcut)
            end
            last = !(xmore > cut)
        end
        if last                                                                                       # label 955
            D && rptl(s, " AT 955 REMOVE,TOTCUT,XMORE,PREM,WK4=", q.remove, totcut, xmore, prem, wk4[it], " LSDI, ICFLAG, ITHNPA=", q.lsdi, icflag, q.ithnpa)
            if q.lsdi && sdil
                prem = z ? xmore / fpow(d / 10f0, 1.605f0) : xmore / (q.stagea + q.stageb * d * d); prem > wk4[it] && (prem = wk4[it])
                D && rptl(s, " IT,D,XMORE,CUT,STAGEA,STAGEB,EST PREM= ", it, d, xmore, cut, q.stagea, q.stageb, prem)
                ipos = ineg = 0; org = wk4[it]
                while !(ipos > 0 && ineg > 0)
                    wk4[it] = org - prem; f.sdicls!(); df = q.sdic - q.csdi
                    D && rptl(s, " ITERATIVE THINSDI IT,SDIC WITH EST PREM,CSDI,DIFF,PREM,ORGWK4,WK4,STAGEA,STAGEB,IPOS,INEG,JPNUM= ", it, q.sdic, q.csdi, df, prem, org,
                              wk4[it], q.stagea, q.stageb, ipos, ineg, q.jpnum)
                    abs(df) > 0.5f0 || break
                    df < 0f0 ? (prem -= 0.05f0; ineg = 1) : (prem += 0.05f0; ipos = 1)
                end
                wk4[it] = org
            elseif q.lsdi && (icflag == 14 || icflag == 16 || pt(5) || pt(6))
                D && rptl(s, " IT,D,XMORE,CUT,PREM= ", it, d, xmore, cut, prem)
                prem = (xmore / cut) * prem; prem > wk4[it] && (prem = wk4[it]); ipos = ineg = 0; org = wk4[it]
                while !(ipos > 0 && ineg > 0)
                    wk4[it] = org - prem
                    if icflag == 14 || pt(5)
                        f.rdcls!(); D && rptl(s, " CUTTING TREES- MIN, MAX, SDIC, REMOVE= ", q.valmin, q.valmax, q.sdic, q.remove); df = q.remove - q.sdic
                    else
                        f.rdcls2!(); df = q.sdic - q.csdi
                    end
                    D && rptl(s, " ITERATIVE THINRDEN IT,SDIC WITH EST PREM,CSDI,DIFF,PREM,ORGWK4,WK4,IPOS,INEG,JPNUM= ", it, q.sdic, q.csdi, df, prem, org, wk4[it],
                              ipos, ineg, q.jpnum)
                    abs(df) > 0.01f0 || break
                    if df < 0f0
                        prem -= 0.2f0; ineg = 1; D && rptl(s, " CUT LESS - IT, DBH(IT), PREM =", it, d, prem); prem <= 0f0 && break
                    else
                        prem += 0.2f0; ipos = 1; D && rptl(s, " CUT MORE - IT, DBH(IT), PREM =", it, d, prem); prem > org && break
                    end
                end
                wk4[it] = org
            else
                prem = ((xleft + cut) / cut) * prem
            end
            cut = q.remove - totcut
        end
        totcut += cut; q.tsumd2 -= prem * d * d; q.tclknt -= prem                                     # label 1050
        D && rptl(s, "IT,CUT,TOTCUT,TSUMD2,TCLKNT= ", it, cut, totcut, q.tsumd2, q.tclknt)
        y = 1f0 - q.prlost
        if q.lyard
            loss = prem * q.prlost; x.dsng[it] += loss * q.prdsng; x.ssng[it] += loss * (1f0 - q.prdsng); ctc[it] = ctc[it] + (q.prcrwn * (prem - loss)) + (loss * q.prdsng)
        else
            ctc[it] += prem
        end
        wk4[it] -= prem; x.yrd[it] += prem * q.prlost
        q.cfcut += prem * t.cuft_vol[it]; q.bfcut += prem * y * t.bdft_vol[it]
        q.cmcut += prem * y * t.merch_cuft_vol[it]; q.sccut += prem * y * t.saw_cuft_vol[it]
        q.bacut += prem * d * d * _BA_PER_TREE; q.tcut += prem; this += prem
        D && rpt(s, "(' IT=',I4,' TOTCUT=',F10.3,' CUT=',F10.3,' WK4(IT)=',F8.3,' CUTEFF=',F8.3,' PREM=',F8.3,' PRLOST=',F5.3,' PRDSNG=',F5.3/8X," *
                    "' CFCUT=',F9.2,' BFCUT=',F9.2,' DSNG=',F7.2,' SSNG=',F7.2,' CTCRWN=',F7.2,' YRDLOS=',F10.5)",
                 it, totcut, cut, wk4[it], q.cuteff, prem, q.prlost, q.prdsng, q.cfcut, q.bfcut, x.dsng[it], x.ssng[it], ctc[it], x.yrd[it])
    end
    return this
end

# base/cutqfa.f: the target of each diameter class. False = the activity is dropped (LDELQFA).
function dbg_cutqfa!(s, x::DbgCuts, q::_CutsLoc, prms, D::Bool)::Bool
    vmin = prms[1]; vmax = prms[2] < prms[1] ? 9999f0 : prms[2]; qf = prms[4]; w = prms[5]; g = s.control.sp_groups; z = s.control.zeide_sdi
    D && rptl(s, " ENTERING CUTQFA")
    D && rptl(s, ",VALMIN,VALMAX,ISPCUT,CTPA,CBA,CSDI,QFATAR,QFAC,DIACW,LZEIDE= ", vmin, vmax, q.ispcut, q.ctpa, q.cba, q.csdi, q.qfatar, qf, w, z)
    nd = unsafe_trunc(Int, (vmax - vmin) / w)
    nd > 30 && (D && rptl(s, "***AFTER 500-TPA1=", 0f0); return false)
    rpt_qfa_classes(s, vmin, vmax, w, nd)
    D && rptl(s, " NDCLS= ", nd)
    dc = zeros(Float32, nd); dc[nd] = vmax - w / 2f0; for i in nd-1:-1:1; dc[i] = dc[i+1] - w; end
    D && rptl(s, "NDCLS,DCLS(I)= ", nd, dc...)
    t1 = zeros(Float32, nd); c1 = zeros(Float32, nd); n = s.trees.n
    for i in 1:nd
        lo = dc[i] - w / 2f0; hi = dc[i] + w / 2f0; t1[i] = _clsstk(s, x.wk4, n, 1, q.ispcut, lo, hi, 0f0, 999f0, g)
        if q.qfatar <= 0
            cs = _clsstk(s, x.wk4, n, 2, q.ispcut, lo, hi, 0f0, 999f0, g)
        elseif q.qfatar <= 1
            cs = t1[i]
        else
            dbg_sdicls!(s, q.ispcut, lo, hi, 1, 0); a, b, _, _ = _sdicls(s, s.trees.tpa, q.ispcut, lo, hi; grps = g); cs = z ? b : a
        end
        c1[i] = t1[i] > 0f0 ? cs / t1[i] : 0f0
    end
    D && rptl(s, "INITIAL TPA-TPACLS(J,1)= ", t1...); D && rptl(s, "INITIAL BA OR SDI/TREE-CLSTAR(J,1)= ", c1...)
    D && rptl(s, "INITIAL DEN-CLSTAR(J,1)*TPACLS(J,1)= ", (c1 .* t1)...)
    ctar = q.qfatar <= 0 ? q.cba : q.qfatar <= 1 ? q.ctpa : q.csdi; ctar0 = ctar; sm = 0f0; for i in 1:nd; sm += c1[i] * t1[i]; end
    D && rptl(s, " SUMINV,CTAR,LDELQFA= ", sm, ctar, false)
    sm < ctar && (D && rptl(s, "***AFTER 500-TPA1=", 0f0); return false)
    qp(i) = fpowi(qf, i - 1); dn = 0f0; for i in 1:nd; dn += c1[i] / qp(i); end
    t4 = copy(t1); t2 = zeros(Float32, nd); t3 = zeros(Float32, nd); c2 = zeros(Float32, nd); tpa1 = ctar / dn
    while true
        D && (rptl(s, " ****************AFTER STATEMENT 200"); rptl(s, " TPA1,DINOM,CTAR= ", tpa1, dn, ctar))
        for i in 1:nd; t2[i] = tpa1 / qp(i); t3[i] = t4[i] - t2[i]; end
        D && rptl(s, "THEORETICAL TPA TPA-TPACLS(J,2)= ", t2...); D && rptl(s, "THEORETICAL DENSITY-TPACLS(J,2)*CLSTAR(J,1)= ", (t2 .* c1)...)
        st = 0f0; for i in 1:nd; st += (t3[i] <= 0f0 ? t4[i] : t2[i]) * c1[i]; end
        D && rptl(s, "TPA1,SUMTAR,TPACLS(J,2)= ", tpa1, st, t2...); D && rptl(s, "CURRENT EXESS/DEF-TPACLS(J,3)= ", t3...)
        dn = 0f0; for i in 1:nd; t3[i] > 0f0 ? (dn += c1[i] / qp(i); t4[i] = t3[i]) : (t4[i] = 0f0); end
        D && rptl(s, "DINOM,SUMTAR,TPACLS(I,3)= ", dn, st, t3...)
        sm = 0f0; for i in 1:nd; c2[i] = t3[i] > 0f0 ? c2[i] + t2[i] * c1[i] : t1[i] * c1[i]; sm += c2[i]; end
        D && rptl(s, "SUM,CLSTAR(I,2)= ", sm, c2...)
        abs(ctar0 - sm) < 0.1f0 && break
        dn > 0f0 && (tpa1 = (ctar - st) / dn)
        ctar -= st; abs(tpa1) <= 0.1f0 && break
    end
    D && rptl(s, "***AFTER 500-TPA1=", tpa1)
    q.qfa = (; nd, w, dc, t1, c1, c2, count = Ref(1))
    return true
end
# ENTRY CYCQFA: the next class with too many trees
function _dbg_cycqfa!(s, q::_CutsLoc, D::Bool)
    f = q.qfa; k = f.count
    D && rptl(s, "ENTERING CYCQFA-ICOUNT= ", k[])
    q.cba = q.ctpa = q.csdi = 0f0
    while true
        i = k[]; k[] += 1
        if f.t1[i] * f.c1[i] - f.c2[i] > 0.00001f0
            q.valmin = f.dc[i] - f.w / 2f0; q.valmax = f.dc[i] + f.w / 2f0
            q.qfatar <= 0 ? (q.cba = f.c2[i]) : q.qfatar <= 1 ? (q.ctpa = f.c2[i]) : (q.csdi = f.c2[i]); break
        end
        k[] > f.nd && break
    end
    q.lqfa = false; ex = 0f0
    for i in k[]:f.nd
        ex = f.t1[i] * f.c1[i] - f.c2[i]; D && rptl(s, " EXCESS1= ", ex); ex > 0.00001f0 && (q.lqfa = true)
    end
    k[] > f.nd && (q.lqfa = false)
    D && rptl(s, "LEAVING CYCQFA-ICOUNT= ", k[]); D && rptl(s, "IN CYCQFA-VALMIN,VALMAX,CBA,CSDI,EXCESS1,LQFA= ", q.valmin, q.valmax, q.cba, q.csdi, ex, q.lqfa)
    return
end

"cuts.f:1593-1723 for a cut that is carried out, ahead of it."
function dbg_cuts_1700!(s)
    x = _dbg_cuts(s); x === nothing && return
    m = _mrep(s); q = m.out; m.out = IOBuffer(); txt = Tuple{Int,Vector{UInt8}}[]
    dbg(s, "CUTS") && _dbg_cuts_1700!(s, x, txt)
    if dbg(s, "SDICLS")                                                                    # CALL FVSSTD (2), cuts.f:1738
        dbg_sdicls!(s; wk = x.wk4, prob = map(1:length(x.wk4)) do i                       # PROB as DO 1700 leaves it (:1622-1647)
            p0 = s.trees.tpa[i]; prem = p0 - x.wk4[i]; p = p0 - prem
            !(p > 0.0005f0 || prem == 0f0) ? 0f0 : prem < 0.00001f0 ? p0 : p
        end)
    end
    push!(txt, (0, take!(m.out))); m.out = q; m.e[:cuts1700] = txt
    return
end
"DO 1700 and RDSTR (cuts.f:1718): the lines up to record `it`; `it` = 0: the rest."
function dbg_cuts_tree!(s, it::Int)
    dbg_any(s) || return
    q = get(_mrep(s).e, :cuts1700, nothing); q === nothing && return
    q = q::Vector{Tuple{Int,Vector{UInt8}}}
    (it == 0 || any(x -> x[1] == it, q)) || return
    while !isempty(q); (i, b) = popfirst!(q); write(_mrep(s).out, b); i == it && return; end
    return
end
function _dbg_cuts_1700!(s, x::DbgCuts, txt)
    t = s.trees; x.done = true
    for i in x.ind2
        it = Int(i); prob = t.tpa[it]; prem = prob - x.wk4[it]; p = prob - prem
        if !(p > 0.0005f0 || prem == 0f0)
            rptl(s, "TPA < .0005 REMOVE. IT, DBH, P, PROB, PREM = ", it, t.dbh[it], p, prob, prem)
            prem = prob; x.lyard && (x.yrd[it] += p * x.prlost); x.ivac += 1
        elseif prem < 0.00001f0
            continue
        end
        rptl(s, " IT,PREM,PREM2,DSNG,SSNG,YRDLOS(IT)= ", it, prem, max(0f0, prem - x.dsng[it] - x.ssng[it]), x.dsng[it], x.ssng[it], x.yrd[it])
        x.yrd[it] = prem <= 0f0 ? 0f0 : x.yrd[it] / prem
        rptl(s, " IT,YRDLOS FINAL= ", it, x.yrd[it]); push!(txt, (it, take!(_mrep(s).out)))
    end
    return
end
"cuts.f:1822-1838: the lines around the call of FMSCUT."
function dbg_cuts_fmscut!(s, after::Bool)
    x = _dbg_cuts(s); (x !== nothing && x.done && dbg(s, "CUTS")) || return
    after ? rpt(s, "(/' IN CUTS, TOTALLY CUT TREES=',I5,'; TOT TREES=',I5)", x.ivac, length(x.wk4)) : rpt(s, "(' CUTS: CALLING FMSCUT.')")
    return
end
"cuts.f:1860-1867: the salvage test, ahead of the picture after a salvage."
function dbg_cuts_test!(s)
    x = _dbg_cuts(s); x === nothing && return
    dbg_cuts_salv!(s, 0f0); dbg_cuts_trial!(s)
    dbg(s, "CUTS") && rpt(s, "(' ','CUTS: TESTING FOR SALVAGE W/O CUT: SALVTPA=',F7.2,', TCUT=',F7.2)", dbg_saved(s)[:salvtpa], x.tcut)
    return
end
"cuts.f:1874: PRUNE."
function dbg_cuts_close!(s, ntodo::Int)
    (_dbg_cuts(s) !== nothing && dbg(s, "CUTS")) || return
    rpt(s, "(' CUTS: PRUNE, NTODO=',I4,' ITRN=',I4)", ntodo, count(i -> s.trees.tpa[i] > 1f-10, 1:s.trees.n))       # after TREDEL (cuts.f:255-275)
    return
end
