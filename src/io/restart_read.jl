# =============================================================================
# restart_read.jl — a run that goes on from a stand's record of the restart file, as GETSTD (pg/getstd.f) does.
#
# FVS reads its COMMON blocks and goes on. FVSjl has containers of its own for the activities, events and extensions, so the stand is first made the
# usual way, from the cards the record stands for (restart_cards.jl), with the trees of the record; then every value of the record replaces what that made
# (`_r_…`, the reverse of the `_w_…` of restart_state.jl). What only FVSjl keeps and is the same for the whole projection comes from the setup.
# =============================================================================

_rst_from(::Type{Bool}, y) = y != 0
_rst_from(::Type{T}, y) where {T<:Integer} = y isa AbstractFloat ? unsafe_trunc(T, y) : T(y)
_rst_from(::Type{T}, y) where {T<:AbstractFloat} = T(y)
"The values of `a` into field `g` of `o`."
function _rst_load!(o, g::Symbol, a::AbstractArray)
    x = getfield(o, g)
    if !(x isa AbstractArray); setfield!(o, g, _rst_from(fieldtype(typeof(o), g), a[1])); return; end
    T = eltype(x)
    if ndims(x) == 1 || ndims(a) == 1 || ndims(a) != ndims(x)
        for i in 1:min(length(x), length(a)); x[i] = _rst_from(T, a[i]); end
    else
        for i in CartesianIndices(ntuple(k -> 1:min(size(x, k), size(a, k)), ndims(x))); x[i] = _rst_from(T, a[i]); end
    end
    return
end

"The cards of a stand: who it is, when, where, and its option processor."
function stand_cards(c::FvsCommon, v::String)::Vector{String}
    iy = c[:IY]; n = Int(val(c, :NCYC))
    L = String["STDIDENT", string(rpad(fstr(c, :NPLT), 26), fstr(c, :ITITLE)), "MGMTID", fstr(c, :MGMID), _card("INVYEAR", iy[1]), _card("NUMCYCLE", n)]
    for i in 1:n; push!(L, _card("TIMEINT", i, iy[i+1] - iy[i])); end
    push!(L, _card("STDINFO", val(c, :KODFOR), val(c, :KODTYP)))
    val(c, :LFM) != 0 && push!(L, "FMIN", "END")
    append!(L, _cards_events(c, v in ("bc", "on")))
    return push!(L, "NOTREES", "PROCESS")                                 # else the tree file beside the keyword file would be read
end

"The names of the files a run writes to, for the keyword file of the record."
struct RestartRun
    key::String
    stem::String
    stem2::String
    date::String
    time::String
end

"The program that stopped has written the row of the case; `run_start!` writes it again: with the control number it has (the DBCN of the time DBSCASE made it)."
function _case_of_file!(x::Control)
    (isempty(x.dbs_caseid) || !isfile(x.dbs_out_file)) && return
    db = SQLite.DB(x.dbs_out_file)
    try
        for r in DBInterface.execute(db, "SELECT Stand_CN AS cn FROM FVS_Cases WHERE CaseID = ?", (x.dbs_caseid,)); x.case_cn = String(r.cn); end
    catch e
        e isa SQLite.SQLiteException || rethrow()                          # a new output file, without the table
    finally; close(db); end
    return
end

"DEBUG cards (/DBSTK/, /DBCHR/): the names and cycles of the stand. SUBNAM behind ITOP and the SAVEd locals the trace prints are the program's, as the stand before left them."
function _r_debug!(K::KeyRun, c::FvsCommon, prev::Union{Nothing,StandState}, code::Int)
    s = K.s::StandState; m = _mrep(s); d = prev === nothing ? nothing : _mrep(prev).dbstk; top = Int(val(c, :ITOP))
    top == 0 && d === nothing && return
    d isa DbStack || (d = DbStack(s.variant))
    top > 0 && copyto!(d.subnam, 1, codeunits(rpad(fstr(c, :SUBNAM), top)), 1, top); d.itop = top; m.dbstk = K.reader.kr.dbstk = d
    (dbg_any(s) && code != 7) || return
    rd_tr!(s.root_disease, s); m.e[:rg_at] = (val(c, :ATBA), val(c, :ATCCF), val(c, :ATAVH)); copyto!(d.sdi, Float32[val(c, :BTSDIX), val(c, :SDIBC), val(c, :SDIBC2)])
    v = d.saved; v[:agelst] = Float32(val(c, :AGELST)); v[:totrem] = Float32(val(c, :TOTREM)); v[:newstd] = Int(val(c, :NEWSTD) != 0); v[:maiflg] = Int(val(c, :MAIFLG) != 0); v[:tstv2] = Float32.(c[:TSTV2][1:14])
    dbg_icyc!(s, val(c, :ICYC)); z = findfirst(q -> q[1] === _DBG_STOPS[code], _DBG_STEPS)
    m.sec = DbgSections(m.out, _DBG_STEPS, [IOBuffer() for _ in _DBG_STEPS], dbg(s, "TREGRO"), 1:z, 0); dbg_sec!(s, _DBG_STOPS[code])
    code in (3, 4) && (d.saved[:sdi_after] = true)
    dbg_statics(s)[:vol_ctk] = dbg_statics(s)[:vol_btk] = 1f0                                    # locals of VOLS that nobody sets (debug_volume.jl): T after live's restart
    if 3 <= code <= 6                                                                            # CUTS is done: `cuts!` runs again, without text
        s.control.acts.prune_cycle = Int32(dbg_icyc(s)); get!(d.saved, :salvtpa, 0f0); dbg_wk4_cuts!(s); dbg_cuts_open!(s, false); m.e[:tr_salvcyc] = m.e[:tr_miscpf] = dbg_icyc(s); m.e[:tr_svgr] = Int(s.control.cycle)
        x = _dbg_cuts(s); x === nothing || (x.salv = x.trial = x.done = true)
    end
    return
