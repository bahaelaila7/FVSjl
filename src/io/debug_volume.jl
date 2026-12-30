# =============================================================================
# debug_volume.jl — DEBUG text of the volume routines: VOLS (ie/vols.f, organon/vols.f, canada/bc/vols.f, canada/on/vols.f),
# FVSVOL with its entries NATCRS, OCFVOL, OBFVOL (vvolume/fvsvol.f), CFVOL (ls/cfvol.f), NBOLT (<v>/nbolt.f), and Ontario's VARVOL,
# GVRVOL and VOLONT (canada/on/varvol.f, ls/gvrvol.f, canada/on/volont.f). The text is written after `compute_volumes!`, tree by
# tree in VOLS's order, from the stored results and from a second run of the equations (debug_nvel.jl); without DEBUG nothing here
# runs. Table of all statements: docs/testing/DEBUG_TRACE_GROWTH_VOLUME.md.
# =============================================================================

function _dbg_ifor(s)
    s.variant isa Kootenai && return kt_ifor(s.plot)
    i = Int(s.plot.forest_idx)
    (i > 0 || !(s.variant isa Southern)) && return i
    k = Int(s.plot.user_forest_code); k > 1000 && (k = k ÷ 100)                             # a stand from the FIA database keeps only its code
    return 801 <= k <= 813 ? k - 800 : k == 905 ? 14 : k == 908 ? 15 : 5
end

"One tree as VOLS hands it to the volume routines."
struct VolTree
    i::Int              # Fortran record number, IT
    sp::Int
    d::Float32
    h::Float32
    tkill::Bool
    bark::Float32
    itrnc::Int
    live::Bool
    ld::String          # LIVEDEAD
    k::Int              # record of the tree list, 0 for a tree of the fire model
end

# ---------------------------------------------------------------------------------------------------------------------
# FVSVOL (vvolume/fvsvol.f)
# ---------------------------------------------------------------------------------------------------------------------
function _dbg_volinit_call(s, bf::Bool, t::VolTree, eq::String, a::NvelArg, top::Float32, stump::Float32, ctype::String)
    f = lpad(a.forst, 2, '0'); live = bf && t.ld != "D" ? "L" : t.ld                         # VOLINITNVB makes L of a blank
    rptl(s, bf ? "CALLING VOLINIT BF ISPC,IREGN,FORST,VOLEQ = " : "CALLING VOLINIT CF ISPC,IREGN,FORST,VOLEQ = ", t.sp, a.reg, f, eq)
    rptl(s, bf ? "  BFTopD,MCFTopD,STUMP,D,DRCOB,HTTYPE,H,I1 = " : "  SCFTopD,MCFTopD,STUMP,D,DRCOB,HTTYPE,H,I1 = ",
         top, a.mtops, stump, t.d, 0f0, "F", t.h, 0)                                                 # I1 is never set
    rptl(s, "  HT1PRD,HT2PRD,IFC,DBTBH,BARK = ", 0f0, 0f0, a.fclass, t.d * (1f0 - t.bark), t.bark)
    rptl(s, "  CUTFLG,BFPFLG,CUPFLG,CDPFLG,SPFLG = ", 1, Int(a.bfpflg), 1, 0, Int(a.spflg))
    rptl(s, "  CONSPEC=", "    ", " PROD=", a.prod, " HTTDUM=", 0, " LIVEDEAD=", live, " BADUM=", 0, " SIDUM= ", 0)
    rptl(s, "  CTYPE,IERR,IDIST = ", ctype, 0, a.idist)
    o = nvel_out(s, t.sp, eq, a, stump, top)
    rptl(s, bf ? "AFTER VOLINIT BF IERR,PROD,HT1PRD,HT2PRD= " : "AFTER VOLINIT CF IERR,PROD,HT1PRD,HT2PRD = ", o.ierr, a.prod, o.ht1, o.ht2)
    rptl(s, "   TVOL = ", o.vol)
    rptl(s, "   LOGVOL= ", vec(o.logvol))
    rptl(s, "   LOGDIA= ", vec(o.logdia))
    rptl(s, "   LOGLEN= ", o.loglen)
    rptl(s, "   BOLHT,TLOGS,NOLOGP,NOLOGS= ", o.bolht, o.tlogs, o.nologp, o.nologs)
    return o
end

_dbg_eq11(eq::AbstractString) = rpad(eq, 11)
_dbg_ctype(x::AbstractString) = isempty(strip(x)) ? "F" : x                                         # grinit.f

