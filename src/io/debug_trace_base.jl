# =============================================================================
# debug_trace_base.jl — the DEBUG text of the base routines that FVSjl computes in another form, or many times over: SDICAL and its
# entry points, SDICHK, DENSE, PTBAL, STKVAL. Each function here is called where Fortran calls the routine, does nothing unless the
# routine's name is on a DEBUG card, and changes nothing: it repeats the arithmetic for the text alone.
# =============================================================================

# /WORKCM/ WK4, printed by SDICLS whatever it holds: the array is scratch, never reset, not even between stands. Kept in Fortran's
# record numbers from the first DEBUG card on. What is in it: CUTS leaves the removed trees (grincr.f:308), DGDRIV the climate factor (1).
dbg_wk4(s)::Union{Nothing,Vector{Float32}} = dbg_any(s) ? (d = _mrep(s).dbstk::DbStack; d.wk4) : nothing
"CUTS starts with WK3 = 0; the second call of `cuts!` in a cycle keeps what the first one left."
function dbg_wk4_cuts!(s)
    k = (objectid(s), dbg_icyc(s)); x = dbg_saved(s); get(x, :wk4_cuts, nothing) == k && return
    x[:wk4_cuts] = k; dbg_wk4!(s, _ -> 0f0)
    return
end
"The stand of a restart file is a new object: what the first call of CUTS in this cycle left is still its own."
function dbg_cuts_rekey!(s)
    x = dbg_saved(s); k = (objectid(s), dbg_icyc(s)); w = get(x, :wk4_cuts, nothing); c = get(x, :cuts, nothing)
    (w !== nothing && w[2] == k[2]) && (x[:wk4_cuts] = k)
    (c isa DbgCuts && c.key[2] == k[2]) && (c.key = k)
    return
end
# TREDEL after a cut: TREMOV swaps WK3 of the two records (tremov.f:96, :150), and WK4 is WK3 (grincr.f:306-308).
_dbg_wk4_hook(s, h) = (iv, ir) -> (h === nothing || h(iv, ir); w = dbg_wk4(s); x = w[iv]; w[iv] = w[ir]; w[ir] = x; nothing)
dbg_wk4_new!(s, n0::Int) = (w = dbg_wk4(s); w === nothing || (for i in n0+1:s.trees.n; w[i] = s.trees.htimlt[i]; end); nothing)
dbg_wk4!(s, f, n::Int = variant_maxtre(s.variant)) = (w = dbg_wk4(s); w === nothing || (for i in 1:n; w[i] = f(i); end); nothing)

"STATS sums the cubic and the board feet of the points in WK4 (stats.f:43-44, EQUIVALENCE)."
dbg_wk4_stats!(s, cf, bf) = (p = variant_maxplt(s.variant); dbg_wk4!(s, i -> i <= p ? get(cf, i, 0f0) : get(bf, i - p, 0f0), 2p))

dbg_lstart(s)::Bool = Int(s.control.cycle) == 0 && dbg_icyc(s) <= 1 && !(_mrep(s).sec !== nothing && (_mrep(s).sec::DbgSections).steps === _DBG_STEPS)
# IREC2: the dead records of the inventory fill the arrays from MAXTRE (3000, bc 4000, on 6000) downwards, until fvs.f:345
_dbg_maxtp1(v)::Int = variant_maxtre(v) + 1
dbg_irec2(s)::Int = _dbg_maxtp1(s.variant) - (dbg_lstart(s) ? Int(s.trees.ndead) : 0)
_dbg_rec(s, i::Integer)::Int = i <= s.trees.n ? Int(i) : _dbg_maxtp1(s.variant) - (Int(i) - s.trees.n)      # Fortran's number of record i
# IND1 with the dead records of the inventory in their places, as SETUP left it
function _dbg_ind1(s, dead::Bool)::Vector{Int}
    t = s.trees; nd = Int(t.ndead)
    (dead && nd > 0) || return Int[i for i in _ind1_order(s)]
    q = s.calib.input_seq; n = t.n + nd
    return sort!(collect(1:n); by = i -> (Int(t.species[i]), length(q) == n ? Int(q[i]) : i))
end
_dbg_pmsdiu(s)::Float32 = (p = s.plot.pct_sdimax_mort_hi; p > 0f0 ? p : 0.85f0)

"SDICAL (sdical.f:93-226); `dead`: ITRN still counts the dead records of the inventory."
function dbg_sdical!(s, iwho::Int = 0; dead::Bool = false)
    D = dbg(s, "SDICAL"); (D || dbg(s, "CLMAXDEN")) || return
    m = _mrep(s); out = m.out; D || (m.out = IOBuffer())                    # the name CLMAXDEN alone: only the text of that call
    t = s.trees; p = s.plot; nd = dead && t.n > 0 ? Int(t.ndead) : 0; nsp = nspecies(s.variant); i2 = dbg_irec2(s); ls = dbg_lstart(s)
    rpt(s, "(' ENTERING SUBROUTINE SDICAL CYCLE =',I4,' ITRN=',I4,' IREC1=',I4,' IREC2=',I4)", dbg_icyc(s), t.n + nd, t.n, i2)
    np = trunc(Int, p.pi); ba = zeros(Float32, nsp); bap = zeros(Float32, nsp, max(np + 10, 1)); tot = 0f0
    if t.n + nd > 0
        for (k, i) in enumerate(_dbg_ind1(s, dead))
            i > t.n && continue
            sp = Int(t.species[i]); d = t.dbh[i]; x = 0.0054542f0 * d * d * t.tpa[i]; ba[sp] += x; tot += x
            ip = Int(t.plot_id[i]); 1 <= ip <= size(bap, 2) && (bap[sp, ip] += x)
            rptl(s, " SDICAL II,I,ISPC,DBH,PROB,TREEBA,", "BAXSP,TOTBA= ", k, i, sp, d, t.tpa[i], x, ba[sp], tot)
        end
        rptl(s, " IWHO,LSTART,IREC2= ", iwho, ls, i2)
        if iwho == 1 && ls
            for j in t.n+Int(t.ndead):-1:t.n+1
                sp = Int(t.species[j]); d = t.dbh[j]; dp = dead_prob(s, j, t.n) / dead_fintr(s); ii = _dbg_rec(s, j)
                rptl(s, " II,ISPC,IMC,DBH,DPROB= ", ii, sp, t.mort_code[j], d, dp)
                t.mort_code[j] == 7 || continue
                x = 0.0054542f0 * d * d * dp; ba[sp] += x; tot += x
                rptl(s, " SDICAL II,ISPC,DBH,DPROB,TREEBA,", "BAXSP,TOTBA= ", ii, sp, d, dp, x, ba[sp], tot)
            end
        end
        rpt(s, "(' BAXSP(1-MAXSP) =',10(11F10.4,/' ',16X))", ba...)
        rpt(s, "(' TOTAL BA = ',F10.4)", tot)
    end
    xmax = 0f0
    if tot <= 0f0
        xmax = 1f0
    else
        for sp in 1:nsp; xmax += p.sp_sdi_def[sp] * ba[sp]; end
        xmax /= tot
    end
    for ii in 1:np+10
        x = 0f0; b = 0f0
        for sp in 1:nsp; x += p.sp_sdi_def[sp] * bap[sp, ii]; b += bap[sp, ii]; end
        rptl(s, " SDICAL - NPNT, II, PNTBA, XMAXPT =", np, ii, b, b == 0f0 ? xmax : x / b)
    end
    if s.control.lbamax
        tem = _dbg_pmsdiu(s); tem > 1f0 && (tem /= 100f0); xmax = s.control.ba_max / (0.5454154f0 * tem)
    end
    rptl(s, " CALLING CLMAXDEN,", " CURRENT SDI MAXIMUM = ", xmax)
    icyc = dbg_icyc(s)
    m.out = out; m.e[:tr_sdical] = true
    icyc >= 1 && (xmax = clim_sdical_xmax(s, xmax, Float32(cycle_period_at(s.control, min(icyc, max(Int(s.control.ncycle_eff), 1)) - 1)); icyc = icyc))
    m.e[:tr_sdical] = false
    D && rptl(s, " LEAVING SDICAL, SDI MAXIMUM = ", xmax)
    return
