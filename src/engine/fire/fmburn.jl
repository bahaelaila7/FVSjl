# =============================================================================
# fire/fmburn.jl — fire event driver (FFE chunk F5b-driver)
#
# Ported from: bin/FVSsn_buildDir/fmburn.f (the SIMFIRE → behavior → effects path) +
# fmeff.f (the per-tree kill application).
#
# `fmburn!` runs one simulated fire: it builds the stand's fuel context (FMCBA), the
# dynamic fuel model (FMCFMD3), and the fire weather (FMMOIS + wind reduction), drives
# the Rothermel surface-fire model (FMFINT) to a Byram intensity and flame length,
# converts that to a scorch height (Van Wagner), and then kills trees (FMEFF): a per-
# tree draw decides whether the record falls in the burned fraction (PSBURN), and the
# burned records lose `PMORT` of their TPA. This composes the already-ported fire
# functions into the actual `.sum`-affecting kill.
# =============================================================================

"Result of a fire: TPA killed per acre and the computed surface fire behavior."
struct FireResult
    killed::Float32      # trees/acre killed
    flame::Float32       # flame length (ft)
    byram::Float32       # Byram fireline intensity (BTU/ft/min)
    scorch::Float32      # scorch height (ft)
    carbon_released::Float32  # carbon released by fuel consumption (tons C/ac)
end

"""
    fmburn!(s; atemp, wind, fmois, psburn, mortcode, burnseas, flmult, crburn) -> FireResult

Run one simulated fire on stand `s` and apply the fire-caused mortality to tree TPA
(FMBURN/FMEFF). `atemp` air temperature (°F), `wind` 20-ft wind (mi/h), `fmois` the
dryness model (1–4), `psburn` percent of the stand burned, `mortcode` 1=FFE mortality
(0=off), `burnseas` burn season (1–4), `flmult` flame-length multiplier (FLAMEADJ),
`crburn` crown-fire fraction. A per-tree draw on the main RNG decides whether each
record is in the burned portion; burned records lose `PMORT·TPA` (plus the crown-fire
share). No-op unless FFE is active.
"""
# MOISTURE keyword (fmin.f opt 5, act 2505): fmburn.f:367-385 OPFINDs the activities of THIS cycle (a fire in the cycle a MOISTURE is
# scheduled for burns on those explicit fuel moistures, FMOIS=0, instead of the FMMOIS dryness-model table), the last in date order
# wins, each is OPDONE. Returns the 7-tuple of % or nothing.
function _active_moisture_override(s::StandState, year::Int; consume::Bool = true)
    fs = s.fire
    fs === nothing && return nothing
    hit = nothing
    for a in ffe_find(s, 2505)
        p = a.params; hit = ntuple(i -> p[i], 7); consume && ffe_done!(s, a)
    end
    return hit
end

# FUELTRET (fmusrfm.f): DPMOD, the fuel-bed DEPTH multiplier of the treatment, set by `_fmusrfm_update!` for the cycle it is
# scheduled in and reset once more than 5 years (IYR−IFTYR, cycle-start years) have passed — so it is in force for the fires of
# that cycle only. 1.0 when none.
_fueltret_dpmod(s::StandState, year::Int)::Float32 = (s.fire === nothing ? 1f0 : s.fire.user.dpmod)

# Build the 2×5 fuel-moisture matrix (dead 1hr/10hr/100hr/1000hr/duff in row 1; live woody/herb in row 2)
# from the 7 MOISTURE % values, converting % → fraction (fmburn.f:373-380 MOIS(i,j)=MPRMS·.01).
function _moisture_matrix(pr::NTuple{7,Float32})::Matrix{Float32}
    m = zeros(Float32, 2, 5)
    m[1, 1] = pr[1] * 0.01f0; m[1, 2] = pr[2] * 0.01f0; m[1, 3] = pr[3] * 0.01f0
    m[1, 4] = pr[4] * 0.01f0; m[1, 5] = pr[5] * 0.01f0
    m[2, 1] = pr[6] * 0.01f0; m[2, 2] = pr[7] * 0.01f0
    return m
end

# FVS_Mortality DBH class lower bounds (LOWDBH, fmvinit.f:53-59): 7 NON-cumulative bins
# [0,5) [5,10) [10,20) [20,30) [30,40) [40,50) [50,∞). A tree falls in the class whose lower bound it meets.
# MORTCLAS (fmin.f:1455) replaces the bounds: `lowdbh` = fs.user.lowdbh (default these seven). fmfout.f:317-322: the class is the one
# before the first lower bound the DBH is below; a DBH below LOWDBH(1) is in no class (0).
const _FM_LOWDBH = (0f0, 5f0, 10f0, 20f0, 30f0, 40f0, 50f0)
@inline function _fm_mort_class(lowdbh::AbstractVector{Float32}, d::Float32)::Int
    @inbounds for c in 1:7
        d < lowdbh[c] && return c - 1
    end
    return 7
end

"""
    fire_burn_moisture(s, fmois) -> Matrix{Float32}

MOIS at a SIMFIRE burn without a MOISTURE override. fmburn.f:285/386 `FMOIS=INT(CPRMS(2)); CALL FMMOIS(FMOIS,MOIS)`,
and fmmois.f loads only codes 1..4 — any other code (stored as the sentinel 0) leaves MOIS as last set. The
previous cycle's last FMPOFL pass is the MODERATE one (FMOIS=3), so a later-cycle fire burns at model 3 (fire_fuel9,
code 9 in 2005). A FIRST-cycle fire runs before any FMPOFL (fmmain: FMBURN precedes FMPOFL), so MOIS is the
never-set zero array — MEASURED FVSie_up FIA 11855985010690 SIMFIRE moisture 0 in cycle 1: FMMOIS debug
"MOIS= 0.000 …" at the burn; FMCONS PRDUF=83.7 ⇒ EXPOSR=BurnPrep 66.27% (jl at model 3: 18.39%) ⇒ the post-fire
AUTOES tally's IPPREP mix and every established height differed.
"""
function fire_burn_moisture(s::StandState, fmois::Integer)::Matrix{Float32}
    1 <= fmois <= 4 && return fuel_moisture(fmois, s.variant)
    return s.control.cycle == 0 ? zeros(Float32, 2, 5) : fuel_moisture(3, s.variant)
end

