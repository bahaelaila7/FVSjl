# =============================================================================
# debug_findag.jl — the DEBUG trace of FINDAG, HTCALC, FNDAG and (EM) POTHTG. None of them asks DBCHK: DEBUG comes from the caller
# (CRATET, COMCUP, ESCPRS, SITSET, HTGF, REGENT), so call these functions under the caller's `dbg`. The port inverts the site curves in
# functions without a state; the trace repeats that search here and changes nothing.
# =============================================================================

# --- HTCALC: writes the lines of one call, returns HGUESS -----------------------------------------------------------------------------------
_hc_wfgf(la, c7) = (-0.30935f0 + 1.2383f0 * la + 0.001762f0 * fpowi(la, 4) - 5.4f-6 * fpowi(la, 9) + 2.046f-7 * fpowi(la, 11) - 4.04f-13 * fpowi(la, 18),
    -6.2056f0 + 2.097f0 * la - 0.09411f0 * fpowi(la, 2) - c7 * fpowi(la, 7) + 2.007f-11 * fpowi(la, 16) - 2.054f-17 * fpowi(la, 24))
function _hc_rf(si, ag, k1, k2)
    t = ag * fexp(ag * (-0.0440853f0)) * k1; t2 = 50f0 * Float32(exp(Float64(50f0 * (-0.0440853f0)))) * k1
    return (t, si * t - k2 * t * t + 5.72474f-4, t2, si * t2 - k2 * t2 * t2 + 5.72474f-4)
end
_hc_nf(si) = (z = si - 4.5f0; (-564.38f0 + 22.25f0 * z - 0.04995f0 * (z * z), 6.80f0 + 2843.21f0 * fpowi(z, -1) + 34735.54f0 * fpowi(z, -2)))
_hc_dunning(si) = si <= 44f0 ? 6 : si <= 52f0 ? 5 : si <= 65f0 ? 4 : si <= 82f0 ? 3 : si <= 98f0 ? 2 : 1

function dbg_htcalc(s, ::BlueMountains, sp::Int, si::Float32, ag::Float32)
    rpt(s, "(' ENTERING HTCALC')"); rpt(s, "(' IN HTCALC 30F ISPC,AG,SINDX= ',I4,2F13.8)", sp, ag, si)
    g = bm_htcalc(si, sp, ag)
    n = get(Dict(1 => "WP", 2 => "WL", 3 => "DF", 4 => "GF", 5 => "MH", 7 => "LP", 8 => "ES", 9 => "AF", 10 => "PP/OS", 17 => "PP/OS",
                 13 => "PY/YC/BC/OH", 14 => "PY/YC/BC/OH", 16 => "PY/YC/BC/OH", 18 => "PY/YC/BC/OH"), sp, "")
    n == "" || rptl(s, " HTCALC " * n * " HGUESS= ", g)
    return g
end

function dbg_htcalc(s, v::Union{CentralCalifornia,OregonCoast}, sp::Int, si::Float32, ag::Float32)
    jf = Int(s.plot.forest_idx)
    rpt(s, "(' ENTERING HTCALC')"); rpt(s, "(' IN HTCALC 30F AG,SINDX,KSPEC=',2F10.4,I10)", ag, si, sp)
    g = v isa OregonCoast && jf > 5 ? oc_htcalc(sp, si, ag) : ca_htcalc(jf, si, sp, ag)
    jf <= 5 && return g
    if sp in (1, 2, 3, 4, 7, 8, 16, 22, 23, 25, 50) || sp in (15, 17, 18, 19, 20)
        a, b, c = sp in (15, 17, 18, 19, 20) ? (-6.54707f0, 0.288169f0, 1.21297f0) : (-6.21693f0, 0.281176f0, 1.14354f0)
        f(x) = 1f0 - fexp(-fexp(a + b * flog(si - 4.5f0) + c * x))
        rptl(s, " SINDX,AG,TOPTRM,BOTTRM,HGUESS= ", si, ag, f(flog(ag)), f(Float32(log(50.0))), g)
    elseif sp in (5, 6, 9)
        rptl(s, " SINDX,AG,TERM,B,TERM2,B50,HGUESS= ", si, ag, _hc_rf(si, ag, 1.41512f-6, 3.04951f6)..., g)
    elseif sp in (24, 30, 31, 32, 35, 39, 40)
        rptl(s, " SINDX,AG,TERM,HGUESS= ", si, ag, sqrt(ag) - sqrt(50f0), g)
    elseif 1 <= sp <= 50
        rptl(s, " SINDX,AG,HGUESS= ", si, ag, g)
    end
    return g
end

