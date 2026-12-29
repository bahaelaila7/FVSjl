# =============================================================================
# restart_rd.jl — the western root disease model (rd/rdppput.f, rdppgt.f): /RDCOM/, /RDARRY/, /RDCRY/, /RDADD/ and FVSjl's `RootDiseaseState`, whose fields have
# the names of the Fortran variables. The arrays of the trees, of which the stand has `n`, are in `RDDriver`; the places above `n` have `backing`.
# =============================================================================

const _RD_OTHER = (:probi, :probiu, :fprob, :propi, :probl, :propn, :prinf, :prinf_sp, :driver, :backing, :oldtpa, :ormsqd, :icyc, :acts, :wk1)       # not alike
_rd_fields(c::FvsCommon, T) = [(f, k) for f in fieldnames(T) if !(f in _RD_OTHER && T === RootDiseaseState) for k in (Symbol(uppercase(String(f))),) if haskey(c, k)]
"(x, i): element `i` of IRGEN is FVSjl's `x`; IRGEN(7) is a switch."
const _RD_IRGEN = (:irgen2 => 2, :irgen4 => 4, :irgen8 => 8, :irgen9 => 9)
const _RD_SPST = (:STOUT, :DBHOUT, :RTOUT, :STUIN, :DBHUIN, :RTUIN)

function _w_rd!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; rd = s.root_disease
    (rd isa RootDiseaseState && (rd.rrman || rd.rrtinv) && haskey(c, :IROOT)) || return            # rdatv.f: without an initialization there is no part
    setval!(c, :LWRD, true)
    if code != 7 && rd.driver !== nothing && rd.mn2_cyc != s.control.cycle                 # RDMN2 comes before stop point 1 (grincr.f:225), in FVSjl after it
        s = deepcopy(s); rd = s.root_disease::RootDiseaseState; root_disease_mn2!(s, Float32(cycle_period_at(s.control, Int(s.control.cycle))))
    end
    for (f, k) in _rd_fields(c, RootDiseaseState)
        x = getfield(rd, f)
        x isa Union{Number,Bool} ? setval!(c, k, x) : x isa Tuple ? copyto!(c[k], collect(x)) : _rst_copy!(c[k], x)
    end
    copyto!(c[:PRINF], rd.prinf); isempty(rd.prinf_sp) || _rst_copy!(view(vec(c[:PRINF]), length(rd.prinf)+1:length(c[:PRINF])), rd.prinf_sp)
    _rst_copy!(c[:PROBL], rd.probl); setval!(c, :OLDPRP, rd.rd_oldprp); isempty(rd.rd_cdf) || _rst_copy!(c[:CDF], rd.rd_cdf); _rst_copy!(view(c[:RRGEN], :, 1), rd.rrgen1)
    copyto!(c[:SEED0], reinterpret(Float32, [rd.rd_s0])); copyto!(c[:SEED1], reinterpret(Float32, [rd.rd_s1])); setval!(c, :SS, Float32(rd.rd_ss)); setval!(c, :DSEED, Float32(rd.dseed))
    for (f, i) in _RD_IRGEN; c[:IRGEN][i] = getfield(rd, f); end; c[:IRGEN][7] = rd.irgen7; fill!(view(c[:ROWIBP], :, 2), rd.rowibp2)
    for (k, f) in enumerate(_RD_SPST); _rst_copy!(c[f], view(rd.spst, k, :, :, :, :)); end
    d = rd.driver; b = rd.backing
    for x in (b, d)                                                                       # what is left above the last tree, then the trees
        x isa RDDriver || continue
        for (f, k) in _rd_fields(c, RDDriver); _rst_copy!(c[k], getfield(x, f)); end
    end
    if !isempty(rd.isd_lines) || !isempty(rd.rrecho_lines) || !isempty(rd.smc_lines)      # written as they come
        for (path, lines) in ((rd.isd_path, rd.isd_lines), (rd.rrecho_path, rd.rrecho_lines), (rd.smc_path, rd.smc_lines)); isempty(lines) || (unit_write!(K.reader.kr, path, join(l * "\n" for l in lines)); empty!(lines)); end
    end
    return
end

