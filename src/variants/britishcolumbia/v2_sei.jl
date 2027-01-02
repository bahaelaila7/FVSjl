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
    Bool[false, true, true, true, false, false],
    Bool[false, false, false, false, false, false])   # [sp][IBECY] KAM/CAR; OC = FD (docs/patches/becset_other_conifer.patch: becset.f:731 names LKFD again)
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
    _bc_region_site(s) -> (region index or nothing, IBEC, IBECX, IBECY, found)

BECSET's look-up of the stand's site unit (becset.f:879-1048). IBEC is the representative habitat code; BECSET makes it the KODTYP of the stand.
"""
function _bc_region_site(s::StandState)
    full = uppercase(filter(!isspace, String(s.plot.eco_unit)))
    rgn = findfirst(r -> occursin(r, full), BC_HAB_RGN)          # habtyp.f:87-94: first of CAR, KAM, NEL
    rgn === nothing && return (rgn, 0, 0, 0, false)              # IREGN=0
    tab, def = BC_HAB_RGN[rgn] == "NEL" ? (BC_SEI_NEL, BC_SEI_NEL_DEFAULT) : (BC_SEI_KAM, BC_SEI_KAM_DEFAULT)
    hit = get(tab, bc_becset(s)[4], nothing)
    return (rgn, (hit === nothing ? def : hit)..., hit !== nothing)
end

"""
    bc_v2_bec!(s) -> Calibration

Resolve BECSET's V2 SEI state once per stand into `s.calib` (bc_bec_done): LLTDGOK, V2SEICOR = EXP(DGCON2) (dgf.f:2051-2058),
JBECY and ITYPE. Only meaningful for an LV2ATV stand.
"""
function bc_v2_bec!(s::StandState)
    c = s.calib
    c.bc_bec_done && return c
    c.bc_bec_done = true
    zone, sz, _, _ = bc_becset(s)
    rgn, ibec, ibecx, ibecy, found = _bc_region_site(s)
    nsp = nspecies(BritishColumbia())
    fill!(c.bc_lltdgok, false); fill!(c.bc_v2seicor, 1f0); c.bc_jbecy = 0; c.bc_itype = 4
    rgn === nothing && return c                                  # IREGN=0: no SEI (LLTDGOK as initialised)
    kam = BC_HAB_RGN[rgn] in ("KAM", "CAR")
    fullname = found ? zone * sz : "MSdk"                           # CASE DEFAULT renames BEC%FullName (becset.f:1043-1047)
    found && (c.bc_itype = bc_sei_itype(ibec))            # LBECNEW keeps ITYPE (becset.f:1101-1137)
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

# becset.f:767-818 LTHGMOD Lo/Hi (m): the height-growth breakpoints. SEILTHG, their only reader, is called nowhere: report only.
const BC_SEI_LTHG_LO = (_Z15, Int[0,31,31,0,0,0,25,28,26,0,25,25,25,31,25], _Z15, Int[0,0,0,0,0,0,23,37,29,0,23,23,23,0,23], Int[31,31,32,0,35,0,24,35,30,0,24,24,24,32,24], Int[0,36,27,0,0,0,25,31,31,0,25,25,25,27,25], Int[0,36,31,0,0,0,23,31,28,0,23,23,23,31,23], _Z15, _Z15, Int[0,24,24,0,0,0,24,36,0,25,33,33,33,24,33], _Z15, Int[0,0,28,0,0,0,0,0,0,25,33,33,33,28,33])
const BC_SEI_LTHG_HI = (_Z15, Int[5,35,35,5,5,5,32,37,32,5,32,32,32,35,32], _Z15, Int[5,5,5,5,5,5,30,49,36,5,30,30,30,5,30], Int[35,35,36,5,41,5,27,47,41,5,27,27,27,36,27], Int[5,41,33,5,5,5,30,35,35,5,30,30,30,33,30], Int[5,45,37,5,5,5,29,35,33,5,29,29,29,37,29], _Z15, _Z15, Int[5,24,24,5,5,5,24,46,5,31,42,42,42,24,42], _Z15, Int[5,5,34,5,5,5,5,5,5,31,42,42,42,34,42])
# becset.f:1296-1437: the metric height-diameter coefficients of a (species, zone, subzone); the first match counts.
# `bc_ht_coefs` starts over from the block data before any height is dubbed, so BECSET's table shows in the report only.
const BC_SEI_HT = (
    ((2,), ("ESSF", "MS"), ("dk",), 3.9536f0, -21.4361f0),
    ((3, 14), ("ESSF",), ("dk", "mk"), 3.9432f0, -25.9091f0),
    ((3, 14), ("ESSF",), ("mw",), 3.9274f0, -20.1322f0),
    ((3, 14), ("ESSF",), ("wk",), 4.1218f0, -29.6135f0),
    ((3, 14), ("ESSF",), ("dw",), 3.7859f0, -22.0166f0),
    ((3, 14), ("PP",), ("dh", "xh"), 3.5967f0, -22.0246f0),
    ((3, 14), ("MS",), ("dk",), 3.8840f0, -25.0499f0),
    ((5,), ("ESSF",), ("mm",), 3.2884f0, -12.9475f0),
    ((5,), ("ESSF",), ("wv", "ww", "wc"), 4.0577f0, -28.1854f0),
    ((6,), ("ESSF", "MS"), ("wc",), 4.0095f0, -32.5478f0),
    ((6,), ("ESSF", "MS"), ("dk", "wk"), 3.8792f0, -28.1120f0),
    ((7,), ("ESSF", "MS"), ("dk", "dc", "dm"), 3.6574f0, -14.5566f0),
    ((7,), ("ESSF", "MS"), ("wk",), 3.7443f0, -18.5685f0),
    ((7,), ("ESSF", "MS"), ("xv", "mv"), 3.2342f0, -11.6208f0),
    ((8,), ("ESSF",), ("dk", "mw", "wc", "mv"), 3.9041f0, -22.0422f0),
    ((8,), ("ESSF",), ("dc",), 4.0093f0, -26.5437f0),
    ((8,), ("ESSF",), ("wk", "mc"), 3.6971f0, -22.9202f0),
    ((8,), ("MS",), ("dk",), 4.0555f0, -25.5775f0),
    ((8,), ("MS",), ("dm",), 4.1206f0, -29.9800f0),
    ((9, 4), ("ESSF", "MS"), ("dk", "wc", "mc", "mk", "mv"), 3.7405f0, -21.4266f0),
    ((9, 4), ("ESSF", "MS"), ("mw", "dc"), 4.1376f0, -32.5929f0),
    ((9, 4), ("ESSF", "MS"), ("wk",), 3.6544f0, -22.5426f0),
    ((10,), ("PP",), ("dh",), 3.8878f0, -34.7046f0),
    ((10,), ("PP",), ("xh",), 3.6298f0, -31.3677f0),
)

"""
    bc_v2_report!(s)

