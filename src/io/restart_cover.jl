# =============================================================================
# restart_cover.jl — the COVER model in the restart file (CVPUT, pg/cvput.f) ⇄ CoverState.
# CVSUM's arrays (cycle, before/after a cut, …) are FVSjl's rows. The work arrays of one CVCNOP call (ISHAPE, TRFBMS, CRXHT, SD2XHT, HTMAX, HTMIN) stay empty,
# and RESIDC, RESIDH (local to CVBROW) are not in the file: FVS goes on with 0.
# =============================================================================
const _RST_CVS = (:COVOPT => :covopt, :ICVBGN => :icvbgn, :IDIST => :idist, Symbol("CVPUT%IHTYPE") => :ihtype, Symbol("CVPUT%IPHYS") => :iphys, :JOSHRB => :joshrb, :JCVNOH => :jcvnoh,
                  :LBROW => :lbrow, :LCNOP => :lcnop, :LCOV => :lcov, :LCOVER => :lcover, :LCVSUM => :lcvsum, :LSHRUB => :lshrub, :LCVNOH => :lcvnoh, :CRAREA => :crarea, :SAGE => :sage)
const _RST_CVCAL = (:LCALIB => :lcalib, :LCAL1 => :lcal1, :LCAL2 => :lcal2, :NKLASS => :nklass, :SUMCVR => :sumcvr)
const _RST_CVCALV = (:ILAYR => :ilayr, :AVGBHT => :avgbht, :AVGBPC => :avgbpc, :CVAVG => :cvavg, :CVFRAC => :cvfrac, :HTAVG => :htavg, :HTFRAC => :htfrac, :BHTCF => :bhtcf,
                     :BPCCF => :bpccf, :SHRBHT => :shrbht, :SHRBPC => :shrbpc, :XCV => :xcv, :XPB => :xpb, :XSH => :xsh)
const _RST_CVROW = (:SDIAM => :sdiam, :STDHT => :stdht, :TCVOL => :tcvol, :TOTBMS => :totbms, :TPCTCV => :tpctcv, :TPROAR => :tproar, :TRETOT => :tretot, :TIMESD => :timesd)
const _RST_CVROWV = (:CFBXHT => :cfbxht, :PCXHT => :pcxht, :PROXHT => :proxht, :TXHT => :txht, :VOLXHT => :volxht, :TRSH => :trsh)
const _RST_CVSHR = (:PGT0 => :pgt0, :CLOW => :clow, :CMED => :cmed, :CTALL => :ctall, :TOTLCV => :totlcv, :ASHT => :asht, :SBMASS => :sbmass, :TWIGS => :twigs, :ISTAGE => :istage)
const _RST_CVSHRV = (:ISSP => :issp, :SCV => :scv, :SHT => :sht, :SPB => :spb, :SCOV => :scov, :INDSP => :indsp, :CIND => :cind, :HIND => :hind, :PIND => :pind)

function _w_cover!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; q = s.cover; (q isa CoverState && q.active && haskey(c, :COVOPT)) || return
    if code == 6                                                                         # CVBROW of the end of the cycle comes before the stop point (gradd.f:200), in FVSjl after it
        d = deepcopy(s); q = d.cover::CoverState; (dbg_any(s) && get(dbg_saved(s), :dense6, false)) || cover_cvbrow!(q, d, stand_ba(d), stand_ccf(d))
        a = _opcom(d).iact; for i in axes(a, 1); a[i, 1] == 900 && i <= size(c[:IACT], 1) && c[:IACT][i, 1] == 900 && (c[:IACT][i, 4] = a[i, 4]); end
    end
    setval!(c, :LCVGO, true); setval!(c, :IP1, Int(val(c, :ICYC)) + 1); for (f, g) in _RST_CVS; setval!(c, f, getfield(q, g)); end
    k = q.calib; for (f, g) in _RST_CVCAL; setval!(c, f, getfield(k, g)); end
    for (f, g) in _RST_CVCALV; copyto!(c[f], getfield(k, g)); end
    q.sage == -1f0 && setval!(c, :SAGE, q.sage0); setval!(c, :NSHOW, length(q.show)); setval!(c, :LSHOW, !isempty(q.show)); copyto!(c[:ISHOW], q.show)
    if q.shrub_const !== nothing
        z = q.shrub_const::ShrubConst; copyto!(c[:PCON], z.pcon); copyto!(c[:HCON], z.hcon); copyto!(c[:CCON], z.ccon); copyto!(c[:TCON], collect(z.tcon))
        iov, iun, itun, _ = _cvb_habitat(q.ihtype)
        for (f, y) in (:IOV => iov, :IUN => iun, :ITUN => itun, :INF => _cvb_inf(variant_code(s.variant), Int(s.plot.forest_idx)), :IGFHAB => q.ihtype == 520, :ICEHAB => q.ihtype == 530); setval!(c, f, y); end
    end
    m = Int(val(c, :ICYC)) + 1                                                           # CVPUT writes cycles 1 to IP1, also those an earlier stand left (/CVCOM/ is not cleared)
    for r in Iterators.flatten((sort!(CoverRow[r for r in values(K.cover_mem) if r.slot <= m]; by = r -> r.slot), q.rows))
        (i, j) = (r.slot, r.ithn); j == 2 && (c[:LTHIND][i] = 1); c[:ICVAGE][i] = r.icvage
        for (f, g) in _RST_CVROW; c[f][i, j] = getfield(r, g); end
        for (f, g) in _RST_CVROWV; for (m, y) in enumerate(getfield(r, g)); c[f][i, j, m] = y; end; end
        h = r.shrub; h === nothing && continue
        for (f, g) in _RST_CVSHR; c[f][i, j] = getfield(h, g); end
        for (f, g) in _RST_CVSHRV; for (m, y) in enumerate(getfield(h, g)); c[f][i, j, m] = y; end; end
    end
    for (i, y) in enumerate(q.tsd); isnan(y) || (c[:TIMESD][i, 1] = y); end
    if q.shrubs !== nothing                                                              # CVBROW's, for the CVCNOP after stop point 6
        y, b, w = q.shrubs::Tuple{ShrubCycle,Float32,Float32}
        copyto!(c[:PB], y.pb); copyto!(c[:PBCV], y.pbcv); copyto!(c[:SH], y.sh); setval!(c, :TCOV, y.tcov)
        code == 6 && (i = Int(val(c, :ICYC)) + 1; (c[:PGT0][i, 1], c[:TOTLCV][i, 1], c[:SBMASS][i, 1], c[:TWIGS][i, 1]) = (y.pgt0, y.totlcv, b, w))
    end
    copyto!(c[:TRECW], 1, c[:CRWDTH], 1, Int(s.trees.n))
    for i in 1:m; K.cover_mem[i] = _cover_row(c, q, i, 1, true); end                         # what the next stand finds after this one has stopped
    return