function dbg_htcalc(s, ::Klamath, sp::Int, si::Float32, ag::Float32)
    rpt(s, "(' ENTERING HTCALC ISPC,AG,SINDX= ',I5,2F10.4)", sp, ag, si)
    g = nc_htcalc(si, sp, ag)
    if sp in (1, 3, 12)
        z = 2500f0 / (si - 4.5f0)
        rptl(s, " HTCALC DF/OS Z,A,B,C,HGUESS= ", z, -0.954038f0 + 0.109757f0 * z, 0.055818f0 + 0.0079224f0 * z, -0.0007338f0 + 0.0001977f0 * z, g)
    elseif sp in (4, 6, 9)
        rptl(s, " HTCALC WF/IC/RF X1,X2,HGUESS= ", 38.0202f0 * fpow(ag, -1.05213f0) * fexp(0.009557f0 * ag),
             101.842894f0 * (1f0 - fexp(-0.001442f0 * fpow(ag, 1.679259f0))), g)
    elseif sp == 7
        rptl(s, " HTCALC BO A,HGUESS= ", sqrt(ag) - sqrt(50f0), g)
    else
        rptl(s, sp == 5 ? " HTCALC MA HGUESS= " : sp == 8 || sp == 11 ? " HTCALC TO/OH HGUESS= " : " HTCALC SP/PP HGUESS= ", g)
    end
    rptl(s, " LEAVING HTCALC HGUESS= ", g)
    return g
end

function dbg_htcalc(s, ::EastCascades, sp::Int, si::Float32, ag::Float32)
    rpt(s, "(' ENTERING HTCALC, SINDX,ISPC,AG= ',F7.2,I5,F7.2)", si, sp, ag)
    g = ec_htcalc(si, sp, ag)
    if sp in (4, 6, 16)
        rptl(s, " HTCALC WP X2,X3,HGUESS = ", _hc_wfgf(flog(ag), 0.00004382f0)..., g)
    elseif sp == 11
        rptl(s, " HTCALC WH Z,HGUESS = ", 2500f0 / (si - 4.5f0), g)
    elseif sp == 15
        rptl(s, " HTCALC NF X1,X2,HGUESS= ", _hc_nf(si)..., g)
    else
        n = sp == 1 ? "WP" : sp in (2, 17) ? "WL/LL" : sp == 3 ? "DF" : sp == 5 ? "RC" : sp == 7 ? "LP" : sp == 8 ? "ES" : sp == 9 ? "AF" :
            sp == 10 ? "PP" : sp in (12, 31) ? "MH/OS" : sp == 22 ? "RA" : sp == 28 ? "WO" : "PY/OTHERS"
        rptl(s, " HTCALC " * n * " HGUESS = ", g)
    end
    return g
end

function dbg_htcalc(s, v::Union{PacificNorthwest,Olympic,WestCascades}, sp::Int, si::Float32, ag::Float32)
    rptl(s, " IN HTCALC ISPC,SINDX,AG= ", sp, si, ag)
    wc = v isa WestCascades
    g = wc ? wc_htcalc(si, sp, ag) : v isa Olympic ? op_htcalc(si, sp, ag) : pn_htcalc(si, sp, ag)
    if sp == 1
        rptl(s, " HTCALC SF SM45,HGUESS= ", si - 4.5f0, g)
    elseif sp == 2 || sp == 3
        rptl(s, " HTCALC WF/GF X2,X3,HGUESS= ", _hc_wfgf(flog(ag), 4.382f-5)..., g)
    elseif sp == 5
        rptl(s, " HTCALC RF TERM,B,TERM2,B50,HGUESS= ", _hc_rf(si, ag, 1.4151f-6, 3.0495f6)..., g)
    elseif sp == 7
        rptl(s, " HTCALC NF X1,X2,HGUESS= ", _hc_nf(si)..., g)
    elseif sp == 19 || sp == 28 || (sp == 16 && !wc)
        rptl(s, sp == 19 ? " HTCALC WH Z,HGUESS= " : wc ? " HTCALC WO Z,HGUESS= " : " HTCALC DF/WO Z,HGUESS= ", 2500f0 / (si - 4.5f0), g)
    elseif !wc && (sp == 6 || sp == 18)
        la = flog(ag)
        rptl(s, " HTCALC SS/RC AZ,BZ,HGUESS= ",
             -0.2050542f0 + 1.449615f0*la - 0.01780992f0*fpow(la, 3f0) + 6.519748f-5*fpow(la, 5f0) - 1.095593f-23*fpow(la, 30f0),
             -5.611879f0 + 2.418604f0*la - 0.2593110f0*fpow(la, 2f0) + 1.351445f-4*fpow(la, 5f0) - 1.701139f-12*fpow(la, 16f0) + 7.964197f-27*fpow(la, 36f0), g)
    else
        n = sp in (4, 10) ? "ES" : sp in (9, 12, 15) ? "IC/JP/PP" : sp == 11 ? "LP" : sp in (13, 14) ? "SP/WP" : sp == 20 ? "MH" : sp == 22 ? "RA" :
            sp == 30 ? "LL" : sp == 38 || sp == 6 ? "DEFAULT" : "MISC"
        rptl(s, " HTCALC " * n * " HGUESS= ", g)
    end
    rptl(s, " LEAVING HTCALC")
    return g