"ENTRY NATCRS. Returns TCF, MCF, SCF, BBFV and H as NATCRS leaves them (before CFTOPK, BFTOPK and the defects)."
function dbg_natcrs!(s, t::VolTree; ctk::Bool = _dbg_ctk(s), btk::Bool = _dbg_btk(s))
    dbg(s, "FVSVOL") || return nothing
    c = s.control; sp = t.sp; d = t.d
    rpt(s, "(' ENTERING SUBROUTINE FVSVOL CYCLE,IFOR =',I5,I4)", dbg_icyc(s), _dbg_ifor(s))
    rptl(s, " ENTERING NATCRS ISPC,D,H,TKILL,BARK,", "ITRNC,CTKFLG,BTKFLG,IT= ", sp, d, t.h, t.tkill, t.bark, t.itrnc, ctk, btk, t.i)
    reg = _natcrs_iregn(s); forst = _natcrs_intfor(s)
    kod = Int(stand_kodfor(s)); idist = s.variant isa Southern ? kod % 100 : 1
    fia = c.fia_nvb; eqc = fia ? String(c.fvb.nvbeq[sp]) : invref_voleq(s, sp); eqb = _invref_bf_voleq(s, sp)
    if _lv_applies(s)                                                      # no equation number where VOLUME / BFVOLUME ask for an old method
        lv_veqnnc_blank(s, sp) && (eqc = ""); lv_veqnnb_blank(s, sp) && (eqb = "")
    end
    fc = nvel_formclass(s, sp, d)
    tr = s.trees; fcode = _fiavbc_fia(s, sp); wdl = fia && fcode in _FIAVBC_WOODLAND; k = t.k; cr = cull = 0f0; dc = pv = 0; fcb = fc
    if fia
        k > 0 && (cr = Float32(tr.crown_pct[k]); cull = tr.cull[k]; dc = t.live ? 0 : Int(tr.decay_code[k]))
        if wdl                                                                                       # fvsvol.f:120-136
            fc = k > 0 ? Int(tr.woodland_stems[k]) : 0; st = Int(s.plot.state)
            reg = st == 4 ? 3 : st == 16 || st == 32 ? 4 : st == 6 ? 5 : st == 41 || st == 53 ? 6 : reg
        end
    end
    rptl(s, " INTFOR, IREGN= ", forst, reg)
    east = reg == 8 || reg == 9; saw = d >= c.sp_scf_dbhmin[sp]
    stump = c.sp_stump_ht[sp]; top = c.sp_top_diam[sp]; prod = "02"
    if (east || fia) && saw
        stump = c.sp_scf_stump[sp]; top = c.sp_scf_topd[sp]; prod = "01"
    end
    bf1 = east && d >= c.sp_bf_dbhmin[sp] && eqb == eqc && c.sp_bf_dbhmin[sp] == c.sp_scf_dbhmin[sp] &&
          c.sp_bf_stump[sp] == c.sp_scf_stump[sp] && c.sp_bf_topd[sp] == c.sp_scf_topd[sp]
    brk = (fia || startswith(eqc, "NVB")) && t.tkill && t.live ? Float32(t.itrnc) / 100f0 : 0f0
    fia && brk > 0f0 && (pv = _nvb_ecoprov(reg, forst, idist))
    ct = _dbg_ctype(c.cf_cruise_type)
    a = NvelArg(d, t.h, t.bark, c.sp_top_diam[sp], prod, bf1, (fia || east) && saw, reg, forst, idist, fc, t.live, brk, ct[1], cr, cull, dc, wdl, fcode, pv)
    o = _dbg_volinit_call(s, false, t, _dbg_eq11(eqc), a, top, stump, ct)
    h = o.h > 0f0 ? o.h : t.h
    v = copy(o.vol); ge = d >= c.sp_dbh_min[sp]
    t.i > 0 && reg == 8 && ge && prod == "01" && o.ht1 < 10f0 && (v[4] = 0f0; v[2] = 0f0)
    if !bf1 && d >= c.sp_bf_dbhmin[sp]
        # a merchandising routine lowered MTOPS to the sawlog top in the cubic call (mrules.f)
        mt = o.ierr == 0 && (startswith(eqc, "8") || startswith(eqc, "9") || startswith(eqc, "NVB")) ? min(c.sp_top_diam[sp], top) : c.sp_top_diam[sp]
        cb = _dbg_ctype(c.bf_cruise_type)
        b = NvelArg(d, h, t.bark, mt, "01", true, false, reg, forst, idist, fcb, t.live, brk, cb[1], cr, 0f0, 0, false, fcode, pv)
        q = _dbg_volinit_call(s, true, h == t.h ? t : VolTree(t.i, sp, d, h, t.tkill, t.bark, t.itrnc, t.live, t.ld, t.k), _dbg_eq11(eqb), b, c.sp_bf_topd[sp], c.sp_bf_stump[sp], cb)
        v[2] = q.vol[2]; v[10] = q.vol[10]
        q.h > 0f0 && (h = q.h)
        reg == 8 && q.ht1 < 10f0 && (v[4] = 0f0; v[2] = 0f0)
    end
    tcf = max(v[1], 0f0); mcf = ge ? max(v[4] + v[7], 0f0) : 0f0
    scf = (east || fia) && saw ? v[4] : 0f0
    bf = d < c.sp_bf_dbhmin[sp] ? 0f0 : max(c.sp_methb[sp] == 9 ? v[10] : v[2], 0f0)
    rptl(s, "  IN FVSVOL D, TVOL, MCF, SCF, BBFV = ", d, tcf, mcf, scf, bf)
    t.i > 0 && (dbg_statics(s)[:vol_ctk] = 1f0; dbg_statics(s)[:vol_btk] = 1f0)
    return (tcf, mcf, scf, bf, h)
end
# CTKFLG and BTKFLG are locals of VOLS that nobody sets before the first tree of a run; what live shows there is chance: false for most
# stands, true in CI, CTKFLG alone true in UT and TT (the stands tried). Then what the last volume routine left there.
_dbg_ctk(s) = get(dbg_statics(s), :vol_ctk, s.variant isa Union{CentralIdaho,Utah,Teton} ? 1f0 : 0f0) > 0f0
_dbg_btk(s) = get(dbg_statics(s), :vol_btk, s.variant isa CentralIdaho ? 1f0 : 0f0) > 0f0

