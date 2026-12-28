# =============================================================================
# r8vol.jl — NVEL's older Region-8 volumes, reached only through VOLEQNUM:
#   8g4 / 8g7 / 8g9 / 8g8 CLKEsss  R8CLARK (r8vol2.f): Clark's equations to a 4", 7" or 9" top, or the total-height "product 8" form
#   8ggDVEEsss                     R8VOL / R8VOL1 (r8vol.f, r8vol1.f): the D²H tables, on a region-9 forest
# The default 8g1CLKEsss numbers run R9CLARK (r8clark_vol.jl). TCuFt is 0 with these equations: nothing sets VOL(1).
# =============================================================================

const _R8_FOUR  = _load_clark_flat("r8clark_four.csv")          # SPCD, R, C, E, P, Q (r8vol2.f DATA)
const _R8_SEVEN = _load_clark_flat("r8clark_seven.csv")
const _R8_NINE  = _load_clark_flat("r8clark_nine.csv")
const _R8_DVEE_COEF = _load_clark_flat("r8dvee_coef.csv")       # r8clist.inc: model, B0-B8
const _R8_DVEE_EQS  = _load_clark_flat("r8dvee_eqs.csv")        # r8vlist.inc: area, SPCD, board / saw / pulp / topwood equation
const _R8_MHTS  = _load_clark_flat("r8_merch_height.csv")       # r8init.f S_SPEC, B1-B6

"The equation number runs R8CLARK (volinit.f:397: any top code but 1)."
@inline _r8_oldclark(eq::AbstractString) = ncodeunits(eq) >= 6 && codeunit(eq, 1) == UInt8('8') &&
    codeunit(eq, 3) != UInt8('1') && codeunit(eq, 4) == UInt8('C') && codeunit(eq, 5) == UInt8('L') && codeunit(eq, 6) == UInt8('K')

"TOTHT with THTFLAG=1 (r8vol2.f:742): height to the class top diameter `upperd`; 0 for a tree thinner than that top."
function _r8_height_to_top(co, spec::Int, d::Float32, tht::Float32, upperd::Float32)::Float32
    fclss = max(d * (co.A17 + co.B17 * (17.3f0 / tht)^2), 0f0)
    fclss = _r8_fcmin_adj(fclss, d, tht, co.spgrp, spec)
    fcdob = max((fclss - co.AFI) / co.BFI, fclss)
    up2 = upperd <= 4f0 ? 16f0 : upperd <= 7f0 ? 49f0 : 81f0
    d2 = d^2; d3 = d^3; f2 = fcdob^2
    up2 > d2 && return 0f0
    vo = fpow(1f0 - 4.5f0 / tht, co.Ro)
    wo = (co.Co + co.Eo / d3) / (1f0 - vo)
    xo = fpow(1f0 - 4.5f0 / tht, co.Po)
    yo = fpow(1f0 - 17.3f0 / tht, co.Po)
    zo = (d2 - f2) / (xo - yo)
    if up2 >= d2
        ht = tht * (1f0 - fpow((up2 / d2 - 1f0) / wo + vo, 1f0 / co.Ro))
    elseif up2 >= f2
        ht = tht * (1f0 - fpow(xo - (d2 - up2) / zo, 1f0 / co.Po))
    else
        ht = _r8_top_segment(co, tht, up2 / f2, up2 > (co.Bo * (co.Ao - 1f0)^2) * f2)
    end
    return ht < 4.5f0 ? 4.5f0 : ht
end

"The stem above 17.3 ft solved for a squared diameter ratio (r8vol2.f:858-863, 1441-1446)."
@inline function _r8_top_segment(co, tht::Float32, ratio::Float32, lower::Bool)::Float32
    im = lower ? 1f0 : 0f0
    qa = co.Bo + im * ((1f0 - co.Bo) / co.Ao^2)
    qb = -2f0 * co.Bo - (im * 2f0) * ((1f0 - co.Bo) / co.Ao)
    qc = co.Bo + (1f0 - co.Bo) * im - ratio
    return 17.3f0 + (tht - 17.3f0) * ((-qb - sqrt(qb^2 - 4f0 * qa * qc)) / (2f0 * qa))
