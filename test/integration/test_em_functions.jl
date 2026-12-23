# test_em_functions.jl — the event-monitor functions (ALGEVL / EVLDX / FMEVMON) vs the strict live oracles FVSsn_up / FVSie_up.
#
#   sn_alg      DECADE MIN MAX BOUND MININDEX MAXINDEX LININT INDEX NORMAL RANN MOD ALOG10 SIN/COS/TAN/ARC* FRAC INT ABS,
#               SUMSTAT BCCFSP POINTID HTDIST ACORNS PARMS — values every cycle (NORMAL/RANN draw the main stream).
#   sn_err      undefined vs error branches: SUMSTAT(1,23) (1002 ⇒ COMPUTE deleted for the cycle, IF ⇒ FVS21 per EVMON
#               phase), DECADE/INDEX/MIN on phase-2 ATPA, POINTID(99), BOUND(5,1,3), LININT/MOD/divide-by-zero undefined,
#               TIME/DECADE/LININT/PARMS/NORMAL with an undefined argument, SUMSTAT(1,24−CYCLE) (per-cycle deletion).
#   sn_args     every EVLDX argument-count/range error, FFE functions without FFE and CLSPVIAB without Climate (1002),
#               SPMCDBH errors, unknown names (undefined user variables with an FVS_Compute column), the ALGEVL register
#               semantics (a COMPUTE of a comparison stores XREG(1); arithmetic on a logical / NOT on a number = irc 4).
#   sn_sumstat  SUMSTAT rows (current half-row, completed previous rows), BCCFSP/ACCFSP by species/SPGROUP/all,
#               HTDIST, POINTID; IFs on HTDIST and ACCFSP scheduling thins.
#   sn_dist     DBHDIST attributes 3-13 (current, removal with DMAX, residual), STRSTAT before/after thin, ACORNS on oaks.
#   sn_ffe      FFE functions undefined in EVMON (an IF on POTFLEN never fires) and defined in FMMAIN's EVTSTV(IYR) pass:
#               date-0, dated, cycle-dated and IF-scheduled COMPUTEs; CROWNIDX/TORCHIDX/…, CARBSTAT without CARBREPT.
#   ie_ffe      western FFE (FMCFIR crown fire: POTFTYPE, POTSRATE RFINAL, CROWNIDX), CARBSTAT, SIMFIRE ⇒ FIRE/FIREYEAR,
#               IF FIRE EQ 1 firing the next cycle.
#   ie_clim     CLSPVIAB (Climate-FVS viability) incl. out-of-range/absent species; PI/QQ unknown names.
#   sn_snags    SNAGS (FMEVSNG: TPA/BA/volume, hard/soft, DBH/height windows) + DWDVAL (FMDWD CWDVOL/CWDCOV) with a
#               SIMFIRE 2000 (eastern FMSVOL).
#   ie_snags    the same on IE (western FMSVOL), SPGROUP species, every argument error, the M=1 phase gate, an IF on
#               SNAGS (undefined in EVMON ⇒ never fires).
#   sn_sstage   the SSTAGE variables BSCLASS…ANUMSS (STRCLASS): B* from SSTAGE(1), A* undefined in phase 1 and set by
#               SSTAGE(2) after the thin; IFs on them.
#   sn_sstage_off  the same without STRCLASS: every one undefined (no FVS_Compute row).
# Also pinned: XREG persistence — an undefined operand leaves its register's stale value, and an EVLDX function's
# LAST argument is not checked for definedness (algevl.f:223), so BCCFSP(GRP1) with GRP1 an undefined user variable
# (SPGROUP read after the COMPUTE) runs on the stale 0 = all species; ALGCMP's IF check (one more relational operator
# than AND/OR, else FVS12); a COMPUTE assigning a reserved name (species code) ⇒ FVS15 and the name stays the constant.
# Goldens (make_goldens.py, FVSsn_up / FVSie_up 2026-12-23): each .sum + SHA-256 over FVS_Compute / FVS_Summary / FVS_Error
# (every column but CaseID, full Float64 bits; FVS_Error in written order).

using Test, FVSjl, SQLite, SHA

