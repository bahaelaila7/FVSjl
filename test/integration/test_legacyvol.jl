# test_legacyvol.jl — VOLUME/BFVOLUME field 7 off NVEL (legacy_vol.jl) vs the strict FVS<v>_up oracles, every vbase
# variant (BC and ON have their own VOLS): a legacy cubic method (CFVOL) leaves VOLS's TCF/MCF at 0 (ie/vols.f:195-208),
# a legacy board method is <v>/bfvol.f — the CUBRDS regression with the Allen-Adams-Prausa top, or METHB 5's <v>/logs.f
# log rule — behind the board gate, with BFTOPK on BFMAX = VMAX; HT2TD and FVS_InvReference's equation columns go blank
# where sitset.f leaves VEQNNC/VEQNNB blank. Cases (stand, card) in test/fixtures/legacyvol/make_goldens.py:
#   <v>_b9 / _b9s (BFVOLUME 9 = NVEL International 1/4", TVOL(10); nvel_natcrs.jl; _b9s at BFMIND 1", BFTOPD 4"),
#   <v>_c0 / _c9 (VOLUME 0 / 9), <v>_b10 / _b5 (BFVOLUME 10 / 5), <v>_c0b10, <v>_b10s/_b5s (BFMIND 1", small BFTOPD),
#   ie_c2/_c3/_b3/_b4 (remapped to 6, FVS48/47),
#   ie_dfb10 (one species). .sum rows + FVS_TreeList + FVS_InvReference hashed cell-for-cell.
#   <v>_e* (ECON per-log pricing, 10 cycles on the econ_logs stands): .sum rows + FVS_EconSummary/FVS_EconHarvestValue.
#   <v>_f0 / cr,nc,ie_f5, cr_f5sw/_f5fa/_f5df (FFE FMSVOL's own CFVOL/OCFVOL, 4 cycles): .sum rows + FVS_Carbon/FVS_SnagSum/FVS_Hrv_Carbon.
using Test, FVSjl, SQLite, SHA

const _LV_DIR = joinpath(@__DIR__, "..", "fixtures", "legacyvol")
_lv_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_lv_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_lv_field(v::Integer) = string(v)
_lv_field(v::AbstractString) = String(v)
_lv_field(::Missing) = "N"

function _lv_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_lv_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _LV_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_LV_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _LV_GOLD[(String(c), String(t))] = String(h)
end
# ECON cases (case => (variant, econ_logs stand)): the econ_logs .key with the card before ECON, its .tre, 10 cycles
const _LV_ECON = Dict(String(a) => (String(b), String(c)) for (a, b, c) in
                      (split(l) for l in eachline(joinpath(_LV_DIR, "econ_cases.txt")) if !isempty(strip(l))))
const _LV_CASES = filter(c -> isempty(get(ENV, "LV_ONLY", "")) || any(p -> startswith(c, p), split(ENV["LV_ONLY"], ',')),
                         sort(unique(first.(collect(keys(_LV_GOLD))))))