# ---------------------------------------------------------------------------------------------------------------------
# VOLS
# ---------------------------------------------------------------------------------------------------------------------
const _VOLS_9000 = "(' IN VOLS, I=',I4,' TCF=',E15.6,' MCFV=',E15.6,/,'  WK5=',E15.6,' CFV=',E15.6,' SPCAC=',3(E15.6,',')/" *
                   "'  SPCCC=',3(E15.6,','),' ISPC=',I2,' DBH=',E11.2,' NORMAL HT=',E11.2)"
const _VOLS_9000M = "(' IN VOLS, I=',I4,' VN=',E15.6,' WK1=',E15.6,' OMCCUR=',E15.6,' OBFCUR=',E15.6,/,'  WK5=',E15.6,' CFV=',E15.6," *
                    "' SPCAC=',3(E15.6,',')/'  SPCCC=',3(E15.6,','),' ISPC=',I2,' DBH=',E11.2,' NORMAL HT=',E11.2)"

"""
    dbg_vols!(s, wk5 = nothing)

The text of one CALL VOLS, after `compute_volumes!`. `wk5`: the accretion per record (`update_accmort_wk`), `nothing` for the inventory
call (LSTART).
"""
function dbg_vols!(s, wk5 = nothing)
    dbg_any(s) || return
    t = s.trees; c = s.control; v = s.variant; m = dbg_statics(s)
    D = dbg(s, "VOLS"); on = v isa Ontario; bc = v isa BritishColumbia; org = _lorgvols(s)
    ac = zeros(Float32, nspecies(v), 3); cc = zeros(Float32, nspecies(v), 3)
    vn = on ? get(_mrep(s).e, :onvn, t.cuft_vol) : t.cuft_vol
    for k in 1:(t.n + t.ndead)
        live = k <= t.n
        i = live ? k : t.n + t.ndead + 1 - (k - t.n)                       # pass 2: IREC2..MAXTRE
        it = live ? i : _dbg_maxtp1(v) - (i - t.n)
        p = t.tpa[i]; sp = Int(t.species[i])
        (sp < 1 || (live && p <= 0f0)) && continue
        d = t.dbh[i]; h = t.height[i]
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        bark = live && wk5 !== nothing && t.vol_bark[i] > 0f0 ? t.vol_bark[i] : variant_bratio(s, sp, d, h)
        rec = VolTree(it, sp, d, h, tkill, bark, Int(t.trunc[i]), Int(t.mort_code[i]) < 6, Int(t.mort_code[i]) < 6 ? "L" : "D", i)
        org && continue                                                    # written by compute_volumes_orgvols!
        D && rptl(s, " CUBIC SECTION, I,ISPC,METHC= ", it, sp, c.sp_methc[sp])
        board = d >= max(c.sp_bf_dbhmin[sp], 2f0) && d > max(c.sp_bf_topd[sp], 2f0)
        tcf = i <= length(vn) ? vn[i] : t.cuft_vol[i]
        if on
            tcf = dbg_on_volumes!(s, D, i, rec, board, tcf)
        elseif !bc
            lvc = _lv_applies(s) && lv_cubic_legacy(s, sp); lvb = _lv_applies(s) && lv_board_legacy(s, sp)
            q = lvc ? (dbg_cfvol!(s, rec); nothing) : dbg_natcrs!(s, rec)
            if q !== nothing; h = q[5]                                     # NVEL can change VOLS's H (_r8_reset_h)
            elseif !lvc; h = natcrs_h(s, sp, d, h); end
            D && board && rptl(s, " BOARD SECTION, I,ISPC,D,H,METHB= ", it, sp, d, h, c.sp_methb[sp])
            if board && !lvb && !(c.sp_methc[sp] in (6, 10))               # vols.f:371-385
                q = dbg_natcrs!(s, rec)
                q === nothing || (tcf = q[1])                              # the board call overwrites TCF
            elseif board && lvb
                m[:vol_btk] = 1f0                                          # BFVOL
            end
        else
            dbg_min!(s, rec)
        end
        w = wk5 === nothing || !live ? 0f0 : wk5[i]
        im = clamp(Int(t.mort_code[i]), 1, 3)
        if live
            wk5 === nothing || (ac[sp, im] += w)
            cc[sp, im] += (on ? tcf : t.cuft_vol[i]) * p
        end
        D || continue
        if bc
            c.sp_methc[sp] == 4 && continue
        else
            rptl(s, " IN VOLS, I= ", it, " DEFECT= ", t.defect[i])
        end
        if on || bc
            rpt(s, _VOLS_9000M, it, tcf, t.merch_cuft_vol[i], _dbg_cur7(s)..., w, t.cuft_vol[i], ac[sp, 1], ac[sp, 2], ac[sp, 3],
                cc[sp, 1], cc[sp, 2], cc[sp, 3], sp, d, h)
        else
            rpt(s, _VOLS_9000, it, tcf, t.merch_cuft_vol[i], w, t.cuft_vol[i], ac[sp, 1], ac[sp, 2], ac[sp, 3],
                cc[sp, 1], cc[sp, 2], cc[sp, 3], sp, d, h)
        end
    end
    (on || bc) && return _dbg_cur7!(s)
    for i in 1:10                                                          # the slots above ITRN keep what an earlier VOLS stored
        i <= t.n && (m[_VOL10[i]] = t.cuft_vol[i]; m[_VOL10[i+10]] = t.bdft_vol[i])
        D && rptl(s, " LEAVING VOLS, I,CFV,BFV= ", i, get(m, _VOL10[i], 0f0), get(m, _VOL10[i+10], 0f0))
    end
    return
