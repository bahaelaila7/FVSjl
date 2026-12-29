# =============================================================================
# restart_state.jl — a stand's record of the restart file (FvsCommon, restart_layout.jl) ⇄ the state of FVSjl at a stop point.
#
# `_RST_MAP` lists the variables both programs keep, by their Fortran names. What needs more than a copy is in the functions below, in pairs: one that
# writes the Fortran variables (`_w_…`) and one that reads them (`_r_…`). A variable FVSjl does not keep is computed when the file is written, or has the
# value a stand starts with (data/restart/init.txt, from the programs themselves).
# =============================================================================

# The parts of the state, by the letter the map uses.
function _rst_part(K::KeyRun, p::Char)
    s = K.s::StandState
    p == 'p' && return s.plot
    p == 'c' && return s.control
    p == 't' && return s.trees
    p == 'k' && return s.calib
    p == 'd' && return s.density
    p == 'e' && return s.estab
    p == 'h' && return s.estab.eshap
    p == 'x' && return s.control.ev_x
    p == 'o' && return _opcom(s)
    p == 'r' && return K.reader.kr
    error("restart map: part $p")
end

const _RST_MAP = let m = Tuple{Symbol,Char,Symbol}[]
    for (p, t) in (
        'p' => "IAGE stand_age  IASPEC aspect_deg  IFOR forest_idx  IGL geo_location  IPTINV points_inv  ISISP site_species  ISLOP slope_raw
                ITYPE habitat_input  KODFOR user_forest_code  MANAGD managed  NONSTK nonstockable  IPHREG physio_region  IMODTY model_type
                ISTDORG stand_origin  ICNTY county  ISTATE state  JSPINDEF sp_format_default  NSITET n_site_trees  SITETR site_trees
                ASPECT aspect  SLOPE slope  ELEV elevation  TLAT latitude  TLONG longitude  BAF baf  FPA fixed_plot_inv  BRK min_dbh_var_plot
                TFPA total_fixed_plot  GROSPC gross_space  PI pi  SAMWT sample_weight  SITEAR sp_site_index  SDIDEF sp_sdi_def
                STNDSI site_index  PMSDIL pct_sdimax_mort_lo  PMSDIU pct_sdimax_mort_hi  JSPIN sp_format  OLDTPA old_tpa  ORMSQD old_qmd  ATAVH at_avg_ht  ATBA at_ba",
        'c' => "ICL1 icl1  ICL2 icl2  ICL3 icl3  ICL4 icl4  ICL6 icl6  IDG growth_idg  IHTG growth_ihtg  IFINTH growth_ifinth  IPRINT es_iprint
                IRECRD irecrd  LSTKNT lstknt  NSTKNT nstknt  NCYC ncycle_eff  NCALHT cal_ncalht  FNMIN cal_fnmin  IY cycle_year  IORDER cut_pref
                METHC sp_methc  METHB sp_methb  MFLMSB msb_flag  QMDMSB msb_qmd  SLPMSB msb_slope  EFFMSB msb_eff  DLOMSB msb_dlo  DHIMSB msb_dhi
                LAUTON auto_thin  NOTRIP no_tripling  LBKDEN background_density  LBAMAX lbamax  LBSETS lbsets  LEAVESP leave_species  LSPRUT lsprut  LZEIDE zeide_sdi
                LFIANVB fia_nvb  LSTATS lstats  ALPHA stats_alpha  LCALC strclass_on  LDCOR2 dg_cor2_on  LHCOR2 htg_cor2_on  LRCOR2 regh_cor2_on
                AUTMAX auto_max  AUTMIN auto_min  AUTEFF auto_eff  BAMIN ba_min  BFMIN bf_min  CFMIN cf_min  SCFMIN scf_min  TCFMIN tcf_min
                EFF cut_eff  PBAWT thin_ba_wt  PCCFWT thin_ccf_wt  PTPAWT thin_tpa_wt  SPCLWT special_wt  TCWT total_wt
                BJPHI dg_bjphi  BJTHET dg_bjthet  DGSD dg_stddev_bound  DBHSTAGE dbh_stage  DBHZEIDE dbh_zeide  CCCOEF cc_coef  CCCOEF2 cc_coef2
                COR2 dg_cor2  HCOR2 htg_cor2  RCOR2 regh_cor2  SIZCAP sp_size_cap  FRMCLS sp_form_class  DBHMIN sp_dbh_min  TOPD sp_top_diam
                STMP sp_stump_ht  SCFMIND sp_scf_dbhmin  SCFTOPD sp_scf_topd  SCFSTMP sp_scf_stump  BFMIND sp_bf_dbhmin  BFTOPD sp_bf_topd
                BFSTMP sp_bf_stump  CFDEFT sp_cf_defect  BFDEFT sp_bf_defect  CFLA0 sp_cf_form0  CFLA1 sp_cf_form1  BFLA0 sp_bf_form0
                BFLA1 sp_bf_form1  IPLGEM svs_iplgem  IGRID svs_igrid  IMETRIC svs_imetric  IRPOLES svs_irpoles  IDPLOTS svs_idplots
                ICOLIDX svs_icolidx  JRAN dm_jran  DMRMIN dmrmin  ITHNPA ithnpa  ITHNPI ithnpi  ITHNPN ithnpn  LHTDRG ht_drag_sp  LDGCAL dg_calib_sp",
        't' => "DBH dbh  HT height  PROB tpa  ISP species  ICR crown_pct  IDTREE tree_id  DG diam_growth  HTG ht_growth  PCT crown_ratio
                CRWDTH crown_width  CFV cuft_vol  MCFV merch_cuft_vol  SCFV saw_cuft_vol  BFV bdft_vol  OLDRN old_random  OLDPCT old_crown_pct
                ABIRTH birth_age  WK1 wk1  PDBH prev_dbh  PHT prev_ht  ITRE plot_id  IMC mort_code  PTOCFV prev_cuft  PMRCFV prev_merch
                PSCFV prev_saw  PMRBFV prev_bdft  ZRAND zrand  KUTKOD cut_code  ISPECL special  DECAYCD decay_code  DEFECT defect  ITRUNC trunc
                NORMHT norm_ht  WDLDSTEM woodland_stems  PLTSIZ plot_size  CULL cull  IESTAT iestat  IMIST dmr  ABVGRD_BIO abvgrd_bio
                MERCH_BIO merch_bio  CUBSAW_BIO cubsaw_bio  FOLI_BIO foliage_bio  ABVGRD_CARB abvgrd_carb  MERCH_CARB merch_carb
                CUBSAW_CARB cubsaw_carb  FOLI_CARB foliage_carb  CARB_FRAC carbon_frac",
        'k' => "AA ht_dbh_aa  IABFLG ht_dbh_iabflg  ATTEN atten  DGCON dg_const  SIGMA sigma  VARDG vardg  VMLT vmlt  WCI dg_cor_goal
                COR dg_cor  HCOR htg_cor_small   SMCON sm_const  ISTAGF istagf",
        'd' => "SLPMRT mort_slope  CEPMRT mort_intercept  TPAMRT tpa_mort  PTBAA point_ba  PTBALT point_bal  PCCF point_ccf  PTPA point_tpa
                SDIAC sdiac  ATSDIX atsdix  BTSDIX btsdix  TPROB tprob",
        'e' => "IDSDAT idsdat  NTALLY ntally  LAUTAL lautal  LINGRW lingrw  THRES1 thres1  THRES2 thres2  STOADJ stoadj  MINREP minrep
                KDTOLD kdtold  INADV inadv  NSTORE es_nstore  PNN es_pnn  CONFID pasmax  ZMECH zmech  ZBURN zburn  XSTORE es_xstore  ESDRAW es_seed",
        'h' => "IPINFO ipinfo  NPTIDS nptids  IPTIDS iptids  PSLO pslo  PASP pasp  IPHAB iphab  IPHYS iphys  IPPREP ipprep",
        'o' => "ICYC cyc  IACT iact  IDATE idate  ISEQ iseq  IOPSRT iopsrt  IOPCYC iopcyc  IMGPTS imgpts  PARMS parms  IMGL imgl  IMPL impl
                ITOPRM itoprm  IEPT iept  ISEQDN iseqdn  IMG1 img1  IMG2 img2  LOPEVN lopevn  IEVA ieva  IEVT ievt  ILGNUM ilgnum",
        'r' => "ISTDAT istdat  IRECNT record_count")
        w = split(t)
        for i in 1:2:length(w); push!(m, (Symbol(w[i]), p, Symbol(w[i+1]))); end
    end
    m
