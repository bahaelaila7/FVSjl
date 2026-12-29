# =============================================================================
# restart_keys.jl — what an activity leaves in a COMMON block when it is carried out, for the rest of the run: the multipliers of BAIMULT, HTGMULT, REGHMULT,
# REGDMULT and MORTMULT (base/mults.f, <variant>/morts.f), SPECMULT and HTADJ (estb/esnutr.f), the MIST… keywords (mistoe/*.f), the state of the tallies.
# FVSjl looks the multipliers up in the activities; the record gets them from the activities that are done.
# =============================================================================

"The activities `ks` that are done, in the order they were: (code, parameters)."
function _acts_done(c::FvsCommon, ks::Int...)
    a = c[:IACT]; o = [i for i in 1:size(a, 1) if a[i, 1] in ks && a[i, 4] > 0 && a[i, 2] > 0 && (i < val(c, :IMGL) || i > val(c, :IEPT))]
    sort!(o; by = i -> (a[i, 4], c[:IDATE][i], i)); return [(Int(a[i, 1]), c[:PARMS][Int(a[i, 2]):Int(a[i, 3])]) for i in o]
end
"`q` into `x` for the species `sp`: one, all (0) or a group (< 0)."
function _spread!(c::FvsCommon, x, sp::Float32, q::Float32)
    j = trunc(Int, sp); g = c[:ISPGRP]
    if j < 0; for k in 2:Int(g[-j, 1])+1; x[Int(g[-j, k])] = q; end
    elseif j == 0; fill!(x, q)
    else; x[j] = q; end
    return
end
const _RST_LABEL = (:LCVOLS => :do_cuft_vol, :LBVOLS => :do_bdft_vol, :LMORT => :mort_on)

function _w_keys!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; x = s.control; a = c[:IACT]; ic = Int(val(c, :ICYC)); y0 = c[:IY][ic]; y1 = c[:IY][ic+1]
    for k in (120, 445), i in Int.(c[:IOPSRT][1:Int(val(c, :IMGL))-1])                    # SETSITE, PRMFROST: at the top of GRINCR, done before the first stop point
        a[i, 1] == k && a[i, 4] == 0 && (ic == 1 || y0 <= c[:IDATE][i]) && c[:IDATE][i] < y1 || continue            # an earlier date falls in the first cycle (opcycl.f)
        a[i, 4] = y0; setval!(c, :ISEQDN, val(c, :ISEQDN) + 1); c[:ISEQ][i] = val(c, :ISEQDN)            # OPDONE
    end
    for (f, g) in _RST_LABEL; setval!(c, f, getfield(x, g)); end
    b = x.lbamax ? x.ba_max : x.sdical_bamax; b > 0f0 && setval!(c, :BAMAX, b)                      # sdical.f:203
    for (k, f) in (91 => :XDMULT, 92 => :XHMULT, 93 => :XRHMLT, 96 => :XRDMLT), (_, q) in _acts_done(c, k); _spread!(c, c[f], q[1], q[2]); end
    m = [:XDMULT, :XHMULT, :XMDIA1, :XMDIA2, :XMMULT]; ns = length(c[:XMMULT])             # /MULTCM/: morts.f has no loop over a group, whose number (< 0) is the index
    for (_, q) in _acts_done(c, 94), (f, j) in ((5, 2), (3, 3), (4, 4))
        q[1] < 0 ? (c[m[f-1]][ns+trunc(Int, q[1])] = q[j]) : _spread!(c, c[m[f]], q[1], q[j])
    end
    haskey(c, :XESMLT) && for (sp, q) in s.estab.spec_mult; c[:XESMLT][sp] = q; end; haskey(c, :HTADJ) && for (sp, q) in s.estab.ht_adj; c[:HTADJ][sp] = q; end
    if code == 5                                                                          # VOLKEY (update.f) comes after this stop point; FVSjl has been there
        a = c[:IACT]; y = c[:IY][Int(val(c, :ICYC))]; now = false
        for i in 1:size(a, 1); a[i, 1] in (215, 216) && a[i, 4] == y && (a[i, 4] = 0; now = true); end
        if now
            for (k, f) in (215 => :CFDEFT, 216 => :BFDEFT); m = fill!(c[f], 0f0); for (_, q) in _acts_done(c, k), j in 2:9; _spread!(c, view(m, j, :), q[1], q[min(j, 6)]); end; end
        end
    end
    if !_own_esnutr(s.variant)
        e = s.estab; e.prep_idsdat != Int32(-99999) && (setval!(c, :IDSDAT, e.prep_idsdat); setval!(c, :NTALLY, e.prep_ntally))
    end
    if haskey(c, :PRFMST)
        a = x.acts; ns = size(c[:PRFMST], 1); copyto!(c[:PRFMST], view(x.prfmst, 1:ns, :)); setval!(c, :DMFLAG, x.dm_flag); setval!(c, :MISFLG, x.misflg); setval!(c, :PRTMIS, x.mistprt_on)
        m = c[:MISFIT]; for (_, q) in _acts_done(c, 2001), (f, j) in ((:YPLMLT, 2), (:YNGMLT, 3)); _spread!(c, c[f], q[1], q[j]); q[j] == 0f0 || (c[f] .*= m); end
        for (_, q) in _acts_done(c, 2002), j in 1:6; w = view(c[:PRFMST], :, j); _spread!(c, w, q[1], q[j+1]); q[1] > 0f0 ? (w[trunc(Int, q[1])] *= m[trunc(Int, q[1])]) : (w .*= m); end      # miscpf.f: every CUTS; `_miscpf!` only when something is cut
        a.mis_dmmmlt === nothing || copyto!(c[:DMMMLT], view(a.mis_dmmmlt, 1:ns)); a.mis_dgp === nothing || copyto!(c[:DGPDMR], permutedims(view(a.mis_dgp, :, 1:ns))); a.mis_hgp === nothing || copyto!(c[:HGPDMR], permutedims(view(a.mis_hgp, :, 1:ns)))
        ic = Int(val(c, :ICYC)); for i in 1:(code >= 5 ? ic : ic - 1), j in 1:2; c[:MISCYC][j, i] = 1; end
    end
    return
