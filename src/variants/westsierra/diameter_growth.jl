# =============================================================================
# diameter_growth.jl (westsierra) — WS large-tree DDS (ws/dgf.f). Chunk 3.
#
# WS's dgf.f is PER-SPECIES (identity map, length MAXSP=43, indexed by ISPC — NOT group-compressed).
# It is a leaner Prognosis than SO: NO DGMAI/DGSIC/DGCCFA/DGMACC/RELDEN terms. DGCON is assembled in
# ENTRY DGCONS (site/elev/slope/aspect + DGFOR location-class via MAPLOC), CONSPP = DGCON + COR, and the
# per-tree ln(DDS) has these branches (ws/dgf.f:641-751):
#   • GENERAL Wykoff ln(DDS): most species incl. SP(1)/DF(2)/WF(3) — with a D<10 small-tree sub-form for
#     JP(6) and the CONSJP group {2,3,7,13,22}, a WF/SF −0.15032 offset, and a hardwood 5→10-yr doubling.
#   • CASE(7) RF: dedicated original-WS red-fir eqn (CRID / PBAL / ln(PBA)).
#   • CASE(9:10,12,14:17,19:20,25:27): CA-variant surrogate (HOAVH cap 1.5 + DGBAL BAL).
#   • CASE(41) MC: SO-variant surrogate (DGBA·BA raw).
#   • CASE(21) GB: UT DF-projection (DSTAG stagnation).
#   • CASE(4,23) GS/RW: Castle-2019 sequoia/redwood DGLT-exp (uses PRD = per-point Zeide density).
# DGCONS specials: CASE(4,23) ln(SITEAR); CASE(7) RF DGLAT9(ILAT)+SITEAR; hardwoods 28-40,43 use SITEAR(2).
#
# ⚠ PRD (= ZRD(point)/XMAXPT(point), the per-point Zeide relative density from SDICAL/SDICLS) is the SAME
#   engine-gap flagged for AK #209 — it feeds ONLY CASE(4,23) GS/RW. wst01 has no GS/RW so PRD is inert
#   here (stubbed via density.point_zeide_rd if present, else 0). DSTAG (CASE 21 stagnation) likewise only
#   bites GB. Both are wired faithfully but exercised only by species absent from the ref stand.
#
# MEASURED bit-exact vs FVSws_g16 dgf per-tree LN(DDS) on wst01 (SP/DF/WF general + RF CASE7 branches).
# =============================================================================

# ── WS per-species scalar coefficients (ws/dgf.f DATA), length 43, index = ISPC.
const WS_DGLD = Float32[
  1.0857,0.8641,1.2854,0.0,1.29079, 0.51047,0.0,0.96103,1.218279,1.218279,
  1.0857,1.077154,1.2854,1.077154,1.077154, 1.077154,1.077154,0.96103,1.077154,1.077154,
  0.0,0.8641,0.0,1.0857,1.077154, 1.077154,1.077154,1.23911,1.23911,1.23911,
  1.23911,1.23911,1.23911,0.99531,0.99531, 0.99531,0.99531,0.99531,0.99531,1.23911,
  0.889596,1.1783,1.23911]
const WS_DGCR = Float32[
  0.3910,0.4246,-1.0191,0.0,-0.0906, 0.91422,0.0,0.4126,3.167164,3.167164,
  0.3910,-0.276387,-1.0191,-0.276387,-0.276387, -0.276387,-0.276387,0.4126,-0.276387,-0.276387,
  0.0,0.4246,0.0,0.3910,-0.276387, -0.276387,-0.276387,-1.20841,-1.20841,-1.20841,
  -1.20841,-1.20841,-1.20841,2.08524,2.08524, 2.08524,2.08524,2.08524,2.08524,-1.20841,
  1.732535,0.9492,-1.20841]
const WS_DGCRSQ = Float32[
  0.0,0.0,0.9104,0.0,0.0, 0.27758,0.0,0.0,-1.568333,-1.568333,
  0.0,1.063732,0.9104,1.063732,1.063732, 1.063732,1.063732,0.0,1.063732,1.063732,
  0.0,0.0,0.0,0.0,1.063732, 1.063732,1.063732,2.31782,2.31782,2.31782,
  2.31782,2.31782,2.31782,-0.98396,-0.98396, -0.98396,-0.98396,-0.98396,-0.98396,2.31782,
  0.0,0.0,2.31782]
