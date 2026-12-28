# The snag list of the fire model (FMIN SNAGOUT; fire/base/fmsout.f, metric/fire/base/fmsout.f), a text file of its own.

"""
    mr_snag_list!(s, year, detail)

FMSOUT's text for one year inside the SNAGOUT window: the headings once (LSHEAD, field 5 of SNAGOUT), then a line for each year of death, species
and diameter class of `snag_detail`. Nothing when SNAGOUDB asked for the table alone (fmsout.f:210).
"""
function mr_snag_list!(s, year::Integer, detail)
    (rpt_on(s) && !mr_dbonly(s, "SNAGOUDB")) || return
    e = _mrep(s).e; met = _metric_variant(s.variant); io = IOBuffer(); rule = " " * "-"^76
    if pop!(e, :snag_head, false)
        println(io, " ESTIMATED SNAG CHARACTERISTICS (BASED ON STOCKABLE AREA), STAND ID=", rpad(first(strip(s.plot.stand_id), 26), 26)); println(io, rule)
        println(io, " "^13, "DEATH CURR HEIGHT CURR VOLUME ", met ? "(M3)           DENSITY (SNAGS/HA)   " : "(FT3)         DENSITY (SNAGS/ACRE)  ")
        println(io, " "^9, "DBH  DBH  ----", met ? " (M)" : "(FT)", "--- ", "-"^17, " YEAR ", "-"^23)
        println(io, " YEAR SP  CL  ", met ? "(CM)" : "(IN)", "  HARD  SOFT  HARD  SOFT TOTAL DIED   HARD    SOFT    TOTAL"); println(io, rule)
    end
    for r in detail
        d, hh, hs, vh, vs, dh, ds = Float32.((r.death_dbh, r.hth, r.hts, r.vh, r.vs, r.dh, r.ds))
        met && ((d, hh, hs, vh, vs, dh, ds) = (d * 2.54f0, hh * 0.3048f0, hs * 0.3048f0, vh * 0.028317f0, vs * 0.028317f0, dh / 0.4046945f0, ds / 0.4046945f0))
        ffmt(io, "(1X,I4,1X,A2,1X,I3,1X,3(F5.1,1X),3(I5,1X),I4,1X,3(F7.2,1X))", Int(year), rpad(_jsp(s.coef, r.sp), 2), Int(r.jcl), d, hh, hs,
             unsafe_trunc(Int32, vh), unsafe_trunc(Int32, vs), unsafe_trunc(Int32, vh + vs), Int(r.yrdied), dh, ds, dh + ds)
    end
    push!(get!(() -> Tuple{Int,String}[], e, :snag_list), (get(e, :snag_unit, 35), String(take!(io))))
    return
end

"""
The snag lists of a stand go to the file an OPEN card gave their unit, else to <keyword file>.sng. FMSOUT closes the unit after every year
(fmsout.f:263), so an OPEN card's file gets one year only and openIfClosed (base/filopn.f:279) appends the next ones to <keyword file>.sng.
"""
function snag_list_files!(s, reader, write_unit)
    rpt_on(s) || return
    for (unit, txt) in pop!(_mrep(s).e, :snag_list, ())
        f = pop!(reader.kr.units, unit, nothing)
        write_unit(something(f, reader.base * ".sng"), txt)
        f === nothing || push!(reader.kr.closed, f)
    end
    return
end
