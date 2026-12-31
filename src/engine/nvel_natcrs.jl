# =============================================================================
# nvel_natcrs.jl — vvolume/fvsvol.f NATCRS written once over the ported NVEL kernels, for the records whose BFVOLUME /
# VOLUME / VOLEQNUM settings take them off the variant's default path.
#
# The variant kernels (compute_volumes_<v>!) run NATCRS on VEQNNC = VEQNNB = the variant's VOLEQDEF equation with
# METHB = 6 (BBFV = TVOL(2), Scribner). `natcrs_west!` runs AFTER them and re-volumes only the species that are flagged:
#   METHB = 9        BBFV = TVOL(10), International 1/4" (fvsvol.f:514-518);
#   VOLEQNUM         VEQNNC and/or VEQNNB = the user's equation numbers (initre.f:4890-5413).
# Every NVEL routine that buckets logs adds INTL14(LOGDIA(I+1,1), LOGLEN(I)) to VOL(10) next to VOL(2); the ported board
# kernels do the same through the optional `intl` accumulator. What leaves VOL(10) = 0 (so a METHB-9 tree has no board
# feet at all): R1KEMP, R1ALLENB/C, R4D2H, R2OLDV's woodlands, R3D2HV 300DVEW122 and its woodlands, R5HARV below 11" and
# juniper, R10VOL's small trees (FSTGRO/SECGRO). METHB does not touch HT2TD, BFMAX or the ECON per-log volumes
# (LOGVOL(1,·) stays Scribner).
# The eastern kernels (R8 Clark, R9 Clark/Gevorkiantz) read METHB inline.
# =============================================================================

# INTL14 (volume/NVEL/scrib.f:196-250): International 1/4" of one log, 4-ft segments with 1/2" taper per segment.
function nvel_intl14(dib::Float32, len::Float32)::Float32
    dib < 4f0 && return 0f0
    logseg = trunc(Int, len / 4f0)
    ff = len / 4f0 - Float32(logseg)
    lv = 0f0
    for j in 1:logseg
        sd = dib + Float32(logseg - j) / 2f0
        lv += (0.22f0 * (sd * sd) - 0.71f0 * sd) * 0.905f0
    end
    ff > 0f0 && (lv += ff * (0.22f0 * (dib * dib) - 0.71f0 * dib) * 0.905f0)
    lv < 7.5f0 && return 5f0
    r = trunc(Int, lv / 10f0)
    jjj = trunc(Int, ((lv / 10f0) - Float32(r)) * 100f0)
    return Float32(jjj < 25 ? r * 10 : jjj >= 75 ? (r + 1) * 10 : r * 10 + 5)
end

# VOL(10) accumulator of a board kernel (`intl = nothing` ⇒ the call does not want it).
@inline intl_add!(::Nothing, dib, len) = nothing
@inline intl_add!(r::Base.RefValue{Float32}, dib, len) = (r[] += nvel_intl14(Float32(dib), Float32(len)); nothing)

# FORMCL's form class for a Region-6 Behre / BLM equation (<v>/formcl.f; base/formcl.f FC = FRMCLS, grinit default 80).
function nvel_formclass(s::StandState, sp::Int, d::Float32)::Int
    v = s.variant; ifor = Int(s.plot.forest_idx); f = s.control.sp_form_class[sp]
    v isa WestCascades       && return wc_formcl(sp, ifor, d; frmcls = f)
    v isa PacificNorthwest   && return pn_formcl(sp, ifor, d; frmcls = f)
    v isa EastCascades       && return ec_formcl(sp, ifor, d; frmcls = f)
    v isa SouthCentralOregon && return so_formcl(sp, ifor, d; frmcls = f)
    v isa CentralCalifornia  && return ca_formcl(sp, ifor, d; frmcls = f)
    v isa InlandEmpire       && return ie_formcl(sp, ifor, d; frmcls = f)
    v isa BlueMountains      && return bm_formcl(sp, bm_kodfor_remap(Int(s.plot.user_forest_code)) % 100, d; frmcls = f)
    if v isa OregonCoast
        return r6_voleq_oc_op(s, sp) === nothing && ifor > 7 ? oc_formcl(sp, ifor; frmcls = f) : ca_formcl(sp, ifor, d; frmcls = f)
    elseif v isa Olympic
        return r6_voleq_oc_op(s, sp) === nothing && ifor > 3 ? op_formcl(sp, ifor; frmcls = f) : pn_formcl(sp, ifor, d; frmcls = f)
    elseif v isa Klamath && !(f > 0f0)
        ifor == 4 && return nc_siskfc(sp, d; frmcls = f)
        ifor == 7 && return trunc(Int, NC_BLM712_FC[sp])
    end
    f > 0f0 && return frmcls_ifix(f)
    v isa EasternMontana && return 0                           # em/grinit.f:103; NVEL then picks its own (nvel_behre_fc)
    return v isa SoutheastAlaska ? 32 : 80                     # ak/grinit.f:96
