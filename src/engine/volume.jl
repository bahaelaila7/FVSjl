# =============================================================================
# volume.jl — per-tree volume driver (VOLS / CFVOL, the SN R8 Clark path)
#
# Ported from: base/vols.jl (VOLS) + base/fvsvol.jl (CFVOL).
#
# For each live tree, select the merchantability product (sawtimber when
# DBH ≥ SCFMIND, else pulpwood), call the pure `_R8CLARK_VOL` taper model, and
# load the four per-tree volumes the .sum reports:
#   cuft_vol  (CFV)  = vol[1]                     — total cubic
#   merch_cuft_vol (MCFV) = vol[4]+vol[7] if D≥DBHMIN — merch cubic
#   saw_cuft_vol  (SCFV) = vol[4]      if D≥SCFMIND   — sawtimber cubic
#   bdft_vol  (BFV)  = vol[10]                    — board feet
# (snt01 has no defect; defect correction + the two-pass dead handling come later.)
# =============================================================================

# Curtis-Arney H-D parameters for `sp`, with the Fort Bragg (IFOR=20, htdbh.f:145)
# longleaf/loblolly overrides applied. `ifor` defaults to 0 (no override).
@inline function _htdbh_params(sd, sp::Integer, ifor::Integer)
    p2 = sd[:htdbh_p2][sp]; p3 = sd[:htdbh_p3][sp]
    p4 = sd[:htdbh_p4][sp]; db = sd[:htdbh_db][sp]
    if ifor == 20
        sp == 6  && (p2 = 110.3f0; p3 = 7.0670f0; p4 = -1.0420f0)
        sp == 8  && (p2 = 114.6f0; p3 = 4.1840f0; p4 = -0.6940f0)
        sp == 11 && (p2 = 623.9f0; p3 = 4.7396f0; p4 = -0.2763f0)
        sp == 13 && (p2 = 184.3f0; p3 = 4.2660f0; p4 = -0.5496f0)
    end
    return p2, p3, p4, db
end

# NE htdbh has a per-species choice (IWYKCA) of WYKOFF vs CURTIS-ARNEY (htdbh.f:452):
# Wykoff H = exp(HT1 + HT2/(D+1)) + 4.5. SN is Curtis-Arney only (no :htdbh_iwykca
# column → `_uses_wykoff` is false), so this is inert for SN.
@inline _uses_wykoff(sd, sp::Integer) =
    haskey(sd, :htdbh_iwykca) && sd[:htdbh_iwykca][sp] == 0f0

# Wykoff HT-DBH intercept/slope (HT1/HT2) for `sp`, applying the Allegheny NF (IFOR=3)
# Tech-Note-6 (Hough) overrides for 20 hardwood species (sitset.f:428-489). All 20 are
# Wykoff species (IWYKCA=0), so this only ever fires inside the `_uses_wykoff` path —
# i.e. NE-only; SN never reaches it (no :htdbh_iwykca column). `ifor` defaults to 0.
# The IFOR==3 block is the NE Allegheny NF Tech-Note-6 (Hough) override, keyed by NE species indices
# (sp26=RM, 30/31/33=Y/S/P-birch, 41=ash, 55=WO …). It MUST be gated to Northeast — CS (Hoosier) and LS
# also use forest index 3, where the SAME sp index is a DIFFERENT species (CS sp41=YP, LS sp41=QA), so
# applying these NE coefs there was wrong (LS aspen dubbed 64.2 ft vs live 52.2; CS elm — the earlier #99
# birch mis-group). `isne` gates it; non-NE variants fall through to their own base Wykoff coefs.
@inline function _htdbh_wykoff(sd, sp::Integer, ifor::Integer, isne::Bool = false)
    ht1 = sd[:htdbh_ht1][sp]; ht2 = sd[:htdbh_ht2][sp]
    if ifor == 3 && isne
        sp == 26  && (ht1 = 4.6839f0;  ht2 = -4.9622f0)   # red maple
        sp == 27  && (ht1 = 4.6354f0;  ht2 = -4.7168f0)   # sugar maple
        (sp == 30 || sp == 31 || sp == 33) && (ht1 = 4.4635f0; ht2 = -3.6456f0)  # yellow/sweet/paper birch
        sp == 40  && (ht1 = 4.5497f0;  ht2 = -4.6727f0)   # american beech
        (sp == 41 || sp == 42 || sp == 44) && (ht1 = 4.6804f0; ht2 = -4.5561f0)  # ash sp/white/green (=white ash)
        sp == 54  && (ht1 = 4.7614f0;  ht2 = -5.3776f0)   # black cherry
        (sp == 55 || sp == 60 || sp == 64 || sp == 67 || sp == 69) &&
            (ht1 = 4.9100f0; ht2 = -7.2941f0)             # white/scarlet/chestnut/N.red/black oak (=white oak)
        (sp == 71 || sp == 102 || sp == 106) && (ht1 = 4.4393f0; ht2 = -4.0711f0) # other-hw/serviceberry (=hophornbeam)
        sp == 93  && (ht1 = 4.6855f0;  ht2 = -4.8690f0)   # american basswood
        sp == 108 && (ht1 = 4.7614f0;  ht2 = -5.3776f0)   # pin cherry (=black cherry)
    end
    return ht1, ht2
end

"""
    eastern_wykoff_sp(s, sp) -> (ht1, ht2)
    eastern_wykoff_ht12(s) -> (ht1::Vector, ht2::Vector)

The Wykoff HT-DBH coefficients HT1/HT2 as SITSET/BLOCKDATA leave them for this stand, for the eastern variants'
NOHTDREG (LHTDRG) calibration: the cratet.f intercept fit + calibrated dub and the regent.f Wykoff small-tree branch.
SN: sn/sitset.f:662-842 (the `wykoff_ht1/ht2` table) with the Fort Bragg IFOR=20 overrides of sp 5/6/8/11/13
(sn/sitset.f:846-858). CS/LS: cs|ls/blkdat.f DATA HT1/HT2; NE: ne/sitset.f with the Allegheny IFOR=3 overrides —
the htdbh_ht1/ht2 columns via `_htdbh_wykoff` (one source with htdbh.f's IWYKCA=0 Wykoff form). Cold path: called
only when some species invoked LHTDRG.
"""
@inline function eastern_wykoff_sp(s::StandState, sp::Integer)
    ifor = Int(s.plot.forest_idx)
    if s.variant isa Southern
        ht1 = coef_col(s.coef, :wykoff_ht1)[sp]; ht2 = coef_col(s.coef, :wykoff_ht2)[sp]
        if ifor == 20                                                   # LOAD FORT BRAGG HT-DBH CONSTANTS (sitset.f:846-858)
            sp == 5  && (ht1 = 4.705f0; ht2 = -7.904f0)
            sp == 6  && (ht1 = 4.787f0; ht2 = -8.015f0)
            sp == 8  && (ht1 = 4.562f0; ht2 = -7.314f0)
            sp == 11 && (ht1 = 4.806f0; ht2 = -9.573f0)
            sp == 13 && (ht1 = 4.79f0;  ht2 = -8.5f0)
        end
        return ht1, ht2
    end
    return _htdbh_wykoff(s.coef.species, sp, ifor, s.variant isa Northeast)
end
function eastern_wykoff_ht12(s::StandState)
    n = s.variant isa Southern ? length(coef_col(s.coef, :wykoff_ht1)) : length(s.coef.species[:htdbh_ht1])
    ht1 = Vector{Float32}(undef, n); ht2 = Vector{Float32}(undef, n)
    @inbounds for sp in 1:n; ht1[sp], ht2[sp] = eastern_wykoff_sp(s, sp); end
    return ht1, ht2
end

"""
    regent_wykoff_ctx(s) -> ctx or nothing

The per-stand inputs of regent.f's NOHTDREG Wykoff small-tree branch — (LHTDRG, IABFLG, AA, HT2) — or `nothing` when
no species invoked LHTDRG (the default: no allocation, the inventory HTDBH inverse applies). Eastern variants only.
"""
@inline regent_wykoff_ctx(s::StandState) = any(s.control.ht_drag_sp) ?
    (s.control.ht_drag_sp, s.calib.ht_dbh_iabflg, s.calib.ht_dbh_aa, eastern_wykoff_ht12(s)[2]) : nothing

"""
    regent_wykoff_dk(ctx, sp, d, h, hk) -> (dk, dkk) or nothing

regent.f's Wykoff HT-DBH inverse for a small tree (sn/regent.f:294-305, cs :301-312, ls :302-313, ne :300-311), used
only when NOHTDREG calibrated the species (LHTDRG ∧ IABFLG≠1, regent.f:315-316): AX = AA (the cratet fit), BX = HT2,
DKK = BX/(ALOG(HK−4.5)−AX) − 1, DK = D when H ≤ 4.5 else BX/(ALOG(H−4.5)−AX) − 1. Returns `nothing` when the
inventory HTDBH inverse applies. ALOG = glibc logf (`flog`). The same DKK is REGENT(LESTB)'s establishment DBH.
"""
@inline function regent_wykoff_dk(ctx, sp::Integer, d::Float32, h::Float32, hk::Float32)
    ctx === nothing && return nothing
    lhtdrg, iabflg, aa, wht2 = ctx
    (!lhtdrg[sp] || iabflg[sp] == 1) && return nothing
    ax = aa[sp]; bx = wht2[sp]
    dkk = (bx / (flog(hk - 4.5f0) - ax)) - 1.0f0
    dk = h <= 4.5f0 ? d : (bx / (flog(h - 4.5f0) - ax)) - 1.0f0
    return (dk, dkk)
end

"HTDBH mode-0 predicted total height (ft) for `sp` at DBH `d` (htdbh.f)."
@inline function _htdbh_height(sd, sp::Integer, d::Float32, ifor::Integer = 0; isne::Bool = false)
    if _uses_wykoff(sd, sp)
        ht1, ht2 = _htdbh_wykoff(sd, sp, ifor, isne)
        return fexp(ht1 + ht2 / (d + 1f0)) + 4.5f0
    end
    p2, p3, p4, db = _htdbh_params(sd, sp, ifor)
    # htdbh.f:292-297 REAL*4: H = 4.5 + P2*EXP(-1.*P3*D**P4) (expf/powf)
    if d >= 3f0
        return 4.5f0 + p2 * fexp((-1f0 * p3) * fpow(d, p4))
    else
        hat3 = 4.5f0 + p2 * fexp((-1f0 * p3) * fpow(3f0, p4))
        return (hat3 - 4.51f0) * (d - db) / (3f0 - db) + 4.51f0
    end
end

"""
    curtis_arney_dbh(hbh, p2, p3, p4) -> D

The Curtis-Arney height-to-diameter inverse above the small-tree segment, for every variant that has one. `hbh` is
the height above breast height, `H-4.5`:
`D = EXP(ALOG((ALOG(H-4.5)-ALOG(P2))/(-1.*P3)) * 1./P4)` (cs/htdbh.f:429, bm/htdbh.f:169, ca:172, ec:354, nc:86,
pn:241,262, so:163, wc:315, ws:168, canada/on:349, ci/regent.f:1059,1069, tt/regent.f:885,895, ut/regent.f:444,454).
REAL*4, left to right: (ALOG(..)*1.)/P4, not ·(1/P4).

A height at or above the asymptote (H-4.5 >= P2) has no diameter on the curve, and ALOG of the non-positive ratio
stops live with SIGFPE. Only there this returns -1. REGENT treats a negative DK/DKK as "no diameter" already (its
Wykoff inverse gives one above that curve's asymptote): DG = HTG*0.2*BARK, or 0 in the CA-type branches
(docs/patches/livecrash_htdbh_inverse_west.patch). The eastern `_htdbh_dbh` clamps instead. The western case was raised by fvs-modern PR 157.
"""
@inline function curtis_arney_dbh(hbh::Float32, p2::Float32, p3::Float32, p4::Float32)::Float32
    ratio = hbh < p2 ? (flog(hbh) - flog(p2)) / (-1f0 * p3) : 0f0
    return ratio > 0f0 ? fexp((flog(ratio) * 1f0) / p4) : -1f0
end

"""
    smhtgf_effage(e, c3) -> EFFAGE

Effective age of a small tree on a Chapman-Richards site curve, `ALOG(e)/C3` with `e = (1-(C1/SI*H)**(1/C4))/C2`
({bm,ec,so}/smhtgf.f). A tree at or above the curve's asymptote SI/C1 has `e <= 0`. USFS guards that in one place, EC
western redcedar (ec/smhtgf.f:159-164, EFFAGE = 100.); the white pine cases (bm:97, ec:125, so:72) and SO redcedar
(so:206) have no guard and live stops with SIGFPE. jl uses the redcedar rule in all of them
(docs/patches/livecrash_smhtgf_effage.patch). Found while checking fvs-modern PR 157.
"""
@inline smhtgf_effage(e::Float32, c3::Float32)::Float32 = e > 0f0 ? flog(e) / c3 : 100f0

"""
HTDBH mode-1 inverse: dbh (in) from total height `h` (ft) for `sp` (htdbh.f kode 1).

`db_floor=true` applies the per-species DB (budwidth) floor `IF(MODE.NE.0 .AND. D.LT.DB)D=DB`
(NE htdbh.f:475 / CS:436 / LS) — WITHOUT it a Wykoff species just above breast height returns a
NEGATIVE dbh (e.g. LS sugar maple at H≈4.9 → −0.155), which the small-tree DG path then mis-handles
as a fallback. SN's htdbh.f has NO such floor, so SN keeps the default `db_floor=false`.
"""
@inline function _htdbh_dbh(sd, sp::Integer, h::Float32, ifor::Integer = 0; db_floor::Bool = false, isne::Bool = false)
    p2, p3, p4, db = _htdbh_params(sd, sp, ifor)   # db (budwidth) is a per-species array, valid for Wykoff species too
    d = if _uses_wykoff(sd, sp)
        ht1, ht2 = _htdbh_wykoff(sd, sp, ifor, isne)
        ht2 / (flog(h - 4.5f0) - ht1) - 1f0         # htdbh.f:463 (:331)
    else
        # htdbh.f:296-310 REAL*4: HAT3 = 4.5+P2*EXP(-1.*P3*3.0**P4); D = (ALOG(H-4.5)-ALOG(P2))/(-1.*P3);
        # D = EXP(ALOG(D)*1./P4) — logf/expf/powf, and (ALOG(D)*1.)/P4, not ·(1/P4). MEASURED FVSsn_g16 157577477010854
        # 1977: the REGENT DK/DKK of a 2.7" LP 1-2 ULP off ⇒ DG 0.3353589 live vs 0.3353593.
        hat3 = 4.5f0 + p2 * fexp((-1f0 * p3) * fpow(3.0f0, p4))
        if h >= hat3
            # cs|ls|ne|sn/htdbh.f as guarded in the oracles (docs/patches/livecrash_htdbh_inverse.patch): only
            # H-4.5 >= P2, the live SIGFPE, is clamped to 0.9999*P2, and D = 100 if that has no solution either.
            hbh = h - 4.5f0
            dca = curtis_arney_dbh(hbh < p2 ? hbh : 0.9999f0 * p2, p2, p3, p4)
            dca < 0f0 ? 100f0 : dca
        else
            ((h - 4.51f0) * (3f0 - db) / (hat3 - 4.51f0)) + db
        end
    end
    return (db_floor && d < db) ? db : d            # htdbh.f:343 IF(MODE.NE.0 .AND. D.LT.DB)D=DB