end

_rst_cv(::Type{Float32}, x)::Float32 = x
_rst_cv(::Type{Int32}, x)::Int32 = x
_rst_cv(::Type{UInt8}, x)::UInt8 = x
_rst_cv(::Type{Bool}, x) = x != 0
_rst_cv(::Type{T}, x) where {T<:Real} = T(x)
"Elements both arrays have, in their own shapes (a shorter species or record dimension of either is no difference)."
function _rst_copy!(d::AbstractArray{T}, a::AbstractArray, n1::Int = typemax(Int)) where {T}
    if ndims(d) == 1 || ndims(a) == 1 || ndims(a) != ndims(d)
        for i in 1:min(length(d), length(a), n1); d[i] = _rst_cv(T, a[i]); end
    else
        for i in CartesianIndices(ntuple(k -> 1:min(size(d, k), size(a, k)), ndims(d))); d[i] = _rst_cv(T, a[i]); end
    end
    return d
end

"The record of a stand at its start (data/restart/init.txt)."
function rst_init(v::AbstractString)::FvsCommon
    c = FvsCommon(v)
    for l in eachline(joinpath(_RST_DIR, "init.txt"))
        (vs, n, t) = split(l, '|'; limit = 3); isempty(vs) || v in split(vs) || continue
        a = c.v[Symbol(n)]
        if eltype(a) == UInt8; b = codeunits(t); copyto!(a, 1, b, 1, length(b)); continue; end
        k = 0
        for x in eachsplit(t, ' ')
            p = findfirst('*', x); m = p === nothing ? 1 : parse(Int, SubString(x, 1, p - 1))
            y = parse(eltype(a), p === nothing ? x : SubString(x, p + 1)); fill!(view(a, k+1:k+m), y); k += m
        end
    end
    setstr!(c, :CDMB, "X")
    return c
end

# ── writer ───────────────────────────────────────────────────────────────────────────────────────────────────────────
# RMAI, what MAICAL (<variant>/maical.f) leaves; the variants without a use for it have the value of GRINIT
_rmai(s, _) = s.plot.mai_adj
_rmai(s, ::BlueMountains) = bm_rmai(s.plot)
_rmai(s, ::EasternMontana) = _em_rmai(s)
_rmai(s, ::InlandEmpire) = _ie_rmai(s)
_rmai(s, ::Teton) = _tt_rmai(s)
_rmai(s, ::Utah) = _ut_rmai(s)

"At stop point 7 SITSET and NOTRE have run; FVSjl settles the volume equations and standards of SITSET when the projection starts, so take them off a copy of the stand."
function _common_of_7(K::KeyRun, nrpts::Int)::FvsCommon
    s = K.s::StandState; q = _sitset_copy(s); q.control.ev_x.mrep = s.control.ev_x.mrep; K.s = q
    try; return _common_of(K, 7, nrpts); finally; K.s = s; end
end
# At 3 and 4 CUTS has deleted the records without trees (cuts.f:255-275), which FVSjl does later when nothing is due: done here on a
# copy. The values of the last DENSE stay those of the longer list.
function _common_of_cut(K::KeyRun, code::Int, nrpts::Int)::FvsCommon
    s = K.s::StandState; x = s.control.ev_x; m = x.mrep; x.mrep = nothing; q = deepcopy(s); x.mrep = m
    cuts_entry_tredel!(q); q.control.ev_x.mrep = m; K.s = q
    try
        c = _common_of(K, code, nrpts)
        setval!(c, :BA, stand_ba(s)); setval!(c, :RMSQD, stand_qmd(s)); setval!(c, :RELDEN, stand_ccf(s)); setval!(c, :TPROB, stand_tprob(s)); setval!(c, :AVH, _mr_avh(s, _mr_ind(s)))
        return c
    finally; K.s = s; end
end
# OC has grown its trees in EXECUTE already (organon_apply_growth!), UPDATE does it in FVS: DBH, HT, ICR and NORMHT of before.
function _oc_at_5(K::KeyRun, nrpts::Int)::FvsCommon
    s = K.s::StandState; n = Int(s.trees.n); h = s.trees.norm_ht[1:n]; h0 = s.calib.oc_nh0
    return _oc_with_pre_dims(s) do
        length(h0) == n && copyto!(s.trees.norm_ht, h0)
        try; _common_of(K, 5, nrpts); finally; copyto!(s.trees.norm_ht, h); end
    end
end
function common_of(K::KeyRun, code::Int, nrpts::Int = 0)::FvsCommon
    code == 7 && return _common_of_7(K, nrpts)
    t = (K.s::StandState).trees
    code == 5 && (K.s::StandState).variant isa OregonCoast && return _oc_at_5(K, nrpts)
    return code in (3, 4) && any(i -> t.tpa[i] <= 1f-10, 1:Int(t.n)) ? _common_of_cut(K, code, nrpts) : _common_of(K, code, nrpts)
