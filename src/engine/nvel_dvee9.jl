# =============================================================================
# nvel_dvee9.jl — the region-9 equation numbers 'xxxDVEEsss' (VOLEQNUM in CS/LS/NE, and SN on a region-9 forest) that are not
# R9VOL's own 900-906. VOLEQDEF checks only 'DVEE' and the species digits, so VOLINIT gets any prefix and its first character
# picks the routine:
#   9xx  R9VOL (r9vol_dvee; 911 = the pulpwood cubic for every product); 925 Hahn's NC-250 equations
#   1xx-6xx, Axx  DVEST's regional estimators (nvel_dve)      8xx  R8VOL (nvel_r8vol, r8vol.jl)
#   Bxx  BLMVOL      Cxx  Honer      I00  Johnson             anything else: no branch, no volume
# =============================================================================

"(R9VOL table 900-999, species), (0, species) for the Clark number, or a negative code unique to any other number."
function _r9_veq(eq::String)
    num(r) = something(tryparse(Int, SubString(eq, r)), 0)
    SubString(eq, 4, 7) == "DVEE" || return (0, num(8:10))
    eq[1] == '9' && return (max(num(1:3), 900), num(8:10))
    return (-(1000 + foldl((a, i) -> 256a + Int(codeunit(eq, i)), 1:3; init = 0)), num(8:10))
end

const R9Dvee = NTuple{7,Float32}         # VOL(1), (2), (4), (7), (10), HT1PRD, HT2PRD

"""
    r9_dvee_call(veq, eq, iforst, d, h, prod01, mtopp, mtops; bfpflg, spflg, live, bark, fclass, log_bf, log_ft3) -> R9Dvee

NATCRS's VOLINIT call for the DVEE number `eq` (`veq` = `_r9_veq(eq)`, or R9_EQN's own table and species with `eq` blank).
"""
function r9_dvee_call(veq::Tuple{Int,Int}, eq::String, iforst::Int, d::Float32, h::Float32, prod01::Bool, mtopp::Float32,
                      mtops::Float32; bfpflg::Bool, spflg::Bool, live::Bool, bark::Float32, fclass::Int,
                      log_bf = nothing, log_ft3 = nothing)::R9Dvee
    tab, volspp = veq
    h < 1f0 && return ntuple(_ -> 0f0, 7)                               # volinit.f:785-797: below 1 ft only the Jenkins biomass
    tab == 925 && return r9_hahn_nc250(volspp, d, h, prod01, mtopp, mtops)
    tab > 0 && return r9vol_dvee(volspp, tab, iforst, d, h, prod01, mtopp; bfpflg = bfpflg, spflg = spflg)
    d < 1f0 && return ntuple(_ -> 0f0, 7)
    c1 = eq[1]
    if c1 in '1':'6' || c1 == 'A'
        v = nvel_dve(eq, d, h; board = prod01, live = live, mtopp = mtopp, bark = bark,
                     fclass = fclass)
        return (v.v1, v.v2, v.v4, v.v7, v.v10, 0f0, 0f0)
    elseif c1 == '8'
        return nvel_r8vol(eq, volspp, iforst, d, h, prod01)
    elseif c1 == 'B'
        ht = Ref(0f0); intl = Ref(0f0)
        v1, v2, v4 = blm_vol(eq, mtopp, h, d, fclass; bfpflg = bfpflg, cupflg = true, ht_out = ht, intl = intl,
                             log_bf = log_bf, log_ft3 = log_ft3)
        return (v1, v2, v4, 0f0, intl[], ht[], 0f0)
    elseif c1 == 'C' && !(eq[2] == 'U')                                     # 'CU' is an FIA number (volinit.f:178): not known
        return nvel_honer(eq, volspp, d, h, mtopp, mtops)
    elseif startswith(eq, "I00")
        return (0f0, 0f0, nvel_johnson(d, h, fclass), 0f0, 0f0, 0f0, 0f0)
    end
    return ntuple(_ -> 0f0, 7)
end

