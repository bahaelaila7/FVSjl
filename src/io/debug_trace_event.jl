# =============================================================================
# io/debug_trace_event.jl — DEBUG text of SSTAGE and COVOLP, and of the event monitor and the option processor: ALGCMP, ALGEVL,
# EVLDX, EVTSTV, EVMON, OPNEW, OPEVAL (docs/testing/DEBUG_TRACE_BASE.md).
# =============================================================================

"COVOLP (covolp.f) over `idx`, with its two lines when its caller's DEBUG is on."
function dbg_covolp!(s, crarea, idx, cccoef::Float32)::Float32
    n = length(idx); rpt(s, "(' IN COVOLP, NTREES =',I4)", n)
    ssum = 0f0; for i in idx; ssum += crarea[i]; end
    cover = n == 0 ? 0f0 : Float32(covolp(cccoef, ssum))
    rpt(s, "(' SUM=',E14.7,'; COVER=',F8.1,'; CCCOEF=',F8.6)", ssum, cover, cccoef)
    return cover
end

"The SSTAGE of fvs.f:459 follows the last DISPLY, whose tables are written later here: its text waits for `dbg_sstage_out!`."
function dbg_sstage_last!(s)
    m = _mrep(s); o = m.out; m.out = IOBuffer()
    try dbg_sstage!(s, 1); dbg_saved(s)[:sstage_last] = String(take!(m.out)) finally m.out = o end
    return
end
dbg_sstage_out!(s) = (dbg_any(s) && (x = pop!(dbg_saved(s), :sstage_last, nothing); x === nothing || write(_mrep(s).out, x::String)); nothing)

"""
    dbg_sstage!(s, iba; after_cuts = false, ffe = false, thresh = STRCLASS's)

SSTAGE (iba 1 or 2, base/sstage.f:142-621) and its entry FMSSTAGE (`ffe`), by the statements of sstage.f in REAL.
"""
function dbg_sstage!(s, iba::Int; after_cuts::Bool = false, ffe::Bool = false, thresh = s.control.strclass_thresh)
    dbg(s, "SSTAGE") || return
    t = s.trees; gap, ssd, saw, ccmin, tpamin, pct = Float32.(thresh); cc = Float32(s.control.cc_coef)
    rpt(s, "(' IN SSTAGE, IBA, ICYCLE=',2I5)", iba, dbg_icyc(s))
    list = after_cuts ? _cuts_entry_order(t) : collect(1:t.n); n = length(list)
    prb = Float32[t.tpa[i] for i in list]; ht = Float32[t.height[i] for i in list]; dbh = Float32[t.dbh[i] for i in list]; icr = [Int(ffe ? fm_icr(s, i) : t.crown_pct[i]) for i in list]
    idx = Int[]; tprob = 0f0
    for i in 1:n
        tprob += prb[i]; prb[i] > 0.00001f0 && push!(idx, i)
        rpt(s, "(' IN SSTAGE. I, DBH, HT, TMPICR, TMPPRB= ',I4,F9.3,F9.3,I4,F9.5)", i, dbh[i], ht[i], icr[i], prb[i])
    end
    r = structure_class(s; thresh, after_cuts, ffe, trace = false)
    ffe && s.density.sdi_cycle == s.control.cycle && (tprob = s.density.tprobac)      # DENSE's TPROB, as in structure_class
    last() = ffe || rpt(s, "(' IN SSTAGE. ISTRCL & DBHDOM= ',I2,F9.1)", r.class, r.strdbh)
    nt = length(idx); nt == 0 && return last()
    wk6 = zeros(Float32, n)
    area(i) = (w = stored_crwdth(s, list[i]); w * w * prb[i] * 0.785398f0)
    if nt <= 1
        wk6[idx[1]] = area(idx[1])
    else
        rdpsrt!(nt, ht, idx, false)
        for ii in 1:nt
            i = idx[ii]; wk6[i] = area(i)
            rpt(s, "(' IN SSTAGE. I, II, DBH, HT, TMPICR, WK6= ',I4,I4,F9.3,F9.3,I4,F9.1)", i, ii, dbh[i], ht[i], icr[i], wk6[i])
        end
        d1 = d2 = -1f20; a1 = a2 = b1 = b2 = 0; il = 1; lg = idx[1]; sp = 0f0
        for ii in 2:nt
            sm = idx[ii]; x = ht[lg] * gap * 0.01f0; x < 10f0 && (x = 10f0)
            if prb[sm] + sp < 2f0
                sp += prb[sm]
            else
                if ht[sm] < ht[lg] - x
                    df = ht[lg] - ht[sm]
                    if df > d1
                        d2 = d1; d1 = df; b1 = a1; b2 = a2; a1 = il; a2 = ii
                    elseif df > d2
                        d2 = df; b1 = il; b2 = ii
                    end
                end
                lg = sm; il = ii; sp = 0f0
            end
            rpt(s, "(' II=',i4,' IILG=',I4,' LG=',i4,' SM=',I4,' HTL&S=',2F7.1,' SPB=',F7.4,' D11=',I4,' 2=',I4,' D21=',I4,' 2=',I4)",
                ii, il, lg, sm, ht[lg], ht[sm], sp, a1, a2, b1, b2)
        end
        a1 > b1 && b1 > 0 && ((a1, b1) = (b1, a1); (a2, b2) = (b2, a2))
        ns = 1; s1 = (1, nt); s2 = s3 = (0, 0)
        a1 > 0 && (ns = 2; s1 = (1, a1); s2 = (a2, nt)); b1 > 0 && (ns = 3; s2 = (s2[1], b1); s3 = (b2, nt))
        rpt(s, "(' ID1I1=',I4,' ID1I2=',I4,' ID2I1=',I4,' ID2I2=',I4,' DIFF1&2=',2E14.7/' NSTR=',I2,' IS1I1=',I4,' IS1I2=',I4,' IS2I1=',I4,' IS2I2=',I4,' IS3I1=',I4,' IS3I2=',I4)",
            a1, a2, b1, b2, d1, d2, ns, s1..., s2..., s3...)
        i2 = max(s1[2], s2[1] - 1); c = zeros(Float32, 3)
        c[1] = dbg_covolp!(s, wk6, view(idx, s1[1]:i2), cc); rpt(s, "(' I2=',I4,' CRS1=',F8.2)", i2, c[1])
        if ns >= 2
            i2 = max(s2[2], s3[1] - 1); c[2] = dbg_covolp!(s, wk6, view(idx, s2[1]:i2), cc); rpt(s, "(' I2=',I4,' CRS2=',F8.2)", i2, c[2])
        end
        ns >= 3 && (c[3] = dbg_covolp!(s, wk6, view(idx, s3[1]:s3[2]), cc); rpt(s, "(' I2=',I4,' CRS3=',F8.2)", i2, c[3]))
        ok = Int.(c .> ccmin); f = "(I2,' CRS1,2,3=',3F8.2,' IS1,2,3OK=',3I2,' NSTR=',I2)"
        rpt(s, f, 1, c..., ok..., ns); ns = sum(ok); rpt(s, f, 2, c..., ok..., ns)
        if !(ns == 0 && tprob < tpamin)
            kept = ffe && s.density.sdi_cycle == s.control.cycle; xsdi = 0f0
            (ns <= 1 && ssd <= Float32(r.strdbh) < saw) && (xsdi = kept ? s.density.sdiac : stand_sdi_reineke(s))
            fin = !ffe && !after_cuts && s.control.cycle >= s.control.ncycle_eff && s.density.btsdix > 0f0     # as in structure_class
            xb = kept ? s.density.atsdix : fin ? s.density.btsdix : sdical_xmax(s)
            rpt(s, "(' IN SSTAGE. TMPSSD,TMPSAW,TMPPCT,XSDI,XBAMAX= ',F9.1,F9.1,F9.1,F9.1,F9.1)", ssd, saw, pct, xsdi, xb)
            rpt(s, "(' IN SSTAGE. TMPTPA,TMPCCM,TMPGAP= ',F9.1,F9.1,F9.1)", tpamin, ccmin, gap)
        end
    end
    if r.nstr > 0                                                                             # SSTGHP has sorted INDEX within each stratum
        sp = [Int(t.species[i]) for i in list]; st = _ss_strata(s; thresh, after_cuts).strata
        for (lo, hi, _, _) in st; _ss_sstghp!(idx, lo, hi, ht, dbh, prb, icr, wk6, sp); end
    end
    dbg_covolp!(s, wk6, idx, cc)
    rpt(s, "(' IN SSTAGE. ISTRCL & DBHDOM= ',I2,F9.1)", r.class, r.strdbh)
    last()
    return