const WS_DGDBAL = Float32[
  -0.00579,-0.01127,-0.00628,0.0,-0.00544, -0.01282,0.0,-0.01265,0.0,0.0,
  -0.00579,0.0,-0.00628,0.0,0.0, 0.0,0.0,-0.01265,0.0,0.0,
  0.0,-0.01127,0.0,-0.00579,0.0, 0.0,0.0,-0.00199,-0.00199,-0.00199,
  -0.00199,-0.00199,-0.00199,-0.00147,-0.00147, -0.00147,-0.00147,-0.00147,-0.00147,-0.00199,
  -0.001265,-0.00016,-0.00199]
const WS_DGBA = Float32[
  -0.1313,0.0,-0.21056,0.0,-0.23182, -0.01880,0.0,-0.1431,-0.267873,-0.267873,
  -0.1313,0.0,-0.21056,0.0,0.0, 0.0,0.0,-0.1431,0.0,0.0,
  0.0,0.0,0.0,-0.1313,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.0,0.0,0.0, 0.0,0.0,0.0,0.0,0.0,
  -0.000981,-0.3270,0.0]
const WS_DGHAH = Float32[
  0.0,0.0,0.0,0.0,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.0,0.0,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.0,0.0,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.0,0.50155,0.50155, 0.50155,0.50155,0.50155,0.50155,0.0,
  0.0,0.0,0.0]
const WS_DGPCCF = Float32[
  -0.00058,-0.00018,-0.00091,0.0,-0.00098, -0.00099,0.0,-0.00084,-0.000338,-0.000338,
  -0.00058,0.0,-0.00091,0.0,0.0, 0.0,0.0,-0.00084,0.0,0.0,
  0.0,-0.00018,0.0,-0.00058,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.0,-0.0018,-0.0018, -0.0018,-0.0018,-0.0018,-0.0018,0.0,
  0.0,0.0,0.0]
const WS_DGCASP = Float32[
  0.01664,0.0,-0.1804,0.0,0.0, -0.16447,-0.4919,0.26986,0.0,0.0,
  0.01664,0.649870,-0.1804,0.649870,0.649870, 0.649870,0.649870,0.26986,0.649870,0.649870,
  0.0,0.0,0.0,0.01664,0.649870, 0.649870,0.649870,0.08632,0.08632,0.08632,
  0.08632,0.08632,0.08632,-0.19935,-0.19935, -0.19935,-0.19935,-0.19935,-0.19935,0.08632,
  0.085958,0.0,0.08632]
const WS_DGSASP = Float32[
  -0.00350,0.0,-0.1183,-0.10656,0.0, 0.05342,0.0,0.09668,0.0,0.0,
  -0.00350,0.951834,-0.1183,0.951834,0.951834, 0.951834,0.951834,0.09668,0.951834,0.951834,
  0.0,0.0,-0.10656,-0.00350,0.951834, 0.951834,0.951834,-0.11954,-0.11954,-0.11954,
  -0.11954,-0.11954,-0.11954,-0.03587,-0.03587, -0.03587,-0.03587,-0.03587,-0.03587,-0.11954,
  -0.86398,0.0,-0.11954]
const WS_DGSLOP = Float32[
  0.7603,0.0,0.0,-1.29627,0.0, -0.05469,0.0,0.90804,0.0,0.0,
  0.7603,0.0,0.0,0.0,0.0, 0.0,0.0,0.90804,0.0,0.0,
  0.0,0.0,-1.29627,0.7603,0.0, 0.0,0.0,0.85815,0.85815,0.85815,
  0.85815,0.85815,0.85815,0.73530,0.73530, 0.73530,0.73530,0.73530,0.73530,0.85815,
  0.0,0.0,0.85815]
const WS_DGSLSQ = Float32[
  -2.2339,0.0,0.0,0.87335,0.0, 0.0,0.0,-2.04028,0.0,0.0,
  -2.2339,0.0,0.0,0.0,0.0, 0.0,0.0,-2.04028,0.0,0.0,
  0.0,0.0,0.87335,-2.2339,0.0, 0.0,0.0,-1.17209,-1.17209,-1.17209,
  -1.17209,-1.17209,-1.17209,-0.99561,-0.99561, -0.99561,-0.99561,-0.99561,-0.99561,-1.17209,
  0.0,0.0,-1.17209]
