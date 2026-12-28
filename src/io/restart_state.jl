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
                STNDSI site_index  JSPIN sp_format  OLDTPA old_tpa  ORMSQD old_qmd  ATAVH at_avg_ht  ATBA at_ba",
        'c' => "ICL1 icl1  ICL2 icl2  ICL3 icl3  ICL4 icl4  ICL6 icl6  IDG growth_idg  IHTG growth_ihtg  IFINTH growth_ifinth  IPRINT es_iprint
                IRECRD irecrd  LSTKNT lstknt  NSTKNT nstknt  NCYC ncycle_eff  NCALHT cal_ncalht  FNMIN cal_fnmin  IY cycle_year  IORDER cut_pref
                METHC sp_methc  METHB sp_methb  MFLMSB msb_flag  QMDMSB msb_qmd  SLPMSB msb_slope  EFFMSB msb_eff  DLOMSB msb_dlo  DHIMSB msb_dhi
                LAUTON auto_thin  LBKDEN background_density  LBAMAX lbamax  LBSETS lbsets  LEAVESP leave_species  LSPRUT lsprut  LZEIDE zeide_sdi
                LFIANVB fia_nvb  LSTATS lstats  ALPHA stats_alpha  LCALC strclass_on  LDCOR2 dg_cor2_on  LHCOR2 htg_cor2_on  LRCOR2 regh_cor2_on
                AUTMAX auto_max  AUTMIN auto_min  AUTEFF auto_eff  BAMIN ba_min  BFMIN bf_min  CFMIN cf_min  SCFMIN scf_min  TCFMIN tcf_min
                EFF cut_eff  PBAWT thin_ba_wt  PCCFWT thin_ccf_wt  PTPAWT thin_tpa_wt  SPCLWT special_wt  TCWT total_wt
                BJPHI dg_bjphi  BJTHET dg_bjthet  DGSD dg_stddev_bound  DBHSTAGE dbh_stage  DBHZEIDE dbh_zeide  CCCOEF cc_coef  CCCOEF2 cc_coef2
                COR2 dg_cor2  HCOR2 htg_cor2  RCOR2 regh_cor2  SIZCAP sp_size_cap  FRMCLS sp_form_class  DBHMIN sp_dbh_min  TOPD sp_top_diam
                STMP sp_stump_ht  SCFMIND sp_scf_dbhmin  SCFTOPD sp_scf_topd  SCFSTMP sp_scf_stump  BFMIND sp_bf_dbhmin  BFTOPD sp_bf_topd
                BFSTMP sp_bf_stump  CFDEFT sp_cf_defect  BFDEFT sp_bf_defect  CFLA0 sp_cf_form0  CFLA1 sp_cf_form1  BFLA0 sp_bf_form0
                BFLA1 sp_bf_form1  IPLGEM svs_iplgem  IGRID svs_igrid  IMETRIC svs_imetric  IRPOLES svs_irpoles  IDPLOTS svs_idplots
                ICOLIDX svs_icolidx  JRAN dm_jran  DMRMIN dmrmin",
        't' => "DBH dbh  HT height  PROB tpa  ISP species  ICR crown_pct  IDTREE tree_id  DG diam_growth  HTG ht_growth  PCT crown_ratio
                CRWDTH crown_width  CFV cuft_vol  MCFV merch_cuft_vol  SCFV saw_cuft_vol  BFV bdft_vol  OLDRN old_random  OLDPCT old_crown_pct
                ABIRTH birth_age  WK1 wk1  PDBH prev_dbh  PHT prev_ht  ITRE plot_id  IMC mort_code  PTOCFV prev_cuft  PMRCFV prev_merch
                PSCFV prev_saw  PMRBFV prev_bdft  ZRAND zrand  KUTKOD cut_code  ISPECL special  DECAYCD decay_code  DEFECT defect  ITRUNC trunc
                NORMHT norm_ht  WDLDSTEM woodland_stems  PLTSIZ plot_size  CULL cull  IESTAT iestat  IMIST dmr  ABVGRD_BIO abvgrd_bio
                MERCH_BIO merch_bio  CUBSAW_BIO cubsaw_bio  FOLI_BIO foliage_bio  ABVGRD_CARB abvgrd_carb  MERCH_CARB merch_carb
                CUBSAW_CARB cubsaw_carb  FOLI_CARB foliage_carb  CARB_FRAC carbon_frac",
        'k' => "AA ht_dbh_aa  IABFLG ht_dbh_iabflg  ATTEN atten  DGCON dg_const  SIGMA sigma  VARDG vardg  VMLT vmlt  WCI dg_cor_goal
                COR dg_cor  HCOR htg_cor_small  HTCON htg_cor  SMCON sm_const  ISTAGF istagf",
        'd' => "SLPMRT mort_slope  CEPMRT mort_intercept  TPAMRT tpa_mort  PTBAA point_ba  PTBALT point_bal  PCCF point_ccf  PTPA point_tpa
                SDIAC sdiac  ATSDIX atsdix  TPROB tprob",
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
"The record PUTSTD writes for the stand of `K`, stopped at `code`."
function common_of(K::KeyRun, code::Int)::FvsCommon
    s = K.s::StandState; c = rst_init(lowercase(variant_code(s.variant)))
    t = s.trees; n = Int(t.n)
    # Dead trees of the inventory (IREC2 to MAXTRE) are not in the file, and FVS stops without them (dubscr.f): the record has none.
    setval!(c, :ITRN, n); setval!(c, :IREC1, n); setval!(c, :IREC2, c.layout.par[:MAXTRE] + 1)
    for (f, p, g) in _RST_MAP
        haskey(c, f) || continue
        x = getfield(_rst_part(K, p), g)
        x isa AbstractArray ? _rst_copy!(c[f], x, p == 't' && f !== :PHT ? n : typemax(Int)) : setval!(c, f, x)
    end
    setval!(c, :LSTART, code == 7); setval!(c, :LSUMRY, true)
    setval!(c, :ICL5, s.control.ev_x.hab_icl5 == typemin(Int32) ? s.plot.habitat_code : s.control.ev_x.hab_icl5)
    s.control.ev_x.hab_kodtyp == 0 || setval!(c, :KODTYP, s.control.ev_x.hab_kodtyp)
    _w_strings!(c, K); _w_order!(c, s); _w_rows!(c, K); _w_dbs!(c, K); _w_events!(c, s)
    code == 7 || (_w_density!(c, K, code); _w_dist!(c, s); _w_rcon!(c, s))
    return c
