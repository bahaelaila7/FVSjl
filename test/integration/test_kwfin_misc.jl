# test_kwfin_misc.jl — keyword-reader and HABTYP error paths vs the strict live oracles FVS{v}_up.
#
#   sn_offblk   FFE / ESTAB / DM keywords OUTSIDE their FMIN / ESTAB / MISTOE block (SIMFIRE, POTFIRE, CARBREPT,
#               CARBCALC, FMORTMLT, SALVAGE, AUTALLY, NOSPROUT, INGROW, THRSHOLD, LEAVESP, MISTMULT, MISTOFF, NOAUTALY,
#               NOINGROW, NEWSPRED, DMAUTO, MISTPRT, MOISTURE, FUELMOVE, END): initre.f FNDKEY ⇒ FVS01 each, no effect
#   <v>_hab     ca/nc/so/oc/ws: STDINFO with a blank or given forest and an alpha / numeric habitat — HABTYP's KODFOR is 0
#               until a FORKOD ran and its R5HABT/PCOML text loop compares KARD2 as typed ⇒ FVS14 before PROCESS's FVS03
#   bc_hab      canada/bc/habtyp.f:173 — an unparseable BEC string (KARD(1)//KARD(2)) ⇒ FVS03
#   sn_pbkill   FMMAIN-ordered FMTRET (fmmain.f:158): PILEBURN 2000 TRMORT 10 kills FMPROB·TRMORT into FIRKIL ⇒ FMKILL WK2 =
#               MAX(MORTS, FIRKIL) (live 2000 Mort 49; the CUTS-time TPA cut gave 15), FMSCRO with YRSCYC·OLDCRW, FMCBA first
#   sn_pbkill0  the same at the inventory year (first FFE cycle: FMCBA's dead-fuel load on FMMAIN's list, then FMTRET)
#   sn_fmove0   FUELMOVE at the inventory year (FMFMOV after FMCBA's first load; WK2 = MORTS as MortPA on the seam)
#   kt_pbkill   PILEBURN 2022 TRMORT 20 + SIMFIRE 2032 (KT DSNin stand, FVS_Fuels/PotFire/SnagSum)
#   kt_pbfire   PILEBURN TRMORT 15 + SIMFIRE in the same FMMAIN (one FMCBA, pre-kill PERCOV; FIRKIL = pile + fire)
#   kt_pbkill0  inventory-year PILEBURN TRMORT 25 + FUELMOVE (KT)
#   oc_inp      ORGANON INPFILE (orin.f:400 → org_intree.f): the stand's trees from a prepared .INP file (header SITEAR/SDIDEF/
#   op_inp      INDS/IAGE/IPTINV, ACALIB records, ICR = NINT(CR·100) unconverted, a DBH-0 record screened), BAF −1 / BRK 0,
#               LNOTRE (IPTKNT 0, no FVS09) and LORGPREP (CRATET skips PREPARE: the file's ACALIB stands)
#   sn_sitetree site trees (intree.f:271-298): damage agent 28 with severity 1-4 ⇒ SITETR row (SITE INDEX/AGE flags);
#               severity 3/4 = OFF the plot ⇒ the record is not a tree (IAXE GO TO 30): plot 110's four trees all leave
#   sn_fminbad  FMIN with two names fmin.f's TABLE lacks (FUELBOGS, NOTAKEY): FNDKEY KODE=1 ⇒ FVS01 each, block goes on
#   cr_fertiliz FERTILIZ (ffert.f:148-166) on a DSNin stand: BARKS = the variant's BRATIO(ISPC,D,HT) and the YR basis —
#   ca_fertiliz CR's linear bark cache is 0 (⇒ the 0.80 floor), CA's bark is wc_bratio's power/linear per species
#   oc_fertiliz FERTILIZ on OC (ORGANON + FVS-native records, 10-yr cycles ⇒ GRADD's FINT/YR rescale): FFERT runs after MORTS
#   oc_fertiliz5 (grincr.f:574) on the pre-UPDATE DBH/HT, then UPDATE/CROWN apply the boosted DG/HTG; OC grows inline in its
#               DG driver, so organon_ffert_update! re-applies them. oc_fertiliz5: TIMEINT 5, a cycle-2 application carried
#               into cycle 3 (IFSTRT 5). op_fertiliz: OP (the shared UPDATE loop) on its largest tiered stand
# FVS_Error is compared in its INSERT order. Goldens: test/fixtures/kwfin_misc/make_goldens.py (FVS{sn,ca,nc,so,oc,op,ws,bc,kt,cr}_up
# 2026-12-23; sn_sitetree/sn_fminbad/cr_fertiliz/ca_fertiliz 2026-12-24; oc_fertiliz/oc_fertiliz5/op_fertiliz 2026-12-24 gaps-1224) — each .sum (when written) + SHA-256 of every output table.

using Test, FVSjl, SQLite, SHA

const _KWM_DIR = joinpath(@__DIR__, "..", "fixtures", "kwfin_misc")
const _KWM_CASES = sort([f[1:end-7] for f in readdir(_KWM_DIR) if endswith(f, ".key.in")])
_kwm_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_kwm_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_kwm_field(v::Integer) = string(v)
_kwm_field(v::AbstractString) = String(v)
_kwm_field(::Missing) = "N"

function _kwm_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    order = table == "FVS_Error" ? "rowid" : join(cols, ',')
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_kwm_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _KWM_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_KWM_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_KWM_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "keyword reader FVS01 + HABTYP FVS14/FVS03 + site trees + FERTILIZ vs FVS{v}_up" begin
    @test length(_KWM_CASES) == 22
    d = mktempdir()
    for c in _KWM_CASES
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_KWM_DIR, "$c.key.in"), String), "@OUT@" => out))
        isfile(joinpath(_KWM_DIR, "$c.tre")) && cp(joinpath(_KWM_DIR, "$c.tre"), joinpath(d, "$c.tre"))
        isfile(joinpath(_KWM_DIR, "$c.inp")) && cp(joinpath(_KWM_DIR, "$c.inp"), joinpath(d, "$c.inp"); force = true)
        for f in filter(endswith(".db"), readdir(_KWM_DIR))      # DSNin input databases (kt_stands.db)
            cp(joinpath(_KWM_DIR, f), joinpath(d, f); force = true)
        end
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        sv = joinpath(_KWM_DIR, "$c.sum.save")
        isfile(sv) && @test (c, _kwm_rows(sum_jl)) == (c, _kwm_rows(read(sv, String)))
        db = SQLite.DB(out)
        for (t, h) in _KWM_GOLD[c]
            @test (c, t, _kwm_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
