# test_rdin_keywords.jl — the 28 rd/rdin.f keywords FVSjl used to drop into `unrecognized_keywords` (TTDMULT INFMULT
# INFSIMS INFKILL BBTYPE1-4 INOCSPAN TDISTN RRJUMP RRMINK PLREAD INFCOLO DNSCALC SDIRMULT TIMEDEAD RRHOSTS INOCLIFE CARRY
# PSTUMP OPEN WINDTHR STREAD RRTREIN PLOTINF) + the DATABASE RDBBMORT table FVS_RD_Beetle (dbsqlite/dbsrd.f DBSRD3),
# end-to-end vs the strict FVS{ie,bm}_up oracles: every .sum row + FVS_TreeList / FVS_RD_Sum / FVS_RD_Beetle hashed
# cell-for-cell. Consumers: RDTREG IRHAB/IRGEN(9) (TTDMULT/INFMULT/INFKILL/RRHOSTS), RDINSD NINSIM, RDSPRD lattice/IRSTYP
# (TDISTN), RDJUMP, RDSETP NDPLTS/PLOTINF RDIPRP, RDCSD (DNSCALC/SDIRMULT), RDOAGM → RDOWI/RDOWIN/RDBB1-4/RDBBDO/RDBOUT
# (WINDTHR/BBTYPEn/BBOUT/RDBBMORT), RDINF RDMREC(2), RDPUSH (PSTUMP), RDINOC LICALL (STREAD), RDDAM/RDPRIN/RDRDEL +
# RDMN1(2) COMPRS (RRTREIN), INOCLIFE/INOCSPAN/RRMINK/INFCOLO/TIMEDEAD per-type tables.
# r_ann1/r_ann12 (annosus RRTREIN): RDRDEL deletes records live; RDKILL of the vacated tail slots is not zeroed by RDMORT.
# k_infk0/r_infk0: INFKILL 0 traps live FVS (rdmort.f:147 0/0, rdranp.f:86 5/0) — goldens from the private patched oracle
# (docs/patches/livecrash_rd_pkills0.patch, docs/FVS_SOURCE_BUGS.md); FVSjl had NaN PROPI / an InexactError.
# Fixtures + generator: test/fixtures/rdin_kw/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _RK_DIR = joinpath(@__DIR__, "..", "fixtures", "rdin_kw")
const _RK_VAR = Dict("ie" => FVSjl.InlandEmpire(), "bm" => FVSjl.BlueMountains())
const _RK_TABLES = ("FVS_TreeList", "FVS_RD_Sum", "FVS_RD_Beetle")
_rk_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_rk_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_rk_field(v::Integer) = string(v)
_rk_field(v::AbstractString) = String(v)
_rk_field(::Missing) = "N"