function fmburn!(s::StandState; atemp::Float32 = 70f0, wind::Float32 = 20f0, fmois::Integer = 1,
                 psburn::Float32 = 100f0, mortcode::Integer = 1, burnseas::Integer = 1,
                 flmult::Float32 = 1f0, crburn::Float32 = 0f0, year::Integer = 0,
                 cyclen::Real = 5f0, flame_user::Float32 = -1f0, sch_user::Float32 = -1f0,
                 flameadj::Bool = false, fmcba::Bool = true)::FireResult
    fs = s.fire
    (fs === nothing || !fs.active) && return FireResult(0f0, 0f0, 0f0, 0f0, 0f0)
    loaded = fs.fuels_init
    fmcba && fmcba!(s)                                   # fuel pools, cover, percent cover (unless FMMAIN's FMCBA already ran at the seam)
    # A fire in the first FFE cycle: this is FMMAIN's first FMCBA (fmmain.f:80), whose one-time dead-fuel load splits STFUEL
    # by the species BA of FMMAIN's list (post-TRIPLE, REGENT's small-tree DBH — not the cycle-start list), and FMTRET's
    # SMALL/LARGE (fmtret.f:372-389, fmmain.f:84) that FMCFMD reads are taken after it. MEASURED FVSie_up 4769882010690
    # SIMFIRE 2004: CWD(1,1,2,2) 3F656669 live vs 3F656546 from a cycle-start load ⇒ SMALL/LARGE 1 ULP ⇒ FWT(2) ⇒ CRBURN.
    loaded || (fs.fire_smlg = _small_large_fuel(fs))
    t = s.trees; coef = s.coef
    # MOISTURE keyword (fmburn.f:367): a fire in the cycle a MOISTURE activity is scheduled for uses the
    # user's explicit fuel moistures (FMOIS=0 path) instead of the FMMOIS dryness-model table.
    movr = _active_moisture_override(s, Int(year))
    mois = movr === nothing ? fire_burn_moisture(s, fmois) : _moisture_matrix(movr)
    fwind = wind * fire_wind_reduction(fs.percov)        # 20-ft wind → midflame
    tr = dbg_any(s) && _tr_on(s)
    tr && _tr_fmmois(s)
    # SN surface fire (FMCFMD + FMDYN + FMFINT): select the weighted standard fuel models
    # for the stand and integrate Rothermel over them, summing the weighted flame & Byram.
    # Its trace is FMBURN's own FMCFMD only where FMBURN calls it again (:397-403); FMCFMD3's is written ahead of the fire.
    models = tr_mute(s, tr && !(fs.user.iflogic == 0 && (_pofl_reselect(s.variant) || s.variant isa Ontario))) do
        select_fuel_models(s, mois; fire_basis = true,        # burn on start-of-cycle + 1-annual-step down wood
                           year = year, shrub_phase = 1)       # FMBURN's FMCFMD3 (fmburn.f:246) ⇒ FMSHRUB call 1
    end
    tr && dbg(s, "FMBURN") && trf(s, "(' FMBURN, SWIND=',F7.3,' FWIND=',F7.3,' WMULT=',F7.3,' PERCOV=',F7.3)", wind, fwind, fire_wind_reduction(fs.percov), fs.percov)
    byram = 0f0
    # FMFINT loops over the selected fuel models and sets FLAG(1) = 1 for a model whose dead fuel is too moist to spread flame
    # (MDCSA(1) <= 0, here byram = 0), but it clears FLAG(1) at the head of every model (fmfint.f:185): the LAST model with a
    # weight decides. FLAG(1) = 1 skips FMEFF and FMCONS (fmburn.f:493); flame and scorch are still reported.
    # MEASURED FVSbc_up, 1-hr moisture 16 %, models 11 (91 %) and 8 (9 %): 11 is over its 15 % extinction, 8 burns: a fire.
    fire_carries = true
    dpmod = _fueltret_dpmod(s, Int(year))                # FUELTRET fuel-bed depth multiplier (1.0 if none)
    tr && !(sch_user > -1f0 && flame_user > -1f0 && crburn > -1f0) && _tr_fmfint(s, models, mois, fwind, dpmod, 1, 1; year = Int(year))
    for (fm, w) in models
        w <= 0f0 && continue                             # fmfint.f:130
        load, sav, depth, mext = fmgfmv(s, fm, mois; year = Int(year))
        # fmgfmv.f:130 ERRGRO(.FALSE.,4) ⇒ FMFINT returns, fmburn.f's IRTNCD test RETURNs: no fire effects, no burn report
        s.control.fatal && return FireResult(0f0, 0f0, 0f0, 0f0, 0f0)
        depth *= dpmod
        r = rothermel_surface_fire(load, sav, depth, mext, mois; wind = fwind, slope_tan = s.plot.slope, lhv = _fm_lhv(s, fm))
        fire_carries = r.byram > 0f0
        byram += r.byram * w
    end
    # FMBURN flame / crown logic (fire/vbase/fmburn.f:327-562). FLAMEADJ (fmburn.f:337-351): FLMULT, user FLAME (USRFL =
    # FLAME>0), CRBURN (·.01, −1 = not set), SCH (−1 = not set); with no FLAMEADJ FLAME=−1, FLMULT=1, CRBURN=−1, SCH=−1.
    usrfl = flame_user > 0f0
    s.control.cfim.avh = s.plot.avg_height; s.control.cfim.atemp = atemp   # the FMPOFL of this year reads them too
    fir_type = ""                            # the crown fire type FMCANC sets (USECFIM)
    fire_type = "SURFACE"                    # FVS_BurnReport Fire_Type (fmcfir.f CFTMP); crown-fire branch overwrites
    # Effective crown-fraction-burned fed to the FMEFF crowning-kill term (fmeff.f:547-551, CURKIL = PMORT·FMPROB
    # + CRBURN·(FMPROB−PMORT·FMPROB)). FVS passes FMEFF the RESOLVED common CRBURN — the FMCFIR crown fraction
    # (`crb`, below), OR the FLAMEADJ user override. The kill loop must use THAT, not the raw `crburn` FLAMEADJ
    # parameter (whose default sentinel is −1/0). Without this a passive/active crown fire applied ZERO extra kill:
    # the low-PMORT large overstory survived the scorch logistic but should also lose CRBURN·(1−PMORT) to crowning.
    crfrac = crburn > 0f0 ? crburn : 0f0
    # BURNYR = IYR (fmburn.f:414 all-user branch; :478 a carrying fire, on the SCH of :471 — BEFORE the crown-fire
    # recompute of :579): whether THIS fire dates FMKILL's sprout age (fmkill.f:60-64, below).
    burn_sets_byr = false
    if sch_user > -1f0 && flame_user > -1f0 && crburn > -1f0
        # fmburn.f:412-425: SCH, FLAME and CRBURN all user-set ⇒ straight to the fire effects (GOTO 490) — no FMFINT,
        # no FLAG(1) test (FMEFF/FMCONS run), CFTMP='USER_DEF'.
        flame = flame_user; sch = sch_user; fire_carries = true
        burn_sets_byr = sch > fs.params.pb_scor
        burn_sets_byr && (fs.burnyr = Int32(year))
    else
        # fmburn.f:487-492: the SN/CS builds skip the crown-fire calculation — CRBURN=0, FIRTYPE surface — for any fire that is not
        # fully user-defined (their FLAMEADJ crown % only counts in the all-user branch above). A fire that does not carry
        # (FLAG(1)) leaves before that and reports the CRBURN it came with, -1 by default.
        crburn0 = crburn
        fire_carries && (s.variant isa Union{CentralStates,Southern}) && (crburn = 0f0; crfrac = 0f0)
        # fmburn.f:427-464: FMFINT flame (FLAME≤0) × FLMULT, or the user FLAME (FMFINT still runs for BYRAM/HPA, OLDFL=0);
        # a changed flame back-computes BYRAM = 60·(FLAME/.45)**(1/.46). FVS recomputes flame from the WEIGHTED Byram
        # (fmfint.f:541, NLC 2003) — NOT the Σ of per-model flames.
        # USECFIM (canada/fire/bc/fmburn.f:442-448, :464-470): FMCONS for the potential consumption, then CFIM's intensity,
        # flame and ignition in place of FMFINT's. That FMCONS also leaves its EXPOSR, which a fire that does not carry reports.
        cs = s.control.cfim; ci = nothing; cfc = nothing
        if cs.on
            _, prduf = fmcons_prburn(fs, mois; activity = Int(year) - Int(fs.harvyr) <= 5, cfim = cs)
            fs.exposr_last = (prduf < 10f0 ? 0f0 : (-8.98f0 + 0.899f0 * prduf)) * psburn / 100f0
            cfc = canopy_bulk_density(s)
            tr && _tr_cfim_cons(s, mois, Int(year) - Int(fs.harvyr) <= 5, psburn)
            ci = fmcfim!(s, models, mois, wind, cfc.actcbh, cs.avh, atemp)
            byram = ci.byram
        end
        if !usrfl
            flame = ci !== nothing ? ci.flame :
                    byram > 0f0 ? 0.45f0 * fpow(byram / 60f0, 0.46f0) : 0f0     # ^0.46 via C library (doctrine #8)
            oldfl = flame
            flmult != 1f0 && (flame = oldfl * flmult)
        else
            flame = flame_user; oldfl = 0f0
        end
        flame != oldfl && (byram = 60f0 * fpow(flame / 0.45f0, 1f0 / 0.46f0))
        sch = byram > 0f0 ? scorch_height(byram, atemp, fwind) : 0f0
        burn_sets_byr = fire_carries && sch > fs.params.pb_scor
        burn_sets_byr && (fs.burnyr = Int32(year))
        tr && fire_carries && dbg(s, "FMBURN") &&
            trf(s, "(' FMBURN MAY CALL FMCFIR,IFTYPE=',I2,' CRBURN=',F5.1)", flameadj ? 1 : 0, s.variant isa Union{CentralStates,Southern} ? crburn0 : crburn)
        # Crown fire (fmburn.f:473-562), only for a carrying fire (FLAG(1)=1 ⇒ GOTO 500 first). SN/CS: surface, CRBURN=0.
        # Otherwise FMCFIR runs unless the user set both FLAME and CRBURN (fmburn.f:500); a user CRBURN≥0 (UCRBURN)
        # replaces FMCFIR's crown fraction (fmburn.f:507,514), RFINAL/HPA are FMCFIR's/FMFINT's. CRBURN>0 then raises
        # the flame (FINTEN=(HPA+TCLOAD·7744.8·CRBURN)·RFINAL/60, unless USRFL) × FLMULT, and a user flame or FLMULT≠1
        # bisects FINTEN back from the flame (fmburn.f:547-583); SCH follows FINTEN.
        # fmburn.f:495-510 gates FMCFIR on VARACD alone: every variant but SN/CS runs it. LS/ON were missing from the old
        # explicit variant list ⇒ CRBURN 0 ⇒ no crowning kill (MEASURED FVSls_up 445333529489998 SIMFIRE 2025: CRBURN 0.1517,
        # OH CURKIL 954.57 = PMORT·FMPROB 919.54 + CRBURN·(FMPROB−919.54); jl 919.54 ⇒ 2035 TPA 556 vs 654).
        if fire_carries && (byram > 0f0 || ci !== nothing) && !(s.variant isa Union{CentralStates,Southern})
            cf2 = ci === nothing ? canopy_bulk_density(s) : cfc
            # No canopy (CBD ≤ 0: no species counted in the canopy) ⇒ FMCFIR returns at once with CRBURN 0 and RFINAL as it
            # was (FFE COMMON); a user CRBURN then still takes the FINTEN branch below, on that RFINAL — a flame of 0 when no
            # fire of the run has set it yet.
            crb = crburn; rfinal = 0f0; hpa = 0f0
            if crburn == -1f0 || !usrfl
                # FMBURN → FMCFIR(IYR,1,WMULT,INT(SWIND),…) (fmburn.f:510) on the S*(1) intermediates + HPA of the burn's
                # own FMFINT (midflame FWIND=SWIND·WMULT) — the same FMCFIR the FMPOFL path runs (`_pofl_fmcfir`).
                fb = _pofl_fmfint(s, models, mois, fwind, dpmod)
                cr = _pofl_fmcfir(s, models, mois, fb, unsafe_trunc(Int, wind), fire_wind_reduction(fs.percov),
                                  cf2.cbd, cf2.actcbh, dpmod)
                crb, hpa, fire_type = cr.crburn, fb.hpa, cr.cftype
                # RFINAL is FFE COMMON: this FMCFIR (past its CBD>0 return) overwrites it, and the next FMPOFL scenario
                # whose own FMCFIR returns early (CBD 0) reports it as POTSRATE(3|4) (MEASURED FVSbc_up Fir.20 after the
                # 2030 SIMFIRE: 24.85 m/min — the burn's RFINAL — where jl kept the 2020 moderate scenario's 0.10).
                cf2.cbd > 0f0 && (s.control.ev_x.rfinal = cr.rfinal)
                if ci !== nothing                                       # FMCANC (canada fmburn.f:533) replaces the crown fire;
                    cr = fmcanc(cf2.cbd, ci.canburn, ci.ros, fwind, mois[1, 1])   # a surface fire keeps FMCFIR's FIRTYPE
                    tr && _tr_fmcanc(s, 1, cf2.cbd, cr)
                    crb, fire_type = cr.crburn, cr.cftype
                    fire_type == "SURFACE" || (fir_type = fire_type)
                    s.control.ev_x.rfinal = cr.rfinal                   # set in every branch of FMCANC, CBD ≤ 0 included
                end
                rfinal = s.control.ev_x.rfinal
                crburn >= 0f0 && (crb = crburn)                         # IF (UCRBURN .GE. 0) CRBURN = UCRBURN
            end
            if crb > 0f0
                crfrac = crb                                            # FMEFF crowning-kill fraction (fmeff.f CRBURN)
                finten = 0f0
                if !usrfl
                    finten = ((hpa + cf2.tcload * 7744.8f0 * crb) * rfinal) / 60f0
                    flb = 0.45f0 * fpow(finten, 0.46f0); flt = 0.2f0 * fpow(finten, 0.667f0)
                    flame = flb + crb * (flt - flb)
                    flmult != 1f0 && (flame = flame * flmult)
                end
                (usrfl || flmult != 1f0) && (finten = _fmburn_finten_bisect(flame, crb))
                sch = _scorch_finten(finten, atemp, fwind)
            end
        end
    end

    # sn/fmburn.f:470,589: a carrying fire with SCH > PBSCOR sets BURNYR=IYR and SN re-runs FMCBA, so the live
    # herb/shrub FMCONS burns is the post-burn (rough age 1) FULIV2 load, not the pre-fire one.
    if s.variant isa Southern && fs.burnyr == Int32(year)
        tr && fire_carries && _tr_fmcba_head(s) && trl(s, "PERCOV = ", fs.percov)
        ovr = ffe_live_fuel_override(s)
        ovr === nothing || (fs.flive = ovr)
        # The re-run FMCBA(IYR,0) also re-enters sn/fmcba.f:254's `IF (IYR .EQ. IY(1))` dead-fuel load, so a fire in the
        # first simulation year books the initial load a SECOND time — before FMEFF/FMCONS (fmburn.f:599/604) burn it.
        # STFUEL is the FUINI(·,FTDEADFU) default (sn/fmcba.f:283-286) overlaid by whatever FUELFOTO/FUELINIT/FUELSOFT activity
        # (keyword or DB) the first call left NOT done: it applied and OPDONE'd only the LAST card of each kind (and never a
        # photo with FOTOVAL(1) < 0), and OPMERG skips done activities (opmerg.f:17), so this pass picks up the earlier card.
        # MEASURED FVSsn_up 157577477010854 SIMFIRE 1972: every post-fire 1972 dead pool exactly 2× the single-load burn;
        # FUELFOTO 1 5 + FUELFOTO 3 20: pass 1 applies (3,20), the re-entry (1,5) (instrumented sn/fmcba.f:293).
        if Int(year) == Int(s.control.cycle_year[1])
            any(>(0f0), fs.fmtba) || mr_fmcba_warn!(s)        # sn/fmcba.f:238: the warning again
            sth, sts = fmcba_stfuel(s, ffe_dead_fuel_loading(coef, Int(s.plot.forest_type)); rank = 99)
            tba = fs.fmtba; totba = 0f0
            @inbounds for v in tba; totba += v; end
            @inbounds for isz in 1:11; _fmcba_dead_add!(s, isz, sth[isz], sts[isz], tba, totba, fs.covtyp); end
        end
    end
    fire_carries && fm_soilheat!(s, Int(year), mois, Int(burnseas), crfrac)   # fmburn.f:595 CALL FMSOILHEAT
    # pre-fire total live TPA by FVS_Mortality DBH class (LOWDBH bins, 7 non-cumulative classes), both the
    # stand aggregate (the ALL row) and PER-SPECIES (FVS_Mortality emits one row per species + an ALL row).
    totcls = zeros(Float32, 7); clskil = zeros(Float32, 7)
    ck_fire = zeros(Float32, s.trees.n)
    sp_tot = Dict{Int,Vector{Float32}}(); sp_kil = Dict{Int,Vector{Float32}}()
    sp_bak = Dict{Int,Float32}(); sp_vol = Dict{Int,Float32}()
    @inbounds for i in 1:t.n
        t.tpa[i] > 0f0 || continue
        c = _fm_mort_class(fs.user.lowdbh, t.dbh[i]); c >= 1 || continue
        totcls[c] += t.tpa[i]
        get!(() -> zeros(Float32, 7), sp_tot, Int(t.species[i]))[c] += t.tpa[i]
    end
    killed = 0f0; killed_ba = 0f0; killed_vol = 0f0
    v2t = coef_col(coef, :v2t)
    is_sprout = coef_col(coef, :is_sprouting)            # ESTUMP sprout-species filter (fmkill.f:80 → estump.f)
    # BCROWN (fmeff.f:118-130): crown material burned, tons/ac → BURNCR (FVS_Consumption Consumption_Crowns + smoke).
    # A crown fire first burns CRBURN·PSBURN/100 of the crown debris still waiting to fall (CWD2B) — before this
    # fire's kills are pooled, so only earlier material burns. Only when FMEFF runs (the fire carries).
    bcrown = 0f0
    if fire_carries && crfrac > 0f0
        @inbounds for isz in axes(fs.cwd2b, 2), idc in axes(fs.cwd2b, 1), itm in axes(fs.cwd2b, 3)   # DO ISZ/IDC/ITM
            bcr = crfrac * fs.cwd2b[idc, isz, itm] * psburn / 100f0
            fs.cwd2b[idc, isz, itm] -= bcr
            bcrown += bcr * _FM_P2T
            bcr = crfrac * fs.cwd2b2[idc, isz, itm] * psburn / 100f0   # fmeff.f:127-130 the CWD2B2 pool too
            fs.cwd2b2[idc, isz, itm] -= bcr
            bcrown += bcr * _FM_P2T
        end
    end
    # FMEFF with MKODE=0 (SIMFIRE mortality code 0): PMORT stays 0 and the crown-fire part is skipped, but the scorch of the crowns, the
    # CROWNW/OLDCRW reduction, FMICR shortening and the dead-crown FMSCRO of the scorched part still run (fmeff.f:176,353,445-452,485-492).
    mk = mortcode != 0
    de = tr && fire_carries && dbg(s, "FMEFF")
    if de
        mods1 = isempty(models) ? 0 : Int(models[1][1])
        trf(s, "(' ENTERING FMEFF CYCLE = ',I2,' IYR=',I5,' FM=',I3,' FLAME=',F14.4,' CRBURN=',F10.4,' ICALL=',I2)", dbg_icyc(s), Int(year), mods1, flame, crfrac, 0)
        crfrac > 0f0 && _tr_fmeff_cwd(s)
    end
    if fire_carries                                       # FLAG(1) gate: skip FMEFF if the fire doesn't carry
        # FMEFF brackets its per-tree RANN draws with RANNGET(SAVESO) (fmeff.f:143) … RANNPUT(SAVESO)
        # (fmeff.f:569): the fire's draws are ROLLED BACK, so the fire consumes ZERO NET main-stream RNG.
        # jl must restore too — else the ~ITRN fire draws ADVANCE the stream and desync the POST-fire DGSCOR
        # serial-correlation deviates, making the survivors grow wrong (the kill stays bit-exact — same draws
        # — but the next cycle's growth drifts, ~4.4% Bdft by the 3rd post-fire cycle). D15.
        _fire_rng_save = rannget(s.rng)                   # RANNGET(SAVESO)
        # FMKILL(1) sprout age (fmkill.f:60-64): ISHAG = IY(ICYC+1)−BURNYR when that is ≤ IFINT, else IY(ICYC+1)−PBURNYR.
        # BURNYR/PBURNYR are cycle-start years (FMMAIN IYR=IFMYR1, fmmain.f:96), so the first branch holds exactly when this
        # fire set BURNYR. A fire whose SCH ≤ PBSCOR (SNAGPBN field 5; or T > 140 °F ⇒ SCH < 0) falls through to PBURNYR — −1
        # with no PILEBURN ⇒ ISHAG = IY(ICYC+1)+1. MEASURED FVSie_up 3356357010690 SIMFIRE 2 at 141 °F (SCH −32069 ft): the
        # fire-killed MM sprouts are 1184-1482 ft tall in 2022 (jl's old fixed ISHAG = IFINT gave 6-7 ft); SNAGPBN PBSCOR 1000
        # at the default 70 °F, same fallback (.sum 2022 differs from the run with a same-cycle PILEBURN).
        _ifint = round(Int, cyclen)
        _ishag = Int32(burn_sets_byr ? _ifint : Int(year) + _ifint - Int(fs.pburnyr))
        _fire_pend = Tuple{Int,Float32,Float32,Float32,Float32,Float32,Float32}[]; _fire_idx = Int[]
        # FMICR = ICR for every record at the fire (fmmain.f:111); FMEFF shortens it below for scorched
        # survivors and FMKILL hands it back to FVS as ICR=-FMICR (see mortality_and_fire!).
        resize!(fs.fmicr, t.n)
        @inbounds for i in 1:t.n; fs.fmicr[i] = t.crown_pct[i]; end
        # FIRKIL was zeroed at FMMAIN entry (fmmain.f:112); a PILEBURN kill this FMMAIN (ffe_pile_kill!) already holds its share
        length(fs.firkil) == t.n || (resize!(fs.firkil, t.n); fill!(fs.firkil, 0f0))
        resize!(fs.prob_prefire, t.n); copyto!(fs.prob_prefire, 1, t.tpa, 1, t.n)   # PROB until FMKILL (see FireState)
        @inbounds for i in 1:t.n
            # FMEFF draws RANN for EVERY record (DO 100 I=1,ITRN, fmeff.f:144/152), UNCONDITIONALLY
            # before any FMPROB/tpa guard. Draw first so the stream count matches live FVS exactly;
            # the FMPROB>0 guard (fmeff.f:176) applies only after the draw.
            xran = rann!(s.rng)
            de && _tr_fmeff_tree(s, i, Int(year), xran, psburn)
            (xran * 100f0 > psburn) && (de && _tr_fmssee(s, i, Int(t.species[i]), t.dbh[i], t.height[i], 0f0, 1); continue)  # unburned portion (fmeff.f:159 GOTO 90)
            t.tpa[i] > 0f0 || (de && _tr_fmssee(s, i, Int(t.species[i]), t.dbh[i], t.height[i], 0f0, 1); continue)           # FMPROB>0 guard (fmeff.f:176), post-draw
            bcrown = _fm_bcrown(bcrown, s, i, crfrac, sch, cyclen, mk)     # crown burned (BCROWN), on pre-kill FMPROB/FMICR
            # FMEFF new fire-model crown length (fmeff.f:170, :401-419, :513): for the non-crown-fire part
            # (CRBURN<1) of a record whose crown base sits below the scorch height, the scorched length CRBNL
            # is lost: FMICR = IFIX(100·(CRL−CRBNL)/HT). CRL = HT·(FMICR/100) in FVS's own association.
            if crfrac < 1f0 && t.height[i] != 0f0
                crl_f = t.height[i] * (Float32(fs.fmicr[i]) / 100f0)
                crbot = t.height[i] - crl_f
                if sch > crbot
                    crbnl = min(sch - crbot, crl_f)
                    fs.fmicr[i] = unsafe_trunc(Int32, 100f0 * (crl_f - crbnl) / t.height[i])
                end
            end
            csv = crown_volume_scorched(sch, t.height[i], Int(t.crown_pct[i]))
            sp = Int(t.species[i]); d = t.dbh[i]
            pmort = mk ? _fmeff_pmort(s, i, flame, csv, burnseas, Int(year)) : 0f0
            curkil = pmort * t.tpa[i]
            (mk && crfrac > 0f0) && (curkil += crfrac * (t.tpa[i] - curkil))  # crown-fire share (fmeff.f:543 MKODE≠0 .AND. LPSBURN)
            fmprob0 = t.tpa[i]                                        # FMPROB(I) before the kill (fmeff.f:487)
            ck_fire[i] = curkil; fs.firkil[i] += curkil            # FIRKIL(I) = FIRKIL(I) + CURKIL(I) (fmeff.f:546)
            t.tpa[i] -= curkil
            t.tpa[i] < 0f0 && (t.tpa[i] = 0f0)
            # Fire-killed sprouting trees feed the ESUCKR stump-sprout pool exactly as cutting does: FVS
            # fmkill.f:80 (ICALL=1, in GRADD after the fire) calls ESTUMP(ISP,DBH,FIRKIL,ITRE,ISHAG) for every
            # record with FIRKIL>0.00001 — the SAME pool cuts.f:1713 fills. ISHAG = IY(ICYC+1)−BURNYR (yrs
            # fire→cycle-end = sprout age); live stamp: SIMFIRE is booked at BURNYR=cycle-start ⇒ ISHAG = cyclen
            # (=fint). Gated by LSPRUT (NOAUTOES/NOSPROUT turn it off) + the per-species is_sprouting flag, so
            # NOAUTOES keeps the fire kill but suppresses the post-fire sprouts (the 456→177 TPA difference).
            # esuckr! (simulate.jl, after the fire) then sprouts them. cut_log was freshly cleared by cuts! this
            # cycle and cuts! runs BEFORE the fire, so these records append cleanly alongside any harvest cuts.
            s.control.lsprut || curkil <= 0.00001f0 || itrnrm_add!(s, sp)
            if s.control.lsprut && is_sprout[sp] == 1f0 && curkil > 0.00001f0     # fmkill.f:78 IF (FIRKIL(I) .GT. 0.00001) CALL ESTUMP
                push!(s.control.cut_log,
                      (species = Int32(sp), dstmp = d, prem = curkil,
                       plot = Int32(t.plot_id[i]), ishag = _ishag))
            end
            killed += curkil
            killed_ba += curkil * 0.005454154f0 * d * d   # fire-killed basal area (ft²/ac, fmfout.f:303)
            # fmfout.f:304-308: CS/LS/NE/SN report merch cubic (MCFV) killed, every other variant TOTAL cubic (CFV)
            vk = _fm_volkill_merch(s.variant) ? t.merch_cuft_vol[i] : t.cuft_vol[i]
            killed_vol += curkil * vk
            c = _fm_mort_class(fs.user.lowdbh, d)
            if c >= 1
                clskil[c] += curkil
                get!(() -> zeros(Float32, 7), sp_kil, sp)[c] += curkil
                sp_bak[sp] = get(sp_bak, sp, 0f0) + curkil * 0.005454154f0 * d * d
                sp_vol[sp] = get(sp_vol, sp, 0f0) + curkil * vk
            end
            # Fire-killed trees become standing snags: FMSSEE (fmeff.f:553) stages them and one FMSADD(IYR,1) (fmeff.f:608)
            # bins them into (species, 2" DBH, height-class) records whose bole is FMSVOL on the class-mean DBHS/HTDEAD
            # (fmsadd.f, shared by every variant — see fmsadd_bin! below). MEASURED FVSie_g16 4769882010690 SIMFIRE 2014:
            # 67 records live vs 617 per-tree jl records ⇒ Standing_Dead bole 52.424 vs 52.977 (class-mean volume).
            curkil > 0f0 && push!(_fire_pend, (sp, d, t.height[i], t.height[i], t.height[i], curkil, -1f0))   # FMSSEE: SNUM ≤ 0 ⇒ RETURN
            # Crown debris of the burned record into CWD2B2 via FMSCRO, in FMEFF's order (_fmeff_crowns!, fmeff.f:352-527).
            # MEASURED FVSie_g16 4769882010690 SIMFIRE 2014 CWD2B2 by size 0..3: 1899/3399/7488/2582 live vs the old
            # single killed-tree booking 3248/3748/7427/2553 (crown-fire foliage kept, survivors' crowns missing).
            xc = _ffe_crownw(s, i, sp, d, t.height[i], Int(t.crown_pct[i]))
            _fmeff_crowns!(s, i, sp, d, xc, fmprob0, pmort, crfrac, sch, cyclen; mk = mk)
            de && _tr_fmssee(s, i, sp, d, t.height[i], curkil, 1)
            tr && push!(_fire_idx, i)
            # Fire-killed coarse ROOTS → the dead-root pool (BIOROOT, fmsadd.f:320 BIOROOT+=RBIO·SNGNEW·XDCAY).
            # Freshly killed ⇒ XDCAY=(1−CRDCAY)^0=1, same age-0 basis as ordinary mortality (mortality.jl). The
            # snag-FALL path transfers only the BOLE (not roots), so this is the sole root booking (no double-count).
            _, _, rbio = jenkins_biomass(coef, sp, d)
            fs.bioroot += rbio * curkil
        end
        rannput!(s.rng, _fire_rng_save)                   # RANNPUT(SAVESO): roll back the fire's RANN draws
        # fmeff.f:573-600 (ICALL=0): FMSVTOBJ(FIRTYPE), SVMORT(1,FIRKIL,IYR), TCWD2, FMSVOUT — the SVS fire pictures.
        # FIRTYPE (fmcfir.f:315-337 / fmburn.f:414-422): 1 active or conditional crown, 2 passive, 3 surface.
        if s.svs isa SVSState || dbg_any(s)
            ft = s.control.ev_x.firtype                                     # as the last FMCFIR left it, also when there is no canopy
            if (sch_user > -1f0 && flame_user > -1f0 && crburn > -1f0) || (usrfl && crburn != -1f0 && !(s.variant isa Union{CentralStates,Southern}))
                ft = crburn > 0f0 ? (crburn < 100f0 ? 2 : 1) : 3            # fmburn.f:414-422, :523-531
            elseif s.variant isa Union{CentralStates,Southern}
                ft = 3                                                      # fmburn.f:496
            elseif fir_type != ""
                ft = fir_type == "PASSIVE" ? 2 : 1                          # FMCANC (USECFIM)
            end
            s.control.ev_x.firtype = ft
            svs_fire!(s, Int(year), flame, ft, fwind)
        end
        # FMSADD(IYR,1) (fmeff.f:608): bin the fire-killed trees into snag records (R6 variants, fmsadd_bin!)
        tr && _tr_fmsadd_head(s, Int(year), 1)
        isempty(_fire_pend) || fmsadd_bin!(s, _fire_pend, Int(year); ityp = 1, bolefn = _r6_snag_bolefn(s), idx = tr ? _fire_idx : nothing, firkil = tr ? fs.firkil : nothing)
    end
    # the fire consumes a share of the surface fuels — releasing carbon, leaving the rest. The CONSUMED
    # loadings (FVS_Consumption) are the before−after difference in the FFE fuel pools.
    # FMCONS runs only when the fire carries (fmburn.f:469 FLAG(1)=1 ⇒ GOTO 500 skips FMEFF+FMCONS): a fire that
    # does not carry consumes nothing, and FMFOUT reports the FMMAIN-zeroed BURNED/SMOKE with the stale EXPOSR.
    pile, psmoke = _pile_burned(fs, year)
    cons = if fire_carries
        # FMCONS reads the common FMSLOP (=SLOPE), FWIND (FMBURN's midflame wind; FMCFIR restores it) and DEPTH (the last
        # fuel model FMFINT's FMGFMV loaded, ×DPMOD) — SO's activity-fuels branch uses all three (so/fmcons.f:155, :217).
        dlast = 0f0
        for (fm, w) in models; (fm == 0 || w <= 0f0) && continue; dlast = fmgfmv(s, fm, mois)[3] * dpmod; end
        svs_fmcons_tcwd!(s)                              # FMCONS's TCWD (fmcons.f:268-287) before PRBURN consumes CWD
        c = fire_consumption!(fs, mois; psburn, burncr = bcrown, so = s.variant isa SouthCentralOregon, cfim = s.control.cfim,
                              activity = Int(year) - Int(fs.harvyr) <= 5,    # fmcons.f:121 (IYR-HARVYR) ≤ 5 ⇒ activity fuels
                              fmslop = s.plot.slope, fwind = fwind, depth = dlast, psmoke = psmoke, pile = pile)
        fill!(fs.user.pburned, 0f0)                      # now part of c.burned / released / totcon
        fs.exposr_last = c.exposr
        # AUTOES (fmcons.f:247-258): "a fire is a disturbance so the year of the fire is the year of the disturbance." With automatic
        # tallies on (LAUTAL), FMCONS OPADDs a BurnPrep (491, PRMS(1) = EXPOSR, the share of mineral soil) and a TALLY (427, PRMS(1) =
        # FLOAT(IYR)) at the fire year, which makes ESNUTR run the disturbance tally (NTALLY = 1) whatever was cut; without it only
        # LINGRW's small ingrowth follows (MEASURED 1143093321290487 simfire: TPA after the fire 285 against live's 1244).
        # `ie_autoes_establish!` reads them once, in the cycle of the fire. AK too: ak/esinit.f sets LAUTAL = .TRUE. (FVSak_g16
        # 644809321126144: BurnPrep 60.52 %, PBURN 0.6052). A fire whose fuel does not carry never calls FMCONS: no disturbance.
        ops = _fmcons_lautal(s) ? _tr_ops_text(() -> _fmcons_autoes!(s, Int(year), c.exposr, 95), s, tr) : ""
        tr && _tr_fmcons(s, mois, 0, 0, 0f0; ops)
        ev_fmcons!(s, year, c.exposr)                    # fmcons.f:87-88,245 EVSET4 FIRE/FIREYEAR/MINSOIL
        c
    else
        # The stale EXPOSR is this year's PILEBURN's (FMTRET runs before FMBURN), else FMPOFL's: every cycle, reported or not,
        # its moderate scenario ends with an FMCONS(ICALL=1) (USECFIM: the fire's own FMCONS above). A fire in the first year
        # comes before any FMPOFL. SO's formula depends on the fuel pools of that year (so/fmcons.f:126-225), so
        # `fmpofl_report` stored it.
        if !s.control.cfim.on && Int(year) > cycle_year_at(s.control, 0) && !(s.variant isa SouthCentralOregon) &&
           Int(fs.pburnyr) != Int(year)
            pc = fs.params.potf[2]
            _, prduf = fmcons_prburn(fs, pc.mois[1] >= 0f0 ? _moisture_matrix(pc.mois) : fuel_moisture(3, s.variant))
            fs.exposr_last = (prduf < 10f0 ? 0f0 : (-8.98f0 + 0.899f0 * prduf)) * (pc.pab >= 0f0 ? pc.pab : 100f0) / 100f0
        end
        (; burned = pile, exposr = fs.exposr_last, burnlv = (0f0, 0f0), smoke = psmoke .* _FM_P2T,
           released = 0f0, totcon = 0f0)
    end
    carbon_released = cons.released
    # ICRB (fmfout.f:215-218): the resolved CRBURN as a percent; a fire that does not carry keeps FMBURN's
    # CRBURN (−1 unless FLAMEADJ set it) ⇒ −1.
    crb_rep = fire_carries ? crfrac : (crburn >= 0f0 ? crburn : -1f0)
    icrb = unsafe_trunc(Int32, crb_rep * 100f0 + 0.5f0)
    icrb < 0 && (icrb = Int32(-1))
    # FMFOUT reports BURNED(3,·): this year's PILEBURN plus the fire (fmcons.f:294). MEASURED FVSwc_up 214084313020004.
    consumption = _fm_consumption_row(s, cons, bcrown, icrb)
    # fmfout.f:297-340 (one file in every build) accumulates the report in its own form — per record I (record order):
    # TOTBAK(KSP) += CURKIL·DBH·DBH·.005454154 and TOTVOLK(KSP) += CURKIL·CFV (MCFV for CS/LS/NE/SN) for EVERY record
    # (before the class test), the class tallies CLSKIL += CURKIL and TOTCLS += CURKIL + FMPROB (the post-kill FMPROB,
    # not the pre-fire PROB), then the ALL row's BA/volume = Σ over species of TOTBAK/TOTVOLK. (AK Total_class2
    # 325.944397 live vs 325.944366 via PROB.)
    if length(ck_fire) >= t.n                                      # CURKIL is this fire's kill alone (FIRKIL adds the pile burn's)
        fill!(totcls, 0f0); fill!(clskil, 0f0)
        for v in values(sp_tot); fill!(v, 0f0); end
        for v in values(sp_kil); fill!(v, 0f0); end
        totbak = zeros(Float32, MAXSP); totvolk = zeros(Float32, MAXSP)
        @inbounds for i in 1:t.n
            sp = Int(t.species[i]); sp > 0 || continue
            ck = ck_fire[i]; d = t.dbh[i]
            totbak[sp] = totbak[sp] + (ck * d * d * 0.005454154f0)
            totvolk[sp] = totvolk[sp] + (ck * (_fm_volkill_merch(s.variant) ? t.merch_cuft_vol[i] : t.cuft_vol[i]))
            c = _fm_mort_class(fs.user.lowdbh, d); c >= 1 || continue
            fp = t.tpa[i]
            haskey(sp_tot, sp) || continue                       # species present at the fire (same row set as before)
            get!(() -> zeros(Float32, 7), sp_kil, sp)[c] += ck
            clskil[c] += ck
            sp_tot[sp][c] = sp_tot[sp][c] + ck + fp            # TOTCLS + CURKIL(I) + FMPROB(I), left to right
            totcls[c] = totcls[c] + ck + fp
        end
        empty!(sp_bak); empty!(sp_vol)
        killed_ba = 0f0; killed_vol = 0f0
        for sp in 1:MAXSP
            haskey(sp_tot, sp) && (sp_bak[sp] = totbak[sp]; sp_vol[sp] = totvolk[sp])
            killed_ba = killed_ba + totbak[sp]; killed_vol = killed_vol + totvolk[sp]
        end
    end
    # per-species mortality rows (FVS_Mortality emits one row per present species + the ALL aggregate),
    # sorted by species index for determinism (FMFOUT/dbsfmmort.f).
    species_mort = NamedTuple[]
    @inbounds for sp in sort!(collect(keys(sp_tot)))
        kil = get(sp_kil, sp, zeros(Float32, 7))
        push!(species_mort, (; fvs = strip(coef.code_alpha[sp]), plants = strip(coef.code_plants[sp]),
              fia = _fiajsp3(coef.code_fia[sp]), clskil = Tuple(kil), totcls = Tuple(sp_tot[sp]),
              bakill = get(sp_bak, sp, 0f0), volkill = get(sp_vol, sp, 0f0)))
    end
    # capture the burn-event record for the FVS_BurnReport / Mortality / Consumption DBS tables
    # FLAMEADJ (fmburn.f:348,413): a user-forced CRBURN (crburn≥0; the default UCRBURN sentinel is -1) or FLMULT
    # (flmult≠1) makes the fire USER-DEFINED — CFTMP='USER_DEF' overrides the computed crown-fire type.
    # Any FLAMEADJ sets CFTMP='USER_DEF' (fmburn.f:348), kept across FMCFIR (LCFTMP, :505-515); only a carrying SN/CS fire
    # resets it to 'SURFACE' (fmburn.f:494-498, skipped by the all-user GOTO 490 and the FLAG(1) GOTO 500).
    # A fire that does not carry goes to 500 before any type is set: CFTMP keeps its '*NOT_SET' (fmburn.f:360).
    fire_carries || (fire_type = "*NOT_SET")
    _sncs = s.variant isa Southern || s.variant isa CentralStates
    _alluser = sch_user > -1f0 && flame_user > -1f0 && crburn > -1f0
    (flameadj && !(_sncs && fire_carries && !_alluser)) && (fire_type = "USER_DEF")
    isempty(models) || (s.control.cfim.nfmods = _nfmods(models))
    if tr
        ifire = Int(fs.pburnyr) == Int(year) ? 2 : 1; fmd = isempty(models) ? 0 : Int(models[1][1]); ct = rpad(fire_type, 8)
        dbg(s, "FMBURN") && trf(s, "(' FMBURN CALLING FMFOUT, FLAME=',F7.2,' FMD=',I7,' IFIRE=',I2,' CFTMP=',A)", flame, fmd, ifire, ct)
        _tr_fmfout(s, Int(year), flame, fmd, ifire, ct)
    end
    push!(fs.burn_reports, (; year = Int(year), mois = copy(mois), wind = fwind, flame = flame,
          slope = s.plot.slope, scorch = sch, fire_type = fire_type, models = collect(models), killed = killed, killed_ba = killed_ba,
          killed_vol = killed_vol, released = carbon_released, totcon = cons.totcon, carried = fire_carries,
          clskil = Tuple(clskil), totcls = Tuple(totcls), species_mort = species_mort, consumption = consumption))
    return FireResult(killed, flame, byram, sch, carbon_released)
