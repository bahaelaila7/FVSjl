# =============================================================================
# legacy_vol.jl — the VOLUME / BFVOLUME field-7 METHODS that do not go to NVEL (METHC/METHB ≠ 6, 9, 10), in the 22
# builds whose VOLS is ie/vols.f (AK BM CA CI CR CS EC EM IE KT LS NC NE PN SN SO TT UT WC WS) or organon/vols.f (OC OP).
#
# What is reachable. vbase/initre.f:1800-1809 (VOLUME) / :1970-1980 (BFVOLUME) turn the deprecated methods 1,2,3,4,7,8 into
# 6 with an FVS48/FVS47 warning (keyword_dispatch.jl `_vol_method`), so CFVOL's Region-6 log rules (METHC 2/3, RXDIBS) and
# BFVOL's (METHB 3/4, RXDIBS + SCALEF) — and with them the RCDSET(2) of a > 120" small-end diameter (ie/cfvol.f:162-167,
# base/scalef.f) — cannot be reached from a keyword in these builds; only BC (canada/bc/initre.f) and ON (metric/vbase) skip
# the remap, and neither links a CFVOL/BFVOL that calls RXDIBS/SCALEF (BC: canada/bc/cfvol.f Kozak; ON: ls/cfvol.f + ls/bfvol.f).
# Every OTHER field-7 value (0, 5 outside CS/LS/NE, 9 for METHC, 10 for METHB, ≥ 11, negative) is stored and dispatched:
#
#   CUBIC  ie/vols.f:184-196 (organon/vols.f:322-332): METHC 6/10, or 5 in CS/LS/NE ⇒ NATCRS (NVEL — the variant kernels);
#          8 ⇒ OCFVOL (unreachable, remapped); ELSE ⇒ CFVOL(…,VN,VM,…). The cubic CFVOL returns its volumes in VN/VM, but
#          VOLS reads TCF/MCF/SCF (zeroed at :160-162) into CFV/MCFV/SCFV (:206, :297, :271) — so a "legacy" cubic method
#          gives ZERO total, merchantable and sawtimber cubic volume (and no CFTOPK: it needs TCF > 0, ie/cftopk.f). MEASURED
#          on all 22 builds (VOLUME … 0 / 9): every .sum cubic column 0, board feet unchanged.
#   BOARD  ie/vols.f:371-390 (organon/vols.f:488-503), behind the board gate (D < BFMIND or D ≤ BFTOPD ⇒ no board):
#          METHB 6/9 (or 5 in CS/LS/NE) ⇒ NATCRS — re-called here when the cubic method was not NATCRS; 8 ⇒ OBFVOL
#          (unreachable); ELSE ⇒ BFVOL (<v>/bfvol.f), ported below: METHB 5 ⇒ the Region-5 log rule LOGS (<v>/logs.f),
#          anything else ⇒ the Allen-Adams-Prausa + Kemp regression on the CUBRDS coefficients. BFTOPK follows if
#          BTKFLG ∧ TKILL ∧ BFMAX > 0 (BFMAX = NATCRS's when the cubic was NATCRS, else 0).
#   An equation NUMBER exists only for the NVEL methods (sitset.f: VEQNNC for METHC 6/9/10, VEQNNB for METHB 6/9, CS/LS/NE
#   also 5). A NATCRS call on a blank VEQNNC/VEQNNB — the board-section NATCRS after a legacy cubic method, or NATCRS's own
#   board call under a legacy board method — reaches NVEL volinit.f:228-236 (blank VOLEQ ⇒ VOLEQDEF on species 0, ERRFLAG 1,
#   GOTO 4000): all volumes and HT1PRD/HT2PRD 0. Hence: HT2TD (FVS_TreeList Ht2TDCF/Ht2TDBF) 0, BFMAX = VMAX
#   (fvsvol.f:504), BFPFLG 0 in R8/R9 (VEQNNB ≠ VEQNNC, fvsvol.f:245-251) and in SN the board call's "< 10 ft of product"
#   rule (fvsvol.f:491-494) zeroes the sawtimber cubic, and FVS_InvReference CFVolEq/BFVolEq are blank.
#
# One BFVOL implementation; per-build data (CUBRDS, the bfvol.f Allen tables, the logs.f IMAP) are generated from the
# strict source by tools/gen_legacy_vol_tables.py into legacy_vol_tables.jl. Where the Fortran ALGORITHM differs, it is
# a flag: `allen` (bm ci ec em ie kt nc so ws bfvol.f add the Allen-Adams-Prausa top volume VT, cr/tt/ut/wc/ls do not),
# `floor_nonzero_only` (cr/wc/ls bfvol.f `IF(BBFV.LT.10.0 .AND. BBFV.NE.0.)`, the rest unconditionally floor at 10),
# and the LOGS kind (em/logs.f returns 0 — BM/EC/EM/TT link it; nc/logs.f is the 10-argument Sierra rule; the rest are
# the 7-argument Region-5 rule with per-build IMAP and special species).
# =============================================================================

include("legacy_vol_tables.jl")

