# =============================================================================
# height_growth.jl (easternmontana) — EM large-tree height growth (em/htgf.f + em/pothtg.f).
#
# Main Wykoff conifers (sp1-3,7-10,18): POTHTG (per-species site-index height-age curve → potential
# 10-yr height growth PHTG, dubs t.birth_age=EFAGE if ≤0) → RALPH correction → relative-height modifier.
#   RALPH: PHTG = PHTG·0.706·(1−e^(−10.19·CR))·(1−e^(−1.8158·DG))^0.944 + 0.0265·H
#   modifier: RLHTMD = exp(C3MOD·((H/AVH)^C4MOD − 1)); HTMOD=min(RLHTMD,1); HTG=max(PHTG·HTMOD, 0.1)
#   C3MOD=2.54119, C4MOD=0.250537 (em/htgf.f:130-131, fixed). SI50 for DF(sp3), SI100 for the others.
# LL(5)/LM(4)/aspen(12,17)/RM(6)/CO(11,13-16,19) have their own special forms.
# =============================================================================

const _EM_C3MOD = 2.54119f0
const _EM_C4MOD = 0.250537f0
const _EM_RALPH_DGC = 0.1f0 * 18.158f0     # htgf.f:199 `-0.1*18.158*DG(I)` constant-folded in REAL*4 (=1.8158001f0)

# em/htgf.f COFLM (LM, sp4) / COFAS (aspen+CO, sp11-17,19) Schreuder-Hafley SB height coeffs, by crown
# class K=1..3 (columns). Row order = COF1..COF9. K from IICR=int(ICR/10+0.5): {1,2}→1 {3-7}→2 {8,9}→3.
const _EM_COFLM = Float32[  # [9 coeffs × 3 crown classes]
    37.0    45.0    45.0
    85.0   100.0    90.0
    1.77836 1.66674 1.64770
   -0.51147 0.25626 0.30546
    1.88795 1.45477 1.35015
    1.20654 1.11251 0.94823
    0.57697 0.67375 0.70453
    3.57635 2.17942 2.46480
    0.90283 0.88103 1.00316]
const _EM_COFAS = Float32[
    30.0    30.0    35.0
    85.0    85.0    85.0
    2.00995 2.00995 1.80388
    0.03288 0.03288 -0.07682
    1.81059 1.81059 1.70032
    1.28612 1.28612 1.29148
    0.72051 0.72051 0.72343
    3.00551 3.00551 2.91519
    1.01433 1.01433 0.95244]

# em/htgf.f HTCONS: LL(sp5) height habitat constants. ITYPE(1..30) → IHT(1..8) via MAPHAB; per-IHT
# HGHC (intercept), HGLDD (ln DG coef), HGH2 (H² coef). HTCON(5)=HGHC(IHT)−0.5478 (others 0).
const _EM_HT_MAPHAB = Int[1,1,2,2,2,2,2,2,2,3,3,4,5,6,7,7,7,7,4,4,1,4,4,8,8,8,1,1,1,1]
const _EM_HGHC  = Float32[2.03035, 1.72222, 1.19728, 1.81759, 2.14781, 1.76998, 2.21104, 1.74090]
const _EM_HGLDD = Float32[0.62144, 1.02372, 0.85493, 0.75756, 0.46238, 0.49643, 0.37042, 0.34003]
const _EM_HGH2  = Float32[-13.358f-5, -3.809f-5, -3.715f-5, -2.607f-5, -5.200f-5, -1.605f-5, -3.631f-5, -4.460f-5]

