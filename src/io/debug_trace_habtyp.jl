# The DEBUG lines of the <variant>/habtyp.f that have some (sn bm ec pn wc ls ut ws cr so ca nc). HABTYP itself is `_ev_habtyp`
# (engine/ev_habtype.jl); here its lines are put around what that call, and `habtyp_errors!` before it, wrote on the report.

"Before the error messages of a HABTYP call: they belong behind its first DEBUG line."
function dbg_hab_mark!(s)
    dbg(s, "HABTYP") || return
    dbg_saved(s)[:hab_mark] = position(_mrep(s).out)
    return
end

_dbg_habtyp_has(::AbstractVariant) = false
_dbg_habtyp_has(::Union{Southern,BlueMountains,EastCascades,PacificNorthwest,Olympic,WestCascades,LakeStates,Teton,Utah,WestSierra,
                        CentralRockies,SouthCentralOregon,CentralCalifornia,OregonCoast,Klamath}) = true

"base/hbdecd.f: IHB as it returns it (-1: not found or out of range, 0: 'DEFAULT'), KARD2 and ARRAY2."
function _dbg_hbdecd(k::AbstractString, a2::Float32, tab)
    ihb = _ev_ifix(a2); 0 <= ihb <= length(tab) || return (-1, k, a2)
    ihb > 0 && return (ihb, String(tab[ihb]), a2)
    x = uppercase(first(strip(k), 8)); (isempty(x) || x[1] == '0') && return (0, "DEFAULT", 0f0)
    x == "UNKNOWN" && return (0, x, 0f0)
    i = findfirst(==(rpad(x, 8)), (rpad(y, 8) for y in tab) |> collect)
    return i === nothing ? (-1, x, a2) : (Int(i), x, Float32(i))
end

