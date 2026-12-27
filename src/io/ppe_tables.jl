# =============================================================================
# ppe_tables.jl — STNDTABS: stand composition and sample tree tables from the records kept during the run (ppbase/src stoprt.f histwt.f
# histrd.f wrthst.f sndtbs.f srtisn.f oneisn.f onerpt.f getprt.f rptwtr.f), and the activities on the labels and weights file.
#
# FVS writes each table entry (one per stand and cycle) to a direct access file and a line about it to the history file (unit 14):
# stand, internal stand number, record, type (0 inventory, 1 cycle, 2 cycle with a harvest, 3 end) and cycle. Here the entries are kept in
# `PpeStand.prt`; a stand that is split passes its past on, as in FVS the past of a branch is found by its internal stand number.
# =============================================================================
# STOPRT, in place of DISPLY's printing (called from mr_display!)
function ppe_stoprt!(s, jyr::Int, ifint::Int, ioage::Int; lstart::Bool, last::Bool)
    m = _mrep(s); l = ppe_link(s)
    l === nothing && return                                              # the end of a run made on a copy
    P = l.P
    (_table_off(s, 1) && _table_off(s, 2)) && return
    ty = lstart ? 0 : last ? 3 : m.ontrem > 0f0 ? 2 : 1
    P.navprt < 0 && return
    t = P.st[l.istnd]
    if lstart                                                            # once; ppe_rows does it on a copy, right after the stand is read
        get(t.hv, :inv, false)::Bool && return
        t.hv[:inv] = true
    elseif get(m.e, :prt_off, false)::Bool
        return
    end
    n = (2, 2, 4, 1)[ty+1]; loc = P.navprt + 1
    if P.navprt + n > 40000                                              # NPTREC (prtspa.f)
        pw(P, "(/' PRINT-DATA FILE RECORD REQUEST= ',I8,'; MAX RECORDS ALLOWED= ',I8)", 40001, 40000)
        P.navprt = -1; pperrp!(P, true, 1)
        return
    end
    P.navprt += n
    ic = lstart ? 0 : Int(s.control.cycle) + (last ? 1 : 0)
    push!(P.prt, PpePrt(l.istnd, t.cisn, loc, ty, ic, jyr, ifint, ioage, copy(s.control.ev_x.dist), copy(m.comp), copy(m.samp),
                        m.ontrem, m.before, m.after, m.ifst))
    ffmt(ppe_unit(P, P.johist), "(1X,I5,A11,T24,I5,2I6)", l.istnd, t.cisn, loc, ty, ic)
    last || (m.ifst = 0)
    return
end

"HISTRD: read the history file back (P.hist, in file order)."
function ppe_histrd!(P::PpeRun)
    P.lhist = true
    empty!(P.hist)
    b = haskey(P.files, P.johist) ? String(take!(copy(P.files[P.johist]))) :
        (f = get(P.kr.units, P.johist, "fort.$(P.johist)"); isfile(f) ? read(f, String) : "")
    for l in eachline(IOBuffer(b))
        length(P.hist) >= 3000 && pperrp!(P, false, 10)                    # MXPRTD
        i(c, w) = Int(_wwpb_fnum(_wwpb_col(l, c, w), 0; integer = true))
        push!(P.hist, (ist = i(2, 5), cisn = _wwpb_col(l, 7, 11), loc = i(24, 5), typ = i(29, 6), cyc = i(35, 6)))
    end
    return
end
# WRTHST: the history file is rewritten in place, one column narrower (I5 for I6), as FVS does when PROJECT follows READHIST.
function ppe_wrthst!(P::PpeRun)
    ppe_histrd!(P); P.lhist = false
    isempty(P.hist) && return
    b = ppe_unit(P, P.johist); truncate(b, 0)
    for h in P.hist; ffmt(b, "(1X,I5,A11,1X,3I5)", h.ist, h.cisn, h.loc, h.typ, h.cyc); end
    return
end

