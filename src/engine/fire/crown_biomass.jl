# =============================================================================
# fire/crown_biomass.jl — per-tree crown biomass by size class (FFE chunk F2-fn)
#
# Ported from: bin/FVSsn_buildDir/fmcrowe.f (FMCROWE).
#
# Splits a tree's crown into the FFE size classes XV(0:5):
#   XV[0] = foliage
#   XV[1] = 0–0.25"   XV[2] = 0.25–1"   XV[3] = 1–3"   XV[4] = 3–4"+ (incl. bole tip)
#   XV[5] = (unused, 0)
# returned in tons. These feed canopy bulk density / canopy fuels (FMCBA → crown fire).
#
# Method: Jenkins total aboveground biomass → foliage/bark/wood/branch component
# split → allocation into size classes using one of four published proportion forms
# (red oak, shortleaf pine, maple, aspen) chosen by the tree's Lake-States species
# map (ISPMAP → `ls_spi`), realigned by the unmerchantable bole-tip weight (UMBTW).
#
# Dependencies, all already in FVSjl: BRATIO = `bark_ratio` (identical Clark DIB=a+b·D
# + [0.80,0.99] clamp, bar Fort-Bragg-only overrides), HTDBH = `_htdbh_height`,
# FMSVL2 = the SN cubic-volume model via `_R8CLARK_VOL` (`_fm_cuft`), SG = `v2t`,
# P2T = 0.0005 (lb→ton).
# =============================================================================

const _FM_P2T = 0.0005f0           # FMPARM P2T: pounds → tons

# Cumulative bole-tip cone weight (tons) at bark diameter `dbrk`. Hoisted from the per-call `cone`
# closure inside crown_biomass (pillar-2: no per-tree closure allocation). Bit-identical arithmetic —
# same op order, all Float32 (mypi=3.14159f0, _FM_P2T=0.0005f0).
# fmcrowe.f:383-385: TEMPHT = DBRK/2*TAN(ANGLE); TEMP = TEMPHT*DBRK*DBRK*MYPI/12/12/12; UMBTW = SG*TEMP/P2T.
@inline _cone(dbrk::Float32, ang::Float32, sg::Float32, mp::Float32) =
    sg * (dbrk / 2f0 * ftan(ang) * dbrk * dbrk * mp / 12f0 / 12f0 / 12f0) / _FM_P2T

# Same as _cone but the cone is capped at the tree's own bark diameter (td = min(dbrk, d)) — the
# maple/else-branch `conem` closure, hoisted so `angle` is never captured (it was boxed, de-optimizing
# the whole function). Bit-identical arithmetic, all Float32.
@inline _conem(dbrk::Float32, d::Float32, ang::Float32, sg::Float32, mp::Float32) =
    (td = min(dbrk, d); sg * (td / 2f0 * ftan(ang) * td * td * mp / 12f0 / 12f0 / 12f0) / _FM_P2T)

# Standalone total cubic-foot volume of one (species, dbh, height) tree — FMSVL2's
# `TCF` (fmsvol.f), which is just the SN volume model FVSjl uses in compute_volumes!.
# Mirrors the per-tree cubic block of compute_volumes! (volume.jl:337-344).
@inline function _fm_cuft(s::StandState, sp::Integer, d::Float32, h::Float32;
                          merch::Bool = false)::Float32
    s.control.fia_nvb && (r = fiavbc_fmsvol(s, Int(sp), d, h); return merch ? r[2] : r[1])   # FIAVBC: NSVB NATCRS
    s.control.merch_init || init_merch_standards!(s)
    # CS/LS/NE volumes are the R9 Clark ('900CLKE', NATCRS) — the R8 Clark below is SN's (their vol_eq are not R8 codes,
    # so _R8CLARK_VOL returned 0: MEASURED live FVScs 231708010020004 FMCROWE DBHMIN-tree bole VT 2.7 vs jl 0 ⇒ TTOPW
    # 67.37 vs 34.63 ⇒ CROWNW 1-3 / Aboveground_Total_Live 6.21 vs 3.69).
    if _r9_east(s.variant)
        tcf, mcf = r9_natcrs_cuft(s, sp, d, h)
        return merch ? mcf : tcf
    end
    lg = fmsvol_legacy(s, sp, d, h)                       # METHC off NVEL: FMSVOL's CFVOL/OCFVOL (legacy_vol.jl)
    lg === nothing || return merch ? lg[2] : lg[1]
    tcf, mcf = r8_natcrs_cuft(s, Int(sp), d, h)
    return merch ? mcf : tcf                              # FMSVL2's MAX(X,MCF) for SN; TCF is the gross total
end