end

const _NO_STUMP = CutRecord((0, 0f0, 0f0, 0, 0))
"""
The run of the stand `c`, stopped at `code`: ready for `sum_advance!` (or, at stop point 7, `run_start!`). `prev` is the stand of the file that ran before it:
FVS still has its values of what the file does not store.
"""
function run_of(c::FvsCommon, variant::AbstractVariant, code::Int, r::RestartRun; case::Int = 1, prev::Union{Nothing,StandState} = nothing, stumps::Vector{CutRecord} = CutRecord[])::KeyRun
    v = lowercase(variant_code(variant))
    kr = KeywordReader(IOBuffer(join(_in_order(() -> stand_cards(c, v), c), '\n') * "\n")); kr.name = _keyfn(r.stem)
    rd = StandReader(kr, r.stem2, variant, true, nothing, true, case - 1, false, (r.date, r.time), UInt8[], Int32(0), nothing)
    lists = ListUnits(kr, r.stem); lists.base = r.stem2
    K = KeyRun(rd, lists, r.key, r.stem, r.stem, :mainout; date = r.date, time = r.time); K.case = case - 1; K.prev = prev
    run_next!(K) === :stand || error("restart file: the stand cannot be made")
    s = K.s::StandState; _exact_acts!(c, s); _r_codes!(c, s, prev); x = s.control
    x.dbs_out_file = ""
    _r_state!(K, c, code); run_schedule!(K); _r_state!(K, c, code)
    _r_voleq!(c, s)
    if code == 7; _case_of_file!(x)
    else
        x.cal_fnmin = 1f9; x.cal_ncalht = 10^9                                              # no calibration with the trees of the stop; the file has its results
        setup_calibrate!(s); compute_volumes!(s); _r_state!(K, c, code)
        # `stand_collect!` writes the stand's case and the tables of the inventory, which the program that stopped has done: here they go nowhere.
        out = x.dbs_out_file; x.dbs_out_file = ":memory:"
        for (k, (f, j)) in _GEN_ID; haskey(c, f) && c[f][j] > 0 && gen_id!(s, k); end
        K.col = stand_collect!(s, inventory_stats(s); case = K.case, kwfile = K.kwfile, date = K.date, time = K.time)
        x.dbs_out_file = out; K.col.dbo.path = out; K.sio = IOBuffer(); o = K.col.dbo
        o.met && val(c, :IDM1) != 0 && val(c, :IDM2) == 0 && (o.done[:dm_stnd_off] = 1)    # a program without docs/patches/metric_dbsmis_begin.patch has switched the table off
        K.run = sum_begin(K.sio, s; period = K.period, stand_id = String(strip(s.plot.stand_id)), mgmt_id = String(strip(s.plot.mgmt_id)),
                          variant = variant_code(s.variant), date = K.date, time = K.time, K.col.kw...)
        _r_state!(K, c, code); _r_run!(K, c, code)
        x.fia_nvb && _r_biomass!(c, s, prev, code)
        s.density.sdi_cycle = code == 7 ? Int32(-1) : max(x.cycle - (code < 3), Int32(-1)); s.density.tprobac = s.density.tprob              # SDIAC, ATSDIX: grincr.f:332-333, after CUTS
        s.variant isa Northeast && (prev === nothing ? fill!(s.scratch.ne_ebau, 0f0) : copyto!(s.scratch.ne_ebau, prev.scratch.ne_ebau))      # EBAU of /TWIGCOM/ is not in the file
        for f in (:merch_top_bf, :merch_top_cf)                                            # HT2TD is not in the file
            a = getfield(s.trees, f)::Vector{Float32}; prev === nothing ? fill!(a, 0f0) : copyto!(a, getfield(prev.trees, f))
        end
        # The file has the fire model's values of the trees 1 to ITRN; those a later tree finds in its place (GROW < 1: FMCROW keeps CROWNW) are the
        # ones of the stand before.
        n = Int(s.trees.n)
        for f in (:ffe_grow, :ffe_crownw, :ffe_oldcrw, :fm_oldht, :fm_oldcrl, :fm_prob)
            a = getfield(s.trees, f); k = selectdim(a, ndims(a), n+1:size(a, ndims(a))); prev === nothing ? fill!(k, 0) : (k .= selectdim(getfield(prev.trees, f), ndims(a), n+1:size(a, ndims(a))))
        end
        prev !== nothing && prev.root_disease isa RootDiseaseState && s.root_disease isa RootDiseaseState && copyto!(s.root_disease.lyarea, prev.root_disease.lyarea)      # rdpr.f, a local
        # The last cycle of a stand has no FMSDIT after it: OLDCRW is still the CROWNW FMOLDC copied.
        prev === nothing || for i in n+1:Int(prev.trees.n), k in 1:5; prev.trees.fm_oldht[i] == 0f0 || (s.trees.ffe_oldcrw[k, i] = prev.trees.ffe_crownw[k+1, i]); end
    end
    # The stumps of the trees cut (ISHOOT, DSTUMP, PRBREM, JSHAGE) are not in the file, only their number: FVS goes on with what it has in memory, nothing in
    # the first stand of the file, then the stumps of the stands before.
    haskey(c, :ITRNRM) && code != 7 && (k = empty!(x.cut_log); for i in 1:Int(val(c, :ITRNRM)); push!(k, i <= length(stumps) ? stumps[i] : _NO_STUMP); end)
    e = _mrep(s).e; take!(_mrep(s).out); e[:itable] = Int.(vec(c[:ITABLE])); e[:displayed] = true; e[:josum] = val(c, :LSUMRY) != 0 ? 4 : 0
    e[:lecon] = val(c, :LECON) != 0; e[:lecbug] = val(c, :LECBUG) != 0; e[:josume] = 13; e[:ec_cycle] = code in 3:4 ? Int(x.cycle) : -1            # CHEAPO's unit is not in the file: blkdat.f
    x.site_from_trees = val(c, :ISISP) > 0 && val(c, :STNDSI) == 0 && c[:SITEAR][val(c, :ISISP)] != 0
    empty!(x.error_msgs); empty!(x.error_sids); x.dbs_err_done = 0; x.error_code = Int32(0); code == 7 || (K.col.dbo.done[:error] = 0)
    code in 5:6 && x.fvb.sumdb != 0 && fiavbc_sum_capture!(s, K.run.row.year, K.run.rem.tpa > 0f0, false)                                        # DISPLY writes the row at the end of the cycle
    code == 6 && s.cover isa CoverState && s.cover.active && _r_cvbrow!(s)
    _r_debug!(K, c, prev, code)
    return K
