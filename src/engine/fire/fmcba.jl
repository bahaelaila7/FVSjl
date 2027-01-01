# =============================================================================
# fire/fmcba.jl — FFE per-cycle fuel & cover-type update (FFE chunk F3-state)
#
# Ported from: bin/FVSsn_buildDir/fmcba.f (FMCBA, the deterministic body).
#
# Each cycle, FMCBA establishes the stand's fire/fuels context:
#   - the cover type (the species carrying the most basal area),
#   - percent canopy cover (from per-tree crown areas),
#   - the live herb/shrub surface fuel (by FFE forest type), and
#   - in the first FFE year, the dead surface fuel pools, split into decay classes
#     by each species' share of stand basal area.
# Results live in the per-stand `FireState` (no globals). Gated on `fire.active`, so
# it is a no-op for non-FFE stands; FMCBA itself changes nothing the `.sum` reports
# (it feeds the fire-behavior / consumption chunks F5–F8).
# =============================================================================

# FMCBA's per-record species basal area (the cover type COVTYP = most BA; PRCL = TBA/TOTBA splits the initial dead fuel
# into decay classes). The builds use three forms: bc/cs/em/ie/kt/sn `TBA += BA1·FMPROB`, BA1 = 3.14159·(DBH/24)·(DBH/24);
# ak/bm/ca/ci/cr/ec/ls/nc/ne/oc/on/op/pn/tt/ut/wc/ws `FMTBA += FMPROB·DBH·DBH·0.0054542`; so `TBA += FMPROB·5.454153E-03·
# DBH**2` (integer power = DBH·DBH). jl used the first form everywhere but AK (BM 12827438010497: 2005 initial fuel 1 ULP).
# ON links the Lake States FFE (fire/ls fmcba/fmlsft/fmmois/fmsfall/fmvinit, canada/fire/on fmbrkt/fmcblk/fmcfmd/fmcrow =
# the LS files + plantation species 69-72; FVSon_sourceList.txt). Where a shared fire/vbase|base routine tests VARACD
# ('LS' alone — fmsvol.f:148, fmeff.f:560, fmsoilheat.f:223, metric fmpofl.f:157) ON takes the other branch, so
# those sites keep `isa LakeStates`.
_ls_ffe(v) = v isa LakeStates || v isa Ontario
_fmcba_pi_form(v) = v isa Southern || v isa CentralStates || v isa InlandEmpire || v isa EasternMontana ||
                    v isa Kootenai || v isa BritishColumbia
@inline function _fmcba_tba(v, p::Float32, d::Float32)::Float32
    _fmcba_pi_form(v) && return 3.14159f0 * (d / 24f0) * (d / 24f0) * p
    v isa SouthCentralOregon && return p * 5.454153f-3 * (d * d)
    return p * d * d * 0.0054542f0
end

# fmcba.f's dead-fuel load for one size class (sn:375-393, and every variant's): split STFUEL(ISZ,J) over the species by
# their share of the basal area, CWD(1,ISZ,J,DKRCLS(KSP)) += TBA(KSP)/TOTBA·STFUEL(ISZ,J); a treeless stand books it all
# to the cover type's decay class.
"""
    fmcba_stfuel(s, deffuel) -> (hard, soft)

The first-year initial surface-fuel load STFUEL(1:11, 2=hard / 1=soft) of every {v}/fmcba.f (sn/fmcba.f:283-369; the block
is identical in all 23 builds): STFUEL(·,2) = the forest/cover-type default `deffuel`, STFUEL(·,1) = 0; then
  * FUELFOTO (act 2548, sn/fmcba.f:290-312): OPFIND/OPGET the LAST not-done photo of this cycle; with PRMS(1),PRMS(2) ≥ 0 the
    FMPHOTOVAL loads replace STFUEL(I,2) where FOTOVAL(I) ≥ 0 and set STFUEL(I,1) = FOTOVALS(I) for I ≤ 9; OPDONE only when
    FOTOVAL(1) ≥ 0 (:305);
  * FUELINIT (act 2521, :318-349): the LAST not-done card's PRMS ≥ 0 replace hard classes (PRMS(1) = the <1" lump split over
    classes 1-2 when PRMS(8)/PRMS(9) are not both given, :329-340); OPDONE;
  * FUELSOFT (act 2553, :351-369): the LAST not-done card's PRMS(1:9) ≥ 0 replace soft classes 1-9; OPDONE.
Only the last card of each kind applies (OPFIND count = J, OPGET(J)); an earlier card stays not-done, so the SN
fmburn.f:588 FMCBA(IYR,0) re-entry in the first year applies it. Each card is a whole replacement over the defaults, not a
merge. ISWTCH is always 0 here (jl's SVSTART does not call FMCBA(IY(1),1)).
"""
function fmcba_stfuel(s::StandState, deffuel; rank::Integer = _OP_OWN)
    hard = Float32[Float32(deffuel[i]) for i in 1:11]; soft = zeros(Float32, 11)
    fa = ffe_find(s, 2548)
    if !isempty(fa)
        a = fa[end]; p = a.params
        if p[1] >= 0f0 && p[2] >= 0f0
            photo = get(_PHOTO, (Int(p[1]), Int(p[2])), nothing)      # FMPHOTOVAL(NINT(PRMS(1)), NINT(PRMS(2)))
            fv1 = -1f0
            dbgr(s, "FMPHOTOVAL") && _tr_fmphotoval(s, Int(p[1]), Int(p[2]), photo)
            if photo !== nothing
                @inbounds for i in 1:11
                    photo[1][i] >= 0f0 && (hard[i] = photo[1][i])
                    i <= 9 && (soft[i] = photo[2][i])
                end
                fv1 = photo[1][1]
            end
            if fv1 >= 0f0
                ffe_done!(s, a; rank)                                       # sn/fmcba.f:305
            else
                rcdset!(s, 2)                                         # fmphotoval.f:2363-2367
                rpt(s, "(/1X,'*** FFE MODEL WARNING: INCORRECT PHOTO REFERENCE OR PHOTO CODE ENTERED.',/1X)")
            end
        else
            rcdset!(s, 2)                                             # sn/fmcba.f:307-311 "BOTH FIELDS ARE REQUIRED", RCDSET 2
            rpt(s, "(/1X,'*** FFE MODEL WARNING: INCORRECT PHOTO REFERENCE OR PHOTO CODE ENTERED.  BOTH FIELDS ARE REQUIRED.',/1X)")
        end
    end
    fa = ffe_find(s, 2521)
    if !isempty(fa)
        a = fa[end]; p = a.params                                     # 12 parms, -1 = not given (fmin.f:1069-1097)
        p[2] >= 0f0 && (hard[3] = p[2]);  p[3] >= 0f0 && (hard[4] = p[3])
        p[4] >= 0f0 && (hard[5] = p[4]);  p[5] >= 0f0 && (hard[6] = p[5])
        p[6] >= 0f0 && (hard[10] = p[6]); p[7] >= 0f0 && (hard[11] = p[7])
        p[8] >= 0f0 && (hard[1] = p[8]);  p[9] >= 0f0 && (hard[2] = p[9])
        if p[1] >= 0f0                                                # sn/fmcba.f:329-340
            (p[8] < 0f0 && p[9] < 0f0) && (hard[1] = p[1] * 0.5f0; hard[2] = p[1] * 0.5f0)
            (p[8] < 0f0 && p[9] >= 0f0) && (hard[1] = max(p[1] - p[9], 0f0))
            (p[8] >= 0f0 && p[9] < 0f0) && (hard[2] = max(p[1] - p[8], 0f0))
        end
        p[10] >= 0f0 && (hard[7] = p[10]); p[11] >= 0f0 && (hard[8] = p[11]); p[12] >= 0f0 && (hard[9] = p[12])
        ffe_done!(s, a; rank)                                               # sn/fmcba.f:348
    end
    fa = ffe_find(s, 2553)
    if !isempty(fa)
        a = fa[end]; p = a.params
        @inbounds for i in 1:9; p[i] >= 0f0 && (soft[i] = p[i]); end  # sn/fmcba.f:354-362
        ffe_done!(s, a; rank)                                               # sn/fmcba.f:367
    end
    return hard, soft
