# =============================================================================
# The budworm population model of GENDEFOL (BUDLITE): bweob.f, bwewea.f, bweraws.f, bwelit.f, bwedie.f, and its files
# (BWOUTPUT: bwep1.f, bwep3.f, bwep4.f). FVS as built today cannot run it (unset values, docs/FVS_SOURCE_BUGS.md, "Insect
# models"); this follows the code with the repairs of docs/patches/insects_wsbwe.patch. Included by engine/wsbwe.jl.
# =============================================================================

const WSBWE_OBTABL = reshape(Float32[32.6, 8.1, 29.8, 43.7, 12.6, 8.1, 11.0, 16.5, 27.3, 6.5, 21.0, 34.0, 14.0, 1.0, 13.0, 15.0,
                                     35.0, 0.0, 0.0, 0.0, 23.0, 8.9, 6.0, 33.0], (8, 3))
const WSBWE_TRESP = (" WF", " DF", " GF", "SAF", " ES", " WL", "all")

_bwe_npl(s) = rpad(first(strip(s.plot.stand_id), 26), 26)

"BWERAN on the seed `x` (BWERPT … BWERGT): (the next seed, the uniform number)."
@inline _bwe_ran(x::Float64) = (s1 = rem(16807.0 * x, 2147483647.0); (s1, Float32(s1 / 2147483648.0)))

"BWENOR (bwewea.f): a normal deviate from the weather seed, two at a time."
function _bwe_nor!(c::BweCom, ave::Float32, sd::Float32)
    if !c.iset
        local v1, v2, rsq
        while true
            (c.wsd, x) = _bwe_ran(c.wsd); v1 = 2f0 * x - 1f0
            (c.wsd, x) = _bwe_ran(c.wsd); v2 = 2f0 * x - 1f0
            rsq = v1 * v1 + v2 * v2
            (rsq >= 1f0 || rsq == 0f0) || break
        end
        fac = sqrt(-2f0 * wsbwe_log(rsq) / rsq)
        c.gset = v1 * fac; c.iset = true
        return ave + ((v2 * fac) * sd)
    end
    c.iset = false
    return ave + (c.gset * sd)
end

"BWEMUL (bwewea.f), AMIN = 0.8."
function _bwe_mul(ave::Float32, sd::Float32, pick::Float32)
    top = sd * 2f0; dif = min(abs(ave - pick), top)
    m = 1f0 - ((1f0 - 0.8f0) * (top > 0f0 ? dif / top : 0f0))
    return m < 0f0 || m > 1f0 ? 1f0 : m
end

"Field `Fw.d` of a record, blanks ignored: (value, is it a number)."
function _bwe_f(l::AbstractString, a::Int, b::Int, d::Int)
    t = replace(a > lastindex(l) ? "" : l[a:min(b, lastindex(l))], ' ' => "")
    isempty(t) && return (0f0, true)
    v = tryparse(Float32, occursin('.', t) ? t : t * "e-$d")
    return v === nothing ? (0f0, false) : (v, true)
end
_bwe_i(l, a, b) = (v = tryparse(Int, replace(a > lastindex(l) ? "" : l[a:min(b, lastindex(l))], ' ' => "")); v === nothing ? 0 : v)

"The special events of table 4 (IEVENT); the 251st closes the table (BWOUTPUT 4)."
function _bwe_event!(w::WsbweState, yr::Int, sp::Int, cell::Int, code::Int; wy::Bool = true)
    c = w.com; c.nevent += 1
    if c.nevent > 250
        ffmt(c.p[4], "('********   ERROR - WSBW: MORE THAN 250 ENTRIES!')"); w.kw.lp[4] = false
        return false
    end
    push!(c.events, (yr, sp, cell, code, wy && w.iwsrc == 3 && c.iwyr > 0 ? _ifix(c.bwprms[11, c.iwyr]) : 0))
    return true
end
_bwe_p6gap!(s, w, y) = w.kw.lp[6] &&
    ffmt(w.com.p[6], "(A26,', ',I5,',',7X,'0,',7X,'0,',3(5X,'   ,'),1X,I5,',',6(7X,'0,'))", _bwe_npl(s), y, y)

"BWEOB (bweob.f): the years of the next outbreak."
function wsbwe_bweob!(s::StandState, w::WsbweState)
    c = w.com; loc = clamp(Int(w.iobloc), 1, 3); tab(i) = WSBWE_OBTABL[i, loc]
    db = dbg(s, "BWEOB")
    db && rptl(s, "ENTER BWEOB: NPLT=", rpad(first(s.plot.stand_id, 8), 8), " ICYC=", dbg_icyc(s), " IOBOPT=", w.iobopt, " NOBDON,NOBSCH=", w.nobdon,
               length(w.obsched))
    if w.iobopt == 3
        if w.nobdon < length(w.obsched)
            w.nobdon += Int32(1); (w.iyrst, w.iyrend) = w.obsched[w.nobdon]
        else
            w.iyrst = w.iyrend = w.iyrecv = Int32(0)
        end
        db && rptl(s, "IN BWEOB: IYRST,IYREND,IYRECV=", w.iyrst, w.iyrend, w.iyrecv)
    else
        (c.wobs, x) = _bwe_ran(c.wobs)
        rng = tab(4) - tab(3); db && rptl(s, "IN BWEOB: OBRANG=", rng)
        obint = rng < 1f0 ? (tab(1) < 1f0 ? 27.3f0 : tab(1)) : tab(3) + (rng * x)
        w.iyrst = Int32(w.iyrobl + _ifix(obint))
        db && rptl(s, "IN BWEOB: IYRST,IYROBL,OBINT=", w.iyrst, w.iyrobl, obint)
        w.iobopt == 1 && (w.iyrend = Int32(-1)); w.iobopt == 4 && (w.iyrend = Int32(-2))
        (c.wobs, x) = _bwe_ran(c.wobs)
        if w.iobopt == 2
            rng = tab(8) - tab(7)
            w.iyrend = Int32(w.iyrst + _ifix(rng < 1f0 ? tab(5) : tab(7) + (rng * x)) - 1)
            db && rptl(s, "IN BWEOB: OBRANG=", rng, " OBDUR,IYREND=", rng < 1f0 ? tab(5) : tab(7) + (rng * x), w.iyrend)
        end
    end
    w.iyrobl = w.iyrst
    w.iyrecv = w.iobopt == 1 ? Int32(-1) : w.iobopt == 4 ? Int32(-2) : w.iyrend + w.iyrsrc
    db && rptl(s, "IN BWEOB: IYROBL,IYRSRC,IYRECV=", w.iyrobl, w.iyrsrc, w.iyrecv, " NEVENT=", c.nevent + 1)
    if w.iyrst > 0 && _bwe_event!(w, Int(w.iyrst), 7, 0, 1)                       # repaired: no event for "no more outbreaks"
        c.nevent > 2 && _bwe_p6gap!(s, w, Int(w.iyrst) - 1)
    end
    w.lfirst = true; c.numapp = 0; fill!(w.defyrs, 0f0); w.lowyrs = Int32(0); w.iobdur = Int32(0)
    db && rptl(s, "EXIT BWEOB: ICYC=", dbg_icyc(s))
    return
end

