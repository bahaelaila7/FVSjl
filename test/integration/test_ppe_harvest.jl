# PPE MXHRVP multistand harvest scheduling — HVSEL bit-exact vs gfortran-16 driver-golden.
# Goldens produced by test/oracle/drivers/ppe/driver_hvsel.f (the real pristine hvsel.f linked
# over the historical FVSppe objects, bc6e2377^): each case feeds synthetic policy-1 inputs
# (priority, yield-if-selected, yield-if-not, target, EXACT flag) and dumps IHVSTA + HVPART.
using Test
using FVSjl
using FVSjl: hvsel!, hvccut, EventCtx, eval_event, parse_event_condition, lbmemr, lbunin

# One golden: (label, lprtct, target, [(priority, yield_sel, yield_notsel)...],
#             expected_status (original stand order), expected_hvpart_hex::UInt32)
const HVSEL_GOLDENS = [
    ("C1 greedy, no-partial",     false, 150.0f0,
        [(10f0,100f0,5f0),(8f0,100f0,5f0),(6f0,100f0,5f0),(4f0,100f0,5f0)],
        [3,2,2,2], 0x00000000),
    ("C2 greedy, EXACT partial",  true,  150.0f0,
        [(10f0,100f0,5f0),(8f0,100f0,5f0),(6f0,100f0,5f0),(4f0,100f0,5f0)],
        [3,4,2,2], 0x3eb33333),                       # HVPART = 0.35
    ("C3 target met by thinning", false, 10.0f0,
        [(10f0,100f0,5f0),(8f0,100f0,5f0),(6f0,100f0,5f0),(4f0,100f0,5f0)],
        [2,2,2,2], 0x00000000),
    ("C4 target 0",               false, 0.0f0,
        [(5f0,50f0,2f0),(4f0,50f0,2f0),(3f0,50f0,2f0)],
        [2,2,2], 0x00000000),
    ("C5 unsorted pri, no-part",  false, 250.0f0,
        [(6f0,100f0,5f0),(10f0,100f0,5f0),(4f0,100f0,5f0),(8f0,100f0,5f0)],
        [2,3,2,3], 0x00000000),
    ("C6 unsorted pri, partial",  true,  250.0f0,
        [(6f0,100f0,5f0),(10f0,100f0,5f0),(4f0,100f0,5f0),(8f0,100f0,5f0)],
        [4,3,2,3], 0x3ecccccd),                       # HVPART = 0.4
    ("C7 round-down at pneed=0.5", false, 160.0f0,
        [(9f0,100f0,5f0),(5f0,100f0,5f0),(1f0,100f0,5f0)],
        [3,2,2], 0x00000000),
    ("C8 tiny-yield stand skip",  false, 50.0f0,
        [(9f0,0.0000001f0,5f0),(5f0,100f0,5f0),(1f0,100f0,5f0)],
        [2,2,2], 0x00000000),
]

@testset "PPE MXHRVP — HVSEL selection bit-exact vs FVSppe driver-golden" begin
    for (label, lprtct, target, stands, exp_status, exp_hvpart) in HVSEL_GOLDENS
        n = length(stands)
        status = fill(1, n)                                   # all candidates (±1 → +1)
        priority     = Float32[s[1] for s in stands]
        yield_sel    = Float32[s[2] for s in stands]
        yield_notsel = Float32[s[3] for s in stands]
        st, hvpart = hvsel!(status, priority, yield_sel, yield_notsel, target; lprtct = lprtct)
        @testset "$label" begin
            @test st == exp_status
            @test reinterpret(UInt32, hvpart) == exp_hvpart
        end
    end
end

@testset "PPE MXHRVP — HVCCUT clearcut-condition test (hvccut.f)" begin
    # -1 iff after-thin TPA < DCTPA AND after-thin top height < DCTOP, else +1.
    @test hvccut(5f0,  20f0, 10f0, 30f0) == -1   # both below thresholds → clearcut
    @test hvccut(15f0, 20f0, 10f0, 30f0) == 1    # TPA not below → not clearcut
    @test hvccut(5f0,  40f0, 10f0, 30f0) == 1    # topht not below → not clearcut
    @test hvccut(10f0, 20f0, 10f0, 30f0) == 1    # TPA == DCTPA (strict <) → not clearcut
    @test hvccut(0.001f0, 0.001f0, 0f0, 0f0) == 1  # DEFCCUT unset (0,0) → never a clearcut
end

@testset "PPE's variables without a landscape run are 0" begin
    # evldx.f:47-52; their values in a landscape run: cases p1-p9 and the last testset of test_ppe_landscape_runs.jl
    for v in ("AVBTPA", "AVBTCUFT", "AVBMCUFT", "AVBBDFT", "AVBBA", "AVACC", "AVMORT", "TOTALWT", "OLDTARG", "MSPERIOD", "SELECTED")
        @test eval_event(parse_event_condition(v * " + 7"), EventCtx(1, 1990, nothing)) == 7f0
    end
end

@testset "RDACCESS records (sprdrd.f)" begin
    # golden: a Fortran driver of sprdrd.f and sprdis.f on fixtures/ppe/mxhrvp/rdaccess.txt; a blank distance is -99999
    get_(l, ids = String[]) = (sp = FVSjl.PpeSpace(); it = copy(l); n = FVSjl.sprdrd!(sp, 1f0, () -> isempty(it) ? nothing : popfirst!(it), ids); (sp, n))
    id(x) = rpad(x, 26)
    sp, n = get_(readlines(joinpath(@__DIR__, "..", "fixtures", "ppe", "mxhrvp", "rdaccess.txt")))
    sp.rdord = FVSjl._c26sort(sp.rdid)
    @test n == (3, 0)                                                       # -999 ended it
    @test [reinterpret(UInt32, FVSjl.sprdis(sp, id(x))) for x in ("STANDA", "STANDB", "STANDC")] == [0x42480000, 0x41f00000, 0x41200000]
    sp, n = get_([rpad("STANDA", 29) * "      50.0", rpad("STANDB", 39), "-999"])
    @test n == (2, 0) && sp.rddist == [50f0, -99999f0]
end

@testset "PPE MXHRVP — LBMEMR label-set membership (lbmemr.f/lb1mem.f) vs Fortran" begin
    # comma-space-delimited label sets; exact, length-gated membership (the candidacy test).
    @test lbmemr("ALL",    "ALL, STAND1, GROUP2") == true
    @test lbmemr("STAND1", "ALL, STAND1, GROUP2") == true
    @test lbmemr("GROUP2", "ALL, STAND1, GROUP2") == true    # last member (no trailing comma)
    @test lbmemr("X",      "ALL, STAND1")         == false
    @test lbmemr("STAND",  "ALL, STAND1")         == false   # prefix, different length → no
    @test lbmemr("ALL",    "ALL")                 == true    # single-member set
    @test lbmemr("B",      "A, B, C, D")          == true
    @test lbmemr("D",      "A, B, C, D")          == true
end

@testset "PPE MXHRVP — LBUNIN label-set union (lbunin.f) vs Fortran" begin
    @test lbunin("A, B", "C, D")   == ("A, B, C, D", 0)
    @test lbunin("A, B", "B, C")   == ("A, B, C", 0)              # dedup B
    @test lbunin("A, B, C", "A, B, C") == ("A, B, C", 0)          # full overlap
    @test lbunin("", "X, Y")       == ("X, Y", 0)                 # empty set1
    @test lbunin("P, Q", "")       == ("P, Q", 0)                 # empty set2
    @test lbunin("ALL", "STAND1, ALL, GROUP2") == ("ALL, STAND1, GROUP2", 0)
end