end

function _fmcba_dead_add!(s::StandState, isz::Int, sh::Float32, ss::Float32, tba::AbstractVector{Float32},
                          totba::Float32, covtyp::Integer)
    fs = s.fire
    if totba > 0f0
        @inbounds for ksp in eachindex(tba)
            tba[ksp] > 0f0 || continue
            idc = ffe_dkr_cls(s, ksp)               # FUELPOOL-overridable decay-rate class
            prcl = tba[ksp] / totba
            fs.cwd[isz, 2, idc] += prcl * sh
            ss > 0f0 && (fs.cwd[isz, 1, idc] += prcl * ss)
        end
    else
        idc = ffe_dkr_cls(s, covtyp)               # FUELPOOL-overridable decay-rate class
        fs.cwd[isz, 2, idc] += sh
        ss > 0f0 && (fs.cwd[isz, 1, idc] += ss)
    end
    return nothing
end

"TOTCRA: the crown areas of the trees per acre (fmcba.f:189-203), with the crown widths `cw`, in the order of FVS's records."
function _fm_crown_area(s::StandState, cw::Vector{Float32}, vtrip::Bool)::Float32
    # SO alone feeds PERCOV through COVOLP (so/fmcba.f:588-593): CW(I)=CW(I)*CW(I)*3.1415927/4*FMPROB(I) — ((CW·CW)·π)/4·P, not the
    # other variants' CAREA = ((π·CW)·CW)/4 — summed in record order and put through PCCU = CCCOEF·(SUM/43560) (covolp.f)
    so = s.variant isa SouthCentralOregon; a = Ref(0f0)
    _fm_record_walk(s.trees, vtrip) do i, pr
        pr > 0f0 && (a[] += so ? cw[i] * cw[i] * 3.1415927f0 / 4f0 * pr : 3.1415927f0 * cw[i] * cw[i] / 4f0 * pr)
    end
    return a[]
end
_fm_percov(totcra::Float32)::Float32 = (1f0 - fexp(-totcra / 43560f0)) * 100f0   # fmcba.f:228-229 PERCOV=(1.0-EXP(-TOTCRA/43560.))·100 — EXP is expf

"""
    fmcba!(s) -> StandState

Update the stand's `FireState` cover type, percent cover, big DBH, live fuels, and
(first FFE year) dead-fuel pools (FMCBA, fmcba.f). No-op unless FFE is active.
"""
# so/fmcba.f:893-990 (the SO-FFE snag block FMVINIT leaves "unset" = -1, applied every FMCBA with IF(X.LT.0)): on the
# California forests (KODFOR 500-599, 701) ALLDWN 100 (juniper 150), FALLX 1.235/0.882/0.687 by species group, DECAYX 999
# (hard snags never soften), HTX 1/0/1/0 (height loss stops at 50%), PBSOFT 1.0 / PBSMAL 0.9; on the Oregon forests the
# fire_species_props.csv values (ALLDWN 110/90/100, FALLX = DECAYX = 1), HTX 1 for all four (FMR6HTLS), PBSOFT=PBSMAL=0.
# A SNAGFALL/SNAGDCAY/SNAGBRK/SNAGPBN keyword value is kept (the per-species override dicts / a non-negative PB*).
# MEASURED FVSso_g16 15364795010497 (forest 505) FVS_SnagDet 2020: the inventory SH snags 23.5->17.79 ft live, jl held them.
# so/fmcba.f:893-940 the California-forest test and (FALLX, ALLDWN) by species group (DECAYX 999, HTX 1/0/1/0). Shared
# with SVS, whose SVSTART calls the same block (entry SNGCOE) when FFE is off (vbase/svstart.f:131-135).
_so_sngcoe_california(kodfor::Integer) = (500 <= kodfor < 600) || kodfor == 701
_so_sngcoe_ca_fall(sp::Integer) = sp in (3, 4, 8, 9, 12, 13, 14, 15, 17, 32) ? (0.882f0, 100f0) :
                                  sp in (6, 18, 20) ? (0.687f0, 100f0) : sp == 11 ? (0.687f0, 150f0) : (1.235f0, 100f0)

# IF (HTX(I,J) .LT. 0.0) HTX(I,J) = default, element by element (a SNAGBRK card with blank fields leaves those at −1)
function _so_htx_fill!(p::FFEParams, k::Int32, d::NTuple{4,Float32})
    h = get(p.snag_htx, k, (-1f0, -1f0, -1f0, -1f0))
    p.snag_htx[k] = ntuple(j -> h[j] < 0f0 ? d[j] : h[j], Val(4))
    return
end
"""
DECAYX of species `sp`: the SNAGDCAY card, else the default. SO sets the defaults in the first FMCBA (999 for the forests of California,
so/fmcba.f:931-982), after the cuts of the first cycle, which FVS computes with -1: docs/patches/so_first_cycle_decayx.patch.
"""
function _snag_decayx(s::StandState, sp::Integer)::Float32
    p = s.fire.params
    haskey(p.snag_decayx_ovr, Int32(sp)) && return p.snag_decayx_ovr[Int32(sp)]
    s.variant isa SouthCentralOregon && !p.so_snag_set && !_so_oregon_dk(Int(s.plot.user_forest_code)) && return 999f0
    return coef_col(s.coef, :snag_decayx)[sp]
