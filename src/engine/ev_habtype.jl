# =============================================================================================================
# ev_habtype.jl — the Event Monitor variable HABTYPE = TSTV1(26) = ICL5 (vbase/evtstv.f:310).
#
# ICL5 ("THE ACTUAL INPUT HABITAT CODE", {v}/grinit.f) is written by:
#   • {v}/grinit.f                     the default: 260 IE/EM/CI/BC, 571 KT, 999 every other variant;
#   • STDINFO (vbase/initre.f:894-899, metric/vbase/initre.f:860-865, canada/bc/initre.f:884-892)
#         KODTYP=IFIX(ARRAY(2)); ICL5=KODTYP; CALL HABTYP(KARD(2),ARRAY(2)); IF (ICL5.LE.0) ICL5=KODTYP
#   • the DB StandInit reader (vdbsqlite/dbsstandin.f:575-623, metric/vdbsqlite/dbsstandin.f:651-710): the same
#     sequence with KARD2 = PV_CODE and ARRAY2 = READ(PV_CODE,'(I10)') (0 on a read error); SN with an ECOREGION
#     zeroes KODTYP/ICL5 instead (:584-588) and runs the sequence on the ECOREGION (:607-623); BC with an ECOREGION
#     zeroes them and calls its HABTYP with 0. (metric :704-708);
#   • PROCESS (vbase/initre.f:383-388, metric :368-373): `IF(KODTYP.EQ.0)` HABTYP with a blank code (not BC,
#     canada/bc/initre.f:390-394);
#   • ca/sitset.f:103-108, oc/sitset.f:105-110: a Region-6 forest (IFOR≥6) with ICL5=0 gets 452 (initre.f:469 SITSET);
#   • SETSITE: initre.f:5705-5722 translates field 2 through HABTYP at keyword time (ICL5/ITYPE/KODTYP restored,
#     ARRAY(2)=FLOAT(KODTYP) is stored as the activity's PRM(1)); base/grincr.f:98-105 / canada/bc/grincr.f:95-102
#     then, at the top of the cycle it fires (before EVMON, grincr.f:270), run HABTYP on PRM(1) with a blank code
#     and `IF(KODTYP.GT.0) ICL5=KODTYP`;
#   • HABTYP itself — per variant, see `_ev_habtyp` below.
#
# FVSjl's growth/establishment readers keep their own `s.control.icl5` (an "icl5 > 0 means set" convention);
# the Event Monitor gets this faithful mirror of ICL5 and of the common KODTYP (the PROCESS test and the SETSITE
# rule read it) in `s.control.ev_x.hab_icl5 / hab_kodtyp`. hab_icl5 == typemin(Int32) means "the grinit default".
# =============================================================================================================

const _EV_HAB_UNSET = typemin(Int32)

# {v}/grinit.f ICL5 defaults: ie/grinit.f:190, em/grinit.f:203, ci/grinit.f:191, canada/bc/grinit.f:196 = 260;
# kt/grinit.f:185 = 571; every other variant's grinit.f (ak, bm, ca, cr, cs, ec, ls, nc, ne, oc, op, pn, sn, so, tt,
# ut, wc, ws, canada/on) = 999.
_ev_grinit_icl5(::AbstractVariant) = Int32(999)
_ev_grinit_icl5(::Union{InlandEmpire,EasternMontana,CentralIdaho,BritishColumbia}) = Int32(260)
_ev_grinit_icl5(::Kootenai) = Int32(571)

"""
    ev_icl5(s) -> Float32

TSTV1(26) = ICL5 (evtstv.f:310), the Event Monitor's HABTYPE.
"""
function ev_icl5(s::StandState)::Float32
    v = s.control.ev_x.hab_icl5
    return Float32(v == _EV_HAB_UNSET ? _ev_grinit_icl5(s.variant) : v)
end

_ev_cur_icl5(s::StandState) = (v = s.control.ev_x.hab_icl5; Int(v == _EV_HAB_UNSET ? _ev_grinit_icl5(s.variant) : v))

# IFIX of a REAL ARRAY2 (truncation toward zero), safe for huge values.
_ev_ifix(a::Real) = (x = Float64(Float32(a)); isfinite(x) && abs(x) < 2.0^31 ? trunc(Int, x) : 0)

