# The host tables that FVS does not have (data/insect_hosts.csv): a species has the value that FVS's own tables give it in other variants, and a
# model runs in exactly the variants that have one of its host trees.
using Test, FVSjl

const _IH_V = split("AK BC BM CA CI CR EC EM IE KT NC OC OP PN SO TT UT WC WS CS LS NE SN ON")
function _ih_fia(v)
    s = FVSjl.StandState(v); FVSjl.load_species_coefficients!(s, v)
    return [strip(String(x)) for x in s.species.fia][1:FVSjl.nspecies(v)]
end

# The table where it is read by the models, by variant; `nothing` = the model does not run
_ih_mpb(v) = FVSjl.mpb_idxlp(v) == 0 ? nothing : collect(String, split(FVSjl.mpb_spm(v), ""))
const _IH_TABLES = (dfb = FVSjl.dfb_ifvssp, mpb = _ih_mpb, wsbw = FVSjl.wsbwe_ibwspm_for, biomass = FVSjl.wsbwe_ibiomp_for)
_ih_own(v) = !haskey(FVSjl._INSECT_HOSTS, v)

@testset "insect hosts" begin
    fia = Dict(v => [f == "" ? "" : lpad(f, 3, '0') for f in _ih_fia(FVSjl.variant_from_code(v))] for v in _IH_V)
    rows = [String.(split(l, ',')) for l in readlines(joinpath(@__DIR__, "..", "..", "data", "insect_hosts.csv"))[2:end]]
    @test all(r -> fia[r[1]][parse(Int, r[2])] == r[4], rows)   # one line per species, in its place
    # species that no beetle table has, or for which the root disease map of one variant says otherwise: docs/FVS_SOURCE_BUGS.md "Insect models"
    col = Dict("dfb" => 5, "mpb" => 7, "wsbw" => 8, "biomass" => 9)
    diff = Set{Tuple{String,String,String}}(); seen = 0
    for k in keys(_IH_TABLES)
        c = col[String(k)]; known = Dict{String,Set{String}}()
        for v in _IH_V
            any(r -> r[1] == v && r[c] != ".", rows) && continue
            t = _IH_TABLES[k](FVSjl.variant_from_code(v)); t === nothing && continue
            for (f, x) in zip(fia[v], t); f == "" || push!(get!(known, f, Set{String}()), x == "." ? "H" : string(x)); end
        end
        for r in rows
            (r[c] == "." || !haskey(known, r[4]) || r[4] in ("998", "999")) && continue
            seen += 1
            r[c] in known[r[4]] || push!(diff, (String(k), r[4], r[c]))
        end
    end
    @test seen > 300
    @test diff == Set{Tuple{String,String,String}}()

    has(v, codes...) = any(in(codes), fia[v])
    for v in _IH_V
        l = FVSjl.linked_insects(FVSjl.variant_from_code(v))
        @test (v, "DFB" in l) == (v, has(v, "202"))
        @test (v, "MPB" in l) == (v, has(v, "108"))
        @test (v, "DFTM" in l) == (v, has(v, "202", "015", "017", "019"))
        @test (v, "WSBW" in l) == (v, has(v, "202", "015", "017", "019", "093", "094"))
        @test (v, "BRUST" in l) == (v, has(v, "119", "129", "117", "113"))
        @test (v, FVSjl.wwpb_ppe_linked(FVSjl.variant_from_code(v))) == (v, has(v, "108", "122", "117"))
        # and the host itself is where the model looks for it
        x = FVSjl.variant_from_code(v)
        "DFB" in l && @test fia[v][FVSjl.dfb_idfspc(x)] == "202"
        "MPB" in l && @test fia[v][FVSjl.mpb_idxlp(x)] == "108"
        "DFTM" in l && @test (FVSjl.dftm_idfcod(x) == 0 ? "202" : fia[v][FVSjl.dftm_idfcod(x)]) == "202" && fia[v][FVSjl.dftm_igfcod(x)] in ("015", "017", "019")
        # (brblkdcr.f has lodgepole and ponderosa pine)
        "BRUST" in l && @test all(((i, f),) -> i == 0 || f in (v == "CR" ? ("108", "122") : ("119", "129", "117", "113")), zip(FVSjl.wpbr_brspm(x)[1], fia[v]))
        "WSBW" in l && @test all(((i, f),) -> !(i in 1:6) || f in ("015", "017", "018", "019", "202", "073", "093", "094", "096"), zip(FVSjl.wsbwe_ibwspm_for(x), fia[v]))
    end
end
