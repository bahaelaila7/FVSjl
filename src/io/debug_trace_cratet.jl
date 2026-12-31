# =============================================================================
# io/debug_trace_cratet.jl — the DEBUG text of <v>/cratet.f (docs/testing/DEBUG_TRACE_BASE.md).
# =============================================================================

# CRATET prints with the ICYC = 1 of fvs.f:179.
_dbg_cr(s) = dbg(s, "CRATET", 1)

"ie/ci/ut/tt/bc cratet.f: SITEAR ahead of and after the conversion to a base age of 50 years."
function dbg_cratet_sitear!(s, after::Bool; temccf::Float32 = 0f0, sps = ())
    _dbg_cr(s) || return
    x = s.plot.sp_site_index; n = nspecies(s.variant)
    if after && !isempty(sps)                              # WRITE(16,*): unit 16 is JOSTND
        si = pop!(dbg_saved(s), :sitear, x)
        for j in 1:n; rptl(s, "ISPC,SI,TEMCCF,H= ", j, si[j], temccf, j in sps ? x[j] : 0f0); end
    end
    after || (dbg_saved(s)[:sitear] = x[1:n])
    rptl(s, after ? "SITEAR AFTER = " : "SITEAR BEFORE = ")
    rpt(s, "((T12,8(A3,'=',F6.0,:,'; '),A,'=',F6.0))", Iterators.flatten((_nsp(s, j, 1)[1:2], x[j]) for j in 1:n)...)
    return
end

# COMMON HT1/HT2 as CRATET finds them.
function _dbg_ht12(s)
    v = s.variant
    v isa BritishColumbia && return bc_ht_coefs(s)[1:2]
    v isa BlueMountains && return (BM_BLK_HT1, BM_BLK_HT2)
    v isa EasternMontana && return (EM_BLK_HT1, EM_BLK_HT2)
    v isa CentralIdaho && return (CI_BLK_HT1, CI_BLK_HT2)
    v isa WestSierra && return (WS_BLK_HT1, WS_BLK_HT2)
    v isa Kootenai && return (KT_BLK_HT1, KT_BLK_HT2)
    (v isa Southern || v isa CentralStates || v isa LakeStates || v isa Northeast) && return eastern_wykoff_ht12(s)
    v isa Teton && return (coef_col(s.coef, :ht1), coef_col(s.coef, :wykoff_ht2))
    x = inventory_wykoff_ht12(s)
    return x === nothing ? (coef_col(s.coef, :ht1), coef_col(s.coef, :ht2)) : x
end
const _WS_SURR = Set([4, 9, 10, 12, 14, 15, 16, 17, 19, 20, 23, 25, 26, 27])   # ws/cratet.f: the species that go on to HTDBH, and 41

# so/blkdat.f:289-366 HTT1(ISPC,JCR) of the same species: so/cratet.f prints it, no result needs it.
const _SO_HTT1_SP = Dict{Int,NTuple{9,Float32}}(
    1  => (4.8898, 4.8898, 4.8898, 4.8898, 4.8898, 4.8898, 4.7886, 4.7886, 4.7886),
    2  => (5.0176, 5.0176, 5.0176, 5.0176, 5.0176, 5.0176, 5.0176, 5.0176, 5.0176),
    3  => (5.0796, 5.0796, 5.0796, 5.1560, 5.1560, 5.1560, 5.0594, 5.0594, 5.0594),
    4  => (4.7835, 4.7835, 4.7835, 4.9516, 4.9516, 4.9516, 4.9516, 4.7776, 4.7776),
    5  => (4.8901, 4.8901, 4.8901, 4.8901, 4.8901, 4.8901, 4.8901, 4.8901, 4.8901),
    6  => (4.5214, 4.5214, 4.5214, 4.7459, 4.7459, 4.7459, 4.7459, 4.7459, 4.7459),
    7  => (4.6409, 4.6409, 4.6900, 4.6900, 4.6900, 4.6900, 4.6312, 4.6312, 4.6312),
    8  => (5.2149, 5.2149, 5.2149, 5.2149, 5.2149, 5.2149, 5.2149, 5.2149, 5.2149),
    10 => (4.6267, 4.6267, 4.7790, 4.7790, 4.7790, 4.7790, 4.5112, 4.5112, 4.5112),
    12 => (4.7835, 4.7835, 4.7835, 4.9516, 4.9516, 4.9516, 4.9516, 4.7776, 4.7776),
    13 => (5.1088, 5.1088, 5.1088, 5.0964, 5.0964, 5.0964, 5.0146, 5.0146, 5.0146),
    32 => (5.0796, 5.0796, 5.0796, 5.1560, 5.1560, 5.1560, 5.0594, 5.0594, 5.0594))

