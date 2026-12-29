# =============================================================================
# ppe_yields.jl — PPE's YIELDS keyword: summary and activity tables of the selected stands, composites over them, the labels and
# weights file (ppbase/src yields.f slcond.f bygrps.f cmadds.f cmprt2.f pplabs.f prtbrh.f hvlbwt.f plbwts.f ppacts.f), CVOUTPUT
# (ppcvut.f).
# =============================================================================
"RITCOL (ritcol.f): the last branch digit in use in columns 5-11 of an internal stand number."
ppe_ritcol(c::AbstractString) = (v = findfirst('0', c); v === nothing ? 7 : v - 1)
_ppe_nodes(cisn) = ppe_ritcol(cisn[5:11])
_ppe_lab(v) = v === nothing ? "" : join(v, ", ")

# SLCND1-4: is the stand selected by SELMGMID and SELSTAND; SELISN; SELSPLAB; SELMSPLB?
function ppe_slcnd1(P::PpeRun, id, mg)
    (a, b) = P.mgm
    (a == PPE_NSET || (b == PPE_NSET ? mg == a : a <= mg <= b)) || return false
    (a, b) = P.sid
    return a == PPE_NOTSET || (b == PPE_NOTSET ? id == a : a <= id <= b)
end
ppe_slcnd2(P::PpeRun, cisn) = P.csisn == "-1" || (P.clisn != "-1" && P.csisn <= cisn <= P.clisn) || cisn == P.csisn
ppe_slcnd3(P::PpeRun, i) = isempty(P.slsplb) || (l = P.st[i].labels; l !== nothing && any(in(l), P.slsplb))
function ppe_slcnd4(P::PpeRun, i)
    h = P.hv
    (!h.lhvall || isempty(P.slhplb)) && return true
    return any(k -> P.st[i].ihvsta[k] != 0 && P.slhplb == h.plab[k] && !(h.lhier && k == 1), 1:h.ixhrvp)
end
function _ppe_selected(P, nm::String = "")
    (P.pdebug && nm != "") || return _ppe_selected0(P)
    out = Int[]
    for i in eachindex(P.st)
        ok = true
        for (k, f) in enumerate((() -> ppe_slcnd1(P, P.st[i].stdid, P.st[i].mgmid), () -> ppe_slcnd2(P, P.st[i].cisn), () -> ppe_slcnd3(P, i), () -> ppe_slcnd4(P, i)))
            ok = f(); pw(P, "(' IN $nm AT CND',I1,', LPROC=',L2)", k, ok); ok || break
        end
        ok && (push!(out, i); pw(P, "(' IN $nm: NSEL=',I5,' ISTND=',I5)", length(out), i))
    end
    return out
end
_ppe_selected0(P) = [i for i in eachindex(P.st) if ppe_slcnd1(P, P.st[i].stdid, P.st[i].mgmid) && ppe_slcnd2(P, P.st[i].cisn) &&
                    ppe_slcnd3(P, i) && ppe_slcnd4(P, i)]

# BYGRPS: the groups YIELDS works through, each a list of stands; `f(list)` is called for each, after the note that announces it.
_bycisn(P, l) = sort(l; by = i -> P.st[i].cisn)
# The runs of equal keys of a sorted list, each sorted by CISN, as bygrps.f finds them: a run ends before the first other key, but the last
# stand always joins the run in front of it, also with another key (I.LT.NSEL in the test).
function _ppe_runs(P, l, key)
    l = sort(l; by = i -> (key(P.st[i]), P.st[i].cisn)); n = length(l); out = Vector{Int}[]; a = 1
    while a <= n
        b = a
        while b < n && key(P.st[l[b]]) == key(P.st[l[a]]); b += 1; end
        z = b == n ? n : b - 1
        push!(out, _bycisn(P, l[a:z])); a = z + 1
    end
    return out