end

"HT479's smallest form class (percent) for the 4-inch equations (r8vol2.f:1028-1090)."
function _r8_fcmin4(spgrp::Int, d::Float32, ht::Float32)::Int
    k = ht < 22.5f0 ? 1 : ht < 27.5f0 ? 2 : 3
    if spgrp == 100
        return (d < 5.5f0 ? (70, 75, 80) : d < 6.5f0 ? (66, 70, 74) : d < 7.5f0 ? (64, 67, 72) : d < 8.5f0 ? (60, 67, 69) : (59, 67, 69))[k]
    elseif spgrp == 300
        return (d < 5.5f0 ? (74, 76, 76) : d < 6.5f0 ? (65, 69, 74) : d < 7.5f0 ? (61, 65, 68) : (60, 62, 68))[k]
    end
    return (d < 5.5f0 ? (71, 72, 76) : d < 6.5f0 ? (68, 71, 74) : (63, 67, 70))[k]
end

"TAPVOL (r8vol2.f:1155) with HT = HT2: cubic feet from the stump to the class top at `ht`."
function _r8_tapvol(t, dib::Float32, fclss::Float32, fixdi::Float32, ht::Float32, lower::Float32)::Float32
    R, C, E, P, Q = t
    dib2 = dib^2; f2 = fclss^2
    pw(x, p) = x < 0.01f0 ? 0f0 : fpow(x, p)
    v = pw(1f0 - 4.5f0 / ht, R)
    w = (C + E / dib^3) / (1f0 - v)
    x = pw(1f0 - 4.5f0 / ht, P)
    y = pw(1f0 - 17.3f0 / ht, P)
    z = (dib2 - f2) / (x - y)
    tt = dib2 - z * x
    g = pw(1f0 - 17.3f0 / ht, Q)
    capr = g == 0f0 ? 0f0 : (f2 - fixdi^2) / g
    n = f2 - capr * g
    term(h, p) = (q = 1f0 - h / ht; q < 0.01f0 ? 0f0 : fpow(q, p) * (ht - h))
    u1 = min(4.5f0, ht); u2 = min(17.3f0, ht)
    s = dib2 * ((1f0 - v * w) * (u1 - lower) + w * (term(lower, R) - term(u1, R)) / (R + 1f0))
    s += tt * (u2 - 4.5f0) + z * (term(4.5f0, P) - term(u2, P)) / (P + 1f0)
    ht > 17.3f0 && (s += n * (ht - 17.3f0) + capr * (term(17.3f0, Q) - term(ht, Q)) / (Q + 1f0))
    return 0.005454f0 * s
end

"HT479 (r8vol2.f:968) for a stem with merch height `ht` to the class top: VOL(4), VOL(7)."
function _r8_ht479(eqn::Int, co, t, a17::Float32, b17::Float32, spec::Int, d::Float32, ht::Float32, fixdi::Float32)
    stump = eqn == 4 ? 0.5f0 : 1f0
    stfac = 1f0; ht2 = ht
    if ht <= 17.3f0
        stfac = eqn == 4 ? (ht - 0.5f0) / (17.31f0 - 0.5f0) : (ht - 1f0) / (17.3f0 - 1f0)
        ht2 = 17.31f0
    end
    dib = max(co.A4 + co.B4 * d, fixdi)
    volini = 0f0; volm = 0f0; fclss = 0f0
    while true
        fclss = max(d * (a17 + b17 * (17.3f0 / ht2)^2), fixdi)
        fcdib = 0f0
        if eqn == 4 && !(spec in (221, 222, 544))
            fcdib = d * Float32(_r8_fcmin4(co.spgrp, d, ht2)) * 0.01f0
            ht2 < 32.5f0 && fclss < fcdib && (fclss = fcdib)
        end
        volm = _r8_tapvol(t, dib, fclss, fixdi, ht2, stump)
        (eqn == 4 && ht2 >= 32.5f0 && fclss < fcdib) || break
        volini = volm; ht2 = 32.49f0
    end
    vol79 = volm
    volini > volm && (volm = volini)
    v4 = max(volm * stfac, 0.5f0)
    eqn == 4 && return v4, 0f0
    yr = fpow(2.71828f0, _r8cf(co.ptr, 16) * (fpow(fclss, _r8cf(co.ptr, 17)) * fpow(ht2, _r8cf(co.ptr, 18))))
    return v4, yr * vol79 * stfac - v4