# The common KODFOR at HABTYP time: 0 until a FORKOD has run — STDINFO field 1 (initre.f:888-891), the DB reader
# (dbsstandin.f:543-556, which always ends with `IF(KODFOR.EQ.0) CALL FORKOD`) or PROCESS (initre.f:383); jl keeps the
# raw code in user_forest_code until a variant forkod! maps it, so map a copy.
_ev_kodfor(s::StandState, forkod!) =
    (s.plot.user_forest_code == 0 && !s.control.ev_x.hab_forkod) ? 0 : _mapped_kodfor(s, forkod!)

"""
    _ev_habtyp(v, s, kard2, cpvref, array2, icl5, kodtyp) -> (icl5, kodtyp)

What the variant's HABTYP(KARD2, ARRAY2) does to the common ICL5 and KODTYP, given their values on entry and
CPVREF (blank = ""). The habitat decoders themselves are the ones the rest of FVSjl uses (hbdecd, the PVREF
crosswalks, r4_habitat_itype, _ws_habtyp_errs, _r56_habtyp_errs, cr_habtyp, kt_/ci_habitat_kodtyp, em_habtyp,
ie_habtyp); only their effect on ICL5/KODTYP is assembled here. ITYPE/ICINDX "unchanged" exits take the grinit
defaults (IE ITYPE 4, EM ITYPE 29, CI ICINDX 21) — the value they hold on a stand's first HABTYP call.
"""
function _ev_habtyp end

# HABTYP's `IF(LSTART)WRITE(JOSTND,…)` line on the main report and the KARD2 / PCOM it hands back, for the calls at keyword time
# (`_ev_habtyp_rpt`); the calls of the projection cycles (LSTART false) write nothing.
_hab_rpt(s) = rpt_on(s) && get(_mrep(s).e, :hab_lstart, false)
function _hab_msg(s, f::String, list...; kard2 = nothing, pcom = nothing)
    _hab_rpt(s) || return
    e = _mrep(s).e
    kard2 === nothing || (e[:hab_kard2] = kard2)
    pcom === nothing || (e[:hab_pcom] = pcom)
    isempty(f) || rpt(s, f, (x isa AbstractString ? rpad(x, 8) : x for x in list)...)      # PCOM, KARD2: CHARACTER*8 and up
    return
end
function _ev_habtyp_rpt(s, kard2, cpvref, array2, icl5, kod)
    rpt_on(s) || return _ev_habtyp(s.variant, s, kard2, cpvref, array2, icl5, kod)
    e = _mrep(s).e
    e[:hab_kard2] = String(kard2); e[:hab_lstart] = true
    r = dbg_habtyp!(() -> _ev_habtyp(s.variant, s, kard2, cpvref, array2, icl5, kod), s, String(kard2), String(cpvref), Float32(array2), Int(kod))
    e[:hab_lstart] = false
    return r
end
const _HAB_PA = "(/,T12,'PLANT ASSOCIATION CODE USED IN THIS',' PROJECTION IS ',A8)"
const _HAB_PC = "(/,T12,'PLANT COMMUNITY CODE USED IN THIS PROJECTION ','IS ',A8)"
const _HAB_HT = "(/,T12,'HABITAT TYPE CODE USED IN THIS PROJECTION IS ',A8)"

# ak/habtyp.f:38-45 (linked by AK, CS, NE and canada/on): ICL5=999; KODTYP is a LOCAL there, the common one is untouched.
_ev_habtyp(::Union{SoutheastAlaska,CentralStates,Northeast,Ontario}, s, kard2, cpvref, array2, icl5, kod) =
    (_hab_msg(s, "(/,T12,'HABITAT TYPE IS NOT USED IN THIS VARIANT')"; kard2 = "UNKNOWN", pcom = "UNKNOWN"); (999, kod))
# canada/bc/habtyp.f never writes ICL5 or KODTYP.
_ev_habtyp(::BritishColumbia, s, kard2, cpvref, array2, icl5, kod) = (icl5, kod)

# sn/habtyp.f:129-150: HBDECD vs SNECU; a 1..NPA sequence number is the index; else ITYPE=122 (FVS14).
# ICL5 = KODTYP = the SNECU index (:148).
function _ev_habtyp(::Southern, s, kard2, cpvref, array2, icl5, kod)
    k = hbdecd(kard2, array2, SNECU)
    k = k > 0 ? k : 122
    _hab_msg(s, "(/,T12,'ECOLOGICAL UNIT CODE USED IN THIS',' PROJECTION IS ',A8)", SNECU[k]; kard2 = SNECU[k], pcom = SNECU[k])
    return (k, k)
