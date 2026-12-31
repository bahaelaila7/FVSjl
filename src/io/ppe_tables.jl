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
        get(t.hv, :inv, false)::Bool && (m.ifst = 0; return)              # stoprt.f: IFST=0 after the inventory's record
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
    P.pdebug && pw(P, "(/' IN HISTRD: NOSTND=',I4,'; NMPRTD=',I6,'; NAVPRT=',I6)", nostnd(P), length(P.hist), P.navprt)
    return
end
# WRTHST: the history file is rewritten in place, one column narrower (I5 for I6), as FVS does when PROJECT follows READHIST.
function ppe_wrthst!(P::PpeRun)
    P.pdebug && pw(P, "(/' IN WRTHST JIN=',I3,' JOUT=',I3,' NMPRTD=',I6,' LHIST=',L2,' NOSTND=',I5)", P.johist, P.johist, length(P.hist), P.lhist, nostnd(P))
    ppe_histrd!(P); P.lhist = false
    P.pdebug && pw(P, "(/' IN WRTHST, NOSTND=',I5,'; NMPRTD=',I5)", nostnd(P), length(P.hist))
    isempty(P.hist) && return
    b = ppe_unit(P, P.johist); truncate(b, 0)
    for h in P.hist; ffmt(b, "(1X,I5,A11,1X,3I5)", h.ist, h.cisn, h.loc, h.typ, h.cyc); end
    return
end

"SNDTBS: for each stand, and each branch it ended in, the tables from its start to its end."
function ppe_sndtbs!(P::PpeRun)
    h = P.hist; n = length(h); none = true
    order = sortperm(1:n; by = i -> (h[i].cisn, i))
    k = 1; nst = 0; pd = P.pdebug; ipts = copy(order)
    if pd                                                                # sndtbs.f:59
        pw(P, "(/' IN SNDTBS; NMPRTD=',I5,'; NENISN=',I5/' ISNUMS, CISNS, ICYCS, LOCS, IELTS, AND IPTS.')", n, length(unique(x.cisn[1:4] for x in h)))
        n > 0 && pw(P, "(I5,2X,A10,4I5)", (Any[h[i].ist, h[i].cisn, h[i].cyc, h[i].loc, h[i].typ, i] for i in order)...)
    end
    while k <= n
        # one stand: the entries with the same stand number (ONEISN sorts them by cycle, then branches)
        j = k; while j < n && h[order[j+1]].cisn[1:4] == h[order[k]].cisn[1:4]; j += 1; end
        list = order[k:j]; a0 = k; k = j + 1; nst += 1
        i1 = h[list[1]].ist
        if pd && 1 <= i1 <= nostnd(P)
            pw(P, "(/' IN SNDTBS: LPRINT=',L2,' INDXR=',I5,' STDIDS=',A26,' MGMIDS=',A4)", ppe_slcnd1(P, P.st[i1].stdid, P.st[i1].mgmid), i1, P.st[i1].stdid, P.st[i1].mgmid)
        end
        (1 <= i1 <= nostnd(P) && ppe_slcnd1(P, P.st[i1].stdid, P.st[i1].mgmid)) || continue
        sort!(list; by = i -> (h[i].cyc, h[i].cisn, i))
        cyc = sort!(unique(h[i].cyc for i in list))
        byc = [[i for i in list if h[i].cyc == c] for c in cyc]
        ipts[a0:j] = list; brk = a0 .+ cumsum([0; length.(byc)])         # IPTS and ICBRK
        if pd && length(byc) > 1                                         # sndtbs.f:108
            pw(P, "(/' IN SNDTBS: JISN=',I4,'; NCYC2=',I4,'; NRPTS=',I4,' -- IPTS, ICYCS, THEN ICBRK')", nst, length(byc), length(byc[end-1]))
            pw(P, "(1X,20I6)", ipts); pw(P, "(1X,20I6)", [x.cyc for x in h]); pw(P, "(1X,20I6)", a0 - 1 .+ cumsum(length.(byc)))
        end
        length(byc) < 2 && continue                                      # (FVS reads before ICBRK(1) here)
        for r in 1:length(byc[end-1])                                    # NRPTS: the entries of the last grown cycle
            path = ppe_onerpt(P, h, ipts, brk, r)
            pd && path !== nothing && pw(P, "(/' IN SNDTBS, IONER: ',22I5/19X,22I5)", path)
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