end
# CFV(1:10) and BFV(1:10) above ITRN after TREDEL, which swaps a vacancy with the last record that stays (tremov.f:83-84, :137-138)
function dbg_vols_del!(s, thresh::Float32)
    dbg_any(s) || return
    t = s.trees; m = dbg_statics(s); n = t.n; k = count(i -> t.tpa[i] <= thresh, 1:n); k == 0 && return
    slot = collect(1:n); iv = 1; ir = n
    while true
        while iv <= n && t.tpa[iv] > thresh; iv += 1; end
        while ir >= 1 && t.tpa[ir] <= thresh; ir -= 1; end
        iv >= ir && break
        slot[iv], slot[ir] = slot[ir], slot[iv]; iv += 1; ir -= 1
    end
    e = _mrep(s).e; s.control.cycle == 0 || delete!(e, :dg_del)                                    # DG of the records deleted in cycle 1 is that of DO 220 (dgdriv.f), not yet FVSjl's
    s.control.cycle == 0 && !dbg_lstart(s) && s.variant isa Union{Southern,CentralStates,LakeStates,Northeast} &&
        merge!(get!(() -> Dict{Int,Float32}(), e, :dg_del)::Dict{Int,Float32}, Dict{Int,Float32}(i => eastern_do220_dg(s, slot[i]) for i in n-k+1:n))
    for i in n-k+1:min(n, 10); m[_VOL10[i]] = t.cuft_vol[slot[i]]; m[_VOL10[i+10]] = t.bdft_vol[slot[i]]; end
    return
end
const _VOL10 = Symbol[Symbol(p, i) for p in ("cfv", "bfv") for i in 1:10]

# OMCCUR(7), OBFCUR(7): the per-acre totals of the end of the cycle before (fvs.f:246-248, gradd.f:317-319). BC and ON keep the merchantable
# volume in WK1 and leave MCFV alone, so OMCCUR(7) is 0.
_dbg_cur7(s) = (0f0, get(dbg_statics(s), :obfcur7, 0f0))
_dbg_cur7!(s) = (dbg_statics(s)[:obfcur7] = _obfcur7(s))
function _obfcur7(s)::Float32
    t = s.trees; n = t.n; ind = zeros(Int32, n)
    n > 0 && rdpsrt!(n, t.dbh, ind, true)
    return pctile_total(n, ind, Float32[t.bdft_vol[i] * t.tpa[i] for i in 1:n])
end

# MIN (canada/bc/min.f:98-156), which CFVOL of BC calls for a tree of 4.5 ft and more. Its headings say metric, its numbers are FVS's units.
function dbg_min!(s, t::VolTree)
    (t.h >= 4.5f0 && dbg(s, "MIN")) || return
    c = s.control; sp = t.sp; age = stand_iage(s); sh = c.sp_stump_ht[sp]; td = c.sp_top_diam[sp]
    x = Float32(t.itrnc); x > 0f0 && (x = x / 100f0); x == 0f0 && (x = t.h)
    rpt(s, "(' Entering MIN')"); rpt(s, "(' Parameters:')")
    rpt(s, "(T8,'Input Species:',I10)", sp); rpt(s, "(T8,'Age:          ',I10)", age); rpt(s, "(T8,'FIZ:          ',I10)", 2)
    rpt(s, "(T8,'DBH (cm):     ',F10.4)", t.d); rpt(s, "(T8,'Height (m):   ',F10.4)", t.h); rpt(s, "(T8,'Stump Ht (m): ',F10.4)", sh)
    rpt(s, "(T8,'Top Diam (cm):',F10.4)", td); rpt(s, "(T8,'Trunc Ht (m): ',F10.4)", x)
    im = sp == 7 && age <= 80 ? 1 : age > 120 || sp == 7 ? 2 : 1
    rpt(s, "(' Calling LOG with:',/T5,'IS     = ',I10,'  MATURE  = ',I10,/T5,'FIZ    = ',I10,'  DBHMET  = ',F10.5,/T5,'HT     = ',F10.5,'  STUMPHT = '," *
           "F10.5,/T5,'TDMET  = ',F10.5,'  LOGLEN  = ',F10.5,/T5,'HTRUNC = ',F10.5)", Int(BC_SPTR[sp]), im, 2, t.d * BC_INtoCM, t.h * BC_FTtoM,
        sh * BC_FTtoM, td * BC_INtoCM, 3f0, x * BC_FTtoM)
    rpt(s, "(' Called LOG...')"); rpt(s, "(' Leaving MIN')")
end

