# =============================================================================
# ppe_keywords.jl — the master keyword reader of the landscape program (ppbase/src/ppin.f; ppinit.f; mstrit.f).
# Messages go to JOPPRT = JOSTND, the main report. Labels in comments are ppin.f's.
# =============================================================================
"PPINIT: the state a run (or PPSINIT) starts with. BLOCK DATA PPEBLK's output switches are not reset."
function ppinit!(P::PpeRun)
    P.miy[1] = 0; P.miy[2:end] .= 10
    fill!(P.lpause, false)
    P.cautid = "0000"; P.nautid = 0
    P.lareas = false; P.lrestr = false; P.lastin = false; P.leorun = false
    empty!(P.st); empty!(P.isnsrt); P.istnd = 0
    P.lmint = P.lmcyc = P.lstyr = false
    P.jcpcmp = P.jcpsum = 0; P.jexopt = -1
    P.jlbwts = P.joprt; P.lbwts = false; P.clbwid = " LBW"; P.cmpid = PPE_NSET
    P.micyc = 1; P.nbygrp = 0; P.ltmpac = P.ltmpad = false
    ppe_selint!(P)
    splait!(P.sp); spnbit!(P.sp); sprdit!(P.sp)
    P.hv = PpeHarvest(); _pm(P) && (P.hv.hxsize = 0.4046945f0)           # metric/ppbase/hvinit.f: ACRtoHA, though the other uses take acres
    P.gp = WwpbGP(); P.wwpb = nothing; P.wctx = nothing
    return
end
function ppe_selint!(P::PpeRun)                                          # selint.f
    P.mgm = (PPE_NSET, PPE_NSET); P.sid = (PPE_NOTSET, PPE_NOTSET); P.csisn = "-1"; P.clisn = "-1"
    empty!(P.slsplb); P.slhplb = ""
    return
end
"MSTRIT: the option template becomes the empty one and is not used."
mstrit!(P::PpeRun) = (P.template = nothing; P.ltmpac = false; P.ltmpad = false; nothing)

struct _PpeEnd <: Exception end                                          # END=80 of a READ from the keyword unit
_ppe_read(kr::KeywordReader) = eof(kr.io) ? throw(_PpeEnd()) : read_raw_line!(kr)
_ppe_ids(P::PpeRun) = String[t.stdid for t in P.st]

"PPIN: read master keywords up to the next ADDSTAND (`:stand`) or PROJECT (`:project`; `:continue` after RESTORE)."
function ppin!(P::PpeRun)::Symbol
    kr = P.kr; ms = P.ms
    P.lin1st && (P.lin1st = false; ppinit!(P))
    while true
        r = read_keyword!(kr; ldebug = false)
        if r.status == KW_EOF
            if kr.icl1 != 0
                switch_input!(kr, kr.icl1); kr.icl1 = 0
                continue
            end
            _ppe_eof(P)
        elseif r.status == KW_STOP
            errgro!(ms, 6; irecnt = kr.record_count)
            continue
        end
        P.pdebug && rpt_keydmp(ms, kr, r)                                # keyrdr.f:171 LDEBUG
        k = String(strip(r.name))
        isempty(k) && continue                                           # TABLE(3) is blank: 1300 GOTO 10
        f = get(_PPIN, k, nothing)
        f === nothing && (xnokey!(ms, r, kr); continue)
        try
            res = f(P, r, _a8(r.name))
            res isa Symbol && return res
        catch e
            e isa _PpeEnd || rethrow()
            kr.icl1 == 0 && _ppe_eof(P)                                  # 80
            switch_input!(kr, kr.icl1); kr.icl1 = 0
        end
    end
end
_ppe_eof(P::PpeRun) = (errgro!(P.ms, 2; irecnt = P.kr.record_count); throw(PpeStop()))
_ppe_bad(P::PpeRun, r) = (rpt_keydmp(P.ms, P.kr, r); errgro!(P.ms, 4); nothing)      # KEYDMP, ERRGRO (.TRUE.,4)

# A data file of AREALOCS, NEIGHBOR, RDACCESS, LDMGMTID: the keyword unit or another one, on from where it was left.
function _ppe_infile(P::PpeRun, u::Int)
    kr = P.kr
    return u == kr.iread ? (() -> eof(kr.io) ? nothing : readline(kr.io)) : unit_reader(kr, u)
end
_ppe_setunit!(P, u) = (old = P.joprt; b = ppo(P); u == old && return; P.files[old] = b; P.joprt = u;
                       n = get!(() -> IOBuffer(), P.files, u); _mrep(P.ms).out = n; for t in P.st; _mrep(t.s).out = n; end; nothing)

const _PPIN = Dict{String,Function}()
_ppk(f, names...) = for n in names; _PPIN[n] = f; end
_i1(r, i = 1) = _ifix(r.values[i])