end

# The Region-6 / Lake States HBDECD shape (bm/habtyp.f:90-170, ec/habtyp.f:80-160, pn/habtyp.f:63-138 (= OP),
# wc/habtyp.f:80-158, ls/habtyp.f:58-133): with a reference code PVREF6/PVREF9 crosswalks (PV_CODE, ref) → HABPVR and
# zeroes ARRAY2 (no full match / blank HABPVR ⇒ the ERRGRO branches, ITYPE=default); HBDECD vs PCOML (or the IHB
# sequence number 1..NPA), else ITYPE = the default. ICL5 = KODTYP = ITYPE (label 40).
_ev_r6_table(::BlueMountains) = (BM_PCOML, 79)
_ev_r6_table(::EastCascades) = (EC_PCOML, 114)
_ev_r6_table(::Union{PacificNorthwest,Olympic}) = (PN_PCOML, 40)
_ev_r6_table(::WestCascades) = (WC_PCOML, 52)
_ev_r6_table(::LakeStates) = (LS_LSNPC, 1)
function _ev_r6_pvref(v::AbstractVariant, k::AbstractString, r::AbstractString)::String
    if v isa BlueMountains
        return String(strip(bm_pvref6(k, r)))
    elseif v isa LakeStates
        for (code, ref, hab) in LS_PVREF9
            (code == k && ref == r) && return hab
        end
        return ""
    else
        key, dir = v isa EastCascades ? (:ec, EC_DATADIR) : v isa WestCascades ? (:wc, WC_DATADIR) : (:pn, PN_DATADIR)
        m, _, _ = _r6pv(key, dir)
        return String(something(get(m, (k, r), nothing), ""))
    end
end
function _ev_habtyp(v::Union{BlueMountains,EastCascades,PacificNorthwest,Olympic,WestCascades,LakeStates},
                    s, kard2, cpvref, array2, icl5, kod)
    pcoml, dflt = _ev_r6_table(v)
    if !isempty(cpvref)
        h = _ev_r6_pvref(v, String(strip(kard2)), cpvref)
        k = isempty(h) ? 0 : hbdecd(h, 0, pcoml)
    else
        k = hbdecd(kard2, array2, pcoml)
    end
    k = k > 0 ? k : dflt
    _hab_msg(s, _HAB_PA, pcoml[k]; kard2 = pcoml[k], pcom = pcoml[k])
    return (k, k)
end

# ie/habtyp.f:64-140. I1/I2 bracket KARD2's first word (a 6-character word = a plant-community code). PVREF1 (with a
# reference code) zeroes KODTYP and sets ICL5=0 (:91-93; ie/pvref1.f: a full match puts HABPVR in KARD2 — and, for a
# word that is not 6 characters, its I4 in KODTYP). HBDECD vs PCOML for a 6-character word, or for IFOR 5/12 with
# KODTYP ≤ 40: a hit sets KODTYP = ICL5 = JTYPE(MAPR6(index)) (:117-125). Finally KODTYP = MTYPE(ITYPE), ITYPE from the
# JTYPE bracket when KODTYP is 10..999, else unchanged (:127-139).
function _ev_ie_ifor(s::StandState)
    s.plot.user_forest_code == 0 && return 11                                   # ie/grinit.f:195 IFOR = 11
    return ie_forkod!(deepcopy(s.plot))
end
function _ev_habtyp(::InlandEmpire, s, kard2, cpvref, array2, icl5, kod)
    w = match(r"\S+", kard2); len6 = w !== nothing && length(w.match) == 6        # I2-I1 .EQ. 5
    k = _habtyp_kard2(kard2); a2 = Float32(array2)
    if !isempty(cpvref)
        key = _pvref1_key(k); kod = 0; h = get(_IE_PVREF1, (key, cpvref), nothing); k = ""
        if h !== nothing
            if len6
                k = h; a2 = 0f0
            else
                k = first(h, 4); a2 = something(tryparse(Float32, strip(h)), 0f0)
                kod = something(tryparse(Int, strip(first(h, 4))), 0)
            end
        end
        icl5 = 0
    end
    ifor = _ev_ie_ifor(s)
    if len6 || ((ifor == 5 || ifor == 12) && kod <= 40)
        ihb = hbdecd(k, a2, _IE_HABTYP_PCOML)
        if ihb > 0
            kod = Int(IE_JTYPE[_IE_HABTYP_MAPR6[ihb]]); icl5 = kod
            _hab_msg(s, "(/,T12,'PLANT COMMUNITY CODE ',A8,' CONVERTED TO NORTH IDAHO HABITAT TYPE CODE ',I4,'.')",
                     _IE_HABTYP_PCOML[ihb], kod)
        else
            kod = ihb
        end
    end
    it = (10 <= kod <= 999) ? ie_habtyp(kod) : 4                                 # ie/grinit.f:201 ITYPE = 4
    _hab_msg(s, "(/,T12,'HABITAT TYPE WILL BE MAPPED TO',I4,' FOR THIS PROJECTION.')", IE_MTYPE[it])
    return (icl5, Int(IE_MTYPE[it]))