end

function dbg_htcalc(s, ::SouthCentralOregon, sp::Int, si::Float32, ag::Float32)
    jf = Int(s.plot.forest_idx); r6 = jf <= 3 || jf == 10
    rptl(s, " IN HTCALC JFOR,ISPC,SINDX,AG= ", jf, sp, si, ag)
    g = so_htcalc(jf, si, sp, ag)
    if sp in (4, 6, 12, 14)
        rptl(s, " HTCALC WF/IC/GF/SF X2,X3,HGUESS= ", _hc_wfgf(flog(ag), 0.00004382f0)..., g)
    elseif sp == 9 && r6
        rptl(s, " HTCALC SH TERM,B,TERM2,B50,HGUESS= ", _hc_rf(si, ag, 1.41512f-6, 3.04951f6)..., g)
    elseif (sp == 9 || sp == 27) && !r6
        rptl(s, sp == 9 ? " HTCALC SH DUNNING INDX,HGUESS= " : " HTCALC WO DUNNING INDX,HGUESS= ", _hc_dunning(si), g)
    elseif sp == 15
        rptl(s, " HTCALC NF X1,X2,HGUESS= ", _hc_nf(si)..., g)
    elseif sp == 19
        rptl(s, " HTCALC WH Z,HGUESS= ", 2500f0 / (si - 4.5f0), g)
    else
        n = sp == 1 ? "WP" : sp in (3, 32) ? "DF/OS" : sp == 5 ? "MH" : sp == 7 ? "LP" : sp == 8 ? "ES" : sp in (2, 10) ? "SP/PP" : sp == 13 ? "AF" :
            sp == 17 ? "WL" : sp == 18 ? "RC" : sp == 22 ? "RA" : sp == 27 ? "WO" : sp in (11, 16, 24) ? "WJ/WB/AS" : "MISC"
        rptl(s, " HTCALC " * n * " HGUESS= ", g)
    end
    return g
end

function dbg_htcalc(s, ::WestSierra, sp::Int, si::Float32, ag::Float32)
    rpt(s, "(' ENTERING HTCALC')"); rpt(s, "(' IN HTCALC SINDX,ISPC,AG =',F10.2,I5,F10.3)", si, sp, ag)
    g = ws_htcalc(Int(s.plot.forest_idx), si, sp, ag)
    rptl(s, " LEAVING HTCALC HGUESS= ", g)
    return g
end

# ls/htcalc.f (IVAR 1 LS, 2 CS, 3 NE). `h` as passed, `aget` for MODE 1 and 2; H and HTG1 of the last line as the call leaves them.
function dbg_htcalc(s, v::Union{CentralStates,LakeStates,Northeast}, mode::Int, sp::Int, aget::Float32, h::Float32; yrs::Float32 = 10f0, htg1::Float32 = 0f0,
                    si::Float32 = s.plot.sp_site_index[sp])
    ix = v isa CentralStates ? MAPCS[sp] : v isa LakeStates ? _LS_HTCALC_MAP[sp] : MAPNE[sp]
    b = LTBHEC[ix]; hmax = b[1] * fpow(si, b[2])
    ht(a) = b[6] + b[1] * fpow(si, b[2]) * fpow(1f0 - fexp(b[3] * a), b[4] * fpow(si, b[5]))
    rptl(s, " IN HTCALC INDX=", ix)
    rptl(s, " IN HTCALC B1,B2,B3,B4,B5,BH=", b...)
    rptl(s, " IN HTCALC HTMAX=", hmax, " H=", h)
    if hmax - h > 1f0
        if mode <= 0
            aget = v isa CentralStates ? cs_htcalc_age(sp, si, h) : v isa LakeStates ? ls_htcalc_age(sp, si, h) : ne_htcalc_age(sp, si, h); htg1 = 0f0
            rptl(s, " IN HTCALC AGET=", aget)
        elseif mode < 2
            h = ht(aget); rptl(s, " IN HTCALC HEIGHT ON AGE H=", h)
        else
            h0 = ht(aget); h5 = ht(aget + yrs); htg1 = h5 - h0
            rptl(s, " IN HTCALC HTG0,HTGP5,HTG1=", h0, h5, htg1)
        end
    end
    rptl(s, " HTCALC B1,B2,B3,B4,B5,SI,H,HTG1,AGET=", b[1], b[2], b[3], b[4], b[5], si, h, htg1, aget)
    return (aget, h, hmax, htg1)
end