end

# ── ALGCMP ───────────────────────────────────────────────────────────────────
# algkey.f:77-250: the instruction of each token
const _ALGKEY = Dict{String,Int}(
    ">"=>6, "<"=>8, "!"=>1, "GT"=>6, "GE"=>7, "LT"=>8, "LE"=>9, "EQ"=>4, "NE"=>5, "OR"=>3, "NO"=>112, ">="=>7, "<="=>9, "=="=>4, "/="=>5, "!="=>5,
    "||"=>3, "&&"=>2, "AGE"=>102, "BBA"=>107, "ABA"=>205, "ACC"=>301, "PAI"=>303, "MAI"=>145, "DBA"=>307, "AND"=>2, "NOT"=>1, "YES"=>111, "EXP"=>23,
    "INT"=>27, "SIN"=>28, "COS"=>29, "TAN"=>30, "MOD"=>10100, "SMR"=>134, "CUT"=>136, "MIN"=>10900, "MAX"=>11000, "ABS"=>34, "ALL"=>112, "LAT"=>137,
    "IRR"=>435, "PNV"=>437, "SEV"=>439, "YEAR"=>101, "BTPA"=>103, "BCCF"=>108, "ATPA"=>201, "RTPA"=>209, "MORT"=>302, "DTPA"=>305, "DBA%"=>308,
    "DCCF"=>309, "ACCF"=>206, "RANN"=>900, "SQRT"=>22, "ALOG"=>24, "FRAC"=>26, "TIME"=>10300, "ELEV"=>129, "SITE"=>135, "BSDI"=>116, "ASDI"=>214,
    "FIRE"=>420, "LONG"=>138, "BGMD"=>159, "AGMD"=>238, "BBDFT"=>106, "BADBH"=>110, "ABDFT"=>204, "AADBH"=>208, "RBDFT"=>212, "DTPA%"=>306,
    "DCCF%"=>310, "TM%DF"=>402, "TM%GF"=>403, "CYCLE"=>113, "SLOPE"=>127, "AVACC"=>7006, "PARMS"=>10700, "BOUND"=>11100, "AVBBA"=>7005,
    "SNAGS"=>11800, "STATE"=>139, "INDEX"=>12000, "BRDEN"=>117, "ARDEN"=>215, "ASDI2"=>218, "BSDI2"=>150, "BTCUFT"=>104, "BMCUFT"=>105, "BTOPHT"=>109,
    "ATCUFT"=>202, "AMCUFT"=>203, "ATOPHT"=>207, "RTCUFT"=>210, "RMCUFT"=>211, "ALOG10"=>25, "ARCSIN"=>31, "ARCCOS"=>32, "ARCTAN"=>33,
    "DECADE"=>10200, "ASPECT"=>128, "SAMPWT"=>130, "AVBTPA"=>7001, "AVMORT"=>7007, "LININT"=>10800, "BCCFSP"=>11200, "ACCFSP"=>11300, "NORMAL"=>11600,
    "COUNTY"=>140, "FORTYP"=>141, "SIZCLS"=>142, "STKCLS"=>143, "BMAXHS"=>440, "AMAXHS"=>441, "BMINHS"=>442, "AMINHS"=>443, "BNUMSS"=>444,
    "ANUMSS"=>445, "AGECMP"=>146, "BRDEN2"=>118, "ARDEN2"=>217, "HTDIST"=>13100, "DWDVAL"=>13300, "ECCUFT"=>449, "ECBDFT"=>450, "ACORNS"=>13400,
    "ORG%CC"=>311, "ORGAHT"=>312, "BSCUFT"=>120, "ASCUFT"=>220, "RSCUFT"=>221, "TM%STND"=>401, "MPBTPAK"=>404, "BW%STND"=>405, "SUMSTAT"=>10400,
    "HABTYPE"=>126, "INVYEAR"=>131, "TOTALWT"=>7008, "AVBBDFT"=>7004, "DBHDIST"=>10500, "SPMCDBH"=>10600, "EVPHASE"=>133, "MPBPROB"=>406,
    "OLDTARG"=>7009, "BSDIMAX"=>115, "ASDIMAX"=>213, "BSCLASS"=>416, "ASCLASS"=>417, "BSTRDBH"=>418, "ASTRDBH"=>419, "MINSOIL"=>421, "BCANCOV"=>424,
    "ACANCOV"=>425, "POTFLEN"=>11900, "PCTCOST"=>436, "PROPSTK"=>144, "SALVVOL"=>12300, "POINTID"=>12400, "STRSTAT"=>12500, "TREEBIO"=>12900,
    "BHTWTBA"=>119, "AHTWTBA"=>219, "BABVBIO"=>151, "BMERBIO"=>152, "BSAWBIO"=>153, "BFOLBIO"=>154, "BABVCRB"=>155, "BMERCRB"=>156, "BSAWCRB"=>157,
    "BFOLCRB"=>158, "AABVBIO"=>222, "RABVBIO"=>223, "AMERBIO"=>224, "RMERBIO"=>225, "ASAWBIO"=>226, "RSAWBIO"=>227, "AABVCRB"=>228, "RABVCRB"=>229,
    "AMERCRB"=>230, "RMERCRB"=>231, "ASAWCRB"=>232, "RSAWCRB"=>233, "AFOLBIO"=>234, "RFOLBIO"=>235, "AFOLCRB"=>236, "RFOLCRB"=>237, "LOCCODE"=>160,
    "NUMTREES"=>114, "AVBTCUFT"=>7002, "AVBMCUFT"=>7003, "MSPERIOD"=>7010, "CENDYEAR"=>132, "MININDEX"=>11400, "MAXINDEX"=>11500, "FUELLOAD"=>11700,
    "FIREYEAR"=>423, "CROWNIDX"=>422, "CRBASEHT"=>426, "TORCHIDX"=>427, "CRBULKDN"=>428, "DISCCOST"=>430, "DISCREVN"=>431, "FORSTVAL"=>432,
    "HARVCOST"=>433, "HARVREVN"=>434, "RPRODVAL"=>438, "POTFMORT"=>12100, "FUELMODS"=>12200, "DISCRATE"=>446, "UNDISCST"=>447, "UNDISRVN"=>448,
    "BDBHWTBA"=>147, "ADBHWTBA"=>216, "POTFTYPE"=>12600, "POTSRATE"=>12700, "POTREINT"=>12800, "CARBSTAT"=>13000, "SILVAHFT"=>148, "FISHERIN"=>149,
    "HERBSHRB"=>13200, "CLSPVIAB"=>13500)