end

# fmburn.f:547-583: a user flame or FLMULT≠1 on a crown fire — bisect FINTEN until FLB+CRBURN·(FLT−FLB) is within 1% of FLAME
# (200 steps; the 200th leaves FINTEN = the last TMPINT). Exponents 1/.667, 1/.46 are REAL constant quotients.
function _fmburn_finten_bisect(flame::Float32, crburn::Float32)::Float32
    e1 = 1f0 / 0.667f0; e2 = 1f0 / 0.46f0
    tmpint = crburn * fpow(flame / 0.2f0, e1) + (1f0 - crburn) * fpow(flame / 0.45f0, e2)
    a = fpow(flame / 0.21f0, e1); b = fpow(flame / 0.45f0, e2)
    maxint = max(a, b); minint = min(a, b)
    finten = 0f0
    for i in 1:200
        flb = 0.45f0 * fpow(tmpint, 0.46f0)
        flt = 0.2f0 * fpow(tmpint, 0.667f0)
        tmpflame = flb + crburn * (flt - flb)
        if tmpflame >= flame * 0.99f0 && tmpflame <= flame * 1.01f0
            return tmpint
        elseif tmpflame < flame
            minint = tmpint; tmpint = 0.5f0 * tmpint + 0.5f0 * maxint
        else
            maxint = tmpint; tmpint = 0.5f0 * tmpint + 0.5f0 * minint
        end
        i == 200 && (finten = tmpint)
    end
    return finten
