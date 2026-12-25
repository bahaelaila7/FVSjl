#!/usr/bin/env python3
"""Write <v>.key.in + <v>.tre for every western variant whose grinit.f sets a default stand location (TLAT/TLONG/ELEV):
one synthetic record per species x DBH, no LOCATE keyword and a BLANK STDINFO forest/habitat/elevation, so the run takes
the build's grinit.f TLAT/TLONG/ELEV (vs src/engine/init.jl _GRINIT_LOCATION) and the Hopkins-index crown widths
(cwcalc.f:860-866, Bechtold-2004 model-2 species) depend on all three. One 10-yr cycle, FVS_TreeList (BC: _Metric).
    python3 gen_stands.py            (writes into this directory)
OC drops the 0.5-in records: the strict FVSoc_up traps the benign Float32 underflow exp(-88.2) in organon/htgrowth.f:477
HG_SWO (PP, TCCH 592) — production FVS has no underflow trap. BC drops AT and uses 5 TPA: canada/bc/morts.f:660
(1-RIPP)**FINT underflows on the strict build for a 0.99984 aspen RIPP."""
import math, os
SP = {
 'BM': 'WP WL DF GF MH WJ LP ES AF PP WB LM PY YC AS CW OS OH',
 'CA': 'PC IC RC WF RF SH DF WH MH WB KP LP CP LM JP SP WP PP MP GP WJ BR GS PY OS LO CY BL EO WO BO VO IO BM BU RA MA GC DG FL WN TO SY AS CW WI CN CL OH RW',
 'CI': 'WP WL DF GF WH RC LP ES AF PP WB PY AS WJ MC LM CW OS OH',
 'CR': 'AF CB DF GF WF MH RC WL BC LM LP PI PP WB SW UJ BS ES WS AS NC PW GO AW EM BK SO PB AJ RM OJ ER PM PD AZ CI OS OH',
 'EC': 'WP WL DF SF RC GF LP ES AF PP WH MH PY WB NF WF LL YC WJ BM VN RA PB GC DG AS CW WO PL WI OS OH',
 'EM': 'WB WL DF LM LL RM LP ES AF PP GA AS CW BA PW NC PB OS OH',
 'IE': 'WP WL DF GF WH RC LP ES AF PP MH WB LM LL PM RM PY AS CO MM PB OH OS',
 'KT': 'WP WL DF GF WH RC LP ES AF PP OT',
 'NC': 'OS SP DF WF MA IC BO TO RF PP OH RW',
 'OC': 'PC IC RC GF RF SH DF WH MH WB KP LP CP LM JP SP WP PP MP GP WJ BR GS PY OS LO CY BL EO WO BO VO IO BM BU RA MA GC DG FL WN TO SY AS CW WI CN CL OH RW',
 'OP': 'SF WF GF AF RF SS NF YC IC ES LP JP SP WP PP DF RW RC WH MH BM RA MA TO GC AS CW WO WJ LL WB KP PY DG HT CH WI OT',
 'PN': 'SF WF GF AF RF SS NF YC IC ES LP JP SP WP PP DF RW RC WH MH BM RA WA PB GC AS CW WO WJ LL WB KP PY DG HT CH WI OT',
 'SO': 'WP SP DF WF MH IC LP ES SH PP WJ GF AF SF NF WB WL RC WH PY WA RA BM AS CW CH WO WI GC MC MB OS OH',
 'TT': 'WB LM DF PM BS AS LP ES AF PP UJ RM BI MM NC MC OS OH',
 'UT': 'WB LM DF WF BS AS LP ES AF PP PI WJ GO PM RM UJ GB NC FC MC BI BE OS OH',
 'WC': 'SF WF GF AF RF NF YC IC ES LP JP SP WP PP DF RW RC WH MH BM RA WA PB GC AS CW WO WJ LL WB KP PY DG HT CH WI OT',
 'WS': 'SP DF WF GS IC JP RF PP LP WB WP PM SF KP FP CP LM MP GP WE GB BD RW MH WJ UJ CJ LO CY BL BO VO IO TO GC AS CL MA DG BM MC OS OH',
}
KEY = """STDIDENT
GRINIT01 {v} synthetic all-species, no LOCATE, blank elevation
DATABASE
DSNout
@OUT@
SUMMARY
TREELIDB
END
NOAUTOES
DESIGN                                        11.0       1.0
STDINFO                             60.0     315.0      30.0
INVYEAR       1990.0
NUMCYCLE        1.0
TREELIST           0
TREEFMT
(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,
T52,I2,T66,5I1,T54,7I1,T75,F3.0)
TREEDATA
PROCESS
STOP
"""
KEY_BC = """STDIDENT
GRINITBC BC synthetic all-species, no LOCATE, blank elevation
DATABASE
DSNout
@OUT@
END
DESIGN                                        11.0       1.0
STDINFO        101.0       1.0       0.0     315.0      30.0
INVYEAR         1992
NUMCYCLE           1
TREELIST           0
TREEDATA
DATABASE
SUMMARY
TREELIDB
END
PROCESS
STOP
"""
def rec(tid, plot, sp, dbh, ht, icr):
    l = [' '] * 80
    def put(c, s):
        for k, ch in enumerate(s): l[c - 1 + k] = ch
    put(1, f"{tid:4d}"); put(24, f"{plot:04d}"); put(31, "01"); put(33, "1"); put(34, f"{sp:<3s}")
    put(37, f"{int(round(dbh * 10)):03d}"); put(40, "10"); put(45, f"{int(ht):03d}"); put(48, str(icr))
    put(52, "00"); put(54, "111")
    return ''.join(l).rstrip()
here = os.path.dirname(os.path.abspath(__file__))
for v, sps in SP.items():
    out = []; tid = 0
    for sp in sps.split():
        for j, d in enumerate((0.5, 3.0, 8.0, 15.0, 24.0)):
            tid += 1
            if v == 'OC' and d < 1: continue
            h = 4.5 + 90 * (1 - math.exp(-0.035 * d)) + (-2.5 if d < 1 else 0)
            out.append(rec(tid, 101 + tid % 11, sp, d, h, 3 + (j + 1) % 5))
    open(os.path.join(here, f'{v.lower()}.tre'), 'w').write('\n'.join(out) + '\n')
    open(os.path.join(here, f'{v.lower()}.key.in'), 'w').write(KEY.format(v=v))
out = []; i = 0
for sp in 'PW LW FD BG HW CW PL SE BL PY EP AC OC OH'.split():
    for d, h in ((10, 9), (25, 18), (40, 26), (60, 32)):
        i += 1; out.append(f"{i:7d}   5.0 {sp:<3s}{d:5.1f}     {h:4.1f}")
open(os.path.join(here, 'bc.tre'), 'w').write('\n'.join(out) + '\n')
open(os.path.join(here, 'bc.key.in'), 'w').write(KEY_BC)
