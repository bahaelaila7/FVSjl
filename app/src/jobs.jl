# FVSjl runs in processes of their own (worker.jl): the page stays quick, a run can be stopped, and a crash harms nothing else.

mutable struct Worker
    process::Base.Process
    ready::Bool
    job::Any
end
mutable struct Job
    id::String; what::Dict{String,Any}; state::String        # waiting, running, done, failed, cancelled
    info::Dict{String,Any}; started::Float64; done::Threads.Event; finish::Any
end
mutable struct Jobs
    n::Int; lock::ReentrantLock; queue::Vector{Job}; workers::Vector{Worker}; all::Dict{String,Job}; closed::Bool; note::String
    script::String; least::Int                                 # the program of a worker; how many are kept waiting for work
end
Jobs(n; script = "worker.jl", least = 1) = Jobs(n, ReentrantLock(), Job[], Worker[], Dict{String,Job}(), false, "", script, least)

function start_worker!(J::Jobs)
    cmd = `$(Base.julia_cmd()) --startup-file=no --threads=1 -O1 --project=$(Base.active_project()) $(joinpath(APP, "src", J.script))`
    p = open(pipeline(ignorestatus(setenv(cmd, merge(Dict(ENV), Dict("FVSJL_DB_NOSYNC" => "1")))); stderr = devnull), "r+")
    w = Worker(p, false, nothing); push!(J.workers, w)
    errormonitor(Threads.@spawn listen(J, w))
    return w
end
function listen(J::Jobs, w::Worker)
    for l in eachline(w.process)
        startswith(l, "\x1e") || continue
        m = Dict{String,Any}(let x = split(p, '='; limit = 2); String(x[1]) => unescape_string(x[2]); end for p in split(l[2:end], '\t'))
        haskey(m, "part") && (m["part"] = parse(Float64, m["part"]))
        lock(J.lock) do
            if m["event"] == "ready"; w.ready = true
            elseif m["event"] == "failed_to_start"; J.note = m["message"]
            elseif w.job isa Job
                j = w.job; merge!(j.info, m)
                m["event"] in ("done", "failed") && finish!(J, w, j, m["event"])
            end
        end
        next!(J)
    end
    lock(J.lock) do                                              # the process has ended
        filter!(x -> x !== w, J.workers)
        w.job isa Job && w.job.state == "running" && (w.job.info["message"] = "FVSjl stopped without a message. " * J.note; finish!(J, w, w.job, "failed"))
    end
    J.closed || !w.ready || next!(J)
end
function finish!(J, w, j, state)
    j.state = state; j.info["seconds"] = round(time() - j.started; digits = 2); w === nothing || (w.job = nothing)
    try j.finish === nothing || j.finish(j) catch e; @error "finishing a run" exception = e end
    notify(j.done)
end
"Give waiting jobs to free workers."
function next!(J::Jobs)
    lock(J.lock) do
        J.closed && return
        length(J.workers) < min(J.n, max(J.least, length(J.queue) + count(w -> w.job isa Job, J.workers))) && start_worker!(J)
        for w in J.workers
            w.ready && w.job === nothing && !isempty(J.queue) || continue
            j = popfirst!(J.queue); j.state = "running"; j.started = time(); w.job = j
            try println(w.process, join((k * "=" * escape_string(string(v)) for (k, v) in j.what), "\t")); flush(w.process) catch; end
        end
    end
end
"Queue a job. `finish(job)` is called when it ends. A waiting job with the same id is replaced, a running one is stopped."
function submit!(J::Jobs, id, what, finish = nothing)
    cancel!(J, id; quiet = true); j = Job(id, what, "waiting", Dict{String,Any}(), time(), Threads.Event(), finish)
    lock(J.lock) do; J.all[id] = j; push!(J.queue, j); end
    next!(J); return j
end
function cancel!(J::Jobs, id; quiet = false)
    lock(J.lock) do
        j = get(J.all, id, nothing); (j === nothing || j.state in ("done", "failed", "cancelled")) && return false
        was = j.state; j.state = "cancelled"; filter!(x -> x !== j, J.queue)
        quiet && (j.finish = nothing)
        if was == "running"
            i = findfirst(w -> w.job === j, J.workers)
            if i !== nothing; w = J.workers[i]; w.job = nothing; w.ready = false; deleteat!(J.workers, i); kill(w.process, Base.SIGKILL); end
        end
        finish!(J, nothing, j, "cancelled"); return true
    end && (next!(J); true)
end
function close!(J::Jobs)
    lock(J.lock) do; J.closed = true; for w in J.workers; kill(w.process, Base.SIGKILL); end; empty!(J.workers); end
