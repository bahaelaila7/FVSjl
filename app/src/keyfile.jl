# The keyword file of a plan.

"What an activity asks for while its cards are written."
mutable struct Writer
    groups::Vector{Pair{Vector{String},String}}      # species groups made for lists of species
    head::Vector{String}                              # cards that must stand before the activities
    known::Set{String}                                # species codes of the variant
    delay::Any                                        # date → later date
    metric::Bool
end
function pick_species(w::Writer, list)
    l = unique(String[uppercase(strip(string(x))) for x in list]); isempty(l) && return "ALL"
    for x in l; x in w.known || throw(Problem(400, "The species “$(x)” does not exist in this region.")); end
    length(l) == 1 && return l[1]
    sort!(l); i = findfirst(g -> g[1] == l, w.groups); i === nothing || return w.groups[i][2]
    length(w.groups) >= 28 && throw(Problem(400, "The plan has too many different lists of species."))
    n = "MIX" * string(length(w.groups) + 1); push!(w.groups, l => n)
    push!(w.head, card("SPGROUP", n)); push!(w.head, join(l, " ")); return n
end
Base.getproperty(w::Writer, s::Symbol) = s === :species ? (l -> pick_species(w, l)) : s === :formula ? (x -> "formula" => x) : s === :later ? (n -> getfield(w, :delay)(n)) : getfield(w, s)

"The value of a field: what the user entered, checked, or the default."
function field_value(f, given, metric = false)
    n = f["name"]; v = haskey(given, n) ? given[n] : f["default"]; t = f["type"]
    if t in ("number", "slider")
        v = v isa AbstractString ? (isempty(strip(v)) ? nothing : num(v)) : v
        v === nothing && return get(given, n, "") isa AbstractString && !isempty(strip(get(given, n, ""))) ? throw(Problem(400, "“$(f["label"])” must be a number."; field = n)) : nothing
        v isa Real && isfinite(v) || throw(Problem(400, "“$(f["label"])” must be a number."; field = n))
        haskey(f, "min") && (low = metric && get(f, "unit", "") == "relative density" ? round(f["min"] * _RD_METRIC; sigdigits = 1) : f["min"]; v < low) && throw(Problem(400, "“$(f["label"])” must be at least $(shown(low))."; field = n))
        t == "number" && haskey(f, "max") && v > f["max"] && throw(Problem(400, "“$(f["label"])” must be at most $(shown(f["max"]))."; field = n))
    elseif t == "choice"
        any(o -> o["value"] == string(v), f["options"]) || throw(Problem(400, "“$(f["label"])” has a value that does not exist."; field = n)); v = string(v)
    elseif t in ("species", "fields")
        v === nothing && (v = []); v isa AbstractVector || throw(Problem(400, "“$(f["label"])” must be a list."; field = n))
    end
    get(f, "required", false) && (v === nothing || v == "" || v == []) && throw(Problem(400, "Fill in “$(f["label"])”."; field = n))
    return v
end
reader(fields, given, metric = false) = name -> (i = findfirst(f -> f["name"] == name, fields); i === nothing ? nothing : field_value(fields[i], given, metric))

activity(kind) = (i = findfirst(a -> a.id == kind, ACTIVITIES); i === nothing ? throw(Problem(400, "There is no activity “$(kind)”.")) : ACTIVITIES[i])
whole(x, what) = (v = num(x); v === nothing || v != round(v) || abs(v) > 1e6 ? throw(Problem(400, "$what must be a whole number.")) : Int(v))