# One dubbed record: `h` = the height of the variant's last equation, ahead of the 4.5 ft floor.
function _dbg_dub!(s, i::Integer, h::Float32, ax0::Float32, bx0::Float32, ondens)
    v = s.variant; t = s.trees; sp = Int(t.species[i]); d = t.dbh[i]; icr = Int(t.crown_pct[i]); dead = i > t.n; ax = ax0; bx = bx0
    cal = s.control.ht_drag_sp[sp] && s.calib.ht_dbh_iabflg[sp] == 0; ifor = Int(s.plot.forest_idx)
    wyk() = fexp(ax + bx / (d + 1f0)) + 4.5f0; hw = 0f0; inv = !cal
    if v isa SouthCentralOregon
        jcr = so_cratet_jcr(icr); haskey(_SO_HTT2_SP, sp) && ((ax, bx) = (_SO_HTT1_SP[sp][jcr], _SO_HTT2_SP[sp][jcr]))
        s.calib.ht_dbh_iabflg[sp] == 0 && (ax = s.calib.ht_dbh_aa[sp])
        dead || rpt(s, "('HEIGHT-DIAMETER COEFFICIENTS FOR SPECIES ',I2,':  INTERCEPT=',F10.6,'  SLOPE=',F10.6,'  FLAG=',I3,' (9005 CRATET)')",
                    sp, ax, bx, s.calib.ht_dbh_iabflg[sp])                                      # so/cratet.f:368
        d <= 0.1f0 && return
        hw = sp in _SO_WC_SPECIES && d < 5f0 ? (x = _wc_small_ht(_so_to_wc(sp), d, icr); sp == 19 || sp == 20 ? fexp(x) : x) : wyk()
        inv &= !so_wykoff_nohtdbh(sp)
    end
    d <= 0.1f0 && return
    small = v isa WestCascades || v isa PacificNorthwest || v isa Olympic
    if v isa SoutheastAlaska
        nm = dead ? "WYKOFF EQN DUBBING DEAD" : "WYKOFF EQN DUBBING"
        rptl(s, nm, " ISPC=", sp, " AX=", ax, " BX=", bx, " D=", d, " H=", wyk())
        inv && rpt(s, "('INVENTORY EQN DUBBING $(dead ? "DEAD " : "")- ISPC ',I2,'  AX1= ',F10.5,'  BX1=',F7.5,'  CX1=',F7.5,'  D=',F10.5,'  H=',F10.5)",
                   sp, AK_HTT11[sp], AK_HTT12[sp], AK_HTT13[sp], d, 4.5f0 + AK_HTT11[sp] * fpow(1f0 - fexp(AK_HTT12[sp] * d), AK_HTT13[sp]))
        return
    elseif v isa BlueMountains
        hw = d < 5f0 && (sp == 13 || sp == 14) ? fexp(1.5907f0 + 0.3040f0 * d) : d < 5f0 && (sp == 16 || sp == 18) ? 0.0994f0 + 4.9767f0 * d : wyk()
        inv &= !(sp == 6 || sp == 11 || sp == 12 || sp == 15)
    elseif v isa Utah
        hw = h; inv = false
    elseif small
        hw = d < 5f0 && sp != 17 ? (x = _wc_small_ht(sp, d, icr); (sp <= 15 || 17 <= sp <= 20 || 30 <= sp <= 33) ? fexp(x) : x) : wyk()
    elseif v isa EastCascades
        hw = sp in _EC_WC_SPECIES && d < 5f0 ? (x = _wc_small_ht(_ec_to_wc(sp), d, icr); (sp == 11 || 13 <= sp <= 15 || sp == 17 || sp == 18) ? fexp(x) : x) : wyk()
    elseif v isa WestSierra
        hw = sp == 41 && d < 5f0 ? 0.0994f0 + 4.9767f0 * d : wyk(); inv &= sp in _WS_SURR || sp == 41
        h = inv ? ws_htdbh_height(ifor, sp, d) : h
    elseif v isa Ontario
        _dbg_htont(s); hw = on_htont(sp, d, ondens[1], ondens[2], ondens[3]); inv &= !dead
    elseif !(v isa SouthCentralOregon)
        hw = wyk()
    end
    b = v isa Ontario ? " " : ""
    v isa Klamath || (dead && !(v isa WestSierra)) || rpt(s, "('$(b)CRATET DUBBED HEIGHT: AX,BX,D,H=',4F8.2)", ax, bx, d, hw)
    v isa Union{CentralStates,LakeStates,Northeast,Ontario,Southern} && inv && dbg(s, "HTDBH") && _dbg_callee(() -> dbg_htdbh(s, sp, 0, d), s)
    inv && rptl(s, b * "INVENTORY EQN DUBBING IFOR,ISPC,D,H= ", _dbg_ifor(s), sp, d, h)
    return