end

function _r_state!(K::KeyRun, c::FvsCommon, code::Int)
    # Before CRATET, ITRN also counts the dead trees of the inventory, whose records (IREC2 to MAXTRE) are not in the file. FVS stops on them in the first
    # stand (dubscr.f, division by zero); here the stand goes on without them.
    s = K.s::StandState; t = s.trees; n = Int(code == 7 ? min(val(c, :ITRN), val(c, :IREC1)) : val(c, :ITRN)); t.n = n; t.ndead = 0; met = _metric_variant(s.variant)
    for (f, p, g) in _RST_MAP
        haskey(c, f) && f !== :ICL6 && !(p == 'o' && f !== :ICYC) || continue
        _rst_load!(_rst_part(K, p), g, c[f])
    end
    for (g, w) in (:pct_sdimax_mort_lo => 55f0, :pct_sdimax_mort_hi => 85f0)              # in percent before the first SDICAL; 0 = GRINIT's
        y = getfield(s.plot, g); y > 1f0 && setfield!(s.plot, g, y == w ? 0f0 : y / 100f0)
    end
    _r_equations!(c, s)
    # DGCONS has run again with SITEAR as CRATET left it, which CRATET's conversion to an age of 50 years has changed once more
    code != 7 && s.variant isa Union{BlueMountains,EasternMontana,Teton,Utah} && (_rst_load!(s.calib, :dg_ccf, c[:DGCCF]); _rst_load!(s.calib, :dg_dsq, c[:DGDSQ]))
    htcons!(s, s.variant)                                                                 # HTCON of READCORH and REUSCORH
    code == 7 && (s.calib.input_seq = Int32.(1:n))                           # the live trees in the order they were read; the dead ones are not in the file
    s.control.cycle = max(val(c, :ICYC) - 1, 0)
    _r_site!(c, s); _r_strings!(c, K); _r_opcom!(c, s); _r_dbs!(c, s); _r_events!(c, s)
    s.rng.s0 = reinterpret(Float64, c[:RSEED][1:2])[1]; s.rng.es0 = reinterpret(Float64, c[:ESSEED][1:2])[1]
    fill!(view(t.zrand, n+1:length(t.zrand)), -999f0); s.control.setsite_cycle = s.control.cycle
    code == 6 && for i in 1:n; t.vol_bark[i] = variant_bratio(s, t.species[i], t.prev_dbh[i], t.height[i]); end
    code == 7 ? (for i in 1:n; t.sort_key[i] = Float64(i); end) : for k in 1:n; i = c[:IND1][k]; 1 <= i <= n && (t.sort_key[i] = Float64(k)); end
    code != 5 && s.variant isa Union{Kootenai,InlandEmpire,Teton,CentralIdaho,EasternMontana} && copyto!(t.dg_prev, 1, t.diam_growth, 1, n)   # WK1=DG (dgdriv.f:142)
    # The periods of the growth measured (GROWTH, the input database). FINT is the length of the cycle from GRINCR on (grincr.f:68), OLDFNT has it in cycle 1.
    # FVS enters GRINCR from the top when it restarts at 1 to 4 and takes the length of cycle 1 for OLDFNT there (grincr.f:63-68), a fault: docs/patches/grincr_restart_growth_period.patch.
    f = code == 7 ? val(c, :FINT) : s.control.cycle == 0 ? val(c, :OLDFNT) : inventory_fint(s)
    f > 0f0 && f != inventory_fint(s) && (s.control.growth_fint = f; s.control.growth_dg_set = true)
    code == 7 && haskey(c, :IFINT) && (s.control.dbs_ifint = val(c, :IFINT)); s.control.growth_finth = val(c, :FINTH); s.control.growth_fintm = val(c, :FINTM)
    if s.control.cycle == 0 && code < 5                                  # cycle 1 takes DG(I) and OLDPCT(I) from the calibration, `_cycle1_do220_dg`
        k = s.calib; dg_done!(s); k.cratet_pct = t.old_crown_pct[1:n]
        o = Vector{Int32}(undef, n); n > 0 && _rdpsrt!(view(t.dbh, 1:n), o)      # CRATET sorts anew when it has dead trees, else from IND1 (cratet.f)
        s.density.inv_dead = o == view(c[:IND], 1:n); s.density.ind_resorted = code >= 3 && c[:ONTREM][7] > 0f0
    else; empty!(s.calib.dub_wk2); empty!(s.calib.dub_wk3); end
    code == 7 || (_r_density!(c, s, code); _r_dist!(c, s))
    if code in (3, 4) && s.control.cycle > 0 && n > 0                        # no DENSE follows: the next one's values are those of the last, of before CUTS
        d = s.density; copyto!(d.ptbal_stale, 1, c[:PTBALT], 1, n); d.ptbal_stale_n = n; d.pct_stale = c[:PCT][1:n]; np = length(d.point_ba); pt(f) = Float32[i <= length(c[f]) ? c[f][i] : 0f0 for i in 1:np]
        d.dense_stale = vcat(Float32[val(c, f) for f in (:BA, :AVH, :RMSQD, :RELDEN, :TPROB)], pt(:PTBAA), pt(:PCCF), pt(:PTPA))
    end
    _r_fire!(c, s, code; vol = K.col !== nothing); K.run === nothing || _r_tstv4!(c, s, code); _r_keys!(c, s, code); (code == 7 || K.run !== nothing) && _r_rd!(c, s, code); _r_climate!(c, s, code); _r_cover!(c, K, code); _r_econ!(c, s); _r_organon!(c, s, code); _r_ak!(c, s)
    return