function dbg_htcalc(s, ::Ontario, mode::Int, sp::Int, aget::Float32, h::Float32, yrs::Float32 = 10f0; ivar::Int = 1)
    si = s.plot.sp_site_index[sp]
    rptl(s, " IN HTCALC N,IVAR,ISPC,SI,YRS,H,", "AGET= ", mode, ivar, sp, si, yrs, h, aget)
    hmax = _on_htcalc_htmax(sp, si)
    rptl(s, " In HTCALC 2: HTMAX=", hmax)
    return hmax
end

# ak/htcalc.f, called by REGENT, ESADVH, ESSUBH and ESXCSH only
function dbg_htcalc(s, ::SoutheastAlaska, mode::Int, sp::Int, aget::Float32, h::Float32)
    si = s.plot.sp_site_index[sp]; n = _ak_payandeh(sp) ? "(PAYANDEH)" : "(HEGYI)"
    ak_htcalc_htmax(sp, si) - h <= 1f0 && return
    if mode == 0
        rptl(s, " IN HTCALC GETTING AGE " * n, " N=", mode, " ISPC=", sp, " HT=", h, " AGET=", ak_htcalc_age(sp, si, h), " XSITE=", si)
    elseif mode == 1
        rptl(s, " IN HTCALC GETTING HT " * n, " N=", mode, " ISPC=", sp, " HT=", ak_htcalc_height(sp, si, aget), " AGET=", aget, " XSITE=", si)
    else
        h1 = ak_htcalc_height(sp, si, aget); h2 = ak_htcalc_height(sp, si, aget + 10f0)
        rptl(s, " IN HTCALC GETTING HI " * n, " N=", mode, " ISPC=", sp, " AGET=", aget, " XSITE=", si, " H1=", h1, " H2=", h2, " HTG=", h2 - h1)
    end
    return
end

# --- FINDAG ---------------------------------------------------------------------------------------------------------------------------------
# The search along the curve, the same in {bm,ca,ci,ec,nc,so,tt,ut,wc,ws}/findag.f. `line(ag, hguess)` calls HTCALC and writes 91200. `reset`: wc
# sets INCRNG back in every turn. → (SITAGE, SITHT)
function _dbg_findag_search!(line, s, h::Float32, ag::Float32, agmax::Float32, reset::Bool = false)
    incr = 0; g = 0f0
    while true
        old = g; reset && (incr = 0)
        g = line(ag)::Float32
        if g >= 1f0
            d = abs(g - h)
            if d <= 2f0 || h < g
                rptl(s, " DIFF,TOLER,H,HGUESS,AG,SITAGE,SITHT= ", d, 2f0, h, g, ag, ag, g)
                return (ag, g)
            end
            d = g - old
            old != 0f0 && d >= 0.05f0 && (incr = 1)
            rptl(s, " IN FINDAG OLDHG,DIFF,INCRNG= ", old, d, incr)
            if incr == 1 && d < 0.05f0
                rptl(s, " SITE CURVE FLAT OLDHG,AG,HGUESS,SITAGE,", "SITHT= ", old, ag, g, ag, g)
                return (ag, g)
            end
        end
        ag += 2f0
        ag > agmax && return (agmax, h)
    end
end
const _F_FINDAG_50 = "(' LEAVING SUBROUTINE FINDAG  I,SITAGE,SITHT =',I5,2F10.3)"
_dbg_si(s, sp) = s.plot.sp_site_index[sp]

"    dbg_findag(s, s.variant, i, sp, d1, d2, h)\n\nThe trace of one CALL FINDAG for record `i`; SITAGE and SITHT are 0 before the call, as in every caller."
dbg_findag(s, ::AbstractVariant, i, sp, d1, d2, h) = nothing
dbg_findag(s, ::SoutheastAlaska, i, sp, d1, d2, h) = rpt(s, "(' IN FINDAG AK STUB --I,ISPC=',2I5,' D1,D2,H,SITAGE,SITHT,AGMAX1,HTMAX1,HTMAX2 ',8F10.2)",
    i, sp, d1, d2, h, 0f0, 0f0, 0f0, 0f0, 0f0)
dbg_findag(s, ::Union{InlandEmpire,BritishColumbia}, i, sp, d1, d2, h) =
    rpt(s, "(' LEAVING SUBROUTINE FINDAG I,SITAGE,SITHT =',I5,2F10.3)", i, _sheppard_age(h), 0f0)
dbg_findag(s, ::Kootenai, i, sp, d1, d2, h) = rpt(s, _F_FINDAG_50, i, 0f0, 0f0)

function dbg_findag(s, v::BlueMountains, i, sp, d1, d2, h)
    si = _dbg_si(s, sp); a, b, hmax, agmax = bm_findag(sp, h, si)
    if h < hmax && !(sp in (6, 11, 12, 15))
        ag = sp == 10 || sp == 17 ? max(98.38f0 * fexp(si * (-0.0422f0)) + 1f0, 2f0) : sp == 3 ? 18f0 : 2f0
        a, b = _dbg_findag_search!(s, h, ag, agmax) do ag
            g = dbg_htcalc(s, v, sp, si, ag); rpt(s, "(' IN GUESS AN AGE--I,ISPC,AGE,HGUESS,H ',2I5,3F10.2)", i, sp, ag, g, h); g
        end
    end
    rpt(s, _F_FINDAG_50, i, a, b)
