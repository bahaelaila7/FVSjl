# =============================================================================
# dbs_output.jl — DBS (database) output: the SQLite FVS_Summary table.
#
# Ported from: dbssumry.f (the FVS_Summary schema + per-cycle insert) + dbscase.f
# (the FVS_Cases registry). Enabled by the DATABASE block (DSNOUT file + SUMMARY).
#
# The FVS_Summary columns are exactly the `.sum` columns FVSjl already computes
# (`SummaryRow`), so this writes the same per-cycle data into a database instead of
# (in addition to) the text `.sum` — the "modern IO / same SQLite outputs" goal. Only
# the Summary table is emitted so far; the other ~18 DBS tables are the C6 chunk.
# =============================================================================

using SQLite
using DBInterface

# Whether tables can be written to `path`: its folder exists and is writable (SQLite's journal goes there), and a file that is there is writable and empty or a database.
# Where it is false every statement of FVS fails and the run goes on without tables; the writers then fill a database in memory that is dropped.
function _dbs_usable(path::AbstractString)
    _dbs_openable(path) || return false
    (startswith(path, "file:") || path == ":memory:") && return true
    iswritable(dirname(abspath(path))) || return false
    isfile(path) || return true
    return iswritable(path) && (filesize(path) == 0 || open(io -> read(io, 16), path) == codeunits("SQLite format 3\0"))
end

# Every DSNOUT writer opens through here. A warning with no DATABASE block now writes FVSOut.db (DBSERROR's forced case),
# so stands run on parallel tasks from one cwd can share a file: wait out SQLite's lock instead of failing.
function _dbs_out_db(dbpath::AbstractString)
    # A database that cannot be opened or written: FVS prints SQLite's message for every statement and goes on.
    dbs_memory_on() && return _dbs_begin!(SQLite.DB(_DBS_MEM_URI))                  # fvsSetMemoryTables (src/api/tables.jl)
    db = _dbs_usable(dbpath) ? SQLite.DB(dbpath) : SQLite.DB()
    SQLite.busy_timeout(db, 60_000)
    # FVSJL_DB_NOSYNC=1 (test runs and sweeps): no forced disk writes. The tables are the same; a power failure during the run can spoil the file.
    if get(ENV, "FVSJL_DB_NOSYNC", "") == "1"
        for q in ("PRAGMA synchronous=OFF", "PRAGMA journal_mode=MEMORY"), _ in DBInterface.execute(db, q); end
    end
    return _dbs_begin!(db)
end

# All that a writer does between opening and `_dbs_close` is one transaction, as FVS has Begin and Commit around the rows of a table (dbs_fiavbc_trls.f:64, dbsatrtls.f:83). Without it
# SQLite waits for the disk after every row. IMMEDIATE: runs that share a file wait for each other at the start and not in the middle, where SQLite would give up at once.
_dbs_begin!(db) = (DBInterface.execute(db, "BEGIN IMMEDIATE"); db)
"Keep what was written, also after an error, and close."
function _dbs_close(db)
    try; DBInterface.execute(db, "COMMIT"); finally; SQLite.close(db); end
    return nothing
end

# Robust table creation: `CREATE TABLE IF NOT EXISTS` keeps a STALE table from an older jl
# version (different column count) → the current INSERT throws "table X has N columns but M
# values supplied". FVS itself tolerates a pre-existing DB; a faithful drop-in must too. This
# drops a table whose live schema's column count disagrees with the CREATE statement's, then
# (re)creates it. Within one run the schema always matches (no drop); only a cross-version
# stale table (whose data is unusable anyway) is dropped. Extracts the table name + expected
# column count (top-level commas + 1) from `create_sql`.
function _ensure_table!(db, create_sql::AbstractString)
    m = match(r"CREATE TABLE IF NOT EXISTS\s+(\w+)\s*\("i, create_sql)
    name = m === nothing ? nothing : m.captures[1]
    if name !== nothing
        existing = 0
        try
            for _ in DBInterface.execute(db, "PRAGMA table_info($name)"); existing += 1; end
        catch; end
        if existing > 0
            body = create_sql[findfirst('(', create_sql)+1 : findlast(')', create_sql)-1]
            depth = 0; expected = 1
            for ch in body
                ch == '(' && (depth += 1); ch == ')' && (depth -= 1)
                (ch == ',' && depth == 0) && (expected += 1)
            end
            existing != expected && DBInterface.execute(db, "DROP TABLE IF EXISTS $name")
        end
    end
    DBInterface.execute(db, create_sql)
    return
end

# FVS_Summary schema (dbssumry.f:50). Column order matches the INSERT below.
const _FVS_SUMMARY_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Summary(
  CaseID text not null, StandID text not null, Year int, Age int, Tpa int, BA int,
  SDI int, CCF int, TopHt int, QMD real, TCuFt int, MCuFt int, SCuFt int, BdFt int,
  RTpa int, RTCuFt int, RMCuFt int, RSCuFt int, RBdFt int, ATBA int, ATSDI int,
  ATCCF int, ATTopHt int, ATQMD real, PrdLen int, Acc int, Mort int, MAI real,
  ForTyp int, SizeCls int, StkCls int);
"""

# FVS_Cases registry (dbscase.f) — full schema: the per-case run metadata that keys every other
# DBS table. Build/run metadata (Version/RV/RunDateTime/CaseID) is environment-specific.
const _FVS_CASES_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Cases(
  CaseID text primary key, Stand_CN text not null, StandID text not null, MgmtID text,
  RunTitle text, KeywordFile text, SamplingWt real, Variant text, Version text, RV text,
  Groups text, RunDateTime text);
"""


"""
    write_dbs_cases!(dbpath, caseid, standid; ...)

Register a case in the FVS_Cases table (dbscase.f) — the run metadata (stand/mgmt id, sampling
weight, variant, keyword-file, version, timestamp) that keys every other DBS table. Written once
per stand. Version is FVSjl's own, RV the date of the FVS source it reproduces; RunDateTime and CaseID belong to the run; the simulation fields (StandID/MgmtID/SamplingWt/Variant) match.
"""
function write_dbs_cases!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString;
                          mgmt_id::AbstractString = "NONE", variant::AbstractString = "SN",
                          title::AbstractString = "", keyword_file::AbstractString = "",
                          sampling_wt::Real = 1.0, stand_cn::AbstractString = "",
                          groups::AbstractString = "", run_datetime::AbstractString = "")
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_CASES_CREATE)
        DBInterface.execute(db, "INSERT OR REPLACE INTO FVS_Cases VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
            (caseid, stand_cn, standid, mgmt_id, title, keyword_file, _r9(sampling_wt),   # dbscase.f:268-275 list-directed SAMWT text
             variant, "FVSjl" * _FVSJL_VERSION, strip(FVS_VERSION_DATE), groups, run_datetime))
    finally
        _dbs_close(db)
    end
    return dbpath
end

"The DBS column names, in FVS_Summary order (for the `.sum`-row mapping below)."
const FVS_SUMMARY_COLS = (:Year, :Age, :Tpa, :BA, :SDI, :CCF, :TopHt, :QMD, :TCuFt, :MCuFt,
    :SCuFt, :BdFt, :RTpa, :RTCuFt, :RMCuFt, :RSCuFt, :RBdFt, :ATBA, :ATSDI, :ATCCF, :ATTopHt,
    :ATQMD, :PrdLen, :Acc, :Mort, :MAI, :ForTyp, :SizeCls, :StkCls)

# one FVS_Summary row tuple from a SummaryRow (dbssumry.f arg order)
_dbs_row(r::SummaryRow) = (r.year, r.age, r.tpa, r.ba, r.sdi, r.ccf, r.topht, Float64(r.qmd),
    r.cuft, r.mcuft, r.scuft, r.bdft, r.rem_tpa, r.rem_cuft, r.rem_mcuft, r.rem_scuft,
    r.rem_bdft, r.at_ba, r.at_sdi, r.at_ccf, r.at_topht, Float64(r.at_qmd), r.period,
    r.accretion, r.mortality, Float64(r.mai), r.fortype, r.sizecls, r.stockcls)