end
"What activities carried out have left: IAGE after a RESETAGE (resage.f:38), the site index of the stand, and the limits of the last THINAUTO carried out (cuts.f:549), which hold for the cycles that follow."
function _w_from_acts!(c::FvsCommon, s::StandState, code::Int)
    x = s.control; x.age_reset_year >= 0 && setval!(c, :IAGE, x.age_reset_age - x.age_reset_year + x.cycle_year[1])
    setval!(c, :STNDSI, code == 7 && !x.site_from_trees ? _sitear_isisp(s) : stndsi(s))                                                    # initre.f:470, grincr.f:196
    code == 7 && return
    to = cycle_year_at(x, Int(x.cycle) + (code >= 3)); best = nothing; key = (typemin(Int), false)
    for a in x.schedule
        a.icflag == Int32(1) && (a.year <= 0 || expn_date(x, a.year) < to) || continue
        k = (Int(act_year(s, a.year)), a.year <= 0); k >= key && (key = k; best = a)
    end
    best === nothing && return
    setval!(c, :LAUTON, true); setval!(c, :AUTMIN, best.params[1]); setval!(c, :AUTMAX, best.params[2]); setval!(c, :AUTEFF, best.params[3])
    return
end
"The record PUTSTD writes for the stand of `K`, stopped at `code`. The variables are in the order of the calls below: a later one may use what is there."
function _common_of(K::KeyRun, code::Int, nrpts::Int)::FvsCommon
    s = K.s::StandState; v = lowercase(variant_code(s.variant)); c = rst_init(v)
    t = s.trees; n = Int(t.n)
    # Dead trees of the inventory (IREC2 to MAXTRE) are not in the file, and FVS stops without them (dubscr.f): the record has none.
    setval!(c, :ITRN, n); setval!(c, :IREC1, n); setval!(c, :IREC2, c.layout.par[:MAXTRE] + 1)
    for (f, p, g) in _RST_MAP
        haskey(c, f) || continue
        x = getfield(_rst_part(K, p), g)
        f in (:PMSDIL, :PMSDIU) && x <= 0f0 && continue                       # SDIMAX without them: GRINIT's
        f === :IGL && x == 0 && continue                                      # a forest FORKOD does not know: GRINIT's
        x isa AbstractArray ? _rst_copy!(c[f], x, p == 't' && f !== :PHT ? n : typemax(Int)) : setval!(c, f, x)
    end
    d = _mrep(s).dbstk; d isa DbStack && d.itop > 0 && (setval!(c, :ITOP, d.itop); setstr!(c, :SUBNAM, String(d.subnam[1:d.itop])))           # DEBUG
    s.variant isa CentralRockies && copyto!(c[:DBHMAX], 1, _cr_dbhmax_eff(s.coef.species[:dbh_max], Int(s.plot.model_type)), 1, length(c[:DBHMAX]))       # cr/sitset.f:319-475
    _w_from_acts!(c, s, code)
    if n > 0 && Int(s.control.cycle) == 0 && code < 5                    # dgdriv.f, DO 220: DG as CRATET leaves it
        for i in 1:n; c[:DG][i] = something(_cycle1_do220_dg(s, i), t.diam_growth[i]); end
        s.variant isa Union{InlandEmpire,Kootenai,BritishColumbia} && length(s.calib.cratet_pct) == n && copyto!(c[:OLDPCT], 1, s.calib.cratet_pct, 1, n)
    end
    # the periods of the growth measured; FINT is the length of the cycle from GRINCR on (`_w_density!`)
    if code == 7; f = inventory_fint(s); setval!(c, :FINT, f); setval!(c, :IFINT, inventory_ifint(s)); end
    s.control.growth_finth > 0f0 && setval!(c, :FINTH, s.control.growth_finth); s.control.growth_fintm > 0f0 && setval!(c, :FINTM, s.control.growth_fintm)
    t = get(_mrep(s).e, :itable, nothing); t === nothing || copyto!(c[:ITABLE], t); c[:ITABLE][2] = 1                         # DELOTAB, and putstd.f:144
    setval!(c, :LSTART, code == 7); setval!(c, :LSUMRY, get(_mrep(s).e, :josum, 0) > 0); setval!(c, :LECON, _lecon(s)); setval!(c, :FSTOPEN, K.lists isa ListUnits && K.lists.fst_open); setval!(c, :LECBUG, get(_mrep(s).e, :lecbug, false)); setval!(c, :LOAD, s.estab.load)
    _w_site!(c, s); _w_strings!(c, K); _w_order!(c, s, code, code == 5 ? K.run.gc : nothing); _w_rows!(c, K, code); _w_dbs!(c, K); _w_events!(c, s); _w_random!(c, s)
    if code in (5, 6) && s.fire !== nothing                            # fmkill.f:94: the crown the fire left, negative until CROWN
        for (i, y) in enumerate(s.fire.crown_bypass); y != 0 && i <= s.trees.n && (c[:ICR][i] = -y); end
    end
    if code == 1 && K.run isa SumRun && (K.run::SumRun).cc_prev && !isempty(_mrep(s).sumrows)          # evtstv.f:430 sees the clearcut of the last cycle in TSTV2
        r = _mrep(s).sumrows[end]; q = c[:TSTV2]; q[[5, 6, 14]] .= 0f0
        for (i, y) in ((9, r.rem_tpa), (10, r.rem_cuft), (11, r.rem_mcuft), (12, r.rem_bdft)); q[i] == 0f0 && (q[i] = Float32(y)); end
        q[9] = max(q[9], 0.01f0)
    end
    code == 7 && s.variant isa BritishColumbia && (_w_bec!(c, s); setval!(c, :DMRMIN, 0f0))                    # misin0.f sets DMRMIN later
    code == 7 || (_w_density!(c, K, code); _w_dist!(c, s, code); _w_site_constants!(c, s, v))
    _w_reports!(c, K, nrpts)                                                         # at stop point 7: the reports the keywords have asked for (GETID in fmin.f)
    _w_fire!(c, K, code); _w_tstv4!(c, s, code); _w_keys!(c, K, code); _w_rd!(c, K, code); _w_climate!(c, K, code); _w_cover!(c, K, code); _w_econ!(c, s); _w_organon!(c, s, code); _w_ak!(c, s); _w_svs!(c, s, code)
    return c
end

