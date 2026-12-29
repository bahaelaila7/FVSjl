# =============================================================================
# debug_growth.jl — the DEBUG trace of the growth routines (DGF, DGDRIV, HTGF and what they call): shared helpers.
#
# The statements themselves stand in the routines, next to the arithmetic they show. FVS walks the trees species by species
# (DO 20 ISPC / DO 10 I3=I1,I2 / I=IND1(I3)); the ported loops run over 1:n, which gives the same values. With the trace on
# they follow `dbg_ord`, so the lines come in Fortran's order:
#     D = dbg(s, "DGF"); ord = dbg_ord(s, D)
#     for k in 1:t.n; i = D ? Int(ord[k]) : k
# Table of all statements: docs/testing/DEBUG_TRACE_GROWTH_VOLUME.md.
# =============================================================================

const _NO_ORD = Int32[]
"IND1 (species by species, each in its LNKCHN order) when the trace is on, else an empty constant. Does not touch the stand's own IND1."
function dbg_ord(s, D::Bool)::Vector{Int32}
    D || return _NO_ORD
    t = s.trees
    return sort!(collect(Int32(1):Int32(t.n)); by = i -> (t.species[i], t.sort_key[i]))
end

"A position in the main report that `dbg_fill!` fills in later: HTGF prints a tree's tripled copies before their increments exist here."
function dbg_mark(s, i::Integer)
    m = _mrep(s); haskey(m.e, :dbg_mark) || (m.e[:dbg_mark] = position(m.out))
    j = pop!(m.e, :dbg_open, 0)::Int
    j == 0 || print(m.out, '\x01', j, '\x02')
    i < 0 ? (m.e[:dbg_open] = -Int(i)) : print(m.out, '\x01', i, '\x02')
    return
end
"`dbg_mark(s, -i)` at the head of a loop with many exits stands for a mark behind the record; the last one:"
dbg_mark_last!(s) = haskey(_mrep(s).e, :dbg_open) && (m = _mrep(s); print(m.out, '\x01', pop!(m.e, :dbg_open)::Int, '\x02'); nothing)

"CALL DGF in the calibration part of DGDRIV, which a stand without trees does not reach."
calib_dgf!(s) = s.trees.n == 0 && dbg_any(s) ? rpt_quiet(() -> dgf!(s, s.variant), s) : dgf!(s, s.variant)

"Replace each mark by what `f(i)` writes to the main report. Nothing when there is no mark."
function dbg_fill!(f, s)
    m = s === nothing ? nothing : _mrep(s); (m === nothing || !haskey(m.e, :dbg_mark)) && return
    p = pop!(m.e, :dbg_mark)::Int
    all = take!(m.out); write(m.out, view(all, 1:p)); txt = view(all, p+1:length(all))
    k = 1
    while (a = findnext(==(0x01), txt, k)) !== nothing
        b = findnext(==(0x02), txt, a)
        write(m.out, view(txt, k:a-1)); f(parse(Int, String(txt[a+1:b-1]))); k = b + 1
    end
    write(m.out, view(txt, k:length(txt)))
    return
end

# BKRAT(MAXSP) of {v}/blkdat.f. Only the trace of DGDRIV shows it; KT, ON, … take their bark ratios from tables of their own.
_bkrat(v) = zeros(Float32, nspecies(v))
_bkrat(v::Union{CentralCalifornia,OregonCoast}) = ones(Float32, nspecies(v))
_bkrat(::Kootenai) = Float32[0.964, 0.851, 0.867, 0.915, 0.934, 0.95, 0.969, 0.956, 0.937, 0.89, 0.934]
_bkrat_runs(p...) = Float32[x for (n, x) in p for _ in 1:n]
_bkrat(::CentralStates) = _bkrat_runs((2, .95), (3, .93), (4, .91), (4, .95), (11, .93), (3, .95), (1, .91), (4, .95), (8, .93), (1, .95), (6, .93),
    (3, .91), (34, .93), (12, .95))
_bkrat(::LakeStates) = _bkrat_ls(20)
_bkrat(::Ontario) = vcat(_bkrat_ls(20), Float32[.91, .91, .95, .94])
_bkrat_ls(n) = _bkrat_runs((5, .91), (2, .95), (3, .94), (1, .95), (3, .91), (2, .94), (1, .93), (3, .94), (3, .93), (1, .94), (1, .92), (3, .94),
    (1, .92), (4, .91), (3, .92), (3, .94), (3, .92), (6, .94), (n, .92))
_bkrat(::Northeast) = _bkrat_runs((2, .9349), (1, .956), (4, .9324), (2, .92), (1, .89), (1, .964), (4, .95), (2, .934), (8, .964), (1, .95), (3, .92),
    (5, .948), (5, .9), (1, .95), (13, .9), (1, .94), (5, .91), (4, .9), (3, .88), (42, .9))

# dgdriv.f, projection: the model coefficients behind DGF (9002), before this cycle's attenuation of COR.
function _dbg_dgdriv_head!(s, xdm::Function, sfint::Float32)
    v = s.variant; n = nspecies(v); c = s.calib
    sig = view(c.sigma, 1:n); xd = Float32[xdm(sp) for sp in 1:n]; cor = view(c.dg_cor, 1:n)
    if v isa SoutheastAlaska                                               # ak/dgdriv.f:167-174
        for (a, x) in (("SIGMA", sig), ("XDMULT", xd), ("BKRAT", _bkrat(v)), ("COR", cor))
            rpt(s, "('IN DGDRIV - ',A6,/23(F11.5))", a, x...)
        end
        rptl(s, "IN DGDRIV - SFINT= ", sfint)
    elseif v isa Union{InlandEmpire,BritishColumbia,CentralIdaho,EasternMontana}
        rpt(s, "(/11(F11.5))", sig..., xd..., cor...)
    else
        rpt(s, "(/11(F11.5))", sig..., xd..., _bkrat(v)..., cor...)
    end
    v isa LakeStates && rptl(s, "IN DGDRIVE ISPC LOOP MAXSP=", n)
    return
end

const _F_DGD_TREE = "('IN DGDRIV, I=',I4,', ISPC=',I3,', DBH=',F7.2,', HT=',F7.2,', EXP.GR.=',F7.4,', PRED.GR.=',F7.4,', FRM=',F7.4)"
const _F_DGD_TREE_SN = "('IN DGDRIV, I=',I4,', ISPC=',I3,', DBH=',F7.2,', HT=',F7.2,', EXP.GR.=',F7.4,', PRED.GR.=',F7.4,', FRM=',F7.4,' MISDGF= ',F7.4)"
const _F_DGD_TRIP = "('IN DGDRIV, ISPC=',I3,', DBH=',F7.2,', HT=',F7.2,', EXP.GR.=',F7.4,', DG(',I4,')=',F7.4,', FRM=',F7.4/" *
    "T13,'DG(',I4,')U=',F7.4,', FRU=',F7.4,', DG(',I4,')L=',F7.4,', FRL=',F7.4)"
