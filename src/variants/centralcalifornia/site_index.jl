# =============================================================================
# site_index.jl (centralcalifornia) — CA site index + Zeide SDImax + forest code. Chunk 2.
# (ca/forkod.f, ca/habtyp.f, ca/ecocls.f, ca/sitset.f)
#
# CA's Region-6 site fan is the R6ADJ LINEAR ratio (Hann-Scrivani DF SI): HGUESS = SITEAR(ISISP)/R6ADJ(ISISP),
# then SITEAR(I)=HGUESS·R6ADJ(I) — simpler than EC's ec_htcalc curve (no sichg/htcalc needed). ECOCLS gives the
# per-plant-association site species / SI / SDImax; SDIDEF fans via BAMAX or the site-species default.
# cat01: forest 610 → IFOR 6; habitat 452 undecodable → default ecoclass CWC221 → DF(7)/SI 92/SDImx 815.
# =============================================================================

const CA_FORMAX = 850.0f0                       # ca/sitset.f DATA FORMAX/850./
# ca/sitset.f R6ADJ — per-species Hann-Scrivani DF-SI adjustment (the R6 site-fan multiplier).
const CA_R6ADJ = Float32[
    0.90, 0.70, 0.80, 1.00, 1.00, 1.00, 1.00, 0.95, 0.90, 0.90,
    0.90, 0.90, 0.90, 0.90, 0.94, 1.00, 0.94, 0.94, 0.90, 0.90,
    0.76, 0.76, 1.00, 0.40, 0.76, 0.28, 0.42, 0.34, 0.28, 0.40,
    0.56, 0.76, 0.28, 0.76, 0.56, 0.76, 0.76, 0.76, 0.40, 0.70,
    0.40, 0.76, 0.76, 0.40, 0.76, 0.25, 0.25, 0.25, 0.56, 1.00]

# ca/sitset.f R5ADJ / R5SDI — the Region-5 (IFOR<6) site-fan multiplier and per-species default SDImax.
const CA_R5ADJ = Float32[
    0.90, 0.76, 0.90, 1.00, 1.00, 1.00, 1.00, 0.90, 0.90, 0.90,
    0.90, 0.90, 0.90, 0.90, 1.00, 1.00, 0.90, 1.00, 0.90, 0.90,
    0.76, 0.76, 1.00, 0.76, 0.90, 0.57, 0.57, 0.57, 0.57, 0.57,
    0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57,
    0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 1.00]
const CA_R5SDI = Float32[
     592, 576, 762, 800,1000,1000, 570, 682, 687, 621,
     679, 679, 365, 409, 365, 561, 272, 365, 365, 214,
     272, 412,1052, 576, 365, 667, 667, 214, 214, 440,
     406, 440, 667, 629, 440, 441, 515, 785, 406, 441,
     283, 785, 499, 562, 452, 447, 576, 406, 452,1052]

# ca/forkod.f — KODFOR → IFOR via the JFOR table (region 5+6 CA forests); KFOR = all 1 (IGL=1).
const CA_JFOR = Int[505, 506, 508, 511, 514, 610, 611, 710, 711, 712, 518]

# ---- data tables (data/centralcalifornia/pcoml.csv + ecocls.csv) ----
function _ca_load_site_tables()
    pcoml = String[]
    for l in readlines(joinpath(CA_DATADIR, "pcoml.csv"))[2:end]
        isempty(strip(l)) && continue
        push!(pcoml, String(strip(split(l, ',')[2])))
    end
    rows = NamedTuple{(:pa,:spc,:fvsseq,:sdimx,:site,:numbr,:iflag),
                      Tuple{String,String,Int,Float32,Float32,Int,Int}}[]
    for l in readlines(joinpath(CA_DATADIR, "ecocls.csv"))[2:end]
        isempty(strip(l)) && continue
        f = split(strip(l), ',')
        push!(rows, (pa=String(f[1]), spc=String(f[2]), fvsseq=parse(Int, f[3]),
                     sdimx=parse(Float32, f[4]), site=parse(Float32, f[5]),
                     numbr=parse(Int, f[6]), iflag=parse(Int, f[7])))
    end
    return pcoml, rows
end
const CA_PCOML, CA_ECOCLS = _ca_load_site_tables()

# ca/pvref6.f — (PV_CODE, PV_REF_CODE) → HABPVR crosswalk (R6, KODFOR≥600). FVS EXITs on the FIRST full
# (pvcode,ref) match; a partial/no match leaves KARD2 BLANK ⇒ habtyp default. Only non-blank HABPVR rows
# are stored (a missing key ⇒ blank ⇒ default), so `get(...,"")` reproduces the Fortran exactly.
const CA_PVREF6 = let d = Dict{Tuple{String,String},String}()
    for l in readlines(joinpath(CA_DATADIR, "pvref6.csv"))[2:end]
        isempty(strip(l)) && continue
        f = split(l, ','; limit = 3)
        c = String(strip(f[1])); r = String(strip(f[2]))
        h = length(f) >= 3 ? String(strip(f[3])) : ""
        (isempty(c) || isempty(h)) && continue
        key = (c, r); haskey(d, key) || (d[key] = h)
    end
    d
