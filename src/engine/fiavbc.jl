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


"""
    kw_fiavbc!(s, rec)

FIAVBC (initre.f:6164-6315, option 147). The first card sets LFIANVB, zeroes the cubic form/defect models (CFLA0=0,
CFLA1=1, CFDEFT=0), sets METHC=10 for every species and zeroes the six cubic merch standards; every card resets
MRCHLMTS=0 / CFCTYPE='I', reads field 1 (0/1, else FVS42), refuses field 2 (FVS42), and sets fields 4-9 (DBHMIN,
TOPD, STMP, SCFMIND, SCFTOPD, SCFSTMP) for the field-3 species (SPDECD: species, group, or all).
"""
function kw_fiavbc!(s::StandState, rec::KeywordRecord)
    c = s.control; f = c.fvb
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
            ke(s, 14701, _a8(rec.name)); errgro!(s, 42)             # INVALID MERCHANTABILITY STANDARD ⇒ FIA
        end
    end
    rec.present[2] && (ke(s, 14702, _a8(rec.name)); errgro!(s, 42))
    ke(s, f.mrchlmts == 0 ? 14711 : 14712, _a8(rec.name))
    #                            # FIELD TWO HAS BEEN DISABLED
    isp = _spdecd_field(s, rec, 3)
    isp === nothing && return                                       # IS = -999 ⇒ GOTO 10
    pres(k) = length(rec.present) >= k && rec.present[k]
    vals = ntuple(k -> pres(k + 3) ? Float32(rec.values[k + 3]) : NaN32, 6)
    push!(f.merch_cards, (isp, vals))
    rpt_on(s) && _echo_fiavbc(s, rec, isp)
    return
end

"""
    fiavbc_merch!(s)

The cubic merch standards under FIAVBC: the FIAVBC zeroing (initre.f:6177-6185) then the cards' fields (in card order),
then initre.f:440-462 by the last card's field 1 (MRCHLMTS): 0 — for a species with an FIA code (or AK 'LS'), DBHMIN 5 /
TOPD 4 / STMP 1 / SCFSTMP 1 and SCFMIND 9 / SCFTOPD 7 (softwood, FIA < 300) or 11 / 9 (hardwood) wherever the standard
is still ≤ 0; 1 — SETCUBICDFLTS (`_setcubicdflts!`, the NFS defaults). The eastern SITSETs (SN/LS/NE/CS) then fill any
standard still ≤ 0 with their own default (`_init_merch_defaults!` left those in the arrays), those of CR, NC, OP, PN and WC all but
the stumps; the other western ones set the standards only in GRINIT, which FIAVBC zeroed, so a code-less species keeps 0.
"""
function fiavbc_merch!(s::StandState)
    c = s.control; f = c.fvb
    east = s.variant isa Southern || s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates
    arrs = (c.sp_dbh_min, c.sp_top_diam, c.sp_stump_ht, c.sp_scf_dbhmin, c.sp_scf_topd, c.sp_scf_stump)
    west = s.variant isa Union{CentralRockies,Klamath,Olympic,PacificNorthwest,WestCascades}      # SITSET fills all but the stumps
    nsp = length(c.sp_dbh_min)
    vals = [zeros(Float32, nsp) for _ in 1:6]                      # DBHMIN TOPD STMP SCFMIND SCFTOPD SCFSTMP
    for sp in 1:nsp
        for (isp, card) in f.merch_cards
            hit = isp == 0 || isp == sp ||
                  (isp < 0 && -isp <= length(c.sp_groups) && sp in c.sp_groups[-isp])
            hit || continue
            for k in 1:6; isnan(card[k]) || (vals[k][sp] = card[k]); end
        end
    end
    if f.mrchlmts == 1
        _setcubicdflts!(s, vals[1], vals[2], vals[3], vals[4], vals[5], vals[6])
    else
        for sp in 1:nsp
            ifia = sp <= length(s.coef.code_fia) ? _fiavbc_fia(s, sp; w = 3) : 0
            ls = s.variant isa SoutheastAlaska && sp <= length(s.coef.code_alpha) && strip(s.coef.code_alpha[sp]) == "LS"
            (ifia > 0 || ls) || continue
            z(k) = vals[k][sp] <= 0f0
            z(1) && (vals[1][sp] = 5f0); z(2) && (vals[2][sp] = 4f0)
            z(3) && (vals[3][sp] = 1f0); z(6) && (vals[6][sp] = 1f0)
            if ifia < 300
                z(4) && (vals[4][sp] = 9f0); z(5) && (vals[5][sp] = 7f0)
            else
                z(4) && (vals[4][sp] = 11f0); z(5) && (vals[5][sp] = 9f0)
            end
        end
    end
    for sp in 1:nsp, k in 1:6
        v = vals[k][sp]
        ((east || (west && k != 3 && k != 6)) && v <= 0f0) && (v = arrs[k][sp])   # SITSET's fill of a standard still ≤ 0 (variant default)
        arrs[k][sp] = v
    end
    return s
end

