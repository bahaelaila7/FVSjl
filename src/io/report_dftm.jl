# The reports of the tussock moth model (dftm/): the option table of TMOPS (dftmin.f), the class table of each outbreak (tmcoup.f) and the
# outbreak summary TMOUT appends to the main report. FVS collects them on unit JODFTM and copies that into the report at the end; with the
# keyword DEBUG it writes them into the report as they arise, and more (`d.tmdebu`). DEBUTREE's list of the trees goes the same way, PUNCH's
# input of DFTMOD to the unit of the card.

"`WRITE(JODFTM,fmt) list`."
function _dftm_w(s, d::DftmState, fmt::String, list...)
    rpt_on(s) || return
    d.tmdebu ? rpt(s, fmt, list...) : ffmt(d.out.io, fmt, list...)
    return
end
"The same, and into the file of DFTMECHO."
function _dftm_wf(s, d::DftmState, fmt::String, list...)
    _dftm_w(s, d, fmt, list...)
    d.out.xio === nothing || ffmt(d.out.xio, fmt, list...)
    return
end

"TMCOUP's DEBUG lines (tmcoup.f:224): the trees per acre of the hosts, as DFTMGO found them, and PROB."
function _dftm_cup_debug(s, d::DftmState, prob::Vector{Float32})
    rpt(s, "(//, 9('*'),'  TMCOUP . . .',/,'CNTDF = ',F10.4,' CNTGF = ',F10.4)", d.cnt...)
    rpt(s, "('PROB . . .'//)"); rpt(s, "(10F13.3)", prob...)
    return
end
"TMCOUP's dump of the classes before DFTMOD (tmcoup.f:409): the records in IPT (IND1, the hosts as GARBEL sorted them), the first and last of each class."
function _dftm_class_debug(s, d::DftmState, df::Vector{Int}, gf::Vector{Int}, recs, iz6, z4, z2, z3, x5, x6, eggs)
    ipt = Int[s.scratch.idx1[k] for k in 1:s.trees.n]; isct = s.control.sp_count_tab; isc = Int[]
    for (v, sp) in ((df, Int(d.idfcod)), (gf, Int(d.igfcod))); isempty(v) || (ipt[isct[sp, 1]:isct[sp, 2]] = v); end
    for (h, sp) in ((1, Int(d.idfcod)), (2, Int(d.igfcod)))
        k = Int(isct[sp, 1]); for i in eachindex(recs); iz6[i] == h || continue; push!(isc, k, k + length(recs[i]) - 1); k += length(recs[i]); end
    end
    rpt(s, "(//,'IPT . . .',//,135(10I13,/))", ipt...); rpt(s, "(//,'CLASS SECTOR POINTERS (ISC) . . .',//,10(10I13,/))", isc...)
    rpt(s, "(//,'IFIN= ',I6,'  NUMBER ACTUAL CLASSES (NACLAS)=',2I9,/,'DUMP OF COMMON AREA ''ICON''. . . ',//,T9,'IZ6',10X,'Z4',11X,'Z5',11X,'Z2'," *
           "11X,'Z3',11X,'X5',11X,'X6',11X,'X7',6X,'JCLASS',/,5X,'SPECIES       PROB  BIOMAS/TREE       PCNEWF',7X,'FBIOMS     NEW BMAS     " *
           "OLD BMAS',9X,'EGGS',/)", length(recs), d.naclas...)
    for i in eachindex(recs); rpt(s, "(1X,I10,7F13.3,I10)", iz6[i], z4[i], 1f0, z2[i], z3[i], x5[i], x6[i], eggs[i], i); end
    return
end