const _EV_KEYNAME = Dict(v => k for (k, v) in sort!(collect(_ALGKEY); rev = true))

# ALGKEY for a token, after EVMKV has made an unknown name a variable
function _dbg_token(s, tok::AbstractString)::Int
    k = get(_ALGKEY, tok, 0); k == 0 || return k
    s.control.ev_x.ppe !== nothing && haskey(_EV_PPE4, tok) && return 400 + Int(_EV_PPE4[tok])
    v = _ev_alpha_const(tok, s)
    if v !== nothing
        n = Int(v); return n > 0 ? -n : -n <= length(s.control.sp_group_names) && s.control.sp_group_names[-n] == tok ? -1000 + n : -2000 + n
    end
    return 500 + something(findfirst(==(String(tok)), s.control.compute_names), 0)
end

"""
    algcmp_code!(s, D, expr, lif, nodes...) -> the place of its first instruction (0: it did not compile)

ALGCMP (algcmp.f) with its instructions, constants and lines (`D` = the DEBUG its caller passes). The instructions go to IEVCOD (`EvCode`),
up to the error if there is one. With the report on they are also kept for ALGEVL's text under each of `nodes`, the compiled expression; the constants take their places in PARMS. Called after `ev_compile`, whose result
the engine uses.
"""
function algcmp_code!(s, D::Bool, expr::AbstractString, lif::Bool, nodes...; tab = nothing, names = s)
    o = _opcom(s); e = _ev_code!(s); out = Int[]
    c = collect(uppercase(expr)); n = length(c); st = Int[]; lstone = true; i = 1; top0 = e.itoprm; loc = tab === nothing ? e.icod : tab.icod
    maxcod = tab === nothing ? _OP_MAXCOD : 300; con0 = tab === nothing ? 0 : length(tab.con)
    put!() = tab !== nothing ? nothing : (for (j, x) in enumerate(out); loc + j - 1 <= _OP_MAXCOD && (e.cod[loc+j-1] = x); end)
    fail() = tab !== nothing ? (resize!(tab.con, con0); 0) : (e.itoprm = top0; o === nothing || (o.itoprm = top0); put!(); 0)
    function token!(tok, num::Bool)
        D && rpt(s, "(A20)", rpad(tok, 20))
        if num
            '.' in tok || (tok *= ".")
            v = tryparse(Float32, tok); v === nothing && return false
            if tab !== nothing                                           # PPE's tables (hvin.f): constants from the first place on, 8001…
                length(tab.con) >= 200 && return false
                nc = findfirst(==(v), tab.con); nc === nothing && (push!(tab.con, v); nc = length(tab.con))
                push!(st, 8000 + nc)
                D && rpt(s, "(' ILCONS=',I4,'; ITCONS=',I4,'; CONSTS(',I4,') = ',E15.7,'; CTOK= ',A20,'; ISTACK(',I4,')=',I7)", length(tab.con) + 1, -1, nc, v,
                         rpad(tok, 20), length(st), st[end])
                lstone = false; return true
            end
            o !== nothing && o.impl > e.itoprm && return false
            k = findfirst(j -> e.con[j] == v, _OP_MAXPRM:-1:e.itoprm+1)
            if k === nothing
                nc = e.itoprm; e.con[nc] = v; e.itoprm -= 1; o === nothing || (o.parms[nc] = v; o.itoprm = e.itoprm)
            else
                nc = _OP_MAXPRM - k + 1
            end
            push!(st, 1000 + nc)
            D && rpt(s, "(' ILCONS=',I4,'; ITCONS=',I4,'; CONSTS(',I4,') = ',E15.7,'; CTOK= ',A20,'; ISTACK(',I4,')=',I7)", o.impl, e.itoprm, nc, v,
                     rpad(tok, 20), length(st), st[end])
            lstone = false
        else
            k = _dbg_token(names, tok)                                       # 500: no number here
            k == 500 && !_ev_known(names, tok) && return false               # EVMKV: its table is full (algcmp.f:414, GOTO 470); SELECTED and the like are known
            push!(st, k); lstone = 1 <= k <= 9
        end
        return true
    end
    while i <= n
        length(st) >= _OP_MXPTDO && return fail()
        ch = c[i]
        if ch == '('; push!(st, -10001); lstone = true
        elseif ch == ')'; push!(st, -10002); lstone = false
        elseif ch == ','; push!(st, -10003); lstone = true
        elseif ch == '+'; lstone ? (lstone = false) : push!(st, 11)
        elseif ch == '-'; push!(st, lstone ? 16 : 12); lstone = false
        elseif ch == '/'; push!(st, 14); lstone = false
        elseif ch == '*'
            i < n && c[i+1] == '*' ? (push!(st, 15); i += 1) : push!(st, 13); lstone = false
        elseif ch == ' ' || ch == '\t'
        elseif ch in "<>=!&|"
            tok = string(ch)
            if i < n && c[i+1] in "=&|"
                tok *= c[i+1]; i += 1; i < n && c[i+1] in "<>=&|" && return fail()
            elseif i < n && ch == '!' && c[i+1] in "<>"
                return fail()
            end
            token!(tok, false) || return fail()
        else
            num = ch in "0123456789."; b = Char[]
            while i <= n
                cc = c[i]
                if num && cc == 'E'
                    push!(b, cc); i += 1; i > n && break; cc = c[i]
                    (cc == '+' || cc == '-') && (push!(b, cc); i += 1; length(b) >= 20 && return fail(); continue)
                end
                cc in _ALG_COPS && break
                push!(b, cc); i += 1; length(b) >= 20 && return fail()
            end
            token!(String(b), num) || return fail(); continue
        end
        i += 1
    end
    (isempty(st) || length(st) >= _OP_MXPTDO) && return fail()
    D && rpt(s, "(5(:' ISTACK(',I4,')=',I6))", Iterators.flatten(enumerate(st))...)
    tmp = Int[]; nc = 0
    emit!(x) = x > 10000 ? (push!(out, x ÷ 100 * 100 + nc + 1); nc = x % 100) : push!(out, x)
    pre(x) = x > 10000 ? (y = x + nc; nc = 0; y) : x
    pr(x) = x <= 16 ? _ALG_IPRMAP[x] : 9
    for y in st
        length(tmp) > 50 && return fail()
        if -10000 < y < 0 || 100 <= y < 10000
            push!(out, y)
        elseif isempty(tmp) || y == -10001
            y < -10001 && return fail(); push!(tmp, pre(y))
        elseif y < -10001
            j = 0
            for k in 1:length(tmp)
                j = length(tmp) - k + 1
                if tmp[j] == -10001
                    y == -10003 ? (nc += 1) : (j -= 1); nc > 98 && return fail(); break         # algcmp.f:516 GOTO 446
                end
                emit!(tmp[j])
            end
            nc > 98 && return fail()                                                     # algcmp.f:516
            resize!(tmp, j)
        else
            while true
                if tmp[end] == -10001 || pr(y) > pr(tmp[end]); push!(tmp, pre(y)); break; end
                same = pr(y) == pr(tmp[end]); emit!(tmp[end])
                (length(tmp) == 1 || same) && (tmp[end] = y; break); pop!(tmp)
            end
        end
    end
    length(tmp) > 50 && return fail()
    for j in length(tmp):-1:1; tmp[j] == -10001 && return fail(); emit!(tmp[j]); end
    (nc > 0 || loc + length(out) > maxcod) && return fail()
    push!(out, 0)
    lif && count(x -> 4 <= x <= 9, out) - 1 != count(x -> 2 <= x <= 3, out) && return fail()
    D && rpt(s, "(/,'LEAVING ALGCMP, IOPCOD(',I5,' TO',I5,') ='/((10I7)))", loc, loc + length(out) - 1, out...)
    loc + length(out) > maxcod && return fail()    # algcmp.f:730
    if tab !== nothing
        tab.icod = loc + length(out); foreach(x -> tab.codes[x] = (loc, out), nodes); return loc
    end
    put!(); e.icod = loc + length(out)
    o === nothing || (o.icod = e.icod; for x in nodes; o.codes[x] = (loc, out); end)
    return loc
