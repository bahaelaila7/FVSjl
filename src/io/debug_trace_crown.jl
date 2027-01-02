# DEBUG trace of crown.f and dubscr.f, all variants.
#
# FVSjl walks the records of a crown update in its own order; the lines of a record are put aside and written in Fortran's order
# (species, IND1 in the species) behind the head line of the species. The hooks in the variants' crown.jl only pass values on.

const _CRV_SLASH = Union{EasternMontana,InlandEmpire,Teton,Utah,WestSierra}          # FORMATs that begin with a blank line
const _CRV_BA = Union{InlandEmpire,EasternMontana,Kootenai,BritishColumbia}          # the BA, CCF equation (XCRCON, DCRCON)
const _CRV_SDI = Union{SoutheastAlaska,CentralCalifornia,Klamath,OregonCoast,Olympic,PacificNorthwest,WestCascades,WestSierra}  # XMAXPT, ZRD

const _F_CR9001 = "' IN CROWN 9001 ISPC,SDIAC,ORMSQD,RELSDI,ACRNEW,A,B,"
_f_cr9001(::Union{Olympic,PacificNorthwest,SouthCentralOregon,WestCascades}) = "($(_F_CR9001)C,SDIDEF = '/1X,I5,F8.2,F8.4,F8.2,F8.2,4F10.4)"
_f_cr9001(::Union{CentralCalifornia,Klamath,OregonCoast}) = "($_F_CR9001       C,SDIDEF = ',/,' ',I5,F8.2,F8.4,F8.2,F8.2,4F10.4)"
_f_cr9001(::BlueMountains) = "(/' IN CROWN 9001 WRITE ISPC,SDIAC,ORMSQD,RELSDI,ACRNEW,A,B,C,SDIDEF = ',/,' ',I5,F8.2,F8.4,F8.2,F8.2,4F10.4)"
_f_cr9001(::CentralIdaho) = "($(_F_CR9001)C,BA,BAMAX,SDIDEF = '/1X,I5,F8.2,F8.4,F8.2,F8.2,6F10.4)"
_f_cr9001(::Union{EastCascades,WestSierra}) = "(' IN CROWN 9001 WRITE ISPC,SDIAC,ORMSQD,RELSDI,ACRNEW,A,B, C,SDIDEF = ',/1X,I5,F8.2,F8.4,F8.2,F8.2,4F10.4)"
_f_cr9001(::Southern) = "($(_F_CR9001)C,SDIDEF,IMCREQ = '/1X,I5,F8.2,F8.4,F8.2,F8.2,4F10.4,I10)"
_f_cr9001(::Union{Teton,Utah,EasternMontana,InlandEmpire}) =
    "(/' IN CROWN 9001 WRITE ISPC,SDIAC,ORMSQD,RELSDI,ACRNEW,A,B C,SDIDEF = ',/,1X,I5,F8.2,F8.4,F8.2,F8.2,4F10.4)"

# C0, C1, WEIBA, WEIBB0, WEIBB1, WEIBC0, WEIBC1 of a species and the lower limit of B
_cr_wb(v, k, sd) = _cr_wb(v, k)
_cr_wb(::WestCascades, k, sd) = (j = Int(sd[:crown_imap][k]); (WC_CRC0[j], WC_CRC1[j], WC_WEIBA[j], WC_WEIBB0[j], WC_WEIBB1[j], WC_WEIBC0[j], WC_WEIBC1[j], 3f0))
_cr_wb(::PacificNorthwest, k, sd) = (j = Int(sd[:crown_imap][k]); (PN_CRC0[j], PN_CRC1[j], PN_WEIBA[j], PN_WEIBB0[j], PN_WEIBB1[j], PN_WEIBC0[j], PN_WEIBC1[j], 3f0))
_cr_wb(::Olympic, k) = (j = OP_CROWN_IMAP[k]; (OP_CRC0[j], OP_CRC1[j], OP_WEIBA[j], OP_WEIBB0[j], OP_WEIBB1[j], OP_WEIBC0[j], OP_WEIBC1[j], 3f0))
_cr_wb(::CentralCalifornia, k) = (j = CA_CROWN_IMAP[k]; (CA_CRC0[j], CA_CRC1[j], CA_WEIBA[j], CA_WEIBB0[j], CA_WEIBB1[j], CA_WEIBC0[j], CA_WEIBC1[j], 3f0))
_cr_wb(::OregonCoast, k) = (j = OC_CROWN_IMAP[k]; (OC_CRC0[j], OC_CRC1[j], OC_WEIBA[j], OC_WEIBB0[j], OC_WEIBB1[j], OC_WEIBC0[j], OC_WEIBC1[j], 3f0))
_cr_wb(::Klamath, k) = k > length(NC_CRC0) ? (0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 3f0) :
    (NC_CRC0[k], NC_CRC1[k], 0f0, NC_WEIBB0[k], NC_WEIBB1[k], NC_WEIBC0[k], NC_WEIBC1[k], 3f0)