end

# ca/habtyp.f (R6 path, KODFOR≥600) — decode the FIA alpha PV_CODE (+ optional PV_REF_CODE) into the KODTYP
# index into CA_PCOML that ca_sitset! consumes. Mirrors HABTYP: when a reference code is present PVREF6
# crosswalks (pv,ref)→HABPVR (blank on partial/no match ⇒ 0 ⇒ ca_habtyp default CWC221); then HBDECD
# string-matches the (crosswalked) code against PCOML. A non-match ⇒ 0. The FIA DB delivers PV_CODE as an
# alpha ecoclass code (e.g. "CDH524"); without this, habitat_code stays 0 ⇒ ca_sitset! falls back to CWC221
# (SDImx 815) instead of the stand's ecoclass (e.g. CDH524/641 → CDS511 → 635), inflating SDIMAX ~1.3× so
# the Wykoff density self-thin under-fires on dense stands.
function ca_habitat_kodtyp(pv::AbstractString, pvref::AbstractString)
    pvs = String(strip(pv)); refs = String(strip(pvref))
    kard2 = pvs
    if !isempty(refs)                               # CPVREF present ⇒ PVREF6 crosswalk
        kard2 = get(CA_PVREF6, (pvs, refs), "")     # blank on partial/no match ⇒ default
    end
    isempty(kard2) && return 0
    return r6_pcoml_index(kard2, something(tryparse(Int, kard2), 0), CA_PCOML)
end

# ca/forkod.f — set IFOR from KODFOR (cat01 610 → IFOR 6); an unknown code keeps the grinit IFOR=6.
# ca/forkod.f first SELECT CASE (KODFOR): BIA reservation pseudo-codes → IFOR (IGL still KFOR(IFOR)=1).
const CA_FOR_RESERV = Dict{Int,Int}(7801=>4, 7803=>4, 7804=>3, 7805=>3, 7809=>3, 7811=>4, 7812=>4, 7818=>4,
    7822=>3, 7823=>4, 7826=>4, 7827=>4, 7829=>4, 7837=>2, 7842=>1, 7846=>1, 7864=>4, 8104=>7)
function ca_forkod!(p)
    kodfor = Int(p.user_forest_code)
    useigl = true
    ifor = get(CA_FOR_RESERV, kodfor, 0)
    if ifor == 0
        idx = findfirst(==(kodfor), CA_JFOR)
        # not found ⇒ ERRGRO(3), USEIGL=.FALSE., IFOR keeps ca/grinit.f's 6 (not 1)
        idx === nothing ? (useigl = false; ifor = 6) : (ifor = idx)
    end
    # ca/forkod.f "FOREST MAPPING CORRECTION": TRINITY NF (518, JFOR idx 11) → SHASTA-TRINITY (514, idx 5).
    # MAPLOC/DGFOR/HTCALC forest arrays are dimensioned only 1..10, so an unmapped IFOR=11 indexes past
    # them (segfault on 518-coded stands). FVS remaps here so IFOR ∈ 1..10 downstream.
    ifor == 11 && (ifor = 5)
    p.forest_idx = Int32(ifor)
    useigl && (p.geo_location = Int32(1))         # ca/forkod.f KFOR = all 1; IGL untouched when not found
    p.user_forest_code = Int32(CA_JFOR[ifor])
    return ifor
end

# ca/habtyp.f (R6, KODFOR≥600) — KODTYP → PCOM plant-association code. A 1..90 sequence indexes PCOML;
# anything else (e.g. cat01's 452) is undecodable → habtyp default PA = CWC221 (matches ca/sitset.f).
ca_habtyp(kodtyp::Integer)::String =
    (1 <= kodtyp <= length(CA_PCOML)) ? CA_PCOML[kodtyp] : "CWC221"

ca_ecocls(pa::AbstractString) = filter(r -> r.pa == pa, CA_ECOCLS)

# ca/sitset.f — IFOR≥6 (Region 6): ECOCLS the plant association for the site species / SI / SDImax, then the
# R6ADJ Hann-Scrivani fan. IFOR<6 (Region 5): no ECOCLS — site species default DF(7) at SI 80, the R5ADJ fan
# (HGUESS = SITEAR(ISISP) itself), and SDIDEF = R5SDI per species. The R5 branch used to be missing, so every
# R5 stand (505/506/508/511/514/518) took the R6 CWC221 ecoclass defaults and the R6 fan instead.
ca_sitset!(s::StandState) = r6_ca_family_sitset!(s; r5sdi = CA_R5SDI, calcsdi_reset = true, organon_si = false)

