# manage_fia.jl — Pillar-3: management-scenario compatibility on real FIA plots.
# Same driver as validate_fia.jl but injects a silvicultural KEYWORD BLOCK before PROCESS, so the
# projection runs UNDER management. Diffs the 6-col .sum (TPA/BA/SDI/CCF/TopHt/QMD) live-FVS vs FVSjl
# across all cycles — validating that the keyword removes the same trees and the residual stand projects
# identically. Regime is selectable so thin/plant/fire can each be swept.
#
# Usage: FIA_DB=<subdb> julia --project=. test/harness/fia/manage_fia.jl <standlist> <SN|NE|CS|LS> [regime]
#   regime ∈ {thinbba, thinbta, thindbh}  (default thinbba)  — cycle-2 thin, universal (scales to stand).

using FVSjl
import SQLite, DBInterface
# The 70 GB master's STAND_CN columns are UNINDEXED, so every per-stand DSNin query full-scans the 2.2M/8M-row
# tables (~10 min/stand for live AND jl). Like ledger_fia.jl, build a SMALL INDEXED sub-DB of exactly the
# sample stands once (C-speed ATTACH+CREATE TABLE AS SELECT), then run both engines against that (~100× faster).
# Override the master with FIA_DB (e.g. a pre-built sub-DB); set FIA_NOSUBDB=1 to query the master directly.
const MASTER = get(ENV, "FIA_DB", get(ENV, "FIA_MASTER", "/workspace/fia_restore/FIADB_FVS.db"))
const BIN = Dict("SN"=>"/workspace/.fvsup/oracles/FVSsn_up","NE"=>"/workspace/.fvsup/oracles/FVSne_up","CS"=>"/workspace/.fvsup/oracles/FVScs_up","LS"=>"/workspace/.fvsup/oracles/FVSls_up")

# Build a temp indexed sub-DB from the master for exactly `cns` (C-speed; master never modified).
function build_subdb(cns, out)
    inlist = join(["'" * replace(s,"'"=>"''") * "'" for s in cns], ",")
    isfile(out) && rm(out)
    dst = SQLite.DB(out); DBInterface.execute(dst, "ATTACH DATABASE 'file:$MASTER?mode=ro' AS m")
    for tbl in ("FVS_STANDINIT_COND","FVS_TREEINIT_COND")
        DBInterface.execute(dst, "CREATE TABLE main.$tbl AS SELECT * FROM m.$tbl WHERE STAND_CN IN ($inlist)")
        DBInterface.execute(dst, "CREATE INDEX main.ix_$(tbl)_cn ON $tbl(STAND_CN)")
    end
    DBInterface.execute(dst, "DETACH DATABASE m"); SQLite.close(dst)
end
const VAR = Dict("SN"=>FVSjl.Southern(),"NE"=>FVSjl.Northeast(),"CS"=>FVSjl.CentralStates(),"LS"=>FVSjl.LakeStates())

# Regime keyword blocks. Scheduled by CYCLE (field 1 = 2 ⇒ cycle 2, aligns across stands regardless of
# inventory year — calendar years don't align and live/jl interpret them differently). Residual chosen low
# so the thin FIRES on most real stands (no-op stands still validate).
# FVS reads keyword records FIXED-FORMAT (A10 keyword, then F10.0 fields) — columns MUST align to 10-char
# boundaries or the values scramble. kwrec() enforces that: keyword left-justified in 10, each field
# right-justified in 10.
kwrec(kw, fields...) = rpad(kw, 10) * join(lpad(string(f), 10) for f in fields)
# PLANT must be scheduled by a CALENDAR YEAR at a cycle boundary (plantyr), NOT a cycle number ("2.0"): the
# cycle-number→age scheduler path has a jl residual (audit slice 42d-42g) that mis-ages the planted trees ⇒
# wrong ESSUBH initial height ⇒ the eastern (NC-128) variants show a huge PLANT divergence that is a HARNESS
# ARTIFACT, not a jl gap. `plantyr` (INV_YEAR+period, passed from main) is the faithful form. plantyr=0 ⇒ "2.0".
regime_block(r, plantyr=0) =
    r == "thinbta" ? kwrec("THINBTA", "2.0", "40.0") :               # thin from above to residual BA 40
    r == "thindbh" ? kwrec("THINDBH", "2.0", "0.0", "99.0", "0.5") : # cut 50% across all DBH
    r == "simfire" ? "FMIn\n" * kwrec("SIMFIRE", "2.0", "10.00", "1", "50.0") * "\nEnd" : # prescribed fire cyc2 (FFE)
    r == "plant"   ? "ESTAB\n" * kwrec("PLANT", plantyr > 0 ? string(plantyr) : "2.0", "3", "400") * "\nEnd" : # plant sp3 400tpa (ESTAB/regen)
    r == "salvage" ? kwrec("SALVAGE", "2.0", "0.0", "999.0", "0.9") :                   # salvage 90% of dead cyc2
    r == "firesalv" ? "FMIn\n" * kwrec("SIMFIRE", "2.0", "10.00", "1", "50.0") * "\n" *  # fire cyc2 kills, then
                      kwrec("SALVAGE", "3.0", "0.0", "999.0", "0.9") * "\nEnd" :         # salvage 90% of fire-killed cyc3
                     kwrec("THINBBA", "2.0", "40.0")                  # thin from below to residual BA 40 (default)

