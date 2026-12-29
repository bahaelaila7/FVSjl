# Glossary, species names, keyword help and the guide, read from the files of the repository.

const DOCS = joinpath(ROOT, "docs")
const GUIDE = joinpath(DOCS, "guide")
"The documentation as a website for the address `/docs/` (`npm run app` in docs/ makes it). The released packages and the container have it."
const SITE = joinpath(APP, "site")
has_site() = isfile(joinpath(SITE, "index.html"))

"docs/guide/GLOSSARY.md: a term is a `### ` heading, a line `*Also: …*` has other names, the first paragraph is the short explanation."
function glossary()
    out = Dict{String,Any}[]; section = ""; cur = nothing; par = String[]
    flush!() = cur === nothing || (isempty(par) || push!(cur["paragraphs"], join(par, " ")); empty!(par))
    for l in eachline(joinpath(GUIDE, "GLOSSARY.md"))
        s = strip(l)
        if startswith(s, "### ")
            flush!(); cur = Dict{String,Any}("term" => strip(s[5:end]), "also" => String[], "section" => section, "paragraphs" => String[]); push!(out, cur)
        elseif startswith(s, "#")
            flush!(); cur = nothing; startswith(s, "## ") && (section = strip(s[4:end]))
        elseif cur === nothing; continue
        elseif isempty(s); flush!()
        elseif (m = match(r"^\*Also:\s*(.*?)\*$", s)) !== nothing; append!(cur["also"], strip.(split(m[1], ',')))
        else push!(par, s)
        end
    end
    flush!()
    return out
end

const VARIANTS = [
    ("AK", "Southeast Alaska and coastal British Columbia"), ("BC", "British Columbia"), ("BM", "Blue Mountains"), ("CA", "Inland California and southern Cascades"),
    ("CI", "Central Idaho"), ("CR", "Central Rockies"), ("CS", "Central States"), ("EC", "East Cascades"), ("EM", "Eastern Montana"), ("IE", "Inland Empire"),
    ("KT", "Kootenai, Kaniksu and Tally Lake"), ("LS", "Lake States"), ("NC", "Klamath Mountains"), ("NE", "Northeast"), ("OC", "ORGANON Southwest"), ("ON", "Ontario"),
    ("OP", "ORGANON Pacific Northwest"), ("PN", "Pacific Northwest Coast"), ("SN", "Southern"), ("SO", "South Central Oregon and northeast California"), ("TT", "Tetons"),
    ("UT", "Utah"), ("WC", "Westside Cascades"), ("WS", "Western Sierra Nevada")]
const METRIC = ("BC", "ON")
known_variant(v) = any(x -> x[1] == v, VARIANTS)
"Usual length of a cycle in years."
usual_cycle(v) = v in ("SN", "OC", "OP") ? 5 : 10

"The species of a variant: code, FIA number, PLANTS symbol, common name, and form and colors for pictures."
function species(variant)
    known_variant(variant) || throw(Problem(404, "There is no variant $variant."))
    names = Dict(a => b for (a, b) in Svs.csv_columns(joinpath(ROOT, "data", "species_common_names.csv"), "code_fia", "name"))
    out = Dict{String,Any}[]
    for row in Svs.csv_columns(joinpath(ROOT, "data", Svs.FOLDER[variant], "species_coefficients.csv"), "code_alpha", "code_fia", "code_plants")
        code, fia, plants = strip.(row, '"'); (isempty(code) || any(x -> x["code"] == code, out)) && continue
        k = tryparse(Int, fia); form, colors... = Svs.look(something(k, 0))
        push!(out, Dict{String,Any}("code" => code, "fia" => something(k, fia), "plants" => plants, "name" => uppercasefirst(get(names, k === nothing ? fia : string(k), code)), "form" => form, "colors" => colors))
    end
    return out
end

"Which keywords belong to which block."
function keyword_blocks()
    d = Dict{String,Vector{String}}(); order = String[]
    for l in eachline(joinpath(APP, "catalog", "keyword_blocks.txt"))
        (startswith(l, "#") || !occursin(':', l)) && continue
        b, k = split(l, ':'; limit = 2); d[b] = split(k); push!(order, b)
    end
    return d, order
end

