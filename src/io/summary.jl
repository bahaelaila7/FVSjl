# =============================================================================
# summary.jl — the `.sum` stand-summary table writer (SUMOUT)
#
# Ported from: base/sumout.jl (SUMOUT). Writes the machine-readable summary file:
# a `-999` header line per stand, then one fixed-format row per simulation period.
#
# Column order of the 29-field row (sumout.f / IOSUM, with the before/after-
# treatment split):
#   year age TPA  BA SDI CCF TopHt QMD                         (start of period)
#   Tcuft Mcuft Scuft Bdft                                     (start volumes)
#   remTPA remTcuft remMcuft remScuft remBdft                  (removals)
#   atBA atSDI atCCF atTopHt atQMD                             (after treatment)
#   period accretion mortality MAI  fortype sizecls stockcls   (growth + class)
# =============================================================================

const _SUM_ROW_FMT = Printf.Format(
    "%s%s%s%s%s%s%s%s" *
    "%s%s%s%s%s%s%s%s%s" *
    "%s%s%s%s%s  %s%s%s  %s %s %s%s\n")

# Fortran `Iw` integer edit: right-justified in width `w`, but ALL `w` chars become `*` when the
# value (incl. any sign) doesn't fit — exactly what gfortran prints on integer overflow (e.g. a CCF
# ≥10000 in the sumout.f I4 field ⇒ `****`). Byte-identical to `%wd` for values that fit, so the
# integer columns pre-format through this before the `%s`-based row FORMAT below.
@inline _fi(x::Integer, w::Int) = (s = string(x); length(s) <= w ? lpad(s, w) : "*"^w)
# Fortran `Fw.1` (QMD/ATQMD F5.1, MAI F6.1): the same — `w` asterisks when the rounded value does not fit (a 7-character
# MAI 54048.5 in F6.1 prints `******`; MEASURED FVSsn_up, 2999 trees on one BAF-40 point). For |x| < 1 the optional
# leading zero always fits at w ≥ 5, so the text is otherwise exactly `%w.1f`.
@inline _ff(x::Real, w::Int) = (s = @sprintf("%.1f", x); length(s) <= w ? lpad(s, w) : "*"^w)

# METRIC variants (BC, Canada/ON) use metric/vbase/sumout.f, whose row FORMAT 20 writes 7I6 volume
# integers (IOSUM 4-10 = total, merch, board, remTrees, remTotal, remMerch, remBoard) — it DROPS the
# sawlog cubic (scuft) + removed-sawlog columns the imperial 9I6 carries. Same leading/trailing fields.
const _SUM_ROW_FMT_METRIC = Printf.Format(
    "%s%s%s%s%s%s%s%s" *
    "%s%s%s%s%s%s%s" *
    "%s%s%s%s%s  %s%s%s  %s %s %s%s\n")

"""
    SummaryRow

One `.sum` period row. Mirrors the SUMOUT/IOSUM columns; the `at_*`
(after-treatment) fields equal the start values when there is no cut in the
period, and the removal fields are 0.
"""
Base.@kwdef mutable struct SummaryRow
    year::Int; age::Int; tpa::Int
    ba::Int; sdi::Int; ccf::Int; topht::Int; qmd::Float64
    cuft::Int; mcuft::Int; scuft::Int; bdft::Int
    rem_tpa::Int = 0; rem_cuft::Int = 0; rem_mcuft::Int = 0; rem_scuft::Int = 0; rem_bdft::Int = 0
    at_ba::Int; at_sdi::Int; at_ccf::Int; at_topht::Int; at_qmd::Float64
    period::Int = 0; accretion::Int = 0; mortality::Int = 0; mai::Float64 = 0.0
    fortype::Int; sizecls::Int; stockcls::Int
end

"Write one SUMOUT-format period row."
function write_sum_row(io::IO, r::SummaryRow; metric::Bool = false)
    if metric
        # metric/vbase/sumout.f FORMAT 20: 7I6 volume block (total, merch, board, remTrees, remTotal,
        # remMerch, remBoard) — DROP the imperial-only sawlog columns scuft + rem_scuft.
        Printf.format(io, _SUM_ROW_FMT_METRIC,
            _fi(r.year,4), _fi(r.age,4), _fi(r.tpa,6), _fi(r.ba,4), _fi(r.sdi,5), _fi(r.ccf,4), _fi(r.topht,4), _ff(r.qmd,5),
            _fi(r.cuft,6), _fi(r.mcuft,6), _fi(r.bdft,6),
            _fi(r.rem_tpa,6), _fi(r.rem_cuft,6), _fi(r.rem_mcuft,6), _fi(r.rem_bdft,6),
            _fi(r.at_ba,4), _fi(r.at_sdi,5), _fi(r.at_ccf,4), _fi(r.at_topht,4), _ff(r.at_qmd,5),
            _fi(r.period,6), _fi(r.accretion,5), _fi(r.mortality,6), _ff(r.mai,6),
            _fi(r.fortype,3), _fi(r.sizecls,1), _fi(r.stockcls,1))
    else
        Printf.format(io, _SUM_ROW_FMT,
            _fi(r.year,4), _fi(r.age,4), _fi(r.tpa,6), _fi(r.ba,4), _fi(r.sdi,5), _fi(r.ccf,4), _fi(r.topht,4), _ff(r.qmd,5),
            _fi(r.cuft,6), _fi(r.mcuft,6), _fi(r.scuft,6), _fi(r.bdft,6),
            _fi(r.rem_tpa,6), _fi(r.rem_cuft,6), _fi(r.rem_mcuft,6), _fi(r.rem_scuft,6), _fi(r.rem_bdft,6),
            _fi(r.at_ba,4), _fi(r.at_sdi,5), _fi(r.at_ccf,4), _fi(r.at_topht,4), _ff(r.at_qmd,5),
            _fi(r.period,6), _fi(r.accretion,5), _fi(r.mortality,6), _ff(r.mai,6),
            _fi(r.fortype,3), _fi(r.sizecls,1), _fi(r.stockcls,1))
    end
    return io
end

# =============================================================================
# CSV form of the .sum — the modern, named-column, machine-readable summary (the
# output analog of the input .tre→.csv / .key→.yaml modernization). Same data as the
# fixed-column .sum (columns documented in docs/guide/FORMATS.md §4), flattened across stands
# with a leading StandID/MgmtID so it loads straight into pandas/R/a spreadsheet.
# =============================================================================
"Named-column header for the summary CSV (StandID/MgmtID/Title + the SUMOUT columns)."
const SUM_CSV_HEADER = [
    "StandID", "MgmtID", "Title", "Year", "Age", "Tpa", "BA", "SDI", "CCF", "TopHt", "QMD",
    "TCuFt", "MCuFt", "SCuFt", "BdFt", "RTpa", "RTCuFt", "RMCuFt", "RSCuFt", "RBdFt",
    "ATBA", "ATSDI", "ATCCF", "ATTopHt", "ATQMD", "PrdLen", "Accret", "Mort", "MAI",
    "ForType", "SizeCls", "StkCls"]

_sumf1(x) = @sprintf("%.1f", Float64(x))   # the float columns (QMD/ATQMD/MAI) print like the .sum
# Minimal CSV quoting: wrap in double-quotes (and double any embedded quote) iff the field
# carries a comma / quote / newline. The Title (the STDIDENT description) can contain commas.
_csvq(s) = (t = String(s); occursin(r"[\",\n]", t) ? '"' * replace(t, '"' => "\"\"") * '"' : t)

"Render one `SummaryRow` as a CSV row (SUM_CSV_HEADER order) for stand `sid`/`mid`/`title`."
function sum_csv_row(sid::AbstractString, mid::AbstractString, title::AbstractString, r::SummaryRow)
    join((_csvq(sid), _csvq(mid), _csvq(title),
          r.year, r.age, r.tpa, r.ba, r.sdi, r.ccf, r.topht, _sumf1(r.qmd),
          r.cuft, r.mcuft, r.scuft, r.bdft, r.rem_tpa, r.rem_cuft, r.rem_mcuft, r.rem_scuft, r.rem_bdft,
          r.at_ba, r.at_sdi, r.at_ccf, r.at_topht, _sumf1(r.at_qmd),
          r.period, r.accretion, r.mortality, _sumf1(r.mai), r.fortype, r.sizecls, r.stockcls), ',')
end

"""
    write_sum_csv(io, stands)

Write the summary CSV: the header then, for each `(stand_id, mgmt_id, title, rows)` in `stands`,
one line per `SummaryRow`. `stands` is a vector of such 4-tuples (one per projected stand). The
`Title` (the STDIDENT description that the fixed-column .sum drops) is carried as its own column.
"""
function write_sum_csv(io::IO, stands)
    println(io, join(SUM_CSV_HEADER, ','))
    for (sid, mid, title, rows) in stands
        for r in rows
            println(io, sum_csv_row(String(sid), String(mid), String(title), r))
        end
    end
    return io
end

"""
    write_sum_header(io, nperiods, stand_id, mgmt_id, sample_wt, variant, date, time, nplots)

Write the per-stand `-999` header line that precedes the period rows.
"""
# Fortran E15.7 edit descriptor: value = 0.DDDDDDD·10^p (0.1≤|m|<1), 7 mantissa digits, 2-digit exponent,
# right-justified in width 15. FVS's .sum header sample-weight uses this — NOT C %15.7E (which prints
# D.DDDDDDD·10^(p-1), 8 sig digits): 11.0 → Fortran "0.1100000E+02" vs C "1.1000000E+01". (io-serialization #2)
_fortran_e15_7(x::Real) = lpad(_fortran_e7(Float64(x)), 15)

# 0.DDDDDDDE±XX: gfortran rounds the exact binary value, a tie to the even digit (6003.9375 ⇒ 0.6003938E+04).
function _fortran_e7(x::Float64)
    x == 0.0 && return "0.0000000E+00"
    c = @sprintf("%.6e", abs(x)); p = parse(Int, c[10:end]) + 1
    return @sprintf("%s0.%s%sE%s%02d", x < 0 ? "-" : "", c[1:1], c[3:8], p < 0 ? "-" : "+", abs(p))
end

function write_sum_header(io::IO, nperiods::Integer, stand_id::AbstractString,
                          mgmt_id::AbstractString, sample_wt::Real, variant::AbstractString,
                          date::AbstractString, time::AbstractString, nplots::Integer; cisn::AbstractString = "           ", rev::AbstractString = FVS_VERSION_DATE)
    # sumout.f FORMAT 2 ('-999',I5,1X,A26,1X,A4,E15.7,5(1X,A),I3): the I5/I3 overflow to asterisks like the row fields
    @printf(io, "-999%s %-26s %-4s%s %-2s %-10s %-8s %-10s %-11s%s\n",
        _fi(nperiods, 5), stand_id, mgmt_id, _fortran_e15_7(Float32(sample_wt)), variant, date, time,
        rpad(rev, 10), cisn, _fi(nplots, 3))
    return io
end

# DENSE again for a report: until something re-sorts IND, the first cycle's PCT follows CRATET's IND (it decides equal DBHs).
_density_report!(s) = compute_density!(s; cratet_ind = s.control.cycle == Int32(0) && !s.density.ind_resorted)

"""
    write_sum_file(io, state; period=5, stand_id="", mgmt_id="NONE",
                   sample_wt=nothing, variant="SN", date="", time="", header=true)

Run the full projection and write the complete `.sum` table: the `-999` header
(when `header`) plus one period row per cycle. Each row's start-of-period stats
come from `summary_row` at that cycle; the growth columns (accretion/mortality)
come from `grow_cycle!` advancing to the next period. The final cycle has no
growth period. Cumulative removed merch volume feeds MAI. Requires `state` set up
through `setup_growth!` + `compute_forest_type!` + `compute_volumes!`.
"""
# FVS forms the .sum volume totals by turning each per-tree volume into a per-acre value IN PLACE
# (CFV(I)=CFV(I)*PROB(I), fvs.f:221 at the inventory / gradd.f:303 each cycle), PCTILE-ing those, then dividing
# back (CFV(I)=CFV(I)/PROB(I), fvs.f:269 / gradd.f:350). In REAL*4 (v·p)/p is not always v, so every downstream
# reader of the per-tree arrays before the next VOLS — the FVS_TreeList/CutList rows, the next cycle's CUTS
# removals, ECHARV — sees the round-tripped value (e.g. MCFV 25.0 → 24.999998). gradd.f divides only when
# PROB>0 and round-trips the biomass/carbon arrays only under LFIANVB; the inventory pass (fvs.f) does all of them.
function _vol_prob_roundtrip!(s::StandState, cycle0::Bool)
    t = s.trees
    rt(v::Float32, p::Float32) = (v * p) / p
    bio = cycle0 || s.control.fia_nvb
    # ON: canada/on vols.f never loads MCFV/SCFV — its merch volume lives only in the WK1 scratch (the metric
    # FVS_TreeList MCuM binds WK1·FT3toM3, dbstrls.f:346), which the gradd.f/fvs.f PROB round trip does not touch;
    # jl's merch_cuft_vol carries that WK1. A PROB=0 record keeps CFV·0 = BFV·0 = 0 (the divide-back is PROB>0-only).
    # BC likewise: canada/bc vols.f:167 loads only WK1(I)=VM (no MCFV), so the BC merch volume is not round-tripped
    # (MEASURED FVSbc_dbfix YSM029-250 FVS_TreeList_Metric MCuM: jl 1 ULP off on 57 live rows from 2028).
    # A record whose PROB is 0 (killed outright this cycle): the multiply leaves V·0 = 0 and gradd.f:347-351 divides
    # back only `IF (PROB(I).GT.0.0)`, so CFV/BFV/MCFV/SCFV (and, under LFIANVB, the biomass/carbon arrays) are 0 for
    # every variant — the FVS_TreeList reports 0 volume for such rows (MEASURED live FVScs 66519757010661 2022: TPA 0 /
    # MortPA 0.71 PO record, TCuFt 0 live, 4.2 jl), and vols.f `IF(P.LE.0.0) GO TO 200` never refills them.
    _on = s.variant isa Ontario
    _wk1 = _on || s.variant isa BritishColumbia
    @inbounds for i in 1:t.n
        p = t.tpa[i]
        if !(p > 0f0)
            t.cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; t.saw_cuft_vol[i] = 0f0
            _wk1 || (t.merch_cuft_vol[i] = 0f0)
            if bio
                t.abvgrd_bio[i] = 0f0; t.merch_bio[i] = 0f0; t.cubsaw_bio[i] = 0f0; t.foliage_bio[i] = 0f0
                t.abvgrd_carb[i] = 0f0; t.merch_carb[i] = 0f0; t.cubsaw_carb[i] = 0f0; t.foliage_carb[i] = 0f0
            end
            continue
        end
        t.cuft_vol[i] = rt(t.cuft_vol[i], p);         t.bdft_vol[i] = rt(t.bdft_vol[i], p)
        _wk1 || (t.merch_cuft_vol[i] = rt(t.merch_cuft_vol[i], p))
        t.saw_cuft_vol[i] = rt(t.saw_cuft_vol[i], p)
        if bio
            t.abvgrd_bio[i] = rt(t.abvgrd_bio[i], p);   t.merch_bio[i] = rt(t.merch_bio[i], p)
            t.cubsaw_bio[i] = rt(t.cubsaw_bio[i], p);   t.foliage_bio[i] = rt(t.foliage_bio[i], p)
            t.abvgrd_carb[i] = rt(t.abvgrd_carb[i], p); t.merch_carb[i] = rt(t.merch_carb[i], p)
            t.cubsaw_carb[i] = rt(t.cubsaw_carb[i], p); t.foliage_carb[i] = rt(t.foliage_carb[i], p)
        end
    end
    return s
