# test_grinit_location.jl — grinit.f default stand location (TLAT/TLONG/ELEV) on every western build that sets one, vs
# the live strict oracles FVS<v>_up.
#
# Each build's grinit.f sets TLAT/TLONG (degrees) and ELEV (hundreds of ft) before the keywords; LOCATE / STDINFO (ELEV
# only when > 0) / the DB stand row override them. jl set them for CA/OC/NC/SO/WS only (lat/long) and ELEV only on the DB
# path for 7 variants, so a keyword stand without LOCATE or STDINFO elevation ran at 0/0/0: the Hopkins bioclimatic index
# of the cwcalc.f Bechtold-2004 model-2 crown widths (HI = (ELEV·100−5449)/100 + (TLAT−42.16)·4 + (−116.39+|TLONG|)·1.25)
# fell to each equation's floor clamp, and with a blank elevation every elevation term of DG / HTG / mortality was off.
# Now one table, init.jl _GRINIT_LOCATION, applied by initialize! before the keywords.
#
# Fixtures (test/fixtures/grinit_location): gen_stands.py — one record per species × DBH 0.5-24 per variant, no LOCATE,
# blank STDINFO forest/habitat/elevation, one cycle; make_goldens.py — SHA-256 of the oracle FVS_TreeList (BC:
# FVS_TreeList_Metric, metric) and FVS_Summary, every column. Before the fix, e.g. CI ran ELEV 0 vs the oracle's 50
# (every growth column off), EC/PN/WC GC, IE PM, OP MA/TO/GC CrWidth sat on the HI clamp. The same stands exposed and
# pin two forest-default fixes: BM bm_kodfor_remap (blank/unknown forest ⇒ grinit IFOR 4 = 616, not 604: R6 crown BF +
# volume equations) and CR _cr_forkod! (blank forest ⇒ the not-found trap's Cibola 303, model type 2, not IMODTY 5).
# Every variant pins its full TreeList + Summary. BC/CR/KT/OC were inventory-year-only until their location-independent
# projected-cycle residuals were fixed (BC emptied-record MCuM = WK1, CR R3 DVE power association, KT blank-forest
# IGL=2, OC regent BAL); make_goldens.py INV_ONLY keeps the ':inv' mechanism.

using Test, FVSjl, SQLite, SHA

const _GRL_DIR = joinpath(@__DIR__, "..", "fixtures", "grinit_location")
const _GRL_VARIANT = Dict("bc" => FVSjl.BritishColumbia(), "bm" => FVSjl.BlueMountains(), "ca" => FVSjl.CentralCalifornia(),
    "ci" => FVSjl.CentralIdaho(), "cr" => FVSjl.CentralRockies(), "ec" => FVSjl.EastCascades(),
    "em" => FVSjl.EasternMontana(), "ie" => FVSjl.InlandEmpire(), "kt" => FVSjl.Kootenai(), "nc" => FVSjl.Klamath(),
    "oc" => FVSjl.OregonCoast(), "op" => FVSjl.Olympic(), "pn" => FVSjl.PacificNorthwest(),
    "so" => FVSjl.SouthCentralOregon(), "tt" => FVSjl.Teton(), "ut" => FVSjl.Utah(), "wc" => FVSjl.WestCascades(),
    "ws" => FVSjl.WestSierra())
# grinit.f TLAT, TLONG, ELEV per build (the Fortran lines are cited at init.jl _GRINIT_LOCATION).
const _GRL_GRINIT = Dict("bc" => (50f0, 116f0, 38f0), "bm" => (45f0, 118f0, 45f0), "ca" => (42f0, 124f0, 35f0),
    "ci" => (44f0, 114f0, 50f0), "cr" => (38f0, 107f0, 0f0), "ec" => (47f0, 121f0, 45f0), "em" => (46f0, 111f0, 55f0),
    "ie" => (46f0, 116f0, 38f0), "kt" => (48.5f0, 116f0, 35f0), "nc" => (42f0, 123f0, 45f0), "oc" => (42f0, 124f0, 35f0),
    "op" => (46f0, 123f0, 7f0), "pn" => (46f0, 123f0, 7f0), "so" => (42f0, 121f0, 45f0), "tt" => (44f0, 111f0, 65f0),
    "ut" => (40f0, 112f0, 83f0), "wc" => (46f0, 122f0, 35f0), "ws" => (39f0, 120f0, 45f0))

_grl_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_grl_field(v::Integer) = string(v)
_grl_field(v::AbstractString) = String(v)
_grl_field(::Missing) = "N"
function _grl_hash(d, tbl, order, where = "")
    cl = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($tbl)") if r.name != "CaseID"]
    isempty(cl) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cl, ',')) from $tbl $where order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_grl_field(getproperty(r, Symbol(c))) for c in cl), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _GRL_GOLD = Tuple{String,String,String}[]   # (variant, table[:inv], sha256), in tables.sha256 order
for l in eachline(joinpath(_GRL_DIR, "tables.sha256"))
    v, t, h = split(l)
    push!(_GRL_GOLD, (String(v), String(t), String(h)))
end

@testset "grinit.f TLAT/TLONG/ELEV defaults vs FVS<v>_up (blank-location keyword stands)" begin
    # the table is the grinit.f values, and a fresh stand carries them before any keyword
    for (v, V) in _GRL_VARIANT
        s = FVSjl.StandState(V); FVSjl.init_blockdata!(s, V); FVSjl._grinit_location!(s)
        @test (v, (s.plot.latitude, s.plot.longitude, s.plot.elevation)) == (v, _GRL_GRINIT[v])
    end
    d = mktempdir()
    for v in sort(collect(keys(_GRL_VARIANT)))
        key = joinpath(d, "$v.key"); out = joinpath(d, "$v.out.db")
        cp(joinpath(_GRL_DIR, "$v.tre"), joinpath(d, "$v.tre"); force = true)
        write(key, replace(read(joinpath(_GRL_DIR, "$v.key.in"), String), "@OUT@" => out))
        cd(() -> FVSjl.run_keyfile(key; variant = _GRL_VARIANT[v]), d)
        db = SQLite.DB(out)
        gold = [g for g in _GRL_GOLD if g[1] == v]
        @test any(g -> startswith(g[2], "FVS_TreeList"), gold)
        for (_, t, h) in gold    # 'FVS_TreeList…:inv' = the inventory-year rows only (make_goldens.py INV_ONLY)
            tbl, inv = startswith(t, "FVS_TreeList") && endswith(t, ":inv") ? (t[1:end-4], true) : (t, false)
            order = startswith(tbl, "FVS_TreeList") ? "Year,TreeId,TreeIndex" : "Year"
            where = inv ? "where Year = (select min(Year) from $tbl)" : ""
            @test (v, t, _grl_hash(db, tbl, order, where)) == (v, t, h)
        end
        SQLite.close(db)
    end
end
