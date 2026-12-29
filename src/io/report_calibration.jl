# =============================================================================
# report_calibration.jl — "CALIBRATION STATISTICS" of the main report: CRATET, DGDRIV and REGENT at LSTART, SDICHK and NOTRE.
#
# {variant}/cratet.f, dgdriv.f and regent.f print the same table everywhere; the variants differ only in the column where the
# numbers start, in the repetition of the FORMATs and, for BC and ON, in a leading blank (`_cal_fmt`).
# =============================================================================

_cal_lead(v) = (v isa BritishColumbia || v isa Ontario) ? " " : ""

# One row: its title lines and the numbers, 11 to a line. `plain`: the FORMAT without the inner group (T49,11(..)), so further lines
# start at column 1.
function _cal_row(s, title, ed::String, vals; col::Int = 49, plain::Bool = false, tail::String = "")
    b = _cal_lead(s.variant)
    ti = join(("'" * b * x * "'" for x in title), "/")
    rpt(s, plain ? "(/," * ti * ",T$col,11(" * ed * ")" * tail * ")" : "(/," * ti * ",((T$col,11(" * ed * ")/)))", vals...)
    return
end

# IREF / IUSED / KOUNT (lnkchn.f): the species numbered as they first appear among records `recs`.
function _cal_iref(s, recs)
    order = Int[]; cnt = Dict{Int,Int}()
    for i in recs
        sp = Int(s.trees.species[i]); haskey(cnt, sp) || push!(order, sp); cnt[sp] = get(cnt, sp, 0) + 1
    end
    return order, cnt
end

"""
IREF as CRATET leaves it (cratet.f:225-241): the species in the order in which their first records, dead ones included, were read; numbered anew
over the live records when a species has none.
"""
function _cratet_iref(s)
    t = s.trees; n = t.n; nd = Int(t.ndead)
    seq = length(s.calib.input_seq) == n + nd ? sortperm(s.calib.input_seq) : collect(1:n+nd)
    order, _ = _cal_iref(s, seq); live, _ = _cal_iref(s, (i for i in seq if i <= n))
    return n > 0 && length(live) != length(order) ? live : order
end

"cratet.f, from the headings to the count of missing crown ratios; the records must still be as read (ORGANON's PREPARE excepted)."
function mr_calibration_open!(s)
    m = _mrep(s); m === nothing && return
    t = s.trees; v = s.variant; n = t.n; nd = Int(t.ndead); on = v isa Ontario
    if v isa Southern                                                      # sn/cratet.f:82-93
        for j in 1:10:nspecies(v)
            jj = min(j + 9, nspecies(v))
            rpt(s, "(/'SPECIES ',5X,10(A2,6X))", (_nsp(s, k, 1)[1:2] for k in j:jj)...)
            rpt(s, "('SDI MAX ',10F8.0)", (s.plot.sp_sdi_def[k] for k in j:jj)...)
        end
    end
    warn() = !dbg_any(s) && _adjmai_illegal(s) && _adjmai_warn!(s)                       # CRATET's MAICAL (with DEBUG: dbg_maical!)
    n == 0 && warn()                                                                      # its first branch, ITRN = 0
    n + nd == 0 && return
    seq = length(s.calib.input_seq) == n + nd ? sortperm(s.calib.input_seq) : collect(1:n+nd)    # the order the records were read in
    order, cnt = _cal_iref(s, seq)
    c0 = on ? 50 : 49
    names(ord) = rpt(s, "((T$c0,11(1X,A2,3X)/))", (_nsp(s, sp, 1)[1:2] for sp in ord)...)
    under(k) = rpt(s, on ? "((T50,11(A4,2X)/))" : v isa Kootenai ? "(T47,11(A4,2X))" : "(T49,11(A4,2X))", ("----" for _ in 1:k)...)
    rpt(s, "(//'" * _cal_lead(v) * "CALIBRATION STATISTICS:'//)")
    names(order); under(min(length(order), 11))
    row(title, k; kw...) = _cal_row(s, title, "I4,2X", k; col = c0, kw...)
    row(["NUMBER OF RECORDS PER SPECIES"], [cnt[sp] for sp in order])
    warn()
    if nd > 0
        dbg_sec!(s, :dead); dbg_cratet_dead!(s)
        k = [count(i -> Int(t.species[i]) == sp && t.mort_code[i] == 7, n+1:n+nd) for sp in order]
        row(["NUMBER OF RECORDS CODED AS RECENT MORTALITY"], k)
        live, _ = _cal_iref(s, (i for i in seq if i <= n))
        if n > 0 && length(live) != length(order)
            rpt(s, "(/'" * _cal_lead(v) * "***** NOTE:  SPECIES HAVE BEEN DROPPED.')")
            order = live; names(order); under(length(order))
        end
    end
    m.e[:iref] = order
    plain = v isa BlueMountains || v isa Teton || v isa WestSierra || v isa EastCascades
    k0 = dbg_sec!(s, :heights)
    cn(f) = [count(i -> Int(t.species[i]) == sp && f(i), 1:n) for sp in order]
    row(["NUMBER OF RECORDS WITH MISSING HEIGHTS"], cn(i -> t.height[i] <= 0f0 && t.norm_ht[i] >= 0); plain)
    _cal_row(s, ["NUMBER OF RECORDS WITH BROKEN OR DEAD TOPS"], "I4,2X", cn(i -> t.norm_ht[i] < 0); plain,
             col = v isa SoutheastAlaska ? 549 : c0)                        # ak/cratet.f FORMAT 9007 has T549
    dbg_sec!(s, :missing_cr)
    row(["NUMBER OF RECORDS WITH MISSING CROWN RATIOS"], cn(i -> t.crown_pct[i] <= 0); plain)
    dbg_any(s) && dbg_cratet_calls!(s)
    dbg_sec!(s, k0)
    return
