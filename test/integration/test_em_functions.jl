# test_em_functions.jl — the event-monitor functions (ALGEVL / EVLDX / FMEVMON) vs the strict live oracles FVS{v}_up.
#
#   sn_alg      DECADE MIN MAX BOUND MININDEX MAXINDEX LININT INDEX NORMAL RANN MOD ALOG10 SIN/COS/TAN/ARC* FRAC INT ABS,
#               SUMSTAT BCCFSP POINTID HTDIST ACORNS PARMS — values every cycle (NORMAL/RANN draw the main stream).
#   sn_err      undefined vs error branches: SUMSTAT(1,23) (1002 ⇒ COMPUTE deleted for the cycle, IF ⇒ FVS21 per EVMON
#               phase), DECADE/INDEX/MIN on phase-2 ATPA, POINTID(99), BOUND(5,1,3), LININT/MOD/divide-by-zero undefined,
#               TIME/DECADE/LININT/PARMS/NORMAL with an undefined argument, SUMSTAT(1,24−CYCLE) (per-cycle deletion).
#               + ALGCMP as compiled (B28-B61): bare operator words (`AND`, `EQ 3 4`), a COMPUTE of a logical expression
#               (XREG(1): `3 NE 4` = 3), LSTONE (`2*-3`, `2--3`, `2**-2` underflow), left-assoc `**`, compile errors
#               (parentheses, SQRT(4,9), stray ')') ⇒ FVS12.
#   sn_algnum   number tokens with an exponent / unreadable (`1E-1`, `3E`, `3NE4`) — the private FVSsn_algfix oracle.
#   sn_algexp   ALGEXP record rules: '*'/'!' comments, '&' continuation, `C 2` squeezed, a name cut to 8, `C4 =` then `6`,
#               a record without '=' skipped, an indented ` END` not ending the block.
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
#   sn_vars     DBHDIST 1-2 (OACC/OMORT), biomass/carbon vars (0 without FIAVBC), AVACC/AVMORT/MSPERIOD/AVBTPA/OLDTARG,
#               TM%* (undefined), ORG%CC/ORGAHT outside ORGANON, FISHERIN.
#   ie_bio      TREEBIO every istand/ityp/ipart + ranges/species/groups (3-arg call reads the stale XLDREG(4)), SALVVOL
#               after an FFE SALVAGE, MINSOIL/FIRE/FIREYEAR from FMCONS (SIMFIRE).
#   bm_econ     the ECON EVSET4/EVUST4 variables (DISCCOST … ECBDFT) incl. a second STRTECON.
#   sn_spm      SPMCDBH attributes 1-15 x options 0-4 (dead WK2 + previous volumes, cut WK4 in TREDEL slot order, COVOLP).
#   sn_spm2     SPMCDBH dead option forced into phase 2 in thin years: the mortality of the records that stay (docs/patches/cuts_mortality_after_cuts.patch);
#               2000 and 2010 cut, 2015 is tried and rejected (MINHARV).
#   ie_spm      SPMCDBH with mistletoe DMR (attribute 8, infected option) and a COMPRESS (PTOCFV merge).
#   ie_spm2     dead option in phase 2 + residual option on IE.
#   ne_spm      exmist.f MISGET (DMR 0 on NE) and the NE DO-220 dub DG at cycle 1 (attribute 10).
#   sn_parms    PARMS on THINBTA/THINBBA/MORTMULT/BAIMULT (OPNEWC/OPEVAL), '&' continuation, IF-block PARMS, FVS25, FVS21.
#   oc_org / op_org  ORG%CC / ORGAHT from ORGANON EXECUTE2 (CRNCLO CC, HTFORTY) with a thin.
#   oc_org40 / op_org40  the same stands all Douglas-fir and unthinned: > 40 big-6 TPA, so HTFORTY takes the TRDIFF part-class
#               cut at 40 TPA (statsorg.f:96-103) every cycle.
#   oc_h40w / op_h40w  a 1-acre fixed plot whose 1-inch classes 31/21/11 hold 20.0/20.5/30.0 big-6 TPA: the cumulative TPA
#               ends class 21 at 40.5, inside (40, 41], so the `TOTTR .GT. 40.0` test itself is pinned (FVS{oc,op}_up ORGAHT
#               135.0 = (150·20 + 120·20)/40; a 41 threshold would run on to class 11 and give 135.5).
# Also pinned: XREG persistence — an undefined operand leaves its register's stale value, and an EVLDX function's
# LAST argument is not checked for definedness (algevl.f:223), so BCCFSP(GRP1) with GRP1 an undefined user variable
# (SPGROUP read after the COMPUTE) runs on the stale 0 = all species; ALGCMP's IF check (one more relational operator
# than AND/OR, else FVS12); a COMPUTE assigning a reserved name (species code) ⇒ FVS15 and the name stays the constant.
# Goldens (make_goldens.py, FVS{sn,ie,bm,ne,oc,op}_up 2026-12-23): each .sum + SHA-256 over FVS_Compute / FVS_Summary / FVS_Error
# (every column but CaseID, full Float64 bits; FVS_Error in written order).

using Test, FVSjl, SQLite, SHA