end

# (The duplicate volume-side bark_ratio + bark_coeffs.csv were removed: bark is now a
# single per-stand source, calib.bark_a/bark_b — see bark_and_bounds.jl / dgcons!.)

# DBH-class breakpoints for the segmented defect curves (vols.f DBHCLS).
const _DBHCLS = (0f0, 5f0, 10f0, 15f0, 20f0, 25f0, 30f0, 35f0, 40f0)

# ALGSLP (algslp.f): segmented-linear interpolation of defect column `sp` of `m` over the
# DBH breakpoints `x` at `xx`, flat-extrapolated beyond the ends. Reads the matrix column
# directly (no SubArray) to keep the volume loop allocation-free.
@inline function _algslp_col(xx::Float32, x::NTuple{9,Float32}, m::Matrix{Float32}, sp::Integer)
    @inbounds begin
        xx < x[1] && return m[1, sp]
        xx >= x[9] && return m[9, sp]
        for i in 1:8
            xx < x[i+1] && return m[i, sp] + (m[i+1, sp] - m[i, sp]) / (x[i+1] - x[i]) * (xx - x[i])
        end
        return m[9, sp]
    end
end

# Behre hyperbola taper (behprm.f / BEHRE) used to redistribute volume after a
# broken/killed top. `behre_params` returns the (AHAT,BHAT) hyperbola constants
# plus a cone flag; `behre` integrates the relative profile between two heights.
@inline function behre_params(vmax::Float32, d::Float32, h::Float32, bark::Float32)
    # Match behprm.f's EXACT left-to-right Float32 multiply order `.00545415*D*D*BARK*BARK*H`
    # (NOT d^2*bark^2 — `(d*d)*(bark*bark)` groups differently and drifts BHAT by 1 ULP, which the
    # 1/BHAT + log + sqrt in AHAT amplify into the broken-top cuft ±1). behprm is broken-top-only,
    # so this is inert for all normal trees.
    bhat = vmax / (0.00545415f0 * d * d * bark * bark * h)
    bhat > 0.95f0 && (bhat = 0.95f0)
    ahat = 0.44277f0 - 0.99167f0 / bhat - 1.43237f0 * flog(bhat) +
           1.68581f0 * sqrt(bhat) - 0.13611f0 * bhat * bhat   # `.13611*BHAT*BHAT` left-to-right; gfortran log (doctrine #8)
    lcone = false
    if abs(ahat) < 0.05f0
        lcone = true
        ahat = ahat < 0f0 ? -0.05f0 : 0.05f0
    end
    bhat = 1f0 - ahat
    bhat < 0.0001f0 && (bhat = 0.0001f0)
    return ahat, bhat, lcone
end

@inline function behre(ahat::Float32, bhat::Float32, l1::Float32, l2::Float32)
    alb1 = ahat * l1 + bhat
    alb2 = ahat * l2 + bhat
    return alb2 - alb1 - 2f0 * bhat * (flog(alb2) - flog(alb1)) -   # gfortran-identical log (doctrine #8)
           bhat * bhat / alb2 + bhat * bhat / alb1
end

"""
    cftopk(merch, sp, d, h, tcf, mcf, scf, vmax, bark, itht) -> (tcf, mcf, scf)

CFTOPK (cftopk.f): reduce total/merch/sawtimber cubic for a broken top at height
`itht/100` ft, using the Behre taper fit to the full-height tree. `merch` carries
the per-stand cubic merch standards (stmp/topd/scfstmp/scftop), so VOLUME keyword
overrides take effect. Pure.
"""
function cftopk(merch, sp::Integer, d::Float32, h::Float32,
                tcf::Float32, mcf::Float32, scf::Float32,
                vmax::Float32, bark::Float32, itht::Integer)
    ahat, bhat, lcone = behre_params(vmax, d, h, bark)
    pht = 0f0; dtrunc = 0f0
    if tcf > 0f0
        ahat + bhat <= 0f0 && return (0f0, 0f0, 0f0)              # next to no volume: BHAT = 1 - AHAT is rounded and FVS divides by zero
        volt = behre(ahat, bhat, 0f0, 1f0)
        pht = 1f0 - (Float32(itht) / 100f0) / h
        pht < 0f0 && (pht = 0f0)
        dtrunc = pht / (ahat * pht + bhat)
        if !lcone
            tcf = tcf * behre(ahat, bhat, pht, 1f0) / volt
        else
            tcf = tcf * (1f0 - pht^3)
        end
    end
    if mcf > 0f0
        stump = 1f0 - merch.stmp[sp] / h
        dmrch = merch.topd[sp] / d
        htmrch = (bhat * dmrch) / (1f0 - ahat * dmrch)
        if !lcone
            if dtrunc > dmrch
                mcf = mcf * behre(ahat, bhat, pht, stump) / behre(ahat, bhat, htmrch, stump)
            end
        else
            s3 = stump^3
            dtrunc > dmrch && (mcf = mcf * (s3 - pht^3) / (s3 - htmrch^3))
        end
        # A break below the stump (VOLUME with a high stump): BEHRE takes ALOG of a negative number and FVS stops (cftopk.f); nothing above the stump = 0
        isnan(mcf) && (mcf = 0f0)
        mcf > tcf && (mcf = tcf); mcf < 0f0 && (mcf = 0f0)
        if scf > 0f0
            stump = 1f0 - merch.scfstmp[sp] / h
            dmrch = merch.scftop[sp] / d
            htmrch = (bhat * dmrch) / (1f0 - ahat * dmrch)
            if !lcone
                if dtrunc > dmrch
                    scf = scf * behre(ahat, bhat, pht, stump) / behre(ahat, bhat, htmrch, stump)
                end
            else
                s3 = stump^3
                dtrunc > dmrch && (scf = scf * (s3 - pht^3) / (s3 - htmrch^3))
            end
            isnan(scf) && (scf = 0f0)
            scf > mcf && (scf = mcf); scf < 0f0 && (scf = 0f0)
        end
    end
    return tcf, mcf, scf
end

"""
    bftopk(merch, sp, d, h, bbfv, vmax, bark, itht) -> bbfv

BFTOPK (bftopk.f): reduce board-foot volume for a broken top at `itht/100` ft,
using the Behre taper and the per-stand board-foot merch limits (BFTOPD/BFSTMP,
overridable by BFVOLUME). Pure.
"""
function bftopk(merch, sp::Integer, d::Float32, h::Float32, bbfv::Float32,
                vmax::Float32, bark::Float32, itht::Integer)
    bbfv <= 0f0 && return bbfv
    ahat, bhat, lcone = behre_params(vmax, d, h, bark)
    pht = 1f0 - (Float32(itht) / 100f0) / h
    dtrunc = pht / (ahat * pht + bhat)
    bftopd = merch.bftopd[sp]
    if dtrunc > bftopd / d
        htmrch = (bhat * bftopd / d) / (1f0 - ahat * bftopd / d)
        stump = 1f0 - merch.bfstmp[sp] / h
        if lcone
            # bftopk.f:61-63: VOLM = STUMP**3-HTMRCH**3. ; VOLTK = STUMP**3. - PHT**3. — the REAL exponents `3.` are
            # glibc powf calls, the INTEGER `**3` an inline x*x*x (MEASURED OC 24061836010900 2022 DF D=54.6 broken
            # top: x*x*x everywhere gave BdFt 5520.8574 vs live 5520.8564).
            volm = stump^3 - fpow(htmrch, 3f0)
            voltk = fpow(stump, 3f0) - fpow(pht, 3f0)
            bbfv = bbfv * voltk / volm
        else
            bbfv = bbfv * behre(ahat, bhat, pht, stump) / behre(ahat, bhat, htmrch, stump)
        end
        isnan(bbfv) && (bbfv = 0f0)                                          # as in cftopk: a break below the stump
    end
    return bbfv
end

# ---------------------------------------------------------------------------------------------------------------------
# The per-species merch standards the western VOLS / NATCRS drivers read (ie/vols.f — compiled by all 20 western
# builds — organon/vols.f for OC/OP, vvolume/fvsvol.f NATCRS). VOLUME/BFVOLUME (initre.f) change them in the per-stand
# `Control.sp_*` copies; the kernels must read those copies, never a grinit constant.
#   fvsvol.f:164-167,265-282 CF call : STUMP=STMP, TOPDIAM=MTOPS=TOPD, PROD '02'
#   fvsvol.f:337-339          HT2TD(IT,2)=MAX(HT1PRD,HT2PRD) of the CF call when D ≥ DBHMIN
#   fvsvol.f:245-251,356-499 BF call (BFPFLG=0 outside R8/R9): VOLEQ=VEQNNB, STUMP=BFSTMP, MTOPP=BFTOPD (MTOPS stays
#                             TOPD), PROD '01', HT1PRD reset; D ≥ BFMIND ⇒ HT2TD(IT,1)=HT1PRD, BFMAX = its TVOL(1)
#   fvsvol.f:503-520          MCF = TVOL(4)+TVOL(7) only when D ≥ DBHMIN; BBFV = TVOL(2) only when D ≥ BFMIND
#   ie/vols.f:116-119         BFMIND, BFTOPD raised to ≥ 2.0 (VOLS entry — applied in _apply_readtime_volume_events!)
#   ie/vols.f:351-363         D < BFMIND .OR. D ≤ BFTOPD ⇒ BFV = 0 (GO TO 150: no BFTOPK, no board defect)
#   ie/cftopk.f / base/bftopk.f  CFTOPK on STMP/TOPD, BFTOPK on BFSTMP/BFTOPD.
@inline west_bf_ok(c, sp::Integer, d::Float32) = !(d < c.sp_bf_dbhmin[sp] || d <= c.sp_bf_topd[sp])
# … but with SCFV(I) > 0 the record goes to label 100 with the cubic NATCRS call's BBFV, set for D ≥ BFMIND only: record `i` of a
# stand after a FIAVBC one (`left_saw`, _compute_volumes_all!). FIAVBC itself: _fiavbc_override!.
@inline west_bf_ok(c, sp::Integer, d::Float32, i::Integer) = west_bf_ok(c, sp, d) ||
    (i <= length(c.fvb.left_saw) && c.fvb.left_saw[i] > 0f0 && d >= c.sp_bf_dbhmin[sp])

"""
    west_fw2_natcrs(eq, d, h, c, sp, htb; bark, iregn, board_cor, merch_opt, lbf, lft) -> (tcf, mcf, bf, htcf, htbf)

fvsvol.f NATCRS for a Flewelling FW2 profile equation (cr_fw2_vol) on the species' VOLUME/BFVOLUME standards: the CF
call (TOPD, STMP) gives TVOL(1) and TVOL(4)+TVOL(7) and HT1PRD → `htcf`; the BF call (BFTOPD, BFSTMP) gives TVOL(2) and
its HT1PRD → `htbf`. cr_fw2_vol already bucks the board on its own `bftopd`, so one call serves both whenever the two
stumps agree (identical numbers); a different BFSTMP needs the second call. Raw values — the caller applies the
DBHMIN/BFMIND gates (fvsvol.f:503-520) and the vols.f board gate. `htb` = a 2-slot scratch buffer.
"""
function west_fw2_natcrs(eq::AbstractString, d::Float32, h::Float32, c, sp::Integer, htb::Vector{Float32};
                         bark::Float32, iregn::Int, board_cor::Char = 'Y', merch_opt::Int = 22,
                         lbf = nothing, lft = nothing)
    topd = c.sp_top_diam[sp]; stump = c.sp_stump_ht[sp]
    bftopd = c.sp_bf_topd[sp]; bfstmp = c.sp_bf_stump[sp]
    if bfstmp == stump
        v = cr_fw2_vol(eq, d, h; bark = bark, topd = topd, bftopd = bftopd, stump = stump, iregn = iregn,
                       board_cor = board_cor, merch_opt = merch_opt, sf_hs = true, ht2td = htb,
                       log_bf = lbf, log_ft3 = lft)
        return v[1], v[4] + v[7], v[2], htb[1], htb[2]
    end
    v = cr_fw2_vol(eq, d, h; bark = bark, topd = topd, bftopd = topd, stump = stump, iregn = iregn,
                   board_cor = board_cor, merch_opt = merch_opt, sf_hs = true, ht2td = htb, log_ft3 = lft)
    htcf = htb[1]
    vb = cr_fw2_vol(eq, d, h; bark = bark, topd = bftopd, bftopd = bftopd, stump = bfstmp, iregn = iregn,
                    board_cor = board_cor, merch_opt = merch_opt, sf_hs = true, ht2td = htb, log_bf = lbf)
    return v[1], v[4] + v[7], vb[2], htcf, htb[2]
end

# CFTOPK/BFTOPK read the per-species STMP/TOPD and BFSTMP/BFTOPD (ie/cftopk.f:72-73, base/bftopk.f:46-55), i.e. the
# VOLUME/BFVOLUME-changed `Control.sp_*` copies (`west_merch(c)`) — the grinit constants these used to be hard-wired to
# (6.0 R4 / 4.5 BM / 5.0 NC) are only the defaults.
# legacy_vol.jl: record the VMAX/BARK/H a western kernel passed CFTOPK for top-killed record i (see Scratch.lv_vmax).
@inline function lv_note!(sc, i::Integer, vmax::Float32, bark::Float32, h::Float32)
    @inbounds (sc.lv_vmax[i] = vmax; sc.lv_bark[i] = bark; sc.lv_h[i] = h)
    return nothing
end

@inline west_merch(c) = (stmp = c.sp_stump_ht, topd = c.sp_top_diam, scfstmp = c.sp_scf_stump,
                         scftop = c.sp_scf_topd, bftopd = c.sp_bf_topd, bfstmp = c.sp_bf_stump)

"""
    r4_topkill(t, i, sp, d, h, bark, tcf, mcf, bf, merch) -> (tcf, mcf, bf)

Broken/killed-top volume reduction for the Region-4 western MAT/FW2 paths (fvsvol.f OCFVOL/OBFVOL entries
→ CFTOPK/BFTOPK). A top-killed tree (ITRUNC = `t.trunc[i]` > 0, H ≥ 4.5) has its FULL-height cubic + board
volume trimmed to the standing break height `ITRUNC/100` ft via the Behre taper. `bark` = start-of-cycle
BRATIO (uses the stashed `t.vol_bark[i]` when present). No-op for un-killed trees (the common path).
`merch` = `west_merch(control)`.
"""
@inline function r4_topkill(t, i::Integer, sp::Integer, d::Float32, h::Float32, bark::Float32,
                            tcf::Float32, mcf::Float32, bf::Float32, merch; sc = nothing, bfmax::Float32 = 0f0)
    (t.trunc[i] > 0 && tcf > 0f0 && h >= 4.5f0) || return (tcf, mcf, bf)
    bk = t.vol_bark[i] > 0f0 ? t.vol_bark[i] : bark
    vmx = tcf
    sc === nothing || lv_note!(sc, i, vmx, bk, h)
    tcf, mcf, _ = cftopk(merch, sp, d, h, tcf, mcf, 0f0, vmx, bk, Int(t.trunc[i]))
    bf = bftopk(merch, sp, d, h, bf, bfmax == 0f0 ? vmx : bfmax, bk, Int(t.trunc[i]))   # fvsvol.f:484,504 BFMAX
    return (max(tcf, 0f0), max(mcf, 0f0), max(bf, 0f0))
