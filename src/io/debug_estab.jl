# The DEBUG trace of estb/estab.f (IE, EM, KT, CI).
#
# The engine computes these tallies by point and site preparation and books their records later, so it does not hold most of the values
# ESTAB prints. The trace therefore follows estab.f itself, statement by statement, on its own copies of the variables and of the ESRANN
# stream; the coefficients come from the engine's functions. It runs only while there is a DEBUG card, before the engine's tally, and
# changes nothing of the stand. Line numbers are those of estb/estab.f.

const _EB_7030 = "('IN CALIBRATION LOGIC; ESA=',F9.4)"
const _EB_7020 = "('BWB4=',F7.3,'  BWAF=',F7.3,'  REGT=',F7.3,'  SQREGT=',F7.3,'  SQBWAF=',F7.3)"
const _EB_6031 = "('PN FOR STOCKING= ',F10.4)"
const _EB_7021 = "('CALCULATION OF ITPP AT INVENTORY=',I10)"
const _EB_6028 = "('ESB(ACT)=',F7.4,'  ESB1(PRED)=',F7.4,'  TPACRE=',F7.1,'      PROB1=',F7.4)"
const _EB_7002 = "('PADV=',15F6.3)"
const _EB_7003 = "('PSUB=',15F6.3)"
const _EB_7005 = "('PXCS=',15F6.3)"
const _EB_7009 = "('TREES/PLOT=',I5,'  NEW TREES/PLOT=',I5,'  PLPROB=',F8.3)"
const _EB_7001 = "('P(1-6 SPECIES)',6F6.3,'; #SPECIES CHOSEN=',I3)"
const _EB_7004 = "('ARRAY IBEST ',20I5)"
const _EB_7007 = "('DELAY TO GERM=',F10.4,'  SPECIES=',I5,'  GENTIM=',F5.2,'  TRAGE=',F5.1)"
const _EB_7008 = "('TALLEST TREE',T14,20F5.2)"
const _EB_7016 = "('ARRAY HTADJ',T14,20F5.2)"
const _EB_7017 = "('ICHOI (ADV)',T14,20I5)"
const _EB_7018 = "('      (SUB)',T14,20I5)"
const _EB_7019 = "('ARRAY STOMLT',T14,20F5.2)"
const _EB_7048 = "('PTREE=',F6.1,'  SHADE=',F4.1,'  FTEMP=',F6.1,'  DUPNPT=',F4.1,'  BA=',F6.1,'  TRAGE=',F4.1)"
const _EB_7050 = "('IPNSPE=',I3,'  HHT=',F6.2,'  PTREE=',F7.2,'  ITODO=',I4,'  ITPP=',I4,'  IACTK=',I4,'  TRAGE=',F4.1)"
const _EB_6002 = replace(_ET_6002, "T27,I1,T40" => "T27,I1,T32,F6.4,T40")
const _EB_6006 = "(T20,I3,T29,I2,T36,F4.1,T45,I1,T49,I4,2X,F8.4,2X,F6.3)"
const _EB_6007 = "(T3,' PREDICTED NATURALS ABOVE; PLANT/NATURAL BELOW.')"
const _EB_6020 = "(1X,I3,F6.2,I6,2X,I3,1X,2(1X,A4),F7.4,F6.0,(/,2X,25F4.0))"

# What ESTAB keeps from call to call (COMMON ESHAP, ESHAP2 and its saved variables), and the text of the plots not printed yet
mutable struct EstbTrace
    zmech::Float32; zburn::Float32; kdtold::Int; esdraw::Float32; esb::Float32; esa::Float32; tpacre::Float32
    esb1::Vector{Float32}; pnn::Vector{Float32}; plprob::Vector{Float32}; nstore::Vector{Int}; xstore::Vector{Float32}
    ipprep::Vector{Int}; prob1::Vector{Float32}
    text::Vector{String}; next::Int; dupnpt::Float32; baaa::Vector{Float32}; over::Matrix{Float32}
end
_estb(s) = get!(() -> EstbTrace(0f0, 0f0, -99, 0f0, 0f0, 0f0, 0f0, zeros(Float32, MAXPLT), zeros(Float32, MAXPLT), zeros(Float32, MAXPLT),
    zeros(Int, MAXPLT), zeros(Float32, MAXPLT), ones(Int, MAXPLT), zeros(Float32, MAXPLT), String[], 1, 0f0, Float32[], zeros(Float32, 0, 0)), _mrep(s).e, :estb)::EstbTrace

