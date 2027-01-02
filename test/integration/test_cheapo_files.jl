# test_cheapo_files.jl — the text files of CHEAPO (ecvols.f, ecopls.f) and CALBSTAT (dgdriv.f, regent.f) vs FVS{v}: names and units, OPEN and
# CLOSE over several stands, classes, cuts, activities, stands without trees, the units of FVS itself, calibration by species in all 24 variants.
# Cases and goldens: test/fixtures/cheapo/make_goldens.py. CHEAPO_VARIANTS=IE,SN… runs part of the variants, CHEAPO_CASES a regular expression.
using Test, FVSjl, SQLite
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))

const _CHP_DIR = joinpath(@__DIR__, "..", "fixtures", "cheapo")
const _CHP_ONLY = lowercase.(filter(!isempty, split(get(ENV, "CHEAPO_VARIANTS", ""), ',')))
const _CHP_RE = Regex(get(ENV, "CHEAPO_CASES", "."))
_chp_mask(t) = join((rstrip(replace(l, r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}|\b20\d{6} " => "#")) for l in split(t, '\n')), '\n')

@testset "CHEAPO and CALBSTAT files vs FVS{v}" begin
    cases = sort([f[1:end-7] for f in readdir(_CHP_DIR) if endswith(f, ".key.in")])
    @test length(cases) == 67
    for c in cases
        v = String(split(c, '_')[1])
        (isempty(_CHP_ONLY) || v in _CHP_ONLY) && occursin(_CHP_RE, c) || continue
        d = mktempdir(); write(joinpath(d, "stands.db"), read(joinpath(_CHP_DIR, "..", "tiered", v, "stands.db"))); cp(joinpath(_CHP_DIR, "$c.key.in"), joinpath(d, "s.key"))
        if endswith(c, "_cal") && v != "bc"
            db = SQLite.DB(joinpath(d, "stands.db"))
            for l in readlines(joinpath(_CHP_DIR, "measured.sql"))[(v == "ut" ? 2 : 1):end]; SQLite.execute(db, l); end
            SQLite.close(db)
        end
        out = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
        endswith(c, "_out") && write(joinpath(d, "s.out"), out)
        fs = [f for f in sort(readdir(d)) if !(endswith(f, ".db") || f in ("s.key", "s.fst"))]
        got = join("==== $f\n" * _chp_mask(read(joinpath(d, f), String)) for f in fs)
        @test (c, rg_first_diff(got, joinpath(_CHP_DIR, "$c.txt.gz"))...) == (c, nothing, "")
        rm(d; recursive = true, force = true)
    end
end

@testset "CHEAPO on a unit that FVS reads from" begin
    # Stock FVS overwrites its keyword file (15) or the tree data (2), or stops (docs/FVS_SOURCE_BUGS.md, vbase/initre.f:2525). FVSjl leaves the input
    # alone, runs all stands and writes the text to fort.<unit>: the same as on a free unit.
    trees = joinpath(_CHP_DIR, "..", "ppe", "land", "iepp.tre")
    stand(u, more) = more * "STDIDENT\nA\nCHEAPO" * lpad(u, 14) * "\nCALBSTAT" * lpad(u, 12) * """

        DESIGN                                                  11.0       1.0
        STDINFO        118.0     520.0      60.0     315.0      30.0      34.0
        INVYEAR         1990
        NUMCYCLE           2
        TREEFMT
        (T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,
        T52,I2,T66,5I1,T54,7I1,T75,F3.0)
        TREEDATA
        PROCESS
        """
    function on_unit(u)
        d = mktempdir(); key = stand(u, "") * stand(u, "REWIND           2.0\n") * "STOP\n"
        cp(trees, joinpath(d, "s.tre")); write(joinpath(d, "s.key"), key)
        out = cd(() -> FVSjl.run_keyfile("s.key"; variant = InlandEmpire(), output = :mainout), d)
        @test read(joinpath(d, "s.key"), String) == key && read(joinpath(d, "s.tre")) == read(trees)
        return filter(!startswith(r"CHEAPO|CALBSTAT"), split(_chp_mask(out), '\n')), _chp_mask(read(joinpath(d, "fort.$u"), String))
    end
    a = on_unit(50)
    @test count(startswith("-999"), split(a[2], '\n')) >= 4 && count(==(" CALBSTAT END"), split(a[2], '\n')) == 2
    for u in (2, 8, 15); @test on_unit(u) == a; end
end