end

"""
    GrowCycle

What TREGRO's parts hand to each other (`grow_increments!`, `grow_update!`, `grow_establish!`): plain data only, so that a cycle can stop
between them (stop points 5 and 6, base/gradd.f) and be written to a restart file.
"""
mutable struct GrowCycle
    fint::Float32
    nlive::Int                              # records before tripling
    old_tpa::Vector{Float32}                # their PROB at the start of the cycle
    ind_key::Vector{Float32}                # the DBH key of the last RDPSRT
    cratet_ind0::Union{Nothing,Vector{Int32}}
    tripled::Bool                           # tripled inside `mortality_and_fire!`
    rd_fire_post::Bool
    cover_on::Bool
    at_avh::Float32; at_ba::Float32; at_relden::Float32      # ATAVH ATBA ATCCF
    crown_sdi::Float32                      # SDIAC
    acc_tot::Float32; mort_tot::Float32     # OACC(7) OMORT(7)
end

"""
    SumRun

One stand's projection as `write_sum_file` runs it, split so that it can be advanced one cycle at a time: `sum_begin`
(everything before fvs.f's cycle loop), then `sum_step!(run, c)` for c = 0…ncyc (the start-of-cycle row of cycle c+1 and, for
c < ncyc, that cycle's TREGRO). `kw` holds what the loop only reads, the other fields what one cycle hands to the next.
Nothing is suspended between two steps, so a `SumRun` can be copied (the PPE replicates stands in mid-run, HVREPS / PPEVMI) or
written to a file (PPE PAUSE) together with its StandState.

A step itself has seven parts, `sum_part1!` … `sum_part7!`, cut where FVS has its stop points 1 to 6 (base/grincr.f, base/gradd.f).
`sum_advance!` runs the next part. What the parts hand to each other is in `row`, `per`, `rem`, `fire_now`, `held` and `gc`: also plain
data, so that a stand can stop inside a cycle (src/api/session.jl) and be written to a restart file. The other fields change only when
the step is complete (`held` has them until then).
"""
mutable struct SumRun{I<:IO,K<:NamedTuple}
    io::I
    s::StandState
    kw::K
    snaginit_pending::Bool
    maiflg::Bool
    newstd::Bool
    agelst::Int
    totrem::Float32
    cc_prev::Bool
    prev_increment::Float32
    prev_rem_scuft::Int
    s2b::Any
    s2a::Any
    s2pend::Any
    s2acc::Tuple{Float32,Float32}
    s2tr::Vector{Float32}
    c::Int                                  # the step that is running, and its next part (1 = the step has not begun)
    part::Int
    row::Any                                # this step's SummaryRow
    per::Int                                # the length of its cycle
    rem::Any                                # what CUTS removed
    fire_now::Bool                          # an FFE fire is due in this cycle
    held::Any
    gc::Union{Nothing,GrowCycle}
    dest::Any                               # (io, header arguments): the rows go to `io` after a header that waits for the number of cycles
end

function sum_begin(io::IO, s::StandState; period::Int = 5,
                        stand_id::AbstractString = "", mgmt_id::AbstractString = "NONE",
                        sample_wt = nothing, variant::AbstractString = "SN",
                        date::AbstractString = "", time::AbstractString = "", header::Bool = true,
                        collect_rows::Union{Nothing,Vector} = nothing, cycle_hook = nothing,
                        compute_collect::Union{Nothing,Vector} = nothing,
                        cutlist_collect::Union{Nothing,Vector} = nothing,
                        atrtlist_collect::Union{Nothing,Vector} = nothing,
                        carbon_collect::Union{Nothing,Vector} = nothing,
                        potfire_collect::Union{Nothing,Vector} = nothing,
                        hrvcarbon_collect::Union{Nothing,Vector} = nothing,
                        climate_collect::Union{Nothing,Vector} = nothing,
                        canprof_collect::Union{Nothing,Vector} = nothing,
                        strclass_collect::Union{Nothing,Vector} = nothing,
                        dm_collect::Union{Nothing,Vector} = nothing,
                        dm_top4::Vector{Int} = Int[],
                        summary2_collect::Union{Nothing,Vector} = nothing,
                        wwpb_barrier = nothing, dbs_out = nothing)
    build_cycle_schedule!(s)                 # ensure the IY boundary-year array is current (idempotent)
    met = _metric_variant(s.variant)
    ncyc = Int(s.control.ncycle_eff)         # rows = ncyc + 1 (inventory + each cycle, post-CYCLEAT)
    ncyc < 1 && (ncyc = Int(s.control.ncycle))
    # FFE Stand Carbon Report (CARBREPT): carbon_on gates only the REPORT-row collection. The per-cycle
    # fuel DYNAMICS (below) run for any FFE-active stand.
    # Event-monitor FFE functions (POTFLEN, FUELLOAD, CARBSTAT, …) read the FMPOFL/FMCRBOUT COMMON FVS fills every FMMAIN
    # whether or not the PotFire/Carbon reports are requested: collect them privately when only the event monitor needs them.
    ev_ffe = s.fire !== nothing && s.fire.active && _ev_ffe_used(s)
    # (USECFIM: FMPOFL's CFIM runs move the plume path length a later fire starts from, reported or not)
    (ev_ffe || (s.fire !== nothing && s.fire.active && (s.control.cfim.on || s.variant isa SouthCentralOregon))) && potfire_collect === nothing && (potfire_collect = Any[])
    ev_ffe && carbon_collect === nothing && :CARBSTAT in s.control.ev_x.uses && (carbon_collect = Any[])
    carbon_on = carbon_collect !== nothing && s.fire !== nothing && s.fire.active
    # FFE surface-fuel dynamics (decay + snag falldown + crown-lift → down wood) run EVERY cycle for any
    # FFE-active stand, exactly as FVS fmmain.f does — NOT only when the Carbon report is on. The down-
    # wood pools (FireState.cwd) feed FMCFMD's (SMALL,LARGE) fuel-model selection, so a SIMFIRE stand's
    # fire behavior depends on them having evolved since inventory. The prior carbon-only gate froze cwd
    # at the inventory value (fire_fuel9 2005 sm=7.02 == 1990, vs FVS's accumulated 9.19), which selected
    # fuel model 5 over 12 and gave byram 2905 vs FVS's 4194 (~6× low on the FM5 component).
    # FFE dynamics require the variant's fuel tables to be ported; a variant still building its growth port
    # (e.g. NC/Klamath) has no ffe_fuel_live yet ⇒ FFE stays inert (no snag seeding / fuel dynamics) rather
    # than erroring. Ported variants all have fuel tables ⇒ unaffected.
    # `ffe_fuel_live` is the EASTERN (SN/NE/CS/LS) live-fuel table; the WESTERN variants (NC and the CR
    # family) carry their live+dead fuel in their own cover-type/top-2 loaders, so their ffe_fuel_live is
    # empty — but their FFE fuel loop MUST still run. Without NC here, ffe_on was false ⇒ the per-cycle
    # ffe_fuel_update! + fire_smlg were SKIPPED ⇒ the fire sampled an unaccumulated ~empty down-wood pool
    # (fire_smlg=(0.37,0) vs the real cwd ~10) ⇒ wrong fuel-model weights / under-fire. (The CR-family
    # variants likely share this latent run_keyfile gap — validate + fold them in separately.)
    # EastCascades (like NC/the CR family) carries its live+dead fuel in its own single-cover-type loaders
    # (ec_live/dead_fuel_loading), so its ffe_fuel_live is empty — but its FFE fuel loop MUST still run, else
    # the per-cycle ffe_fuel_update! + fire_smlg stash are skipped ⇒ the SIMFIRE samples a (0,0) down-wood
    # point ⇒ FMDYN drops the natural-fuel model (ect01_ffe FMD-set {6,9} vs live {9,10,6}) ⇒ under-fire.
    # (Unlike WC/PN/CA/WS whose crown fire dominates and masks the fuel-model weights, EC's is a SURFACE fire.)
    # IE/KT (InlandEmpire/Kootenai) carry their live+dead fuel in their own COVTYP loaders (ie_live/dead_
    # fuel_loading), so ffe_fuel_live is empty — but the FFE fuel loop MUST still run, else the per-cycle
    # ffe_fuel_update! + fire_smlg stash are skipped ⇒ the SIMFIRE samples an empty (0,0) down-wood point ⇒
    # FMCFMD falls back to fuel model 8 (byram ~370 vs the accumulated-fuel ~637 on crown-prone dense stands)
    # ⇒ under-fire. Folded in with the decay-table fix (ie/fmvinit.f DKR is decay-class-INDEPENDENT, _FM_DKR_NR)
    # so the accumulated fine fuel matches the oracle rather than over-retaining ~2.2×. (The rest of the CR
    # family — CR/EM/CI/TT/UT/WC/PN/CA/WS — shares this latent gap; fold them in + validate separately.)
    # BM (bm/fmcba.f bm_live/dead_fuel_loading + bm/fmvinit.f DKR, both ported) folded in: without it the BM
    # SIMFIRE sampled a (0,0) down-wood point ⇒ FMDYN picked model 8 alone (live 10+12 at SMALL 1.58/LARGE
    # 29.87) ⇒ flame 0.8 ft SURFACE vs live 11.5 ft PASSIVE ⇒ catastrophic under-kill (41134029010497:
    # 1078→222 TPA vs live 1078→1).
    ffe_on = s.fire !== nothing && s.fire.active &&
             (!isempty(s.coef.ffe_fuel_live) || s.variant isa Klamath || s.variant isa EastCascades ||
              s.variant isa SouthCentralOregon || s.variant isa OregonCoast || s.variant isa Olympic ||
              s.variant isa InlandEmpire || s.variant isa Kootenai ||
              s.variant isa BlueMountains || _ffe_west_vol(s.variant) ||
              s.variant isa WestCascades || s.variant isa PacificNorthwest || s.variant isa SoutheastAlaska ||
              s.variant isa CentralCalifornia || s.variant isa WestSierra)   # OC/OP live fuel in fire_fuel_covtype_live.csv (non-reserved) ⇒ ffe_fuel_live empty
    # WC/PN (wc/pn fmmain.f run FMSDIT + the annual FMSNAG/FMCWD/FMCADD loop like every FFE variant) were off this
    # list ⇒ no inventory snags, no fuel dynamics: pnt01 stand 4's 2003 SIMFIRE sampled SMALL/LARGE 0.46/0.00 vs live
    # 3.79/11.65 ⇒ fuel models 2/5 instead of live 5/10 (FMDYN 0.66/0.34), flame 4.33 vs 6.09 ft, 2013 TPA 127 vs 71.
    # CA/WS (ca|ws/fmmain.f: FMSDIT + the same annual FMSNAG/FMCWD/FMCADD loop) were off it too once their live fuel moved
    # to the top-2 cover loaders (af607b99, ffe_fuel_live empty): no inventory snags (WS 7689156010901 Standing_Dead 0 vs
    # live 10.61, Belowground_Dead 0 vs 3.37) and no down-wood dynamics.
    # CI/TT/UT/CR (ci/tt/ut/cr fmsdit.f + FMSNAG/FMCWD/FMCADD, the same annual loop as IE/EM) were off this list ⇒ no
    # inventory snags and no fuel dynamics: S248112 no-fire DDW 2.40 flat vs live 4.65→4.34 (CI), Standing_Dead 0.
    if ffe_on
        (dbg_any(s) && _mrep(s) !== nothing) && (_mrep(s).e[:tr_seed] = _tr_copy(s))    # FMSDIT books them in the first cycle
        ffe_seed_input_snags!(s)             # inventory snags from the input dead records (FMSADD ITYP=3)
        fill!(s.fire.crown_lift_annual, 0f0)
        snapshot_ffe_oldcrown!(s)            # FMOLDC at inventory: gives the 1st cycle's crown-lift a valid
                                             # OLDCRW (else the 1st cycle's fine down-wood is lost; DDW gap)
    end
    # SNAGINIT (act 2522, FMSADD) is a SCHEDULED activity that FVS runs in FMMAIN DURING cycle 1, AFTER the
    # inventory carbon report — NOT at inventory like the input dead-tree snags. So the user snags first appear
    # in cycle-1's report (live net01 SnagDet is empty at the inventory year; the SNAGINIT cohort shows up the
    # next cycle). Defer the add to the start of the first growing cycle.
    snaginit_pending = ffe_on
    g = s.plot.gross_space
    # .sum header sample weight = SAMWT (s.plot.sample_weight), NOT gross_space. (gross_space
    # is the non-stockable expansion used for per-acre normalization below; SAMWT is the
    # stand's sampling weight, which FVS prints in the -999 header — e.g. 11, not 1.1.)
    sw = sample_wt === nothing ? s.plot.sample_weight : sample_wt
    sw < 0f0 && (sw = 1f0)              # not set and no points; a weight of 0 from the stand table stays 0 (dbsstandin.f:677, initre.f:337)
    tmoth = s.dftm isa DftmState && s.dftm.active       # it may change the number of cycles: write_sum_file writes the header last
    dest = header && tmoth ? (io, stand_id, mgmt_id, sw, variant, date, time) : nothing
    dest === nothing || (io = IOBuffer())
    if header && !tmoth
        write_sum_header(io, ncyc + 1, stand_id, mgmt_id, sw, variant, date, time, Int(s.plot.pi))
    end
    # MAI (evtstv.f:348-440 per cycle, disply.f:391 final row) — FVS's state machine, not a plain (merch+removed)/age:
    # MAIFLG=1 (MAI off for good) when the inventory age is 0 on a stocked stand or a later row finds the age reset to
    # 0 (ZERO=AGE−(IY(ICYC)−IY(ICYC−1))=0) without a new stand; NEWSTD=1 after a clearcut or on bare ground. TOTREM
    # adds the previous cycle's INTEGER merch removal IOSUM(9) only when the age advanced and the row's MAI is on,
    # restarts at an age decrease or a clearcut; the final row reads TOTREM without the last cycle's removal.
    maiflg = false; newstd = false; agelst = 0; totrem = 0f0
    cc_prev = false        # the last growing cycle's after-treatment values show a clearcut (evtstv.f:426-427)
    prev_increment = 0f0   # IOSUM(9) of the most recent growing cycle
    prev_rem_scuft = 0                          # last growing cycle's sawlog-cubic removal (IOSUM(22) carry)
    # DBSSUMRY2 (disply.f:427 / metric disply.f:574): the before-thin (grincr.f:243-296) and after-thin (grincr.f:318-333)
    # densities of each cycle, the cycle's OACC/OMORT, and the running removal sums TRTPA… (disply.f:346-352).
    s2_on = summary2_collect !== nothing
    s2b = nothing; s2a = nothing; s2pend = nothing; s2acc = (0f0, 0f0)
    s2tr = zeros(Float32, 5)
    kw = (; collect_rows, cycle_hook, compute_collect, cutlist_collect, atrtlist_collect, carbon_collect, potfire_collect, hrvcarbon_collect, climate_collect, canprof_collect, strclass_collect, dm_collect, dm_top4, summary2_collect, dbs_out, met, ncyc, ev_ffe, carbon_on, ffe_on, g, s2_on, tmoth, sw)
    # One type for every choice of outputs, or Julia would compile the steps again for each combination of tables (17 s).
    kw = NamedTuple{keys(kw),NTuple{length(kw),Any}}(values(kw))
    return SumRun(io, s, kw, snaginit_pending, maiflg, newstd, agelst, totrem, cc_prev, prev_increment, prev_rem_scuft, s2b, s2a, s2pend, s2acc, s2tr,
                  0, 1, nothing, 0, nothing, false, nothing, nothing, dest)