end

"R8DIB (r8vol2.f:1538): inside-bark diameter of the total-height equation; 0 at or above the tip."
function _r8_dib(co, dbhib::Float32, dib17::Float32, tht::Float32, h::Float32)::Float32
    h >= tht && return 0f0
    x45 = 1f0 - 4.5f0 / tht
    if h < 4.5f0
        g = fpow(x45, co.R)
        s = dbhib^2 * (1f0 + (co.C + co.E / dbhib^3) * (fpow(1f0 - h / tht, co.R) - g) / (1f0 - g))
    elseif h <= 17.3f0
        x = fpow(x45, co.P)
        s = dbhib^2 - (dbhib^2 - dib17^2) * (x - fpow(1f0 - h / tht, co.P)) / (x - fpow(1f0 - 17.3f0 / tht, co.P))
    else
        im = h < 17.3f0 + co.A * (tht - 17.3f0) ? 1f0 : 0f0
        r = (h - 17.3f0) / (tht - 17.3f0)
        s = dib17^2 * (co.B * (r - 1f0)^2 + (im * ((1f0 - co.B) / co.A^2)) * (co.A - r)^2)
    end
    return s > 0f0 ? fpow(s, 0.5f0) : 0f0
end

"PROD8 (r8vol2.f:1312): sawlog and topwood cubic of the 8g8 equations from total height."
function _r8_prod8(co, spec::Int, d::Float32, tht::Float32, fixdi::Float32, mtopp::Float32)
    tht < 17.3f0 && return 0f0, 0f0
    dbhib = max(co.A4 + co.B4 * d, fixdi)
    fclss = _r8_fcmin_adj(max(d * (co.A17 + co.B17 * (17.3f0 / tht)^2), 0f0), d, tht, co.spgrp, spec)
    fcdob = max((fclss - co.AFI) / co.BFI, fclss)
    d2 = d^2; f2 = fcdob^2; ht = 4.5f0
    if d2 >= 16f0
        vo = fpow(1f0 - 4.5f0 / tht, co.Ro)
        wo = (co.Co + co.Eo / d^3) / (1f0 - vo)
        xo = fpow(1f0 - 4.5f0 / tht, co.Po)
        zo = (d2 - f2) / (xo - fpow(1f0 - 17.3f0 / tht, co.Po))
        h = 0f0
        16f0 >= d2 && (h += tht * (1f0 - fpow((16f0 / d2 - 1f0) / wo + vo, 1f0 / co.Ro)))
        d2 > 16f0 && 16f0 >= f2 && (h += tht * (1f0 - fpow(xo - (d2 - 16f0) / zo, 1f0 / co.Po)))
        f2 > 16f0 && (h += _r8_top_segment(co, tht, 16f0 / f2, 16f0 > (co.Bo * (co.Ao - 1f0)^2) * f2))
        ht = h < 4.5f0 ? 4.5f0 : h
    end
    cub(top) = _r9cuft(co.R, co.C, co.E, co.P, co.B, co.A, tht, dbhib, fclss, 0.5f0, top)
    vol4 = max(cub(ht), 0.3f0)
    top1 = round((mtopp + 0.005f0) * 10f0, RoundNearestTiesAway)
    first = 1; last = trunc(Int, tht + 0.5f0) * 10
    for _ in 1:last
        first == last && break
        half = (first + last + 1) ÷ 2
        dib = trunc((_r8_dib(co, dbhib, fclss, tht, Float32(half) / 10f0) + 0.005f0) * 10f0)
        dib == top1 && break
        top1 < dib ? (first = half) : (last = half - 1)
    end
    mht = Float32(first) / 10f0 - 0.5f0
    mht >= 12f0 || return 0f0, vol4
    volm = cub(mht)
    v7 = vol4 - volm
    return volm, v7 < 0.0001f0 ? 0f0 : v7