"The lines of one activity of the plan."
function activity_lines(w::Writer, a, last_year)
    d = activity(get(a, "kind", "")); given = something(get(a, "values", nothing), Dict{String,Any}()); p = reader(d.fields, given, w.metric)
    write_(date, later) = (setfield!(w, :delay, later); d.cards(p, date, w))
    d.timed || return write_(nothing, n -> n)
    w_ = something(get(a, "when", nothing), Dict{String,Any}()); t = get(w_, "type", "year")
    if t == "year"
        y = whole(get(w_, "year", nothing), "The year of “$(d.title)”"); return write_(y, n -> y + Int(round(n)))
    elseif t == "repeat"
        y = whole(get(w_, "year", nothing), "The first year of “$(d.title)”"); e = whole(get(w_, "every", 20), "The years between"); e >= 1 || throw(Problem(400, "“$(d.title)” needs at least one year between."))
        stop = get(w_, "until", nothing); stop = stop === nothing || stop == "" ? last_year - 1 : whole(stop, "The last year"); out = String[]
        for x in Iterators.take(y:e:stop, 60); append!(out, write_(x, n -> x + Int(round(n)))); end
        return out
    elseif t == "condition"
        i = findfirst(c -> c.id == get(w_, "condition", ""), CONDITIONS); i === nothing && throw(Problem(400, "Choose the condition of “$(d.title)”.")); c = CONDITIONS[i]
        text = c.text(reader(c.fields, something(get(w_, "values", nothing), Dict{String,Any}()), w.metric)); isempty(strip(text)) && throw(Problem(400, "The condition of “$(d.title)” is empty."))
        w.metric && c.id == "rd" && (text = replace(text, "BRDEN GT" => "BBA/SQRT(BADBH) GT"))           # there BRDEN is neither the one nor the other
        wait = whole(something(get(w_, "wait", nothing), c.wait), "The years to wait"); delay = whole(something(get(w_, "delay", nothing), 0), "The delay")
        n = length(w.head); lines = write_(delay, x -> delay + Int(round(x)))
        return [card("IF", wait); split_formula(text); "THEN"; lines; "ENDIF"]
    end
    throw(Problem(400, "“$(d.title)” has no date."))
end

"The first years of all periods, and the last year."
function period_years(first_, t)
    last_ = whole(get(t, "end", first_ + 100), "The last year"); step = whole(get(t, "step", 10), "The length of a period")
    step >= 1 || throw(Problem(400, "A period has at least one year.")); last_ > first_ || throw(Problem(400, "The last year must be later than $first_."))
    start = get(t, "start", nothing); start = start === nothing || start == "" ? first_ : max(first_, whole(start, "The first common year"))
    ys = Set{Int}((first_, last_)); union!(ys, filter(<(last_), start:step:last_)); for y in something(get(t, "extra", nothing), []); y = whole(y, "An extra year"); first_ < y < last_ && push!(ys, y); end
    v = sort!(collect(ys)); length(v) > 41 && throw(Problem(400, "A run can have at most 40 periods; this one has $(length(v) - 1). Choose longer periods or an earlier end."))
    return v
end
function time_cards(ys)
    d = diff(ys); usual = argmax(x -> count(==(x), d), unique(d)); out = [card("TIMEINT", nothing, usual)]
    for (i, x) in enumerate(d); x == usual || push!(out, card("TIMEINT", i, x)); end
    return push!(out, card("NUMCYCLE", length(d)))
end

