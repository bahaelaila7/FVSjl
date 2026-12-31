# =============================================================================
# crown_width.jl — open-grown / forest-grown crown width (CWCALC)
#
# Ported from: base/cwcalc.jl (the eastern-US crown-width equation library).
#
# The ~144 species/equation variants reduce to FOUR formula families; the
# per-equation coefficients and the species→equation map now live in
# data/<variant>/crown_width_{equations,species}.csv (loaded into
# `coef.crown_eqs` / `coef.crown_species`). `iwho==1` selects the open-grown
# equation; `hi` is the Hopkins bioclimatic index (Bechtold 2003), which needs
# stand lat/long/elevation. Used by the crown competition factor (CCF).
#
# Families (Dc = min(D, dbh_cap); small trees scaled toward 0 below a threshold):
#   bechtold : a + b·Dc + c·Dc² + cr_coef·CR + hi_coef·HI   (threshold 5", clamp)
#   bragg    : a + b·D^power                                  (no scaling, no clamp)
#   ek       : a + b·D^power                                  (threshold 3", clamp)
#   smith    : (a + b·Dcm + c·Dcm²)·3.28084,  Dcm = D·2.54    (threshold 3", clamp)
# =============================================================================

"Hopkins bioclimatic index from stand latitude/longitude/elevation (Bechtold 2003)."
@inline function hopkins_index(lat::Real, long::Real, elev::Real)::Float32
    hilong = -abs(Float32(long))
    hielev = Float32(elev) * 100f0
    return ((hielev - 887f0) / 100f0) * 1f0 +
           (Float32(lat) - 39.54f0) * 4f0 +
           (-82.52f0 - hilong) * 1.25f0
end

"Evaluate one crown-width equation family for DBH `d`, crown ratio `cr`, Hopkins `hi`."
@inline function _cw_eval(e::CrownWidthEq, d::Float32, cr::Float32, hi::Float32)::Float32
    fam = e.family
    if fam === :bragg
        return e.a + e.b * fpow(d, e.power)
    end
    # bechtold + braggm use a 5" small-tree floor; ek/smith use 3"
    thr = (fam === :bechtold || fam === :braggm) ? 5f0 : 3f0
    x = d >= thr ? d : thr
    local v::Float32
    if fam === :bechtold
        xc = min(x, e.dbh_cap)
        v = e.a + e.b * xc + e.c * xc * xc + e.cr_coef * cr + e.hi_coef * hi
    elseif fam === :ek || fam === :braggm
        v = e.a + e.b * fpow(x, e.power)
    else  # :smith
        dcm = x * 2.54f0
        # cwcalc.f:1039/875 `0.000809*(D*2.54)**2`: the integer power squares FIRST (c·(dcm·dcm)); the left-assoc
        # c·dcm·dcm is 1 ULP off on some D. MEASURED FVSsn_up 1893394086290487 SIMFIRE 2044 LP 17.52"/21.64":
        # CCFT 0.527689338/1.71056330 live vs 0.5276892/1.7105639 ⇒ stand CCF 257.49997 live vs 257.5 (.sum 257 vs 258).
        v = (e.a + e.b * dcm + e.c * (dcm * dcm)) * 3.28084f0
    end
    d < thr && (v *= d / thr)
    (e.max_cw > 0f0 && v > e.max_cw) && (v = e.max_cw)
    return v
end

"""
    crown_width(coef, sp2, d, h, cr, iwho, lat, long, elev) -> Float32

Crown width (ft) for a tree of species 2-char code `sp2`, DBH `d`, height `h`,
crown ratio `cr`. `iwho==1` → open-grown crown. Unknown species → 0.5. Clamped to
[0.5, 99.9]. Equation data comes from `coef.crown_species` / `coef.crown_eqs`.
"""
function crown_width(coef::SpeciesCoefficients, sp2::AbstractString, d::Real, h::Real,
                     cr::Real, iwho::Integer, lat::Real, long::Real, elev::Real)::Float32
    cw = 0f0
    # sp2 is a pre-stripped key (species.code2 is rstripped at load; structure_stage passes strip()) ⇒
    # no per-call rstrip/String copy. `haskey`+`getindex` instead of `get(…, nothing)` because the latter
    # returns a `Union{Tuple{String,String},Nothing}` whose non-isbits Tuple gets BOXED (32 B/call, per-tree
    # per-cycle); the two-lookup form allocates nothing and is value-identical ⇒ bit-exact.
    if haskey(coef.crown_species, sp2)
        pair = coef.crown_species[sp2]
        eqnum = iwho == 1 ? pair[2] : pair[1]
        if haskey(coef.crown_eqs, eqnum)
            cw = _cw_eval(coef.crown_eqs[eqnum], Float32(d), Float32(cr),
                          hopkins_index(lat, long, elev))
        end
    end
    cw < 0.5f0 && (cw = 0.5f0)
    cw > 99.9f0 && (cw = 99.9f0)
    return cw
