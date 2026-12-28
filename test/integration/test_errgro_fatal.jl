# test_errgro_fatal.jl — a fatal ERRGRO(.FALSE.,n) stops the run (errgro.f:665-669: DBSERROR, then fvsSetRtnCode ⇒
# FILClose; fvs.f/main.f90 unwind and EXIT the stand loop) vs the strict live oracles FVS{sn,ie,bc}_up.
#
#   sn_c39a/b      FVS39 (algexp.f:310) — a COMPUTE name with a special character, in stand 1 (no .sum, no later stand)
#                  and in stand 2 (stand 1's .sum + Summary only)
#   sn_c39c        …then a DATABASE/DSNout to another file: never read (INITRE returns at the fatal), Cases + Error stay in out.db
#   sn_c39e        …then a STDIDENT: never read, the case keeps the stand ID it had at the fatal
#   sn_fvs38a/b    FVS38 (initre.f:330) — DESIGN IPTINV 2 but more plot ids in the tree data (sn_fvs38db: DSNin NUM_PLOTS 2,
#   sn_fvs38db     3 PLOT_IDs, sn38_stands.db); the FVS09 that follows is
#                  not in FVS_Error (DB closed)
#   sn_ev150/151   FVS10 (evif.f:51) — 150 IF events run, the 151st is fatal; sn_ev151b: an FVS12 compile-error event
#   sn_ev151b      counts toward MAXEVT (evtact.f:266)
#   sn_eof*        FVS02 at EOF inside a block: base keyword field read (opnewc.f:160), COMPUTE (algexp.f:175), IF (evcomp.f
#                  :109, with and without a trailing '&'), OPEN (keyopn.f:93), PARMS (opnewc.f), DATABASE / FMIN / ESTAB /
#                  ECON blocks — one FVS02 row, RECORDS READ as live
#   ie_eof*        FVS02 at EOF in the CLIMATE / COVER / ECON / ESTAB / FMIN / MISTOE blocks (IE)
#   bc_dmlight     FVS02 at EOF in a DMLIGHT point list (metric/newmist/misin.f:943)
#   sn_t3000       FVS13 (intree.f) — 3000 live records (MAXTRE): NUMBER READ = 3000, PLOT COUNT = 1; sn_t2999 runs;
#   sn_t2999       sn_t3001d: dead records share the MAXTRE room; sn_p501: a 501st plot (MAXPLT = 500)
#   sn_t3001d/p501 sn_t3000d: the 3000th record is dead (the check after a stored dead record)
#   sn_fm15a/b     FVS04 at projection time (fmgfmv.f:130, FUELMODL 15 = an undefined fuel model): no .sum / FVS_Summary
#   sn_fm15c       the same with SNAGSUM: the fatal year keeps its FVS_SnagSum row
#   sn_rtrich      for the stand, the per-cycle tables up to the fatal FMMAIN year (FMSSUM's year included when the fatal is
#                  FMPOFL's), no later stand; sn_fmfire: SIMFIRE in the fatal year ⇒ FMBURN's FMFINT raises it, before FMSSUM
#                  (both with CANFPROF: FMPOCR's FVS_CanProfile has the fatal year after an FMPOFL fatal, not after FMBURN's)
#   ie_eofrdin     FVS02 at EOF inside an RDIN / ORGANON block — stock FVS loops forever (rd/rdin.f:267, vorganon/orin.f:78 have
#   oc_eoforg      no return-code test after the fatal ERRGRO); the private oracle returns as FMIN/ESTAB do (livecrash_rdin_orin_eof)
#   sn_p500        500 one-tree plots, 17 identical SO growth-sample trees ⇒ CSNXX = 0 ⇒ stock SIGFPE at sn/dgdriv.f:504
#                  SLOP=CSNXY/CSNXX; private oracle: `IF(CSNXX .LE. 0.)` = the POOR SELECTION branch, SO not calibrated
#   sn_ipt495      DESIGN IPTINV 495 / 500: vbase/sdical.f:113/183 loop to NPNT+10 > MAXPLT = 500 ⇒ BAXPSP/XMAXPT overrun ⇒
#   sn_t2999i500   stock SIGSEGV (in DBSERROR's sqlite step); private oracle caps the loops at MAXPLT (livecrash_sdical_maxplt)
#   sn_t2999b40    2999 trees on one BAF-40 point: SDI/CCF/volumes overflow their I-fields and MAI its F6.1 (`******`), and the
#                  accretion is the PCTILE total of the per-record WK5 in UPDATE's IND order (18256, record-order Σ gave 18255)
#   sn_t2999b60    the same on a BAF-60 point: the 1990 mortality is OMORT(7), the PCTILE total of WK6 (53603; record-order 53604)
# Goldens: test/fixtures/errgro_fatal/make_goldens.py (FVS{sn,ie,bc}_up 2026-12-24; the cases above marked private on
# /workspace/.fvsup/tmp/fvsbug1224/FVS{ie,oc,sn}_fb1224) — each .sum, the table set, the FVS_Cases StandIDs and the SHA-256 of
# every other table.

using Test, FVSjl, SQLite, SHA

const _EGF_DIR = joinpath(@__DIR__, "..", "fixtures", "errgro_fatal")
const _EGF_CASES = sort([f[1:end-7] for f in readdir(_EGF_DIR) if endswith(f, ".key.in")])
# the .sum minus the -999 header's run date/time and version stamp
_egf_sum(t) = [occursin(r"^-999", l) ? first(split(l, r"\d\d-\d\d-\d{4}")) : rstrip(l) for l in split(t, "\n") if !isempty(strip(l))]
_egf_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_egf_field(v::Integer) = string(v)
_egf_field(v::AbstractString) = String(v)
_egf_field(::Missing) = "N"

function _egf_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    order = table == "FVS_Error" ? "rowid" : join(cols, ',')
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_egf_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _EGF_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_EGF_DIR, "tables.sha256"))
    c, t, h = split(l, ' '; limit = 3)
    push!(get!(_EGF_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "fatal ERRGRO stops the run vs FVS{v}_up" begin
    @test length(_EGF_CASES) == 44
    d = mktempdir()
    for c in _EGF_CASES
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
        cd_ = mkpath(joinpath(d, c))
        key = joinpath(cd_, "$c.key"); out = joinpath(cd_, "$c.out.db")
        write(key, replace(read(joinpath(_EGF_DIR, "$c.key.in"), String), "@OUT@" => out))
        isfile(joinpath(_EGF_DIR, "$c.tre")) && cp(joinpath(_EGF_DIR, "$c.tre"), joinpath(cd_, "$c.tre"))
        for f in filter(endswith("_stands.db"), readdir(_EGF_DIR))
            cp(joinpath(_EGF_DIR, f), joinpath(cd_, f); force = true)
        end
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), cd_)
        @test (c, _egf_sum(sum_jl)) == (c, _egf_sum(read(joinpath(_EGF_DIR, "$c.sum.save"), String)))
        db = SQLite.DB(out)
        tabs = sort([String(r.name) for r in SQLite.DBInterface.execute(db, "select name from sqlite_master where type='table'")])
        for (t, h) in _EGF_GOLD[c]
            got = t == "TABLES" ? join(tabs, '|') :
                  t == "FVS_Cases.StandID" ? join((r.StandID for r in SQLite.DBInterface.execute(db, "select StandID from FVS_Cases order by rowid")), '|') :
                  t in tabs ? _egf_table_hash(db, t) : "absent"
            @test (c, t, got) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