end

"dgdriv.f: the large-tree calibration; `n[sp]` = N, the growth sample trees used."
function mr_calibration_dg!(s, n::AbstractVector)
    m = _mrep(s); (m === nothing || s.trees.n == 0) && return
    ord = m.e[:iref]::Vector{Int}; c = s.calib; col = s.variant isa Ontario ? 49 : 48
    done(sp) = c.cal_ntree[sp] > 0
    std(sp) = done(sp) || c.cal_stdrat[sp] > 0f0 ? c.cal_stdrat[sp] : 1f0                 # NC, BC and ON have one under NOCALIB too
    _cal_row(s, ["NUMBER OF RECORDS AVAILABLE FOR SCALING", "THE DIAMETER INCREMENT MODEL"], "I5,1X", (Int(n[sp]) for sp in ord); col)
    _cal_row(s, ["RATIO OF STANDARD ERRORS", "(INPUT DBH GROWTH DATA : MODEL)"], "F5.2,1X", (std(sp) for sp in ord); col)
    _cal_row(s, ["WEIGHT GIVEN TO THE INPUT GROWTH DATA WHEN", "DBH GROWTH MODEL SCALE FACTORS WERE COMPUTED"], "F5.2,1X",
             (done(sp) ? c.cal_wci[sp] : 0f0 for sp in ord); col)
    _cal_row(s, ["INITIAL SCALE FACTORS FOR THE", "DBH INCREMENT MODEL"], "F5.2,1X",
             (done(sp) ? c.cal_cortem[sp] : fexp(c.dg_cor[sp]) for sp in ord); col)
    calbstat_dg!(s, [(sp, Int(n[sp]), done(sp) ? c.cal_cortem[sp] : fexp(c.dg_cor[sp]), std(sp),
                      done(sp) ? c.cal_wci[sp] : 0f0) for sp in ord])
    return
end

# dgdriv.f DO 220: a measured increment past the current diameter `dbh` inside bark (the reset itself: `_inventory_dg`, the variants' do220_dg)
function mr_calibration_ib!(s, dbh::AbstractVector{Float32})
    rpt_on(s) && s.control.growth_idg < 2 || return
    t = s.trees; b = _cal_lead(s.variant)
    for i in 1:t.n
        (t.diam_growth[i] > 0f0 && t.height[i] > 4.5f0) || continue
        ib = dbh[i] * variant_bratio(s, t.species[i], dbh[i], t.height[i])
        t.diam_growth[i] > ib && rpt(s, "(/'$(b)NOTE: FOR TREE ',I4,' DG (',F5.2,') IS GREATER THAN IB DBH (',F5.2,')'/'$(b)      DG RESET TO INSIDE BARK DBH.')",
                                     i, t.diam_growth[i], ib)
    end
    return
end

"regent.f label 100: the small-tree calibration."
function mr_calibration_htg!(s)
    m = _mrep(s); m === nothing && return
    s.trees.n == 0 && (rg_lstart_end!(s); return calbstat_bare!(s))
    ord = m.e[:iref]::Vector{Int}; c = s.calib; v = s.variant
    _cal_row(s, ["NUMBER OF RECORDS AVAILABLE FOR SCALING", "THE SMALL TREE HEIGHT INCREMENT MODEL"], "I4,2X", (c.cal_sm_n[sp] for sp in ord);
             col = (v isa Ontario || v isa OregonCoast || v isa Olympic) ? 49 : 48)
    _cal_row(s, ["INITIAL SCALE FACTORS FOR THE SMALL TREE", "HEIGHT INCREMENT MODEL"], "F5.2,1X", (c.cal_sm_cortem[sp] for sp in ord);
             col = v isa Ontario ? 49 : 48)
    calbstat_htg!(s, [(sp, Int(c.cal_sm_n[sp]), c.cal_sm_cortem[sp]) for sp in ord])
    rg_lstart_end!(s)
    return
