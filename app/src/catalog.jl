# What can happen to a stand: activities in plain words, each with the keywords it stands for. The page builds its forms from this list.
#
# An activity has fields and a function `cards(p, date, c)` that returns the lines of the keyword file. `p(name)` is what the user entered (or the
# default), `date` the text of field 1, `c` has the helpers `c.species(list)` (one code, a group, or ALL) and `c.formula(expression)` (a number
# that is worked out when the time comes).

struct Activity
    id::String; group::String; title::String; keywords::String; icon::String; summary::String
    fields::Vector{Dict{String,Any}}
    cards::Function
    level::Int                    # 1: in the main list, 2: behind "more"
    timed::Bool                   # has a date
    variants::Vector{String}      # empty: everywhere
end
const ACTIVITIES = Activity[]
act(cards, id, group, title, keywords, icon, summary, fields...; level = 1, timed = true, variants = String[]) =
    push!(ACTIVITIES, Activity(id, group, title, keywords, icon, summary, collect(fields), cards, level, timed, variants))

"A field of a form. `more`: shown behind \"more settings\". `when`: shown only while another field has one of these values."
function fd(name, label, type, default = nothing; more = false, when = nothing, kw...)
    d = Dict{String,Any}("name" => name, "label" => label, "type" => type, "default" => default)
    more && (d["more"] = true); when === nothing || (d["when"] = Dict("field" => when[1], "is" => when[2]))
    for (k, v) in kw; d[String(k)] = v; end
    return d
end
opt(pairs...) = [Dict("value" => string(p[1]), "label" => p[2]) for p in pairs]
of_species(label = "Only these species"; help = "None chosen = all species.", kw...) = fd("species", label, "species", []; help, kw...)
dbh_from(d = nothing; kw...) = fd("dmin", "Trees from", "number", d; unit = "in", min = 0, term = "DBH", help = "Diameter at breast height. Empty = no limit.", kw...)
dbh_to(d = nothing; kw...) = fd("dmax", "to below", "number", d; unit = "in", min = 0, term = "DBH", help = "Diameter at breast height. Empty = no limit.", kw...)

"A number as FVS reads it in a field of ten characters."
function shown(x)
    x === nothing && return ""
    x isa AbstractString && return x
    x == round(x) && abs(x) < 1e8 && return string(Int(round(x)))
    s = @sprintf("%.4f", x); s = rstrip(s, '0'); return length(s) > 10 ? @sprintf("%.4g", x) : String(s)
end
"One card: the keyword and its fields, ten characters each."
card(kw, f...) = rstrip(rpad(kw, 10) * join(lpad(shown(x), 10) for x in f))
"A card one of whose fields is a formula: FVS then reads all fields but the first from PARMS()."
function card_f(kw, date, f...)
    any(x -> x isa Pair, f) || return [card(kw, date, f...)]
    s = rpad(kw, 10) * lpad(shown(date), 10) * "     PARMS(" * join((x isa Pair ? x[2] : isempty(shown(x)) ? "0" : shown(x) for x in f), ", ") * ")"; out = String[]
    while length(s) > 80                                                  # FVS reads 80 columns; after a "&" it reads on in the next line (opnewc.f)
        i = something(findprev(c -> c in "+-*/,", s, 79), 79); push!(out, s[1:i] * "&"); s = String(lstrip(s[i+1:end]))
    end
    return push!(out, s)
end
"The metric builds of FVS compare a stand density index and Curtis' relative density per acre (cuts.f) although their results are per hectare."
const _SDI_HA = 2.471; const _RD_METRIC = 0.2296 / sqrt(2.54); const _M3_HA = 0.06997
block(name, lines...; date = "") = [card(name, date); collect(Iterators.flatten(l isa AbstractString ? (l,) : l for l in lines)); "END"]
pct(x) = x === nothing ? nothing : x / 100
or(x, d) = x === nothing ? d : x

# ---- cutting -------------------------------------------------------------------------------------------------------------------------------------
const _MEASURE = opt("share" => "this share of the basal area is cut", "ba" => "down to a basal area", "tpa" => "down to a number of trees", "sdi" => "down to a stand density index",
    "maxsdi" => "down to a share of the maximum density", "cover" => "down to a canopy cover", "rd" => "down to a relative density (Curtis)", "silvah" => "down to a relative density (SILVAH, Northeast)")
_amount() = [fd("measure", "How much", "choice", "share"; options = _MEASURE, term = "Residual"),
    fd("share", "Cut", "slider", 30; unit = "% of the basal area", min = 5, max = 95, step = 5, when = ("measure", ["share"]), term = "Basal area"),
    fd("ba", "Leave", "slider", 80; unit = "sq ft/acre", min = 0, max = 300, step = 5, when = ("measure", ["ba"]), term = "Basal area"),
    fd("tpa", "Leave", "slider", 150; unit = "trees/acre", min = 0, max = 1000, step = 10, when = ("measure", ["tpa"]), term = "Trees per acre"),
    fd("sdi", "Leave", "slider", 200; unit = "SDI", min = 0, max = 800, step = 10, when = ("measure", ["sdi"]), term = "Stand density index"),
    fd("maxsdi", "Leave", "slider", 35; unit = "% of the maximum", min = 5, max = 90, step = 5, when = ("measure", ["maxsdi"]), term = "Maximum stand density index"),
    fd("cover", "Leave", "slider", 50; unit = "% of the ground covered", min = 5, max = 95, step = 5, when = ("measure", ["cover"]), term = "Canopy cover"),
    fd("rd", "Leave", "slider", 35; unit = "relative density", min = 5, max = 100, step = 5, when = ("measure", ["rd", "silvah"]), help = "Basal area divided by the square root of the quadratic mean diameter.")]
"Basal area (attribute 2) or trees (1) per acre of the trees that may be cut, as an expression of the event monitor."
_present(k, sp, lo, hi) = sp == "ALL" && lo <= 0 && hi >= 999 ? ("BTPA", "BBA")[k] : "SPMCDBH($k,$sp,0,$(shown(lo)),$(shown(hi)))"
"Thin to a density. `dir`: 0 all sizes alike, 1 from below, 2 from above."
function thin(p, date, c, dir)
    lo, hi = or(p("dmin"), 0), or(p("dmax"), 999); eff = pct(or(p("efficiency"), 100)); m = p("measure"); out = String[]
    sp = c.species(something(p("species"), [])); keep = something(p("keep"), []); early = something(p("prefer"), [])
    isempty(keep) || push!(out, card("SPLEAVE", date, c.species(keep), 1)); isempty(early) || push!(out, card("SPECPREF", date, c.species(early), 500))
    if m in ("share", "ba", "tpa")
        k = m == "tpa" ? 1 : 2; now_ = _present(k, dir == 0 ? sp : "ALL", lo, hi)
        if dir == 0
            cut = m == "share" ? pct(p("share")) : c.formula("MAX(0,1-$(shown(p(m)))/MAX(0.01,$now_))")
            append!(out, card_f("THINDBH", date, lo, hi, cut, sp, 0, 0))
        else
            goal = m == "share" ? c.formula("$now_*$(shown(1 - pct(p("share"))))") : p(m)
            append!(out, card_f(m == "tpa" ? ("THINBTA", "THINATA")[dir] : ("THINBBA", "THINABA")[dir], date, goal, eff, lo, hi, or(p("hmin"), 0), or(p("hmax"), 999)))
        end
    else
        goal = m == "maxsdi" ? c.formula("BSDIMAX*$(shown(pct(p("maxsdi")) / (c.metric ? _SDI_HA : 1)))") : p(m == "silvah" ? "rd" : m); c.metric && m == "sdi" && (goal /= _SDI_HA); c.metric && m == "rd" && (goal /= _RD_METRIC)
        append!(out, card_f(Dict("sdi" => "THINSDI", "maxsdi" => "THINSDI", "cover" => "THINCC", "rd" => "THINRDEN", "silvah" => "THINRDSL")[m], date, goal, eff, sp, lo, hi, dir))
    end
    return out
