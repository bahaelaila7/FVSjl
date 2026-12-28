# =============================================================================
# coefficients.jl (core) — variant-agnostic coefficient container + CSV loader
#
# All species coefficients are loaded from human-readable CSVs (one directory per
# variant) instead of being baked into source — compact code, reviewable data, and
# a new variant is just a new data directory (requirement #10). One-time parse at
# startup, cached per variant (see each variant's `coefficients(::Variant)`).
#
# `species[:descriptive_name]` is a per-species column keyed by its CSV header, so a
# new coefficient is just a new CSV column — no struct edits.
# =============================================================================

"""
    CrownWidthEq

One crown-width equation: a `family` (`:bechtold`/`:bragg`/`:ek`/`:smith`) plus its
coefficients. Evaluated by `crown_width` (engine/crown_width.jl). Data-only here.
"""
struct CrownWidthEq
    family::Symbol
    a::Float32; b::Float32; c::Float32     # intercept, D coef, D²(or Smith D_cm²) coef
    cr_coef::Float32; hi_coef::Float32     # crown-ratio and Hopkins-index coefs (bechtold)
    power::Float32                         # D exponent (bragg/ek)
    dbh_cap::Float32                       # D cap before the quadratic (bechtold)
    max_cw::Float32                        # upper clamp (0 ⇒ none)
end

"""
    SpeciesCoefficients

Loaded reference data for one variant: every numeric per-species column (keyed by
its descriptive CSV header) plus the structural lookup tables. Immutable, shared
across stands/threads.
"""
struct SpeciesCoefficients
    species::Dict{Symbol,Vector{Float32}}        # numeric per-species columns
    code_alpha::Vector{String}
    code_fia::Vector{String}
    code_plants::Vector{String}
    translation::Vector{NTuple{7,String}}        # alpha,fia,plants,cs,ls,ne,sn crosswalk
    site_species_index::Vector{Int32}            # ISNSIS
    site_master_group::Vector{Int32}             # ISNGRP
    master_group_rep::Vector{Int32}              # MGSISP
    forest_location::Dict{Int,NTuple{3,Float32}} # forest → (lat, long, elev)
    valid_habitat::Vector{Int32}
    crown_species::Dict{String,Tuple{String,String}} # 2-char code → (eqn_default, eqn_open)
    crown_eqs::Dict{String,CrownWidthEq}             # equation number → coefficients
    fia_group::Dict{Int,Int}                         # FIA code → ITG stocking group (TAB3 col1)
    fia_stock_eq::Dict{Int,Int}                      # FIA code → stocking-equation index (TAB3 col2)
    stock_b0::Vector{Float32}                        # 36 stocking-equation intercepts (TAB2)
    stock_b1::Vector{Float32}                        # 36 stocking-equation exponents  (TAB2)
    forest_type_codes::Vector{Int32}                 # valid FIA forest-type codes (FTYPE)
    ffe_fuel_dead::Matrix{Float32}                   # FFE dead surface fuels [9 forest types × 11 size classes] (FUINI)
    ffe_fuel_live::Matrix{Float32}                   # FFE live herb/shrub fuels [4 live types × 2] (FULIV)
    ffe_fuel_models::Matrix{Float32}                 # standard fire-behavior fuel models [13 models × params] (fminit.f)
end

"Per-species coefficient column by its descriptive name."
@inline coef_col(c::SpeciesCoefficients, name::Symbol) = c.species[name]

function _read_csv(path::AbstractString)
    lines = readlines(path)
    header = Symbol.(strip.(split(lines[1], ',')))
    rows = [String.(strip.(split(l, ','))) for l in @view(lines[2:end]) if !isempty(strip(l))]
    return header, rows
end