const _EMF_DIR = joinpath(@__DIR__, "..", "fixtures", "em_functions")
const _EMF_CASES = ["sn_alg", "sn_err", "sn_args", "sn_sumstat", "sn_dist", "sn_ffe", "ie_ffe", "ie_clim", "sn_snags",
                    "ie_snags", "sn_sstage", "sn_sstage_off"]
const _EMF_TABLES = ["FVS_Compute" => "Year", "FVS_Summary" => "Year", "FVS_Error" => "rowid"]
_emf_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_emf_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_emf_field(v::Integer) = string(v)
_emf_field(v::AbstractString) = String(v)
_emf_field(::Missing) = "N"

function _emf_table_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_emf_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

# one column of FVS_Compute by year (missing = NULL)
function _emf_col(d, c)
    Dict(Int(r.Year) => getproperty(r, Symbol(c)) for r in SQLite.DBInterface.execute(d, "select Year, $c from FVS_Compute"))
end
_emf_count(d, sql) = first(SQLite.DBInterface.execute(d, sql))[1]

const _EMF_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_EMF_DIR, "tables.sha256"))
    c, t, h = split(l)
    _EMF_GOLD[(String(c), String(t))] = String(h)
end

@testset "event-monitor functions (ALGEVL/EVLDX/FMEVMON) vs FVSsn_up / FVSie_up" begin
    d = mktempdir()
    dbs = Dict{String,Any}()
    for c in _EMF_CASES
        v = startswith(c, "ie") ? FVSjl.InlandEmpire() : FVSjl.Southern()
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_EMF_DIR, "$c.key.in"), String), "@OUT@" => out))
        cp(joinpath(_EMF_DIR, "$c.tre"), joinpath(d, "$c.tre"))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        gold = _emf_rows(read(joinpath(_EMF_DIR, "$c.sum.save"), String))
        @test length(gold) >= 6
        @test (c, _emf_rows(sum_jl)) == (c, gold)
        db = SQLite.DB(out)
        for (t, order) in _EMF_TABLES
            @test (c, t, _emf_table_hash(db, t, order)) == (c, t, _EMF_GOLD[(c, t)])
        end
        dbs[c] = db
    end
    # non-vacuity: the measured semantics the hashes pin
    a = dbs["sn_alg"]
    @test all(!ismissing, values(_emf_col(a, "A9")))                        # NORMAL defined every cycle
    @test length(unique(values(_emf_col(a, "A10")))) == 6                     # RANN: a fresh draw each cycle
    @test _emf_col(a, "A1")[2010] == 3.0                                      # DECADE
    e = dbs["sn_err"]
    @test all(ismissing, values(_emf_col(e, "B1")))                           # SUMSTAT(1,23): error ⇒ never stored
    @test all(ismissing, values(_emf_col(e, "B13")))                          # 1/0 undefined
    @test _emf_count(e, "select count(*) from FVS_Error where Message like 'FVS21%'") == 12   # IF error per EVMON phase
    b19 = _emf_col(e, "B19")
    @test ismissing(b19[1990]) && b19[2015] == 520.0                          # SUMSTAT(1,24−CYCLE): per-cycle deletion
    @test _emf_col(e, "B5")[1990] > 500 && _emf_col(e, "B5")[2000] == 7.0     # DECADE picks ATPA, then 7
    g = dbs["sn_args"]
    @test _emf_col(g, "R65")[1990] == _emf_col(a, "A3")[1990]                 # COMPUTE X = BBA GT 50 stores XREG(1) = BBA
    @test all(ismissing, values(_emf_col(g, "R67")))                          # 5 + (BBA GT 3): stack underflow
    @test all(ismissing, values(_emf_col(g, "ZZTOP")))                        # unknown name: an undefined user variable
    @test _emf_count(g, "select count(*) from FVS_Error where Message like 'FVS21%'") == 36
    s = dbs["sn_sumstat"]
    @test _emf_col(s, "S1")[2005] == 2005.0 && _emf_col(s, "P2")[2005] == 70.0   # current row year, previous row age
    ds = dbs["sn_dist"]
    @test _emf_col(ds, "E7")[2000] > 0 && _emf_col(ds, "E7")[1995] == 0.0    # removal DBHDIST only in the thinned cycles
    @test _emf_col(ds, "K1")[1990] > 0 && _emf_col(ds, "T1")[1990] > 0        # ACORNS on the oaks, STRSTAT
    f = dbs["sn_ffe"]
    @test all(!ismissing, values(_emf_col(f, "F1")))                          # POTFLEN defined via FMMAIN's EVTSTV pass
    @test all(ismissing, values(_emf_col(f, "I1")))                           # … but an IF on it never fires
    @test count(!ismissing, values(_emf_col(f, "G1"))) == 1                   # the dated COMPUTE only in 2000
    w = dbs["ie_ffe"]
    @test _emf_col(w, "F34")[2010] == 1.0 && _emf_col(w, "X1")[2010] == 2010.0   # FIRE after the SIMFIRE cycle
    @test _emf_col(w, "F35")[2040] == 2000.0                                  # FIREYEAR
    @test _emf_col(w, "F14")[2030] == 2.0                                     # FMCFIR passive crown fire (POTFTYPE)
    k = dbs["ie_clim"]
    @test all(v -> !ismissing(v) && 0 < v < 1, values(_emf_col(k, "V1")))   # CLSPVIAB
    @test all(ismissing, values(_emf_col(k, "V4")))                           # species 99 ⇒ 1002
    n = dbs["sn_snags"]
    @test Float32(_emf_col(n, "W2")[1995]) + Float32(_emf_col(n, "W3")[1995]) == Float32(_emf_col(n, "W1")[1995]) &&
          _emf_col(n, "W3")[1995] > 0                                           # hard + soft = all (REAL*4)
    @test _emf_col(n, "W5")[2000] > 1000 && _emf_col(n, "W12")[2000] > 0      # snag volume after the fire; DWDVAL
    m = dbs["ie_snags"]
    @test _emf_col(m, "W3")[2040] > 0 && all(ismissing, values(_emf_col(m, "W17")))   # soft snags; SNAGS(4,…) error
    @test _emf_col(m, "W13")[2000] < _emf_col(m, "W1")[2000]                  # SPGROUP subset
    @test all(ismissing, values(_emf_col(m, "Y1")))                           # IF SNAGS … never fires
    ss = dbs["sn_sstage"]
    @test _emf_col(ss, "S1")[2000] == 3.0 && _emf_col(ss, "S2")[2000] == 1.0   # BSCLASS vs after-thin ASCLASS
    @test _emf_col(ss, "S7")[1990] == 75.0 && _emf_col(ss, "S11")[1990] == 2.0 # BMAXHS, BNUMSS
    @test _emf_count(dbs["sn_sstage_off"], "select count(*) from FVS_Compute") == 0
    @test _emf_col(ss, "S14")[2000] > _emf_col(ss, "S13")[2000]               # AGMD after the thin > BGMD
    @test _emf_col(w, "E5")[1990] > 0                                         # SMR (IE mistletoe ratings)
    @test _emf_col(s, "C8") == _emf_col(s, "C1")                              # BCCFSP(stale 0) = all species
    @test _emf_col(s, "C10")[1990] > _emf_col(s, "C3")[1990]                 # GRP2 (AB SM) after its SPGROUP: the group
    @test _emf_col(g, "R79")[1990] == _emf_col(s, "C1")[1990]                 # BCCFSP(ZZTOP*1): arith-undefined ⇒ XREG 0 = all
    @test _emf_count(k, "select count(*) from FVS_Error where Message like 'FVS21%'") > 0   # CLSPVIAB(22): no score ⇒ 1002
    @test _emf_count(g, "select count(*) from FVS_Error where Message like 'FVS12%'") == 1
    @test _emf_count(g, "select count(*) from FVS_Error where Message like 'FVS15%'") == 1   # COMPUTE SM = 7: reserved
    @test _emf_col(g, "R80")[1990] == 22.0                                    # … SM stays the species constant
    for db in values(dbs); SQLite.close(db); end
end
