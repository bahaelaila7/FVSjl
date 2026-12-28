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
