# =============================================================================
# mortality.jl (britishcolumbia) — BC mortality driver (canada/bc/morts.f). CHUNK 7.
#
# DUAL-REGIME (LV2ATV, becset.f:855):
#   • V2 (ESSF/MS/PP zones): Hamilton RIP regression (morts.f:552-578) with MORCON's per-species GMULT/REIN at
#     BECSET's ITYPE, scaled by V2SEICOR for SEI species (morts.f:1004-1031) — bc_v2_mortality!.
#   • V3 (ICH/IDF/SBS/SBPS incl. all_BC): per-species branch —
#       – TABULAR species (PW LW FD BG HW CW PL SE PY; sp3/sp14→FD, sp4/sp9→BG): RIP = TMRT(mrtcls,ba,dbh)
#         = FMRT(beccls,mrtcls,ba,dbh)/100  (BECCLS: ICH/SBS→1, IDF/SBPS/SBSdw2→2; MORCON morts.f:1109-1117);
#       – LMRT hardwoods (EP AT AC OH = sp11/12/13/15): logistic survival→mortality (LMRT(1) coefs);
#       – else (MRTCLS=0, not in LMRT): RIP = 99 (complete mortality) — no BC species hits this.
# The BAMAX-approach tail (RZ / RIPP / SIZCAP / climate-death SDIMAX<5) is IDENTICAL to the shared
# western driver (mirrors KT src/variants/kootenai/mortality.jl). Reuses the shared apply-tail
# (book_mortality_snags! + TPA removal). MORTMULT window + ESFLTR best-tree immunity: besttree_mort_x!.
# =============================================================================

# --- V3 tabular mortality table (morts.f:207-354). Annual %/yr; /100 → annual proportion in TMRT. ---
# BC_FMRT[bec, mrtcls, ba(1-5), dbh(1-4)];  bec: 1=ICH, 2=IDF.  mrtcls: 1PW 2LW 3FD 4BG 5HW 6CW 7PL 8SE 9PY.
const BC_DBHBRK = Float32[10f0, 25f0, 40f0]           # cm DBH-class breaks (DX ≤ brk)
const BC_BABRK  = Float32[20f0, 30f0, 40f0, 50f0]     # m²/ha BA-class breaks (BAX ≤ brk)

# One 5×4 (BA×DBH) block per (bec,spp). Rows = BA class, cols = DBH class.
const _BC_FMRT_BLOCKS = Dict{Tuple{Int,Int},Matrix{Float32}}(
    # ICH,PW (IDF PW = ICH)
    (1,1) => Float32[0.153 0.141 0.088 0.062; 0.305 0.281 0.176 0.124; 0.305 0.281 0.176 0.124; 0.364 0.266 0.188 0.124; 0.462 0.266 0.188 0.124],
    # ICH,LW (IDF LW = ICH)
    (1,2) => Float32[0.196 0.185 0.131 0.058; 0.393 0.370 0.263 0.115; 0.393 0.350 0.263 0.115; 0.456 0.334 0.263 0.115; 0.456 0.334 0.263 0.115],
    # ICH,FD
    (1,3) => Float32[0.281 0.072 0.136 0.123; 0.563 0.145 0.272 0.245; 0.592 0.297 0.272 0.245; 0.400 0.326 0.181 0.326; 0.159 0.385 0.233 0.252],
    # IDF,FD (distinct)
    (2,3) => Float32[0.265 0.259 0.305 0.213; 0.529 0.518 0.609 0.427; 0.515 0.443 0.332 0.358; 0.409 0.647 0.689 0.163; 0.409 0.510 0.247 0.163],
    # ICH,BG(BL) (IDF = ICH)
    (1,4) => Float32[0.103 0.108 0.064 0.020; 0.205 0.216 0.127 0.039; 0.480 0.392 0.216 0.039; 0.510 0.223 0.187 0.079; 0.202 0.092 0.070 0.070],
    # ICH,HW (IDF = ICH)
    (1,5) => Float32[0.125 0.101 0.076 0.045; 0.251 0.202 0.153 0.089; 0.198 0.330 0.210 0.089; 0.288 0.330 0.210 0.089; 0.394 0.200 0.151 0.103],
    # ICH,CW (IDF = ICH)
    (1,6) => Float32[0.078 0.068 0.065 0.059; 0.157 0.136 0.130 0.119; 0.225 0.142 0.136 0.130; 0.295 0.223 0.151 0.151; 0.202 0.092 0.070 0.049],
    # ICH,PL
    (1,7) => Float32[0.218 0.317 0.196 0.116; 0.435 0.633 0.391 0.232; 0.457 0.607 0.276 0.232; 0.391 0.468 0.405 0.232; 0.256 0.388 0.128 0.232],
    # IDF,PL (distinct)
    (2,7) => Float32[0.282 0.226 0.130 0.130; 0.563 0.452 0.260 0.260; 0.493 0.445 0.195 0.195; 0.413 0.592 0.245 0.245; 0.413 0.287 0.433 0.245],
    # ICH,SE (combined ICH+IDF)
    (1,8) => Float32[0.126 0.101 0.122 0.058; 0.253 0.202 0.244 0.116; 0.253 0.202 0.244 0.116; 0.253 0.242 0.242 0.116; 0.219 0.182 0.152 0.116],
    # ICH,PY (same as IDF)
    (1,9) => Float32[0.168 0.116 0.089 0.063; 0.335 0.231 0.179 0.127; 0.320 0.222 0.092 0.046; 0.662 0.434 0.206 0.220; 0.662 0.434 0.206 0.220],
)

