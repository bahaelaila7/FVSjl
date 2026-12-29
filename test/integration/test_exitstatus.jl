# test_exitstatus.jl — warning paths that raise the exit status (main.f90 STOP 10*ICCODE) or sit next to one, vs the strict
# FVS<v>_up (test/fixtures/exitstatus/make_goldens.py): FFERT's three warnings, each alone (base/ffert.f:99-133); an ESTAB
# date inside THEN (esin.f:67-72); ESTAB nested in an ESTAB block (esin.f :1000/:1080, dated and blank); 100 PLANT requests
# in one cycle (strp/estab.f:427 BM, estb/estab.f:979 IE: 3 + 5 cancelled on two plots); DBS SQL failures (SQLIN/SQLOUT
# dbsexecsql.f:96-111, TreeSQL/StandSQL dbsin.f:357-368 / dbsstandin.f:199-206, STANDIN, a 5000-character command
# dbsin.f:936-941 with the stray ENDSQL an FVS01); label sets (lbsplr.f/lbaglr.f); an unknown FIA PHOTO_CODE
# (fmphotocode.f:647-651); COVER SHRUBS habitat 999 (cvbrow.f:446-454); CLIMDATA with no rows for the stand / a missing file
# (clin.f:190-203, :298-301); a 3-stand FIA run whose second stand has 3100 tree rows (fatal FVS13: stand 3 never runs) and
# whose first has SAM_WT 6.0185 (FVS_Cases.SamplingWt via list-directed text, dbscase.f:268-275); the MXEXPR = 2000
# expression buffer: IF records past it (evcomp.f:41-66, "nn CHARS IGNORED" + RCDSET 2, the rest compiled — if_trunc
# thins) and PARMS continuations past it (opnewc.f:84-97, FVS04 + FVS01, no activity); THEN's branch-weight multiplier
# (evtact.f:121-251: its PARMS continuation records consumed, past MXEXPR FVS04 + FVS01) and a THEN outside IF (FVS16);
# OPEXPN's every-cycle copies of a base activity dated 0 (opexpn.f:50-100: THINDBH/FERTILIZ/SIMFIRE/FMORTMLT/PLANT).
# Each case: .sum rows, SHA-256 of
# every output table and run_keyfile's status.

using Test, FVSjl, SQLite, SHA

const _XS_DIR = joinpath(@__DIR__, "..", "fixtures", "exitstatus")
const _XS_ONLY = split(get(ENV, "XS_ONLY", ""), ','; keepempty = false)   # optional case-name prefixes (mutation runs)
const _XS_CASES = sort([f[1:end-7] for f in readdir(_XS_DIR) if endswith(f, ".key.in") &&
                        (isempty(_XS_ONLY) || any(p -> startswith(f, p), _XS_ONLY))])
_xs_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_xs_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_xs_field(v::Integer) = string(v)
_xs_field(v::AbstractString) = String(v)
_xs_field(::Missing) = "N"

# FVS_Cases: every column but the build/run metadata (CaseID, Version, RV, RunDateTime), in rowid (stand) order
const _XS_CASES_SKIP = ("CaseID", "Version", "RV", "RunDateTime")
function _xs_table_hash(d, table)
    skip = table == "FVS_Cases" ? _XS_CASES_SKIP : ("CaseID",)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if !(r.name in skip)]
    isempty(cols) && return "absent"
    order = table in ("FVS_Error", "FVS_Cases") ? "rowid" : join(cols, ',')
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_xs_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _XS_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_XS_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_XS_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end
const _XS_RC = Dict(String(a) => parse(Int, b) for (a, b) in (split(l) for l in eachline(joinpath(_XS_DIR, "rc.txt"))))

@testset "exit status + FFERT/ESTAB warning paths vs FVS{v}_up" begin
    @test length(_XS_GOLD) == length(_XS_RC) == 49 && (length(_XS_CASES) == 49 || !isempty(_XS_ONLY))
    d = mktempdir()
    cp(joinpath(_XS_DIR, "stands.db"), joinpath(d, "stands.db"); force = true)
    for c in _XS_CASES
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_XS_DIR, "$c.key.in"), String), "@OUT@" => out))
        st = Ref(-1)
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v, status = st), d)
        @test (c, _xs_rows(sum_jl)) == (c, _xs_rows(read(joinpath(_XS_DIR, "$c.sum.save"), String)))
        @test (c, st[]) == (c, _XS_RC[c])
        db = SQLite.DB(out)
        for (t, h) in _XS_GOLD[c]
            @test (c, t, _xs_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end

# FOFEM refuses the fire's fuels: FMSOILHEAT writes its message and calls RCDSET(2,.TRUE.) (fire/vbase/fmsoilheat.f:243-245). FVSak_up ends with 20
@testset "exit status after FOFEM's message (report $rep)" for rep in (true, false)
    fx = joinpath(@__DIR__, "..", "fixtures", "tiered", "ak"); d = mktempdir(); st = Ref(-1)
    cp(joinpath(fx, "666760633126144_simfire.key"), joinpath(d, "x.key")); cp(joinpath(fx, "stands.db"), joinpath(d, "stands.db"))
    out = cd(() -> FVSjl.run_keyfile("x.key"; variant = FVSjl.variant_from_code("AK"), output = rep ? :mainout : nothing, status = st), d)
    @test st[] == 20
    @test occursin("FMSOILHEAT MESSAGE TEXT", out) == rep
end
