# CRATET "ESTIMATE MISSING TOTAL TREE AGES" (every western <v>/cratet.f, just before CALL DGDRIV):
#
#       DO I=1,ITRN
#       IF(ABIRTH(I) .LE. 0.)THEN
#         ... D1=DBH(I); H=HT(I); D2=0.0
#         CALL FINDAG(I,ISPC,D1,D2,H,SITAGE,SITHT,AGMAX,HTMAX,HTMAX2,DEBUG)
#         IF(SITAGE .GT. 0.)ABIRTH(I)=SITAGE
#
# The variants below never read ABIRTH in their own growth, so this dub feeds only the ages that FVSSTAND prints, DISPLY's
# inventory ICAGE and Climate-FVS: clgmult.f BIRTHYR=THISYR−ABIRTH (the Leites transfer distance behind TREEMULT) and
# clmorts.f:170 (the DE* dClimMort).
# Without it every inventory tree had BIRTHYR=THISYR ⇒ zero transfer distance ⇒ GrowthMult/dClimMort wrong.
# UT/TT/CR/BM/IE/EM dub in their own setup (their growth reads ABIRTH); KT's findag.f leaves SITAGE=0 and AK's
# cratet only clamps ABIRTH<0 to 0, so neither dubs. Each FINDAG is that variant's own findag.f (the jl ports
# the height-growth models already use), called with D1=DBH, D2=0, H=HT and the SITEAR of the species.
cratet_findag_dub!(s::StandState) = cratet_findag_dub!(s, s.variant)
cratet_findag_dub!(s::StandState, ::AbstractVariant) = s

@inline _sheppard_age(h::Float32) = fpow(h * 2.54f0 * 12.0f0 / 26.9825f0, 1.0f0 / 1.1752f0)   # aspen FINDAG

function _findag_dub_each!(f, s::StandState)
    t, p = s.trees, s.plot
    @inbounds for i in 1:t.n
        t.birth_age[i] > 0f0 && continue
        sp = Int(t.species[i])
        sitage = Float32(f(sp, t.dbh[i], t.height[i], p.sp_site_index[sp]))
        sitage > 0f0 && (t.birth_age[i] = sitage)
    end
    return s
end

# ci/findag.f: AS (13) Sheppard; MC (15) = ut/findag.f CASE(20) (AGMAX1=50, HTMAX1=20, the same Alexander-form
# iteration) — one implementation, `_ut_findag_so`; every other species SITAGE=0 (no dub).
function _ci_findag(sp::Int, h::Float32, sindx::Float32)::Float32
    sp == 13 && return _sheppard_age(h)
    sp == 15 || return 0f0
    return _ut_findag_so(20, h, sindx)[1]
end

# sn/cratet.f:567-583 FINDAG (sn/findag.f): HTCALC mode 0 — the age on the species' Chapman-Richards curve at SITEAR
# (yellow-poplar's non-montane coefficients unless PCOM starts 'M'); when HTMAX − H ≤ 1 (HTCALC returns AGET=0) FINDAG
# retries at HM1 = HTMAX − 1.1. Read by DISPLY's inventory ICAGE (event-monitor AGECMP) and Climate-FVS BIRTHYR.
function cratet_findag_dub!(s::StandState, ::Southern)
    sd = s.coef.species; p = s.plot
    bc = (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5])
    montane = !isempty(p.eco_unit) && p.eco_unit[1] == 'M'
    _findag_dub_each!(s) do sp, d, h, si
        hmax = htcalc_htmax(bc, sp, si, montane)
        hh = hmax - h <= 1f0 ? hmax - 1.1f0 : h
        htcalc_age(bc, sp, si, hh, montane)
    end
end

# {cs,ls,ne}/findag.f: the same with the NC-128 curve of ls/htcalc.f, each variant with its own species map (IVAR 2, 1, 3).
_nc128_findag(age, htmax, sp, h, si) = (hm = htmax(sp, si); Float32(age(sp, si, hm - h <= 1f0 ? hm - 1.1f0 : h)))
cratet_findag_dub!(s::StandState, ::CentralStates) = _findag_dub_each!((sp, d, h, si) -> _nc128_findag(cs_htcalc_age, cs_htcalc_htmax, sp, h, si), s)
cratet_findag_dub!(s::StandState, ::LakeStates) = _findag_dub_each!((sp, d, h, si) -> _nc128_findag(ls_htcalc_age, ls_htcalc_htmax, sp, h, si), s)
cratet_findag_dub!(s::StandState, ::Northeast) = _findag_dub_each!((sp, d, h, si) -> _nc128_findag(ne_htcalc_age, ne_htcalc_htmax, sp, h, si), s)

# canada/on/cratet.f FINDAG (canada/on/findag.f → HTCALC MODE0=0, HTMAX−1.1 retry) with SITEAR(ISPC): ON's volont.f
# Mowraski net-merch cull reads the dubbed ABIRTH (volume.jl on_mowraski), aged +FINT per cycle after UPDATE.
cratet_findag_dub!(s::StandState, ::Ontario) =
    _findag_dub_each!((sp, d, h, si) -> on_tree_age(sp, h, si), s)
cratet_findag_dub!(s::StandState, ::CentralIdaho) =
    _findag_dub_each!((sp, d, h, si) -> _ci_findag(sp, h, si), s)