end

"""
    dub_missing_heights!(state)

CRATET height resolution (cratet.f:212-265): assign heights to trees missing one
and resolve the full ("normal") height of broken-top trees. Missing-height live
trees get the HTDBH curve height. Topkill trees (norm_ht<0) keep their broken
height but get `norm_ht` = full predicted height ×100 (≥ the standing height), and
a break point `trunc` (80% of standing height when none was supplied).
"""
function dub_missing_heights!(s::StandState)
    t = s.trees; sd = s.coef.species; ifor = Int(s.plot.forest_idx)
    isne = s.variant isa Northeast     # NE-only Allegheny (IFOR=3) HT-DBH overrides (variant-safe gate)
    iscr_dub = s.variant isa CentralRockies   # CR Black Hills (IMODTY 3) no-AA height dub (cratet.f:352)
    # NOHTDREG/LHTDRG (cratet.f:292-335): for each invoked species, fit the Wykoff HT-DBH INTERCEPT from its
    # measured-height trees — `AA = mean(log(H−4.5) − HT2/(D+1))` over trees with H>4.5, NORMHT≥0, D≥3; if ≥3 such
    # trees and AA≥0, set IABFLG=0 so the dub below uses the calibrated Wykoff curve instead of Curtis-Arney.
    # Gated on any LHTDRG species ⇒ fully inert for the default stand (the common path is untouched).
    lhtdrg = s.control.ht_drag_sp; aa = s.calib.ht_dbh_aa; iabflg = s.calib.ht_dbh_iabflg
    # `:wykoff_ht2` is the SN-only NOHTDREG/LHTDRG calibration column (its Wykoff HT2 intercept).
    # Read it ONLY when some species invoked LHTDRG — otherwise it is never used (the calibrated-Wykoff
    # branch below is gated on lhtdrg[sp]), and reading it would KeyError on a variant (NE) that has no
    # such column. The per-tree dub itself uses the variant-generic `_htdbh_height` (htdbh_* coefs).
    # IE's cratet AA-fit uses its blkdat Wykoff HT-DBH HT2 (`:ht2`); `:wykoff_ht2` is IE's separate SPROUT
    # column (≠ blkdat HT2) ⇒ using it gave AA 4.512 vs live 4.2112. Other variants keep `:wykoff_ht2`.
    # BM fits AA with its blkdat HT2 (bm/cratet.f BX=HT2(ISPC)); its CSV ht2/wykoff_ht2 are CR placeholders.
    # BC: canada/bc cratet.f BX=HT2(ISPC) — the blkdat HT2 or its becset.f BEC reparameterization (bc_ht_coefs), with
    # the metric fit form for LMHTDUB species (cratet.f:319-340).
    bc_ht = s.variant isa BritishColumbia ? bc_ht_coefs(s) : nothing
    inv_ht = any(lhtdrg) ? inventory_wykoff_ht12(s) : nothing
    ht2 = !any(lhtdrg) ? nothing : bc_ht !== nothing ? bc_ht[2] : s.variant isa BlueMountains ? BM_BLK_HT2 :
          s.variant isa EasternMontana ? EM_BLK_HT2 : s.variant isa CentralIdaho ? CI_BLK_HT2 :
          (s.variant isa Southern || s.variant isa CentralStates || s.variant isa LakeStates ||
           s.variant isa Northeast) ? eastern_wykoff_ht12(s)[2] :     # sn/cs/ls/ne cratet.f BX=HT2(ISPC) as SITSET left it
          inv_ht !== nothing ? inv_ht[2] :                          # AK CA EC NC OC ON OP PN SO WC blkdat HT2
          coef_col(s.coef, (s.variant isa InlandEmpire || s.variant isa Utah) ? :ht2 : :wykoff_ht2)
    # TT height-dubbing (tt/cratet.f CASE DEFAULT) uses its OWN Wykoff HT-DBH: H=exp(AX+HT2/(D+1))+4.5,
    # AX=AA(calibrated,IABFLG==0) else HT1(default); PP(sp10,D≤3) linear special. NOT the shared Curtis-Arney
    # `_htdbh_height` (TT defines no htdbh_p2/p3/p4). Load HT1/wykoff_ht2 unconditionally for TT.
    tt_ht1  = s.variant isa Teton ? coef_col(s.coef, :ht1) : nothing
    tt_wht2 = s.variant isa Teton ? coef_col(s.coef, :wykoff_ht2) : nothing
    # ut/cratet.f DO 130 (live) / DO 145 (dead) dub: AX = HT1 (AA when IABFLG==0), BX = HT2 — the BLOCKDATA HT1/HT2
    # (CSV :ht1/:ht2), never the HTDBH table; species 20/21 have their own inventory P2/P3/P4 form.
    ut_ht1 = s.variant isa Utah ? coef_col(s.coef, :ht1) : nothing
    ut_ht2 = s.variant isa Utah ? coef_col(s.coef, :ht2) : nothing
    # ie/cratet.f DO 145 (the CYCLE-0 DEAD records, II=IREC2..MAXTRE) dubs a missing height with the plain
    # Wykoff HT-DBH — `AX=HT1(ISPC)`, `BX=HT2(ISPC)`, `AX=AA(ISPC)` only when IABFLG==0 — with NO LHTDRG gate
    # and NO Curtis-Arney/HTDBH branch. That differs from the LIVE loop (DO 130), which jl was applying to both
    # partitions: a dead record whose species has no AA fit fell through to the Curtis-Arney dub. Measured on the
    # IE RD control stand: dead LM D=34.6 dubbed 80.99 vs live 61.72 (= exp(4.19200 − 5.16510/35.6) + 4.5), and
    # because the dead records feed the dead-inclusive AVH the whole stand's crowns — hence growth — shifted.
    ie_ht1 = s.variant isa InlandEmpire ? coef_col(s.coef, :ht1) : nothing
    ie_ht2 = s.variant isa InlandEmpire ? coef_col(s.coef, :ht2) : nothing
    if any(lhtdrg)
        nmax = length(lhtdrg)
        # FVS accumulates SUMX in REAL (Float32) (cratet.f:292-305); match the dtype.
        sumx = zeros(Float32, nmax); k1 = zeros(Int, nmax)
        # cratet.f DO 80 walks I3=ISCT(ISPC,1..2), I=IND1(I3) — the SUMX order (BC: IND1; others keep record order).
        @inbounds for i in 1:t.n
            sp = Int(t.species[i]); (1 <= sp <= nmax && lhtdrg[sp]) || continue
            h = t.height[i]; d = t.dbh[i]
            (h > 4.5f0 && t.norm_ht[i] >= 0 && d >= ht_fit_min_dbh(s.variant, sp)) || continue   # measured, sound, ≥3" (cratet.f:301) or 5"
            if bc_ht !== nothing                                            # BC cratet.f:319-340: SUMX=SUMX+YY-XX, left-assoc
                yy = bc_ht[3][sp] ? logf(h * 0.3048f0 - 1.3f0) : logf(h - 4.5f0)   # LMHTDUB: YY=ALOG(HM−1.3), XX=BX/(DM+1)
                xx = bc_ht[3][sp] ? ht2[sp] / (d * 2.54f0 + 1f0) : ht2[sp] / (d + 1f0)
                sumx[sp] = (sumx[sp] + yy) - xx
            else
                # cratet.f: XX = BX/(D+1.); YY = ALOG(H-4.5); SUMX = SUMX+YY-XX — (SUMX+YY)−XX with logf, REAL (Float32)
                bx = s.variant isa SouthCentralOregon ? so_htt2(sp, so_cratet_jcr(t.crown_pct[i])) : ht2[sp]   # so/cratet.f:289
                sumx[sp] = (sumx[sp] + flog(h - 4.5f0)) - bx / (d + 1f0)
            end
            k1[sp]   += 1
        end
        @inbounds for sp in 1:nmax
            (lhtdrg[sp] && k1[sp] >= 3) || continue
            a = sumx[sp] / Float32(k1[sp]); aa[sp] = a
            s.variant isa WestSierra && dbg(s, "CRATET", 1) && (dbg_saved(s)[Symbol(:ws_aa, sp)] = (a, sumx[sp], Float32(k1[sp])))
            a >= 0f0 && (iabflg[sp] = Int32(0))                            # IABFLG=0 ⇒ calibrated Wykoff
        end
    end
    # cratet.f dubs missing heights for the LIVE trees (DO loop @337) AND, identically, for the DEAD records
    # (DO 145 @417, II=IREC2..MAXTRE — same AA/HTDBH formula + top-kill handling). jl stores the dead block at
    # t.n+1 : t.n+t.ndead, so dub over BOTH partitions. The AA fit above stays live-only (FVS fits AA from live
    # measured trees, DO 15). The dead-tree heights don't enter the live .sum aggregate but DO feed the DG-
    # calibration backdating (which exposes the dead partition), so dubbing them keeps that calibration faithful.
    # BM: snapshot HT as read (before any dub) — bm/cratet.f:195 DENSE → AVH for the LSTART CROWN dub sees it.
    # Pre-dub heights for the shared CRATET-DENSE AVH (every variant's cratet.f runs that DENSE before CROWN).
    s.calib.cratet_ht_in = t.height[1:(t.n + t.ndead)]
    s.variant isa Kootenai && return kt_dub_missing_heights!(s)   # kt/cratet.f √D regression + SMHTRG (own dub)
    # cratet.f:308-309 "ONE LINE FIX FOR GROWTH METHOD 1 PROBLEM" (every variant's cratet.f but KT's — sn :320, ie :352,
    # bc :354, ak :326, oc :633 …): in the live species-summation loop a record that reaches label 70 with H≤0 or NORMHT≠0
    # (:310 sends H>0 ∧ NH=0 straight to 80) gets HTG(I)=0 when HT(I)≤0.1 — BEFORE the dub, the LSTART CROWN (:522) and the
    # IHTG conversion (:584). jl kept a missing-height record's input HTG ⇒ HF=H+HTG at the CROWN + the HTG calibration.
    @inbounds for i in 1:t.n
        h = t.height[i]
        (h <= 0f0 || (t.norm_ht[i] != Int32(0) && h <= 0.1f0)) && (t.ht_growth[i] = 0f0)
    end
    trace = dbg(s, "CRATET", 1) || (s.variant isa Ontario && dbg(s, "HTONT", 1)) ||
            (s.variant isa Union{CentralStates,LakeStates,Northeast,Ontario,Southern} && dbg(s, "HTDBH", 1)); hs = trace ? fill(NaN32, t.n + Int(t.ndead)) : Float32[]
    on_dead = (s.variant isa Ontario && (t.ndead > 0 || any(lhtdrg) || trace)) ? on_cratet_dead_density(s) : (0f0, 0f0, 0f0)
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; sp = t.species[i]
        tkill = t.norm_ht[i] < 0
        if t.height[i] > 0f0 && !tkill
            continue
        end
        # Cycle-0 DEAD records (cratet.f DO 145, IREC2..MAXTRE) take `IF(HT.GT.0 .AND. TKILL) GO TO 142`: a
        # top-killed dead tree WITH a measured height skips the dub and label 142 sets NORMHT=INT(HT*100+0.5) —
        # its measured height IS its normal height (bm/cratet.f:478,530-535; same in ie/em/sn/cr/ut). Only the LIVE
        # loop (DO 130, :428) always dubs NORMHT. Dubbing dead ones too gave broken-top snags a taller "normal"
        # height (e.g. LP D10 HT35 → NVEL HTTOT 45 vs live 35; FVS_TreeList Ht2TDCF 45.1 vs live 23.6).
        dead_measured = i > t.n && tkill && t.height[i] > 0f0
        # cratet.f:342-372: calibrated-Wykoff dub when LHTDRG[sp] & IABFLG==0, else the Curtis-Arney HTDBH dub.
        h_v = if dead_measured
            t.height[i]                                   # unused: label 142 takes the HT>0 branch below
        elseif d <= 0.1f0
            1.01f0
        elseif ie_ht1 !== nothing
            # ie/cratet.f:374-390 (DO 130, live) and DO 145 (dead): Wykoff only, AX = HT1 (AA when IABFLG==0), BX = HT2 —
            # the BLOCKDATA HT1/HT2, regardless of LHTDRG. The live loop used to fall to the generic HTDBH table
            # (PP 4.6024/-11.4693 vs blkdat 4.92880/-9.32795) ⇒ a broken-top PP D9.5 got NORMHT ~38 vs live ~61 ⇒
            # TCuFt 7.30 vs 8.88 (FIA IE 1856038964290487 2023).
            ax = iabflg[sp] == 0 ? aa[sp] : ie_ht1[sp]
            max(fexp(ax + ie_ht2[sp] / (d + 1f0)) + 4.5f0, 4.5f0)
        elseif ut_ht1 !== nothing
            # ut/cratet.f:426-462 (DO 130) = :522-558 (DO 145). Uncalibrated species fell to the generic HTDBH Wykoff
            # (UJ 4.192/-5.1651 ⇒ a broken-top D27.6 juniper's NORMHT 59.7 vs live 25.1 ⇒ CFTOPK TCuFt 49.03 vs 37.56;
            # FIA UT 2398951010690, live DEBUG `CRATET DUBBED HEIGHT: AX,BX,D,H= 3.20 -5.00 27.60 25.10`).
            ax = iabflg[sp] == 0 ? aa[sp] : ut_ht1[sp]; bx = ut_ht2[sp]
            hh = if sp == 20 || sp == 21
                if !lhtdrg[sp] || iabflg[sp] == 1
                    p2, p3, p4 = sp == 20 ? (1709.7229f0, 5.8887f0, -0.2286f0) : (76.5170f0, 2.2107f0, -0.6365f0)
                    d >= 3f0 ? 4.5f0 + p2 * fexp((-1f0 * p3) * fpow(d, p4)) :
                               ((4.5f0 + p2 * fexp((-1f0 * p3) * fpow(3f0, p4)) - 4.51f0) * (d - 0.3f0) / 2.7f0) + 4.51f0
                else
                    d < 5.0f0 ? 0.0994f0 + 4.9767f0 * d : fexp(ax + bx / (d + 1f0)) + 4.5f0
                end
            else
                fexp(ax + bx / (d + 1f0)) + 4.5f0
            end
            max(hh, 4.5f0)
        elseif bc_ht !== nothing
            # canada/bc cratet.f:377-393 (live, DO 130) and :445-460 (dead, DO 145): Wykoff only — AX = AA when
            # IABFLG==0 else HT1, BX = HT2 (blkdat or becset BEC); LMHTDUB species use the metric form
            # (EXP(AX+BX/(DM+1))+1.3)·MtoFT. Never the Curtis-Arney HTDBH (jl sent uncalibrated BC species there and fit
            # AA with the wykoff_ht2 column).
            ax = iabflg[sp] == 0 ? aa[sp] : bc_ht[1][sp]
            bc_ht[3][sp] ? (expf(ax + bc_ht[2][sp] / (d * 2.54f0 + 1f0)) + 1.3f0) * 3.28084f0 :
                           expf(ax + bc_ht[2][sp] / (d + 1f0)) + 4.5f0     # glibc EXP (FMath)
        elseif s.variant isa BlueMountains
            bm_cratet_dub(ifor, Int(sp), d, t.crown_pct[i], lhtdrg[sp], iabflg[sp], aa[sp])
        elseif s.variant isa EasternMontana
            # em/cratet.f:337-344 / DO 145: AX = AA when IABFLG==0 else the blkdat HT1; BX = blkdat HT2.
            ax = (lhtdrg[sp] && iabflg[sp] == 0) ? aa[sp] : EM_BLK_HT1[sp]
            max(fexp(ax + EM_BLK_HT2[sp] / (d + 1f0)) + 4.5f0, 4.5f0)   # REAL EXP = glibc expf (fexp), not Julia exp
        elseif s.variant isa CentralIdaho
            # ci/cratet.f:437-481 (live) / :556-570 (dead): Wykoff with the blkdat HT2 and AA = the fitted intercept
            # when calibrated else blkdat HT1, a D≤3 SMHD line, and MC's own curve — never Curtis-Arney HTDBH.
            # Measured: broken-top DF D5.1 NORMHT 28.72 (live) vs 29.66 (jl, CSV HT2 + fit) ⇒ FW2 TCF 1.603 vs 1.667.
            cal = lhtdrg[sp] && iabflg[sp] == 0
            ci_cratet_dub(Int(sp), d, cal ? aa[sp] : CI_BLK_HT1[sp], lhtdrg[sp], cal)
        elseif s.variant isa WestSierra
            # ws/cratet.f:428-496 (DO 130) / :550-618 (DO 145): Wykoff (AA when IABFLG==0), HTDBH override for the
            # CA-surrogates and MC, the R5 large-tree dub when uncalibrated with a site (ws_cratet_dub).
            ws_cratet_dub(Int(s.plot.forest_idx), Int(sp), d, iabflg[sp] == 0 ? aa[sp] : WS_BLK_HT1[sp],
                          iabflg[sp] != 0, lhtdrg[sp], Float32(s.plot.sp_site_index[sp]), i > t.n)
        elseif inv_ht !== nothing && ht_calibrated(s, sp)
            calibrated_height_dub(s, Int(sp), d, t.crown_pct[i], i > t.n, on_dead)
        elseif lhtdrg[sp] && iabflg[sp] == 0 && !(s.variant isa Teton)   # TT: its CASE dub below runs calibrated too
            fexp(aa[sp] + ht2[sp] / (d + 1f0)) + 4.5f0            # cratet.f H=EXP(AX+BX/(D+1.0))+4.5 (expf)
        elseif iscr_dub && Int(s.plot.model_type) == 3 && lhtdrg[sp] && iabflg[sp] == 1
            # cratet.f:352-360 — Black Hills (IMODTY 3, no AA fit): a distinct SI-driven logistic height
            # curve, NOT the Curtis-Arney/Wykoff dub. Without it, all-missing-height Black Hills ponderosa
            # dub ~8-10 ft low (⇒ TopHt + volume low).
            si = s.plot.sp_site_index[sp]
            if d > 0.5f0
                32.108633f0 * fpow(si, 0.276926f0) *
                    fpow(1f0 - fexp(-0.057766f0 * d), fpow(0.9844340f0, -0.169876f0)) + 4.5f0
            else
                (12.41173f0 + 0.04633f0 * si - 0.000158f0 * si * si) * d
            end
        elseif s.variant isa Teton
            # tt/cratet.f CASE DEFAULT dub: PP(sp10,D≤3) linear; else Wykoff exp(AX+BX/(D+1))+4.5,
            # AX=AA (calibrated) else HT1 (default), BX=wykoff_ht2.
            # tt/cratet.f:419-448 CASE(13,16) BI/MC: the inventory P2/P3/P4 form unless LHTDRG with IABFLG=0, which
            # takes D<5 ⇒ 0.0994+4.9767·D else the Wykoff form (FIA TT 195363896020004 broken-top BI D6.4: live
            # NORMHT 43.38 vs jl's Wykoff 51.31 ⇒ TCuFt +1.5%).
            if sp == 13 || sp == 16
                if !lhtdrg[sp] || iabflg[sp] == 1
                    p2, p3, p4 = sp == 16 ? (1709.7229f0, 5.8887f0, -0.2286f0) : (76.5170f0, 2.2107f0, -0.6365f0)
                    d >= 3f0 ? 4.5f0 + p2 * fexp((-1f0 * p3) * fpow(d, p4)) :
                               ((4.5f0 + p2 * fexp((-1f0 * p3) * fpow(3f0, p4)) - 4.51f0) * (d - 0.3f0) / 2.7f0) + 4.51f0
                else
                    d < 5.0f0 ? 0.0994f0 + 4.9767f0 * d : fexp(aa[sp] + tt_wht2[sp] / (d + 1f0)) + 4.5f0
                end
            elseif sp == 10 && d <= 3.0f0 && i <= t.n          # live loop only: the dead DO 145 CASE DEFAULT has no PP special
                # tt/cratet.f:451-452 — whether or not the PP Wykoff intercept was calibrated (it used to fall to the
                # calibrated-Wykoff branch above: synthetic TT stand, PP D2.6 dub 8.48 jl vs 12.60 FVStt_up).
                1.74189f0 + 4.17687f0 * d
            elseif lhtdrg[sp] && iabflg[sp] == 0
                fexp(aa[sp] + tt_wht2[sp] / (d + 1f0)) + 4.5f0     # tt/cratet.f:454 AX=AA (REAL EXP = expf)
            else
                fexp(tt_ht1[sp] + tt_wht2[sp] / (d + 1f0)) + 4.5f0
            end
        elseif s.variant isa SoutheastAlaska
            ak_htdbh_dub(Int(sp), d)   # ak/cratet.f Curtis-Arney INVENTORY-EQN dub (LHTDRG=false)
        elseif s.variant isa WestCascades
            # wc/cratet.f:375-377 — WC LHTDRG=.FALSE. for all species ⇒ ALL missing-height dubbing
            # uses the FOREST-DEPENDENT Curtis-Arney HTDBH (MODE=0), not the shared single-table _htdbh_height.
            wc_htdbh_height(_wc_htdbh_ifor(Int(s.plot.forest_idx)), Int(sp), d)
        elseif s.variant isa PacificNorthwest
            pn_htdbh_height(_pn_htdbh_ifor(Int(s.plot.forest_idx)), Int(sp), d)
        elseif s.variant isa EastCascades
            # ec/cratet.f LHTDRG=.FALSE. all species ⇒ forest-dependent Curtis-Arney HTDBH (MODE=0).
            ec_htdbh_height(ec_htdbh_ifor(s.plot), Int(sp), d)
        elseif s.variant isa OregonCoast
            # oc/cratet.f:679-684 — OC LHTDRG=.FALSE. all species ⇒ HTDBH (CA-family Curtis-Arney)
            # is the actual missing-height dub (overwrites the Wykoff H). IFOR unused (C8).
            oc_htdbh_height(Int(sp), d)
        elseif s.variant isa Olympic
            # op/cratet.f:692-694 — OP LHTDRG=.FALSE. all species ⇒ HTDBH MODE=0 (forest-dependent
            # Curtis-Arney, op/htdbh.f == pn/htdbh.f). ORGANON trees are dubbed earlier in PREPARE
            # (op_organon_prepare!); only the FVS-native missing-height records reach here.
            op_htdbh_height(Int(s.plot.forest_idx), Int(sp), d)
        elseif s.variant isa CentralCalifornia
            # ca/cratet.f LHTDRG=.FALSE. all species ⇒ HTDBH (Curtis-Arney) missing-height dub. IFOR unused.
            ca_htdbh_height(Int(sp), d)
        elseif s.variant isa SouthCentralOregon
            # so/cratet.f LHTDRG=.FALSE. all species ⇒ forest-dependent Curtis HTDBH (MODE=0) — except WJ/WB/AS
            # (ISPC 11/16/24), which bypass HTDBH (:415 `GO TO 105`, :532 `GO TO 106`) and keep the blkdat Wykoff
            # EXP(HT1+HT2/(D+1))+4.5. jl sent them to HTDBH (P2=0 ⇒ 4.5 ft) ⇒ a broken-top AS/WB/WJ lost its normal
            # height (NORMHT fell back to the broken HT) ⇒ volume far low (WB D9.6: TCF 5.86 vs live 6.71).
            so_wykoff_nohtdbh(Int(sp)) ? so_wykoff_dub(Int(sp), d, iabflg[sp] == 0 ? aa[sp] : nothing) :
                                         so_htdbh_height(Int(s.plot.forest_idx), Int(sp), d)
        elseif s.variant isa Ontario
            # on/cratet.f LHTDRG=.FALSE. all species ⇒ HTDBH MODE=0 (Wykoff/Curtis-Arney) default-coefficient
            # dub. Reaches here for missing / broken-top heights (which drop the measured H). The cycle-0 DEAD
            # records (DO 145, :398-418) take the Penner HTONT(ISPC,D,RMSQD,BA,H) only — no HTDBH override — with the
            # RMSQD/BA the CRATET backdating DENSE left (on_cratet_dead_density).
            i > t.n ? on_htont(Int(sp), d, on_dead[1], on_dead[2], on_dead[3]) : _on_htdbh_height(Int(sp), d)
        elseif s.variant isa Klamath
            # nc/cratet.f LHTDRG=.FALSE. all species ⇒ HTDBH MODE=0 (SISKIY Curtis-Arney, nc_htdbh_h). NC has
            # no :htdbh_p2 blockdata column, so the generic `_htdbh_height` below would dub a too-short height:
            # harmless for measured-height trees (H kept) but on BROKEN-TOP trees it clamped NORMHT to the
            # recorded (broken) height ⇒ 16-31% low cubic/board volume on large old redwood (crosswalk-exposed).
            nc_htdbh_h(Int(sp), d)
        else
            _htdbh_height(sd, sp, d, ifor; isne = isne)
        end
        # cratet.f:352-354: the D≤0.1 seedling case sets H=1.01 and `GO TO 115`, SKIPPING the 4.5 floor —
        # so a seedling keeps 1.01 ft (sub-breast-height). Only the Curtis-Arney/Wykoff branches (D>0.1) are
        # floored at 4.5. Without the `d>0.1` guard the floor clobbers 1.01→4.5, inflating dubbed seedling
        # heights and the AVH top-height on seedling-heavy stands (live-confirmed: DBH 0.1 → HT 1.01).
        trace && !dead_measured && (hs[i] = h_v)
        d > 0.1f0 && h_v < 4.5f0 && (h_v = 4.5f0)
        if !tkill
            t.height[i] = h_v
        else
            # cratet.f:381-397: NORMHT/ITRUNC use Fortran INT() = truncate-toward-zero (round-half-UP via +0.5),
            # NOT Julia round() (round-half-to-EVEN) — they diverge by 1 when x is an odd integer.
            t.norm_ht[i] = dead_measured ? trunc(Int32, t.height[i] * 100f0 + 0.5f0) :   # :531-532
                                           trunc(Int32, h_v * 100f0 + 0.5f0)
            if t.trunc[i] == 0
                if t.height[i] > 0f0
                    t.trunc[i] = trunc(Int32, 80f0 * t.height[i] + 0.5f0)
                else
                    t.trunc[i] = trunc(Int32, 80f0 * h_v + 0.5f0)
                    t.height[i] = h_v
                end
            else
                if t.height[i] > 0f0
                    t.height[i] < Float32(t.trunc[i]) * 0.01f0 &&
                        (t.height[i] = Float32(t.trunc[i]) * 0.01f0)
                else
                    t.height[i] = Float32(t.trunc[i]) * 0.01f0
                end
            end
            Float32(t.norm_ht[i]) * 0.01f0 < t.height[i] &&
                (t.norm_ht[i] = trunc(Int32, t.height[i] * 100f0))
        end
    end
    # ci/cratet.f:416-418 keeps the fit's switch in a LOCAL `IABF` (REAL, declared :65) and never stores it: the COMMON
    # IABFLG stays grinit.f:112's 1 for every species, so ci/regent.f:1022 (AX=HT1) and estb/esuckr.f:302 never read
    # AA. The fit flag above served only this dub. (FIA CI 531013883126144: aspen AA 3.73 fitted ⇒ jl REGENT DK from
    # the AA curve, DG 2.5 = DGMX vs live 1.04 with HT1 4.442.)
    trace && (k0 = dbg_sec!(s, :dub); dbg_cratet_heights!(s, hs, on_dead); dbg_sec!(s, k0))
    s.variant isa CentralIdaho && fill!(iabflg, Int32(1))
    return s