"""
The keyword file of a plan. `depth`: how many folders the file lies below the project; `untreated`: leave out what is done to the stand and keep
what the model assumes. Returns the text and, for each activity, its lines (first, last) in the first stand.
"""
function keyword_text(dir, plan; depth = 2, untreated = false)
    variant = get(plan, "variant", ""); known_variant(variant) || throw(Problem(400, "The plan has no stand yet."))
    chosen = get(plan, "stands", []); isempty(chosen) && throw(Problem(400, "Choose a stand first."))
    table = String(get(plan, "table", "FVS_StandInit")); src = stand_source(table); codes = Set(s["code"] for s in species(variant))
    rows = Dict{String,Any}(); for part in Iterators.partition(unique(string(s["id"]) for s in chosen), 500), s in stand_list(dir; table, ids = collect(part), limit = 500)["stands"]; rows[s["id"]] = s; end
    out = IOBuffer(); line = 0; spans = Dict{String,Tuple{Int,Int}}(); puts(l) = (l = replace(l, "@PROJECT/" => "../"^depth); println(out, l); line += 1 + count('\n', l))
    time = something(get(plan, "time", nothing), Dict{String,Any}()); outputs = something(get(plan, "outputs", nothing), Dict{String,Any}())
    began = unique(y for y in (num(s["year"]) for s in values(rows)) if y !== nothing)      # measured in different years: all grow to the latest first, else they would have no year in common
    length(began) > 1 && something(get(time, "start", nothing), "") == "" && (time = merge(Dict{String,Any}(time), Dict("start" => Int(maximum(began)))))
    mgmt = untreated ? "NONE" : first(rpad(replace(uppercase(string(get(plan, "mgmt", "PLAN"))), r"[^A-Z0-9]" => ""), 4), 4)
    acts = [a for a in something(get(plan, "activities", nothing), []) if get(a, "on", true) && !(untreated && !background(activity(get(a, "kind", ""))))]
    isempty(strip(mgmt)) && (mgmt = "PLAN"); title = first(one_line(get(plan, "title", "")), 72)
    for s in chosen
        id = string(s["id"]); st = get(rows, id, nothing); st === nothing && throw(Problem(400, "The stand “$(id)” of this plan is no longer in the project."))
        st["variant"] == variant || throw(Problem(400, "All stands of a plan must be of one region. “$(st["name"])” is of $(st["variant"]), the plan of $variant."))
        y0 = num(st["year"]); y0 !== nothing && isinteger(y0) && 1 <= y0 <= 9999 || throw(Problem(400, "The stand “$(st["name"])” has no valid year of measurement (Inv_Year).")); ys = period_years(Int(y0), time)
        for copy_ in 1:clamp(whole(something(get(s, "copies", nothing), 1), "The number of repeats"), 1, 100)
            w = Writer(Pair{Vector{String},String}[], String[], codes, n -> n, variant in METRIC); body = Tuple{Any,Vector{String}}[]
            for a in acts
                to = something(get(a, "to", nothing), "all"); to == "all" || to == "stand:" * id || (startswith(to, "group:") && to[7:end] in st["groups"]) || continue
                push!(body, (a, activity_lines(w, a, ys[end])))
            end
            puts("STDIDENT"); puts(rpad(first(st["name"], 26), 26) * title); src[3] == "Stand_CN" && (puts("STANDCN"); puts(id))
            puts("MGMTID"); puts(mgmt); puts(card("INVYEAR", ys[1])); foreach(puts, time_cards(ys))
            on(o) = get(outputs, o.id, o.on) === true
            get(plan, "seedlings", true) === false && puts("NOAUTOES"); get(plan, "sprouting", true) === false && puts("NOSPROUT")
            seed = num(get(plan, "seed", nothing)); (seed !== nothing || copy_ > 1) && puts(card("RANNSEED", 2 * Int(round(something(seed, 27644.0) / 2)) + 2copy_ - 1))
            for l in ("DATABASE", "DSNOUT", "FVSOut.db", "SUMMARY            2", "COMPUTDB           0         1"); puts(l); end
            for o in OUTPUTS; on(o) && foreach(puts, o.db); end
            any(a -> a["kind"] == "money", acts) && puts("ECONRPTS           2"); puts("END")
            for l in ("DATABASE", "DSNIN", "../"^depth * "FVS_Data.db", "STANDSQL", "SELECT * FROM $(src[1]) WHERE $(src[3]) = '$(replace(id, "'" => "''"))'", "ENDSQL", "TREESQL", "SELECT * FROM $(src[2]) WHERE $(src[3]) = '$(replace(id, "'" => "''"))'", "ENDSQL", "END"); puts(l); end
            if (wt = num(get(s, "weight", nothing))) !== nothing; wt > 0 || throw(Problem(400, "The weight of “$(st["name"])” must be greater than 0. Take the stand out of the plan if it should not count.")); puts(card("DESIGN", nothing, nothing, nothing, nothing, nothing, wt)); end           # after the database, whose Sam_Wt it replaces
            for o in OUTPUTS; on(o) && foreach(l -> puts(variant in METRIC ? replace(l, "CARBCALC           0         0" => "CARBCALC           0         1") : l), o.stand); end   # metric regions: tonnes per hectare
            get(outputs, "text", true) === false && foreach(k -> puts(card("DELOTAB", k)), (1, 2, 4))
            foreach(puts, w.head)
            for (a, lines) in body
                first_ = line + 1; puts("* " * one_line(something(get(a, "title", nothing), activity(a["kind"]).title))); foreach(puts, lines)
                haskey(a, "id") && get!(spans, string(a["id"]), (first_, line))
            end
            puts("PROCESS")
        end
    end
    puts("STOP")
    return String(take!(out)), spans
end

"The keyword file that will run: the user's own text, or the one made from the plan."
function plan_keywords(dir, plan; kw...)
    get(plan, "mode", "plan") == "keywords" && return String(get(plan, "keywords", "")), Dict{String,Tuple{Int,Int}}()
    return keyword_text(dir, plan; kw...)
