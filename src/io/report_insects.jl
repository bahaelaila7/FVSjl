# The text reports of the bark beetle models, Douglas-fir beetle (dfb/dfbhed.f, dfbwin.f, dfbtab.f, dfbout.f) and mountain pine beetle
# (lpmpb/mpbhed.f, colmod.f, mpbtab.f, mpbdrv.f, mpbout.f and the printer plot pt*.f). FVS collects them on a scratch unit and copies that,
# 133 characters a line, into the main report at the end; the keyword DEBUG of the block sends them there as they arise and adds its own
# lines, which the models write next to what they show (`d.debug`, `m.debug`).

"`WRITE(JODFB|JOMPB,fmt) list`; the arguments only cost something when there is a main report."
function ins_w(s, r::InsectRpt, debug::Bool, fmt::String, list...)
    rpt_on(s) || return
    debug ? rpt(s, fmt, list...) : ffmt(r.io, fmt, list...)
    return
end
"The scratch unit's lines, into the main report (dfbout.f, mpbout.f)."
_ins_copy!(s, r::InsectRpt) = for l in eachline(IOBuffer(take!(r.io))); ffmt(_mrep(s).out, "(A133)", rpad(first(l, 133), 133)); end

_ins_id(s) = (rpad(String(s.plot.stand_id), 26), rpad(String(s.plot.mgmt_id), 4))
"The note on combined models, under the first heading (dfbhed.f, mpbhed.f FORMAT 9991; `n`: the length of its last rule)."
function _ins_note(s, r::InsectRpt, debug::Bool, n::Int)
    r.note || return
    r.note = false
    ins_w(s, r, debug, "(' *',76('='),'*',/,' *---> Note:  The combined insect and pathogen models (in one executable) <---*',/," *
          "' *---> should NOT be used without close consultation with the forest''s    <---*',/," *
          "' *---> pathologist and entomologist.  Because of the potential for more   <---*',/," *
          "' *---> than one insect and/or pathogen acting on the same tree species,   <---*',/," *
          "' *---> the interpretation of the results of the combined model can be     <---*',/," *
          "' *---> inaccurate without appropriate model knowledge and/or experience.  <---*',/,' *',$(n)('='),'*',/)")
end

# --- Douglas-fir beetle ---------------------------------------------------------------------------------------------------------------

"DFBWIN's block (dfbwin.f FORMATs 700-800)."
dfb_win_report!(s, d::DfbState, icyc::Int, totkll::Float32, df9kil::Float32) =
    ins_w(s, d.out, d.debug, "(///,23X,'WINDTHROW MODEL',/,1X,58('-'),/,' CYCLE AND YEAR WHEN WINDTHROW OCCURED : ',I2,' : ',I4,/," *
          "' TREES/ACRE WINDTHROWN                 :  ',F8.2,/,' DF TREES/ACRE WINDTHROWN              :  ',F8.2)",
          icyc, cycle_year_at(s.control, icyc - 1), totkll, df9kil)

"The DEBUG lines of DFBWIN (dfbwin.f:171-230)."
function _dfb_win_debug(s, k::Int, a::Float32, b::Float32, i::Int)
    k == 0 ? rptl(s, " IN DFBWIN: ICYC = ", Int(s.control.cycle) + 1, " TOTAL ELIGIBLE = ", a) :
    k == 1 ? rptl(s, " IN DFBWIN:  CRASH = ", a, " TOTSUC  = ", b) :
    k == 2 ? rptl(s, " IN DFBWIN: ISPI = ", i, " PRPMRT = ", a) :
             rptl(s, k == 3 ? " IN DFBWIN: BEF MRT: I = " : " IN DFBWIN: AFT MRT: I = ", i, " WK2 = ", a, " PROB = ", b)
    return
end