# The equations of the user: CWEQN (/CWDCOM/), and CFVOLEQU and BFVOLEQU of the metric variants (/CUBRDS/), a species a column of FVSjl's.
const _RST_CWEQN = (:CWTDBH, :CWDS0, :CWDS1, :CWDS2, :CWDS3, :CWDL0, :CWDL1, :CWDL2, :CWDL3)
const _RST_VOLEQU = ((:cfvolequ, :ICTRAN, :CTRAN, :CFVEQS, :CFVEQL), (:bfvolequ, :IBTRAN, :BTRAN, :BFVEQS, :BFVEQL))
function _w_equations!(c::FvsCommon, s::StandState)
    x = s.control; n = Int(nspecies(s.variant))
    for sp in 1:n; x.cweqn_on[sp] || continue; c[:LSPCWE][sp] = 1; for (k, f) in enumerate(_RST_CWEQN); c[f][sp] = x.cweqn_coef[k, sp]; end; end
    for (g, i, t, a, b) in _RST_VOLEQU
        q = getfield(x, g); isempty(q) && continue
        for sp in 1:n; c[i][sp] = trunc(Int, q[1, sp]); c[t][sp] = q[2, sp]; for k in 1:7; c[a][k, sp] = q[2+k, sp]; c[b][k, sp] = q[9+k, sp]; end; end
    end
    return
end
function _r_equations!(c::FvsCommon, s::StandState)
    x = s.control; n = Int(nspecies(s.variant))
    for sp in 1:n; x.cweqn_on[sp] = c[:LSPCWE][sp] != 0; for (k, f) in enumerate(_RST_CWEQN); x.cweqn_coef[k, sp] = c[f][sp]; end; end
    _metric_variant(s.variant) || return
    for (g, i, t, a, b) in _RST_VOLEQU
        any(!iszero, c[a]) || any(!iszero, c[b]) || continue
        setfield!(x, g, vcat(Float32.(c[i][1:n])', c[t][1:n]', c[a][:, 1:n], c[b][:, 1:n]))
    end
    return
end

# Habitat, forest, sample points.
function _w_site!(c::FvsCommon, s::StandState)
    x = s.control; h = s.estab.eshap; e = s.estab
    setval!(c, :ICL5, x.ev_x.hab_icl5 == typemin(Int32) ? s.plot.habitat_code : x.ev_x.hab_icl5)
    x.ev_x.hab_kodtyp == 0 || setval!(c, :KODTYP, x.ev_x.hab_kodtyp)
    _rst_copy!(c[:IPVEC], x.ipvec)
    setval!(c, :KODFOR, _invref_kodfor(s))                                      # as FORKOD left it
    if s.variant isa Southern                                                                       # sn/forkod.f; IFOR is 0 in a stand from the FIA database
        i = _dbg_ifor(s); k = Int(val(c, :KODFOR)); setval!(c, :IFOR, i)
        setval!(c, :ISEFOR, i == 20 ? 701 : k ÷ 100 in (905, 908) ? 0 : k ÷ 100); setval!(c, :KODIST, mod(k, 100))
    end
    s.variant isa Kootenai && (setval!(c, :KOTFOR, s.plot.forest_idx); setval!(c, :KKTYPE, s.plot.habitat_code); setval!(c, :IFOR, kt_ifor(s.plot)))
    if s.variant isa Union{Southern,Northeast} && Int(s.plot.forest_idx) == (s.variant isa Southern ? 20 : 3)      # Fort Bragg, Allegheny: SITSET's own coefficients
        (h1, h2) = eastern_wykoff_ht12(s); _rst_copy!(c[:HT1], h1); _rst_copy!(c[:HT2], h2)
    end
    s.variant isa EasternMontana && setval!(c, :IEMTYP, s.plot.habitat_code)
    _w_equations!(c, s)
    _rst_copy!(c[:LHTCAL], x.dg_calib_sp)                                        # NOCALIB sets both
    setval!(c, :LFLAGV, s.plot.forest_type_const)
    s.variant isa CentralRockies && 3 <= s.plot.model_type <= 5 && for sp in _CR_BARK_MT345_ZERO; c[:BARK1][sp] = c[:BARK2][sp] = 0f0; end          # cr/sitset.f:294
    s.variant isa CentralIdaho && (setval!(c, :ICINDX, s.plot.habitat_input); setval!(c, :ITYPE, ci_itype(s.plot, s.plot.rcon_itype3)))
    s.variant isa BlueMountains && setval!(c, :ITYPE, bm_cur_itype(s.plot))
    s.variant isa BritishColumbia && setval!(c, :ITYPE, s.calib.bc_itype == 0 ? 4 : s.calib.bc_itype)
    setval!(c, :IFORTP, s.plot.forest_type); setval!(c, :ISZCL, s.plot.size_class); setval!(c, :ISTCL, s.plot.stocking_class); setval!(c, :ICAGE, s.plot.computed_age)
    haskey(c, :ESB) && _w_estab!(c, s)
    # LAUTAL, LINGRW and STOADJ begin as .FALSE. and 0 where the variant's esinit.f says so; FVSjl does not look at them there
    s.variant isa Union{SoutheastAlaska,EasternMontana,InlandEmpire,Kootenai,CentralIdaho} || for f in (:LAUTAL, :LINGRW, :STOADJ); setval!(c, f, 0); end
    return
end

"The point (IPTIDS order) and site preparation of each regeneration plot NCOUNT (estab.f:441-458): point by point, each point's by preparation."
function _rst_plots(s::StandState)::Vector{Tuple{Int,Int}}
    h = s.estab.eshap; np = max(Int(h.nptids), 1); k = estab_idup(np, s.estab.minrep); r = Tuple{Int,Int}[]
    for nn in 1:np; append!(r, sort!([(nn, (q = Int(h.ipprep[i]); 1 <= q <= 4 ? q : 1)) for i in (nn-1)*k+1:nn*k])); end
    return r
end
# The calibration of the regeneration tallies: ESB from the inventory, ESB1 predicted for each plot (estab.f:264-326, 537).
function _w_estab!(c::FvsCommon, s::StandState)
    e = s.estab; isempty(e.inv_point_baaold) || _rst_copy!(c[:BAAINV], e.inv_point_baaold)
    isnan(e.esb_value) && return
    setval!(c, :ESB, e.esb_value); a = e.esb1_ptip
    for (i, (nn, q)) in enumerate(_rst_plots(s)); c[:ESB1][i] = nn <= size(a, 1) ? a[nn, q] : nn <= length(e.esb1_pt) ? e.esb1_pt[nn] : e.esb1_scalar; end
    return