end

"""
    init_merch_standards!(state)

Copy the variant's default merch standards (merch_specs.csv) into the per-stand
`Control.sp_*` arrays once, at LSTART. VOLUME / BFVOLUME then overwrite these
per-stand copies (never the shared coefficient tables), and the volume routines
read the copies — that is what makes the override keywords take effect. The copies
are bit-identical to the coef defaults, so an un-overridden stand is unchanged.
"""
function init_merch_standards!(s::StandState)
    s.control.merch_init && return s
    _init_merch_defaults!(s)
    s.control.fia_nvb && fiavbc_merch!(s)   # FIAVBC: zeroed cubic standards + cards + FIA defaults (initre.f:440)
    # VOLUME/BFVOLUME change the standards when the card is READ (initre.f, FVS 5d725206 — they are no longer
    # scheduled; SITSET only fills a standard that is still ≤0), so the inventory (cycle-0) volumes already use
    # them: replay the cards on top of the defaults. apply_volume_overrides! keeps
    # re-applying the same events each cycle (an idempotent overwrite).
    raw = rpt_on(s) ? (_mrep(s).e[:orgbf] = Any[nothing, nothing]) : nothing      # ORGTAB (cratet.f) prints BFMIND/BFTOPD ahead of VOLS's clamp
    _apply_readtime_volume_events!(s.control, s.variant, Int(s.plot.user_forest_code); raw = raw)
    return s
end

# <variant>/sitset.f runs AFTER the keywords and re-defaults a standard that is still ≤0 (`IF(SCFTOPD(ISPC).LE.0.) THEN
# …default…`), so a VOLUME/BFVOLUME value ≤0 for such a field leaves the default. Flags (DBHMIN, TOPD, SCFMIND, SCFTOPD,
# BFMIND, BFTOPD) per sitset.f; the grinit-defaulted variants (IE/EM/BM/CI/EC/KT/TT/UT/WS/BC) keep the card's value.
# MEASURED FVScs_up 1813567613290487 VOLUME …5 9.0 0.0: FVS_InvReference CFSawTopDia 5.0/7.6 (jl had 0 ⇒ MCuFt/SCuFt off).
const _SITSET_REDEF_ALL = (true, true, true, true, true, true)
_sitset_redef(::Union{SoutheastAlaska,CentralRockies,CentralStates,LakeStates,Klamath,Northeast,Olympic,PacificNorthwest,
                      Southern,WestCascades}) = _SITSET_REDEF_ALL
_sitset_redef(::Union{CentralCalifornia,OregonCoast,SouthCentralOregon}) = (false, true, false, true, false, true)
_sitset_redef(::Ontario) = (true, true, false, false, true, true)

# canada/on/sitset.f:344-359 "MINIMUM DBH VALUES, BY FOREST": (DBHMIN, BFMIND) of species `j` on `kodfor`, else the
# incoming values unchanged.
function _on_kodfor_min(j::Int, kodfor::Int, dbhmin::Float32, bfmind::Float32)
    if kodfor == 903
        if j <= 14 || j >= 68
            bfmind = 7.0f0; dbhmin = 4.0f0
        else
            dbhmin = 5.0f0; (j < 40 || j > 42) && (bfmind = 9.0f0)
        end
    elseif kodfor in (904, 910, 913, 915, 916)
        (j > 14 || j >= 68) && (dbhmin = 5.0f0)
    elseif kodfor == 907
        j > 14 && (dbhmin = 5.0f0)
        (40 <= j <= 42) && (bfmind = 9.0f0)
    end
    return dbhmin, bfmind