"SNDTBS: for each stand, and each branch it ended in, the tables from its start to its end."
function ppe_sndtbs!(P::PpeRun)
    h = P.hist; n = length(h); none = true
    order = sortperm(1:n; by = i -> (h[i].cisn, i))
    k = 1
    while k <= n
        # one stand: the entries with the same stand number (ONEISN sorts them by cycle, then branches)
        j = k; while j < n && h[order[j+1]].cisn[1:4] == h[order[k]].cisn[1:4]; j += 1; end
        list = order[k:j]; k = j + 1
        i1 = h[list[1]].ist
        (1 <= i1 <= nostnd(P) && ppe_slcnd1(P, P.st[i1].stdid, P.st[i1].mgmid)) || continue
        sort!(list; by = i -> (h[i].cyc, h[i].cisn, i))
        cyc = sort!(unique(h[i].cyc for i in list))
        byc = [[i for i in list if h[i].cyc == c] for c in cyc]
        length(byc) < 2 && continue                                      # (FVS reads before ICBRK(1) here)
        for r in 1:length(byc[end-1])                                    # NRPTS: the entries of the last grown cycle
            path = ppe_onerpt(P, h, byc, r)
            path === nothing && return
            e = h[path[end]]
            (ppe_slcnd2(P, e.cisn) && ppe_slcnd3(P, e.ist) && ppe_slcnd4(P, e.ist)) || continue
            P.istnd = e.ist
            ppe_rptwtr(P, [h[i] for i in path]); none = false
        end
    end
    none && pperrp!(P, true, 8)
    return
end

# ONERPT: the entries of report `r`, traced back from its last cycle through the branch digits.
function ppe_onerpt(P::PpeRun, h, byc, r::Int)
    nc = length(byc); path = zeros(Int, nc)
    r <= length(byc[nc]) || (pperrp!(P, true, 13); return nothing)
    path[nc] = byc[nc][r]; path[nc-1] = byc[nc-1][r]
    cold = h[path[nc-1]].cisn[5:11]; ircl = -1; coldl = "       "
    zero_at(s, i) = i < 1 ? s : s[1:i-1] * "0" * s[i+1:end]
    for nob in nc-2:-1:1
        l = byc[nob]
        length(l) == 1 && (path[nob] = l[1]; continue)
        r <= length(l) || (pperrp!(P, true, 13); return nothing)
        cnew = h[l[r]].cisn[5:11]
        cnew != cold && (path[nob] = l[r]; continue)
        if ircl < 0
            ircl = ppe_ritcol(cold); coldl = zero_at(cold, ircl); ircl -= 1
        elseif ircl > 0
            coldl = zero_at(coldl, ircl); ircl -= 1
        end
        found = false
        for i in r:-1:1
            c = h[l[i]].cisn[5:11]
            (c == cold || c == coldl) || continue
            path[nob] = l[i]; cold = c; found = true
            break
        end
        if !found
            pw(P, "(/' IN ONERPT: IRPT=',I4,'; NCYC2=',I4,'; NOB=',I4)", r, nc, nob); pperrp!(P, true, 13)
            return nothing
        end
    end
    return path
end