end

function dbg_findag(s, v::Union{CentralCalifornia,OregonCoast}, i, sp, d1, d2, h)
    si = _dbg_si(s, sp); jf = Int(s.plot.forest_idx)
    a, b = _dbg_findag_search!(s, h, 2f0, jf <= 5 ? 400f0 : 200f0) do ag
        g = dbg_htcalc(s, v, sp, si, ag); rpt(s, "(' IN GUESS AN AGE--I,IFOR,AGE,HGUESS,H ',2I5,3F10.2)", i, jf, ag, g, h); g
    end
    rpt(s, _F_FINDAG_50, i, a, b)
end

# ci/findag.f CASE(15), tt CASE(13,16), ut CASE(20,21): Curtis' curve, `k` = the UT species
function _dbg_findag_curtis!(s, i, sp, h, k::Int, name::String)
    si = _dbg_si(s, sp); a, b, hmax, agmax = _ut_findag_so(k, h, si)
    if h >= hmax
        rptl(s, name, i, sp, agmax, h, hmax); return (a, b)
    end
    z = si - 4.5f0
    return _dbg_findag_search!(s, h, 2f0, agmax) do ag
        g = z / (0.6192f0 - 5.3394f0 / z + 240.29f0 * fpow(ag, -1.4f0) + (3368.9f0 / z) * fpow(ag, -1.4f0)) + 4.5f0
        rpt(s, "(' FINDAG,I,ISPC,AGE,HGUESS,H ',2I5,3F10.2)", i, sp, ag, g, h); g
    end
end
function dbg_findag(s, ::CentralIdaho, i, sp, d1, d2, h)
    a, b = sp == 13 ? (_sheppard_age(h), 0f0) : sp == 15 ? _dbg_findag_curtis!(s, i, sp, h, 20, " I,ISPC,AGMAX1,H,HTMAX1= ") : (0f0, h)
    rpt(s, "(' LEAVING SUBROUTINE FINDAG  ISPC,I,SITAGE,SITHT =',2I5,2F10.3)", sp, i, a, b)
end
function dbg_findag(s, v::Union{Teton,Utah}, i, sp, d1, d2, h; bautba::Float32 = 0f0)
    tt = v isa Teton; cr = tt ? sp in (15, 18) : sp in (17, 18, 19, 22)
    rptl(s, " ENTERING FINDAG I,ISPC,D1,D2,H= ", i, sp, d1, d2, h)
    a, b = 0f0, h
    if tt ? sp in (6, 14) : sp in (6, 13, 24)
        a = _sheppard_age(h)
    elseif cr
        a = cr_fndag(4, _dbg_si(s, sp), h, bautba, 0f0, sp); b = 0f0
        rptl(s, " IN FINDAG EFFAGE,SITE,H,", "BAUTBA= ", a, _dbg_si(s, sp), h, bautba)
        a <= 0f0 && (a = 1f0)
    elseif tt ? sp in (13, 16) : sp in (20, 21)
        a, b = _dbg_findag_curtis!(s, i, sp, h, sp in (16, 20) ? 20 : 21, tt ? " I,ISPC,AGEMAX,H,HTMAX1= " : " I,ISPC,AGMAX1,H,HTMAX1= ")
    end
    rptl(s, " IN FINDAG I,ISPC,H,SITAGE,SITHT =        ", i, sp, h, a, b)
    rpt(s, "(' LEAVING SUBROUTINE FINDAG')")
end
function dbg_findag(s, ::CentralRockies, i, sp, d1, d2, h; bautba::Float32 = 0f0, relden::Float32 = s.plot.relative_density)
    a = cr_fndag(Int(s.plot.model_type), _dbg_si(s, sp), h, bautba, relden, sp; T = s, i = Int(i))
    rptl(s, " IN FINDAG I,EFFAGE,SITE,H,", "BAUTBA,ISPC= ", i, a, _dbg_si(s, sp), h, bautba, sp)
end

function dbg_findag(s, v::EastCascades, i, sp, d1, d2, h)
    si = _dbg_si(s, sp); a, b, agmax, hmax, = ec_findag(Int(sp), d1, d2, h, si)
    if h >= hmax
        rptl(s, " ISPC,H,HTMAX1,AGMAX1,SITAGE,SITHT= ", sp, h, hmax, agmax, a, b)
    else
        ag = sp in EC_HT_WCFORM ? 2f0 : sp == 3 ? 18f0 : sp == 10 ? max(98.38f0 * fexp(si * (-0.0422f0)) + 1f0, 0.5f0) : 0.5f0
        a, b = _dbg_findag_search!(s, h, ag, agmax) do ag
            rptl(s, " IN FINDAG, CALLING HTCALC")
            g = dbg_htcalc(s, v, sp, si, ag); rpt(s, "(' FINDAG I,ISPC,AG,HGUESS,H ',2I5,3F10.2)", i, sp, ag, g, h); g
        end
    end
    rpt(s, "(' LEAVING SUBROUTINE FINDAG  I,SITAGE,SITHT,AGMAX1,HTMAX1 = ',I5,4F10.3)", i, a, b, agmax, hmax)