end

_dbg_incl(s, jsp::Int, sp::Int)::Bool = jsp < 0 ? (!s.control.leave_species[sp] && sp in s.control.sp_groups[-jsp]) : jsp == sp && !s.control.leave_species[sp]

"SDICLS (sdical.f:230-347). `wk`: the caller's WK4 of the records (IWHO = 2), else what is in the array."
function dbg_sdicls!(s, jsp::Int = 0, dlo::Float32 = 0f0, dhi::Float32 = 999f0, iwho::Int = 1, jp::Int = 0; dead::Bool = false, wk = nothing, prob = s.trees.tpa)
    dbg(s, "SDICLS") || return
    t = s.trees; n = t.n == 0 ? 0 : t.n + (dead ? Int(t.ndead) : 0); c = s.control            # setup.f:27: ITRN = 0 without a live record
    rpt(s, "(' ENTERING SDICLS (ENTRY PT IN SDICAL) CYCLE =',I4,' ITRN=',I4,' IREC1=',I4,' IREC2=',I4)", dbg_icyc(s), n, t.n, dbg_irec2(s))
    n <= 0 && return
    w = wk === nothing ? dbg_wk4(s) : wk; ord = filter(<=(t.n), _dbg_ind1(s, dead)); stage = c.dbh_stage
    sdsq = 0f0; sprob = 0f0; a = 0f0; b = 0f0; sdic = 0f0; sdic2 = 0f0
    for i in ord
        rptl(s, " IN SDICLS I,IWHO,DBHSTAGE,PROB(I),WK4(I)=", i, iwho, stage, prob[i], w[i])
        t.dbh[i] < stage && continue
        x = iwho == 1 ? prob[i] : w[i]; sdsq += fpow(t.dbh[i], 2f0) * x; sprob += x
    end
    if sprob != 0f0
        k = fpow(10f0, -1.605f0)
        a = k * (1f0 - 1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0)
        b = k * (1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0 - 1f0)
        sdic = sprob * a + b * sdsq
    end
    rptl(s, rpad(" IN SDICLS ITRN,SDSQ,SPROB,SDIC,A,B,JPNUM", 64) * " = ", n, sdsq, sprob, sdic, a, b, jp)
    sdic = 0f0; fp = s.plot.pi - Float32(s.plot.nonstockable)
    for i in ord
        jp > 0 && Int(t.plot_id[i]) != jp && continue
        x = iwho == 1 ? prob[i] : w[i]; jp > 0 && (x *= fp); sp = Int(t.species[i]); d = t.dbh[i]
        (jsp == 0 || _dbg_incl(s, jsp, sp)) && d >= dlo && d < dhi || continue
        d >= c.dbh_zeide && (sdic2 += x * fpow(d / 10f0, 1.605f0))
        d >= stage && (sdic += (a + b * fpow(d, 2f0)) * x)
        rptl(s, " CALC SDIC- I,SDIC,SDIC2,JSPEC,", "ISP,DBH,TPACRE,A,B,= ", i, sdic, sdic2, jsp, sp, d, x, a, b)
    end
    rptl(s, " LEAVING SDICLS SDIC,SDIC2,JPNUM= ", sdic, sdic2, jp)
    return
end

"CCCLS (sdical.f:351-422)."
function dbg_cccls!(s, jsp::Int, dlo::Float32, dhi::Float32, iwho::Int, jp::Int; wk = nothing)
    dbg(s, "CCCLS") || return
    t = s.trees; cra = 0f0; w = wk === nothing ? dbg_wk4(s) : wk
    rptl(s, " ENTERING CCCLS (ENTRY PT IN SDICAL)")
    t.n <= 0 && return
    for i in _dbg_ind1(s, false)
        jp > 0 && Int(t.plot_id[i]) != jp && continue
        sp = Int(t.species[i]); d = t.dbh[i]
        (jsp == 0 ? !s.control.leave_species[sp] : _dbg_incl(s, jsp, sp)) && d >= dlo && d < dhi || continue
        x = iwho == 1 ? t.tpa[i] : w[i]; jp > 0 && (x *= s.plot.pi - Float32(s.plot.nonstockable))
        cw = t.crown_width[i]; cra += cw * cw * x
        rptl(s, " I,JSPEC,ISP,DBH,HT,ICR,TPACRE,", "CWDI,CRA= ", i, jsp, sp, d, t.height[i], t.crown_pct[i], x, cw, cra)
    end
    cc = 100f0 * cra * 0.785398f0 / 43560f0; k = s.control.cc_coef
    cc = 100f0 * (1f0 - fexp(-min(86f0, k * cc)))
    rptl(s, rpad(" LEAVING CCCLS ITRN,CCCL,CRA,JPNUM,", 41) * "CCCOEF= ", t.n, cc, cra, jp, k)
    return
end

