# One FVSjl process of the web app. It reads one job per line, `name=value` separated by tabs, and answers in the same way with lines that begin
# with the character 0x1e. What FVSjl itself prints goes to the file `screen.txt` of the run. No package but FVSjl is loaded here: others would make
# parts of its stored compiled code invalid, and the first run would take a minute.
const REPLY = stdout
say(; kw...) = (println(REPLY, "\x1e", join((string(k, "=", escape_string(string(v))) for (k, v) in kw), "\t")); flush(REPLY))
job_of(l) = Dict{String,String}(let x = split(p, '='; limit = 2); String(x[1]) => unescape_string(x[2]); end for p in split(l, '\t'))
try
    @eval using FVSjl
catch e
    say(event = "failed_to_start", message = "FVSjl could not be loaded: " * sprint(showerror, e)); exit(1)
end
readable(e) = first(sprint(showerror, e), 2000)

function run_one(dir, key, variant, tell)
    cd(dir)
    open("screen.txt", "w") do io
        redirect_stdio(stdout = io, stderr = io) do
            ses = FvsSession(variant = FVSjl.variant_from_code(variant), api = false)
            fvsSetCmdLine(ses, "--keywordfile=" * key); fvsSetStoppointCodes(ses, 1, 0)
            while fvs_step!(ses) == 0; tell(fvsGetRestartCode(ses)); end
            code = fvsGetRtnCode(ses); code == 1 && error("FVSjl stopped because of an error in the keyword file. The end of the text report says where.")
        end
    end
end
function run(job)
    steps = [split(s, '|') for s in split(job["steps"], "||")]; stands = parse(Int, job["stands"]); n = stands * parse(Int, job["cycles"]) * length(steps); done = Ref(0); last_ = Ref(0.0)
    for (what, dir) in steps
        stand = Ref(1)
        run_one(String(dir), "run.key", job["variant"], code -> begin
            code == 100 ? (stand[] += 1) : (done[] += 1)
            time() - last_[] > 0.2 || return
            last_[] = time(); say(event = "progress", part = min(0.99, done[] / n), text = (what == "untreated" ? "Growing the forest left alone" : "Growing the forest with your plan") * (stands > 1 ? ": stand $(min(stand[], stands)) of $stands" : ""))
        end)
    end
    say(event = "done")
end
function convert_(job)
    cd(job["dir"]); a, b = job["from"], job["to"]
    if endswith(a, ".tre"); f = get(job, "format", ""); isempty(f) ? convert_tre_to_csv(a, b) : convert_tre_to_csv(a, b; fmt = f)
    elseif endswith(a, ".yaml"); convert_yaml_to_key(a, b)
    else convert_key_to_yaml(a, b); end
    v = endswith(a, ".yaml") ? FVSjl.yaml_variant_code(a) : nothing
    say(event = "done", variant = v === nothing ? "" : v)
end

say(event = "ready")
for l in eachline(stdin)
    job = job_of(l); home = pwd()
    try
        job["op"] == "run" ? (load_variant(job["variant"]); Base.invokelatest(run, job)) : convert_(job)
    catch e
        say(event = "failed", message = readable(e))
    finally
        cd(home); GC.gc()
    end
end
