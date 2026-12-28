# test_act_dates.jl — activity dates that are neither a cycle number (1 to 40) nor a year after 1000 (opexpn.f:40-44), against FVS{v}: runs from
# year 0 with activities in years such as 50 and 60, activities that events add in years below 41, dates before the inventory year (41, 100), and
# cycle numbers past the last cycle. Cases and goldens: test/fixtures/act_dates/make_goldens.py. ACT_DATES_CASES: a regular expression.
using Test, FVSjl
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))

const _AD_DIR = joinpath(@__DIR__, "..", "fixtures", "act_dates")
const _AD_RE = Regex(get(ENV, "ACT_DATES_CASES", "."))
_ad_mask(t) = join((rstrip(replace(l, r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}|\b20\d{6} " => "#")) for l in split(t, '\n')), '\n')

@testset "activity dates vs FVS{v}" begin
    cases = sort([f[1:end-7] for f in readdir(_AD_DIR) if endswith(f, ".key.in")])
    @test length(cases) == 57
    for c in cases
        occursin(_AD_RE, c) || continue
        v = String(split(c, '_')[1]); d = mktempdir()
        cp(joinpath(_AD_DIR, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db")); cp(joinpath(_AD_DIR, "$c.key.in"), joinpath(d, "s.key"))
        out = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
        write(joinpath(d, "s.out"), out)
        fs = [f for f in sort(readdir(d)) if !(endswith(f, ".db") || f in ("s.key", "s.sum") || endswith(lowercase(f), "rpt.txt"))]
        got = join("==== $f\n" * _ad_mask(read(joinpath(d, f), String)) for f in fs)
        k, l = rg_first_diff(got, joinpath(_AD_DIR, "$c.txt.gz"))
        haskey(ENV, "ACT_DATES_OUT") && write(joinpath(mkpath(ENV["ACT_DATES_OUT"]), c * ".txt"), got)
        @test (c, k, l) == (c, nothing, "")
        rm(d; recursive = true, force = true)
    end
end