"""
    r8_natcrs_cuft(s, sp, d, h) -> (TCF, MCF)

The NATCRS call of FFE's FMSVOL/FMSVL2 (fire/base/fmsvol.f:118-123, IT = -1, no top-kill) for SN: R9CLARK on a region-9 forest
(IFOR 14/15 = 905, 908), else R8 Clark. IT <= 0
skips the cubic call's "10 ft of product" rule (fvsvol.f:331-342); the separate board call's own copy (fvsvol.f:488-491, only
when VEQNNB or its standards differ from the sawtimber ones and D >= BFMIND) still zeroes TVOL(4).
"""
function r8_natcrs_cuft(s::StandState, sp::Int, d::Float32, h::Float32)
    (s.plot.forest_idx == 14 || s.plot.forest_idx == 15) && return r9_natcrs_cuft(s, sp, d, h)   # '900CLKE', as compute_volumes_ne!
    (d < 1f0 || h <= 0f0) && return (0f0, 0f0)            # volinit.f:168 DBH<1
    c = s.control; eq = s.species.vol_eq[sp]
    if d >= c.sp_scf_dbhmin[sp]
        prod = "01"; stump = c.sp_scf_stump[sp]; mtopp = c.sp_scf_topd[sp]
    else
        prod = "02"; stump = c.sp_stump_ht[sp]; mtopp = c.sp_top_diam[sp]
    end
    topd = c.sp_top_diam[sp]
    if nvbeq_form(eq)
        v1, v4, v7, _, _ = nvbeq_cf(s, sp, eq, d, h, prod, mtopp, topd, stump, true, 0f0)
    else
        v, _, _ = _R8CLARK_VOL(eq, d, h, mtopp, topd, stump, prod)
        v1 = v[1]; v4 = v[4]; v7 = v[7]
        isempty(c.voleq_cf) || (h = r8_call_h(eq, _natcrs_intfor(s), d, h))        # the board call's H (r8vol.jl TOTHT)
    end
    bfeq = isempty(c.sp_bf_vol_eq) ? eq : c.sp_bf_vol_eq[sp]
    if lv_veqnnb_blank(s, sp)                                      # BFVOLUME's method: the board call has no equation, HT1PRD = 0
        d >= c.sp_bf_dbhmin[sp] && (v4 = 0f0)
    elseif d >= c.sp_bf_dbhmin[sp] && (bfeq != eq || c.sp_bf_dbhmin[sp] != c.sp_scf_dbhmin[sp] ||
                                   c.sp_bf_stump[sp] != c.sp_scf_stump[sp] || c.sp_bf_topd[sp] != c.sp_scf_topd[sp])
        _, bht1, _ = _R8CLARK_VOL(bfeq, d, h, c.sp_bf_topd[sp], topd, c.sp_bf_stump[sp], "01"; spflg = false)
        bht1 < 10f0 && (v4 = 0f0)
    end
    return (max(v1, 0f0), d >= c.sp_dbh_min[sp] ? max(v4 + v7, 0f0) : 0f0)
end

# Jenkins total-aboveground (kg) coefficient pair (b0, b1) selected by the tree's
# Lake-States species index (SPILS) — fmcrowe.f:180-214.
@inline function _fm_totabv_coef(spils::Integer)
    if spils == 17 || (40 <= spils <= 42) || (64 <= spils <= 66)
        (-2.2094f0, 2.3867f0)                         # aspen/alder/cottonwood/willow
    elseif spils == 18 || spils == 19 || spils == 24 || spils == 43 || (49 <= spils <= 52)
        (-1.9123f0, 2.3651f0)                         # soft maple/birch
    elseif spils == 26 || spils == 27 || spils == 28 || (30 <= spils <= 39)
        (-2.0127f0, 2.4342f0)                         # hard maple/oak/hickory/beech
    elseif spils == 10 || spils == 11 || spils == 13 || spils == 14
        (-2.0336f0, 2.2592f0)                         # cedar/larch
    elseif spils == 8 || spils == 12
        (-2.5384f0, 2.4814f0)                         # true fir/hemlock
    elseif 1 <= spils <= 5
        (-2.5356f0, 2.4349f0)                         # pine
    elseif spils == 6 || spils == 7 || spils == 9
        (-2.0773f0, 2.3323f0)                         # spruce
    else                                              # mixed hardwood (15,16,20:23,25,29,44:48,53:63,67,68)
        (-2.4800f0, 2.4835f0)
    end
end

"""
    _fm_dbhmin(s, sp) -> Float32

DBHMIN(KSP), the merch cubic minimum DBH that FMCBIO (Jenkins MBIO) and FMCROWE read: the variant's merch standards once
set (AK carries them in `ak_merch`), else the species table's `:dbh_min` (a stand run without the volume setup).
"""
_fm_dbhmin(s::StandState, sp::Int)::Float32 =
    s.variant isa SoutheastAlaska ? ak_merch_dbhmin(s, sp) :
    # BC: canada/bc/grinit.f:101,142 DBHMIN = 17.5 (PL 12.5) * CMtoIN — inches, as the merch table now holds it
    # (MEASURED FVSbc_instr YSM029-265 simfire 2038 FMDOUT: a 10in aspen FMCROWE took the D≤DBHMIN branch on cm).
    s.variant isa BritishColumbia ? (s.control.merch_init || init_merch_standards!(s); s.control.sp_dbh_min[sp]) :
    (s.control.merch_init && sp <= length(s.control.sp_dbh_min)) ? s.control.sp_dbh_min[sp] :
    Float32(coef_col(s.coef, :dbh_min)[sp])