struct LegacyVolTab
    cfveqs::Matrix{Float32}     # CFVEQS(7,MAXSP)  — CUBRDS (<v>/cubrds.f), read by FFE's CFVOL only
    cfveql::Matrix{Float32}     # CFVEQL(7,MAXSP)
    ictran::Vector{Int32}
    ctran::Vector{Float32}
    bfveqs::Matrix{Float32}     # BFVEQS(7,MAXSP)
    bfveql::Matrix{Float32}     # BFVEQL(7,MAXSP)
    ibtran::Vector{Int32}
    btran::Vector{Float32}
    allen::Bool
    floor_nz::Bool
    d2hbrk::Vector{Float32}
    cofbvs::Vector{Float32}
    hdratm::Vector{Float32}
    logs_kind::Symbol           # :r5, :zero, :nc, :none (ls/bfvol.f: METHB 5 ⇒ RETURN, BBFV 0)
    imap::Vector{Int32}
    bvl_sp::Vector{Int}
    pow_sp::Vector{Int}
end

_lv_f32(v) = Float32[parse(Float32, x) for x in v]

function _lv_tab(d::Dict{String,Any})
    msp = d["maxsp"]
    m(k) = reshape(_lv_f32(d[k]), 7, msp)
    allen = d["allen"]
    return LegacyVolTab(m("CFVEQS"), m("CFVEQL"), Vector{Int32}(d["ICTRAN"]), _lv_f32(d["CTRAN"]),
                        m("BFVEQS"), m("BFVEQL"), Vector{Int32}(d["IBTRAN"]), _lv_f32(d["BTRAN"]), allen,
                        d["floor_nonzero_only"],
                        allen ? _lv_f32(d["D2HBRK"]) : Float32[], allen ? _lv_f32(d["COFBVS"]) : Float32[],
                        allen ? _lv_f32(d["HDRATM"]) : Float32[],
                        Symbol(d["logs_kind"]), Vector{Int32}(get(d, "IMAP", Int32[])),
                        Vector{Int}(d["logs_bvl_sp"]), Vector{Int}(d["logs_pow_sp"]))
end

const LEGACY_VOL_TABS = Dict{String,LegacyVolTab}(k => _lv_tab(v) for (k, v) in _LV_RAW)

# The VARACD 'CS'/'LS'/'NE' test of ie/vols.f:185-186/:372 (METHC/METHB 5 ⇒ NATCRS there; SN is not in it).
@inline _lv_r9(v) = v isa Northeast || v isa CentralStates || v isa LakeStates

# The builds whose VOLS dispatches METHC/METHB (ie/vols.f, organon/vols.f). BC (canada/bc/vols.f: always its Kozak CFVOL,
# METHC 4 only) and ON (canada/on/vols.f, no initre remap: ontario/volume.jl) are separate; under FIAVBC the VOLUME/BFVOLUME keywords are
# refused (initre.f:4791-4797, FVS49) so METHC/METHB keep their defaults.
@inline _lv_applies(s::StandState) =
    !(s.variant isa BritishColumbia || s.variant isa Ontario) && !s.control.fia_nvb

"ie/vols.f:184-196 — true when the species' cubic method is not NATCRS (CFVOL ⇒ zero CFV/MCFV/SCFV)."
@inline function lv_cubic_legacy(s::StandState, sp::Integer)
    m = s.control.sp_methc[sp]
    return !(m == 6 || m == 10 || (m == 5 && _lv_r9(s.variant)))
end
"ie/vols.f:371-390 — true when the species' board method is BFVOL (not NATCRS)."
@inline function lv_board_legacy(s::StandState, sp::Integer)
    m = s.control.sp_methb[sp]
    return !(m == 6 || m == 9 || (m == 5 && _lv_r9(s.variant)))
end
# sitset.f: VEQNNC is filled only for METHC 6/9 (10 ⇒ NVBEQDEF; CS/LS/NE also 5) unless VOLEQNUM set it (initre.f:5013).
@inline function lv_veqnnc_blank(s::StandState, sp::Integer)
    m = s.control.sp_methc[sp]
    (m == 6 || m == 9 || m == 10 || (m == 5 && _lv_r9(s.variant))) && return false
    return isempty(_voleqnum_ov(s.control.voleq_cf, sp))
end
# The same for VEQNNB and METHB 6/9 (10 does not exist; CS/LS/NE also 5).
@inline lv_veqnnb_blank(s::StandState, sp::Integer) =
    lv_board_legacy(s, sp) && isempty(_voleqnum_ov(s.control.voleq_bf, sp))
"Any species in this stand on a legacy cubic or board method (the fast exit for the common all-NVEL stand)."
function lv_any(s::StandState)
    _lv_applies(s) || return false
    n = nspecies(s.variant)
    @inbounds for sp in 1:n
        (lv_cubic_legacy(s, sp) || lv_board_legacy(s, sp)) && return true
    end
    return false
end

