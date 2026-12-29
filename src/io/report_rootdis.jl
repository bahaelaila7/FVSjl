# The part of the main report the root disease model writes itself.

"RDTOUT comes before CRATET (fvs.f:169, :207), whose calibration report the port starts before its root disease set-up: note the place."
mr_rdtout_place!(s::StandState) = (rpt_on(s) && s.root_disease !== nothing && (_mrep(s).e[:rdtout] = position(_mrep(s).out)); nothing)

"""
    mr_rdtout!(s)

FVS `RDTOUT` (rd/rdtout.f, from RDMN1(1), fvs.f:169): the disease information read with the keywords and the tree list. With RRTREIN the
records RDDAM found in the disease patches (RINNF, RINUF, RISTU: `iprfl` 1-3, 5, 4), and always the infected stumps of STREAD and
the tree list by size class (PROBDA of step 1, here still the list `stread_pend`).
"""
function mr_rdtout!(s::StandState)
    rpt_on(s) || return nothing
    rd = s.root_disease; t = s.trees; mc = _metric_variant(s.variant)
    out = _mrep(s).out; b = take!(out); at = get(_mrep(s).e, :rdtout, length(b)); write(out, view(b, 1:at))
    line() = rpt(s, "(/,130('-'))")
    line(); rpt(s, "(/,42X,'SUMMARY OF DISEASE INFORMATION READ IN ON',' INPUT')"); line()
    for idi in Int(rd.minrr):Int(rd.maxrr)
        rpt(s, "(/,11X,'DISEASE TYPE: ',A1)", ("P", "S", "A", "W")[idi])
        if rd.rrtinv
            n = zeros(Float32, 5)
            for i in 1:length(rd.iprfl)
                f = Int(rd.iprfl[i]); f == 0 && continue
                (rd.maxrr < 3 ? Int(rd.idityp[Int(rd.irtspc[t.species[i]])]) : Int(rd.maxrr)) == idi && (n[f] += 1f0)
            end
            rpt(s, "(11X,'NUMBER OF INFECTED TREE RECORDS IN ','DISEASE PATCHES=  ',F6.0/11X,'NUMBER OF UNINFECTED TREE RECORDS IN '," *
                   "'DISEASE PATCHES=',F6.0/11X,'NUMBER OF INFECTED STUMP RECORDS IN ','DISEASE PATCHES= ',F6.0)", n[1] + n[2] + n[3], n[5], n[4])
        end
        rpt(s, "(/,11X,'        NUMBER OF INFECTED STUMPS         ')")
        rpt(s, "(/,11X,'SIZE CLASS      RESINOUS      NON-RESINOUS')")
        rpt(s, "(11X,'------------------------------------------')")
        p = zeros(Float32, 2, 5)
        for (id, is, isl, ist, den) in rd.stread_pend; id == idi && ist == 1 && (p[is, isl] = p[is, isl] + den); end
        lim(j) = _s2nint(mc ? rd.stcut[j] * 2.54f0 : rd.stcut[j])
        for j in 1:5
            j < 5 ? rpt(s, mc ? "(12X,I3,'-',I3,' CM',5X,F5.0,10X,F5.0)" : "(12X,I2,'-',I3,'\"',6X,F5.0,10X,F5.0)", lim(j), lim(j + 1), p[1, j], p[2, j]) :
                    rpt(s, mc ? "(12X,'   >',I3,' CM',5X,F5.0,10X,F5.0)" : "(12X,'  >',I3,'\"',6X,F5.0,10X,F5.0)", lim(j), p[1, j], p[2, j])
        end
    end
    line()
    write(out, view(b, at+1:length(b)))
    return nothing
end
