# clim_iet (IE, 4 stands of one keyfile: NONE / THN1 / THN2 / THN3) vs the live FVSie_up run (2026-12-21):
#   • MGMTID (initre.f:2588-2597 `READ(IREAD,'(A4)') MGMID`, grinit.f:212 default NONE): each stand's id reaches the .sum
#     header and FVS_Cases.MgmtID (dbscase.f:257/272). jl had no MGMTID handler — every case was 'NONE' and the id record
#     was lexed as a keyword (a spurious FVS01 "INVALID KEYWORD" FVS_Error row per stand).
#   • THN1 2100: cuts.f:1532-1553 — trial thinnings that leave 0 < TREES−TCUT < 0.01 TPA remove the whole stand. jl kept
#     the 8-19" records (ATTopHt 121, TopHt 128/134 at 2110/2120, RTCuFt 0 vs 1, tree-list rows for 2110+).
#   • THN3 2010 AUTOES: esplt2.f:168-178 drops the nonstockable point (plot 7, IMC1=8 first record, esplt1.f:59-62) from the
#     establishment point list IPTIDS; jl tallied plot 7 (BA 0) instead of plot 11 (TPA 585 vs 582 at 2010).
# Goldens: test/fixtures/climate/clim_iet.live.sum (FVSie_up .sum) and clim_iet.live.treelist_counts.csv (per stand/year
# FVS_TreeList record count and ΣTPA from the live iet01_Out.db).
using Test
using FVSjl
import SQLite, DBInterface
using Printf

@testset "clim_iet multi-stand vs live (MGMTID, trivial-remainder cut, nonstockable AUTOES point)" begin
    fix = joinpath(@__DIR__, "..", "fixtures", "climate")
    dir = mktempdir()
    cp(joinpath(fix, "clim_iet.key"), joinpath(dir, "clim_iet.key"))
    cp(joinpath(fix, "clim_iet.tre"), joinpath(dir, "clim_iet.tre"))
    out = cd(dir) do
        FVSjl.run_keyfile(joinpath(dir, "clim_iet.key"); variant = FVSjl.InlandEmpire())
    end
    live = read(joinpath(fix, "clim_iet.live.sum"), String)
    hdr(t) = [split(l)[3:4] for l in split(t, '\n') if startswith(l, "-999")]       # stand id, MGMID
    rows(t) = [l for l in split(t, '\n') if (f = split(strip(l)); length(f) >= 20 && tryparse(Int, f[1]) !== nothing)]
    @test hdr(out) == hdr(live)
    @test hdr(out) == [["S248112", m] for m in ("NONE", "THN1", "THN2", "THN3")]
    lr = rows(live); jr = rows(out)
    @test length(jr) == length(lr)
    for (a, b) in zip(lr, jr)
        @test a == b
    end
    db = SQLite.DB(joinpath(dir, "iet01_Out.db"))
    tabs = Set(String(r[:name]) for r in DBInterface.execute(db, "SELECT name FROM sqlite_master WHERE type='table'"))
    @test [String(r[:MgmtID]) for r in DBInterface.execute(db, "SELECT MgmtID FROM FVS_Cases ORDER BY rowid")] ==
          ["NONE", "THN1", "THN2", "THN3"]
    @test !("FVS_Error" in tabs)                     # live writes no FVS_Error (no FVS01 from the MGMTID records)
    cases = [String(r[:CaseID]) for r in DBInterface.execute(db, "SELECT CaseID FROM FVS_Cases ORDER BY rowid")]
    got = String[]
    for (i, cid) in enumerate(cases)
        for r in DBInterface.execute(db, "SELECT Year, COUNT(*) AS n, SUM(TPA) AS t FROM FVS_TreeList WHERE CaseID = ? " *
                                         "GROUP BY Year ORDER BY Year", [cid])
            push!(got, string(i, ",", r[:Year], ",", r[:n], ",", @sprintf("%.4f", r[:t])))
        end
    end
    SQLite.close(db)
    want = readlines(joinpath(fix, "clim_iet.live.treelist_counts.csv"))[2:end]
    @test got == want
end