"""Assemble BC_FMRT[bec,spp,ba,dbh] from the per-block table, filling IDF=ICH where IDF is not distinct."""
function _bc_build_fmrt()
    fmrt = zeros(Float32, 2, 9, 5, 4)
    for spp in 1:9, bec in 1:2
        blk = get(_BC_FMRT_BLOCKS, (bec, spp), _BC_FMRT_BLOCKS[(1, spp)])  # IDF → ICH fallback
        @inbounds for iba in 1:5, idbh in 1:4
            fmrt[bec, spp, iba, idbh] = blk[iba, idbh]
        end
    end
    fmrt
end
const BC_FMRT = _bc_build_fmrt()

# species → tabular MRTCLS (morts.f:512-530); 0 = not tabular (LMRT hardwood or complete-mort).
const BC_MORT_MRTCLS = Int[1, 2, 3, 4, 5, 6, 7, 8, 4, 9, 0, 0, 0, 3, 0]  # sp3/14→FD(3), sp4/9→BG(4)

# LMRT(1) logistic (morts.f:366-386, applies to sp 11,12,13,15 in all V3 zones).
# COEF order (morcon.f copy): CON, INVDBH, DBH, DBHSQ, RDBH, BAL, SQRTBA, SPH.
const BC_LMRT_SPP  = (11, 12, 13, 15)
const BC_LMRT_COEF = Float32[-2.774444f0, 0.684626f0, -0.180211f0, 0.004550f0,
                             -0.634960f0, 0.063153f0, -0.276905f0, 0.000100f0]
@inline _bc_lmrt_fit(sp::Integer) = sp in BC_LMRT_SPP

"""BEC-class for the tabular table (MORCON morts.f:1100-1107): ICH/SBS→1, IDF/SBPS→2, SBSdw2→2."""
function bc_beccls(zone::AbstractString, series::AbstractString)
    bec = 1
    occursin("ICH", zone)  && (bec = 1)
    occursin("IDF", zone)  && (bec = 2)
    occursin("SBPS", zone) && (bec = 2)
    occursin("SBS", zone)  && (bec = 1)
    occursin("SBSdw2", series) && (bec = 2)
    bec
end

"""LV2ATV (becset.f:855): V3 (false) for ICH/IDF/SBS/SBPS zones, else V2 (true)."""
function bc_lv2atv(zone::AbstractString)
    v3 = occursin("ICH", zone) || occursin("IDF", zone) ||
         occursin("SBS", zone) || occursin("SBPS", zone)
    !v3
end