# ---------------------------------------------------------------------------------------------------------------------
# BFVOL (<v>/bfvol.f) — the reachable branches. D, H (NORMHT/100 for a top-killed tree, ie/vols.f:146), D2H = D*D*H
# (ie/vols.f:153). Returns BBFV; BTKFLG is .TRUE. on every reachable branch (bfvol.f :30/:300, ls/bfvol.f :30).
# ---------------------------------------------------------------------------------------------------------------------
function bfvol_legacy(s::StandState, sp::Integer, d::Float32, h::Float32, d2h::Float32 = d * d * h)::Float32
    tab = LEGACY_VOL_TABS[variant_code(s.variant)]
    c = s.control
    if c.sp_methb[sp] == 5                                   # bfvol.f:101-102 IF(METHB.EQ.5) GO TO 300
        itd = Int32(min(unsafe_trunc(Int, c.sp_bf_topd[sp] + 0.5f0), 100))   # bfvol.f:291-292 ITD=INT(BFTOPD+.5) ≤ 100
        tab.logs_kind === :r5 && return _lv_logs_r5(tab, sp, d, h, itd, c.sp_bf_dbhmin[sp], c.sp_bf_stump[sp])
        tab.logs_kind === :nc && return _lv_logs_nc(sp, d, h, itd, c.sp_dbh_min[sp], c.sp_bf_dbhmin[sp],
                                                    c.sp_bf_stump[sp])
        return 0f0                                           # em/logs.f BV=0 ; ls/bfvol.f:300 RETURN (BBFV=0)
    end
    # (METHB 3/4 — the Region-6 log rules, RXDIBS+SCALEF — and 2/7 are remapped to 6 at keyword read: unreachable.)
    bftopd = c.sp_bf_topd[sp]                                # (D2H is VOLS's, formed before NATCRS can change H)
    tsize = tab.ibtran[sp] > 0 ? d2h : d                     # bfvol.f:112-113
    vt = 0f0
    if tab.allen
        # bfvol.f:118-150 Allen-Adams-Prausa: top volume VT (and, below the D2H breakpoint, the whole BBFV)
        hdrata = h / d
        id = unsafe_trunc(Int, d - 0.5f0); id > 100 && (id = 100)
        itd = unsafe_trunc(Int, bftopd - 0.5f0); itd > 100 && (itd = 100)
        cof = tab.cofbvs[sp]; hd = tab.hdratm
        if !(d2h > tab.d2hbrk[sp])
            vt = -(cof * (bftopd * bftopd * bftopd * hd[itd] - 80.0f0) * sqrt(hdrata / hd[id])) -
                 (bftopd * bftopd - 4.0f0) * 0.12153f0
            bbfv = cof * d2h + vt
            return _lv_floor(tab, bbfv)
        end
        dtopk = 0.4f0 * d
        dtopk < 4.0f0 && (dtopk = 4.0f0); dtopk > 8.0f0 && (dtopk = 8.0f0)
        ivtd = unsafe_trunc(Int, dtopk - 0.5f0)
        vt = cof * sqrt(hdrata / hd[id]) * (dtopk * dtopk * dtopk * hd[ivtd] - bftopd * bftopd * bftopd * hd[itd]) -
             (dtopk * dtopk - bftopd * bftopd) * 0.12153f0
    end
    q = tsize >= tab.btran[sp] ? tab.bfveql : tab.bfveqs    # bfvol.f:152-167 (label 20 ⇒ BFVEQL)
    bbfv = vt + q[1, sp] + q[2, sp] * d + q[3, sp] * d * h + q[4, sp] * d2h +
           q[5, sp] * fpow(d, q[6, sp]) * fpow(h, q[7, sp])
    return _lv_floor(tab, bbfv)
end
# bfvol.f:172 IF(BBFV.LT.10.0) BBFV=10.0 ; cr/wc/ls bfvol.f IF(BBFV.LT.10.0 .AND. BBFV.NE.0.) BBFV=10.0
@inline _lv_floor(tab::LegacyVolTab, b::Float32) = (b < 10.0f0 && (!tab.floor_nz || b != 0f0)) ? 10.0f0 : b

# Region-5 board-foot log rule (ie/logs.f — ak ci kt so ut wc ws logs.f differ only in IMAP and the special species).
const _LV_TPCF1 = (1.01959f0, 1.06932f0, 1.07134f0, 1.02929f0, 1.09262f0, 1.07588f0)
const _LV_TPCF2 = (0.33567f0, 0.41563f0, 0.47216f0, 0.33401f0, 0.36530f0, 0.35378f0)
const _LV_XPS   = (0.95204f0, 0.92368f0, 0.89659f0, 0.95411f0, 0.94976f0, 0.95222f0)
const _LV_SF    = (1.249f0, 1.608f0, 1.854f0, 2.410f0, 1.160f0, 1.400f0, 1.501f0, 2.084f0)   # SF(4,2) column-major
@inline _lv_sf(idu::Integer, n::Integer) = _LV_SF[idu + 4 * (n - 1)]
# logs.f statement function DIBAHI(HI,HT,B1,B2,D,X)=D*(B1+B2*ALOG(1.-X*(HI/HT)**(1./3.)))
@inline _lv_dibahi(hi::Float32, ht::Float32, b1::Float32, b2::Float32, d::Float32, x::Float32) =
    d * (b1 + b2 * flog(1.0f0 - x * fpow(hi / ht, 1.0f0 / 3.0f0)))