end
const _BY_DENSITY = ["sdi", "maxsdi", "cover", "rd", "silvah"]
_thin_more(; species = true) = [fd("keep", "Never cut", "species", []; help = "These species are spared, in this and in all later cuts of the plan.", more = true),
    fd("prefer", "Cut these species first", "species", []; more = true, help = "It stays so for later cuts."), (species ? of_species(; more = true) : of_species(; more = true, when = ("measure", _BY_DENSITY))), dbh_from(; more = true), dbh_to(; more = true),
    fd("efficiency", "Share of the chosen trees that is really cut", "number", 100; unit = "%", min = 1, max = 100, more = true, term = "Cutting efficiency")]
_heights() = [fd("hmin", "Height from", "number"; unit = "ft", min = 0, more = true, when = ("measure", ["share", "ba", "tpa"])), fd("hmax", "to below", "number"; unit = "ft", min = 0, more = true, when = ("measure", ["share", "ba", "tpa"]))]

act("thin_below", "cut", "Take out the small trees", "THINBBA, THINBTA, THINSDI, THINCC, THINRDEN", "thin-below",
    "Cuts the thinnest trees first, until enough is cut. The big trees get more light and water. Foresters call it thinning from below.",
    _amount()..., _thin_more(species = false)..., _heights()...) do p, date, c; thin(p, date, c, 1); end
act("thin_above", "cut", "Take out the big trees", "THINABA, THINATA, THINSDI, THINCC, THINRDEN", "thin-above",
    "Cuts the thickest trees first. It gives the most valuable wood now and leaves the small trees to grow. Foresters call it thinning from above.",
    _amount()..., _thin_more(species = false)..., _heights()...) do p, date, c; thin(p, date, c, 2); end
act("thin_even", "cut", "Take out some of every size", "THINDBH, THINSDI, THINCC, THINRDEN", "thin-even",
    "Cuts the same share of small, middle and big trees, as when rows of trees are taken out by machine.",
    _amount()..., _thin_more()...) do p, date, c; thin(p, date, c, 0); end
act("cut_range", "cut", "Take out certain trees", "THINDBH, THINHT", "target",
    "Cuts trees of the species and sizes you name, for example all lodgepole pine above 10 inches.",
    of_species("Which species"), fd("by", "Size by", "choice", "dbh"; options = opt("dbh" => "diameter", "height" => "height"), term = "DBH"),
    dbh_from(; when = ("by", ["dbh"])), dbh_to(; when = ("by", ["dbh"])), fd("hmin", "Height from", "number"; unit = "ft", min = 0, when = ("by", ["height"])), fd("hmax", "to below", "number"; unit = "ft", min = 0, when = ("by", ["height"])),
    fd("share", "Cut", "slider", 100; unit = "% of them", min = 5, max = 100, step = 5), fd("tpa", "Leave at least", "number"; unit = "trees/acre", min = 0, more = true, term = "Trees per acre"),
    fd("ba", "Leave at least", "number"; unit = "sq ft/acre", min = 0, more = true, term = "Basal area")) do p, date, c
    h = p("by") == "height"; [card(h ? "THINHT" : "THINDBH", date, or(p(h ? "hmin" : "dmin"), 0), or(p(h ? "hmax" : "dmax"), 999), pct(p("share")), c.species(p("species")), or(p("tpa"), 0), or(p("ba"), 0))]
end
act("clearcut", "harvest", "Cut everything", "THINDBH", "clearcut",
    "All trees above a size are cut at once. A few old trees can be left standing. Foresters call it a clearcut.",
    fd("dmin", "Cut trees from", "number", 0; unit = "in", min = 0, term = "DBH", help = "0 = also the smallest."), fd("legacy", "Leave standing", "number", 0; unit = "trees/acre", min = 0, help = "Seed trees, or homes for birds."),
    fd("legacy_dbh", "These trees are thicker than", "number", 20; unit = "in", min = 0, term = "DBH", more = true),
    fd("keep", "Never cut", "species", []; more = true)) do p, date, c
    out = isempty(p("keep")) ? String[] : [card("SPLEAVE", date, c.species(p("keep")), 1)]; n = or(p("legacy"), 0); d = or(p("legacy_dbh"), 20); lo = or(p("dmin"), 0)
    n > 0 ? append!(out, [card("THINDBH", date, lo, max(d, lo), 1, "ALL", 0, 0), card("THINDBH", date, max(d, lo), 999, 1, "ALL", n, 0)]) : push!(out, card("THINDBH", date, lo, 999, 1, "ALL", 0, 0))
end
act("seed_tree", "harvest", "Leave seed trees, cut them later", "THINATA/THINBTA, THINDBH", "seed-tree",
    "Cuts all but a few big trees. They drop seed for the next forest and are cut once the seedlings stand.",
    fd("leave", "Seed trees", "number", 10; unit = "trees/acre", min = 1, term = "Trees per acre"), fd("species", "Best seed trees", "species", []; help = "Other species are cut first."),
    fd("later", "Cut the seed trees after", "number", 10; unit = "years", min = 1, max = 200, help = "Empty = never."), fd("last", "Even then leave", "number", 0; unit = "trees/acre", min = 0, more = true),
    fd("dmin", "In the last cut, spare seedlings thinner than", "number", 5; unit = "in", min = 0, more = true)) do p, date, c
    out = isempty(p("species")) ? String[] : [card("SPECPREF", date, c.species(p("species")), -500)]
    push!(out, card("THINBTA", date, p("leave"), 1, 0, 999, 0, 999)); p("later") === nothing || push!(out, card("THINDBH", c.later(p("later")), or(p("dmin"), 0), 999, 1, "ALL", or(p("last"), 0), 0)); out
end
act("shelterwood", "harvest", "Harvest in steps under shelter", "THINBBA, THINDBH", "shelterwood",
    "Opens the forest in two or three cuts, so that seedlings grow up under the shelter of the old trees. Foresters call it a shelterwood.",
    fd("prep", "First, a light cut that leaves", "number"; unit = "sq ft/acre", min = 0, term = "Basal area", help = "Empty = no light cut."), fd("prep_years", "Years until the main cut", "number", 10; unit = "years", min = 1, more = true),
    fd("leave", "The main cut leaves", "number", 50; unit = "sq ft/acre", min = 0, term = "Basal area"), fd("later", "The old trees go after", "number", 15; unit = "years", min = 1), fd("last", "Leave standing for good", "number", 0; unit = "trees/acre", min = 0),
    fd("dmin", "In the last cut, spare trees thinner than", "number", 6; unit = "in", min = 0, more = true), fd("species", "Best seed trees", "species", []; more = true)) do p, date, c
    out = isempty(p("species")) ? String[] : [card("SPECPREF", date, c.species(p("species")), -500)]; two = p("prep") !== nothing; d2 = two ? c.later(or(p("prep_years"), 10)) : date
    two && push!(out, card("THINBBA", date, p("prep"), 1, 0, 999, 0, 999))
    append!(out, [card("THINBBA", d2, p("leave"), 1, 0, 999, 0, 999), card("THINDBH", c.later(or(p("later"), 15) + (two ? or(p("prep_years"), 10) : 0)), or(p("dmin"), 0), 999, 1, "ALL", or(p("last"), 0), 0)])