const WS_DGEL = Float32[
  0.01919,0.00489,0.0,0.0,-0.00919, 0.00304,0.0,0.00323,0.0,0.0,
  0.01919,0.0,0.0,0.0,0.0, 0.0,0.0,0.00323,0.0,0.0,
  0.0,0.00489,0.0,0.01919,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.0,0.0,0.0, 0.0,0.0,0.0,0.0,0.0,
  -0.075986,0.0,0.0]
const WS_DGELSQ = Float32[
  -0.00025,0.0,0.0,0.00019,0.00019, 0.0,0.0,0.0,0.0,0.0,
  -0.00025,0.0,0.0,0.0,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.00019,-0.00025,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.0,0.0,0.0,0.0,0.0, 0.0,0.0,0.0,0.0,0.0,
  0.001193,0.0,0.0]
const WS_DGSITE = Float32[
  0.5827,0.5040,0.5260,0.0,0.3737, 0.96412,0.0,0.6828,0.566946,0.566946,
  0.5827,0.0,0.5260,0.0,0.0, 0.0,0.0,0.6828,0.0,0.0,
  0.0,0.5040,0.0,0.5827,0.0, 0.0,0.0,0.32093,0.32093,0.32093,
  0.32093,0.32093,0.32093,0.01200,0.01200, 0.01200,0.01200,0.01200,0.01200,0.32093,
  0.227307,0.4401,0.32093]
const WS_DGDS = Float32[
  -0.000288,-0.000290,-0.000584,0.0,-0.00061, -0.000222,0.0,-0.000375,-0.0014178,-0.0014178,
  -0.000288,0.0,-0.000584,0.0,0.0, 0.0,0.0,-0.000375,0.0,0.0,
  0.0,-0.000290,0.0,-0.000288,0.0, 0.0,0.0,-0.000338,-0.000338,-0.000338,
  -0.000338,-0.000338,-0.000338,-0.000373,-0.000373, -0.000373,-0.000373,-0.000373,-0.000373,-0.000338,
  0.0,-0.000660,-0.000338]
const WS_OBSERV = Float32[
  650,480,3301,8928,1339, 1114,9,1528,372,372,
  650,84,3301,84,84, 84,84,1528,84,84,
  1000,480,8928,650,84, 84,84,583,583,583,
  583,583,583,6504,6504, 6504,6504,6504,6504,583,
  220,419,583]
const WS_DDSMX1 = Float32[
  -3.91,-3.06,-2.81,-3.91,-2.20, -3.71,-2.81,-2.07,0.0,0.0,
  -3.91,0.0,-2.81,0.0,0.0, 0.0,0.0,-2.07,0.0,0.0,
  0.0,-3.06,-3.91,-3.91,0.0, 0.0,0.0,-2.20,-2.20,-2.20,
  -2.20,-2.20,-2.20,-2.20,-2.20, -2.20,-2.20,-2.20,-2.20,-2.20,
  0.0,-3.71,-2.20]
const WS_DDSMX2 = Float32[
  1.42,1.27,1.24,1.42,1.08, 1.25,1.24,1.09,0.0,0.0,
  1.42,0.0,1.24,0.0,0.0, 0.0,0.0,1.09,0.0,0.0,
  0.0,1.27,1.42,1.42,0.0, 0.0,0.0,1.08,1.08,1.08,
  1.08,1.08,1.08,1.08,1.08, 1.08,1.08,1.08,1.08,1.08,
  0.0,1.25,1.08]

# DGLAT9[ILAT] (ws/dgf.f DATA) — RF(7) latitude constant (ILAT 1..5 from NINT(TLAT)).
const WS_DGLAT9 = Float32[0.1434, 0.3191, 0.1434, 0.2246, 0.1434]