function _rk_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if !(r.name in ("CaseID", "StandID"))]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by rowid")
        SHA.update!(ctx, Vector{UInt8}(join((_rk_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _RK_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_RK_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _RK_GOLD[(String(c), String(t))] = String(h)
end
const _RK_CASES = sort(unique(first.(collect(keys(_RK_GOLD)))))
const _RK_TRE = Dict(String(a) => String(b) for (a, b) in (split(l) for l in eachline(joinpath(_RK_DIR, "trees.map")) if !isempty(strip(l))))
_rk_tre(c) = _RK_TRE[c]

@test length(_RK_CASES) == 67

# The live oracle itself moves with each keyword (a golden that equals its control would not test the port): the
# golden .sum + tables of each case vs its control's. CARRY/OPEN (no-op, rdin.f:331/:1001), WINDTHR below its stem
# threshold and TIMEDEAD without inventory stumps leave the run unchanged live.
_rk_sig(c) = (read(joinpath(_RK_DIR, "$c.sum.save"), String) |> _rk_rows,
              [get(_RK_GOLD, (c, t), "") for t in _RK_TABLES])
_rk_same(a, b) = (sa = _rk_sig(a); sb = _rk_sig(b); sa[1] == sb[1] && sa[2] == sb[2])
@testset "goldens move vs their control (live)" begin
    for v in ("ie",), c in ("k_ttd0", "k_ttdy", "k_ttda", "k_infm0", "k_infmy", "k_infma", "k_infsim", "k_infkill",
                            "k_infkilla", "k_bb1", "k_bb3", "k_bb4", "k_inocspan", "k_tdistn", "k_tdistny", "k_rrmink",
                            "k_sdirm", "k_infcolo", "k_inoclife", "k_wind", "k_pstump", "k_stread", "p_plotinf", "r_ctl")
        @test !_rk_same("$(v)_$c", "$(v)_k_ctl")
    end
    @test !_rk_same("ie_k_rrhosts", "ie_k_actl") && !_rk_same("ie_k_rrhostsa", "ie_k_actl")
    @test !_rk_same("ie_k_plread", "ie_k_plread0")
    @test !_rk_same("ie_k_dnscalc", "ie_k_dnsctl") && !_rk_same("ie_k_dnscalc2", "ie_k_dnsctl40")
    @test !_rk_same("ie_k_rrjumpb", "ie_k_jctlb")
    @test !_rk_same("ie_k_bb2", "ie_k_wind")
    @test !_rk_same("ie_r_tdead", "ie_r_ctl")
    for c in ("k_carry", "k_open", "k_windn", "k_timedead")
        @test _rk_same("ie_$c", "ie_k_ctl")
    end
    for c in ("k_bb1", "k_bb2", "k_bb3", "k_bb4", "k_wind", "k_pstump", "k_stread", "k_infcolo", "k_tdistn", "k_infkill",
              "p_plotinf", "r_ctl")
        @test !_rk_same("bm_$c", "bm_k_ctl")
    end
    @test !_rk_same("bm_k_rrhosts", "bm_k_actl") && !_rk_same("bm_r_tdead", "bm_r_ctl")
    # annosus RRTREIN: live RDRDEL deletes the records left with no RD state (54 in cycle 2)
    for v in ("ie", "bm")
        @test !_rk_same("$(v)_r_ann1", "$(v)_r_ann12")
    end
    # INFKILL 0 (goldens from the private patched oracle: the strict build traps, rdmort.f:147 / rdranp.f:86)
    for v in ("ie", "bm")
        @test !_rk_same("$(v)_k_infk0", "$(v)_k_ctl") && !_rk_same("$(v)_r_infk0", "$(v)_r_ctl")
    end
end

@testset "RDIN keywords are recognized" begin
    for c in _RK_CASES
        v = String(split(c, '_')[1])
        mktempdir() do d
            cp(joinpath(_RK_DIR, "$c.key"), joinpath(d, "$c.key"))
            cp(joinpath(_RK_DIR, _rk_tre(c) * ".tre"), joinpath(d, "$c.tre"))
            s, _ = cd(() -> FVSjl.initialize(joinpath(d, "$c.key"); variant = _RK_VAR[v]), d)
            @test isempty(s.control.unrecognized_keywords)
        end
    end
end

@testset "RDIN keywords vs live" begin
@testset "$c" for c in _RK_CASES
    v = String(split(c, '_')[1])
    mktempdir() do d
        cp(joinpath(_RK_DIR, "$c.key"), joinpath(d, "$c.key"))
        cp(joinpath(_RK_DIR, _rk_tre(c) * ".tre"), joinpath(d, "$c.tre"))
        sum_jl = cd(() -> FVSjl.run_keyfile(joinpath(d, "$c.key"); variant = _RK_VAR[v]), d)
        gold = _rk_rows(read(joinpath(_RK_DIR, "$c.sum.save"), String))
        @test length(gold) == 7
        @test _rk_rows(sum_jl) == gold
        dbo = SQLite.DB(joinpath(d, "FVSOut.db"))
        for t in _RK_TABLES
            @test _rk_hash(dbo, t) == _RK_GOLD[(c, t)]
        end
        SQLite.close(dbo)
    end
end
end