end
act("selection", "harvest", "Keep a mix of all ages", "THINQFA", "selection",
    "Cuts so that many small, fewer middle and a few big trees stay. Repeated every 10 to 20 years the forest never looks cut. Foresters call it selection cutting; Q says how fast the numbers fall with size.",
    fd("units", "Leave a total of", "choice", "ba"; options = opt("ba" => "basal area", "tpa" => "trees", "sdi" => "stand density index")), fd("target", "Total", "number", 70; min = 1, help = "In sq ft/acre, trees/acre or SDI."),
    fd("q", "Q: each smaller class has this many times more trees", "number", 1.4; min = 1, max = 3, step = 0.1), dbh_from(2; more = true), fd("dmax", "to", "number", 24; unit = "in", min = 1, more = true, help = "Bigger trees are left alone."),
    fd("width", "Width of a class", "number", 2; unit = "in", min = 0.5, more = true), of_species(; more = true)) do p, date, c
    [card("THINQFA", date, or(p("dmin"), 0), or(p("dmax"), 24), c.species(p("species")), or(p("q"), 1.4), or(p("width"), 2), p("target")), string(Dict("ba" => 0, "tpa" => 1, "sdi" => 2)[p("units")])]
end
act("auto_thin", "cut", "Thin whenever it gets too dense", "THINAUTO", "repeat", "Watches the stand and thins it from below each time it is crowded.",
    fd("upper", "Cut when the stand reaches", "slider", 60; unit = "% of full stocking", min = 20, max = 100, step = 5, term = "Stocking"), fd("lower", "Cut down to", "slider", 45; unit = "% of full stocking", min = 10, max = 90, step = 5, term = "Stocking"),
    fd("efficiency", "Share of the chosen trees that is really cut", "number", 100; unit = "%", min = 1, max = 100, more = true)) do p, date, c; [card("THINAUTO", date, p("lower"), p("upper"), pct(p("efficiency")))]; end
act("thin_points", "cut", "Thin each sample plot by itself", "SETPTHIN, THINPT", "grid", "Cuts down to the same density on every plot, so that no part is left crowded or bare.",
    fd("metric", "Measure", "choice", "2"; options = opt(1 => "trees per acre", 2 => "basal area", 3 => "stand density index", 4 => "canopy cover", 5 => "relative density (Curtis)")), fd("leave", "Leave", "number", 80; min = 0),
    fd("dir", "Which trees first", "choice", "1"; options = opt(1 => "small ones", 2 => "big ones", 0 => "every size")), fd("point", "Only plot number", "number"; min = 0, help = "Empty = every plot.", more = true), of_species(; more = true), dbh_from(; more = true), dbh_to(; more = true);
    level = 2) do p, date, c; [card("SETPTHIN", date, or(p("point"), 0), p("metric")), card("THINPT", date, p("leave") / (c.metric ? get(Dict("3" => _SDI_HA, "5" => _RD_METRIC), p("metric"), 1) : 1), 1, c.species(p("species")), or(p("dmin"), 0), or(p("dmax"), 999), p("dir"))]; end
act("cut_marked", "cut", "Cut the trees that were marked", "THINPRSC", "mark", "Cuts the trees whose “mark for cutting” in the tree list is 2 or more.", fd("share", "Cut", "slider", 100; unit = "% of them", min = 5, max = 100, step = 5); level = 2) do p, date, c
    [card("THINPRSC", date, pct(p("share")))]; end
act("which_first", "cut", "Which trees go first", "SPECPREF, SPLEAVE, TCONDMLT", "order", "Species that all later cuts take first, leave for last, or never touch.",
    fd("first", "Cut first", "species", []), fd("last", "Cut last", "species", []), fd("never", "Never cut", "species", []), fd("damaged", "Weight of damaged trees", "number"; more = true, help = "The higher, the sooner trees with a mark for management are cut (TCONDMLT)."),
    fd("crowded", "Weight of crowded plots", "number"; more = true, help = "The higher, the sooner trees on plots with much basal area are cut (TCONDMLT)."); level = 2) do p, date, c
    out = String[]; isempty(p("first")) || push!(out, card("SPECPREF", date, c.species(p("first")), 500)); isempty(p("last")) || push!(out, card("SPECPREF", date, c.species(p("last")), -500))
    isempty(p("never")) || push!(out, card("SPLEAVE", date, c.species(p("never")), 1)); (p("damaged"), p("crowded")) == (nothing, nothing) || push!(out, card("TCONDMLT", date, or(p("damaged"), 0), 0, or(p("crowded"), 0))); out
end
act("cut_rules", "cut", "Smallest cut worth doing", "MINHARV", "scale", "A cut that would bring less than this is not done at all.",
    fd("ba", "Basal area", "number"; unit = "sq ft/acre", min = 0, term = "Basal area"), fd("total", "Total volume", "number"; unit = "cu ft/acre", min = 0), fd("merch", "Merchantable volume", "number"; unit = "cu ft/acre", min = 0, term = "Merchantable volume"),
    fd("saw", "Sawlog volume", "number"; unit = "cu ft/acre", min = 0, not = METRIC), fd("board", "Board feet", "number"; unit = "bd ft/acre", min = 0, term = "Board foot", not = METRIC),
    fd("net", "Net merchantable volume", "number"; unit = "cu ft/acre", min = 0, only = ["ON"]); level = 2) do p, date, c         # BC and ON: another order, and the net volume in cubic feet per acre (metric/vbase/initre.f:2126-2150)
    [c.metric ? card("MINHARV", date, p("merch"), or(p("net"), 0) / _M3_HA, p("ba"), p("total")) : card("MINHARV", date, p("ba"), p("total"), p("merch"), p("saw"), p("board"))]; end

# ---- new trees ---------------------------------------------------------------------------------------------------------------------------------------
_origin(kw) = (p, date, c) -> begin
    prep = p("prep"); lines = [card(kw, date, s, p("tpa"), p("survival"), p("age"), p("height"), p("shade")) for s in (isempty(p("species")) ? throw(Problem(400, "Choose a species to plant or to seed.")) : p("species"))]
    prep in (nothing, "none") || pushfirst!(lines, card(prep == "burn" ? "BURNPREP" : "MECHPREP", date, p("prep_share")))
    p("sprouts") == "no" && push!(lines, "NOSPROUT")
    block("ESTAB", lines; date)