"DFBTAB (dfbtab.f): the mortality table of one outbreak; `tot` = LIVEDF, DEADDF, CFTVOL by class."
function dfb_table!(s, d::DfbState, prob::AbstractVector{Float32}, dfkill::Float32, tot::Matrix{Float32})
    c = s.control; t = s.trees; yr = cycle_year_at(c, Int(c.cycle)); r = d.out
    grn = zeros(Float32, 20)
    for i in 1:t.n; k = dfb_ind(t.dbh[i]); grn[k] = grn[k] + prob[i]; end
    w(f, l...) = ins_w(s, r, d.debug, f, l...); x(f, l...) = r.xio === nothing || ffmt(r.xio, f, l...)
    w("(//,'             DOUGLAS-FIR BEETLE MORTALITY')"); w("(1X,58('-'))")
    d.linv && d.linprg && c.cycle == 0 &&
        w("(1X,I4,' TREES WERE READ IN AS DEAD AFTER ',I1,' YEAR(S) OF DFB MORTALITY.')", trunc(Int, d.prekll), d.iyout)
    d.linv = false; d.linprg = false
    w("(1X,'YEAR OF THE OUTBREAK             : ',I5)", yr); w("(1X,'PROJECTED MORTALITY (TREES/ACRE) : ',F5.1)", dfkill); w("()")
    w("(1X,'             TOTAL         DF          DF          DF    ',/,1X,'           TREES/ACRE  TREES/ACRE  TREES/ACRE  CU/FT VOL ',/," *
      "1X,'DBH CLASS    ALIVE       ALIVE       KILLED       LOST   ',/,1X,'---------  ----------  ----------  ----------  ----------')")
    x("(I4)", yr)
    sum4 = zeros(Float32, 4)
    for i in 1:20
        v = (grn[i] - tot[i, 2], tot[i, 1], tot[i, 2], tot[i, 3])
        cls = i == 20 ? "39 - 40+" : lpad(2i - 1, 2) * " - " * lpad(2i + 1, 2) * " "
        w("(3X,A8,3X,F6.1,6X,F6.1,6X,F6.1,5X,F7.1)", cls, v...); x("(3X,A8,3X,F6.1,6X,F6.1,6X,F6.1,5X,F7.1)", cls, v...)
        for k in 1:4; sum4[k] = sum4[k] + v[k]; end
    end
    for f in (w, x)
        f("(2X,'           ----------  ----------  ----------  ----------')"); f("(14X,F6.1,6X,F6.1,6X,F6.1,5X,F7.1)", sum4...)
    end
    x("()")
    return
end

"DFBOUT with DFBHED (dfbout.f, dfbhed.f): the outbreaks' tables, then the activity summary."
function mr_dfb!(s, d::DfbState)
    rpt_on(s) || return
    c = s.control; r = d.out
    ins_w(s, r, d.debug, "(//,T16,'DOUGLAS-FIR BEETLE IN DOUGLAS-FIR             VERSION 1.0',//,' STAND ID:  ',A26,'; MANAGEMENT ID:  ',A4,/)",
          _ins_id(s)...)
    _ins_note(s, r, d.debug, 76)
    ins_w(s, r, d.debug, "(22('-'),' DOUGLAS-FIR BEETLE ACTIVITY SUMMARY ',23('-'),//,'-------- CYCLE --------',8X,'YEAR OF',11X," *
          "'CONDITIONAL',10X,'WAS THERE AN',/,'NUMBER',12X,'YEARS',5X,'REGIONAL DFB',8X,'PROBABILITY',10X,'OUTBREAK IN',/," *
          "31X,'OUTBREAK',7X,'OF STAND OUTBREAK',7X,'THIS STAND',/,82('-'),/)")
    for i in 1:_op_ncyc(s)
        y = (i, cycle_year_at(c, i - 1), cycle_year_at(c, i)); was = r.work[i] ? "YES" : "NO "
        r.year[i] == 0 ? ins_w(s, r, d.debug, "(I3,9X,I4,' - ',I4,T48,F10.3,T75,A3)", y..., r.prob[i], was) :
                         ins_w(s, r, d.debug, "(I3,9X,I4,' - ',I4,10X,I4,T48,F10.3,T75,A3)", y..., r.year[i], r.prob[i], was)
    end
    _ins_copy!(s, r)
    return
