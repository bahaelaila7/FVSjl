# OP ORGANON VERSION 3 — the Stand Management Coop (SMC) model type (ORGINFO field 1 = 3 → IMODTY → op/sitset.f:70
# VERSION) — plus the NWO paths the SMC work exposed. Goldens: test/fixtures/op_smc/golden.txt from the live strict
# oracle FVSop_up (make_goldens.sh): every FVS_Summary row bit-exact, and a per-year SHA-1 of the full FVS_TreeList /
# FVS_CutList rows (REALs as IEEE-754 hex, so the digest is formatting-independent).
#
#   smc_*        tiered OP stands whose SMC projection differs from NWO in live FVS (16 of 30 stand×regime cells):
#                DG_SMC (ADJ groups 1/3 = 1.0), HD/HCB/MAXHCB/MCW/LCW/HLCW/CW/PM_SMC tables, PM_SMC without the NWO DF
#                form, CRNGROW without CALIB(2) (crngrow.f:77/106).
#   smcwh_/nwowh_ WH-dominant even-aged stands (PWH ≥ 0.80) ⇒ HDCALIB HT40 from F_H40 (start2.f:102-103, SITECV_F_EDIT's
#                INTEGER H1), both versions; plant_cal puts PLANT 2015 before the 2021/22 inventory (OPCYCL ⇒ cycle 1).
#   *_ccdf       clearcut (THINBBA residual 0) then PLANT DF: the empty cycles leave NBIG6=0, so dgdriv.f never books
#                the clearcut as a thinning (:254-259 GO TO 261), and ITRN=0 sets INDS(4)=INDS(11)=1 (SUBMAX every cycle).
#   *_dfoff      ORGOFF on a DF stand: every tree takes the op/morts.f RIP path; SMC swaps DF to case 4 with the PM_SMC
#                coefficients (morts.f:381-388). Live v2 ≠ v3, so the override is exercised.
using Test
using FVSjl
using FVSjl: run_keyfile, Olympic
using SQLite, DBInterface, SHA

const _SMC_FIX = joinpath(@__DIR__, "..", "fixtures", "op_smc")

_smc_enc(v) = v isa AbstractFloat ? string(reinterpret(UInt64, Float64(v)); base = 16, pad = 16) :
              (v === missing || v === nothing) ? "" : string(v)

function _smc_rows(d, sql)
    out = Vector{Vector{String}}(); cols = Symbol[]
    for r in DBInterface.execute(d, sql)
        isempty(cols) && (cols = [k for k in propertynames(r) if !(k in (:CaseID, :StandID))])
        push!(out, [_smc_enc(getproperty(r, k)) for k in cols])
    end
    return cols, out
end

function _smc_digest(db, n)
    d = SQLite.DB(db)
    lines = String[]
    _, rs = _smc_rows(d, "SELECT * FROM FVS_Summary ORDER BY Year")
    for r in rs; push!(lines, "$n|S|" * join(r, "|")); end
    tabs = Set(String(r.name) for r in DBInterface.execute(d, "SELECT name FROM sqlite_master WHERE type='table'"))
    for t in ("FVS_TreeList", "FVS_CutList")
        t in tabs || continue
        cols, rs = _smc_rows(d, "SELECT * FROM $t ORDER BY Year, TreeId")
        yi = findfirst(==(:Year), cols)
        by = Dict{String,Vector{String}}()
        for r in rs; push!(get!(by, r[yi], String[]), join(r, "|")); end
        for y in sort(collect(keys(by)); by = s -> parse(Int, s))
            push!(lines, "$n|T|$t|$y|$(length(by[y]))|" * bytes2hex(sha1(join(by[y], "\n"))))
        end
    end
    SQLite.close(d)
    return lines
end

@testset "OP ORGANON SMC (ORGINFO 3) + NWO F_H40 / clearcut / ORGOFF vs FVSop_up" begin
    golden = filter(!isempty, readlines(joinpath(_SMC_FIX, "golden.txt")))
    cases = [split(l) for l in readlines(joinpath(_SMC_FIX, "cases.txt")) if !isempty(strip(l))]
    @test length(cases) == 32
    for (n, db) in cases
        mktempdir() do dir
            src = db == "tiered" ? joinpath(_SMC_FIX, "..", "tiered", "op", "stands.db") : joinpath(_SMC_FIX, "wh_stands.db")
            cp(src, joinpath(dir, "stands.db"))
            write(joinpath(dir, n * ".key"),
                  replace(read(joinpath(_SMC_FIX, "keys", n * ".key"), String), r"^OUTDB$"m => n * ".db"))
            cd(() -> run_keyfile(n * ".key"; variant = Olympic()), dir)
            want = filter(l -> startswith(l, n * "|"), golden)
            got = _smc_digest(joinpath(dir, n * ".db"), n)
            @test !isempty(want)
            @test got == want
            got == want || @info "SMC case mismatch" n first(setdiff(got, want), 3) first(setdiff(want, got), 3)
        end
    end
end
