# C1 integration test — the .tre parser must byte-match Oracle A on real data.

using Test
using FVSjl
using FVSjl: parse_tree_format, parse_tree_record, DEFAULT_TREE_FORMAT, TreeRecord

include(joinpath(@__DIR__, "..", "oracle", "oracle.jl"))

const SNT = joinpath(Oracle.FVSSN_TESTS, "snt01.tre")
const SNT_FMT = "(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,T52,I2,T66,5I1,T54,7I1,T75,F3.0)"      # the TREEFMT card of snt01.key
_renumbered(r) = (v = Any[getfield(r, f) for f in fieldnames(TreeRecord)]; v[2] = Int32(1000r.plot + r.id); TreeRecord(v...))      # the default format takes the number of the tree from the columns of the plot, too
const SNT_RECS = _renumbered.(FVSjl.read_tree_file(SNT; fmt = SNT_FMT))
const TRE = FVSjl.write_tree_file(SNT_RECS, tempname() * ".tre")      # the same trees in the default format

# Convert a FVSjl TreeRecord to the 25-tuple shape FVSjulia.parse_tree_record uses.
as_tuple(r::TreeRecord) = (
    r.plot, r.id, r.tpa, r.history, r.species_code, r.dbh, r.diam_growth,
    r.height, r.top_height, r.ht_growth, r.crown_pct,
    r.damage[1], r.damage[2], r.damage[3], r.damage[4], r.damage[5], r.damage[6],
    r.mort_code, r.cut_code,
    r.plot_vars[1], r.plot_vars[2], r.plot_vars[3], r.plot_vars[4], r.plot_vars[5],
    r.birth_age,
)

@testset "Fortran FORMAT parser" begin
    f = parse_tree_format(DEFAULT_TREE_FORMAT)
    @test parse_tree_format("(I7,1X,F5.1,2X,A3)")[2:3] == [FVSjl.FormatField(9, 13, :float, 1), FVSjl.FormatField(16, 18, :string, 0)]   # nX
    @test length(f) == 25
    # I4 then T1 then I7: id field overlaps the plot field (cols 1-7)
    @test f[1] == FVSjl.FormatField(1, 4, :int, 0)
    @test f[2] == FVSjl.FormatField(1, 7, :int, 0)
    @test f[5].kind == :string          # A3 species code
    @test f[6].kind == :float           # F4.1 DBH, 1 implied decimal
    @test f[6].decimals == 1
end

@testset "tree records match Oracle A (snt01.tre)" begin
    @test isfile(TRE)
    fields = parse_tree_format(DEFAULT_TREE_FORMAT)
    mine = [as_tuple(parse_tree_record(fields, l)) for l in eachline(TRE) if !isempty(strip(l))]
    theirs = Oracle.oracle_a_tree_tuples(TRE)
    @test length(mine) == length(theirs)
    @test length(mine) > 0
    nbad = 0
    for (i, (a, b)) in enumerate(zip(mine, theirs))
        if a != b
            nbad += 1
            nbad <= 5 && @info "record $i differs" mine=a oracle=b
        end
    end
    @test nbad == 0
end

@testset "numbers of a tree record as Fortran reads them" begin
    f = parse_tree_format("(I4,I4,F6.1,I1,A3,F6.1,F3.1,2F3.0,2(1X,2F3.1),I1,3(F3.0,I1),6F3.0,F2.0,2I1,I2,2I3,2I1,F3.0)"); f = f[1:25]
    rec(d) = parse_tree_record(f, "   1   2    101DF " * lpad(d, 6))
    @test [rec(d).dbh for d in ("12.5", "125", "1.5D2", "1.5+2", "12E1", ".", "-", "")] == Float32[12.5, 12.5, 150, 150, 12, 0, 0, 0]      # gfortran 16, F6.1
    e = try rec("DF"); "" catch x; sprint(showerror, x) end
    @test occursin("\"DF\" in columns 19-24 is not a number", e) && occursin("TREEFMT", e)
    @test_throws ErrorException parse_tree_record(f, "   1  2A    101DF   12.5")
end