end

function _w_strings!(c::FvsCommon, K::KeyRun)
    s = K.s::StandState; p = s.plot; x = s.control
    setstr!(c, :NPLT, p.stand_id); setstr!(c, :MGMID, p.mgmt_id); setstr!(c, :CPVREF, p.pv_ref); setstr!(c, :ITITLE, x.title)
    setstr!(c, :DBCN, something(x.case_cn, x.stand_cn))
    for (i, g) in enumerate(x.sp_group_names); setstr!(c, :NAMGRP, g, i); end
    for (i, g) in enumerate(x.ptg_names); i <= size(c[:PTGNAME], 2) && setstr!(c, :PTGNAME, g, i); end
    for (i, g) in enumerate(x.sp_groups); m = c[:ISPGRP]; m[i, 1] = length(g); m[i, 2:length(g)+1] .= g; end
    setval!(c, :NSPGRP, length(x.sp_groups))
    a = [x.dbs_in_file, x.dbs_out_file, _keyfn(K.kwfile)]
    for (i, f) in enumerate((:DSNIN, :DSNOUT, :KEYFNAME)); setstr!(c, f, a[i]); c[:LENSTRINGS][i] = min(length(a[i]), size(c[f], 1)); end
    id = K.col === nothing ? x.dbs_caseid : K.col.dbo.caseid
    setstr!(c, :CASEID, id)
    return
end

# SPESRT's chains: IND1 and ISCT; IND, the records by diameter.
function _w_order!(c::FvsCommon, s::StandState)
    t = s.trees; n = Int(t.n); n == 0 && return
    o = _ind1_order(s); copyto!(c[:IND1], 1, o, 1, n); sct = c[:ISCT]
    for (k, i) in enumerate(o); sp = t.species[i]; sct[sp, 1] == 0 && (sct[sp, 1] = k); sct[sp, 2] = k; end
    copyto!(c[:IND], 1, _mr_ind(s), 1, n)
    copyto!(c[:RDTREE], 1, reinterpret(Float32, c[:IDTREE]), 1, n)
    return
end

