# =============================================================================
# v2_sei.jl (britishcolumbia) — the V2 (ESSF/MS/PP, LV2ATV) SEI recalibration (canada/bc/becset.f "LARGE TREE VERSION 2
# INTERIM CALIBRATION"), read by DGCONS/DGF (dgf.f:1854-1877, 2026-2070), DGDRIV's SEIMORT (dgdriv.f:236-239), MORCON
# (morts.f:1004-1031) and REGENT's RHCON (regent.f:2032-2035).
#   - the stand's BEC/site series picks (IBEC, IBECX, IBECY) from the KAM/CAR or NEL table (becset.f:879-1048); an
#     unlisted series falls to MSdk/01 (IBEC 660) and is RENAMED (BEC%FullName='MSdk', LBECNEW);
#   - LLTDGOK(sp) = LKOK/LNOK(IBECY,sp); SEICON(sp) = INTRCP(sp) + KCOEF/NCOEF(IBECX,sp) (becset.f:1191-1203);
#   - JBECY = the first LTHGMOD subzone whose 7-char name equals FullName and that is parameterised (becset.f:1076-1083);
#   - ITYPE := the habitat of IBEC unless renamed (becset.f:1112-1137); a renamed stand keeps grinit's ITYPE=4.
# =============================================================================
const BC_SEI_KCOEF = (Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, -0.477190f0, -0.477190f0, -0.134774f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.216504f0, 0.216504f0, 0.216504f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, -0.496461f0, -0.496461f0, -0.496461f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, -0.496461f0, -0.496461f0, -0.496461f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, -0.597169f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.216504f0, 0.216504f0, 0.216504f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0])   # [sp][IBECX] KAM/CAR (becset.f DATA K<sp>)
const BC_SEI_NCOEF = (Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, -0.477190f0, -0.477190f0, -0.134774f0, -0.134774f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.216504f0, 0.216504f0, 0.216504f0, 0.216504f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, -0.496461f0, -0.496461f0, -0.496461f0, -0.496461f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.268814f0, 0.268814f0, 0.268814f0, 0.268814f0, 0.0f0, -0.680737f0, -0.680737f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.265099f0, 0.0f0, 0.0f0, 0.720272f0, 0.720272f0, 0.720272f0, 0.720272f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, -0.496461f0, -0.496461f0, -0.496461f0, -0.496461f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.268814f0, 0.268814f0, 0.268814f0, 0.268814f0, 0.0f0, -0.680737f0, -0.680737f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.216504f0, 0.216504f0, 0.216504f0, 0.216504f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0],
    Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0])   # [sp][IBECX] NEL (DATA N<sp>)
const BC_SEI_LKOK = (Bool[false, false, false, false, false, false],
    Bool[false, false, true, false, false, false],
    Bool[false, true, true, true, false, false],
    Bool[false, false, true, false, false, false],
    Bool[false, false, false, false, false, false],
    Bool[false, false, false, false, false, false],
    Bool[false, false, true, true, false, false],
    Bool[false, false, true, true, false, false],
    Bool[false, false, true, false, false, false],
    Bool[false, true, false, false, false, false],
    Bool[false, false, false, false, false, false],
    Bool[false, false, false, false, false, false],
    Bool[false, false, false, false, false, false],
    fill(false, 6),
    Bool[false, false, false, false, false, false])   # [sp][IBECY] KAM/CAR; OC: becset.f:731 initialises LKFD twice and never LKOC ⇒ all .FALSE. (measured)
const BC_SEI_LNOK = (Bool[false, false, false, false, false, false, false, false, true],
    Bool[false, false, true, false, false, false, false, false, false],
    Bool[false, true, true, true, false, false, false, false, false],
    Bool[false, false, true, false, true, false, true, false, true],
    Bool[false, false, false, false, false, false, false, false, false],
    Bool[false, false, false, false, false, false, false, false, false],
    Bool[false, false, true, true, true, false, false, false, true],
    Bool[false, false, true, true, true, false, true, false, true],
    Bool[false, false, true, false, true, false, true, false, true],
    Bool[false, true, false, false, false, false, false, false, false],
    Bool[false, false, false, false, false, false, false, false, false],
    Bool[false, false, false, false, false, false, false, false, false],
    Bool[false, false, false, false, false, false, false, false, false],
    Bool[false, true, true, true, false, false, false, false, false],
    Bool[false, false, false, false, false, false, false, false, false])   # [sp][IBECY] NEL
