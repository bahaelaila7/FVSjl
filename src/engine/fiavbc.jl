# =============================================================================
# fiavbc.jl — the FIAVBC keyword (LFIANVB): FIA National Scale Volume & Biomass for every species.
#
#   initre.f:6164 (opt 147)  keyword: LFIANVB, METHC=10, cubic merch standards zeroed then set from fields 4-9
#   initre.f:440             end of keywords: the FIA merch defaults (MRCHLMTS 0) for every standard still ≤ 0
#   sitset.f (all variants)  NVB_REGION_CHECK + NVBEQDEF (fiavbc/nvbeqdef.f) ⇒ VEQNNC = 'NVB'//division//spcd
#   fvsvol.f NATCRS          the CF call routes the NVB equation to NVBC (nsvb.jl), the BF call keeps VEQNNB
#   ie/vols.f:186-266        TCF/MCF/SCF from NVBC, the per-tree biomass/carbon (ABVGRD_BIO … CARB_FRAC)
#   gradd.f / fvs.f / cuts.f the PCTILE stand totals O*CUR / O*REM (evtstv.f event-monitor variables, the
#                            FVS_FIAVBC_Summary table)
#
# Covered: CTYPE 'I' (MRCHLMTS 0, the default FIA standards). Refused with a precise message: MRCHLMTS 1 (CFCTYPE 'F' +
# SETCUBICDFLTS), woodland species records (NVBEQDEF DVE/CHO equations → VOLINITNVB's VOLINIT + WOODLAND_BIO path), the
# BC/ON/OC/OP builds (their own vols.f), ECON log capture under FIAVBC.
# =============================================================================

# NVBEQDEF / NATCRS / ie/vols.f woodland species (FIA codes).
const _FIAVBC_WOODLAND = (62, 63, 65, 66, 69, 106, 133, 134, 143, 321, 322, 475, 803, 810, 814, 843)
const _FIAVBC_WOODLAND_EQ = ("R03CHO0065", "R03CHO0066", "R03CHO0065", "R03CHO0066", "R03CHO0065", "R03CHO0106",
                             "400DVEW133", "R03CHO0106", "R03CHO0106", "200DVEW475", "200DVEW814", "200DVEW475",
                             "300DVEW800", "300DVEW800", "200DVEW814", "300DVEW800")

# READ(FIAJSP(ISPC),'(I4)') / '(I3)': the species' FIA code as FVS reads it (blank/alpha ⇒ 0).
@inline _fiavbc_fia(s::StandState, sp::Integer; w::Int = 4) = begin
    f = rpad(s.coef.code_fia[sp], w)[1:w]
    something(tryparse(Int, strip(f)), 0)
end

fiavbc_supported(v) = !(v isa BritishColumbia || v isa Ontario || v isa OregonCoast || v isa Olympic)

"""
    kw_fiavbc!(s, rec)

FIAVBC (initre.f:6164-6315, option 147). The first card sets LFIANVB, zeroes the cubic form/defect models (CFLA0=0,
CFLA1=1, CFDEFT=0), sets METHC=10 for every species and zeroes the six cubic merch standards; every card resets
MRCHLMTS=0 / CFCTYPE='I', reads field 1 (0/1, else FVS42), refuses field 2 (FVS42), and sets fields 4-9 (DBHMIN,
TOPD, STMP, SCFMIND, SCFTOPD, SCFSTMP) for the field-3 species (SPDECD: species, group, or all).
"""
function kw_fiavbc!(s::StandState, rec::KeywordRecord)
    c = s.control; f = c.fvb
    fiavbc_supported(s.variant) ||
        error("FIAVBC: the $(nameof(typeof(s.variant))) build (its own vols.f, not ie/vols.f) is not ported in FVSjl")
    if !c.fia_nvb
        c.fia_nvb = true
        fill!(c.sp_cf_form0, 0f0); fill!(c.sp_cf_form1, 1f0)       # CFLA0 = 0, CFLA1 = 1
        fill!(c.sp_cf_defect, 0f0)                                  # CFDEFT = 0
        fill!(c.sp_methc, Int32(10))                                # METHC = 10
        # DBHMIN/TOPD/STMP/SCFSTMP/SCFMIND/SCFTOPD = 0: applied by fiavbc_merch! over the variant defaults
    end
    f.mrchlmts = Int32(0); c.cf_cruise_type = "I"
    if rec.present[1]
        v = rec.values[1]
        if v == 0f0 || v == 1f0
            f.mrchlmts = Int32(v); v == 1f0 && (c.cf_cruise_type = "F")
        else
            errgro!(s, 42)                                          # INVALID MERCHANTABILITY STANDARD ⇒ FIA
        end
    end
    rec.present[2] && errgro!(s, 42)                                # FIELD TWO HAS BEEN DISABLED
    f.mrchlmts == 1 && error("FIAVBC field 1 = 1 (MRCHLMTS 1: NFS merch standards, CFCTYPE 'F', SETCUBICDFLTS) " *
                             "is not ported in FVSjl")
    isp = _spdecd_field(s, rec, 3)
    isp === nothing && return                                       # IS = -999 ⇒ GOTO 10
    pres(k) = length(rec.present) >= k && rec.present[k]
    vals = ntuple(k -> pres(k + 3) ? Float32(rec.values[k + 3]) : NaN32, 6)
    push!(f.merch_cards, (isp, vals))
    return
end