end
# R6VOL's form class (r6vol.f:61-69): GETFCLASS on FORST (fvsvol.f:89-95's INTFOR) when FORMCL gave none.
function nvel_behre_fc(s::StandState, sp::Int, eq::AbstractString, d::Float32)::Int
    fc = nvel_formclass(s, sp, d)
    fc > 0 && return fc
    k = stand_kodfor(s)
    return nvel_getfclass(eq, k > 10000 ? k ÷ 100 - (k ÷ 10000) * 100 : k % 100, d)
end

# mrules.f COR / OPT of the profile models: REGN 6/7 against REGN 1-5 (their MINLEN / MERCHL differ in region 3 only).
@inline _west_logrule(reg::Int) = reg == 6 || reg == 7 ? ('N', 23) : ('Y', 22)

# The merch call standards of one NATCRS VOLINIT call (fvsvol.f:164-167 cubic, :371-373 board).
struct NvelCall
    board::Bool
    top::Float32        # MTOPP: TOPD (cubic) / BFTOPD (board)
    mtops::Float32      # MTOPS: TOPD in both calls
    stump::Float32      # STMP / BFSTMP
    live::Bool          # LIVEDEAD = 'L'
    brkht::Float32      # BRKHT ('NVB' equations only)
end

# An equation of NVBEQDEF's (or VOLEQNUM's) form: an NSVB number, or a woodland species' Chojnacky / DVE one.
@inline nvbeq_form(eq::AbstractString) = length(eq) >= 10 &&
    (startswith(eq, "NVB") || SubString(eq, 4, 6) == "CHO" || SubString(eq, 4, 7) == "DVEW")

"""
    nvbeq_cf(s, sp, eq, d, h, prod, mtopp, mtops, stump, live, brkht; logs) -> (VOL(1), VOL(4), VOL(7), HT1PRD, HT2PRD)

NATCRS's cubic call (fvsvol.f:289-296) of a VEQNNC from NVBEQDEF without FIAVBC: PCULL = PDECAY = 0, IFC = FORMCL's class
and CTYPE = CFCTYPE ('F', which turns the inside-bark tops into outside-bark ones, nsvb.f:325-331).
"""
function nvbeq_cf(s::StandState, sp::Int, eq::AbstractString, d::Float32, h::Float32, prod::AbstractString,
                  mtopp::Float32, mtops::Float32, stump::Float32, live::Bool, brkht::Float32; logs = nothing)
    z = (0f0, 0f0, 0f0, 0f0, 0f0)
    reg = _natcrs_iregn(s)
    if startswith(eq, "NVB")
        (h < 1f0 && brkht < 1f0) && return z                          # volinit.f:780 the Jenkins branch: ERRFLAG 4
        return nvbc_fia!(zeros(Float32, 15), eq, reg, d, h, mtopp, mtops, stump, prod, brkht, live ? 'L' : 'D', 0f0, 0f0, 0,
                         _fiavbc_fia(s, sp); ctype = s.control.cf_cruise_type[1], logs = logs)
    end
    ok, v1, v4, v7 = _fiavbc_woodland_volinit(eq, reg, d, h, mtopp, prod, nvel_formclass(s, sp, d))
    return ok ? (v1, v4, v7, 0f0, 0f0) : z
end