"RDCLS (sdical.f:426-531), Curtis' relative density."
function dbg_rdcls!(s, jsp::Int, dlo::Float32, dhi::Float32, iwho::Int, jp::Int; wk = nothing)
    dbg(s, "RDCLS") || return
    t = s.trees; w = wk === nothing ? dbg_wk4(s) : wk; stage = s.control.dbh_stage
    rptl(s, " ENTERING RDCLS (ENTRY PT IN SDICAL)", " JSPEC,DLO,DHI,IWHO,CLSD2,CLSTPA,CRD,JPNUM,TPAFAC,DIAMFAC =", jsp, dlo, dhi, iwho, 0f0, 0f0, 0f0, jp, 0f0, 0f0)
    d2 = 0f0; tp = 0f0; crd = 0f0; tf = 0f0; df = 0f0
    if t.n > 0
        ord = _dbg_ind1(s, false)
        for i in ord
            t.dbh[i] < stage && continue
            x = iwho == 1 ? t.tpa[i] : w[i]; d2 += fpow(t.dbh[i], 2f0) * x; tp += x
        end
        c1 = 0.25f0 * 3.14159f0; c2 = fpow(24f0, 2f0); c4 = 1.5f0 / 2f0; c5 = c1 / c2; c6 = 0.75f0 * 3.14159f0
        if tp > 0f0
            c3 = d2 / tp; tf = c5 * fpow(c3, c4); df = (c6 / c2) * fpow(c3, c4 - 1f0); crd = tp * tf + d2 * df
        end
        rptl(s, " IN RDCLS ALL TREES CRD= ", crd); crd = 0f0
        for i in ord
            jp > 0 && Int(t.plot_id[i]) != jp && continue
            x = iwho == 1 ? t.tpa[i] : w[i]; jp > 0 && (x *= s.plot.pi - Float32(s.plot.nonstockable))
            sp = Int(t.species[i]); d = t.dbh[i]
            (jsp == 0 || _dbg_incl(s, jsp, sp)) && d >= dlo && d < dhi || continue
            d >= stage && (crd += (tf + df * fpow(d, 2f0)) * x)
            rptl(s, " CALC CRD CLASS- I,CRD,JSPEC,", "ISP,DBH,TPACRE= ", i, crd, jsp, sp, d, x)
        end
    end
    rptl(s, " LEAVING RDCLS CRD,JPNUM,CLSD2,CLSTPA,TPAFAC,DIAMFAC= ", crd, jp, d2, tp, tf, df)
    return
end

"RDCLS2 (sdical.f:535-600), SILVAH's relative density: NE only, the other variants write the first line."
function dbg_rdcls2!(s, jsp::Int, dlo::Float32, dhi::Float32, iwho::Int, jp::Int; wk = nothing)
    dbg(s, "RDCLS2") || return
    rptl(s, " ENTERING RDCLS2 (ENTRY PT IN SDICAL)")
    t = s.trees; (s.variant isa Northeast && t.n > 0) || return
    w = wk === nothing ? dbg_wk4(s) : wk; crd = 0f0; eqn = _dbg_ieqn(s)
    for i in _dbg_ind1(s, false)
        jp > 0 && Int(t.plot_id[i]) != jp && continue
        sp = Int(t.species[i]); d = t.dbh[i]
        (jsp == 0 ? !s.control.leave_species[sp] : _dbg_incl(s, jsp, sp)) && d >= dlo && d < dhi && d >= 1f0 || continue
        x = iwho == 1 ? t.tpa[i] : w[i]; jp > 0 && (x *= s.plot.pi - Float32(s.plot.nonstockable))
        eqn[] = Int(_SILVAH_MAPNE[sp]); crd += max(0f0, x * _silvah_poly(_SILVAH_MAPNE[sp], d))
        rptl(s, " I,FIAJSP,JSPEC,ISP,DBH,HT,TPACRE,", "D2,CRD,JPNUM,IEQN= ", i, rpad(s.coef.code_fia[sp], 4), jsp, sp, d, t.height[i], x, d * d, crd, jp, eqn[])
    end
    rptl(s, " LEAVING RDCLS2 ICYC,ITRN,", "CRD,JPNUM,IEQN= ", dbg_icyc(s), t.n, crd, jp, eqn[])
    return
end
_dbg_ieqn(s) = (_mrep(s).dbstk::DbStack).ieqn                             # a SAVEd local of SDICAL, shared by its entry points

"RDSLTR (sdical.f:604-634): the relative density of one tree."
function dbg_rdsltr!(s, sp::Int, i::Int, d::Float32 = s.trees.dbh[i])
    dbg(s, "RDSLTR") || return
    rptl(s, " ENTERING RDSLTR (ENTRY PT IN SDICAL)")
    (s.variant isa Northeast && d >= 1f0) || return
    e = Int(_SILVAH_MAPNE[sp]); _dbg_ieqn(s)[] = e
    rptl(s, " LEAVING RDSLTR  - IEQN,JSPEC,IT,DBH,", " TREERD= ", e, sp, i, d, max(0f0, _silvah_poly(_SILVAH_MAPNE[sp], d)))
    return
end

"SILFTY (sdical.f:638-698): SILVAH's forest type, NE only."
function dbg_silfty!(s)
    dbg(s, "SILFTY") || return
    rptl(s, " ENTERING SILFTY (ENTRY PT IN SDICAL)"); k = 0
    if s.variant isa Northeast
        t = s.trees; b1 = 0f0; b2 = 0f0; b3 = 0f0; b4 = 0f0; tot = 0f0
        for i in _dbg_ind1(s, false)
            sp = Int(t.species[i]); d = t.dbh[i]; x = d * d * 0.0054542f0 * t.tpa[i]; tot += x
            if _SILVAH_ISLFTM[sp] == 1
                b1 += x; sp == 16 && (b2 += x); sp in (54, 42, 46) && (b3 += x)
            elseif _SILVAH_ISLFTM[sp] == 2
                b4 += x
            end
        end
        b5 = b1 + b4
        rptl(s, " IN SILFTY BATOT,BA1,BA2,BA3,BA4,BA5= ", tot, b1, b2, b3, b4, b5)
        r(x) = tot > 0f0 ? x / tot : 0f0
        r(b1) >= 0.65f0 && (k = 1); r(b1) >= 0.65f0 && r(b2) >= 0.5f0 && (k = 2)
        r(b1) >= 0.65f0 && r(b3) >= 0.25f0 && r(b2) < 0.5f0 && (k = 3)
        b4 > 0f0 && (k = 4); k == 0 && r(b5) >= 0.65f0 && (k = 5)
    end
    rptl(s, " LEAVING SILFTY ISILFT= ", k)
    return
end

"The SDICAL, SDICLS pair of GRINCR; `after`: behind CUTS (grincr.f:332-338), else ahead of it (:235-248)."
function dbg_grincr_sdi!(s, after::Bool)
    dbg_any(s) || return
    (after && pop!(dbg_saved(s), :sdi_after, false)::Bool) && return       # written at stop point 3 or 4
    k0 = dbg_sec!(s, after ? :dense_cut : :sdical); v = (_mrep(s).dbstk::DbStack).sdi; h = dbg_head(s); n = dbg_icyc(s)
    (h && !after && ppe_link(s) !== nothing) && rpt(s, "(' IN GRINCR, IPH=',I3)", ppe_phase(s))
    after || dbg_silfty!(s)
    (h && !after) && rpt(s, "(' BEFORE SDICAL, BTSDIX, SDIBC, SDIBC2, CYCLE=',F9.1,2F9.1,I2)", v[1], v[2], v[3], n)
    dbg_sdical!(s, 0); dbg_sdicls!(s)
    if !after
        v[1] = clim_sdical_xmax(s, stand_sdimax(s), Float32(cycle_period_at(s.control, n - 1)); icyc = n); v[2] = stand_sdi_reineke(s); v[3] = stand_sdi_zeide(s)
        h && rpt(s, "(' AFTER SDICAL, BTSDIX, SDIBC, SDIBC2, CYCLE=',F9.1,2F9.1,I2)", v[1], v[2], v[3], n)
    end
    after && dbg_silfty!(s)
    dbg_sec!(s, k0)
    return
