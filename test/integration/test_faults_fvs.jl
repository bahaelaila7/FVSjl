# test_faults_fvs.jl — one run for each fault of FVS that FVSjl corrects (docs/FVS_SOURCE_BUGS.md): every table and text file against the repaired reference.
# Cases, stands and generator: test/fixtures/faults (make_goldens.py: gold.txt also says that stock FVS differs in each case). FAULTS_CASES=B1 runs a part;
# FAULTS_KEEP=<folder> keeps the output of the cases that differ.
using Test, FVSjl, SQLite, DBInterface, SHA
module FaultsFVS
using FVSjl, SQLite, DBInterface, SHA
const DIR = joinpath(@__DIR__, "..", "fixtures", "faults")
mask(t) = replace(replace(replace(t, r"RV:[ 0-9]{8}([ A-Z]+)\d\d-\d\d-\d{4}[ A-Z]{2,4}\d\d:\d\d:\d\d" => s"RV:########\1##-##-####  ##:##:##"),
                          r"VERSION ((?:ON|BC) \()?[0-9a-f]{8}" => s"VERSION \1########"), r"\d\d-\d\d-\d{4} \d\d:\d\d:\d\d( \d{8})?" => "##-##-#### ##:##:##")
field(v) = v === missing || v === nothing ? "N" : v isa AbstractFloat ? bytes2hex(reinterpret(UInt8, [hton(Float64(v))])) : string(v)
function table_hash(db, t)
    cols = [String(r.name) for r in DBInterface.execute(db, "pragma table_info(\"$t\")") if lowercase(String(r.name)) != "caseid"]; isempty(cols) && return "absent"
    io = IOBuffer(); n = length(cols)
    for r in DBInterface.execute(db, "select " * join(("\"$c\"" for c in cols), ',') * " from \"$t\" order by rowid"); join(io, (field(r[k]) for k in 1:n), '|'); print(io, '\n'); end
    bytes2hex(sha256(take!(io)))
end
text_hash(f) = isfile(f) ? bytes2hex(sha256(join(rstrip.(split(rstrip(mask(String(Char.(read(f)))), '\n'), '\n')), '\n'))) : "absent"
"Names of the tables and files of case `n` that differ from `gold` (name => hash)."
function differences(n, v, gold)
    d = mktempdir(); bad = String[]
    cp(joinpath(DIR, "keys", n * ".key"), joinpath(d, "s.key")); own = joinpath(DIR, n * ".db"); cp(isfile(own) ? own : joinpath(DIR, "stands_$v.db"), joinpath(d, "stands.db"))
    for f in readdir(joinpath(DIR, "keys")); startswith(f, n * ".") && !endswith(f, ".key") && cp(joinpath(DIR, "keys", f), joinpath(d, f[length(n)+2:end])); end
    try
        cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(v)); stdout = devnull), d)
        db = isfile(joinpath(d, "out.db")) ? SQLite.DB(joinpath(d, "out.db")) : nothing
        for (t, h) in gold; (startswith(t, "s.") ? text_hash(joinpath(d, t)) : db === nothing ? "absent" : table_hash(db, t)) == h || push!(bad, t); end
        db === nothing || close(db)
        isempty(bad) || !haskey(ENV, "FAULTS_KEEP") || cp(d, joinpath(mkpath(ENV["FAULTS_KEEP"]), n); force = true)
    finally
        rm(d; recursive = true, force = true)
    end
    bad
end
end
@testset "faults of FVS, one run each" begin
    gold = Dict{String,Vector{Pair{String,String}}}(); shows = Set{String}(); only = Regex(get(ENV, "FAULTS_CASES", ""))
    for l in eachline(joinpath(FaultsFVS.DIR, "gold.txt")); n, t, h, m = split(l); push!(get!(gold, n, Pair{String,String}[]), t => h); m == "*" && push!(shows, n); end
    @testset "$(split(l)[1])" for l in eachline(joinpath(FaultsFVS.DIR, "cases.txt"))
        n, v, _ = String.(split(l)); occursin(only, n) || continue
        @test n in shows                                              # stock FVS differs from the reference
        @test (n, FaultsFVS.differences(n, v, gold[n])) == (n, String[])
    end
end