end

"cratet.f, after the final DENSE: MISCNT (the eastern builds and ON have no mistletoe model: zeros)."
function mr_calibration_mis!(s)
    m = _mrep(s); (m === nothing || s.trees.n == 0) && return
    t = s.trees; v = s.variant
    dm = !(v isa Southern || v isa CentralStates || v isa LakeStates || v isa Northeast || v isa Ontario)
    slash = v isa CentralRockies || v isa Utah
    plain = slash || v isa InlandEmpire || v isa EasternMontana || v isa BlueMountains || v isa CentralIdaho || v isa Kootenai ||
            v isa Teton || v isa WestSierra || v isa EastCascades || v isa BritishColumbia
    _cal_row(s, ["NUMBER OF RECORDS WITH MISTLETOE"], "I4,2X",
             (dm ? count(i -> Int(t.species[i]) == sp && t.dmr[i] > 0, 1:t.n) : 0 for sp in m.e[:iref]::Vector{Int});
             col = v isa Ontario ? 50 : 49, plain, tail = slash ? "/" : "")
    return
end

"dgdriv.f 161 and 9194, regent.f 9194: messages of the calibration itself."
function mr_calibration_note!(s, what::Symbol, sp::Integer, val::Float32 = 0f0)
    rpt_on(s) || return
    b = _cal_lead(s.variant); j = rpad(_jsp(s.coef, sp), 3)
    if what === :poor
        s.variant isa SouthCentralOregon ||                                # so/dgdriv.f has no such message
            rpt(s, "(" * (s.variant isa Ontario ? "'0'" : "//") * ",'" * b * "POOR SELECTION OF GROWTH SAMPLE TREES DETECTED ','FOR SPECIES ',A3," *
                   "'. LARGE TREE DG CALIBRATION ABORTED FOR ','THIS SPECIES.')", j)
    else
        rpt(s, "(T28,'" * b * (what === :dg ? "LARGE TREE DG" : "SMALL TREE HTG") * ": SPECIES = ',I2,' (',A3,') CALCULATED CALIBRATION VALUE = ',F8.2)",
            sp, j, val)
    end
    return
end

"sdichk.f:92-101 (metric/base/sdichk.f): the inventory is denser than its maximum SDI allows."
function mr_sdichk!(s, tpa::Float32, uplim::Float32, sdimax::Float32, pmsdiu::Float32, tem2::Float32)
    rpt_on(s) || return
    if _metric_variant(s.variant)
        rpt(s, "(/,2(' ***************'/),' WARNING: INITIAL STAND ','STOCKING OF ',F8.1,' TREES/HA IS MORE THAN 5% ABOVE THE UPPER LIMIT OF '," *
               "F8.1,' TREES/HA.'/,9X,'UPPER LIMIT IS BASED ON A SDI MAXIMUM OF ',F10.1,' AND AN UPPER',' BOUND OF ',F5.1,' PERCENT OF MAXIMUM.',/," *
               "9X,'MAXIMUM SDI BEING RESET TO',F10.1,' FOR FURTHER PROCESSING.',/2(' ***************'/),/)",
            tpa / ACRE_TO_HA, uplim / ACRE_TO_HA, sdimax / ACRE_TO_HA, pmsdiu * 100f0, tem2 / ACRE_TO_HA)
    else
        rpt(s, "(/,2('***************'/),'FVS41    INITIAL STAND ','STOCKING OF ',F8.1,' TREES/ACRE IS MORE THAN 5% ABOVE THE UPPER LIMIT OF '," *
               "F8.1,' TREES/ACRE.'/,'WARNING: ','UPPER LIMIT IS BASED ON A SDI MAXIMUM OF ',F10.1,' AND AN UPPER',' BOUND OF ',F5.1," *
               "' PERCENT OF MAXIMUM.',/,9X,'MAXIMUM SDI BEING RESET TO',F10.1,' FOR FURTHER PROCESSING.',/2('***************'/),/)",
            tpa, uplim, sdimax, pmsdiu * 100f0, tem2)
    end
    return
end