end

# em/habtyp.f:76-134 never writes ICL5. KODTYP = JTYPE(IEMTYP): the JTYPE bracket of KODTYP (or of PVREF1's HABPVR
# with a reference code), the default IEMTYP=ITYPE (29, em/grinit.f:214) on an unrecognized code.
function _ev_habtyp(::EasternMontana, s, kard2, cpvref, array2, icl5, kod)
    k = isempty(cpvref) ? kod : em_pvref1_kodtyp(kard2, something(tryparse(Int, cpvref), 0))
    iemtyp, _ = em_habtyp(k)
    found = isempty(cpvref) ? Int(k) : Int(get(_EM_PVREF1, (_pvref1_key(_habtyp_kard2(kard2)), String(cpvref)), 0))   # 0: LPVXXX
    _hab_msg(s, _em_jtype_ok(found) ? "(/,T12,'HABITAT TYPE MAPPED TO',I4,' FOR THIS PROJECTION.')" :
             "(/,T12,'HABITAT TYPE CODE USED IN THIS PROJECTION IS',I4)", EM_JTYPE[iemtyp])
    return (icl5, Int(EM_JTYPE[iemtyp]))
end

# ci/habtyp.f:44-83: a reference code sets ICL5=0 (:55) and crosswalks through PVREF4; KODTYP = ICITYP(ICINDX), ICINDX
# from the ICITYP bracket (unchanged — 21, ci/grinit.f:202 — on FVS14 or LPVXXX).
function _ev_habtyp(::CentralIdaho, s, kard2, cpvref, array2, icl5, kod)
    k, _, lpvxxx = ci_habitat_kodtyp(kard2, cpvref, kod)
    isempty(cpvref) || (icl5 = 0)
    icindx = lpvxxx ? 21 : first(ci_habtyp(k))
    _hab_msg(s, "(/,T12,'HABITAT TYPE MAPPED TO',I4,' FOR THIS PROJECTION.')", CI_ICITYP[icindx])
    return (icl5, Int(CI_ICITYP[icindx]))
end

# kt/habtyp.f:56-130: a reference code sets ICL5=0 (:71); KKTYPE from the KOTHAB bracket (97 on FVS14/LPVXXX), then
# KODTYP = MTYPE(ITYPE) via the IE JTYPE/KTYPE tables.
function _ev_habtyp(::Kootenai, s, kard2, cpvref, array2, icl5, kod)
    k, _ = kt_habitat_kodtyp(kard2, cpvref, kod)
    isempty(cpvref) || (icl5 = 0)
    kk, it = kt_habtyp(k)
    _hab_msg(s, "(/,T12,'KOOTENAI HABITAT TYPE IS',I4,' FOR THIS PROJECTION.')", KT_KOTHAB[kk])
    _hab_msg(s, "(T12,'INLAND EMPIRE HABITAT TYPE IS',I4,' FOR THIS ','PROJECTION.')", KT_MTYPE[it])
    return (icl5, Int(KT_MTYPE[it]))
end

# ut/habtyp.f:150-240 (linked by TT and UT) and ws/habtyp.f:157-247: KODTYP = ITYPE = the R4HABT/R5HABT index (CRDECD
# on a ≥2-character code, else the IHB ≤ NR sequence number); ICL5 = KODTYP when non-zero, else ICL5 = 0.
function _ev_habtyp(::Union{Teton,Utah}, s, kard2, cpvref, array2, icl5, kod)
    k, _ = r4_habitat_itype(kard2, cpvref, array2)
    k == 0 ? _hab_msg(s, ""; kard2 = "UNKNOWN") : _hab_msg(s, _HAB_HT, R4_HABT_TEXT[k]; kard2 = R4_HABT_TEXT[k])
    return (k, k)
