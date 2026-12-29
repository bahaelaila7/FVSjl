# =============================================================================
# init.jl — stand initialization driver (INITRE entry)
#
# Ported from: base/fvs.f (the INITRE call) + base/initre.f setup.
#
# Brings a fresh `StandState` up to the "ready to simulate" point for ONE stand:
# apply variant BLOCK DATA defaults, then process the keyword stream (which loads
# trees, sets plot design, cycles, site, etc.) until PROCESS/STOP/EOF.
#
# A keyword file may hold several stands separated by PROCESS; `initialize!` does
# one stand and returns how it terminated, so a driver can loop for the rest.
# =============================================================================

"Strip a trailing `.key`/`.KEY` (or any extension) to get the run's base path."
function strip_key_ext(keypath::AbstractString)
    # `splitext` removes ONLY the final path component's extension, so a dot in a
    # parent directory (e.g. `/workspace/.ktwork/run/foo.key`) is left intact. The old
    # `findfirst(".k", …)` matched the first `.k` anywhere in the path — truncating the
    # base at a `.ktwork`-style directory and losing the companion `.tre`.
    return first(splitext(keypath))
end

# Open a keyword source as a `KeywordReader` + the run's base path. A `.yaml`/`.yml`
# input (positional OR structured form) is parsed to records and rendered to `.key`
# text so the engine reads it through the same KEYRDR path; `.key`/anything else is
# read verbatim. The base path (used to locate the companion `.tre`/`.csv`) is the
# input minus its extension.
function _keyword_reader(keypath::AbstractString)
    ext = lowercase(splitext(keypath)[2])
    if ext == ".yaml" || ext == ".yml"
        text = keyfile_string(read_keywords_yaml(keypath))
        return KeywordReader(IOBuffer(text)), first(splitext(keypath))
    end
    return open(io -> KeywordReader(io), keypath), strip_key_ext(keypath)
end

# Resolve the variant to run a stand file as: an explicit caller argument always wins;
# otherwise a YAML's top-level `variant:` field selects it; otherwise default to Southern
# (a `.key` has no variant — it's the stock-FVS binary choice). Keeps `.key` runs and
# explicit-variant callers behaving exactly as before.
function _resolve_variant(keypath::AbstractString, variant::Union{AbstractVariant,Nothing})
    variant === nothing || return variant
    ext = lowercase(splitext(keypath)[2])
    if ext == ".yaml" || ext == ".yml"
        vc = yaml_variant_code(keypath)
        vc === nothing || return variant_from_code(vc)
    end
    return Southern()
end

# Resolve the output format (:sum or :csv) for a run: an explicit `output=` argument wins;
# else a YAML's `output_format:`; else :sum (the legacy fixed-column default). A `.key` carries
# no output preference, so for it the format comes only from the argument (else :sum).
function _resolve_output(keypath::AbstractString, output::Union{Symbol,AbstractString,Nothing})
    norm(x) = (s = lowercase(strip(String(x)));
               s in ("sum", "csv", "out", "mainout") ? Symbol(s) : error("unknown output format '$x' (use :sum, :csv or :out)"))
    output === nothing || return norm(output)
    ext = lowercase(splitext(keypath)[2])
    if ext == ".yaml" || ext == ".yml"
        of = yaml_output_format(keypath)
        of === nothing || return norm(of)
    end
    return :sum
end

"""
    initialize!(state, kr, base_path) -> Symbol

Initialize one stand from an already-open keyword reader. Applies BLOCK DATA
defaults then processes keywords until PROCESS/STOP/EOF (the returned reason).
"""

