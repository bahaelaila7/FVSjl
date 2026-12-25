# =============================================================================
# dbs_sql.jl — the DBS user-SQL path: SQLOUT / SQLIN (dbsqlite/dbsin.f options 3 / 16), their scheduled form (OPNEW
# activities 102 / 101, run by EVTSTV through dbsevm.f), DBSEXECSQL (dbsexecsql.f) and the %token% substitution DBSPRSSQL
# (dbsprssql.f + dbsprs.f).
# =============================================================================

# dbsprs.f: skip leading delimiters of SOURCE (as a CHARACTER*1000 SAVESTR), TOKEN = the text up to the next delimiter,
# SOURCE = what follows it.
function _dbsprs(src::AbstractString)
    s = collect(rpad(first(src, 1000), 1000))
    n = length(s)
    ib = 1
    while ib < n && s[ib] == '%'; ib += 1; end
    ie = ib
    while ie <= n && s[ie] != '%'; ie += 1; end
    return String(s[ib:ie-1]), (ie + 1 <= n ? String(s[ie+1:end]) : "")
end

# EVLDX's RVAL in DBSPRSSQL is a local array read even when no EVLDX call defined it (the inverted test below). The stock
# build leaves it on the stack — usually the last value EVLDX stored, but uninitialised garbage can trap at IFIX (SIGFPE,
# dbsprssql.f:103; MEASURED FVSsn_up with LIKE 'FVS%' from FMMAIN's EVTSTV). FVSjl follows the private FVSsn_rvalfix
# (docs/patches/livecrash_dbsprssql_rval_uninit.patch: SAVE RVAL, DATA 0): the last value EVLDX loaded in this run, 0
# before any — reset per run_keyfile (one FVS process).
const _PRSSQL_RVAL = Ref(0f0)

"""
    dbsprssql(s, sql, lsched; ctx) -> (sql′, kode)

dbsprssql.f: replace each `%TOKEN%` (re-parsing from the start after every substitution): STANDID / MGMTID / STAND_CN
(NULL when blank), VARIANT, FVSCASE (forces the case; leaves KODE 0 — an FVS quirk: a statement whose LAST substitution is
%FVSCASE% fails to parse). Any other token: unscheduled ⇒ the bare token (KODE 0 ⇒ "PARSING FAILED"); scheduled ⇒
ALGKEY/EVLDX — but the test is inverted in FVS (`IF(IRETVAL.EQ.0)`, :61): a name ALGKEY knows becomes ` NULL`, and an
unknown name takes the stale RVAL (the last value EVLDX loaded), written I8 when integral else E14.7. Each TRIM drops the
text's trailing blanks, so "x = %StandID%" becomes "x =S1".
"""
function dbsprssql(s::StandState, orig::AbstractString, lsched::Bool; ctx = nothing)
    origstr = rstrip(orig)
    kode = 1
    newstr = ""
    tok, str = _dbsprs(origstr)
    while !isempty(rstrip(str))
        if length(rstrip(origstr)) != length(rstrip(tok))
            kode = 0
            newstr = rstrip(tok)
            tok, str = _dbsprs(str)
            t = uppercase(rstrip(tok))
            if t == "STANDID"
                sid = rstrip(s.plot.stand_id)
                newstr *= isempty(sid) ? "NULL" : sid; kode = 1
            elseif t == "MGMTID"
                mid = rstrip(s.plot.mgmt_id)
                newstr *= isempty(mid) ? "NULL" : mid; kode = 1
            elseif t == "STAND_CN"
                cn = rstrip(s.control.stand_cn)                       # DBCN as it is now (a StandSQL row may have set it after the case opened)
                newstr *= isempty(cn) ? "NULL" : cn; kode = 1
            elseif t == "VARIANT"
                newstr *= variant_code(s.variant); kode = 1
            elseif t == "FVSCASE"
                dbs_force_case!(s)                                   # DBSCASE(1); CASEID is a run-time UUID
                newstr *= " " * string(s.control.case_cn)
            elseif lsched
                ctok = first(t, 20)
                known = ctok in _EV_KNOWN_NAMES || ctok in s.control.compute_names
                if known
                    if ctx !== nothing
                        v, irc = eval_event_rc(EvVar(String(ctok)), ctx)
                        irc == 0 && (_PRSSQL_RVAL[] = v)
                    end
                    newstr *= " NULL"
                else
                    rv = _PRSSQL_RVAL[]
                    newstr *= " " * (Float32(unsafe_trunc(Int32, rv)) != rv ? _fmt_e14_7(rv) : string(unsafe_trunc(Int32, rv)))
                end
                kode = 1
            else
                newstr *= rstrip(tok)
            end
        end
        origstr = rstrip(newstr) * rstrip(str)
        str = origstr
        tok, str = _dbsprs(str)
    end
    return String(origstr), kode