cratet_findag_dub!(s::StandState, ::Klamath) =
    _findag_dub_each!((sp, d, h, si) -> nc_findag(h, sp, si)[1], s)
cratet_findag_dub!(s::StandState, ::PacificNorthwest) =
    _findag_dub_each!((sp, d, h, si) -> pn_findag(sp, d, 0f0, h, si)[1], s)
cratet_findag_dub!(s::StandState, ::WestCascades) =
    _findag_dub_each!((sp, d, h, si) -> wc_findag(sp, d, 0f0, h, si)[1], s)
cratet_findag_dub!(s::StandState, ::Olympic) =
    _findag_dub_each!((sp, d, h, si) -> op_findag(sp, d, 0f0, h, si)[1], s)
cratet_findag_dub!(s::StandState, ::EastCascades) =
    _findag_dub_each!((sp, d, h, si) -> ec_findag(sp, d, 0f0, h, si)[1], s)
function cratet_findag_dub!(s::StandState, ::SouthCentralOregon)
    ifor = Int(s.plot.forest_idx)
    _findag_dub_each!((sp, d, h, si) -> so_findag(sp, ifor, h, si)[1], s)
end
function cratet_findag_dub!(s::StandState, ::CentralCalifornia)
    ifor = Int(s.plot.forest_idx)
    _findag_dub_each!((sp, d, h, si) -> ca_findag(sp, h, si, ifor)[1], s)
end
cratet_findag_dub!(s::StandState, ::OregonCoast) =
    (ifor = Int(s.plot.forest_idx);                   # ca/findag.f: the curves and the greatest age of region 5 for IFOR ≤ 5
     _findag_dub_each!((sp, d, h, si) -> ifor <= 5 ? ca_findag(sp, h, si, ifor)[1] : oc_findag(sp, si, h)[1], s))
# ws/findag.f GB (21) reads BAU(ICLS)/BA; WS never calls BADIST, so the GGCOM BAU stays 0 ⇒ BAUTBA=0.
function cratet_findag_dub!(s::StandState, ::WestSierra)
    ifor = Int(s.plot.forest_idx)
    _findag_dub_each!((sp, d, h, si) -> ws_findag(sp, h, si, ifor, d, 0f0)[1], s)
end
# bc/cratet.f dubs only SELECT CASE(ISPC) 11,12,13,15, through the IE findag.f (Sheppard for every species).
cratet_findag_dub!(s::StandState, ::BritishColumbia) =
    _findag_dub_each!((sp, d, h, si) -> (sp == 11 || sp == 12 || sp == 13 || sp == 15) ? _sheppard_age(h) : 0f0, s)

# ESCPRS (estb/escprs.f:73-90, strp/escprs.f same) and COMCUP (comcup.f:174-189) "ESTIMATE MISSING TOTAL TREE AGES":
# after a compression EVERY record with ABIRTH≤0, of any species, gets the variant's own FINDAG SITAGE. That is the
# CRATET dub without cratet's species gate, so it is cratet_findag_dub! wherever that dub is ungated. IE and BC run
# ie/findag.f (Sheppard for every species; their cratet gates it to 18,20,21 / 11,12,13,15), so here they dub every
# species — e.g. an ESTAB record still at ABIRTH=0 when an in-ESTAB ESCPRS runs, before estab.f:1504 adds GENTIM.
# MEASURED FVSie_up ie5d (CLIMATE, PLANT PP, AUTOES AF): AF records ABIRTH 11.88/12.44/12.13/11.72 at the 2022 CLGMULT,
# jl 10.0 ⇒ FVS_Climate 2022 AF GrowthMult 1.01629 live vs 1.01495. UT/TT/CR/BM/EM run their own FINDAG (below); KT's and
# AK's FINDAG leave SITAGE=0, so they never dub.
findag_dub_missing!(s::StandState) = findag_dub_missing!(s, s.variant)
findag_dub_missing!(s::StandState, v::AbstractVariant) = cratet_findag_dub!(s, v)
findag_dub_missing!(s::StandState, ::Union{InlandEmpire,BritishColumbia}) =
    _findag_dub_each!((sp, d, h, si) -> _sheppard_age(h), s)
# EM: em/findag.f calls POTHTG, which itself sets ABIRTH=EFAGE when ≤0 (em/pothtg.f:73-161) — SITAGE stays 0.
findag_dub_missing!(s::StandState, ::EasternMontana) = em_findag_abirth!(s; mark_known = false)
# BM: bm/findag.f — the CRATET dub already has the ABIRTH≤0 condition. Reachable for WJ/WB/LM (6/11/12): SITAGE=0 until the
# tree reaches HTMAX (80/85 ft), then AGMAX+(H−HTMAX)/0.1 (bm/findag.f:95-99).
findag_dub_missing!(s::StandState, ::BlueMountains) = _bm_dub_ages!(s)
findag_dub_missing!(s::StandState, ::Utah) = _ut_dub_ages!(s; compress = true)
findag_dub_missing!(s::StandState, ::Teton) = _tt_dub_ages!(s; compress = true)
findag_dub_missing!(s::StandState, ::CentralRockies) = _cr_dub_ages!(s; compress = true)