end
_new_trees(n, s) = [fd("species", "Species", "species", []; required = true, help = "With several species, each gets this number of trees."), fd("tpa", "Number", "slider", n; unit = "trees/acre", min = 10, max = 1500, step = 10, term = "Trees per acre"),
    fd("survival", "Survive the first years", "slider", s; unit = "%", min = 5, max = 100, step = 5), fd("prep", "Prepare the ground", "choice", "none"; options = opt("none" => "no", "machine" => "by machine", "burn" => "by a light fire"), term = "Site preparation"),
    fd("prep_share", "on", "slider", 80; unit = "% of the area", min = 5, max = 100, step = 5, when = ("prep", ["machine", "burn"])), fd("age", "Age of the seedlings", "number"; unit = "years", min = 0, max = 30, more = true),
    fd("height", "Height", "number"; unit = "ft", min = 0, more = true, help = "Empty = as usual for the species."), fd("shade", "Where", "choice", "0"; options = opt(0 => "anywhere", 1 => "in the open", 2 => "in the shade"), more = true),
    fd("sprouts", "Stumps sprout again", "choice", "yes"; options = opt("yes" => "yes, if the species does so", "no" => "no"), more = true, term = "Stump sprout")]
act(_origin("PLANT"), "plant", "grow", "Plant trees", "ESTAB, PLANT", "plant", "Sets out seedlings. Usually after a harvest, when there is light on the ground.", _new_trees(300, 80)...)
act(_origin("NATURAL"), "seedlings", "grow", "Seedlings come up by themselves", "ESTAB, NATURAL", "seedling", "Seed falls from trees nearby. You say which species and how many come up.", _new_trees(200, 70)...)
act("sprouts", "grow", "How stumps sprout", "ESTAB, SPROUT", "sprout", "More, fewer, taller or no shoots from the stumps of cut trees.", fd("on", "Stumps sprout", "choice", "yes"; options = opt("yes" => "yes", "no" => "no"), term = "Stump sprout"),
    of_species(; when = ("on", ["yes"])), fd("number", "Number of shoots, times", "number", 1; min = 0, step = 0.1, when = ("on", ["yes"])), fd("height", "Height, times", "number", 1; min = 0, step = 0.1, when = ("on", ["yes"])), dbh_from(; when = ("on", ["yes"])), dbh_to(; when = ("on", ["yes"])); level = 2) do p, date, c
    sp = isempty(p("species")) ? [0] : [c.species([s]) for s in p("species")]      # one card each: FVS ignores a card for a species that does not sprout
    block("ESTAB", p("on") == "no" ? "NOSPROUT" : [card("SPROUT", date, s, p("number"), p("height"), or(p("dmin"), 0), or(p("dmax"), 999)) for s in sp]; date); end
act("seed_rate", "grow", "More or fewer wild seedlings", "ESTAB, STOCKADJ", "scale", "Changes how many seedlings the model adds by itself, in regions where it does so (IE, KT, EM, CI, AK and others with automatic seedlings).",
    fd("times", "Seedlings, times", "number", 1; min = 0, step = 0.1, help = "0 = none, 2 = twice as many."); level = 2) do p, date, c; block("ESTAB", card("STOCKADJ", date, p("times")); date); end
act("fertilize", "grow", "Fertilize", "FERTILIZ", "fertilizer", "Spreads 200 lb of nitrogen per acre. Trees grow faster for about ten years. Works for Douglas-fir in the West.",
    fd("strength", "Strength of the effect", "slider", 100; unit = "%", min = 10, max = 200, step = 10)) do p, date, c; [card("FERTILIZ", date, 200, nothing, nothing, pct(p("strength")))]; end
act("prune", "grow", "Prune the lower branches", "PRUNE", "prune", "Takes branches off so that the lower stem grows wood without knots, and fire cannot climb.",
    fd("height", "Up to a height of", "number", 12; unit = "ft", min = 1), fd("share", "But at most this share of the crown", "slider", 50; unit = "%", min = 10, max = 90, step = 5, term = "Crown ratio"), of_species(), dbh_from(; more = true), dbh_to(; more = true)) do p, date, c
    [card("PRUNE", date, 2, p("height"), pct(p("share")), c.species(p("species")), or(p("dmin"), 0), or(p("dmax"), 99))]; end

# ---- fire ------------------------------------------------------------------------------------------------------------------------------------------------
act("burn", "fire", "Burn on purpose, on a calm day", "FMIN, SIMFIRE", "burn", "A low fire in good weather. It takes away dead wood and small trees. Foresters call it a prescribed fire.",
    fd("wind", "Wind", "slider", 8; unit = "mph", min = 0, max = 30), fd("moisture", "The dead wood is", "choice", "3"; options = opt(1 => "very dry", 2 => "dry", 3 => "moist", 4 => "wet"), term = "Fuel"), fd("temp", "Air temperature", "number", 70; unit = "°F"),
    fd("area", "Burns", "slider", 70; unit = "% of the area", min = 5, max = 100, step = 5), fd("season", "Season", "choice", "3"; options = opt(1 => "early spring", 2 => "before the leaves are full", 3 => "after the leaves are full", 4 => "autumn"), more = true),
    fd("kill", "Trees can die", "choice", "1"; options = opt(1 => "yes", 0 => "no"), more = true)) do p, date, c; block("FMIN", card("SIMFIRE", date, p("wind"), p("moisture"), p("temp"), p("kill"), p("area"), p("season"))); end
act("wildfire", "fire", "Wildfire on a hot, windy day", "FMIN, SIMFIRE", "wildfire", "What would a bad fire do? Compare it with the same fire in a thinned stand.",
    fd("wind", "Wind", "slider", 25; unit = "mph", min = 0, max = 60), fd("moisture", "The dead wood is", "choice", "1"; options = opt(1 => "very dry", 2 => "dry", 3 => "moist", 4 => "wet"), term = "Fuel"), fd("temp", "Air temperature", "number", 85; unit = "°F"),
    fd("area", "Burns", "slider", 100; unit = "% of the area", min = 5, max = 100, step = 5), fd("season", "Season", "choice", "3"; options = opt(1 => "early spring", 2 => "before the leaves are full", 3 => "after the leaves are full", 4 => "autumn"), more = true)) do p, date, c
    block("FMIN", card("SIMFIRE", date, p("wind"), p("moisture"), p("temp"), 1, p("area"), p("season"))); end
act("salvage", "fire", "Take out dead trees", "FMIN, SALVAGE", "salvage", "Cuts trees that died not long ago, for example after a fire.", fd("share", "Take", "slider", 90; unit = "% of them", min = 5, max = 100, step = 5, term = "Salvage"),
    fd("age", "Dead for at most", "number", 5; unit = "years", min = 0), dbh_from(10), dbh_to(; more = true), fd("state", "Which", "choice", "1"; options = opt(0 => "all", 1 => "only sound ones", 2 => "only rotten ones"), more = true, term = "Snag"),
    fd("leave", "Of these, leave on the ground", "slider", 0; unit = "%", min = 0, max = 100, step = 5, more = true)) do p, date, c; block("FMIN", card("SALVAGE", date, or(p("dmin"), 0), or(p("dmax"), 999), p("age"), p("state"), pct(p("share")), pct(p("leave")))); end
