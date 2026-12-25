# test_plotdata.jl — per-plot site data (slope, aspect, habitat, topographic position, site prep) vs the strict FVS<v>_up, for the
# three routes that fill /ESHAP/ (src/engine/plotdata.jl): db_* the tree rows of a database (dbstreesin.f:189-207), td_* tree records
# with TREEDATA field 2 (vbase/initre.f:614, intree.f:113/:199), pi_* PLOTINFO cards (esin.f option 10); decoded by ESPLT2
# (esplt2.f), read by ESTAB (estb IE/EM/KT/CI, ak, strp, ls, metric BC/ON) and written to FVS_Regen_HabType / FVS_Regen_SitePrep. ss_*:
# SETSITE's IPHAB(I)=ITYPE (grincr.f:105-107) incl. the out-of-bounds row 17 (habitat 570, CI 580). Every FVS_* table but FVS_Cases, cell
# for cell, and the exit status. Cases and generator: test/fixtures/plotdata/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _PD_DIR = joinpath(@__DIR__, "..", "fixtures", "plotdata")
const _PD_ONLY = Regex(get(ENV, "PLOTDATA_ONLY", "."))
_pd_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_pd_field(v) = v === missing ? "N" : string(v)
function _pd_hashes(path)
    isfile(path) || return Dict{String,String}()
    d = SQLite.DB(path); out = Dict{String,String}()
    for t in [String(r.name) for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table'")]
        (startswith(t, "FVS_") && t != "FVS_Cases") || continue
        cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($t)") if r.name != "CaseID"]
        ctx = SHA.SHA256_CTX()
        for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $t order by rowid")
            SHA.update!(ctx, Vector{UInt8}(join((_pd_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
        end
        out[t] = bytes2hex(SHA.digest!(ctx))
    end
    close(d)
    return out
end
const _PD_GOLD = Dict{String,Dict{String,String}}(); const _PD_RC = Dict{String,Int}()
for l in eachline(joinpath(_PD_DIR, "tables.sha256"))
    c, t, h = String.(split(l)); g = get!(_PD_GOLD, c, Dict{String,String}())
    t == "rc" ? (_PD_RC[c] = parse(Int, h)) : (g[t] = h)
end

@testset "per-plot site data vs FVS<v>_up" begin
    @test length(_PD_GOLD) == length(_PD_RC) == 108
    for c in sort(collect(keys(_PD_GOLD)))
        occursin(_PD_ONLY, c) || continue
        v = String(split(c, '_')[2])
        mktempdir() do td
            for (f, g) in (("$c.tre", "$c.tre"), ("$c.plt", "plots.plt"))
                isfile(joinpath(_PD_DIR, f)) && cp(joinpath(_PD_DIR, f), joinpath(td, g))
            end
            text = read(joinpath(_PD_DIR, "$c.key.in"), String)
            occursin("@DB@", text) && cp(joinpath(_PD_DIR, "..", "tiered", v, "stands.db"), joinpath(td, "stands.db"))
            write(joinpath(td, "$c.key"), replace(text, "@DB@" => "stands.db", "@OUT@" => "out.db"))
            st = Ref(-1)
            run() = cd(() -> FVSjl.run_keyfile("$c.key"; variant = FVSjl.variant_from_code(uppercase(v)), status = st), td)
            if _PD_RC[c] == 2                     # the Fortran runtime stops on a card it cannot read
                @test_throws "Bad value during integer read" run()
                return
            end
            run()
            got = _pd_hashes(joinpath(td, "out.db"))
            @test (c, sort(collect(keys(got)))) == (c, sort(collect(keys(_PD_GOLD[c]))))
            for (t, h) in sort(collect(_PD_GOLD[c]))
                @test (c, t, get(got, t, "absent")) == (c, t, h)
            end
            @test (c, st[]) == (c, _PD_RC[c])
        end
    end
end
