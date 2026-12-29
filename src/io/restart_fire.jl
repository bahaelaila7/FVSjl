# =============================================================================
# restart_fire.jl — the fire and fuels extension in the restart file (FMPPPUT, fire/base/fmppput.f) ⇄ FireState.
# The variables FMVINIT and FMINIT set are in data/restart/init.txt; here is what the stand has made of them.
# =============================================================================

# part: f FireState  u FFEUser  m FFEParams  b FMShrubState  c Control
const _RST_FIRE = let m = Tuple{Symbol,Char,Symbol}[]
    for (p, t) in (
        'f' => "COVTYP covtyp  OLDCOVTYP covtyp  OLDICT covtyp_ict  PERCOV percov  FLIVE flive  BIOROOT bioroot  ISALVS salv_isalvs  ISALVC salv_isalvc
                EXPOSR exposr_last  TONRMS tonrms  TONRMH tonrmh  TONRMC tonrmc  HARVYR harvyr  OLARGE o_large  OSMALL o_small  SLCHNG slchng
                LATFUEL latfuel  FMTBA fmtba  PBURNYR pburnyr  BURNYR burnyr  CWD2B cwd2b  CWD2B2 cwd2b2  BURNSEAS burnseas",
        'u' => "LDYNFM ldynfm  LOWDBH lowdbh  IDRYB idryb  IDRYE idrye  ICBHMT icbhmt  CANMHT canmht  ICANSP icansp  CBHCUT cbhcut  FOLMC folmc
                IFLOGIC iflogic  IFMSET ifmset  USAV usav  UBD ubd  ULHV ulhv  LUSRFM lusrfm  FMDUSR fmdusr  FWTUSR fwtusr  IFTYR iftyr  FTREAT ftreat
                HARTYP hartyp  DPMOD dpmod  CRDCAY crdcay  CDBRK cdbrk  IFUELMON ifuelmon  SOILTP soiltp",
        'm' => "SNPRCL snprcl  PBSOFT pb_soft  PBSMAL pb_smal  PBSIZE pb_size  PBTIME pb_time  PBSCOR pb_scor",
        'b' => "CCCHNG ccchng  FM89YR fm89yr  LATSHRB latshrb  LPRV89 lprv89  PRV8 prv8  PRV9 prv9",
        'c' => "ICMETH carbon_method  ICMETRC carbon_units  NFMSVPX svs_nfmsvpx  TCWD fm_tcwd")
        w = split(t); for i in 1:2:length(w); push!(m, (Symbol(w[i]), p, Symbol(w[i+1]))); end
    end
    m
end
_fire_part(s::StandState, p::Char) = (f = s.fire::FireState; p == 'f' ? f : p == 'u' ? f.user : p == 'm' ? f.params : p == 'b' ? f.shrub : s.control)

# The snag lists: SPS … by record; HARD is worked out from the year of death.
const _RST_SNAG = (:SPS => :sp, :DBHS => :dbh, :DENIH => :den_hard, :DENIS => :den_soft, :DEND => :origden, :YRDEAD => :yrdead, :HTDEAD => :height,
                   :HTIH => :htcur, :HTIS => :htcur_soft, :PBFRIH => :pbfrih, :PBFRIS => :pbfris)
# The parameters a keyword sets by species.
const _RST_FMSP = (:FALLX => :snag_fallx_ovr, :ALLDWN => :snag_alldwn_ovr, :DECAYX => :snag_decayx_ovr, :PSOFT => :psoft_ovr, :DKRCLS => :dkrcls_ovr)
# The reports of FMIN and their switches in Control.
const _RST_FMREP = (:IDCRPT => :carbon_report_on, :IDPFLM => :potfire_report_on, :IDFLAL => :ffe_fuelout, :IDBRN => :ffe_burnrept, :IDMRT => :ffe_mortrept,
                    :IDFUL => :ffe_fuelrept, :IDDWRP => :ffe_dwdvlout, :IDDWCV => :ffe_dwdcvout)
# (the headings of the tables: `_FM_PAS`, restart_reports.jl)
"The first year FMSNAG has not run for."
_fm_next_year(s::StandState, code::Int) = cycle_year_at(s.control, Int(s.control.cycle) + (code >= 5))