_ppk("REWIND") do P, r, k
    r.present[1] || return _ppe_bad(P, r)
    u = _i1(r)
    pw(P, "(/1X,A8,'   DATA SET REFERENCE NUMBER=',I3)", k, u)
    delete!(P.kr.unit_pos, u); u == P.kr.iread ? seekstart(P.kr.io) : delete!(P.kr.streams, u)
    return
end
_ppk("ENDFILE") do P, r, k
    u = _i1(r)
    u > 0 || return _ppe_bad(P, r)
    pw(P, "(/1X,A8,'   DATA SET REFERENCE NUMBER=',I3)", k, u)
    return
end
_ppk("ADDSTAND") do P, r, k
    P.lrestr && (rpt_keydmp(P.ms, P.kr, r); pperrp!(P, true, 7); return)
    (isempty(P.st) && !(P.ltmpac || P.ltmpad)) && mstrit!(P)
    pw(P, "(/1X,A8,'   ADD ONE STAND TO THE DATA BASE.')", k)
    P.naurps = 1
    if r.values[1] > 1f0
        P.naurps = _i1(r)
        pw(P, "(T13,'AUTOMATICALLY CREATE ',I3,' REPLICATIONS ','OF THIS STAND AND GIVE EACH A UNIQUE RANDOM NUMBER ','SEQUENCE.')", P.naurps)
    end
    return :stand
end
_ppk("DEBUG") do P, r, k
    r.present[1] && _ppe_setunit!(P, _i1(r))
    pw(P, "(/1X,A8,'   DEBUG PARALLEL PROCESSING EXTENSION.')", k)
    P.pdebug = true
    return
end
_ppk("NODEBUG") do P, r, k
    P.pdebug = false
    pw(P, "(/1X,A)", k)
    return
end
_ppk("PROJECT") do P, r, k
    if P.leorun
        pw(P, "(/1X,A8,'   END OF PROJECTION ALREADY OCCURRED.')", k); pperrp!(P, true, 8)
        return
    end
    P.lhist && ppe_wrthst!(P)
    P.lrestr && (pw(P, "(/1X,A8,'   CONTINUE PROJECTION.')", k); return :continue)
    if P.istnd <= 0
        pw(P, "(/1X,A8,'   STAND COUNTER=',I3)", k, P.istnd); pperrp!(P, true, 8)
        return
    end
    pw(P, "(/1X,A8,'   THERE ARE',I5,' STANDS TO PROJECT.')", k, P.istnd)
    P.lastin = true
    return :project
end
_ppk("MSTRINT") do P, r, k
    P.istnd > 0 && return pperrp!(P, true, 9)
    n = r.present[2] ? _i1(r, 2) : 10
    i = r.present[1] ? abs(_i1(r)) + 1 : 1
    if i == 1
        P.miy[2:end] .= n
        pw(P, "(/1X,A8,3X,'ALL MASTER CYCLES;  PERIOD LENGTH=',I3)", k, n)
    else
        i >= MAXCY1 && return _ppe_bad(P, r)
        P.miy[i] = n
        pw(P, "(/1X,A8,3X,'MASTER CYCLE=',I3,'; PERIOD LENGTH=',I3)", k, i - 1, n)
    end
    P.lmint = true
    return
end
_ppk("MSTRCYCS") do P, r, k
    P.istnd > 0 && return pperrp!(P, true, 9)
    P.lmcyc = true
    1f0 <= r.values[1] <= Float32(MAXCYC) || return _ppe_bad(P, r)
    P.mncyc = _i1(r)
    pw(P, "(/1X,A8,'   NUMBER OF MASTER CYCLES=',I3)", k, P.mncyc)
    return
end
_ppk("STARTYR") do P, r, k
    P.istnd > 0 && return pperrp!(P, true, 9)
    P.miy[1] = _i1(r); P.lstyr = true
    pw(P, "(/1X,A8,'   MASTER STARTING YEAR=',I5)", k, P.miy[1])
    return
end
_ppk("READHIST") do P, r, k
    r.present[1] && (P.johist = _i1(r))
    pw(P, "(/1X,A8,'   READ SIMULATION HISTORY FILE USING DATA ','SET REFERENCE NUMBER',I3)", k, P.johist)
    ppe_histrd!(P)
    return
end