"""
    nvel_volinit(s, sp, eq, d, h, bark, call, htb; logs) -> NvelVol

VOLINIT (volume/NVEL/volinit.f) for a western equation number: the family in VOLEQ(4:6) picks the kernel, the leading
characters the region table. `htb` is a 2-slot scratch buffer, `logs` the ECVOL per-log list of this call.
"""
function nvel_volinit(s::StandState, sp::Int, eq::AbstractString, d::Float32, h::Float32, bark::Float32,
                      call::NvelCall, htb::Vector{Float32}; logs = nothing)::NvelVol
    (d < 1f0 || length(eq) < 10) && return _NVEL_ZERO         # volinit.f:168 (DBHOB < 1), :228-236 (blank VOLEQ)
    b = call.board; top = call.top; stp = call.stump
    lbf = b ? logs : nothing; lft = b ? nothing : logs
    intl = Ref(0f0)
    htb[1] = 0f0; htb[2] = 0f0
    k = b ? 2 : 1
    mdl = SubString(eq, 4, 6); c1 = eq[1]
    if !b && nvbeq_form(eq) && mdl != "DVE"
        v1, v4, v7, ht1, ht2 = nvbeq_cf(s, sp, eq, d, h, "02", top, call.mtops, stp, call.live, call.brkht; logs = logs)
        return NvelVol(v1, 0f0, v4, v7, 0f0, max(ht1, ht2))
    elseif startswith(eq, "NVB")
        v = cr_nvb_vol(eq, d, h; bark = bark, topd = call.mtops, stump = stp, bftopd = b ? top : call.mtops,
                       iregn = _natcrs_iregn(s), brkht = call.brkht, ht2td = htb, log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v[1], v[2], v[4], v[7], intl[], htb[k])
    elseif mdl == "FW2" && (c1 == 'F' || c1 == 'f')
        cor, opt = _west_logrule(_natcrs_iregn(s))
        v1, v4, v2 = wc_fw2_westside_vol(eq, d, h, bark; topd = top, bftopd = top, stump = stp, ht2td = htb, opt = opt,
                                         cor = cor, log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], htb[k])
    elseif mdl == "FW2" && c1 != 'A'
        reg = _natcrs_iregn(s); cor, opt = _west_logrule(reg)
        v = cr_fw2_vol(eq, d, h; bark = bark, topd = top, bftopd = top, stump = stp, iregn = reg, board_cor = cor,
                       merch_opt = opt, sf_hs = true, ht2td = htb, log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v[1], v[2], v[4], v[7], intl[], htb[k])
    elseif mdl == "MAT"                                              # R4VOL returns no HT1PRD
        v1, v4 = r4vol_volumes(eq, d, h, top, 0f0; logs = lft)
        v2 = b ? r4vol_board(eq, d, h, top, 0f0; logs = lbf, intl = intl) : 0f0
        return NvelVol(v1, v2, v4, 0f0, intl[], 0f0)
    elseif mdl == "WO2"
        cor, opt = _west_logrule(_natcrs_iregn(s))
        v1, v4, v2 = nc_wo2w_vol(eq, d, h; mtopp = top, bftop = top, stump = stp, bfstmp = stp, ht2td = htb, opt = opt, cor = cor,
                                 r7 = _natcrs_iregn(s) == 7, log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], htb[k])
    elseif mdl == "CZ2"                                              # Czaplewski two-point (r2tap.f) through PROFILE
        cor, opt = _west_logrule(_natcrs_iregn(s))
        v1, v4, v2 = nvel_cz2_vol(eq, d, h; mtopp = top, stump = stp, ht2td = htb, opt = opt, cor = cor, r7 = _natcrs_iregn(s) == 7,
                                  log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], htb[k])
    elseif mdl == "JB2"                                              # Byrne / Chojnacky (r1tap.f) through PROFILE
        k5 = stand_kodfor(s); fst = k5 > 10000 ? k5 ÷ 100 - (k5 ÷ 10000) * 100 : k5 % 100          # fvsvol.f:89-95 INTFOR
        v1, v2, v4, ht1 = nvel_jb2_vol(eq, _natcrs_iregn(s), Int(fst), d, h; board = b, mtopp = top, stump = stp,
                                       log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], ht1)
    elseif mdl == "CZ3"                                              # three-point: FVS passes UPSHT1 = 0 ⇒ ERRFLAG 9 (profile.f:239-242)
        return _NVEL_ZERO
    elseif mdl == "SN2"                                              # R12VOL (r12vol.f:38): FVS passes HT1PRD = 0 ⇒ ERRFLAG 4, no volume
        return _NVEL_ZERO
    elseif mdl == "TRF"                                              # PNWTARIF fills no log array and no HT1PRD
        return nvel_tarif(eq, d, h, top)
    elseif mdl == "BEH" && (c1 == 'B' || c1 == 'b')
        ht = Ref(0f0)
        v1, v2, v4 = blm_vol(eq, top, h, d, nvel_formclass(s, sp, d); bfpflg = b, cupflg = true, ht_out = ht,
                             log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], ht[])
    elseif mdl == "BEH"
        v1, v2, v4, ht1 = r6_behre_vol(d, h, bark, nvel_behre_fc(s, sp, eq, d), 0f0, lbf, lft; mtopp = top, intl = intl,
                                       zone = startswith(eq, "632") ? 2 : 1, pnwfix = startswith(eq, "628"))   # r6vol.f:74-81, :141-144
        return NvelVol(v1, v2, v4, 0f0, intl[], ht1)
    elseif eq == "A16CURW351"
        v1, v4, v2 = wc_cur_vol(d, h, bark; topd = top, bftopd = top, stump = stp, bfmind = 0f0, ht2td = htb,
                                log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], htb[k])
    elseif c1 == 'A' && (mdl == "FW2" || mdl == "F32" || mdl == "CUR" || mdl == "DEM")
        # bfmind Inf: the cubic call has BFPFLG 0 (R10VOLO's TAB16 has no entry below a 5" top, e.g. the cubic TOPD 4)
        m = (dbhmin = 0f0, topd = top, bfmind = b ? 0f0 : Inf32, bftopd = top, stump = stp, bfstump = stp)
        v1, v4, v2 = ak_eq_vol(s, sp, eq, d, h, m, bark; ht2td = htb, log_bf = lbf, log_ft3 = lft, intl = intl)
        return NvelVol(v1, v2, v4, 0f0, intl[], htb[k])
    elseif mdl == "DVE"
        return nvel_dve(eq, d, h; board = b, live = call.live, mtopp = top, bark = bark, fclass = nvel_formclass(s, sp, d))
    end
    error("no NVEL volume equation has the number $eq (species $sp; VOLEQNUM accepts none: nvel_voleq_valid.jl)")