end
_byid(P, l) = reduce(vcat, _ppe_runs(P, l, t -> t.stdid); init = Int[])
function ppe_bygrps(f, P::PpeRun, sel::Vector{Int})
    n = P.nbygrp
    if n == 0
        f(_byid(P, sel))
    elseif n == 1
        for l in _ppe_runs(P, sel, t -> t.stdid)
            id = P.st[l[1]].stdid
            pw(P, "(/' NOTE:  PROCESSING BYSTAND= ',A26,'; THERE ARE ',I4,' STANDS IN THIS GROUP.')", id, length(l)); f(l)
        end
    elseif n == 2
        for l in _ppe_runs(P, sel, t -> t.mgmid)
            mg = P.st[l[1]].mgmid
            pw(P, "(/' NOTE:  PROCESSING BYMGMID= ',A4,'; THERE ARE ',I4,' STANDS IN THIS GROUP.')", mg, length(l)); f(l)
        end
    elseif n == 3
        if isempty(P.slsplb)                                             # the union stays in SLSPLB: it also selects from now on
            first1 = true
            for (k, i) in enumerate(sel)
                l = P.st[i].labels
                tr(u) = P.pdebug && pw(P, "(' IN BYGRPS: I=',I4,' ISNSRT(I)=',I4,' ITOP,IBOT=',2I4,' LNSETS=',I4/T13,'SLSPLB=',A)",
                                       k, i, length(_ppe_lab(u)), 1, length(_ppe_lab(l)), _ppe_lab(u))
                (l === nothing || isempty(l)) && (tr(P.slsplb); continue)
                u = _lb_union(P.slsplb, l)
                if any(!in(u), l)
                    # LBINTR of what fitted and the stand's set, as FVS prints it (these are the ones that WILL be processed)
                    w = _ppe_lab([x for x in u if x in l])
                    first1 ? pw(P, "(/' NOTE: BYSPLAB CANNOT PROCESS ALL ','POLICIES.  THE FOLLOWING WILL NOT BE ','PROCESSED:'/T8,A)", w) :
                             pw(P, "(T8,A)", w)
                    first1 = false
                end
                P.slsplb = u; tr(u)
            end
        end
        for lab in P.slsplb
            l = [i for i in sel if P.st[i].labels !== nothing && lab in P.st[i].labels]
            pw(P, "(/' NOTE:  PROCESSING BYSPLAB= ',A/T9,'THERE ARE ',I4,' STANDS IN THIS GROUP.')", lab, length(l))
            isempty(l) || f(l)
        end
    else
        h = P.hv
        note(k, m) = pw(P, "(/' NOTE:  PROCESSING BYMSPLB= ',A,'; THERE ARE ',I4,' STANDS IN THIS GROUP.')", h.plab[k], m)
        if !isempty(P.slhplb)
            # bygrps.f 400: ITOP is still 0 here, so FVS prints HVPLAB(0) — storage before the array — and never sets ITOP: it would
            # process this one group for ever. One pass, with the label that was asked for.
            pw(P, "(/' NOTE:  PROCESSING BYMSPLB= ',A,'; THERE ARE ',I4,' STANDS IN THIS GROUP.')", P.slhplb, length(sel))
            f(_byid(P, sel))
            return
        end
        for k in 1:h.ixhrvp
            (h.target[k] === nothing || (h.lhier && k == 1)) && continue
            l = [i for i in sel if P.st[i].ihvsta[k] != 0]
            note(k, length(l))
            isempty(l) || f(_byid(P, l))
        end
    end
    return
end