end

function dbg_findag(s, v::Klamath, i, sp, d1, d2, h)
    si = _dbg_si(s, sp); a, b = nc_findag(h, sp, si)
    h >= 300f0 || ((a, b) = _dbg_findag_search!(s, h, 2f0, 200f0) do ag
        g = dbg_htcalc(s, v, sp, si, ag); rpt(s, "(' IN GUESS AN AGE--I,AG,HGUESS,H ',I5,3F10.2)", i, ag, g, h); g
    end)
    rpt(s, "(' LEAVING SUBROUTINE FINDAG I,SITAGE,SITHT,AGMAX1,HTMAX1=',I5,4F10.3)", i, a, b, 200f0, 300f0)
end

function dbg_findag(s, v::SouthCentralOregon, i, sp, d1, d2, h)
    si = _dbg_si(s, sp); jf = Int(s.plot.forest_idx); a, b, agmax, hmax = so_findag(Int(sp), jf, h, si)
    if h >= hmax
        rptl(s, " ISPC,AGMAX1,H,HTMAX1= ", sp, agmax, h, hmax)
    elseif !(sp in (11, 16, 24))
        ag = sp == 3 ? 18f0 : sp == 2 || sp == 10 ? max(98.38f0 * fexp(si * (-0.0422f0)) + 1f0, 2f0) : 2f0
        a, b = _dbg_findag_search!(s, h, ag, agmax) do ag
            rptl(s, " IN FINDAG, CALLING HTCALC")
            g = dbg_htcalc(s, v, sp, si, ag); rpt(s, "(' FINDAG I,IFOR,ISPC,AG,HGUESS,H ',3I5,3F10.2)", i, jf, sp, ag, g, h); g
        end
    end
    rpt(s, "(' LEAVING SUBROUTINE FINDAG  I,SITAGE,SITHT,AGMAX1,HTMAX1 = ',I5,4F10.3)", i, a, b, agmax, hmax)
end

# wc/findag.f, which PN and OP link too
function dbg_findag(s, v::Union{WestCascades,PacificNorthwest,Olympic}, i, sp, d1, d2, h)
    si = _dbg_si(s, sp)
    a, b, agmax, hmax, = v isa WestCascades ? wc_findag(sp, d1, d2, h, si) : v isa Olympic ? op_findag(sp, d1, d2, h, si) : pn_findag(sp, d1, d2, h, si)
    if h >= hmax
        rptl(s, " H,HTMAX,AGMAX1,SITAGE,SITHT= ", h, hmax, agmax, a, b)
    else
        a, b = _dbg_findag_search!(s, h, 2f0, agmax, true) do ag
            g = dbg_htcalc(s, v, sp, si, ag); rpt(s, "(' IN GUESS AN AGE--AGE,HGUESS,H ',3F10.2)", ag, g, h); g
        end
    end
    rpt(s, _F_FINDAG_50, i, a, b)
end

function dbg_findag(s, v::WestSierra, i, sp, d1, d2, h)
    si = _dbg_si(s, sp); jf = Int(s.plot.forest_idx); a, b, agmax, hmax = ws_findag(sp, h, si, jf, d1, 0f0)
    if sp == 41 && h >= hmax
        rptl(s, " ISPC,AGMAX,H,HTMAX1= ", sp, agmax, h, hmax)
    elseif sp == 21
        rptl(s, " IN FINDAG TAGE,SITE,H,", "BAUTBA= ", a, si, h, 0f0)
    else
        a, b = _dbg_findag_search!(s, h, 2f0, agmax) do ag
            g = dbg_htcalc(s, v, sp, si, ag); rpt(s, "(' IN GUESS AN AGE--I,IFOR,AGE,HGUESS,H ',2I5,3F10.2)", i, jf, ag, g, h); g
        end
    end
    rpt(s, _F_FINDAG_50, i, a, b)
end