end

# HTDBH and HTONT ask DBCHK themselves: their lines are written also when CRATET's own go nowhere (`dbg_cratet_heights!`).
_dbg_callee(f, s) = (m = _mrep(s); o = m.out; m.out = get(m.e, :dub_out, o); f(); m.out = o; nothing)
_dbg_htont(s) = (dbg(s, "HTONT", 1) && _dbg_callee(() -> rpt(s, "(' ENTERING SUBROUTINE HTONT CYCLE =',I5)", dbg_icyc(s)), s); nothing)       # canada/on/htont.f:125

"""
    dbg_cratet_heights!(s, h, ondens)

The loop over the species that dubs heights. `h[i]` = the height the dub gave record i (NaN: none), `ondens` = ON's CRATET density.
"""
function dbg_cratet_heights!(s, h::Vector{Float32}, ondens)
    dbg(s, "CRATET", 1) && return _dbg_cratet_heights!(s, h, ondens)
    m = _mrep(s); o = m.out; m.e[:dub_out] = o; m.out = IOBuffer()
    try _dbg_cratet_heights!(s, h, ondens) finally m.out = o; delete!(m.e, :dub_out) end
    return
end
function _dbg_cratet_heights!(s, h::Vector{Float32}, ondens)
    v = s.variant; t = s.trees; ht1, ht2 = _dbg_ht12(s); c = s.calib
    ord = _ind1_order(s); nd = Int(t.ndead)
    two = v isa InlandEmpire || v isa EasternMontana || v isa CentralIdaho || v isa BritishColumbia
    each = !(two || v isa Teton || v isa CentralRockies)                                          # these print no line per tree
    fl = v isa Ontario || v isa LakeStates ? "" : v isa CentralStates ? ":  SLOPE=',F10.6,'" : ":  INTERCEPT=',F10.6,'  SLOPE=',F10.6,'"
    tag = v isa CentralRockies || v isa Utah || v isa Teton ? "  IABFLG=',I4" :
          v isa WestSierra || v isa BlueMountains || v isa EastCascades ? "  IABFLG(ISPC)=',I4" : "  FLAG=',I3"
    for sp in 1:nspecies(v)
        recs = [i for i in ord if t.species[i] == sp]
        ax = c.ht_dbh_iabflg[sp] == 0 ? c.ht_dbh_aa[sp] : Float32(ht1[sp]); bx = Float32(ht2[sp]); fg = c.ht_dbh_iabflg[sp]
        if !isempty(recs)
            if v isa WestSierra
                q = pop!(dbg_saved(s), Symbol(:ws_aa, sp), nothing)
                q === nothing || rptl(s, "ISPC,AA,SUMX,XN= ", sp, q...)                               # ws/cratet.f:408
                j = Int(s.plot.forest_idx)
                rpt(s, "('IN CRATET 9114 AHATR5,BHATR5,CHATR5 =',3F11.5)", WS_R5_A[j], WS_R5_B[j], WS_R5_C[j])
            end
            v isa EasternMontana && for i in recs                                                 # em/cratet.f:354
                d = t.dbh[i]; isnan(h[i]) || d <= 0.1f0 || rpt(s, "('CRATET DUBBED HEIGHT: AX,BX,D,H=',4F8.2)", ax, bx, d, fexp(ax + bx / (d + 1f0)) + 4.5f0)
            end
            each && for i in recs; isnan(h[i]) || _dbg_dub!(s, i, h[i], ax, bx, ondens); end
            if v isa OregonCoast || v isa Olympic                                                 # op/cratet.f:761
                k4 = count(i -> !isnan(h[i]) && t.norm_ht[i] == 0, recs); q = _org_knt(s, :kntoht, sp)     # K4 leaves out the broken tops
                ip = findfirst(==(sp), _mrep(s).e[:iref]); k2 = k4 + q
                rptl(s, " ISPC,IPTR,K4,KNTOHT,KNT2= ", sp, ip, k4, q, k2)
            end
            if v isa SoutheastAlaska
                rpt(s, "('END OF HT DUBBING FOR SPECIES ',I2,'  K2= ',I4,' AX= ',F10.6,' BX= ',F10.6)", sp, count(i -> !isnan(h[i]), recs), ax, bx)
            elseif v isa SouthCentralOregon
                rptl(s, "END OF HEIGHT DUBBING FOR SPECIES = ", sp)
            elseif two
                b = v isa BritishColumbia ? " " : ""
                rpt(s, "('$(b)HEIGHT-DIAMETER COEFFICIENTS FOR SPECIES ',I2,':  INTERCEPT=',F10.6,'  SLOPE=',F10.6,/" *
                       "'$(b)DEFAULT COEFFICIENTS FOR THIS SPECIES',7X,':  INTERCEPT=',F10.6,'  SLOPE=',F10.6,' (9005 CRATET)')", sp, ax, bx, ht1[sp], ht2[sp])
            elseif v isa Klamath
                rpt(s, "('HEIGHT-DIAMETER COEFFICIENTS FOR SPECIES ',I2,':  INTERGEPT=',F10.6,'  SLOPE=',F10.6,' (9005 CRATET)')", sp, ax, bx)
            else
                x = v isa Ontario || v isa LakeStates ? (sp, fg) : v isa CentralStates ? (sp, bx, fg) : (sp, ax, bx, fg)
                rpt(s, "('$(v isa Ontario ? " " : "")HEIGHT-DIAMETER COEFFICIENTS FOR SPECIES ',I2,'" * fl * tag * ",' (9005 CRATET)')", x...)
            end
        end
        each && !(v isa Utah) && for i in t.n+nd:-1:t.n+1                                          # DO 145: IREC2..MAXTRE
            t.species[i] == sp && !isnan(h[i]) && _dbg_dub!(s, i, h[i], ax, bx, ondens)
        end
    end
    return
