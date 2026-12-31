# worker.jl: runs cases for sweep.py. Each line of the input is "<variant>\t<folder>\t<runs>"; the runs of the case (separated by \x1e, their arguments by
# \x1f) are made in that folder as the program FVS would, and one line answers: "R <exit status> <seconds>".
using FVSjl
const REAL = stdout
redirect_stdout(devnull)
for l in eachline(stdin)
    v, d, runs = split(l, '\t')
    t = @elapsed rc = cd(String(d)) do
        try
            redirect_stderr(devnull) do
                rc = 0
                for r in split(runs, '\x1e')
                    a = String.(split(r, '\x1f')); startswith(a[1], "--restart") && !isfile("stop.rst") && break
                    rc = FVSjl.fvs_main(a; variant = FVSjl.variant_from_code(String(v)))
                end
                rc
            end
        catch e
            write("jl_error.txt", sprint(showerror, e, catch_backtrace())); 99
        end
    end
    println(REAL, "R ", rc, " ", round(t; digits = 3)); flush(REAL)
end