# What so/fmcba.f:893-1088 (ENTRY SNGCOE) puts in place of the -1 that fmvinit.f left, by the national forest.
function _w_sngcoe_so!(c::FvsCommon)
    k = val(c, :KODFOR); ca = 500 <= k < 600 || k == 701
    d!(f, i, x) = c[f][i] < 0f0 && (c[f][i] = x)
    for i in 1:33
        if ca
            d!(:ALLDWN, i, i == 11 ? 150f0 : 100f0); d!(:DECAYX, i, 999f0); for j in 1:4; d!(:HTX, CartesianIndex(i, j), isodd(j) ? 1f0 : 0f0); end
            d!(:FALLX, i, i in (6, 18, 20, 11) ? 0.687f0 : i in (3, 4, 8, 9, 12, 13, 14, 15, 17, 32) ? 0.882f0 : 1.235f0)
        else
            d!(:ALLDWN, i, i in (1, 2, 3, 16, 17, 32) ? 110f0 : i in (10, 11) ? 100f0 : 90f0); d!(:DECAYX, i, 1f0); d!(:FALLX, i, 1f0)
            for j in 1:4; d!(:HTX, CartesianIndex(i, j), 1f0); end
        end
        c[:LSW][i] = i <= 20 || i == 32
        t = c[:TFALL]; t[i, 1] = i in (6, 17, 33) || 21 <= i <= 31 ? 1f0 : ca ? 3f0 : 2f0; t[i, 2] = ca ? 10f0 : 5f0; t[i, 3] = ca ? 15f0 : 5f0
        t[i, 4] = t[i, 5] = t[i, 6] = i in (6, 18, 20) ? 20f0 : i in (8, 10) ? 10f0 : 15f0
        t[i, 1] = min(t[i, 1], c[:LEAFLF][i]); t[i, 3] = min(t[i, 3], t[i, 4])
    end
    return
end

