# =============================================================================
# variant.jl — the variant abstraction
#
# Replaces Fortran's file-override mechanism (where sn/dgf.f shadows base/dgf.f at
# link time) with Julia multiple dispatch. The base `engine/` code is written once
# against generic functions; each variant provides specialized methods, dispatched
# on a zero-size singleton so the compiler devirtualizes them (keeping the hotpath
# allocation-free and trim-friendly — requirement #10).
#
# Adding a variant later (CS/NE/LS) = define a new `<: AbstractVariant` singleton
# and a method for each hook below; the engine is untouched.
# =============================================================================

"""
    AbstractVariant

Base type for all FVS geographic variants. Concrete variants are singletons
(e.g. `Southern()`), carried as the type parameter of `StandState`.
"""
abstract type AbstractVariant end

"""Two-letter FVS variant code (e.g. \"SN\"). Each variant must define this."""
function variant_code end

"""
    variant_from_code(code) -> AbstractVariant

Resolve an FVS variant designator to its singleton — the inverse of `variant_code`.
Accepts the 2-letter code or the full name (case-insensitive): `SN`/`Southern`,
`NE`/`Northeast`. This is what a YAML stand file's `variant:` field maps through, so a
config selects its own model. (`Southern`/`Northeast` are defined later in the load order;
this resolves them at call time.)
"""
function variant_from_code(code::AbstractString)
    c = uppercase(strip(String(code)))
    (c == "SN" || c == "SOUTHERN")  && return Southern()
    (c == "NE" || c == "NORTHEAST") && return Northeast()
    (c == "CS" || c == "CENTRALSTATES" || c == "CENTRAL STATES") && return CentralStates()
    (c == "LS" || c == "LAKESTATES" || c == "LAKE STATES") && return LakeStates()
    (c == "CR" || c == "CENTRALROCKIES" || c == "CENTRAL ROCKIES") && return CentralRockies()
    (c == "KT" || c == "KOOTENAI") && return Kootenai()
    (c == "IE" || c == "INLANDEMPIRE") && return InlandEmpire()
    (c == "EM" || c == "EASTERNMONTANA" || c == "EASTERN MONTANA") && return EasternMontana()
    (c == "TT" || c == "TETON") && return Teton()
    (c == "UT" || c == "UTAH") && return Utah()
    (c == "BM" || c == "BLUEMOUNTAINS" || c == "BLUE MOUNTAINS") && return BlueMountains()
    (c == "CI" || c == "CENTRALIDAHO" || c == "CENTRAL IDAHO") && return CentralIdaho()
    (c == "BC" || c == "BRITISHCOLUMBIA" || c == "BRITISH COLUMBIA") && return BritishColumbia()
    (c == "NC" || c == "KLAMATH" || c == "KLAMATH MOUNTAINS") && return Klamath()
    (c == "OC" || c == "OREGONCOAST" || c == "OREGON COAST") && return OregonCoast()
    (c == "AK" || c == "SOUTHEASTALASKA" || c == "SOUTHEAST ALASKA" || c == "ALASKA") && return SoutheastAlaska()
    (c == "WC" || c == "WESTCASCADES" || c == "WEST CASCADES") && return WestCascades()
    (c == "PN" || c == "PACIFICNORTHWEST" || c == "PACIFIC NORTHWEST") && return PacificNorthwest()
    (c == "EC" || c == "EASTCASCADES" || c == "EAST CASCADES") && return EastCascades()
    (c == "CA" || c == "CENTRALCALIFORNIA" || c == "CENTRAL CALIFORNIA" || c == "INLAND CALIFORNIA") && return CentralCalifornia()
    (c == "SO" || c == "SOUTHCENTRALOREGON" || c == "SOUTH CENTRAL OREGON" || c == "SORNEC") && return SouthCentralOregon()
    (c == "WS" || c == "WESTSIERRA" || c == "WEST SIERRA" || c == "WESTERN SIERRA NEVADA") && return WestSierra()
    (c == "OP" || c == "OLYMPIC") && return Olympic()
    (c == "ON" || c == "ONTARIO") && return Ontario()
    error("unknown FVS variant '$code' (supported: AK BC BM CA CI CR CS EC EM IE KT LS NC NE OC ON OP PN SN SO TT UT WC WS)")
end

"""Number of species in the variant (SN=90, NE=108). Array capacity is MAXSP (the max)."""
function nspecies end