act("piles", "fire", "Burn the piles", "FMIN, PILEBURN", "pile", "Branches and tops left by a cut are heaped up and burned.", fd("kind", "How", "choice", "1"; options = opt(1 => "many small heaps", 2 => "a few big piles")), fd("area", "On", "slider", 70; unit = "% of the area", min = 5, max = 100, step = 5),
    fd("collect", "Collect", "slider", 80; unit = "% of the dead wood there", min = 5, max = 100, step = 5, term = "Slash"), fd("burned", "Burns up", "slider", 80; unit = "% of the piles", min = 5, max = 100, step = 5, more = true), fd("kill", "Trees killed close by", "number", 0; unit = "%", min = 0, max = 100, more = true)) do p, date, c
    block("FMIN", card("PILEBURN", date, p("kind"), p("area"), p("collect"), p("burned"), p("kill"))); end
act("chip", "fire", "Crush or chip the undergrowth", "THINDBH, YARDLOSS, FMIN, FUELTRET, FUELMOVE", "chip", "A machine shreds small trees and leaves the chips on the ground. Foresters call it mastication.",
    fd("dmax", "Trees thinner than", "number", 6; unit = "in", min = 0.1, term = "DBH"), fd("share", "Shred", "slider", 90; unit = "% of them", min = 5, max = 100, step = 5)) do p, date, c
    [card("YARDLOSS", date, 1, 1, 1); card("THINDBH", date, 0, p("dmax"), pct(p("share")), "ALL", 0, 0); block("FMIN", card("FUELTRET", date, 2, 1, -1))]; end
act("leave_wood", "fire", "Leave part of the cut wood", "YARDLOSS", "log", "How much of a cut stays in the forest as logs and branches.", fd("share", "Leave", "slider", 10; unit = "% of the wood", min = 0, max = 100, step = 5), fd("down", "Of it lying on the ground", "slider", 100; unit = "%", min = 0, max = 100, step = 5),
    fd("crown", "Branches and tops left", "slider", 100; unit = "%", min = 0, max = 100, step = 5, term = "Slash"); level = 2) do p, date, c; [card("YARDLOSS", date, pct(p("share")), pct(p("down")), pct(p("crown")))]; end
act("fuel_bed", "fire", "Dead wood at the start", "FMIN, FUELINIT, FUELSOFT", "log", "What lies on the ground in the first year. Empty = the model's own guess.",
    (fd(n, l, "number"; unit = "tons/acre", min = 0, term = "Fuel", more = m) for (n, l, m) in (("f1", "Thinner than 1 in", false), ("f2", "1 to 3 in", false), ("f3", "3 to 6 in", false), ("f4", "6 to 12 in", false), ("f5", "12 to 20 in", false), ("f6", "Litter", false), ("f7", "Duff", false),
        ("s1", "Rotten, under ¼ in", true), ("s2", "Rotten, ¼ to 1 in", true), ("s3", "Rotten, 1 to 3 in", true), ("s4", "Rotten, 3 to 6 in", true), ("s5", "Rotten, 6 to 12 in", true), ("s6", "Rotten, 12 to 20 in", true)))...; level = 2, timed = false) do p, date, c
    a = [p("f$i") for i in 1:7]; b = [p("s$i") for i in 1:6]; l = String[]; all(isnothing, a) || push!(l, card("FUELINIT", a...)); all(isnothing, b) || push!(l, card("FUELSOFT", b...)); isempty(l) ? l : block("FMIN", l)
end

# ---- trouble -----------------------------------------------------------------------------------------------------------------------------------------------
act("die", "trouble", "Some trees die", "FIXMORT", "die", "A storm, a drought, beetles, or killing trees on purpose by girdling: you say which trees and how many.",
    fd("share", "Die", "slider", 30; unit = "% of the trees", min = 1, max = 100, term = "Mortality"), of_species("Which species"), dbh_from(), dbh_to(),
    fd("combine", "Besides the usual deaths", "choice", "2"; options = opt(2 => "whichever is higher", 1 => "in addition", 0 => "instead"), more = true), fd("which", "Which first", "choice", "0"; options = opt(0 => "all alike", 10 => "small ones", 20 => "big ones"), more = true)) do p, date, c
    [card("FIXMORT", date, isempty(p("species")) ? 0 : c.species(p("species")), pct(p("share")), or(p("dmin"), 0), or(p("dmax"), 999), p("combine"), p("which"))]; end
act("mistletoe_cut", "trouble", "Cut trees with dwarf mistletoe", "THINMIST", "mistletoe", "Takes out trees infected by this parasite, so that fewer neighbors catch it. Only for the western regions.",
    fd("rating", "Cut trees with", "choice", "0"; options = opt(0 => "any infection", 1 => "rating 1", 2 => "rating 2", 3 => "rating 3", 4 => "rating 4", 5 => "rating 5", 6 => "rating 6, the worst"), term = "Dwarf mistletoe"), dbh_from(), dbh_to(), fd("share", "Cut", "slider", 100; unit = "% of them", min = 5, max = 100, step = 5);
    level = 2) do p, date, c; [card("THINMIST", date, p("rating"), or(p("dmin"), 0), or(p("dmax"), 999), pct(p("share")))]; end
act("mistletoe_first", "trouble", "Trees with mistletoe go first", "MISTOE, MISTPREF", "mistletoe", "All later cuts take infected trees before healthy ones.", of_species(), fd("weight", "How strongly", "number", 100; min = 0, help = "Added to the priority for each step of the rating."); level = 2) do p, date, c
    sp = isempty(p("species")) ? [0] : [c.species([s]) for s in p("species")]; points = join((Int(round(p("weight") * i)) for i in 1:6), " ")       # this keyword knows no groups of species
    block("MISTOE", (l for s in sp for l in (card("MISTPREF", date, s), points))...); end
act("root_disease", "trouble", "Root disease is in the stand", "RDIN, RRTYPE, RRINIT, SAREA", "roots", "A fungus lives in the roots, spreads from tree to tree and kills them. The forest left alone has it too.",
    fd("kind", "Which one", "choice", "3"; options = opt("3" => "Armillaria root rot", "4" => "Laminated root rot (Phellinus)", "1" => "Annosus of pines", "2" => "Annosus of firs and spruces"), term = "Root disease"), fd("centers", "Number of infected places", "slider", 5; min = 1, max = 100, step = 1),
    fd("sick", "Sick trees there", "number", 20; unit = "trees/acre", min = 0), fd("sound", "Healthy trees there", "number", 50; unit = "trees/acre", min = 0), fd("roots", "Share of their roots that is infected", "slider", 10; unit = "%", min = 1, max = 100, step = 1, more = true),
    fd("area", "Size of all these places", "number", 5; unit = "acre", min = 0.01), fd("stand", "Size of the stand", "number", 20; unit = "acre", min = 0.01); level = 2, timed = false) do p, date, c
    or(p("area"), 1) <= or(p("stand"), 1) || throw(Problem(400, "The infected places cannot be larger than the stand."; field = "area"))
    block("RDIN", [card("SAREA", p("stand")), card("RRTYPE", p("kind")), card("RRINIT", 0, p("centers"), p("sick"), p("sound"), pct(p("roots")), p("area"), p("kind"))]); end
act("stumps", "trouble", "Stop root disease at the stumps", "RDIN, PSTUMP, BORATE", "stump", "Pulls stumps out, or treats them with borax, so that root disease does not spread. Add “Root disease is in the stand” too.",
    fd("how", "How", "choice", "pull"; options = opt("pull" => "pull the stumps out", "borate" => "put borax on fresh stumps"), term = "Root disease"), fd("share", "Of the stumps", "slider", 90; unit = "%", min = 5, max = 100, step = 5), fd("dmin", "Stumps from", "number", 0; unit = "in", min = 0); level = 2) do p, date, c
    block("RDIN", card(p("how") == "pull" ? "PSTUMP" : "BORATE", date, pct(p("share")), or(p("dmin"), 0))); end