_cr_wb(::SouthCentralOregon, k) = (SO_CROWN_C0[k], SO_CROWN_C1[k], SO_CROWN_WEIBA[k], SO_CROWN_WEIBB0[k], SO_CROWN_WEIBB1[k], SO_CROWN_WEIBC0[k], SO_CROWN_WEIBC1[k], 3f0)
_cr_wb(::EastCascades, k) = (EC_CROWN_C0[k], EC_CROWN_C1[k], EC_CROWN_WEIBA[k], EC_CROWN_WEIBB0[k], EC_CROWN_WEIBB1[k], EC_CROWN_WEIBC0[k], EC_CROWN_WEIBC1[k], 3f0)
_cr_wb(::WestSierra, k) = (WS_CROWN_C0[k], WS_CROWN_C1[k], WS_CROWN_WEIBA[k], WS_CROWN_WEIBB0[k], WS_CROWN_WEIBB1[k], WS_CROWN_WEIBC0[k], WS_CROWN_WEIBC1[k], 3f0)
_cr_wb(::BlueMountains, k) = (BM_CRC0[k], BM_CRC1[k], BM_WEIBA[k], BM_WEIBB0[k], BM_WEIBB1[k], BM_WEIBC0[k], BM_WEIBC1[k], k in (6, 12, 15) ? 1f0 : 3f0)
_cr_wb(::Teton, k) = (TT_CRC0[k], TT_CRC1[k], TT_WEIBA[k], TT_WEIBB0[k], TT_WEIBB1[k], TT_WEIBC0[k], TT_WEIBC1[k], k == 10 ? 3f0 : 1f0)
_cr_wb(::Utah, k) = (UT_CRC0[k], UT_CRC1[k], UT_WEIBA[k], UT_WEIBB0[k], UT_WEIBB1[k], UT_WEIBC0[k], UT_WEIBC1[k], 1f0)
_cr_wb(::CentralIdaho, k) = (CI_CRC0[k], CI_CRC1[k], CI_WEIBA[k], CI_WEIBB0[k], CI_WEIBB1[k], CI_WEIBC0[k], 0f0, k in 11:17 || k == 19 ? 1f0 : 3f0)
_cr_wb(::InlandEmpire, k) = (IE_CRC0[k], IE_CRC1[k], IE_WEIBA[k], IE_WEIBB0[k], IE_WEIBB1[k], IE_WEIBC0[k], IE_WEIBC1[k], 1f0)
_cr_wb(::EasternMontana, k) = (EM_CR_C0[k], EM_CR_C1[k], EM_CR_WEIBA[k], EM_CR_WEIBB0[k], EM_CR_WEIBB1[k], EM_CR_WEIBC0[k], EM_CR_WEIBC1[k], 1f0)

"RELSDI, ACRNEW, A, B, C of species `sp` (crown.f DO 70)."
function _cr_acrnew(s, v, sp::Int, sdiac::Float32)
    p = s.plot; def = p.sp_sdi_def[sp]; r = def > 0f0 ? sdiac / def : 1f0
    (v isa CentralIdaho && !(sp in 11:16)) && (r = p.basal_area / s.control.sdical_bamax)
    if v isa Teton && sp == 10
        bm = s.control.ba_max > 0f0 ? s.control.ba_max : s.control.sdical_bamax
        bm > 0f0 && (r = p.basal_area / bm)
    end
    r > 1.5f0 && (r = 1.5f0)
    ((v isa Teton && sp == 17) || (v isa Utah && (sp == 5 || sp == 23))) && r > 1f0 && (r = 1f0)
    c0, c1, a, b0, b1, w0, w1, lo = _cr_wb(v, sp, s.coef.species)
    ac = c0 + c1 * r * 100f0
    return r, ac, a, max(b0 + b1 * ac, lo), max(w0 + w1 * ac, 2f0)
end