end

"SDICHK (base/sdichk.f, metric/base/sdichk.f) up to its warning."
function dbg_sdichk!(s, sdimax::Float32, tprob::Float32, rmsqd::Float32, dr016::Float32, pmsdiu::Float32)
    dbg(s, "SDICHK") || (dbg_sdical!(s, 0); return)
    rpt(s, "(' ENTERING SUBROUTINE SDICHK')")
    rpt(s, "('0IN SDICHK 9010 ICYC,RMSQD= ',I5,5X,F6.2)", dbg_icyc(s), rmsqd)
    q = s.control.zeide_sdi ? dr016 : rmsqd; d0 = q
    d0 < 0.3f0 && (d0 = 0.3f0; rptl(s, " RESETTING DQ0= ", d0))
    rptl(s, " DQ0,RMSQD,DR016= ", d0, rmsqd, dr016)
    dbg_sdical!(s, 0)
    c = sdimax / 0.02483133f0; up = min(pmsdiu + 0.05f0, 1f0)
    tprob <= up * (c * fpow(q, -1.605f0)) || rpt(s, "(' IN SDICHK 9030',4F10.2)", c, up * (c * 0.02483133f0), tprob, q)
    return
end

"""
DENSE (base/dense.f, metric/base/dense.f) and PTBAL (vbase/ptbal.f). `ind`: IND at the call; `lbkden`: CRATET's call on the diameters of
the start of the growth period; `dead`: ITRN still counts the dead records.
"""
function dbg_dense!(s, ind::AbstractVector{<:Integer}; lbkden::Bool = false, dead::Bool = false, ht = nothing)
    D = dbg(s, "DENSE"); (D || dbg(s, "PTBAL")) || return
    t = s.trees; p = s.plot; c = s.control; n = t.n + (dead ? Int(t.ndead) : 0); r9 = _metric_variant(s.variant)
    d3 = Float32[t.dbh[i] for i in 1:n]; pr(i) = i > t.n ? dead_prob(s, i, t.n) : t.tpa[i]; hh = ht === nothing ? t.height : ht
    redo = false
    if n > 0
        D && rpt(s, "(' IN DENSE;  IDG = ',I2,';  LBKDEN = ',L1)", c.growth_idg, lbkden)
        if lbkden
            redo = true
            for i in t.n+1:n; t.mort_code[i] == 9 && (d3[i] = 0f0); end
            dg0(i) = (g = t.diam_growth[i]; g <= 0f0 && c.growth_idg != 1 && c.growth_idg != 3 ? -1f0 : g)     # cratet.f DO 230
            g2(i) = (g = dg0(i); c.growth_idg == 1 ? g : g / variant_bratio(s, t.species[i], t.dbh[i], hh[i]))
            bagr = 0f0; sn = 0f0
            for i in 1:t.n
                d = t.dbh[i]; dg0(i) < 0f0 && continue
                g = g2(i); g > d && continue
                bagr += (1f0 - (2f0 * d * g - g * g) / (d * d)); sn += 1f0
            end
            if sn > 0f0
                bagr /= sn
                for i in 1:t.n
                    d = t.dbh[i]; g = g2(i); c.growth_idg != 1 && g > d && (g = d)
                    r = 1f0 - (2f0 * d * g - g * g) / (d * d); (g < 0f0 || r <= 0f0) && (r = bagr)
                    d3[i] = sqrt(d * d * r)
                    D && rpt(s, "(' IN DENSE: I = ',I4,';  IS = ',I2,';  G = ',F6.2,';  R = ',F8.5,';  D = ',F6.2,';  WK3 = ',F6.2)", i, t.species[i], g, r, d, d3[i])
                end
            end
        end
    end
    ord = _dbg_ind1(s, dead); wk5 = zeros(Float32, n); reldm1 = p.relative_density_prev; oldba = p.old_ba
    tprob = 0f0; ts = 0f0; relden = 0f0; ba = 0f0; dr = 0f0; rmsqd = 0f0; saved = t.dbh[1:n]
    while true
        ts = 0f0; relden = 0f0; tprob = 0f0; bat = 0f0; sumdr = 0f0; k = 1
        while k <= length(ord)
            sp = Int(t.species[ord[k]]); rs = 0f0
            while k <= length(ord) && Int(t.species[ord[k]]) == sp
                i = ord[k]; k += 1; pi_ = pr(i); tprob += pi_; d = redo ? d3[i] : saved[i]
                d >= c.dbh_sdi && (sumdr += pi_ * fpow(d, 1.605f0))
                wk5[i] = d * (d * pi_); ts += wk5[i]; bat += 0.005454154f0 * wk5[i]
                if D
                    h0 = t.height[i]; p0 = t.tpa[i]; t.dbh[i] = d; t.height[i] = hh[i]; t.tpa[i] = pi_
                    cc = _tree_ccfp(s, i); t.dbh[i] = saved[i]; t.height[i] = h0; t.tpa[i] = p0
                    rpt(s, "(' DENSE: CCFT PROB =',2F10.2)", cc, pi_); rs += cc
                    rpt(s, "(' IN DENSE: LBKDEN,LREDO,D,REGNBK = ',2L2,2E15.7)", lbkden, redo, d, s.variant isa SoutheastAlaska ? 1f0 : s.variant isa CentralRockies ? 0.499f0 : 2.999f0)
                end
            end
            relden += rs
            D && rpt(s, "(' CCF FOR SPECIES',I3,'=',F10.3)", sp, rs)
        end
        if redo
            redo = false; reldm1 = relden; oldba = bat
            continue
        end
        if n > 0 && tprob > 0f0
            rmsqd = sqrt(ts / tprob); dr = fpow(sumdr / tprob, 1f0 / 1.605f0)
        end
        ba = bat
        if lbkden
            rat = c.growth_finth / c.growth_fint; t1 = (relden - reldm1) * rat + reldm1; t2 = (ba - oldba) * rat + oldba
            relden = reldm1; reldm1 = t1; ba = oldba; oldba = t2
            D && rpt(s, "(' IN DENSE:  BA = ',F8.2,', OLDBA = ',F8.2,', RELDEN = ',F8.2,', RELDM1 = ',F8.2/)", ba, oldba, relden, reldm1)
        end
        break
    end
    dbg_ptbal!(s, ind, n, wk5, pr)
    D || return
    avh = 0f0; ss = 0f0; targ = r9 ? 100f0 / 2.471f0 : 40f0
    for i in view(ind, 1:n)
        x = pr(i); ss + x > targ && (x = targ - ss)
        ss += x; avh += hh[i] * x
        ss >= targ && break
    end
    ss > 0f0 && (avh /= ss)
    rpt(s, "(' IN DENSE, GROSPC = ',F10.4,', TPROB = ',F10.4,', TSUMD2 = ',F10.2,', RELDEN = ',F10.4,', BA = ',F10.4/'     RMSQD = ',F10.4,', AVH = ',F10.4,' DR016= ',F10.4)",
        p.gross_space, tprob, ts, relden, ba, rmsqd, avh, dr)
    return