"SUMOUT (sumout.f) for a stand of the run: the table on the report, and on unit `copy` without headings."
function ppe_sumout!(P::PpeRun, t::PpeStand, rows; title::AbstractString, mgmid::String = rpad(first(t.s.plot.mgmt_id, 4), 4),
                     weight::Float32 = 0f0, prt::Bool = true, copy::Int = 0)
    s = t.s; v = s.variant; met = _metric_variant(v)
    if copy > 0
        b = ppe_unit(P, copy)
        write_sum_header(b, length(rows), t.stdid, mgmid, weight, variant_code(v), P.date, P.time, Int(s.plot.pi); cisn = t.cisn)
        for r in rows; write_sum_row(b, r; metric = met); end
    end
    if prt
        io = ppo(P)
        ffmt(io, "(/'STAND ID: ',A26,4X,'MGMT ID: ',A4,4X,A/)", rpad(first(strip(s.plot.stand_id), 26), 26), mgmid, String(rstrip(first(title, 72))))
        ffmt(io, v isa Ontario ? _SUMOUT_HEAD_ON : v isa BritishColumbia ? _SUMOUT_HEAD_BC : _SUMOUT_HEAD)
        for r in rows; write_sum_row(io, r; metric = met); end
    end
    copy > 0 && pw(P, "(/'NOTE:',I3,' LINES OF SUMMARY DATA HAVE BEEN WRITTEN TO THE FILE REFERENCED BY LOGICAL UNIT',I3)", length(rows), copy)
    return
end

# What yields.f clears in the row of the current year while the projection is not finished: IOSUM(7:16).
function ppe_clear_row!(r::SummaryRow)
    r.rem_tpa = r.rem_cuft = r.rem_mcuft = r.rem_scuft = r.rem_bdft = 0
    r.at_ba = r.at_ccf = r.at_topht = 0
    r.period = r.accretion = r.mortality = 0
    return
end

"PRTBRH: the branches a stand went through."
function ppe_prtbrh(io::IO, cisn::String)
    n = _ppe_nodes(cisn)
    n > 0 && ffmt(io, "(' STAND: ',A4,',',(T13,(7(' NODE ',I1,' BRANCH ',A1,:';'))))", cisn[1:4], [(i, cisn[i+4:i+4]) for i in 1:n])
    return
end
"PPLABS: branches, multistand policies (HVLBWT) and stand policies (LBSPLW) of a stand."
function ppe_pplabs(P::PpeRun, i::Int, io::IO = ppo(P))
    t = P.st[i]; h = P.hv
    ppe_prtbrh(io, t.cisn)
    ffmt(io, "(1X)")
    if h.lhvall                                                        # hvlbwt.f; the label that overflows a line is lost
        l = Int[]; nch = 0; np = 0
        line() = (np += 1; ffmt(io, np <= 1 ? "(' MULTISTAND POLICY LABELS: ',15(A,:,', '))" : "(T20,15(A,:,', '))", h.plab[l]))
        for k in 1:h.ixhrvp
            t.ihvsta[k] == 0 && continue
            if nch + length(h.plab[k]) <= 100
                nch += 2 + length(h.plab[k]); push!(l, k)
            else
                line(); empty!(l); nch = 0
            end
        end
        isempty(l) || line()
    end
    if t.labels !== nothing && !isempty(t.labels)
        l = collect(_ppe_lab(t.labels))
        for (k, j) in enumerate(1:100:length(l))
            ffmt(io, k == 1 ? "(/'STAND POLICIES:',T19,A)" : "(T19,A)", String(l[j:min(j + 99, length(l))]))
        end
    end
    return
end

# PLBWTS: the labels and weights file. Records of type 1 (stand and weight), 2 (activities, PPACTS), 3 (stand policies), 4 (multistand
# policies).
function ppe_plbwts(P::PpeRun, i::Int, w::Float32)
    (P.lbwts && P.jlbwts > 0) || return
    t = P.st[i]; io = ppe_unit(P, P.jlbwts)
    ffmt(io, "(A4,T7,A11,T19,'1',T21,'1',T23,A26,1X,A4,1X,E15.7)", P.clbwid, t.cisn, t.stdid, t.mgmid, w)
    ppe_ppacts(P, i, io)
    l = collect(_ppe_lab(t.labels)); n = length(l)
    if n > 0
        j1 = 1; j2 = n
        for k in 1:(n-1)÷56+1
            j2 > j1 + 61 && (j2 = j1 + 55)
            ffmt(io, "(A4,T7,A11,T19,'3',I2,T25,A)", P.clbwid, t.cisn, k, String(l[j1:j2]))
            j1 = j2 + 1; j2 = n
        end
    end
    for k in 1:P.hv.ixhrvp
        t.ihvsta[k] > 0 && ffmt(io, "(A4,T7,A11,T19,'4',I2,T25,A)", P.clbwid, t.cisn, k, P.hv.plab[k])
    end
    return