# ---- HAHN_NC250 (r9vol.f:470) -----------------------------------------------------------------------------------------
# species, HTCOEF 2:7 (total / merch height), VOLCOEF 2:5 (cubic, International board foot)
const _HAHN_NC250 = (
    (12, (14.304f0, 0.19894f0, 1.4195f0, 0.23349f0, 0.76878f0, 0.12399f0), (0.2514f0, 0.002679f0, 4.658f0, 0.01694f0)),
    (68, (8.2079f0, 0.19672f0, 1.3112f0, 0.33978f0, 0.76173f0, 0.11666f0), (0.5905f0, 0.002168f0, 17.167f0, 0.01404f0)),
    (71, (13.62f0, 0.24255f0, 1.2885f0, 0.25831f0, 0.68128f0, 0.10771f0), (1.4109f0, 0.002227f0, 17.592f0, 0.01427f0)),
    (94, (31.957f0, 0.18511f0, 1.702f0, 0f0, 0.68967f0, 0.162f0), (0.3365f0, 0.002599f0, 6.81f0, 0.01611f0)),
    (95, (20.038f0, 0.18981f0, 1.2909f0, 0.17836f0, 0.57343f0, 0.10159f0), (0.2631f0, 0.002706f0, 0f0, 0.01735f0)),
    (105, (16.934f0, 0.12972f0, 1f0, 0.20854f0, 0.77792f0, 0.12902f0), (1.2446f0, 0.002165f0, 19.149f0, 0.01307f0)),
    (125, (36.851f0, 0.08298f0, 1f0, 0.00001f0, 0.63884f0, 0.18231f0), (2.0822f0, 0.002046f0, 24.848f0, 0.01298f0)),
    (129, (16.281f0, 0.08621f0, 1f0, 0.1622f0, 0.86833f0, 0.23316f0), (0f0, 0.002364f0, 0f0, 0.01625f0)),
    (132, (36.851f0, 0.08298f0, 1f0, 0.00001f0, 0.63884f0, 0.18231f0), (2.0822f0, 0.002046f0, 24.848f0, 0.01298f0)),
    (241, (8.2079f0, 0.19672f0, 1.3112f0, 0.33978f0, 0.76173f0, 0.11666f0), (1.0406f0, 0.002408f0, 12.532f0, 0.0156f0)),
    (261, (5.3117f0, 0.10357f0, 1f0, 0.68454f0, 0.7141f0, 0f0), (0f0, 0.001856f0, 0f0, 0.01054f0)),
    (299, (16.934f0, 0.12972f0, 1f0, 0.20854f0, 0.77792f0, 0.12902f0), (0.5905f0, 0.002168f0, 17.167f0, 0.01404f0)),
    (313, (6.86f0, 0.27725f0, 1.4287f0, 0.40115f0, 0.85299f0, 0.12403f0), (1.7283f0, 0.002189f0, 63.992f0, 0.01215f0)),
    (314, (5.3416f0, 0.23044f0, 1.1529f0, 0.54194f0, 0.8344f0, 0.06372f0), (1.3746f0, 0.002206f0, 36.859f0, 0.01534f0)),
    (316, (6.86f0, 0.27725f0, 1.4287f0, 0.40115f0, 0.85299f0, 0.12403f0), (1.7283f0, 0.002189f0, 63.992f0, 0.01215f0)),
    (317, (6.86f0, 0.27725f0, 1.4287f0, 0.40115f0, 0.85299f0, 0.12403f0), (1.7283f0, 0.002189f0, 63.992f0, 0.01215f0)),
    (318, (5.3416f0, 0.23044f0, 1.1529f0, 0.54194f0, 0.8344f0, 0.06372f0), (1.3746f0, 0.002206f0, 36.859f0, 0.01534f0)),
    (371, (7.1852f0, 0.28384f0, 1.4417f0, 0.38884f0, 0.82157f0, 0.11411f0), (0f0, 0.00248f0, 14.575f0, 0.01766f0)),
    (373, (7.2773f0, 0.22721f0, 1f0, 0.41179f0, 0.76498f0, 0.11046f0), (0f0, 0.002485f0, 34.832f0, 0.01458f0)),
    (375, (7.2773f0, 0.22721f0, 1f0, 0.41179f0, 0.76498f0, 0.11046f0), (2.3037f0, 0.00181f0, 37.619f0, 0.01404f0)),
    (400, (6.1034f0, 0.17368f0, 1f0, 0.44725f0, 1.0237f0, 0.1461f0), (2.4364f0, 0.001881f0, 57.449f0, 0.01122f0)),
    (460, (6.86f0, 0.27725f0, 1.4287f0, 0.40115f0, 0.85299f0, 0.12403f0), (0f0, 0.002325f0, 28.875f0, 0.01466f0)),
    (531, (7.1852f0, 0.28384f0, 1.4417f0, 0.38884f0, 0.82157f0, 0.11411f0), (2.2793f0, 0.002395f0, 56.5f0, 0.01465f0)),
    (541, (8.1782f0, 0.27316f0, 1.725f0, 0.38694f0, 0.75822f0, 0.10847f0), (1.528f0, 0.002021f0, 65.124f0, 0.01124f0)),
    (543, (11.291f0, 0.2525f0, 1.5466f0, 0.35711f0, 0.7506f0, 0.06859f0), (2.599f0, 0.001792f0, 70.167f0, 0.01015f0)),
    (544, (8.1782f0, 0.27316f0, 1.725f0, 0.38694f0, 0.75822f0, 0.10847f0), (1.528f0, 0.002021f0, 65.124f0, 0.01124f0)),
    (601, (6.3628f0, 0.27859f0, 1.8677f0, 0.49589f0, 0.76169f0, 0.05841f0), (2.6341f0, 0.001887f0, 67.801f0, 0.01109f0)),
    (602, (6.3628f0, 0.27859f0, 1.8677f0, 0.49589f0, 0.76169f0, 0.05841f0), (2.6341f0, 0.001887f0, 67.801f0, 0.01109f0)),
    (611, (5.3416f0, 0.23044f0, 1.1529f0, 0.54194f0, 0.8344f0, 0.06372f0), (0f0, 0.002485f0, 34.832f0, 0.01458f0)),
    (621, (6.3628f0, 0.27859f0, 1.8677f0, 0.49589f0, 0.76169f0, 0.05841f0), (2.6341f0, 0.001887f0, 67.801f0, 0.01109f0)),
    (694, (5.3416f0, 0.23044f0, 1.1529f0, 0.54194f0, 0.8344f0, 0.06372f0), (0f0, 0.002485f0, 34.832f0, 0.01458f0)),
    (731, (6.3628f0, 0.27859f0, 1.8677f0, 0.49589f0, 0.76169f0, 0.05841f0), (0f0, 0.002485f0, 34.832f0, 0.01458f0)),
    (741, (6.4301f0, 0.23545f0, 1.338f0, 0.4737f0, 0.73385f0, 0.08228f0), (0f0, 0.002335f0, 17.978f0, 0.01578f0)),
    (742, (13.625f0, 0.28668f0, 1.6124f0, 0.30651f0, 1.0292f0, 0.0746f0), (0f0, 0.002485f0, 34.832f0, 0.01458f0)),
    (743, (5.5346f0, 0.22637f0, 1f0, 0.46918f0, 0.72456f0, 0.11782f0), (0.9461f0, 0.002247f0, 31.842f0, 0.01483f0)),
    (746, (6.4301f0, 0.23545f0, 1.338f0, 0.4737f0, 0.73385f0, 0.08228f0), (2.0756f0, 0.001913f0, 29.329f0, 0.0148f0)),
    (762, (5.3416f0, 0.23044f0, 1.1529f0, 0.54194f0, 0.8344f0, 0.06372f0), (2.6341f0, 0.001887f0, 67.801f0, 0.01109f0)),
    (802, (9.2078f0, 0.22208f0, 1f0, 0.31723f0, 0.8256f0, 0.13465f0), (0.7316f0, 0.001951f0, 46.038f0, 0.01173f0)),
    (806, (3.8011f0, 0.39213f0, 2.9053f0, 0.55634f0, 0.84317f0, 0.09593f0), (0.7554f0, 0.002174f0, 34.677f0, 0.0137f0)),
    (812, (3.8011f0, 0.39213f0, 2.9053f0, 0.55634f0, 0.84317f0, 0.09593f0), (0.7554f0, 0.002174f0, 34.677f0, 0.0137f0)),
    (830, (3.8011f0, 0.39213f0, 2.9053f0, 0.55634f0, 0.84317f0, 0.09593f0), (0.7554f0, 0.002174f0, 34.677f0, 0.0137f0)),
    (833, (6.6844f0, 0.19049f0, 1f0, 0.43972f0, 0.82962f0, 0.10806f0), (1.6378f0, 0.002032f0, 41.41f0, 0.01326f0)),
    (834, (3.8011f0, 0.39213f0, 2.9053f0, 0.55634f0, 0.84317f0, 0.09593f0), (0.7554f0, 0.002174f0, 34.677f0, 0.0137f0)),
    (837, (3.8011f0, 0.39213f0, 2.9053f0, 0.55634f0, 0.84317f0, 0.09593f0), (0.7554f0, 0.002174f0, 34.677f0, 0.0137f0)),
    (920, (13.625f0, 0.28668f0, 1.6124f0, 0.30651f0, 1.0292f0, 0.0746f0), (0f0, 0.002485f0, 34.832f0, 0.01458f0)),
    (951, (6.3628f0, 0.27859f0, 1.8677f0, 0.49589f0, 0.76169f0, 0.05841f0), (0.9239f0, 0.002206f0, 36.821f0, 0.01435f0)),
    (970, (8.458f0, 0.27527f0, 1.9602f0, 0.34894f0, 0.89213f0, 0.12594f0), (0f0, 0.002325f0, 28.875f0, 0.01466f0)),
    (998, (6.9572f0, 0.26564f0, 1f0, 0.4866f0, 0.76954f0, 0.01618f0), (1.4824f0, 0.001796f0, 36.341f0, 0.01339f0)),
    (999, (6.9572f0, 0.26564f0, 1f0, 0.4866f0, 0.76954f0, 0.01618f0), (0.867f0, 0.00194f0, 36.341f0, 0.01339f0)),)