const _EMF_DIR = joinpath(@__DIR__, "..", "fixtures", "em_functions")
const _EMF_CASES = ["sn_alg", "sn_err", "sn_args", "sn_sumstat", "sn_dist", "sn_ffe", "ie_ffe", "ie_clim", "sn_snags",
                    "ie_snags", "sn_sstage", "sn_sstage_off",
                    "sn_vars", "ie_bio", "bm_econ", "sn_spm", "sn_spm2", "ie_spm", "ie_spm2", "ne_spm", "sn_parms", "oc_org", "op_org", "oc_org40", "op_org40", "oc_h40w", "op_h40w",
                    "sn_algnum", "sn_algexp"]   # sn_algnum: goldens from the private FVSsn_algfix (exponent numbers crash the strict build)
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
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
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
    @test all(ismissing, values(_emf_col(s, "C8")))                           # BCCFSP(GRP1) before its SPGROUP: an undefined argument, no value (docs/patches/algevl_last_argument.patch)
    @test _emf_col(s, "C10")[1990] > _emf_col(s, "C3")[1990]                 # GRP2 (AB SM) after its SPGROUP: the group
    @test all(ismissing, values(_emf_col(g, "R79")))                          # BCCFSP(ZZTOP*1): the same
    @test _emf_count(k, "select count(*) from FVS_Error where Message like 'FVS21%'") > 0   # CLSPVIAB(22): no score ⇒ 1002
    @test _emf_count(g, "select count(*) from FVS_Error where Message like 'FVS12%'") == 1
    @test _emf_count(g, "select count(*) from FVS_Error where Message like 'FVS15%'") == 1   # COMPUTE SM = 7: reserved
    @test _emf_col(g, "R80")[1990] == 22.0                                    # … SM stays the species constant
    # TREEBIO (fmevmon.f FMEVTBM) incl. the 3-arg call reading the stale XLDREG(4); SALVVOL/MINSOIL/FIRE/FIREYEAR
    bio = dbs["ie_bio"]
    @test _emf_col(bio, "U4")[2000] != _emf_col(bio, "T35")[2000]            # species-group arg changes the sum
    @test _emf_col(bio, "S1")[2010] > 400 && _emf_col(bio, "S1")[2020] == 0.0  # SALVVOL only in the salvage cycle
    @test _emf_col(bio, "S3")[1990] == -1.0 && _emf_col(bio, "S3")[2010] > 60  # MINSOIL from FMCONS EVSET4(21)
    @test _emf_col(bio, "S5")[2010] == 2000.0                                  # FIREYEAR
    sv = dbs["sn_vars"]
    @test all(ismissing, values(_emf_col(sv, "T1")))                           # TM%STND: no setter (undefined)
    @test _emf_col(sv, "D1")[1995] == 5.0 && _emf_col(sv, "D5")[1995] == 4.0   # DBHDIST 1-2 (OACC/OMORT)
    ec = dbs["bm_econ"]
    @test ismissing(_emf_col(ec, "E3")[2000]) && _emf_col(ec, "E3")[2040] > 0  # FORSTVAL: EVSET4(32) only when computed
    @test _emf_col(ec, "E6")[2030] < 0 && _emf_col(ec, "E6")[2040] > 8         # IRR: below 0 while the cut of 1990 counts (docs/patches/eccalc_no_pctspec.patch), then of the next period
    # SPMCDBH attributes 7/8/10 and dead/cut/infected options
    sp = dbs["sn_spm"]
    @test _emf_col(sp, "S2")[1990] == 0.0 && _emf_col(sp, "S2")[1995] > 12     # dead: 0 in cycle 1, then WK2
    @test _emf_col(sp, "S33")[2000] > 70                                       # cut option, attribute 7 (COVOLP)
    sp2 = dbs["sn_spm2"]
    for y in (2000, 2010); @test 0 < _emf_col(sp2, "P1")[y] < _emf_col(sp2, "Q1")[y]; end      # after a cut: the dead of the records that stay
    for (p, q) in ("P1" => "Q1", "P2" => "Q2", "P4" => "Q4"); @test _emf_col(sp2, p)[2015] == _emf_col(sp2, q)[2015] > 0; end      # a rejected thinning changes nothing
    is = dbs["ie_spm"]
    @test _emf_col(is, "S17")[1990] > 3 && _emf_col(is, "S20")[1990] > 3       # DMR (attribute 8), infected option
    ne = dbs["ne_spm"]
    @test all(==(0.0), values(_emf_col(ne, "S3")))                            # exmist.f MISGET: IDMR = 0
    @test _emf_col(ne, "S4")[1990] > 0.8                                       # attribute 10 = DO-220 dub DG at cycle 1
    pa = dbs["sn_parms"]
    @test _emf_count(pa, "select count(*) from FVS_Error where Message like 'FVS25%'") == 1
    @test _emf_count(pa, "select count(*) from FVS_Error where Message like 'FVS21%'") == 1
    @test _emf_count(pa, "select RTpa from FVS_Summary where Year = 1995") > 200   # PARMS(BTPA*0.6, …) thin
    for (c, cc) in (("oc_org", 2003), ("op_org", 2000))
        @test _emf_col(dbs[c], "C1")[cc] > 30 && _emf_col(dbs[c], "C2")[cc] > 60  # ORG%CC / ORGAHT (GETORGV)
    end
    for db in values(dbs); SQLite.close(db); end
end