end

# --- Mountain pine beetle ------------------------------------------------------------------------------------------------------------

"MPBHED (mpbhed.f)."
function mpb_head!(s, m::MpbState)
    ins_w(s, m.out, m.debug, "(/,T34,'MOUNTAIN PINE BEETLE IN LODGEPOLE PINE          VERSION 2.0',//,'STAND ID: ',A26,'; MANAGEMENT ID: ',A4,/)",
          _ins_id(s)...)
    _ins_note(s, m.out, m.debug, 76)
    return
end

"The records INVMORT found (mpsdlp.f FORMATs 310-600): `rows` = (tree, diameter, class, trees per acre, status)."
function mpb_damage_table!(s, m::MpbState, rows)
    w(f, l...) = ins_w(s, m.out, m.debug, f, l...)
    w("(//,'MOUNTAIN PINE BEETLE DAMAGE CODE OUTPUT TABLE',/)"); w("(21X,'DBH',16X,'INF')")
    w("(' TREE ID     DBH    CLASS   TR/ACRE    STATUS ')"); w("(46('-'))")
    cls = (" 1-3 ", " 3-5 ", " 5-7 ", " 7-9 ", " 9-11", "11-13", "13-15", "15-17", "17-19", " 19+ ")
    for (id, d, k, p, st) in rows; w("(I8,3X,F6.1,3X,A5,4X,F6.2,4X,A6)", id, d, cls[k], p, st); end
    w("()")
    return
end

"COLMOD's table (colmod.f FORMATs 37-50) and MPBTAB's file (mpbtab.f)."
function mpb_col_tables!(s, m::MpbState, prob::AbstractVector{Float32}, start::Vector{Float32}, k, numyrs::Int, cftvol::Vector{Float32})
    c = s.control; t = s.trees; yr = cycle_year_at(c, Int(c.cycle)); r = m.out
    w(f, l...) = ins_w(s, r, m.debug, f, l...); x(f, l...) = r.xio === nothing || ffmt(r.xio, f, l...)
    w("(//,'MOUNTAIN PINE BEETLE RATE OF LOSS MODEL :  OUTBREAK IN YEAR = ',I4,' FOR ',I2,' YEARS.',/)", yr, numyrs)
    w("(19X,'TREES/ACRE OF LIVE LODGEPOLE PINE BY DBH CLASS',T85,' TOTAL    TOTAL')")
    w("('TIME     1-3    3-5    5-7    7-9    9-11  11-13  13-15  15-17  17-19   19+          LIVE     DEAD'/)")
    x("(' SUMMARY BY YEAR')")
    stotal = foldl(+, start; init = 0f0)
    for f in (w, x)
        f("('START ',10F7.2,5X,2F9.2)", start..., stotal, k.dtotal)
        for l in 1:numyrs; f("(I4,2X,10F7.2,5X,2F9.2)", l + yr, view(k.green, l, :)..., k.tgreen[l], k.tdead[l]); end
    end
    r.xio === nothing && return
    grn = zeros(Float32, 10); live = zeros(Float32, 10); dead = zeros(Float32, 10)
    for i in 1:t.n; j = mpb_colind(t.dbh[i]); grn[j] = grn[j] + prob[i]; end
    n = count(l -> any(>(0f0), view(k.green, l, :)), 1:numyrs)
    for i in 1:10
        for l in 1:numyrs; dead[i] = dead[i] + k.dead[l, i]; end
        n > 0 && (live[i] = k.green[n, i])
    end
    x("(/,' SUMMARY BY DBH')"); x("(I4)", yr)
    tot = zeros(Float32, 4)
    for i in 1:10
        v = (grn[i] - dead[i], live[i], dead[i], cftvol[i])
        x("(2X,A8,2X,F7.1,5X,F7.1,5X,F7.1,4X,F8.1)", i == 10 ? "19 - 20+" : lpad(2i - 1, 2) * " - " * lpad(2i + 1, 2) * " ", v...)
        tot[1] = tot[1] + v[1]; tot[2] = tot[2] + v[2]; tot[3] = tot[3] + v[3]; tot[4] = tot[4] + v[4]
    end
    x("(1X,'           ----------  ----------  ----------  ----------')"); x("(12X,F7.1,5X,F7.1,5X,F7.1,4X,F8.1)", tot...)
    return
