# =============================================================================
# height_growth.jl (inlandempire) — IE large-tree height growth (ie/htgf.f).
#
# NI conifers (sp<=12,14,23) — identical form to KT:
#   CON = HTCON(sp) + H2COF*HTI^2 + HGLD(sp)*ln(D) + HGLH*ln(HTI)
#   HTG = exp(CON + HDGCOF*ln(DG)) + BIAS;  max(0.1)
# sp15,16 (PM/RM pinyon-juniper): HTG = 0 (no large-tree height growth).
# sp13,17 (LM/PY) + sp18-22 (aspen/CO/MM/PB/OH): COFLM/COFAS Weibull curve (ie/htgf.f:90-160),
#   K by ICR crown class; degenerate guards -> 0.1; DIA=D+DG/bark; PSI/H -> HTG=H-HTI.
# Tail (all): HTG*SCALE*XHT; sp{13,15:22} also *exp(HTCON) (HCOR2 small-tree calib); *MISHGF(=1);
#   SIZCAP(sp,4) height cap.  Per-stand HTCONS: IHT=MAPHAB(ITYPE) -> HGHCH/H2COF/HDGCOF; HTCON(sp)=
#   HGHCH+HGSC(sp) for NI else 0 (+ln(HCOR2) when LHCOR2).
# =============================================================================

const IE_HGLD = Float32[-.04935,-.3899,-.4574,-.09775,-.1555,-.1219,-.2454,-.5720,-.1997,-.5657,-.1219,
                        -.3899,0.0,-.1997,0,0,0,0,0,0,0,0,-.1219]
const IE_HGSC = Float32[-.5342,.1433,.1641,-.6458,-.6959,-.9941,-.6004,.2089,-.5478,.7316,-.9941,
                        .1433,0.0,-.5478,0,0,0,0,0,0,0,0,-.9941]
const IE_HGLH = 0.23315f0
const IE_HTBIAS = 0.4809f0
# MAPHAB(30): ITYPE -> IHT (1..8). Identical to KT_HTMAPHAB.
const IE_HTMAPHAB = Int[1,1, 2,2,2,2,2,2,2, 3,3,4,5,6, 7,7,7,7, 4,4,1,4,4, 8,8,8, 1,1,1,1]
const IE_HGHC  = Float32[2.03035, 1.72222, 1.19728, 1.81759, 2.14781, 1.76998, 2.21104, 1.74090]
const IE_HGLDD = Float32[0.62144, 1.02372, 0.85493, 0.75756, 0.46238, 0.49643, 0.37042, 0.34003]
const IE_HGH2  = Float32[-13.358f-5, -3.809f-5, -3.715f-5, -2.607f-5, -5.200f-5, -1.605f-5, -3.631f-5, -4.460f-5]
# COFLM/COFAS (9,3): Weibull height-curve coefficients (by ICR crown class K). ie/htgf.f DATA.
const IE_COFLM = reshape(Float32[
    37.0,85.0,1.77836,-0.51147,1.88795,1.20654,0.57697,3.57635,0.90283,
    45.0,100.0,1.66674,0.25626,1.45477,1.11251,0.67375,2.17942,0.88103,
    45.0,90.0,1.64770,0.30546,1.35015,0.94823,0.70453,2.46480,1.00316], 9, 3)
const IE_COFAS = reshape(Float32[
    30.0,85.0,2.00995,0.03288,1.81059,1.28612,0.72051,3.00551,1.01433,
    30.0,85.0,2.00995,0.03288,1.81059,1.28612,0.72051,3.00551,1.01433,
    35.0,85.0,1.80388,-0.07682,1.70032,1.29148,0.72343,2.91519,0.95244], 9, 3)

