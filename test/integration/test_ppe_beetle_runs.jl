# Landscape runs with the Westwide Pine Beetle in the Blue Mountains (run_landscape) against the tables of the reference program FVSppbmp
# (test/fixtures/wwpb_ppin: the cases of drv/ and their goldens; bmin/: the tables that BMIN asks for).
using Test, FVSjl, SQLite, DBInterface
const PPE_BM = joinpath(@__DIR__, "..", "fixtures", "wwpb_ppin")

function ppe_bm_run(key::String, stem::String; edit = identity, variant = BlueMountains())
    d = mktempdir()
    for f in ("ppst.tre", "dmst.tre", "gfst.tre"); cp(joinpath(PPE_BM, "drv", f), joinpath(d, f)); end
    cp(joinpath(PPE_BM, "lpst.tre"), joinpath(d, "lpst.tre"))
    k = joinpath(d, stem * ".key"); write(k, edit(replace(read(key, String), r"PROJECT\nSTOP\n$" => "PROJECT\nCOPYSUM\nYIELDS\nSTOP\n")))
    return FVSjl.run_landscape(k; variant), d
end
gold(c, x) = read(joinpath(PPE_BM, "drv", "$c.$x"), String)
# a summary without its volumes: 26 numbers a line in 2014, 28 now
ppe_bm_rows(t, ix) = [split(l)[ix] for l in split(t, '\n') if !isempty(strip(l)) && !startswith(l, "-999")]
const PPE_BM_OLD = [1:9; 12; 13; 16:23; 25:26]; const PPE_BM_NEW = [1:9; 13; 14; 18:25; 27:28]

# the lines before 2010 (`col`: where the year stands), and the lines without a year
ppe_bm_upto(t, col) = join([l for l in split(t, '\n') if (y = tryparse(Int, strip(rpad(l, col.stop)[col]))) === nothing || y < 2010], '\n')
# a picture without its four crown diameters: FVS has changed the crown widths of BM (today's program draws FVSjl's)
ppe_bm_svs(t) = [occursin(r"^[A-Z][A-Z0-9] ", l) ? (f = split(l); f[[11, 13, 15, 17]] .= "_"; join(f, ' ')) : l for l in split(t, '\n')]

@testset "beetle landscape runs, Blue Mountains" begin
    cases = sort([splitext(f)[1] for f in readdir(joinpath(PPE_BM, "drv")) if endswith(f, ".key")])
    @test length(cases) == 26
    for c in cases
        r, d = ppe_bm_run(joinpath(PPE_BM, "drv", "$c.key"), c)
        if c in ("d_land", "d_out")              # the third cycle starts from stands whose mortality is computed otherwise since 2014
            @test ppe_bm_upto(r.bml, 2:5) == ppe_bm_upto(gold(c, "bml"), 2:5) != ""
            @test ppe_bm_upto(r.bmc, 7:10) == ppe_bm_upto(gold(c, "bmc"), 7:10) != ""
            old(t, ix) = [f for f in ppe_bm_rows(t, ix) if parse(Int, f[1]) < 2010]
            @test old(r.sum, PPE_BM_NEW) == old(gold(c, "ysum"), PPE_BM_OLD)
            continue
        end
        c == "d_out2" || @test r.bml == gold(c, "bml")            # d_out2 writes both files to one unit
        @test r.bmc == gold(c, "bmc")
        @test ppe_bm_rows(r.sum, PPE_BM_NEW) == ppe_bm_rows(gold(c, "ysum"), PPE_BM_OLD)
        svs(p) = sort([f for f in readdir(p) if startswith(f, c * "_")])
        @test svs(d) == svs(joinpath(PPE_BM, "drv"))
        for f in svs(d); @test ppe_bm_svs(read(joinpath(d, f), String)) == ppe_bm_svs(read(joinpath(PPE_BM, "drv", f), String)); end
    end
    # the beetle is what moves the stands: without DISPERSE there are no beetle files and another summary
    a, _ = ppe_bm_run(joinpath(PPE_BM, "drv", "d_year.key"), "d_year")
    b, _ = ppe_bm_run(joinpath(PPE_BM, "drv", "d_year.key"), "d_year"; edit = t -> replace(t, r"\nDISPERSE[^\n]*" => ""))
    @test isempty(b.bml) && isempty(b.bmc) && ppe_bm_rows(a.sum, 1:28) != ppe_bm_rows(b.sum, 1:28)
end