end
function _r_estab!(c::FvsCommon, s::StandState)
    e = s.estab; np = max(Int(e.eshap.nptids), 1); n = np * estab_idup(np, e.minrep)
    e.es_nstore = Int32.(c[:NSTORE][1:n]); e.es_pnn = c[:PNN][1:n]; e.es_xstore = copy(c[:XSTORE]); e.es_ipprep = Int32[q for (_, q) in _rst_plots(s)]
    dbg_estab_restart!(s, c)
    (val(c, :LSTART) != 0 || !haskey(c, :ESB)) && return                                          # stop point 7: the calibration is still to come
    e.inv_point_baaold = c[:BAAINV][1:max(maximum(e.eshap.iptids[1:np]), np)]; e.inv_baaold = e.inv_point_baaold[max(e.eshap.iptids[1], 1)]
    b = val(c, :ESB); e.esb_value = b; e.esb1_scalar = c[:ESB1][1]; e.esb_shift = b - e.esb1_scalar
    if b == 0f0 && all(iszero, view(c[:ESB1], 1:n))                              # estab.f:282-288: a tally without the calibration
        empty!(e.esb_shift_pt); empty!(e.esb1_pt); e.esb_shift_ptip = Matrix{Float32}(undef, 0, 0); e.esb1_ptip = Matrix{Float32}(undef, 0, 0)
        return
    end
    a = fill(NaN32, np, 4)
    for (i, (nn, q)) in enumerate(_rst_plots(s)); a[nn, q] = c[:ESB1][i]; end
    for nn in 1:np; y = a[nn, findfirst(!isnan, view(a, nn, :))]; for q in 1:4; isnan(a[nn, q]) && (a[nn, q] = y); end; end
    e.esb1_ptip = a; e.esb_shift_ptip = b .- a; e.esb1_pt = a[:, 1]; e.esb_shift_pt = b .- a[:, 1]
    return
end

# RANCOM, ESRNCM, SVRCOM: a REAL*8 is two words.
function _w_random!(c::FvsCommon, s::StandState)
    g = s.rng
    for (f, x) in ((:RSEED, g.s0), (:ESSEED, g.es0)); copyto!(c[f], 1, reinterpret(Float32, [x]), 1, 2); end
    return
end

function _w_strings!(c::FvsCommon, K::KeyRun)
    s = K.s::StandState; p = s.plot; x = s.control
    setstr!(c, :NPLT, p.stand_id); setstr!(c, :MGMID, p.mgmt_id); setstr!(c, :CPVREF, p.pv_ref); setstr!(c, :VARACD, uppercase(variant_code(s.variant))); setstr!(c, :ITITLE, x.title)
    setstr!(c, :DBCN, something(x.case_cn, x.stand_cn))
    for (i, g) in enumerate(x.sp_group_names); setstr!(c, :NAMGRP, g, i); end
    for (i, g) in enumerate(x.ptg_names); i <= size(c[:PTGNAME], 2) && setstr!(c, :PTGNAME, g, i); end
    copyto!(c[:IPTGRP], x.ptgroup_assign); setval!(c, :NPTGRP, x.n_ptgroups)
    for (i, g) in enumerate(x.sp_groups); m = c[:ISPGRP]; m[i, 1] = length(g); m[i, 2:length(g)+1] .= g; end
    setval!(c, :NSPGRP, length(x.sp_groups))
    a = [x.dbs_in_file, x.dbs_out_file, _keyfn(K.kwfile)]
    for (i, f) in enumerate((:DSNIN, :DSNOUT, :KEYFNAME)); setstr!(c, f, a[i]); c[:LENSTRINGS][i] = min(length(a[i]), size(c[f], 1)); end
    for sp in 1:nspecies(s.variant); setstr!(c, :VEQNNC, _veqnn(s, sp, false), sp); setstr!(c, :VEQNNB, _veqnn(s, sp, true), sp); end
    id = K.col === nothing ? x.dbs_caseid : K.col.dbo.caseid
    setstr!(c, :CASEID, id)
    return
end

# SPESRT's chains: IND1 and ISCT; IND, the records by diameter.
function _w_order!(c::FvsCommon, s::StandState, code::Int, gc = nothing)
    t = s.trees; n = Int(t.n); n == 0 && return
    o = _ind1_order(s); copyto!(c[:IND1], 1, o, 1, n); sct = c[:ISCT]
    for (k, i) in enumerate(o); sp = t.species[i]; sct[sp, 1] == 0 && (sct[sp, 1] = k); sct[sp, 2] = k; end
    copyto!(c[:IND], 1, code == 5 ? _ind_grown(gc::GrowCycle, n) : _mr_ind(s), 1, n)
    copyto!(c[:RDTREE], 1, reinterpret(Float32, c[:IDTREE]), 1, n)
    code == 7 && _w_chains!(c, s)
    return
end
"IND between the growth and UPDATE: from the diameters of the start of the cycle (gradd.f:186 comes later); TRIPLE's records are around their own (reass.f:66-77)."
function _ind_grown(g::GrowCycle, n::Int)
    nl = g.nlive; o = g.cratet_ind0
    o === nothing && (o = Vector{Int32}(undef, nl); rdpsrt!(nl, g.ind_key, o, true))
    return n == 3nl ? Int32[k for i in o for k in (nl + 2i - 1, i, nl + 2i)] : o
end
# The species of the inventory in the order they were met, and the chain of each one's trees (lnkchn.f).
function _w_chains!(c::FvsCommon, s::StandState)
    t = s.trees; k = 0; ref = c[:IREF]; last = c[:KPTR]
    for i in 1:Int(t.n)
        sp = Int(t.species[i])
        if ref[sp] == 0
            ref[sp] = (k += 1); c[:IBEGIN][sp] = i
        else
            c[:IND2][last[sp]] = i
        end
        last[sp] = i; c[:KOUNT][ref[sp]] += 1
    end
    setval!(c, :NUMSP, k)
    y = c[:IY][1]; c[:TSTV1][1] = y; c[:TSTV1][2] = val(c, :IAGE); c[:TSTV1][13] = 1f0                                      # fvs.f:189
    return
end

# IOSUM and the arrays that go with it, of the finished cycles and this one. PUTSTD writes IOSUM(22,·) as if it had 20 rows (ROSUM(20,·)): the first
# 20*(ICYC+1) words of it.
function _w_rows!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; x = s.control.ev_x; ic = Int(val(c, :ICYC)); m = _mrep(s); run = K.run
    old(i) = _metric_variant(s.variant) ? _row_per_acre(m.sumrows[i]) : m.sumrows[i]
    io = reinterpret(Int32, c[:ROSUM]); put(i, j, y) = (k = 22 * (i - 1) + j; k <= length(io) && (io[k] = y); nothing)
    for i in 1:ic-1
        r = i <= length(x.rows) && x.rows[i] !== nothing ? x.rows[i] : i <= length(m.sumrows) ? old(i) : nothing
        r === nothing && continue
        for j in 1:22; put(i, j, _ev_iosum_row(s, r, j)); end
        c[:IOLDBA][i] = r.ba; c[:IBTCCF][i] = r.ccf; c[:IBTAVH][i] = r.topht; c[:ISDI][i] = r.sdi; c[:ISDIAT][i] = r.at_sdi
        c[:QSDBT][i] = r.qmd; c[:QDBHAT][i] = r.at_qmd
    end
    run isa SumRun || return
    r = run.row; h = run.held
    if r isa SummaryRow && ic >= 1
        for (j, y) in enumerate(_ev_iosum_cur(r)); put(ic, j, y); end
        for i in 1:ic; q = i == ic ? r : i <= length(m.sumrows) ? old(i) : nothing; q === nothing || (c[:BCYMAI][i] = q.mai); end
    end
    (h === nothing || code == 1) && (h = run)                          # EVTSTV changes them after stop point 1
    setval!(c, :MAIFLG, h.maiflg); setval!(c, :NEWSTD, h.newstd); setval!(c, :AGELST, h.agelst); setval!(c, :TOTREM, h.totrem)
    return