end

"NATCRS's return values for one tree (fvsvol.f:326-531), before VOLS's top-kill trims."
struct NatcrsVol
    tcf::Float32
    mcf::Float32
    bbfv::Float32
    bfmax::Float32
    ht2cf::Float32      # HT2TD(IT,2)
    ht2bf::Float32      # HT2TD(IT,1)
end

function natcrs_west(s::StandState, sp::Int, eqc::AbstractString, eqb::AbstractString, d::Float32, h::Float32,
                     bark::Float32, live::Bool, brkht::Float32, htb::Vector{Float32}; lbf = nothing, lft = nothing)::NatcrsVol
    c = s.control; topd = c.sp_top_diam[sp]
    startswith(eqc, "NVB") || c.fia_nvb || (brkht = 0f0)                       # fvsvol.f:80-87 tests VOLEQ = VEQNNC, for both calls
    vc = nvel_volinit(s, sp, eqc, d, h, bark, NvelCall(false, topd, topd, c.sp_stump_ht[sp], live, brkht), htb; logs = lft)
    tcf = max(vc.v1, 0f0)
    merch = d >= c.sp_dbh_min[sp]
    mcf = merch ? max(vc.v4 + vc.v7, 0f0) : 0f0
    ht2cf = merch ? vc.ht1 : 0f0
    d >= c.sp_bf_dbhmin[sp] || return NatcrsVol(tcf, mcf, 0f0, tcf, ht2cf, 0f0)
    vb = nvel_volinit(s, sp, eqb, d, h, bark, NvelCall(true, c.sp_bf_topd[sp], bf_call_mtops(c, sp, d), c.sp_bf_stump[sp], live, brkht), htb;
                      logs = lbf)
    bbfv = max(c.sp_methb[sp] == 9 ? vb.v10 : vb.v2, 0f0)            # fvsvol.f:514-520
    return NatcrsVol(tcf, mcf, bbfv, vb.v1 == 0f0 ? tcf : vb.v1, ht2cf, vb.ht1)