# Does {v}/fmcrow.f give the species to FMCROWE (the eastern crown equations)? NC and KT send every species to FMCROWW.
function _ffe_uses_fmcrowe(s::StandState, sp::Integer)::Bool
    (s.variant isa Klamath || s.variant isa Kootenai) && return false
    s.variant isa Union{Southern,CentralStates,LakeStates,Northeast,Ontario} && return true
    return (s.variant isa CentralRockies ? _cr_uses_fmcrowe(sp) :
          s.variant isa BritishColumbia ? _bc_uses_fmcrowe(sp) :
          s.variant isa InlandEmpire ? _ie_uses_fmcrowe(sp) :
          s.variant isa EasternMontana ? _em_uses_fmcrowe(sp) :
          s.variant isa CentralIdaho ? _ci_uses_fmcrowe(sp) :
          s.variant isa Teton ? _tt_uses_fmcrowe(sp) :
          s.variant isa Utah ? _ut_uses_fmcrowe(sp) :
          s.variant isa SoutheastAlaska ? _ak_uses_fmcrowe(sp) :
          s.variant isa BlueMountains ? bm_uses_fmcrowe(sp) :
          s.variant isa WestCascades ? wc_uses_fmcrowe(sp) :
          s.variant isa PacificNorthwest ? pn_uses_fmcrowe(sp) :
          s.variant isa CentralCalifornia ? ca_uses_fmcrowe(sp) :
          s.variant isa EastCascades ? ec_uses_fmcrowe(sp) :
          s.variant isa OregonCoast ? oc_uses_fmcrowe(sp) :
          s.variant isa Olympic ? op_uses_fmcrowe(sp) :
          s.variant isa SouthCentralOregon ? so_uses_fmcrowe(sp) : ws_uses_fmcrowe(sp))
end