# em/pothtg.f: potential 10-yr height growth for the main conifers. Sets t.birth_age[i]=EFAGE if ≤0.
@inline function em_pothtg(sp::Int, h::Float32, si::Float32, i::Int, t)::Float32
    if sp == 1 || sp == 2 || sp == 7 || sp == 18          # WB/WL/LP/OS — Alexander-Tackle-Dahms (SI100)
        ccf = 125f0
        a = 9.72443f0 - 0.00091f0 * si * ccf - h
        b = -0.23733f0 + 0.0149f0 * si
        c = 0.00160f0 - 0.00005f0 * si
        tem = b * b - 4f0 * a * c; tem < 0f0 && (tem = 0f0)
        efage = c != 0f0 ? (-b + sqrt(tem)) / (2f0 * c) : -a / b
        t.birth_age[i] <= 0f0 && (t.birth_age[i] = efage)
        e10 = efage + 10f0
        return -2.3733f0 + 0.00160f0 * (e10*e10 - efage*efage) + 0.1490f0 * si - 0.00005f0 * si * (e10*e10 - efage*efage)
    elseif sp == 3                                        # DF — Monserud 1985 (SI50)
        z1 = 0.3197f0; z2 = 1.0232f0
        temht = h - 4.5f0; temht == 1f0 && (temht = 1.1f0)
        temsi = si - 4.5f0
        term1 = (42.397f0 * fpow(temsi, z1)) / temht - 1f0
        term1 <= 0f0 && return 0f0
        term1 = flog(term1)
        efage = fexp((term1 + z2 * flog(temsi) - 9.7278f0) / (-1.2934f0))
        t.birth_age[i] <= 0f0 && (t.birth_age[i] = efage)
        e10 = efage + 10f0
        h10 = (42.397f0 * fpow(temsi, z1)) / (1f0 + fexp(9.7278f0 - 1.2934f0 * flog(e10) - flog(temsi) * z2))
        return h10 - temht
    elseif sp == 8 || sp == 9                             # ES/AF — Alexander look-alike (SI100)
        a = si; b = 0.931764f0; c = 0.01679f0; d = 0.302381f0
        h >= a && return 1f0
        term1 = flog((1f0 - fpow(h / a, 1f0 - d)) / b)
        efage = term1 / (-c)
        t.birth_age[i] <= 0f0 && (t.birth_age[i] = efage)
        e10 = efage + 10f0
        h10 = a * fpow(1f0 - b * fexp(-c * e10), 1f0 / (1f0 - d))
        return h10 - h
    elseif sp == 10                                       # PP — Meyer look-alike (SI100)
        p1 = 3.635794f0; p2 = 0.916307f0; p3 = 6.09478f0; p4 = 0.96483f0; p5 = 0.277025f0
        term1 = ((p1 * fpow(si, p2)) / h) - 1f0
        term1 <= 0f0 && return 0f0
        term1 = flog(term1)
        efage = fexp((term1 - p3 + p5 * flog(si)) / (-p4))
        t.birth_age[i] <= 0f0 && (t.birth_age[i] = efage)
        e10 = efage + 10f0
        h10 = p1 * fpow(si, p2) / (1f0 + fexp(p3 - p4 * flog(e10) - p5 * flog(si)))
        return h10 - h
    end
    return 0f0
end

function height_growth!(s::StandState, ::EasternMontana; scale::Float32 = 1.0f0)
    p, t, c = s.plot, s.trees, s.calib
    avh = p.avg_height
    # Young-small-tree HTG accelerator context (em/htgf.f:311-328 — SB branch, LM/CO/aspen only):
    # gate on IAGE>0 (FIA StandInit sets STAND_AGE) and ICYC==1 (jl cycle 0). PCT lives in t.crown_ratio.
    relden = p.relative_density
    iage = Int(p.stand_age)
    iy1 = Int(s.control.cycle_year[1]); cur_year = current_cycle_year(s); icyc = Int(s.control.cycle)
    # LL(sp5) habitat-dependent height constants (em/htgf.f HTCONS), resolved once per stand.
    itype = con_itype(p); (itype < 1 || itype > 30) && (itype = 1)   # HTCONS (em/htgf.f:461), RCON-time
    iht = _EM_HT_MAPHAB[itype]
    ll_h2cof = _EM_HGH2[iht]; ll_hdgcof = _EM_HGLDD[iht]
    ll_htcon = _EM_HGHC[iht] - 0.5478f0
    sc = s.control.sp_size_cap
    # em/htgf.f:163-428: PROB≤0 (copies HTG 0) and RM juniper (:231 GO TO 30 — HTG(I)=0, the copies' HTG(ITFN) never
    # written) leave the loop before TEMHTG; every other record reaches label 60 (the small ones with HTG=0) and so the
    # central cap (:386-389) and the LTRIP block (:391-422, htgf_triple_cap! / em_triple_htg!).
    D = dbg(s, "HTGF"); ord = dbg_ord(s, D)
    D && (_dbg_htgf_enter!(s); _dbg_htgf_begin!(s))
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        htg = _em_htg_large(s, i, scale, avh, relden, iage, iy1, cur_year, icyc, ll_htcon, ll_h2cof, ll_hdgcof, D)
        D && htg >= 0f0 && dbg_mark(s, i)
        if htg < 0f0
            t.ht_growth[i] = 0f0
        else
            t.temhtg[i] = htg                                  # em/htgf.f:382 TEMHTG
            t.ht_growth[i] = htgf_cap(htg, t.height[i], sc[t.species[i], 4])   # :386-389 SIZCAP(ISPC,4)
        end
    end
    D && rpt(s, "(' LEAVING SUBROUTINE HTGF  CYCLE =',I5)", dbg_icyc(s))
    return s