end

"Cycle `i`, before (1) or after a cut (2), as CVSUM's arrays have it."
function _cover_row(c::FvsCommon, q::CoverState, i::Int, j::Int, shrub::Bool)::CoverRow
    w(f) = c[f][i, j, :]
    h = shrub ? ShrubRow((c[f][i, j] for (f, _) in _RST_CVSHR)..., (w(f) for f in (:ISSP, :SCV, :SHT, :SPB, :SCOV, :TRSH))...,
                         (w(f)[1:length(q.show)] for f in (:INDSP, :CIND, :HIND, :PIND))...) : nothing
    return CoverRow(i, j, c[:IY][i], c[:TIMESD][i, j], h, (w(f) for f in (:TXHT, :PCXHT, :PROXHT, :VOLXHT, :CFBXHT))...,
                    (c[f][i, j] for f in (:TRETOT, :TPCTCV, :TPROAR, :TCVOL, :TOTBMS, :STDHT, :SDIAM))..., c[:ICVAGE][i], w(:TRSH))
end

function _r_cover!(c::FvsCommon, K::KeyRun, code::Int)
    haskey(c, :LCVGO) && val(c, :LCVGO) != 0 || return
    s = K.s::StandState; q = s.cover; q isa CoverState || (q = s.cover = CoverState()); q.active = true
    for (f, g) in _RST_CVS; setfield!(q, g, _rst_from(fieldtype(CoverState, g), val(c, f))); end
    k = q.calib; for (f, g) in _RST_CVCAL; setfield!(k, g, _rst_from(fieldtype(ShrubCalib, g), val(c, f))); end
    for (f, g) in _RST_CVCALV; _rst_load!(k, g, c[f]); end
    k.computed = true; k.residc = 0f0; fill!(k.residh, 0f0); q.sage0 = q.sage; q.show = Int.(c[:ISHOW][1:Int(val(c, :NSHOW))])
    q.rep_path = q.joshrb == 16 ? "" : "fort.$(q.joshrb)"; q.lcvnoh && (q.nohead_path = "fort.$(q.jcvnoh)")
    ic = Int(val(c, :ICYC)); empty!(K.cover_mem); for i in 1:ic+1; K.cover_mem[i] = _cover_row(c, q, i, 1, true); end      # CVGET brings them back over what is there
    code == 7 && return
    any(!iszero, c[:PCON]) && (q.shrub_const = ShrubConst(c[:PCON][:], (c[:TCON][1], c[:TCON][2]), c[:HCON][:], c[:CCON][:]))
    empty!(q.rows)
    q.lcov && q.icvbgn > 0 && for i in q.icvbgn:ic, j in 1:2
        j == 2 && c[:LTHIND][i] == 0 && continue
        push!(q.rows, _cover_row(c, q, i, j, q.lbrow && c[:TIMESD][i, j] <= 40f0))
    end
    q.tsd = Float32[c[:TIMESD][i, 1] for i in 1:ic]; q.timesd = c[:LTHIND][ic] != 0 ? c[:TIMESD][ic, 2] : q.tsd[ic]; q.iage = val(c, :IAGE); q.shrubs = nothing; q.lfire = val(c, :LFIRE) != 0
    code == 6 && (q.sage -= c[:IY][ic+1] - c[:IY][ic])      # CVBROW, which FVS has called before this stop point, comes again with its CVCNOP. FVS leaves that out: LCVATV is lost (gradd.f:261)
    (q.oldtpa, q.ormsqd, q.ocvcur) = (val(c, :OLDTPA), val(c, :ORMSQD), c[:OCVCUR][7]); q.grincr_cyc = code >= 3 ? ic : 0
    return
end