"""
    crown_biomass(s, sp, d, h, ic) -> NTuple{6,Float32}

Per-tree crown biomass by FFE size class `XV(0:5)` (FMCROWE, fmcrowe.f) for species
`sp` (SN code), DBH `d` (in), height `h` (ft), crown ratio `ic` (percent). Returns
`(foliage, 0–0.25", 0.25–1", 1–3", 3–4"+, 0)`.

The arithmetic is a faithful transcription of fmcrowe.f, including its quirks: the
bole-tip cone/frustum weights are scaled by `SG/P2T` (≈×2000) while the sub-breast-
height cylinder is added as a RAW volume (no `SG/P2T`) — a known FMCROWE
inconsistency — so the returned values are in FFE-internal units, not literal tons.

Crown biomass feeds canopy bulk density, the fuel pools and the carbon reports; the fire and carbon tests compare those
with the reference programs.
"""
function crown_biomass(s::StandState, sp::Integer, d::Float32, h::Float32, ic::Integer;
                       hp::Float32 = -1f0)::NTuple{6,Float32}
    (d == 0f0 || h == 0f0) && return (0f0, 0f0, 0f0, 0f0, 0f0, 0f0)
    coef = s.coef
    # CR (western) crown biomass: conifers use FMCROWW (cr_crownw); only the aspen/oak SPIW {20,21,22,28,38}
    # use the Jenkins FMCROWE path below (fmcrow.f:161-166). HP (height percentile) is self-computed for the
    # groups whose LIVEWT branches on it (caller may override via `hp`).
    # NC (Klamath) uses FMCROWW for ALL species (nc/fmcrow.f — none map to the eastern FMCROWE); its
    # fmcroww.f is byte-identical to CR's, so it routes through cr_crownw with _NC_ISPMAP.
    if (s.variant isa CentralRockies || s.variant isa BlueMountains || s.variant isa Klamath ||
        s.variant isa WestSierra || s.variant isa WestCascades || s.variant isa CentralCalifornia ||
        s.variant isa PacificNorthwest || s.variant isa EastCascades || s.variant isa SouthCentralOregon ||
        s.variant isa OregonCoast || s.variant isa Olympic || s.variant isa InlandEmpire || s.variant isa EasternMontana ||
        s.variant isa Kootenai || s.variant isa CentralIdaho || s.variant isa SoutheastAlaska ||
        s.variant isa Teton || s.variant isa Utah || s.variant isa BritishColumbia) &&
       !_ffe_uses_fmcrowe(s, sp)
        spie = s.variant isa CentralRockies ? _cr_spie(s, sp) :
               s.variant isa InlandEmpire ? _IE_ISPMAP[sp] :
               s.variant isa EasternMontana ? _EM_ISPMAP[sp] :
               s.variant isa Kootenai ? _KT_ISPMAP[sp] :
               s.variant isa BritishColumbia ? _BC_ISPMAP[sp] :
               s.variant isa CentralIdaho ? _CI_ISPMAP[sp] :
               s.variant isa Teton ? _TT_ISPMAP[sp] :
               s.variant isa Utah ? _UT_ISPMAP[sp] :
               s.variant isa SoutheastAlaska ? _AK_ISPMAP[sp] :
               s.variant isa BlueMountains ? _BM_ISPMAP[sp] :
               s.variant isa WestSierra ? WS_ISPMAP[sp] :
               s.variant isa WestCascades ? WC_ISPMAP[sp] :
               s.variant isa PacificNorthwest ? PN_ISPMAP[sp] :
               s.variant isa CentralCalifornia ? CA_ISPMAP[sp] :
               s.variant isa EastCascades ? EC_ISPMAP[sp] :
               s.variant isa OregonCoast ? OC_FFE_ISPMAP[sp] :
               s.variant isa Olympic ? OP_FFE_ISPMAP[sp] :
               s.variant isa SouthCentralOregon ? SO_ISPMAP[sp] : _NC_ISPMAP[sp]
        hh = hp >= 0f0 ? hp : (_cr_crownw_needs_hp(spie) ? cr_hpct_of_height(s, h) : 100f0)
        # SG = the RUNTIME V2T (rescaled /2000 at fmvinit.f:1094); only the Gambel-oak group uses it, as
        # V·SG·2000 = V·raw_V2T. Match the FMCROWE path's `v2t·_FM_P2T` so the ×2000 recovers raw density.
        sg = coef_col(coef, :v2t)[sp] / 2000f0
        return cr_crownw(spie, d, h, 0, ic, hh, sg)
    end
    # FMCROWE's species arg is SPILS = the crown-biomass group. For CR that is ISPMAP(sp) (fmcrow.f:163
    # CALL FMCROWE(SPIE,…), SPIE=ISPMAP), NOT the `ls_spi` column — e.g. aspen sp20 → 41 (Jenkins aspen
    # group), which selects the correct TOTABV + the ≥15 foliage fraction. Using ls_spi[20]=1 gave the
    # <15 hardwood foliage ⇒ ~2.45× too much aspen foliage ⇒ the crt01 litter over-accumulation.
    spils = s.variant isa CentralRockies ? _cr_spie(s, sp) :
            s.variant isa InlandEmpire ? Int(_IE_ISPMAP[sp]) :     # ie/fmcrow.f FMCROWE arg = SPIE = ISPMAP(SPIW)
            s.variant isa EasternMontana ? Int(_EM_ISPMAP[sp]) :   # em/fmcrow.f FMCROWE arg = SPIE = ISPMAP(SPIW)
            s.variant isa CentralIdaho ? Int(_CI_ISPMAP[sp]) :     # ci/fmcrow.f FMCROWE arg = SPIE = ISPMAP(SPIW)
            s.variant isa Teton ? Int(_TT_ISPMAP[sp]) :            # tt/fmcrow.f FMCROWE arg = SPIE = ISPMAP(SPIW)
            s.variant isa Utah ? Int(_UT_ISPMAP[sp]) :             # ut/fmcrow.f FMCROWE arg = SPIE = ISPMAP(SPIW)
            s.variant isa SoutheastAlaska ? Int(_AK_ISPMAP[sp]) :  # ak/fmcrow.f FMCROWE arg = SPIE = ISPMAP(SPIW)
            s.variant isa BlueMountains ? Int(_BM_ISPMAP[sp]) :
            s.variant isa WestSierra ? Int(WS_ISPMAP[sp]) :
            s.variant isa WestCascades ? Int(WC_ISPMAP[sp]) :
            s.variant isa PacificNorthwest ? Int(PN_ISPMAP[sp]) :
            s.variant isa CentralCalifornia ? Int(CA_ISPMAP[sp]) :
            s.variant isa EastCascades ? Int(EC_ISPMAP[sp]) :
            s.variant isa SouthCentralOregon ? Int(SO_ISPMAP[sp]) :
            s.variant isa OregonCoast ? Int(OC_FFE_ISPMAP[sp]) :
            s.variant isa Olympic ? Int(OP_FFE_ISPMAP[sp]) :       # OP FFE 39-sp NWO
            s.variant isa BritishColumbia ? Int(_BC_ISPMAP[sp]) :   # bc/fmcrow.f FMCROWE arg = SPIE = ISPMAP(SPIW)
            Int(coef_col(coef, :ls_spi)[sp])
    sg    = coef_col(coef, :v2t)[sp] / 2000f0   # V2T is rescaled /2000 after init (fmvinit.f:1094);
                                                 # the CSV holds the raw V2T, so apply the /2000 here
    # DBHMIN(SPIYV): the merch cubic min DBH (`_fm_dbhmin`, the same array FMCBIO reads)
    dbhmin = _fm_dbhmin(s, Int(sp))
    ifor  = Int(s.plot.forest_idx)
    cr    = Float32(ic)
    dx, hx = d, h
    # --- Jenkins total aboveground (lb): trees < 1" use the 1" value, scaled back ---
    dd = d < 1f0 ? 1f0 : d
    b0, b1 = _fm_totabv_coef(spils)
    totabv = fexp(b0 + b1 * flog(dd * 2.54f0)) * 2.2046f0
    # foliage / bark / wood component fractions (fmcrowe.f:218-232), × TOTABV
    if spils >= 15
        fol  = fexp(-4.0813f0 + 5.8816f0 / (dd * 2.54f0)) * totabv
        bark = fexp(-2.0129f0 - 1.6805f0 / (dd * 2.54f0)) * totabv
        wood = fexp(-0.3065f0 - 5.4240f0 / (dd * 2.54f0)) * totabv
    else
        fol  = fexp(-2.9584f0 + 4.4766f0 / (dd * 2.54f0)) * totabv
        bark = fexp(-2.0980f0 - 1.1432f0 / (dd * 2.54f0)) * totabv
        wood = fexp(-0.3737f0 - 1.8055f0 / (dd * 2.54f0)) * totabv
    end
    branch = totabv - (fol + bark + wood)
    if dx < 1f0                                       # small-tree linear scaling
        fol *= dx; branch *= dx                       # (bark/wood/totabv also scaled in Fortran;
    end                                               #  only fol/branch are used downstream)
    branch < 0f0 && (branch = 0f0)
    ttopw = branch; bole = 0f0
    tre = dbg_any(s) && _tr_crowe(s)
    trw = tre && _tr_crowe_own(s)                 # its own lines; `tre` alone: only the volume routine's
    trw && (trl(s, "ABOUT TO CALC TOTABV"); trl(s, "D = ", d, "H = ", h, "TTOPW = ", ttopw))     # fmcrowe.f:170, :253
    # --- small unmerch trees (D < DBHMIN): add the whole-bole weight (FMSVL2) — eastern builds only ---
    # fmcrowe.f:263-266 gates this on VARACD ∈ {SN,LS,NE,CS,ON}; a western tree under DBHMIN keeps TTOPW = BRANCH.
    # (MEASURED FVSem_g16 684750664126144 2018 aspen 5.9"×31' under DBHMIN 7: TTOPW 53.1106 live, 55.7291 with the
    # bole added ⇒ CROWNW(1) 3.5944 vs 4.1940.)
    east = variant_code(s.variant) in ("SN", "LS", "NE", "CS", "ON")
    if east && dx < dbhmin
        dmin = dbhmin
        # TT/UT define no htdbh curve — they use their own Wykoff HT-DBH H=exp(AX+HT2/(D+1))+4.5 (AX=HT1
        # uncalibrated, HT2 = TT :wykoff_ht2 / UT :ht2; cratet.f CASE DEFAULT). Others use the shared htdbh.
        hmin = s.variant isa Teton ? (fexp(coef.species[:ht1][sp] + coef.species[:wykoff_ht2][sp] / (dmin + 1f0)) + 4.5f0) :
               s.variant isa Utah  ? (fexp(coef.species[:ht1][sp] + coef.species[:ht2][sp] / (dmin + 1f0)) + 4.5f0) :
               s.variant isa CentralCalifornia ? ca_htdbh_height(Int(sp), dmin) :   # CA Curtis-Arney (ca/htdbh.f); CA has no shared htdbh_p2
               s.variant isa WestSierra ? ws_htdbh_height(0, Int(sp), dmin) :        # WS Curtis-Arney (ws/htdbh.f MODE=0)
               s.variant isa WestCascades ? wc_htdbh_height(_wc_htdbh_ifor(Int(s.plot.forest_idx)), Int(sp), dmin) :  # WC forest-dependent (wc/htdbh.f)
               s.variant isa SouthCentralOregon ? so_htdbh_height(Int(s.plot.forest_idx), Int(sp), dmin) :  # SO forest-fanned Curtis (so/htdbh.f)
               (s.variant isa OregonCoast || s.variant isa Olympic) ? oc_htdbh_height(Int(sp), dmin) :  # OC/OP Curtis-Arney (oc/htdbh.f MODE=0)
               # ak/htdbh.f is byte-identical to pn/htdbh.f (a PN copy indexed by the AK species number) —
               # FMCROWE's HTDBH(IFOR,SPIYV,DMIN,HMIN,0) is its only caller.
               s.variant isa SoutheastAlaska ? pn_htdbh_height(_pn_htdbh_ifor(ifor), Int(sp), dmin) :
               s.variant isa Ontario ? _on_htdbh_height(Int(sp), dmin) :          # canada/on/htdbh.f MODE=0
               _htdbh_height(coef.species, sp, dmin, ifor; isne = s.variant isa Northeast)
        s.variant isa Union{Southern,CentralStates,LakeStates,Northeast,Ontario} && dbg_htdbh_fire(s, sp, dmin)   # fmcrowe.f:270
        # FVS uses FMSVL2 = MAX(X, MCF) (merch cubic with the tiny-tree cone floor X=0.005454154·H), NOT
        # the gross cuft — gross over-counted the small-tree bole → crown size-2 over (sp33 d1.5-2.2 1.5-2×).
        # ON: fire/base/fmsvol.f's VARACD test leaves 'ON' on the MAX(X,TCF) branch (LMERCH=.FALSE.), TCF = OCFVOL.
        vt  = max(_fm_xfloor(s, sp, dmin, hmin), s.variant isa Ontario ? on_fmsvol(s, Int(sp), dmin, hmin)[1] :
                                        _fm_cuft(s, sp, dmin, hmin; merch = true))
        vt1 = 0.0015f0 * dx * dx * hx                 # cone vol of the actual tree
        vt2 = 0.0015f0 * dmin * dmin * hmin           # cone vol of the DBHMIN tree
        vt  = (vt / vt2) * vt1
        tre && _tr_fmsvol(s, Int(sp), dmin, hmin; dead = false, own = trw)
        bole = sg * vt / _FM_P2T
        ttopw += bole
    end
    if trw                                            # fmcrowe.f:289, :308, :309, :362
        trl(s, "D = ", d, "H = ", h, "FOL = ", fol, "DBHMIN= ", dbhmin, "TTOPW = ", ttopw, " TEMP = ", bole)
        trl(s, "ABOUT TO CALC PROPORTIONS"); trl(s, "SPILS = ", Int(spils), "SPIYV= ", Int(sp), "D = ", d, "C = ", cr); trl(s, "ABOUT TO CALC BOLE TIP")
    end
    mypi = 3.14159f0
    # --- size-class proportions: P1/P2/P3 (or maple F1..F4), fmcrowe.f:320-352 ---
    p1 = p2 = p3 = 0f0; f1 = f2 = f3 = f4 = 0f0
    is_maple = spils == 18 || spils == 19 || spils == 26 || spils == 27 || (49 <= spils <= 52)
    if 30 <= spils <= 39                              # red oak / hickory
        p1 =  6.4735f0 * fpow(d, -1.1313f0) * fpow(cr, -0.5777f0)
        p2 = 36.8351f0 * fpow(d, -0.9345f0) * fpow(cr, -0.7014f0)
        p3 = 28.2916f0 * fpow(d, -0.8658f0) * fpow(cr, -0.4084f0)
    elseif 1 <= spils <= 14                           # conifers (shortleaf pine form)
        p1 = 3.525f0 * fpow(d, -0.778f0) * fpow(cr, -0.412f0)
        p2 = 5.989f0 * fpow(d, -0.565f0) * fpow(cr, -0.346f0)
        p3 = 8.585f0 * fpow(d, -0.517f0) * fpow(cr, -0.223f0)
        d <= 1.5f0 && (p1 = 0.5f0); d <= 1.5f0 && (p2 = 1f0)
        (d <= 10.5f0 || cr <= 35f0) && (p3 = 1f0)
    elseif is_maple
        f1 = 1f0 / (4.6762f0 + 0.1091f0 * fpow(d, 2.0390f0))
        f2 = 1f0 / (3.3212f0 + 0.0777f0 * fpow(d, 2.0496f0))
        f3 = 1f0 / (0.9341f0 + 0.0158f0 * fpow(d, 2.1627f0))
        f4 = 1f0 / (0.8625f0 + 0.0093f0 * fpow(d, 1.7070f0))
        d < 1.9f0 && (f3 = 1f0); d < 4.8f0 && (f4 = 1f0)
    else                                              # aspen (everything else)
        p1 = 1.856f0 * fpow(d * 2.54f0, -0.773f0)
        p2 = 5.317f0 * fpow(d * 2.54f0, -0.718f0)
        p3 = 1.793f0 * fpow(d * 2.54f0, -0.185f0)
    end
    # --- unmerchantable bole-tip weight by size class (UMBTW) + the missing piece (LILPCE) ---
    # u1=0–.25", u2=0–1", u3=0–3", u4=0–4" (cumulative cone/cylinder weight, tons)
    u1 = u2 = u3 = u4 = 0f0
    lilpce = 0f0
    bark_r = s.variant isa CentralRockies ? cr_bratio(coef.species, Int(sp), d, Int(s.plot.model_type)) :
             s.variant isa InlandEmpire ? ie_bratio(Int(sp), d) :
             s.variant isa CentralIdaho ? ci_bratio(coef.species, Int(sp), d) :  # CI per-species bark branches
             s.variant isa BlueMountains ? bm_bratio(coef.species, Int(sp), d) :  # BM POWER bark (bm/bratio.f)
             s.variant isa WestSierra ? ws_bratio(coef.species, Int(sp), d) :  # WS POWER/reciprocal bark (ws/bratio.f)
             s.variant isa CentralCalifornia ? wc_bratio(coef.species[:bark1][Int(sp)], coef.species[:bark2][Int(sp)], Int(coef.species[:bark_imap][Int(sp)]), d) :  # CA bark (ca/bratio.f, shared wc_bratio 3-method)
             s.variant isa WestCascades ? wc_bratio(coef.species[:bark1][Int(sp)], coef.species[:bark2][Int(sp)], Int(coef.species[:bark_imap][Int(sp)]), d) :  # WC bark (wc/bratio.f POWER/linear)
             s.variant isa PacificNorthwest ? wc_bratio(coef.species[:bark1][Int(sp)], coef.species[:bark2][Int(sp)], Int(coef.species[:bark_imap][Int(sp)]), d) :  # PN bark (pn/bratio.f, shared wc_bratio)
             s.variant isa SouthCentralOregon ? so_bratio(coef.species, Int(sp), d) :  # SO bark (so/bratio.f 3-path)
             s.variant isa OregonCoast ? oc_bratio(Int(sp), d) :  # OC ORGANON bark (oc/dgdriv.f BRATIO, clamp [0.80,0.99])
             s.variant isa Olympic ? op_bratio(Int(sp), d) :      # OP ORGANON bark (op/dgdriv.f BRATIO)
             s.variant isa EastCascades ? variant_bratio(s, Int(sp), d) :   # EC bark (ec/bratio.f = the wc 3-method form)


             s.variant isa EasternMontana ? em_bratio(Int(sp), d) :                  # em/bratio.f
             s.variant isa SoutheastAlaska ? ak_bratio(Int(sp), d) :                 # ak/bratio.f
             s.variant isa Kootenai ? KT_BKRAT[Int(sp)] :                            # kt/bratio.f BKRAT(IS)
             s.variant isa BritishColumbia ? bc_bratio(Int(sp)) :                    # canada/bc/bratio.f (IMAP 2: BARK1)
             s.variant isa Ontario ? on_bratio(Int(sp), d, h) :                      # canada/on/bratio.f BRATIO(SPIYV,D,H)
             (s.variant isa Teton || s.variant isa Utah) ?
                 bark_ratio(s.calib.bark_a, s.calib.bark_b, Int(sp), d) :  # KT/EM/TT/UT calib bark
             # fmcrowe.f:365/407 BRATIO(SPIYV,D,H) = the variant's bratio.f — for SN that includes the Fort Bragg
             # (IFOR=20) LL/LP/SA/SP/PD equations (sn/bratio.f:106-118) held in the per-stand calib bark, NOT the raw
             # species columns. MEASURED FVSsn_up 161526522010854 (IFOR 20) LP 9.5"×52' CR35: CROWNW(1..4) 8.6935/
             # 21.7703/39.4319/11.5556 live vs 8.6494/21.6577/39.1731/11.4131 ⇒ LILPCE 7.59 vs 7.03 ⇒ the litter
             # pool → fuel-model weights → SIMFIRE flame → Regelbrugge kill (TCuFt ±1 at 1998).
             east ? variant_bratio(s, Int(sp), d, h) :
                                             bark_ratio(coef, sp, d)
    dobf = 4f0 / bark_r
    if d > dobf && d > dbhmin
        htf = 4.5f0 + (h - 4.5f0) / d * (d - dobf)
        u4 = (h - htf) > 0f0 ? sg * ((h - htf) * 4f0 * 4f0 * mypi / 12f0 / 12f0 / 12f0) / _FM_P2T : 0f0
        angle = fatan((h - htf) / 2f0)
        u1 = _cone(0.25f0, angle, sg, mypi); u2 = _cone(1f0, angle, sg, mypi); u3 = _cone(3f0, angle, sg, mypi)
        dib = 4f0 * bark_r
        htlp = 4.5f0 + (h - 4.5f0) / d * (d - 4f0)
        # fmcrowe.f:396-410: the LILPCE correction is eastern-only too (SN/LS/NE/CS/ON); elsewhere it stays 0
        lilpce = !east ? 0f0 : (htlp - htf) > 0f0 ?
            (mypi * (htlp - htf) / 12f0 / 12f0 / 12f0 * (4f0 * 4f0 + 4f0 * dib + dib * dib)) * sg / _FM_P2T : 0f0
        lilpce < 0f0 && (lilpce = 0f0)
        u4 -= lilpce
    else
        if h > 4.5f0
            u4 = sg * ((h - 4.5f0) * d * d * mypi / 12f0 / 12f0 / 12f0) / _FM_P2T
            angle = fatan((h - 4.5f0) / (d / 2f0))
            u1 = _conem(0.25f0, d, angle, sg, mypi)   # j=1 always
            d > 0.25f0 && (u2 = _conem(1f0, d, angle, sg, mypi))   # j>1 only if d > DBRK(j-1)
            d > 1f0    && (u3 = _conem(3f0, d, angle, sg, mypi))
        end
        temp = mypi * d * d / 4f0 / 12f0 / 12f0 * min(4.5f0, h)   # cylinder below 4.5 ft
        k = d <= 0.25f0 ? 1 : d <= 1f0 ? 2 : d <= 3f0 ? 3 : 4
        k <= 1 && (u1 += temp); k <= 2 && (u2 += temp); k <= 3 && (u3 += temp); u4 += temp
    end
    # --- clamps (fmcrowe.f:464-492) ---
    ttopw < 0f0 && (ttopw = 0f0); lilpce < 0f0 && (lilpce = 0f0); fol < 0f0 && (fol = 0f0)
    p1 = clamp(p1, 0f0, 1f0); p2 = clamp(p2, 0f0, 1f0); p3 = clamp(p3, 0f0, 1f0)
    p2 < p1 && (p2 = p1); p3 < p2 && (p3 = p2)
    f1 = clamp(f1, 0f0, 1f0); f2 = clamp(f2, 0f0, 1f0); f3 = clamp(f3, 0f0, 1f0); f4 = clamp(f4, 0f0, 1f0)
    f2 < f1 && (f2 = f1); f3 < f2 && (f3 = f2); f4 < f3 && (f4 = f3)
    u1 < 0f0 && (u1 = 0f0); u2 < 0f0 && (u2 = 0f0); u3 < 0f0 && (u3 = 0f0); u4 < 0f0 && (u4 = 0f0)
    u2 < u1 && (u2 = u1); u3 < u2 && (u3 = u2); u4 < u3 && (u4 = u3)
    # --- assemble XV by species form (fmcrowe.f:499-552) ---
    xv0 = fol; xv5 = 0f0
    if is_maple
        ttopw < u4 && (ttopw = u4); ttopw += fol
        body = ttopw - u4
        xv1 = body * (f2 - f1) + u1
        xv2 = body * (f3 - f2) + (u2 - u1)
        xv3 = body * (f4 - f3) + (u3 - u2)
        xv4 = body * (1f0 - f4) + (u4 - u3)
    elseif 1 <= spils <= 14
        ttopw < u4 && (ttopw = u4)
        body = ttopw - u4
        xv1 = body * p1 + u1
        xv2 = body * (p2 - p1) + (u2 - u1)
        xv3 = body * (p3 - p2) + (u3 - u2)
        xv4 = body * (1f0 - p3) + (u4 - u3)
    elseif 30 <= spils <= 39
        ttopw < (u4 - u2) && (ttopw = u4 - u2)
        body = ttopw - u4 + u2
        xv1 = body * p1
        xv2 = body * (p2 - p1)
        xv3 = body * (p3 - p2) + (u3 - u2)
        xv4 = body * (1f0 - p3) + (u4 - u3)
    else                                              # aspen
        ttopw < (u4 - u1) && (ttopw = u4 - u1)
        body = ttopw - u4 + u1
        xv1 = body * p1
        xv2 = body * (p2 - p1) + (u2 - u1)
        xv3 = body * (p3 - p2) + (u3 - u2)
        xv4 = body * (1f0 - p3) + (u4 - u3)
    end
    (d > dobf && d > dbhmin) && (xv4 += lilpce)       # add the LILPCE back for large trees
    return (xv0, xv1, xv2, xv3, xv4, xv5)