end

"The DEBUG lines of MPBGO (mpbgo.f:55): MPBON, the year of the epidemic, the cycles with an outbreak so far, and IY."
function _mpb_go_debug(s, m::MpbState, icyc::Int)
    n = _op_ncyc(s)
    rpt(s, "(/,'IN MPBGO:  ICYC= ',I5,' MPBON= ',I4,' MPBYR= ',I5/'  WORKIN= ',40L2)", icyc, m.mpbon, m.pop.yr, m.out.work[1:MAXCYC]...)
    rpt(s, "('IY =',T10,20I5,/,T10,20I5)", (cycle_year_at(s.control, i - 1) for i in 1:n)...)
    return
end
"COLMOD's DEBUG table (colmod.f:213-245): live and dead by class, rounded, a line for each year; then its last line."
function _mpb_col_debug(s, k, numyrs::Int)
    yr = cycle_year_at(s.control, Int(s.control.cycle)); id = rpad(String(s.plot.stand_id), 26); r(x) = trunc(Int, x + 0.5f0)
    for l in 1:numyrs
        v = Int[]
        for j in 3:8; push!(v, r(k.green[l, j]), r(k.dead[l, j])); end
        push!(v, r(k.green[l, 9] + k.green[l, 10]), r(k.dead[l, 9] + k.dead[l, 10]))
        rpt(s, "(I4,1X,A26,5X,16I5)", l + yr - 1, id, v..., sum(v[1:2:13]), sum(v[2:2:14]))
    end
    rptl(s, "EXIT COLMOD")
    return
end

"MPBOUT (mpbout.f): the outbreaks' tables, then the activity summary."
function mr_mpb!(s, m::MpbState)
    rpt_on(s) || return
    c = s.control; r = m.out
    mpb_head!(s, m)
    ins_w(s, r, m.debug, "(8('-'),' MOUNTAIN PINE BEETLE ACTIVITY SUMMARY ',8('-'),//,'----- CYCLE -----    PROBABILITY  WAS THERE AN OUTBREAK',/," *
          "'NUMBER      YEARS    OF OUTBREAK      IN THIS STAND',/,55('-'),/)")
    for i in 1:_op_ncyc(s)
        ins_w(s, r, m.debug, "(I3,I7,' -',I5,F15.5,13X,A3)", i, cycle_year_at(c, i - 1), cycle_year_at(c, i), r.prob[i], r.work[i] ? "YES" : " NO")
    end
    ins_w(s, r, m.debug, "()")
    _ins_copy!(s, r)
    return
end

# --- The epidemic's printer plot (ptsym.f, ptgrp.f, ptint.f, ptary.f, ptssc.f, ptscl.f, ptplt.f ENTRY PTOPT), as MPBMOD and MPLOTW use it --

"MPBMOD's plot (mpbmod.f label 15): attack, emergence, pioneers; surface killed, model and actual; beetles; sex ratio and, with several genotypes, P."
function mpb_plot(ng::Int)
    p = MpbPlot(nvar = ng == 1 ? 7 : 8)
    # variables sharing a scale, and its fixed limits; none: 0 to a round number above the largest value
    p.groups = [(1:2, nothing), (3:3, nothing), (4:4, nothing), (5:6, (0f0, 40f0)), (7:p.nvar, (0f0, 1f0))]
    return p
