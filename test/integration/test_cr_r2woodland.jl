# volume/NVEL/r2oldv.f region-2 woodland (Chojnacky) volumes: TCUFT = (a + b·D2H**(1./3.) + c·MSTEM)**3. — a REAL
# exponent, so gfortran calls powf(X, 3.0); jl had X·X·X, 1 ULP off on about a third of the CR Black Hills (forest 207)
# pinyon / oneseed juniper / Gambel oak records (TreeList TCuFt/MCuFt). Goldens (golden.txt, make_goldens.py) from the
# strict oracle FVScr_up: SHA-256 of the whole FVS_TreeList and FVS_Summary of 8 forest-207 FIA stands over 4 cycles.
using Test, FVSjl, SQLite, SHA, DBInterface

const _R2W_FIX = joinpath(@__DIR__, "..", "fixtures", "cr_r2woodland")

_r2w_field(v) = v === missing || v === nothing ? "N" :
                v isa AbstractFloat ? bytes2hex(reinterpret(UInt8, [hton(Float64(v))])) : string(v)

@testset "CR region-2 woodland volumes (r2oldv.f) vs FVScr_up" begin
    gold = Dict(split(l)[1] => (parse(Int, split(l)[2]), split(l)[3])
                for l in readlines(joinpath(_R2W_FIX, "golden.txt")) if !isempty(strip(l)))
    mktempdir() do dir
        cp(joinpath(_R2W_FIX, "stands.db"), joinpath(dir, "stands.db"))
        cp(joinpath(_R2W_FIX, "bh.key"), joinpath(dir, "bh.key"))
        cd(() -> run_keyfile("bh.key"; variant = FVSjl.CentralRockies()), dir)
        d = SQLite.DB(joinpath(dir, "FVSOut.db"))
        for (tb, order) in (("FVS_TreeList", "StandID,Year,TreeIndex"), ("FVS_Summary", "StandID,Year"))
            cols = [String(r.name) for r in DBInterface.execute(d, "pragma table_info($tb)") if r.name != "CaseID"]
            ctx = SHA.SHA256_CTX(); n = 0
            for r in DBInterface.execute(d, "select $(join(cols, ',')) from $tb order by $order")
                SHA.update!(ctx, Vector{UInt8}(join((_r2w_field(r[Symbol(c)]) for c in cols), "|") * "\n")); n += 1
            end
            @test n == gold[tb][1]
            @test bytes2hex(SHA.digest!(ctx)) == gold[tb][2]
        end
        SQLite.close(d)
    end
end
