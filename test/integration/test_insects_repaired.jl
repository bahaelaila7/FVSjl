# test_insects_repaired.jl — the insect options FVS only runs after the repairs of docs/patches/insects_*.patch: the tussock moth, the beetle
# population model (POPDYN), the budworm population model (GENDEFOL) and SETPRBIO, through whole runs with fire, thinning, NOTRIPLE and 5-year
# cycles, vs FVS{v} built with those patches: the main report, the models' own text files and every output table.
# Agreement with the repaired FVS is all this shows; nothing here says that the predictions are right.
# Goldens: test/fixtures/insects_repaired/make_goldens.py.

using Test, FVSjl, SQLite, SHA

const _INR_DIR = joinpath(@__DIR__, "..", "fixtures", "insects_repaired")
const _INR_CASES = sort([f[1:end-7] for f in readdir(_INR_DIR) if endswith(f, ".key.in")])
_inr_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_inr_field(v::Integer) = string(v)
_inr_field(v::AbstractString) = String(v)
_inr_field(::Missing) = "N"

function _inr_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $(join(cols, ','))")
        SHA.update!(ctx, Vector{UInt8}(join((_inr_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

_inr_mask(t) = join((rstrip(replace(l, r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION [0-9a-f]{8}" => "#")) for l in split(t, '\n')), '\n')

const _INR_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_INR_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_INR_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

function _inr_stands(v, cn)
    for p in (joinpath(_INR_DIR, "..", "insects", "$(v)_stands.db"), joinpath(_INR_DIR, "..", "tiered", v, "stands.db"))
        isfile(p) || continue
        d = SQLite.DB(p); n = length(collect(SQLite.DBInterface.execute(d, "select 1 from FVS_STANDINIT_COND where stand_cn=?", (cn,)))); SQLite.close(d)
        n > 0 && return p
    end
    error("no stand $cn")
end

# INSECTS_VARIANTS=IE,EM… runs part of the variants, INSECTS_CASES a regular expression of cases
const _INR_ONLY = lowercase.(filter(!isempty, split(get(ENV, "INSECTS_VARIANTS", ""), ',')))
const _INR_RE = Regex(get(ENV, "INSECTS_CASES", "."))

@testset "repaired insect models vs FVS{v} with the same repairs" begin
    @test length(_INR_CASES) == 34
    for c in _INR_CASES
        v = String(split(c, '_')[1])
        (isempty(_INR_ONLY) || v in _INR_ONLY) && occursin(_INR_RE, c) || continue
        top = mktempdir(); run = joinpath(top, "run"); mkpath(joinpath(run, "c:", "fvsbin"))
        key = read(joinpath(_INR_DIR, "$c.key.in"), String)
        write(joinpath(run, "s.key"), key); write(joinpath(run, "s.db"), read(_inr_stands(v, String(strip(split(key, '\n')[2])))))
        cp(joinpath(_INR_DIR, "w.dat"), joinpath(top, "w.dat"))
        write(joinpath(top, "raws.fwx"), read(`gzip -dc $(joinpath(_INR_DIR, "raws.fwx.gz"))`))
        for s in ("IDAHO", "MONTANA"); cp(joinpath(_INR_DIR, "state.dat"), joinpath(run, "c:", "fvsbin", "$s.DAT")); end
        out = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), run)
        io = IOBuffer(); print(io, "==== s.out\n", _inr_mask(out))
        for f in sort(setdiff(readdir(run), ["s.key", "s.db", "out.db", "c:", "s.sum", "s.trl", "fort.20"]))
            print(io, "==== $f\n", _inr_mask(read(joinpath(run, f), String)))
        end
        a = split(String(take!(io)), '\n'); b = split(read(`gzip -dc $(joinpath(_INR_DIR, "$c.txt.gz"))`, String), '\n')
        k = findfirst(i -> get(a, i, nothing) != get(b, i, nothing), 1:max(length(a), length(b)))
        @test (c, k, k === nothing ? "" : get(a, k, "")) == (c, nothing, "")
        db = SQLite.DB(joinpath(run, "out.db"))
        for (t, h) in _INR_GOLD[c]
            @test (c, t, _inr_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db); rm(top; recursive = true, force = true)
    end
end