end
function _so_snag_params!(s::StandState)
    p = s.fire.params
    kodfor = Int(s.plot.user_forest_code)
    ca = _so_sngcoe_california(kodfor)
    nsp = nspecies(s.variant)
    @inbounds for sp in 1:nsp
        k = Int32(sp)
        if ca
            fx, ad = _so_sngcoe_ca_fall(sp)
            haskey(p.snag_fallx_ovr, k) || (p.snag_fallx_ovr[k] = fx)
            haskey(p.snag_alldwn_ovr, k) || (p.snag_alldwn_ovr[k] = ad)
            haskey(p.snag_decayx_ovr, k) || (p.snag_decayx_ovr[k] = 999f0)
            _so_htx_fill!(p, k, (1f0, 0f0, 1f0, 0f0))
        else
            _so_htx_fill!(p, k, (1f0, 1f0, 1f0, 1f0))
        end
    end
    p.pb_soft < 0f0 && (p.pb_soft = ca ? 1f0 : 0f0)
    p.pb_smal < 0f0 && (p.pb_smal = ca ? 0.9f0 : 0f0)
    p.so_snag_set = true
    return
end

function fmcba!(s::StandState; vtrip::Bool = false)
    fs = s.fire
    (fs === nothing || !fs.active) && return s
    t = s.trees; coef = s.coef
    # Every variant's coefficient loader provides :dbh_min (OC/OP/ON/AK add it in their <variant>.jl), so this guard is
    # unreachable; it only turns a future loader omission into a readable error instead of a KeyError below.
    haskey(coef.species, :dbh_min) ||
        error("fmcba!: the $(nameof(typeof(s.variant))) species coefficients carry no :dbh_min column")
    nsp = length(coef_col(coef, :dbh_min))            # MAXSP
    s.variant isa SouthCentralOregon && _so_snag_params!(s)

    # live herb/shrub fuels are re-set every year. NE (ne/fmcba.f:68) uses a flat constant
    # FULIV=(0.31,0.31) for all forest types; SN uses the FFE-forest-type table with a
    # coastal-plain/piedmont/mountain rough-age × site-index override (FULIV2) where it applies.
    if s.variant isa Northeast
        fs.flive = (0.31f0, 0.31f0)
    elseif s.variant isa CentralStates
        # CS uses the flat FULIV table by FFE forest type (cs/fmcba.f:113); no SN FULIV2 override.
        fs.flive = ffe_live_fuel_loading(coef, ffe_forest_type(s))
    elseif _ls_ffe(s.variant)
        # LS uses the FULIV table indexed by (IFFEFT, ISZCL) — ls/fmcba.f:138; no SN FULIV2 override.
        fs.flive = ls_live_fuel_loading(s)
    elseif s.variant isa CentralRockies || s.variant isa InlandEmpire || s.variant isa Kootenai ||
           s.variant isa EasternMontana || s.variant isa CentralIdaho ||
           s.variant isa Teton || s.variant isa Utah || s.variant isa BlueMountains ||
           s.variant isa Klamath || s.variant isa WestCascades || s.variant isa PacificNorthwest ||
           s.variant isa EastCascades || s.variant isa SouthCentralOregon ||
           s.variant isa OregonCoast || s.variant isa Olympic || s.variant isa SoutheastAlaska ||
           s.variant isa CentralCalifornia || s.variant isa WestSierra ||  # CA/WS: ca|ws/fmcba.f top-2 FULIVE/FULIVI below
           s.variant isa BritishColumbia                                    # BC: canada/fire/bc/fmcba.f = the IE FMCBA
        # Western (CR/IE/KT/EM/…): live fuel = FULIVE/FULIVI[COVTYP] interpolated by PERCOV — DEFERRED to after
        # the cover-type block below (needs COVTYP + PERCOV). NC additionally needs the top-2 COVCA/COVCAWT.
        # Zeroed here; set below once COVTYP/PERCOV are known.
        fs.flive = (0f0, 0f0)
    else
        ovr = ffe_live_fuel_override(s)
        fs.flive = ovr === nothing ? ffe_live_fuel_loading(coef, ffe_forest_type(s)) : ovr
    end

    # per-species basal area, total crown area (for percent cover), and the big DBH
    tba = zeros(Float32, nsp)
    _nc_fm = s.variant isa Klamath
    _wc_fm = s.variant isa WestCascades
    _pn_fm = s.variant isa PacificNorthwest
    _ec_fm = s.variant isa EastCascades
    _ak_fm = s.variant isa SoutheastAlaska
    cwrec = zeros(Float32, t.n)
    @inbounds for i in 1:t.n
        t.tpa[i] > 0f0 || continue
        d = t.dbh[i]
        d > fs.bigdbh && (fs.bigdbh = d)
        # CWIDTH=CRWDTH(I) in every variant's fmcba.f (sn:200, ls:193, cs:140, ne:154, ie:244, em:253, …): the width CWIDTH
        # last stored (cwidth.f at load, fvs.f:207, and at the end of each cycle, gradd.f:254), carried by TRIPLE (triple.f:85),
        # moved by TREMOV (tremov.f:119) and PROB-weighted by COMPRS (comprs.f:922 CRWDI) — `stored_crwdth`, not one recomputed
        # from the FMMAIN-time list (MEASURED FVSie_g16 11855985010690 2016 burn: records 12/116 CRWDTH 1.0721917 both, jl from
        # the seam DBH 1.0777394 ⇒ PERCOV/WMULT ⇒ Midflame_Wind; FVSkt_g16 4718785010690 salvage; FVSsn_up 157577477010854
        # COMPRESS 1982: the merged CRWDTH ⇒ PERCOV ⇒ Flame_Len_Sev).
        cw = stored_crwdth(s, i)
        # no limit here: CWCALC's 0.5 to 99.9 does not hold for a CWEQN equation (cwidth.f:48-60, nc/fmcba.f:276 CWIDTH=CRWDTH(I))
        cwrec[i] = cw
    end
    fs.cwrec = cwrec     # FMCFMD's CWHR reads this same CRWDTH(I) (ca/fmcfmd.f:230)
    # fmcba.f:189-203 DO I=1,ITRN: TBA(KSP) += BA1·FMPROB(I), TOTCRA += CAREA·FMPROB(I), in FVS's record order. FMMAIN runs
    # after TRIPLE, so in a tripling cycle the walk is the tripled list (originals ×.60, then each record's ×.25/×.15 copies,
    # same DBH/CRWDTH) — jl's list is still untripled here (MEASURED FVSsn private FMCBA trace, 200267456010854 2002: sp74
    # TBA 28.677080 live vs 28.677082 summing the untripled records ⇒ the initial 6-12" fuel 1.0099999 vs 1.01).
    _fm_record_walk(t, vtrip) do i, pr
        pr > 0f0 || return
        sp = Int(t.species[i]); d = t.dbh[i]
        tba[sp] += _fmcba_tba(s.variant, pr, d)
    end
    totcra = _fm_crown_area(s, cwrec, vtrip)

    # FMTBA is summed under `IF (ITRN.GT.0)` (bm/fmcba.f:237-257, the same in every variant that has it): without a tree record
    # FMCFMD reads that of the last year with trees. MEASURED FVSbm 41136536010497 (pilot BM-1-16, THINBTA of all trees in 2005,
    # SIMFIRE 2014): fuel models 10/5/1 at 54/33/13. The variants with a local TBA (sn, cs, so, …) do not read `fs.fmtba` again.
    _has_fmtba = !(s.variant isa Union{Southern,CentralStates,InlandEmpire,EasternMontana,Kootenai,SouthCentralOregon,BritishColumbia})
    (t.n > 0 || !_has_fmtba || length(fs.fmtba) != nsp) &&
        (fs.fmtba = copy(tba))     # FMTBA (FMCOM) persists until the next FMCBA — FMCFMD's LPPDOM reads it (cr/tt/ut fmcfmd.f:805-820)
    # cover type = the species with the most basal area; total BA for the decay split
    bamost = 0f0; covtyp = Int32(0); totba = 0f0
    @inbounds for ksp in 1:nsp
        tba[ksp] > bamost && (bamost = tba[ksp]; covtyp = Int32(ksp))
        totba += tba[ksp]
    end
    # NC (California/westside) uses the TOP TWO cover-type species for the live + initial-dead fuel pools
    # (nc/fmcba.f:298-310): RDPSRT the per-species BA descending → ICT; COVCA(1..2)=ICT(1..2); COVCAWT(j)=
    # FMTBA(ICT(j))/Σ_{i=1,2}FMTBA(ICT(i)). COVTYP is ICT(1) when its BA>0.001 (faithful RDPSRT tie-break).
    covca = (0, 0); covcawt = (0f0, 0f0)
    _maxsp = nspecies(s.variant)                         # PRGPRM MAXSP (`nsp` is the capacity of the coefficient columns)
    if _ak_fm || _pn_fm || _wc_fm
        # ak/fmcba.f:216-217, pn/fmcba.f:404-405, wc/fmcba.f:432-433: RDPSRT(MAXSP,FMTBA,ICT) descending; COVTYP=ICT(1) when
        # its BA > 0.001. Equal basal areas follow the unstable sort over the variant's own MAXSP, not the species order.
        ict = collect(1:_maxsp)
        rdpsrt!(_maxsp, tba, ict, true)
        covtyp = tba[ict[1]] > 0.001f0 ? Int32(ict[1]) : Int32(0)
    end
    if s.variant isa Klamath || s.variant isa WestSierra || s.variant isa CentralCalifornia || s.variant isa OregonCoast || s.variant isa Olympic
        ict = collect(1:_maxsp)
        rdpsrt!(_maxsp, tba, ict, true)                  # descending indirect sort on tba → ICT
        covtyp = tba[ict[1]] > 0.001f0 ? Int32(ict[1]) : Int32(0)
        xx = 0f0
        @inbounds for i in 1:2
            tba[ict[i]] > 0f0 && (xx += tba[ict[i]])
        end
        covca = (Int(ict[1]), Int(ict[2]))
        covcawt = xx > 0.001f0 ? (tba[ict[1]] / xx, tba[ict[2]] / xx) : (0f0, 0f0)
        # op/fmcba.f has NO COVCA/COVCAWT (only NC/WS/CA/OC carry the top-2 pair): live (:453-457 FLIVE) and dead (:503-504 STFUEL)
        # fuels load from the single COVTYP. MEASURED FVSop_tiered 24164991010900 2002 Forest_Shrub_Herb C 0.2000 live
        # (FULIVE(16)=0.2+0.2) vs 0.1950 with the BA-weighted 0.899 DF + 0.101 LP pair.
        if s.variant isa Olympic
            covca = (Int(covtyp), 0); covcawt = (covtyp > 0 ? 1f0 : 0f0, 0f0)
        end
    end
    # No basal area: FVS fmcba.f sets COVTYP to a VARIANT-SPECIFIC default cover-type species the first
    # year (SN 75, NE 1, CS 48, LS 3 red pine — fmcba.f "COVTYP.EQ.0" block), else keeps the previous
    # cover type (OLDCOVTYP). The default is a SPECIES index feeding DKRCLS/FULIVI; the hardcoded 75 was
    # SN-only and indexed a 0 decay-class on LS (dkr_cls[75]=0) ⇒ an @inbounds OOB write in the cwd fill.
    tr = dbg_any(s) && _tr_on(s) && dbg(s, "FMCBA"); east = _tr_east(s.variant)
    tr && east && trl(s, "PERCOV = ", _fm_percov(totcra))       # {cs,ls,ne,sn}/fmcba.f, before the warning
    if covtyp == 0
        # fmcba.f "NO INITIAL BASAL AREA" (IYR = IY(1): jl's first FMCBA has no previous cover type) ⇒ RCDSET(2,.TRUE.)
        (fs.covtyp == Int32(0) && _fmcba_bare_warns(s)) && (rcdset!(s, 2); mr_fmcba_warn!(s; once = true))
        # IE/KT/EM/BC keep no OLDCOVTYP: the habitat default applies in every bare cycle (ie/fmcba.f:279, kt:228, em:289-303,
        # canada/fire/bc:261).
        covtyp = (fs.covtyp != Int32(0) &&
                  !(s.variant isa Union{InlandEmpire,Kootenai,EasternMontana,BritishColumbia})) ? fs.covtyp :
                 # IE/KT: bare stand ⇒ COVINI(ITYPE) seral cover species (ie/fmcba.f:279), NOT a fixed species.
                 (s.variant isa InlandEmpire || s.variant isa Kootenai) ? Int32(ie_covini_default(cur_itype(s.plot))) :
                 # BC: the same table (canada/fire/bc/fmcba.f:179-181, :261) by BECSET's ITYPE: GRINIT's 4 (bc/grinit.f:207), or
                 # the mapping of a V2 stand whose site series matches (becset.f:1116-1141).
                 s.variant isa BritishColumbia ?
                     Int32(ie_covini_default(s.plot.rd_itype3 ? 3 : bc_v2_bec!(s).bc_itype)) :
                 s.variant isa EasternMontana ?               # em/fmcba.f:289-303 by FMKOD = KODTYP (fmsdit.f:70): PP DF ES AF LP
                     (let k = Int(s.control.ev_x.hab_kodtyp)
                          Int32(k < 200 ? 10 : k < 400 ? 3 : k < 500 ? 8 : k < 900 ? 9 : 7)
                      end) :
                 # CI/TT/UT/WC/PN/EC bare stand: COVINI(ITYPE) (the seral cover of the habitat), else the variant's
                 # "NO VALID HABITAT" default (ci:377-387 ICINDX→DF 3; tt:327-337 / ut:351-361 ITYPE→LP 7;
                 # wc:451-462 / pn:425-436 COVINI6(ITYPE)→DF 16; ec:422-431 ITYPE→DF 3). Tables: covini_tables.jl.
                 s.variant isa CentralIdaho ? _covini(CI_COVINI, Int(s.plot.habitat_input), 3) :   # ICINDX (ci/fmcba.f:377-387)
                 s.variant isa Teton ? _covini(TT_COVINI, cur_itype(s.plot), 7) :          # ITYPE (tt/habtyp.f)
                 s.variant isa Utah ? _covini(UT_COVINI, cur_itype(s.plot), 7) :           # ITYPE (ut/habtyp.f)
                 # BM bare stand: COVINI(ITYPE) (bm/fmcba.f:296-300), ITYPE = the PCOML index habtyp.f resolved (79 = its
                 # CWG113 default ⇒ COVINI 4 = grand fir, live herb/shrub 0.30/2.0 — the fixed DF (0.4/2.0) over-loaded FLIVE).
                 s.variant isa BlueMountains ? Int32(_BM_COVINI[bm_cur_itype(s.plot)]) :
                 s.variant isa Northeast     ? Int32(1)  :
                 s.variant isa CentralStates ? Int32(48) :
                 _ls_ffe(s.variant)          ? Int32(3)  :
                 # NC bare stand: COVINI5(ITYPE)/COVINI6(ITYPE) by habitat (nc/fmcba.f:337-355); the
                 # fmcba.f "no valid habitat" fallback is Douglas-fir (3).
                 # NC (nc/fmcba.f:337-355): R5 forests (KODFOR 5xx or ≥ 705) COVINI5(ITYPE), else COVINI6(ITYPE); DF 3 default.
                 s.variant isa Klamath ?
                     (let kf = Int(s.plot.user_forest_code)
                          ((500 <= kf < 600) || kf >= 705) ? _covini(NC_COVINI5, cur_itype(s.plot), 3) :
                                                             _covini(NC_COVINI6, cur_itype(s.plot), 3)
                      end) :
                 s.variant isa WestCascades ? _covini(WC_COVINI6, cur_itype(s.plot), 16) :
                 s.variant isa PacificNorthwest ? _covini(PN_COVINI6, cur_itype(s.plot), 16) :
                 s.variant isa EastCascades ? _covini(EC_COVINI, cur_itype(s.plot), 3) :
                 # SO (so/fmcba.f:608-616): COVINI(ITYPE) when ITYPE > 0 on an R6 forest (600-699, 799), else PP 10.
                 s.variant isa SouthCentralOregon ?
                     (let kf = Int(s.plot.user_forest_code)
                          ((600 <= kf < 700) || kf == 799) ? _covini(SO_COVINI, cur_itype(s.plot), 10) : Int32(10)
                      end) :
                 s.variant isa SoutheastAlaska ? Int32(11) :   # AK: western hemlock at IY(1) (ak/fmcba.f:236-242), else OLDCOVTYP
                 # WS/CA/OC/OP "NO VALID HABITAT" defaults (ws/fmcba.f:509 PP 10; ca/oc fmcba.f:543 7; op/fmcba.f:436 DF
                 # 16 after COVINI6(ITYPE)). OC's COVINI waits on its habtyp ITYPE port.
                 s.variant isa WestSierra ? _covini(WS_COVINI, cur_itype(s.plot), 10) :     # ws/fmcba.f:500-509
                 # CA (ca/fmcba.f:527-543): IFOR ≥ 6 (R6/BLM) COVINI6(ITYPE), else COVINI5(ITYPE); 7 default.
                 s.variant isa CentralCalifornia ?
                     (Int(s.plot.forest_idx) >= 6 ? _covini(CA_COVINI6, cur_itype(s.plot), 7) :
                                                    _covini(CA_COVINI5, cur_itype(s.plot), 7)) :
                 # OC (oc/fmcba.f:529-545): IFOR ≥ 6 (R6/BLM) COVINI6(ITYPE), else COVINI5(ITYPE) (the CA tables, byte-identical); 7 default.
                 s.variant isa OregonCoast ?
                     (Int(s.plot.forest_idx) >= 6 ? _covini(CA_COVINI6, cur_itype(s.plot), 7) :
                                                    _covini(CA_COVINI5, cur_itype(s.plot), 7)) :
                 s.variant isa Olympic ? _covini(OP_COVINI6, cur_itype(s.plot), 16) :
                 # CR (cr/fmcba.f:417-433): COVINI2(ITYPE) on Region-2 forests, COVINI3(ITYPE) on Region 3, else LP 11.
                 s.variant isa CentralRockies ?
                     (Int(s.plot.user_forest_code) ÷ 100 == 2 ? _covini(CR_COVINI2, cur_itype(s.plot), 11) :
                      Int(s.plot.user_forest_code) ÷ 100 == 3 ? _covini(CR_COVINI3, cur_itype(s.plot), 11) :
                      Int32(11)) : Int32(75)
        # CA-FFE top-2 variants (nc:359-360, ws:514-515, ca/oc:548-549): a bare stand carries the ONE cover type,
        # COVCA(1)=COVTYP with weight COVCAWT(1)=1 (COVCA(2)/COVCAWT(2) stay 0 from the FMCBA entry reset). jl kept
        # COVCAWT=(0,0) ⇒ zero live AND initial dead fuel on every bare NC/WS/CA/OC stand. (OP's fmcba.f has no
        # COVCA; its single-COVTYP load equals this one-weight pair.)
        if s.variant isa Klamath || s.variant isa WestSierra || s.variant isa CentralCalifornia ||
           s.variant isa OregonCoast || s.variant isa Olympic
            covca = (Int(covtyp), 0); covcawt = (1f0, 0f0)
        end
    end
    fs.covtyp = covtyp
    if s.variant isa SouthCentralOregon
        fs.percov = covolp(Float32(s.control.cc_coef), totcra)                          # so/fmcba.f CALL COVOLP
    else
        fs.percov = _fm_percov(totcra)
    end
    # SO (FCCS/Ottmar) resolves BOTH the live (herb,shrub) and the 11-class dead pool from one COVRINI→FUELINI
    # lookup keyed by COVTYP, the FMSSTAGE structural stage ISSX (with the PERCOV≥60 SE-open→SE-closed bump),
    # and the logging-history model index (so/fmcba.f:639-726). Computed here (once COVTYP+PERCOV are known);
    # the dead pool is reused by the first-year dead-fuel block below.
    so_ini = nothing
    if s.variant isa SouthCentralOregon
        _cls = Int(structure_class(s; ffe = true).class)               # FMSSTAGE IFMST
        _issx = _cls; _logmod = 1
        if _issx == 0
            _issx = 1; _logmod = 2                          # bare/unclassified ⇒ SI + regenerated logging model
        elseif _issx == 2 && fs.percov >= 60f0
            _issx = 3                                       # SE open → SE closed (Ottmar) when cover ≥ 60%
        end
        so_ini = so_fuel_ini(Int(covtyp), _issx, _logmod)
        fs.flive = (so_ini[1], so_ini[2])
    end
    # Western live fuel now that COVTYP + PERCOV are known (fmcba.f:443-449 / ie:283-289)
    s.variant isa CentralRockies && (fs.flive = cr_live_fuel_loading(Int(covtyp), fs.percov))
    (s.variant isa InlandEmpire || s.variant isa Kootenai) && (fs.flive = ie_live_fuel_loading(Int(covtyp), fs.percov))
    s.variant isa BritishColumbia && (fs.flive = bc_live_fuel_loading(Int(covtyp), fs.percov))   # bc/fmcba.f:265-271
    s.variant isa EasternMontana && (fs.flive = em_live_fuel_loading(Int(covtyp), fs.percov))
    s.variant isa CentralIdaho && (fs.flive = ci_live_fuel_loading(Int(covtyp), fs.percov))
    s.variant isa Teton && (fs.flive = tt_live_fuel_loading(Int(covtyp), fs.percov))
    s.variant isa Utah && (fs.flive = ut_live_fuel_loading(Int(covtyp), fs.percov))
    s.variant isa BlueMountains && (fs.flive = bm_live_fuel_loading(Int(covtyp), fs.percov))
    s.variant isa Klamath && (fs.flive = nc_live_fuel_loading(covca, covcawt, fs.percov))   # top-2 (nc/fmcba.f:369-378)
    s.variant isa WestSierra && (fs.flive = ws_live_fuel_loading(covca, covcawt, fs.percov))  # top-2 (ws/fmcba.f:519-533)
    s.variant isa CentralCalifornia && (fs.flive = ca_live_fuel_loading(covca, covcawt, fs.percov))  # top-2 (ca/fmcba.f)
    s.variant isa OregonCoast && (fs.flive = oc_live_fuel_loading(covca, covcawt, fs.percov))  # top-2 (oc/fmcba.f ORGANON 50-sp)
    s.variant isa Olympic && (fs.flive = op_live_fuel_loading(covca, covcawt, fs.percov))  # top-2 (op/fmcba.f NWO 39-sp)
    s.variant isa WestCascades && (fs.flive = wc_live_fuel_loading(Int(covtyp), fs.percov))  # single COVTYP (wc/fmcba.f:476-480)
    s.variant isa PacificNorthwest && (fs.flive = pn_live_fuel_loading(Int(covtyp), fs.percov))  # single COVTYP (pn/fmcba.f)
    s.variant isa EastCascades && (fs.flive = ec_live_fuel_loading(Int(covtyp), fs.percov))  # single COVTYP (ec/fmcba.f)
    _ak_fm && (fs.flive = ak_live_fuel_loading(Int(covtyp), fs.percov))   # ak/fmcba.f:253-257 FULIVI/FULIVE by COVTYP
    if tr && s.variant isa SouthCentralOregon
        trf(s, "(' IN FMCBA, COVTYP=',I3,' STRCLS=',I3,' PERCOV=',F6.3,' FCC=',I3,' FLIVE=',2F6.3)", covtyp, _issx, fs.percov, so_fcc_model(Int(covtyp), _issx, _logmod), fs.flive...)
    elseif tr && !east
        trf(s, "(' IN FMCBA, COVTYP=',I3,' PERCOV=',F6.2,' FLIVE(1&2)=',2F6.3)", covtyp, fs.percov, fs.flive...)
    end

    # dead fuels: loaded once (first FFE year), distributed into decay classes by the species BA share
    # (fmcba.f:375-393). The "hard" (J=2) column comes from ffe_dead_fuel_loading; the "soft" (J=1) column
    # is 0 by default. FUELINIT (hard) / FUELSOFT (soft) override per-size-class values (STFUEL, fmcba.f:320-371).
    # IDC = each species' decay-rate class (DKRCLS).
    if !fs.fuels_init
        deffuel = s.variant isa Northeast ? ne_dead_fuel_loading(s) :
                  s.variant isa CentralStates ? cs_dead_fuel_loading(coef, Int(s.plot.forest_type)) :
                  _ls_ffe(s.variant) ? ls_dead_fuel_loading(s) :
                  s.variant isa CentralRockies ? cr_dead_fuel_loading(Int(covtyp), fs.percov) :  # FUINIE/FUINII × PERCOV
                  (s.variant isa InlandEmpire || s.variant isa Kootenai) ? ie_dead_fuel_loading(Int(covtyp), fs.percov) :
                  s.variant isa BritishColumbia ? bc_dead_fuel_loading(Int(covtyp), fs.percov) :   # bc/fmcba.f:289-294
                  s.variant isa EasternMontana ? em_dead_fuel_loading(Int(covtyp), fs.percov) :
                  s.variant isa CentralIdaho ? ci_dead_fuel_loading(Int(covtyp), fs.percov) :
                  s.variant isa Teton ? tt_dead_fuel_loading(Int(covtyp), fs.percov) :
                  s.variant isa Utah ? ut_dead_fuel_loading(Int(covtyp), fs.percov) :
                  s.variant isa BlueMountains ? bm_dead_fuel_loading(Int(covtyp), fs.percov) :
                  s.variant isa Klamath ? nc_dead_fuel_loading(covca, covcawt, fs.percov) :  # top-2 (nc/fmcba.f:421-431)
                  s.variant isa WestSierra ? ws_dead_fuel_loading(covca, covcawt, fs.percov) :  # top-2 (ws/fmcba.f:587-597)
                  s.variant isa CentralCalifornia ? ca_dead_fuel_loading(covca, covcawt, fs.percov) :
                  s.variant isa OregonCoast ? oc_dead_fuel_loading(covca, covcawt, fs.percov) :  # top-2 (oc/fmcba.f ORGANON 50-sp)
                  s.variant isa Olympic ? op_dead_fuel_loading(covca, covcawt, fs.percov) :  # top-2 (op/fmcba.f NWO 39-sp)
                  s.variant isa WestCascades ? wc_dead_fuel_loading(Int(covtyp), fs.percov) :  # single COVTYP (wc/fmcba.f:528-533)
                  s.variant isa PacificNorthwest ? pn_dead_fuel_loading(Int(covtyp), fs.percov) :  # single COVTYP (pn/fmcba.f)
                  s.variant isa EastCascades ? ec_dead_fuel_loading(Int(covtyp), fs.percov) :  # single COVTYP (ec/fmcba.f)
                  _ak_fm ? ak_dead_fuel_loading(Int(s.plot.forest_type)) :   # ak/fmcba.f:270-324 FUINI(FTDEADFU(IFORTP))
                  s.variant isa SouthCentralOregon ? Float32[so_ini[3]...] :  # FCCS/Ottmar STFUEL (so/fmcba.f)
                  ffe_dead_fuel_loading(coef, Int(s.plot.forest_type))
        # STFUEL = the forest-type default, then the FUELFOTO / FUELINIT / FUELSOFT activities (fmcba.f photo + user blocks);
        # CWD(1,ISZ,J,IDC) = CWD + ADD (fmcba.f:597-613): the initial load ADDS to whatever the cut phase already
        # booked this year (FMSCUT crown slash, YARDLOSS downed boles — cuts.f precedes FMMAIN), it does not reset.
        sth, sts = fmcba_stfuel(s, deffuel)
        @inbounds for isz in 1:11
            _fmcba_dead_add!(s, isz, sth[isz], sts[isz], tba, totba, covtyp)
        end
        # BM decay-rate habitat adjustment (bm/fmcba.f:333-368): applied ONCE at the first FFE year, and only
        # when the user has not set the decay rates with FuelDcay/FuelMult (fs.params.dkr still empty). Store
        # the adjusted matrix into params.dkr so every subsequent fmcwd! reads it (mirrors the persisted DKR).
        if s.variant isa BlueMountains
            fs.params.dkr = bm_adjusted_dkr(bm_cur_itype(s.plot), _ffe_dkr_current(s, fs), fs.params.setdecay)   # habtyp.f ITYPE (79 if unmatched)
        end
        # CI habitat-moisture DCYMLT on every DKR(I,J) (ci/fmcba.f:407-445; MAPDRY(ICINDX)), once, unless FUELDCAY set it.
        # (jl has no SVSTART FMCBA(IY(1),1) call, whose ISWTCH=1 skips this block and is wiped before the real call, so the
        # ISWTCH≠1 guard holds by construction.) SETDECAY<0 elements only, on the keyword-edited DKR.
        if s.variant isa CentralIdaho
            fs.params.dkr = ci_adjusted_dkr(Int(s.plot.habitat_input), _ffe_dkr_current(s, fs), fs.params.setdecay)
        end
        # NC decay-rate DCYMLT (nc/fmcba.f:395-414): scale the NC base DKR by the Dunning-code/site-index
        # multiplier at the first FFE year (when the user hasn't set FuelDcay ⇒ params.dkr still empty).
        if s.variant isa Klamath
            _ss = Int(s.plot.site_species)
            _si = (1 <= _ss <= length(s.plot.sp_site_index)) ? s.plot.sp_site_index[_ss] : 0f0
            fs.params.dkr = nc_adjusted_dkr(_si, _ffe_dkr_current(s, fs), fs.params.setdecay)
        end
        _udkr = _dkr_unset(s.variant) && size(fs.params.dkr, 1) == 11 ? fs.params.dkr : nothing     # FUELMULT / FUELDCAY
        _dkr_unset(s.variant) && size(fs.params.prduff, 1) == 11 && replace!(x -> x < 0f0 ? 0.02f0 : x, fs.params.prduff)
        # WS / CA first-FFE-year decay rates (ws/fmcba.f:541-581 DCYMLT; ca/fmcba.f:579-745 R5/R6 tables + DCYMLT).
        if s.variant isa WestSierra
            fs.params.dkr = ws_adjusted_dkr(s.plot.sp_site_index, Int(s.plot.site_species), _ffe_dkr_current(s, fs), fs.params.setdecay)
        end
        if s.variant isa CentralCalifornia
            fs.params.dkr = ca_adjusted_dkr(Int(s.plot.user_forest_code), Int(s.plot.habitat_code),
                                            s.plot.sp_site_index, Int(s.plot.site_species); user = _udkr, sd = fs.params.setdecay)
        end
        # OC (oc/fmcba.f:575-737 == ca/fmcba.f): the same first-year decay rates — California forests (KODFOR 500-599) the flat
        # 0.025/0.0125 set, else the Oregon base × DKRADJ(CAHMC(ITYPE),CAWMD(ITYPE),K); KODFOR < 600 then ×DCYMLT (GETDUNN). ITYPE =
        # the habtyp index (`habitat_input`). The fixed mesic CWC221 default (_FM_DKR_OC) over-/under-decayed every other habitat:
        # MEASURED FVSoc_tiered 15148784010497 (CDC321: ITYPE 3, TEMP 2, MOIST 3) 2015 Forest_Down_Dead_Wood 0.454 live vs 0.436 jl.
        if s.variant isa OregonCoast
            fs.params.dkr = ca_adjusted_dkr(Int(s.plot.user_forest_code), cur_itype(s.plot),
                                            s.plot.sp_site_index, Int(s.plot.site_species); user = _udkr, sd = fs.params.setdecay)
        end
        # EC decay-rate habitat adjustment (ec/fmcba.f:457-491): scale the EC base DKR by DKRADJ(TEMP,MOIST,K)
        # at the first FFE year (when the user hasn't set FuelDcay ⇒ params.dkr still empty).
        if s.variant isa EastCascades
            fs.params.dkr = ec_adjusted_dkr(cur_itype(s.plot), _ffe_dkr_current(s, fs), fs.params.setdecay)
        end
        # WC / PN / OP decay-rate habitat adjustment (wc/fmcba.f:488-521; pn,op/fmcba.f:462-495): WCWMC/WCWMD or
        # PNWMC/PNWMD (the FMR6SDCY tables) by ITYPE.
        if s.variant isa WestCascades || s.variant isa PacificNorthwest || s.variant isa Olympic
            _it = cur_itype(s.plot)
            if s.variant isa WestCascades
                _it = clamp(_it, 1, 139); _t = _R6SD_WCWMC[_it]; _m = _R6SD_WCWMD[_it]
            else
                _it = clamp(_it, 1, 75); _t = _R6SD_PNWMC[_it]; _m = _R6SD_PNWMD[_it]
            end
            fs.params.dkr = r6_adjusted_dkr(_ffe_dkr_current(s, fs), _t, _m; sd = fs.params.setdecay,
                                            adj = s.variant isa WestCascades ? _FM_DKRADJ_WC : _FM_DKRADJ_PN)
        end
        # SO decay-rate habitat adjustment (so/fmcba.f:764-836): scale the SO base DKR by DKRADJ(TEMP,MOIST,K)
        # from SOHMC/SOWMD at the first FFE year. The reference stand rides so/habtyp.f's DEFAULT plant
        # association CPS111 = ITYPE 49 (SI 70; same default the SO growth port's SITEAR/SDIDEF ride), giving
        # TEMP=hot/MOIST=dry when the stand names no association.
        if s.variant isa SouthCentralOregon
            _ity = cur_itype(s.plot); _ity <= 0 && (_ity = 49)
            _kf = Int(s.plot.user_forest_code)
            _rates = ((500 <= _kf < 600) || _kf == 701) ? so_california_dkr() : so_adjusted_dkr(_ity)
            fs.params.dkr = _udkr === nothing ? _rates : _dkr_working(_udkr, _rates)
        end
        s.variant isa Union{InlandEmpire,Kootenai,BritishColumbia} && (fs.user.idryb = ie_dry_class(s))
        fs.fuels_init = true
        # First FMMAIN: FMFMOV follows FMCBA's load (X=0 ⇒ SLCHNG=0; OLARGE/OSMALL seeded). With a PILEBURN or FUELMOVE due in
        # this cycle, FMTRET and FMFMOV come between (fmmain.f:139, :158, :162), and the caller seeds from what they leave.
        fs.fmtret_seam_cyc == Int32(s.control.cycle) || fmfmov_slchng!(s)
    end
    return s