"""
    load_species_coefficients(datadir) -> SpeciesCoefficients

Read a variant's CSV files from `datadir`. Every non-code column of
`species_coefficients.csv` becomes a per-species Float32 vector keyed by its header.
"""
function load_species_coefficients(datadir::Union{DataDir,AbstractString})
    hdr, rows = _read_csv(joinpath(datadir, "species_coefficients.csv"))
    nsp = length(rows)
    ci = Dict(h => i for (i, h) in enumerate(hdr))
    alpha  = [rpad(rows[i][ci[:code_alpha]], 4)  for i in 1:nsp]
    fia    = [rows[i][ci[:code_fia]]              for i in 1:nsp]
    plants = [rpad(rows[i][ci[:code_plants]], 6) for i in 1:nsp]
    codecols = (:species_index, :code_alpha, :code_fia, :code_plants)
    species = Dict{Symbol,Vector{Float32}}()
    for (j, h) in enumerate(hdr)
        h in codecols && continue
        species[h] = Float32[parse(Float32, rows[i][j]) for i in 1:nsp]
    end

    _, trows = _read_csv(joinpath(datadir, "species_translation.csv"))
    translation = NTuple{7,String}[(r[1], r[2], r[3], r[4], r[5], r[6], r[7]) for r in trows]

    # A variant under incremental port may not have every CSV yet: optional reads return empty (the
    # corresponding subsystem just isn't usable until its data lands). A fully-ported variant (SN) has
    # all files present, so this is behavior-identical there.
    _opt(name) = isfile(joinpath(datadir, name)) ? _read_csv(joinpath(datadir, name)) : (Symbol[], Vector{String}[])

    _, ss = _opt("site_species.csv")
    site_idx = Int32[parse(Int32, r[1]) for r in ss]
    site_grp = Int32[parse(Int32, r[2]) for r in ss]
    _, mg = _opt("site_master_group.csv")
    grp_rep = Int32[parse(Int32, r[2]) for r in mg]

    _, fl = _opt("forest_locations.csv")
    forests = Dict{Int,NTuple{3,Float32}}(
        parse(Int, r[1]) => (parse(Float32, r[2]), parse(Float32, r[3]), parse(Float32, r[4]))
        for r in fl)

    _, hc = _opt("valid_habitat_codes.csv")
    habitat = zeros(Int32, 122)
    for (k, r) in enumerate(hc); k <= 122 && (habitat[k] = parse(Int32, r[1])); end

    _, cws = _opt("crown_width_species.csv")
    crown_species = Dict{String,Tuple{String,String}}(r[1] => (r[2], r[3]) for r in cws)
    ceh, cwe = _opt("crown_width_equations.csv")
    cidx = Dict(h => i for (i, h) in enumerate(ceh))
    g(r, name) = parse(Float32, r[cidx[name]])
    crown_eqs = Dict{String,CrownWidthEq}(
        r[cidx[:equation]] => CrownWidthEq(Symbol(r[cidx[:family]]),
            g(r, :a), g(r, :b), g(r, :c), g(r, :cr_coef), g(r, :hi_coef),
            g(r, :power), g(r, :dbh_cap), g(r, :max_cw))
        for r in cwe)

    _, sc = _opt("stocking_coeffs.csv")
    stock_b0 = zeros(Float32, 36); stock_b1 = zeros(Float32, 36)
    for r in sc; e = parse(Int, r[1]); stock_b0[e] = parse(Float32, r[2]); stock_b1[e] = parse(Float32, r[3]); end
    _, fm = _opt("fia_stocking_map.csv")
    fia_group = Dict{Int,Int}(parse(Int, r[1]) => parse(Int, r[2]) for r in fm)
    fia_stock_eq = Dict{Int,Int}(parse(Int, r[1]) => parse(Int, r[3]) for r in fm)
    _, ftc = _opt("forest_type_codes.csv")
    forest_type_codes = Int32[parse(Int32, r[1]) for r in ftc]

    # FFE surface fuel-loading tables (FMCBA): dead fuels by forest type × size class,
    # live herb/shrub by live-fuel type. Numeric columns only (skip the id + name columns).
    hd, dr = _opt("fire_fuel_dead.csv")
    ffe_fuel_dead = isempty(dr) ? zeros(Float32,0,0) : Float32[parse(Float32, dr[i][j]) for i in 1:length(dr), j in 3:length(hd)]
    hl, lr = _opt("fire_fuel_live.csv")
    ffe_fuel_live = isempty(lr) ? zeros(Float32,0,0) : Float32[parse(Float32, lr[i][j]) for i in 1:length(lr), j in 3:length(hl)]
    # Fuel-model table, indexed by RAW model number (as FVS's FMLOAD/SURFVL arrays are, fminit.f):
    # row r == fire-behavior fuel model r. SN/NE/CS use the contiguous standard set 1-13 (dense ⇒ no-op),
    # but LS also selects the extended Scott-Burgan Minnesota models (105/142/143/146/161/162/164/186/189),
    # so the matrix is sized to the max model id with undefined rows left zero. Column 1 is the model id.
    hm, mr = _opt("fire_fuel_models.csv")
    ffe_fuel_models = if isempty(mr)
        zeros(Float32,0,0)
    else
        ids = [parse(Int, mr[i][1]) for i in 1:length(mr)]
        M = zeros(Float32, maximum(ids), length(hm) - 2)
        for i in 1:length(mr), j in 3:length(hm)
            M[ids[i], j-2] = parse(Float32, mr[i][j])
        end
        M
    end

    # merchantability specs (MRULES) + HTDBH height-dub coeffs → per-species columns
    for fname in ("merch_specs.csv", "htdbh_coeffs.csv", "crown_ratio_coeffs.csv",
                  "sprout_essprt.csv", "sprout_htdbh_wykoff.csv", "fire_biomass.csv",
                  "fire_species_props.csv", "dg_coeffs.csv",     # NE: B1/B2/B3 diameter-growth coeffs
                  "balmod_coeffs.csv",                            # CS: balmod_b1/b2/b3 height-BAL modifier
                  "htgf_coeffs.csv",                              # LS: htcalc_mapls + ls balmod (CHECK/B1-4/C1/C2/BAMAX1)
                  "mort_bkgd_coeffs.csv")                         # CS: PMSC/PMD background mortality (via IMAPCS)
        h2, rows2 = _opt(fname)
        isempty(rows2) && continue
        for (j, h) in enumerate(h2)
            h == :species_index && continue
            species[h] = Float32[parse(Float32, rows2[i][j]) for i in 1:length(rows2)]
        end
    end

    # Pad every per-species vector to the MAXSP capacity so the shared `1:MAXSP` loops stay in-bounds for
    # a variant with fewer species (SN=90). Empty 91-108 slots are zero/blank — inert for SN (no trees of
    # those species). Parse-time line counts use the per-variant nspecies(v), not this capacity.
    # Pad every per-species vector to the MAXSP capacity so the shared `1:MAXSP` loops stay in-bounds for a
    # variant with fewer species (SN=90). Empty 91-108 slots are zero/blank — inert for SN (no trees of
    # those species). Per-species OUTPUT (e.g. the InvReference table) iterates `nspecies(variant)`, not the
    # padded capacity, so it emits exactly the variant's species. Parse line-counts use nspecies(v) too.
    for (h, v) in species
        length(v) < MAXSP && (species[h] = vcat(v, zeros(Float32, MAXSP - length(v))))
    end
    padstr(v, w) = length(v) < MAXSP ? vcat(v, fill(" "^w, MAXSP - length(v))) : v
    alpha = padstr(alpha, 4); fia = padstr(fia, 3); plants = padstr(plants, 6)

    return SpeciesCoefficients(species, alpha, fia, plants, translation,
                               site_idx, site_grp, grp_rep, forests, habitat,
                               crown_species, crown_eqs,
                               fia_group, fia_stock_eq, stock_b0, stock_b1, forest_type_codes,
                               ffe_fuel_dead, ffe_fuel_live, ffe_fuel_models)
end

"Cached coefficient load, one per variant (filled by each variant's `coefficients`)."
const _COEF_CACHE = Dict{String,SpeciesCoefficients}()
const _COEF_LOCK  = ReentrantLock()

"""
    cached_coefficients(loader, key) -> SpeciesCoefficients

Thread-safe memoized per-variant coefficient load. Called once per stand (at `StandState`
construction), so the lock is uncontended after each variant's first load — this makes the
multi-stand parallel driver safe WITHOUT a manual cache warm (pillar-3: the `_COEF_CACHE`
`get!` was the only unguarded shared-mutable-global write). `SpeciesCoefficients` is immutable
and the engine never mutates its arrays, so the cached value is shared read-only across threads.
"""
cached_coefficients(loader, key::String) = lock(() -> get!(loader, _COEF_CACHE, key), _COEF_LOCK)
