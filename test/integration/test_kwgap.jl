# test_kwgap.jl — base keywords FVSjl used to drop or misread (kw-gap audit, 2026-12-20), each vs a LIVE oracle golden.
#
# test/fixtures/kwgap/<keyword>/<variant>_<case>.key (+ .tre) is run by jl; it must reproduce the live .sum rows
# (Year..ATTopHt, the first 21 columns) and EVERY table of the live output DB (kwgap_tables.jl dump: all columns but the
# run-identity ones) exactly. The key names its output DB as @OUTDB@. Goldens/oracles: <keyword>/PROVENANCE.toml.
#   CWEQN    user crown-width equation (cwidth.f:67-74) → TreeList CrWidth, StrClass, FFE crown inputs
#   DEFECT   DBH-class defect curves + IGNDEF (vols.f defect block; initre.f:478-481) → volumes, MDefect/BDefect
#   SPCODES  species alpha codes JSP (initre.f option 50; FVS04/FVS07) → tree-code decode, SpeciesFVS labels
#   ALSOTRY  alternative activity groups (evtact.f EVALSO): never scheduled single-stand; FVS16/FVS22 placement errors
#   PTGROUP  point-group definitions (initre.f :14200-14300 parse; the records are consumed, not read as keywords) + SETPTHIN group/−group/blank/carry-over
#            and THINPT attribute 5 (cuts.f:490-528, 947-1007, 1350; RDCLS)
#   EVIF     IF/THEN event blocks: every keyword through its own handler, OPNEW delays, IWAIT re-arming, COMPUTE (evmon.f)
#   DATASCRN input DBH screen + TREEDATA fields 3-5 (intree.f:457-490)
#   LOCATE   TLAT/TLONG/ISTATE/ICNTY (Hopkins crown index, WS latitude class)
#   LABELS   SPLABEL/AGPLABEL label sets (lbstrd/lbdset/evmon.f:262-289), STANDCN, CFVOLEQU/BFVOLEQU/ADDFILE errors
#   EVVARS   event-monitor variables EVTSTV groups 1-3 (before/after-thin, removals, D*), LAT/LONG/STATE/COUNTY, SPMCDBH
# A <stem>.db next to the key is copied in as t.db (the key's DSNin) — a per-stand FIA subset for database-input cases.
#   HTGMULT  large-tree height-growth multiplier (each <v>/htgf.f XHMULT, MULTS(2)) in the 12 western variants that
#            dropped it, + MULTS scheduling semantics (cycle-number / mid-cycle / same-date / blank / date-0 / SPGROUP)
#   OC_R5    OC on Region-5 forests (505-518 + the unmapped 513/515): R5CRWD crown width, CA HTCALC/FINDAG site curves,
#            RW/GS DG+HG forms, KODFOR=JFOR(IFOR) + FVS03, pre-dub backdated CCF, REGENT DIAM, NaN-safe DGCALIB SSUM
#   ORGEDIT  ORGANON PREPARE EDIT refusal (BHAGE≤0 young even-aged) + SITSET IAGE=0 ⇒ uneven-aged, OC and OP
#   ORGANON  OC/OP ORIN block (ORGINFO VERSION/EVEN/MORT/CALH/CALC/CALD, unknown sub-keyword FVS01; non-ORGANON variant
#            reads the block through the base reader) + OC/OP BLM forest form class/DF Coos Bay equation (710/712, 709)
#   MORTMULT morts.f XMMULT/XMDIA1/XMDIA2 DBH-window multiplier in the western mortality models (+ SPDECD species field)
#   REGMULT  REGHMULT/REGDMULT (XRHMLT/XRDMLT) in the BM/CR/NC/OC/OP small-tree REGENT models; CR LSTART dead-crown dub
#   BAIMULT  XDMULT regression guards (shared DG driver + OC/OP ORGANON paths)
#   READCORH HTCONS HTCON=ln(HCOR2) in the 11 western variants that never loaded it + OC EXP(HTCON)
#   BMSBB    BM SBB height growth through FINDAG's H≥HTMAX branch + keyfile FVS09 plot-count warning
#   ERRGRO   MISTABLE, SPDECD ERRGRO 4/29, THINPRSC/THINBTA rejections, MORTMULT on an SPGROUP (no fan-out)
using Test, FVSjl, SQLite, DBInterface

include(joinpath(@__DIR__, "kwgap_tables.jl"))

const _KG_DIR = joinpath(@__DIR__, "..", "fixtures", "kwgap")
_kg_rows(t) = [split(strip(l)) for l in split(t, '\n')
               if (f = split(strip(l)); length(f) >= 20 && (y = tryparse(Int, f[1])) !== nothing && y >= 1000)]
_kg_sections(t) = (d = Dict{String,Vector{String}}(); cur = "";
                   for l in split(t, '\n'); startswith(l, "## ") ? (cur = l[4:end]; d[cur] = String[]) :
                                            (isempty(cur) || isempty(l) || push!(d[cur], l)); end; d)