end

# FFE Stand Carbon Report row (FMCRBOUT, fmmain.f:206) — sampled at the FVS phase: AFTER FMBURN
# (fire kill + snag booking + consumption) but BEFORE UPDATE grows the stand. For a non-fire cycle
# that phase equals the cycle-top, pre-growth stand (sampled here). For a SIMFIRE cycle the row
# must be POST-fire, so defer it to grow_cycle!'s `carbon_hook` (fired right after the fire, on the
# post-fire cycle-start-size stand) — else the fire's snag/AGL/Released effects surface one row late.
# Carbon-Released-from-Fire: 0 unless a SIMFIRE burned in r.year (fmburn! records it in burn_reports);
# convert tons-C/ac → the report units (same factor as stand_carbon_report's pools, carbon.jl).
function _carb_row!(st::StandState, r, carbon_collect::Vector; vtrip::Bool = false)
    mr_snag_id!(st)
    rel = 0f0; tcon = 0f0
    if st.fire !== nothing
        @inbounds for br in st.fire.burn_reports
            br.year == Int(r.year) && (rel = br.released; tcon = get(br, :totcon, 0f0)::Float32)
        end
    end
    # PILEBURN (fmtret.f → FMCONS BTYPE=1) adds to the same BURNED(3,·) the fire's consumption goes to; FMDOUT/FMCRBOUT read the sums
    # (BIOCON(1) = litter+duff, BIOCON(2) = TOTCON − BIOCON(1), V(11) = BIOCON(1)·.37 + BIOCON(2)·.50) and BURNED(3,·) is zeroed after.
    if st.fire !== nothing
        pb = st.fire.user.pburned
        if any(!iszero, pb)
            b1 = pb[10] + pb[11]; tp = 0f0
            for j in 1:11; tp = tp + pb[j]; end
            rel = rel + (b1 * 0.37f0 + (tp - b1) * 0.50f0); tcon = tcon + tp
            fill!(pb, 0f0)
        end
    end
    uf = st.control.carbon_units == 1 ? 0.90718f0 / 0.4046945f0 :     # METRIC.F77 TItoTM / ACRtoHA
         st.control.carbon_units == 2 ? 0.90718f0 : 1f0
    # FVS_Fuels Consumed = NINT(TOTCON) of the fire burned in this FMDOUT year (fmdout.f:269/403)
    fl = merge(ffe_fuel_loadings(st; vtrip = vtrip), (consumed = tcon,))
    # FMDOUT TONREM = TONRMS+TONRMH+TONRMC → Biomass_Removed; BIOREM(1) += TONRMS+TONRMC, BIOREM(2) = TONREM;
    # TONRMS/H/C zeroed (fmdout.f:274-291). FMCRBOUT V(10) = BIOREM(1) (Jenkins) or BIOREM(2) (FFE), ×0.5 and the
    # ICMETRC unit factor like every pool, then BIOREM zeroed (fmcrbout.f:136-141, :156-171, :198-199).
    crb = stand_carbon_report(st; vtrip = vtrip); v10 = 0f0
    if st.fire !== nothing
        fs = st.fire
        tonrem = (fs.tonrms + fs.tonrmh) + fs.tonrmc
        fs.biorem1 = (fs.biorem1 + fs.tonrms) + fs.tonrmc
        fl = merge(fl, (removed = tonrem,))
        v10 = (st.control.carbon_method == 1 ? fs.biorem1 : tonrem) * 0.50f0
        v10 = st.control.carbon_units == 1 ? v10 * _TITOTM / _ACRTOHA :
              st.control.carbon_units == 2 ? v10 * _TITOTM : v10
        fs.tonrms = 0f0; fs.tonrmh = 0f0; fs.tonrmc = 0f0; fs.biorem1 = 0f0
    end
    crb = merge(crb, (removed = v10,))
    snags = snagout_window!(st) ? snag_detail(st) : nothing                  # fmsout.f:93 RETURN outside the window
    snags === nothing || mr_snag_list!(st, r.year, snags)
    push!(carbon_collect, (r.year, crb, fl,
                           snag_summary(st), ffe_down_wood(st),
                           # fmcrbout.f:166-171 V(11)*TItoTM/ACRtoHA, evaluated left to right (not ×(TItoTM/ACRtoHA))
                           st.control.carbon_units == 1 ? (rel * 0.90718f0) / 0.4046945f0 : rel * uf,
                           snags))
end

"""
    sum_misprt!(run, s, year, c)

MISPRT at the inventory (fvs.f:337) and after each cycle (fvs.f:410), here at the top of step `c`. A landscape writes the rows before a policy splits
the stand between two steps (`hvreps`), so that its parts share the one table; `:misprt` holds the year written then.
"""
function sum_misprt!(run::SumRun, s::StandState, year::Int, c::Int)
    (; dm_collect, dm_top4) = run.kw
    ((dm_collect !== nothing || rpt_on(s)) && _dm_report_active(s)) || return
    m = _mrep(s); m !== nothing && pop!(m.e, :misprt, nothing) == year && return
    _density_report!(s)
    # MISMRT projects the mortality over the FINT then in COMMON: at the inventory (fvs.f:337, before any GRINCR) the GROWTH /
    # DG_MEASURE period or grinit's default, later (fvs.f:410, after TREGRO) the length of the cycle just grown.
    perdm = c == 0 ? inventory_fint(s) : cycle_period_at(s.control, c - 1)
    rep = mistletoe_report(s; fint = Float32(perdm), top4 = dm_top4, nage = stand_age_at(s, year))
    dm_collect === nothing || push!(dm_collect, (year, rep))
    mr_mistletoe!(s, year, rep, dm_top4; lstart = c == 0)
    return
end

"""
    sum_step!(run, c; wwpb_barrier) -> Bool

Cycle `c` of the stand (0 = the inventory row): see `SumRun`. `false` when a fatal error ended the projection.
"""
function sum_step!(run::SumRun, c::Int; wwpb_barrier = nothing)
    run.c = c; run.part = 1
    while true
        r = sum_advance!(run; wwpb_barrier)
        r == 0 && return true
        r < 0 && return false
    end
end

"""
    sum_advance!(run; wwpb_barrier) -> Int

Runs the next part of step `run.c`. Returns 1 to 6 when it ended at that stop point of base/grincr.f or base/gradd.f, 0 when the step is
complete (`run.c` is then the next one) and -1 after a fatal error.
"""
function sum_advance!(run::SumRun; wwpb_barrier = nothing)::Int
    k = run.part
    wwpb_barrier === nothing && run.s.wwpb !== nothing && (wwpb_barrier = wwpb_one_seam!(run))      # the pine beetle of an ordinary run
    ok = k == 1 ? sum_part1!(run) : k == 2 ? sum_part2!(run) : k == 3 ? sum_part3!(run, wwpb_barrier) : k == 4 ? sum_part4!(run) :
         k == 5 ? sum_part5!(run, wwpb_barrier) : k == 6 ? sum_part6!(run) : sum_part7!(run, wwpb_barrier)
    ok || return -1
    # the last step has no cycle: its row, the reports, then the end
    if k == 7
        run.part = 1; run.c += 1; run.row = nothing; run.rem = nothing; run.held = nothing; run.gc = nothing
        return 0
    end
    run.part = k + 1
    return run.c == run.kw.ncyc ? sum_advance!(run; wwpb_barrier) : k
end