# ONERPT: the entries of report `r`, traced back from its last cycle through the branch digits. `ipts`: the places in `h`, `brk[c]` the first of
# cycle c (ICBRK). A stand with fewer branches in an earlier cycle is looked for from the entry IFR+IRPT-1 on, which then belongs to a later cycle.
function ppe_onerpt(P::PpeRun, h, ipts::Vector{Int}, brk::Vector{Int}, r::Int)
    nc = length(brk) - 1; path = zeros(Int, nc); br(ip) = h[ip].cisn[5:11]
    lost(nob) = (pw(P, "(/' IN ONERPT: IRPT=',I4,'; NCYC2=',I4,'; NOB=',I4)", r, nc, nob); pperrp!(P, true, 13); nothing)
    brk[nc] + r - 1 <= length(ipts) || return lost(nc)                   # (FVS reads past the list)
    path[nc] = ipts[brk[nc]+r-1]; path[nc-1] = ipts[brk[nc-1]+r-1]
    cold = br(path[nc-1]); ircl = -1; coldl = "       "
    zero_at(s, i) = i < 1 ? s : s[1:i-1] * "0" * s[i+1:end]
    for nob in nc-2:-1:1
        ifr = brk[nob]; ib = ifr + r - 1
        brk[nob+1] - ifr == 1 && (path[nob] = ipts[ifr]; continue)
        ib <= length(ipts) || return lost(nob)
        cnew = br(ipts[ib])
        cnew != cold && (path[nob] = ipts[ib]; continue)
        if ircl < 0
            ircl = ppe_ritcol(cold); coldl = zero_at(cold, ircl); ircl -= 1
        elseif ircl > 0
            coldl = zero_at(coldl, ircl); ircl -= 1
        end
        k = findlast(i -> (c = br(ipts[i]); c == cold || c == coldl), ifr:ib)
        k === nothing && return lost(nob)
        path[nob] = ipts[ifr+k-1]; cold = br(path[nob])
    end
    return path
end

# RPTWTR and GETPRT: print one report. GETPRT reads the species shares of the current trees of a cycle's record into one INTEGER
# (IPSPCT for IOSPCT), 4 bytes in the place of 12, so every label that follows in the record is taken 8 bytes too early: the volume
# lines show the labels of the trees and of the volume before them, the sample trees those of the board feet, each of them cut at a
# wrong place ("F2G" for DF2, GF2), and the tree line keeps the inventory's.
function ppe_rptwtr(P::PpeRun, ents)
    (P.lsmpt || P.lsndcp) && ppe_close_heading!(P)
    io = ppo(P); s0 = P.st[P.istnd].s; s = deepcopy_report(s0); m = _mrep(s)
    m.jotree = Any[]; m.e = copy(m.e); m.e[:ppe] = false
    ct0 = _NO_COMP
    for e in ents
        P.pdebug && pw(P, "(/' RPTWTR CALLING GETPRT, IPLACE=',I5,'; IPTELS=',I5)", e.loc, e.typ)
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
            st = vcat(lab(:ct), lab(:cv), lab(:mc), lab(:bv), [x[1] for x in m.samp])
            put(k, v) = (c = get(m.comp, k, _NO_COMP); m.comp[k] = ntuple(i -> (c[i][1], v[i]), 4))
            by = join(rpad(first(x, 3), 3) for x in st); at(j) = by[3j+2:3j+4]            # the j-th label from byte 4 on
            put(:ct, [x[2] for x in ct0]); put(:cv, at.(1:4)); put(:mc, at.(5:8)); put(:bv, at.(9:12))
            m.samp = [(at(12 + i), x[2:end]...) for (i, x) in enumerate(m.samp)]
        else
            m.ontrem = 0f0                                                 # GETPRT: ONTREM(7)=0 unless the type is 2
        end
        P.lsndcp && e.typ < 3 && _ppe_rpt_comp(io, s, p.jyr, e.typ == 0)
        m.out = IOBuffer()
        mr_display!(s, p.jyr, p.ifint, p.ioage; lstart = e.typ == 0, last = e.typ == 3)      # the JOTREE records
        m.out = io
    end
    m.out = io
    P.lsmpt && mr_prtexm!(s)
    return