# ENTRY OCFVOL (fvsvol.f:530-590). In VOLS method 8 has become 6 at the keyword, so its only caller is FMSVOL.
function _dbg_ocfvol!(s, t::VolTree, ctk::Bool)
    dbg(s, "FVSVOL") || return
    sp = t.sp
    rpt(s, "(' ENTERING FVSVOL-OCFVOL CYCLE,IFOR =',I5,I4)", dbg_icyc(s), _dbg_ifor(s))
    rptl(s, "  ARGUMENTS: VN,VM," * " "^22 * "ISPC,D,H,TKILL,BARK,ITRNC,VMAX,LCONE,CTKFLG,IT")
    rptl(s, "  OCFVOL IN:  ", 0f0, 0f0, sp, t.d, t.h, t.tkill, t.bark, t.itrnc, 0f0, false, ctk, t.i)    # VN, VM, VMAX: not set by FMSVOL
    if _lv_r9(s.variant)
        q = r9_natcrs_cuft(s, sp, t.d, t.h); r = (q[1], q[2], q[1] > 0f0)
    else
        r = something(fmsvol_legacy(s, sp, t.d, t.h), (0f0, 0f0, false))
    end
    vn, vm, k = r
    rptl(s, "  OCFVOL OUT: ", vn, vm, sp, t.d, t.h, t.tkill, t.bark, t.itrnc, vn, false, k, t.i)
end

"""
    dbg_fmsvol!(s, sp, d, h, xht = nothing; dead = true)

The text of the volume routine FMSVOL / FMSVL2 calls (fire/base/fmsvol.f:132-141) for a dead or live tree of the fire model; `xht` = height
the bole ends at, `nothing` for a whole tree; `dead`: LIVEDEAD, which counts under FIAVBC only. To be called ahead of FMSVOL's own line.
"""
function dbg_fmsvol!(s, sp::Int, d::Float32, h::Float32, xht::Union{Nothing,Float32} = nothing; dead::Bool = true)
    v = s.variant; f = s.control.fia_nvb; m = s.control.sp_methc[sp]
    k = xht !== nothing; it = m == 6 || m == 10 ? -1 : 0
    t = VolTree(it, sp, d, h, k, variant_bratio(s, sp, d, h), unsafe_trunc(Int, (k ? xht : h) * 100f0), !(f && dead), f ? (dead ? "D" : "L") : " ", 0)
    v isa BritishColumbia && return dbg_min!(s, t)
    v isa Ontario && return _dbg_on_fmsvol!(s, t, m)
    it == -1 ? dbg_natcrs!(s, t; ctk = k, btk = false) : m == 5 || m == 8 ? _dbg_ocfvol!(s, t, k) : dbg_cfvol!(s, t)
    return
end

# ---------------------------------------------------------------------------------------------------------------------
# ORGVOLS (organon/vols.f:195-292): called from `compute_volumes_orgvols!`, record by record.
# ---------------------------------------------------------------------------------------------------------------------
function dbg_volcal!(s, i::Int, spp::Integer, tcftd::Float32, d::Float32, h::Float32, fcr::Float32)
    c = s.control
    rptl(s, " CALLING VOLCAL SPP= ", spp)
    rptl(s, " CALLING VOLCAL TCFTD,CFSH,LOGTD,LOGTA,", "   LOGSH,LOGLL,LOGML= ", tcftd, c.org_cfsh, c.org_logtd, c.org_logta, c.org_logsh, c.org_logll, c.org_logml)
    rptl(s, " I,D,H,FCR= ", i, d, h, fcr)
end

"After VOLCAL: its error and warning flags (EDIT_VOL, orgvol.f:51-157) and the volumes."
function dbg_volcal_flags!(s, i::Int, vers0::Int, spp::Integer, d::Float32, h::Float32, cr::Float32, bbfv::Float32)
    c = s.control; ic = dbg_icyc(s); vers = 1 <= vers0 <= 4 ? vers0 : 1; m = dbg_statics(s)
    ve = (c.org_cfsh > 4.5f0, c.org_logml > c.org_logll, 0f0 < c.org_logtd < 1f0, c.org_logsh > 4.5f0, 0f0 < c.org_logta < 1f0)
    te = (orgv_spgroup(vers, spp) < 0, d <= 0.09f0, h <= 4.5f0, cr < 0f0 || cr > 1f0)
    if any(ve) || any(te)
        rpt(s, "(' CALLING ORGANON.DLL::VOLCAL::BETA, CYCLE=',I2,' ORGVOL_IERROR=',I2)", ic, 1)
        for z in 1:5; ve[z] && rpt(s, "(' CALLING ORGANON DLL::VOLCAL::BETA, CYCLE=',I2,' IDX=',I2,' VERROR=',I2,' VWARNING=',I2)", ic, i, 1, 0); end
        any(ve) || for z in 1:4; te[z] && rpt(s, "(' CALLING ORGANON DLL::VOLCAL::BETA, CYCLE=',I2,' IDX=',I2,' TERROR=',I2)", ic, i, 1); end
    else
        b0 = spp == 202 ? 19.04942539f0 : spp == 263 ? (vers >= 2 ? 19.04942539f0 : get(m, :edit_b0, 0f0)) : spp in (17, 15) ? 16.26279948f0 :
             spp == 122 ? 17.11482201f0 : spp == 117 ? 14.29011403f0 : 15.80319194f0
        m[:edit_b0] = b0
        h > 4.5f0 + b0 * d / (1f0 - -0.04484724f0 * d) &&
            rpt(s, "(' CALLING ORGANON DLL::VOLCAL::BETA, CYCLE=',I2,' IDX=',I2,' TWARNING=',I2)", ic, i, 1)
    end
    rptl(s, " IN VOLS AFTER VOLCAL I,VM,BBFV= ", i, 0f0, bbfv)                              # VM is not set under ORGVOLS