const BC_SEI_INTRCP = Float32[-1.200116f0, 0.031636f0, -0.379727f0, -0.354087f0, -0.531580f0, 0.303820f0, -0.592774f0, -1.467097f0, -0.655108f0, -2.015720f0, 0.0f0, 0.0f0, 0.0f0, -0.379727f0, 0.0f0]
const BC_SEI_SEISLP = Float32[0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, -0.819996f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0]
const BC_SEI_SEISAS = Float32[0.0f0, 0.0f0, 0.000728f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, -1.114708f0, 0.0f0, 0.0f0, 0.0f0, 0.000728f0, 0.0f0]
const BC_SEI_SEICAS = Float32[0.0f0, 0.0f0, 0.0f0, -0.406713f0, 0.0f0, 0.0f0, -0.091611f0, 0.0f0, -0.746618f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0]
const BC_SEI_SEIELV = Float32[0.017243f0, 0.0f0, 0.000369f0, 0.057385f0, 0.046852f0, 0.0f0, 0.010962f0, 0.072226f0, 0.071289f0, 0.061512f0, 0.0f0, 0.0f0, 0.0f0, 0.000369f0, 0.0f0]
const BC_SEI_SEIEL2 = Float32[0.0f0, 0.0f0, 0.0f0, -0.000847f0, -0.000680f0, 0.0f0, 0.0f0, -0.000898f0, -0.000987f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0]
const BC_SEI_SEICCF = Float32[0.0f0, 0.0f0, -0.064699f0, 0.0f0, 0.0f0, 0.0f0, -0.160717f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0, -0.064699f0, 0.0f0]

const BC_SEI_BECADJ = (37f0, 225f0, 1276f0)   # becset.f:185 NI-average slope %, aspect deg, elevation m

# becset.f:879-1048 SELECT CASE (BEC%PrettyName) → (IBEC, IBECX, IBECY); the last entry is CASE DEFAULT (rename).
const BC_SEI_KAM = Dict("PPxh1/01" => (130, 1, 1), "PPxh1/03" => (130, 2, 1), "PPxh1/06" => (310, 3, 1),
    "PPxh1/07" => (310, 4, 1), "PPxh2/03" => (130, 5, 2), "MSdk/01" => (660, 6, 3), "MSdk/03" => (470, 7, 3),
    "MSdk/04" => (250, 8, 3), "MSdm1/04" => (250, 9, 4), "MSxk/05" => (320, 10, 5), "ESSFdc1/03" => (730, 11, 6))
const BC_SEI_KAM_DEFAULT = (660, 6, 3)
const BC_SEI_NEL = Dict("PPdh1/01" => (130, 1, 1), "PPdh2/01" => (130, 2, 2), "MSdk/01" => (660, 3, 3),
    "MSdk/03" => (470, 4, 3), "MSdk/04" => (250, 5, 3), "MSdk/05" => (420, 6, 3), "MSdm1/01" => (620, 7, 4),
    "MSdm1/02" => (320, 8, 4), "MSdm1/03" => (730, 9, 4), "MSdm1/04" => (250, 10, 4), "ESSFdk/01" => (670, 11, 5),
    "ESSFdk/04" => (670, 12, 5), "ESSFdc1/03" => (730, 13, 6), "ESSFwm/01" => (620, 14, 7), "ESSFwm/02" => (670, 15, 7),
    "ESSFwm/03" => (670, 16, 7), "ESSFwm/04" => (620, 17, 7), "ESSFwc1/02" => (640, 18, 8), "ESSFwc4/02" => (670, 19, 9),
    "ESSFwc4/03" => (670, 20, 9))
const BC_SEI_NEL_DEFAULT = (660, 3, 3)
# becset.f:1116-1137 KODTYP (=IBEC) → ITYPE when the series matched exactly.
bc_sei_itype(ibec::Integer) = ibec == 130 ? 1 : ibec == 250 ? 4 : ibec == 310 ? 7 : ibec == 320 ? 8 : ibec == 420 ? 10 :
    ibec == 470 ? 11 : ibec == 620 ? 19 : ibec == 640 ? 20 : ibec == 660 ? 21 : ibec == 670 ? 22 : ibec == 730 ? 27 : 21

# becset.f:752-850 LTHGMOD / MORTMOD (same BECszn + OK per entry): JBECY index order; MORTMOD Lo/Hi breakpoints (cm).
const BC_SEI_SZN = ("ESSFdc1", "ESSFdk", "ESSFwc1", "ESSFwc4", "ESSFwm", "MSdk", "MSdm1", "MSxk", "PPdh1", "PPdh2", "PPxh1", "PPxh2")
const BC_SEI_SZN_OK = (false, true, false, true, true, true, true, false, false, true, false, true)
const _Z15 = zeros(Int, 15)
const BC_SEI_MORT_LO = (_Z15, Int[0,61,59,0,0,0,31,49,39,0,0,0,0,59,0], _Z15, Int[0,0,0,0,0,0,37,71,47,0,0,0,0,0,0],
    Int[70,58,70,0,65,0,31,65,50,0,0,0,0,70,0], Int[0,63,60,0,0,0,31,53,38,0,0,0,0,60,0],
    Int[0,70,57,0,0,0,28,48,42,0,0,0,0,57,0], _Z15, _Z15, Int[0,51,51,0,0,0,51,51,0,62,0,0,0,51,0], _Z15,
    Int[0,0,65,0,0,0,0,0,0,66,0,0,0,65,0])