"The lines ahead of the trees of a species."
function _dbg_crown_species!(s, v, sp::Int, sdiac::Float32, lstart::Bool)
    p = s.plot; def = p.sp_sdi_def[sp]; om = p.old_qmd; m = dbg_saved(s)
    if v isa _CRV_BA
        ni = v isa InlandEmpire ? (sp <= 12 || sp == 14 || sp == 23) : v isa EasternMontana ? sp == 5 : true
        if ni || v isa EasternMontana                       # ie leaves the values of the last species of that kind
            m[:xcrcon], m[:dcrcon] = ni ? _dbg_xcrcon(s, v, sp, lstart) : (0f0, 0f0)
        end
        rpt(s, "(' SPECIES: ',I2,' - XCRCON = ',F10.3,', DCRCON = ',F10.3)", sp, get(m, :xcrcon, 0f0)::Float32, get(m, :dcrcon, 0f0)::Float32)
        v isa Union{Kootenai,BritishColumbia} && return
    end
    if v isa SoutheastAlaska
        return rpt(s, "(' IN CROWN 9001 ISPC,B1,B2,B3,B4 = ',/1X,I5,5F10.4)", sp, AK_CRINT[sp], AK_CRHDR[sp], AK_CRRD[sp], AK_CRDQMD[sp])
    elseif v isa Southern
        k = s.scratch; sd = s.coef.species; r = def > 0f0 ? sdiac / def * 10f0 : 6f0; r = clamp(r, 1f0, 12f0)
        return rpt(s, _f_cr9001(v), sp, sdiac, om, r, _sn_acrnew(s, sp, r), k.crown_aw[sp], k.crown_bw[sp], k.crown_cw[sp], def, Int(sd[:mcr_eqn][sp]))
    elseif v isa Union{CentralRockies,CentralStates,LakeStates,Northeast,Ontario}
        return
    end
    r, ac, a, b, c = _cr_acrnew(s, v, sp, sdiac)
    v isa CentralIdaho ? rpt(s, _f_cr9001(v), sp, sdiac, om, r, ac, a, b, c, p.basal_area, s.control.sdical_bamax, def) :
                         rpt(s, _f_cr9001(v), sp, sdiac, om, r, ac, a, b, c, def)
    return
end

"ACRNEW of sn/crown.f; without a RELSDI the species' own."
function _sn_acrnew(s, sp::Int, r::Float32)
    if isnan(r)
        d = s.plot.sp_sdi_def[sp]; r = d > 0f0 ? (dbg_saved(s)[:crow_arg][1]::Float32) / d * 10f0 : 6f0; r = clamp(r, 1f0, 12f0)
    end
    sd = s.coef.species; k = Int(sd[:mcr_eqn][sp]); a = sd[:mcr_a][sp]; b = sd[:mcr_b][sp]; c = sd[:mcr_c][sp]
    return k == 1 ? fexp(a + b * flog(r) + c * r) : k == 2 ? fexp(a + b * flog(r)) : k == 3 ? a + c * r :
           k == 4 ? a + sd[:mcr_b2][sp] * log10f(r) : k == 5 ? r / (a * r + sd[:mcr_b3][sp]) : 0f0
end
"The density of the record's point in ak/crown.f."
function dbg_crown_ak!(s, i, prd, ba, tpa, qmd, zrd, xm)
    dbg(s, "CROWN") || return
    t = s.trees
    rptl(s, "IN CROWN", " ISPC=", t.species[i], " IITRE=", t.plot_id[i], " D=", t.dbh[i], " H=", t.height[i], " PRD=", prd, " BAPLT=", ba,
         " TPAPLT=", tpa, " QMDPLT=", qmd, " ZRD=", zrd, " XMAXPT=", xm)
    return
end

"XCRCON, DCRCON of the exponential crown equation (ie, em, kt, bc)."
function _dbg_xcrcon(s, v, sp::Int, lstart::Bool)
    p = s.plot; ba = p.basal_area; rel = p.relative_density; oba = p.old_ba; rdm1 = p.relative_density_prev
    if rdm1 < 100f0; oba = ba; rdm1 = rel; end
    if v isa BritishColumbia && !bc_lv2atv(bc_stand_zone(s)[1])
        k = bc_crcons!(s)
        return k[1][sp] + k[6][sp] * flog(max(0.01f0, rel)), lstart ? 0f0 : k[1][sp] + k[6][sp] * flog(max(0.01f0, rdm1))
    end
    it = con_itype(p); it = 1 <= it <= 30 ? it : 1
    con, b = v isa InlandEmpire ? (ie_crcon(it, sp), view(IE_CRPARM, sp, :)) :
             v isa EasternMontana ? (EM_CRHAB[clamp(EM_CR_MAPHAB[it], 1, 14)], view(EM_CRPARM, :)) :
             v isa Kootenai ? (KT_CRHAB[sp, clamp(Int(KT_CR_MAPHAB[it, sp]), 1, 14)], view(KT_CRPARM, sp, :)) :
             (BC_CR_CRHAB[sp][BC_CROWN_MAPHAB[sp][bc_v2_bec!(s).bc_itype]], view(BC_CR_PARM[sp], :))
    x = con + b[1] * ba + b[2] * ba * ba + b[3] * _dbg_alog(ba) + b[4] * rel + b[5] * rel * rel + b[6] * _dbg_alog(rel)
    lstart && return x, 0f0
    x1 = oba > 0f0 ? flog(oba) : 0f0; x2 = rdm1 > 0f0 ? flog(rdm1) : 0f0
    return x, con + b[1] * oba + b[2] * oba * oba + b[3] * x1 + b[4] * rdm1 + b[5] * rdm1 * rdm1 + b[6] * x2