end

# ---------------------------------------------------------------------------------------------------------------------
# CFVOL (ls/cfvol.f, the file CS, LS, NE, ON and SN link) and NBOLT; the other CFVOL files write no trace.
# ---------------------------------------------------------------------------------------------------------------------
const _NBOLT = let d = Dict{String,Vector{NTuple{6,Float32}}}()
    for l in Iterators.drop(eachline(joinpath(@__DIR__, "..", "..", "data", "nbolt_coef.csv")), 1)
        f = split(l, ','); push!(get!(() -> NTuple{6,Float32}[], d, String(f[1])), ntuple(k -> parse(Float32, f[k + 2]), 6))
    end
    d
end

"NBOLT (<v>/nbolt.f): the numbers of 8-ft bolts to the sawtimber and the pulpwood top, with the text of its caller's DEBUG."
function dbg_nbolt!(s, sp::Int, h::Float32, d::Float32, topdob::Float32, bftdob::Float32)
    c = s.control; v = s.variant; sn = v isa Southern
    b = v isa Ontario ? _ON_NBOLT[sp] : _NBOLT[sn ? (stand_kodfor(s) < 900 ? "sn" : "sn9") : lowercase(variant_code(v))][sp]
    rpt(s, "(' ENTERING NBOLT ')")
    d < c.sp_dbh_min[sp] && return (0, 0)
    si = s.plot.sp_site_index[sp]; ba = s.plot.basal_area; k = sn ? "C" : "B"
    est(f) = _dvee_estht(b, d, si, ba, f)
    coef = Any[]; for i in 1:6; push!(coef, " $k$i=", b[i]); end
    tail = (" D=", d, " H=", h, " SINDX=", si, " TOP/D=", topdob / d, " BA=", ba, " TOPDOB=", topdob)
    tht = est(0f0)
    rptl(s, " ESTTHT=", tht, " ISPC=", sp, coef..., tail...)
    cht = est(min(topdob / d, 1f0))
    rptl(s, " ESTCHT=", cht, " ISPC=", sp, coef..., tail...)
    n2 = Int(unsafe_trunc(Int32, cht * (h / tht) / 8.333333f0))
    rptl(s, " No. PULPWOOD BOLTS (IHT2)= ", n2)
    d < c.sp_bf_dbhmin[sp] && return (0, n2)
    sht = est(min(bftdob / d, 1f0))
    rptl(s, coef..., " ISPC=", sp, " BA=", ba, " SINDX=", si, " BFT/D=", bftdob / d, " D=", d, " H=", h, " ESTSHT=", sht)
    n1 = Int(unsafe_trunc(Int32, sht * (h / tht) / 8.333333f0))
    rptl(s, " No. SAWWOOD BOLTS (IHT1)= ", n1)
    return (n1, n2)
end

function dbg_cfvol!(s, t::VolTree)
    v = s.variant
    c = s.control; sp = t.sp; d = t.d; h = t.h
    if !(_lv_r9(v) || v isa Southern || v isa Ontario)                                       # ie/cfvol.f, kt/cfvol.f have no trace
        dbg_statics(s)[:vol_ctk] = cfvol_legacy(s, sp, d, h, t.bark)[3] ? 1f0 : 0f0
        return
    end
    q = v isa Ontario ? on_cfvol(s, sp, d, h, t.bark) : nothing                               # CUBRDS is zero in the other four
    vn, vm, vx = q === nothing ? (0f0, 0f0, 0f0) : (q.vn, q.vm, q.vmax)
    dbg_statics(s)[:vol_ctk] = vn > 0f0 ? 1f0 : 0f0
    dbg(s, "CFVOL") || return
    rptl(s, "IN CFVOL, ICYC= ", dbg_icyc(s))
    top = c.sp_top_diam[sp] / t.bark; bft = c.sp_bf_topd[sp] / t.bark
    rptl(s, " TOPDOB= ", top, " BFTDOB=", bft, " BRATIO=", t.bark)
    n1, n2 = dbg_nbolt!(s, sp, h, d, top, bft)
    rptl(s, " D,DBHMIN,BFMIND,IHT1,IHT2,HM1,HM2= ", d, c.sp_dbh_min[sp], c.sp_bf_dbhmin[sp], n1, n2, Float32(n1) * 8.333333f0, Float32(n2) * 8.333333f0)
    rptl(s, " TOTCU=", vn, " SAWCU=", vm)
    rptl(s, " RETURNING VN,VMAX,VM,CTKFLG,BTKFLG= ", vn, vx, vm, vn > 0f0, vm > 0f0)
    return
end

