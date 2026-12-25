# vie/cwcalc.f:858-859 `BAREA=BA; IF(BAREA.LE.1.) BAREA=1.` — the western crown-width library floors the stand basal
# area at 1 before every equation. CR (cr_cwcalc) and CA (ca_cwcalc) carry their own kernels and skipped the floor, so a
# stand under 1 ft²/ac BA (a sparse/young stand, or the dead records after a stand-replacing fire) got the wrong
# FVS_TreeList CrWidth. Goldens (golden.txt, make_goldens.py) from the strict oracle FVScr_up: SHA-256 of the whole
# FVS_TreeList for a 3-record 0.5-in stand (BA 0.1) and for 77916881020004M5 after a cycle-1 SIMFIRE kills every tree.
using Test, FVSjl, SQLite, SHA, DBInterface

const _CWB_FIX = joinpath(@__DIR__, "..", "fixtures", "cwcalc_bafloor")

_cwb_field(v) = v === missing || v === nothing ? "N" :
                v isa AbstractFloat ? bytes2hex(reinterpret(UInt8, [hton(Float64(v))])) : string(v)

@testset "cwcalc BAREA floor (CR) vs FVScr_up" begin
    gold = Dict(split(l)[1] => (parse(Int, split(l)[2]), split(l)[3])
                for l in readlines(joinpath(_CWB_FIX, "golden.txt")) if !isempty(strip(l)))
    for (case, files) in (("sparse", ("sparse.tre" => "sparse.tre",)), ("fire", ("fire_stands.db" => "stands.db",)))
        mktempdir() do dir
            for (a, b) in files; cp(joinpath(_CWB_FIX, a), joinpath(dir, b)); end
            write(joinpath(dir, case * ".key"), replace(read(joinpath(_CWB_FIX, case * ".key.in"), String), "@OUT@" => "o.db"))
            cd(() -> run_keyfile(case * ".key"; variant = FVSjl.CentralRockies()), dir)
            db = joinpath(dir, "o.db")
            (isfile(db) && filesize(db) > 0) || (db = joinpath(dir, "FVSOut.db"))
            d = SQLite.DB(db)
            cols = [String(r.name) for r in DBInterface.execute(d, "pragma table_info(FVS_TreeList)") if r.name != "CaseID"]
            ctx = SHA.SHA256_CTX(); n = 0
            for r in DBInterface.execute(d, "select $(join(cols, ',')) from FVS_TreeList order by Year,TreeId,TreeIndex")
                SHA.update!(ctx, Vector{UInt8}(join((_cwb_field(r[Symbol(c)]) for c in cols), "|") * "\n")); n += 1
            end
            SQLite.close(d)
            @test n == gold[case][1]
            @test bytes2hex(SHA.digest!(ctx)) == gold[case][2]
        end
    end
end