function _lv_logs_r5(tab::LegacyVolTab, isp::Integer, dbh::Float32, ht::Float32, ibcd::Int32, bdmin::Float32,
                     stmp::Float32)::Float32
    if isp in tab.bvl_sp                                     # logs.f:21-25 (WS CASE(4), AK ISP 11)
        bvl = -5.66831f0 + 2.21035f0 * flog(dbh) + 0.91921f0 * flog(ht)
        return fexp(bvl)
    end
    if isp in tab.pow_sp                                     # logs.f:26-30 (WS CASE(28:33,40,43), AK ISP 9)
        bv = 0.00124f0 * fpow(dbh, 2.68f0) * fpow(ht, 0.424f0)
        return bv * 5.0f0
    end
    slnv = 16.3f0; trim = 0.3f0
    jsp = tab.imap[isp]
    b1 = _LV_TPCF1[jsp]; b2 = _LV_TPCF2[jsp]; xps = _LV_XPS[jsp]
    dtop = Float32(ibcd)
    (dbh <= dtop || dbh < bdmin) && return 0f0
    z1 = fexp((dtop / dbh - b1) / b2) - 1.0f0
    q = z1 / (-xps)
    htm = q * q * q * ht - stmp                              # (Z1/(-XPS))**3*HT - STMP
    htm <= 0.5f0 * slnv && return 0f0
    nlogs = unsafe_trunc(Int, htm / slnv - 1.0f0)          # NLOGS=INT(HTM/SLN -1.)
    bv = 0f0; s1 = slnv; ah = 0f0; item = 1
    nlogs <= 0 && @goto l80
    @label l60
    for j in 1:nlogs                                         # logs.f DO 70
        hi = Float32(j) * s1 + ah
        du = _lv_dibahi(hi, ht, b1, b2, dbh, xps)
        frac = (s1 - trim) / 16.0f0
        if du <= 9.0f0
            idu = unsafe_trunc(Int, du + 0.5f0 - 5.0f0)       # IDU = INT(DU+.5 -5.)
            idu <= 0 && (idu = 1)
            tbv = _lv_sf(idu, s1 < slnv ? 2 : 1) * s1
        else
            tbv = ((0.79f0 * du - 2.0f0) * du - 4.0f0) * frac
        end
        tbv = Float32(unsafe_trunc(Int, tbv / 10.0f0 + 0.5f0)) * 10.0f0   # TBV = INT(TBV/10. + .5) * 10.
        bv += tbv
    end
    item == 2 && return bv
    @label l80                                               # the top: one or two logs over the rest of HTM
    item = 2
    ah = Float32(nlogs) * slnv; ah <= 0f0 && (ah = 0f0)
    qtln = htm - ah
    nlogs = qtln < 1.5f0 * slnv ? 1 : 2
    s1 = qtln / Float32(nlogs)
    @goto l60
end

# nc/logs.f — the Sierra log rule NC's bfvol.f calls for METHB 5: CALL LOGS(D,H,ITD,ITD,DBHMIN,BFMIND,ISPC,BFSTMP,BBFV,…)
# (nc/bfvol.f:293-296). ICCD = IBCD = ITD, CUMIN = DBHMIN, BDMIN = BFMIND, CSTMP = BFSTMP; the cubic part (TV/IMAX) does
# not reach BV, but its HTM test can end the call first (label 20 with NX=1 ⇒ GO TO 100).
const _LV_NC_IPRGSP = (10, 2, 6, 3, 4, 9, 7, 1, 8, 11, 5, 12)          # nc/logs.f DATA IPRGSP
const _LV_NC_IMAP   = (1, 2, 3, 4, 5, 6, 7, 9, 9, 10, 11, 4)            # nc/logs.f DATA IMAP
const _LV_NC_TPCF   = ((1.01959f0, 0.33567f0), (1.06932f0, 0.41563f0), (1.07134f0, 0.47216f0), (1.02929f0, 0.33401f0),
                       (1.09262f0, 0.36530f0), (1.07588f0, 0.35378f0), (1.01959f0, 0.33567f0), (1.06932f0, 0.41563f0),
                       (1.01959f0, 0.33567f0))                           # nc/logs.f DATA TPCF(2,9)

function _lv_logs_nc(isp::Integer, dbh::Float32, ht::Float32, itd::Int32, cumin::Float32, bdmin::Float32,
                     cstmp::Float32)::Float32
    k = findfirst(==(isp), _LV_NC_IPRGSP)
    k === nothing && (k = 10)                                # nc/logs.f:43-49 no match ⇒ "SPECIES 10 USED" (I=10)
    jsp = _LV_NC_IMAP[k]
    isp == 5 && return 0.0006182f0 * fpow(dbh, 1.726f0) * fpow(ht, 1.265f0) * 5.0f0      # label 15
    isp == 7 && return 0.00124f0 * fpow(dbh, 2.68f0) * fpow(ht, 0.424f0) * 5.0f0         # label 16
    (isp == 8 || isp == 11) && return 0.000252f0 * fpow(dbh, 2.309f0) * fpow(ht, 1.211f0) * 5.0f0   # label 17
    iln = 16; trim = 0.3f0
    sln = Float32(iln) + trim                                # SLN=ILN+TRIM
    b1, b2 = _LV_NC_TPCF[jsp]
    xps = 1.0f0 - fexp(-b1 / b2)                             # XPS(M) = 1. - EXP(-TPCF(1,M)/TPCF(2,M))
    bv = 0f0
    nx = 1
    if !(dbh <= Float32(itd) || dbh < cumin)                 # the cubic pass (NX=1): only its HTM exit matters here
        z1 = fexp((Float32(itd) / dbh - b1) / b2) - 1.0f0
        q = z1 / (-xps)
        q * q * q * ht <= 0.5f0 * sln && return bv           # label 20: IF(HTM.LE.(.5*SLN))GOTO 100
    end
    (dbh <= Float32(itd) || dbh < bdmin) && return bv        # label 50
    z1 = fexp((Float32(itd) / dbh - b1) / b2) - 1.0f0
    q = z1 / (-xps)
    htm = q * q * q * ht
    htm <= 0.5f0 * sln && return bv
    nlogs = unsafe_trunc(Int, (htm - 1.0f0) / sln) - 1        # label 65: QLOGS=(HTM-1.)/SLN; NLOGS=INT(QLOGS)-1
    s1 = sln; ah = 0f0; item = 1
    nlogs <= 0 && @goto l80
    @label l68
    for j in 1:nlogs
        hi = Float32(j) * s1 + ah
        du = _lv_dibahi(hi, ht, b1, b2, dbh, xps)
        frac = (s1 - trim) / Float32(iln)
        if du <= 9.0f0
            # IDU = INT(DU + .5) - 5 with no lower bound (nc/logs.f): below a 5.5" small end SF(IDU,N) indexes before the
            # column — SF is stored column-major, so SF(IDU,2) for IDU in -3..0 is SF(4+IDU,1); SF(IDU≤0,1) lies before the
            # array (undefined in the Fortran; held at SF(1,1) here). Reachable only with a BFVOLUME board top < 5.5".
            idu = unsafe_trunc(Int, du + 0.5f0) - 5
            k = idu + 4 * ((s1 < sln ? 2 : 1) - 1)
            tbv = _LV_SF[clamp(k, 1, 8)] * s1
        else
            tbv = ((0.79f0 * du - 2.0f0) * du - 4.0f0) * frac
        end
        tbv = Float32(unsafe_trunc(Int, tbv / 10.0f0 + 0.5f0)) * 10.0f0
        bv += tbv
    end
    item == 2 && return bv
    @label l80
    item = 2
    ah = Float32(nlogs) * sln; ah <= 0f0 && (ah = 0f0)
    qtln = htm - ah - 1.0f0
    nlogs = qtln < 1.5f0 * sln ? 1 : 2
    s1 = qtln / Float32(nlogs)
    @goto l68