const _F_DGD_ATT = "('FOR SPECIES ',I2,' NEW DGCOR = ',F7.4,' NEW HTCOR = ',F7.4,' ATTENUATION GOAL = ',F7.4)"
"The text of canada/{bc,on}/dgdriv.f begins with a blank that the other files do not have."
_dgd_f(::AbstractVariant, f::String) = f
_dgd_f(::Union{BritishColumbia,Ontario}, f::String) = replace(f, "'" => "' "; count = 1)
const _F_DGD_OBS = "('IN DGDRIV,  I=',I4,',  ISPC=',I3,',  OBS. DG=',F7.4,',  TERM=',F10.4,',  CUM. DEV.=',E15.6/11X,'CUM. DEV. SQ=',E15.6,',  DEV=',E15.6)"
const _F_DGD_SUM = "(/'SUMS FOR SPECIES ',I2,':  SPOPN=',F10.2,';  SPOPX=',F10.2,';  FN=',F6.1,';  SNP=',F10.2,';  SNX=',F10.2,';'/" *
    "22X,'SNY=',F10.2,';  SNXX=',F10.2,';  SNXY=',F10.2,';  SNYY=',F10.2)"
const _F_DGD_157 = "('IN DGDRIV 157, I ,DG(I), BARK, WK3(I), WK2(I), SCALE=',/I5,7F10.3)"

# ak/dgdriv.f:194-199, for every species, also one without trees
function _dbg_dgdriv_ak_species!(s, sp::Int, corr::Float32, pvmlt::Float32, vmlt::Float32, xdgrow::Float32)
    sp <= nspecies(s.variant) || return
    v = s.calib.vardg[sp]
    y1 = v * pvmlt; e1 = (sqrt(1f0 + 4f0 * y1) + 1f0) / 2f0; s1 = sqrt(flog(e1))
    y2 = v * vmlt; e2 = (sqrt(1f0 + 4f0 * y2) + 1f0) / 2f0; ss = sqrt(flog(e2))
    rho = flog(1f0 + corr * sqrt((e1 - 1f0) * (e2 - 1f0))) / (s1 * ss)
    rptl(s, "IN DGDRIV - ISPC =", sp, " ", "VARYP1, EVARP1, SIG1, VARYP2, EVARP2 =", y1, e1, s1, y2, e2)
    rptl(s, "IN DGDRIV - ", "SSIGMA, RHO, RHOCP, XDGROW =", ss, rho, sqrt(1f0 - rho * rho), xdgrow)
    return
end

# Locals of a Fortran routine that a trace shows before the routine has set them for this tree. The western and ON programs are built with
# -fno-automatic: such a local starts at 0 and keeps its value from call to call and from stand to stand (`dbg_statics_carry!`).
dbg_statics(s)::Dict{Symbol,Float32} = get!(() -> Dict{Symbol,Float32}(), _mrep(s).e, :dbg_static)
function dbg_statics_carry!(s, prev)
    a = _mrep(s); b = _mrep(prev); (a === nothing || b === nothing) && return
    haskey(b.e, :dbg_static) && (a.e[:dbg_static] = b.e[:dbg_static])
    s.variant isa Olympic && dbg_any(s) && dbg_any(prev) && haskey(dbg_saved(prev), :sitset_si) && (dbg_saved(s)[:sitset_si] = dbg_saved(prev)[:sitset_si])
    s.variant isa Union{BritishColumbia,Ontario} && dbg_any(s) && !dbg(prev, "VOLS") && (dbg_statics(s)[:obfcur7] = _obfcur7(prev))
    return
end

# ut/dgfasp.f:73 (the file BM, CI, EM, IE, SO, TT and UT link); DEBUG is DGF's
function dbg_dgfasp(s, d::Float32, cr::Float32, bark::Float32, si::Float32, rmsqd::Float32, ba::Float32, aspdg::Float32)
    aspcr = cr / 10f0
    pot = (0.4755f0 - 3.8336f-6 * fpow(d, 4.1488f0)) + (4.510f-2 * aspcr * fpow(d, 0.67266f0)); pot <= 0f0 && (pot = 0.01f0)
    fofr = 1.07528f0 * (1f0 - fexp(-1.89022f0 * (d / rmsqd)))
    gofad = 2.1963f-1 * fpow(rmsqd + 1f0, 0.73355f0)
    valmod = 1f0 - fexp(-fofr * gofad * fpow((310f0 - (ba >= 310f0 ? 305f0 : ba)) / 310f0, 0.5f0))
    rpt(s, "(' IN ASPEN DIA GR: D=',F6.1,' ASPCR=',F5.1,' POT=',E10.4,' FOFR=',E10.4,' GOFAD=',E10.4,' VALMOD=',E10.4,' ASPDG=',E10.4,/,15X," *
           "' PREDGR =',E10.4,'  BARK =',F10.6,'XSITE =',F10.2)", d, cr, pot, fofr, gofad, valmod, aspdg,
        pot * valmod * (0.48630f0 + 0.01258f0 * si), bark, si)
    return
end

"The LTRIP lines of HTGF, once the copies have their increments (`htgf_triple_cap!`, `ie_triple_htg!`, ...)."
dbg_htgf_copies!(s, stash) = dbg_fill!(s) do i
    stash === nothing && return                                            # .NOT.LTRIP
    v = s.variant; v isa WestSierra && return _dbg_ws_copies!(s, stash, i)
    u, l = stash.htg_copy[i] ? (stash.htgU[i], stash.htgL[i]) : (s.trees.ht_growth[i], s.trees.ht_growth[i])
    v isa CentralRockies ? rpt(s, "('  LOWER HTG = ',F8.4,'  UPPER HTG = ',F8.4,2I5)", u, l, s.trees.species[i], i) : rpt(s, _htgf_copy_fmt(v), u, l)
end
_htgf_copy_fmt(v) = "(' UPPER HTG =',F8.4,' LOWER HTG =',F8.4)"
_htgf_copy_fmt(::Union{CentralStates,LakeStates,Northeast,Ontario}) = "(' UPPER HTG =',F8.4,'LOWER HTG =',F8.4)"
_htgf_copy_fmt(::Utah) = "('  UPPER HTG = ',F8.4,'  LOWER HTG = ',F8.4)"
_htgf_copy_fmt(::Teton) = "('  LOWER HTG = ',F8.4,'  UPPER HTG = ',F8.4)"       # the names are swapped in tt/htgf.f:764 (CR, WS too)

const _F_DGF_CCF = "(' IN DGF, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  BAL=',F7.2,',  CR=',F7.4/'          CCF=',F9.3,',  BA=',F9.3,',   LN(DDS)=',F7.4)"
const _F_HTGF_9000 = "(' 9000 HTGF, HTG=',F8.4,' CON=',F8.4,' HTCON=',F8.4,' H2COF=',F12.8,' D =',F8.4/' WK1=',F8.4,' HGLH=',F8.4,' HTNEW=',F8.4," *
    "' HDGCOF=',F8.4,' I=',I4,' ISPC=',I2)"

# DG(1:50) as sn/dgf.f:377 lists it: the live records, behind them what earlier cycles left in the slots. In the calibration a record without
# a measured increment holds DG=-1*BRATIO (cratet.f:179, dgdriv.f:333 DO 105).
function dbg_dg50(s)
    t = s.trees; e = _mrep(s).e; ls = get(e, :dbg_dg_lstart, nothing)
    dg(i) = ls !== nothing ? ls[i] : (x = s.control.cycle == 0 ? eastern_do220_dg(s, i) : t.diam_growth[i])
    del = get(e, :dg_del, nothing)
    return Float32[i <= t.n ? dg(i) : del === nothing ? t.stale_dg[i] : get(del, i, t.stale_dg[i]) for i in 1:50]
end
function dbg_dg_lstart!(s, dbh::Vector{Float32})
    t = s.trees; ib = !(s.control.growth_idg in (0, 2))
    _mrep(s).e[:dbg_dg_lstart] = Float32[(g = t.diam_growth[i]; g == 0f0 && (g = -1f0); g > 0f0 || !ib ? g :
                                         g * variant_bratio(s, t.species[i], dbh[i], t.height[i])) for i in 1:t.n]
    return