# ---- assumptions -----------------------------------------------------------------------------------------------------------------------------------------------
act("faster", "assume", "Trees grow faster or slower", "BAIMULT, HTGMULT, REGDMULT, REGHMULT, CRNMULT", "growth", "Changes the growth the model works out, from this year on. Useful for “what if”.",
    fd("what", "What", "choice", "BAIMULT"; options = opt("BAIMULT" => "thickness of big trees", "HTGMULT" => "height of big trees", "REGDMULT" => "thickness of small trees", "REGHMULT" => "height of small trees", "CRNMULT" => "crowns"), term = "Growth model"),
    fd("times", "Growth, times", "number", 1.1; min = 0, step = 0.05, help = "1.1 = ten percent more, 0.9 = ten percent less."), of_species(), dbh_from(; more = true), dbh_to(; more = true); level = 2) do p, date, c
    small = p("what") in ("REGDMULT", "REGHMULT"); [card(p("what"), date, isempty(p("species")) ? 0 : c.species(p("species")), p("times"), (small ? () : (or(p("dmin"), 0), or(p("dmax"), 999)))...)]; end
act("bad_years", "assume", "A few good or bad years", "FIXDG, FIXHTG", "growth", "Changes the growth of one period only, for example in a drought.", fd("dg", "Thickness growth, times", "number", 0.7; min = 0, step = 0.05), fd("hg", "Height growth, times", "number", 0.8; min = 0, step = 0.05), of_species(); level = 2) do p, date, c
    s = isempty(p("species")) ? 0 : c.species(p("species")); [card("FIXDG", date, s, p("dg"), 0, 999), card("FIXHTG", date, s, p("hg"), 0, 999)]; end
act("deaths", "assume", "More or fewer deaths", "MORTMULT", "die", "Changes how many trees die each period, from this year on.", fd("times", "Deaths, times", "number", 1.5; min = 0, step = 0.1, term = "Mortality"), of_species(), dbh_from(), dbh_to(); level = 2) do p, date, c
    [card("MORTMULT", date, isempty(p("species")) ? 0 : c.species(p("species")), p("times"), or(p("dmin"), 0), or(p("dmax"), 999))]; end
act("climate", "assume", "The climate changes", "CLIMATE, CLIMDATA, MXDENMLT, GROWMULT, MORTMULT", "growth", "Growth, deaths and how dense the stand can get follow a forecast of the climate. It needs a table with the climate of your stands: bring the file (.csv) on the page “Stands”.",
    fd("scenario", "Forecast", "scenario", ""; required = true, help = "The name of the climate scenario in the table, for example CGCM3_A2."), fd("growth", "How much of the effect on growth counts", "number", 1; min = 0, step = 0.1, more = true), fd("deaths", "How much of the effect on deaths counts", "number", 1; min = 0, step = 0.1, more = true),
    fd("trees", "New trees that suit the climate come up", "choice", "no"; options = opt("no" => "no", "yes" => "yes"), more = true); level = 2, timed = false) do p, date, c
    l = ["CLIMATE", "CLIMDATA", String(p("scenario")), "@PROJECT/FVS_Climate.csv"]; or(p("growth"), 1) == 1 || push!(l, card("GROWMULT", 0, 0, p("growth"))); or(p("deaths"), 1) == 1 || push!(l, card("MORTMULT", 0, 0, p("deaths")))
    p("trees") == "yes" && push!(l, "AUTOESTB"); [l; "END"]; end
act("limit", "assume", "How dense a stand can get", "SDIMAX, BAMAX", "scale", "The most the ground can carry. Above it, trees die for lack of light and water.", fd("sdi", "Maximum density index", "number"; min = 1, term = "Maximum stand density index"), of_species("for these species"),
    fd("lo", "Crowding deaths begin at", "number"; unit = "%", min = 10, max = 95, more = true), fd("hi", "and hold the stand at", "number"; unit = "%", min = 10, max = 95, more = true), fd("ba", "Maximum basal area", "number"; unit = "sq ft/acre", min = 1, term = "Basal area"); level = 2, timed = false) do p, date, c
    out = String[]; p("ba") === nothing || push!(out, card("BAMAX", p("ba"))); (p("sdi"), p("lo"), p("hi")) == (nothing, nothing, nothing) || push!(out, card("SDIMAX", isempty(p("species")) ? "" : c.species(p("species")), p("sdi"), nothing, nothing, p("lo"), p("hi"))); out; end
act("site", "assume", "Better or poorer ground", "SETSITE", "mountain", "Changes the site index, the habitat type or the density limits from this year on.", fd("si", "Site index", "number"; min = 1, term = "Site index"), fd("how", "is", "choice", "0"; options = opt(0 => "the new value", 1 => "a change in percent")), of_species(; more = true),
    fd("habitat", "Habitat type code", "number"; term = "Habitat type", more = true), fd("ba", "Maximum basal area", "number"; unit = "sq ft/acre", more = true), fd("sdi", "Maximum density index", "number"; more = true); level = 2) do p, date, c
    [card("SETSITE", date, p("habitat"), p("ba"), isempty(p("species")) ? 0 : c.species(p("species")), p("si"), p("how"), p("sdi"))]; end
act("products", "assume", "What counts as usable wood", "VOLUME, BFVOLUME", "log", "Smallest diameters and stump height for merchantable wood and sawlogs.", of_species(), fd("dmin", "Usable from a diameter of", "number"; unit = "in", min = 0, term = "Merchantable volume"), fd("top", "up to where the stem is", "number"; unit = "in", min = 0, help = "Diameter inside the bark at the thin end."), fd("stump", "Stump height", "number"; unit = "ft", min = 0),
    fd("sdmin", "Sawlogs from a diameter of", "number"; unit = "in", min = 0), fd("stop", "up to where the stem is", "number"; unit = "in", min = 0), fd("sstump", "Stump height for sawlogs", "number"; unit = "ft", min = 0, more = true); level = 2, timed = false) do p, date, c
    s = isempty(p("species")) ? 0 : c.species(p("species")); out = [card("VOLUME", 0, s, p("dmin"), p("top"), p("stump"), nothing, nothing)]
    saw = (p("sdmin"), p("stop"), p("sstump")); all(isnothing, saw) || (out[1] = rstrip(rpad(out[1], 80)); push!(out, card("BFVOLUME", 0, s, saw...))); out; end