end

function _r_site!(c::FvsCommon, s::StandState)
    x = s.control; p = s.plot
    p.habitat_code = _rst_from(fieldtype(PlotData, :habitat_code), val(c, :ICL5)); x.ev_x.hab_icl5 = val(c, :ICL5); x.ev_x.hab_kodtyp = val(c, :KODTYP)
    copyto!(x.ipvec, 1, c[:IPVEC], 1, min(length(x.ipvec), length(c[:IPVEC])))
    s.variant isa Kootenai && (p.forest_idx = val(c, :KOTFOR); p.habitat_code = val(c, :KKTYPE))
    s.variant isa Southern && (p.eco_unit = " "^10)                                       # PCOM is not in the file: no ecological unit after a restart
    s.variant isa EasternMontana && (p.habitat_code = val(c, :IEMTYP))                      # em/habtyp.f: the number in JTYPE
    s.variant isa CentralIdaho && (p.habitat_input = val(c, :ICINDX))
    p.forest_type = val(c, :IFORTP); p.size_class = val(c, :ISZCL); p.stocking_class = val(c, :ISTCL); p.computed_age = val(c, :ICAGE)
    p.forest_type_const = val(c, :LFLAGV) != 0; p.forest_type_const && (p.user_forest_type = p.forest_type)            # MODTYPE with a forest type for the whole run
    _r_estab!(c, s)
    s.estab.load = val(c, :LOAD) != 0
    haskey(c, :IIFORTP) || (p.inv_forest_type = Int32(0))                                  # fortyp.f:1166; only the file of AK has it (ak/varput.f:45)
    return
end

function _r_strings!(c::FvsCommon, K::KeyRun)
    s = K.s::StandState; p = s.plot; x = s.control
    p.stand_id = fstr(c, :NPLT); p.mgmt_id = fstr(c, :MGMID); p.pv_ref = fstr(c, :CPVREF); x.title = fstr(c, :ITITLE); x.case_cn = fstr(c, :DBCN)
    haskey(c, Symbol("BEC%REGION")) && (p.eco_unit = fstr(c, Symbol("BEC%REGION")) * "-" * fstr(c, Symbol("BEC%PRETTYNAME")))
    n = Int(val(c, :NSPGRP)); g = c[:ISPGRP]
    empty!(x.sp_group_names); append!(x.sp_group_names, [fstr(c, :NAMGRP, i) for i in 1:n])
    empty!(x.sp_groups); append!(x.sp_groups, [Int32.(g[i, 2:g[i, 1]+1]) for i in 1:n])
    x.n_ptgroups = val(c, :NPTGRP); copyto!(x.ptgroup_assign, c[:IPTGRP]); for i in 1:Int(x.n_ptgroups); x.ptg_names[i] = rpad(fstr(c, :PTGNAME, i), 10); end
    x.dbs_in_file = fstr(c, :DSNIN); x.dbs_out_file = fstr(c, :DSNOUT); x.dbs_caseid = fstr(c, :CASEID); x.case_snap = nothing
    return
end

"The activity store, as it is."
function _r_opcom!(c::FvsCommon, s::StandState)
    o = _opcom(s); ex = [e for e in o.iact[:, 2] if e < 0]
    for (f, p, g) in _RST_MAP; p == 'o' && _rst_load!(o, g, c[f]); end
    for (i, e) in zip([i for i in axes(o.iact, 1) if o.iact[i, 2] < 0], ex)                                         # PARMS( ): FVSjl's number of the expressions
        k = -Int(o.iact[i, 2]); o.iact[i, 2] = e; o.codes[o.exprs[-e]] = (k, _codes_at(c, k))
    end
    for i in axes(o.iact, 1); o.iact[i, 1] == 432 && (k = Int(o.iact[i, 5])) > 0 && (o.cstr[k] = _cact(c, k)); end
    return
end