"The end of the WSBW block (bwein.f, option 2): the weather file, the first outbreak, the head of table 4."
function wsbwe_start!(s::StandState, w::WsbweState, gendefol::Bool)
    w.ldefol && return
    c = w.com
    if gendefol
        if w.iwsrc == 1 || w.iwsrc == 2
            f = w.iwsrc == 2 ? w.wfname : c.wfile1
            isfile(f) || error("WSBW: the weather file \"$f\" of GENDEFOL cannot be read (FVS stops here too: bwein.f:324)")
            c.lines = readlines(f); c.pos = w.iwsrc == 1 ? (w.kw.iwyr_station - 1) * 11 + 1 : 1
            length(c.lines) >= c.pos + 10 || error("WSBW: the weather file \"$f\" ends before the 10 records of weather parameters (bwein.f:324)")
            for i in 1:10, j in 1:4; c.bweath[i, j] = _bwe_f(c.lines[c.pos+i], 8j - 7, 8j, 3)[1]; end
            c.pos += 10
        else
            _bwe_raws!(s, w)
            i = c.jowe - 40                                         # BWERAWS opens and closes the unit of table `i`: the table goes on in fort.4i
            1 <= i <= 7 && !isempty(c.pname[i]) && (push!(c.closed, (c.pname[i], String(take!(c.p[i])))); c.pname[i] = "fort.$(c.jowe)")
        end
    end
    wsbwe_bweob!(s, w); w.krecvr = Int32(0)
    w.kw.lp[4] && gendefol && _bwe_p4head!(s, w)
    return
end

"BWERAWS (bweraws.f): the weather parameters of every complete year of a file of daily RAWS weather."
function _bwe_raws!(s::StandState, w::WsbweState)
    c = w.com; f = w.wfname; c.iyrcnt = 0; range = c.iyrng[1] != 0 && c.iyrng[2] != 0
    out(fmt, l...) = _xon(s) && rpt(s, fmt, l...)
    L = isfile(f) ? readlines(f) : (out("(/T12,'**********   OPEN FAILED   **********')"); error("WSBW: the weather file \"$f\" cannot be read"))
    id = length(L) >= 4 ? rpad(L[4], 57)[54:57] : "    "
    year(y) = y <= 29 ? 2000 + y : 1900 + y
    tc(f) = (5f0 / 9f0) * (f - 32f0)
    wx = zeros(Float32, 3, 365); n = 5; match = true
    while c.iyrcnt < 50
        n += 1; n > length(L) && break
        l = L[n]
        uppercase(rpad(l, 6)[3:6]) == id || (match = false; break)      # 'Weather data header record WRCC ID does not match data.'
        (_bwe_i(l, 9, 10) == 1 && _bwe_i(l, 11, 12) == 1) || continue
        range && !(c.iyrng[1] <= year(_bwe_i(l, 7, 8)) <= c.iyrng[2]) && continue
        n + 364 <= length(L) || break                                   # an incomplete year at the end of the file
        ddf = 0f0; ddl = 0f0; d2 = d4 = d7 = d8 = df = 0; c.treedd = 0f0
        for j in 1:365
            l = L[n+j-1]
            wx[1, j] = tc(_bwe_f(l, 39, 41, 0)[1]); wx[2, j] = tc(_bwe_f(l, 42, 44, 0)[1]); wx[3, j] = _bwe_f(l, 54, 57, 0)[1] / 100f0
            dd = ((wx[1, j] + wx[2, j]) / 2f0) - 5.5f0
            if dd > 0f0
                ddl = ddl + dd; d4 == 0 && (c.treedd = c.treedd + dd)
                ddl >= 100f0 && d2 == 0 && (d2 = j); ddl >= 305f0 && d4 == 0 && (d4 = j)
                ddl >= 578f0 && d7 == 0 && (d7 = j); ddl >= 764f0 && d8 == 0 && (d8 = j)
            end
            if j >= 79 && df == 0
                dd = ((wx[1, j] + wx[2, j]) / 2f0) - 4.4f0
                dd > 0f0 && (ddf = ddf + dd); ddf >= 220f0 && (df = j)
            end
        end
        n += 364
        (d2, d4, d7, d8, df) = map(d -> d == 0 ? 365 : d, (d2, d4, d7, d8, df))          # repaired: a stage not reached this year
        ppt(a, b) = (t = 0f0; for i in max(1, a):min(365, b); t = t + wx[3, i]; end; t)
        fall = 0f0
        for i in d8+4:365
            dd = ((wx[1, i] + wx[2, i]) / 2f0) - 23.9f0; dd > 0f0 && (fall = fall + dd)
        end
        c.iyrcnt += 1; y = year(_bwe_i(l, 7, 8))
        out("(/,6X,'WYR=',I4,' DAYL2=',I3,' DAYL4=',I3, ' DAYL7=',I3,' DAYL8=',I3, ' DAYF=',I3,' DDAYSF=',F6.1,' DDAYSL=',F6.1)", y, d2, d4, d7, d8, df, ddf, ddl)
        c.bwprms[:, c.iyrcnt] .= (d4 - d2, d7 - d4, d8 - d7, fall, df - d2, c.treedd, ppt(d2, d4), ppt(d4, d7), ppt(d7, d8), ppt(d2 - 5, d2 + 5), y)
    end
    if c.iyrcnt > 0 && match
        out("(A)", " " * "       PRDL24  PRDL46   PRDL7  DDFALL  PRDE2B  TREEDD  PPTL24  PPTL46   PPTL7  PPTL2E     WYR")
        for i in 1:c.iyrcnt; out("(/,5X,11(2X,F6.1))", c.bwprms[:, i]...); end
    end
    c.iwyr = 0
    return
end

"BWEWEA (bwewea.f): the weather of year `yr` from a station's statistics (IWSRC = 1) or a user's file (2)."
function _bwe_wea!(s::StandState, w::WsbweState, yr::Int)
    c = w.com; B = c.bweath; nor(i) = _bwe_nor!(c, B[i, 1], B[i, 2])
    fill!(c.iout6a, "   ")
    db = dbg(s, "BWEWEA")
    if db
        rptl(s, "ENTER BWEWEA: ICYC = ", dbg_icyc(s)); rptl(s, "IN BWEWEA: BWEATH=", vec(B)...)
        rptl(s, "IN BWEWEA: IWOPT, IWSRC, WSEED=", Int(w.iwopt), Int(w.iwsrc), c.wsd)
    end
    _bwe_wea_year!(s, w, yr, db)
    db && rptl(s, "EXIT BWEWEA: NEVENT=", c.nevent)
    return
