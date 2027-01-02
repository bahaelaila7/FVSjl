# select.jl: order of the stands of a variant, the most different first, and how new each next stand still is.
#   SWEEP_ORDER=<folder> julia select.jl <most stands per variant> <V> ...      for the variants with stands of their own (neighbours.py has the others); a larger number only adds stands at the end. Reads features.db, writes order_<V>.tsv: rank, stand, why (cover:<what> or far), distance to the nearest stand chosen before
# 1. cover: every forest code, ecoregion, habitat, site species, leading species x size class, damage code, plot design and pattern of missing fields that the inventory has, at least twice
# 2. far: always the stand that is farthest from all stands chosen so far (k-centre). Distance 0..1: mean over the parts below, all on ONE scale for all variants, so that it can be compared between them.
using SQLite, DBInterface, Random
const D = ENV["SWEEP_ORDER"] * "/"
f32(x) = x isa Number ? Float32(x) : x isa AbstractString ? something(tryparse(Float32, x), NaN32) : NaN32
str(x) = x === missing || x === nothing ? "" : strip(string(x))
const NUM = [("LATITUDE", 24f0, 62f0, 1f0), ("LONGITUDE", -155f0, -67f0, 1f0), ("ELEVFT", 0f0, 10000f0, 1f0), ("AGE", 0f0, 250f0, 1f0), ("SLOPE", 0f0, 100f0, .5f0), ("SITE_INDEX", 20f0, 130f0, .5f0),
             ("tpa", 0f0, 8f0, 1f0), ("ba", 0f0, 300f0, 1f0), ("qmd", 0f0, 24f0, 1f0), ("dmax", 0f0, 48f0, .5f0), ("live", 0f0, 5f0, .5f0), ("dead", 0f0, 4f0, .5f0), ("spp", 0f0, 10f0, .5f0)]   # name, low, high, weight
const CAT = [("LOCATION", 1f0), ("hab", 1f0), ("ECOREGION", .5f0), ("lead", 1f0), ("SITE_SPECIES", .5f0), ("design", .25f0), ("missingness", 1f0), ("damage", .5f0)]
function load(v)
    db = SQLite.DB("file:" * D * "features.db?mode=ro"); r = DBInterface.execute(db, "select * from S where VARIANT = '$v' and live + dead > 0")          # stands without trees: see bare()
    cn = String[]; num = Vector{Float32}[]; cat = Vector{String}[]; mix = Vector{Pair{String,Float32}}[]
    for q in r
        push!(cn, string(q.STAND_CN)); x = Float32[]
        for (n, lo, hi, _) in NUM
            z = f32(getproperty(q, Symbol(n))); (n in ("tpa", "live", "dead")) && (z = log1p(z)); push!(x, isnan(z) ? NaN32 : clamp((z - lo) / (hi - lo), 0f0, 1f0))
        end
        push!(num, x); hab = str(q.PV_CODE); isempty(hab) && (hab = str(q.PV_FIA_HABTYPCD1)); m = [String(split(p, ':')[1]) => parse(Float32, split(p, ':')[2]) for p in split(str(q.mix))]
        size = q.qmd < 1 ? "0" : q.qmd < 5 ? "1" : q.qmd < 9 ? "2" : q.qmd < 15 ? "3" : "4"; lead = isempty(m) ? "none" : m[1].first * "/" * size
        miss = join((isempty(str(getproperty(q, c))) ? "-" : "x") for c in (:AGE, :SLOPE, :ELEVFT, :SITE_INDEX, :PV_REF_CODE, :FUEL_MODEL, :FUEL_LITTER)) * (q.noht > 0 ? "h" : "") * (q.nocr > 0 ? "c" : "") * (q.top > 0 ? "t" : "") * (q.dg > 0 ? "g" : "")
        push!(cat, [str(q.LOCATION), hab, str(q.ECOREGION), lead, str(q.SITE_SPECIES), str(q.BASAL_AREA_FACTOR) * "/" * str(q.INV_PLOT_SIZE) * "/" * str(q.NUM_PLOTS), miss, str(q.damage)]); push!(mix, m)
    end
    return cn, num, cat, mix