end

_fm_volkill_merch(v) = v isa CentralStates || v isa LakeStates || v isa Northeast || v isa Southern

# FMEFF BCROWN share of one record (fmeff.f:372-374 crown fire, :444-453 scorch), tons/ac, on the PRE-kill FMPROB
# (TPA) and the fire-time FMICR (= ICR; call before the scorch shortening). `mk` = MKODE≠0: the crown-fire part (CRBURN·FMPROB burns all foliage + half the
# 0-0.25" crown and its crown-lift) needs MKODE≠0, and the scorched part is weighted (1−CRBURN), else 1.0.
# Each term is added to the running BCROWN `b` itself (BCROWN = BCROWN + …, term by term), not summed per record first:
# the association differs by an ULP (MEASURED FVSie_g16 11855985010690 2006 FMPOFL PBRNCR 6.14480 live, 6.14479 per-record).
function _fm_bcrown(b::Float32, s::StandState, i::Integer, crfrac::Float32, sch::Float32, cyclen::Real, mk::Bool;
                    icr::Integer = Int(s.trees.crown_pct[i]))::Float32
    t = s.trees
    fmprob = t.tpa[i]; h = t.height[i]
    xc = _ffe_crownw(s, i, Int(t.species[i]), t.dbh[i], h, Int(t.crown_pct[i]))   # CROWNW(I,0:5), lb/tree
    yrscyc = Float32(cyclen); ol1 = t.ffe_oldcrw[1, i]                              # OLDCRW(I,1)
    if crfrac > 0f0 && mk
        b += crfrac * fmprob * _FM_P2T * xc[1]
        b += 0.5f0 * crfrac * fmprob * _FM_P2T * (xc[2] + yrscyc * ol1)
    end
    crfrac >= 1f0 && return b
    crl = h * (Float32(icr) / 100f0)                                               # FMICR (= ICR at a fire, fmmain.f:111)
    crbot = h - crl
    if sch > crbot
        crbnl = min(sch - crbot, crl)
        propcr = crl > 0f0 ? crbnl / crl : 0f0
        crw1bn = 0.5f0 * propcr * xc[2]
        w = mk ? (1f0 - crfrac) : 1f0
        b += w * fmprob * _FM_P2T * xc[1] * propcr
        b += (crw1bn + 0.5f0 * yrscyc * ol1) * w * fmprob * _FM_P2T
    end
    return b