end

# ---------------------------------------------------------------------------------------------------------------------
# The western VOLS (ie/vols.f, organon/vols.f) on top of a variant kernel that ran NATCRS for every record: replace what
# the kernel produced for a species on a legacy method. D = the VOLS diameter the kernels use (t.dbh), H = NORMHT/100 for a
# top-killed record (ie/vols.f:152-153). The record-level PROB ≤ 0 skip is compute_volumes!'s.
#   cubic legacy:  CFV = MCFV = 0 (VOLS reads the zeroed TCF/MCF, :206/:291); HT2TD(IT,2) stays the VOLS-entry 0 unless
#                  the board section's NATCRS (board NVEL ∧ board gate) ran with a non-blank VEQNNC (METHC 9).
#                  SCFV is not assigned by the western VOLS (:207-208) — the kernel's value stands.
#   board legacy:  BBFV = BFVOL behind the board gate (:361-365, else 0); HT2TD(IT,1) = 0 (NATCRS's board call on a blank
#                  VEQNNB, or none at all); BFTOPK on a top-killed record with BFMAX = VMAX of the NATCRS cubic call
#                  (fvsvol.f:504) — none when the cubic method is legacy too (BFMAX stays 0, :174).
#   cubic legacy, board NVEL: the board is the board-section NATCRS's (= the kernel's) behind the gate, else 0 and
#                  HT2TD(IT,1) 0.
# ---------------------------------------------------------------------------------------------------------------------
function legacy_vols_west!(s::StandState)
    t = s.trees; c = s.control; sc = s.scratch
    merch = west_merch(c)
    @inbounds for i in 1:(t.n + t.ndead)
        i <= t.n && !(t.tpa[i] > 0f0) && continue
        sp = Int(t.species[i])
        sp >= 1 || continue                                  # (an unassigned record: no kernel volumes it either)
        lvc = lv_cubic_legacy(s, sp); lvb = lv_board_legacy(s, sp)
        (lvc || lvb) || continue
        d = t.dbh[i]; h = t.height[i]
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        gate = west_bf_ok(c, sp, d)
        if lvc
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            (!lvb && gate && !lv_veqnnc_blank(s, sp)) || (t.merch_top_cf[i] = 0f0)
        end
        # below the board gate with sawlog volume left over from a FIAVBC stand (GO TO 100, ie/vols.f:361): the board volume of the cubic NATCRS
        # call, which the kernel has stored; none after a legacy cubic method or with a blank VEQNNB
        if lvb && !lvc && !gate && west_bf_ok(c, sp, d, i)
            lv_veqnnb_blank(s, sp) && (t.bdft_vol[i] = 0f0; t.merch_top_bf[i] = 0f0)
            continue
        end
        if lvb
            (lvc || lv_veqnnb_blank(s, sp)) && (t.merch_top_bf[i] = 0f0)   # the cubic NATCRS makes the board call too
            bf = gate ? bfvol_legacy(s, sp, d, h) : 0f0
            if !lvc && tkill && bf > 0f0 && sc.lv_vmax[i] > 0f0
                bf = bftopk(merch, sp, d, sc.lv_h[i], bf, sc.lv_vmax[i], sc.lv_bark[i], Int(t.trunc[i]))
            end
            t.bdft_vol[i] = bf
        elseif !gate
            t.bdft_vol[i] = 0f0; t.merch_top_bf[i] = 0f0
        end
    end
    return s
end

# ECVOL (ecvol.f) under a legacy board method: VOLS clears BFLDIA/BFLVOL per record (ie/vols.f:135-138) and only a NATCRS
# board call refills them — blank under a legacy board method — so a record with BFV > 0 gets ECVOL's zeroed slot (no logs:
# ECHARV prices it without log grades). (Under a legacy cubic method MCFV = 0, so the cubic ECVOL is never called and the
# record's cubic slot is never priced — whatever the kernel stored there is unobservable.)
function legacy_vols_econ!(s::StandState, ecl)
    ecl === nothing && return
    t = s.trees
    @inbounds for i in 1:min(t.n, ecl.log_nlive)
        (t.tpa[i] > 0f0 && t.bdft_vol[i] > 0f0 && t.species[i] >= 1 && lv_board_legacy(s, Int(t.species[i]))) || continue
        ecl.tree_logs_bf[i] = NTuple{2,Float32}[]
    end
    return
