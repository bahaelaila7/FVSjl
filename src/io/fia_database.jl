# =============================================================================
# fia_database.jl — FVS DBS database INPUT path (DATABASE / DSNIN / StandSQL / TreeSQL)
#
# Faithful port of the FVS "FVS-ready" database reader, so FVSjl consumes the SAME
# keyfile live FVS reads (a DATABASE input block) and simulates an FIA stand
# byte-identically:
#   vdbsqlite/dbsstandin.f  — FVS_STANDINIT_{COND,PLOT} columns → stand/plot state
#   dbsqlite/dbstreesin.f   — FVS_TREEINIT_{COND,PLOT}  columns → tree records
#   base/notre.f            — TPA expansion of the raw TREE_COUNT (already `notre!`)
#
# The stand SQL row plays the role of the STDINFO/SITECODE/DESIGN/GROWTH cards; the
# tree SQL rows play the role of TREEDATA. TREE_COUNT is the raw per-plot count
# (PROB) — `notre!` expands it to trees/acre from BAF/FPA/PI exactly as FVS does.
# =============================================================================

using SQLite
using DBInterface

# Every row of `sql` as a Dict{String,Any} keyed by UPPERCASE column name (SQLite NULL stays `missing`); a command the
# database rejects ⇒ RCDSET 2 and nothing. The database is opened READ-ONLY (URI mode=ro, immutable=1): FVSjl only ever SELECTs
# from it and must never create, modify or journal the source file.
function _fia_rows(s::StandState, dbpath::AbstractString, sql::AbstractString)
    # A DSNIN file that does not exist: sqlite3_open makes an empty one and every command fails on it (`no such table`).
    db = startswith(dbpath, "file:") ? SQLite.DB(dbpath) : isfile(dbpath) ? SQLite.DB("file:$(dbpath)?mode=ro&immutable=1") : SQLite.DB()
    try
        return _fia_rows(db, sql)
    catch e
        e isa SQLite.SQLiteException || rethrow()
        rpt_on(s) && rpt_dbs_sqlerr(s, sql, _dbs_openable(dbpath) ? e.msg : "unable to open database file")
        rcdset!(s, 2)
        return nothing
    finally
        SQLite.close(db)
    end
end

function _fia_rows(db::SQLite.DB, sql::AbstractString)
    out = Dict{String,Any}[]
    keys = String[]
    for r in DBInterface.execute(db, sql)
        # The readers walk the columns, so of two with one name (`SELECT *, 5.0 AS FUEL_LITTER`) the later wins; SQLite.jl
        # hands the second out as FUEL_LITTER_1.
        nms = propertynames(r)
        isempty(keys) && (keys = map(nms) do nm
            m = match(r"^(.*)_\d+$", String(nm))
            uppercase(m !== nothing && Symbol(m[1]) in nms ? String(m[1]) : String(nm))
        end)
        d = Dict{String,Any}()
        for (key, nm) in zip(keys, nms)
            v = getproperty(r, nm)
            d[key] = v
            # dbstreesin.f:197 CASE('HABITAT','PV_CODE'): one variable, so the later column of the row wins (a NULL one too)
            (key == "HABITAT" || key == "PV_CODE") && (d["HABITAT|PV_CODE"] = v)
        end
        isempty(out) && (d["|COLS"] = keys)
        push!(out, d)
    end
    return out
end

_fia_present(d, k) = haskey(d, k) && d[k] !== missing && d[k] !== nothing && d[k] != ""          # fsql3_colisnull (fvsqlite3.c:706): an empty text is no value
# Some FVS-ready columns are TEXT-typed but hold numbers (e.g. TREEINIT.SEVERITY3 = "2.0"); live FVS parses
# them with sscanf("%f") (fsql3_colreal), which stops at the first character that is no part of a number; nothing ⇒ the caller's default.
_fia_num(x) = Float64(x)
_fia_num(x::AbstractString) = (m = match(r"^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)", x); m === nothing ? nothing : tryparse(Float64, m[1]))
_fia_f32(d, k, dv) = (_fia_present(d, k) && (v = _fia_num(d[k])) !== nothing) ? Float32(v) : dv
_fia_int(d, k, dv) = (_fia_present(d, k) && (v = _fia_num(d[k])) !== nothing) ? trunc(Int, v) : dv      # fsql3_colint: (int) of a REAL cell
_fia_str(d, k, dv) = _fia_present(d, k) ? strip(string(d[k])) : dv
# fsql3_coltext (dbsqlite/fvsqlite3.c:673-700) into a CHARACTER(mx): INTEGER cell "%d", FLOAT cell "%lf" (both snprintf'd to
# mx−1 characters), TEXT cell its first mx bytes (an empty one = the NULL default), NULL ⇒ the CHAR(0) default — "" here.
function _fia_coltext(d, k, mx::Integer)::String
    _fia_present(d, k) || return ""
    x = d[k]
    x isa Integer && return first(string(x), mx - 1)
    x isa AbstractFloat && return first(Printf.@sprintf("%f", Float64(x)), mx - 1)
    s = String(string(x))
    return ncodeunits(s) <= mx ? s : String(codeunits(s)[1:mx])
end
# fsql3_colint (dbsqlite/fvsqlite3.c:585-610), the reader of every INTEGER column of dbstreesin.f: an INTEGER cell as is, a
# FLOAT cell C-truncated `(int) sqlite3_column_double`, a TEXT cell `sscanf("%d")` (its leading integer), NULL ⇒ the
# default. Not NINT: MEASURED FVSbc_dbfix Fir.20 (CrRatio stored REAL 71.523) ⇒ ICR 71 (FVS_TreeList_Metric PctCr).
function _fia_colint(d, k, dv)
    _fia_present(d, k) || return dv
    x = d[k]
    x isa Integer && return Int(x)
    x isa AbstractFloat && return isfinite(x) ? unsafe_trunc(Int32, x) % Int : dv
    if x isa AbstractString
        m = match(r"^\s*([+-]?\d+)", x)
        return m === nothing ? dv : Int(clamp(parse(BigInt, m.captures[1]), typemin(Int64), typemax(Int64)) % Int32)
    end
    return dv
end

# FIA numeric species codes arrive un-padded from the DB (e.g. "71"), but the FVS species
# tables key on the 3-digit FIA code ("071"). Zero-pad a purely-numeric 1–2 char code to 3
# digits (dbstreesin.f:353-360 auto-pads a 2-char numeric code with a leading '0'); leave
# alpha codes untouched. Without this, every FIA code < 100 mis-resolves to Other-Hardwood.
_fia_spcode(c::AbstractString) = (s = strip(c); (!isempty(s) && all(isdigit, s) && length(s) == 2) ? "0" * s : String(s))

# KODFOR = kod; CALL FORKOD: a code it does not know leaves the forest of the call before
function _dbs_forkod!(s::StandState, kod::Integer)
    prev = s.plot.user_forest_code; ran = s.control.forkod_ran
    kod != 0 && (s.plot.user_forest_code = Int32(kod))
    forkod_errgro!(s, kod)
    s.variant isa Southern && (s.plot.user_forest_code = Int32(kod); sn_forkod!(s.plot, ran ? prev : 0))
    ran && kod != 0 && _forkod_keep!(s, prev)
    return
end