end

# em/htgf.f:164-380 one record's HTG up to TEMHTG (·SCALE·XHT·MISHGF, before the size cap); −1 for the records that
# jump to label 30 (PROB≤0, RM juniper).
function _em_htg_large(s::StandState, i::Int, scale::Float32, avh::Float32, relden::Float32, iage::Int, iy1::Int,
                       cur_year, icyc::Int, ll_htcon::Float32, ll_h2cof::Float32, ll_hdgcof::Float32, D::Bool = false)::Float32
    p, t = s.plot, s.trees
    # em/htgf.f:366-374, statement 60: HTG·SCALE·XHT and format 9000
    leave(g) = (D && rpt(s, "(' 9000 HTGF, HTG=',F8.4,' HTCON=',F8.4,' H2COF=',F12.8,' D =',F8.4/' WK1=',F8.4,' HTNEW=',F8.4,' HDGCOF=',F8.4,' I=',I4,' ISPC=',I2)",
        g, t.species[i] == 5 ? ll_htcon : s.calib.htg_cor[t.species[i]], ll_h2cof, t.dbh[i], t.dg_prev[i], t.height[i] + g, ll_hdgcof, i, t.species[i]); g)
    @inbounds begin
        t.tpa[i] <= 0f0 && return -1f0
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        sp == 6 && return -1f0                              # RM juniper: em/htgf.f:231 GO TO 30 (REGENT grows it)
        (d <= 0f0 || h <= 0f0) && return 0f0
        xht = active_multiplier(s.control, :htg, sp, cur_year)   # em/htgf.f:138 XHT=XHMULT (HTGMULT keyword)
        if sp <= 3 || (7 <= sp <= 10) || sp == 18          # main Wykoff conifers
            h <= 4.5f0 && return leave(0f0)                 # :187 GO TO 60 with HTG=0 (→ REGENT)
            cr = Float32(t.crown_pct[i]) / 100f0
            dg = t.diam_growth[i]
            si = p.sp_site_index[sp]                        # SI50 (DF) / SI100 (others), per site_setup!
            phtg = em_pothtg(sp, h, si, i, t)
            # htgf.f:198-200 `(1.0-EXP(-0.1*18.158*DG(I)))**0.944`: the Fortran left-to-right product folds the
            # constants 0.1*18.158 at compile time in REAL*4 (1.8158001, one ULP above the literal 1.8158); EXP and
            # ** are gfortran expf/powf (fexp/fpow), not Julia's exp/^ (1-ULP HTG drift on tripled LP/DF records).
            phtg = phtg * 0.706f0 * (1f0 - fexp(-10.19f0 * cr)) * fpow(1f0 - fexp(-(_EM_RALPH_DGC * dg)), 0.944f0) + 0.0265f0 * h
            rlhtmd = avh > 0f0 ? fexp(_EM_C3MOD * (fpow(h / avh, _EM_C4MOD) - 1f0)) : 1f0
            htmod = rlhtmd > 1f0 ? 1f0 : rlhtmd
            D && _dbg_em_pot!(s, i, sp, h, avh, cr, dg, si, phtg, rlhtmd)
            htg = phtg * htmod
            htg < 0.1f0 && (htg = 0.1f0)
            return leave(htg * (scale * xht)) * mis_hg_mult(s, i)   # htgf.f:366 HTG=SCALE*XHT*HTG; :380 ·MISHGF
        elseif sp == 5
            # LL (NI form, em/htgf.f:222-226): CON = HTCON + H2COF·H² − 0.1997·lnD + 0.23315·lnH.
            D && h <= 4.5f0 && _dbg_em_ll!(s, i, h, d, scale * xht, ll_htcon, ll_h2cof, ll_hdgcof, leave)
            h <= 4.5f0 && return 0f0                        # (REGENT grows it: D ≤ XMIN ⇒ XWT 0)
            dg = t.diam_growth[i]
            con = ll_htcon + ll_h2cof * h * h - 0.1997f0 * flog(d) + 0.23315f0 * flog(h)
            # htgf.f:224 HTG=EXP(CON+HDGCOF*ALOG(DG))+0.4809 — DG=0 ⇒ ALOG=−Inf ⇒ EXP=0 ⇒ 0.4809 (not 0.1)
            htg = (dg > 0f0 ? fexp(con + ll_hdgcof * flog(dg)) : 0f0) + 0.4809f0
            htg < 0.1f0 && (htg = 0.1f0)
            return leave(htg * (scale * xht)) * mis_hg_mult(s, i)   # htgf.f:366 HTG=SCALE*XHT*HTG; :380 ·MISHGF
        else
            # LM(4)/CO(11,13-16,19)/aspen(12,17) — Schreuder-Hafley SB height (em/htgf.f:236-358). COFLM for
            # sp4, COFAS otherwise. Young-tree accelerator at :311 DOES fire on FIA stands (IAGE=STAND_AGE, e.g. 18).
            iicr = trunc(Int, Float32(t.crown_pct[i]) / 10f0 + 0.5f0); iicr > 9 && (iicr = 9); iicr < 1 && (iicr = 1)
            k = iicr <= 2 ? 1 : (iicr <= 7 ? 2 : 3)
            cof = sp == 4 ? _EM_COFLM : _EM_COFAS
            cof1 = cof[1,k]; cof2 = cof[2,k]; cof3 = cof[3,k]; cof4 = cof[4,k]; cof5 = cof[5,k]
            cof6 = cof[6,k]; cof7 = cof[7,k]; cof8 = cof[8,k]; cof9 = cof[9,k]
            # bounds: outside the fitted SB range ⇒ HTG=0.1 (from regent for these small trees)
            if h <= 4.5f0 || (0.1f0 + cof1) <= d || (4.5f0 + cof2) <= h || d <= 0.1f0
                return leave(0.1f0 * (scale * xht)) * mis_hg_mult(s, i)
            end
            temd = d <= 0.2f0 ? 0.2f0 : d
            y1 = (temd - 0.1f0) / cof1; y2 = (h - 4.5f0) / cof2
            fby1 = flog(y1 / (1f0 - y1)); fby2 = flog(y2 / (1f0 - y2))
            z = (cof4 + cof6 * fby2 - cof7 * (cof3 + cof5 * fby1)) * fpow(1f0 - cof7 * cof7, -0.5f0)
            if sp != 4
                zadj = 0.1f0 - 0.10273f0 * z + 0.00273f0 * z * z
                zadj < 0f0 && (zadj = 0f0)
                z += zadj
            end
            # em/htgf.f:311-328 young-small-tree HTG accelerator (Targhee-based). First cycle only (ICYC==1 ⇒
            # jl icyc==0), young (10<IXAGE<40), small (D<9), and only if Z not already ≥2. ZADJ=.3564·DG·FINT/YR,
            # scaled by CLOSUR=PCT/100 (=1 when RELDEN<100), +10% for long crowns (IICR 8/9); Z capped at 2.
            if iage != 0 && icyc == 0
                ixage = iage + cur_year - iy1
                if ixage < 40 && ixage > 10 && d < 9.0f0 && z <= 2.0f0
                    zadj = 0.3564f0 * t.diam_growth[i] * scale
                    closur = relden < 100.0f0 ? 1.0f0 : Float32(t.crown_ratio[i]) / 100.0f0
                    D && rpt(s, "(' ELEV',F6.1,'IXAGE',F5.0,'ZADJ',F10.4,'FINT',F6.0,'YR',F6.0,'DG',F10.3,'CLOSUR',F10.1)", p.elevation, Float32(ixage), zadj,
                             scale * 10f0, 10f0, t.diam_growth[i], closur)
                    zadj *= closur
                    (iicr == 9 || iicr == 8) && (zadj *= 1.1f0)
                    z += zadj; z > 2.0f0 && (z = 2.0f0)
                end
            end
            bark = em_bratio(sp, d)
            dia = d + t.diam_growth[i] / bark
            if (0.1f0 + cof1) > dia
                psi = cof8 * fpow((dia - 0.1f0) / (0.1f0 + cof1 - dia), cof9) *
                      fexp(z * fpow(1f0 - cof7 * cof7, 0.5f0) / cof6)
                hnew = (psi / (1f0 + psi)) * cof2 + 4.5f0
                D && rpt(s, "(1X,'IN HTGF DIA=',F7.3,'DIA+10=',F7.3,'H=',F7.1,'DIA GR=',F8.3,'Z=',E15.8,'NEW H=',F8.1)", d, dia, hnew, t.diam_growth[i], z, hnew)
                hnew < h && (hnew = h)
                return leave((hnew - h) * (scale * xht)) * mis_hg_mult(s, i)
            else
                return leave(0.1f0 * (scale * xht)) * mis_hg_mult(s, i)
            end
        end
    end