end

# ---------------------------------------------------------------------------------------------------------------------
# FFE's FMSVOL (fire/base/fmsvol.f:132-141) dispatches the cubic method itself — and, unlike VOLS, USES what CFVOL/OCFVOL
# return (passed in its TCF/MCF slots). `fmsvol_legacy` = (VN, VM, CTKFLG) of that call, or `nothing` when FMSVOL runs NATCRS
# (METHC 6/10) — the callers' own per-family NATCRS paths — or for the OCFVOL kernels handled elsewhere:
#   METHC 5/8 ⇒ OCFVOL (vvolume/fvsvol.f:532-583): CS/LS/NE TWIGCF (r9_natcrs_cuft's ocfvol_r9); AK FVSBRUCEDEMARS,
#              CR FVSHANNBARE, NC FVSSIERRALOG (volume/*.f); every other build VN = VM = 0.
#   else    ⇒ CFVOL: ie/cfvol.f (kt/cfvol.f adds KTFCTR) — the CUBRDS regression VMAX and its Behre merch share; ls/cfvol.f
#              (CS/LS/NE/SN) regresses on CUBRDS that are all zero there ⇒ VN = VM = 0, CTKFLG .FALSE.
# BARK = BRATIO(JS,D,H) (fmsvol.f:108). (METHC 2/3, the RXDIBS log rules, are remapped to 6 at keyword read.)
# ---------------------------------------------------------------------------------------------------------------------
function fmsvol_legacy(s::StandState, sp::Integer, d::Float32, h::Float32)
    _lv_applies(s) || return nothing
    1 <= sp <= nspecies(s.variant) || return nothing
    m = s.control.sp_methc[sp]
    (m == 6 || m == 10) && return nothing
    v = s.variant
    if m == 5 || m == 8
        _lv_r9(v) && return nothing                               # TWIGCF: r9_natcrs_cuft
        v isa SoutheastAlaska && return ocfvol_brucedemars(s, sp, d, h, variant_bratio(s, Int(sp), d, h))
        v isa CentralRockies && return ocfvol_hannbare(s, sp, d, h)
        v isa Klamath && return ocfvol_sierralog(s, sp, d, h, variant_bratio(s, Int(sp), d, h))
        return (0f0, 0f0, false)                                  # fvsvol.f:569-573 CASE DEFAULT
    end
    (_lv_r9(v) || v isa Southern) && return (0f0, 0f0, false)
    return cfvol_legacy(s, sp, d, h, variant_bratio(s, Int(sp), d, h))
end

# ie/cfvol.f:59-111 (kt/cfvol.f + KTFCTR) for a regression method: (VN, VM, CTKFLG).
function cfvol_legacy(s::StandState, sp::Integer, d::Float32, h::Float32, bark::Float32)
    tab = LEGACY_VOL_TABS[variant_code(s.variant)]
    d2h = d * d * h
    tsize = tab.ictran[sp] > 0 ? d2h : d                       # cfvol.f: TSIZE = D, or D2H if ICTRAN > 0
    q = tsize < tab.ctran[sp] ? tab.cfveqs : tab.cfveql
    vmax = q[1, sp] + q[2, sp] * d + q[3, sp] * d * h + q[4, sp] * d2h + q[5, sp] * fpow(d, q[6, sp]) * fpow(h, q[7, sp])
    vmax < 0f0 && (vmax = 0f0)
    vn = vmax
    vn == 0f0 && return (0f0, 0f0, false)                       # IF(VN.EQ.0.) VM=0, CTKFLG=.FALSE.
    return (vn, _lv_behre_vm(s, sp, vmax, d, h, bark), true)
end

# The Behre merch share every legacy cubic shares (ie/cfvol.f:73-91, fvssierralog.f:105-123, fvsbrucedemars.f:55-73;
# kt/cfvol.f:81-85 KTFCTR first): VM for VMAX > 0.
function _lv_behre_vm(s::StandState, sp::Integer, vmax::Float32, d::Float32, h::Float32, bark::Float32)::Float32
    c = s.control
    ahat, bhat, lcone = behre_params(vmax, d, h, bark)          # BEHPRM(VMAX,D,H,BARK,LCONE)
    volt = behre(ahat, bhat, 0f0, 1f0)                           # VOLT = BEHRE(0.0,1.0)
    stump = 1f0 - c.sp_stump_ht[sp] / h
    (d < c.sp_dbh_min[sp] || d < c.sp_top_diam[sp]) && return 0f0
    dmrch = c.sp_top_diam[sp] / d
    htmrch = (bhat * dmrch) / (1f0 - ahat * dmrch)
    if s.variant isa Kootenai                                    # kt/cfvol.f:81-85: KTFCTR's merch ratio, when it has one
        rcf = kt_ktfctr(Int(sp), c.sp_top_diam[sp], d)
        rcf > 0f0 && return rcf * vmax
    end
    !lcone && return vmax * behre(ahat, bhat, htmrch, stump) / volt   # VM = VMAX*VOLM/VOLT
    s3 = stump * stump * stump                                   # S3 = STUMP**3 ; VOLM = S3 - HTMRCH**3
    return vmax * (s3 - htmrch * htmrch * htmrch)