end

"R8CLKDIB (r8clkdib.f:303) for the 4/7/9-inch equations: inside-bark diameter at height `h`; 0 above the tip."
function _r8_clkdib(t, st::_R9State, dx::Float32, tht::Float32, h::Float32)::Float32
    R, C, E, P, Q = t
    dbhib = st.dbhIb; dib17 = st.dib17; httot = st.totHt
    root(x) = x > 0f0 ? fpow(x, 0.5f0) : 0f0
    if h < 4.5f0
        g = fpow(1f0 - 4.5f0 / tht, R)
        return root(dbhib^2 * (1f0 + (C + E / dbhib^3) * (fpow(1f0 - h / tht, R) - g) / (1f0 - g)))
    elseif h <= 17.3f0 && tht > 17.3f0
        x = fpow(1f0 - 4.5f0 / tht, P)
        return root(dbhib^2 - (dbhib^2 - dib17^2) * (x - fpow(1f0 - h / tht, P)) / (x - fpow(1f0 - 17.3f0 / tht, P)))
    elseif h <= 17.3f0 && h <= tht
        return root(dbhib^2 - (h - 4.5f0) / (tht - 4.5f0) * (dbhib^2 - dx^2))
    elseif tht <= 17.3f0
        return root(dx^2 - (h - tht) / (httot - tht) * dx^2)
    elseif h <= tht
        return root(dib17^2 - (dib17^2 - dx^2) * (1f0 - fpow((tht - h) / (tht - 17.3f0), Q)))
    end
    h < httot || return 0f0
    return _r9_dib(st, h) * (dx / _r9_dib(st, tht))
end