"""
    _setcubicdflts!(s, dm, td, st, sm, sd, ss)

SETCUBICDFLTS (vbase/setcubicdflts.f), called by initre.f:462 under FIAVBC field 1 = 1 (MRCHLMTS 1, the NFS merch
standards): per build, every cubic standard still ≤ 0 gets the variant's NFS default — DBHMIN `dm`, TOPD `td`, STMP `st`,
SCFMIND `sm`, SCFTOPD `sd`, SCFSTMP `ss` (in that statement order; OP's CASE DEFAULT sets species 11's DBHMIN = 6
unconditionally). BC and ON have no CASE (nothing is set).
"""
function _setcubicdflts!(s::StandState, dm, td, st, sm, sd, ss)
    v = s.variant; nsp = length(dm)
    z(x) = x <= 0f0
    east = v isa Southern || v isa Northeast || v isa CentralStates || v isa LakeStates
    ifor, kodist = east ? _east_merch_ifor(s) : (Int(s.plot.forest_idx), 0)
    # the shared "STMP/SCFSTMP 1, then DBHMIN/TOPD/SCFMIND/SCFTOPD" fill of the interior-west builds
    fill4!(j, a, b, c, d) = (z(dm[j]) && (dm[j] = a); z(td[j]) && (td[j] = b); z(sm[j]) && (sm[j] = c);
                             z(sd[j]) && (sd[j] = d))
    if v isa SoutheastAlaska
        kod = stand_kodfor(s)
        cat = 3
        for (k, c) in ((713, 1), (720, 2), (7400, 2), (7401, 2), (7402, 2), (7403, 2), (7404, 2), (7405, 2), (7406, 2),
                       (7407, 2), (7408, 2), (703, 3), (1005, 3), (8134, 3), (8135, 3), (8112, 3), (1004, 4))
            kod == k && (cat = c; break)
        end
        for j in 1:nsp
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            cat == 1 ? fill4!(j, 6f0, 4f0, 9f0, 6f0) : cat == 2 ? fill4!(j, 5f0, 4f0, 9f0, 6f0) :
                cat == 4 ? fill4!(j, 9f0, 6f0, 9f0, 6f0) : fill4!(j, 9f0, 7f0, 9f0, 7f0)
        end
    elseif v isa BlueMountains || v isa EastCascades || v isa EasternMontana || v isa InlandEmpire || v isa Kootenai
        # BM: DBHMIN(7)/SCFMIND(7) = 6, then STMP 1, DBHMIN 7, TOPD 4.5, SCFSTMP 1, SCFMIND 7, SCFTOPD 4.5 (EC/EM/IE/KT
        # the same values in another statement order — each test reads only its own array)
        z(dm[7]) && (dm[7] = 6f0); z(sm[7]) && (sm[7] = 6f0)
        for j in 1:nsp
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            fill4!(j, 7f0, 4.5f0, 7f0, 4.5f0)
        end
    elseif v isa CentralCalifornia || v isa OregonCoast
        z(dm[11]) && (dm[11] = 6f0); z(sm[11]) && (sm[11] = 6f0)
        for j in 1:nsp
            t6 = 6 <= ifor <= 10 ? 4.5f0 : 6f0
            z(td[j]) && (td[j] = t6); z(sd[j]) && (sd[j] = t6)
            z(st[j]) && (st[j] = 1f0); z(dm[j]) && (dm[j] = 7f0)
            z(ss[j]) && (ss[j] = 1f0); z(sm[j]) && (sm[j] = 7f0)
        end
    elseif v isa CentralIdaho || v isa Teton || v isa Utah
        z(dm[7]) && (dm[7] = 7f0); z(sm[7]) && (sm[7] = 7f0)
        for j in 1:nsp
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            fill4!(j, 8f0, 6f0, 8f0, 6f0)
        end
    elseif v isa CentralRockies
        imodty = Int(s.plot.model_type)
        (imodty <= 0 || imodty > 5) && (imodty = 1 <= ifor <= length(_CR_DEFMT) ? _CR_DEFMT[ifor] : imodty)
        s.plot.model_type = Int32(imodty)                              # setcubicdflts.f CASE("CR") sets IMODTY
        for j in 1:nsp
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            if imodty in (1, 2, 4, 5)
                (ifor >= 13 && z(sm[j])) && (sm[j] = 9f0)              # IGFOR = 13 (cr/blkdat.f:266)
                z(dm[j]) && (dm[j] = 5f0); z(td[j]) && (td[j] = 4f0)
                z(sd[j]) && (sd[j] = 6f0); z(sm[j]) && (sm[j] = 7f0)
            elseif imodty == 3
                fill4!(j, 9f0, 6f0, 9f0, 6f0)
            end
        end
    elseif v isa CentralStates
        for j in 1:nsp
            (j <= 7 || ifor == 1) && z(dm[j]) && (dm[j] = 5f0)
            (j > 7 && ifor == 2) && z(td[j]) && (td[j] = 5f0)
            (j == 1 && ifor == 1 && z(sm[j])) && (sm[j] = 6f0)
            (j > 7 && ifor != 1 && z(sm[j])) && (sm[j] = 11f0)
            (j == 1 && ifor == 1) && z(sd[j]) && (sd[j] = 5f0)
            (j > 7 && ifor != 1) && z(sd[j]) && (sd[j] = 9.6f0)
            z(st[j]) && (st[j] = 0.5f0); z(ss[j]) && (ss[j] = 1f0)
            z(dm[j]) && (dm[j] = 6f0); z(td[j]) && (td[j] = 4f0)
            z(sm[j]) && (sm[j] = 9f0); z(sd[j]) && (sd[j] = 7.6f0)
        end
    elseif v isa LakeStates
        for j in 1:nsp
            (((40 <= j <= 42) && ifor == 2) || (ifor == 6 && j > 14)) && z(dm[j]) && (dm[j] = 6f0)
            if j <= 14
                z(sm[j]) && (sm[j] = 9f0); z(sd[j]) && (sd[j] = 7.6f0)
            elseif ifor == 2
                if 40 <= j <= 42
                    z(sm[j]) && (sm[j] = 11f0); z(sd[j]) && (sd[j] = 9.6f0)
                end
                z(sm[j]) && (sm[j] = 9f0); z(sd[j]) && (sd[j] = 7.6f0)
            elseif ifor == 5
                (40 <= j <= 42) && z(sm[j]) && (sm[j] = 9f0)
                z(sm[j]) && (sm[j] = 11f0); z(sd[j]) && (sd[j] = 7.6f0)
            else
                z(sm[j]) && (sm[j] = 11f0); z(sd[j]) && (sd[j] = 9.6f0)
            end
            z(st[j]) && (st[j] = 0.5f0); z(ss[j]) && (ss[j] = 1f0)
            z(dm[j]) && (dm[j] = 5f0); z(td[j]) && (td[j] = 4f0)
        end
    elseif v isa Klamath
        for j in 1:nsp
            t = ifor == 4 ? 4.5f0 : (ifor == 5 || ifor == 7) ? 5f0 : 6f0
            z(td[j]) && (td[j] = t); z(sd[j]) && (sd[j] = t)
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            z(dm[j]) && (dm[j] = 9f0); z(sm[j]) && (sm[j] = 9f0)
        end
    elseif v isa Northeast
        for j in 1:nsp
            ((ifor == 1 || ifor == 3) && j > 25) && z(dm[j]) && (dm[j] = 6f0)
            (ifor == 4 && j > 25) && z(dm[j]) && (dm[j] = 8f0)
            (ifor == 3 && j > 25) && z(td[j]) && (td[j] = 5f0)
            z(td[j]) && (td[j] = 4f0)
            (j > 25 && z(sm[j])) && (sm[j] = 11f0)
            z(sm[j]) && (sm[j] = 9f0)
            j > 25 && z(sd[j]) && (sd[j] = 9.6f0)
            z(sd[j]) && (sd[j] = 7.6f0)
            z(st[j]) && (st[j] = 0.5f0); z(ss[j]) && (ss[j] = 1f0)
            z(dm[j]) && (dm[j] = 5f0)
        end
    elseif v isa Olympic || v isa PacificNorthwest
        for j in 1:nsp
            if 4 <= ifor <= 6
                z(td[j]) && (td[j] = 5f0); z(sd[j]) && (sd[j] = 5f0)
            else
                if j == 11
                    if v isa Olympic
                        dm[j] = 6f0                                    # OP: unconditional (setcubicdflts.f CASE("OP"))
                    else
                        z(dm[j]) && (dm[j] = 6f0)
                    end
                    z(sm[j]) && (sm[j] = 6f0)
                end
                z(td[j]) && (td[j] = 4.5f0); z(sd[j]) && (sd[j] = 4.5f0)
            end
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            z(dm[j]) && (dm[j] = 7f0); z(sm[j]) && (sm[j] = 7f0)
        end
    elseif v isa Southern
        iregn = (ifor == 14 || ifor == 15) ? 9 : Int(s.plot.user_forest_code) ÷ 10000   # ISEFOR = 0 only for IFOR 14/15
        for j in 1:nsp
            z(st[j]) && (st[j] = 0.5f0); z(ss[j]) && (ss[j] = 1f0)
            soft = j <= 17 || j == 88
            if iregn == 8
                if ifor == 11
                    z(td[j]) && (td[j] = 3.5f0)
                    if kodist == 3 || kodist == 10
                        z(dm[j]) && (dm[j] = soft ? 5.6f0 : 6f0)
                    else
                        z(dm[j]) && (dm[j] = 8f0)
                    end
                end
                z(td[j]) && (td[j] = 4f0)
                z(dm[j]) && (dm[j] = j in (7, 13, 39, 43, 44, 52, 53, 55, 63) ? 6f0 : 4f0)
                if soft
                    if ifor == 11
                        if kodist == 3 || kodist == 10
                            z(sm[j]) && (sm[j] = 11f0); z(sd[j]) && (sd[j] = 6.3f0)
                        elseif j in (2, 12, 15, 16, 17)
                            z(sm[j]) && (sm[j] = 12f0); z(sd[j]) && (sd[j] = 9f0)
                        else
                            z(sm[j]) && (sm[j] = 10f0); z(sd[j]) && (sd[j] = 6.3f0)
                        end
                    end
                    if ifor == 10 && j == 2
                        z(sm[j]) && (sm[j] = 9f0); z(sd[j]) && (sd[j] = 7f0)
                    end
                    z(sm[j]) && (sm[j] = 10f0); z(sd[j]) && (sd[j] = 7f0)
                else
                    if ifor == 11
                        if kodist == 3 || kodist == 10
                            z(sm[j]) && (sm[j] = 13f0); z(sd[j]) && (sd[j] = 8f0)
                        end
                        z(sm[j]) && (sm[j] = 15f0); z(sd[j]) && (sd[j] = 11f0)
                    end
                    z(sm[j]) && (sm[j] = 12f0); z(sd[j]) && (sd[j] = 9f0)
                end
            else
                if ifor == 15 && !soft
                    z(dm[j]) && (dm[j] = 6f0); z(td[j]) && (td[j] = 5f0)
                    z(sm[j]) && (sm[j] = 11f0); z(sd[j]) && (sd[j] = 9.6f0)
                else
                    z(dm[j]) && (dm[j] = 5f0); z(td[j]) && (td[j] = 4f0)
                end
                z(sm[j]) && (sm[j] = 9f0); z(sd[j]) && (sd[j] = 7.6f0)
            end
        end
    elseif v isa SouthCentralOregon
        for j in 1:nsp
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            z(dm[j]) && (dm[j] = 9f0); z(sm[j]) && (sm[j] = 9f0)
            t = (1 <= ifor <= 3 || ifor == 10) ? 4.5f0 : 6f0
            z(td[j]) && (td[j] = t); z(sd[j]) && (sd[j] = t)
        end
    elseif v isa WestCascades
        for j in 1:nsp
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            if 7 <= ifor <= 10
                fill4!(j, 7f0, 5f0, 7f0, 5f0)
            else
                if j == 11
                    z(dm[j]) && (dm[j] = 6f0); z(sm[j]) && (sm[j] = 6f0)
                end
                fill4!(j, 7f0, 4.5f0, 7f0, 4.5f0)
            end
        end
    elseif v isa WestSierra
        for j in 1:nsp
            z(st[j]) && (st[j] = 1f0); z(ss[j]) && (ss[j] = 1f0)
            fill4!(j, 7f0, 4.5f0, 10f0, 6f0)
        end
    end
    return
end

"""
    nvb_region_check!(s)

NVB_REGION_CHECK (fiavbc/nvb_region_check.f): the last digit of ECOREG becomes '0' and the string is cut after it; a
division outside the 19 NSVB divisions becomes '0000' with FVS43.
"""
# The division of a raw ECOREG and whether it is one of the 19.
function _nvb_division(ecoreg::AbstractString)
    e = rpad(ecoreg, 4)[1:4]
    i = something(findlast(ch -> '0' <= ch <= '9', e), 0)
    # I = 0 (no digit): `ECOREG(0:0) = '0'` stores one byte before ECOREG (outside it) and ECOREG(:0) is blank.
    e = i == 0 ? "" : e[1:i-1] * "0"
    ok = rstrip(e) in _NVB_DIVS
    return (ok ? rpad(e, 4) : "0000", ok)
end
const _NVB_DIVS = ("130", "210", "220", "230", "240", "250", "260", "310", "330", "340",
                   "M130", "M210", "M220", "M230", "M240", "M260", "M310", "M330", "M340")
