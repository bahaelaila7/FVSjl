# test_setsite_cuts.jl — end-to-end vs the strict FVS<v>_up oracles (every .sum row, every DBS table hashed cell for cell):
#   rd_*   the WRD RDCNTL carryover's ITYPE = 3 (rd/rdcntl.f DO 462) seen by the next RCON (SETSITE, grincr.f:197), by the fire of
#          the same cycle (FMMAIN gradd.f:118 precedes RDTREG :131) and by the later fires, snags and regeneration
#   ss_*   SETSITE without root disease: site index, BAMAX, SDImax, habitat → HABTYP + RCON (DGCONS HTCONS REGCON MORCON CRCONS)
#   crn_*  CI stands planted after a cycle-1 clearcut or on bare ground: the BAMAX SDICAL leaves without a record (ci/crown.f:219)
#   sdi_*  SDIMAX field 6 with BAMAX (sitset.f SDIDEF), CI LS ON TT BC
#   cut_*  several cut methods in one year: each DO 1100 on the shared WK4, label 1400's remainder, one DO 1700 (vbase/cuts.f)
# cut_on_sdi*: FVSon_up crashes on every THINSDI; the reference is a crash-only private build (make_goldens.py PRIVATE).
# ON links vbase/cuts.f (bin/FVSon_sourceList.txt), not canada/on/cuts.f. Fixtures + generator: test/fixtures/setsite_cuts/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _SC_DIR = joinpath(@__DIR__, "..", "fixtures", "setsite_cuts")
const _SC_VAR = Dict("sn" => FVSjl.Southern(), "ak" => FVSjl.SoutheastAlaska(), "cr" => FVSjl.CentralRockies(), "ie" => FVSjl.InlandEmpire(),
    "em" => FVSjl.EasternMontana(), "kt" => FVSjl.Kootenai(), "ci" => FVSjl.CentralIdaho(), "bm" => FVSjl.BlueMountains(), "tt" => FVSjl.Teton(),
    "ec" => FVSjl.EastCascades(), "wc" => FVSjl.WestCascades(), "pn" => FVSjl.PacificNorthwest(), "nc" => FVSjl.Klamath(),
    "ca" => FVSjl.CentralCalifornia(), "so" => FVSjl.SouthCentralOregon(), "ws" => FVSjl.WestSierra(), "oc" => FVSjl.OregonCoast(),
    "op" => FVSjl.Olympic(), "cs" => FVSjl.CentralStates(), "ne" => FVSjl.Northeast(), "on" => FVSjl.Ontario(),
    "ls" => FVSjl.LakeStates(), "bc" => FVSjl.BritishColumbia())
_sc_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_sc_field(v) = v === missing ? "N" : string(v)
function _sc_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if !(r.name in ("CaseID", "StandID"))]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by rowid")
        SHA.update!(ctx, Vector{UInt8}(join((_sc_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end
_sc_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
const _SC_GOLD = Dict{String,Dict{String,String}}()
for l in eachline(joinpath(_SC_DIR, "tables.sha256"))
    c, t, h = String.(split(l)); get!(_SC_GOLD, c, Dict{String,String}())[t] = h
end
const _SC_CASES = [String.(split(l)) for l in eachline(joinpath(_SC_DIR, "cases.map"))]
const _SC_ONLY = Regex(get(ENV, "SETSITE_CUTS_ONLY", "."))

@testset "SETSITE RCON, WRD carryover ITYPE, multi-method CUTS vs FVS<v>_up" begin
    @test length(_SC_CASES) == length(_SC_GOLD) == 92
    for (c, v, tre) in _SC_CASES
        occursin(_SC_ONLY, c) || continue
        @testset "$c" begin
            mktempdir() do td
                db = joinpath(td, "out.db")
                stands = joinpath(_SC_DIR, "..", "tiered", v, "stands.db")
                key = [l == "out.db" ? db : l == "stands.db" ? stands : String(l) for l in eachline(joinpath(_SC_DIR, "$c.key"))]
                write(joinpath(td, "s.key"), join(key, "\n") * "\n")
                tre == "-" || cp(joinpath(_SC_DIR, "..", "rdin_kw", "$tre.tre"), joinpath(td, "s.tre"))
                sum = FVSjl.run_keyfile(joinpath(td, "s.key"); variant = _SC_VAR[v])
                @test _sc_rows(sum) == _sc_rows(read(joinpath(_SC_DIR, "$c.sum.save"), String))
                d = SQLite.DB(db)
                for (t, h) in sort(collect(_SC_GOLD[c]))
                    @test (t, _sc_hash(d, t)) == (t, h)
                end
                close(d)
            end
        end
    end
end
