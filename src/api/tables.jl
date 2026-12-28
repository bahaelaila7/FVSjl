# =============================================================================
# tables.jl — the FVS output tables in memory (dbsqlite/dbstables.f, dbsopen.f:75): with `fvsSetMemoryTables(true)` everything that would go
# to the DSNOUT databases of the run goes to one SQLite database in memory instead, which stays until memory mode is switched off, and
# `fvsTableList` … `fvsClearTable` read it. Return codes: 0 done; 1 no such table, or memory mode is off; 2 a wrong number of columns; 4 the
# name is empty or longer than 64 characters.
# =============================================================================

const _TBL_NAMELEN = 64
const _TBL_TXTLEN = 2000
"Every DSNOUT writer opens and closes its own connection (`_dbs_out_db`), so the database is a shared one and this connection keeps it alive."
const _DBS_MEM = Ref{Union{Nothing,SQLite.DB}}(nothing)
const _DBS_MEM_URI = "file:fvsjl_output?mode=memory&cache=shared"
dbs_memory_on() = _DBS_MEM[] !== nothing

"""
    fvsSetMemoryTables(on) -> 0

Memory mode on or off, for the whole process. Call it before the run. Switching it off discards the tables.
"""
function fvsSetMemoryTables(on::Bool)
    on == dbs_memory_on() && return 0
    if on
        _DBS_MEM[] = SQLite.DB(_DBS_MEM_URI)
    else
        SQLite.close(_DBS_MEM[]); _DBS_MEM[] = nothing
    end
    return 0
end

_tbl_rows(sql) = [Any[(x = getproperty(r, i); x === missing ? nothing : x) for i in 1:length(propertynames(r))] for r in DBInterface.execute(_DBS_MEM[], sql)]
function _tbl_check(name::AbstractString)::Int
    1 <= ncodeunits(name) <= _TBL_NAMELEN || return 4
    (occursin(r"^[A-Za-z0-9_]+$", name) && dbs_memory_on()) || return 1
    return isempty(_tbl_rows("SELECT 1 FROM sqlite_master WHERE type='table' AND name='$name'")) ? 1 : 0
end
function _tbl_columns(name)
    q = _tbl_rows("SELECT name, upper(type) FROM pragma_table_info('$name')")
    cols = String[r[1] for r in q]; types = String[something(r[2], "") for r in q]
    return cols, types, Bool[any(t -> occursin(t, y), ("CHAR", "CLOB", "TEXT")) for y in types]
end

"""
    fvsTableList() -> (rtn, names)
"""
fvsTableList() = dbs_memory_on() ? (0, String[r[1] for r in _tbl_rows("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")]) : (1, String[])

"""
    fvsTableDims(name) -> (; rtn, nrow, nnum, ntxt)

The number of rows, of numeric columns and of text columns.
"""
function fvsTableDims(name::AbstractString)
    rtn = _tbl_check(name)
    rtn == 0 || return (rtn = rtn, nrow = 0, nnum = 0, ntxt = 0)
    tx = _tbl_columns(name)[3]
    return (rtn = 0, nrow = Int(_tbl_rows("SELECT count(*) FROM \"$name\"")[1][1]), nnum = count(!, tx), ntxt = count(tx))
end

"""
    fvsTableColumns(name) -> (; rtn, cols, types, istxt)

The columns in table order, their declared types in upper case, and which of them are text (CHAR, CLOB or TEXT in the type).
"""
function fvsTableColumns(name::AbstractString)
    rtn = _tbl_check(name)
    rtn == 0 || return (rtn = rtn, cols = String[], types = String[], istxt = Bool[])
    c, t, x = _tbl_columns(name)
    return (rtn = 0, cols = c, types = t, istxt = x)
end

_tbl_select(name, row0, nrows) = _tbl_rows("SELECT * FROM \"$name\" ORDER BY rowid LIMIT $(Int(nrows)) OFFSET $(max(0, Int(row0) - 1))")
_tbl_num(::Nothing) = NaN
_tbl_num(x::Integer) = Float64(x % Int32)                                  # sqlite3_column_int
_tbl_num(x::AbstractFloat) = Float64(x)
_tbl_num(x) = (m = x isa AbstractString ? match(r"^\s*[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?", x) : nothing; m === nothing ? NaN : something(tryparse(Float64, strip(m.match)), NaN))
_tbl_txt(::Nothing) = ""
_tbl_txt(x) = (y = string(x); ncodeunits(y) > _TBL_TXTLEN ? String(codeunits(y)[1:_TBL_TXTLEN]) : y)

"""
    fvsTableNum(name; row0 = 1, nrows = typemax(Int32)) -> (rtn, values)

The numeric columns, `values[column, row]`, of at most `nrows` rows from row `row0` on; NULL is NaN.
"""
function fvsTableNum(name::AbstractString; row0::Integer = 1, nrows::Integer = typemax(Int32))
    rtn = _tbl_check(name)
    rtn == 0 || return rtn, zeros(0, 0)
    k = findall(!, _tbl_columns(name)[3]); rows = nrows <= 0 ? Vector{Any}[] : _tbl_select(name, row0, nrows)
    return 0, Float64[_tbl_num(r[j]) for j in k, r in rows]
end
"""
    fvsTableTxt(name; row0 = 1, nrows = typemax(Int32)) -> (rtn, text)

The text columns, `text[column, row]`; NULL is "".
"""
function fvsTableTxt(name::AbstractString; row0::Integer = 1, nrows::Integer = typemax(Int32))
    rtn = _tbl_check(name)
    rtn == 0 || return rtn, String[;;]
    k = findall(_tbl_columns(name)[3]); rows = nrows <= 0 ? Vector{Any}[] : _tbl_select(name, row0, nrows)
    return 0, String[_tbl_txt(r[j]) for j in k, r in rows]
end
"""
    fvsClearTable(name) -> rtn

Drop the table; what is written to it later makes it anew.
"""
function fvsClearTable(name::AbstractString)
    rtn = _tbl_check(name)
    rtn == 0 && DBInterface.execute(_DBS_MEM[], "DROP TABLE \"$name\"")
    return rtn
end