"""
    fiavbc_merch!(s)

The cubic merch standards under FIAVBC: the FIAVBC zeroing (initre.f:6177-6185) then the cards' fields (in card order),
then initre.f:440-462 (MRCHLMTS 0): for a species with an FIA code (or AK 'LS'), DBHMIN 5 / TOPD 4 / STMP 1 / SCFSTMP 1
and SCFMIND 9 / SCFTOPD 7 (softwood, FIA < 300) or 11 / 9 (hardwood) wherever the standard is still ≤ 0. The eastern
SITSETs (SN/LS/NE/CS) then fill any standard still ≤ 0 with their own default (`_init_merch_defaults!` left those in
the arrays); the western ones set the standards only in GRINIT, which FIAVBC zeroed, so a code-less species keeps 0.
"""
function fiavbc_merch!(s::StandState)
    c = s.control; f = c.fvb
    east = s.variant isa Southern || s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates
    arrs = (c.sp_dbh_min, c.sp_top_diam, c.sp_stump_ht, c.sp_scf_dbhmin, c.sp_scf_topd, c.sp_scf_stump)
    nsp = length(c.sp_dbh_min)
    for sp in 1:nsp
        v = zeros(Float32, 6)
        for (isp, card) in f.merch_cards
            hit = isp == 0 || isp == sp ||
                  (isp < 0 && -isp <= length(c.sp_groups) && sp in c.sp_groups[-isp])
            hit || continue
            for k in 1:6; isnan(card[k]) || (v[k] = card[k]); end
        end
        ifia = sp <= length(s.coef.code_fia) ? _fiavbc_fia(s, sp; w = 3) : 0
        ls = s.variant isa SoutheastAlaska && sp <= length(s.species.alpha) && strip(s.species.alpha[sp]) == "LS"
        if ifia > 0 || ls
            v[1] <= 0f0 && (v[1] = 5f0); v[2] <= 0f0 && (v[2] = 4f0)
            v[3] <= 0f0 && (v[3] = 1f0); v[6] <= 0f0 && (v[6] = 1f0)
            if ifia < 300
                v[4] <= 0f0 && (v[4] = 9f0); v[5] <= 0f0 && (v[5] = 7f0)
            else
                v[4] <= 0f0 && (v[4] = 11f0); v[5] <= 0f0 && (v[5] = 9f0)
            end
        end
        for k in 1:6
            (east && v[k] <= 0f0) && (v[k] = arrs[k][sp])           # eastern SITSET ≤0 fill (variant default)
            arrs[k][sp] = v[k]
        end
    end
    return s
end

"""
    nvb_region_check!(s)

NVB_REGION_CHECK (fiavbc/nvb_region_check.f): the last digit of ECOREG becomes '0' and the string is cut after it; a
division outside the 19 NSVB divisions becomes '0000' with FVS43.
"""
const _NVB_DIVS = ("130", "210", "220", "230", "240", "250", "260", "310", "330", "340",
                   "M130", "M210", "M220", "M230", "M240", "M260", "M310", "M330", "M340")
function nvb_region_check!(s::StandState)
    e = rpad(s.plot.ecoregion, 4)[1:4]
    i = something(findlast(ch -> '0' <= ch <= '9', e), 0)
    # I = 0 (no digit): `ECOREG(0:0) = '0'` stores one byte before ECOREG (outside it) and ECOREG(:0) is blank.
    e = i == 0 ? "" : e[1:i-1] * "0"
    if rstrip(e) in _NVB_DIVS
        s.plot.ecoregion = rpad(e, 4)
    else
        s.plot.ecoregion = "0000"
        errgro!(s, 43)
    end
    return s
end

"""
    nvbeqdef(s, spcd) -> String

NVBEQDEF (fiavbc/nvbeqdef.f): a non-woodland species gets 'NVB' // division (ADJUSTL(ECOREG), '0'-prefixed to 4) //
the FIA code (≥ 3 digits), with 'P' appended for SPCD 111/131 on division 0000/0230 when ISTDORG = 1. A woodland
species gets its DVE/CHO equation (FVS44 when ISTATE = 0).
"""
function nvbeqdef(s::StandState, spcd::Int)
    if spcd in _FIAVBC_WOODLAND                         # nvbeqdef.f:38-52 (WoodlandSpp / WoodlandEqs DATA)
        st = Int(s.plot.state)
        st == 0 && errgro!(s, 44)
        eq = _FIAVBC_WOODLAND_EQ[findfirst(==(spcd), _FIAVBC_WOODLAND)]
        if st == 6 || st == 41 || st == 53
            (spcd == 62 || spcd == 65) && (eq = "400DVEW065")
            spcd == 66 && (eq = "200DVEW066")
            spcd == 322 && (eq = "200DVEW475")
        elseif st == 4 || st == 35
            (spcd == 332 || spcd == 814) && (eq = "300DVEW800")
        end
        return eq
    end
    div = lstrip(rpad(s.plot.ecoregion, 4)[1:4])
    length(rstrip(div)) < 4 && (div = "0" * rstrip(div))
    div = rpad(div, 4)[1:4]
    sid = string(spcd)
    while length(sid) < 3; sid = "0" * sid; end
    eq = "NVB" * div * sid
    ((div == "0000" || div == "0230") && (spcd == 111 || spcd == 131) && s.plot.stand_origin == 1) && (eq *= "P")
    return eq
end

"""
    fiavbc_sitset!(s)

The SITSET part of FIAVBC (sitset.f `IF (LFIANVB) CALL NVB_REGION_CHECK` then METHC 10 ⇒ VEQNNC = NVBEQDEF(IFIASP) for
every species). Runs once.
"""
function fiavbc_sitset!(s::StandState)
    c = s.control; f = c.fvb
    (c.fia_nvb && !f.sitset_done) || return s
    f.sitset_done = true
    # fire/base/fmsvol.f:70-123: under LFIANVB every FFE snag / cut-snag / live-stem volume is NATCRS's NSVB call with the
    # live-dead flag (LVD 'D' for snags) — FVSjl's per-variant FMSVOL emulations do not carry that path.
    (s.fire !== nothing && s.fire.active) &&
        error("FIAVBC with the Fire and Fuels Extension (fmsvol.f NSVB snag/stem volumes under LFIANVB) is not ported in FVSjl")
    nvb_region_check!(s)
    nsp = nspecies(s.variant)
    f.nvbeq = fill("", length(c.sp_methc))
    for sp in 1:nsp
        f.nvbeq[sp] = nvbeqdef(s, _fiavbc_fia(s, sp))
    end
    return s