end
function _on_kodfor_mins!(c, kodfor::Int)
    @inbounds for j in eachindex(c.sp_dbh_min)
        c.sp_dbh_min[j], c.sp_bf_dbhmin[j] = _on_kodfor_min(j, kodfor, c.sp_dbh_min[j], c.sp_bf_dbhmin[j])
    end
    return c
end
_sitset_redef(::Any) = (false, false, false, false, false, false)
@inline _set_merch_redef!(c, a, isp, x::Float32, redef::Bool) = (redef && x <= 0f0) || _set_merch_sp!(c, a, isp, x)

"""
    frmcls_ifix(fc) -> Int

The form class as the volume library receives it: fvsvol.f:82/435 `CALL FORMCL(ISPC,IFOR,D,FC); IFC=IFIX(FC)`. FC is a
variant's formcl.f table value, or FRMCLS(ISPC) — the VOLUME/BFVOLUME field 6 (initre.f:1842/1874/1925/2012/2033/2065
`IF (LNOTBK(6)) FRMCLS(IS)=ARRAY(6)`) or the grinit default (`grinit_frmcls`). bm/ca/ec/nc/pn/so/wc/ie formcl.f use
FRMCLS when it is > 0 (each variant's `*_formcl(...; frmcls)`); base/formcl.f (ak/ci/cr/em/kt/tt/ut/ws/…) is FC = FRMCLS.
"""
@inline frmcls_ifix(fc::Real) = unsafe_trunc(Int, Float32(fc))

"""grinit.f `FRMCLS(I)` per variant: 32 (ak/grinit.f:96); 0 in the bm/bc/ca/ec/em/ie/nc/oc/op/pn/so/wc grinit (their
formcl.f tables apply while FRMCLS ≤ 0); 80 in every other grinit (ci/cr/kt/tt/ut/ws/sn/cs/ls/ne/on)."""
grinit_frmcls(v) = v isa SoutheastAlaska ? 32f0 :
    (v isa BlueMountains || v isa BritishColumbia || v isa CentralCalifornia || v isa EastCascades || v isa EasternMontana ||
     v isa InlandEmpire || v isa Klamath || v isa OregonCoast || v isa Olympic || v isa PacificNorthwest ||
     v isa SouthCentralOregon || v isa WestCascades) ? 0f0 : 80f0

function _apply_readtime_volume_events!(c, v, kodfor::Int = 0; raw = nothing)
    rd = _sitset_redef(v)
    for ev in c.volume_specs
        isp = round(Int, ev.params[1])
        if ev.icflag == Int32(217)
            c.fia_nvb && continue    # FIAVBC zeroed the cubic standards a VOLUME read before it set; later ones are refused
            _set_merch_redef!(c, c.sp_dbh_min,    isp, ev.params[2], rd[1])
            _set_merch_redef!(c, c.sp_top_diam,   isp, ev.params[3], rd[2])
            _set_merch_sp!(c, c.sp_stump_ht,   isp, ev.params[4])
            # initre.f VOLUME fields 8-10 (SCFMIND/SCFTOPD/SCFSTMP) are read only `IF(VARACD.EQ.'CS' .OR. … 'LS' .OR.
            # … 'NE' .OR. … 'SN')` (initre.f:1835-1840/1862-1866/1915-1919); every other variant ignores them.
            if _vol_reads_scf(v)
                _set_merch_redef!(c, c.sp_scf_dbhmin, isp, ev.params[5], rd[3])
                _set_merch_redef!(c, c.sp_scf_topd,   isp, ev.params[6], rd[4])
                _set_merch_sp!(c, c.sp_scf_stump,  isp, ev.aux)
            end
        elseif ev.icflag == Int32(218)
            _set_merch_redef!(c, c.sp_bf_dbhmin,  isp, ev.params[2], rd[5])
            _set_merch_redef!(c, c.sp_bf_topd,    isp, ev.params[3], rd[6])
            _set_merch_sp!(c, c.sp_bf_stump,   isp, ev.params[4])
        end
    end
    # ie/vols.f:116-119 (organon/vols.f:127-128, canada/bc/vols.f:107-108) at every VOLS entry, after VOLKEY:
    # `IF(BFMIND(J).LT.2.0) BFMIND(J)=2.0; IF(BFTOPD(J).LT.2.0) BFTOPD(J)=2.0` — stored in the COMMON, so FVS_InvReference
    # shows it too. canada/on/vols.f has no such clamp. The standards change only here (read-time cards, sitset
    # defaults), so clamping after them is VOLS's clamp. MEASURED FVSak_up BFVOLUME 1.0/1.5: BFMinDBH/BFTopDia 2.0.
    # canada/on/sitset.f:344-359 runs AFTER the keywords and sets DBHMIN/BFMIND by KODFOR unconditionally, so a VOLUME /
    # BFVOLUME card's minimum DBH never survives on 903/904/907/910/913/915/916 (MEASURED FVSon_up 21047926010661 (903)
    # VOLUME 25 cm: FVS_InvReference CFMinDBH 4.0, BFMinDBH 7.0).
    v isa Ontario && _on_kodfor_mins!(c, kodfor)
    raw === nothing || (raw[1] = copy(c.sp_bf_dbhmin); raw[2] = copy(c.sp_bf_topd))
    if !(v isa Ontario)
        @inbounds for j in eachindex(c.sp_bf_dbhmin)
            c.sp_bf_dbhmin[j] < 2f0 && (c.sp_bf_dbhmin[j] = 2f0)
            c.sp_bf_topd[j] < 2f0 && (c.sp_bf_topd[j] = 2f0)
        end
    end
    return c
end
@inline _vol_reads_scf(v) = v isa CentralStates || v isa LakeStates || v isa Northeast || v isa Southern

# The IFOR (and SN's KODIST) the SN/NE/CS/LS merch defaults are keyed on: the resolved forest subscript, or — for an FIA
# stand that leaves it 0 — SN's IFOR decoded from KODFOR the FVS way (IFORST = KODFOR/100 − IREGN·100, KODIST = KODFOR
# mod 100; sitset.f:369/forkod.f:470) and the NE/CS/LS grinit defaults.
function _east_merch_ifor(s::StandState)
    f = Int(s.plot.forest_idx)
    if s.variant isa Southern
        kod = Int(s.plot.user_forest_code)
        return (f != 0 ? f : (kod == 0 ? _SN_DEFAULT_IFOR : (kod ÷ 100 - (kod ÷ 10000) * 100)), kod % 100)
    end
    return (f == 0 ? (s.variant isa CentralStates ? 1 : (s.variant isa LakeStates ? 5 : _NE_DEFAULT_IFOR)) : f, 0)
end