function nvb_region_check!(s::StandState)
    s.plot.ecoregion, ok = _nvb_division(s.plot.ecoregion)
    ok || errgro!(s, 43)
    return s
end

"""
    nvbeqdef(s, spcd) -> String

NVBEQDEF (fiavbc/nvbeqdef.f): a non-woodland species gets 'NVB' // division (ADJUSTL(ECOREG), '0'-prefixed to 4) //
the FIA code (≥ 3 digits), with 'P' appended for SPCD 111/131 on division 0000/0230 when ISTDORG = 1. A woodland
species gets its DVE/CHO equation (FVS44 when ISTATE = 0).

Without FIAVBC the region check never runs, so ECOREG is the raw field (`231I`, `M332`, blank). NVBC reads VOLEQ(5:7) as an
integer when column 7 is not '0' (nsvb.f:72-78) and stock FVS stops there (exit 2) when it is none; only such a division is
first cut to one of the 19 (or '0000') as NVB_REGION_CHECK does — docs/patches/livecrash_nvbeqdef_raw_ecoreg.patch.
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
    div = _nvb_divsplit(s.plot.ecoregion)
    if div[4] != '0' && !_listread_int_ok(SubString(div, 2, 4))
        div = _nvb_divsplit(_nvb_division(s.plot.ecoregion)[1])
    end
    sid = string(spcd)
    while length(sid) < 3; sid = "0" * sid; end
    eq = "NVB" * div * sid
    ((div == "0000" || div == "0230") && (spcd == 111 || spcd == 131) && s.plot.stand_origin == 1) && (eq *= "P")
    return eq
end

# nvbeqdef.f DivSplit: ADJUSTL(ECOREG), '0'-prefixed below 4 characters.
function _nvb_divsplit(ecoreg::AbstractString)
    div = lstrip(rpad(ecoreg, 4)[1:4])
    length(rstrip(div)) < 4 && (div = "0" * rstrip(div))
    return rpad(div, 4)[1:4]
end
# Does the list-directed `READ(x,*) I` of a 3-character field succeed? A blank field is an end-of-file, a first item that is
# not an integer an error.
_listread_int_ok(x::AbstractString) = occursin(r"^ *([+-]?[0-9]+)?(?=[ ,;/]|$)", x) && !all(==(' '), x)

# The species code sitset.f hands NVBEQDEF: ak/sitset.f:320 LS ⇒ 94, so/sitset.f:346-347 curlleaf mountain-mahogany 478 ⇒
# 475 (equation only: NVEL still gets FIASPCD 478, and vols.f/fvsvol.f do not count 478 among the woodland species).
function _nvbeq_fia(s::StandState, sp::Integer)
    fia = _fiavbc_fia(s, sp)
    s.variant isa SoutheastAlaska && strip(s.coef.code_alpha[sp]) == "LS" && return 94
    s.variant isa SouthCentralOregon && fia == 478 && return 475
    return fia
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
    nvb_region_check!(s)
    nsp = nspecies(s.variant)
    f.nvbeq = fill("", length(c.sp_methc))
    for sp in 1:nsp
        f.nvbeq[sp] = nvbeqdef(s, _nvbeq_fia(s, sp))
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

# fvsvol.f:89-117 INTFOR: the forest number of KODFOR with the same remaps.
function _natcrs_intfor(s::StandState)
    kod = Int(stand_kodfor(s)); v = s.variant
    kod > 10000 && return kod ÷ 100 - (kod ÷ 10000) * 100
    (v isa PacificNorthwest || v isa Olympic) && kod ÷ 100 == 8 && return 9
    v isa Klamath && kod ÷ 100 == 8 && return 10
    v isa SouthCentralOregon && kod == 701 && return 5
    v isa SouthCentralOregon && kod == 799 && return 1
    return kod % 100
end
const _NO_ICR = Int32[]

"""
    jenkins_small!(drybio, spcd, dbh, live)

VOLINITNVB's Jenkins branch (volinit.f:780-805: DBH ≥ 0.1 with HTTOT, HT1PRD, HT2PRD and BRKHT all < 1) through JENKINS
(jenkins.f): DRYBIO(1) = ABT − foliage, (6) stem wood, (7) stem bark, (12) branches, (13) foliage (0 when dead),
(14) crown, (15) = DRYBIO(1)·CF. DBH < 5 books no stem (jenkins.f:141-146); DBH ≥ 5 splits the stem off by the Jenkins
ratios and takes the 1-ft RAILEVOL stump out of branches and crown (jenkins.f:88-95, :147-152).
"""
function jenkins_small!(drybio::AbstractVector{Float32}, spcd::Int, dbh::Float32, live::Char)
    fill!(drybio, 0f0)
    abt, fol, spcls, sp = _jenkins_abt_fol(spcd, dbh; full = true)
    kg2lb = 2.20462f0
    if dbh < 5f0
        wood = 0f0; bark = 0f0
        branches = abt - fol; crown = abt
    else
        stump = _jenkins_stump(sp, dbh) / kg2lb                      # jenkins.f:88-95 (lb → kg)
        dbhcm = 2.54f0 * dbh
        a0b, a1b, a0w, a1w = spcls == 0 ? (-2.0980f0, -1.1432f0, -0.3737f0, -1.8055f0) :
                                          (-2.0129f0, -1.6805f0, -0.3065f0, -5.4240f0)
        bark = abt * fexp(a0b + a1b / dbhcm)
        wood = abt * fexp(a0w + a1w / dbhcm)
        stmtot = wood + bark
        branches = abt - stmtot - fol - stump
        crown = abt - stmtot - stump
    end
    drybio[1] = abt * kg2lb - fol * kg2lb
    drybio[6] = wood * kg2lb
    drybio[7] = bark * kg2lb
    drybio[12] = branches * kg2lb
    drybio[13] = live == 'D' ? 0f0 : fol * kg2lb
    drybio[14] = crown * kg2lb
    _, _, _, cf = nsvb_refspc(spcd)
    drybio[15] = drybio[1] * cf
    return drybio
end

# STUMPCOEF (stump.f:19-170): Raile's stump taper coefficients (DOB_B, DIB_A, DIB_B) of the 23 listed species; any other
# species is mapped (linear SEARCH of the group lists — group 4 only over its first 34 entries, stump.f:93) to 261, 125,
# 090, 746, 317, 833 (groups 9 and 10), else 544.
const _STUMP_SPLIST = (129, 125, 105, 90, 94, 95, 12, 261, 241, 802, 833, 531, 371, 318, 317, 544, 543, 375, 743, 746,
                       950, 740, 970)
const _STUMP_DOB_B = Float32[.11694, .08091, .08076, .14525, .16903, .12147, .15359, .12667, .18850, .14872, .12798,
                             .15113, .15350, .12111, .11585, .12766, .17376, .11655, .06834, .09658, .14413, .17123, .16638]
const _STUMP_DIB_A = Float32[.91385, .90698, .90973, .94804, .95487, .94122, .93793, .91400, .94698, .91130, .92267,
                             .96731, .94423, .93818, .94181, .91979, .93502, .93763, .91625, .91882, .92442, .92736, .93257]
const _STUMP_DIB_B = Float32[.11182, .08469, .07926, .13722, .15664, .11781, .14553, .11975, .18702, .14907, .12506,
                             .14082, .14335, .11424, .10740, .12152, .17071, .10640, .06478, .08593, .14240, .17626, .15803]
const _STUMP_GRP123 = (10, 11, 12, 14, 15, 16, 17, 18, 19, 20, 21, 22, 40, 41, 42, 43, 50, 51, 52, 53, 54, 55, 56, 57, 64,
                       67, 68, 70, 71, 72, 73, 81, 200, 201, 202, 211, 212, 220, 221, 222, 223, 230, 231, 232, 240, 241,
                       242, 250, 251, 252, 260, 261, 262, 263, 264)
const _STUMP_GRP4 = (100, 101, 102, 103, 104, 105, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120,
                     121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 135, 136, 137, 139, 142, 144, 299)
const _STUMP_GRP5 = (90, 91, 92, 93, 94, 95, 96, 97, 98)
const _STUMP_GRP6 = (350, 351, 352, 353, 355, 740, 741, 742, 743, 744, 745, 746, 747, 748, 749, 752, 753, 920, 921, 922,
                     923, 924, 925, 926, 927, 928, 929)
const _STUMP_GRP7 = (310, 311, 312, 313, 315, 316, 317, 319, 320, 370, 371, 372, 373, 374, 375, 377, 378, 379)
const _STUMP_GRP9 = (314, 318, 400, 401, 402, 403, 404, 405, 406, 407, 408, 409, 410, 411, 412, 413, 531, 800, 801, 802,
                     804, 805, 806, 807, 808, 809, 811, 812, 813, 815, 816, 817, 818, 819, 820, 821, 822, 823, 824, 825,
                     826, 827, 828, 830, 831, 832, 833, 834, 835, 836, 837, 838, 839, 840, 841, 842, 844, 845, 851)
const _STUMP_GRP10 = (58, 59, 60, 61, 62, 63, 65, 66, 69, 106, 133, 134, 138, 140, 141, 143, 300, 303, 304, 321, 322, 363,
                      475, 523, 755, 756, 757, 758, 803, 810, 814, 829, 843, 846, 847, 867, 902, 990)
function _stumpcoef(spcd::Int)
    spn = spcd
    while true
        idx = findfirst(==(spn), _STUMP_SPLIST)
        idx === nothing || return (_STUMP_DOB_B[idx], _STUMP_DIB_A[idx], _STUMP_DIB_B[idx])
        spn = spn in _STUMP_GRP123 ? 261 : spn in _STUMP_GRP4[1:34] ? 125 : spn in _STUMP_GRP5 ? 90 :
              spn in _STUMP_GRP6 ? 746 : spn in _STUMP_GRP7 ? 317 : (spn in _STUMP_GRP9 || spn in _STUMP_GRP10) ? 833 : 544
    end
end

# JENKINS's 1-ft stump (jenkins.f:88-95): RAILEVOL (stump.f:178-196, HTUP = 1) inside/outside-bark cubic × WOODDEN's
# wood/bark densities (crzbiomass.f:161-182, WDBKWT columns 4/5), in lb.
function _jenkins_stump(spcd::Int, dbh::Float32)::Float32
    dobb, diba, dibb = _stumpcoef(spcd)
    htup = 1f0
    ab = diba - dibb
    volib = 0.0054541539f0 * dbh * dbh * (((ab * ab * htup + 11f0 * dibb * ab * flog(htup + 1f0)) -
             30.25f0 / (htup + 1f0) * (dibb * dibb)) -
            ((ab * ab * 0f0 + 11f0 * dibb * ab * flog(0f0 + 1f0)) - 30.25f0 / (0f0 + 1f0) * (dibb * dibb)))
    ob = 1f0 - dobb
    volob = 0.0054541539f0 * dbh * dbh * (((ob * ob * htup + 11f0 * dobb * ob * flog(htup + 1f0)) -
             30.25f0 / (htup + 1f0) * (dobb * dobb)) -
            (((htup - dobb) * (htup - dobb) * 0f0 + 11f0 * dobb * ob * flog(0f0 + 1f0)) - 30.25f0 / (0f0 + 1f0) * (dobb * dobb)))
    w, cnt999 = _nsvb_wdbkwt()
    done = _nsvb_wdbk_find(spcd, 1, length(w))
    done < 0 && (done = cnt999)
    wden = w[done][4]; bden = w[done][5]
    return volib * wden + (volob - volib) * bden
end

# JENKINS (jenkins.f:58-131) above-ground total ABT and foliage FOL (kg) from the species' WDBKWT group (binary search over
# all TOTSPC rows, CNT999 when absent; an SPCD < 10 is the group itself). FOL = ABT·EXP(A0F + A1F/DBHCM) does not involve
# the RAILEVOL stump, which only enters the stem/branch split for DBH ≥ 5.
function _jenkins_abt_fol(spcd::Int, dbh::Float32; full::Bool = false)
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
    return full ? (abt, fol, spcls, spcd) : (abt, fol)
end

"""
    fiavbc_natcrs_cf!(drybio, s, i, sp, d, h, tkill, live, iregn) -> (tcfv1, vol4, vol7, ht1prd, ht2prd, prod, iregn)

