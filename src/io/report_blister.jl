# The reports of the blister rust model (wpbr/): BRSUM's arrays, the canker list (BRCOUT, file .brc) and tree list (BRTOUT, file .brt)
# of each cycle, and the two tables BRROUT and BRDOUT append to the main report. Layouts are the Fortran FORMATs.

_br_id(s) = (rpad(String(s.plot.stand_id), 26), rpad(String(s.plot.mgmt_id), 4), String(rstrip(s.control.title)))

"BRPR's report calls (brpr.f:66-76) for cycle `icyc`."
function wpbr_report!(s, w::WpbrState, icyc::Int)
    q = w.rpt; yr = Int(cycle_year_at(s.control, icyc))
    b = zeros(Float32, WPBR_NBRSP, 18)                                    # BRSUM
    for k in 1:WPBR_NBRSP
        b[k, :] = [Float32(yr), q.avggi[k] / 0.3048f0, q.avgri[k], q.avgsts[k], w.dfact[k, 1], w.avtcpt[k], q.avlcpt[k], q.avecpt[k], w.pitca[k],
                   q.pilca[k], q.tbr[k, 1:7]..., w.thprob[k] + w.tbrhmr[k]]
        w.thprob[k] != 0f0 && (q.lbrout[k] = true)
    end
    push!(q.brout, b); push!(q.brdbho, hcat(q.d2c, q.d2s))
    s.trees.n == 0 && return
    w.brcl && _br_canker_list!(s, w, icyc, yr)
    w.brtl && _br_tree_list!(s, w, icyc, yr)
    return
end

const _BR_CANKER_STATUS = Dict(-1 => "IN      ", 1 => " NL     ", 2 => "  PR    ", 3 => "   EX   ", 4 => "    NS  ", 5 => "     TK ", 7 => "      DD")

function _br_canker_list!(s, w::WpbrState, icyc::Int, yr::Int)            # brcout.f
    q = w.rpt; io = q.cio; t = s.trees
    if q.chdr
        q.chdr = false
        ffmt(io, "('Pine Blister Rust Detailed Canker Summary',//,'Key to canker status codes: ',' NL = non-lethal,   PR = prunable,  EX = excisable,'," *
                 "/,T29,' NS = non-salvable, TK = top kill,  DD = tree died,',/,T29,' IN = canker inactivated'," *
                 "//,'Note: Crown Ratio is from FVS and may not correlate',' with Crown Base height',/,'      if pruning has occurred.',/)")
        ffmt(io, "('STAND ID: ',A26,4X,'MGMT ID: ',A4,4X,A,/)", _br_id(s)...)
    end
    ffmt(io, "('Cycle: ',I2,4X,'Year: ',I4 /)", icyc, yr)
    ffmt(io, "(19X,'CANK   CANK',19X,'TREE',13X,'CROWN',/,'  TREE   TREE CANK DIST.  DIST.   PCNT  CANKER   HGT ','  DBH  CROWN  BASE',/," *
             "' NUMBER  INDX INDX UP(FT) OUT(IN) GIRD  STATUS   (FT)','  (IN) RATIO  (FT)',/,'-------- ---- ---- ------ ------- ---- -------- -----',' ----- ----- -----')")
    for (_, recs) in _wpbr_host_blocks(s, w), i in recs
        r = _wpbr_rec!(s, w, i); all = true
        for m in 1:Int(r.ilcan)
            st = get(_BR_CANKER_STATUS, Int(r.istcan[m]), ""); st == "" && continue
            x = (Int(t.tree_id[i]), i, m, r.dup[m] / 30.48f0, r.dout[m] / 2.54f0, r.girdl[m], st)
            all ? ffmt(io, "(I8,1X,I4,3X,I2,2X,F5.1,3X,F5.1,1X,F4.0,1X,A8,1X,F5.1,1X,F5.1,3X,I3,1X,F5.1)", x..., t.height[i], t.dbh[i], _wpbr_icr(s, i), r.brhtbc / 30.48f0) :
                  ffmt(io, "(I8,1X,I4,3X,I2,2X,F5.1,3X,F5.1,1X,F4.0,1X,A8)", x...)
            all = false
        end
    end
    ffmt(io, "(//)")
    return
end