end

"The composite of several stands (CMADDS, CMPRT): per year, sums weighted with the sampling weights."
mutable struct PpeComposite
    key::Vector{Int}                 # year*10 + 1 when trees were cut in that cycle
    all::Vector{Vector{Float32}}     # ALL(2:16)
    prb::Vector{Float32}; hrv::Vector{Float32}
end
PpeComposite() = PpeComposite(Int[], Vector{Float32}[], Float32[], Float32[])

# IOSUM(1:16) of a summary row: the volumes are the three of PPE's tables (total, merchantable, board feet; in the eastern variants
# merchantable, sawlog, sawlog board feet).
function ppe_iosum(r::SummaryRow, v)::NTuple{16,Int}
    e = v isa Southern || v isa CentralStates || v isa LakeStates || v isa Northeast || v isa Ontario
    v1, v2, w1, w2 = e ? (r.mcuft, r.scuft, r.rem_mcuft, r.rem_scuft) : (r.cuft, r.mcuft, r.rem_cuft, r.rem_mcuft)
    return (r.year, r.age, r.tpa, v1, v2, r.bdft, r.rem_tpa, w1, w2, r.rem_bdft, r.at_ba, r.at_ccf, r.at_topht, r.period, r.accretion, r.mortality)
end
function ppe_cmadds!(P::PpeRun, c::PpeComposite, rows, v, w::Float32)
    for r in rows
        x = ppe_iosum(r, v); h = x[7] > 0 ? 1 : 0; k = x[1] * 10 + h
        xm = w * Float32(x[14])
        a = Float32[j == 1 ? 0f0 : j <= 14 ? Float32(x[j]) * w : Float32(x[j]) * xm for j in 1:16]
        i = searchsortedfirst(c.key, k)
        if i <= length(c.key) && c.key[i] == k
            c.prb[i] += w; c.hrv[i] += w * h; c.all[i] .+= a
        else
            length(c.key) >= 200 && pperrp!(P, false, 11)                  # MXCMRW
            insert!(c.key, i, k); insert!(c.all, i, a); insert!(c.prb, i, w); insert!(c.hrv, i, w * h)
        end
    end
    return
end
_cmround(x::Float32) = _ifix(x + 0.5f0)
"CMPRT and CMPRT2: the composite table on the report (`prt`) and on unit JCPCMP."
function ppe_cmprt(P::PpeRun, c::PpeComposite, prt::Bool)
    n = length(c.key); gone = falses(n)
    P.pdebug && pw(P, "(' IN CMPRT, JPRT, JCOP=',2I4)", prt ? P.joprt : 0, P.jcpcmp)
    for i in 1:n-1                                                      # the uncut and cut rows of one year become one
        (gone[i] || c.key[i] ÷ 10 != c.key[i+1] ÷ 10) && continue
        c.all[i] .+= c.all[i+1]; c.prb[i] += c.prb[i+1]; c.hrv[i] += c.hrv[i+1]; gone[i+1] = true
    end
    met = _metric_variant(P.variant)
    recs = Any[]
    for i in 1:n
        gone[i] && continue
        a = c.all[i]; p = c.prb[i]; o = zeros(Int, 17); o[1] = c.key[i] ÷ 10
        for j in 2:13
            xm = 7 <= j <= 10 ? c.hrv[i] : p
            o[j] = xm < 1f-20 ? 0 : _cmround(a[j] / xm)
        end
        o[17] = _cmround(p)
        frac = p > 1f-20 ? c.hrv[i] / p : 0f0
        if a[14] >= 1f-10
            o[15] = _cmround(a[15] / a[14]); o[16] = _cmround(a[16] / a[14]); o[14] = _cmround(a[14] / p)
        end
        push!(recs, (o, frac))
    end
    id = P.cmpid == PPE_NSET ? something(ppauid!(P), "NONE") : P.cmpid
    row = "2I4,8I6,I5,5I4,I7,F9.6,1X,A4)"
    if met                                                              # metric/ppbase/src/cmprt2.f
        prt && pw(P, _CMPRT2_HEAD_METRIC)
        recs = [(_ppe_cm_metric(o), f) for (o, f) in recs]
    else
        prt && pw(P, _CMPRT2_HEAD)
    end
    prt && for (o, f) in recs; pw(P, "(1X," * row, o, f, id); end
    if P.jcpcmp > 0
        io = ppe_unit(P, P.jcpcmp)
        for (o, f) in recs; ffmt(io, "(" * row, o, f, id); end
        pw(P, "(/' NOTE: ',I3,' LINES OF COMPOSITE DATA WERE WRITTEN TO ','THE DATA SET REFERENCED BY ',I2,' AND LABELED \"',A4,'\"')",
           n, P.jcpcmp, id)
    end
    return