# ── selection of the stands that are reported ───────────────────────────────────────────────────────────────
const _PPE_NOSEL = "(/1X,A8,'   NO SELECTION CRITERIA SPECIFIED.')"
_isn0(c) = (v = collect(first(rpad(c, 11), 11)); for i in 5:11; v[i] == ' ' && (v[i] = '0'); end; String(v))
_ppk("SELISN") do P, r, k
    l = rpad(_ppe_read(P.kr), 80)
    a = l[1:20]; b = l[21:40]
    P.csisn = isempty(strip(a)) ? "-1" : a[1:11]
    P.clisn = isempty(strip(l[21:31])) ? "-1" : b[1:11]
    if P.clisn == "-1"
        P.csisn == "-1" && return pw(P, _PPE_NOSEL, k)
        P.csisn = _isn0(P.csisn)
        pw(P, "(/1X,A8,'   STAND WITH INTERNAL STAND NUMBER= ',A11,' WILL BE PROCESSED FOR OUTPUT.')", k, P.csisn)
    elseif P.csisn == "-1"
        pw(P, "(/1X,A8,'   SECOND ISN SPECIFIED WITHOUT THE FIRST.')", k); errgro!(P.ms, 4)
    else
        P.csisn = _isn0(P.csisn); P.clisn = _isn0(P.clisn)
        pw(P, "(/1X,A8,'   STANDS WITH INTERNAL STAND NUMBERS GREATER ','OR EQUAL TO ',A11/T13,'AND LESS THAN OR EQUAL TO ',A11," *
              "' WILL BE PROCESSED FOR OUTPUT.')", k, P.csisn, P.clisn)
    end
    return
end
_ppk("SELSTAND") do P, r, k
    l = _ppe_read(P.kr); a = _wwpb_col(l, 1, 26); b = _wwpb_col(l, 29, 26)
    P.sid = (isempty(strip(a)) ? PPE_NOTSET : a, isempty(strip(b)) ? PPE_NOTSET : b)
    if P.sid[2] == PPE_NOTSET
        P.sid[1] == PPE_NOTSET && return pw(P, _PPE_NOSEL, k)
        pw(P, "(/1X,A8,'   STAND WITH STAND IDENTIFICATION= ''',A8,''' WILL BE PROCESSED FOR OUTPUT.')", k, P.sid[1])
    elseif P.sid[1] == PPE_NOTSET
        pw(P, "(/1X,A8,'   SECOND STAND ID SPECIFIED WITHOUT THE FIRST.')", k); errgro!(P.ms, 4)
    else
        pw(P, "(/1X,A8,'   STANDS WITH STAND IDENTIFICATIONS ','GREATER OR EQUAL TO ''',A8,''''/T13,'AND LESS THAN OR EQUAL TO ''',A8," *
              "''' WILL BE PROCESSED FOR OUTPUT.')", k, P.sid[1], P.sid[2])
    end
    return
end
_ppk("SELMGMID") do P, r, k
    l = _ppe_read(P.kr); a = _wwpb_col(l, 1, 4); b = _wwpb_col(l, 11, 4)
    P.mgm = (isempty(strip(a)) ? PPE_NSET : a, isempty(strip(b)) ? PPE_NSET : b)
    if P.mgm[2] == PPE_NSET
        P.mgm[1] == PPE_NSET && return pw(P, _PPE_NOSEL, k)
        pw(P, "(/1X,A8,'   STANDS WITH MANAGEMENT IDENTIFICATION ''',A4,''' WILL BE PROCESSED FOR OUTPUT.')", k, P.mgm[1])
    elseif P.mgm[1] == PPE_NSET
        pw(P, "(/1X,A8,'   SECOND MANAGEMENT ID SPECIFIED WITHOUT ','THE FIRST.')", k); errgro!(P.ms, 4)
    else
        pw(P, "(/1X,A8,'   STANDS WITH MANAGEMENT IDENTIFICATIONS ','GREATER OR EQUAL TO ''',A4,''''/T13,'AND LESS THAN OR EQUAL TO ''',A4," *
              "''' WILL BE PROCESSED FOR OUTPUT.')", k, P.mgm[1], P.mgm[2])
    end
    return
end
# LBSTRD / LBGET1 for the master: the label reader of the stand keywords
function _ppe_labels(P::PpeRun)
    set, kode = _lb_read_set!(P.kr)
    kode > 1 && throw(_PpeEnd())
    return set, kode
end
_ppk("SELSPLAB") do P, r, k
    P.slsplb, kode = _ppe_labels(P)
    l = join(P.slsplb, ", ")
    pw(P, length(l) > 90 ? "(/1X,A8,'   IF ANY MEMBER OF: '/T13,A)" : "(/1X,A8,'   IF ANY MEMBER OF: ',A)", k, l)
    pw(P, "(T13,'IS ALSO IN A STAND LABEL, THE STAND IS SELECTED.')")
    if kode == 1
        pw(P, "(/' ********   WARNING: THIS LABEL SET IS SHORTER ','THAN THE ONE YOU SPECIFIED.')"); rcdset!(P.ms, 1)
    end
    return