@testset "beetle: the tables of BMIN" begin
    b = joinpath(PPE_BM, "bmin")
    r, d = ppe_bm_run(joinpath(b, "b1.key"), "b1")
    for x in ("bml", "bmc", "bmm", "bmt", "bmb", "bmv")
        @test read(joinpath(d, "b1." * x), String) == read(joinpath(b, "b1." * x), String)
    end
    # the same rows as DATABASE tables (dbs/src/dbsbm*.f); field 1 = 2 leaves the text file out
    db = "DATABASE\nPPBMMAIN           1\nPPBMTREE           2\nPPBMBKP            1\nPPBMVOL            2\nEND\n"
    r, d = ppe_bm_run(joinpath(b, "b1.key"), "b1"; edit = k -> replace(k, "BMIN" => db * "BMIN"))
    @test read(joinpath(d, "b1.bmm"), String) == read(joinpath(b, "b1.bmm"), String)
    @test !isfile(joinpath(d, "b1.bmt")) && !isfile(joinpath(d, "b1.bmv"))
    q = SQLite.DB(joinpath(d, "FVSOut.db"))
    tab(n) = [collect(Any, Tuple(x)) for x in DBInterface.execute(q, "SELECT * FROM $n")]
    # Year and the first numbers of each table against the text (a stand id may hold blanks: columns 2-27; NaN = asterisks)
    txt(x) = [(strip(l[2:27]), something.(tryparse.(Float64, split(l[28:end])), NaN)) for l in readlines(joinpath(b, "b1." * x))[2:end]]
    near(u, v, w) = all(((p, q),) -> isnan(q) || abs(p - q) <= w, zip(u, v))
    m, t = tab("FVS_BM_Main"), txt("bmm")
    @test length(m) == length(t) && all(((x, y),) -> strip(x[2]) == y[1] && near(Float64.(x[3:8]), y[2][1:6], 0.0501), zip(m, t))
    m, t = tab("FVS_BM_Tree"), txt("bmt")
    @test length(m) == length(t) && all(((x, y),) -> strip(x[2]) == y[1] && near(Float64.(x[3:53]), y[2][1:51], 0.00501), zip(m, t))
    m, t = tab("FVS_BM_Vol"), txt("bmv")
    @test length(m) == length(t) && all(((x, y),) -> strip(x[2]) == y[1] && near(Float64.(x[3:33]), y[2][1:31], 0.00501), zip(m, t))
    m, t = tab("FVS_BM_BKP"), txt("bmb")
    @test length(m) == length(t) && all(((x, y),) -> strip(x[2]) == y[1] && near(Float64.(x[3:10]), y[2][1:8], 0.00501), zip(m, t))
    SQLite.close(q)
end

@testset "beetle: a stand whose number is above the length of the outbreak's list; no beetle species" begin
    # b3 = drv/d_dsub (DISPERSE holds STAND3 alone) with BMIN tables: FVS takes the landscape numbers of BKPOUT from place 3 of arrays that hold one
    # stand, 0/0 = NaN. Its program wrote the two tables to fort.26 and fort.28.
    r, d = ppe_bm_run(joinpath(PPE_BM, "bmin", "b3.key"), "b3")
    for x in ("bmm", "bmb", "bml", "bmc")
        @test read(joinpath(d, "b3." * x), String) == read(joinpath(PPE_BM, "bmin", "b3." * x), String) != ""
    end
    # BMPARM without the species is the mountain pine beetle (_wwpb_species!; FVS reads before the start of its arrays)
    u, v = (ppe_bm_run(joinpath(PPE_BM, "drv", "d_bkpk.key"), "d_bkpk"; edit = k -> replace(k, r"BMPARM            1\." => "BMPARM            " * x))[1] for x in ("1.", "  "))
    @test u.bml == v.bml != "" && u.bmc == v.bmc != ""
    # type 4, both pine beetles, reads past the end of those arrays in FVS (_wwpb_both!): the hosts of both in one outbreak
    w, x = (ppe_bm_run(joinpath(PPE_BM, "drv", "d_bkpk.key"), "d_bkpk"; edit = k -> replace(k, r"BMPARM            1\.                  7\.       10\." => y))[1]
            for y in ("BMPARM            4.                  7.       10.", "BMPARM            1.                  7.\nBMPARM            2.                 10.\nBMPARM            4."))
    @test u.bml == w.bml == x.bml && u.bmc == w.bmc == x.bmc
end

@testset "beetle and fire in a cycle that triples the records" begin
    r, d = ppe_bm_run(joinpath(PPE_BM, "bmin", "b2.key"), "b2")
    @test r.bml == read(joinpath(PPE_BM, "bmin", "b2.bml"), String) && !isempty(r.bml)
    @test r.bmc == read(joinpath(PPE_BM, "bmin", "b2.bmc"), String)
end

# A stand file has no place for what an outbreak needs: the hosts (BMPARM), its start (DISPERSE) and the stand's area. BMIN is therefore FVS11 in an
# ordinary run, and the beetle runs in one stand as a landscape of one: a master file with AREALOCS, BMPPIN and one ADDSTAND.
@testset "beetle: a landscape of one stand" begin
    b = joinpath(PPE_BM, "bmin"); rows = Dict()
    for c in ("s1", "s1a", "s1n")                             # 40 acres, 400 acres, no area
        r, d = ppe_bm_run(joinpath(b, c * ".key"), c)
        for x in ("bml", "bmc", "bmm", "bmt", "bmb", "bmv")
            f, g = joinpath(d, "$c.$x"), joinpath(b, "$c.$x")
            @test isfile(g) == (c != "s1n")
            @test (isfile(f) ? read(f, String) : "") == (isfile(g) ? read(g, String) : "")
        end
        rows[c] = ppe_bm_rows(r.sum, PPE_BM_NEW)
        @test rows[c] == ppe_bm_rows(read(joinpath(b, c * ".ysum"), String), PPE_BM_OLD)
    end
    # KT has the 11 species of NI's bmblkdni.f. No program had the beetle in KT, so this only shows that it runs there and kills trees
    @test FVSjl.wwpb_ppe_init(FVSjl.Kootenai()).ispfll == FVSjl.wwpb_ppe_init(FVSjl.InlandEmpire()).ispfll[1:11]
    kt(t) = replace(t, "614.0       12." => "114.0      260.")
    a, _ = ppe_bm_run(joinpath(b, "s1.key"), "s1"; edit = kt, variant = FVSjl.Kootenai())
    n, _ = ppe_bm_run(joinpath(b, "s1.key"), "s1"; edit = t -> replace(kt(t), r"\nDISPERSE[^\n]*" => ""), variant = FVSjl.Kootenai())
    @test !isempty(a.bml) && isempty(n.bml) && ppe_bm_rows(a.sum, 1:28) != ppe_bm_rows(n.sum, 1:28)
    @test rows["s1"] != rows["s1a"] != rows["s1n"]            # the area counts, and without it the outbreak is cancelled
end