end
function _bwe_wea_year!(s::StandState, w::WsbweState, yr::Int, db::Bool)
    c = w.com; B = c.bweath; nor(i) = _bwe_nor!(c, B[i, 1], B[i, 2])
    if !(w.iwopt == 1 || w.iwsrc == 2)
        c.treedd = B[6, 1]; c.dflush = B[5, 1]; c.days .= (B[1, 1], B[2, 1], B[3, 1])
        fill!(c.wrain, 1f0); c.wraind = 1f0; c.whotf = 1f0
        return
    end
    # the records of a user's file: the year records follow the name and the 10 statistics; at the end back to the first (repaired)
    record() = (c.pos >= length(c.lines) && (c.pos = min(11, length(c.lines))); c.pos < length(c.lines) || return nothing; c.pos += 1; c.lines[c.pos])
    if yr > c.iwyr + 1 && c.iwyr < 3000
        while true                                                      # the years since the last call
            c.iwyr += 1
            db && rptl(s, "IN BWEWEA: IYRCUR, IWYR=", yr, Int(c.iwyr))
            if w.iwsrc != 2
                c.treedd = nor(6); nor(4); nor(10); c.dflush = nor(5); c.days[1] = nor(1); c.days[2] = nor(2); c.days[3] = nor(3)
                nor(7); nor(8); nor(9)
            else
                record()
            end
            if c.iwyr >= cycle_year_at(s.control, 0)                    # repaired: not the years before the simulation
                _bwe_p3!(w, c.iwyr); c.ibudyr = min(c.ibudyr + 1, 100)
            end
            db && rptl(s, "IN BWEWEA: IBUDYR=", Int(c.ibudyr))
            c.iwyr < yr - 1 || break
        end
    end
    c.iwyr += 1
    if w.iwsrc == 2
        l = record()
        if l !== nothing
            for k in 1:6
                (v, ok) = _bwe_f(l, 7k - 1, 7k + 5, 1); ok || break
                k <= 3 ? (c.days[k] = v) : k == 5 ? (c.dflush = v) : k == 6 && (c.treedd = v)
            end
        end
        c.whotf = 1f0; c.wraind = 1f0; fill!(c.wrain, 1f0)              # WHOTM, RAINM … and their deviations are never set: BWEMUL gives 1
        return
    end
    low(m) = m - 0.8f0 <= 0.02f0
    mul(i) = (p = nor(i); p > B[i, 1] ? _bwe_mul(B[i, 1], B[i, 2], p) : 1f0)
    c.treedd = nor(6)
    c.whotf = mul(4)
    w.kw.lp[4] && low(c.whotf) && _bwe_event!(w, yr, 7, 0, 8; wy = false)
    low(c.whotf) && (c.iout6a[3] = " 95")
    c.wraind = mul(10)
    w.kw.lp[4] && low(c.wraind) && _bwe_event!(w, yr, 7, 0, 4; wy = false)
    low(c.wraind) && (c.iout6a[3] = " 95")
    c.dflush = nor(5); c.days[1] = nor(1); c.days[2] = nor(2); c.days[3] = nor(3)
    for i in 1:3
        c.wrain[i] = mul(i + 6)
        w.kw.lp[4] && low(c.wrain[i]) && _bwe_event!(w, yr, 7, 0, i + 4; wy = false)
    end
    return
end

"BWEDIE (bwedie.f): the larvae and pupae of host `ih` in crown third `ic` that die in `stage`: (EATFOL, SPRDIE, TOTDIE)."
function _bwe_die!(w::WsbweState, stage::Int, ic::Int, ih::Int)
    c = w.com; bw = c.bw; act = c.actnew; o1 = c.out1; o3 = c.out3; eatfol = 0f0; starv = 0f0
    bw[ic, ih] < 1f0 && return (0f0, 0f0, 0f0)
    if stage != 3
        if act[ic, ih] < 1f0
            starv = WSBWE_STARVY[stage, 1]
        else
            clp = bw[ic, ih] * WSBWE_EATEN[stage, ih] / (1f0 - WSBWE_WASTEDb[stage])
            if !(clp <= act[ic, ih])
                bn = act[ic, ih] * (1f0 - WSBWE_WASTEDb[stage]) / WSBWE_EATEN[stage, ih]
                starv = wsbwe_bweslp(bw[ic, ih] > 1f0 ? bn / bw[ic, ih] : 1f0, view(WSBWE_STARVX, stage, :), view(WSBWE_STARVY, stage, :), 4)
                eatfol = min((clp - act[ic, ih]) * 0.5f0, act[ic, ih] * 0.85f0)
            end
        end
    end
    x = 1f0
    fq = wsbwe_bweslp(w.defyrs[ih], WSBWE_FOLDVX, c.foldvy, 4)
    if stage == 1
        y = wsbwe_exp(WSBWE_PRATE[ic] * (c.days[1] * 0.333f0 * fq))
    elseif stage == 2
        y = wsbwe_exp(WSBWE_PRATE[ic] * c.days[2] * fq); c.savkil[ic, ih] = y
    else
        y = wsbwe_exp(WSBWE_PRATE[ic] * (c.days[2] + c.days[3])); x = c.savkil[ic, ih]
    end
    prd = bw[ic, ih] * (x - y); ne = w.kw.nemult
    ants = prd * WSBWE_ANT_BD[ic] * ne[1, stage] / bw[ic, ih]
    birds = prd * (1f0 - WSBWE_ANT_BD[ic]) * ne[2, stage] / bw[ic, ih]
    paras = 0f0
    stage == 1 || (paras = wsbwe_bweslp(w.defyrs[ih], WSBWE_OBPHX, (c.obphas[stage, 1], c.obphas[stage, 1], c.obphas[stage, 2], c.obphas[stage, 2]), 4) * ne[3, stage])
    spray = c.lspray && stage == 2 ? w.kw.speff / 100f0 : 0f0
    ir(p) = -wsbwe_log(1f0 - (p > 0.99f0 ? 0.99f0 : p))
    disp = ir(0f0)                                                      # GODISP is set to 0 on entry (bwedie.f:112)
    si = ir(starv); ai = ir(ants); bi = ir(birds); pai = ir(paras); my = ir(0f0); spi = ir(spray)     # MYST1-3: M1PRED … = 0
    tot = disp + si + ai + bi + pai + my + my + my + spi
    die = (1f0 - wsbwe_exp(-tot)) * bw[ic, ih]
    bw[ic, ih] = bw[ic, ih] - die
    tot <= 0f0 && return (eatfol, 0f0, die)
    o1[ic, ih, 3] = die * disp / tot; o1[ic, ih, 4] = die * si / tot; o1[ic, ih, 5] = die * ai / tot
    o1[ic, ih, 6] = die * bi / tot; o1[ic, ih, 7] = die * pai / tot; o1[ic, ih, 8] = die * (my + my + my) / tot
    prey = die * (ai + bi + my + my + my) / tot
    if stage == 1
        o3[ic, ih, 3] = die * si / tot; o3[ic, ih, 4] = prey; o3[ic, ih, 18] = die * pai / tot
    elseif stage == 2
        o3[ic, ih, 5] = o3[ic, ih, 5] + (die * (disp + si) / tot); o3[ic, ih, 6] = prey
        o3[ic, ih, 19] = die * pai / tot; o3[ic, ih, 17] = die * spi / tot
    else
        o3[ic, ih, 7] = prey; o3[ic, ih, 20] = die * pai / tot
    end
    return (eatfol, spi / tot, die)
end

"BWELIT (bwelit.f): one year of the budworm on the foliage FNEW, FOLD1, FOLD2, FREM."
function wsbwe_bwelit!(s::StandState, w::WsbweState, yr::Int)
    db = dbg(s, "BWELIT"); db && rptl(s, "ENTER BWELIT: ICYC = ", dbg_icyc(s))
    _wsbwe_bwelit!(s, w, yr, db)
    db && rptl(s, "EXIT BWELIT: ICYC = ", dbg_icyc(s))
    return