"Hahn 1984 (NC-250) for the Lake States, number 925DVEE: volumes linear in D²H at the merch heights scaled by HTTOT."
function r9_hahn_nc250(spn::Int, d::Float32, h::Float32, prod01::Bool, mtopp::Float32, mtops::Float32)::R9Dvee
    k = findfirst(r -> r[1] == spn, _HAHN_NC250)
    (d < 1f0 || k === nothing) && return ntuple(_ -> 0f0, 7)                  # ERRFLAG 3 / 1
    _, b, c = _HAHN_NC250[k]
    mtopp < 0.1f0 && (mtopp = spn < 300 ? 7f0 : 9f0)
    mtops < 0.1f0 && (mtops = 4f0)
    ht(top) = 4.5f0 + b[1] * fpow(1f0 - fexp(-b[2] * d), b[3]) * fpow(60f0, b[4]) * fpow(1.00001f0 - top / d, b[5]) * fpow(90f0, b[6])
    v(c0, c1, x) = c0 + c1 * (d * d) * x
    ratio = h / ht(0f0)
    v1 = v(c[1], c[2], h)
    h2 = d >= 5f0 && 1.00001f0 - mtops / d >= 0f0 ? ht(mtops) * ratio : 0f0
    # A stem thinner than the top has no merch height: r9vol.f:660 raises a negative number to a power and stops
    # (docs/patches/livecrash_nvel_hahn_top.patch).
    h1 = 1.00001f0 - mtopp / d >= 0f0 ? ht(mtopp) * ratio : 0f0
    v4 = 0f0; v7 = 0f0; v2 = 0f0; v10 = 0f0; vp = 0f0
    h2 > 0.1f0 && (vp = v4 = v(c[1], c[2], h2))
    if h1 > 0.1f0 && prod01
        v4 = v(c[1], c[2], h1)
        vp > 0f0 && (v7 = max(vp - v4, 0f0))                                  # volinit.f:553 VOL(7) < 0
        v10 = v(c[3], c[4], h1)
        v2 = v10 * 0.89f0
    end
    return (v1, _dvest_anint(v2), v4, v7, _dvest_anint(v10), h1, h2)