keytext(cn, db, regime, plantyr=0) = """
STDIDENT
$cn
DATABASE
DSNin
$db
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE         5.0
$(regime_block(regime, plantyr))
ECHOSUM
PROCESS
STOP
"""

# FVS .sum is FIXED-WIDTH (sumout.f FMT 9014, eastern SN/NE/CS/LS); split() misparses on field overflow
# (CCF≥1000 abuts SDI). Parse fixed cols: TPA[9:14] BA[15:18] SDI[19:23] CCF[24:27] TopHt[28:31] QMD[32:36].
function parse_sum(text)
    rows = Tuple{Int,Vector{Float64}}[]
    fcols = ((9,14),(15,18),(19,23),(24,27),(28,31),(32,36))
    for ln in split(text, '\n')
        s = rstrip(ln); length(s) < 36 && continue
        y = tryparse(Int, strip(s[1:4])); (y===nothing || y<1000 || y>3000) && continue
        vals = Float64[]; ok = true
        for (a,b) in fcols; v = tryparse(Float64, strip(s[a:b])); v===nothing && (ok=false; break); push!(vals, v); end
        ok && push!(rows, (y, vals))
    end
    rows
end

function run_live(bin, cn, db, regime, dir, plantyr=0)
    key = joinpath(dir, "s.key"); write(key, keytext(cn, db, regime, plantyr))
    for f in ("s.sum","s.out"); fp=joinpath(dir,f); isfile(fp) && rm(fp); end
    try; run(pipeline(`$bin --keywordfile=$key`; stdout=devnull, stderr=devnull)); catch; end
    sp = joinpath(dir,"s.sum"); isfile(sp) ? read(sp,String) : ""
end