function _init_merch_defaults!(s::StandState)
    c = s.control
    if s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates ||
       s.variant isa Southern
        # All four are IFOR-dependent merch code rules (SN setcubicdflts.f, NE/CS/LS sitset.f, via
        # `_sn_merch`/`_ne_merch`/`_cs_merch`/`_ls_merch`) rather than static data. Board-foot mins equal
        # the sawtimber cubic mins (bf-equal) in all four. (SN's merch_specs.csv held exactly the non-NC
        # defaults `_sn_merch` reproduces; routing it here adds the North Carolina IFOR=11 overrides.)
        sn = s.variant isa Southern
        cs = s.variant isa CentralStates
        ls = s.variant isa LakeStates
        # SN uses the resolved IFOR (plot.forest_idx) when set — e.g. STDINFO maps Fort Bragg forest 701 to
        # IFOR=20 even though its KODFOR is remapped to Uwharrie 81110 for VOLEQDEF, and live keys merch on
        # that IFOR, not the remapped code. Only FIA stands leave forest_idx=0, where IFOR+KODIST are decoded
        # from KODFOR the FVS way (IFORST=KODFOR/100−IREGN*100, KODIST=KODFOR mod 100; sitset.f:369/forkod.f:470).
        # KODIST is consulted only when IFOR==11 (North Carolina). NE/CS/LS carry forest_idx directly.
        ifor, kodist = _east_merch_ifor(s)
        @inbounds for j in 1:length(c.sp_dbh_min)
            dbhmin, topd, scfmind, scftopd, stmp, scfstmp =
                sn ? _sn_merch(j, ifor, kodist) : ls ? _ls_merch(j, ifor) :
                cs ? _cs_merch(j, ifor) : _ne_merch(j, ifor)
            c.sp_dbh_min[j] = dbhmin; c.sp_top_diam[j] = topd
            c.sp_scf_dbhmin[j] = scfmind; c.sp_scf_topd[j] = scftopd
            c.sp_stump_ht[j] = stmp; c.sp_scf_stump[j] = scfstmp
            c.sp_bf_dbhmin[j] = scfmind; c.sp_bf_topd[j] = scftopd; c.sp_bf_stump[j] = scfstmp
        end
        c.merch_init = true
        return s
    end
    if s.variant isa WestCascades || s.variant isa PacificNorthwest
        # wc/sitset.f:192-213 westside merch defaults, stump=1. CASE DEFAULT: TOPD=BFTOPD=SCFTOPD=4.5,
        # DBHMIN=BFMIND=SCFMIND=7 (LP sp-index 11 = 6). WC CASE(7,8,9,10) — the BLM forests (708-711): TOPD=
        # BFTOPD=SCFTOPD=5.0 and 7 for every species. WC's species CSV carries no merch columns.
        blm = (s.variant isa WestCascades && 7 <= Int(s.plot.forest_idx) <= 10) ||      # wc/sitset.f CASE(7,8,9,10)
              (s.variant isa PacificNorthwest && 4 <= Int(s.plot.forest_idx) <= 6)     # pn/sitset.f:189 CASE(4,5,6)
        @inbounds for j in 1:length(c.sp_dbh_min)
            dm = (j == 11 && !blm) ? 6.0f0 : 7.0f0
            td = blm ? 5.0f0 : 4.5f0
            c.sp_dbh_min[j] = dm; c.sp_top_diam[j] = td; c.sp_stump_ht[j] = 1.0f0
            # pn/sitset.f:202 (FVS abe179c7) now gives LP (sp 11) SCFMIND=6 like wc/sitset.f:206; before it, PN had
            # SCFMIND=7 for every species. New-oracle FVS_InvReference LP CFSawMinDBH 7.0 → 6.0 (.fvsup golden_all).
            c.sp_scf_dbhmin[j] = dm; c.sp_scf_topd[j] = td; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = dm; c.sp_bf_topd[j] = td; c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa EastCascades
        # ec/sitset.f westside merch defaults: TOPD=BFTOPD=SCFTOPD=4.5, DBHMIN=7 (LP sp-index 7 = 6), stump=1.
        @inbounds for j in 1:length(c.sp_dbh_min)
            dm = j == 7 ? 6.0f0 : 7.0f0
            c.sp_dbh_min[j] = dm; c.sp_top_diam[j] = 4.5f0; c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = dm; c.sp_scf_topd[j] = 4.5f0; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = dm; c.sp_bf_topd[j] = 4.5f0; c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa OregonCoast
        # oc/grinit.f:88-131 DBHMIN=7 (sp-index 11 = 6); oc/sitset.f:241-252 TOPD=BFTOPD=SCFTOPD 4.5 on IFOR 6-10
        # (R6/BLM), 6.0 on the R5 forests (CASE DEFAULT); stump=1. OC's species CSV carries no merch columns (like WC).
        topd = (6 <= Int(s.plot.forest_idx) <= 10) ? 4.5f0 : 6.0f0
        @inbounds for j in 1:length(c.sp_dbh_min)
            dm = j == 11 ? 6.0f0 : 7.0f0
            c.sp_dbh_min[j] = dm; c.sp_top_diam[j] = topd; c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = dm; c.sp_scf_topd[j] = topd; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = dm; c.sp_bf_topd[j] = topd; c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa Olympic
        # op/sitset.f:228-250 — IFOR 4,5,6 (BLM Salem/Eugene/Coos Bay) ⇒ TOPD=BFTOPD=SCFTOPD=5.0,
        # DBHMIN=BFMIND=SCFMIND=7 (ALL species, no LP special); NF forests (IFOR 1,2,3 = CASE DEFAULT)
        # ⇒ TOPD=4.5, LP(sp-index 11)=6. stump=1. OP's species CSV carries no merch columns.
         blm = 4 <= Int(s.plot.forest_idx) <= 6
        topd = blm ? 5.0f0 : 4.5f0
        @inbounds for j in 1:length(c.sp_dbh_min)
            dm = (!blm && j == 11) ? 6.0f0 : 7.0f0
            c.sp_dbh_min[j] = dm; c.sp_top_diam[j] = topd; c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = dm; c.sp_scf_topd[j] = topd; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = dm; c.sp_bf_topd[j] = topd; c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa Klamath
        # nc/grinit.f DBHMIN=BFMIND=SCFMIND=9, stumps 1; nc/sitset.f SELECT CASE(IFOR): 4 (Siskiyou R6) top 4.5,
        # 5/7 (Hoopa/Coos Bay BLM) top 5.0, DEFAULT (R5) 6.0. NC had no branch here ⇒ generic CSV specs, so the
        # Siskiyou merch/board ran to a 6" top (measured vs FVSnc_g16 611: every merch tree low, e.g. DF D10 8.4 vs 9.2).
        ifor = Int(s.plot.forest_idx)
        topd = ifor == 4 ? 4.5f0 : (ifor == 5 || ifor == 7) ? 5.0f0 : 6.0f0
        @inbounds for j in 1:length(c.sp_dbh_min)
            c.sp_dbh_min[j] = 9.0f0; c.sp_top_diam[j] = topd; c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = 9.0f0; c.sp_scf_topd[j] = topd; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = 9.0f0; c.sp_bf_topd[j] = topd; c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa CentralRockies
        # cr/grinit.f:97-102 zeroes DBHMIN/TOPD/BFTOPD/BFMIND/SCFTOPD/SCFMIND (stumps 1); cr/sitset.f:522-553 fills
        # them by model type: IMODTY 3 (Black Hills) ⇒ 9/6, BFMIND 9, SCF 6/9; IMODTY 1,2,4,5 ⇒ DBHMIN 5, TOPD 4,
        # BFTOPD=SCFTOPD 6, BFMIND=SCFMIND 7 (IFOR < IGFOR) else 9. compute_volumes_cr! uses the same values.
        imodty = Int(s.plot.model_type); ifor = Int(s.plot.forest_idx)
        is3 = imodty == 3
        other = imodty == 1 || imodty == 2 || imodty == 4 || imodty == 5
        bfm = is3 ? 9.0f0 : ((ifor > 0 && ifor < 13) ? 7.0f0 : 9.0f0)   # IGFOR = 13 (cr/blkdat.f)
        @inbounds for j in 1:length(c.sp_dbh_min)
            if is3 || other
                c.sp_dbh_min[j] = is3 ? 9.0f0 : 5.0f0; c.sp_top_diam[j] = is3 ? 6.0f0 : 4.0f0
                c.sp_bf_topd[j] = 6.0f0; c.sp_bf_dbhmin[j] = bfm
                c.sp_scf_topd[j] = 6.0f0; c.sp_scf_dbhmin[j] = bfm
            end
            c.sp_stump_ht[j] = 1.0f0; c.sp_bf_stump[j] = 1.0f0; c.sp_scf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa Teton
        # tt/grinit.f:102-113 (+ :142-144 LP sp 7 = 7) is the whole story — tt/sitset.f sets no merch standards,
        # so the species-CSV merch columns (which are not TT's) must not override them (FVS_InvReference showed
        # CFMinDBH 1 / CFTopDia 4 for live's 8 / 6).
        c.merch_init = true
        return s
    end
    if s.variant isa SouthCentralOregon
        # so/grinit.f DBHMIN=BFMIND=SCFMIND=9.0 ALL species (no sp-11 special, unlike CA);
        # so/sitset.f:167 TOPD=BFTOPD=SCFTOPD = (IFOR∈{1,2,3,10} ? 4.5 : 6.0); stump=1. No merch CSV columns.
        topd = (Int(s.plot.forest_idx) <= 3 || Int(s.plot.forest_idx) == 10) ? 4.5f0 : 6.0f0
        @inbounds for j in 1:length(c.sp_dbh_min)
            c.sp_dbh_min[j] = 9.0f0; c.sp_top_diam[j] = topd; c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = 9.0f0; c.sp_scf_topd[j] = topd; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = 9.0f0; c.sp_bf_topd[j] = topd; c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa WestSierra
        # ws/grinit.f:159-170 — UNIFORM all species (no forest/sp-11 special): cubic DBHMIN=7 TOPD=4.5;
        # board BFMIND=10 BFTOPD=6.0; scribner-cubic SCFMIND=10 SCFTOPD=6.0; all stumps=1. No merch CSV columns
        # (WS computes volume via the VEQNNC WO2W/DVEW kernels). Needed by the FFE fire biomass path (_fm_cuft).
        @inbounds for j in 1:length(c.sp_dbh_min)
            c.sp_dbh_min[j]    = 7.0f0; c.sp_top_diam[j]  = 4.5f0; c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = 10.0f0; c.sp_scf_topd[j] = 6.0f0; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j]  = 10.0f0; c.sp_bf_topd[j]  = 6.0f0; c.sp_bf_stump[j]  = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa SoutheastAlaska
        # ak/grinit.f:93-103 zeroes DBHMIN/TOPD/BFMIND/BFTOPD/SCFTOPD (stumps 1); ak/sitset.f:200-283 fills them
        # from MERCHCAT (KODFOR → MERCHCDS, default 3) — `_ak_merch_cat` in southeastalaska/volume.jl.
        m = _ak_merch_cat(ak_merch_cat(Int(s.plot.user_forest_code)))
        @inbounds for j in 1:length(c.sp_dbh_min)
            c.sp_dbh_min[j] = m.dbhmin;    c.sp_top_diam[j] = m.topd;    c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = m.scfmind; c.sp_scf_topd[j] = m.scftopd; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = m.bfmind;  c.sp_bf_topd[j] = m.bftopd;  c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa CentralCalifornia
        # ca/grinit.f:85-134 DBHMIN=BFMIND=7 (sp-index 11 = 6); ca/sitset.f:225-238 top diameter is
        # FOREST-dependent — IFOR 6-10 (R6) → 4.5, else (R5) → 6.0; stump=1. No merch CSV columns.
        topd = (6 <= Int(s.plot.forest_idx) <= 10) ? 4.5f0 : 6.0f0
        @inbounds for j in 1:length(c.sp_dbh_min)
            dm = j == 11 ? 6.0f0 : 7.0f0
            c.sp_dbh_min[j] = dm; c.sp_top_diam[j] = topd; c.sp_stump_ht[j] = 1.0f0
            c.sp_scf_dbhmin[j] = dm; c.sp_scf_topd[j] = topd; c.sp_scf_stump[j] = 1.0f0
            c.sp_bf_dbhmin[j] = dm; c.sp_bf_topd[j] = topd; c.sp_bf_stump[j] = 1.0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa Ontario
        # canada/on grinit.f:144-152 seeds TOPD=BFTOPD=10cm·CMtoIN, STMP=BFSTMP=30cm·CMtoFT and DBHMIN=BFMIND=ONMTD·CMtoIN
        # = 0 (DATA ONMTD/MAXSP*0.0/); there is NO Scribner-cubic (SCFMIND/SCFTOPD/SCFSTMP stay 0 — FVS_InvReference
        # CFSaw* = 0). canada/on/sitset.f then (1) the KODFOR minimum-DBH block (:344-359: 903 softwoods ISPC≤14 or ≥68
        # DBHMIN 4 / BFMIND 7, else DBHMIN 5 + BFMIND 9 off 40-42; 904/910/913/915/916 ISPC>14 DBHMIN 5; 907 ISPC>14 DBHMIN 5,
        # 40-42 BFMIND 9) and (2) the defaults for the values still ≤0 (:517-565, by IFOR). TOPD/BFTOPD are >0 from grinit,
        # so the 4.0 / 7.6 / 9.6 defaults never apply (MEASURED live FVSon FVS_InvReference: BFTopDia 3.937, CFMinDBH 4.0
        # and BFMinDBH 7.0 for the softwoods on 903 — jl had 7.6/9.6, 5 and 9).
        cmToIn = 0.3937f0; cmToFt = 0.0328084f0
        topd = 10.0f0 * cmToIn
        stmp = 30.0f0 * cmToFt
        ifor = Int(s.plot.forest_idx); kodfor = Int(s.plot.user_forest_code)
        @inbounds for j in 1:length(c.sp_dbh_min)
            dbhmin, bfmind = _on_kodfor_min(j, kodfor, 0f0, 0f0); bftopd = topd
            sw = (j <= 14 || j > 68)
            hw4042 = (40 <= j <= 42)
            if dbhmin <= 0f0
                dbhmin = sw ? 5.0f0 : ifor == 2 ? (hw4042 ? 6.0f0 : 5.0f0) : ifor == 6 ? 6.0f0 : 5.0f0
            end
            if bfmind <= 0f0
                bfmind = sw ? 9.0f0 : ifor == 2 ? (hw4042 ? 11.0f0 : 9.0f0) :
                         ifor == 5 ? (hw4042 ? 9.0f0 : 11.0f0) : 11.0f0
            end
            c.sp_dbh_min[j]    = dbhmin; c.sp_top_diam[j] = topd; c.sp_stump_ht[j] = stmp
            c.sp_bf_dbhmin[j]  = bfmind; c.sp_bf_topd[j]  = bftopd; c.sp_bf_stump[j] = stmp
            c.sp_scf_dbhmin[j] = 0f0; c.sp_scf_topd[j] = 0f0; c.sp_scf_stump[j] = 0f0
        end
        c.merch_init = true
        return s
    end
    if s.variant isa BritishColumbia
        # canada/bc: the merch standards are bc/grinit.f:99-108,142's only (_init_merch_specs!, before the keywords) —
        # canada/bc/sitset.f re-defaults none, and the species table's generic `stump` 1.0 is not BC's 30 cm·CMtoFT
        # (MEASURED FVSbc_up Fir.20 FVS_InvReference CFStump/BFStump 0.98425).
        c.merch_init = true
        return s
    end
    sd = s.coef.species
    # A species CSV carries per-species merch specs only where the variant's blkdat actually differs by
    # species; where a column is 0 the value is the variant-wide GRINIT default (grinit.f STMP/TOPD/DBHMIN,
    # BF*, SCF*), which `_init_merch_specs!` already put in `c` before keywords. Overwriting unconditionally
    # zeroed them (e.g. BM: every column except stump is 0 in the CSV), which showed up as FVS_InvReference
    # merch-spec columns written as 0 for every species.
    keep(csv, cur) = csv > 0f0 ? csv : cur
    @inbounds for j in 1:length(c.sp_dbh_min)
        c.sp_scf_dbhmin[j] = keep(sd[:scf_min_dbh][j], c.sp_scf_dbhmin[j])
        c.sp_scf_topd[j]   = keep(sd[:scf_top_dib][j], c.sp_scf_topd[j])
        c.sp_top_diam[j]   = keep(sd[:top_dib][j],     c.sp_top_diam[j])
        c.sp_stump_ht[j]   = keep(sd[:stump][j],       c.sp_stump_ht[j])
        c.sp_scf_stump[j]  = keep(sd[:scf_stump][j],   c.sp_scf_stump[j])
        c.sp_dbh_min[j]    = keep(sd[:dbh_min][j],     c.sp_dbh_min[j])
        c.sp_bf_dbhmin[j]  = keep(sd[:bf_min_dbh][j],  c.sp_bf_dbhmin[j])
        c.sp_bf_topd[j]    = keep(sd[:bf_top_dib][j],  c.sp_bf_topd[j])
        c.sp_bf_stump[j]   = keep(sd[:bf_stump][j],    c.sp_bf_stump[j])
    end
    c.merch_init = true
    return s
end

"Assign `val` to the merch array for species `isp`: 0=all, >0=that species, <0=SPGROUP −N."
@inline function _set_merch_sp!(c, arr::Vector{Float32}, isp::Integer, val::Float32)
    isnan(val) && return          # blank field of an UNDATED card (initre.f LNOTBK): leave the standard alone
    if isp == 0
        @inbounds for j in 1:length(arr); arr[j] = val; end
    elseif isp > 0
        isp <= length(arr) && (arr[isp] = val)
    else
        g = -isp
        (1 <= g <= length(c.sp_groups)) || return
        @inbounds for sp in c.sp_groups[g]; arr[sp] = val; end
    end
    return
end

"""
    apply_volume_overrides!(state)

Re-apply the read-time VOLUME / BFVOLUME standards (since FVS 5d725206 these are never scheduled — see
init_merch_standards!). Overrides overwrite the per-stand `Control.sp_*` arrays and persist.
"""
function apply_volume_overrides!(s::StandState)
    isempty(s.control.volume_specs) && return s
    s.control.merch_init || init_merch_standards!(s)
    _apply_readtime_volume_events!(s.control, s.variant, Int(s.plot.user_forest_code))
    return s
end

"""
    apply_defect_changes!(state)

VOLKEY (base/volkey.f, called from VOLS in UPDATE, update.f:108; ICYC=0 skips it, so a dated change never reaches the
inventory volume): the MCDEFECT (215) / BFDEFECT (216) activities due this cycle, in OPSORT order (date, then input
order), overwrite the defect curves (CFDEFT/BFDEFT), which persist. MCDEFECT is skipped under FIAVBC (volkey.f:118).
"""
function apply_defect_changes!(s::StandState)
    c = s.control
    if _mrep(s) !== nothing                                  # volkey.f:55-119: what becomes of each request
        for i in 1:op_find!(s, 215, 216)
            (code, _, p) = op_get(s, i)
            length(p) < 6 ? op_del!(s, i) : (code == 215 && c.fia_nvb) || op_done!(s, i, Int(current_cycle_year(s)))
        end
    end
    any(e -> (e.icflag == Int32(215) || e.icflag == Int32(216)) && act_due(s, e.year), c.volume_events) || return s
    c.merch_init || init_merch_standards!(s)
    due = [e for e in c.volume_events if (e.icflag == Int32(215) || e.icflag == Int32(216)) && act_due(s, e.year)]
    sort!(due; by = e -> (act_year(s, e.year), e.year <= 0), alg = MergeSort)
    for e in due
        e.icflag == Int32(215) && c.fia_nvb && continue
        # LCVOLS and LBVOLS come with the cards (initre.f:1458-1812, 4000-4010); without them VOLS leaves CFDEFT and BFDEFT alone
        c.ev_x.api === nothing || (e.icflag == Int32(215) ? c.do_cuft_vol : c.do_bdft_vol) || continue
        v = e.params
        _set_defect!(c, e.icflag == Int32(215) ? c.sp_cf_defect : c.sp_bf_defect, unsafe_trunc(Int, v[1]),
                     (v[2], v[3], v[4], v[5], v[6]))
    end
    return s
end

"""
    compute_volumes!(state)

Fill `trees.{cuft_vol,merch_cuft_vol,saw_cuft_vol,bdft_vol}` for every live tree
from the R8 Clark taper model and the per-stand merch standards (Control.sp_*,
overridable by VOLUME/BFVOLUME). Needs `setup_volume_equations!` to have set
`species.vol_eq`.
"""
# Shared per-tree volume-defect correction (FVS vols.f:285-432, the same ICDF/IBDF block for SN Clark AND
# the NE/CS R9 path — vols.f is the variant-agnostic driver). Cuts the pulpwood part (mcf−scf) by ICDF%
# and board feet + sawtimber cubic by IBDF%, each the MAX of: the per-tree DEFECT input (packed decimal),
# the MCDEFECT/BFDEFECT/DEFECT DBH curve (ALGSLP), and the MCFDLN/BFFDLN log-linear form model. Returns the
# corrected (mcf, scf, bf) with mcf = pulpv + post-board-defect scf, and the ICDF/IBDF percentages applied (which
# vols.f:461 packs back into DEFECT's low digits). NINT throughout (ties away from zero); `1.-FLOAT(ICDF)/100.` is
# a REAL divide (1−k·0.01f0 differs in the last bit for k = 9, 30, 33, …); ALOG/EXP are glibc logf/expf.
@inline _defect_keep(pct::Integer) = 1f0 - Float32(pct) / 100f0          # vols.f:331/335/423 (1.-FLOAT(ICDF)/100.)
# vols.f:302-321 / 400-417 — the defect % from the curve and the log-linear form model for volume `v` (> 0), taken
# over the starting percent `ipct` and clamped to 0..99. LCVOLS/LBVOLS gate: only reached when a curve or form is set.
@inline function _defect_pct(ipct::Int, v::Float32, d::Float32, sp::Integer, dmat, f0, f1)
    ipct = max(ipct, round(Int, _algslp_col(d, _DBHCLS, dmat, sp) * 100f0, RoundNearestTiesAway))
    if (f0[sp] != 0f0 || f1[sp] != 1f0) && v != 0f0     # default form ⇒ VOLCOR=V ⇒ DLLMOD=0 (no-op)
        volcor = fexp(f0[sp] + f1[sp] * flog(v))
        dll = (v - volcor) / v * 100f0
        isfinite(dll) && (ipct = max(ipct, round(Int, dll, RoundNearestTiesAway)))
    end
    return clamp(ipct, 0, 99)
end
@inline function _apply_tree_defect(mcf::Float32, scf::Float32, bf::Float32, d::Float32, sp::Integer,
                                    dpack::Integer, cfdef, bfdef, cff0, cff1, bff0, bff1,
                                    anydef_cf::Bool, anydef_bf::Bool)
    icdf = dpack ÷ 1000000
    # vols.f:302 `IF(MCFV(I).GT.0.0 .AND. LCVOLS)`; TEMVOL = MCFV−SCFV in the eastern variants (vols.f:294-296)
    (anydef_cf && mcf > 0f0) && (icdf = _defect_pct(icdf, mcf - scf, d, sp, cfdef, cff0, cff1))
    pulpv = icdf >= 99 ? 0f0 : (mcf - scf) * _defect_keep(icdf)
    # vols.f:359,415-420: the INPUT board-defect is applied to BFV *and* SCFV even when BFV=0 — a
    # too-small-for-boardfeet tree (BFV=0, SCFV>0) still loses sawtimber cubic to its input BF defect.
    # ONLY the curve/form IBDF updates (BFDEFT, log-linear) are gated on BFV>0 (vols.f:400); NINT throughout.
    ibdf = (dpack ÷ 10000) % 100
    (anydef_bf && bf > 0f0) && (ibdf = _defect_pct(ibdf, bf, d, sp, bfdef, bff0, bff1))
    if ibdf >= 99
        bf = 0f0; scf = 0f0
    elseif ibdf > 0
        f = _defect_keep(ibdf); bf *= f; scf *= f
    end
    return pulpv + scf, scf, bf, icdf, ibdf