end
_ppk("SELMSPLB") do P, r, k
    P.slhplb, kode = _lb_policy_label(P.kr)
    kode == 2 && throw(_PpeEnd())
    isempty(P.slhplb) && return pw(P, "(/1X,A8,'   OPTION HAS BEEN TURNED OFF.')", k)
    pw(P, "(/1X,A8,'   STANDS THAT APPLY TO MULTISTAND POLICY \"',A,'\" ARE SELECTED FOR OUTPUT.')", k, P.slhplb)
    if kode == 1
        pw(P, "(/' ********   WARNING: THIS LABEL IS SHORTER ','THAN THE ONE YOU SPECIFIED.')"); rcdset!(P.ms, 1)
    end
    return
end
"""
LBGET1 with KIND = 1 (lbget1.f): one label of at most 40 characters, in which a period stays, as ". ". `rec` = a record already read,
used from its first character on. Returns (label, KODE): 1 = too long, 2 = end of file.
"""
function _lb_policy_label(kr::KeywordReader, rec::Union{Nothing,String} = nothing; n::Int = 80, i::Int = 0)
    mem = Char[]; blank = false; perd = false; done = true
    next() = (rec = rpad(first(readline(kr.io), n), n); kr.record_count += 1; i = 0)
    if rec === nothing
        eof(kr.io) && return "", 2
        next()
    else
        rec = rpad(first(rec, n), n)
    end
    long() = (while endswith(rstrip(rec), '&') && !eof(kr.io); next(); end; (String(mem), 1))
    while true
        i += 1
        i > n && return String(mem), 0
        c = rec[i]
        if c == '&'
            eof(kr.io) && return String(mem), 2
            next(); continue
        end
        isempty(mem) && c in (' ', ',', '.') && continue
        c == ',' && return String(mem), 0
        c == ' ' && (blank = true; continue)
        c == '.' && (perd || (perd = true; done = false); continue)
        if perd && !done
            done = true; blank = false
            length(mem) + 3 <= 40 || return long()
            push!(mem, '.', ' ', c)
        elseif blank
            length(mem) + 2 <= 40 || return long()
            push!(mem, ' ', c); blank = false
        else
            length(mem) + 1 <= 40 || return long()
            push!(mem, c)
        end
    end
end
_ppk("NOSELECT") do P, r, k
    ppe_selint!(P); pw(P, "(/1X,A8,'   \"SELECT\" OPTIONS HAVE BEEN TURNED OFF.')", k)
end
for (name, n, txt) in (("BYSTAND", 1, "STAND"), ("BYMGMID", 2, "MANAGEMENT IDENTIFICATION CODES"), ("BYSPLAB", 3, "STAND MANAGEMENT POLICIES"),
                       ("BYMSPLB", 4, "MULTISTAND POLICIES"))
    fm = "(/1X,A8,'   YIELDS PROCESSING IS GROUPED BY " * txt * ".')"
    _ppk((P, r, k) -> (P.nbygrp = n; pw(P, fm, k)), name)
end
_ppk("NOBYGRP") do P, r, k
    P.nbygrp = 0; pw(P, "(/1X,A8,'   \"BYGROUP\" OPTIONS HAVE BEEN TURNED OFF.')", k)
end

# ── weights, ids, output switches ─────────────────────────────────────────────────────────────────────────
_ppk("NEWEIGHT") do P, r, k
    l = _ppe_read(P.kr); id = _wwpb_col(l, 1, 11)[2:11]                   # CNEWID*10 read with A11: the first character is lost
    w = _spf(l, 21, 10)
    if isempty(P.st)
        pw(P, "(/1X,A8,'   ATTEMPT TO FIND ISN= ',A11,' FAILED.')", k, id); pperrp!(P, true, 8)
        return
    end
    j = findfirst(t -> t.cisn == id * " ", P.st)                           # an 11 character ISN never ends in a blank
    if j === nothing
        pw(P, "(/1X,A8,'   ATTEMPT TO FIND ISN= ',A11,' FAILED.')", k, id); errgro!(P.ms, 4)
        return
    end
    pw(P, "(/1X,A8,'   INTERNAL STAND NUMBER= ',A11,'; OLD BRANCH WEIGHT=',F15.7,'; NEW WEIGHT=',F15.7)", k, id, P.st[j].brchwt, w)
    P.st[j].brchwt = w
    return
end
_ppk("COMPID") do P, r, k
    P.cmpid = _wwpb_col(_ppe_read(P.kr), 1, 4)
    pw(P, "(/1X,A8,'   COMPOSITE YIELD TABLES ARE IDENTIFIED BY ','THE FOLLOWING: ',A4)", k, P.cmpid)
end
_ppk("LABWTSID") do P, r, k
    P.clbwid = _wwpb_col(_ppe_read(P.kr), 1, 4)
    pw(P, "(/1X,A8,'   THE LABELS AND WEIGHTS RECORDS ARE ','IDENTIFIED BY THE FOLLOWING: ',A4)", k, P.clbwid)