end

# -----------------------------------------------------------------------------
# CWIDTH (base/cwidth.f): the per-record CRWDTH(I) array. FVS fills it only at load (fvs.f:207, after CRATET) and at the
# end of every cycle (gradd.f:254, after DENSE/CROWN); TRIPLE copies it to a record's copies and COMPRESS averages it.
# Its consumers in between — SSTAGE (sstage.f:238/276 WK6=CRWDTH(I)) and FFE FMCBA (CWIDTH=CRWDTH(I)) — therefore see the
# dims AND the stand BA (the Crookston BAREA term) of that last CWIDTH call, not a thin's residual BA or a SIMFIRE seam's
# grown small trees. Stored in `t.crown_width` for the variants whose consumers read it.
# -----------------------------------------------------------------------------
# AK/KT/WS/CA run the same base cwidth.f at fvs.f:207 / gradd.f:254: a THINBBA's post-thin StrClass row read the
# residual-BA crown widths in jl (FVSak_g16 10709344010497 2006 Removal_Code 1: cover 23 live / 20 jl, top species YC/MH
# live / RA/YC jl; KT 4718785010690, CA 23742358010900 likewise), and FMCBA's crown biomass the same.
"""
    cweqn_crwdth(s, sp, d) -> Float32

CWEQN user crown-width equation (initre.f option 9 → CWDCOM; cwidth.f:67-74; metric in BC and ON):
`CW = CWDS0 + CWDS1·D + CWDS2·D**CWDS3` for D < CWTDBH, else the CWDL0-3 form — REPLACING CWCALC in CRWDTH(I) for a
species with LSPCWE set, with no [0.5,99.9] clamp. NaN32 when the species has no user equation (⇒ caller uses CWCALC).
Only the CRWDTH(I) array carries it; direct CWCALC calls (ESUCKR sprouts, esuckr.f:314) do not.
"""
@inline function cweqn_crwdth(s::StandState, sp::Integer, d::Float32)::Float32
    c = s.control
    (1 <= sp <= length(c.cweqn_on) && @inbounds(c.cweqn_on[sp])) || return NaN32
    k = @inbounds view(c.cweqn_coef, :, sp)
    met = _metric_variant(s.variant)                       # BC/ON, metric/base/cwidth.f:67-81: DM = DBH·INtoCM, CW·MtoFT
    dm = met ? d * IN_TO_CM : d
    cw = @inbounds d < k[1] ? k[2] + k[3] * dm + k[4] * fpow(dm, k[5]) :    # cwidth.f:69-70 CWDS0+CWDS1*DBH+CWDS2*(DBH**CWDS3)
                              k[6] + k[7] * dm + k[8] * fpow(dm, k[9])      # cwidth.f:72-73 CWDL0+CWDL1*DBH+CWDL2*(DBH**CWDL3)
    return met ? cw * M_TO_FT : cw
end
@inline _cw_or(s::StandState, sp::Integer, d::Float32, cw::Float32) = (u = cweqn_crwdth(s, sp, d); isnan(u) ? cw : u)

"An empty JSP slot (CS 14/68/78, LS 44, NE 71): the class-code builder leaves code2 = \"1\" (blank code * class digit)."
@inline _blank_slot(s::StandState, sp::Integer)::Bool = (c = s.species.code2[sp]; isempty(c) || c == "1" || c == "__")

"""
    _cwcalc_species(s, sp) -> Int

The species whose equation ls|sn|cs/cwcalc.f evaluates for `sp`. Its SELECT CASE(NSP) has no default and CWEQ is never
initialized, so an empty species slot (CS 14/68/78, LS 44, NE 71; only a numeric species field reaches it) keeps the equation of
the call before: in DENSE's species-major CCF loop that of the nearest lower real species with live records. A slot below every real
species gets what the memory still holds: the end of the DENSE before (the highest real species), or no equation (CW 0) when the
regeneration model ran in between, and in the DENSE after the growth routines (gradd.f:192) (measured, CS pairs of planted slots; docs/FVS_SOURCE_BUGS.md).
"""
@inline function _cwcalc_species(s::StandState, sp::Integer)::Int
    _blank_slot(s, sp) || return Int(sp)
    t = s.trees; q = 0; h = 0
    @inbounds for i in 1:t.n
        k = Int(t.species[i]); _blank_slot(s, k) && continue
        q < k < sp && (q = k); k > h && (h = k)
    end
    q == 0 && !s.control.cw_regen && (q = h)
    return q == 0 ? Int(sp) : q