# IOSUM (ROSUM) and the arrays that go with it, of the finished cycles and this one.
function _w_rows!(c::FvsCommon, K::KeyRun)
    s = K.s::StandState; x = s.control.ev_x; ic = Int(val(c, :ICYC)); m = _mrep(s)
    io = reinterpret(Int32, c[:ROSUM])
    for i in 1:ic
        r = i <= length(x.rows) ? x.rows[i] : nothing
        i == ic && (r = s.control.ev_row)
        r === nothing && continue
        for j in 1:20; io[j, i] = _ev_iosum_row(s, r, j); end
        c[:IOLDBA][i] = r.ba; c[:IBTCCF][i] = r.ccf; c[:IBTAVH][i] = r.topht; c[:ISDI][i] = r.sdi; c[:ISDIAT][i] = r.at_sdi
        c[:QSDBT][i] = r.qmd; c[:QDBHAT][i] = r.at_qmd; c[:BCYMAI][i] = r.mai
    end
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
function _w_dbs!(c::FvsCommon, K::KeyRun)
    x = (K.s::StandState).control
    for (f, g) in _RST_DBS; setval!(c, f, getfield(x, g)); end
    for (f, g) in _RST_DBS_MODE; val(c, f) == 1 && setval!(c, f, getfield(x, g)); end
    x.dbs_summary2 && setval!(c, :ISUMARY, 2)
    haskey(c, :IVBCSUM) && (setval!(c, :IVBCSUM, x.fvb.sumdb); setval!(c, :IVBCTRELST, x.fvb.trldb); setval!(c, :IVBCCUTLST, x.fvb.cutdb); setval!(c, :IVBCATRLST, x.fvb.atrdb))
    setval!(c, :IINDBREF, !isempty(x.dbs_in_file)); setval!(c, :IOUTDBREF, !isempty(x.dbs_out_file))
    return
end

function _w_events!(c::FvsCommon, s::StandState)
end

# The density as the last DENSE before the stop point left it, and the values GRINCR keeps of the stand before and after CUTS.
function _w_density!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; m = _mrep(s)
    setval!(c, :BA, stand_ba(s)); setval!(c, :RMSQD, stand_qmd(s)); setval!(c, :RELDEN, stand_ccf(s)); setval!(c, :TPROB, stand_tprob(s))
    setval!(c, :AVH, _mr_avh(s, view(c[:IND], 1:Int(s.trees.n))))
    (a, b, e, d, r) = m.before; setval!(c, :ORMSQD, a); setval!(c, :OLDTPA, b); setval!(c, :OLDBA, e); setval!(c, :OLDAVH, d); setval!(c, :RELDM1, r)
    (a, b, e, d, r) = m.after; setval!(c, :ATAVD, a); setval!(c, :ATTPA, b); setval!(c, :ATBA, e); setval!(c, :ATAVH, d); setval!(c, :ATCCF, r)
    setval!(c, :SDIMAX, stand_sdimax(s)); setval!(c, :BTSDIX, val(c, :SDIMAX))
    # AUTCOR's autocorrelations (base/autcor.f:44-48)
    phi = val(c, :BJPHI); th = val(c, :BJTHET); b = c[:BJRHO]
    b[1] = (1f0 - phi * th) * (phi - th) / (1f0 + th * (th - 2f0 * phi))
    for i in 2:40; b[i] = b[i-1] * phi; end
    return
end

# The distributions of the report (OUTCOM) and their species.
const _RST_DIST = (:OACC, :OMORT, :ONTCUR, :OCVCUR, :OMCCUR, :OBFCUR, :ONTREM, :OCVREM, :OMCREM, :OBFREM, :ONTRES, :OSCCUR, :OSCREM)
const _RST_COMP = (:ct => :OSPCT, :cv => :OSPCV, :bv => :OSPBV, :mc => :OSPMC, :sc => :OSPSC, :mo => :OSPMO, :ac => :OSPAC, :tt => :OSPTT, :tv => :OSPTV,
                   :br => :OSPBR, :mr => :OSPMR, :sr => :OSPSR, :rt => :OSPRT)
function _w_dist!(c::FvsCommon, s::StandState)
    m = _mrep(s); d = s.control.ev_x.dist
    for (k, f) in enumerate(_RST_DIST); copyto!(c[f], 1, d, 7k - 6, 7); end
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

function _w_rcon!(c::FvsCommon, s::StandState)
end