# ---------------------------------------------------------------------------
# Variant hooks. These are the generic functions the base engine calls; each
# variant supplies methods. Declared here (no methods yet) so the engine can
# reference them; methods land in src/variants/<variant>/ during later chunks.
#
# Convention: every hook takes the `StandState` first; mutating hooks end in `!`.
# ---------------------------------------------------------------------------
function load_species_coefficients! end   # blkdat.f  — fill Coefficients for the variant
function diameter_growth! end             # dgf.f / dgdriv.f
function height_growth! end               # htgf.f
"Period length (yr) the height-growth equations were fit to (FVS `YR`): SN=5, NE=10."
htg_period(::AbstractVariant) = 5f0       # /CONTRL/ YR (blkdat.f)
# PRGPRM.F77 PARAMETER (MAXTRE=…): the tree-record capacity, which also sets the tripling guard (grincr.f
# ITRN.LE.MAXTRE/3), the cycle-0 dead-record TreeIndex (IREC2 counts down from MAXTRE) and the COMPRESS default.
# 3000 in most variants; ON 6000, BC 4000, OC/OP 2000 override it (each build's PRGPRM.F77).
variant_maxtre(::AbstractVariant) = MAXTRE
# grinit.f FINT — the DG MEASUREMENT period, which grincr.f uses as cycle 1's OLDFNT (the "previous period" in
# AUTCOR's serial correlation). Equal to YR in every variant except NC (YR=5, FINT=10).
dg_measure_period(v::AbstractVariant) = htg_period(v)
# grincr.f:60-64 OLDFNT, the "previous period" the Hamilton MORTS vigor term G=WK1/(BARK·OLDFNT) divides by: cycle 1 =
# FINT as read (the DG measurement period: GROWTH card / FIA DG_MEASURE, else grinit's), later cycles = the previous
# cycle's length IY(ICYC)−IY(ICYC−1).
morts_oldfnt(s) = Int(s.control.cycle) == 0 ? inventory_fint(s) :
    Float32(max(1, cycle_period_at(s.control, Int(s.control.cycle) - 1)))
# The FINT in COMMON before the first GRINCR: the GROWTH card / FIA DG_MEASURE period (initre.f:831, dbsstandin.f:700-703),
# else grinit.f's FINT (dg_measure_period). jl's growth_fint struct default (5) is not grinit's, so read it only when set.
inventory_fint(s) = (s.control.growth_dg_set && s.control.growth_fint > 0f0) ? s.control.growth_fint :
                    Float32(dg_measure_period(s.variant))
function height_from_dbh end              # htcalc.f / htdbh.f
function crown_ratio! end                 # crown.f
function mortality! end                   # morts.f
"Background-mortality rate scale (morts.f): SN=1, NE halves the rate (`RI=0.5·RI`)."
mort_ri_scale(::AbstractVariant) = 1f0
# morts.f "CONSTRAIN RW AND GS MORTALITY": species whose background RI is floored at 0.0001 (before RI=0.5·RI).
mort_ri_floor_sp(::AbstractVariant, ::Int) = false
"DBH below which a tree is excluded from the SDI density-mortality sums (morts.f)."
mort_dbh_threshold(s, ::AbstractVariant) = sdi_min_dbh(s.control)   # SN: LZEIDE ? DBHZEIDE : DBHSTAGE

# ---- SDICALC (vbase/initre.f:5786-5802 LZEIDE / DBHZEIDE / DBHSTAGE): the ONE method rule of every morts.f ----
"The SDI method's minimum DBH (morts.f `IF(LZEIDE.AND.(D.LT.DBHZEIDE))` / `IF(.NOT.LZEIDE.AND.(D.LT.DBHSTAGE))`)."
@inline sdi_min_dbh(c) = c.zeide_sdi ? c.dbh_zeide : c.dbh_stage
"""
The SDI method's stand diameter over T trees (morts.f D10/DIA0/D10N/DQ10A): Zeide ⇒ Reineke's DR=(ΣP·D**1.605/T)**(1/1.605),
else the quadratic mean DQ=√(ΣP·D²/T).
"""
@inline sdi_mean_dbh(zeide::Bool, sumd2::Float32, sumdr::Float32, t::Float32) =
    zeide ? fpow(sumdr / t, 1f0 / 1.605f0) : sqrt(sumd2 / t)