end

# volume/fvssierralog.f (NC OCFVOL): the per-species Sierra log-rule total cubic, then the Behre merch share.
function ocfvol_sierralog(s::StandState, sp::Integer, d::Float32, h::Float32, bark::Float32)
    (d <= 0f0 || h <= 0f0) && return (0f0, 0f0, false)
    ld = flog(d); lh = flog(h)
    vn = sp == 1 || sp == 10 ? fexp(-6.5819f0 + 2.0022f0 * ld + 1.0598f0 * lh) :
         sp == 2             ? fexp(-6.0657f0 + 2.1126f0 * ld + 0.8635f0 * lh) :
         sp == 3 || sp == 12 ? fexp(-6.5807f0 + 1.8332f0 * ld + 1.1602f0 * lh) :
         sp == 4             ? fexp(-6.3998f0 + 1.9203f0 * ld + 1.0802f0 * lh) :
         sp == 5             ? 0.006732f0 * fpow(d, 1.96628f0) * fpow(h, 0.83458f0) :
         sp == 6             ? fexp(-5.8157f0 + 1.9023f0 * ld + 0.9114f0 * lh) :
         sp == 7             ? 0.00705381f0 * fpow(d, 1.97437f0) * fpow(h, 0.85034f0) :
         sp == 8 || sp == 11 ? 0.00588700f0 * fpow(d, 1.94165f0) * fpow(h, 0.86562f0) :
         sp == 9             ? fexp(-6.4929f0 + 1.9271f0 * ld + 1.0884f0 * lh) : 0f0
    vn < 0f0 && (vn = 0f0)
    vn == 0f0 && return (0f0, 0f0, false)
    return (vn, _lv_behre_vm(s, sp, vn, d, h, bark), true)
end

# volume/fvsbrucedemars.f (AK OCFVOL): Bruce & DeMars total cubic by size class — FVSOLDFST (D <= 3.5 or H < 18), FVSOLDGRO
# (D >= 9 and H > 40), FVSOLDSEC between — then the Behre merch share.
function ocfvol_brucedemars(s::StandState, sp::Integer, d::Float32, h::Float32, bark::Float32)
    vn = h <= 4.5f0 ? 0f0 : (d <= 3.5f0 || h < 18f0) ? _ak_fstgro(d, h) :
         (d >= 9f0 && h > 40f0) ? _fvsoldgro(d, h, s.control.sp_top_diam[sp], bark) : _fvsoldsec(d, h)
    vn == 0f0 && return (0f0, 0f0, false)
    return (vn, _lv_behre_vm(s, sp, vn, d, h, bark), vn > 0f0)
end
# fvsoldsec.f: LN(volume) <= 0 (a tree under 1 ft3) is returned as 0.
function _fvsoldsec(d::Float32, h::Float32)::Float32
    vn = -5.577f0 + 1.9067f0 * flog(d) + 0.9416f0 * flog(h)
    return vn <= 0f0 ? 0f0 : fexp(vn)
end
# fvsoldgro.f:197-227 PROF1, the spruce-hemlock profile. R**32 is dropped below R = 0.0655, where it underflows: stock FVS
# traps there (SIGFPE); this is the guarded routine of docs/patches/livecrash_ak_fvsoldgro_underflow.patch.
@inline function _oldgro_prof1(r::Float32, d::Float32, h::Float32)::Float32
    p15 = fpow(r, 1.5f0)
    r32 = r >= 0.0655f0 ? fpowi(r, 32) : 0f0
    p = p15 + (-(0.0052554f0 * h) + 0.000034947f0 * (h * h) + 0.104477f0 * h / d) * (p15 - fpowi(r, 3)) +
        (7.76807f0 / (d * d) - 0.0000094852f0 * (h * h) - 0.011351f0 * h / d) * (p15 - r32)
    return p < 0f0 ? 0f0 : p
end
# The integral of PROF1 (fvsoldgro.f:132-134), without the FV factor; R**33 likewise dropped below R = 0.079.
@inline function _oldgro_ff(r::Float32, d::Float32, h::Float32)::Float32
    p25 = 0.4f0 * fpow(r, 2.5f0)
    r33 = r >= 0.079f0 ? (1f0 / 33f0) * fpowi(r, 33) : 0f0
    return p25 + (-(0.0052554f0 * h) + 0.000034947f0 * (h * h) + 0.104477f0 * h / d) * (p25 - 0.25f0 * fpow(r, 4f0)) +
           (7.76807f0 / (d * d) - 0.0000094852f0 * (h * h) - 0.011351f0 * h / d) * (p25 - r33)
end
# FVSOLDGRO: the relative height R where PROF1 = TOPD**2/(BK*D**2) (10 secant steps on a fixed slope), then the volume from
# the stump ST to that height (CV4 = VS(2)-VS(NNN), SH(NNN) = HH(2)). Its Scribner/International sums are never returned.
function _fvsoldgro(d::Float32, h::Float32, topd::Float32, bk::Float32)::Float32
    st = d > 36f0 ? d / 36f0 : 1f0
    hh = h * (1f0 - (2f0 / 3f0) * (topd / d))
    dst = (topd * topd) / (bk * (d * d))
    dslo = dst - 0.00001f0; dshi = dst + 0.00001f0
    r = (h - hh) / (h - 4.5f0)
    ds = _oldgro_prof1(r, d, h)
    taper = (ds - _oldgro_prof1(0.9f0 * r, d, h)) / (0.1f0 * r)
    for _ in 1:10
        (ds > dslo && ds < dshi) && break
        r = r + (dst - ds) / taper
        ds = _oldgro_prof1(r, d, h)
    end
    hh = h - r * (h - 4.5f0)
    fv = 0.005454154f0 * (d * d) * (h - 4.5f0) * bk
    return _oldgro_ff((h - st) / (h - 4.5f0), d, h) * fv - _oldgro_ff((h - hh) / (h - 4.5f0), d, h) * fv
