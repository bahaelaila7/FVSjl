# =============================================================================
# site_index.jl (britishcolumbia) — BC site/habitat (bc/habtyp.f + bc/becset.f + bc/sitset.f). Chunk 2.
# The BEC string (habtyp.f, becset.f) is parsed in becset.jl; ITYPE and the V2 SEI state are bc_v2_bec! (v2_sei.jl). Here:
# IFOR and SDIDEF = BAMAX/(0.5454154·PMSDIU/100) with the site-series BAMAX (sitset.f).
# =============================================================================

function bc_site_index_setup!(s::StandState)
    p = s.plot
    p.forest_idx <= 0 && (p.forest_idx = Int32(4))    # bc/grinit.f:201 IFOR=4; bc/forkod.f never changes it
    # SDImax (Stage): SDIDEF = BAMAX/(0.5454154·PMSDIU/100). BAMAX from user (control.ba_max) or the
    # BC site-series default (sitset.f SELECT CASE Zone/SubZone/Series, in m²/ha → convert to ft²/ac).
    # The full sitset.f Zone→SubZone→Series BAMAX table is bc_sitset_bamax (becset.jl); ICHmw2/01 (all_BC) = 89 m²/ha (oracle .out
    # "MAXIMUM BASAL AREA FOR ICHmw2/01 IS SET BY DEFAULT TO 89.0 SQ M/HA"). 89/0.2295643 = 387.69 ft²/ac.
    pmsdiu = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0
    z, sz, ser, _ = bc_becset(s)                              # BEC zone (default ICHmw2/01); sitset BAMAX table
    bc_v2_report!(s)                                          # sitset.f:38 CALL BECSET
    bamax = s.control.ba_max > 0f0 ? s.control.ba_max : bc_sitset_bamax(s, z, sz, bc_iseries(ser))
    rpt_on(s) && (_mrep(s).e[:bamax] = bamax)
    @inbounds for sp in 1:15
        p.sp_sdi_def[sp] <= 0f0 && (p.sp_sdi_def[sp] = bamax / (0.5454154f0 * pmsdiu))
    end
    return s
end

site_setup!(s::StandState, ::BritishColumbia) = bc_site_index_setup!(s)

# canada/bc cratet.f:70-110 — at CRATET (after SITSET and NOTRE) the PY (10) site index goes to a 50-YEAR age base
# (Alexander, Tackle & Dahms 1967, RM-29): TEMCCF = Σ CCFCAL(mode 1)·PROB over records 1..IREC1, floored at 125;
# SITEAR(10) = 9.89311 − 0.19177·50 + 0.00124·50² − 0.00082·(TEMCCF−125)·SI + 0.01387·50·SI − 0.0000455·50²·SI.
# The same block as tt|ci|ut|ie/cratet.f (BC keeps only CASE(10)); run from setup_growth! on the NOTRE-expanded PROB.
function bc_cratet_site_adjust!(s::StandState)
    p, t = s.plot, s.trees
    temccf = 0f0
    @inbounds for i in 1:t.n
        temccf += bc_tree_ccf(Int(t.species[i]), t.dbh[i], t.tpa[i])
    end
    temccf < 125f0 && (temccf = 125f0)
    dbg_cratet_sitear!(s, false)
    si = p.sp_site_index[10]
    p.sp_site_index[10] = 9.89311f0 - 0.19177f0 * 50f0 + 0.00124f0 * 50f0^2 -
        0.00082f0 * (temccf - 125f0) * si + 0.01387f0 * 50f0 * si - 0.0000455f0 * 50f0^2 * si
    dbg(s, "CRATET", 1) && for sp in 1:nspecies(s.variant)
        rptl(s, "ISPC,SI,TEMCCF,H= ", sp, sp == 10 ? si : p.sp_site_index[sp], temccf, sp == 10 ? p.sp_site_index[10] : 0f0)
    end
    dbg_cratet_sitear!(s, true)
    return s
end