"""
    r8clark_old(eq, d, h, mtopp, stump, prod01; bfpflg, spflg, log_dib, log_cuft) -> (VOL(2), VOL(4), VOL(7), VOL(10), HT1PRD, HT2PRD)

R8CLARK (r8vol2.f:1613) as FVS calls it: total height given, no upper-stem height, height type 'F'. A top code without
coefficients for the species (7 with a hardwood, 9 with a softwood) has no volume (ERRFLAG 6); stock NVEL then reads the
next tree of that equation with stale coefficients (docs/patches/livecrash_nvel_r8clark_old.patch).
"""
function r8clark_old(eq::AbstractString, d::Float32, h::Float32, mtopp::Float32, stump::Float32, prod01::Bool;
                     bfpflg::Bool = true, spflg::Bool = true, log_dib = nothing, log_cuft = nothing, out = nothing)
    # `out`: NvelOut of the DEBUG text (src/io/debug_nvel.jl), which takes ERRFLAG, the merch heights and the log arrays
    none = (0f0, 0f0, 0f0, 0f0, 0f0, 0f0)
    d < 1f0 && return none
    co, err = _r8clark_lookup(eq)
    err == 0 || (out === nothing || (out.ierr = err); return none)
    eqn = Int(codeunit(eq, 3)) - 48
    spec = Int(_dibmen(co.sppIdx, 1))
    fixdi = _dibmen(co.sppIdx, eqn == 4 || eqn == 8 ? 2 : 3)
    v2 = 0f0; v10 = 0f0; ht1 = 0f0; upsht = 0f0
    t = (0f0, 0f0, 0f0, 0f0, 0f0); a17 = co.A17; b17 = co.B17
    if eqn == 8
        h > 20f0 && (upsht = h)
        v4, v7 = _r8_prod8(co, spec, d, upsht, fixdi, mtopp)
    else
        h < 20f0 && (out === nothing || (out.ierr = 4); return none)        # ERRFLAG 4
        upsht = ht1 = _r8_height_to_top(co, spec, d, h, fixdi)
        tab = eqn == 4 ? _R8_FOUR : eqn == 7 ? _R8_SEVEN : _R8_NINE
        k = 0
        for j in 1:length(tab)÷6
            tab[6j-5] == spec && (k = 6j - 5; break)
        end
        # TOTHT leaves its 0.3 minimum in VOL(4) for a tree thinner than the class top (r8vol2.f:957)
        k == 0 && (out === nothing || (out.ierr = 6; out.ht1 = ht1); return (0f0, upsht == 0f0 ? 0.3f0 : 0f0, 0f0, 0f0, ht1, 0f0))
        t = (tab[k+1], tab[k+2], tab[k+3], tab[k+4], tab[k+5])
        c = eqn == 4 ? 8 : eqn == 7 ? 10 : 12
        a17 = _r8cf(co.ptr, c); b17 = _r8cf(co.ptr, c + 1)
        v4, v7 = _r8_ht479(eqn, co, t, a17, b17, spec, d, ht1, fixdi)
    end
    cfvol = prod01 && spflg ? v4 + v7 : v4
    # HT2PRD: the total-height equation at the 4-inch class top, through this equation's diameters at 4.5 and 17.3 ft
    st = _R9State(co.R, co.C, co.E, co.P, co.A, co.B, co.A4, co.B4, a17, b17, co.A4 + co.B4 * d,
                  upsht > 0f0 ? d * (a17 + b17 * (17.3f0 / upsht)^2) : 0f0, h)
    ht2 = (!prod01 || spflg) && upsht > 0f0 ? _r9_ht(st, _dibmen(co.sppIdx, 2)) : 0f0
    if out !== nothing                                                      # HT479 (r8vol2.f:1075-1078)
        out.ht1 = ht1; out.ht2 = ht2; eqn == 4 ? (out.vol[5] = v4) : eqn == 8 || (out.vol[8] = v7)
    end
    # Logs (MRULES region 8: OPT 22, even feet, 8-ft logs, 2-ft minimum, 0.3-ft trim). More than 20 logs: ERRFLAG 12, back
    # with VOL as it stands.
    maxlen = 8f0; minlen = 2f0; trim = _R8_MRULES_TRIM
    segs(l) = _nvb_segmnt(22, 2, l, maxlen, minlen, trim, _nvb_numlog(22, 2, l, maxlen, minlen, trim))
    l1 = _R8_NOLOGS; n1 = 0; l2 = _R8_NOLOGS; n2 = 0
    if prod01
        lmerch = stump
        if ht1 > 0f0
            _nvel_over20logs(ht1 - stump, maxlen, trim) && (out === nothing || (out.ierr = 12; out.ht2 = 0f0); return (0f0, v4, v7, 0f0, ht1, 0f0))
            l1, n1 = segs(ht1 - stump)
            for i in 1:n1; lmerch = lmerch + l1[i] + trim; end
        end
        if spflg && ht2 > ht1
            _nvel_over20logs(ht2 - lmerch, maxlen, trim) && (out === nothing || (out.ierr = 12); return (0f0, v4, v7, 0f0, ht1, ht2))
            log_dib === nothing && log_cuft === nothing && out === nothing || ((l2, n2) = segs(ht2 - lmerch))
        end
    elseif ht2 - stump > 8f0
        _nvel_over20logs(ht2 - stump, maxlen, trim) && (out === nothing || (out.ierr = 12); return (0f0, v4, v7, 0f0, ht1, ht2))
        log_cuft === nothing && out === nothing || ((l1, n1) = segs(ht2 - stump))
    end
    out === nothing || _nv_r8logs!(out, eqn == 8 ? (z -> _r8_dib(co, st.dbhIb, st.dib17, h, z)) : (z -> _r8_clkdib(t, st, fixdi, upsht, z)),
                                   l1, n1, l2, n2, prod01, bfpflg, upsht, stump, trim, cfvol)
    if eqn != 8 && upsht > 0f0 && (bfpflg || log_dib !== nothing || log_cuft !== nothing)
        # R8LOGDIB, R9BDFT, R9LGCFT
        ht = stump; below = _r8_clkdib(t, st, fixdi, upsht, 4.5f0); smal = Float32[]; class = Float32[]
        for i in 1:n1+n2
            len = i <= n1 ? l1[i] : l2[i-n1]
            ht = ht + trim + len
            dib = _r8_clkdib(t, st, fixdi, upsht, ht)
            idib = trunc(Int, dib + 0.499f0)
            if prod01 && len > 0f0
                b = _r9_scrib_log(len, idib)
                i <= n1 && (v2 += b; v10 += _r9_intl_log(len, idib))
                log_dib === nothing || (n1 > 0 && idib > 0 && push!(log_dib, (Float32(idib), b)))
            end
            if log_cuft !== nothing
                push!(smal, 0.00272708f0 * (below^2 + dib^2) * len); push!(class, Float32(idib)); below = dib
            end
        end
        if log_cuft !== nothing && !isempty(smal)
            tot = foldl(+, smal; init = 0f0)
            for (c, x) in zip(class, smal)
                c > 0f0 && tot > 0f0 || break
                push!(log_cuft, (c, x / tot * cfvol))
            end
        end
    end
    bfpflg || (v2 = v10 = 0f0)
    tenth(x) = round(x * 10f0, RoundNearestTiesAway) / 10f0
    return (_dvest_anint(v2), max(tenth(v4), 0.5f0), max(tenth(v7), 0f0), _dvest_anint(v10), ht1, ht2)