end
function _wsbwe_bwelit!(s::StandState, w::WsbweState, yr::Int, db::Bool)
    dl_(x...) = rptl(s, x...)
    c = w.com; k = w.kw; FNEW = c.fnew; F1 = c.fold1; F2 = c.fold2; FR = c.frem; act = c.actnew; bw = c.bw; o1 = c.out1; o3 = c.out3
    old = zeros(Float32, 9, 6); pot = zeros(Float32, 9, 6); pex = zeros(Float32, 9, 6)
    ratnew = zeros(Float32, 9, 6); fedold = zeros(Float32, 9, 6); early = zeros(Float32, 9, 6)
    synch = zeros(Float32, 6); done = falses(6); spotn = zeros(Float32, 6); sactn = zeros(Float32, 6)
    if !c.lspray && k.ispray == 2 && c.deflyr >= c.triggr && ((k.limits == 1 && c.numapp == 0) || k.limits == 2)
        c.lspray = true; c.numapp += 1
    end
    totalo = 0f0; totaln = 0f0; wtn = 0f0
    third(ic) = (m = mod(ic, 3); m == 0 ? 3 : m)
    for ic in 1:9, ih in 1:6
        act[ic, ih] = 0f0
        old[ic, ih] = F1[ic, ih] + F2[ic, ih] + FR[ic, ih]; pot[ic, ih] = FNEW[ic, ih]
        totaln = totaln + FNEW[ic, ih]; totalo = totalo + old[ic, ih]
        wtn = wtn + (pot[ic, ih] * WSBWE_PHENOL[third(ic), ih])
    end
    fill!(o1, 0f0); fill!(o3, 0f0)
    if db
        dl_("IN BWELIT: OLDFOL=", old); dl_("IN BWELIT: POTNEW=", pot); dl_("IN BWELIT: ACTNEW=", act); dl_("IN BWELIT: TOTALN=", totaln)
        dl_("IN BWELIT: TOTALO=", totalo); dl_("IN BWELIT: WTNFOL=", wtn)
    end
    if totaln < 1f0 && totalo < 1f0
        ffmt(c.jowsbw, "('********   ERROR BWElit 825: yikes! both TOTALN & TOTALO < 1!')"); return
    end
    if wtn < 1f0
        ffmt(c.jowsbw, "(/,'********   WARNING: WT.D NEW FOLIAGE IN YEAR ',I4,' = ',F9.2)", yr, wtn); return
    end
    w.lfirst && (w.eggs = WSBWE_EGGDEN * (totaln + totalo) / WSBWE_GPERM2; w.lfirst = false; db && dl_("IN BWELIT: AT LFIRST EGGS=", w.eggs))
    c.ibudyr = min(c.ibudyr + 1, 100); c.idef[c.ibudyr, :] .= 0
    if w.iwsrc == 1 || w.iwsrc == 2
        _bwe_wea!(s, w, yr)
    else
        c.iwyr = c.iwyr == c.iyrcnt ? 1 : c.iwyr + 1
        c.days .= view(c.bwprms, 1:3, c.iwyr); c.dflush = c.bwprms[5, c.iwyr]; c.treedd = c.bwprms[6, c.iwyr]
        db && dl_("IN BWELIT: IBUDYR=", c.ibudyr, " IWYR=", c.iwyr, " RAWS YR=", c.bwprms[11, c.iwyr], " IYRCNT=", c.iyrcnt)
    end
    totl2 = w.eggs * WSBWE_FWSURV * 1f0                                 # WCOLDW = 1
    db && dl_("IN BWELIT: TOTL2S=", totl2)
    totl2 < 1f0 && return
    db && dl_("IN BWELIT: POTNEW=", pot)
    for ic in 1:9, ih in 1:6                                            # --- small larvae
        pot[ic, ih] < 1f0 && continue
        potbw = totl2 * (pot[ic, ih] * WSBWE_PHENOL[third(ic), ih] / wtn)
        o3[ic, ih, 1] = w.eggs * pot[ic, ih] / totaln
        o3[ic, ih, 10] = pot[ic, ih]; o3[ic, ih, 11] = old[ic, ih] + pot[ic, ih]
        if !done[ih]
            done[ih] = true; c.dflush = c.dflush * WSBWE_RPHEN[ih]
            synch[ih] = wsbwe_bweslp(c.dflush, WSBWE_SYNCHX, WSBWE_SYNCHY, 6)
            db && (dl_("IN BWELIT: DFLUSH= ", c.dflush); dl_("IN BWELIT: SYNCH(IH)= ", synch[ih]))
            if synch[ih] >= 0.90f0 || synch[ih] <= 0.40f0
                k.lp[4] && _bwe_event!(w, yr, ih, 0, synch[ih] <= 0.40f0 ? 10 : 9)
                synch[ih] >= 0.90f0 && (c.iout6a[2] = "100"); synch[ih] <= 0.40f0 && (c.iout6a[1] = "100")
            end
        end
        bw[ic, ih] = potbw * synch[ih] * c.wraind * c.whotf
        o3[ic, ih, 2] = o3[ic, ih, 1] - bw[ic, ih]
        x = ic >= 4 ? c.treedd : c.treedd * 1.1f0
        if db
            dl_("IN BWELIT: IC,IH,BW(IC,IH)=", ic, ih, bw[ic, ih]); dl_("           POTBW,SYNCH(IH)=", potbw, synch[ih])
            dl_("           WRAIND,WHOTF=", c.wraind, c.whotf)
            dl_("IN BWELIT: TREEDD= ", c.treedd, " A1, A2, A3, A4=", WSBWE_A1[ic, ih], WSBWE_A2[ic, ih], WSBWE_A3[ic, ih], WSBWE_A4[ic, ih])
            ic >= 4 || dl_("IN BWELIT: X= ", x)
        end
        shoot = WSBWE_A4[ic, ih] + (WSBWE_A1[ic, ih] / (1f0 + wsbwe_exp(WSBWE_A2[ic, ih] + (WSBWE_A3[ic, ih] * x))))
        db && dl_("IN BWELIT: SHOOTL= ", shoot)
        pex[ic, ih] = (shoot - WSBWE_GMIN[ic, ih]) / (WSBWE_GMAX[ic, ih] - WSBWE_GMIN[ic, ih])
        act[ic, ih] = pot[ic, ih] * pex[ic, ih]
        o1[ic, ih, 10] = act[ic, ih]; o1[ic, ih, 11] = old[ic, ih]; o1[ic, ih, 1] = bw[ic, ih]
        (eat, _, _) = _bwe_die!(w, 1, ic, ih)
        db && dl_("IN BWELIT: EATFOL.1= ", eat)
        clp = (bw[ic, ih] * WSBWE_EATEN[1, ih] / (1f0 - WSBWE_WASTEDb[1])) + eat
        if clp <= act[ic, ih]
            act[ic, ih] = act[ic, ih] - clp
        elseif bw[ic, ih] < 1f0
            act[ic, ih] = act[ic, ih] - eat; act[ic, ih] < 0f0 && (act[ic, ih] = 0f0)
        else
            prs = o1[ic, ih, 4] / (o1[ic, ih, 4] + bw[ic, ih])
            eat > (act[ic, ih] * 0.9f0) && (eat = eat * prs)
            bn = (act[ic, ih] - eat) * (1f0 - WSBWE_WASTEDb[1]) / WSBWE_EATEN[1, ih]
            bn < 0f0 && (bn = 0f0)
            st = bw[ic, ih] - bn; bw[ic, ih] = bn
            o1[ic, ih, 4] = o1[ic, ih, 4] + st; o3[ic, ih, 3] = o3[ic, ih, 3] + st
            k.lp[4] && _bwe_event!(w, yr, ih, ic, 3)
            act[ic, ih] = 0f0
        end
        o1[ic, ih, 12] = o1[ic, ih, 10] <= 0f0 ? -1f0 : 100f0 * (1f0 - (act[ic, ih] / o1[ic, ih, 10]))
        o1[ic, ih, 13] = o1[ic, ih, 11] <= 0f0 ? -1f0 : 0f0
    end
    db && (dl_("IN BWELIT: ACTNEW= ", act); dl_("IN BWELIT: BW= ", bw))
    k.lp[1] && _bwe_p1!(w, 1, yr)
    totfn = 0f0; totfol = 0f0; bwdisp = 0f0                             # --- the dispersal of large larvae
    for ic in 1:9, ih in 1:6
        pot[ic, ih] < 1f0 && continue
        act[ic, ih] = act[ic, ih] + ((1f0 - pex[ic, ih]) * pot[ic, ih])
        o1[ic, ih, 10] = act[ic, ih]; o1[ic, ih, 11] = old[ic, ih]; o1[ic, ih, 1] = bw[ic, ih]
        clp = bw[ic, ih] * WSBWE_EATEN[2, ih] / (1f0 - WSBWE_WASTEDb[2])
        totfn = totfn + (act[ic, ih] * WSBWE_DISPDR[ic]); totfol = totfol + ((act[ic, ih] + old[ic, ih]) * WSBWE_DISPDR[ic])
        clp > act[ic, ih] || continue
        bn = act[ic, ih] * (1f0 - WSBWE_WASTEDb[2]) / WSBWE_EATEN[2, ih]
        ratio = bw[ic, ih] >= 1f0 ? bn / bw[ic, ih] : 1f0
        pd = wsbwe_bweslp(ratio, WSBWE_DISPXb, WSBWE_DISPYb, 2)
        if db                                                           # bwelit.f:595-606
            dl_("IN BWELIT: RATIO= ", ratio); dl_("IN BWELIT: DISPX(2)= ", WSBWE_DISPXb); dl_("IN BWELIT: DISPY(2)= ", WSBWE_DISPYb)
            dl_("IN BWELIT: PDISP= ", pd); dl_("IN BWELIT: RATIO= ", ratio)
        end
        pd > 0f0 || continue
        d = bw[ic, ih] * pd; bwdisp = bwdisp + d; bw[ic, ih] = bw[ic, ih] - d; o1[ic, ih, 2] = -d
    end
    dispmr = c.hostst == 0f0 ? 1f0 : wsbwe_bweslp(c.hostst, WSBWE_DISPMX, WSBWE_DISPMY, 4)
    db && dl_("IN BWELIT: DISPMR= ", dispmr, " HOSTST = ", c.hostst)
    for ic in 1:9, ih in 1:6                                            # --- large larvae
        ratnew[ic, ih] = 1f0; fedold[ic, ih] = 0f0; early[ic, ih] = 0f0
        pot[ic, ih] < 1f0 && continue
        if bwdisp > 0f0
            local din
            if totfn > 1f0
                din = bwdisp * act[ic, ih] * WSBWE_DISPDR[ic] / totfn
            elseif totfol > 1f0
                din = bwdisp * (act[ic, ih] + old[ic, ih]) * WSBWE_DISPDR[ic] / totfol
            else
                din = 0f0; ffmt(c.jowsbw, "('YIKE! RAN OUT OF ALL FOLIAGE!!! DO SOMETHING!')")
            end
            bw[ic, ih] = bw[ic, ih] + (din * (1f0 - dispmr)); o1[ic, ih, 2] = o1[ic, ih, 2] + (din * (1f0 - dispmr))
            o1[ic, ih, 3] = din * dispmr; o3[ic, ih, 5] = o3[ic, ih, 5] + (din * dispmr)
        end
        bw[ic, ih] < 1f0 && continue
        (eat2, sprdie, deadl) = _bwe_die!(w, 2, ic, ih)
        db && dl_("IN BWELIT: EATFOL.2= ", eat2)
        if !(bw[ic, ih] < 1f0)
            ded = ((WSBWE_DEVEL * (1f0 - sprdie) * deadl) + (WSBWE_DEVELS[clamp(k.instsp, 1, 3)] * sprdie * deadl)) * WSBWE_EATEN[2, ih] / (1f0 - WSBWE_WASTEDb[2])
            prs = deadl / (deadl + bw[ic, ih])
            ded > (act[ic, ih] * 0.9f0) && (ded = ded * prs)
            clp = (bw[ic, ih] * WSBWE_EATEN[2, ih] / (1f0 - WSBWE_WASTEDb[2])) + ded
            if act[ic, ih] > clp
                act[ic, ih] = act[ic, ih] - clp
            else
                bn = (act[ic, ih] - ded) * (1f0 - WSBWE_WASTEDb[2]) / WSBWE_EATEN[2, ih]
                bn < 0f0 && (bn = 0f0)
                act[ic, ih] = 0f0
                r = min(bn / bw[ic, ih], 1f0); f = wsbwe_bweslp(r, WSBWE_OLDXb, WSBWE_OLDYb, 3); e = 1f0 - r - f
                x = r + e + f
                x != 1f0 && (r = r - (r * (x - 1f0) / x); e = e - (e * (x - 1f0) / x); f = f - (f * (x - 1f0) / x))
                ratnew[ic, ih] = r; fedold[ic, ih] = f; early[ic, ih] = e
            end
            o1[ic, ih, 15] = 100f0 * ratnew[ic, ih]; o1[ic, ih, 16] = 100f0 * fedold[ic, ih]; o1[ic, ih, 17] = 100f0 * early[ic, ih]
        end
        defnew = 100f0 * (1f0 - (act[ic, ih] / pot[ic, ih])); o1[ic, ih, 12] = defnew
        FNEW[ic, ih] = FNEW[ic, ih] * (1f0 - (defnew / 100f0))
        o1[ic, ih, 13] = 0f0
        if fedold[ic, ih] != 0f0
            amt = bw[ic, ih] * fedold[ic, ih] * WSBWE_EATEN[2, ih] / (1f0 - WSBWE_WASTO)
            avl = old[ic, ih] * WSBWE_OLDMAX
            if amt >= avl
                bo = avl * (1f0 - WSBWE_WASTO) / WSBWE_EATEN[2, ih]
                old[ic, ih] = old[ic, ih] * (1f0 - WSBWE_OLDMAX); defold = 100f0 * WSBWE_OLDMAX
                x = bw[ic, ih] - bo; x < 0f0 && (x = bw[ic, ih])
                o1[ic, ih, 4] = o1[ic, ih, 4] + x; o3[ic, ih, 5] = o3[ic, ih, 5] + x; bw[ic, ih] = bw[ic, ih] - x
            else
                defold = 100f0 * amt / old[ic, ih]; old[ic, ih] = old[ic, ih] - amt
            end
            o1[ic, ih, 13] = defold
            F1[ic, ih] = F1[ic, ih] * (1f0 - (defold / 100f0)); F2[ic, ih] = F2[ic, ih] * (1f0 - (defold / 100f0))
            FR[ic, ih] = FR[ic, ih] * (1f0 - (defold / 100f0))
        end
        sactn[ih] = sactn[ih] + act[ic, ih]; spotn[ih] = spotn[ih] + pot[ic, ih]
    end
    db && (dl_("IN BWELIT: BW=", bw); dl_("IN BWELIT: SACTN=", sactn); dl_("IN BWELIT: SPOTN=", spotn))
    sumpot = 0f0; dl = 0f0
    for ih in 1:5
        d = spotn[ih] > 0f0 ? 100f0 * (spotn[ih] - sactn[ih]) / spotn[ih] : 0f0
        d > 20f0 && (w.defyrs[ih] = w.defyrs[ih] + 1f0)
        c.idefpr && (c.idef[c.ibudyr, ih] = _s2nint(d))
        sumpot = sumpot + spotn[ih]; dl = dl + (d * spotn[ih])
    end
    db && dl_("IN BWELIT: DEFLYR, SUMPOT=", dl, sumpot)
    c.deflyr = sumpot > 0f0 ? dl / sumpot : 0f0
    _bwe_p3!(w, yr)
    w.lowyrs = c.deflyr <= 10f0 ? w.lowyrs + Int32(1) : Int32(0)
    k.lp[1] && _bwe_p1!(w, 2, yr)
    w.eggs = 0f0                                                        # --- pupae, adults, eggs
    for ic in 1:9, ih in 1:6
        o3[ic, ih, 8] = FNEW[ic, ih]; o3[ic, ih, 9] = FNEW[ic, ih] + F1[ic, ih] + F2[ic, ih] + FR[ic, ih]
        bw[ic, ih] < 1f0 && continue
        o1[ic, ih, 1] = bw[ic, ih]
        (eat3, _, _) = _bwe_die!(w, 3, ic, ih)
        db && dl_("IN BWELIT: EATFOL.3= ", eat3)
        fq = wsbwe_bweslp(w.defyrs[ih], WSBWE_FOLWTXb, c.folwty, 4)
        ep = wsbwe_bweslp(early[ic, ih], WSBWE_EWTX, WSBWE_EWTY, 4)
        dry = (ratnew[ic, ih] * WSBWE_AVEAMT[ih] * WSBWE_ECI[1, ih]) + (fedold[ic, ih] * WSBWE_AVEAMT[ih] * WSBWE_ECI[2, ih]) +
              (early[ic, ih] * WSBWE_AVEAMT[ih] * WSBWE_ECI[1, ih] * ep)
        pup = dry * WSBWE_FRESHC[ih] * 1000f0 * fq; o3[ic, ih, 15] = pup
        fem = bw[ic, ih] * WSBWE_SRATIO * WSBWE_PMATED; o3[ic, ih, 14] = fem
        ef = (pup * WSBWE_EGG1[ih]) + WSBWE_EGG2[ih]; o3[ic, ih, 16] = ef
        en = fem * ef * (1f0 - WSBWE_ADMORT); es = fem * (1f0 - WSBWE_ADMORT) * WSBWE_EPMASS
        w.eggs = w.eggs + es; w.eggs = w.eggs + (en - es)
        o3[ic, ih, 13] = bw[ic, ih]; o3[ic, ih, 12] = en
    end
    k.lp[1] && _bwe_p1!(w, 3, yr)
    (k.lp[5] || k.lp[6] || k.lp[2] || k.lp[7]) && _bwe_p3tab!(s, w, yr)
    return