"VOLEQNUM: a card for each equation of VEQNNC and VEQNNB that is not the one SITSET gives the species."
function _r_voleq!(c::FvsCommon, s::StandState)
    x = s.control
    for sp in 1:Int(nspecies(s.variant))                                              # ECOREG is not in the file; NVBEQDEF's equations (METHC 10) have its division
        y = fstr(c, :VEQNNC, sp); startswith(y, "NVB") && length(y) >= 7 && (s.plot.ecoregion = y[4:7]; break)
    end
    q = _sitset_copy(s)
    for sp in 1:Int(nspecies(s.variant)), board in (false, true)
        !board && x.fia_nvb && continue
        y = fstr(c, board ? :VEQNNB : :VEQNNC, sp); (isempty(y) || y == _veqnn(q, sp, board)) && continue
        known = s.variant isa BritishColumbia || first(voleqnum_check(s.variant, voleqnum_region(s), y, true))
        push!(x.voleqnum_cards, (Int32[sp], board ? "" : y, board ? y : "", known))
    end
    return
end

function _r_dbs!(c::FvsCommon, s::StandState)
    x = s.control
    for (f, g) in _RST_DBS; setfield!(x, g, _rst_from(fieldtype(typeof(x), g), val(c, f))); end
    for (f, g) in _RST_DBS_MODE; val(c, f) == 0 || setfield!(x, g, _rst_from(fieldtype(typeof(x), g), val(c, f))); end
    for (kw, f) in _RST_DBS_ONLY; haskey(c, f[1]) && mr_dbonly!(s, kw, val(c, f[1]) == 2); end
    x.dbs_summary2 = val(c, :ISUMARY) == 2; x.dbs_summary = val(c, :ISUMARY) == 1
    x.cf_cruise_type = fstr(c, :CFCTYPE)
    if x.fia_nvb                                                                       # FIAVBC: its equations are made, its standards are in DBHMIN to SCFSTMP
        f = x.fvb; f.sitset_done = true; f.nvbeq = fill("", length(x.sp_methc)); f.mrchlmts = fstr(c, :CFCTYPE) == "F"
        for sp in 1:Int(nspecies(s.variant)); f.nvbeq[sp] = fstr(c, :VEQNNC, sp); end
    end
    if haskey(c, :IVBCSUM); x.fvb.sumdb = val(c, :IVBCSUM); x.fvb.trldb = val(c, :IVBCTRELST); x.fvb.cutdb = val(c, :IVBCCUTLST); x.fvb.atrdb = val(c, :IVBCATRLST); end
    return
end

"What the event monitor has found so far."
function _r_events!(c::FvsCommon, s::StandState)
    x = s.control; ex = x.ev_x; n = Int(val(c, :ITST5))
    empty!(x.compute_names); append!(x.compute_names, [fstr(c, :CTSTV5, i) for i in 1:n]); _mrep(s).e[:ctstv5] = Dict{Int,String}(enumerate(x.compute_names))
    for (i, v) in enumerate(x.compute_names); c[:LTSTV5][i] != 0 ? (x.compute_vars[v] = c[:TSTV5][i]) : delete!(x.compute_vars, v); end
    for (i, e) in enumerate(x.conditionals); e.posted = c[:IEVNTS][i, 2]; end
    nm = _ev_codes()
    for (k, f) in ((100, :TSTV1), (200, :TSTV2), (300, :TSTV3))
        (k == 200 && val(c, :IPHASE) < 2 || k == 300 && val(c, :ICYC) < 2) && continue                                # evldx.f:91-96: undefined; what is there comes from the cycle or the stand before
        for i in eachindex(c[f]); haskey(nm, k + i) && (x.ev_tstv[nm[k+i]] = c[f][i]); end
    end
    for i in eachindex(c[:LTSTV4]); c[:LTSTV4][i] != 0 && (ex.tstv4[i] = c[:TSTV4][i]); end
    return
end

"The number whose difference to `g` is `d`."
function _minus_inv(d::Float32, g::Float32)::Float32
    x = d + g; x - g == d && return x
    for k in 1:4; (nextfloat(x, k) - g == d) && return nextfloat(x, k); (prevfloat(x, k) - g == d) && return prevfloat(x, k); end
    return x