end

# FMFOUT fuel-consumption report values (fmfout.f:180-226) → one FVS_Consumption row (dbsfmfuel.f column order).
function _fm_consumption_row(s::StandState, cons, burncr::Float32, icrb::Int32)
    fs = s.fire; b = cons.burned
    cwd5(j, k) = (x = 0f0; @inbounds for l in 1:4; x += fs.cwd[j, k, l]; end; x)   # CWD(3,J,K,5), unpiled only
    suml3 = 0f0; sumg3 = 0f0; totg3 = 0f0
    for ii in 1:3
        ij = ii + 3; ik = ii + 6
        suml3 = suml3 + b[ii]
        sumg3 = sumg3 + b[ij] + b[ik]
        totg3 = totg3 + cwd5(ij, 1) + cwd5(ij, 2) + cwd5(ik, 1) + cwd5(ik, 2)
    end
    burng12 = b[6] + b[7] + b[8] + b[9]
    pduff = 0f0; pgr3 = 0f0                              # fmfout.f: 0% when no duff / no ≥3" fuel (oracle patch fvs-14)
    rem11 = cwd5(11, 1) + cwd5(11, 2)
    b[11] + rem11 > 0f0 && (pduff = 100f0 * (b[11] / (b[11] + rem11)))
    sumg3 + totg3 > 0f0 && (pgr3 = 100f0 * (sumg3 / (sumg3 + totg3)))
    blive = cons.burnlv[1] + cons.burnlv[2]
    bdtot = suml3 + sumg3 + b[11] + b[10] + blive + burncr
    return (; min_soil_exp = cons.exposr, litter = b[10], duff = b[11], lt3 = suml3, ge3 = sumg3,
            s3to6 = b[4], s6to12 = b[5], ge12 = burng12, herb_shrub = blive, crowns = burncr, total = bdtot,
            pct_duff = pduff, pct_ge3 = pgr3, pct_crowning = icrb,
            smoke25 = cons.smoke[1], smoke10 = cons.smoke[2])