"TMOPS' table of options (dftmin.f), after TMSCHD."
function dftm_option_table!(s, d::DftmState)
    d.itmrep < 2 && return
    w(n, l...) = _dftm_w(s, d, _XF[:dftmin][n], (i == 1 && x isa String ? rpad(x, 8) : x for (i, x) in enumerate(l))...)
    w(1)
    d.lpunch && w(131, "PUNCH", d.jotmdk)
    d.ldf || w(2, "NODFRUN"); d.lgf || w(2, "NOGFRUN")
    d.itmsch == 1 ? w(118, "MANSCHED") : w(117, "RANSCHED", d.tmwait, d.tmevnt, d.tmpast)
    d.itmeth == 1 ? w(224, "MANSTART") : d.itmeth == 2 ? w(2, "CRTSTART") : w(226, "RANSTART")
    w(230, "PROBMETH"); w(5233 + Int(d.iprbmt)); w(241, d.prbscl)
    if d.iprbmt != 1 && d.topo > 2f0
        w(147); d.topo = 2f0
    end
    w(150, "TOPO", d.topo); w(155, "ASHDEPTH", d.tmashd)
    for (isp, sp) in enumerate((" (DF", " (GF"))
        d.iegtyp == 2 ? w(2230, "DETLARVA", isp, sp, (isp == 1 ? d.dfegg : d.gfegg)...) :
                        w(2130, "RANLARVA", isp, sp, (isp == 1 ? d.dfregg : d.gfregg)...)
    end
    w(214 + Int(d.ibmtyp), "BIOMASS")
    if d.ibmtyp == 1                                                   # FORMAT 220 puts the first mean into its A3
        w(220, "DFBIOMAS", d.dffbio..., d.dfpnew...); w(220, "GFBIOMAS", d.gffbio..., d.gfpnew...)
    end
    w(134, "NUMCLASS", d.nclas..., d.tmpn1); w(135, "WEIGHT", d.weight...)
    w(144, "REDIST", d.b0[62])
    d.lnpv2 && w(170, "NPV2", view(d.b0, 9:12)...); d.lnpv3 && w(170, "NPV3", view(d.b0, 15:18)...)
    d.itmslv > 0 && w(180, "SALVAGE", d.tmdefl)
    d.ltmprm && w(190, "TMPARMS"); d.lchem && w(190, "CHEMICAL")
    d.lransd && w(250, "RANNSEED", d.rseed)
    w(4)
    return
end

"The head of an outbreak's report (tmcoup.f FORMATs 10, 20, 30, 35)."
function dftm_outbreak_head!(s, d::DftmState, icyc::Int)
    c = s.control; y1 = cycle_year_at(c, icyc - 1); y2 = cycle_year_at(c, icyc)
    _dftm_w(s, d, "(//,19('-'),'  DFTM DEFOLIATION STATISTICS FOR STAND ',A26,'; MANAGEMENT ID= ',A4,2X,23('-')/)",
            rpad(String(s.plot.stand_id), 26), rpad(String(s.plot.mgmt_id), 4))
    y2 - y1 == 5 || _dftm_w(s, d, "(/,'***** WARNING:  THE CALCULATIONS OF TUSSOCK MOTH IMPACT ON TREE GROWTH ASSUME THAT A 5 YEAR'," *
                               "' PROJECTION CYCLE IS BEING USED.',/,T17,'YOU ARE USING A ',I2,' YEAR CYCLE.')", y2 - y1)
    _dftm_w(s, d, "('THE FIRST YEAR OF THIS SIMULATED TUSSOCK MOTH OUTBREAK IS YEAR ',I5,'.  IT IS BEING SIMULATED',/,'AS PART OF CYCLE',I3," *
            "' WHICH REPRESENTS YEARS',I5,' TO',I5,' IN THIS STANDS DEVELOPMENT.')", d.tmyrs[icyc], icyc, y1, y2)
    d.out.xio === nothing || ffmt(d.out.xio, "(I4)", d.tmyrs[icyc])
    return
end

function dftm_class_head!(s, d::DftmState)
    d.itmrep > 1 || return
    _dftm_w(s, d, "(//44('-'),'  SUMMARY OF TREE CLASS CHARACTERISTICS  ',46('-')//23('-'),' BEFORE OUTBREAK ',30('-'),2X,22('-')," *
        "' AFTER OUTBREAK ',21('-')/T48,'MIDCROWN SAMPLE BRANCH',T74,'PRECENTAGE',T95,'--- 5 YEAR CHANGE IN: ---'/T14,'RECORDS',T48,23('-')," *
        "3X,'DEFOLIATION    FIVE   DIAMETER',7X,'HEIGHT',6X,'AMOUNT OF'/'TREE',T14,'PER',4X,'TREES',T42,'LIVE   PERCENT  FOLIAGE FIRST',T73," *
        "13('-'),'   YEAR  ',10('-'),3X,12('-'),'   TOP-KILL'/'CLASS  HOST  TREE   PER    DBH  HEIGHT  CROWN    NEW    BIOMASS INSTAR  BRANCH '," *
        "'  TREE   MORT  NET   LOSS    NET    LOSS  ',10('-')/'NO.    SPP.  CLASS  ACRE   (IN)   (FT)  RATIO  FOLIAGE  (GRAMS) LARVAE    (%)'," *
        "'    (%)    RATE  (IN)  (IN)    (FT)   (FT)  (FT)   (%)'/70('-'),2X,59('-'))")
    return
