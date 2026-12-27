# The order of activities in the reports: OPSORT (opsort.f) and the running number ISEQ it sorts on after the date.

"""
    _opsort!(index, n, a, a2)

OPSORT (opsort.f) with LSEQ false: puts `index[1:n]` in ascending order of `a`, then `a2`. The same quicksort, because entries equal in both
come out as it happens to leave them.
"""
function _opsort!(index, n::Int, a, a2)
    n < 2 && return index
    push = Tuple{Int,Int}[]; il = 1; iu = n
    lt(i, t, t2) = a[i] < t || (a[i] == t && a2[i] < t2)
    while true
        if iu <= il + 1
            if iu > il && lt(index[iu], a[index[il]], a2[index[il]]); index[il], index[iu] = index[iu], index[il]; end
            isempty(push) && return index
            il, iu = pop!(push)
            continue
        end
        ip = (il + iu) ÷ 2; indip = index[ip]; t = a[indip]; t2 = a2[indip]
        index[ip] = index[il]; kl = il; ku = iu
        while true
            kl += 1
            while kl <= ku && !(a[index[kl]] > t || (a[index[kl]] == t && a2[index[kl]] > t2)); kl += 1; end
            kl > ku && break
            while ku >= kl && !lt(index[ku], t, t2); ku -= 1; end
            ku < kl && break
            index[kl], index[ku] = index[ku], index[kl]; ku -= 1
        end
        index[il] = index[ku]; index[ku] = indip
        if ku > ip; push!(push, (il, ku - 1)); il = ku + 1
        else; push!(push, (ku + 1, iu)); iu = ku - 1; end
    end
end

"""
OPNEW does not set ISEQ and no routine clears it between stands, so an activity that a model files during the run (the budworm's years,
bwedr.f:255) sorts by what the stand before left in its place, 0 in a first stand.
"""
function op_carry_iseq!(s::StandState, prev::StandState)
    o = _opcom(s); q = _opcom(prev); (o === nothing || q === nothing) && return
    k = o.imgl; k <= length(o.iseq) && copyto!(o.iseq, k, q.iseq, k, length(o.iseq) - k + 1)
    return
end

"""
The order of the activity summary (oplist.f:152): date, then ISEQ. The numbers given when activities are done or added (ISEQDN) are first
dealt out again in the order in which FVS does them (`phase`: cycle and _OP_RANK). The rest keep theirs: OPEXPN and OPCOPY number a copy by
its place (opadd.f:130), which can fall between the numbers of activities already done.
"""
function _op_done_order!(o::OpCom, n::Int)
    st = [i for i in 1:n if o.phase[i] != (Int32(0), Int32(0))]
    num = sort!([o.iseq[i] for i in st])
    o.iseq[sort(st; by = i -> (o.phase[i], o.iseq[i]))] = num
    _op_sort!(o, o.iopsrt, n)
    return
end