end
# vols.f:461 DEFECT(I)=((DEFECT(I)/10000)*10000)+ICDF*100+IBDF — the percentages applied this cycle (TreeList MDefect/BDefect).
@inline _defect_pack(dpack::Integer, icdf::Integer, ibdf::Integer) = Int32((dpack ÷ 10000) * 10000 + icdf * 100 + ibdf)

"""
    west_vols_defect!(s)

The western vols.f defect block (base/vols.f:291-345 cubic, 356-432 board, 461 DEFECT pack — byte-identical in the 20
western builds; oc/op vols.f the same arithmetic): after the variant volume kernel has set MCFV/SCFV/BFV, ICDF = the
larger of the input cubic DEFECT digits, the CFDEFT curve and the CFLA log-linear form (TEMVOL = MCFV, gated MCFV>0
∧ LCVOLS), MCFV ×= 1−ICDF/100 (≥99 ⇒ 0); IBDF likewise from BFDEFT/BFLA (gated BFV>0 ∧ LBVOLS), BFV and SCFV ×=
1−IBDF/100. BC (bc/vols.f:199-224) is cubic only (WK1 = MCFV, skipped for METHC 4) and packs nothing back.
Under LFIANVB (FIAVBC) fiavbc_volumes! applies the defect block itself (`_fiavbc_defect!`).
"""
function west_vols_defect!(s::StandState)
    t = s.trees; c = s.control
    cfdef = c.sp_cf_defect; bfdef = c.sp_bf_defect
    cff0 = c.sp_cf_form0; cff1 = c.sp_cf_form1; bff0 = c.sp_bf_form0; bff1 = c.sp_bf_form1
    anyform_cf = any(!iszero, cff0) || any(!=(1f0), cff1)
    anyform_bf = any(!iszero, bff0) || any(!=(1f0), bff1)
    lcv = anyform_cf || any(!iszero, cfdef); lbv = anyform_bf || any(!iszero, bfdef)
    (lcv || lbv || any(!iszero, view(t.defect, 1:(t.n + t.ndead)))) || return s
    bc = s.variant isa BritishColumbia
    @inbounds for i in 1:(t.n + t.ndead)
        i <= t.n && !(t.tpa[i] > 0f0) && continue          # vols.f:132 IF(P.LE.0.0) GO TO 200
        sp = Int(t.species[i]); d = t.dbh[i]; dp = Int(t.defect[i])
        bc && c.sp_methc[sp] == 4 && continue               # bc/vols.f:188-191 METHC 4 ⇒ GOTO 200
        mcf = t.merch_cuft_vol[i]
        icdf = dp ÷ 1000000                                 # vols.f:301
        (lcv && mcf > 0f0) && (icdf = _defect_pct(icdf, mcf, d, sp, cfdef, cff0, cff1))
        t.merch_cuft_vol[i] = icdf < 99 ? mcf * _defect_keep(icdf) : 0f0   # vols.f:334-338
        bc && continue                                      # BC: no board defect, no DEFECT pack
        bf = t.bdft_vol[i]
        ibdf = dp ÷ 10000 - (dp ÷ 1000000) * 100            # vols.f:359
        (lbv && bf > 0f0) && (ibdf = _defect_pct(ibdf, bf, d, sp, bfdef, bff0, bff1))
        if ibdf < 99                                        # vols.f:422-428
            f = _defect_keep(ibdf); t.bdft_vol[i] = bf * f; t.saw_cuft_vol[i] *= f
        else
            t.bdft_vol[i] = 0f0; t.saw_cuft_vol[i] = 0f0
        end
        t.defect[i] = _defect_pack(dp, icdf, ibdf)
    end
    return s
end

"""
    compute_volumes!(s)

VOLS for every variant. vols.f (all 24 variant builds) skips a record whose PROB ≤ 0 (`P=PROB(I); IF(P.LE.0.0)
GO TO 200`): its CFV/MCFV/SCFV/BFV keep whatever they held and its HT2TD stays at the 0 that VOLS's entry loop
stored. The per-variant kernels volume every live record, so the skip is applied here around them — a PROB=0
record (e.g. a record MSBMRT or a fire killed outright) gets its prior volumes back and zero merch-top heights.
"""
function compute_volumes!(s::StandState)
    t = s.trees
    # Every vols.f zeroes HT2TD over all MAXTRE slots first (ie/vols.f:86-90, organon/vols.f:102-106, canada/bc|on), so what a
    # TREDEL/ESCPRS left above ITRN (read by the ESUCKR and estb/ESTAB records, which never write HT2TD) lasts until the next
    # VOLS (MEASURED FVSak_up escprs ak_t1: cycle-1 reused slots report the compress leftover, cycle-2 ones 0).
    fill!(t.stale_ht2cf, 0f0); fill!(t.stale_ht2bf, 0f0)
    k0 = 0
    @inbounds for i in 1:t.n
        t.tpa[i] > 0f0 || (k0 += 1)
    end
    k0 == 0 && return _compute_volumes_all!(s)
    idx = Int[i for i in 1:t.n if !(t.tpa[i] > 0f0)]
    keep = [(t.cuft_vol[i], t.merch_cuft_vol[i], t.saw_cuft_vol[i], t.bdft_vol[i], t.defect[i]) for i in idx]
    _compute_volumes_all!(s)
    # ON/BC: merch_cuft_vol is VOLS's WK1, which the variant kernel already set to the stale DGDRIV DG for an emptied
    # record (ontario/volume.jl, canada/on vols.f:125; britishcolumbia/volume.jl, canada/bc vols.f:49) — keep the
    # kernel's value, not the pre-VOLS volume.
    wk1 = s.variant isa Ontario || s.variant isa BritishColumbia
    @inbounds for (k, i) in enumerate(idx)
        cf, mcf, scf, bf, df = keep[k]
        t.defect[i] = df                                   # nor is its DEFECT repacked (vols.f:461 is past the skip)
        t.cuft_vol[i] = cf; t.saw_cuft_vol[i] = scf; t.bdft_vol[i] = bf
        wk1 || (t.merch_cuft_vol[i] = mcf)
        t.merch_top_cf[i] = 0f0; t.merch_top_bf[i] = 0f0
    end
    return s
end

@inline _lorgvols(s::StandState) = (s.variant isa OregonCoast || s.variant isa Olympic) && s.control.lorgvols

function _compute_volumes_all!(s::StandState)
    s.control.fia_nvb && return fiavbc_volumes!(s)   # FIAVBC: NVBC cubic + biomass (fiavbc.jl)
    # VOLUME/BFVOLUME field 7 off NVEL (legacy_vol.jl): the eastern kernels handle it inline; the western ones are
    # followed by legacy_vols_west!, before the defect block as in ie/vols.f / organon/vols.f.
    lv = lv_any(s)
    east = s.variant isa Southern || s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates
    lvw = lv && !east && !_lorgvols(s)
    lvw && fill!(s.scratch.lv_vmax, 0f0)
    west = !east && !_lorgvols(s)
    # ie/vols.f:207-208, organon/vols.f: SCFV(I) is never assigned here ⇒ the slot's value from an earlier FIAVBC stand
    # stays (0 in any other run); the kernels write 0. ON/BC have their own vols.f, no FIAVBC.
    t = s.trees; m = t.n + t.ndead
    scfv = west && !(s.variant isa Ontario || s.variant isa BritishColumbia) && any(!iszero, view(t.saw_cuft_vol, 1:m)) ?
           t.saw_cuft_vol[1:m] : nothing
    scfv === nothing || (s.control.fvb.left_saw = scfv)
    r = _compute_volumes_kernel!(s)
    west && natcrs_any(s) && natcrs_west!(s, econ_log_capture(s))      # METHB 9 (nvel_natcrs.jl)
    if lvw
        legacy_vols_west!(s)
        legacy_vols_econ!(s, econ_log_capture(s))
    end
    scfv === nothing || (copyto!(t.saw_cuft_vol, scfv); s.control.fvb.left_saw = Float32[])
    # The 20 western vols.f builds + OC/OP + BC apply the volume defect after the variant kernel (see west_vols_defect!);
    # SN/NE/CS/LS apply it inside their kernels (_apply_tree_defect) and ON inside compute_volumes_on!.
    # OC/OP under ORGVOLS: the LORGVOLS branch jumps past the defect block and the DEFECT repack (organon/vols.f:236).
    (s.variant isa Southern || s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates ||
     s.variant isa Ontario || _lorgvols(s)) || west_vols_defect!(s)
    return r
end

