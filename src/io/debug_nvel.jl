# =============================================================================
# debug_nvel.jl — what one VOLINIT call (volume/NVEL/volinit.f) hands back to NATCRS: VOL(15), LOGVOL(7,20), LOGDIA(21,3),
# LOGLEN(20), BOLHT(21), TLOGS, NOLOGP, NOLOGS, HT1PRD, HT2PRD, ERRFLAG. The volume kernels of the simulation keep only
# the few numbers that VOLS uses; the DEBUG text of FVSVOL prints all of them. These functions run under DEBUG only
# (debug_volume.jl) and change nothing in the stand. They use the kernels' own coefficients, taper and merch-height
# functions, in the order of the Fortran routine named at each function.
# =============================================================================

mutable struct NvelOut
    vol::Vector{Float32}
    logvol::Matrix{Float32}
    logdia::Matrix{Float32}
    loglen::Vector{Float32}
    bolht::Vector{Float32}
    tlogs::Int
    nologp::Float32
    nologs::Float32
    ht1::Float32
    ht2::Float32
    ierr::Int
    stump::Float32
    mtopp::Float32
    dibat                # R8CLKDIB of an old R8CLARK equation, for the stump
    h::Float32           # HTTOT where TOTHT changed it, else 0 (_nv_totht_h)
end
NvelOut(stump::Float32, mtopp::Float32) = NvelOut(zeros(Float32, 15), zeros(Float32, 7, 20), zeros(Float32, 21, 3), zeros(Float32, 20),
                                                  zeros(Float32, 21), 0, 0f0, 0f0, 0f0, 0f0, 0, stump, mtopp, nothing, 0f0)

"The arguments of one VOLINITNVB call of NATCRS (fvsvol.f:289-296 cubic, :407-414 board)."
struct NvelArg
    d::Float32
    h::Float32
    bark::Float32
    mtops::Float32
    prod::String        # '01' / '02'
    bfpflg::Bool
    spflg::Bool
    reg::Int            # IREGN
    forst::Int          # INTFOR
    idist::Int
    fclass::Int         # IFC
    live::Bool
    brkht::Float32
    ctype::Char
    cr::Float32         # these six are used under FIAVBC only
    cull::Float32
    decay::Int
    wdl::Bool           # woodland species: IFC = its stem count
    fia::Int
    prov::Int
end

@inline _nv_anint(x::Float32) = round(x, RoundNearestTiesAway)
@inline _nv_r1(x::Float32) = Float32(_nv_anint(x * 10f0) / 10f0)            # nint(x*10.0)/10.0

# ---------------------------------------------------------------------------------------------------------------------
# R9CLARK (r9clark.f:14-505) for the 9xxCLKE and 8x1CLKE equations.
# ---------------------------------------------------------------------------------------------------------------------
_nv_dib(st::_R9State, r8::Bool, h::Float32) = r8 ? _r9dib_clark(st.r, st.c, st.e, st.p, st.b, st.a, st.totHt, st.dbhIb, st.dib17, h) :
                                                   _r9_dib(st, h)

# R9LGCFT (r9logs.f:364-430)
function _nv_r9lgcft!(o::NvelOut, tcf::Float32)
    tot = 0f0
    for i in 1:o.tlogs
        o.logvol[4, i] = 0.00272708f0 * (o.logdia[i, 2]^2 + o.logdia[i + 1, 2]^2) * o.loglen[i]
        tot += o.logvol[4, i]
    end
    for i in 1:o.tlogs
        o.logvol[4, i] = (o.logvol[4, i] / tot) * tcf
    end
end

# R9BDFT (r9clark.f:1433-1515)
function _nv_r9bdft!(o::NvelOut, numseg::Int)
    v = o.vol; v[2] = 0f0; v[10] = 0f0
    numseg > 0 || return
    for i in 1:20
        len = o.loglen[i]
        len > 0f0 || break
        dib = o.logdia[i + 1, 1]
        o.logvol[1, i] = dib >= 1f0 ? _nv_anint(len * _R9_SCRBNR[min(trunc(Int, dib), 120)]) : 0f0
        v[i <= numseg ? 2 : 12] += o.logvol[1, i]
        bdft = dib >= 4f0 ? 0.04976191f0 * len * dib^2 + 0.006220239f0 * len^2 * dib - 0.1854762f0 * len * dib +
                            0.0002591767f0 * (len * len * len) + 0.01159226f0 * len^2 + 0.04222222f0 * len : 0f0
        o.logvol[7, i] = _nv_anint(bdft / 5f0) * 5f0
        i <= numseg && (v[10] += o.logvol[7, i])
    end
    v[2] = max(_nv_anint(v[2]), 0f0); v[10] = max(_nv_anint(v[10]), 0f0)
    return
end

function _nv_r9clark!(o::NvelOut, eq::AbstractString, a::NvelArg)
    r8 = eq[1] == '8'
    d = a.d; htot = a.h; prod1 = a.prod == "01"; v = o.vol
    spp = something(tryparse(Int, SubString(eq, 8, 10)), 0)
    if htot <= 0f0
        o.ierr = 7; return nothing
    end
    short = htot < 17.4f0
    local st::_R9State, stht, sawdib::Float32, plpdib::Float32
    if r8                                                                       # R8PREP (r8prep.f)
        coef, err = _r8clark_lookup(eq)
        if err != 0; o.ierr = err; return nothing; end
        spec = Int(_dibmen(coef.sppIdx, 1))
        dbhib = max(coef.A4 + coef.B4 * d, _dibmen(coef.sppIdx, 2))
        tot = short ? 17.4f0 : htot
        dib17 = max(d * (coef.A17 + coef.B17 * (17.3f0 / tot)^2), 0.1f0)
        dib17 = _r8_fcmin_adj(dib17, d, tot, coef.spgrp, spec)
        dob17 = spec in (221, 222, 544) ? dib17 : (dib17 - coef.AFI) / coef.BFI
        dob17 = max(max(dob17, dib17), 0.1f0)
        o.stump = o.stump > 0f0 ? o.stump : prod1 ? 1f0 : 0.5f0
        sawdib = o.mtopp > 0f0 ? o.mtopp : spec < 300 ? 7f0 : 9f0
        plpdib = a.mtops > 0f0 ? a.mtops : 4f0
        st = _R9State(coef.R, coef.C, coef.E, coef.P, coef.A, coef.B, coef.A4, coef.B4, coef.A17, coef.B17, dbhib, dib17, tot)
        stht = top -> min(_r9ht(coef.Ro, coef.Co, coef.Eo, coef.Po, coef.Bo, coef.Ao, tot, d, dob17, top), tot)
        maxlen = 8f0; minlen = 2f0; merchl = 8f0; trim = _R8_MRULES_TRIM
    else                                                                        # R9PREP + R9DIA417 + R9TOTHT
        co = _r9_coef(spp)
        maxlen, minlen, _, merchl, trim, sawdib, plpdib, o.stump = _r9_mrules(spp, a.prod, o.mtopp, a.mtops, o.stump, true)
        topht = short ? 17.4f0 : htot
        s0 = _R9State(co.r, co.c, co.e, co.p, co.a, co.b, co.a4, co.b4, co.a17_0, co.b17_0, 0f0, 0f0, 0f0)
        dbhib, dib17, err = _r9_dia417(s0, 0f0, d, topht, 0f0, 0f0, sawdib, plpdib)
        if err != 0; o.ierr = err; return nothing; end
        tot = _r9_totht(htot, dbhib, dib17, topht, 0f0, s0.a, s0.b)
        if tot <= 17.3f0; o.ierr = 8; return nothing; end
        st = _R9State(co.r, co.c, co.e, co.p, co.a, co.b, co.a4, co.b4, co.a17_0, co.b17_0, dbhib, dib17, tot)
        stht = top -> (x = _r9_ht(st, top); topht < x ? topht : x)
    end
    stump = o.stump
    cuft(lo, hi) = (x = _r9_cuft(st, lo, hi); short ? x * htot / 17.3f0 : x)
    v[1] = cuft(stump, st.totHt)
    plpht = 0f0; tcf = 0f0
    if !prod1 || a.spflg
        plpht = stht(plpdib)
        plpht < merchl + stump + trim && (plpht = 0f0)
        o.ht2 = plpht
        if plpht - stump >= minlen
            tcf = cuft(stump, plpht)
            prod1 || (v[4] = tcf)
        end
    end
    sawht = 0f0
    if prod1
        sawht = stht(sawdib)
        sawht < merchl + trim + stump && (sawht = 0f0)
        o.ht1 = sawht
        cf = sawht > 0f0 ? cuft(stump, sawht) : 0f0
        v[4] = cf
        if a.spflg
            v[7] = max(tcf - cf, 0f0)
            v[9] = max(tcf - cf, 0f0) / 79f0
        end
    end
    nologp, nologs, err12 = _r9_logs!(o.loglen, sawht, plpht, stump, minlen, maxlen, trim)
    cor() = begin                                                               # R9COR (r9clark.f:1518-1573)
        cf = _r9_cf2(spp)
        for k in (1, 2, 7, 9, 10, 4, 6); v[k] *= cf; end
        for i in 1:20; o.logvol[1, i] *= cf; o.logvol[7, i] *= cf; end
    end
    if err12                                                                    # r9clark.f:375-390, :433-448
        r8 || cor()
        for k in (1, 4, 7); v[k] > 0f0 && (v[k] = _nv_r1(v[k])); end
        v[2] = 0f0
        return st
    end
    o.tlogs = nologp + nologs
    if o.tlogs > 0                                                              # R9LOGDIB (r9logs.f:303-350)
        ht = 4.5f0
        for i in 0:o.tlogs
            i > 0 && (ht = (i == 1 ? stump : ht) + trim + o.loglen[i])
            dib = _nv_dib(st, r8, ht)
            o.logdia[i + 1, 2] = dib
            o.logdia[i + 1, 1] = Float32(trunc(Int, dib + 0.499f0))
            o.bolht[i + 1] = ht
        end
    end
    a.bfpflg && _nv_r9bdft!(o, prod1 ? nologp : nologs)
    _nv_r9lgcft!(o, v[4] + v[7])
    o.nologp = nologp; o.nologs = nologs
    r8 || cor()
    for k in (1, 4, 6, 7, 9); v[k] > 0f0 && (v[k] = _nv_r1(v[k])); end
    for k in (2, 10, 12); v[k] > 0f0 && (v[k] = _nv_anint(v[k])); end
    v[15] = max(v[1] - v[4] - v[7], 0f0)
    v[14] = max(_r9_cuft(st, 0f0, stump), 0f0)
    return st