end

"Is the k-th tree of `ord` the first of its species? (what Fortran writes at the head of DO 20 ISPC)"
@inline dbg_newsp(t, ord::Vector{Int32}, k::Int)::Bool = k == 1 || t.species[ord[k]] != t.species[ord[k-1]]

# --- {pn,wc,op,ca,oc,ec,nc,ws}/dgf.f ---------------------------------------------------------------------------------------------------------

"HTCON(MAXSP), as ENTRY HTCONS of the plain variants leaves it (0, plus LOG(HCOR2) of a READCORH card)."
dbg_htcon(s) = (k = s.control; Float32[k.htg_cor2_on && k.htg_cor2[i] > 0f0 ? flog(k.htg_cor2[i]) : 0f0 for i in 1:nspecies(s.variant)])

"DBH(I), also while the calibration has backdated diameters in the tree list (DGF gets those as its argument DIAM)."
dbg_dbh(s) = isempty(s.calib.calib_dbh) ? s.trees.dbh : s.calib.calib_dbh

_dbg_dgf_enter!(s) = rpt(s, "(' ENTERING SUBROUTINE DGF  CYCLE =',I5)", dbg_icyc(s))
_dbg_dgf_leave!(s) = rpt(s, "(' LEAVING SUBROUTINE DGF  CYCLE =',I5)", dbg_icyc(s))
"The head of {pn,wc,op,ca,oc,ec}/dgf.f; `dgdsq` as its DGCONS leaves DGDSQ(MAXSP)."
function dbg_dgf_head!(s, dgdsq)
    p = s.plot
    _dbg_dgf_enter!(s)
    rptl(s, "IN DGF,HTCON=", dbg_htcon(s), "ELEV=", p.elevation, "RELDEN=", p.relative_density)
    rpt(s, "(/11(1X,F10.5))", view(s.calib.dg_const, 1:nspecies(s.variant))..., dgdsq...)
    return
end
"DGDSQ(JSPC) = DGDS(ISPDSQ,JSPC), stored by species group although the array has MAXSP entries (pn, wc, op); redwood sets its group to 0."
function dbg_dgdsq(map, ds::Function)
    q = zeros(Float32, length(map))
    for (sp, j) in enumerate(map); q[j] = sp == 17 ? 0f0 : ds(j); end
    return q
end

"8000 and 9001 for a tree; `dds` after the lower bound. A red alder (jspc 13 of pn, wc, op) leaves CR, BAL and IPCCF of the tree before."
function dbg_dgf_8000!(s, i, sp, conspp, d, cr, bal, dds, ra::Bool)
    p = s.plot; t = s.trees; m = dbg_statics(s); pccf = s.density.point_ccf
    if ra
        cr = get(m, :dgf_cr, 0f0); bal = get(m, :dgf_bal, 0f0); ip = Int(get(m, :dgf_ip, 0f0))
    else
        ip = Int(t.plot_id[i]); m[:dgf_cr] = cr; m[:dgf_bal] = bal; m[:dgf_ip] = Float32(ip)
    end
    rpt(s, "('0','IN DGF 8000F',2I5,9F11.4)", i, sp, conspp, d, p.basal_area, cr, bal, 1 <= ip <= length(pccf) ? pccf[ip] : 0f0,
        p.relative_density, t.height[i], p.avg_height)
    dbg_dgf_9001!(s, i, sp, dds)
end
dbg_dgf_9001!(s, i, sp, dds) = rpt(s, "(' IN DGF, I=',I4,',  ISPC=',I3,',  LN(DDS)=',F7.4)", i, sp, dds)

"The two list-directed lines of the redwood / giant sequoia equation."
function dbg_dgf_rw!(s, sp, conspp, d, pbal, prd, cr, brat)
    p = s.plot; sl = p.slope; ca = fcos(p.aspect); cor = s.calib.dg_cor[sp]; c2 = cor2_of(s, sp)
    dglt = fexp(conspp + 0.185911f0 * flog(d) - 0.000073f0 * d * d - 0.001796f0 * pbal - 0.42078f0 * prd + 0.589318f0 * flog(cr * 100f0) -
                0.000926f0 * sl * 100f0 - 0.002203f0 * (sl * 100f0) * ca)
    dds = rw_dglt_lndds(conspp, d, pbal, prd, cr, sl, ca, brat)
    si = p.sp_site_index[sp]
    if s.variant isa Klamath
        rptl(s, "IN DGF - RW DEBUG", " D=", d, " PBAL=", pbal, " PRD=", prd, " CR=", cr, " SI=", si, " SLP=", sl * 100f0, " ASP=", p.aspect,
             " DGLT=", dglt, " BRAT=", brat, " DDS=", dds)
        tdds = fexp(dds + cor + flog(c2))
        rptl(s, "IN DGF - RW DEBUG ", " TDDS=", tdds, " DDS=", flog(tdds / 2f0), " COR(ISPC)=", cor, " COR2(ISPC)=", c2)
    else
        rptl(s, "IN DGF - RW/GS DEBUG ", " D=", d, " PBAL=", pbal, " PRD=", prd, " CR=", cr, " SI=", si, " SLP=", sl * 100f0, " ASP=", p.aspect,
             " BRAT=", brat, " DGLT=", dglt, " DDS=", dds)
        rptl(s, "IN DGF - RW/GS DEBUG ", " DDS=", dds + cor + flog(c2), " COR(ISPC)=", cor, " COR2(ISPC)=", c2)
    end
    return
end

"9030 of ENTRY DGCONS (pn, wc, op, ec): `tab` = DGFOR(ISPFOR), DGEL, DGEL2, DGSASP, DGCASP, DGSLOP, DGSITE of the species' equation."
function dbg_dgcons_9030!(s, sp, tab, sasp, xsite)
    p = s.plot; (fo, el, el2, sa, ca, sl, si) = tab
    rpt(s, s.variant isa Union{WestCascades,EastCascades} ? "(' IN DGF 9030',14F9.5)" : "(' IN DGF 9030',13F9.5)", fo, el, p.elevation, el2, sa, p.aspect,
        ca, sl, p.slope, si, p.sp_site_index[sp], s.calib.dg_const[sp], sasp, xsite)
end

"{cr,tt,ut}/dgf.f, the loop that sums D*D*P: every live record, in the calibration also every inventory dead record (IREC2..MAXTRE)."
function _dbg_dgf_sumd2!(s, dbh, lstart::Bool)
    t = s.trees; t.n > 0 || return
    a = b = 0f0
    for (k, i) in enumerate(dbg_ord(s, true))
        a += dbh[i] * dbh[i] * t.tpa[i]; b += t.tpa[i]
        rptl(s, " DGF II,I,DBH,PROB,SUMD2,SUMTRE= ", k, i, dbh[i], t.tpa[i], a, b)
    end
    if lstart
        fr = s.control.growth_fint / s.control.growth_fintm
        for i in t.n+t.ndead:-1:t.n+1
            k = MAXTRE + 1 - (i - t.n); pr = dead_prob(s, i, t.n) / fr
            rptl(s, " II,ISPC,IMC,DBH,DPROB= ", k, t.species[i], t.mort_code[i], t.dbh[i], pr)
            t.mort_code[i] == 7 || continue
            a += t.dbh[i] * t.dbh[i] * pr; b += pr
            rptl(s, " DGF II,ISPC,DBH,DPROB,SUMD2,SUMTRE= ", k, t.species[i], t.dbh[i], pr, a, b)
        end
    end
    rptl(s, " SUMD2,SUMTRE= ", a, b)
    return