"""height_growth!(s, ::InlandEmpire; scale) — per-tree periodic height increment into trees.ht_growth."""
function height_growth!(s::StandState, ::InlandEmpire; scale::Float32 = 1.0f0)
    p, t, ctl = s.plot, s.trees, s.control
    itype = con_itype(p)                                  # HTCONS (ie/htgf.f:388), RCON-time
    iht = (1 <= itype <= 30) ? IE_HTMAPHAB[itype] : 1
    hghch  = IE_HGHC[iht]
    h2cof  = IE_HGH2[iht]
    hdgcof = IE_HGLDD[iht]
    relden = p.relative_density
    iage = Int(p.stand_age)
    cur_year = current_cycle_year(s)
    icyc = Int(ctl.cycle)
    fint = scale * 10f0                                    # SCALE=FINT/YR, YR=10 => FINT = scale*10
    T = dbg_any(s); D = T && dbg(s, "HTGF"); ord = dbg_ord(s, D);
    xcon = T ? get(dbg_statics(s), :htgf_con, 0f0) : 0f0
    @inbounds for kk in 1:t.n
        i = D ? Int(ord[kk]) : kk
        t.ht_growth[i] = 0.0f0
        t.tpa[i] <= 0.0f0 && continue
        sp = Int(t.species[i])
        d = t.dbh[i]; hti = t.height[i]
        # a height of 0 or less only stops ALOG(HTI); yew sprouts have one where CRATET made their site index negative (docs/FVS_SOURCE_BUGS.md)
        (d <= 0.0f0 || (hti <= 0.0f0 && (sp <= 12 || sp == 14 || sp == 23))) && continue
        dg = t.diam_growth[i]
        # HTCON(sp): NI = HGHCH+HGSC(sp), special = 0; +ln(HCOR2) when LHCOR2 (small-tree calib).
        htcon_ni = hghch + IE_HGSC[sp]
        htcon = (sp <= 12 || sp == 14 || sp == 23) ? htcon_ni : 0.0f0
        (ctl.htg_cor2_on && ctl.htg_cor2[sp] > 0.0f0) && (htcon += flog(ctl.htg_cor2[sp]))
        con = 0.0f0
        htg = 0.0f0
        if sp <= 12 || sp == 14 || sp == 23
            # DG ≤ 0 (e.g. MISTGMOD 0): EXP(CON+HDGCOF·ALOG(0)) = 0 ⇒ HTG = BIAS (patched FVS htgf.f; live traps ALOG(0) — docs/FVS_SOURCE_BUGS.md "htgf.f ALOG(DG)")
            con = htcon + h2cof * hti * hti + IE_HGLD[sp] * flog(d) + IE_HGLH * flog(hti)
            xcon = con
            htg = (dg > 0.0f0 ? fexp(con + hdgcof * flog(dg)) : 0.0f0) + IE_HTBIAS
            htg < 0.1f0 && (htg = 0.1f0)
        elseif sp == 15 || sp == 16
            continue                                       # PI/JU: ie/htgf.f:155-157 GO TO 30 — HTG 0, no TEMHTG
        else
            # LM/PY (13/17) + aspen (18-22) Weibull curve
            iicr = trunc(Int, Float32(t.crown_pct[i]) / 10.0f0 + 0.5f0)
            iicr > 9 && (iicr = 9)
            k = iicr <= 2 ? 1 : iicr <= 7 ? 2 : 3
            cof = (sp == 13 || sp == 17) ? IE_COFLM : IE_COFAS
            c1=cof[1,k]; c2=cof[2,k]; c3=cof[3,k]; c4=cof[4,k]; c5=cof[5,k]; c6=cof[6,k]; c7=cof[7,k]; c8=cof[8,k]; c9=cof[9,k]
            if hti <= 4.5f0 || (0.1f0 + c1) <= d || (4.5f0 + c2) <= hti
                htg = 0.1f0
            else
                temd = d <= 0.2f0 ? 0.2f0 : d
                y1 = (temd - 0.1f0) / c1
                y2 = (hti - 4.5f0) / c2
                fby1 = flog(y1 / (1.0f0 - y1))
                fby2 = flog(y2 / (1.0f0 - y2))
                z = (c4 + c6 * fby2 - c7 * (c3 + c5 * fby1)) * fpow(1.0f0 - c7^2, -0.5f0)
                if sp != 13 && sp != 17
                    zadj = 0.1f0 - 0.10273f0 * z + 0.00273f0 * z * z
                    zadj < 0.0f0 && (zadj = 0.0f0)
                    z = z + zadj
                end
                # young-lodgepole/aspen accelerator (age 10..40, D<9, cycle 1)
                if iage != 0 && icyc == 0                  # FVS ICYC==1 only (jl cycle 0-based); <=1 double-fires
                    ixage = iage + cur_year - Int(ctl.cycle_year[1])
                    if ixage < 40 && ixage > 10 && d < 9.0f0 && z <= 2.0f0
                        zadj = 0.3564f0 * dg * fint / 10f0
                        closur = relden < 100.0f0 ? 1.0f0 : Float32(t.crown_ratio[i]) / 100.0f0
                        D && rpt(s, "(' ELEV',F6.1,'IXAGE',F5.0,'ZADJ',F10.4,'FINT',F6.0,'YR',F6.0,'DG',F10.3,'CLOSUR',F10.1)", p.elevation,
                                 Float32(ixage), zadj, fint, 10f0, dg, closur)
                        zadj = zadj * closur
                        (iicr == 9 || iicr == 8) && (zadj = zadj * 1.1f0)
                        z = z + zadj
                        z > 2.0f0 && (z = 2.0f0)
                    end
                end
                bark = ie_bratio(sp, d)
                dia = d + dg / bark
                if (0.1f0 + c1) > dia
                    psi = c8 * fpow((dia - 0.1f0) / (0.1f0 + c1 - dia), c9) * fexp(z * fpow(1.0f0 - c7^2, 0.5f0) / c6)
                    h = ((psi / (1.0f0 + psi)) * c2) + 4.5f0
                    D && rpt(s, "(1X,'IN HTGF DIA=',F7.3,'DIA+10=',F7.3,'H=',F7.1,'DIA GR=',F8.3,'Z=',E15.8,'NEW H=',F8.1)", d, dia, hti, dg, z, h)
                    h < hti && (h = hti)
                    htg = h - hti
                else
                    htg = 0.1f0
                end
            end
        end
        # tail: SCALE*XHT; sp{13,15:22} also *exp(HTCON); *MISHGF(=1); SIZCAP cap
        xht = active_multiplier(ctl, :htg, sp, cur_year)
        if sp == 13 || (15 <= sp <= 22)
            htg = htg * scale * xht * fexp(htcon)
        else
            htg = htg * scale * xht
        end
        htg *= mis_hg_mult(s, i)                   # htgf.f MISHGF (HGPDMR; MISTHMOD) before TEMHTG/SIZCAP
        t.temhtg[i] = htg                          # ie/htgf.f:299 TEMHTG (copies: htgf_triple_cap! / ie_triple_htg!)
        t.ht_growth[i] = htgf_cap(htg, hti, ctl.sp_size_cap[sp, 4])   # :311-314 SIZCAP(ISPC,4)
        if D                                                             # :303-309, :345
            rpt(s, _F_HTGF_9000, htg, xcon, htcon, h2cof, d, t.dg_prev[i], IE_HGLH, hti + htg, hdgcof, i, sp)
            dbg_mark(s, i)
        end
    end
    T && (dbg_statics(s)[:htgf_con] = xcon)
    return s