# MAPLOC[ifor, isp] (ws/dgf.f DATA MAPLOC(7,MAXSP) → jl [ifor,isp]; forest 1..7 → location class 1..3).
const WS_MAPLOC = Int[
  1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1;  # forest 1
  2 1 2 1 1 1 1 2 1 1 2 1 2 1 1 1 1 2 1 1 1 1 1 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1;  # forest 2
  2 2 3 1 2 1 1 2 1 1 2 1 3 1 1 1 1 2 1 1 1 2 1 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1;  # forest 3
  2 1 3 1 3 1 1 1 1 1 2 1 3 1 1 1 1 1 1 1 1 1 1 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1;  # forest 4
  1 1 1 1 1 1 1 2 1 1 1 1 1 1 1 1 1 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 2 1;  # forest 5
  2 1 3 1 1 1 1 1 1 1 2 1 3 1 1 1 1 1 1 1 1 1 1 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1;  # forest 6
  1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1]  # forest 7

# DGFOR[iloc, isp] (ws/dgf.f DATA DGFOR(3,MAXSP) → jl [iloc,isp]; loc class 1..3 via MAPLOC).
const WS_DGFOR = Float32[
  -0.70344 -0.5260 0.0755 -1.69950 0.02786 -1.81306 0.0 -0.8882 -2.058828 -2.058828 -0.70344 0.564402 0.0755 0.564402 0.564402 0.564402 0.564402 -0.8882 0.564402 0.564402 0.0 -0.5260 -1.69950 -0.70344 0.564402 0.564402 0.564402 -2.68349 -2.68349 -2.68349 -2.68349 -2.68349 -2.68349 -0.94563 -0.94563 -0.94563 -0.94563 -0.94563 -0.94563 -2.68349 -0.107648 -0.02772 -2.68349;  # loc 1
  -0.90272 -0.9842 -0.3099 0.0 0.21393 -2.3037 0.0 -1.0712 0.0 0.0 -0.90272 0.0 -0.3099 0.0 0.0 0.0 0.0 -1.0712 0.0 0.0 0.0 -0.9842 0.0 -0.90272 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.1327 0.0;  # loc 2
  0.0 -0.7603 -0.0440 0.0 -0.04927 0.0 0.0 0.0 0.0 0.0 0.0 0.0 -0.0440 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 -0.7603 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0]  # loc 3

# ws/dgf.f ENTRY DGCONS — per-species DGCON + ATTEN. IFOR used directly (forest 1..7 via MAPLOC).
# CASE(4,23) GS/RW ln(SITEAR); CASE(7) RF DGLAT9(ILAT)+SITEAR; hardwoods 28-40,43 use SITEAR(2) as TSITE.
function ws_dgcons!(s::StandState)
    c = s.calib; p = s.plot
    ifor = Int(p.forest_idx)
    (ifor < 1 || ifor > 7) && (ifor = 1)
    elev = p.elevation; slope = p.slope; asp = p.aspect
    sina = fsin(asp); cosa = fcos(asp)
    itlat = round(Int, p.latitude, RoundNearestTiesAway)   # NINT(TLAT) — a LOCATE latitude may be x.5
    ilat = itlat <= 35 ? 1 : itlat == 36 ? 2 : itlat == 37 ? 3 : itlat == 38 ? 4 : 5
    ctl = s.control
    cor2on = ctl.dg_cor2_on
    @inbounds for isp in 1:43
        sitear = p.sp_site_index[isp]
        temel = elev
        (isp == 41 && temel > 30f0) && (temel = 30f0)
        if isp == 4 || isp == 23                                  # GS/RW (Castle 2019)
            dgcon = -3.502444f0 + 0.415435f0 * flog(sitear)
        elseif isp == 7                                           # RF (original WS, latitude)
            dgcon = WS_DGLAT9[ilat] - 0.00700f0 * elev - 0.83400f0 * slope * slope +
                    0.00734f0 * sitear
        else                                                      # DEFAULT Wykoff DGCON
            tsite = sitear
            ((28 <= isp <= 40) || isp == 43) && (tsite = p.sp_site_index[2])   # hardwoods use SITEAR(DF)
            isfor = WS_MAPLOC[ifor, isp]
            dgcon = WS_DGFOR[isfor, isp] + WS_DGEL[isp] * temel + WS_DGELSQ[isp] * temel * temel +
                    WS_DGSASP[isp] * sina * slope + WS_DGCASP[isp] * cosa * slope +
                    WS_DGSLOP[isp] * slope + WS_DGSLSQ[isp] * slope * slope +
                    WS_DGSITE[isp] * flog(tsite)
        end
        # LDCOR2 (READCORD/REUSCORD): add ln(COR2) to DGCON, except GS/RW. Default COR2=1 ⇒ inert.
        if cor2on && !(isp == 4 || isp == 23) && ctl.dg_cor2[isp] > 0f0
            dgcon += flog(ctl.dg_cor2[isp])
        end
        c.dg_const[isp] = dgcon
        c.atten[isp] = WS_OBSERV[isp]
    end
    return s