"HABTYP(KARD2,ARRAY2) with its DEBUG lines; `f()` does the work and gives (ICL5, KODTYP)."
function dbg_habtyp!(f, s, kard2::String, cpvref::String, array2::Float32, kod::Int)
    v = s.variant
    early = v isa Union{BlueMountains,EastCascades}                                      # PVREF6 stands before DBCHK there: after its errors
    if !(dbg(s, "HABTYP") && _dbg_habtyp_has(v))                                         # DEBUG still has the value of the last call
        early && dbg_any(s) || return f()
        x = take!(_mrep(s).out); write(_mrep(s).out, x); n0 = something(pop!(dbg_saved(s), :hab_mark, nothing), length(x))
        occursin(r"FVS3[234]", String(x[min(n0, length(x))+1:end])) || (dbg_statics(s)[:hab_debug] = 0f0)
        return f()
    end
    m = _mrep(s); e = m.e; sv = dbg_saved(s); all = take!(m.out); n0 = min(something(pop!(sv, :hab_mark, nothing), length(all)), length(all))
    errs = all[n0+1:end]; write(m.out, view(all, 1:n0))                                  # ERRGRO's text of this call
    pv = occursin(r"FVS3[234]", String(copy(errs)))                                      # LPVXXX: no match in PVREF
    say(x) = isempty(x) || write(m.out, x)
    r = nothing; msg = UInt8[]
    work() = (h = take!(m.out); r = f(); msg = take!(m.out); write(m.out, h))            # the report lines of HABTYP itself
    a10(x) = first(rpad(x, 10), 10); a8(x) = first(rpad(x, 8), 8)
    kf = v isa Southern ? Int(s.plot.user_forest_code) : Int(get(e, :kodfor, 0)); ic = dbg_icyc(s); cpr = cpvref == "" && ic == 0 && !haskey(e, :hab_setsite) ? String(strip(s.plot.pv_ref)) : cpvref
    cp = a10(cpr == "" ? "" : lpad(cpr, 10))                             # CPVREF is still set at the call of PROCESS (initre.f:384)
    pc0 = a8(String(get(e, :hab_pcom, "\0"^8)))                         # nothing sets PCOM ahead of the first HABTYP
    k10 = a10(kard2); ref = !isempty(cpvref); a2 = array2; k2 = k10; k = strip(kard2)
    first_line() = v isa Union{SouthCentralOregon,Klamath} ? rptl(s, "ENTERING HABTYP CYCLE,KODTYP,KODFOR,ARRAY2,CPVREF= ", ic, kod, kf, array2, cp) :
        v isa Union{CentralCalifornia,OregonCoast} ? rptl(s, "ENTERING HABTYP CYCLE,KODTYP,KODFOR,ARRAY2,CPVREF,PCOM= ", ic, kod, kf, array2, cp, pc0) :
        v isa Union{CentralRockies,Teton,Utah,WestSierra} ? rptl(s, "ENTERING HABTYP CYCLE,KODTYP,KODFOR,KARD2,ARRAY2,CPVREF= ", ic, kod, kf, k10, array2, cp) :
        rptl(s, "ENTERING HABTYP CYCLE,KODTYP,KODFOR,KARD2,ARRAY2= ", ic, kod, kf, k10, array2)
    if v isa Union{Southern,BlueMountains,EastCascades,PacificNorthwest,Olympic,WestCascades,LakeStates}
        tab, _ = v isa Southern ? (SNECU, 122) : _ev_r6_table(v)
        ref = ref && !(v isa Southern)
        early || first_line()
        if ref
            k2 = a10(_ev_r6_pvref(v, String(k), cpvref)); (isempty(strip(k2)) && !(v isa LakeStates)) || (a2 = 0f0)
            for _ in 1:(v isa WestCascades ? 2 : v isa Union{LakeStates,PacificNorthwest,Olympic} ? 1 : 0)      # wc/habtyp.f:89, :92; in front of the errors
                rptl(s, "AFTER PVREF KARD2,ARRAY2= ", k2, a2)
            end
        end
        pv && say(errs)
        if !pv
            ref && early && (kod = 0; k10 = k2; array2 = a2)
            early && first_line()
            i, k2, a2 = _dbg_hbdecd(k2, a2, tab)
            rptl(s, "AFTER HAB DECODE,KODTYP= ", i)
            i <= 0 && rptl(s, "EXAMINING FOR INDEX, ARRAY2= ", a2)
            say(errs)
        end
        work(); say(msg); t = tab[r[2]]
        if early                                                                         # DEBUG is a saved local: after an error it is that of the last call
            pv || (dbg_statics(s)[:hab_debug] = 1f0)
            get(dbg_statics(s), :hab_debug, 0f0) == 0f0 && return r
        end
        rptl(s, "LEAVING HABTYP KODTYP,ITYPE,ICL5,KARD2 PCOM =", r[2], r[2], r[1], a10(t), a8(t))
        return r
    end
    first_line()
    crd(x, i) = i > 0 ? i : strip(x) in ("", "UNKNOWN") ? 0 : -1                         # CRDECD's own result
    if v isa Union{Teton,Utah,WestSierra}
        k0 = 0; r4 = !(v isa WestSierra)
        if length(first(split(String(k) * " ", ' '))) > 1
            if ref
                h = r4 ? get(R4_PVREF4_MAP, (String(k), cpvref), nothing) : get(_pvall(joinpath(WS_DATADIR, "pvref5_all.csv"))[1], (String(k), cpvref), nothing)
                k2 = h === nothing ? "" : String(strip(h)); a2 = h !== nothing && r4 ? Float32(_f40(h)) : 0f0; kod = 0
                pv && say(errs)
            end
            rptl(s, "DIGESTING HABITAT CODE: KODFOR,KODTYP= ", kf, kod)
            tab = r4 ? R4_HABT_TEXT : _r5habt(WS_DATADIR)
            k0 = crd(k2, something(findfirst(==(uppercase(first(strip(k2), 8))), tab), 0))
            rptl(s, r4 ? "AFTER R4 DECODE,KODTYP= " : "AFTER R5 DECODE,KODTYP= ", k0)
        end
        k0 <= 0 && rptl(s, "EXAMINING FOR INDEX, ARRAY2= ", a2)
        pv || say(errs)
        work(); say(msg)
        rptl(s, "LEAVING HABTYP KODTYP,ITYPE,ICL5,KARD2=", r[2], r[2], r[1], a10(String(get(e, :hab_kard2, ""))))
        return r
    end
    # cr, and so/ca/nc with their Region 5 and Region 6 halves
    cr = v isa CentralRockies
    dir = cr ? CR_DATADIR : v isa SouthCentralOregon ? SO_DATADIR : v isa Klamath ? NC_DATADIR : CA_DATADIR
    a = cr ? kf < 300 : v isa SouthCentralOregon ? kf in (505, 506, 509, 511, 701, 514) : v isa Klamath ? kf > 0 && (kf < 600 || kf == 705 || kf == 800) : 0 < kf < 600
    b = cr ? !a : v isa SouthCentralOregon ? kf in (601, 602, 620, 799) : v isa Klamath ? kf == 611 || kf == 712 : kf >= 600
    t1 = cr ? _cr_habt("r2habt.csv") : _r5habt(dir)
    t2 = cr ? _cr_habt("r3habt.csv") : v isa SouthCentralOregon ? SO_PCOML : v isa Klamath ? NC_PCOML : CA_PCOML
    if cr
        k2 = String(k)                                                                   # KARD2=ADJUSTL(KARD2), then the leading digit
        if a && startswith(k2, "2") && !(k2 in _CR_R2_KEEP1) && !(k2 in _CR_R2_KEEP2); k2 = k2[2:end]
        elseif b && startswith(k2, "3") && k2 != "335"; k2 = k2[2:end]
        end
    end
    if ref && (a || b)
        h = get(_pvall(joinpath(dir, cr ? (a ? "pvref2_all.csv" : "pvref3_all.csv") : a ? "pvref5_all.csv" : "pvref6_all.csv"))[1], (String(strip(k2)), cpvref), nothing)
        k2 = h === nothing ? "" : String(strip(h)); (cr || a || h !== nothing) && (a2 = 0f0); kod = 0
    end
    pv && say(errs)
    if !pv || cr                                                                         # cr/habtyp.f goes on after a PVREF error
        rptl(s, "DIGESTING HABITAT CODE: KODFOR,KODTYP= ", kf, kod)
        k0 = kod
        if a || cr
            tab = a ? t1 : t2
            k0 = crd(k2, something(findfirst(==(uppercase(first(strip(k2), 8))), tab), 0))
            rptl(s, cr ? (a ? "AFTER R2 DECODE,KODTYP= " : "AFTER R3 DECODE,KODTYP= ") : "AFTER R5 DECODE,KODTYP= ", k0)
            k0 = max(k0, 0); (cr && b && k0 > 0) && (k0 += length(t1))
        elseif b
            k0, k2, a2 = _dbg_hbdecd(k2, a2, t2); rptl(s, "AFTER R6 DECODE,KODTYP= ", k0); k0 = max(k0, 0); k0 > 0 && (k0 += length(t1))
        end
        if kf == 0 || k0 == 0
            rptl(s, "DIGESTING WITH NO FOREST CODE OR  KODTYP OF ZERO, KODFOR,KODTYP,KARD2= ", kf, k0, a10(k2))
            kk = rstrip(first(k2, 8))
            ((kf == 0 || a) && kk in t1) || kk in t2 || rptl(s, "EXAMINING FOR INDEX, ARRAY2= ", a2)
        end
        pv || say(errs)
    end
    work(); say(msg)
    kd = String(get(e, :hab_kard2, "")); pc = cr ? (r[2] == 0 ? "UNKNOWN" : pc0) : r[2] == 0 ? "UNKNOWN" : a || b ? String(get(e, :hab_pcom, kd)) : pc0
    it = r[2] == 0 ? 0 : r[2] <= length(t1) ? r[2] : r[2] - length(t1)
    r[2] == 0 && (e[:hab_pcom] = "UNKNOWN")
    (!cr && (a || b) && r[2] > 0) && (h = (a ? t1 : t2)[it]; pc = h; (pv || !isempty(errs)) ? (kd = k2) : (kd = h))
    v isa SouthCentralOregon ? rptl(s, " LEAVING HABTYP KODTYP,ITYPE,ICL5,KARD2=", r[2], it, r[1], a10(kd)) :
        rptl(s, "LEAVING HABTYP KODTYP,ITYPE,ICL5,KARD2,PCOM= ", r[2], it, r[1], a10(kd), a8(pc))
    return r