end

const _RST_DBS = (:ISUMARY => :dbs_summary, :ICOMPUTE => :dbs_compute, :ITREELIST => :dbs_treelist, :IPOTFIRE => :dbs_potfire, :IPOTFIREC => :dbs_potfire,
    :IFUELS => :dbs_fuels, :ICUTLIST => :dbs_cutlist, :IDM1 => :dbs_mistoe, :IDM2 => :dbs_mistoe, :IDM3 => :dbs_mistoe, :IFUELC => :dbs_fuelcons,
    :IBURN => :dbs_burnrept, :IMORTF => :dbs_mortrept, :ISSUM => :dbs_snagsum, :ISDET => :dbs_snagdet, :ISTRCLAS => :dbs_strclass, :IBMMAIN => :dbs_bm_main,
    :IBMBKP => :dbs_bm_bkp, :IBMTREE => :dbs_bm_tree, :IBMVOL => :dbs_bm_vol, :IATRTLIST => :dbs_atrtlist, :ICMRPT => :dbs_carbrept, :ICHRPT => :dbs_carbrept,
    :ICANPR => :dbs_canprofile, :IDWDVOL => :dbs_dwdvol, :IDWDCOV => :dbs_dwdcov, :ICLIM => :dbs_climate, :IRD1 => :dbs_rd_sum, :IRD2 => :dbs_rd_detail,
    :IRD3 => :dbs_rd_bbmort, :ICALIB => :dbs_calibstats, :ISTATS1 => :dbs_invstats, :ISTATS2 => :dbs_invstats, :IREG1 => :dbs_regrepts, :IREG2 => :dbs_regrepts,
    :IREG3 => :dbs_regrepts, :IREG4 => :dbs_regrepts, :IREG5 => :dbs_regrepts)
const _RST_DBS_MODE = (:ITREELIST => :dbs_treelist_mode, :ICUTLIST => :dbs_cutlist_mode, :IATRTLIST => :dbs_atrtlist_mode)
# Field 1 = 2, the table in the database only (dbsin.f): the keyword and its variables.
const _RST_DBS_ONLY = ("POTFIRDB" => (:IPOTFIRE, :IPOTFIREC), "FUELSOUT" => (:IFUELS,), "MISRPTS" => (:IDM1, :IDM2, :IDM3), "FUELREDB" => (:IFUELC,), "BURNREDB" => (:IBURN,),
    "MORTREDB" => (:IMORTF,), "SNAGSUDB" => (:ISSUM,), "SNAGOUDB" => (:ISDET,), "STRCLSDB" => (:ISTRCLAS,), "PPBMMAIN" => (:IBMMAIN,), "PPBMTREE" => (:IBMTREE,),
    "PPBMBKP" => (:IBMBKP,), "PPBMVOL" => (:IBMVOL,), "CARBREDB" => (:ICMRPT, :ICHRPT), "DWDVLDB" => (:IDWDVOL,), "DWDCVDB" => (:IDWDCOV,))
function _w_dbs!(c::FvsCommon, K::KeyRun)
    x = (K.s::StandState).control
    for (f, g) in _RST_DBS; setval!(c, f, getfield(x, g)); end
    for (f, g) in _RST_DBS_MODE; val(c, f) == 1 && setval!(c, f, getfield(x, g)); end
    x.dbs_summary2 && setval!(c, :ISUMARY, 2)
    for (kw, f) in _RST_DBS_ONLY; mr_dbonly(K.s, kw) && for g in f; val(c, g) == 1 && setval!(c, g, 2); end; end
    K.col !== nothing && K.col.dbo.met && get(K.col.dbo.done, :dm, 0) > 0 && setval!(c, :IDM2, 0)      # DBSMIS2 fails after its first row (metric/dbsqlite/dbsmis.f:450-454)
    isempty(strip(x.cf_cruise_type)) || setstr!(c, :CFCTYPE, x.cf_cruise_type)                         # else GRINIT's, F or blank
    haskey(c, :IVBCSUM) && (setval!(c, :IVBCSUM, x.fvb.sumdb); setval!(c, :IVBCTRELST, x.fvb.trldb); setval!(c, :IVBCCUTLST, x.fvb.cutdb); setval!(c, :IVBCATRLST, x.fvb.atrdb))
    setval!(c, :IINDBREF, !isempty(x.dbs_in_file)); setval!(c, :IOUTDBREF, !isempty(x.dbs_out_file))
    return
end