end

# ws/dgf.f main body — per-tree WK2 = LN(DDS). Branches: GENERAL / RF(7) / CA-surrogate(9:10,12,14:17,
# 19:20,25:27) / MC(41) / GB(21) / GS-RW(4,23). CONSPP = DGCON + COR (GS/RW get no COR here).
const WS_CA_SURR = Set{Int}([9,10,12,14,15,16,17,19,20,25,26,27])
const WS_CONSJP_GRP = Set{Int}([2,3,7,13,22])
const WS_HARDWOOD_5YR = Set{Int}([28,29,30,31,32,33,34,35,36,37,38,39,40,43])
const WS_DDSMAX_SP = Set{Int}([1,2,3,5,6,7,8,11,13,18,22,24,28,29,30,31,32,33,40,42,43])

# ws/dgf.f:488-545: what DGF writes before its species loop. The stagnation values (RELSDI, DSTAG) are only shown: no species uses them (see case 21).
function _ws_dgf_stag!(s::StandState, D::Bool)
    p, t = s.plot, s.trees
    sumd2 = sumtre = dgqmd = 0f0
    if t.n > 0
        dbh = dbg_dbh(s)
        for i in 1:t.n; sumd2 += dbh[i] * dbh[i] * t.tpa[i]; sumtre += t.tpa[i]; end
        D && rptl(s, " SUMD2,SUMTRE= ", sumd2, sumtre)
        dgqmd = sqrt(sumd2 / sumtre)
    end
    (dbg_icyc(s) > 0 && p.basal_area > 0f0) || return
    dbg_dgf_sdimax!(s); D || return
    stdsdi = dgqmd > 0f0 ? sumtre * fpow(dgqmd / 10f0, 1.605f0) : 0f0
    sdimax = s.control.lbamax ? stand_sdimax(s) : point_zeide!(s)[3]; relsdi = sdimax > 0f0 ? stdsdi / sdimax : 0f0
    rptl(s, " STDSDI,SDIMAX,RELSDI= ", stdsdi, sdimax, relsdi)
    relsdi = min(relsdi, 0.85f0)
    rptl(s, " STAGNATION EFFECT= ", relsdi > 0.7f0 ? 3.33333f0 * (1f0 - relsdi) : 1f0)
    rptl(s, " STAGNATION FLAGS = ", zeros(Int, 43))
    return
end