"After a restart: what ESTAB's trace keeps from the tallies before the stop (putstd.f:357, 479-545, 640, 715)."
function dbg_estab_restart!(s, c)
    (_mrep(s) !== nothing && haskey(c, :ESDRAW)) || return
    z = _et_z(s); z[1] = val(c, :ZMECH); z[2] = val(c, :ZBURN)
    _estb_estab(s.variant) || return
    q = _estb(s); q.zmech = z[1]; q.zburn = z[2]; q.esdraw = val(c, :ESDRAW); q.kdtold = Int(val(c, :KDTOLD))
    for (k, f) in ((:ESB, :esb), (:ESA, :esa), (:TPACRE, :tpacre)); haskey(c, k) && setfield!(q, f, Float32(val(c, k))); end
    for (k, f) in ((:ESB1, :esb1), (:PNN, :pnn), (:PLPROB, :plprob), (:NSTORE, :nstore), (:XSTORE, :xstore), (:PROB1, :prob1))
        haskey(c, k) || continue
        a = getfield(q, f); for i in 1:min(length(a), length(c[k])); a[i] = c[k][i]; end
    end
    return
end

"Print the plots up to `k`: ahead of the ESGENT and ESCPRS that make room on plot `k` (:1183-1189)."
function estb_trace_flush!(s, k::Int)
    dbg_any(s) || return
    q = get(_mrep(s).e, :estb, nothing); q === nothing && return
    while q.next <= min(k, length(q.text)); rpt_append(s, q.text[q.next]); q.next += 1; end
    return
end

"Behind the plot loop (:1469): the plots not printed yet, and the line before the closing ESGENT. `itrnin` = ITRNIN."
function estb_trace_booked!(s, itrnin::Int)
    (dbg_any(s) && _estb_estab(s.variant) && _esn(s).call) || return
    estb_trace_flush!(s, typemax(Int))
    _mrep(s).e[:estab_open] = (_estb(s), itrnin)
    dbg(s, "ESTAB") && rpt(s, "(36('= '),/,'ITRNIN=',I6,'  ITRN=',I6)", itrnin, s.trees.n)
    return
end

function _espsum_estb(s, q::EstbTrace, n::Int, x)                                                                 # :1626-1650
    io = _rgt(s); ffmt(io, _ET_6018, (_nsp2(s, i) for i in 1:n)...); npt = Int(x.nptids)
    for i in 1:npt
        id = Int(x.iptids[i]); k = i * (Int(q.dupnpt) ÷ npt)
        ffmt(io, _EB_6020, id, x.pslo[id], unsafe_trunc(Int, x.pasp[id] * 57.2958f0 + 0.5f0), x.iphab[id], ("BOTM", "LOWR", " MID", "UPPR", "RIDG")[x.iphys[id]],
             ("NONE", "MECH", "BURN", "ROAD")[q.ipprep[k]], q.prob1[k], q.baaa[id], view(q.over, 1:n, id)...)
    end
    return
end

_estb_xmin(v) = v isa InlandEmpire ? _IE_ES_XMIN : v isa Kootenai ? _KT_ES_XMIN : v isa CentralIdaho ? _CI_ES_XMIN : _EM_ES_XMIN
_estb_hhtmax(v) = v isa InlandEmpire ? _IE_ES_HHTMAX : v isa Kootenai ? _KT_ES_HHTMAX : v isa CentralIdaho ? _CI_ES_HHTMAX : _EM_ES_HHTMAX
_estb_essubh(v) = v isa EasternMontana ? em_essubh : v isa CentralIdaho ? ci_essubh : ie_essubh