end
_dbg_alog(x::Float32) = x > 0f0 ? flog(x) : x == 0f0 ? -Inf32 : NaN32

"CROWN up to DO 70. `dub`: LSTART. The lines of the records follow with `dbg_crow!`; `dbg_crown_end!` writes them."
function dbg_crown!(s, sdiac::Float32, lstart::Bool)
    dbg_any(s) || return
    v = s.variant; t = s.trees; p = s.plot; ic = dbg_icyc(s); D = dbg(s, "CROWN"); m = dbg_saved(s); n = t.n
    dead = lstart && t.ndead > 0
    m[:crow] = nothing; m[:crow_arg] = (sdiac, lstart)
    if D
        v isa Union{CentralRockies,Klamath} ? rpt(s, "(' ENTERING SUBROUTINE CROWN CYCLE =',I5)", ic) :
        (v isa _CRV_BA && !(v isa EasternMontana)) || rpt(s, "(' ENTERING SUBROUTINE CROWN  CYCLE =',I5)", ic)
        si = p.sp_site_index
        k = v isa CentralIdaho ? (13, 11) : v isa InlandEmpire ? (18, 13) : (0, 0)
        k[1] > 0 && rptl(s, " SITEAS,RMAIAS,SITELM,RMAILM= ", si[k[1]], min(_adjmai(746, si[k[1]], 10f0), 128f0), si[k[2]], min(_adjmai(101, si[k[2]], 10f0), 128f0))
        v isa _CRV_BA && rpt(s, "(' IN CROWN, BA=',F7.3,'  RELDEN=',F7.3,'  RELDM1=',F7.3)", p.basal_area, p.relative_density, lstart ? s.calib.cratet_reldm1 : p.relative_density_prev)
    end
    v isa CentralRockies && dbg_badist!(s, "CROWN", lstart && length(s.calib.cratet_wk3) == n ? s.calib.cratet_wk3 : t.dbh)
    v isa _CRV_SDI && dbg_point_sdi!(s; dead = dead)
    (n <= 0 || !any(i -> t.tpa[i] > 0f0, 1:n)) && return
    ms = nspecies(v); y = current_cycle_year(s)
    if D
        v isa Kootenai && _dbg_kt_crnmult!(s, y)
        cm = Float32[crn_mult_band(s.control, j, y; lstart = lstart)[1] for j in 1:ms]
        rpt(s, v isa SoutheastAlaska ? "(/' IN CROWN 9024 ICYC,CRNMLT= ',I5/((1X,23F6.2)/))" : "(/' IN CROWN 9024 ICYC,CRNMLT= ',I5/((1X,11F6.2)/))", ic, cm...)
        if !(v isa Union{CentralRockies,CentralStates,LakeStates,Northeast,Ontario,Kootenai,BritishColumbia})
            r = Int[Int(x) for x in crown_isort(s; lstart = lstart)][1:n]; ind = zeros(Int, n)
            for i in 1:n; ind[n - r[i] + 1] = i; end
            rpt(s, "(' IN CROWN 7900 ITRN,IND =',I6,/,86(1X,32I4,/))", n, ind...)
            rpt(s, "(' IN CROWN 7900 ITRN,ISORT =',I6,/,86(1X,32I4,/))", n, r...)
        end
    end
    m[:crow] = DbgRows(_mrep(s).out, [IOBuffer() for _ in 1:n])
    m[:crow_neg] = nothing
    return
end
"kt/crown.f:165, :195"
function _dbg_kt_crnmult!(s, y)
    k = op_find!(s, 81); p = Float32[]
    for i in 1:k; p = Float32[op_get(s, i)[3]..., 0f0, 0f0, 0f0, 0f0, 0f0][1:5]; rptl(s, " PRM1= ", p...); end
    k > 0 && rptl(s, " PRM2= ", p...)
    return
