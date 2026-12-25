# =============================================================================
# test_canonical_multistand.jl — full FVS reference keyfiles, ALL stands/cycles, vs live
#
# The canonical FVS test keys (net01/cst01/lst01) are multi-stand REALISTIC MANAGEMENT
# scenarios written by the FVS authors — each bundles the treatments a real analyst runs:
#   stand 1  unthinned control (10-cycle projection)
#   stand 2  repeated diameter-limit thinning (THINDBH, multi-class, every-3-cycle)
#   stand 3  shelterwood prescription (THINPRSC / SPECPREF / THINBTA) + full ECON
#   stand 4  FFE fire (SIMFIRE + SNAGINIT + SALVAGE + fuel/burn/mort reports)
#   stand 5  bare-ground planting (ESTAB / PLANT, NOTREES)
#
# Running the WHOLE key through `run_keyfile` and comparing every stand × cycle against a
# freshly-relinked live binary is the strongest realistic-scenario gate: it exercises
# thinning selection, shelterwood + economics, the FFE fire/fuel/snag path, and the
# establishment/planting path in one shot, with cross-stand state-carry (REWIND) intact.
# Complements test_allspecies.jl (per-species coefficient rows) — this is per-SCENARIO.
#
# Measured 2026-12-24 vs the strict FVS{sn,ne,cs,ls}_up goldens (test/harness/gen_canonical.sh): SN 55/55, NE 50/50,
# CS 50/50, LS 50/50 rows identical in EVERY .sum field (the old per-variant tol 2/6 floors no longer apply).
# =============================================================================

using Test, FVSjl

const _CANON_DIR = joinpath(@__DIR__, "..", "fixtures", "canonical")

# parse a multi-stand .sum → Vector of (stand#, year, every whitespace field of the row).
function _canon_rows(txt::AbstractString)
    out = Tuple{Int,Int,Vector{String}}[]; si = 0
    for l in split(txt, "\n")
        if startswith(strip(l), "-999"); si += 1; continue; end
        f = split(strip(l))
        (length(f) >= 7 && tryparse(Int, f[1]) !== nothing &&
         (startswith(f[1], "19") || startswith(f[1], "20"))) || continue
        push!(out, (si, parse(Int, f[1]), String.(f)))
    end
    return out
end

# Compare jl vs live golden per stand×cycle: every .sum field of every row must be identical.
function _assert_canonical(stem::AbstractString, V; label::AbstractString)
    key = joinpath(_CANON_DIR, "$stem.key")
    golden = joinpath(_CANON_DIR, "$stem.live.sum")
    if !isfile(key) || !isfile(golden)
        @info "$stem canonical fixtures absent; skipping (run test/harness/gen_canonical.sh)"
        return
    end
    jl = cd(_CANON_DIR) do
        FVSjl.run_keyfile("$stem.key"; variant = V, output = :sum)
    end
    J = _canon_rows(jl)
    L = _canon_rows(read(golden, String))
    @test length(J) == length(L)
    Ld = Dict((s, y) => v for (s, y, v) in L)
    for (s, y, jv) in J
        haskey(Ld, (s, y)) || (@test haskey(Ld, (s, y)); continue)
        @test (label, "stand$s", y, jv) == (label, "stand$s", y, Ld[(s, y)])
    end
end

@testset "SN snt01 — full multi-stand reference scenarios (vs live FVSsn)" begin
    _assert_canonical("snt01", Southern(); label = "SN")
end

@testset "NE net01 — full multi-stand reference scenarios (vs live FVSne)" begin
    _assert_canonical("net01", Northeast(); label = "NE")
end

@testset "CS cst01 — full multi-stand reference scenarios (vs live FVScs)" begin
    _assert_canonical("cst01", CentralStates(); label = "CS")
end

@testset "LS lst01 — full multi-stand reference scenarios (vs live FVSls)" begin
    _assert_canonical("lst01", LakeStates(); label = "LS")
end