# ---- money ---------------------------------------------------------------------------------------------------------------------------------------------------------
act("money", "money", "Count costs and income", "ECON, STRTECON, HRVRVN, HRVVRCST, HRVFXCST, ANNUCST, PLANTCST", "money", "Adds what the plan costs and earns, in today's dollars per acre.",
    fd("rate", "Interest", "number", 4; unit = "% a year", min = 0, max = 30, step = 0.5, term = "Present value"), fd("price", "Price of sawlogs", "number", 300; unit = "\$ per 1000 bd ft", min = 0, term = "Board foot"), fd("pdmin", "for trees from", "number", 9; unit = "in", min = 0, more = true),
    fd("cost", "Cutting and hauling", "number", 150; unit = "\$ per 1000 bd ft", min = 0), fd("fixed", "Cost of each harvest", "number", 50; unit = "\$/acre", min = 0), fd("plant", "Planting", "number"; unit = "\$ per 1000 trees", min = 0), fd("yearly", "Every year", "number", 3; unit = "\$/acre", min = 0),
    fd("sev", "Work out the value of the bare land", "choice", "no"; options = opt("no" => "no", "yes" => "yes"), more = true); timed = false, variants = [v[1] for v in VARIANTS if !(v[1] in METRIC)]) do p, date, c
    # FVS counts harvests only when PCTSPEC says what a cut without sale is: here nearly none
    l = [card("STRTECON", nothing, p("rate"), nothing, p("sev") == "yes" ? 1 : nothing), card("PCTSPEC", 0.1, 3, 0.001)]; p("yearly") === nothing || push!(l, card("ANNUCST", p("yearly"))); p("fixed") === nothing || append!(l, [card("HRVFXCST", p("fixed")), card("PCTFXCST", p("fixed"))])
    p("cost") === nothing || push!(l, card("HRVVRCST", p("cost"), 2, 0, 999)); p("price") === nothing || push!(l, card("HRVRVN", p("price"), 2, or(p("pdmin"), 0), "ALL")); p("plant") === nothing || push!(l, card("PLANTCST", p("plant"), 7)); block("ECON", l); end

# ---- for experts ------------------------------------------------------------------------------------------------------------------------------------------------------
act("variable", "expert", "Follow a number of your own", "COMPUTE", "formula", "Works out a formula in every period, for example the basal area of pines above 20 inches. The result is in the table FVS_Compute and can be used in conditions.",
    fd("name", "Name", "text", "MYNUMBER"; required = true, help = "Up to 8 letters and digits, starting with a letter."), fd("formula", "Formula", "formula", "BBA/BSDI"; required = true, help = "FVS names: BTPA trees, BBA basal area, BSDI density index, BADBH mean diameter, BTCUFT volume before a cut; ATPA, ABA … after it."); level = 2, timed = false) do p, date, c
    n = uppercase(strip(string(p("name")))); occursin(r"^[A-Z][A-Z0-9_]{0,7}$", n) || throw(Problem(400, "The name of a number has 1 to 8 letters and digits and starts with a letter."))
    ["COMPUTE            0"; split_formula("$n = " * one_line(p("formula"))); "END"]; end
act("keyword", "expert", "Any keyword", "", "code", "One FVS keyword with its fields. Find it by name or by what it does.", fd("block", "Block", "hidden", "main"), fd("keyword", "Keyword", "keyword", ""; required = true), fd("values", "Fields", "fields", []), fd("lines", "Lines below the card", "lines", ""; more = true, help = "Some keywords read more lines."); level = 2, timed = false) do p, date, c
    k = uppercase(string(p("keyword"))); b = string(p("block")); blocks, _ = keyword_blocks(); haskey(blocks, b) && k in blocks[b] || throw(Problem(400, "There is no keyword “$(k)”."))
    v = [strip(one_line(x)) for x in p("values")]; any(x -> length(x) > 10, v) && throw(Problem(400, "A field of a keyword has at most 10 characters."))
    l = [card(k, v...); filter(!isempty, split(string(p("lines")), '\n'))]; b in ("main", "landscape") ? l : block(b == "BMPPIN" ? "BMPPIN" : b, l); end
act("text", "expert", "Keyword lines", "", "code", "Lines of a keyword file, just as they are.", fd("lines", "Lines", "lines", ""; required = true); level = 2, timed = false) do p, date, c; String.(split(rstrip(string(p("lines"))), '\n')); end

one_line(s) = replace(string(s), r"[\r\n]+" => " ")
"A formula over several lines where it is longer than FVS reads."
function split_formula(s)
    out = String[]; while length(s) > 72; i = findprev(c -> c in " +-*/,", s, 70); i === nothing && break; push!(out, s[1:i] * "&"); s = s[nextind(s, i):end]; end; push!(out, s); return out
end

const ACTIVITY_GROUPS = [("cut", "Cut some trees"), ("harvest", "Harvest"), ("grow", "Plant and help trees grow"), ("fire", "Fire and dead wood"), ("trouble", "Storms, insects, disease"), ("money", "Money"), ("assume", "Change what the model assumes"), ("expert", "For experts")]

"Conditions under which an activity happens: the text of the FVS expression, and the years to wait until it may happen again."
const CONDITIONS = [
    (id = "crowded", title = "the stand is crowded", keyword = "BBA GT …", fields = [fd("ba", "Basal area above", "number", 150; unit = "sq ft/acre", term = "Basal area")], wait = 20, text = p -> "BBA GT $(shown(p("ba")))"),
    (id = "sdi", title = "the density index is high", keyword = "BSDI GT …", fields = [fd("sdi", "Density index above", "number", 300; unit = "SDI", term = "Stand density index"), fd("kind", "Way to count", "choice", "BSDI"; options = opt("BSDI" => "Reineke", "BSDI2" => "Zeide"), more = true)], wait = 20, text = p -> "$(p("kind")) GT $(shown(p("sdi")))"),
    (id = "maxsdi", title = "it is close to the most the ground can carry", keyword = "BSDI/BSDIMAX", fields = [fd("share", "Above this share of the maximum", "slider", 60; unit = "%", min = 10, max = 100, term = "Maximum stand density index")], wait = 20, text = p -> "BSDI GT BSDIMAX*$(shown(p("share") / 100))"),
    (id = "rd", title = "the relative density is high", keyword = "BRDEN GT …", fields = [fd("rd", "Relative density above", "number", 50; unit = "relative density")], wait = 20, text = p -> "BRDEN GT $(shown(p("rd")))"),
    (id = "big", title = "the trees are big enough", keyword = "BADBH GE …", fields = [fd("d", "Mean diameter at least", "number", 14; unit = "in", term = "Quadratic mean diameter")], wait = 100, text = p -> "BADBH GE $(shown(p("d")))"),
    (id = "age", title = "the stand has a certain age", keyword = "AGE", fields = [fd("from", "From", "number", 80; unit = "years", term = "Stand age"), fd("to", "to below", "number", 999; unit = "years")], wait = 100, text = p -> "AGE GE $(shown(p("from"))) AND AGE LT $(shown(p("to")))"),
    (id = "mai", title = "growth has passed its peak", keyword = "PAI LT MAI", fields = [fd("share", "This period's growth is below", "slider", 100; unit = "% of the average growth", min = 50, max = 150, term = "Mean annual increment")], wait = 50, text = p -> "AGE GT 0 AND PAI LT $(shown(p("share") / 100))*MAI"),
    (id = "few", title = "there are few trees left", keyword = "BTPA LT …", fields = [fd("n", "Fewer than", "number", 100; unit = "trees/acre", term = "Trees per acre")], wait = 20, text = p -> "BTPA LT $(shown(p("n")))"),
    (id = "stocked", title = "stocking is above or below normal", keyword = "BTPA, BADBH", fields = [fd("dir", "It is", "choice", "GT"; options = opt("GT" => "above", "LT" => "below")), fd("share", "this share of normal", "slider", 65; unit = "%", min = 0, max = 100, term = "Stocking", help = "Normal stocking of western white pine (Haig 1932).")], wait = 50, text = p -> "BTPA $(p("dir")) $(shown(p("share") / 100))*25000*(BADBH+1)**(-1.588)"),
    (id = "after_cut", title = "something was cut", keyword = "CUT EQ YES", fields = [fd("share", "At least", "number", 0; unit = "% of the basal area", min = 0, max = 100, help = "0 = any cut.", term = "Basal area")], wait = 0, text = p -> p("share") == 0 ? "CUT EQ YES" : "CUT EQ YES AND ABA LT BBA*$(shown(1 - p("share") / 100))"),
    (id = "every", title = "every few periods", keyword = "MOD(CYCLE, …)", fields = [fd("n", "Every … periods", "number", 2; min = 1, term = "Cycle"), fd("from", "starting with period", "number", 1; min = 1)], wait = 0, text = p -> "CYCLE GE $(shown(p("from"))) AND MOD(CYCLE-$(shown(p("from"))),$(shown(p("n")))) EQ 0"),
    (id = "formula", title = "a condition of your own", keyword = "IF …", fields = [fd("text", "Condition", "formula", "BBA GT 150 AND AGE LT 100"; help = "Any expression of the FVS event monitor.", term = "Event monitor")], wait = 0, text = p -> one_line(p("text")))]
