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
# Byte-exact file outputs: every case's RD general reports in the .out — RDPR's summary table (rdpr.f), RRDOUT's detail
# table (rddout.f) and BBOUT's beetle table (rdbout.f), the `<case>.rdout.save` cut from the live .out — the INFSIMS
# per-simulation table RDIOUT writes to the ISDOUT unit (`<case>.isd.save`: fort.25 or the OPEN-bound file), and the
# RRECHO (rdpr.f FORMAT 4099, unit IRGEN(2)) / SMCOUT (rdsout.f, unit IMCOUT) files (`<case>.u_<file>.save`, units.map).
# k_jctl/k_rrjump: RDTRP (grincr.f:226) gates the RD tripling on the PRE-cut ITRN. e_*: annosus non-hosts (IDI = 0) read
# PAREA(0) out of bounds live (SIGFPE in e_bbas2) — e_orbb/e_bbas2 from the patched oracle. r_th25/r_th09: RDRDEL's
# ONTCUR(7) refresh feeds ESNUTR's LAUTAL removal fraction. m_ms: 4 stands — BBOUT/INFSIMS persist across stands.
# m_rr: two RRTREIN stands — patched oracle (rdprin.f HHT unassigned; stand 2 = stand 1 there but for the inventory Live_Merch_CuFt = the previous stand's WK1, rdpr.f:215).
# {ie,em,kt}_o_vanish: the 2042 RDCNTL carryover leaves /PLOT/ ITYPE = 3 (rdcntl.f DO 462); MORTS/HTGF/CROWN/REGENT keep the
# constants RCON resolved from the inventory habitat (PlotData.rcon_itype3).
# d_*: RRDOUT + DATABASE RDDETAIL ⇒ FVS_RD_Det (one block per disease type, rdpr.f:91/:107), bc_d_k_bbm the metric tables.
# Fixtures + generator: test/fixtures/rdin_kw/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _RK_DIR = joinpath(@__DIR__, "..", "fixtures", "rdin_kw")
const _RK_VAR = Dict("ie" => FVSjl.InlandEmpire(), "bm" => FVSjl.BlueMountains(), "bc" => FVSjl.BritishColumbia(),
                     "em" => FVSjl.EasternMontana(), "kt" => FVSjl.Kootenai())
const _RK_TABLES = ("FVS_TreeList", "FVS_RD_Sum", "FVS_RD_Beetle", "FVS_RD_Det",
                    "FVS_TreeList_Metric", "FVS_RD_Sum_Metric", "FVS_RD_Beetle_Metric", "FVS_RD_Det_Metric")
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
const _RK_MAP = Dict(String(f[1]) => (String(f[2]), String(f[3])) for f in (split(l) for l in eachline(joinpath(_RK_DIR, "trees.map")) if !isempty(strip(l))))
_rk_tre(c) = _RK_MAP[c][1]
_rk_isd(c) = _RK_MAP[c][2]
const _RK_UNITS = Dict{String,Vector{String}}()
for l in eachline(joinpath(_RK_DIR, "units.map"))
    isempty(strip(l)) && continue
    c, f = split(l)
    push!(get!(_RK_UNITS, String(c), String[]), String(f))
end            # the INFSIMS (ISDOUT) file the case writes, "-" when none