end
for (name, fld, val, txt) in (("COMPOSIT", :lcmps, true, "COMPOSITE YIELD TABLES WILL BE GENERATED."),
                              ("NOCOMPOS", :lcmps, false, "COMPOSITE YIELD TABLES WILL NOT BE GENERATED."),
                              ("SUMMARY", :lsum, true, "SUMMARY DATA WILL BE PRINTED."),
                              ("NOSUM", :lsum, false, "SUMMARY DATA WILL NOT BE PRINTED."),
                              ("ACTSUM", :lacts, true, "ACTIVITY SUMMARIES WILL BE PRINTED."),
                              ("NOACTSUM", :lacts, false, "ACTIVITY SUMMARIES WILL NOT BE PRINTED."),
                              ("SNDCMP", :lsndcp, true, "STAND COMPOSITON TABLES WILL BE PRINTED."),
                              ("NOSNDCMP", :lsndcp, false, "STAND COMPOSTION TABLES WILL NOT BE PRINTED."),
                              ("SMPTRE", :lsmpt, true, "SAMPLE TREE AND STAND ATTRIBUTE TABLES WILL BE PRINTED."),
                              ("NOSMPTRE", :lsmpt, false, "SAMPLE TREE AND STAND ARRTIBUTE TABLES WILL NOT BE PRINTED."),
                              ("NOLABWTS", :lbwts, false, "THE LABELS AND WEIGHTS FILE WILL NOT BE WRITTEN."),
                              ("NOCOPSUM", :jcpsum, 0, "NO SUMMARY YIELD TABLES WILL BE WRITTEN WITHOUT HEADINGS."),
                              ("NOCOPCMP", :jcpcmp, 0, "NO COMPOSITE YIELD TABLES WILL BE WRITTEN WITHOUT HEADINGS."),
                              ("NOAUTOID", :nautid, 0, "MGMTID FIELD IS NOT AUTOMATICALLY GENERATED."))
    fm = "(/1X,A8,'   " * txt * "')"
    _ppk((P, r, k) -> (setfield!(P, fld, val); pw(P, fm, k)), name)
end
_ppk("COPYSUM") do P, r, k                                                # the message always names JOCOPY = JOSUM = 4
    P.jcpsum = r.present[1] ? _i1(r) : 4
    pw(P, "(/1X,A8,'   SUMMARY YIELD TABLES WILL ','BE COPIED, WITHOUT HEADINGS, ','TO THE DATA SET REFERENCED BY ',I2)", k, 4)
end
_ppk("COPYCOMP") do P, r, k
    P.jcpcmp = r.present[1] ? _i1(r) : 4
    pw(P, "(/1X,A8,'   COMPOSITE YIELD TABLES WILL ','BE COPIED, WITHOUT HEADINGS, ','TO THE DATA SET REFERENCED BY ',I2)", k, P.jcpcmp)
end
_ppk("LABWTS") do P, r, k
    P.lbwts = true
    r.values[1] > 0f0 && (P.jlbwts = _i1(r))
    pw(P, "(/1X,A8,'   THE LABELS AND WEIGHTS FILE WILL',' BE WRITTEN TO DATA SET REFERENCE NUMBER ',I3)", k, P.jlbwts)
end
_ppk("AUTOID") do P, r, k
    P.nautid = 1
    P.cautid = r.values[1] < 0f0 ? _wwpb_col(_ppe_read(P.kr), 1, 4) : lpad(_i1(r), 4, '0')
    pw(P, "(/1X,A8,'   MGMTID FIELD IS AUTOMATICALLY GENERATED ','STARTING WITH \"',A4,'\"')", k, P.cautid)
end

# ── reports ───────────────────────────────────────────────────────────────────────────────────────────────
_ppk("STNDTABS") do P, r, k
    pw(P, "(/1X,A8,'   PRINT STAND TABLES.')", k)
    if !(P.lsndcp || P.lsmpt)
        pw(P, "(T13,'''',A8,''' AND ''',A8,''' ARE IN EFFECT.')", "NOSNDCMP", "NOSMPTRE"); pperrp!(P, true, 8)
        return
    end
    ppe_histrd!(P)
    isempty(P.hist) && return pperrp!(P, true, 8)
    sav = P.istnd; ppe_sndtbs!(P); P.istnd = sav
    return
end
_ppk("YIELDS") do P, r, k
    pw(P, "(/1X,A8,'   PROCESS YIELD TABLES.')", k)
    if !(P.lsum || P.lcmps || P.jcpcmp > 0 || P.jcpsum > 0 || P.lacts)
        pw(P, "(T13,4('''',A8,''','),' AND ''',A8,''' ARE IN EFFECT.')", "NOCOMPOS", "NOSUM   ", "NOCOPSUM", "NOACTSUM", "NOCOPCMP")
        pperrp!(P, true, 8)
        return
    end
    if isempty(P.st)
        ppe_histrd!(P); pperrp!(P, true, 8)
        return
    end
    ppe_yields!(P)
    return