# =============================================================================
# ORGTAB (vorganon/orgtab.f), OC and OP: the ORGANON parameter settings, at the end of CRATET for a stand with trees.
# =============================================================================
const _ORGTAB = Dict{Int,String}(
    20 => "(130('-'))",
    100 => "(/,'PARAMETER SETTINGS FOR FVS-ORGANON ','SOUTHWEST OREGON MODEL TYPE:')",
    101 => "(/,'PARAMETER SETTINGS FOR FVS-ORGANON ','NORTHWEST OREGON MODEL TYPE:')",
    102 => "(/,'PARAMETER SETTINGS FOR FVS-ORGANON ','STAND MANAGEMENT COOP MODEL TYPE:')",
    120 => "(/T30,'O R G A N O N',/T15,'ORegon Growth ANalysis and projectiON system',/T25,'Growth & Yield Model for')",
    125 => "(T17,'Southwest Oregon Mixed Conifer Forests',//T22,'SW OREGON VERSION, EDITION 9.1')",
    126 => "(T24,'Northwest Oregon Forests',//T22,'NW OREGON VERSION, EDITION 9.1')",
    127 => "(T20,'Stand Management Coop Conifer Forests',//T19,'STAND MANAGEMENT COOP VERSION, EDITION 9.1')",
    130 => "(T28,'by David W. Hann',/T27,'and Mark Hanus',/T28,'College of Forestry',/T25,'Oregon State University',//T24,'This model was funded by:',/T11,'Forestry Intensified Research (FIR) and the USDI BLM')",
    131 => "(T28,'by David W. Hann',/T12,'Martin Ritchie, Chao-Huan Wang, and Abdel Azim Zumrawi',/T28,'College of Forestry',/T25,'Oregon State University',//T24,'This model was funded by the',/T18,'College of Forestry Research Forests')",
    132 => "(T28,'by David W. Hann',/T18,'David D. Marshall and Mark L. Hanus',/T28,'College of Forestry',/T25,'Oregon State University',//T24,'This model was funded by:',/T18,'The Stand Management Cooperative (SMC)')",
    200 => "(//,'                Douglas-fir Site Index: ',F6.2,/,'             Ponderosa Pine Site Index: ',F6.2)",
    201 => "(/,'                   Douglas-fir Max SDI: ',F6.2,/,'               Grand/White Fir Max SDI: ',F6.2,/,'                Ponderosa Pine Max SDI: ',F6.2)",
    210 => "(//,'                Douglas-fir Site Index: ',F6.2,/,'            Western Hemlock Site Index: ',F6.2)",
    211 => "(/,'                   Douglas-fir Max SDI: ',F6.2,/,'                     Grand Fir Max SDI: ',F6.2,/,'               Western Hemlock Max SDI: ',F6.2)",
    310 => "(/,'                    HEIGHT CALIBRATION: No')",
    311 => "(/,'                    HEIGHT CALIBRATION: Yes')",
    320 => "(1X,'     HEIGHT-TO-CROWN BASE CALIBRATION: No')",
    321 => "(1X,'     HEIGHT-TO-CROWN BASE CALIBRATION: Yes')",
    330 => "(1X,'          DIAMETER GROWTH CALIBRATION: No')",
    331 => "(1X,'          DIAMETER GROWTH CALIBRATION: Yes')",
    340 => "(1X,'                      EVEN-AGED STAND: No')",
    341 => "(1X,'                      EVEN-AGED STAND: Yes')",
    342 => "(/'*NOTE -- Stand was declared even-aged, but stand ','age was not entered.',/,'Stand indicator was reset to ','uneven-aged so ORGANON model will run.',/,'However, if this',' is a bare-ground planting scenario, the stand indicator',' will be set back to even-aged.',/)",
    350 => "(1X,'                             TRIPLING: No')",
    351 => "(1X,'                             TRIPLING: Yes')",
    360 => "(1X,'     MAX SDI FOR ADDITIONAL MORTALITY: No')",
    361 => "(1X,'     MAX SDI FOR ADDITIONAL MORTALITY: Yes')",
    400 => "(/T3,'CALIBRATION RATIOS USED FOR THIS RUN:',/T42,'HT/DBH    HTCB    DIAM',/T28,'DOUGLAS FIR:',3F8.2,/T24,'WHITE/GRAND FIR:',3F8.2,/T25,'PONDEROSA PINE:',3F8.2,/T29,'SUGAR PINE:',3F8.2,/T26,'INCENSE-CEDAR:',3F8.2,/T24,'WESTERN HEMLOCK:',3F8.2,/T23,'WESTERN REDCEDAR:',3F8.2,/T28,'PACIFIC YEW:',3F8.2,/T24,'PACIFIC MADRONE:',3F8.2,/T23,'GIANT CHINQUAPIN:',3F8.2,/T33,'TANOAK:',3F8.2,/T24,'CANYON LIVE OAK:',3F8.2,/T26,'BIGLEAF MAPLE:',3F8.2,/T23,'OREGON WHITE OAK:',3F8.2,/T19,'CALIFORNIA BLACK OAK:',3F8.2,/T30,'RED ALDER:',3F8.2,/T24,'PACIFIC DOGWOOD:',3F8.2,/T25,'WILLOW SPECIES:',3F8.2)",
    410 => "(/T3,'CALIBRATION RATIOS USED FOR THIS RUN:',/T42,'HT/DBH    HTCB    DIAM',/T28,'DOUGLAS FIR:',3F8.2,/T30,'GRAND FIR:',3F8.2,/T24,'WESTERN HEMLOCK:',3F8.2,/T23,'WESTERN REDCEDAR:',3F8.2,/T28,'PACIFIC YEW:',3F8.2,/T10,'WHITE ALDER / PACIFIC MADRONE:',3F8.2,/T26,'BIGLEAF MAPLE:',3F8.2,/T11,'OREGON WHITE / CAL BLACK OAK:',3F8.2,/T30,'RED ALDER:',3F8.2,/T24,'PACIFIC DOGWOOD:',3F8.2,/T25,'WILLOW SPECIES:',3F8.2)",
    500 => "(/T5,'VOLUME SPECIFICATIONS FOR THIS RUN:',/T23,'VOLUME EQUATIONS: ORGANON OSU')",
    501 => "(/T19,'SOFTWOODS CF TOP DIB:',F5.1,' INCHES',/T14,'SOFTWOODS CF STUMP HEIGHT:',F5.1,' FEET',/T19,'HARDWOODS CF TOP DIB:',F5.1,' INCHES')",
    502 => "(/T29,'BF TOP DIB:',F5.1,' INCHES',/T21,'LOG TRIM ALLOWANCE:',F5.1,' INCHES',/T28,'BF STUMP HT:',F5.1,' FEET',/T22,'TARGET LOG LENGTH:',F5.1,' FEET',/T21,'MINIMUM LOG LENGTH:',F5.1,' FEET')",
    510 => "(/T5,'VOLUME SPECIFICATIONS FOR THIS RUN:',/T23,'VOLUME EQUATIONS: FVS NATIONAL VOLUME ESTIMATOR LIBRARY')",
    511 => "(/T42,'----- CUBIC FEET -----  ----- BOARD FEET -----',/T32,'SPECIES    MIN       TOP   STUMP     MIN     TOP   STUMP',/T35,'CODE    DBH       DIB      HT     DBH     DIB      HT')",
    512 => "(T37,A2,':',F6.1,2X,5F8.1)",
)
function mr_orgtab!(s)
    v = s.variant; oc = v isa OregonCoast
    ((oc || v isa Olympic) && rpt_on(s) && s.trees.n > 0) || return
    w(n, x...) = rpt(s, _ORGTAB[n], x...)
    c = s.control; ind = c.org_inds; k = oc ? 0 : op_organon_version(s) == 2 ? 1 : 2     # OC, NWO, SMC
    w(20); w(100 + k); w(120); w(125 + k); w(130 + k)
    r = organon_rvars(s); w(oc ? 200 : 210, r[1], r[2]); w(oc ? 201 : 211, r[3], r[4], r[5])
    w(310 + (ind[1] != 0)); w(320 + (ind[2] != 0)); w(330 + (ind[3] != 0)); w(340 + (ind[4] != 0))
    get(_mrep(s).e, :itest, false) && w(342)
    w(350 + (ind[5] != 0)); w(360 + (ind[9] != 0))
    a = s.calib.organon_acalib; w(oc ? 400 : 410, (a[i, j] for j in 1:(oc ? 18 : 11) for i in 1:3)...)
    if c.lorgvols
        w(500); w(501, c.org_cftd, c.org_cfsh, c.org_cftdhw); w(502, c.org_logtd, c.org_logta, c.org_logsh, c.org_logll, c.org_logml)
    else
        c.merch_init || init_merch_standards!(s)
        w(510); w(511); bm, bt = get(_mrep(s).e, :orgbf, (c.sp_bf_dbhmin, c.sp_bf_topd))
        for i in 1:nspecies(v)
            w(512, rpad(s.coef.code_alpha[i], 2), c.sp_dbh_min[i], c.sp_top_diam[i], c.sp_stump_ht[i], bm[i], bt[i], c.sp_bf_stump[i])
        end
    end
    w(20)
    return
end
