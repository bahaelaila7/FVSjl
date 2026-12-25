# test_kwfields.jl — keyword and StandInit fields FVSjl used to ignore or misread, vs the strict live oracles FVS{v}_up.
#
#   *_ft*       MODTYPE field 3 / StandInit FOREST_TYPE ⇒ IFORTP (> 999: every cycle, else the inventory only; a bad code FVS04):
#               growth (SN), the FFE fuel defaults (LS), AK; fortyp.f:1146-1154, dbsstandin.f:811-832
#   cr_mtdb     StandInit MODEL_TYPE ⇒ IMODTY, after FORKOD
#   ie_cl*      CLIMATE cards (clin.f): dated and every-cycle GROWMULT / MORTMULT / MXDENMLT / AUTOESTB, blank values, a species group,
#               PARMS, SETATTR, IF/THEN, a repeated attribute year (the last row stands), an unknown card ⇒ FVS01
#   *_cmp*      COMPRESS: a date inside a cycle, the target truncated, two cards out of order, target 0 (comcup.f, comprs.f)
#   *_mortgrp   MORTMULT with SPGROUP writes /MULTCM/ out of bounds (morts.f): another species' height growth and DBH window change
#   *_orgmt     ORGANON INPFILE header model type (org_intree.f:136): OC 2 runs as SWO, OP 3 = SMC
#   ie_snagclas, ie_snagwin   SNAGCLAS classes, SNAGOUT start and length (fmsout.f, fmssum.f)
#   *_mistprt   MISTPRT field 1, the least DBH of the DMR/DMI statistics (misprt.f)
#   sn_standid  StandInit STAND_ID without a STDIDENT card
#   ie_xsalv    XSALVAGE ⇒ FVS01 (keywds.f:27 spells it xSALVAGE)
#   *_sp        a stand with every species of the variant (4 measured heights each): NOHTDREG calibrates the Wykoff AA of each, then
#               PLANT of every species in cycle 2 and a THINBBA; BM/CA/EC/NC/SO also take a numeric PV_CODE (habtyp.f / hbdecd.f)
#   *_plstr     FVS_StrClass: the after-thin row of the cycle after PLANT reads the list the CUTS-entry TREDEL left (cuts.f:255-275)
#   so_cbh      SO's crown base height in the potential-fire and burn tables (fmcba/fmpofl)
#   ak_btop*    a 4-inch board top with A01DEM / A02DEM: TAB16/TAB32 read below their first word (r10volo.f:136-159)
#
# Goldens: test/fixtures/kwfields/make_goldens.py (2026-12-25): each .sum + SHA-256 of every output table.
#
using Test, FVSjl, SQLite, SHA

const _KWF_DIR = joinpath(@__DIR__, "..", "fixtures", "kwfields")
const _KWF_CASES = sort([f[1:end-7] for f in readdir(_KWF_DIR) if endswith(f, ".key.in")])
_kwf_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_kwf_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_kwf_field(v::Integer) = string(v)
_kwf_field(v::AbstractString) = String(v)
_kwf_field(::Missing) = "N"

function _kwf_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    sel = join(("\"$c\"" for c in cols), ',')
    order = table == "FVS_Error" ? "rowid" : sel
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $sel from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_kwf_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _KWF_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_KWF_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_KWF_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "keyword and database fields vs FVS{v}_up" begin
    @test !isempty(_KWF_CASES)
    d = mktempdir()
    for c in _KWF_CASES
        vc = split(c, '_')[1]; v = FVSjl.variant_from_code(uppercase(vc))
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_KWF_DIR, "$c.key.in"), String), "@OUT@" => out))
        for (src, dst) in (("$vc.tre", "$c.tre"), ("$c.tre", "$c.tre"), ("$c.inp", "$c.inp"), ("$(vc)_stands.db", "stands.db"),
                           ("$c.db", "stands.db"))
            isfile(joinpath(_KWF_DIR, src)) && cp(joinpath(_KWF_DIR, src), joinpath(d, dst); force = true)
        end
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        sv = joinpath(_KWF_DIR, "$c.sum.save")
        isfile(sv) && @test (c, _kwf_rows(sum_jl)) == (c, _kwf_rows(read(sv, String)))
        db = SQLite.DB(out)
        for (t, h) in _KWF_GOLD[c]
            @test (c, t, _kwf_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