"""
    mortality!(s, ::BritishColumbia; fint, book_snags)

BC mortality (canada/bc/morts.f). V3 per-species RIP (tabular FMRT / LMRT logistic) → RIPP (BAMAX/RZ
weighting) → WKI = P·(1−(1−RIPP)^FINT); climate-death when weighted SDImax < 5. The V2 zones (ESSF/MS/PP) run
`bc_v2_mortality!` below (strict-oracle test: test/integration/test_bcv2sei.jl). Reuses the shared apply-tail.
"""
function mortality!(s::StandState, ::BritishColumbia; fint::Float32 = 10.0f0, book_snags::Bool = true)
    p, t = s.plot, s.trees
    n = t.n; n == 0 && return _clim_mort_empty!(s, fint)   # ITRN=0 ⇒ bc/morts.f:423 GOTO 100 ⇒ CLMORTS
    killed = @view s.scratch.mort_killed[1:n]; fill!(killed, 0f0)
    zone, series = bc_stand_zone(s)
    bc_lv2atv(zone) && return bc_v2_mortality!(s; fint = fint, book_snags = book_snags)
    beccls = bc_beccls(zone, series)
    ba = p.basal_area
    sdimax0 = stand_sdimax(s)                             # SDICAL XMAX before CLMAXDEN (BAMAX is set from this)
    sdimax = clim_sdical_xmax(s, sdimax0, fint)   # SDICAL (+ CLMAXDEN)
    # BAMAX: user (control.ba_max) or SDICAL Stage default = SDImax·0.5454154·PMSDIU (PMSDIU=0.85). sdical.f:204
    bamax = s.control.ba_max > 0f0 ? s.control.ba_max : sdimax0 * 0.5454154f0 * 0.85f0   # sdical.f:204 BAMAX = XMAX·0.5454154·PMSDIU is set BEFORE :216 CLMAXDEN adjusts XMAX ⇒ pre-climate XMAX
    bamax <= 0f0 && (bamax = 1f0)
    # stand sums (morts.f:436-472): T, SD2SQ → DQ10; AVED (BA-weighted mean DBH, inches)
    rows = dbg_any(s) ? dbg_bc_head!(s, bamax, sdimax) : nothing
    tt = 0f0; sd2sq = 0f0; dsum = 0f0; wprob = 0f0
    @inbounds for i in 1:n
        pr = t.tpa[i]; d = t.dbh[i]; sp = Int(t.species[i])
        bark = bc_bratio(sp)
        g = t.diam_growth[i] / bark
        sd2sq += pr * (d * d + (2f0 * d * g + g * g)); tt += pr   # morts.f:444-445 D*D+CIOBDS, CIOBDS=(2*D*G+G*G)
        wprob += pr; dsum += d * pr
    end
    tt < 1f-6 && @goto morts45   # nothing to kill — still reaches CLMORTS
    dq10 = sqrt(sd2sq / tt)
    deltba = 0.005454154f0 * dq10 * dq10 * tt - ba
    ba10 = ba + (bamax - ba) / bamax * deltba
    tb = ba10 / (0.005454154f0 * dq10 * dq10)
    ttb = (tt - tb) / tt; ttb > 0.9999f0 && (ttb = 0.9999f0)
    rz = 1f0 - fpow(1f0 - ttb, 0.1f0)
    aved = dsum / wprob
    # metric stand values (morts.f:476-492): BAX (m²/ha), SPH (stems/ha), BA-class
    bax = ba * BC_FT2pACRtoM2pHA
    sph = tt * 2.471f0                                    # HAtoACR
    bacls = 5
    @inbounds for i in 1:4
        if bax <= BC_BABRK[i]; bacls = i; break; end
    end
    sqrtbax = sqrt(bax)
    sc = s.control.sp_size_cap
    @inbounds for i in 1:n
        sp = Int(t.species[i]); pr = t.tpa[i]; pr <= 0f0 && continue
        d = t.dbh[i]; bark = bc_bratio(sp)
        dx = max(2.5f0, d * BC_INtoCM)                    # cm, ≥2.5
        reldbh = dx / max(2.5f0, aved * BC_INtoCM)
        mrtcls = BC_MORT_MRTCLS[sp]
        if mrtcls > 0                                     # TABULAR (morts.f:594-601)
            dbhcls = 4
            for j in 1:3
                if dx <= BC_DBHBRK[j]; dbhcls = j; break; end
            end
            rip = BC_FMRT[beccls, mrtcls, bacls, dbhcls] / 100f0
        elseif _bc_lmrt_fit(sp)                           # LMRT logistic (morts.f:610-625)
            bal = (1f0 - t.crown_ratio[i] / 100f0) * bax
            c = BC_LMRT_COEF
            rip = c[1] + c[2] / dx + c[3] * dx + c[4] * dx * dx +
                  c[5] * reldbh + c[6] * bal + c[7] * sqrtbax + c[8] * sph
            rip = max(-70f0, min(70f0, rip))
            rip = 1f0 - (1f0 / (1f0 + fexp(rip)))
        else                                              # no estimate → complete mortality
            rip = 1f0 - (1f0 / (1f0 + fexp(min(70f0, 99f0))))
        end
        # BAMAX-approach RIPP (morts.f:632-637) — identical to shared western driver
        ripp = ba * rz
        ba <= bamax && (ripp += (bamax - ba) * rip)
        ripp /= bamax
        ripp < rip && (ripp = rip); ripp > 1f0 && (ripp = 1f0)
        # morts.f:642-655 X=1; IF(D.GE.D1.AND.D.LT.D2) X=XMORT (V3: D=DBH(I) unclamped); ESFLTR best-tree immunity
        x = active_mort_mult(s.control, sp, current_cycle_year(s), d)
        x = besttree_mort_x!(t, i, x, current_cycle_year(s), fint)
        wki = pr * (1f0 - fpow(1f0 - ripp, fint)) * x          # morts.f:660
        gsc = (t.diam_growth[i] / bark) * (fint / 10f0)
        if (d + gsc) >= sc[sp, 1] && trunc(Int, sc[sp, 3]) != 1
            wki = max(wki, pr * sc[sp, 2] * fint / 10f0)
        end
        wki > pr && (wki = pr)
        sdimax < 5f0 && (wki = pr)                        # climate death (morts.f:676-678)
        killed[i] = wki
        rows === nothing || dbg_bc_tree!(s, rows, i, sp, d, gsc, reldbh, ba, pr, wki, (d + gsc) >= sc[sp, 1] && trunc(Int, sc[sp, 3]) != 1, fint)
    end
    # NEWSPRED C6 payoff: MAX-combine the DM-induced mortality (mismrt.f) from each tree's DMR into
    # `killed` (WK2=max(WK2,PROB·rate)) — the extra kill that closes the YSM under-mortalization. Gated
    # on _dm_effects_variant (BC included) + self-inert when no tree carries DMR. BC's spatial NEWSPRED
    # analogue of the N-Rockies ie_dm_mortality_combine! call in each variant's mortality!.
    rows === nothing || dbg_bc_rows!(s, rows, zeros(Float32, 15))
    @label morts45
    # Climate-FVS mortality (bc/morts.f:711 CALL CLMORTS — after the base mortality, before FIXMORT / booking),
    # THISYR = IY(ICYC)+FINT/2. Inert unless a CLIMATE keyword activated s.climate.
    rows === nothing || rptl(s, "IN MORTS: CALLING CLMORTS")
    (s.climate !== nothing && s.climate.active) &&
        apply_climate_mort!(s, killed, Float32(current_cycle_year(s)) + fint / 2f0, fint)
    rows === nothing || rptl(s, "IN MORTS: RETURNED CLMORTS")
    apply_fixmort!(s, killed, n, fint)                    # canada/bc/morts.f:844-1096
    ie_dm_mortality_combine!(killed, s, fint, n)          # MISMRT comes after MORTS (mistoe.f:522)
    book_snags && book_mortality_snags!(s, killed, n, fint)
    @inbounds for i in 1:n; t.tpa[i] = max(0f0, t.tpa[i] - killed[i]); end
    return s