end

"cratet.f DO 50: the records dead when the stand was read."
function dbg_cratet_dead!(s)
    _dbg_cr(s) || return
    t = s.trees; b = s.variant isa Union{Ontario,BritishColumbia} ? " " : ""
    for i in t.n+Int(t.ndead):-1:t.n+1
        rpt(s, "('$(b)IN CRATET: DEAD TREE RECORD:  I=',I4,',  IMC=',I2,',  SPECIES=',I2,' (9003 CRATET)')", _dbg_rec(s, i), t.mort_code[i], t.species[i])
    end
    return
end

"""
Without a live record (ITRN = 0, setup.f:27) CRATET calls MAICAL, RCON, DENSE, DGDRIV and REGENT ahead of its headings ({v}/cratet.f:80-92). A stand
with dead records comes to its headings and to the same calls again: what they wrote stands in the text twice.
"""
function dbg_cratet_bare!(s)
    m = _mrep(s); (m === nothing || m.sec === nothing || s.trees.n > 0 || s.trees.ndead == 0) && return
    d = m.sec::DbgSections; d.steps === _DBG_SETUP || return
    text(k) = String(copy(view(d.text[_dbg_step(d, k)].data, 1:Int(d.text[_dbg_step(d, k)].size))))
    k0 = dbg_sec!(s, :bare)
    print(m.out, text(:maical), text(:rcon)); dbg_dense!(s, Int32[])
    print(m.out, replace(text(:dgdriv), r"^ ?CALL DGDRIV FROM CRATET SECOND TIME *\n"m => ""), text(:regent))
    dbg_sec!(s, k0)
    return
end