end

# FMEFF's per-record mortality proportion PMORT (fmeff.f:176-346), shared by the actual fire (ICALL=0) and the potential
# fire (ICALL=1): the species model at FLAME and the crown-volume-scorched CSV, the burn-season adjustment, a ≤1" tree
# with CSV>50 dies, the FMORTMLT multiplier, then clamped to [0,1].
@inline function _fmeff_pmort(s::StandState, i::Integer, flame::Float32, csv::Float32, burnseas::Integer, year::Int)::Float32
    t = s.trees; sp = Int(t.species[i]); d = t.dbh[i]
    pmort = fire_tree_mortality(s.coef, sp, d, flame, csv, s.variant)
    pmort = fire_mortality_adjust(pmort, sp, d, burnseas, s.variant)
    (d <= 1f0 && csv > 50f0) && (pmort = 1f0)     # fmeff.f:330
    pmort *= active_fmort_mult(s.control, sp, year, d)   # FMORTMLT per-tree multiplier (fmeff.f:340)
    return clamp(pmort, 0f0, 1f0)
end

# Canopy minimum height (fminit.f:147 CANMHT=6.0): a tree must be taller than this to enter the canopy
# crown-fuel profile (fmpocr.f:80).
const _FM_CANMHT = 6f0

# LSW (fmvinit.f): the "canopy softwood" species that contribute crown fuel to the canopy bulk-density
# profile — HARDWOODS do NOT (fmpocr.f:19,78). The classification is per-variant BLOCK DATA: NE = species
# 1:25 (ne/fmvinit.f:1151-1156); SN = species 1:17 + 88 (sn/fmvinit.f:1011-1014).
fm_canopy_lsw(sp::Integer, ::Southern)  = sp <= 17 || sp == 88
fm_canopy_lsw(sp::Integer, ::Northeast) = sp <= 25
# CS (cs/fmvinit.f:944-948 CASE(1:7)) and LS (ls/fmvinit.f:789-793 CASE(1:14)): only their softwoods. The `sp<=25`
# fallback counted CS/LS hardwoods (oaks, hickories, maples, aspen…) as canopy fuel — MEASURED CS 1813567613290487
# (oaks): live Canopy_Density 0 / Canopy_Ht −1 vs jl 0.0132 / 54.
fm_canopy_lsw(sp::Integer, ::CentralStates) = sp <= 7
fm_canopy_lsw(sp::Integer, ::Union{LakeStates,Ontario}) = sp <= 14 || 69 <= sp <= 72   # fire/ls/fmvinit.f:789-794; 69-72, ON's plantation conifers: docs/patches/on_plantation_fire.patch
# CR (cr/fmvinit.f:190-425): softwoods = 1:19 + 29:37; HARDWOODS (LSW=FALSE) = aspen/cottonwood/birch
# 20:22,28,38 + oaks 23:27. Without a CR method the AbstractVariant `sp<=25` fallback wrongly counted aspen
# (sp20-22)/oak (23-25) crowns into the canopy profile → crown base height floored to ~2 ft → SPURIOUS crown
# fires (over-scorch → over-kill on aspen-mix SIMFIRE stands) AND dropped the real conifers 29:37.
fm_canopy_lsw(sp::Integer, ::CentralRockies) = (1 <= sp <= 19) || (29 <= sp <= 37)
fm_canopy_lsw(sp::Integer, ::BlueMountains) = (1 <= sp <= 14) || sp == 17   # bm LSW softwoods (excl hwd 15/16/18)
# OC/ORGANON (oc/fmvinit.f:140-451 SELECT CASE): softwoods 1:25 + redwood 50 = LSW TRUE; the hardwoods/oaks
# 26:49 = FALSE. The AbstractVariant `sp<=25` fallback wrongly dropped redwood (sp50) from the OC canopy
# profile — a latent under-count of crown fuel on redwood stands (inert on all-conifer non-redwood stands).
# CA's own table (ca/fmvinit.f:140-451) is the same: redwood is its CASE (23,50) at :273.
fm_canopy_lsw(sp::Integer, ::Union{OregonCoast,CentralCalifornia}) = (1 <= sp <= 25) || sp == 50
# Every other western build's {v}/fmvinit.f SELECT CASE (I) … LSW(I) (read from the buildDir sources): the hardwoods
# are FALSE, so their crowns stay out of FMPOCR's canopy profile (CBD/ACTCBH ⇒ PotFire, crown fire, CanProfile).
# The `sp<=25` fallback counted EM's aspen/cottonwood/birch/maples (11-17, 19) and IE's 18-22 as canopy fuel —
# EM 2999215010690 got CBD 0.040 / ACTCBH 5 where live has 0 / −1 (a pure-hardwood canopy).
fm_canopy_lsw(sp::Integer, ::EasternMontana) = (1 <= sp <= 10) || sp == 18
fm_canopy_lsw(sp::Integer, ::InlandEmpire) = (1 <= sp <= 17) || sp == 23
fm_canopy_lsw(sp::Integer, ::CentralIdaho) = (1 <= sp <= 12) || sp == 14 || sp == 16 || sp == 18
fm_canopy_lsw(sp::Integer, ::Teton) = (1 <= sp <= 5) || (7 <= sp <= 12) || sp == 17
fm_canopy_lsw(sp::Integer, ::Utah) = (1 <= sp <= 5) || (7 <= sp <= 12) || (14 <= sp <= 17) || sp == 23
fm_canopy_lsw(sp::Integer, ::SoutheastAlaska) = 1 <= sp <= 13
fm_canopy_lsw(sp::Integer, ::BritishColumbia) = (1 <= sp <= 10) || sp == 14
fm_canopy_lsw(sp::Integer, ::Union{PacificNorthwest,WestCascades,Olympic}) = (1 <= sp <= 20) || (29 <= sp <= 33) || sp == 38
fm_canopy_lsw(sp::Integer, ::EastCascades) = (1 <= sp <= 19) || sp == 31
fm_canopy_lsw(sp::Integer, ::WestSierra) = (1 <= sp <= 27) || sp == 42
fm_canopy_lsw(sp::Integer, ::SouthCentralOregon) = (1 <= sp <= 20) || sp == 32   # so/fmcba.f:997-1004 CASE(1:20,32) (fmvinit.f sets all FALSE)
fm_canopy_lsw(sp::Integer, ::Klamath) = (1 <= sp <= 4) || sp == 6 || (9 <= sp <= 10) || sp == 12   # nc/fmvinit.f CASE(2),(3,1),(4,9),(6),(10),(12)
fm_canopy_lsw(sp::Integer, ::AbstractVariant) = sp <= 25