function dgf!(s::StandState, ::WestSierra)
    p, t, c = s.plot, s.trees, s.calib
    dens = s.density; sd = s.coef.species
    wk2 = view(s.scratch.wk, 2, :)
    ba = p.basal_area; avh = p.avg_height
    slope = p.slope; asp = p.aspect
    cosa = fcos(asp)
    lncor2(sp, x) = s.control.dg_cor2_on && s.control.dg_cor2[sp] > 0f0 ? x + flog(s.control.dg_cor2[sp]) : x      # READCORD in CONSJP, too (ws/dgf.f:601, 604)
    prdf = ws_point_prd_fn(s)                                     # ZRD/XMAXPT per point (ws/dgf.f:506-525)
    D = dbg(s, "DGF"); ord = dbg_ord(s, D)
    D && (_dbg_dgf_enter!(s); rpt(s, "(' DGCON =',/,11(1X,F10.5))", view(c.dg_const, 1:43)...))
    dbg_any(s) && (dbg_dgf_calls!(s; zrd = D ? point_zeide!(s)[2] : nothing); _ws_dgf_stag!(s, D))
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]; d <= 0f0 && continue
        isp = Int(t.species[i])
        pt_i = Int(t.plot_id[i])
        pccf = (1 <= pt_i <= length(dens.point_ccf)) ? dens.point_ccf[pt_i] : 0f0
        icr = Float32(t.crown_pct[i])                             # ICR (crown %, 0-100)
        cr = icr / 100f0                                          # ws/dgf.f:618 CR=FLOAT(ICR(I))/100. (a divide, not ×0.01)
        pctfrac = 1f0 - t.crown_ratio[i] / 100f0                  # 1 − PCT/100 (BA-percentile complement)
        bal = pctfrac * ba
        ald = flog(d)
        hoavh = avh > 0f0 ? t.height[i] / avh : 0f0
        alba = ba > 0f0 ? flog(ba) : 0f0
        cor = c.dg_cor[isp]
        si = p.sp_site_index[isp]
        conspp = (isp == 4 || isp == 23) ? c.dg_const[isp] : c.dg_const[isp] + cor
        # Point BA (PTBAA) and PBAL — RF/redwood competition. PBAL from RAW PBA; PBA fixed up after.
        pba_raw = (1 <= pt_i <= length(dens.point_ba)) ? dens.point_ba[pt_i] : 0f0
        pbal = pba_raw * pctfrac
        pbal < 0f0 && (pbal = bal)
        pba = pba_raw <= 0f0 ? (ba > 1f0 ? ba : 1f0) : pba_raw
        crid = d < 2f0 ? 1.8f0 : ((icr * icr) / flog(d + 1f0)) / 1000f0

        if isp in WS_CA_SURR                                      # CA-variant surrogate
            hv = hoavh > 1.5f0 ? 1.5f0 : hoavh
            dgbal = (isp == 9 || isp == 10) ? 0f0 : -0.000893f0
            dds = conspp + WS_DGLD[isp] * ald + WS_DGCR[isp] * cr + WS_DGCRSQ[isp] * cr * cr +
                  WS_DGDS[isp] * d * d + WS_DGDBAL[isp] * bal / flog(d + 1f0) +
                  WS_DGPCCF[isp] * pccf + WS_DGHAH[isp] * hv + WS_DGBA[isp] * alba + dgbal * bal
        elseif isp == 41                                          # MC (SO surrogate) — DGBA·BA raw
            hv = hoavh > 1.5f0 ? 1.5f0 : hoavh
            dds = conspp + WS_DGLD[isp] * ald + WS_DGCR[isp] * cr + WS_DGCRSQ[isp] * cr * cr +
                  WS_DGDS[isp] * d * d + WS_DGDBAL[isp] * bal / flog(d + 1f0) +
                  WS_DGPCCF[isp] * pccf + WS_DGHAH[isp] * hv + WS_DGBA[isp] * ba
        elseif isp == 21                                          # GB (UT DF-projection + DSTAG)
            dpp = d < 1f0 ? 1f0 : d
            batem = ba < 5f0 ? 5f0 : ba
            bark = ws_bratio(sd, isp, d)
            df = 0.25897f0 + 1.03129f0 * dpp - 0.0002025464f0 * batem + 0.00177f0 * si
            (df - dpp) > 1f0 && (df = dpp + 1f0)
            df < dpp && (df = dpp)
            diagr = (df - dpp) * bark
            # ws/dgf.f:543-559 DSTAG (RELSDI stagnation) is unreachable in WS: ISTAGF is zeroed in ws/grinit.f and only
            # SDIMAX field 7 sets it, for VARACD CR/TT/UT only (vbase/initre.f:2970-2995) ⇒ the multiplier is 1 here.
            dds = diagr <= 0f0 ? -9.21f0 : flog(diagr * (2f0 * dpp * bark + diagr)) + cor + c.dg_const[isp]
            dds < -9.21f0 && (dds = -9.21f0)
        elseif isp == 4 || isp == 23                             # GS/RW (Castle 2019 DGLT-exp)
            prd = prdf(pt_i)
            bark = ws_bratio(sd, isp, d)
            D && dbg_dgf_rw!(s, isp, conspp, d, pbal, prd, cr, bark)
            dds = rw_dglt_lndds(conspp, d, pbal, prd, cr, slope, cosa, bark) + cor + flog(cor2_of(s, isp))
        elseif isp == 7                                          # RF (original WS)
            dds = conspp + 1.53339f0 * ald - 0.47442f0 * d * d / 1000f0 +
                  0.35739f0 * crid - 0.44256f0 * pbal / flog(d + 1f0) / 100f0 -
                  0.12359f0 * flog(pba)
        else                                                     # GENERAL Wykoff (SP/DF/WF/…)
            dds = conspp + WS_DGLD[isp] * ald + WS_DGCR[isp] * cr + WS_DGCRSQ[isp] * cr * cr +
                  WS_DGDS[isp] * d * d + WS_DGDBAL[isp] * bal / flog(d + 1f0) +
                  WS_DGPCCF[isp] * pccf + WS_DGHAH[isp] * hoavh + WS_DGBA[isp] * alba
            (isp == 3 || isp == 13) && (dds -= 0.15032f0)        # WF/SF offset
            if d < 10f0                                           # small-tree sub-forms (JP / CONSJP grp)
                if isp == 6
                    consjp = lncor2(isp, ws_consjp(s, isp, si, cor))
                    dds = consjp + 1.23864f0 * ald + 0.64311f0 * cr - 0.48754f0 * alba -
                          0.00189f0 * bal / flog(d + 1f0) - 0.00096f0 * pccf
                elseif isp in WS_CONSJP_GRP
                    consjp = lncor2(isp, cor + 0.233713f0 * flog(si) + 1.53962f0)
                    dds = consjp - 0.52776f0 * alba + 1.64163f0 * ald -
                          0.00205f0 * bal / flog(d + 1f0) - 0.00105f0 * pccf
                end
            end
            (isp in WS_HARDWOOD_5YR) && (dds = flog(fexp(dds) * 2f0))   # 5-yr → 10-yr
        end
        isp == 5 && (dds += 0.30f0 * (0.80f0 + 0.004f0 * (si - 50f0)))   # IC calibration bump
        dds < -9.21f0 && (dds = -9.21f0)
        wk2[i] = dds
        if D                                                     # ws/dgf.f:763-781
            rpt(s, "(' IN DGF, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  PBAL=',F7.2,',  CRID=',F7.4/'  PBA=',F9.3,',   CONSPP=',F10.4,',  LN(DDS),=',F7.4)",
                i, isp, d, pbal, crid, pba, conspp, dds)
            icr > 0f0 && isp in WS_DDSMAX_SP && dds > WS_DDSMX1[isp] + WS_DDSMX2[isp] * flog(icr * dbg_dbh(s)[i]) &&
                rpt(s, "(' ******WARNING DDS BOUND BEING INVOKED TREE,SPECIES=',2I5)", i, isp)
        end
        # ⚠ ws/dgf.f computes a DDSMAX bound (:774-785) here, but the WK2(I)=DDS store (:761) precedes it
        # and WK2 is NEVER re-stored after the cap — the bound is DEAD CODE w.r.t. WK2 (a WS quirk; other
        # variants store WK2 after the cap). Faithful behaviour = do NOT cap wk2 (WS_DDSMX1/2 stay unused).
        # MEASURED vs live FVSws_g16 (DEBUG DGF DGDRIV, FIA 23989620010900 JP I=1 D=5.6 ICR=85): the bound fires
        # ("DDS BOUND BEING INVOKED", DDSMAX = −3.71+1.25·ln(85·5.6) = 4.00) yet DGDRIV's WKI = 10.5241 =
        # sqrt(D²+exp(5.3774))−D on the UNcapped LN(DDS) 5.3774; the DG that live keeps (5.8302) is ws/dgbnd.f's.
    end
    D && _dbg_dgf_leave!(s)
    return s