end

# em/htgf.f:189-214, the lines of the species that go through POTHTG; `phtg` is PHTG after the crown and diameter terms
function _dbg_em_pot!(s, i::Int, sp::Int, h::Float32, avh::Float32, cr::Float32, dg::Float32, si::Float32, phtg::Float32, rlh::Float32)
    t = s.trees; s5, s1 = sp == 3 ? (si, 0f0) : (0f0, si)
    dbg_pothtg(s, i, sp, h, s5, s1); p0 = em_pothtg(sp, h, si, i, t)
    rpt(s, "(' IN HTGF CALLING POTHTG ISPC,H,SI50,SI100,PHTG,ABIRTH=',I5,5F10.0)", sp, h, s5, s1, p0, t.birth_age[i])   # POTHTG has set ABIRTH
    rpt(s, "(' I,ICR,DG,HT,PHTG',2I6,3E15.5)", i, t.crown_pct[i], dg, h, p0)
    rpt(s, "(' IN HTGF 50F PHTG,C1MOD,C2MOD,CR,C3MOD,H,AVH,C4MOD =',8F10.5)", phtg, 1.117148f0, -4.26558f0, cr, _EM_C3MOD, h, avh, _EM_C4MOD)
    rpt(s, "(' HTG SI50,100,H,AVH,CRMD,RLMD,PHTG,ISPC',7F10.2,I5)", s5, s1, h, avh, 1f0, rlh, phtg, sp)
    return