end
function _ev_habtyp(::WestSierra, s, kard2, cpvref, array2, icl5, kod)
    k, _, _ = _ws_habtyp_errs(kard2, cpvref, _ev_ifix(array2))
    k == 0 ? _hab_msg(s, ""; kard2 = "UNKNOWN") : (h = _r5habt(WS_DATADIR)[k]; _hab_msg(s, _HAB_HT, h; kard2 = h))
    return (k, k)
end

# ca/habtyp.f (linked by CA and OC), nc/habtyp.f, so/habtyp.f: label 300 — ICL5 = KODTYP when non-zero; else ICL5 = 0
# (no forest / Region 5) or the Region-6 default ICL5 = KODTYP = 452 (CA/OC/NC) / 455 (SO). The Region split reads the
# common KODFOR at call time (0 before any FORKOD ⇒ neither region).
function _ev_habtyp(v::Union{CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon}, s, kard2, cpvref, array2, icl5, kod)
    if v isa Klamath
        kf = _ev_kodfor(s, nc_forkod!)
        ir5 = kf > 0 && (kf < 600 || kf == 705 || kf == 800); ir6 = !ir5 && kf > 0 && (kf == 611 || kf == 712)
        r = _r56_habtyp_errs(kard2, cpvref, kod, kf, ir5, ir6, NC_DATADIR, NC_PCOML, (452, 46))
    elseif v isa SouthCentralOregon
        kf = _ev_kodfor(s, so_forkod!)
        ir5 = kf in (505, 506, 509, 511, 701, 514); ir6 = kf in (601, 602, 620, 799)
        r = _r56_habtyp_errs(kard2, cpvref, kod, kf, ir5, ir6, SO_DATADIR, SO_PCOML, (455, 49))
    else
        kf = _ev_kodfor(s, ca_forkod!)
        ir5 = 0 < kf < 600; ir6 = kf >= 600
        r = _r56_habtyp_errs(kard2, cpvref, kod, kf, ir5, ir6, CA_DATADIR, CA_PCOML, (452, 46))
    end
    if _hab_rpt(s)                                         # label 300: FORMAT 311 (Region 5), 312 (Region 6), or a default PCOM
        dir, pc = v isa Klamath ? (NC_DATADIR, NC_PCOML) : v isa SouthCentralOregon ? (SO_DATADIR, SO_PCOML) : (CA_DATADIR, CA_PCOML)
        r[1] == 0 ? _hab_msg(s, _HAB_PC, "UNKNOWN"; kard2 = "UNKNOWN", pcom = "UNKNOWN") :
            ir5 ? _hab_msg(s, _HAB_HT, _r5habt(dir)[r[2]]; pcom = _r5habt(dir)[r[2]]) : ir6 ? _hab_msg(s, _HAB_PC, pc[r[2]]; pcom = pc[r[2]]) : nothing
    end
    return (r[1], r[1])
end

# cr/habtyp.f:371-387: ICL5 = KODTYP when non-zero, else 0.
function _ev_habtyp(::CentralRockies, s, kard2, cpvref, array2, icl5, kod)
    kf = _ev_kodfor(s, _cr_forkod!)
    k, it, _ = cr_habtyp(kard2, cpvref, kod, kf)
    if _hab_rpt(s)
        k == 0 ? _hab_msg(s, ""; kard2 = "UNKNOWN") :
            200 <= kf < 300 ? _hab_msg(s, ""; kard2 = _cr_habt("r2habt.csv")[it]) :
            kf >= 300 ? _hab_msg(s, ""; kard2 = _cr_habt("r3habt.csv")[it]) : nothing
    end
    return (k, k)
end

_ev_habtyp(::AbstractVariant, s, kard2, cpvref, array2, icl5, kod) = (icl5, kod)

function _ev_hab_store!(s::StandState, icl5::Integer, kod::Integer)
    x = s.control.ev_x
    x.hab_icl5 = Int32(clamp(icl5, typemin(Int32) + 1, typemax(Int32))); x.hab_kodtyp = Int32(clamp(kod, typemin(Int32), typemax(Int32)))
    return nothing
end