end
const _RST_SUMF = (:cuft_vol => :OCVCUR, :merch_cuft_vol => :OMCCUR, :bdft_vol => :OBFCUR, :saw_cuft_vol => :OSCCUR)
const _RST_SUMF_REM = (:rem_tpa => :ONTREM, :rem_cuft => :OCVREM, :rem_mcuft => :OMCREM, :rem_scuft => :OSCREM, :rem_bdft => :OBFREM)
function _r_density!(c::FvsCommon, s::StandState, code::Int)
    p = s.plot; d = s.density; n = Int(s.trees.n); k = s.calib; m = _mrep(s)
    p.mai_adj = val(c, :RMAI); p.basal_area = val(c, :BA); p.relative_density = val(c, :RELDEN); p.avg_height = val(c, :AVH); p.qmd = val(c, :RMSQD)
    m.before = Tuple(val(c, f) for f in (:ORMSQD, :OLDTPA, :OLDBA, :OLDAVH, :RELDM1)); m.after = Tuple(val(c, f) for f in (:ATAVD, :ATTPA, :ATBA, :ATAVH, :ATCCF))
    # OLDBA, RELDM1 (grincr.f:293-294): FVSjl has the pair of this cycle from the end of the last one on
    p.old_ba = code <= 2 ? p.basal_area : val(c, :OLDBA); p.relative_density_prev = code <= 2 ? p.relative_density : val(c, :RELDM1)
    x = s.control; x.grincr_oldba = p.old_ba; x.grincr_reldm1 = p.relative_density_prev; x.oldpct_preseeded = true
    # LTRIP: up to stop point 4 GRINCR sets it anew, by the trees there are now (grincr.f:77); with root disease by the limit of its arrays, which FVS forgets (rdtrp.f, grincr.f:226)
    x.itrn_grincr = val(c, :LTRIP) != 0 || (code <= 4 && !(s.root_disease isa RootDiseaseState && rd_active(s.root_disease))) ? n : c.layout.par[:MAXTRE]; x.itrn_grincr_cycle = code >= 3 ? val(c, :ICYC) - 1 : -1
    g = c[:WCI]; cor = c[:COR]; dh = c[:DIFH]
    if val(c, :ICYC) == 1 && code <= 4                                          # DGDRIV sets the goals in cycle 1 (dgdriv.f:166-171)
        for i in 1:min(length(g), length(k.htg_cor_init)); k.dg_cor_goal[i] = 0.5f0 * cor[i]; k.htg_cor_init[i] = c[:HCOR][i]; end
    else
        for i in 1:min(length(g), length(k.htg_cor_init)); k.htg_cor_init[i] = _minus_inv(dh[i], g[i]); end
        fill!(k.dg_cor_present, false)                                          # COR is already the one for the next DGF
    end
    copyto!(s.trees.mort_pa, 1, c[:WK2], 1, n)
    q(a, b) = b > 0f0 ? a / b : 0f0; y = q(c[:OCVREM][7], c[:OCVCUR][7]); z = c[:ONTREM][7]                            # esnutr.f:271-274
    code >= 3 && push!(s.control.years_cut, Int32(current_cycle_year(s)))                                              # CUTS is done
    s.control.total_removal = code >= 3 ? z : 0f0
    code >= 3 && z > 0f0 && (s.estab.last_xtes = max(q(z, c[:ONTCUR][7]), y); s.estab.last_ontrem = z; s.estab.last_xcuf = y)
    f = s.control.ev_sumf; for (k, g) in _RST_SUMF; f[k] = c[g][7]; end; code >= 3 && for (k, g) in _RST_SUMF_REM; f[k] = c[g][7]; end
    return
end

function _r_dist!(c::FvsCommon, s::StandState)
    m = _mrep(s); d = s.control.ev_x.dist
    for (k, f) in enumerate(_RST_DIST); copyto!(d, 7k - 6, c[f], 1, 7); end
    for (k, f) in _RST_COMP; g = Symbol(:I, f); m.comp[k] = ntuple(i -> (c[f][i], rpad(fstr(c, g, i), 3)), 4); end
    m.ifst = val(c, :IFST); m.trm = val(c, :TRM); copyto!(m.ins, c[:INS]); m.ontrem = c[:ONTREM][7]
    m.samp = Any[(rpad(fstr(c, :IONSP, i), size(c[:IONSP], 1)), c[:DBHIO][i], c[:HTIO][i], Int(c[:IOICR][i]), c[:DGIO][i], c[:PCTIO][i], c[:PRBIO][i]) for i in 1:6]
    return
end

"Row `i` of the summary."
function _r_row(c::FvsCommon, s::StandState, i::Int)::SummaryRow
    io = reinterpret(Int32, c[:ROSUM]); q(j) = (k = 22 * (i - 1) + j; k <= length(io) ? Int(io[k]) : 0); f = x -> Float64(x)
    return SummaryRow(; year = q(1), age = q(2), tpa = q(3), ba = c[:IOLDBA][i], sdi = c[:ISDI][i], ccf = c[:IBTCCF][i], topht = c[:IBTAVH][i], qmd = f(c[:QSDBT][i]),
        cuft = q(4), mcuft = q(5), scuft = q(21), bdft = q(6), rem_tpa = q(7), rem_cuft = q(8), rem_mcuft = q(9), rem_scuft = q(22), rem_bdft = q(10),
        at_ba = q(11), at_sdi = c[:ISDIAT][i], at_ccf = q(12), at_topht = q(13), at_qmd = f(c[:QDBHAT][i]), period = q(14), accretion = q(15), mortality = q(16),
        mai = f(c[:BCYMAI][i]), fortype = q(18), sizecls = q(19), stockcls = q(20))
end

"The mean annual increment, which EVTSTV (evtstv.f:356-434) works out after stop point 1."
function _r_mai(s::StandState, r::SummaryRow, h, c::Int, per::Int)
    (; maiflg, newstd, agelst, totrem) = h; age = _summary_age(s); zero = false; z = -1
    if c == 0
        age <= 0 && (zero = true; stand_tpa(s) == 0f0 ? (newstd = true) : (maiflg = true))
    else
        z = age - cycle_period_at(s.control, c - 1); age < agelst && (totrem = 0f0)
        if z == 0 || (maiflg && !newstd); zero = true; newstd || (maiflg = true)
        elseif age > agelst; q = s.control.ev_prev_row; totrem += q === nothing ? 0f0 : Float32(mai_removed(s, q)); end
    end
    mai = summary_row(s; period = per, total_removed_merch = totrem, cycle0 = c == 0, mai_zero = zero).mai
    if c > 0
        q = s.control.ev_prev_row; q !== nothing && q.rem_tpa > 0 && q.at_ba == 0 && q.at_ccf == 0 && q.at_sdi == 0 && (newstd = true; totrem = 0f0)
        z == 0 && stand_tpa(s) == 0f0 && (newstd = true)
    end
    return (; maiflg, newstd, agelst = age, totrem), mai