end

# {cs,ls}/dgf.f:506, :526 (cs) for one tree
function _dbg_csls_terms!(s, i, sp, d, reldbh, bage5, cr, q, bal, conspp, reldbhsq, dds)
    sd = s.coef.species; si = s.plot.sp_site_index[sp]
    rptl(s, "IN DGF-I= ", i, " D=", d, " RELDBH= ", reldbh, " SI= ", si, "BAGE5=", bage5, "CR=", cr, " QMDGE5= ", q, " BAL= ", bal, " CONSPP= ", conspp)
    rpt(s, "(' IN DGF ,D1,D2,D3,D4,D5,D6,D7,D8,D9,D10,D11,DDSO=',/,15F9.3)", sd[:dg_interc][sp], sd[:dg_vdbh][sp] * 1f0 / d, sd[:dg_dbh][sp] * d,
        sd[:dg_dbh2][sp] * d * d, sd[:dg_rdbh][sp] * reldbh, sd[:dg_rdbhsq][sp] * reldbhsq, sd[:dg_crwn][sp] * cr, sd[:dg_crsq][sp] * cr * cr,
        sd[:dg_sba][sp] * bage5, sd[:dg_bal][sp] * bal, sd[:dg_site][sp] * si, dds)
end

# --- {v}/htgf.f ------------------------------------------------------------------------------------------------------------------------------

function _dbg_htgf_enter!(s)
    rpt(s, "(' ENTERING SUBROUTINE HTGF  CYCLE =',I5)", dbg_icyc(s))
end
_dbg_htgf_leave!(s) = rpt(s, "(' LEAVING SUBROUTINE HTGF   CYCLE =',I5)", dbg_icyc(s))
function _dbg_htcon1(s)
    x = Float32[s.calib.htg_cor[sp] for sp in 1:nspecies(s.variant)]
    if s.variant isa EasternMontana                                       # em/htgf.f:460-476: LL alone has an intercept of its own
        h = con_itype(s.plot); x[5] += _EM_HGHC[_EM_HT_MAPHAB[1 <= h <= 30 ? h : 1]] - 0.5478f0
    end
    return x
end
_dbg_htgf_begin!(s) = rptl(s, "IN HTGF AT BEGINNING,HTCON=", _dbg_htcon1(s), "RMAI=", dbg_rmai(s), "ELEV=", s.plot.elevation)
_dbg_xhmult(s) = Float32[active_multiplier(s.control, :htg, sp, current_cycle_year(s)) for sp in 1:nspecies(s.variant)]
_dbg_htgf_mults!(s) = rptl(s, "HTGF- IY(ICYC),XHMULT= ", Int(current_cycle_year(s)), _dbg_xhmult(s))
"RMAI: MAICAL sets it in CRATET (`dbg_rmai_set!`); kt/maical.f, which the other variants link, does nothing and leaves grinit.f's value."
dbg_rmai(s)::Float32 = (m = _mrep(s); m === nothing || s.variant isa SouthCentralOregon ? s.plot.mai_adj : get!(() -> _dbg_maical(s, s.variant), m.e, :dbg_rmai))
function dbg_rmai_set!(s)
    dbg_any(s) || return
    e = _mrep(s).e; e[:dbg_rmai] = _dbg_maical(s, s.variant); s.trees.n > 0 && (e[:dbg_ndgf] = 0)
    return
end
"""
PFCOMP2 of ak/dgf.f as a call of DGF finds it: the routine sets it for a species with a permafrost equation only, and it is not a static. The
program as built finds 2.10752307E+11 there, and 0 at the second call of the calibration (the same over all stands and runs compared).
"""
function dbg_ak_pf2(s)::Float32
    e = _mrep(s).e; haskey(e, :dbg_ndgf) || return 2.10752307f11
    e[:dbg_ndgf] += 1
    return e[:dbg_ndgf] == 2 && dbg_icyc(s) == 1 ? 0f0 : 2.10752307f11
end
_dbg_maical(s, v) = s.plot.mai_adj
_dbg_maical(s, ::BlueMountains) = bm_rmai(s.plot)
_dbg_maical(s, ::EasternMontana) = _em_rmai(s)
_dbg_maical(s, ::InlandEmpire) = _ie_rmai(s)
_dbg_maical(s, ::Teton) = _tt_rmai(s)
_dbg_maical(s, ::Utah) = _ut_rmai(s)
function _dbg_maical(s, ::SoutheastAlaska)                                     # ak/maical.f
    k = Int(s.plot.site_species); k == 0 && (k = 11); x = s.plot.sp_site_index[k]; x == 0f0 && (x = 80f0)
    return min(_adjmai((11, 19, 42, 71, 94, 94, 95, 98, 108, 242, 263, 264, 298, 350, 351, 375, 376, 741, 746, 747, 920, 928, 998)[k], x, 10f0), 128f0)
end

"""
From statement 1320 to the HTGMOD lines (bm, ci, ec, so, tt, ut, ws): the crown and relative-height modifiers with the species' RHR, RHYXS, RHM, RHB.
Returns HTGMOD ahead of its limits.
"""
function dbg_htgf_mod!(s, i, sp, avh::Float32, rhr::Float32, rhyxs::Float32, rhm::Float32, rhb::Float32; at::Int = 1320, sep::String = " HT= ")
    t = s.trees; h = t.height[i]; cr = Float32(t.crown_pct[i]) / 100f0
    at == 0 || rptl(s, " AT $at CONTINUE FOR TREE", i, sep, h, " AVH= ", avh)
    x = avh > 0f0 ? min(h / avh, 1.5f0) : 0f0
    c = min(100f0 * fpow(cr, 3f0) * fexp(-5f0 * cr), 1f0)
    a = fpow(1f0 / rhyxs, rhm - 1f0) - 1f0; b = -1f0 * (rhr / (1f0 - rhb)); g = fpow(x, 1f0 - rhb) - fpow(0f0, 1f0 - rhb); m = -1f0 / (rhm - 1f0)
    rptl(s, " HTGF-HGMDRH FACTORS = ", sp, x, a, b, g, m)
    r = fpow(1f0 + a * fexp(b * g), m); z = 0.25f0 * c + 0.75f0 * r
    rptl(s, " IN HTGF, I= ", i, " ISPC= ", sp, "HTGMOD= ", z, " ICR= ", t.crown_pct[i], " HGMDCR= ", c)
    rptl(s, " HT(I)= ", h, " AVH= ", avh, " RELHT= ", x, " HGMDRH= ", r)
    return z
end
_dbg_bal(s, i) = ((100f0 - s.trees.crown_ratio[i]) / 100f0) * s.plot.basal_area
_dbg_pccf(s, i) = (k = Int(s.trees.plot_id[i]); 1 <= k <= length(s.density.point_ccf) ? s.density.point_ccf[k] : 0f0)

# Johnson's SBB in {bm,so,ut}/htgf.f: the lines between the crown class and the young-tree adjustment
function _dbg_sbb_xi!(s, d, h, c1, c2)
    rptl(s, " XI1, XI2, DBH, HTI,COF(1,K),", "COF(2,K)= ", 0.1f0, 4.5f0, d, h, c1, c2)