end

"BWOUTPUT 3 (DEFSUM.TAB), one year: bwelit.f:780, bwewea.f:134."
_bwe_p3!(w::WsbweState, yr::Int) = (c = w.com; c.idefpr && ffmt(c.p[3], "(I4,4X,5(I4,6X))", yr, view(c.idef, max(c.ibudyr, 1), :)...); nothing)

"BWEP1 (bwep1.f, BWOUTPUT 1): the larvae within the year."
function _bwe_p1!(w::WsbweState, stage::Int, yr::Int)
    c = w.com; o = c.out1; io = c.p[1]
    head = !c.run.head[1]; c.run.head[1] = true
    if head
        ffmt(io, "(A4,' -- ',A72/)", rpad(w.mgmidb, 4), rpad(c.title, 72))
        ffmt(io, "(45X,'PERCENT MORTALITY CAUSED BY:',17X,'FOLIAGE',' (G)',11X,'  OLDER LARV FEED.'/45X,5('-----'),'---  TOTAL',2X,6('-----'),2X,3('-----'),/,5X,'TREE  TREE CROWN  BW   '," *
                 "'INITIAL    NET ',34X,'%      AMT.   AMT.      % DEFOL.',6X,'%    %    %',/'YEAR SPEC. SIZE THIRD STAGE  NUMBER ','  DISP.  DISP STAR ANTS BIRD PARA OTH. MORT.    NEW'," *
                 "'    OLD    NEW  OLD TOTAL','  NEW  OLD EARLY'/'---- ----- ---- ----- -----  ------',' -------  ---- ---- ---- ---- ---- ---- -----  ------',' ------  ---- ---- ----- ---- ---- ----')")
    end
    rule() = ffmt(io, "(10X,11('----------'))")
    for ic in 1:9, ih in 1:6
        o[ic, ih, 1] < 1f0 && continue
        sz = ic <= 3 ? 1 : ic <= 6 ? 2 : 3; cr = mod1(ic, 3)
        t = 0f0; for i in 3:8; t = t + o[ic, ih, i]; end
        o[ic, ih, 9] = t
        tmp = ntuple(j -> 100f0 * o[ic, ih, j+2] / (o[ic, ih, 1] + o[ic, ih, 2]), 7)
        deftot = stage == 3 ? 0f0 : ((o[ic, ih, 10] * o[ic, ih, 12]) + (o[ic, ih, 11] * o[ic, ih, 13])) / (o[ic, ih, 10] + o[ic, ih, 11])
        if head
            head = false; c.lyrcur = yr; c.lstage = stage; c.lspec = ih; c.lsize = sz; ffmt(io, "(1X)")
        elseif c.lyrcur != yr
            rule(); ffmt(io, "(15X,11('*********'))"); rule(); c.lyrcur = yr; c.lstage = stage; c.lspec = ih; c.lsize = sz
        elseif c.lstage != stage
            rule(); c.lstage = stage; c.lspec = ih; c.lsize = sz
        elseif c.lspec != ih
            ffmt(io, "(1X)"); c.lspec = ih; c.lsize = sz
        elseif c.lsize != sz
            ffmt(io, "(1X)"); c.lsize = sz
        end
        a = (yr, WSBWE_TRESP[ih], ("SMALL", "MED. ", "LARGE")[sz], ("TOP", "MID", "BOT")[cr], ("L2-L4", "L4-L6", "PUPAE")[stage], o[ic, ih, 1], o[ic, ih, 2])
        f = "(I4,2X,A3,2X,A5,1X,A3,2X,A5,1X,F8.0,F8.0,7F5.0,"
        if stage == 1
            ffmt(io, f * "2F8.0,1X,F6.0,2F5.0,2X,' ---  ---  ---')", a..., tmp..., (o[ic, ih, j] for j in 10:13)..., deftot)
        elseif stage == 2
            ffmt(io, f * "2F8.0,1X,F6.0,2F5.0,1X,3F5.0)", a..., tmp..., (o[ic, ih, j] for j in 10:13)..., deftot, (o[ic, ih, j] for j in 15:17)...)
        else
            ffmt(io, f * "2X,'  ---     ---',3X,3('  ---'),3X,'---  ---  ---')", a..., tmp...)
        end
        o[ic, ih, :] .= 0f0
    end
    return