end

"The COMPUTE definitions done (evtstv.f, OPDONE): the cards made one definition of every activity 33, in their order. Then the rows FVS_Compute gets at the end."
function _r_computes!(K::KeyRun, c::FvsCommon, ic::Int)
    s = K.s::StandState; x = s.control; k = 0; iy = c[:IY]
    for i in _act_order(c)
        a = c[:IACT]; a[i, 1] in (33, 101, 102) || continue; k += 1; a[i, 4] == 0 && continue
        a[i, 4] < 0 && (x.ev_x.deleted[k] = Int32(ic); continue)
        x.compute_done[k] = (Int32(count(<=(a[i, 4]), view(iy, 1:ic))), a[i, 1] == 33 ? c[:PARMS][Int(a[i, 2])] : NaN32, Int32(c[:ISEQ][i]))
        x.ev_x.compute_seq = max(x.ev_x.compute_seq, Int32(c[:ISEQ][i]))
    end
    q = K.col.kw.compute_collect; q === nothing && return
    for i in 1:ic-1; p = snapshot_compute!(s, iy[i], i - 1); isempty(p) || push!(q, (Int(iy[i]), p)); end
    return
end

"""
FIAVBC's totals (OAGBIOCUR, OAGBIOREM and the like) are not in the file: FVS goes on with what the stand before has left, 0 for the first one. EVMON has put
those of the stand into TSTV1(51-58) before stop point 2, and FVS_FIAVBC_Summary takes them from there. FVSjl has one place for both.
"""
function _r_biomass!(c::FvsCommon, s::StandState, prev::Union{Nothing,StandState}, code::Int)
    f = s.control.ev_sumf; g = s.plot.gross_space
    old(k) = prev === nothing ? 0f0 : get(prev.control.ev_sumf, k, 0f0)
    for (i, k) in enumerate(FIAVBC_BIO_FIELDS)
        y = c[:TSTV1][50+i]; v = y * 2000f0 * g
        f[k] = code < 2 ? old(k) : something(findfirst(==(y), (((nextfloat(v, j) / g) / 2000f0) for j in -9:9)), 10) |> j -> nextfloat(v, j - 10)
        r = Symbol(:rem_, k); f[r] = old(r)
    end
    return
end