end
function _dbg_sbb_y!(s, k::Int, d, h, y1, y2, c1, c2)
    rptl(s, " K,COF,DBH,XI1= ", k, c1, d, 0.1f0); rptl(s, " Y1,Y2,HT,XI2= ", y1, y2, h, 4.5f0)
    rptl(s, " K,COF(1,K)= ", k, c1); rptl(s, " K,COF(2,K)= ", k, c2)
end
function _dbg_sbb_z!(s, i, k::Int, d, y1, y2, fby1, fby2, z)
    rptl(s, " I,Z,K,Y1,Y2,DBH(I),FBY1,FBY2= "); rptl(s, i, z, k, y1, y2, d, fby1, fby2)
end
const _F_SBB_9650Z = "(' ZBIAS',F8.0,'ELEV',F6.1,'AGE',F5.0,'ZADJ',F10.4,'FINT',F6.0,'YR',F6.0,'DG',F10.3,'CLOSUR',F10.1)"

# {ca,oc}/htgf.f for one record, from FINDAG to the last line ahead of the copies. CA grows 10 years, OC 5; `icr`, `h`, `d`, `dg` as HTGF reads them.
function _dbg_ca_htgf!(s, i::Int, sp::Int, d::Float32, h::Float32, dg::Float32, icr::Integer, brat::Float32, scale::Float32)
    p = s.plot; t = s.trees; ca = s.variant isa CentralCalifornia; si = p.sp_site_index[sp]; jf = Int(p.forest_idx); con = s.calib.htg_cor[sp]
    ca || (con = dbg_htcon(s)[sp])
    xht = active_multiplier(s.control, :htg, sp, current_cycle_year(s)); yr = ca ? 10f0 : 5f0
    if sp == 23 || sp == 50
        g = ca ? dg : dg * 2f0; g10 = h < 4.5f0 ? 0.1f0 : g / brat
        rptl(s, " IN HTGF - RW/GS DEBUG", " I=", i, " ISPC=", sp, " D=", d, " BRAT=", brat, " DGLT=", g, " DG10=", g10)
        l = fexp(1.412947f0 - 0.000204f0 * (d * d) + 0.31971f0 * flog(d) + 0.394005f0 * flog(si) + 0.399888f0 * flog(g10) - 0.451708f0 * flog(h))
        ca || (l *= 0.5f0)
        b = h < 217f0 ? 1f0 : h < 380f0 ? max(1f0 - (h - 217f0) / (380f0 - 217f0), 0.1f0) : 0.1f0
        rptl(s, "IN HTGF - RW/GS DEBUG", " H=", h, " HGBND=", b, " LTHTG=", l)
        htg = l * b
        rptl(s, "IN HTGF - RW/GS DEBUG", " D=", d, " H=", h, " SI=", si, " DG10=", g10, ca ? " HTG10YR=" : " HTG5YR=", htg)
    else
        dbg_findag(s, s.variant, i, sp, d, 0f0, h)
        a, b, amax = jf <= 5 || ca ? ca_findag(sp, h, si, jf) : (oc_findag(sp, si, h)..., 200f0)
        hg = 0f0; ag = 0f0; pot = 0.10f0
        if a <= amax
            ag = a + yr; hg = dbg_htcalc(s, s.variant, sp, si, ag); pot = hg - b
            rpt(s, "(' IN GUESS AN AGE--I,ISPC,AGEP10,HGUESS,H ',2I5,3F10.2)", i, sp, ag, hg, h)
        end
        x = p.avg_height > 0f0 ? min(h / p.avg_height, 1f0) : 0f0; _dbg_pccf(s, i) < 100f0 && (x = 1f0)
        xm = 1.016605f0 * (1f0 - fexp(-4.26558f0 * (Float32(icr) / 100f0))) * fexp(2.54119f0 * (fpow(x, 0.250537f0) - 1f0))
        htg = pot * xm
        rpt(s, "(' HTGF',I5,14F9.2)", icr, t.crown_ratio[i], p.basal_area, dg, h, pot, p.avg_height, htg, d, dbg_rmai(s), hg, ag, xm, t.birth_age[i])
    end
    htg = scale * xht * max(htg, 0.1f0) * fexp(con)
    if ca
        rptl(s, " I=", i, " D=", d, " DG=", dg, " H=", h, " HTG=", htg)
        _dbg_ca_tem!(s, i, sp, htg * mis_hg_mult(s, i))
    else
        rptl(s, " I,ISPC,DBH,DG,H,HTG,SCALE,XHT,HTCON= ", i, sp, d, dg, h, htg, scale, xht, con)
    end
    return
end
_dbg_ca_tem!(s, i, sp, x) = (rptl(s, " TEMHTG=", x); rptl(s, " HTG(I)=", htgf_cap(x, s.trees.height[i], s.control.sp_size_cap[sp, 4])))

# oc/htgf.f: the port grows OC's records in one loop of DGDRIV, which keeps for each what HTGF starts from; written where HTGF is called.
const _OcHtgf = @NamedTuple{i::Int, sp::Int, d::Float32, h::Float32, dg::Float32, icr::Int, bark::Float32, org::Bool, hgro::Float32, scale::Float32}
dbg_oc_htgf_note!(s, r) = push!(get!(() -> _OcHtgf[], _mrep(s).e, :dbg_oc_htgf)::Vector{_OcHtgf}, r)
function dbg_oc_htgf!(s)
    dbg(s, "HTGF") || return
    _dbg_htgf_enter1!(s); _dbg_htgf_mults!(s)
    v = pop!(_mrep(s).e, :dbg_oc_htgf, _OcHtgf[])::Vector{_OcHtgf}; k = s.trees.sort_key
    for r in sort!(v; by = r -> (r.sp, k[r.i]))
        s.trees.tpa[r.i] <= 0f0 && continue
        oc_inline(s) || dbg_mark(s, -r.i)                                 # the copies' line behind the record's
        if r.org
            con = dbg_htcon(s)[r.sp]; x = active_multiplier(s.control, :htg, r.sp, current_cycle_year(s))
            rptl(s, " HTGF ORGANON I,ISP,DBH,HT,HTG,HGRO,", "SCALE,XHT,HTCON,IORG= ", r.i, r.sp, r.d, r.h, r.scale * x * r.hgro * fexp(con), r.hgro,
                 r.scale, x, con, 1)
        else
            _dbg_ca_htgf!(s, r.i, r.sp, r.d, r.h, r.dg, r.icr, r.bark, r.scale)
        end
    end
    dbg_mark_last!(s)
    _dbg_htgf_leave!(s)
end
_dbg_htgf_enter1!(s) =
    rpt(s, "(' ENTERING SUBROUTINE HTGF CYCLE =',I5)", dbg_icyc(s))