# RPTWTR and GETPRT: print one report. GETPRT reads the species shares of the current trees of a cycle's record into one INTEGER
# (IPSPCT for IOSPCT), so every label that follows in the record is taken three places too early: the volume lines show the labels of
# the trees and of the volume before them, the sample trees those of the board feet, and the tree line keeps the inventory's.
function ppe_rptwtr(P::PpeRun, ents)
    (P.lsmpt || P.lsndcp) && ppe_close_heading!(P)
    io = ppo(P); s0 = P.st[P.istnd].s; s = deepcopy_report(s0); m = _mrep(s)
    m.jotree = Any[]; m.e = copy(m.e); m.e[:ppe] = false
    m.out = P.lsndcp ? io : IOBuffer()
    ct0 = _NO_COMP
    for e in ents
        k = findlast(p -> p.loc == e.loc, P.prt)
        (k === nothing || P.prt[k].typ != e.typ) && (pw(P, "(/' DATA RECORD NUMBER=',I5,'; RECORD DESCRIPTION WORD ','SHOULD BE ',I5," *
            "' BUT ACTUALLY IS ',I5)", e.loc, e.typ, k === nothing ? 0 : P.prt[k].typ); pperrp!(P, false, 12))
        p = P.prt[k]
        copyto!(s.control.ev_x.dist, p.dist)
        m.comp = copy(p.comp); m.samp = copy(p.samp); m.ontrem = p.ontrem; m.before = p.before; m.after = p.after; m.ifst = p.ifst
        if e.typ == 0
            ct0 = get(m.comp, :ct, _NO_COMP); m.ifst = 0
            P.lsndcp && mr_gheads_stand(io, s)
        elseif e.typ < 3
            lab(k) = [x[2] for x in get(m.comp, k, _NO_COMP)]
            st = vcat(lab(:ct), lab(:cv), lab(:mc), lab(:bv), [x[2] for x in m.samp])
            put(k, v) = (c = get(m.comp, k, _NO_COMP); m.comp[k] = ntuple(i -> (c[i][1], v[i]), 4))
            put(:ct, [x[2] for x in ct0]); put(:cv, st[2:5]); put(:mc, st[6:9]); put(:bv, st[10:13])
            m.samp = [(x[1:1]..., st[13+i], x[3:end]...) for (i, x) in enumerate(m.samp)]
        else
            m.ontrem = 0f0                                                 # GETPRT: ONTREM(7)=0 unless the type is 2
        end
        mr_display!(s, p.jyr, p.ifint, p.ioage; lstart = e.typ == 0, last = e.typ == 3)
    end
    m.out = io
    P.lsmpt && mr_prtexm!(s)
    return
end
"A shallow stand for printing: its own report values, everything else shared."
function deepcopy_report(s0)
    keep = IdDict{Any,Any}()
    for f in fieldnames(typeof(s0)); f === :control || (x = getfield(s0, f); isbits(x) || (keep[x] = x)); end
    keep[_mrep(s0).out] = _mrep(s0).out
    g = get(_mrep(s0).e, :gen, nothing); g === nothing || (keep[g] = g)
    return Base.deepcopy_internal(s0, keep)
end

"PPACTS (oplist.f): the accomplished activities of a stand on the labels and weights file, record type 2."
function ppe_ppacts(P::PpeRun, i::Int, io::IO)
    t = P.st[i]; o = _mrep(t.s).op; met = _metric_variant(t.s.variant); n = o.imgl - 1
    for ii in 1:n
        i = Int(o.iopsrt[ii]); code = Int(o.iact[i, 1])
        (o.iact[i, 4] > 0 && (haskey(_OPLIST_KEY, code) || code == 33)) || continue
        (ext, kw) = _oplist_key(met, code); j1 = Int(o.iact[i, 2]); j2 = Int(o.iact[i, 3])
        if code == 33
            k = trunc(Int, o.parms[j1+1]); k > 500 && (k -= 500)
            ext = "CMPU"; kw = rpad(get(get(_mrep(t.s).e, :ctstv5, Dict{Int,String}()), k, ""), 8); j2 = j1
        end
        f = "(A4,T7,A11,T19,'2',I2,T22,A4,T27,A8,T36,I4,:,T41,4F10.2)"
        j1 <= 0 && (ffmt(io, f, P.clbwid, t.cisn, 1, ext, kw, Int(o.idate[i])); continue)
        jend = j2
        for nc in 1:(jend-j1)÷4+1
            j2 > j1 + 4 && (j2 = j1 + 3)
            ffmt(io, f, P.clbwid, t.cisn, nc, ext, kw, Int(o.idate[i]), o.parms[j1:j2])
            j1 = j2 + 1; j2 = jend
        end
    end
    return
end