end

function dbg_ptbal!(s, ind, n::Int, wk5::Vector{Float32}, pr)
    dbg(s, "PTBAL") || return
    t = s.trees; v = s.variant
    rpt(s, "(' ENTERING SUBROUTINE PTBAL CYCLE=',I5,'; ITRN=',I5,'; VARACD=',A2)", dbg_icyc(s), n, variant_code(v))
    if v isa Union{CentralStates,LakeStates,Northeast,Ontario}
        rpt(s, "(' EASTERN TWIGS VARIANT, PBA VALUES ZERO, LEAVING PTBAL')"); return
    end
    n <= 0 && (rpt(s, "(' WESTERN/SOUTHERN VARIANT, NO TREES, PBA VALUES ','ZERO, LEAVING PTBAL')"); return)
    pt(i) = Int(t.plot_id[i]); np = maximum(pt(i) for i in view(ind, 1:n))
    rpt(s, "(' ENTERING SUBROUTINE PTBAL NP=',I4,'; IREC2=',I5,'; PI=',F6.1,'; GROSPC=',F8.3)", np, dbg_irec2(s), s.plot.pi, s.plot.gross_space)
    i2 = Int.(view(ind, 1:n)); np > 1 && sort!(i2; by = pt, alg = MergeSort)
    bal = zeros(Float32, n); tot = zeros(Float32, np)
    for i in i2
        ip = np > 1 ? pt(i) : 1; bal[i] = tot[ip]; tot[ip] += wk5[i] * 0.005454154f0 * s.plot.pi / s.plot.gross_space
    end
    for i in i2
        rpt(s, "(' IN PTBAL: I,ITRE,DBH,WK5,PTBALT,PROB,PTBAA=',2I5,5F10.3)", _dbg_rec(s, i), pt(i), t.dbh[i], wk5[i], bal[i], pr(i), tot[max(pt(i), 1)])
    end
    rpt(s, "(' WESTERN/SOUTHERN VARIANT, PBA VALUES SET, LEAVING ','PTBAL.')")
    return
end

"STKVAL (vbase/stkval.f)."
function dbg_stkval!(st)
    dbg(st, "STKVAL") || return
    t = st.trees; n = t.n; coef = st.coef
    rpt(st, "(' ENTERING SUBROUTINE STKVAL  CYCLE =',I5,' ITRN= ',I5)", dbg_icyc(st), n)
    n <= 0 && return
    west = !(variant_code(st.variant) in ("CS", "LS", "NE", "SN", "ON")); eq9 = west ? 26 : get(coef.fia_stock_eq, 999, 26)
    function co(sp)
        fia = _fia_code(coef.code_fia[sp])
        e = west && fia == 299 ? 8 : (west && (fia == 998 || fia == 999)) ? 26 : get(coef.fia_stock_eq, fia, 0)
        (1 <= e <= 36 && coef.stock_b0[e] != 0f0 && coef.stock_b1[e] != 0f0) || (e = eq9)
        return fia, coef.stock_b0[e], coef.stock_b1[e]
    end
    ord = [i for i in _dbg_ind1(st, false) if !(6 <= t.mort_code[i] <= 9)]
    ss5 = 0f0; for i in ord; d = t.dbh[i]; d < 5f0 && d > ss5 && (ss5 = d); end
    t51 = 0f0; tr = 0f0
    for i in ord
        _, b0, b1 = co(Int(t.species[i])); d = t.dbh[i]
        d > 0f0 && (tr = (b0 * fpow(d, b1)) * t.tpa[i]); d >= 5f0 && (t51 += tr)
    end
    rptl(st, " TTST51,STKTR1,PROB(1)= ", t51, tr, t.tpa[1])
    nsp = nspecies(st.variant); ss = zeros(Float32, nsp); dmax = 0f0; cf = 0f0; t52 = 0f0; sz = zeros(Float32, 3); tot = 0f0; g5 = 0f0
    for pass in 1:3
        pass == 2 && !(t52 < 20f0) && _stkval_2(st, ss5, dmax, cf, t51, g5, tot) && continue
        fill!(ss, 0f0); tot = 0f0; g5 = 0f0; x = 0f0
        for i in ord
            sp = Int(t.species[i]); fia, b0, b1 = co(sp); d = t.dbh[i]
            if d > 0f0
                if d >= 5f0; cf = 1f0; else; dmax = t51 >= 10f0 ? 5f0 : ss5; cf = d / dmax; end
                dd = pass > 1 && (pass == 2 || t52 < 20f0) && d < 5f0 ? 5f0 : d
                x = ((b0 * fpow(dd, b1)) * t.tpa[i]) * cf
            end
            d >= 5f0 && (g5 += x; pass == 1 && (t52 += x))
            tot += x; ss[sp] += x
            pass == 3 && (sz[d < 5f0 ? 1 : d < (fia < 300 ? 9f0 : 11f0) ? 2 : 3] += x)
        end
        pass == 1 && rptl(st, " IN STKVAL_1: DMXSS,DMAX,CF,TTST51,", "TOTST5,TOTSTK - ", ss5, dmax, cf, t51, g5, tot)
        pass == 2 && _stkval_2(st, ss5, dmax, cf, t51, g5, tot)
        pass == 3 && rptl(st, " IN STKVAL_3: DMXSS,DMAX,TTST51,TTST", "52,TOTST5,TOTSTK - ", ss5, dmax, t51, t52, g5, tot)
    end
    a = zeros(Float32, 210)
    for g in 1:210, sp in 1:nsp
        isempty(strip(coef.code_fia[sp])) && continue
        get(coef.fia_group, _fia_code(coef.code_fia[sp]), 0) == g || continue
        a[g] += ss[sp]; rptl(st, " IN STKVAL_LOAD, IS,S(IS)= ", g, a[g])
    end
    rptl(st, " IN STKVAL, TOTST5= ", g5)
    rptl(st, " ISZCL,ISTCL= ", tot < 10f0 ? 5 : sz[1] > tot * 0.5f0 ? 3 : sz[2] > sz[3] ? 2 : 1, _stocking_class(tot))
    return