@test length(_RK_CASES) == 96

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
    @test !_rk_same("ie_k_rrjump", "ie_k_jctl") && !_rk_same("ie_k_jctl", "ie_k_ctl") && !_rk_same("bm_k_jctl", "bm_k_ctl")
    # AUTOES removal fraction on the RDRDEL-refreshed ONTCUR(7): both thins change the tally type live
    @test !_rk_same("ie_r_th25", "ie_r_ann1") && !_rk_same("ie_r_th09", "ie_r_ann1") && !_rk_same("ie_r_th25", "ie_r_th09")
    # annosus non-host beetle cases (e_bbas2/e_orbb patched: the strict build traps / mis-books PAREA(0))
    for v in ("ie", "bm")
        @test !_rk_same("$(v)_e_bbas", "$(v)_e_bbas2")
    end
    @test !_rk_same("ie_e_orbb", "ie_e_bbas")
    # m_rr (patched): both stands project exactly as r_ctl
    let g = _rk_rows(read(joinpath(_RK_DIR, "ie_m_rr.sum.save"), String))
        @test g[1:7] == g[8:14] == _rk_rows(read(joinpath(_RK_DIR, "ie_r_ctl.sum.save"), String))
    end
    # INFSIMS field 2 (ISDOUT) only adds the file: ie_k_isd equals plain INFSIMS 5; bm_k_isd's NINSIM moves it vs k_ctl
    @test _rk_same("ie_k_isd", "ie_k_infsim") && !_rk_same("bm_k_isd", "bm_k_ctl")
    for c in ("ie_k_isd", "ie_k_isdo", "bm_k_isd", "ie_m_ms")
        @test _rk_isd(c) != "-" && filesize(joinpath(_RK_DIR, "$c.isd.save")) > 0
    end
    # every case's live .out has a BBOUT table (m_ms: stands B and D inherit stand A's BBOUT) — except k_plread0, whose
    # RRINIT books no disease (no FVS_RD_Sum either): RDBOUT never runs; and o_vanish, whose 2003 clearcut leaves no
    # BBOUT table in the live .out
    for c in _RK_CASES
        t = read(joinpath(_RK_DIR, "$c.rdout.save"), String)
        @test occursin("KILLED BY BARK BEETLES", t) == !(c in ("ie_k_plread0", "ie_o_vanish", "em_o_vanish", "kt_o_vanish"))
        @test occursin("SUMMARY STATISTICS FOR ROOT DISEASE AREAS", t)
        @test occursin("DETAILED OUTPUT OF STAND ATTRIBUTES", t) == occursin(r"_(d_|o_echo$|o_echom$|o_vanish$|i_type$)", c)
    end
    # RDIN without a disease (no RRINIT/RRTREIN): the model runs anyway live and its tables are written; without RRTYPE both annosus types
    @test all(_RK_GOLD[("ie_$c", "FVS_RD_Sum")] != "absent" for c in ("i_type", "i_plant"))
    @test !occursin(r"\n2002 +\d+ +S ", read(joinpath(_RK_DIR, "ie_i_type.rdout.save"), String)) &&
          occursin(r"\n2002 +\d+ +S ", read(joinpath(_RK_DIR, "ie_i_plant.rdout.save"), String))
    # o_vanish: the P-type area vanishes in 2052 — rdpr.f FORMAT 2199 (area 0, the last spread rate), then RRRATE = 0
    @test occursin(r"\n2052   110    P   0    0\.00    0\.14\n", read(joinpath(_RK_DIR, "ie_o_vanish.rdout.save"), String))
    # RRECHO/SMCOUT: the files exist and differ by unit; m_ms's SMCOUT table and RRECHO file hold only stand A, the one that
    # asks for them (FVS keeps SMCOUT for stands B and D: docs/patches/extension_values_of_earlier_stand.patch)
    @test sort(collect(keys(_RK_UNITS))) == ["bc_o_echom", "em_o_vanish", "ie_m_ms", "ie_o_echo", "ie_o_echou", "ie_o_tiny",
                                            "ie_o_vanish", "kt_o_vanish"]
    for (c, fs) in _RK_UNITS, f in fs
        @test filesize(joinpath(_RK_DIR, "$c.u_$f.save")) > 0
    end
    @test count("STAND ID=", read(joinpath(_RK_DIR, "ie_m_ms.u_fort.26.save"), String)) == 1
    @test length(readlines(joinpath(_RK_DIR, "ie_m_ms.u_fort.24.save"))) == 7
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
        rep = IOBuffer()
        sum_jl = cd(() -> FVSjl.run_keyfile(joinpath(d, "$c.key"); variant = _RK_VAR[v], report = rep), d)
        gold = _rk_rows(read(joinpath(_RK_DIR, "$c.sum.save"), String))
        @test length(gold) == (c == "ie_m_ms" ? 28 : c == "ie_m_rr" ? 14 : 7)
        @test _rk_rows(sum_jl) == gold
        @test String(take!(rep)) == read(joinpath(_RK_DIR, "$c.rdout.save"), String)
        isd = _rk_isd(c)
        isd == "-" || @test read(joinpath(d, isd), String) == read(joinpath(_RK_DIR, "$c.isd.save"), String)
        for f in get(_RK_UNITS, c, String[])
            @test read(joinpath(d, f), String) == read(joinpath(_RK_DIR, "$c.u_$f.save"), String)
        end
        dbo = SQLite.DB(joinpath(d, "FVSOut.db"))
        for t in _RK_TABLES
            @test _rk_hash(dbo, t) == _RK_GOLD[(c, t)]
        end
        SQLite.close(dbo)
    end
end
end