end

# CASE(6) JP small-tree CONSJP (ws/dgf.f:594-601). FORCON=0.74162 default; IFOR==2→0.59493; IGL==2→
# 0.854515 (never in live: ws/forkod.f sets IGL=KFOR(IFOR)=1, since IFOR 7 is remapped to 3 before its IGL=2 test).
@inline function ws_consjp(s::StandState, isp::Int, si::Float32, cor::Float32)
    p = s.plot
    ifor = Int(p.forest_idx); slope = p.slope; asp = p.aspect; elev = p.elevation
    forcon = ifor == 2 ? 0.59493f0 : 0.74162f0
    return cor + 0.40657f0 * flog(si) + 0.56709f0 * slope - 0.14671f0 * fcos(asp) * slope +
           0.26785f0 * fsin(asp) * slope - 0.00164f0 * elev + forcon
end

"""PRD(pt) = ZRD(pt)/XMAXPT(pt) — ws/dgf.f:506-525 (SDICAL IWHO=2 + SDICLS per point, all species and sizes) and
ws/crown.f:321. One point_zeide! pass per call site; returns a closure over the point index (0 when XMAXPT≤0).
The old ws_point_prd read a Density field that never existed and returned 0 for every point, so RW/GS DG
(−0.42078·PRD) and every WS DUBSCR crown ran with PRD=0 (measured: live RW PRD 0.0665, DGLT 2.3795 vs jl 2.4471)."""
function ws_point_prd_fn(s::StandState)
    xmaxpt, zrd, _ = point_zeide!(s)
    return pt -> (1 <= pt <= length(xmaxpt) && xmaxpt[pt] > 0f0) ? zrd[pt] / xmaxpt[pt] : 0f0