end
_stkval_2(st, ss5, dmax, cf, t51, g5, tot) = (rptl(st, " IN STKVAL_2: DMXSS,DMAX,CF,TTST51,", "TOTST5,TOTSTK - ", ss5, dmax, cf, t51, g5, tot); true)

"FORTYP as DISPLY calls it (disply.f: IXF = 2): the classification again, for its text; the stand keeps what it had."
function dbg_fortyp!(s)
    dbg_any(s) || return
    p = s.plot; m = _mrep(s); keep = (p.forest_type, p.size_class, p.stocking_class, haskey(m.e, :fortyp))
    if !(dbg(s, "FORTYP") || dbg(s, "STKVAL"))                           # a later cycle's text starts from this IFORTP
        compute_forest_type!(s; ls = dbg_icyc(s) == 0); dbg_saved(s)[:ifortp] = p.forest_type
        p.forest_type, p.size_class, p.stocking_class = keep[1:3]; keep[4] || delete!(m.e, :fortyp)
        return
    end
    F = dbg(s, "FORTYP"); n = dbg_icyc(s)
    F && rptl(s, " IN FORTYP_1: ICYC,IXF,IFORTP = ", n, 2, get(dbg_saved(s), :ifortp, p.forest_type == 0 ? p.user_forest_type : p.forest_type))   # MODTYPE's until FORTYP finds one
    F && rptl(s, " IN FORTYP_2: CALLING STKVAL ...")
    dbg_stkval!(s)
    c0 = s.control.cycle; ls = n == 0
    compute_forest_type!(s; trace = F, ls)
    F && rptl(s, " IN FORTYP_10: FIATYP,SDIFIA,", "ISZCL,ISTCL,IIFORTP = ", Float32(p.forest_type), 0f0, p.size_class, p.stocking_class,
              ls ? (delete!(dbg_saved(s), :iifortp); p.forest_type) : get(dbg_saved(s), :iifortp, p.inv_forest_type))
    dbg_saved(s)[:ifortp] = p.forest_type
    p.forest_type, p.size_class, p.stocking_class = keep[1:3]; keep[4] || delete!(m.e, :fortyp)
    return
end

# CWEQN of each species by variant (vie/cwcalc.f DATA AKMAP … BCMAP), written out for the CWCALC trace.
const _CWEQN = Dict{String,Vector{String}}(
    "AK" => split("01105 01905 04205 09508 09408 09408 09508 09805 10805 24205 26305 26405 09408 74708 35106 37508 37508 74708 74608 74708 74708 74708 74708"),
    "BM" => split("11905 07303 20205 01703 26403 06405 10805 09305 01905 12205 10105 11301 23104 04205 74605 74705 12205 31206"),
    "CA" => split("04105 08105 24205 01505 02006 02105 20205 26305 26403 10105 10305 10805 10805 11301 11605 11705 11905 12205 12702 12702 06405 09204 21104 23104 11605 80102 80502 80702 80702 81505 81802 82102 83902 31206 31206 35106 36102 63102 35106 31206 31206 63102 63102 74605 74705 31206 98102 98102 31206 21104"),
    "CI" => split("11903 07303 20203 01703 26305 24203 10803 09303 01905 12203 10105 23104 74605 06405 47502 11301 74902 12205 74902"),
    "CR" => split("01905 01801 20205 01703 01505 26403 24205 07303 10201 11301 10805 10602 12205 10105 11905 06602 09305 09305 09305 74605 74902 74902 81402 81402 81402 81402 81402 74605 06602 06602 06602 06602 10602 10602 10602 12205 12205 74902"),
    "EC" => split("11905 07303 20205 01105 24205 01703 10805 09305 01905 12205 26305 26403 23104 10105 02206 01505 07204 04205 06405 31206 32102 35106 37506 63102 35106 74605 74705 81505 35106 31206 26403 74605"),
    "EM" => split("10105 07303 20203 11301 07204 06602 10803 09303 01903 12203 74902 74605 74705 74902 74902 74902 37506 26405 74902"),
    "IE" => split("11903 07303 20203 01703 26303 24203 10803 09303 01903 12203 26405 10105 11301 07204 10602 06602 23104 74605 74902 32102 37506 74902 12205"),
    "NI" => split("11903 07303 20203 01703 26303 24203 10803 09303 01903 12203 26405"),
    "BC" => split("11903 07303 20203 01703 26305 24205 10805 09303 01905 12203 37506 74605 74902 20203 37506"),
    "KT" => split("11903 07303 20203 01703 26303 24203 10803 09303 01903 12203 26405"),
    "NC" => split("12205 11705 20205 01505 36102 08105 81802 63102 02006 12205 81802 21104"),
    "PN" => split("01105 01505 01703 01905 02006 09805 02206 04205 08105 09305 10805 11605 11705 11905 12205 20205 21104 24205 26305 26403 31206 35106 31206 37506 63102 74605 74705 81505 06405 07204 10105 10305 23104 35106 35106 35106 31206 12205 12205"),
    "SO" => split("11905 11705 20205 01505 26403 08105 10805 09305 02105 12205 06405 01703 01905 01105 02206 10105 07303 24205 26305 23104 31206 35106 31206 74605 74705 35106 81505 31206 63102 47502 47502 12205 31206"),
    "TT" => split("10105 11301 20205 10602 09305 74605 10805 09305 01905 12203 06405 06405 31206 32102 74902 47502 12205 74902"),
    "UT" => split("10105 11301 20205 01505 09305 74605 10805 09305 01905 12205 10602 06405 81402 10602 06405 06405 10201 74902 74902 47502 31206 74902 12205 81402"),
    "WC" => split("01105 01505 01703 01905 02006 09805 02206 04205 08105 09305 10805 11605 11705 11905 12205 20205 21104 24205 26305 26403 31206 35106 31206 37506 63102 74605 74705 81505 06405 07204 10105 10305 23104 35106 35106 35106 31206 12205 12205"),
    "WS" => split("11705 20205 01505 21104 08105 11605 02006 12205 10805 10105 11905 10602 01105 10305 10305 10805 11301 12205 12702 10305 10201 20205 21104 26403 06405 06405 06405 80102 80502 80702 81802 82102 83902 63102 63102 74605 98102 36102 35106 31206 47502 12205 81802"),
    "OC" => split("04105 08105 24205 01703 02006 02105 20205 26305 26403 10105 10305 10805 10805 11301 11605 11705 11905 12205 12702 12702 06405 09204 21104 23104 11605 80102 80502 80702 80702 81505 81802 82102 83902 31206 31206 35106 36102 63102 35106 31206 31206 63102 63102 74605 74705 31206 98102 98102 31206 21104"),
    "OP" => split("01105 01505 01703 01905 02006 09805 02206 04205 08105 09305 10805 11605 11705 11905 12205 20205 21104 24205 26305 26403 31206 35106 36102 63102 63102 74605 74705 81505 06405 07204 10105 10305 23104 35106 35106 35106 31206 12205 12205"),
)