end
const _R8_NOLOGS = zeros(Float32, 20)

# ---- R8VOL with the D²H tables (8ggDVEEsss) ----------------------------------------------------------------------------

"R8_MHTS + R8INIT (r8vol.f:97, r8init.f): merch height in whole feet to the 7-inch (softwood) or 9-inch top."
function _r8_mhts(iforst::Int, spn::Int, d::Float32, h::Float32)::Float32
    sp = spn == 100 ? 131 : spn == 197 ? 90 : spn == 261 ? 260 : spn == 300 || spn == 500 ? 998 : spn == 314 ? 318 :
         spn == 404 ? 400 : spn == 545 || spn == 546 ? 540 : spn == 550 ? 552 : spn == 742 ? 740 :
         spn == 800 || spn == 804 ? 802 : spn == 817 || spn == 831 ? 827 : spn in (823, 828, 830) ? 812 : spn == 930 ? 931 : spn
    k = 90                                                 # '999'
    for j in 1:90
        # 298 follows 975 in S_SPEC, which sends the binary search past 972 and 975 (r8init.f:794)
        _R8_MHTS[7j-6] == sp && !(sp == 972 || sp == 975) && (k = j; break)
    end
    d < (k <= 21 ? 10f0 : 12f0) && return 0f0
    b(i) = _R8_MHTS[7k-6+i]
    si = iforst in (1, 3, 12) ? 80f0 : 70f0
    est(f) = 4.5f0 + b(1) * fpow(1f0 - fexp(-1f0 * b(2) * d), b(3)) * fpow(si, b(4)) * fpow(1.00001f0 - f, b(5)) * fpow(90f0, b(6))
    return trunc(est(min((spn < 300 ? 7f0 : 9f0) / d, 1f0)) * (h / est(0f0)))
end