# wc/htgf.f (WC and PN link it) and op/htgf.f for one record with trees, up to the line ahead of label 161. WC and PN grow 10 years, OP 5.
function _dbg_wc_htgf!(s, i::Int, sp::Int, d::Float32, d2::Float32, h::Float32, dg::Float32, brat::Float32, scale::Float32)
    v = s.variant; op = v isa Olympic; p = s.plot; t = s.trees; si = p.sp_site_index[sp]; con = s.calib.htg_cor[sp]; ba = p.basal_area
    f = scale * active_multiplier(s.control, :htg, sp, current_cycle_year(s)); amax = 200f0
    line(g) = rptl(s, " I=", i, " D=", d, " DG=", dg, " H=", h, " HTG=", f * max(g, 0.1f0) * fexp(con))
    if sp == 17
        g = op ? dg * 2f0 : dg; g10 = h < 4.5f0 ? 0.1f0 : g / brat; n = op ? "IN HTGF - RW/GS DEBUG" : "IN HTGF - RW DEBUG"
        rptl(s, " IN HTGF - RW DEBUG", " I=", i, " ISPC=", sp, " D=", d, " BRAT=", brat, " DGLT=", g, " DG10=", g10)
        l = fexp(1.412947f0 - 0.000204f0 * (d * d) + 0.31971f0 * flog(d) + 0.394005f0 * flog(si) + 0.399888f0 * flog(g10) - 0.451708f0 * flog(h))
        op && (l *= 0.5f0)
        b = h < 217f0 ? 1f0 : h < 380f0 ? max(1f0 - (h - 217f0) / (380f0 - 217f0), 0.1f0) : 0.1f0
        rptl(s, n, " H=", h, " HGBND=", b, " LTHTG=", l)
        rptl(s, n, " D=", d, " H=", h, " SI=", si, op ? " DGLT=" : " DG10=", op ? g : g10, op ? " HTG5YR=" : " HTG10YR=", l * b)
        return line(l * b)
    end
    rptl(s, " IN HTGF, CALLING FINDAG I= ", i); dbg_findag(s, v, i, sp, d, d2, h)
    a, b, amax, hmax, hmax2 = op ? op_findag(sp, d, d2, h, si) : v isa WestCascades ? wc_findag(sp, d, d2, h, si) : pn_findag(sp, d, d2, h, si)
    if h > hmax
        op && h >= hmax2 && rptl(s, " I,ISPC,H,HTMAX2,HTG,SCALE,", "XHT,HTCON= ", i, sp, h, hmax2, f * max(0.5f0 * dg, 0.1f0) * fexp(con), scale,
                                 active_multiplier(s.control, :htg, sp, current_cycle_year(s)), con)
        return
    end
    yr = op ? 5f0 : 10f0; hg = 0f0
    if a >= amax
        pot = sp == 2 || sp == 3 ? (0.2f0 + 0.00264f0 * si) * yr : 0.10f0
    else
        rptl(s, " ISPC,I,HGUESS,AGP10= ", sp, i, 0f0, a + yr)
        hg = dbg_htcalc(s, v, sp, si, a + yr); pot = hg - b
        if sp == 28
            m = si - 18.6024f0 / flog(2.7f0 + ba); dd = d + dg; dd < 0f0 && (dd = 0.1f0)
            pot = (4.5f0 + m * fpow(1f0 - fexp(-0.137428f0 * dd), 1.38994f0)) - (4.5f0 + m * fpow(1f0 - fexp(-0.137428f0 * d), 1.38994f0))
            op && (pot /= 2f0)
        end
        pot = max(pot, 0.1f0)
    end
    z = op ? dbg_htgf_mod!(s, i, sp, p.avg_height, OP_HT_RHR[sp], OP_HT_RHYXS[sp], OP_HT_RHM[sp], OP_HT_RHB[sp]; at = 0) :
        dbg_htgf_mod!(s, i, sp, p.avg_height, WC_HT_RHR[sp], WC_HT_RHYXS[sp], WC_HT_RHM[sp], WC_HT_RHB[sp]; at = 0)
    z = z >= 2f0 ? 2f0 : z <= 0f0 ? 0.1f0 : z; g = pot * z
    rpt(s, "(' HTGF',I5,13F9.2)", t.crown_pct[i], t.crown_ratio[i], ba, dg, h, pot, p.avg_height, g, _dbg_pccf(s, i), t.birth_age[i], hg, z)
    q = h + g; q > hmax2 && (g = hmax2 - h)
    # MAPPHD is never set: in OP the stack word holds the percent cover that SSTAGE left there, in WC and PN something else
    rptl(s, " I=", i, " TEMPH=", q, "MAP=", s.variant isa Olympic ? reinterpret(Int32, Float32(structure_class(s).cover)) : 0, " HTMAX2=", hmax2)
    return line(g)
end

# Maple and birch of ut/htgf.f CASE(20,21), tt/htgf.f CASE(16,13) and ci/htgf.f CASE(15): from FINDAG to the line of label 161. `kind` 20 maple,
# 21 the other; `fmax` what the file multiplies HTG by where H is at HTMAX. Returns HTG as that line shows it.
function _dbg_mcbi!(s, i::Int, sp::Int, kind::Int, scale::Float32, fmax::Float32)::Float32
    p = s.plot; t = s.trees; d = t.dbh[i]; h = t.height[i]; si = p.sp_site_index[sp]; m = dbg_statics(s)
    dbg_findag(s, s.variant, i, sp, d, 0f0, h)
    a, b, hmax, amax = _ut_findag_so(kind, h, si); g = 0.1f0 * fmax
    if h < hmax
        pot = 0.10f0
        if a <= amax
            ag = a + 10f0; q = si - 4.5f0
            hg = q / (0.6192f0 - 5.3394f0 / q + 240.29f0 * fpow(ag, -1.4f0) + (3368.9f0 / q) * fpow(ag, -1.4f0)) + 4.5f0
            m[:htgf_hguess] = hg; pot = hg - b
            rptl(s, " SINDX,ISPC,AGP10,I,HGUESS= "); rptl(s, si, sp, ag, i, hg); rptl(s, " I, ISPC, AGP10, SITHT,HGUESS= ", i, sp, ag, b, hg)
        end
        z = kind == 20 ? dbg_htgf_mod!(s, i, sp, p.avg_height, 15f0, 0.10f0, 1.10f0, -1.45f0) : dbg_htgf_mod!(s, i, sp, p.avg_height, 20f0, 0.20f0, 1.10f0, -1.10f0)
        g = pot * (z >= 2f0 ? 2f0 : z <= 0f0 ? 0.1f0 : z)
        rpt(s, "(' HTGF',I5,13F9.2)", t.crown_pct[i], t.crown_ratio[i], p.basal_area, t.diam_growth[i], h, pot, _dbg_bal(s, i), p.avg_height, g, d, dbg_rmai(s),
            get(m, :htgf_hguess, 0f0))
        h + g > hmax && (g = hmax - h); g = max(g, 0.1f0)
    end
    rptl(s, " I,SCALE,HTG,HTMAX, H= ", i, scale, g, hmax, h)
    return g
end

# {ls,cs,ne}/htgf.f for one record; `gm` is GMOD out of BALMOD, `htg` HTG(I) after OLDRN and GMOD, `htgs` the scaled one
function _dbg_nc128_htgf!(s, i::Int, sp::Int, scale::Float32)
    t = s.trees; p = s.plot; h = t.height[i]; si = p.sp_site_index[sp]; v = s.variant
    a, = dbg_htcalc(s, v, 0, sp, 0f0, h; htg1 = get(dbg_statics(s), :htgf_htg1, 0f0))
    _, _, hmax, g1 = dbg_htcalc(s, v, 9, sp, a, h)
    dbg_statics(s)[:htgf_htg1] = g1
    rptl(s, " I,SI,H,AGET,HTMAX,HTG1= ", i, si, h, a, hmax, g1)
    gm = dbg_balmod(s, sp, t.dbh[i]; bal = (1f0 - t.crown_ratio[i] / 100f0) * p.basal_area)
    rptl(s, " AFTER BALMOD GMOD,HT,AVH= ", gm, h, p.avg_height)
    r = p.avg_height > 0f0 ? min(h / p.avg_height, 1f0) : 0f0; gm = (1f0 - (1f0 - gm) * (1f0 - r)) * 0.8f0
    g = g1 * (1f0 + t.old_random[i]) * gm
    rptl(s, " I,HTG,RELHTA,GMOD,OLDRN= ", i, g, r, gm, t.old_random[i])
    k = s.control; con = s.calib.htg_cor[sp]; k.htg_cor2_on && k.htg_cor2[sp] > 0f0 && (con += flog(k.htg_cor2[sp]))
    x = active_multiplier(k, :htg, sp, current_cycle_year(s))
    rptl(s, "I= ", i, "  SCALE= ", scale, "  XHT= ", x, "  HTG(I)= ", scale * x * max(g, 0.1f0) * fexp(con), " HTCON= ", con)
    return