"CWCALC's line (vie/cwcalc.f:868) for a record of species `sp` and DBH `d`; the forests of Region 5 take R5CRWD before it."
function dbg_cwcalc!(s, sp::Integer, d::Float32)
    dbg(s, "CWCALC") || return
    v = variant_code(s.variant); m = get(_CWEQN, v, nothing); m === nothing && return
    f = Int(s.plot.forest_idx)
    ((v == "SO" && 4 <= f <= 9) || v == "WS" || (v == "NC" && (f <= 3 || f == 5)) || (v in ("CA", "OC") && f <= 5)) && return
    rptl(s, " IN CWCALC: ISPC,D,VARACD,CWEQN= ", sp, d, v, m[sp])
    return
end

"CWIDTH (base/cwidth.f:36-218). Called before `cwidth!` fills the array; the activities are FIXCW's (90)."
function dbg_cwidth!(s)
    D = dbg(s, "CWIDTH"); (D || dbg(s, "CWCALC")) || return
    t = s.trees; c = s.control; n = t.n; icyc = dbg_icyc(s)
    D && rptl(s, " ENTERING CWIDTH ICYC,ITRN= ", icyc, n)
    m = n + (icyc <= 1 ? Int(t.ndead) : 0); cw = zeros(Float32, m)
    for i in Iterators.flatten((1:n, m:-1:n+1))
        sp = Int(t.species[i]); d = t.dbh[i]
        isnan(cweqn_crwdth(s, sp, d)) && dbg_cwcalc!(s, sp, d)
        cw[i] = tree_crwdth(s, sp, d, t.height[i], t.crown_pct[i]); D || continue
        i <= n ? rptl(s, s.variant isa Union{BritishColumbia,Ontario} ? " LIVE: I,ISPC,D,H,CW= " : " LIVE: I,ISPC,D,CR,CW= ", i, sp, d, Float32(t.crown_pct[i]), cw[i]) :
                 rptl(s, " DEAD: I,ISPC,D,H,CW= ", _dbg_rec(s, i), sp, d, t.height[i], cw[i])
    end
    D || return
    k = op_find!(s, 90); rptl(s, " PROCESSING FIXCW, NTODO= ", k)
    prm = get!(() -> zeros(Float32, 4), dbg_saved(s), :cwidth)::Vector{Float32}               # live also writes PRM(5), which nothing sets
    for q in 1:k
        (code, date, p) = op_get(s, q); np = min(length(p), 4)
        for j in 1:np; prm[j] = p[j]; end
        rptl(s, " ITODO,IDATE,IACTK,NP,PRM= ", q, date, code, np, prm...)
        code < 0 && continue
        sp = unsafe_trunc(Int, prm[1]); prm[2] = max(prm[2], 0f0); prm[3] = max(prm[3], 0f0); prm[4] <= 0f0 && (prm[4] = 999f0)
        rptl(s, " FIXCW: ISPCC,MULT,DBHLO,DBHHI= ", sp, prm[2], prm[3], prm[4])
        for i in Iterators.flatten((1:n, m:-1:n+1))
            sp_field_matches(c, sp, Int(t.species[i])) && prm[3] <= t.dbh[i] < prm[4] || continue
            cw[i] = min(cw[i] * prm[2], 99.9f0)
            rptl(s, i <= n ? " LIVE: I,ISPCC,ISP,DBH,CRWDTH= " : " DEAD: I,ISPCC,ISP,DBH,CRWDTH= ", i <= n ? i : _dbg_rec(s, i), sp, t.species[i], t.dbh[i], cw[i])
        end
    end
    rptl(s, " LEAVING CWIDTH ICYC= ", icyc)
    return
end

"VOLKEY (base/volkey.f:159): the standards after its activities, under VOLS' switch (vols.f CALL VOLKEY (DEBUG))."
function dbg_volkey!(s)
    dbg(s, "VOLS") || return
    init_merch_standards!(s)                    # SITSET's defaults and the cards, else first filled by compute_volumes!
    c = s.control
    for i in 1:nspecies(s.variant)
        rpt(s, "(' BFMIND=',F10.2,' BFTOPD=',F10.2,' BFSTMP=',F10.2,' SPECIES=',I3)", c.sp_bf_dbhmin[i], c.sp_bf_topd[i], c.sp_bf_stump[i], i)
    end
    return
end

"UPDATE (base/update.f:57-107), then VOLKEY, the first call of its VOLS. `wk6` = WK2·CFV/FINT of each record."
function dbg_update!(s, wk6::Vector{Float32})
    D = dbg(s, "UPDATE"); t = s.trees
    if D
        m = zeros(Float32, 3); last = 0; ord = _ind1_order(s)
        line(k) = k > 0 && rpt(s, "(' IN UPDATE,  SPECIES=',I3,',  CUM. MORT. VOL. BY TREE CLASS=',3(F8.3,','))", k, m...)
        for i in ord
            sp = Int(t.species[i]); sp == last || (line(last); fill!(m, 0f0); last = sp)
            m[clamp(Int(t.mort_code[i]), 1, 3)] += wk6[i]
        end
        line(last)
        rpt(s, "(' CALLING VOLS, CYCLE=',I2)", dbg_icyc(s))
    end
    dbg_volkey!(s)
    return
end

"INTREE's head (base/intree.f:59): `t` is the unit ISTDAT, `mordat` whether tree data were read before; ORG_INTREE has its own (org_intree.f:67)."
function dbg_intree_open!(s, irdplv::Integer, org::Bool)
    dbg(s, org ? "ORG_INTREE" : "INTREE", 0) || return
    c = s.control; sv = dbg_saved(s); mordat = get(sv, :mordat, false)
    org && return rpt(s, "(/' ENTERING SUBROUTINE ORG_INTREE.',/' DATA SET REFERENCE NUMBER =',I2,/' MORDAT: ',L2)", 80, mordat)
    f = rpad(c.tree_format, 160)
    rpt(s, "(/' ENTERING SUBROUTINE INTREE.',/' DATA SET REFERENCE NUMBER =',I2,/' TREE DATA FORMAT:',/30X,A80/30X,A80/,' MORDAT: ',L2,'; IRDPLV=',I3)",
        get(sv, :istdat, 2), f[1:80], f[81:160], mordat, irdplv)
    return
end