end

# fvsvol.f:84-117 NATCRS IREGN: KODFOR/10000 (5-digit SN codes) or /100, with the PN/OP/NC/SO remaps.
function _natcrs_iregn(s::StandState)
    kod = Int(stand_kodfor(s))
    iregn = kod > 10000 ? kod ÷ 10000 : kod ÷ 100
    v = s.variant
    if (v isa PacificNorthwest || v isa Olympic) && iregn == 8
        iregn = 6
    elseif v isa Klamath && iregn == 8
        iregn = 5
    elseif v isa SouthCentralOregon && iregn == 7
        kod == 701 && (iregn = 5); kod == 799 && (iregn = 6)
    end
    return iregn
end

"""
    jenkins_small!(drybio, spcd, dbh, live)

VOLINITNVB's Jenkins branch (volinit.f:780-805: DBH ≥ 0.1 with HTTOT, HT1PRD, HT2PRD and BRKHT all < 1) through JENKINS
(jenkins.f), DBH < 5 (no RAILEVOL stump): DRYBIO(1) = ABT − foliage, (12) branches, (13) foliage (0 when dead), (14)
crown, (15) = DRYBIO(1)·CF.
"""
function jenkins_small!(drybio::AbstractVector{Float32}, spcd::Int, dbh::Float32, live::Char)
    fill!(drybio, 0f0)
    dbh >= 5f0 && error("FIAVBC: JENKINS (H < 1 ft) for DBH ≥ 5 (RAILEVOL stump) is not ported")
    w, cnt999 = _nsvb_wdbkwt()
    if spcd < 10
        spcls = spcd < 6 ? 0 : 1
        spcd == 0 && (spcd = 10)
        spgrp = spcd
    else
        done = _nsvb_wdbk_find(spcd, 1, length(w))
        done < 0 && (done = cnt999)
        spcls = round(Int, w[done][2]); spgrp = round(Int, w[done][3])
    end
    coef = ((-2.0336f0, 2.2592f0), (-2.2304f0, 2.4435f0), (-2.5384f0, 2.4814f0), (-2.5356f0, 2.4349f0),
            (-2.0773f0, 2.3323f0), (-2.2094f0, 2.3867f0), (-1.9123f0, 2.3651f0), (-2.4800f0, 2.4835f0),
            (-2.0127f0, 2.4342f0), (-0.7152f0, 1.7029f0))
    1 <= spgrp <= 10 || error("FIAVBC: JENKINS species group $spgrp has no coefficients")
    b0, b1 = coef[spgrp]
    dbhcm = 2.54f0 * dbh
    abt = fexp(b0 + b1 * flog(dbhcm))
    a0f, a1f = spcls == 0 ? (-2.9584f0, 4.4766f0) : (-4.0813f0, 5.8816f0)
    fol = abt * fexp(a0f + a1f / dbhcm)
    kg2lb = 2.20462f0
    branches = abt - fol
    drybio[1] = abt * kg2lb - fol * kg2lb
    drybio[12] = branches * kg2lb
    drybio[13] = live == 'D' ? 0f0 : fol * kg2lb
    drybio[14] = abt * kg2lb
    _, _, _, cf = nsvb_refspc(spcd)
    drybio[15] = drybio[1] * cf
    return drybio
end

"""
    fiavbc_natcrs_cf!(drybio, s, i, sp, d, h, tkill, live, iregn) -> (tcfv1, vol4, vol7, ht1prd, ht2prd, prod)

The CF section of NATCRS under LFIANVB (fvsvol.f:166-343): STUMP/TOPDIAM/PROD from the cubic (FIA) standards, BRKHT
for a live top-killed tree, CULL/DECAYCD passed, then VOLINITNVB (Jenkins when the tree is < 1 ft tall) → NVBC.
"""
function fiavbc_natcrs_cf!(drybio::AbstractVector{Float32}, s::StandState, i::Int, sp::Int, d::Float32, h::Float32,
                           tkill::Bool, live::Char, iregn::Int)
    c = s.control; t = s.trees
    stump = c.sp_stump_ht[sp]; topdiam = c.sp_top_diam[sp]; mtops = c.sp_top_diam[sp]; prod = "02"
    if d >= c.sp_scf_dbhmin[sp]
        stump = c.sp_scf_stump[sp]; topdiam = c.sp_scf_topd[sp]; prod = "01"
    end
    brkht = (tkill && live == 'L') ? Float32(t.trunc[i]) / 100f0 : 0f0
    fia = _fiavbc_fia(s, sp)
    fia in _FIAVBC_WOODLAND &&
        error("FIAVBC: woodland species $(strip(s.coef.code_alpha[sp])) (FIA $fia; VOLINITNVB VOLINIT + WOODLAND_BIO) " *
              "is not ported in FVSjl")
    fia == 204 && (fia = 202)
    fia == 2042 && (fia = 42); fia == 2098 && (fia = 98); fia == 2242 && (fia = 242); fia == 2263 && (fia = 263)
    if d >= 0.1f0 && h < 1f0 && brkht < 1f0                          # volinit.f:780 Jenkins branch
        jenkins_small!(drybio, fia, d, live)
        return (0f0, 0f0, 0f0, 0f0, 0f0, prod)
    end
    eq = c.fvb.nvbeq[sp]
    v1, v4, v7, ht1, ht2 = nvbc_fia!(drybio, eq, iregn, d, h, topdiam, mtops, stump, prod, brkht, live,
                                     Float32(t.crown_pct[i]), t.cull[i], Int(t.decay_code[i]), fia)
    return (v1, v4, v7, ht1, ht2, prod)