"""
    ev_hab_input!(s, kard2, array2, cpvref)

The STDINFO / DB StandInit sequence (initre.f:895-898, dbsstandin.f:590-593): KODTYP=IFIX(ARRAY2); ICL5=KODTYP;
CALL HABTYP(KARD2,ARRAY2); IF (ICL5.LE.0) ICL5=KODTYP.
"""
function ev_hab_input!(s::StandState, kard2::AbstractString, array2::Real, cpvref::AbstractString)
    kod = _ev_ifix(array2)
    icl5, kod = _ev_habtyp_rpt(s, String(kard2), String(strip(cpvref)), Float32(array2), kod, kod)
    icl5 <= 0 && (icl5 = kod)
    _ev_hab_store!(s, icl5, kod)
    s.control.ev_x.setsite_hab = Int32(0)                                        # this HABTYP rewrites IEMTYP / KKTYPE / ICINDX
    return nothing
end

"dbsstandin.f:584-588 (SN with an ECOREGION) / metric dbsstandin.f:704-708 (BC with an ECOREGION): KODTYP = ICL5 = 0."
ev_hab_zero!(s::StandState) = _ev_hab_store!(s, 0, 0)

"""
    ev_hab_process!(s)

PROCESS: initre.f:384-388 `IF(KODTYP.EQ.0)` HABTYP(blank, 0.) (canada/bc/initre.f:390-394 skips it for BC), then
ca/sitset.f:103-108 / oc/sitset.f:105-110 (initre.f:469 SITSET): IFOR ≥ 6 with ICL5 = 0 ⇒ ICL5 = KODTYP = 452.
"""
function ev_hab_process!(s::StandState)
    x = s.control.ev_x
    x.hab_forkod = true                                                          # initre.f:383 IF(KODFOR.EQ.0) CALL FORKOD
    if x.hab_kodtyp == 0 && !(s.variant isa BritishColumbia)
        icl5, kod = _ev_habtyp_rpt(s, "", String(strip(s.plot.pv_ref)), 0f0, _ev_cur_icl5(s), 0)   # CPVREF may stand from the database: ICL5 = 0
        _ev_hab_store!(s, icl5, kod)
        s.variant isa CentralIdaho || (x.setsite_hab = Int32(0))                 # em:122 / kt:113 set the index; ci:80 leaves ICINDX
    end
    if (s.variant isa CentralCalifornia || s.variant isa OregonCoast) && _ev_cur_icl5(s) == 0
        q = deepcopy(s.plot); ca_forkod!(q)
        q.forest_idx >= 6 && _ev_hab_store!(s, 452, 452)
    end
    return nothing
end

"""
    ev_setsite_prm1(s, field, array2) -> Float32

SETSITE keyword time (initre.f:5705-5722): KODTYP=IFIX(ARRAY(2)); ICL5=KODTYP; CPVREF blank; HABTYP; the activity's
PRM(1) = ARRAY(2) = FLOAT(KODTYP); ICL5/ITYPE/KODTYP/CPVREF/PCOM are then restored (so nothing else changes here).
"""
function ev_setsite_prm1(s::StandState, field::AbstractString, array2::Real)::Float32
    kod = _ev_ifix(array2)
    _, kod = _ev_habtyp(s.variant, s, String(field), "", Float32(array2), kod, kod)
    return Float32(kod)
end

# … and what that HABTYP writes on the report (LSTART is still true): KARD(2) comes back changed, PCOM is restored.
function _setsite_habtyp_rpt(s::StandState, field::AbstractString, array2::Real)::Float32
    rpt_on(s) || return ev_setsite_prm1(s, field, array2)
    e = _mrep(s).e; old = Dict(k => e[k] for k in (:hab_kard2, :hab_pcom) if haskey(e, k)); kod = _ev_ifix(array2)
    e[:hab_setsite] = true                                                 # initre.f:5878 CPVREF = ' '
    _, kod = _ev_habtyp_rpt(s, String(field), "", Float32(array2), kod, kod); delete!(e, :hab_setsite)
    for k in (:hab_kard2, :hab_pcom); haskey(old, k) ? (e[k] = old[k]) : delete!(e, k); end
    e[:setsite_kodtyp] = kod
    return Float32(kod)
end

"""
    ev_hab_setsite!(s, prm1)

base/grincr.f:98-105 (canada/bc/grincr.f:95-102): `IF(PRM(1).GT.0.)` KODTYP=IFIX(PRM(1)); HABTYP(blank, PRM(1));
`IF(KODTYP.GT.0) ICL5=KODTYP` (else whatever HABTYP left in ICL5).
"""
function ev_hab_setsite!(s::StandState, prm1::Float32)
    prm1 > 0f0 || return nothing
    kod = _ev_ifix(prm1)
    icl0 = _ev_cur_icl5(s); kod0 = kod
    icl5, kod = dbg_any(s) ? dbg_habtyp!(() -> _ev_habtyp(s.variant, s, "", "", prm1, icl0, kod0), s, "", "", prm1, kod0) :
                _ev_habtyp(s.variant, s, "", "", prm1, icl0, kod0)
    kod > 0 && (icl5 = kod)
    _ev_hab_store!(s, icl5, kod)
    return nothing