end
const _CMPRT2_HEAD = "(//T40,'COMPOSITE YIELD STATISTICS'/1X,102('-')/T17,'VOLUME PER ACRE   REMOVALS/TREATED ACRE',T68," *
    "'AVE   GROWTH'/T17,17('-'),1X,23('-'),'  BA/     DOM ',11('-'),' TOTAL  FRACTION'/T11," *
    "2('TREES TOTAL MERCH MERCH '),'ACRE     HT  PRD ACC MOR ','SAMPLE OF AREA  MGMT'/" *
    "' YEAR AGE ',2('/ACRE CU FT CU FT BD FT '),'SQFT CCF FT  YRS CUFT/YR WEIGHT TREATED  ID'/" *
    "' ---- --- ',8('----- '),'---- ',5('--- '),'------ ','-------- ----')"

const _CMPRT2_HEAD_METRIC = replace(_CMPRT2_HEAD, "VOLUME PER ACRE   REMOVALS/TREATED ACRE" => "VOLUME PER HA     REMOVALS/TREATED HA  ",
    "'ACRE     HT  PRD" => "' HA      HT  PRD", "2('/ACRE CU FT CU FT BD FT '),'SQFT CCF FT  YRS CUFT/YR" => "2('/HA   CU M  CU M  BD FT '),'SQ M CCF M   YRS CU M/YR")
# metric/ppbase/src/cmprt2.f: the rounded inventory values are converted and rounded again; board feet stay
function _ppe_cm_metric(o)
    n(x) = round(Int, x, RoundNearestTiesAway); v(i) = n(Float32(o[i]) * FT3PACRE_TO_M3PHA)
    return [o[1], o[2], n(Float32(o[3]) / ACRE_TO_HA), v(4), v(5), o[6], n(Float32(o[7]) / ACRE_TO_HA), v(8), v(9), o[10],
            n(Float32(o[11]) * FT2PACRE_TO_M2PHA), o[12], n(Float32(o[13]) * FT_TO_M), o[14], v(15), v(16), o[17]]
end