end

"""
    cwidth!(s) -> s

CWIDTH (cwidth.f): CRWDTH(I) for every live record from its current DBH/HT/ICR and the current stand BA (the forest-grown
`tree_crwdth`, the value FVS_TreeList reports). Called at the two FVS CWIDTH points (fvs.f:207, gradd.f:254) in every
variant: base/cwidth.f is in every build, and every variant's FFE reads the stored array (fmcba.f CWIDTH=CRWDTH(I);
ls/on fmcfmd.f:337-470), which TRIPLE copies and COMPRS PROB-weights (comprs.f:922) — so a compression reaches it.
"""
function cwidth!(s::StandState)
    t = s.trees
    east = !_has_forest_crwdth(s.variant); prev = 0   # CWIDTH walks the records: an empty slot takes the previous record's equation
    @inbounds for i in 1:t.n
        sp = Int(t.species[i])
        if east
            if !_blank_slot(s, sp); prev = sp
            elseif prev > 0; sp = prev
            else; t.crown_width[i] = _cw_or(s, sp, t.dbh[i], 0.5f0); continue; end      # no equation yet: CW 0, at the 0.5 floor
        end
        t.crown_width[i] = tree_crwdth(s, sp, t.dbh[i], t.height[i], t.crown_pct[i])
    end
    _fixcw!(s)
    return s
end

# FIXCW (cwidth.f:110-170, act 90): after CRWDTH is filled, every FIXCW activity of the current cycle (OPFIND — at the
# inventory call, ICYC 0, the cycle-1 activities; they are OPDONE only when ICYC > 0, so cycle 1's gradd CWIDTH applies
# them again) multiplies CRWDTH(I) of the matching live records — species IFIX(PRM(1)) (0 all, <0 group), PRM(3) ≤ DBH <
# PRM(4) — by PRM(2), capped at 99.9; PRM(2) < 0 ⇒ 0, PRM(3) < 0 ⇒ 0, PRM(4) ≤ 0 ⇒ 999. CRWDTH is recomputed at the next
# CWIDTH call, so the effect lasts until then: the fired PRM sets are kept (`fixcw_fired`) for the list writers, which
# report CRWDTH(I) of that call (`fixcw_crwdth`).
function _fixcw!(s::StandState)
    fired = s.control.acts.fixcw_fired
    empty!(fired)
    isempty(s.control.acts.fixcw) && return s
    for a in _cycle_acts(s, s.control.acts.fixcw)
        p = a.params
        push!(fired, (p[1], max(p[2], 0f0), max(p[3], 0f0), p[4] <= 0f0 ? 999f0 : p[4]))
    end
    isempty(fired) && return s
    t = s.trees
    @inbounds for i in 1:t.n
        t.crown_width[i] = fixcw_crwdth(s, Int(t.species[i]), t.dbh[i], t.crown_width[i])
    end
    return s
end

"CRWDTH `cw` of a record (species `sp`, DBH `d`) after the FIXCW activities fired at the last CWIDTH call (cwidth.f:110-170)."
@inline function fixcw_crwdth(s::StandState, sp::Integer, d::Float32, cw::Float32)
    fired = s.control.acts.fixcw_fired
    isempty(fired) && return cw
    @inbounds for (isp, m, lo, hi) in fired
        if sp_field_matches(s.control, unsafe_trunc(Int, isp), sp) && lo <= d < hi
            cw *= m
            cw > 99.9f0 && (cw = 99.9f0)
        end
    end
    return cw
end

"The CRWDTH(I) a consumer reads: the stored CWIDTH value when set, else computed from the record's current dims (0 with a FIXCW multiplier of 0)."
@inline function stored_crwdth(s::StandState, i::Integer)
    t = s.trees; t.crown_width[i] > 0f0 && return t.crown_width[i]
    sp = Int(t.species[i])
    return fixcw_crwdth(s, sp, t.dbh[i], tree_crwdth(s, sp, t.dbh[i], t.height[i], t.crown_pct[i]))
end