function _br_tree_list!(s, w::WpbrState, icyc::Int, yr::Int)              # brtout.f
    q = w.rpt; io = q.tio; t = s.trees
    if q.thdr
        q.thdr = false
        ffmt(io, "('Pine Blister Rust Treelist Summary',//,'Key to tree status codes: ',' NL = non-lethal,   PR = prunable,  EX = excisable,'," *
                 "/,26X,' NS = non-salvable, TK = top kill,  DD = tree died,',/,26X,' NO = no cankers'," *
                 "//,'Key to stock type codes:   ','1 = wild stock,   2 = F1 stock,   3 = F3 stock,   4 =',' GCOP stock'," *
                 "//,'Notes: (N/T/A*1000) = Thousands of needles per tree',' per acre.',/,'       Crown Ratio is from FVS and may not correlate'," *
                 "' with Crown Base height if pruning has occurred.',/)")
        ffmt(io, "(' STAND ID: ',A26,4X,'MGMT ID: ',A4,4X,A,/)", _br_id(s)...)
    end
    ffmt(io, "('Cycle: ',I3,4X,'Year: ',I4 /)", icyc, yr)
    ffmt(io, "(38X,'DIAM',3X,'TREE',2X,'TRUNC',2X,'CROWN',1X,'CROWN',5X,'SUM OF',13X,'GROWTH',2X,'EXPECTED',2X,'TOTAL',/,2X,'TREE',7X,'STK',2X," *
             "'AGE',3X,'DBH',3X,'TREES/',1X,'GROWTH',1X,'HEIGHT',1X,'HEIGHT',1X,'RATIO',2X,'BASE',2X,'TARGET AREA',4X,'RUST',4X,'INDEX',3X,'NO. OF'," *
             "3X,'NO. OF',3X,'TREE',/,1X,'NUMBER',2X,'SPC TYP',1X,'(YRS)',1X,'(INCH)',2X,'ACRE',2X,'(INCH)',1X,'(FEET)',1X,'(FEET)',2X," *
             "'(%)',2X,'(FEET)',1X,'(N/T/A*1000)',2X,'INDEX',3X,'(FEET)',2X,'CANKERS',2X,'CANKERS',2X,'STATUS')")
    ffmt(io, "(8('-'),1X,'---',1X,'---',1X,5('-'),1X,6('-'),1X,6('-'),1X,6('-'),1X,6('-'),1X,6('-'),1X,5('-'),1X,6('-'),1X,12('-'),1X,7('-'),1X,8('-'),1X,8('-'),1X,7('-'),1X,8('-'))")
    dg0 = icyc == 0 ? cycle0_do220_dg(s) : nothing                        # the inventory: DG as dgdriv.f DO 220 leaves it
    for (b, recs) in _wpbr_host_blocks(s, w), i in recs
        r = _wpbr_rec!(s, w, i); k = Int(r.ibrstat)
        ffmt(io, "(I8,1X,A3,2X,I1,3X,F4.0,2X,F5.1,1X,F6.1,1X,F6.2,1X,F6.1,1X,F6.1,4X,I2,1X,F6.1,4X,F9.1,1X,F7.5,1X,F8.2,3X,F6.1,4X,I4,1X,A8)",
             Int(t.tree_id[i]), w.brspc[b] * " ", Int(r.istoty), r.brage, t.dbh[i], t.tpa[i], dg0 === nothing ? t.diam_growth[i] : dg0[i], t.height[i],
             Float32(t.trunc[i]) / 100f0, _wpbr_icr(s, i), r.brhtbc / 30.48f0, r.tstarg, r.ri, r.gi / 0.3048f0, r.estcan, Int(r.itcan),
             k == 0 ? "NO      " : k == 9 ? "ESCAPE  " : _BR_CANKER_STATUS[k])
    end
    ffmt(io, "(//)")
    return
end

"The files of BRTLST and BRCLST: opened anew (from the top) at the END of each BRUST block that asks for one."
function br_write_lists(w::WpbrState)
    q = w.rpt
    for (on, path, io) in ((q.topen, q.tname, q.tio), (q.copen, q.cname, q.cio))      # tree list first: it gets a shared unit
        (on && path != "") || continue
        b = take!(io); open(f -> write(f, b), path, isempty(b) ? "a" : "w")
    end
    return
end

