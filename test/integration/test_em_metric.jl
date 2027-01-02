# The event monitor in the metric builds (ON, BC link metric/base/evldx.f) vs FVS with the repairs of docs/patches, value-for-value over the
# whole FVS_Compute table (golden.txt from make_goldens.py):
#  * every value and every function result is in metric units (EV_VALUE_UNITS, EV_FUNCTION_UNITS). metric/base/evldx.f converts 23 values (BSCUFT, ASCUFT and RSCUFT are always 0) and
#    the kinds 1 and 2 of SNAGS and ACORNS wrongly or not at all: docs/patches/metric_evldx_units.patch. on_units/bc_units use each of them in a
#    COMPUTE and in an IF that decides differently without the correction;
#  * a number in an expression is a PARMS constant from the top of the pool (code ≥ 7000). metric/base/evldx.f:77 refuses it, a fault
#    that docs/patches/metric_evldx_constants.patch and FVSjl repair: the functions of on_vars/bc_vars and the IF conditions of
#    on_fn/bc_fn have numbers in them;
#  * function calls take metric bounds and return metric results (SPMCDBH, SUMSTAT, DBHDIST, HTDIST, STRSTAT, ACORNS,
#    the FFE functions), with the metric-only argument limits (SPMCDBH L ≤ 14, SUMSTAT J ≤ 17, DBHDIST I ≤ 11);
#  * FIRE/FIREYEAR/MINSOIL after a burn (every fmcons.f's EVSET4 — the ls_ffe case is the imperial control) and the FFE COMMON
#    RFINAL a burn's FMCFIR leaves for a later POTSRATE(3|4).
using Test, FVSjl, SQLite, DBInterface

const _EMM_FIX = joinpath(@__DIR__, "..", "fixtures", "em_metric")
const _EMM_TIERED = joinpath(@__DIR__, "..", "fixtures", "tiered")
const _EMM_VARIANT = Dict("on" => FVSjl.Ontario(), "bc" => FVSjl.BritishColumbia(), "ls" => FVSjl.LakeStates())

_emm_field(v) = (v === missing || v === nothing) ? "N" : bytes2hex(reinterpret(UInt8, [hton(Float64(v))]))

@testset "event monitor in the metric builds (ON/BC) vs the repaired FVS" begin
    gold = Dict{String,Vector{String}}()
    for l in readlines(joinpath(_EMM_FIX, "golden.txt"))
        isempty(strip(l)) && continue
        push!(get!(gold, split(l)[1], String[]), l)
    end
    for case in ("on_vars", "bc_vars", "on_fn", "bc_fn", "on_ffe", "bc_ffe", "on_units", "bc_units", "ls_ffe", "bc_v2hit", "bc_v2def")
        v = split(case, "_")[1]
        mktempdir() do dir
            v2 = get(Dict("bc_v2hit" => "kamdk03", "bc_v2def" => "neldef"), case, "")      # V2 stands: ../bcv2sei, the bc_ffe probe
            cp(isempty(v2) ? joinpath(_EMM_TIERED, v, "stands.db") : joinpath(_EMM_FIX, "..", "bcv2sei", "stands.db"), joinpath(dir, "stands.db"))
            write(joinpath(dir, "k.key"), replace(read(joinpath(_EMM_FIX, (isempty(v2) ? case : "bc_ffe") * ".key.in"), String), "@OUT@" => "o.db",
                                                  "Fir.20" => isempty(v2) ? "Fir.20" : v2))
            cd(() -> run_keyfile("k.key"; variant = _EMM_VARIANT[v]), dir)
            d = SQLite.DB(joinpath(dir, "o.db"))
            cols = [String(r.name) for r in DBInterface.execute(d, "pragma table_info(FVS_Compute)")
                    if !(r.name in ("CaseID", "StandID"))]
            got = String[]
            for r in DBInterface.execute(d, "select $(join(cols, ',')) from FVS_Compute order by Year")
                yr = r[:Year]
                for c in cols
                    c == "Year" && continue
                    push!(got, "$case $yr $c $(_emm_field(r[Symbol(c)]))")
                end
            end
            SQLite.close(d)
            want = gold[case]
            @test length(got) == length(want)
            bad = [(g, w) for (g, w) in zip(got, want) if g != w]
            isempty(bad) || @info "em_metric $case: $(length(bad)) values differ" first(bad, 5)
            @test isempty(bad)
        end
    end
end