end
# em/htgf.f:222-227 for a larch below 4.5 ft, which the port leaves to REGENT: HTGF has an increment for it too
function _dbg_em_ll!(s, i::Int, h::Float32, d::Float32, f::Float32, con0::Float32, h2::Float32, hdg::Float32, leave)
    g = s.trees.diam_growth[i]; con = con0 + h2 * h * h - 0.1997f0 * flog(d) + 0.23315f0 * flog(h)
    x = max((g > 0f0 ? fexp(con + hdg * flog(g)) : 0f0) + 0.4809f0, 0.1f0)
    dbg_htgf_own!(s, i, leave(x * f) * mis_hg_mult(s, i))
    return
end

# em/htgf.f:391-422 (LTRIP) — each tripled copy's LARGE-tree height increment. LL (sp 5, NI form) recomputes it from
# the COPY's own DG, HTG(ITFN)=EXP(CON+HDGCOF·ln DG(ITFN))+0.4809 (floored 0.1, ·SCALE·XHT, SIZCAP on the slot's HT);
# every other species copies the central's pre-cap TEMHTG (htgf_triple_cap!). REGENT's XWT blend
# (em/regent.f:838, LL XMIN 2 … XMAX 10) reads these per-copy values for the copies.
function em_triple_htg!(s::StandState, stash; scale::Float32 = 1.0f0)
    stash === nothing && return s
    t, p, ctl = s.trees, s.plot, s.control
    itype = con_itype(p); (itype < 1 || itype > 30) && (itype = 1)   # HTCONS (em/htgf.f:461), RCON-time
    iht = _EM_HT_MAPHAB[itype]
    h2cof = _EM_HGH2[iht]; hdgcof = _EM_HGLDD[iht]; htcon = _EM_HGHC[iht] - 0.5478f0
    cur_year = current_cycle_year(s)
    nl = stash.nlive
    @inbounds for i in 1:nl
        u = nl + 2i - 1
        if Int(t.species[i]) == 6 && t.tpa[i] > 0f0
            # RM juniper (em/htgf.f:231 GO TO 30): HTG(ITFN)/HTG(ITFN+1) are never written, so REGENT's XWT blend
            # (em/regent.f) and TRIPLE read what the slots held — TREDEL's leftover HTG, 0 for a slot never used.
            stash.htgU[i] = t.stale_htg[u]; stash.htgL[i] = t.stale_htg[u + 1]; stash.htg_copy[i] = true
            continue
        end
        (Int(t.species[i]) == 5 && t.tpa[i] > 0f0) || continue
        d = t.dbh[i]; h = t.height[i]
        (d <= 0f0 || h <= 4.5f0) && continue
        con = htcon + h2cof * h * h - 0.1997f0 * flog(d) + 0.23315f0 * flog(h)
        xht = active_multiplier(ctl, :htg, 5, cur_year)
        cap = ctl.sp_size_cap[5, 4]
        # :394-396 / :409-411 (the lower copy scales before its 0.1 floor), then :403-406 / :418-421 SIZCAP against
        # HT(ITFN) — the copy's future slot (stale until TRIPLE writes it)
        stash.htgU[i] = htgf_cap(ni_copy_htg(stash.dgU[i], con, hdgcof, 0.4809f0, scale, xht, true), t.stale_ht[u], cap)
        stash.htgL[i] = htgf_cap(ni_copy_htg(stash.dgL[i], con, hdgcof, 0.4809f0, scale, xht, false), t.stale_ht[u + 1], cap)
        stash.htg_copy[i] = true
    end
    return s
end