end

# ── SITSET ──────────────────────────────────────────────────────────────────────────────────────────────────────────
_dbg_pcom(x) = first(rpad(x, 8), 8)
"{bm ec so ca nc oc op pn wc}/sitset.f: the number of site indices and SDI maximums that are set on entry."
function dbg_sitset_in!(s)
    dbg(s, "SITSET") || return
    p = s.plot; n = nspecies(s.variant)
    rptl(s, "ENTERING SITSET, SITE VALUES SET = ", count(>(0f0), view(p.sp_site_index, 1:n)), "  SDI VALUES SET = ", count(>(0f0), view(p.sp_sdi_def, 1:n)))
    s.variant isa Union{CentralCalifornia,OregonCoast} &&
        rptl(s, "IFOR,ICL5,PCOM = ", Int(p.forest_idx), Int(_ev_cur_icl5(s)), _dbg_pcom(String(get(_mrep(s).e, :hab_pcom, "UNKNOWN"))))
    return
end
"The calls of ECOCLS: one line for each row of the plant association, or one line of zeros."
function dbg_ecocls!(s, pcom, rows, tab)
    dbg(s, "SITSET") || return
    h = "AFTER ECOCLS,PCOM,ASPEC,RSDI,RSI,ISFLAG,NUM,INDEX,ISEQ = "
    isempty(rows) && return rptl(s, h, _dbg_pcom(pcom), "    ", 0f0, 0f0, 0, 0, 0, 0)
    k = findfirst(r -> r.pa == rows[1].pa, tab)::Int
    for (j, r) in enumerate(rows)
        rptl(s, h, _dbg_pcom(rows[1].pa), first(rpad(r.spc, 4), 4), Float32(r.sdimx), Float32(r.site), Int(r.iflag), Int(rows[1].numbr), k + j - 1, Int(r.fvsseq))
    end
    return