end

"The next stand of the run finds CRNMLT and the like of crown.f as they are now, at stop point `code`, not as the end of the projection leaves them (`crn_left`)."
function crn_at_stop!(s::StandState, code::Int)
    c = s.control; (code == 7 || !any(m -> m.kind === :crn, c.multipliers)) && return
    q = Int(c.cycle) - 1; hi = s.variant isa SoutheastAlaska ? 999f0 : 99f0                    # CROWN comes after stop point 6 (gradd.f:210, 250)
    if q >= 0; c.crn_left = [crn_state(c, sp, cycle_year_at(c, q), false, hi) for sp in 1:MAXSP]
    elseif c.crn_lstart_pass; c.crn_left = [(x = crn_state(c, sp, cycle_year_at(c, 0), true, hi); x[4] ? (1f0, x[2], x[3], false) : x) for sp in 1:MAXSP]; end
    filter!(m -> m.kind !== :crn, c.multipliers)
    return
end

function _r_keys!(c::FvsCommon, s::StandState, code::Int)
    x = s.control; e = s.estab; ic = Int(val(c, :ICYC))
    for (f, g) in _RST_LABEL; setfield!(x, g, val(c, f) != 0); end
    x.lbamax && (x.ba_max = val(c, :BAMAX)); x.sdical_bamax = val(c, :BAMAX)
    # CRNMULT: CRNMLT and the like are DATA of crown.f and not in the file, so what was carried out before the stop is without effect after it.
    i = [i for i in _act_order(c) if c[:IACT][i, 1] == 81]; j = [j for (j, m) in enumerate(x.multipliers) if m.kind in (:crn, :crn_done)]
    for (p, q) in zip(i, j); m = x.multipliers[q]; c[:IACT][p, 4] > 0 && (x.multipliers[q] = GrowthMultiplier(:crn_done, m.year, m.species, m.value, m.d1, m.d2, m.oneshot)); end
    # SPECMULT, HTADJ: only what differs from the start values
    haskey(c, :XESMLT) && (empty!(e.spec_mult); for (i, q) in enumerate(c[:XESMLT]); q == 1f0 || (e.spec_mult[i] = q); end)
    haskey(c, :HTADJ) && (empty!(e.ht_adj); for (i, q) in enumerate(c[:HTADJ]); q == 0f0 || (e.ht_adj[i] = q); end)
    _mrep(s).e[:esn] = EsnTrace(val(c, :IDSDAT), val(c, :NTALLY), val(c, :IYRLRM), 0, 0, false, false, 0)               # ESNUTR's trace goes on
    if !_own_esnutr(s.variant) && (ic > 1 || code == 6); e.prep_idsdat = val(c, :IDSDAT); e.prep_ntally = val(c, :NTALLY); end
    # What became of the tallies and site preparations: the cards made one entry of the schedule of every activity, in their order.
    for ks in ((427, 428, 429), (430, 431), (491, 493))
        st = ks[1] == 427 ? e.tally_status : e.prep_status
        i = [i for i in _act_order(c) if c[:IACT][i, 1] in ks]; j = [j for (j, a) in enumerate(x.schedule) if a.icflag in ks]
        for (p, q) in zip(i, j); v = c[:IACT][p, 4]; v == 0 ? delete!(st, q) : (st[q] = v); end
    end
    if haskey(c, :PRFMST)
        a = x.acts; copyto!(view(x.prfmst, axes(c[:PRFMST])...), c[:PRFMST]); x.dm_flag = val(c, :DMFLAG) != 0; x.misflg = val(c, :MISFLG) != 0; x.mistprt_on = val(c, :PRTMIS) != 0
        s.mistletoe isa MistletoeState && (s.mistletoe.prtmis = x.mistprt_on)
        m = _mrep(s); m === nothing || val(c, :PRTTBL) == 0 || (m.e[:prttbl] = true; m.e[:mistbl] = BitVector(c[:MISTBL][1:Int(nspecies(s.variant))] .!= 0))      # MISTABLE
        if !isempty(a.mismod)
            a.mis_dmmmlt = c[:DMMMLT][:]; a.mis_dgp = permutedims(c[:DGPDMR]); a.mis_hgp = permutedims(c[:HGPDMR]); a.mis_cyc .= code >= 5 ? ic : ic - 1
        end
    end
    return
end