end

# ── ALGEVL and EVLDX ─────────────────────────────────────────────────────────
mutable struct DbgAlg
    s::Any
    alg::Bool; ldx::Bool                                   # the DEBUG of ALGEVL's caller; EVLDX's own
    codes::Vector{Int}; loc::Int; pc::Int
end
_dbg_lreg(s) = (l = s.control.ev_x.lreg; while length(l) < 400; push!(l, false); end; l)     # LREG (COMMON /OPCOM/)

"The trace of one ALGEVL call for the expression `n`, or nothing; `alg` = the DEBUG argument."
function dbg_algevl_open!(s, n, alg::Bool)
    dbg_any(s) || return nothing
    o = _opcom(s); o === nothing && return nothing
    x = get(o.codes, n, nothing); x === nothing && return nothing
    alg && rpt(s, "(/' IN ALGEVL: MXL=',I5,'; MXX=',I5,'; MXCD=',I5,'; IYR1=',I5,'; IYRCUR=',I5)", 400, 400, 6000 - x[1] + 1,
               cycle_year_at(s.control, 0), current_cycle_year(s))
    return DbgAlg(s, alg, dbg(s, "EVLDX"), x[2], x[1], 0)
end
"The head of ALGEVL's loop: the registers and the next instruction."
function dbg_alg!(m)
    t = m.tr::DbgAlg; t.pc += 1; t.alg || return
    m.il > 0 && rpt(t.s, "(' LREG=',((T8,20L3)))", view(m.l, 1:m.il)...)
    if m.ix > 0
        rpt(t.s, "(' XREG=',((T8,5E14.6)))", view(m.x, 1:m.ix)...); rpt(t.s, "(' LREG=',((T8,20L3)))", view(m.xu, 1:m.ix)...)
    end
    rpt(t.s, "(' PROG COUNTER=',I6,'; INSTR= ',I5,'; ILSTK= ',I4,'; IXSTK=',I4)", t.pc, _dbg_instr(t), m.il, m.ix)
    return