"The start-of-cycle row, the reports of the cycle before, SETSITE and SSTAGE: up to stop point 1."
function sum_part1!(run::SumRun)
    c = run.c; s = run.s
    (; cycle_hook, strclass_collect, dm_collect, dm_top4, summary2_collect, dbs_out, met, ncyc, g, s2_on) = run.kw
    (; maiflg, newstd, agelst, totrem, cc_prev, prev_increment, s2pend) = run
    # The inventory row / cycle-0 TreeList read the density CRATET's final DENSE left (cratet.f:578, over CRATET's
    # IND — IND1-seeded RDPSRT(.FALSE.), or the :257 identity RDPSRT(.TRUE.) with dead records), the same state the
    # first grow_cycle! rebuilds before DGDRIV. The setup pass used a fresh sort, so equal-DBH trees swapped their
    # PCT/PTBAL (MEASURED FVSem_g16 196420598020004 2012: 33 BAPctile/PtBAL cells permuted among tied records).
    c == 0 && compute_density!(s; cratet_ind = _fvs_ind_lifecycle(s.variant))
    # Every FMDOUT ends with TONRMS = TONRMH = TONRMC = 0 (fmdout.f:273-275), whatever is reported; `_carb_row!` does so only for the
    # reports it is asked for, and CUTS without a cut leaves TONRMH alone
    s.fire === nothing || (s.fire.tonrms = 0f0; s.fire.tonrmh = 0f0; s.fire.tonrmc = 0f0)
    compute_forest_type!(s)
    last = c == ncyc
    update_cccoef!(s, 1)        # SSTAGE(1, ICYC) entry (grincr.f:251 / fvs.f:459): CCADJ activities of the cycle
    per::Int = last ? 0 : cycle_period_at(s.control, c)   # THIS cycle's length (varies w/ TIMEINT/CYCLEAT)
    # main columns reflect the start-of-cycle (pre-thin) stand.
    # MAI terminal-row quirk (evtstv.f:414 + disply.f:392): intermediate rows accumulate
    # removed merch with a one-cycle lag, but the FINAL row's MAI is loaded from the
    # un-incremented TOTREM — i.e. it EXCLUDES the last growing cycle's removal.
    age_c = _summary_age(s); mai_zero = false; zero_c = -1
    if c == 0                                                   # evtstv.f:356-377 (ICYC=1)
        if age_c <= 0
            mai_zero = true
            stand_tpa(s) == 0f0 ? (newstd = true) : (maiflg = true)
        end
    elseif !last                                                # evtstv.f:384-400
        zero_c = age_c - cycle_period_at(s.control, c - 1)
        age_c < agelst && (totrem = 0f0)
        if zero_c == 0 || (maiflg && !newstd)
            mai_zero = true
            newstd || (maiflg = true)
        elseif age_c > agelst
            totrem += prev_increment
        end
    else                                                        # disply.f:391 (IOSUM(2)=AGE)
        mai_zero = maiflg || age_c <= 0
    end
    r = summary_row(s; period = per, total_removed_merch = totrem, cycle0 = c == 0,
                    final_row = last, mai_zero = mai_zero)
    s.control.ev_prev_row = s.control.ev_row             # EVTSTV group 3 reads IOSUM(·,ICYC−1) (evtstv.f:466-480)
    s.control.ev_row = r
    s.control.ev_x.api === nothing || api_sum_begin!(s.control.ev_x.api::ApiCommon, c + 1, r)                       # src/api
    # COVER (report-only): the inventory CVBROW + CVCNOP (fvs.f:298-314), then each cycle end's CVCNOP (gradd.f:261; its
    # CVBROW ran in grow_cycle! before ESNUTR). FINT as CVCBMS sees it: at the inventory still the GROWTH/DG_MEASURE
    # period (initre.f:831, dbsstandin.f:701; default grinit.f), later the grown cycle's length (grincr.f:65-66).
    if c == 0 && s.cover !== nothing && s.cover.active
        _density_report!(s)
        cover_cvbrow!(s.cover, s, s.plot.basal_area, s.plot.relative_density; lstart = true)
        cover_cvcnop!(s.cover, s, inventory_fint(s)); dbg_stats_head!(s); put_stats!(s)
    end
    c == 0 && mr_inventory!(s, Int(r.year), inventory_ifint(s))
    # DISPLY after the previous cycle's TREGRO (fvs.f:400): DBSSUMRY2's row of that cycle, with the classes FORTYP just
    # computed for this row (ISZCL/ISTCL; the metric build also binds the current IFORTP) — before this cycle's EVMON.
    if s2_on && s2pend !== nothing
        append!(summary2_collect, summary2_rows(s2pend..., r.sizecls, r.stockcls, r.fortype; met = met,
                                                east = s.variant isa Ontario, g = g))
        s2pend = nothing
    end
    if c > 0 && !last                                           # evtstv.f:426-434
        cc_prev && (newstd = true; totrem = 0f0)
        zero_c == 0 && stand_tpa(s) == 0f0 && (newstd = true)
    end
    last || (agelst = age_c)
    _vol_prob_roundtrip!(s, c == 0)   # fvs.f:221/269 (cycle 0) / gradd.f:303/350: per-tree V·PROB ... /PROB
    # per-cycle hook (DBS TreeList): the start-of-cycle (pre-thin) tree list at year r.year.
    # `c` is the cycle index (0 = inventory) — dbstrls.f emits input dead records only at cycle 0.
    # dbstrls.f binds PrdLen = IFINT: at the end of FVS cycle ICYC (year IY(ICYC+1) = jl cycle c's start) that is
    # the FINT of the cycle just grown (jl c−1) — so the terminal list reports the last cycle's length, not the
    # .sum final row's 0; the inventory list (c=0, before any growth) carries the first cycle's FINT.
    mr_tree_lists!(s, 1, c)
    cycle_hook === nothing || cycle_hook(s, r.year, c == 0 ? per : cycle_period_at(s.control, c - 1), c)
    s.control.fvb.trldb != 0 && fiavbc_trl_capture!(s, r.year, c)   # fvs.f:339/423 DBS_FIAVBC_TRLS after PRTRLS(1)
    # Test-only observer (tiered suite bit-identity snapshots, test/harness/tiered/snapshot.jl): a callback in the
    # CURRENT TASK's local storage sees the same start-of-cycle state. Task-local ⇒ safe when stands run on
    # parallel tasks; absent ⇒ one Dict lookup per summary row, no effect on the simulation.
    let snap = get(task_local_storage(), :fvsjl_snapshot_hook, nothing)
        snap === nothing || snap(s, r.year, c)
    end
    if c > 0 && s.cover !== nothing && s.cover.active                    # COVER's CVCNOP of the cycle end (gradd.f:261)
        compute_density!(s)
        tr_fill!(() -> cover_cvcnop!(s.cover, s, cycle_period_at(s.control, c - 1)), s)
    end
    # A SIMFIRE cycle: the fire (inside grow_cycle!'s mortality_and_fire!) must consume + snag the
    # START-of-cycle fuels, so this cycle's pre-grow ffe_fuel_update! is WITHHELD and its period handed
    # to grow_cycle! (run post-fire, FVS FMBURN→annual-loop order). The carbon row is likewise deferred
    # to the post-fire `carbon_hook`. (`fire_cycle` adds the carbon-report gate.)
    # FVS_DM_* dwarf-mistletoe summary (misprt.f MISPRT, fvs.f:337/410 — before the next EVMON): the START-OF-CYCLE stand state; the DM
    # mortality columns project the cycle's mortality (MISMRT) over this cycle's length. NAGE advances
    # with the report year (IAGE + year − inventory year). Collected only on DM-infected stands.
    dbg_any(s) && _tr_misprt(s, c == 0)
    sum_misprt!(run, s, Int(r.year), c)
    # RDMN1(2) and RDPR (fvs.f:356, before the cycle loop): RD's COMPRS (+ the manual RDSETP) precedes everything of cycle 1:
    # SSTAGE, EVMON, RDMN2 and CUTS (grow_cycle!'s own call is then a no-op).
    dbg_any(s) && tr_late_release!(s, c == 0 ? (:tr_svstart,) : (:tr_rdpr, :tr_br))      # before FVSSTD: SVSTART (fvs.f:333-337), after a cycle RDPR and BRPR (:404-417)
    dbg_sdicls!(s)                                             # FVSSTD (fvsstd.f:80), fvs.f:344/:424
    if last                                                    # fvs.f:441-457
        dbg_icyc!(s, c + 1); dbg_sdicls!(s)
    end
    s.control.cycle == Int32(0) && (purge_inventory_dead!(s); rd_mn1_compress!(s))     # fvs.f:352, :356
    dbg_any(s) && tr_late_release!(s)
    # SETSITE and its RCON are the first thing GRINCR does (grincr.f:92-200): this cycle's SSTAGE (:251), EVMON and CUTS see
    # the new site, BAMAX and SDImax.
    c == 0 && dbg_evtstv_first!(s)                             # fvs.f:369
    if !last
        dbg_cycle!(s, c + 1)
        ev_opeval!(s, :grincr)
        apply_setsite!(s)
        if s.control.ev_x.api !== nothing                                     # done with, before a caller at stop point 1 can add to them
            s.control.setsite_cycle = s.control.cycle; mr_op_setsite!(s); apply_permafrost!(s)
        end
    end
    # FVS_StrClass (sstage.f → dbsstrclass.f): the SSTAGE structure classification, BEFORE-thin (Removal_Code
    # 0) at the cycle-top stand — grincr.f:251, ahead of EVMON(1,1) (grincr.f:270), so this cycle's SQLOUT sees it. The AFTER-thin (cd=1) row is captured post-cuts! below (non-last cycles).
    # dbsstrclass.f:122 writes no row when SSTAGE found no record over 0.00001 TPA (NTREES=0, sstage.f:220-233)
    c == 0 && mr_strclass_head!(s)
    if !last && dbg_any(s) && pop!(_mrep(s).e, :stop12, false)::Bool   # RDMN2 and FMSDIT (grincr.f:225, :227), else after EVMON: their text belongs ahead of the stop
        dbg_sec!(s, :rdmn2); root_disease_mn2!(s, Float32(per)); _sum_fmsdit!(s, run.kw.ffe_on && s.control.ev_x.api === nothing, run.kw.ffe_on)
        _mrep(s).e[:rdmn2_done] = true
    end
    last || dbg_grincr_sdi!(s, false)                          # grincr.f:235-248
    dbg_sec!(s, :sstage1)
    s.control.strclass_on && dbg_any(s) && (last ? dbg_sstage_last!(s) : dbg_sstage!(s, 1))
    if (strclass_collect !== nothing || mr_strclass_on(s)) && _sstage_ntrees(s) > 0
        _density_report!(s)
        rep = structure_report(s)
        strclass_collect === nothing || push!(strclass_collect, (Int(r.year), 0, rep))
        mr_strclass!(s, Int(r.year), 0, rep)
    end
    # Everything FVS has written since the previous cycle's FMMAIN EVTSTV(IYR) (fmmain.f:220) is in the database before
    # this cycle's EVMON(1,1) runs its dated SQLOUT/SQLIN: MISPRT/RDPR/PRTRLS(1)+FIAVBC (fvs.f:337-339/410-423), the
    # previous GRADD's CLAUESTB/ESNUTR/ECCALC (gradd.f:223-239), DISPLY's DBSCARBBIOSUMRY (disply.f:428) and the
    # grincr.f:251 SSTAGE row above (io/dbs_output.jl `_DBS_PRE_EVMON1`).
    dbs_write!(dbs_out, _DBS_PRE_EVMON1)
    run.row = r; run.per = per
    run.held = (; maiflg, newstd, agelst, totrem, s2pend, cc_prev, prev_increment, run.s2b, run.s2a, run.snaginit_pending)
    return true
end

"FMSDIT (grincr.f:227), before CUTS: FMCROW's height percentiles, FMPROB(I) = PROB(I) (fmsdit.f:81-84), HPCT, GROW and CROWNW(I,0:5) of the records."
function _sum_fmsdit!(s, run_it::Bool, ffe_on::Bool)
    k0 = dbg_sec!(s, :fmsdit)
    dbg_any(s) && _tr_fmsdit_head(s)
    run_it && (ffe_snapshot_hpct!(s); ffe_fmsdit_fmprob!(s); ffe_fmcrow!(s))
    (dbg_any(s) && ffe_on && s.control.cycle == Int32(0)) && _tr_fmsdit_snags(s)
    dbg_sec!(s, k0)
    return
end

"EVMON(1,1): between stop points 1 and 2."
function sum_part2!(run::SumRun)
    s = run.s; last = run.c == run.kw.ncyc
    # EVMON phase 1 (grincr.f:270) ahead of this cycle's activity queries: an IF/THEN event that fires now schedules its
    # activities (a SIMFIRE, a COMPUTE, a thin …) into this cycle before anything asks what is due (cuts!/grow_cycle!
    # call it too; it runs once per cycle).
    dbg_sec!(s, :evmon1)
    last || dbg_evmon_open!(s, 1)
    last || (ppe_hook!(s, 0); evmon!(s); ppe_hook!(s, 1))
    return true
end

"""
FMMAIN's reports for the year of row `r`, and `seam` as the caller of a fire-free cycle's FMMAIN has it: see the comments inside. Returns the
functions `(_ffe_reports!, _ev_snap)`.
"""
function _sum_ffe_reports(run::SumRun, fire_this_cycle::Bool)
    s = run.s; c = run.c; r = run.row; per = run.per; last = c == run.kw.ncyc
    (; carbon_collect, potfire_collect, canprof_collect, ev_ffe, carbon_on) = run.kw
    _carb_push(st; vtrip::Bool = false) = _carb_row!(st, r, carbon_collect; vtrip = vtrip)
    fire_cycle = carbon_on && fire_this_cycle
    # FFE reports (FMMAIN, gradd.f:118): FMCBA → FMSSUM/FMPOCR/FMPOFL/FMDOUT/FMCRBOUT run inside GRADD, AFTER this
    # cycle's CUTS (grincr.f:292 → cuts.f:1823 FMSCUT slash + YARDLOSS snags), so a thinned cycle reports the POST-
    # cut stand and the one-time dead-fuel load (fmcba.f:457) reads the post-cut FMTBA/PERCOV. Growing cycles run
    # this right after cuts! below; the final (post-projection) row keeps the cycle-top call (no cut happens).
    # `seam=true`: called from grow_cycle!'s FMMAIN seam (gradd.f:118) on FMMAIN's own tree list — after REGENT's direct
    # small-tree DBH/ICR and, in a tripling cycle, on the TRIPLEd records — so no virtual tripling and no DENSE (FVS's
    # BA/plot statistics at FMMAIN are still the post-CUTS DENSE's, grincr.f:311).
    # the report-time FFE COMMON for the event monitor's FMMAIN pass (FMCRBOUT CARBVAL, FMCHRVOUT, CWD, FLIVE)
    _ev_snap = function (st; vtrip::Bool = false)
        ce = (carbon_collect !== nothing && !isempty(carbon_collect) && carbon_collect[end][1] == r.year) ?
             carbon_collect[end] : nothing
        hrv = :CARBSTAT in st.control.ev_x.uses ? harvested_carbon_report(st, r.year, _fm_ichabt(st)) : nothing
        ev_fm_snap!(st, ce === nothing ? nothing : ce[2], ce === nothing ? 0f0 : Float32(ce[6]), hrv; vtrip = vtrip)
    end
    _ffe_reports! = function (; seam::Bool = false)
    # FMMAIN (and its FMCRBOUT/FMDOUT/FMSSUM reports) runs once per projection CYCLE (fvs.f cycle loop), never
    # for the post-projection final row — live FVS_Carbon/Fuels/SnagSum carry NUMCYCLE rows, no final year.
    if carbon_on && !fire_cycle && !last
        seam || _density_report!(s)
        _vt = !seam && _fm_will_triple(s)
        fmcba!(s; vtrip = _vt)       # FMCBA's TBA/TOTCRA walk the tripled FMPROB list too (fmcba.f:189-203)
        _carb_push(s; vtrip = _vt)   # FMMAIN runs on the tripled list in a tripling cycle
    end
    # FVS_PotFire / PotFire_East (FMPOFL, fmmain.f:194): once per FMMAIN year (never the post-projection row), on the
    # year-start FMCBA state. A SIMFIRE cycle reports the POST-fire stand (FMPOFL follows FMBURN) — deferred to the
    # grow_cycle! hook below, like the carbon report.
    if potfire_collect !== nothing && s.fire !== nothing && s.fire.active && !last && !fire_this_cycle
        seam || _density_report!(s)
        _vtp = !seam && _fm_will_triple(s)     # FMMAIN's FMCBA/FMPOCR run on the TRIPLEd list in a tripling cycle (fmcba.f:189-203)
        fmcba!(s; load_dead = (s.variant isa CentralRockies) ? s.fire.fuels_init : true, vtrip = _vtp)
        pfr = fmpofl_report(s, Int(r.year); cyclen = per, seam = false, vtrip = _vtp)   # FMEFF/FMPTRH at the FMMAIN seam below
        # FMPOFL's fatal FMGFMV (fmmain.f:196-198): FMSOUT/FMSSUM (and FMPOCR's profile, below) already wrote this year
        s.control.fatal && s.control.fatal_year == 0 && (s.control.fatal_year = Int32(r.year); s.control.fatal_snags = true)
        pfr === nothing || push!(potfire_collect, (r.year, pfr, c == 0))   # c==0 ⇒ ICYC 1 (DBSFMPFC)
    elseif s.fire !== nothing && s.fire.active && !last && !fire_this_cycle && fmshrub_variant(s.variant)
        # No PotFire report: FVS still runs FMBURN → FMCFMD3 → FMCFMD → FMSHRUB every FMMAIN (fmburn.f:246), which advances
        # the NC/WS/CA/OC shrub-delay state (LPRV89/PRV8/PRV9/FM89YR/LATSHRB). Make the same FMCBA + selection here.
        seam || _density_report!(s)
        fmcba!(s; vtrip = !seam && _fm_will_triple(s))
        select_fuel_models(s, fuel_moisture(1, s.variant); year = Int(r.year), shrub_phase = 1)
    end
    # FVS_CanProfile (fmpocr.f mode 2, fmmain.f:188): the PRE-growth (cycle-start inventory) canopy crown-fuel
    # profile — reported alongside FMPOFL, BEFORE this cycle's growth (distinct from the post-growth carbon path).
    # FMPOCR(ICALL=2) is an FMMAIN call: every cycle START, never the terminal projection row (live FVS_CanProfile has no row for it)
    # A SIMFIRE cycle reports the POST-fire profile (FMPOCR follows FMBURN in FMMAIN, fire-killed FMPROB and the scorch-shortened FMICR):
    # deferred to the post-fire hook below, like the carbon / PotFire reports.
    if canprof_collect !== nothing && s.fire !== nothing && s.fire.active && !last && !fire_this_cycle
        seam || _density_report!(s)
        push!(canprof_collect, (Int(r.year), canopy_crfill(s)))
    end
    ev_ffe && !last && !fire_this_cycle && !s.control.fatal && _ev_snap(s; vtrip = !seam && _fm_will_triple(s))
    end
    return _ffe_reports!, _ev_snap