"""
    apply_fia_stand!(s, d)

Map one FVS_STANDINIT_COND/PLOT row `d` (uppercase-keyed Dict) into the stand's
plot/control state — the STDINFO/SITECODE/DESIGN/GROWTH-card equivalent (dbsstandin.f).
"""
function apply_fia_stand!(s::StandState, d::Dict{String,Any})
    p = s.plot; c = s.control
    # DBCN (dbsstandin.f:486-492; metric :562-568): a STANDCN card wins, else the row's STAND_CN, left-adjusted, CHARACTER*40.
    # The non-metric builds opened the case before this, so FVS_Cases keeps the older value (case_cn).
    if isempty(strip(c.stand_cn)) && _fia_present(d, "STAND_CN")
        c.stand_cn = String(first(strip(string(d["STAND_CN"])), 40))
        ke(s, "(T12,'STAND_CN: ',A)", c.stand_cn)
    end
    # STAND_ID (dbsstandin.f:235-239, 496-502): the stand identification unless a STDIDENT card came first
    if isempty(strip(p.stand_id))
        p.stand_id = rpad(first(lstrip(_fia_coltext(d, "STAND_ID", 27)), 26), 26)
        haskey(d, "STAND_ID") && ke(s, "(T12,'STAND_ID: ',A)", rstrip(p.stand_id))
    end
    # INV_YEAR (IY(1)) → first-cycle (start) year
    iy = _dbi(d, "INV_YEAR")
    iy === nothing || (c.cycle_year[1] = Int32(iy); _dbl(s, "INV_YEAR: ", "T34,I6", iy))
    rpt_on(s) && rpt_dbs_stand1(s, d)
    # KODFOR (dbsstandin.f:525-556; metric/vdbsqlite/dbsstandin.f:602-631 the same): the REGION*100+FOREST composite
    # when both are present — KT/WS/SN widen it to RFFDD (×100 + DISTRICT) and KT further to RFFDDCCC (×1000 +
    # COMPARTMENT) — then a present LOCATION overrides it. FORKOD runs on each (and once with KODFOR=0 if neither
    # ran); every call that misses the variant's tables raises FVS03 (io/forkod_errgro.jl; live FVSoc_up LOCATION 515:
    # FVS03 ×2). (An earlier port used the narrow REGION*100+FOREST for every variant: an SN stand without LOCATION
    # then ran forest 8 ⇒ FORFOUND=.FALSE. ⇒ 80106 instead of its RFFDD forest.)
    kod = 0
    if _fia_present(d, "REGION") && _fia_present(d, "FOREST")
        kod = _fia_int(d, "REGION", 0) * 100 + _fia_int(d, "FOREST", 0)
        if s.variant isa Kootenai || s.variant isa WestSierra || s.variant isa Southern
            kod *= 100; _fia_present(d, "DISTRICT") && (kod += _fia_int(d, "DISTRICT", 0))
        end
        if s.variant isa Kootenai
            kod *= 1000; _fia_present(d, "COMPARTMENT") && (kod += _fia_int(d, "COMPARTMENT", 0))
        end
        ke(s, "(T12,' COMPOSITE LOC: ',T32,I8)", kod)
        _dbs_forkod!(s, kod)
    end
    _fia_present(d, "LOCATION") && (kod = _fia_int(d, "LOCATION", 0); _dbl(s, "LOCATION: ", "T32,I8", kod); _dbs_forkod!(s, kod))
    s.control.forkod_ran || forkod_errgro!(s, 0)
    # Fort Bragg (forkod.f CASE 701): a region-7/forest-1 FIA code (composite LOCATION=701) is remapped to
    # NC Uwharrie 81110 (region 8) — forkod runs for every stand, incl. DB input. Without it VOLEQDEF sees
    # region 7 ⇒ no R8 Clark equation ⇒ zero volume. (Shared with kw_stdinfo!.)
    rpt_on(s) && rpt_dbs_stand2(s, d)
    s.variant isa Southern && p.user_forest_code == 0 && sn_forkod!(p)   # no code at all; `_dbs_forkod!` has done the others
    # AGE (IAGE)
    _fia_present(d, "AGE") && (p.stand_age = Int32(_fia_int(d, "AGE", 0)))
    # ASPECT degrees → radians (TRNASP ×0.0174533); SLOPE percent → fraction (PLOT.F77)
    _fia_present(d, "ASPECT") && (p.aspect = _fia_f32(d, "ASPECT", 0f0) * 0.0174533f0)
    _fia_present(d, "ASPECT") && (p.aspect_deg = trunc(Int32, _fia_f32(d, "ASPECT", 0f0)))   # IASPEC=IFIX(ASPECT), initre.f:436
    # A missing/NULL SLOPE or ASPECT keeps what the stand has: a STDINFO value, else GRINIT's default (init.jl _grinit_location!)
    if _fia_present(d, "SLOPE")
        p.slope = max(_fia_f32(d, "SLOPE", 0f0) / 100f0, 0f0)   # trnslo.f:21-22
        p.slope_raw = trunc(Int32, _fia_f32(d, "SLOPE", 0f0))   # ISLOP=IFIX(SLOPE), initre.f:437
    end
    # ELEVATION in hundreds of feet; ELEVFT is feet → ×0.01 (dbsstandin.f:710).
    # ⚠ METRIC DBs (BC/ON) store ELEVATION in METRES: the metric dbsstandin.f (FVSbc_buildDir, header
    # "METRIC-VDBSQLITE") does RSTANDDATA(9) = ELEVATION * MtoFt / 100 (:351) — metres→hundreds-of-feet —
    # while the western VDBSQLITE reader (FVSem_buildDir:303) uses ELEVATION raw (already hundreds-of-ft).
    # jl elevation feeds the BC crown model (CRCON EL·elev + EL2·elev²) and AUTOES, so a raw-metre store is
    # ~30.48× too large. ELEVFT is feet in both readers (metric reader still ×0.01, no MtoFt).
    # ⚠ Gate on a NUMERIC ELEVFT, not mere presence: this FVS-ready DB stores an unset numeric column as an
    # EMPTY STRING (e.g. LD3001 ElevFt="" while Elevation=518 m), which _fia_present() reports as present.
    # A blank/non-numeric ELEVFT would then set elevation=0 and short-circuit the ELEVATION fallback, dropping
    # the real metres value. FVS's dbsstandin treats a null ELEVFT as absent and reads ELEVATION — mirror that.
    # Each overrides only when > 0 (vdbsqlite/dbsstandin.f:644-652 `IF(RSTANDDATA(9).GT.0)` / `IF(RSTANDDATA(33).GT.0.)`):
    # a NULL / ≤0 value keeps the grinit.f default ELEV that init.jl _grinit_location! set before the keywords.
    if _fia_present(d, "ELEVFT") && _fia_num(d["ELEVFT"]) !== nothing
        ef = _fia_f32(d, "ELEVFT", 0f0)
        ef > 0f0 && (p.elevation = ef * 0.01f0)
    elseif _fia_present(d, "ELEVATION") && _fia_num(d["ELEVATION"]) !== nothing
        ev = _fia_f32(d, "ELEVATION", 0f0)
        (s.variant isa BritishColumbia || s.variant isa Ontario) && (ev = ev * 3.280839895f0 / 100f0)  # m → hundreds of ft (BC/ON metric DB)
        ev > 0f0 && (p.elevation = ev)
    end
    # (The grinit.f default ELEV a NULL/≤0 DB elevation keeps is load-bearing: MEASURED EM stand 5332701010661 NULL elev →
    # live grinit ELEV=55 → ESTOCK PN −1.490, PROB1 0.184; with elev 0, PN −0.001, PROB1 0.4996 = 2.7× the trees, and the
    # large-tree DG EM_DGEL·elev + EM_DGEL2·elev² terms. CR grinit ELEV=0 (cr sitset defaults it); SN uses forest_location.)
    # LATITUDE/LONGITUDE (TLAT/TLONG, dbsstandin.f:254-259) — feed the Hopkins bioclimatic
    # index in the eastern crown-width models.
    _fia_present(d, "LATITUDE")  && (p.latitude  = _fia_f32(d, "LATITUDE", p.latitude))
    _fia_present(d, "LONGITUDE") && (p.longitude = _fia_f32(d, "LONGITUDE", p.longitude))
    # STATE/COUNTY (ISTATE/ICNTY, dbsstandin.f:388-395 / 833-840; grinit.f:223-224 default 0) — read by FORTYP's
    # California mixed-conifer test (fortyp.f:1121-1131). jl never read them (both stayed 0).
    _fia_present(d, "STATE")  && (p.state  = Int32(_fia_int(d, "STATE", 0)))
    _fia_present(d, "COUNTY") && (p.county = Int32(_fia_int(d, "COUNTY", 0)))
    # dbsstandin.f:269-274/606-609 (every variant): a non-blank ECOREGION ⇒ ECOREG = ADJUSTL(CECOREG)(:4), CECOREG
    # CHARACTER(10); :471-473/995 a non-null STDORGCD ⇒ ISTDORG as read. Both are read only by FIAVBC's NVB_REGION_CHECK /
    # NVBEQDEF (sitset.f), the NSVB division and the plantation 'P' equations.
    let ce = _fia_coltext(d, "ECOREGION", 10)
        isempty(strip(ce)) || (p.ecoregion = rpad(lstrip(ce), 4)[1:4])
    end
    _fia_present(d, "STDORGCD") && (p.stand_origin = Int32(_fia_int(d, "STDORGCD", 0)))
    # ECOREGION (ecological unit / EUT, e.g. "223Db") → eco_unit. FVS reads it from STANDINIT and adds a
    # per-species ecological-unit DG term (dgf.f EUT categorical coefficients dg_phys_*), plus it drives the
    # montane site/height/estab branches (eco_unit[1]=='M'). Without it the whole EUT DG term is dropped for
    # FIA-DB stands — the FIA/FVS campaign's slice-1 divergence (yellow-poplar large-tree DG ~20% low on a
    # 223Db stand: jl omitted dg_phys_p222 ≈ +0.255 of the −0.344 ln(DDS) deficit). SN-gated: resolve_eco_unit
    # / SNECU is the SOUTHERN ecological-unit table; NE/CS/LS use their own eco-unit handling (left blank as
    # before, a documented follow-up if their FIA differentials show an analogous gap).
    if s.variant isa Southern && _fia_present(d, "ECOREGION")
        # dbsstandin.f:607-620: SN runs HABTYP on the ecoregion (READ(CECOREG,'(I10)',ERR=41) ⇒ 0 for an alpha code; an
        # all-digit one, "0230", is an index into SNECU)
        ceco = strip(_fia_str(d, "ECOREGION", ""))
        p.eco_unit = rpad(resolve_eco_unit(ceco, something(tryparse(Int, ceco), 0)), 10)
        if !isempty(ceco)                        # Ecoregion_LI needs LEN_TRIM > 0 (dbsstandin.f:274)
            dbg_hab_mark!(s)
            habtyp_errors!(s, ceco, "", something(tryparse(Int, ceco), 0))
            s.control.habtyp_done = true
        end
    elseif s.variant isa BritishColumbia && _fia_present(d, "ECOREGION")
        # BC's ECOREGION is the BEC string (e.g. 'CAR-IDFdk3/01'), which bc_habtyp/bc_becset parse to the
        # zone/subzone/series driving the V3 DGCON coefficients (dgf.f ZNKONST/SSKONST). Store it RAW — do
        # NOT route through the SN resolve_eco_unit (which mangles it to a garbage EUT code). Without this the
        # DB path leaves eco_unit blank ⇒ bc_becset DEFAULTS to ICHmw2/01 ⇒ WRONG DGCON for every non-ICH DB
        # stand (e.g. YSM029-271 is IDFdk3: ICH cedar-hemlock coeffs over-predict Pl DG on a dry IDF stand).
        bc_habtyp(_fia_str(d, "ECOREGION", "")) === nothing || (p.eco_unit = rpad(_fia_str(d, "ECOREGION", ""), 10))   # habtyp.f:170: else the BEC stays
    end
    # FVS 79e1b257 (Fiavbc warning adjustment) removed dbsstandin.f's unconditional CALL NVB_REGION_CHECK; the check now
    # runs only from the variant sitset.f under LFIANVB (FIAVBC keyword, fiavbc.jl) ⇒ a DB stand no longer gets the
    # FVS43 ECODIVISION warning (MEASURED new oracle FVScr_up 2463020010690 ECOREGION 321Aj: FVS_Error 3 rows, no FVS43).
    # CPVREF (dbsstandin.f:568-574): PV_REF_CODE > 0 ⇒ WRITE(CPVREF,'(I10)') (PVREF1/6 compare it ADJUSTL'd), ≤0 ⇒ blank.
    if _fia_present(d, "PV_REF_CODE")
        r = _fia_f32(d, "PV_REF_CODE", 0f0)
        p.pv_ref = r > 0f0 ? string(Int(round(r))) : ""
    end
    # dbsstandin.f:579-592 — HABTYP runs for a non-blank PV_CODE (SN with an ECOREGION skips it); only its ERRGRO
    # branches (FVS14/32/33/34) are mirrored here, the habitat itself is resolved below.
    if _fia_present(d, "PV_CODE") && !isempty(strip(_fia_str(d, "PV_CODE", ""))) &&
       !(s.variant isa Southern && _fia_present(d, "ECOREGION"))
        chab = strip(_fia_str(d, "PV_CODE", ""))
        dbg_hab_mark!(s)
        habtyp_errors!(s, chab, strip(p.pv_ref), something(tryparse(Int, chab), 0))   # READ(CHAB,'(I10)',ERR=40)
        if s.variant isa BritishColumbia                    # canada/bc/habtyp.f: a PV_CODE that is a BEC string sets it, any other is error 3
            if bc_habtyp(chab) === nothing; errgro!(s, 3)
            elseif bc_habtyp(_fia_str(d, "ECOREGION", "")) === nothing          # the ECOREGION block comes later
                p.eco_unit = rpad(chab, 10); rpt_on(s) && rpt_becname!(s, chab)
            end
        end
        s.variant isa Southern && (p.eco_unit = rpad(resolve_eco_unit(chab, something(tryparse(Int, chab), 0)), 10))   # sn/habtyp.f PCOM
        s.control.habtyp_done = true
    end
    s.control.ev_x.hab_forkod = true                    # dbsstandin.f:556 IF(KODFOR.EQ.0) CALL FORKOD (before the habitat)
    # The Event Monitor's ICL5/KODTYP (ev_habtype.jl), in dbsstandin.f order: the PV_CODE block (:575-605 — SN with an
    # ECOREGION zeroes both, else KODTYP=ICL5=IFIX(READ(CHAB,'(I10)')); HABTYP; IF(ICL5.LE.0) ICL5=KODTYP), then the
    # ECOREGION block (SN :607-623 the same sequence on the ecoregion; BC metric dbsstandin.f:704-708 zeroes both).
    if _fia_present(d, "PV_CODE")
        chab = String(strip(_fia_str(d, "PV_CODE", "")))
        if s.variant isa Southern && _fia_present(d, "ECOREGION")
            ev_hab_zero!(s)
        elseif !isempty(chab)
            ev_hab_input!(s, chab, something(tryparse(Int, chab), 0), p.pv_ref)
            rpt_on(s) && rpt_dbs_habitat(s, d)
        end
    end
    # The metric reader blank-fills CECOREG before it compares it with NullChar (:320-321): an empty ECOREGION still runs HABTYP.
    if (_fia_present(d, "ECOREGION") && !isempty(strip(_fia_str(d, "ECOREGION", "")))) || (s.variant isa BritishColumbia && haskey(d, "ECOREGION"))
        ceco = String(strip(_fia_str(d, "ECOREGION", "")))
        s.variant isa Southern && (ev_hab_input!(s, ceco, something(tryparse(Int, ceco), 0), p.pv_ref); rpt_on(s) && rpt_dbs_habitat(s, d; eco = true))
        if s.variant isa BritishColumbia                    # metric dbsstandin.f:704-714: HABTYP, whose failure is error 3
            ev_hab_zero!(s); bc_habtyp(ceco) === nothing && errgro!(s, 3); rpt_on(s) && rpt_dbs_bec(s, ceco)
        end
    end
    # PV_CODE (potential-vegetation / habitat-type code, e.g. 531) → habitat_code (KODTYP), the input to
    # habtyp. KT/western: the DG habitat term (KKTYPE→MAPHAB→DGHAB) needs it; site_setup!(::Kootenai) maps
    # KODTYP→KKTYPE. Eastern variants key DG off forest type (habitat-input left a documented gap there), so
    # KT-gated. Live FVSkt reads PV_CODE from the DB automatically; this matches it on the jl side.
    # With a PV_REF_CODE, kt/habtyp.f takes KODTYP from the kt/pvref1.f crosswalk (HABPVR of the full (PV_CODE, PV_REF)
    # match; no full match ⇒ KKTYPE 97) — kt_habitat_kodtyp; without one, the numeric PV_CODE (READ(CHAB,'(I10)')).
    if s.variant isa Kootenai && _fia_present(d, "PV_CODE")
        chab = strip(_fia_str(d, "PV_CODE", ""))
        kod = something(tryparse(Int, chab), 0)                             # READ(CHAB,'(I10)',ERR=40) ⇒ 0
        p.habitat_code = Int32(isempty(chab) ? kod : kt_habitat_kodtyp(chab, strip(p.pv_ref), kod)[1])
    end
    # BM (region-6): PV_CODE is the ALPHA plant-community code (e.g. "CWF312"), decoded to the KODTYP index
    # into BM_PCOML by habtyp/HBDECD. Without it, bm_sitset! gets no ECOCLS row ⇒ SDIDEF=0 ⇒ stand_sdimax=0 ⇒
    # bm/morts.f's "SDIMAX<5 ⇒ kill ALL trees" fires and the stand COLLAPSES to 0 TPA at cycle 1 (cycle-0-only
    # sweeps never caught this). Match live FVSbm, which reads PV_CODE and HBDECDs it to the PCOML index.
    # A row without a PV_CODE (dbsstandin.f:577 skips HABTYP) keeps the habitat of STDINFO or of an earlier read; the default is given by
    # initre.f:384-388, only while KODTYP is 0. So a second STANDSQL or STANDIN with a few columns does not touch it.
    hab_keep = s.control.habtyp_done && isempty(strip(_fia_present(d, "PV_CODE") ? _fia_str(d, "PV_CODE", "") : ""))
    if s.variant isa BlueMountains && !hab_keep
        pv = _fia_present(d, "PV_CODE") ? String(strip(_fia_str(d, "PV_CODE", ""))) : ""
        # bm/habtyp.f: when PV_REF_CODE is present, PVREF6 crosswalks (PV_CODE, PV_REF_CODE) → the canonical
        # PCOML code BEFORE the HBDECD/PCOML match (e.g. "CJG111"/622 → "CPG111"). A raw FIA PV code not in
        # PCOML would otherwise fall through to the CWG113 default (SDIMAX 395 vs 166) ⇒ under-thinning (#140).
        # No PV_REF_CODE ⇒ the raw PV code is matched directly (PVREF6 is not called).
        # ★ pvref6.f BLANKS KARD2 on entry (line 2577) and sets it to HABPVR only on a FULL (pv AND ref) match
        # (EXIT at 2586); ANY unmatched (pv,ref) pair returns BLANK, NOT the raw pv. So when PVREF6 is invoked
        # (pvr>0) and no full match exists, the habitat is UNRESOLVED → sitset's CWG113 default (SDIMAX≈433 for a
        # PP/DF stand), NOT the raw code's ecoclass. jl previously KEPT the raw pv on no-match: e.g. CDG111/653 has
        # no PVREF6 row (CDG111 exists only for refs 604/622/639/640), so live blanks it → CWG113 433, but jl kept
        # CDG111 → SDIMAX 278/351 ⇒ jl OVER-thins (#140 over-thin case, measured: 504530915126144 −52% TPA by 2097
        # vs live; live ZZPVREF out=BLANK, ZZMORTS SDIMAX=433). Assign unconditionally — mapped is "" on no-match.
        if !isempty(pv) && _fia_present(d, "PV_REF_CODE")
            pvr = Int(round(_fia_f32(d, "PV_REF_CODE", 0f0)))
            if pvr > 0
                pv = bm_pvref6(pv, string(pvr))   # PVREF6 blanks on no-match (mapped=="")
            end
        end
        hc = 0
        if !isempty(pv)
            hc = hbdecd(pv, something(tryparse(Int, pv), 0), BM_PCOML)     # a numeric PV_CODE in 1..NPA is the index
        end
        # bm/habtyp.f:67-69 — a MISSING or UNRESOLVED habitat defaults to CWG113 = KODTYP 79 (measured live
        # ICL5=79 on habitat-less FIA stands). jl previously left habitat_code at 1 here ⇒ the DF small-tree
        # SMCON picked SMHAB(2,2)=−0.337 instead of the neutral SMHAB(1,·)=0 ⇒ ~6% DF DG under-shoot ⇒ the #140
        # self-thin under-kill (9:2 skew). Setting 79 makes the DF small-tree DDS bit-exact vs live.
        p.habitat_code = Int32(hc == 0 ? 79 : hc)
    end
    # CI (ci/habtyp.f:44-75 via dbsstandin.f:579-592): with a PV_REF_CODE, PVREF4 crosswalks the (PV_CODE text,
    # PV_REF_CODE) pair to the CI habitat KODTYP; a pair PVREF4 does not know (FVS34/33/32) keeps the grinit default
    # ICINDX=21 (habitat 260). Without a reference code KODTYP = the PV_CODE's integer value. jl used "PV_CODE mod
    # 1000" instead — the 9999999 "no habitat" sentinel became habitat 999 and unknown pairs (45101/494) a real
    # code (MEASURED FVSci_g16: 3369538010690 9999999/491 and 12276084010690 45101/494 both "MAPPED TO 260").
    if s.variant isa CentralIdaho
        pvs = _fia_present(d, "PV_CODE") ? String(strip(_fia_str(d, "PV_CODE", ""))) : ""
        if !isempty(pvs)
            kod, _, lpvxxx = ci_habitat_kodtyp(pvs, strip(p.pv_ref), something(tryparse(Int, pvs), 0))
            p.habitat_code = Int32(lpvxxx ? 0 : kod)
        end
    end
    # EC (region-6, Wykoff-DDS): PV_CODE is the ALPHA plant-association code (e.g. "CDG131"). The STDINFO
    # KEYWORD path was fixed in 70535053 (ec_hbdecd), but the FIA-DB PV_CODE column had no reader branch ⇒
    # habitat_code stayed 0 ⇒ ec_sitset! grew every FIA stand on the poor default site (measured live vs jl,
    # CN 1143082551290487: live SDI MAX 530..629 per species vs jl uniform 331). ec/habtyp.f PVREF6-crosswalks
    # (PV_CODE,PV_REF_CODE)→HABPVR then HBDECDs it to the KODTYP index into EC_PCOML. PV_CODE priority.
    if s.variant isa EastCascades
        pv = _fia_present(d, "PV_CODE") ? String(strip(_fia_str(d, "PV_CODE", ""))) : ""
        pvref = ""
        if _fia_present(d, "PV_REF_CODE")
            r = _fia_f32(d, "PV_REF_CODE", 0f0); r > 0f0 && (pvref = string(Int(round(r))))
        end
        if !isempty(pv)
            hc = ec_habitat_kodtyp(pv, pvref)
            hc != 0 && (p.habitat_code = Int32(hc))
        end
    end
    # CA (region-5/6, Wykoff-DDS): PV_CODE is the ALPHA plant-association / ecoclass code (e.g. "CDH524").
    # For R6 forests (KODFOR≥600 — ~99.7% of CA's FIA population, LOCATION 610/611) ca/habtyp.f PVREF6-
    # crosswalks (PV_CODE,PV_REF_CODE)→HABPVR then HBDECDs it to the KODTYP index into CA_PCOML that
    # ca_sitset! consumes. Without it habitat_code stays 0 ⇒ ca_sitset! defaults to CWC221 (SDImx 815)
    # instead of the stand's ecoclass (CDH524/641 → CDS511 → 635), inflating the BA-weighted SDIMAX ~1.3×
    # so the density self-thin under-fires ⇒ dense stands keep too much TPA (measured live vs jl; cyc0/ref
    # stands never caught it — cat01's habitat resolves to the benign CWC221 default). PV_CODE priority.
    # (R5 forests <600 use the ca/pvref5.f + R5HABT path, which jl's R6-only ca_sitset! does not implement —
    #  only ~6 CA FIA stands, left at the CWC221 default as before.)
    # OC links the same ca/habtyp.f + ca/pvref6.f + ca/ecocls.f (oc/sitset.f = ca/sitset.f's R6 branch).
    if (s.variant isa CentralCalifornia || s.variant isa OregonCoast) && Int(p.user_forest_code) >= 600
        pv = _fia_present(d, "PV_CODE") ? String(strip(_fia_str(d, "PV_CODE", ""))) : ""
        pvref = ""
        if _fia_present(d, "PV_REF_CODE")
            r = _fia_f32(d, "PV_REF_CODE", 0f0); r > 0f0 && (pvref = string(Int(round(r))))
        end
        if !isempty(pv)
            hc = ca_habitat_kodtyp(pv, pvref)
            hc != 0 && (p.habitat_code = Int32(hc))
        end
    end
    # NC (Klamath, region-6/NE-California Wykoff-DDS): PV_CODE is the ALPHA plant-association code (e.g.
    # "HTS121"). For NC's R6 forests (611 Siskiyou = IFOR 4, 712 BLM Coos Bay = IFOR 7) nc/habtyp.f
    # PVREF6-crosswalks (PV_CODE,PV_REF_CODE)→HABPVR (no ref ⇒ the raw code) then HBDECDs it to the KODTYP
    # index into NC_PCOML that nc_sitset! consumes to seed the ECOCLS per-species SDImax. Without it
    # habitat_code stays 0 ⇒ nc_sitset! rode a provisional uniform default (~720) instead of the ecoclass
    # (CWC221 default → DF 815 + C6 fan capped at 850 = live's "SDI MAX 850 850 815 850..."; a real PA → its
    # own RSDI). MEASURED live vs jl, CN 1127525637290487. PV_CODE priority (nc/habtyp.f).
    if s.variant isa Klamath && Int(p.user_forest_code) in (611, 712, 8103, 8105)   # 8103/8105 → 611 (nc/forkod.f)
        pv = _fia_present(d, "PV_CODE") ? String(strip(_fia_str(d, "PV_CODE", ""))) : ""
        pvref = ""
        if _fia_present(d, "PV_REF_CODE")
            r = _fia_f32(d, "PV_REF_CODE", 0f0); r > 0f0 && (pvref = string(Int(round(r))))
        end
        if !isempty(pv)
            hc = nc_habitat_kodtyp(pv, pvref)
            hc != 0 && (p.habitat_code = Int32(hc))
        end
    end
    # SO (region-6/NE-California, Wykoff-DDS): PV_CODE is the ALPHA plant-association code (e.g. "CWS313").
    # For SO's R6 forests (601/602/620 = IFOR 1-3, 799 = IFOR 10; reservation 7710/7711 → 602) so/habtyp.f
    # PVREF6-crosswalks (PV_CODE,PV_REF_CODE)→HABPVR (no ref ⇒ the raw code) then HBDECDs it to the KODTYP
    # index into SO_PCOML that so_sitset! consumes to seed the site species' ecoclass SDImax. Without it
    # habitat_code stays 0 ⇒ so_sitset! rode the CPS111 default RSDI (285) for EVERY stand instead of the
    # stand's own PA (CWS313 → 810), so on a non-default PA the SDIMAX was ~2.8× wrong (measured live vs jl,
    # CN 24397775010900) — most SO alpha stands crosswalk to CPS111 (=default) so were already right; the
    # minority on other PAs self-thinned at the wrong level. PV_CODE priority (SO habtyp.f:206).
    if s.variant isa SouthCentralOregon && Int(p.user_forest_code) in (601, 602, 620, 799, 7710, 7711)
        pv = _fia_present(d, "PV_CODE") ? String(strip(_fia_str(d, "PV_CODE", ""))) : ""
        pvref = ""
        if _fia_present(d, "PV_REF_CODE")
            r = _fia_f32(d, "PV_REF_CODE", 0f0); r > 0f0 && (pvref = string(Int(round(r))))
        end
        if !isempty(pv)
            hc = so_habitat_kodtyp(pv, pvref)
            hc != 0 && (p.habitat_code = Int32(hc))
        end
    end
    # PN/WC (region-6, ORGANON vwc/morts.f): PV_CODE is the ALPHA plant-association code (e.g. "CHS512"),
    # decoded to the KODTYP index into PN_PCOML/WC_PCOML by habtyp/PVREF6/HBDECD. Without it habitat_code
    # stays 0 ⇒ pn_sitset!/wc_sitset! fall back to the PA default (PN CHS133 SDIDEF 1606→FORMAX 950; WC
    # CFS551 815) instead of the stand's ecoclass SDIDEF (e.g. CHS512 → 485). SDICAL's weighted SDIMAX then
    # runs ~2× high, so vwc/morts.f's SDI density self-thin (the integer-PASS loop, morts.f:456-500) never
    # fires and the stand keeps ~3-4× too much TPA at cycle 1 (measured live vs jl on dense over-max-SDI FIA
    # stands; cyc0/ref-stand sweeps never caught it — the ref stands' habitat resolves to a benign default).
    # Match live FVSpn/FVSwc, which read PV_CODE and PVREF6/HBDECD it to the PCOML index.
    # OP (op/habtyp.f == pn/habtyp.f, op/pvref6.f == pn/pvref6.f byte-identical): same PCOML/PVREF6 decode as PN.
    if (s.variant isa PacificNorthwest || s.variant isa WestCascades || s.variant isa Olympic) && !hab_keep
        pv = _fia_present(d, "PV_CODE") ? String(strip(_fia_str(d, "PV_CODE", ""))) : ""
        pvref = ""
        if _fia_present(d, "PV_REF_CODE")
            r = _fia_f32(d, "PV_REF_CODE", 0f0)
            r > 0f0 && (pvref = string(Int(round(r))))
        end
        if !isempty(pv) || !isempty(pvref)
            hc = s.variant isa WestCascades ? wc_habitat_kodtyp(pv, pvref) : pn_habitat_kodtyp(pv, pvref)
            p.habitat_code = Int32(hc)
        end
    end
    # EM/UT/TT/IE (western, habitat-type-group DG): read PV_CODE (KODTYP) like CI/KT/BM. These variants'
    # DG constant + mortality ITYPE key off a habtyp(KODTYP) map (em_habtyp/ut_habtyp/tt_habtyp/ie_habtyp),
    # but the FIA reader never set habitat_code for them ⇒ it defaulted to 0/1 ⇒ WRONG habitat vs live.
    # Live e.g. FVSem prints "HABITAT TYPE MAPPED TO 470 ... PV_REF_CODE WAS IGNORED" (PV_CODE priority).
    # A 5-digit PV_CODE (e.g. 41780 = 2-digit state prefix + 3-digit habitat) → 780 = 41780 mod 1000; the
    # 3-digit code (470/310) is used directly. PV_REF_CODE is the fallback. Each variant's site_setup! then
    # maps habitat_code → habitat_input via its own habtyp. Confirmed live bug on EM stand 12344705010690
    # (live habitat 470, jl was defaulting to 1).
    # TT/UT (tt/habtyp.f = ut/habtyp.f :152-228, see r4_habitat_itype): with a PV_REF_CODE, PVREF4 crosswalks the
    # (PV_CODE, ref) pair to an R4HABT code (blank ⇒ FVS34/33/32 and ITYPE 0); CRDECD then matches the code TEXT
    # against R4HABT — whose entries carry the 2-digit state prefix ('41734') — then the IHB ≤ NR4 sequence-number
    # fallback. jl stripped the prefix (41734 → 734), which R4HABT never contains ⇒ ITYPE 0 on every TT/UT FIA
    # stand, and unknown pairs fell back to the raw PV_REF_CODE (MEASURED FVStt_g16 2780339010690: "HABITAT TYPE
    # CODE USED IN THIS PROJECTION IS 41734"; FVSut_g16 434219452489998 FVS33+FVS32 ⇒ default).
    # habitat_code = the R4HABT code of ITYPE, which tt_habtyp/ut_habtyp map back to ITYPE in site setup.
    # A NULL/blank PV_CODE with a PV_REF_CODE: dbsstandin.f:577 skips HABTYP; initre.f:384-388 then calls it with a BLANK
    # KARD2, and tt/ut habtyp.f:156-165 gate PVREF4 AND CRDECD on `I2-I1.GT.0` (a ≥2-character code) ⇒ KODTYP=ITYPE=0
    # (the IHB=IFIX(0) fallback keeps 0) — the reference code is never consulted, exactly as with no PV data at all.
    # MEASURED FVSut_up / FVStt_up vs jl (2026-12-21): 4 UT + 4 TT PV_REF-only FIA stands bit-exact 6/6 cycles
    # (fixtures west_sweep/ut_4852011010690, tt_657339714126144; ut_198874036020004 = the 2-char PV_CODE 'NA' + ref 416).
    if (s.variant isa Teton || s.variant isa Utah) && _fia_present(d, "PV_CODE")
        pvs = String(strip(_fia_str(d, "PV_CODE", "")))
        if !isempty(pvs)
            itype, _ = r4_habitat_itype(pvs, strip(p.pv_ref), something(tryparse(Int, pvs), 0))
            p.habitat_code = Int32(itype > 0 ? TT_R4HABT_CODE[itype] : 0)
        end
    end
    if (s.variant isa EasternMontana || s.variant isa InlandEmpire) && !hab_keep
        hc = 0
        isie = s.variant isa InlandEmpire
        pvref = _fia_present(d, "PV_REF_CODE") ? Int(round(_fia_f32(d, "PV_REF_CODE", 0f0))) : 0
        # ★#143 (IE): ie/pvref1.f crosswalks the (PV_CODE, PV_REF_CODE) PAIR → HABPVR and takes PRECEDENCE whenever
        # a reference code is present (habtyp.f:91). A full match yields the habitat; a present-but-UNRECOGNIZED pair
        # (e.g. PV_CODE "ABR8" + ref 639, 4/5 IE sweep stands) defaults to 260 — NOT the raw reference code. jl's old
        # bug fell back to the raw PV_REF_CODE (639) ⇒ ESTOCK ihab 11 (GF-dominant) vs live's ihab 3 (DF/PP) ⇒ AUTOES
        # over-establishment. MEASURED vs live esplt2.f/habtyp.f (ihab/MYGRUP/OCURHT/OCURNF/PADV all match at ihab 3).
        # ★ IE: when a PV_REF_CODE is present (CPVREF≠blank), ie/habtyp.f calls PVREF1 which BLANKS KARD2 and zeros
        # KODTYP UNLESS it finds a full (PV_CODE,PV_REF) match. On a non-match the subsequent HBDECD therefore sees a
        # BLANK code ⇒ default 260 — the oracle does NOT re-try the bare PCOML string match NOR the raw numeric
        # PV_CODE. So gate BOTH fallbacks below on `!(isie && pvref>0)`: for an IE stand with a ref, only ie_pvref1's
        # result counts, else default 260. (CWS422/626 → jl formerly fell back to ie_pa_habitat_code=520; 41691/401 →
        # jl formerly %1000-stripped to 691. MEASURED vs FVSie_g16 habtyp.f+pvref1.f: both default to 260.)
        ie_ref_present = isie && pvref > 0
        # EM: em/habtyp.f calls PVREF1 whenever a PV reference code is present (CPVREF≠blank); only a full
        # (PV_CODE, PV_REF_CODE) match in em/pvref1.f resolves the habitat, anything else defaults to 260 —
        # the raw PV code is NOT used (jl fed 130 straight to em_habtyp ⇒ IEMTYP ≠ live 29 ⇒ wrong EMMD fuel
        # models, 474157097489998 fire flame 5.03 vs live 1.95).
        em_ref_present = s.variant isa EasternMontana && pvref > 0 && _fia_present(d, "PV_CODE")
        if em_ref_present
            hc = em_pvref1_kodtyp(_fia_str(d, "PV_CODE", ""), pvref)
            # dbsstandin.f:590 ICL5 = KODTYP = IFIX(numeric PV_CODE) BEFORE HABTYP remaps KODTYP — the DGCONS
            # habitat (rcon.f IDTYPE) keys off this RAW code, not the PVREF1/default IEMTYP (live 474157097489998:
            # KODTYP 130 → 260 for FMCFMD, but DG on IHCODE(130)).
        end
        # dbsstandin.f:590-593 (EVERY stand with a PV_CODE, ref or not): ICL5 = KODTYP = IFIX(numeric PV_CODE) BEFORE
        # HABTYP translates KODTYP; em/habtyp.f never touches ICL5, and `IF(ICL5.LE.0) ICL5=KODTYP` only fires for a
        # non-numeric code (READ …'(I10)' ERR ⇒ 0). ICL5 is "the actual input habitat code" (grinit.f:200): rcon.f's
        # DGCONS IDTYPE and esplt2.f's AUTOES habitat bracket (IHTYPE) both key off it, not the translated KODTYP.
        # MEASURED FVSem_g16: 3006831010690 PV_CODE 9999999 (→ habitat 260) runs ESTAB with ISER 5 (bracket(9999999)
        # = group 16, the AF series), 2999215010690 PV_CODE 356 (→ 250) with bracket(356) = group 4.
        if s.variant isa EasternMontana && _fia_present(d, "PV_CODE")
            raw = tryparse(Int, strip(_fia_str(d, "PV_CODE", "")))      # READ(CHAB,'(I10)'): integer text only
            (raw !== nothing && 0 < raw < typemax(Int32)) && (s.control.icl5 = Int32(raw))
        end
        # ★ ESTAB ICL5 fix: for IE a 6-char plant-association PV_CODE is decoded by ie/habtyp.f's PCOML block
        # (dbsstandin.f DB path keeps KARD2 as the alpha code ⇒ HBDECD→NITYPE→ICL5=JTYPE(NITYPE)), INDEPENDENT
        # of PV_REF_CODE. That North-Idaho code (NOT pvref1's HABPVR, NOT the MTYPE growth code) is what
        # esplt2.f/estab.f key the AUTOES habitat bracket off. MEASURED FVSie_g16 645170890126144 (PV_CODE
        # CWS821, ref 627): ICL5=590=JTYPE(55) (growth KODTYP 510), ESTOCK IHAB=5. jl formerly stored the MTYPE/
        # pvref1 code (510) ⇒ estab bracket group 6 (SHAB −0.06) vs the oracle's group 5 (SHAB +0.54), a −0.60
        # stocking logit that under-produced AUTOES ingrowth ~100 TPA/cycle. Growth is invariant: ie_habtyp(590)
        # == ie_habtyp(510) == ITYPE 12 (MTYPE codes are the canonical JTYPE representative of each ITYPE group),
        # so the DG/site path re-derives the identical habitat_input. Take precedence for any recognized 6-char code.
        if isie
            ni = ie_pa_ni_code(_fia_str(d, "PV_CODE", ""))
            ni != 0 && (hc = ni)
        end
        if hc == 0 && ie_ref_present
            # ★ ESTAB ICL5 (numeric+ref path): ie/pvref1.f gives the HABPVR *intermediate* KODTYP (e.g.
            # PV_CODE 508 / ref 110 → 506). For a NUMERIC PV_CODE the oracle's dbsstandin.f then stores
            # ICL5 = the FINAL MTYPE-mapped KODTYP (dbsstandin.f:590-593: ICL5=KODTYP; CALL HABTYP zeros ICL5
            # on the numeric path since habtyp.f:125 sets ICL5 only inside the 6-char/PCOML alpha block; then
            # `IF(ICL5.LE.0) ICL5=KODTYP` ⇒ ICL5 = the projection code 510 the .out reports "MAPPED TO 510").
            # esplt2.f keys the AUTOES habitat bracket off ICL5, so the estab IHAB comes from 510 (IHAB 6), NOT
            # the pvref1 intermediate 506 (IHAB 8). jl stored 506 ⇒ estab bracketed to IHAB 8 ⇒ PP occupancy
            # (OCURHT) opened at 8 that is closed by the correct habitat's species-probs ⇒ a spurious fast-growing
            # ponderosa cohort on bare stands (measured FVSie_g16 estab-debug: over-stand ICL5→IHAB=6; jl→8). Apply
            # ie_estab_kodtyp (= habtyp.f:134-147 MTYPE remap). GROWTH IS PROVABLY INVARIANT: ie_estab_kodtyp(x) =
            # MTYPE[ie_habtyp(x)] is the canonical JTYPE representative of x's ITYPE ⇒ ie_habtyp(ie_estab_kodtyp(x))
            # == ie_habtyp(x) (ie_habtyp(506)==ie_habtyp(510)==ITYPE 12), so the DG/site path is unchanged. The 6-char
            # ALPHA path (ie_pa_ni_code above) already stores ICL5=JTYPE (habtyp.f:125) and must NOT be remapped.
            pv = ie_pvref1(_fia_str(d, "PV_CODE", ""), pvref)
            hc = pv == 0 ? 0 : ie_estab_kodtyp(pv)
        end
        # PV_CODE as a 6-char plant-association string given directly (ie/habtyp.f PCOML path, e.g. "CDS715"→260).
        # NOT run when a ref was present (PVREF1 already blanked KARD2 ⇒ no PCOML retry).
        if hc == 0 && isie && !ie_ref_present && _fia_present(d, "PV_CODE")
            hc = ie_pa_habitat_code(_fia_str(d, "PV_CODE", ""))
        end
        # numeric PV_CODE (5-digit 41780 → 780; 3-digit used directly). The FIA "not collected" sentinel
        # 9999999 (and any ≥6-digit value) is NOT a habitat code: ie/habtyp.f HBDECD fails to recognize it ⇒
        # the code is unrecognized ⇒ the default habitat (below), NOT 9999999%1000=999 (ITYPE 30). The %1000
        # strip is only for a genuine 5-digit state-prefixed code (41780 → 780).
        # NOT run for an IE stand with a ref present (PVREF1 zeroed KODTYP ⇒ the raw numeric value is discarded).
        if hc == 0 && !ie_ref_present && !em_ref_present && _fia_present(d, "PV_CODE")
            pvc = Int(round(_fia_f32(d, "PV_CODE", 0f0)))
            if pvc < 100000
                # EM/UT/TT strip a 2-digit state prefix (41780 → 780); IE does NOT — ie/habtyp.f keeps the raw
                # KODTYP, and a >999 value is out of range ⇒ default 260 (MEASURED 41691 → 260, NOT 691).
                !isie && pvc > 999 && (pvc = pvc % 1000)
                # IE: mirror dbsstandin.f/habtyp.f — the ESTAB ICL5 for a NUMERIC PV_CODE is the FINAL
                # MTYPE-mapped KODTYP (see the pvref1 branch above), not the raw code. Growth-invariant.
                (10 <= pvc <= 999) && (hc = isie ? ie_estab_kodtyp(pvc) : pvc)
            end
        end
        # Unresolved habitat: IE ⇒ live default habitat 260 (ie/habtyp.f: an out-of-range/unrecognized KODTYP
        # leaves ITYPE at the grinit default 4, then KODTYP=MTYPE(4)=260 — the ".out" "HABITAT TYPE WILL BE
        # MAPPED TO 260"). This default is UNCONDITIONAL for IE (matches FVS, which always ends KODTYP=MTYPE(ITYPE));
        # without it a no-PV/sentinel-PV IE stand kept habitat_code=999 (ITYPE 30) or 0, so AUTOES (ie_estab_kodtyp)
        # picked the wrong climax species (ES/AF vs DF/PP) ⇒ half-height regen establishment ⇒ the D2 growth deficit.
        # EM ⇒ 0 (em/habtyp.f label-21 default, below). (UT/TT never reach this block — see the r4_habitat_itype branch.)
        # EM: a PV_REF_CODE with NO PV_CODE is not a habitat either — em/habtyp.f:84-104 runs PVREF1 on the blank KARD2,
        # (.NOT.LPVCOD).AND.LPVREF ⇒ ERRGRO 33 + label 21 default (IEMTYP=ITYPE=29, "HABITAT TYPE CODE USED … IS 260").
        # MEASURED FVSem_up FIA 303115292489998 (PV_REF_CODE 112, no PV_CODE): live SITEAR CW 62 / DF 51 (ITYPE 4); jl read
        # 112 as the habitat ⇒ ITYPE 1 ⇒ CW SI 44 ⇒ cottonwood DG −15% from cycle 1.
        hc == 0 && isie && (hc = 260)
        hc != 0 && (p.habitat_code = Int32(hc))
    end
    # FORKOD phase-3 default (forkod.f:540-546, mirrored from kw_stdinfo!): fill any geo field the
    # DB left at 0 from the national-forest table. FVS runs forkod BEFORE the DB overrides, and the
    # DB overrides elevation ONLY when >0 (dbsstandin.f:647) — so a null/≤0 ELEVATION keeps the
    # forest default (e.g. LOCATION 80215 → forest 802 → 12.0 hundred-ft, live-confirmed). That
    # elevation drives the Hopkins index for hardwood open-grown crowns, so without it HI (and the
    # reported CCF) drift. Southern-gated: the SN forest_location table is keyed by KODFOR÷100 the
    # same way kw_stdinfo! keys it; NE/CS/LS use a different forkod keying (left as a follow-up).
    # ON (canada/on/forkod.f, called by dbsstandin.f:618 BEFORE the DB LATITUDE/LONGITUDE overrides): a code outside
    # JFOR keeps the grinit.f IFOR=9 (⇒ KODFOR=JFOR(9)=915); KODFOR 915/916 sets TLAT=46.78, TLONG=92.11, ELEV=16 where
    # still 0. The FVSDataHardwood LD3001 stand (Region 9, Forest 15) has LATITUDE but no LONGITUDE ⇒ live TLONG=92.11
    # (Hopkins index of the open-grown hardwood crown width ⇒ CCF); jl left 0.
    if s.variant isa Ontario && (Int(p.user_forest_code) in (915, 916) ||
                                 !(Int(p.user_forest_code) in (902, 903, 904, 906, 907, 909, 910, 913, 924)))
        p.latitude  == 0f0 && (p.latitude  = 46.78f0)
        p.longitude == 0f0 && (p.longitude = 92.11f0)
        p.elevation == 0f0 && (p.elevation = 16f0)
    end
    if s.variant isa Southern
        lat0, long0, elev0 = forest_location(s.coef, div(Int(p.user_forest_code), 100))
        p.latitude  == 0f0 && (p.latitude  = lat0)
        p.longitude == 0f0 && (p.longitude = long0)
        p.elevation == 0f0 && (p.elevation = elev0)
    end
    # NE/CS/LS/AK: the same dbsstandin.f:543-556 FORKOD fill from the DB forest's defaults. It must happen HERE, not only at
    # site setup with the final KODFOR: a later STDINFO's FORKOD (initre.f:887-890) finds the fields non-zero and keeps them.
    # MEASURED FVSne_up 17955726010661 (LOCATION 922, NULL elevation) + STDINFO 919: ELEV = 922's 20, not 919's 17 — the
    # Hopkins index of the open-grown crown width (ls/cwcalc.f:95) ⇒ every CrWidth (jl had 17). Each fill touches only
    # zero fields, so the site-setup call that follows is then a no-op for them.
    v = s.variant
    v isa Northeast ? ne_forkod_defaults!(s) : v isa CentralStates ? cs_forkod_defaults!(s) :
        v isa LakeStates ? ls_forkod_defaults!(s) : v isa SoutheastAlaska ? ak_forkod!(p) : nothing
    # Sampling design (DESIGN card): BAF / FPA / BRK / IPTINV / NONSTK / SAMWT / GROSPC
    # ON (canada/on dbsstandin.f:357-376, METRIC reader): BASAL_AREA_FACTOR <0 (inverse fixed-plot size, per ha) is
    # /HAtoACR, ≥0 (m²/ha) is *M2pHAtoFT2pACR; INV_PLOT_SIZE /HAtoACR; BRK_DBH (cm) *CMtoIN — so notre.f expands the
    # per-plot TREE_COUNT to trees/ACRE itself (PROB = count·(−BAF)/PI). (TREE_COUNT is NOT converted.)
    on_db = s.variant isa Ontario || s.variant isa BritishColumbia   # both METRIC dbsstandin.f builds (canada/bc too)
    if _fia_present(d, "BASAL_AREA_FACTOR")
        b = _fia_f32(d, "BASAL_AREA_FACTOR", 0f0)
        on_db && (b = b < 0f0 ? b / 2.471f0 : b * 4.3560773f0)
        p.baf = b
    end
    _fia_present(d, "INV_PLOT_SIZE")     && (p.fixed_plot_inv = _fia_f32(d, "INV_PLOT_SIZE", 0f0) / (on_db ? 2.471f0 : 1f0))
    _fia_present(d, "BRK_DBH")           && (p.min_dbh_var_plot = on_db ? _fia_f32(d, "BRK_DBH", 0f0) * 0.3937f0 :
                                                                          _fia_f32(d, "BRK_DBH", p.min_dbh_var_plot))
    _fia_present(d, "NUM_PLOTS")         && (p.points_inv = Int32(_fia_int(d, "NUM_PLOTS", 1)); s.control.iptinv_set = true)
    _fia_present(d, "NONSTK_PLOTS")      && (p.nonstockable = Int32(_fia_int(d, "NONSTK_PLOTS", 0)); s.control.nonstk_set = true)
    _fia_present(d, "SAM_WT")            && (p.sample_weight = _fia_f32(d, "SAM_WT", p.sample_weight))
    # GROSPC: STK_PCNT (1..100 → ÷100) if given (dbsstandin.f:765-770); otherwise GROSPC stays unset and INITRE's end
    # (finalize_design!, initre.f:350-357) computes (PI−NONSTK)/PI once IPTINV/NONSTK are final (the counted IPTKNT/NSTKNT
    # when the DB gives no NUM_PLOTS/NONSTK_PLOTS).
    if _fia_present(d, "STK_PCNT")
        g = _fia_f32(d, "STK_PCNT", 1f0)
        (g > 1f0 && g <= 100f0) && (g *= 0.01f0)
        (g > 0f0 && g <= 1f0) && (p.gross_space = g)
    end
    # Growth calibration transition/measurement (GROWTH card: IDG/FINT/IHTG/FINTH/FINTM).
    # DG_TRANS=1 ⇒ the DG field is a PAST diameter (not an increment) measured DG_MEASURE yrs ago.
    _fia_present(d, "DG_TRANS")     && (c.growth_idg   = Int32(_fia_int(d, "DG_TRANS", 0)))
    # dbsstandin.f:700-703 / :709-711: DG_MEASURE / HTG_MEASURE replace FINT / FINTH only when > 0 (else the
    # variant default stays); MORT_MEASURE always replaces FINTM but ≤ 0 ⇒ 5 (:715-718).
    # The metric reader takes the three periods as whole numbers (metric/vdbsqlite/dbsstandin.f:398-410 fsql3_colint ⇒ 9.9 is 9).
    period(n) = (v = _fia_f32(d, n, 0f0); on_db ? trunc(v) : v)
    if _fia_present(d, "DG_MEASURE")
        v = period("DG_MEASURE"); v > 0f0 && (c.growth_fint = v)
        c.dbs_ifint = trunc(Int32, c.growth_fint)          # dbsstandin.f:702 IFINT = IFIX(FINT)
    end
    # The FIA-DB DG_TRANS/DG_MEASURE pair IS a GROWTH card — mark growth_dg_set so the DG calibration
    # NORMALIZES the observed increment by YR/FINT (simulate.jl:47 gates dgscale on growth_dg_set). Without it,
    # a non-native FINT (e.g. the 9-yr FIA remeasurement) is NOT scaled ⇒ the DGSCOR self-calibration over-fits
    # (loblolly COR 0.98→0.34, matching FVS's fort.13 raw scale 1.411 once set). Only when a measured-DG col present.
    (_fia_present(d, "DG_TRANS") || _fia_present(d, "DG_MEASURE")) && (c.growth_dg_set = true)
    _fia_present(d, "HTG_TRANS")    && (c.growth_ihtg  = Int32(_fia_int(d, "HTG_TRANS", 0)))
    if _fia_present(d, "HTG_MEASURE")
        v = period("HTG_MEASURE"); v > 0f0 && (c.growth_finth = v)
        c.growth_ifinth = trunc(Int32, c.growth_finth)          # dbsstandin.f:711 IFINTH = IFIX(FINTH)
    end
    if _fia_present(d, "MORT_MEASURE")
        v = period("MORT_MEASURE"); c.growth_fintm = v <= 0f0 ? 5f0 : v
    end
    # SITE_SPECIES (ISISP) + SITE_INDEX (SITEAR): assign to the site species only if given, else to all
    # species (dbsstandin.f:841). A SITE_INDEX ≤ 7 is a DUNNING site-CLASS code, NOT a site index in feet
    # (dbsstandin.f:763 `IF (RSTANDDATA(35).LE.7.) ... DUNNING CODE`); FVS calls DUNN to convert it, but the
    # SN/NE/CS/LS DUNN routines are all DUMMIES ⇒ the code is not usable as an SI ⇒ FVS falls through to the
    # SITSET default. So we record the site species but leave sp_site_index=0 for SITSET to default; using the
    # code literally (e.g. 5) cripples growth (frozen TopHt / suppressed DBH — audit 43bl).
    # SITE_SPECIES is processed on its OWN (dbsstandin.f:358-362 SiteSp_LI=1 for any non-blank code; :722-756 the
    # ISISP match) — independent of SITE_INDEX. jl used to read it only inside the SITE_INDEX block, so a stand with a
    # site species but a NULL site index kept ISISP=0 and SITSET fell to the ecoclass/default species (PN 22404296010497:
    # SITE_SPECIES 351 ⇒ RA, no SITE_INDEX ⇒ live SITSET ISISP=RA, SITEAR(RA)=100 [pn/sitset.f:84-85] and the PV-list
    # species keep their RSI; jl ran ISISP=DF ⇒ SF 139 vs 130, WH 98 vs 126 ⇒ every DG/HTG off from cycle 1).
    isp = 0
    if _fia_present(d, "SITE_SPECIES")
        code = _fia_spcode(_fia_str(d, "SITE_SPECIES", ""))
        if !isempty(code)
            # FVS matches the SITE species STRICTLY against the variant's OWN
            # alpha/FIA/PLANTS codes only (dbsstandin.f:741-748) — NOT the SPCTRN
            # regional crosswalk that resolve_species falls through to for trees.
            # An unrecognized site species ⇒ ISISP=0 ⇒ SITE_INDEX applied to ALL
            # species (dbsstandin.f:776-779), which the `isp<1` branch below does.
            # NUMERIC codes: `_fia_spcode` zero-pads the input to 3 chars ("93"→"093")
            # but the variant coef stores FIA codes UNPADDED ("93"), so a strict `==`
            # here MISSED a 2-digit FIA site species (e.g. ES=093 vs table "93") ⇒ ISISP
            # fell to 0 ⇒ SITE_INDEX wrongly filled ALL species, freezing SITSET's
            # per-species interpolation (aspen SITEAR 86 vs live's interpolated 60.67 ⇒
            # RSIMOD 0.9 vs 0.719 ⇒ TT small-tree aspen height over-grows in dense
            # woodland). Normalize leading zeros the same way resolve_species does for
            # trees (but WITHOUT its SPCTRN fallthrough — the strict own-code match stands).
            cc = uppercase(code); sp = s.species
            ccn = all(isdigit, cc) ? lstrip(cc, '0') : ""
            @inbounds for j in 1:nspecies(s.variant)
                fj = strip(sp.fia[j])
                if strip(sp.alpha[j]) == cc || fj == cc || strip(sp.plants[j]) == cc ||
                   (!isempty(ccn) && all(isdigit, fj) && lstrip(fj, '0') == ccn)
                    isp = j; d["*SITE_SPECIES"] = j; break                       # for the echo: ISISP may come from HABTYP as well (BC)
                end
            end
        end
    end
    isp >= 1 && (p.site_species = Int32(isp))
    if _fia_present(d, "SITE_INDEX")
        si = _fia_f32(d, "SITE_INDEX", 0f0)
        # BC/ON (both link metric/vdbsqlite/dbsstandin.f:419-422): RSTANDDATA(35)=SITE_INDEX*MtoFt — the DB site index
        # is metres and is converted BEFORE the ≤7 Dunning test; SITEAR is then feet throughout (the SITECODE path is
        # converted in initre — _ON_KW_METRIC "SITECODE").
        (s.variant isa Ontario || s.variant isa BritishColumbia) && (si *= 3.28084f0)
        if si > 7f0                                # a real site index in feet
            if p.site_species >= 1                 # ISISP, a SITECODE card's or GRINIT's included (:776)
                p.sp_site_index[p.site_species] = si; p.site_index = si
            else
                fill!(p.sp_site_index, si); p.site_index = si
            end
        else                                       # dbsstandin.f:763-772 Dunning class code (≤7): CALL DUNN(SITE_INDEX) — a
            dunn!(s.variant, p, si)                # dummy except CA/OC/NC/SO/WS/ON, whose SITSET then fills what DUNN left 0
        end
    end
    # MAX_BA / MAX_SDI (dbsstandin.f:790-799; metric/vdbsqlite/dbsstandin.f:425-432, 882-891): MAX_BA ⇒ BAMAX and, when
    # > 0, LBAMAX (SDICAL then keeps the user BAMAX, sdical.f:203-209); MAX_SDI ⇒ SDIDEF of EVERY species (SITSET only
    # fills SDIDEF ≤ 0, so the DB value stands). BC/ON (metric DB): MAX_BA m²/ha × M2pHAtoFT2pACR, MAX_SDI ÷ HAtoACR.
    if _fia_present(d, "MAX_BA") && _fia_num(d["MAX_BA"]) !== nothing
        bamax = _fia_f32(d, "MAX_BA", 0f0)
        (s.variant isa Ontario || s.variant isa BritishColumbia) && (bamax *= M2PHA_TO_FT2PACRE)
        s.control.ba_max = bamax
        bamax > 0f0 && (s.control.lbamax = true)
    end
    if _fia_present(d, "MAX_SDI") && _fia_num(d["MAX_SDI"]) !== nothing
        sdi = _fia_f32(d, "MAX_SDI", 0f0)
        (s.variant isa Ontario || s.variant isa BritishColumbia) && (sdi /= HA_TO_ACRE)
        fill!(p.sp_sdi_def, sdi)
    end
    # MODEL_TYPE ⇒ IMODTY, after FORKOD ran on LOCATION (dbsstandin.f:548-556, 801-804); FOREST_TYPE ⇒ IFORTP (:811-832)
    if s.variant isa CentralRockies
        p.forkod_model_type = p.model_type
        imodty = _fia_colint(d, "MODEL_TYPE", typemin(Int32))
        imodty == typemin(Int32) || (p.model_type = Int32(imodty))
    elseif (imodty = _fia_colint(d, "MODEL_TYPE", typemin(Int32))) != typemin(Int32)      # IMODTY of the other variants: OC and OP take it as the ORGANON version
        s.variant isa Union{OregonCoast,Olympic} ? (c.org_imodty = Int32(imodty)) : (p.model_type = Int32(imodty))
    end
    _fia_present(d, "PHYSIO_REGION") && (p.physio_region = Int32(_fia_int(d, "PHYSIO_REGION", 0)))      # IPHREG (:806-810)
    ifortp = _fia_colint(d, "FOREST_TYPE", typemin(Int32))
    ifortp == typemin(Int32) || set_user_forest_type!(s, Int32(ifortp))
    # FFE initial dead surface fuels from the FVS_STANDINIT FUEL_* columns (dbsstandin.f:396-458 → RSTANDDATA(39:50) hard,
    # (55:63) soft; a NULL column ⇒ -1, :844-990). Any hard column present (LFMYES) ⇒ OPNEW(2521, 12, RSTANDDATA(39)) — a
    # FUELINIT activity with the raw 12 parms in FUELINIT order; any soft (LFMYES2) ⇒ OPNEW(2553, 9, RSTANDDATA(55))
    # (dbsstandin.f:1069-1075). FMCBA applies them like the keywords (fmcba_stfuel). Only `FUEL_0_1` fills the <1" lump
    # (dbsstandin.f:396; there is no FUEL_0_1_H case). Scheduled by ffe_schedule_db_fuels! once the FFE state exists.
    # BC/ON (metric/vdbsqlite/dbsstandin.f:454-537): the size classes are named in cm (FUEL_25_76 = 2.5-7.6 cm) and every value, litter
    # and duff included, is tonnes/ha: RSTANDDATA·TMtoTI/HAtoACR.
    met = _metric_variant(s.variant)
    _fuelcol(nm::Vararg{String}) = begin
        v = -1f0; got = false
        for n in nm; _fia_present(d, n) && (v = _fia_f32(d, n, -1f0); got = true; break); end
        (got && met ? v * 1.102311f0 / HA_TO_ACRE : v, got)
    end
    hcols = met ?
            (("FUEL_0_25",), ("FUEL_25_76","FUEL_25_76_H"), ("FUEL_76_152","FUEL_76_152_H"), ("FUEL_152_305","FUEL_152_305_H"),
             ("FUEL_GT_305","FUEL_305_508","FUEL_305_508_H"), ("FUEL_LITTER",), ("FUEL_DUFF",), ("FUEL_0_06","FUEL_0_06_H"),
             ("FUEL_06_25","FUEL_06_25_H"), ("FUEL_508_889","FUEL_508_889_H"), ("FUEL_889_1270","FUEL_889_1270_H"),
             ("FUEL_GT_1270","FUEL_GT_1270_H")) :
            (("FUEL_0_1",), ("FUEL_1_3","FUEL_1_3_H"), ("FUEL_3_6","FUEL_3_6_H"), ("FUEL_6_12","FUEL_6_12_H"),
             ("FUEL_GT_12","FUEL_12_20","FUEL_12_20_H"), ("FUEL_LITTER",), ("FUEL_DUFF",), ("FUEL_0_25","FUEL_0_25_H"),
             ("FUEL_25_1","FUEL_25_1_H"), ("FUEL_20_35","FUEL_20_35_H"), ("FUEL_35_50","FUEL_35_50_H"), ("FUEL_GT_50","FUEL_GT_50_H"))
    scols = met ? ("FUEL_0_06_S","FUEL_06_25_S","FUEL_25_76_S","FUEL_76_152_S","FUEL_152_305_S","FUEL_305_508_S","FUEL_508_889_S",
                   "FUEL_889_1270_S","FUEL_GT_1270_S") :
            ("FUEL_0_25_S","FUEL_25_1_S","FUEL_1_3_S","FUEL_3_6_S","FUEL_6_12_S","FUEL_12_20_S","FUEL_20_35_S","FUEL_35_50_S","FUEL_GT_50_S")
    hard = fill(-1f0, 12); lfmyes = false
    for (i, nm) in enumerate(hcols)
        v, got = _fuelcol(nm...); got && (hard[i] = v; lfmyes = true)
    end
    soft = fill(-1f0, 9); lfmyes2 = false
    for (i, nm) in enumerate(scols)
        v, got = _fuelcol(nm); got && (soft[i] = v; lfmyes2 = true)
    end
    p.ffe_fuel_hard = lfmyes ? hard : Float32[]
    p.ffe_fuel_soft = lfmyes2 ? soft : Float32[]
    # PHOTO_REF (fsql3_colint) / PHOTO_CODE (fsql3_coltext into CHARACTER(15)) (dbsstandin.f:463-470, 1008-1065): a reference
    # 1..32 other than 4 and 10 (LFOTO) and a code FMPHOTOCODE finds in it (LFOTO2: the text cut at CHAR(0), ADJUSTL'd, its
    # first 13 characters) ⇒ FOTODATA = (ref, FKOD), OPNEW(2548). Anything else is only an .out warning — nothing scheduled.
    p.ffe_fuel_photo = Float32[]
    let ref = _fia_colint(d, "PHOTO_REF", -1), code = _fia_coltext(d, "PHOTO_CODE", 15)
        lfoto = ref != 4 && ref != 10 && 1 <= ref <= 32
        k = findfirst(==('\0'), code); k === nothing || (code = code[1:prevind(code, k)])
        code = lstrip(code, ' ')
        if !isempty(rstrip(code, ' '))                         # looked up without a reference too
            fkod = lfoto ? fmphotocode(ref, code) : -1
            dbg_any(s) && _tr_fmphotocode(s, ref, fkod, fmphoto_squeeze(code))
            fkod != -1 ? (p.ffe_fuel_photo = Float32[ref, fkod]) : rcdset!(s, 2)   # fmphotocode.f:647-651 RCDSET 2
        end
    end
    # FVS_StandInit FUEL_MODEL (dbsstandin.f:460): a fixed surface fuel model, scheduled as a FUELMODL activity of cycle 1
    # (fmusrfm.f LUSRFM). Missing ⇒ none; 0 is scheduled too (:1143) and stands for no fixed model.
    if _fia_present(d, "FUEL_MODEL")
        p.fuel_model_input = Int32(_fia_int(d, "FUEL_MODEL", 0))
    end
    ffe_schedule_db_fuels!(s)
    rpt_on(s) && rpt_dbs_stand3(s, d, hcols, hard, scols, soft)
    return s