end


# ws/dgbnd.f DATA DGAMAX/DGBMAX/DGCMAX (43 species): the large-tree DG envelope DGMAX = A·DBH^B·EXP(C·DBH), applied
# for DBH≥3 to CASE(1:3,5:8,11,13,18,22,24,28:40,42:43) with a DG≥0 floor, then the SIZCAP cap. ca/so dgbnd.f are
# SIZCAP-only; this envelope is WS's own.
const WS_DGAMAX = Float32[4.9094,1.8388,3.8681,4.9094,1.9557, 3.7202,3.8681,3.7202,0,0, 4.9094,0,3.8681,0,0,
                          0,0,3.7202,0,0, 0,1.8388,4.9094,4.9094,0, 0,0,1.9557,1.9557,1.9557,
                          1.9557,1.9557,1.9557,1.9557,1.9557, 1.9557,1.9557,1.9557,1.9557,1.9557, 0,3.7202,1.9557]
const WS_DGBMAX = Float32[0.4678,0.7319,0.5043,0.4678,0.4655, 0.3860,0.5043,0.3860,0,0, 0.4678,0,0.5043,0,0,
                          0,0,0.3860,0,0, 0,0.7319,0.4678,0.4678,0, 0,0,0.4655,0.4655,0.4655,
                          0.4655,0.4655,0.4655,0.4655,0.4655, 0.4655,0.4655,0.4655,0.4655,0.4655, 0,0.3860,0.4655]
const WS_DGCMAX = Float32[-0.04365,-0.05194,-0.04492,-0.04365,-0.05613, -0.03852,-0.04492,-0.03852,0,0,
                          -0.04365,0,-0.04492,0,0, 0,0,-0.03852,0,0, 0,-0.05194,-0.04365,-0.04365,0,
                          0,0,-0.05613,-0.05613,-0.05613, -0.05613,-0.05613,-0.05613,-0.05613,-0.05613,
                          -0.05613,-0.05613,-0.05613,-0.05613,-0.05613, 0,-0.03852,-0.05613]
const _WS_DGBND_SP = BitSet([1,2,3,5,6,7,8,11,13,18,22,24,28,29,30,31,32,33,34,35,36,37,38,39,40,42,43])

"ws/dgbnd.f — DGMAX = DGAMAX·DBH^DGBMAX·EXP(DGCMAX·DBH) for DBH≥3 on the listed species (then DG≥0), then SIZCAP."
@inline function ws_dgbnd(sp::Int, dbh::Float32, ddg::Float32, sizcap1::Float32, sizcap3::Float32)::Float32
    if sp in _WS_DGBND_SP && dbh >= 3f0
        dgmax = WS_DGAMAX[sp] * fpow(dbh, WS_DGBMAX[sp]) * fexp(WS_DGCMAX[sp] * dbh)   # gfortran powf/expf
        ddg > dgmax && (ddg = dgmax)
        ddg < 0f0 && (ddg = 0f0)
    end
    if (dbh + ddg) > sizcap1 && sizcap3 < 1.5f0
        ddg = sizcap1 - dbh
        ddg < 0.01f0 && (ddg = 0.01f0)
    end
    return ddg
end