end

"BWEP3 (bwep3.f, BWOUTPUT 2, 5, 6, 7): the yearly tables."
function _bwe_p3tab!(s::StandState, w::WsbweState, yr::Int)
    c = w.com; h = c.run.head; o = c.out3; lp = w.kw.lp; npl = _bwe_npl(s); y1 = cycle_year_at(s.control, 0)
    egm = 41.7f0
    title(k) = lp[k] && !h[k] && (h[k] = true)
    if title(5)
        ffmt(c.p[5], "(A4,' -- ',A72/)", rpad(w.mgmidb, 4), rpad(c.title, 72))
        ffmt(c.p[5], "(51X,'% of total mortality',/,40X,41('-'),'  total'/,40X,'eggs   L2 to L4      L4 to L6',7X,'pupae  gener. ',' init     % defol.   rate    no.of ',/,40X," *
             "' to   ----------  ----------------  -----    %  ','   egg     ----------   of     init',/,'STAND ID,',19X,'year, tree, ',' L2,  strv,  NE,  strv,  NE,  spry,  NE,    mort, '," *
             "' dens.,  new,  totl, incr.,   eggs,',/,'--------------------------, ----, ----, ','----, ----, ----, ----, ----, ----, -----, -----, ------,','  ----, ----, -----, --------,')")
    elseif lp[5]
        ffmt(c.p[5], "(1X)")
    end
    title(6) && ffmt(c.p[6], "('STAND ID,',19X,' YEAR,  %_DEFO,  EGG_DN,  V_POOR,  V_GOOD, ',' OTHER,   YEAR,   EM_L2,   STARV,   PREDS,   PARAS,','   SPRAY,   TOTAL,')")
    c.first3 && lp[6] && ffmt(c.p[6], "(A26,', ',I5,',',7X,'0,',7X,'0,',3(5X,'   ,'),1X,I5,',',6(7X,'0,'))", npl, yr - 1, yr - 1)
    title(7) &&
        ffmt(c.p[7], "('STAND ID,',18X,' YEAR,   A_MALE,   P_PARA,   P_PRED,   L_PARA,','   L_PRED,   L_STRV,   L_SPRA,   S_PRED,   S_STRV,   SPRING,','   OVWINT, INIT_EGG,   R_INCR,   EGGS/F,')")
    c.first3 && lp[7] && (ffmt(c.p[7], "(A26,',',I5,',',14('          '))", npl, yr - 1); c.lastyr = yr - 1)
    gap(y) = ffmt(c.p[2], "(A26,',',6(1X,I4,',',3('    0,')))", npl, y, y, y, y, y, y)
    title(2) && ffmt(c.p[2], "(26X,',',2(A3,',  SMALL,',3(5X,','),'MEDIUM,    ,',2(5X,','),'LARGE,',2(5X,',')),/,'Stand ID,',18X,6(' Year,  Top,  Mid,  Bot,'))", " DF", " GF")
    if c.first3 && lp[2]
        c.iyr = y1 - 1
        while c.iyr < yr - 1; c.iyr += 1; gap(c.iyr); end
    end
    c.first3 = false
    if lp[2]
        c.iyr += 1
        while c.iyr < yr; gap(c.iyr); c.iyr += 1; end
    end
    kcr = zeros(Int, 18); t = zeros(Float32, 20)
    act = pot = fol = egg = el2 = stv = pre = par = spr = neg = adt = prs = prl = prp = pal = pap = sts = stl = fem = 0f0
    for ih in 1:6
        isp = ih == 2 ? 1 : ih == 3 ? 2 : 0                             # ' DF', ' GF'
        for ic in 1:9
            if !(o[ic, ih, 1] < 1f0)
                if lp[5] || lp[6] || lp[7]
                    for i in 1:20; t[i] = t[i] + (i == 15 || i == 16 ? o[ic, ih, i] * o[ic, ih, 14] : o[ic, ih, i]); end
                end
                if lp[2] && isp != 0
                    d = o[ic, ih, 10] > 0f0 ? 100f0 * (1f0 - (o[ic, ih, 8] / o[ic, ih, 10])) : 0f0
                    d > 0f0 && (kcr[(isp-1)*9+ic] = _s2nint(d))
                end
            end
            o[ic, ih, :] .= 0f0
        end
        (lp[5] || lp[6] || lp[7]) || continue
        if t[1] < 0f0
            ffmt(c.p[5], "(' GAAACK! URP!! STAND ID= ',A26,' YEAR= ',I4)", npl, yr)
        elseif t[1] > 0f0
            act += t[8]; pot += t[10]; fol += t[11]; egg += t[1]; el2 += t[2]
            stv = stv + t[3] + t[5]; pre = pre + t[4] + t[6] + t[7]; par = par + t[18] + t[19] + t[20]
            spr += t[17]; neg += t[12]; adt += t[13]; prs += t[4]; prl += t[6]; prp += t[7]; pal += t[19]; pap += t[20]
            sts += t[3]; stl += t[5]; fem += t[14]
            if lp[5]
                dead = t[1] - t[13]; pc(x) = dead > 0f0 ? 100f0 * x / dead : -0f0
                (a, b) = (pc.((t[2], t[3], t[4] + t[18], t[5], t[6] + t[19])), pc.((t[17], t[7] + t[20])))
                ffmt(c.p[5], "(A26,',',1X,I4,',',1X,A3,',',1X,3(F5.1,','),3(F5.1,','),F5.1,',',2X,F5.1,',',2X,F5.1,',',1X,F5.0,',',F5.0,',',F6.2,',',F9.0,',')",
                     npl, yr, WSBWE_TRESP[ih], a..., b..., 100f0 * dead / t[1], (t[1] * WSBWE_GPERM2) / (egm * t[11]),
                     t[10] > 0f0 ? 100f0 * (1f0 - (t[8] / t[10])) : -1f0, t[11] > 0f0 ? 100f0 * (1f0 - (t[9] / t[11])) : -1f0, t[12] / t[1], t[1])
            end
            fill!(t, 0f0)
        end
    end
    if lp[6]
        nd = _s2nint(pot > 0f0 ? 100f0 * (1f0 - (act / pot)) : 0f0)
        ed = egm * fol > 0f0 ? (egg * WSBWE_GPERM2) / (egm * fol) : 0f0
        dead = egg - adt; pc6(x) = dead > 0f0 ? 100f0 * x / dead : -0f0
        el2 = pc6(el2); spr = pc6(spr)                                  # percentages from here on, in table 7 too (bwep3.f:412-416, 455-460)
        ffmt(c.p[6], "(A26,', ',I5,',',2X,I6,',',2X,F6.1,',',3(5X,A3,','),1X,I5,',',5(5X,I3,','),2X,F6.2,',')", npl, yr, nd, ed, c.iout6a..., yr,
             _s2nint(el2), _s2nint(pc6(stv)), _s2nint(pc6(pre)), _s2nint(pc6(par)), _s2nint(spr), egg > 0f0 ? 10f0 * neg / egg : -0f0)
    end
    if lp[7]
        for y in c.lastyr+1:yr-1; ffmt(c.p[7], "(A26,',',I5,',',14('          '))", npl, y); end
        c.lastyr = yr
        ow = egg * (1f0 - (WSBWE_FWSURV * 1f0))
        ffmt(c.p[7], "(A26,',',I5,',',14(F9.1,','))", npl, yr, adt - fem, pap, prp, pal, prl, stl, spr, prs, sts, el2 - ow, ow, egg,
             egg > 0f0 ? neg / egg : 0f0, fem > 0f0 ? neg / fem : 0f0)
    end
    lp[2] && ffmt(c.p[2], "(A26,',',6(1X,I4,',',3(2X,I3,',')))", npl, Iterators.flatten((yr, kcr[3j-2], kcr[3j-1], kcr[3j]) for j in 1:6)...)
    return
