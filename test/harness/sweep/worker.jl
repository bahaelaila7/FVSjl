# worker.jl: runs cases for sweep.py. Each line of the input is "<variant>\t<folder>"; the case s.key in that folder is run as the program FVS would, and one line answers: "R <exit status> <seconds>".
using FVSjl
const REAL = stdout
redirect_stdout(devnull)
for l in eachline(stdin)
    v, d = split(l, '\t')
    t = @elapsed rc = cd(String(d)) do
        try
            redirect_stderr(devnull) do; FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(String(v))); end
        catch e
            write("jl_error.txt", sprint(showerror, e, catch_backtrace())); 99
        end
    end
    println(REAL, "R ", rc, " ", round(t; digits = 3)); flush(REAL)
end
