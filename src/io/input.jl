# =============================================================================
# input.jl — format-agnostic input loading
#
# The engine consumes `TreeRecord` / `KeywordRecord`, never a file format. These
# entry points pick the right front-end by file extension, so legacy `.tre`/`.key`
# and the modern `.csv`/`.yaml` are fully interchangeable — legacy files keep
# working unchanged (drop-in #0), while CSV/YAML are the readable native form.
# =============================================================================

"""
    read_tree_records(path; fmt=DEFAULT_TREE_FORMAT) -> Vector{TreeRecord}

Load tree records from `.tre` (fixed-column, using `fmt`) or `.csv` (named header).
"""
function read_tree_records(path::AbstractString; fmt::AbstractString = DEFAULT_TREE_FORMAT)
    ext = lowercase(splitext(path)[2])
    ext == ".csv" ? read_trees_csv(path) : read_tree_file(path; fmt = fmt)
end

"""
    convert_tre_to_csv(tre, csv; fmt=DEFAULT_TREE_FORMAT) -> csv

Translate a legacy `.tre` file into the readable CSV form (lossless w.r.t. the
parsed tree records).
"""
function convert_tre_to_csv(tre::AbstractString, csv::AbstractString;
                            fmt::AbstractString = DEFAULT_TREE_FORMAT)
    write_trees_csv(read_tree_file(tre; fmt = fmt), csv)
end

"""
    read_keyfile_records(path) -> Vector{KeywordRecord}

Read every record of a legacy `.key` file via the KEYRDR lexer, up to EOF or STOP
(STOP is included as a terminating record).
"""
function read_keyfile_records(path::AbstractString)
    recs = KeywordRecord[]
    open(path) do io
        r = KeywordReader(io)
        while true
            rec = read_keyword!(r)
            rec.status == KW_EOF && break
            push!(recs, rec)
            rec.status == KW_STOP && break
        end
    end
    return recs
end

"""
    read_keyword_records(path) -> Vector{KeywordRecord}

Load keyword records from a legacy `.key` file or a modern `.yaml` file.
"""
function read_keyword_records(path::AbstractString)
    ext = lowercase(splitext(path)[2])
    (ext == ".yaml" || ext == ".yml") ? read_keywords_yaml(path) : read_keyfile_records(path)
end

"""
    convert_key_to_yaml(key, yaml) -> yaml

Translate a legacy `.key` file into the readable, order-preserving YAML form.
"""
function convert_key_to_yaml(key::AbstractString, yaml::AbstractString)
    write_keywords_yaml(read_keyfile_records(key), yaml)
end

"""
    convert_yaml_to_key(yaml, key) -> key

Translate a modern `.yaml` keyword file back into a legacy fixed-column `.key` file
(for feeding the original Fortran FVS). Semantic round-trip — see `write_keyfile`. A stand whose inventory is a `.csv` companion
gets the TREEFMT of the layout `convert_csv_to_tre` writes for it.
"""
function convert_yaml_to_key(yaml::AbstractString, key::AbstractString)
    recs = read_keywords_yaml(yaml); at(k) = findfirst(r -> strip(r.name) == k, recs)
    if isfile(splitext(yaml)[1] * ".csv") && at("TREEFMT") === nothing && at("TREEDATA") !== nothing
        csv = splitext(yaml)[1] * ".csv"; fmt = filesize(csv) == 0 ? DEFAULT_TREE_FORMAT : tree_format_for(read_trees_csv(csv))
        splice!(recs, at("TREEDATA"):at("TREEDATA")-1, _treefmt_records(fmt))
    end
    write_keyfile(recs, key)
end

"""
    convert_csv_to_tre(csv, tre; fmt=nothing) -> tre

Translate a modern `.csv` tree file back into a legacy fixed-column `.tre` file using
FORMAT `fmt` (for feeding the original Fortran FVS). Without `fmt` the layout is FVS's usual one if that keeps every value, else
`WIDE_TREE_FORMAT` (`tree_format_for`); the keyword file made by `convert_yaml_to_key` names the same one.
"""
function convert_csv_to_tre(csv::AbstractString, tre::AbstractString;
                            fmt::Union{AbstractString,Nothing} = nothing)
    recs = read_trees_csv(csv)
    fmt === nothing || tree_file_keeps(recs, fmt) || @warn "some values do not fit this FORMAT and are lost or cut" fmt
    write_tree_file(recs, tre; fmt = something(fmt, tree_format_for(recs)))
end

"""
    translate_io(src, dst; tree_fmt=nothing) -> dst

Translate one input file between the legacy and modern forms, picking the direction from
the source/destination extensions: `.key`↔`.yaml` for keywords, `.tre`↔`.csv` for trees.
The engine reads either form directly; this is the user-facing converter (`bin/
fvsjl-translate.jl`) for moving a stand to the readable format or back for legacy FVS.
"""
function translate_io(src::AbstractString, dst::AbstractString;
                      tree_fmt::Union{AbstractString,Nothing} = nothing)
    se = lowercase(splitext(src)[2]); de = lowercase(splitext(dst)[2])
    isyaml(e) = e == ".yaml" || e == ".yml"
    if se == ".key" && isyaml(de)
        convert_key_to_yaml(src, dst)
    elseif isyaml(se) && de == ".key"
        convert_yaml_to_key(src, dst)
    elseif se == ".tre" && de == ".csv"
        convert_tre_to_csv(src, dst; fmt = something(tree_fmt, DEFAULT_TREE_FORMAT))
    elseif se == ".csv" && de == ".tre"
        convert_csv_to_tre(src, dst; fmt = tree_fmt)
    else
        error("don't know how to translate $se → $de (expected .key↔.yaml or .tre↔.csv)")
    end
    return dst
end
