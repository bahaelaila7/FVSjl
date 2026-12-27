# The tables of the ECON extension (econ/eccalc.f): heading, economic analysis summary, harvest volume and gross value.
# writeTableHeaders (eccalc.f:1016-1047)
function mr_econ_head!(s, log::Bool)
    rpt_on(s) || return
    foreach(k -> gen_id!(s, k), (:ec_head, :ec_sum, :ec_log))
    ffmt(gen_open!(s, :ec_head), "(//,132('-'),/,50X,'FVS/ECON EXTENSION VERSION 1.0',/,'STAND ID: ',A26,2X,'MANAGEMENT CODE: ',A4,2X,A72,/,132('-'))",
         rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4), rpad(first(s.control.title, 72), 72))
    io = gen_open!(s, :ec_sum); println(io, "ECONOMIC ANALYSIS SUMMARY REPORT"); println(io, "-"^132)
    ffmt(io, "(T7,'INVEST',T14,'PRETEND',T22,'UNDISCNTED VALUE',T39,'  PRESENT VALUE',T89,'VALUE',T96,'VALUE',T103,'MRCH',T110,'MRCH',T117,'DISC')")
    ffmt(io, "(T7,'-MENT',T14,'MODE IS',T22,16('-'),T39,16('-'),T70,' B/C',T89,'OF',T96,'OF',T103,'CU FT',T110,'BD FT',T117,'RATE',T124,' SEV')")
    ffmt(io, "(T1,' YEAR',T7,'PERIOD',T14,'ACTIVE',T22,'   COST',T31,'REVENUE',T39,'   COST',T48,'REVENUE',T56,'  PNV',T63,'  IRR',T70,'RATIO',T76,'  RRR'," *
             "T82,'  SEV',T89,'FORST',T96,'TREES',T103,'HARV',T110,'HARV',T117,'GIVEN',T124,'GIVEN')")
    println(io, "-"^132)
    log && ffmt(gen_open!(s, :ec_log), "(//,'HARVEST VOLUME AND GROSS VALUE REPORT',/,115('-'))")
    return
end

function mr_econ_row!(s, r)
    (rpt_on(s) && gen_has(s, :ec_sum) && !s.econ.calc.no_output_tables) || return
    ni(x) = round(Int, x, RoundNearestTiesAway)
    i6(x) = x === nothing ? " "^6 : chomp(sprint(io -> ffmt(io, "(I6)", ni(x))))
    f6(x) = x === nothing ? " "^6 : chomp(sprint(io -> ffmt(io, "(F6.1)", x)))
    irr = r.irr === nothing ? " "^6 : r.irr > 50f0 ? " >50.0" : r.irr < 0f0 ? "  <0.0" : f6(r.irr)
    ffmt(gen_open!(s, :ec_sum), "(I5,T9,I4,T15,A3,T22,I7,T31,I7,T39,I7,T49,I6,T55,I6,T62,A6,T69,A6,T75,A6,T81,A6,T88,A6,T95,A6,T102,I6,T109,I6,T117,F4.1,T122,A6)",
         r.year, r.period, r.pretend, ni(r.cost_undisc), ni(r.rev_undisc), ni(r.cost_disc), ni(r.rev_disc), ni(r.pnv), irr, f6(r.bc), f6(r.rrr),
         i6(r.sev), i6(r.forest), i6(r.reprod), r.ft3, r.bf, r.rate, i6(r.given))
    return
end

mr_econ_pct!(s, year::Int) = gen_has(s, :ec_log) && ffmt(gen_open!(s, :ec_log), "(T2,'YEAR = ',I4,', PCT or Non-Commerial Harvest',/)", year)

function mr_econ_harvest!(s, year::Int, pretend::Bool, rows::Vector, totals::Vector{Float32})
    gen_has(s, :ec_log) || return
    io = gen_open!(s, :ec_log); ni(x) = round(Int, x, RoundNearestTiesAway)
    itoc(n) = n == -1 ? " "^7 : lpad(n, 7)
    rtoc(x) = x == -1f0 ? " "^5 : chomp(sprint(b -> ffmt(b, "(F5.1)", x)))
    ffmt(io, "(T2,'YEAR = ',I4,T13,' - PRETEND HARVEST: ',A3)", year, pretend ? "YES" : "NO ")
    ffmt(io, "(T12,'SMALL-END DIB',T30,'TREE DBH',T42,' TPA',T52,' TPA',T62,'TONS/',T70,'CU FT',T80,'CU FT',T89,'BD FT',T99,'BD FT',T109,'TOTAL')")
    ffmt(io, "(T2,'SPECIES',T13,'MIN',T21,'MAX',T28,'MIN',T36,'MAX',T42,'REMOVED',T52,'VALUE \$',T62,'ACRE',T70,'REMOVED',T80,'VALUE \$',T89,'REMOVED',T99,'VALUE \$',T109,'VALUE \$')")
    ffmt(io, "(T2,'-------',T12,'-------------',T27,'-------------',T42,'-------',T51,'--------',T61,'-------',T70,'-------',T79,'--------',T89,'-------',T98,'--------',T108,'--------')")
    for r in rows
        ffmt(io, "(T2,A3,T12,A5,T20,A5,T27,A5,T35,A5,T42,A7,T52,A7,T61,A7,T70,A7,T80,A7,T89,A7,T99,A7,T109,A7)", rpad(_jsp(s.coef, r.sp), 3),
             rtoc(r.min_dia), rtoc(r.max_dia), rtoc(r.min_dbh), rtoc(r.max_dbh), itoc(r.tpa_cut), itoc(r.tpa_value), itoc(r.tons), itoc(r.ft3_vol), itoc(r.ft3_value),
             itoc(r.bf_vol), itoc(r.bf_value), itoc(r.total))
    end
    ffmt(io, "(T42,'-------',T51,'--------',T61,'-------',T70,'-------',T79,'--------',T89,'-------',T98,'--------',T108,'--------')")
    ffmt(io, "(T4,'Totals',T42,A7,T52,A7,T61,A7,T70,A7,T80,A7,T89,A7,T99,A7,T109,A7)", (itoc(ni(x)) for x in totals)...,
         lpad(ni(max(0f0, totals[2]) + max(0f0, totals[5]) + max(0f0, totals[7])), 7))
    println(io)
    return
end