end
# The stand composition block of RPTWTR (ppbase/rptwtr.f, metric/ppbase/rptwtr.f): DISPLY's of 2014, one column further to the right
# and without the CUBIC SAW line that DISPLY has now. The metric volume lines of the current trees keep their diameters in inches, and
# the merchantable line of the removals has no species.
function _ppe_rpt_comp(io, s, jyr::Int, lstart::Bool)
    m = _mrep(s); d = s.control.ev_x.dist; c = s.control; met = _metric_variant(s.variant)
    cm(k, f, i = IN_TO_CM) = Float32[(d[1:6, k] .* (met ? i : 1f0))...; met ? f(d[7, k]) : d[7, k]]
    tpa(k) = cm(k, x -> x / ACRE_TO_HA); vol(k, i = IN_TO_CM) = cm(k, x -> x * FT3PACRE_TO_M3PHA, i)
    sp(k) = _flatcomp(get(m.comp, k, _NO_COMP))
    f1 = "(7X,A9,3X,5F7.1,F8.1,F9.0,' TREES   '," * _FMT_PCT * ")"; f2 = "(7X,A9,3X,5F7.1,F8.1,F9.0,'" * (met ? " CU M/YR " : " CUFT/YR ") * "'," * _FMT_PCT * ")"
    l(u) = "9X,A10,5F7.1,F8.1,F9.0,' " * u * "    '," * _FMT_PCT
    f3 = met ? "(7X,A9/" * l("CU M") * "/" * l("CU M") * ")" : "(7X,A9/" * l("CUFT") * "/" * l("CUFT") * "/" * l("BDFT") * ")"
    std = (c.do_cuft_vol ? ("USER TOTAL", "USER MERCH") : ("TOTAL     ", "MERCH     ")); std3 = c.do_bdft_vol ? "USER MERCH" : "MERCH     "
    function volumes(k, sy, rem)
        i = rem ? IN_TO_CM : 1f0
        v = Any["VOLUME:  ", std[1], vol(k[1], i), sp(sy[1]), std[2], vol(k[2], i)]
        met && rem || push!(v, sp(sy[2]))
        met || append!(v, Any[std3, vol(k[3]), sp(sy[3])])
        ffmt(io, f3, v...)
    end
    if !lstart
        if m.ontrem > 0f0
            ffmt(io, "(/)"); ffmt(io, f1, "REMOVAL  ", tpa(7), sp(:tt)); volumes((8, 9, 10), (:tv, :mr, :br), true)
            ffmt(io, "(/)"); ffmt(io, f1, "RESIDUAL ", tpa(11), sp(:rt))
        end
        ffmt(io, "(/)"); ffmt(io, f2, "ACCRETION", vol(1), sp(:ac))
        ffmt(io, f2, c.mort_on ? "USER MORT" : "MORTALITY", vol(2), sp(:mo))
    end
    ffmt(io, "(/)")
    ffmt(io, "(/,1X,I4,'  TREES',T20,5F7.1,F8.1,F9.0,' TREES   '," * _FMT_PCT * ")", jyr, tpa(3), sp(:ct))
    volumes((4, 5, 6), (:cv, :mc, :bv), false)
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
    t = P.st[i]; o = _mrep(t.s).op; n = o.imgl - 1
    for ii in 1:n
        i = Int(o.iopsrt[ii]); code = Int(o.iact[i, 1])
        (o.iact[i, 4] > 0 && (haskey(_OPLIST_KEY, code) || code == 33)) || continue
        (ext, kw) = _oplist_key(t.s.variant, code); j1 = Int(o.iact[i, 2]); j2 = Int(o.iact[i, 3])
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