end

# --- V2 (LV2ATV) mortality (morts.f:502-578,630-637) — BC Hamilton logistic RIP → shared BAMAX tail. ---
# POT(1..54) = 0.25..2.90 step 0.05 (morts.f:196). PMSC = per-species B5 (morts.f:123). GMULT/REIN are the
# NI-case (LLTDGOK=false) MORCON constants (morts.f:1016-1030), STAND-LEVEL: POTEN1=POT(IPDG(ITYPE,IFOR)),
# POTEN2=POT(IPDG2(ITYPE,IFOR)). For the ESSF/MS/PP default ITYPE=IFOR=4, IPDG(4,4)=12 & IPDG2(4,4)=41
# (VALIDATED via instrumented FVSbc MORCON dump: GMULT 1.125/1.111111, REIN 0.894426/0.980477). Full IPDG/IPDG2
# [ITYPE,IFOR] tables below (extracted from the morts.f DATA); ITYPE from BECSET (bc_v2_bec!).
# morts.f:196-200 DATA POT/.25,.30,…,2.90/ — the DECIMAL literals (each its own REAL rounding). An arithmetic
# 0.25f0+0.05f0·(i−1) accumulates Float32 error: .70 came out 0x3F333334 vs the literal 0x3F333333 ⇒ GMULT=.90/POTEN
# 1 ULP low (MEASURED FVSbc_up, V2 CAR-ESSFdc1/03 ITYPE 27 FD, cycle 3).
const BC_POT  = Float32[0.25f0, 0.30f0, 0.35f0, 0.40f0, 0.45f0, 0.50f0, 0.55f0, 0.60f0, 0.65f0, 0.70f0, 0.75f0, 0.80f0, 0.85f0, 0.90f0, 0.95f0, 1.00f0, 1.05f0, 1.10f0, 1.15f0, 1.20f0, 1.25f0, 1.30f0, 1.35f0, 1.40f0, 1.45f0, 1.50f0, 1.55f0, 1.60f0, 1.65f0, 1.70f0, 1.75f0, 1.80f0, 1.85f0, 1.90f0, 1.95f0, 2.00f0, 2.05f0, 2.10f0, 2.15f0, 2.20f0, 2.25f0, 2.30f0, 2.35f0, 2.40f0, 2.45f0, 2.50f0, 2.55f0, 2.60f0, 2.65f0, 2.70f0, 2.75f0, 2.80f0, 2.85f0, 2.90f0]
const BC_PMSC = Float32[0.0, -0.17603, 0.317888, 0.317888, 0.607725, 1.57976, -0.12057,
                        0.94019, 0.21180, 0.21180, 0.0, 0.0, 0.0, 0.317888, 0.0]