end

# R8CLARK (r8vol2.f:1605) for the 8g4, 8g7, 8g8 and 8g9 CLKE equations: `r8clark_old` hands its logs over to _nv_r8logs!, which is
# R8LOGDIB, R9BDFT and R9LGCFT. Returns R8CLKDIB as a function of the height.
function _nv_r8old!(o::NvelOut, eq::AbstractString, a::NvelArg)
    v = o.vol; o.dibat = nothing
    o.h = _nv_htafter(eq, a.forst, a.d, a.h)
    v2, v[4], v[7], v10 = r8clark_old(eq, a.d, a.h, o.mtopp, o.stump, a.prod == "01"; bfpflg = a.bfpflg, spflg = a.spflg, out = o)
    v[2] = v2; v[10] = v10; v[12] = _nv_anint(v[12])
    return o.dibat
end
# TOTHT (r8vol2.f:889-893) sets its height argument to 47.49 for a tree of 47.5 ft and more that is thinner than the class top and whose form
# class is below the minimum. The argument is HTTOT, VOLS's own H: the board call and the lines after it show the changed height.
function _nv_totht_h(eq::AbstractString, k::Int, d::Float32, h::Float32)::Float32
    co, err = _r8clark_lookup(eq); err == 0 || return 0f0
    u = _dibmen(co.sppIdx, k); spec = Int(_dibmen(co.sppIdx, 1))
    (h >= 47.5f0 && (u <= 4f0 ? 16f0 : u <= 7f0 ? 49f0 : 81f0) > d^2 && !(spec in (221, 222, 544))) || return 0f0
    return max(d * (co.A17 + co.B17 * (17.3f0 / h)^2), 0f0) < d * (co.spgrp in (100, 300) ? 67f0 : 69f0) * 0.01f0 ? 47.49f0 : 0f0
end
# the same for any equation number: only the old R8CLARK numbers and 8xxDVEE (r8vol.f:60-73) come to TOTHT. 0: H stays.
function _nv_htafter(eq::AbstractString, forst::Int, d::Float32, h::Float32)::Float32
    (h >= 47.5f0 && length(eq) >= 10 && eq[1] == '8') || return 0f0
    SubString(eq, 4, 6) == "DVE" || return _r8_oldclark(eq) && eq[3] != '8' ? _nv_totht_h(eq, eq[3] == '4' ? 2 : 3, d, h) : 0f0
    sp = _nv_spcd(eq)
    _r8_forest_known(forst) && _r8_mhts(forst, sp, d, h) <= 0f0 || return 0f0
    return _nv_totht_h(_r8_ceqn(lpad(forst, 2, '0'), "01", sp), 3, d, h)
end
function _nv_r8logs!(o::NvelOut, dibat, l1, n1::Int, l2, n2::Int, prod1::Bool, bfpflg::Bool, upsht::Float32, stump::Float32, trim::Float32, cfvol::Float32)
    upsht > 0f0 || return
    o.dibat = dibat
    for i in 1:n1; o.loglen[i] = l1[i]; end
    for i in 1:n2; o.loglen[n1 + i] = l2[i]; end
    prod1 ? (o.nologp = n1; o.nologs = n2) : (o.nologs = n1)
    o.tlogs = n1 + n2
    if o.tlogs > 0
        ht = 4.5f0
        for i in 0:o.tlogs
            i > 0 && (ht = (i == 1 ? stump : ht) + trim + o.loglen[i])
            dib = dibat(ht)
            (i == 0 || dib > 0f0) || continue
            o.logdia[i + 1, 2] = dib; o.logdia[i + 1, 1] = Float32(trunc(Int, dib + 0.499f0)); o.bolht[i + 1] = ht
        end
    end
    prod1 && bfpflg && _nv_r9bdft!(o, n1)
    _nv_r9lgcft!(o, cfvol)
    return
end

# ---------------------------------------------------------------------------------------------------------------------
# Outside-bark diameter of a log end, LOGDIA(.,3): BRK_UP (brk_up.f), used by no volume but printed.
# ---------------------------------------------------------------------------------------------------------------------