end

const _DFTM_ROW = "F7.1,2F7.1,F7.2,F9.1,F8.1,F7.1,F9.2,F7.2,F7.3,2F6.2,F8.2,F7.2,2F6.1)"
_dftm_hosts(s, d) = (d.idfcod == 0 ? "--" : rpad(first(s.coef.code_alpha[Int(d.idfcod)], 2), 2), rpad(first(s.coef.code_alpha[Int(d.igfcod)], 2), 2))

"""
Class `i` of an outbreak: `a` holds Σ PROB × (DBH, HT, crown ratio, DG, HTG, DG loss, HTG loss, top-kill share, top-kill, crown base).
Its line, and the sums of its host (column 1 or 2) and of both (3) for `dftm_host_rows!`.
"""
function dftm_class_row!(s, d::DftmState, sums, i::Int, iz6, nrec::Int, z4::Float32, z2::Float32, z3::Float32, eggs::Float32, dpmax::Float32,
                         def::Float32, prmort::Float32, a::Vector{Float32})
    (d.itmrep > 1 && (rpt_on(s) || d.out.xio !== nothing)) || return
    for k in (Int(iz6[i]), 3)
        for j in 1:10; sums[j, k] = sums[j, k] + a[j]; end
        sums[11, k] = sums[11, k] + Float32(nrec); sums[12, k] = sums[12, k] + z4
        for (j, x) in zip(13:18, (z2, z3, eggs, dpmax, def, prmort)); sums[j, k] = sums[j, k] + x * z4; end
    end
    (i > 1 && iz6[i] != iz6[i-1]) && _dftm_w(s, d, "()")
    m = a ./ z4
    _dftm_wf(s, d, "(I4,4X,A2,I7," * _DFTM_ROW, i, _dftm_hosts(s, d)[iz6[i]], nrec, z4, m[1], m[2], m[3], z2, z3, eggs, dpmax, def, prmort,
             m[4], m[6], m[5], m[7], m[9], 100.0f0 * a[8] / z4)
    return
end

"The averages by host after the last class."
function dftm_host_rows!(s, d::DftmState, sums)
    (d.itmrep > 1 && (rpt_on(s) || d.out.xio !== nothing)) || return
    _dftm_wf(s, d, "()")
    (a, b) = d.naclas; names = (_dftm_hosts(s, d)..., "HOST")
    for (k, on, n) in ((1, d.ldf, a), (2, d.lgf, b), (3, d.ldf && d.lgf, a + b))
        on || continue
        t = sums[12, k]; m = sums[:, k] ./ t
        _dftm_wf(s, d, "('AVERAGE ',A4,F5.1," * _DFTM_ROW, rpad(names[k], 4), sums[11, k] / Float32(n), t / Float32(n), m[1], m[2], m[3], m[13],
                 m[14], m[15], m[16], m[17], m[18], m[4], m[6], m[5], m[7], m[9], m[8] * 100.0f0)
    end
    d.out.xio === nothing || ffmt(d.out.xio, "()")
    return
end

"TMOUT (tmout.f): the collected reports and the outbreak summary, at the end of the main report."
function mr_dftm!(s, d::DftmState)
    (rpt_on(s) && !d.tmdebu && d.itmrep != 0) || return
    io = _mrep(s).out; id = rpad(String(s.plot.stand_id), 26); c = s.control
    ffmt(io, "(' * PRE-RELEASE *  DOUGLAS-FIR TUSSOCK MOTH IN DOUGLAS-FIR AND GRAND FIR:  DFTM VERSION 3.1;  PROGNOSIS (INLAND EMPIRE) 4.0'//" *
             "T19,' STAND ID= ',A26,'; MANAGEMENT ID= ',A4/)", id, rpad(String(s.plot.mgmt_id), 4))
    if d.itmrep != 1
        for l in eachline(IOBuffer(take!(d.out.io))); ffmt(io, "(A132)", rpad(first(l, 132), 132)); end
    end
    ffmt(io, "(/22('-'),' DFTM OUTBREAK SUMMARY TABLE  ',25('-'),/,'STAND ID = ',A26,//,'------ CYCLE ------',8X,'YEAR OF',T46,'CONDITIONAL',T67," *
             "'WAS THERE AN'/'NUMBER',T15,'YEARS',5X,'REGIONAL DFTM',T46,'PROBABILITY',10X,'OUTBREAK IN'/T28,'OUTBREAK',7X," *
             "'OF STAND OUTBREAK         STAND?'/79('-')/)", id)
    for i in 1:Int(c.ncycle_eff)
        y = (i, cycle_year_at(c, i - 1), cycle_year_at(c, i)); was = d.tmwork[i] ? "YES" : "NO "
        d.tmyrs[i] == 0 ? ffmt(io, "(I3,I9,' -',I5,T45,F10.3,T71,A3)", y..., d.tmprb[i], was) :
                          ffmt(io, "(I3,I9,' -',I5,I14,T45,F10.3,T71,A3)", y..., d.tmyrs[i], d.tmprb[i], was)
    end
    return