end
_dbg_instr(t::DbgAlg) = t.pc <= length(t.codes) ? t.codes[t.pc] : 0
"EVLDX: entered with NXLDX = `nx`."
function dbg_ldx_in!(m, nx::Int)
    t = m.tr::DbgAlg; t.ldx || return
    k = _dbg_instr(t); rpt(t.s, "(/' IN EVLDX, INSTR=',I6,'; NXLDX=',I3)", k, nx)
    if 1000 < k < 9000
        rptl(t.s, "IN EVLDX, XLDREG(1)=PARMS(", k - 1000, ")", _opcom(t.s).parms[k-1000])
    elseif k < 1000
        rpt(t.s, "(' IN EVLDX, I, J=',2I4)", k % 100, k ÷ 100)
    end
    return
end
function dbg_ldx_out!(m, irc::Int, x::Float32)
    t = m.tr::DbgAlg
    t.ldx && rpt(t.s, "(' IN EVLDX: IRC= ',I2,' XLDREG=',E14.5)", irc, x)
    return
end
"Does ALGEVL hand this function to EVLDX (algevl.f:357-358)?"
_dbg_isldx(k::Int) = (i = k ÷ 100 - 100; i in (4, 5, 6, 12, 13, 17, 18, 19) || 21 <= i <= 35)
"EVLDX's dump of IOSUM (evldx.f:541), each row headed by the DO variable's last value."
function dbg_iosum!(s, icyc::Int, nargs::Int)
    (dbg_any(s) && dbg(s, "EVLDX")) || return
    n = _metric_variant(s.variant) ? 17 : 22; v = Int[]
    for i in 1:icyc+1; push!(v, i == 1 ? nargs : n + 1); append!(v, (_ev_iosum(s, icyc, i, j) for j in 1:n)); end
    rpt(s, "(' IN EVLDX: CURRENT IOSUM:'/((1X,I3,17I7)))", v...)
    return
end

# ── OPNEW, OPEVAL ────────────────────────────────────────────────────────────
function dbg_opnew!(s, o, idt, iactk, n, ipend, i, open::Bool)
    dbg(s, "OPNEW") || return
    if open
        rptl(s, "OPNEW: IPEND, IMPL, NPRMS=", ipend, o.impl, n); rptl(s, "OPNEW: IMGL, IEPT, ITOPRM=", o.imgl, o.iept, o.itoprm)
    else
        rpt(s, "(' IN OPNEW: IACTK=',I4,' NPRMS=',I3,' LOPEVN=',L2,' IDT=',I4,' IMPL=',I5,' IMGL=',I5,' I=',I5,' IPEND=',I5,' KODE=',I2)",
            iactk, n, o.lopevn, idt, o.impl, o.imgl, i, ipend, i == 0 ? 1 : 0)
    end
    return