"The projection's own state: its rows, what the parts of a cycle hand to each other."
function _r_run!(K::KeyRun, c::FvsCommon, code::Int)
    s = K.s::StandState; run = K.run::SumRun; ic = Int(val(c, :ICYC)); x = s.control; m = _mrep(s); met = _metric_variant(s.variant); g = s.plot.gross_space
    haskey(c, :LSORT4) && val(c, :LSORT4) != 0 && append!(empty!(K.col.kw.dm_top4), Int.(c[:ISVSP4]))          # misprt.f chooses once
    x.cycle = ic - 1; run.c = ic - 1; run.part = code + 1; _r_computes!(K, c, ic)
    for i in 1:ic-1
        r = _r_row(c, s, i); q = met ? metric_sumout(r) : r
        write_sum_row(run.io, q; metric = met); push!(m.sumrows, q); K.col.kw.collect_rows === nothing || push!(K.col.kw.collect_rows, q)
        push!(x.ev_x.rows, r); i == ic - 1 && (run.prev_rem_scuft = r.rem_scuft; x.ev_prev_row = r)
    end
    # the row of this cycle: DISPLY makes it at the end of the cycle, from the stand before CUTS and what CUTS took
    per = Int(cycle_period_at(x, ic - 1)); di(y) = trunc(Int, y + 0.5f0); d = x.ev_x.dist
    r = _r_row(c, s, ic); r.period = per; r.year = cycle_year_at(x, ic - 1); r.age = stand_age_at(s, r.year)
    (qmd, tpa, ba, avh, ccf) = code <= 2 ? (val(c, :RMSQD), val(c, :TPROB), val(c, :BA), val(c, :AVH), val(c, :RELDEN)) : m.before
    r.qmd = qmd; r.ba = di(ba / g); r.topht = di(avh); r.ccf = di(ccf / g); r.sdi = di((s.control.zeide_sdi ? val(c, :SDIBC2) : val(c, :SDIBC)) / g)
    (r.at_qmd, r.at_ba, r.at_topht, r.at_ccf, r.at_sdi) = (r.qmd, r.ba, r.topht, r.ccf, r.sdi)
    rem = code >= 3 ? NamedTuple{(:tpa, :cuft, :mcuft, :scuft, :bdft)}(Tuple(c[f][7] for f in (:ONTREM, :OCVREM, :OMCREM, :OSCREM, :OBFREM))) : nothing
    r.rem_tpa = r.rem_cuft = r.rem_mcuft = r.rem_scuft = r.rem_bdft = 0                 # the row in the file has the last cut before this cycle
    if rem !== nothing && rem.tpa > 0f0
        (q, _, b, h, f) = m.after
        r.tpa = di(tpa / g); r.rem_tpa = di(rem.tpa / g); r.rem_cuft = di(rem.cuft / g); r.rem_bdft = di(rem.bdft / g)
        r.rem_mcuft = di(rem.mcuft / g); r.rem_scuft = di(rem.scuft / g)
        r.at_qmd = q; r.at_ba = di(b / g); r.at_topht = di(h); r.at_ccf = di(f / g); r.at_sdi = di((s.control.zeide_sdi ? val(c, :SDIAC2) : val(c, :SDIAC)) / g)
    end
    run.maiflg = val(c, :MAIFLG) != 0; run.newstd = val(c, :NEWSTD) != 0; run.agelst = trunc(Int, val(c, :AGELST)); run.totrem = val(c, :TOTREM)
    h = (; run.maiflg, run.newstd, run.agelst, run.totrem); code == 1 && ((h, r.mai) = _r_mai(s, r, h, ic - 1, per))
    x.ev_row = r; run.row = r; run.per = per; run.rem = rem
    if code >= 2 && !(isempty(x.conditionals) && isempty(x.compute_defs) && isempty(x.ev_x.parms_acts) && val(c, :ITOP) == 0)       # EVMON has run: phase 1 before stop point 2, 2 before 4
        e = x.ev_x; x.evmon_cycle = x.ev_tstv_cycle = ic; x.acts.grincr_cycle = ic; x.ev_phase = code >= 4 ? 2 : 1; e.cut = rem !== nothing && rem.tpa > 0f0
        push!(e.rows, r); e.cur = _ev_iosum_cur(r); _ev_scan_uses!(s); (x.ev_tstv[" TPROB"], x.ev_tstv[" BA"]) = (tpa, ba)
    end
    x.ev_x.fmmain_cycle = Int32(code >= 5 ? ic - 1 : ic - 2)                             # FIRE is that of the last FMMAIN
    # The dub flag of a CRNMULT (crown.f ICFLG, a local variable): CRATET's CROWN, where it did its work, ran only with a crown missing. In the first cycle its cards are then done; later they are done anyway.
    acts = c[:IACT]; s.control.crn_lstart_pass = !(ic == 1 && code <= 6) || any(i -> acts[i, 1] == 81 && acts[i, 4] != 0, axes(acts, 1))
    crn_lstart_species!(s)
    # PARMS( ) of an activity FVS takes later in the cycle (opget.f): FVSjl has their values earlier.
    code >= 2 && (x.acts.grincr_cycle = ic - 1; ev_opeval!(s, :grincr); x.acts.grincr_cycle = ic; ev_opeval!(s, :cut))
    code >= 4 && ev_opeval!(s, :mult); code >= 5 && (ev_opeval!(s, :fmmain); s.fire !== nothing && _fmodlist_read(s.fire) && ev_opeval!(s, :fmcfmd2); ev_opeval!(s, :gradd))
    run.fire_now = code >= 3 && _ffe_kill_due(s) && per > 1
    clear = rem !== nothing && rem.tpa > 0f0 && m.after[3] == 0f0 && m.after[5] == 0f0 && (s.control.zeide_sdi ? val(c, :SDIAC2) : val(c, :SDIAC)) == 0f0
    for (k, f) in enumerate(_RST_TR); run.s2tr[k] = val(c, f); end
    if run.kw.s2_on && code >= 3                  # summary2_before, summary2_after
        t = c[:TSTV1]; w = Float32[c[f][7] for (_, f) in _RST_SUMF_REM]
        run.s2b = (tpa = val(c, :OLDTPA), ba = val(c, :OLDBA), rmsqd = val(c, :ORMSQD), dr016 = val(c, :ODR016), sdi = val(c, :SDIBC), sdi2 = val(c, :SDIBC2), sdimax = val(c, :BTSDIX),
                   tcuft = t[4], mcuft = t[5], scuft = t[20], bdft = t[6])
        run.s2a = (tpa = val(c, :ATTPA), ba = val(c, :ATBA), ccf = val(c, :ATCCF), avh = val(c, :ATAVH), rmsqd = val(c, :ATAVD), dr016 = val(c, :ATDR016), sdi = val(c, :SDIAC),
                   sdi2 = val(c, :SDIAC2), sdimax = val(c, :ATSDIX), rem = w, rtpa = w[1] / g, rtcuft = w[2] / g, rmcuft = w[3] / g, rscuft = w[4] / g, rbdft = w[5] / g)
    end
    run.snaginit_pending &= ic == 1 && code < 5                       # FMSNAG has added the snags of SNAGINIT in the first cycle
    run.held = (; h..., run.s2pend, cc_prev = clear, prev_increment = rem === nothing ? 0f0 : Float32(mai_removed(s, r)), run.s2b,
                run.s2a, run.snaginit_pending)
    if code >= 5
        t = s.trees; n = Int(t.n); lt = val(c, :LTRIP) != 0 && n % 3 == 0; nl = lt ? n ÷ 3 : n
        old = code == 5 ? c[:PROB][1:n] : Float32[t.tpa[i] + t.mort_pa[i] for i in 1:n]
        lt && (old = Float32[old[i] + old[nl+2i-1] + old[nl+2i] for i in 1:nl])
        code == 5 && for i in 1:n; t.tpa[i] = c[:PROB][i] - t.mort_pa[i]; end
        key = Float32[t.prev_dbh[i] for i in 1:n]
        code == 5 && apply_defect_changes!(s)                                    # VOLKEY (update.f) comes after this stop point
        ind0 = Int32[i for i in view(c[:IND], 1:n) if 1 <= i <= nl]                    # UPDATE's order (update.f:93); TRIPLE has put the new records beside theirs
        length(ind0) == nl || (ind0 = nothing)
        run.gc = GrowCycle(Float32(per), nl, old, key, ind0, lt, lt, s.cover isa CoverState && s.cover.active, m.after[4], m.after[3], m.after[5], val(c, :SDIAC), c[:OACC][7], c[:OMORT][7])
    end
    return
end