end

# ie/vols.f:203-266 — the per-tree biomass/carbon arrays from NATCRS's BIOMAS (= DRYBIO).
function _fiavbc_store_bio!(s::StandState, i::Int, sp::Int, d::Float32, live::Char, bio::AbstractVector{Float32})
    c = s.control; t = s.trees; f = c.fvb
    ifiasp = _fiavbc_fia(s, sp)
    cf = nsvb_carbfactor(ifiasp)
    cf === nothing || (f.carbfactor = cf)
    t.abvgrd_bio[i] = bio[1]; t.foliage_bio[i] = bio[13]
    t.abvgrd_carb[i] = bio[15]; t.foliage_carb[i] = bio[13] * 0.5f0
    t.merch_bio[i] = 0f0; t.merch_carb[i] = 0f0; t.cubsaw_bio[i] = 0f0; t.cubsaw_carb[i] = 0f0
    (live == 'L' && t.decay_code[i] > 0) && (t.decay_code[i] = Int32(0))
    dc = Int(t.decay_code[i])
    if dc > 0
        hw = ifiasp >= 300
        dc == 1 && (f.carbfactor = hw ? 0.47f0 : 0.501f0)
        dc == 2 && (f.carbfactor = hw ? 0.473f0 : 0.504f0)
        dc == 3 && (f.carbfactor = hw ? 0.481f0 : 0.506f0)
        dc == 4 && (f.carbfactor = hw ? 0.48f0 : 0.52f0)
        dc == 5 && (f.carbfactor = hw ? 0.472f0 : 0.527f0)
    end
    t.carbon_frac[i] = f.carbfactor
    if d >= c.sp_dbh_min[sp]
        t.merch_bio[i] = bio[6] + bio[8]
        t.merch_carb[i] = t.merch_bio[i] * f.carbfactor
    end
    if d >= c.sp_scf_dbhmin[sp]
        t.cubsaw_bio[i] = bio[6]
        t.cubsaw_carb[i] = t.cubsaw_bio[i] * f.carbfactor
    end
    return
end

"""
    fiavbc_volumes!(s)

VOLS under LFIANVB for the ie/vols.f builds. SN (region 8) runs its own loop — the NVBC cubic call plus the separate
R8 Clark board call FVS makes because VEQNNB ≠ VEQNNC (BFPFLG = 0), with both region-8 "< 10 ft of product" rules
(fvsvol.f:337-347 on the NVB HT1PRD, :504-507 on the board HT1PRD). The other builds keep their own kernel for the
board feet (the board call never sees the cubic equation) and take the cubic + merch height from NVBC. Then the
vols.f defect block with the LFIANVB semantics (cubic ICDF on MCFV / the east's pulpwood; board IBDF on BFV only).
"""
function fiavbc_volumes!(s::StandState)
    c = s.control
    fiavbc_sitset!(s)
    c.merch_init || init_merch_standards!(s)
    econ_log_capture(s) === nothing || error("FIAVBC with the ECON log capture (ECVOL) is not ported in FVSjl")
    if s.variant isa Southern && !(s.plot.forest_idx == 14 || s.plot.forest_idx == 15)
        return _fiavbc_sn!(s)
    end
    if s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates || s.variant isa Southern
        # Region-9 Clark builds (NE/CS/LS, SN on IFOR 14/15): compute_volumes_ne! already makes the separate board call
        # (BFPFLG = 0, forced under FIAVBC) on the board standards, so it runs on the stand's own standards.
        _fiavbc_kernel_bf!(s; board_specs = false)
        return _fiavbc_override!(s; east = true)
    end
    _fiavbc_kernel_bf!(s)                           # board feet (+ BFTOPK) and HT2TD(·,1) from the variant's BF call
    return _fiavbc_override!(s; east = false)
end

# fvsvol.f:356-510, the NATCRS BF section under LFIANVB (BFPFLG = 0): VOLINITNVB with VEQNNB, MTOPP = BFTOPD,
# STUMP = BFSTMP, PROD '01', SPFLG 0 — the board call never sees the NVB cubic call. The variant kernels evaluate their
# board feet from the cubic standards where those equal the board ones (the default specs: TOPD = BFTOPD, STMP = BFSTMP),
# so the kernel runs on the BOARD standards here (FIAVBC's own cubic specs differ: TOPD 4, …); its cubic outputs are
# then replaced by NVBC's. The kernel's defect step is suppressed (no DEFECT digits / board curves) — vols.f's LFIANVB
# defect block (`_fiavbc_defect!`) applies the board defect once, to the raw BBFV.
function _fiavbc_kernel_bf!(s::StandState; board_specs::Bool = true)
    c = s.control; t = s.trees; m = t.n + t.ndead
    topd = copy(c.sp_top_diam); stmp = copy(c.sp_stump_ht)
    bdef = copy(c.sp_bf_defect); bf0 = copy(c.sp_bf_form0); bf1 = copy(c.sp_bf_form1); dsv = t.defect[1:m]
    try
        board_specs && (c.sp_top_diam .= c.sp_bf_topd; c.sp_stump_ht .= c.sp_bf_stump)
        fill!(c.sp_bf_defect, 0f0); fill!(c.sp_bf_form0, 0f0); fill!(c.sp_bf_form1, 1f0)
        t.defect[1:m] .= 0
        _compute_volumes_kernel!(s)
    finally
        c.sp_top_diam .= topd; c.sp_stump_ht .= stmp
        c.sp_bf_defect .= bdef; c.sp_bf_form0 .= bf0; c.sp_bf_form1 .= bf1; t.defect[1:m] .= dsv
    end
    return s