const _RST_TR = (:TRTPA, :TRTCUFT, :TRMCUFT, :TRSCUFT, :TRBDFT)      # disply.f:348-352
# The density as the last DENSE before the stop point left it, and the values GRINCR keeps of the stand before and after CUTS.
function _w_density!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; m = _mrep(s); n = Int(s.trees.n); d = s
    code == 7 || _rst_copy!(c[:WK2], 1 < code < 5 ? Float32[_ev_wk2(s, i) for i in 1:n] : s.trees.mort_pa, n)      # before growth: the dead of the last cycle (evldx.f:310)
    code in (3, 4) && setval!(c, :ATSDIX, sdical_xmax(s))                              # grincr.f:332, before the stop point
    if code == 6                                    # DENSE after UPDATE: FVSjl has the points' density of before
        d = deepcopy(s); d.control.ev_x.mrep = nothing; compute_density!(d); dt = d.trees; dd = d.density
        for (f, a) in ((:PCT, dt.crown_ratio), (:PTBALT, dd.point_bal)); _rst_copy!(c[f], a, n); end
        for (f, a) in ((:PTBAA, dd.point_ba), (:PCCF, dd.point_ccf), (:PTPA, dd.point_tpa)); _rst_copy!(c[f], a); end
    end
    if code == 5                                    # between MORTS and UPDATE: PROB is still what the cycle began with, WK2 is what dies
        g = (K.run::SumRun).gc::GrowCycle; t = s.trees; nl = g.nlive; p = c[:PROB]
        parent(i) = n != 3nl || i <= nl ? i : (i - nl + 1) >> 1
        for i in 1:n
            q = t.tpa[i] + t.mort_pa[i]
            if length(g.old_tpa) >= nl && n in (nl, 3nl)                  # TRIPLE's shares (triple.f) of the PROB of then
                x = n == nl ? g.old_tpa[i] : g.old_tpa[parent(i)] * (i <= nl ? 0.60f0 : isodd(i - nl) ? 0.25f0 : 0.15f0)
                abs(x - q) <= 1f-3 * abs(q) + 1f-6 && (q = x)
            end
            p[i] = q
        end
        d = deepcopy(s); d.control.ev_x.mrep = nothing
        n == 3nl && (d.trees.n = nl)
        copyto!(d.trees.dbh, 1, s.trees.prev_dbh, 1, Int(d.trees.n)); copyto!(d.trees.height, 1, s.trees.prev_ht, 1, Int(d.trees.n))      # DENSE came before REGENT changes DBH
        for i in 1:Int(d.trees.n); d.trees.tpa[i] = n == 3nl && length(g.old_tpa) >= nl ? g.old_tpa[i] : p[i]; end
        compute_density!(d)
        for (f, a) in ((:PCT, d.trees.crown_ratio), (:PTBALT, d.density.point_bal)); for i in 1:n; c[f][i] = a[parent(i)]; end; end
        for (f, a) in ((:PTBAA, d.density.point_ba), (:PCCF, d.density.point_ccf), (:PTPA, d.density.point_tpa)); _rst_copy!(c[f], a); end
    end
    setval!(c, :BA, stand_ba(d)); setval!(c, :RMSQD, stand_qmd(d)); setval!(c, :RELDEN, stand_ccf(d)); setval!(c, :TPROB, stand_tprob(d))
    setval!(c, :AVH, _mr_avh(d, _mr_ind(d))); setval!(c, :DR016, _ev_dr016(d, val(c, :TPROB))); _rst_copy!(c[:RELDSP], _ev_reldsp(d))
    if code == 5 && s.root_disease isa RootDiseaseState && s.root_disease.rrtinv          # RDRDEL (rdtreg.f:213) has deleted trees that the last DENSE counts
        y = m.ontrem > 0f0 ? m.after : m.before
        if abs(y[2] - val(c, :TPROB)) > 1f-4 * y[2]
            for (f, z) in zip((:RMSQD, :TPROB, :BA, :AVH, :RELDEN), y); setval!(c, f, z); end
            _rst_copy!(c[:PCT], s.trees.crown_ratio, n); _rst_copy!(c[:PTBALT], s.density.point_bal, n)
            for (f, a) in ((:PTBAA, s.density.point_ba), (:PCCF, s.density.point_ccf), (:PTPA, s.density.point_tpa)); _rst_copy!(c[f], a); end
        end
    end
    # the stand on each point: the basal area of its larger trees, all and by species (dense.f:209-214)
    if haskey(c, :BAAA)
        a = c[:BAAA]; o = c[:OVER]; dt = d.trees; pi = s.plot.pi; gr = s.plot.gross_space; lim = haskey(c, :REGNBK) ? val(c, :REGNBK) : 3f0
        for i in _ind1_order(d)
            q = dt.dbh[i]; ip = Int(dt.plot_id[i]); (q >= lim && 1 <= ip <= length(a)) || continue
            b = 0.005454154f0 * (q * (q * dt.tpa[i])); a[ip] += b * pi / gr; o[dt.species[i], ip] += b * pi / gr
        end
    end
    now = (val(c, :RMSQD), val(c, :TPROB), val(c, :BA), val(c, :AVH), val(c, :RELDEN))
    bef = m.before; aft = code in (3, 4) ? now : m.ontrem > 0f0 ? m.after : m.before
    for (f, y) in zip((:ORMSQD, :OLDTPA, :OLDBA, :OLDAVH, :RELDM1), bef); setval!(c, f, y); end
    code <= 2 && Int(s.control.cycle) == 0 && s.calib.cratet_oldba > 0f0 && setval!(c, :OLDBA, s.calib.cratet_oldba)
    for (f, y) in zip((:ATAVD, :ATTPA, :ATBA, :ATAVH, :ATCCF), aft); setval!(c, f, y); end
    run = K.run::SumRun; sf = s.control.ev_sumf; now6 = _ev_dr016(d, val(c, :TPROB)); setval!(c, :DR016, now6)      # DBSSUMRY2 (dbssumry.f:270-320, 500-530)
    (s2b, s2a) = code < 3 || run.held === nothing ? (nothing, nothing) : (run.held.s2b, run.held.s2a)
    code >= 3 && (setval!(c, :ODR016, s2b === nothing ? now6 : s2b.dr016); setval!(c, :ATDR016, s2a === nothing ? now6 : s2a.dr016))
    if code in 2:6; for (k, f) in (4 => :cuft_vol, 5 => :merch_cuft_vol, 6 => :bdft_vol, 20 => :saw_cuft_vol); (k in (4, 6) || !_metric_variant(s.variant)) && (c[:TSTV1][k] = get(sf, f, 0f0) / s.plot.gross_space); end; end
    s.control.fia_nvb && for (i, f) in enumerate(FIAVBC_BIO_FIELDS); c[:TSTV1][50+i] = (get(sf, f, 0f0) / s.plot.gross_space) / 2000f0; end             # evtstv.f:271-278
    for (k, f) in enumerate(_RST_TR); setval!(c, f, run.s2tr[k]); end
    # SDICAL, SDICLS before and after CUTS
    x = sdical_xmax(d); setval!(c, :BTSDIX, s2b === nothing ? x : s2b.sdimax); setval!(c, :SDIMAX, x); code >= 3 && val(c, :ATSDIX) == 0f0 && setval!(c, :ATSDIX, x)
    if code == 6 && K.run.gc isa GrowCycle          # what CUTS left: PDBH and PROB of before growth
        nl = min(K.run.gc.nlive, length(K.run.gc.old_tpa)); d.trees.n = nl; copyto!(d.trees.dbh, 1, s.trees.prev_dbh, 1, nl); copyto!(d.trees.tpa, 1, K.run.gc.old_tpa, 1, nl)
        species_sort!(d)
    end
    (a, b) = _sdicls(d, d.trees.tpa, 0, 0f0, 999f0); r = (K.run::SumRun).row; gs = s.plot.gross_space; q = s2b
    if code in (1, 2) || r === nothing; setval!(c, :SDIBC, a); setval!(c, :SDIBC2, b)
    else                                            # the stand before CUTS is gone: the values of the summary row, which are rounded
        (e, f) = m.ontrem <= 0f0 ? (a, b) : q !== nothing ? (q.sdi, q.sdi2) : (Float32(r.sdi) * gs, Float32(r.sdi) * gs)
        setval!(c, :SDIBC, e); setval!(c, :SDIBC2, f)
    end
    code >= 3 && dbg_any(s) && (setval!(c, :SDIBC, _mrep(s).dbstk.sdi[2]); setval!(c, :SDIBC2, _mrep(s).dbstk.sdi[3]))     # DEBUG keeps them
    code >= 3 && (setval!(c, :SDIAC, a); setval!(c, :SDIAC2, b))
    code >= 5 && setval!(c, :LFIRE, s.cover isa CoverState && s.cover.active ? s.cover.lfire : run.fire_now)                  # FMMAIN; DENSE after it takes OLDBA
    code >= 5 && (K.run::SumRun).gc isa GrowCycle && (setval!(c, :SDIAC, (K.run::SumRun).gc.crown_sdi);         # before COMCUP (grincr.f:333)
        m.ontrem <= 0f0 && setval!(c, :SDIBC, val(c, :SDIAC)))
    if code >= 5 && m.ontrem <= 0f0 && r !== nothing                                  # root disease has killed trees since: the row's value, rounded
        z = s.control.zeide_sdi; y = Float32(r.sdi) * gs
        if trunc(Int, (z ? b : a) / gs + 0.5f0) != r.sdi; for f in (z ? (:SDIBC2, :SDIAC2) : (:SDIBC, :SDIAC)); setval!(c, f, y); end; end
    end
    for f in (:PMSDIL, :PMSDIU); y = val(c, f); y > 1f0 && setval!(c, f, y / 100f0); end                  # sdical.f
    setval!(c, :ICL6, 1)
    x = s.control; setval!(c, :LTRIP, val(c, :ICYC) <= x.icl4 && n <= c.layout.par[:MAXTRE] ÷ 3 && !x.no_tripling)               # grincr.f:77
    ic = Int(val(c, :ICYC)); iy = c[:IY]; ic >= 1 && setval!(c, :OLDFNT, ic >= 2 ? iy[ic] - iy[ic-1] : inventory_fint(s))
    ic >= 1 && (setval!(c, :IFINT, iy[ic+1] - iy[ic]); setval!(c, :FINT, iy[ic+1] - iy[ic]))                                      # grincr.f:68
    setval!(c, :RMAI, _rmai(s, s.variant))
    # The metric builds have the merchantable volume in WK1 only (canada/{bc,on}/vols.f): MCFV and SCFV stay zero.
    if _metric_variant(s.variant); fill!(c[:MCFV], 0f0); fill!(c[:SCFV], 0f0); code in (5, 7) || _rst_copy!(c[:WK1], s.trees.merch_cuft_vol, n)          # bc/grincr.f:381 takes PMRCFV from it
        s.variant isa Ontario && (fill!(c[:PMRCFV], 0f0); fill!(c[:PSCFV], 0f0)); end                       # MCFV of the cycle before (base/grincr.f:386)
    # AUTCOR's autocorrelations (base/autcor.f:44-48)
    phi = val(c, :BJPHI); th = val(c, :BJTHET); q = c[:BJRHO]
    q[1] = (1f0 - phi * th) * (phi - th) / (1f0 + th * (th - 2f0 * phi))
    for i in 2:40; q[i] = q[i-1] * phi; end
    # COR and HCOR on their way to their goals (dgdriv.f:186-205): FVSjl has the COR DGF used, FVS the one for the next cycle
    k = s.calib; el = ic < 1 ? 0 : iy[ic+(code >= 5)] - iy[1]; g = c[:WCI]; cor = c[:COR]; dh = c[:DIFH]
    org = s.variant isa Union{OregonCoast,Olympic}                                                      # organon_hook_op.jl
    for i in 1:min(length(g), length(k.htg_cor_init))
        dh[i] = k.htg_cor_init[i] - g[i]
        el > 0 && (k.dg_cor_present[i] || org && s.control.sp_count_tab[i, 1] != 0) && (cor[i] = g[i] + fexp(-0.02773f0 * el) * g[i])
    end
    fill!(c[:FU], 1.271f0); fill!(c[:FM], -0.14228f0); fill!(c[:FL], -1.549f0)                             # dgdriv.f, LSTART
    return