function dbg_findag(s, v::Union{CentralStates,LakeStates,Northeast}, i, sp, d1, d2, h)
    if !(v isa Northeast)
        rptl(s, "in findag before call to htcalc")
        rptl(s, "params: ", " MODE0,IVAR,ISPC,SITEAR(ISPC),YRS,H,AGET,HTMAX,HTG1")
        rptl(s, " values: ", 0, v isa CentralStates ? 2 : 1, sp, _dbg_si(s, sp), 10f0, h, 0f0, 0f0, 0f0)
    end
    old = v isa Northeast ? get(dbg_statics(s), :findag_aget, 0f0) : 0f0      # ne/findag.f never clears AGET: a tree at the top height prints the last one's
    a, hh, hmax, g = dbg_htcalc(s, v, 0, sp, old, h)
    if hmax - h <= 1f0
        h = hmax - 1.1f0; a, = dbg_htcalc(s, v, 0, sp, a, h; htg1 = g)
    end
    v isa Northeast && (dbg_statics(s)[:findag_aget] = a)
    rpt(s, "(' FINDAG - I,ISPC,AGE,H ',2I5,2F10.2)", i, sp, a, h)
    rpt(s, "(' LEAVING SUBROUTINE FINDAG')")
end

function dbg_findag(s, v::Ontario, i, sp, d1, d2, h)
    si = _dbg_si(s, sp); ba = s.plot.basal_area; a = 0f0; hmax = 0f0; ju = 16; d3 = d1; p2 = s.trees.crown_ratio[i]     # PCT(I); HTG1 stays 0
    l(t, a, hmax) = rptl(s, t * " MODE0,", "IVAR,ISPC,SITEAR(ISPC),BA,YRS,H,AGET,HTMAX,HTG1,JOSTND,", "DEBUG,D3,P2", 0, 1, sp, si, ba, 10f0, h, a, hmax,
                         0f0, ju, true, d3, p2)
    l("IN FINDAG CALLING HTCALC 1:", a, hmax)
    hmax = dbg_htcalc(s, v, 0, sp, a, h, 10f0); hmax - h > 1f0 && (a = _on_htcalc_age(sp, h, si))
    l("IN FINDAG BACK FROM HTCALC 1:", a, hmax)
    rptl(s, "In FINDAG 2", hmax, h, a, 0f0, d3, p2)
    if hmax - h <= 1f0
        h = hmax - 1.1f0
        l("IN FINDAG CALLING HTCALC 2:", a, hmax)
        dbg_htcalc(s, v, 0, sp, a, h, 10f0); hmax - h > 1f0 && (a = _on_htcalc_age(sp, h, si))
    end
    rptl(s, "In FINDAG 3", hmax, h, a, 0f0, d3, p2)
    rpt(s, "(' LEAVING SUBROUTINE FINDAG')")
end

function dbg_findag(s, v::Southern, i, sp, d1, d2, h)
    sd = s.coef.species; p = s.plot; montane = !isempty(p.eco_unit) && p.eco_unit[1] == 'M'; si = _dbg_si(s, sp)
    bc = (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5])
    hmax = htcalc_htmax(bc, sp, si, montane)
    dbg_htcalc(s, v, 0, sp, 0f0, h)
    if hmax - h <= 1f0
        h = hmax - 1.1f0; dbg_htcalc(s, v, 0, sp, 0f0, h)
    end
    rpt(s, "(' LEAVING SUBROUTINE FINDAG I,ISPC,SITAGE,SITHT= ',2I5,2F10.4)", i, sp, hmax - h <= 1f0 ? 0f0 : htcalc_age(bc, sp, si, h, montane), h)
end

# em/findag.f with em/pothtg.f in it
function em_si50_si100(s, sp::Int)
    k = Int(s.plot.site_species); x = 1 <= k <= length(s.plot.sp_site_index) ? s.plot.sp_site_index[k] : 0f0
    si50 = sp != 3 ? 0f0 : k == 3 ? x : 1.0096f0 + 0.6279f0 * x
    si100 = sp == 1 || 7 <= sp <= 10 ? (k == 3 ? (x - 1.0096f0) / 0.6279f0 : x) : sp == 2 || sp == 18 ? _dbg_si(s, sp) : 0f0
    return (si50, si100)