function _w_fire!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; for (k, f) in pairs(_FM_PAS); f === :ISNGSM || _fm_text(s, k) === nothing && !(k in get(_mrep(s).e, :fm_headed, ())) || setval!(c, f, 1); end
    # FMPOFL notes the heading as printed without the report, too; with DEBUG its FMMOIS writes a line (fmpofl.f:325)
    (dbg_any(s) && !gen_has(s, :pot) && s.fire isa FireState && s.fire.active && s.control.cycle >= (code >= 5 ? 0 : 1)) && setval!(c, :IPFPAS, 1)
    # FMSDIT comes before stop point 1: FMPROB, FMCROW. A library session and a run with DEBUG have done it there (`api_stop!`, `sum_part1!`).
    if code <= 2 && s.fire isa FireState && s.fire.active && s.control.ev_x.api === nothing && !get(_mrep(s).e, :rdmn2_done, false)
        s = deepcopy(s); s.control.ev_x.mrep = nothing; ffe_fmsdit_fmprob!(s); ffe_fmcrow!(s)
    end
    fs = s.fire; on = fs isa FireState && fs.active; setval!(c, :LFM, on); setval!(c, :LFMON, on); on || return
    n = Int(s.trees.n); t = s.trees; x = s.control
    for (f, p, g) in _RST_FIRE
        haskey(c, f) || continue
        y = getfield(_fire_part(s, p), g); y isa Union{AbstractArray,Tuple} ? _rst_copy!(c[f], y isa Tuple ? collect(y) : y) : setval!(c, f, y)
    end
    fs.fuels_init && haskey(c, :ICHABT) && setval!(c, :ICHABT, _fm_ichabt(s))                          # FMCBA
    setval!(c, :LFMON2, !fs.fuels_init); setval!(c, :FMKOD, val(c, :KODTYP)); setval!(c, :FMSLOP, val(c, :SLOPE))
    x.ffe_snagsum && val(c, :ISNGSM) < 0 && setval!(c, :ISNGSM, 0)
    (setval!(c, :ISNAGB, fs.user.snagout_yrs[1]); setval!(c, :ISNAGE, fs.user.snagout_yrs[2]))
    e = _mrep(K.s::StandState).e; haskey(e, :snag_unit) && (setval!(c, :JSNOUT, e[:snag_unit]); setval!(c, :LSHEAD, get(e, :snag_head, false)))                         # fmsout.f:78
    fs.covtyp_ict == 0 && setval!(c, :OLDICT, let v = variant_code(s.variant)           # fire/<v>/fmvinit.f, before the first FMCFMD
        v in ("LS", "ON", "AK") ? 3 : v in ("OP", "PN", "WC") ? 2 : v in ("CR", "TT", "UT") ? 6 : v == "EC" ? 1 : 0; end)
    setval!(c, :OLDICT2, fs.oldict_top2[1]); c[:OLDICTWT] .= fs.oldict_top2[2:3]; c[:BIOREM][1] = fs.biorem1
    setval!(c, :RFINAL, x.ev_x.rfinal); iy = c[:IY]; ic = Int(val(c, :ICYC)); setval!(c, :IFMYR1, code >= 5 ? iy[ic] : -1); setval!(c, :IFMYR2, code >= 5 ? iy[ic+1] - 1 : ic > 1 ? iy[ic] - 1 : 0)
    setval!(c, :NYRS, ic >= 1 && (code >= 5 || ic > 1) ? (code >= 5 ? iy[ic+1] - iy[ic] : iy[ic] - iy[ic-1]) : 1)
    # snags
    sn = fs.snags; m = length(sn.sp); setval!(c, :NSNAG, m); yr = _fm_next_year(s, code)
    for (f, g) in _RST_SNAG; _rst_copy!(c[f], getfield(sn, g)); end
    for i in 1:m; c[:HARD][i] = _snag_hard_flag(s, i, yr); end
    # down wood: all of it unpiled
    w = c[:CWD]; for j in 1:11, k in 1:2, l in 1:4; w[1, j, k, l] = fs.cwd[j, k, l]; end
    # rates
    if size(fs.params.dkr, 1) == 11 || !_dkr_unset(s.variant) || fs.fuels_init; copyto!(c[:DKR], _ffe_dkr_current(s, fs)); end
    size(fs.params.prduff, 1) == 11 && copyto!(c[:PRDUFF], fs.params.prduff)
    _dkr_unset(s.variant) && fs.fuels_init && replace!(x -> x < 0f0 ? 0.02f0 : x, c[:PRDUFF])                    # ca, oc, op, so, ... fmcba.f, first fire year
    setval!(c, :NFMODS, s.control.cfim.nfmods); c[:TODUFF] .= c[:DKR] .* c[:PRDUFF]
    size(fs.params.setdecay, 1) == 11 && copyto!(c[:SETDECAY], fs.params.setdecay)
    for (f, g) in _RST_FMSP, (k, y) in getfield(fs.params, g); 1 <= k <= length(c[f]) && (c[f][k] = y); end
    for (k, y) in fs.params.snag_htx, j in 1:4; 1 <= k <= size(c[:HTX], 1) && (c[:HTX][k, j] = y[j]); end
    isnan(fs.params.htr1) || setval!(c, :HTR1, fs.params.htr1)
    s.variant isa SouthCentralOregon && fs.fuels_init && _w_sngcoe_so!(c)
    for (i, q) in enumerate(fs.params.potf)
        q.mois[1] < 0f0 || (c[:PRESVL][i, 1] = 1f0; for j in 1:7; c[:PRESVL][i, j+1] = q.mois[j] * 0.01f0; end)
        q.wind < 0f0 || (c[:PREWND][i] = q.wind); q.temp < 0f0 || (c[:POTEMP][i] = q.temp); q.season == 0 || (c[:POTSEAS][i] = q.season); q.pab < 0f0 || (c[:POTPAB][i] = q.pab)
    end
    for (k, (load, sav, dep, mext)) in fs.defulmod                          # DEFULMOD
        for i in 1:2, j in 1:4; c[:FMLOAD][k, i, j] = load[i, j]; c[:SURFVL][k, i, j] = _rst_cv(Int32, unsafe_trunc(Int32, sav[i, j])); end
        c[:FMDEP][k] = dep; c[:MOISEX][k] = mext
    end
    for ((y, prod, grp), b) in fs.hwp_fate; k = findfirst(==(y), view(iy, 1:Int(val(c, :NCYC)))); k === nothing || (c[:FATE][prod, grp, k] = b); end
    # the trees' crowns
    for i in 1:n
        for k in 1:6; c[:CROWNW][i, k] = t.ffe_crownw[k, i]; end
        c[:OLDCRW][i, 1] = t.ffe_oldcrw0[i]; for k in 1:5; c[:OLDCRW][i, k+1] = t.ffe_oldcrw[k, i]; end
        c[:OLDHT][i] = t.fm_oldht[i]; c[:OLDCRL][i] = t.fm_oldcrl[i]; c[:FMPROB][i] = t.fm_prob[i]; c[:FMICR][i] = i <= length(fs.fmicr) ? fs.fmicr[i] : t.crown_pct[i]
        i <= length(fs.firkil) && (c[:FIRKIL][i] = fs.firkil[i])
    end
    _rst_copy!(c[:GROW], t.ffe_grow, n); setval!(c, :LARGE, fs.o_large); setval!(c, :SMALL, fs.o_small)          # FMTRET keeps them as OLARGE, OSMALL
    return