end

# The common per-tree tail for the kernel builds: NVBC cubic + merch height + biomass, then the vols.f defect block.
function _fiavbc_override!(s::StandState; east::Bool)
    t = s.trees; c = s.control
    iregn = _natcrs_iregn(s)
    bio = zeros(Float32, 15)
    lbv = any(!iszero, c.sp_bf_defect) || any(!iszero, c.sp_bf_form0) || any(!=(1f0), c.sp_bf_form1)
    @inbounds for i in 1:(t.n + t.ndead)
        !(t.tpa[i] > 0f0) && continue                         # vols.f:132 IF(P.LE.0.0) GO TO 200 (IREC2 dead too)
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        live = (i > t.n || t.mort_code[i] >= 6) ? 'D' : 'L'
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        v1, v4, v7, ht1, ht2, prod = fiavbc_natcrs_cf!(bio, s, i, sp, d, h, tkill, live, iregn)
        if d >= c.sp_dbh_min[sp]
            t.merch_top_cf[i] = max(ht1, ht2)
            (iregn == 8 && prod == "01" && ht1 < 10f0) && (v4 = 0f0)
        else
            t.merch_top_cf[i] = 0f0
        end
        tcf = max(v1, 0f0)
        mcf = d >= c.sp_dbh_min[sp] ? max(v4 + v7, 0f0) : 0f0
        scf = d >= c.sp_scf_dbhmin[sp] ? v4 : 0f0
        bf = t.bdft_vol[i]
        _fiavbc_store_bio!(s, i, sp, d, live, bio)
        _fiavbc_defect!(s, i, sp, d, tcf, mcf, scf, bf, east, lbv)
    end
    return s
end

# ie/vols.f:291-461 under LFIANVB: ICDF from the input DEFECT digits (CFDEFT/CFLA are zeroed by FIAVBC, so the curve
# and the form model add nothing); the board IBDF (input, BFDEFT curve, BFLA form) cuts BFV only (vols.f:424/427).
@inline function _fiavbc_defect!(s::StandState, i::Int, sp::Int, d::Float32, tcf::Float32, mcf::Float32,
                                 scf::Float32, bf::Float32, east::Bool, lbv::Bool)
    t = s.trees; c = s.control
    dp = Int(t.defect[i])
    icdf = clamp(dp ÷ 1000000, 0, 99)
    if east
        pulpv = icdf < 99 ? (mcf - scf) * _defect_keep(icdf) : 0f0
    else
        mcf = icdf < 99 ? mcf * _defect_keep(icdf) : 0f0
    end
    ibdf = dp ÷ 10000 - (dp ÷ 1000000) * 100
    (lbv && bf > 0f0) && (ibdf = _defect_pct(ibdf, bf, d, sp, c.sp_bf_defect, c.sp_bf_form0, c.sp_bf_form1))
    bf = ibdf < 99 ? bf * _defect_keep(ibdf) : 0f0
    bf < 0f0 && (bf = 0f0)
    east && (mcf = pulpv + scf)
    t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = mcf; t.saw_cuft_vol[i] = scf; t.bdft_vol[i] = bf
    t.defect[i] = _defect_pack(dp, icdf, ibdf)
    return
end

# SN (region 8) under LFIANVB: fvsvol.f NATCRS CF (NVBC) + BF (R8 Clark, VEQNNB, BFPFLG = 0) sections, ie/vols.f.
function _fiavbc_sn!(s::StandState)
    t = s.trees; c = s.control
    iregn = _natcrs_iregn(s)
    _kodfor = Int(s.plot.user_forest_code)
    _iforst = (_kodfor ÷ 100) - (_kodfor ÷ 10000) * 100
    _idist  = _kodfor - (_kodfor ÷ 100) * 100
    _r8_intl = _iforst in (8, 9, 10) || (_iforst == 12 && _idist != 2)
    bfmin = c.sp_bf_dbhmin; bftop = c.sp_bf_topd; bfstm = c.sp_bf_stump; bfeq = c.sp_bf_vol_eq
    isempty(bfeq) && (bfeq = s.species.vol_eq)
    merch = (stmp = c.sp_stump_ht, topd = c.sp_top_diam, scfstmp = c.sp_scf_stump, scftop = c.sp_scf_topd,
             bftopd = bftop, bfstmp = bfstm)
    lbv = any(!iszero, c.sp_bf_defect) || any(!iszero, c.sp_bf_form0) || any(!=(1f0), c.sp_bf_form1)
    bio = zeros(Float32, 15)
    vbbuf = Vector{Float32}(undef, 15); logbuf = Vector{Float32}(undef, 40)
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    @inbounds for i in 1:(t.n + t.ndead)
        !(t.tpa[i] > 0f0) && continue
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        live = (i > t.n || t.mort_code[i] >= 6) ? 'D' : 'L'
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        v1, v4, v7, ht1, ht2, prod = fiavbc_natcrs_cf!(bio, s, i, sp, d, h, tkill, live, iregn)
        if d >= c.sp_dbh_min[sp]
            t.merch_top_cf[i] = max(ht1, ht2)                              # fvsvol.f:337 HT2TD(IT,2)
            (iregn == 8 && prod == "01" && ht1 < 10f0) && (v4 = 0f0)      # fvsvol.f:342-345
        end
        tcf = max(v1, 0f0)
        bfmax = 0f0; bbfv = 0f0
        if d >= bfmin[sp]                                                  # fvsvol.f:356 BF section (BFPFLG = 0)
            vb, bht1, _ = _R8CLARK_VOL(bfeq[sp], d, h, bftop[sp], c.sp_top_diam[sp], bfstm[sp], "01";
                                        intl_bf = _r8_intl, spflg = false, buf = vbbuf, logbuf = logbuf)
            t.merch_top_bf[i] = bht1 >= (8f0 + _R8_MRULES_TRIM) + bfstm[sp] ? bht1 : 0f0   # HT2TD(IT,1) = HT1PRD
            bfmax = vb[1]; bbfv = vb[10]
            if iregn == 8 && bht1 < 10f0                                   # fvsvol.f:504-507
                v4 = 0f0; bbfv = 0f0
            end
        end
        bfmax == 0f0 && (bfmax = tcf)                                      # IF(BFMAX.EQ.0) BFMAX=VMAX
        mcf = d >= c.sp_dbh_min[sp] ? max(v4 + v7, 0f0) : 0f0
        scf = d >= c.sp_scf_dbhmin[sp] ? v4 : 0f0
        bbfv < 0f0 && (bbfv = 0f0)
        _fiavbc_store_bio!(s, i, sp, d, live, bio)
        # ie/vols.f:351-363: D < BFMIND or D ≤ BFTOPD ⇒ label 100 (BFV = BBFV) when SCFV > 0, else 150 (BFV = 0)
        bf = 0f0
        if !((d < bfmin[sp] || d <= bftop[sp]) && scf <= 0f0)
            bf = bbfv
            if tkill && bfmax > 0f0                                        # vols.f:383 BFTOPK
                bark = t.vol_bark[i] > 0f0 ? t.vol_bark[i] : bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)
                bf = bftopk(merch, sp, d, h, bf, bfmax, bark, Int(t.trunc[i]))
            end
        end
        _fiavbc_defect!(s, i, sp, d, tcf, mcf, scf, bf, true, lbv)
    end
    return s