"VEQ (r8vol1.f): the D²H models of r8clist.inc, equation `k`."
function _r8_veq(k::Int, d::Float32, h::Float32)::Float32
    d2h = d * d * h
    d2h <= 0f0 && return 0f0
    c(i) = _R8_DVEE_COEF[10k-10+i]
    m = Int(c(1)); b0 = c(2); b1 = c(3); b2 = c(4); b3 = c(5); b4 = c(6); b5 = c(7)
    m == 1 && return b0 + b1 * d2h
    m == 2 && return b0 + b1 / d + b2 * d * h + b3 * d2h
    m == 3 && return b0 + b1 * d * d + b2 * d * h * h + b3 * d2h + b4 * h * h * h
    m == 5 && return b0 + b1 * d + b2 * d * d + b3 * h * h + b4 * d2h + b5 * d * d2h
    m == 6 && return b0 + b1 * d * d + b2 * h + b3 * d2h
    if m == 7
        q = 4f0 / (0.78f0 * d); r = 1f0 - q * q
        return fexp(b0 * fpow(h, b1) * fpow(r * r, b2))
    end
    return b0 + b1 * d2h / 1000f0 + b2 * d * h * h / 1000f0 + b3 * d * d + b4 * h * h * h / 10000f0 + b5 * d * d / h +
           c(8) * d * d * h * h / 100000f0 + c(9) * d2h * h * h / 100000000f0 + c(10) * d * h / 100f0
end

"""
R8VOL for number 8ggDVEEsss. `gg` picks one of 32 species tables (r8vlist.inc); any other number, and a species missing
from the table, has only the 0.5 cubic-foot minimum (docs/patches/livecrash_nvel_r8vol1_table.patch).
"""
function nvel_r8vol(eq::AbstractString, spn::Int, iforst::Int, d::Float32, h::Float32, prod01::Bool; out = nothing)::R9Dvee
    ht1 = _r8_mhts(iforst, spn, d, h); upsht = 0f0
    if ht1 <= 0f0 && h >= 20f0
        # R8_CEQN's Clark number with top code 7 (softwood) or 9 gives the height (r8vol.f:60-73)
        co, err = _r8clark_lookup(_r8_ceqn(lpad(iforst, 2, '0'), "01", spn))
        err == 0 && _r8_forest_known(iforst) &&
            (ht1 = upsht = _r8_height_to_top(co, Int(_dibmen(co.sppIdx, 1)), d, h, _dibmen(co.sppIdx, 3)))
    end
    gg = something(tryparse(Int, SubString(eq, 2, 3)), 0)
    vsp = spn == 268 ? 261 : spn
    v2 = 0f0; v4 = 0f0; v7 = 0f0
    out === nothing || (out.ierr = 6)                          # r8vol1.f:998
    if 1 <= gg <= 32
        for j in (80gg-79):80gg
            r = 6j - 6
            _R8_DVEE_EQS[r+2] == vsp || continue
            k(i) = Int(_R8_DVEE_EQS[r+2+i])
            if prod01
                v2 = max(_r8_veq(k(1), d, ht1), 10f0)
                v4 = _r8_veq(k(2), d, ht1)
                v7 = v4 * (_r8_veq(k(4), d, ht1) - 1f0)
            else
                v4 = _r8_veq(k(3), d, upsht)
            end
            if out !== nothing                                 # VOL(3), VOL(5), VOL(8) and VEQ's ERRFLAG (r8vol1.f)
                out.ierr = (prod01 ? ht1 : upsht) > 0f0 ? 0 : 5
                out.vol[3] = v2; out.vol[5] = v4; out.vol[8] = v7
            end
            break
        end
    end
    tenth(x) = round(x * 10f0, RoundNearestTiesAway) / 10f0
    return (0f0, _dvest_anint(v2), max(tenth(v4), 0.5f0), max(tenth(v7), 0f0), 0f0, ht1, 0f0)
end

"R8_CEQN has a geographic area for the forest number (r8vol.f passes a region-9 number to it)."
_r8_forest_known(f::Int) = 1 <= f <= 13 || f == 36 || f == 60