const _BR_HEAD = "(//,/T36,'*  *  *  WHITE PINE BLISTER RUST MODEL:',' Version ',A3,'  *  *  *')"
"BRROUT and BRDOUT (brrout.f, brdout.f): the summary table of each host and the table by 2-inch classes, at the end of the main report."
function mr_blister!(s, w::WpbrState)
    (rpt_on(s) && s.trees.n > 0) || return
    q = w.rpt; io = _mrep(s).out; id = _br_id(s); rule = "-"^131
    if w.lbrsum
        ffmt(io, _BR_HEAD, "1.2"); ffmt(io, "(T42,'Stand Summary Statistics for Blister Rust Hosts')")
        ffmt(io, "('STAND ID: ',A26,4X,'MGMT ID: ',A4,4X,A)", id...)
        for b in w.brspm
            (b > 0 && q.lbrout[b]) || continue
            println(io, rule); ffmt(io, "('WPBR HOST: ',A4,T64,'PROPORTION')", rpad(w.brspc[b], 4)); ffmt(io, "(T48,'AVERAGE',9X,'TREES/ACRE')")
            ffmt(io, "(T16,'AVERAGE',22X,'CANKERS/TREE',7X,'INF W/CANKS',13X,'NUMBER OF TREES/ACRE (HOST PINE ONLY)')")
            ffmt(io, "(7X,24('-'),2X,'STAND',2X,20('-'),3X,11('-'),2X,55('-'))")
            ffmt(io, "(7X,'GROWTH',4X,'RUST',6X,'SUM',4X,'DEV',47X,'NON',19X,'NON')")
            ffmt(io, "('YEAR',4X,'INDEX',3X,'INDEX',4X,'TARGET',2X,'FACTOR',4X,'ALL',3X,'LETH',4X,'EXP',4X,'ALL',2X,'LETH',3X,'CLEAN'," *
                     "2X,'LETH',2X,'PRUNE',2X,'EXCISE',3X,'SALV',2X,'TOPKILL',2X,'DEAD',2X,'TOTAL')")
            println(io, rule)
            for x in q.brout
                ffmt(io, "(I4,1X,F8.4,F9.6,F9.2,F8.4,F7.2,2F7.2,F7.2,F6.2,F8.0,F6.0,F7.0,F8.0,F7.0,F9.0,F6.0,F7.0)", Int(x[b, 1]), x[b, 2:18]...)
            end
        end
    end
    w.lbrdbh || return
    ffmt(io, _BR_HEAD, "1.2"); ffmt(io, "(T42,'Stand DBH Class Statistics for Blister Rust Hosts')")
    ffmt(io, "('STAND ID: ',A26,4X,'MGMT ID: ',A4,4X,A)", id...); println(io, rule)
    for (x, y) in zip(q.brdbho, q.brout)
        ffmt(io, "('YEAR',60X,'2-INCH DBH CLASS')"); ffmt(io, "(5('-'),8X,118('-'))")
        ffmt(io, "(F5.0,9X,'0 - 2.9\"',4X,'3 - 4.9\"',4X,'5 - 6.9\"',4X,'7 - 8.9\"',4X,'9 - 10.9\"',2X,'11 - 12.9\"',2X,'13 - 14.9\"',2X," *
                 "'15 - 16.9\"',2X,'17 - 18.9\"',4X,'19\"  +')", y[1, 1])
        ffmt(io, "(11X,10(2X,10('-')))")
        for (k, l) in enumerate(("A.C/T All  ", "A.C/T Leth ", "A.C/T Exp  ", "P.Inf All  ", "P.Inf Leth ", "T/A Clean  ", "T/A NonLeth", "T/A Prune  ",
                                 "T/A Excise ", "T/A NonSalv", "T/A TopKill", "T/A Dead   ", "T/A Total  "))
            ffmt(io, k in (4, 5) ? "(A11,10(8X,F4.2))" : "(A11,10(6X,F6.1))", l, x[:, k]...)
            k in (3, 5, 13) && ffmt(io, "(' ')")
        end
    end
    return
end

"DISPLY precedes BRPR (fvs.f:400, 418), which puts top-killed trees in tree class 3: `f` sees the classes from before."
function br_before_brpr(f, s)
    w = s.wpbr; (w isa WpbrState && !isempty(w.rpt.imc)) || return f()
    c = s.trees.mort_code; n = min(s.trees.n, length(w.rpt.imc)); new = c[1:n]
    c[1:n] = view(w.rpt.imc, 1:n); f(); c[1:n] = new
    return
end