end

# Fortran E14.7 (leading blanks dropped by ADJUSTL): 0.1234567E+02
function _fmt_e14_7(x::Float32)
    x == 0f0 && return "0.0000000E+00"
    ex = floor(Int, log10(abs(Float64(x)))) + 1
    m = Float64(x) / 10.0^ex
    mr = round(abs(m); digits = 7)
    mr >= 1.0 && (mr /= 10.0; ex += 1)
    return string(x < 0 ? "-" : "", "0.", lpad(string(round(Int, mr * 1e7)), 7, '0'), "E", ex < 0 ? "-" : "+", lpad(string(abs(ex)), 2, '0'))
end

# fvsqlite3.c fsql3_colreal: INTEGER ⇒ (float) sqlite3_column_int (the low 32 bits), FLOAT ⇒ (float) double, TEXT ⇒ sscanf
# "%f" of a leading number else the IFNULL value (0), BLOB/NULL ⇒ 0.
function _fsql3_colreal(x)::Float32
    x isa Integer && return Float32(reinterpret(Int32, UInt32(UInt64(reinterpret(UInt64, Int64(x))) & 0xffffffff)))
    x isa AbstractFloat && return Float32(x)
    if x isa AbstractString
        m = match(r"^\s*[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?", x)
        m === nothing || return Float32(parse(Float64, strip(m.match)))
    end
    return 0f0
end

"""
    dbsexecsql!(s, act, sql, lsched; ctx) -> irc

dbsexecsql.f on the input (act 101, SQLIN) or output (act 102, SQLOUT) database: DBSPRSSQL (KODE 0 ⇒ "SQLOUT/SQLIN PARSING
FAILED", RCDSET(2,.TRUE.) — only the exit code; nothing runs), prepare the first statement, and for every result row load each column into the user
variable named by its first 8 characters (upper-cased by fsql3_colname; a new name is appended while ITST5 < MXTST5 = 399):
NULL ⇒ undefined, else fsql3_colreal. Returns 0 when it ran (dbsevm.f then OPDONEs the activity).
"""
function dbsexecsql!(s::StandState, act::Int32, sql::AbstractString, lsched::Bool; ctx = nothing)::Int
    path = act == Int32(101) ? s.control.dbs_in_file :
           (isempty(s.control.dbs_out_file) ? "FVSOut.db" : s.control.dbs_out_file)
    isempty(path) && return 1                                         # IConn = -1 (no input database)
    cmd, kode = dbsprssql(s, sql, lsched; ctx = ctx)
    kode == 0 && (rcdset!(s, 2); return 1)   # "SQLOUT/SQLIN PARSING FAILED", RCDSET(2,.TRUE.): exit code only — the run goes on
    db = SQLite.DB(path)
    try
        rows = try
            DBInterface.execute(db, cmd)
        catch e
            rcdset!(s, 2)
            return 1                        # "SQLOUT/SQLIN PREPARE FAILED", RCDSET(2,.TRUE.)
        end
        names = String[]
        for r in rows
            isempty(names) && (names = [uppercase(first(String(c), 8)) for c in propertynames(r)])
            for (j, nm) in enumerate(names)
                cv = s.control.compute_names
                if !(nm in cv)
                    length(cv) < 399 || continue
                    push!(cv, nm)
                end
                x = getproperty(r, j)
                s.control.compute_vars[nm] = (x === missing || x === nothing) ? NaN32 : _fsql3_colreal(x)
            end
        end
    finally
        close(db)
    end
    return 0
end