The CF section of NATCRS under LFIANVB (fvsvol.f:166-343): STUMP/TOPDIAM/PROD from the cubic (FIA) standards, BRKHT
for a live top-killed tree, CULL/DECAYCD passed, then VOLINITNVB (Jenkins when the tree is < 1 ft tall) → NVBC.
"""
function fiavbc_natcrs_cf!(drybio::AbstractVector{Float32}, s::StandState, i::Int, sp::Int, d::Float32, h::Float32,
                           tkill::Bool, live::Char, iregn::Int; logs = nothing)
    t = s.trees
    brkht = (tkill && live == 'L') ? Float32(t.trunc[i]) / 100f0 : 0f0
    # The crown ratio only matters behind a broken top (NVB_BrchRem): ICR as UPDATE's VOLS finds it, before CROWN.
    icr = Int(t.crown_pct[i])
    if brkht > 0f0
        oc = s.variant isa OregonCoast && s.calib.oc_cr0_cycle == s.control.cycle
        icr = _orgv_vols_icr(t, i, s.fire === nothing ? _NO_ICR : s.fire.crown_bypass, oc ? s.calib.oc_cr0 : _NO_ICR)
    end
    return _fiavbc_natcrs_cf!(drybio, s, sp, d, h, brkht, live, iregn, Float32(icr), t.cull[i],
                              Int(t.decay_code[i]), Int(t.woodland_stems[i]); logs = logs)
end

# NATCRS's CF section for explicit tree attributes (the vols.f record above, or an FFE FMSVOL/FMSVL2 call, which passes
# CRATIO = CWN, RCULL = DECAY = WDSTMS = 0 and a BRKHT only for a live top-killed stem — fmsvol.f:61-96).
function _fiavbc_natcrs_cf!(drybio::AbstractVector{Float32}, s::StandState, sp::Int, d::Float32, h::Float32,
                            brkht::Float32, live::Char, iregn::Int, cr::Float32, cull::Float32, decay::Int, stems::Int;
                            logs = nothing)
    c = s.control
    logs === nothing || empty!(logs)                                  # fvsvol.f:220-232 zeroes LOGDIA/LOGVOL
    stump = c.sp_stump_ht[sp]; topdiam = c.sp_top_diam[sp]; mtops = c.sp_top_diam[sp]; prod = "02"
    if d >= c.sp_scf_dbhmin[sp]
        stump = c.sp_scf_stump[sp]; topdiam = c.sp_scf_topd[sp]; prod = "01"
    end
    fia = _fiavbc_fia(s, sp)
    wdl = fia in _FIAVBC_WOODLAND
    prov() = _nvb_ecoprov(iregn, _natcrs_intfor(s), s.variant isa Southern ? Int(stand_kodfor(s)) % 100 : 1)
    if wdl                                                            # fvsvol.f:120-136: IFC = WDSTMS, IREGN by ISTATE
        st = Int(s.plot.state)
        st == 4 ? (iregn = 3) : (st == 16 || st == 32) ? (iregn = 4) : st == 6 ? (iregn = 5) :
            (st == 41 || st == 53) ? (iregn = 6) : nothing
    end
    fia == 204 && (fia = 202)
    fia == 2042 && (fia = 42); fia == 2098 && (fia = 98); fia == 2242 && (fia = 242); fia == 2263 && (fia = 263)
    if d >= 0.1f0 && h < 1f0 && brkht < 1f0                          # volinit.f:780 Jenkins branch
        jenkins_small!(drybio, fia, d, live)
        return (0f0, 0f0, 0f0, 0f0, 0f0, prod, iregn)
    end
    eq = c.fvb.nvbeq[sp]
    if wdl                                                            # volinit.f:823-900 (cruise eq ≠ NVB)
        v1, v4, v7 = _fiavbc_woodland!(drybio, eq, iregn, fia, d, h, topdiam, prod, brkht, live, cr, cull, decay, stems,
                                        brkht > 0f0 ? prov() : 0)
        return (v1, v4, v7, 0f0, 0f0, prod, iregn)
    elseif !startswith(eq, "NVB")                                     # volinit.f:905-1046 (SO's 478 on 200DVEW475)
        v1, v4, v7 = _fiavbc_cruise_eq!(drybio, eq, iregn, fia, d, h, topdiam, mtops, stump, prod, brkht, live, cr, cull,
                                        decay, Int(nvel_formclass(s, sp, d)), c.cf_cruise_type[1], prov())
        return (v1, v4, v7, 0f0, 0f0, prod, iregn)
    end
    v1, v4, v7, ht1, ht2 = nvbc_fia!(drybio, eq, iregn, d, h, topdiam, mtops, stump, prod, brkht, live, cr, cull, decay, fia;
                                     ctype = c.cf_cruise_type[1], logs = logs, prov = brkht > 0f0 ? prov() : 0)   # fvsvol.f:238 CTYPE = CFCTYPE
    return (v1, v4, v7, ht1, ht2, prod, iregn)
end

"""
    fiavbc_fmsvol(s, sp, d, h) -> (tcf, mcf, scf)