end
"CALL POTHTG: writes its lines and returns EFAGE, 0 where it sets none."
function dbg_pothtg(s, i, sp::Int, h::Float32, si50::Float32, si100::Float32)::Float32
    rpt(s, "(' ENTERING SUBROUTINE POTHTG  CYCLE =',I5)", dbg_icyc(s)); e = 0f0
    if sp in (1, 2, 7, 18)
        a = 9.72443f0 - 0.00091f0 * si100 * 125f0 - h; b = -0.23733f0 + 0.0149f0 * si100; c = 0.00160f0 - 0.00005f0 * si100
        rpt(s, "(' IN POTHGF 900 A,B,C = ',3F12.5)", a, b, c)
        e = c != 0f0 ? (-b + sqrt(max(b * b - 4f0 * a * c, 0f0))) / (2f0 * c) : -a / b
        rpt(s, "(' IN POTHGF 905 EFAGE,EFAG10 = ',2F12.5)", e, e + 10f0)
    elseif sp == 3
        t = h - 4.5f0; t == 1f0 && (t = 1.1f0); z = si50 - 4.5f0; x = (42.397f0 * fpow(z, 0.3197f0)) / t - 1f0
        x < 0f0 || (e = fexp((flog(x) + 1.0232f0 * flog(z) - 9.7278f0) / (-1.2934f0)))
    elseif sp == 8 || sp == 9
        rpt(s, "(' IN POTHTG H,A,D,B = ',4F12.5)", h, si100, 0.302381f0, 0.931764f0)
        if h < si100
            x = flog((1f0 - fpow(h / si100, 1f0 - 0.302381f0)) / 0.931764f0); e = x / (-0.01679f0)
            rpt(s, "(' IN POTHTG A,B,C,D,EFAG10,EFAGE,TERM1 = ',7F12.5)", si100, 0.931764f0, 0.01679f0, 0.302381f0, e + 10f0, e, x)
        end
    elseif sp == 10
        x = (3.635794f0 * fpow(si100, 0.916307f0)) / h - 1f0
        x <= 0f0 || (e = fexp((flog(x) - 6.09478f0 + 0.277025f0 * flog(si100)) / (-0.96483f0)))
    elseif sp == 12 || sp == 17
        s.trees.tpa[i] <= 0f0 || (e = _sheppard_age(h))
    end
    rpt(s, "(' LEAVING SUBROUTINE POTHTG CYCLE =',I5)", dbg_icyc(s))
    return e
end
function dbg_findag(s, ::EasternMontana, i, sp, d1, d2, h)
    rptl(s, " ENTERING FINDAG")
    rpt(s, "(' SITEAR =',10(11F10.4,/' ',8X))", view(s.plot.sp_site_index, 1:nspecies(s.variant))...)
    a, b = em_si50_si100(s, Int(sp)); e = dbg_pothtg(s, i, Int(sp), h, a, b); ab = s.trees.birth_age[i]
    rpt(s, "(' IN FINDAG--I,ISPC, SI100, H, DBH, ABIRTH= ',2I5,4F10.2)", i, sp, b, h, s.trees.dbh[i], ab <= 0f0 ? e : ab)
    rpt(s, "(' LEAVING SUBROUTINE FINDAG  CYCLE =',I5)", dbg_icyc(s))
end

"""
    dbg_findag_all!(s, "CRATET", dbh)

{v}/cratet.f "ESTIMATE MISSING TOTAL TREE AGES": the trace of FINDAG for every record without an age (DO I=1,ITRN), written apart from the
dubbing itself, which the port does at another place. comcup.f and escprs.f have the same loop, without cratet.f's species test in IE and BC.
"""
function dbg_findag_all!(s, name::String, dbh = s.trees.dbh)
    name == "" || dbg(s, name) || return                                      # "": the caller has asked already
    v = s.variant; t = s.trees; cratet = name == "CRATET"
    cratet && v isa SoutheastAlaska && return                                  # ak/cratet.f does not call it
    e = _mrep(s).e
    list = cratet ? get(e, :dbg_noage, Int[])::Vector{Int} : Int[i for i in 1:t.n if t.birth_age[i] <= 0f0]
    for i in list
        i <= t.n || continue
        sp = Int(t.species[i])
        cratet && (v isa InlandEmpire && !(sp in (18, 20, 21)) || v isa BritishColumbia && !(sp in (11, 12, 13, 15))) && continue
        if v isa CentralRockies
            k = trunc(Int, dbh[i] + 1f0); k > 41 && (k = 41); q = get(e, :dbg_bau, nothing)      # (BAU, BA, RELDEN) of `_cr_dub_ages!`
            q === nothing ? dbg_findag(s, v, i, sp, dbh[i], 0f0, t.height[i]) :
                dbg_findag(s, v, i, sp, dbh[i], 0f0, t.height[i]; bautba = q[1] === nothing ? 0f0 : max(q[1][k] / q[2], 0f0), relden = q[3])
        else
            dbg_findag(s, v, i, sp, dbh[i], 0f0, t.height[i])
        end
    end
    cratet && (delete!(e, :dbg_noage); delete!(e, :dbg_bau))
    return
end

const _FINDAG_FIRST = Union{CentralRockies,CentralIdaho,EasternMontana,InlandEmpire,BritishColumbia,Teton,Utah}    # cratet.f: FINDAG ahead of DGDRIV
"Remember, ahead of all dubbing, the records without an age, and for CR the BAUTBA that `_cr_dub_ages!` uses."
function dbg_findag_note!(s)
    dbg(s, "CRATET") || return
    t = s.trees; m999 = s.variant isa Union{CentralRockies,Teton,Utah}
    _mrep(s).e[:dbg_noage] = Int[i for i in 1:t.n if t.birth_age[i] <= 0f0 || m999 && t.birth_age[i] > 999f0]
    return
end