end

"ECSTATUS, CUTS, the density after it and SSTAGE: between stop points 2 and 3."
function sum_part3!(run::SumRun, wwpb_barrier)
    s = run.s; c = run.c; r = run.row; per = run.per; last = c == run.kw.ncyc
    (; cutlist_collect, atrtlist_collect, strclass_collect, dbs_out, met, ffe_on, g, s2_on) = run.kw
    (; cc_prev, prev_increment, s2b, s2a) = run
    di(x) = trunc(Int, x + 0.5)
    run.fire_now = fire_this_cycle = !last && _ffe_kill_due(s)   # OPCYCL: cycle range contains fire_year
    last && _sum_ffe_reports(run, fire_this_cycle)[1]()
    if !last
        # FMSDIT (grincr.f:227, before CUTS): FMCROW's height percentiles for this cycle's CROWNW.
        hvproj = s.control.ev_x.ppe !== nothing && ppe_hvproj_trial(s)     # HVPROJ calls FMSDIT after CUTS (hvproj.f)
        api = s.control.ev_x.api !== nothing && s.control.ev_x.ppe === nothing    # then it ran before stop point 1 (api_stop!)
        (ffe_on && hvproj) && (s.fire.fmcrow_on = true)      # so CUTS sees the CROWNW of the last cycle (none in the first): no slash of the trees cut there
        hvproj || (dbg_any(s) && pop!(_mrep(s).e, :rdmn2_done, false)::Bool) || _sum_fmsdit!(s, ffe_on && !api, ffe_on)
        # apply this cycle's scheduled thin (CUTS) BEFORE growth; report the removed
        # + after-treatment columns on THIS row (matching the Fortran .sum). cuts! is
        # idempotent, so grow_cycle!'s own cuts! call below is then a no-op.
        # FVS_CutList: arm the per-record cut sink for this (real) thin, then stash + disarm.
        cutlist_collect === nothing || (s.control.cutlist_capture = Any[])
        atrtlist_collect === nothing || (s.control.atrtlist_capture = Any[])
        econ_cycle_start!(s)   # ECON ECSETP/ECSTATUS(…,0) precede CUTS (grincr.f:273) — ECHARV needs the start year
        latch_itrn_grincr!(s)   # grincr.f:74 LTRIP reads ITRN before CUTS TREDELs the zero-PROB records
        # grincr.f:291 OLDTPA=TPROB just before CUTS: the last DENSE's IND1-order Σ PROB (dense.f:182), which
        # disply.f:317-318 prints as a CUT row's start TPA (IOSUM(3)=INT(OLDTPA/GROSPC+.5) when ONTREM(7)>0) in place
        # of gradd.f:289's PCTILE total. MEASURED FVSsn_up 253447536010854 THINBBA 2014: PCTILE 4699.5005 ⇒ 4700 at
        # gradd, OLDTPA 4699.499 ⇒ the printed 4699.
        oldtpa = 0f0
        @inbounds for i in _dense_order(s); oldtpa += s.trees.tpa[i]; end
        s.control.ev_x.api_dense isa NamedTuple && (oldtpa = s.control.ev_x.api_dense.tprob)
        s2_on && (s2b = summary2_before(s, oldtpa))
        mr_before!(s, oldtpa)
        # RDMN2 (grincr.f:225) precedes CUTS (grincr.f:302): the cut's RDSTR scales this cycle's PROBI slots and books its
        # stumps at the advanced ISTEP, and RDROOT reads the pre-cut OLDTPA/ORMSQD. Idempotent per cycle.
        dbg_sec!(s, :rdmn2)
        root_disease_mn2!(s, Float32(per))
        s.control.ev_x.ppe === nothing || ppe_again!(s, 1, Float32(per), ffe_on)
        wwpb_barrier isa PPEWwpbSeam && wwpb_barrier.phase1(s)   # PPE: phase-1 GETSTD of the SVS common
        s.cover === nothing || cover_grincr!(s.cover, s)
        dbg_sec!(s, :svout1)
        svs_grincr!(s)          # grincr.f:287 SVOUT "Beginning of cycle" (ICYC>1), after EVMON/ECSTATUS, before CUTS
        api && cuts_entry_tredel!(s; save_ptbal = true)                       # with nothing to cut, grow_cycle! does it: after stop points 3 and 4
        dbg_sec!(s, :cuts)
        rem = cuts!(s; fint = Float32(per))
        if cutlist_collect !== nothing
            push!(cutlist_collect, (r.year, per, s.control.cutlist_capture))
            s.control.cutlist_capture = nothing
        end
        if atrtlist_collect !== nothing
            push!(atrtlist_collect, (r.year, per, s.control.atrtlist_capture))
            s.control.atrtlist_capture = nothing
        end
        update_cccoef!(s, 2)    # SSTAGE(2, ICYC) entry (grincr.f:355, after CUTS)
        # FVS_StrClass AFTER-thin row (Removal_Code 1), post-cuts! (identical to the cd=0 row on a no-thin cycle).
        dbg_sec!(s, :sstage2)
        s.control.strclass_on && dbg_any(s) && dbg_sstage!(s, 2; after_cuts = true)
        if (strclass_collect !== nothing || mr_strclass_on(s)) && _sstage_ntrees(s) > 0
            _density_report!(s)
            rep = structure_report(s; after_cuts = true)
            strclass_collect === nothing || push!(strclass_collect, (Int(r.year), 1, rep))
            mr_strclass!(s, Int(r.year), 1, rep)
        end
        dbg_sec!(s, :dense_cut)
        if rem.tpa > 0f0
            s.control.ev_x.api_dense = nothing
            s.density.ptbal_stale_n = 0      # grincr.f:305-312 post-thin DENSE: PTBALT is fresh (nothing stale to restore)
            # its IND: CUTS's re-sort if a TREDEL deleted records, else (first cycle) still CRATET's
            compute_density!(s; cratet_ind = (_fvs_ind_lifecycle(s.variant) && s.control.cycle == Int32(0) &&
                                              !s.density.ind_resorted))
            dbg_line!(s, :dense_cut, "(' CALLING DENSE (POST THIN), CYCLE=',I3)", dbg_icyc(s))
            dbg_any(s) && dbg_dense!(s, _mr_ind(s))
            (s.cover !== nothing && s.cover.active) && (k0 = dbg_sec!(s, :cvcut); cover_post_thin!(s.cover, s, rem.cuft, Float32(per)); dbg_sec!(s, k0))   # behind SILFTY
            r.tpa = trunc(Int, oldtpa / g + 0.5f0)   # disply.f:318 (see OLDTPA above)
            r.rem_tpa  = di(rem.tpa / g);  r.rem_cuft  = di(rem.cuft / g)
            r.rem_mcuft = di(rem.mcuft / g); r.rem_scuft = di(rem.scuft / g)
            # metric vols.f never loads MCFV (see summary_row), so cuts.f's CMCUT = Σ PREM·MCFV stays 0 and
            # OMCREM(7)/OSCREM(7) are never accumulated (cuts.f:1779-1783): removed merch/sawlog cubic are 0.
            met && (r.rem_mcuft = 0; r.rem_scuft = 0)
            r.rem_bdft = di(rem.bdft / g)
            r.at_ba = di(stand_ba(s) / g);  r.at_sdi = di(stand_sdi(s) / g)
            r.at_ccf = di(stand_ccf(s) / g); r.at_topht = di(s.plot.avg_height)      # ATAVH: DENSE's, on its IND
            r.at_qmd = Float64(stand_qmd(s))   # QDBHAT=ATAVD (REAL): FVS_Summary binds it whole; the .sum prints F5.1
            # TOTREM: evtstv.f:414 (CASE DEFAULT — every variant; the eastern CASE is commented out) accumulates
            # the INTEGER IOSUM(9,ICYC-1)=INT(OMCREM(7)/GROSPC+0.5) (disply.f:341), and BCYMAI=(TOTREM+CURVOL)/AGE.
            # The per-acre float removal agreed at the .sum's F5.1 but not in FVS_Summary's REAL MAI (MEASURED
            # FVSem_g16 196378260020004 thinbba 2032: live 10.668750 = 1707/160, jl 10.670339 = 1707.25/160).
            prev_increment = Float32(r.rem_mcuft)
            # evtstv.f:506-529 TSTV2(5)=BA, (6)=RELDEN, (14)=SDI after treatment all 0 with trees removed
            cc_prev = stand_ba(s) == 0f0 && stand_ccf(s) == 0f0 && stand_sdi(s) == 0f0
        else
            prev_increment = 0f0   # this growing cycle had no removal
            cc_prev = false
        end
        s2_on && (s2a = summary2_after(s, rem, s2b))
        mr_after!(s, Float32(rem.tpa))
        # CUTS's PRTRLS(2)/(3) + DBS_FIAVBC_CUTLST/ATRTLS (cuts.f:1738-1741) and the post-cut SSTAGE (grincr.f:355) are
        # written before EVMON(2,1) (io/dbs_output.jl `_DBS_PRE_EVMON2`).
        dbs_write!(dbs_out, _DBS_PRE_EVMON2)
        run.rem = rem; run.held = merge(run.held, (; cc_prev, prev_increment, s2b, s2a))
    end
    return true
end

"EVMON(2,1): between stop points 3 and 4."
function sum_part4!(run::SumRun)
    s = run.s; per = run.per; rem = run.rem; ffe_on = run.kw.ffe_on
    if run.c != run.kw.ncyc
        # EVMON phase 2 (grincr.f:367, after CUTS): the after-thin variables (TSTV2) become known.
        dbg_sec!(s, :evmon2)
        dbg_evmon_open!(s, 2)
        evmon2!(s, rem)
        ppe_hook!(s, 2)
        s.control.ev_x.ppe === nothing || ppe_again!(s, 2, Float32(per), ffe_on)
    end
    return true
end