const BC_SEI_MORT_HI = (_Z15, Int[5,70,126,5,5,5,50,113,57,5,5,5,5,126,5], _Z15, Int[5,5,5,5,5,5,50,140,86,5,5,5,5,5,5],
    Int[90,73,90,5,125,5,50,125,85,5,5,5,5,90,5], Int[5,94,67,5,5,5,51,74,54,5,5,5,5,67,5],
    Int[5,89,102,5,5,5,51,66,73,5,5,5,5,102,5], _Z15, _Z15, Int[5,65,65,5,5,5,65,65,5,63,5,5,5,65,5], _Z15,
    Int[5,5,95,5,5,5,5,5,5,80,5,5,5,95,5])

"""
    bc_v2_bec!(s) -> Calibration

Resolve BECSET's V2 SEI state once per stand into `s.calib` (bc_bec_done): LLTDGOK, V2SEICOR = EXP(DGCON2) (dgf.f:2051-2058),
JBECY and ITYPE. Only meaningful for an LV2ATV stand.
"""
function bc_v2_bec!(s::StandState)
    c = s.calib
    c.bc_bec_done && return c
    c.bc_bec_done = true
    zone, sz, _, pretty = bc_becset(s)
    full = uppercase(filter(!isspace, String(s.plot.eco_unit)))
    rgn = findfirst(r -> occursin(r, full), BC_HAB_RGN)          # habtyp.f:87-94: first of CAR, KAM, NEL
    nsp = nspecies(BritishColumbia())
    fill!(c.bc_lltdgok, false); fill!(c.bc_v2seicor, 1f0); c.bc_jbecy = 0; c.bc_itype = 4
    rgn === nothing && return c                                  # IREGN=0: no SEI (LLTDGOK as initialised)
    kam = BC_HAB_RGN[rgn] in ("KAM", "CAR")
    tab, def = kam ? (BC_SEI_KAM, BC_SEI_KAM_DEFAULT) : (BC_SEI_NEL, BC_SEI_NEL_DEFAULT)
    hit = get(tab, pretty, nothing)
    ibec, ibecx, ibecy = hit === nothing ? def : hit
    fullname = hit === nothing ? "MSdk" : zone * sz                 # CASE DEFAULT renames BEC%FullName (becset.f:1043-1047)
    hit === nothing || (c.bc_itype = bc_sei_itype(ibec))            # LBECNEW keeps ITYPE (becset.f:1101-1137)
    for j in eachindex(BC_SEI_SZN)                                  # INDEX(FullName*7, BECszn*7) ⇒ equality
        (BC_SEI_SZN[j] == fullname && BC_SEI_SZN_OK[j]) && (c.bc_jbecy = j; break)
    end
    # DGCON2 = SEICON + SEIELV·ELEV + SEIEL2·ELEV² + (SEISAS·sinA + SEICAS·cosA + SEISLP)·SLOPE (dgf.f:2051-2056)
    p = s.plot
    elev = Float32(p.elevation); asp = Float32(p.aspect); slope = Float32(p.slope)
    @inbounds for i in 1:nsp
        ok = kam ? BC_SEI_LKOK[i][ibecy] : BC_SEI_LNOK[i][ibecy]
        c.bc_lltdgok[i] = ok
        ok || continue
        seicon = BC_SEI_INTRCP[i] + (kam ? BC_SEI_KCOEF[i][ibecx] : BC_SEI_NCOEF[i][ibecx])
        dgcon2 = seicon + BC_SEI_SEIELV[i]*elev + BC_SEI_SEIEL2[i]*elev*elev +
                 (BC_SEI_SEISAS[i]*fsin(asp) + BC_SEI_SEICAS[i]*fcos(asp) + BC_SEI_SEISLP[i])*slope
        c.bc_dgcon2[i] = dgcon2
        c.bc_v2seicor[i] = fexp(dgcon2)
    end
    return c
end

"""SEIMORT (becset.f:1702-1720): the DG multiplier max(1e-4, 1 − ALGSLP(D cm; (0,0),(Lo,0),(Hi,1),(999,1))); 1 when JBECY=0."""
function bc_v2_seimort(c::Calibration, sp::Integer, dbh_in::Float32)
    j = c.bc_jbecy
    (j == 0 || sp < 1 || sp > 15) && return 1f0
    lo = Float32(BC_SEI_MORT_LO[j][sp]); hi = Float32(BC_SEI_MORT_HI[j][sp])
    x = dbh_in * 2.54f0                                            # INtoCM (METRIC.F77)
    # ALGSLP(XX, XMORT=(0,Lo,Hi,999), YMORT=(0,0,1,1), 4) — algslp.f, inlined (no knot vectors on the per-tree path)
    y = if x < 0f0
        0f0
    elseif x >= 999f0
        1f0
    elseif x < lo                        # I=1: Y(1)+((Y(2)-Y(1))/(X(2)-X(1)))·(XX-X(1)) = 0
        0f0
    elseif x < hi                        # I=2
        0f0 + ((1f0 - 0f0) / (hi - lo)) * (x - lo)
    else                                 # I=3: Y(3)+0·… = 1
        1f0
    end
    return max(0.0001f0, 1f0 - y)
end
