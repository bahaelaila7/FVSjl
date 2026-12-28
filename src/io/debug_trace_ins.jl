# =============================================================================
# debug_trace_ins.jl — DEBUG trace of the insect models whose routines ask DBCHK for their names: the budworm (wsbwe/) and the blister
# rust (wpbr/). Stock FVS does not link them; the programs that do are described in test/fixtures/insects/build_reference.sh. The text of
# the models with a DEBUG keyword of their own is written where it arises (dfb.jl, lpmpb.jl, dftm.jl).
# =============================================================================

# --- wsbwe/ -------------------------------------------------------------------------------------------------------------------------------

# bwein.f:233-245, :281-283, for a record that BWEKRD read; `num`: NUMBR as the record before left it. Returns the new NUMBR.
function _tr_bwein(s, r, num::Int, n)::Int
    k = rpad(r.name, 8)[1:8]; tab = String[rpad(x, 8) for x in BWEIN_TABLE]; no = n === nothing ? 0 : n
    p(num, kode) = (rptl(s, "IN BWEIN: NUMBR =", num); rptl(s, "IN BWEIN: KEYWRD =", k); rptl(s, "IN BWEIN: TABLE  =", tab);
                    rptl(s, "IN BWEIN: TABSZ  =", length(tab)); rptl(s, "IN BWEIN: KODE   =", kode))
    rptl(s, "IN BWEIN: >>>BEFORE CALL BWEFDK"); p(num, 0)
    n === nothing && rpt(s, "(/,'''',A8,''' :KEYWORD SPECIFIED')", r.name)                       # bwefdk.f:85, echoed whether or not records are
    rptl(s, "IN BWEIN: >>>>AFTER CALL BWEFDK"); p(no, n === nothing ? 1 : 0)
    n === nothing && return no
    v = zeros(Float32, 12); b = fill(false, 12)
    for i in 1:min(12, length(r.values)); v[i] = r.values[i]; b[i] = r.present[i]; end
    rptl(s, "IN BWEIN: KEYWRD= ", k); rptl(s, "IN BWEIN: ARRAY = ", v); rptl(s, "IN BWEIN: LNOTBK= ", b)
    return no
end

# bwecup.f:75-90
function _tr_bwecup(s, ibwspm, icyc::Int, host::Bool)
    n = length(ibwspm); isct = s.control.sp_count_tab; l = false
    rptl(s, "ENTER BWECUP: ICYC = ", icyc, " IBWSPM=", ibwspm, " ISCT=", isct[1:n, 1:2])
    for i in 1:n
        k = Int(ibwspm[i]); k < 7 && isct[i, 1] > 0 && (l = true)
        rptl(s, "IN BWECUP: I=", i, ", K=", k, ", ISCT(I,1_2)=", isct[i, 1], isct[k, 2], " LBWHOST = ", l)
    end
    rptl(s, "IN BWECUP: LBWHOST = ", l)
    host || rptl(s, "EXIT BWECUP: ICYC= ", icyc)
    return
end

# The sums of BWESIT that only its dump shows (bwesit.f:352-436, :466-474): trees by height class, mean height and crown of each host, FOLNH.
function _tr_bwesit_trees!(s, c, prob, ibwspm, wk4)
    t = s.trees; x = c.dump::Dict{Symbol,Any}; wk6 = x[:wk6]; htt = x[:htt]; crt = x[:crt]; tph = zeros(Float32, 7, 3); nh = x[:folnh] = zeros(Float32, 9)
    for i in 1:t.n
        (k, c1, c2) = wsbwe_bwecrc(t.height[i]); p = prob[i] * 2.47103f0; h = ibwspm[t.species[i]]
        tph[h, k] += p; wk6[k] += p; htt[h, k] = htt[h, k] + t.height[i] * p; crt[h, k] = crt[h, k] + Int(t.crown_pct[i]) * p
        h < 7 || for ic in c1:c2; nh[ic] = nh[ic] + (WSBWE_PRCRN3[ic] * (wk4[i] * 453.6f0 * p)); end
    end
    for h in 1:7, k in 1:3
        c.ifhost[h] == 0 && continue
        d = tph[h, k]; d <= 0f0 && continue
        htt[h, k] = htt[h, k] * 0.3048f0 / d; crt[h, k] = crt[h, k] * 0.01f0 / d
        m = wsbwe_bweslp(htt[h, k], _BWE_HTSCL, _BWE_CRNMIN, 6); crt[h, k] < m && (crt[h, k] = m)
    end
    for ic in 1:9; d = tph[7, div(ic + 2, 3)]; nh[ic] = d <= 0f0 ? 0f0 : nh[ic] / d; end
    return