end

# The per-tree biomass/carbon arrays in the order of the PCTILE totals (fvs.f:253-268 / gradd.f:324-341): OAGBIOCUR,
# OMERBIOCUR, OCSAWBIOCUR, OFOLIBIO, OAGCARBCUR, OMERCARBCUR, OCSAWCARBCUR, OFOLICARB.
const FIAVBC_BIO_FIELDS = (:abvgrd_bio, :merch_bio, :cubsaw_bio, :foliage_bio,
                           :abvgrd_carb, :merch_carb, :cubsaw_carb, :foliage_carb)

"""
    fiavbc_removals!(s, ind, wk3, prem2)

cuts.f:1694-1701 (WK8/WK9/WK14/WK15 = PREM × above-ground/foliage biomass and carbon; WK10-WK13 = PREM2 × merch/sawlog
biomass and carbon) and :1792-1808, their PCTILE totals OAGBIOREM(7) … OFOLICARBREM(7) (same IND walk as the volume
removals). Stored in Control.ev_sumf as :rem_<field>.
"""
function fiavbc_removals!(s::StandState, ind::AbstractVector{Int32}, wk3::AbstractVector{Float32},
                          prem2::AbstractVector{Float32})
    t = s.trees; sf = s.control.ev_sumf
    for f in FIAVBC_BIO_FIELDS
        fld = getfield(t, f)::Vector{Float32}
        prod2 = f in (:merch_bio, :cubsaw_bio, :merch_carb, :cubsaw_carb)
        acc = 0f0
        @inbounds for k in length(ind):-1:1
            i = Int(ind[k])
            acc += (prod2 ? prem2[i] : wk3[i]) * fld[i]
        end
        sf[Symbol(:rem_, f)] = acc
    end
    return
end

# evtstv.f:271-278 (TSTV1 51-58) and :518-551 (TSTV2 22-37): tons/acre of the PCTILE totals.
const _FIAVBC_EV_B = ("BABVBIO" => :abvgrd_bio, "BMERBIO" => :merch_bio, "BSAWBIO" => :cubsaw_bio,
                      "BFOLBIO" => :foliage_bio, "BABVCRB" => :abvgrd_carb, "BMERCRB" => :merch_carb,
                      "BSAWCRB" => :cubsaw_carb, "BFOLCRB" => :foliage_carb)
const _FIAVBC_EV_AR = (("AABVBIO", "RABVBIO") => :abvgrd_bio, ("AMERBIO", "RMERBIO") => :merch_bio,
                       ("ASAWBIO", "RSAWBIO") => :cubsaw_bio, ("AFOLBIO", "RFOLBIO") => :foliage_bio,
                       ("AABVCRB", "RABVCRB") => :abvgrd_carb, ("AMERCRB", "RMERCRB") => :merch_carb,
                       ("ASAWCRB", "RSAWCRB") => :cubsaw_carb, ("AFOLCRB", "RFOLCRB") => :foliage_carb)
function fiavbc_ev_before!(d, s::StandState)
    sf = s.control.ev_sumf; g = s.plot.gross_space
    for (nm, f) in _FIAVBC_EV_B
        d[nm] = (get(sf, f, 0f0) / g) / 2000f0
    end
end
function fiavbc_ev_after!(d, s::StandState, cut::Bool)
    sf = s.control.ev_sumf; g = s.plot.gross_space
    for ((a, r), f) in _FIAVBC_EV_AR
        cur = get(sf, f, 0f0); rem = cut ? get(sf, Symbol(:rem_, f), 0f0) : 0f0
        d[r] = (rem / g) / 2000f0
        d[a] = ((cur - rem) / g) / 2000f0
    end
end