# The shared body of ca/sitset.f and oc/sitset.f (OC = CA's sitset with its own R5SDI DATA, no
# `IF(CALCSDI.EQ.' ')LZEIDE=.FALSE.` line, and the ORGANON DF↔PP site conversion between the R6 HGUESS and the fan —
# oc/sitset.f:178-186). R5ADJ / R6ADJ / FORMAX and the ECOCLS (ca/ecocls.f) / HABTYP (ca/habtyp.f) tables are shared.
function r6_ca_family_sitset!(s::StandState; r5sdi::Vector{Float32}, calcsdi_reset::Bool, organon_si::Bool)
    dbg_sitset_in!(s)
    p = s.plot; maxsp = nspecies(s.variant)
    formax = CA_FORMAX
    ifor = Int(p.forest_idx)
    r6 = ifor >= 6
    nsiset = count(>(0f0), @view p.sp_site_index[1:maxsp])
    isisp = (1 <= Int(p.site_species) <= maxsp) ? Int(p.site_species) : 0
    jsisp = 0
    if r6
        calcsdi_reset && all(isspace, s.control.sdi_method) && (s.control.zeide_sdi = false)   # IF(CALCSDI.EQ.' ')LZEIDE=.FALSE. (CA only)
        pcom = ca_habtyp(Int(p.habitat_code))     # ICL5==0 ⇒ CWC221 (ca/sitset.f default, = habtyp's)
        rows = ca_ecocls(pcom)
        isempty(rows) && (rows = ca_ecocls("CWC221"))
        dbg_ecocls!(s, "CWC221", rows, CA_ECOCLS)
        @inbounds for r in rows
            iseq = r.fvsseq; iseq == 0 && continue
            rsdi = min(r.sdimx, formax); hi = r.sdimx > formax
            (jsisp == 0 && r.iflag == 1) && (jsisp = iseq)
            (isisp <= 0 && r.iflag == 1) && (isisp = iseq)
            (p.sp_site_index[iseq] <= 0f0 && nsiset == 0) && (p.sp_site_index[iseq] = r.site)
            p.sp_sdi_def[iseq] <= 0f0 && (p.sp_sdi_def[iseq] = rsdi; hi && rpt_ntohi!(s, formax))
            (isisp > 0 && r.iflag == 1 && p.sp_sdi_def[isisp] <= 0f0) && (p.sp_sdi_def[isisp] = rsdi; hi && rpt_ntohi!(s, formax))
        end
        isisp <= 0 && (isisp = 7)                  # R6 global default site sp = DF(7)
        p.sp_site_index[isisp] <= 0f0 && (p.sp_site_index[isisp] = 80f0)
        hguess = p.sp_site_index[isisp] / CA_R6ADJ[isisp]   # Hann-Scrivani DF SI
        dbg(s, "SITSET") && rptl(s, "ISISP,SITEAR,R6ADJ,HGUESS= ", isisp, p.sp_site_index[isisp], CA_R6ADJ[isisp], hguess)
    else
        isisp <= 0 && (isisp = 7)
        p.sp_site_index[isisp] <= 0f0 && (p.sp_site_index[isisp] = 80f0)
        hguess = p.sp_site_index[isisp]
        jsisp = isisp
    end
    # oc/sitset.f:178-186 (ORGANON): SITEAR(7)/(18) from each other — after HGUESS, before the fan.
    organon_si && dbg_sitset_org!(s, "BEFORE", 18, 7)
    if organon_si && (p.sp_site_index[7] > 0f0 || p.sp_site_index[18] > 0f0)
        if p.sp_site_index[7] <= 0f0
            p.sp_site_index[7] = 1.062934f0 * p.sp_site_index[18]
        elseif p.sp_site_index[18] <= 0f0
            p.sp_site_index[18] = 0.940792f0 * p.sp_site_index[7]
        end
    end
    organon_si && dbg_sitset_org!(s, "AFTER", 18, 7)
    adj = r6 ? CA_R6ADJ : CA_R5ADJ
    @inbounds for i in 1:maxsp
        p.sp_site_index[i] == 0f0 && (p.sp_site_index[i] = hguess * adj[i])
    end

    # ca/sitset.f DO 40 — BAMAX (capped) / R6 site-species default K (capped) / R5SDI.
    k = isisp
    p.sp_sdi_def[k] <= 0f0 && (k = jsisp)
    bamax = s.control.ba_max
    pmsdiu = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0   # PMSDIU/100 (stored as a fraction)
    @inbounds for i in 1:maxsp
        p.sp_sdi_def[i] > 0f0 && continue
        if bamax > 0f0
            v = bamax / (0.5454154f0 * pmsdiu); v > formax && (v = formax; rpt_ntohi!(s, formax))
        elseif r6
            v = p.sp_sdi_def[k]; v > formax && (v = formax; rpt_ntohi!(s, formax))
        else
            v = r5sdi[i]
        end
        p.sp_sdi_def[i] = v
    end
    p.site_species = Int32(isisp)
    return s
end

function ca_site_index_setup!(s::StandState)
    ca_forkod!(s.plot)
    ca_sitset!(s)
    return s
end

site_setup!(s::StandState, ::CentralCalifornia) = ca_site_index_setup!(s)