const _BLOCK_TITLES = Dict("main" => "The stand and its growth", "ESTAB" => "Planting and natural seedlings", "DATABASE" => "Database input and output", "COVER" => "Canopy and shrub cover",
    "CLIMATE" => "Climate change", "DFB" => "Douglas-fir beetle", "MPB" => "Mountain pine beetle", "DFTM" => "Tussock moth", "FMIN" => "Fire, fuels and dead wood",
    "RDIN" => "Root disease", "MISTOE" => "Dwarf mistletoe", "BMPPIN" => "Westwide pine beetle (landscape)", "BMIN" => "Westwide pine beetle (stand)", "ORGANON" => "ORGANON settings",
    "BRUST" => "White pine blister rust", "WSBW" => "Western spruce budworm", "ECON" => "Money: costs and revenues", "landscape" => "Many stands at once (landscape)")

"""
Every keyword with its fields and its help text: `docs/guide/keywords/*.md` (entries `#### NAME`, and rows of tables for the rare ones) and
`data/keyword_parameters.csv`. A keyword that stands in several blocks has one entry for each.
"""
function keyword_help()
    fields = Dict{String,Vector{Tuple{Int,String}}}()
    for l in Iterators.drop(eachline(joinpath(ROOT, "data", "keyword_parameters.csv")), 1)
        f = split(l, ','); length(f) >= 3 || continue
        v = get!(() -> Tuple{Int,String}[], fields, String(f[1])); n = parse(Int, f[2]); any(x -> x[1] == n, v) || push!(v, (n, String(f[3])))
    end
    entry = Dict{Tuple{String,String},String}(); page = Dict{Tuple{String,String},String}()
    topic = Dict("regeneration" => "ESTAB", "cover" => "COVER", "climate" => "CLIMATE", "fire" => "FMIN", "root-disease" => "RDIN", "mistletoe" => "MISTOE", "organon" => "ORGANON",
        "blister-rust" => "BRUST", "economics" => "ECON", "output" => "DATABASE", "landscape" => "landscape", "pine-beetle" => "BMPPIN")
    dir = joinpath(GUIDE, "keywords")
    for f in sort!(readdir(dir))
        endswith(f, ".md") || continue
        stem = f[1:end-3]; block = get(topic, stem, ""); cur = String[]; body = String[]; head = ""
        put() = for k in cur; entry[(k, block)] = strip(join(body, "\n")); page[(k, block)] = stem; end
        for l in eachline(joinpath(dir, f))
            if startswith(l, "#")
                put(); empty!(cur); empty!(body); head = lstrip(l, ['#', ' '])
                startswith(l, "#### ") && append!(cur, String.(filter(w -> occursin(r"^[A-Z][A-Z0-9]+$", w), split(head, r"[^A-Z0-9]+"))))
            elseif !isempty(cur); push!(body, l)
            elseif (m = match(r"^\|\s*((?:`[A-Z0-9]+`[,/ ]*)+)\|(.*)\|\s*$", l)) !== nothing
                w = match(r"`([A-Z]+)` block", head); b = w === nothing ? block : String(w[1])
                for k in eachmatch(r"`([A-Z0-9]+)`", m[1]); get!(entry, (k[1], b), strip(m[2])); get!(page, (k[1], b), stem); end
            end
        end
        put()
    end
    blocks, order = keyword_blocks(); out = Dict{String,Any}[]
    for b in order, k in blocks[b]
        k == "END" && continue
        i = findfirst(x -> haskey(entry, (k, x)), (b, "")); key = i === nothing ? nothing : (k, (b, "")[i])
        if key === nothing
            c = [x for x in keys(entry) if x[1] == k]; length(c) == 1 && (key = c[1])
        end
        push!(out, Dict{String,Any}("name" => k, "block" => b, "help" => key === nothing ? "" : entry[key], "page" => key === nothing ? "" : page[key],
            "fields" => [Dict("n" => n, "name" => nm) for (n, nm) in sort(get(fields, k, Tuple{Int,String}[]))]))
    end
    return Dict("keywords" => out, "blocks" => [Dict("id" => b, "title" => get(_BLOCK_TITLES, b, b)) for b in order])
end

"All pages of the documentation with their titles; paths from docs/."
function guide_pages()
    out = Dict{String,String}[]
    for part in ("guide", "variants", "status", "design", "testing"), (dir, _, files) in (isdir(joinpath(DOCS, part)) ? walkdir(joinpath(DOCS, part)) : ()), f in sort(files)
        endswith(f, ".md") || continue
        p = joinpath(dir, f); t = f
        for l in eachline(p); startswith(l, "# ") && (t = strip(l[3:end]); break); end
        push!(out, Dict("path" => replace(relpath(p, DOCS), '\\' => '/'), "title" => t))
    end
    isfile(joinpath(DOCS, "FVS_SOURCE_BUGS.md")) && push!(out, Dict("path" => "FVS_SOURCE_BUGS.md", "title" => "Faults found in FVS"))
    return out
end