end
# HTCALC writes with SITSET's DEBUG. Its trace (`dbg_htcalc`, io/debug_findag.jl) belongs to the growth routines.
_dbg_sit_htcalc(s, isisp::Int, sindx::Float32, ag::Float32) = (dbg_htcalc(s, s.variant, isisp, sindx, ag); nothing)
"bm so nc: statement 9003, the HTCALC calls for every species, and 9025 (`si`)."
function dbg_sitset_ref!(s, isisp::Int, sindx::Float32, siage, si)
    dbg(s, "SITSET") || return
    v = s.variant; h = "'MAIN REF SPECIES ',I5,' SITE INDEX ',F10.1/"; a = Float32.(siage)
    rpt(s, v isa BlueMountains ? "($(h)5X,11F6.1/5X,7F6.1)" : v isa Klamath ? "($(h)5X,12F6.1)" : "($(h)((4X,11F6.1)/))", isisp, sindx, a...)
    v isa SouthCentralOregon && rptl(s, "IN SITSET STARTING DO 30 LOOP")
    for x in a; _dbg_sit_htcalc(s, isisp, sindx, x); end
    v isa Klamath && return
    rpt(s, v isa BlueMountains ? "('SINDX ',F10.2,'SITE SP ',I5/' TRANSLATED SITES ',11F6.1/18X,7F6.1)" :
           "('IN SIADJ  SINDX ', F10.2,' SPECIES ',I5,' TRANSLATED SITES'/,((11F6.1)/))", sindx, isisp, si...)
    return
end
"ws/sitset.f:122-137"
function dbg_sitset_ws!(s, isisp::Int, sindx::Float32, siage, si)
    dbg(s, "SITSET") || return
    a = Float32.(siage)
    rpt(s, "('SITE SPECIES ',I5,' SITE INDEX ',F10.1,(/,4X,10F6.1))", isisp, sindx, a...)
    for x in a; _dbg_sit_htcalc(s, isisp, sindx, x); end
    rpt(s, "('SINDX ',F10.2,'SITE SP ',I5/' TRANSLATED SITES ',(/,10F6.1))", sindx, isisp, si...)
    return