end

"CRATET: IF(MISSCR) CALL CROWN (ie/cratet.f:510-533). SN dubs all records and then puts the inventory's back (`keep`)."
function dbg_crown_lstart!(s, sdiac::Float32; rel::Float32 = NaN32, ba::Float32 = NaN32, keep = nothing)
    dbg_any(s) || return
    t = s.trees; m = dbg_saved(s); m[:crow_on] = false
    any(i -> t.crown_pct[i] <= 0, 1:(t.n + Int(t.ndead))) || return
    m[:crow_on] = true; m[:crow_k0] = dbg_sec!(s, :crown); m[:crow_rel] = (rel, ba)
    dbg_crown!(s, sdiac, true)
    keep === nothing || get(m, :crow, nothing) === nothing || (m[:crow_neg] = i -> keep[i] > 0 ? 0 : nothing)
    return
end
function dbg_crown_lend!(s)
    (dbg_any(s) && dbg_saved(s)[:crow_on]) || return
    dbg_crown_end!(s); dbg_sec!(s, dbg_saved(s)[:crow_k0])
    return
end
# The ICR that a bypassed record keeps: from TOPKILL and the insects as a negative ICR, from the fire model in `crown_bypass`. ie, em, kt, bc
# also bypass ICR = 0.
_dbg_crown_neg(s, byp, neg) = function (i)
    byp !== nothing && i <= length(byp) && byp[i] != 0 && return byp[i]
    neg !== nothing && i <= length(neg) && neg[i] < 0 && return -neg[i]
    return s.variant isa _CRV_BA && s.trees.crown_pct[i] == 0 ? 0 : nothing
end

"A record with a negative ICR: set by TOPKILL, an insect or the fire model."
function dbg_crown_neg!(s, f)
    dbg_any(s) || return
    m = dbg_saved(s); get(m, :crow, nothing) === nothing || (m[:crow_neg] = f)
    return
end

dbg_crow!(s, i) = (r = get(dbg_saved(s), :crow, nothing); r === nothing || (_mrep(s).out = r.rows[i]); nothing)

"Label 60 to the end: the records in Fortran's order, then (with `dbg_crown_end!`) ICR."
function dbg_crown_rows!(s)
    dbg_any(s) || return
    m = dbg_saved(s); r = get(m, :crow, nothing); r === nothing && return
    _mrep(s).out = r.base; m[:crow] = nothing
    sdiac, lstart = m[:crow_arg]; v = s.variant; t = s.trees; D = dbg(s, "CROWN"); neg = m[:crow_neg]
    f35 = v isa Union{BlueMountains,Teton,Utah,WestSierra} ? "(/' ICR(',I4,') WAS CALCULATED ELSEWHERE AND IS ',I4)" :
          v isa EastCascades ? "('  ICR(',I4,') WAS CALCULATED ELSEWHERE AND IS ',I4)" : "(' ICR(',I4,') WAS CALCULATED ELSEWHERE AND IS ',I4)"
    k = 0
    for i in _ind1_order(s)
        i > length(r.rows) && continue
        sp = Int(t.species[i]); sp != k && D && _dbg_crown_species!(s, v, sp, sdiac, lstart); k = sp
        x = neg === nothing ? nothing : neg(i)
        x === nothing ? write(r.base, take!(r.rows[i])) : D && !lstart && rpt(s, f35, i, x)
    end
    return
end
"The last two lines of CROWN; the update may still have been returning early (ITRN = 0, TPROB = 0)."
function dbg_crown_end!(s)
    dbg_any(s) || return
    dbg_crown_rows!(s); v = s.variant; t = s.trees; n = t.n
    (dbg(s, "CROWN") && !(v isa Union{Kootenai,BritishColumbia})) || return
    lstart = dbg_saved(s)[:crow_arg][2]
    (n <= 0 ? lstart && t.ndead > 0 : any(i -> t.tpa[i] > 0f0, 1:n)) || return
    f = v isa _CRV_SLASH ? "/' LEAVING CROWN 9010 FORMAT ITRN,ICR= '" : v isa Union{CentralCalifornia,OregonCoast} ? "/' LEAVING CROWN 9010 ITRN,ICR= '" :
        v isa Union{CentralRockies,Klamath} ? "' LEAVING CROWN 9010 ITRN,ICR= '" : "' LEAVING CROWN 9010 FORMAT ITRN,ICR= '"
    rpt(s, "($f,I10,/,43(' ',32I4,/))", n, view(t.crown_pct, 1:n)...)
    rpt(s, v isa Union{CentralRockies,Klamath} ? "(' LEAVING SUBROUTINE CROWN CYCLE =',I5)" : "(' LEAVING SUBROUTINE CROWN  CYCLE =',I5)", dbg_icyc(s))
    return
