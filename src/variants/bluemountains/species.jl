# =============================================================================
# species.jl (bluemountains) — BM species block-data init (bm/blkdat.f + bm/grinit.f)
#
# Copies the 18 BM species codes into the stand, sets the default tree format, 10-yr cycle,
# seeds both RNG streams (55329). BM grinit: LZEIDE=.FALSE. (Stage SDI), DGSD=1.5, FINT=10,
# LHTDRG default .TRUE.. BM-specific coefficients land in their own chunks (data/bluemountains/).
# =============================================================================

const BM_RNG_SEED = 55329.0f0   # bm/blkdat.f:187 DATA S0/55329D0/,SS/55329./

function init_blockdata!(s::StandState, v::BlueMountains)
    sd = s.species
    alpha = s.coef.code_alpha; fia = s.coef.code_fia; plants = s.coef.code_plants
    @inbounds for i in 1:nspecies(v)
        sd.alpha[i]  = alpha[i]
        sd.fia[i]    = fia[i]
        sd.plants[i] = plants[i]
        code = rstrip(alpha[i])
        sd.class_codes[i, 1] = code * "1"
        sd.class_codes[i, 2] = code * "2"
        sd.class_codes[i, 3] = code * "3"
        sd.code2[i] = String(rstrip(first(sd.class_codes[i, 1], 2)))
    end
    hab = s.coef.valid_habitat
    copyto!(s.plot.valid_habitat, 1, hab, 1, min(length(hab), length(s.plot.valid_habitat)))

    s.control.tree_format = DEFAULT_TREE_FORMAT
    s.control.year = 10.0f0            # BM YR default cycle length (bm FINT=10)
    s.control.growth_fint = 10.0f0     # BM FINT default = 10 (bm/grinit.f:203)
    s.control.zeide_sdi = false        # BM uses STAGE SDI (bm/grinit.f:157 LZEIDE=.FALSE.) — like EM/KT
    s.rng.s0 = Float64(BM_RNG_SEED); s.rng.ss = BM_RNG_SEED
    # bm/grinit.f:129,151-154 — LHTDRG default .FALSE.; .TRUE. only for WJ(6)/WB(11)/LM(12)/AS(15). With every
    # species .TRUE. the cratet dub fit a Wykoff AA for the conifers and used it, instead of the inventory
    # HTDBH Curtis-Arney curve FVS uses (bmt01 LP D8.5 missing height: jl 58.67 vs live 62.54).
    fill!(s.control.ht_drag_sp, false)
    s.control.ht_drag_sp[1:length(BM_LHTDRG)] .= BM_LHTDRG
    s.control.dg_sd = 1.5f0            # DGSD default (bm/grinit.f:200) — NOTE 1.5 not 2.0
    # bm/grinit.f DGSD=1.5 is the SINGLE FVS DGSD — it bounds BOTH the small-tree regent random
    # effect (dg_sd, above) AND the large-tree DGSCOR serial-correlation reject/clamp
    # (dg_stddev_bound, read by dgscor!/OLDRN-clamp/mortality). #140 root: dg_stddev_bound was left at
    # the SN default 2.0, so BM's OLDRN clamp (±DGSD·σ) and dgscor reject bound were too loose →
    # desynced the per-tree BACHLO stream → biased the DGSCOR DG realization → self-thin under-kill.
    s.control.dg_stddev_bound = 1.5f0  # bm/grinit.f:200 DGSD=1.5 (was 2.0 default) — #140 fix
    return s
end

load_species_coefficients!(s::StandState, v::BlueMountains) = init_blockdata!(s, v)

# Species crosswalk (SPCTRN, vie/spctrn.f: shared western ASPT, BM column selected by VARACD). The target lands in
# col 4 of the 7-col CSV; data/bluemountains/species_translation.csv is the full 442-row ASPT column for BM (vie/spctrn.f SELECT CASE(VARACD)), regenerated from the oracle
# source and audited in dbfe6bb1 — regression asserts in test/unit/test_species.jl.
spctrn_column(::BlueMountains) = 4

# Catch-all for a code absent from the crosswalk: BM SPTRN default ISPC1=MAXSP=18 (OH).
other_species(::BlueMountains) = Int32(18)

# BM VOLEQDEF (bm VEQNNC, dumped from live bmt01_growth.out, forest 614 Umatilla): main conifers =
# FW2W (Flewelling FW2, volume-FIA remapped ≠ species-FIA); WP/MH/WJ/WB/LM/PY/YC/AS/CW/OS/OH = 616BEHW
# (region-6 Behre — minor species, not in bmt01, DEFERRED). Species order WP..OH.
const BM_VOL_EQ = String[
    "616BEHW119", "I13FW2W202", "I13FW2W017", "I13FW2W017", "616BEHW264", "616BEHW064",
    "I00FW2W108", "I00FW2W093", "I00FW2W019", "I13FW2W122", "616BEHW101", "616BEHW113",
    "616BEHW231", "616BEHW042", "616BEHW746", "616BEHW747", "616BEHW299", "616BEHW998"]