end
"ec pn wc op: the DO 30 loop; `h` = SI as HTCALC returns it, `x` = after the reductions; nothing for a species with a site index."
function dbg_sitset_sp!(s, isisp::Int, isp::Int, ag::Float32, h::Union{Nothing,Float32}, x::Float32)
    s.variant isa Olympic && h !== nothing && rpt_on(s) && (last = get(_mrep(s).e, :sitset_si, 0f0)::Float32; _mrep(s).e[:sitset_si] = x)      # SI, a static: also of a stand without DEBUG
    dbg(s, "SITSET") || return
    v = s.variant; sit = s.plot.sp_site_index[isisp]
    rptl(s, "IN SITSET ISISP,ISPC,SITEAR =", isisp, isp, sit)
    h === nothing && return
    v isa EastCascades && isp in EC_NATIVE_SP && return _dbg_sit_htcalc(s, isisp, sit, ag)
    rptl(s, "CALLING HTCALC SINDX,ISISP,AG,SI=", sit, isisp, ag, v isa Olympic ? last : 0f0)              # op/sitset.f prints SI before it is set to 0
    _dbg_sit_htcalc(s, isisp, sit, ag)
    rptl(s, "RETURN FROM HTCALC,SINDX,ISISP,AG,SI=", sit, isisp, ag, h)
    v isa Union{PacificNorthwest,WestCascades} && rptl(s, "AFTER SITE ADJUSTMENT FACTORS,ISPC,SI=", isp, x)
    return
end
"oc, op: the ORGANON site indices (Douglas-fir and its partner) before and after the conversion."
dbg_sitset_org!(s, when::String, a::Int, b::Int) = dbg(s, "SITSET") &&
    rptl(s, " IN SITSET $when ORG SITE EQNS SP $a & $b SITE INDEX = ", s.plot.sp_site_index[a], s.plot.sp_site_index[b])
"sn/sitset.f:319-331"
function dbg_sitset_sn!(s, i::Int, x::Float32, lo::Float32, hi::Float32)
    (i <= nspecies(s.variant) && dbg(s, "SITSET")) || return
    rptl(s, "I, SITEAR= ", i, "  ", x)
    f = "('*** WARNING - THE SITE SPECIES (',A4,F5.1,')SITE INDEX WAS OUTSIDE OF THE ALLOWABLE RANGE, THE VALUE USED WAS ',F5.1)"
    a = rpad(strip(s.species.alpha[i]), 4)
    x <= lo && (rpt(s, f, a, x, lo); x = lo)
    x >= hi && rpt(s, f, a, x, hi)
    return
end
"sn/sitset.f:640-647: the volume equation of each species whose number no card gave (`q` holds them)."
function dbg_sitset_voleq!(s, q)
    kf = Int(s.plot.user_forest_code); d2(x) = lpad(x, 2, '0'); c = s.control
    reg, fo, di = kf ÷ 10000 == 8 ? (kf ÷ 10000, d2(kf ÷ 100 - (kf ÷ 10000) * 100), d2(kf - (kf ÷ 100) * 100)) :
                  (9, d2(kf > 1000 ? kf ÷ 100 - 900 : kf - 900), "  ")
    card = Set{Int}()
    for (sps, cf, _, known) in c.voleqnum_cards; isempty(cf) || union!(card, sps); end
    for i in 1:nspecies(s.variant)
        m = Int(q.control.sp_methc[i]); (m == 10 || (m in (0, 6, 9) && !(i in card))) || continue
        rptl(s, "VAR,IREGN,FORST,DIST,IFIASP,PROD,VOLEQ,ERRFLAG= ", "SN", reg, fo, di, something(tryparse(Int, strip(String(q.coef.code_fia[i]))), 0),
             m == 10 && i == 1 ? "  " : m == 10 ? "01" : "02", rpad(_veqnn(q, i, false), 11), 0)
    end
    return
end