"The CALL DENSE of cratet.f with LBKDEN = IDG.LT.2, on the live and the cycle-0 dead records and the heights as read."
function dbg_cratet_dense!(s)
    dbg_any(s) || return
    t = s.trees; nt = t.n == 0 ? 0 : t.n + Int(t.ndead); k0 = dbg_sec!(s, :dense_bk)
    s.variant isa SoutheastAlaska && nt > 0 && dbg_sdical!(s, 0; dead = true)                        # ak/cratet.f:186
    ht = length(s.calib.cratet_ht_in) == nt ? s.calib.cratet_ht_in : t.height[1:nt]
    dbg_dense!(s, nt == 0 ? Int32[] : bm_cratet166_ind(s, view(t.dbh, 1:nt), t.n, nt); lbkden = t.n + Int(t.ndead) > 0 && s.control.growth_idg < 2, dead = nt > 0, ht)
    dbg_sec!(s, k0)
    return
end

# The headings ahead of DGDRIV and of the loop that dubs ages, in the variant's order.
function dbg_cratet_calls!(s)
    _dbg_cr(s) || return
    v = s.variant; t = s.trees; t.n + Int(t.ndead) == 0 && return
    k0 = dbg_sec!(s, :ages); b = v isa Ontario ? " " : ""
    first = v isa InlandEmpire || v isa EasternMontana || v isa CentralIdaho || v isa CentralRockies || v isa Utah || v isa Teton || v isa BritishColumbia
    ages() = rptl(s, v isa SoutheastAlaska ? "IN CRATET, SET TREE AGE 0 IF LT 0" : v isa Ontario || v isa BritishColumbia ? " IN CRATET, CALLING FINDAG" :
                     "IN CRATET, CALLING FINDAG")
    first && ages()
    first && dbg_sec!(s, :dgdriv)
    (v isa InlandEmpire || v isa CentralIdaho || v isa CentralRockies || v isa BritishColumbia || v isa Kootenai || v isa Klamath) ||
        (dbg_sec!(s, :dgdriv); rptl(s, b * "CALL DGDRIV FROM CRATET SECOND TIME"))
    first || (dbg_sec!(s, :ages2); ages())
    dbg_sec!(s, k0)
    return
end

"cratet.f, the DENSE after the calibration."
function dbg_cratet_dense2!(s)
    dbg_any(s) || return
    v = s.variant; s.trees.n > 0 || return
    k0 = dbg_sec!(s, :dense)
    _dbg_cr(s) && !(v isa CentralRockies || v isa Utah || v isa Klamath || v isa SoutheastAlaska) && rpt(s, v isa Union{BritishColumbia,Ontario} ? "(' CALLING DENSE, CYCLE=',I2)" : "('CALLING DENSE, CYCLE=',I2)", 1)
    dbg_dense!(s, _mr_ind(s))
    dbg_sec!(s, k0)
    return
end
dbg_cratet_end!(s) = _dbg_cr(s) && rpt(s, s.variant isa Union{BritishColumbia,Ontario} ? "(' LEAVING SUBROUTINE CRATET  CYCLE =',I5)" : "('LEAVING SUBROUTINE CRATET  CYCLE =',I5)", 1)

# {oc,op}/cratet.f:125-380: the call of ORGANON's PREPARE.
_org_knt(s, k::Symbol, sp::Int)::Int = get(dbg_saved(s), k, _NO_KNT)[sp]
const _NO_KNT = zeros(Int, 72)
_dbg_imodty(s) = s.variant isa Olympic ? op_organon_version(s) : max(Int(s.control.org_imodty), 1)      # op/sitset.f:60-70, oc/grinit.f:250
function dbg_prepare_open!(s, lorgprep::Bool)
    _dbg_cr(s) || return
    x = dbg_saved(s); x[:kntoht] = zeros(Int, 72); x[:kntocr] = zeros(Int, 72)
    rpt(s, "(' PREPARE FROM CRATET, CYCLE=',I2,', IMODTY= ',I2,', LORGPREP= ',L7)", 1, _dbg_imodty(s), lorgprep)
    return
end
function dbg_prepare_in!(s, nvalid::Int, nbig6::Int)
    _dbg_cr(s) || return
    n = s.trees.n
    rptl(s, " RVARS(1-5)= ", s.calib.organon_rvars[1:5]...)
    rptl(s, " INDS(1-10)= ", s.control.org_inds[1:10]...)
    rptl(s, " IN CRATET IREC1,NVALID,NBIG6= ", n, nvalid, nbig6)
    return