end

"9002: X and the ratio ahead of the factor 10."
function dbg_crown_x!(s, i, x::Float32, cr::Float32, icr, lstart::Bool)
    dbg(s, "CROWN") || return
    v = s.variant
    v isa Union{CentralCalifornia,Klamath,OregonCoast} && return rpt(s, "(' IN CROWN 9002 I,X,CRNEW,ICR,LSTART = ',I5,2F10.5,I5,L2)", i, x, cr, icr, lstart)
    f = "' IN CROWN 9002 WRITE I,X,CRNEW,ICR = ',I5,2F10.5,I5)"
    rpt(s, (v isa Union{_CRV_SLASH,BlueMountains} ? "(/" : "(") * f, i, x, cr, icr)
    return
end

"9020, 9004 and 9030 of a record whose ratio changes from `icr` to `crnew`."
function dbg_crown_tree!(s, i, crnew::Float32, icr, cmult::Float32, inband::Bool, lstart::Bool, fint::Float32)
    dbg(s, "CROWN") || return
    v = s.variant; t = s.trees; h = t.height[i]; o = Float32(icr); chg = 0f0
    if !(lstart || icr == 0)
        up = v isa SoutheastAlaska ? 0.03f0 : 0.01f0
        chg = crnew - o; pd = chg / o / fint
        pd > up && (chg = o * up * fint); pd < -0.01f0 && (chg = o * (-0.01f0) * fint)
        rpt(s, v isa CentralRockies ? "(/' IN CROWN 9020 I,CRNEW,ICR,PDIFPY,CHG =',I5,F10.3,I5,3F10.3)" :
               "(/'  IN CROWN 9020 I,CRNEW,ICR,PDIFPY,CHG =',I5,F10.3,I5,3F10.3)", i, crnew, icr, pd, chg)
        crnew = o + (inband ? chg * cmult : chg)
    end
    k = unsafe_trunc(Int32, crnew + 0.5f0)
    if lstart || icr == 0
        inband && (k = unsafe_trunc(Int32, Float32(k) * cmult))
        return dbg_crown_cut!(s, i, k, lstart)
    end
    _dbg_crown_9004!(s, v, i, h, o, k, crnew, chg)
    return
end
function _dbg_crown_9004!(s, v, i, h::Float32, o::Float32, k, crnew::Float32, chg::Float32)
    g = s.trees.ht_growth[i]; ln = h * o / 100f0; mx = (ln + g) / (h + g) * 100f0
    f = v isa _CRV_SLASH ? "(/' CRMAX=" : v isa SoutheastAlaska ? "('  CRMAX=" : "(' CRMAX="
    rpt(s, f * "',F10.2,' CRLN=',F10.2,' ICRI=',I10,' I=',I5,' CRNEW=',F10.2,' CHG=',F10.3)", mx, ln, k, i, crnew, chg)
    v isa Union{LakeStates,Ontario} && rptl(s, "DEN= ", 1f0 + s.coef.species[:crown_bcr2][s.trees.species[i]] * s.plot.basal_area, " BA=", s.plot.basal_area)
    return
end
"9030, the inventory's broken tops. on/crown.f has the FORMAT 2I5,3F10.3 for three integers: live FVS stops there (docs/patches/debug_on_crown_9030.patch)."
function dbg_crown_cut!(s, i, k, lstart::Bool)
    t = s.trees; v = s.variant
    (lstart && t.trunc[i] != 0 && dbg(s, "CROWN") && !(v isa Kootenai)) || return
    hn = Float32(t.norm_ht[i]) / 100f0; hd = hn - Float32(t.trunc[i]) / 100f0; cl = (Float32(k) / 100f0) * hn - hd
    f = v isa Union{_CRV_SLASH,BritishColumbia} ? "(/' " : v isa SoutheastAlaska ? "(' " : "('"
    rpt(s, f * " IN CROWN 9030 I,ITRUNC,NORMHT,HN,HD,ICRI,CL = ',3I5,2F10.3,I5,F10.3)", i, t.trunc[i], t.norm_ht[i], hn, hd,
        unsafe_trunc(Int32, (cl * 100f0 / hn) + 0.5f0), cl)
    return
end