function _r_rd!(c::FvsCommon, s::StandState, code::Int)
    rd = s.root_disease
    (haskey(c, :LWRD) && val(c, :LWRD) != 0) || return
    rd isa RootDiseaseState || (rd = s.root_disease = RootDiseaseState()); rd.irtspc = copy(rd_irtspc_for(s.variant))
    n = Int(s.trees.n); ic = Int(val(c, :ICYC))
    for (f, k) in _rd_fields(c, RootDiseaseState)
        T = fieldtype(RootDiseaseState, f)
        if T <: Union{Number,Bool}; setfield!(rd, f, _rst_from(T, val(c, k)))
        elseif T <: Tuple; setfield!(rd, f, T(c[k]))
        else
            x = getfield(rd, f); x isa Vector && isempty(x) ? setfield!(rd, f, T(vec(c[k])[1:min(n, length(c[k]))])) : _rst_copy!(x, c[k])
        end
    end
    m = length(rd.prinf); copyto!(rd.prinf, 1, c[:PRINF], 1, m); rd.prinf_sp = zeros(Float32, max(length(s.coef.code_alpha), length(c[:PRINF]) - m)); copyto!(rd.prinf_sp, 1, c[:PRINF], m + 1, length(c[:PRINF]) - m); rd.probl = c[:PROBL][1:min(n, end)]
    rd.rd_oldprp = val(c, :OLDPRP); rd.rd_cdf = c[:CDF][:]; rd.rrgen1 = c[:RRGEN][:, 1]
    rd.rd_s0 = reinterpret(Float64, c[:SEED0][1:2])[1]; rd.rd_s1 = reinterpret(Float64, c[:SEED1][1:2])[1]; rd.rd_ss = val(c, :SS); rd.dseed = val(c, :DSEED)
    for (f, i) in _RD_IRGEN; setfield!(rd, f, c[:IRGEN][i]); end; rd.irgen7 = c[:IRGEN][7] != 0; rd.rowibp2 = c[:ROWIBP][1, 2]
    for (k, f) in enumerate(_RD_SPST); _rst_copy!(view(rd.spst, k, :, :, :, :), c[f]); end
    (rd.oldtpa, rd.ormsqd) = code in (1, 2) ? (val(c, :TPROB), val(c, :RMSQD)) : (val(c, :OLDTPA), val(c, :ORMSQD))          # grincr.f:281, after stop point 2
    empty!(rd.acts); empty!(rd.act_done); a = c[:IACT]                                    # its activities, for which there are no cards (`_act_cards`)
    for i in 1:Int(val(c, :IMGL))-1
        2400 <= a[i, 1] <= 2499 && a[i, 2] >= 0 || continue
        push!(rd.acts, (run_dated(Int(c[:IDATE][i])), Int(a[i, 1]), a[i, 2] > 0 ? c[:PARMS][Int(a[i, 2]):Int(a[i, 3])] : Float32[])); push!(rd.act_done, a[i, 4] != 0)
    end
    code == 7 && return
    rd.pr_due = rd.setp_deferred = rd.skip_dense = false; rd.itype3_pend = false; empty!(rd.stread_pend); fill!(rd.lyarea, 0f0)                    # LYAREA: a local of rdpr.f, kept in memory
    rd.icyc = ic; rd.mn2_cyc = ic - 1                                                       # RDMN2 comes before stop point 1 (grincr.f:225)
    N = length(c[:PROBIT]); full = rd_build_driver!(rd, N)
    for (f, k) in _rd_fields(c, RDDriver); _rst_copy!(getfield(full, f), c[k]); end
    d = rd_build_driver!(rd, n); for (f, k) in _rd_fields(c, RDDriver); _rst_copy!(getfield(d, f), c[k]); end
    rd.driver = d; rd.backing = full
    rd.wk1 = c[:WK1][1:n]
    empty!(rd.genrpt); id = [(val(c, f), k) for (f, k) in ((:IDRDOUT_2, :det), (:IDRDOUT_1, :pr), (:IDRDOUT_3, :bb))]
    for (q, k) in sort(id); q > 0 && push!(rd.genrpt, k); end; rd.bbout_id = val(c, :IDRDOUT_3) > 0
    for f in (:pr_lines, :det_lines, :bbout_lines, :isd_lines, :rrecho_lines, :smc_lines); empty!(getfield(rd, f)); end
    # the units of OPEN cards are not open after a restart
    rd.isd_path = "fort.$(rd.isdout)"; rd.rrecho_path = "fort.$(rd.irgen2)"; rd.smc_path = "fort.$(rd.imcout)"
    return
end