"YIELDS (yields.f)."
function ppe_yields!(P::PpeRun)
    sel = _ppe_selected(P, "YIELDS")
    isempty(sel) && return pperrp!(P, true, 8)
    ppe_bygrps(P, sel) do list
        comp = PpeComposite(); any = false; init = true
        for i in list
            t = P.st[i]; P.istnd = i; s = t.s; ppe_getstd!(P, t)
            if P.lacts || P.lsum
                ppe_close_heading!(P); _grohed(ppo(P), s)
            end
            rows = ppe_rows(P, t; cut = !P.leorun)
            w = ppweig(P, i; tr = true)
            pw(P, "(/' NOTE:  PROCESSING STAND NUMBER: ',A4,' STAND ID: ',A26,'  MGMT ID (AS INPUT): ',A4,/,'        PPE STAND WEIGHTING FACTOR: ',E15.7)",
               t.cisn[1:4], t.stdid, rpad(first(s.plot.mgmt_id, 4), 4), w)
            (P.lsum || P.lacts) && ppe_pplabs(P, i)
            P.lbwts && ppe_plbwts(P, i, w)
            (P.lsum || P.jcpsum > 0) && (a = ppauid!(P); a === nothing || (s.plot.mgmt_id = a))
            ppe_sumout!(P, t, rows; title = s.control.title, weight = w, prt = P.lsum, copy = P.jcpsum)
            P.lacts && mr_oplist!(s, false)
            ppe_dbs_yields!(P, t, rows)
            P.pdebug && pw(P, "(/' IN YIELDS: ISTND=',I4,' IKNT=',I3,' JCPCMP=',I3,' LINIT=',L2,' LCMPS=',L2,' LEORUN=',L2)", i, length(rows), P.jcpcmp,
                           init, P.lcmps, P.leorun)
            if P.lcmps || (P.jcpcmp > 0 && P.leorun)
                init = false
                ppe_cmadds!(P, comp, rows, s.variant, w); any = true
            end
        end
        if P.lcmps || P.jcpcmp > 0
            (P.lcmps && !P.kr.heading_done) && _grohed(ppo(P), P.st[list[end]].s)
            any && ppe_cmprt(P, comp, P.lcmps)
        end
    end
    return
end
"PPCLOP: end the list of keywords with a line."
ppe_close_heading!(P::PpeRun) = P.kr.heading_done && (P.kr.heading_done = false; pw(P, "(1X,130('-'))"))

"CVOUTPUT (ppcvut.f): the reports of the COVER extension for the selected stands, with some of their switches changed."
function ppe_cvout!(P::PpeRun, r)
    a = r.values; b(i) = r.present[i] && a[i] == 0f0
    txt = ("COVER OUTPUT FOR ANY STAND." => "COVER OUTPUT FOR ALL STANDS.", "SHRUB OUTPUT FOR ANY STAND." => "SHRUB OUTPUT FOR ALL STANDS.",
           "COVER SUMMARY OUTPUT FOR ANY STAND." => "COVER SUMMARY OUTPUT FOR ALL STANDS.")
    for i in 1:3
        b(i) && pw(P, "(T13,'DO NOT PRINT " * txt[i][1] * "')")
        a[i] > 0f0 && pw(P, "(T13,'PRINT " * txt[i][2] * "')")
    end
    b(4) && pw(P, "(T13,'DO NOT WRITE COVER OUTPUT WITHOUT HEADINGS.')")
    a[4] > 0f0 && pw(P, "(T13,'WRITE COVER OUTPUT WITHOUT HEADINGS.')")
    a[5] > 0f0 && pw(P, "(T13,'USE DATA SET REFERENCE NUMBER ',I4,' FOR ','\"CVNOHEAD\" OUTPUT FILE.')", _ifix(a[5]))
    sel = _ppe_selected(P, "PPCVUT")
    isempty(sel) && return pperrp!(P, true, 8)
    for i in _byid(P, sel)
        t = P.st[i]; P.istnd = i; ppe_getstd!(P, t)
        cv = t.s.cover
        (cv === nothing || !cv.active) && continue
        b(1) && (cv.lcover = false); a[1] > 0f0 && (cv.lcover = true)
        b(2) && (cv.lshrub = false); a[2] > 0f0 && (cv.lshrub = true)
        b(3) && (cv.lcvsum = false); a[3] > 0f0 && (cv.lcvsum = true)
        cover_run_rows!(Dict{Int,CoverRow}(), cv, t.s.control.cycle_year[1:Int(t.s.control.ncycle_eff)+1])
        b(4) && (cv.lcvnoh = false); a[4] > 0f0 && (cv.lcvnoh = true)
        a[5] > 0f0 && (cv.jcvnoh = _ifix(a[5]))
        for x in cover_nohead_lines(cv, String(rstrip(t.stdid)), t.mgmid; cisn = t.cisn); println(ppe_unit(P, cv.jcvnoh), x); end
        cover_report(cv, ppo(P), String(rstrip(t.stdid)), String(rstrip(t.mgmid)), rstrip(t.s.control.title); s = t.s)
    end
    return
end