"MAICAL (ie em bm so tt ut cr; the others link kt/maical.f or ak/maical.f, which write nothing)."
# ADJMAI's search ends at entry 32 of its 36 codes (so/adjmai.f:74), so that code 21 as site species is not found
_adjmai_illegal(s) = (i = Int(s.plot.site_species); (s.variant isa Union{EasternMontana,BlueMountains} && i == 9) || (s.variant isa SouthCentralOregon && i == 13))
_adjmai_warn!(s) = rpt(s, "(/,' ******** WARNING:  ILLEGAL SITE INDEX SPECIES (',I3,') WAS DETECTED FOR RECORD NUMBER ',I5,'.'/T21,'NO ADJUSTED MAI WAS CALCULATED.')", 21, 1)
function dbg_maical!(s)
    v = s.variant; v isa Union{InlandEmpire,EasternMontana,BlueMountains,SouthCentralOregon,Teton,Utah,CentralRockies} || return
    p = s.plot; i = Int(p.site_species)
    ill = _adjmai_illegal(s)
    dbg(s, "MAICAL") || ill || return
    k = dbg_sec!(s, :maical)
    dbg(s, "MAICAL") && _dbg_maical_in!(s, v, p, i)
    ill && _adjmai_warn!(s)
    dbg(s, "MAICAL") && _dbg_maical_out!(s, v, p)
    dbg_sec!(s, k)
    return
end
function _dbg_maical_in!(s, v, p, i)
    ic = dbg_icyc(s)
    v isa InlandEmpire ? rpt(s, "(' ENTERING SUBROUTINE MAICAL  CYCLE =',I5,1X,I3,F6.2)", ic, i, i > 0 ? p.sp_site_index[i] : 0f0) :
                         rpt(s, "(' ENTERING SUBROUTINE MAICAL  CYCLE =',I5)", ic)
end
function _dbg_maical_out!(s, v, p)
    if !(v isa CentralRockies)
        r = v isa InlandEmpire ? _ie_rmai(s) : v isa EasternMontana ? _em_rmai(s) : v isa BlueMountains ? bm_rmai(p) :
            v isa SouthCentralOregon ? _so_rmai(s) : v isa Teton ? _tt_rmai(s) : _ut_rmai(s)
        rpt(s, "(' LEAVING SUBROUTINE MAICAL  CYCLE =',I5,5X,'RMAI =',F10.3)", dbg_icyc(s), r)
    end
end

# ── SETSITE and PERMFRST in GRINCR (base/grincr.f:88-221, canada/bc/grincr.f), DEBUG of TREGRO ─────────────────────────────
"ITYPE after HABTYP left KODTYP `k`."
function _dbg_itype(s, k::Int)::Int
    v = s.variant
    v isa InlandEmpire ? something(findfirst(==(k), IE_MTYPE), 4) : v isa Kootenai ? something(findfirst(==(k), KT_MTYPE), 17) :
    v isa EasternMontana ? em_habtyp(k)[2] : v isa CentralIdaho ? Int(s.plot.ci_itype) :
    v isa Union{CentralCalifornia,OregonCoast,Klamath,SouthCentralOregon} ? (k > 406 ? k - 406 : k) :
    v isa CentralRockies ? (n = length(_cr_habt("r2habt.csv")); k > n ? k - n : k) :
    v isa BritishColumbia ? 4 : v isa Union{SoutheastAlaska,CentralStates,Northeast,Ontario} ? 0 : k
end
function dbg_setsite_hab!(s)
    dbg_head(s) || return
    x = s.control.ev_x; k = Int(x.hab_kodtyp)
    rptl(s, " IN GRINCR PROCESSING SETSITE HABITAT TYPE: KODTYP,ICL5,ITYPE= ", k, _ev_cur_icl5(s), _dbg_itype(s, k))
    return
end
function dbg_setsite_table!(s)
    dbg_head(s) || return
    p = s.plot; n = nspecies(s.variant)
    rptl(s, " IN GRINCR PROCESSING SETSITE SITE INDEX AND/OR SDIMAX:")
    for j in 1:10:n
        k = j:min(j + 9, n)
        rpt(s, "(/'    SPECIES ',5X,10(A2,6X))", [_cnsp(s, i) for i in k])
        if s.variant isa BritishColumbia
            rpt(s, "(' SITE INDEX ',10F8.0)", [p.sp_site_index[i] for i in k]); rpt(s, "('    SDI MAX ',10F8.0)", [p.sp_sdi_def[i] for i in k])
        else
            rpt(s, "(' SITE INDEX ',10I8.0)", [_nt(p.sp_site_index[i]) for i in k]); rpt(s, "('    SDI MAX ',10I8.0)", [_nt(p.sp_sdi_def[i]) for i in k])
        end
    end
    return
end
