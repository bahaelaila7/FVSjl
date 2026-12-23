# OPCYCL (base/opcycl.f): an activity dated BEFORE the inventory year is handed to cycle 1 (the sorted activity list is
# assigned cycle by cycle as every remaining date < IY(I+1)). jl's containing-cycle gates matched only IY(I) ≤ D < IY(I+1),
# so a pre-inventory THINBBA / PLANT / SIMFIRE silently never ran.
#
# Goldens: test/fixtures/opcycl_pre/golden.txt from the live strict oracle FVSop_up (make_goldens.sh) — FVS_Summary, all
# columns. Stand 1285637183290487 (PN FIA, inventory 2022, 99% WH); every activity is dated 2015. thincyc1 (THINBBA at
# cycle number 1) is the control: live gives the identical projection to thin2015.
using Test
using FVSjl
using FVSjl: run_keyfile, Olympic
using SQLite, DBInterface

const _OPCYCL_FIX = joinpath(@__DIR__, "..", "fixtures", "opcycl_pre")

@testset "OPCYCL: pre-inventory activities run in cycle 1 (thin/plant/simfire vs FVSop_up)" begin
    golden = filter(!isempty, readlines(joinpath(_OPCYCL_FIX, "golden.txt")))
    for n in ("thin2015", "thincyc1", "plant2015", "fire2015")
        mktempdir() do dir
            cp(joinpath(_OPCYCL_FIX, "stands.db"), joinpath(dir, "stands.db"))
            write(joinpath(dir, n * ".key"),
                  replace(read(joinpath(_OPCYCL_FIX, n * ".key"), String), r"^OUTDB$"m => n * ".db"))
            cd(() -> run_keyfile(n * ".key"; variant = Olympic()), dir)
            d = SQLite.DB(joinpath(dir, n * ".db"))
            got = String[]
            for r in DBInterface.execute(d, "SELECT * FROM FVS_Summary ORDER BY Year")
                ks = [k for k in propertynames(r) if !(k in (:CaseID, :StandID))]
                push!(got, n * "|" * join(("$k=$(getproperty(r, k))" for k in ks), "|"))
            end
            SQLite.close(d)
            want = filter(l -> startswith(l, n * "|"), golden)
            @test length(want) == 6
            @test got == want
        end
    end
end