end
"OPEVAL ahead of its ALGEVL for the PARMS arguments `args`."
function dbg_opeval_open!(s, args)
    dbg_any(s) || return nothing
    o = _opcom(s); o === nothing && return nothing
    D = dbg(s, "OPEVAL")
    k = something(findfirst(i -> o.iact[i, 2] < 0 && o.iact[i, 4] >= 0 && o.exprs[-o.iact[i, 2]] === args, 1:_OP_MAXACT), 0)
    D && rptl(s, "OPEVAL ICYC, IREFN, IRC=", dbg_icyc(s), k, get(dbg_saved(s), :opeval, 0))
    return dbg_algevl_open!(s, args, D)
end
"And after it, with the registers `m`."
function dbg_opeval_end!(s, m, irc::Int)
    dbg_saved(s)[:opeval] = irc; l = _dbg_lreg(s)
    dbg(s, "OPEVAL") || return
    x1 = isempty(m.x) ? 0f0 : m.x[1]; rpt(s, "(/' IN OPEVAL: IRC,XREG(1),LREG(1)=',I3,F9.2,L3)", irc, x1, l[1])
    np = unsafe_trunc(Int, x1); g(i) = i <= length(m.x) ? m.x[i] : 0f0
    0 < np < 50 && rpt(s, "(' XREG LREG...'/((1X,10(F9.2,L1))))", Iterators.flatten((g(i), l[i]) for i in 1:np+1)...)
    return
end

# ── EVTSTV ───────────────────────────────────────────────────────────────────
const _DBG_TSTV = Dict{Int,Vector{String}}(j => [something(findfirst(==(j * 100 + i), _ALGKEY), "") for i in 1:60] for j in 1:3)
"EVTSTV's first lines: `iuserv` 0 in EVMON, 1 after an event, a year in FMMAIN, -1 ahead of the first cycle; `phase` = IPHASE."
function dbg_evtstv_open!(s, iuserv::Int, phase::Int)
    iuserv <= 0 && phase == 1 && !dbg(s, "EVTSTV") && return dbg_rdcls2!(s, 0, 0f0, 999f0, 1, 0)                     # evtstv.f:294
    dbg(s, "EVTSTV") || return
    dn = _ev_dense(s; cycle0 = dbg_icyc(s) <= 1); m = dbg_saved(s)
    iuserv > 1 ? (dn = get(m, :evtstv_dense, merge(dn, (ba = s.plot.basal_area, rmsqd = s.plot.qmd)))) : (m[:evtstv_dense] = dn)                                             # FMMAIN: DENSE has not run since
    rpt(s, "(' IN EVTSTV,IUSERV=',I4,' ICYC=',I4,' GROSPC=',F5.3,' BA=',F7.3,' RMSQD=',F6.3)", iuserv, dbg_icyc(s), s.plot.gross_space, dn.ba, dn.rmsqd)
    if iuserv <= 0 && phase == 1
        yr = Int(current_cycle_year(s)); y1 = Int(s.control.cycle_year[1]); iage = stand_iage(s)
        rpt(s, "(' IN EVTSTV,IPHASE,ICYC=',2I4)", phase, dbg_icyc(s))
        rptl(s, " ICYC,IAGE,IY(ICYC),IY(1),TSTV102= ", dbg_icyc(s), iage, yr, y1, Float32(iage + yr - y1))
    end
    iuserv <= 0 && phase == 1 && dbg_rdcls2!(s, 0, 0f0, 999f0, 1, 0)
    return
end
_dbg_t(d, j::Int, n::Int) = Float32[get(d, _DBG_TSTV[j][i], 0f0) for i in 1:n]
function dbg_evtstv_g1!(s, yr::Int)
    dbg_any(s) || return
    on = dbg(s, "EVTSTV")                                                                            # AGELST and the like live on in cycles without DEBUG
    c = s.control; d = c.ev_tstv; ic = dbg_icyc(s); y1 = Int(c.cycle_year[1]); iage = stand_iage(s); sv = dbg_saved(s)
    t = _dbg_t(d, 1, 50); t[19] = t[45] = t[47] = t[36] = 0f0
    ic < 1 && (t[13] = t[15] = t[16] = t[50] = 0f0)
    on && rpt(s, "(' TSTV1='/10(I3,E11.3))", Iterators.flatten(enumerate(t))...)
    ic < 1 && return
    ios(j, i) = _ev_iosum(s, ic, i, j); age = d["AGE"]; mai = get(d, "MAI", 0f0)
    if ic == 1                                                                                       # evtstv.f:360-381
        bare = d["BTPA"] == 0f0
        sv[:agelst] = age; sv[:totrem] = 0f0; sv[:newstd] = age <= 0f0 && bare ? 1 : 0; sv[:maiflg] = age <= 0f0 && !bare ? 1 : 0
        return
    end
    last = get(sv, :agelst, 0f0)::Float32; tot = get(sv, :totrem, 0f0)::Float32; new = get(sv, :newstd, 0)::Int; flg = get(sv, :maiflg, 0)::Int
    zero_ = age - Float32(yr - Int(cycle_year_at(c, ic - 2))); age < last && (tot = 0f0)
    on && rptl(s, " AGE,AGELST,TOTREM= ", age, last, tot)
    on && rptl(s, " ICYC,IAGE,MAIFLG,NEWSTD,VARACD= ", ic, iage, flg, new, c.variant_code)
    if zero_ == 0f0 || (flg == 1 && new != 1)
        new == 0 && (flg = 1)
    else
        cv = Float32(ios(5, ic)); age > last && (tot = Float32(ios(9, ic - 1)) + tot)
        on && rptl(s, " CURVOL,TOTREM,AGE,BCYMAI= ", cv, tot, age, mai)
    end
    t2 = get(sv, :tstv2, zeros(Float32, 14))::Vector{Float32}
    on && rptl(s, " TSTV205,TSTV206,TSTV214,TSTV209= ", t2[5], t2[6], t2[14], t2[9])
    t2[5] == 0f0 && t2[6] == 0f0 && t2[14] == 0f0 && t2[9] > 0f0 && (new = 1; tot = 0f0)
    zero_ == 0f0 && d["BTPA"] == 0f0 && (new = 1)
    sv[:agelst] = age; sv[:totrem] = tot; sv[:newstd] = new; sv[:maiflg] = flg
    on && rpt(s, "(' TSTV3(1/12)=',12E10.3)", _dbg_t(d, 3, 12)...)
    return