"The trace of CALL ESTAB for the tally ESNUTR chose (estb/estab.f:152-1156); `ba` = the stand's BA of the DENSE in GRADD."
function estb_trace!(s, ba::Float32, fint::Float32)
    (dbg_any(s) && _estb_estab(s.variant) && _esn(s).call) || return
    q = _estb(s); tr = dbg(s, "ESTAB"); e = s.estab; v = s.variant; n = _esn(s); x = e.eshap; elev = s.plot.elevation
    nsp = Int(nspecies(v)); icyc = Int(s.control.cycle) + 1; kdt = Int(cycle_year_at(s.control, icyc)) - 1
    iy1 = Int(cycle_year_at(s.control, 0)); iy0 = kdt + 1 - round(Int, fint)
    ntally = n.passed; idsdat = n.idsdat; flokdt = Float32(kdt); zharv = Float32(idsdat); xmin = _estb_xmin(v); hhtmax = _estb_hhtmax(v)
    ids = Int.(x.iptids[1:Int(x.nptids)]); npt = length(ids); idup = estab_idup(npt, e.minrep); dup = Float32(idup); dupnpt = Float32(npt) * dup
    np = npt * idup; q.dupnpt = dupnpt; empty!(q.text); q.next = 1
    late = kdt + 1 - iy1 > 20; inadv = e.inadv || late
    ifo = _estab_ifo(s); stoadj = any(==(stand_kodfor(s)), _IFORCD_W) ? _estb_stoadj(s, fint) : 0f0
    match = ntally == 1 && late; ingro = ntally == 99; load = e.load && !late && !ingro; hist = e.bw_hist
    xesm = _xesmlt(s); htadj = Float32[get(e.ht_adj, Int32(i), 0f0) for i in 1:nsp]
    tr && rpt(s, _ET_7000, kdt, idsdat, ntally)
    pn3 = (1f0, 0f0, 0f0); ia2 = 0; ia3 = 0; shorty = 0f0
    if ingro                                                                                               # :243-259
        xtes = e.lautal ? Float32(e.last_xtes) : 0f0
        it = max(unsafe_trunc(Int, (xtes / e.thres1) * fint + 0.5f0), 1); shorty = Float32(it)
        zharv = Float32(kdt + 1) - shorty; q.zmech = zharv; q.zburn = zharv; ntally = 1; ia2 = 1
        tr && rptl(s, "SHORTY, XTES, THRES1, ITEMP= ", shorty, xtes, Float32(e.thres1), it)
    elseif ntally == 1                                                                                     # :264-273
        ep = esetpr_mark!(s, idsdat, kdt; mark = false); q.zmech = max(ep.zmech, zharv); q.zburn = max(ep.zburn, zharv)
        ia2 = Int(ep.ialn2); ia3 = Int(ep.ialn3); load = load && ia2 == 0 && ia3 == 0; pn3 = (0f0, ep.pmech, ep.pburn)
        tr && rpt(s, _ET_7011, 0, idsdat, kdt, q.zmech, q.zburn, pn3..., 0, ia2, ia3)
    end
    if ntally == 1
        q.kdtold = unsafe_trunc(Int, zharv - 0.5f0); q.esb = 0f0
        for a in (q.esb1, q.pnn, q.plprob); fill!(view(a, 1:np), 0f0); end
        fill!(view(q.nstore, 1:np), 0)
    end
    r = IEEstabRNG(1.0); r.ess0 = s.rng.es0; draw!() = ie_esrann!(r)
    ntally == 1 && (q.esdraw = Float32(unsafe_trunc(Int, draw!() * 100000f0 + 0.5f0)))
    q.esdraw = _oddseed(q.esdraw); r = IEEstabRNG(q.esdraw)
    tr && rpt(s, _ET_7014, q.esdraw)
    t = s.trees; sum = 0f0
    for i in 1:t.n                                                                                         # :303-313
        (t.dbh[i] >= 2.999f0 || !(1 <= t.species[i] <= nsp)) && continue
        sum += t.tpa[i]; q.plprob[t.plot_id[i]] += t.tpa[i] / dup
    end
    if !inadv && ntally == 1                                                                               # :319-329
        q.tpacre = max(sum, 1f0); q.esa = 1f0 / (1f0 + fexp(-1f0 * (-5.17397f0 + 0.85131f0 * flog(q.tpacre))))
        q.esb = -1f0 * flog(1f0 / clamp(q.esa, 0.10f0, 0.90f0) - 1f0)
        tr && rpt(s, _EB_7030, q.esa)
    end
    wk6 = Float32[draw!() for _ in 1:np]
    if ntally == 1 && load                                                                                 # :341-355
        p0 = copy(x.ipprep)
        for i in 1:npt, k in 0:idup-1; q.ipprep[k * npt + i] = p0[ids[i]]; end
    elseif ntally == 1
        ia2 == 0 && ia3 == 0 && (pn3 = Float32.(ie_esprep(_estb_mytype(s), s.plot.aspect, s.plot.slope, ba, elev)))
        su = collect(Float32, ie_esetpr_normalize(pn3..., ia2, ia3))
        tr && rpt(s, _ET_7051, su...)
        for k in 1:np                                                                                      # :382-399
            d = wk6[k] * (((dupnpt + 1f0) - Float32(k)) / dupnpt)
            i = d <= su[1] ? 1 : d <= su[1] + su[2] ? 2 : su[3] < 0f0 ? 1 : 3
            q.ipprep[k] = i; su[i] = max(su[i] - 1f0 / dupnpt, 0f0)
        end
    end
    acts = sort!([a for a in s.control.schedule if (a.icflag == Int32(430) || a.icflag == Int32(431)) &&
                  opexpn_due(s.control, Int(a.year), iy0, kdt + 1, icyc)]; by = a -> act_year(s, a.year), alg = MergeSort)
    tr && rpt(s, "('# OF PLANT & NATURAL=',I4)", length(acts))
    filter!(a -> a.params[2] > 0.001f0 && a.params[3] > 0.001f0, acts); mode = !isempty(acts)
    b = estab_dense_baaa(s); baaa = Float32[i <= length(b) ? b[i] : 0f0 for i in 1:MAXPLT]; over = estab_dense_over(s); q.baaa = baaa; q.over = over
    sum1 = 0f0; sum2 = 0f0
    for i in ids; sum1 += max(baaa[i], 1f0); end
    for i in ids                                                                                           # :433-441
        sum2 += sum1 / max(baaa[i], 1f0)
        tr && rptl(s, "NNID,BAAA,TBAAA,SUM1,SUM2= ", i, baaa[i], max(baaa[i], 1f0), sum1, sum2)
    end
    tr && rptl(s, "SUM1,SUM2= ", sum1, sum2)
    # ---- the plots (:446-1461) ----
    first = fill(0.1f0, 2, nsp); gentim = max(fint - 5f0, 0f0); ncount = 0; esb1p = q.esb1; delay = 0f0
    tall = zeros(Float32, nsp); stomlt = ones(Float32, nsp); sumup = zeros(Float32, max(nsp, 6)); itemp = 0; prob1 = q.prob1
    bw(iev, k2, tm) = es_estime(hist, iev, k2, tm < 0f0 ? NaN32 : tm)      # a disturbance after the tally: FVS stops there (SQRT, estime.f)
    line20(w) = tr && rpt(s, _EB_7020, w.bwb4, w.bwaf, w.regt, w.sqregt, w.sqbwaf)
    since(ip) = ip == 2 ? (unsafe_trunc(Int, q.zmech), q.zmech) : ip == 3 ? (unsafe_trunc(Int, q.zburn), q.zburn) : (idsdat, zharv)
    itpp = 0; newtpp = 0
    for nn in 1:npt
        id = ids[nn]; preps = [1 <= q.ipprep[i] <= 4 ? q.ipprep[i] : 1 for i in (nn-1)*idup+1:nn*idup]
        rad = Float32(x.pasp[id]); slo = Float32(x.pslo[id]); iphy = Int(x.iphys[id]); xca = fcos(rad); xsa = fsin(rad); xc = xca * slo; xs = xsa * slo
        baa = clamp(baaa[id], 1f0, 400f0); baaln = flog(baa); ihab = Int(x.iphab[id]); iser = _IE_ESTAB_MYHABG[ihab]; ihts = _IE_MYHTS[ihab]
        bold = clamp(id <= length(e.inv_point_baaold) ? e.inv_point_baaold[id] : 0f0, 1f0, 400f0)
        ov = view(over, 1:10, id); oht = _ocur(s, false, ihab); onf = _ocur(s, true, ifo); occ = oht .* xesm .* onf
        for ip in 1:4, irep in 1:count(==(ip), preps)
            ntimes = count(==(ip), preps); ncount += 1; hold = tr ? rpt_aside!(s) : nothing
            if irep == 1
                prob1[ncount] = 0.00001f0
                if tr
                    rpt(s, _ET_6033, id, nsp, ip, ntally, iser, ifo, slo, baa, elev, s.plot.aspect)
                    rptl(s, "OCURHT = ", oht); rptl(s, "OCURNF = ", onf); rptl(s, "XESMLT = ", xesm)
                end
                if stoadj >= 0.0001f0
                    if !inadv && ntally == 1                                                               # :511-549
                        iev, z = since(ip); tm = max(max(Float32(iy1), zharv) - z, 0f0); w = bw(iev, kdt, tm)
                        tr && rpt(s, _ET_7010, tm, iev); line20(w)
                        pn = ie_estock(ihab, ip, slo, xca, xsa, elev, bold, flog(bold), tm, w.sqregt, w.sqbwaf, w.bwb4, ifo)
                        ns = unsafe_trunc(Int, (q.plprob[id] * dupnpt) / ((1f0 / (1f0 + fexp(-pn))) * 300f0) + 0.5f0)
                        esb1p[ncount] = pn
                        tr && (rpt(s, _EB_6031, pn); rpt(s, _EB_7021, ns))
                        for i in 0:ntimes-1; q.nstore[ncount+i] = ns; q.pnn[ncount+i] = q.esa; end
                    end
                    iev, z = since(ip); tm = flokdt + 1f0 - z; w = bw(iev, kdt, tm)                        # :552-568
                    tr && rpt(s, _ET_7010, tm, iev); line20(w)
                    pn = ie_estock(ihab, ip, slo, xca, xsa, elev, baa, baaln, tm, w.sqregt, w.sqbwaf, w.bwb4, ifo)
                    tr && rpt(s, _EB_6031, pn)
                    stoadj = max(stoadj, 0.001f0)
                    f = clamp(1f0 / (1f0 + fexp(-(pn + q.esb - esb1p[ncount]))) * stoadj, 0.0001f0, 0.9990f0)
                    f < q.pnn[ncount] && (f = q.pnn[ncount] + 0.0001f0)
                    tr && rpt(s, _EB_6028, q.esb, esb1p[ncount], q.tpacre, f)
                    ns = unsafe_trunc(Int, (q.plprob[id] * dupnpt) / (f * 300f0) + 0.5f0)
                    for i in 0:ntimes-1
                        prob1[ncount+i] = f; esb1p[ncount+i] = esb1p[ncount]; (ingro || match) && (q.nstore[ncount+i] = ns)
                    end
                end
            end
            tm = ingro ? shorty : 10f0; itime = unsafe_trunc(Int, tm + 0.5f0); w = bw(idsdat, idsdat + itime, tm)            # :596-627
            z10 = zeros(Float32, nsp - 10); full(a) = vcat(collect(Float32, a), z10)
            espadv(tm, w) = full(ie_espadv(ihab, ip, ifo, iphy, xc, xs, slo, tm, baa, elev, w.regt, w.bwaf, w.bwb4, occ, ov))
            espsub(tm, w) = full(ie_espsub(ihab, ip, ifo, iphy, xc, xs, slo, tm, baa, baaln, elev, w.sqregt, w.sqbwaf, w.bwb4, occ, ov))
            padv = espadv(tm, w); psub = itime > 2 ? espsub(tm, w) : zeros(Float32, nsp)
            pxcs = full(ie_espxcs(ihab, ip, ifo, iphy, xc, xs, slo, tm, baa, elev, w.regt, w.bwaf, w.bwb4, occ, ov))
            if tr
                rpt(s, "('TIME=',F7.1,'; IEVTYR=',I5)", tm); line20(w); rpt(s, _EB_7002, padv...); rpt(s, _EB_7003, psub...); rpt(s, _EB_7005, pxcs...)
            end
            iev, z = since(ip); tm = flokdt + 1f0 - z; w = bw(iev, kdt, tm)                                                  # :629-645
            if tr
                rpt(s, _ET_7010, tm, iev); line20(w); rptl(s, "IPREP,IEVTYR,FLOKDT,ZMECH,ZBURN,ZHARV="); rptl(s, ip, iev, flokdt, q.zmech, q.zburn, zharv)
            end
            emsqr = draw!() < 0.5f0 ? -1f0 : 1f0; emsqr *= draw!()
            tr && rpt(s, _ET_7015, emsqr)
            icode = Int[]; iasep = Int[]; height = Float32[]; esprob = Float32[]; htimlt = Float32[]; ilsp = zeros(Int, nsp); null = falses(nsp)
            if stoadj < 0.0001f0
                for _ in 1:13+3nsp+2*_IE_MAXTPP[ihab]; draw!(); end
                itpp = 0; newtpp = 0
            else
                d = draw!(); ntally == 1 && (q.xstore[ncount] = d)                                                           # :676-689
                itpp = max(unsafe_trunc(Int, ie_estpp(q.xstore[ncount], ihab, xc, xs, slo, w.regt, w.bwaf) + 0.5f0), 1)
                itpp = min(itpp, _IE_MAXTPP[ihab]); ingro && (itpp = min(itpp, _IE_MAXING[ihab]))
                newtpp = max(itpp - q.nstore[ncount], 0); q.nstore[ncount] = itpp; tpp = Float32(itpp); tppln = flog(tpp)
                tr && (rpt(s, _EB_7009, itpp, newtpp, q.plprob[id]); rpt(s, "('TIME=',F7.1,'; IEVTYR=',I5)", tm))
                wk = Float32[draw!() for _ in 1:6]; pspe = zeros(Float32, 6); numspe = 1                                     # :694-720
                if itpp != 1
                    pspe = collect(Float32, ie_esnspe(iser, itpp, tpp, tppln, baa, elev, w.regt, w.bwaf, xc, xs, slo)); sum = pspe[1]
                    for i in 2:6; sum += pspe[i]; end
                    sumup[1] = pspe[1] / sum
                    for i in 2:5; sumup[i] = sumup[i-1] + pspe[i] / sum; end
                    numspe = something(findfirst(i -> wk[i] <= sumup[i], 1:5), 6)
                end
                numspe = min(numspe, _IE_MAXSPP[ihab])
                tr && rpt(s, _EB_7001, pspe..., numspe)
                sum = 0f0; ibest = zeros(Int, nsp); nz = 0                                                                   # :722-765
                for i in 1:nsp; f = padv[i] + psub[i]; f > 0.0001f0 && (nz += 1); sum += f; sumup[i] = f; end
                sum > 0f0 && for i in 1:nsp; sumup[i] /= sum; end
                tr && rpt(s, _EB_7003, view(sumup, 1:nsp)...)
                numspe = min(numspe, nz); wk = Float32[draw!() for _ in 1:6]
                for i in 1:numspe
                    sum = 0f0; jj = nsp
                    for j in 1:nsp-1; sum += sumup[j]; wk[i] > sum && continue; jj = j; break; end
                    sumup[jj] = 0f0; ibest[jj] = 1; sum = 0f0
                    for j in 1:nsp; sum += sumup[j]; end
                    sum < 0.0001f0 || for j in 1:nsp; sumup[j] /= sum; end
                end
                tr && rpt(s, _EB_7004, ibest...)
                padv = ntally == 1 ? espadv(tm, w) : zeros(Float32, nsp); psub = espsub(tm, w); ichoi = zeros(Int, 2, nsp)      # :767-789
                for i in 1:nsp
                    d = draw!(); ibest[i] == 1 || continue
                    ichoi[d > padv[i] / (padv[i] + psub[i]) ? 2 : 1, i] = 1
                end
                tm = flokdt - Float32(q.kdtold); iev = q.kdtold + 1; w = bw(iev, kdt, tm); itime = unsafe_trunc(Int, tm + 0.5f0)   # :791-839
                tr && rpt(s, _ET_7010, tm, iev); line20(w)
                wk = Float32[draw!() for _ in 1:2nsp]; nd = 0
                for i in 1:nsp
                    nd += 1; tall[i] = 0.001f0; stomlt[i] = 1f0
                    for j in 1:2
                        ichoi[j, i] == 1 || continue
                        j == 2 && (nd += 1)
                        delay = ie_esdlay(i, j, wk[nd], tm, baa; bwb4 = w.bwb4, bwaf = w.bwaf); k = unsafe_trunc(Int, delay + 0.5f0); dil = first[j, i]
                        if j == 1                                                                          # esadvh.f:52-60
                            k > 2 && (k = 1); delay = Float32(k); trage = 3f0 - delay; age = max(3f0 - delay - gentim, 1f0)
                            hht = ie_esadvh(i, emsqr, dil, flog(age), _IE_ES_BNORML[clamp(itime, 1, 20)]; baa = baa, elev = elev, xcos = xc, xsin = xs, slo = slo,
                                            ihtser = ihts, iphy = iphy, iprep = ip, bwaf = w.bwaf, bwb4 = w.bwb4)
                        else                                                                               # essubh.f:49-61
                            k = max(k, -3); delay = k > itime ? tm : Float32(k); age = tm - delay - gentim; trage = tm - delay
                            hht = ie_essubh(i, max(age, 1f0), baa, ihts, ip, iphy, xc, xs, slo, elev,
                                            emsqr * dil * _IE_ES_BNORML[clamp(unsafe_trunc(Int, age + 0.5f0), 1, 20)]; bwaf = w.bwaf, bwb4 = w.bwb4)
                        end
                        tr && rpt(s, _EB_7007, delay, i, gentim, trage)
                        tall[i] = hht; stomlt[i] = min(trage, gentim) / (gentim + 0.0001f0); first[j, i] = sqrt(dil)
                    end
                end
                for i in 1:nsp                                                                                               # :838-844
                    ibest[i] == 1 || continue
                    tall[i] += htadj[i]; tall[i] - xmin[i] < 0.2f0 && (tall[i] = xmin[i] + 0.2f0); tall[i] = min(tall[i], hhtmax[i])
                end
                if tr
                    rpt(s, _EB_7008, tall...); rpt(s, _EB_7016, htadj...); rpt(s, _EB_7017, view(ichoi, 1, :)...)
                    rpt(s, _EB_7018, view(ichoi, 2, :)...); rpt(s, _EB_7019, stomlt...)
                end
                we = Float32[ibest[i] == 1 ? max(pxcs[i], 0.0001f0) : 0f0 for i in 1:nsp]; sum = 0f0                         # :861-878
                for i in 1:nsp; sum += we[i]; end
                sum > 0f0 && (sumup[1] = we[1] / sum)
                for i in 2:nsp-1; sumup[i] = sum > 0f0 ? sumup[i-1] + we[i] / sum : sumup[i-1]; end
                tr && rpt(s, _EB_7005, view(sumup, 1:nsp)...)
                for i in 1:nsp                                                                                               # :892-904
                    ibest[i] == 0 && continue
                    push!(icode, i); push!(iasep, ichoi[1, i] == 1 ? 1 : 2); push!(height, tall[i]); push!(htimlt, stomlt[i])
                end
                wk = Float32[draw!() for _ in 1:2*_IE_MAXTPP[ihab]]; nd = 0; itemp = numspe + 1                             # :908-941
                for k in itemp:itpp
                    nd += 1; i = something(findfirst(j -> wk[nd] <= sumup[j], 1:nsp-1), nsp); nd += 1
                    hht = ie_esxcsh(i, tall[i], xmin[i], tm, wk[nd])
                    push!(icode, i); push!(iasep, 3); push!(height, min(max(hht + htadj[i], xmin[i]), hhtmax[i])); push!(htimlt, stomlt[i])
                    tr && rptl(s, "N, ITEMP, ITPP, HHT, FTEMP= ", k, itemp, itpp, hht, tm)
                end
                f = prob1[ncount]; f2 = Float32(newtpp) / Float32(itpp); itemp = itpp - newtpp                               # :943-954
                for i in 1:itpp
                    p = i < itemp + 1 ? f - q.pnn[ncount] : f; (ingro || match) && (p = f * f2)
                    push!(esprob, max(p, 0.0001f0))
                end
                q.pnn[ncount] = f; resize!(icode, itpp); resize!(iasep, itpp); resize!(height, itpp); resize!(htimlt, itpp)
            end
            esave = Float32(unsafe_trunc(Int, draw!() * 100000f0 + 0.5f0)); itp = itpp                                       # :966-1077
            if mode
                tr && rpt(s, "('# PLANT & NATURAL 322=',I4)", length(acts))
                itodo = 0; keep = trues(length(acts))
                for (ka, a) in enumerate(acts)
                    itpp + itodo + 1 > 99 && (keep[ka] = false; continue)
                    sp = unsafe_trunc(Int, a.params[1]); 1 <= sp <= nsp || continue; itodo += 1; ptree = (a.params[2] * (a.params[3] / 100f0)) / dupnpt
                    trage = a.params[4] < 0.5f0 ? 2f0 : min(a.params[4], 10f0); delay = Float32(act_year(s, a.year)) - (Float32(kdt + 1) - fint)
                    ish = unsafe_trunc(Int, a.params[6])
                    tr && rpt(s, _EB_7048, ptree, ish == 1 ? 1f0 : ish == 2 ? -1f0 : 0f0, baa, dupnpt, ba, trage)
                    ish == 1 && (ptree = ptree * npt * baa / sum1); ish == 2 && (ptree = ptree * npt * (sum1 / baa) / sum2)
                    tr && rptl(s, "NNID,FTEMP,SUM1,SUM2,PTREE= ", id, baa, sum1, sum2, ptree)
                    dil = first[2, sp]; k = max(unsafe_trunc(Int, delay + 0.5f0), -3); delay = k > unsafe_trunc(Int, fint + 0.5f0) ? fint : Float32(k)
                    age = fint - delay - gentim; iage = clamp(unsafe_trunc(Int, age + 0.5f0), 1, 20)
                    hht = _estb_essubh(v)(sp, max(age + trage, 1f0), baa, ihts, ip, iphy, xc, xs, slo, elev, emsqr * dil * _IE_ES_BNORML[iage];
                                          bwb4 = w.bwb4, bwaf = w.bwaf)
                    trage = fint - delay
                    if a.params[5] >= 0.1f0
                        hht = Float32(a.params[5]); xh = flog(hht); e0, e1 = s.rng.es0, s.rng.es1; s.rng.es0 = r.ess0
                        while true
                            xx = fexp(bachlo(s.rng, xh, 0.5f0; stream = :estab))
                            0.5f0 * hht <= xx <= 2f0 * hht && (hht = xx; break)
                        end
                        r.ess0 = s.rng.es0; s.rng.es0 = e0; s.rng.es1 = e1; hht = max(hht + htadj[sp], 0.05f0)
                    else
                        hht = max(hht + htadj[sp], xmin[sp])
                    end
                    first[2, sp] = sqrt(dil); hht = min(hht, hhtmax[sp])
                    tr && rpt(s, _EB_7050, sp, hht, ptree, itodo, itpp, a.icflag, trage)
                    push!(icode, sp); push!(iasep, a.icflag == Int32(430) ? 3 : 4); push!(height, hht); push!(esprob, ptree)
                    gentim = fint - delay < 5f0 ? 0f0 : fint - delay - 5f0; push!(htimlt, min(trage, gentim) / (gentim + 0.0001f0))
                end
                all(keep) || deleteat!(acts, .!keep); itp = itpp + itodo
            end
            esave = _oddseed(esave); r.ess0 = Float64(esave)
            tr && rpt(s, _ET_7014, esave)
            note = _estb_best!(stoadj, prob1[ncount], itpp, itp, icode, height, tall, ilsp, null)
            if tr
                rpt(s, _EB_6002, nn, ihab, unsafe_trunc(Int, rad * 57.2958f0 + 0.5f0), slo, ip, prob1[ncount], itpp, newtpp, ncount)
                rows(a, b) = [(i, icode[i], height[i], note[i], iasep[i], esprob[i], htimlt[i]) for i in a:b]
                itpp > 0 && rpt(s, _EB_6006, rows(1, itpp)...)
                mode && (rpt(s, _EB_6007); rpt(s, _EB_6006, rows(itpp + 1, itp)...))
                push!(q.text, rpt_aside!(s, hold))
            end
        end
    end
    q.kdtold = kdt
    return
end

# NOTE: the best trees of a plot (:1078-1148). TALL of a species is raised to its tallest tree on the way, as in ESTAB.
function _estb_best!(stoadj, prob1, itpp, itp, icode, height, tall, ilsp, null)
    note = zeros(Int, itp); stoadj < 0.0001f0 && return note
    itp < 5 && return fill!(note, 1)
    i1 = prob1 < 0.00011f0 ? itpp + 1 : 1; nbest = 0; npick = itp - i1 + 1; it = 1
    tallest() = (f = 0.001f0; for i in i1:itp; note[i] == 1 || height[i] < f || (f = height[i]; it = i); end; note[it] = 1; nbest += 1; nothing)
    for _ in 1:2
        nbest >= npick && return note
        tallest(); null[icode[it]] = true
    end
    for j in eachindex(tall), i in i1:itp
        (icode[i] == j && note[i] != 1 && height[i] >= tall[j]) && (tall[j] = height[i]; ilsp[j] = i)
    end
    for j in eachindex(tall); (null[j] || ilsp[j] == 0) || (note[ilsp[j]] = 1; nbest += 1); end
    (nbest >= 4 || nbest >= npick) && return note
    while true
        tallest(); (nbest >= npick || nbest >= 4) && return note
    end
end