What BECSET does and writes for an LV2ATV stand (becset.f:855-1617) when SITSET first calls it: error 3 when the site series has no
entry of its own (the stand goes on as MSdk/01), and the "BC VERSION 2 CALIBRATION" block of the main report.
"""
function bc_v2_report!(s::StandState)
    zone, sz, _, pretty = bc_becset(s)
    bc_lv2atv(zone) || return
    full = uppercase(filter(!isspace, String(s.plot.eco_unit)))
    rgn = BC_HAB_RGN[findfirst(r -> occursin(r, full), BC_HAB_RGN)]          # an LV2ATV zone was parsed: it has a region
    kam = rgn in ("KAM", "CAR")
    tab, def = kam ? (BC_SEI_KAM, BC_SEI_KAM_DEFAULT) : (BC_SEI_NEL, BC_SEI_NEL_DEFAULT)
    hit = get(tab, pretty, nothing)
    ibec, ibecx, ibecy = hit === nothing ? def : hit
    rpt(s, "(/1X,T12,80('='))")
    rpt(s, "(/T12,'BC VERSION 2 CALIBRATION OF LARGE-TREE ','DIAMETER-GROWTH, LARGE TREE HEIGHT-DIAMETER,'," *
           "/T12,'SMALL TREE HEIGHT-GROWTH, MAXIMUM BASAL AREA, ','HEIGHT GROWTH MODIFICATION'," *
           "/T12,'AND MORTALITY MODIFICATION MODELS')")
    if hit === nothing
        errgro!(s, 3)
        rpt(s, "(/T12,'THE BEC VARIANT ', A,' HAS NO EXACT LARGE-','TREE RECALIBRATION MAPPING IN',/T12, 'THE ', A," *
               "' REGION; SWITCHING TO BEC VARIANT ', A, ' USING DEFAULT ','HABITAT TYPE= ', I3)", pretty, rgn, "MSdk/01", ibec)
        rpt_on(s) && (_mrep(s).e[:becname] = "MSdk/01")
    else
        rpt(s, "(/T13,'THE BEC VARIANT ', A, ' MAPS TO HABITAT ','TYPE ', I3, ' IN THE ', A, ' REGION.')", pretty, ibec, rgn)
    end
    rpt_on(s) || return
    n = 15; jsp = [rpad(s.species.alpha[i], 3)[1:3] for i in 1:n]
    list(no) = join((filter(!isspace, jsp[i]) for i in 1:n if no(i)), ",")
    ok(i) = kam ? BC_SEI_LKOK[i][ibecy] : BC_SEI_LNOK[i][ibecy]
    l = list(!ok)
    isempty(l) || rpt(s, "(/T12,'LARGE-TREE DIAMETER-GROWTH ','RE-PARAMETERIZATION IS NOT AVAILABLE FOR'/T12," *
                         "'THE FOLLOWING SPECIES:',2(/1X),T12,A)", l)
    if any(ok, 1:n)
        rpt(s, "(/1X,T12,'THE FOLLOWING LARGE-TREE FACTOR COEFFICIENT ADJUSTMENTS WILL BE APPLIED:',2(/1X),T13,'SPP',T17,'INTERCEPT'," *
               "T27,'   BEC/SS',/1X,T13,3('-'),T17,9('-'),T27,9('-'))")
        for i in filter(ok, 1:n)
            rpt(s, "(T13,A3,T17,F9.6,T27,F9.6)", jsp[i], BC_SEI_INTRCP[i], kam ? BC_SEI_KCOEF[i][ibecx] : BC_SEI_NCOEF[i][ibecx])
        end
        rpt(s, "(/1X,T12,'THE FOLLOWING LARGE-TREE CONTINUOUS COEFFICIENT ADJUSTMENTS WILL BE APPLIED:',2(/1X),T13,'SPP'," *
               "T17,'    SLOPE',T27,'  SIN ASP',T37,'  COS ASP',T47,'     ELEV',T57,'  ELEV**2',T67,'      CCF'/1X," *
               "T13,3('-'),T17,9('-'),T27,9('-'),T37,9('-'),T47,9('-'),T57,9('-'),T67,9('-'))")
        for i in filter(ok, 1:n)
            rpt(s, "(T13,A3,T17,F9.6,T27,F9.6,T37,F9.6,T47,F9.6,T57,F9.6,T67,F9.6)", jsp[i], BC_SEI_SEISLP[i], BC_SEI_SEISAS[i],
                BC_SEI_SEICAS[i], BC_SEI_SEIELV[i], BC_SEI_SEIEL2[i], BC_SEI_SEICCF[i])
        end
    end
    rpt(s, "(/T12,'THE FOLLOWING DIAMETER-HEIGHT MODEL COEFFICIENTS WILL BE USED FOR DUBBING',/T12," *
           "'MISSING HEIGHTS. MARKED COEFFICIENTS FIT A CM/M MODEL; OTHERS AN IN/FT MODEL:',2(/1X),T13,'SPP'," *
           "T17,'       C0',T27,'       C1',T37,'NEW'/1X,T13,3('-'),T17,9('-'),T27,9('-'),T37,3('-'))")
    for i in 1:n
        k = findfirst(r -> i in r[1] && any(z -> occursin(z, zone), r[2]) && any(z -> occursin(z, sz), r[3]), BC_SEI_HT)
        a, b = k === nothing ? (BC_BLK_HT1[i], BC_BLK_HT2[i]) : BC_SEI_HT[k][4:5]
        rpt(s, "(T13,A3,T17,F9.4,T27,F9.4,T39,A1)", jsp[i], a, b, k === nothing ? " " : "*")
    end
    fullname = hit === nothing ? "MSdk" : zone * sz
    j = findfirst(k -> BC_SEI_SZN[k] == fullname && BC_SEI_SZN_OK[k], eachindex(BC_SEI_SZN))
    for (lo, hi, nm, sp, h1, h2, lead, rule) in (
            (BC_SEI_LTHG_LO, BC_SEI_LTHG_HI, "LARGE TREE HEIGHT GROWTH ", "HEIGHT GROWTH", "  LOW (M)", " HIGH (M)", "/1X,T12", "/1X,T13"),
            (BC_SEI_MORT_LO, BC_SEI_MORT_HI, "MORTALITY ", "MORTALITY", " LOW (CM)", "HIGH (CM)", "/T12", "/T13"))
        if j === nothing                                                      # both blocks name the height growth here
            rpt(s, "(/T12,'LARGE-TREE HEIGHT-GROWTH ','ADJUSTMENT IS NOT CURRENTLY AVAILABLE FOR'/T12,'THIS BEC/SUBZONE.')")
            continue
        end
        no(i) = lo[j][i] == 0 && hi[j][i] == 5
        l = list(no)
        isempty(l) || rpt(s, "(/T12,'" * nm * "','ADJUSTMENT IS NOT AVAILABLE FOR'/T12,'THE FOLLOWING SPECIES:',2(/1X),T13,A)", l)
        all(no, 1:n) && continue
        rpt(s, "(" * lead * ",'THE FOLLOWING BREAKPOINTS WILL BE USED FOR ADJUSTING " * sp * "',2(/1X),T13,'SPP',T17,'" * h1 *
               "',T27,'" * h2 * "'," * rule * ",3('-'),T17,9('-'),T27,9('-'))")
        for i in filter(!no, 1:n); rpt(s, "(T13,A3,T17,I9,T27,I9)", jsp[i], lo[j][i], hi[j][i]); end
    end
    rpt(s, "(/T12,80('='))")
    return
end