function _compute_volumes_kernel!(s::StandState)
    # Eastern variants (NE + CS + LS) share the NVEL Region-9 Clark cubic + R9LOGS board path,
    # differing only in the IFOR merch standards (_ne_merch / _cs_merch / _ls_merch, dispatched inside)
    # and the per-species METHC=5 DVEE/Gevorkiantz opt-in. LS lst01 defaults METHC=6 ⇒ pure Clark.
    (s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates) &&
        return compute_volumes_ne!(s)
    # SN on a region-9 forest (IFOR 14/15 = forkod.f CASE (905,908)): '900CLKE' ⇒ volinit.f:433 R9CLARK, as NE/CS/LS
    (s.variant isa Southern && (s.plot.forest_idx == 14 || s.plot.forest_idx == 15)) && return compute_volumes_ne!(s)
    s.variant isa CentralRockies && return compute_volumes_cr!(s)
    s.variant isa Kootenai && return compute_volumes_kt!(s)
    s.variant isa EasternMontana && return compute_volumes_em!(s)   # EM = FW2 conifers + DVEW (R1KEMP) non-conifers
    s.variant isa Teton && return compute_volumes_tt!(s)           # TT = Region-4 Matney (r4vol) cubic
    s.variant isa Utah && return compute_volumes_ut!(s)            # UT = MATW r4vol + FW2 + DVEW woodland
    s.variant isa BlueMountains && return compute_volumes_bm!(s)   # BM = FW2W Flewelling conifers + Region-6 Behre minor species
    s.variant isa WestCascades && return compute_volumes_wc!(s)   # WC = westside Flewelling (SHP_W3/W4/W5) + INGY FW2 + region-6 Behre
    s.variant isa PacificNorthwest && return compute_volumes_pn!(s)   # PN = westside DF F00 + region-6 Behre (near-clone of WC)
    s.variant isa EastCascades && return compute_volumes_ec!(s)   # EC = forest-8 INGY I11/I12 Flewelling + region-6 Behre
    s.variant isa CentralCalifornia && return compute_volumes_ca!(s)  # CA = R6 Behre + FW2 Flewelling (F06/I00), ca/formcl.f
    s.variant isa CentralIdaho && return compute_volumes_ci!(s)   # CI = MATW r4vol + FW2W Flewelling + DVEW woodland (= UT)
    s.variant isa Klamath && return compute_volumes_nc!(s)         # NC = WO2W R5TAP (Wensel-Krumland) taper + DVEW r5harv CA-hardwood D²H
    s.variant isa WestSierra && return compute_volumes_ws!(s)      # WS = 500WO2W R5TAP + 500DVEW r5harv (reuse NC kernels) — chunk 8
    s.variant isa SoutheastAlaska && return compute_volumes_ak!(s) # AK = R10 VOLEQDEF→NVEL (southeastalaska/volume.jl)
    s.variant isa SouthCentralOregon && return compute_volumes_so!(s) # SO = R6 Behre 616BEHW + INGY FW2 (so/formcl.f) — chunk 8
    # ORGVOLS (LORGVOLS): organon/vols.f:184-237 replaces the NVEL path with the ORGANON OSU equations for every record.
    (s.variant isa OregonCoast || s.variant isa Olympic) && s.control.lorgvols && return compute_volumes_orgvols!(s)
    s.variant isa OregonCoast && return compute_volumes_oc!(s)     # OC = BLM Behre-taper cubic (blmvol/blmtap) — chunk C10a; board-foot C10b
    s.variant isa Olympic && return compute_volumes_op!(s)         # OP = BLM Behre-taper cubic+board (blmvol/blmtap, reuse OC) — chunk 2
    s.variant isa Ontario && return compute_volumes_on!(s)        # ON = canada ZAK/HONER (volont.f) total+merch cubic + Mowraski NMV
    s.variant isa InlandEmpire && return compute_volumes!(s, InlandEmpire())
    s.variant isa BritishColumbia && return compute_volumes!(s, BritishColumbia())   # BC Kozak taper (total cubic)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; c = s.control
    # R8 board-foot rule: the R8-CLK path reports INTERNATIONAL ¼" board feet (volinit2.f:269-272 VOL(2)=
    # VOL(10)) for GW/JF (IFORST 8), Ouachita (9), Ozark-St Francis (10), and Francis Marion & Sumter (12)
    # except the Andrew Pickens district (IDIST 2); every other R8 forest keeps Scribner. IFORST/IDIST from
    # the KODFOR location code. (D11: s07_forest_808 IFORST=8 & s22_forest_809 IFORST=9 ⇒ Intl (351); snt01/
    # all_GA IFORST=1 ⇒ Scribner (285/174), unchanged.)
    _kodfor = Int(s.plot.user_forest_code)
    _iforst = (_kodfor ÷ 100) - (_kodfor ÷ 10000) * 100
    _idist  = _kodfor - (_kodfor ÷ 100) * 100
    _r8_intl = _iforst in (8, 9, 10) || (_iforst == 12 && _idist != 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    scfmin = c.sp_scf_dbhmin; scftop = c.sp_scf_topd; topd = c.sp_top_diam
    stmp = c.sp_stump_ht; scfstmp = c.sp_scf_stump; dbhmin = c.sp_dbh_min
    merch = (stmp = stmp, topd = topd, scfstmp = scfstmp, scftop = scftop,
             bftopd = c.sp_bf_topd, bfstmp = c.sp_bf_stump)
    # Board-foot equation/standards (BFVOLUME / VOLEQNUM). BFPFLG=1 (fvsvol.f:257) ⇒ board feet rides
    # the cubic call (the default, since SN's board eq+standards equal the sawtimber ones); else a
    # separate board-foot call with the board equation + BFTOPD/BFSTMP is needed. Precompute the
    # per-species flag once so the common all-default path stays a single bool test.
    bfmin = c.sp_bf_dbhmin; bftop = c.sp_bf_topd; bfstm = c.sp_bf_stump; bfeq = c.sp_bf_vol_eq
    bfpflg0 = !isempty(bfeq) && any(k -> bfmin[k] != scfmin[k] || bfstm[k] != scfstmp[k] ||
                                          bftop[k] != scftop[k] || bfeq[k] != veq[k], 1:length(veq))
    cfdef = c.sp_cf_defect; bfdef = c.sp_bf_defect          # MCDEFECT / BFDEFECT defect curves
    cff0 = c.sp_cf_form0; cff1 = c.sp_cf_form1              # MCFDLN cubic log-linear form coefs
    bff0 = c.sp_bf_form0; bff1 = c.sp_bf_form1              # BFFDLN board log-linear form coefs
    anydef_cf = any(!iszero, cfdef) || any(!iszero, cff0) || any(!=(1f0), cff1)   # LCVOLS: a CFDEFT curve or CFLA form set
    anydef_bf = any(!iszero, bfdef) || any(!iszero, bff0) || any(!=(1f0), bff1)   # LBVOLS: a BFDEFT curve or BFLA form set
    anyform = any(!iszero, cff0) || any(!=(1f0), cff1) || any(!iszero, bff0) || any(!=(1f0), bff1)
    anydef = anydef_cf || anydef_bf || anyform || any(!iszero, t.defect) # gate the no-defect hot path
    # Two reusable 15-vectors for the per-tree R8 volume calls (pillar-2: was a fresh zeros(15) per call).
    # DISTINCT buffers because v (primary cubic) and vb (board recompute) have overlapping lifetimes
    # (v[7] is read after vb is computed). Allocated once here (per compute_volumes! call), not per tree.
    _vbuf = Vector{Float32}(undef, 15); _vbbuf = Vector{Float32}(undef, 15)
    _logbuf = Vector{Float32}(undef, 40)   # sawtimber log-length scratch (both calls run sequentially)
    # vols.f:86-90 zeroes HT2TD for every record at VOLS entry; NATCRS (fvsvol.f) then stores the merch-top heights.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    lv = lv_any(s)                                         # VOLUME/BFVOLUME field 7 off NVEL (legacy_vol.jl)
    chgh = !isempty(c.voleq_cf)                            # a VOLEQNUM equation can change VOLS's H (r8vol.jl TOTHT)
    # vols.f IPASS=2 (ILOW=IREC2..MAXTRE): the cycle-0 input dead records are volumed too (IT=I ⇒ HT2TD); they sit
    # after the live records here and never feed the stand totals, only their FVS_TreeList rows.
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = t.species[i]
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0
            dp = Int(t.defect[i])                           # no volume ⇒ ICDF/IBDF = the input digits (vols.f:301/359/461)
            dp == 0 || (t.defect[i] = _defect_pack(dp, dp ÷ 1000000, (dp ÷ 10000) % 100))
            continue
        end
        # Broken-top trees: build the volume profile from the full ("normal")
        # height, then truncate it back to the break with CFTOPK (vols.f:60-120).
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)   # vols.f:146 H=NORMHT(I)/100.0 (a divide, not ×0.01)
        if d >= scfmin[sp]
            prod = "01"; stump = scfstmp[sp]; mtopp = scftop[sp]
        else
            prod = "02"; stump = stmp[sp]; mtopp = topd[sp]
        end
        mtops = topd[sp]
        lbf, lft = econ_log_bufs(ecl)
        nvbq = nvbeq_form(veq[sp]); nvb = nvbq && startswith(veq[sp], "NVB")
        if nvbq                                            # METHC 10 (NVBEQDEF, or VOLEQNUM's NSVB numbers)
            v = fill!(_vbuf, 0f0)
            v[1], v[4], v[7], ht1prd, ht2prd = nvbeq_cf(s, Int(sp), veq[sp], d, h, prod, mtopp, mtops, stump, i <= t.n,
                                                        nvb && tkill && i <= t.n ? Float32(t.trunc[i]) / 100f0 : 0f0; logs = lft)
        else
            v, ht1prd, ht2prd = _R8CLARK_VOL(veq[sp], d, h, mtopp, mtops, stump, prod; log_dib = lbf, log_cuft = lft, intl_bf = _r8_intl || c.sp_methb[sp] == 9, buf = _vbuf, logbuf = _logbuf)
        end
        # r9clark.f:320-322 returns HT1PRD = sawHt after the merch-length zeroing (sawHt < MERCHL+TRIM+STUMP ⇒ 0;
        # prod '02' leaves HT1PRD at its input 0) and HT2PRD = plpHt (r9clark.f:260-262, SPFLG=1 or prod '02').
        # R8CLARK returns the height to its class top whatever the product (r8vol2.f:663).
        nv_ht1 = nvbq || _r8_oldclark(veq[sp]) || (prod == "01" && ht1prd >= (8f0 + _R8_MRULES_TRIM) + stump) ? ht1prd : 0f0
        if d >= dbhmin[sp]                                 # fvsvol.f:337-339 (IT>0 .AND. D≥DBHMIN)
            t.merch_top_cf[i] = max(nv_ht1, ht2prd)        # HT2TD(IT,2) = MAX(HT1PRD,HT2PRD)
            bfsplit = bfpflg0 && (bfmin[sp] != scfmin[sp] || bfstm[sp] != scfstmp[sp] ||
                                  bftop[sp] != scftop[sp] || bfeq[sp] != veq[sp])
            d >= bfmin[sp] && !bfsplit && (t.merch_top_bf[i] = nv_ht1)   # BFPFLG=1 ⇒ HT2TD(IT,1) = HT1PRD
        end
        tcf = v[1]
        mcf = d >= dbhmin[sp] ? v[4] + v[7] : 0f0
        scf = d >= scfmin[sp] ? v[4] : 0f0
        intl9 = c.sp_methb[sp] == 9                    # fvsvol.f:514 BBFV = TVOL(10): International whatever the forest
        bf = v[10]
        # Region-8 "≥10 ft of product" rule on the PRIMARY cubic call (fvsvol.f:337-347, the CF
        # section). FVS, inside `IF(IT>0 .AND. D≥DBHMIN)`, runs:
        #   IF(IREGN==8 .AND. PROD=='01' .AND. HT1PRD<10) THEN TVOL(4)=0; TVOL(2)=0; ENDIF
        # i.e. a sawtimber (prod="01") tree whose sawtimber sawlog has < 10 ft of product yields no
        # sawtimber: zero the sawtimber cubic TVOL(4) and the board feet TVOL(2). SCF=TVOL(4)→0,
        # MCF=TVOL(4)+TVOL(7) drops to TVOL(7), BF=TVOL(2)→0. Region 8 is implicit for SN; HT1PRD is
        # this primary call's value. The PROD=='01' gate is FVS's own — default small trees take
        # prod="02" and are untouched. (The BFPFLG=0 board-section copy at fvsvol.f:499 is handled by
        # the board recompute below.)
        if d >= dbhmin[sp] && prod == "01" && ht1prd < 10f0
            scf = 0f0
            mcf = v[7]
            intl9 || (bf = 0f0)                            # the rule zeroes TVOL(2), not TVOL(10)
        end
        # Board feet rides the sawtimber call (BFPFLG=1, fvsvol.f:257) — exact by default. When
        # BFVOLUME/VOLEQNUM make the board equation or standards differ from the sawtimber ones
        # (BFPFLG=0), recompute board feet from a separate board call (BFTOPD/BFSTMP + board eq),
        # gated by BFMIND (fvsvol.f:362). That call's Region-8 "≥10 ft of product" rule
        # (fvsvol.f:499) ALSO zeros the sawtimber cubic when the board-top sawlog is < 10 ft, which
        # drops the reported sawtimber + the sawtimber part of merch cubic. (`bf` was set above and
        # may already have been zeroed by the primary-call ≥10-ft rule.)
        # `bfmax` is the BOARD equation's total cubic (VMAX-analog), which the broken-top BOARD top-kill
        # (BFTOPK) uses to fit its Behre taper (FVS vols.f:391 passes BFMAX from BFVOL, NOT the cubic-call
        # VMAX from CFVOL). With the default board (board eq == cubic eq) they're equal, so v[1] serves; when
        # VOLEQNUM/BFVOLUME split the equations (BFPFLG=0), the board top-kill must use the BOARD call's own
        # total (vb[1]), else a broken-top tree's board is scaled by the wrong (cubic) equation's taper.
        bfmax = v[1]
        # legacy methods (legacy_vol.jl): a legacy cubic leaves VEQNNC blank (METHC ≠ 9), so the board-section NATCRS has
        # BFPFLG 0 ⇒ the separate board call; a legacy board method replaces that call (handled below).
        lvc = lv && lv_cubic_legacy(s, sp); lvb = lv && lv_board_legacy(s, sp)
        lvbb = lvb && (lvc || lv_veqnnb_blank(s, sp))      # no board call on a non-blank VEQNNB
        d2h = d * d * h                                    # vols.f:158, ahead of NATCRS
        chgh && (!lvc || (!lvb && !lv_veqnnc_blank(s, sp))) && (h = r8_call_h(veq[sp], _iforst, d, h))
        if !lvbb && ((lvc && lv_veqnnc_blank(s, sp)) ||
                    (bfpflg0 && (bfmin[sp] != scfmin[sp] || bfstm[sp] != scfstmp[sp] ||
                                 bftop[sp] != scftop[sp] || bfeq[sp] != veq[sp])))
            if d >= bfmin[sp]
                lbf === nothing || empty!(lbf)            # BFLDIA = the board call's logs (fvsvol.f:496)
                vb, bf_ht1prd, _ = _R8CLARK_VOL(bfeq[sp], d, h, bftop[sp], topd[sp], bfstm[sp], "01"; log_dib = lbf, intl_bf = _r8_intl || intl9, spflg = false, buf = _vbbuf, logbuf = _logbuf)
                t.merch_top_bf[i] = _r8_oldclark(bfeq[sp]) || bf_ht1prd >= (8f0 + _R8_MRULES_TRIM) + bfstm[sp] ? bf_ht1prd : 0f0   # fvsvol.f:485 HT2TD(IT,1)=HT1PRD
                chgh && (h = r8_call_h(bfeq[sp], _iforst, d, h))
                bf = vb[10]; bfmax = vb[1]                # BFMAX = board-equation total (fvsvol.f BFVOL)
                if bf_ht1prd < 10f0                       # Region-8: a < 10 ft board-top sawlog has
                    intl9 || (bf = 0f0)                   # no product — zero board feet (TVOL(2), not TVOL(10))
                    scf = 0f0                             # and the sawtimber cubic (TVOL(4)), which
                    mcf = d >= dbhmin[sp] ? v[7] : 0f0    # also drops the saw part of merch cubic
                end
            else
                bf = 0f0
            end
        end
        if lvc || lvb
            gate = !(d < bfmin[sp] || d <= bftop[sp])     # ie/vols.f:361-365 (BBFV of a skipped NATCRS/BFVOL = 0)
            if lvb
                if !lvc && lvbb && d >= bfmin[sp]
                    # NATCRS's board call on the blank VEQNNB (fvsvol.f:356-500): HT1PRD 0 ⇒ HT2TD(IT,1) 0, TVOL(2) 0
                    # and the Region-8 "< 10 ft of product" rule zeroes TVOL(4) — the sawtimber cubic and its share of MCF.
                    t.merch_top_bf[i] = 0f0
                    scf = 0f0; mcf = d >= dbhmin[sp] ? v[7] : 0f0
                end
                bf = gate ? bfvol_legacy(s, sp, d, h, d2h) : 0f0
                lvc && (t.merch_top_bf[i] = 0f0)
                lvbb && (bfmax = lvc ? 0f0 : v[1])                   # fvsvol.f:504 BFMAX=VMAX; a CFVOL cubic leaves it 0 (vols.f:174)
            elseif !gate
                bf = 0f0; t.merch_top_bf[i] = 0f0
            end
        end
        if lvc
            # CFVOL's volumes never reach TCF/MCF/SCF (ie/vols.f:195-208) ⇒ 0; HT2TD(IT,2) only from the board-section
            # NATCRS on a non-blank VEQNNC. BFTOPK (vols.f:397) with BFMAX from that NATCRS (its board call's TVOL(1), else
            # the CF call's VMAX).
            (!lvb && !(d < bfmin[sp] || d <= bftop[sp]) && !lv_veqnnc_blank(s, sp)) || (t.merch_top_cf[i] = 0f0)
            if tkill && bf > 0f0 && bfmax > 0f0
                bark = t.vol_bark[i] > 0f0 ? t.vol_bark[i] : bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)
                bf = bftopk(merch, sp, d, h, bf, bfmax, bark, Int(t.trunc[i]))
            end
            tcf = 0f0; mcf = 0f0; scf = 0f0
        end
        bfmax == 0f0 && (bfmax = v[1])                     # fvsvol.f:504
        if tkill && !lvc && (v[1] > 0f0 || bfmax > 0f0)    # vols.f:198 VMAX > 0, :397 BFMAX > 0
            # FVS vols.f:150 computes BARK=BRATIO(D) from the START-of-cycle DBH (before the cycle's
            # DG projection at line 151), and CFTOPK/BFTOPK use THAT bark. Use the value stashed at
            # DG time; fall back to BRATIO(current DBH) at cycle-0 LSTART (no projection yet), which is
            # exactly FVS's LSTART bark. (Was: always recompute from the grown DBH ⇒ broken-top cuft ±1.)
            bark = t.vol_bark[i] > 0f0 ? t.vol_bark[i] :
                   s.variant isa EasternMontana ? em_bratio(sp, d) : s.variant isa Kootenai ? KT_BKRAT[sp] :
                   bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)
            nvb || v[1] <= 0f0 || ((tcf, mcf, scf) = cftopk(merch, sp, d, h, tcf, mcf, scf, v[1], bark, Int(t.trunc[i])))  # ie/vols.f:198
            bf = bftopk(merch, sp, d, h, bf, bfmax, bark, Int(t.trunc[i]))
        end
        # Volume defect (FVSsn vols.f, SN branch). Two coupled corrections, both keyed off the
        # per-species DBH defect curves (MCDEFECT→CFDEFT, BFDEFECT→BFDEFT) via ALGSLP:
        #   • CUBIC (vols.f:294-325): the pulpwood/topwood part MCFV−SCFV is cut by ICDF% (ICDF≥99
        #     ⇒ all pulpwood gone); sawtimber is left for the board step.
        #   • BOARD (vols.f:419-432): board feet AND sawtimber cubic are cut by IBDF% (≥99 ⇒ both 0),
        #     applied only where board feet exist.
        # Then MCFV = PULPV + (post-board-defect SCFV), so a BFDEFECT also lowers reported merch cubic.
        # ICDF/IBDF are the LARGEST of three sources (vols.f:298): the per-tree DEFECT input, the
        # CFDEFT/BFDEFT DBH curve, and the MCFDLN/BFFDLN log-linear form model VOLCOR=exp(B0+B1·ln(V))
        # (the implied % reduction (V−VOLCOR)/V); the form coefs default to 0/1 ⇒ no-op.
        if anydef
            mcf, scf, bf, icdf, ibdf = _apply_tree_defect(mcf, scf, bf, d, sp, Int(t.defect[i]),
                                              cfdef, bfdef, cff0, cff1, bff0, bff1, anydef_cf, anydef_bf)
            t.defect[i] = _defect_pack(Int(t.defect[i]), icdf, ibdf)   # vols.f:461
        else
            mcf = (mcf - scf) + scf                        # ie/vols.f:330, :446 (PULPV): not always the same number
        end
        t.cuft_vol[i]       = tcf
        t.merch_cuft_vol[i] = mcf
        t.saw_cuft_vol[i]   = scf
        t.bdft_vol[i]       = bf
        econ_log_store!(ecl, i, bf, scf, lbf, lft)   # ie/vols.f:346 (SCFV>0, SN) / :433 (BFV>0) ECVOL
    end
    return s
end