end
function dbg_prepare_trees!(s, nvalid::Int, species, dbh1, ht1or, cr1, expan1, stage::Int, bhage::Int)
    _dbg_cr(s) || return
    t = s.trees; n = t.n
    for i in 1:n
        rptl(s, " I,PTNO,SPECIES,DBH1,HT1OR,CR1,EXPAN1,USER,NLOAD,ITEM= ", i, t.plot_id[i], species[i], dbh1[i], ht1or[i], cr1[i], expan1[i], t.cut_code[i], i, i)
    end
    rptl(s, " NVALID,NLOAD= ", nvalid, n)
    rptl(s, " STAGE,BHAGE= ", stage, bhage)
    return
end
function dbg_prepare_out!(s, nvalid::Int, iorg, dbh1, ht1or, cr1, tmpcal::AbstractMatrix)
    _dbg_cr(s) || return
    t = s.trees; x = dbg_saved(s); kh = x[:kntoht]::Vector{Int}; kc = x[:kntocr]::Vector{Int}; k = 0
    rpt(s, "(' CRATET ORGANON ERROR CODE, CYCLE= ',I2,' IERROR= ',I2 )", 1, 0)
    for i in 1:t.n
        iorg[i] == 1 || continue
        sp = Int(t.species[i]); k += 1
        t.height[i] <= 0f0 && ht1or[i] > 0f0 && (kh[sp] += 1); t.crown_pct[i] <= 0 && cr1[i] > 0f0 && (kc[sp] += 1)
        rptl(s, " KG,I,ITRE,ISP,DBH,HT,ICR,PROB,ISPECL,NUNLOAD,KNTOHT,KNTOCR= ", i, i, t.plot_id[i], sp, dbh1[i], ht1or[i],
             isnan(cr1[i]) ? 0 : round(Int, cr1[i] * 100f0, RoundNearestTiesAway), t.tpa[i], t.special[i], k, kh[sp], kc[sp])
    end
    rptl(s, " NVALID,NUNLOAD= ", nvalid, k)
    a = s.calib.organon_acalib; g(m, j, i) = i <= size(m, 2) ? m[j, i] : 1f0
    for i in 1:18
        rpt(s, "('   ORGANON ',' ACALIB(1,',I2,') = ',F9.6,' ACALIB(2,',I2,') = ',F9.6,' ACALIB(3,',I2,') = ',F9.6 )", i, g(a, 1, i), i, g(a, 2, i), i, g(a, 3, i))
        rpt(s, "('   ORGANON ',' TMPCAL(1,',I2,') = ',F9.6,' TMPCAL(2,',I2,') = ',F9.6,' TMPCAL(3,',I2,') = ',F9.6,' NEWCAL(',I2,') = ',I3)",
            i, g(tmpcal, 1, i), i, g(tmpcal, 2, i), i, g(tmpcal, 3, i), i, 0)
    end
    return
end
"{oc,op}/cratet.f:838: after the count of missing crown ratios."
function dbg_prepare_crowns!(s)
    _dbg_cr(s) || return
    haskey(dbg_saved(s), :kntocr) || return
    ord = get(_mrep(s).e, :iref, nothing); ord === nothing && return           # a stand without trees: CRATET has jumped over all of this
    t = s.trees; k = zeros(Int, 72)
    # KNT2 is indexed by IPTR when it is added up and by ISPC when it is printed.
    for (j, sp) in enumerate(ord); k[j] = count(i -> t.species[i] == sp && t.crown_pct[i] <= 0, 1:t.n); end
    for sp in 1:nspecies(s.variant)
        j = findfirst(==(sp), ord); j === nothing && continue
        k[j] += _org_knt(s, :kntocr, sp)
        rptl(s, " ISPC,IPTR,KNTOCR,KNT2= ", sp, j, _org_knt(s, :kntocr, sp), k[sp])
    end
    return
end