"The rest of GRINCR, and GRADD as far as stop point 5."
function sum_part5!(run::SumRun, wwpb_barrier)
    s = run.s; c = run.c; r = run.row; per = run.per; rem = run.rem; fire_this_cycle = run.fire_now
    (; carbon_collect, potfire_collect, hrvcarbon_collect, canprof_collect, dbs_out, ev_ffe, carbon_on, ffe_on, tmoth) = run.kw
    snaginit_pending = run.snaginit_pending; fire_cycle = carbon_on && fire_this_cycle
    if c != run.kw.ncyc
        if tmoth                                                    # DFTMGO (grincr.f:415)
            dbg_sec!(s, :dftmgo)
            dftm_go!(s)
            ncyc = Int(s.control.ncycle_eff); run.kw = merge(run.kw, (ncyc = ncyc,)); per = cycle_period_at(s.control, c); r.period = per
            fire_this_cycle = _ffe_kill_due(s); fire_cycle = carbon_on && fire_this_cycle
            run.per = per; run.fire_now = fire_this_cycle
        end
        (_ffe_reports!, _ev_snap) = _sum_ffe_reports(run, fire_this_cycle)
        _carb_push(st; vtrip::Bool = false) = _carb_row!(st, r, carbon_collect; vtrip = vtrip)
        s.control.fvb.sumdb != 0 && fiavbc_sum_capture!(s, r.year, rem.tpa > 0f0, false)   # disply.f:428 DBSCARBBIOSUMRY
        # FMMAIN (gradd.f:118) runs AFTER GRINCR's growth: REGENT has already given each small tree its direct DBH
        # (ie/regent.f:881 DBH(K)=0.1+DIAM·.01+HK·.001; the CR/NE/CS/SO/EC/WC/BM families' DBH(K)=D+.001·HK, …) and
        # DUBSCR crown, and in a tripling cycle TRIPLE (grincr.f:543) has split the records. A non-fire cycle's whole
        # FMMAIN pass — FMCBA (TBA/COVTYP/PRCL/the one-time dead-fuel load), the FMPOCR/FMPOFL/FMDOUT/FMCRBOUT reports,
        # SNAGINIT and the annual FMSNAG/FMCWD/FMCADD loop — therefore runs at grow_cycle!'s FMMAIN seam (`ffe_pass`),
        # on that list. (MEASURED FVSie_g16 11855985010690 2006: sp-9 TBA 21.4268 live from the grown seedlings' DBH vs
        # 21.4036 from the start-of-cycle DBH ⇒ PRCL ⇒ initial dead fuels 1 ULP, drifting every later fuel/carbon row.)
        # A SIMFIRE cycle keeps its post-fire hooks (carbon_hook/fuel_period inside mortality_and_fire!).
        fire_this_cycle && _ffe_reports!()
        # SNAGINIT is processed at the top of FMSNAG (fmsnag.f:88-100), i.e. inside the annual loop that follows the
        # reports, so its snags first surface in the NEXT cycle's report.
        # FVS_Hrv_Carbon: collect AFTER this cycle's cut so year r.year's harvest is booked (KYR=1),
        # matching FMCHRVOUT. Habitat default 1 (SC); SE (2) applies to specific national forest codes.
        # FFE annual fuel loop BEFORE growth (report→fuel→grow). FVS interleaves the annual fuel steps
        # with FMBURN, so a fire fires on the cycle-start + fire-year's single annual step — NOT the
        # period-end fuel. When a SIMFIRE burns this cycle, split the loop: advance 1 year, stash the
        # (SMALL,LARGE) the fire burns on, then advance the rest. Non-fire cycles run the full loop once.
        seam_fuel = false
        r6_defer_fuel = false
        if ffe_on
            # FMMAIN runs FMBURN (the fire, fmmain.f:170) BEFORE the annual fuel loop (FMSNAG/FMCWD/
            # FMCADD, fmmain.f:228), so the fire samples the START-OF-CYCLE down wood. Stash (SMALL,LARGE)
            # for the fire basis here. For a fire cycle the annual loop is DEFERRED into grow_cycle!
            # (run post-fire); non-fire cycles advance the pools the full period now (report→fuel→grow).
            # A fire in the FIRST FFE cycle burns before any ffe_fuel_update! loaded the dead-fuel pools: the
            # initial load is FMMAIN's own FMCBA (fmmain.f:80), on the list FMMAIN sees (post-TRIPLE, after REGENT's
            # small-tree DBH), which `fmburn!`'s FMCBA makes at the burn seam — it re-stashes (SMALL,LARGE) there.
            fire_this_cycle && (s.fire.fire_smlg = _small_large_fuel(s.fire))
            # Defer the VERY FIRST (init-year) dead-fuel load into grow_cycle! post-cuts! (FVS loads FMCBA
            # after the cut phase). Later cycles (already init) run the annual loop pre-grow as before.
            # CR-ONLY: the eastern (SN/NE/CS/LS) FFE + its PotFIRE/carbon reports are separately validated and
            # their init-year has no thin (pre==post), so keep their pre-grow load path untouched (doctrine #5).
            if fire_this_cycle
            elseif r6_ffe_code(s.variant) !== :none && s.fire.fuels_init
                # R6 variants (BM/EC/SO/PN/OP/WC): FMSNAG's FMR6HTLS height-loss draws start from the main RNG
                # state at FMMAIN (gradd.f:118, after this cycle's DGDRIV/REGENT/MORTS/TRIPLE/MISTOE draws) and are
                # rolled back each year (fmsnag.f:113-116/290-293). Pre-grow, jl held the PREVIOUS cycle's FMMAIN
                # state (live BM 22960873010497 cycle-3 draws showed up in jl's cycle 4). Run the annual loop at the
                # FMMAIN point inside grow_cycle! (mortality_and_fire!'s post_fire seam), like a fire cycle.
                r6_defer_fuel = true
            else
                # FMMAIN's annual loop (fmmain.f:228), after its reports, at the FMMAIN seam (`ffe_pass` below) — which
                # also covers CR's first (dead-fuel-loading) FMCBA after the cut phase.
                seam_fuel = true
            end
        end
        # FMMAIN (fmmain.f:139-206): FMCBA runs once at the year start. The only re-run is sn/fmburn.f:586-589 (the same
        # line in the CS/LS/NE builds, gated `VARACD .EQ. 'SN'`): once BURNYR=IYR, SN calls FMCBA again BEFORE FMEFF kills
        # (pre-fire FMPROB), which changes only the eco-unit FULIV2 shrub age — applied at the burn by fmburn!'s
        # ffe_live_fuel_override — and leaves FMBURN's pre-kill PERCOV/COVTYP for FMCRBOUT and FMPOFL. A post-kill re-run
        # here re-typed the stand on the SURVIVORS (MEASURED FVSsn_g16 216786838010854 SIMFIRE 2009 Shrub_Herb 0.02 live
        # vs 0.175: the fire-thinned hardwood/pine read as pine/hardwood). EM's fire-year FLIVE is likewise the pre-fire
        # load (live 196378260020004 2022 Shrub_Herb 0.263; a post-fire FMCBA gave 0.392).
        pf_fire = potfire_collect !== nothing && fire_this_cycle && s.fire !== nothing && s.fire.active
        cp_fire = canprof_collect !== nothing && fire_this_cycle && s.fire !== nothing && s.fire.active
        ffe_act = s.fire !== nothing && s.fire.active
        # FMMAIN's close (fmmain.f:206-220), once per FFE cycle: FMCHRVOUT's harvested-products row (after CUTS and FMSALV,
        # which have both run by now — a salvage books its FATE inside grow_cycle! before the FMMAIN seam), then the year's
        # FFE tables are in the database (`_DBS_FMMAIN`: FMBURN/FMSOUT/FMSSUM/FMPOCR/FMPOFL/FMDOUT/FMCRBOUT/FMCHRVOUT,
        # fmmain.f:170-210) before EVTSTV(IYR) (fmmain.f:220) runs the year's still-pending COMPUTE/SQLOUT/SQLIN — every
        # FMMAIN, whether or not an FFE event-monitor function is used (a SQLOUT that failed to PREPARE in both EVMON
        # phases is retried here: MEASURED FVSsn_up, a 1972 SELECT on FVS_Carbon sees the 1972 row).
        fm_end = function (st, pfr)
            hrvcarbon_collect === nothing || st.fire === nothing || !st.fire.active || st.control.fatal ||          # fmmain.f:199: FMMAIN ends after a fatal FMPOFL
                push!(hrvcarbon_collect, (r.year, harvested_carbon_report(st, r.year, _fm_ichabt(st))))
            dbs_write!(dbs_out, _DBS_FMMAIN)
            (ev_ffe && pfr !== nothing) ? ev_fmmain!(st, Int(r.year), pfr) : ev_fmmain_pass!(st, Int(r.year))
            dbg_any(st) && tr_release!(st)
            nothing
        end
        chook = (fire_cycle || pf_fire || cp_fire || (ffe_act && fire_this_cycle)) ? (st -> begin
                    # FMBURN's fatal has closed the database, but FMMAIN goes on to FMSOUT and FMSSUM (fmmain.f:171-198):
                    # the snag reports of the year are written as text only. FMPOFL then returns.
                    st.control.fatal && (fire_cycle && _carb_push(st); return nothing)
                    # no DENSE here: BA, AVH, RELDEN and RMSQD stay those of before the fire until the next cycle's DENSE
                    fire_cycle && _carb_push(st)
                    cp_fire && push!(canprof_collect, (Int(r.year), canopy_crfill(st; fmicr = st.fire.fmicr)))
                    pfr = nothing
                    if pf_fire                                   # FMPOFL after FMBURN (fmmain.f:177-194)
                        pfr = fmpofl_report(st, Int(r.year); cyclen = per, fire_basis = true)
                        pfr === nothing || push!(potfire_collect, (r.year, pfr, c == 0))   # c==0 ⇒ ICYC 1 (DBSFMPFC)
                        (ev_ffe && pfr !== nothing) && _ev_snap(st)
                    elseif fire_this_cycle && st.fire !== nothing && st.fire.active && fmshrub_variant(st.variant) && Int(st.fire.burnyr) == Int(r.year)
                        # the post-burn FMCFMD3 (fmmain.f:189-190) still calls FMSHRUB without a PotFire report
                        select_fuel_models(st, fuel_moisture(1, st.variant); fire_basis = true, year = Int(r.year),
                                           shrub_phase = 2)
                    end
                    fm_end(st, pfr)
                    snaginit_pending && (ffe_add_snaginit!(st); snaginit_pending = false)   # the FMSNAG of the annual loop that follows
                    nothing
                end) : nothing
        # PotFire tree-list half (FMEFF ICALL=1 + FMPOFL_FMPTRH) at the FMMAIN seam of a non-fire cycle: FVS's FMMAIN
        # RNG state and TRIPLEd record list; the fire behaviour was sampled on the year-start fuels in _ffe_reports!.
        # (The year's row is pushed by `ffe_pass` at the FMMAIN seam, before this sampler runs.) Then FMMAIN's close.
        mhook = (ffe_act && !fire_this_cycle) ?
                ((st, stash) -> begin
                    pfr = nothing
                    if potfire_collect !== nothing && !isempty(potfire_collect) && potfire_collect[end][1] == r.year
                        y, row, c1 = potfire_collect[end]
                        potfire_collect[end] = (y, _pofl_with_fmmain_trees(() -> fmpofl_fmmain(st, row), st, stash), c1)
                        pfr = potfire_collect[end][2]
                    end
                    fm_end(st, pfr)
                end) : nothing
        # The non-fire FMMAIN pass at grow_cycle!'s FMMAIN seam (gradd.f:118, see above): on the TRIPLEd list when the
        # cycle triples (a scratch copy, as for FMPTRH), else on the stand's own records.
        ffe_pass = (fire_this_cycle || !(seam_fuel || snaginit_pending || (carbon_on && !fire_cycle) ||
                                         potfire_collect !== nothing || canprof_collect !== nothing)) ? nothing :
            ((st, stash) -> _pofl_with_fmmain_trees(st, stash) do
                _ffe_reports!(; seam = true)
                if snaginit_pending
                    ffe_add_snaginit!(st); snaginit_pending = false
                end
                seam_fuel && ffe_fuel_update!(st, per)
                nothing
            end)
        dbg_any(s) && (_mrep(s).e[:tr_inipend] = snaginit_pending && !fire_this_cycle)
        run.gc = grow_increments!(s; fint = Float32(per), carbon_hook = chook, fmmain_hook = ffe_pass, pofl_hook = mhook,
                         fuel_period = (fire_this_cycle || r6_defer_fuel) ? per : nothing,
                         wwpb_barrier = wwpb_barrier)   # (PPE mode-2 LIVE seam)
        run.held = merge(run.held, (; snaginit_pending))
        if s.control.fatal
            # A fatal ERRGRO inside this cycle's FMMAIN (errgro_fatal!): TREGRO → fvs.f:387-388 RETURN. The projection ends
            # here — no further report rows, no summary row (the .sum and FVS_Summary are written only at the end).
            dbg_flush!(s; upto = :fmmain)
            s.control.fatal_year == 0 && (s.control.fatal_year = Int32(r.year))
            return false
        end
    end
    return true
end

"UPDATE and what follows it: between stop points 5 and 6."
sum_part6!(run::SumRun) = (run.c != run.kw.ncyc && grow_update!(run.s, run.gc::GrowCycle); true)