# ============================================================================================================
# DBS output: FVS_FIAVBC_Summary (vdbsqlite/dbscarbbiosumry.f, from disply.f:428), FVS_FIAVBC_TreeList
# (dbsqlite/dbs_fiavbc_trls.f, fvs.f:339/423 after PRTRLS(1)), FVS_FIAVBC_CutList / FVS_FIAVBC_ATRTList
# (dbs_fiavbc_cutlst.f / dbs_fiavbc_atrtls.f, cuts.f:1739/1741 after PRTRLS(2)/(3)). Each writer returns at once
# when its DATABASE keyword is absent, and raises ERRGRO 52 (no table) when FIAVBC is not in effect. Rows are
# collected in Control.fvb and written at the end of the stand (write_dbs_fiavbc!).
# ============================================================================================================

"""
    fiavbc_sum_capture!(s, yr, cut, final)

DBSCARBBIOSUMRY (dbscarbbiosumry.f:40-110, 179-215): the standing totals of this DISPLY — TSTV1(4/5/20/51-58) on a
projection cycle (= OCVCUR(7)/GROSPC …, (OAGBIOCUR(7)/GROSPC)/2000 …), the same quotients at the final row — and,
on a projection cycle, this cycle's removals O*REM(7)/GROSPC(/2000). RmvCode IHRVC = 1 when RTCuFt > 0, and then a
second row (RmvCode 2) holds MAX(0, standing − removed) in REAL*8 with the removals zeroed.
"""
function fiavbc_sum_capture!(s::StandState, yr::Integer, cut::Bool, final::Bool)
    f = s.control.fvb
    f.sumdb == 0 && return
    s.control.fia_nvb || (errgro!(s, 52); return)                 # dbscarbbiosumry.f:30-33
    sf = s.control.ev_sumf; g = s.plot.gross_space
    v(k) = get(sf, k, 0f0)
    cur = Float64[Float64(v(:cuft_vol) / g), Float64(v(:merch_cuft_vol) / g), Float64(v(:saw_cuft_vol) / g)]
    for fld in FIAVBC_BIO_FIELDS
        push!(cur, Float64((v(fld) / g) / 2000f0))
    end
    rem = zeros(Float64, 11)
    if !final && cut                                               # ICYC ≤ NCYC; CUTS zeroed O*REM at entry otherwise
        rem[1] = Float64(v(:rem_cuft) / g); rem[2] = Float64(v(:rem_mcuft) / g); rem[3] = Float64(v(:rem_scuft) / g)
        for (k, fld) in enumerate(FIAVBC_BIO_FIELDS)
            rem[3 + k] = Float64((v(Symbol(:rem_, fld)) / g) / 2000f0)
        end
    end
    yr = Int(yr)
    ihrvc = rem[1] > 0.0 ? 1 : 0
    push!(f.sumrows, Any[yr, ihrvc, cur..., rem...])
    if ihrvc == 1
        push!(f.sumrows, Any[yr, 2, (max(0.0, cur[k] - rem[k]) for k in 1:11)..., zeros(Float64, 11)...])
    end
    return
end

# One FIAVBC tree-list row (dbs_fiavbc_trls.f:150-300; the cut/after-treatment writers bind the same columns):
# PtIndex … FoliCarb after CaseID/StandID. EstHt = (REAL(NORMHT)+5)/100 or 0 (not HT, unlike FVS_TreeList).
function _fiavbc_list_row(s::StandState, i::Int, year::Int, tid::AbstractString, tindex::Int, p::Float64, dp::Float64)
    t = s.trees; c = s.coef
    sp = Int(t.species[i]); pid = Int(t.plot_id[i])
    actpt = (1 <= pid <= length(s.control.ipvec)) ? Int(s.control.ipvec[pid]) : pid   # IPVEC(ITRE(I))
    estht = t.norm_ht[i] > 0 ? Float64((Float32(t.norm_ht[i]) + 5f0) / 100f0) : 0.0
    return Any[pid, actpt, year, tid, tindex, strip(c.code_alpha[sp]), strip(c.code_plants[sp]),
               _fiajsp3(c.code_fia[sp]), p, dp, Float64(t.dbh[i]), Float64(t.height[i]), estht,
               div(Int(t.trunc[i]) + 5, 100), Int(t.crown_pct[i]), Float64(t.cull[i]),
               Int(t.woodland_stems[i]), Int(t.decay_code[i]), Float64(t.carbon_frac[i]),
               Float64(t.cuft_vol[i]), Float64(t.merch_cuft_vol[i]), Float64(t.saw_cuft_vol[i]),
               (Float64(getfield(t, fld)[i]) for fld in FIAVBC_BIO_FIELDS)...]
end

"""
    fiavbc_trl_capture!(s, year, cycle)

DBS_FIAVBC_TRLS (fvs.f:339 at the inventory, :423 at every cycle end — whether or not a TREELIST is due): every live
record in species-major IND1 order, TPA = PROB/GROSPC, MortTPA = WK2/GROSPC (0 at ICYC 0), Year = IY(ICYC+1); at the
inventory also the input dead records IREC2..MAXTRE (TPA 0, MortTPA = the dead PROB/GROSPC, TreeId I8 ADJUSTL).
"""
function fiavbc_trl_capture!(s::StandState, year::Integer, cycle::Integer)
    f = s.control.fvb
    f.trldb == 0 && return
    s.control.fia_nvb || (errgro!(s, 52); return)                 # dbs_fiavbc_trls.f:52-55
    t = s.trees; g = s.plot.gross_space
    for i in _ind1_order(s)
        i = Int(i)
        push!(f.trlrows, _fiavbc_list_row(s, i, Int(year), _fvs_tree_id(t.tree_id[i]), i, Float64(t.tpa[i] / g),
                                          cycle > 0 ? Float64(t.mort_pa[i] / g) : 0.0))
    end
    if cycle == 0 && t.ndead > 0                                   # dbs_fiavbc_trls.f:306-440, ICYC = 0 only
        for i in (t.n + t.ndead):-1:(t.n + 1)                       # IREC2..MAXTRE = jl's dead partition reversed
            push!(f.trlrows, _fiavbc_list_row(s, i, Int(year), string(Int(t.tree_id[i])),
                                              variant_maxtre(s.variant) + 1 - (i - t.n), 0.0, Float64(t.tpa[i] / g)))
        end
    end
    return