# PotFire severe/moderate scenario wind (mi/h) + temperature (°F): (PREWND(1), POTEMP(1), PREWND(2), POTEMP(2)),
# the fmvinit.f BLOCK DATA used by FMPOFL (fmpofl.f). Every {v}/fmvinit.f: SN/CS 20,70 / 8,60; NE/LS/ON 25,80 / 15,50; all western variants 20,70 / 6,70.
potfire_env(::Union{Southern,CentralStates})  = (20f0, 70f0, 8f0, 60f0)
potfire_env(::Union{Northeast,LakeStates,Ontario}) = (25f0, 80f0, 15f0, 50f0)
potfire_env(::AbstractVariant) = (20f0, 70f0, 6f0, 70f0)
potfire_env(::SoutheastAlaska) = (20f0, 70f0, 6f0, 70f0)   # ak/fmvinit.f:59-62 PREWND 20/6, POTEMP 70/70

# Fuel model 10 (timber litter + understory) — the crown-fire reference fuel model. fmcfir.f:122-133 overlays a
# ROUNDED FM10 (.138/.092/.23/.092 lb/ft²), but the FMFINT(FTYP=2, ICALL=1) call that produces SFRATE(2)/SIRXI(2)/
# SRHOBQ(2)/SPHIS(2) (⇒ RACT and OACT1) immediately RELOADS model 10 via FMGFMV(IYR,10) (fmfint.f, identical in all
# 24 variants), i.e. the STANDARD table's 3.01/2.00/5.01/2.00 t/ac = .13820/.09183/.23003/.09183 lb/ft² — so the
# overlay literals are dead. Measured vs FVSbm_g16 DEBUG FMFINT (41137075010497 cyc-1 fire): FWG1 = .1382/.09183/
# .23003, SXIR 6637.224, SSIGMA 1764.775, BYRAM 16130.62 — jl's rounded overlay gave 6634.70/1764.33/16100.9 ⇒
# RACT 37.24 vs 37.31, OACT1 31.68 vs 31.65. Use the standard model 10 (the same table the surface fire uses).
@inline _fm10(s::StandState) = fuel_model_resolved(s, 10)   # FMGFMV(IYR,10): FM10 has no herb ⇒ no cure

"""
    canopy_bulk_density(s) -> (; cbd, actcbh, canopy_ht, tcload)

Canopy crown-fuel profile for the FVS_PotFire report (FMPOCR, fmpocr.f, SN uniform-distribution path).
Builds a 1-ft-resolution vertical crown-fuel array `CRFILL` (lbs/ac-ft): each live tree spreads its canopy
fuel `(foliage + ½ finest-woody)·TPA` uniformly over its crown (base `HT·(1−ICR/100)` to top `HT`), with
partial top/bottom layers. Returns: `cbd` = the max 13-ft running mean of CRFILL converted to kg/m³ and
capped at 0.35; `actcbh` = the actual crown base height (ft, lowest layer whose 3-ft running mean ≥ 30
lbs/ac-ft, −1 if none); `canopy_ht` = effective canopy top (ft); `tcload` = total canopy fuel (lbs/ft²).
"""
# The canopy crown-fuel profile CRFILL (fmpocr.f): crown fuel by 1-ft height layer (lbs/ac-ft) — the array both
# canopy_bulk_density (its running-mean CBD) and the FVS_CanProfile report (DBSFMCANPR) consume. Extracted so the
# report reuses it; returns a length-400 vector (zeros when no FFE).
# Does this species use the Black-Hills-ponderosa special Weibull crown-shape distribution in FMPOCR?
# (fmpocr.f:82-89) — SELECT CASE(VARACD): CR ⇒ ponderosa (sp 13) on the Black Hills forests (KODFOR
# 203/207); IE/EM/KT ⇒ species 10 (ponderosa pine). All other species/variants ⇒ the uniform spread.
@inline function _fm_pocr_lbhpp(sp::Integer, variant, kodfor::Integer)::Bool
    if variant isa InlandEmpire || variant isa EasternMontana || variant isa Kootenai
        return sp == 10
    elseif variant isa CentralRockies
        return sp == 13 && (kodfor == 203 || kodfor == 207)
    end
    return false
end

function canopy_crfill(s::StandState; vtrip::Bool = false, fmicr = nothing)::Vector{Float32}
    NH = 400
    crfill = zeros(Float32, NH)
    fs = s.fire
    (fs === nothing || !fs.active) && return crfill
    t = s.trees
    # FMPOCR walks DO I=1,ITRN over FMMAIN's list — the TRIPLEd one in a tripling cycle (`vtrip`, see _fm_record_walk) —
    # at FMPROB, and after a burn with the fire-shortened FMICR (`fmicr`).
    walk = Tuple{Int,Float32}[]
    _fm_record_walk(t, vtrip) do i, pr; push!(walk, (i, pr)); end
    # Black-Hills-ponderosa Weibull-shape relative density MRD (fmpocr.f:62-74): a metric SDI over ALL tree
    # records, MSDI = Σ (TPA·2.47)·(DBH·2.54/25.4)^1.6, MRD = MSDI/1111.97 capped at 1. Only consumed by the
    # LBHPP crown-shape branch below, but computed unconditionally (over the full ITRN loop) to match FVS.
    msdi = 0f0
    @inbounds for (i, pr) in walk
        dcm = t.dbh[i] * 2.54f0
        msdi += (pr * 2.47f0) * fpow(dcm / 25.4f0, 1.6f0)   # REAL**REAL ⇒ glibc powf
    end
    mrd = msdi / 1111.97f0; mrd > 1f0 && (mrd = 1f0)
    lbhpp_kodfor = Int(s.plot.user_forest_code)
    @inbounds for (i, pr) in walk
        pr > 0f0 || continue
        # Tree-inclusion filter (fmpocr.f:78-80): canopy-softwood species (LSW; hardwoods excluded), crown
        # ratio > 0 (FMICR), and height > CANMHT.
        h = t.height[i]; h > fs.user.canmht || continue                          # CANMHT (CANCALC field 2; fminit.f:147 6.0)
        sp = Int(t.species[i])
        (fm_canopy_lsw(sp, s.variant) || fs.user.icansp == 1) || continue       # LSW or ICANSP=1 (all species count)
        icr = Float32((fmicr !== nothing && i <= length(fmicr)) ? fmicr[i] : t.crown_pct[i]); icr > 0f0 || continue
        crbot = h * (1f0 - icr * 0.01f0); crbot < 0f0 && (crbot = 0f0)
        xv = _ffe_crownw(s, i, sp, t.dbh[i], h, Int(t.crown_pct[i]))
        crbio = (xv[1] + xv[2] * 0.5f0) * pr            # foliage + ½ finest woody, ×FMPROB (lbs/ac)
        crbio > 0f0 || continue
        # Black-Hills-ponderosa special crown-shape distribution (fmpocr.f:129-221): spread CRBIO over the
        # crown by a truncated Weibull (Keyser & Smith 2010) instead of uniformly. Same total load, but the
        # mass is concentrated higher in the crown, raising the peak 13-ft running-mean CBD.
        if _fm_pocr_lbhpp(sp, s.variant, lbhpp_kodfor)
            i1 = Int(floor(crbot)) + 1; i2 = Int(floor(h)) + 1
            (Float32(i2) - h) >= 1f0 && (i2 -= 1)        # fmpocr.f:143 (only bites when HT is integral)
            i1 > NH && (i1 = NH); i2 > NH && (i2 = NH)
            (i1 <= i2 && crbio > 0f0) || continue
            weibb = 7.1386f0 - 0.0608f0 * (h / 3.28f0)
            weibc = 3.3126f0 - 0.0214f0 * (h / 3.28f0) - 1.1622f0 * mrd
            wtradj = 1f0 - fexp(-fpow(10f0 / weibb, weibc))   # fmpocr.f:164 EXP/** ⇒ glibc expf/powf
            tscl = Float32(i2 - i1)
            secint = 10f0 / (tscl + 1f0)
            secbnd = 0f0
            for j in i2:-1:i1                            # from crown top down, fill each 1-ft section
                secbnd += secint
                wprop = j == i2 ? (1f0 - fexp(-fpow(secbnd / weibb, weibc))) :
                        (1f0 - fexp(-fpow(secbnd / weibb, weibc))) -
                        (1f0 - fexp(-fpow((secbnd - secint) / weibb, weibc)))
                crfill[j] += (crbio * wprop) / wtradj
            end
            continue
        end
        len = h - crbot; len > 0f0 || continue
        adcrwn = crbio / len                            # uniform density over the crown length (lbs/ac-ft)
        i1 = Int(floor(crbot)) + 1; i2 = Int(floor(h)) + 1
        i1 > NH && (i1 = NH); i2 > NH && (i2 = NH)
        i1 <= i2 || continue
        for j in i1:i2
            adj = j == i1 ? clamp(Float32(i1) - crbot, 0f0, 1f0) :
                  j == i2 ? clamp(1f0 - (Float32(i2) - h), 0f0, 1f0) : 1f0  # partial top/bottom layers
            crfill[j] += adcrwn * adj
        end
    end
    return crfill