"A tree that ORGANON grew (oc, op): the crown ratio is CR2, without the yearly limit."
function dbg_crown_org!(s, i, cr2::Float32, icr, lstart::Bool)
    dbg(s, "CROWN") || return
    t = s.trees; cr = round(cr2 * 100f0, RoundNearestTiesAway); o = Float32(icr); chg = cr - o
    rptl(s, " ORG CROWN I,CR2,CRNEW,ICR,CHG,IORG= ", i, cr2, cr, icr, chg, 1)
    m, lo, hi = crn_mult_band(s.control, Int(t.species[i]), current_cycle_year(s); lstart = lstart); inb = lo <= t.dbh[i] <= hi
    cr = o + (inb ? chg * m : chg); k = unsafe_trunc(Int32, cr + 0.5f0)
    (lstart || icr == 0) && inb && (k = unsafe_trunc(Int32, Float32(k) * m))
    lstart || icr == 0 ? dbg_crown_cut!(s, i, k, lstart) : _dbg_crown_9004!(s, s.variant, i, t.height[i], o, k, cr, chg)
    return
end

"The logistic equation of redwood and giant sequoia."
function dbg_crown_rw!(s, i, prd::Float32, qmd::Float32)
    dbg(s, "CROWN") || return
    v = s.variant; d = s.trees.dbh[i]; h = s.trees.height[i]; hdr = (h * 12f0) / d
    x = 1f0 / (1f0 + fexp(-1.021064f0 + 0.309296f0 * _dbg_alog(hdr) + 0.869720f0 * prd - 0.116274f0 * (d / qmd)))
    v isa WestSierra && (x = clamp(x, 0.05f0, 0.95f0))
    rptl(s, v isa Union{CentralCalifornia,OregonCoast,WestSierra} ? " IN CROWN - RW/GS DEBUG" : " IN CROWN - RW DEBUG",
         " D=", d, " H=", h, " PRD=", prd, " QMDPLT=", qmd, " HDR=", hdr, " CR=", x)
    return
end
"The crown length equations of pinyon, juniper, oak (ci, tt, ut, ws). In the dub of a small tree CRNEW is still 0."
function dbg_crown_hf!(s, i, hf::Float32, cl::Float32, crnew::Float32)
    dbg_saved(s)[:crown_hf] = hf
    dbg(s, "CROWN") && rptl(s, " I,HF,BA,CL,CRNEW= ", i, hf, s.plot.basal_area, cl, crnew)
    return
end
"The same for a dead record; HF is what the last live tree left."
dbg_crown_hdead!(s, i, cl::Float32, icri) = dbg(s, "CROWN") &&
    rptl(s, " I,H,BA,CL,ICRI= ", _dbg_rec(s, i), get(dbg_saved(s), :crown_hf, 0f0)::Float32, s.plot.basal_area, cl, icri)
"Behind the call of DUBSCR."
function dbg_crown_dub!(s, i, cr::Float32)
    dbg(s, "CROWN") || return
    v = s.variant; t = s.trees
    if v isa Union{CentralIdaho,_CRV_BA}
        rptl(s, v isa BritishColumbia ? " AFTER DUBSCR I,ISPC,D,H,BA,CR,            ICRI= " : " AFTER DUBSCR I,ISPC,D,H,BA,CR,ICRI= ",
             i, t.species[i], t.dbh[i], t.height[i], s.plot.basal_area, cr, unsafe_trunc(Int32, cr * 100f0 + 0.5f0))
    else
        rptl(s, v isa Union{SoutheastAlaska,BlueMountains,EastCascades,Teton,Utah,WestSierra} ? "RETURN FROM DUBSCR IN CROWN" : "RETURN FORM DUBSCR IN CROWN")
    end
    return
end
"9802 (kt 9002): the exponential equation; P(OLDPCT) as CROWN has just corrected it."
function dbg_crown_exp!(s, i, icr, exppcr::Float32, expdcr::Float32, bark::Float32, lstart::Bool)
    dbg(s, "CROWN") || return
    t = s.trees; v = s.variant; d = t.dbh[i]; h = t.height[i]; p = t.crown_ratio[i]; o = t.old_crown_pct[i]
    if !lstart
        x = d - (t.diam_growth[i] / bark); x > 0f0 && (d = x)
        x = h - t.ht_growth[i]; x > 0f0 && (h = x)
        ((o > p && s.control.total_removal > 0f0) || o <= 0f0) && (o = p)
    end
    lstart && (o = p)                                      # cratet.f has just put PCT there
    v isa Union{InlandEmpire,EasternMontana} && rptl(s, " ISPC,NIVAR= ", t.species[i], true)
    rpt(s, "(' ICR(',I4,')=',I3,'  EXPPCR=',F10.3,' EXPDCR=',F10.3,' D=',F7.3,' H=',F7.3,' P=',F7.3,' OLDP=',F7.3)", i, icr, exppcr, expdcr, d, h, p, o)
    return