end

"The rows of FVS_TREEINIT_COND/PLOT as tree records (the column reads of dbstreesin.f); `one_plot`: all trees are on plot 1. Also used by bin/fvsjl-fia-export.jl."
function fia_tree_records(rows::Vector{Dict{String,Any}}; one_plot::Bool = false)
    recs = TreeRecord[]
    # dbstreesin.f:53/93: IPLOT=0, then PLOT_ID read with fsql3_colint(…,0) — a missing column or NULL value gives plot 0
    # (not 1); intree.f:322 then puts every tree on plot 1 only when IPTINV=1. (MEASURED FVSbc_dbfix Fir.20, NULL
    # Plot_ID, no NUM_PLOTS: FVS_TreeList_Metric PtIndex 0 on every record.)
    _plot(d) = one_plot ? 1 : _fia_colint(d, "PLOT_ID", 0)
    for d in rows
        dbh = _fia_f32(d, "DBH", 0f0); dbh == 0f0 && (dbh = _fia_f32(d, "DIAMETER", 0f0))      # dbstreesin.f:239
        dmg = (Int32(_fia_colint(d, "DAMAGE1", 0)), Int32(_fia_colint(d, "SEVERITY1", 0)),
               Int32(_fia_colint(d, "DAMAGE2", 0)), Int32(_fia_colint(d, "SEVERITY2", 0)),
               Int32(_fia_colint(d, "DAMAGE3", 0)), Int32(_fia_colint(d, "SEVERITY3", 0)))
        ith = _fia_colint(d, "HISTORY", 0)
        rec = TreeRecord(
            Int32(_plot(d)),                            # plot (ITREI) → subplot/IPVEC
            Int32(_fia_colint(d, "TREE_ID", 0)),        # id (IDTREE)
            _fia_f32(d, "TREE_COUNT", 0f0),             # tpa (raw PROB, 0 without a value: dbstreesin.f:100; notre! makes it 1 and expands)
            Int32(ith),                                 # history (ITH)
            _fia_spcode(_fia_coltext(d, "SPECIES", 8)),  # species_code (FIA 3-digit / alpha / PLANTS)
            dbh,                                         # dbh
            _fia_f32(d, "DG", 0f0),                     # diam_growth (PAST dbh when IDG=1)
            _fia_f32(d, "HT", 0f0),                     # height
            _fia_f32(d, "HTTOPK", 0f0),                 # top_height (broken/dead)
            _fia_f32(d, "HTG", 0f0),                    # ht_growth
            Int32(_fia_colint(d, "CRRATIO", 0)),        # crown_pct (ICR)
            dmg,
            Int32(ith in (6, 7) ? 7 : ith in (8, 9) ? 9 : _fia_colint(d, "TREEVALUE", 0)),   # mort_code (IMC1); a dead tree gets 7 or 9 (dbstreesin.f:241-247)
            Int32(_fia_colint(d, "PRESCRIPTION", 0)),   # cut_code (KUTKOD)
            (Int32(_fia_colint(d, "SLOPE", 0)), Int32(_fia_colint(d, "ASPECT", 0)),      # plot_vars (dbstreesin.f:189-207)
             Int32(_fia_colint(d, "HABITAT|PV_CODE", 0)), Int32(_fia_colint(d, "TOPOCODE", 0)),
             Int32(_fia_colint(d, "SITEPREP", 0))),
            Float32(_fia_colint(d, "AGE", 0)),          # birth_age (ABIRTH = fsql3_colint)
            _fia_f32(d, "CULL", 0f0),                   # cull (dbstreesin.f:216 fsql3_colreal)
            Int32(_fia_colint(d, "DECAYCD", 0)),        # decay (dbstreesin.f:220)
            Int32(_fia_colint(d, "WDLND_STEMS", 0)),    # wdld_stems (dbstreesin.f:224)
            _fia_present(d, "AGE"),                     # has_age
        )
        push!(recs, rec)
    end
    return recs