end

# ---- VOLEQ_HONER (honer.f) ---------------------------------------------------------------------------------------------
# HonerTotalCUFT1/2, HonerMerchCUFT1:3, a row for each species of HonerIspecies
const _HONER_SPECIES = (12, 71, 94, 95, 97, 105, 125, 129, 241, 261, 315, 316, 317, 318, 330, 371, 375, 379, 531, 541, 543, 742, 743, 746, 762, 833, 951, 990, 999)
const _HONER = (
    (2.139f0, 301.634f0, 0.9352f0, -0.0395f0, -0.8147f0),
    (2.139f0, 301.634f0, 0.9352f0, -0.0395f0, -0.8147f0),
    (1.44f0, 342.175f0, 0.9611f0, -0.2456f0, -0.6801f0),
    (1.588f0, 333.364f0, 0.9644f0, -0.0995f0, -0.7658f0),
    (1.226f0, 315.832f0, 0.9644f0, -0.0995f0, -0.7658f0),
    (0.897f0, 348.53f0, 0.9635f0, -0.15f0, -0.8081f0),
    (0.71f0, 355.623f0, 0.9672f0, -0.0393f0, -1.0523f0),
    (0.691f0, 363.676f0, 0.9735f0, -0.2346f0, -0.7378f0),
    (4.167f0, 244.906f0, 0.9645f0, -0.1616f0, -0.7945f0),
    (1.112f0, 350.092f0, 0.9645f0, -0.1616f0, -0.7945f0),
    (1.046f0, 383.972f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.046f0, 383.972f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.046f0, 383.972f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.046f0, 383.972f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.046f0, 383.972f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.449f0, 344.754f0, 0.8778f0, -0.2417f0, -0.5247f0),
    (2.222f0, 300.373f0, 0.9087f0, -0.3049f0, -0.5107f0),
    (2.222f0, 300.373f0, 0.9087f0, -0.3049f0, -0.5107f0),
    (0.959f0, 334.829f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (0.033f0, 393.336f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (0.033f0, 393.336f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (-0.312f0, 436.683f0, 0.9354f0, 0.0957f0, -1.1613f0),
    (-0.312f0, 436.683f0, 0.9354f0, 0.0957f0, -1.1613f0),
    (-0.312f0, 436.683f0, 0.9354f0, 0.0957f0, -1.1613f0),
    (0.033f0, 393.336f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.512f0, 336.972f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (0.948f0, 401.456f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.046f0, 383.972f0, 0.9057f0, -0.0708f0, -0.8375f0),
    (1.046f0, 383.972f0, 0.9057f0, -0.0708f0, -0.8375f0),)

# The row of the species. A code that is not in HonerIspecies keeps the row of the SELECT CASE (honer.f:227-318). The SELECT CASE numbers
# groups of species, not the rows of the tables, and FVS uses its number for all codes (315 and 318 have none there, :270):
# docs/patches/nvel_honer_species_row.patch.
function _honer_index(s::Int)
    k = findfirst(==(s), _HONER_SPECIES)
    k === nothing || return k
    return 89 <= s <= 100 ? 2 : 540 <= s <= 545 ? 12 : 740 <= s <= 747 ? 13 : s == 751 ? 16 : 15
end

"Honer 1967, number CxxDVEE."
function nvel_honer(eq::AbstractString, spp::Int, d::Float32, h::Float32, mtopp::Float32, mtops::Float32)::R9Dvee
    i = _honer_index(spp)
    mtopp <= 0f0 && (mtopp = spp < 300 ? 7f0 : 9f0)
    mtops <= 0f0 && (mtops = 4f0)
    h > 0f0 || return ntuple(_ -> 0f0, 7)
    b = _HONER[i]; d2 = d * d
    vt = d2 / (b[1] + b[2] / h)
    x(top) = (r = top / d; (r * r) * (1f0 + 0.5f0 / h))
    merch(x) = vt * (b[3] + b[4] * x + b[5] * (x * x))
    vm = 0f0; v7 = 0f0; vb = 0f0
    if d > mtopp
        x1 = x(mtopp)
        vm = merch(x1)
        mtopp > mtops && (v7 = max(merch(x(mtops)) - vm, 0f0))
        vb = vt * (5.4332f0 + -1.6281f0 * x1 + -4.471f0 * (x1 * x1))
    end
    r2(v) = Float32(round(Int32, v * 100f0, RoundNearestTiesAway)) / 100f0
    return (vt, _dvest_anint(r2(vb)), r2(vm), v7, 0f0, 0f0, 0f0)              # dvest.f:142
end

# ---- VOLEQ_JOHNSON (bia_johnson.f): the merch cubic of number I00DVEE from the form class ---------------------------------
function nvel_johnson(d::Float32, h::Float32, fclass::Int)::Float32
    fc = fclass < 10 ? 0.72f0 : Float32(fclass) / 100f0
    dib = min(d * fc, d)
    butt = d < 6f0 ? (d - 4f0) * 0.5f0 * (-4.68329f0 + 18.7668f0 * fc - 12.18f0 * (fc * fc)) :
                     8.436f0 - 2.608f0 * d + 0.070242f0 * (d * d) + 3.1278f0 * dib - 12.18f0 * (fc * fc)
    (dib < 4f0 || h <= 17f0) && return butt
    a = (h - 17f0) * (dib * dib) * 0.022716f0
    b = (dib - 4f0) / (dib - 1.96f0)
    c = flog(((dib - 1.96f0) * (dib - 1.96f0)) / (dib * dib))
    return butt + a * (b - 1.401656f0 - 1.040816f0 * c + (0.51f0 * (dib - 4f0)) / dib)
end