# Per-variant merchantability-spec defaults, taken verbatim from each variant's `grinit.f`
# (STMP/TOPD/DBHMIN, BFSTMP/BFTOPD/BFMIND, SCFSTMP/SCFTOPD/SCFMIND). FVS sets these in GRINIT
# before INITRE reads keywords, so a VOLUME/MERCH keyword still overrides them. Without them the
# arrays stayed 0 and FVS_InvReference's merch-spec columns were written as 0 for every species.
# Tuple order: (STMP, TOPD, DBHMIN, BFSTMP, BFTOPD, BFMIND, SCFSTMP, SCFTOPD, SCFMIND).
const _MERCH_DEFAULTS = Dict{String,NTuple{9,Float32}}(
    "AK" => (1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    # canada/bc/grinit.f:99-108 — the metric specs stored in INCHES / FEET (STMP = 30·CMtoFT, TOPD = 10·CMtoIN, DBHMIN =
    # 17.5·CMtoIN; REAL*4 products of the METRIC.F77 constants), the units the VOLUME card's metric fields are converted
    # to (canada/bc/initre.f:4505-4507) and FVS_InvReference prints.
    "BC" => (30.0f0 * 0.0328084f0, 10.0f0 * 0.3937f0, 17.5f0 * 0.3937f0, 30.0f0 * 0.0328084f0, 10.0f0 * 0.3937f0,
             17.5f0 * 0.3937f0, 0.0f0, 0.0f0, 0.0f0),
    "BM" => (1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0),
    "CA" => (1.0f0, 0.0f0, 7.0f0, 1.0f0, 0.0f0, 7.0f0, 1.0f0, 0.0f0, 7.0f0),
    "CI" => (1.0f0, 6.0f0, 8.0f0, 1.0f0, 6.0f0, 8.0f0, 1.0f0, 6.0f0, 8.0f0),
    "CR" => (1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "CS" => (0.5f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "EC" => (1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0),
    "EM" => (1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0),
    "IE" => (1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0),
    "KT" => (1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0, 1.0f0, 4.5f0, 7.0f0),
    "LS" => (0.5f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "NC" => (1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "NE" => (0.5f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "OC" => (1.0f0, 0.0f0, 7.0f0, 1.0f0, 0.0f0, 7.0f0, 1.0f0, 0.0f0, 7.0f0),
    "ON" => (30.0f0, 10.0f0, 0.0f0, 30.0f0, 10.0f0, 0.0f0, 0.0f0, 0.0f0, 0.0f0),    # metric
    "OP" => (1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "PN" => (1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "SN" => (0.5f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "SO" => (1.0f0, 0.0f0, 9.0f0, 1.0f0, 0.0f0, 9.0f0, 1.0f0, 0.0f0, 9.0f0),
    "TT" => (1.0f0, 6.0f0, 8.0f0, 1.0f0, 6.0f0, 8.0f0, 1.0f0, 6.0f0, 8.0f0),
    "UT" => (1.0f0, 6.0f0, 8.0f0, 1.0f0, 6.0f0, 8.0f0, 1.0f0, 6.0f0, 8.0f0),
    "WC" => (1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0),
    "WS" => (1.0f0, 4.5f0, 7.0f0, 1.0f0, 6.0f0, 10.0f0, 1.0f0, 6.0f0, 10.0f0),
)

# Per-SPECIES exceptions that each grinit.f applies after the all-species loop (e.g. BM `DBHMIN(7)=6.0`,
# `BFMIND(7)=6.0`, `SCFMIND(7)=6.0` — lodgepole). Entries: species index => (DBHMIN, BFMIND, SCFMIND).
const _MERCH_SP_OVERRIDES = Dict{String,Dict{Int,NTuple{3,Float32}}}(
    "BC" => Dict(7  => (12.5f0 * 0.3937f0, 12.5f0 * 0.3937f0, -1f0)),   # bc/grinit.f:142-143 PL 12.5·CMtoIN; no SCF arrays
    "BM" => Dict(7  => (6.0f0, 6.0f0, 6.0f0)),
    "CA" => Dict(11 => (6.0f0, 6.0f0, 6.0f0)),
    "CI" => Dict(7  => (7.0f0, 7.0f0, 7.0f0)),
    "EC" => Dict(7  => (6.0f0, 6.0f0, 6.0f0)),
    "EM" => Dict(7  => (6.0f0, 6.0f0, 6.0f0)),
    "IE" => Dict(7  => (6.0f0, 6.0f0, 6.0f0)),
    "KT" => Dict(7  => (6.0f0, 6.0f0, 6.0f0)),
    "OC" => Dict(11 => (6.0f0, 6.0f0, 6.0f0)),
    "TT" => Dict(7  => (7.0f0, 7.0f0, 7.0f0)),
    "UT" => Dict(7  => (7.0f0, 7.0f0, 7.0f0)),
)

"""
    _init_merch_specs!(s)

GRINIT's per-species merchantability defaults (`grinit.f`): total-cubic stump/top/min-DBH, the
board-foot trio and the sawtimber-cubic trio, applied to every species before keywords are read.
"""
function _init_merch_specs!(s::StandState)
    d = get(_MERCH_DEFAULTS, String(variant_code(s.variant)), nothing)
    d === nothing && return s
    c = s.control
    n = length(c.sp_stump_ht)
    @inbounds for i in 1:n
        c.sp_stump_ht[i]   = d[1]; c.sp_top_diam[i]  = d[2]; c.sp_dbh_min[i]    = d[3]
        c.sp_bf_stump[i]   = d[4]; c.sp_bf_topd[i]   = d[5]; c.sp_bf_dbhmin[i]  = d[6]
        c.sp_scf_stump[i]  = d[7]; c.sp_scf_topd[i]  = d[8]; c.sp_scf_dbhmin[i] = d[9]
    end
    ov = get(_MERCH_SP_OVERRIDES, String(variant_code(s.variant)), nothing)
    if ov !== nothing
        @inbounds for (sp, (dbhmin, bfmind, scfmind)) in ov
            sp <= n || continue
            c.sp_dbh_min[sp] = dbhmin; c.sp_bf_dbhmin[sp] = bfmind
            scfmind >= 0f0 && (c.sp_scf_dbhmin[sp] = scfmind)
        end
    end
    return s
end

# GRINIT's default stand location — TLAT/TLONG (degrees N / degrees W) and ELEV (hundreds of feet) — set per stand
# before the keywords (LOCATE initre.f:3837-3838; STDINFO initre.f:905 `IF(LNOTBK(6).AND.ARRAY(6).GT.0) ELEV=ARRAY(6)`)
# or the DB (vdbsqlite/dbsstandin.f:646/650, ELEVATION / ELEVFT only when > 0; LATITUDE / LONGITUDE) override it.
# Values from each build's linked grinit.f (TLAT,TLONG / ELEV lines): bc 235-236/183, bm 256-257/202, ca 225-226/171,
# ci 233-234/178, cr 232-233/178, ec 286-287/232, em 242-243/190, ie 229-230/177, kt 224-225/172, nc 221-222/168,
# oc 228-229/174, op 226-227/172, pn 223-224/169, so 222-223/168, tt 247-248/193, ut 230-231/176, wc 222-223/168,
# ws 307-308/253; ak/cs/ls/ne/sn/on set all three to 0 — the jl StandState default (SN/NE/CS/LS/AK/ON default them per
# forest in their forkod ports; CR's sitset defaults a non-positive ELEV per model type).
# cwcalc.f:860-866 builds the Hopkins bioclimatic index HI from TLAT/TLONG/ELEV for the Bechtold-2004 model-2 crown
# widths (FVS_TreeList CrWidth, FFE canopy cover); with jl's 0/0, HI ≈ −300 clamped to each equation's floor. MEASURED
# FVSci_up (ci_r1vol allsp, STDINFO elev 45, no LOCATE): MC (47502) / CW, OH (74902) CrWidth at HI −5.118 =
# (4500−5449)/100 + (44−42.16)·4 + (−116.39+114)·1.25, where jl reported the −37 / −26 clamps (MC 5.946 vs 5.122,
# CW 5.119 vs 6.716 at D=3). With STDINFO elevation blank FVSci_up runs ELEV 50 (DG, height growth, mortality, crown
# width all move); jl ran ELEV 0 on keyword stands — only its DB reader carried a 7-variant default.
const _GRINIT_LOCATION = Dict{String,NTuple{3,Float32}}(
    "BC" => (50f0, 116f0, 38f0), "BM" => (45f0, 118f0, 45f0), "CA" => (42f0, 124f0, 35f0), "CI" => (44f0, 114f0, 50f0),
    "CR" => (38f0, 107f0, 0f0),  "EC" => (47f0, 121f0, 45f0), "EM" => (46f0, 111f0, 55f0), "IE" => (46f0, 116f0, 38f0),
    "KT" => (48.5f0, 116f0, 35f0), "NC" => (42f0, 123f0, 45f0), "OC" => (42f0, 124f0, 35f0), "OP" => (46f0, 123f0, 7f0),
    "PN" => (46f0, 123f0, 7f0),  "SO" => (42f0, 121f0, 45f0), "TT" => (44f0, 111f0, 65f0), "UT" => (40f0, 112f0, 83f0),
    "WC" => (46f0, 122f0, 35f0), "WS" => (39f0, 120f0, 45f0))

function _grinit_location!(s::StandState)
    loc = get(_GRINIT_LOCATION, String(variant_code(s.variant)), nothing)
    loc === nothing || ((s.plot.latitude, s.plot.longitude, s.plot.elevation) = loc)
    # ASPECT = 0., SLOPE = 5.0 in every <variant>/grinit.f but KT's (kt/grinit.f:161,223: 45., 30.0). STDINFO and the database
    # stand row override them; a stand with neither runs on them (MEASURED FVSie_up).
    asp, slo = s.variant isa Kootenai ? (45f0, 30f0) : (0f0, 5f0)
    s.plot.aspect = asp * 0.0174533f0; s.plot.aspect_deg = trunc(Int32, asp)
    s.plot.slope = slo / 100f0;        s.plot.slope_raw = trunc(Int32, slo)
    s.variant isa Union{InlandEmpire,BritishColumbia} && (s.plot.site_species = Int32(3))   # ISISP = 3 (ie/grinit.f:245, canada/bc/grinit.f:251)
    return s
end

function initialize!(s::StandState, kr::KeywordReader, base_path::AbstractString;
                     inherited_format::AbstractString = "", inherited_seed::Union{Nothing,Float32} = nothing,
                     inherited_jsp::Union{Nothing,Vector{String}} = nothing)
    load_species_coefficients!(s, s.variant)      # BLOCK DATA (species, TREFMT, RNG seed)
    (inherited_jsp === nothing || inherited_jsp == s.coef.code_alpha) || set_jsp!(s, inherited_jsp)     # JSP is COMMON: what SPCODES made of it stays
    _init_merch_specs!(s)                         # grinit.f per-variant merch-spec defaults (before keywords)
    _grinit_location!(s)                          # grinit.f TLAT/TLONG/ELEV/ASPECT/SLOPE defaults (before LOCATE/STDINFO/DB)
    # TREFMT persists across stands in FVS (it lives in COMMON; INITRE never resets it —
    # only the TREEFMT keyword changes it). A 2nd+ stand with no TREEFMT keyword inherits
    # the previous stand's format, so re-applying the BLOCK DATA default here would break
    # it. Restore the inherited format; a TREEFMT keyword in this stand still overrides.
    isempty(inherited_format) || (s.control.tree_format = inherited_format)
    # KWDFIL (base/filopn.f:44): the keyword-file path minus its `.k*` extension — the stem the
    # ADDTREES bridge (esaddt.f) builds its `.es1`/`.es2` filenames from. `base_path` is already
    # `strip_key_ext(keypath)`, matching FVS's KWDFIL exactly.
    s.control.keyword_file = String(base_path)
    inherited_seed === nothing || (s.rng.ss = inherited_seed)             # SS stays in COMMON (rann.f:51-62): RANNSEED holds for the stands that follow
    ranseed!(s.rng, false, s.rng.ss)              # INITRE: RANSED(false,...) → reset to seed
    s.plot.gross_space = -1f0                      # GRINIT reset (sn/grinit.f:156)
    # GRINIT SAMWT = -1E25 (every <variant>/grinit.f, e.g. canada/bc/grinit.f:233): a stand whose DESIGN/DB leaves the
    # sample weight unset reaches INITRE's `IF (SAMWT.LT.0.) SAMWT=FLOAT(IPTINV)` (initre.f:337). jl never reset it, so a
    # DB stand with a NULL Sam_Wt kept 0 (MEASURED FVSbc_up Fir.20: SAMPWT 1.0, jl 0.0) and a later stand of a multi-stand
    # run inherited the previous stand's weight.
    s.plot.sample_weight = -1f25
    @inbounds for i in 1:MAXSP                      # GRINIT size-cap defaults (sn/grinit.f:62)
        s.control.sp_size_cap[i, 1] = 999f0
        s.control.sp_size_cap[i, 2] = 1f0
        s.control.sp_size_cap[i, 3] = 0f0
        s.control.sp_size_cap[i, 4] = 999f0
    end
    # NE GRINIT default cycle length (ne/grinit.f:172 FINT=10, vs SN=5). Set before keyword
    # processing so TIMEINT/NUMCYCLE-period still overrides. `control.year` is the per-cycle
    # length build_cycle_schedule!/grow drive on; SN keeps its 5 default (bit-exact).
    (s.variant isa Northeast || s.variant isa CentralStates) && (s.control.year = 10f0)
    # NE/CS/LS GRINIT FINT=10 (ne/grinit.f:172, cs|ls/grinit.f:169), FINTM=5: the FINT/FINTM=2 dead-record PROB inflation
    # (notre.f:122-124) of the backdated CRATET/calibration DENSE. jl left the generic 5 ⇒ the cycle-0 dead records entered
    # the crown-dub BA at half weight (MEASURED live FVSne 66746760010538 dense.f: dead P 12.036 vs jl 6.018 ⇒ BA 97.836
    # vs 96.983 ⇒ 7 dubbed crowns 32 vs 33). The DG calibration SCALE stays native (gated on growth_dg_set).
    (s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates) && (s.control.growth_fint = 10f0)
    # NC GRINIT DG-measurement period default (nc/grinit.f:169-171 FINT=10, FINTH=5, FINTM=5). Only FINT differs
    # from the generic 5 default. Set before keyword/DB processing so a GROWTH keyword or DG_MEASURE column still
    # overrides. Drives the FINT/FINTM=2 dead-record PROB inflation for the backdated calibration/crown-init DENSE
    # (notre.f) — the DG SCALE stays the NC 0.5 hardcode (gated on growth_dg_set, unaffected).
    s.variant isa Klamath && (s.control.growth_fint = 10f0)
    # TT grinit.f:194-196 FINT=10 / FINTM=5 ⇒ the FINT/FINTM=2 dead-record PROB inflation (notre.f:122-124) for the
    # backdated calibration + crown-init DENSE. Affects ONLY dead-bearing stands (ndead=0 unchanged); the DG SCALE
    # stays 1 (meas_fint gated on growth_dg_set, else htg_period=10 — unaffected).
    s.variant isa Teton && (s.control.growth_fint = 10f0)
    # AK GRINIT defaults (ak/grinit.f): BAF=62.5 (vs the generic 40), FINT=10-yr cycle. Set before
    # keyword processing so a DESIGN BAF / NUMCYCLE-period still overrides. akt01's DESIGN omits BAF ⇒
    # the 62.5 default is load-bearing for the plot expansion (TPA/BA/QMD).
    s.variant isa SoutheastAlaska && (s.plot.baf = 62.5f0; s.control.year = 10f0)
    # LHTDRG default (grinit.f): TRUE in EM IE KT CI TT UT CR BC, FALSE elsewhere (SN/NE/CS/LS/NC/EC/WC/PN/SO/WS/
    # CA/AK/OP/OC/BM). TRUE ⇒ cratet.f fits the per-species Wykoff HT-DBH INTERCEPT AA from that stand's measured
    # heights (≥3 obs, AA≥0 ⇒ IABFLG=0) and dubs every missing height — live AND the cycle-0 dead records — from
    # the FITTED curve instead of the blkdat default. jl defaulted it FALSE for every variant, so those 8 never
    # fitted AA. MEASURED on the EM WRD control stand: dead WL D=34.6 dubbed 31.76 ft vs live 22.61
    # (= exp(3.014759 − 4.212/35.6) + 4.5, live's fitted intercept 3.0148 vs the 4.1539 default), and the dead
    # heights feed the dead-inclusive AVH ⇒ every crown, hence growth, shifted.
    (s.variant isa EasternMontana || s.variant isa InlandEmpire || s.variant isa Kootenai ||
     s.variant isa CentralIdaho || s.variant isa Teton || s.variant isa Utah ||
     s.variant isa CentralRockies || s.variant isa BritishColumbia) && fill!(s.control.ht_drag_sp, true)
    s.variant isa CentralIdaho && length(s.control.ht_drag_sp) >= 15 && (s.control.ht_drag_sp[15] = false)   # ci/grinit.f:130 LHTDRG(15)=.FALSE. (MC)
    # ut/grinit.f:125-126 LHTDRG(20)=LHTDRG(21)=.FALSE. (MC, BI); tt/grinit.f:145-146 LHTDRG(13)=LHTDRG(16)=.FALSE.
    # (BI, MC). The fill! above overwrote the per-species block-data settings (utah/teton species.jl), so UT's MC/BI
    # REGENT took the calibrated `DG=0.1·HTG` branch instead of the Curtis-Arney DK−DKK (ut/regent.f:430-532).
    if s.variant isa Utah
        s.control.ht_drag_sp[20] = false; s.control.ht_drag_sp[21] = false
    elseif s.variant isa Teton
        s.control.ht_drag_sp[13] = false; s.control.ht_drag_sp[16] = false
    end
    # RMAI (grinit.f): 50.0 in AK BM CA CR CS EC EM LS NC OC OP PN SO TT UT WC; 0.0 in BC CI IE KT SN WS.
    # Variants whose MAICAL actually computes it (AK BM CR EM IE SO TT UT) overwrite this later from their own
    # port. jl set it NOWHERE but SO, so every other variant read 0: EC's crown DUBSCR (BCR10·RMAI) and its
    # MH/OS dgf CONSPP term, plus the crown dubs of CA/CS/LS/NC/OC/OP/PN/WC, silently lost the constant.
    (s.variant isa BritishColumbia || s.variant isa CentralIdaho || s.variant isa InlandEmpire ||
     s.variant isa Kootenai || s.variant isa Southern || s.variant isa WestSierra) ||
        (s.plot.mai_adj = 50f0)
    _metric_variant(s.variant) && (s.control.scrn_hi = 999f0 * _ON_CMtoIN)   # metric initre.f:124 SDHI=999.0*CMtoIN
    reason = process_keywords!(s, kr, base_path)
    # initre.f:478-481: DEFECT field 3 > 0 (IGNDEF) wipes every input DEFECT percentage, live and dead, once the trees are read.
    s.control.defect_ignore_input && fill!(s.trees.defect, Int32(0))
    # initre.f:141-144 STOP (KODE 3) and :147-151 EOF (FVS02) RETURN before the INITRE tail (:469 SITSET), so a stand
    # cut off there never raises SITSET's ERRGRO rows (MEASURED FVSls_up probe_ls: no FVS54 on the trailing STOP case).
    reason === :process || return reason
    apply_label_sets!(s)                           # SPLABEL/AGPLABEL: drop events whose first group's labels miss the stand's
    finalize_design!(s)                            # INITRE end: PI:=IPTINV, GROSPC
    build_cycle_schedule!(s)                       # fvs.f:103-135 IY, NCYC
    _tr_late(dftm_ops!, s, :tr_tmops, s; on = s.dftm !== nothing && rpt_on(s))          # fvs.f:145 TMOPS
    opexpn_copies!(s)                              # the every-cycle copies, where something is scheduled during the run
    opexpn_fire!(s)                                # fvs.f:155 OPEXPN: SIMFIRE dated ≤ 0 ⇒ one per cycle
    opexpn_estab!(s)                               # … and TALLY*/STOCKADJ/SPECMULT/HTADJ dated ≤ 0
    s.wpbr isa WpbrState && opexpn_acts!(s, s.wpbr.activities, s.wpbr.act_done)
    s.root_disease === nothing || opexpn_acts!(s, s.root_disease.acts, s.root_disease.act_done)
    opexpn_econ!(s)
    # initre.f:331 FVS38 is fatal: INITRE runs on into closed files, then fvs.f:100-101 RETURNs before the projection.
    s.control.fatal && return :fatal
    rpt_sitset_model(s)
    site_setup!(s, s.variant)                      # SITSET: fan site index to all species (variant-specific)
    rpt_on(s) && (rpt_sitset(s); rpt_default2(s); tr_late_release!(s, (:tr_tmops,)))  # its tables, and the rest of INITRE (initre.f:470-553)
    htcons!(s, s.variant)                          # RCON → HTCONS: HTCON = ln(HCOR2) under READCORH
    return reason
end

# HTCONS (rcon.f:41 → <v>/htgf.f ENTRY HTCONS): HTCON(ISPC)=0.0, then +ALOG(HCOR2(ISPC)) when READCORH/REUSCORH
# set LHCOR2 and the term is > 0 — ak/htgf.f:462-464, bm/htgf.f:604-606, ca/htgf.f:305-307, cr/htgf.f:373-375,
# ec/htgf.f:469-471, nc/htgf.f:324-326, op/htgf.f:513-515, pn/htgf.f:489-491, so/htgf.f:609-611, tt/htgf.f:780-782,
# ut/htgf.f:784-786, wc/htgf.f:489-491. These variants' height growth reads HTCON from `calib.htg_cor`, which nothing
# loaded, so READCORH was inert in all of them. (CI/EM/IE/KT/SN-family/BC/ON/WS fold HCOR2 in their own code; OC's
# ORGANON/native paths apply it in organon_hook.jl.)
const _HTCONS_PLAIN = Union{Southern, SoutheastAlaska, BlueMountains, CentralCalifornia, CentralRockies, EastCascades, Klamath,
                            Olympic, PacificNorthwest, SouthCentralOregon, Teton, Utah, WestCascades}
htcons!(s::StandState, ::AbstractVariant) = s
function htcons!(s::StandState, ::_HTCONS_PLAIN)
    ctl = s.control; c = s.calib
    @inbounds for sp in 1:min(length(c.htg_cor), length(ctl.htg_cor2))
        c.htg_cor[sp] = (ctl.htg_cor2_on && ctl.htg_cor2[sp] > 0f0) ? flog(ctl.htg_cor2[sp]) : 0f0
    end
    return s
end

# RCON's DGCONS (<v>/dgf.f ENTRY DGCONS: DGCON/DGDSQ/DGCCF/SMCON/ATTEN + the bark copy), and WS's HTCONS site intercept —
# the constants jl caches in `s.calib`; HTCONS's HCOR2 term is `htcons!`, and what REGCON/MORCON/CRCONS resolve is read from the
# current SITEAR/ITYPE where it is used (see `con_itype`). One dispatch for both RCON calls: CRATET (setup_growth!) and SETSITE.
rcon_dgcons!(s::StandState, ::Southern) = dgcons!(s)
rcon_dgcons!(s::StandState, ::Northeast) = ne_dgcons!(s)
rcon_dgcons!(s::StandState, ::CentralStates) = cs_dgcons!(s)
rcon_dgcons!(s::StandState, ::LakeStates) = ls_dgcons!(s)
rcon_dgcons!(s::StandState, ::Ontario) = on_dgcons!(s)
rcon_dgcons!(s::StandState, ::CentralRockies) = cr_dgcons!(s)
rcon_dgcons!(s::StandState, ::Kootenai) = kt_dgcons!(s)
rcon_dgcons!(s::StandState, ::InlandEmpire) = ie_dgcons!(s)
rcon_dgcons!(s::StandState, ::EasternMontana) = em_dgcons!(s)
rcon_dgcons!(s::StandState, ::Teton) = tt_dgcons!(s)
rcon_dgcons!(s::StandState, ::Utah) = ut_dgcons!(s)
rcon_dgcons!(s::StandState, ::BlueMountains) = bm_dgcons!(s)
rcon_dgcons!(s::StandState, ::CentralIdaho) = ci_dgcons!(s)
function rcon_dgcons!(s::StandState, ::BritishColumbia)
    s.plot.rcon_itype3 && (bc_v2_bec!(s).bc_itype = 3)    # BC keeps BECSET's ITYPE there (every reader is a *CONS entry)
    return bc_dgcons!(s)
end
rcon_dgcons!(s::StandState, ::Klamath) = nc_dgcons!(s)
rcon_dgcons!(s::StandState, ::SoutheastAlaska) = ak_dgcons!(s)
rcon_dgcons!(s::StandState, ::WestCascades) = wc_dgcons!(s)
rcon_dgcons!(s::StandState, ::PacificNorthwest) = pn_dgcons!(s)
rcon_dgcons!(s::StandState, ::EastCascades) = ec_dgcons!(s)
rcon_dgcons!(s::StandState, ::CentralCalifornia) = ca_dgcons!(s)
rcon_dgcons!(s::StandState, ::SouthCentralOregon) = so_dgcons!(s)
rcon_dgcons!(s::StandState, ::WestSierra) = (ws_dgcons!(s); ws_htcons!(s))
rcon_dgcons!(s::StandState, ::OregonCoast) = oc_dgcons!(s)
rcon_dgcons!(s::StandState, ::Olympic) = op_dgcons!(s)

"""
    setsite_rcon!(s)

base/grincr.f:197 (canada/bc/grincr.f:194) `CALL RCON` after a SETSITE: DGCONS, HTCONS, REGCON, MORCON, CRCONS re-run on the new
SITEAR and the current ITYPE — which may be the 3 the WRD carryover left (rd/rdcntl.f:404).
"""
function setsite_rcon!(s::StandState)
    # MORCON (morts.f): CEPMRT=SLPMRT=TPAMRT=0 — the latched self-thinning line is re-solved on the next MORTS. Without it jl kept
    # the pre-SETSITE line ⇒ cs_setsite cycle-2 mortality differed from live and cascaded.
    s.density.mort_slope = 0f0; s.density.mort_intercept = 0f0; s.density.tpa_mort = 0f0
    s.plot.rcon_itype3 = s.plot.rd_itype3        # the *CONS entries read ITYPE as it is now
    rcon_dgcons!(s, s.variant)
    htcons!(s, s.variant)
    dbg_rcon!(s)
    return s
end

"""
    initialize(keypath; variant=Southern(), faithful=true) -> (state, reason)

Convenience: open `keypath`, build a fresh state, and initialize the FIRST stand.
"""
function initialize(keypath::AbstractString; variant::AbstractVariant = Southern(),
                    faithful::Bool = true)
    s = StandState(variant; faithful = faithful)
    kr, base = _keyword_reader(keypath)            # accepts .key OR .yaml/.yml (structured or positional)
    reason = initialize!(s, kr, base)
    return s, reason
end

"""
    StandReader(keypath; variant=Southern(), faithful=true)

Iterates over the stands of a keyword file, reading each stand's keywords only when it is asked for: fvs.f reads a stand
(INITRE), projects it, and only then reads the next, so an immediate SQLOUT in a later stand sees the tables of the stands
before it. FVS re-runs INITRE per stand — each stand gets a fresh `StandState` (so `ITRN` resets) — but the tree-record
format (`TREFMT`) persists in COMMON across stands, so it is carried forward here; a `TREEFMT` keyword inside a later stand
still overrides it. Each state is cyc0-ready; run `notre!`/`setup_growth!`/`compute_volumes!` to project it.
"""
mutable struct StandReader
    kr::KeywordReader
    base::Any
    variant::AbstractVariant
    faithful::Bool
    last::Union{Nothing,StandState}                # the stand returned before (its TREFMT, DSNOUT, … carry over)
    dbsinit::Bool                                  # DBSINIT has run in this process (state.jl dbs_inited)
    ncase::Int                                     # stands returned so far
    done::Bool
    report::Union{Nothing,Tuple{String,String}}    # run date and time, when a main report is wanted
    tail::Vector{UInt8}                            # the report of cards after the last PROCESS that make no stand
    code::Int32                                    # and their ICCODE: 2 for a file without STOP
end
function StandReader(keypath::AbstractString; variant::Union{AbstractVariant,Nothing} = nothing, faithful::Bool = true,
                     report::Union{Nothing,Tuple{String,String}} = nothing)
    variant = _resolve_variant(keypath, variant)   # explicit arg wins; else YAML `variant:`; else SN
    kr, base = _keyword_reader(keypath)
    kr.name = _ckeyfn(keypath)
    return StandReader(kr, base, variant, faithful, nothing, false, 0, false, report, UInt8[], Int32(0))
end
Base.IteratorSize(::Type{StandReader}) = Base.SizeUnknown()
Base.eltype(::Type{StandReader}) = StandState
Base.iterate(r::StandReader, _ = nothing) = (s = next_stand!(r); s === nothing ? nothing : (s, nothing))

"Whether an IF card may follow (in this file or in one that ADDFILE names)."
function _has_events(kr::KeywordReader)
    p = position(kr.io); f = any(l -> occursin(r"^\s*(IF|ADDFILE)\b"i, l), eachline(kr.io)); seek(kr.io, p)
    return f
end

"The next stand of the keyword file, or `nothing` after the last one."
function next_stand!(r::StandReader)::Union{Nothing,StandState}
    r.done && return nothing
    kr = r.kr; prev = r.last
    s = StandState(r.variant; faithful = r.faithful)
    if prev !== nothing
        s.variant isa BritishColumbia && (s.control.bc_crlnccf = bc_crlnccf_left(prev))
        s.control.crn_left = crn_left(prev)
        s.control.ak_forfound = prev.control.ak_forfound   # ak/forkod.f SAVEd FORFOUND (forkod_errgro.jl)
        s.control.dbs_out_file = prev.control.dbs_out_file # DSNOUT stays open across stands (DBSINIT does not reset it)
        for f in (:dg_cor2, :htg_cor2, :regh_cor2)         # COR2, HCOR2, RCOR2 (base/keywds' BLOCK DATA only): GRINIT sets just their switches, so
            copyto!(getfield(s.control, f), getfield(prev.control, f))   # REUSCORD, REUSCORH and REUSCORR find what READCOR* of an earlier stand read
        end
    end
    s.control.dbs_inited = r.dbsinit
    s.control.dbs_case_no = r.ncase + 1
    if r.report !== nothing                                                # LFLAG=.TRUE. (fvs.f:94): each stand starts a page
        s.control.ev_x.mrep = MainReport(r.report...)
        prev === nothing || (e = _mrep(s).e; q = prev.plot; e[:ipvec] = prev.control.ipvec; e[:imodty] = Int(q.model_type);   # still in COMMON
                             e[:fortyp0] = (Int(q.size_class), Int(q.stocking_class), Int(q.inv_forest_type)))
        s.variant isa Union{SoutheastAlaska,Klamath} && (_mrep(s).e[:jocalb] = kr.jocalb)
        prev === nothing || for u in (:joregt, :josum1, :lscrn, :joscrn, :hab_pcom, :sitset_si); haskey(_mrep(prev).e, u) && (_mrep(s).e[u] = _mrep(prev).e[u]); end      # JOREGT, JOSUM, PCOM: no stand resets them
        kr.rep_state = s; kr.heading_done = false
        dbg_new_stand!(s, kr)
    elseif _has_events(kr)                                                 # nothing is printed; `opexpn_copies!` says whether its numbers are needed
        s.control.ev_x.mrep = MainReport("", ""); _mrep(s).e[:silent] = true
    end
    kr.icl1 = 0                                     # ICL1=0 (fvs.f:92); IREAD stays as the last stand left it
    prev === nothing || copyto!(s.control.ipvec, prev.control.ipvec)      # IPVEC is COMMON: a stand without trees prints the number left in it (intree.f:346)
    reason = initialize!(s, kr, r.base; inherited_format = prev === nothing ? "" : prev.control.tree_format,
                         inherited_seed = prev === nothing ? nothing : prev.rng.ss, inherited_jsp = prev === nothing ? nothing : prev.coef.code_alpha)
    r.dbsinit = s.control.dbs_inited
    r.done = reason !== :process
    if reason === :fatal
        # ERRGRO(.FALSE.,n) while reading this stand (errgro_fatal!): INITRE returns, fvs.f:100-101 RETURNs and main.f90
        # EXITs the stand loop — the stand is never projected and no later stand is read. Its FVS_Cases + FVS_Error rows
        # were written by DBSERROR before FILClose (MEASURED FVSsn_up FVS39/FVS38/FVS10/FVS02-in-block, 2-stand keyfiles).
        s.control.unprocessed = true
    elseif reason !== :process
        # FVS simulates a stand only at PROCESS: STOP (keyrdr KODE=3) makes INITRE return with rtncode 2, and EOF with
        # no STOP raises ERRGRO(.FALSE.,2) (initre.f:146-151, FVS02, STOP 20) — either way fvs.f never reaches the
        # projection, so a stand cut off there (e.g. a trailing `REWIND`/`STOP`) is not run. Its ERRGRO rows were
        # already sent through DBSERROR, though, so a stand with errors still leaves its FVS_Cases + FVS_Error rows
        # (MEASURED FVSop_up: keyfile without STOP ⇒ an extra case, StandID blank after REWIND, carrying FVS02).
        reason === :eof && errgro!(s, 2; irecnt = kr.record_count)
        if isempty(s.control.error_msgs) && s.control.case_snap === nothing        # a case that DSNOUT or STANDSQL opened stays in the database
            r.report === nothing || (r.tail = mr_take!(s))
            r.code = s.control.error_code
            return nothing
        end
        # no keyword read ⇒ LFIRST stayed .TRUE., GRINIT never ran ⇒ NPLT is still the previous stand's
        if !s.control.ev_x.kw_found && prev !== nothing
            s.plot.stand_id = prev.plot.stand_id
            fill!(s.control.error_sids, String(strip(s.plot.stand_id)))   # the NPLT each DBSERROR saw
        end
        s.control.unprocessed = true
    end
    r.ncase += 1; r.last = s
    return s
end

"""
    each_stand(keypath; variant=Southern(), faithful=true) -> Vector{StandState}

Every stand of the keyword file, read at once and not projected (`run_keyfile` takes them one by one from a `StandReader`).
"""
each_stand(keypath::AbstractString; variant::Union{AbstractVariant,Nothing} = nothing, faithful::Bool = true) =
    collect(StandReader(keypath; variant = variant, faithful = faithful))
