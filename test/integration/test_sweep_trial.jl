# test_sweep_trial.jl — stands on which the trial of the final sweep found a fault of FVSjl, each a random mix of keywords, with stops and restarts, vs FVS.
# Compared: every table and every output file, as test/harness/sweep/sweep.py does. Goldens: test/fixtures/sweep_trial/make_goldens.py.
# SWEEP_TRIAL_CASES="^(IE|KT)-" runs a part. To see what differs in a case, run it with sweep.py.

using Test, FVSjl, SQLite, SHA

const _STR_DIR = joinpath(@__DIR__, "..", "fixtures", "sweep_trial")
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))
const _STR_GOLD = rg_gold(joinpath(_STR_DIR, "digests.sha256"))
const _STR_CASES = [split(l, '\t') for l in eachline(joinpath(_STR_DIR, "cases.tsv")) if !startswith(l, "#")]
const _STR_RE = Regex(get(ENV, "SWEEP_TRIAL_CASES", "."))
const _STR_UNSET = [(m, Regex(r, "m")) for (m, r, _) in (split(l, '\t') for l in eachline(joinpath(@__DIR__, "..", "harness", "sweep", "unset.tsv")) if !startswith(l, "#"))]

"Drops what is outside the groups of `r` in every match, as `UNSET` of sweep.py."
function _str_unset(t, r)
    io = IOBuffer(); at = 1
    for m in eachmatch(r, t); write(io, SubString(t, at, prevind(t, m.offset)), m.captures...); at = m.offset + ncodeunits(m.match); end
    return String(take!(write(io, SubString(t, at)) >= 0 ? io : io))
end
"`lines` of sweep.py: the text without date, time, version and case number, and without what FVS prints when a DEBUG of its own that nothing has set happens to be true."
function _str_plain(t, debug)
    t = replace(t, r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}" => "<case>")
    t = replace(t, r"\d\d-\d\d-\d{4}(S?) +\d\d:\d\d:\d\d(\.\d+)?" => s"<time>\1")
    for (m, r) in _STR_UNSET; occursin(m, t) && (t = _str_unset(t, r)); end
    lines = split(replace(t, "\r" => ""), '\n')
    debug || filter!(l -> !startswith(l, " FMSVOL ISPC=") && !startswith(l, " LEAVING HABTYP KODTYP"), lines)
    return join((rstrip(replace(l, r"VERSION +(ON +\()?[0-9a-f]{8} *(\) *)?(--)?" => s"VERSION \1 ")) for l in lines), '\n')
end

"`scratch` of sweep.py: the scratch file of the reports as GENPRT reads it (genrpt.f:77-93), each report's lines behind its number."
function _str_scratch(t)
    out = Dict{Int,Vector{String}}(); block = false; n = 0
    for l in split(t, '\n')
        c = collect(l); x = rstrip(String(c[8:end]))
        if block
            rstrip(l) == "\$#*%" ? (block = false) : push!(get!(Vector{String}, out, n), rstrip(l)); continue
        end
        k = strip(String(c[2:min(6, end)])); n = !isempty(k) && all(isdigit, k) ? parse(Int, k) : 0
        x == "\$#*%" ? (block = true) : n > 0 && push!(get!(Vector{String}, out, n), x)
    end
    return join(("$k $l" for k in sort!(collect(keys(out))) for l in out[k]), '\n')
end

@testset "stands of the sweep trial vs FVS{v}" begin
    @test sort(collect(keys(_STR_GOLD))) == sort([String(c[1]) for c in _STR_CASES])
    for (c, v, _, stop) in _STR_CASES
        occursin(_STR_RE, c) || continue
        mktempdir() do run
            for f in readdir(_STR_DIR)
                startswith(f, c * ".") && endswith(f, ".in") || continue
                n = f[length(c)+2:end-3]; write(joinpath(run, n == "key" ? "s.key" : n), read(joinpath(_STR_DIR, f)))
            end
            write(joinpath(run, "stands.db"), read(`gzip -dc $(joinpath(_STR_DIR, "stands.db.gz"))`))
            var = FVSjl.variant_from_code(String(v)); rc = 0
            cd(run) do
                rc = FVSjl.fvs_main(isempty(stop) ? ["--keywordfile=s.key"] : ["--keywordfile=s.key", "--stoppoint=$stop,stop.rst", "--stopformat=fvs"]; variant = var)
                isempty(stop) || !isfile("stop.rst") || (rc = FVSjl.fvs_main(["--restart=stop.rst"]; variant = var))
            end
            db = isfile(joinpath(run, "out.db")) ? SQLite.DB(joinpath(run, "out.db")) : nothing
            key = uppercase(read(joinpath(run, "s.key"), String))
            given = Set(["s.key", "s.tre", "stands.db", "stop.rst", "out.db", (f[length(c)+2:end-3] for f in readdir(_STR_DIR) if startswith(f, c * ".") && endswith(f, ".in"))...])
            @test (c, sort([f for f in readdir(run) if !(f in given || any(g -> first(split(g[1], '/')) == f, _STR_GOLD[c]))])) == (c, String[])     # no file that FVS does not write
            for (t, h) in _STR_GOLD[c]
                (h == "units" || startswith(h, "excused:") && !isfile(joinpath(run, t))) && continue      # a file that FVSjl may lack (sweep.py, excused)
                other = split(t, '/')                                          # <file>.db/<table>: a table of another file than out.db
                got = t == "exit" ? string(rc) : startswith(t, "FVS_") ? rg_table_hash(db, t) : !isfile(joinpath(run, other[1])) ? "no file" :
                      length(other) == 2 ? (o = SQLite.DB(joinpath(run, other[1])); r = rg_table_hash(o, other[2]); SQLite.close(o); r) :
                      bytes2hex(sha256((endswith(t, "_genrpt.txt") ? _str_scratch : identity)(_str_plain(read(joinpath(run, t), String), occursin("\nDEBUG", key)))))
                @test (c, t, got) == (c, t, replace(h, "excused:" => ""))
            end
            db === nothing || SQLite.close(db)
        end
    end
end
