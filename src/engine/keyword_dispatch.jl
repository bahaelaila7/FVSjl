# =============================================================================
# keyword_dispatch.jl — process a keyword stream into stand state
#
# Ported from: base/initre.f  (the giant computed-GOTO keyword processor).
#
# INITRE reads keyword records and dispatches each to a handler that mutates the
# stand. We replace the 147-way computed GOTO with named handler functions keyed
# on the keyword. A few keywords pull additional raw lines from the stream
# (TREEFMT reads 2, STDIDENT reads 1); those handlers take the `KeywordReader`.
#
# Scope note: this implements the keywords exercised by the SN test set; others
# are recognized as no-ops (KNOWN_NOOP) so processing doesn't choke. Handlers are
# added here as later chunks need them (thinning, fire, econ, ...).
# =============================================================================

# Variant-AGNOSTIC no-ops for the PROJECTION: keywords that change no growth or `.sum` value in any variant — I/O, echo, debug and
# report control, and requests for a report table. What they do to the reports is done where the report is written (src/io). Variant-SPECIFIC no-op determinations live with each variant (see
# `variant_noop_keywords`) so they get re-verified per variant — the MANAGED bug (a real SN
# growth effect once mislabeled inert) is why that split matters.
const KNOWN_NOOP = Set([
    # pure I/O / echo / debug / report control
    "SCREEN", "NOSCREEN", "ECHOSUM", "ECHO", "NOECHO", "NOSUM",
    "NODEBUG", "DEBUG", "REWIND", "ENDFILE", "FVSSTAND",
    # bare-stand flag (also handled explicitly below; harmless here)
    "NOTREES",
    # DELOTAB (option 92 :9200): ITABLE(1..5) suppress printed .out tables only (disply.f:60-407, fvs.f:157/326; the
    # DBSSUMRY call in sumout.f:209 is not gated by it).
    "DELOTAB",
])

"""
    variant_noop_keywords(variant) -> Set{String}

Keywords that are inert *for this variant* but NOT guaranteed inert for others — so each
new variant supplies its own set (default empty). The dispatch treats these as no-ops
alongside the variant-agnostic [`KNOWN_NOOP`]. Re-verify by tracing the keyword's effect
variable when porting another variant.
"""
const EMPTY_STRING_SET = Set{String}()
variant_noop_keywords(::AbstractVariant) = EMPTY_STRING_SET

"Read one raw (un-lexed) line from the keyword stream, advancing the record count."
function read_raw_line!(kr::KeywordReader)
    kr.record_count += 1
    return readline(kr.io)
end

# --- individual keyword handlers (each ported from its initre.f label) --------

# OPTION 52 — CUTEFF (initre.f:5400): the default proportion of selected trees removed/affected,
# used where THINPRSC/THINAUTO cuteff or HTGSTOP/TOPKILL PRB is left blank (replaces the 1.0 default).
function kw_cuteff!(s::StandState, rec::KeywordRecord)
    rec.present[1] && (s.control.cut_eff = Float32(rec.values[1]))
    return
end

# OPTION 12 — TFIXAREA (initre.f:816): total fixed plot area. NOTRE then expands the small-tree
# (DBH < BRK) sample by FP = 1/TFPA instead of the default fixed_plot_inv/π (notre.f:45).
function kw_tfixarea!(s::StandState, rec::KeywordRecord)
    rec.present[1] && (s.plot.total_fixed_plot = Float32(rec.values[1]))
    return
end

# OPTION 10 — DESIGN (initre.f:743): plot design.
function kw_design!(s::StandState, rec::KeywordRecord)
    p, v = s.plot, rec.values
    rec.present[1] && (p.baf = v[1])
    rec.present[2] && (p.fixed_plot_inv = v[2])
    rec.present[3] && (p.min_dbh_var_plot = v[3])
    rec.present[4] && (p.points_inv = unsafe_trunc(Int32, v[4]); s.control.iptinv_set = true)
    rec.present[5] && (p.nonstockable = unsafe_trunc(Int32, v[5]); s.control.nonstk_set = true)
    rec.present[6] && (p.sample_weight = v[6])
    (p.sample_weight <= 0f0 && p.points_inv > 0) && (p.sample_weight = Float32(p.points_inv))
    g = v[7]
    (g > 1f0 && g <= 100f0) && (g *= 0.01f0)
    (g > 0f0 && g <= 1f0) && (p.gross_space = g)
    return
end

# OPTION 11 — NUMCYCLE (initre.f:771).
function kw_numcycle!(s::StandState, rec::KeywordRecord)
    n = rec.values[1]
    if n >= 1f0 && unsafe_trunc(Int32, n) <= MAXCYC
        s.control.ncycle = unsafe_trunc(Int32, n)
    else
        kerr!(s, 4)                                       # initre.f:833-836
    end
    return
end

# OPTION 106 — MODTYPE (vbase/initre.f:3541-3586; the canada/bc and metric copies are the same). Field 1 = the GENGYM model type
# IMODTY, read by CR only (cr/sitset.f:90 replaces a value outside 1-5 by DEFMT); field 3 = the forest type, every variant.
function kw_modtype!(s::StandState, rec::KeywordRecord)
    s.variant isa CentralRockies && rec.present[1] && (s.plot.model_type = unsafe_trunc(Int32, rec.values[1]))
    t = rec.present[3] ? unsafe_trunc(Int32, rec.values[3]) : s.plot.user_forest_type
    m = _mrep(s); m === nothing && (set_user_forest_type!(s, t); return)
    q = m.out; m.out = IOBuffer()                      # FORTYP's lines stand between the two of the echo (initre.f:3753)
    set_user_forest_type!(s, t); m.e[:fortyp_lines] = String(take!(m.out)); m.out = q
    return
end

# The user's forest type IFORTP (initre.f:3563-3583, dbsstandin.f:811-832): a value over 999 is decoded (last three digits) and
# holds for every cycle (LFLAGV, which only an invalid type resets); FORTYP(IXF=1) then drops a type that is not in its list
# (fortyp.f:158-173; a type <= 0 returns before that check).
function set_user_forest_type!(s::StandState, ifortp::Int32)
    p = s.plot
    if ifortp > 999
        x = Float32(ifortp) / 1000f0 + 0.00001f0
        ifortp = unsafe_trunc(Int32, (x - Float32(unsafe_trunc(Int32, x))) * 1000f0)
        p.forest_type_const = true
    end
    dbg(s, "FORTYP", 0) && rptl(s, " IN FORTYP_1: ICYC,IXF,IFORTP = ", 0, 1, ifortp)
    if ifortp > 0 && !(ifortp in s.coef.forest_type_codes)
        rpt(s, "(/' ********   WARNING, INVALID FOREST TYPE WAS INP','UT BY USER, FOREST TYPE WILL BE CALCULATED BY MODEL')")
        ifortp = Int32(0); p.forest_type_const = false
    end
    p.user_forest_type = ifortp
    dbg(s, "FORTYP", 0) && rptl(s, " IN FORTYP_10: FIATYP,SDIFIA,", "ISZCL,ISTCL,IIFORTP = ", Float32(ifortp), 0f0, get(_mrep(s).e, :fortyp0, (0, 0, 0))...)   # still those of the stand before
    return
end

# OPTION 2 — TIMEINT (vbase/initre.f:1200): cycle length (IY). Field 1 = cycle index (0/absent =
# all cycles), field 2 = period length in years (default 10). The uniform path sets s.control.year
# (YR/IFINT), the cycle length threaded through the growth models — DDS/HTG scale by FINT/5,
# autcor/year-age by it. A per-cycle index N stores the override in cycle_lengths[N+1] (Fortran
# `I=IABS(ARRAY(1))+1; IY(I)=I2`); build_cycle_schedule! cumulates it into the boundary years.
function kw_timeint!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present
    len = pr[2] ? Float32(unsafe_trunc(Int32, v[2])) : 10f0      # I2=IFIX(ARRAY(2))
    cyc = pr[1] ? abs(unsafe_trunc(Int32, v[1])) : Int32(0)
    if cyc <= 0
        s.control.year = len                                      # all cycles (uniform period): DO 1230 also overwrites the
        fill!(s.control.cycle_lengths, Int32(0))                  # lengths that earlier cards gave to single cycles
        s.control.ev_x.timeint_all = true
    else
        idx = Int(cyc) + 1
        idx > MAXCY1 && (kerr!(s, 4); return)                        # initre.f:570-573
        s.control.cycle_lengths[idx] = nint(len)                     # cycle N → IY(N+1) = len
    end
    return
end

# OPTION 134 — CYCLEAT (vbase/initre.f:13400): request an extra cycle boundary at a calendar year.
# Collects de-duplicated positive years into control.cycleat_years (Fortran IWORK1); fvs.f /
# build_cycle_schedule! later inserts each as a new boundary strictly inside the run (without
# extending the end or moving the start), increasing the effective cycle count.
function kw_cycleat!(s::StandState, rec::KeywordRecord)
    yr = unsafe_trunc(Int32, rec.values[1])               # NEWYR=IFIX(ARRAY(1)); a blank field is 0
    yr <= 0 && (kerr!(s, 4); return)                      # initre.f:5468-5471
    yr in s.control.cycleat_years || push!(s.control.cycleat_years, yr)
    return
end

# STRCLASS (ksstag.f): activate the stand structural-stage classification (SSTAGE) + optionally
# override its thresholds. Field 1 = print code (0 = compute but don't print, else print; the
# table of the main report is mr_strclass_head! and what follows it in io/report_tables.jl). Fields 2-7 override
# GAPPCT/SSDBH/SAWDBH/CCMIN/TPAMIN/PCTSMX. The class is then available as the event-monitor
# variables BSCLASS/ASCLASS (structural class), BSTRDBH/ASTRDBH (uppermost-stratum DBH),
# BCANCOV/ACANCOV (canopy cover).
function kw_strclass!(s::StandState, rec::KeywordRecord)
    s.control.strclass_on = true
    v = rec.values; pr = rec.present
    (pr[1] && rpt_on(s)) && (_mrep(s).e[:strclass] = v[1] != 0)                       # LPRNT (ksstag.f:36-44)
    d = s.control.strclass_thresh                       # (gappct, ssdbh, sawdbh, ccmin, tpamin, pctsmx)
    s.control.strclass_thresh = (
        pr[2] ? Float32(v[2]) : d[1], pr[3] ? Float32(v[3]) : d[2], pr[4] ? Float32(v[4]) : d[3],
        pr[5] ? Float32(v[5]) : d[4], pr[6] ? Float32(v[6]) : d[5], pr[7] ? Float32(v[7]) : d[6])
    return
end

# NOHTDREG (keyword option 60) — HT-DBH REGRESSION CALIBRATION control (LHTDRG), NOT an establishment flag.
# Field 2 > 0 INVOKES the per-species height-diameter calibration (LHTDRG=.TRUE.); blank/zero SUPPRESSES it (the
# eastern default, sn/grinit.f:104). The invoke form drives: cratet.f's ≥3-obs Wykoff intercept fit + calibrated dub
# (dub_missing_heights!, HT2 from eastern_wykoff_ht12 for SN/CS/LS/NE), and regent.f's Wykoff small-tree / LESTB DBH
# branch for IABFLG≠1 species (regent_wykoff_dk).
function kw_nohtdreg!(s::StandState, rec::KeywordRecord)
    # initre.f:2605-2674: field 1 = species (SPDECD; <0 group / 0 or blank = all / >0 one), field 2 = invoke flag.
    # field 2 > 0 ⇒ LHTDRG[sp]=TRUE (invoke the HT-DBH calibration); blank/0 ⇒ LHTDRG[sp]=FALSE (= grinit default).
    invoke = length(rec.present) >= 2 && rec.present[2] && Float32(rec.values[2]) > 0f0
    isp = _spdecd_field(s, rec, 1); isp === nothing && return
    fl = s.control.ht_drag_sp
    _each_spdecd(sp -> (fl[sp] = invoke), s, isp, length(fl))
    return
end

# MORTMSB (base keyword option 137) — ALTERNATE "mature-stand breakup" mortality. Sets the 6 MSB params used
# by the morts.f alternate-mortality block + msbmrt.f kill routine. Field validation + reset-all-on-error mirror
# initre.f:13700-13714 exactly: a bad field dumps an error and restores ALL params to their (MSB-off) defaults.
function kw_mortmsb!(s::StandState, rec::KeywordRecord)
    c = s.control; v = rec.values; pr = rec.present; np = length(pr)
    f(i) = (np >= i && pr[i]) ? Float32(v[i]) : nothing
    hi = s.variant isa Ontario ? 999f0 * 0.3937f0 : 999f0
    reset_msb!() = (c.msb_qmd = hi; c.msb_slope = 0f0; c.msb_eff = 0.90f0;
                    c.msb_dlo = 0f0; c.msb_dhi = hi; c.msb_flag = Int32(1))
    bad() = (kerr!(s, 4); reset_msb!())                   # KEYDMP + ERRGRO 4, GOTO 13714
    q = f(1); if q !== nothing; (q > 0f0) ? (c.msb_qmd = q) : (return bad()); end          # QMDMSB > 0
    sl = f(2); if sl !== nothing; ((_metric_variant(s.variant) ? -10f0 < sl : -10f0 <= sl) && sl <= -1.605f0) ? (c.msb_slope = sl) : (return bad()); end  # SLPMSB ∈ [−10,−1.605]
    ef = f(3); if ef !== nothing; (0f0 < ef <= 1f0) ? (c.msb_eff = ef) : (return bad()); end   # EFFMSB ∈ (0,1]
    dl = f(4); (dl !== nothing && dl >= 0f0) && (c.msb_dlo = dl)                              # DLOMSB ≥ 0
    dh = f(5); (dh !== nothing && dh >= 0f0) && (c.msb_dhi = dh)                              # DHIMSB ≥ 0
    c.msb_dlo >= c.msb_dhi && return bad()                                                    # range must be non-empty
    mf = f(6); if mf !== nothing; (1f0 <= mf <= 3f0) ? (c.msb_flag = Int32(trunc(mf))) : (return bad()); end  # MFLMSB ∈ {1,2,3}
    return
end

# CARBREPT (FFE carbon extension): request the per-cycle Stand Carbon Report. CARBCALC field 1
# selects the carbon-calculation method (0 = FFE fuel-based, 1 = JENKINS national biomass — the
# default and the only one FVSjl's live pools implement via `stand_live_carbon`/`jenkins_biomass`).
kw_carbrept!(s::StandState, ::KeywordRecord) = (s.control.carbon_report_on = true; nothing)
function kw_carbcalc!(s::StandState, rec::KeywordRecord)
    # FLD1 method (0=FFE*, 1=Jenkins), FLD2 units (0=US t/ac*, 1=metric t/ha, 2=metric t/ac). fmin.f opt 46.
    length(rec.present) >= 1 && rec.present[1] && (s.control.carbon_method = Int32(clamp(round(Int, rec.values[1]), 0, 1)))
    length(rec.present) >= 2 && rec.present[2] && (s.control.carbon_units  = Int32(clamp(round(Int, rec.values[2]), 0, 2)))
    return
end

# OPTION 13 — GROWTH (vbase/initre.f:2300): the INPUT growth-data type codes + measurement periods
# used by the LSTART calibration — field 1 = IDG (diameter data type: 0 none/increment, 1/3 = the DG
# field is past DBH → PDBH, 2 = increment), 2 = FINT (DG measurement period), 3 = IHTG (height data
# type), 4 = FINTH (HTG period), 5 = FINTM (mortality period). Defaults IDG/IHTG=0, periods=5 — which
# reads the DG field as the increment over 5 years. IDG 1/3 (past DBH, intree.f:531-537) and the other FINT values
# enter through the tree reader and the LSTART calibration (dgdriv.f:330).
function kw_growth!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present
    pr[1] && (s.control.growth_idg = nint(v[1]))
    pr[2] && v[2] > 0f0 && (s.control.growth_fint = Float32(v[2]); s.control.growth_dg_set = true)
    pr[3] && (s.control.growth_ihtg = nint(v[3]))
    pr[4] && v[4] > 0f0 && (s.control.growth_finth = Float32(v[4]))
    pr[5] && v[5] > 0f0 && (s.control.growth_fintm = Float32(v[5]))
    # canada/bc/initre.f:2300 (and ON's metric/vbase/initre.f:832-838) keep the INTEGER periods vbase comments out:
    # IFINT = IFIX(ARRAY(2)), FINT = FLOAT(IFINT), IFINTH = IFIX(ARRAY(4)), FINTH = FLOAT(IFINTH). IFINTH is the LSTART
    # small-tree height calibration's NTYR (bc/regent.f:1106 ⇒ NPER subcycles); vbase never sets it from GROWTH.
    if s.variant isa BritishColumbia || s.variant isa Ontario
        ctl = s.control
        ctl.growth_fint = Float32(trunc(Int32, ctl.growth_fint))   # IFINT is IFIX(FINT) wherever else it is set (dbsstandin)
        pr[2] && v[2] > 0f0 && (ctl.dbs_ifint = trunc(Int32, v[2]))  # IFINT itself ⇒ the inventory FVS_TreeList PrdLen
        pr[4] && v[4] > 0f0 && (ctl.growth_ifinth = trunc(Int32, v[4]))
        ctl.growth_finth = Float32(ctl.growth_ifinth)
    end
    return
end

# OPTION 16 — INVYEAR (initre.f:895).
function kw_invyear!(s::StandState, rec::KeywordRecord)
    rec.present[1] && (s.control.cycle_year[1] = unsafe_trunc(Int32, rec.values[1]))   # IFIX
    return
end

# OPTION 94 — SITECODE (vbase/initre.f:9600-9634). Field 1 = species (alpha/FIA/numeric code, SPGROUP name, or
# 0/blank/ALL = every species) decoded by SPDECD; field 2 = site index; field 3 > 0 = force this species to be the
# site species. The site species is the FIRST SITECODE species (ISISP set only while still 0, :9604/:9625), and a
# value ≤ 7 is a Dunning code, never stored as SITEAR (:9631 `> 7.`, group :9608 / all :9613 `> 5.`).
# (jl had read field 1 numerically only: an alpha code `SITECODE ES 90` decoded to 0 ⇒ every species got SI 90 and
# the site species stayed the SITSET default.)
function kw_sitecode!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present; p = s.plot
    is = _spdecd_field(s, rec, 1)
    is === nothing && return                                   # :9603 IS=-999 ⇒ GOTO 10
    if is < 0                                                  # :9605-9612 species group
        grp = s.control.sp_groups[-is]
        (p.site_species == 0 && !isempty(grp)) && (p.site_species = grp[1])
        if pr[2] && v[2] > 5f0
            for sp in grp; p.sp_site_index[sp] = v[2]; end
        end
    elseif is == 0                                             # :9613-9622 all species
        if !pr[2]
            kerr!(s, 4); return                              # KEYDMP + ERRGRO(.TRUE.,4) ⇒ GOTO 10
        end
        v[2] > 5f0 && fill!(p.sp_site_index, v[2])
    else                                                       # :9624-9633 one species
        p.site_species == 0 && (p.site_species = Int32(is))
        (pr[2] && v[2] > 7f0) && (p.sp_site_index[is] = v[2])
        (pr[3] && v[3] > 0f0) && (p.site_species = Int32(is))
    end
    # :9636-9648 a field-2 value ≤ 7 is a Dunning site class: CALL DUNN(ARRAY(2)) after the SITEAR/ISISP handling above.
    (pr[2] && v[2] <= 7f0) && dunn!(s.variant, p, v[2])
    pr[2] && (p.site_index = v[2])
    return
end

# DUNN(SS) — the Dunning site-class → SITEAR conversion that SITECODE (initre.f:9636-9648) and the DB SITE_INDEX ≤ 7
# (dbsstandin.f:763-772) call. Only CA/OC (ca/dunn.f), NC (nc/dunn.f), SO (so/dunn.f), WS (ws/dunn.f) and ON
# (canada/on/dunn.f) link a real DUNN (bin/FVS<v>_sourceList.txt); every other variant links the ie/dunn.f dummy.
# IST = INT(SS+1.0) indexes the 8-entry DUNN50/DUNN99 tables; an SS outside [0,8) reads past them in FVS (no guard) —
# jl leaves SITEAR untouched there.
const _DUNN50 = Float32[106, 90, 75, 56, 49, 39, 31, 23]       # ca|nc|so|ws/dunn.f DATA DUNN50
const _DUNN99 = Float32[140, 121, 102, 81, 67, 54, 44, 36]     # so|ws/dunn.f DATA DUNN99
const _DUNN_ADJ_CA = Float32[                                  # ca/dunn.f DATA ADJFAC (MAXSP=50; OC links it too)
    0.90, 0.76, 0.90, 1.00, 1.00, 1.00, 1.00, 0.90, 0.90, 0.90,
    0.90, 0.90, 0.90, 0.90, 1.00, 1.00, 0.90, 1.00, 0.90, 0.90,
    0.76, 0.76, 1.00, 0.76, 0.90, 0.57, 0.57, 0.57, 0.57, 0.57,
    0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57,
    0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 0.57, 1.00]
const _DUNN_ADJ_NC = Float32[0.90, 0.90, 1.00, 1.00, 0.57, 0.76, 0.57, 0.57, 1.00, 1.00, 0.57, 1.00]   # nc/dunn.f
const _DUNN_ADJ_SO = Float32[                                  # so/dunn.f DATA ADJFAC (MAXSP=33)
    0.90, 0.90, 1.00, 1.00, 0.90, 0.76, 0.82, 1.00, 1.00, 1.00,
    0.57, 1.00, 1.00, 1.00, 1.00, 0.90, 1.00, 1.00, 0.90, 0.76,
    1.00, 0.57, 0.57, 0.57, 0.57, 1.00, 0.76, 0.57, 1.00, 1.00,
    1.00, 1.00, 0.57]
const _DUNN_I99_SO = Int8[                                     # so/dunn.f DATA I99 (1 ⇒ the 100-yr DUNN99 base)
    0, 1, 0, 0, 1, 0, 0, 1, 0, 1, 1, 0, 1, 0, 1, 1, 0, 1, 0, 1, 1, 1, 1, 2, 1, 1, 0, 1, 1, 1, 1, 0, 1]
const _DUNN_ADJ_WS = Float32[                                  # ws/dunn.f DATA ADJFAC (MAXSP=43)
    0.90, 1.00, 1.00, 1.00, 0.76, 1.00, 1.00, 1.00, 0.90, 0.90,
    0.90, 1.00, 1.00, 0.90, 0.90, 0.90, 0.90, 1.00, 0.90, 0.90,
    0.00, 1.00, 1.00, 0.90, 0.90, 0.90, 0.90, 0.60, 0.45, 0.45,
    1.00, 0.60, 0.50, 0.60, 0.50, 0.75, 0.55, 0.60, 0.50, 0.50,
    1.00, 0.90, 0.57]
_dunn_ist(ss::Float32) = (x = ss + 1f0; (x >= 1f0 && x < 9f0) ? trunc(Int, x) : 0)   # IST = INT(SS+1.0)
dunn!(::AbstractVariant, p, ss::Float32) = p                   # ie/dunn.f: dummy (every other variant)
function _dunn_adj!(p, ss::Float32, adj::Vector{Float32})      # ca/dunn.f:41-46, nc/dunn.f:36-41: SITEAR = DU50·ADJFAC
    ist = _dunn_ist(ss); ist == 0 && return p
    du50 = _DUNN50[ist]
    @inbounds for i in 1:length(p.sp_site_index); p.sp_site_index[i] = du50 * adj[i]; end
    return p
end
dunn!(::Union{CentralCalifornia,OregonCoast}, p, ss::Float32) = _dunn_adj!(p, ss, _DUNN_ADJ_CA)
dunn!(::Klamath, p, ss::Float32) = _dunn_adj!(p, ss, _DUNN_ADJ_NC)
function dunn!(::SouthCentralOregon, p, ss::Float32)           # so/dunn.f:47-56
    ist = _dunn_ist(ss); ist == 0 && return p
    du50 = _DUNN50[ist]; du99 = _DUNN99[ist]; si = p.sp_site_index
    @inbounds for i in 1:length(si)
        si[i] = du50 * _DUNN_ADJ_SO[i]
        _DUNN_I99_SO[i] == 1 && (si[i] = du99 * _DUNN_ADJ_SO[i])
    end
    si[24] = si[24] + (du99 * _DUNN_ADJ_SO[24] - si[24]) * (3f0 / 5f0)
    si[5] = si[5] / 3.28083333f0
    return p
end
function dunn!(::WestSierra, p, ss::Float32)                   # ws/dunn.f:41-55
    ist = _dunn_ist(ss); ist == 0 && return p
    du50 = _DUNN50[ist]; du99 = _DUNN99[ist]; si = p.sp_site_index
    @inbounds for i in 1:length(si)
        si[i] = i == 21 ? 20.0f0 + 0.3846f0 * (du99 - 36.0f0) :
                i == 41 ? du99 * _DUNN_ADJ_WS[i] : du50 * _DUNN_ADJ_WS[i]
    end
    return p
end
# canada/on/dunn.f: SITEAR(ISISP) = SS (the SITECODE value already ×MtoFT, metric/vbase/initre.f:9600). With no site
# species yet (ISISP=0, e.g. `SITECODE ALL 2`) FVS writes SITEAR(0) — out of bounds; jl does not reproduce that write.
function dunn!(::Ontario, p, ss::Float32)
    p.site_species >= 1 && (p.sp_site_index[p.site_species] = ss)
    return p
end

"""
    mults_managed!(s)

base/mults.f KIND 7 (called at the top of every growth cycle's DGDRIV, e.g. ak/dgdriv.f:130-133, not during calibration):
OPFIND(1,82) the dated MANAGED activities of this cycle in IOPSRT order, OPDONE each, MANAGD = INT(PRM(1)) of the last.
"""
function mults_managed!(s::StandState)
    for i in _esnutr_opfind(s, Int32(82), Int(s.control.cycle) + 1)
        s.plot.managed = unsafe_trunc(Int32, s.control.schedule[i].params[1])
    end
    return s
end

"""
    kw_managed!(s, rec)

MANAGED (initre.f:10000): set the managed-stand flag (`MANAGD`), which turns on the DGF
planted/managed diameter-growth term — `kplant = MANAGD>0 ? 1 : 0`, added as
`dg_planted[sp]·kplant` to ln(DDS) (dgf.f:179/328). With no date (or date ≤ 0): immediate
— an explicit field-2 value of 0 sets unmanaged, anything else (incl. a bare `MANAGED`
card) sets managed. A *dated* MANAGED (field 1 > 0) is OPNEW(…,IDT,82,1,ARRAY(2)) with field 2 taken as is (blank ⇒ 0,
no default to 1, initre.f:10000-10020); `mults_managed!` applies it.
"""
function kw_managed!(s::StandState, rec::KeywordRecord)
    v = rec.values; p = rec.present
    idt = p[1] ? nint(v[1]) : Int32(0)
    if idt > 0
        push!(s.control.schedule, ScheduledActivity(idt, Int32(82), (p[2] ? Float32(v[2]) : 0f0, 0f0, 0f0, 0f0, 0f0, 0f0), 0f0))
        return
    end
    s.plot.managed = (p[2] && v[2] == 0f0) ? Int32(0) : Int32(1)
    return
end

"""
    kw_permafrost!(s, rec)

PRMFROST (initre.f option 146, :14600-14620): field 2 blank ⇒ KEYDMP + FVS04, ignored; else OPNEW(IDT, 445, 1, ARRAY(2))
(IDT=1 unless field 1). GRINCR (`apply_permafrost!`) sets LPERM when the activity's cycle comes.
"""
function kw_permafrost!(s::StandState, rec::KeywordRecord)
    v = rec.values; p = rec.present
    (length(p) >= 2 && p[2]) || (kerr!(s, 4); return)
    idt = p[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
    push!(s.control.acts.permafrost, ScheduledActivity(idt, Int32(445), (Float32(v[2]), 0f0, 0f0, 0f0, 0f0, 0f0)))
    return
end

# grincr.f:206-221: every PRMFROST activity of this cycle (OPSORT order) — PRM(1) = 0 ⇒ LPERM false, = 1 ⇒ true, other
# values leave it. Called at the top of GRINCR, after SETSITE (every variant's grincr.f; only AK's DGF reads LPERM).
function apply_permafrost!(s::StandState)
    isempty(s.control.acts.permafrost) && return
    for a in _cycle_acts(s, s.control.acts.permafrost)
        a.params[1] == 0f0 && (s.control.permafrost = false)
        a.params[1] == 1f0 && (s.control.permafrost = true)
        dbg_line!(s, :grincr, "(' IN GRINCR PROCESSED PERMFRST - LPERM: ',L2)", s.control.permafrost)
    end
    return
end

"""
    kw_ccadj!(s, rec)

CCADJ (initre.f option 145, :14500-14512): with field 1 blank, a non-blank field 2 sets CCCOEF at once (blank: echo only);
otherwise OPNEW(IFIX(field 1), 444, 1, ARRAY(2)) — applied by SSTAGE's UPDATECCCOEF (`update_cccoef!`).
"""
function kw_ccadj!(s::StandState, rec::KeywordRecord)
    v = rec.values; p = rec.present
    if !p[1]
        (length(p) >= 2 && p[2]) && (s.control.cc_coef = Float32(v[2]))
        return
    end
    s.control.acts.seq += 1
    push!(s.control.acts.ccadj, ScheduledActivity(unsafe_trunc(Int32, Float32(v[1])), Int32(444),
          ((length(p) >= 2 && p[2]) ? Float32(v[2]) : 0f0, Float32(s.control.acts.seq), 0f0, 0f0, 0f0, 0f0), 1f0))
    return
end

"""
    update_cccoef!(s, iba)

SSTAGE(IBA, ICYC) entry (sstage.f:94-98, every call — STRCLASS or not; ICYC = the current FVS cycle): UPDATECCCOEF
(sstage.f:904-939) fetches the cycle's CCADJ activities not yet done (OPFIND, OPSORT order; a PARMS one is evaluated by
its OPGET — undefined ⇒ FVS21, deleted — and NP < 1 skips it) and sets CCCOEF2 = PRM(1) when ICYC > 1 and IBA = 1,
else CCCOEF = PRM(1); after each, OPDONE(1, …) marks the FIRST activity of the list done (so a later one of the same
cycle is applied again by the next SSTAGE call). Then ICYC > 1, IBA = 2 and CCCOEF2 ≠ 1 ⇒ CCCOEF = CCCOEF2.
"""
function update_cccoef!(s::StandState, iba::Integer)
    c = s.control; acts = c.acts
    icyc = Int(c.cycle) + 1
    iba == 1 && mr_op_cycle!(s)                       # OPCSET (grincr.f:73) comes first
    if !(isempty(acts.ccadj) && !any(a -> a.kw == "CCADJ", c.ev_x.parms_acts))
        yrof(d) = act_year(s, d)
        todo = Any[]
        for a in acts.ccadj
            (act_due(s, a.year) && !((Int(a.params[2]), icyc) in acts.done)) && push!(todo, ((yrof(a.year), Int(a.params[2])), a))
        end
        for a in c.ev_x.parms_acts
            (a.kw == "CCADJ" && act_due(s, a.idt)) && push!(todo, ((yrof(a.idt), a.seq), a))
        end
        sort!(todo; by = first)
        op_find!(s, 444)
        ctx = ev_stale_ctx(s)                              # SSTAGE(1) precedes EVMON: last loaded registers
        for (k, (key, a)) in enumerate(todo)
            if a isa ScheduledActivity
                (a.aux < 1f0) && continue
                v = a.params[1]
            else                                           # OPGET → OPEVAL
                filter!(x -> x !== a, c.ev_x.parms_acts)
                vals = Float32[]; bad = false
                for arg in a.args
                    x, irc = eval_event_rc(arg, ctx)
                    (irc != 0 || isnan(x)) && (bad = true; break)
                    push!(vals, x)
                end
                if bad
                    errgro!(s, 21); push!(acts.done, (key[2], icyc)); op_parms!(s, a.args, nothing); continue
                end
                e = ScheduledActivity(Int32(a.idt <= 0 ? run_dated(current_cycle_year(s)) : a.idt), Int32(444),
                                      (isempty(vals) ? 0f0 : vals[1], Float32(key[2]), 0f0, 0f0, 0f0, 0f0), length(vals) == 1 ? 1f0 : 0f0)
                push!(acts.ccadj, e); todo[k] = (key, e); op_parms!(s, a.args, vals)
                length(vals) == 1 || continue                # NP < 0 with more than MXPM = 1 (opfind.f OPGET)
                v = vals[1]
            end
            (icyc > 1 && iba == 1) ? (c.cc_coef2 = v) : (c.cc_coef = v)
            push!(acts.done, (todo[1][1][2], icyc))          # OPDONE(1,IDATE): the list's FIRST activity
            k == 1 && op_find!(s, 444) > 0 && op_done!(s, 1, key[1]; rank = iba == 1 ? 6 : 52)
        end
    end
    (icyc > 1 && iba == 2 && c.cc_coef2 != 1f0) && (c.cc_coef = c.cc_coef2)
    return
end

"""
    kw_bamax!(s, rec)

BAMAX (initre.f:6800, option 66): pin the stand's maximum basal area. With field 1 > 0,
`ba_max = field 1` (LBAMAX). `site_index_setup!` then derives every species' SDImax
default from it (`sp_sdi_def = BAMAX / (0.5454154·PMSDIU)`, sdical.f:208) instead of the
per-species SDI constants, so the SDImax-driven self-thinning mortality is keyed to the
user's BAMAX. Without the keyword (`ba_max == 0`) the SDImax stays dynamic, as before.
"""
function kw_bamax!(s::StandState, rec::KeywordRecord)
    rec.present[1] && rec.values[1] > 0f0 && (s.control.ba_max = Float32(rec.values[1]); s.control.lbamax = true)   # initre.f:2556-2559
    return
end

"""
    kw_compress!(s, rec)

COMPRESS (initre.f:8000, option 78): schedule tree-record compression (act 250) — reduce
the record list to `target` classes (field 2, default MAXTRE/2 = 1500), finding `pn1`%
(field 3, default 50) of the classes by Method-1 attribute breaks and the rest by Method-2
principal-component splitting (comprs.f). Field 1 is the date/cycle (default 1).

`apply_compress!` (compress.jl) runs it.
"""
function kw_compress!(s::StandState, rec::KeywordRecord)
    v = rec.values; p = rec.present
    yr = p[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)   # date/cycle (default 1)
    target = p[2] ? v[2] : Float32(variant_maxtre(s.variant) ÷ 2)   # target records (default MAXTRE/2)
    pn1 = p[3] ? v[3] : 50f0                            # % via Method 1 (default 50)
    push!(s.control.schedule, ScheduledActivity(yr, Int32(250), (target, pn1, 0f0, 0f0, 0f0, 0f0)))
    return
end

"""
    kw_nocalib!(s, rec)

NOCALIB (initre.f:5800, option 56): disable diameter-growth self-calibration (LDGCAL) for a
species — field 1 is `0`/blank = all, `−N` = SPGROUP, else a code. Clears `dg_calib_sp[sp]`
so `calibrate_diameter_growth!` skips the COR fit (the species uses its uncalibrated DG) and, as LHTCAL
(initre.f:2298-2319), REGENT's small-tree height calibration (`_lhtcal`).
"""
function kw_nocalib!(s::StandState, rec::KeywordRecord)
    isp = _spdecd_field(s, rec, 1); isp === nothing && return      # initre.f:2287
    fl = s.control.dg_calib_sp
    _each_spdecd(sp -> (fl[sp] = false), s, isp, length(fl))
    return
end

"""
    kw_sdicalc!(s, rec)

SDICALC (initre.f:14000, option 1400): choose the SDI method + min-DBH thresholds. Field 1 =
`DBHSTAGE` (Reineke min DBH), field 2 = `DBHZEIDE` (Zeide min DBH), field 3 ≥ 1 ⇒ Zeide method
else Reineke. Sets the SHARED `zeide_sdi` (LZEIDE) flag, so BOTH the reported `.sum` SDI column
(`stand_sdi`) AND the SDImax self-thinning mortality (`mortality.jl`, which already reads it)
follow the chosen method — matching Fortran, where SDICALC's LZEIDE drives both.
"""
function kw_sdicalc!(s::StandState, rec::KeywordRecord)
    p = rec.present; v = rec.values
    s.control.dbh_stage = p[1] ? Float32(v[1]) : 0f0      # initre.f:5794-5797: blank ⇒ 0, not the variant's default
    s.control.dbh_zeide = p[2] ? Float32(v[2]) : 0f0
    s.control.zeide_sdi = v[3] >= 1f0                 # field 3 ≥ 1 ⇒ Zeide, else Reineke
    s.control.sdi_method = s.control.zeide_sdi ? "ZEIDE  " : "REINEKE"
    return
end

"""
    kw_resetage!(s, rec)

RESETAGE (initre.f:9500, option 93): OPNEW(IDT, 443, 1, ARRAY(2)) — field 1 the date (IFIX, blank ⇒ cycle 1), field 2
the new age. RESAGE (`resage!`) applies it after the cycle's DISPLY.
"""
function kw_resetage!(s::StandState, rec::KeywordRecord)
    v = rec.values; p = rec.present
    idt = p[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
    s.control.acts.seq += 1
    push!(s.control.acts.resage, ScheduledActivity(idt, Int32(443), (p[2] ? Float32(v[2]) : 0f0, Float32(s.control.acts.seq),
                                                                      0f0, 0f0, 0f0, 0f0), 1f0))
    return
end

"""
    resage!(s, cyc)

RESAGE (resage.f, fvs.f:406 — after cycle `cyc`'s DISPLY): of the RESETAGE activities of that cycle (OPFIND, OPSORT order)
only the LAST is fetched (OPGET(NTODO,…)) — a PARMS one is evaluated then (OPEVAL; undefined ⇒ FVS21, no reset) — and
IAGE = IFIX(PRMS(1)) − IDT + IY(1): from the next row on the reported age is PRMS(1) + (year − IDT) (`_summary_age`).
"""
function resage!(s::StandState, cyc::Integer)
    c = s.control
    (isempty(c.acts.resage) && !any(a -> a.kw == "RESETAGE", c.ev_x.parms_acts)) && return
    c0 = c.cycle; c.cycle = Int32(cyc)
    try
        yrof(d) = act_year(s, d)
        best = nothing; bkey = (typemin(Int), typemin(Int))
        for a in c.acts.resage
            act_due(s, a.year) || continue
            k = (yrof(a.year), Int(a.params[2])); k > bkey && (bkey = k; best = a)
        end
        for a in c.ev_x.parms_acts
            (a.kw == "RESETAGE" && act_due(s, a.idt)) || continue
            k = (yrof(a.idt), a.seq); k > bkey && (bkey = k; best = a)
        end
        best === nothing && return
        if best isa ScheduledActivity
            age = best.params[1]
            bkey = (act_card_date(s, 443, bkey[1], best.params[1:1]), 0)       # IDT
        else
            filter!(a -> a !== best, c.ev_x.parms_acts)
            ctx = EventCtx(Int(cyc) + 1, Int(current_cycle_year(s)), s)
            v, irc = isempty(best.args) ? (0f0, 0) : eval_event_rc(best.args[1], ctx)
            (irc != 0 || isnan(v)) && (errgro!(s, 21); op_parms!(s, best.args, nothing); return)
            op_parms!(s, best.args, Float32[v])
            age = v
            bkey = (act_card_date(s, 443, bkey[1], (v,)), 0)
        end
        c.ev_x.age0 = (Int32(cyc + 1), c.age_reset_year, c.age_reset_age)
        c.age_reset_year = Int32(bkey[1])
        c.age_reset_age = unsafe_trunc(Int32, age)
    finally
        c.cycle = c0
    end
    return
end

"""
    kw_serlcorr!(s, rec)

SERLCORR (initre.f:9300, option 91): set the ARMA(1,1) serial-correlation parameters of the
stochastic diameter growth — field 1 = BJPHI (AR, default 0.74), field 2 = BJTHET (MA,
default 0.42). They define the DGSCOR autocorrelation series `BJRHO` (`autcor`), so a
non-default value changes the per-cycle DG variance/covariance multipliers.
"""
function kw_serlcorr!(s::StandState, rec::KeywordRecord)
    rec.present[1] && (s.control.dg_bjphi = Float32(rec.values[1]))
    rec.present[2] && (s.control.dg_bjthet = Float32(rec.values[2]))
    return
end

# READCOR{D,H,R} read a continuation block of MAXSP per-species correction terms (Fortran 8F10.0,
# initre.f:5650). A blank field reads as 0.0 (Fortran F10.0), and the apply guards `> 0`, so an
# unspecified species gets no correction. Returns the freshly-read array (replacing the default 1s).
function read_species_corr!(kr::KeywordReader, nsp::Integer)
    vals = zeros(Float32, MAXSP)
    @inbounds for ln in 1:cld(nsp, 8)
        line = rpad(read_raw_line!(kr), 80)
        for f in 1:8
            i = (ln - 1) * 8 + f
            i > nsp && break
            field = strip(line[(f-1)*10+1 : f*10])
            isempty(field) || (vals[i] = something(tryparse(Float32, field), 0f0))
        end
    end
    return vals
end

# Fortran `READ(IREAD,'(nF10.0)')` of a supplemental record: n 10-column fields, a blank field reads 0.0.
function read_f10_record!(kr::KeywordReader, n::Integer)
    line = rpad(read_raw_line!(kr), 10 * n)
    vals = zeros(Float32, n)
    @inbounds for f in 1:n
        fld = filter(!isspace, line[(f-1)*10+1 : f*10])         # BLANK='NULL': embedded blanks are ignored
        isempty(fld) || (vals[f] = something(tryparse(Float32, fld), 0f0))
    end
    return vals
end

# `READ(IREAD,'(nF10.0)',ERR=…)` of a supplemental record: `nothing` where a field is unreadable, i.e. the ERR branch. The record
# is consumed either way (a keyword line standing where the record belongs is eaten).
function read_f10_err!(kr::KeywordReader, n::Integer; blank::Float32 = 0f0)
    line = rpad(read_raw_line!(kr), 10 * n)
    vals = fill(blank, n)
    @inbounds for f in 1:n
        fld = first(line[nextind(line, 0, (f-1)*10+1):end], 10)
        all(isspace, fld) && continue
        v = _g10_read(fld)
        v === nothing && return nothing
        vals[f] = v
    end
    return vals
end

# OPTION 9 — CWEQN (initre.f:710-790): a supplemental 8F10.0 record = CWDS0-3 (DBH < transition) and CWDL0-3
# (DBH ≥ transition); field 1 = species (SPDECD: 0/ALL = all, −g = SPGROUP g), field 2 = transition DBH TC. Sets
# LSPCWE so cwidth.f:67-74 replaces CWCALC by the user equation for that species' CRWDTH (see `cweqn_crwdth`).
function kw_cweqn!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    wk6 = read_f10_record!(kr, 8)                         # READ(IREAD,1905) (WK6(I),I=1,8); IRECNT+1
    isp = _spdecd_field(s, rec, 1); isp === nothing && return       # initre.f:722
    k = _a8(rec.name); met = _metric_variant(s.variant)
    rpt_on(s) && (isp == 0 ? ke(s, 1908, k) : ke(s, 1918, k, _kl(s, rec, 1, isp), isp))
    tc = rec.present[2] ? Float32(rec.values[2]) : 0f0    # TC=ARRAY(2)
    c = s.control
    set!(sp) = (c.cweqn_on[sp] = true; c.cweqn_coef[1, sp] = tc; c.cweqn_coef[2:9, sp] .= wk6)
    if isp == 0
        for sp in 1:MAXSP; set!(sp); end                  # initre.f:750 DO 1907 I=1,MAXSP
    elseif isp > 0
        set!(isp)
    else
        g = -isp
        g <= length(c.sp_groups) && foreach(set!, c.sp_groups[g])
    end
    ke(s, 1925, met ? tc * 2.54f0 : tc, wk6)
    return
end

# OPTIONS 97/98 — CFVOLEQU / BFVOLEQU, live only in the metric builds (metric/vbase/initre.f:3304-3466, canada/bc/initre.f:
# 3278-3433): two 7F10.0 records = the coefficients below / from the transition size; field 1 = species (SPDECD), field 2 = the
# size code (> 0: D2H, else D), field 3 = the transition size. ON's CFVOL/BFVOL read them (ontario/volume.jl); BC's Kozak
# CFVOL does not.
function kw_volequ!(s::StandState, rec::KeywordRecord, kr::KeywordReader, board::Bool)
    small = read_f10_record!(kr, 7); large = read_f10_record!(kr, 7)
    isp = _spdecd_field(s, rec, 1)
    isp === nothing && return
    c = s.control; n = nspecies(s.variant)
    q = board ? c.bfvolequ : c.cfvolequ
    if isempty(q)                                         # canada/on/cubrds.f: all 0
        q = zeros(Float32, 16, n)
        board ? (c.bfvolequ = q) : (c.cfvolequ = q)
    end
    v(k) = rec.present[k] ? Float32(rec.values[k]) : 0f0
    col = vcat(Float32(trunc(v(2))), v(3), small, large)
    for sp in (isp == 0 ? (1:n) : isp > 0 ? (isp:isp) : c.sp_groups[-isp]); q[:, sp] = col; end
    if rpt_on(s)
        k = _a8(rec.name)
        isp == 0 ? ke(s, board ? 9958 : 9908, k) : ke(s, (board || isp < 0) ? 9968 : 9918, k, _kl(s, rec, 1, isp), isp)
        ke(s, board ? 9972 : 9925, trunc(Int, col[1]), col[2:end])
    end
    return
end

# OPTION 119 — DEFECT (initre.f:3983-4240): a supplemental 8F10.0 record = the defect proportions at DBH 5,10,…,40"
# (CFDEFT/BFDEFT rows 2-9; row 1 = 0" stays 0), read by vols.f:308/406 ALGSLP. Field 1 = type (blank/0 both, 1 cubic
# [west] / pulpwood [east], 2 board / sawtimber, other ⇒ FVS25); field 2 = species (SPDECD); field 3 > 0 ⇒ IGNDEF=1:
# every input DEFECT is zeroed at the end of keyword processing (initre.f:478-481). Takes effect immediately (no date).
function kw_defect!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    wk6 = read_f10_record!(kr, 8)                         # READ(IREAD,1905,END=80) (WK6(I),I=1,8); IRECNT+1
    c = s.control; v = rec.values; pr = rec.present
    idtype = 0
    if pr[1] && v[1] == 1f0
        idtype = 1; c.do_cuft_vol = true                  # LCVOLS
    elseif pr[1] && v[1] == 2f0
        idtype = 2; c.do_bdft_vol = true                  # LBVOLS
    elseif pr[1] && (v[1] > 2f0 || v[1] < 0f0)
        kerr!(s, 25); return                            # KEYDMP + ERRGRO(.TRUE.,25); GO TO 10
    else
        c.do_cuft_vol = true; c.do_bdft_vol = true
    end
    pr[3] && v[3] > 0f0 && (c.defect_ignore_input = true)   # IGNDEF=1 (set before SPDECD, so even a bad species keeps it)
    isp = _spdecd_field(s, rec, 2); isp === nothing && return       # initre.f:4016
    nerr = 0
    function setone(sp)
        if idtype == 0 || idtype == 1
            if c.fia_nvb                                  # LFIANVB: cubic part refused, FVS50 once
                nerr < 1 && errgro!(s, 50); nerr += 1
            else
                @inbounds for k in 1:8; c.sp_cf_defect[k + 1, sp] = wk6[k]; end
            end
        end
        if idtype == 0 || idtype == 2
            @inbounds for k in 1:8; c.sp_bf_defect[k + 1, sp] = wk6[k]; end
        end
    end
    if isp == 0
        for sp in 1:MAXSP; setone(sp); end                # DO 11910 IS=1,MAXSP
    elseif isp > 0
        setone(isp)
    else
        g = -isp
        g <= length(c.sp_groups) && foreach(setone, c.sp_groups[g])
    end
    rpt_on(s) && _echo_defect(s, rec, idtype, isp, wk6)
    return
end

"JSP, the species codes of the tree records and of the tables. No stand resets it, so that the codes of a SPCODES card serve the later stands too."
set_jsp!(s::StandState, alpha) = (c = s.coef; s.coef = SpeciesCoefficients((f === :code_alpha ? copy(alpha) : getfield(c, f) for f in fieldnames(SpeciesCoefficients))...); nothing)

# OPTION 50 — SPCODES (initre.f:2194-2240): replace species alpha codes JSP. Field 1 (SPDECD): a group (<0) ⇒ FVS04, no
# record read; 0/ALL ⇒ `READ (IREAD,'(20A4)') JSP` — all MAXSP codes, 20 per record (format reversion reads
# ⌈MAXSP/20⌉ records); a species ⇒ one record, its first 4 columns = JSP(IS). After the tree records (MORDAT) ⇒ FVS07
# (codes still changed). JSP is what INTREE matches alpha tree species against (intree.f:245) and what the DBS
# tables print as SpeciesFVS; keyword species fields decode against NSP (SPDECD), not JSP, so they are unaffected.
function kw_spcodes!(s::StandState, rec::KeywordRecord, kr::KeywordReader, mordat::Bool)
    isp = something(_spdecd_field(s, rec, 1), -999)       # initre.f:2200: −999 is < 0 too ⇒ a second FVS04
    isp < 0 && (kerr!(s, 4); return)                    # KEYDMP + ERRGRO(.TRUE.,4); GO TO 10
    nsp = nspecies(s.variant)
    a4(line, k) = (l = rpad(line, 4k); l[4k-3:4k])        # A4 field k (a short record is blank-padded)
    alpha = copy(s.coef.code_alpha); k8 = _a8(rec.name); k3 = rpt_on(s) ? first(_a10(rec.fields[1]), 3) : ""
    jsp(x) = rpad.(x, 4)
    isp == 0 ? ke(s, 5210, k8, jsp(alpha[1:nsp])) : ke(s, 5275, k8, k3, isp, jsp(alpha[isp]))
    if isp == 0
        for r in 1:cld(nsp, 20)
            line = read_raw_line!(kr)
            for k in 1:20
                j = (r - 1) * 20 + k; j > nsp && break
                alpha[j] = a4(line, k)
            end
        end
    else
        alpha[isp] = a4(read_raw_line!(kr), 1)
    end
    isp == 0 ? ke(s, 5260, jsp(alpha[1:nsp])) : ke(s, 5280, k3, isp, jsp(alpha[isp]))
    isp == 0 && (kr.record_count -= cld(nsp, 20) - 1)                    # one READ of several records: IRECNT+1 (:2212)
    # The tree reader and every DBS/report writer label species by s.coef.code_alpha ⇒ give this stand its own copy carrying the new
    # JSP. s.species.alpha is NSP(:,1), which SPCODES leaves: SPDECD, ALGSPP and the tables of the main report keep FVS's codes.
    set_jsp!(s, alpha)
    mordat && errgro!(s, 7)
    return
end

# OPTION 142 — PTGROUP (initre.f:14200-14300): a named group of inventory point numbers (IPTGRP/PTGNAME/NPTGRP), the
# target SETPTHIN/THINPT and the event-monitor point functions can name (PTGDECD / ALGPTG). Field 1 = name (upcased;
# blank ⇒ "PTGROUPnn"); the following record(s) hold the point numbers, blank-separated; a '&' anywhere continues on
# the next record (dropping a token in progress). A token that is 0 or not a number is dropped, duplicates are
# dropped, at most 50 are kept (a 51st overwrites the 50th). A 31st group ⇒ FVS37 and its records are skipped.
function kw_ptgroup!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    c = s.control
    if c.n_ptgroups >= 30
        ke(s, 14210, kr.record_count, _a8(rec.name), _a10(rec.fields[1]))
        errgro!(s, 37)
        while true                                         # 14220: skip records while they end in '&'
            line = rstrip(read_raw_line!(kr))
            ke(s, "(' SKIPPED RECORD=',A)", isempty(line) ? "" : line)
            (!isempty(line) && last(line) == '&') || break
        end
        return
    end
    g = Int(c.n_ptgroups) + 1; c.n_ptgroups = Int32(g)
    nm = isempty(rec.fields) ? "" : uppercase(lstrip(rec.fields[1]))
    if !isempty(strip(nm))
        c.ptg_names[g] = rpad(first(nm, 10), 10); c.ptgroup_assign[g, 52] = Int32(length(rstrip(c.ptg_names[g])))
    else
        c.ptg_names[g] = "PTGROUP" * lpad(g, 2, '0') * " "; c.ptgroup_assign[g, 52] = Int32(9)
    end
    grp = view(c.ptgroup_assign, g, :)
    inum = 0
    @label nextrec
    line = read_raw_line!(kr)                              # 14230: IRECNT+1; READ(IREAD,'(A)') RECORD
    ilen = length(rstrip(line))
    j = 0
    for i in 1:ilen
        ch = line[i]
        ch == ' ' && j == 0 && continue
        ch == '&' && @goto nextrec
        j == 0 && (j = i)
        if ch == ' ' || i == ilen
            inum = min(inum + 1, 50)
            tok = first(i == ilen ? line[j:i] : line[j:i-1], 10)   # KARD(1) is CHARACTER*10
            j = 0
            a = something(tryparse(Float32, strip(tok)), 0f0)      # READ(KARD(1),'(F10.0)',ERR=14240): bad ⇒ stays 0
            a == 0f0 && (inum -= 1; continue)                      # zero is illegal
            if inum > 1 && any(jj -> Float32(grp[jj]) == a, 2:inum)
                inum -= 1; continue                                # duplicate
            end
            grp[inum + 1] = unsafe_trunc(Int32, a)                 # IPTGRP(NPTGRP,INUM+1)=INT(ARRAY(1))
        end
    end
    grp[1] = Int32(inum)
    ke(s, 14250, _a8(rec.name), -g, rpad(c.ptg_names[g], 10), inum, Int.(grp[2:inum+1]))
    return
end

"""
    ptgdecd(s, kard) -> Int

PTGDECD (ptgdecd.f): the point-group index g of the PTGROUP whose name equals the (left-justified, upcased) 10-column
field `kard` — SETPTHIN then targets point −g — or 0 when no group has that name.
"""
function ptgdecd(s::StandState, kard::AbstractString)
    t = rpad(first(uppercase(lstrip(kard)), 10), 10)
    for g in 1:Int(s.control.n_ptgroups)
        s.control.ptg_names[g] == t && return g
    end
    return 0
end

# ---- Label sets (SPLABEL option 31 / AGPLABEL option 32; base/lbsplr.f, lbaglr.f, lbstrd.f, lbget1.f, lbunin.f) ----
# A label set is read from the supplemental record(s) as comma-separated members (LBGET1 KIND=0): leading blanks,
# commas and periods are skipped, every '.' is dropped, a run of blanks inside a member becomes one blank, a '&'
# continues on the next record; the members are UNIONed (LBUNIN: duplicates dropped, the ", "-joined set ≤ 250
# characters). Case is kept (the records are read raw). Returns (members, kode): kode 1 = truncated, 2 = EOF.
mutable struct _LbState
    rec::String
    irps::Int
end

function _lb_get1!(kr::KeywordReader, st::_LbState)
    mem = IOBuffer(); lenmem = 0; lbkadd = false
    while true
        if st.irps == 0
            eof(kr.io) && return (String(take!(mem)), 2)
            st.rec = read_raw_line!(kr)
        end
        st.irps += 1
        st.irps > length(st.rec) && return (String(take!(mem)), 0)       # lbget1.f:300 (end of record)
        c = st.rec[st.irps]
        c == '&' && (st.irps = 0; continue)
        lenmem == 0 && c in (' ', ',', '.') && continue
        c == ',' && return (String(take!(mem)), 0)
        c == ' ' && (lbkadd = true; continue)
        c == '.' && continue                                              # KIND=0: periods are skipped
        need = lbkadd ? 2 : 1
        if lenmem + need > 250                                            # lbget1.f:310 — overflow: skip '&' records
            while (t = rstrip(st.rec); !isempty(t) && t[end] == '&') && !eof(kr.io)
                st.rec = read_raw_line!(kr)
            end
            return (String(take!(mem)), 1)
        end
        lbkadd && (write(mem, ' '); lbkadd = false)
        write(mem, c); lenmem += need
    end
end

function _lb_read_set!(kr::KeywordReader)
    set = String[]; lenset = 0
    stm = _LbState("", 0)
    while true
        m, kode = _lb_get1!(kr, stm)
        kode > 0 && return (set, kode)
        isempty(m) && return (set, 0)
        if !(m in set)
            if lenset == 0
                push!(set, m); lenset = length(m)
            elseif lenset + length(m) + 2 <= 250
                push!(set, m); lenset += length(m) + 2
            else                                                          # lbstrd.f: KINT>0 ⇒ skip '&' records
                while (t = rstrip(stm.rec); !isempty(t) && t[end] == '&') && !eof(kr.io)
                    stm.rec = read_raw_line!(kr)
                end
                return (set, 1)
            end
        end
    end
end

# SPLABEL (lbsplr.f): the stand policy label set replaces SLSET and turns label processing on (LBSETS).
function kw_splabel!(s::StandState, kr::KeywordReader)
    set, kode = _lb_read_set!(kr)
    rpt_on(s) && _echo_splabel(s, set, kode)
    kode > 1 && return
    s.control.stand_labels = set
    s.control.lbsets = true
    kode == 1 && rcdset!(s, 1)
    return
end

# LBUNIN (lbunin.f): add the members of `b` not already in `a`, while the ", "-joined set stays ≤ 250 characters.
function _lb_union(a::Vector{String}, b::Vector{String})
    u = copy(a); len = isempty(u) ? 0 : sum(length, u) + 2 * (length(u) - 1)
    for m in b
        m in u && continue
        if isempty(u)
            push!(u, m); len = length(m)
        elseif len + length(m) + 2 <= 250
            push!(u, m); len += length(m) + 2
        end
    end
    return u
end

# End of INITRE: LBDSET (lbdset.f, initre.f:535) then the single-stand EVMON label test (evmon.f:262-289; IPPCL=1).
#  * no SPLABEL (LENSLS -1) but labels in use: the stand set becomes the union of every activity group's AGPLABEL set
#    (ALSOTRY alternatives included, IEVA order); an empty union turns label processing back off (lbdset.f:56-60);
#  * every group without a label — or with an empty one (LENAGL ≤ 0) — takes the stand set (lbdset.f:76-82);
#  * an event is then scheduled only if its FIRST group's set intersects the stand set (LBINTR; an empty set ⇒ null).
# The labels are static once the keywords are read, so a blocked event never schedules anything: drop it here.
function apply_label_sets!(s::StandState)
    c = s.control
    c.lbsets || return
    sl = c.stand_labels
    if sl === nothing && !isempty(c.ag_groups)
        u = String[]
        for g in c.ag_groups
            g === nothing || (u = _lb_union(u, g))
        end
        if isempty(u)
            c.lbsets = false
            return
        end
        sl = u      # not stored: FVS_Cases.Groups was already updated with the SPLABEL set (DBSCASE(2) initre.f:342 < LBDSET :535)
    end
    sl === nothing && return
    rpt_on(s) && (_mrep(s).e[:events] = copy(c.conditionals); _mrep(s).e[:slset] = sl)
    if c.ev_x.ppe !== nothing                       # PPE: EVMON tests the labels each time, and a stand's set can change
        c.stand_labels = sl
        for cd in c.conditionals, l in cd.legs; (l.label === nothing || isempty(l.label)) && (l.label = copy(sl)); end
        return
    end
    filter!(c.conditionals) do cd
        ag = (cd.aglabel === nothing || isempty(cd.aglabel)) ? sl : cd.aglabel
        any(in(sl), ag)
    end
    return
end

# LOCATE (initre.f option 113, :11300): stand latitude/longitude/state/county (TLAT/TLONG/ISTATE/ICNTY), each only when
# its field is given. Feeds the Hopkins index of the eastern crown-width models (cwcalc.f:91-92), WS DG/HTG latitude
# class (ws/dgf.f:804, ws/htgf.f), FORTYP's California test (fortyp.f:1121-1131) and the FORKOD defaults (only fill 0).
function kw_locate!(s::StandState, rec::KeywordRecord)
    p = s.plot; v = rec.values; pr = rec.present
    pr[1] && (p.latitude  = Float32(v[1]))
    pr[2] && (p.longitude = Float32(v[2]))
    pr[3] && (p.state  = Int32(trunc(v[3])))
    pr[4] && (p.county = Int32(trunc(v[4])))
    return
end

# DATASCRN (initre.f option 127, :12700) / TREEDATA (option 4, :1400): the input-tree DBH screen SDLO (≥) / SDHI (<)
# and its species ISDSP, read by INTREE for every tree read afterwards (treeinput.jl). DATASCRN always sets ISDSP
# from its field 3 (blank ⇒ 0, all species); TREEDATA only when its field 5 is given. The metric variants' fields
# arrive already in inches (the metric keyword map; bc initre.f:619-620 ×CMtoIN).
function _kw_screen!(s::StandState, rec::KeywordRecord, flo::Int, fhi::Int, fsp::Int; species_only_if_set::Bool = false)
    c = s.control
    rec.present[flo] && (c.scrn_lo = Float32(rec.values[flo]))
    rec.present[fhi] && (c.scrn_hi = Float32(rec.values[fhi]))
    spf = length(rec.fields) >= fsp ? rec.fields[fsp] : ""
    (species_only_if_set && isempty(strip(spf))) && return true
    isp = _spdecd_field(s, rec, fsp); isp === nothing && return false   # initre.f:638, :4679 (SDLO/SDHI stay set)
    c.scrn_sp = isp
    return true
end

# OPTIONS 54/55 — READCORD/REUSCORD (initre.f:5600/5700): large-tree DIAMETER-growth correction
# COR2 (added as ln(COR2) to DGCON before calibration, dgf.f:1168). READ reloads the terms; REUSE
# re-enables the previously-read terms without reading (multi-stand carry-over).
function kw_readcord!(s::StandState, kr::KeywordReader)
    ke(s, 5610, "READCORD"); s.control.dg_cor2 = read_species_corr!(kr, nspecies(s.variant)); s.control.dg_cor2_on = true
    _echo_corr(s, 5660, s.control.dg_cor2); return
end
kw_reuscord!(s::StandState) = (s.control.dg_cor2_on = true; return)

# OPTIONS 67/68 — READCORH/REUSCORH (initre.f:6900/7000): large-tree HEIGHT-growth correction
# HCOR2 (added as ln(HCOR2) to HTCON before calibration, htgf.f:332).
function kw_readcorh!(s::StandState, kr::KeywordReader)
    ke(s, 6910, "READCORH"); s.control.htg_cor2 = read_species_corr!(kr, nspecies(s.variant)); s.control.htg_cor2_on = true
    _echo_corr(s, 6920, s.control.htg_cor2); return
end
kw_reuscorh!(s::StandState) = (s.control.htg_cor2_on = true; return)

# OPTIONS 73/74 — READCORR/REUSCORR (initre.f:7500/7600): small-tree HEIGHT-growth correction
# RCOR2 (the small-tree height constant RHCON = RCOR2, a multiplier on the REGENT con, regent.f:585).
function kw_readcorr!(s::StandState, kr::KeywordReader)
    ke(s, 7510, "READCORR"); s.control.regh_cor2 = read_species_corr!(kr, nspecies(s.variant)); s.control.regh_cor2_on = true
    _echo_corr(s, 7520, s.control.regh_cor2); return
end
kw_reuscorr!(s::StandState) = (s.control.regh_cor2_on = true; return)

"""
    kw_dgstdev!(s, rec)

DGSTDEV (initre.f:5900, option 57): set DGSD, the number of standard deviations the
stochastic serial-correlation diameter-growth variation is bounded to (default 2.0,
grinit.f:171). `DGSD < 1` turns the random variation OFF (deterministic DG). Consumed by
`dgscor!` + the OLDRN bound in `diameter_growth!`/`small_tree_growth!`.
"""
function kw_dgstdev!(s::StandState, rec::KeywordRecord)
    # FVS has ONE DGSD (COMMON). jl mirrors it in two fields — `dg_stddev_bound` (dgscor!/OLDRN) and `dg_sd`
    # (the crown/REGENT DUBSCR + ZRAND paths) — so the keyword must set BOTH, or `DGSTDEV 0.` leaves the crown
    # dubs drawing (MEASURED on the EM RD stand: the dead-record dub still spent 7 BACHLO draws that live,
    # with DGSD=0, never makes).
    if rec.present[1]
        v = Float32(rec.values[1])
        s.control.dg_stddev_bound = v
        s.control.dg_sd = v
    end
    return
end

"""
    kw_rannseed!(s, rec)

RANNSEED (initre.f:6300, option 61): reseed the main random-number stream (RANSED). A
present non-zero field 1 installs that seed (forced odd); a present field-1 of 0 means
GETSED — a clock-based seed (`getsed`, so two runs differ, as in FVS); a blank
field restarts the stream from its saved seed `ss`. Set at keyword time, before any draw.
"""
# base/getsed.f: a clock seed from the local time's minutes I1, seconds I2 and their last digit I3, with the SAVEd I4
# (DATA 100) advancing by I3 every call (reset to 100+I3 past 300); IFIX of the single-precision expression, forced odd.
const _GETSED_I4 = Ref{Int32}(Int32(100))
function getsed()::Float32
    tim = Libc.strftime("%H:%M:%S", time())                          # GRDTIM TIM (HH:MM:SS)
    i1 = parse(Int32, tim[4:5]); i2 = parse(Int32, tim[7:8]); i3 = parse(Int32, tim[8:8])
    i4 = _GETSED_I4[] + i3
    i4 > Int32(300) && (i4 = Int32(100) + i3)
    _GETSED_I4[] = i4
    i3 = mod(i3, Int32(2)) + Int32(1)
    sed = Float32(unsafe_trunc(Int32, (Float32(i2) * 10000f0 + Float32(i1) * 100f0 + Float32(i2)) / (Float32(i1) + 1f0) *
                                      Float32(i2 + i4) / Float32(10^i3)))
    (sed % 2f0 == 0f0) && (sed += 1f0)
    return sed
end

function kw_rannseed!(s::StandState, rec::KeywordRecord)
    if rec.present[1]
        ranseed!(s.rng, true, rec.values[1] == 0f0 ? getsed() : Float32(rec.values[1]))   # initre.f: 0 ⇒ GETSED
    else
        ranseed!(s.rng, false, 0f0)                     # restart from the saved seed
    end
    return
end

"""
    kw_svs!(s, rec)

SVS (base/svkey.f, SVKEY): SVS-ready per-tree object output. Field 1 IPLGEM (0 square, 1 subdivided square, 2 round,
3 subdivided circle; out of range → 1; blank keeps svinit.f's 1), field 2 IGRID ground-file grid (0..256; blank keeps
svinit.f's 100), field 3 IRPOLES and field 4 IDPLOTS (IFIX, clamped 0..1), field 5 ICOLIDX (≤ 20, blank keeps 2), field 6
IMETRIC (0..1), field 7 present ⇒ JSVOUT = −1 (SVS runs, no files — `svs_on` false here).
"""
function kw_svs!(s::StandState, rec::KeywordRecord)
    c = s.control
    if rec.present[1]                                              # svkey.f IF (LNOTBK(1)) IPLGEM=IFIX(ARRAY(1))
        iplgem = trunc(Int, rec.values[1])
        (iplgem < 0 || iplgem > 3) && (iplgem = 1)
        c.svs_iplgem = Int32(iplgem)
    end
    if rec.present[2]                                              # IF (LNOTBK(2)) IGRID = INT(ARRAY(2))
        igrid = trunc(Int, rec.values[2])
        igrid > 256 && (igrid = 256); igrid < 0 && (igrid = 0)
        c.svs_igrid = Int32(igrid)
    end
    if rec.present[5]                                              # IF (LNOTBK(5)) ICOLIDX = INT(ARRAY(5))
        icol = trunc(Int, rec.values[5])
        icol > 20 && (icol = 20)
        c.svs_icolidx = Int32(icol)
    end
    c.svs_irpoles = Int32(clamp(trunc(Int, rec.present[3] ? rec.values[3] : 0.0), 0, 1))   # IRPOLES=IFIX(ARRAY(3))
    c.svs_idplots = Int32(clamp(trunc(Int, rec.present[4] ? rec.values[4] : 0.0), 0, 1))   # IDPLOTS=IFIX(ARRAY(4))
    c.svs_imetric = Int32(clamp(trunc(Int, rec.present[6] ? rec.values[6] : 0.0), 0, 1))   # IMETRIC=IFIX(ARRAY(6))
    # field 7 present ⇒ JSVOUT=-1 (svkey.f:82): SVS processes but SVOUT takes GOTO 26 (svout.f:123) — no picture, no index
    # line, no NIMAGE — and nothing it does reaches the .sum or a later stand (svs_engine/kt/ms_jsv vs FVSkt_up: stand 2's
    # pictures identical), so jl keeps SVS off; else JSVOUT=90 (on)
    c.svs_on      = !rec.present[7]
    return
end

"""
    kw_sdimax!(s, rec)

SDIMAX (initre.f:3072, option 89): override the maximum stand density index and the self-
thinning bounds. Field 1 is a species (blank/0 = all, −N = SPGROUP, else a code); field 2
(if > 0) sets that species' `sp_sdi_def` (SDIDEF, the per-species SDImax — a flagged user
value that `site_index_setup!` then leaves untouched). Fields 5/6 set the lower/upper
self-thinning *percents* PMSDIL (≥10) / PMSDIU (≤95) — stored here as the fractions the
mortality model uses (`pct_sdimax_mort_lo`/`_hi`, ÷100).
"""
function kw_sdimax!(s::StandState, rec::KeywordRecord)
    p = s.plot; v = rec.values; pr = rec.present
    # vbase/initre.f:2968-2995 (VARACD CR/TT/UT only): field 7 = the stagnation indicator ISTAGF = INT(ARRAY(7)) for the
    # field-1 species (group / all / one, the same SPDECD decode as the max SDI below), whatever field 2 holds.
    stag = (s.variant isa CentralRockies || s.variant isa Teton || s.variant isa Utah) && length(pr) >= 7 && pr[7]
    isp0 = _spdecd_field(s, rec, 1); isp0 === nothing && return      # initre.f:2907 (before PMSDIL/PMSDIU: the whole card is dropped)
    if (pr[2] && v[2] > 0f0) || stag
        targets = Int[]
        _each_spdecd(sp -> push!(targets, sp), s, isp0, length(p.sp_sdi_def))
        for sp in targets
            (pr[2] && v[2] > 0f0 && 1 <= sp <= length(p.sp_sdi_def)) && (p.sp_sdi_def[sp] = Float32(v[2]))
            (stag && 1 <= sp <= length(s.calib.istagf)) && (s.calib.istagf[sp] = trunc(Int32, v[7]))
        end
    end
    pr[5] && (p.pct_sdimax_mort_lo = max(Float32(v[5]), 10f0) / 100f0)   # PMSDIL (≥10) → fraction
    pr[6] && (p.pct_sdimax_mort_hi = min(Float32(v[6]), 95f0) / 100f0)   # PMSDIU (≤95) → fraction
    return
end

# OPTION 14 — STDINFO (initre.f:808): stand info. Forest/habitat decoding
# (FORKOD/HABTYP) follows below; the geometry/site fields are set here.
# FORKOD pseudo-code remap (sn/forkod.f first SELECT CASE + the IFORDI-collapse pre-step), shared by the
# STDINFO keyword and the FIA DB reader so both input paths resolve KODFOR the way FVS's forkod does (it runs
# for every stand). FVS remaps proclaimed/reservation "pseudo" forest codes to a canonical 5-digit R8
# region/forest/district code BEFORE VOLEQDEF. Without it VOLEQDEF's `IREGN = KODFOR÷10000` guard sees region
# ≠ 8 (e.g. LOCATION 824 → 824÷10000 = 0) ⇒ no R8 Clark equation string ⇒ EVERY tree gets zero volume
# (found by the FIA divergence ledger: SN Savannah River stands, structure bit-exact but all volume 0).
# Fort Bragg (701) is special: IFOR=20 (LL/LP DG + bark) in forkod.f's SECOND SELECT CASE; the rest just
# rewrite the code and let the normal decode assign the forest. The pre-step collapses a long code whose
# ÷100 is one of these pseudo forests (e.g. 82400 → 824) so the CASE catches it (forkod.f:183-188).
const _SN_FORKOD_REMAP = Dict{Int,Int}(
    836=>81203, 824=>81203,                  # Savannah River → Sumter NF
    860=>80216, 835=>80216,                  # Land Between the Lakes → Daniel Boone
    7201=>81304, 7207=>80906, 7210=>81005, 7211=>81005, 7212=>81005, 7213=>81005,
    7215=>80901, 7216=>80901, 7218=>80901, 7601=>80906, 7602=>81005, 7603=>81005,
    7604=>81005, 7605=>81005, 7606=>81005, 7607=>81005, 7608=>81005, 7609=>81005,
    7610=>80901, 7611=>81005, 7612=>80906, 7613=>80901,   # OTSA / reservation pseudo-codes
    8205=>80505, 8207=>80103, 8210=>81201, 8212=>80601, 8213=>80602, 8219=>81111,
    8220=>80505, 8221=>80701)                # tribal reservation pseudo-codes
function sn_forkod_remap!(p)
    k = Int(p.user_forest_code)
    ifordi = div(k, 100)                                  # forkod.f:183-188 collapse
    ifordi in (905, 908, 836, 824, 860, 835, 701) && (k = ifordi)
    if k == 701                                           # Fort Bragg → Uwharrie 81110, special IFOR=20
        p.forest_idx = Int32(20); p.user_forest_code = Int32(81110); return
    end
    haskey(_SN_FORKOD_REMAP, k) && (k = _SN_FORKOD_REMAP[k])
    p.user_forest_code = Int32(k)
    return
end

# sn/forkod.f:428-533 FINAL EVALUATION (CASE DEFAULT) — after the pseudo-code remap above, a standard region-8 code
# whose 3-digit forest IFORDI = KODFOR/100 is one of JFOR(1:13) = 801..813 gets its DISTRICT normalized: an
# out-of-range / unlisted KODIST is replaced by the forest's default district (forkod.f:470-505), then
# KODFOR = JFOR(IFOR)*100 + KODIST. A forest NOT in JFOR falls to the FORFOUND=.FALSE. trap (forkod.f:521-533):
# ERRGRO(3) + KODFOR = JFOR(IFOR)*100 + KODIST with grinit.f's IFOR=1 / KODIST=6 ⇒ 80106 (Talladega NF Alabama).
# VOLEQDEF reads the normalized code (sitset.f:369-374 FORST/DIST ⇒ R8_CEQN GEOAREA) and setcubicdflts reads
# KODIST, so e.g. Mississippi Chickasawhay 80705 (district 5 is not a FVS district of 807) runs as 80707
# (GEOAREA '4': 841CLKE…) — MEASURED FVSsn_new FIA 733700322290487 (LOCATION 80705): live 841CLKE131, jl was
# 851CLKE131 ⇒ every tree's cubic/board volume off from cycle 0. Fort Bragg (forest_idx 20, KODFOR 81110) and the
# region-9 905/908 codes are resolved by forkod's other CASEs and are left as `sn_forkod_remap!` set them.
function _sn_forkod_kodist(ifordi::Int, d::Int)::Int
    ifordi == 801 ? ((d < 1 || d == 2 || d > 7) ? 3 : d) :
    ifordi == 802 ? ((d < 11 || d == 16 || d > 17) ? 11 : d) :
    ifordi == 803 ? ((d < 1 || d == 3 || d > 8) ? 8 : d) :
    ifordi == 804 ? ((d < 1 || d > 6) ? 1 : d) :
    ifordi == 805 ? ((d < 1 || d == 3 || d > 6) ? 4 : d) :
    ifordi == 806 ? ((d < 1 || d > 5) ? 3 : d) :
    ifordi == 807 ? ((d < 1 || d == 5 || (d > 7 && d < 17) || d > 17) ? 7 : d) :
    ifordi == 808 ? ((d < 1 || (d >= 7 && d <= 10) || d > 16) ? 16 : d) :
    ifordi == 809 ? ((d < 1 || d > 12) ? 7 : d) :
    ifordi == 810 ? ((d < 1 || d > 7) ? 5 : d) :
    ifordi == 811 ? ((d < 2 || d > 11) ? 5 : d) :
    ifordi == 812 ? ((d < 1 || d == 4 || d > 5) ? 1 : d) :
                    ((d < 1 || d == 2 || d == 5 || d == 6 || d > 8) ? 3 : d)   # 813 (forkod.f:503-505 ELSE)
end
function sn_forkod!(p)
    sn_forkod_remap!(p)
    p.forest_idx == 20 && return                          # Fort Bragg (forkod.f CASE 701) already final
    k = Int(p.user_forest_code)
    ifordi = div(k, 100)
    if k in (905, 908)                                    # forkod.f CASE (905,908) (after the :183-188 collapse of 905xx/908xx):
        p.forest_idx = Int32(k == 905 ? 14 : 15)          # IFOR=14/15, KODIST=1, ISEFOR=0, KODFOR=JFOR(IFOR)*100+1
        p.user_forest_code = Int32(k * 100 + 1)
        return
    end
    if 801 <= ifordi <= 813
        p.user_forest_code = Int32(ifordi * 100 + _sn_forkod_kodist(ifordi, k - ifordi * 100))
    else
        p.user_forest_code = Int32(80106)                 # FORFOUND=.FALSE. ⇒ JFOR(1)*100 + KODIST 6
    end
    return
end

# so/ca/nc habtyp.f — STDINFO habitat decode for the mixed Region-5/Region-6 variants. FORKOD first (initre.f
# STDINFO), then the region split on the post-FORKOD KODFOR:
#   SO: R5 = 505,506,509,511,701,514   R6 = 601,602,620,799
#   CA, OC: R5 = KODFOR<600            R6 = KODFOR≥600
#   NC: R5 = <600, 705, 800            R6 = 611, 712
# R6: HBDECD against PCOML (numeric 1..NPA = sequence number, alpha = PA match); on KODTYP==0 the fallback
# treats IFIX(ARRAY2) in NR5+1..NR5+NPA as a KODTYP (ITYPE = IHB−NR5, NR5=406) — e.g. SO 455 → PCOML(49).
# R5 decodes into R5HABT, which no jl R5 site path reads ⇒ 0. Returns ITYPE (0 ⇒ the variant's default PA).
function r56_stdinfo_itype!(s::StandState, field::AbstractString, array2::Real)::Int32
    p = s.plot; v = s.variant
    local ir6::Bool, pcoml
    if v isa SouthCentralOregon
        so_forkod!(p); kodfor = Int(p.user_forest_code)
        ir6 = kodfor in (601, 602, 620, 799); pcoml = SO_PCOML
    elseif v isa CentralCalifornia
        ca_forkod!(p); kodfor = Int(p.user_forest_code)
        ir6 = kodfor >= 600; pcoml = CA_PCOML
    elseif v isa OregonCoast                                                       # links ca/habtyp.f, pvref6.f and ecocls.f
        ir6 = OC_JFOR[oc_forkod(p.user_forest_code)] >= 600; pcoml = CA_PCOML
    else
        kodfor = NC_JFOR[nc_forkod!(p)]
        ir6 = kodfor == 611 || kodfor == 712; pcoml = NC_PCOML
    end
    ir6 || return Int32(0)
    isempty(p.pv_ref) || return max(s.control.ev_x.hab_kodtyp - Int32(406), Int32(0))   # PVREF6's code (or the default) through HABTYP: KODTYP = ITYPE + NR5
    return Int32(r6_pcoml_index(field, array2, pcoml))
end

"""
    dbs_force_case!(s)

DBSCASE(1) — IFORSURE=1 forces the case (dbscase.f:135 IFORSR=IFORSURE): it opens DSNOUT (the DBSINIT default
'FVSOut.db' when none is open, dbscase.f:176) and assigns CASEID, fixing the case's Stand_CN (dbscase.f:270). Called by
DSNOUT and STANDSQL (dbsin.f:127-173, dbsstandin.f:216) and by every ERRGRO (errgro.f:9000 → dbserror.f:13). Once CASEID
is set a later DSNOUT is refused (dbsin.f:116-122).
"""
function dbs_force_case!(s::StandState)
    c = s.control
    isempty(c.dbs_out_file) && (c.dbs_out_file = "FVSOut.db")
    _dbs_openable(c.dbs_out_file) || return s              # dbscase.f:151-199: no table can be made, CASEID stays blank
    c.case_cn === nothing && (c.case_cn = c.stand_cn)
    if c.case_snap === nothing                              # dbscase.f:256-258 REMOVEQUOTES: for the rest of the run, the reports included
        case_unquote!(s)
    end
    # dbscase.f:266-279: the row is INSERTed now, with NPLT/MGMID/ITITLE/SAMWT/SLSET as they stand
    c.case_snap === nothing && (c.case_snap = (stand_id = String(strip(s.plot.stand_id)), mgmt_id = String(strip(s.plot.mgmt_id)),
        title = String(strip(c.title)), sample_weight = s.plot.sample_weight,
        groups = _case_groups(c), updated = false))
    c.dbs_caseid_set = true
    return s
end

"DBSCASE's REMOVEQUOTES (dbscase.f:255-258): apostrophes in the ids and the title become blanks, for the reports that follow too."
function case_unquote!(s::StandState)
    nq(x) = occursin('\'', x) ? replace(x, '\'' => ' ') : x
    s.plot.stand_id = nq(s.plot.stand_id); s.plot.mgmt_id = nq(s.plot.mgmt_id); s.control.title = nq(s.control.title)
    return s
end

# SLSET as FVS_Cases.Groups takes it (dbscase.f:278 / :114)
_case_groups(c) = c.stand_labels === nothing ? "" : join(c.stand_labels, ", ")

"""
    case_fields(s) -> (stand_id, mgmt_id, title, sampling_wt, groups)

The FVS_Cases values FVS leaves in the row. Not forced during the keyword read ⇒ DBSCASE(1) inserts it after PROCESS with the
final values. Forced earlier (an ERRGRO, DSNOUT, STANDSQL — `case_snap`) ⇒ the INSERT-time values, of which the US INITRE's
DBSCASE(2) (vbase/initre.f:342, after the FVS38/FVS09 checks) rewrites StandID/SamplingWt/Groups only; BC and ON have no
such call (canada/bc/initre.f, metric/vbase/initre.f) ⇒ the row keeps all of them (MEASURED FVSbc_up: FVS03 at STDINFO
before STDIDENT ⇒ StandID '', SamplingWt -9.99999956E+24, MgmtID NONE; FVSie_up the same with the FVS38 fatal first).
"""
function case_fields(s::StandState)
    c = s.control; snap = c.case_snap
    cur = (String(strip(s.plot.stand_id)), String(strip(s.plot.mgmt_id)), String(strip(replace(c.title, '\'' => ' '))),
           s.plot.sample_weight, _case_groups(c))
    snap === nothing && return cur
    snap.updated && return (cur[1], snap.mgmt_id, snap.title, cur[4], cur[5])
    return (snap.stand_id, snap.mgmt_id, snap.title, snap.sample_weight, snap.groups)
end

# FORKOD keeps IFOR, and so KODFOR = JFOR(IFOR), from the call before when it does not know the code ({v}/forkod.f; cr/forkod.f takes
# forest 213 for an unknown code below 300 with the southwestern model types). SN writes its own ISEFOR and district.
function _forkod_keep!(s::StandState, prev::Integer)
    v = s.variant; p = s.plot; k = Int(p.user_forest_code)
    (v isa Union{Southern,BritishColumbia} || _forkod_known(s, v, k)) && return
    p.user_forest_code = v isa CentralRockies && p.model_type <= 2 && 0 < k < 300 ? 213 : prev
    return
end

# HABTYP's result for a card that names a reference code (field 7: PVREF1 / PVREF4 / PVREF6 take the pair, and a pair they do not know
# leaves the default habitat), or an alphabetic code in the variants whose handler reads field 2 as a number.
function _stdinfo_habitat!(s::StandState, rec::KeywordRecord)
    p = s.plot; v = s.variant; x = s.control.ev_x; ref = !isempty(p.pv_ref); a2 = rec.values[2]
    if v isa InlandEmpire
        (ref || a2 == 0f0) && (p.habitat_code = x.hab_icl5)                       # ICL5: esplt2.f's bracket, the same ITYPE
    elseif v isa Union{EasternMontana,CentralIdaho}
        ref && (p.habitat_code = x.hab_kodtyp)
    elseif v isa Kootenai
        ref && (p.habitat_code = Int32(kt_habitat_kodtyp(strip(rec.fields[2]), p.pv_ref, _ev_ifix(a2))[1]))
    elseif v isa Union{Teton,Utah}
        k = Int(x.hab_kodtyp); (ref || a2 == 0f0) && (p.habitat_code = k > 0 ? Int32(TT_R4HABT_CODE[k]) : Int32(0))
    elseif v isa Union{BlueMountains,Olympic} || (ref && v isa Union{EastCascades,PacificNorthwest,WestCascades})
        p.habitat_code = x.hab_kodtyp
    end
    return
end

function kw_stdinfo!(s::StandState, rec::KeywordRecord)
    p, v, val = s.plot, s.variant, rec.values
    # initre.f:887-890 (FVS 5d725206): `IF(LNOTBK(1)) THEN; KODFOR=IFIX(ARRAY(1)); CALL FORKOD; END IF` — a BLANK
    # forest field keeps the KODFOR already in force (DB StandInit / an earlier STDINFO; else 0, which PROCESS
    # resolves with initre.f:383 `IF(KODFOR.EQ.0) CALL FORKOD`). It used to zero KODFOR and FORKOD it on the spot.
    # metric/vbase/initre.f and canada/bc/initre.f have no LNOTBK(1) test: ON and BC run FORKOD on every STDINFO, with KODFOR = 0
    # for a blank field (FVS03 in ON).
    met = v isa Union{Ontario,BritishColumbia}; fk = rec.present[1] || met
    prev = p.user_forest_code; ran = s.control.forkod_ran
    fk && (p.user_forest_code = rec.present[1] ? unsafe_trunc(Int32, val[1]) : Int32(0))
    # That FORKOD raises FVS03 for a code the variant's forkod.f does not recognize — BEFORE HABTYP's own errors (live
    # FVSoc_up STDINFO 515: FVS_Error = [FVS03]); every variant, see io/forkod_errgro.jl.
    if fk
        forkod_errgro!(s, p.user_forest_code)
        ran && _forkod_keep!(s, prev)
        p.forkod_model_type = p.model_type
        s.control.ev_x.hab_forkod = true
    end
    # EM initre.f:868-871: ICL5 = KODTYP = IFIX(ARRAY(2)) — the INPUT habitat code, kept through HABTYP (em/habtyp.f
    # never sets ICL5; IF(ICL5.LE.0) ICL5=KODTYP). rcon.f DGCONS and the esplt2.f AUTOES bracket read it.
    (v isa EasternMontana && rec.present[2] && trunc(Int, val[2]) > 0) && (s.control.icl5 = Int32(trunc(Int, val[2])))
    # initre.f:2402-2412: CPVREF = field 7 (I10) or blank; a non-blank field 2 runs HABTYP (its ERRGRO branches).
    p.pv_ref = rec.present[7] ? string(trunc(Int, val[7])) : ""
    if rec.present[2]
        p.spctrn_itype = 0                                 # HABTYP writes ITYPE (tree records read before this card)
        # R5/R6 habtyp.f's text loop sees KARD(2) as typed (see `_r56_habtyp_errs`); the other ports take it stripped
        r56 = v isa Union{CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon}
        dbg_hab_mark!(s)
        habtyp_errors!(s, r56 ? rec.fields[2] : strip(rec.fields[2]), p.pv_ref, trunc(Int, val[2]))
        # canada/bc/habtyp.f:173 label 3: a BEC string without a known Region, Zone, SubZone or '/'Series ⇒ ERRGRO(3)
        # (the BEC stays the grinit default ICHmw2/01). STDINFO passes KARD(1)//KARD(2) (bc initre.f:886-890).
        (v isa BritishColumbia &&
         bc_habtyp((length(rec.fields) >= 1 ? rec.fields[1] : "") * rec.fields[2]) === nothing) && errgro!(s, 3)
        (v isa BritishColumbia && rpt_on(s)) && rpt_becname!(s, rec.fields[1] * rec.fields[2])
        s.control.habtyp_done = true
        ev_hab_input!(s, rec.fields[2], val[2], p.pv_ref)      # initre.f:895-898 ICL5 (Event Monitor HABTYPE)
    end
    # SN: STDINFO field 2 is the habitat/ecological-unit field, decoded by HABTYP
    # (numeric → index into SNECU; alpha → matched, uppercased) into the PCOM code.
    # IE (and other western Wykoff variants): field 2 is the numeric habitat code (KODTYP) that
    # ie_habtyp reduces to ITYPE — store it in habitat_code, NOT eco_unit (initre.f:808 KODTYP).
    if rec.present[2]
        if v isa BritishColumbia
            # BC: STDINFO field 2 (+1) is the BEC site-series STRING (KARD(1)//KARD(2), initre.f:889), parsed
            # by HABTYP into Zone/SubZone/Series. Keep the raw concat in eco_unit; bc_becset parses it (default
            # ICHmw2/01 when no Region). habitat_code (numeric) stays for the legacy ITYPE path.
            p.habitat_code = nint(val[2])
            f1 = length(rec.fields) >= 1 ? String(rec.fields[1]) : ""
            bc_habtyp(f1 * String(rec.fields[2])) === nothing || (p.eco_unit = f1 * String(rec.fields[2]))   # habtyp.f:170 BEC=TMP only when it decodes
        elseif v isa EastCascades
            # EC STDINFO field 2 is a habitat/plant-association code that may be ALPHA (e.g. "CWS222")
            # or a numeric sequence number. ec/habtyp.f→hbdecd.f decodes it into the KODTYP index that
            # ec_sitset! reads (habitat_code). `nint(val[2])` alone parsed an alpha code to 0 ⇒ the stand
            # grew on the poor CPS241 default site instead of its real ECOCLS site species/index.
            p.habitat_code = ec_hbdecd(rec.fields[2], rec.values[2])
        elseif v isa WestCascades || v isa PacificNorthwest
            # wc/habtyp.f, pn/habtyp.f: pure Region 6 — `CALL HBDECD(KODTYP,PCOML(1),NPA,ARRAY2,KARD2)`, so the
            # field is a PCOML index (numeric) or a plant-association code (alpha), exactly like EC. These two
            # used to fall through to the `else` below, which files the value as the SOUTHERN ecological unit
            # and leaves habitat_code at 0 — so every WC/PN stand on the keyword path ran on its DEFAULT plant
            # association (WC CFS551 / PN CHS133) whatever habitat the user gave. MEASURED on WC: STDINFO
            # habitat 40 is PCOML(40) = CFS252 in live ("PLANT ASSOCIATION CODE USED ... IS CFS252", SDIDEF
            # 900); jl read 0, fell back to CFS551, and took ITS SDI max of 815.
            pcoml = v isa WestCascades ? WC_PCOML : PN_PCOML
            p.habitat_code = hbdecd(rec.fields[2], rec.values[2], pcoml)
        elseif v isa SouthCentralOregon || v isa CentralCalifornia || v isa OregonCoast || v isa Klamath
            # so/ca/nc habtyp.f: initre.f STDINFO runs `KODFOR=IFIX(ARRAY(1)); CALL FORKOD` BEFORE HABTYP, and
            # HABTYP picks the decode by the (post-FORKOD) KODFOR's region. Only the R6 forests consume the
            # habitat (sitset ECOCLS, gated on IFOR), so habitat_code carries ITYPE = the PCOML index there.
            # These three used to fall through to the `else` below (filed as a southern ecological unit) ⇒ every
            # keyword-path R6 stand ran on the default PA (SO CPS111 / CA+NC CWC221) whatever the user gave.
            # (a blank forest field leaves KODFOR 0 — no FORKOD yet, IR5=IR6=0 — and the code resolves only at PROCESS's
            # second HABTYP pass, `_r56_habtyp_pass2!`)
            p.habitat_code = s.control.forkod_ran ? r56_stdinfo_itype!(s, rec.fields[2], rec.values[2]) : Int32(0)
        elseif v isa InlandEmpire || v isa Kootenai || v isa EasternMontana ||
               v isa Teton || v isa BlueMountains || v isa CentralIdaho ||
               v isa Olympic || v isa Utah
            p.habitat_code = nint(val[2])                      # OP: numeric plant-association index (op/habtyp.f)
        else
            p.eco_unit = rpad(resolve_eco_unit(rec.fields[2], rec.values[2]), 10)
        end
        _stdinfo_habitat!(s, rec)
    end
    rec.present[3] && (p.stand_age = unsafe_trunc(Int32, val[3]))        # IFIX
    rpt_on(s) && rpt_aspslo!(s, rec.present[4] ? val[4] : nothing, rec.present[5] ? val[5] : nothing)
    rec.present[4] && (p.aspect = val[4] * 0.0174533f0)   # degrees → radians (utils.f)
    rec.present[5] && (p.slope  = max(val[5] / 100f0, 0f0))   # percent → fraction, negative ⇒ 0 (trnslo.f:21-22)
    # IASPEC=IFIX(ASPECT), ISLOP=IFIX(SLOPE) (initre.f:436-437): the raw integer degrees/percent the establishment
    # model decodes as IASPEC*0.0174533 / ISLOP*0.01 (esplt2.f:54-55) — NOT the growth-model SLOPE/100 (1 ULP apart).
    rec.present[4] && (p.aspect_deg = trunc(Int32, val[4]))
    rec.present[5] && (p.slope_raw  = trunc(Int32, val[5]))
    # BC (metric): STDINFO elevation is converted ARRAY(6)·MtoFT/100 (canada/bc/initre.f:876) — e.g. a
    # 7.0 field → common ELEV 0.229659. Downstream BC code recovers metres via ELEV·100·FTtoM. Other
    # variants store the raw field (hundreds of feet). Without this the V2 DGCON elevation term is ~30× off.
    if rec.present[6] && val[6] > 0f0
        p.elevation = (v isa BritishColumbia || v isa Ontario) ?
                      val[6] * 3.28084f0 / 100f0 : val[6]   # ON metric STDINFO elev (m → hundreds of ft)
    end
    # initre.f:906-910: field 8 = ECOREG (ADJUSTL'd, first 4 characters), checked at once by NVB_REGION_CHECK (FVS43).
    if !met && length(rec.present) >= 8 && rec.present[8]
        p.ecoregion = rpad(lstrip(rec.fields[8]), 4)[1:4]
        nvb_region_check!(s)
    end
    if !met && rec.present[9]
        org = trunc(Int, val[9])                              # ISTDORG = IFIX(ARRAY(9))
        (org < 0 || org > 1) && (errgro!(s, 42); kw!(s, 2401, org))   # initre.f:913-920 ⇒ FVS42, default 0
        p.stand_origin = (org < 0 || org > 1) ? Int32(0) : Int32(org)
    end
    # initre.f:950-952 (SN): field 2 is the ecoregion when field 8 is blank (no region check here).
    if v isa Southern && rec.present[2] && !(length(rec.present) >= 8 && rec.present[8])
        p.ecoregion = first(p.eco_unit, 4)                 # sn/habtyp.f label 40: KARD2 = PCOM, the unit it resolved
    end
    # SN: the full FORKOD (pseudo-code remap + final evaluation: district normalization and the FORFOUND=.FALSE.
    # trap ⇒ 80106 Talladega for a blank/foreign code such as sn.key's KODFOR=0 or 118 — live-stamp-confirmed
    # 841CLKE, same as snt01). Other variants keep the bare pseudo-code remap (forest 701 ⇒ NC Uwharrie 81110).
    fk && _stdinfo_forkod!(s)    # no FORKOD for a blank forest field (initre.f:887, see above)
    rpt_on(s) && _echo_stdinfo(s, rec)
    return
end

# The FORKOD that STDINFO runs on a non-blank forest field (initre.f:889) and that PROCESS runs when KODFOR is still 0
# (initre.f:383 `IF(KODFOR .EQ. 0)CALL FORKOD`, e.g. sn.key's blank-forest STDINFO ⇒ FVS03 + KODFOR 80106).
function _stdinfo_forkod!(s::StandState)
    p = s.plot
    # SN's own FORKOD only — every other variant runs its own forkod.f (its xx_forkod! at site setup). The SN pseudo-code
    # remap used to run for all of them: AK STDINFO 701 (forkod CASE → British Columbia) became SN's Fort Bragg 81110
    # (MEASURED FVSak_up ak_htgmult STDINFO 701: every .sum row off).
    s.variant isa Southern && sn_forkod!(p)
    # canada/bc/forkod.f is `KODFOR = 0` (BC locates by BEC, not forest): STDINFO's field 1 never survives (MEASURED FVSbc_up
    # STDINFO 701.0: FVS_InvReference LocationCode 0).
    s.variant isa BritishColumbia && (p.user_forest_code = 0)
    # FORKOD phase 3: default lat/long/elev from the forest code, only for fields still 0 (sn/forkod.f:540-546; the
    # SN-only forest_location table). NE/CS/LS/AK run their own forkod.f per-IFOR defaults at this FORKOD too — a field
    # filled here (or at the DB read) is kept by any later FORKOD (MEASURED FVSne_up STDINFO-forest CrWidth, fia_database.jl).
    if s.variant isa Southern
        lat0, long0, elev0 = forest_location(s.coef, div(p.user_forest_code, 100))
        p.latitude  == 0f0 && (p.latitude  = lat0)
        p.longitude == 0f0 && (p.longitude = long0)
        p.elevation == 0f0 && (p.elevation = elev0)
    end
    v = s.variant
    v isa Northeast ? ne_forkod_defaults!(s) : v isa CentralStates ? cs_forkod_defaults!(s) :
        v isa LakeStates ? ls_forkod_defaults!(s) : v isa SoutheastAlaska ? ak_forkod!(p) : nothing
    # canada/on/forkod.f: only KODFOR 915/916 (US Superior — also the unrecognized/zero-forest default, grinit IFOR=9)
    # default TLAT=46.78, TLONG=92.11, ELEV=16 (hundreds of ft) when unset; the Ontario forests 902-913/924 keep 0.
    # Feeds the Hopkins index for hardwood open-grown crowns (MEASURED FVSon_up forest 902: CCF 253 live).
    if s.variant isa Ontario && ON_JFOR[something(findfirst(==(Int32(p.user_forest_code)), ON_JFOR), 9)] in (915, 916)
        p.latitude  == 0f0 && (p.latitude  = 46.78f0)
        p.longitude == 0f0 && (p.longitude = 92.11f0)
        p.elevation == 0f0 && (p.elevation = 16f0)
    end
    return
end

# ON (canada/on/initre.f, METRIC build): the keyword fields are read in metric units and converted IN PLACE on ARRAY
# before the option's (shared) imperial processing — e.g. THINBTA `ARRAY(2)=ARRAY(2)/HAtoACR` (residual TPH→TPA),
# THINBBA `ARRAY(2)=ARRAY(2)*M2pHAtoFT2pACR`, DBH limits `*CMtoIN`, heights `*MtoFT`. A blank field is 0 on ARRAY, so
# converting only the present fields is exact (the handler's own blank default then applies, as FVS's does). The
# per-option (field, op) table below transcribes every ARRAY-level conversion of initre.f's ON options that jl
# dispatches (STDINFO's elevation is converted in kw_stdinfo!). Quirks kept verbatim: THINHT converts its HEIGHT
# limits with CMtoIN, THINSDI/THINPT leave the SDI residual unconverted.
const _ON_CMtoIN = 0.3937f0; const _ON_HAtoACR = 2.471f0; const _ON_MtoFT = 3.28084f0; const _ON_CMtoFT = 0.0328084f0
const _ON_M2pHA = 4.3560773f0; const _ON_M3pHA = 14.291564f0; const _ON_KGtoLB = 2.2046226f0
_on_tha(x) = x > 0f0 ? (x * 1.102311f0) / _ON_HAtoACR : x     # TMtoTI/HAtoACR (tonnes/ha -> tons/ac)
_on_tha0(x) = x >= 0f0 ? (x * 1.102311f0) / _ON_HAtoACR : x
_on_cm(x) = x * _ON_CMtoIN; _on_ha(x) = x / _ON_HAtoACR; _on_m(x) = x * _ON_MtoFT; _on_m2(x) = x * _ON_M2pHA
const _ON_KW_METRIC = Dict{String,Vector{Pair{Int,Function}}}(
    "DESIGN"   => [1 => (x -> x < 0f0 ? x / _ON_HAtoACR : x * _ON_M2pHA), 2 => _on_ha, 3 => _on_cm],
    "TFIXAREA" => [1 => (x -> x * _ON_HAtoACR)],
    "THINBTA"  => [2 => _on_ha, 4 => _on_cm, 5 => _on_cm, 6 => _on_m, 7 => _on_m],
    "THINATA"  => [2 => _on_ha, 4 => _on_cm, 5 => _on_cm, 6 => _on_m, 7 => _on_m],
    "THINBBA"  => [2 => _on_m2, 4 => _on_cm, 5 => _on_cm, 6 => _on_m, 7 => _on_m],
    "THINABA"  => [2 => _on_m2, 4 => _on_cm, 5 => _on_cm, 6 => _on_m, 7 => _on_m],
    "THINDBH"  => [2 => _on_cm, 3 => _on_cm, 6 => _on_ha, 7 => _on_m2],
    "THINHT"   => [2 => _on_cm, 3 => _on_cm, 6 => _on_ha, 7 => _on_m2],
    "THINSDI"  => [5 => _on_cm, 6 => _on_cm],
    "THINPT"   => [5 => _on_cm, 6 => _on_cm],
    "THINCC"   => [5 => _on_cm, 6 => _on_cm],
    "THINRDEN" => [2 => _on_m2, 5 => _on_cm, 6 => _on_cm],
    "THINRDSL" => [2 => _on_m2, 5 => _on_cm, 6 => _on_cm],
    "THINQFA"  => [2 => _on_cm, 3 => _on_cm, 6 => _on_cm],
    "THINMIST" => [3 => _on_cm, 4 => _on_cm],
    "TOPKILL"  => [3 => _on_m, 4 => _on_m],
    "HTGSTOP"  => [3 => _on_m, 4 => _on_m],
    "FERTILIZ" => [2 => (x -> x * _ON_KGtoLB / _ON_HAtoACR), 3 => (x -> x * _ON_KGtoLB / _ON_HAtoACR),
                   4 => (x -> x * _ON_KGtoLB / _ON_HAtoACR)],
    "VOLUME"   => [3 => _on_cm, 4 => _on_cm, 5 => (x -> x * _ON_CMtoFT)],
    "BFVOLUME" => [3 => _on_cm, 4 => _on_cm, 5 => (x -> x * _ON_CMtoFT)],
    "MINHARV"  => [2 => (x -> x * _ON_M3pHA), 4 => _on_m2, 5 => (x -> x * _ON_M3pHA)],
    "MORTMULT" => [4 => _on_cm, 5 => _on_cm],
    "FIXMORT"  => [4 => _on_cm, 5 => _on_cm],
    "CRNMULT"  => [4 => _on_cm, 5 => _on_cm],
    "FIXDG"    => [4 => _on_cm, 5 => _on_cm],
    "FIXHTG"   => [4 => _on_cm, 5 => _on_cm],
    "FIXCW"    => [4 => _on_cm, 5 => _on_cm],
    "PRUNE"    => [3 => _on_m, 6 => _on_cm, 7 => _on_cm],
    "BAMAX"    => [1 => _on_m2],
    # metric/estb/esin.f:204-205 / :252-253 / :503 (the ESTAB block; BC and ON both link it): PLANT/NATURAL trees per
    # ha ÷ HAtoACR and height m × MtoFT, HTADJ height m × MtoFT.
    "PLANT"    => [3 => _on_ha, 6 => _on_m],
    "NATURAL"  => [3 => _on_ha, 6 => _on_m],
    "HTADJ"    => [3 => _on_m],
    "SDIMAX"   => [2 => _on_ha],
    "SITECODE" => [2 => _on_m],
    "SDICALC"  => [1 => _on_cm, 2 => _on_cm],
    "DATASCRN" => [1 => _on_cm, 2 => _on_cm],
    "TREEDATA" => [3 => _on_cm, 4 => _on_cm],             # metric initre.f TREEDATA SDLO/SDHI = ARRAY×CMtoIN (bc :619-620)
    "TREESZCP" => [2 => _on_cm, 5 => _on_m],
    "CWEQN"    => [2 => _on_cm],                          # TC = ARRAY(2)*CMtoIN
    "STRCLASS" => [3 => _on_cm, 4 => _on_cm, 6 => _on_ha],   # metric/base/ksstag.f:49-71
    "MORTMSB"  => [1 => _on_cm, 4 => _on_cm, 5 => _on_cm],
    # canada/fire (metric fmin.f) FFE keywords. TMtoTI/HAtoACR evaluated left to right in REAL*4 (fmin.f:1120, 1608-1641, 2530),
    # applied only to the loads a card actually carries (>0 / >=0 per the option's own test).
    "FUELINIT" => [i => _on_tha for i in 1:12],
    "FUELSOFT" => [i => _on_tha for i in 1:9],
    "FUELMOVE" => [4 => _on_tha0, 6 => _on_tha0, 7 => _on_tha0],
    "MORTCLAS" => [i => _on_cm for i in 1:7],                                   # fmin.f:1476 LOWDBH = ARRAY*CMtoIN
    "SNAGCLAS" => [i => _on_cm for i in 1:6],                                   # fmin.f:713  SNPRCL = ARRAY*CMtoIN
    "SNAGINIT" => [2 => (x -> x > 0f0 ? x * _ON_CMtoIN : x), 3 => (x -> x > 0f0 ? x * _ON_MtoFT : x),
                   4 => (x -> x > 0f0 ? x * _ON_MtoFT : x), 6 => (x -> x > 0f0 ? x / _ON_HAtoACR : x)],   # fmin.f:1165-1168
    "SNAGPBN"  => [4 => _on_cm, 5 => _on_m],                                    # fmin.f:1255-1256
    "POTFWIND" => [1 => (x -> x * 0.6214f0), 2 => (x -> x * 0.6214f0)],         # fmin.f:1673-1674 KMtoMI
    "POTFTEMP" => [1 => (x -> x * 1.8f0 + 32f0), 2 => (x -> x * 1.8f0 + 32f0)], # fmin.f:1686-1687 CtoF1/CtoF2
    "FIRECALC" => [4 => (x -> max(0f0, x) / 0.3048f0), 5 => (x -> max(0f0, x) / 0.3048f0), 6 => (x -> max(0f0, x) / 0.3048f0),
                   7 => (x -> max(0f0, x) * 2.2046226f0 / 35.314455f0), 8 => (x -> max(0f0, x) * 2.2046226f0 / 35.314455f0),
                   9 => (x -> max(0f0, x) * 0.9478171f0 / 2.2046226f0)],        # fmin.f:2373-2378
)
function _on_metric_decode!(rec::KeywordRecord)
    conv = get(_ON_KW_METRIC, strip(rec.name), nothing)
    conv === nothing && return rec
    v = rec.values; pr = rec.present
    for (k, f) in conv
        (k <= length(v) && k <= length(pr) && pr[k]) && (v[k] = Float32(f(v[k])))
    end
    return rec
end

# Thinning/harvest keyword → CUTS method code (icflag). Extended per method as the
# cuts! port lands; THINDBH is the first (milestone 1). (cuts.f label dispatch.)
const _THIN_ICFLAG = Dict("THINBTA" => Int32(3), "THINATA" => Int32(4),
                          "THINBBA" => Int32(5), "THINABA" => Int32(6),
                          "THINPRSC" => Int32(7), "THINDBH" => Int32(8),
                          "THINSDI" => Int32(10), "THINHT" => Int32(12),
                          "THINRDEN" => Int32(14), "THINAUTO" => Int32(1),
                          "THINCC" => Int32(11), "THINRDSL" => Int32(16),
                          "THINMIST" => Int32(13))

# SPDECD (base/spdecd.f, the only species decoder FVS links for every variant) with its SGDECD (base/sgdecd.f) group
# lookup, for ONE keyword field. ISP = IFIX(numeric value): < 0 ⇒ SPGROUP group (SGDECD IFLAG=1); 1..MAXSP ⇒ that
# species index; > MAXSP ⇒ ERRGRO 4 and ISP = −999. A non-numeric field (ARRAY = 0) is first matched against the
# SPGROUP names (SGDECD, upper-cased, left-justified), then: "ALL", blank, or a '0' among its first 3 characters ⇒ 0
# (all species); otherwise the first 3 characters (a 1-character code right-justified, spdecd.f:56-59) are compared on
# their FIRST TWO characters with the variant alpha codes CNSP(I)(1:2) (spdecd.f:60-65) — FVS does NOT decode FIA or
# PLANTS codes here — and no match ⇒ ERRGRO 4, ISP = −999. Returns `nothing` for −999 (the caller ignores the keyword).
function spdecd(s::StandState, field::AbstractString; kw::AbstractString = "")::Union{Int,Nothing}
    raw = String(field)
    x = _looks_numeric(raw) ? something(_g10_read(raw), 0f0) : 0f0
    isp = unsafe_trunc(Int, x)                                    # spdecd.f:34 ISP=IFIX(ARRAY(IPOS))
    isp < 0 && return isp                                         # sgdecd.f:40-44 (group code)
    st = lstrip(raw)
    if isp == 0 && !isempty(st)
        tmp = uppercase(rstrip(st))
        if tmp != "ALL"                                           # sgdecd.f:59-69
            gk = findfirst(==(tmp), s.control.sp_group_names)
            gk === nothing || return -gk
        end
    end
    isp > nspecies(s.variant) && return _spdecd_fail(s, kw)       # spdecd.f:116-123
    isp > 0 && return isp
    isempty(st) && return 0                                       # blank ⇒ TEMP='ALL'
    t = Char[]
    for c in Iterators.take(st, 3)                                # spdecd.f:43-50
        c == '0' && return 0
        push!(t, uppercase(c))
    end
    temp = rpad(String(t), 4)
    rstrip(temp) == "ALL" && return 0
    temp[2:4] == "   " && (temp = " " * temp[1:3])                # spdecd.f:56-59
    key = temp[1:2]
    @inbounds for i in 1:nspecies(s.variant)
        rpad(s.species.alpha[i], 2)[1:2] == key && return i       # spdecd.f:60-65
    end
    return _spdecd_fail(s, kw)                                    # spdecd.f:94-104 ISP=-999
end
# SPDECD signals its own failure (KEYDMP + ERRGRO 29 for SPGROUP members, else ERRGRO 4) before ISP=−999, so the
# callers only drop the keyword (initre.f/misin.f `IF(IS.EQ.-999) GOTO 10`).
_spdecd_fail(s::StandState, kw::AbstractString) = (kerr!(s, kw == "SPGROUP" ? 29 : 4); nothing)
function _spdecd_field(s::StandState, rec::KeywordRecord, k::Int)
    is = spdecd(s, length(rec.fields) >= k ? rec.fields[k] : "")
    rpt_on(s) && _kard_back!(s, rec, k, is)              # what SPDECD leaves in KARD(k)/ARRAY(k), for the echo
    return is
end

# The three-way species loop of every SPDECD caller: IS = 0 ⇒ all species, IS > 0 ⇒ that one, IS < 0 ⇒ the members of
# SPGROUP −IS. `nsp` bounds the "all" loop (the Fortran loops 1..MAXSP; slots past the variant's species are unused).
function _each_spdecd(f::F, s::StandState, isp::Integer, nsp::Integer = nspecies(s.variant)) where {F}
    if isp == 0
        for sp in 1:nsp; f(sp); end
    elseif isp > 0
        f(Int(isp))
    elseif -isp <= length(s.control.sp_groups)
        for sp in s.control.sp_groups[-isp]; f(Int(sp)); end
    end
    return
end

# initre.f parse of the THIN* keywords that kw_thin! / kw_if! schedule: returns the OPNEW PRMS tuple, or `nothing`
# when initre rejects the record (ERRGRO + GOTO 10 — the keyword is ignored). EFF is the CUTEFF default in force
# WHEN THE KEYWORD IS READ (CUTEFF is read-time, initre.f option 53), so blank efficiencies are filled here, not at
# cut time.
#  1 THINAUTO   (opt 23, :3300)  PRMS = AUTMIN, AUTMAX, EFF (blank ⇒ those defaults; jl's AUTMIN/AUTMAX via _thin_auto!)
#  3-6 THINBTA/ATA/BBA/ABA (opts 24-27 → :4090) residual REQUIRED (field 2); PRMS(2)=EFF|f3; DBH 0|f4..999|f5;
#      HT 0|f6..999|f7. No species field. An explicit upper bound is kept as given (cuts.f:225-235 has no swap guard).
#  7 THINPRSC   (opt 28, :3805)  PRMS(1)=EFF|f2 (< 0 ⇒ rejected), PRMS(2)=f3 (KUTNOW) when given.
#  8/12 THINDBH/THINHT (opts 29/35, :3901) ARRAY(3) blank ⇒ 999, ARRAY(4) blank ⇒ EFF, SPDECD(5) (−999 ⇒ ignored),
#      ARRAY(7)=0 if ARRAY(7) < 0 or ARRAY(6) > 0 (a TPA residual wins over a BA residual), ARRAY(6) < 0 ⇒ 0.
#  10/11/14/15/16 THINSDI/THINCC/THINRDEN/THINPT/THINRDSL (opts 112/115/124/129/136, :11200/:11500/:12400/:12900/
#      :13600) one layout: residual REQUIRED (f2); PRMS(2)=EFF|f3; PRMS(3)=SPDECD(4) (−999 ⇒ ignored); DBH 0|f5 ..
#      999|f6 (PRMS(5) ≤ PRMS(4) ⇒ ERRGRO 4, ignored); PRMS(6)=ICUT 0|f7; PRMS(2) zeroed for a throughout thin.
#      Reading field 4 as a number (the old code) turned an alpha species ("SM") into 0 = ALL species. THINRDSL is
#      NE-only (VARACD ≠ 'NE' ⇒ "NOT VALID FOR THIS VARIANT. KEYWORD IGNORED.", initre.f:13612-13618).
#  13 THINMIST  (opt 122, :12200) PRMS(1)=IDMCUT 0|f2 (< 0 or > 6 ⇒ 0), PRMS(2)=DBH low 0|f3 (< 0 ⇒ 0),
#      PRMS(3)=DBH high 999|f4 (≤ PRMS(2) ⇒ ERRGRO 4, ignored), PRMS(4)=EFF|f5. No species field.
function _thin_params(s::StandState, rec::KeywordRecord, icflag::Int32)
    v = rec.values; pr = rec.present
    f(k, d) = pr[k] ? Float32(v[k]) : Float32(d)
    eff = s.control.cut_eff
    if icflag == Int32(1)
        return (f(2, 45f0), f(3, 60f0), f(4, eff), 0f0, 0f0, 0f0)   # AUTMIN, AUTMAX ({v}/grinit.f), EFF
    elseif Int32(3) <= icflag <= Int32(6)
        pr[2] || (kerr!(s, 4); return nothing)                      # initre.f label 4091: residual (field 2) missing ⇒ ERRGRO 4
        return (Float32(v[2]), f(3, eff), f(4, 0f0), f(5, 999f0), f(6, 0f0), f(7, 999f0))
    elseif icflag == Int32(7)
        p1 = f(2, eff)
        (p1 < 0f0 && !(s.variant isa Ontario)) && (kerr!(s, 4); return nothing)   # (metric/vbase has no such test) initre.f THINPRSC (:3800ff) PRMS(1) < 0 ⇒ ERRGRO 4
        return (p1, f(3, 0f0), pr[3] ? 2f0 : 1f0, 0f0, 0f0, 0f0)   # PRMS(2)=KUTNOW + NPS (initre.f:1201-1208)
    elseif icflag == Int32(8) || icflag == Int32(12)
        pr[3] || (v[3] = 999f0); pr[4] || (v[4] = eff)              # initre.f:1240-1241, ahead of SPDECD, whose KEYDMP shows them
        isp = _spdecd_field(s, rec, 5)
        isp === nothing && return nothing
        a6 = f(6, 0f0); a7 = f(7, 0f0)
        (a7 < 0f0 || a6 > 0f0) && (a7 = 0f0)
        a6 < 0f0 && (a6 = 0f0)
        return (f(2, 0f0), f(3, 999f0), f(4, eff), Float32(isp), a6, a7)
    elseif icflag == Int32(13)
        p1 = f(2, 0f0)
        (p1 < 0f0 || p1 > 6f0) && (p1 = 0f0)                          # initre.f option 122 (:12210ff)
        lo = max(0f0, f(3, 0f0)); hi = f(4, 999f0)
        hi <= lo && (kerr!(s, 4); return nothing)                   # PRMS(3) ≤ PRMS(2) ⇒ ERRGRO 4
        return (p1, lo, hi, f(5, eff), 0f0, 0f0)
    elseif icflag in (Int32(10), Int32(11), Int32(14), Int32(15), Int32(16))
        icflag == Int32(16) && !(s.variant isa Northeast) && return nothing
        pr[2] || (kerr!(s, 4); return nothing)                      # required residual missing (ERRGRO 4)
        isp = _spdecd_field(s, rec, 4)
        isp === nothing && return nothing
        p2 = f(3, eff)
        p4 = f(5, 0f0); p5 = f(6, 999f0)
        p5 <= p4 && (kerr!(s, 4); return nothing)                   # PRMS(5) ≤ PRMS(4) ⇒ ERRGRO 4 (initre.f:11200ff)
        p6 = f(7, 0f0)
        (p6 == 0f0 && p2 > 0f0) && (p2 = 0f0)
        return (Float32(v[2]), p2, Float32(isp), p4, p5, p6)
    end
    return ntuple(i -> Float32(v[i + 1]), 6)
end
# Parse a THIN* activity: field 1 = calendar year, fields 2-7 = the 6 method params.
# Stores a ScheduledActivity for `cuts!` to apply on the matching cycle.
function kw_thin!(s::StandState, rec::KeywordRecord, icflag::Int32)
    v = rec.values
    # Blank date field defaults to cycle 1 (IDT=1, initre.f:1189) — a cycle number, not a
    # year (`expn_date`).
    yr = rec.present[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)        # IDT=IFIX(ARRAY(1))
    if icflag == Int32(202) && !any(rec.present[2:6])                 # TCONDMLT, initre.f:7306-7311
        kerr!(s, 4); return
    end
    if icflag in _THIN_PARSED
        p = _thin_params(s, rec, icflag)
        p === nothing || push!(s.control.schedule, ScheduledActivity(yr, icflag, p))
        return
    end
    if icflag == Int32(248)
        p = _setpthin_params(s, rec)
        p === nothing || push!(s.control.schedule, ScheduledActivity(yr, icflag, p))
        return
    end
    if icflag == Int32(201) || icflag == Int32(206)
        p = _spmod_params(s, rec, icflag)
        p === nothing || push!(s.control.schedule, ScheduledActivity(yr, icflag, p))
        return
    end
    push!(s.control.schedule, ScheduledActivity(yr, icflag, ntuple(i -> Float32(v[i + 1]), 6)))
    return
end
# SPECPREF (option 49, initre.f:5100ff) / SPLEAVE (option 144, :14400ff): SPDECD(2) — alpha code, index, SPGROUP name
# or −group (−999 ⇒ ignored). SPECPREF requires field 3 (ERRGRO 4) and stores ARRAY(2..3); SPLEAVE requires field 2
# and stores PRMS = (IS, field 3 or 1). Read as a plain number (the old code) an alpha species became 0 = ALL species
# (SPECPREF ranked every species, SPLEAVE cleared the whole leave list).
function _spmod_params(s::StandState, rec::KeywordRecord, icflag::Int32)
    v = rec.values
    icflag == Int32(206) && !rec.present[2] && (kerr!(s, 4); return nothing)      # initre.f:6038-6042
    isp = _spdecd_field(s, rec, 2)
    isp === nothing && return nothing
    if icflag == Int32(201)
        rec.present[3] || (kerr!(s, 4); return nothing)           # initre.f:2167-2171
        return (Float32(isp), Float32(v[3]), 0f0, 0f0, 0f0, 0f0)
    end
    return (Float32(isp), rec.present[3] ? Float32(v[3]) : 1f0, 0f0, 0f0, 0f0, 0f0)
end
# SETPTHIN (option 128, initre.f:12810-12830): PRMS(1) = field 2, default ITHNPN (the parse-time COMMON value: grinit's −1,
# or the group of an earlier SETPTHIN's group name); POINTNO = INT(PRMS(1)) ≤ 0 ⇒ PTGDECD matches field 2's text (leading
# blanks dropped, upper-cased, 10 chars) against the PTGROUP names: a hit sets ITHNPN = PRMS(1) = −group NOW, at parse
# time. A non-matching name reads as 0 = every point; a negative number −g is group g (resolved by CUTS). PRMS(2) = field
# 3 when > 0, else ITHNPA (0 at parse time); ≤ 0 or > 6 ⇒ KEYDMP + ERRGRO 4, nothing scheduled.
function _setpthin_params(s::StandState, rec::KeywordRecord)
    c = s.control
    p1 = rec.present[2] ? Float32(rec.values[2]) : Float32(c.ithnpn)
    if unsafe_trunc(Int, p1) <= 0 && length(rec.fields) >= 2           # PTGDECD (ptgdecd.f)
        g = ptgdecd(s, rec.fields[2])
        if g > 0
            c.ithnpn = Int32(-g); p1 = Float32(-g)
            ke(s, 12812, "POINT= ", "", -g)    # ILEN=IPTGRP(ITHNPN,52), ITHNPN = -g: outside the array, on an unused 0
        end
    end
    p2 = Float32(c.ithnpa)
    (rec.present[3] && rec.values[3] > 0f0) && (p2 = Float32(rec.values[3]))
    # canada/bc and vbase: 6 metrics; metric/vbase (ON): 5
    (p2 <= 0f0 || p2 > (s.variant isa Ontario ? 5f0 : 6f0)) && (kerr!(s, 4); ke(s, 12816); return nothing)
    return (p1, p2, 0f0, 0f0, 0f0, 0f0)
end
# icflags whose initre.f parse `_thin_params` mirrors (all THIN* keywords that kw_thin!/kw_if! schedule).
const _THIN_PARSED = (Int32(1), Int32(3), Int32(4), Int32(5), Int32(6), Int32(7), Int32(8), Int32(10), Int32(11),
                      Int32(12), Int32(13), Int32(14), Int32(15), Int32(16))

# OPTION 138 — SETSITE (initre.f:13800, act 120): schedule a mid-run site change. Field 1 = date
# (calendar year, or cycle number 1..40), 2 = habitat type, 3 = BAMAX, 4 = species (SPDECD), 5 =
# site index, 6 = site-index flag (0 = direct value, else % change), 7 = SDImax. OPNEW stores
# ARRAY(2..7) as the 6 activity params; `apply_setsite!` enacts them at the matching cycle.
function kw_setsite!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present
    date   = pr[1] ? _ev_ifix(v[1]) : Int32(1)                  # IFIX
    ihab   = pr[2] ? Float32(v[2]) : 0f0
    # initre.f:5705-5722: HABTYP first (its message and FVS14), then SPDECD. OPNEW stores ARRAY(2) = FLOAT(KODTYP) after HABTYP —
    # kept in `aux`, which is what grincr.f:98-105 hands to HABTYP again when the activity fires; params[1] keeps the raw field.
    prm1 = 0f0
    if pr[2]
        dbg_hab_mark!(s)
        _setsite_habtyp_errors!(s, rec.fields[2], v[2])
        prm1 = _setsite_habtyp_rpt(s, rec.fields[2], v[2])
        s.variant isa BritishColumbia && bc_habtyp(rec.fields[1] * rec.fields[2]) === nothing && errgro!(s, 3)   # canada/bc/habtyp.f:173
        _setsite_card_index!(s, s.variant, _ev_ifix(v[2]))
    end
    bamax  = pr[3] ? Float32(v[3]) : 0f0
    pr[2] && (v[2] = prm1)                                      # initre.f:5716: SPDECD's KEYDMP shows it
    isp0   = _spdecd_field(s, rec, 4); isp0 === nothing && return   # initre.f:5731
    isp    = Float32(isp0)
    si     = pr[5] ? Float32(v[5]) : 0f0
    siflag = pr[6] ? Float32(v[6]) : 0f0
    sdimax = pr[7] ? Float32(v[7]) : 0f0
    push!(s.control.schedule, ScheduledActivity(date, Int32(120), (ihab, bamax, isp, si, siflag, sdimax), prm1))
    return
end

# OPFIND (grincr.f:92): the cycle window a SETSITE (act 120) must fall in to be processed this cycle — `(yr, fvscyc, ce)`
# for `setsite_due`.
function setsite_window(s::StandState)
    yr = current_cycle_year(s); fvscyc = Int(s.control.cycle) + 1
    # OPCYCL containing-cycle bucketing (opcycl.f:58-64, same gate as SIMFIRE `_fire_due` / VOLUME): a SETSITE
    # dated D fires in the cycle [cs,ce) that CONTAINS D — so a mid-cycle date (2005 in a 10-yr NE cycle
    # 2000→2010) fires that cycle instead of NEVER (the old `D==cs` only matched boundary dates, so mid-cycle
    # SETSITE silently no-op'd on NE/CS/LS). Boundary dates (SN 5-yr, D==cs) are unchanged ⇒ SN bit-exact. The
    # `cs ≤ D < ce` window fires exactly ONCE (next cycle cs'=ce ⇒ D<cs' fails), matching a one-shot site change.
    ce = cycle_year_at(s.control, Int(s.control.cycle) + 1); ce <= yr && (ce = yr + 1)
    return (yr, fvscyc, ce, s.control)
end
setsite_due(a::ScheduledActivity, (yr, fvscyc, ce, c)) =
    a.icflag == Int32(120) && opexpn_due(c, a.year, yr, ce, fvscyc)

"""
    apply_setsite!(s) -> Bool

Enact any SETSITE (act 120) scheduled for the current cycle (base/grincr.f:92-197): the habitat type (`setsite_habitat!`),
BAMAX (with LBAMAX, so SDICAL derives the stand SDI maximum from it — SDIDEF itself is untouched), and per species the site index
SITEAR (a value, or a % change; clamped ≥ 1) and SDIDEF. Then `CALL RCON` (`setsite_rcon!`). Returns whether anything fired.
"""
function apply_setsite!(s::StandState)::Bool
    isempty(s.control.schedule) && return false
    s.control.setsite_cycle == s.control.cycle && return false     # once per cycle: the .sum driver, else EVMON or grow_cycle!
    s.control.setsite_cycle = s.control.cycle
    p = s.plot; w = setsite_window(s)
    applied = false
    due = [a for a in s.control.schedule if setsite_due(a, w)]
    length(due) > 1 && sort!(due; by = a -> (act_year(s, a.year), a.year <= 0), alg = MergeSort)     # OPSORT
    for a in due
        prm = a.params
        setsite_habitat!(s, a.aux)
        a.aux > 0f0 && dbg_setsite_hab!(s)
        bamax = prm[2]; isp = unsafe_trunc(Int, prm[3]); si = prm[4]; siflag = prm[5]; sdimax = prm[6]
        bamax > 0f0 && (s.control.ba_max = bamax; s.control.lbamax = true)    # grincr.f:112-114 SETSITE BAMAX ⇒ LBAMAX
        bamax > 0f0 && dbg_head(s) && rptl(s, " IN GRINCR PROCESSING SETSITE BASAL AREA MAXIMUM = ", bamax, "  LBAMAX = ", true)
        isp < 0 && p.site_species == 0 && !isempty(s.control.sp_groups[-isp]) && (p.site_species = s.control.sp_groups[-isp][1])   # :128
        @inbounds for sp in 1:MAXSP
            sp_field_matches(s.control, isp, sp) || continue
            if siflag == 0f0
                si > 0f0 && (p.sp_site_index[sp] = si)
            else
                si != 0f0 && (p.sp_site_index[sp] += p.sp_site_index[sp] * si / 100f0)
            end
            p.sp_site_index[sp] < 1f0 && (p.sp_site_index[sp] = 1f0)
            sdimax > 0f0 && (p.sp_sdi_def[sp] = sdimax)
        end
        (si > 0f0 || sdimax > 0f0) && dbg_setsite_table!(s)
        applied = true
    end
    applied && (s.control.site_from_trees = false; p.site_index = _sitear_isisp(s); setsite_rcon!(s))                 # :195-200 STNDSI = SITEAR(ISISP)
    return applied
end

# Growth/mortality multipliers (BAIMULT/HTGMULT/MORTMULT/REGHMULT/REGDMULT — MULTS,
# base/mults.f). Field 1 = date, field 2 = species (0 = all), field 3 = multiplier.
function kw_mult!(s::StandState, rec::KeywordRecord, kind::Symbol; kr = nothing)
    v = rec.values; pr = rec.present
    # MORTMULT (kind :mort) additionally carries a DBH window (PRM(3)/PRM(4) → XMDIA1/XMDIA2,
    # morts.f:170-171); the others ignore fields 4-5. Defaults: D1=0, D2=99999 (all trees).
    # FMORTMLT (kind :fmort, fmin.f:2506) SWAPS the species/multiplier fields vs the growth mults:
    # it is (date, MULTIPLIER, species, dbh_lo, dbh_hi) (SPDECD reads species from field 3, ARRAY(2) is the
    # multiplier), whereas MORTMULT etc. are (date, species, multiplier). It is also DBH-windowed.
    windowed = kind === :mort || kind === :fixdg || kind === :fixhtg || kind === :crn || kind === :fmort
    spfield, valfield = kind === :fmort ? (3, 2) : (2, 3)
    if kind === :fmort && _metric_variant(s.variant)
        # metric/fire/base/fmin.f:2549-2586 (METRIC FMORTMLT, BC and ON): `PRMS(1) = 1.0` is hard-wired — the multiplier field is only
        # echoed — so the activity can never change a kill; `IF (ARRAY(4) .GE. ARRAY(5))` rejects the card (ERRGRO 4, nothing scheduled)
        # when the DBH limits are blank/inverted (a blank upper limit is 0 there). MEASURED FVSon_tiered kwcov_on ffe_fmortmlt.
        isp = _spdecd_field(s, rec, 3); isp === nothing && return
        idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
        (Float32(v[4]) >= Float32(v[5])) && (errgro!(s, 4); rpt_on(s) && kr !== nothing && rpt_keydmp(s, kr, _spdecd_card(s, rec, 3, isp)); return)
        op_new!(s, idt, 2554, (1f0, isp, pr[4] ? 0f0 : Float32(v[4]) * CM_TO_IN, pr[5] ? 999f0 : Float32(v[5]) * CM_TO_IN))
        xe(s, :fmin, 5410, rec.name, idt, Float32(v[2]), spkard(s, rec.fields[3], isp), isp, Float32(v[4]) * IN_TO_CM, Float32(v[5]) * IN_TO_CM)
        push!(s.control.multipliers, GrowthMultiplier(kind, idt, Int32(isp), 1f0, 0f0, 99999f0, false))
        return
    end
    if kind === :fmort
        # fire/base/fmin.f:2490-2526 (opt 54, act 2554): IDT=1 unless field 1 (IFIX); species by SPDECD(3) (undecodable ⇒
        # card dropped), ARRAY(3)=JSP; blank DBH limits 0 / 999; ARRAY(4) ≥ ARRAY(5) ⇒ FVS04, nothing scheduled;
        # OPNEW(IDT, 2554, 4, ARRAY(2..5)) — the multiplier ARRAY(2) as read (blank = 0).
        isp = _spdecd_field(s, rec, 3)
        isp === nothing && return
        lo = pr[4] ? Float32(v[4]) : 0f0
        hi = pr[5] ? Float32(v[5]) : 999f0
        lo >= hi && (errgro!(s, 4); rpt_on(s) && kr !== nothing && rpt_keydmp(s, kr, _spdecd_card(s, rec, 3, isp)); return)
        idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
        op_new!(s, idt, 2554, (v[2], isp, lo, hi))
        xe(s, :fmin, 5410, rec.name, idt, Float32(v[2]), spkard(s, rec.fields[3], isp), isp, lo, hi)
        push!(s.control.multipliers, GrowthMultiplier(:fmort, idt, Int32(isp), pr[2] ? Float32(v[2]) : 0f0, lo, hi, false))
        return
    end
    if kind === :bai || kind === :htg || kind === :regh || kind === :regd
        # initre.f label 6005 (BAIMULT opt 58 / HTGMULT 62 / REGHMULT 70 / REGDMULT 45): IDT=1 unless field 1
        # (IFIX), ARRAY(3)=1.0 when blank (:6010), the species by SPDECD(2) — an alpha code, an index, ALL/blank/0, or
        # an SPGROUP name/−group; an undecodable code (ISP=−999: ERRGRO 4, spdecd.f:97-105) drops the card — then
        # OPNEW(IDT, 91/92/93/96, ARRAY(2..3)). MULTS (mults.f) applies it; see `active_multiplier`.
        pr[3] || (v[3] = 1f0)                                       # initre.f:2363, ahead of SPDECD, whose KEYDMP shows it
        isp = _spdecd_field(s, rec, spfield)
        isp === nothing && return
        idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
        push!(s.control.multipliers,
              GrowthMultiplier(kind, idt, Int32(isp), pr[valfield] ? Float32(v[valfield]) : 1f0))
        return
    end
    if kind === :mort
        # initre.f option 59 (:6100-6131): IDT=1 unless field 1 (IFIX); species by SPDECD(2) (undecodable ⇒ ISP=−999,
        # ERRGRO 4 inside SPDECD, card dropped); blank multiplier ⇒ 1.0; blank field 5 ⇒ 999.0 (ON: 999·CMtoIN, BC: 999 —
        # on/bc initre.f convert fields 4-5 cm→in first); ARRAY(4) ≥ ARRAY(5) ⇒ ERRGRO 4, not scheduled; else
        # OPNEW(IDT, 94, ARRAY(2..5)). morts.f:257-275 applies it (XMMULT/XMDIA1/XMDIA2); see `active_mort_mult`.
        isp = _spdecd_field(s, rec, spfield)
        isp === nothing && return
        idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
        d1m = pr[4] ? Float32(v[4]) : 0f0
        d2m = pr[5] ? Float32(v[5]) : (s.variant isa Ontario ? 999f0 * _ON_CMtoIN : 999f0)
        d1m >= d2m && (errgro!(s, 4); _kdmp!(s); return)                 # (this one writes KEYDMP second)
        push!(s.control.multipliers,
              GrowthMultiplier(kind, idt, Int32(isp), pr[valfield] ? Float32(v[valfield]) : 1f0, d1m, d2m, false))
        return
    end
    if kind === :fixdg || kind === :fixhtg
        # initre.f options 110/111 (:11000-11160): IDT=1 unless field 1 (IFIX); species by SPDECD(2) (undecodable ⇒ card
        # dropped); blank multiplier ⇒ 1.0, blank lower DBH ⇒ 0, blank upper ⇒ 999; OPNEW(IDT, 98/99, 4, ARRAY(2..5)).
        # The consumer-side limits (grincr.f:470-472 / :509) are applied when the activity fires (`_fix_prm`), so a
        # PARMS-supplied PRMS goes through the same path.
        isp = _spdecd_field(s, rec, 2)
        isp === nothing && return
        idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
        push!(s.control.multipliers,
              GrowthMultiplier(kind, idt, Int32(isp), pr[3] ? Float32(v[3]) : 1f0, pr[4] ? Float32(v[4]) : 0f0,
                               pr[5] ? Float32(v[5]) : 999f0))
        return
    end
    if kind === :crn
        # initre.f option 96 (:3220-3243): IDT=1 unless field 1 (IFIX); species by SPDECD(2) (undecodable ⇒ card dropped);
        # OPNEW(IDT,81,5,ARRAY(2..6)) stores the RAW fields — the `IF(ARRAY(5).LE.0.) ARRAY(5)=99.` default runs AFTER
        # OPNEW and only feeds the echo, so a blank upper DBH reaches crown.f as 0 and leaves DHI as it was (PRM(4)>0
        # rule). A blank multiplier is 0 (crown.f applies PRM(2) when ≥ 0). Field 6 = the DUB FLAG (ICFLG when > 0).
        # (BC/ON: fields 4-5 arrive already cm→in — canada/bc/initre.f:3242-3243, metric/vbase/initre.f:3267-3268 via
        # _ON_KW_METRIC in the dispatch loop.)
        isp = _spdecd_field(s, rec, spfield)
        isp === nothing && return
        idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
        push!(s.control.multipliers,
              GrowthMultiplier(kind, idt, Int32(isp), pr[3] ? Float32(v[3]) : 0f0, pr[4] ? Float32(v[4]) : 0f0,
                               pr[5] ? Float32(v[5]) : 0f0, length(pr) >= 6 && pr[6] && Float32(v[6]) > 0f0))
        return
    end
    d1 = (windowed && pr[4]) ? Float32(v[4]) : 0f0
    # CRNMULT's upper-DBH default is 99.0, NOT "no limit": initre.f:3439 (option 96) does
    # `IF (ARRAY(5) .LE. 0.0) ARRAY(5)=99.0` before OPNEW stores it, so a blank or non-positive
    # field-5 caps the band at 99 inches — trees above that get NO multiplier. The other windowed
    # kinds (MORTMULT/FIXDG/FIXHTG/FMORTMLT) keep the open 99999 default.
    d2 = (windowed && pr[5] && Float32(v[5]) > 0f0) ? Float32(v[5]) :
         (kind === :crn ? 99f0 : 99999f0)
    # CRNMULT field 6 = ARRAY(6), the "DUB FLAG" crown.f turns into ICFLG(ISPC) (a one-shot that
    # reverts CRNMLT to 1 after the LSTART dub). Only CRNMULT reads a 6th field.
    oneshot = kind === :crn && length(pr) >= 6 && pr[6] && Float32(v[6]) > 0f0
    push!(s.control.multipliers,
          GrowthMultiplier(kind, Int32(nint(v[1])), Int32(nint(v[spfield])), Float32(v[valfield]),
                           d1, d2, oneshot))
    return
end

# MISTMULT (mistoe/misin.f opt 1): dwarf-mistletoe spread-probability multipliers.
# Field 1 = date, field 2 = species (0/blank = all host species), field 3 = DMR-increase
# multiplier (YPLMLT, default 1.0), field 4 = DMR-decrease multiplier (YNGMLT, default 1.0).
# FVS schedules it at IDT via OPNEW(2001); mistoe.f then sets YPLMLT(sp)=PRM(2)·MISFIT(sp),
# YNGMLT(sp)=PRM(3)·MISFIT(sp) (persisting in MISCOM common until changed) and multiplies the
# logistic spread probability: PPLUS=(1/(1+EXP(-PPLUS)))·YPLMLT, PMINUS·=YNGMLT (mistoe.f:331/
# 359). MISFIT is 1 for host species and 0 for non-hosts, but non-hosts are skipped in the
# spread loop, so the effective host multiplier is exactly PRM. A negative multiplier is reset
# to 1.0 (misin.f:196-203); a blank date ⇒ IDT=1 (misin.f:181-182). Stored as two
# GrowthMultiplier kinds (:dm_inc/:dm_dec), queried by `active_multiplier` — same date-onward /
# latest-wins / species-specific-beats-all precedence as MULTS. Default 1.0 leaves the spread
# byte-identical (RNG-safe: it scales the probability, never the `rann!` draw).
function kw_mistmult!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    v = rec.values; pr = rec.present
    pr[3] || (v[3] = 1f0)
    pr[4] || (v[4] = 1f0)
    yr = pr[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)                # blank date ⇒ IDT=1
    sp = _dm_species(s, rec, kr); sp === nothing && return
    for i in 3:4                                                     # negative ⇒ 1.0
        v[i] < 0f0 && (xw(s, :misin, 8100, v[i]); v[i] = 1f0)
    end
    push!(s.control.multipliers, GrowthMultiplier(:dm_inc, yr, Int32(sp), v[3]))
    push!(s.control.multipliers, GrowthMultiplier(:dm_dec, yr, Int32(sp), v[4]))
    op_new!(s, yr, 2001, (sp, v[3], v[4]))
    xe(s, :misin, 120, rec.name, yr, spkard(s, rec.fields[2], sp), sp, v[3], v[4])
    return
end

# The species of a MISIN card (field 2): SPDECD, then a group is out of range (KEYDMP, FORMAT 8000, ERRGRO 4).
# `nothing` ⇒ the card is ignored.
function _dm_species(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    isp = _spdecd_field(s, rec, 2)
    isp === nothing && return nothing
    0 <= isp <= nspecies(s.variant) && return isp
    rpt_keydmp(s, kr, _spdecd_card(s, rec, 2, isp)); xw(s, :misin, 8000, isp, nspecies(s.variant)); errgro!(s, 4)
    return nothing
end
# READ(IREAD,*,END=60) (ARRAY(I+1),I=1,6) after ARRAY(1)=ARRAY(2) (misin.f options 2, 4, 7): the six DMR-class values, an
# empty one keeping ARRAY(I+1). The record does not count in IRECNT. `nothing` at the end of the file (fatal).
function _dm_six!(s::StandState, rec::KeywordRecord, kr::KeywordReader, isp::Int)
    eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return nothing)
    v = _rd_listread!(kr, 6)
    return ntuple(i -> v[i] === nothing ? (i == 1 ? Float32(isp) : rec.values[i+1]) : Float32(v[i]), 6)
end

# MISTPINF (mistoe/misin.f opt 10, activity 2006 → misinf.f MISINF): introduce a forced initial
# dwarf-mistletoe infection on a proportion of a species' trees. Field 1 = date (blank ⇒ IDT=1),
# field 2 = species (SPDECD: 0/blank/"ALL" = all host species, else a code/sequence index),
# field 3 = proportion of that species' TPA to infect (0..1, blank ⇒ 0), field 4 = infection LEVEL
# (DMR 1..6, blank ⇒ 1), field 5 = infection METHOD (0 = random/1 = hi→lo/2 = lo→hi, blank ⇒ 0).
# misin.f validates (species 0..MAXSP, prop 0..1, level 1..6, method 0..2) and, if valid, schedules
# the activity via OPNEW(2001→2006). MISINF consumes it in the cycle its date falls in (single-cycle;
# OPDONE), setting the tree DMR round-robin 1..LEVEL over the chosen visit order. SPDECD writes the
# resolved species SEQUENCE INDEX back into ARRAY(2) before OPNEW, so we store the decoded index.
"""
    kw_listact!(s, rec, code)

TREELIST (initre.f:2700-2716, act 80) / CUTLIST (:9400-9409, act 199) / ATRTLIST (:13500-13507, act 198):
OPNEW(IDT, code, NP, ARRAY(2)) with IDT = field 1 (blank ⇒ 1; 0 ⇒ all cycles) and field 2 blank ⇒ JOLIST
(=3, blkdat.f). NP (the stored parameter count) follows each keyword's own rule; PRMS = fields 2..NP+1.
The list writers only act on these scheduled activities (`prtrls_requests!`).
"""
function kw_listact!(s::StandState, rec::KeywordRecord, code::Integer)
    v = rec.values; pr = rec.present
    f(i) = i <= length(v) ? Float32(v[i]) : 0f0
    p(i) = i <= length(pr) && pr[i]
    idt = p(1) ? Int32(trunc(f(1))) : Int32(1)
    a = Float32[f(i) for i in 1:7]
    p(2) || (a[2] = 3f0)                               # IF (.NOT.LNOTBK(2)) ARRAY(2)=FLOAT(JOLIST)
    np = 2
    if code == 80                                      # TREELIST
        p(4) && (np = 3)
        (p(5) && a[5] > 0f0) && (np = 4)
        (p(6) && a[6] > 0f0) && (np = 5)
        (p(7) && a[7] > 0f0 && (idt == 0 || idt == 1) && !(p(4) && a[4] == 1f0)) && (np = 6)
    elseif code == 199                                 # CUTLIST
        p(4) && (np = 3)
        p(6) && (np = 5)
    else                                               # ATRTLIST
        p(4) && (np = 3)
    end
    acts = s.control.list_acts
    push!(acts, ListActivity(Int32(code), idt, a[2:np+1], Int32(length(acts) + 1)))
    return
end

# MISTPREF (mistoe/misin.f option 4, :400-490): field 1 date (blank ⇒ 1), field 2 species by SPDECD (−999 ⇒ ignored;
# a group or an index outside 0..MAXSP ⇒ ERRGRO 4) — in both rejections the preference record is NOT read (it is then
# read as the next keyword). Otherwise the next record supplies the six DMR-class cutting preferences (list-directed
# READ, continued onto further records until six values are read) and OPNEW schedules activity 2002 (species, prefs).
function kw_mistpref!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    yr = rec.present[1] ? unsafe_trunc(Int32, rec.values[1]) : Int32(1)
    isp = _dm_species(s, rec, kr); isp === nothing && return
    vals = _dm_six!(s, rec, kr, isp); vals === nothing && return
    push!(s.control.mistpref, (yr, Int32(isp), vals))
    op_new!(s, yr, 2002, (isp, vals...))
    xe(s, :misin, 450, rec.name, yr, spkard(s, rec.fields[2], isp), isp)
    for i in 1:6; xe(s, :misin, 480, i, vals[i]); end
    return
end

# MISTGMOD (misin.f option 7, :389-436) / MISTHMOD (option 2, :221-268): field 1 date (blank ⇒ 1), field 2 species by
# SPDECD (−999 ⇒ card ignored; outside 0..MAXSP ⇒ KEYDMP + ERRGRO(4), not scheduled), then a supplemental record read
# list-directed for the six DMR-class proportions (END=60 ⇒ EOF error). OPNEW(IDT, 2005|2004, 7, (species, p1..p6)).
function kw_mistmod!(s::StandState, rec::KeywordRecord, kr::KeywordReader, code::Int32)
    yr = rec.present[1] ? unsafe_trunc(Int32, rec.values[1]) : Int32(1)
    isp = _dm_species(s, rec, kr); isp === nothing && return
    vals = _dm_six!(s, rec, kr, isp); vals === nothing && return
    push!(s.control.acts.mismod, ScheduledActivity(yr, code, (Float32(isp), vals[1], vals[2], vals[3], vals[4], vals[5]), vals[6]))
    op_new!(s, yr, code, (isp, vals...))
    xe(s, :misin, code == 2004 ? 250 : 750, rec.name, yr, spkard(s, rec.fields[2], isp), isp)
    for i in 1:6; xe(s, :misin, code == 2004 ? 280 : 780, i, vals[i]); end
    return
end

# MISTMORT (misin.f option 5, :326-370): field 3 multiplier (blank ⇒ 1.0; negative ⇒ message + 1.0), field 1 date
# (blank ⇒ 1), field 2 species by SPDECD (−999 ⇒ ignored; outside 0..MAXSP ⇒ ERRGRO(4)). OPNEW(IDT, 2003, 2, (sp, mult)).
function kw_mistmort!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    v = rec.values; pr = rec.present
    pr[3] || (v[3] = 1f0)
    yr = pr[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)
    isp = _dm_species(s, rec, kr); isp === nothing && return
    v[3] < 0f0 && (xw(s, :misin, 8100, v[3]); v[3] = 1f0)
    push!(s.control.acts.mismod, ScheduledActivity(yr, Int32(2003), (Float32(isp), v[3], 0f0, 0f0, 0f0, 0f0), 0f0))
    op_new!(s, yr, 2003, (isp, v[3]))
    xe(s, :misin, 520, rec.name, yr, spkard(s, rec.fields[2], isp), isp, v[3])
    return
end

function kw_mistpinf!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    v = rec.values; pr = rec.present
    pr[3] || (v[3] = 0f0)
    pr[4] || (v[4] = 1f0)
    pr[5] || (v[5] = 0f0)
    yr = pr[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)                # blank date ⇒ IDT=1
    # --- species field: SPDECD(2) (misin.f opt 10) — 0/blank/"ALL" ⇒ all hosts, index, alpha code (first two
    # characters), SPGROUP ⇒ −group (rejected); an undecodable code (ISP = −999) ignores the card.
    isp = _dm_species(s, rec, kr); isp === nothing && return
    prop = v[3]; level = v[4]; meth = v[5]
    # misin.f validation gate (:492-509): an invalid card is rejected (ERRGRO) and NOT scheduled.
    bad = (prop < 0f0 || prop > 1f0) ? (8300, prop) : (level < 1f0 || level > 6f0) ? (8400, nint(level)) :
          (meth < 0f0 || meth > 2f0) ? (8500, nint(meth)) : nothing
    if bad !== nothing
        rpt_keydmp(s, kr, _spdecd_card(s, rec, 2, isp)); xw(s, :misin, bad...); errgro!(s, 4)
        return
    end
    push!(s.control.mistpinf,
          ScheduledActivity(yr, Int32(2006), (Float32(isp), prop, level, meth, 0f0, 0f0)))
    op_new!(s, yr, 2006, (isp, prop, level, meth))
    xe(s, :misin, 1020, rec.name, yr, spkard(s, rec.fields[2], isp), isp, prop)
    xe(s, :misin, 1021, level, meth)
    return
end

# MISTABLE (misin.f option 11, :527-559): the DM species/DBH detail table (activity 2007 → misprt.f:395-430 PRTTBL), a table of
# the main report only.
function kw_mistable!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    yr = rec.present[1] ? unsafe_trunc(Int32, rec.values[1]) : Int32(1)
    isp = _dm_species(s, rec, kr); isp === nothing && return
    op_new!(s, yr, 2007, (isp,))
    xe(s, :misin, 1120, rec.name, yr, spkard(s, rec.fields[2], isp), isp)
    return
end

"""
    active_fmort_mult(control, sp, year, dbh) -> Float32

The FMORTMLT fire-caused-mortality multiplier for a tree of species `sp` and `dbh` in the cycle containing `year`
(fmin.f:2506 → FMMAIN fmmain.f:74-93; fmeff.f:340 `PMORT = PMORT*FMORTMLT(I)`). FMMAIN resets FMORTMLT=1 at EVERY
cycle and applies only the FMORTMLT activities OPFIND returns for THIS cycle (date inside [IY(ICYC), IY(ICYC+1)); a
cycle-number date maps to that cycle), in date order, each one overwriting the multiplier of every tree whose species
matches and whose DBH is in [d1, d2). So a multiplier does NOT persist into later cycles, and a later activity whose
window excludes a tree leaves the earlier one in force. 1.0 when none applies.
"""
function active_fmort_mult(c::Control, sp::Integer, year::Integer, dbh::Real)
    isempty(c.multipliers) && return 1f0
    cyc = Int(c.cycle); cs = cycle_year_at(c, cyc); ce = cycle_year_at(c, cyc + 1)
    ce <= cs && (ce = cs + 1)
    val = 1f0; best = (typemin(Int), -1, 0)
    @inbounds for (k, m) in enumerate(c.multipliers)
        m.kind === :fmort || continue
        my = Int(m.year)
        opexpn_due(c, my, cs, ce, cyc + 1) || continue
        d = my <= 0 ? cs : expn_date(c, my)
        (m.species == 0 || m.species == sp) || continue               # fmmain.f:84 IDSP ≠ 0 .AND. ISP(I) ≠ IDSP: no SPGROUP
        (m.d1 <= dbh < m.d2) || continue
        key = (d, my <= 0 ? 1 : 0, k)                                 # OPSORT(IDATE, ISEQ): date order, every-cycle copies
        key > best && (val = m.value; best = key)                     # after the originals, ties in keyword order
    end
    return val
end

"""
    active_mort_mult(control, sp, year, dbh) -> Float32

The MORTMULT multiplier in effect for species `sp` at cycle `year`, applied only when
the tree's `dbh` falls in the keyword's DBH window [d1, d2) (morts.f:316). Outside the
window — or when no MORTMULT applies — returns 1.0. morts.f:257-275 processes activity 94 every cycle exactly as
MULTS does (OPFIND order, each card overwriting XMMULT/XMDIA1/XMDIA2 of its species, persisting in COMMON), so the
winning card is chosen by the same schedule as `active_multiplier` (`_mults_active_index`) — except that morts.f
has no SPGROUP fan-out: `ISPCC=IFIX(PRM(1))` < 0 indexes XMMULT/XMDIA1/XMDIA2(ISPCC) out of bounds (every variant's
morts.f), which writes into the preceding /MULTCM/ arrays (XMDIA2/XHMULT/XMDIA1 of species MAXSP+ISPCC, `_multcm_alias`)
and never touches the group's members. So a group card does not apply to its members here (MEASURED FVSie_up, kwgap errgro/
ie_errs: with `MORTMULT 2000 CONIF 0.5`, SPGROUP CONIF = DF LP, live equals a run applying no MORTMULT; the group
fan-out drifted 2010+ by 17 TPA).
"""
function active_mort_mult(c::Control, sp::Integer, year::Integer, dbh::Real)
    if c.ev_x.api_mult !== nothing                         # set by the caller of the API (src/api)
        qc = _mults_cycle(c, Int(year))
        d1 = _api_multiplier(c, :mort, :d1, sp, qc, 0f0); d2 = _api_multiplier(c, :mort, :d2, sp, qc, 99999f0)
        return (d1 <= dbh < d2) ? _api_multiplier(c, :mort, :value, sp, qc, 1f0) : 1f0
    end
    isempty(c.multipliers) && return 1f0
    if _mort_group_card(c)
        qc = _mults_cycle(c, Int(year))
        d1 = _multcm_mort(c, 3, sp, qc, 0f0)[1]; d2 = _multcm_mort(c, 4, sp, qc, 99999f0)[1]
        return (d1 <= dbh < d2) ? _multcm_mort(c, 5, sp, qc, 1f0)[1] : 1f0
    end
    k = _mults_active_index(c, :mort, sp, year; groups = false)
    k == 0 && return 1f0                                   # grinit.f:95-97 XMMULT=1, XMDIA1=0, XMDIA2=99999
    m = c.multipliers[k]
    return (m.d1 <= dbh < m.d2) ? m.value : 1f0            # morts.f:316 IF(D.GE.D1 .AND. D.LT.D2) X=XMORT
end

_mort_group_card(c::Control) = any(m -> m.kind === :mort && m.species < 0, c.multipliers)

# /MULTCM/ (MULTCM.F77): XDMULT, XHMULT, XMDIA1, XMDIA2, XMMULT, XRDMLT, XRHMLT = arrays 1-7 of MAXSP species, one after the
# other. The parameter a MORTMULT group card (ISPCC = -group) writes into element `sp` of array `arr` as morts.f stores
# XMMULT/XMDIA1/XMDIA2(ISPCC) (arrays 5, 3, 4); `nothing` when it writes elsewhere. MEASURED FVSkt_up, four groups: `MORTMULT
# 1990 G4 0.5` leaves species 7 (LP) no height growth from the second cycle on (XHMULT(7) = the blank lower DBH).
function _multcm_alias(c::Control, m::GrowthMultiplier, arr::Int, sp::Int)::Union{Nothing,Float32}
    maxsp = Int(c.acts.maxsp)
    for (a, prm) in ((5, m.value), (3, m.d1), (4, m.d2))
        (a - 1) * maxsp + Int(m.species) == (arr - 1) * maxsp + sp && return prm
    end
    return nothing
end
# Element `sp` of the /MULTCM/ array `arr` after the MORTMULT cards of the cycles up to `qc`, and the cycle of its last write
# (-1: none, `default`).
function _multcm_mort(c::Control, arr::Int, sp::Integer, qc::Int, default::Float32)::Tuple{Float32,Int}
    val = default; best = _NOT_DUE
    qc < 0 && return val, -1
    for (k, m) in enumerate(c.multipliers)
        m.kind === :mort || continue
        v = m.species < 0 ? _multcm_alias(c, m, arr, Int(sp)) :
            !(m.species == 0 || m.species == sp) ? nothing : arr == 5 ? m.value : arr == 3 ? m.d1 : arr == 4 ? m.d2 : nothing
        v === nothing && continue
        key = _mults_key(c, Int(m.year), k, qc)
        key > best && (val = v; best = key)
    end
    return val, best[1]
end

"""
    active_crn_mult(control, sp, year, dbh; lstart=false) -> Float32

The CRNMULT crown-ratio multiplier in effect for species `sp` at cycle `year`, when the
tree's `dbh` is in the keyword's CLOSED DBH window [d1, d2] (sn/crown.f:318). Persists from
the keyword date onward (most recent / species-specific wins). 1.0 when none applies.

`lstart` selects the cycle-0 CRATET crown pass. It matters for a keyword that set the
"DUB FLAG" (initre.f option 96 ARRAY(6) ⇒ crown.f `ICFLG(ISPC)=1`): crown.f statement 60 runs
`IF(LSTART .AND. ICFLG(ISPC).EQ.1) THEN CRNMLT(ISPC)=1.0; ICFLG(ISPC)=0` at the END of the
LSTART loop, so such an entry multiplies the INVENTORY DUB and is then reverted — unless its
activity had not yet fired at LSTART (a date after the start year), in which case there is no
later LSTART to reset it and it persists like any other entry.
"""
function active_crn_mult(c::Control, sp::Integer, year::Integer, dbh::Real; lstart::Bool = false)
    mult, dlow, dhi = crn_mult_band(c, sp, year; lstart = lstart)
    return (dlow <= dbh <= dhi) ? mult : 1f0
end

"""
    crn_mult_band(control, sp, year; lstart=false, def_dhi=99) -> (mult, dlow, dhi)

The per-species `CRNMLT(ISPC)` / `DLOW(ISPC)` / `DHI(ISPC)` triple every variant's `crown.f` reads.
The DATA defaults are identical in all of them (`CRNMLT=1.0`, `DLOW=0.0`, **`DHI=99.0`**, AK 999.0, `ICFLG=0`),
and the CRNMULT keyword overwrites them when its scheduled activity has fired — `crown.f` only
overwrites `DLOW`/`DHI` when the parameter is `> 0`, which is why a zero `d1` leaves the default.

Returned as a TRIPLE rather than a single multiplier because `crown.f` uses them differently: the
`CHG * CRNMLT` and `ICRI * CRNMLT` scalings are gated on the tree's DBH being inside `[DLOW, DHI]`,
but the two `ICRI < 10` floor bumps are gated on `CRNMLT(ISPC) .EQ. 1.0` itself — the raw
per-species value, whatever this tree's diameter is.

The four are SAVEd in `crown.f` and no stand sets them back: a stand starts with what the stand before it left (`crn_left`). In a landscape run the
stands take turns, and each CROWN call finds what the last call for any stand left (`PpeRun.crn`, `crn_keep!`); there only the cycle's own cards are applied here.
"""
crn_mult_band(c::Control, sp::Integer, year::Integer; lstart::Bool = false, def_dhi::Float32 = 99f0) =
    crn_state(c, sp, year, lstart, def_dhi)[1:3]
function crn_state(c::Control, sp::Integer, year::Integer, lstart::Bool, def_dhi::Float32)::Tuple{Float32,Float32,Float32,Bool}
    l = c.ev_x.ppe; left = l === nothing ? c.crn_left : l.P.crn::Vector{Tuple{Float32,Float32,Float32,Bool}}
    mult, dlow, dhi, icflg = isempty(left) ? (1f0, 0f0, def_dhi, false) : left[sp]
    isempty(c.multipliers) && !icflg && return (mult, dlow, dhi, icflg)
    anycrn = false
    @inbounds for m in c.multipliers
        (m.kind === :crn && sp_field_matches(c, m.species, sp)) && (anycrn = true; break)
    end
    anycrn || icflg || return (mult, dlow, dhi, icflg)
    # The activity schedule (opexpn.f/opcycl.f, as _mults_active_index): a date 1..MAXCYC is that cycle's
    # start year; a dated activity fires in the cycle holding its date (before IY(2) ⇒ cycle 1); a date ≤ 0 fires in
    # EVERY cycle, sequenced after that cycle's originals. Within a cycle: (date, input order) — OPSORT. crown.f's
    # OPFIND at the top of each CROWN call applies them to the persistent CRNMLT/DLOW/DHI/ICFLG (crown.f:150-171:
    # PRM(2) ≥ 0, PRM(3) > 0, PRM(4) > 0, PRM(5) > 0). Cycle 1's activities fire in the LSTART (CRATET) CROWN pass; at
    # the end of that pass statement 60 resets CRNMLT=1 / ICFLG=0 for a DUB-FLAG species, and cycle 1's own CROWN
    # finds nothing left to fire.
    qc = _mults_cycle(c, Int(year))
    qs = lstart ? (0:0) : l === nothing ? (0:qc) : qc == 0 && c.crn_lstart_pass ? (1:0) : (qc:qc)
    for q in qs
        !lstart && q in c.ev_x.crn_bare && continue                  # no live tree, no CRNMULT (ws/crown.f:174-189)
        # firings of cycle q in key order (date, every-cycle flag, k): repeated min-search (allocation-free, n small)
        last = (typemin(Int), -1, 0)
        while true
            best = (typemax(Int), 2, typemax(Int)); bk = 0
            @inbounds for (k, m) in enumerate(c.multipliers)
                (m.kind === :crn && sp_field_matches(c, m.species, sp)) || continue
                my = Int(m.year)
                key = if my <= 0
                    opexpn_due(c, 0, cycle_year_at(c, q), cycle_year_at(c, q + 1), q + 1) || continue
                    (cycle_year_at(c, q), 1, k)
                else
                    d = expn_date(c, my)
                    _mults_cycle(c, d) == q || continue
                    (d, 0, k)
                end
                (key > last && key < best) && (best = key; bk = k)
            end
            bk == 0 && break
            m = c.multipliers[bk]
            m.value >= 0f0 && (mult = m.value)
            m.d1 > 0f0 && (dlow = m.d1)
            m.d2 > 0f0 && (dhi = m.d2)
            m.oneshot && (icflg = true)
            last = best
        end
        # crown.f statement 60 after the LSTART pass — which CRATET runs only `IF(MISSCR)`; with no missing crown cycle 1's
        # activities fire in cycle 1's own (non-LSTART) CROWN and a DUB-FLAG multiplier simply persists. A species without
        # records then never gets there (`IF(I1 .EQ. 0) GO TO 70`): its multiplier persists too.
        (q == 0 && !lstart && icflg && c.crn_lstart_pass && _crn_at_start(c, sp)) && (mult = 1f0; icflg = false)
    end
    return (mult, dlow, dhi, icflg)
end
"Whether species `sp` had live records in CRATET's CROWN pass."
_crn_at_start(c::Control, sp::Integer) = sp <= length(c.crn_lstart_sp) && c.crn_lstart_sp[sp]
function crn_lstart_species!(s::StandState)
    v = s.control.crn_lstart_sp
    any(m -> m.kind === :crn, s.control.multipliers) || !isempty(s.control.crn_left) || s.control.ev_x.ppe !== nothing || return empty!(v)
    fill!(resize!(v, MAXSP), false)
    @inbounds for i in 1:s.trees.n
        s.trees.species[i] > 0 && (v[s.trees.species[i]] = true)
    end
    return v
end
"Landscape runs: what CROWN leaves for the next stand, after the inventory's call (`lstart`) or that of the cycle which starts in `year`."
function crn_keep!(P, s::StandState, year::Integer, lstart::Bool)
    c = s.control; (lstart && !c.crn_lstart_pass) && return
    (isempty(P.crn) && !any(m -> m.kind === :crn, c.multipliers)) && return
    x = [crn_state(c, sp, year, lstart, s.variant isa SoutheastAlaska ? 999f0 : 99f0) for sp in 1:MAXSP]
    P.crn = lstart ? [i && _crn_at_start(c, sp) ? (1f0, lo, hi, false) : (m, lo, hi, i) for (sp, (m, lo, hi, i)) in enumerate(x)] : x                       # crown.f statement 60
    return
end
"CRNMLT, DLOW, DHI and ICFLG of every species as the projection of `s` leaves them for the next stand of the run; empty: the DATA values."
function crn_left(s::StandState)
    c = s.control
    (c.cycle == 0 || !(any(m -> m.kind === :crn, c.multipliers) || any(x -> x[4], c.crn_left))) && return c.crn_left      # x[4]: a DUB FLAG still set, which this stand's first CROWN call may have used up
    y = cycle_year_at(c, max(Int(c.ncycle_eff), 1) - 1)
    return [crn_state(c, sp, y, false, s.variant isa SoutheastAlaska ? 999f0 : 99f0) for sp in 1:MAXSP]
end

"""
    apply_fix_scalers!(s, stash, kind, fint)

FIXDG/FIXHTG (grincr.f:451-525): a ONE-SHOT per-cycle scaler. In the cycle whose year
range [cyc_start, cyc_start+period) contains the keyword date, multiply DG (kind=:fixdg)
or HTG (:fixhtg) by `value` for every tree of the matching species (0 = all) whose DBH is
in [d1, d2). The tripled upper/lower records (stash dgU/dgL, htgU/htgL) get the same factor
(FVS scales DG(ITFN)/DG(ITFN+1)). Runs after all growth, before mortality (MORTS reads the
scaled DG). Multiple scalers firing the same cycle compound, in keyword order.
"""
# One-shot FIXDG/FIXHTG activity `m` fires this cycle: grincr.f:463/502 OPFIND (opcycl.f/opexpn.f bucketing — a cycle-
# number date is that cycle, a date before IY(2) is cycle 1, a date ≤ 0 every cycle; `act_due`).
@inline _fix_fires(s::StandState, m, kind::Symbol) = m.kind === kind && act_due(s, m.year)

# The PRM(1..4) a firing FIXDG/FIXHTG reads after its consumer-side limits: FIXDG (grincr.f:470-472) multiplier < 0 ⇒ 0,
# lower DBH < 0 ⇒ 0, upper ≤ 0 ⇒ 999; FIXHTG (grincr.f:509) only the multiplier < 0 ⇒ 0.
@inline function _fix_prm(m)
    v = max(m.value, 0f0)
    m.kind === :fixhtg && return (v, m.d1, m.d2)
    return (v, max(m.d1, 0f0), m.d2 <= 0f0 ? 999f0 : m.d2)
end

# grincr.f:451-525 record test for a firing FIXDG/FIXHTG activity: species (IFIX(PRM(1)): 0 = all, <0 = group) and
# PRM(3) <= DBH(I) < PRM(4), always on the PARENT record I (tripled copies ITFN/ITFN+1 follow their parent).
@inline function _fix_matches(s::StandState, m, i::Int)
    _, d1, d2 = _fix_prm(m)
    return sp_field_matches(s.control, m.species, s.trees.species[i]) && (d1 <= s.trees.dbh[i] < d2)
end

# The FIXDG/FIXHTG activities of `kind` firing this cycle in OPFIND order (OPSORT: date, then input order).
function _fix_order(s::StandState, kind::Symbol)
    ms = [m for m in s.control.multipliers if _fix_fires(s, m, kind)]
    length(ms) > 1 && sort!(ms; by = m -> act_year(s, m.year),
                            alg = Base.Sort.DEFAULT_STABLE)
    return ms
end

function apply_fix_scalers!(s::StandState, stash, kind::Symbol, fint::Float32)
    isempty(s.control.multipliers) && return s
    t = s.trees
    nlive = stash === nothing ? t.n : stash.nlive
    isdg = kind === :fixdg
    any(m -> _fix_fires(s, m, kind), s.control.multipliers) || return s
    @inbounds for m in _fix_order(s, kind)
        f = _fix_prm(m)[1]
        for i in 1:nlive
            _fix_matches(s, m, i) || continue
            if isdg
                t.diam_growth[i] *= f
                stash !== nothing && (stash.dgU[i] *= f; stash.dgL[i] *= f)
            else
                t.ht_growth[i] *= f
                stash !== nothing && (stash.htgU[i] *= f; stash.htgL[i] *= f)
            end
        end
    end
    return s
end

# SPGROUP (vbase/initre.f:4726): define a species group. The keyword-line field is the group
# name (optional → auto "GROUPnn"); the NEXT record lists the member species (alpha or numeric
# codes, space-separated, ALL/0/dups skipped, max 90, `&` continues). Groups
# are numbered in definition order and referenced from a species field by the negative index −N.
# Max 30 groups.
function kw_spgroup!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    c = s.control; kw = _a8(rec.name); eoff() = (errgro_fatal!(s, 2; irecnt = kr.record_count); nothing)
    if length(c.sp_groups) >= 30                                        # initre.f:12502-12503
        ke(s, 12502, kr.record_count, kw, _a10(rec.fields[1])); errgro!(s, 28)
        while true
            eof(kr.io) && return eoff()
            l = rstrip(read_raw_line!(kr)); ke(s, "(' SKIPPED RECORD=',A)", l)
            endswith(l, '&') || return
        end
    end
    nm = rec.present[1] ? uppercase(strip(rec.fields[1])) : "GROUP" * lpad(length(c.sp_groups) + 1, 2, '0')
    members = Int32[]
    fill!(rec.fields, " "^10); fill!(rec.values, 0f0)                    # KARD=' ', ARRAY=0: what a KEYDMP shows
    # initre.f option 125 (:12504-12530): each blank-delimited token is decoded by SPDECD(1) — an alpha code is matched
    # on its first two characters against the variant codes, a number is the species index, and a failed decode
    # (ISP = −999: unknown code, index > MAXSP), "ALL" and 0 are dropped, as are duplicates. A '&' anywhere goes on to the next
    # record and drops the token it touches. The 91st species takes the place of the 90th.
    more = true
    while more
        eof(kr.io) && return eoff()
        line = rstrip(read_raw_line!(kr)); amp = findfirst('&', line); more = amp !== nothing
        txt = more ? line[1:prevind(line, amp)] : line
        toks = split(uppercase(txt), ' '; keepempty = false)
        more && !isempty(txt) && !endswith(txt, ' ') && pop!(toks)
        for tok in toks
            rec.fields[1] = _a10(tok); tok = first(tok, 10)
            rec.values[1] = _looks_numeric(tok) ? something(_g10_read(tok), 0f0) : 0f0
            tok == "ALL" && continue
            is = spdecd(s, tok; kw = "SPGROUP")
            (is === nothing || is <= 0 || Int32(is) in members) && continue
            length(members) >= 90 ? (members[90] = Int32(is)) : push!(members, Int32(is))
        end
    end
    push!(c.sp_groups, members); push!(c.sp_group_names, String(nm))
    c.n_spgroups = Int32(length(c.sp_groups))
    ke(s, 12535, kw, -Int(c.n_spgroups), _a10(nm), length(members))
    ke(s, 12540, [(Int(k), _cnsp(s, k)) for k in members])
    return
end

"""
    sp_field_matches(control, isp, sp) -> Bool

Does species `sp` match a keyword species field `isp`? 0 = all species, >0 = that single
species, <0 = every member of SPGROUP group −isp. The one place the ISPCC<0 group branch lives.
"""
@inline function sp_field_matches(c::Control, isp::Integer, sp::Integer)
    isp == 0 && return true
    isp > 0 && return Int(isp) == Int(sp)
    g = -Int(isp)
    return g <= length(c.sp_groups) && (Int32(sp) in c.sp_groups[g])
end

# OPFIND for one activity store: the ScheduledActivity entries due this cycle (`act_due`: opcycl.f/opexpn.f bucketing),
# in OPSORT order — date (a cycle-number date as that cycle's start year), then input order.
function _cycle_acts(s::StandState, acts::Vector{ScheduledActivity})
    due = ScheduledActivity[a for a in acts if act_due(s, a.year)]
    # a date of 0 or less is copied into every cycle behind the dated cards (opexpn.f:70-100; live: FIXMORT 1 before FIXMORT 0)
    length(due) > 1 && sort!(due; by = a -> (act_year(s, a.year), a.year <= 0),
                             alg = Base.Sort.DEFAULT_STABLE)
    return due
end

# TREESZCP (initre.f option 123, vbase/initre.f:12300-12320): a per-species maximum tree size. Field 1 = species by
# SPDECD (0/blank/ALL = all, group code = SPGROUP members, undecodable ⇒ card dropped), 2 = cap DBH (SIZCAP[1], blank
# 999), 3 = mortality proportion for trees at the cap (SIZCAP[2], blank 1), 4 = DBH use code IDMFLG (SIZCAP[3], blank 0),
# 5 = height cap (SIZCAP[4], blank 999 — a 0 is a real cap). Proportion outside [0,1], negative DBH/height or a code
# outside [0,2] ⇒ KEYDMP + ERRGRO(.TRUE.,4), card ignored. Metric BC/ON fields arrive converted (_on_cm/_on_m). The cap
# then governs diameter growth (dgbnd), height growth (htgf: HT+HTG > SIZCAP(,4) ⇒ HTG = max(cap−HT, 0.1)) and a
# size-cap mortality floor (morts). No date field — the cap holds for the whole projection.
function kw_treeszcp!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present
    isp = _spdecd_field(s, rec, 1)
    isp === nothing && return                                   # :12295 ISPC=-999 ⇒ GOTO 10
    on = s.variant isa Ontario
    cap   = pr[2] ? Float32(v[2]) : on ? 999f0 * _ON_CMtoIN : 999f0
    mrate = pr[3] ? Float32(v[3]) : 1f0
    flag  = pr[4] ? Float32(v[4]) : 0f0
    htcap = pr[5] ? Float32(v[5]) : on ? 999f0 * _ON_MtoFT : 999f0
    if mrate < 0f0 || mrate > 1f0 || cap < 0f0 || htcap < 0f0 || flag < 0f0 || flag > 2f0
        kerr!(s, 4); return
    end
    sc = s.control.sp_size_cap
    rng = isp < 0 ? s.control.sp_groups[-isp] : isp == 0 ? (1:size(sc, 1)) : (isp:isp)
    @inbounds for sp in rng
        sc[sp, 1] = cap; sc[sp, 2] = mrate; sc[sp, 3] = flag; sc[sp, 4] = htcap
    end
    return
end

# FIXCW (initre.f option 3, :1300-1330): IDT=1 unless field 1 (IFIX); species by SPDECD(2) (undecodable ⇒ card dropped);
# blank multiplier ⇒ 1, blank lower DBH ⇒ 0, blank upper ⇒ 999; OPNEW(IDT, 90, 4, ARRAY(2..5)). Applied by CWIDTH (`_fixcw!`).
function kw_fixcw!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present
    isp = _spdecd_field(s, rec, 2)
    isp === nothing && return
    f(i, d) = (length(pr) >= i && pr[i]) ? Float32(v[i]) : d
    idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
    push!(s.control.acts.fixcw, ScheduledActivity(idt, Int32(90), (Float32(isp), f(3, 1f0), f(4, 0f0), f(5, _metric_variant(s.variant) ? 999f0 * _ON_CMtoIN : 999f0), 0f0, 0f0)))
    return
end

# PRUNE (initre.f option 108, :10600-10640): IDT=1 unless field 1 (IFIX); method ARRAY(2) ≤ 0 ⇒ 2, proportion ARRAY(4) ≤ 0
# ⇒ 0.5 (> 1 ⇒ 1), upper DBH ARRAY(7) ≤ 0 ⇒ 99; species by SPDECD(5) (undecodable ⇒ card dropped);
# OPNEW(IDT, 249, 6, ARRAY(2..7)). Done by CUTS (`_cuts_prune!`).
function kw_prune!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present
    f(i) = (length(pr) >= i && pr[i]) ? Float32(v[i]) : 0f0
    meth = f(2); meth <= 0f0 && (meth = 2f0)
    prop = f(4); prop <= 0f0 && (prop = 0.5f0); prop > 1f0 && (prop = 1f0)
    dhi = f(7); dhi <= 0f0 && (dhi = _metric_variant(s.variant) ? 99f0 * _ON_CMtoIN : 99f0)   # 99. ahead of the metric conversion
    v[2], v[4], v[7] = meth, prop, dhi                                   # ahead of SPDECD, whose KEYDMP shows them
    isp = _spdecd_field(s, rec, 5)
    isp === nothing && return
    idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
    push!(s.control.schedule, ScheduledActivity(idt, Int32(249), (meth, f(3), prop, Float32(isp), f(6), dhi)))
    return
end

# HTGSTOP (act 110) / TOPKILL (act 111) top-damage events (htgstp.f). initre.f options 37/38 (:4070-4110): IDT=1 unless
# field 1 (IFIX); species by SPDECD(2) (undecodable ⇒ card dropped); OPNEW(IDT, IACT, 6, ARRAY(2..7)) — species, HT1,
# HT2, PRB, AVEPRB, STDPBR — a blank field reads 0 (keyrdr.f ARRAY(I)=0.0), except HTGSTOP's AVEPRB (blank ⇒ 1.0).
function kw_htgstp!(s::StandState, rec::KeywordRecord, act::Integer)
    v = rec.values; pr = rec.present
    isp = _spdecd_field(s, rec, 2)
    isp === nothing && return
    f(i) = (length(pr) >= i && pr[i]) ? Float32(v[i]) : 0f0
    ave = (act == 110 && !(length(pr) >= 6 && pr[6])) ? 1f0 : f(6)
    idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
    push!(s.control.htgstp_events, ScheduledActivity(idt, Int32(act), (Float32(isp), f(3), f(4), f(5), ave, f(7))))
    return
end

# FIXMORT (activity 97, morts.f:781): a one-shot forced-mortality override. initre.f option 88 (:9000-9060): IDT=1 unless
# field 1 (IFIX); species by SPDECD(2) (undecodable ⇒ card dropped); blank rate ⇒ 0, blank lower DBH ⇒ 0, blank upper ⇒
# 999; the rate is clamped to [0,1] when the option (field 6) is < 3; OPNEW(IDT, 97, 6, ARRAY(2..7)) — NP = 6 (`aux`).
# morts.f:788-808 applies the consumer-side limits at firing (`_fixmort_prm`), the same for a PARMS-supplied PRMS.
function kw_fixmort!(s::StandState, rec::KeywordRecord)
    v = rec.values; pr = rec.present
    isp = _spdecd_field(s, rec, 2)
    isp === nothing && return
    f(i) = (length(pr) >= i && pr[i]) ? Float32(v[i]) : 0f0
    rate = f(3); opt = f(6)
    d2 = (length(pr) >= 5 && pr[5]) ? Float32(v[5]) : 999f0
    rate > 1f0 && opt < 3f0 && (rate = 1f0)
    rate < 0f0 && opt < 3f0 && (rate = 0f0)
    idt = pr[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)
    push!(s.control.fixmort_events, ScheduledActivity(idt, Int32(97), (Float32(isp), rate, f(4), d2, opt, f(7)), 6f0))
    return
end

# morts.f:788-808 (every variant's FIXMORT block): from the activity's raw PRM(1..6) and its parameter count NP — NP ≤ 4 ⇒
# rate > 1 ⇒ 1; lower DBH < 0 ⇒ 0; upper ≤ 0 ⇒ 999; NP > 4 ⇒ option PRM(5) < 3 clamps the rate to [0,1] and selects IP
# (1 replace, 2 add, 3 max, 4 multiply). Returns (isp, rate, d1, d2, ip, pflag).
function _fixmort_prm(ev::ScheduledActivity)
    p = ev.params; np = ev.aux
    rate = p[2]
    np <= 4f0 && rate > 1f0 && (rate = 1f0)
    d1 = p[3] < 0f0 ? 0f0 : p[3]
    d2 = p[4] <= 0f0 ? 999f0 : p[4]
    ip = 1
    if np > 4f0
        if p[5] < 3f0
            rate > 1f0 && (rate = 1f0)
            rate < 0f0 && (rate = 0f0)
        end
        ip = p[5] == 1f0 ? 2 : p[5] == 2f0 ? 3 : p[5] == 3f0 ? 4 : 1
    end
    return (unsafe_trunc(Int, p[1]), rate, d1, d2, ip, p[6])
end

# VOLUME (volkey.f:9915) — override the CUBIC merch standards for a species (0=all, <0=group).
# Keyword fields after the date: 2=species, 3=DBHMIN, 4=TOPD, 5=STMP, 6=FRMCLS, 7=METHC,
# 8=SCFMIND, 9=SCFTOPD, 10=SCFSTMP. FRMCLS (field 6) and METHC (field 7) are set at read time on Control; the event
# carries the merch standards: species + DBHMIN/TOPD/STMP/SCFMIND/SCFTOPD in params, SCFSTMP in aux.
# VOLUME / BFVOLUME are NOT scheduled (FVS 5d725206 "Staging #105": vbase/initre.f VOLUME ~1821-1830 / BFVOLUME
# ~1991-2000, base/volkey.f MYACTS now only 215/216). The card always changes the merch standards when it is read —
# `IF (LNOTBK(k)) DBHMIN(IS)=ARRAY(k)` etc., NON-BLANK fields only, every variant — and a date/cycle in field 1
# (`LNOTBK(1) .AND. ARRAY(1).NE.0.`) or placement between THEN and ENDIF (OPMODE) is ignored with the
# ERRGRO(.TRUE.,55) warning. (Before 5d725206 a DATED card was OPNEW-scheduled with its blanks filled from the
# standard in force at read time; that path, and jl's emulation of it, is gone.) Blank fields are carried as NaN
# (skipped by _set_merch_sp!). The cards are kept in `volume_specs`, apart from the activities, and apply from the inventory on
# (init_merch_standards!, apply_volume_overrides!).
_vol_date_given(rec::KeywordRecord) = length(rec.present) >= 1 && rec.present[1] && rec.values[1] != 0

function kw_volume!(s::StandState, rec::KeywordRecord; in_if::Bool = false)
    v = rec.values
    # Field 7 = METHC (cubic volume METHOD), set at keyword read (initre.f `IF (LNOTBK(7)) METHC(IS)=INT(ARRAY(7))`).
    # 5 ⇒ R9 DVEE (CS/LS/NE); 4 ⇒ BC no cubic; default 6 = NVEL. A deprecated method is first remapped to 6 (FVS48).
    m7 = _vol_method(s, rec, 48)
    # vbase/initre.f:1820-1822 (canada/bc/initre.f:4516-4518) SPDECD(2,IS,…): ALL/0 ⇒ every species, an alpha code ⇒ that
    # species, a negative / SPGROUP name ⇒ the group; IS = −999 ⇒ the card is dropped. jl took NINT(ARRAY(2)) — 0 for any
    # alpha code — so a `VOLUME … DF` card changed EVERY species (MEASURED FVSca_up DF/PP cards: InvReference sp 1 7/4.5/1).
    ispi = _spdecd_field(s, rec, 2)
    ispi === nothing && return
    isp = Float32(ispi)
    if length(rec.present) >= 7 && rec.present[7]
        _set_meth!(s.control.sp_methc, s.control, ispi, m7)
    end
    # initre.f:1842/1874/1925 `IF (LNOTBK(6)) FRMCLS(IS)=ARRAY(6)` — the form class the formcl.f routines read (frmcls_ifix)
    (length(rec.present) >= 6 && rec.present[6]) && _set_merch_sp!(s.control, s.control.sp_form_class, ispi, Float32(v[6]))
    (_vol_date_given(rec) || in_if) && errgro!(s, 55)        # initre.f VOLUME: date / IF placement ignored
    pres(i) = length(rec.present) >= i && rec.present[i]
    fld = (3, 4, 5, 8, 9, 10)
    f = ntuple(k -> pres(fld[k]) ? Float32(v[fld[k]]) : NaN32, 6)
    push!(s.control.volume_specs,
          ScheduledActivity(Int32(0), Int32(217), (isp, f[1], f[2], f[3], f[4], f[5]), f[6]))
    return
end

# vbase/initre.f:1800-1809 (VOLUME) / :1970-1980 (BFVOLUME): `SELECT CASE (INT(ARRAY(7))) CASE (1,2,3,4,7,8)
# ARRAY(7)=6; CALL ERRGRO(.TRUE.,48|47)` — the deprecated methods (the old TWIGS/OCFVOL/OBFVOL 8, …) become NVEL 6, so
# fvsvol.f OCFVOL/OBFVOL are unreachable from the base volumes. Tested on INT(ARRAY(7)) whether or not field 7 is blank
# (blank = 0 ⇒ no remap), BEFORE the FVS55 date check. BC (canada/bc/initre.f, METHC 4 = no cubic) and ON
# (metric/vbase/initre.f) have no such remap. MEASURED FVScs_up/FVSls_up/FVSne_up VOLUME/BFVOLUME …8: FVS48/FVS47.
function _vol_method(s::StandState, rec::KeywordRecord, ierr::Int)::Int32
    m = (length(rec.present) >= 7 && rec.present[7]) ? unsafe_trunc(Int32, rec.values[7]) : Int32(0)   # KEYRDR blank = 0
    if !(s.variant isa BritishColumbia || s.variant isa Ontario) && m in (1, 2, 3, 4, 7, 8)
        rpt_on(s) && ke(s, ierr == 48 ? 4532 : 4601, _a8(rec.name), m)
        errgro!(s, ierr)
        m = Int32(6); rec.values[7] = 6f0                           # ARRAY(7)=6: SPDECD's KEYDMP shows it
    end
    return m
end

# Set the cubic/board volume method per species from a VOLUME/BFVOLUME field-7 value (all=0 / species>0 / group<0),
# mirroring _set_merch_sp! (volume.jl) but for the Int32 sp_methc / sp_methb vectors.
@inline function _set_meth!(a::Vector{Int32}, c, isp::Integer, meth::Int32)
    if isp == 0
        @inbounds for j in 1:length(a); a[j] = meth; end
    elseif isp > 0
        isp <= length(a) && (a[isp] = meth)
    else
        g = -isp
        (1 <= g <= length(c.sp_groups)) || return
        @inbounds for sp in c.sp_groups[g]; a[sp] = meth; end
    end
    return
end

# BFVOLUME (volkey.f:9905) — override the BOARD-FOOT merch standards for a species.
# Fields after the date: 2=species, 3=BFMIND, 4=BFTOPD, 5=BFSTMP, 6=FRMCLS, 7=METHB. METHB (initre.f:2013/2034/2066
# `IF (LNOTBK(7)) METHB(IS)=INT(ARRAY(7))`) is set at keyword read, like VOLUME's METHC; it is read by the R9 driver
# (5 ⇒ DVEE board table, 9 ⇒ TVOL(10)). FRMCLS (field 6) is the form class the formcl.f routines read.
function kw_bfvolume!(s::StandState, rec::KeywordRecord; in_if::Bool = false)
    v = rec.values
    m7 = _vol_method(s, rec, 47)
    ispi = _spdecd_field(s, rec, 2)               # SPDECD (as VOLUME); −999 ⇒ the card is dropped
    ispi === nothing && return
    isp = Float32(ispi)
    if length(rec.present) >= 7 && rec.present[7]
        _set_meth!(s.control.sp_methb, s.control, ispi, m7)
    end
    # initre.f:2012/2033/2065 `IF (LNOTBK(6)) FRMCLS(IS)=ARRAY(6)` (the same FRMCLS as VOLUME's field 6)
    (length(rec.present) >= 6 && rec.present[6]) && _set_merch_sp!(s.control, s.control.sp_form_class, ispi, Float32(v[6]))
    (_vol_date_given(rec) || in_if) && errgro!(s, 55)        # initre.f BFVOLUME: date / IF placement ignored
    pres(i) = length(rec.present) >= i && rec.present[i]
    f = ntuple(k -> pres(k + 2) ? Float32(v[k + 2]) : NaN32, 3)
    push!(s.control.volume_specs,
          ScheduledActivity(Int32(0), Int32(218), (isp, f[1], f[2], f[3], 0f0, 0f0), 0f0))
    return
end

# Load a per-species defect curve (CFDEFT or BFDEFT rows, sdefet.f:151): the five values at DBH
# 5/10/15/20/25" go to rows 2..6, the 25" value extends flat to rows 7,8,9 (DBH 30/35/40"); row 1
# (DBH 0") stays 0. `isp` selects 0=all / +species / −SPGROUP.
function _set_defect!(c, dmat::Matrix{Float32}, isp::Integer, vals::NTuple{5,Float32}, on::NTuple{5,Bool} = (true, true, true, true, true))
    setone(sp) = @inbounds begin
        for k in 1:4; on[k] && (dmat[k + 1, sp] = vals[k]); end
        on[5] && (dmat[6, sp] = vals[5]; dmat[7, sp] = vals[5]; dmat[8, sp] = vals[5]; dmat[9, sp] = vals[5])
    end
    if isp == 0
        for sp in 1:size(dmat, 2); setone(sp); end
    elseif isp > 0
        isp <= size(dmat, 2) && setone(isp)
    else
        g = -isp
        (1 <= g <= length(c.sp_groups)) || return
        for sp in c.sp_groups[g]; setone(sp); end
    end
    return
end

_defect_vals(v) = (Float32(v[3]), Float32(v[4]), Float32(v[5]), Float32(v[6]), Float32(v[7]))

# sdefet.f:60-82 — the MCDEFECT/BFDEFECT card's 5 defect values sit at DBH 5/10/15/20/25". FVS builds the
# defect curve from the NON-BLANK fields (prepended with the point (0",0%)), then FILLS each BLANK field via
# ALGSLP (clamp/interp of the non-blanks) — e.g. a blank 25" field clamps to the last non-blank value, NOT 0.
# jl previously took the raw field (blank→0), so a big tree (DBH≥ the last non-blank class) got ~0% board defect
# vs FVS's clamped value ⇒ CS/LS bfdefect diverged at the 2040 large trees (NE's stand never reaches those
# classes, so it stayed bit-exact). `rec.present[I]` is FVS's LNOTBK(I). Returns the FILLED 5-tuple.
function _fill_defect_vals(rec)
    xs = Float32[0f0]; ys = Float32[0f0]           # curve always starts at (0",0%) (sdefet.f XX(1)=0,YY(1)=0)
    @inbounds for I in 3:7
        rec.present[I] && (push!(xs, 5f0 * (I - 2)); push!(ys, Float32(rec.values[I])))
    end
    n = length(xs)
    _alg(d) = d < xs[1] ? ys[1] : d >= xs[n] ? ys[n] : begin   # ALGSLP (algslp.f): clamp at ends, else interp
        v = ys[n]
        for i in 1:n-1
            if d < xs[i+1]; v = ys[i] + (ys[i+1] - ys[i]) / (xs[i+1] - xs[i]) * (d - xs[i]); break; end
        end
        v
    end
    return ntuple(k -> (I = k + 2; rec.present[I] ? Float32(rec.values[I]) : _alg(5f0 * (I - 2))), 5)
end

# MCDEFECT (sdefet.f, IACTK 215) — per-species CUBIC defect curve (CFDEFT). Fields: 1=date,
# 2=species, 3..7 = defect fractions at DBH 5/10/15/20/25". sdefet.f:84-120: a DATED card is
# scheduled (OPNEW) to take effect at that cycle; an UNDATED card changes the terms now.
# `_sched_defect!` shares that gate with BFDEFECT (IACTK 216).
function _sched_defect!(s::StandState, rec::KeywordRecord, icflag::Int32, immediate_mat)
    vals = _fill_defect_vals(rec)                       # blank fields ALGSLP-filled (sdefet.f), not 0
    # sdefet.f:56 SPDECD(2,IS,…) — an alpha species code is that species (NINT(ARRAY(2)) made it 0 = ALL); −999 ⇒ dropped
    ispd = _spdecd_field(s, rec, 2)
    ispd === nothing && return
    isp = ispd
    sched = (rec.present[1] && Float32(rec.values[1]) > 0f0) || s.control.lopevn
    if sched && !any(view(rec.present, 3:7)); kerr!(s, 4); return; end          # sdefet.f: no defect term on the card
    # initre.f MCDEFECT/BFDEFECT (FVS 5d725206): between a THEN and its ENDIF (OPMODE LOPEVN) the card is OPNEW-scheduled even
    # when undated — an activity of the event (field 1 = its delay), applied by VOLKEY in the cycle the event fires.
    # initre.f:1526, :1657: a blank date or a date of 0 or less changes the terms now; only a date above 0 schedules them.
    if (rec.present[1] && Float32(rec.values[1]) > 0f0) || s.control.lopevn     # (sdefet.f:87-90 OPNEW, IDT = 1 / IFIX)
        push!(s.control.volume_events,
              ScheduledActivity(rec.present[1] ? unsafe_trunc(Int32, Float32(rec.values[1])) : Int32(1), icflag,
                  (Float32(isp), vals[1], vals[2], vals[3], vals[4], vals[5]), 0f0))
    else                                               # the card's non-blank fields only (initre.f:1539-1598)
        _set_defect!(s.control, immediate_mat, isp, ntuple(k -> Float32(rec.values[k + 2]), 5),
                     ntuple(k -> rec.present[k + 2]::Bool, 5))
    end
end
kw_mcdefect!(s::StandState, rec::KeywordRecord) = _sched_defect!(s, rec, Int32(215), s.control.sp_cf_defect)
# BFDEFECT (sdefet.f, IACTK 216) — per-species BOARD-FOOT defect curve (BFDEFT); reduces board
# feet AND sawtimber cubic by IBDF% in the volume path.
kw_bfdefect!(s::StandState, rec::KeywordRecord) = _sched_defect!(s, rec, Int32(216), s.control.sp_bf_defect)

# Set the log-linear form-model coefficients B0/B1 (CFLA/BFLA) for a species (sdefln.f): field 1 =
# species (alpha/FIA/−group), field 2 = B0 (intercept), field 3 = B1 (slope). `b0`/`b1` are the
# target per-species arrays. Only present fields are written (LNOTBK), preserving the 0/1 defaults.
function _set_form!(s::StandState, b0::Vector{Float32}, b1::Vector{Float32}, rec::KeywordRecord)
    isp = _spdecd_field(s, rec, 1); isp === nothing && return       # SPDECD −999 ⇒ the card is dropped
    has0 = rec.present[2]; has1 = rec.present[3]
    v0 = Float32(rec.values[2]); v1 = Float32(rec.values[3])
    setone(sp) = @inbounds begin
        (1 <= sp <= length(b0)) || return
        has0 && (b0[sp] = v0); has1 && (b1[sp] = v1)
    end
    _each_spdecd(setone, s, isp)
    return
end

# FERTILIZE (ffin.f) — schedule a fertilizer application. Fields: 1=date, 2=N (forced to 200, the
# only representable amount), 3=P / 4=K (ignored), 5=efficacy multiplier (default 1). Only the
# efficacy feeds the response (FFERT), so we carry just that (activity 260, params[1]=efficacy).
function kw_fertiliz!(s::StandState, rec::KeywordRecord)
    v = rec.values
    yr = rec.present[1] ? unsafe_trunc(Int32, Float32(v[1])) : Int32(1)   # ffin.f:21-22 IDT
    eff = rec.present[5] ? Float32(v[5]) : 1f0
    push!(s.control.fertilize_events,
          ScheduledActivity(Int32(yr), Int32(260), (eff, 0f0, 0f0, 0f0, 0f0, 0f0)))
    return
end

# MCFDLN (sdefln.f, option 39) — set the CUBIC form-model coefficients CFLA0/CFLA1 (activates the
# log-linear merch-cubic form/defect correction in the volume path).
kw_mcfdln!(s::StandState, rec::KeywordRecord) =
    _set_form!(s, s.control.sp_cf_form0, s.control.sp_cf_form1, rec)

# BFFDLN (sdefln.f, option 40) — set the BOARD-FOOT form-model coefficients BFLA0/BFLA1.
kw_bffdln!(s::StandState, rec::KeywordRecord) =
    _set_form!(s, s.control.sp_bf_form0, s.control.sp_bf_form1, rec)

# VOLEQNUM (vbase/initre.f:4890-5413, option 130): field 1 = species (code, group, blank / 0 / ALL = every species), field 2 =
# the cubic NVEL equation number (VEQNNC), field 3 = the board one (VEQNNB); a blank field leaves its equation alone. The
# equations are checked against VOLEQDEF's list of ONE region, which depends on whether KODFOR is set yet when the card is
# read (grinit.f KODFOR=0; STDINFO or the database sets it), so the card is recorded here and resolved once the default
# equations exist (apply_voleqnum_overrides!).
function kw_voleqnum!(s::StandState, rec::KeywordRecord)
    is = _spdecd_field(s, rec, 1)
    is === nothing && return                                    # initre.f:5010 IS = -999
    fld(k) = length(rec.fields) >= k ? String(rstrip(rec.fields[k])) : ""
    cf = fld(2); bf = fld(3)
    isempty(cf) && isempty(bf) && return
    sps = if is < 0
        -is <= length(s.control.sp_groups) || return
        Int32[sp for sp in s.control.sp_groups[-is]]
    elseif is == 0
        collect(Int32(1):Int32(nspecies(s.variant)))
    else
        Int32[is]
    end
    push!(s.control.voleqnum_cards, (sps, cf, bf, s.plot.user_forest_code > 0))
    return
end

"""
    apply_voleqnum_overrides!(s)

Resolve the VOLEQNUM cards in read order into `voleq_cf` / `voleq_bf` (after VOLEQDEF has set the defaults). A number VOLEQDEF
does not list for the region blanks the equation (initre.f:5060-5067), so sitset.f's default comes back even if an earlier card
had set it. SN's kernels read the equations from `species.vol_eq` / `sp_bf_vol_eq`; every other variant keeps its defaults there
and takes a species with an override off its default path (nvel_natcrs.jl, r9clark_vol.jl).
"""
function apply_voleqnum_overrides!(s::StandState)
    c = s.control
    s.variant isa BritishColumbia && return s
    m10 = !(s.variant isa Ontario) && !c.fia_nvb && any(sp -> c.sp_methc[sp] == 10, 1:nspecies(s.variant))
    isempty(c.voleqnum_cards) && !m10 && return s
    n = nspecies(s.variant)
    c.voleq_cf = fill("", n); c.voleq_bf = fill("", n)
    for (sps, cf, bf, known) in c.voleqnum_cards
        ir = known ? voleqnum_region(s) : _voleqnum_default_region(s.variant)
        for (eq, dest) in ((cf, c.voleq_cf), (bf, c.voleq_bf))
            isempty(eq) && continue
            ok, ir = voleqnum_check(s.variant, ir, eq, known)
            for sp in sps
                1 <= sp <= n && (dest[sp] = ok ? eq : "")
            end
        end
    end
    # sitset.f, VOLUME METHC 10: VEQNNC = NVBEQDEF, over a VOLEQNUM equation too except where the build asks for a blank one
    # (ak/sitset.f:318, bm:281, ca:268, ci:201, ls:419).
    if m10
        v = s.variant
        keep = v isa SoutheastAlaska || v isa BlueMountains || v isa CentralCalifornia || v isa CentralIdaho || v isa LakeStates
        for sp in 1:n
            (c.sp_methc[sp] == 10 && !(keep && !isempty(c.voleq_cf[sp]))) || continue
            c.voleq_cf[sp] = nvbeqdef(s, _nvbeq_fia(s, sp))
        end
    end
    if s.variant isa Southern
        for sp in 1:n
            isempty(c.voleq_cf[sp]) || (s.species.vol_eq[sp] = c.voleq_cf[sp])
            isempty(c.voleq_bf[sp]) || (c.sp_bf_vol_eq[sp] = c.voleq_bf[sp])
        end
    end
    return s
end

"""
    apply_fixmort!(s, killed, n, fint)

FIXMORT (morts.f:781-1042): a one-shot forced-mortality override applied AFTER the BA-check, the
last word on `killed[]`. In the cycle whose range holds the event date, for each of the `n`
original records of the matching species (0 = all) with d1≤DBH<d2, override the kill by the IP
option (1 replace P·rate / 2 add / 3 max / 4 multiply). PRM(6) requests *concentration* of that
mortality (morts.f:838): KBIG by size (10 bottom-up, 20 top-down), KPOINT onto points (1), or both
(11/21). Concentration pools the window's kill into XMORE and re-imposes it whole-record at a time
in the chosen order (size-ranked / point-by-point / size-within-point) until XMORE is spent.
"""
function apply_fixmort!(s::StandState, killed::AbstractVector{Float32}, n::Int, fint::Float32)
    isempty(s.control.fixmort_events) && return
    t = s.trees
    iptinv = max(1, Int(s.plot.points_inv))
    acts = _cycle_acts(s, s.control.fixmort_events)         # OPFIND(1,MYACTS(2)) order: (date, input order)
    D = dbg(s, "MORTS"); itodo = 0; z = s.variant isa Union{BritishColumbia,Ontario} ? " " : ""       # canada/: a blank more
    if D && !isempty(acts)                                  # ITODO: not set yet; 0 in most programs, live bc prints 32765
        rptl(s, z * "FIXMORT PROCESSING, ITODO= ", 0); (_mrep(s).dbstk::DbStack).itodo[] = length(acts) + 1
    end
    # ak/morts.f:448-487: the loop over the cards ends before the kill, so only the last card of the cycle counts
    s.variant isa SoutheastAlaska && length(acts) > 1 && (itodo = length(acts) - 1; acts = acts[end:end])
    for ev in acts
        itodo += 1
        isp, rate, d1, d2, ip, pflag = _fixmort_prm(ev)
        kbig   = (pflag == 10f0 || pflag == 11f0) ? 1 : (pflag == 20f0 || pflag == 21f0) ? 2 : 0
        kpoint = (pflag == 1f0 || pflag == 11f0 || pflag == 21f0) ? 1 : 0
        inwin(i) = (d1 <= t.dbh[i] < d2) && sp_field_matches(s.control, isp, t.species[i])
        # Concentrate only if KBIG, or KPOINT on a real multi-point inventory (morts.f:845).
        if kbig == 0 && !(kpoint == 1 && iptinv > 1)
            # NORMAL per-tree override (morts.f:1017): set the kill in place per the IP mode.
            @inbounds for i in 1:n
                inwin(i) || continue
                p = t.tpa[i]
                if ip == 1
                    killed[i] = p * rate
                elseif ip == 2
                    killed[i] += max(0f0, p - killed[i]) * rate
                elseif ip == 3
                    killed[i] = max(killed[i], p * rate)
                else
                    killed[i] = min(p, killed[i] * rate)
                end
            end
            D && !(s.variant isa SoutheastAlaska) && rptl(s, z * "ITODO,WK2= ", itodo, killed[1:n]...)
            continue
        end
        # --- concentration: pool the window's mortality into XMORE per the IP (morts.f:847-883) ---
        xmore = 0f0
        @inbounds for i in 1:n
            inwin(i) || continue
            p = t.tpa[i]
            if ip == 1
                xmore += p * rate; killed[i] = 0f0
            elseif ip == 2
                xmore += max(0f0, p - killed[i]) * rate
            elseif ip == 3
                tmp = max(killed[i], p * rate); tmp > killed[i] && (xmore = xmore + tmp - killed[i])
            else
                xmore += killed[i] * rate; killed[i] = 0f0
            end
        end
        # Size rank (only read when KBIG): WORK3 = ∓(DBH+DG/BRATIO), RDPSRT(.FALSE.) from IND1 (morts.f:879-889)
        # — KBIG=1 negates so the smallest grown trees sort first (bottom up), =2 largest first.
        local ord::Vector{Int32}
        if kbig >= 1 || D
            sgn = kbig == 1 ? -1f0 : 1f0
            key = Float32[sgn * (t.dbh[i] + t.diam_growth[i] / variant_bratio(s, t.species[i], t.dbh[i], t.height[i])) for i in 1:n]
            ord = Int32[i for i in _ind1_order(s)]; _rdpsrt!(key, ord; lseq = false)
        end
        if D
            rptl(s, z * "KPOINT,KBIG,ITRN,XMORE= ", kpoint, kbig, n, xmore)
            rptl(s, z * "DBH= ", t.dbh[1:n]...); rptl(s, z * "IWORK1= ", ord...); rptl(s, z * "WK2= ", killed[1:n]...)
        end
        # Kill whole records in the chosen traversal order until CREDIT reaches XMORE (last partial).
        credit = 0f0
        # returns true once XMORE is fully consumed (stop)
        take!(ix) = begin
            inwin(ix) || return false
            tmp = credit + t.tpa[ix] - killed[ix]                   # from left to right (morts.f:918-925)
            if tmp <= xmore || abs(tmp - xmore) < 0.0001f0
                credit = tmp; killed[ix] = t.tpa[ix]; false
            else
                killed[ix] = killed[ix] + xmore - credit; credit = xmore; true
            end
        end
        if kpoint == 0                       # SIZE only (morts.f:901)
            for ix in ord; take!(Int(ix)) && break; end
        elseif kbig == 0                     # POINTS only (morts.f:937): point order, record order
            stop = false
            for j in 1:iptinv
                @inbounds for i in 1:n
                    t.plot_id[i] == j || continue
                    take!(i) && (stop = true; break)
                end
                stop && break
            end
        else                                 # SIZE within POINT (morts.f:978): points have priority
            stop = false
            for j in 1:iptinv
                for ix in ord
                    @inbounds (t.plot_id[ix] == j) || continue
                    take!(Int(ix)) && (stop = true; break)
                end
                stop && break
            end
        end
        D && !(s.variant isa SoutheastAlaska) && rptl(s, z * "ITODO,WK2= ", itodo, killed[1:n]...)
    end
    return
end

"""
    htgstp!(s; fint)

HTGSTOP / TOPKILL top-damage events (htgstp.f). Runs once per cycle, after TRIPLE/MORTS and
before UPDATE applies the increments (gradd.f:158). For each event firing this cycle (one-shot,
matched by date), damage the trees of its species whose height is in (HT1, HT2]:
  * act 110 (HTGSTOP): scale the height increment HTG by PKIL∈[0,1].
  * act 111 (TOPKILL): reduce height to H·(1−PKIL) (PKIL≤0.8); for a tall (H≥25, D≥6) tree
    whose Behre top diameter ≥4 set NORMHT/ITRUNC (permanent broken top); cut the crown ratio.
PKIL = BACHLO(AVEPRB, STDPBR) — deterministic (= AVEPRB, no RNG) when STDPBR≤0; a RANN escape
draw skips a tree when PRB<1. Records are visited in species-sorted (IND1) order so the RNG
stream matches FVS when the event is stochastic.
"""
function htgstp!(s::StandState; fint::Float32 = 5f0)
    isempty(s.control.htgstp_events) && return s
    t = s.trees
    species_sort!(s)
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    held = s.fire === nothing ? Int32[] : s.fire.crown_bypass
    for ev in _cycle_acts(s, s.control.htgstp_events)       # OPFIND(2,MYACT) order: (date, input order)
        isp = unsafe_trunc(Int, ev.params[1]); ht1 = ev.params[2]; ht2 = ev.params[3]
        prb = ev.params[4]; aveprb = ev.params[5]; stdpbr = ev.params[6]
        act = ev.icflag
        sp1 = isp <= 0 ? 1 : isp; sp2 = isp <= 0 ? MAXSP : isp
        @inbounds for sp in sp1:sp2
            # isp<0 (SPGROUP group) loops all species but keeps only members.
            (isp < 0 && !sp_field_matches(s.control, isp, sp)) && continue
            i1 = isct[sp, 1]; i1 == 0 && continue
            i2 = isct[sp, 2]
            for k in i1:i2
                i = ind1[k]
                h = t.height[i]
                (h <= ht1 || h > ht2) && continue
                if prb <= 0.99999f0
                    rann!(s.rng) > prb && continue
                end
                pkil = bachlo(s.rng, aveprb, stdpbr)
                pkil <= 0f0 && continue
                if act == 110
                    pkil > 1f0 && (pkil = 1f0)
                    t.ht_growth[i] *= pkil
                    t.birth_age[i] = 0f0                    # htgstp.f:110-112 `HTG(I)=HTG(I)*PKIL; ABIRTH(I)=0.0` (the tree's age restarts)
                else
                    pkil > 0.8f0 && (pkil = 0.8f0)
                    topk = h * pkil; toph = h - topk
                    itrc2 = floor(Int32, toph * 100f0 + 0.5f0)
                    if t.trunc[i] > 0                       # already topkilled: lower the truncation
                        t.trunc[i] > itrc2 && (t.trunc[i] = itrc2)
                        t.height[i] = toph
                        continue
                    end
                    brk = variant_bratio(s, sp, t.dbh[i], h)                    # htgstp.f:80 BRATIO(IS,DBH(I),H)
                    d = t.dbh[i] * brk
                    if !(h < 25f0 || d < 6f0)              # tall enough to maybe break permanently
                        af = t.cuft_vol[i] / (0.00545415f0 * d * d * h)
                        af = 0.44244f0 - (0.99167f0 / af) - 1.43237f0 * flog(af) +
                             1.68581f0 * sqrt(af) - 0.13611f0 * af * af
                        dtk = topk / h
                        dtk = (dtk / (af * dtk + (1f0 - af))) * d
                        if dtk >= 4f0                       # permanent broken top
                            t.trunc[i] = itrc2
                            t.norm_ht[i] = floor(Int32, h * 100f0 + 0.5f0)
                            t.mort_code[i] = Int32(3)       # htgstp.f:140 IMC(I)=3 — permanently topkilled
                        end
                    end
                    t.height[i] = toph
                    iod = t.crown_pct[i]                    # crown reduction (skip if bug-adjusted <0)
                    if iod >= 0 && !(i <= length(held) && held[i] > 0)      # ICR is negative after a fire that shortened the crown too (fmkill.f:94)
                        cn = (Float32(iod) / 100f0) * h - h + toph
                        new = floor(Int32, cn / toph * 100f0 + 0.5f0)
                        new < 5 && (new = Int32(5))
                        t.crown_pct[i] = -new
                        t.mort_code[i] == 1 && (t.mort_code[i] = Int32(2))   # htgstp.f:178 damaged trees get IMC>1 (cut priority)
                    end
                end
            end
        end
    end
    return s
end

"""
    active_multiplier(control, kind, sp, year) -> Float32

The MULTS multiplier (base/mults.f) in effect for species `sp` in the cycle containing `year`: XMULT persists in COMMON
(grinit.f: 1.0) and every cycle MULTS applies, in OPFIND order, the activities scheduled for THAT cycle, each one
overwriting the multiplier of its species (0 = all, −g = SPGROUP g members, mults.f:46-63). The schedule is FVS's
(opexpn.f/opcycl.f): a date 1..MAXCYC is that cycle's start year (IY(IDT)); a dated activity runs in the cycle whose
[IY(I), IY(I+1)) holds the date (a date before IY(2) ⇒ cycle 1); a date ≤ 0 repeats in EVERY cycle, dated at the cycle
start but sequenced after every original activity (opexpn.f:93-100). Within a cycle activities run by (date, input
order) — OPSORT(IDATE, ISEQ). Returns 1.0 when none applies (the common case — short-circuited).
"""
function active_multiplier(c::Control, kind::Symbol, sp::Integer, year::Integer)
    c.ev_x.api_mult === nothing || return _api_multiplier(c, kind, :value, sp, _mults_cycle(c, Int(year)), 1f0)      # src/api
    isempty(c.multipliers) && return 1f0
    k = _mults_active_index(c, kind, sp, year)
    if (kind === :htg || kind === :bai) && _mort_group_card(c)     # an earlier cycle's MORTS may have overwritten XHMULT / XDMULT
        qc = _mults_cycle(c, Int(year))
        v, cyc = _multcm_mort(c, kind === :bai ? 1 : 2, sp, qc - 1, 1f0)
        cyc >= 0 && (k == 0 || cyc >= _mults_key(c, Int(c.multipliers[k].year), k, qc)[1]) && return v
    end
    return k == 0 ? 1f0 : c.multipliers[k].value
end
const _NOT_DUE = (-1, typemin(Int), 0, 0)
# When card `k`, dated `my`, was applied last as seen from the 0-based cycle `qc`: (cycle, date, every-cycle copy, input order);
# `_NOT_DUE` if not yet.
function _mults_key(c::Control, my::Int, k::Int, qc::Int)::NTuple{4,Int}
    if my <= 0                                                              # every-cycle copy (opexpn.f:93-100)
        isempty(c.iy_expn) && return (qc, cycle_year_at(c, qc), 1, k)
        d = 0; for i in 1:Int(c.iy_expn[end]); c.iy_expn[i] < cycle_year_at(c, qc + 1) && (d = Int(c.iy_expn[i])); end
        return (_mults_cycle(c, d), d, 1, k)
    end
    d = expn_date(c, my)
    ac = _mults_cycle(c, d)
    return ac > qc ? _NOT_DUE : (ac, d, 0, k)
end
# Index into `c.multipliers` of the card of `kind` whose value species `sp` holds in the cycle containing `year`
# (the last one applied by the opexpn/opcycl/OPSORT schedule described above), 0 when none has applied.
function _mults_active_index(c::Control, kind::Symbol, sp::Integer, year::Integer; groups::Bool = true)
    qc = _mults_cycle(c, Int(year))
    idx = 0; best = _NOT_DUE
    @inbounds for (k, m) in enumerate(c.multipliers)
        (m.kind === kind && (groups || m.species >= 0) && sp_field_matches(c, m.species, sp)) || continue
        key = _mults_key(c, Int(m.year), k, qc)
        key > best && (idx = k; best = key)
    end
    return idx
end
# 0-based cycle whose [IY(I), IY(I+1)) holds `yr` (opcycl.f); a year before IY(2) is cycle 0, one at/after the last
# boundary IY(NCYC+1) is NCYC (never run).
function _mults_cycle(c::Control, yr::Int)
    n = max(Int(c.ncycle_eff), Int(c.ncycle), 1)
    k = 0
    while k < n && yr >= cycle_year_at(c, k + 1)
        k += 1
    end
    return k
end

# THINQFA (option 141, ICFLAG 17): Q-factor diameter-distribution thin — a TWO-record
# keyword (initre.f:5981). Line 1: [year, loDBH, hiDBH, species, Qfactor, classWidth,
# target]; line 2: a single integer for the target units (≤0 BA, ==1 TPA, >1 SDI → 0/1/2).
# Defaults (initre): loDBH=0, hiDBH=24, Q=1.4, classWidth=2. qfatar → activity aux slot.
function kw_thinqfa!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    v = rec.values; pr = rec.present
    yr     = pr[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)           # initre.f option 141: IDT=1 unless field 1
    # SPDECD(4) (initre.f:14100ff) — alpha code, index, SPGROUP name or −group. ISP=−999 ⇒ GOTO 10 BEFORE the
    # supplemental record is read (that record is then read as the next keyword). Reading field 4 as a number
    # (the old code) made an alpha species 0 = ALL species.
    isp    = _spdecd_field(s, rec, 4)
    isp === nothing && return
    valmin = pr[2] ? Float32(v[2]) : 0f0
    valmax = pr[3] ? Float32(v[3]) : 24f0
    spec   = Float32(isp)
    qfac   = pr[5] ? Float32(v[5]) : 1.4f0
    diacw  = pr[6] ? Float32(v[6]) : 2f0
    tarqfa = pr[7] ? Float32(v[7]) : 0f0
    iset   = something(tryparse(Int, first(read_raw_line!(kr), 1)), 0)   # 2nd record: READ(IREAD,'(I1)') ISETQFA — column 1 only
    qfatar = iset <= 0 ? 0f0 : (iset <= 1 ? 1f0 : 2f0)
    # metric/vbase/initre.f THINQFA (canada/bc/initre.f passes field 7 as it is): the target's unit follows the 2nd record — BA ×M2pHAtoFT2pACR, TPA /HAtoACR, SDI /ACRtoHA
    if s.variant isa Ontario && pr[7]
        tarqfa = iset <= 0 ? tarqfa * _ON_M2pHA : (iset <= 1 ? tarqfa / _ON_HAtoACR : tarqfa / 0.4046945f0)
    end
    push!(s.control.schedule,
          ScheduledActivity(Int32(yr), Int32(17), (valmin, valmax, spec, qfac, diacw, tarqfa), qfatar))
    rpt_on(s) && _echo_thinqfa(s, rec, isp, (valmin, valmax, spec, qfac, diacw, tarqfa, qfatar))
    return
end

# OPTION — ESTAB…END establishment packet (esin.f). ESTAB opens the packet (field 1 =
# date of disturbance); subsequent PLANT(430)/NATURAL(431) cards each schedule a regen
# activity (year, species, TPA, %survival, age, height, shade); END closes it. Other
# establishment keywords have their own handlers below. At END a
# TALLY(427) trigger is scheduled at the disturbance date and IDSDAT→-9999 (esin.f:100-117).
# OPTION — CLIMATE…END Climate-FVS block (clin.f). Sub-keywords: CLIMDATA (scenario + `*`/file +
# CSV records → the climate attribute matrix), GROWMULT/MORTMULT/MXDENMLT/AUTOESTB/CLIMREPT/SETATTR.
# W2: parse the inline CLIMDATA and populate `s.climate` (LCLIMATE = NATTRS>0 && NYEARS>0), plus the MORTMULT / AUTOESTB /
# GROWMULT / MXDENMLT cards (clin.f:340-522): field 1 blank ⇒ the values go to COMMON at once, only the given ones; field 1
# given (a year or a cycle number) ⇒ an activity with every value, a blank one as KEYRDR reads it (0; AUTOESTB and MXDENMLT:
# the value in force); PARMS ⇒ OPNEWC. Reads the CLIMDATA
# data rows RAW (clin.f reads them via READ(A); the keyword reader would mis-decode the `*` inline marker).
function kw_climate!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    nplt = strip(s.plot.stand_id)
    invyr = length(s.control.cycle_year) >= 1 ? Int(s.control.cycle_year[1]) : 0
    linked = climate_extension_linked(s.variant)
    cl = s.climate === nothing ? ClimateState(s.variant, invyr) : s.climate::ClimateState
    cdata::Union{ClimateData,Nothing} = cl.active ? cl.data : nothing
    code_of = Dict("MORTMULT" => 2801, "AUTOESTB" => 2802, "GROWMULT" => 2803, "MXDENMLT" => 2804)
    while true
        r = read_keyword!(kr)
        blk_stop!(s, kr, r) && continue
        r.status == KW_EOF && break
        k = strip(r.name)
        isempty(k) && continue
        if k == "END"
            xe(s, :clin, cdata === nothing ? 106 : 105, r.name)      # clin.f:91-98
            break
        elseif k == "CLIMDATA"
            cdata = nothing                              # clin.f:109-111 NATTRS=0, NYEARS=0
            climname = strip(readline(kr.io))          # scenario name (e.g. CGCM3_A2), raw
            fline    = strip(readline(kr.io))           # `*` (inline) or a CSV filename, raw
            kr.record_count += 2                        # clin.f:113/116 IRECNT
            xe(s, :clin, 210, r.name, climname, nplt, fline)
            datalines = String[]; i2 = 0; inline = fline == "*"          # i2 = records read (I2)
            if !inline && !isfile(fline)
                xw(s, :clin, 299); rcdset!(s, 2)                          # clin.f:298-301 FILE OPEN ERROR
                continue
            end
            src = inline ? kr.io : open(fline)                            # a file is found from the run's directory
            while !eof(src)
                ln = readline(src); i2 += 1
                rstrip(ln) == "-999" && break
                isempty(strip(ln)) || push!(datalines, ln)
            end
            inline || close(src)
            if isempty(datalines)                                         # clin.f:296-333 FILE READ ERROR
                xw(s, :clin, 297)
                inline && (errgro_fatal!(s, 2; irecnt = kr.record_count); return s)
                rcdset!(s, 2); continue
            end
            inline && (kr.record_count += i2)                             # IRECNT = IRECNT+I2
            tag = strip(first(split(datalines[1], ',')), ['"', ' '])
            uppercase(first(tag, 5)) == "STAND" || xw(s, :clin, 212, tag)
            cd = parse_climdata(datalines, nplt, climname)
            if cd isa Int                                                 # clin.f:157-177
                xw(s, :clin, 220, cd); rcdset!(s, 2); continue
            end
            xe(s, :clin, 291, i2, length(cd.labels), length(cd.years))
            if isempty(cd.labels) || isempty(cd.years)                    # clin.f:190-203 no data for this stand
                xw(s, :clin, 2915); rcdset!(s, 2)
            else
                cdata = cd
                (rpt_on(s) && rpt_echo(s)) && _climdata_echo(s, cl, cd)
            end
        elseif linked && haskey(code_of, k)
            code = code_of[k]; v = r.values; pr = r.present
            jsp(i) = _jsp4(s, i)
            if r.parms_field > 0 && !(code == 2802 && !pr[1])              # (AUTOESTB looks for a date first)
                kw_parms!(s, r, kr, "CL" * k)
                s.control.fatal && return s
            else
                _metric_variant(s.variant) && code == 2802 && (v[3] /= ACRE_TO_HA)    # metric/clim/clin.f:404/429
                idt = unsafe_trunc(Int32, v[1]); prms = nothing
                if code == 2802
                    if pr[1]
                        prms = Float32[pr[2] ? v[2] : cl.aestock, pr[3] ? v[3] : cl.aesntrees,
                                       pr[4] ? trunc(v[4]) : Float32(cl.nespecies)]
                    else
                        pr[2] && (cl.aestock = v[2]); pr[3] && (cl.aesntrees = v[3])
                        pr[4] && (cl.nespecies = min(unsafe_trunc(Int32, v[4]), Int32(nspecies(s.variant))))
                        cl.laestb = true
                        xe(s, :clin, 410, r.name, cl.aestock, cl.aesntrees, cl.nespecies)
                    end
                elseif code == 2804
                    if pr[1]
                        prms = Float32[pr[2] ? v[2] : cl.mxdenmult]
                    else
                        pr[2] && (cl.mxdenmult = v[2])
                        xe(s, :clin, 610, r.name, cl.mxdenmult)
                    end
                else
                    isp = _spdecd_field(s, r, 2); isp === nothing && (isp = -999)
                    kard = isp == -999 ? _kard3(r.fields[2]) : spkard(s, r.fields[2], isp)
                    inr = 1 <= isp <= nspecies(s.variant)
                    if pr[1]                                       # clin.f:377-385, 474-481: a species group is species 0 here
                        prms = Float32[inr ? isp : 0, v[3]]
                        code == 2801 && push!(prms, v[4])
                    elseif inr || isp == 0
                        rng = isp == 0 ? eachindex(cl.growmult) : (isp:isp)
                        if code == 2803
                            pr[3] && (cl.growmult[rng] .= v[3])
                            isp == 0 ? xe(s, :clin, 515, r.name, cl.growmult[1]) : xe(s, :clin, 510, r.name, isp, jsp(isp), cl.growmult[isp])
                        else
                            pr[3] && (cl.mortmult[rng] .= v[3]); pr[4] && (cl.mortmult2[rng] .= v[4])
                            isp == 0 ? xe(s, :clin, 315, r.name, cl.mortmult[1], cl.mortmult2[1]) :
                                       xe(s, :clin, 310, r.name, isp, jsp(isp), cl.mortmult[isp], cl.mortmult2[isp])
                        end
                    end
                end
                if prms !== nothing
                    push!(cl.acts, FFEAct(Int32(code), idt, (s.control.acts.seq += Int32(1)), Int32(-1), prms))
                    op_new!(s, idt, code, prms)
                    if code == 2801;     xe(s, :clin, 325, r.name, idt, _ifix(prms[1]), kard, prms[2], prms[3])
                    elseif code == 2802; xe(s, :clin, 425, r.name, idt, prms[1], _metric_variant(s.variant) ? prms[2] * ACRE_TO_HA : prms[2], _ifix(prms[3]))
                    elseif code == 2803; xe(s, :clin, 525, r.name, idt, _ifix(prms[1]), kard, prms[2])
                    else;                xe(s, :clin, 620, r.name, idt, prms[1])
                    end
                end
            end
            code == 2802 && _esnoau!(s, r.name)                            # clin.f:437 CALL ESNOAU
        elseif linked && k == "SETATTR"                            # clin.f:534-560
            name = strip(r.fields[1])
            col = cdata === nothing ? nothing : findfirst(==(name), cdata.labels)
            if cdata === nothing
                errgro!(s, 30); xw(s, :clin, 810)
            elseif isempty(name) || col === nothing
                errgro!(s, 4); xw(s, :clin, 830)
            else
                old = [i <= length(cdata.years) ? cdata.attrs[i, col] : 0f0 for i in 1:4]
                xe(s, :clin, 820, r.name, name, old, r.values[2:5])
                for i in 1:min(length(cdata.years), 4); cdata.attrs[i, col] = r.values[i + 1]; end
            end
        elseif linked && k == "CLIMREPT"                           # clin.f:525 JCLREF = 0
            rpt_on(s) && (_mrep(s).e[:climrept] = true)
            xe(s, :clin, 710, r.name)
        elseif linked
            xnokey!(s, r, kr)                                      # clin.f:60-66 FNDKEY miss
        end
    end
    # Variants built with the exclim.f stubs (AK, ON and the eastern SN/CS/LS/NE builds) have no Climate-FVS: the
    # stub CLIN raises FVS11 ("REQUESTED EXTENSION IS NOT PART OF THIS PROGRAM") and CLGMULT/CLMORTS/CLMAXDEN/
    # CLAUESTB are no-ops, so the run is the no-climate run with no FVS_Climate table (live FVSak_g16: .sum identical
    # with and without the block). The block is still consumed here; it just never activates.
    if linked
        cl.active = cdata !== nothing && !isempty(cdata.labels) && !isempty(cdata.years)          # clin.f:98 LCLIMATE
        cl.active && (cl.data = cdata; cl.indices = resolve_climate_indices(cdata.labels))
        s.climate = cl
    end
    return s
end

# clin.f:250-312: the attributes CLIMDATA kept, 14 to a table, and the species without a viability column.
function _climdata_echo(s::StandState, cl, cd)
    n = length(cd.labels); used = values(resolve_climate_indices(cd.labels)); sym = [strip(x) for x in cl.plant_symbols]
    code = map(1:n) do i
        k = findfirst(==(cd.labels[i]), sym)
        k !== nothing ? _fI(k, 3) * "=" * _jsp4(s, k) : i in used ? " *USED* " : " "^8
    end
    for i in 1:14:n
        i2 = min(i + 13, n)
        xw(s, :clin, 292, rstrip(join(code[i:i2])))
        xw(s, :clin, 293, [lpad(x, 8) for x in cd.labels[i:i2]])
        fmt = "(T12,I4,1X" * join(startswith(x, "DE") ? ",F8.2" : isuppercase(x[1]) || !isletter(x[1]) ? ",F8.3" : ",F8.1" for x in cd.labels[i:i2]) * ")"
        for y in eachindex(cd.years); rpt(s, fmt, cd.years[y], cd.attrs[y, i:i2]); end
    end
    none = [i for i in 1:nspecies(s.variant) if !(sym[i] in cd.labels)]
    isempty(none) && return
    xw(s, :clin, 2935)
    for i in none; xw(s, :clin, 294, i, _jsp4(s, i)[1:3], rpad(sym[i], 6)); end
    return
end

# The establishment reader of the build: estb/esin.f (the IE family and AK) or strp/esin.f.
_es_reader(v) = v isa Union{InlandEmpire,EasternMontana,Kootenai,CentralIdaho,SoutheastAlaska} ? :esin : :strp

# ESNOAU (esin.f:783-793): no automatic tallies, ingrowth or sprouting, STOADJ = 0. `kw` = the calling keyword (PASKEY).
function _esnoau!(s::StandState, kw::AbstractString)
    s.control.lsprut = false
    s.estab.lautal = false; s.estab.lingrw = false
    s.estab.stoadj = 0f0
    b = _es_reader(s.variant)
    xe(s, b, 3110, kw, "TALLIES AND INGROWTH", " NOT "); xe(s, b, 9010)
    return
end

function kw_estab!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    s.estab.active = true
    b = _es_reader(s.variant); estb = b === :esin
    # ESTAB date field. Between a THEN and its ENDIF (esin.f:65-73 OPMODE LMODE) the date of disturbance is ignored (a given
    # field only draws the RCDSET 10 warning): IDSDAT=0, so END schedules the TALLY(427) one year after the event, its PRMS(1)
    # set to the event year when it fires (opadd.f OPSCHD ISPACT).
    idsdat = s.control.lopevn ? Int32(0) : rec.present[1] ? unsafe_trunc(Int32, rec.values[1]) : Int32(-1)
    if rec.present[1]
        s.control.lopevn ? (rcdset!(s, 10); xw(s, b, 1)) : xe(s, b, 5, idsdat)
    end
    sched = s.control.schedule
    ltally = false                                    # esin.f LTALLY: a TALLY/TALLYONE/TALLYTWO was scheduled in this packet
    while true
        r = read_keyword!(kr; ldebug = "ESIN")
        blk_stop!(s, kr, r) && continue
        r.status == KW_EOF && break
        k = strip(r.name)
        isempty(k) && continue
        _metric_variant(s.variant) && _on_metric_decode!(r)    # metric/estb/esin.f field conversions
        if r.status == KW_PARMS && haskey(_ESTAB_PARMS, k) && (estb || k != "STOCKADJ")    # esin.f OPNEWC branches
            k == "NATURAL" && (s.estab.lautal = false; s.estab.lingrw = false; s.estab.stoadj = 0f0)
            kw_parms!(s, r, kr, k; anyfield = true)
            s.control.fatal && return                       # esin.f: IRTNCD ≠ 0 after OPNEWC ⇒ RETURN
            k == "SPROUT" && (s.control.lsprut = true)      # esin.f:646
            continue
        end
        if k == "END"
            # END processing (esin.f:148-203). Two distinct IDSDAT outcomes:
            #   • DATED ESTAB (idsdat ≠ -1): schedule the TALLY(427) trigger at the disturbance date, then set
            #     IDSDAT=-9999 (esin.f:171) so ESNUTR defaults it to IY(1)-20 — a KNOWN disturbance year drives the
            #     within-20yr continuation, not the ingrowth-gap rule.
            #   • NO-DATE ESTAB (idsdat == -1): NO 427 tally; IDSDAT STAYS -1 (esin.f:201). ★#143: this is the crux
            #     of the "cyc-1 ingrowth" — with IDSDAT=-1 the LINGRW gap rule (IY(ICYC+1)-IDSDAT ≥ 40) fires the
            #     automatic ingrowth tally in CYCLE 1 (2029-(-1)=2030 ≥ 40), matching the live oracle (measured on
            #     the under-stocked IE fixture: oracle fires ic=1/3/5, seeds 43303/61997/49053). jl formerly forced
            #     -9999 here (→ ESNUTR default IY(1)-20 → 30<40 ⇒ no cyc-1 fire), which desynced the whole schedule
            #     one cycle late (jl fired ic=2/4). Keeping -1 (verbatim esin.f) restores the bit-exact firing cadence.
            #   • a TALLY/TALLYONE/TALLYTWO in the packet (LTALLY, esin.f:142 GOTO 1080): NO 427 at the ESTAB date, and
            #     IDSDAT=-1 (esin.f:1080 → :202) — the user tallies carry their own dates of disturbance.
            tallied = _esin_tally!(s, r.name, idsdat, ltally)
            tallied ? xe(s, b, 1021) : xe(s, b, 1090, r.name)
            s.estab.idsdat = tallied ? Int32(-9999) : Int32(-1)
            return
        elseif k == "ESTAB"
            # esin.f opt 28 = label 1000 with NUMBER ≠ 1: close this packet exactly as END does (its TALLY at the date of
            # disturbance unless a TALLY keyword was given), then :1080-1102 open the next one in the same block. LTALLY
            # resets. Inside THEN…ENDIF the date is ignored (RCDSET 10, IDSDAT 0). Otherwise a given date replaces IDSDAT,
            # and a blank one keeps the previous IDSDAT (even when that packet's tally was just scheduled).
            _esin_tally!(s, r.name, idsdat, ltally)
            ltally = false
            if s.control.lopevn
                r.present[1] && (rcdset!(s, 10); xw(s, b, 1))
                idsdat = Int32(0)
            else
                r.present[1] && (idsdat = unsafe_trunc(Int32, r.values[1]))
                idsdat > -1 ? xe(s, b, 1085, r.name, idsdat) : xe(s, b, 1085, r.name)
            end
        elseif k == "PLANT" || k == "NATURAL"
            ic = k == "PLANT" ? Int32(430) : Int32(431)
            # esin.f:1300-1303 — NATURAL implies STOADJ=0.0, NOAUTALY (LAUTAL=.F.), NOINGROW (LINGRW=.F.); it then
            # falls through to the shared PLANT processing (:1205). PLANT (430) leaves these flags untouched. This
            # disables the automatic AUTOES tally for a NATURAL stand (ie_autoes_establish! guard on est.lautal||
            # est.lingrw). Faithful decoupling from establish!'s years_done requires this — else NATURAL would wrongly
            # get AUTOES *plus* the user's scheduled natural regen (the shared-set behavior previously masked it).
            if k == "NATURAL"
                s.estab.lautal = false; s.estab.lingrw = false; s.estab.stoadj = 0f0
            end
            v = r.values
            yr   = r.present[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)
            # esin.f:1221-1224 species (field 2) = SPDECD: a numeric field is the species index (> MAXSP ⇒ error), an alpha
            # field matches the 2-letter JSP code or an SPGROUP name; anything else is KEYDMP + ERRGRO 4 and the keyword is
            # dropped (IS=-999 ⇒ GO TO 10). jl had resolved alpha codes through the FIA/PLANTS crosswalk and fallen back to
            # 0 = ALL species: MEASURED FVSoc_up `PLANT 2023 WF` (no WF in OC) ⇒ FVS04, nothing planted; jl planted 100 TPA.
            spd = spdecd(s, length(r.fields) >= 2 ? r.fields[2] : ""; kw = k)
            spd === nothing && continue
            sp = Float32(spd)
            tpa  = Float32(v[3])
            ht6  = Float32(v[6])
            # esin.f:1225-1228 ARRAY(3) ≤ 0 ⇒ KEYDMP + ERRGRO(.TRUE.,4), keyword ignored
            if !(tpa > 0f0)
                rpt_keydmp(s, kr, _spdecd_card(s, r, 2, spd)); errgro!(s, 4); continue
            end
            surv = (v[4] < 0.001f0 || v[4] > 100f0) ? 100f0 : Float32(v[4])  # esin.f:149
            push!(sched, ScheduledActivity(yr, ic, (sp, tpa, surv, Float32(v[5]), ht6, Float32(v[7]))))
            op_new!(s, yr, ic, (sp, tpa, surv, v[5], ht6, v[7]))
            met = _metric_variant(s.variant)
            xe(s, b, 1220, r.name, yr, spkard(s, r.fields[2], spd, _spgrp_len(s, spd)), spd, met ? tpa / ACRE_TO_HA : tpa, surv, v[5],
               met ? ht6 * FT_TO_M : ht6, v[7])
            (estb && ic == 431) && xe(s, b, 1230)
        elseif k == "SPROUT"                                  # esin.f opt 26: enable stump sprouting
            # Fields: 1 date, 2 species (SPDECD), 3 SMULT (sprout number multiplier, 1), 4 HMULT (height multiplier, 1), 5 / 6 the
            # stump DBH range (0, 999; cm in metric/strp/esin.f:613-614). Activity 450, read by ESUCKR in its cycle (esuckr.f:99-150).
            # A bad species, a species that does not sprout in this variant, or a group with one that does not ⇒ LSPRUT=.FALSE.
            s.control.lsprut = true
            idt = r.present[1] ? unsafe_trunc(Int32, r.values[1]) : Int32(1)
            met = _metric_variant(s.variant)
            if met; r.values[5] *= CM_TO_IN; r.values[6] *= CM_TO_IN; end
            if r.present[7]                                   # esin.f:662-666
                rpt_keydmp(s, kr, r); errgro!(s, 4); continue
            end
            isp = _spdecd_field(s, r, 2)
            tr = dbg(s, "ESIN")
            tr && rptl(s, string(_metric_estab(s.variant) ? " " : "", "IS,NSP(1,1),MAXSP,JOSTND,IRECNT,KEYWRDARRAY,KARD= "),
                       isp === nothing ? -999 : isp, string(first(s.species.alpha[1], 2), "1 "), nspecies(s.variant), 16, kr.record_count,
                       rpad(r.name, 8), r.values, r.fields)
            isp === nothing && (s.control.lsprut = false; continue)
            issp = coef_col(s.coef, :is_sprouting)
            _sprouter(sp) = 1 <= sp <= length(issp) && issp[sp] == 1f0
            if !(isp == 0 || (isp > 0 ? _sprouter(isp) : all(sp -> _sprouter(Int(sp)), s.control.sp_groups[-isp])))
                rpt_keydmp(s, kr, _spdecd_card(s, r, 2, isp)); errgro!(s, 4)      # esin.f:703-705
                s.control.lsprut = false; continue
            end
            tr && rptl(s, _metric_estab(s.variant) ? " IS= " : "IS= ", isp)
            v = r.values
            smul = r.present[3] ? v[3] : 1f0; hmul = r.present[4] ? v[4] : 1f0
            dmin = r.present[5] ? v[5] : 0f0; dmax = r.present[6] ? v[6] : met ? 999f0 * CM_TO_IN : 999f0
            push!(sched, ScheduledActivity(idt, Int32(450), (Float32(isp), smul, hmul, dmin, dmax, 0f0)))
            op_new!(s, idt, 450, (isp, smul, hmul, dmin, dmax))
            xe(s, b, 3606, r.name, idt, spkard(s, r.fields[2], isp, _spgrp_len(s, isp)), isp, smul, hmul,
               met ? dmin * IN_TO_CM : dmin, met ? dmax * IN_TO_CM : dmax)
        elseif k == "NOSPROUT"                                # esin.f opt 27: disable sprouting
            s.control.lsprut = false
            xe(s, b, 3710, r.name)
        elseif k == "STOCKADJ" && !estb                       # strp/esin.f:460-465
            xe(s, b, 2320, r.name)
        elseif k == "STOCKADJ"                                # esin.f opt 13 → activity 440 (esnutr.f)
            # Stockability adjustment — a multiplier on the establishment stocking probability
            # PROB1 = logistic(PN+ESB-ESB1)·STOADJ (estab.f:578-580). ⚠ FIELD FIX: esin.f opt 13 reads
            # field 1 = DATE/CYCLE (IDT=IFIX(ARRAY(1))) and field 2 = the MULTIPLIER (ARRAY(2)), and
            # OPNEW-schedules it at activity 440 for that date. Confirmed vs the live FVSie echo:
            # "STOCKADJ 2000. 0.5" → "DATE/CYCLE= 2000; MULTIPLIER= 0.50"; "STOCKADJ 0.5" → DATE=0,
            # MULTIPLIER=0.00. (jl previously read the multiplier from field 1 and dropped the date —
            # a real field-position bug the prior fixture masked by putting the value in field 1.)
            idt  = r.present[1] ? unsafe_trunc(Int32, r.values[1]) : Int32(1)      # IDT = IFIX(field 1); default 1
            mult = r.present[2] ? Float32(r.values[2]) : 0f0                # blank field 2 ⇒ 0.0 (oracle echo)
            # a date ≤ 0 stays ≤ 0: opexpn_estab! copies it into every cycle (opexpn.f)
            push!(sched, ScheduledActivity(idt, Int32(440), (mult, 0f0, 0f0, 0f0, 0f0, 0f0)))
            op_new!(s, idt, 440, (mult,))
            xe(s, b, 2310, r.name, idt, mult)
            mult <= 0f0 && xe(s, b, 2320)
        elseif k == "ADDTREES"                                # esin.f opt 28 → activity 432 (esaddt.f)
            # ADDTREES: the external-regeneration-model bridge. Fields: 1=date/cycle (IDT, default 1),
            # 2=IYR1 planting-year offset (default 0), 3=IMET method (default 0). Only IMET==1 ("run
            # external program") is portable: esin.f:751-772 reads the NEXT keyfile card verbatim as the
            # command line (CMDLN) and OPNEW-schedules activity 432 at IDT. When that 432 fires (ESADDT at
            # the ESNUTR seam), FVS writes a `.es1` stand summary, runs SYSTEM(CMDLN), then reads back the
            # external model's `.es2` activity block and schedules those activities (431=PLANT/NATURAL →
            # the validated regen path). IMET≠1 has no in-tree effect (esin.f falls through). See
            # addtrees_bridge! (establishment.jl).
            v = r.values
            idt  = r.present[1] ? unsafe_trunc(Int32, v[1]) : Int32(1)
            iyr1 = r.present[2] ? unsafe_trunc(Int32, v[2]) : Int32(0)
            imet = r.present[3] ? unsafe_trunc(Int32, v[3]) : Int32(0)
            v[2] = Float32(iyr1); v[3] = Float32(imet)
            if imet == Int32(1)
                # esin.f:752 READ(IREAD,'(A)') RECORD — the next card, whatever it is, is the command line (CMDLN of OPCACT/OPGETC)
                eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)
                cmdln = String(rstrip(first(read_raw_line!(kr), 150)))
                if isempty(strip(cmdln))
                    rpt_keydmp(s, kr, r); errgro!(s, 4)       # esin.f:754-757
                    continue
                elseif r.status == KW_PARMS                   # :759-762 (IMET = 1 ⇒ PARMS stands in a field past the third)
                    rpt_keydmp(s, kr, r); errgro!(s, 25)
                else
                    push!(s.estab.addtrees, AddTreesActivity(idt, iyr1, cmdln, false))
                    op_new!(s, idt, 432, (iyr1, imet)); op_cact!(s, cmdln)          # esin.f:772
                end
                xe(s, b, 3830, r.name, idt, iyr1, imet)
            end
        elseif k == "TALLY" || k == "TALLYONE" || k == "TALLYTWO"
            # esin.f opt 16/11/12 (:2105-2150): schedule a user establishment tally. IACTK 427/428/429; esnutr.f:180
            # NTALLY = IACTK-427. Field 1 = the activity date/cycle (blank ⇒ FVS04, ignored). Field 2 = the DATE OF
            # DISTURBANCE, stored as PRMS(1) (OPNEW(KODE,IDT,I,1,ARRAY(2))) and read by ESNUTR as IDSDAT (esnutr.f:181/
            # :232) — blank ⇒ this packet's ESTAB date (IDSDAT; -1 when the ESTAB card had none), and a negative value
            # is FVS04 (keyword ignored). Inside an IF-THEN block (LMODE) NP=0: OPSCHD fills PRMS(1) with the event year
            # when the block fires (opadd.f ISPACT; event_monitor.jl). LTALLY=.TRUE. only once the activity is scheduled.
            r.present[1] || (rpt_keydmp(s, kr, r); errgro!(s, 4); continue)
            ic = k == "TALLY" ? Int32(427) : (k == "TALLYONE" ? Int32(428) : Int32(429))
            idt = unsafe_trunc(Int32, r.values[1])
            if s.control.lopevn
                p2 = 0f0
            else
                p2 = r.present[2] ? Float32(r.values[2]) : Float32(idsdat)
                r.values[2] = p2
                p2 < 0f0 && (rpt_keydmp(s, kr, r); errgro!(s, 4); continue)
            end
            push!(sched, ScheduledActivity(idt, ic, (p2, 0f0, 0f0, 0f0, 0f0, 0f0)))   # ≤ 0 ⇒ every cycle (opexpn_estab!)
            ltally = true
            op_new!(s, idt, ic, s.control.lopevn ? () : (p2,))
            s.control.lopevn ? xe(s, b, 2140, r.name, idt) : xe(s, b, 2140, r.name, idt, p2)
        elseif k == "MECHPREP" || k == "BURNPREP"             # esin.f opt 5/4 → esprin.f 493/491: site preparation
            # Schedule mechanical (MECHPREP) / broadcast-burn (BURNPREP) site prep. Field 1 = date/cycle
            # (ZMECH/ZBURN), field 2 = % of plots to prep (0-100, PRMS(1) in esetpr.f). Honored on the AUTAL
            # DISTURBANCE tally (NTALLY==1) in ie_autoes_establish! via ie_esetpr + ie_esetpr_sample, sampling the
            # per-plot IPPREP off the WK6 site-prep RNG vector — each prepped plot's regen uses its IPREP in the
            # advance/excess species mix (estb/esetpr.f + estab.f:373-399). Activity codes 493=MECH / 491=BURN.
            # ESPRIN (esprin.f) validation: a blank date defaults to the ESTAB date IDSDAT (an undated ESTAB ⇒ FVS04,
            # ignored); a date later than IDSDAT+19 is FVS04-ignored; the %-of-plots must lie in [0,100] (else
            # FVS04-ignored — NOT clamped).
            ic  = k == "MECHPREP" ? Int32(493) : Int32(491)
            if r.present[1]
                yr = unsafe_trunc(Int32, r.values[1])
                (idsdat > 0 && yr > idsdat + 19) && (rpt_keydmp(s, kr, r); errgro!(s, 4); continue)
            else
                idsdat < 0 && (rpt_keydmp(s, kr, r); errgro!(s, 4); continue)
                yr = Int32(idsdat)
            end
            pct = r.present[2] ? Float32(r.values[2]) : 0f0
            (0f0 <= pct <= 100f0) || (rpt_keydmp(s, kr, r); errgro!(s, 4); continue)
            op_new!(s, yr, ic, (pct,))
            rpt(s, "(/A8,'   DATE/CYCLE=',I5,'; % PLOTS=',F6.1)", r.name, yr, pct)
            push!(sched, ScheduledActivity(max(Int32(1), yr), ic, (Float32(yr), pct, 0f0, 0f0, 0f0, 0f0)))
        elseif k == "NOINGROW"                                # esin.f opt 22: disable automatic ingrowth
            s.estab.lingrw = false                            # (FVS parses these INSIDE the ESTAB packet, not top-level)
            estb && xe(s, b, 3110, r.name, "INGROWTH", " NOT ")
        elseif k == "INGROW"                                  # esin.f opt 21: enable automatic ingrowth (strp: no action)
            estb && (s.estab.lingrw = true; xe(s, b, 3110, r.name, "INGROWTH", " "))
        elseif k == "EZCRUISE"                                # esin.f opt 9 (:348-350): INADV=1 — the inventory's
            s.estab.inadv = true                              # advance regen is invalid ⇒ no ESB stocking calibration
            xe(s, b, 1930, r.name)
        elseif k == "NOAUTALY"                                # esin.f opt 23: disable automatic tallies
            s.estab.lautal = false
            estb && xe(s, b, 3110, r.name, "TALLIES", " NOT ")
        elseif k == "AUTALLY"                                 # esin.f opt 24: enable automatic tallies (strp: no action)
            estb && (s.estab.lautal = true; xe(s, b, 3110, r.name, "TALLIES", " "))
        elseif k == "THRSHOLD" && !estb                       # strp/esin.f:586-592
            xe(s, b, 3510, r.name)
        elseif k == "THRSHOLD"                                # esin.f opt 25: AUTOES removal-fraction thresholds
            if r.present[1]; s.estab.thres1 = clamp(Float32(r.values[1]) / 100f0, 0.025f0, 0.950f0); end
            if r.present[2]; s.estab.thres2 = clamp(Float32(r.values[2]) / 100f0, 0.050f0, 0.975f0); end
            xe(s, b, 3510, r.name, s.estab.thres1 * 100f0, s.estab.thres2 * 100f0)
        elseif k == "SPECMULT" || k == "HTADJ"
            # esin.f opt 7/15 (:287-327, :501-541): IDT = field 1 (default 1); a blank field 3 ⇒ KEYDMP + FVS04, ignored;
            # SPECMULT clamps a negative value to 0 (:305); field 2 = SPDECD (−999 ⇒ ignored); OPNEW(IDT, 95 | 442, 2,
            # (IS, value)). The per-species XESMLT / HTADJ change when ESNUTR fetches the activity in its cycle
            # (esnutr.f:60-104, `esnutr_opts!`) and persist from then on — not at keyword time.
            idt = r.present[1] ? unsafe_trunc(Int32, Float32(r.values[1])) : Int32(1)
            if !r.present[3]
                rpt_keydmp(s, kr, r); errgro!(s, 4)
            else
                val = Float32(r.values[3])
                k == "SPECMULT" && val < 0f0 && (val = 0f0)
                is = _spdecd_field(s, r, 2)
                is === nothing && continue
                ic = Int32(k == "SPECMULT" ? 95 : 442)
                push!(sched, ScheduledActivity(idt, ic, (Float32(is), val, 0f0, 0f0, 0f0, 0f0)))
                op_new!(s, idt, ic, (is, val))
                kard = spkard(s, r.fields[2], is, _spgrp_len(s, is))
                if ic == 442
                    xe(s, b, 2530, r.name, idt, kard, is, _metric_variant(s.variant) ? val * FT_TO_M : val)
                else
                    estb ? xe(s, b, 1730, r.name, idt, kard, is, val) : xw(s, b, 1730, r.name, idt, kard, is, val)
                end
            end
        elseif k == "OUTPUT" || k == "HABGROUP"
            # esin.f opt 6 (OUTPUT: IPRINT flag + JOREGT unit) / opt 14 (HABGROUP: prints the habitat-type-groups
            # table via ESMSGS). Report control only — no .sum/RNG effect. OUTPUT field 1 = IPRINT (esin.f:1603-1606,
            # IFIX, <0 ⇒ 0): IPRINT=0 skips the regeneration summary and so its DBS rows (FVS_Regen_Ingrow).
            k == "HABGROUP" && mr_habgroups!(s)
            (k == "OUTPUT" && r.present[2] && rpt_on(s)) && (_mrep(s).e[:joregt] = unsafe_trunc(Int, r.values[2]))
            if k == "OUTPUT" && r.present[1]
                ip = unsafe_trunc(Int32, r.values[1]); s.control.es_iprint = ip < 0 ? Int32(0) : ip
            end
            if k == "OUTPUT"
                xe(s, b, 1610, r.name, s.control.es_iprint)
                r.present[2] && xe_fmt(s, "(T12,'OUTPUT UNIT = ',I2)", _ifix(r.values[2]))
            else
                xe(s, b, 2410, r.name)                             # ESMSGS writes its table on JOREGT, not here
            end
        elseif k == "MINPLOTS"
            # esin.f opt 20 → MINREP: minimum plot-replication target. Drives the estab.f:199-207 IDUP loop
            # (IDUP = smallest I with NPTIDS·I ≥ MINREP = ceil(MINREP/NPTIDS)) ⇒ DUPNPT = NPTIDS·IDUP, the number of
            # establishment plots looped, hence the ESRANN draw-stream length. WIRED bit-exact (#143 now resolved):
            # on the under-stocked IE fixture MINPLOTS 100 (idup 1→2, dupnpt 50→100) reproduces the live instrumented
            # oracle's shifted per-tally seeds 43303/31334/6152 (base 43303/61997/49053) — the ESAVE chain advances
            # through 100 plots not 50. esin.f:587-588: MINREP=IFIX(ARRAY(1)); IF(MINREP<20) MINREP=20.
            s.estab.minrep = max(Int32(20), unsafe_trunc(Int32, r.values[1]))      # a blank field is 0
            xe(s, b, 3010, r.name, s.estab.minrep)
        elseif k == "BUDWORM"
            # esin.f option 8 (:324-343): ≥ 20 windows ⇒ "EXCEEDED MAX" + FVS01; a blank/0 field 2 = field 1; field 1 of 0 or
            # past field 2 ⇒ FVS04; else window [IFIX(ARRAY(1)), IFIX(ARRAY(2))].
            if length(s.estab.bw_hist) >= 20
                estb ? xe(s, b, 1810, 20) : xw(s, b, 1810, 20)
                errgro!(s, 1; irecnt = kr.record_count)
            else
                a1 = r.present[1] ? Float32(r.values[1]) : 0f0
                a2 = r.present[2] ? Float32(r.values[2]) : 0f0
                a2 == 0f0 && (a2 = a1)
                if a1 == 0f0 || a1 > a2
                    errgro!(s, 4)
                else
                    push!(s.estab.bw_hist, (unsafe_trunc(Int32, a1), unsafe_trunc(Int32, a2)))
                    xe(s, b, 1820, r.name, s.estab.bw_hist[end]...)
                end
            end
        elseif k == "ESRANSD"
            # esin.f option 17 (:516-522): a field-1 0 ⇒ GETSED; ESRNSD(LNOTBK(1),ARRAY(1)) (esrann.f ENTRY ESRNSD): blank ⇒
            # ESS0 = ESSS (the saved 55329), else ESS0 = the seed forced odd. Re-seeds the establishment stream from which the
            # NTALLY==1 ESDRAW is drawn (strp/estab.f:174-178, estb/estab.f).
            if r.present[1]
                sd = r.values[1] == 0f0 ? getsed() : Float32(r.values[1])
                (sd % 2f0 == 0f0) && (sd += 1f0)
                s.rng.es0 = Float64(sd)
            else
                sd = Float32(s.rng.ess); s.rng.es0 = Float64(s.rng.ess)
            end
            xe(s, b, 2710, r.name, sd)
        elseif k == "PASSALL"
            # esin.f opt 18 → IBLK=1, CONFID=max(ARRAY(1),1) → PASMAX (esin.f:551-558; estab.f:171 PASMAX=CONFID).
            # PASMAX is the MAXIMUM number of EXCESS regeneration trees passed per plot per species: it caps the
            # post-draw excess-tree PROB at estab.f:1318-1321 (XCSMAX=min(EXCESS/BRKUP, PASMAX/BRKUP)) — a
            # DETERMINISTIC post-draw scaling, no RNG effect, that bites whenever a plot's per-species EXCESS
            # exceeds PASMAX. esin.f:557 raises CONFID<1 to 1; a blank field ⇒ ARRAY(1)=0 ⇒ CONFID=0<1 ⇒ 1.
            # ★MEASURED model-affecting on the live oracle FVSie (see es_pasmax_xcsmax + test_estab_passall.jl):
            # on a dated-ESTAB bare stand PASSALL 1 gives 477 TPA vs default's 555 (the cap fires at EXCESS>1).
            # BUT: the AUTOES ingrowth path (estab.f:249 NTALLY==99) HARDCODES PASMAX=15.0 — PASSALL affects only
            # the dated/regular tally path (NTALLY 1,2,…). The estb tally applies it per plot × species through
            # es_pasmax_xcsmax (inlandempire/establishment.jl NOTE/EXCESS split, IE/EM/KT/CI; AK reads est.pasmax).
            v = r.present[1] ? r.values[1] : 0f0
            s.estab.pasmax = v < 1f0 ? 1f0 : v
            xe(s, b, 2810, r.name, s.estab.pasmax)
        elseif k == "PLOTINFO"
            n = kw_plotinfo!(s, r, kr)                        # esin.f option 10 (plotdata.jl)
            s.control.fatal && return
            xe(s, b, 2050, r.name, n)
        elseif k == "RESETAGE"                                # esin.f option 19 (:566-579): as the base keyword (activity 443)
            kw_resetage!(s, r)
            idt = r.present[1] ? _ifix(r.values[1]) : 1; age = r.present[2] ? r.values[2] : 0f0
            op_new!(s, idt, 443, (age,))
            xe(s, b, 2910, r.name, idt, age)
        else                                                  # esin.f:111-119 FNDKEY miss ⇒ ERRGRO(.TRUE.,1)
            xnokey!(s, r, kr)
        end
    end
    return
end

# esin.f:142-163: the ESTAB packet's TALLY(427) at the date of disturbance (none when the packet has its own TALLY or no
# date). Returns whether one was scheduled.
function _esin_tally!(s::StandState, kw::AbstractString, idsdat::Int32, ltally::Bool)
    (idsdat == Int32(-1) || ltally) && return false
    lmode = s.control.lopevn; idt = max(Int32(1), idsdat)
    push!(s.control.schedule, ScheduledActivity(idt, Int32(427), (Float32(idsdat), 0f0, 0f0, 0f0, 0f0, 0f0)))
    op_new!(s, idt, 427, lmode ? () : (Float32(idsdat),))
    b = _es_reader(s.variant)
    lmode ? xe(s, b, 1020, kw, " ", idt, " YEARS AFTER THE EVENT IS OCCURS.") : xe(s, b, 1020, kw, " IN ", idsdat, " ")
    return true
end

"""
    kw_database!(s, rec, kr)

DATABASE (dbsin.f): the DBS output block. Read to END; `DSNOUT` sets the output SQLite file
(its name is on the FOLLOWING line, `READ(IREAD,'(A)')DSNOUT`), `SUMMARY` enables the
FVS_Summary table (ISUMARY=1). Other DBS sub-keywords (SQLOUT/COMPUTDB/TREELIDB/…) are
recognized and skipped — only the Summary table is emitted so far (see `write_dbs_summary!`).
"""
# Read a DBS SQL block (StandSQL/TreeSQL/SQLIN/SQLOUT … EndSQL) — dbsin.f DBSIN_GETCMD (:910-958): each record is read as
# CHARACTER*140 (longer lines are cut), a record CONTAINING "ENDSQL" (any case, anywhere) ends it; every other record is
# left-adjusted and appended after one blank (an empty record adds just the blank); at the end the command is cut at its
# first ';' and one ';' appended. A command reaching MXLEN = 5000 (CHARACTER*5000 SQLSTR/STNDSQL) is "SQL COMMAND TOO LONG"
# (RCDSET 2,.TRUE.: exit code only) ⇒ `nothing` (KODE 1).
function _read_dbs_sql!(kr::KeywordReader, s::StandState)
    cmd = ""; i1 = 1
    while !eof(kr.io)
        line = first(read_raw_line!(kr), 140)
        occursin("ENDSQL", uppercase(line)) && break
        ke(s, "(T12,A)", rstrip(line))
        l = strip(line)
        i1 + length(l) >= 5000 && (rpt(s, "(/'******** ERROR: SQL COMMAND TOO LONG.')"); rcdset!(s, 2); return nothing)   # KODE 1: the caller skips; the rest is read as keywords
        cmd = rpad(cmd, i1 - 1) * l
        i1 += length(l) + 1
    end
    k = findfirst(';', rstrip(cmd))
    return (k === nothing ? rstrip(cmd) : cmd[1:prevind(cmd, k)]) * ";"
end

# dbsqlite/dbsin.f:43-52 TABLEME (the metric build has all but the last four)
const _DBSIN_VBC = ("VBCSUMDB", "VBCTRLDB", "VBCCUTDB", "VBCATRDB")
const _DBSIN_TABLE = Set(["END", "DSNOUT", "SQLOUT", "SUMMARY", "COMPUTDB", "TREELIDB", "STANDIN", "CLIMREDB", "DRIVERS",
    "DSNIN", "STANDSQL", "TREESQL", "POTFIRDB", "FUELSOUT", "DSNESTAB", "SQLIN", "CUTLIDB", "MISRPTS", "FUELREDB", "BURNREDB",
    "MORTREDB", "SNAGSUDB", "SNAGOUDB", "STRCLSDB", "PPBMMAIN", "PPBMTREE", "PPBMBKP", "PPBMVOL", "CARBREDB", "ECONRPTS",
    "ATRTLIDB", "DWDVLDB", "DWDCVDB", "RDSUM", "RDDETAIL", "RDBBMORT", "CALBSTDB", "INVSTATS", "REGREPTS", _DBSIN_VBC...])

# sqlite3_open makes the file, but not its directory.
_dbs_openable(path::AbstractString) = startswith(path, "file:") || path == ":memory:" || (isdir(dirname(abspath(path))) && !isdir(path))

# dbsin.f:130-165 (metric/dbsqlite/dbsin.f:171-202): an output database that does not open withdraws the tables requested so far, except
# FVS_CanProfile and those of RDSUM, RDDETAIL, RDBBMORT, INVSTATS and REGREPTS. Tables requested later stay on and go nowhere.
function _dbs_requests_off!(s::StandState)
    c = s.control
    c.dbs_summary = c.dbs_summary2 = c.dbs_compute = c.dbs_atrtlist = c.dbs_treelist = c.dbs_cutlist = c.dbs_mistoe = c.dbs_potfire = false
    c.dbs_fuels = c.dbs_fuelcons = c.dbs_dwdvol = c.dbs_dwdcov = c.dbs_burnrept = c.dbs_carbrept = c.dbs_climate = c.dbs_mortrept = false
    c.dbs_snagsum = c.dbs_snagdet = c.dbs_strclass = c.dbs_bm_main = c.dbs_bm_bkp = c.dbs_bm_tree = c.dbs_bm_vol = c.dbs_calibstats = false
    _metric_variant(s.variant) || (c.fvb.sumdb = c.fvb.trldb = c.fvb.cutdb = c.fvb.atrdb = Int32(0))
    s.econ === nothing || (_ec_calc!(s).dbs_econ = Int32(0))
    rpt_on(s) && intersect!(get!(() -> Set{String}(), _mrep(s).e, :dbonly), ("RDSUM", "RDDETAIL", "RDBBMORT", "INVSTATS", "REGREPTS"))
    return s
end

function kw_database!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    dbs_in = s.control.dbs_in_file                     # DSNIN persists (DBSCOM)
    mordat = false                                     # MORDAT: a TreeSQL was executed in this block
    while true
        r = read_keyword!(kr; ldebug = false)
        blk_stop!(s, kr, r) && continue                    # dbsin.f:71-76
        r.status == KW_EOF && break
        k = strip(r.name)
        isempty(k) && continue
        rpt_on(s) && mr_dbonly!(s, String(k), r.present[1] && r.values[1] > 1)
        known = k in _DBSIN_TABLE && !(k in _DBSIN_VBC && s.variant isa Union{BritishColumbia,Ontario})
        known && rpt_dbs_card(s, r, k)
        if !known
            # dbsin.f:81-86 FNDKEY miss ⇒ ERRGRO(.TRUE.,1). BC/ON build metric/dbsqlite/dbsin.f, whose table has no VBC*DB
            # options (dbsqlite/dbsin.f:51-52 adds them as 40-43) — MEASURED FVSbc_dbfix / FVSon_up.
            fndkey_miss!(s, r, kr)
        elseif k == "END"
            break
        elseif k == "DSNOUT"
            fname = strip(readline(kr.io))   # filename on the next line — dbsin.f:124 READs it WITHOUT IRECNT+1
            if s.control.dbs_caseid_set
                # dbsin.f:116-122: CASEID already assigned (an earlier DSNOUT / STANDSQL / any ERRGRO's DBSERROR ran
                # DBSCASE(1)) ⇒ ERRGRO(.TRUE.,16) "DSNOUT DATA BASE CAN NOT BE REDEFINED" — the name is read and
                # discarded, output stays put.
                errgro!(s, 16; irecnt = kr.record_count)
                rpt(s, "(/T12,'DSNOUT DATA BASE CAN NOT BE REDEFINED.',' DSN FOR OUTPUT REMAINS: ',A)", _dbs_out(s))
            else
                s.control.dbs_out_file = fname
                ke(s, "(/A8,'   DSN FOR OUTPUT DATA BASE IS ',A)", _a8(r.name), fname)
                # dbsin.f:127-173: DBSOPEN then DBSCASE(1) — IFORSURE=1 forces the case (dbscase.f:135 IFORSR=IFORSURE), so
                # CASEID is assigned now whether or not an output table has been requested. The BC/ON build links
                # metric/dbsqlite/dbsin.f instead, whose DSNOUT (:167-171) only DBSOPENs and blanks CASEID — no case yet,
                # so a later DSNOUT is still accepted (measured: FVSon_up writes the second DSNOUT's file).
                if !_dbs_openable(fname)
                    _dbs_requests_off!(s)
                    rpt(s, "(T12,'********  ERROR: OUTPUT OPEN FAILED FOR DSN:',A)", fname)
                elseif _metric_variant(s.variant)
                    isfile(fname) || dbs_memory_on() || touch(fname)                        # sqlite3_open leaves an empty file
                else
                    dbs_force_case!(s)
                end
            end
        elseif k == "DSNIN"
            dbs_in = strip(readline(kr.io))  # input SQLite file on the next line — dbsin.f:301, no IRECNT+1
            s.control.dbs_in_file = dbs_in
            ke(s, "(/A8,'   INPUT DATA BASE IS ',A)", _a8(r.name), dbs_in)
            _dbs_openable(dbs_in) || rpt(s, "(T12,'********   ERROR: INPUT OPEN FAILED FOR DSN:',A)", dbs_in)
        elseif k == "STANDIN"
            # dbsin.f option 7 (:252-283): DBSIN_GETCMD reads blank-separated column names (DBSPRS, CHARACTER*20 each) and
            # builds "SELECT c1,c2,… FROM FVS_StandInit WHERE Stand_ID = 'NPLT' AND Inv_Year = IY(1)" for DBSSTANDIN. GETCMD
            # always appends ';' to the list, so the last column carries it and the prepared statement ends before FROM —
            # MEASURED FVSsn_up "SELECT ELEVFT,ASPECT; FROM …" ⇒ "no such column", SQL COMMAND FAILED, which returns
            # before DBSCASE (vdbsqlite/dbsstandin.f:199-216): no effect. A prepare that does succeed feeds DBSSTANDIN.
            ke(s, "(/A8,' STANDIN COMMAND FOR INPUT DATA BASE: ',A)", _a8(r.name), isempty(dbs_in) ? "FVS_Data.db" : dbs_in)      # dbsblkd.f DSNIN
            cols = _read_dbs_sql!(kr, s)
            if cols !== nothing && !isempty(strip(cols)) && !isempty(dbs_in)
                q = " SELECT " * join((first(c, 20) for c in split(cols)), ',') * " FROM FVS_StandInit WHERE Stand_ID = '" *
                    rstrip(s.plot.stand_id) * "' AND Inv_Year = " * lpad(Int(s.control.cycle_year[1]), 12)       # WRITE(STNDSQL,*)
                fia_standsql!(s, dbs_in, q)
            end
        elseif k == "SQLOUT" || k == "SQLIN"
            # dbsin.f options 3 / 16 (:178-201, :422-441): DBSIN_GETCMD reads the SQL to EndSQL; field 1 blank ⇒ DBSEXECSQL now
            # (LSCHED false) on the output / input database, else OPNEW(IDT, 102 / 101) + OPCACT — EVTSTV runs it (dbsevm.f).
            ke(s, "(/A8,'   SQL COMMAND FOR ',A,' DATA BASE')", _a8(r.name), k == "SQLOUT" ? "OUTPUT" : "INPUT")
            sql = _read_dbs_sql!(kr, s)
            if sql !== nothing && r.present[1]
                idt = unsafe_trunc(Int32, Float32(r.values[1]))
                op_new!(s, idt, k == "SQLOUT" ? 102 : 101); op_cact!(s, sql)          # dbsin.f:196, :439
                ke(s, "(T12,'DATE/CYCLE=',I5,'; SQL COMMAND IS PENDING.')", idt)
            end
            if sql !== nothing && sql != ";"                       # an empty command prepares no statement (nothing runs)
                act = k == "SQLOUT" ? Int32(102) : Int32(101)
                if r.present[1]
                    idt = unsafe_trunc(Int32, Float32(r.values[1]))
                    push!(s.control.compute_defs, (idt, "", EvSql(act, sql)))
                else
                    dbsexecsql!(s, act, sql, false)
                end
            end
        elseif k == "STANDSQL"
            # dbsin.f option 11 (:311-333): the command runs as its card is read. DBSSTANDIN's DBSCASE(1) (dbsstandin.f:216,
            # IFORSURE=1) forces the case, opening DSNOUT (the DBSINIT default 'FVSOut.db' when none was given) and assigning
            # CASEID (dbscase.f:171-235) ⇒ any later DSNOUT is rejected; tables requested afterwards go to the already-open
            # DSNOUT (measured live: FVSOut.db).
            ke(s, "(/A8,T12,'STANDSQL COMMAND FOR INPUT DATA BASE: ',A)", _a8(r.name), dbs_in)
            sql = _read_dbs_sql!(kr, s)
            if sql !== nothing
                sql, kode = dbsprssql(s, sql, false)
                kode == 0 && rpt_dbs_subst(s, "STANDSQL", sql)
                # :322-329 a %token% FVS does not know (KODE 0): RCDSET 2 and RETURN — DBSIN is left, INITRE reads the rest
                # of the block as main keywords
                kode == 0 && (rcdset!(s, 2); break)
                isempty(dbs_in) || fia_standsql!(s, dbs_in, sql)
            end
        elseif k == "TREESQL"
            # dbsin.f option 12 (:335-375): DBSPRSSQL after the StandSQL's STAND_CN is in place; same KODE 0 RETURN (:351-356).
            # MORDAT only when the command prepared (:359-362)
            ke(s, "(/A8,T12,'TREESQL COMMAND FOR INPUT DATA BASE: ',A)", _a8(r.name), dbs_in)
            sql = _read_dbs_sql!(kr, s)
            if sql !== nothing
                sql, kode = dbsprssql(s, sql, false)
                kode == 0 && rpt_dbs_subst(s, "TREESQL", sql)
                kode == 0 && (rcdset!(s, 2); break)
                isempty(dbs_in) || (mordat |= fia_treesql!(s, dbs_in, sql))
                s.control.fatal && return mordat                # intree FVS13: the run stops there
            end
        elseif k == "SUMMARY"
            # dbsin.f:204-205: ISUMARY=1, or 2 when field 1 is 2 ⇒ FVS_Summary2 instead of FVS_Summary (the last card wins)
            s2 = r.present[1] && r.values[1] == 2
            s.control.dbs_summary = !s2
            s.control.dbs_summary2 = s2
        elseif k == "CUTLIDB"
            # dbsin.f option 17: ICUTLIST = 1 (or field 1 > 0 ⇒ that value; 2 = database only, no text report).
            # The table is only written at a cut in a cycle with a due CUTLIST activity (prtrls.f → dbscuts.f).
            s.control.dbs_cutlist = true
            s.control.dbs_cutlist_mode = (r.present[1] && r.values[1] > 0) ? Int32(trunc(Int, r.values[1])) : Int32(1)
        elseif k == "TREELIDB"
            # dbsin.f:230-233: ITREELIST = 1, or field 1 > 0 ⇒ that value (2 = database only ⇒ PRTRLS returns after the
            # first request's DBSTRLS). The table is written only for an accomplished TREELIST request (prtrls.f).
            s.control.dbs_treelist = true
            s.control.dbs_treelist_mode = (r.present[1] && r.values[1] > 0) ? Int32(trunc(Int, r.values[1])) : Int32(1)
        elseif k == "ATRTLIDB"
            # dbsin.f:748-751: IATRTLIST ⇒ FVS_ATRTList (dbsatrtls.f), only for an accomplished ATRTLIST request.
            s.control.dbs_atrtlist = true
            s.control.dbs_atrtlist_mode = (r.present[1] && r.values[1] > 0) ? Int32(trunc(Int, r.values[1])) : Int32(1)
        elseif k == "COMPUTDB"
            s.control.dbs_compute = true
        elseif k == "VBCSUMDB"                                 # dbsin.f:860-866 option 40: IVBCSUM = 1
            s.control.fvb.sumdb = Int32(1)
        elseif k == "VBCTRLDB"                                 # dbsin.f:868-874 option 41: IVBCTRELST = 1
            s.control.fvb.trldb = Int32(1)
        elseif k == "VBCCUTDB"                                 # dbsin.f:876-882 option 42: IVBCCUTLST = 1
            s.control.fvb.cutdb = Int32(1)
        elseif k == "VBCATRDB"                                 # dbsin.f:884-890 option 43: IVBCATRLST = 1
            s.control.fvb.atrdb = Int32(1)
        elseif k == "CLIMREDB"
            s.control.dbs_climate = true
        elseif k == "FUELSOUT"
            s.control.dbs_fuels = true     # dbsin.f opt 14: IFUELS ⇒ FVS_Fuels (only with the FMIN FUELOUT window)
        elseif k == "FUELREDB"
            s.control.dbs_fuelcons = true  # dbsin.f opt 19: IFUELC ⇒ FVS_Consumption (only with the FMIN FUELREPT window)
        elseif k == "BURNREDB"
            s.control.dbs_burnrept = true  # dbsin.f opt 20: IBURN ⇒ FVS_BurnReport (only with the FMIN BURNREPT window)
        elseif k == "MORTREDB"
            s.control.dbs_mortrept = true  # dbsin.f opt 21: IMORTF ⇒ FVS_Mortality (only with the FMIN MORTREPT window)
        elseif k == "CARBREDB"
            s.control.dbs_carbrept = true  # dbsin.f:708-709 ICMRPT=ICHRPT=1 ⇒ FVS_Carbon + FVS_Hrv_Carbon
        elseif k == "POTFIRDB"
            s.control.dbs_potfire = true   # dbsin.f:379-380 IPOTFIRE=IPOTFIREC=1 ⇒ FVS_PotFire(_East) + FVS_PotFire_Cond
        elseif k == "SNAGSUDB"
            s.control.dbs_snagsum = true   # dbsin.f:565 ISSUM ⇒ FVS_SnagSum (with FMIN SNAGSUM)
        elseif k == "SNAGOUDB"
            s.control.dbs_snagdet = true   # dbsin.f:585 ISDET ⇒ FVS_SnagDet (with FMIN SNAGOUT)
        elseif k == "DWDVLDB"
            s.control.dbs_dwdvol = true    # dbsin.f:773 IDWDVOL ⇒ FVS_Down_Wood_Vol (with FMIN DWDVLOUT)
        elseif k == "DWDCVDB"
            s.control.dbs_dwdcov = true    # dbsin.f:793 IDWDCOV ⇒ FVS_Down_Wood_Cov (with FMIN DWDCVOUT)
        elseif k == "STRCLSDB"
            s.control.dbs_strclass = true  # dbsin.f:616 ISTRCLAS only; the rows need STRCLASS too (LCALC, sstage.f:119)
        elseif k == "CALBSTDB"
            s.control.dbs_calibstats = true
        elseif k == "INVSTATS"
            s.control.dbs_invstats = true  # dbsin.f:840-843 opt 38: ISTATS1 = ISTATS2 = 1 ⇒ FVS_Stats_Species/_Stand
        elseif k == "REGREPTS"
            s.control.dbs_regrepts = true  # dbsin.f:848-854 opt 39: IREG1..IREG5 = 1 (FVS_Regen_Ingrow = IREG5)
        elseif k == "MISRPTS"
            s.control.dbs_mistoe = true    # dbsin.f opt 18: IDM1/IDM2/IDM3 ⇒ FVS_DM_* summary tables
        elseif haskey(_DBS_WWPB, k) && !s.control.insects_all && !wwpb_ppe_linked(s.variant)
            errgro!(s, 11)                 # dbsin.f:570-576 BMLNKD false (base/exbm.f)
        elseif k == "PPBMMAIN"
            s.control.dbs_bm_main = true   # dbsin.f opt 19: IBMMAIN ⇒ FVS_BM_Main WWPB MAINOUT table
        elseif k == "PPBMTREE"
            s.control.dbs_bm_tree = true   # dbsin.f opt 20: IBMTREE ⇒ FVS_BM_Tree per-size-class detail
        elseif k == "PPBMVOL"
            s.control.dbs_bm_vol = true    # dbsin.f opt 22: IBMVOL ⇒ FVS_BM_Vol per-size-class volume
        elseif k == "PPBMBKP"
            s.control.dbs_bm_bkp = true    # dbsin.f opt 21: IBMBKP ⇒ FVS_BM_BKP beetle-killing-potential
        elseif k == "RDSUM"
            s.control.dbs_rd_sum = true    # dbsin.f opt 34: ⇒ FVS_RD_Sum WRD root-disease summary
        elseif k == "RDDETAIL"
            s.control.dbs_rd_detail = true # dbsin.f opt 35: ⇒ FVS_RD_Det WRD per-species patch detail
        elseif k == "RDBBMORT"
            s.control.dbs_rd_bbmort = true # dbsin.f opt 36 (:827-832) IRD3 = 1 ⇒ FVS_RD_Beetle (DBSRD3, rows from RDBOUT/BBOUT)
        elseif k == "ECONRPTS"
            # dbsin.f opt 30: IDBSECON=2 (summary + harvest tables); field 1 == 1 ⇒ IDBSECON=1 (summary only).
            s.econ === nothing && (s.econ = EconState())
            c = _ec_calc!(s)
            c.dbs_econ = (r.present[1] && round(Int, r.values[1]) == 1) ? Int32(1) : Int32(2)
        end
    end
    # Without DSNOUT the output database is DBSINIT's 'FVSOut.db', opened by the first DBSCASE: `run_keyfile` names it.
    # dbsin.f:356-362: an executed TreeSQL sets MORDAT=.TRUE., so INITRE's "ensure INTREE was called" fallback
    # (initre.f:271) never reads the <stem>.tre file on top of the database trees. Tell the caller.
    return mordat
end

# SNAGFALL (fmin.f:464, opt 9): per-species snag fall-rate parameters. Field 1 = species (SPDECD:
# alpha/FIA/0=all/−group), field 2 = FALLX (rate-of-fall correction, clamp ≥ 0.001), field 3 = ALLDWN
# (snag age by which the last 5% fall, clamp ≥ 0). Only present fields are written, preserving the
# fire_species_props.csv defaults; stored sparsely on FFEParams and read by snag_fall_density.
function _snagfall!(s::StandState, rec::KeywordRecord)
    fs = s.fire; fs === nothing && return
    p = fs.params
    isp = _spdecd_field(s, rec, 1); isp === nothing && return       # SPDECD −999 ⇒ the card is dropped
    has_fx = rec.present[2]; has_ad = rec.present[3]
    fx = max(Float32(rec.values[2]), 0.001f0); ad = max(Float32(rec.values[3]), 0f0)
    if rpt_on(s)                                                    # fmin.f:489, JSP=1 after the loop over all species
        sp = Int32(isp == 0 ? 1 : isp); u = s.variant isa SouthCentralOregon ? -1f0 : nothing    # SO: unset until FMCBA
        cur(d, c) = sp < 0 ? 0f0 : get(d, sp, u === nothing ? coef_col(s.coef, c)[sp] : u)
        xe(s, :fmin, 915, rec.name, spkard(s, rec.fields[1], isp), has_fx ? fx : max(cur(p.snag_fallx_ovr, :snag_fallx), 0.001f0),
           has_ad ? ad : max(cur(p.snag_alldwn_ovr, :snag_alldwn), 0f0))
    end
    isp < 0 && return                                               # a group: no effect (see _ffe_group_psoft! above SNAGBRK)
    (has_fx || has_ad) || return
    setone(sp) = @inbounds begin
        (1 <= sp <= length(s.species.class_codes[:, 1])) || return
        has_fx && (p.snag_fallx_ovr[Int32(sp)] = fx)
        has_ad && (p.snag_alldwn_ovr[Int32(sp)] = ad)
    end
    _each_spdecd(setone, s, isp)
    return
end

# SNAGDCAY (fmin.f:633, opt 11): per-species snag DECAYX (decay-rate multiplier). Field 1 = species
# (SPDECD: alpha/FIA/0=all/−group), field 2 = DECAYX (clamp ≥ 0, fmin.f:643). Only the present field
# is written, preserving the fire_species_props.csv defaults (0.07/0.21/0.35); stored sparsely on
# FFEParams and read by the snag soft-decay transition (snag_summary) + the crown-fall TSOFT (fmscro!).
function _snagdcay!(s::StandState, rec::KeywordRecord)
    fs = s.fire; fs === nothing && return
    p = fs.params
    isp = _spdecd_field(s, rec, 1); isp === nothing && return       # SPDECD −999 ⇒ the card is dropped
    dx = max(Float32(rec.values[2]), 0f0)
    if rpt_on(s)                                                    # fmin.f:649
        sp = Int32(isp == 0 ? 1 : isp)
        xe(s, :fmin, 1115, rec.name, spkard(s, rec.fields[1], isp), rec.present[2] ? dx : isp < 0 ? 0f0 :
           max(get(p.snag_decayx_ovr, sp, s.variant isa SouthCentralOregon ? -1f0 : coef_col(s.coef, :snag_decayx)[sp]), 0f0))
    end
    rec.present[2] || return
    isp < 0 && return                                               # a group: no effect (see _ffe_group_psoft! above SNAGBRK)
    setone(sp) = @inbounds begin
        (1 <= sp <= length(s.species.class_codes[:, 1])) || return
        p.snag_decayx_ovr[Int32(sp)] = dx
    end
    _each_spdecd(setone, s, isp)
    return
end

# A species GROUP on SNAGBRK / FUELPOOL / SNAGPSFT / SNAGFALL / SNAGDCAY: fmin.f tests only `JSP .NE. 0`, so JSP = −g indexes the
# per-species array itself and stores before its first element; the species of the group keep their values. /FMCOM/
# (FMCOM.F77:326-350) fixes what is hit:
#   SNAGPSFT  PSOFT(−g)  = PRDUFF(45−g), the array before PRSNAG and PSOFT (g ≤ 11: decay class 4, size 12−g)
#   FUELPOOL  DKRCLS(−g) = DKR(44−g), an INTEGER 1-4 stored in a REAL (a decay rate of about 0)
#   SNAGBRK   HTX(−g,1)  = HTR1 for g = 1, an unused HTIS slot for g > 1; HTX(−g,k) = HTX(MAXSP−g,k−1) for k = 2-4
#   SNAGFALL  FALLX(−g)  = DSPDBH(MAXSP−g,19), which FMSADD skips (MAXHT = 0) and clears; ALLDWN(−g) is before the common
#   SNAGDCAY  DECAYX(−g) = DBHS(2000−g), a snag slot in use only with more than 1970 snag records
_ffe_group_psoft!(s::StandState, p::FFEParams, g::Int, v::Float32) = (_ensure_prduff!(p, s.variant)[45 - g] = v; nothing)
_ffe_group_dkrcls!(s::StandState, p::FFEParams, g::Int, v::Int32) = (_ensure_dkr!(s, p)[44 - g] = reinterpret(Float32, v); nothing)
_snag_htr1(s::StandState) = (fs = s.fire; fs === nothing || isnan(fs.params.htr1) ? _snag_htr1(s.variant) : fs.params.htr1)
# HTX(JSP,k) as fmin.f reads and stores it (JSP < 0 ⇒ the elements above). An element no one has set is SO's −1, else 0.
_htx_unset(s::StandState) = s.variant isa SouthCentralOregon ? -1f0 : 0f0
function _fm_htx(s::StandState, p::FFEParams, sp::Int, k::Int)::Float32
    u = _htx_unset(s)
    if sp < 0
        k == 1 && return sp == -1 ? _snag_htr1(s) : 0f0
        sp += nspecies(s.variant); k -= 1
    end
    return get(p.snag_htx, Int32(sp), (u, u, u, u))[k]
end
function _fm_htx!(s::StandState, p::FFEParams, sp::Int, k::Int, v::Float32)
    if sp < 0
        k == 1 && (sp == -1 && (p.htr1 = v); return)
        sp += nspecies(s.variant); k -= 1
    end
    u = _htx_unset(s)
    p.snag_htx[Int32(sp)] = Base.setindex(get(p.snag_htx, Int32(sp), (u, u, u, u)), v, k)
    return
end

# SNAGBRK (fmin.f:504, opt 10): per-species snag height-LOSS rates. Field 1 = species (SPDECD), fields
# 2/3 = YRS50 (years to lose 50% height) for HARD/SOFT snags, fields 4/5 = YRS30 (years to reach 30%)
# for HARD/SOFT. Converted to the 4 HTX coefficients FMSNGHT uses (fmin.f:538/546/557/566), with the FVS
# constants HTR1=0.1 (50%-loss calc), HTR2=0.01 (30%-loss calc) and HTXSFT=2.0 (fmvinit.f:114-115). The HTR
# scaling cancels in ffe_snag_height_loss! (which re-applies the same HTR per regime), so the keyword's
# YRS50/YRS30 semantics are preserved. Stored sparsely; empty ⇒ HTX=0 = no height loss (SN/NE default).
function _snagbrk!(s::StandState, rec::KeywordRecord)
    fs = s.fire; fs === nothing && return
    p = fs.params
    # fmin.f:504-600 (opt 10) with the variant's own HTR1/HTR2/HTXSFT (fmvinit.f) — NOT a fixed 0.1: HTR1·HTX only cancels
    # against the height-loss step when both use the same constant, and the product is not bit-exact otherwise (NE HTR1 .015).
    HTR2 = _snag_htr2(s.variant); HTXSFT = _snag_htxsft(s.variant)
    fld(i) = rec.present[i] ? Float32(rec.values[i]) : 0f0
    yi(i) = (x = Float32(trunc(Int, fld(i))); x < 1f0 ? 1f0 : x)            # YRS50/YRS30 = INT(ARRAY), clamp ≥ 1
    y50 = Float32[yi(2), yi(3)]; y30 = Float32[yi(4), yi(5)]                 # REAL YRS50(2), YRS30(2) (fmin.f:39)
    isp = _spdecd_field(s, rec, 1); isp === nothing && return       # SPDECD −999 ⇒ the card is dropped
    # LOG(0.5)/LOG(1 − MIN(0.9, HTX·HTR·HTXSFT)): the years a field left blank stands for
    yrs(r, h) = flog(r) / flog(1f0 - min(0.9f0, h))
    function setone(sp)                                              # HTR1 is read afresh: `SNAGBRK -1` changes it half-way
        # initially HARD snags (fmin.f:539-557)
        if rec.present[2]
            _fm_htx!(s, p, sp, 1, (1f0 - fpow(0.5f0, 1f0 / y50[1])) / _snag_htr1(s))
        else
            h = _fm_htx(s, p, sp, 1); y50[1] = h != 0f0 ? yrs(0.5f0, h * _snag_htr1(s)) : 999f0
        end
        if rec.present[4]
            y30[1] <= y50[1] && (y30[1] = y50[1] + 0.001f0)
            _fm_htx!(s, p, sp, 2, (1f0 - fpow(0.6f0, 1f0 / (y30[1] - y50[1]))) / HTR2)
        else
            h = _fm_htx(s, p, sp, 2); y30[1] = h != 0f0 ? y50[1] + yrs(0.6f0, h * HTR2) : 999f0
        end
        # initially SOFT snags
        if rec.present[3]
            _fm_htx!(s, p, sp, 3, (1f0 - fpow(0.5f0, 1f0 / y50[2])) / (_snag_htr1(s) * HTXSFT))
        else
            h = _fm_htx(s, p, sp, 3); y50[2] = h != 0f0 ? yrs(0.5f0, h * _snag_htr1(s) * HTXSFT) : 999f0
        end
        if rec.present[5]
            y30[2] <= y50[2] && (y30[2] = y50[2] + 0.001f0)
            _fm_htx!(s, p, sp, 4, (1f0 - fpow(0.6f0, 1f0 / (y30[2] - y50[2]))) / (HTR2 * HTXSFT))
        else
            h = _fm_htx(s, p, sp, 4); y30[2] = h != 0f0 ? y50[2] + yrs(0.6f0, h * HTR2 * HTXSFT) : 999f0
        end
    end
    isp < 0 ? setone(isp) : _each_spdecd(setone, s, isp)
    rpt_on(s) && xe(s, :fmin, 1005, rec.name, spkard(s, rec.fields[1], isp), _ifix(y50[1]), _ifix(y50[2]), _ifix(y30[1]), _ifix(y30[2]))
    return
end

# Lazily materialise the per-stand DKR override as a copy of the default decay-rate matrix, so a
# FUELMULT/FUELDCAY keyword modifies a private copy and fmcwd! reads it (an empty matrix ⇒ default).
function _ensure_dkr!(s::StandState, p::FFEParams)
    # the VARIANT's own fmvinit.f DKR table (CS/LS/NE/CR/… differ from the SN `_FM_DKR`): copying SN's table made FUELMULT/FUELDCAY
    # scale/replace the wrong base rates for every non-SN variant (ls/ne fueldcay + fuelmult 390/312 cells)
    size(p.dkr, 1) == 11 || (p.dkr = _dkr_unset(s.variant) ? fill(-1f0, 11, 4) : copy(_fm_dkr_default(s.variant)))
    return p.dkr
end
# SETDECAY (fminit.f:84-89): -1 everywhere until FUELDCAY records the rate it set.
function _ensure_setdecay!(p::FFEParams)
    size(p.setdecay, 1) == 11 || (p.setdecay = fill(-1f0, 11, 4))
    return p.setdecay
end

# FUELMULT (fmin.f:1368, opt 29): multiply the total fuel decay rate of every size class by a per-decay-
# class multiplier (fields 1-4 = decay classes 1-4), capped at 1.0. A blank field leaves that class as-is.
function _fuelmult!(s::StandState, rec::KeywordRecord)
    fs = s.fire; fs === nothing && return
    dkr = _ensure_dkr!(s, fs.params); v = rec.values
    @inbounds for idec in 1:4
        rec.present[idec] || continue
        m = Float32(v[idec])
        for i in 1:11; dkr[i, idec] = min(dkr[i, idec] * m, 1f0); end
    end
    xe(s, :fmin, 2950, rec.name, [rec.present[i] ? Float32(v[i]) : 1f0 for i in 1:4])
    return
end

# FUELDCAY (fmin.f:806, opt 16): set the total decay rate for specific size classes of one decay class.
# Field 1 = decay class ID (clamp 1-4; ID≥5 ⇒ apply class 4's rates to ALL classes), 2 = litter (size 10),
# 3 = duff (11), 4-6 = size classes 1-3, 7 = size classes 4-9. Woody/litter (1-10) capped at 1.0.
function _fueldcay!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    fs = s.fire; fs === nothing && return
    if !rec.present[1]                               # fmin.f:869-872: no decay class ⇒ ERRGRO(.TRUE.,1), keyword ignored
        xw(s, :fmin, 1660, rec.name); errgro!(s, 1; irecnt = kr.record_count); return
    end
    dkr = _ensure_dkr!(s, fs.params); v = rec.values
    id = Int(trunc(v[1])); idec = clamp(id, 1, 4)
    sd = _ensure_setdecay!(fs.params)
    rec.present[2] && (dkr[10, idec] = Float32(v[2]))
    rec.present[3] && (dkr[11, idec] = Float32(v[3]))
    rec.present[4] && (dkr[1, idec]  = Float32(v[4]))
    rec.present[5] && (dkr[2, idec]  = Float32(v[5]))
    rec.present[6] && (dkr[3, idec]  = Float32(v[6]))
    rec.present[7] && (@inbounds for j in 4:9; dkr[j, idec] = Float32(v[7]); end)
    # SETDECAY marks the elements the user set (fmin.f:831-844) so the first-year multipliers skip them
    rec.present[2] && (sd[10, idec] = Float32(v[2]))
    rec.present[3] && (sd[11, idec] = Float32(v[3]))
    rec.present[4] && (sd[1, idec]  = Float32(v[4]))
    rec.present[5] && (sd[2, idec]  = Float32(v[5]))
    rec.present[6] && (sd[3, idec]  = Float32(v[6]))
    rec.present[7] && (@inbounds for j in 4:9; sd[j, idec] = Float32(v[7]); end)
    if id < 5
        @inbounds for i in 1:10; dkr[i, idec] = min(dkr[i, idec], 1f0); end
        xe(s, :fmin, 1650, rec.name, idec, dkr[10, idec], dkr[11, idec], dkr[1:4, idec])
    else                                             # ID≥5: copy class-4 rates to all decay classes (fmin.f:853-863)
        @inbounds for d2 in 1:4, j in 1:11
            dkr[j, d2] = dkr[j, 4]; sd[j, d2] = min(sd[j, 4], 1f0)
        end
        @inbounds for d2 in 1:4, i in 1:10; dkr[i, d2] = min(dkr[i, d2], 1f0); end
        xe(s, :fmin, 1655, rec.name, dkr[10, 4], dkr[11, 4], dkr[1:4, 4])
    end
    return
end

# FUELFOTO (fmin.f:2137-2265, opt 48): PRMS(1)=NINT(ARRAY(1)) photo-series reference (1..32 except 4 and 10, else -1), PRMS(2)=NINT(ARRAY(2)) photo code (< 1 or past the
# reference's last photo ⇒ -1); IDT = 1 (no date field). fmin.f:2256-2263: OPNEW(2548, 2 parms) ONLY when both are valid — otherwise the
# "INCORRECT PHOTO REFERENCE OR PHOTO CODE ... KEYWORD IGNORED" warning (RCDSET 2) and nothing is scheduled. FMCBA reads the LAST one of the first cycle.
function _fuelfoto!(s::StandState, rec::KeywordRecord)
    s.fire === nothing && return
    ref = rec.present[1] ? Int(round(Float32(rec.values[1]), RoundNearestTiesAway)) : -1
    (ref == 4 || ref == 10 || ref < 1 || ref > 32) && (ref = -1)
    code = rec.present[2] ? Int(round(Float32(rec.values[2]), RoundNearestTiesAway)) : -1
    code < 1 && (code = -1)
    (ref > 0 && code > 0 && !haskey(_PHOTO, (ref, code))) && (code = -1)      # the per-reference CASE(n) `IF (NINT(PRMS(2)) .GT. max)` tests
    (ref != -1 && code != -1 && dbg_any(s)) && _tr_fmphotocode(s, ref, code, _PHOTO_CODES[ref][2][code])
    rpt_on(s) && xe(s, :fmin, 4810, rec.name, ref, rpad(ref == -1 ? "UNKNOWN" : _PHOTOREF[ref], 40), code,
                    rpad(ref != -1 && code != -1 ? _PHOTO_CODES[ref][2][code] : "UNKNOWN", 13))
    if ref != -1 && code != -1
        _fmin_opnew!(s, 2548, 1, Float32[ref, code])                           # fmin.f:2256
    else
        rpt(s, "(/'*** FFE MODEL WARNING: INCORRECT PHOTO REFERENCE OR PHOTO CODE ENTERED.  BOTH FIELDS ARE " *
               "REQUIRED.  KEYWORD IGNORED.',/1X)")
        rcdset!(s, 2)                                                           # fmin.f:2257-2262 warning + RCDSET(2,.TRUE.)
    end
    return
end

# FUELINIT (fmin.f:1057-1107, opt 21): initial HARD surface-fuel loadings (tons/ac). PRMS(1:12) = ARRAY where given, else -1
# (fmin.f:1069-1097); IDT = 1; OPNEW(2521, 12 parms). A whole-card activity: FMCBA applies only the LAST not-done one of the
# first cycle (fmcba_stfuel), so two cards do NOT merge.
function _fuelinit!(s::StandState, rec::KeywordRecord)
    s.fire === nothing && return
    xe(s, :fmin, 2110, rec.name, [rec.present[i] ? _raw_field(rec, i) : -1f0 for i in 1:12])
    _fmin_opnew!(s, 2521, 1, Float32[rec.present[i] ? Float32(rec.values[i]) : -1f0 for i in 1:12])
    return
end

# FUELSOFT (fmin.f:2428-2471, opt 53): initial SOFT/rotten surface-fuel loadings, PRMS(1:9) (-1 = not given); IDT = 1;
# OPNEW(2553, 9 parms). Applied by FMCBA like FUELINIT (fmcba_stfuel).
function _fuelsoft!(s::StandState, rec::KeywordRecord)
    s.fire === nothing && return
    xe(s, :fmin, 5310, rec.name, [rec.present[i] ? _raw_field(rec, i) : -1f0 for i in 1:9])
    _fmin_opnew!(s, 2553, 1, Float32[rec.present[i] ? Float32(rec.values[i]) : -1f0 for i in 1:9])
    return
end

# Lazily materialise the per-stand PRDUFF override as an 11×4 matrix of the uniform 0.02 default, so
# DUFFPROD modifies a private copy and fmcwd! reads it (an empty matrix ⇒ the _FM_PRDUFF default).
function _ensure_prduff!(p::FFEParams, v::AbstractVariant)
    size(p.prduff, 1) == 11 || (p.prduff = fill(_dkr_unset(v) ? -1f0 : 0.02f0, 11, 4))
    return p.prduff
end

# DUFFPROD (fmin.f:887, opt 17): proportion of decayed material that goes to duff (vs the air), per size
# class of one decay class. Field 1 = decay class ID (clamp 1-4; ID≥5 ⇒ class-4 values to all), 7 = all
# sizes 1-10, 2 = litter(10), 3-5 = sizes 1-3, 6 = sizes 4-9. Clamped to [0,1] (fmin.f:918-925).
function _duffprod!(s::StandState, rec::KeywordRecord)
    fs = s.fire; fs === nothing && return
    rec.present[1] || (xw(s, :fmin, 1760, rec.name); return)   # no decay class ⇒ ignored
    pd = _ensure_prduff!(fs.params, s.variant); v = rec.values
    id = Int(trunc(v[1])); idec = clamp(id, 1, 4)
    rec.present[7] && (@inbounds for i in 1:10; pd[i, idec] = Float32(v[7]); end)
    rec.present[2] && (pd[10, idec] = Float32(v[2]))
    rec.present[3] && (pd[1, idec]  = Float32(v[3]))
    rec.present[4] && (pd[2, idec]  = Float32(v[4]))
    rec.present[5] && (pd[3, idec]  = Float32(v[5]))
    rec.present[6] && (@inbounds for j in 4:9; pd[j, idec] = Float32(v[6]); end)
    if id <= 4
        @inbounds for i in 1:10; pd[i, idec] = clamp(pd[i, idec], 0f0, 1f0); end
        xe(s, :fmin, 1750, rec.name, idec, pd[10, idec], pd[1:4, idec])
    else                                             # ID≥5: copy class-4 proportions to all decay classes
        @inbounds for d2 in 1:4, i in 1:10; pd[i, d2] = clamp(pd[i, 4], 0f0, 1f0); end
        xe(s, :fmin, 1755, rec.name, pd[10, 4], pd[1:4, 4])
    end
    return
end

# FIRECALC (fmin.f:2293, opt 49, act 2549): PRMS(1:8) default to the model state at keyword time (fminit.f:824-831), then the card's
# fields 2-9 (clamped) replace them. FMUSRFM (`_fmusrfm_update!`) turns the cycle's activity into IFLOGIC/IFMSET/USAV/UBD/ULHV.
function _firecalc!(s::StandState, r::KeywordRecord)
    u = s.fire.user; v = r.values
    idt = r.present[1] ? Int(trunc(v[1])) : 1
    prm = Float32[u.iflogic, u.ifmset, u.usav[1], u.usav[2], u.usav[3], u.ubd[1], u.ubd[2], u.ulhv]
    r.present[2] && (prm[1] = Float32(max(0, min(2, Int(trunc(v[2]))))))
    r.present[3] && (prm[2] = Float32(max(0, min(2, Int(trunc(v[3]))))))
    for (k, j) in ((4, 3), (5, 4), (6, 5), (7, 6), (8, 7), (9, 8))
        r.present[k] && (prm[j] = max(0f0, Float32(v[k])))
    end
    # metric fmin.f:2380-2383 prints them back in metric units
    e = _metric_variant(s.variant) ? Float32[prm[3] / M_TO_FT, prm[4] / M_TO_FT, prm[5] / M_TO_FT, prm[6] * (LB_TO_KG / FT3_TO_M3),
                                             prm[7] * (LB_TO_KG / FT3_TO_M3), prm[8] / (BTU_TO_KJ / LB_TO_KG)] : prm[3:8]
    xe(s, :fmin, 4910, r.name, idt, _ifix(prm[1]), _ifix(prm[2]), e)
    _fmin_opnew!(s, 2549, idt, prm)
    return
end

# DEFULMOD (fmin.f:1795, opt 39, act 2539): define/alter a fuel model. Field 2 = model#; fields 3-7 =
# PRMS(2-6) = dead 1/10/100-hr SAV, live SAV, dead 1-hr load; a SUPPLEMENTAL record (7×F10) = PRMS(7-13) =
# dead 10/100-hr load, live-woody load, depth, mext, live-herb SAV, live-herb load. −1/blank = keep the
# standard model's value. Stores the resolved (load, sav, depth, mext) override read by fuel_model_resolved.
function _defulmod!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    fs = s.fire; fs === nothing && return
    # fmin.f:1795-1960: IDT = field 1 when ≥ 0 (a 0 date is every cycle), the supplemental record is read for the PRMS(7:13) fields; the
    # activity (2539) is evaluated by FMBURN in its cycle (`_fmburn_acts!`) — the SURFVL/FMLOAD table changes only from that date on.
    v = rec.values
    idt = (rec.present[1] && v[1] >= 0f0) ? Int(trunc(v[1])) : 1
    sup = read_f10_err!(kr, 7; blank = -1f0)               # READ(IREAD,'(7A10)') + F10.0 per non-blank field, ERR=3901
    bad() = (_fmkeydmp(s, rec, kr); errgro!(s, 4); nothing)
    sup === nothing && return bad()                        # label 3901
    bad2() = (xw(s, :fmin, 3911, rec.name, kr.record_count - 1, kr.record_count); bad())   # fmin.f:1948
    # MXDFMD = 256. A blank model number leaves IFMD unset (0): SURFVL(0,·) and FMLOAD(0,·) hold no fuel ⇒ ERRGRO 4 as well.
    model = rec.present[2] ? Int(trunc(v[2])) : 0
    (1 <= model <= 256) || return bad2()
    load, sav, depth, mext = fuel_model_resolved(s, model)
    p = fill(-1f0, 13); p[1] = Float32(model)
    # PRMS(2:6): the card's value, else the model's CURRENT table value at keyword time (fmin.f:1862-1888)
    # BC and ON enter S/V per metre, loads in kg/m² and the depth in metres (metric/fire/base/fmin.f:1845-1915)
    met = _metric_variant(s.variant)
    usav(x) = met ? x / M_TO_FT : x; uload(x) = met ? x * FT2_TO_M2 / LB_TO_KG : x; udep(x) = met ? x * M_TO_FT : x
    for i in 2:4; p[i] = rec.present[i + 1] ? usav(Float32(v[i + 1])) : sav[1, i - 1]; end
    p[5] = rec.present[6] ? usav(Float32(v[6])) : sav[2, 1]
    p[6] = rec.present[7] ? uload(Float32(v[7])) : load[1, 1]
    # PRMS(7:13) of the record; a negative or blank one is the model's current value (fmin.f:1864-1895)
    cur = (load[1, 2], load[1, 3], load[2, 1], depth, mext, sav[2, 2], load[2, 2])
    conv = (uload, uload, uload, udep, identity, usav, uload)
    for j in 1:7; p[6 + j] = sup[j] < 0f0 ? cur[j] : conv[j](sup[j])::Float32; end
    # fmin.f:1899-1925: S/V ≥ 0, some fuel, depth > 0, 0 ≤ moisture of extinction ≤ 1, else ERRGRO 4 and no activity
    ok = !any(<(0f0), @view p[2:5])
    ok = ok && !(p[6] + p[7] + p[8] + p[9] + p[13] < 0.0001f0)
    (ok && p[10] <= 0f0) && (ok = false)
    ((ok && p[11] < 0f0) || p[11] > 1f0) && (ok = false)
    ok || return bad2()
    e = p[[2, 3, 4, 5, 12, 6, 7, 8, 9, 13, 10]]
    met && (e = vcat(e[1:5] ./ FT_TO_M, e[6:10] .* LB_TO_KG ./ FT2_TO_M2, e[11] * FT_TO_M))
    xe(s, :fmin, 3910, rec.name, idt, model, e, p[11])
    _fmin_opnew!(s, 2539, idt, p)
    return
end

"""
    opexpn_copies!(s)

OPEXPN (base/opexpn.f:50-243) for every activity store, when events or a caller of the library may schedule activities during the
run: an activity dated ≤ 0 is taken out and copied once per cycle, dated IY(ICYC), behind the dated ones, as FVS does. What is
scheduled later is appended (OPSCHD, OPADD: ISEQDN+1) and so follows the copies of its date. (Without either the consumers treat a
date ≤ 0 as an activity of every cycle behind the dated ones, which is the same.)

If no activity at all has a date, FVS sets ISEQDN before it makes the copies (opexpn.f:47 against :243): the copies of cycle `q`
have ISEQ (q-1)·n + ip, `ip` the place among the `n` activities of the keyword file, and what the run schedules counts on from n+1.
OPDONE and OPADD count there too, so an event's activity comes before copies of its date only if earlier activities were not done
(fire cards without a fire). The report store (io/opcom.jl) has these numbers and FVS's sort; `_op_order!` puts the engine's lists in its order.
"""
function opexpn_copies!(s::StandState)
    c = s.control; ex = c.ev_x
    silent = _mrep(s) !== nothing && haskey(_mrep(s).e, :silent)
    (isempty(c.conditionals) && ex.api === nothing) && (silent && (ex.mrep = nothing); return)
    S = _act_stores(s); pa = ex.parms_acts; sched = c.schedule
    dated(x) = trunc(Int, x) > 0
    ncyc = Int(c.ncycle_eff)
    lone = !any(st -> any(x -> dated(st.date(x)), st.v), S) && !any(a -> a.idt > 0, pa) &&
           !(s.dftm isa DftmState && any(>(0), s.dftm.mansched_years)) && !(s.mpb isa MpbState && any(>(0), s.mpb.outbreak_years)) &&
           (s.fire === nothing || isempty(s.fire.snaginit)) && !(s.wwpb isa WwpbState && any(r -> r.idt > 0, s.wwpb.outreqs))      # (SNAGINIT is dated cycle 1)
    silent && !lone && (ex.mrep = nothing)
    L0 = length(sched); isund = [a.year <= 0 for a in sched]
    if !isempty(pa)                                                      # `pos`: the cards read before it, now in the new order of the schedule
        nd = count(!, isund); nu = L0 - nd; d(p) = count(i -> !isund[i], 1:min(p, L0)); u(p) = count(i -> isund[i], 1:min(p, L0))
        und = [a for a in pa if a.idt <= 0]; rest = [merge(a, (pos = d(a.pos),)) for a in pa if a.idt > 0]
        empty!(pa); append!(pa, rest)
        for q in 1:ncyc, a in und
            push!(pa, merge(a, (idt = Int32(run_dated(cycle_year_at(c, q - 1))), pos = nd + (q - 1) * nu + u(a.pos))))
        end
    end
    for st in S
        v = st.v
        und = [i for i in eachindex(v) if !dated(st.date(v[i]))]; isempty(und) && continue
        sort!(und; by = i -> trunc(Int, st.date(v[i])))                  # stable: OPSORT by date, then card
        orig = [v[i] for i in und]
        k0 = max(length(v), Int(c.acts.seq)); deleteat!(v, sort(und)); st.flags === nothing || deleteat!(st.flags, sort(und))
        for q in 1:ncyc, x in orig
            k0 += 1; y = st.fresh(x, k0)
            (v === c.acts.resage || v === c.acts.ccadj) && (y = ScheduledActivity(y.year, y.icflag, (y.params[1], Float32(k0), y.params[3:6]...), y.aux))
            push!(v, st.put(y, run_dated(Int(cycle_year_at(c, q - 1))))); st.flags === nothing || push!(st.flags, false)
        end
        c.acts.seq = max(c.acts.seq, oftype(c.acts.seq, k0))
    end
    ex.act_undated = lone
    return
end

_seq_get(x::Union{FFEAct,ListActivity,EconEvent}) = Int(x.seq)
_seq_put(x::Union{FFEAct,EconEvent}, q) = (x.seq = Int32(q); x)
_seq_put(x::ListActivity, q) = ListActivity(x.code, x.idt, x.params, Int32(q))
_seq_get(x::ScheduledActivity) = Int(x.params[2])                         # RESETAGE, CCADJ
_seq_put(x::ScheduledActivity, q) = ScheduledActivity(x.year, x.icflag, (x.params[1], Float32(q), x.params[3:6]...), x.aux)

"""
    _op_order!(s)

After an OPSORT of a file in which no card has a date (`opexpn_copies!`): the entries of one date in each of the engine's lists come in the order that
IOPSRT has them in, those of the lists that keep a number of their own (`seq`) get their numbers in it. Numbers can be equal, and then the order is what
FVS's sort makes of it. An entry is found by its code, its date and the most equal parameters.
"""
function _op_order!(s::StandState)
    s.control.ev_x.act_undated || return
    o = _opcom(s); o === nothing && return
    c = s.control; now = Int(cycle_year_at(c, Int(c.cycle)))
    days = Dict{Int,Vector{Int}}()                                        # date => its activities as sorted
    for p in 1:o.imgl-1
        k = Int(o.iopsrt[p]); d = Int(o.idate[k])
        (d >= now && o.iact[k, 4] >= 0 && o.iact[k, 2] >= 0) && push!(get!(() -> Int[], days, d), k)      # (a PARMS card has no entry before its evaluation)
    end
    for S in _act_stores(s)
        v = S.v; at = Dict{Int,Vector{Int}}()
        for (i, x) in enumerate(v)
            d = trunc(Int, S.date(x)); (d > 0 && any(!=(0), S.code(x))) && push!(get!(() -> Int[], at, Int(expn_date(c, d))), i)
        end
        num = !isempty(v) && (applicable(_seq_get, v[1]) && !(v[1] isa ScheduledActivity) || v === c.acts.resage || v === c.acts.ccadj)
        num = num || (!isempty(v) && s.mistletoe isa MistletoeState && v === s.mistletoe.acts)
        for (d, is) in at
            (length(is) > 1 && haskey(days, d)) || continue
            left = copy(is); ord = Int[]
            for k in days[d]
                best = 0; top = -1; i1 = Int(o.iact[k, 2]); prm = i1 == 0 ? Float32[] : view(o.parms, i1:Int(o.iact[k, 3]))
                for (j, i) in enumerate(left)
                    Int(o.iact[k, 1]) in S.code(v[i]) || continue
                    n = count(((a, b),) -> isequal(Float32(a), b), zip(S.prm(v[i]), prm))
                    n > top && (best = j; top = n)
                end
                best > 0 && push!(ord, popat!(left, best))
            end
            to = sort(ord); to == ord && !num && continue
            if num
                q = sort!([_seq_get(v[i]) for i in ord])
                for (i, n) in zip(ord, q); v[i] = _seq_put(v[i], n); end
            else
                v[to] = v[ord]; S.flags === nothing || (S.flags[to] = S.flags[ord])
            end
        end
    end
    s.fire === nothing || _fire_sync!(s.fire)
    return
end

# OPEXPN (fvs.f:155, after the keywords; opexpn.f:50-100) for SIMFIRE: a base SIMFIRE dated ≤ 0 becomes one fire per
# cycle, dated IY(ICYC) and sequenced after the originals of that date (MEASURED FVSie_up SIMFIRE 0.0: 2007, 2017, 2027).
function opexpn_fire!(s::StandState)
    fs = s.fire
    fs === nothing && return
    for (i, e) in enumerate(fs.fire_schedule)              # a cycle number becomes that cycle's year (opexpn.f:40-44)
        1f0 <= e[1] <= MAXCYC && (fs.fire_schedule[i] = (Float32(expn_date(s.control, Int(e[1]))), e[2], e[3], e[4], e[5], e[6], e[7]))
    end
    _fire_sync!(fs)
    any(e -> e[1] <= 0f0 && !isnan(e[2]), fs.fire_schedule) || return
    every = [e for e in fs.fire_schedule if e[1] <= 0f0 && !isnan(e[2])]
    filter!(e -> !(e[1] <= 0f0 && !isnan(e[2])), fs.fire_schedule)
    for ic in 0:(Int(s.control.ncycle_eff) - 1), e in every
        push!(fs.fire_schedule, (Float32(cycle_year_at(s.control, ic)), e[2], e[3], e[4], e[5], e[6], e[7]))
    end
    _fire_sync!(fs)
    return
end

# OPEXPN (base/opexpn.f, fvs.f:155) for the establishment activities whose ESNUTR consumers walk the schedule by date and
# keep a per-activity done/deleted status: TALLY/TALLYONE/TALLYTWO (427-429), STOCKADJ (440), SPECMULT (95), HTADJ (442), SPROUT (450).
# An activity dated ≤ 0 is removed and copied once per cycle, dated IY(ICYC), appended after every keyword-time activity
# (STEP04-05: the copies take ISEQ beyond the originals, so OPSORT puts them after a same-year dated card), cycle by
# cycle in the originals' (date, input) order. MEASURED FVSie_up: STOCKADJ 0 0.3 + STOCKADJ 2017 0.9 ⇒ 0.3 every cycle;
# TALLY 0 2000 ⇒ "DONE IN 2016", the 2017 copy "DELETED OR CANCELED", tallies at 2026 and 2036.
const _OPEXPN_ESTAB = (Int32(95), Int32(427), Int32(428), Int32(429), Int32(440), Int32(442), Int32(450))
function opexpn_estab!(s::StandState)
    at = s.estab.addtrees; undated = [a for a in at if a.idt <= 0]            # ADDTREES
    filter!(a -> a.idt > 0, at)
    for ic in 0:(Int(s.control.ncycle_eff) - 1), a in undated
        push!(at, AddTreesActivity(run_dated(Int32(cycle_year_at(s.control, ic))), a.iyr1, a.cmdln, false))
    end
    sched = s.control.schedule
    every = [(Int(a.year), i) for (i, a) in enumerate(sched) if a.icflag in _OPEXPN_ESTAB && a.year <= 0]
    isempty(every) && return
    sort!(every)
    orig = [sched[i] for (_, i) in every]
    deleteat!(sched, sort!([i for (_, i) in every]))
    for ic in 0:(Int(s.control.ncycle_eff) - 1), a in orig
        push!(sched, ScheduledActivity(Int32(run_dated(cycle_year_at(s.control, ic))), a.icflag, a.params, a.aux))
    end
    return
end

# … and the same for the (date, code, parameters) lists of the blister rust and root disease models: a date ≤ 0 becomes one
# activity per cycle, dated IY(ICYC), after every dated one.
function opexpn_acts!(s::StandState, acts::Vector, done::Vector{Bool})
    every = sort!([(Int(a[1]), i) for (i, a) in enumerate(acts) if a[1] <= 0])
    isempty(every) && return
    orig = [acts[i] for (_, i) in every]
    deleteat!(acts, sort!([i for (_, i) in every]))
    for ic in 0:(Int(s.control.ncycle_eff) - 1), a in orig
        push!(acts, (run_dated(Int(cycle_year_at(s.control, ic))), a[2], a[3]))
    end
    resize!(done, length(acts)); fill!(done, false)
    return
end

# ECON's SPECCST and SPECRVN may be undated too (STRTECON and PRETEND are not: ecin.f takes MAX(1, date)).
function opexpn_econ!(s::StandState)
    c = s.econ === nothing ? nothing : s.econ.calc
    (c === nothing || all(e -> e.date > 0, c.events)) && return
    every = sort([e for e in c.events if e.date <= 0]; by = e -> (e.date, e.seq))
    filter!(e -> e.date > 0, c.events); n = maximum(e -> Int(e.seq), every; init = 0) + length(c.events) + length(every)
    for ic in 0:(Int(s.control.ncycle_eff) - 1), e in every
        push!(c.events, EconEvent(e.code, Int32(run_dated(cycle_year_at(s.control, ic))), Int32(n += 1), e.params, Int32(0)))
    end
    return
end

# Order the scheduled SIMFIREs and keep the scalars in sync with the earliest pending fire for any legacy single-fire read
# (an empty schedule clears fire_year — e.g. once an IF block took the only SIMFIRE as an event activity).
function _fire_sync!(fs)
    any(e -> 1f0 <= e[1] <= MAXCYC, fs.fire_schedule) || sort!(fs.fire_schedule; by = first)     # (cycle numbers: opexpn_fire! first)
    if isempty(fs.fire_schedule)
        fs.fire_year = Int32(0)
    else
        ev = fs.fire_schedule[1]
        fs.fire_year = Int32(ev[1]); fs.swind = ev[2]; fs.fmois = Int32(ev[3])
        fs.atemp = ev[4]; fs.mortcode = Int32(ev[5]); fs.psburn = ev[6]; fs.burnseas = Int32(ev[7])
    end
    return
end

"""
    fmvinit_snag_htx(variant, coef, sp) -> NTuple{4,Float32} or nothing

FMVINIT's HTX(KSP,1:4) snag height-loss multipliers for species `sp` — set in every build (fminit.f calls FMVINIT whether
or not FMIN is used), read by FMSNGHT for the FFE snags and the SVS snags alike. `nothing` = no entry: SN/CS keep HTX 0
(no loss); SO leaves −1 for FMCBA / SVSTART's SNGCOE to fill per forest (_so_snag_params!, svs.jl).
- LS / ON (fire/ls/fmvinit.f:823-875): per snag class (class1 3.0, class2 1.0, class3/4 0, class5 0.65, class6 0.45,
  hemlock sp12 0) — the coef :snag_htx column. NE (ne/fmvinit.f:1221): 1.0 for all species (NE was once mis-assumed
  HTX=0 ⇒ snags never shrank ⇒ StandDead carbon ran high — S94/#102).
- EM (em/fmvinit.f): 0.9/1.0/1.1 per species (HTR1 0.0228, HTR2 0.01, HTXSFT 2) — EM snags lose height every year
  (LP input cohort 196378260020004: live 51.5→40.4 ft by 2022, jl held 53.6).
- ie/kt/ci/tt/ut/ak/… fmvinit.f: the west_ffe.jl tables.
- NC / OC (nc/fmvinit.f:278-283, oc/fmvinit.f:481-490): HTX(I,1)=HTX(I,3)=1, HTX(I,2)=HTX(I,4)=0 (HTR1 0.03406, HTR2 0.01,
  HTXSFT 10): loss at HTR1 down to 50 % of HTD, then none (FMSNGHT CASE DEFAULT). MEASURED FVSnc_g16 23660512010900
  simfire FVS_SnagDet 2011 (fire snags 44.11→37.09 ft live) and FVSoc_tiered 30193600010497 2018 (48.9→41.1 ft).
- WS / CA (ws/fmvinit.f:221-225, ca/fmvinit.f:483-488): the same 1/0/1/0, except WS singleleaf pinyon etc. sp 12 (0.0978),
  21 (0.0462) and 41 (1.0) (ws/fmvinit.f:371-373/484-486/598-600). MEASURED FVSws_g16 1123894228290487 2031.
- bm/ec/pn/op/wc fmvinit.f: 1.0 for every species ⇒ FMSNGHT takes the FMR6HTLS random loss.
"""
function fmvinit_snag_htx(v, coef, sp::Integer)::Union{Nothing,NTuple{4,Float32}}
    if _ls_ffe(v)      # ON links fire/ls/fmvinit.f
        htxcol = coef_col(coef, :snag_htx)
        sp <= length(htxcol) || return nothing
        h = htxcol[sp]; return (h, h, h, h)
    elseif v isa Northeast
        return (1f0, 1f0, 1f0, 1f0)
    elseif v isa EasternMontana
        h = EM_FM_HTX[sp]; return (h, h, h, h)
    elseif (tab = _ffe_west_htx(v)) !== nothing
        return sp <= length(tab) ? tab[sp] : nothing
    elseif v isa Klamath || v isa OregonCoast
        return (1f0, 0f0, 1f0, 0f0)
    elseif v isa WestSierra || v isa CentralCalifornia
        ws = v isa WestSierra
        h = ws && sp == 12 ? 0.0978f0 : ws && sp == 21 ? 0.0462f0 : ws && sp == 41 ? 1f0 : -1f0
        return h >= 0f0 ? (h, h, h, h) : (1f0, 0f0, 1f0, 0f0)
    elseif r6_ffe_code(v) !== :none && !(v isa SouthCentralOregon)
        return (1f0, 1f0, 1f0, 1f0)
    end
    return nothing
end

# OPNEW of an FMIN activity: the engine's list and the report's store.
_fmin_opnew!(s::StandState, code::Integer, idt::Integer, prm::Vector{Float32}) = (op_new!(s, idt, code, prm); ffe_schedule!(s, code, idt, prm))
# fmin.f:56-87 PHOTOREF
const _PHOTOREF = ["Fischer INT-96", "Fischer INT-97", "Fischer INT-98", "", "Koski and Fischer INT-46", "Maxwell and Ward PNW-52",
    "Blonski and Schramel PSW-56", "Maxwell and Ward PNW-105", "Ottmar and Hardy PNW-GTR-231", "", "Maxwell A-89-6-82",
    "Southwestern region compilation", "Maxwell and Ward PNW-51", "Ottmar and others Volume I", "Ottmar and others Volume I",
    "Ottmar and Vihnanek Volume II / IIa", "Ottmar and others Volume III", "Ottmar and others Volume V / Va",
    "Ottmar and others Volume VI / VIa", "Maxwell A-89-1-90", "Ottmar and others Volume IV", "Wright and others PNW-GTR-545",
    "Ottmar and others PNW-GTR-258", "Lynch and Horton NA-FR-25", "Wilcox and others NA-FR-22", "Scholl and Waldrop GTR-SRS-26",
    "Ottmar and others Volume VII", "Maxwell and Ward PNW-95", "Sanders and Van Lear GTR-SE-49", "Wade and others GTR-SE-82",
    "Blank GTR-NC-77", "Popp and Lundquist RMRS-GTR-172"]
"""
    kw_fmin!(s, rec, kr)

Parse the FMIN Fire & Fuels keyword block (read to END, like ESTAB) and activate the FFE. Every keyword of
fmin.f's TABLE (54; BC and ON 56) has a branch below, in which `xe` writes the reader's echo on the main report. A name outside the TABLE is FVS01 (fmin.f:127-130 FNDKEY miss ⇒ ERRGRO(.TRUE.,1)).
"""
function kw_fmin!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    if s.fire === nothing
        s.fire = FireState()
        cfim_init!(s.control.cfim, s.variant)
        # so/fmvinit.f:240-241 PBSOFT = PBSMAL = -1 ("unset"): so/fmcba.f resolves them per forest at FMCBA
        # (California 1.0/0.9, Oregon 0/0) unless SNAGPBN set them — see _so_snag_params!.
        s.variant isa SouthCentralOregon && (s.fire.params.pb_soft = -1f0; s.fire.params.pb_smal = -1f0)
        # fminit.f:910-915: ICMETRC = 1 (metric t/ha carbon) for the Canadian builds ON/BC, 0 elsewhere.
        _metric_variant(s.variant) && (s.control.carbon_units = Int32(1))
        ffe_schedule_db_fuels!(s)          # DB FUEL_* activities OPNEW'd before this FMIN (dbsstandin.f:1069-1075)
    end
    fs = s.fire
    fs.active = true
    # FMVINIT: LS + NE snags LOSE HEIGHT over time (SN/CS keep HTX=0 — no loss). LS = per-snag-class HTX
    # (ls/fmvinit.f:823-875: class1=3.0, class2=1.0, class3/4=0, class5=0.65, class6=0.45, hemlock sp12=0);
    # NE = 1.0 for ALL species (ne/fmvinit.f:1221). Seed the per-species defaults so ffe_snag_height_loss!
    # (FMSNGHT, with the variant HTR1) AND the snag bole-volume truncation (FMSVOL at the current height) run;
    # a later SNAGBRK keyword overrides specific species. (NE was previously mis-assumed HTX=0 ⇒ snags never
    # shrank ⇒ StandDead carbon ran high — S94/#102.)
    if isempty(fs.params.snag_htx)
        @inbounds for sp in 1:nspecies(s.variant)
            h = fmvinit_snag_htx(s.variant, s.coef, sp)
            h === nothing || (fs.params.snag_htx[Int32(sp)] = h)
        end
        s.variant isa EasternMontana && (fs.params.pb_size = 10f0)   # em/fmvinit.f:490 PBSIZE=10 (SN default 12)
        # bm/ec/pn/op/wc fmvinit.f PBSOFT = PBSMAL = 0 ⇒ FMSFALL computes no post-burn fall rates (RSOFT = RSMAL = 0,
        # fmsfall.f:25-38 `IF (PBSOFT .GT. 0.0)`); the 1.0/0.9 defaults are the SN/interior/California values.
        if r6_ffe_code(s.variant) !== :none && !(s.variant isa SouthCentralOregon) && _ffe_west_htx(s.variant) === nothing
            fs.params.pb_soft = 0f0; fs.params.pb_smal = 0f0
        end
        if s.variant isa SoutheastAlaska
            # ak/fmvinit.f:472-476: PBSCOR 0, PBSOFT 0, PBSMAL 0, PBSIZE 12, PBTIME 7 — NO post-burn accelerated
            # snag fall (the SN defaults PBSOFT 1 / PBSMAL 0.9 felled the 2003-fire snags within PBTIME).
            fs.params.pb_soft = 0f0; fs.params.pb_smal = 0f0; fs.params.pb_scor = 0f0
            fs.params.pb_size = 12f0; fs.params.pb_time = 7f0
        end
    end
    while true
        r = read_keyword!(kr; fmin = true, ldebug = false)
        blk_stop!(s, kr, r) && continue
        r.status == KW_EOF && break
        k = strip(r.name)
        # canada metric fmin.f (metric/fire/base/fmin.f — linked by BOTH ON and BC): tonnes/ha, cm, m, km/h, degC fields ->
        # imperial in place. BC was missing: MEASURED FVSbc_up YSM029-265 POTFTEMP 59.9 (°C ⇒ 139.82 °F): FVS_PotFire_Cond_Metric
        # and FVS_PotFire_Metric differ from jl's unconverted 59.9 °F.
        _metric_variant(s.variant) && (_rpt_card!(s, kr, deepcopy(r)); _on_metric_decode!(r))     # KEYDMP shows ARRAY as read
        isempty(k) && continue
        if r.status == KW_PARMS && haskey(_FMIN_PARMS, k)  # fmin.f OPNEWC branches
            kw_parms!(s, r, kr, k)                         # (inside IF…THEN the enclosing FMIN capture takes it)
            s.control.fatal && return                      # fmin.f: IRTNCD ≠ 0 after OPNEWC ⇒ RETURN
            continue
        end
        if k == "END"
            xe(s, :fmin, 210, r.name)
            break
        elseif k == "SIMFIRE"                              # fire event + conditions (fmin.f:292-360)
            v = r.values
            # Field 1 = IDT (DATE or CYCLE), default 1 (fmin.f:309-310 IDT=1; LNOTBK(1)⇒ARRAY(1)). A value
            # ≤ MAXCYC is a 1-based CYCLE number, converted to that cycle's start year (opexpn.f:40-44
            # IY1.LE.MAXCYC ⇒ IY(IY1)); otherwise it is a calendar year. So a no-param SIMFIRE (s10_fire)
            # fires in cycle 1 (= the inventory year), not "never". Each SIMFIRE is its own OPNEW activity,
            # so >1 keyword schedules >1 fire (fire_repeat 2000+2020) — push each onto fire_schedule.
            idt = r.present[1] ? _ifix(v[1]) : 1
            # FVS IDT cycle numbers are 1-based; jl `cycle_year_at` is 0-based ⇒ cycle IDT → index IDT-1.
            # Between a THEN and its ENDIF the field is the delay after the event (OPNEW under LOPEVN — no OPEXPN conversion).
            fyear = idt                                    # (opexpn_fire! turns a cycle number into its year)
            # Resolve each condition with the FVS default (fmin.f:325-330 PRMS preset), overridden when present.
            # metric builds (BC/ON link metric/fire/base/fmin.f:334-336): the wind field is km/h (PRMS(1)=ARRAY(2)·KMtoMI)
            # and the temperature °C (PRMS(3)=ARRAY(4)·CtoF1+CtoF2); the blank-field presets stay 20 mi/h / 70 °F.
            met = _metric_variant(s.variant)
            swind    = r.present[2] ? (met ? Float32(v[2]) * 0.6214f0 : Float32(v[2])) : 20f0   # SWIND  = PRMS(1)
            # FMOIS = INT(PRMS(2)). FVS's FMMOIS only sets the moisture for codes 1..4; for any
            # other code (0, or out-of-range like the 9 in fire_fuel9) it is a NO-OP, leaving the
            # moisture at its last value. Kept as the sentinel 0 and resolved at the burn (fire_burn_moisture):
            # the per-cycle PotFire MODERATE pass (FMOIS=3) in a later cycle, the never-set zeros in the first.
            fmois    = r.present[3] ? (local fc = Int32(nint(v[3])); (Int32(1) <= fc <= Int32(4)) ? fc : Int32(0)) : Int32(1)
            atemp    = r.present[4] ? Float32(trunc(met ? Float32(v[4]) * 1.8f0 + 32f0 : Float32(v[4]))) : 70f0   # ATEMP = INT(PRMS(3))
            mortcode = r.present[5] ? clamp(Int32(nint(v[5])), Int32(0), Int32(1)) : Int32(1)   # MKODE = PRMS(4)
            psburn   = r.present[6] ? clamp(Float32(v[6]), 0f0, 100f0) : 100f0      # PSBURN = PRMS(5)
            burnseas = r.present[7] ? clamp(Int32(nint(v[7])), Int32(1), Int32(4)) : Int32(1)   # BURNSEAS = PRMS(6)
            prm = (swind, r.present[3] ? Float32(v[3]) : 1f0, r.present[4] ? (met ? Float32(v[4]) * 1.8f0 + 32f0 : Float32(v[4])) : 70f0,
                   r.present[5] ? clamp(Float32(v[5]), 0f0, 1f0) : 1f0, psburn, r.present[7] ? clamp(Float32(v[7]), 1f0, 4f0) : 1f0)
            xe(s, :fmin, 610, r.name, idt, met ? prm[1] * MI_TO_KM : prm[1], prm[2], met ? prm[3] * 0.554f0 + -17.7f0 : prm[3], prm[4:6])
            op_new!(s, idt, 2506, prm)
            push!(fs.fire_schedule, (Float32(fyear), swind, Float32(fmois), atemp,
                                     Float32(mortcode), psburn, Float32(burnseas)))
            s.control.ev_open isa EvOpen || _fire_sync!(fs)          # of an event: `_ev_capture!` takes the last entry
        elseif k == "FLAMEADJ"                             # schedule act 2507 (fmin.f:365-440); consumed by FMBURN per cycle
            v = r.values
            idt = r.present[1] ? _ifix(v[1]) : 1
            prm = Float32[1f0, -1f0, -1f0, -1f0]; np = 3
            r.present[2] && (prm[1] = Float32(v[2]))              # PRMS(1) flame-length multiplier
            # metric/fire/base/fmin.f (BC/ON): FLAME and SCH are read in metres and multiplied by MtoFT (3.28084)
            mtf = _metric_variant(s.variant) ? 3.28084f0 : 1f0
            r.present[3] && (prm[2] = Float32(v[3]) * mtf)         # PRMS(2) flame length (ft), −1 = computed
            r.present[4] && (prm[3] = Float32(v[4]))              # PRMS(3) % crowning, −1 = modelled
            r.present[5] && (prm[4] = Float32(v[5]) * mtf; np = 4)   # PRMS(4) scorch height (ft)
            prm[1] < 0f0 && (prm[1] = 1f0)
            prm[2] < 0f0 && (prm[2] = -1f0)
            prm[3] < 0f0 && (prm[3] = -1f0)
            prm[3] > 100f0 && (prm[3] = 100f0)
            _m(x) = _metric_variant(s.variant) ? x * FT_TO_M : x
            prm[2] > 0f0 ? xe(s, :fmin, 717, r.name, idt, _m(prm[2])) : xe(s, :fmin, 719, r.name, idt, prm[1])
            prm[3] == -1f0 ? xe(s, :fmin, 721) : xe(s, :fmin, 722, prm[3])
            np >= 4 && xe(s, :fmin, 723, _m(prm[4]))
            _fmin_opnew!(s, 2507, idt, prm[1:np])
        elseif k == "CARBREPT"                             # request the FFE Stand Carbon Report (fmcrbout.f)
            s.control.carbon_report_on = true; gen_id!(s, :carb)
            xe(s, :fmin, 4410, r.name)
        elseif k == "POTFIRE"                              # request the Potential Fire report (fmpofl.f)
            s.control.potfire_report_on = true; gen_id!(s, :pot)
            xe(s, :fmin, 810, r.name)
        elseif k == "CANFPROF"                             # FFE Canopy Fuels Profile table (fmin.f opt 47 → ICANPR)
            s.control.dbs_canprofile = true
            xe(s, :fmin, 4710, r.name)
        elseif k == "CARBCALC"                             # FLD1 method 0=FFE*/1=Jenkins, FLD2 units 0=US-t/ac*/1=t-ha/2=t-ac
            r.present[1] && (s.control.carbon_method = Int32(clamp(nint(r.values[1]), 0, 1)))
            r.present[2] && (s.control.carbon_units  = Int32(clamp(nint(r.values[2]), 0, 2)))
            r.present[3] && (fs.user.crdcay = max(0f0, min(1f0, Float32(r.values[3]))))               # CRDCAY (fmin.f:2105)
            if r.present[4] || r.present[5]                                                           # CDBRK(1:2) (fmin.f:2106-2107)
                c1, c2 = fs.user.cdbrk
                cm = _metric_variant(s.variant) ? CM_TO_IN : 1f0                                       # metric fmin.f:2106-2107
                r.present[4] && (c1 = max(0f0, min(999f0, Float32(r.values[4]))) * cm)
                r.present[5] && (c2 = max(0f0, min(999f0, Float32(r.values[5]))) * cm)
                fs.user.cdbrk = (c1, c2)
            end
            xe(s, :fmin, 4610, r.name, s.control.carbon_method, s.control.carbon_units, fs.user.crdcay,
               _metric_variant(s.variant) ? fs.user.cdbrk .* IN_TO_CM : fs.user.cdbrk)
        elseif k == "FMORTMLT"                             # fire-caused mortality multiplier (fmin.f:2506)
            kw_mult!(s, r, :fmort; kr = kr)
        elseif k == "SNAGFALL"                             # per-species snag fall rates (fmin.f:464, opt 9)
            _snagfall!(s, r)
        elseif k == "SNAGDCAY"                             # per-species snag DECAYX (fmin.f:633, opt 11)
            _snagdcay!(s, r)
        elseif k == "SNAGBRK"                              # per-species snag height-loss HTX (fmin.f:504, opt 10)
            _snagbrk!(s, r)
        elseif k == "FUELMULT"                             # fuel decay-rate multiplier (fmin.f:1368, opt 29)
            _fuelmult!(s, r)
        elseif k == "FUELDCAY"                             # fuel decay-rate set (fmin.f:806, opt 16)
            _fueldcay!(s, r, kr)
        elseif k == "DUFFPROD"                             # proportion of decay → duff (fmin.f:887, opt 17)
            _duffprod!(s, r)
        elseif k == "SNAGPSFT"                             # per-species initial-soft snag fraction (fmin.f:1683, opt 37)
            # field 1 = species (SPDECD), field 2 = PSOFT (proportion soft at creation, clamp [0,1]).
            sel = _spdecd_field(s, r, 1); sel === nothing && continue          # fmin.f:1675
            ps = clamp(Float32(r.values[2]), 0f0, 1f0)
            xe(s, :fmin, 3705, r.name, spkard(s, r.fields[1], sel), r.present[2] ? ps :
               sel < 0 ? _ensure_prduff!(fs.params, s.variant)[45 + sel] : get(fs.params.psoft_ovr, Int32(max(sel, 1)), 0f0))
            r.present[2] && (sel < 0 ? _ffe_group_psoft!(s, fs.params, -sel, ps) :
                             _each_spdecd(sp -> (fs.params.psoft_ovr[Int32(sp)] = ps), s, sel))
        elseif k == "SALVAGE"                              # remove snags (fmin.f:993, opt 20, act 2520)
            # field 1 = date, 2-7 = min DBH / max DBH / max age / OKSOFT (0=all,1=hard,2=soft) / PROP
            # (fraction removed) / PROPLV (proportion left → down-wood). Defaults match fmin.f:1023-1028.
            v = r.values
            date  = r.present[1] ? Int32(_ifix(v[1])) : Int32(1)
            # metric fmin.f:1032-1033: the DBH limits are cm (PRMS(1:2)=ARRAY(2:3)·CMtoIN); the blank presets 0/999 stay.
            _cm = _metric_variant(s.variant) ? 0.3937f0 : 1f0
            mindb = r.present[2] ? Float32(v[2]) * _cm : 0f0
            maxdb = r.present[3] ? Float32(v[3]) * _cm : 999f0
            maxag = r.present[4] ? Float32(v[4]) : 5f0
            oksft = r.present[5] ? Float32(_ifix(v[5])) : 1f0                  # fmin.f:1029-1032
            (oksft > 2f0 || oksft < 0f0) && (oksft = 0f0)
            prop  = r.present[6] ? clamp(Float32(v[6]), 0f0, 1f0) : 0.9f0
            proplv = r.present[7] ? clamp(Float32(v[7]), 0f0, 1f0) : 0f0
            _in(x) = _metric_variant(s.variant) ? x * IN_TO_CM : x
            xe(s, :fmin, 2010, r.name, date, _in(mindb), _in(maxdb), maxag)
            xe(s, :fmin, 2011, oksft == 1f0 ? "STILL HARD" : oksft == 2f0 ? "SOFT" : "EITHER HARD OR SOFT", prop)
            xe(s, :fmin, 2012, proplv)
            op_new!(s, date, 2520, (mindb, maxdb, maxag, oksft, prop, proplv))
            push!(s.control.schedule,
                  ScheduledActivity(date, Int32(2520), (mindb, maxdb, maxag, oksft, prop, proplv)))
        elseif k == "DEFULMOD"                             # define/alter a fuel model (fmin.f:1795, opt 39, act 2539)
            _defulmod!(s, r, kr)
        elseif k == "FUELMODL"                             # force standard fuel models (fmin.f:1717, opt 38, act 2538)
            # field 1 = date, fields 2-7 = (model, weight) pairs 1-3, and a SUPPLEMENTAL record (2F10.0) = pair 4 (fmin.f:1751-1752).
            # A pair is valid while 0 < model ≤ MXDFMD (256); the first invalid one ends the list. A blank/≤0 weight is 1; the
            # weights are scaled to sum to 1. No valid pair ⇒ the activity unsets any forced list (FMUSRFM: NPRM ≤ 0 ⇒ LUSRFM off).
            v = r.values
            idt = r.present[1] ? Int(trunc(v[1])) : 1                          # IFIX(ARRAY(1))
            prm = zeros(Float32, 8)
            for i in 1:6; prm[i] = r.present[i + 1] ? Float32(v[i + 1]) : 0f0; end
            sup = read_f10_err!(kr, 2)                                        # READ(IREAD,'(2F10.0)',ERR=3801) PRMS(7),PRMS(8)
            if sup === nothing                                                # label 3801: ERRGRO(.TRUE.,4), the card is dropped;
                kr.record_count -= 1                                          # the jump skips IRECNT = IRECNT + 1 (fmin.f:1731)
                _fmkeydmp(s, r, kr); errgro!(s, 4); continue
            end
            prm[7] = sup[1]; prm[8] = sup[2]
            np = 0
            for i in 1:2:7
                if prm[i] > 0f0 && prm[i] <= 256f0
                    np += 2
                    prm[i + 1] <= 0f0 && (prm[i + 1] = 1f0)
                else
                    break
                end
            end
            if np > 0
                x = 0f0; for i in 2:2:np; x += prm[i]; end
                x = 1f0 / x
                for i in 2:2:np; prm[i] = prm[i] * x; end
                xe(s, :fmin, 3815, r.name, idt)
                for i in 1:2:np; xe(s, :fmin, 3816, _ifix(prm[i]), 100f0 * prm[i + 1]); end
            else
                xe(s, :fmin, 3814, r.name, idt)
            end
            _fmin_opnew!(s, 2538, idt, prm[1:np])
        elseif k == "PILEBURN"                             # jackpot/pile burn (fmin.f:1161, opt 23, act 2523)
            # field 1 = date, 2 = type, 3 = AFFECT %, 4 = ATREAT %, 5 = FULCON %, 6 = TRMORT %.
            # Defaults by type (fmin.f:1186-1196): 70 / 10 / 80 / 0 for a pile burn (1), 100 / 30 / 60 / 0 for any other.
            v = r.values
            date = r.present[1] ? Int32(_ifix(v[1])) : Int32(1)
            typ  = r.present[2] ? Float32(v[2]) : 1f0
            aff  = r.present[3] ? Float32(v[3]) : typ == 1f0 ? 70f0 : 100f0
            atr  = r.present[4] ? Float32(v[4]) : typ == 1f0 ? 10f0 : 30f0
            ful  = r.present[5] ? Float32(v[5]) : typ == 1f0 ? 80f0 : 60f0
            trm  = r.present[6] ? Float32(v[6]) : 0f0
            xe(s, :fmin, 2310, r.name, date, typ == 1f0 ? "PILE" : "JACKPOT"); xe(s, :fmin, 2312, aff, atr, ful, trm)
            op_new!(s, date, 2523, (typ, aff, atr, ful, trm))
            push!(s.control.schedule, ScheduledActivity(date, Int32(2523), (typ, aff, atr, ful, trm, 0f0)))
        elseif k == "FUELMOVE"                             # transfer fuel between size pools (fmin.f:1515, opt 34, act 2530)
            # field 1 = date, 2 = FROM size (0-11), 3 = TO size, 4 = amount, 5 = proportion, 6 = leave (Z),
            # 7 = target-final (Q). Defaults match fmin.f (6/11/0/0/9999/0).
            v = r.values; pr = r.present
            date = pr[1] ? Int32(_ifix(v[1])) : Int32(1)
            bad2 = !(0f0 <= v[2] <= 11f0)                                      # fmin.f:1564 tests ARRAY(2) for field 3 as well
            frm  = pr[2] && !bad2 ? Float32(v[2]) : 6f0
            to   = pr[3] && !bad2 ? Float32(v[3]) : 11f0
            amt  = pr[4] && v[4] >= 0f0 ? Float32(v[4]) : 0f0
            prop = pr[5] && 0f0 <= v[5] <= 1f0 ? Float32(v[5]) : 0f0
            leav = pr[6] && v[6] >= 0f0 ? Float32(v[6]) : 9999f0
            q    = pr[7] && v[7] >= 0f0 ? Float32(v[7]) : 0f0
            if ((pr[2] || pr[3]) && bad2) || _ifix(frm) == _ifix(to) || (pr[4] && !(v[4] >= 0f0)) || (pr[5] && !(0f0 <= v[5] <= 1f0)) ||
               (pr[6] && !(v[6] >= 0f0)) || (pr[7] && !(v[7] >= 0f0))
                _fmkeydmp(s, r, kr); errgro!(s, 4); continue                   # fmin.f:1636-1637
            end
            _th(x) = _metric_variant(s.variant) ? x * TON_TO_TONNE / ACRE_TO_HA : x
            xe(s, :fmin, 3405, r.name, date, _ifix(frm), _ifix(to))
            xe(s, :fmin, 3406, _th(amt)); xe(s, :fmin, 3407, prop); xe(s, :fmin, 3408, _th(leav)); xe(s, :fmin, 3409, _th(q))
            op_new!(s, date, 2530, (frm, to, amt, prop, leav, q))
            push!(s.control.schedule, ScheduledActivity(date, Int32(2530), (frm, to, amt, prop, leav, q)))
        elseif k == "SALVSP"                               # salvage species cut/leave list (fmin.f:149, opt 1, act 2501)
            # field 1 = date, 2 = species (SPDECD: 0=all/idx/−group), 3 = flag (<1 cut-list, ≥1 leave-list).
            date = r.present[1] ? Int32(_ifix(r.values[1])) : Int32(1)
            sel  = _spdecd_field(s, r, 2)                   # fmin.f:182
            mode = (r.present[3] && r.values[3] >= 1f0) ? 1f0 : 0f0
            sel === nothing && continue
            xe(s, :fmin, mode < 1f0 ? 110 : 111, r.name, date, spkard(s, r.fields[2], sel, _spgrp_len(s, sel)), sel)
            op_new!(s, date, 2501, (sel, mode))
            push!(s.control.schedule,
                  ScheduledActivity(date, Int32(2501), (Float32(sel), mode, 0f0, 0f0, 0f0, 0f0)))
        elseif k == "FUELTRET"                             # fuel-treatment depth adjustment (fmin.f:1264, opt 25, act 2525)
            v = r.values
            idt = r.present[1] ? _ifix(v[1]) : 1
            prm = Float32[0f0, 1f0, -1f0]
            r.present[2] && (prm[1] = Float32(v[2])); r.present[3] && (prm[2] = Float32(v[3])); r.present[4] && (prm[3] = Float32(v[4]))
            prm[1] < 0f0 && (prm[1] = 0f0); prm[1] > 2f0 && (prm[1] = 2f0)
            prm[2] < 1f0 && (prm[2] = 1f0); prm[2] > 3f0 && (prm[2] = 3f0)
            xe(s, :fmin, 2510, r.name, idt, _ifix(prm[1]), _ifix(prm[2]))
            prm[3] >= 0f0 && xe(s, :fmin, 2511, prm[3])
            _fmin_opnew!(s, 2525, idt, prm)
        elseif k == "FMODLIST"                             # fmin.f:2375 (opt 50, act 2550): PRMS = (model, -1 default/0 on/1 off)
            v = r.values
            idt = r.present[1] ? _ifix(v[1]) : 1
            prm = Float32[1f0, -1f0]
            r.present[2] && (prm[1] = Float32(max(0, Int(trunc(v[2])))))
            r.present[3] && (prm[2] = Float32(max(-1, min(1, Int(trunc(v[3]))))))
            xe(s, :fmin, 5010, r.name, idt, _ifix(prm[1]), _ifix(prm[2]))
            _fmin_opnew!(s, 2550, idt, prm)
        elseif k == "FIRECALC"                             # fire-calc method (fmin.f:2293, opt 49, act 2549)
            _firecalc!(s, r)
        elseif k == "DROUGHT"                              # fmin.f:1475 (opt 33, act 2529): years of drought / dormancy
            v = r.values
            idt = r.present[1] ? _ifix(v[1]) : 1
            dur = (r.present[2] && v[2] > 0f0) ? Float32(v[2]) : 1f0
            xe(s, :fmin, 3305, r.name, idt, _ifix(dur))
            _fmin_opnew!(s, 2529, idt, Float32[dur])
        elseif k == "STATFUEL"                             # fmin.f:1323: disable the dynamic fuel model (LDYNFM=.FALSE.)
            fs.user.ldynfm = false
            xe(s, :fmin, 2610, r.name)
        elseif k == "MORTCLAS"                             # fmin.f:1458: lower DBH bound of each FVS_Mortality class (LOWDBH)
            for i in 1:7; r.present[i] && (fs.user.lowdbh[i] = Float32(r.values[i])); end
            _in7(x) = _metric_variant(s.variant) ? x * IN_TO_CM : x
            xe(s, :fmin, 3250, r.name, [(i, _in7(fs.user.lowdbh[i])) for i in 1:7])
        elseif k == "CANCALC"                              # fmin.f:1972 (opt 40): canopy base height / bulk density options
            u = fs.user
            r.present[1] && (u.icbhmt = Int32(trunc(r.values[1])))
            # metric/fire/base/fmin.f:2009 (BC/ON): CANMHT = ARRAY(2)*MtoFT (the minimum tree height is read in metres)
            r.present[2] && (u.canmht = Float32(r.values[2]) * (_metric_variant(s.variant) ? 3.28084f0 : 1f0))
            r.present[3] && (u.icansp = Int32(trunc(r.values[3])))
            r.present[4] && (u.cbhcut = Float32(r.values[4]))
            r.present[5] && (u.folmc = Float32(r.values[5]))
            xe(s, :fmin, 4010, r.name, u.icbhmt, _metric_variant(s.variant) ? u.canmht * FT_TO_M : u.canmht, u.icansp, u.cbhcut, u.folmc)
        elseif k == "SOILHEAT"
            gen_id!(s, :soil)                              # fmin.f:2011-2016 IDSHEAT, SOILTP (field 3, 1-5)
            fs.user.soiltp = r.present[3] ? Int32(clamp(trunc(r.values[3]), 1, 5)) : Int32(3)
            xe(s, :fmin, 4315, r.name, Int(fs.user.soiltp))
        elseif k == "FUELPOOL"                             # per-species fuel decay class (fmin.f:967, opt 19)
            # field 1 = species (SPDECD: alpha/0=all/−group), field 2 = decay class 1-4.
            sel = _spdecd_field(s, r, 1)                    # fmin.f:963
            (sel === nothing || !r.present[2]) && continue
            idec = _ifix(r.values[2]); (1 <= idec <= 4) || continue
            xe(s, :fmin, 1905, r.name, spkard(s, r.fields[1], sel), idec)
            sel < 0 ? _ffe_group_dkrcls!(s, fs.params, -sel, Int32(idec)) :
                      _each_spdecd(sp -> (fs.params.dkrcls_ovr[Int32(sp)] = Int32(idec)), s, sel)
        elseif k == "SVIMAGES"                             # fmin.f:216-218 (opt 3): NFMSVPX = IFIX(field 1), blank keeps it
            r.present[1] && (s.control.svs_nfmsvpx = unsafe_trunc(Int32, Float32(r.values[1])))
            xe(s, :fmin, 310, r.name, s.control.svs_nfmsvpx)
        elseif k == "FUELFOTO"                             # initial fuels from a photo series (fmin.f:2137-2290, opt 48, act 2548)
            _fuelfoto!(s, r)
        elseif k == "FUELINIT"                             # initial hard fuel loadings (fmin.f:1066, opt 21)
            _fuelinit!(s, r)
        elseif k == "FUELSOFT"                             # initial soft fuel loadings (fmin.f:2459, opt 53)
            _fuelsoft!(s, r)
        elseif k == "SNAGINIT"                             # add user snags (fmin.f:1119, opt 22)
            # field 1 = species (SPDECD), 2 = DBH at death, 3 = ht at death (HTDEAD, taper+death-vol),
            # 4 = CURRENT ht (HTIH — the snag's present top that truncates the fall cone in CWD1), 5 = age,
            # 6 = density stems/ac. 0/−999 species ⇒ ignored (fmin.f:1142). A pre-broken SNAGINIT snag
            # (`… 50 40 …` ⇒ HTDEAD 50 / HTIH 40) falls as the fat LOWER 40ft of a 50ft cone ⇒ more sz5.
            sp = something(_spdecd_field(s, r, 1), 0)       # fmin.f:1131-1133: 0 and −999 ⇒ GOTO 10
            if sp != 0
                xe(s, :fmin, 2210, r.name, spkard(s, r.fields[1], sp), [r.present[i] ? _raw_field(r, i) : -1f0 for i in 2:6])
                op_new!(s, 1, 2522, [Float32(sp); [r.present[i] ? Float32(r.values[i]) : -1f0 for i in 2:6]])
            end
            if sp > 0
                v = r.values
                d   = r.present[2] ? Float32(v[2]) : -1f0
                htd = r.present[3] ? Float32(v[3]) : -1f0
                htc = r.present[4] ? Float32(v[4]) : -1f0
                age = r.present[5] ? Float32(v[5]) : -1f0
                den = r.present[6] ? Float32(v[6]) : -1f0
                push!(fs.snaginit, (Float32(sp), d, htd, htc, age, den))
            end
        elseif k == "POTFMOIS"                             # PotFire moisture (fmin.f:1391, opt 30)
            # field 1 = IFIRE (1=severe/2=moderate), fields 2-8 = 7 moisture % for that scenario; a blank
            # field uses the FMMOIS default for the scenario, blank herb (8) ⇒ the (resolved) woody value.
            v = r.values
            ifire = r.present[1] ? clamp(Int(trunc(v[1])), 1, 2) : 1
            def = fuel_moisture(ifire == 1 ? 1 : 3, s.variant)        # severe→model 1, moderate→model 3
            dpct = (def[1,1], def[1,2], def[1,3], def[1,4], def[1,5], def[2,1], def[2,2]) .* 100f0
            m = Float32[r.present[i+1] ? Float32(v[i+1]) : dpct[i] for i in 1:7]
            r.present[8] || (m[7] = m[6])                  # herb defaults to woody (fmin.f:1421)
            fs.params.potf[ifire].mois = (m[1],m[2],m[3],m[4],m[5],m[6],m[7])
            # PRESVL(IFIRE,2:8)*100.0, stored as fractions (fmin.f:1398-1422)
            e = Float32[r.present[i+1] ? Float32(v[i+1]) * 0.01f0 : (def[1,1], def[1,2], def[1,3], def[1,4], def[1,5], def[2,1], 0f0)[i] for i in 1:7]
            r.present[8] || (e[7] = e[6])
            xe(s, :fmin, 3050, r.name, ifire == 1 ? "SEVERE" : "MODERATE", e .* 100f0)
        elseif k == "POTFWIND"                             # PotFire wind (fmin.f:1658, opt 35) — sev/mod
            r.present[1] && (fs.params.potf[1].wind = Float32(r.values[1]))
            r.present[2] && (fs.params.potf[2].wind = Float32(r.values[2]))
            _potf_echo(s, r, 3550, :wind, x -> _metric_variant(s.variant) ? x * MI_TO_KM : x)
        elseif k == "POTFTEMP"                             # PotFire temperature (fmin.f:1671, opt 36)
            r.present[1] && (fs.params.potf[1].temp = Float32(r.values[1]))
            r.present[2] && (fs.params.potf[2].temp = Float32(r.values[2]))
            _potf_echo(s, r, 3650, :temp, x -> _metric_variant(s.variant) ? x * 0.554f0 + -17.7f0 : x)
        elseif k == "POTFSEAS"                             # PotFire season (fmin.f:2000, opt 41)
            r.present[1] && (fs.params.potf[1].season = Int32(trunc(r.values[1])))
            r.present[2] && (fs.params.potf[2].season = Int32(trunc(r.values[2])))
            _potf_echo(s, r, 4150, :season, Int)
        elseif k == "POTFPAB"                              # PotFire % area burned (fmin.f:2012, opt 42)
            r.present[1] && (fs.params.potf[1].pab = Float32(r.values[1]))
            r.present[2] && (fs.params.potf[2].pab = Float32(r.values[2]))
            _potf_echo(s, r, 4250, :pab, identity)
        elseif k == "MOISTURE"                             # fuel-moisture override (fmin.f:237, opt 5, act 2505)
            v = r.values
            idt = r.present[1] ? Int(trunc(v[1])) : 1                     # IDT = date/cycle (default 1)
            # 7 fuel-moisture % (1hr/10hr/100hr/3+/duff/live-woody/live-herb); blank → 0, except a blank
            # live-herb (field 8) defaults to the live-woody value (fmin.f:277-279).
            pr = Float32[r.present[i+1] ? Float32(v[i+1]) : 0f0 for i in 1:7]
            (!r.present[8]) && (pr[7] = pr[6])
            xe(s, :fmin, 510, r.name, idt, pr)
            _fmin_opnew!(s, 2505, idt, pr)
        elseif k == "SNAGPBN"                              # post-burn snag-fall params (fmin.f:1233, opt 24)
            v = r.values; p = fs.params
            r.present[1] && (p.pb_soft = Float32(v[1])); r.present[2] && (p.pb_smal = Float32(v[2]))
            r.present[3] && (p.pb_time = Float32(v[3])); r.present[4] && (p.pb_size = Float32(v[4]))
            r.present[5] && (p.pb_scor = Float32(v[5]))
            # fmin.f:1236-1242: the limits apply whether or not the field was given (SO's −1 "unset" becomes 0)
            p.pb_soft = clamp(p.pb_soft, 0f0, 1f0); p.pb_smal = clamp(p.pb_smal, 0f0, 1f0)
            p.pb_time = max(p.pb_time, 1f0); p.pb_size = max(p.pb_size, 0f0); p.pb_scor = max(p.pb_scor, 0f0)
            met = _metric_variant(s.variant)
            xe(s, :fmin, 2420, r.name, p.pb_soft, p.pb_smal, p.pb_time, met ? p.pb_size * IN_TO_CM : p.pb_size,
               met ? p.pb_scor * FT_TO_M : p.pb_scor)
        elseif k == "FUELOUT"
            gen_id!(s, :fuels); s.control.ffe_fuelout = true   # fmin.f:1500 the all-fuels report window IY(1)..IY(1)+999 (DBSFUELS gate)
            xe(s, :fmin, 1515, r.name)
        elseif k == "BURNREPT"
            gen_id!(s, :burn); s.control.ffe_burnrept = true  # fmin.f:227 IFMBRB=IY(1), IFMBRE=IY(1)+999 (DBSFMBURN gate)
            xe(s, :fmin, 415, r.name)
        elseif k == "MORTREPT"
            gen_id!(s, :mort); s.control.ffe_mortrept = true  # fmin.f:1359 IFMMRB/IFMMRE window (DBSFMMORT gate)
            xe(s, :fmin, 2805, r.name)
        elseif k == "FUELREPT"
            gen_id!(s, :cons); s.control.ffe_fuelrept = true  # fmin.f:1341 IFMFLB/IFMFLE window (DBSFMFUEL gate)
            xe(s, :fmin, 2705, r.name)
        elseif k == "SNAGSUM"
            # fmin.f:1443-1448 ISNGSM = −1, then 0 (report on) when field 1 ≥ 0 — a blank field reads 0 ⇒ on
            s.control.ffe_snagsum = !(r.present[1] && r.values[1] < 0f0)
            xe(s, :fmin, 3110, r.name, s.control.ffe_snagsum ? "REQUESTED" : "TURNED OFF")
        elseif k == "SNAGOUT"
            # fmin.f:667-695 (opt 12): IDT=1 unless field 1; PRMS(1) = years to report (field 2, 200). Fields 4 and 5: unit
            # and headings of the text list (report_snags.jl). FMSOUT opens the window when the activity's cycle comes (`snagout_window!`).
            v = r.values
            s.control.ffe_snagout = true
            idt = r.present[1] ? _ifix(v[1]) : 1
            prm = Float32[r.present[2] ? _ifix(v[2]) : 200, -1, r.present[4] ? _ifix(v[4]) : 35, r.present[5] ? _ifix(v[5]) : 0]   # JSNOUT = 35
            xe(s, :fmin, 1215, r.name, idt, _ifix(prm[1]), _ifix(prm[3]))
            xe(s, :fmin, 1216, prm[4] > 0f0 ? " NOT " : " ")
            _fmin_opnew!(s, 2512, idt, prm)
        elseif k == "SNAGCLAS"
            # fmin.f:703-716 (opt 13): lower class bounds, capped at 36 (999 kept); the classes after the last one given ⇒ 999
            cl = collect(fs.params.snprcl); last = 0
            for i in 1:6
                r.present[i] || continue
                cl[i] = Float32(r.values[i]); last = i
                (cl[i] > 36f0 && cl[i] != 999f0) && (cl[i] = 36f0)
            end
            last > 0 && (cl[last+1:6] .= 999f0)
            fs.params.snprcl = NTuple{6,Float32}(cl)
            xe(s, :fmin, 1350, r.name, [(i, _metric_variant(s.variant) ? cl[i] * IN_TO_CM : cl[i]) for i in 1:6])
        elseif k == "USECFIM" && _metric_variant(s.variant)   # metric/fire/base/fmin.f opt 55 (cfim.jl); FVS01 elsewhere
            cfim_usecfim!(s.control.cfim, r)
            c = s.control.cfim                              # stock FVS stops here: DROUGHT CODE is a REAL under I3 (livecrash_cfim.patch)
            xe(s, :fmin, 5510, r.name, c.bd, _ifix(c.dc), c.input[[17, 16, 19, 21, 23]])
        elseif k == "CFIMCALC" && _metric_variant(s.variant)  # opt 56
            cfim_cfimcalc!(s.control.cfim, r)
            xe(s, :fmin, 5610, r.name, s.control.cfim.input[7:9])
        elseif k == "DWDVLOUT"
            gen_id!(s, :dwv); s.control.ffe_dwdvlout = true  # fmin.f:2427 IDWRPB=IY(1), IDWRPE=IY(1)+999 (DBSFMDWVOL gate)
            xe(s, :fmin, 5115, r.name)
        elseif k == "DWDCVOUT"
            gen_id!(s, :dwc); s.control.ffe_dwdcvout = true  # fmin.f:2446 IDWCVB=IY(1), IDWCVE=IY(1)+999 (DBSFMDWCOV gate)
            xe(s, :fmin, 5215, r.name)
        elseif k == "LANDOUT"                              # opt 14: a landscape (PPE) keyword, refused for one stand
            xw(s, :fmin, 1404, r.name)
        elseif k == "MOREOUT"                              # opt 18: JCOUT = 30, read by nothing
            xe(s, :fmin, 1860, r.name)
        elseif k == "CARBCUT"                              # fmin.f:2051 IDCHRV: the harvested products report
            gen_id!(s, :hrv)
            xe(s, :fmin, 4510, r.name)
        else
            # Every fmin.f TABLE keyword is handled above, so this is a name FMIN does not know: fmin.f:127-130
            # FNDKEY KODE=1 ⇒ ERRGRO(.TRUE.,1) (FVS01) and read the next record.
            xnokey!(s, r, kr)
        end
    end
    return
end
# PREWND, POTEMP, POTSEAS, POTPAB for the severe and the moderate fire: the user's values or the variant's (−1 / 0 = not set).
function _potf_echo(s::StandState, r::KeywordRecord, fmt::Int, fld::Symbol, f)
    rpt_on(s) || return
    env = potfire_env(s.variant)
    d = fld === :wind ? (env[1], env[3]) : fld === :temp ? (env[2], env[4]) : fld === :season ? (1, 1) : (100f0, 100f0)
    unset = fld === :season ? 0 : -1
    xe(s, :fmin, fmt, r.name, [f((q = getfield(s.fire.params.potf[k], fld); q == unset ? d[k] : q)) for k in 1:2])
    return
end

"""
    kw_econ!(s, rec, kr)

Parse the ECON economic-analysis keyword block (read to END). Every ecin.f keyword (_ECON_KEYWORDS) is stored
by `econ_keyword!` (econ_calc.jl) for the ECCALC / FVS_EconSummary engine. A name outside the list is FVS01 (ecin.f CASE DEFAULT).
"""
# the ECIN (ecin.f) SELECT CASE keywords
const _ECON_KEYWORDS = Set(["ANNUCST", "ANNURVN", "BURNCST", "END", "HRVFXCST", "HRVVRCST", "HRVRVN", "LBSCFV", "MECHCST", "NOTABLE",
                            "PCTFXCST", "PCTSPEC", "PCTVRCST", "PLANTCST", "PRETEND", "SPECCST", "SPECRVN", "STRTECON"])
function kw_econ!(s::StandState, rec::KeywordRecord, kr::KeywordReader; if_block::Bool = false)
    s.econ === nothing && (s.econ = EconState())
    ec = s.econ
    ec.active = true
    _ec_calc!(s)                                           # ECIN: isEconToBe (faithful ECCALC engine state)
    if_block && (ec.calc.if_capture = EconEvent[])         # OPMODE LMODE: event keywords captured as IF templates
    last = nothing
    while true
        r = read_keyword!(kr; ldebug = false)
        # ecin.f:62-68 only tests for the end of the file, and KEYRDR leaves the arguments alone on STOP: the last card is read again
        r.status == KW_STOP ? (last === nothing || (r = last)) : (last = r)
        r.status == KW_EOF && (blk_stop!(s, kr, r); break)
        k = strip(r.name)
        isempty(k) && continue
        if !(k in _ECON_KEYWORDS)                          # ecin.f:648-650 CASE DEFAULT
            errgro!(s, 1; irecnt = kr.record_count); rcdset!(s, 1)
            continue
        end
        k == "END" && (xe(s, :ecin, 150, r.name); break)
        econ_keyword!(s, k, r, kr)
        s.control.fatal && return
    end
    return
end

# OPTION 143 — ORGANON (initre.f:5996): OC/OP call ORIN (vorganon/orin.f), which reads its own keywords up to END; every
# other variant only echoes "ORGANON KEYWORDS NOT RECOGNIZED" and the following records go through the base reader.
const _ORIN_KEYWORDS = ("END", "ORGINFO", "ORGVOLS", "INPFILE", "OSUCFVOL", "OSUBFVOL", "ORGOFF")
function kw_organon!(s::StandState, kr::KeywordReader)
    (s.variant isa OregonCoast || s.variant isa Olympic) || return
    c = s.control
    while true
        r = read_keyword!(kr)
        blk_stop!(s, kr, r) && continue
        r.status == KW_EOF && break
        k = strip(r.name)
        isempty(k) && continue
        if !(k in _ORIN_KEYWORDS)                     # orin.f:85-92 FNDKEY miss
            xnokey!(s, r, kr)
            continue
        end
        k == "END" && (xe(s, :orin, 105, r.name); break)
        if k == "ORGINFO"                             # orin.f:200 — out-of-range values fall back to the defaults
            if r.present[1]
                m = _ifix(r.values[1])
                if s.variant isa OregonCoast
                    m == 1 || xe(s, :orin, 202, r.name)
                    m = 1                             # OC: any VERSION other than 1 ⇒ 1 = SWO
                elseif !(2 <= m <= 3)
                    xe(s, :orin, 204, r.name)
                    m = 2                             # OP: 2 = NWO, 3 = SMC
                end
                c.org_imodty = Int32(m)
            end
            for (f, j, lab) in ((2, 4, 206), (3, 9, 208), (4, 1, 210), (5, 2, 212), (6, 3, 214))   # EVEN, MORT, CALH, CALC, CALD
                r.present[f] || continue
                v = _ifix(r.values[f]); ok = 0 <= v <= 1
                c.org_inds[j] = Int32(ok ? v : 1)
                ok || xe(s, :orin, lab, r.name)
            end
            xe(s, :orin, 216, r.name, s.variant isa OregonCoast ? max(c.org_imodty, Int32(1)) : c.org_imodty, c.org_inds[[4, 9, 1, 2, 3]])
        elseif k == "ORGVOLS"                         # orin.f:300 — field 1 ≥ 1 ⇒ LORGVOLS: organon/vols.f computes
            if r.present[1] && r.values[1] >= 1       # every record's volume with the OSU equations (VOLCAL)
                c.lorgvols = true                     # — compute_volumes_orgvols! (organon_orgvol.jl)
                xe(s, :orin, 310, r.name)
            end
        elseif k == "OSUCFVOL"                        # orin.f:500-530 — cubic specs (field blank ⇒ keep)
            if r.present[1]
                v = Float32(r.values[1]); c.org_cftd = v < 0f0 ? 0f0 : v > 6f0 ? 6f0 : v   # CFTD clamped to [0,6]
            end
            if r.present[2]
                v = Float32(r.values[2]); c.org_cfsh = v >= 4.5f0 ? 4.49f0 : v              # CFSH
            end
            r.present[3] && (c.org_cftdhw = Float32(r.values[3]))                          # CFTDHW
            xe(s, :orin, 511, r.name, c.org_cftd, c.org_cfsh, c.org_cftdhw)
        elseif k == "OSUBFVOL"                        # orin.f:600-650 — board-foot log specs
            if r.present[1]
                v = Float32(r.values[1]); c.org_logtd = v < 2f0 ? 2f0 : v                   # LOGTD ≥ 2
            end
            r.present[2] && (c.org_logta = Float32(r.values[2]))                            # LOGTA (inches)
            if r.present[3]
                v = Float32(r.values[3]); c.org_logsh = v >= 4.5f0 ? 4.49f0 : v             # LOGSH
            end
            r.present[4] && (c.org_logll = Float32(r.values[4]))                            # LOGLL
            r.present[5] && (c.org_logml = Float32(r.values[5]))                            # LOGML
            c.lorgvols && xe(s, :orin, 611, r.name, c.org_logtd, c.org_logta, c.org_logsh, c.org_logll, c.org_logml)
        elseif k == "INPFILE"                         # orin.f:400-318 — the next record (A80) names a prepared ORGANON .INP file,
            eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)
            fname = rpad(first(readline(kr.io), 80), 80)        # opened from the run directory (this READ does not count in IRECNT)
            opened = isfile(strip(fname))
            xe(s, :orin, opened ? 404 : 422, r.name, fname)
            opened && org_intree!(s, strip(fname))    # (orin.f:420) — ORG_INTREE (organon_intree.jl)
            s.control.fatal && return                 # org_intree.f:187 FVS13 ⇒ orin.f IRTNCD test ⇒ RETURN
        elseif k == "ORGOFF"                          # orin.f:700 — LORGANON=.FALSE.: FVS-native growth for every species
            c.lorganon = false                        # every LORGANON site honours it (cratet/dgdriv/crown/morts/htgf/regent)
            xe(s, :orin, 701, r.name)
        end
        # OSUCFVOL / OSUBFVOL values are read only by orgvol.f VOLCAL under LORGVOLS — inert without ORGVOLS.
    end
    return
end

# OPTION 15 — STDIDENT (initre.f:862): stand id from the next raw line.
function kw_stdident!(s::StandState, kr::KeywordReader)
    record = rpad(read_raw_line!(kr), 250)[1:250]
    ch = collect(record)
    i1 = findfirst(!=(' '), ch[1:26])
    i2 = 26                                               # initre.f:982-1003: I2 = the blank ending the id, else 26
    i1 === nothing || (i2 = min(26, something(findnext(==(' '), ch, i1), 26)))
    s.plot.stand_id = rpad(i1 === nothing ? "" : String(ch[i1:i2]), 26)
    s.control.title = String(ch[i2+1:i2+72])              # ITITLE=RECORD(I2+1:)
    ke(s, 2510, s.plot.stand_id, s.control.title)
    return
end

# OPTION 69 — MGMTID (initre.f:2588-2597): `READ (IREAD,'(A4)') MGMID` — the next raw record's first 4 columns are
# the management id (grinit.f:212 resets it to 'NONE' per stand). It tags the .sum header, FVS_Cases.MgmtID
# (dbscase.f:257/272 TRIM(ADJUSTL(MGMID))) and the report headers. jl had no handler: MGMID stayed 'NONE' for every
# stand and the id record itself was then lexed as a keyword ⇒ a spurious FVS01 "INVALID KEYWORD" (FVS_Error row).
function kw_mgmtid!(s::StandState, kr::KeywordReader)
    s.plot.mgmt_id = rpad(read_raw_line!(kr), 4)[1:4]
    return
end

# OPTION 5 — TREEFMT (initre.f:646): custom tree-record format, 2×80 raw lines.
"""
    kw_open!(s, rec, kr)

OPEN (initre.f option 84 → base/keyopn.f): the next record is a data-set name bound to reference number ARRAY(1).
KEYOPN reads that record FIRST (so it is consumed even when the keyword is then rejected), then: ARRAY(1) ≤ 0 or a
STATUS code ARRAY(3) outside 0-3 ⇒ KEYDMP + FVS04 and no binding. The name is UNBLNK'd (every blank removed). A
.KCP/.ADD name opens STATUS='OLD', so a missing file ⇒ FVS31. EOF on the name record ⇒ ERRGRO(.FALSE.,2).
"""
function kw_open!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    if eof(kr.io)
        errgro_fatal!(s, 2; irecnt = kr.record_count); return       # keyopn.f:93-96 (fatal)
    end
    name = read_raw_line!(kr)
    a1 = rec.present[1] ? rec.values[1] : 0f0
    is = trunc(Int, (rec.present[3] ? rec.values[3] : 0f0) + 1f0)    # IS=INT(ARRAY(3)+1.)
    is0 = is
    if a1 <= 0f0 || is <= 0 || is > 4
        kerr!(s, 4); return
    end
    name = replace(name, ' ' => "")                                   # UNBLNK
    # keyopn.f:81-90: EXTENSION = the 3 chars after the LAST '.', compared case-sensitively ('kcp' does not match)
    d = findlast('.', name)
    ext = d === nothing ? "" : first(name[nextind(name, d):end], 3)
    is == 4 && (is = 5)                                               # FRESH ⇒ MYOPEN ISTAT 5 = 'REPLACE'
    (ext == "KCP" || ext == "ADD") && (is = 3)                        # ⇒ STATUS='OLD'
    rpt_on(s) && _echo_open(s, rec, is0, name)
    if !myopen!(kr, Int(trunc(a1)), name, is; formatted = !(rec.present[5] && rec.values[5] > 0f0))
        (ext == "KCP" || ext == "ADD") ? errgro!(s, 31) : rpt(s, "(/T12,'**********   OPEN FAILED   **********')")
    end
    return
end

"""
MYOPEN (myopen.f) with ISTAT `is`: false when the OPEN fails (KODE = 1).
"""
function myopen!(kr::KeywordReader, u::Int, name::String, is::Int; formatted::Bool = true)::Bool
    # OPEN(STATUS=…, ERR=100): UNKNOWN creates a missing file, NEW creates it and fails if it exists,
    # OLD fails if it is missing, REPLACE creates/truncates. A failed OPEN leaves the unit unconnected (intree.f:163
    # then falls back to the keyfile-base .tre); only a .KCP/.ADD failure is an error (FVS31).
    # An unformatted OPEN (field 5) always fails: it carries BLANK=, which goes with FORMATTED only (myopen.f:49-50).
    # On a unit that has this very file already, OPEN goes on with it at its position, and gfortran refuses a STATUS other than OLD or
    # the one it was opened with. On a unit with another file it closes that one first, also when the new one then fails.
    old = get(kr.units, u, nothing); held = old == name
    ok = !formatted ? false : held ? (is == 3 || (is == 1 && !get(kr.unit_old, u, false))) :
         is == 3 ? isfile(name) : is == 2 ? !ispath(name) : true
    held || close_unit!(kr, u)
    ok || return false
    held && return true                                               # it stays where it is
    if is == 5
        open(io -> nothing, name, "w")
    elseif !ispath(name)
        touch(name)
    end
    delete!(kr.written, name)                                         # writing starts at the top of the file
    kr.units[u] = name; kr.unit_old[u] = is != 1
    return true
end
"CLOSE(UNIT=u)"
close_unit!(kr::KeywordReader, u::Int) = (delete!(kr.written, get(kr.units, u, "fort.$u")); delete!(kr.units, u); delete!(kr.unit_pos, u); delete!(kr.streams, u); nothing)

"""TREEDATA's source file (base/intree.f:163-178): the file OPEN bound to unit ISTDAT if any, else the keyfile base
name + `.TRE`/`.tre` (the default unit-2 file filopn.f opens, or intree's own fallback for an unconnected unit)."""
function _istdat_path(kr::KeywordReader, base_path::AbstractString)
    p = get(kr.units, kr.istdat, nothing)
    p === nothing && return base_path * ".tre"      # load_trees! also tries the upper-case name
    return p
end

function kw_treefmt!(s::StandState, kr::KeywordReader)
    line1 = read_raw_line!(kr)
    line2 = read_raw_line!(kr)
    s.control.tree_format = rpad(line1, 80)[1:80] * rpad(line2, 80)[1:80]
    return
end

# OPTION — IF / THEN / ENDIF (event monitor, evmon.f). Reads the condition expression
# (raw lines up to THEN), then the activity keywords up to ENDIF, into a
# ConditionalActivity whose acts fire only in cycles where the condition is true.
# The IF-block activities carry NO date (field 1 blank) — their year is filled in at
# fire time — so they parse with the same (year=v[1]=0, params=v[2:7]) layout.
# OPTION 33 — COMPUTE (vbase/initre.f:1266 → EVUSRV): an event-monitor user-variable block.
# ALGEXP (base/algexp.f) — one COMPUTE assignment from the keyword records, as FVS reads it: a record is CHARACTER*250
# (initre.f:78); '*' or '!' in column 1 before any expression text is a comment; the scan stops at the first '&' and
# keeps the LAST '=' before it; `END` in columns 1-5 ends the block. The name (CLEFT) is the non-blank characters left of
# '=' (inner blanks squeezed, ≤ 20 kept, upper-cased) — a special character among the first 8 is FVS39 (fatal: PROJECTION
# TERMINATED — errgro_fatal!, the stand and the run stop), a longer name is cut to 8. The
# expression is every record's text from after '=' (or the whole record when continuing) to its last non-blank, '&'
# joining records with one blank; CLEFT/LCLFT/LENCEX persist across records until an assignment completes (label 1), so
# `X =` followed by `5` defines X = 5, and a record with neither '=' nor '&' before any name is skipped. > MXEXPR = 2000
# characters ⇒ FVS05 and the assignment is dropped.
const _ALGEXP_CHRSPCL = "^!\"#%&'()*+,-./:;<=>?@[\\]^`{|}~"
function _algexp!(s::StandState, kr::KeywordReader; first_record::Union{Nothing,Ref{String}} = nothing)
    cleft = Char[]; lclft = 0; cex = Char[]
    while true
        eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return (:eof, "", ""))   # algexp.f:175-178 (fatal)
        r = collect(read_raw_line!(kr))
        rec = length(r) >= 250 ? r[1:250] : vcat(r, fill(' ', 250 - length(r)))
        lst = something(findlast(!=(' '), rec), 1)                        # RECORD(1:ISTLNB(RECORD))
        first_record === nothing || (first_record[] = String(rec))        # the last record read (hvin.f takes MSPLABEL from it)
        (isempty(cex) && (rec[1] == '*' || rec[1] == '!')) && (rpt(s, "(T12,A)", String(rec[1:lst])); continue)
        iamp = 0; iequ = 0
        for i in 1:250
            rec[i] == '&' && (iamp = i; break)
            rec[i] == '=' && (iequ = i)
        end
        uppercase(String(rec[1:5])) == "END  " && (rpt(s, "(/'END')"); return (:end, "", ""))
        rpt(s, "(T12,A)", String(rec[1:lst]))
        if iequ > 0 || (lclft == 0 && iamp > 0)
            j = iequ - 1; j <= 0 && (j = iamp - 1)
            for i in 1:j
                rec[i] == ' ' && continue
                lclft += 1
                lclft <= 20 && push!(cleft, uppercase(rec[i]))
            end
            if any(c -> c in _ALGEXP_CHRSPCL, cleft[1:min(8, end)])
                # algexp.f:310-312 ERRGRO(.FALSE.,39) then GOTO 1: FILClose has closed the keyword unit, so the next READ hits
                # END= ⇒ the block, INITRE and the run stop here (MEASURED FVSsn_up `B39 = 2 >= 1`: FVS_Error = [FVS39]).
                errgro_fatal!(s, 39)
                return (:fatal, "", "")
            end
            if lclft > 8
                lclft = 8; resize!(cleft, 8)
                rpt(s, "(/T12,'\"',A,'\" WILL BE SHORTENED TO \"',A,'\"')", String(rec[1:max(iequ - 1, 0)]), String(cleft))
            end
            (iequ == 0 && iamp > 0) && continue
        end
        if lclft <= 0                                                     # GOTO 1
            cleft = Char[]; lclft = 0; cex = Char[]; continue
        end
        j = iamp > 0 ? iamp - 1 : 250
        i2 = min(iequ + 1, j)
        i1 = i2 >= 1 ? findnext(c -> c != ' ', rec, i2) : nothing
        (i1 === nothing || i1 > j) && continue                            # all blank ⇒ read another record
        i2 = findprev(c -> c != ' ', rec, j)
        if length(cex) + i2 + 1 - i1 > 2000
            errgro!(s, 5)
            cleft = Char[]; lclft = 0; cex = Char[]; continue
        end
        append!(cex, uppercase.(rec[i1:i2]))
        if iamp > 0
            length(cex) < 2000 && push!(cex, ' ')
            continue
        end
        return (:expr, String(cleft), String(cex))
    end
end

# Field 1 = start year (IDT, default 1). The following records are `NAME = expression` assignments (ALGEXP), re-evaluated
# each cycle from the start year (a later def may use an earlier one); the block ends at END. The values become variables
# readable by IF/THEN conditions.
function kw_compute!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    date = rec.present[1] ? Int32(_ifx(rec.values[1])) : Int32(1)              # IDT=IFIX(ARRAY(1))
    rpt(s, "(/A8,'   DATE/CYCLE=',I5,'; DEFINE THE FOLLOWING:'/)", _a8(rec.name), date)
    while true
        k, name, expr = _algexp!(s, kr)
        k === :expr || break
        # EVUSRV (evusrv.f:66-77): an assigned name ALGKEY already knows — a keyword variable/function, a species,
        # SPGROUP or PTGROUP name — is reserved ⇒ FVS15, the expression is ignored.
        if name in _EV_KNOWN_NAMES || _ev_alpha_const(name, s) !== nothing || (s.control.ev_x.ppe !== nothing && haskey(_EV_PPE4, name))
            errgro!(s, 15); continue
        end
        if !(String(name) in s.control.compute_names)                                             # EVMKV(CLEFT) → CTSTV5 order
            if length(s.control.compute_names) >= _EV_MXTST5                                      # evusrv.f:83-88
                _ev_table_full!(s); errgro!(s, 10); errgro!(s, 12); rptl(s, "ISSUED IN EVUSRV CANNOT DEFINE VARIABLE"); continue
            end
            push!(s.control.compute_names, String(name))
        end
        ast, irc, leaves = ev_compile(String(expr); s = s)
        for l in leaves; _ev_register_unknown!(s, l); end          # ALGCMP's EVMKVs (scan order), kept on a compile error
        node = irc > 0 ? ast : _ev_resolve_consts(s, ast)
        loc = algcmp_code!(s, rpt_on(s) && dbg(s, "INITRE"), expr, false, node)
        irc > 0 && (_algcmp_rpt(s, ast); errgro!(s, 12); continue)   # evusrv.f:96-99: FVS12, no COMPUTE activity
        op_new!(s, date, 33, (0f0, Float32(500 + something(findfirst(==(String(name)), s.control.compute_names), 0)), Float32(loc)))
        push!(s.control.compute_defs, (date, String(name), node))   # ALGSPP/ALGPTG at compile time
    end
    return
end

# The IF block being read (evif.f/evtact.f state while LOPEVN): its condition text, IWAIT, and the activity group the
# keywords currently schedule into — the event's first group, or an ALSOTRY alternative (ILGNUM > 1), whose activities
# are read (read-time effects kept) but never scheduled single-stand (evmon.f:262 IALNK=IEVLST(2,INOCC) → OPSCHD).
mutable struct EvOpen
    cond::String
    ast::Any                                      # the compiled condition (FVS12: EvLeft)
    iwait::Int32
    acts::Vector{ScheduledActivity}               # first group: s.control.schedule captures
    items::Vector{Pair{Symbol,Any}}               # first group: the other containers' captures
    sink_acts::Vector{ScheduledActivity}          # current leg
    sink_items::Vector{Pair{Symbol,Any}}
    nlegs::Int                                    # ILGNUM (0 until THEN)
    leg_labels::Vector{Union{Nothing,Vector{String}}}   # LENAGL(IEVA) = -1 until an AGPLABEL (opinit.f:40)
    legs::Vector{EvLeg}                           # the groups in order (their labels are filled in by EVEND)
end

"""
    kw_if!(s, rec, kr)

IF (initre.f option 77 → EVIF, evif.f): an IF already open is closed first (EVEND with IPRMPT -1, no message); field 1 =
IWAIT, the minimum delay between responses (default 1, IEVNTS(IEVT,3)); EVCOMP reads the condition. THEN opens the event's
first activity group (EVTHEN). Every keyword until ENDIF then goes through its normal handler with LOPEVN set,
and what it schedules is attached to the event (`_ev_capture!`) with its date field read as a delay (OPNEW `IF (LOPEVN)`).
"""
const _EV_MXEXPR = 2000                       # OPCOM.F77 MXEXPR: the CEXPRS expression buffer
function kw_if!(s::StandState, rec::KeywordRecord, kr::KeywordReader)
    _ev_close!(s, rec.name)
    # evif.f:51-53: EVEND above advanced IEVT; past MAXEVT ⇒ ERRGRO(.FALSE.,10), the run stops (MEASURED FVSsn_up: the
    # 151st IF of a stand ⇒ FVS10, FVS_Cases + FVS_Error only; events with an FVS12 compile error count too).
    s.control.ev_x.ievt > MAXEVT && (errgro_fatal!(s, 10); return)
    iwait = rec.present[1] ? unsafe_trunc(Int32, rec.values[1]) : Int32(1)
    ke(s, "(/A8,'   MINIMUM DELAY TIME BETWEEN RESPONSES',' TO THE EVENT = ',I5)", _a8(rec.name), iwait)
    ke(s, "(1X)")
    # evcomp.f: the condition is ONE record (250 characters), and one more after each trailing '&' (the last non-blank
    # character, not the second '&' of an '&&'), which is blanked and the next record starts behind it.
    cx = Char[]
    while true
        eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)   # evcomp.f:109-112 (fatal)
        r = collect(uppercase(rpad(first(read_raw_line!(kr), 250), 250)))
        ke(s, "(T12,A)", rstrip(String(r)))
        keep = clamp(_EV_MXEXPR - length(cx), 0, 250)
        if any(!=(' '), @view r[keep+1:end])                      # what does not fit is dropped (MEASURED FVSie_up)
            rpt(s, "(/T12,I2,' CHARS IGNORED: ',A)", 250 - keep, String(r[keep+1:end])); rcdset!(s, 2)
        end
        i1 = length(cx) + 1; append!(cx, @view r[1:keep])
        j = findlast(!=(' '), cx)
        (j === nothing || j < i1 || cx[j] != '&' || (j > i1 && cx[j-1] == '&')) && break
        cx[j] = ' '; resize!(cx, j)
    end
    cond = String(strip(String(cx)))
    ast, irc, leaves = ev_compile(cond; lif = true, s = s)
    for l in leaves; _ev_register_unknown!(s, l); end             # ALGCMP's EVMKVs
    irc > 0 || (ast = _ev_resolve_consts(s, ast))
    loc = _ev_code!(s).icod; D = false                            # IEVNTS(IEVT,1) = ICOD (evif.f:65)
    if rpt_on(s)
        o = _opcom(s); D = dbg(s, "INITRE"); push!(o.ifloc, o.icod)
        D && rpt(s, "(' IN EVCOMP, LENGTH=',I4,'; ICOD=',I5,'; IMPL=',I5)", something(findlast(!=(' '), cx), 1), o.icod, o.impl)
    end
    algcmp_code!(s, D, String(cx), true, ast)
    irc > 0 && (_algcmp_rpt(s, ast); errgro!(s, 12))
    op_if!(s)
    acts = ScheduledActivity[]; items = Pair{Symbol,Any}[]
    s.control.ev_open = EvOpen(cond, irc > 0 ? EvLeft(loc) : ast, iwait, acts, items, acts, items, 0, Union{Nothing,Vector{String}}[nothing],
                                  [EvLeg(acts, items, nothing, nothing)])
    s.control.lopevn = true
    return
end

# evtact.f EVTHEN: the event's first activity group. What was scheduled between IF and THEN belongs to none. Outside an event, or
# a second THEN ⇒ KEYDMP + FVS16.
function _ev_then!(s::StandState, kr::KeywordReader, rec::KeywordRecord)
    ev = s.control.ev_open
    (ev === nothing || ev.nlegs > 0) && (kerr!(s, 16; irecnt = kr.record_count); return)
    empty!(ev.acts); empty!(ev.items)
    _ev_leg!(s, ev, rec, kr)
    return
end

# evtact.f:121-251 (EVTHEN / EVALSO, label 5): the next leg, its echo, and the branch-weight multiplier the card may carry — a PPE
# branch weight (IEVACT(IEVA,6), read only by OPSAME's duplicate-group test), so it changes nothing in a single-stand run. A
# PARMS(…) multiplier still reads its '&' continuation records (RECORD*80, evtact.f:170-205): characters past MXEXPR are
# ERRGRO(.TRUE.,4) and the records left are read as keywords (MEASURED FVSie_up: FVS04 + FVS01), END ⇒ ERRGRO(.FALSE.,2).
function _ev_leg!(s::StandState, ev, rec::KeywordRecord, kr::KeywordReader)
    ev.nlegs += 1
    ev.nlegs > 9 && errgro!(s, 22)
    op_then!(s)
    ke(s, "(/A8,'   ACTIVITIES WHICH FOLLOW WILL NOT BE ','SCHEDULED UNTIL THE EVENT HAPPENS (WHEN THE ','LOGICAL EXPRESSION IS TRUE).')", _a8(rec.name))
    if rec.parms_field <= 0
        if rec.present[1]
            ke(s, "(T12,'BRANCH WEIGHT MULTIPLIER = ',F12.5)", rec.values[1])
            ev.legs[end].weight = rec.values[1]
            o = _opcom(s); o === nothing || (o.parms[o.impl] = Float32(rec.values[1]); o.impl += 1)       # evtact.f:128-131
        end
        return
    end
    txt = uppercase(join(rpad.(first.(rec.fields[rec.parms_field:min(7, length(rec.fields))], 10), 10)))
    rpt(s, "(T12,'MULTIPLIER= ',70A1)", string.(collect(txt)))
    cx = collect(txt)
    while (a = findfirst(==('&'), cx)) !== nothing           # evtact.f:160-205, the same record walk as OPNEWC's
        eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)
        r = collect(rpad(first(read_raw_line!(kr), 80), 80))
        resize!(cx, a - 1); amp = false
        for i in 1:something(findlast(!=(' '), r), 1)
            r[i] = uppercase(r[i]); push!(cx, r[i])
            r[i] == '&' && (amp = true; break)
            length(cx) >= _EV_MXEXPR && (rpt(s, "(T12,A)", String(r)); errgro!(s, 4); return)
        end
        rpt(s, "(T12,A)", String(r))
        amp || break
    end
    ast, irc, leaves = ev_compile(rstrip(String(cx)); s = s)
    for l in leaves; _ev_register_unknown!(s, l); end
    algcmp_code!(s, rpt_on(s) && dbg(s, "INITRE"), rstrip(String(cx)), false)
    irc > 0 ? (_algcmp_rpt(s, ast); errgro!(s, 12)) : (ev.legs[end].weight = _ev_resolve_consts(s, ast))
    return
end

# ALSOTRY (evtact.f EVALSO): close this activity group and open an ALTERNATIVE one (next leg) for the same event; over 9 legs
# ⇒ FVS22. Outside an IF/THEN ⇒ KEYDMP + FVS16. (The stock oracles SIGSEGV here — EVALSO references EVTHEN's LKECHO dummy,
# evtact.f:116; semantics measured on a private build that only fixes that reference.)
function _ev_alsotry!(s::StandState, kr::KeywordReader, rec::KeywordRecord)
    ev = s.control.ev_open
    (ev === nothing || ev.nlegs <= 0) && (kerr!(s, 16; irecnt = kr.record_count); return)
    push!(ev.leg_labels, nothing)
    ev.sink_acts = ScheduledActivity[]; ev.sink_items = Pair{Symbol,Any}[]   # an alternative group: only PPE schedules it
    push!(ev.legs, EvLeg(ev.sink_acts, ev.sink_items, nothing, nothing))
    _ev_leg!(s, ev, rec, kr)
    return
end

# ENDIF (evtact.f EVEND): closes the open event; with none open, or before its THEN ⇒ KEYDMP + FVS16 (the event stays open).
function _ev_endif!(s::StandState, kr::KeywordReader)
    ev = s.control.ev_open
    (ev === nothing || ev.nlegs <= 0) && (kerr!(s, 16; irecnt = kr.record_count); return)
    _ev_close!(s, "ENDIF")
end

# EVEND: register the event (its first group) and leave LOPEVN. Every group's label set enters LBDSET's default. `kwd` = the card
# that closes it (IF, ENDIF, PROCESS). An IF without THEN has no group: IF and PROCESS drop it without counting it.
function _ev_close!(s::StandState, kwd::AbstractString = "")
    ev = s.control.ev_open
    ev === nothing && return
    s.control.ev_open = nothing; s.control.lopevn = false
    ev.nlegs <= 0 && return
    s.control.ev_x.ievt += 1                            # evtact.f:266 IEVT=IEVT+1 (compile errors included)
    append!(s.control.ag_groups, ev.leg_labels)
    if !isempty(kwd)
        op_endif!(s); ke(s, "(/A8,'   ACTIVITIES WHICH FOLLOW WILL BE SCHEDULED.')", _a8(kwd))
    end
    for (l, g) in zip(ev.legs, ev.leg_labels); l.label = g; end
    push!(s.control.conditionals,
          ConditionalActivity(ev.ast, ev.acts, ev.cond, ev.leg_labels[1], ev.items, ev.iwait, Int32(-1), ev.legs))
    return
end

# The activity containers an OPNEW-scheduling handler appends to (one per jl activity store). While an event is open their
# growth during one keyword is that keyword's activity for the event (`_ev_capture!`); `_ev_put!` re-dates it when it fires.
_ev_containers(s::StandState) = (
    s.control.schedule, s.control.multipliers, s.control.htgstp_events, s.control.fixmort_events,
    s.control.fertilize_events, s.control.volume_events, s.control.list_acts, s.control.compute_defs,
    s.fire === nothing ? nothing : s.fire.fire_schedule, s.estab.addtrees, s.control.mistpinf, s.control.mistpref,
    s.control.ev_x.parms_acts, s.control.acts.fixcw, s.control.acts.permafrost, s.control.acts.resage, s.control.acts.ccadj,
    s.control.acts.mismod, s.climate === nothing ? nothing : s.climate.acts,
    # the extension models: what they look for with OPFIND in a cycle
    s.fire === nothing ? nothing : s.fire.user.acts, s.fire === nothing ? nothing : s.fire.snaginit,
    s.root_disease isa RootDiseaseState ? s.root_disease.acts : nothing, s.wpbr isa WpbrState ? s.wpbr.activities : nothing,
    s.dfb isa DfbState ? s.dfb.mansched_years : nothing, s.dfb isa DfbState ? s.dfb.windthr : nothing,
    s.dftm isa DftmState ? s.dftm.mansched_years : nothing, s.mpb isa MpbState ? s.mpb.outbreak_years : nothing,
    s.wsbwe isa WsbweState ? s.wsbwe.defol_sched : nothing, s.wsbwe isa WsbweState ? s.wsbwe.setprb : nothing,
    s.wsbwe isa WsbweState ? s.wsbwe.com.sprayw : nothing, s.wwpb isa WwpbState ? s.wwpb.outreqs : nothing,
    s.cover isa CoverState ? s.cover.idts : nothing, s.mistletoe isa MistletoeState ? s.mistletoe.acts : nothing)
const _EV_KINDS = (:schedule, :multipliers, :htgstp, :fixmort, :fertilize, :volume, :lists, :compute, :fire, :addtrees,
                   :mistpinf, :mistpref, :parms, :fixcw, :permafrost, :resage, :ccadj, :mismod, :climate,
                   :ffe, :snaginit, :rd, :wpbr, :dfb, :dfbwin, :dftm, :mpb, :defol, :setprbio, :bwspray, :wwpb, :cover, :newmist)
# Those that live in the state of an extension, which a stand has once its keyword block is read.
const _EV_EXT = (:fire, :climate, :ffe, :snaginit, :rd, :wpbr, :dfb, :dfbwin, :dftm, :mpb, :defol, :setprbio, :bwspray, :wwpb, :cover, :newmist)
"The root disease and blister rust lists have their OPDONE flags beside them."
function _ev_done_flags!(s::StandState)
    r = s.root_disease; r isa RootDiseaseState && resize!(r.act_done, length(r.acts))
    w = s.wpbr; w isa WpbrState && resize!(w.act_done, length(w.activities))
    return
end

function _ev_capture!(f, s::StandState, kw::AbstractString)
    ev = s.control.ev_open
    lens = map(c -> c === nothing ? 0 : length(c), _ev_containers(s))
    # the fuels of the input database were scheduled when it was read, not by the event whose FMIN card starts the fire model
    first_fmin = ev isa EvOpen && kw == "FMIN" && s.fire === nothing
    s.control.ev_x.fmin_in_event = first_fmin
    r = f()
    s.control.ev_x.fmin_in_event = false
    ev isa EvOpen || return r
    for (k, c, n) in zip(_EV_KINDS, _ev_containers(s), lens)
        (c === nothing || length(c) <= n) && continue
        new = splice!(c, n+1:length(c))
        if k === :schedule
            append!(ev.sink_acts, new)
        else
            # a PARMS card: `pos` = the event's plain cards before it (`_ev_schedule!`)
            for x in new; push!(ev.sink_items, k => (k === :parms ? merge(x, (pos = length(ev.sink_acts),)) : x)); end
        end
        k === :fire && _fire_sync!(s.fire)
    end
    _ev_done_flags!(s)
    first_fmin && ffe_schedule_db_fuels!(s)
    # ECON (ecin.f addEvent under OPMODE LMODE): PRETEND/SPECCST/SPECRVN/STRTECON field 1 is the wait — captured by
    # `_ec_add_event!` into `if_capture`.
    if s.econ !== nothing && s.econ.calc !== nothing && s.econ.calc.if_capture !== nothing
        for e in s.econ.calc.if_capture; push!(ev.sink_items, :econ => e); end
        s.econ.calc.if_capture = nothing
    end
    return r
end

# PARMS on an activity keyword (initre.f `IF (IPRMPT.GT.0)` branches → base/opnewc.f). Every vbase/initre.f OPNEWC keyword,
# mapped to the consumer whose OPGET evaluates its PRMS (OPEVAL, opfind.f:83-86) — the phase `ev_opeval!` runs at — and how
# the PRMS become the jl activity (the raw OPNEW PRMS each consumer reads, so the consumer applies its own limits):
#   :grincr — top of GRINCR, before EVMON (grincr.f:92 SETSITE act 120, :206 PRMFROST act 445);
#   :cut    — CUTS, after EVMON phase 1 (the kw_thin! family, cut modifiers, YARDLOSS 203, THINQFA 237, PRUNE 249);
#   :mult   — after EVMON phase 2: MULTS (DGDRIV/HTGF/REGENT/MORTS), FIXDG/FIXHTG (grincr.f:463/502), FIXMORT (morts.f:781);
#             and FERTILIZ (ffin.f:23-33; FFERT grincr.f:564: no EVTSTV load lies between);
#   :gradd  — GRADD after FMMAIN: HTGSTOP/TOPKILL (gradd.f:158), MCDEFECT/BFDEFECT (sdefet.f:33-48; VOLKEY in UPDATE's
#             VOLS, gradd.f:180), CRNMULT (crown.f, gradd.f:250), FIXCW (cwidth.f, :254);
#   :resage — RESAGE after DISPLY (fvs.f:406, act 443); :sstage — SSTAGE's UPDATECCCOEF (sstage.f:96, CCADJ act 444).
const _PARMS_KW = merge(Dict(k => (:cut, v) for (k, v) in _THIN_ICFLAG),
    Dict("SPECPREF" => (:cut, Int32(201)), "MINHARV" => (:cut, Int32(200)), "SPLEAVE" => (:cut, Int32(206)),
         "TCONDMLT" => (:cut, Int32(202)), "LEAVESP" => (:cut, Int32(206)), "SETPTHIN" => (:cut, Int32(248)),
         "THINPT" => (:cut, Int32(15)), "YARDLOSS" => (:cut, Int32(203)), "THINQFA" => (:cut, Int32(17)),
         "PRUNE" => (:cut, Int32(249)),
         "BAIMULT" => (:mult, :bai), "HTGMULT" => (:mult, :htg), "REGHMULT" => (:mult, :regh),
         "REGDMULT" => (:mult, :regd), "MORTMULT" => (:mult, :mort), "FIXDG" => (:mult, :fixdg),
         "FIXHTG" => (:mult, :fixhtg), "FIXMORT" => (:mult, :fixmort),
         "HTGSTOP" => (:gradd, :htgstop), "TOPKILL" => (:gradd, :topkill), "CRNMULT" => (:gradd, :crn),
         "FIXCW" => (:gradd, :fixcw), "FERTILIZ" => (:mult, :fertiliz),
         "MCDEFECT" => (:gradd, :mcdefect), "BFDEFECT" => (:gradd, :bfdefect),
         "SETSITE" => (:grincr, :setsite), "PRMFROST" => (:grincr, :prmfrost),
         "RESETAGE" => (:resage, :resage), "CCADJ" => (:sstage, :ccadj)))

# PARMS inside the FMIN block (fire/base/fmin.f: every OPNEWC branch, IPRMPT must be 2): the FFE consumer's OPGET evaluates
# the PRMS raw — no fmin.f keyword-time preset/clamp — and the consumer applies its own (e.g. fmsalv.f:139-149 "in case of
# call through PARMS"). FMSALV runs in CUTS (:cut); the others are read by FMMAIN / FMBURN / FMUSRFM / FMTRET (:fmmain, after
# EVMON phase 2). (:ffe, code) = an FFE activity list entry (`ffe_schedule!`), Int32 = a `schedule` activity.
const _FMIN_PARMS = Dict("SALVSP" => (:cut, Int32(2501)), "SALVAGE" => (:cut, Int32(2520)),
    "PILEBURN" => (:fmmain, Int32(2523)), "FUELMOVE" => (:fmmain, Int32(2530)), "SIMFIRE" => (:fmmain, :simfire),
    "MOISTURE" => (:fmmain, (:ffe, 2505)), "FLAMEADJ" => (:fmmain, (:ffe, 2507)), "FUELTRET" => (:fmmain, (:ffe, 2525)),
    "DROUGHT" => (:fmmain, (:ffe, 2529)), "FUELMODL" => (:fmmain, (:ffe, 2538)), "DEFULMOD" => (:fmmain, (:ffe, 2539)),
    "FIRECALC" => (:fmmain, (:ffe, 2549)), "FMODLIST" => (:fmmain, (:ffe, 2550)), "FMORTMLT" => (:fmmain, :fmortmlt))
# PARMS inside the ESTAB block (estb/esin.f: OPNEWC with the IPRMPT field as found — no IPRMPT = 2 test there): PLANT /
# NATURAL (430/431, PRMS = species, TPA, % survival, age, height, shade), STOCKADJ, SPECMULT, HTADJ and SPROUT are fetched by ESNUTR and
# what it calls (gradd.f:229), after the fire model has set FIRE and its other variables (gradd.f:118), as is CLAUTOESTB (CLAUESTB, gradd.f:223);
# RESETAGE (443, the base RESAGE activity). NATURAL's STOADJ/NOAUTALY/NOINGROW are set at keyword time (esin.f:1300).
const _ESTAB_PARMS = Dict("PLANT" => (:gradd, Int32(430)), "NATURAL" => (:gradd, Int32(431)),
                          "STOCKADJ" => (:gradd, Int32(440)), "RESETAGE" => (:resage, :resage),
                          "SPECMULT" => (:gradd, Int32(95)), "HTADJ" => (:gradd, Int32(442)),
                          "SPROUT" => (:gradd, Int32(450)))
# PARMS inside the CLIMATE block (clin.f): 2801/2803 are fetched in GRADD's MORTS and DGDRIV, 2802/2804 later — all after EVMON.
const _CLIM_PARMS = Dict("CLMORTMULT" => (:mult, (:clim, Int32(2801))), "CLAUTOESTB" => (:gradd, (:clim, Int32(2802))),
                         "CLGROWMULT" => (:mult, (:clim, Int32(2803))), "CLMXDENMLT" => (:mult, (:clim, Int32(2804))))
# PARMS inside the ECON block (ecin.f loadParms): PRETEND is fetched in ECSTATUS (before and after CUTS), the others in ECCALC.
const _ECON_PARMS = Dict("ECPRETEND" => (:econ0, (:econ, Int32(2605))), "ECSPECCST" => (:econ1, (:econ, Int32(2607))),
                         "ECSPECRVN" => (:econ1, (:econ, Int32(2608))))
_parms_spec(kw::AbstractString) = haskey(_PARMS_KW, kw) ? _PARMS_KW[kw] :
                                  haskey(_FMIN_PARMS, kw) ? _FMIN_PARMS[kw] :
                                  haskey(_CLIM_PARMS, kw) ? _CLIM_PARMS[kw] :
                                  haskey(_ECON_PARMS, kw) ? _ECON_PARMS[kw] : _ESTAB_PARMS[kw]

"""
    kw_parms!(s, rec, kr, kw)

OPNEWC (base/opnewc.f): an activity keyword whose fields from IPRMPT on carry `PARMS(expr, …)`. IPRMPT ≠ 2 ⇒ KEYDMP +
FVS25, ignored. The expression text is fields IPRMPT..7 (10 columns each), continued over following records while a `&`
is present (opnewc.f:35-57), compiled by ALGCMP (failure ⇒ FVS12); the activity is scheduled at IDT (field 1, default 1)
with its parameters still to be computed (IACT(I,2) = −KODE): OPEVAL evaluates them when the activity is fetched.
"""
function kw_parms!(s::StandState, rec::KeywordRecord, kr::KeywordReader, kw::AbstractString; anyfield::Bool = false)
    idt = rec.present[1] ? unsafe_trunc(Int32, Float32(rec.values[1])) : Int32(1)
    kw == "RESETAGE" && !anyfield && (idt = Int32(1))   # initre.f:9500-9516: IDT=1, field 1 read only on the non-PARMS path
    (rec.parms_field != 2 && !anyfield) && (kerr!(s, 25); return)
    rpt_on(s) && _echo_opnewc(s, rec, idt)
    txt = uppercase(join(rec.fields[rec.parms_field:min(7, length(rec.fields))]))
    while (a = findfirst('&', txt)) !== nothing           # opnewc.f:35-57: '&' ⇒ the next record replaces it onward
        eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)   # opnewc.f:160-163 (fatal)
        nxt = uppercase(rstrip(first(read_raw_line!(kr), 80)))   # RECORD*80 (opnewc.f:37), chars 1..ISTLNB (J=1 if blank)
        isempty(nxt) && (nxt = " ")
        # opnewc.f:84-97: each char before the record's first '&' advances ICEX from IAMP; past MXEXPR ⇒ ERRGRO(.TRUE.,4),
        # KODE=1: no activity, and the rest of the expression is read as keywords (MEASURED FVSie_up: FVS04 + FVS01).
        k = findfirst('&', nxt)
        (a - 1) + (k === nothing ? length(nxt) : k - 1) >= _EV_MXEXPR && (errgro!(s, 4); return)
        rpt(s, "(T12,A)", nxt)
        txt = txt[1:prevind(txt, a)] * nxt
    end
    ast, irc, leaves = ev_compile(String(strip(txt)); s = s)
    for l in leaves; _ev_register_unknown!(s, l); end             # ALGCMP's EVMKVs: FVS_Compute has a column for them
    irc > 0 || (ast = _ev_resolve_consts(s, ast))
    algcmp_code!(s, rpt_on(s) && dbg(s, "OPNEWC"), rstrip(txt), false, (ast isa EvCall ? (ast.args,) : ())...)
    (ast isa EvCall && ast.name === :PARMS) || (_algcmp_rpt(s, ast); errgro!(s, 12); return)
    rpt_on(s) && op_newc!(s, idt, _parms_code(kw), ast.args)
    s.control.acts.seq += 1
    push!(s.control.ev_x.parms_acts, (kw = String(kw), idt = idt, args = ast.args, seq = Int(s.control.acts.seq),
                                      pos = length(s.control.schedule)))
    if kw == "SIMFIRE"
        # The SIMFIRE activity exists (dated) from now on — the cycle's fire bookkeeping sees it before FMBURN's OPGET
        # evaluates its PRMS: a placeholder (NaN wind, the PARMS sequence number) that `_parms_store!` fills.
        push!(s.fire.fire_schedule, (Float32(idt), NaN32, Float32(s.control.acts.seq), 0f0, 0f0, 0f0, 0f0))
        s.control.ev_open isa EvOpen || _fire_sync!(s.fire)
    end
    return
end

_simfire_slot(fs, seq::Integer) = findfirst(x -> isnan(x[2]) && Int(x[3]) == seq, fs.fire_schedule)

# Mutable INITRE flags the keyword handlers set (FVS MORDAT / LNOTRE).
mutable struct _KwFlags
    trees_loaded::Bool   # an explicit TREEDATA (or a DATABASE TreeSQL) was processed — FVS MORDAT
    notrees::Bool        # NOTREES suppresses the default tree read
end

# LCVOLS / LBVOLS / LMORT (initre.f): the user changed the cubic volumes, the board volumes, the mortality — "USER ..." labels
# of the main report. MCFDLN, MCDEFECT and VOLUME stop before it under FIAVBC; SDIMAX and TREESZCP after a bad species.
function _label_flags!(s::StandState, kw::AbstractString, erred::Bool)
    c = s.control
    if kw == "MCFDLN" || kw == "MCDEFECT" || kw == "VOLUME"; c.fia_nvb || (c.do_cuft_vol = true)
    elseif kw == "BFFDLN" || kw == "BFDEFECT" || kw == "BFVOLUME"; c.do_bdft_vol = true
    elseif kw == "MORTMULT" || kw == "BAMAX" || kw == "FIXMORT"; c.mort_on = true
    elseif (kw == "SDIMAX" || kw == "TREESZCP") && !erred; c.mort_on = true
    end
    return
end

# One keyword record through its INITRE option (initre.f GO TO (…), NUMBER). Returns :process for PROCESS, else :ok.
# Between a THEN and its ENDIF the same handlers run (FVS has one reader; OPNEW consults LOPEVN), and `process_keywords!`
# moves whatever activity they scheduled into the open event (`_ev_capture!`).
function _kw_dispatch!(s::StandState, rec::KeywordRecord, kr::KeywordReader, base_path::AbstractString,
                       kw::AbstractString, fl::_KwFlags)
    nerr0 = length(s.control.error_msgs)
    rpt_on(s) && (_mrep(s).e[:spbad] = false)
    if     kw == "DESIGN";   kw_design!(s, rec)
    elseif kw == "TFIXAREA"; kw_tfixarea!(s, rec)      # total fixed plot area (notre.f:45)
    elseif kw == "CUTEFF";   kw_cuteff!(s, rec)        # default cut/affect proportion EFF (initre.f:5400)
    elseif kw == "NUMCYCLE"; kw_numcycle!(s, rec)
    elseif kw == "MODTYPE";  kw_modtype!(s, rec)       # CR GENGYM model type IMODTY (cr/sitset.f)
    elseif kw == "TIMEINT";  kw_timeint!(s, rec)      # cycle length (period); default 5
    elseif kw == "GROWTH";   kw_growth!(s, rec)        # input growth-data type codes + measurement periods (initre.f:2300)
    elseif kw == "INVYEAR";  kw_invyear!(s, rec)
    elseif kw == "SITECODE"; kw_sitecode!(s, rec)
    elseif kw == "STDINFO";  kw_stdinfo!(s, rec)
    elseif kw == "MANAGED";  kw_managed!(s, rec)       # managed-stand flag → DGF kplant term (dgf.f:179)
    elseif kw == "PRMFROST" && s.variant isa Ontario      # option 146: metric/vbase/initre.f's computed GO TO has 145 targets, see FIAVBC
        rpt_on(s) && _echo_process(s, rec); return :process
    elseif kw == "PRMFROST"; kw_permafrost!(s, rec)    # AK permafrost DGF modifier LPERM (keywds.f TABLE(146), grincr.f:203)
    elseif kw == "BAMAX";    kw_bamax!(s, rec)         # max basal area → SDImax override (initre.f:6800)
    elseif kw == "SDIMAX";   kw_sdimax!(s, rec)        # per-species SDImax + PMSDIL/PMSDIU (initre.f:3072)
    elseif kw == "RANNSEED"; kw_rannseed!(s, rec)      # reseed the main RNG stream (initre.f:6300)
    elseif kw == "SVS";      kw_svs!(s, rec)           # SVS visualization data path (svkey.f)
    elseif kw == "DGSTDEV";  kw_dgstdev!(s, rec)       # DGSD bound on stochastic DG variation (initre.f:5900)
    elseif kw == "NOCALIB";  kw_nocalib!(s, rec)       # disable DG self-calibration per species (initre.f:5800)
    elseif kw == "CHEAPO"                              # initre.f:2524-2532 opt 63: JOSUME, LECBUG, LECON (report_cheapo.jl; no table)
        rec.present[1] && (kr.josume = Int(_ifx(rec.values[1])))
        rpt_on(s) && (e = _mrep(s).e; e[:josume] = kr.josume; e[:lecon] = true; e[:lecbug] = rec.present[6])
    elseif kw == "CALBSTAT"                            # initre.f:2757-2763 opt 83: JOCALB, FNMIN, NCALHT
        kr.jocalb = rec.present[1] ? Int(_ifx(rec.values[1])) : kr.josume
        rpt_on(s) && (_mrep(s).e[:jocalb] = kr.jocalb)
        rec.present[2] && (s.control.cal_fnmin = Float32(rec.values[2]))   # FNMIN (large-tree DG calibration minimum)
        s.control.cal_fnmin < 3f0 && (s.control.cal_fnmin = 3f0)
        rec.present[3] && (s.control.cal_ncalht = trunc(Int, Float32(rec.values[3])))   # NCALHT=IFIX(ARRAY(3))
        s.control.cal_ncalht < 3 && (s.control.cal_ncalht = 3)
    elseif kw == "STATS"                               # initre.f:1323-1335 opt 36: LSTATS; field 1 = ALPHA (∉(0,1) ⇒ 0.05)
        s.control.lstats = true
        rec.present[1] && (s.control.stats_alpha = Float32(rec.values[1]))
        (s.control.stats_alpha <= 0f0 || s.control.stats_alpha >= 1f0) && (s.control.stats_alpha = 0.05f0)
    elseif kw == "SERLCORR"; kw_serlcorr!(s, rec)      # ARMA(1,1) DGSCOR phi/theta (initre.f:9300)
    elseif kw == "READCORD"; kw_readcord!(s, kr)       # read large-tree DG correction COR2 → DGCON (initre.f:5600)
    elseif kw == "REUSCORD"; kw_reuscord!(s)           # reuse prior COR2 (initre.f:5700)
    elseif kw == "READCORH"; kw_readcorh!(s, kr)       # read large-tree HTG correction HCOR2 → HTCON (initre.f:6900)
    elseif kw == "REUSCORH"; kw_reuscorh!(s)           # reuse prior HCOR2 (initre.f:7000)
    elseif kw == "READCORR"; kw_readcorr!(s, kr)       # read small-tree HTG correction RCOR2 → RHCON (initre.f:7500)
    elseif kw == "REUSCORR"; kw_reuscorr!(s)           # reuse prior RCOR2 (initre.f:7600)
    elseif kw == "RESETAGE"; kw_resetage!(s, rec)      # rebase stand age at a date (resage.f act 443)
    elseif kw == "SDICALC";  kw_sdicalc!(s, rec)       # SDI method + thresholds (LZEIDE drives report+mortality, initre.f:14000)
    elseif kw == "COMPRESS"; kw_compress!(s, rec)      # schedule record compression (engine: compress.jl apply_compress!/_merge_classes!, IBM EIGEN — validated bit-exact)
    elseif kw == "STDIDENT"; ke(s, 9999, _a8(rec.name)); kw_stdident!(s, kr)
    elseif kw == "MGMTID"; ke(s, 9999, _a8(rec.name)); kw_mgmtid!(s, kr); ke(s, 7110, s.plot.mgmt_id)
    elseif kw == "TREEFMT"; ke(s, 9999, _a8(rec.name)); kw_treefmt!(s, kr)
        rpt_on(s) && (f = rpad(s.control.tree_format, 160); _mrep(s).e[:ltrerd] = true; ke(s, 1560, f[1:80], f[81:160]))
        fl.trees_loaded && errgro!(s, 7)              # initre.f:680 IF (MORDAT)
    elseif kw == "IF";       kw_if!(s, rec, kr)
    elseif kw == "ENDIF";    _ev_endif!(s, kr)
    elseif kw == "ESTAB";    kw_estab!(s, rec, kr)
    elseif kw == "DATABASE"; kw_database!(s, rec, kr) && (fl.trees_loaded = true)  # DBS in/out block; TreeSQL ⇒ MORDAT
    elseif kw == "FMIN";     kw_fmin!(s, rec, kr)      # Fire & Fuels Extension block (SIMFIRE/FLAMEADJ)
    elseif kw == "ECON";     kw_econ!(s, rec, kr; if_block = s.control.lopevn)      # ECON economic-analysis block (ANNUCST/HRVVRCST/HRVRVN)
    elseif kw == "CLIMATE";  kw_climate!(s, rec, kr)   # Climate-FVS block (CLIMDATA/GROWMULT/… → s.climate)
    # SPROUT/NOSPROUT are establishment-extension sub-keywords (read by ESIN inside an
    # ESTAB…END block, esin.f opt 26/27) — NOT top-level base keywords (the Fortran base
    # processor rejects a standalone SPROUT with "INVALID KEYWORD"). Handled in kw_estab!.
    elseif kw == "TREEDATA"                         # initre.f option 4: fields 3/4 = SDLO/SDHI, 5 = screened species
        rec.present[1] && (kr.istdat = Int(trunc(rec.values[1])))   # initre.f:628 ISTDAT=IFIX(ARRAY(1))
        # a species SPDECD does not know ⇒ GOTO 10 before CALL INTREE (:638); PROCESS then reads the tree data (:263)
        _kw_screen!(s, rec, 3, 4, 5; species_only_if_set = true) || return :ok
        rpt_on(s) && _echo_treedata(s, rec, kr.istdat)
        # initre.f:613-614: a non-blank field 2 (any value) ⇒ IRDPLV=1, the records' plot site fields are read
        load_trees!(s, _istdat_path(kr, base_path); kr = kr, irdplv = rec.present[2] ? 1 : 0); fl.trees_loaded = true
    elseif kw == "REWIND"                           # initre.f option 18: unit in field 1, default ISTDAT
        ke(s, 1410, _a8(rec.name), rec.values[1] >= 1f0 ? unsafe_trunc(Int, rec.values[1]) : kr.istdat)
        u = rec.values[1] >= 1f0 ? unsafe_trunc(Int, rec.values[1]) : kr.istdat
        delete!(kr.unit_pos, u); u == kr.iread || delete!(kr.streams, u)
    elseif kw == "OPEN";   kw_open!(s, rec, kr)       # initre.f opt 84 → keyopn.f
    elseif kw == "CLOSE"                            # initre.f opt 85 (:8700-8730)
        if rec.present[1] && rec.values[1] > 0f0
            u = Int(trunc(rec.values[1])); switch_input!(kr, rec.values[2] > 0f0 ? Int(trunc(rec.values[2])) : IREAD)   # IREAD = I2
            u == kr.iread || close_unit!(kr, u)
        else
            kerr!(s, 4)                             # KEYDMP + ERRGRO(.TRUE.,4)
        end
    elseif kw == "NOTREES"                            # initre.f opt 82 (:2750-2753): LNOTRE and ESEZCR ⇒ INADV=1, also when
        fl.notrees = true; s.control.ev_x.notrees = true; s.estab.inadv = true       # trees are read all the same (TREEDATA, DATABASE)
    elseif kw == "NOAUTOES"; _esnoau!(s, kw)               # initre.f opt-72
    elseif kw == "THINQFA"; kw_thinqfa!(s, rec, kr)   # 2-record keyword
    elseif kw == "SPGROUP"; kw_spgroup!(s, rec, kr)   # species group: name + next-record species list
    elseif kw == "CWEQN";   kw_cweqn!(s, rec, kr)     # user crown-width equation (initre.f option 9; cwidth.f:67)
    elseif kw == "DATASCRN"; _kw_screen!(s, rec, 1, 2, 3)  # input-tree DBH screen (initre.f option 127)
    elseif kw == "PTGROUP"; kw_ptgroup!(s, rec, kr)   # named inventory point group (initre.f option 142)
    elseif kw == "THEN";    _ev_then!(s, kr, rec)
    elseif kw == "ALSOTRY"; _ev_alsotry!(s, kr, rec)       # evtact.f EVALSO: next activity group (outside IF/THEN ⇒ FVS16)
    elseif kw == "SPCODES"; kw_spcodes!(s, rec, kr, fl.trees_loaded)   # species alpha codes JSP (initre.f option 50)
    elseif kw == "DEFECT";  kw_defect!(s, rec, kr)    # DBH-class cubic/board defect proportions (initre.f option 119)
    elseif kw == "LOCATE";  kw_locate!(s, rec)        # TLAT/TLONG/ISTATE/ICNTY (initre.f option 113)
    elseif kw == "STANDCN"                            # initre.f option 121: READ(IREAD,'(A)') DBCN (CHARACTER*40)
        eof(kr.io) || (l = read_raw_line!(kr); s.control.stand_cn = String(strip(first(l, 40))))
        ke(s, 12110, _a8(rec.name), s.control.stand_cn)
    elseif kw == "SPLABEL"; kw_splabel!(s, kr)        # stand policy label set (initre.f option 31 → LBSPLR)
    elseif kw == "AGPLABEL"                           # option 32 → LBAGLR: outside IF/THEN (LOPEVN false) the set is read,
        set, kode = _lb_read_set!(kr)                 # "NOT PART OF AN ACTIVITY GROUP AND WILL BE IGNORED" (lbaglr.f:74);
        ev = s.control.ev_open; rpt_on(s) && _echo_agplabel(s, set, kode, ev isa EvOpen)   # inside, AGLSET(IEVA)/LENAGL(IEVA) = the current group's set, LBSETS on
        if kode <= 1                                  # (lbaglr.f:69-72). Only the first group's label gates scheduling single-
            kode == 1 && rcdset!(s, 1)                # stand (evmon.f:262-289); every group's set enters LBDSET's default.
            if ev isa EvOpen                          # Truncated ⇒ RCDSET 1 (:57-63), outside a group ⇒ RCDSET 1 (:74-81),
                ev.leg_labels[end] = set              # end of data ⇒ nothing (:37-40).
                s.control.lbsets = true
            else
                rcdset!(s, 1)
            end
        end
    elseif _metric_variant(s.variant) && (kw == "CFVOLEQU" || kw == "BFVOLEQU"); kw_volequ!(s, rec, kr, kw == "BFVOLEQU")
    elseif kw == "CFVOLEQU"; errgro!(s, 46)           # initre.f:9900 deprecated — FVS46 warning, records NOT read (commented out)
    elseif kw == "BFVOLEQU"; errgro!(s, 45)           # initre.f:9950 deprecated — FVS45 warning, records NOT read
    elseif kw == "ADDFILE"                             # initre.f option 22 (:3200): read on from another unit, back at its end
        if rec.present[1]
            u = Int(_ifx(rec.values[1])); ke(s, 1410, _a8(rec.name), u)
            kr.icl1 = kr.iread; switch_input!(kr, u)
        else
            kerr!(s, 4)
        end
    elseif kw == "DEBUG"; _kw_debug!(s, rec, kr)      # initre.f option 20 (:3000)
    elseif kw == "COMPUTE"; kw_compute!(s, rec, kr)   # event-monitor variable block (NAME = expr … END)
    elseif kw == "NOTRIPLE"; s.control.no_tripling = true         # NOTRIP (initre.f:2251); ICL4 stays, and a NUMTRIP card does not take it back (grincr.f:77)
    elseif kw == "NUMTRIP";  rec.present[1] && (s.control.icl4 = unsafe_trunc(Int32, rec.values[1]))  # ICL4 (initre.f:2538)
    elseif haskey(_THIN_ICFLAG, kw); kw_thin!(s, rec, _THIN_ICFLAG[kw])
    elseif kw == "SPECPREF"; kw_thin!(s, rec, Int32(201))   # cut modifier: species preference
    elseif kw == "MINHARV";  kw_thin!(s, rec, Int32(200))   # cut modifier: minimum-harvest thresholds
    elseif kw == "SPLEAVE";  kw_thin!(s, rec, Int32(206))   # cut modifier: leave named species
    elseif kw == "TCONDMLT"; kw_thin!(s, rec, Int32(202))   # cut modifier: tree-condition weight (TCWT)
    elseif kw == "YARDLOSS"                                 # yarding loss (initre.f:3463-3512, option 103)
        # A dated CUTS activity 203 (OPNEW(KODE,IDT,203,3,ARRAY(2))): field 1 = date/cycle (blank ⇒ cycle 1),
        # PRMS = PRLOST (field 2, blank 0), PRDSNG (field 3, blank 0), PRCRWN (field 4, blank 1), each clamped to [0,1].
        # PRLOST = proportion of the harvest lost in yarding (left on site); of that LOSS, PRDSNG is downed + (1−PRDSNG)
        # standing snags. CUTS applies it to the cut methods that follow it in this cycle's date/input order (cuts.f:1457).
        yr = rec.present[1] ? unsafe_trunc(Int32, rec.values[1]) : Int32(1)
        prlost = rec.present[2] ? clamp(Float32(rec.values[2]), 0f0, 1f0) : 0f0
        prdsng = rec.present[3] ? clamp(Float32(rec.values[3]), 0f0, 1f0) : 0f0
        prcrwn = rec.present[4] ? clamp(Float32(rec.values[4]), 0f0, 1f0) : 1f0
        push!(s.control.schedule, ScheduledActivity(yr, Int32(203), (prlost, prdsng, prcrwn, 0f0, 0f0, 0f0)))
    elseif kw == "SETPTHIN"; kw_thin!(s, rec, Int32(248))   # point-thin prescription (point, metric)
    elseif kw == "POINTREF"                                 # initre.f option 131: ITHNPI = NINT(field 1); outside 0..2 ⇒ 1
        if rec.present[1]
            ip = unsafe_trunc(Int32, Float32(rec.values[1]) + 0.5f0)
            if ip < 0 || ip > 2
                kerr!(s, 4); kw!(s, 13105); ip = Int32(1)       # initre.f:5421-5425
            end
            s.control.ithnpi = ip
        end
    elseif kw == "THINPT";   kw_thin!(s, rec, Int32(15))    # point thin (residual + class + dir)
    elseif kw == "BAIMULT";  kw_mult!(s, rec, :bai)   # diameter-growth (BA-increment) multiplier
    elseif kw == "HTGMULT";  kw_mult!(s, rec, :htg)   # height-growth multiplier
    elseif kw == "MORTMULT"; kw_mult!(s, rec, :mort)  # mortality-rate multiplier
    elseif kw == "REGHMULT"; kw_mult!(s, rec, :regh)  # regen height-growth multiplier
    elseif kw == "REGDMULT"; kw_mult!(s, rec, :regd)  # regen diameter-growth multiplier
    elseif kw == "TREESZCP"; kw_treeszcp!(s, rec)     # per-species size cap (SIZCAP)
    elseif kw == "FIXDG";    kw_mult!(s, rec, :fixdg)  # one-shot DG scaler (grincr.f:451)
    elseif kw == "FIXHTG";   kw_mult!(s, rec, :fixhtg) # one-shot HTG scaler (grincr.f:492)
    elseif kw == "HTGSTOP";  kw_htgstp!(s, rec, 110)   # top-damage: scale height growth
    elseif kw == "TOPKILL";  kw_htgstp!(s, rec, 111)   # top-damage: top-kill (htgstp.f)
    elseif kw == "FIXMORT";  kw_fixmort!(s, rec)       # forced-mortality override (morts.f:781)
    elseif kw == "FIXCW";    kw_fixcw!(s, rec)         # crown-width multiplier (cwidth.f act 90)
    elseif kw == "CCADJ";    kw_ccadj!(s, rec)         # canopy-cover overlap coefficient (sstage.f act 444)
    elseif kw == "PRUNE";    kw_prune!(s, rec)         # crown pruning (cuts.f act 249)
    elseif kw == "VOLUME" && s.control.fia_nvb; errgro!(s, 49)   # initre.f:1793-1800 deactivated by FIAVBC
    elseif kw == "VOLUME";   kw_volume!(s, rec; in_if = s.control.lopevn)     # cubic merch-standard override (volkey.f)
    elseif kw == "BFVOLUME"; kw_bfvolume!(s, rec; in_if = s.control.lopevn)   # board-foot merch-standard override (volkey.f)
    elseif kw == "MCDEFECT" && s.control.fia_nvb; errgro!(s, 50)   # initre.f:1509-1516 deactivated by FIAVBC
    elseif kw == "MCDEFECT"; kw_mcdefect!(s, rec)      # cubic-volume defect curve (sdefet.f/vols.f)
    elseif kw == "BFDEFECT"; kw_bfdefect!(s, rec)      # board-foot defect curve (sdefet.f/vols.f)
    elseif kw == "VOLEQNUM" && s.control.fia_nvb      # initre.f:4893-4898: deactivated by FIAVBC, silently
    elseif kw == "VOLEQNUM"                           # NVEL equation numbers (initre.f:4890); between THEN and
        s.control.lopevn && errgro!(s, 55)            # ENDIF: OPMODE ⇒ ERRGRO(.TRUE.,55), then processed as usual
        kw_voleqnum!(s, rec)
    elseif kw == "FERTILIZ"; kw_fertiliz!(s, rec)      # fertilizer growth response (ffin.f/ffert.f)
    elseif kw == "MCFDLN" && s.control.fia_nvb; errgro!(s, 50)   # initre.f:1450-1458 deactivated by FIAVBC
    elseif kw == "MCFDLN";   kw_mcfdln!(s, rec)        # cubic form-model coefs CFLA0/CFLA1 (sdefln.f)
    elseif kw == "BFFDLN"                              # board form-model coefs BFLA0/BFLA1 (sdefln.f); under FIAVBC
        s.control.fia_nvb && errgro!(s, 51)            # initre.f:1480-1486 warns (FVS51) and still applies it
        kw_bffdln!(s, rec)
    elseif kw == "CRNMULT";  kw_mult!(s, rec, :crn)    # crown-ratio-change multiplier (crown.f:319)
    elseif kw == "CYCLEAT";  kw_cycleat!(s, rec)       # extra cycle-boundary year (initre.f opt 134)
    elseif kw == "SETSITE";  kw_setsite!(s, rec)       # scheduled mid-run site-index/BAMAX/SDImax change (act 120)
    elseif kw == "TREELIST"; kw_listact!(s, rec, 80)   # schedule a tree list (initre.f opt 17 → PRTRLS(1))
    elseif kw == "CUTLIST";  kw_listact!(s, rec, 199)  # schedule a cut list  (initre.f opt 92 → PRTRLS(2) from CUTS)
    elseif kw == "ATRTLIST"; kw_listact!(s, rec, 198)  # schedule an after-treatment list (opt 135 → PRTRLS(3))
    elseif kw == "STRCLASS"; kw_strclass!(s, rec)      # activate SSTAGE structural-stage classification (ksstag.f)
    elseif kw == "NOHTDREG"; kw_nohtdreg!(s, rec)      # HT-DBH calibration (LHTDRG) per species
    elseif kw == "MORTMSB";  kw_mortmsb!(s, rec)       # alternate "mature-stand breakup" mortality (msbmrt.f)
    elseif kw == "RDIN" && rd_extension_linked(s.variant); kw_rdin!(s, rec, kr)   # Western Root Disease (WRD) block (RRTYPE/RRINIT/SAREA/… → s.root_disease); exrd.f-stub builds fall through
    elseif kw == "DFB";      kw_dfbin!(s, rec, kr)     # Douglas-fir Beetle block (keywds.f opt 100; MANSTART/MANSCHED/OLENGTH/EXYRMORT/… → s.dfb + gated DFBDRV mortality seam)
    elseif kw == "DFTM";     kw_dftmin!(s, rec, kr)    # Douglas-fir Tussock Moth block (keywds.f opt 7; REPORT/NUMCLASS/MANSTART/RANSCHED/PROBMETH/… → s.dftm)
    elseif kw == "BRUST";    kw_brin!(s, rec, kr)      # White Pine Blister Rust block (keywds.f opt 75; PRUNE/EXCISE/RUSTINDX/BRSEED/CANKDATA/… → s.wpbr; wpbr.jl)
    elseif kw == "MPB";      kw_mpbin!(s, rec, kr)      # Mountain Pine Beetle block (keywds.f 'MPB'; MPBSTART/POPDYN/INITMORT/QVALUES/… → s.mpb + gated Cole rate-of-loss mortality seam)
    elseif kw == "WSBW";     kw_wsbwe!(s, rec, kr)      # Western Spruce Budworm block (keywds.f opt 8 'WSBW'; DEFOL/GENDEFOL/OBSCHED/DAMAGE/… → s.wsbwe)
    elseif kw == "COVER";    kw_coverin!(s, rec, kr)    # COVER understory/canopy-cover block (keywds.f opt 46 → CVIN; CANOPY/SHRUBS/COVER/… → s.cover; REPORT-ONLY, INERT for growth/mort)
    elseif kw == "BMIN";     kw_wwpbin!(s, rec, kr)     # Westwide Pine Beetle stand-level block (keywds.f opt 126; MAINOUT/TREEOUT/BKPOUT/VOLOUT/END → s.wwpb; rejected with FVS11, except in with_disabled_insects)
    elseif kw == "MISTOE";   kw_mistoe!(s, rec); s.control.dm_block_open = true; dbg_any(s) && _tr_misin(s, true)  # BC NEWSPRED/NISI dwarf-mistletoe (#196): activate DM extension
    elseif kw == "NEWSPRED"; kw_newspred!(s, rec)      #   use the NISI spatial spread model (misin.f opt 12)
    elseif kw in _DM_TUNE_KEYWORDS && s.variant isa BritishColumbia   # metric/newmist/misin.f opts 13-30: NISI tuning
        kw_dmtune!(s, rec, kr, kw)                      #   (DMCRTHRD/DMSED/DMOPAQ/…/DMBCI/DMBCA; other variants' misin: FVS01)
    elseif kw == "MISTPRT";  kw_mistprt!(s, rec)       #   DM report request (misin.f opt 6)
    elseif kw == "MISTMULT"; kw_mistmult!(s, rec, kr)   #   DM spread-probability multipliers (misin.f opt 1: YPLMLT/YNGMLT)
    elseif kw == "MISTPINF"; kw_mistpinf!(s, rec, kr)   #   forced initial DM infection (misin.f opt 10 → misinf.f MISINF)
    elseif kw == "MISTGMOD"; kw_mistmod!(s, rec, kr, Int32(2005))  #   DM diameter-growth proportions (misin.f opt 7 → misdgf.f)
    elseif kw == "MISTHMOD"; kw_mistmod!(s, rec, kr, Int32(2004))  #   DM height-growth proportions (misin.f opt 2 → mishgf.f)
    elseif kw == "MISTMORT"; kw_mistmort!(s, rec, kr)   #   DM mortality multiplier (misin.f opt 5 → mismrt.f)
    elseif kw == "MISTPREF"; kw_mistpref!(s, rec, kr)  #   DM cutting preferences (misin.f opt 4 → miscpf.f; cuts.f:1080)
    elseif kw == "MISTABLE"; kw_mistable!(s, rec, kr)
    elseif kw == "ORGANON";  kw_organon!(s, kr)         # initre.f opt 143 → vorganon/orin.f ORIN (OC/OP only)
    elseif kw == "MISTOFF";  s.control.misflg = false; xe(s, :misin, 820, rec.name)  #   misin.f opt 8 (:446): MISFLG=.FALSE. ⇒ no damage-code DMR (misdam.f:64), no BC NEWSI
    elseif kw == "PROCESS";  rpt_on(s) && _echo_process(s, rec); return :process
    elseif kw == "FIAVBC"                               # initre.f opt 147: LFIANVB ⇒ METHC=10 NSVB volume + biomass/carbon for every
        # species (sitset.f NVBEQDEF, fvsvol.f NVBC, gradd.f:324/cuts.f:1792 PCTILE, dbs_fiavbc_*.f tables, fmsvol.f). MEASURED
        # FVSsn_up: it changes the .sum volumes (1990 TCuFt 1384→1412, MCuFt 1239→1170), so ignoring it would be silently wrong.
        # BC (canada/bc/initre.f:228-243, 146 targets) and ON (metric/vbase/initre.f:225-240, 145) share base/keywds.f,
        # where FIAVBC is option 147, but their computed GO TO stops short of it: an out-of-range index falls through
        # to the next statement, option 1 (PROCESS) — MEASURED FVSbc_dbfix / FVSon_up: "FIAVBC   PROCESS THE STAND."
        # and the keywords after it start a second (empty) stand.
        s.variant isa Union{BritishColumbia,Ontario} && (rpt_on(s) && _echo_process(s, rec); return :process)
        kw_fiavbc!(s, rec)
    elseif kw in KNOWN_NOOP || kw in variant_noop_keywords(s.variant)
        # recognized no-op — variant-agnostic, or inert for this variant
    else
        # unrecognized keyword — record it so it can't hide as a SILENT gap (YARDLOSS was one such
        # gap in snt01.key/sn.key). Surfaced via s.control.unrecognized_keywords for tests/diagnostics.
        # Only plausible keyword NAMES (alphabetic first char) — not stray numeric data-record tokens.
        (!isempty(kw) && isletter(first(kw))) && push!(s.control.unrecognized_keywords, kw)
        # initre.f:140-170 FNDKEY miss ⇒ ERRGRO(.TRUE.,1). The END closing a linked MISTOE block (whose
        # sub-keywords jl reads at this level; misin.f consumes them in FVS) is not a base-reader record.
        if kw == "END" && s.control.dm_block_open
            s.control.dm_block_open = false
            xe(s, :misin, 310, rec.name)
            dbg_any(s) && _tr_misin(s, false)
        elseif !(kw in FVS_BASE_KEYWORDS)
            fndkey_miss!(s, rec, kr)
        end
    end
    erred = length(s.control.error_msgs) > nerr0
    _label_flags!(s, kw, erred)
    echo_card!(s, rec, kw, erred)
    return :ok
end

"""
    process_keywords!(state, kr, base_path) -> Symbol

Process keyword records from `kr` until PROCESS / STOP / EOF. `base_path` is the
keyword file path with the extension stripped (used to locate the `.tre` file for
TREEDATA). Returns the terminating reason (:process, :stop, :eof).
"""
# initre.f PROCESS: FVS08 when no projectable tree record was read and NOTREES (LNOTRE) was not given
# (initre.f:280-285), and the default HABTYP call with a blank code for a stand whose KODTYP was never set
# (initre.f:384-387 — no DB PV_CODE, no STDINFO habitat).
function _process_errgro!(s::StandState, notrees::Bool)
    # FVS08 (initre.f:280-285) is written before the default HABTYP's FVS14 (:384-387; canada/bc/initre.f:291 / :393):
    # MEASURED FVSkt_up bare FIA stands 22404917010497 / 31445998010690 / 720724089290487 — FVS_Error FVS08 then FVS14.
    if s.trees.n < 1 && !notrees
        errgro!(s, 8; irec1 = s.trees.n, irecrd = s.control.irecrd)
        rpt_on(s) && (kw!(s, 106); rpt_esezcr(s))
        s.control.lstknt = Int32(0); s.control.nstknt = Int32(0)     # :291-292 LSTKNT=1 (IPTKNT 0), NSTKNT=0
    end
    dbg_any(s) && _tr_dampro(s)                            # initre.f:298 DAMPRO
    rpt_on(s) && rpt_brsor(s)                              # initre.f:305 TRESOR
    finalize_plot_counts!(s)                               # FVS38 / FVS09 (initre.f:330-334), also ahead of the FVS14
    (rpt_on(s) && !s.control.fatal) ? rpt_default1(s, () -> _process_location!(s)) : _process_location!(s)
    return
end
function _process_location!(s::StandState)
    s.plot.user_forest_code == 0 && _stdinfo_forkod!(s)    # initre.f:383 IF(KODFOR.EQ.0) CALL FORKOD, after FVS08/09, before HABTYP
    s.control.forkod_ran || forkod_errgro!(s, 0)           # its FVS03
    if !s.control.habtyp_done
        dbg_hab_mark!(s)
        s.plot.spctrn_itype = 0                            # HABTYP writes ITYPE after the tree records did
        if !s.control.ev_x.habtyp_2ndpass; habtyp_errors!(s, "", strip(s.plot.pv_ref), 0)   # PCOMX = '2NDPASS ' after a SETSITE card
        elseif s.variant isa Union{CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon}; _r56_habtyp_pass2!(s); end
        # sn/habtyp.f:135-144: that call also leaves PCOM = SNECU(122), 231DD (its DG, site and fuel terms)
        s.variant isa Southern && (s.plot.eco_unit = rpad(resolve_eco_unit("", 0), 10))
    elseif s.variant isa Union{CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon} && s.plot.habitat_input == 0
        _r56_habtyp_pass2!(s)
    end
    ev_hab_process!(s)                                     # initre.f:384-388 / ca|oc sitset.f ICL5 (Event Monitor HABTYPE)
    return
end

# initre.f:383-388: `IF(KODTYP.EQ.0)` after PROCESS's FORKOD, HABTYP runs again on a blank code. A first pass that left
# KODTYP 0 on a Region-5 forest or with no forest yet set PCOMX='2NDPASS ' (habtyp.f:320-327), so no FVS14/PVREF error
# now; with the forest known a Region-6 forest takes the default plant association (NC/CA CWC221 = ITYPE 46, SO CPS111 =
# 49) — the ITYPE so/ca/nc sitset reads (habitat_code on the R6 forests). MEASURED FVSca_up / FVSso_up STDINFO blank
# forest + habitat 1 (FVS14): every species SDIMAX 815 / SI of CWC221.
function _r56_habtyp_pass2!(s::StandState, kodtyp::Int = 0)
    habtyp_errors!(s, "", "", kodtyp; pass2 = true)
    p = s.plot; kf = Int(p.user_forest_code); v = s.variant
    ir6 = v isa SouthCentralOregon ? kf in (601, 602, 620, 799) : v isa Klamath ? (kf == 611 || kf == 712) : kf >= 600
    p.habitat_code = ir6 ? p.habitat_input : Int32(0)
    return nothing
end

# misin.f / canada newmist misin.f DATA TABLE: the sub-keywords a linked MISTOE block reads (jl reads them at the base
# level while `dm_block_open`).
const _MISIN_KEYWORDS = Set(["MISTMULT", "MISTHMOD", "END", "MISTPREF", "MISTMORT", "MISTPRT", "MISTGMOD", "MISTOFF",
    "MISTPINF", "MISTABLE"])
const _MISIN_KEYWORDS_BC = union(_MISIN_KEYWORDS, ["NEWSPRED", "DMCRTHRD", "DMSED", "DMOPAQ", "DMKTUNE", "DMSTUNE", "DMITUNE",
    "DMETUNE", "DMLIGHT", "DMDEATH", "DMCAP", "DMCLUMP", "DMAUTO", "DMTABLE", "DMOPQMLT", "DMFLOWER", "DMBCI", "DMBCA"])

function process_keywords!(s::StandState, kr::KeywordReader, base_path::AbstractString)
    fl           = _KwFlags(false, false)
    s.control.insects_all = get(task_local_storage(), :fvsjl_disabled_insects, false)
    nkw          = 0       # real keywords seen (0 ⇒ bare STOP/EOF, not a stand)
    # INITRE end (initre.f:334-336): if no TREEDATA keyword ran, read the tree file once
    # anyway — so a stand without TREEDATA (e.g. snt01's FFE stand, which only REWINDs the
    # shared data unit) still gets its trees. NOTREES (bare stands) suppresses this; STOP and the end of the
    # file return before it (initre.f:141-151).
    finish(reason) = (_ev_close!(s, reason === :process ? "PROCESS" : "");
                      reason === :process && nkw > 0 && !fl.trees_loaded && !fl.notrees && !s.control.lorgprep &&
                      load_trees!(s, _istdat_path(kr, base_path); kr = kr, inline = false);
                      s.control.fatal && return :fatal;      # INTREE's FVS13 (initre.f:2108 IRTNCD test ⇒ RETURN)
                      # INPFILE sets LNOTRE without MORDAT (orin.f:310, org_intree.f): PROCESS then counts no points
                      # (initre.f:263-267 LSTKNT=1, NSTKNT=0 ⇒ IPTKNT 0 ⇒ IPTINV 1 unless the file's NPTS / DESIGN gave it)
                      (s.control.lorgprep && !fl.trees_loaded) && (s.control.lstknt = Int32(0); s.control.nstknt = Int32(0));
                      reason === :process && _process_errgro!(s, fl.notrees || s.control.lorgprep); reason)
    while true
        inblock = kr.at_end                          # the last keyword's block ran into the end of the file: its reader stops (FVS02)
        rec = read_keyword!(kr; ldebug = s.control.dm_block_open ? "MISIN" : nothing)
        # (ON note: an earlier port zeroed fields 1-4 of every initre-read card for Ontario, emulating the
        # KEYRDR stack smash of the stale METRIC canada/on initre.f/esin.f/dbsin.f ARRAY/KARD/LNOTBK(7)
        # buffers vs keyrdr.f's NF=12. The live oracle FVSon_g16 was rebuilt 2026-09-02 with those buffers
        # at (12) — the base/CA/BC declaration — and now reads every field (ont01: INVYEAR 2004, STDINFO
        # age 15, DESIGN IPTINV 11, NUMCYCLE honoured), so the emulation is gone.)
        s.control.dm_block_open && blk_stop!(s, kr, rec) && continue             # MISIN's records come through here
        if rec.status == KW_EOF
            (kr.icl1 == 0 || inblock) && return finish(:eof)
            switch_input!(kr, kr.icl1); kr.icl1 = 0; continue          # the end of an ADDFILE file (initre.f:146-155)
        end
        rec.status == KW_STOP && return finish(:stop)
        kw = strip(rec.name)
        isempty(kw) && continue                      # blank-line record
        nkw += 1
        kw in FVS_BASE_KEYWORDS && (s.control.dbs_inited = s.control.ev_x.kw_found = true)   # FNDKEY found ⇒ LFIRST: GRINIT … DBSINIT (initre.f:172-196)
        (kw in FVS_BASE_KEYWORDS && !s.control.dm_block_open) && echo_open!(s, rec, kw)
        # ex*.f stub IN entry (exrd.f RDIN, excov.f CVIN, exmist.f MISIN, exclim.f CLIN): ERRGRO(.TRUE.,11) and return
        # without reading the block, so every following record goes through the base reader (initre.f FNDKEY): a name
        # not in keywds.f's TABLE is ERRGRO(.TRUE.,1) FVS01 and is otherwise ignored.
        if wwpb_one_card(s, kw) && !s.control.dm_block_open
            kw_wwpb_one!(s, kw, rec, kr); continue
        elseif !s.control.dm_block_open && (kw in ext_stub_keywords(s.variant) || kw in disabled_insect_keywords(s))
            errgro!(s, 11); s.control.ext_stub_strict = true; continue
        elseif !s.control.dm_block_open && unlinked_insect(s, kw)
            kw == "WSBW" || errgro!(s, 11)                          # exbudl.f says nothing
            s.control.ext_stub_strict = true; continue
        elseif s.control.ext_stub_strict && !s.control.dm_block_open && !(kw in FVS_BASE_KEYWORDS)
            fndkey_miss!(s, rec, kr); continue
        elseif s.control.dm_block_open && rec.status == KW_PARMS
            errgro!(s, 6; irecnt = kr.record_count); continue          # misin.f:135-142 (KODE < 0)
        elseif s.control.dm_block_open && !(kw in (s.variant isa BritishColumbia ? _MISIN_KEYWORDS_BC : _MISIN_KEYWORDS))
            # Inside a MISTOE block every record goes to MISIN, whose FNDKEY knows only its own TABLE: anything else — a
            # base keyword included — is ERRGRO(.TRUE.,1) FVS01 and ignored (mistoe/misin.f:151, metric/newmist/misin.f:181).
            # MEASURED FVSbc_dbfix: a DMLIGHT whose point list swallowed MISTOE's END left DATABASE/SUMMARY/MISRPTS/TREELIDB
            # each FVS01 (no DBS tables written) until the DATABASE block's END closed MISTOE.
            (isletter(first(kw))) && push!(s.control.unrecognized_keywords, kw)
            fndkey_miss!(s, rec, kr); continue
        elseif !(kw in FVS_BASE_KEYWORDS) && !s.control.dm_block_open
            # initre.f:140-170: the base reader's FNDKEY knows only keywds.f's TABLE — an FFE (fmin.f), ESTAB (esin.f),
            # DM (misin.f) or ECON keyword met OUTSIDE its block is FVS01 and otherwise ignored (MEASURED FVSsn_up:
            # SIMFIRE/POTFIRE/CARBREPT/CARBCALC/FMORTMLT/SALVAGE/AUTALLY/NOSPROUT/INGROW/THRSHOLD/LEAVESP/MISTMULT/
            # MISTOFF/NOAUTALY/NOINGROW/NEWSPRED/DMAUTO/MISTPRT/MOISTURE/FUELMOVE/END each FVS01, nothing applied).
            (isletter(first(kw))) && push!(s.control.unrecognized_keywords, kw)
            fndkey_miss!(s, rec, kr); continue
        end
        # canada/on/initre.f and canada/bc/initre.f carry the same in-place metric ARRAY conversions (diffed statement by
        # statement: BC's set equals ON's, THINQFA included) — e.g. BC THINBBA ARRAY(2)·M2pHAtoFT2pACR (bc initre.f:3602).
        _metric_variant(s.variant) && _on_metric_decode!(rec)
        ev = s.control.ev_open
        disp = (rec.status == KW_PARMS && haskey(_PARMS_KW, kw)) ? () -> (_label_flags!(s, kw, false); kw_parms!(s, rec, kr, kw); :ok) :
                                                                     () -> _kw_dispatch!(s, rec, kr, base_path, kw, fl)
        r = ev === nothing ? disp() : _ev_capture!(disp, s, kw)
        # fvsGetRtnCode ≠ 0 after the option (initre.f's IRTNCD tests, e.g. :1304 after EVUSRV, :2786 after KEYOPN): INITRE
        # RETURNs at once — no INITRE tail (tree read, FORKOD, SITSET), fvs.f:100-101 RETURNs, main.f90 stops the run.
        s.control.fatal && return :fatal
        r === :process && return finish(:process)   # finish: initre.f:257 EVEND(…,IPRMPT=-1) closes an IF left open
    end
end