end
"CALL BALMOD({cs,ls,ne}): writes the line of cs/balmod.f and ls/balmod.f and returns GMOD."
function dbg_balmod(s, sp::Int, d::Float32; ba::Float32 = s.plot.basal_area, bal::Float32 = ba, qmd::Float32 = s.plot.qmd)::Float32
     q = s.coef.species; v = s.variant
    if v isa CentralStates
        b1 = q[:balmod_b1][sp]; b2 = q[:balmod_b2][sp]; b3 = q[:balmod_b3][sp]; tr = d * d * 0.005454f0
        z = -1f0 * (b1 / (bal + tr) + b2 * d * d) * fpow(1f0 - min(ba, 200f0) / 210f0, 0.5f0)
        rptl(s, "ISPC=", sp, " TRBA=", tr, " D=", d, " GMOD=", b3 * (1f0 - (z > -85f0 ? fexp(z) : 0f0)))
        return cs_balmod(b1, b2, b3, bal, ba, d)
    elseif v isa LakeStates
        b1 = q[:balmod_b1]; b2 = q[:balmod_b2]; b3 = q[:balmod_b3]; b4 = q[:balmod_b4]; r = qmd
        w = r <= 0f0 || d / r < q[:balmod_check][sp] ? b4[sp] : b1[sp] * fpow(1f0 - fexp(-min(b2[sp] * d / r, 86f0)), b3[sp]) + b4[sp]
        rptl(s, "ISPC=", sp, " D=", d, " OMEGA=", w, " RMSQD=", r)
        return ls_balmod(sp, d, ba, r, q[:balmod_check], b1, b2, b3, b4, q[:balmod_c1], q[:balmod_c2], q[:balmod_bamax1])
    end
    return ne_balmod(q[:dg_b3][sp], s.scratch.ne_ebau, d)
end

# --- {oc,op}/dgdriv.f: the ORGANON sequence of DGDRIV ---
"organon/execute2.f EDIT_RUN: the SERROR numbers and the (tree, number) pairs of TERROR it leaves when it stops EXECUTE."
function _dbg_edit_run_codes(s, buf, nb6::Bool, stage::Int, bhage::Int, th, cyclg::Int, rv)
    e = Int[]; te = Tuple{Int,Int}[]; k = s.control; even = k.org_inds[4] == 1; thin = k.org_inds[7] == 1 || th[11] > 0f0; r = 1:buf.ntrees
    note(c, n) = c && push!(e, n)
    note(!(1 <= buf.ntrees <= 2000), 1); note(rv[1] <= 0f0 && rv[2] <= 0f0, 4); note(even && bhage <= 0, 6); note(!even && bhage > 0, 7)
    note(even && stage - bhage < 1, 8); note(thin && th[6] >= th[11], 13); note(!thin && any(!=(0f0), view(th, 1:10)), 14)
    note(thin && even && any(>(Float32(stage)), view(th, 1:5)), 15); note(thin && any(i -> th[i] != 0f0 && th[5+i] <= 0f0, 2:5), 16)
    note(thin && th[11] <= 0f0, 17); note(thin && th[1] == Float32(5cyclg), 18); note(cyclg < 0, 19)
    note(any(x -> x > 2f0 || x < 0.5f0, view(s.calib.organon_acalib, 1:3, 1:18)), 20); note(any(>(1000f0), view(rv, 3:5)), 21)
    isempty(e) || return e, te
    for i in r, (j, c) in ((2, buf.dbh1[i] <= 0.09f0), (3, buf.ht1or[i] <= 4.5f0), (4, buf.cr1[i] <= 0f0 || buf.cr1[i] > 1f0), (5, buf.expan1[i] < 0f0))
        c && push!(te, (i, j))
    end
    isempty(te) && nb6 && push!(e, 5)
    return e, te
end

"DGDRIV from DGF to label 262, written after EXECUTE; `wk2` is LN(DDS) as DGF left it, `ddsf(isp, dbh, dgro)` the routine's conversion."
function dbg_organon_dgdriv!(s, buf, wk2, stage::Int, bhage::Int, cyclg::Int, th, err::Bool, ddsf, ver::Int)
    t = s.trees; k = s.control; ic = dbg_icyc(s); n = t.n; com = s.calib.organon_com; w = Float32[wk2[i] for i in 1:n]
    for i in 1:n; rptl(s, " AFTER DGF, I,ISPC,DBH,HT,LN(DDS)= ", i, Int(t.species[i]), t.dbh[i], t.height[i], w[i]); end
    k.lorganon || return
    rpt(s, "(' STARTING ORGANON SEQUENCE, CYCLE=',I2 )", ic)
    if buf.runs
        for i in 1:n
            rptl(s, " FOR EXECUTE I,TREENO,PTNO,DBH1,HT1OR,   CR1,SCR1B,EXPAN1,MGEXP,USER= ", i, Int(buf.treeno[i]), Int(buf.ptno[i]), buf.dbh1[i],
                 max(buf.ht1or[i], 4.6f0), buf.cr1[i], buf.scr1b[i], buf.expan1[i], buf.mgexp[i], Int(buf.user[i]))
        end
        if k.org_inds[7] == 1 || th[11] > 0f0
            rpt(s, "(' STAND HAS BEEN THINNED BEFORE CALLING ',' EXECUTE, CYCLE=',I2, ' BABT= ', F9.3 )", ic, th[11])
            rpt(s, "(' YRS SINCE THIN, CYCLE= ',I2,', YST(1)= ',F6.2,', YST(2)= ',F6.2,', YST(3)= ',F6.2,', YST(4)= ',F6.2,', YST(5)= ',F6.2)", ic, view(th, 1:5)...)
            rpt(s, "(' BA REMOVED, CYCLE= ',I2,', BART(1)= ',F6.2,', BART(2)= ',F6.2,', BART(3)= ',F6.2,', BART(4)= ',F6.2,', BART(5)= ',F6.2)", ic, view(th, 6:10)...)
        end
        rpt(s, "(' IN DGDRIV CALLING EXECUTE, CYCLE= ',I2,' VERSION= ',I2)", ic, ver)
        rptl(s, " NPTS,NTREES1,STAGE,BHAGE= ", 1, n, stage, bhage)
        rv = organon_rvars(s); inds = Int[x for x in k.org_inds]; th[11] > 0f0 && (inds[7] = 1)
        rptl(s, " RVARS(1-30)= ", rv, zeros(Float32, 25))
        for r in 1:3; rptl(s, " ACALIB($r,1-18)= ", view(s.calib.organon_acalib, r, 1:18)); end
        rptl(s, " INDS(1-30)= ", inds)
        if err
            e, te = _dbg_edit_run_codes(s, buf, true, stage, bhage, th, cyclg, rv)
            rpt(s, "(' ORGANON ERROR CODE, CYCLE=',I2,' STATUS=',L10,' IERROR=',I2 )", ic, false, 1)
            for i in e
                i in (6, 7, 8, 9, 11) ? rpt(s, "(' ORGANON ERROR CODE, CYCLE=',I2,' IDX=',I2, ' SERROR=',I2, ' ERROR IGNORED.')", ic, i, 1) :
                                        rpt(s, "(' ORGANON ERROR CODE, CYCLE=',I2,' IDX=',I2, ' SERROR=',I2 )", ic, i, 1)
            end
            for (i, j) in te
                rpt(s, "(' ORGANON ERROR CODE, CYCLE= ',I2,', TERROR(I,J)= ',I2,', TREE NUMBER= ',I4, ', ERROR NUMBER= ', I4 )", ic, 1, i, j)
            end
        end
        for j in 1:30; rpt(s, "(' ORGANON STOR ARRAY, CYCLE=',I2,', J=',I2,', STOR(J)=',F10.4 )", ic, j, j <= 6 ? s.calib.organon_stor[j] : 0f0); end
        for i in 1:n
            buf.iorg[i] == 1 || continue
            sp = Int(t.species[i]); g = com[1][i]; b, dg, d = ddsf(sp, t.dbh[i], g); x = dg * (2f0 * t.dbh[i] * b + dg)
            rptl(s, " I,ISPC,DBH,DGRO,BARK,DIAGR,DDS= ", i, sp, t.dbh[i], g, b, dg, x > 0f0 ? flog(x) : d); w[i] = d
        end
    end
    rptl(s, " NBIG6= ", buf.nbig6)
    for i in 1:n
        rptl(s, " DGDRIV EXECUTE, I,ISPC,DBH,HT,LN(DDS),IORG= ", i, Int(t.species[i]), t.dbh[i], t.height[i], w[i], Int(buf.iorg[i]))
        rptl(s, " DGDRIV EXECUTE, I,HGRO,CR2,MORTEXP,PROB= ", i, com[2][i], com[3][i], com[4][i], t.tpa[i])
    end
    return