# SF_ZERO (sf_zero.f, MATH77): the zero of `f` between or beyond (x1, f1) and (x2, f2). Returns (found, X1). The Fortran is a
# state machine in reverse communication; the variables it SAVEs are set again before each use, so nothing of an earlier search
# is needed.
const _SFZ_LCHG = (1, 2, 0, 0, 0,  1, 1, 4, 5, 0,  1, 2, 3, 3, 0,  1, 4, 4, 3, 0,  1, 4, 5, 5, 0,  1, 5, 5, 5, 0)
function _sf_zero(f, x1::Float32, f1::Float32, x2::Float32, f2::Float32, tol::Float32)
    rnd = 2f0^-23; small = 0.5f0 / (rnd * floatmax(Float32))
    xl = x2; fl = f2; xo = 0f0; fo = 0f0; xx = x1; ff = f1; tp = 1f0
    lmode = 2; ks = -1; ktyp = 0; div = 0f0; flmfb = 0f0; xlmxb = 0f0; xxmxol = 0f0; tolx = 0f0; ffdfo = 0f0; tp1 = 0f0
    xxmxo = 0f0; xxmxl = 0f0; ffmfl = 0f0; ffmfb = 0f0; qfm = 0f0
    knkp = [0, 0]; lnlp = [0, 0]
    @label L30
    tp = 1f0; xxmxol = 0f0; fill!(knkp, 0); fill!(lnlp, 0); ks = -1; xx = x1; ff = f1
    fl == 0f0 && return (true, xl)                                                    # label 75
    ff == 0f0 && return (true, x1)                                                    # label 230: XO = XX, X1 stays
    if (fl < 0f0) == (ff < 0f0)                                                       # label 60: the two values have one sign
        lmode = 0
        @goto L70
    end
    @goto L100
    @label L70
    ff = f1; xx = x1; tp = ff / fl
    tp < 0f0 && @goto L30
    lmode -= 1
    lmode < -40 && return (false, x1)
    if tp > 1f0
        ff = fl; xx = xl; fl = f1; xl = x1
    end
    tp = abs(ff) >= 8f0 * abs(fl - ff) ? 8f0 : max(-0.25f0 * Float32(lmode), ff / (fl - ff))
    fl = ff; xo = xl; xl = xx
    xx == xo && (xo = 1.03125f0 * xx + copysign(0.001f0, xx))
    xx = xx + tp * (xx - xo)
    x1 = xx; f1 = f(x1)
    @goto L70
    @label L80
    ff = f1; tp = ff / fl
    if tp < 0f0
        tp = ff / fo; ks = 0
        @goto L100
    elseif tp == 0f0
        return (true, x1)
    end
    ks += 1
    @goto L120
    @label L100
    fo = fl; xo = xl
    @label L120
    j = ff > 0f0 ? 2 : 1
    if tp > 1f0
        i = tp > 4f0 ? 5 : 4; knkp[j] += 1
    elseif tp == 1f0
        i = 3; knkp[j] += 1
    else
        i = tp < 0.01f0 ? 1 : 2
        tp < 0.99f0 ? (knkp[j] = 0) : (knkp[j] += 1)
    end
    xxmxo = xx - xo
    lnlp[j] = _SFZ_LCHG[5 * lnlp[j] + i]
    if lnlp[j] >= 4 && lnlp[3 - j] >= 4
        abs(xxmxo) > tol && tol != 0f0 && return (false, x1)                           # label 210: INDIC 3
        @goto L220
    end
    2f0 * abs(xxmxo) < abs(xxmxol) && fill!(knkp, 0)
    xxmxol = xxmxo
    xrnd = rnd * (abs(xx) + abs(xo) + small)
    tol < 0f0 && abs(ff) <= abs(tol) && @goto L220
    tolx = max(tol, xrnd)
    abs(xxmxo) > tolx && @goto L310
    abs(xxmxo) > tol && tol != 0f0 && return (false, x1)
    @label L220
    abs(ff) <= abs(fo) || (x1 = xo)
    return (!(knkp[1] > 5 || knkp[2] > 5), x1)
    @label L260
    tp = 1f0
    if ks < 0
        @goto L370
    elseif ks > 0 && ktyp == 0
        @goto L290
    end
    @label L280
    div = 2f0
    @label L290
    div = max(div, ffdfo)
    ktyp == 0 && (div = div * (1.25f0 / (1.25f0 - tp)))
    @label L300
    tp1 = -xxmxo * (div / (div + 1f0)); ktyp = 0
    @goto L410
    @label L310
    xxmxl = xx - xl; ffmfl = ff - fl; ffdfo = abs(ff / fo); tolx = 0.5f0 * tolx
    tp >= 1f0 && @goto L260
    ks == 4 && @goto L340
    ks > 4 && @goto L290
    flmfb == 0f0 && @goto L340
    ffmfb = ffmfl + flmfb
    if ffmfb != 0f0
        qfm = 1f0 - (ffmfl / flmfb) * (xlmxb / xxmxl)
        qxm = 1f0 - (xxmxl / xlmxb) * (flmfb / ffmfl)
        dxdfff = 1f0 + (ffmfl / ffmfb) * qfm
        dxdffo = dxdfff + 2f0 * ((fo - ff) / ffmfb) * qfm
        tp1 = xxmxl + xlmxb
        dfdxxx = 1f0 + (xxmxl / tp1) * qxm
        dfdxxo = dfdxxx + 2f0 * ((xo - xx) / tp1) * qxm
        tp1 = dxdfff * dfdxxx
        if tp1 > 0.25f0 && tp1 < 4f0
            tp1 = dxdffo * dfdxxo
            tp1 > 0.25f0 && tp1 < 4f0 && @goto L380
        end
    end
    if ks == 0                                                                        # label 330
        ffdfo == 1f0 && @goto L370
        div = ffdfo < 1f0 ? 0.5f0 * max(max(0.25f0, ffdfo), tp / (1.25f0 - min(tp, 1f0))) : min(4f0, 0.5f0 * ffdfo)
        @goto L300
    end
    @label L340
    ktyp == 0 && tp >= 0.75f0 && @goto L290
    tp = 1f0 - tp
    tp <= ffdfo && @goto L280
    ffdfo = ffdfo / tp; div = 0.125f0
    @goto L290
    @label L370
    tp1 = -xxmxl
    @goto L390
    @label L380
    tp1 = xxmxl * (qfm * (fl / ffmfb) - 1f0)
    @label L390
    tp1 = (ff / ffmfl) * tp1; ktyp = 1
    @label L410
    fl = ff; flmfb = ffmfl; xlmxb = xxmxl; xl = xx
    xx = min(max(xl + tp1, min(xl, xo) + tolx), max(xl, xo) - tolx)
    x1 = xx; f1 = f(x1)
    @goto L80
end

# f_ingy.f BRK_UPD2 / BRK_UPH2 / BRK_UPC2 tables, columns JSP-10 = 1:11.
const _BRKD2 = ((-0.28511f0, 0.006013f0, 0.00650f0, 0f0, 2.7986f0, 6.6873f0, 0.04244f0, 0f0),
                (-0.22906f0, -0.000569f0, -0.03472f0, 0f0, 3.2514f0, 7.2262f0, 0.03676f0, 0f0),
                (-0.11651f0, 0.000499f0, 0.04889f0, 0f0, 4.1898f0, 26.5988f0, 0.05871f0, 0f0),
                (-0.19942f0, -0.000449f0, 0.03997f0, 0f0, 2.8495f0, 4.2885f0, 0.09823f0, 0f0),
                (-0.31811f0, 0.025982f0, -0.21811f0, 0f0, 3.4490f0, 10.9047f0, 0.06326f0, 0f0),
                (0.01581f0, -0.002937f0, 0.09659f0, 1f0, 0.0462f0, -0.0002f0, 0.23015f0, -5.79308f0),
                (-0.07488f0, -0.014725f0, 0.26396f0, 1f0, 0.0311f0, -0.0001f0, 0.18066f0, -3.32865f0),
                (-0.04445f0, -0.006854f0, 0.17022f0, 0f0, 22.7604f0, 22.9213f0, 0.05486f0, 0f0),
                (-0.05520f0, -0.000681f0, 0.07176f0, 0f0, 119.8049f0, 30.0000f0, 0.08307f0, 0f0),
                (-0.04229f0, -0.005308f0, 0.16093f0, 0f0, 1000.0000f0, 0.0000f0, 0.08730f0, 0f0),
                (-0.12405f0, -0.001084f0, 0.17016f0, 0f0, 41.4671f0, 30.0000f0, 0.07944f0, 0f0))
const _BRKH2 = ((-2.1311f0, -0.3407f0, -0.043016f0, 1.99440f0, 0.65442f0), (-9.9977f0, 7.4501f0, 0.000000f0, 1.96902f0, 0.45589f0),
                (5.8731f0, -8.1187f0, -0.000535f0, 2.70954f0, 0.96775f0), (20.0000f0, -22.0641f0, -0.000667f0, 1.85483f0, 0.86883f0),
                (-2.1180f0, 0.0000f0, 0.000000f0, 2.90737f0, 1.09057f0), (20.0000f0, -20.7223f0, -0.002407f0, 1.53573f0, 1.46826f0),
                (-0.2539f0, 0.0000f0, 0.000000f0, 1.08666f0, 3.00000f0), (-0.5571f0, 0.0000f0, 0.000000f0, 3.54313f0, 3.00000f0),
                (0.3963f0, -0.4524f0, -0.093202f0, 2.14604f0, 3.00000f0), (0.7086f0, 0.0000f0, 0.000000f0, 2.20383f0, 2.99991f0),
                (0.3425f0, 0.0000f0, 0.000000f0, 2.00807f0, 3.00000f0))
const _BRKW2 = (0.76f0, 0.46f0, 0.68f0, 0.58f0, 1.00f0, 0.93f0, 0.84f0, 0.80f0, 0.67f0, 0.68f0, 0.90f0)

function _brk_upd2(jsp::Int, dbh::Float32, dbtbh::Float32, h::Float32, dob::Float32)::Float32
    c1, c2, c3, b1, b2, b3, b4, b5 = _BRKD2[jsp - 10]
    dbhib = dbh - dbtbh
    if h >= 4.5f0 && b1 == 0f0
        dr = max(min(dob / dbh, 1f0), 0.07f0)
        dbt = dbtbh * ((dr * (b2 - 1f0) / (b2 - fpow(dr, b3))) - (fpow(dr, b4) - 1f0) / dbtbh)
        dbt > 0.5f0 * dob && (dbt = 0.5f0 * dob)
        dbt = max(dbt, min(0.01f0, dbtbh / dbh) * dob)
        return dbt / dob
    end
    rb = dbtbh / dbh
    p = h < 4.5f0 ? c1 + c2 * dbh + c3 * dbtbh : b2 + b3 * dbh + b4 * rb + b5 * rb * rb
    p < -0.9f0 && (p = -0.9f0)
    dib = dob * (dbhib / dbh) * fpow(dob / dbh, p)
    dib < 0.5f0 * dob && (dib = 0.5f0 * dob)
    dib = min(dib, max(0.99f0, dbhib / dbh) * dob)
    return (dob - dib) / dob