"Establishment and the end of the cycle; then the row is complete."
function sum_part7!(run::SumRun, wwpb_barrier)
    io = run.io; s = run.s; c = run.c; r = run.row; per = run.per; rem = run.rem
    (; collect_rows, compute_collect, climate_collect, summary2_collect, met, ncyc, ffe_on, g, s2_on) = run.kw
    (; prev_rem_scuft, s2acc, s2tr) = run
    (; maiflg, newstd, agelst, totrem, s2pend, cc_prev, prev_increment, s2b, s2a, snaginit_pending) = run.held
    # Accretion/mortality (IOSUM 15/16): disply.f stores INT(OACC(7)/GROSPC+0.5) — grow_cycle! returns the
    # imperial per-area values; the metric variants convert in `metric_sumout` (sumout.f INT(IOSUM·FT3pACRtoM3pHA)).
    _acc_mort(x) = trunc(Int, x + 0.5f0)
    di(x) = trunc(Int, x + 0.5)
    last = c == ncyc
    if !last
        gr = grow_establish!(s, run.gc::GrowCycle)                   # advances cycle
        dbg_flush!(s)
        dbg(s, "MAIN", 0) && rpt(s, "(/,' CALLING DISPLY, CYCLE = ',I4)", dbg_icyc(s))        # fvs.f:399
        # a landscape stored the row of this year ahead of RESAGE, STOPRT comes behind it (ppbase/grcend.f:44-49)
        mr_cycle!(s, Int(r.year) + per, per, Int(ppe_link(s) === nothing ? r.age : stand_age_at(s, r.year)))             # EXTREE, DISPLY (fvs.f:398-405)
        r.accretion = _acc_mort(gr.accretion)
        r.mortality = _acc_mort(gr.mortality)
        if s2_on                                   # disply.f:346-352 TRTPA… += ONTREM(7)… (IKNT ≤ NCYC)
            s2tr .+= s2a.rem
            s2acc = (Float32(gr.accretion), Float32(gr.mortality))
            s2pend = (r, s2b, s2a, s2acc[1], s2acc[2], copy(s2tr), false)
        end
        # PPE BMPPIN: BMKILL (phase 2, before GRADD) adds the cycle's WWPB sanitation/salvage volume to OCVREM(7)
        # left to right (bmkill.f:318, after CUTS' own total), and LDSUM(2) books IOSUM(8,ICYC) =
        # OCVREM(7)/GROSPC+.5 (ldsum.f:181) whether or not trees were cut (ONTREM(7) stays 0, so no other column moves)
        if wwpb_barrier isa PPEWwpbSeam
            cv = wwpb_barrier.cvrem()
            cv === nothing || (r.rem_cuft = di(((Float32(rem.cuft) + cv[1]) + cv[2]) / g))
        end
        # DBS FVS_Compute (dbscmpu.f): a row only for a year in which a COMPUTE activity (33) was accomplished —
        # in EVMON phase 1 or 2, or FMMAIN's EVTSTV(IYR) pass — holding the values computed then.
        if compute_collect !== nothing
            cpsnap = snapshot_compute!(s, r.year, c)
            isempty(cpsnap) || push!(compute_collect, (r.year, cpsnap))
        end
        # Climate-FVS report (clauestb.f/DBSCLSUM): collected POST-growth, labeled with the cycle-START year,
        # viability sampled at report_year+fint/2 — the offset FVS uses (see climate_report). c.spmort1/2 were
        # just populated by grow_cycle!'s apply_climate_mort!.
        if (climate_collect !== nothing || mr_climrept(s)) && s.climate !== nothing && s.climate.active
            rep = something(s.climate.pending_report, climate_report(s; report_year = Int(r.year), fint = per))
            climate_collect === nothing || push!(climate_collect, (Int(r.year), rep))
            mr_climate!(s, Int(r.year), rep)
        end
        if ffe_on                                   # crown-lift from THIS growth (FMSDIT) + FMOLDC snapshot
            # FMSDIT runs in the cycle that follows: CYCLEN = IY(ICYC+1)-IY(ICYC) is that cycle's length (fmsdit.f:77)
            compute_crown_lift!(s, c + 1 < ncyc ? cycle_period_at(s.control, c + 1) : per); snapshot_ffe_oldcrown!(s)
            ffe_snapshot_hpct!(s)                   # then FMCROW (fmsdit.f:128) re-ranks the grown stand
        end
    end
    # (FMCHRVOUT runs only inside FMMAIN's cycle loop, so no FVS_Hrv_Carbon row for the terminal .sum year —
    #  live Hrv_Carbon has exactly the FVS_Carbon years in all 96 tiered fixtures.)
    # disply.f:382-387 zeroes the FINAL row's removal columns IOSUM(7..10) (and 14..16) but NOT IOSUM(22), the
    # later-added sawlog-cubic removal (disply.f:342 INT(OSCREM(7)/GROSPC+.5)); CUTS zeroes OSCREM only at its
    # own entry (cuts.f:323-329) and fvs.f:432 resets only ONTREM(7) ⇒ the final row carries the LAST growing
    # cycle's sawlog removal (live econ_strtecon 2005: SCuFt removed 23 = the 2000 thin's).
    last ? (r.rem_scuft = prev_rem_scuft) : (prev_rem_scuft = r.rem_scuft)
    # metric/vbase/sumout.f: BC/ON print (and hand DBSSUMRY) the per-ha metric conversion of the IOSUM row.
    last && s.control.fvb.sumdb != 0 && fiavbc_sum_capture!(s, r.year, false, true)    # final DISPLY (ICYC > NCYC)
    s.control.ev_x.api === nothing || api_sum_end!(s.control.ev_x.api::ApiCommon, c + 1, r, s.plot.sample_weight)   # src/api
    rout = met ? metric_sumout(r) : r
    write_sum_row(io, rout; metric = met)
    _mrep(s) === nothing || push!(_mrep(s).sumrows, rout)
    # a landscape's last STOPRT comes behind RESAGE (grcend.f:49, groend.f:49), its summary row was stored ahead of it
    last && (mr_final!(s, Int(ppe_link(s) === nothing ? r.age : stand_age_at(s, r.year))); dbg_sstage_out!(s))
    mr_screen_row!(s, r)
    # the final DISPLY (fvs.f:439-454): OLDTPA/OLDBA/ORMSQD/ODR016/SDIBC/SDIBC2 of the projected stand, BTSDIX the last
    # GRINCR's, the volumes OCVCUR(7)…, no removals; the classes are this row's (its FORTYP ran at the previous DISPLY).
    if s2_on && last && !s.control.fatal
        fb = summary2_final(s, s2b)
        append!(summary2_collect, summary2_rows(r, fb, nothing, s2acc[1], s2acc[2], copy(s2tr), true,
                                                r.sizecls, r.stockcls, r.fortype; met = met,
                                                east = s.variant isa Ontario, g = g))
    end
    collect_rows === nothing || push!(collect_rows, rout)
    run.snaginit_pending = snaginit_pending
    run.maiflg = maiflg
    run.newstd = newstd
    run.agelst = agelst
    run.totrem = totrem
    run.cc_prev = cc_prev
    run.prev_increment = prev_increment
    run.prev_rem_scuft = prev_rem_scuft
    run.s2b = s2b
    run.s2a = s2a
    run.s2pend = s2pend
    run.s2acc = s2acc
    run.s2tr = s2tr
    return true
end

"The end of the stand's .sum text (a header that had to wait for the number of cycles)."
function sum_finish!(run::SumRun)
    run.dest === nothing && return
    (io, stand_id, mgmt_id, sw, variant, date, time) = run.dest; run.dest = nothing
    write_sum_header(io, run.kw.ncyc + 1, stand_id, mgmt_id, sw, variant, date, time, Int(run.s.plot.pi)); write(io, take!(run.io))
    return
end

function write_sum_file(io::IO, s::StandState; period::Int = 5,
                        stand_id::AbstractString = "", mgmt_id::AbstractString = "NONE",
                        sample_wt = nothing, variant::AbstractString = "SN",
                        date::AbstractString = "", time::AbstractString = "", header::Bool = true,
                        collect_rows::Union{Nothing,Vector} = nothing, cycle_hook = nothing,
                        compute_collect::Union{Nothing,Vector} = nothing,
                        cutlist_collect::Union{Nothing,Vector} = nothing,
                        atrtlist_collect::Union{Nothing,Vector} = nothing,
                        carbon_collect::Union{Nothing,Vector} = nothing,
                        potfire_collect::Union{Nothing,Vector} = nothing,
                        hrvcarbon_collect::Union{Nothing,Vector} = nothing,
                        climate_collect::Union{Nothing,Vector} = nothing,
                        canprof_collect::Union{Nothing,Vector} = nothing,
                        strclass_collect::Union{Nothing,Vector} = nothing,
                        dm_collect::Union{Nothing,Vector} = nothing,
                        dm_top4::Vector{Int} = Int[],
                        summary2_collect::Union{Nothing,Vector} = nothing,
                        wwpb_barrier = nothing, dbs_out = nothing)
    run = sum_begin(io, s; period, stand_id, mgmt_id, sample_wt, variant, date, time, header, collect_rows, cycle_hook,
                    compute_collect, cutlist_collect, atrtlist_collect, carbon_collect, potfire_collect, hrvcarbon_collect,
                    climate_collect, canprof_collect, strclass_collect, dm_collect, dm_top4, summary2_collect, dbs_out)
    while run.c <= run.kw.ncyc
        sum_step!(run, run.c; wwpb_barrier) || break
    end
    sum_finish!(run)
    return io
end

# The two metric variants (canada BC / ON): FVS compiles metric/vbase/{disply,sumout}.f and the metric dbsqlite writers.
_metric_variant(v) = v isa BritishColumbia || v isa Ontario

# ── FVS_Summary2 (DBSSUMRY2: vdbsqlite/dbssumry.f:227-540; metric/vdbsqlite/dbssumry.f:297-670) ─────────────────────────
# grincr.f:243-296, before CUTS: BTSDIX (SDICAL), SDIBC/SDIBC2 (SDICLS), OLDTPA=TPROB, OLDBA=BA, ORMSQD=RMSQD, ODR016=DR016;
# EVTSTV's TSTV1(4/5/20/6) = OCVCUR/OMCCUR/OSCCUR/OBFCUR(7)/GROSPC of this row (the metric vols.f never load MCFV/SCFV).
function summary2_before(s::StandState, oldtpa::Float32)
    g = s.plot.gross_space; sf = s.control.ev_sumf; met = _metric_variant(s.variant)
    v(k) = haskey(sf, k) ? sf[k] / g : 0f0
    x = s.control.ev_x.api_dense                                               # the API has changed the trees since DENSE, SDICAL and SDICLS (grincr.f:243-246)
    sdi = x === nothing ? (sdical_xmax(s), stand_sdi_reineke(s), _ev_sdi_zeide(s)) : (s.control.ev_x.api::ApiCommon).sdi
    (tpa = oldtpa, ba = x === nothing ? stand_ba(s) : x.ba::Float32, rmsqd = x === nothing ? stand_qmd(s) : x.rmsqd::Float32, dr016 = _ev_dr016(s, oldtpa),
     sdi = sdi[2], sdi2 = sdi[3], sdimax = sdi[1],
     tcuft = v(:cuft_vol), mcuft = met ? 0f0 : v(:merch_cuft_vol), scuft = met ? 0f0 : v(:saw_cuft_vol),
     bdft = (s.variant isa BritishColumbia && !haskey(sf, :bdft_vol)) ? 0f0 : v(:bdft_vol))
end

# grincr.f:318-333, after CUTS: DENSE again only when ONTREM(7) > 0 (else ATTPA… are the before-thin DENSE's), SDICAL/SDICLS
# always; the CUTS PCTILE removals ONTREM/OCVREM/OMCREM/OSCREM/OBFREM(7) (raw, `rem`) and over GROSPC (`r…`).
function summary2_after(s::StandState, rem, b)
    g = s.plot.gross_space; sf = s.control.ev_sumf; met = _metric_variant(s.variant)
    cut = rem.tpa > 0f0
    if cut
        dn = _ev_dense(s)
        tpa = dn.tprob; ba = dn.ba; ccf = dn.relden; avh = s.plot.avg_height; rmsqd = dn.rmsqd; dr016 = _ev_dr016(s, dn.tprob)   # ATAVH
    else
        tpa = b.tpa; ba = b.ba; ccf = stand_ccf(s); avh = stand_top_height(s); rmsqd = b.rmsqd; dr016 = b.dr016
    end
    rv = cut ? Float32[get(sf, :rem_tpa, 0f0), get(sf, :rem_cuft, 0f0), met ? 0f0 : get(sf, :rem_mcuft, 0f0),
                       met ? 0f0 : get(sf, :rem_scuft, 0f0), get(sf, :rem_bdft, 0f0)] : zeros(Float32, 5)
    (tpa = tpa, ba = ba, ccf = ccf, avh = avh, rmsqd = rmsqd, dr016 = dr016,
     sdi = stand_sdi_reineke(s), sdi2 = _ev_sdi_zeide(s), sdimax = sdical_xmax(s),
     rem = rv, rtpa = rv[1] / g, rtcuft = rv[2] / g, rmcuft = rv[3] / g, rscuft = rv[4] / g, rbdft = rv[5] / g)
end

# fvs.f:439-452 before the final DISPLY: OLDTPA=TPROB, OLDBA=BA, ORMSQD=RMSQD, ODR016=DR016, SDICLS ⇒ SDIBC/SDIBC2; BTSDIX is
# not recomputed (the last GRINCR's); the volumes are the final row's OCVCUR(7)… (ICYC > NCYC).
function summary2_final(s::StandState, blast)
    dn = _ev_dense(s)
    fb = summary2_before(s, dn.tprob)
    merge(fb, (sdimax = blast === nothing ? fb.sdimax : blast.sdimax,))
end

_s2nint(x::Float32) = Int(round(x, RoundNearestTiesAway))

# The DBSSUMRY2 row(s) of summary row `r` (one; two — RmvCode 1 then 2 — when the cycle removed trees): `b`/`a` the before/
# after-thin densities, `acc`/`mort` OACC(7)/OMORT(7)/GROSPC, `tr` the TRTPA… sums, `final` ICYC > NCYC; `szcl`/`stcl`
# ISZCL/ISTCL and `ifortp` IFORTP at DISPLY (the metric build binds IFORTP, the imperial IOSUM(18,ICYC)). Each row is the
# column tuple after CaseID, StandID.
function summary2_rows(r::SummaryRow, b, a, acc::Float32, mort::Float32, tr::Vector{Float32}, final::Bool,
                       szcl::Integer, stcl::Integer, ifortp::Integer; met::Bool, east::Bool, g::Float32)
    D = Float64
    iccf = r.ccf; itopht = r.topht; iosdi = r.sdi
    izsdi = _s2nint(b.sdi2); irsdi = _s2nint(b.sdi)
    dptpa = D(b.tpa / g); dpba = D(b.ba / g); dpqmd = D(b.rmsqd); dpdr = D(b.dr016)
    dptcuft = D(b.tcuft); dpmcuft = D(b.mcuft); dpscuft = D(b.scuft); dpbdft = D(b.bdft)
    dptptpa = dptpa + D(tr[1] / g); dptptcuft = dptcuft + D(tr[2] / g); dptpmcuft = dpmcuft + D(tr[3] / g)
    dptpscuft = dpscuft + D(tr[4] / g); dptpbdft = dpbdft + D(tr[5] / g)
    dprtpa = 0.0; dprtcuft = 0.0; dprmcuft = 0.0; dprscuft = 0.0; dprbdft = 0.0
    iprdlen = r.period
    sdix = _s2nint(b.sdimax); btsdix = b.sdimax
    dprelden = D(Float32(iosdi) / btsdix)
    # imperial: no accretion/mortality on the final row; metric: OACC(7)/OMORT(7) as left by the last cycle
    dpacc = (final && !met) ? 0.0 : D(acc); dpmort = (final && !met) ? 0.0 : D(mort)
    dpmai = D(Float32(r.mai))
    ihrvc = 0
    if !final
        dprtpa = D(a.rtpa); dprtcuft = D(a.rtcuft); dprmcuft = D(a.rmcuft); dprscuft = D(a.rscuft); dprbdft = D(a.rbdft)
        dprtpa > 0.0 && (ihrvc = 1)
    end
    ifrtp = met ? Int(ifortp) : r.fortype
    rows = Tuple[]
    for _ in 1:2
        if ihrvc == 1
            dptptpa -= dprtpa; dptptcuft -= dprtcuft; dptpmcuft -= dprmcuft; dptpscuft -= dprscuft; dptpbdft -= dprbdft
        end
        if met
            A = D(ACRE_TO_HA); F3 = D(FT3PACRE_TO_M3PHA)
            row = (r.year, ihrvc, r.age, dptpa / A, dptptpa / A, dpba * D(FT2PACRE_TO_M2PHA),
                   _s2nint(Float32(iosdi) / ACRE_TO_HA), iccf, _s2nint(Float32(itopht) * FT_TO_M), dpqmd * D(IN_TO_CM),
                   dptcuft * F3, dptptcuft * F3, dpmcuft * F3, dptpmcuft * F3, dpbdft * 0.0, dptpbdft * 0.0,
                   dprtpa / A, dprtcuft * F3, dprmcuft * F3, dprbdft * 0.0,
                   iprdlen, dpacc * F3, dpmort * F3, dpmai * F3, ifrtp, Int(szcl), Int(stcl))
        else
            row = (r.year, ihrvc, r.age, dptpa, dptptpa, dpba, iosdi, izsdi, irsdi, sdix, dprelden, iccf, itopht,
                   dpqmd, dpdr, dptcuft, dptptcuft, dpmcuft, dptpmcuft, dpscuft, dptpscuft, dpbdft, dptpbdft,
                   dprtpa, dprtcuft, dprmcuft, dprscuft, dprbdft, iprdlen, dpacc, dpmort, dpmai, ifrtp, Int(szcl), Int(stcl))
        end
        push!(rows, row)
        ihrvc == 0 && break
        ihrvc = 2
        iosdi = r.at_sdi
        izsdi = _s2nint(a.sdi2); irsdi = _s2nint(a.sdi)
        iccf = _s2nint(a.ccf / g); itopht = _s2nint(a.avh)
        dpqmd = D(a.rmsqd); dpdr = D(a.dr016); dpba = D(a.ba / g); dptpa = D(a.tpa / g)
        dptcuft = max(0.0, dptcuft - dprtcuft); dpmcuft = max(0.0, dpmcuft - dprmcuft)
        dpscuft = max(0.0, dpscuft - dprscuft); dpbdft = max(0.0, dpbdft - dprbdft)
        dprtpa = 0.0; dprtcuft = 0.0; dprmcuft = 0.0; dprscuft = 0.0; dprbdft = 0.0
        sdix = _s2nint(a.sdimax)
        dprelden = D(Float32(iosdi) / btsdix)
    end
    return rows
