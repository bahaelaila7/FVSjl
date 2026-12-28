# test_brust.jl — the white pine blister rust model (BRUST) in IE, CR and SO, vs the strict oracle relinked with the wpbr sources.
#
#   *_def, *_r05, *_r05nt  BRUST alone, a rust index of 0.05, the same with NOTRIPLE   ie_met  metric canker data, CANFMT
#   *_m2 *_m3 *_m4   RUSTINDX methods 2, 3 (stands young enough not to stop FVS, brical.f:60) and 4, list-directed records
#   *_m2fi          RUSTINDX 2 with fires: the rust index comes from the basal area before the fire
#   *_can*           CANKDATA: inline, from a named file and from <keyword file>.can, random cankers (field 3), with PRUNE
#   *_dev* *_stk*    DEVFACT / STOCK, which index (host,stock) arrays by the FVS species number (brin.f)
#   *_inact2 *_prpa *_exc2 *_rib2   dated activities with blank fields ⇒ the values in force when the keyword is read
#   ie_exdm ie_devr ie_stk3 ie_riaf2 ie_late   EXSPECS' minimum DBH in inches (sic), a DEVFACT out of range, STOCK shares above 1,
#                    the rust-index adjustment from canker data, activities while the stand has no host yet
#   *_plnt *_cmpr    planted hosts (BRESTB), COMPRESS (BRCMPR)   *_multi  three stands: BRSEED persists, a stand without BRUST
#   *_ffe* *_fire *_fsnt   FFE: snags of the canker kills, dead crown of top-killed trees, a fire's negative crown ratios
#   ie_tint5         5-year cycles and FERTILIZ: cankers grow with the DG of the cycle, after both
# Goldens: test/fixtures/brust/make_goldens.py, 2026-12-27.

using Test, FVSjl, SQLite, SHA

const _BRT_DIR = joinpath(@__DIR__, "..", "fixtures", "brust")
const _BRT_CASES = sort([f[1:end-7] for f in readdir(_BRT_DIR) if endswith(f, ".key.in")])
_brt_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_brt_field(v::Integer) = string(v)
_brt_field(v::AbstractString) = String(v)
_brt_field(::Missing) = "N"

function _brt_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    q = join(("\"$c\"" for c in cols), ',')
    order = table == "FVS_Error" ? "rowid" : q
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $q from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_brt_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _BRT_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_BRT_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_BRT_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "BRUST vs the wpbr-linked strict oracle" begin
    @test length(_BRT_CASES) == 52
    d = mktempdir()
    for f in readdir(_BRT_DIR)
        (endswith(f, ".db") || endswith(f, ".can")) && cp(joinpath(_BRT_DIR, f), joinpath(d, f))
    end
    cd(d) do
        for c in _BRT_CASES
            write("$c.key", replace(read(joinpath(_BRT_DIR, "$c.key.in"), String), "@OUT@" => "$c.db"))
            FVSjl.run_keyfile("$c.key"; variant = FVSjl.variant_from_code(uppercase(c[1:2])))
            db = SQLite.DB("$c.db")
            for (t, h) in _BRT_GOLD[c]
                ok = _brt_table_hash(db, t) == h
                ok || @info "BRUST golden differs" c t
                @test ok
            end
            close(db)
        end
    end
end