end

function _brk_uph2(jsp::Int, dbh::Float32, th::Float32, dbtbh::Float32, h::Float32)::Float32
    r1, r2, r3, r4, r5 = _BRKH2[jsp - 10]
    x = h > 0f0 ? fpow(h / th, r5) : 0f0
    xb = fpow(4.5f0 / th, r5)
    ratio = dbtbh / dbh * (1f0 + (r1 + r2 * fexp(r3 * dbh)) * (x - xb) + r4 * (x * x - xb * xb))
    return max(min(ratio, 0.5f0), min(0.01f0, dbtbh / dbh))
end

# BRK_UPA2 (f_ingy.f:672): bark ratio at height h from the inside-bark diameter `dib`
function _brk_upa2(jsp::Int, dbh::Float32, th::Float32, dbtbh::Float32, h::Float32, dib::Float32)::Float32
    r0 = _brk_uph2(jsp, dbh, th, dbtbh, h)
    err(r) = (dob = dib / (1f0 - r); (1f0 - _brk_upd2(jsp, dbh, dbtbh, h, dob)) * dob - dib)
    e1 = err(r0); r2 = r0; ok = true
    local e2::Float32
    if e1 > 0f0
        while true
            r2 = 0.7f0 * r2; e2 = err(r2)
            e2 > 0f0 || break
        end
    else
        np = 0
        while true
            np += 1
            if np > 4 && r2 > 0.5f0; ok = false; break; end
            r2 = r2 + 0.05f0; e2 = err(r2)
            e2 < 0f0 || break
        end
    end
    r1 = r0
    if ok
        found, x = _sf_zero(err, r0, e1, r2, e2, -0.0001f0 * dib)
        found && (r1 = x)
    end
    h > 4.5f0 || return r1                                                            # BRK_UPC2
    w = _BRKW2[jsp - 10]
    q1 = 1f0 - (1f0 - r1) * (1f0 - r1); q2 = 1f0 - (1f0 - r0) * (1f0 - r0)
    return 1f0 - sqrt(1f0 - (w * q1 + (1f0 - w) * q2))
end

# BRK_WS (f_west.f): bark ratio at height h for JSP 3-5
function _brk_ws(jsp::Int, d::Float32, th::Float32, dbtbh::Float32, h::Float32)::Float32
    if jsp == 3
        e2 = 0.51705f0 + 0.483f0 * fexp(-0.251f0 * d)
        t1 = 0.6406f0 + 0.0512f0 * (1f0 - fexp(-0.0201f0 * d))
        tb = fpow(4.5f0 / th, e2)
        r1 = min(0.6294f0 + 0.7901f0 * fexp(-0.3f0 * d), 0.99f0)
        e1 = (r1 - 1f0) / (-2f0 * t1 * (t1 - tb) + (t1 * t1 - tb * tb))
        e0 = -2f0 * t1 * e1
        t = h <= 0f0 ? 0f0 : fpow(h / th, e2)
        h75 = max(0.75f0 * th, 4.5f0 + 0.5f0 * (th - 4.5f0))
        r = 1f0 + e0 * (t - tb) + e1 * (t * t - tb * tb)
        h > h75 && (r = r + 0.5983f0 * ((h - h75) / (th - h75))^2)
        return dbtbh / d * r
    elseif jsp == 4
        x = h / th; xb = 4.5f0 / th
        return (dbtbh / d) * (1f0 + (1.1309f0 + -2.021f0 * fexp(-0.03323f0 * d)) * (x - xb) + 0.8167f0 * (x * x - xb * xb))
    end
    x = h > 0f0 ? fpow(h / th, 0.2553f0) : 0f0; xb = fpow(4.5f0 / th, 0.2553f0)
    return (dbtbh / d) * (1f0 + (1.8773f0 + -3.15524f0 * fexp(-0.06725f0 * d)) * (x - xb) + 0.68229f0 * (x * x - xb * xb))
end

# BRK_UP's DOB from the diameter SF_DS returned (`y`: outside bark for JSP 22-30, inside bark otherwise)
function _brk_up_dob(jsp::Int, d::Float32, th::Float32, dbtbh::Float32, h::Float32, y::Float32)::Float32
    22 <= jsp <= 30 && return y
    if 11 <= jsp <= 21
        y <= 0f0 && return 0f0
        r = _brk_upa2(jsp, d, th, dbtbh, h, y)
        return r <= 0f0 || r >= 1f0 ? y : y + r / (1f0 - r) * y
    elseif 3 <= jsp <= 5
        b = _brk_ws(jsp, d, th, dbtbh, h)
        return y + y * (b / (1f0 - b))
    end
    return 0f0
end

# ---------------------------------------------------------------------------------------------------------------------
# PROFILE (profile.f): the taper models F.. (Flewelling), WO2, CZ2, CUR, DEM.
# ---------------------------------------------------------------------------------------------------------------------
struct NvelTaper
    v1::Float32          # VOL(1)
    dib                  # h -> TAPERMODEL's DIB
    dob                  # h -> TAPERMODEL's DOB
    lmerch               # (top, stump) -> LMERCH
end

function _nv_taper(s::StandState, sp::Int, eq::AbstractString, a::NvelArg)
    d = a.d; h = a.h; mdl = SubString(eq, 4, 6)
    zdob = _ -> 0f0
    v1(dib, sd = -1f0) = _nint(_fw2_tcubic(dib, h; stump_dib = sd) * 10f0) * 1f-1
    if eq[4] == 'F'
        dbtbh = d * (1f0 - a.bark); dbhib = d - dbtbh
        c1 = eq[1]; spc = SubString(eq, 8, 10); geo = String(SubString(eq, 2, 3))
        if c1 == 'F'
            jsp = spc in ("202", "205", "204") ? 3 : spc == "263" ? 4 : spc == "242" ? 5 : 0
            jsp == 0 && return nothing
            rflw, rhfw = jsp == 3 ? _fw2_shp_w3(d, h, geo) : jsp == 4 ? _fw2_shp_w4(d, h, geo) : _fw2_shp_w5(d, h, geo)
        elseif c1 == 'A'
            a02 = geo == "02"
            jsp = spc == "042" ? 31 : spc == "242" ? 32 : spc == "098" ? (a02 ? 35 : 33) : (a02 ? 36 : 34)
            rflw, rhfw = _ak_shp_core(_ak_vol_fcoef(jsp), d, h)
        else
            jsp = _fw2_jsp(eq)
            (_fw2_is_ingy(jsp) || 22 <= jsp <= 29) || return nothing
            rflw, rhfw = _fw2_shp(jsp, geo, d, h)
        end
        tap = _fw2_sf_taper(rhfw, rflw)
        ob = 22 <= jsp <= 30
        y0 = _fw2_sf_yhat_f(4.5f0 / h, tap, rhfw, rflw, 1f0, h, false)[1]
        y0 == 0f0 && return nothing
        f = (ob ? d : dbhib) / y0
        ds = x -> x > h ? 0f0 : _fw2_sf_yhat_f(x / h, tap, rhfw, rflw, f, h, false)[1]
        raw = ob ? (x -> _fw2_brk_ot(jsp, d, ds(x), x, dbtbh)) : ds
        dib = x -> _nvel_taper_cap(raw(x), d)
        dob = x -> _brk_up_dob(jsp, d, h, dbtbh, x, ds(x))
        sd = h <= 15f0 ? _fw2_fwsmall(jsp, h, raw(1f0), dbhib) : -1f0
        hs = ob ? (top -> _fw2_sf_hs(tap, rhfw, rflw, f, h, top; brk = (hu, y) -> _fw2_brk_ot(jsp, d, y, hu, dbtbh))) :
                  (top -> _fw2_sf_hs(tap, rhfw, rflw, f, h, top))
        return NvelTaper(v1(dib, sd), dib, dob, (top, st) -> max(hs(top) - st, 0f0))
    elseif mdl == "CUR" || mdl == "DEM"
        k = eq == "A16CURW351" ? R10_RA : _r10_kind(SubString(eq, 8, 10))
        dibc = x -> _nvel_taper_cap(_r10tap_dib(k, d, h, x), d)
        return NvelTaper(v1(dibc), dibc, zdob, (top, st) -> _cur_lmerch(d, h, top, st, k))
    end
    local dibt
    if mdl == "WO2"
        k5 = _nc_r5tap_sp(SubString(eq, 8, 10)); k5 == 0 && return nothing
        dibt = x -> _nvel_taper_cap(nc_r5tap_dib(k5, d, h, x), d)
    elseif mdl == "CZ2"
        k2 = _r2tap_sp(eq); k2 == 0 && return nothing
        dibt = x -> _nvel_taper_cap(r2tap_dib(k2, d, h, x), d)
    elseif mdl == "JB2"                                                               # R1TAP: every species takes the lodgepole profile
        sp8 = String(SubString(eq, 8, 10)); nf = r1tap_row(a.forst)
        tot = sp8 == "108" ? 0.005454154f0 * r1tap_cff(nf, d, h) * d * d * h : r1tap_other(sp8, d, h, 0f0)[1]
        return NvelTaper(Float32(_nv_anint(tot * 10f0)) * 1f-1, x -> _nvel_taper_cap(r1tap_dib(nf, d, h, x), d), zdob,
                         (top, st) -> max(r1tap_ht(nf, d, h, top) - st, 0f0))
    else
        return nothing
    end
    return NvelTaper(v1(dibt), dibt, zdob, (top, st) -> nc_merlen(dibt, top, h, st))