end

"""
    metric_sumout(r) -> SummaryRow

metric/vbase/sumout.f:328-352 (identical in the BC and ON builds): the per-ha metric row FVS prints to the .sum
and passes to DBSSUMRY, formed from disply.f's IMPERIAL per-acre integers in `r` with REAL arithmetic truncated by
INT(): trees/SDI `INT(IOSUM/ACRtoHA)`, BA `INT(IOLDBA·FT2pACRtoM2pHA)`, heights `INT(IBTAVH·FTtoM)`, volumes /
accretion / mortality `INT(IOSUM·FT3pACRtoM3pHA)`; CCF, year, age, period and the classes pass through. QMD/ATQMD
= QSDBT·INtoCM / QDBHAT·INtoCM and MAI = BCYMAI·FT3pACRtoM3pHA stay unrounded REALs (F5.1/F6.1 on print).
"""
function metric_sumout(r::SummaryRow)
    ha(x)  = trunc(Int, Float32(x) / ACRE_TO_HA)
    ba(x)  = trunc(Int, Float32(x) * FT2PACRE_TO_M2PHA)
    ht(x)  = trunc(Int, Float32(x) * FT_TO_M)
    vol(x) = trunc(Int, Float32(x) * FT3PACRE_TO_M3PHA)
    cm(x)  = Float64(Float32(x) * IN_TO_CM)
    SummaryRow(year = r.year, age = r.age, tpa = ha(r.tpa), ba = ba(r.ba), sdi = ha(r.sdi), ccf = r.ccf,
        topht = ht(r.topht), qmd = cm(r.qmd),
        cuft = vol(r.cuft), mcuft = vol(r.mcuft), scuft = vol(r.scuft), bdft = vol(r.bdft),
        rem_tpa = ha(r.rem_tpa), rem_cuft = vol(r.rem_cuft), rem_mcuft = vol(r.rem_mcuft),
        rem_scuft = vol(r.rem_scuft), rem_bdft = vol(r.rem_bdft),
        at_ba = ba(r.at_ba), at_sdi = ha(r.at_sdi), at_ccf = r.at_ccf, at_topht = ht(r.at_topht),
        at_qmd = cm(r.at_qmd), period = r.period, accretion = vol(r.accretion), mortality = vol(r.mortality),
        mai = Float64(Float32(r.mai) * FT3PACRE_TO_M3PHA),
        fortype = r.fortype, sizecls = r.sizecls, stockcls = r.stockcls)
end

"""
    summary_row(state) -> SummaryRow

Build the start-of-period `.sum` row from the current (already-grown-to-cycle)
stand state: per-acre TPA/BA/SDI/CCF/top-height/QMD, the four stand volumes, and
the forest-type / size / stocking classes. Removal, after-treatment and growth
(accretion/mortality/MAI) fields are filled by the cycle driver. The integer
columns use FVS's truncate-after-+0.5 rounding (`_dtrunc`)."""
# TSTV1(2)/IOSUM(2): the stand age at the current cycle's start (evtstv.f:260 IAGE+IY(ICYC)−IY(1)), rebased after a
# RESETAGE (resage.f runs after DISPLY, so the reset row itself keeps the old age).
_summary_age(s::StandState)::Int = stand_age_at(s, cycle_year_at(s.control, Int(s.control.cycle)))
"IAGE, as RESAGE (resage.f:17) last left it."
function stand_iage(s::StandState)::Int
    c = s.control; ry = Int(c.age_reset_year)
    return ry >= 0 ? Int(c.age_reset_age) - ry + Int(c.cycle_year[1]) : Int(s.plot.stand_age)
end
function stand_age_at(s::StandState, yr::Integer, ry::Integer = s.control.age_reset_year, ra::Integer = s.control.age_reset_age)::Int
    age = Int(s.plot.stand_age) + (yr - Int(s.control.cycle_year[1]))
    (ry >= 0 && yr > ry) && (age = Int(ra) + (yr - Int(ry)))
    return age
end

function summary_row(s::StandState; period::Int = 0, total_removed_merch::Real = 0,
                     accretion::Real = 0, mortality::Real = 0, cycle0::Bool = false,
                     final_row::Bool = false, mai_zero::Bool = false)
    g = s.plot.gross_space
    dt(x) = trunc(Int, x + 0.5f0)
    # Metric variants (BC, Ontario): this row holds disply.f's IMPERIAL per-acre IOSUM stage (the same integers
    # every variant stores); metric/vbase/sumout.f converts them to per-ha metric only when printing / calling
    # DBSSUMRY — see `metric_sumout`. QMD and MAI are kept UNROUNDED here (QSDBT / BCYMAI are REALs).
    met  = _metric_variant(s.variant)
    # FVS's .sum TPA and volume totals are PCTILE totals (gradd.f:289-322 / cratet.f:601 / fvs.f:212-236) — a Float32
    # cumulative sum walking IND BACKWARDS (smallest DBH first, pctile.f), over PROB and over CFV·PROB etc.
    # formed in Float32 — not a record-order sum. IND = CRATET's order on the cycle-0 row (bm_cratet_ind!),
    # the fresh RDPSRT(DBH,IND,.TRUE.) of gradd.f:186 / esnutr.f:142,405 after. Record order flipped knife-edge rows
    # by ±1 (BM 41134819010497: per-record TPA bit-identical, record-order Σ 1331.49988 → 1331 vs live 1332; IE
    # 3356357010690 climate 2032: per-tree BdFt identical, Σ 81635.55 → BdFt 81635 vs live 81636). gradd.f, fvs.f
    # and cratet.f are the base routines in every variant build.
    bm_ind = nothing
    if s.trees.n > 0
        bm_ind = Vector{Int32}(undef, s.trees.n)
        cycle0 ? bm_cratet_ind!(s, bm_ind) : _rdpsrt!(view(s.trees.dbh, 1:s.trees.n), bm_ind)
    end
    pctile_tot(w) = (acc = 0f0; @inbounds(for k in length(bm_ind):-1:1; acc += w(Int(bm_ind[k])); end); acc)
    tpa  = bm_ind === nothing ? dt(stand_tpa(s) / g) :
           dt(pctile_tot(i -> s.trees.tpa[i]) / g)
    ba   = dt(stand_ba(s) / g)
    sdi  = dt(stand_sdi(s) / g)
    ccf  = dt(stand_ccf(s) / g)
    # BM cycle-0 row: FVS's AVH (DENSE at cratet.f:692 / AVHT40 :624) walks the IND CRATET left — the IND1-seeded
    # RDPSRT(.FALSE.) of cratet.f:166 when no dead were deleted (:197 skips :270), else :270's fresh sort
    # (bm_cratet_ind!). A fresh sort here broke 40-TPA-cutoff DBH ties (23900114010900 PP/GF 8.3": 45 vs live 46).
    toph = dt(stand_top_height(s; cratet_ind = cycle0 && _fvs_ind_lifecycle(s.variant)))
    qmd  = Float64(stand_qmd(s))   # QSDBT=ORMSQD (REAL): sumout.f:209 binds it whole to FVS_Summary; the .sum prints F5.1
    t = s.trees
    # STRICTLY SEQUENTIAL Float32 accumulation (ACC += VOL[i]·PROB[i], i=1..n) to match FVS's DISPLY DO-loop
    # order — Julia's `sum(generator)` may use PAIRWISE reduction, which reorders the Float32 adds and flips
    # the rendered integer by 1 on knife-edge rows (the non-associative tree-SUM residual).
    function vtot(f)
        # `f` is a runtime Symbol ⇒ getfield(t, f) infers as Any, boxing `fld[i]` on every add (measured
        # ~50 KB/cycle + a type-instability). All vtot fields are Vector{Float32}, so assert it: concrete
        # `fld` ⇒ allocation-free, type-stable, and the sequential Float32 accumulation order is unchanged.
        fld = getfield(t, f)::Vector{Float32}; acc = 0f0
        if bm_ind !== nothing
            acc = pctile_tot(i -> fld[i] * t.tpa[i])        # CFV(I)=CFV(I)*PROB(I) then PCTILE (gradd.f:288-322)
        else
            @inbounds for i in 1:t.n
                acc += fld[i] * t.tpa[i]
            end
        end
        s.control.ev_sumf[f] = acc                          # OCVCUR(7)/OMCCUR(7)/OBFCUR(7)/OSCCUR(7) for EVTSTV
        # disply.f: IOSUM(k)=INT(O..CUR(7)/GROSPC+0.5) — the imperial per-acre integer (metric variants too;
        # sumout.f's m³/ha conversion is the second stage, in `metric_sumout`).
        return dt(acc / g)
    end
    # Year/age come from the cycle-boundary schedule (IY, build_cycle_schedule!): the calendar
    # year at this cycle's start, and the age advanced by the elapsed years from the inventory.
    # For uniform cycles this is exactly cycle_year[1] + cyc·per (bit-exact); non-uniform TIMEINT
    # and CYCLEAT-inserted boundaries make the steps vary.
    cyc = Int(s.control.cycle)
    yr = cycle_year_at(s.control, cyc)
    # A landscape run stores the next row at the end of a cycle, before RESAGE (grcend.f: LDSUM (2), then RESAGE).
    old = s.control.ev_x.age0; ppe = ppe_link(s) !== nothing && old[1] == cyc
    ry, ra = ppe ? (Int(old[2]), Int(old[3])) : (Int(s.control.age_reset_year), Int(s.control.age_reset_age))
    age = stand_age_at(s, yr, ry, ra)
    mcuft = vtot(:merch_cuft_vol)
    # fvs.f:253-268 / gradd.f:324-341: the biomass/carbon PCTILE totals OAGBIOCUR(7) … OFOLICARB(7) (LFIANVB in gradd;
    # fvs.f's inventory pass forms them always, but the per-tree arrays are 0 without FIAVBC).
    if s.control.fia_nvb
        for f in FIAVBC_BIO_FIELDS; vtot(f); end
    end
    # BC (metric): vols.f computes merch into WK1 but NEVER loads the MCFV summary array (imperial vols.f
    # does: MCFV=MCF), so live's OMCCUR(7)=PCTILE(MCFV)=0 ⇒ the .sum merch column (IOSUM 5) AND the
    # merch-based MAI (BCYMAI) are structurally 0 every cycle. Mirror that: zero the summary merch (the
    # per-tree merch_cuft_vol stays intact for other consumers). Board is 0 too ("not computed in this variant").
    met && (mcuft = 0)
    # MAI (BCYMAI, disply.f:383): (merch cuft + cumulative removed merch) / age.
    # `total_removed_merch` carries cross-cycle removals (0 at the inventory).
    # Computed in Float32 to match FVS REAL*4 (the %.1f rounding differs from Float64).
    # Metric final row (disply.f:516-523): the EASTERN metric variant ON loads BCYMAI from IOSUM(4) (total
    # cubic), BC from IOSUM(5) (merch, structurally 0); the per-cycle rows (evtstv.f:360-418 CASE DEFAULT)
    # use IOSUM(5) for both. BCYMAI = (IOSUM+TOTREM)/AGE in REAL, left imperial here.
    mvol = (met && final_row && s.variant isa Ontario) ? vtot(:cuft_vol) : mcuft
    # `mai_zero`: MAIFLG and NEWSTD of evtstv.f:356-400, also after a RESETAGE to 0 (none of them is set when the reset falls in the last cycle).
    # Only the first and the last row test AGE > 0 (`mai_zero`); evtstv.f:418 divides by a negative AGE too (after a clearcut).
    mai = mai_zero ? 0f0 :
          (age != 0 ? (met ? (Float32(mvol) + Float32(total_removed_merch)) / Float32(age) :
                            Float32(mcuft + total_removed_merch) / Float32(age)) : 0f0)
    SummaryRow(
        year = yr, age = age, tpa = tpa,
        ba = ba, sdi = sdi, ccf = ccf, topht = toph, qmd = qmd,
        cuft = vtot(:cuft_vol), mcuft = mcuft,
        # ON metric .sum reports NMV (Mowraski net merch, IOSUM 6) in the board column via
        # bdft_vol; BC leaves board 0 ("not computed in this variant"). Both keep merch (IOSUM 5)
        # 0 at inventory (metric vols.f never loads the MCFV summary array — the shared `met` quirk).
        scuft = met ? 0 : vtot(:saw_cuft_vol),
        bdft = (s.variant isa Ontario) ? vtot(:bdft_vol) : (met ? 0 : vtot(:bdft_vol)),
        at_ba = ba, at_sdi = sdi, at_ccf = ccf, at_topht = toph, at_qmd = qmd,
        period = period, mai = mai,
        accretion = trunc(Int, accretion + 0.5), mortality = trunc(Int, mortality + 0.5),
        fortype = Int(s.plot.forest_type), sizecls = Int(s.plot.size_class),
        stockcls = Int(s.plot.stocking_class))
end