end
function dbg_evtstv_g2!(s)
    dbg_any(s) || return
    t = _dbg_t(s.control.ev_tstv, 2, 14); dbg_saved(s)[:tstv2] = t
    dbg(s, "EVTSTV") && rpt(s, "(' TSTV2=',10E11.3)", t...)
    dbg_rdcls2!(s, 0, 0f0, 999f0, 1, 0)                                                              # evtstv.f:562
    return
end
"LEVUSE is true from grinit.f on: EVTSTV runs in stands without the event monitor too."
_dbg_evtstv_on(s) = dbg_any(s) && any(x -> dbg(s, x), ("EVTSTV", "FISHER", "RDCLS2", "RDSLTR"))
"EVTSTV(-1) (fvs.f:369), ahead of the first cycle; the state is afterwards as it was."
function dbg_evtstv_first!(s)
    _dbg_evtstv_on(s) || return
    c = s.control; ex = c.ev_x; p = s.plot; y = Int(c.cycle_year[1])
    keep = (c.ev_tstv, c.ev_tstv_cycle, c.ev_sumf, ex.rows, ex.cur, ex.ifmyr1, ex.salv, ex.cutrecs, ex.wk2cut, ex.bccfsp, ex.cut, ex.dist, ex.sstv, p.computed_age)
    c.ev_tstv = Dict{String,Float32}(); c.ev_sumf = copy(c.ev_sumf); ex.rows = copy(ex.rows); ex.cutrecs = copy(ex.cutrecs)
    ex.dist = copy(ex.dist); ex.sstv = copy(ex.sstv)
    fs = s.fire; snags = fs === nothing ? nothing : fs.snags; fs === nothing || (fs.snags = SnagList())      # NSNAG is 0 until GRINCR's FMSDIT (fmsdit.f:135)
    try
        dbg_evtstv_open!(s, -1, 1); _ev_load_g1!(s, 1, y); c.ev_tstv["SILVAHFT"] = 0f0      # ISILFT is 0 before GRINCR's SILFTY (grincr.f:232)
        dbg_evtstv_g1!(s, y)
    finally
        (c.ev_tstv, c.ev_tstv_cycle, c.ev_sumf, ex.rows, ex.cur, ex.ifmyr1, ex.salv, ex.cutrecs, ex.wk2cut, ex.bccfsp, ex.cut, ex.dist, ex.sstv, p.computed_age) = keep
        fs === nothing || (fs.snags = snags)
    end
    return
end

"A COMPUTE variable after its ALGEVL (evtstv.f:633)."
function dbg_evtstv_var!(s, nm::AbstractString, ast, v::Float32, irc::Int)
    o = _opcom(s); o === nothing && return
    old = get!(() -> Dict{String,Float32}(), dbg_saved(s), :tstv5)::Dict{String,Float32}; irc == 0 && (old[nm] = v)
    rpt(s, "(' IN EVTSTV: ITS5=',I4,' LOCOD=',I4,' LTSTV5=',L2,' TSTV5=',E15.7,' CTSTV5(ITS5)= ',A,' IRC=',I2)",
        something(findfirst(==(nm), s.control.compute_names), 0), get(o.codes, ast, (0, Int[]))[1], irc == 0, get(old, nm, 0f0), rpad(nm, 8), irc)
    return
end

# ── EVMON ────────────────────────────────────────────────────────────────────
"EVMON as entered (evmon.f:64): in every cycle, twice."
function dbg_evmon_open!(s, phase::Int)
    dbg_any(s) || return
    o = _opcom(s); o === nothing && return
    dbg(s, "EVMON") && rpt(s, "(/' IN EVMON, IEVT=',I5,'; IPHASE=',I3,'; ICYC=',I3)", o.ievt, phase, dbg_icyc(s))
    return
end
"An event tested (evmon.f:102): its number and what ALGEVL returned."
function dbg_evmon_event!(s, cond, irc::Int, fired::Vector{NTuple{4,Int}}, nsched::Int)
    dbg_any(s) || return
    o = _opcom(s); (o === nothing || !dbg(s, "EVMON")) && return
    loc = get(o.codes, cond.cond, (0, Int[]))[1]; ien = something(findfirst(x -> x === cond, get(_mrep(s).e, :events, s.control.conditionals)), findfirst(==(loc), o.ifloc), 0); l = _dbg_lreg(s)[1]
    rpt(s, "(' IN EVMON: IEN=',I3,' IEVNTS(IEN,1)=',I5,' LREG(1),IRC=',L2,I4)", ien, loc, l, irc)
    (l && irc == 0) || return
    link = _op_event_group(o, ien); push!(fired, (ien, link, count(x -> x[1] == ien, o.ievact), nsched))
    rpt(s, "(' IN EVMON: NOCCRD,IEN,IALNK,NGRPS=',4I5)", length(fired), ien, link, fired[end][3])
    return