end

"mrules.f for the profile models: COR, OPT, MINLEN, MERCHL (EVOD 2, MAXLEN 16, TRIM .5)."
function _nv_mrules(eq::AbstractString, a::NvelArg)
    r = a.reg
    r == 1 && return ('Y', 22, 2f0, 8f0)
    r == 3 && return ('Y', 22, 10f0, 10f0)
    r == 6 || r == 7 ? ('N', 23, 2f0, 8f0) : r == 10 ? ('Y', 23, 8f0, 8f0) : ('Y', 22, 2f0, 8f0)
end

function _nv_profile!(o::NvelOut, s::StandState, sp::Int, eq::AbstractString, a::NvelArg)
    d = a.d; h = a.h
    d < 1f0 && (o.ierr = 3; return nothing)
    h < 5f0 && (o.ierr = 4; return nothing)
    o.stump <= 0f0 && a.reg != 6 && (o.stump = 1f0)
    tp = _nv_taper(s, sp, eq, a)
    tp === nothing && (o.ierr = 1; return nothing)
    v = o.vol; v[1] = tp.v1
    cor, opt, minlen, merchl = _nv_mrules(eq, a)
    maxlen = 16f0; trim = 0.5f0; jb2 = SubString(eq, 4, 6) == "JB2"
    jb2 && a.reg == 1 && ((opt, maxlen, minlen, merchl) = (12, 20f0, 10f0, 10f0))    # mrules.f:82-100
    lmerch = tp.lmerch(o.mtopp, o.stump)
    o.ht1 = lmerch + o.stump
    lmerch < merchl && return tp
    l32 = SubString(eq, 4, 5) == "F3" || SubString(eq, 2, 3) in ("61", "62", "32")
    l32 && isodd(trunc(Int, lmerch / (maxlen + trim))) && (minlen = 2f0)
    if lmerch / (maxlen + trim) > 20f0
        o.ierr = 12; return tp
    end
    n = _nvb_numlog(opt, 2, lmerch, maxlen, minlen, trim)
    n == 0 && return tp
    len, n = _nvb_segmnt(opt, 2, lmerch, maxlen, minlen, trim, n)
    for i in 1:min(n, 20); o.loglen[i] = len[i]; end
    o.nologp = n
    # GETDIB (profile.f:1093-1180)
    ht2 = 4.5f0
    st = d > 36f0 && SubString(eq, 4, 6) in ("CUR", "DEM") ? d / 36f0 : o.stump
    o.stump = st
    for i in 0:n
        i > 0 && (ht2 = (i == 1 ? st : ht2) + trim + o.loglen[i])
        dib = tp.dib(ht2)
        i == n && dib < o.mtopp && (dib = o.mtopp)
        o.logdia[i + 1, 2] = dib; o.logdia[i + 1, 3] = tp.dob(ht2)
        o.logdia[i + 1, 1] = _fw2_dclass(dib)
        o.bolht[i + 1] = ht2
    end
    lv = o.logvol; ld = o.logdia
    if a.bfpflg
        for i in 1:n
            x = _scrib(ld[i + 1, 1], o.loglen[i], cor)
            lv[1, i] = cor == 'Y' ? x * 10f0 : _nv_anint(x)
            v[2] += lv[1, i]
            lv[7, i] = nvel_intl14(ld[i + 1, 1], o.loglen[i])
            v[10] += lv[7, i]
        end
        if l32                                                                        # profile.f:466-545 32-ft Scribner on pairs of 16-ft logs
            for i in 2:2:n
                x = _scrib(Float32(trunc(Int, ld[i + 1, 2])), o.loglen[i] + o.loglen[i - 1], cor)
                if a.reg == 7
                    lv[1, i - 1] = _nv_anint(x / 2f0); lv[1, i] = x - lv[1, i - 1]
                else
                    r = lv[1, i] / (lv[1, i] + lv[1, i - 1])
                    lv[1, i] = r == 0.5f0 ? Float32(trunc(Int, x * r)) : _nv_anint(x * r)
                    lv[1, i] <= 0f0 && (lv[1, i] = 1f0)
                    lv[1, i - 1] = _nv_anint(x - lv[1, i])
                    cor == 'Y' && (lv[1, i - 1] *= 10f0; lv[1, i] *= 10f0)
                end
            end
            if isodd(n)
                x = a.reg == 7 && o.loglen[n] < 16f0 ? 0f0 : _scrib(Float32(trunc(Int, ld[n + 1, 2])), o.loglen[n], cor)
                lv[1, n] = cor == 'Y' ? x * 10f0 : x
            end
            v[2] = 0f0
            for i in 1:n; v[2] += lv[1, i]; end
        end
        v[2] = max(v[2], 0f0); v[10] = max(v[10], 0f0)
    end
    for i in 1:n
        x = 0.00272708f0 * (ld[i, 1] * ld[i, 1] + ld[i + 1, 1] * ld[i + 1, 1]) * o.loglen[i]
        lv[4, i] = _nv_anint(x * 10f0) / 10f0
        v[4] += lv[4, i]
    end
    if jb2 && !endswith(eq, "108")                                                    # VOLRATIO (profile.f:547-556, :642-651)
        mer = r1tap_other(String(SubString(eq, 8, 10)), d, h, o.mtopp)[2]; cub = 0f0
        for i in 1:n; cub += 0.00272708f0 * (ld[i, 1] * ld[i, 1] + ld[i + 1, 1] * ld[i + 1, 1]) * o.loglen[i]; end
        a.bfpflg && (v[2] = max(mer * (v[2] / cub), 0f0); v[10] = max(mer * (v[10] / cub), 0f0))
        v[4] = max(mer, 0f0)
    end
    o.tlogs = n
    return tp
end

# ---------------------------------------------------------------------------------------------------------------------
# DVEST (dvest.f), R4VOL (r4vol.f), R6VOL (r6vol.f), BLMVOL (blmvol.f), R10VOL (r10vol.f, r10volo.f).
# ---------------------------------------------------------------------------------------------------------------------
@inline _nv_r3(x::Float32) = Float32(_nv_anint(x * 1000f0) / 1000f0)
@inline _nv_spcd(eq::AbstractString) = something(tryparse(Int, SubString(eq, 8, 10)), 0)

