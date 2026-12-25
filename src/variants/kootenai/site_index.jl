# =============================================================================
# site_index.jl (kootenai) — KT habitat-type mapping (habtyp.f) + SDImax defaults (sitset.f).
#
# Uses the validated tables in habitat_tables.jl. Two outputs feed later chunks:
#   KKTYPE (1..175, "Kootenai habitat type") -> chunk-3 DG (MAPHAB(KKTYPE,ISPC)->DGHAB). Stored in
#     plot.habitat_code (no shared engine code reads it; only KT DG will).
#   ITYPE (1..30, "Inland Empire habitat type") -> sitset BAMAX/SDIDEF. Stored in plot.habitat_input.
# VALIDATED end-to-end vs live FVSkt (stand 753200841290487, input PV_CODE=531):
#   KKTYPE(KOTHAB=531) -> ITYPE=14 -> IE rep 530 -> BAMAXA[14]=440 -> SDIDEF=949.
# =============================================================================

# kt/habtyp.f: input habitat code KODTYP -> (KKTYPE, ITYPE). Returns (kktype, itype).
# KKTYPE: first K in 1..175 with KODTYP < KOTHAB[K], minus 1 (0 -> 97 sentinel). Then the represented
# Kootenai code KOTHAB[KKTYPE] is mapped to the IE ITYPE via the JTYPE(95)/KTYPE(95) search.
function kt_habtyp(kodtyp_in::Integer)
    kk = findfirst(k -> kodtyp_in < KT_KOTHAB[k], 1:175)
    kktype = kk === nothing ? 97 : kk - 1
    kktype == 0 && (kktype = 97)
    # KODTYP now the represented Kootenai code (sentinel 97 has no KOTHAB entry -> keep input)
    kod = (1 <= kktype <= 175) ? Int(KT_KOTHAB[kktype]) : Int(kodtyp_in)
    jj = findfirst(k -> kod < KT_JTYPE[k], 1:95)
    jk = jj === nothing ? 96 : jj
    itype = Int(KT_KTYPE[jk - 1])
    return kktype, itype
end

# kt/pvref1.f (PVCODE, PVREF) → HABPVR, first full match wins (pvref1_data.jl, generated from the DATA statements).
const _KT_PVREF1 = let d = Dict{Tuple{String,String},Int}()
    for ln in eachline(IOBuffer(_KT_PVREF1_RAW))
        f = split(ln); (length(f) == 3 && !startswith(ln, "#")) || continue
        haskey(d, (f[1], f[2])) || (d[(f[1], f[2])] = f[3] == "-" ? 0 : parse(Int, f[3]))
    end
    d
end
const _KT_PVSETS = let rows = [split(l) for l in eachline(IOBuffer(_KT_PVREF1_RAW)) if !startswith(l, "#")]
    (Set(String(r[1]) for r in rows if length(r) == 3), Set(String(r[2]) for r in rows if length(r) == 3))
end