end
_ppk("CVOUTPUT") do P, r, k
    pw(P, "(/1X,A8,'   PROCESS COVER MODEL OUTPUT.')", k)
    ppe_cvout!(P, r)
    return
end

# ── options for the harvest policies ──────────────────────────────────────────────────────────────────────
_pm(P::PpeRun) = _metric_variant(P.variant)                             # metric/ppbase/ppin.f
_ppk("MXCLRCUT") do P, r, k
    h = P.hv
    r.present[1] && (h.hvmxcc = r.values[1] * (_pm(P) ? HA_TO_ACRE : 1f0))
    h.lhvmxc = true
    pw(P, "(/1X,A8,'   MULTISTAND POLICY SELECTION WILL LIMIT ','CONTIGUOUS CLEAR CUTS TO ',F6.2,' " * (_pm(P) ? "HA" : "ACRES") * " FOR SELECTED STANDS.'/" *
          "T13,'STANDS WILL NOT BE SPLIT RESULTING IN ','TARGETS NOT BEING \"EXACTLY\" REACHED.')", k, _pm(P) ? h.hvmxcc * ACRE_TO_HA : h.hvmxcc)
    h.lprtct = false
    return
end
_ppk("NBDENEFF") do P, r, k
    h = P.hv; h.lnedng = true
    r.present[1] && (h.hxsize = r.values[1] * (_pm(P) ? HA_TO_ACRE : 1f0))
    pw(P, "(/1X,A8,'   THE GROWTH OF EACH STAND IS " * (_pm(P) ? "PARTIALLY" : "PARTILY") * " ','DEPENDENT ON THE STAND DENSITY OF IT''S NEIGHBORS.'," *
          "/T13,'CALCULATIONS ASSUME ALL STANDS ARE HEXAGONS OF ',F6.1,' " * (_pm(P) ? "HECTARES" : "ACRES") * ".')", k, _pm(P) ? h.hxsize * ACRE_TO_HA : h.hxsize)
    h.lprtct && pw(P, "(T13,'THE \"EXACT\" OPTION HAS BEEN TURNED OFF.')")
    h.lprtct = false
    return
end
_ppk("MSPOLICY") do P, r, k
    ppe_hvin!(P, r, k)
end
_ppk("EXACT") do P, r, k
    h = P.hv; h.lprtct = true
    pw(P, "(/1X,A8,'   STANDS WILL BE SPLIT AS NECESSARY TO INSURE',' MULTISTAND POLICY TARGETS ARE \"EXACTLY\" REACHED.')", k)
    h.lhvmxc && pw(P, "(T13,'MAX CONTIGUOUS CLEAR CUT OPTION HAS BEEN TURNED','OFF.')")
    h.lnedng && pw(P, "(T13,'NEIGHBORING DENSITY EFFECTS HAVE BEEN TURNED','OFF.')")
    h.lhvmxc = h.lnedng = false
    return
end
_ppk("NOTEXACT") do P, r, k
    P.hv.lprtct = false
    pw(P, "(/1X,A8,'   STANDS WILL NOT BE SPLIT RESULTING IN ','MULTISTAND POLICY TARGETS NOT BEING \"EXACTLY\" REACHED.')", k)
end
_ppk("DEFCCUT") do P, r, k
    h = P.hv
    r.present[1] && (h.dctop = r.values[1] * (_pm(P) ? M_TO_FT : 1f0))
    r.present[2] && (h.dctpa = _pm(P) ? r.values[2] / HA_TO_ACRE : r.values[2])
    pw(P, "(/1X,A8,'   A STAND IS CONSIDERED CLEAR CUT WHEN ','THE TOP HEIGHT IS LESS THAN ',F6.1,' AND '/T13," *
          "'THE DENSTIY IS IS LESS THAN ',F6.1,' TREES PER " * (_pm(P) ? "HA" : "ACRE") * "')", k, _pm(P) ? h.dctop * FT_TO_M : h.dctop, _pm(P) ? h.dctpa * HA_TO_ACRE : h.dctpa)
end
_ppk("CMUNIT") do P, r, k
    P.hv.lhvunt = true
    pw(P, "(/1X,A8,'   STANDS WITH THE SAME MANAGEMENT ','IDENTIFICATIONS ARE SELECTED AS A UNIT.')", k)
end
_ppk("NOCMUNIT") do P, r, k
    P.hv.lhvunt = false
    pw(P, "(/1X,A8,'   STANDS ARE UNIQUE UNITS.')", k)
end