function _nv_dve!(o::NvelOut, eq::AbstractString, a::NvelArg)
    v = o.vol; d = a.d; h = a.h; board = a.prod == "01"
    r = nvel_dve(eq, d, h; board = board, live = a.live, mtopp = o.mtopp, bark = a.bark, fclass = a.fclass)
    v[1] = r.v1; v[2] = r.v2; v[4] = r.v4; v[7] = r.v7; v[10] = r.v10
    c1 = eq[1]; g = SubString(eq, 2, 3)
    if c1 == '1'
        if g == "01" || g == "07"
            o.stump = 1f0
        elseif (k = _r1kemp_ispec(g, SubString(eq, 8, 10))) != 0
            v[3] = k == 8 && !a.live ? 30f0 : 10f0                                    # BFNET (r1kemp.f:361-362)
            v[5] = v[1]                                                               # CBSAW with NONSAW 0
        end
        v[6] = v[4] / 90f0
    elseif c1 == '2'
        v[6] = (v[4] + v[7]) / 90f0
    elseif c1 == '3'
        board || (v[6] = v[4] / 79f0)
        w = cr_dve_vol(eq, d, h; unt = board ? 1 : 3, fclass = a.fclass)
        v[15] = max(w[15], 0f0)
    elseif c1 == '5'
        w = Ref((0f0, 0f0)); nc_r5harv_vol(eq, d, h, o.mtopp; split = w)
        v[4], v[7] = w[]; v[6] = v[4] / 90f0
    elseif c1 == '4' || c1 == 'A'
        v[6] = v[4] / 90f0
    elseif c1 == '6'
        v[3] = v[2]
    end
    v[2] = _nv_anint(v[2]); v[10] = _nv_anint(v[10]); v[6] = _nv_r3(v[6]); v[9] = _nv_r3(v[9])
    return
end

"R4MATTAPER (r4vol.f): (STUMPD, BUTTCF, CF0, B), or nothing."
function _nv_r4mat(eq::AbstractString, d::Float32, h::Float32)
    ii = _tt_r4_ii(SubString(eq, 8, 10), SubString(eq, 1, 3))
    (ii == 0 || d < 1f0 || h <= 5f0) && return nothing
    tht = h - 1f0
    ht67 = TT_R4C1[ii] * fpow(d, TT_R4C2[ii]) * fpow(tht, TT_R4C3[ii])
    buttcf = TT_R4C5[ii] * d + TT_R4C4[ii]
    stumpd = fpow(buttcf * buttcf * tht / (tht - 4f0), 0.5f0)
    d67 = TT_R4C7[ii] * d * (2f0 / 3f0) + TT_R4C6[ii]
    cf0 = 0.002727f0 * (ht67 * (stumpd * stumpd) + (d67 * d67) * tht)
    f = cf0 / (0.005454f0 * (stumpd * stumpd) * tht)
    return (stumpd, buttcf, cf0, (1f0 - f) / (2f0 * f))
end

function _nv_r4vol!(o::NvelOut, eq::AbstractString, a::NvelArg)
    v = o.vol; d = a.d; h = a.h
    h <= 4.5f0 && (o.ierr = 4; return)
    tht = h - 1f0
    if tht <= 5f0
        v[1] = d * d * h * 0.00272708f0
        return
    end
    m4 = _nv_r4mat(eq, d, h)
    m4 === nothing && (o.ierr = 1; return)
    stumpd, buttcf, cf0, b = m4
    trm = 0.5f0
    at(x) = stumpd * fpow((tht - x) / tht, b)
    cls(x) = Float32(trunc(Int, x + 0.499f0))
    bf = 0f0; cf = 0f0
    local dlg, dsm, dibl, dibs, n, toplen, totlgs, merlen
    for m in 1:3
        dlg = zeros(Float32, 20); dsm = zeros(Float32, 20); dibl = zeros(Float32, 20); dibs = zeros(Float32, 20)
        n = 0; toplen = 0f0; totlgs = 0f0; merlen = 0f0
        top = o.mtopp < 6f0 && m == 1 ? 6f0 : o.mtopp <= 0f0 ? 1f0 : o.mtopp
        (m == 1 ? top >= stumpd : top >= buttcf) && continue
        dr = top / stumpd; dr <= 0f0 && (dr = 0.0001f0)
        merlen = tht - tht * fpow(dr, 1f0 / b)
        merlen < 2.5f0 && continue
        totlgs = merlen / 16.5f0
        toplen = (totlgs - trunc(Int, totlgs)) * 16.5f0
        if toplen < 2.5f0
            toplen = totlgs >= 1f0 ? 16.5f0 : 0f0
            totlgs = Float32(trunc(Int, totlgs))
        else
            k = findfirst(L -> toplen < Float32(L) + trm, 4:2:16)
            toplen = k === nothing ? 16.5f0 : Float32((4:2:16)[k] - 2) + trm
        end
        totlgs > 0f0 || continue
        totlgs = Float32(trunc(Int, totlgs)) + (toplen < 16.5f0 ? 1f0 : 0f0)
        merlen = (totlgs - 1f0) * 16.5f0 + toplen
        n = trunc(Int, totlgs)
        n > 20 && (o.ierr = 12; fill!(v, 0f0); return)
        for i in 1:n
            i == 1 ? (dibl[1] = m == 1 ? stumpd : buttcf; dlg[1] = cls(dibl[1])) : (dlg[i] = dsm[i - 1]; dibl[i] = dibs[i - 1])
            len = i == n ? toplen - trm : 16f0
            dibs[i] = at(i == n ? merlen : 16.5f0 * Float32(i)); dsm[i] = cls(dibs[i])
            if m == 1
                k = trunc(Int, dsm[i] - 5f0)
                k > 70 && (o.ierr = 4; fill!(v, 0f0); return)
                x = a.reg == 7 ? _scrib(dsm[i], len, 'N') : _scribc(k, trunc(Int, len / 2f0))
                o.logvol[1, i] = a.reg == 7 ? x : x * 10f0
                bf += x
                o.logvol[7, i] = nvel_intl14(dsm[i], 16f0)
                v[10] += o.logvol[7, i]
            elseif m == 3
                x = Float32(trunc(Int, 0.002727f0 * (dlg[i] * dlg[i] + dsm[i] * dsm[i]) * len * 10f0 + 0.499f0)) / 10f0
                o.logvol[4, i] = x; cf += x
            end
        end
    end
    v[1] = cf0
    a.bfpflg && (v[2] = a.reg == 7 ? bf : bf * 10f0)
    v[4] = cf
    o.nologp = totlgs; o.tlogs = Int(_nv_anint(totlgs))
    o.logdia[1, 1] = dlg[1]; o.logdia[1, 2] = dibl[1]; o.bolht[1] = 1f0
    for i in 1:n
        o.logdia[i + 1, 1] = dsm[i]; o.logdia[i + 1, 2] = dibs[i]
        o.loglen[i] = i == n ? toplen - trm : 16f0
        o.bolht[i + 1] = o.bolht[i] + o.loglen[i] + 0.5f0
    end
    v[15] = o.logdia[n + 1, 2]^2 * (h - o.bolht[n + 1]) * 0.002727f0
    return
end

function _nv_r6vol!(o::NvelOut, eq::AbstractString, a::NvelArg)
    v = o.vol; d = a.d; h = a.h; fc = a.fclass
    zone = startswith(eq, "632") ? 2 : 1
    o.mtopp == 0f0 && (o.mtopp = 6f0)
    dbtbh = d * (1f0 - a.bark); dbhib = d - dbtbh
    if h <= (zone == 1 ? 17.3f0 : 33.6f0)
        v[1] = 0.00272708f0 * (dbhib * dbhib) * h
        return
    end
    v[1] = bm_r6vol3(d, dbtbh, fc, h, zone)
    dbhib < o.mtopp && return
    intl = Ref(0f0)
    if zone == 1
        xlogs, ld1, xl, ld2, sl = bm_r6dibs(d, fc, o.mtopp, h)
        lv1, lv4 = bm_r6vol1(d, fc, xlogs, ld1)
    else
        xlogs, ld1, xl = r6dibs_zone2(d, fc, o.mtopp, h)
        ld2 = Float32.(ld1); sl = zeros(Float32, 20)
        lv1, lv4 = r6vol1_zone2(d, xlogs, ld1, intl)
    end
    o.ht1 = 1f0
    for k in 1:20; o.ht1 += xl[k]; end
    if startswith(eq, "628")                                                          # r6fix.f
        x = 0.1909f0 + (0.0006f0 * d) + (0.1349f0 * flog(h)) - (0.0002f0 * Float32(fc))
        for k in 1:20; lv1[k] = bm_anint(lv1[k] * x); end
    end
    nl = trunc(Int, xlogs); n = xlogs - nl > 0f0 ? nl + 1 : nl
    for i in 1:20; o.loglen[i] = i <= n ? Float32(trunc(Int, sl[i])) : sl[i]; end
    for i in 1:n
        o.logvol[1, i] = bm_anint(lv1[i]); v[2] += o.logvol[1, i]
        o.logvol[4, i] = bm_anint(lv4[i] * 10f0) / 10f0; v[4] += o.logvol[4, i]
        if zone == 1
            x = nvel_intl14(Float32(ld1[i]), i <= nl ? 16f0 : 8f0)
            o.logvol[7, i] = x; v[10] += _nv_anint(x)
        end
    end
    zone == 2 && (v[10] = intl[])
    o.nologp = n; o.tlogs = n
    for i in 1:20
        o.logdia[i, 1] = ld1[i]; o.logdia[i, 2] = ld2[i]
    end
    for i in n:-1:1; o.logdia[i + 1, 1] = o.logdia[i, 1]; o.logdia[i + 1, 2] = o.logdia[i, 2]; end
    o.logdia[1, 1] = 0f0; o.logdia[1, 2] = 0f0
    return
