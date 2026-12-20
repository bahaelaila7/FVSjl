# READCORD/REUSCORD (LDCOR2) in the western dgf.f variants, vs live upstream-1220 oracles (test/fixtures/readcord/PROVENANCE.toml).
# Three gaps closed together: (1) cor2_of probed s.calib and always returned 1 ⇒ the RW/RA/GS LOG(COR2) DDS terms were inert
# (nc/dgf.f:395, op/dgf.f:411+457, wc/dgf.f:378+424, …); (2) the DGCONS tail DGCON += ALOG(COR2) (ca/ec/oc/op/pn/so/wc dgf.f,
# NC nc/dgf.f:504-510) was missing ⇒ every default-equation species ignored READCORD; (3) OP red alder hard-coded LOG(1).
using Test, FVSjl
const RC_DIR = joinpath(@__DIR__, "..", "fixtures", "readcord")
_rc_rows(text) = [split(strip(ln)) for ln in split(text, '\n')
                  if (f = split(strip(ln)); length(f) >= 20 && (y = tryparse(Int, f[1])) !== nothing && y >= 1000)]
@testset "READCORD western variants vs live .sum" begin
    for sumf in sort(filter(f -> endswith(f, ".live.sum"), readdir(RC_DIR)))
        base = replace(sumf, ".live.sum" => "")
        vcode = uppercase(split(base, '_')[1])
        live = _rc_rows(read(joinpath(RC_DIR, sumf), String))
        dir = mktempdir(); key = joinpath(dir, "c.key")
        write(key, replace(read(joinpath(RC_DIR, base * ".key"), String), "@DB@" => abspath(joinpath(RC_DIR, base * ".db"))))
        jl = _rc_rows(FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(vcode)))
        @testset "$base" begin
            @test length(live) == 6
            @test length(jl) == length(live)
            for (a, b) in zip(live, jl)
                @test a[1:21] == b[1:21]
            end
        end
    end
end
