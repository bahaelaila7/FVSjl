# test_all_species.jl — faults that stands with every species of a variant showed (item 129), one case each through run_keyfile vs FVS{v}:
#   ca_fire  redwood is one of the softwoods of the canopy density (ca/fmvinit.f:273-280): two fires
#   on_fire  the plantation conifers of ON (species 69-72) have the fire coefficients of species 1, 5, 6 and 9
#   em_larch OLDPCT of cycle 1 is the percentile in CRATET's own order (em/cratet.f:481)
#   ls_top, cs_top  merchantable cubic volume is PULPV + SCFV (ie/vols.f:330, :446), broken tops
#   o?_2000  ORGANON with more than 2000 tree records, in the calibration too
#   o?_ntrip NUMTRIP takes 900 records past 2000
#   *_snag   dead inventory trees below 1 inch, SNAGINIT with and without heights (fmsadd.f:115)
# Compared: the main report and every output table. Goldens: test/fixtures/all_species/make_goldens.py.

using Test, FVSjl, SQLite

const _ALS_DIR = joinpath(@__DIR__, "..", "fixtures", "all_species")
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))
const _ALS_GOLD = rg_gold(joinpath(_ALS_DIR, "tables.sha256"))
const _ALS_RE = Regex(get(ENV, "ALLSPECIES_CASES", "."))      # part of the cases

@testset "stands with every species vs FVS{v}" begin
    cases = sort([f[1:end-7] for f in readdir(_ALS_DIR) if endswith(f, ".key.in")])
    @test cases == sort(collect(keys(_ALS_GOLD)))
    for c in cases
        occursin(_ALS_RE, c) || continue
        v = String(split(c, '_')[1])
        mktempdir() do run
            write(joinpath(run, "s.key"), read(joinpath(_ALS_DIR, "$c.key.in")))
            write(joinpath(run, "s.db"), read(joinpath(_ALS_DIR, "..", "tiered", v, "stands.db")))
            out = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), run)
            @test (c, rg_first_diff(rg_mask(out), joinpath(_ALS_DIR, "$c.txt.gz"))...) == (c, nothing, "")
            db = SQLite.DB(joinpath(run, "out.db"))
            for (t, h) in _ALS_GOLD[c]
                @test (c, t, rg_table_hash(db, t)) == (c, t, h)
            end
            SQLite.close(db)
        end
    end
end