end

function _nv_blm!(o::NvelOut, eq::AbstractString, a::NvelArg)
    v = o.vol; d = a.d
    a.fclass <= 0 && (o.ierr = 2; return)
    a.h <= 0f0 && (o.ierr = 4; return)
    tth = a.h + 1.5f0
    tapequ, prof = _blm_tapeq(eq)
    dbhib = _blm_double_bark(tapequ, d)
    dbhib <= 0.0001f0 && (o.ierr = 14; return)
    o.mtopp <= 0f0 && (o.mtopp = _nv_anint((0.184f0 * d) + 2.24f0))
    if tth <= 17.8f0 || Float32(trunc(sqrt(dbhib * dbhib - (dbhib * dbhib) * 17.3f0 / tth) + 0.5f0)) < o.mtopp
        v[1] = 0.00272708f0 * (dbhib * dbhib) * tth
        return
    end
    d17 = _nv_anint((d * Float32(a.fclass)) / 100f0)
    v[1] = _blm_tcub(prof, d, tth, d17, 16.3f0)
    lm = _blm_mlen(prof, tth, d, d17, 1f0, o.mtopp, 16.3f0)
    o.ht1 = lm + 1f0
    lm < 8f0 && return
    lm / 16.3f0 > 20f0 && (o.ierr = 12; return)
    n = _nvb_numlog(23, 2, lm, 16f0, 8f0, 0.3f0)
    len, n = _nvb_segmnt(23, 2, lm, 16f0, 8f0, 0.3f0, n)
    ld = o.logdia
    n > 0 && (ld[1, 2] = dbhib)
    ht = 1f0
    for i in 1:n
        o.loglen[i] = len[i]
        ht = ht + 0.3f0 + len[i]
        ld[i + 1, 2] = _blm_tap(d, tth, ht, d17, 16.3f0, prof)
        i == n && ld[n + 1, 2] < o.mtopp && (ld[n + 1, 2] = o.mtopp)
    end
    o.nologp = n; o.tlogs = n
    ld[1, 2] = dbhib; ld[1, 1] = _nv_anint(dbhib)
    for i in 1:n
        dib = _nv_anint(ld[i + 1, 2]); ld[i + 1, 1] = dib
        if a.bfpflg
            o.logvol[1, i] = _nv_anint(_scrib(dib, len[i], 'N')); v[2] += o.logvol[1, i]
            v[10] += nvel_intl14(dib, len[i])
        end
        x = 0.00272708f0 * (ld[i, 1] * ld[i, 1] + dib * dib) * len[i]
        o.logvol[4, i] = _nv_anint(x * 10f0) / 10f0; v[4] += o.logvol[4, i]
    end
    return
end

function _nv_r10vol!(o::NvelOut, eq::AbstractString, a::NvelArg)
    v = o.vol; d = a.d; h = a.h
    o.mtopp <= 0f0 && (o.mtopp = 6f0)
    if _ak_r10_is_small(d, h)
        v[1], v[4] = _ak_r10vol_small(d, h)
        if d > 3.5f0 && h >= 18f0
            o.logvol[4, 1] = v[4]; o.logdia[2, 1] = o.mtopp; o.nologp = 1f0; o.tlogs = 1
        end
        v[14] = 0.0001f0
        return
    end
    n, ld, span, cl = _r10tapo_logs(d, h, o.mtopp)                                    # R10VOLO
    bk = _r10_bb(d, h); st = d > 36f0 ? d / 36f0 : 1f0
    for i in 0:n
        sh = i == 0 ? 4.5f0 : i < n ? st + Float32(i) * 16.3f0 : (cl + st) + 16.3f0 * Float32(n - 1)
        rh, r32 = _r10_rhclamp((h - sh) / (h - 4.5f0))
        o.logdia[i + 1, 2] = fpow(max(_r10_dd2mi(rh, r32, d, h), 0f0) * bk, 0.5f0) * d
        o.logdia[i + 1, 1] = ld[i + 1]
        i > 0 && (o.loglen[i] = span[i])
    end
    o.nologp = n; o.tlogs = n
    if a.bfpflg
        logs = NTuple{2,Float32}[]
        v[2] = eq[3] == '2' ? _r10_bftong(n, ld, cl; logs = logs) : _r10_bfchug(n, ld, cl; logs = logs)
        for i in 1:n
            i <= length(logs) && (o.logvol[1, i] = logs[i][2])
            v[10] += nvel_intl14(ld[i + 1], span[i])
        end
    end
    for i in 1:n
        x = (0.00272708f0 * (ld[i] * ld[i] + ld[i + 1] * ld[i + 1])) * span[i]
        o.logvol[4, i] = _nv_anint(x * 10f0) / 10f0; v[4] += o.logvol[4, i]
    end
    v[1] = _r10tco(d, h)
    return
end

# NVBC (nsvb.f): `nvbc_fia!` hands its logs and results over while it computes them.
function _nv_nvb_open!(o::NvelOut, dib::Float32, stump::Float32, mtopp::Float32)
    o.logdia[1, 2] = dib; o.logdia[1, 1] = _nv_anint(dib); o.bolht[1] = 4.5f0; o.stump = stump; o.mtopp = mtopp
end
function _nv_nvb_logs!(o::NvelOut, logst::Int, n::Int, len, ht2::Float32, trim::Float32, cor::Char, dibat)
    v = o.vol; o.tlogs = logst + n
    for k in 1:n
        i = k + logst; o.loglen[i] = len[k]; ht2 = ht2 + trim + len[k]
        dib = dibat(ht2); o.logdia[i + 1, 2] = dib; dib = _nv_anint(dib); o.logdia[i + 1, 1] = dib; o.bolht[i + 1] = ht2
        x = _scrib(dib, len[k], cor); o.logvol[1, i] = cor == 'Y' ? x * 10f0 : _nv_anint(x)
        o.logvol[7, i] = nvel_intl14(dib, len[k])
        logst > 0 ? (v[12] += o.logvol[1, i]) : (v[2] += o.logvol[1, i]; v[10] += o.logvol[7, i])
    end
end
function _nv_nvb_close!(o::NvelOut, lvol, cullk::Float32, v1::Float32, v14::Float32, v15::Float32, v4::Float32, v7::Float32, nologp::Int, regn::Int,
                        ht1::Float32, ht2::Float32)
    v = o.vol
    for i in 1:20; o.logvol[4, i] = lvol[i]; o.logvol[1, i] *= cullk; o.logvol[7, i] *= cullk; end
    v[1] = v1; v[2] *= cullk; v[10] *= cullk; v[4] = v4; v[7] = v7; v[14] = v14; v[15] = v15
    v[6] = _nv_r3(v4 / (regn in (3, 8, 9) ? 79f0 : 90f0))
    o.nologp = nologp; o.ht1 = ht1; o.ht2 = ht2
end

# ---------------------------------------------------------------------------------------------------------------------
# VOLINIT
# ---------------------------------------------------------------------------------------------------------------------