end

_covini_ok(tab::AbstractVector, itype::Int) = (1 <= itype <= length(tab)) && tab[itype] != 0

"""
    _fmcba_bare_warns(s) -> Bool

Whether the variant's fmcba.f bare-stand branch (COVTYP = 0 at IY(1)) writes "*** FFE MODEL WARNING: NO INITIAL BASAL
AREA" + `CALL RCDSET (2,.TRUE.)`: unconditionally in AK/CS/LS/NE/SN (ak:236-241, cs:178-183, ls:231-236, ne:192-197,
sn:238-243); only when the habitat lookup leaves COVTYP 0 in BM/CI/CR/EC/TT/UT/WS (COVINI(ITYPE), bm:296-305, ci:377-385,
cr:417-431, ec:422-430, tt:327-335, ut:351-359, ws:500-508), PN/WC/OP (COVINI6, pn/wc/op:427-435|453-461), NC (COVINI5/6 by
KODFOR, nc:337-353) and CA/OC (COVINI5/6 by IFOR, ca/oc:527-542); never in EM/IE/KT/SO/BC (no warning in their fmcba.f).
"""
function _fmcba_bare_warns(s::StandState)::Bool
    v = s.variant; it = cur_itype(s.plot)
    (v isa SoutheastAlaska || v isa CentralStates || v isa Northeast || v isa Southern || _ls_ffe(v)) && return true
    v isa BlueMountains && return !_covini_ok(_BM_COVINI, bm_cur_itype(s.plot))
    v isa CentralIdaho && return !_covini_ok(CI_COVINI, Int(s.plot.habitat_input))
    v isa Teton && return !_covini_ok(TT_COVINI, it)
    v isa Utah && return !_covini_ok(UT_COVINI, it)
    v isa EastCascades && return !_covini_ok(EC_COVINI, it)
    v isa WestSierra && return !_covini_ok(WS_COVINI, it)
    v isa WestCascades && return !_covini_ok(WC_COVINI6, it)
    v isa PacificNorthwest && return !_covini_ok(PN_COVINI6, it)
    v isa Olympic && return !_covini_ok(OP_COVINI6, it)
    if v isa Klamath
        kf = Int(s.plot.user_forest_code)
        return !_covini_ok(((500 <= kf < 600) || kf >= 705) ? NC_COVINI5 : NC_COVINI6, it)
    end
    (v isa CentralCalifornia || v isa OregonCoast) &&
        return !_covini_ok(Int(s.plot.forest_idx) >= 6 ? CA_COVINI6 : CA_COVINI5, it)
    if v isa CentralRockies
        r = Int(s.plot.user_forest_code) ÷ 100
        return r == 2 ? !_covini_ok(CR_COVINI2, it) : r == 3 ? !_covini_ok(CR_COVINI3, it) : true
    end
    return false
end

# fmcba.f bare-stand seral cover: COVINI(ITYPE) when 1 ≤ ITYPE ≤ MXVCODE and nonzero, else the variant default.
@inline _covini(tab::AbstractVector, itype::Int, dflt::Integer)::Int32 =
    ((1 <= itype <= length(tab)) && tab[itype] != 0) ? Int32(tab[itype]) : Int32(dflt)

# bm/fmcba.f DATA COVINI(1:92): the seral cover type (species index) per BM plant association (PCOML order).
const _BM_COVINI = Int32[
    9, 9, 3, 3, 3, 3, 3, 3, 3, 3,  3, 3, 3, 9, 9, 9, 9, 8, 8, 8,  8, 8, 9, 9, 9, 9, 9, 9, 9, 9,
    7, 7, 7, 7, 7, 7, 7, 7, 7, 7,  7, 7, 7, 7, 7, 7, 5, 5,10,10, 10,10,10,10,10,10,10,10,10,10,
   10,10,10,10,10,10,10, 4, 4, 4,  4, 4, 4, 4, 4, 4, 4, 4, 4, 4,  4, 4, 4, 4, 4, 4, 4, 4, 4, 7,
    7, 7]