end

# The distributions of the report (OUTCOM) and their species.
const _RST_DIST = (:OACC, :OMORT, :ONTCUR, :OCVCUR, :OMCCUR, :OBFCUR, :ONTREM, :OCVREM, :OMCREM, :OBFREM, :ONTRES, :OSCCUR, :OSCREM)
const _RST_COMP = (:ct => :OSPCT, :cv => :OSPCV, :bv => :OSPBV, :mc => :OSPMC, :sc => :OSPSC, :mo => :OSPMO, :ac => :OSPAC, :tt => :OSPTT, :tv => :OSPTV,
                   :br => :OSPBR, :mr => :OSPMR, :sr => :OSPSR, :rt => :OSPRT)
function _w_dist!(c::FvsCommon, s::StandState, code::Int)
    m = _mrep(s); d = s.control.ev_x.dist
    for (k, f) in enumerate(_RST_DIST); copyto!(c[f], 1, d, 7k - 6, 7); end
    code >= 3 && m.ontrem <= 0f0 && for f in (:ONTREM, :OCVREM, :OMCREM, :OSCREM, :OBFREM); fill!(c[f], 0f0); end     # CUTS began anew
    haskey(c, :ITRNRM) && setval!(c, :ITRNRM, min(length(s.control.cut_log), c.layout.par[:MAXTRE]))
    for (k, f) in _RST_COMP
        x = get(m.comp, k, _NO_COMP); g = Symbol(:I, f)
        for i in 1:4; c[f][i] = x[i][1]; setstr!(c, g, x[i][2], i); end
    end
    setval!(c, :IFST, m.ifst); setval!(c, :TRM, m.trm); copyto!(c[:INS], m.ins)
    if m.samp isa Vector && length(m.samp) == 6
        for (i, x) in enumerate(m.samp)
            setstr!(c, :IONSP, x[1], i); c[:DBHIO][i] = x[2]; c[:HTIO][i] = x[3]; c[:IOICR][i] = x[4]; c[:DGIO][i] = x[5]; c[:PCTIO][i] = x[6]; c[:PRBIO][i] = x[7]
        end
    end
    return
end

# RCON's constants; what FVSjl keeps of them itself is better, as it may have changed since (calibration).
function _w_site_constants!(c::FvsCommon, s::StandState, v::String)
    s.variant isa BritishColumbia && return _w_bc!(c, s)
    keep = Dict(f => copy(c[f]) for f in (:DGCON, :ATTEN, :SMCON) if haskey(c, f))
    rcon!(c, v)
    for (f, a) in keep; copyto!(c[f], a); end
    return
end