end
const _BWE_HTSCL = zeros(Float32, 6); const _BWE_CRNMIN = zeros(Float32, 6)                    # bwesit.f:100 clears the DATA of HTSCL and CRNMIN

# bwedef.f: the DEFOLs of the cycle one after the other, up to this year's; ITODO goes on from year to year (BWESIT sets it to 1).
function _tr_bwedef(s, w, yr::Int)
    c = w.com; e = _mrep(s).e; icyc = Int(s.control.cycle) + 1; ib = wsbwe_ibwspm_for(s.variant); n = op_find!(s, 2151)
    c.ibwyr1 == yr && (e[:bwe_todo] = (1, n)); (it, nt) = get(e, :bwe_todo, (1, n))::Tuple{Int,Int}
    rptl(s, "ENTER BWEDEF: ICYC=", icyc, " ITODO=", it, " NTODO=", nt, " IYRCUR=", yr)
    for i in 1:n
        it > nt && break
        (k, idt, prm) = op_get(s, i); q = zeros(Float32, 6); for j in 1:min(6, length(prm)); q[j] = prm[j]; end
        rptl(s, "IN BWEDEF: OPGET RETURN: ITODO, IDT, IACT, PARMS= ", it, idt, k, q)
        idt > yr && break
        it += 1; idt < yr && continue
        sp = trunc(Int, q[1]); a = sp <= 0 ? 1 : Int(ib[sp]); (c1, c2, c3) = wsbwe_crown_range(trunc(Int, q[2]))
        rptl(s, "IN BWEDEF: IBWSPM, IS1, IS2, ICRC1, ICRC2, ICRC3", ib, a, sp <= 0 ? 5 : a, c1, c2, c3)
    end
    e[:bwe_todo] = (it, nt); rptl(s, "EXIT BWEDEF: ICYC=", icyc)
    return
end

# --- wpbr/ --------------------------------------------------------------------------------------------------------------------------------
# BRIN's own text (brin.f:104, :500-505, :1354) is not written: FORMAT 10 has 7 numbers for the 12 of ARRAY, so FVS stops at that WRITE.

_tr_br_in(s, r::String) = rpt(s, "('Entering subroutine $r: cycle = ',I2)", dbg_icyc(s))
_tr_br_out(s, r::String) = rpt(s, "('Leaving subroutine $r: cycle = ',I2)", dbg_icyc(s))

# SVSTART, RDPR, BRSETP and BRPR run after DISPLY and MISPRT (fvs.f:343, :357-362, :414-418): their text waits for `tr_late_release!`.
function _tr_late(f, s, k::Symbol, x...)
    dbg_any(s) || return f(x...)
    m = _mrep(s); out = m.out; m.out = IOBuffer()
    try
        return f(x...)
    finally
        t = String(take!(m.out)); m.out = out; isempty(t) || (m.e[k] = get(m.e, k, "")::String * t)
    end
end
tr_late_release!(s) = (m = _mrep(s); for k in (:tr_svstart, :tr_rdpr, :tr_br); haskey(m.e, k) && print(m.out, pop!(m.e, k)::String); end; nothing)

# IBRTID of record `i`: BRCANK's id where the canker data went, 0 for the trees without (BRINIT), the tree's own for the planted (BRESTB).
function _tr_ibrtid(s, i::Int)::Int
    w = s.wpbr; r = i <= length(w.slots) ? w.slots[i] : nothing
    return r === nothing || (w.incan == 0 && s.trees.birth_age[i] == 0f0) ? 0 : i <= w.incan ? Int(w.cankid[i]) : 0
end