end

"`vol`: the volume equations are known."
function _r_fire!(c::FvsCommon, s::StandState, code::Int; vol::Bool)
    val(c, :LFM) == 0 && return
    s.fire === nothing && error("restart file: no fire model")
    fs = s.fire::FireState; fs.active = true; n = Int(s.trees.n); t = s.trees; x = s.control; v = s.variant; u = fs.user
    for (f, p, g) in _RST_FIRE
        haskey(c, f) && f !== :OLDCOVTYP || continue
        o = _fire_part(s, p); T = fieldtype(typeof(o), g)
        T <: Tuple ? setfield!(o, g, T(Tuple(c[f][1:fieldcount(T)]))) : g === :fmtba ? (fs.fmtba = c[f][1:Int(nspecies(v))]) : _rst_load!(o, g, c[f])
    end
    fs.fuels_init = val(c, :LFMON2) == 0; fs.params.so_snag_set = fs.fuels_init; u.snagout_yrs = (val(c, :ISNAGB), val(c, :ISNAGE)); _mrep(s).e[:snag_unit] = Int(val(c, :JSNOUT)); _mrep(s).e[:snag_head] = val(c, :LSHEAD) != 0
    fs.oldict_top2 = (Float32(val(c, :OLDICT2)), c[:OLDICTWT][1], c[:OLDICTWT][2]); fs.biorem1 = c[:BIOREM][1]
    for (f, g) in _RST_FMREP; setfield!(x, g, val(c, f) > 0); end
    x.ffe_snagsum = val(c, :ISNGSM) >= 0; _mrep(s).e[:fm_headed] = Set{Symbol}(k for (k, f) in pairs(_FM_PAS) if val(c, f) > 0)
    for i in 1:n; g = c[:GROW][i]; t.ffe_grow[i] = code <= 2 && g < 1 ? g - 1 : g; end          # FMCROW runs again after stop point 2
    # rates
    s.control.cfim.nfmods = val(c, :NFMODS)
    fs.params.dkr = copy(c[:DKR]); fs.params.prduff = copy(c[:PRDUFF]); fs.params.setdecay = copy(c[:SETDECAY]); fs.params.htr1 = val(c, :HTR1); unset = _dkr_unset(v) && !fs.fuels_init
    unset && all(==(-1f0), fs.params.dkr) && (fs.params.dkr = Matrix{Float32}(undef, 0, 0))
    for (f, g) in _RST_FMSP
        d = getfield(fs.params, g); empty!(d); T = valtype(d)
        for k in 1:Int(nspecies(v)); y = c[f][k]; (g === :psoft_ovr ? y != 0 : y >= 0) && (d[Int32(k)] = T(y)); end
    end
    h = c[:HTX]; empty!(fs.params.snag_htx); for k in 1:Int(nspecies(v)); q = (h[k, 1], h[k, 2], h[k, 3], h[k, 4]); (any(!iszero, q) || fmvinit_snag_htx(v, s.coef, k) !== nothing) && (fs.params.snag_htx[Int32(k)] = q); end
    for (i, q) in enumerate(fs.params.potf)
        c[:PRESVL][i, 1] == 1f0 && (q.mois = ntuple(j -> _percent(c[:PRESVL][i, j+1]), 7))
        q.wind = c[:PREWND][i]; q.temp = c[:POTEMP][i]; q.season = c[:POTSEAS][i]; q.pab = c[:POTPAB][i]
    end
    d0 = rst_init(lowercase(variant_code(v))); empty!(fs.defulmod); L = c[:FMLOAD]; S = c[:SURFVL]
    for k in 1:length(c[:FMDEP])
        L[k, 1, 4] == 0f0 && (S[k, 1, 4] = d0[:SURFVL][k, 1, 4])                        # fmgfmv.f:79 sets it in every model used
        all(isequal(view(a, k, :, :), view(b, k, :, :)) for (a, b) in ((L, d0[:FMLOAD]), (S, d0[:SURFVL]))) && c[:FMDEP][k] == d0[:FMDEP][k] && c[:MOISEX][k] == d0[:MOISEX][k] && continue
        fs.defulmod[Int32(k)] = (Float32[L[k, i, j] for i in 1:2, j in 1:4], Float32[S[k, i, j] for i in 1:2, j in 1:4], c[:FMDEP][k], c[:MOISEX][k])
    end
    empty!(fs.hwp_fate); F = c[:FATE]; iy = c[:IY]
    for k in axes(F, 3), g in 1:2, p in 1:2; F[p, g, k] != 0f0 && (fs.hwp_fate[(Int(iy[k]), p, g)] = F[p, g, k]); end
    # snags; the volumes of the stems as FMSADD's trees had them
    sn = fs.snags; m = Int(val(c, :NSNAG)); bole = _r6_snag_bolefn(s)
    for (f, g) in _RST_SNAG; y = getfield(sn, g); resize!(y, m); copyto!(y, 1, c[f], 1, m); end
    sn.year = copy(sn.yrdead); sn.softened = [c[:HARD][i] == 0 for i in 1:m]; sn.latch_year = Int32(_fm_next_year(s, code)); resize!(sn.bolevol, m); resize!(sn.fallvol, m)
    for i in 1:m; (sn.bolevol[i], sn.fallvol[i]) = vol && sn.origden[i] > 0f0 ? bole(Int(sn.sp[i]), sn.dbh[i], sn.height[i]) : (0f0, 0f0); end
    fs.o_large = val(c, :LARGE); fs.o_small = val(c, :SMALL)                                # fmtret.f:372: OLARGE and OSMALL of the next FMTRET
    w = c[:CWD]; for j in 1:11, k in 1:2, l in 1:4; fs.cwd[j, k, l] = w[1, j, k, l] + w[2, j, k, l]; end
    empty!(fs.fmicr); empty!(fs.firkil); fs.fmcrow_on = (fs.active && s.control.cycle >= 1) || any(!iszero, view(c[:CROWNW], 1:max(n, 1), :))   # a fire can leave crowns of 0
    for i in 1:n
        for k in 1:6; t.ffe_crownw[k, i] = c[:CROWNW][i, k]; end
        t.ffe_oldcrw0[i] = c[:OLDCRW][i, 1]; for k in 1:5; t.ffe_oldcrw[k, i] = c[:OLDCRW][i, k+1]; end
        t.fm_oldht[i] = c[:OLDHT][i]; t.fm_oldcrl[i] = c[:OLDCRL][i]; t.fm_prob[i] = c[:FMPROB][i]
    end
    if code <= 4                                                            # what FMCADD drops of the crowns that have risen: `compute_crown_lift!`
        cl = fill!(fs.crown_lift_annual, 0f0)
        for i in 1:n, k in 1:5
            y = t.ffe_oldcrw[k, i]; y > 0f0 && !(t.tpa[i] * y < 0.0000625f0) && (cl[k, clamp(ffe_dkr_cls(s, Int(t.species[i])), 1, 4)] += t.tpa[i] * y * _FM_P2T)
        end
    end
    e = x.ev_x; e.fmcons_year = val(c, :BURNYR) > 0 ? val(c, :BURNYR) : Int32(-1); e.minsoil = c[:LTSTV4][21] != 0 ? c[:TSTV4][21] : -1f0; e.rfinal = val(c, :RFINAL)
    fs.cwrec = t.crown_width[1:n]; code >= 3 && (fs.salv_year = Int32(current_cycle_year(s)))
    return
end
"The percentage POTFMOIS had for the fraction `f` of PRESVL."
_percent(f::Float32) = (p = f * 100f0; for q in (p, nextfloat(p), prevfloat(p)); q * 0.01f0 == f && return q; end; p)