"""
    kt_habitat_kodtyp(pv, cpvref, kodtyp) -> (kodtyp, errs)

kt/habtyp.f:58-95 before the KOTHAB search: KARD2 ADJUSTL'd, a ≤2-char all-digit code given a leading '0'; with a PV
reference code PVREF1 (code cut at its last '.') sets KODTYP = HABPVR on the first full (PVCODE, PVREF) match, else 0,
and the LPVCOD/LPVREF flags of any row; then FVS34 (both flags, KODTYP outside 10..999) / FVS33+FVS32 / FVS32 /
FVS33 set LPVXXX (KKTYPE 97). Unresolved (KODTYP outside 10..999) and not LPVXXX ⇒ FVS14 (KKTYPE 97). Without a
reference code KODTYP is the caller's IFIX(ARRAY2). Returns the KODTYP the KOTHAB search sees (out of range ⇒ the
search's 97 default, as kt_habtyp) and the ERRGRO numbers in call order.
"""
function kt_habitat_kodtyp(pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    k = String(strip(pv)); (length(k) == 2 && all(isdigit, k)) && (k = "0" * k)
    kodtyp = Int(kodtyp); errs = Int[]; lpvxxx = false
    if !isempty(cpvref)
        i = findlast('.', k); key = i === nothing ? k : k[1:i-1]
        kodtyp = get(_KT_PVREF1, (key, cpvref), 0)
        full = haskey(_KT_PVREF1, (key, cpvref))
        lc = full || key in _KT_PVSETS[1]; lr = full || cpvref in _KT_PVSETS[2]
        if lc && lr && (kodtyp < 10 || kodtyp > 999)
            push!(errs, 34); lpvxxx = true
        elseif !lc && !lr
            push!(errs, 33, 32); lpvxxx = true
        elseif !lr && lc
            push!(errs, 32); lpvxxx = true
        elseif !lc && lr
            push!(errs, 33); lpvxxx = true
        end
    end
    (kodtyp < 10 || kodtyp > 999) && !lpvxxx && push!(errs, 14)
    lpvxxx && (kodtyp = 0)                       # KKTYPE = 97 (kt_habtyp(0) ⇒ 97)
    return kodtyp, errs
end

# kt/forkod.f JFOR/KFOR tables: national-forest code list + geographic-location class.
const KT_JFOR = Int[103, 104, 105, 106, 621, 110, 113, 114, 116, 117, 118, 613]
const KT_KFOR = Int[1, 1, 3, 2, 1, 1, 1, 1, 1, 3, 2, 1]

# kt/forkod.f:95-112: map a padded KODFOR to the JFOR subscript IFOR (1..11; 613→Kaniksu remaps to 7) and the
# geographic-location class IGL=KFOR(IFOR). IFOR indexes the mortality IPDG(ITYPE,IFOR); IGL the regent sp11 RHGL.
# Not-found ⇒ defaults (ifor 8, igl 1) — matches "forest code not found" leaving the common-block defaults.
function _kt_ifor_igl(kodfor_padded::Int)
    ifordi = kodfor_padded ÷ 100000
    idx = findfirst(==(ifordi), KT_JFOR)
    idx === nothing && return (8, 2)     # not found / KODFOR≤0: forkod.f:108 never runs ⇒ grinit.f:190/193 IFOR=8, IGL=2
    ifor = idx == 12 ? 7 : idx           # Kaniksu 613 → 113 (forkod.f:100-102)
    return (ifor, KT_KFOR[ifor])
end

# kt/forkod.f: translate the user forest LOCATION code (KODFOR) into KT's location subscript KOTFOR
# (1..10, default 8 "to avoid blowups in REGENT & DGF" per forkod.f:125). KOTFOR feeds the DG/REGENT
# MAPLOC(KOTFOR,ISPC) location-class lookup; stored in p.forest_idx (kt_dgcons! reads it there). Also resolves
# IFOR (JFOR subscript, for mortality IPDG) + IGL=KFOR(IFOR) (regent sp11) — IGL stored in p.geo_location.
# kt/forkod.f:78-93: pad a shorter forest location code with trailing zeros to RFFDDCCC.
function _kt_forkod_pad(kodfor::Int)
    if 100 <= kodfor <= 9999999
        if     kodfor <= 999;    kodfor *= 100000
        elseif kodfor <= 9999;   kodfor *= 10000
        elseif kodfor <= 99999;  kodfor *= 1000
        elseif kodfor <= 999999; kodfor *= 100
        else;                    kodfor *= 10
        end
    end
    return kodfor
end
# reservation pseudo-code crosswalk (forkod.f:56-71) then the RFFDDCCC padding (forkod.f:78-93)
function _kt_kodfor_padded(kodfor::Int)
    kodfor == 8109 && (kodfor = 11300000)   # Kootenai off-res trust -> Kaniksu 113
    kodfor == 8133 && (kodfor = 11000000)   # Flathead reservation   -> Flathead 110
    kodfor == 8137 && (kodfor = 11800000)   # Coeur d'Alene res.     -> St. Joe  118
    return _kt_forkod_pad(kodfor)
end
# IFOR after kt/forkod.f (grinit.f:190 IFOR=8 when the code is ≤0 or not a JFOR forest)
kt_ifor(kodfor::Int) = kodfor > 0 ? first(_kt_ifor_igl(_kt_kodfor_padded(kodfor))) : 8
function kt_forkod!(p)
    kodfor = _kt_kodfor_padded(Int(p.user_forest_code))
    # KOTFOR translation (forkod.f:125-166) — sequential IFs, later matches override earlier
    kotfor = 8
    inter = kodfor - 10000000
    inter < 0 && (inter = 0)
    ifore = inter ÷ 100000
    idist = inter ÷ 1000
    icomp = inter - idist * 1000
    (ifore == 10 || ifore == 0) && (kotfor = 8)
    ifore == 14 && (kotfor = 7)
    idist == 1402 && (kotfor = 2)
    idist == 1403 && (kotfor = 3)
    idist == 406  && (kotfor = 7)
    (idist == 1404 || idist == 407) && (kotfor = 4)
    idist == 1401 && (kotfor = (16 <= icomp <= 27) ? 1 : 2)
    idist == 1405 && (kotfor = ((1 <= icomp <= 4) || (8 <= icomp <= 19) || icomp == 27) ? 5 : 10)
    idist == 1406 && (kotfor = (1 <= icomp <= 4) ? 6 : 9)
    p.forest_idx = Int32(kotfor)
    ifor, igl = _kt_ifor_igl(kodfor)      # JFOR subscript + geographic-location class
    p.geo_location = Int32(igl)
    return p
end

"kt/forkod.f IFOR (JFOR subscript, 1..11) for the mortality IPDG(ITYPE,IFOR) — recomputed from KODFOR (pads first)."
function kt_ifor(p)
    kodfor = Int(p.user_forest_code)
    kodfor == 8109 && (kodfor = 11300000); kodfor == 8133 && (kodfor = 11000000); kodfor == 8137 && (kodfor = 11800000)
    if 100 <= kodfor <= 9999999
        if     kodfor <= 999;    kodfor *= 100000
        elseif kodfor <= 9999;   kodfor *= 10000
        elseif kodfor <= 99999;  kodfor *= 1000
        elseif kodfor <= 999999; kodfor *= 100
        else;                    kodfor *= 10
        end
    end
    return _kt_ifor_igl(kodfor)[1]
end

function kt_site_index_setup!(s::StandState)
    p = s.plot
    kt_forkod!(p)                          # KOTFOR (forest_idx) for the DG/REGENT MAPLOC lookup
    kodtyp_in = Int(p.habitat_code)
    if kodtyp_in > 0 || p.habitat_input <= 0
        # kt/habtyp.f runs for EVERY stand: a blank/0 habitat (grinit KODTYP=0) is "not recognized" (KODTYP<10) ⇒
        # KKTYPE=97 (Kootenai 571 → IE 570). jl skipped it at 0, leaving KKTYPE 0 ⇒ every MAPHAB(KKTYPE,·) lookup
        # (REGENT RHCON, DG) fell to row 1 and ITYPE stayed 0 (REGCAL fixture: sp1 RHCON 1.2117 vs live 1.4341).
        kktype, itype = kt_habtyp(kodtyp_in)
        s.control.ev_x.setsite_hab > 0 && (kktype = Int(s.control.ev_x.setsite_hab))    # `_setsite_card_index!`
        p.habitat_code  = Int32(kktype)   # KKTYPE for chunk-3 DG (MAPHAB)
        p.habitat_input = Int32(itype)    # ITYPE for sitset BAMAX/SDIDEF
        # ICL5 = "the actual input habitat code" (grinit.f:182-185, default 571), the ESTAB habitat bracket input
        # (esplt2.f:46 IHTYPE=ICL5). dbsstandin.f:590-593 / initre.f:869-871 set ICL5=KODTYP (the numeric input
        # code) before HABTYP; kt/habtyp.f:71 zeroes it when a PV reference code is present, and the caller then
        # takes the translated KODTYP (habtyp.f end: MTYPE(ITYPE)). No habitat input ⇒ ICL5 stays 571.
        if kodtyp_in > 0
            s.control.icl5 = isempty(strip(p.pv_ref)) ? Int32(kodtyp_in) : KT_MTYPE[itype]
        end
    else
        itype = Int(p.habitat_input)      # already an ITYPE
    end
    # sitset.f: BAMAX defaults to BAMAXA[ITYPE]; SDIDEF = BAMAX/(0.5454154*(PMSDIU/100)).
    bamax = s.control.ba_max
    if bamax <= 0f0 && 1 <= itype <= 30
        bamax = KT_BAMAXA[itype]
    end
    pmsdiu = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0
    @inbounds for i in 1:nspecies(s.variant)
        if p.sp_sdi_def[i] <= 0f0 && bamax > 0f0
            p.sp_sdi_def[i] = bamax / (0.5454154f0 * pmsdiu)
        end
    end
    return s
end

site_setup!(s::StandState, ::Kootenai) = kt_site_index_setup!(s)