"BC and ON: these values are not in the units of the results there, and the stocking formula is one for inches and acres."
const METRIC_CONDITIONS = Dict("rd" => "BRDEN GT" => "BBA/SQRT(BADBH) GT", "sdi" => "BSDI2 GT" => "BSDI2*$_SDI_HA GT", "mai" => "*MAI" => "*MAI*$_M3_HA", "stocked" => "25000*(BADBH+1)" => "$(25000 * _SDI_HA)*(BADBH/2.54+1)")

"Tables and pictures a run can write: name, what it is good for, keywords for the stand, keywords for the DATABASE block."
const OUTPUTS = [
    (id = "pictures", title = "Pictures of the stand", help = "How the stand looks in each period.", term = "SVS", on = true, stand = ["SVS                1"], db = String[]),
    (id = "trees", title = "Every tree in every period", help = "Tables of living, cut and remaining trees. Needed for the table of species and sizes.", term = "Tree record", on = true, stand = ["TREELIST           0", "CUTLIST            0", "ATRTLIST           0"], db = ["TREELIDB           2", "CUTLIDB            2", "ATRTLIDB           2"]),
    (id = "carbon", title = "Carbon", help = "Carbon in trees, dead wood, the ground and products.", term = "Carbon", on = true, stand = ["FMIN", "CARBREPT", "CARBCUT", "CARBCALC           0         0", "END"], db = ["CARBREDB           2"]),
    (id = "risk", title = "Fire danger", help = "Flames and deaths if a fire came, in each period, without burning anything.", term = "Torching index", on = false, stand = ["FMIN", "POTFIRE", "END"], db = ["POTFIRDB           2"]),
    (id = "fire", title = "What a fire did", help = "Conditions, fuel burned and trees killed by the fires of the plan.", term = "Flame length", on = true, stand = ["FMIN", "BURNREPT", "MORTREPT", "FUELREPT", "END"], db = ["BURNREDB           2", "MORTREDB           2         2", "FUELREDB           2"]),
    (id = "deadwood", title = "Dead wood", help = "Standing dead trees, logs and litter.", term = "Down wood", on = false, stand = ["FMIN", "SNAGSUM", "FUELOUT", "DWDVLOUT", "DWDCVOUT", "END"], db = ["SNAGSUDB           2", "FUELSOUT           2", "DWDVLDB            2", "DWDCVDB            2"]),
    (id = "snags", title = "List of standing dead trees", help = "By species, size and year of death.", term = "Snag", on = false, stand = ["FMIN", "SNAGOUT", "END"], db = ["SNAGOUDB           2         2"]),
    (id = "canopy", title = "Canopy by height", help = "How much burnable crown there is at each foot of height.", term = "Crown fire", on = false, stand = ["FMIN", "CANFPROF", "END"], db = String[]),
    (id = "structure", title = "Layers of the forest", help = "Structural stage, layers and cover.", term = "Structural stage", on = false, stand = ["STRCLASS           1"], db = ["STRCLSDB           2"]),
    (id = "seedlings", title = "Seedlings", help = "What the seedling model did.", term = "Regeneration", on = false, stand = String[], db = ["REGREPTS           2"]),
    (id = "calibration", title = "Fit of the model to your trees", help = "Factors by which the model's growth was adjusted to the measured growth.", term = "Calibration", on = false, stand = String[], db = ["CALBSTDB           2"]),
    (id = "statistics", title = "Quality of the measurement", help = "Means and errors of the inventory.", term = "Inventory", on = false, stand = ["STATS"], db = ["INVSTATS           2"]),
    (id = "mistletoe", title = "Dwarf mistletoe", help = "Infection by species and size.", term = "Dwarf mistletoe", on = false, stand = ["MISTOE", "MISTPRT            1", "END"], db = ["MISRPTS            2"]),
    (id = "root", title = "Root disease", help = "Works when the plan has the root disease model.", term = "Root disease", on = false, stand = String[], db = ["RDSUM              2", "RDDETAIL           2", "RDBBMORT           2"]),
    (id = "climate", title = "Climate", help = "Works when the plan has climate data.", term = "", on = false, stand = String[], db = ["CLIMREDB           2"]),
    (id = "fia", title = "Volume and biomass by the FIA's equations", help = "National equations, next to the usual ones.", term = "Biomass", on = false, stand = ["FIAVBC"], db = ["VBCSUMDB           2", "VBCTRLDB           2", "VBCCUTDB           2", "VBCATRDB           2"]),
    (id = "text", title = "The long text report", help = "All tables of FVS as text.", term = "", on = true, stand = String[], db = String[])]

"What belongs to the stand or to the model and not to its treatment: the forest left alone has it too."
background(a) = a.group in ("assume", "expert", "money") || a.id in ("fuel_bed", "root_disease")
"The catalog as the page reads it."
function catalog_json()
    Dict("groups" => [Dict("id" => g[1], "title" => g[2]) for g in ACTIVITY_GROUPS],
        "activities" => [Dict("id" => a.id, "group" => a.group, "title" => a.title, "keywords" => a.keywords, "icon" => a.icon, "summary" => a.summary, "fields" => a.fields, "level" => a.level, "timed" => a.timed, "background" => background(a), "variants" => a.variants) for a in ACTIVITIES],
        "conditions" => [Dict("id" => c.id, "title" => c.title, "keywords" => c.keyword, "fields" => c.fields, "wait" => c.wait) for c in CONDITIONS],
        "outputs" => [Dict("id" => o.id, "title" => o.title, "help" => o.help, "term" => o.term, "on" => o.on) for o in OUTPUTS],
        "variants" => [Dict("code" => v[1], "name" => v[2], "cycle" => usual_cycle(v[1]), "metric" => v[1] in METRIC) for v in VARIANTS],
        "stand_fields" => [Dict("name" => f[1], "type" => f[2], "label" => f[3], "unit" => f[4], "term" => f[5], "help" => f[6], "level" => f[7]) for f in STAND_FIELDS])
end