# ── RCON ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
# HTCON, H2COF and HDGCOF of HTCONS, without HCOR2.
function _dbg_htcons(s)::Tuple{Vector{Float32},Float32,Float32}
    v = s.variant; n = nspecies(v); z = zeros(Float32, n); it = con_itype(s.plot); it4 = 1 <= it <= 30 ? it : 1
    if v isa InlandEmpire
        i = IE_HTMAPHAB[it4]; return Float32[(sp <= 12 || sp == 14 || sp == 23) ? IE_HGHC[i] + IE_HGSC[sp] : 0f0 for sp in 1:n], IE_HGH2[i], IE_HGLDD[i]
    elseif v isa Kootenai
        i = KT_HTMAPHAB[it4]; return KT_HGHC[i] .+ KT_HGSC[1:n], KT_HGH2[i], KT_HGLDD[i]
    elseif v isa EasternMontana
        i = _EM_HT_MAPHAB[it4]; z[5] = _EM_HGHC[i] - 0.5478f0; return z, _EM_HGH2[i], _EM_HGLDD[i]
    elseif v isa CentralIdaho
        it = ci_itype(s.plot, s.plot.rcon_itype3); 1 <= it <= 30 || (it = 1)
        return Float32[(11 <= sp <= 17 || sp == 19) ? 0f0 : CI_HGHC[it] + CI_HGSC[sp] for sp in 1:n], CI_HGH2[it], CI_HGLDD[it]
    elseif v isa WestSierra
        return s.calib.htg_cor[1:n], 0f0, 0f0
    elseif v isa BritishColumbia && bc_lv2atv(bc_stand_zone(s)[1])
        i = BC_HTG_MAPHAB[bc_v2_bec!(s).bc_itype]; return BC_HGHC[i] .+ BC_HGSC[1:n], BC_HGH2[i], BC_HGLDD[i]
    end
    return z, 0f0, 0f0
end
"RHCON of REGCON and CRCON of CRCONS."
function _dbg_regcon_crcon(s)
    v = s.variant; n = nspecies(v); c = s.control; it = con_itype(s.plot); it4 = 1 <= it <= 30 ? it : 1; z = zeros(Float32, n)
    v isa InlandEmpire && return ie_regcons!(s), Float32[ie_crcon(it4, sp) for sp in 1:n]
    v isa Kootenai && return kt_regcons!(s), Float32[KT_CRHAB[sp, clamp(Int(KT_CR_MAPHAB[it4, sp]), 1, 14)] for sp in 1:n]
    if v isa EasternMontana
        z[5] = EM_CRHAB[clamp(EM_CR_MAPHAB[it4], 1, 14)]; return em_regcons!(s), z
    elseif v isa BritishColumbia
        bc_lv2atv(bc_stand_zone(s)[1]) || return bc_regcons!(s)[2], bc_crcons!(s)[1]
        b = bc_v2_bec!(s).bc_itype; r = bc_v2_regch(s.plot.aspect, s.plot.slope)
        return Float32[bc_v2_rhcon_sei(s, sp, r) for sp in 1:n], Float32[BC_CR_CRHAB[sp][BC_CROWN_MAPHAB[sp][b]] for sp in 1:n]
    end
    return Float32[c.regh_cor2_on && c.regh_cor2[sp] > 0f0 ? c.regh_cor2[sp] : 1f0 for sp in 1:n], z
end
"RCON (ie/rcon.f:44-54, linked by all variants but EM; em/rcon.f:67-77): the constants after DGCONS, HTCONS, REGCON, MORCON and CRCONS."
function dbg_rcon!(s)
    dbg(s, "RCON") || return
    n = nspecies(s.variant); c = s.control; h, h2, hd = _dbg_htcons(s); r, cr = _dbg_regcon_crcon(s)
    # canada/on/htgf.f, ws/htgf.f and version 3 of canada/bc/htgf.f do not add HCOR2
    s.variant isa Union{Ontario,WestSierra} || (s.variant isa BritishColumbia && h2 == 0f0) || for sp in 1:n
        c.htg_cor2_on && c.htg_cor2[sp] > 0f0 && (h[sp] += flog(c.htg_cor2[sp]))
    end
    rpt(s, "(/,' DEBUG TABLE SHOWING VALUES OF MODEL CONSTANTS BY SPECIES')")
    for (k, x) in (("DGCON", s.calib.dg_const), ("ATTEN", s.calib.atten), ("HTCON", h), ("RHCON", r), ("CRCON", cr))
        rpt(s, "(1X,A,4X,((T11,11F10.4)))", k, view(x, 1:n)...)
    end
    rpt(s, "(/' H2COF=',F10.4,',  HDGCOF=',F10.4)", h2, hd)
    return
end