end

const _REACHES_OUT = Dict("ADDTREES" => "runs the program or command written in the file", "ADDFILE" => "reads keywords from another file", "OPEN" => "opens a file by name", "SQLOUT" => "runs SQL commands in the output database",
    "SQLIN" => "runs SQL commands in the input database", "INPFILE" => "reads another file", "DSNOUT" => "writes a database outside the folder of the plan", "DSNIN" => "reads a database outside the project",
    "STANDSQL" => "runs an SQL command that is more than one SELECT", "TREESQL" => "runs an SQL command that is more than one SELECT", "READHIST" => "reads another file", "CLIMDATA" => "reads another file", "WEATHER" => "reads another file")

"""
Lines of a keyword file that reach beyond the plan: other files, commands of the system, SQL. The user must agree before they run. Every line is
looked at by itself, wherever it stands: a comment, a format or a condition without its end must not hide one. Also lines whose first word is no keyword.
"""
function inspect(text, dir = nothing)
    out = Dict{String,Any}[]; odd = Dict{String,Any}[]; lines = String.(split(replace(text, "\r\n" => "\n", "\r" => "\n"), '\n')); blocks, _ = keyword_blocks(); all_ = Set(Iterators.flatten(values(blocks)))
    warn(k, n, t) = push!(out, Dict("keyword" => k, "line" => n, "text" => first(strip(t), 120), "does" => _REACHES_OUT[k])); at(i) = i <= length(lines) ? strip(lines[i]) : ""
    word(l) = (m = match(r"^\s*([A-Za-z][A-Za-z0-9]*)", first(l, 80)); m === nothing ? "" : uppercase(first(m[1], 8)))
    for (i, l) in enumerate(lines)
        k = word(l); haskey(_REACHES_OUT, k) || continue
        k != "ADDTREES" && i > 1 && occursin(r"^(STDIDENT|MGMTID|STANDCN)\s*$"i, lines[i-1]) && continue          # the name of a stand
        if k in ("DSNOUT", "DSNIN"); f = at(i + 1); (occursin(r"^[\w. -]+$", f) && !startswith(f, ".")) || (k == "DSNIN" && occursin(r"^(\.\./){2,3}FVS_Data\.db$", f)) || warn(k, i, f)
        elseif k in ("STANDSQL", "TREESQL", "SQLOUT", "SQLIN")
            j = something(findnext(x -> occursin(r"^\s*ENDSQL"i, x), lines, i + 1), length(lines) + 1); s = strip(join(lines[i+1:j-1], " "))
            (k in ("SQLOUT", "SQLIN") || !occursin(r"^SELECT\s"i, s) || occursin(';', rstrip(s, [';', ' ']))) && warn(k, i, s)
        elseif k == "CLIMDATA"; f = at(i + 2); f == "*" || occursin(r"^(\.\./){2,3}FVS_Climate\.csv$", f) || warn(k, i, f)
        else warn(k, i, isempty(at(i + 1)) ? l : at(i + 1)); end
    end
    i = 0; past(r) = (j = findnext(x -> occursin(r, x), lines, i + 1); j === nothing || (i = j))                    # a block without its end is not skipped
    while i < length(lines)
        i += 1; l = lines[i]; k = word(l); (isempty(k) || startswith(strip(l), r"[*!]")) && continue
        if k in ("STDIDENT", "MGMTID", "STANDCN", "DSNOUT", "DSNIN"); i += 1
        elseif k == "TREEFMT"; i += 2
        elseif k == "COMMENT"; past(r"^END\s*$"i)
        elseif k in ("STANDSQL", "TREESQL", "SQLOUT", "SQLIN"); past(r"^\s*ENDSQL"i)
        elseif k == "IF"; past(r"^\s*THEN"i)
        elseif k == "COMPUTE"; past(r"^\s*END\b"i)
        elseif k == "CLIMDATA"; i += 2; at(i) == "*" && past(r"^\s*-999")
        elseif !(k in all_ || haskey(_REACHES_OUT, k) || k in ("STOP", "THEN", "ENDIF", "END")) && startswith(l, r"[A-Za-z]{3}") && !occursin('=', l); push!(odd, Dict("line" => i, "text" => first(strip(l), 60)))
        end
    end
    return Dict("reaches" => out, "unknown" => odd)
end