const BC_MORT_IPDG = Int[
    7 15 14 12 10 9 13 9 7 15 15 15 15 14 15;
    6 15 14 12 10 9 12 9 7 15 15 15 15 14 15;
    6 15 14 12 10 9 12 9 7 15 15 15 15 14 15;
    6 15 14 12 10 9 12 9 7 15 15 15 15 14 15;
    6 14 13 11 9 9 12 8 6 14 14 14 14 13 14;
    6 14 13 11 9 9 12 9 7 14 14 14 14 13 14;
    5 12 11 10 8 7 10 7 5 9 9 12 9 11 12;
    6 14 14 10 9 8 12 8 6 13 13 14 13 14 14;
    5 13 12 10 8 8 11 7 7 13 13 13 13 12 13;
    6 14 14 11 9 8 11 8 6 14 14 14 14 14 14;
    6 14 14 11 10 9 11 8 6 14 14 14 14 14 14;
    6 15 14 12 10 9 12 8 7 13 13 15 13 14 15;
    6 15 14 12 10 9 12 9 7 14 14 15 14 14 15;
    8 17 17 14 12 11 15 11 9 18 18 17 18 17 17;
    7 15 14 14 11 10 13 10 9 14 14 15 14 14 15;
    7 15 14 14 11 10 13 10 8 14 14 15 14 14 15;
    7 16 15 13 11 10 14 10 9 14 14 16 14 15 16;
    7 15 15 13 11 10 13 10 8 14 14 15 14 15 15;
    7 15 15 13 11 11 13 10 8 14 14 15 14 15 15;
    5 11 11 9 8 7 9 7 5 10 10 11 10 11 11;
    3 10 9 6 6 5 8 5 3 9 9 10 9 9 10;
    4 11 10 8 7 6 9 6 5 9 9 11 9 10 11;
    3 9 8 7 5 4 7 5 4 8 8 9 8 8 9;
    4 12 11 9 7 7 10 7 5 11 11 12 11 11 12;
    4 12 11 10 7 7 10 7 5 11 11 12 11 11 12;
    6 15 15 12 10 9 12 9 7 15 15 15 15 15 15;
    5 12 11 10 8 8 10 8 5 9 9 12 9 11 12;
    1 7 5 4 6 3 4 3 2 6 6 7 6 5 7;
    1 10 10 8 7 6 8 6 4 8 8 10 8 10 10;
    6 15 15 12 10 9 12 9 7 15 15 15 15 15 15
]   # [ITYPE, IFOR] (morts.f DATA, 30×MAXSP)
const BC_MORT_IPDG2 = Int[
    30 50 45 41 38 38 41 38 31 45 50 50 50 45 50;
    29 49 45 41 37 37 41 37 29 45 49 49 49 45 49;
    29 49 45 41 37 37 41 37 30 45 49 49 49 45 49;
    29 49 45 41 37 37 41 37 31 45 49 49 49 45 49;
    28 48 44 40 36 36 40 37 29 44 48 48 48 44 48;
    28 48 44 40 37 36 40 37 30 44 48 48 48 44 48;
    27 47 43 39 37 36 39 37 29 43 47 47 47 43 47;
    31 52 48 42 40 38 45 41 33 48 52 52 52 48 52;
    27 46 43 39 35 36 37 33 31 41 46 46 46 43 46;
    27 47 43 39 36 35 38 37 30 42 47 47 47 43 47;
    28 48 44 40 37 37 39 37 29 43 48 48 48 44 48;
    31 53 49 44 41 41 43 41 34 47 53 53 53 49 53;
    32 54 50 45 41 41 44 41 34 48 54 54 54 50 54;
    32 54 50 45 42 41 46 42 35 50 54 54 54 50 54;
    31 52 49 45 40 40 43 39 34 47 52 52 52 49 52;
    31 52 49 45 40 40 43 39 34 47 52 52 52 49 52;
    32 54 49 45 41 41 45 41 35 46 54 54 54 49 54;
    31 50 47 43 40 40 43 40 33 44 50 50 50 47 50;
    31 51 47 44 40 40 43 40 33 44 51 51 51 47 51;
    25 41 39 36 33 33 35 33 27 36 41 41 41 39 41;
    23 39 36 33 30 32 33 32 23 34 39 39 39 36 39;
    24 44 40 36 33 32 35 33 26 37 44 44 44 40 44;
    23 43 39 36 31 32 35 33 26 37 43 43 43 39 43;
    24 44 40 37 32 34 36 34 27 38 44 44 44 40 44;
    24 44 39 38 31 33 36 33 26 37 44 44 44 39 44;
    27 50 45 41 36 38 41 38 31 43 50 50 50 45 50;
    26 53 41 38 34 35 37 35 26 34 53 53 53 41 53;
    18 36 33 30 32 26 30 28 19 30 36 36 36 33 36;
    16 37 34 31 27 28 32 32 23 33 37 37 37 34 37;
    27 50 45 41 36 38 41 38 31 43 50 50 50 45 50
]   # [ITYPE, IFOR] (morts.f DATA, 30×MAXSP)
const BC_MORT_IFOR = 4         # grinit.f:201