end

"DEBUTREE: the head of TMBMAS' list (tmbmas.f FORMATs 610 and 630) ..."
dftm_dump_head!(s, d::DftmState, m::Int, n::Int) = !d.tmdtre ? nothing : m == 2 ?
    _dftm_w(s, d, "(//' DUMP FROM TMBMAS:  ITRN=',I4//'    I   IS  SLOPE    ASPECT        BA       TPROB  RELDEN       DBH        HT        DG        CR" *
                  "       PCT    FBIOMS    PCNEWF ISP'/)", n) :
    _dftm_w(s, d, "(//' DUMP FROM TMBMAS(IBMTYP=',I4,';ITRN=',I4,'):'//'    I   IS  ISP       DBH       PCT    FBIOMS    FERROR    PCNEWF    PERROR'/)", m, n)
"... a line of it: place in the list, record, species and biomass with its random parts (FORMAT 640) ..."
function dftm_dump_row!(s, d::DftmState, i::Int, is::Int, ik::Int, ferror::Float32, perror::Float32)
    d.tmdtre || return
    t = s.trees
    _dftm_w(s, d, "(3I5,6F10.3)", i, is, t.species[ik], t.dbh[ik], t.crown_ratio[ik], d.fbioms[is], ferror, d.pcnewf[is], perror)
    return
end
"... and every record after the outbreak, the hosts in the order of their classes (tmcoup.f FORMATs 470, 480)."
function dftm_dump_trees!(s, d::DftmState, df::Vector{Int}, gf::Vector{Int}, prob::Vector{Float32}, wk2::Vector{Float32})
    d.tmdtre || return
    t = s.trees; ipt = Int[Int(s.scratch.idx1[k]) for k in 1:Int(t.n)]
    for (sp, l) in ((Int(d.idfcod), df), (Int(d.igfcod), gf)); isempty(l) || copyto!(ipt, Int(s.control.sp_count_tab[sp, 1]), l, 1, length(l)); end
    _dftm_w(s, d, "('DUMP OF INDIVIDUAL TREE RECORDS:'//,'  IPT IMC SPECIES',5X,'WK2',8X,'PROB',11X,'HT',10X,'HTG',10X,'DBH',11X,'DG',4X,'ICR',4X,'NORMHT',4X," *
                  "'ITRUNC KUTKOD',//)")
    for i in ipt
        _dftm_w(s, d, "(I5,2I4,6F13.3,I4,2I10,I3)", i, t.mort_code[i], t.species[i], wk2[i], prob[i], t.height[i], t.ht_growth[i], t.dbh[i], t.diam_growth[i],
                t.crown_pct[i], t.norm_ht[i], t.trunc[i], t.cut_code[i])
    end
    return
end

"PUNCH: the classes and the parameters DFTMOD starts from (tmcoup.f FORMATs 230, 250; dftmod.f 65, 66)."
function dftm_punch!(s, d::DftmState, g::DftmInteg)
    d.lpunch || return
    w(f, l...) = unit_w!(s, d.jotmdk, f, l...); id = rpad(String(s.plot.stand_id), 26)
    w("('LIST OF INPUT TO DFTMOD:')")
    for i in 1:g.n; w("(I2,7F9.4,I3,4X,A4,1X,A26)", g.iz6[i], g.z4[i], g.z5[i], g.z2[i], g.z3[i], g.x5[i], g.x6[i], g.x7[i], i, id); end
    w("(' LIST OF DFTMOD PARAMETERS:')")
    g.b0[57] = Float32(g.n)                                            # ICOUNT
    w("(6F12.7)", g.b0, g.r0, view(g.b1, 1:30))
    return
end
