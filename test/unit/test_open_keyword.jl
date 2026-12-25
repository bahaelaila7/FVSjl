# OPEN / CLOSE data-set binding (initre.f options 84/85 → base/keyopn.f, myopen.f) and TREEDATA's input unit
# (initre.f:628 ISTDAT; base/intree.f:163-178 fallback to the keyfile-base .tre for an unconnected unit).
#
# Goldens: test/fixtures/open_kw/golden.txt, generated from the live strict oracle FVScr_up by make_goldens.sh
# (FVS_Error messages + FVS_Summary rows per case). Cases:
#   ok      OPEN 55 "trees_ x.tre" (UNBLNK drops the blank) + TREEDATA 55 — no base .tre exists, so a tree list
#           can only come from the OPENed file
#   blank   OPEN with no unit ⇒ FVS04, name record still consumed (no FVS01); FVS04 opens the DBS case ⇒ the later
#           DSNOUT is refused (FVS16) and output lands in FVSOut.db
#   badstat STATUS field 7 ⇒ FVS04, unit 55 never bound ⇒ TREEDATA 55 falls back to badstat.tre
#   kcp     lower-case "nothere.kcp" is NOT a KCP extension (case-sensitive) ⇒ STATUS UNKNOWN creates it, no FVS31
#   close   CLOSE with no unit ⇒ FVS04 and unit 55 stays bound
#   unbound TREEDATA 57 with no OPEN ⇒ intree's fallback to unbound.tre
using Test
using FVSjl
using FVSjl: run_keyfile, CentralRockies
using SQLite, DBInterface

const _OPEN_FIX = joinpath(@__DIR__, "..", "fixtures", "open_kw")

function _open_rows(dir, n)
    db = isfile(joinpath(dir, n * ".db")) ? joinpath(dir, n * ".db") : joinpath(dir, "FVSOut.db")
    d = SQLite.DB(db)
    out = String[]
    for r in DBInterface.execute(d, "SELECT Message FROM FVS_Error ORDER BY rowid")
        push!(out, "$n|E|" * rstrip(r.Message))
    end
    for r in DBInterface.execute(d, "SELECT Year,Tpa,BA,SDI,TCuFt,MCuFt,BdFt,Acc,Mort FROM FVS_Summary ORDER BY rowid")
        push!(out, "$n|S|" * join((r.Year, r.Tpa, r.BA, r.SDI, r.TCuFt, r.MCuFt, r.BdFt, r.Acc, r.Mort), "|"))
    end
    SQLite.close(d)
    return out
end

@testset "OPEN/CLOSE unit binding + TREEDATA unit (keyopn.f, intree.f) vs FVScr_up" begin
    golden = filter(!isempty, readlines(joinpath(_OPEN_FIX, "golden.txt")))
    for n in ("ok", "blank", "badstat", "kcp", "close", "unbound")
        mktempdir() do dir
            cp(joinpath(_OPEN_FIX, n * ".key"), joinpath(dir, n * ".key"))
            cp(joinpath(_OPEN_FIX, "trees_x.tre"), joinpath(dir, "trees_x.tre"))
            n in ("blank", "badstat", "unbound") && cp(joinpath(_OPEN_FIX, "trees_x.tre"), joinpath(dir, n * ".tre"))
            cd(dir) do
                run_keyfile(n * ".key"; variant = CentralRockies())
            end
            want = filter(l -> startswith(l, n * "|"), golden)
            @test !isempty(want)
            @test _open_rows(dir, n) == want
            n == "kcp" && @test isfile(joinpath(dir, "nothere.kcp"))     # MYOPEN STATUS='UNKNOWN' created it
        end
    end
end