end
# The activity groups MAELNK(1,.) of `mae` as rows of IEVACT.
_dbg_groups(s, mae) = (o = _mrep(s).op::OpCom; [_op_event_group(o, g[1]) + g[2] - 1 for g in mae])
_dbg_agl(s, g::Tuple{Int,Int}) = (l = _ppe_leg(s, g).label; l === nothing ? "" : join(l, ", "))
"The groups of the events that have more than one (ALSOTRY), evmon.f:131-187 with LBTRIM and OPSAME; `mae` = (event, group)."
function dbg_evmon_mae!(s, n::Int, mae::Vector{Tuple{Int,Int}})
    c = s.control
    rpt(s, "(/' IN EVMON: NOCCRD,MAE= ',2I5)", n, length(mae))
    isempty(mae) && return
    list(j) = Iterators.flatten((i, j[i], mae[i][1]) for i in eachindex(mae))
    rpt(s, "(' IN EVMON(50): MAELNK(1&2,',I3,')= ',2I5)", list(_dbg_groups(s, mae))...)
    c.lbsets || return
    set = join(something(c.stand_labels, String[]), ", "); j = _dbg_groups(s, mae)
    rpt(s, "(' IN EVMON, BEFORE LBTRIM, LENSLS=',I4,' SLSET= '/T12,A/((T12,'MAELNK(1:2,',I2,')= ',2I5,' AGLSET='/,T12,A)))",
        length(set), set, Iterators.flatten((i, j[i], mae[i][1], _dbg_agl(s, mae[i])) for i in eachindex(mae))...)
    _ppe_lbtrim!(s, mae); isempty(mae) && return
    rpt(s, "(' IN EVMON(70): MAELNK(1:2,',I2,')= ',2I5)", list(_dbg_groups(s, mae))...)
    return
end
"One event of the list (evmon.f:246-300): its group `link` (negative: taken by the trial run of PPE), `ng` groups, `k` activities scheduled."
function dbg_evmon_sched!(s, i::Int, ien::Int, link::Int, ng::Int, k::Int, label; skip::Bool = false)
    c = s.control; o = _mrep(s).op::OpCom
    rpt(s, "(' IN EVMON: IEVLST(1:3,',I3,')= ',3I4)", i, ien, link, ng)
    skip && return
    if link > 0 && c.lbsets
        sl = something(c.stand_labels, get(_mrep(s).e, :slset, nothing), String[]); set = join(sl, ", ")
        label = label === nothing || isempty(label) ? sl : label                          # LBDSET gave it the stand's labels (lbdset.f:86-92)
        rpt(s, "(/' IN EVMON: LENSLS=',I5,' SLSET= ',A)", length(set), set)
        if !isempty(label)
            rpt(s, "(' IN EVMON: IALNK=',I3,' AGLSET=',A)", link, join(label, ", "))
            any(in(sl), label) || return
        end
    end
    a = o.ievact[abs(link)]
    rpt(s, "(/' IN EVMON: ICYC=',I3,' IY(ICYC)=',I5,' IALNK=',I5,' IEVACT(IALNK,4:5)=',2I5,' ISCHDS=',I4,' KODE=',I3)",
        dbg_icyc(s), current_cycle_year(s), abs(link), a[3], a[4], k, k > 0 ? 0 : 1)
    return
end
"""
After all events of one pass (evmon.f:129-319) of a run without PPE. `mae` keeps the groups of earlier passes, as MAELNK does. OPSAME adds the
labels of a group it drops to the one it keeps; here only for the text.
"""
function dbg_evmon_pass!(s, fired::Vector{NTuple{4,Int}}, mae::Vector{Tuple{Int,Int}})
    dbg_any(s) || return
    o = _opcom(s); (o === nothing || !dbg(s, "EVMON")) && return
    n = length(fired); rpt(s, "(/' IN EVMON: NOCCRD=',I5)", n); n == 0 && return
    ns = 0
    legs = [l for cd in s.control.conditionals for l in cd.legs]; old = [l.label for l in legs]
    for (ien, _, ng, _) in fired; ng > 1 && append!(mae, [(ien, g) for g in 1:ng]); end
    dbg_evmon_mae!(s, n, mae); _ppe_opsame!(s, mae, true)
    for (i, (ien, link, ng, k)) in enumerate(fired)
        dbg_evmon_sched!(s, i, ien, link, ng, k, _ppe_leg(s, (ien, 1)).label); ns += k
    end
    for (l, x) in zip(legs, old); l.label = x; end
    rpt(s, "(/' IN EVMON: NSCHDS=',I5)", ns); empty!(fired)
    return
end

"The COMPRESS request of this cycle (comcup.f:75-102)."
function dbg_comcup!(s)
    n = op_find!(s, 250); n == 0 && return
    p = op_get(s, n)[3]; g(i) = i <= length(p) ? p[i] : 0f0; k = unsafe_trunc(Int, g(1))
    rpt(s, "(/' IN COMCUP: ITARG,PN1,LCMPRS: ',I5,F8.3,L3)", k, g(2) / 100f0, k < s.trees.n)
    return
end