end

# volume/fvshannbare.f (CR OCFVOL): Hann-Bare (IEQMAP by forest) / the Chojnacky pinyon-juniper-oak forms (sp 12/16/22).
const _HB_IEQMAP = Int8[
     2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,   2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,   6, 7, 7, 7, 7, 7, 7, 6, 7, 7, 7,
     2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,   9,10,10,10,10,10,10, 9,10,10,10,   9,10,10,10,10,10,10, 9,10,10,10,
     9,10,10,10,10,10,10, 9,10,10,10,   9,10,10,10,10,10,10, 9,10,10,10,   1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
     1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,   6, 7, 7, 7, 7, 7, 7, 6, 7, 7, 7,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
     4, 5, 4, 4, 4, 4, 4, 4, 4, 5, 4,   1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,   1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
    -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,   2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,   2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,
     2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,   8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
     8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,   4, 5, 4, 4, 4, 4, 4, 4, 4, 5, 4,
    -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,  -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1]          # IEQMAP(11,38), column-major
const _HB_A0 = Float32[0.16089, 0.22547, 0.23720, 0.08107, 0.04831, 0.43837, 0.34113, 0.03270, 0.21090, 0.15778]
const _HB_A1 = Float32[0.0020325, 0.0021697, 0.0022112, 0.0019835, 0.0020497, 0.0017564, 0.0019180, 0.0023112,
                       0.0018400, 0.0020091]
const _HB_BN = Float32[1.5, 1.5, 1.0, 1.5, 1.5, 1.0, 1.5, 1.5, 1.0, 1.5]
const _HB_B0 = Float32[-0.21301, -0.26648, 0.01855, -0.12535, -0.13397, -0.08315, -0.18763, -0.23643, -0.18270, -0.18756]
const _HB_B1 = Float32[0.0049121, 0.0061290, 0.0007882, 0.0036042, 0.0065017, 0.0012190, 0.0067187, 0.0058021,
                       0.0012482, 0.0063265]
const _HB_B2 = Float32[0.0060606, 0.0074311, 0.0050551, 0.0054063, 0.0049022, 0.0054174, 0.0053645, 0.0060804,
                       0.0062448, 0.0060413]

function ocfvol_hannbare(s::StandState, sp::Integer, d::Float32, h::Float32)
    c = s.control
    ifor = Int(s.plot.forest_idx)
    row = ifor < 13 ? 3 : ifor - 12                              # IF(IFOR.LT.IGFOR) IEQMAP(3,..) ELSE IEQMAP(IFOR-12,..); IGFOR=13 (cr/blkdat.f:266)
    # IFOR 28 (Fort Apache 7704, cr/forkod.f) indexes row 16 of an 11-row array: Fortran reads the flat element
    # (ISPC-1)*11+16 — IEQMAP(5,ISPC+1) — which this mirrors (past the array end for ISPC 38: unmodelled, −1).
    k = (Int(sp) - 1) * 11 + row
    ieqn = 1 <= k <= length(_HB_IEQMAP) ? Int(_HB_IEQMAP[k]) : -1
    vn = 0f0; vm = 0f0
    if d >= 1f0 && h >= 1f0
        if 1 <= ieqn <= 10
            vn = _HB_A0[ieqn] + (_HB_A1[ieqn] * d * d * h)
            vn <= 0f0 && (vn = 0f0)
            topd = c.sp_top_diam[sp]
            if !(d < c.sp_dbh_min[sp] || d <= topd)
                vu = _HB_B0[ieqn] + (_HB_B1[ieqn] * ((topd * topd * topd) * h) / fpow(d, _HB_BN[ieqn])) + (_HB_B2[ieqn] * d * d)
                vu > vn || (vm = vn - vu)
            end
        else
            x = d * d * h / 1000f0
            if sp == 12
                vn = x <= 5f0 ? -0.07f0 + 2.51f0 * x + 0.098f0 * x * x : 7.29f0 + 2.51f0 * x - 24.53f0 / x
            elseif sp == 16
                vn = x <= 5f0 ? -0.05f0 + 2.48f0 * x + 0.057f0 * x * x : 4.24f0 + 2.48f0 * x - 14.29f0 / x
            elseif sp == 22
                vn = x <= 5f0 ? -0.068f0 + 2.4048f0 * x + 0.1383f0 * x * x : 6.571f0 + 2.4048f0 * x - 17.704f0 / x
            end
            vn < 0f0 && (vn = 0f0)
            vm = d < c.sp_dbh_min[sp] ? 0f0 : vn
        end
    end
    # OCFVOL's tail (vvolume/fvsvol.f:577-586): CTKFLG = VN > 0, VM floored at 0
    vn <= 0f0 && return (0f0, max(vm, 0f0), false)
    return (vn, max(vm, 0f0), true)
end