end

"""
    setsite_habitat!(s, prm1)

grincr.f:98-107 for the growth model: PRM(1) > 0 ⇒ HABTYP(blank, PRM(1)) resolves ITYPE / PCOM / ICL5 for the new habitat code
(PRM(1) is already the KODTYP that HABTYP left at keyword time, initre.f:5714-5716). Written where each variant's site setup keeps
them; the site index, SDIDEF and BAMAX defaults SITSET derived from the old habitat stay (SITSET is not called again). NE, CS, AK, ON
(ak/habtyp.f) and BC (a blank BEC string) resolve nothing.
"""
function setsite_habitat!(s::StandState, prm1::Float32)
    prm1 > 0f0 || return nothing
    ev_hab_setsite!(s, prm1)                               # the Event Monitor's HABTYPE and the common KODTYP
    snag_latch_hard!(s, Int(current_cycle_year(s)))
    s.plot.spctrn_itype = 0
    s.plot.rd_itype3 = false                               # HABTYP rewrites an ITYPE the WRD carryover had overwritten
    _setsite_habitat!(s, s.variant, _ev_ifix(prm1))
    # grincr.f:105-107 sets every IPHAB(I) = ITYPE — the plots with their own habitat too. ITYPE is the 1-30 growth habitat index
    # where ESPLT2 had put the 1-16 habitat group that estab.f:491 indexes the 16-row estb tables with. ITYPE 17
    # reads row 17 (`_ihtser_coef`, inlandempire/establishment.jl); ITYPE 18-30 crash FVS (docs/FVS_SOURCE_BUGS.md) and take the
    # group of the new habitat code here.
    itype = s.variant isa CentralIdaho ? ci_itype(s.plot, false) : Int(s.plot.habitat_input)
    fill!(esplt2!(s).estab.eshap.iphab, 1 <= itype <= 17 ? Int32(itype) : estab_habitat_group(esplt2_icl5(s)))
    return nothing
end
_setsite_habitat!(s::StandState, ::AbstractVariant, k::Int) = nothing
function _setsite_habitat!(s::StandState, ::Southern, k::Int)                    # PCOM = SNECU(KODTYP) (sn/habtyp.f)
    1 <= k <= length(SNECU) && (s.plot.eco_unit = rpad(SNECU[k], 10))
    return nothing
end
function _setsite_habitat!(s::StandState, ::InlandEmpire, k::Int)
    it = ie_habtyp(k); 1 <= it <= 30 || return nothing
    s.plot.habitat_input = Int32(it); s.plot.habitat_code = Int32(IE_MTYPE[it])   # ITYPE; ICL5 = KODTYP = MTYPE(ITYPE)
    return nothing
end
function _setsite_habitat!(s::StandState, ::Kootenai, k::Int)
    kk, it = kt_habtyp(k)
    s.plot.habitat_code = Int32(kk); s.plot.habitat_input = Int32(it); s.control.icl5 = Int32(KT_MTYPE[it])
    return nothing
end
function _setsite_habitat!(s::StandState, ::EasternMontana, k::Int)
    iem, it = em_habtyp(k)
    s.plot.habitat_code = Int32(iem); s.plot.habitat_input = Int32(it); s.control.icl5 = Int32(EM_JTYPE[iem])
    return nothing
end
function _setsite_habitat!(s::StandState, ::CentralIdaho, k::Int)                # ICINDX; ICL5 = KODTYP = ICITYP(ICINDX)
    ic = first(ci_habtyp(k)); 1 <= ic <= 130 || return nothing
    s.plot.habitat_input = Int32(ic); s.plot.habitat_code = Int32(CI_ICITYP[ic]); s.plot.ci_itype = Int32(0)
    return nothing
end
_setsite_habitat!(s::StandState, ::BlueMountains, k::Int) = (s.plot.habitat_code = Int32(bm_itype(k)); nothing)
function _setsite_habitat!(s::StandState, v::Union{EastCascades,WestCascades,PacificNorthwest,Olympic}, k::Int)
    pcoml, dflt = _ev_r6_table(v); it = 1 <= k <= length(pcoml) ? k : dflt
    s.plot.habitat_code = Int32(it); s.plot.habitat_input = Int32(it)
    return nothing