# ---------------------------------------------------------------------------------------------------------------------
# Ontario: VARVOL (canada/on/varvol.f), GVRVOL (ls/gvrvol.f, name VARVOL), VOLONT (canada/on/volont.f)
# ---------------------------------------------------------------------------------------------------------------------
"HONER, or ZAKVOL - ZAKHT - ZAKVOL. `o` = 'O' in OBFVOL, whose names are OVN and OVM."
function _dbg_on_kernel!(s, V::Bool, L::Bool, t::VolTree, imc::Integer, o::String)
    c = s.control; sp = t.sp; d = t.d; h = t.h; td = c.sp_top_diam[sp]; st = c.sp_stump_ht[sp]
    if ON_IS_ZAK[sp]
        L && rptl(s, "IN VOLONT, ZAKVOL")
        V && rptl(s, "SPEC=", sp, " IT=", t.i, " $(o)VN=", on_zakvol(sp, d, h, h, t.bark, true, st), " IMC=", imc, " D=", d,
                  " SI=", s.plot.sp_site_index[sp], " $(o)VM=", 0.0001f0)
        L || return
        rptl(s, "IN VOLONT, ZAKHT")
        on_zakht(sp, d, h, t.bark, td) > 0f0 && rptl(s, "IN VOLONT, ZAKVOL")
    elseif L
        a, b = on_honer(sp, d, h, td, st)
        rptl(s, "IN VOLONT, HONER"); rptl(s, " TOTCU=", a, " SAWCU=", b); rptl(s, " RETURNING VN,VMAX,VM= ", a, a, b)
    end
end

# ENTRY NATCRS (varvol.f:56-300)
function _dbg_on_natcrs!(s, t::VolTree)
    c = s.control; sp = t.sp; d = t.d; h = t.h; topd = c.sp_top_diam[sp]; btop = c.sp_bf_topd[sp]
    qc = _dbg_eq11(on_voleq(s, sp, false)); qb = _dbg_eq11(on_voleq(s, sp, true))
    rptl(s, "IN VARVOL, ICYC= ", dbg_icyc(s))
    lo = d < c.sp_dbh_min[sp]; nobf = d < c.sp_bf_dbhmin[sp]
    call(q, prod, bf, spf) = (o = NvelOut(0f0, prod == "01" ? btop : topd);
        a = NvelArg(d, h, t.bark, topd, prod, bf, spf, 9, 0, 1, 0, t.live, 0f0, 'F', 0f0, 0f0, 0, false, 0, 0);
        startswith(q, "9") || startswith(q, "8") ? _nv_r9clark!(o, String(rstrip(q)), a) : (o.ierr = 1);
        o.vol[1] = o.vol[15] = 0f0; o)                                    # CUTFLG 0: no total volume (r9clark.f:218)
    e = 0; tot = 0f0; saw = 0f0; bf = 0f0
    if !lo && nobf
        rptl(s, " IT,CASE 2 PWVOL VEQNNC,D,H= ", t.i, qc, d, h)
        o = call(qc, "02", false, false); e = o.ierr
        rptl(s, " AFTER CASE 2 PWVOL IERR,VOL=", e, o.vol); tot = o.vol[4]
    elseif !lo
        rptl(s, " IT,CASE 3 SBVOL VEQNNC(ISPC),H,D,", t.i, qc, h, d)
        o = call(qc, "01", true, true); e = o.ierr; bf = o.vol[2]; saw = o.vol[4]; tot = saw + o.vol[7]
        rptl(s, " AFTER CASE 3(CALL 2)TCVOL IERR,VOL= ", e, o.vol)
        if qb != qc
            rptl(s, " IT,CASE 3 SBVOL VEQNNB(ISPC),H,D,", "FORST= ", t.i, qb, h, d)
            o = call(qb, "01", true, true); e = o.ierr; bf = o.vol[2]
            rptl(s, " AFTER CASE 3 (CALL 2)TCVOL IERR,", "VOL= ", e, o.vol)
        end
        rptl(s, " IT,AFTER CASE 3 TCVOL IERR,VOL= ", e, o.vol)
    elseif !nobf
        rptl(s, " IT,CASE 5 R9VOL VEQNNC(ISPC),D= ", qc, d)
        o = call(qc, "01", true, false); e = o.ierr; saw = o.vol[4]; bf = o.vol[2]
        rptl(s, " AFTER CASE 5 (CALL 1)R9VOL IERR,VOL=", e, o.vol)
        if qb != qc
            rptl(s, " IT,CASE 5 R9VOL VEQNNB(ISPC),D= ", t.i, qb, d)
            o = call(qb, "01", true, false); e = o.ierr; bf = o.vol[2]
            rptl(s, " AFTER CASE 5 (CALL 2)R9VOL IERR,VOL=", e, o.vol)
        end
    end
    rptl(s, " TOTCU=", tot, " SAWCU=", saw, " SAWBF=", bf)
    rptl(s, " RETURNING VN,VMAX,VM,BBFV,IERR= ", max(tot, 0f0), tot, max(saw, 0f0), max(bf, 0f0), e)
end

