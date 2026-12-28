# MISPRT's four tables of the main report (mistoe/misprt.f; BC metric/newmist/misprt.f). Formats without `1X,I5` and the
# carriage-control column GENPRT drops.
const _MIS_TITLE = "DWARF MISTLETOE INFECTION AND MORTALITY STATISTICS SUMMARY TABLE"

function _mis_head(s, key::Symbol, dmrmin::Float32, title::Tuple, rule2::Int, of::Tuple)
    gen_id!(s, key); io = gen_open!(s, key)
    println(io); println(io); println(io, "-"^124); println(io, title[1]); println(io, title[2]); println(io, "-"^rule2); println(io)
    ffmt(io, "('Stand ID: ',A26,3X,'Management Code: ',A4,3X,'Revision code: 991201')", rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4))
    println(io)
    ffmt(io, "('DMRs and DMIs calculated for trees with DBH >=',F4.1)", _metric_variant(s.variant) ? dmrmin * 2.54f0 : dmrmin)
    println(io, "MEAN DMR = Average dwarf mistletoe rating for", of[1]); println(io, "MEAN DMI = Average dwarf mistletoe rating for", of[2]); println(io)
    return io
end

function mr_mistletoe!(s, year::Int, rep, top4::Vector{Int}; lstart::Bool = false)
    m = _mrep(s); (m === nothing || !rpt_on(s)) && return
    foreach(k -> ppe_row_end!(s, k), (:dm1, :dm2, :dm3, :dm4))
    met = _metric_variant(s.variant); prt = met ? (s.mistletoe isa MistletoeState && s.mistletoe.prtmis) : s.control.mistprt_on
    ni(x) = round(Int, x, RoundNearestTiesAway)
    t(x) = met ? Float32(x) / 0.4046945f0 : Float32(x)
    b(x) = met ? Float32(x) * 0.2295643f0 : Float32(x)
    v(x) = met ? Float32(x) * 0.0699713f0 : Float32(x)
    cyc = lstart ? 0 : max(Int(s.control.cycle), 1); o = m.op; now = Int(o.cyc)       # MISPRT runs at the end of cycle ICYC (fvs.f:410), before the next OPCSET
    (cyc > 0 && now != cyc) && op_cset!(s, cyc)
    n = op_find!(s, 2007)                                       # MISTABLE
    on = get!(() -> falses(Int(nspecies(s.variant))), m.e, :mistbl)::BitVector
    host(sp) = _mis_host(s, sp) && any(i -> Int(s.trees.species[i]) == sp, 1:s.trees.n)
    for i in 1:n
        isp = unsafe_trunc(Int, op_get(s, i)[3][1]); m.e[:prttbl] = true
        lstart || op_done!(s, i, Int(s.control.cycle_year[max(Int(s.control.cycle), 1)]))
        for sp in (isp != 0 ? (isp:isp) : (i:length(on))); on[sp] = host(sp); end
    end
    (cyc > 0 && now != cyc) && op_cset!(s, now)
    if !mr_dbonly(s, "MISRPTS")
        ph = met ? "TPH" : "TPA"
        if !gen_has(s, :dm1)
            io = _mis_head(s, :dm1, rep.dmrmin, (" "^30 * _MIS_TITLE, " "^41 * "(BY SPECIES; TOP 4 MOST INFECTED SPECIES)"), 124,
                           (" all trees of that species.", " infected-only trees of that species."))
            ffmt(io, "(41X,'$ph INFECTED',7X,'$ph MORTALITY',9X,'% $ph',11X,'% $ph',8X,'COMPOSITION')")
            ffmt(io, "('YEAR',4X,'MEAN DMR',8X,'MEAN DMI',11X,'WITH DM',13X,'FROM DM',11X,'INFECTED',7X,'MORTALITY',4X,'OF STAND (%$ph)')")
            ffmt(io, "('----',1X,2(15('-'),1X),2(19('-'),1X),2(15('-'),1X),15('-'))")
            csp = [sp == 0 ? "**" : _nsp2(s, sp) for sp in top4]
            ffmt(io, "(4X,9(2X,A),7(3X,A),1X,12(2X,A))", (csp for _ in 1:7)...)
            ffmt(io, "(4X,8(1X,3('-')),8(1X,4('-')),12(1X,3('-')))")
            io = _mis_head(s, :dm2, rep.dmrmin, (" "^24 * _MIS_TITLE, " "^42 * "(STAND COMPOSITE; PER $(met ? "HA" : "ACRE"))"), 112,
                           ((met ? "  all" : " all") * " trees in the stand." * " "^14 * "* --WARNING-- Calculation may", " infected-only trees in the stand." * " "^9 * "include nonhost species."))
            ffmt(io, "(15X,'START OF CYCLE',8X,'DM INFECTION',9X,'DM MORTALITY')")
            ffmt(io, "(10X,3(3X,18('-')),31X,'*')")
            ffmt(io, "(9X,3(4X,'TREES',3X,'BA',4X,'VOL'),4X,2('%$ph',2X,'%VOL',3X),'MEAN',2X,'MEAN')")
            ffmt(io, "('YEAR',3X,'AGE',3X,3($(met ? "' /HA ',2X,'SQ M',2X,'CU  M'" : "'/ACRE',2X,'SQFT',2X,'CU FT'"),3X),1X,2('INF',3X),2('MORT',2X),2X,'DMR',3X,'DMI')")
            ffmt(io, "('----',3X,'---',3X,3('-----',2X,'----',2X,'-----',3X),3('----',2X,'----',3X))")
            if prt
                io = _mis_head(s, :dm3, rep.dmrmin, (" "^28 * _MIS_TITLE, " "^46 * "(BY $(met ? "5 CM" : "2 INCH") DIAMETER CLASSES)"), 120,
                               (" all trees of that diameter class.", " infected-only trees of that diameter class."))
                ffmt(io, "('YEAR',51X,'$(met ? "5 CM" : "2 INCH") DIAMETER CLASSES')"); ffmt(io, "('----',9X,107('-'))")
                ffmt(io, met ? "(14X,'  0-5cm',4X,' 5-10cm',4X,'10-15cm',4X,'15-20cm',4X,'20-25cm',4X,'25-30cm',4X,'30-35cm',4X,'35-40cm',4X,'40-45cm',4X,' 45+ cm')" :
                               "(14X,'0-2.9\"',5X,'3-4.9\"',5X,'5-6.9\"',5X,'7-8.9\"',5X,'9-10.9\"',3X,'11-12.9\"',3X,'13-14.9\"',3X,'15-16.9\"',3X,'17-18.9\"',4X,'19  +\"')")
                ffmt(io, "(13X,10(8('-'),3X))")
            end
        end
        sp4 = Dict(x.sp => x for x in rep.species)
        g(f) = [sp == 0 ? 0f0 : Float32(getproperty(sp4[sp], f)) for sp in top4]
        ffmt(gen_open!(s, :dm1), "(I4,8(1X,F3.1),8(1X,I4),12(1X,I3))", year, g(:mean_dmr), g(:mean_dmi), ni.(t.(g(:inf_tpa))), ni.(t.(g(:mort_tpa))),
             ni.(g(:inf_pct)), ni.(g(:mort_pct)), ni.(g(:comp_pct)))
        st = rep.stand
        ffmt(gen_open!(s, :dm2), "(I4,3X,I3,3(3X,I5,2X,I4,2X,I5),2(3X,I4,2X,I4),4X,F3.1,3X,F3.1)", year, rep.nage, ni(t(st.sttpat)), ni(b(st.ba)), ni(v(st.stvol)),
             ni(t(st.sttpai)), ni(b(st.stbai)), ni(v(st.stvoli)), ni(t(st.sttpam)), ni(b(st.stbam)), ni(v(st.stvolm)), ni(st.stpit), ni(st.stpiv), ni(st.stpmt), ni(st.stpmv),
             st.stdmr, st.stdmi)
        if prt && gen_has(s, :dm3)
            io = gen_open!(s, :dm3); dc = rep.dbhclass; println(io, lpad(year, 4))
            for (lab, x) in ((ph, t.(dc.dctpa)), ("INF", t.(dc.dcinf)), ("MRT", t.(dc.dcmrt))); ffmt(io, "(7X,A3,10(4X,F7.1))", lab, x); end
            for (lab, x) in (("DMR", dc.dcdmr), ("DMI", dc.dcdmi)); ffmt(io, "(7X,A3,10(8X,F3.1))", lab, x); end
        end
    end
    get(m.e, :prttbl, false)::Bool && _mis_detail!(s, year, rep, on, t)
    return