end
_setsite_habitat!(s::StandState, ::LakeStates, k::Int) = _ls_set_itype!(s, 1 <= k <= length(LS_LSNPC) ? k : 1)
function _setsite_habitat!(s::StandState, ::Union{Teton,Utah}, k::Int)
    it = 1 <= k <= length(TT_R4HABT_CODE) ? k : 0
    s.plot.habitat_input = Int32(it); s.plot.habitat_code = it > 0 ? Int32(TT_R4HABT_CODE[it]) : Int32(0)
    return nothing
end
_setsite_habitat!(s::StandState, ::CentralRockies, k::Int) =
    (h = cr_habtyp("", "", k, _ev_kodfor(s, _cr_forkod!));
     s.plot.habitat_code = Int32(h[1]); s.plot.habitat_input = Int32(h[2]); s.control.icl5 = Int32(h[1]); nothing)
_setsite_habitat!(s::StandState, ::WestSierra, k::Int) =
    (s.plot.habitat_input = Int32(_ws_habtyp_errs("", "", k)[2]); nothing)
# CA/OC/NC/SO: ITYPE is the R5HABT or PCOML index; `habitat_code` carries it on the Region-6 forests only (as at site setup)
_setsite_habitat!(s::StandState, ::Union{CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon}, k::Int) =
    _r56_habtyp_pass2!(s, k)

# initre.f:5707-5721 at keyword time: HABTYP (with its ERRGRO branches) on the SETSITE habitat field; ICL5, ITYPE, KODTYP, CPVREF
# and PCOM are put back afterwards.
function _setsite_habtyp_errors!(s::StandState, field::AbstractString, array2::Real)
    if s.variant isa Union{CentralRockies,Teton,Utah,WestSierra,CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon}
        # An earlier HABTYP that left KODTYP 0 set PCOMX='2NDPASS ' (cr/habtyp.f:384, ut:234, ws:241, ca:327): no second FVS14.
        x = s.control.ev_x
        (x.habtyp_2ndpass || (s.control.habtyp_done && x.hab_kodtyp == 0)) && return nothing
        x.habtyp_2ndpass = ev_setsite_prm1(s, field, array2) == 0f0
    end
    p = s.plot; keep = (p.habitat_code, p.habitat_input, p.eco_unit, s.control.icl5)
    r56 = s.variant isa Union{CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon}
    habtyp_errors!(s, r56 ? field : strip(field), "", _ev_ifix(array2))
    p.habitat_code, p.habitat_input, p.eco_unit, s.control.icl5 = keep
    return nothing
end

# INITRE puts ICL5, ITYPE, KODTYP, CPVREF and PCOM back after that HABTYP (initre.f:5708-5721), but not the variant commons it also
# wrote: IEMTYP (EMCOM), KKTYPE (KOTCOM), ICINDX (CICOM). So a SETSITE card with a habitat replaces them for the whole projection,
# whatever its date: EM's SDIDEF, DGCON and fuel models, KT's DGCON and RHCON, CI's BAMAX, SDIDEF, DGCON and fuels
# (docs/FVS_SOURCE_BUGS.md). `site_setup!` takes the index kept here over the one it maps from the stand's own habitat code.
_setsite_card_index!(s::StandState, ::AbstractVariant, k::Int) = nothing
function _setsite_card_index!(s::StandState, ::EasternMontana, k::Int)
    # em/habtyp.f:122 IEMTYP=ITYPE for a code the table does not know (ITYPE = the stand's, em/grinit.f 29 by default)
    known = k >= EM_JTYPE[1] && k < EM_JTYPE[118]
    hc = Int(s.plot.habitat_code)
    s.control.ev_x.setsite_hab = Int32(known ? em_habtyp(k)[1] : hc > 0 ? em_habtyp(hc)[2] : 29)
    return nothing
end
_setsite_card_index!(s::StandState, ::Kootenai, k::Int) = (s.control.ev_x.setsite_hab = Int32(kt_habtyp(k)[1]); nothing)
_setsite_card_index!(s::StandState, ::CentralIdaho, k::Int) =
    (10 <= k <= 999 && (s.control.ev_x.setsite_hab = Int32(clamp(ci_habtyp(k)[1], 1, 130))); nothing)   # ci/habtyp.f:80