end

# --- dubscr.f ---------------------------------------------------------------------------------------------------------------------------------
# `s === nothing`: a caller without the stand. `cr0`: CR ahead of the random error; `cr`: the result.
dbg_dubscr!(::Nothing, a...; k...) = nothing
function dbg_dubscr!(s, sp, d::Float32, h::Float32, ba::Float32, cr0::Float32, fcr::Float32, cr::Float32; tpccf::Float32 = 0f0, avh::Float32 = 0f0,
                     rmai::Float32 = 0f0, prd::Float32 = 0f0, qmd::Float32 = 1f0)
    (dbg_any(s) && dbg(s, "DUBSCR")) || return
    v = s.variant; ic = dbg_icyc(s)
    v isa Union{BlueMountains,EasternMontana,Teton,Utah,SouthCentralOregon} && rpt(s, "(' ENTERING SUBROUTINE DUBSCR  CYCLE =',I5)", ic)
    hdr = (h * 12f0) / d
    if v isa BlueMountains
        rpt(s, "(' IN DUBSCR, ISPC=',I2,' DBH=',F4.1,' H=',F5.1,' BA=',F7.3,' TPCCF=',F8.4,' CR=',F4.3,' RAN ERR = ',F9.4,' RMAI= ',F9.4,' AVH=',F9.4)",
            sp, d, h, ba, tpccf, cr, fcr, rmai, avh)
    elseif v isa Teton
        rpt(s, "(' IN DUBSCR, ISPC=',I2,' DBH=',F4.1,' H=',F5.1,' TPCCF=',F8.4,' CR=',F4.3,' RAN ERR = ',F6.4,' RMAI= ',F9.4)", sp, d, h, tpccf, cr, fcr, rmai)
    elseif v isa Union{Utah,SouthCentralOregon}
        rpt(s, "(' IN DUBSCR, ISPC=',I2,' DBH=',F4.1,' H=',F5.1,' TBA=',F7.3,' TPCCF=',F8.4,' CR=',F4.3,' RAN ERR = ',F6.4,' RMAI= ',F9.4,' TAVH=',F9.4)",
            sp, d, h, ba, tpccf, cr, fcr, rmai, avh)
    elseif v isa SoutheastAlaska
        rptl(s, "IN DUBSCR", " ISPC=", sp, " D=", d, " H=", h, " PRD=", prd, " QMDPLT=", qmd, " FCR=", fcr, " CR=", cr)
    elseif v isa Union{CentralCalifornia,OregonCoast}
        (sp == 23 || sp == 50) && rptl(s, "IN DUBSCR - RW/GS", " D=", d, " H=", h, " PRD=", prd, " QMDPLT=", qmd, " HDR=", hdr, " CR=", cr0)
        rpt(s, "(' IN DUBSCR, ISPC= ',I2,' H= ',F5.1,' BA= ',F9.4,' CR= ',F4.3,' RAN ERR= ',F6.4)", sp, h, ba, cr, fcr)
    elseif v isa Klamath
        sp == 12 && rptl(s, " IN DUBSCR - RW DEBUG", " D=", d, " H=", h, " PRD=", prd, " QMDPLT=", qmd, " HDR=", hdr, " CR=", cr0)
        rptl(s, " IN DUBSCR", "CR=", cr, " FCR=", fcr)
    elseif v isa WestSierra
        (sp == 4 || sp == 23) && rptl(s, "IN DUBSCR - RW/GS DEBUG", " D=", d, " H=", h, " PRD=", prd, " QMDPLT=", qmd, " HDR=", hdr, " CR=", cr0)
        rptl(s, " IN DUBSCR", "CR=", cr, " FCR=", fcr)
    elseif v isa Union{EastCascades,Olympic,PacificNorthwest,WestCascades}
        rw = sp == 17 && !(v isa EastCascades)
        rw && rptl(s, "IN DUBSCR - RW", " D=", d, " H=", h, " PRD=", prd, " QMDPLT=", qmd, " HDR=", hdr, " CR=", cr0)
        rptl(s, " IN DUBSCR H,BA,CR,FCR= ", h, ba, cr0, fcr)
        rpt(s, "(' IN DUBSCR, ISPC= ',I2,' H= ',F5.1,' BA= ',F9.4,' CR= ',F4.3)", sp, h, ba, cr)
    end
    return
end