# TOTHT (r8vol2.f:889-893) sets its height argument to 47.49 for a tree of 47.5 ft and more that is thinner than the class top
# and whose form class is below the minimum. The argument is HTTOT, the H of VOLS or FMSVOL itself: every later call and
# statement of theirs for that tree (the board call, CFTOPK, BFVOL, BFTOPK, FMSVOL's volume floor) has the changed height. HT(I)
# and HTDEAD keep theirs. `k` = `_dibmen` index of the class top. 0: H stays.
function _r8_totht_h(eq::AbstractString, k::Int, d::Float32, h::Float32)::Float32
    co, err = _r8clark_lookup(eq); err == 0 || return 0f0
    u = _dibmen(co.sppIdx, k); spec = Int(_dibmen(co.sppIdx, 1))
    (h >= 47.5f0 && (u <= 4f0 ? 16f0 : u <= 7f0 ? 49f0 : 81f0) > d^2 && !(spec in (221, 222, 544))) || return 0f0
    return max(d * (co.A17 + co.B17 * (17.3f0 / h)^2), 0f0) < d * (co.spgrp in (100, 300) ? 67f0 : 69f0) * 0.01f0 ? 47.49f0 : 0f0
end
# the same for any equation number: only the old R8CLARK numbers and 8xxDVEE (r8vol.f:60-73) come to TOTHT.
function _r8_reset_h(eq::AbstractString, forst::Int, d::Float32, h::Float32)::Float32
    (h >= 47.5f0 && ncodeunits(eq) >= 10 && codeunit(eq, 1) == UInt8('8')) || return 0f0
    SubString(eq, 4, 6) == "DVE" || return _r8_oldclark(eq) && eq[3] != '8' ? _r8_totht_h(eq, eq[3] == '4' ? 2 : 3, d, h) : 0f0
    sp = something(tryparse(Int, SubString(eq, 8, 10)), 0)
    _r8_forest_known(forst) && _r8_mhts(forst, sp, d, h) <= 0f0 || return 0f0
    return _r8_totht_h(_r8_ceqn(lpad(forst, 2, '0'), "01", sp), 3, d, h)
end
"The caller's H after one VOLINIT call with number `eq`."
@inline function r8_call_h(eq::AbstractString, forst::Int, d::Float32, h::Float32)::Float32
    x = _r8_reset_h(eq, forst, d, h)
    return x > 0f0 ? x : h
end
"""
    natcrs_h(s, sp, d, h) -> Float32

The caller's H after NATCRS: `h`, or 47.49 where the cubic or the board call changed it. Only a VOLEQNUM card brings such an
equation (the defaults are 8g1CLKE and 900CLKE); a board call left out (BFPFLG 1) has the cubic call's number and changes nothing more.
"""
function natcrs_h(s::StandState, sp::Integer, d::Float32, h::Float32)::Float32
    c = s.control
    (h >= 47.5f0 && !isempty(c.voleq_cf)) || return h
    f = _natcrs_intfor(s)
    c.fia_nvb || (h = r8_call_h(_voleqnum_ov(c.voleq_cf, sp), f, d, h))        # FIAVBC: the cubic number is NVBEQDEF's
    return d >= c.sp_bf_dbhmin[sp] ? r8_call_h(_voleqnum_ov(c.voleq_bf, sp), f, d, h) : h
end
"H of FMSVOL / FMSVL2 after its volume call (fire/base/fmsvol.f:132-141): only METHC 6 and 10 run NATCRS."
@inline function fmsvol_h(s::StandState, sp::Integer, d::Float32, h::Float32)::Float32
    m = s.control.sp_methc[sp]
    return m == 6 || m == 10 || s.control.fia_nvb ? natcrs_h(s, sp, d, h) : h
end
"FMSVOL's floor X for very small trees, a cone of 1 inch (fmsvol.f:146), on the eastern variants."
@inline _fm_xfloor(s::StandState, sp::Integer, d::Float32, h::Float32)::Float32 = 0.005454154f0 * fmsvol_h(s, sp, d, h)