end

"""
    fiavbc_cut_capture!(s, prob0, yr)

cuts.f:1739/1741 DBS_FIAVBC_CUTLST / DBS_FIAVBC_ATRTLS at every applied cut (no CUTLIST/ATRTLIST activity needed):
CutList rows for WK3 = PROB0 − PROB > 0 (TPA = WK3/GROSPC), ATRTList rows for PROB > 0 (TPA = PROB/GROSPC), both in
species-major IND1 order before TREDEL, MortTPA 0, Year = IY(ICYC), TreeId I8 right-justified (no ADJUSTL).
"""
function fiavbc_cut_capture!(s::StandState, prob0::AbstractVector{Float32}, yr::Integer)
    f = s.control.fvb
    t = s.trees; g = s.plot.gross_space
    tid(id) = id > 10000000 ? _fvs_tree_id(id) : lpad(string(Int(id)), 8)
    if f.cutdb != 0
        if !s.control.fia_nvb
            errgro!(s, 52)
        else
            for i in _ind1_order(s)
                i = Int(i)
                i <= length(prob0) || continue
                p = (prob0[i] - t.tpa[i]) / g
                p > 0f0 || continue
                push!(f.cutrows, _fiavbc_list_row(s, i, Int(yr), tid(t.tree_id[i]), i, Float64(p), 0.0))
            end
        end
    end
    if f.atrdb != 0
        if !s.control.fia_nvb
            errgro!(s, 52)
        else
            for i in _ind1_order(s)
                i = Int(i)
                p = t.tpa[i] / g
                p > 0f0 || continue
                push!(f.atrrows, _fiavbc_list_row(s, i, Int(yr), tid(t.tree_id[i]), i, Float64(p), 0.0))
            end
        end
    end
    return
end

const _FIAVBC_LIST_COLS = "(CaseID text not null,StandID text not null,PtIndex int null,ActPt int null,Year int null," *
    "TreeId text null,TreeIndex int null,SpeciesFVS text null,SpeciesPLANTS text null,SpeciesFIA text null," *
    "TPA real null,MortTPA real null,DBH real null,Ht real null,EstHt real null,TruncHt int null,PctCr int null," *
    "Cull real null,WdldStem int null,DecayCd int null,CarbFrac real null,TCuFt real null,MCuFt real null," *
    "SCuFt real null,AbvGrdBio real null,MerchBio real null,SawBio real null,FoliBio real null,AbvGrdCarb real null," *
    "MerchCarb real null,SawCarb real null,FoliCarb real null)"
const _FIAVBC_SUM_CREATE = "CREATE TABLE FVS_FIAVBC_Summary (CaseID text not null, StandID text not null, Year int, " *
    "RmvCode int, TCuFt real, MCuFt real, SCuFt real, AbvGrdBio real, MerchBio real, SawBio real, FoliBio real," *
    "AbvGrdCarb real, MerchCarb real, SawCarb real, FoliCarb real, RTCuFt real, RMCuFt real, RSCuFt real, " *
    "RAbvGrdBio real, RMerchBio real, RSawBio real, RFoliBio real,RAbvGrdCarb real, RMerchCarb real, RSawCarb real," *
    "RFoliCarb real)"

"""
    write_dbs_fiavbc!(dbpath, caseid, standid, s)

Write the collected FVS_FIAVBC_TreeList / _Summary / _CutList / _ATRTList rows (each table created on its first row,
in the DDL of its Fortran writer).
"""
function write_dbs_fiavbc!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString, s::StandState)
    f = s.control.fvb
    (isempty(f.trlrows) && isempty(f.sumrows) && isempty(f.cutrows) && isempty(f.atrrows)) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        for (tbl, rows) in (("FVS_FIAVBC_TreeList", f.trlrows), ("FVS_FIAVBC_Summary", f.sumrows),
                            ("FVS_FIAVBC_CutList", f.cutrows), ("FVS_FIAVBC_ATRTList", f.atrrows))
            isempty(rows) && continue
            ddl = tbl == "FVS_FIAVBC_Summary" ? _FIAVBC_SUM_CREATE : "CREATE TABLE $tbl " * _FIAVBC_LIST_COLS
            _ensure_table!(db, replace(ddl, "CREATE TABLE " => "CREATE TABLE IF NOT EXISTS "; count = 1))
            n = length(first(rows)) + 2
            stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", n), ",") * ")")
            for r in rows
                DBInterface.execute(stmt, (caseid, standid, r...))
            end
        end
    finally
        SQLite.close(db)
    end
    return dbpath
end

# estab.f:1216-1224 (and :1304-1312, :1395-1403; esuckr.f, ak/estab.f): a new record's NSVB biomass/carbon arrays are
# zeroed. VOLS ran before ESTAB, so a record established this cycle reports 0 until the next cycle's VOLS — and a reused
# slot (e.g. a cycle-0 dead record's) must not carry its prior occupant's values.
@inline function zero_fiavbc_bio!(t, n::Integer)
    @inbounds begin
        t.abvgrd_bio[n] = 0f0; t.abvgrd_carb[n] = 0f0; t.merch_bio[n] = 0f0; t.merch_carb[n] = 0f0
        t.cubsaw_bio[n] = 0f0; t.cubsaw_carb[n] = 0f0; t.foliage_bio[n] = 0f0; t.foliage_carb[n] = 0f0
        t.carbon_frac[n] = 0f0
    end
    return
end