end

"""
    ie_triple_htg!(s, stash; scale)

Per-copy TRIPLED height increment for the LARGE (NI-section) IE species, mirroring `ie/htgf.f`
lines 317-347. `htgf.f` recomputes `HTG(ITFN)=EXP(CON+HDGCOF*ALOG(DG(ITFN)))+BIAS` (then floor 0.1,
`*SCALE*XHT`, SIZCAP cap) for each tripled copy using that copy's spread diameter growth `DG(ITFN)` —
`CON` and the start `HT`/`DBH` are the parent's (the copies share `HT(ITFN)=HT(I)`, `DBH(ITFN)=DBH(I)`).
`height_growth!` runs BEFORE `triple_records!` materialises the copies, so it only ever computed the
CENTRAL record's HTG; the upper/lower copies inherited that flat value via `copy_tree!`. FVS instead
spreads them with the diameter spread, so the dominant height (and everything it feeds — crown, mortality,
establishment) diverges. This restores the per-copy spread using the copy DGs already in `stash`
(deterministic — no RNG draw, so the stream is untouched). Small trees are handled by REGENT
(`small_tree_growth!`, which overwrites htgU/htgL and sets is_small); species 13/17-22 take TEMHTG
(htgf_triple_cap!) and 15/16 the slots' stale HTG.
Call right after `height_growth!` and before `small_tree_growth!` (the FVS HTGF→REGENT order).
"""
function ie_triple_htg!(s::StandState, stash; scale::Float32 = 1.0f0)
    stash === nothing && return s
    t, ctl, p = s.trees, s.control, s.plot
    itype = con_itype(p)                                  # HTCONS (ie/htgf.f:388), RCON-time
    iht = (1 <= itype <= 30) ? IE_HTMAPHAB[itype] : 1
    hghch  = IE_HGHC[iht]
    h2cof  = IE_HGH2[iht]
    hdgcof = IE_HGLDD[iht]
    cur_year = current_cycle_year(s)
    nlive = stash.nlive
    dgU = stash.dgU; dgL = stash.dgL
    htgU = stash.htgU; htgL = stash.htgL; htg_copy = stash.htg_copy
    @inbounds for i in 1:nlive
        t.tpa[i] <= 0.0f0 && continue
        sp = Int(t.species[i])
        u = nlive + 2i - 1
        if sp == 15 || sp == 16
            # PI/JU (ie/htgf.f:155-157 GO TO 30): HTG(ITFN)/HTG(ITFN+1) are never written, so REGENT's blend and TRIPLE
            # read what the slots held — TREDEL's leftover HTG, 0 for a slot never used.
            htgU[i] = t.stale_htg[u]; htgL[i] = t.stale_htg[u + 1]; htg_copy[i] = true
            continue
        end
        # NI-section only (htgf.f: sp13/17-22 → TEMHTG copies, htgf_triple_cap!).
        (sp <= 12 || sp == 14 || sp == 23) || continue
        d = t.dbh[i]; hti = t.height[i]
        (d <= 0.0f0 || hti <= 0.0f0) && continue
        htcon_ni = hghch + IE_HGSC[sp]
        htcon = htcon_ni
        (ctl.htg_cor2_on && ctl.htg_cor2[sp] > 0.0f0) && (htcon += flog(ctl.htg_cor2[sp]))
        con = htcon + h2cof * hti * hti + IE_HGLD[sp] * flog(d) + IE_HGLH * flog(hti)
        xht = active_multiplier(ctl, :htg, sp, cur_year)
        cap = ctl.sp_size_cap[sp, 4]
        # :321-324 / :337-339 (the lower copy scales before its floor), each capped (:328-331 / :343-346) against
        # HT(ITFN) — the copy's future slot, stale until TRIPLE writes it
        htgU[i] = htgf_cap(ni_copy_htg(dgU[i], con, hdgcof, IE_HTBIAS, scale, xht, true), t.stale_ht[u], cap)
        htgL[i] = htgf_cap(ni_copy_htg(dgL[i], con, hdgcof, IE_HTBIAS, scale, xht, false), t.stale_ht[u + 1], cap)
        htg_copy[i] = true
    end
    return s
end