"One record as INTREE read it (base/intree.f:206-212): DBSTREESIN's line (dbstreesin.f:36) comes before each read, those of comment records too."
function dbg_intree_rec!(s, rec, k::Int, irecrd::Int, db::Bool, npnvrs::Int)
    i = s.trees.n + 1; st = get(dbg_saved(s), :intree_stars, nothing)
    for _ in 0:(st === nothing || db ? 0 : st[k]); rptl(s, "IN DBSTREESIN"); end
    c = pop!(dbg_saved(s), :treecols, nothing); c === nothing || rpt_dbs_treecols(s, c)
    imc = db && 6 <= rec.history <= 9 ? (rec.history >= 8 ? 9 : 7) : rec.mort_code              # dbstreesin.f:244-247
    rptl(s, " ", i, " IRECRD=", irecrd, " ITREI=", rec.plot, " IDT=", rec.id, " PROB=", rec.tpa, " ITH=", rec.history, " CSPI=", first(rpad(rec.species_code, 8), 8),
         " DBH=", rec.dbh, " DG=", rec.diam_growth, " HT=", rec.height, " THT=", rec.top_height)
    pv = npnvrs == 1 ? ntuple(_ -> Int32(0), 5) : rec.plot_vars
    rptl(s, " ", i, " HTG=", rec.ht_growth, " ICR=", rec.crown_pct, " IDAMCD=", rec.damage..., " IMC1=", imc, " KUTKOD= ", rec.cut_code,
         " IPVARS=", pv..., " ABIRTH= ", max(rec.birth_age, 0f0), " DBSKODE=", db ? 1 : 0, " LBIRTH= ", rec.birth_age > 0f0)
    return
end

"DBSTREESIN's line of the read that ends the data (after `nrec` records)."
# org_intree.f:229: the line of each tree record of the .inp file, also of those the screen drops; `i` is the place it goes to
dbg_org_rows!(s, i::Int, r0::Int, a::Int, b::Int) = for k in a:b; rptl(s, " ", i, " IRECRD=", r0 + k, dbg_saved(s)[:org_intree][k]...); end
function dbg_intree_last!(s, db::Bool, org::Bool, nrec::Int)
    (org || !dbg(s, "INTREE", 0)) && return
    c = pop!(dbg_saved(s), :treecols, nothing); c === nothing || rpt_dbs_treecols(s, c)
    st = pop!(dbg_saved(s), :intree_stars, nothing)
    for _ in 0:(st === nothing || db || length(st) <= nrec ? 0 : st[nrec+1]); rptl(s, "IN DBSTREESIN"); end
    return
end

"INTREE's end (base/intree.f:652-657)."
function dbg_intree_leave!(s, irecrd::Integer, npts::Integer, db::Bool, org::Bool)
    dbg_saved(s)[:mordat] = true
    dbg(s, org ? "ORG_INTREE" : "INTREE", 0) || return
    rpt(s, "(/' LEAVING SUBROUTINE INTREE.   RECORDS READ=',I5,'; PLOTS COUNTED = ',I5,'; DBSKODE=',I4)", irecrd, npts, db ? -1 : 0)
    p = s.plot; n = Int(p.n_site_trees)
    n > 0 && rpt(s, "(/' SITE INDEX TREES:',/,7X,'ISPC',7X,'DBH',8X,'HT',7X,'AGE',4X,'T OR B',4X,'ON OFF',20(/,1X,F10.0,2F10.1,3F10.0))",
                 (p.site_trees[k, j] for k in 1:n for j in 1:6)...)
    return
end

"BADIST (cr/badist.f), under its caller's switch: basal area by species and DBH class. `d3` = WK3 at the inventory."
function dbg_badist!(s, name::String, d3::AbstractVector{Float32} = s.trees.dbh)
    dbg(s, name) || return
    t = s.trees; m = nspecies(s.variant); b = zeros(Float32, 41, m); u = zeros(Float32, 41); a = zeros(Float32, m); tot = 0f0
    for i in 1:t.n
        k = min(unsafe_trunc(Int, d3[i] + 1f0), 41); d = max(d3[i], 1f0); t.height[i] < 4.5f0 && continue
        x = 0.0054542f0 * d * d * t.tpa[i]; sp = Int(t.species[i])
        b[k, sp] += x; tot += x; a[sp] += x; u[k] += x
    end
    u[1] = max(tot - u[1], 0f0)
    for i in 2:41; u[i] = max(u[i-1] - u[i], 0f0); end
    rptl(s, " IN BADIST TOTBA =", tot); rptl(s, " I,BCLAS(I, ),BAU(I) I=1,MAXSP BY DBH CLASS =")
    for i in 1:41; rpt(s, "(' ',I3,4(12F10.3,/' '))", i, view(b, i, :)..., u[i]); end
    rpt(s, "(' TBA BY SPECIES =',10(11F10.4,/' ',16X))", a...)
    return
end

"The calls of BADIST, SDICAL and SDICLS in <v>/dgf.f, behind its first lines. `zrd`: SDICZ of the points, for DGF's own lines (its DEBUG)."
function dbg_dgf_calls!(s; zrd = nothing)
    v = s.variant
    v isa Union{InlandEmpire,EasternMontana,CentralRockies,Teton,Utah} && dbg_badist!(s, "DGF")
    w = pop!(dbg_saved(s), :wk4_dgf, nothing)
    v isa Union{CentralRockies,Teton,Utah} && return                      # their SDICAL: dbg_dgf_sdimax!
    _dbg_dbh_now(s) do
        v isa Union{InlandEmpire,EasternMontana} && return dbg_sdical!(s, 0)
        dbg_sdical!(s, 2); n = unsafe_trunc(Int, s.plot.pi)
        zrd === nothing || rptl(s, "IN DGF, CALL SDICLS - POINT COUNT ", n)
        for k in 1:n
            dbg_sdicls!(s, 0, 0f0, 500f0, 1, k; wk = w)
            zrd === nothing || rptl(s, v isa SoutheastAlaska ? " POINT " : "IN DGF, POINT ", k, " SDICZ= ", k <= length(zrd) ? zrd[k] : 0f0)
        end
    end
    return
end
"SDICAL for SDIMAX of the stagnation, behind DGF's sums (cr, tt, ut, ws)."
dbg_dgf_sdimax!(s) = (dbg_icyc(s) > 0 && s.plot.basal_area > 0f0 && _dbg_dbh_now(() -> dbg_sdical!(s, s.variant isa WestSierra ? 0 : 1), s); nothing)
# DGF(WK3) of the calibration: DBH itself is not backdated
function _dbg_dbh_now(f, s)
    dbg(s, "SDICAL") || dbg(s, "SDICLS") || dbg(s, "CLMAXDEN") || dbg(s, "DGF") || return
    t = s.trees; now = s.calib.calib_dbh; old = t.dbh
    length(now) >= t.n && t.n > 0 && (t.dbh = [now; old[length(now)+1:end]])
    try f() finally t.dbh = old end
    return
end
"SDICAL and, for each point, SDICLS: the head of dgf.f and crown.f where the density of the points counts."
function dbg_point_sdi!(s; dead::Bool = false, wk = nothing)
    dbg_sdical!(s, 2)
    for k in 1:unsafe_trunc(Int, s.plot.pi); dbg_sdicls!(s, 0, 0f0, 500f0, 1, k; wk = wk); end
    return
end