# ── files with the size, place, neighbours and road distance of the stands ────────────────────────────────────────
# The records are counted on IRECNT only when they come from the keyword file, and the closing -999 is not.
function _ppe_spfile!(read!, P::PpeRun, u::Int, ftm::String)
    n, irc = read!(_ppe_infile(P, u))
    pw(P, ftm, n)
    if u == P.kr.iread
        P.kr.record_count += n
        irc == 1 && throw(_PpeEnd())
    end
    return
end
_ppk("AREALOCS") do P, r, k
    u = r.present[1] ? _i1(r) : P.kr.iread; d = r.present[2] ? r.values[2] : 1f0; a = r.present[3] ? r.values[3] : 1f0
    pw(P, "(/1X,A8,'   READ THE SIZE AND LOCATION FILE FROM DATA SET',' REFERENCE NUMBER = ',I4/T13,'LOCATIONS ARE SCALED ','BY ',E13.6," *
          "'; AREA DATA BY ',E13.6)", k, u, d, a)
    P.lareas = false
    _ppe_spfile!(f -> splard!(P.sp, d, _pm(P) ? (a <= 0f0 ? HA_TO_ACRE : a * HA_TO_ACRE) : a, f)      # metric/ppbase/splard.f
                 , P, u, "(T13,I5,' STAND LOCATION RECORDS WERE READ.')")
    return
end
_ppk("NEIGHBOR") do P, r, k
    u = r.present[1] ? _i1(r) : P.kr.iread; x = r.present[2] ? r.values[2] : 1f0
    spnbit!(P.sp)
    pw(P, "(/1X,A8,'   READ THE NEIGHBOR DATA FILE FROM DATA SET ','REFERENCE NUMBER = ',I4/T13,'NEIGHBOR DATA SCALED BY ',E13.6)", k, u, x)
    _ppe_spfile!(f -> spnbrd!(P.sp, x, f), P, u, "(T13,I5,' RECORDS OF NEIGHBOR DATA READ.')")
    return
end
_ppk("RDACCESS") do P, r, k
    u = r.present[1] ? _i1(r) : P.kr.iread; d = r.present[2] ? r.values[2] : 1f0
    pw(P, "(/1X,A8,'   READ THE ROAD DISTANCE FILE FROM DATA SET',' REFERENCE NUMBER = ',I4/T13,'DISTANCES ARE SCALED ','BY ',E13.6)", k, u, d)
    _ppe_spfile!(f -> sprdrd!(P.sp, d, f, _ppe_ids(P)), P, u, "(T13,I5,' STAND LOCATION RECORDS WERE READ.')")
    return
end
_ppk("LDMGMTID") do P, r, k                                               # 7800
    u = r.present[1] ? _i1(r) : P.kr.iread
    pw(P, "(/1X,A8,'   READ STAND AND NEW MGMTID PAIRS FROM DATA SET',' REFERENCE NUMBER = ',I4)", k, u)
    next! = _ppe_infile(P, u); own = u == P.kr.iread
    ids = _ppe_ids(P); ord = _c26sort(ids); nread = 0; nchg = 0; lend = false
    while true
        l = next!()
        l === nothing && (lend = true; break)
        occursin("-999", first(l, 80)) && break
        nread += 1
        isempty(ids) && continue
        i = ppe_c26bsr(ids, ord, _wwpb_col(l, 1, 26))                       # RECORD(1:8) goes to a CHARACTER*26 argument, so the MGMTID is taken for a part of the stand's id
        i > 0 && (nchg += 1; P.st[i].mgmid = _wwpb_col(l, 10, 4))
    end
    if own
        P.kr.record_count += nread + (lend ? 0 : 1)
        lend && throw(_PpeEnd())
    end
    pw(P, "(T13,'RECORDS READ=',I5,'; MGMTIDS CHANGED=',I4)", nread, nchg)
    (isempty(ids) && nread > 0) && errgro!(P.ms, 16; irecnt = P.kr.record_count)
    return
end

# ── the run ───────────────────────────────────────────────────────────────────────────────────────────────
_ppk("PPSINIT") do P, r, k
    P.kr.heading_done = false; P.ms.control.error_code = 0
    pw(P, "(/1X,A8,'   REINITIALIZE PARALLEL PROCESSING EXTENSION.'//1X,132('-'))", k)
    ppinit!(P)
    return
end
_ppk("INTERACT") do P, r, k
    y = _i1(r)
    kode = gp_new!(P.gp, y, 100, Float32[])
    if kode > 0
        rpt_keydmp(P.ms, P.kr, r); pw(P, "(/' ERROR WHILE PROCESSING INTERACT KEYWORD.')")
        return
    end
    pw(P, "(/1X,A8,'   MASTER CYCLE SCHEDULED FOR ',I4,' WILL BE PROCESSED USING INTERSTAND'/T13,'CONTROL FOR SUBSEQUENT STANDS.')", k, y)