FFE's FMSVOL / FMSVL2 under LFIANVB: FIAVBC sets METHC = 10 for every species (initre.f:6179), so fire/base/fmsvol.f
:118-123 calls NATCRS with IT = −1, RCULL = DECAY = WDSTMS = 0 and — since every live call passes XHT = −1
(fmdout.f:227, fmscut.f, fmevmon.f, fmcfmd.f) — no BRKHT: the NSVB TVOL(1)/(4)/(7) of an intact stem at (D, H). IT ≤ 0
skips the CF section's region-8 10-ft rule (fvsvol.f:331), but the BF section's (fvsvol.f:488-491, D ≥ BFMIND) still
zeroes TVOL(4) when the R8 Clark board HT1PRD < 10. Returns NATCRS's TCF (≥ 0), MCF = TVOL(4)+TVOL(7) (D ≥ DBHMIN, ≥ 0)
and SCF = TVOL(4) (D ≥ SCFMIND); the caller applies CFTOPK and the MAX(X, ·) tail.
"""
function fiavbc_fmsvol(s::StandState, sp::Int, d::Float32, h::Float32)
    c = s.control
    isempty(c.fvb.nvbeq) && fiavbc_sitset!(s)
    (h <= 0f0 || d <= 0f0) && return (0f0, 0f0, 0f0)
    bio = zeros(Float32, 15)
    v1, v4, v7, _, _, _, itr = _fiavbc_natcrs_cf!(bio, s, sp, d, h, 0f0, 'D', _natcrs_iregn(s), 0f0, 0f0, 0, 0)
    if itr == 8 && d >= c.sp_bf_dbhmin[sp]
        kod = Int(s.plot.user_forest_code)
        ifs = (kod ÷ 100) - (kod ÷ 10000) * 100; idist = kod - (kod ÷ 100) * 100
        bfeq = isempty(c.sp_bf_vol_eq) ? s.species.vol_eq : c.sp_bf_vol_eq
        bht1 = 0f0                                                         # a blank VEQNNB (BFVOLUME's method): no board call result
        lv_veqnnb_blank(s, sp) || ((_, bht1, _) = _R8CLARK_VOL(bfeq[sp], d, h, c.sp_bf_topd[sp], c.sp_top_diam[sp], c.sp_bf_stump[sp], "01";
                                  intl_bf = ifs in (8, 9, 10) || (ifs == 12 && idist != 2), spflg = false))
        bht1 < 10f0 && (v4 = 0f0)
    end
    tcf = max(v1, 0f0)
    mcf = d >= c.sp_dbh_min[sp] ? max(v4 + v7, 0f0) : 0f0
    scf = d >= c.sp_scf_dbhmin[sp] ? v4 : 0f0
    return (tcf, mcf, scf)
end

# ---- woodland species (VOLINITNVB's non-NVB branch, volinit.f:823-900) ------------------------------------------------
# NVBEQDEF gives the 16 woodland species a Chojnacky/DVE cruise equation (all are Jenkins group 10, so NVB_DefaultEq
# fails ⇒ the woodland block): VOLINIT on that equation, then WOODLAND_BIO (fia_rm.f) on its VOL(1) — or CV15·WDSG in
# regions 5/6 — Jenkins foliage on the DRC, the cull / dead-decay density adjustments, cull on VOL(1)/VOL(4).

# CHOJNACKY15_30 (fia_vol_r234.for:16-88) through FIAVOLUME (fia_volinit.for:285-287, :341): wood+bark to a 1.5" top
# (VOL(1)) and, for MTOPP > 1.5, to a 3" top (VOL(4)). `nothing` = ERRFLG 6 (species without coefficients).
function _fiavbc_chojnacky15_30(voleq::AbstractString, drc::Float32, httot::Float32, mtopp::Float32)
    drc < 3f0 && return (0.1f0, 0f0)                                  # :26-29 small tree (VOL(1) = 0.1, rest 0)
    x = (drc * drc * httot) / 1000f0
    spn = something(tryparse(Int, voleq[8:10]), 0)
    mtopp < 1.5f0 && (mtopp = 1.5f0)
    mtopp > 1.5f0 && (mtopp = 3f0)
    v1(b0, b1, b2, x) = b0 + b1 * x + b2 * (x * x)                    # statement function V1 (X**2 = X·X)
    v2(b0, b1, b2, x0, x) = b0 + b1 * x + b2 * (3f0 * (x0 * x0) - (2f0 * ((x0 * x0) * x0)) / x)
    b = spn == 63 || spn == 66 ? (0.0255f0, 1.7479f0, 0.1994f0, 4.0021f0) :
        spn == 65 || spn == 69 ? (-0.0192f0, 2.1297f0, 0.1100f0, 2.5757f0) :
        spn == 106 ? (-0.0594f0, 2.6358f0, 0.3248f0, 2.0773f0) : nothing
    b === nothing && return nothing
    cv15 = x <= b[4] ? v1(b[1], b[2], b[3], x) : v2(b[1], b[2], b[3], b[4], x)
    vol4 = cv15
    if mtopp == 3f0
        b3 = spn == 63 || spn == 66 ? (-0.0601f0, 1.3846f0, 0.1566f0, 5.2101f0) :
             spn == 65 || spn == 69 ? (-0.1063f0, 1.4373f0, 0.1324f0, 4.0243f0) :
                                      (-0.1231f0, 2.0741f0, 0.1831f0, 3.5503f0)
        vol4 = x <= b3[4] ? v1(b3[1], b3[2], b3[3], x) : v2(b3[1], b3[2], b3[3], b3[4], x)
    end
    return (cv15 == 0f0 ? vol4 : cv15, vol4)                          # FIAVOLUME: VOL(1)=0 ⇒ VOL(4)+VOL(7)+VOL(15)
end

# VOLINIT for a woodland cruise equation (CTYPE 'I', DRCOB 0, FCLASS = WDLDSTEM): 'R..CHO' ⇒ the FIA branch
# (volinit.f:200-219, returns before the tail); 'nnnDVE' ⇒ DVEST (dvest.f: region 2 R2OLDV, 3 R3D2HV with UNIT 1/3 by
# PROD, 4 R4D2H) then the VOLINIT tail (volinit.f:560-640: R2 MTOPP 0.1 ⇒ VOL(4) = VOL(1); VOL(1) < 0 ⇒ 0).
# Returns (ok, VOL(1), VOL(4), VOL(7)); ok = false is an ERRFLAG (VOLINITNVB then returns with everything 0).
function _fiavbc_woodland_volinit(eq::AbstractString, iregn::Int, d::Float32, h::Float32, mtopp::Float32,
                                  prod::AbstractString, stems::Int)
    d < 1f0 && return (false, 0f0, 0f0, 0f0)                          # volinit.f:168-171 DBHOB<1 .AND. DRCOB<1 ⇒ ERRFLAG 3
    if eq[1] == 'R'
        mtopp == 0f0 && (mtopp = 6f0)
        eq[4:6] == "CHO" || error("FIAVBC: no woodland FIA equation has the number $eq")
        r = _fiavbc_chojnacky15_30(eq, d > 0f0 ? d : 0f0, h, mtopp)   # IF(DRCOB.EQ.0.AND.DBHOB.GT.0) DRCOB = DBHOB
        r === nothing && return (false, 0f0, 0f0, 0f0)
        return (true, r[1], r[2], 0f0)
    end
    eq[4:6] == "DVE" || error("FIAVBC: no woodland equation has the number $eq")
    if eq[1] == '2'                                                   # R2OLDV (r2oldv.f:38-46)
        (d <= 0f0 || h <= 0f0) && return (false, 0f0, 0f0, 0f0)
        v = cr_dve_vol(eq, d, h; fclass = stems)
        v1, v4, v7 = v[1], v[4], v[7]
    elseif eq[1] == '3'                                               # R3D2HV, UNIT 1 for PROD '01'
        v = cr_dve_vol(eq, d, h; unt = prod == "01" ? 1 : 3, fclass = stems)
        v1, v4, v7 = v[1], v[4], v[7]
    elseif eq[1] == '4'                                               # R4D2H (r4d2h.f:28-35)
        (d <= 0f0 || h <= 0f0) && return (false, 0f0, 0f0, 0f0)
        v1 = r4d2h_vol1(eq, d, h; mstem = stems == 1 ? 1 : 0); v4 = v1; v7 = 0f0
    else
        error("FIAVBC: no woodland equation has the number $eq")
    end
    v7 < 0f0 && (v7 = 0f0)
    (iregn == 2 && mtopp == 0.1f0 && v1 > 0f0) && (v4 = v1)
    v1 < 0f0 && (v1 = 0f0)
    return (true, v1, v4, v7)
end

const _WDL_SPLIST = (57, 63, 65, 69, 106, 310, 475, 755, 756, 757, 758, 810, 814)
const _WDL_SG = (0.533f0, 0.517f0, 0.523f0, 0.558f0, 0.496f0, 0.65f0, 0.7f0, 0.69f0, 0.69f0, 0.69f0, 0.69f0,
                 0.567f0, 0.634f0)

# CHO_WDBK_1530 (fia_rm.f:163-200): wood + bark biomass to a 3" branch top from the 1.5"-top volume CV15. DSH**p of a
# non-positive DSH is a NaN in gfortran (powf) and is kept as such.
function _cho_wdbk_1530(spn::Int, drc::Float32, ht::Float32, cv15::Float32, stems::Int, sg::Float32)
    vr = 0f0
    if spn == 106
        if stems <= 1
            dsh = -0.03f0 + 0.9826f0 * drc - 0.20f0
            vr = 1f0 - (0.27612f0 * fpow(1.5f0, 0.67360f0)) / fpow(dsh, 0.21114f0)
        else
            dsh = -0.30f0 + 0.9826f0 * drc
            vr = 1f0 - (0.66949f0 * fpow(1.5f0, 0.62895f0)) / fpow(dsh, 0.44205f0)
        end
    elseif spn == 57 || spn == 63 || spn == 65 || spn == 69
        if stems <= 1
            dsh = -0.77f0 + 0.9603f0 * drc + 0.22f0
            vr = 1f0 - (0.44761f0 * fpow(1.5f0, 0.65698f0)) / fpow(dsh, 0.38835f0)
        else
            dsh = -0.77f0 + 0.9603f0 * drc
            vr = 1f0 - (0.82565f0 * fpow(1.5f0, 0.59404f0)) / fpow(dsh, 0.45831f0)
        end
    end
    cv3 = spn in (57, 63, 65, 69, 106) ? cv15 * vr : spn == 475 ? 0.00356f0 * fpow(drc, 2.920f0) : cv15
    (drc >= 1f0 && drc < 5f0 && spn != 475) && (cv3 = ((0.25f0 * 0.005454f0) * (drc * drc)) * ht)
    return (sg * cv3) * 62.4f0
end

# WOODLAND_BIO (fia_rm.f:203-300). Returns ERRFLG (6 = species not in SPLIST; DRYBIO untouched).
function _woodland_bio!(drybio::AbstractVector{Float32}, spcd::Int, drc::Float32, tht::Float32, stems::Int,
                        cv15::Float32)
    spn = spcd
    if 57 <= spn <= 66 && spn != 63 && spn != 65
        spn = 57
    elseif 133 <= spn <= 143
        spn = 106
    elseif spn == 303 || spn == 304 || spn == 363
        spn = 757
    elseif spn == 321 || spn == 322
        spn = 310
    elseif spn == 522 || spn == 7532
        spn = 475
    elseif 523 <= spn <= 758
        spn = 757
    elseif spn == 803 || 829 <= spn <= 867
        spn = 810
    end
    k = findfirst(==(spn), _WDL_SPLIST)                               # SEARCH (stump.f:248, linear)
    k === nothing && return 6
    spsg = _WDL_SG[k]
    drybio[2] = (cv15 * spsg) * 62.4f0
    bio3 = _cho_wdbk_1530(spn, drc, tht, cv15, stems, spsg)
    drybio[6] = bio3
    bio3_m = bio3 / 2.2046f0
    if bio3 <= 0f0
        wt_fol = 0f0; wt_bra = 0f0
    elseif spn >= 300
        wt_fol = fpow(10f0, (-0.5655f0 + 0.8382f0 * log10f(bio3)) + (-0.0094f0 * tht))
        wt_bra = fpow(10f0, (0.3036f0 + 0.7752f0 * log10f(bio3)) + (-0.0049f0 * tht))
    else
        wt_fol_m = if spn == 106
            bio3_m <= 468.028f0 ? fexp(1.0254f0 + 0.559f0 * flog(bio3_m)) :
                                  fexp(1.0254f0 + 0.559f0 * ((1f0 + flog(468.028f0)) - 468.028f0 / bio3_m))
        else
            bio3_m <= 150f0 ? fexp(1.2867f0 + 0.649f0 * flog(bio3_m)) :
                              fexp(1.2867f0 + 0.649f0 * ((1f0 + flog(150f0)) - 150f0 / bio3_m))
        end
        wt_fol = wt_fol_m * 2.2046f0
        wt_bra = wt_fol * 0.75f0
        wt_fol = wt_fol * 0.25f0
    end
    drybio[12] = wt_bra; drybio[13] = wt_fol
    drybio[1] = drybio[2] + drybio[12]
    return 0
end

# volinit.f:823-900 for a woodland species. Returns NATCRS's TVOL(1), TVOL(4), TVOL(7) after the cull adjustment.
function _fiavbc_woodland!(drybio::AbstractVector{Float32}, eq::AbstractString, iregn::Int, fia::Int, d::Float32,
                           h::Float32, mtopp::Float32, prod::AbstractString, brkht::Float32, live::Char, cr::Float32,
                           cull::Float32, decaycd::Int, stems::Int, prov::Int)
    fill!(drybio, 0f0)
    ok, v1, v4, v7 = _fiavbc_woodland_volinit(eq, iregn, d, h, mtopp, prod, stems)
    ok || return (0f0, 0f0, 0f0)                                      # volinit.f:836 IF(ERRFLAG.GT.0) RETURN
    drc = d >= 0.1f0 ? d : 0f0                                        # DRCOB = 0 from NATCRS ⇒ DBHOB
    sfthrd, _, wdsg, cf = nsvb_refspc(fia)
    cv15 = v1                                                         # CULLMSTOP = 0 (CLMSTOP, fvsvol.f:67)
    if iregn == 5 || iregn == 6
        drybio[1] = cv15 * wdsg
    else
        _woodland_bio!(drybio, fia, drc, h, stems, cv15)
    end
    _, fol = _jenkins_abt_fol(fia, drc)
    foliage = live == 'D' ? 0f0 : fol * 2.20462f0
    if brkht > 0f0 && brkht < h
        (live == 'L' && cr == 0f0) && (cr = 1f0)
        foliage = foliage * _nsvb_brchrem(brkht, h, cr, prov, fia)
    end
    drybio[15] = drybio[1] * cf
    v1 = v1 * (1f0 - (cull + 0f0) / 100f0)
    v4 = v4 * (1f0 - (cull + 0f0) / 100f0)
    if live == 'L' && cull > 0f0
        decayprop = fia >= 300 ? 0.54f0 : 0.92f0
        drybio .*= 1f0 - cull / 100f0 * (1f0 - decayprop)
    elseif live == 'D'
        denprop, deadcf = _nsvb_decay_denprop(sfthrd, decaycd == 0 ? 3 : decaycd, 1f0, 0f0)
        drybio .*= denprop
        drybio[15] = drybio[1] * deadcf
    end
    drybio[13] = foliage
    return (v1, v4, v7)
end

# GetRegnWF (nsvb.f:1514-1573) for a species without a row in SPREGNDFTWF: the reference green weight factor, and the
# regional average for a dead tree. Second value: the reference dry weight factor.
function _regn_wf(regn::Int, spcd::Int, live::Char)
    w, cnt999 = _nsvb_wdbkwt()
    done = spcd > 999 ? _nsvb_wdbk_find(spcd, cnt999 + 1, length(w)) : _nsvb_wdbk_find(spcd, 1, cnt999)
    r = done > 0 ? w[done] : w[cnt999]
    grn = r[9] == 0f0 ? w[cnt999][9] : r[9]
    dry = r[10] == 0f0 ? w[cnt999][10] : r[10]
    live == 'L' && return grn, dry
    k = regn == 1 ? 0.6749f0 : regn == 2 ? 0.6381f0 : regn == 4 ? 0.6113f0 : regn == 5 ? 0.8254f0 :
        regn == 7 ? 0.7951f0 : 0.7036f0
    return grn * k, dry
end

# VOLINITNVB with a cruise equation for a species that has a default NSVB one (volinit.f:905-1046): the volumes are the cruise
# equation's (no cull), the biomass NVBC's on NVB_DefaultEq's equation, scaled by green weight (Vfactor) and with the
# sawlog/topwood components redistributed over VOL(4)/VOL(7). FIAVBC reaches it only through so/sitset.f:347: species 478,
# which has no regional weight factor.
function _fiavbc_cruise_eq!(drybio::AbstractVector{Float32}, eq::AbstractString, iregn::Int, fia::Int, d::Float32, h::Float32,
                            mtopp::Float32, mtops::Float32, stump::Float32, prod::AbstractString, brkht::Float32,
                            live::Char, cr::Float32, cull::Float32, decaycd::Int, ifc::Int, ctype::Char, prov::Int)
    fill!(drybio, 0f0)
    fia == 478 || error("FIAVBC: cruise equation $eq for species $fia, which so/sitset.f:347 sets for 478 only")
    ok, v1, v4, v7 = _fiavbc_woodland_volinit(eq, iregn, d, h, mtopp, prod, ifc)
    ok || return (0f0, 0f0, 0f0)                                      # volinit.f:836 IF(ERRFLAG.GT.0) RETURN
    p10 = prov ÷ 10 * 10                                              # NVB_DefaultEq (nsvb.f:1392-1450)
    nvbeq = "NVB" * (p10 > 999 ? "M" : "0") * lpad(p10 % 1000, 3, '0') * lpad(fia, 3, '0')
    nvbc_fia!(drybio, nvbeq, iregn, d, h, mtopp, mtops, stump, prod, brkht, live, cr, cull, decaycd, fia;
              ctype = ctype == 'I' ? 'I' : 'B', prov = prov)
    wf, spdry = _regn_wf(iregn, fia, live)
    grn1 = 0f0                                                        # GRNBIO/DRYBIO = 1+MC (nsvb.f:603-614)
    if drybio[1] != 0f0
        _, spgrpcd, wdsg, _ = nsvb_refspc(fia)
        vtotib, _ = nsvb_eqvw("s1_ib", rpad(nvbeq, 11), d, h, spgrpcd, wdsg)
        drywf = (drybio[2] + drybio[3]) / vtotib
        drywf < 10f0 && (drywf = spdry)
        grn1 = 1f0 + (wf - drywf) / drywf
    end
    g(k) = drybio[k] * grn1
    wtprim = v4 * wf; wttw = v7 * wf                                  # volinit.f:965-988 (WF2 = WF: no regional row)
    wtmerch = wtprim + wttw
    rprim = wtmerch > 0f0 ? wtprim / wtmerch : 1f0
    wtm = g(6) + g(7)
    wttw > 0f0 && (wtm = wtm + g(8) + g(9))
    vfactor = 1f0; rwood = 1f0
    if wtm > 0f0 && wtmerch > 0f0
        vfactor = wtmerch / wtm
        rwood = (g(6) + g(8)) / wtm
    end
    vfactor <= 0f0 && (vfactor = 1f0)
    for k in 1:15; drybio[k] = drybio[k] * vfactor; end
    wtmdry = drybio[6] + drybio[7]                                    # volinit.f:1000-1032
    wttw > 0f0 && (wtmdry = wtmdry + drybio[8] + drybio[9])
    if v4 > 0f0
        drybio[6] = rprim * wtmdry * rwood
        drybio[7] = rprim * wtmdry * (1f0 - rwood)
    else
        drybio[6] = 0f0; drybio[7] = 0f0
    end
    if v7 > 0f0
        drybio[8] = (1f0 - rprim) * wtmdry * rwood
        drybio[9] = (1f0 - rprim) * wtmdry * (1f0 - rwood)
    else
        if drybio[8] > 0f0 || drybio[9] > 0f0                         # GRNBIO(8)/(9) > 0
            drybio[10] = drybio[10] + drybio[8]
            drybio[11] = drybio[11] + drybio[9]
        end
        drybio[8] = 0f0; drybio[9] = 0f0
    end
    drybio[2] = drybio[4] + drybio[6] + drybio[8] + drybio[10]
    drybio[3] = drybio[5] + drybio[7] + drybio[9] + drybio[11]
    drybio[1] = drybio[2] + drybio[3] + drybio[12]
    drybio[14] = drybio[12] + drybio[10] + drybio[11]
    return (v1, v4, v7)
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
    ifiasp in _FIAVBC_WOODLAND && return true                 # vols.f:250-258: MCFV = SCFV = merch/sawlog bio = 0
    if d >= c.sp_dbh_min[sp]
        t.merch_bio[i] = bio[6] + bio[8]
        t.merch_carb[i] = t.merch_bio[i] * f.carbfactor
    end
    if d >= c.sp_scf_dbhmin[sp]
        t.cubsaw_bio[i] = bio[6]
        t.cubsaw_carb[i] = t.cubsaw_bio[i] * f.carbfactor
    end
    return false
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
    c.fvb.nvols += 1
    fiavbc_sitset!(s)
    c.merch_init || init_merch_standards!(s)
    if s.variant isa Southern && !(s.plot.forest_idx == 14 || s.plot.forest_idx == 15)
        return _fiavbc_sn!(s)
    end
    # ECON (ie/vols.f:342-348, :433): the cubic ECVOL takes the NSVB call's logs (CFLDIA/CFLVOL, fvsvol.f:313) when the
    # final SCFV (east) / MCFV (west) > 0, the board ECVOL the variant BF call's (BFLDIA/BFLVOL) when BFV > 0. The kernel
    # below books its own logs on its own volumes; `snap` lets the override undo those.
    ecl = econ_log_capture(s)
    snap = ecl === nothing ? nothing : (copy(ecl.tree_logs_bf), copy(ecl.tree_logs_ft3))
    if s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates || s.variant isa Southern
        # Region-9 Clark builds (NE/CS/LS, SN on IFOR 14/15): compute_volumes_ne! already makes the separate board call
        # (BFPFLG = 0, forced under FIAVBC) on the board standards, so it runs on the stand's own standards.
        _fiavbc_kernel_bf!(s; board_specs = false)
        return _fiavbc_override!(s; east = true, ecl = ecl, snap = snap)
    end
    if s.variant isa OregonCoast || s.variant isa Olympic
        # organon/vols.f:180-238: under ORGVOLS the ORGANON VOLCAL branch runs first and jumps to 200 — no NATCRS, no
        # biomass/carbon assignment (the FIAVBC arrays keep their values).
        s.control.lorgvols && return compute_volumes_orgvols!(s)
        scfv0 = copy(s.trees.saw_cuft_vol)          # organon/vols.f never assigns SCFV(I) = SCF (ie/vols.f:207-208 does)
        _fiavbc_kernel_bf!(s)
        return _fiavbc_override!(s; east = false, ecl = ecl, snap = snap, scfv0 = scfv0)
    end
    _fiavbc_kernel_bf!(s)                           # board feet (+ BFTOPK) and HT2TD(·,1) from the variant's BF call
    return _fiavbc_override!(s; east = false, ecl = ecl, snap = snap)
end

# ECVOL for a kernel build's record i under LFIANVB: restore what the slot held before the kernel's own ECVOL calls (FVS
# makes neither), then the cubic ECVOL on the NSVB logs when `cub` (final SCFV east / MCFV west) > 0; the kernel's board
# logs stand only when the final BFV > 0 (vols.f:433).
function _fiavbc_ecvol!(ecl, snap, i::Int, bf::Float32, cub::Float32, lft)
    (ecl === nothing || i > ecl.log_nlive) && return
    o = get(snap[2], i, nothing)
    o === nothing ? delete!(ecl.tree_logs_ft3, i) : (ecl.tree_logs_ft3[i] = o)
    if !(bf > 0f0)
        ob = get(snap[1], i, nothing)
        ob === nothing ? delete!(ecl.tree_logs_bf, i) : (ecl.tree_logs_bf[i] = ob)
    end
    cub > 0f0 && (ecl.tree_logs_ft3[i] = copy(lft))
    return
end

# MTOPS of NATCRS's board call: TOPD (fvsvol.f:191), lowered to the sawlog top if the cubic call ran on that (nsvb.f:200).
# Only an NSVB board equation reads it (the topwood logs of a tree without a sawlog count as board feet).
function bf_call_mtops(c, sp::Int, d::Float32)::Float32
    c.fvb.raw_bf || return c.sp_top_diam[sp]
    m = c.fvb.bf_mtops[sp]
    return d >= c.sp_scf_dbhmin[sp] ? min(m, c.sp_scf_topd[sp]) : m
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
        c.fvb.raw_bf = true; c.fvb.bf_mtops = topd
        fill!(s.scratch.lv_vmax, 0f0)
        _compute_volumes_kernel!(s)
        board_specs && natcrs_any(s) && natcrs_west!(s, econ_log_capture(s))      # METHB 9 and VOLEQNUM's board numbers
    finally
        c.fvb.raw_bf = false
        c.sp_top_diam .= topd; c.sp_stump_ht .= stmp
        c.sp_bf_defect .= bdef; c.sp_bf_form0 .= bf0; c.sp_bf_form1 .= bf1; t.defect[1:m] .= dsv
    end
    return s
end

# The board method of BFVOLUME that is not NVEL's (legacy_vol.jl), behind the board gate (ie/vols.f:361-365).
_fiavbc_board(s::StandState, sp::Int, d::Float32, h::Float32) =
    west_bf_ok(s.control, sp, d) ? bfvol_legacy(s, sp, d, h) : 0f0

# The common per-tree tail for the kernel builds: NVBC cubic + merch height + biomass, then the vols.f defect block.
# `scfv0` (OC/OP, organon/vols.f): SCFV(I) keeps the value it held before VOLS (the cubic section never assigns it),
# MCFV takes no cubic defect under LFIANVB (:452), SCFV the board defect unconditionally (:537/:540).
# (`CUBSAW_CARB = 0` without a subscript, :357: docs/patches/organon_cubsaw_carb_subscript.patch.)
function _fiavbc_override!(s::StandState; east::Bool, ecl = nothing, snap = nothing, scfv0 = nothing)
    t = s.trees; c = s.control
    organon = scfv0 !== nothing
    iregn = _natcrs_iregn(s)
    bio = zeros(Float32, 15)
    lft = ecl === nothing ? nothing : NTuple{2,Float32}[]
    lbv = any(!iszero, c.sp_bf_defect) || any(!iszero, c.sp_bf_form0) || any(!=(1f0), c.sp_bf_form1)
    lv = lv_any(s); mst = west_merch(c)
    @inbounds for i in 1:(t.n + t.ndead)
        !(t.tpa[i] > 0f0) && continue                         # vols.f:130 IF(P.LE.0.0) GO TO 200 (IREC2 dead too)
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        live = (i > t.n || t.mort_code[i] >= 6) ? 'D' : 'L'
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        v1, v4, v7, ht1, ht2, prod, itr = fiavbc_natcrs_cf!(bio, s, i, sp, d, h, tkill, live, iregn; logs = lft)
        if d >= c.sp_dbh_min[sp]
            t.merch_top_cf[i] = max(ht1, ht2)
            (itr == 8 && prod == "01" && ht1 < 10f0) && (v4 = 0f0)
        else
            t.merch_top_cf[i] = 0f0
        end
        tcf = max(v1, 0f0)
        bf = t.bdft_vol[i]
        lvb = lv && lv_board_legacy(s, sp)
        if lvb                                                # BFVOL; NATCRS made its board call before it, on a blank VEQNNB: all 0
            blank = lv_veqnnb_blank(s, sp)
            if blank
                t.merch_top_bf[i] = 0f0
                itr == 8 && d >= c.sp_bf_dbhmin[sp] && (v4 = 0f0)
            end
            bf = _fiavbc_board(s, sp, d, h)
            bfmax = blank || s.scratch.lv_vmax[i] <= 0f0 ? tcf : s.scratch.lv_vmax[i]
            if tkill && bf > 0f0 && bfmax > 0f0
                bf = bftopk(mst, sp, d, h, bf, bfmax, t.vol_bark[i] > 0f0 ? t.vol_bark[i] : variant_bratio(s, sp, d, h), Int(t.trunc[i]))
            end
        end
        mcf = d >= c.sp_dbh_min[sp] ? max(v4 + v7, 0f0) : 0f0
        scf = d >= c.sp_scf_dbhmin[sp] ? v4 : 0f0
        organon && (scf = scfv0[i])
        _fiavbc_store_bio!(s, i, sp, d, live, bio) && (mcf = 0f0; scf = 0f0)
        # ie/vols.f:351-363 (organon/vols.f:473-477): D < BFMIND or D ≤ BFTOPD ⇒ label 100 (BFV = the board call's
        # BBFV, which NATCRS computes only for D ≥ BFMIND, fvsvol.f:355) when SCFV > 0, else label 150 (BFV = 0).
        # Reached with BFMIND ≤ D ≤ BFTOPD via BFVOLUME (test/fixtures/fiavbc/ie_bft); the IE kernel hands the
        # ungated board here (`raw_bf`), the other kernels their own (gated) one.
        if !east && (d < c.sp_bf_dbhmin[sp] || d <= c.sp_bf_topd[sp]) && !(scf > 0f0)
            bf = 0f0
        end
        mcf, bf = _fiavbc_defect!(s, i, sp, d, tcf, mcf, scf, bf, east, lbv; organon = organon)
        ecl === nothing || _fiavbc_ecvol!(ecl, snap, i, bf, east ? scf : mcf, lft)
        ecl === nothing || !lvb || i > ecl.log_nlive || !(bf > 0f0) || (ecl.tree_logs_bf[i] = NTuple{2,Float32}[])
    end
    return s
end

# ie/vols.f:291-461 under LFIANVB: ICDF from the input DEFECT digits (CFDEFT/CFLA are zeroed by FIAVBC, so the curve
# and the form model add nothing); the board IBDF (input, BFDEFT curve, BFLA form) cuts BFV only (vols.f:424/427).
@inline function _fiavbc_defect!(s::StandState, i::Int, sp::Int, d::Float32, tcf::Float32, mcf::Float32,
                                 scf::Float32, bf::Float32, east::Bool, lbv::Bool; organon::Bool = false)
    t = s.trees; c = s.control
    dp = Int(t.defect[i])
    icdf = clamp(dp ÷ 1000000, 0, 99)
    if east
        pulpv = icdf < 99 ? (mcf - scf) * _defect_keep(icdf) : 0f0
    elseif organon
        icdf < 99 || (mcf = 0f0)                                 # organon/vols.f:451-455: IF(.NOT.LFIANVB) MCFV·keep
    else
        mcf = icdf < 99 ? mcf * _defect_keep(icdf) : 0f0
    end
    ibdf = dp ÷ 10000 - (dp ÷ 1000000) * 100
    (lbv && bf > 0f0) && (ibdf = _defect_pct(ibdf, bf, d, sp, c.sp_bf_defect, c.sp_bf_form0, c.sp_bf_form1))
    bf = ibdf < 99 ? bf * _defect_keep(ibdf) : 0f0
    organon && (scf = ibdf < 99 ? scf * _defect_keep(ibdf) : 0f0)   # organon/vols.f:537/:540 (no LFIANVB guard)
    bf < 0f0 && (bf = 0f0)
    east && (mcf = pulpv + scf)
    t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = mcf; t.saw_cuft_vol[i] = scf; t.bdft_vol[i] = bf
    t.defect[i] = _defect_pack(dp, icdf, ibdf)
    return (mcf, bf)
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
    merch = west_merch(c); lv = lv_any(s)
    lbv = any(!iszero, c.sp_bf_defect) || any(!iszero, c.sp_bf_form0) || any(!=(1f0), c.sp_bf_form1)
    bio = zeros(Float32, 15)
    vbbuf = Vector{Float32}(undef, 15); logbuf = Vector{Float32}(undef, 40)
    ecl = econ_log_capture(s)                       # ie/vols.f:346 (SCFV > 0) / :433 (BFV > 0) ECVOL
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    @inbounds for i in 1:(t.n + t.ndead)
        !(t.tpa[i] > 0f0) && continue
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        live = (i > t.n || t.mort_code[i] >= 6) ? 'D' : 'L'
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        lvb = lv && lv_board_legacy(s, sp); intl9 = c.sp_methb[sp] == 9
        lbf, lft = econ_log_bufs(ecl)
        v1, v4, v7, ht1, ht2, prod, itr = fiavbc_natcrs_cf!(bio, s, i, sp, d, h, tkill, live, iregn; logs = lft)
        if d >= c.sp_dbh_min[sp]
            t.merch_top_cf[i] = max(ht1, ht2)                              # fvsvol.f:337 HT2TD(IT,2)
            (itr == 8 && prod == "01" && ht1 < 10f0) && (v4 = 0f0)        # fvsvol.f:342-345
        end
        tcf = max(v1, 0f0)
        bfmax = 0f0; bbfv = 0f0
        if d >= bfmin[sp] && lvb && lv_veqnnb_blank(s, sp)                 # the same on a blank VEQNNB: all 0
            t.merch_top_bf[i] = 0f0
            itr == 8 && (v4 = 0f0)
        elseif d >= bfmin[sp]                                              # fvsvol.f:356 BF section (BFPFLG = 0)
            vb, bht1, _ = _R8CLARK_VOL(bfeq[sp], d, h, bftop[sp], c.sp_top_diam[sp], bfstm[sp], "01";
                                        log_dib = lbf, intl_bf = _r8_intl || intl9, spflg = false, buf = vbbuf, logbuf = logbuf)
            t.merch_top_bf[i] = bht1 >= (8f0 + _R8_MRULES_TRIM) + bfstm[sp] ? bht1 : 0f0   # HT2TD(IT,1) = HT1PRD
            bfmax = vb[1]; bbfv = vb[10]
            if itr == 8 && bht1 < 10f0                                     # fvsvol.f:504-507
                v4 = 0f0; intl9 || (bbfv = 0f0)                            # TVOL(2), not TVOL(10)
            end
        end
        bfmax == 0f0 && (bfmax = tcf)                                      # IF(BFMAX.EQ.0) BFMAX=VMAX
        mcf = d >= c.sp_dbh_min[sp] ? max(v4 + v7, 0f0) : 0f0
        scf = d >= c.sp_scf_dbhmin[sp] ? v4 : 0f0
        bbfv < 0f0 && (bbfv = 0f0)
        _fiavbc_store_bio!(s, i, sp, d, live, bio) && (mcf = 0f0; scf = 0f0)
        # ie/vols.f:351-363: D < BFMIND or D ≤ BFTOPD ⇒ label 100 (BFV = BBFV) when SCFV > 0, else 150 (BFV = 0)
        bf = 0f0
        if !((d < bfmin[sp] || d <= bftop[sp]) && scf <= 0f0)
            bf = lvb ? _fiavbc_board(s, sp, d, h) : bbfv
            lvb && lbf !== nothing && empty!(lbf)
            if tkill && bfmax > 0f0                                        # vols.f:383 BFTOPK
                bark = t.vol_bark[i] > 0f0 ? t.vol_bark[i] : bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)
                bf = bftopk(merch, sp, d, h, bf, bfmax, bark, Int(t.trunc[i]))
            end
        end
        _, bf = _fiavbc_defect!(s, i, sp, d, tcf, mcf, scf, bf, true, lbv)
        econ_log_store!(ecl, i, bf, scf, lbf, lft)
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
# collected in Control.fvb and appended at those call points by dbs_write! (io/dbs_output.jl).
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
    s.control.fia_nvb || (rpt_quiet(() -> errgro!(s, 52), s); return)       # dbscarbbiosumry.f:30-33; the report has it after DISPLY (mr_fiavbc_warn!)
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
    push!(f.called, :fiavbc_trl)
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
            push!(f.called, :fiavbc_cut)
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
            push!(f.called, :fiavbc_atr)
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
    write_dbs_fiavbc!(dbpath, caseid, standid, tbl, rows)

Append `rows` to one of FVS_FIAVBC_TreeList / _Summary / _CutList / _ATRTList (created with the first call of its Fortran
writer, trees or not, in that writer's DDL). Each is written when FVS calls its writer (dbs_write!: DBS_FIAVBC_TRLS fvs.f:339/423, DBS_FIAVBC_CUTLST/
ATRTLS cuts.f:1739/1741, DBSCARBBIOSUMRY disply.f:428).
"""
function write_dbs_fiavbc!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString,
                           tbl::AbstractString, rows::AbstractVector; called::Bool = false)
    isempty(rows) && !called && return dbpath
    db = _dbs_out_db(dbpath)
    try
        ddl = tbl == "FVS_FIAVBC_Summary" ? _FIAVBC_SUM_CREATE : "CREATE TABLE $tbl " * _FIAVBC_LIST_COLS
        _ensure_table!(db, replace(ddl, "CREATE TABLE " => "CREATE TABLE IF NOT EXISTS "; count = 1))
        isempty(rows) && return dbpath
        n = length(first(rows)) + 2
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", n), ",") * ")")
        for r in rows
            DBInterface.execute(stmt, (caseid, standid, r...))
        end
    finally
        _dbs_close(db)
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