"""
    sdi_pass_loop!(killed, s, n, g1, sdilim, balim)

The over-density PASS loop after the per-tree rates (labels 59/60/55/70 of vwc/morts.f:451-514, op/morts.f:508-556 and
ak/morts.f:365-424): while the residual stand (PROB−WK2·PASS) has SDIA ≥ `sdilim` or BAA ≥ `balim` (and PASS ≤ 100) it
retries with every record's kill × PASS; the last pass's WKII (PASS=101 included) becomes WK2. BAA always comes from the
quadratic DQ10A; SDIA from the SDICALC method's. `g1` = G1(I)=DG/BARK. Quirk kept: `GOTO 59` skips the TA reset, so PASS 1
starts with the DO 50 loop's leftover TA (reset per species) = Σ(PROB−WKI) of the highest-index species' PROB>0 records in
IND1 order — it changes SDIA under the Reineke method only (TA cancels out of BAA and of the Zeide SDIA). TA=0 ⇒ NaN ⇒
only PASS>100 stops it.
"""
function sdi_pass_loop!(killed::AbstractVector{Float32}, s, n::Int, g1::AbstractVector{Float32},
                        sdilim::Float32, balim::Float32)
    t = s.trees; zeide = s.control.zeide_sdi; dmin = sdi_min_dbh(s.control)
    ta = 0f0; lastsp = 0
    @inbounds for i in 1:n; t.tpa[i] > 0f0 && (lastsp = max(lastsp, Int(t.species[i]))); end
    if lastsp > 0
        @inbounds for i in _ind1_order(s)
            (Int(t.species[i]) == lastsp && t.tpa[i] > 0f0) && (ta += t.tpa[i] - killed[i])
        end
    end
    wkii = s.scratch.mort_wkii; length(wkii) < n && resize!(wkii, n)
    pass = 1; D = dbg(s, "MORTS"); wt = dbg_wkit2(s)
    wt === nothing || !(s.variant isa Union{SoutheastAlaska,PacificNorthwest,WestCascades,Olympic}) || (wt[] = 0f0)   # vwc/morts.f:184
    while true
        sd2sqa = 0f0; sumdr10a = 0f0
        @inbounds for i in 1:n
            p = t.tpa[i]; wki = killed[i] * Float32(pass)
            wki > p && (wki = p)
            wkii[i] = wki; wt === nothing || (wt[] = wki + wt[])
            d = t.dbh[i]
            d < dmin && continue
            g = g1[i]
            sd2sqa += (p - wki) * (d * d + (2f0 * d * g + g * g))
            zeide && (sumdr10a += (p - wki) * fpow(d + g, 1.605f0))
            ta += p - wki
            D && rptl(s, "IN MORT PASS,I,DBH,WKI,WKIT2,SD2SQA,     SUMDR10A,TA=", pass, i, d, wki, wt[], sd2sqa, sumdr10a, ta)
        end
        dq10a = sqrt(sd2sqa / ta)
        baa = 0.005454154f0 * dq10a * dq10a * ta
        dq10a = zeide ? fpow(sumdr10a / ta, 1f0 / 1.605f0) : dq10a
        sdia = ta * fpow(dq10a / 10f0, 1.605f0)
        if D && s.variant isa SoutheastAlaska
            rptl(s, "IN MORTS:PASS,TA,SD2SQA,SUMDR10A,DQ10A", ",BAA,SDIA=", pass, ta, sd2sqa, sumdr10a, dq10a, baa, sdia)
            rptl(s, " IN MORTS", " SDIA=", sdia, " SDIUPR=", sdilim, " BAA=", baa, " BAMAX=", balim, " PASS=", pass)
        elseif D
            rptl(s, "IN MORTS:PASS,TA,SD2SQA,SUMDR10A,DQ10A   ,BAA,SDIA=", pass, ta, sd2sqa, sumdr10a, dq10a, baa, sdia)
        end
        ((sdia < sdilim && baa < balim) || pass > 100) && break
        pass += 1; ta = 0f0
    end
    pass > 1 && @inbounds(for i in 1:n; killed[i] = wkii[i]; end)
    @inbounds for i in 1:n; killed[i] > t.tpa[i] && (killed[i] = t.tpa[i]); end
    D && dbg_morts_last!(s, killed, g1)
    return killed
end
function regenerate! end                  # cratet.f / regent.f
function site_setup! end                  # sitset.f
function form_class end                   # formcl.f
function bark_ratio end                   # bratio.f
function max_sdi end                      # sdimax / dgf coefficients