end


"""
    _ffe_crownw(s, i, sp, d, h, ic) -> NTuple{6,Float32}

CROWNW(I,0:5) of record `i` as FFE holds it: once FMCROW has run (`ffe_fmcrow!`, fs.fmcrow_on), the array it filled at
this cycle's FMSDIT — per-record PCTILE height percentile, the GROW freeze of a fire-scorched survivor — carried with the
record through TRIPLE/TREDEL; before that (or on a stand driven without the report loop) `crown_biomass(s, sp, d, h, ic)`.
"""
@inline function _ffe_crownw(s::StandState, i::Integer, sp::Integer, d::Float32, h::Float32, ic::Integer)
    t = s.trees; fs = s.fire
    if fs !== nothing && fs.fmcrow_on && 1 <= i <= size(t.ffe_crownw, 2)
        return ntuple(k -> t.ffe_crownw[k, i], 6)
    end
    return crown_biomass(s, sp, d, h, ic)
end

"""
    ffe_fmcrow!(s)

FMCROW at FMSDIT ({variant}/fmcrow.f; every build has the same GROW/PCTILE skeleton): RDPSRT(ITRN,HT,HPOINT,.TRUE.) +
PCTILE(ITRN,HPOINT,PROB,HPCT) give each record its height percentile — equal heights get DIFFERENT percentiles by their
place in the sort, where the height-threshold form gave them all the top one (akffe 2013 YC rec 16: CROWNW(0) 9.27 live
vs 15.45) — then, per record, GROW=GROW+1 while < 1 and CROWNW(I,0:5) = FMCROWE/FMCROWW(D, HT, ICR, HPCT) unless GROW is
still < 1 (a fire-scorched survivor keeps its reduced crown, fmeff.f:494-509, fmcrow.f:126-127). The eastern builds
(CS/LS/NE/ON/SN) compute no HPCT; their crown equations ignore `hp`.
"""
function ffe_fmcrow!(s::StandState)
    fs = s.fire; (fs === nothing || !fs.active) && return s
    fs.fmcrow_on = true
    # cr/fmcrow.f:106 runs ahead of `IF (ITRN.EQ.0) RETURN` (fmcrow.f:115): an empty Black Hills stand still sets ISPMAP(13)=25
    s.variant isa CentralRockies && _cr_fmcrow_latch!(s)
    t = s.trees; n = t.n
    tr = dbg_any(s) && _tr_fmcrow_head(s)
    n == 0 && return s
    ord = Vector{Int32}(undef, n)
    _rdpsrt!(view(t.height, 1:n), ord)                                  # HPOINT: HT descending, identity-seeded
    hpct = zeros(Float32, n)
    if n == 1
        hpct[1] = 100f0
    else
        hpct[Int(ord[n])] = t.tpa[Int(ord[n])]
        @inbounds for k in (n - 1):-1:1
            hpct[Int(ord[k])] = hpct[Int(ord[k + 1])] + t.tpa[Int(ord[k])]
        end
        i1 = Int(ord[1]); tot = hpct[i1]; hpct[i1] = tot / 100f0
        if tot > 0f0
            p1 = hpct[i1]
            @inbounds for k in 2:n; ii = Int(ord[k]); hpct[ii] = hpct[ii] / p1; end
            hpct[i1] = 100f0
        end
    end
    @inbounds for i in 1:n
        t.ffe_grow[i] < 1 && (t.ffe_grow[i] += Int32(1))
        t.ffe_grow[i] < 1 && continue
        xv = tr ? _tr_fmcrow(s, i, hpct[i]) : crown_biomass(s, Int(t.species[i]), t.dbh[i], t.height[i], Int(t.crown_pct[i]); hp = hpct[i])
        for k in 1:6; t.ffe_crownw[k, i] = xv[k]; end
    end
    return s
end