@testset "kw-gap keywords vs live" begin
    for kw in sort(filter(d -> isdir(joinpath(_KG_DIR, d)), readdir(_KG_DIR)))
        dir = joinpath(_KG_DIR, kw)
        for key in sort(filter(endswith(".key"), readdir(dir)))
            stem = key[1:end-4]
            @testset "$kw/$stem" begin
                v = FVSjl.variant_from_code(uppercase(split(stem, '_')[1]))
                mktempdir() do tmp
                    outdb = joinpath(tmp, "out.db")
                    write(joinpath(tmp, "t.key"), replace(read(joinpath(dir, key), String), "@OUTDB@" => outdb))
                    tre = joinpath(dir, stem * ".tre"); isfile(tre) && cp(tre, joinpath(tmp, "t.tre"))
                    db = joinpath(dir, stem * ".db"); isfile(db) && cp(db, joinpath(tmp, "t.db"))   # DSNin t.db (FIA cases)
                    sum = cd(() -> FVSjl.run_keyfile(joinpath(tmp, "t.key"); variant = v), tmp)
                    L = _kg_rows(read(joinpath(dir, stem * ".live.sum"), String)); J = _kg_rows(sum)
                    @test length(J) == length(L)
                    for (a, b) in zip(L, J)
                        n = min(21, length(a))
                        @test b[1:min(n, length(b))] == a[1:n]
                    end
                    G = _kg_sections(read(joinpath(dir, stem * ".live.tables"), String))
                    T = isfile(outdb) ? _kg_sections(kwgap_dump_tables(outdb)) : Dict{String,Vector{String}}()
                    @test sort(collect(keys(T))) == sort(collect(keys(G)))
                    for t in sort(collect(intersect(keys(G), keys(T))))
                        @testset "$t" begin
                            @test T[t] == G[t]
                        end
                    end
                end
            end
        end
    end
end

# PTGROUP parse vs the live echo of sn_ptgdefs (initre.f :14200-14300; FVSsn_up .out):
#   "GRP1  101 103 105 107" — 'abc' and 0 dropped, '&' continues on the next record, the repeated 103 dropped;
#   a blank name ⇒ "PTGROUP02", points 102 104. The second record of each group must not reach the keyword reader.
@testset "PTGROUP parse (live echo)" begin
    mktempdir() do tmp
        dir = joinpath(_KG_DIR, "ptgroup")
        write(joinpath(tmp, "t.key"), replace(read(joinpath(dir, "sn_ptgdefs.key"), String), "@OUTDB@" => joinpath(tmp, "o.db")))
        cp(joinpath(dir, "sn_ptgdefs.tre"), joinpath(tmp, "t.tre"))
        s, _ = cd(() -> FVSjl.initialize(joinpath(tmp, "t.key"); variant = FVSjl.Southern()), tmp)
        c = s.control
        @test c.n_ptgroups == 2
        @test c.ptg_names[1] == "GRP1      " && c.ptgroup_assign[1, 1:5] == Int32[4, 101, 103, 105, 107]
        @test c.ptg_names[2] == "PTGROUP02 " && c.ptgroup_assign[2, 1:3] == Int32[2, 102, 104]
        @test isempty(c.unrecognized_keywords)
        @test FVSjl.ptgdecd(s, "grp1") == 1 && FVSjl.ptgdecd(s, "PTGROUP02") == 2 && FVSjl.ptgdecd(s, "X") == 0
    end
end

# ORGANON options not ported yet must stop with an explicit error rather than run the default model silently
# (ORGINFO VERSION 3: OP SMC). Live FVSop_up output differs from the default run (organon/notported/op_smc.key).
# ORGOFF was ported in 8cd25e10 and is checked against live FVSoc_up/FVSop_up in test_orgoff.jl.
@testset "ORGANON not-yet-ported options raise" begin
    dir = joinpath(_KG_DIR, "organon", "notported")
    for (stem, msg) in (("op_smc", "SMC"),)
        v = FVSjl.variant_from_code(uppercase(split(stem, '_')[1]))
        mktempdir() do tmp
            write(joinpath(tmp, "t.key"), replace(read(joinpath(dir, stem * ".key"), String), "@OUTDB@" => joinpath(tmp, "out.db")))
            cp(joinpath(dir, stem * ".tre"), joinpath(tmp, "t.tre"))
            err = try cd(() -> FVSjl.run_keyfile(joinpath(tmp, "t.key"); variant = v), tmp); nothing catch e; e end
            @test err isa ErrorException && occursin(msg, err.msg) && occursin("not yet ported", err.msg)
        end
    end
end

# FVS_Cases.RunTitle = TRIM(ADJUSTL(ITITLE)) with REMOVEQUOTES (dbscase.f:258,273): the STDIDENT title "OC ORGANON 'dflt'
# title" is written as "OC ORGANON  dflt  title" (live FVSoc_up out.db).
@testset "FVS_Cases.RunTitle" begin
    dir = joinpath(_KG_DIR, "organon")
    mktempdir() do tmp
        outdb = joinpath(tmp, "out.db")
        write(joinpath(tmp, "t.key"), replace(read(joinpath(dir, "oc_dflt.key"), String), "@OUTDB@" => outdb))
        cp(joinpath(dir, "oc_dflt.tre"), joinpath(tmp, "t.tre"))
        cd(() -> FVSjl.run_keyfile(joinpath(tmp, "t.key"); variant = FVSjl.OregonCoast()), tmp)
        d = SQLite.DB(outdb)
        try
            @test [r[1] for r in DBInterface.execute(d, "SELECT RunTitle FROM FVS_Cases")] == ["OC ORGANON  dflt  title"]
        finally
            SQLite.close(d)
        end
    end
end