end

"PTINT (ptint.f): a point of the plot after `ninc - 1` points interpolated from the one before."
function pt_int!(p::MpbPlot, ninc::Int, x::Float32, new::Vector{Float32})
    if ninc > 1
        a = Float32(ninc); dif = (new .- p.old) ./ a; dx = (x - p.oldx) / a
        for _ in 1:ninc-1
            p.oldx = p.oldx + dx; p.old = p.old .+ dif
            push!(p.rows, (p.oldx, p.old))
        end
    end
    p.old = new; p.oldx = x
    push!(p.rows, (x, new))
    return
end

"PTBNO and PTSRG (ptbno.f, ptsrg.f): a round number at or above `x`."
function pt_round(x::Float32)::Float32
    p10 = 10f0; r = 0.1005f0 * abs(x)
    if r <= 10f0
        while true; p10 = p10 / 10f0; p10 > r || break; end
        p10 = 10f0 * p10
    else
        while true; p10 = 10f0 * p10; p10 <= r || break; end
    end
    b = 3.5f0 * p10 >= x ? 0.5f0 * p10 : p10
    return 4f0 * b >= x ? 4f0 * b : 8f0 * b >= x ? 8f0 * b : 12f0 * b
end

"MPLOTW (mpbdrv.f): the plot of the epidemic."
function mpb_plot_report!(s, m::MpbState)
    rpt_on(s) || return
    p = m.pop.plot; w(f, l...) = ins_w(s, m.out, m.debug, f, l...)
    mpb_head!(s, m)
    w("(/,T7,'** ATTACK, EMERGENCE & PIONEER DENSITIES (A,E,D),  SURFACE KILLED (*),  BEETLES PRODUCED (B), AND P **',/,T7," *
      "'    NOTE:  \$ SHOWS ACTUAL SURFACE KILLED DATA',/)")
    isempty(p.rows) && return
    mpb_point_file!(s, p)
    letter = p.letters; up = zeros(Float32, p.nvar)
    for (g, lim) in p.groups                                        # PTSSC
        hi = lim === nothing ? maximum(r[2][v] for r in p.rows, v in g) : lim[2]
        up[g] .= lim !== nothing ? hi : hi > 0f0 ? pt_round(hi) : 0f0
    end
    i = 1                                                           # PTSCL: neighbours with equal limits share a line
    while i <= p.nvar
        j = i; while j < p.nvar && up[j+1] == up[i]; j += 1; end
        e = up[i] != 0f0 && !(1f0 <= abs(up[i]) < 100000f0) ? "1PE10.3" : "0PF10.3"
        w("(1X,$e,4(15X,$e),1X,A)", (Float32(k) * (up[i] / 4f0) for k in 0:4)..., letter[i:j])
        i = j + 1
    end
    lctx = m.kw.incrs + 1; lct = 0
    for (n, (x, var)) in enumerate(p.rows)                          # PTPLT
        line = fill(' ', 101); same = String[]
        for v in 1:p.nvar
            k = trunc(Int, (up[v] != 0f0 ? var[v] / up[v] : 0f0) * 100f0 + 1.5f0)
            1 <= k <= 101 || continue
            if line[k] == ' '
                line[k] = letter[v]
            else
                q = findfirst(z -> z[1] == line[k], same)
                q === nothing ? push!(same, string(line[k], letter[v])) : (same[q] *= letter[v])
            end
        end
        lct -= 1; tail = join(same, ',')
        if lct <= 0 || n == length(p.rows)
            for k in 1:25:101; line[k] == ' ' && (line[k] = '+'); end
            for k in 3:2:101; line[k] == ' ' && (line[k] = '-'); end
            lct = lctx
            w("(1X,F6.0,A101,1X,A)", x, String(line), tail)
        else
            for k in 1:25:101; line[k] == ' ' && (line[k] = '.'); end
            w("(7X,A101,1X,A)", String(line), tail)
        end
    end
    return
end