end
_ppk("PAUSE") do P, r, k
    if !r.present[1]
        pw(P, "(/1X,A8)", k)
        ppause!(P)
        throw(PpeStop())
    end
    i = _i1(r)
    0 < i < MAXCYC || return _ppe_bad(P, r)
    P.lpause[i] = true
    pw(P, "(/1X,A8,'   A PROCESSING PAUSE WILL OCCUR AT',' THE END OF MASTER CYCLE',I3)", k, i)
end
_ppk("RESTORE") do P, r, k
    pw(P, "(/1X,A8,'   RESTORE PARALLEL PROCESSING MEMORY.')", k)
    ppeget!(P)
    return
end
_ppk("WSBWALL") do P, r, k
    P.ltmpac = P.ltmpad = true
    pw(P, "(/1X,A8,'   MULTI-STAND WESTERN SPRUCE BUDWORM OPTIONS',' NOT AVAILABLE.')", k)
end
_ppk("TMPLINIT") do P, r, k
    mstrit!(P)
    pw(P, "(/1X,A8,'   TEMPLATE RESET TO DEFAULT (NO OPTIONS), ','OPTION TEMPLATING SUSPENDED.')", k)
end
_ppk("TEMPLATE") do P, r, k
    mstrit!(P); P.ltmpac = P.ltmpad = true
    pw(P, "(/1X,A8,'   OPTION TEMPLATING ACTIVATED.')", k)
end
_ppk("OPEN") do P, r, k
    kw_open!(P.ms, r, P.kr)
    P.ms.control.fatal && throw(PpeStop())
    return
end
_ppk("CLOSE") do P, r, k
    r.values[1] <= 0f0 && return _ppe_bad(P, r)
    u = _i1(r)
    pw(P, "(/1X,A8,'   DATA SET REFERENCE NUMBER = ',I5)", k, u)
    _ppe_flush_unit!(P, u)
    delete!(P.kr.units, u); delete!(P.kr.unit_pos, u); u == P.kr.iread || delete!(P.kr.streams, u)
    return
end
"A unit written by the run goes to the file OPEN bound to it."
function _ppe_flush_unit!(P::PpeRun, u::Int)
    (haskey(P.files, u) && haskey(P.kr.units, u)) && write(P.kr.units[u], take!(copy(P.files[u])))
    return
end
_ppk("ADDFILE") do P, r, k
    r.present[1] || return _ppe_bad(P, r)
    P.kr.icl1 = P.kr.iread
    switch_input!(P.kr, _i1(r))
    pw(P, "(/1X,A8,'   DATA SET REFERENCE NUMBER=',I3)", k, P.kr.iread)
end
_ppk("SYSTEM") do P, r, k
    l = rstrip(first(_ppe_read(P.kr), 80))
    pw(P, "(/,1X,A8,'   SYSTEM CALL:',A)", k, String(l))
    ppe_system(P, l)
    return
end
"CALL SYSTEM: a command of the keyword file, or a program of the external selection, run in the folder of the keyword file."
function ppe_system(P::PpeRun, cmd::AbstractString)
    for u in collect(keys(P.files)); _ppe_flush_unit!(P, u); end
    P.lsystem ? run(ignorestatus(Sys.iswindows() ? `cmd /c $cmd` : `sh -c $cmd`)) : pnote(P, "(' Note: SYSTEM calls are off: ',A)", String(cmd))
    return
end
_ppk("BMPPIN") do P, r, k
    if !wwpb_ppe_linked(P.variant)                                       # exbm.f; its FORMAT does not fit its list, so FVS stops with a run-time error
        pw(P, "(/1X,A8,'RECORD: ',I6,A8)", k, P.kr.record_count, "**NO BM "); errgro!(P.ms, 11)
        return
    end
    pw(P, "(/1X,A8,'   MULTI-STAND WESTWIDE PINE BEETLE OPTIONS:')", k)
    if P.wwpb === nothing                                                # BMINIT: the DEBUG cards of the stand read last; ICYC is 1 after INSTND
        tr = dbg(P.prev, "BMINIT", 1)
        tr && pw(P, "(' Begin BMINIT: Cycle = ',I5)", 1)                 # bminit.f:64
        P.wwpb = wwpb_ppe_init(P.variant)
        tr && pw(P, "(' End BMINIT: Cycle = ',I5)", 1)                   # bminit.f:288
    end
    P.wwpb.gp = P.gp
    io = WwpbPpinIO(w = (f, a...) -> pw(P, f, a...), dmp = r -> rpt_keydmp(P.ms, P.kr, r), unit = u -> unit_reader(P.kr, u), stem = basename(P.base),
                    err = (n, x) -> n == 1 ? xnokey!(P.ms, x, P.kr) : n == 2 ? _ppe_eof(P) : errgro!(P.ms, n; irecnt = P.kr.record_count))
    kw_bmppin!(P.wwpb, P.kr; stdids = _ppe_ids(P), io)
    return
end