# GVRVOL (ls/gvrvol.f): R9VOL on NBOLT's bolts
function _dbg_gvrvol!(s, t::VolTree)
    c = s.control; sp = t.sp; d = t.d; h = t.h; top = c.sp_top_diam[sp] / t.bark; bft = c.sp_bf_topd[sp] / t.bark
    qc = _dbg_eq11(on_voleq(s, sp, false)); qb = _dbg_eq11(on_voleq(s, sp, true))
    rptl(s, "IN GVRVOL -, ICYC= ", dbg_icyc(s))
    rptl(s, " TOPDOB= ", top, " BFTDOB=", bft, " BRATIO=", t.bark)
    n1, n2 = dbg_nbolt!(s, sp, h, d, top, bft)
    rptl(s, " AFTER NBOLT BOLT1,BOLT2= ", Float32(n1), Float32(n2))
    rptl(s, " ISPC,D,DBHMIN,BFMIND,IHT1,IHT2= ", sp, d, c.sp_dbh_min[sp], c.sp_bf_dbhmin[sp], n1, n2)
    kod = Int(stand_kodfor(s)); fo = kod - 900; ifor = _r9_iforst(s.plot.user_forest_code)
    vol = zeros(Float32, 15)
    function call(q, p01, spf, b)
        tab, spp = _r9_veq(q); isempty(strip(q)) && return fill!(vol, 0f0)
        r = r9vol_dvee(spp, tab, ifor, d, h, p01, c.sp_bf_topd[sp]; bfpflg = true, spflg = spf, bolts = b, dvest = false)
        fill!(vol, 0f0); vol[1] = r[1]; vol[2] = r[2]; vol[4] = r[3]; vol[7] = r[4]; vol[10] = r[5]; vol[14] = 0.001f0       # r9vol.f:37
        return vol
    end
    f1 = Float32(n1); f2 = Float32(n2); tot = 0f0; saw = 0f0; bf = 0f0
    if !(d < c.sp_dbh_min[sp] || n2 <= 0)
        if d < c.sp_bf_dbhmin[sp] || n1 <= 0
            rptl(s, " CASE 2 PWVOL VEQNNC,BOLT2,D,H,FORST= ", qc, f2, d, h, fo)
            tot = call(qc, false, true, (f2, f2))[4]
            rptl(s, " AFTER CASE 2 PWVOL VOL= ", vol)
        else
            rptl(s, " CASE 3 SBVOL VEQNNC,H,BOLT1,BOLT2,D,", "FORST= ", qc, h, f1, f2, d, lpad(fo < 0 ? "**" : string(fo), 2, '0'))
            call(qc, true, true, (f1, f2)); bf = vol[2]; saw = vol[4]; tot = saw + vol[7]
            rptl(s, " AFTER CASE 3 TCVOL VOL= ", vol)
            if qb != qc
                bf = call(qb, true, true, (f1, f2))[2]
                rptl(s, " AFTER CASE 3 (CALL 2)TCVOL VOL= ", vol)
            end
            rptl(s, " AFTER CASE 3 TCVOL VOL= ", vol)
        end
    elseif d >= c.sp_bf_dbhmin[sp]
        rptl(s, " CASE 5 R9VOL VEQNNC,BOLT1,D,FORST= ", qc, f2, d, fo)
        call(qc, true, false, (f1, 0f0)); saw = vol[4]; bf = vol[2]
        rptl(s, " AFTER CASE 5 R9VOL VOL= ", vol)
        if qb != qc
            bf = call(qb, true, false, (f1, 0f0))[2]
            rptl(s, " AFTER CASE 5 (CALL 2) R9VOL VOL= ", vol)
        end
    end
    rptl(s, " TOTCU=", tot, " SAWCU=", saw, " SAWBF=", bf)
    rptl(s, " RETURNING VN,VMAX,VM,BBFV= ", tot, tot, saw, bf)
end

"The volume call of FMSVOL in Ontario (fire/base/fmsvol.f:132-141): record 0, whose IMC is `ocfvol_imc0`."
function _dbg_on_fmsvol!(s, t::VolTree, m)
    V = dbg(s, "VARVOL")
    (m == 6 || m == 10) && return (V && _dbg_on_natcrs!(s, t); nothing)
    m == 5 || m == 8 || return (dbg_cfvol!(s, t); nothing)
    V && rptl(s, "IN VARVOL, OCFVOL")
    m == 5 ? (V && _dbg_gvrvol!(s, t)) : t.d < s.control.sp_dbh_min[t.sp] || _dbg_on_kernel!(s, V, dbg(s, "VOLONT"), t, ocfvol_imc0(s), "")
    return
end

"The volume calls of canada/on/vols.f for one tree. Returns the VN that the closing line prints."
function dbg_on_volumes!(s, D::Bool, i::Int, t::VolTree, board::Bool, vn::Float32)::Float32
    c = s.control; sp = t.sp; V = dbg(s, "VARVOL"); L = dbg(s, "VOLONT"); m = c.sp_methc[sp]; b = c.sp_methb[sp]
    imc = Int(s.trees.mort_code[i]); lo = t.d < c.sp_dbh_min[sp]
    if m == 6
        V && _dbg_on_natcrs!(s, t)
    elseif m == 5 || m == 8
        V && rptl(s, "IN VARVOL, OCFVOL")
        m == 5 ? (V && _dbg_gvrvol!(s, t)) : lo || _dbg_on_kernel!(s, V, L, t, imc, "")
    else
        dbg_cfvol!(s, t)
    end
    board || return vn
    D && rptl(s, " BOARD SECTION, I,ISPC,D,H,METHB= ", t.i, sp, t.d, t.h, b)
    if b == 6 || b == 9
        m == 6 && return vn
        V && _dbg_on_natcrs!(s, t)
        return on_natcrs(s, sp, t.d, t.h).vn
    elseif b == 8
        V && rptl(s, "IN OBFVOL ISPC,SI,D,TOPD =", sp, s.plot.sp_site_index[sp], t.d, c.sp_top_diam[sp])
        (imc > 3 || lo) || _dbg_on_kernel!(s, V, L, t, imc, "O")
        L && rptl(s, "IN VOLONT, MOWRASKI")
    end
    return vn
end
