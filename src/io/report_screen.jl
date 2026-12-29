# =============================================================================
# report_screen.jl — SCREEN: the summary table on the terminal (JOSCRN, 6) as the run progresses: SUMHED ({vbase,metric/vbase}/sumhed.f) at the
# inventory, then a line for each cycle (disply.f:418-425, metric/vbase/disply.f:553-574). On the terminal it appears only in a run through
# src/api/session.jl, not in one of `run_keyfile`; another unit gets it in either.
# =============================================================================

_screen_unit(s) = (m = _mrep(s); m === nothing || haskey(m.e, :silent) || !(get(m.e, :lscrn, false)::Bool) ? 0 : Int(get(m.e, :joscrn, 6)))
function _screen_w!(s, u::Int, f::String, list...)
    u == 6 && (l = _list_units(s); l === nothing || !l.screen) && return
    unit_w!(s, u, f, list...)
end

const _SCREEN_TOP = "/T16,'SUMMARY STATISTICS (BASED ON TOTAL STAND AREA)',/,76('-')/"
const _SCREEN_RULE = "'---- ----- --- --- --- ---- ----- ----- ----- ----- ','--- --- --- ---- --- ---'"
const _SCREEN_HEAD = Dict(
    (:us, :east) => "(" * _SCREEN_TOP * "T8,'START OF SIMULATION PERIOD    REMOVALS/ACRE',4X,'AFTER TREATMENT GROWTH',/,T6,28('-'),1X,17('-'),1X,16('-')," *
        "' CU FT',/,T6,'TREES',9X,'TOP',6X,'MERCH TREES MERCH SAWLG',9X,'TOP',6X,'PER YR',/,'YEAR /ACRE  BA SDI  HT  QMD '," *
        "'CU FT /ACRE CU FT BD FT  BA SDI  HT  QMD ACC MOR',/," * _SCREEN_RULE * ")",
    (:us, :west) => "(" * _SCREEN_TOP * "T8,'START OF SIMULATION PERIOD    REMOVALS/ACRE',4X,'AFTER TREATMENT GROWTH',/,T6,28('-'),1X,17('-'),1X,16('-')," *
        "' CU FT',/,T6,'TREES',9X,'TOP',6X,'TOTAL TREES TOTAL MERCH',9X,'TOP',6X,'PER YR',/,'YEAR /ACRE  BA SDI  HT  QMD '," *
        "'CU FT /ACRE CU FT BD FT  BA SDI  HT  QMD ACC MOR',/," * _SCREEN_RULE * ")",
    (:metric, :canada) => "(" * _SCREEN_TOP * "T7,'START OF SIMULATION PERIOD    REMOVALS/HA  ',3X,'AFTER TREATMENT   GROWTH',/,T6,28('-'),1X,17('-'),1X,16('-')," *
        "'    CU M',/,T6,'TREES',9X,'TOP',6X,'  GTV TREES   GTV   GMV',9X,'TOP',6X,' PER YR',/,'YEAR   /HA  BA SDI  HT  QMD '," *
        "' CU M   /HA  CU M  CU M  BA SDI  HT  QMD ACC MOR',/," * _SCREEN_RULE * ")")

"SUMHED"
function mr_screen_head!(s::StandState)
    u = _screen_unit(s); u == 0 && return
    vc = uppercase(variant_code(s.variant)); met = _metric_variant(s.variant)
    s.variant isa CentralRockies && (vc = "CR-" * ("SM", "SP", "BP", "SF", "LP")[clamp(Int(s.plot.model_type), 1, 5)])
    _screen_w!(s, u, "(/T19,A," * (met ? "' FVS METRIC VARIANT -- RV:'" : "' FVS VARIANT -- RV:'") * ",A10/)", vc, FVS_VERSION_DATE)
    _screen_w!(s, u, "(/T9,'STAND = ',A26,'  MANAGEMENT CODE = ',A4/)", rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4))
    t = first(s.control.title, 72); i1 = findfirst(!=(' '), t)
    if i1 !== nothing
        i2 = findlast(!=(' '), t)
        _screen_w!(s, u, "(T" * lpad((81 - i2 + i1) ÷ 2, 2, '0') * ",A)", t[i1:i2])
    end
    east = s.variant isa Union{CentralStates,LakeStates,Northeast,Southern}
    _screen_w!(s, u, _SCREEN_HEAD[met ? (:metric, :canada) : (:us, east ? :east : :west)])
    return
end

"The line of the cycle that has just ended; `r` = its row in English units (IOSUM)."
function mr_screen_row!(s::StandState, r)
    u = _screen_unit(s); u == 0 && return
    fmt = "(I4,I6,3I4,F5.1,4I6,3I4,F5.1,I4,I4)"
    if _metric_variant(s.variant)
        n(x) = Int(round(x, RoundNearestTiesAway))
        ha(x) = n(Float32(x) / ACRE_TO_HA); v(x) = n(Float32(x) * FT3PACRE_TO_M3PHA); b(x) = n(Float32(x) * FT2PACRE_TO_M2PHA)
        ht(x) = n(Float32(x) * FT_TO_M); cm(x) = Float32(x) * IN_TO_CM
        _screen_w!(s, u, fmt, Int(r.year), ha(r.tpa), b(r.ba), ha(r.sdi), ht(r.topht), cm(r.qmd), v(r.cuft), ha(r.rem_tpa), v(r.rem_cuft), v(r.rem_mcuft),
                   b(r.at_ba), ha(r.at_sdi), ht(r.at_topht), cm(r.at_qmd), v(r.accretion), v(r.mortality))
    else
        _screen_w!(s, u, fmt, Int(r.year), Int(r.tpa), Int(r.ba), Int(r.sdi), Int(r.topht), Float32(r.qmd), Int(r.cuft), Int(r.rem_tpa), Int(r.rem_cuft),
                   Int(r.rem_bdft), Int(r.at_ba), Int(r.at_sdi), Int(r.at_topht), Float32(r.at_qmd), Int(r.accretion), Int(r.mortality))
    end
    return
end