"""
    write_dbs_summary!(dbpath, caseid, standid, rows; mgmt_id="NONE", variant="SN", title="")

Append a stand's per-cycle summary `rows` (`SummaryRow`s) to the FVS_Summary table of the
SQLite database `dbpath` (created if absent), registering the case in FVS_Cases. `caseid`
keys the rows (one per run/stand). Mirrors dbssumry.f / dbscase.f.
"""
function write_dbs_summary!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, rows::AbstractVector{SummaryRow};
                            mgmt_id::AbstractString = "NONE", variant::AbstractString = "SN",
                            title::AbstractString = "")
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_SUMMARY_CREATE)     # FVS_Cases is registered by write_dbs_cases!
        ins = "INSERT INTO FVS_Summary VALUES (" * join(fill("?", 31), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for r in rows
            DBInterface.execute(stmt, (caseid, standid, _dbs_row(r)...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Carbon schema (dbsfmcrpt.f:106-120) — the FFE Stand Carbon Report pools in metric tons/ha.
# ── METRIC summary tables (BC, ON) ─────────────────────────────────────────────────────────────────────────────
# Nothing selects metric output at run time: the BC/ON builds compile metric/dbsqlite, whose DBSSUMRY always writes a
# *_Metric table, and VARACD∈{CS,LS,NE,SN,ON} picks the "East" naming (metric dbssumry.f:91-99). The row values are
# sumout.f:328-352's per-ha conversion of the IOSUM integers (`metric_sumout`); QMD/ATQMD/MAI are REAL→DOUBLE binds.
const _FVS_SUMMARY_METRIC_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Summary_Metric(CaseID text not null,StandID text not null,Year int,Age int,Tph int,
  BA int,SDI int,CCF int,TopHt int,QMD real,TCuM int,MCuM int,BdNA int,RTph int,RTCuM int,RMCuM int,RBdNA int,
  ATBA int,ATSDI int,ATCCF int,ATTopHt int,ATQMD real,PrdLen int,Acc int,Mort int,MAI real,ForTyp int,
  SizeCls int,StkCls int);
"""
const _FVS_SUMMARY_EAST_METRIC_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Summary_East_Metric(CaseID text not null,StandID text not null,Year int,Age int,
  Tph int,BA int,SDI int,CCF int,TopHt int,QMD real,TCuM int,MCuM int,CCuM int,RTph int,RTCuM int,RMCuM int,
  RCCuM int,ATBA int,ATSDI int,ATCCF int,ATTopHt int,ATQMD real,PrdLen int,Acc int,Mort int,MAI real,ForTyp int,
  SizeCls int,StkCls int);
"""

"""
    write_dbs_summary_metric!(dbpath, caseid, standid, rows; east=false)

DBSSUMRY of the metric builds (metric/dbsqlite dbssumry.f): `rows` are the per-ha `metric_sumout` rows. West (BC):
FVS_Summary_Metric (dbssumry.f:137-167) gets one row per `.sum` row — TCuM/MCuM/BdNA and RTph/RTCuM/RMCuM/RBdNA are
IOSUM 4-6 / 7-10; the sawlog cubic columns the imperial table carries are dropped. East (ON): dbssumry.f:103-133
CREATEs FVS_Summary_East_Metric with TCuM,MCuM,CCuM,…,RCCuM, but the INSERT (dbssumry.f:185-191) names MCuM,SCuM,
NCuM,…,RNCuM — columns that do not exist — so fsql3_prepare fails, ISUMARY=0 (dbssumry.f:201-204) and the table
stays EMPTY (live FVSon_g16: 0 rows). Reproduced: the table is created, nothing is inserted.
"""
function write_dbs_summary_metric!(dbpath::AbstractString, caseid::AbstractString,
                                   standid::AbstractString, rows::AbstractVector{SummaryRow}; east::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, east ? _FVS_SUMMARY_EAST_METRIC_CREATE : _FVS_SUMMARY_METRIC_CREATE)
        east && return dbpath                     # prepare fails on the SCuM/NCuM/RSCuM/RNCuM names ⇒ no rows
        stmt = DBInterface.prepare(db, "INSERT INTO FVS_Summary_Metric VALUES (" * join(fill("?", 29), ",") * ")")
        for r in rows
            DBInterface.execute(stmt, (caseid, standid, r.year, r.age, r.tpa, r.ba, r.sdi, r.ccf, r.topht,
                Float64(r.qmd), r.cuft, r.mcuft, r.bdft, r.rem_tpa, r.rem_cuft, r.rem_mcuft, r.rem_bdft,
                r.at_ba, r.at_sdi, r.at_ccf, r.at_topht, Float64(r.at_qmd), r.period, r.accretion, r.mortality,
                Float64(r.mai), r.fortype, r.sizecls, r.stockcls))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

const _FVS_CARBON_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Carbon(
  CaseID text not null, StandID text not null, Year Int null,
  Aboveground_Total_Live real null, Aboveground_Merch_Live real null,
  Belowground_Live real null, Belowground_Dead real null, Standing_Dead real null,
  Forest_Down_Dead_Wood real null, Forest_Floor real null, Forest_Shrub_Herb real null,
  Total_Stand_Carbon real null, Total_Removed_Carbon real null, Carbon_Released_From_Fire real null)"""

"""
    write_dbs_carbon!(dbpath, caseid, standid, rows) -> dbpath

Write the FFE Stand Carbon Report to the `FVS_Carbon` DBS table (dbsfmcrpt.f, DBSFMCRPT). `rows` is the
`(year, report)` collection from the main simulation (`stand_carbon_report` named tuples) — the same
metric-tons/ha pools as the `.out` carbon report; Total_Removed_Carbon is the report's `removed` (FMCRBOUT V(10)) and
Carbon_Released_From_Fire the row's 6th element.
"""
function write_dbs_carbon!(dbpath::AbstractString, caseid::AbstractString,
                           standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric/dbsqlite/dbsfmcrpt.f (BC/ON): the same columns in FVS_Carbon_Metric (the values arrive already in the
        # ICMETRC units fmcrbout.f converts to; fminit.f sets ICMETRC=1 for BC/ON).
        tbl = metric ? "FVS_Carbon_Metric" : "FVS_Carbon"
        _ensure_table!(db, metric ? replace(_FVS_CARBON_CREATE, "FVS_Carbon(" => "FVS_Carbon_Metric(") : _FVS_CARBON_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 14), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for row in rows
            yr = row[1]; r = row[2]
            rel = length(row) >= 6 ? Float64(row[6]) : 0.0   # Carbon_Released_From_Fire (fmburn! consumed C)
            DBInterface.execute(stmt, (caseid, standid, Int(yr),
                Float64(r.aboveground), Float64(r.merch), Float64(r.belowground),
                Float64(r.belowground_dead), Float64(r.standing_dead), Float64(r.down_wood),
                Float64(r.forest_floor), Float64(r.shrub_herb), Float64(r.total),
                Float64(hasproperty(r, :removed) ? r.removed : 0f0), rel))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_EconHarvestValue schema (dbsecharv.f) — per-species per-DIB-grade log-graded harvest value.
# The BF_1000_LOG (unit 4) and FT3_100_LOG (unit 5) columns are populated by jl per row; the unused
# unit's volume columns + the TPA/Tons/DBH columns are null (FVS's null-when-unset itoc/-1 convention).
const _FVS_ECONHARVEST_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_EconHarvestValue(
  CaseID text, Year int, SpeciesFVS text, SpeciesPLANTS text, SpeciesFIA text,
  Min_DIB real, Max_DIB real, Min_DBH real, Max_DBH real,
  TPA_Removed int, TPA_Value int, Tons_Per_Acre int, Ft3_Removed int, Ft3_Value int,
  Board_Ft_Removed int, Board_Ft_Value int, Total_Value int)"""


"""
    write_dbs_econharvest_rows!(dbpath, caseid, rows, coef) -> dbpath

Faithful `FVS_EconHarvestValue` (dbsecharv.f DBSECHARV_insert) from `econ_calc!`'s per-cycle `hv_rows`
(eccalc.f:745-855 — every species × revenue unit × ascending diameter class with revVolume>0). Species
strings are JSP / PLNJSP / FIAJSP (trimmed); each dimension/volume/value binds only when ≥ 0, else NULL.
"""
function write_dbs_econharvest_rows!(dbpath::AbstractString, caseid::AbstractString, rows::AbstractVector, coef)
    db = _dbs_out_db(dbpath)
    g0r(x) = x >= 0f0 ? Float64(x) : missing
    g0i(x) = x >= 0 ? x : missing
    try
        _ensure_table!(db, _FVS_ECONHARVEST_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO FVS_EconHarvestValue VALUES (" * join(fill("?", 17), ",") * ")")
        # dbsecharv.f: the INSERT is prepared ONCE per harvest cycle (DBSECHARV_open) and a value < 0 is simply
        # NOT re-bound — SQLite keeps the previous row's binding, so within a cycle an unbound column repeats the
        # prior row's value (live FVS behavior). `sticky` holds those bindings; a new cycle starts all-NULL.
        sticky = Any[missing for _ in 1:12]; cyc = nothing
        for r in rows
            r.year == cyc || (fill!(sticky, missing); cyc = r.year)
            vals = (g0r(r.min_dia), g0r(r.max_dia), g0r(r.min_dbh), g0r(r.max_dbh),
                    g0i(r.tpa_cut), g0i(r.tpa_value), g0i(r.tons), g0i(r.ft3_vol), g0i(r.ft3_value),
                    g0i(r.bf_vol), g0i(r.bf_value), g0i(r.total))
            for k in 1:12; vals[k] === missing || (sticky[k] = vals[k]); end
            sp = r.sp
            DBInterface.execute(stmt, (caseid, r.year, _jsp(coef, sp),
                String(strip(coef.code_plants[sp])), String(_fiajsp3(coef.code_fia[sp])), sticky...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_EconSummary schema (dbsecsum.f:44-66) — one row per ECCALC investment period.
const _FVS_ECONSUMMARY_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_EconSummary(
  CaseID text not null, StandID text not null, Year int null, Period int null, Pretend_Harvest text null,
  Undiscounted_Cost real null, Undiscounted_Revenue real null, Discounted_Cost real null,
  Discounted_Revenue real null, PNV real null, IRR real null, BC_Ratio real null, RRR real null, SEV real null,
  Value_of_Forest real null, Value_of_Trees real null, Mrch_Cubic_Volume int null,
  Mrch_BoardFoot_Volume int null, Discount_Rate real null, Given_SEV real null)"""

"""
    write_dbs_econsummary!(dbpath, caseid, standid, rows) -> dbpath

Write the ECON summary (`FVS_EconSummary`, dbsecsum.f DBSECSUM) — one row per ECCALC period from
`econ_calc!`. Binding follows dbsecsum.f: the four cost/revenue accumulators bind only when ≥ 0 (else NULL);
IRR / BC_Ratio / RRR / SEV / Value_of_Forest / Value_of_Trees / Given_SEV bind only when calculated
(`nothing` ⇒ NULL); REALs are widened to REAL*8 exactly as FVS does (`costUndisc8 = costUndisc`).
"""
function write_dbs_econsummary!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString,
                                rows::AbstractVector)
    db = _dbs_out_db(dbpath)
    nn(x) = x === nothing ? missing : Float64(x)
    ge0(x) = x >= 0f0 ? Float64(x) : missing
    try
        _ensure_table!(db, _FVS_ECONSUMMARY_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO FVS_EconSummary VALUES (" * join(fill("?", 20), ",") * ")")
        for r in rows
            DBInterface.execute(stmt, (caseid, standid, r.year, r.period, r.pretend,
                ge0(r.cost_undisc), ge0(r.rev_undisc), ge0(r.cost_disc), ge0(r.rev_disc), Float64(r.pnv),
                nn(r.irr), nn(r.bc), nn(r.rrr), nn(r.sev), nn(r.forest), nn(r.reprod),
                r.ft3, r.bf, Float64(r.rate), nn(r.given)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Fuels schema (dbsfuels.f:64-86) — FFE surface + standing fuel loadings (tons/ac biomass).
const _FVS_FUELS_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Fuels(
  CaseID text not null, StandID text not null, Year Int null,
  Surface_Litter real null, Surface_Duff real null, Surface_lt3 real null, Surface_ge3 real null,
  Surface_3to6 real null, Surface_6to12 real null, Surface_ge12 real null,
  Surface_Herb real null, Surface_Shrub real null, Surface_Total real null,
  Standing_Snag_lt3 real null, Standing_Snag_ge3 real null, Standing_Foliage real null,
  Standing_Live_lt3 real null, Standing_Live_ge3 real null, Standing_Total real null,
  Total_Biomass Int null, Total_Consumed Int null, Biomass_Removed Int null)"""

"""
    write_dbs_fuels!(dbpath, caseid, standid, rows) -> dbpath

Write the FFE fuel loadings to the `FVS_Fuels` DBS table (dbsfuels.f). `rows` is the `(year, …, fuel)`
collection from the main simulation, where `fuel` is an `ffe_fuel_loadings` named tuple (tons/ac biomass).
"""
function write_dbs_fuels!(dbpath::AbstractString, caseid::AbstractString,
                          standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric/fire/base/fmdout.f:366-374 (BC/ON): every load ×CONV (= TItoTM/ACRtoHA, REAL*4) before
        # metric/dbsqlite/dbsfuels.f writes FVS_Fuels_Metric (inch bins renamed to mm), NINT(x·CONV) for the INT columns.
        # Reachable since FVS 5315d09e dropped the IFLALB window gate (LPRINT now always .TRUE.).
        tbl = metric ? "FVS_Fuels_Metric" : "FVS_Fuels"
        _ensure_table!(db, metric ? _metric_ddl(_FVS_FUELS_CREATE, "FVS_Fuels";
                                                extra = ("lt3" => "lt76", "ge3" => "ge76", "ge12" => "ge305")) : _FVS_FUELS_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 22), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        cv(x) = metric ? Float32(x) * _CONV_TONS : Float32(x)
        for row in rows
            yr = row[1]; f = row[3]
            DBInterface.execute(stmt, (caseid, standid, Int(yr),
                Float64(cv(f.litter)), Float64(cv(f.duff)), Float64(cv(f.lt3)), Float64(cv(f.ge3)),
                Float64(cv(f.s3to6)), Float64(cv(f.s6to12)), Float64(cv(f.ge12)),
                Float64(cv(f.herb)), Float64(cv(f.shrub)), Float64(cv(f.surf_total)),
                Float64(cv(f.snag_lt3)), Float64(cv(f.snag_ge3)), Float64(cv(f.foliage)),
                Float64(cv(f.live_lt3)),
                # fmdout.f:399-403 passes NINT(TOTLIV(2)), NINT(TOTSTD), NINT(TOTFUL), NINT(TOTCON), NINT(TONREM)
                round(Int, cv(f.live_ge3), RoundNearestTiesAway), round(Int, cv(f.stand_total), RoundNearestTiesAway),
                round(Int, cv(f.total_biomass), RoundNearestTiesAway), round(Int, cv(f.consumed), RoundNearestTiesAway),
                round(Int, cv(f.removed), RoundNearestTiesAway)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end


# metric/dbsqlite FFE tables (BC/ON): the same layouts under *_Metric names with the inch bins renamed to mm
# (3/6/12/20/35/50 in -> 76/152/305/508/889/1270 mm). The callers (metric/fire/vbase fmfout/fmdout/fmssum/fmsout) hand the
# DBS routines values already converted in REAL*4 (CONV = TItoTM/ACRtoHA, FT3pACRtoM3pHA, INtoCM, FTtoM, FT3toM3, /ACRtoHA).
const _MET_BINS = ("ge_50" => "ge_1270", "35to50" => "889to1270", "20to35" => "508to889", "12to20" => "305to508",
                   "6to12" => "152to305", "3to6" => "76to152", "0to3" => "0to76")
function _metric_ddl(ddl::AbstractString, tbl::AbstractString; extra = ())
    out = replace(ddl, tbl * "(" => tbl * "_Metric(")
    for (a, b) in _MET_BINS; out = replace(out, a => b); end
    for (a, b) in extra; out = replace(out, a => b); end
    out
end
const _CONV_TONS = 0.90718f0 / 0.4046945f0          # CONV = TItoTM/ACRtoHA (REAL*4 PARAMETER quotient)

# FVS_SnagSum schema (dbsfmssnag.f:103-121) — standing-snag density (stems/ac) by hard/soft × DBH class.
const _FVS_SNAGSUM_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_SnagSum(
  CaseID text not null, StandID text not null, Year Int null,
  Hard_snags_class1 real null, Hard_snags_class2 real null, Hard_snags_class3 real null,
  Hard_snags_class4 real null, Hard_snags_class5 real null, Hard_snags_class6 real null,
  Hard_snags_total real null,
  Soft_snags_class1 real null, Soft_snags_class2 real null, Soft_snags_class3 real null,
  Soft_snags_class4 real null, Soft_snags_class5 real null, Soft_snags_class6 real null,
  Soft_snags_total real null, Hard_soft_snags_total real null)"""

"""
    write_dbs_snagsum!(dbpath, caseid, standid, rows) -> dbpath

Write the FFE snag-summary densities to the `FVS_SnagSum` DBS table (dbsfmssnag.f). `rows` is the
`(year, …, snags)` collection from the main simulation, where `snags` is a `snag_summary` named tuple.
"""
function write_dbs_snagsum!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric/fire/vbase/fmssum.f:55-59: every THD/TSF density is divided by ACRtoHA, THDSF = THD(7)+TSF(7) afterwards
        tbl = metric ? "FVS_SnagSum_Metric" : "FVS_SnagSum"
        _ensure_table!(db, metric ? _metric_ddl(_FVS_SNAGSUM_CREATE, "FVS_SnagSum") : _FVS_SNAGSUM_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 18), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        cv(x) = metric ? Float32(x) / 0.4046945f0 : x
        for row in rows
            yr = row[1]; sg = row[4]
            h = map(cv, sg.hard); f = map(cv, sg.soft)
            DBInterface.execute(stmt, (caseid, standid, Int(yr),
                Float64.(h[1:6])..., Float64(h[7]),
                Float64.(f[1:6])..., Float64(f[7]),
                Float64(h[7] + f[7])))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_SnagDet schema (dbsfmdsnag.f) — the DETAILED snag report: one row per (species, death-year, DBH-class)
# cohort. Species in all three code forms (FVS/PLANTS/FIA), like FVS_StrClass.
const _FVS_SNAGDET_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_SnagDet(
  CaseID text not null, StandID text not null, Year int null,
  SpeciesFVS text null, SpeciesPLANTS text null, SpeciesFIA text null,
  DBH_Class int null, Death_DBH real null, Current_Ht_Hard real null, Current_Ht_Soft real null,
  Current_Vol_Hard real null, Current_Vol_Soft real null, Total_Volume real null, Year_Died int null,
  Density_Hard real null, Density_Soft real null, Density_Total real null)"""

"""
    write_dbs_snagdet!(dbpath, caseid, standid, rows, coef) -> dbpath

Write the detailed snag report to the `FVS_SnagDet` DBS table (dbsfmdsnag.f). `rows` is the
`(year, detail)` collection where `detail` is a `snag_detail(s)` vector (per species×death-year×DBH-class
cohort). `coef` supplies the FVS/PLANTS/FIA species-code triplet (as `write_dbs_strclass!` does).
"""
function write_dbs_snagdet!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, rows::AbstractVector, coef; metric::Bool = false)
    isempty(rows) && return dbpath
    fvs(i)    = _jsp(coef, i)
    plants(i) = String(strip(coef.code_plants[i]))
    fia(i)    = String(_fiajsp3(coef.code_fia[i]))
    db = _dbs_out_db(dbpath)
    try
        tbl = metric ? "FVS_SnagDet_Metric" : "FVS_SnagDet"
        _ensure_table!(db, metric ? _metric_ddl(_FVS_SNAGDET_CREATE, "FVS_SnagDet") : _FVS_SNAGDET_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 17), ",") * ")")
        for (yr, detail) in rows
            for r in detail
                if metric
                    # metric/fire/vbase/fmsout.f:227-239: DBH*INtoCM, HT*FTtoM, VOL*FT3toM3, DEN/ACRtoHA (REAL*4) before DBSFMDSNAG,
                    # which forms SVLTB = SVLH+SVLS (double) and SDTB = SDH+SDS (REAL*4 sum widened)
                    vh = Float32(r.vh) * 0.028317f0; vs = Float32(r.vs) * 0.028317f0
                    dh = Float32(r.dh) / 0.4046945f0; ds = Float32(r.ds) / 0.4046945f0
                    DBInterface.execute(stmt, (caseid, standid, Int(yr),
                        fvs(r.sp), plants(r.sp), fia(r.sp), Int(r.jcl),
                        Float64(Float32(r.death_dbh) * 2.54f0), Float64(Float32(r.hth) * 0.3048f0), Float64(Float32(r.hts) * 0.3048f0),
                        Float64(vh), Float64(vs), Float64(vh) + Float64(vs), Int(r.yrdied),
                        Float64(dh), Float64(ds), Float64(dh + ds)))
                else
                    DBInterface.execute(stmt, (caseid, standid, Int(yr),
                        fvs(r.sp), plants(r.sp), fia(r.sp), Int(r.jcl),
                        Float64(r.death_dbh), Float64(r.hth), Float64(r.hts),
                        Float64(r.vh), Float64(r.vs), Float64(r.tv), Int(r.yrdied),
                        Float64(r.dh), Float64(r.ds), Float64(r.dt)))
                end
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_StrClass schema (dbsstrclass.f:128-174) — SSTAGE stand-structure classification: up to 3 height strata,
# each with DBHNOM / heights / crown base / cover / the two dominant-crown species (FVS/PLANTS/FIA) / status,
# plus the whole-stand strata count, cover, and structure-class label. Two rows/cycle (Removal_Code 0=before-thin,
# 1=after-thin). All values come from `structure_report` (validated bit-exact vs the sstage.f `.out` report).
const _FVS_STRCLASS_STRATUM_COLS = join(
    ["Stratum_$(k)_DBH real null, Stratum_$(k)_Nom_Ht int null, Stratum_$(k)_Lg_Ht int null, " *
     "Stratum_$(k)_Sm_Ht int null, Stratum_$(k)_Crown_Base int null, Stratum_$(k)_Crown_Cover int null, " *
     "Stratum_$(k)_SpeciesFVS_1 text null, Stratum_$(k)_SpeciesFVS_2 text null, " *
     "Stratum_$(k)_SpeciesPLANTS_1 text null, Stratum_$(k)_SpeciesPLANTS_2 text null, " *
     "Stratum_$(k)_SpeciesFIA_1 text null, Stratum_$(k)_SpeciesFIA_2 text null, Stratum_$(k)_Status_Code int null"
     for k in 1:3], ", ")
const _FVS_STRCLASS_CREATE = "CREATE TABLE IF NOT EXISTS FVS_StrClass(CaseID text not null, StandID text not null, " *
    "Year int null, Removal_Code int null, " * _FVS_STRCLASS_STRATUM_COLS *
    ", Number_of_Strata int null, Total_Cover int null, Structure_Class text null)"

"""
    write_dbs_strclass!(dbpath, caseid, standid, rows, coef) -> dbpath

Write the SSTAGE structure classification to the `FVS_StrClass` DBS table (dbsstrclass.f). `rows` is a
per-report collection of `(year, removal_code, report)` where `report` is a `structure_report` named tuple.
Absent species/strata are stored as "--" / 0 (matching the Fortran emitter).
"""
function write_dbs_strclass!(dbpath::AbstractString, caseid::AbstractString,
                             standid::AbstractString, rows::AbstractVector, coef; metric::Bool = false)
    # dbsstrclass.f:204-240 looks the first two letters up in JSP without leaving the loop: the LAST species with them (ON WI: 66); without one the text stays "--"
    codes(i) = i > 0 && _last_by_label(coef, first(coef.code_alpha[i], 2)) > 0 ? _codes_by_label(coef, first(coef.code_alpha[i], 2), i) : ("--", "--", "--")
    fvs(i) = codes(i)[1]; plants(i) = codes(i)[2]; fia(i) = codes(i)[3]
    db = _dbs_out_db(dbpath)
    try
        # metric/dbsqlite/dbsstrclass.f (BC/ON): FVS_StrClass_Metric; metric/base/sstage.f:700-720 passes DBHS·INtoCM
        # and INT(IHTS·FTtoM) for the four heights (cover/species/status unchanged).
        tbl = metric ? "FVS_StrClass_Metric" : "FVS_StrClass"
        _ensure_table!(db, metric ? replace(_FVS_STRCLASS_CREATE, "FVS_StrClass(" => "FVS_StrClass_Metric(") :
                                    _FVS_STRCLASS_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 46), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        mh(x) = (i = round(Int, x); metric ? Int(unsafe_trunc(Int32, Float32(i) * 0.3048f0)) : i)
        md(x) = metric ? Float64(Float32(x) * 2.54f0) : Float64(x)
        for (yr, cd, rep) in rows
            vals = Any[caseid, standid, Int(yr), Int(cd)]
            for k in 1:3
                if k <= length(rep.strata)
                    st = rep.strata[k]
                    push!(vals, md(st.dbh), mh(st.nomht), mh(st.lght), mh(st.smht),
                          mh(st.crnbase), round(Int, st.cover),
                          fvs(st.sp1), fvs(st.sp2), plants(st.sp1), plants(st.sp2), fia(st.sp1), fia(st.sp2),
                          Int(st.status))
                else
                    push!(vals, 0.0, 0, 0, 0, 0, 0, "--", "--", "--", "--", "--", "--", 0)
                end
            end
            push!(vals, Int(rep.nstr), round(Int, rep.cover), _SS_CLASS_LABEL[rep.class + 1])
            DBInterface.execute(stmt, Tuple(vals))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# dbstrls.f:215-216 inventory-row DG = WORK1(I) of dgdriv.f DO 220: the measured DG (DG>0 .AND. HT>4.5), reset to the
# inside-bark DBH when IDG<2 and it exceeds it; 0 otherwise.
function _inventory_dg(s::StandState, i::Integer)::Float32
    t = s.trees
    dg = t.diam_growth[i]
    (dg > 0f0 && t.height[i] > 4.5f0) || return 0f0
    if s.control.growth_idg < 2
        dbark = t.dbh[i] * variant_bratio(s, t.species[i], t.dbh[i], t.height[i])
        dg > dbark && (dg = dbark)
    end
    return dg
end

# FVS_CalibStats schema (dbscalib.f:88-100) — the DGSCOR large-tree DG-calibration sample statistics per calibrated
# species (one row per species with NUMCAL>0). Written once per stand after calibration.
const _FVS_CALIBSTATS_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_CalibStats(
  CaseID text not null, StandID text not null, TreeSize text not null,
  SpeciesFVSnum int not null, SpeciesFVS text not null, SpeciesPLANTS text not null, SpeciesFIA text not null,
  NumTrees int null, ScaleFactor real null, StdErrRatio real null, WeightToInput real null, ReadCorMult real null)"""

"""
    write_dbs_calibstats!(dbpath, caseid, standid, calib, coef) -> dbpath

Write the DGSCOR large-tree DG-calibration statistics to the `FVS_CalibStats` DBS table (dbscalib.f). One row per
large-tree-calibrated species (`calib.cal_ntree[sp] > 0`): ScaleFactor = exp(COR), StdErrRatio = STDRAT,
WeightToInput = WC, ReadCorMult = exp(COR/WC). Then the small-tree HTG calibration 'SM' rows (regent.f DBSCALIB(2)).
"""
function write_dbs_calibstats!(dbpath::AbstractString, caseid::AbstractString,
                               standid::AbstractString, calib, coef; fnmin::Float32 = 5f0)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_CALIBSTATS_CREATE)
        ins = "INSERT INTO FVS_CalibStats VALUES (" * join(fill("?", 12), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        order = isempty(calib.cal_sp_order) ? Int32.(1:length(calib.cal_ntree)) : calib.cal_sp_order
        for sp in order                                        # DO K=1,MAXSP over IREFI (first-appearance order)
            n = calib.cal_ntree[sp]
            n > 0 || continue
            wc = calib.cal_wci[sp]
            scale = calib.cal_cortem[sp]                       # CORTEM = exp(COR) at calibration time
            # RCORMULT = EXP(LOG(DCORTEM)/DWCI) in REAL*8 (dbscalib.f:163, glibc exp/log) — not Float32 then widened
            readcor = wc > 0f0 ? dexp(dlog(Float64(scale)) / Float64(wc)) : Float64(scale)
            DBInterface.execute(stmt, (caseid, standid, "LG", Int(sp),
                _jsp(coef, sp), String(strip(coef.code_plants[sp])), String(_fiajsp3(coef.code_fia[sp])),
                Int(n), Float64(scale), Float64(calib.cal_stdrat[sp]), Float64(wc), readcor))
        end
        # regent.f → DBSCALIB(2) (dbsqlite/dbscalib.f:118-171): the small-tree HTG calibration 'SM' rows, one per species
        # with CORTEM≠1 or NUMCAL≥FNMIN; StdErrRatio/WeightToInput are never bound (NULL) and ReadCorMult = CORTEM.
        for sp in order
            n = calib.cal_sm_n[sp]; cort = calib.cal_sm_cortem[sp]
            (cort != 1f0 || Float32(n) >= fnmin) || continue
            DBInterface.execute(stmt, (caseid, standid, "SM", Int(sp),
                _jsp(coef, sp), String(strip(coef.code_plants[sp])), String(_fiajsp3(coef.code_fia[sp])),
                Int(n), Float64(cort), missing, missing, Float64(cort)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Stats_Species / FVS_Stats_Stand schemas (dbsstats.f:44-58 / :135-149) — the STATS cruise statistics
# (base/stats.f) written when DATABASE INVSTATS (ISTATS1/ISTATS2) is on.
const _FVS_STATS_SPECIES_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Stats_Species(
  CaseID text not null, StandID text not null, Year int null,
  SpeciesFVS text null, SpeciesPLANTS text null, SpeciesFIA text null,
  TreesPerAcre real, BasalArea real, CubicFeet real, BoardFeet real, FIA_AbvGrdBio real, FIA_AbvGrdCarb real)"""
const _FVS_STATS_SPECIES_METRIC_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Stats_Species_Metric(
  CaseID text not null, StandID text not null, Year int null,
  SpeciesFVS text null, SpeciesPLANTS text null, SpeciesFIA text null,
  BoardM real, CubicM real, TreesPerHa real, BasalArea real)"""
const _FVS_STATS_STAND_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Stats_Stand(
  CaseID text not null, StandID text not null, Year int null, Characteristic text null,
  Average real, Standard_Dev real, Coeff_of_Var real, Sample_Size int, Conf_Level_Percent int,
  CI_LB real, CI_UB real, Samp_Error_Percent real, Samp_Error_Units real)"""

"""
    write_dbs_stats!(dbpath, caseid, standid, stats, coef, variant) -> dbpath

DBSSTATS (dbsstats.f) for the `inventory_stats` result `(year, species, stand)`: the TBL-2 FVS_Stats_Stand rows
(stats.f:150-157, only when IPTINV > 1) and one TBL-1 FVS_Stats_Species row per species present (stats.f:160).
BC/ON (metric/dbsqlite/dbsstats.f): FVS_Stats_Species_Metric with BoardM, CubicM, TreesPerHa, BasalArea.
REAL*4 values are bound as DOUBLE (dbsstats.f:113-118 / 186-192); Sample_Size = NINT(IPTINV), Conf_Level_Percent =
NINT(SIGLEVEL). Species codes: JSP / PLNJSP / FIAJSP of the last species whose JSP matches SPECCD(1:2) (ON has two species SA).
"""
function write_dbs_stats!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString, stats, coef,
                          variant::AbstractVariant)
    yr, species, stand = stats
    db = _dbs_out_db(dbpath)
    try
        if !isempty(stand)
            _ensure_table!(db, _FVS_STATS_STAND_CREATE)
            stmt = DBInterface.prepare(db, "INSERT INTO FVS_Stats_Stand VALUES (" * join(fill("?", 13), ",") * ")")
            for (lab, xbar, sd, cv, n, sig, ul, uu, sep, seu) in stand
                DBInterface.execute(stmt, (caseid, standid, yr, lab, Float64(xbar), Float64(sd), Float64(cv), n,
                    round(Int, sig), Float64(ul), Float64(uu), Float64(sep), Float64(seu)))
            end
        end
        if !isempty(species) && _metric_variant(variant)
            _ensure_table!(db, _FVS_STATS_SPECIES_METRIC_CREATE)
            stmt = DBInterface.prepare(db, "INSERT INTO FVS_Stats_Species_Metric VALUES (" * join(fill("?", 10), ",") * ")")
            for (sp, tph, ba, cm, bm, _, _) in species
                DBInterface.execute(stmt, (caseid, standid, yr, _codes_by_label(coef, first(coef.code_alpha[sp], 2), sp)..., Float64(bm), Float64(cm),
                    Float64(tph), Float64(ba)))
            end
        elseif !isempty(species)
            _ensure_table!(db, _FVS_STATS_SPECIES_CREATE)
            stmt = DBInterface.prepare(db, "INSERT INTO FVS_Stats_Species VALUES (" * join(fill("?", 12), ",") * ")")
            for (sp, tpa, ba, cf, bf, bio, carb) in species
                DBInterface.execute(stmt, (caseid, standid, yr, _codes_by_label(coef, first(coef.code_alpha[sp], 2), sp)..., Float64(tpa), Float64(ba),
                    Float64(cf), Float64(bf), Float64(bio), Float64(carb)))
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Regen_Ingrow schema (dbsingrow.f:42-50) — one row per species regenerating in an ingrowth tally (estab.f
# label 258, DATABASE REGREPTS ⇒ IREG5). IngrowthTpa is declared int but bound as a DOUBLE (dbsingrow.f:92).
const _FVS_REGEN_INGROW_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Regen_Ingrow(
  CaseID text not null, StandID text not null, Year int null, IngrowthTotalTpa real null,
  SpeciesFVS text null, SpeciesPLANTS text null, SpeciesFIA text null, IngrowthTpa int null)"""

"""
    write_dbs_regen_ingrow!(dbpath, caseid, standid, rows, coef) -> dbpath

DBSINGROW (dbsingrow.f): `rows` = the stand's `(KDT, TTOTTP, [(species, TOTTPA)...])` ingrowth tallies; one row per
species (TOTTPA > 0, species order). Codes JSP / PLNJSP / FIAJSP of the species whose JSP equals NSP(M,1)(1:2).
"""
function write_dbs_regen_ingrow!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString, rows, coef)
    all(r -> isempty(r[3]), rows) && return dbpath    # DBSINGROW is called for a species with trees only (estab.f:1628)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_REGEN_INGROW_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO FVS_Regen_Ingrow VALUES (" * join(fill("?", 8), ",") * ")")
        for (kdt, ttot, sps) in rows, (sp, tpa) in sps
            DBInterface.execute(stmt, (caseid, standid, Int(kdt), Float64(ttot), _jsp(coef, sp),
                String(strip(coef.code_plants[sp])), String(_fiajsp3(coef.code_fia[sp])), Float64(tpa)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Summary2 (vdbsqlite/dbssumry.f:330-372) / FVS_Summary2_Metric, FVS_Summary2_East_Metric (metric dbssumry.f:395-466;
# East = VARACD CS/LS/NE/SN/ON). The East INSERT names exactly the CREATEd columns (unlike DBSSUMRY's East table).
const _FVS_SUMMARY2_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Summary2 (CaseID text not null,StandID text not null,Year int,RmvCode int,Age int,
  Tpa real,TPrdTpa real,BA real,SDI int,ZeideSDI int,ReinekeSDI int,SDIMax int,RDSDI real,CCF int,TopHt int,QMD real,
  GMD real,TCuFt real,TPrdTCuFt real,MCuFt real,TPrdMCuFt real,SCuFt real,TPrdSCuFt real,BdFt real,TPrdBdFt real,
  RTpa real,RTCuFt real,RMCuFt real,RSCuFt real,RBdFt real,PrdLen int,Acc real,Mort real,MAI real,ForTyp int,
  SizeCls int,StkCls int)"""
const _FVS_SUMMARY2_METRIC_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Summary2_Metric (CaseID text not null,StandID text not null,Year int,RmvCode int,
  Age int,Tph real,TPrdTph real,BA real,SDI int,CCF int,TopHt int,QMD real,TCuM real,TPrdTCuM real,MCuM real,
  TPrdMCuM real,NABdM real,TPrdNABdM real,RTph real,RTCuM real,RMCuM real,RNABdM real,PrdLen int,Acc real,Mort real,
  MAI real,ForTyp int,SizeCls int,StkCls int)"""
const _FVS_SUMMARY2_EAST_METRIC_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Summary2_East_Metric (CaseID text not null,StandID text not null,Year int,RmvCode int,
  Age int,Tph real,TPrdTph real,BA real,SDI int,CCF int,TopHt int,QMD real,MCuM real,TPrdMCuM real,SCuM real,
  TPrdSCuM real,NCuM real,TPrdNCuM real,RTph real,RMCuM real,RSCuM real,RNCuM real,PrdLen int,Acc real,Mort real,
  MAI real,ForTyp int,SizeCls int,StkCls int)"""

"""
    write_dbs_summary2!(dbpath, caseid, standid, rows; metric=false, east=false) -> dbpath

DBSSUMRY2: `rows` are `summary2_rows` column tuples (io/summary.jl), one INSERT each.
"""
function write_dbs_summary2!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString, rows;
                             metric::Bool = false, east::Bool = false)
    create, tbl = !metric ? (_FVS_SUMMARY2_CREATE, "FVS_Summary2") :
                  east ? (_FVS_SUMMARY2_EAST_METRIC_CREATE, "FVS_Summary2_East_Metric") :
                         (_FVS_SUMMARY2_METRIC_CREATE, "FVS_Summary2_Metric")
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, create)
        n = metric ? 29 : 37
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", n), ",") * ")")
        for r in rows
            DBInterface.execute(stmt, (caseid, standid, r...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Regen_SitePrep (dbssiteprep.f:85-93, IREG2) / FVS_Regen_HabType (dbsplothab.f:85-91, IREG3) / FVS_Regen_Tally
# (dbstally.f, IREG4; the metric build's metric/dbsqlite/dbstally.f writes FVS_Regen_Tally_Metric). DBSTALLY CREATEs the table
# with ProbStock when its first call has PRBSTK ≤ 1 (the estb/AK probability of stocking), without it when PRBSTK > 1 (the
# strp/ls/metric 1.1 flag, dbstally.f:42 GOTO 100); a later ProbStock INSERT into a table created without that column fails
# to prepare ⇒ IREG4 = 0 for the rest of the run.
const _FVS_REGEN_SITEPREP_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Regen_SitePrep(CaseID text not null,StandID text not null,YearNone int null,
  YearMech int null,YearBurn int null,PcntNone int null,PcntMech int null,PcntBurn int null)"""
const _FVS_REGEN_HABTYPE_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Regen_HabType(CaseID text not null,StandID text not null,Series text null,
  GroupNum int null,HabitatType text null,NumPlots int null)"""
_regen_tally_create(tbl::AbstractString, prob::Bool, met::Bool) =
    "CREATE TABLE IF NOT EXISTS $tbl(CaseID text not null,StandID text not null,Year int null," *
    (prob ? "ProbStock real null," : "") * "TallyNumber int null,SpeciesFVS text null,SpeciesPLANTS text null," *
    "SpeciesFIA text null," * (met ? "TphAll int null,PctOfTotalAll int null,TphBest int null,PctOfTotalBest int null," *
                                     "AverageHt real null,TphLt76cm int null,PctOfTotalLt76cm int null)" :
                                     "TpaAll int null,PctOfTotalAll int null,TpaBest int null,PctOfTotalBest int null," *
                                     "AverageHt real null,TpaSmall int null,PctOfTotalSmall int null)")

"""
    write_dbs_regen_rows!(dbpath, caseid, standid, rows, s; metric=false) -> dbpath

The establishment report section's DBS calls (estb/estab.f:1545-1600, ak/estab.f:2373-2428, strp/estab.f:781-788,
ls/estab.f:784-789, metric/strp/estab.f:739-810) in call order: `(:siteprep, (J,K,L,N,NN,ITEMP))` → DBSSITEPREP,
`(:habtype, (IHABT(M), M))` → DBSPLOTHAB (HABTYP(M)/SERIES(M) from estb/estab.f:114-138), `(:tally, row)` → DBSTALLY.
"""
function write_dbs_regen_rows!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString, rows,
                               s::StandState; metric::Bool = false)
    c = s.control; coef = s.coef
    db = _dbs_out_db(dbpath)
    try
        for (kind, v) in rows
            if kind === :siteprep
                _ensure_table!(db, _FVS_REGEN_SITEPREP_CREATE)
                DBInterface.execute(db, "INSERT INTO FVS_Regen_SitePrep VALUES (?,?,?,?,?,?,?,?)",
                                    (caseid, standid, v...))
            elseif kind === :habtype
                _ensure_table!(db, _FVS_REGEN_HABTYPE_CREATE)
                n, m = v
                DBInterface.execute(db, "INSERT INTO FVS_Regen_HabType VALUES (?,?,?,?,?,?)",
                                    (caseid, standid, ES_HAB_SERIES[m], m, ES_HABTYP[m], n))
            elseif kind === :sprout
                # dbssprt.f (metric/dbsqlite/dbssprt.f: FVS_Regen_Sprouts_Metric, SprtTph)
                tbl = metric ? "FVS_Regen_Sprouts_Metric" : "FVS_Regen_Sprouts"
                _ensure_table!(db, "CREATE TABLE IF NOT EXISTS $tbl(CaseID text not null,StandID text not null," *
                    "Year int null,SpeciesFVS text null,SpeciesPLANTS text null,SpeciesFIA text null," *
                    (metric ? "SprtTph int" : "SprtTpa int") * ",SprtAveHt real)")
                s1, s2, s3 = _regen_sp_codes(s, v.sp)
                h = Float64(v.ht)
                DBInterface.execute(db, "INSERT INTO $tbl VALUES (?,?,?,?,?,?,?,?)",
                                    (caseid, standid, v.iyear + 1, s1, s2, s3, v.tpa, isnan(h) ? missing : h))
            elseif kind === :tally
                c.regen_tally_off && continue
                tbl = metric ? "FVS_Regen_Tally_Metric" : "FVS_Regen_Tally"
                prob = v.prbstk <= 1f0
                cols = String[r[2] for r in DBInterface.execute(db, "PRAGMA table_info($tbl)")]
                if isempty(cols)
                    DBInterface.execute(db, _regen_tally_create(tbl, prob, metric))
                elseif prob && !("ProbStock" in cols)
                    c.regen_tally_off = true             # dbstally.f: fsql3_prepare fails ⇒ IREG4 = 0
                    continue
                end
                s1, s2, s3 = _regen_sp_codes(s, v.sp)
                vals = (v.iyear, v.ntally, s1, s2, s3, v.sumtpa, v.sumpct, v.besttpa, v.bestpct, Float64(v.aveht),
                        v.pastpa, v.paspct)
                names = metric ? "TphAll,PctOfTotalAll,TphBest,PctOfTotalBest,AverageHt,TphLt76cm,PctOfTotalLt76cm" :
                                 "TpaAll,PctOfTotalAll,TpaBest,PctOfTotalBest,AverageHt,TpaSmall,PctOfTotalSmall"
                if prob
                    DBInterface.execute(db, "INSERT INTO $tbl (CaseID,StandID,Year,ProbStock,TallyNumber,SpeciesFVS," *
                        "SpeciesPLANTS,SpeciesFIA,$names) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                        (caseid, standid, vals[1], Float64(v.prbstk), vals[2:end]...))
                else
                    DBInterface.execute(db, "INSERT INTO $tbl (CaseID,StandID,Year,TallyNumber,SpeciesFVS," *
                        "SpeciesPLANTS,SpeciesFIA,$names) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                        (caseid, standid, vals...))
                end
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# dbstally.f / dbssprt.f species columns: CSP = NSP(I,1) ("ALL" for the total row); the LAST species I with JSP(I) = CSP(1:2)
# supplies JSP/PLNJSP/FIAJSP.
function _regen_sp_codes(s::StandState, sp::Int)
    sp == 0 && return ("ALL", "ALL", "ALL")
    return _codes_by_label(s.coef, _nsp2(s, sp), sp)             # CSP = NSP(I,1), which SPCODES leaves, sought among JSP, which it changes
end
"The last species whose JSP is the two-character `label`, or 0. JSP is blank in the unused places (`__`) and where a SPCODES card left it blank."
function _last_by_label(coef, label)::Int
    key = rstrip(label); key == "__" && (key = "")
    n = something(findlast(x -> !isempty(strip(x)), coef.code_plants), length(coef.code_alpha))          # MAXSP of the variant
    return something(findlast(j -> _jsp(coef, j) == key, 1:n), 0)
end
"JSP, PLNJSP and FIAJSP of the last species whose JSP is the two-character `label`; without one (unset memory in FVS) those of species `sp`."
function _codes_by_label(coef, label, sp::Int)
    j = _last_by_label(coef, label); j == 0 && (j = sp)
    return (_jsp(coef, j), String(strip(coef.code_plants[j])), String(_fiajsp3(coef.code_fia[j])))
end

# estb/estab.f:114-138 (ak/estab.f the same DATA): the 16 habitat-type groups of the regeneration summary.
const ES_HABTYP = (
    "PSME/ VAGL, LIBO, VACA", "PSME/ CARU, CAGE, GRASS", "PSME/ PHMA, ACGL", "PSME/ SYAL, SPBE, SYOR, ARUV, ARCO",
    "ABGR/ LIBO, CLUN-XETE", "ABGR/ XETE, VAGL, COOC, VACA", "ABGR/ CLUN (EXCEPT CLUN-XETE)",
    "ABGR/ SPBE, ACGL, PHMA, ASCA, SETR", "THPL/ ALL", "TSHE/ ALL", "ABLA/ VAGL, VASC, VACA", "ABLA/ XETE, LIBO",
    "ABLA/ CLUN, GATR", "ABLA/ CAGE, CARU, ACGL, SPBE", "ABLA/ MEFE, ALSI, TSME/ CLUN, XETE, MEFE, STAM",
    "ABLA/ CACA, STAM, LUHI")
const ES_HAB_SERIES = ("DF", "DF", "DF", "DF", "GF", "GF", "GF", "GF", "C", "WH", "AF & MH", "AF & MH", "AF & MH",
                       "AF & MH", "AF & MH", "AF & MH")

# FVS_Climate schema (dbsclsum.f:33-48) — Climate-FVS per-species Viability-and-Effects report.
const _FVS_CLIMATE_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Climate(
  CaseID text not null, StandID text not null, Year Int null,
  SpeciesFVS text null, SpeciesPLANTS text null, SpeciesFIA text null,
  Viability real null, BA real null, TPA real null, ViabMort real null, dClimMort real null,
  GrowthMult real null, SiteMult real null, MxDenMult real null, AutoEstbTPA real null)"""

"""
    write_dbs_climate!(dbpath, caseid, standid, rows, coef) -> dbpath

Write the Climate-FVS per-species Viability-and-Effects report to the `FVS_Climate` DBS table (dbsclsum.f,
CLIMREDB toggle). `rows` is the `(year, report_vector)` collection, where each `report_vector` is a
`climate_report` result (one NamedTuple per reported species); `coef` supplies the FVS/PLANTS/FIA species codes.
"""
function write_dbs_climate!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, rows::AbstractVector, coef; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric/dbsqlite/dbsclsum.f (BC/ON): the first call CREATEs FVS_Climate_Metric (TPH, AutoEstbTPH) but then
        # INSERTs INTO FVS_Climate (absent) with no ')' before VALUES ⇒ the exec fails ⇒ ICLIM=0 ⇒ an EMPTY
        # FVS_Climate_Metric and no FVS_Climate (MEASURED FVSbc_dbfix tiered climate regime: header only).
        if metric
            any(r -> !isempty(r[2]), rows) && _ensure_table!(db,
                replace(replace(replace(_FVS_CLIMATE_CREATE, "FVS_Climate(" => "FVS_Climate_Metric("),
                                "TPA real" => "TPH real"), "AutoEstbTPA" => "AutoEstbTPH"))
            return dbpath
        end
        _ensure_table!(db, _FVS_CLIMATE_CREATE)
        ins = "INSERT INTO FVS_Climate VALUES (" * join(fill("?", 15), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (yr, rep) in rows
            for r in rep
                sp = r.sp
                DBInterface.execute(stmt, (caseid, standid, Int(yr),
                    _jsp(coef, sp), strip(coef.code_plants[sp]), _fiajsp3(coef.code_fia[sp]),
                    # dbsclsum.f:66-76 builds the INSERT with a list-directed WRITE(SQLStmtStr,*): each REAL*4 reaches
                    # SQLite as 9-significant-digit text (e.g. 0.775909066), not a bound double (jl stored the exact
                    # Float32, 0.7759090662002563 — every FVS_Climate real cell off). _r9 = that text through the
                    # oracle's SQLite 3.33 atof (the same path dbscuts/dbsatrtls take).
                    _r9(r.viab), _r9(r.ba), _r9(r.tpa), _r9(r.mort1), _r9(r.mort2),
                    _r9(r.gmult), _r9(r.sitgm), _r9(r.mxden), _r9(r.potestab)))
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_DM_Stnd_Sum / FVS_DM_Spp_Sum / FVS_DM_Sz_Sum — dwarf-mistletoe summary tables (dbs/dbsmis.f
# DBSMIS2/DBSMIS1/DBSMIS3, gated by the MISRPTS database keyword). Integer columns are NINT-rounded
# to match FVS's SQL_F_INTEGER binds; the DMR/DMI means are stored double.
const _FVS_DM_STNDSUM_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_DM_Stnd_Sum(
  CaseID text not null, StandID text not null, Year int null, Age int null,
  Stnd_TPA int null, Stnd_BA int null, Stnd_Vol int null,
  Inf_TPA int null, Inf_BA int null, Inf_Vol int null,
  Mort_TPA int null, Mort_BA int null, Mort_Vol int null,
  Inf_TPA_Pct int null, Inf_Vol_Pct int null, Mort_TPA_Pct int null, Mort_Vol_Pct int null,
  Mean_DMR real null, Mean_DMI real null)"""

const _FVS_DM_SPPSUM_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_DM_Spp_Sum(
  CaseID text not null, StandID text not null, Year Int null, SpeciesFVS text null, SpeciesPLANTS text null,
  SpeciesFIA text null, Mean_DMR real null, Mean_DMI real null, Inf_TPA int null, Mort_TPA  int null,
  Inf_TPA_Pct int null, Mort_TPA_Pct int null, Stnd_TPA_Pct int null)"""

const _FVS_DM_SZSUM_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_DM_Sz_Sum(
  CaseID text not null, StandID text not null, Year int null, Type text null,
  "0-3in" real null, "3-5in" real null, "5-7in" real null, "7-9in" real null, "9-11in" real null,
  "11-13in" real null, "13-15in" real null, "15-17in" real null, "17-19in" real null, "gt19in" real null)"""

const _FVS_DM_SZSUM_METRIC_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_DM_Sz_Sum_Metric(
  CaseID text not null, StandID text not null, Year int null, Type text null,
  "0-5cm" real null, "5-10cm" real null, "10-15cm" real null, "15-20cm" real null, "20-25cm" real null,
  "25-30cm" real null, "30-35cm" real null, "35-40cm" real null, "40-45cm" real null, "gt45cm" real null)"""

"""
    write_dbs_dm_stndsum!(dbpath, caseid, standid, rows) -> dbpath

Write the per-cycle stand-composite dwarf-mistletoe summary (DBSMIS2 → FVS_DM_Stnd_Sum). `rows` is
the `(year, report)` collection, each `report` a `mistletoe_report` result.
"""
function write_dbs_dm_stndsum!(dbpath::AbstractString, caseid::AbstractString,
                               standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric (BC/ON: metric/newmist/misprt.f:665-670 → metric/dbsqlite/dbsmis.f DBSMIS2): FVS_DM_Stnd_Sum_Metric with
        # TPH/BA/Vol columns NINT(x/ACRtoHA), NINT(BA·FT2pACRtoM2pHA), NINT(VOL·FT3pACRtoM3pHA) (REAL*4 products).
        tbl = metric ? "FVS_DM_Stnd_Sum_Metric" : "FVS_DM_Stnd_Sum"
        _ensure_table!(db, metric ? replace(replace(_FVS_DM_STNDSUM_CREATE, "FVS_DM_Stnd_Sum(" => "FVS_DM_Stnd_Sum_Metric("),
                                            "TPA" => "TPH") : _FVS_DM_STNDSUM_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 19), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        ni(x) = round(Int, x, RoundNearestTiesAway)          # Fortran NINT (misprt.f / dbsmis.f)
        t(x) = metric ? Float32(x) / 0.4046945f0 : x
        b(x) = metric ? Float32(x) * 0.2295643f0 : x
        v(x) = metric ? Float32(x) * 0.0699713f0 : x
        # metric DBSMIS2 (metric/dbsqlite/dbsmis.f:450-454) ends with `Commit` but never opened a transaction (its non-metric
        # twin's Begin is gone) ⇒ the exec fails ⇒ IDM2=0 after the FIRST row: FVS_DM_Stnd_Sum_Metric holds only the
        # first reported year (MEASURED FVSbc_dbfix tiered mistletoe regime, every stand).
        for (yr, rep) in (metric ? rows[1:min(end, 1)] : rows)
            st = rep.stand
            DBInterface.execute(stmt, (caseid, standid, Int(yr), Int(rep.nage),
                ni(t(st.sttpat)), ni(b(st.ba)), ni(v(st.stvol)),
                ni(t(st.sttpai)), ni(b(st.stbai)), ni(v(st.stvoli)),
                ni(t(st.sttpam)), ni(b(st.stbam)), ni(v(st.stvolm)),
                ni(st.stpit), ni(st.stpiv), ni(st.stpmt), ni(st.stpmv),
                Float64(st.stdmr), Float64(st.stdmi)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

"""
    write_dbs_dm_sppsum!(dbpath, caseid, standid, rows, coef) -> dbpath

Write the per-cycle top-4-infected-species dwarf-mistletoe summary (DBSMIS1 → FVS_DM_Spp_Sum). Only
the actually-infected species (`report.species`) are written (FVS skips the `**` blank slots).
"""
function write_dbs_dm_sppsum!(dbpath::AbstractString, caseid::AbstractString,
                              standid::AbstractString, rows::AbstractVector, coef; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric (metric/newmist/misprt.f:648-662 SPINF4_M/SPMRT4_M = SPINF4/SPMRT4 / ACRtoHA → DBSMIS1 NINT):
        # FVS_DM_Spp_Sum_Metric with the TPA columns renamed TPH.
        tbl = metric ? "FVS_DM_Spp_Sum_Metric" : "FVS_DM_Spp_Sum"
        _ensure_table!(db, metric ? replace(replace(_FVS_DM_SPPSUM_CREATE, "FVS_DM_Spp_Sum(" => "FVS_DM_Spp_Sum_Metric("),
                                            "TPA" => "TPH") : _FVS_DM_SPPSUM_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 13), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        t(x) = metric ? Float32(x) / 0.4046945f0 : x
        ni(x) = round(Int, x, RoundNearestTiesAway)          # Fortran NINT (misprt.f / dbsmis.f)
        for (yr, rep) in rows
            for sp in rep.species
                # dbsmis.f DBSMIS1: SpeciesFVS/SpeciesPLANTS/SpeciesFIA = JSP/PLNJSP/FIAJSP of the top-4 species
                DBInterface.execute(stmt, (caseid, standid, Int(yr),
                    _jsp(coef, sp.sp), String(strip(coef.code_plants[sp.sp])),
                    String(_fiajsp3(coef.code_fia[sp.sp])),
                    Float64(sp.mean_dmr), Float64(sp.mean_dmi),
                    ni(t(sp.inf_tpa)), ni(t(sp.mort_tpa)),
                    ni(sp.inf_pct), ni(sp.mort_pct), ni(sp.comp_pct)))
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

"""
    write_dbs_dm_szsum!(dbpath, caseid, standid, rows) -> dbpath

Write the per-cycle by-DBH-class dwarf-mistletoe summary (DBSMIS3 → FVS_DM_Sz_Sum). Each year emits
5 rows (Type = TPA/INF/MRT/DMR/DMI), one per DC statistic, over the 10 2-inch DBH classes. Gated by
the MISTPRT report keyword (PRTMIS) in addition to MISRPTS.
"""
function write_dbs_dm_szsum!(dbpath::AbstractString, caseid::AbstractString,
                             standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric (metric/newmist/misprt.f:652-677 DCTPA_M/DCINF_M/DCMRT_M = x/ACRtoHA → metric/dbsqlite/dbsmis.f DBSMIS3):
        # FVS_DM_Sz_Sum_Metric, by 5-cm class (mistletoe_report.jl); row labels NLABS 'TPH' …
        tbl = metric ? "FVS_DM_Sz_Sum_Metric" : "FVS_DM_Sz_Sum"
        _ensure_table!(db, metric ? _FVS_DM_SZSUM_METRIC_CREATE : _FVS_DM_SZSUM_CREATE)
        t(x) = metric ? x / ACRE_TO_HA : x
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 14), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (yr, rep) in rows
            dc = rep.dbhclass
            for (lab, arr) in ((metric ? "TPH" : "TPA", t.(dc.dctpa)), ("INF", t.(dc.dcinf)), ("MRT", t.(dc.dcmrt)),
                               ("DMR", dc.dcdmr), ("DMI", dc.dcdmi))
                DBInterface.execute(stmt, (caseid, standid, Int(yr), lab,
                    (Float64(arr[j]) for j in 1:10)...))
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_BM_Main schema (dbs/dbsbmmain.f) — WWPB (Westwide Pine Beetle) MAINOUT stand-summary. 23 cols,
# all values double (no NINT). Column order verbatim from the DBSBMMAIN INSERT (SpclTPA is computed for
# the .bmn text report but NOT written here). Gated by the PPBMMAIN DATABASE keyword.
const _FVS_BM_MAIN_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_BM_Main(
  CaseID text not null, StandID text null, Year Int null,
  PreDispBKP real null, PostDispBKP real null, StandRV real null, StandBA real null,
  BAH real null, BA_BtlKld real null, TPA real null, TPAH real null, TPA_BtlKld real null,
  StandVol real null, VolHost real null, VolBtlKld real null, BA_Special real null, Ips_Slash real null,
  BA_San_Remv real null, BKP_San_Remv real null, TPA_SanRemvLv real null, TPA_SanRemLvDd real null,
  VolRemSan real null, VolRemSalv real null)"""

"""
    write_dbs_bm_main!(dbpath, caseid, standid, rows) -> dbpath

Write the WWPB per-year MAINOUT stand-summary to `FVS_BM_Main` (dbs/dbsbmmain.f, PPBMMAIN keyword). `rows`
is the `(year, report)` collection where `report` is the NamedTuple that `bmout!` makes. All 20 model columns are doubles.
"""
function write_dbs_bm_main!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, rows::AbstractVector)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_BM_MAIN_CREATE)
        ins = "INSERT INTO FVS_BM_Main VALUES (" * join(fill("?", 23), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (yr, r) in rows
            DBInterface.execute(stmt, (caseid, standid, Int(yr),
                Float64(r.PreDispBKP), Float64(r.PostDispBKP), Float64(r.StandRV), Float64(r.StandBA),
                Float64(r.BAH), Float64(r.BA_BtlKld), Float64(r.TPA), Float64(r.TPAH), Float64(r.TPA_BtlKld),
                Float64(r.StandVol), Float64(r.VolHost), Float64(r.VolBtlKld), Float64(r.BA_Special),
                Float64(r.Ips_Slash), Float64(r.BA_San_Remv), Float64(r.BKP_San_Remv),
                Float64(r.TPA_SanRemvLv), Float64(r.TPA_SanRemLvDd), Float64(r.VolRemSan), Float64(r.VolRemSalv)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_BM_Tree schema (dbs/dbsbmtree.f) — WWPB TREEOUT per-size-class detail: 5 groups × 10 classes
# (TPA_SC, HOST, TKLD, SPCL, SAN). SAN = sanitation removal (0 absent a harvest keyword).
_bm_cols(prefix) = replace(join(("$(prefix)$(i) real null" for i in 1:WWPB_NSCL), ", "), "_SC10 " => "_10 ")      # the tenth class is TPA_10, TV_10, HV_10, VK_10
const _FVS_BM_TREE_CREATE = string("CREATE TABLE IF NOT EXISTS FVS_BM_Tree(",
    "CaseID text not null, StandID text null, Year Int null, ",
    _bm_cols("TPA_SC"), ", ", _bm_cols("HOST"), ", ", _bm_cols("TKLD"), ", ",
    _bm_cols("SPCL"), ", ", _bm_cols("SAN"), ")")

# FVS_BM_Vol schema (dbs/dbsbmvol.f) — WWPB VOLOUT per-size-class detail: 3 groups × 10 classes
# (TV total vol, HV host vol, VK beetle-killed vol).
const _FVS_BM_VOL_CREATE = string("CREATE TABLE IF NOT EXISTS FVS_BM_Vol(",
    "CaseID text not null, StandID text null, Year Int null, ",
    _bm_cols("TV_SC"), ", ", _bm_cols("HV_SC"), ", ", _bm_cols("VK_SC"), ")")

"""
    write_dbs_bm_tree!(dbpath, caseid, standid, rows) -> dbpath

Write the WWPB TREEOUT per-size-class detail to `FVS_BM_Tree` (dbs/dbsbmtree.f, PPBMTREE). `rows` is the
`(year, report)` collection of `bmout!`. Groups TPA_SC/HOST/TKLD/SPCL from the
per-class report vectors; SAN (sanitation) is 0 absent a harvest keyword.
"""
function write_dbs_bm_tree!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, rows::AbstractVector)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_BM_TREE_CREATE)
        ncol = 3 + 5 * WWPB_NSCL
        ins = "INSERT INTO FVS_BM_Tree VALUES (" * join(fill("?", ncol), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        san = zeros(Float64, WWPB_NSCL)
        for (yr, r) in rows
            vals = Any[caseid, standid, Int(yr)]
            for v in r.tpa_sc; push!(vals, Float64(v)); end
            for v in r.host_sc; push!(vals, Float64(v)); end
            for v in r.tkld_sc; push!(vals, Float64(v)); end
            for v in r.spcl_sc; push!(vals, Float64(v)); end
            append!(vals, Float64.(get(r, :san_sc, san)))
            DBInterface.execute(stmt, vals)
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

"""
    write_dbs_bm_vol!(dbpath, caseid, standid, rows) -> dbpath

Write the WWPB VOLOUT per-size-class detail to `FVS_BM_Vol` (dbs/dbsbmvol.f, PPBMVOL). Groups TV/HV/VK
from the per-class report vectors.
"""
function write_dbs_bm_vol!(dbpath::AbstractString, caseid::AbstractString,
                           standid::AbstractString, rows::AbstractVector)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_BM_VOL_CREATE)
        ncol = 3 + 3 * WWPB_NSCL
        ins = "INSERT INTO FVS_BM_Vol VALUES (" * join(fill("?", ncol), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (yr, r) in rows
            vals = Any[caseid, standid, Int(yr)]
            for v in r.tvol_sc; push!(vals, Float64(v)); end
            for v in r.hvol_sc; push!(vals, Float64(v)); end
            for v in r.volk_sc; push!(vals, Float64(v)); end
            DBInterface.execute(stmt, vals)
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_BM_BKP schema (dbs/dbsbmbkp.f) — WWPB BKPOUT beetle-killing-potential detail. 27 cols. The
# landscape-dispersal columns (SELFBKP/TO_LS/FRM_LS/IN_OW/OUT2OW/PER_SURV) come from the source-absent
# PPMAIN orchestrator ⇒ 0 in the single-stand reconstruction; the rest are kernel-output BKP state.
const _FVS_BM_BKP_CREATE = string("CREATE TABLE IF NOT EXISTS FVS_BM_BKP(",
    "CaseID text not null, StandID text null, Year Int null, ",
    "OLDBKP real null, NEWBKP real null, SELFBKP real null, TO_LS real null, FRM_LS real null, ",
    "IN_OW real null, OUT2OW real null, PER_SURV real null, STRPBKP real null, STRP_SC real null, ",
    "REMBKP real null, RV real null, ",
    join(("DVRV$(i) real null" for i in 1:9), ", "),
    ", TPAFAST real null, BAFAST real null, VOLFAST real null)")

"""
    write_dbs_bm_bkp!(dbpath, caseid, standid, rows) -> dbpath

Write the WWPB BKPOUT beetle-killing-potential detail to `FVS_BM_BKP` (dbs/dbsbmbkp.f, PPBMBKP). Column
order verbatim from the DBSBMBKP arg list. The 6 landscape-dispersal columns are 0 (single-stand harness).
"""
function write_dbs_bm_bkp!(dbpath::AbstractString, caseid::AbstractString,
                           standid::AbstractString, rows::AbstractVector)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_BM_BKP_CREATE)
        ins = "INSERT INTO FVS_BM_BKP VALUES (" * join(fill("?", 27), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (yr, r) in rows
            vals = Any[caseid, standid, Int(yr),
                Float64(r.PreDispBKP), Float64(r.PostDispBKP),  # OLDBKP, NEWBKP
                Float64.(get(r, :flux, (0, 0, 0, 0, 0, 0)))..., # SELFBKP,TO_LS,FRM_LS,IN_OW,OUT2OW,PER_SURV (landscape)
                Float64(r.bkp_strp), Float64(r.bkp_strp_sc),    # STRPBKP, STRP_SC (FINAL 1/2)
                0.0, Float64(r.StandRV)]                        # REMBKP (no harvest), RV (=GRFSTD)
            for i in 1:9; push!(vals, Float64(r.bkp_dvrv[i])); end
            for i in 1:3; push!(vals, Float64(r.bkp_fastk[i])); end   # TPAFAST,BAFAST,VOLFAST
            DBInterface.execute(stmt, vals)
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_RD_Sum schema (dbs/dbsrd.f DBSRD1) — WRD root-disease area summary (metric, per disease type).
const _FVS_RD_SUM_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_RD_Sum(
  CaseID text not null, StandID text null, Year Int null, Age Int null, RD_Type char(1) null,
  Num_Centers Int null, RD_Area real null, Spread_Ft_per_Year real null, Stumps_per_Acre real null,
  Stumps_BA real null, Mort_TPA real null, Mort_CuFt real null, UnInf_TPA real null, Inf_TPA real null,
  Ave_Pct_Root_Inf real null, Live_Merch_CuFt real null, Live_BA real null,
  New_Inf_Prp_Ins real null, New_Inf_Prp_Exp real null, New_Inf_Prp_Tot real null)"""

"""
    write_dbs_rd_sum!(dbpath, caseid, standid, rows) -> dbpath

Write the WRD root-disease-area summary to `FVS_RD_Sum` (dbs/dbsrd.f DBSRD1, RDSUM keyword). `rows` is
the `(year, report)` collection where `report` is a `rd_sum_report` NamedTuple (metric-converted). The
4 new-infection columns come from the CORINF/EXPINF/PRINF accumulators.
"""
function write_dbs_rd_sum!(dbpath::AbstractString, caseid::AbstractString,
                           standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric/dbsqlite/dbsrd.f (BC/ON): FVS_RD_Sum_Metric, the metric column names (the LMTRIC values rdpr.f passes).
        tbl = metric ? "FVS_RD_Sum_Metric" : "FVS_RD_Sum"
        _ensure_table!(db, !metric ? _FVS_RD_SUM_CREATE :
            foldl((a, kv) -> replace(a, kv), ("FVS_RD_Sum(" => "FVS_RD_Sum_Metric(", "Spread_Ft_per_Year" => "Spread_M_per_Year",
                  "Stumps_per_Acre" => "Stumps_per_Ha", "Mort_TPA" => "Mort_TPH", "Mort_CuFt" => "Mort_CuM",
                  "UnInf_TPA" => "UnInf_TPH", "Inf_TPA" => "Inf_TPH", "Live_Merch_CuFt" => "Live_Merch_CuM");
                  init = _FVS_RD_SUM_CREATE))
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 20), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (yr, r) in rows
            DBInterface.execute(stmt, (caseid, standid, Int(yr), r.Age, r.RD_Type, r.Num_Centers,
                Float64(r.RD_Area), Float64(r.Spread), Float64(r.Stumps), Float64(r.Stumps_BA),
                Float64(r.Mort_TPA), Float64(r.Mort_CuFt), Float64(r.UnInf_TPA), Float64(r.Inf_TPA),
                Float64(r.Ave_Pct_Root_Inf), Float64(r.Live_Merch_CuFt), Float64(r.Live_BA),
                Float64(r.New_Inf_Prp_Ins), Float64(r.New_Inf_Prp_Exp), Float64(r.New_Inf_Prp_Tot)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# A CREATE statement with each `from => to` substring renamed (the metric dbsrd.f tables), every rename required to apply.
function _metric_names(sql::AbstractString, kvs::Pair...)
    for kv in kvs
        occursin(kv.first, sql) || error("metric rename: $(kv.first) not in schema")
        sql = replace(sql, kv)
    end
    return sql
end

# FVS_RD_Beetle schema (dbsqlite/dbsrd.f DBSRD3 :472-508) — WRD bark-beetle kill per species and 5-inch DBH class.
const _FVS_RD_BEETLE_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_RD_Beetle (CaseID text not null,StandID text not null,Year Int null,
SpeciesFVS       text not null,SpeciesPLANTS    text not null,SpeciesFIA       text not null,
In_Inf_0_5_DBH       real null,In_Inf_5_10_DBH      real null,In_Inf_10_15_DBH     real null,In_Inf_15_20_DBH     real null,
In_Inf_20_25_DBH     real null,In_Inf_25_30_DBH     real null,In_Inf_30_DBH        real null,In_Inf_Mort          real null,
In_Inf_Live_before   real null,
In_UnInf_0_5_DBH     real null,In_UnInf_5_10_DBH    real null,In_UnInf_10_15_DBH   real null,In_UnInf_15_20_DBH   real null,
In_UnInf_20_25_DBH   real null,In_UnInf_25_30_DBH   real null,In_UnInf_30_DBH      real null,In_UnInf_Mort        real null,
In_UnInf_Live_Before real null,
Outside_0_5_DBH      real null,Outside_5_10_DBH     real null,Outside_10_15_DBH    real null,Outside_15_20_DBH    real null,
Outside_20_25_DBH    real null,Outside_25_30_DBH    real null,Outside_30_DBH       real null,Outside_Mort         real null,
Outside_Live_Before  real null,Stand_Mort_Total     real null)"""

"""
    write_dbs_rd_beetle!(dbpath, caseid, standid, rows, coef) -> dbpath

Write the WRD bark-beetle mortality rows (`rd_bout_rows!`, rd/rdbout.f) to `FVS_RD_Beetle` (dbsqlite/dbsrd.f DBSRD3,
RDIN BBOUT + DATABASE RDBBMORT): the REAL*4 values bound as doubles, species codes from JSP/PLNJSP/FIAJSP.
"""
function write_dbs_rd_beetle!(dbpath::AbstractString, caseid::AbstractString, standid::AbstractString,
                              rows::AbstractVector, coef; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric/dbsqlite/dbsrd.f:610 (BC/ON): FVS_RD_Beetle_Metric, the DBH classes named in cm (the values are rdbout.f's)
        tbl = metric ? "FVS_RD_Beetle_Metric" : "FVS_RD_Beetle"
        _ensure_table!(db, metric ? _metric_names(_FVS_RD_BEETLE_CREATE, "FVS_RD_Beetle " => "FVS_RD_Beetle_Metric ",
            "_0_5_DBH" => "_0_127_DBH", "_5_10_DBH" => "_127_254_DBH", "_10_15_DBH" => "_254_381_DBH",
            "_15_20_DBH" => "_381_508_DBH", "_20_25_DBH" => "_508_635_DBH", "_25_30_DBH" => "_635_762_DBH",
            "_30_DBH" => "_762_DBH") : _FVS_RD_BEETLE_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 34), ",") * ")")
        for (yr, sp, min_, iit, iil, mun, iut, iul, mout, ot, ol, tot) in rows
            DBInterface.execute(stmt, (caseid, standid, Int(yr),
                _jsp(coef, sp), String(strip(coef.code_plants[sp])), String(_fiajsp3(coef.code_fia[sp])),
                Float64.(min_)..., Float64(iit), Float64(iil), Float64.(mun)..., Float64(iut), Float64(iul),
                Float64.(mout)..., Float64(ot), Float64(ol), Float64(tot)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_RD_Det schema (dbs/dbsrd.f DBSRD2) — WRD per-species detail inside root-disease patches:
# DBH at 10/30/50/70/90/100 percentile points for killed + live(in-patch) trees, per-species TPA.
const _FVS_RD_DET_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_RD_Det(
  CaseID text not null, StandID text null, Year Int null, RD_Type char(1) null, RD_Area real null,
  SpeciesFVS text null, SpeciesPLANTS text null, SpeciesFIA text null,
  Mort_10Pctile_DBH real null, Mort_30Pctile_DBH real null, Mort_50Pctile_DBH real null,
  Mort_70Pctile_DBH real null, Mort_90Pctile_DBH real null, Mort_100Pctile_DBH real null,
  Mort_TPA_Total real null,
  Live_10Pctile_DBH real null, Live_30Pctile_DBH real null, Live_50Pctile_DBH real null,
  Live_70Pctile_DBH real null, Live_90Pctile_DBH real null, Live_100Pctile_DBH real null,
  UnInf_TPA_Total real null, Inf_TPA_Total real null, Pct_Roots_Inf real null)"""

"""
    write_dbs_rd_det!(dbpath, caseid, standid, rows, coef) -> dbpath

Write the WRD per-species root-disease detail to `FVS_RD_Det` (dbs/dbsrd.f DBSRD2, RDDETAIL keyword). `rows`
is the `(year, report_vector)` collection where each `report_vector` is a `rd_det_report` result (one NamedTuple
per species with a tree record in the patch); `coef` supplies the FVS/PLANTS/FIA species codes.
"""
function write_dbs_rd_det!(dbpath::AbstractString, caseid::AbstractString,
                           standid::AbstractString, rows::AbstractVector, coef; metric::Bool = false)
    all(isempty(rpt) for (_, rpt) in rows) && return nothing   # DBSRD2 is called per species row (rddout.f:351): none ⇒ no table
    db = _dbs_out_db(dbpath)
    try
        # metric/dbsqlite/dbsrd.f:353 (BC/ON): FVS_RD_Det_Metric, the per-species totals named per hectare
        tbl = metric ? "FVS_RD_Det_Metric" : "FVS_RD_Det"
        _ensure_table!(db, metric ? _metric_names(_FVS_RD_DET_CREATE, "FVS_RD_Det(" => "FVS_RD_Det_Metric(",
            "Mort_TPA_Total" => "Mort_TPH_Total", "UnInf_TPA_Total" => "UnInf_TPH_Total", "Inf_TPA_Total" => "Inf_TPH_Total") :
            _FVS_RD_DET_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", 24), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (yr, rpt) in rows
            for r in rpt
                sp = r.species
                DBInterface.execute(stmt, (caseid, standid, Int(yr), r.RD_Type, Float64(r.RD_Area),
                    _jsp(coef, sp), String(strip(coef.code_plants[sp])), String(_fiajsp3(coef.code_fia[sp])),
                    Float64(r.Mort_pct[1]), Float64(r.Mort_pct[2]), Float64(r.Mort_pct[3]),
                    Float64(r.Mort_pct[4]), Float64(r.Mort_pct[5]), Float64(r.Mort_pct[6]),
                    Float64(r.Mort_TPA),
                    Float64(r.Live_pct[1]), Float64(r.Live_pct[2]), Float64(r.Live_pct[3]),
                    Float64(r.Live_pct[4]), Float64(r.Live_pct[5]), Float64(r.Live_pct[6]),
                    Float64(r.UnInf_TPA), Float64(r.Inf_TPA), Float64(r.Pct_Roots_Inf)))
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_CanProfile schema (dbsfmcanpr.f:97-104) — FFE canopy crown-fuel profile by 1-ft height layer.
const _FVS_CANPROFILE_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_CanProfile(
  CaseID text not null, StandID text not null, Year Int null,
  Height_m real null, Canopy_Fuel_kg_m3 real null, Height_ft real null, Canopy_Fuel_lbs_acre_ft real null)"""

"""
    write_dbs_canprofile!(dbpath, caseid, standid, rows) -> dbpath

Write the FFE canopy crown-fuel profile to the `FVS_CanProfile` DBS table (dbsfmcanpr.f, CANFPROF keyword). `rows`
is the `(year, crfill)` collection where `crfill` is the length-400 `canopy_crfill` vector (lbs/ac-ft by 1-ft
layer). One row per layer `I` with `crfill[I] > 0`: Height_ft=I, Height_m=I·0.3048, fuel in lbs/ac-ft, and the
kg/m³ conversion (·0.45359237/(4046.856422·0.3048)).
"""
function write_dbs_canprofile!(dbpath::AbstractString, caseid::AbstractString,
                               standid::AbstractString, rows::AbstractVector)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_CANPROFILE_CREATE)
        ins = "INSERT INTO FVS_CanProfile VALUES (" * join(fill("?", 7), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        # dbsfmcanpr.f:127-131: CRFILLKG = CRFILL(I)*0.45359237/(4046.856422*0.3048) and HTM = I*0.3048 are REAL*4 expressions (REAL
        # literals, REAL CRFILL, INTEGER I) widened to the DOUBLE PRECISION destinations — not a double-precision computation.
        kgden = 4046.856422f0 * 0.3048f0
        for (yr, crfill) in rows
            for i in eachindex(crfill)
                crfill[i] > 0f0 || continue
                DBInterface.execute(stmt, (caseid, standid, Int(yr),
                    Float64(Float32(i) * 0.3048f0), Float64(crfill[i] * 0.45359237f0 / kgden), Float64(i), Float64(crfill[i])))
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Down_Wood_Vol schema (dbsfmdwvol.f:61-79) — down-wood volume (cuft/ac) by DBH bin × hard/soft.
const _FVS_DWDVOL_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Down_Wood_Vol(
  CaseID text not null, StandID text not null, Year Int null,
  DWD_Volume_0to3_Hard real null, DWD_Volume_3to6_Hard real null, DWD_Volume_6to12_Hard real null,
  DWD_Volume_12to20_Hard real null, DWD_Volume_20to35_Hard real null, DWD_Volume_35to50_Hard real null,
  DWD_Volume_ge_50_Hard real null, DWD_Volume_Total_Hard real null,
  DWD_Volume_0to3_Soft real null, DWD_Volume_3to6_Soft real null, DWD_Volume_6to12_Soft real null,
  DWD_Volume_12to20_Soft real null, DWD_Volume_20to35_Soft real null, DWD_Volume_35to50_Soft real null,
  DWD_Volume_ge_50_Soft real null, DWD_Volume_Total_Soft real null)"""

# FVS_Down_Wood_Cov schema (dbsfmdwcov.f:59-75) — down-wood percent cover by DBH bin × hard/soft.
const _FVS_DWDCOV_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Down_Wood_Cov(
  CaseID text not null, StandID text not null, Year Int null,
  DWD_Cover_3to6_Hard real null, DWD_Cover_6to12_Hard real null, DWD_Cover_12to20_Hard real null,
  DWD_Cover_20to35_Hard real null, DWD_Cover_35to50_Hard real null, DWD_Cover_ge_50_Hard real null,
  DWD_Cover_Total_Hard real null,
  DWD_Cover_3to6_Soft real null, DWD_Cover_6to12_Soft real null, DWD_Cover_12to20_Soft real null,
  DWD_Cover_20to35_Soft real null, DWD_Cover_35to50_Soft real null, DWD_Cover_ge_50_Soft real null,
  DWD_Cover_Total_Soft real null)"""

"Write the FFE down-wood VOLUME (cuft/ac) to FVS_Down_Wood_Vol (dbsfmdwvol.f). `rows[i][5]` = `ffe_down_wood`."
function write_dbs_dwd_vol!(dbpath, caseid::AbstractString, standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        tbl = metric ? "FVS_Down_Wood_Vol_Metric" : "FVS_Down_Wood_Vol"
        _ensure_table!(db, metric ? _metric_ddl(_FVS_DWDVOL_CREATE, "FVS_Down_Wood_Vol") : _FVS_DWDVOL_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 19), ",") * ")")
        # metric/fire/vbase/fmdout.f:442-465: V1(I) = CWDVOL·FT3pACRtoM3pHA (REAL*4)
        cv(x) = metric ? Float32(x) * 0.0699713f0 : x
        for row in rows
            dw = row[5]
            DBInterface.execute(stmt, (caseid, standid, Int(row[1]),
                Float64.(map(cv, dw.vol_hard))..., Float64.(map(cv, dw.vol_soft))...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

"Write the FFE down-wood percent COVER to FVS_Down_Wood_Cov (dbsfmdwcov.f). `rows[i][5]` = `ffe_down_wood`."
function write_dbs_dwd_cov!(dbpath, caseid::AbstractString, standid::AbstractString, rows::AbstractVector; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        tbl = metric ? "FVS_Down_Wood_Cov_Metric" : "FVS_Down_Wood_Cov"      # cover is a percent: no unit conversion (fmdout.f:527)
        _ensure_table!(db, metric ? _metric_ddl(_FVS_DWDCOV_CREATE, "FVS_Down_Wood_Cov") : _FVS_DWDCOV_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 17), ",") * ")")
        for row in rows
            dw = row[5]
            DBInterface.execute(stmt, (caseid, standid, Int(row[1]),
                Float64.(dw.cov_hard)..., Float64.(dw.cov_soft)...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_BurnReport schema (dbsfmburn.f:105-127) — the actual SIMFIRE event's behavior + conditions.
const _FVS_BURNREPORT_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_BurnReport(
  CaseID text not null, StandID text not null, Year int null,
  One_Hr_Moisture real null, Ten_Hr_Moisture real null, Hundred_Hr_Moisture real null,
  Thousand_Hr_Moisture real null, Duff_Moisture real null, Live_Woody_Moisture real null,
  Live_Herb_Moisture real null, Midflame_Wind real null, Slope int null,
  Flame_length real null, Scorch_height real null, Fire_Type text null,
  FuelModl1 int null, Weight1 real null, FuelModl2 int null, Weight2 real null,
  FuelModl3 int null, Weight3 real null, FuelModl4 int null, Weight4 real null)"""

"""
    write_dbs_burnreport!(dbpath, caseid, standid, burns) -> dbpath

Write the SIMFIRE burn events to the `FVS_BurnReport` DBS table (dbsfmburn.f). `burns` is the
`fire.burn_reports` collection (one record per fire) captured by `fmburn!`: dead/live fuel moistures
(×100 = %), midflame wind, flame length, scorch height, and up to four weighted standard fuel models.
Slope is 0 (the SN surface-fire path does not apply a slope term).
"""
function write_dbs_burnreport!(dbpath, caseid::AbstractString, standid::AbstractString, burns::AbstractVector;
                               metric::Bool = false)
    isempty(burns) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        # metric/fire/vbase/fmfout.f:101-104 (BC/ON, reachable since FVS 5315d09e dropped the IFMBRB gate): FWIND·MItoKM,
        # FLAME·FTtoM, SCH·FTtoM (REAL*4) into metric/dbsqlite/dbsfmburn.f FVS_BurnReport_Metric (same columns).
        tbl = metric ? "FVS_BurnReport_Metric" : "FVS_BurnReport"
        _ensure_table!(db, metric ? replace(_FVS_BURNREPORT_CREATE, "FVS_BurnReport(" => "FVS_BurnReport_Metric(") :
                                    _FVS_BURNREPORT_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 23), ",") * ")")
        mik(x) = metric ? Float32(x) * 1.609f0 : Float32(x)        # METRIC.F77 MItoKM
        ftm(x) = metric ? Float32(x) * 0.3048f0 : Float32(x)       # METRIC.F77 FTtoM
        for b in burns
            m = b.mois                                   # 2×5: dead 1/10/100/1000hr+duff, live woody/herb
            fm = b.models                                # vector of (model, weight); pad to 4
            mw(i) = i <= length(fm) ? Int(fm[i][1]) : 0
            # dbsfmburn.f:149 WTB = INT(WT·100.+0.5) (a whole percent bound as double); fmfout.f passes
            # MOIS·100 and INT(FMSLOP·100) — all REAL (Float32) arithmetic before the bind.
            ww(i) = i <= length(fm) ? Float64(unsafe_trunc(Int, Float32(fm[i][2]) * 100f0 + 0.5f0)) : 0.0
            slp = hasproperty(b, :slope) ? unsafe_trunc(Int, Float32(b.slope) * 100f0) : 0
            ftype = hasproperty(b, :fire_type) ? String(b.fire_type) : "SURFACE"  # Fire_Type (fmcfir.f CFTMP)
            DBInterface.execute(stmt, (caseid, standid, Int(b.year),
                Float64(m[1,1]*100f0), Float64(m[1,2]*100f0), Float64(m[1,3]*100f0), Float64(m[1,4]*100f0),
                Float64(m[1,5]*100f0), Float64(m[2,1]*100f0), Float64(m[2,2]*100f0),
                Float64(mik(b.wind)), slp, Float64(ftm(b.flame)), Float64(ftm(b.scorch)), ftype,
                mw(1), ww(1), mw(2), ww(2), mw(3), ww(3), mw(4), ww(4)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Mortality schema (dbsfmmort.f:101-122) — fire-killed vs total TPA by DBH class + BA/vol killed, one row
# PER SPECIES (SpeciesFVS/PLANTS/FIA) plus an 'ALL' aggregate row, matching the live FVSne table.
const _FVS_MORTALITY_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Mortality(
  CaseID text not null, StandID text not null, Year Int null,
  SpeciesFVS text null, SpeciesPLANTS text null, SpeciesFIA text null,
  Killed_class1 real null, Total_class1 real null, Killed_class2 real null, Total_class2 real null,
  Killed_class3 real null, Total_class3 real null, Killed_class4 real null, Total_class4 real null,
  Killed_class5 real null, Total_class5 real null, Killed_class6 real null, Total_class6 real null,
  Killed_class7 real null, Total_class7 real null, Bakill real null, Volkill real null)"""

"Write fire mortality (killed vs total TPA by DBH class + BA/vol killed) to FVS_Mortality (dbsfmmort.f): one row
per species (from `b.species_mort`) plus the stand 'ALL' aggregate row."
function write_dbs_mortality!(dbpath, caseid::AbstractString, standid::AbstractString, burns::AbstractVector;
                             metric::Bool = false)
    isempty(burns) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        # metric builds (metric/fire/vbase/fmfout.f:351-352 → metric/dbsqlite/dbsfmmort.f): FVS_Mortality_Metric, the
        # REAL arrays converted before the call — CLSKIL/ACRtoHA, TOTCLS/ACRtoHA, TOTBAK·FT2pACRtoM2pHA,
        # TOTVOLK·FT3pACRtoM3pHA (METRIC.F77 0.4046945 / 0.2295643 / 0.0699713, Float32).
        tbl = metric ? "FVS_Mortality_Metric" : "FVS_Mortality"
        _ensure_table!(db, metric ? replace(_FVS_MORTALITY_CREATE, "FVS_Mortality(" => "FVS_Mortality_Metric(") :
                                    _FVS_MORTALITY_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 22), ",") * ")")
        tph(x) = metric ? Float32(x) / 0.4046945f0 : Float32(x)
        bam(x) = metric ? Float32(x) * 0.2295643f0 : Float32(x)
        vom(x) = metric ? Float32(x) * 0.0699713f0 : Float32(x)
        clsvals(kil, tot) = (v = Float64[]; for c in 1:7; push!(v, Float64(tph(kil[c])), Float64(tph(tot[c]))); end; v)
        # dbsfmmort.f:122-123 DO J=1,MXSP1 / IF (TOTAL(J,8) .LE. 0) CYCLE — a species row, and the ALL row, only when that
        # row's all-class total (TOTCLS(J,MAXCL1)) is positive: a fire on a treeless stand writes no rows at all.
        for b in burns
            for sm in (hasproperty(b, :species_mort) ? b.species_mort : ())
                sum(sm.totcls) > 0f0 || continue
                DBInterface.execute(stmt, (caseid, standid, Int(b.year), sm.fvs, sm.plants, sm.fia,
                    clsvals(sm.clskil, sm.totcls)..., Float64(bam(sm.bakill)), Float64(vom(sm.volkill))))
            end
            # dbsfmmort.f:147 `IF (TOTAL(J,8) .LE. 0) CYCLE` — the ALL row too: a fire over no trees writes no row
            sum(b.totcls) > 0f0 || continue
            DBInterface.execute(stmt, (caseid, standid, Int(b.year), "ALL", "ALL", "ALL",
                clsvals(b.clskil, b.totcls)..., Float64(bam(b.killed_ba)), Float64(vom(b.killed_vol))))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Consumption schema (dbsfmfuel.f:58-77) — the FFE fuel-consumption & physical-effects report (FMFOUT).
const _FVS_CONSUMPTION_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Consumption(
  CaseID text not null, StandID text not null, Year Int null, Min_Soil_Exp real null,
  Litter_Consumption real null, Duff_Consumption real null, Consumption_lt3 real null, Consumption_ge3 real null,
  Consumption_3to6 real null, Consumption_6to12 real null, Consumption_ge12 real null,
  Consumption_Herb_Shrub real null, Consumption_Crowns real null, Total_Consumption real null,
  Percent_Consumption_Duff real null, Percent_Consumption_ge3 real null, Percent_Trees_Crowning int null,
  Smoke_Production_25 real null, Smoke_Production_10 real null)"""

"Write one FVS_Consumption row per fire (dbsfmfuel.f): the FMFOUT consumption values, REAL bound as double."
function write_dbs_consumption!(dbpath, caseid::AbstractString, standid::AbstractString, burns::AbstractVector;
                                metric::Bool = false)
    isempty(burns) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        tbl = metric ? "FVS_Consumption_Metric" : "FVS_Consumption"
        _ensure_table!(db, metric ? _metric_ddl(_FVS_CONSUMPTION_CREATE, "FVS_Consumption";
                                                extra = ("lt3" => "lt76", "ge3" => "ge76", "ge12" => "ge305")) : _FVS_CONSUMPTION_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 19), ",") * ")")
        # metric/fire/vbase/fmfout.f:226-231: the tons/ac loads × CONV (= TItoTM/ACRtoHA); EXPOSR, PDUFF, PGR3, ICRB unchanged
        cv(x) = metric ? Float32(x) * _CONV_TONS : x
        for b in burns
            c = b.consumption
            DBInterface.execute(stmt, (caseid, standid, Int(b.year), Float64(c.min_soil_exp),
                Float64(cv(c.litter)), Float64(cv(c.duff)), Float64(cv(c.lt3)), Float64(cv(c.ge3)),
                Float64(cv(c.s3to6)), Float64(cv(c.s6to12)), Float64(cv(c.ge12)), Float64(cv(c.herb_shrub)), Float64(cv(c.crowns)),
                Float64(cv(c.total)), Float64(c.pct_duff), Float64(c.pct_ge3), Int(c.pct_crowning),
                Float64(cv(c.smoke25)), Float64(cv(c.smoke10))))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_PotFire (west) / FVS_PotFire_East (SN, CS) schemas (dbsfmpf.f:121-195) and FVS_PotFire_Cond (dbsfmpfc.f:48-62).
const _FVS_POTFIRE_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_PotFire(
  CaseID text not null, StandID text not null, Year int null,
  Surf_Flame_Sev real null, Surf_Flame_Mod real null, Tot_Flame_Sev real null, Tot_Flame_Mod real null,
  Fire_Type_Sev text null, Fire_Type_Mod text null,
  PTorch_Sev real null, PTorch_Mod real null, Torch_Index real null, Crown_Index real null,
  Canopy_Ht int null, Canopy_Density real null,
  Mortality_BA_Sev real null, Mortality_BA_Mod real null, Mortality_VOL_Sev real null, Mortality_VOL_Mod real null,
  Pot_Smoke_Sev real null, Pot_Smoke_Mod real null,
  Fuel_Mod1 int null, Fuel_Mod2 int null, Fuel_Mod3 int null, Fuel_Mod4 int null,
  Fuel_Wt1 real null, Fuel_Wt2 real null, Fuel_Wt3 real null, Fuel_Wt4 real null)"""
const _FVS_POTFIRE_EAST_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_PotFire_East(
  CaseID text not null, StandID text not null, Year int null,
  Flame_Len_Sev real null, Flame_Len_Mod real null, Canopy_Ht int null, Canopy_Density real null,
  Mortality_BA_Sev real null, Mortality_BA_Mod real null, Mortality_VOL_Sev real null, Mortality_VOL_Mod real null,
  Pot_Smoke_Sev real null, Pot_Smoke_Mod real null,
  Fuel_Mod1_Sev int null, Fuel_Mod2_Sev int null, Fuel_Mod3_Sev int null, Fuel_Mod4_Sev int null,
  Fuel_Wt1_Sev real null, Fuel_Wt2_Sev real null, Fuel_Wt3_Sev real null, Fuel_Wt4_Sev real null,
  Fuel_Mod1_Mod int null, Fuel_Mod2_Mod int null, Fuel_Mod3_Mod int null, Fuel_Mod4_Mod int null,
  Fuel_Wt1_Mod real null, Fuel_Wt2_Mod real null, Fuel_Wt3_Mod real null, Fuel_Wt4_Mod real null)"""
const _FVS_POTFIRE_COND_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_PotFire_Cond(
  CaseID text not null, StandID text not null, Fire_Condition text null, Wind_Speed real null,
  Temperature int null, One_Hr_Moisture real null, Ten_Hr_Moisture real null, Hundred_Hr_Moisture real null,
  Thousand_Hr_Moisture real null, Duff_Moisture real null, Live_Woody_Moisture real null,
  Live_Herb_Moisture real null)"""

"""
    write_dbs_potfire!(dbpath, caseid, standid, rows; east=false) -> dbpath

The Potential Fire report (DBSFMPF, dbsfmpf.f): `rows` are `(year, fmpofl_report(...))`. SN and CS write
FVS_PotFire_East (flames + the severe AND moderate fuel models; no crown-fire columns), every other variant
FVS_PotFire. The mortality columns are the INT'd FMPOFL values bound as integers into REAL columns.
"""
function write_dbs_potfire!(dbpath, caseid::AbstractString, standid::AbstractString, rows::AbstractVector;
                            east::Bool = false, metric::Bool = false)
    isempty(rows) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        # metric/fire/vbase/fmpofl.f:341-350 (BC/ON; reachable since FVS 5315d09e dropped `IF (IPFLMB .GT. 0) RETURN`):
        # flames ·FTtoM, torch/crown index ·MItoKM, INT(ACTCBH·FTtoM), INT(POVOLK·FT3pACRtoM3pHA), PSMOKE·P2T·CONV (REAL*4,
        # left to right) into metric/vdbsqlite/dbsfmpf.f — FVS_PotFire_East_Metric for VARACD 'ON' (also SN/CS), else
        # FVS_PotFire_Metric. INT(POKILL·100), PTORCH, CBD and the fuel models/weights are passed unconverted.
        ftm(x) = metric ? Float32(x) * 0.3048f0 : Float32(x)
        mik(x) = metric ? Float32(x) * 1.609f0 : Float32(x)
        cht(r) = metric ? unsafe_trunc(Int, Float32(r.canopy_ht) * 0.3048f0) : r.canopy_ht
        mvo(r, k) = metric ? unsafe_trunc(Int, (k == 1 ? r.povolk_sev : r.povolk_mod) * 0.0699713f0) :
                             (k == 1 ? r.mort_vol_sev : r.mort_vol_mod)
        smk(x) = metric ? Float32(x) * _CONV_TONS : Float32(x)
        sfx = metric ? "_Metric" : ""
        if east
            _ensure_table!(db, replace(_FVS_POTFIRE_EAST_CREATE, "FVS_PotFire_East(" => "FVS_PotFire_East$sfx("))
            stmt = DBInterface.prepare(db, "INSERT INTO FVS_PotFire_East$sfx VALUES (" * join(fill("?", 29), ",") * ")")
            for (yr, r) in rows
                DBInterface.execute(stmt, (caseid, standid, Int(yr), Float64(ftm(r.surf_sev)), Float64(ftm(r.surf_mod)),
                    cht(r), Float64(r.cbd), Float64(r.mort_ba_sev), Float64(r.mort_ba_mod),
                    Float64(mvo(r, 1)), Float64(mvo(r, 2)), Float64(smk(r.smoke_sev)), Float64(smk(r.smoke_mod)),
                    r.smod..., r.swt..., r.fmod..., r.fwt...))
            end
        else
            _ensure_table!(db, replace(_FVS_POTFIRE_CREATE, "FVS_PotFire(" => "FVS_PotFire$sfx("))
            stmt = DBInterface.prepare(db, "INSERT INTO FVS_PotFire$sfx VALUES (" * join(fill("?", 29), ",") * ")")
            for (yr, r) in rows
                DBInterface.execute(stmt, (caseid, standid, Int(yr), Float64(ftm(r.surf_sev)), Float64(ftm(r.surf_mod)),
                    Float64(ftm(r.tot_sev)), Float64(ftm(r.tot_mod)), r.type_sev, r.type_mod,
                    Float64(r.ptorch_sev), Float64(r.ptorch_mod), Float64(mik(r.torch_index)), Float64(mik(r.crown_index)),
                    cht(r), Float64(r.cbd), Float64(r.mort_ba_sev), Float64(r.mort_ba_mod),
                    Float64(mvo(r, 1)), Float64(mvo(r, 2)), Float64(smk(r.smoke_sev)), Float64(smk(r.smoke_mod)),
                    r.fmod..., r.fwt...))
            end
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

"""
    write_dbs_potfire_cond!(dbpath, caseid, standid, cond) -> dbpath

FVS_PotFire_Cond (DBSFMPFC, dbsfmpfc.f): written by FMPOFL in cycle 1 — one "Severe" and one "Moderate" row with the
scenario wind PREWND, INT(POTEMP) and the seven fuel moistures ×100 (REAL*4, bound as doubles).
"""
function write_dbs_potfire_cond!(dbpath, caseid::AbstractString, standid::AbstractString, cond; metric::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric/fire/vbase/fmpofl.f:333-337: PREWND·MItoKM and INT(POTEMP·FtoC1+FtoC2) into FVS_PotFire_Cond_Metric
        tbl = metric ? "FVS_PotFire_Cond_Metric" : "FVS_PotFire_Cond"
        _ensure_table!(db, replace(_FVS_POTFIRE_COND_CREATE, "FVS_PotFire_Cond(" => "$tbl("))
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 12), ",") * ")")
        for (k, lab) in enumerate(("Severe", "Moderate"))
            c = cond[k]
            w = metric ? Float32(c.wind) * 1.609f0 : Float32(c.wind)
            t = metric ? unsafe_trunc(Int, Float32(c.potemp) * 0.554f0 + (-17.7f0)) : c.temp
            DBInterface.execute(stmt, (caseid, standid, lab, Float64(w), t, map(Float64, c.mois)...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_Hrv_Carbon schema (dbsfmhrpt.f:94-100) — harvested-wood-products carbon fate (metric tons C/ha).
const _FVS_HRVCARBON_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Hrv_Carbon(
  CaseID text not null, StandID text not null, Year int null,
  Products real null, Landfill real null, Energy real null, Emissions real null,
  Merch_Carbon_Stored real null, Merch_Carbon_Removed real null)"""

"""
    write_dbs_hrvcarbon!(dbpath, caseid, standid, rows) -> dbpath

Write the harvested-wood-products carbon report to the `FVS_Hrv_Carbon` DBS table (dbsfmhrpt.f). `rows` is
the `(year, report)` collection where `report` is a `harvested_carbon_report` named tuple (Products /
Landfill / Energy / Emissions / Stored / Removed, metric tons C/ha).
"""
function write_dbs_hrvcarbon!(dbpath, caseid::AbstractString, standid::AbstractString, rows::AbstractVector)
    isempty(rows) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_HRVCARBON_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO FVS_Hrv_Carbon VALUES (" * join(fill("?", 9), ",") * ")")
        for (yr, r) in rows
            DBInterface.execute(stmt, (caseid, standid, Int(yr),
                Float64(r.products), Float64(r.landfill), Float64(r.energy), Float64(r.emissions),
                Float64(r.stored), Float64(r.removed)))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_TreeList schema (dbstrls.f).
const _FVS_TREELIST_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_TreeList(
  CaseID text not null, StandID text not null, Year int, PrdLen int, TreeId text,
  TreeIndex int, SpeciesFVS text, SpeciesPLANTS text, SpeciesFIA text,
  TreeVal int, SSCD int, PtIndex int, TPA real, MortPA real,
  DBH real, DG real, Ht real, HtG real, PctCr int, CrWidth real, MistCD int, BAPctile real,
  PtBAL real, TCuFt real, MCuFt real, SCuFt real, BdFt real, MDefect int, BDefect int, TruncHt int,
  EstHt real, ActPt int, Ht2TDCF real, Ht2TDBF real, TreeAge real);
"""

"""
    treelist_snapshot(s, year, prdlen) -> (year, prdlen, rows)

Capture the start-of-cycle (pre-thin) tree list for the FVS_TreeList table — one tuple per
live record (the columns FVSjl computes directly). Called per cycle by `write_sum_file`'s
`cycle_hook`; the tuples are written later by `write_dbs_treelist!`.
"""
# FVS_TreeList/FVS_CutList CrWidth = CRWDTH(I) (base/cwidth.f → cwcalc.f). The WESTERN variants with a ported,
# per-tree-bit-exact cwcalc kernel compute the forest-grown value here (+ the cwcalc.f [0.5,99.9] final clamp); the
# eastern open-grown crown_width() handles the rest (0.5 default for unknown species). Shared by both the live-tree
# snapshot and the cut-record builder so the two tables stay consistent, and by `tree_crwdth` (THINCC/COVER/sprouts).
# BM is the faithful BMMAP + per-forest R6 BF port (bm_cwcalc, shared with FFE); the SO/CA kernels still bake in one forest's R6 BF.
# `barea`: the stand BA CWCALC's Crookston equations read (cwcalc.f:859, floored at 1). The TreeList CrWidth reads the
# current BA; FMCBA/FMCFMD read the stored CRWDTH(I), whose BA at the inventory load is clamped to 1 (they pass it).
function _forest_crwdth(s::StandState, sp::Int, d::Float32, h::Float32, crp; barea::Float32 = s.plot.basal_area)::Float32
    p = s.plot
    # WS (WestSierra) is Region-5: cwcalc.f branches to R5CRWD (a function of sp/D/H only — no forest BF,
    # which R5 skips), so ws_r5crwd is per-tree exact for the TreeList (unlike the R6 BF-baked BM/SO kernels).
    s.variant isa WestSierra && return clamp(ws_r5crwd(sp, d, h), 0.5f0, 99.9f0)
    ifor = Int(p.forest_idx)
    # NC/Klamath: cwcalc.f:382 sends IFOR≤3 and IFOR=5 (505/510/514 + 705 Hoopa) to R5CRWD (MAPNC).
    s.variant isa Klamath && (ifor <= 3 || ifor == 5) && return clamp(nc_r5crwd(sp, d, h), 0.5f0, 99.9f0)
    # SO: cwcalc.f:376 sends IFOR 4-9 (505/506/509/511/701/514→505, 702→701) to R5CRWD (MAPSO).
    s.variant isa SouthCentralOregon && 4 <= ifor <= 9 && return clamp(so_r5crwd(sp, d, h), 0.5f0, 99.9f0)
    # ON: canada/on/cwidth.f → cwcalc.f IWHO=0 (the ON_JSP2 US-code remap + eastern forest-grown equations).
    s.variant isa Ontario && return on_forest_crown_width(sp, d, crp, p.latitude, p.longitude, p.elevation)
    hi = _cr_hopkins(p.latitude, p.longitude, p.elevation)
    # NC R6/BLM/Simpson forests (IFOR 4=611, 6=800, 7=712): NCMAP with the Siskiyou BF — cwcalc.f:478 gives NC's 800
    # the 611 values and CASE(611,712) the same table. _cwcalc_national applies the [0.5,99.9] clamp.
    if s.variant isa Klamath
        eq = _NC_CWMAP[sp]
        return _cwcalc_national(eq, d, h, Float32(crp), barea, p.elevation, hi; bf = get(_R6_CWBF, (611, eq[1:3]), 1f0))
    end
    # SO R6 forests (IFOR 1-3,10 = 601/602/620/799): SOMAP with the KODFOR BF (CASE(601,799)/602/620).
    if s.variant isa SouthCentralOregon
        eq = _SO_CWMAP[sp]
        return _cwcalc_national(eq, d, h, Float32(crp), p.basal_area, p.elevation, hi;
                                bf = get(_R6_CWBF, (Int(p.user_forest_code), eq[1:3]), 1f0))
    end
    # CA/BM: the FVS_TreeList forest-grown CRWDTH applies the R6 forest BF (cwcalc.f IWHO=0), UNLIKE the FFE PERCOV
    # path (fmcba) which is BF-free — so their kernels default to BF-free and the TreeList opts in via forest_bf=true.
    # CA: cwcalc.f:385 sends IFOR≤5 (the R5 forests 505/506/508/511/514) to R5CRWD (MAPCA == OC's) — only the R6/BLM
    # forests (IFOR 6-11) take the CAMAP Crookston/Bechtold path with the forest BF.
    s.variant isa CentralCalifornia && Int(p.forest_idx) <= 5 && return clamp(oc_r5crwd(sp, d, h), 0.5f0, 99.9f0)
    # OC: the same cwcalc.f:385 branch (VARACD 'CA' .OR. 'OC', IFOR≤5 — the R5 forests 505/506/508/511/514 and 518→514 via
    # oc/forkod.f) ⇒ R5CRWD (oc/r5crwd.f ≡ ca/r5crwd.f).
    s.variant isa OregonCoast && Int(p.forest_idx) <= 5 && return clamp(oc_r5crwd(sp, d, h), 0.5f0, 99.9f0)
    s.variant isa CentralCalifornia &&
        return clamp(ca_cwcalc(sp, d, h, Float32(crp), p.basal_area, p.elevation, hi; forest_bf = true,
                               kodfor = Int(p.user_forest_code)), 0.5f0, 99.9f0)
    # BM: the single CRWDTH (bm_cwcalc — cwcalc.f BMMAP + R6 BF for the forkod-remapped KODFOR, clamped).
    s.variant isa BlueMountains &&
        return bm_cwcalc(sp, d, h, Float32(crp), p.basal_area, p.elevation, hi; kodfor = bm_kodfor_remap(Int(p.user_forest_code)))
    wcw = s.variant isa CentralRockies    ? cr_cwcalc :
          s.variant isa OregonCoast       ? ((a...) -> oc_cwcalc(a...; kodfor = Int(p.user_forest_code))) :
          s.variant isa Olympic           ? ((a...) -> op_cwcalc(a...; kodfor = Int(p.user_forest_code))) :
          s.variant isa EasternMontana    ? em_cwcalc :
          s.variant isa InlandEmpire      ? ((a...) -> ie_cwcalc(a...; colville = Int(p.forest_idx) == 5)) :
          s.variant isa Kootenai          ? kt_cwcalc :
          s.variant isa CentralIdaho      ? ci_cwcalc :
          s.variant isa Teton             ? tt_cwcalc :
          s.variant isa Utah              ? ut_cwcalc :
          s.variant isa SoutheastAlaska   ? ak_cwcalc :
          s.variant isa BritishColumbia   ? bc_cwcalc :
          s.variant isa WestCascades      ? ((a...) -> wc_cwcalc(a...; kodfor = Int(p.user_forest_code))) :
          s.variant isa PacificNorthwest  ? ((a...) -> pn_cwcalc(a...; kodfor = Int(p.user_forest_code))) :
          s.variant isa EastCascades      ? ((a...) -> ec_cwcalc(a...; kodfor = Int(p.user_forest_code))) :
          nothing
    wcw === nothing &&
        return crown_width(s.coef, s.species.code2[sp], d, h, 90, 1, p.latitude, p.longitude, p.elevation)
    return clamp(wcw(sp, d, h, Float32(crp), p.basal_area, p.elevation, hi), 0.5f0, 99.9f0)
end


# dbstrls.f / dbscuts.f / dbsatrtls.f TreeId: IDTREE > IDCMP2 (20000000, COMPRESS) ⇒ "CM"+6 digits of IDTREE−IDCMP2;
# IDTREE > IDCMP1 (10000000, ESTAB/sprout) ⇒ "ES"+6 digits of IDTREE−IDCMP1; else the integer, left-justified.
# Fortran I6.6 overflows to '******' past 999999 (live FVSem_up 1807152569290487 2024: TreeId 'ES******', jl 'ES6918002').
_fvs_i66(n::Integer) = n > 999999 ? "******" : lpad(n, 6, '0')
_fvs_tree_id(id::Integer) = id > 20000000 ? "CM" * _fvs_i66(id - 20000000) :
                            id > 10000000 ? "ES" * _fvs_i66(id - 10000000) : string(Int(id))

"""
    _treelist_row(s, i, tpa, mortpa) -> Vector{Any}

One FVS_TreeList / FVS_CutList record (dbstrls.f / dbscuts.f bind the same per-tree columns) for tree record
`i`: [TreeId, TreeIndex, SpeciesFVS, SpeciesPLANTS, SpeciesFIA, TreeVal, SSCD, PtIndex, TPA, MortPA, DBH, DG, Ht,
HtG, PctCr, CrWidth, MistCD, BAPctile, PtBAL, TCuFt, MCuFt, SCuFt, BdFt, MDefect, BDefect, TruncHt, EstHt, ActPt,
Ht2TDCF, Ht2TDBF, TreeAge]. `tpa`/`mortpa` are the per-acre values the caller binds (TreeList: PROB/GROSPC and the
mortality expansion; CutList: WK3/GROSPC and DP=0).
"""
function _treelist_row(s::StandState, i::Integer, tpa::Float64, mortpa::Float64; cycle0::Bool = false,
                       cuts1::Bool = false)
    t = s.trees; c = s.coef; pbal = s.density.point_bal
    sp = Int(t.species[i])
    cw = (_blank_slot(s, sp) && !_has_forest_crwdth(s.variant)) ? t.crown_width[i] :
         tree_crwdth(s, sp, t.dbh[i], t.height[i], t.crown_pct[i])   # CW = CRWDTH(I) (dbstrls.f/dbscuts.f): forest-grown
    cw = fixcw_crwdth(s, sp, t.dbh[i], cw)                            # … as the last CWIDTH call's FIXCW left it
    # cwidth.f IWHO=0 for EVERY variant (live FVSsn CutList/TreeList CrWidth == forest-grown; the open-grown value was wrong)
    # FVS_TreeList metadata columns (dbstrls.f binds): TreeVal=IMC (mort_code), SSCD=ISPECL (special),
    # PtIndex=ITRE (point), MistCD=IDMR (MISGET; 0 on variants without the MISTOE model), MDefect/BDefect=decoded DEFECT
    # (cubic = (DEF−⌊DEF/1e4⌋·1e4)/100; board = DEF−⌊DEF/100⌋·100), EstHt=normht?(normht+5)/100:HT
    # (dbstrls.f:200-202), ActPt=IPVEC(ITRE) (point id). All sourced from jl state.
    df = Int(t.defect[i]); pid = Int(t.plot_id[i])
    mdef = div(df - div(df, 10000) * 10000, 100); bdef = df - div(df, 100) * 100
    # EstHt = (REAL(NORMHT)+5)/100 in REAL (Float32) arithmetic, else HT (dbstrls.f:199-203 / dbscuts.f)
    estht = t.norm_ht[i] > 0 ? Float64((Float32(t.norm_ht[i]) + 5f0) / 100f0) : Float64(t.height[i])
    actpt = (1 <= pid <= length(s.control.ipvec)) ? Int(s.control.ipvec[pid]) : pid   # IPVEC(ITRE), carried COMMON
    return Any[_fvs_tree_id(t.tree_id[i]), Int(i), _jsp(c, sp),
        strip(c.code_plants[sp]), _fiajsp3(c.code_fia[sp]),
        Int(t.mort_code[i]), Int(t.special[i]), pid,           # TreeVal, SSCD, PtIndex
        tpa, mortpa,                                          # TPA, MortPA
        # DG: at the inventory (ICYC=0 and TEM=0) dbstrls.f:215-216 binds WORK1(I), which dgdriv.f:785-805 set to the
        # measured increment when DG>0 .AND. HT>4.5 and to 0 otherwise — not the calibration's −1 "missing" sentinel
        # (MEASURED FVSem_g16 3006831010690 1989: every no-DG record DG 0, jl −1).
        # Cycle 1's CUTS rows (FVS_CutList / FVS_ATRTList, dbscuts.f / dbsatrtls.f:209 DGI=DG(I)) see DG(I) as CRATET's
        # DO 220 left it — the calibration stash's DO-220 DG (MEASURED FVSkt_up 196396140020004 THINBTA 2012 ATRTList).
        # The inventory row's measured increment is first capped (dgdriv.f DO 220, every build): IDG<2 and DG > DBH·BRATIO
        # ⇒ "DG RESET TO INSIDE BARK DBH", DG = DBH·BARK (MEASURED FVSop_up: DG 6.0 on a 5.2" DF reported 4.617039).
        Float64(t.dbh[i]), Float64(cycle0 ? _inventory_dg(s, i) :
                                   cuts1 ? something(_cycle1_do220_dg(s, i), t.diam_growth[i]) :
                                            t.diam_growth[i]), Float64(t.height[i]),
        # HtG: dbstrls.f:256 binds HTG(I). A missing height increment stays 0 (cratet.f converts only HTG>0;
        # apply_growth_input_types! now matches, so no output-side patch is needed).
        Float64(t.ht_growth[i]), Int(t.crown_pct[i]), Float64(cw),
        _dm_report_variant(s.variant) ? Int(t.dmr[i]) : 0,     # MistCD = MISGET(I,IDMR) (dbstrls.f:179); 0 w/o MISTOE
        # PtBAL: IPTBAL = NINT(PTBALT(I)) (dbstrls.f:189, dbscuts.f) — an INTEGER column value
        Float64(t.crown_ratio[i]), round(Int, i <= length(pbal) ? pbal[i] : 0f0, RoundNearestTiesAway),
        Float64(t.cuft_vol[i]), Float64(t.merch_cuft_vol[i]), Float64(t.saw_cuft_vol[i]),
        Float64(t.bdft_vol[i]), mdef, bdef, div(Int(t.trunc[i]) + 5, 100),  # BdFt, MDefect, BDefect, TruncHt
        estht, actpt,                                          # EstHt, ActPt (dbstrls.f: (ITRUNC+5)/100)
        # TreeAge: ABIRTH only when the SLOT's LBIRTH is set (intree.f:190-195 / dbstreesin.f AGE / triple.f:82 —
        # LBIRTH stays with the slot through TREDEL and ESTAB, see TreeList.slot_lbirth), else 0
        Float64(t.merch_top_cf[i]), Float64(t.merch_top_bf[i]), t.slot_lbirth[i] ? Float64(t.birth_age[i]) : 0.0]
end

# FIAJSP as FVS writes it (CSPECIE3 = FIAJSP(ISP), dbstrls.f:222): every variant's blkdat.f DATA holds 3-digit zero-padded
# codes ('015', '073', …) or blank. The jl data keep some western codes unpadded ("15") so resolve_species string-matches
# the input SPCD; pad on output. (Was CR-only: IE/NC/PN/… TreeList/CutList/InvReference rows printed "15" vs live "015".)
# FIAJSP is CHARACTER*3 zero-padded ('073') in every blkdat.f and bound with len_trim (dbsecharv.f:103, dbsmis.f, dbsclsum.f):
# jl's species tables dropped the leading zeros, a blank code ('   ', e.g. CS/NE/LS/PN/WC 'other') stays blank.
_fiajsp3(x) = (y = strip(string(x)); isempty(y) ? y : lpad(y, 3, '0'))

# Variants whose CRWDTH is the western forest-grown cwcalc value in _forest_crwdth (the same list as its branches).
_has_forest_crwdth(v) = v isa WestSierra || v isa Klamath || v isa CentralCalifornia || v isa BlueMountains ||
    v isa CentralRockies || v isa OregonCoast || v isa Olympic || v isa EasternMontana || v isa InlandEmpire ||
    v isa Kootenai || v isa CentralIdaho || v isa Teton || v isa Utah || v isa SoutheastAlaska ||
    v isa BritishColumbia || v isa WestCascades || v isa PacificNorthwest || v isa EastCascades ||
    v isa SouthCentralOregon || v isa Ontario

"""
    tree_crwdth(s, sp, d, h, crp) -> Float32

CRWDTH (base/cwidth.f → cwcalc.f, IWHO=0) for the engine consumers that read the FVS CRWDTH array — THINCC and the
THINPT canopy-cover metric (cuts.f:1228), COVER CVCW (cvcw.f:80) and new ESUCKR sprouts (esuckr.f:314-316). Western
variants: the forest-grown `_forest_crwdth` (same value as FVS_TreeList CrWidth). Eastern variants keep the
`crown_width(…, iwho=0)` forest-grown path they already use.
"""
function tree_crwdth(s::StandState, sp::Int, d::Float32, h::Float32, crp)::Float32
    u = cweqn_crwdth(s, sp, d); isnan(u) || return u          # CWEQN user equation (cwidth.f:67-74) for LSPCWE species
    return cwcalc_crwdth(s, sp, d, h, crp)
end
"JSP(sp) as the DBS writers bind it: FVSjl marks an empty JSP slot (WC/PN/OP 6, 38) with \"__\", live has blanks."
_jsp(c, sp)::String = (a = rstrip(c.code_alpha[sp]); a == "__" ? "" : String(a))       # TRIM: a code read by SPCODES may begin with blanks
"CWCALC(IWHO=0) alone — the value of a direct CWCALC call (no CWEQN override), e.g. ESUCKR's new sprouts (esuckr.f:314)."
function cwcalc_crwdth(s::StandState, sp::Int, d::Float32, h::Float32, crp)::Float32
    _has_forest_crwdth(s.variant) && return _forest_crwdth(s, sp, d, h, crp)
    p = s.plot
    return crown_width(s.coef, s.species.code2[_cwcalc_species(s, sp)], d, h, Float32(crp), 0, p.latitude, p.longitude, p.elevation)
end

"""
    _treelist_dead_row(s, i; estimated = false) -> (row, PTBALT(I))

The `_treelist_row` of dead inventory record `i` (in t.n+1 : t.n+ndead). `estimated`: field 7 of TREELIST, DG(I) instead of WORK1(I).
"""
function _treelist_dead_row(s::StandState, i::Integer; estimated::Bool = false)
    t = s.trees; c = s.coef; g = s.plot.gross_space
    scale = s.plot.pi / g                                # point_basal_area! per-acre scale (PI/GROSPC)
    sp = Int(t.species[i]); dd = t.dbh[i]; pid = Int(t.plot_id[i])
    # PtBAL (dbstrls.f IPTBAL=NINT(PTBALT)): BA of larger records at this dead tree's point. FVS's
    # PTBALT accumulates ALL records (live+dead) in descending DBH, so a dead tree's BAL includes the
    # larger DEAD trees too (only stand BA/SDI excludes dead — that's a separate sum, so the .sum stays
    # bit-exact). Ties: the descending sort is stable on array index, so a record of equal DBH is
    # already accumulated iff its index is lower.
    # PTBALT/PCT of a cycle-0 dead record are what CRATET's dead-inclusive DENSE left (crown_init snapshot);
    # the recompute below is only the fallback for a path that never ran that DENSE.
    kd = i - t.n
    snap = kd <= length(s.calib.cratet_dead_ptbal)
    dbal = 0f0
    if snap
        dbal = s.calib.cratet_dead_ptbal[kd]
    elseif t.n == 0 || _r9_variant(s.variant)    # no live tree: CRATET ends before its DENSE
        dbal = 0f0                               # ptbal.f:60-66 CASE('CS','LS','NE','ON'): PTBALT = 0
    else
        for j in 1:(t.n + t.ndead)
            j == i && continue
            (Int(t.plot_id[j]) == pid) || continue
            (t.dbh[j] > dd || (t.dbh[j] == dd && j < i)) || continue
            dbal += t.tpa[j] * BA_PER_TREE * t.dbh[j]^2 * scale
        end
    end
    bal = dbal; dbal = Float32(round(Int, dbal, RoundNearestTiesAway))   # NINT(PTBALT(I))
    dpct = kd <= length(s.calib.cratet_dead_pct) ? s.calib.cratet_dead_pct[kd] : t.crown_ratio[i]
    cw = tree_crwdth(s, sp, dd, t.height[i], t.crown_pct[i])     # CW = CRWDTH(I), forest-grown
    cw = fixcw_crwdth(s, sp, dd, cw)                              # cwidth.f:271-293 FIXCW on the IREC2 records too
    df = Int(t.defect[i])
    mdef = div(df - div(df, 10000) * 10000, 100); bdef = df - div(df, 100) * 100
    estht = t.norm_ht[i] > 0 ? Float64((Float32(t.norm_ht[i]) + 5f0) / 100f0) : Float64(t.height[i])
    actpt = (1 <= pid <= length(s.control.ipvec)) ? Int(s.control.ipvec[pid]) : pid   # IPVEC(ITRE), carried COMMON
    # intree.f:543-544: input dead records are stored from MAXTRE DOWNWARD (IREC2), so TreeIndex = MAXTRE+1-k.
    rimp = Any[_fvs_tree_id(t.tree_id[i]), variant_maxtre(s.variant) + 1 - (i - t.n), _jsp(c, sp),
        strip(c.code_plants[sp]), _fiajsp3(c.code_fia[sp]),
        Int(t.mort_code[i]), Int(t.special[i]), pid,
        0.0, Float64((dead_prob(s, i, t.n) / g) / dead_fintr(s)),   # TPA=0, MortPA = mortality expansion
        Float64(dd), estimated ? Float64(t.diam_growth[i]) : 0.0, Float64(t.height[i]),    # DBH, DG (WORK1 is 0 here, DG as read), Ht
        0.0, Int(t.crown_pct[i]), Float64(cw),     # HtG=0, PctCr, CrWidth
        _dm_report_variant(s.variant) ? Int(t.dmr[i]) : 0,  # MistCD = MISGET(I,IDMR) (dbstrls.f:326)
        Float64(dpct), Float64(dbal),              # BAPctile (PCT), PtBAL
        Float64(t.cuft_vol[i]), Float64(t.merch_cuft_vol[i]), Float64(t.saw_cuft_vol[i]),
        Float64(t.bdft_vol[i]), mdef, bdef, div(Int(t.trunc[i]) + 5, 100),  # TruncHt (ITRUNC+5)/100
        estht, actpt,
        Float64(t.merch_top_cf[i]), Float64(t.merch_top_bf[i]),
        t.lbirth[i] ? Float64(t.birth_age[i]) : 0.0]
    return rimp, bal
end

function treelist_snapshot(s::StandState, year::Integer, prdlen::Integer; cycle::Int = -1, estimated::Bool = false)
    t = s.trees; c = s.coef; pbal = s.density.point_bal
    g = s.plot.gross_space                      # TPA is per-acre = t.tpa/g (Fortran PROB/GROSPC)
    rows = Vector{Any}[]
    # FVS_TreeList CrWidth = CRWDTH(I). For CR (a western variant) that array is filled by base/cwidth.f →
    # cwcalc.f (IWHO=0, forest-grown Bechtold/Crookston library, actual crown ratio + stand BA/elev/Hopkins),
    # NOT the eastern open-grown crown_width. Precompute the CR stand inputs once; per-tree via cr_cwcalc.

    # CRWDTH: the shared _forest_crwdth dispatch (western cwcalc kernels + [0.5,99.9] clamp, else eastern crown_width).
    # SpeciesFIA: FVS emits the 3-char zero-padded FIA code (FIAJSP). CR's data has 2-digit western codes
    # unpadded ("15","93") vs live "015"/"093" — pad on output (CR-gated; the DATA stays unpadded so
    # resolve_species still string-matches the unpadded input SPCD). Eastern codes are already 3-char.
    # dbstrls.f: DO ISPC=1,MAXSP / DO I3=ISCT(ISPC,1),ISCT(ISPC,2) / I=IND1(I3) — species order, IND1 (SPESRT
    # lineage-key) order within a species: after TRIPLE a record's copies interleave upper/central/lower
    # (measured live BM 41134550010497 2012: TreeIndex 4,1,5,6,2,7,…), NOT ascending record index.
    met = _metric_variant(s.variant)
    # ON inventory list BAPctile: canada/on/cratet.f:160 DENSE (LBKDEN=IDG<2) computes a BACKDATED PCT (dense.f:244), but
    # cratet.f:582 runs DENSE again with LBKDEN=.FALSE. and dense.f:276-277 PCTILE overwrites PCT at the CURRENT diameters,
    # so the list reports the current-DBH PCT (t.crown_ratio) — no swap to the backdated snapshot.
    @inbounds for i in _ind1_order(s)
        r = _treelist_row(s, i, Float64(t.tpa[i] / g), Float64(t.mort_pa[i] / g); cycle0 = cycle == 0 && !estimated, cuts1 = cycle == 0)
        push!(rows, met ? _metric_treelist_row(r, t.trunc[i]) : r)
    end
    # CYCLE-0 DEAD RECORDS (dbstrls.f:308-440): at the inventory year only, FVS appends the input dead
    # trees (HISTORY 6-9) at the bottom of the FVS_TreeList — TPA=0, the mortality expansion in MortPA
    # (P=(PROB/GROSPC)/(FINT/FINTM); PROB = dead_prob), DG=HtG=0, with volume and
    # a point-BAL evaluated against the LIVE stand. jl keeps the dead partition at t.n+1 : t.n+ndead
    # (treeinput.jl). Every variant.
    if cycle == 0 && t.ndead > 0
        # dbstrls.f:319 DO I=IREC2,MAXTRE: ascending FVS index = the REVERSE of jl's dead storage (intree.f files them
        # from MAXTRE downward), so the last-read dead record is written first (MEASURED FVSop_tiered 30194263010497:
        # TreeIndex 1999 then 2000).
        @inbounds for i in (t.n + t.ndead):-1:(t.n + 1)
            rimp, _ = _treelist_dead_row(s, i; estimated)
            push!(rows, met ? _metric_treelist_row(rimp, t.trunc[i]) : rimp)
        end
    end
    return (Int(year), Int(prdlen), rows)
end

# FVS_InvReference schema (dbsinvref.f): a once-per-case dump of the variant's species master
# list — codes, SDI method/max, site index, and the cubic/board volume-equation specs.
const _FVS_INVREF_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_InvReference(
  CaseID text not null, StandID text not null, SpeciesNum int, SpeciesFVS text,
  SpeciesPlants text, SpeciesFIA text, SDIType text, SDIMax int, SiteIndex int,
  CFCruiseType text, CFVolEq text, CFMinDBH real, CFTopDia real, CFStump real,
  CFSawMinDBH real, CFSawTopDia real, CFSawStump real, BFVolEq text, BFMinDBH real,
  BFTopDia real, BFStump real);
"""
# The 2026 "LOCCODE upgrade" of vdbsqlite/dbsreference.f (FVS 60c3adeb, dbsreference.f:36,98-121) adds LocationCode int
# (bound to KODFOR) after StandID. Every variant that links vdbsqlite/dbsreference.f writes it now (the new upstream
# oracles /workspace/.fvsup/oracles/FVS{v}_up). BC links it too once its source list carries the four DB writers every
# US variant has (oracle patch fvs-07; upstream FVSbc did not link).
const _FVS_INVREF_CREATE_LOC = replace(_FVS_INVREF_CREATE, "StandID text not null," => "StandID text not null, LocationCode int,")
_invref_loccode(v) = true

# KODFOR as the variant's FORKOD leaves it — the value dbsreference.f binds to LocationCode and evtstv.f stores as the
# LOCCODE event-monitor variable (TSTV1(60)=KODFOR, 60c3adeb). Almost every forkod.f ends `KODFOR=JFOR(IFOR)` (the
# mapped forest: an unlisted / remapped input code reports the forest actually used, e.g. BM 619→616, NE 930→920);
# KT ends `KODFOR=JFOR(IFOR)` with IFOR the JFOR subscript (not KOTFOR, which kt keeps in forest_idx); SN's forkod
# rebuilds KODFOR = JFOR(IFOR)*100+KODIST, which sn_forkod_remap! already writes back to user_forest_code; ON has no
# remap (input KODFOR). MEASURED vs the new-oracle FVS_InvReference goldens (test/fixtures/upstream_1220).
_variant_jfor(::BlueMountains) = BM_JFOR
_variant_jfor(::CentralCalifornia) = CA_JFOR
_variant_jfor(::CentralIdaho) = CI_JFOR
_variant_jfor(::CentralStates) = _CS_JFOR
_variant_jfor(::EastCascades) = EC_JFOR
_variant_jfor(::CentralRockies) = _CR_JFOR
_variant_jfor(::Klamath) = NC_JFOR
_variant_jfor(::InlandEmpire) = IE_JFOR
_variant_jfor(::PacificNorthwest) = PN_JFOR
_variant_jfor(::SoutheastAlaska) = AK_JFOR
_variant_jfor(::Kootenai) = KT_JFOR
_variant_jfor(::LakeStates) = _LS_JFOR
_variant_jfor(::Olympic) = OP_JFOR
_variant_jfor(::EasternMontana) = EM_JFOR
_variant_jfor(::OregonCoast) = OC_JFOR
_variant_jfor(::Utah) = UT_JFOR
_variant_jfor(::Northeast) = _NE_JFOR
_variant_jfor(::SouthCentralOregon) = SO_JFOR
_variant_jfor(::WestSierra) = WS_JFOR
_variant_jfor(::WestCascades) = WC_JFOR
_variant_jfor(::Teton) = TT_JFOR
_variant_jfor(::AbstractVariant) = nothing

function stand_kodfor(s)::Int
    v = s.variant; p = s.plot
    v isa BritishColumbia && return 0                       # canada/bc/forkod.f, run by every PROCESS (bc initre.f:387)
    (v isa Ontario || v isa Southern) && return Int(p.user_forest_code)
    jf = _variant_jfor(v)
    jf === nothing && return Int(p.user_forest_code)
    ifor = v isa Kootenai ? kt_ifor(p) : Int(p.forest_idx)
    return 1 <= ifor <= length(jf) ? Int(jf[ifor]) : Int(p.user_forest_code)
end
_invref_kodfor(s) = stand_kodfor(s)

"""
    write_dbs_invref!(dbpath, caseid, standid, s)

Write the per-species inventory-reference rows (FVS_InvReference, dbsinvref.f) for stand `s` —
one row per species in the variant master list: FVS/PLANTS/FIA codes, the SDI method + per-species
SDImax and site index, and the cubic/board volume-equation ids and merch specs (min DBH / top
diameter / stump for total, sawtimber, and board). All data the engine already holds after
`compute_volumes!`. A static reference table, so it is written once per stand.
"""
# The VEQNNC/VEQNNB the variant's VOLEQDEF gave species `sp` (dbsreference.f prints them as CFVolEq/BFVolEq). The
# NVEL variants whose jl volume driver picks its equation table per forest inside the driver (NC/SO/CA/WS/AK)
# leave `species.vol_eq` blank, so the report reads the SAME table their driver dispatches on (VEQNNB = VEQNNC).
function invref_voleq(s::StandState, sp::Int)::String
    s.variant isa Ontario && return on_voleq(s, sp, false)
    ov = _voleqnum_ov(s.control.voleq_cf, sp)
    isempty(ov) || return ov
    return _voleq_default(s, sp)
end
function _voleq_default(s::StandState, sp::Int)::String
    v = s.variant; ifor = Int(s.plot.forest_idx)
    if v isa Klamath                                   # compute_volumes_nc!: R7 BLM (IFOR 5,7) / R6 Siskiyou (4) / R5
        ifor in (5, 7) && return (ifor == 7 && sp == 3) ? "B02BEHW202" : NC_R7_VOL_EQ[sp]
        ifor == 4 && return NC_R6_VOL_EQ[sp]
        return NC_VOL_EQ[sp]
    elseif v isa SouthCentralOregon                    # compute_volumes_so!: R5 forests / Fremont-Winema / Deschutes
        !(ifor <= 3 || ifor == 10) && return SO_R5_VOLEQ[sp]
        return (ifor == 2 || ifor == 3) ? SO_VOLEQ_FR[sp] : SO_VOLEQ[sp]
    elseif v isa CentralCalifornia
        return ca_voleq(ifor, sp)
    elseif v isa OregonCoast || v isa Olympic
        # oc/op sitset.f VOLEQDEF(VAR,IREGN=KODFOR/100,FORST=KODFOR mod 100,DIST='  ',…): region 6 ⇒ R6_EQN westside.
        r6 = r6_voleq_oc_op(s, sp); r6 === nothing || return r6
        (v isa OregonCoast && 500 <= Int(s.plot.user_forest_code) < 600) && return OC_R5_VOL_EQ[sp]
        # BLM forests (7xx): VOLEQDEF → R7_EQN Behre (the table the BLMVOL kernel runs, compute_volumes_{oc,op}!)
        return v isa OregonCoast ? oc_blm_voleq(sp, ifor) : op_blm_voleq(sp, ifor)
    elseif v isa WestSierra
        return WS_VOL_EQ[sp]
    elseif v isa SoutheastAlaska                       # voleqdef.f R10_EQN: FORST '04' (Chugach) CHUEQN, else TONEQN
        if _ak_forst04(Int(s.plot.user_forest_code))
            _ak_is_dem04(sp) && return "A01DEMW000"
            sp == 3 && return "A00DVEW094"
        end
        return AK_INVREF_VOLEQ[sp]
    end
    eq = String(strip(s.species.vol_eq[sp]))
    # Region 9 (NE/CS/LS sitset.f:575-592): a blank VEQNNC with METHC 6/9 (the Clark default) is filled by
    # VOLEQDEF → R9_EQN (voleqdef.f:2237-2249) as '900CLKE' + the species' FIA code (I3, zero-padded).
    # METHC 5 ⇒ '900DVEE' + R9_EQN's FIA→volume-species search (voleqdef.f:2250-2310, r9_dvee_volspp).
    if isempty(eq) && _r9_variant(v)
        m = s.control.sp_methc[sp]
        m in (Int32(6), Int32(9)) && return _r9_clke(s, sp)
        m == Int32(5) && return _r9_dvee_eq(s, sp, 900)
    end
    return eq
end
_r9_dvee_eq(s::StandState, sp::Int, tab::Int) = string(tab) * "DVEE" * lpad(string(r9_dvee_volspp(s, sp)), 3, '0')
_r9_variant(v) = v isa Northeast || v isa CentralStates || v isa LakeStates
_r9_clke(s::StandState, sp::Int) =
    "900CLKE" * lpad(string(something(tryparse(Int, strip(s.coef.code_fia[sp])), 0)), 3, '0')
# VEQNNB: the same sitset.f loop with METHB — 5 ⇒ the variant/forest DVEE board table (r9_dvee_bf_eqtab; an NE forest
# without one keeps a blank VOLEQ ⇒ R9_EQN's '900CLKE'), 6/9 ⇒ '900CLKE'.
function _invref_bf_voleq(s::StandState, sp::Int)
    if s.variant isa Ontario
        q = on_voleq(s, sp, true); k = s.control.on_r9_blank[sp]
        return isempty(q) && k > 0 ? "       " * "0"^k : q
    end
    ov = _voleqnum_ov(s.control.voleq_bf, sp)
    isempty(ov) || return ov
    bf = String(strip(s.control.sp_bf_vol_eq[sp]))
    isempty(bf) || return bf
    if _r9_variant(s.variant) && s.control.sp_methb[sp] == Int32(5)
        tab = r9_dvee_bf_eqtab(s, sp)
        return tab > 0 ? _r9_dvee_eq(s, sp, tab) : _r9_clke(s, sp)
    end
    _r9_variant(s.variant) && isempty(strip(s.species.vol_eq[sp])) && return _r9_clke(s, sp)
    return _voleq_default(s, sp)
end
# VOLEQNUM's equation for the species, "" when none stands.
@inline _voleqnum_ov(v::Vector{String}, sp::Integer) = isempty(v) ? "" : @inbounds v[sp]

"""
    invref_rows(s) -> Vector{Tuple}

The per-species FVS_InvReference rows (without CaseID/StandID/LocationCode) as `s` stands NOW. dbsreference.f runs once at
stand initialisation (before any cycle), so a dated VOLUME/BFVOLUME/SETSITE/SDIMAX activity that fires later must not
show in the table: the driver snapshots the rows before the projection (MEASURED FVSon_tiered kwcov_on volume/setsite).
"""
function invref_rows(s::StandState)
    # dbsreference.f prints DBHMIN/TOPD/… as SITSET left them — fill the per-stand standards even when no volume
    # call has touched them yet (a bare or all-seedling stand never reaches the lazy AK/NVEL initialisation).
    s.control.merch_init || init_merch_standards!(s)
    fiavbc_sitset!(s)                                      # FIAVBC: VEQNNC = NVBEQDEF (sitset.f), no-op otherwise
    c = s.control; co = s.coef; p = s.plot
    nsp = nspecies(s.variant)   # the variant's real species count (code arrays are padded to MAXSP capacity)
    sditype = lpad(c.zeide_sdi ? "ZEIDE" : "REINEKE", 7)   # Fortran right-justifies (e.g. "  ZEIDE")
    rows = Tuple[]
    for sp in 1:nsp
        # dbsreference.f:61-62 DO I=1,MAXSP … IF(TRIM(JSP(I)).EQ.'') CYCLE — a blank JSP slot (jl's "__"
        # placeholder, e.g. WC/PN species 6 and 38) is not a species and gets no row.
        _a = strip(co.code_alpha[sp]); (isempty(_a) || _a == "__") && continue
        if s.variant isa BritishColumbia
            push!(rows, _bc_invref_row(s, sp, sditype)); continue
        end
        push!(rows, (sp,
            _jsp(co, sp), String(strip(co.code_plants[sp])),
            String(_fiajsp3(co.code_fia[sp])), sditype,
            round(Int, p.sp_sdi_def[sp], RoundNearestTiesAway), round(Int, p.sp_site_index[sp], RoundNearestTiesAway),  # NINT (SITEAR(13) can be < 0, ie/cratet.f:80-118)
            c.cf_cruise_type == "I" ? "FIA" : "FVS",          # dbsreference.f:83-87 CFCTYPE 'I' ⇒ 'FIA'
            # sitset.f fills VEQNNC/VEQNNB only for the NVEL methods (legacy_vol.jl) — a legacy method prints blank.
            c.fia_nvb ? c.fvb.nvbeq[sp] : _lv_applies(s) && lv_veqnnc_blank(s, sp) ? "" : invref_voleq(s, sp),
            Float64(c.sp_dbh_min[sp]), Float64(c.sp_top_diam[sp]), Float64(c.sp_stump_ht[sp]),
            Float64(c.sp_scf_dbhmin[sp]), Float64(c.sp_scf_topd[sp]), Float64(c.sp_scf_stump[sp]),
            _lv_applies(s) && lv_veqnnb_blank(s, sp) ? "" : _invref_bf_voleq(s, sp),
            Float64(c.sp_bf_dbhmin[sp]), Float64(c.sp_bf_topd[sp]), Float64(c.sp_bf_stump[sp])))
    end
    return rows
end

# BC (dbsreference.f over canada/bc state): SITEAR is already feet (converted on read), so SiteIndex is the stored
# value. The merch standards are bc/grinit.f:97-108,142's imperial conversions of the metric specs (VEQNNC/VEQNNB
# '---', SCF* never set ⇒ 0).
function _bc_invref_row(s::StandState, sp::Int, sditype::AbstractString)
    co = s.coef; p = s.plot
    si = p.sp_site_index[sp]
    # (the VOLUME / BFVOLUME-changed Control.sp_* — imperial, as stored by bc/grinit.f / bc/initre.f)
    s.control.merch_init || init_merch_standards!(s)
    c = s.control
    return (sp, _jsp(co, sp), String(strip(co.code_plants[sp])), String(_fiajsp3(co.code_fia[sp])),
            sditype, trunc(Int, p.sp_sdi_def[sp] + 0.5f0), trunc(Int, si + 0.5f0), "FVS", "---",
            Float64(c.sp_dbh_min[sp]), Float64(c.sp_top_diam[sp]), Float64(c.sp_stump_ht[sp]), 0.0, 0.0, 0.0, "---",
            Float64(c.sp_bf_dbhmin[sp]), Float64(c.sp_bf_topd[sp]), Float64(c.sp_bf_stump[sp]))
end

function write_dbs_invref!(dbpath::AbstractString, caseid::AbstractString,
                           standid::AbstractString, s::StandState; rows = nothing)
    rows === nothing && (rows = invref_rows(s))
    db = _dbs_out_db(dbpath)
    try
        loc = _invref_loccode(s.variant)
        _ensure_table!(db, loc ? _FVS_INVREF_CREATE_LOC : _FVS_INVREF_CREATE)
        ins = "INSERT INTO FVS_InvReference VALUES (" * join(fill("?", loc ? 22 : 21), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for r in rows
            DBInterface.execute(stmt, (caseid, standid, (loc ? (_invref_kodfor(s),) : ())..., r...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# FVS_CutList schema (dbscuts.f): the per-cycle list of REMOVED records — the FVS_TreeList per-tree columns
# (incl. the SpeciesFVS/SpeciesPLANTS/SpeciesFIA triple), TPA = removed trees/acre (WK3/GROSPC), MortPA = 0.
const _FVS_CUTLIST_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_CutList(
  CaseID text not null, StandID text not null, Year int, PrdLen int, TreeId text,
  TreeIndex int, SpeciesFVS text, SpeciesPLANTS text, SpeciesFIA text,
  TreeVal int, SSCD int, PtIndex int, TPA real, MortPA real,
  DBH real, DG real, Ht real, HtG real, PctCr int, CrWidth real, MistCD int, BAPctile real,
  PtBAL real, TCuFt real, MCuFt real, SCuFt real, BdFt real, MDefect int, BDefect int, TruncHt int,
  EstHt real, ActPt int, Ht2TDCF real, Ht2TDBF real, TreeAge real);
"""

"""
    cutlist_rows(s, removed) -> Vector{Vector{Any}}

DBSCUTS (dbscuts.f): one row per record with WK3(I)>0 — `removed[i]` is the record's total removed TPA over the
cycle's cut methods (PROB at CUTS entry − WK4) — in species order (DO ISPC=1,MAXSP; I3=ISCT(ISPC,1..2); I=IND1(I3)
= species-major, then ascending record), with TPA = WK3/GROSPC and MortPA = DP = 0. Built after DO 1700 and
before TREDEL, so TreeIndex / PtBAL / BAPctile / volumes are the pre-compaction, pre-thin per-tree values.
"""
function cutlist_rows(s::StandState, removed::AbstractVector{Float32})
    t = s.trees; g = s.plot.gross_space
    rows = Vector{Any}[]
    for i in _ind1_order(s)                             # dbscuts.f: species-major IND1 (lineage-key) order
        i <= length(removed) || continue
        removed[i] > 0f0 || continue
        r = _treelist_row(s, i, Float64(removed[i] / g), 0.0; cuts1 = s.control.cycle == Int32(0))
        push!(rows, _metric_variant(s.variant) ?
              _metric_cutlist_row(r, t.trunc[i], i <= length(s.density.point_bal) ? s.density.point_bal[i] : 0f0; cut = true) : r)
    end
    return rows
end

# FVS_ATRTList schema (dbsatrtls.f:62-98) — the same per-tree columns as FVS_CutList.
const _FVS_ATRTLIST_CREATE = replace(_FVS_CUTLIST_CREATE, "FVS_CutList" => "FVS_ATRTList")

"""
    atrtlist_rows(s) -> Vector{Vector{Any}}

DBSATRTLS (dbsatrtls.f:118-185): one row per record with PROB>0 after the thin, species-major (IND1) order,
TPA = PROB/GROSPC, MortPA = DP = 0, TreeIndex = the pre-TREDEL record index.
"""
function atrtlist_rows(s::StandState)
    t = s.trees; g = s.plot.gross_space
    rows = Vector{Any}[]
    for i in _ind1_order(s)                             # dbsatrtls.f:121-127 species-major IND1 order
        t.tpa[i] > 0f0 || continue
        r = _treelist_row(s, i, Float64(t.tpa[i] / g), 0.0; cuts1 = s.control.cycle == Int32(0))
        push!(rows, _metric_variant(s.variant) ? _metric_cutlist_row(r, t.trunc[i], 0f0; cut = false) : r)
    end
    return rows
end

"""
    write_dbs_atrtlist!(dbpath, caseid, standid, cycles)

Write the per-cycle after-treatment rows (`atrtlist_rows`) to FVS_ATRTList (list-directed REAL text, as dbsatrtls.f).
"""
function write_dbs_atrtlist!(dbpath::AbstractString, caseid::AbstractString,
                             standid::AbstractString, cycles; metric::Bool = false, east::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric builds: FVS_ATRTList_Metric / FVS_ATRTList_East_Metric (dbsatrtls.f:122-136), 34 columns
        tbl = metric ? (east ? "FVS_ATRTList_East_Metric" : "FVS_ATRTList_Metric") : "FVS_ATRTList"
        _ensure_table!(db, metric ? _metric_list_create(tbl, "CCuM", east ? "Ht2TDMCM" : "Ht2TDCM ",
                                                        east ? "Ht2TDSBM" : "Ht2TDBM ") : _FVS_ATRTLIST_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", metric ? 34 : 35), ",") * ")")
        for (year, prdlen, rows) in cycles, r in rows
            r === nothing && continue
            DBInterface.execute(stmt, (caseid, standid, Int(year), Int(prdlen), map(v -> v isa AbstractFloat ? _r9(v) : v, r)...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# A REAL*4 value as it reaches SQLite through a gfortran list-directed WRITE into the SQL text (9 significant
# digits, dbscuts.f / dbsatrtls.f), then converted to REAL by the ORACLE's SQLite — FVS bundles SQLite 3.33.0,
# whose sqlite3AtoF is NOT correctly rounded (see _sqlite333_atof), so it is emulated rather than parse(Float64,·).
_r9(x) = _sqlite333_atof(@sprintf("%.9g", Float64(Float32(x))))

"""
    _sqlite333_atof(z) -> Float64

SQLite 3.33.0 `sqlite3AtoF` (sqlite3.c:31590, UTF-8) as compiled into the FVS oracle: the decimal significand is
accumulated in an i64 `s` (digits past `(LARGEST_INT64-9)/10` dropped, shifting the exponent), trailing zeros
folded into the exponent, then `result = s / sqlite3Pow10(e)` (or `s * …`) evaluated in LONGDOUBLE_TYPE = x87
80-bit `long double` (64-bit significand, round-to-nearest-even) and rounded to double on assignment. That double
rounding differs from a correctly rounded parse on some inputs (e.g. "21.4665184" → 21.466518399999998, where
Julia/SQLite ≥3.4x give 21.4665184), which is what live FVS_CutList stores. Emulated with 64-bit BigFloat.
"""
function _sqlite333_atof(z::AbstractString)::Float64
    LARGEST_INT64 = typemax(Int64)
    c = codeunits(strip(z)); n = length(c); i = 1
    sign = 1; s = Int64(0); d = 0; esign = 1; e = 0
    i <= n && c[i] == UInt8('-') && (sign = -1; i += 1)
    i <= n && c[i] == UInt8('+') && sign == 1 && (i += 1)
    isdig(b) = UInt8('0') <= b <= UInt8('9')
    while i <= n && isdig(c[i])
        s = s * 10 + (c[i] - UInt8('0')); i += 1
        if s >= div(LARGEST_INT64 - 9, 10)
            while i <= n && isdig(c[i]); i += 1; d += 1; end
        end
    end
    if i <= n && c[i] == UInt8('.')
        i += 1
        while i <= n && isdig(c[i])
            if s < div(LARGEST_INT64 - 9, 10)
                s = s * 10 + (c[i] - UInt8('0')); d -= 1
            end
            i += 1
        end
    end
    if i <= n && (c[i] == UInt8('e') || c[i] == UInt8('E'))
        i += 1
        if i <= n && c[i] == UInt8('-'); esign = -1; i += 1
        elseif i <= n && c[i] == UInt8('+'); i += 1; end
        while i <= n && isdig(c[i])
            e = e < 10000 ? e * 10 + (c[i] - UInt8('0')) : 10000; i += 1
        end
    end
    e = e * esign + d
    if e < 0; esign = -1; e = -e; else; esign = 1; end
    s == 0 && return sign < 0 ? -0.0 : 0.0
    while e > 0                                            # reduce exponent
        if esign > 0
            s >= div(LARGEST_INT64, 10) && break
            s *= 10
        else
            s % 10 != 0 && break
            s = div(s, 10)
        end
        e -= 1
    end
    s = sign < 0 ? -s : s
    e == 0 && return Float64(s)
    setprecision(BigFloat, 64) do                         # x87 long double: 64-bit significand, nearest-even
        function pow10(E)                                 # sqlite3Pow10 (non-MSVC square-and-multiply)
            x = BigFloat(10); r = BigFloat(1)
            while true
                (E & 1) == 1 && (r *= x)
                E >>= 1
                E == 0 && break
                x *= x
            end
            return r
        end
        bs = BigFloat(s)
        if e > 307
            e >= 342 && return esign < 0 ? 0.0 * s : Float64(sign) * Inf
            scale = pow10(e - 308)
            return esign < 0 ? Float64(Float64(bs / scale) / 1.0e308) : Float64(Float64(bs * scale) * 1.0e308)
        end
        scale = pow10(e)
        return Float64(esign < 0 ? bs / scale : bs * scale)
    end
end

"""
    write_dbs_cutlist!(dbpath, caseid, standid, cycles)

Write the per-cycle removed-record rows (`cutlist_rows`) to FVS_CutList. `cycles` is `[(year, prdlen, rows), …]`.
"""
function write_dbs_cutlist!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, cycles; metric::Bool = false, east::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        # metric builds: FVS_CutList_Metric / FVS_CutList_East_Metric (dbscuts.f:122-136), 34 columns
        tbl = metric ? (east ? "FVS_CutList_East_Metric" : "FVS_CutList_Metric") : "FVS_CutList"
        _ensure_table!(db, metric ? _metric_list_create(tbl, "CCuM", east ? "Ht2TDMCM" : "Ht2TDCM ",
                                                        east ? "Ht2TDSCM" : "Ht2TDBM ") : _FVS_CUTLIST_CREATE)
        ins = "INSERT INTO $tbl VALUES (" * join(fill("?", metric ? 34 : 35), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        # dbscuts.f builds the INSERT with a LIST-DIRECTED WRITE (WRITE(SQLStmtStr,*)), so every REAL reaches SQLite
        # as gfortran's 9-significant-digit text (0.100000001, 10.4069967) — bind that decimal (`_r9`), not the widened REAL.
        for (year, prdlen, rows) in cycles, r in rows
            DBInterface.execute(stmt, (caseid, standid, Int(year), Int(prdlen), map(v -> v isa AbstractFloat ? _r9(v) : v, r)...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

"""
    write_dbs_compute!(dbpath, caseid, standid, var_names, rows)

Write the per-cycle COMPUTE variables to the FVS_Compute table (dbscmpu.f). The schema is
DYNAMIC — one REAL column per COMPUTE variable (`var_names`, in declaration order) — created on
first use; a later stand of the run adds the columns it needs. `rows` is `[(year, [(name,value),…]), …]` (the `compute_collect` from `write_sum_file`);
a variable not yet active in a given cycle is written NULL. Only the growing cycles get a row.
"""
function write_dbs_compute!(dbpath::AbstractString, caseid::AbstractString,
                            standid::AbstractString, var_names::Vector{String}, rows)
    isempty(var_names) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        # The names stand bare in the statements, as in dbscmpu.f:113-126, 138 and 226-233: a name that is no column name for SQLite
        # ("&", TO, …) means no table at all, or (in a table made before) none of the rows which have it.
        bare(sql, x = ()) = try DBInterface.execute(db, sql, x); true catch e; e isa SQLite.SQLiteException || rethrow(); false end
        if isempty([1 for _ in DBInterface.execute(db, "SELECT name FROM sqlite_master WHERE name = 'FVS_Compute'")])
            bare("CREATE TABLE FVS_Compute(CaseID text not null, StandID text not null, Year int null" * join(", $v real null" for v in var_names) * ");") || return dbpath
        else
            for v in var_names; bare("SELECT $v FROM FVS_Compute LIMIT 0;") || bare("ALTER TABLE FVS_Compute ADD COLUMN $v real;"); end      # dbscmpu.f:126-138
        end
        for (year, snap) in rows
            vals = Dict{String,Float32}(snap); names = [v for v in var_names if haskey(vals, v)]
            bare("INSERT INTO FVS_Compute (CaseID,StandID,Year" * join(",$v" for v in names) * ") VALUES (?,?,?" * ",?"^length(names) * ")", Any[caseid, standid, Int(year), (Float64(vals[v]) for v in names)...])
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

"""
    write_dbs_treelist!(dbpath, caseid, standid, cycles)

Write the per-cycle tree snapshots (`treelist_snapshot` tuples) to the FVS_TreeList table.
"""
function write_dbs_treelist!(dbpath::AbstractString, caseid::AbstractString,
                             standid::AbstractString, cycles)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_TREELIST_CREATE)
        ins = "INSERT INTO FVS_TreeList VALUES (" * join(fill("?", 35), ",") * ")"
        stmt = DBInterface.prepare(db, ins)
        for (year, prdlen, rows) in cycles, r in rows
            # r = [TreeId,TreeIndex,SpFVS,SpPLANTS,SpFIA,TPA,MortPA,DBH,DG,Ht,HtG,PctCr,CrWidth,
            #      BAPctile,PtBAL,TCuFt,MCuFt,SCuFt,BdFt,TruncHt,Ht2TDCF,Ht2TDBF,TreeAge]
            DBInterface.execute(stmt, (caseid, standid, year, prdlen, r...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# ── METRIC tree list (BC, ON): metric/dbsqlite dbstrls.f ─────────────────────────────────────────────────────────
# Table FVS_TreeList_Metric (BC) / FVS_TreeList_East_Metric (VARACD CS/LS/NE/SN/ON, dbstrls.f:122-136); the volume
# columns are TCuM/MCuM/CCum and the merch-top heights Ht2TDCM/Ht2TDBM (East: Ht2TDMCM/Ht2TDSCM).
# The metric CutList/ATRTList (dbscuts.f:122-136 / dbsatrtls.f:122-136) share the layout with CCuM for CCum; the
# ATRTList East merch-top column is spelled Ht2TDSBM (dbsatrtls.f:128), the CutList/TreeList one Ht2TDSCM.
_metric_list_create(tbl::AbstractString, ccum::AbstractString, htcm::AbstractString, htbm::AbstractString) = """
CREATE TABLE IF NOT EXISTS $tbl (CaseID text not null,
  StandID text not null,Year int null,PrdLen int null,TreeId text null,TreeIndex int null,SpeciesFVS text null,
  SpeciesPLANTS text null,SpeciesFIA text null,TreeVal int null,SSCD int null,PtIndex int null,TPH real null,
  MortPH real null,DBH real null,DG real null,Ht real null,HtG real null,PctCr int null,CrWidth real null,
  MistCD int null,BAPctile real null,PtBAL real null,TCuM  real null,MCuM  real null,$ccum  real null,
  MDefect int null,BDefect int null,TruncHt int null,EstHt real null,ActPt int null,
  $htcm real null,$htbm real null,TreeAge real null);
"""
_metric_treelist_create(east::Bool) = east ?
    _metric_list_create("FVS_TreeList_East_Metric", "CCum", "Ht2TDMCM", "Ht2TDSCM") :
    _metric_list_create("FVS_TreeList_Metric", "CCum", "Ht2TDCM ", "Ht2TDBM ")

"""
    _metric_treelist_row(r, itrunc) -> Vector{Any}

Convert one imperial `_treelist_row` record `r` (the values dbstrls.f holds before binding) to the metric
dbstrls.f binds (live + dead loops, dbstrls.f:212-378 / 398-554), in FVS's precision: P/DP/DGI/ESTHT/TREAGE are
REAL*8 (dbstrls.f:100), so TPH = P/ACRtoHA, MortPH = DP/ACRtoHA, DG = DGI·INtoCM and EstHt = ESTHT·FTtoM are
DOUBLE ops on the widened REAL; DBH/Ht/HtG/CrWidth·(INtoCM|FTtoM), CFV/WK1/BFV·FT3toM3 and HT2TD·FTtoM are REAL
products; TruncHt = INT(REAL((ITRUNC+5)·.01·FTtoM)) (dbstrls.f:245) from the raw `itrunc` (1/100 ft). The sawlog
cubic column is not bound. Column order follows the INSERT (dbstrls.f:183-192): …,TCuM,MCuM,CCum,…,Ht2TD(I,2),
Ht2TD(I,1),TreeAge.
"""
function _metric_treelist_row(r::AbstractVector, itrunc::Integer)
    f32(x, k) = Float64(Float32(x) * k)                     # REAL×REAL product, widened on bind
    d64(x, k) = Float64(x) / Float64(k)                     # REAL*8 ÷ REAL
    m64(x, k) = Float64(x) * Float64(k)                     # REAL*8 × REAL
    ftrunc = trunc(Int, Float32(itrunc + 5) * 0.01f0 * FT_TO_M)
    # PtIndex: the metric build binds IPVEC(ITRE(I)) (dbstrls.f:298/474 — the imperial dbstrls.f binds ITRE(I)),
    # i.e. the input point id, the same value as ActPt.
    return Any[r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[28],
        d64(r[9], ACRE_TO_HA), d64(r[10], ACRE_TO_HA),         # TPH, MortPH
        f32(r[11], IN_TO_CM), m64(r[12], IN_TO_CM),            # DBH, DG
        f32(r[13], FT_TO_M), f32(r[14], FT_TO_M),              # Ht, HtG
        r[15], f32(r[16], FT_TO_M), r[17], r[18], r[19],       # PctCr, CrWidth, MistCD, BAPctile, PtBAL
        f32(r[20], FT3_TO_M3), f32(r[21], FT3_TO_M3), f32(r[23], FT3_TO_M3),   # TCuM(CFV) MCuM(WK1) CCum(BFV)
        r[24], r[25], ftrunc,                                  # MDefect, BDefect, TruncHt
        m64(r[27], FT_TO_M), r[28],                            # EstHt, ActPt
        f32(r[29], FT_TO_M), f32(r[30], FT_TO_M), r[31]]       # Ht2TD(I,2), Ht2TD(I,1), TreeAge
end

"""
    _metric_cutlist_row(r, itrunc, ptbalt; cut) -> Vector{Any}

Metric DBSCUTS / DBSATRTLS record from an imperial `_treelist_row` `r` (TPA slot = WK3/GROSPC resp. PROB/GROSPC).
Unlike DBSTRLS these build the INSERT with a list-directed WRITE and declare CW,P,DGI,DP,ESTHT,TREAGE REAL
(dbscuts.f:101, dbsatrtls.f:101), so every value is a REAL product (the writer then applies `_r9`): TPH = P/ACRtoHA,
DBH/DG·INtoCM, Ht/HtG/CrWidth/EstHt/HT2TD·FTtoM, CFV/WK1/BFV·FT3toM3; TruncHt = NINT(FLOAT(ITRUNC+5)·.01·FTtoM)
(dbscuts.f:283 — NINT here, INT in dbstrls.f); PtIndex = ITRE(I) (not IPVEC as in dbstrls.f). PtBAL: the CutList
binds NINT(PTBALT·FT2pACRtoM2pHA) (dbscuts.f:236), the ATRTList the unconverted NINT(PTBALT) (dbsatrtls.f:233).
"""
function _metric_cutlist_row(r::AbstractVector, itrunc::Integer, ptbalt::Real; cut::Bool)
    f(x, k) = Float32(x) * k
    ptbal = cut ? round(Int, Float32(ptbalt) * FT2PACRE_TO_M2PHA, RoundNearestTiesAway) : r[19]
    return Any[r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8],
        Float32(r[9]) / ACRE_TO_HA, Float32(r[10]) / ACRE_TO_HA,
        f(r[11], IN_TO_CM), f(r[12], IN_TO_CM), f(r[13], FT_TO_M), f(r[14], FT_TO_M),
        r[15], f(r[16], FT_TO_M), r[17], Float32(r[18]), ptbal,
        f(r[20], FT3_TO_M3), f(r[21], FT3_TO_M3), f(r[23], FT3_TO_M3),
        r[24], r[25], round(Int, Float32(itrunc + 5) * 0.01f0 * FT_TO_M, RoundNearestTiesAway),
        f(r[27], FT_TO_M), r[28], f(r[29], FT_TO_M), f(r[30], FT_TO_M), Float32(r[31])]
end

"""
    write_dbs_treelist_metric!(dbpath, caseid, standid, cycles; east=false)

Metric DBSTRLS: write the `treelist_snapshot` metric rows to FVS_TreeList_Metric (BC) or FVS_TreeList_East_Metric
(ON) — 34 columns (the imperial table's SCuFt dropped).
"""
function write_dbs_treelist_metric!(dbpath::AbstractString, caseid::AbstractString,
                                    standid::AbstractString, cycles; east::Bool = false)
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _metric_treelist_create(east))
        tbl = east ? "FVS_TreeList_East_Metric" : "FVS_TreeList_Metric"
        stmt = DBInterface.prepare(db, "INSERT INTO $tbl VALUES (" * join(fill("?", 34), ",") * ")")
        for (year, prdlen, rows) in cycles, r in rows
            DBInterface.execute(stmt, (caseid, standid, year, prdlen, r...))
        end
    finally
        _dbs_close(db)
    end
    return dbpath
end

# =====================================================================================================
# Tree-list activity scheduling (TREELIST act 80 / CUTLIST act 199 / ATRTLIST act 198).
# FVS reaches the list writers (DBSTRLS/DBSCUTS/DBSATRTLS + the .trl text) ONLY through PRTRLS
# (prtrls.f), which acts only on a list activity SCHEDULED for the current cycle (OPFIND).
# =====================================================================================================
const _PRTRLS_ACT = (Int32(80), Int32(199), Int32(198))   # prtrls.f MYACT (IWHO 1/2/3)

_listact_ncyc(c::Control) = Int(c.ncycle_eff > 0 ? c.ncycle_eff : c.ncycle)

# OPCYCL: the 1-based cycle an activity dated `yr` belongs to = the first cycle with yr < IY(i+1); 0 if past the end.
function _listact_cycle(c::Control, yr::Integer)
    for i in 1:_listact_ncyc(c)
        yr < Int(cycle_year_at(c, i)) && return i
    end
    return 0
end

"""
    prtrls_requests!(s, iwho, icyc; lstart=false) -> Vector{Vector{Float32}}

PRTRLS (prtrls.f:84-178): for list type `iwho` (1 TREELIST, 2 CUTLIST, 3 ATRTLIST) return the TEM(1:6)
parameter vector of every request that PRTRLS accomplishes in FVS cycle `icyc` — one entry per DBS
writer call (a duplicate request is dropped, prtrls.f:98-122) — and mark them done (OPDONE). All-cycle
activities (date 0) are copied into every cycle (OPEXPN step04); a cycle's activities are taken in
date/sequence order. At the pre-projection call (`lstart`, fvs.f:328) FVS has the cycle-1 option pointers
set (OPCSET(1), fvs.f:179), so `icyc` must be 1 there; field-4 code 1 suppresses the cycle-0 list and
code 2 marks the request done at cycle 0 (so it does not repeat at the end of cycle 1). TEM is NOT reset
between requests (OPGET fills only TEM(1:NPRMS)) — reproduced.
"""
function prtrls_requests!(s::StandState, iwho::Integer, icyc::Integer; lstart::Bool = false)
    c = s.control
    out = Vector{Float32}[]
    isempty(c.list_acts) && return out
    code = _PRTRLS_ACT[iwho]
    nall = count(a -> a.idt <= 0, c.list_acts)
    todo = NTuple{4,Int}[]                            # (date year, seq, index, cycle of the done mark) — OPFIND order
    kall = 0
    for (k, a) in enumerate(c.list_acts)
        a.idt <= 0 && (kall += 1)
        a.code == code || continue
        if a.idt <= 0
            # all-cycle copy: dated IY(q), sequence after every original (appended by OPEXPN); q is `icyc` unless the run has
            # changed its cycles since (an inserted cycle has no copy)
            for q in (isempty(c.iy_expn) ? (icyc:icyc) : (1:Int(c.iy_expn[end])))
                yr = Int(expn_year(c, q))
                (isempty(c.iy_expn) || _listact_cycle(c, yr) == icyc) || continue
                (k, q) in c.list_done || push!(todo, (yr, length(c.list_acts) + (q - 1) * nall + kall, k, q))
            end
        else
            yr = expn_date(c, a.idt)
            _listact_cycle(c, yr) == icyc || continue
            (k, icyc) in c.list_done || push!(todo, (yr, Int(a.seq), k, icyc))
        end
    end
    isempty(todo) && return out
    sort!(todo)
    ntodo = length(todo)
    tem = zeros(Float32, 6)
    dup = zeros(Float32, 5, 5); numreq = 0
    for (itodo, (_, _, k, q)) in enumerate(todo)
        a = c.list_acts[k]
        nprms = length(a.params)
        for j in 1:min(nprms, 6)
            tem[j] = a.params[j]
        end
        if ntodo > 1                                  # prtrls.f:98-122 duplicate-request filter
            key = (tem[1], tem[2], tem[3], tem[4], tem[6])
            if itodo == 1
                dup[1, :] .= key; numreq = 1
            else
                any(i -> Tuple(dup[i, :]) == key, 1:numreq) && continue
                if numreq < 5
                    numreq += 1; dup[numreq, :] .= key
                end
            end
        end
        if lstart                                     # prtrls.f:160-162
            (nprms >= 3 && tem[3] == 1f0) && continue
            (nprms >= 3 && tem[3] == 2f0) && push!(c.list_done, (k, q))
        else                                          # prtrls.f:164-173
            (nprms >= 3 && tem[3] == 2f0) && continue
            push!(c.list_done, (k, q))
        end
        push!(out, copy(tem))
        # prtrls.f:176-192: a database-only list flag (ITREELIST/ICUTLIST/IATRTLIST = 2) makes the matching DBS writer
        # set KODE=0 and PRTRLS RETURNs — the remaining requests of this cycle are neither written nor marked done.
        dbonly = iwho == 1 ? (c.dbs_treelist && c.dbs_treelist_mode == 2) :
                 iwho == 2 ? (c.dbs_cutlist && c.dbs_cutlist_mode == 2) :
                             (c.dbs_atrtlist && c.dbs_atrtlist_mode == 2)
        dbonly && break
    end
    return out
end

# =====================================================================================================
# DBS per-table WRITE TIMING. FVS appends each DSNOUT row the moment its DBS routine is CALLed, on the one output
# connection (IoutDBref) that a dated SQLOUT/SQLIN (dbsevm.f → DBSEXECSQL) also reads. So the rows a stand's SQL sees
# are exactly those written before its EVTSTV pass. A stand's tables are therefore written incrementally, each at its
# Fortran call point (`dbs_write!` with the call-point's table keys); `dbs_write!(o, …; final = true)` at the stand end
# writes what remains (the end-only tables and anything not yet due). Per cycle (base/fvs.f, grincr.f, gradd.f):
#   before the cycle loop  DBSCALIB (dgdriv/regent, CRATET) · DBSSTATS (stats.f:447, fvs.f:317) · DBSREFERENCE
#                          (fvs.f:321: FVS_Cases + FVS_InvReference) · DBSERROR (errgro.f:666, as each message is raised)
#   ... MISPRT (fvs.f:337/410) · RDPR (fvs.f:357/414) · PRTRLS(1) + DBS_FIAVBC_TRLS (fvs.f:338-339/422-423) of the previous
#       cycle end, gradd.f:223-239 CLAUESTB/ESNUTR/ECCALC and DISPLY's DBSCARBBIOSUMRY (disply.f:428), then this cycle's
#       grincr.f:251 SSTAGE (FVS_StrClass Removal_Code 0)                                     — `_DBS_PRE_EVMON1`
#   grincr.f:270 EVMON(1,1)   → EVTSTV: dated SQLOUT/SQLIN (evtstv.f:641)
#   grincr.f:302 CUTS → cuts.f:1738-1741 PRTRLS(2)/(3) + DBS_FIAVBC_CUTLST/ATRTLS; grincr.f:355 SSTAGE (Removal_Code 1)
#                                                                                               — `_DBS_PRE_EVMON2`
#   grincr.f:367 EVMON(2,1)   → EVTSTV (a statement that failed to PREPARE in phase 1 is retried: activity not OPDONE)
#   gradd.f:118 FMMAIN: FMBURN/FMFOUT (BurnReport/Mortality/Consumption), FMSOUT, FMSSUM, FMPOCR, FMPOFL, FMDOUT,
#                       FMCRBOUT, FMCHRVOUT (fmmain.f:170-210)                                  — `_DBS_FMMAIN`
#                       → fmmain.f:220 EVTSTV(IYR): the year's still-pending SQLOUT/SQLIN/COMPUTE
#   stand end: disply.f:410-412 SUMOUT (DBSSUMRY) + OPLIST (DBSCMPU), fvs.f:459 SSTAGE, and what is left.
# =====================================================================================================
mutable struct DbsStandOut
    path::String
    caseid::String
    sid::String
    mid::String
    s::StandState
    met::Bool
    east::Bool
    sum_on::Bool
    tl_on::Bool
    cp_on::Bool
    cl_on::Bool
    al_on::Bool
    fuels_db::Bool
    rows::Union{Nothing,Vector}          # FVS_Summary (also the CSV rows)
    tl::Union{Nothing,Vector}            # FVS_TreeList cycles
    cp::Union{Nothing,Vector}            # FVS_Compute
    cl::Union{Nothing,Vector}            # FVS_CutList cycles
    al::Union{Nothing,Vector}            # FVS_ATRTList cycles
    carb::Union{Nothing,Vector}          # FMDOUT/FMCRBOUT/FMSSUM/FMSOUT rows
    pf::Union{Nothing,Vector}            # FMPOFL rows
    hc::Union{Nothing,Vector}            # FMCHRVOUT rows
    clim::Union{Nothing,Vector}
    cprof::Union{Nothing,Vector}
    strcl::Union{Nothing,Vector}
    dm::Union{Nothing,Vector}
    sum2::Union{Nothing,Vector}          # DBSSUMRY2 rows (disply.f:427), one or two per DISPLY
    stats::Any                           # inventory_stats result (or nothing)
    invref::Any
    done::Dict{Symbol,Int}               # rows of each table already written
    called::Set{Symbol}                  # tables whose writer has run for this stand
end

DbsStandOut(path, caseid, sid, mid, s; met = false, east = false, sum_on = false, tl_on = false, cp_on = false,
            cl_on = false, al_on = false, fuels_db = false, rows = nothing, tl = nothing, cp = nothing, cl = nothing,
            al = nothing, carb = nothing, pf = nothing, hc = nothing, clim = nothing, cprof = nothing, strcl = nothing,
            dm = nothing, sum2 = nothing, stats = nothing, invref = nothing) =
    DbsStandOut(String(path), String(caseid), String(sid), String(mid), s, met, east, sum_on, tl_on, cp_on, cl_on, al_on,
                fuels_db, rows, tl, cp, cl, al, carb, pf, hc, clim, cprof, strcl, dm, sum2, stats, invref,
                Dict{Symbol,Int}(), Set{Symbol}())

# Call-point table sets (see the header above).
const _DBS_INIT       = (:error, :calibstats, :stats)
const _DBS_PRE_EVMON1 = (:error, :summary2, :treelist, :fiavbc_trl, :fiavbc_sum, :dm, :rd_sum, :rd_beetle, :rd_det,
                         :climate, :regen, :econ_sum, :econ_harv, :strclass)
const _DBS_PRE_EVMON2 = (:error, :cutlist, :atrtlist, :fiavbc_cut, :fiavbc_atr, :strclass)
const _DBS_FMMAIN     = (:error, :burn, :snagdet, :snagsum, :canprofile, :potfire, :fuels, :dwdvol, :dwdcov, :carbon,
                         :hrvcarbon)
# The stand-end order (the order the tables are first created when nothing was due earlier).
const _DBS_ALL = (:error, :fiavbc_trl, :fiavbc_sum, :fiavbc_cut, :fiavbc_atr, :summary2, :summary, :treelist, :cutlist,
                  :atrtlist,
                  :climate, :canprofile, :strclass, :dm, :rd_sum, :rd_beetle, :rd_det, :calibstats, :stats, :regen,
                  :fuels, :carbon, :snagsum, :snagdet, :dwdvol, :dwdcov, :burn, :potfire, :hrvcarbon, :compute,
                  :econ_sum, :econ_harv)

dbs_write!(::Nothing, keys; final::Bool = false) = nothing
function dbs_write!(o::DbsStandOut, keys; final::Bool = false)
    for k in keys
        _dbs_write!(o, k, final)
    end
    return o
end

# The rows of `src` not yet written for table `k` (a copy); `_dbs_mark!` records them written.
_dbs_pending(o::DbsStandOut, k::Symbol, src) = src === nothing ? Any[] : src[get(o.done, k, 0)+1:end]
_dbs_mark!(o::DbsStandOut, k::Symbol, src) = (o.done[k] = length(src); push!(o.called, k); nothing)

function _dbs_write!(o::DbsStandOut, k::Symbol, final::Bool)
    s = o.s; c = s.control; p = o.path; id = o.caseid; sid = o.sid; met = o.met; east = o.east
    fatal = c.fatal
    once = final && !(k in o.called)          # the stand-end call that the writer always made (it may create an empty table)
    if k === :error                                       # DBSERROR (errgro.f:666), each message as ERRGRO raises it
        pend = _dbs_pending(o, k, c.error_msgs)
        isempty(pend) || write_dbs_error!(p, id, sid, pend; sids = _dbs_pending(o, k, c.error_sids))
        _dbs_mark!(o, k, c.error_msgs)
    elseif k === :calibstats                              # DBSCALIB (dgdriv.f DBSCALIB(1) / regent.f DBSCALIB(2), CRATET)
        (c.dbs_calibstats && !(k in o.called)) || return
        # canada/on's dgdriv.f/regent.f never call DBSCALIB; without projectable trees both calls are jumped over in every variant (`IF (ITRN.LE.0)` RETURN or GO TO 91,
        # behind DBSCALIB(2)), and there is no table.
        (s.variant isa Ontario || s.trees.n == 0) && return (push!(o.called, k); nothing)
        write_dbs_calibstats!(p, id, sid, s.calib, s.coef; fnmin = c.cal_fnmin)
        push!(o.called, k)
    elseif k === :stats                                   # DBSSTATS (stats.f:447/456, fvs.f:317; ISTATS1/2)
        (c.dbs_invstats && o.stats !== nothing && !(k in o.called)) || return
        write_dbs_stats!(p, id, sid, o.stats, s.coef, s.variant)
        push!(o.called, k)
    elseif k === :summary                                 # DBSSUMRY from SUMOUT at the final DISPLY (disply.f:410)
        (final && o.sum_on && !fatal) || return
        met ? write_dbs_summary_metric!(p, id, sid, o.rows; east = east) :
              write_dbs_summary!(p, id, sid, o.rows; mgmt_id = o.mid, variant = variant_code(s.variant))
    elseif k === :summary2                                # DBSSUMRY2 at every DISPLY after the inventory's (disply.f:427)
        o.sum2 === nothing && return
        pend = _dbs_pending(o, k, o.sum2)
        isempty(pend) || write_dbs_summary2!(p, id, sid, pend; metric = met, east = east)
        _dbs_mark!(o, k, o.sum2)
    elseif k === :compute                                 # DBSCMPU from OPLIST at the final DISPLY (disply.f:412 → oplist.f:157)
        (final && o.cp_on && !fatal) || return
        write_dbs_compute!(p, id, sid, c.compute_names, o.cp)
    elseif k === :treelist                                # DBSTRLS from PRTRLS(1) (prtrls.f:180; fvs.f:338/422)
        o.tl_on || return
        pend = _dbs_pending(o, k, o.tl)
        if !isempty(pend)                                 # DBSTRLS creates its table only when called for a list request
            met ? write_dbs_treelist_metric!(p, id, sid, pend; east = east) : write_dbs_treelist!(p, id, sid, pend)
        end
        _dbs_mark!(o, k, o.tl)
    elseif k === :cutlist || k === :atrtlist              # DBSCUTS / DBSATRTLS from PRTRLS(2)/(3) (prtrls.f:187-194; cuts.f:1738-1740)
        src = k === :cutlist ? o.cl : o.al
        (k === :cutlist ? o.cl_on : o.al_on) || return
        pend = _dbs_pending(o, k, src)
        if any(cy -> !isempty(cy[3]), pend)
            k === :cutlist ? write_dbs_cutlist!(p, id, sid, pend; metric = met, east = east) :
                             write_dbs_atrtlist!(p, id, sid, pend; metric = met, east = east)
        end
        _dbs_mark!(o, k, src)
    elseif k in (:fiavbc_trl, :fiavbc_sum, :fiavbc_cut, :fiavbc_atr)
        f = c.fvb
        src, tbl = k === :fiavbc_trl ? (f.trlrows, "FVS_FIAVBC_TreeList") : k === :fiavbc_sum ? (f.sumrows, "FVS_FIAVBC_Summary") :
                   k === :fiavbc_cut ? (f.cutrows, "FVS_FIAVBC_CutList") : (f.atrrows, "FVS_FIAVBC_ATRTList")
        write_dbs_fiavbc!(p, id, sid, tbl, _dbs_pending(o, k, src))
        _dbs_mark!(o, k, src)
    elseif k === :climate                                 # DBSCLSUM (clauestb.f:204-214, gradd.f:223)
        o.clim === nothing && return
        pend = _dbs_pending(o, k, o.clim)
        (isempty(pend) && !once) || write_dbs_climate!(p, id, sid, pend, s.coef; metric = met)
        _dbs_mark!(o, k, o.clim)
    elseif k === :canprofile                              # DBSFMCANPR (fmpocr.f:244, FMMAIN fmmain.f:188)
        o.cprof === nothing && return
        pend = _dbs_pending(o, k, o.cprof)
        (isempty(pend) && (fatal || !once)) || write_dbs_canprofile!(p, id, sid, pend)
        _dbs_mark!(o, k, o.cprof)
    elseif k === :strclass                                # DBSSTRCLASS (sstage.f:699; grincr.f:251/355, fvs.f:459)
        o.strcl === nothing && return
        pend = _dbs_pending(o, k, o.strcl)                # DBSSTRCLASS creates the table on its first row
        isempty(pend) || write_dbs_strclass!(p, id, sid, pend, s.coef; metric = met)
        _dbs_mark!(o, k, o.strcl)
    elseif k === :dm                                      # DBSMIS1/2/3 (misprt.f:648-662; MISPRT fvs.f:337/410)
        o.dm === nothing && return
        pend = _dbs_pending(o, k, o.dm)
        if !isempty(pend)
            # metric DBSMIS2 fails after its first row (IDM2=0, write_dbs_dm_stndsum!): only the stand's first call writes
            (met && get(o.done, k, 0) > 0) || write_dbs_dm_stndsum!(p, id, sid, pend; metric = met)
            write_dbs_dm_sppsum!(p, id, sid, pend, s.coef; metric = met)
            c.mistprt_on && write_dbs_dm_szsum!(p, id, sid, pend; metric = met)   # the by-DBH-class table also needs MISTPRT (PRTMIS)
        end
        _dbs_mark!(o, k, o.dm)
    elseif k in (:rd_sum, :rd_beetle, :rd_det)            # DBSRD1 (rdpr.f:255-269) / DBSRD3 (rdbout.f:298, RDTREG) / DBSRD2 (rddout.f:351)
        rd = s.root_disease
        rd === nothing && return
        src = k === :rd_sum ? rd.sum_rows : k === :rd_beetle ? rd.bb_rows : rd.det_rows
        on = k === :rd_sum ? c.dbs_rd_sum : k === :rd_beetle ? c.dbs_rd_bbmort : c.dbs_rd_detail
        pend = _dbs_pending(o, k, src)
        if on && !isempty(pend)
            k === :rd_sum ? write_dbs_rd_sum!(p, id, sid, pend; metric = met) :
            k === :rd_beetle ? write_dbs_rd_beetle!(p, id, sid, pend, s.coef; metric = met) :
                                write_dbs_rd_det!(p, id, sid, pend, s.coef; metric = met)
        end
        _dbs_mark!(o, k, src)
    elseif k === :regen                                   # ESTAB's report (ESNUTR gradd.f:229): DBSINGROW (estab.f:1628)
        pend = _dbs_pending(o, k, c.regen_ingrow)
        (c.dbs_regrepts && !isempty(pend)) && write_dbs_regen_ingrow!(p, id, sid, pend, s.coef)
        _dbs_mark!(o, k, c.regen_ingrow)
        # DBSSITEPREP / DBSPLOTHAB / DBSTALLY (estab.f:1545-1600 and the strp/ls/ak/metric twins)
        pend = _dbs_pending(o, :regen_rpt, c.regen_rows)
        (c.dbs_regrepts && !isempty(pend)) && write_dbs_regen_rows!(p, id, sid, pend, s; metric = met)
        _dbs_mark!(o, :regen_rpt, c.regen_rows)
    elseif k in (:fuels, :carbon, :dwdvol, :dwdcov, :snagsum, :snagdet)   # FMDOUT / FMCRBOUT / FMSSUM / FMSOUT (FMMAIN)
        o.carb === nothing && return
        on = k === :fuels ? o.fuels_db : k === :carbon ? c.dbs_carbrept : k === :dwdvol ? c.dbs_dwdvol :
             k === :dwdcov ? c.dbs_dwdcov : k === :snagsum ? (c.dbs_snagsum && c.ffe_snagsum) : (c.dbs_snagdet && c.ffe_snagout)
        on || return
        pend = _dbs_pending(o, k, o.carb)
        if final && fatal
            # A projection fatal in FMMAIN's year fy (fmmain.f:196-198 FMPOFL's FMGFMV ERRGRO) comes after that year's FMSOUT/
            # FMSSUM but before FMDOUT/FMCRBOUT: its snag rows were written, its fuel/carbon rows never.
            fy = Int(c.fatal_year); snag = k === :snagsum || k === :snagdet
            filter!(r -> r[1] < fy || (snag && r[1] == fy && c.fatal_snags), pend)
        end
        if !isempty(pend) || (once && !fatal && k !== :snagdet)
            k === :fuels   ? write_dbs_fuels!(p, id, sid, pend; metric = met) :
            k === :carbon  ? write_dbs_carbon!(p, id, sid, pend; metric = met) :
            k === :dwdvol  ? write_dbs_dwd_vol!(p, id, sid, pend; metric = met) :
            k === :dwdcov  ? write_dbs_dwd_cov!(p, id, sid, pend; metric = met) :
            k === :snagsum ? write_dbs_snagsum!(p, id, sid, pend; metric = met) :
                             write_dbs_snagdet!(p, id, sid, [(r[1], r[7]) for r in pend if r[7] !== nothing], s.coef; metric = met)
        end
        _dbs_mark!(o, k, o.carb)
    elseif k === :burn                                    # DBSFMBURN / DBSFMMORT / DBSFMFUEL (fmfout.f:100/347/227, FMBURN)
        (s.fire !== nothing && s.fire.active) || return
        src = s.fire.burn_reports
        pend = _dbs_pending(o, k, src)
        if !isempty(pend)
            c.dbs_burnrept && write_dbs_burnreport!(p, id, sid, pend; metric = met)
            c.dbs_mortrept && write_dbs_mortality!(p, id, sid, pend; metric = met)
            c.dbs_fuelcons && write_dbs_consumption!(p, id, sid, pend; metric = met)
        end
        _dbs_mark!(o, k, src)
    elseif k === :potfire                                 # DBSFMPF / DBSFMPFC (fmpofl.f:292-299, every FMPOFL year; Cond at ICYC 1)
        (o.pf !== nothing && c.dbs_potfire) || return
        first_call = !(k in o.called)
        pend = _dbs_pending(o, k, o.pf)
        isempty(pend) && return
        write_dbs_potfire!(p, id, sid, pend; east = _pofl_east(s.variant) || s.variant isa Ontario, metric = met)
        (first_call && o.pf[1][3]) && write_dbs_potfire_cond!(p, id, sid, o.pf[1][2].cond; metric = met)
        _dbs_mark!(o, k, o.pf)
    elseif k === :hrvcarbon                               # DBSFMHRPT (fmchrvout.f:126, fmmain.f:210)
        (o.hc === nothing || !c.dbs_carbrept) && return         # dbsfmhrpt.f:84 ICHRPT: CARBREDB, as for FVS_Carbon; the text report (CARBCUT) alone makes no table
        pend = _dbs_pending(o, k, o.hc)
        isempty(pend) || write_dbs_hrvcarbon!(p, id, sid, pend)
        _dbs_mark!(o, k, o.hc)
    elseif k === :econ_sum || k === :econ_harv            # DBSECSUM / DBSECHARV (eccalc.f:716 / :746-855, ECCALC gradd.f:239)
        e = s.econ
        (e !== nothing && e.calc !== nothing) || return
        ec = e.calc
        if k === :econ_sum
            ec.dbs_econ > 0 || return
            pend = _dbs_pending(o, k, ec.rows)
            isempty(pend) || write_dbs_econsummary!(p, id, sid, pend)
            _dbs_mark!(o, k, ec.rows)
        else
            ec.dbs_econ == 2 || return
            pend = _dbs_pending(o, k, ec.hv_rows)
            # DBSECHARV_open creates the table on a non-PCT harvest even when no HRVRVN-valued row follows
            (!isempty(pend) || (ec.hv_open && !(k in o.called))) && write_dbs_econharvest_rows!(p, id, pend, s.coef)
            (!isempty(pend) || ec.hv_open) && _dbs_mark!(o, k, ec.hv_rows)
        end
    else
        error("dbs_write!: unknown table key $k")
    end
    return
end