"""BC V2 mortality — Hamilton RIP (morts.f:554-578) + shared BAMAX-approach tail. Imperial (BA ft²/acre, D in)."""
function bc_v2_mortality!(s::StandState; fint::Float32 = 10.0f0, book_snags::Bool = true)
    p, t = s.plot, s.trees
    n = t.n; n == 0 && return _clim_mort_empty!(s, fint)   # ITRN=0 ⇒ bc/morts.f:423 GOTO 100 ⇒ CLMORTS
    killed = @view s.scratch.mort_killed[1:n]; fill!(killed, 0f0)
    ba = p.basal_area
    sdimax0 = stand_sdimax(s)                             # SDICAL XMAX before CLMAXDEN (BAMAX is set from this)
    sdimax = clim_sdical_xmax(s, sdimax0, fint)   # SDICAL (+ CLMAXDEN)
    bamax = s.control.ba_max > 0f0 ? s.control.ba_max : sdimax0 * 0.5454154f0 * 0.85f0   # sdical.f:204 BAMAX = XMAX·0.5454154·PMSDIU is set BEFORE :216 CLMAXDEN adjusts XMAX ⇒ pre-climate XMAX
    bamax <= 0f0 && (bamax = 1f0)
    icyc = Int(s.control.cycle)
    oldfnt = fint                                   # OLDFNT=FINT at cyc1 (grincr.f:59); uniform-cycle prev=cur
    # MORCON (morts.f:1004-1031): POTEN = POT(IPDG(ITYPE,IFOR)) / POT(IPDG2(ITYPE,IFOR)); a species with an SEI refit
    # (LLTDGOK) scales POTEN by V2SEICOR (becset.f / dgf.f:2058). ITYPE = BECSET's (bc_v2_bec!).
    cb = bc_v2_bec!(s)
    poten1 = BC_POT[BC_MORT_IPDG[cb.bc_itype, BC_MORT_IFOR]]; poten2 = BC_POT[BC_MORT_IPDG2[cb.bc_itype, BC_MORT_IFOR]]
    # stand sums (imperial; morts.f:436-472): DQ10, AVED (BA-weighted mean DBH, in)
    rows = dbg_any(s) ? dbg_bc_head!(s, bamax, sdimax) : nothing
    tt = 0f0; sd2sq = 0f0; dsum = 0f0; wprob = 0f0
    @inbounds for i in 1:n
        pr = t.tpa[i]; d = t.dbh[i]; sp = Int(t.species[i])
        g = t.diam_growth[i] / bc_bratio(sp)
        sd2sq += pr * (d * d + (2f0 * d * g + g * g)); tt += pr; wprob += pr; dsum += d * pr   # morts.f:444-445 D*D+CIOBDS, CIOBDS=(2*D*G+G*G)
    end
    tt < 1f-6 && @goto morts45   # nothing to kill — still reaches CLMORTS
    dq10 = sqrt(sd2sq / tt)
    deltba = 0.005454154f0 * dq10 * dq10 * tt - ba
    ba10 = ba + (bamax - ba) / bamax * deltba
    tb = ba10 / (0.005454154f0 * dq10 * dq10)
    ttb = (tt - tb) / tt; ttb > 0.9999f0 && (ttb = 0.9999f0)
    rz = 1f0 - fpow(1f0 - ttb, 0.1f0)
    aved = dsum / wprob
    sqrtba = sqrt(ba)
    sc = s.control.sp_size_cap
    @inbounds for i in 1:n
        sp = Int(t.species[i]); pr = t.tpa[i]; pr <= 0f0 && continue
        d = t.dbh[i]; bark = bc_bratio(sp)
        wk1 = t.dg_prev[i]; dgcur = t.diam_growth[i]
        reldbh = d / aved                            # RELDBH uses ORIGINAL D (morts.f:556, before D≥0.5 floor)
        dd = d <= 0.5f0 ? 0.5f0 : d                  # morts.f:557
        # G (morts.f:558-568): annual inside-bark DG with small-tree floors + cycle-1/no-prev override
        dgt = wk1 / oldfnt
        (dd <= 1f0 && dgt < 0.05f0) && (dgt = 0.05f0)
        (1f0 < dd <= 5f0 && dgt < 0.05f0) && (dgt = 0.05f0 * (5f0 - dd) / 4f0)
        g = wk1 / (bark * oldfnt)
        (wk1 / oldfnt < dgt) && (g = dgt / bark)
        ((icyc == 0 || wk1 == 0f0) && dgcur > 0.5f0) && (g = dgcur / (bark * 10f0))
        ip = dd <= 5f0 ? 2 : 1
        sei = cb.bc_lltdgok[sp]; vc = cb.bc_v2seicor[sp]
        gmult = ip == 1 ? (sei ? 0.90f0 / (poten1 * vc) : 0.90f0 / poten1) :
                          (sei ? 2.50f0 / (poten2 * vc) : 2.50f0 / poten2)
        g *= gmult
        rip = 2.76253f0 + 0.222310f0 * sqrt(dd) - 0.0460508f0 * sqrtba + 11.2007f0 * g -
              0.554421f0 / dd + BC_PMSC[sp] + 0.246301f0 * reldbh + 6.07129f0 * g / dd
        rip = clamp(rip, -70f0, 70f0)
        rip = 1f0 / (1f0 + fexp(rip))
        rein = ip == 1 ? (1f0 - fpow((sei ? poten1 * vc : poten1) / 20f0 + 1f0, -1.605f0)) / 0.06821f0 :
                         (1f0 - fpow((sei ? poten2 * vc : poten2) + 1f0, -1.605f0)) / 0.86610f0
        rip *= rein
        # shared BAMAX-approach RIPP (morts.f:632-637) + WKI + size-cap + climate-death
        ripp = ba * rz
        ba <= bamax && (ripp += (bamax - ba) * rip)
        ripp /= bamax
        ripp < rip && (ripp = rip); ripp > 1f0 && (ripp = 1f0)
        # morts.f:642-655 X (MORTMULT window on the V2-floored D, morts.f:557) + ESFLTR best-tree immunity
        x = active_mort_mult(s.control, sp, current_cycle_year(s), dd)
        x = besttree_mort_x!(t, i, x, current_cycle_year(s), fint)
        wki = pr * (1f0 - fpow(1f0 - ripp, fint)) * x          # morts.f:660
        gsc = (dgcur / bark) * (fint / 10f0)
        if (dd + gsc) >= sc[sp, 1] && trunc(Int, sc[sp, 3]) != 1   # morts.f:664 (D+G), D floored at 0.5 in V2
            wki = max(wki, pr * sc[sp, 2] * fint / 10f0)
        end
        wki > pr && (wki = pr)
        sdimax < 5f0 && (wki = pr)
        killed[i] = wki
        rows === nothing || dbg_bc_tree!(s, rows, i, sp, dd, gsc, reldbh, ba, pr, wki, (dd + gsc) >= sc[sp, 1] && trunc(Int, sc[sp, 3]) != 1, fint)
    end
    # NEWSPRED C6 payoff: MAX-combine the DM-induced mortality (mismrt.f) from each tree's DMR into
    # `killed` (WK2=max(WK2,PROB·rate)) — the extra kill that closes the YSM under-mortalization. Gated
    # on _dm_effects_variant (BC included) + self-inert when no tree carries DMR. BC's spatial NEWSPRED
    # analogue of the N-Rockies ie_dm_mortality_combine! call in each variant's mortality!.
    rows === nothing || dbg_bc_rows!(s, rows, BC_PMSC)
    @label morts45
    # Climate-FVS mortality (bc/morts.f:711 CALL CLMORTS — after the base mortality, before FIXMORT / booking),
    # THISYR = IY(ICYC)+FINT/2. Inert unless a CLIMATE keyword activated s.climate.
    rows === nothing || rptl(s, "IN MORTS: CALLING CLMORTS")
    (s.climate !== nothing && s.climate.active) &&
        apply_climate_mort!(s, killed, Float32(current_cycle_year(s)) + fint / 2f0, fint)
    rows === nothing || rptl(s, "IN MORTS: RETURNED CLMORTS")
    apply_fixmort!(s, killed, n, fint)                    # canada/bc/morts.f:844-1096
    ie_dm_mortality_combine!(killed, s, fint, n)          # MISMRT comes after MORTS (mistoe.f:522)
    book_snags && book_mortality_snags!(s, killed, n, fint)
    @inbounds for i in 1:n; t.tpa[i] = max(0f0, t.tpa[i] - killed[i]); end
    return s
end