end
"Convert a file: by a worker that has nothing to do, else by one more, so that nobody waits for a long run."
convert_file(app::App, what) = ask(lock(() -> isempty(app.jobs.queue) && any(w -> w.ready && w.job === nothing, app.jobs.workers), app.jobs.lock) ? app.jobs : app.converter, what)
"Ask a worker and wait for the answer."
function ask(J::Jobs, what; seconds = 120)
    j = submit!(J, "ask-" * randstring(8), what); t = Timer(_ -> cancel!(J, j.id), seconds); wait(j.done); close(t)
    lock(() -> delete!(J.all, j.id), J.lock)
    j.state == "done" || throw(Problem(j.state == "cancelled" ? 504 : 400, get(j.info, "message", "This took too long.")))
    return j.info
end

const _KEEP = ("plan.json", "status.json", "files")
"Remove what an earlier run wrote; the plan and the files the user brought stay."
function clean(d; more = ())
    for f in readdir(d); f in _KEEP || f in more || rm(joinpath(d, f); recursive = true); end
end

"Start the run of a plan, and of the same stands left alone if that is not known yet."
function start_run(app::App, dir, id; agreed = false)
    pd = plan_dir(dir, id); plan = load_plan(dir, id); own = get(plan, "mode", "plan") == "keywords"
    text, _ = plan_keywords(dir, plan); isempty(strip(text)) && throw(Problem(400, "The keyword file is empty."))
    variant = get(plan, "variant", ""); known_variant(variant) || throw(Problem(400, "Choose the region of this keyword file."))
    look = inspect(text)["reaches"]; mark = string(hash(text); base = 16)
    if !isempty(look)
        agreed && (plan["agreed"] = mark; save_plan(dir, id, plan))
        get(plan, "agreed", "") == mark || throw(Problem(409, "This keyword file reaches beyond the plan. Run it only if you trust it."; reaches = look))
    end
    j0 = read_json(joinpath(pd, "plan.json")); of, on = fingerprint(j0), data_print(dir, j0); steps = String[]; prepare = Any[]; ud = joinpath(pd, "untreated")
    if !own
        plain, _ = keyword_text(dir, plan; depth = 3, untreated = true); data = on
        old = joinpath(ud, "run.key"); known = isfile(old) && isfile(joinpath(ud, "done")) && read(joinpath(ud, "done"), String) == data && read(old, String) == plain
        known || push!(prepare, () -> (rm(ud; recursive = true, force = true); mkpath(ud); write(old, plain); push!(steps, "untreated|" * ud)))
    end
    push!(prepare, () -> begin
        clean(pd; more = own ? () : ("untreated",)); write(joinpath(pd, "run.key"), text); f = joinpath(pd, "files")
        isdir(f) && for n in readdir(f); n == "run.key" || cp(joinpath(f, n), joinpath(pd, n); force = true); end
        push!(steps, "plan|" * pd)
    end)
    cancel!(app.jobs, "run:" * pd; quiet = true); foreach(f -> f(), prepare)
    stands = max(1, count(l -> occursin(r"^\s*PROCESS"i, l), split(text, '\n'))); cycles = something(tryparse(Int, something(match(r"^NUMCYCLE\s+(\d+)"im, text), ("1",))[1]), 1)
    rm(joinpath(pd, "status.json"); force = true)
    submit!(app.jobs, "run:" * pd, Dict("op" => "run", "variant" => variant, "steps" => join(steps, "||"), "stands" => stands, "cycles" => cycles), j -> begin
        s = Dict{String,Any}("state" => j.state, "of" => of, "data" => on, "seconds" => get(j.info, "seconds", 0), "when" => stamp(), "message" => get(j.info, "message", ""))
        put_json(joinpath(pd, "status.json"), s); j.state == "done" && isfile(joinpath(ud, "run.key")) && write(joinpath(ud, "done"), on)                 # the data at the start, not those at the end
    end)
    return job_state(app, dir, id)
end
"What a run does now, or how it ended."
function job_state(app::App, dir, id)
    pd = plan_dir(dir, id); J = app.jobs; j = lock(() -> get(J.all, "run:" * pd, nothing), J.lock)
    if j !== nothing && j.state in ("waiting", "running")
        return Dict("state" => j.state, "done" => get(j.info, "part", 0.0), "text" => j.state == "waiting" ? (any(w -> w.ready, J.workers) ? "Waiting for another run" : "Warming up the model (once, about ten seconds)") : get(j.info, "text", "Starting"), "seconds" => round(time() - j.started; digits = 1))
    end
    return plan_state(pd)
end