end
"Ahead of the growth of an ORGANON stand whose DGDRIV is traced: keep the MISDGF lines for `dbg_organon_dgdriv_end!`."
dbg_mdg_hold!(s) = (_mrep(s).e[:mdg_hold] = Dict{Int,Vector{Float32}}(); nothing)
"DGDRIV after label 262: `wk2` LN(DDS), `dg` DG(I) after DGBND, `dbh` the diameters before growth; `frm(sp)` FRM, FRU, FRL when it triples."
function dbg_organon_dgdriv_end!(s, dbh, ht, wk2::Vector{Float32}, dg::Vector{Float32}, cw, sfint::Float32, stash = nothing, frm = nothing, frv = nothing)
    t = s.trees; k = s.control; c = s.calib; y = current_cycle_year(s); xm(sp) = active_multiplier(k, :bai, sp, y)
    mis = pop!(_mrep(s).e, :mdg_hold, nothing)                             # MISDGF is called tree by tree, behind the head of the species (op/dgdriv.f:550)
    _dbg_dgdriv_head!(s, xm, sfint); species_sort!(s); tab = k.sp_count_tab
    for sp in 1:nspecies(s.variant)
        tab[sp, 1] == 0 && continue
        k.dg_calib_sp[sp] && rpt(s, _F_DGD_ATT, sp, c.dg_cor_goal[sp] + fexp(-0.02773f0 * (Float32(y - Int(k.cycle_year[1])) + sfint)) * c.dg_cor_goal[sp],
                                 c.htg_cor_small[sp], c.dg_cor_goal[sp])
        for j in tab[sp, 1]:tab[sp, 2]
            i = Int(s.scratch.idx1[j]); d = dbh[i] * variant_bratio(s, sp, dbh[i], ht[i])
            q = fexp(wk2[i] + flog(xm(sp))) * (cw === nothing ? 1f0 : cw[i])
            mis === nothing || for m in get(mis, i, Float32[]); _tr_misdgf(s, i, m); end
            if stash === nothing
                rpt(s, _F_DGD_TREE, i, sp, d, ht[i], sqrt(d * d + q) - d, dg[i], frv === nothing ? 1f0 : frv[i])
            else
                m, fu, fl = frm(sp); u = t.n + 2i - 1
                rpt(s, _F_DGD_TRIP, sp, d, ht[i], sqrt(d * d + q) - d, i, dg[i], m, u, stash.dgU[i], fu, u + 1, stash.dgL[i], fl)
            end
        end
    end
    return
end

"""
    dbg_htdbh(s, sp, mode, x)

{cs,ls,ne,on,sn}/htdbh.f, one call of HTDBH: `mode` 0 dubs a height from the diameter `x`, `mode` 1 a diameter from the height `x`.
"""
function dbg_htdbh(s, sp::Integer, mode::Int, x::Float32)
    v = s.variant; sd = s.coef.species; ifor = Int(s.plot.forest_idx); on = v isa Ontario; sn = v isa Southern
    p2, p3, p4, db = on ? (ON_REG_SNALL_P2[sp], ON_REG_SNALL_P3[sp], ON_REG_SNALL_P4[sp], ON_REG_SNDBAL[sp]) : _htdbh_params(sd, sp, ifor)
    iw = on ? Int(ON_REG_IWYKCA[sp]) : sn ? 1 : Int(sd[:htdbh_iwykca][sp])
    rpt(s, "(' ENTERING SUBROUTINE HTDBH CYCLE =',I4)", dbg_icyc(s))
    if mode == 0
        d = x; h = on ? _on_htdbh_height(Int(sp), d) : _htdbh_height(sd, sp, d, ifor; isne = v isa Northeast)
    else
        h = x; d = on ? _on_htdbh_dbh(Int(sp), h) : _htdbh_dbh(sd, sp, h, ifor; db_floor = !sn, isne = v isa Northeast)
        hat3 = 4.5f0 + p2 * fexp((-1f0 * p3) * fpow(3.0f0, p4))
        iw != 0 && h >= hat3 && rptl(s, " H= ", h, " HAT3= ", hat3, " P2= ", p2)
    end
    sn ? rptl(s, " IN HTDBH-MODE ,H, D= ", mode, h, d) : rptl(s, " IN HTDBH MODE,ISPC,IWYKCA,H,D= ", mode, sp, iw, h, d)
    rptl(s, " IN HTDBH  P2, P3, P4, DB= ", p2, p3, p4, db)
    if !sn
        ht1, ht2 = on ? (ON_REG_HT1[sp], ON_REG_HT2[sp]) : _htdbh_wykoff(sd, sp, ifor, v isa Northeast)
        rptl(s, " IN HTDBH  HT1,HT2 = ", ht1, ht2)
    end
    return
end
"The call of fmcrowe.f:270. The fuel and carbon report of FMMAIN runs before `dbg_cycle!` has raised ICYC."
function dbg_htdbh_fire(s, sp::Integer, d::Float32)
    m = _mrep(s); m === nothing && return
    k = m.icyc; m.icyc = Int(s.control.cycle) + 1
    dbg(s, "HTDBH") && dbg_htdbh(s, sp, 0, d)
    m.icyc = k
    return
end
"The two calls of regent.f for a small tree of height `h` that grows to `hk`."
dbg_htdbh_dk(s, sp::Integer, h::Float32, hk::Float32) = dbg(s, "HTDBH") && (dbg_htdbh(s, sp, 1, hk); h <= 4.5f0 || dbg_htdbh(s, sp, 1, h); nothing)