# CALCDIA2 (calcdia.f): inside-bark diameter at the stump, for VOL(14)
function _nv_stumpdib(o::NvelOut, eq::AbstractString, a::NvelArg, tp, r9)::Float32
    d = a.d; h = a.h; st = o.stump
    (d < 1f0 || h < 5f0) && return 0f0
    mdl = SubString(eq, 4, 6)
    tp isa NvelTaper && return tp.dib(st)
    if mdl == "CLK"
        return r9 isa _R9State ? _nv_dib(r9, eq[1] == '8', st) : r9 === nothing ? 0f0 : r9(st)
    elseif mdl == "BEH"
        d17 = (d * Float32(a.fclass)) / 100f0
        if eq[1] == 'B'
            return _blm_tap(d, h, st, _nv_anint(d17), 16.3f0, _blm_tapeq(eq)[2])
        end
        h1 = h - (startswith(eq, "632") ? 32.6f0 : 16.3f0) - 1f0
        h1 <= 0f0 && return 0f0
        hr = (h - st) / h1
        return d17 * (hr / (0.62f0 * hr + 0.38f0))
    elseif mdl == "MAT"
        m = _nv_r4mat(eq, d, h)
        m === nothing && return 0f0
        return st <= 1f0 ? m[1] : m[1] * fpow(((h - 1f0) - (st - 1f0)) / (h - 1f0), m[4])
    end
    st >= 4.5f0 && return 0f0
    _, da, db = _stumpcoef(_nv_spcd(eq))                                              # STUMPDIA (stump.f)
    return d * da + d * db * (4.5f0 - st) / (st + 1f0)
end

"""
    nvel_out(s, sp, eq, a, stump, mtopp) -> NvelOut

VOLINIT (volinit.f) for equation `eq` with everything it returns.
"""
function nvel_out(s::StandState, sp::Int, eq0::AbstractString, a::NvelArg, stump::Float32, mtopp::Float32)::NvelOut
    o = NvelOut(stump, mtopp); v = o.vol
    eq = String(rstrip(eq0))
    if a.h < 1f0 && a.brkht < 1f0; o.ierr = 4; return o; end                          # VOLINITNVB
    if a.d < 1f0; o.ierr = 3; return o; end
    if length(eq) < 10; o.ierr = 1; return o; end
    mdl = SubString(eq, 4, 6); c1 = eq[1]; tp = nothing; r9 = nothing
    if mdl == "CLK" && (c1 == '9' || c1 == '8')
        r9 = _r8_oldclark(eq) ? _nv_r8old!(o, eq, a) : _nv_r9clark!(o, eq, a)
        if c1 == '8' ? (a.forst in (8, 9, 10) || (a.forst == 12 && a.idist != 2)) :
                       a.forst in (4, 5, 8, 11, 12, 14, 19, 20, 21, 22, 24, 30)
            v[2] = v[10]
        end
    elseif startswith(eq, "NVB")
        nvbc_fia!(zeros(Float32, 15), eq, a.reg, a.d, a.h, mtopp, a.mtops, stump, a.prod, a.brkht, a.live ? 'L' : 'D', a.cr, a.cull, a.decay,
                  a.fia; ctype = a.ctype, prov = a.prov, out = o)
        return o                                                                      # NVBC, not VOLINIT
    elseif mdl == "CHO"
        ok, v[1], v[4], v[7] = _fiavbc_woodland_volinit(eq, a.reg, a.d, a.h, mtopp, a.prod, a.fclass)
        ok || (o.ierr = 3)
        a.wdl && a.cull > 0f0 && (v[1] *= 1f0 - a.cull / 100f0; v[4] *= 1f0 - a.cull / 100f0)
        return o                                                                      # volinit.f:201-219
    elseif (mdl == "CUR" || mdl == "DEM") && (startswith(eq, "A01") || startswith(eq, "A02") || (a.reg == 10 && _ak_r10_is_small(a.d, a.h)))
        _nv_r10vol!(o, eq, a)
    elseif mdl in ("FW2", "F32", "WO2", "CZ2", "CUR", "DEM", "JB2") || (mdl == "MAT" && a.reg == 4 && a.forst == 17)
        tp = _nv_profile!(o, s, sp, eq, a)
    elseif mdl == "MAT"
        _nv_r4vol!(o, eq, a)
    elseif c1 == 'B' && mdl == "BEH"
        _nv_blm!(o, eq, a)
    elseif c1 == '6' && mdl == "BEH"
        _nv_r6vol!(o, eq, a)
    elseif mdl == "DVE" && c1 == '9'                                                  # R9VOL (r9vol.f)
        r = r9vol_dvee(_nv_spcd(eq), parse(Int, SubString(eq, 1, 3)), a.forst, a.d, a.h, a.prod == "01", o.mtopp; bfpflg = a.bfpflg, spflg = a.spflg)
        v[1] = r[1]; v[2] = r[2]; v[4] = r[3]; v[7] = r[4]; v[10] = r[5]; o.ht1 = r[6]; o.ht2 = r[7]
        v[1] > 0f0 && (v[14] = 0.001f0)
        if a.spflg && a.prod == "01" && r[7] > 0f0                                    # cords, CRD
            q = 0.001f0 * (a.d * a.d) * (1.9f0 + 0.01f0 * a.d) * (0.208f0 * r[7] - 0.009984f0 * (r[7] * r[7]) + 0.04f0 / r[7])
            if r[6] > 0f0; x = r[6] / r[7] * 100f0; q = (98.461f0 - 1.394f0 * x + 0.004f0 * (x * x)) * 0.01f0 * q; end
            v[9] = _nv_r3(max(q, 0f0))
        end
    elseif mdl == "DVE" && c1 == '8'                                                  # R8VOL (r8vol.f): no log arrays
        r = nvel_r8vol(eq, _nv_spcd(eq), a.forst, a.d, a.h, a.prod == "01"; out = o)
        v[2] = r[2]; v[4] = r[3]; v[7] = r[4]; o.ht1 = r[6]
        o.h = _nv_htafter(eq, a.forst, a.d, a.h)
    elseif mdl == "DVE"
        _nv_dve!(o, eq, a)
    elseif mdl == "TRF"                                                               # PNWTARIF has no log arrays among its arguments (volinit.f:298-300)
        w = zeros(Float32, 3); r = nvel_tarif(eq, a.d, a.h, o.mtopp; rest = w)
        v[1] = r.v1; v[2] = r.v2; v[4] = r.v4; v[7] = r.v7; v[10] = r.v10
        v[14] = max(w[1] - w[2], 0f0); v[15] = max(w[2] - w[3], 0f0)
    elseif mdl == "CZ3"                                                               # profile.f:239-242: FVS gives no upper-stem diameter
        o.ierr = a.h < 5f0 ? 4 : 9
    elseif mdl == "SN2"                                                               # volinit.f:485, r12vol.f:38: FVS gives no merch height
        o.ierr = a.fclass == 0 ? 2 : a.d <= 1f0 ? 3 : 4
    else
        o.ierr = 1
    end
    v[7] < 0f0 && (v[7] = 0f0)
    o.ierr > 0 && return o
    if v[14] <= 0f0 && o.stump > 0f0
        dib = _nv_stumpdib(o, eq, a, tp, r9)
        dib > 0f0 && (v[14] = 0.005454154f0 * dib^2 * o.stump)
        if v[14] <= 0f0                                                               # RAILEVOL (stump.f)
            _, da, db = _stumpcoef(_nv_spcd(eq)); ab = da - db; hu = o.stump < 0.01f0 ? 1f0 : o.stump
            v[14] = 0.0054541539f0 * a.d * a.d * (((ab * ab * hu + 11f0 * db * ab * flog(hu + 1f0)) - 30.25f0 / (hu + 1f0) * (db * db)) -
                                                  ((ab * ab * 0f0 + 11f0 * db * ab * flog(0f0 + 1f0)) - 30.25f0 / (0f0 + 1f0) * (db * db)))
        end
    end
    n = o.tlogs
    if n > 0 && o.logdia[n + 1, 2] > 0f0 && v[15] == 0f0
        m = o.bolht[n + 1] > 0f0 ? o.bolht[n + 1] : o.ht2 > 0f0 ? o.ht2 : o.ht1
        if m <= 0f0
            m = o.stump
            for i in 1:n; m = m + o.loglen[i] + 0.5f0; end
        end
        v[15] = 0.002727f0 * o.logdia[n + 1, 2] * o.logdia[n + 1, 2] * (a.h - m)
    end
    v[15] < 0f0 && (v[15] = 0f0)
    a.reg == 3 && (v[6] = v[4] / 80f0)
    a.reg == 6 && (v[6] = trunc((v[4] / 102.4f0) * 10f0) / 10f0)
    a.reg == 2 && o.mtopp == 0.1f0 && v[1] > 0f0 && (v[4] = v[1])
    v[1] < 0f0 && (v[1] = 0f0)
    a.wdl && a.cull > 0f0 && (v[1] *= 1f0 - a.cull / 100f0; v[4] *= 1f0 - a.cull / 100f0)   # VOLINITNVB
    return o
end