end

const _BWE_EVENTS = ("Outbreak starts", "Outbreak ends", "Small larvae run out of foliage", "Heavy rain during L2 emergence", "Heavy rain during L2 to mid-L4",
    "Heavy rain during mid-L4 to L6", "Heavy rain during pupal stage", "Very warm fall temperatures in previous autumn", "Great synchrony between trees and budworm",
    "Very poor synchrony btwn trees and budworm", "Insecticide applied")

"BWEP4(1) (bwep4.f, BWOUTPUT 4): the parameters."
function _bwe_p4head!(s::StandState, w::WsbweState)
    c = w.com; k = w.kw; W(f, l...) = ffmt(c.p[4], f, l...); a15(x) = rpad(x, 15)
    W("(A4,' -- ',A72/)", rpad(w.mgmidb, 4), rpad(c.title, 72))
    W("('FVS keyword file: ',A40,/,' Stand ID: ',A26,/)", rpad(rstrip(s.control.keyword_file), 40)[1:40], _bwe_npl(s))
    v = a15(w.iwopt == 2 ? "constant" : "variable"); o = "'Budworm Defoliation Model Weather Options:"
    tail = "18X,'between years, parameters are: ',A15,/,18X,'random number seed for weather: ',F10.0,/)"
    if w.iwsrc == 1
        W("($o ',' state= ',A10,';  station= ',A16,';',/,$tail", rpad(_BWE_STATES[k.istnum4][1], 10)[1:10], _bwe_station(k.iwyr_station, k.istnum4), v, c.wseedr)
    elseif w.iwsrc == 2
        W("($o ',/,' summary file = ',A,/,$tail", rpad(w.wfname, 40), v, c.wseedr)
    else
        W("($o',/,'    RAWS daily data processed from file = ',A,/,'    with ',I2,' complete years ',I4,' through ',F5.0,/,'    No variation applied.',/)", rpad(w.wfname, 40),
          c.iyrcnt, _ifix(c.bwprms[11, 1]), c.iyrcnt > 0 ? c.bwprms[11, c.iyrcnt] : 0f0)
    end
    W("('Outbreak Status: year that last outbreak began= ',I4,/,18X,'outbreak ',A7,' active at the',' start of the simulation',/,18X,'freq. / duration source: ',A20,/,18X," *
      "'random number seed for outbreaks:',F10.0,/)", k.ilobyr, c.ltemp1[1] ? "* was *" : "was not", rpad(("Northern New Mexico", "Blue Mountains (PNW)", "Montana")[clamp(w.iobloc, 1, 3)], 20), c.obseer)
    if w.iobopt == 3
        W("('Outbreak Scheduling Option:  user has selected',' starting and ending years')")
        for (n, (a, b)) in enumerate(w.obsched); W("('   outbreak no. ',I1,':  start= ',I4,', end= ',I4)", n, a, b); end
    end
    w.iobopt == 2 && W("('Outbreak Scheduling Option:  both starting and ','ending dates generated',/,10x,'from frequency and durat','ion statistics')")
    w.iobopt == 1 && W("('Outbreak Scheduling Option:  starting dates gen','erated from frequency',/,10x,'statistics; outbreaks ','end when % new defoliation is < 10% for',/,10x," *
                       "'3 consecutive years (minimum duration = 5 years)')")
    v = c.ltemp1[2] ? " increase   " : "are constant"
    all(==(1f0), k.nemult) ? W("(/'Natural Enemy Options: parasitism rates ',A12,' during the outbreak'/24X,'all multipliers set to 1.0'/)", v) :
        W("('Natural Enemy Options: parasitism rates ',A12,' during the outbreak'/8X,'multipliers: birds= ',3F6.3,';   ants= ',3F6.3/21X,'paras= ',3F6.3,';  other= ',3F6.3/)", v, permutedims(k.nemult)...)
    W("('Foliage Quality Effects: larval development times ',A12,' during the outbreak')", c.ltemp1[3] ? " increase   " : "are constant")
    W("(26X,'pupal weights ',A12,' during the outbreak'/)", c.ltemp1[4] ? " decrease   " : "are constant")
    stage = get(("fourth", "fifth ", "sixth "), k.instsp, "      ")
    if k.ispray == 2                                                    # ISPRAY = 1: NSPRAY = 0, no line (bwep4.f:173)
        W("('When last year''s % defoliation is >',I4,'%, an ','insecticide is applied',/,'   at peak ',A6,' instar, resulting in ',F5.1,' % mortality.')", k.ispvar, stage, k.speff)
        W(k.limits == 1 ? "('  Only one application is allowed per',' outbreak.')" : "('  No limit on the number of applications ','per outbreak.')")
    end
    W("(//,10X,'**********',5X,'Special Events Table',5X,'**********',//8X,    ',',18X,' Sim , Wthr, Tree,  Tree, Crwn,       ,',/'Stand ID,',18X,' Year, Year, Spec,  Size, Third, Event,',/" *
      "26('-'),',',' ----, ----, ----, -----, -----, ',50('-'),',')")
    return
end

"BWEOUT (bweout.f) at the end of the run: the scratch unit JOWSBW (DAMAGE, PERDAM, warnings) into the main report, the events of table 4."
function mr_wsbwe!(s, w::WsbweState)
    c = w.com
    rpt_on(s) && for l in eachline(IOBuffer(take!(c.jowsbw))); l = rstrip(l); println(_mrep(s).out, isempty(l) ? " " : l); end
    w.kw.lp[4] || return
    for (y, sp, cell, code, wy) in c.events
        sz = cell == 0 ? 4 : cell <= 3 ? 1 : cell <= 6 ? 2 : 3
        ffmt(c.p[4], "(A26,', ',I4,', ',I4,', ',A3,',  ',A5,',  ',A3,',  ',A50,',')", _bwe_npl(s), y, wy, WSBWE_TRESP[sp], ("small", "med. ", "large", " all ")[sz],
             cell == 0 ? "all" : ("top", "mid", "bot")[mod1(cell, 3)], rpad(_BWE_EVENTS[code], 50))
    end
    return
end