end

# Is species `sp` off the variant kernel's default NATCRS path?
@inline natcrs_flagged(s::StandState, sp::Integer) = s.control.sp_methb[sp] == 9 ||
    !isempty(_voleqnum_ov(s.control.voleq_cf, sp)) || !isempty(_voleqnum_ov(s.control.voleq_bf, sp))

function natcrs_any(s::StandState)
    _lv_applies(s) || return false
    for sp in 1:nspecies(s.variant)
        natcrs_flagged(s, sp) && return true
    end
    return false
end

"""
    natcrs_west!(s)

Re-volume the flagged species' records through `natcrs_west`, then VOLS's own steps (ie/vols.f:184-196 CFTOPK, :361-365 board
gate, :390-392 BFTOPK). A legacy cubic or board method (legacy_vols_west!, run next) overwrites its half.
"""
function natcrs_west!(s::StandState, ecl)
    t = s.trees; c = s.control
    c.merch_init || init_merch_standards!(s)
    merch = west_merch(c); htb = zeros(Float32, 2)
    @inbounds for i in 1:(t.n + t.ndead)
        live = i <= t.n
        live && !(t.tpa[i] > 0f0) && continue                        # ie/vols.f:110
        sp = Int(t.species[i])
        (sp >= 1 && natcrs_flagged(s, sp)) || continue
        d = t.dbh[i]; h = t.height[i]
        d < 1f0 && continue                                          # the kernel's zeros stand
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        itrunc = Int(t.trunc[i])
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        bark = live && t.vol_bark[i] > 0f0 ? t.vol_bark[i] : variant_bratio(s, sp, d, h)
        eqc = c.fia_nvb ? String(c.fvb.nvbeq[sp]) : lv_veqnnc_blank(s, sp) ? "" : invref_voleq(s, sp)      # a legacy method leaves its equation blank
        eqb = lv_veqnnb_blank(s, sp) ? "" : _invref_bf_voleq(s, sp)
        nvb = startswith(eqc, "NVB")
        lbf, lft = econ_log_bufs(ecl)
        r = natcrs_west(s, sp, eqc, eqb, d, h, bark, live, tkill && live ? Float32(itrunc) / 100f0 : 0f0, htb;
                        lbf = lbf, lft = lft)
        tcf = r.tcf; mcf = r.mcf; vmax = r.tcf
        if tkill && vmax > 0f0
            lv_note!(s.scratch, i, r.bfmax, bark, h)                 # BFVOL's BFTOPK takes NATCRS's BFMAX
            nvb || ((tcf, mcf) = _west_cftopk(s, sp, merch, tcf, mcf, d, h, vmax, bark, itrunc))
        end
        bf = c.fvb.raw_bf || west_bf_ok(c, sp, d) ? r.bbfv : 0f0      # FIAVBC: the gate comes after its own cubic (_fiavbc_override!)
        tkill && bf > 0f0 && r.bfmax > 0f0 && (bf = bftopk(merch, sp, d, h, bf, r.bfmax, bark, itrunc))
        t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = mcf; t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = bf
        t.merch_top_cf[i] = r.ht2cf; t.merch_top_bf[i] = r.ht2bf
        econ_log_store!(ecl, i, bf, mcf, lbf, lft)
    end
    return s
end

# CFTOPK (ie/cftopk.f; kt/cftopk.f:52-58 with KTFCTR's merch ratio, without the MCF ≤ TCF clamp).
function _west_cftopk(s::StandState, sp::Int, merch, tcf::Float32, mcf::Float32, d::Float32, h::Float32, vmax::Float32,
                      bark::Float32, itrunc::Int)
    if s.variant isa Kootenai
        tc, mc = kt_cftopk(tcf, mcf, d, h, vmax, bark, itrunc, merch.stmp[sp], merch.topd[sp])
        if mcf > 0f0
            rcf = kt_ktfctr(sp, merch.topd[sp], d)
            rcf > 0f0 && (mc = rcf * tc)
        end
        return tc, mc
    end
    return cr_cftopk(tcf, mcf, d, h, vmax, bark, itrunc, merch.stmp[sp], merch.topd[sp])
end