end

function canopy_bulk_density(s::StandState; vtrip::Bool = false, fmicr = nothing)
    fs = s.fire
    (fs === nothing || !fs.active) && return (cbd = 0f0, actcbh = -1, canopy_ht = 0, tcload = 0f0)
    crfill = canopy_crfill(s; vtrip = vtrip, fmicr = fmicr)   # crown fuel by 1-ft height layer (lbs/ac-ft)
    # fmpocr.f:236-239 `DO I=1,400: TCLOAD=TCLOAD+CRFILL(I)` in order — Julia's sum(::Vector) reassociates (pairwise/SIMD)
    tcload = 0f0
    @inbounds for j in 1:length(crfill); tcload += crfill[j]; end
    tcload = tcload / 43560f0                            # lbs/ac → lbs/ft²
    # crown start/end = lowest/highest 1-ft layer with > 5 lbs/ac-ft
    j1 = findfirst(>(5f0), crfill); j1 === nothing && return (cbd = 0f0, actcbh = -1, canopy_ht = 0, tcload = tcload)
    j2 = findlast(>(5f0), crfill)
    cbd_lb = 0f0; actcbh = -1; abotmx = 0f0; mxj = -1
    if j1 == j2
        cbd_lb = crfill[j1]; actcbh = j1
    else
        @inbounds for j in j1:j2                         # 13-ft running mean (6 below … 6 above) → max = CBD
            a = 0f0; n = 0
            for k in max(j - 6, j1):min(j + 6, j2); a += crfill[k]; n += 1; end
            a /= n; a > cbd_lb && (cbd_lb = a)
            b = 0f0; nb = 0                              # 3-ft running mean → crown base height (≥ 30)
            for k in max(j - 1, j1):min(j + 1, j2); b += crfill[k]; nb += 1; end
            b /= nb
            b > abotmx + 0.1f0 && (abotmx = b; mxj = j)
            b >= fs.user.cbhcut && actcbh == -1 && (actcbh = j)         # CBHCUT (CANCALC field 4; fminit.f:149 30)
        end
        actcbh == -1 && abotmx > 5f0 && (actcbh = mxj)
    end
    cbd = cbd_lb * 0.45359237f0 / (4046.856422f0 * 0.3048f0)   # lbs/ac-ft → kg/m³
    cbd > 0.35f0 && (cbd = 0.35f0)                              # cap (S. Rebain 2005)
    if get(ENV, "BM_CBD_DEBUG", "") != ""
        Base.println(stderr, "CBDDBG tcload=", tcload, " cbd=", cbd, " actcbh=", actcbh,
            " j1=", j1, " j2=", j2, " crfill[6,10,15,20,25]=",
            (crfill[6], crfill[10], crfill[15], crfill[20], crfill[25]))
    end
    return (cbd = cbd, actcbh = actcbh, canopy_ht = Int(j2), tcload = tcload)
end

# fmeff.f:353-527 (ICALL=0) — the crowns FMEFF books via FMSCRO for one burned record, in its three parts:
#  * crown-fire share (CRBURN>0, MKODE≠0): CROWNW(0)=0, CROWNW(1)=½·CROWNW(1), OLDCRW(1) halved; DTHISC=FMPROB·CRBURN;
#  * surface part, crown base below the scorch height: killed trees get CROWNW(0)−PROPCR·CROWNW(0), CROWNW(1)−CRW1BN
#    (CRW1BN=½·PROPCR·CROWNW(1)) and OLDCRW(1) halved, DTHISC=(1−CRBURN)·PMORT·FMPROB; the SURVIVORS' scorched crown
#    too coarse to burn is dead as well — CROWNW(0)=0, CROWNW(1)=PROPCR·(CROWNW(1)+CRW1BN)−CRW1BN, CROWNW(2:5)=
#    PROPCR·CROWNW, OLDCRW=0, DTHISC=((1−CRBURN)−(1−CRBURN)·PMORT)·FMPROB;
#  * surface part, crown above the scorch: killed trees keep the whole crown and the WHOLE OLDCRW(1),
#    DTHISC=(1−CRBURN)·PMORT·FMPROB.
# FMSCRO: ANNUAL = CROWNW + YRSCYC·OLDCRW (size>0; OLDCRW<0.0000625 ⇒ 0). CRL = HT·(FMICR/100). A scorched record then
# keeps CROWNW = TCROWN·(1−PROPCR), OLDCRW(1) halved and GROW=−1 (fmeff.f:494-506). Every variant (fmeff.f's skeleton is
# shared); the earlier single-crown booking (foliage on the crown-fire share, OLDCRW(1) always halved, no survivors) was
# measured off live both in AK (akffe 2003 CWD2B foliage +86 lb, 0-¼" −276 lb) and IE (4769882010690 2014).
function _fmeff_crowns!(s::StandState, i::Int, sp::Int, d::Float32, xc, fp::Float32, pmort::Float32,
                        crburn::Float32, sch::Float32, cyclen; mk::Bool = true)
    t = s.trees
    yrs = Float32(cyclen); dk = clamp(ffe_dkr_cls(s, sp), 1, 4)
    oc(sz) = (v = t.ffe_oldcrw[sz, i]; v < 0.0000625f0 ? 0f0 : v)
    och = (v = 0.5f0 * t.ffe_oldcrw[1, i]; v < 0.0000625f0 ? 0f0 : v)      # OLDCRW(1) halved
    tr = dbg_any(s) && _tr_on(s); yr = tr ? Int(current_cycle_year(s)) : 0
    oh() = (o = _tr_oldcrw(t, i); (o[1], 0.5f0 * o[2], o[3], o[4], o[5], o[6]))
    if crburn > 0f0 && mk                                      # fmeff.f:353 CRBURN ≤ 0 or MKODE=0 ⇒ skip the crown-fire part
        xcf = (0f0, 0.5f0 * xc[2] + yrs * och, xc[3] + yrs * oc(2), xc[4] + yrs * oc(3), xc[5] + yrs * oc(4),
               xc[6] + yrs * oc(5))
        tr && _tr_fmscro(s, i, sp, d, (0f0, 0.5f0 * xc[2], xc[3], xc[4], xc[5], xc[6]), oh(), fp * crburn, yr, 1)
        fmscro!(s, sp, d, xcf, fp * crburn, dk)
        fp * crburn > 0f0 && _fmscro_oldcrw_floor!(t, i, 2)   # fmscro.f:146 zeroes sizes 2:5 for good (OLDCRW(I,1) is restored from TOLDCR(1), fmeff.f:361)
    end
    crburn >= 1f0 && return
    ht = t.height[i]
    crl = ht * (Float32(t.crown_pct[i]) / 100f0)
    crbot = ht - crl
    if sch > crbot
        crbnl = sch - crbot; crbnl > crl && (crbnl = crl)
        propcr = crl > 0f0 ? crbnl / crl : 0f0
        crw1bn = 0.5f0 * propcr * xc[2]
        c0 = xc[1] - propcr * xc[1]; c1 = xc[2] - crw1bn
        xk = (c0, c1 + yrs * och, xc[3] + yrs * oc(2), xc[4] + yrs * oc(3), xc[5] + yrs * oc(4), xc[6] + yrs * oc(5))
        tr && _tr_fmscro(s, i, sp, d, (c0, c1, xc[3], xc[4], xc[5], xc[6]), oh(), (1f0 - crburn) * pmort * fp, yr, 1)
        fmscro!(s, sp, d, xk, (1f0 - crburn) * pmort * fp, dk)
        xs = (0f0, propcr * (c1 + crw1bn) - crw1bn, propcr * xc[3], propcr * xc[4], propcr * xc[5], propcr * xc[6])
        # fmeff.f:485-492: DTHISC = ((1-CRBURN)-(1-CRBURN)*PMORT)*FMPROB, or the whole FMPROB when MKODE=0
        tr && _tr_fmscro(s, i, sp, d, xs, _TR_ZERO6, mk ? ((1f0 - crburn) - (1f0 - crburn) * pmort) * fp : fp, yr, 1)
        fmscro!(s, sp, d, xs, mk ? ((1f0 - crburn) - (1f0 - crburn) * pmort) * fp : fp, dk)
        # fmeff.f:494-506: the record's CROWNW becomes TCROWN·(1−PROPCR) and GROW=−1 (kept through the next FMSDIT)
        @inbounds for k in 1:6; t.ffe_crownw[k, i] = xc[k] * (1f0 - propcr); end
        t.ffe_oldcrw[1, i] *= 0.5f0                                    # OLDCRW(I,1) = TOLDCR(1)·0.5 (fmeff.f:498-503)
        t.ffe_grow[i] = Int32(-1)
    else
        xk = (xc[1], xc[2] + yrs * oc(1), xc[3] + yrs * oc(2), xc[4] + yrs * oc(3), xc[5] + yrs * oc(4),
              xc[6] + yrs * oc(5))
        tr && _tr_fmscro(s, i, sp, d, xc, _tr_oldcrw(t, i), (1f0 - crburn) * pmort * fp, yr, 1)
        fmscro!(s, sp, d, xk, (1f0 - crburn) * pmort * fp, dk)
        (1f0 - crburn) * pmort * fp > 0f0 && _fmscro_oldcrw_floor!(t, i)   # fmscro.f:146 (only past its DSNAGS≤0 RETURN); nothing restores OLDCRW on this branch
    end
    return
end