@testset "legacy volume methods" begin
isempty(get(ENV, "LV_ONLY", "")) && @test length(_LV_CASES) == 215
@testset "legacy volume methods vs live: $c" for c in _LV_CASES
    v = String(split(c, '_')[1])
    d = mktempdir()
    if haskey(_LV_ECON, c)                                   # ECON per-log pricing on an econ_logs stand
        ev, base = _LV_ECON[c]
        cp(joinpath(_LV_DIR, "$c.key"), joinpath(d, "$c.key"))
        cp(joinpath(@__DIR__, "..", "fixtures", "econ_logs", "$base.tre"), joinpath(d, "$c.tre"))
        sum_jl = cd(() -> redirect_stdout(devnull) do; FVSjl.run_keyfile("$c.key"; variant = FVSjl.variant_from_code(ev)); end, d)
        gold = _lv_rows(read(joinpath(_LV_DIR, "$c.sum.save"), String))
        @test length(gold) == 11
        @test _lv_rows(sum_jl) == gold
        dbp = isfile(joinpath(d, "$c.db")) ? joinpath(d, "$c.db") : joinpath(d, "FVSOut.db")
        dbo = SQLite.DB(dbp)
        for tab in ("FVS_EconSummary", "FVS_EconHarvestValue")
            @test _lv_hash(dbo, tab, "rowid") == _LV_GOLD[(c, tab)]
        end
        SQLite.close(dbo)
        continue
    end
    dbsrc = joinpath(_LV_DIR, "$c.db")                     # a derived one-stand DB (make_goldens.py DERIVED_DB)
    isfile(dbsrc) || (dbsrc = joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"))
    cp(dbsrc, joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_LV_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(v))
    gold = _lv_rows(read(joinpath(_LV_DIR, "$c.sum.save"), String))
    @test length(gold) == (occursin(r"_f\d", c) ? 5 : 4)
    @test _lv_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    tabs = sort([t for (cc, t) in keys(_LV_GOLD) if cc == c])
    @test length(tabs) == (occursin(r"_f\d", c) ? 3 : 2)
    for tab in tabs
        @test _lv_hash(dbo, tab, tab == "FVS_TreeList" ? "Year,TreeIndex" : "rowid") == _LV_GOLD[(c, tab)]
    end
    SQLite.close(dbo)
end
end

# ---- VOLEQNUM (vbase/initre.f option 130) — make_goldens.py's VQ section describes the cases --------------------------
# (<v>_<loc>_n*: no volume card at all)
# voleqnum_cases.txt: case, variant, LOCATION, cycles, species, cards before DATABASE, cards, cards after TREELIST[, SET list of the
# stand row: ECOREGION/STATE/STDORGCD of the METHC 10 cases] (tab-separated;
# cards joined by ';', 10-column fields by '|'); voleqnum.sha256: case, oracle exit status, .sum hash, one hash per table.
const _VQ_SZ = ((23, 14), (46, 28), (64, 33), (87, 52), (118, 61), (153, 88), (214, 97), (296, 131), (417, 163), (132, 70))
const _VQ_SZON = ((51, 5), (99, 8), (122, 10), (158, 13), (201, 15), (262, 19), (343, 23), (455, 27), (648, 33), (305, 20))   # cm / m
_vq_kw(n, f...) = rpad(n, 10) * join(lpad(string(x), 10) for x in f) * "\n"
_vq_text(cards) = isempty(cards) ? "" : join((occursin('|', c) ? _vq_kw(split(c, '|')...) : c * "\n") for c in split(cards, ';'))
_vq_key(stand, ncyc, pre, cards, tail, db, out) =
    "STDIDENT\n$stand\n" * _vq_text(pre) * "DATABASE\nDSNout\n$out\nDSNin\n$db\nStandSQL\n" *
    "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n" *
    "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\n" * _vq_kw("NUMCYCLE", "$ncyc.0") *
    _vq_text(cards) * "DATABASE\nSUMMARY\nTREELIDB\nEND\n" * _vq_kw("TREELIST", 0) * _vq_text(tail) * "ECHOSUM\nPROCESS\nSTOP\n"

# the case's one-stand DB (make_goldens.py vq_db)
function _vq_db(out, v, loc, species, setl = "")
    c = SQLite.DB(out)
    ex(q, p = ()) = [NamedTuple(r) for r in SQLite.DBInterface.execute(c, q, p)]
    src = replace(abspath(joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db")), "'" => "''")
    s = SQLite.DB(src)
    ddl = Dict(t => only([r.sql for r in SQLite.DBInterface.execute(s, "SELECT sql FROM sqlite_master WHERE name = '$t'")])
               for t in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND"))
    SQLite.close(s)
    for t in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND"); SQLite.execute(c, ddl[t]); end
    cp(src, out * ".src")                                        # a private copy: the fixture itself is never attached
    SQLite.execute(c, "ATTACH '$(out).src' AS src")
    r = ex("SELECT STAND_CN FROM src.FVS_STANDINIT_COND WHERE LOCATION = ? ORDER BY STAND_CN", (loc,))
    isempty(r) && (r = ex("SELECT STAND_CN FROM src.FVS_STANDINIT_COND ORDER BY STAND_CN"))
    cn = r[1].STAND_CN
    SQLite.execute(c, "INSERT INTO main.FVS_STANDINIT_COND SELECT * FROM src.FVS_STANDINIT_COND WHERE STAND_CN = ?", (cn,))
    SQLite.execute(c, "UPDATE main.FVS_STANDINIT_COND SET LOCATION = ?, NUM_PLOTS = 1, INV_PLOT_SIZE = 1, BASAL_AREA_FACTOR = 0, BRK_DBH = 999", (loc,))
    isempty(setl) || SQLite.execute(c, "UPDATE main.FVS_STANDINIT_COND SET $setl")
    sid = ex("SELECT STAND_ID FROM main.FVS_STANDINIT_COND")[1].STAND_ID
    sz = v == "on" ? _VQ_SZON : v in ("ut", "tt") ? _VQ_SZ[4:end] : _VQ_SZ
    n = 0
    SQLite.transaction(c) do
        for (i1, sp) in enumerate(species), (k, (d10, h)) in enumerate(sz)
            i = i1 - 1; n += 1
            ht = (h * (1000 + 17 * (i % 7)) + 500) ÷ 1000; tk = k == length(sz) || endswith(sp, '^')   # 'LP*' dead, 'LP^' top-killed
            SQLite.execute(c, "INSERT INTO main.FVS_TREEINIT_COND (STAND_CN,STAND_ID,PLOT_ID,TREE_ID,TREE_COUNT,HISTORY,SPECIES," *
                "DIAMETER,HT,HTTOPK,CRRATIO) VALUES (?,?,1,?,0.3,?,?,?,?,?,45)",
                (cn, sid, n, endswith(sp, '*') ? 6 : 1, rstrip(sp, ['*', '^']), ((d10 * (1000 + 13 * (i % 11)) + 500) ÷ 1000) / 10.0, ht, tk ? (ht * 7 + 5) ÷ 10 : missing))
        end
    end
    SQLite.close(c); rm(out * ".src")
    return cn
end

const _VQ_GOLD = Dict(String(split(l)[1]) => String.(split(l)[2:end]) for l in eachline(joinpath(_LV_DIR, "voleqnum.sha256")))
const _VQ_CASES = [c for c in split.(eachline(joinpath(_LV_DIR, "voleqnum_cases.txt")), '\t') if
                   isempty(get(ENV, "LV_ONLY", "")) || any(p -> startswith(c[1], p), split(ENV["LV_ONLY"], ','))]
@testset "VOLEQNUM vs live" begin
isempty(get(ENV, "LV_ONLY", "")) && @test length(_VQ_CASES) == length(_VQ_GOLD) == 615
@testset "VOLEQNUM vs live: $(c[1])" for c in _VQ_CASES
    case, v, loc, ncyc, species, pre, cards, tail = String.(c[1:8])
    d = mktempdir()
    db = joinpath(d, "stands.db"); out = joinpath(d, "out.db"); key = joinpath(d, "$case.key")
    cn = _vq_db(db, v, parse(Int, loc), split(species), length(c) > 8 ? c[9] : "")
    write(key, _vq_key(cn, ncyc, pre, cards, tail, db, out))
    rows = _lv_rows(FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(v)))
    gold = _VQ_GOLD[case]
    @test length(rows) == parse(Int, ncyc) + 1
    @test bytes2hex(SHA.sha256(join(rows, '\n') * "\n")) == gold[2]
    dbo = SQLite.DB(out)
    on = v == "on"                                               # ON's tables are the metric ones
    @test _lv_hash(dbo, on ? "FVS_TreeList_East_Metric" : "FVS_TreeList", "Year,TreeIndex") == gold[3]
    @test _lv_hash(dbo, "FVS_InvReference", "rowid") == gold[4]
    if !isempty(tail)
        @test _lv_hash(dbo, on ? "FVS_Carbon_Metric" : "FVS_Carbon", "rowid") == gold[5]
        @test _lv_hash(dbo, on ? "FVS_SnagSum_Metric" : "FVS_SnagSum", "rowid") == gold[6]
    end
    SQLite.close(dbo)
    rm(d; recursive = true)
end
end

# ---- NVEL kernels vs VOLINITNVB alone (make_goldens.py SET=kernel, nvel_driver.f) -------------------------------------
# nvel_kernel.sha256: family region forest prefix species rows hash; the grid is make_goldens.py's kern_rows.
const _KD10 = (9, 10, 23, 36, 40, 41, 47, 50, 51, 59, 60, 61, 69, 70, 76, 83, 90, 91, 96, 104, 110, 118, 130, 149, 160, 177, 200, 210, 211,
               236, 265, 297, 330, 360, 361, 409, 410, 452)
function _kern_row(fam, reg, forest, e, d, h, top, stump, prod01, bf, sp; tops = top == 0f0 ? 0f0 : 4f0,
                   fclass = startswith(fam, "dfc") ? parse(Int, SubString(fam, 4)) : 78)
    F = FVSjl
    if fam == "dve" || startswith(fam, "dfc")
        return F.r9_dvee_call(F._r9_veq(e), e, forest, d, h, prod01, top, tops; bfpflg = bf, spflg = sp, live = true, bark = 0.9f0,
                              fclass = fclass)
    elseif fam == "clk"
        scr, v4, v7, itl, h1, h2 = F.r8clark_old(e, d, h, top, stump, prod01; bfpflg = bf, spflg = sp)
        return (0f0, forest == 8 ? itl : scr, v4, v7, itl, h1, h2)
    elseif fam == "trf"
        v = F.nvel_tarif(e, d, h, top); return (v.v1, v.v2, v.v4, v.v7, v.v10, v.ht1, 0f0)
    end
    it = Ref(0f0); ht = zeros(Float32, 2)
    if fam == "beh"
        v1, v2, v4, ht[1] = F.r6_behre_vol(d, h, 0.9f0, 80, 0f0, nothing, nothing; mtopp = top, intl = it,
                                           zone = startswith(e, "632") ? 2 : 1, pnwfix = startswith(e, "628"))
    elseif fam == "ak"
        s = SubString(e, 8, 10); g = SubString(e, 1, 3); l32 = SubString(e, 2, 3) in ("61", "62", "32"); a02 = g == "A02"
        m = (dbhmin = 0f0, topd = top, bfmind = bf ? 0f0 : Inf32, bftopd = top, stump = 1f0, bfstump = 1f0)
        rg = F._ak_vol_region(1000 + forest)
        if SubString(e, 4, 6) == "DEM" && g in ("A01", "A02")
            v1, v4, v2 = F._ak_dem_vol(1, d, h, m, 0.9f0; a02 = a02, intl = it)
        elseif SubString(e, 4, 6) in ("CUR", "DEM")
            v1, v4, v2 = F._ak_cur_vol(1, d, h, m, 0.9f0; ht2td = ht, rg = rg, intl = it, k = F._r10_kind(s), l32 = l32)
        else
            jsp = s == "042" ? 31 : s == "242" ? 32 : s == "098" ? (a02 ? 35 : 33) : (a02 ? 36 : 34)
            v1, v4, v2 = F._ak_f32_vol(1, jsp, d, h, m, 0.9f0; ht2td = ht, rg = rg, intl = it, l32 = SubString(e, 4, 5) == "F3" || l32)
        end
    else
        cor, opt = F._west_logrule(reg)
        v1, v4, v2 = fam == "cz" ? F.nvel_cz2_vol(e, d, h; mtopp = top, stump = 1f0, ht2td = ht, opt = opt, cor = cor, intl = it) :
            F.nc_wo2w_vol(e, d, h; mtopp = top, bftop = top, stump = 1f0, bfstmp = 1f0, ht2td = ht, opt = opt, cor = cor, intl = it)
    end
    return (v1, v2, v4, 0f0, it[], ht[1], 0f0)
end
function _kern_check(l)
    fam, reg, forest, pre, xs, n, gold = split(l); io = IOBuffer(); rows = 0; f = parse(Int, forest); r = parse(Int, reg)
    big = fam == "dve" || fam == "clk" || startswith(fam, "dfc"); s2 = fam == "clk" ? 0.5f0 : 1f0
    for (i, x) in enumerate(split(xs, ',')), k in (big ? (1 + (i - 1) % 4 : 4 : 38) : (1:38))
        d10 = _KD10[k]; d = Float32(d10 / 10); e = String(pre * x)
        for h in (17, 8 + d10 * 26 ÷ 100, 8 + d10 * 36 ÷ 100, 8 + d10 * 47 ÷ 100, 8 + d10 * 9 ÷ 10)[(d10 <= 70 ? 1 : 2):(fam == "clk" && d10 <= 90 ? 5 : 4)]
            for (prod01, top, bf, sp, st) in (big ? ((false, 4f0, false, false, s2), (true, d10 < 90 ? 7.6f0 : 9f0, true, true, 1f0), (true, 9f0, true, false, 1f0),
                                                     (true, 6f0, false, true, 1f0), (true, 0f0, true, true, 1f0)) : ((false, 4.5f0, false, false, 1f0), (true, 6f0, true, false, 1f0)))
                v = _kern_row(fam, r, f, e, d, Float32(h), top, st, prod01, bf, sp); rows += 1
                for q in 1:7
                    w = !bf && (q == 2 || q == 5) ? 0x00000000 : reinterpret(UInt32, v[q] + 0f0)
                    q > 1 && write(io, ' '); write(io, uppercase(string(w; base = 16, pad = 8)))
                end
                write(io, '\n')
            end
        end
    end
    haskey(ENV, "LV_KEEP") && write(joinpath(ENV["LV_KEEP"], "$(fam)_$(reg)_$(forest)_$pre.jl"), copy(io.data)[1:io.size])
    return rows == parse(Int, n) && bytes2hex(SHA.sha256(take!(io))) == gold
end
@testset "NVEL kernels vs the driver" begin
    @testset "$(join(split(l)[1:4], ' '))" for l in eachline(joinpath(_LV_DIR, "nvel_kernel.sha256"))
        @test _kern_check(l)
    end
end
@testset "NVEL kernels vs the driver, single trees at their limits: $(l[1:19])" for l in eachline(joinpath(_LV_DIR, "nvel_points.tsv"))
    c = split(l, '\t'); f32(k) = parse(Float32, c[k])
    v = _kern_row(c[1], c[1] == "clk" ? 8 : 9, parse(Int, c[2]), String(c[3]), f32(4), f32(5), f32(6), f32(12), c[9] == "01", c[10] == "1", c[11] == "1";
                  tops = f32(7), fclass = parse(Int, c[8]))
    w = [c[10] == "0" && q in (2, 5) ? 0x00000000 : reinterpret(UInt32, v[q] + 0f0) for q in 1:7]
    @test uppercase.(string.(w; base = 16, pad = 8)) == split(c[13])
end

@testset "Numbers without a volume to match" begin
    @test_throws ErrorException FVSjl.r9_dvee_call(FVSjl._r9_veq("C00DVEE315"), "C00DVEE315", 5, 14f0, 70f0, true, 9f0, 4f0; bfpflg = true, spflg = true,
                                                   live = true, bark = 0.9f0, fclass = 78)                 # honer.f:270
    @test_throws ErrorException FVSjl._voleq_require_ported(FVSjl.InlandEmpire(), "100JB2W202")            # profile.f:1403
    @test FVSjl._voleq_require_ported(FVSjl.InlandEmpire(), "632BEHW202") === nothing
end

# ---- FORTYP's decision tree vs vbase/fortyp.f alone (make_goldens.py SET=fortyp, fortyp_driver.f; stands as in its ft_stands) ----
const _FT_VAL = (0.4f0, 1f0, 2.5f0, 3f0, 5f0, 7.3f0, 10f0, 10.1f0, 12.3f0, 20f0, 25f0, 33.3f0, 50f0, 61.7f0)
const _FT_SOFT = (1:58, 60:60, 62:79, 161:162); const _FT_HARD = (81:153, 156:160, 201:210, 180:180)
const _FT_OAK = (81, 82, 83, 84, 86, 88, 89, 92, 93, 101, 106, 113, 120, 125, 201, 202, 203, 204, 206, 207)
const _FT_ELM = (91, 97, 100, 104, 115, 116, 118, 123, 129, 130, 131, 135, 137, 208)
function _ft_block(var::String, block::Int)
    x = 7919 * (block + 1)
    r(m) = (x = (x * 1103515245 + 12345) % 2^31; (x >> 12) % m)
    s = zeros(Float32, 210); out = Int[]
    for _ in 1:5000
        fill!(s, 0f0)
        g = r(210); k = 1 + r(8); near = r(3)
        for i in 1:k
            j = i == 1 ? g : near == 0 ? r(210) : mod(g + r(17) - 8, 210)
            s[j + 1] = _FT_VAL[r(14) + 1]
        end
        if block >= 20
            q = Float32[parse(Float32, string(round(0.1 * (1 + r(400)); digits = 1))) for _ in 1:(3 + r(6))]
            fill!(s, 0f0)
            for v in q; s[1 + r(58)] = v; end
            for v in Iterators.reverse(q); s[81 + r(73)] = v; end
        end
        if block >= 30
            q = Int[1 + r(400) for _ in 1:(3 + r(6))]
            fill!(s, 0f0)
            for (side, qq) in enumerate((q, reverse(q))), (i, v) in enumerate(qq)
                gs = block < 40 ? (_FT_SOFT, _FT_HARD)[side][r(4) + 1] : (_FT_OAK, _FT_ELM)[side]
                s[gs[1 + r(length(gs))]] = parse(Float32, string(round(0.1 * v - 0.001 * (block >= 40 && side == 2 && i == 1); digits = 3)))
            end
        end
        kod = (0, 118, 505, 60505, 5050101, 80104)[r(6) + 1]; st = (1, 6, 53)[r(3) + 1]; cty = (0, 15, 7)[r(3) + 1]
        lat = (0f0, 40f0, 35f0, 43f0)[r(4) + 1]; lon = (0f0, 124f0, 120f0, 126f0)[r(4) + 1]
        push!(out, FVSjl._fortyp(s, var, kod, st, cty, lat, lon))
    end
    haskey(ENV, "LV_KEEP") && write(joinpath(ENV["LV_KEEP"], "$(var)_$block.jl"), join(out, '\n') * '\n')
    return bytes2hex(SHA.sha256(join(out, ' ')))
end
@testset "FORTYP vs the driver: $var" for var in ("SN", "IE")
    for l in eachline(joinpath(_LV_DIR, "fortyp.sha256"))
        v, b, _, gold = split(l)
        v == var && @test _ft_block(var, parse(Int, b)) == gold
    end
end

# ---- FMCROWW alone (make_goldens.py SET=fmcroww, fmcroww_driver.f; the trees of its crw_rows) ----
const _CW_D = (0.1f0, 0.4f0, 0.5f0, 0.7f0, 1f0, 1.3f0, 1.9f0, 2f0, 2.4f0, 3f0, 3.6f0, 4f0, 4.7f0, 5f0, 5.3f0, 6.1f0, 7.7f0, 8.2f0, 9.9f0, 11.6f0, 13.4f0,
               16.8f0, 20.1f0, 24.7f0, 31.3f0, 39.9f0, 40f0, 46.5f0)
@testset "FMCROWW vs the driver" begin
    for l in eachline(joinpath(_LV_DIR, "fmcroww.sha256"))
        g, n, gold = split(l); spi = parse(Int, g); out = String[]
        add(d, h, ic, hp, sg) = for x in FVSjl.cr_crownw(spi, d, Float32(h), 0, ic, hp, sg)
            push!(out, uppercase(string(reinterpret(UInt32, x === -0f0 ? 0f0 : x); base = 16, pad = 8)))
        end
        for (i, d) in enumerate(_CW_D), h in (4 + i, 7 + 2i, 14 + 3i, 22 + 4i, 150), ic in (5, 23, 48, 95), hp in (31f0, 60f0, 87.5f0)
            add(d, h, ic, hp, 0.0175f0)
        end
        spi == 22 && for i in 30:99, h in 6:4:62, sg in (0.01996f0, 0.0231f0, 0.0175f0)
            add(Float32(i / 10), h, 48, 60f0, sg)
        end
        @test length(out) == 6 * parse(Int, n) && bytes2hex(SHA.sha256(join(out, ' '))) == gold
    end
end

# fmsnft.f:75-88 / fmcsft.f:70-83: ATAVH (not AVH) above 50 / 30 ft with stocking class 3 or more; stkval.f ISTCL limits
@testset "FFE forest type and stocking class limits" begin
    for v in (FVSjl.Southern(), FVSjl.CentralStates())
        s = FVSjl.StandState(v); s.plot.avg_height = 99f0
        ft(t, c, h) = (s.plot.forest_type = t; s.plot.stocking_class = c; s.plot.at_avg_ht = h; FVSjl.ffe_forest_type(s))
        @test (ft(162, 3, 50f0), ft(162, 3, 50.01f0), ft(162, 2, 51f0), ft(161, 3, 51f0)) == (0, 5, 0, 0)
        @test (ft(501, 3, 30f0), ft(501, 3, 30.01f0), ft(503, 2, 31f0), ft(503, 3, 31f0)) == (1, 6, 1, 6)
    end
    @test FVSjl._stocking_class.((100.01f0, 100f0, 99.99f0, 60f0, 59.9f0, 35f0, 34.9f0, 10f0, 9.9f0)) == (1, 0, 2, 2, 3, 3, 4, 4, 5)
end

# INTL14 (volume/NVEL/scrib.f:196-263): values printed by the Fortran routine compiled alone, at the JJJ = 24/25 and 74/75
# rounding boundaries (…10+2.4x → …10, +2.5 → …5, +7.4x → …5, +7.5 → next 10), the 4" floor and the 7.5 bf floor.
@testset "GETFCLASS above 40.9 in (formclas.f:101; Malheur WL)" begin
    fc(d) = FVSjl.nvel_getfclass("616BEHW073", 4, d)
    @test (fc(20.9f0), fc(21f0), fc(40.9f0), fc(40.95f0)) == (79, 80, 82, 77)
end

@testset "INTL14 rounding boundaries" begin
    for (dib, len, bf) in ((5.69f0, 14f0, 10f0), (5.7f0, 14f0, 15f0), (6.43f0, 14f0, 15f0), (6.44f0, 14f0, 20f0),
                           (8.18f0, 14f0, 30f0), (8.19f0, 14f0, 35f0), (8.68f0, 14f0, 35f0), (8.69f0, 14f0, 40f0),
                           (4.82f0, 14f0, 10f0))
        @test FVSjl.nvel_intl14(dib, len) == bf
    end
    @test FVSjl.nvel_intl14(3.99f0, 16f0) == 0f0
end

@testset "ON volume methods: compute_volumes! does not allocate" begin
    for c in (c for c in _VQ_CASES if c[1] in ("on_909_def", "on_909_c6b6_0", "on_909_c5_0", "on_909_c1b1_0", "on_909_q6_0"))
        d = mktempdir(); db = joinpath(d, "s.db")
        cn = _vq_db(db, c[2], parse(Int, c[3]), split(c[5]))
        write(joinpath(d, "c.key"), _vq_key(cn, c[4], c[6], c[7], c[8], db, joinpath(d, "o.db")))
        s = first(FVSjl.each_stand(joinpath(d, "c.key"); variant = FVSjl.variant_from_code("on")))
        FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s); FVSjl.compute_volumes!(s)
        @test s.trees.n == 360 && minimum(@allocated(FVSjl.compute_volumes!(s)) for _ in 1:3) == 0
    end
end

# canada/bc/initre.f:3278-3433: BC reads CFVOLEQU / BFVOLEQU and their two coefficient records too, but its Kozak CFVOL does
# not use them: FVSbc_up gives the same tables with and without the cards (MEASURED), here the committed live .sum.
@testset "BC CFVOLEQU / BFVOLEQU: records read, no effect" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "tiered", "bc"); d = mktempdir()
    cp(joinpath(dir, "stands.db"), joinpath(d, "stands.db"))
    card(kw) = rpad(kw, 10) * lpad("ALL", 10) * lpad("1.0", 10) * lpad("40.0", 10) * "\n" * (join(lpad.(string.(1.0:7.0), 10)) * "\n")^2
    key = replace(read(joinpath(dir, "Fir.20_none.key"), String), "NUMCYCLE" => card("CFVOLEQU") * card("BFVOLEQU") * "NUMCYCLE",
                  "\nstands.db" => "\n" * joinpath(d, "stands.db"), "\nout.db" => "\n" * joinpath(d, "out.db"))
    write(joinpath(d, "bc.key"), key)
    sum_jl = FVSjl.run_keyfile(joinpath(d, "bc.key"); variant = FVSjl.variant_from_code("bc"))
    gold = _lv_rows(read(joinpath(dir, "Fir.20_none.live.sum"), String))
    @test length(gold) == 6
    @test _lv_rows(sum_jl) == gold
    db = SQLite.DB(joinpath(d, "out.db"))
    @test isempty([1 for r in SQLite.DBInterface.execute(db, "SELECT name FROM sqlite_master WHERE name = 'FVS_Error'")])
    SQLite.close(db)
end