# brcsta.f:105-117, :297: the cankers as BRCSTA leaves them; the trees are those of species 1, once for each host species (sic).
function _tr_brcsta(s, w, prht::Float32, exht::Float32)
    t = s.trees; a = [i for i in 1:t.n if t.species[i] == 1]; sort!(a; by = i -> t.sort_key[i])
    for sp in eachindex(w.brspm)
        w.brspm[sp] == 0 && continue
        rptl(s, " IN BRCSTA: PROCESSING SPECIES: ", sp)
        for i in a
            r = i <= length(w.slots) ? w.slots[i] : nothing; r === nothing && continue
            ph = min(_wf(_wf(w.htprpr * t.height[i]) * 30.48f0), prht)
            for l in 1:Int(r.ilcan)
                st = wpbr_canker_status(r.dout[l], r.dup[l], r.girdl[l], _wf(t.dbh[i] * 2.54f0); exht = exht, htmin = w.htmin, exdmin = w.exdmin,
                                        girmax = w.girmax, girmrt = w.girmrt, htbcr = r.brhtbc, phtst = ph, outnld = w.outnld, outdst = w.outdst)
                rptl(s, " IN BRCSTA: TREE:", i, " CANKER:", l, "UP,OUT,GIRD,STAT:", r.dup[l], r.dout[l], r.girdl[l], st)
            end
        end
    end
    return
end

# brstat.f:239-267, for host species `b`; the table is written for every host species of the variant, with trees or not.
function _tr_brstat(s, w, b::Int, th, tr, ln, nt, nl, ec)
    h = w.tbrhmr[b]; x = (0f0, 0f0, 0f0, 0f0, 0f0)
    th[b] > 0f0 && (x = (min((tr[b] + h) / (th[b] + h), 0.999f0), (ln[b] + h) / (th[b] + h), nt[b] / th[b], nl[b] / th[b], ec[b] / th[b]))
    rpt(s, "('IN BRSTAT: BRSPC=',A4,' THPROB=',F7.2,' TBRHMR=',F7.2,' PITCA=',F5.3,' PILCA=',F5.3,' AVTCPT=',F7.3,' AVLCPT=',F5.3,' AVECPT=',F5.3)",
        rpad(w.brspc[b], 4), th[b], h, x...)
    return
end
function _tr_brstat_end(s, w, th, tr, ln, nt, nl, ec)
    two = any(==(2), w.brspm)
    s.trees.n > 0 && (two && !any(i -> w.brspm[s.trees.species[i]] == 2, 1:s.trees.n) && _tr_brstat(s, w, 1, th, tr, ln, nt, nl, ec);
                      _tr_brstat(s, w, two ? 2 : 1, th, tr, ln, nt, nl, ec))
    _tr_br_out(s, "BRSTAT")
    return
end

# brecan.f:67-80
function _tr_brecan(s, w, r, i::Int, b::Int, hite::Float32, sstar::Float32, sstht::Float32, prop::Float32, pimx::Float32, prob::Float32)
    rpt(s, "('Entering subroutine BRECAN: cycle = ',I2,/,'IBRN=',I4,' ISP=',I2,' HITE=',F10.7,' RI=',F10.7,' SSTAR=',F10.4,' SSTHT=',F10.7,' PROP=',F10.7," *
        "' PIMX=',F10.7,' IBRSTAT=',I2,' ILCAN=',I2,' ITCAN=',I3)", dbg_icyc(s), i, s.trees.species[i], hite, r.ri, sstar, sstht, prop, pimx, r.ibrstat,
        r.ilcan, r.itcan)
    rptl(s, "I3=", b, " PROB=", prob, " PITCA=", w.pitca[b], " TRETN=", w.tretn[b], " THPROB=", w.thprob[b])
    return
end

# i4psrt.f:52-57, :149-155 on unit 16; before the sort INDXBR is IND1, which is 0 in the first stand of a run.
function _tr_i4psrt(s, a::Vector{Int32})
    n = length(a); ix = _i4psrt(a)
    rptl(s, " ENTER I4PSRT:  N=", n, " LSEQ=", true); rptl(s, "    BEFORE SORTING")
    for i in 1:n; rptl(s, "           INDXBR=", 0, "    A=", a[i]); end
    rptl(s, "    AFTER  SORTING")
    for i in 1:n; rptl(s, "           INDXBR=", ix[i], "    A=", a[i]); end
    rptl(s, " EXIT I4PSRT")
    return
end