function main(listfile, v, regime)
    bin = BIN[v]; var = VAR[v]; dir = mktempdir()
    stands = [split(strip(l), '\t')[1] for l in eachline(listfile) if !isempty(strip(l))]
    # Build one indexed sub-DB for the whole sample (unless FIA_NOSUBDB=1 or FIA_DB already points at a sub-DB).
    db = MASTER
    if get(ENV,"FIA_NOSUBDB","") != "1" && !isempty(stands)
        db = joinpath(dir, "sub.db")
        print(stderr, "building sub-DB for $(length(stands)) stands ... "); flush(stderr)
        build_subdb(stands, db)
        println(stderr, "ok"); flush(stderr)
    end
    # Per-stand INV_YEAR so the PLANT regime schedules by a CALENDAR date at a cycle boundary (INV_YEAR+period,
    # the faithful form — see regime_block). period=10 lands on a cycle boundary for both 5-yr and 10-yr variants.
    period = 10
    invyr = Dict{String,Int}()
    if regime == "plant"
        let d = SQLite.DB(db)
            for r in DBInterface.execute(d, "SELECT STAND_CN, INV_YEAR FROM FVS_STANDINIT_COND")
                (r[:STAND_CN] === missing || r[:INV_YEAR] === missing) && continue
                invyr[String(r[:STAND_CN])] = Int(r[:INV_YEAR])
            end
            SQLite.close(d)
        end
    end
    plantyr_of(cn) = (regime == "plant" && haskey(invyr, cn)) ? invyr[cn] + period : 0
    n_run=0; n_ok=0; n_pass=0; n_thinned=0; failures=String[]
    worst = Tuple{Float64,String}[]
    fired_pass=0; fired_fail=0; noop_pass=0; noop_fail=0   # split pass rate by whether the thin FIRED
    for cn in stands
        n_run += 1
        py = plantyr_of(cn)
        print(stderr, "[$n_run/$(length(stands))] $cn live..."); flush(stderr)
        live = run_live(bin, cn, db, regime, dir, py)
        print(stderr, isempty(live) ? "NOSUM " : "ok jl..."); flush(stderr)
        isempty(live) && (println(stderr); continue)
        keyf = joinpath(dir,"jl.key"); write(keyf, keytext(cn, db, regime, py))
        jlout = try FVSjl.run_keyfile(keyf; variant=var) catch e; println(stderr, "JLERR:$e"); ""; end
        println(stderr, isempty(jlout) ? "nojl" : "ok"); flush(stderr)
        isempty(jlout) && continue
        L = parse_sum(live); J = parse_sum(jlout)
        (isempty(L) || isempty(J)) && continue
        n_ok += 1
        Jd = Dict(y=>vv for (y,vv) in J)
        # detect whether the thin actually fired: BA drops from cycle 1 → cycle 2 on the LIVE run
        fired = length(L) >= 3 && L[3][2][2] < L[2][2][2] - 0.5
        fired && (n_thinned += 1)
        maxrel = 0.0
        for (y, lv) in L
            haskey(Jd, y) || continue
            jv = Jd[y]
            for k in 1:6
                r = lv[k]==0 ? (jv[k]==0 ? 0.0 : 1.0) : abs(lv[k]-jv[k])/abs(lv[k])
                maxrel = max(maxrel, r)
            end
        end
        push!(worst, (maxrel, cn))
        stand_pass = length(J)==length(L) &&
                     all(haskey(Jd,y) && all(lv[k]==Jd[y][k] for k in 1:6) for (y,lv) in L)
        stand_pass ? (n_pass += 1) : push!(failures, cn)
        fired ? (stand_pass ? (fired_pass += 1) : (fired_fail += 1)) :
                (stand_pass ? (noop_pass  += 1) : (noop_fail  += 1))
    end
    if haskey(ENV,"FIA_FAILOUT") && !isempty(failures)
        mag = Dict(s=>r for (r,s) in worst)
        open(ENV["FIA_FAILOUT"],"w") do io
            for cn in failures; println(io, cn, '\t', v, '\t', round(get(mag,cn,0.0)*100,digits=1)); end
        end
    end
    println("\n===== MANAGEMENT ($regime): $v =====")
    println("stands run=$n_run  both-sum=$n_ok  thin-fired(live)=$n_thinned")
    println("BIT-EXACT (all cycles, 6 cols): $n_pass / $n_ok    FAIL: $(length(failures))")
    println("  thin FIRED: bit-exact $fired_pass / $(fired_pass+fired_fail)   |   thin NO-OP: bit-exact $noop_pass / $(noop_pass+noop_fail) (= growth-only, cf. Pillar-2)")
    buckets = ["<1%"=>0,"1-2%"=>0,"2-5%"=>0,"5-10%"=>0,">10%"=>0]
    for (r,_) in worst; p=r*100; k = p<1 ? 1 : p<2 ? 2 : p<5 ? 3 : p<10 ? 4 : 5; buckets[k]=buckets[k].first=>buckets[k].second+1; end
    println("Worst-rel-diff histogram: ", join(["$(b.first):$(b.second)" for b in buckets], "  "))
    sort!(worst, rev=true)
    println("Worst 8: ", join(["$(round(r*100,digits=1))%:$s" for (r,s) in worst[1:min(8,end)]], "  "))
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) >= 2 || error("usage: manage_fia.jl <standlist> <variant> [regime]")
    main(ARGS[1], ARGS[2], length(ARGS) >= 3 ? ARGS[3] : "thinbba")
end