end
"MISFIT: the species that can carry dwarf mistletoe."
_mis_host(s, sp::Int) = (f = first(_mis_tables(s.variant)); sp <= length(f) && f[sp] != 0)

# The detail table by species and DBH class (IMOUT4).
function _mis_detail!(s, year::Int, rep, on::BitVector, t)
    met = _metric_variant(s.variant)
    if !gen_has(s, :dm4)
        gen_id!(s, :dm4); io = gen_open!(s, :dm4)
        println(io); println(io); println(io, "-"^124); println(io, " "^25, "DWARF MISTLETOE INFECTION AND MORTALITY STATISTICS DETAIL TABLE")
        println(io, " "^32, "(BY SPECIES, BY $(met ? "5 CM" : "2 INCH") DIAMETER CLASS, BY CYCLE)"); println(io, "-"^114); println(io)
        ffmt(io, "('Stand ID: ',A26,3X,'Management Code: ',A4,3X,'Revision code: 991201')", rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4))
        println(io)
        ffmt(io, "('DMRs and DMIs calculated for trees with DBH >=',F4.1)", met ? rep.dmrmin * 2.54f0 : rep.dmrmin)
        println(io, "MEAN DMR = Average DM rating for all trees of that species/DBH class.")
        println(io, "MEAN DMI = Average DM rating for infected-only trees of that species/DBH class."); println(io)
    end
    io = gen_open!(s, :dm4); tr = s.trees; tot = rep.sptot
    for sp in 1:length(on)
        (on[sp] && tot.tpai[sp] > 0f0) || continue
        c = zeros(Float32, 8, 20)                                       # TPA, INF, 0, 1-2, 3-4, 5-6, MRT, SUM
        for i in 1:tr.n
            Int(tr.species[i]) == sp || continue
            d = tr.dbh[i]; iv = met ? trunc(Int, d * 2.54f0) : trunc(Int, d); k = met ? clamp(iv ÷ 5 + iv % 5, 1, 20) : clamp(iv ÷ 2 + iv % 2, 1, 20)
            p = tr.tpa[i]; r = Int(tr.dmr[i]); c[1, k] += p; c[7, k] += rep.dmm[i]
            if r > 0 && d >= rep.dmrmin
                c[2, k] += p; c[8, k] += Float32(r) * p; r <= 6 && (c[3 + (r + 1) ÷ 2, k] += p)
            else
                c[3, k] += p
            end
        end
        println(io, "Year:    ", lpad(year, 4)); println(io, "Species:   ", _nsp2(s, sp)); println(io)
        ffmt(io, met ? "(8X,7(5X,'TREES/HA'),1X,2(3X,'MEAN'))" : "(9X,7(3X,'TREES/ACRE'),2(3X,'MEAN'))")
        ffmt(io, "('DBH CLASS',6X,'TOTAL',6X,'INFECTED',4X,'UNINFECTED',5X,'DMR 1-2',6X,'DMR 3-4',6X,'DMR 5-6',5X,'MORTALITY',4X,'DMR',4X,'DMI')")
        ffmt(io, "(9('-'),7(3X,10('-')),2(3X,4('-')))")
        for k in 1:20
            few = c[2, k] < 0.05f0
            ffmt(io, "(A9,7(6X,F7.1),2(4X,F3.1))", _mis_class(k, met), (t(c[j, k]) for j in 1:7)..., few || c[1, k] == 0f0 ? 0f0 : c[8, k] / c[1, k],
                 few ? 0f0 : c[8, k] / c[2, k])
        end
        ffmt(io, "(9('-'),7(3X,10('-')),2(3X,4('-')))")
        sm(j) = (x = 0f0; for k in 1:20; x += c[j, k]; end; x)
        ffmt(io, "(' SUM/AVG ',7(6X,F7.1),2(4X,F3.1))", t(tot.tpat[sp]), t(tot.tpai[sp]), t(sm(3)), t(sm(4)), t(sm(5)), t(sm(6)), t(tot.tpam[sp]),
             tot.tpax[sp] != 0f0 ? tot.dmrs[sp] / tot.tpax[sp] : 0f0, tot.dmrs[sp] / tot.tpai[sp])
        println(io)
    end
    return
end
_mis_class(k::Int, met::Bool) = met ? (k == 20 ? " 95+  cm " : lpad(5k - 5, 3) * "-" * lpad(5k, 2) * "cm ") :
    k == 1 ? " 0- 2.9\" " : k == 20 ? "39+    \" " : lpad(2k - 1, 2) * "-" * lpad(2k, 2) * ".9\" "
