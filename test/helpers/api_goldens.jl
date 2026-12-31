# api_goldens.jl — the short form in which test_api.jl and test_api_stops.jl compare what the calls returned and what the run wrote; the same as
# `shorten` and `files` of test/fixtures/api/make_goldens.py.
using SHA: sha1
import SQLite, DBInterface

_api_sha(t) = first(bytes2hex(sha1(codeunits(t))), 10)
_api_short(l) = (w = split(l, ' '); length(w) <= 8 ? String(l) : join((w[1:3]..., length(w) - 3, _api_sha(join(w[4:end], ' '))), ' '))
function _api_files(d; tables = false)
    out = String[]
    for f in sort(readdir(d))
        splitext(f)[2] in (".sum", ".out", ".trl") || continue
        t = String(Char.(read(joinpath(d, f))))
        t = replace(t, r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}" => "#")
        ls = String.(rstrip.(isspace, split(t, '\n')))
        push!(out, "file $f $(length(ls)) $(_api_sha(String(UInt8.(collect(join(ls, '\n'))))))"); endswith(f, ".sum") && append!(out, ls)
    end
    db = joinpath(d, "out.db"); isfile(db) || return out                    # the rows of FVS_Summary2, its numbers as the bits of a double; tables: number and hash of the rows
    con = SQLite.DB(db); w(x) = x isa AbstractString ? String(x) : x === missing ? "null" : string(reinterpret(UInt64, Float64(x)); base = 16, pad = 16)
    for n in [String(r.name) for r in DBInterface.execute(con, "select name from sqlite_master where type = 'table' order by name")]
        full = startswith(n, "FVS_Summary2"); (full || tables && n != "FVS_Cases") || continue
        rows = [join((n, (w(x) for x in collect(r)[2:end])...), ' ') for r in DBInterface.execute(con, "select * from \"$n\" order by rowid")]
        full ? append!(out, rows) : isempty(rows) || push!(out, "table $n $(length(rows)) $(_api_sha(join(rows, '\n')))")
    end
    close(con)
    return out
end
_api_keep(l) = l != " Not yet implemented" && !isempty(l)