end

"""
    apply_fia_trees!(s, rows) -> Int

Map FVS_TREEINIT_COND/PLOT rows into `TreeRecord`s (dbstreesin.f column reads) and
ingest them via the shared `ingest_tree_records!` (same fixups as the .tre loader).
TREE_COUNT is stored raw as `tpa` (PROB); `notre!` later expands it to trees/acre.
"""
function apply_fia_trees!(s::StandState, rows::Vector{Dict{String,Any}})
    recs = fia_tree_records(rows; one_plot = s.control.iptinv_set && Int(s.plot.points_inv) == 1)
    # Metric-variant DATABASE input (BC + ON): the FVS_TreeInit DB is METRIC (cm DBH, m HT, trees/ha).
    # Convert cm→in / m→ft on ingest exactly as the inline/.tre path (treeinput.jl:82); the trees/ha→
    # trees/acre expansion is applied just below (metric-DB only). Gated on the metric variants ⇒ US-FIA
    # sweeps unchanged. (ON was missing here — an Ontario DB previously ingested cm as inches, ~2.5× off,
    # the same class as the BC bug 42eb555.)
    metric_db = s.variant isa BritishColumbia || s.variant isa Ontario
    res = ingest_tree_records!(s, recs; metric = metric_db, db = true, irdplv = 2)   # IRDPLV=2: dbsin.f:361
    s.control.fatal && return res                  # INTREE's FVS13 (errgro_fatal!): INITRE returns at once
    # TREE_COUNT is read raw (dbstreesin.f:100): the METRIC readers (BC/ON) convert the design factors instead (see
    # BASAL_AREA_FACTOR), so notre.f's expansion yields trees/acre.
    # IPTINV / NONSTK against the counted plots (FVS38 / FVS09 / FVS35): finalize_plot_counts! at PROCESS (initre.f:323-357).
    return res