end
function order(v, most)
    cn, num, cat, mix = load(v); N = length(cn); rng = Xoshiro(20261231); K = length(NUM); C = length(CAT)
    X = Matrix{Float32}(undef, K, N); for i in 1:N, k in 1:K; X[k, i] = num[i][k]; end
    ids = [Dict{String,Int32}() for _ in 1:C]; Z = Matrix{Int32}(undef, C, N); for i in 1:N, c in 1:C; Z[c, i] = get!(ids[c], cat[i][c], Int32(length(ids[c]) + 1)); end
    tot = Dict{String,Float32}(); for m in mix, (s, w) in m; tot[s] = get(tot, s, 0f0) + w; end                 # shares of the basal area: the 23 commonest species of the variant, and all others
    top = first.(sort(collect(tot); by = x -> -x[2]))[1:min(23, length(tot))]; pos = Dict(s => k for (k, s) in enumerate(top)); M = zeros(Float32, 24, N); for i in 1:N, (s, w) in mix[i]; M[get(pos, s, 24), i] += w; end
    wn = Float32[x[4] for x in NUM]; wc = Float32[x[2] for x in CAT]; ws = 2f0; W = sum(wn) + sum(wc) + ws; near = fill(Inf32, N); out = Tuple{Int,String,Float32}[]; free = trues(N)
    function add!(p, why)
        push!(out, (p, why, near[p])); free[p] = false
        @inbounds Threads.@threads :static for i in 1:N
            d = 0f0
            @simd for k in 1:K
                a = X[k, i]; b = X[k, p]; e = abs(a - b); d += wn[k] * ifelse(isnan(e), ifelse(isnan(a) & isnan(b), 0f0, 1f0), e)
            end
            @simd for c in 1:C; d += ifelse(Z[c, i] == Z[c, p], 0f0, wc[c]); end
            s = 0f0
            @simd for k in 1:24; s += abs(M[k, i] - M[k, p]); end
            d = (d + ws * .5f0 * s) / W; d < near[i] && (near[i] = d)
        end
    end
    for c in 1:C                                                                # cover
        has = zeros(Int, length(ids[c])); for (p, _, _) in out; has[Z[c, p]] += 1; end
        names = Dict(j => s for (s, j) in ids[c]); perm = randperm(rng, N); by = [Int[] for _ in has]; for i in perm; length(by[Z[c, i]]) < 200 && push!(by[Z[c, i]], i); end
        for j in eachindex(has)
            while has[j] < 2 && length(out) < most
                l = [i for i in by[j] if free[i]]; isempty(l) && break; p = l[argmax([near[i] for i in l])]; add!(p, "cover:" * CAT[c][1] * "=" * names[Int32(j)]); has[j] += 1
            end
        end
    end
    ncover = length(out)
    while length(out) < min(most, N)
        b = 0f0; p = 0; @inbounds for i in 1:N; if free[i] && near[i] > b; b = near[i]; p = i; end; end
        p == 0 && break; add!(p, "far")
    end
    open(D * "order_$v.tsv", "w") do h; for (r, (p, why, d)) in enumerate(out); println(h, r, '\t', cn[p], '\t', why, '\t', round(isinf(d) ? 1f0 : d; digits = 4)); end; end
    q(k) = k <= length(out) ? round(out[k][3]; digits = 3) : "-"
    println(v, " stands ", N, " cover ", ncover, " distance of the next stand after 500 1000 2000 4000 8000 16000: ", join((q(k) for k in (500, 1000, 2000, 4000, 8000, 16000)), " ")); flush(stdout)
end
"Stands without trees: one for each forest code, habitat and ecoregion. They differ in nothing else that FVS uses before regeneration."
function bare(v)
    db = SQLite.DB("file:" * D * "features.db?mode=ro"); n = 0
    open(D * "bare_$v.tsv", "w") do h
        for q in DBInterface.execute(db, "select min(STAND_CN) cn, count(*) n, LOCATION l, coalesce(nullif(PV_CODE,''), PV_FIA_HABTYPCD1, '') p, ECOREGION e from S where VARIANT = '$v' and live + dead = 0 group by l, p, e order by n desc")
            println(h, q.cn, '\t', q.n, '\t', q.l, '\t', q.p, '\t', q.e); n += 1
        end
    end
    return n
end
most = parse(Int, ARGS[1]); for v in ARGS[2:end]; b = bare(v); t = @elapsed order(v, most); print("   without trees, different: ", b); println("   ", round(t; digits = 1), " s"); flush(stdout); end