end

"""
    fia_standsql!(s, dbpath, cmd) / fia_treesql!(s, dbpath, cmd) -> Bool

Run a StandSQL (one row → stand/plot state, DBSSTANDIN) or a TreeSQL (tree records, INTREE via DBSTREESIN) whose %tokens% are
already substituted, as its keyword is read (dbsin.f options 11 / 12). A command the database rejects is "SQL COMMAND FAILED"
+ RCDSET 2 (dbsstandin.f:199-206, dbsin.f:363-369): nothing is read and the result is false. A StandSQL without a row changes
nothing (:211 `if (iRet.ne.1) RETURN`): the stand keeps the keyword/default attributes and, in the non-metric builds, no case
is opened (DBSCASE(1) is :216, before the row's STAND_CN is taken at :487).
"""
function fia_standsql!(s::StandState, dbpath::AbstractString, cmd::AbstractString)::Bool
    ke(s, "(/T12,'STAND-LEVEL DATA BASE READ:')")
    rows = _fia_rows(s, dbpath, cmd)
    rows === nothing && return false
    isempty(rows) && return true
    # BC/ON link metric/vdbsqlite/dbsstandin.f, which has no DBSCASE call: the case stays unassigned
    _metric_variant(s.variant) || dbs_force_case!(s)
    apply_fia_stand!(s, rows[1])
    return true
end
function fia_treesql!(s::StandState, dbpath::AbstractString, cmd::AbstractString)::Bool
    rows = _fia_rows(s, dbpath, cmd)
    rows === nothing && return false
    if rpt_on(s) && !isempty(rows)
        c = rows[1]["|COLS"]; dbg(s, "INTREE", 0) ? (dbg_saved(s)[:treecols] = c) : rpt_dbs_treecols(s, c)     # DBSTREESIN lists them at the first record
    end
    apply_fia_trees!(s, rows)
    return true
end
