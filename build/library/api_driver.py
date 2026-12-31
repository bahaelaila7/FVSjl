"""Run a script of FVS API calls through a shared library and print every answer.

    python3 api_driver.py <library> <script> [> trace]

The library may be the Fortran one (bin/makefile of USDA FVS) or the one build/library makes: the calls are the same, by
the names gfortran exports. test/integration/test_api.jl reads the same scripts and calls the Julia functions, so the
three traces can be compared line by line. Run in a directory that holds the keyword and tree files.

A script has one call on a line (# starts a comment):

    cmd <command line>              fvsSetCmdLine
    stop <code> <year>              fvsSetStoppointCodes, then FVS
    run                             FVS once more
    finish                          FVS until it returns a code other than 0
    dims | stand | svsdims | codes  fvsDimSizes | fvsStandID | fvsSVSDimSizes | stop point, restart and ICCODE codes
    summary                         fvsSummary for rows 0 to ncycles+2
    trees [name ...]                fvsTreeAttr get (every name if none is given)
    species [name ...]              fvsSpeciesAttr get
    evmon [name ...]                fvsEvmonAttr get
    ffe | svs                       fvsFFEAttrs get | fvsSVSObjData get
    settree <name> <op> <x> [k r]   get, change the items i with mod(i,k) == r (from 0), set; op is add, mul or const
    setspecies ... | setffe ... | setsvs ...    likewise
    setevmon <name> <value>
    addtrees <n> [sp]               fvsAddTrees with n made-up trees, of several species or all of species sp
    addact <year> <code> [p ...]    fvsAddActivity
    speciescodes                    fvsSpeciesCode for indices 0 to maxspecies+1
    units                           fvsUnitConversion for every name
    cut <p>                         fvsCutTrees
    closefile <name>                fvsCloseFile
    faults                          the calls with a wrong argument
    cvariants                       the bind(C) and the .C (Cfvs...) routines against the plain ones

Numbers are printed as the 16 hexadecimal digits of the double.
"""

from __future__ import annotations

import ctypes
import re
import struct
import sys
from ctypes import byref, c_double, c_int, c_size_t, create_string_buffer
from pathlib import Path

TREE = """tpa mort dbh dg ht htg crwdth cratio species age plot tcuft mcuft scuft bdft defect ptbalt mgmtcd plotsize
bapctile crownwt0 crownwt1 crownwt2 crownwt3 crownwt4 crownwt5 id special kutkod wk6""".split()
SPECIES = """spccf spsiteindx spsdi bfmind bftopd bfstmp frmcls bfmeth mcmind mctopd mcstmp mcmeth scfmind scftopd
scfstmp baimult htgmult mortmult mortdia1 mortdia2 regdmult reghmult maxdbh minmort maxdbhcd maxht""".split()
EVMON = """year age btpa btcuft bmcuft bbdft bba bccf btopht badbh yes no cycle numtrees bsdimax bsdi brden brden2 bhtwtba
bscuft habtype slope aspect elev sampwt invyear cendyear evphase smr site cut lat long state county fortyp sizcls stkcls
propstk mai agecmp bdbhwtba silvahft fisherin bsdi2 babvbio bmerbio bsawbio bfolbio babvcrb bmercrb bsawcrb bfolcrb bgmd
loccode atpa atcuft amcuft abdft aba accf atopht aadbh rtpa rtcuft rmcuft rbdft asdimax asdi arden adbhwtba arden2 asdi2
ahtwtba ascuft rscuft aabvbio rabvbio amerbio rmerbio asawbio rsawbio aabvcrb rabvcrb amercrb rmercrb asawcrb rsawcrb
afolbio rfolbio afolcrb rfolcrb agmd acc mort pai dtpa dtpa% dba dba% dccf dccf% tm%stnd tm%df tm%gf mpbtpak bw%stnd
mpbprob bsclass asclass bstrdbh astrdbh fire minsoil crownidx fireyear bcancov acancov crbaseht torchidx crbulkdn
disccost discrevn forstval harvcost harvrevn irr pctcost pnv rprodval sev bmaxhs amaxhs bminhs aminhs bnumss anumss
discrate undiscst undisrvn eccuft ecbdft shrubwt herbwt mybba myaba another""".split()
FFE = [f"fallyrs{i}" for i in range(6)]
SVS = """objtype objindex xloc yloc snagdbh snaglen snagyear snagspp snagfdir snagstat snagwt0 snagwt1 snagwt2 snagwt3
cwddia cwdlen cwdpil cwddir cwdwt""".split()
UNITS = """CMtoIN CMtoFT MtoIN MtoFT KMtoMI M2toFT2 HAtoACR M3toFT3 KGtoLB TMtoTI CtoF1 CtoF2 INtoCM FTtoCM INtoM FTtoM
MItoKM FT2toM2 ACRtoHA FT3toM3 LBtoKG TItoTM FtoC1 FtoC2 BTUtoKJ M2pHAtoFT2pACR M3pHAtoFT3pACR FT2pACRtoM2pHA
FT3pACRtoM3pHA nothing""".split()


def hx(v: float) -> str:
    return struct.pack(">d", v).hex()


class Api:
    def __init__(self, path: str):
        self.lib = ctypes.CDLL(path)

    def f(self, name: str, *args, lens=()):
        """A Fortran routine: every argument by reference, the lengths of the character arguments at the end."""
        fn = getattr(self.lib, name + "_")
        fn.restype = None
        fn(*args, *[c_size_t(n) for n in lens])

    def dims(self) -> list[int]:
        v = [c_int() for _ in range(7)]
        self.f("fvsdimsizes", *map(byref, v))
        return [x.value for x in v]

    def svsdims(self) -> list[int]:
        v = [c_int() for _ in range(6)]
        self.f("fvssvsdimsizes", *map(byref, v))
        return [x.value for x in v]

    def attr(self, routine: str, name: str, action: str, n: int | None, buf, nch: int | None = None) -> int:
        size = 9 if routine == "fvsevmonattr" else 10
        nm, ac = create_string_buffer(name.encode().ljust(24), 25), create_string_buffer(action.encode().ljust(12), 13)
        rc, nc = c_int(-9), c_int(len(name) if nch is None else nch)
        num = [] if n is None else [byref(c_int(n))]
        self.f(routine, nm, byref(nc), ac, *num, buf, byref(rc), lens=(size, 4))
        return rc.value


def clean(b: bytes) -> str:
    return b.decode("latin-1").replace("\0", "~").replace("\n", "|")


def made_up_trees(n: int, maxsp: int, nplots: int) -> list[list[float]]:
    return [[0.5 + 1.7 * (i % 11) for i in range(n)], [1.0 + (3 * i) % maxsp for i in range(n)],
            [5.0 + 6.5 * (i % 11) for i in range(n)], [float(20 + 7 * (i % 9)) for i in range(n)],
            [1.0 + i % max(nplots, 1) for i in range(n)], [2.0 + 0.75 * (i % 5) for i in range(n)]]


def run(a: Api, script: list[str], out) -> None:
    def p(*x):
        print(*x, file=out)

    size = {
        "tree": ("fvstreeattr", TREE, lambda nm: a.dims()[0]),
        "species": ("fvsspeciesattr", SPECIES, lambda nm: a.dims()[4]),
        "ffe": ("fvsffeattrs", FFE, lambda nm: a.dims()[4]),
        "svs": ("fvssvsobjdata", SVS,
                lambda nm: a.svsdims()[1 if nm.startswith("snag") else 2 if nm.startswith("cwd") else 0]),
    }

    def get(kind, nm):
        routine, _, n = size[kind]
        n = n(nm)
        buf = (c_double * max(n, 1))()
        rc = a.attr(routine, nm, "get", None if kind == "species" else n, buf)
        return rc, buf, n

    def show(kind, names):
        for nm in names or size[kind][1]:
            rc, buf, n = get(kind, nm)
            p(kind, nm, rc, *[hx(buf[i]) for i in range(n)])

    def change(kind, w):
        nm, op, x = w[0], w[1], float(w[2])
        k, r = (int(w[3]), int(w[4])) if len(w) > 3 else (1, 0)
        rc, buf, n = get(kind, nm)
        for i in range(n):
            if i % k == r:
                buf[i] = x if op == "const" else buf[i] + x if op == "add" else buf[i] * x
        rc = a.attr(size[kind][0], nm, "set", None if kind == "species" else n, buf)
        p("set", kind, nm, rc)

    def fvs() -> int:
        rc = c_int(-9)
        a.f("fvs", byref(rc))
        return rc.value

    def codes():
        v = [c_int(-9) for _ in range(5)]
        a.f("fvsgetstoppointcodes", byref(v[0]), byref(v[1]))
        a.f("fvsgetrestartcode", byref(v[2]))
        a.f("fvsgetrtncode", byref(v[3]))
        a.f("fvsgeticcode", byref(v[4]))
        return [x.value for x in v]

    for line in script:
        w = line.split("#")[0].split()
        if not w:
            continue
        op, w = w[0], w[1:]
        p(">", op, *w)
        if op == "cmd":
            s = " ".join(w).encode()
            rc = c_int(-9)
            a.f("fvssetcmdline", s, byref(c_int(len(s))), byref(rc), lens=(len(s),))
            p("rtn", rc.value)
        elif op == "stop":
            a.f("fvssetstoppointcodes", byref(c_int(int(w[0]))), byref(c_int(int(w[1]))))
            p("fvs", fvs(), *codes())
        elif op == "run":
            p("fvs", fvs(), *codes())
        elif op == "finish":
            n = 0
            while (rc := fvs()) == 0 and n < 500:
                n += 1
            p("fvs", rc, *codes())
        elif op == "codes":
            p("codes", *codes())
        elif op == "dims":
            p("dims", *a.dims())
        elif op == "svsdims":
            p("svsdims", *a.svsdims())
        elif op == "stand":
            b = [create_string_buffer(b"?" * n, n) for n in (26, 40, 4)]
            v = [c_int(-9) for _ in range(3)]
            a.f("fvsstandid", *b, *map(byref, v), lens=(26, 40, 4))
            p("stand", *[x.value for x in v], *[f"<{clean(x.raw[:n.value])}>" for x, n in zip(b, v)])
        elif op == "summary":
            for i in range(0, a.dims()[1] + 3):
                v, o = (c_int * 22)(), [c_int(-9) for _ in range(4)]
                a.f("fvssummary", v, byref(c_int(i)), *map(byref, o))
                p("summary", i, *[x.value for x in o], *v)
        elif op == "trees":
            show("tree", w)
        elif op in ("species", "ffe", "svs"):
            show(op, w)
        elif op == "evmon":
            for nm in w or EVMON:
                v = c_double(-9)
                rc = a.attr("fvsevmonattr", nm, "get", None, byref(v))
                p("evmon", nm, rc, hx(v.value))
        elif op in ("settree", "setspecies", "setffe", "setsvs"):
            change(op[3:], w)
        elif op == "setevmon":
            p("set", w[0], a.attr("fvsevmonattr", w[0], "set", None, byref(c_double(float(w[1])))))
        elif op == "addtrees":
            d, n = a.dims(), int(w[0])
            made = made_up_trees(n, d[4], d[2])
            if len(w) > 1:
                made[1] = [float(w[1])] * n
            cols = [(c_double * max(n, 1))(*c) for c in made]
            rc = c_int(-9)
            a.f("fvsaddtrees", *cols, byref(c_int(n)), byref(rc))
            p("addtrees", rc.value)
        elif op == "addact":
            q = [float(x) for x in w[2:]]
            rc = c_int(-9)
            a.f("fvsaddactivity", byref(c_int(int(w[0]))), byref(c_int(int(w[1]))), (c_double * max(len(q), 1))(*q),
                byref(c_int(len(q))), byref(rc))
            p("addact", rc.value)
        elif op == "speciescodes":
            for i in range(0, a.dims()[4] + 2):
                b = [create_string_buffer(b"?" * n, n) for n in (4, 4, 6)]
                v = [c_int(-9) for _ in range(4)]
                a.f("fvsspeciescode", *b, byref(c_int(i)), *map(byref, v), lens=(4, 4, 6))
                p("code", i, *[x.value for x in v], *[f"<{clean(x.raw[:n.value])}>" for x, n in zip(b, v)])
        elif op == "units":
            for nm in UNITS:
                v, rc = c_double(-9), c_int(-9)
                a.f("fvsunitconversion", nm.encode().ljust(15), byref(c_int(len(nm))), byref(v), byref(rc), lens=(15,))
                p("unit", nm, rc.value, hx(v.value))
        elif op == "cut":
            n = a.dims()[0]
            v, rc = (c_double * max(n, 1))(*[float(w[0])] * n), c_int(-9)
            a.f("fvscuttrees", v, byref(c_int(n)), byref(rc))
            p("cut", rc.value, *[hx(v[i]) for i in range(min(n, 3))])
        elif op == "closefile":
            s = " ".join(w).encode()
            a.f("fvsclosefile", s, byref(c_int(len(s))), lens=(len(s),))
        elif op == "faults":
            faults(a, p)
        elif op == "cvariants":
            cvariants(a, p)
        else:
            raise SystemExit(f"unknown command: {line}")
        out.flush()


def faults(a: Api, p) -> None:
    d, s = a.dims(), a.svsdims()
    big = d[3] + 1
    buf = (c_double * (big + 5000))()

    def one(tag, *args):
        for i in range(len(buf)):
            buf[i] = -7.0
        p("fault", tag, a.attr(*args), hx(buf[0]))

    for act in ("get", "set"):
        one(f"tree {act} n+1", "fvstreeattr", "dbh", act, d[0] + 1, buf)
        one(f"tree {act} max+1", "fvstreeattr", "dbh", act, big, buf)
        one(f"tree {act} name", "fvstreeattr", "nothing", act, d[0], buf)
        one(f"tree {act} case", "fvstreeattr", "DBH", act, d[0], buf)
        one(f"species {act} name", "fvsspeciesattr", "nothing", act, None, buf)
        one(f"species {act} nch0", "fvsspeciesattr", "spsdi", act, None, buf, 0)
        one(f"species {act} nch11", "fvsspeciesattr", "spsdi", act, None, buf, 11)
        one(f"ffe {act} n-1", "fvsffeattrs", "fallyrs0", act, d[4] - 1, buf)
        one(f"ffe {act} name", "fvsffeattrs", "nothing", act, d[4], buf)
        one(f"ffe {act} nch0", "fvsffeattrs", "fallyrs0", act, d[4], buf, 0)
        one(f"svs {act} n+1", "fvssvsobjdata", "xloc", act, s[0] + 1, buf)
        one(f"svs {act} name", "fvssvsobjdata", "nothing", act, s[0], buf)
        one(f"svs {act} nch0", "fvssvsobjdata", "xloc", act, s[0], buf, 0)
    one("tree other action", "fvstreeattr", "dbh", "look", d[0], buf)
    one("species other action", "fvsspeciesattr", "spsdi", "look", None, buf)
    one("evmon other action", "fvsevmonattr", "year", "look", None, buf)
    one("evmon other action, unknown", "fvsevmonattr", "nothing", "look", None, buf)
    one("evmon unknown", "fvsevmonattr", "nothing", "get", None, buf)
    rc = c_int(-9)
    zero = (c_double * 1)()
    for n in (0, big):
        a.f("fvsaddtrees", zero, zero, zero, zero, zero, zero, byref(c_int(n)), byref(rc))
        p("fault addtrees", n, rc.value)
    v = c_double(-9)
    for n in (0, 16):
        a.f("fvsunitconversion", b"CMtoIN".ljust(20), byref(c_int(n)), byref(v), byref(rc), lens=(15,))
        p("fault unit", n, rc.value, hx(v.value))


def cvariants(a: Api, p) -> None:
    lib, d = a.lib, a.dims()
    n, maxsp = d[0], d[4]

    def pp(b):  # char**
        return byref(ctypes.c_char_p(b))

    def call(tag, fc, args):
        fn = getattr(lib, fc)
        fn.restype = None
        fn(*args)

    def three(tag, base, name, num, cnt):
        for act in (b"get", b"set"):
            for nch in (len(name), 0, 16):
                buf, rc = (c_double * max(cnt, 1))(), c_int(-9)
                if act == b"set":  # what the routine holds already
                    a.attr("fvs" + base.lower(), name.decode(), "get", None if not num else cnt, buf)
                m = [byref(c_int(cnt))] if num else []
                call(tag, "fvs" + base + "C", [name + b" " * 16, byref(c_int(nch)), act, *m, buf, byref(rc)])
                r1, x1 = rc.value, [hx(buf[i]) for i in range(min(cnt, 4))]
                rc = c_int(-9)
                call(tag, "Cfvs" + base, [pp(name + b" " * 16), byref(c_int(nch)), pp(act), *m, buf, byref(rc)])
                p("c", base, act.decode(), nch, r1, rc.value, *x1)

    three("tree", "TreeAttr", b"dbh", True, n)
    three("species", "SpeciesAttr", b"spsdi", False, maxsp)
    three("evmon", "EvmonAttr", b"year", False, 1)
    three("ffe", "FFEAttrs", b"fallyrs0", True, maxsp)
    three("svs", "SVSObjData", b"xloc", True, a.svsdims()[0])
    for i in (0, 1, maxsp, maxsp + 1):
        b = [create_string_buffer(b"?" * k, k) for k in (5, 5, 7)]
        call("code", "fvsSpeciesCodeC", [*b, byref(c_int(i))])
        t1 = [clean(x.value) for x in b]
        b = [create_string_buffer(b"?" * k, k) for k in (5, 5, 7)]
        call("code", "CfvsSpeciesCode", [*[byref(ctypes.cast(x, ctypes.c_char_p)) for x in b], byref(c_int(i))])
        p("c SpeciesCode", i, *(f"<{x}>" for x in t1), *(f"<{clean(x.value)}>" for x in b))
    b = [create_string_buffer(b"?" * k, k) for k in (27, 41, 5, 37)]
    call("stand", "fvsStandIDC", b)
    t = [clean(x.value) for x in b]
    b = [create_string_buffer(b"?" * k, k) for k in (27, 41, 5, 37)]
    call("stand", "CfvsStandID", [byref(ctypes.cast(x, ctypes.c_char_p)) for x in b])
    p("c StandID", *(f"<{x}>" for x in t[:3]), len(t[3]), int(t == [clean(x.value) for x in b]))
    for nch in (6, 0, 16):
        v, rc, r2 = c_double(-9), c_int(-9), c_int(-9)
        call("unit", "fvsUnitConversionC", [b"CMtoIN".ljust(20), byref(c_int(nch)), byref(v), byref(rc)])
        call("unit", "CfvsUnitConversion", [pp(b"CMtoIN".ljust(20)), byref(c_int(nch)), byref(v), byref(r2)])
        p("c Unit", nch, rc.value, r2.value, hx(v.value))
    for f, bl in (("fvsgetversion", 64), ("fvsgetbuildinfo", 512)):
        buf, nc = create_string_buffer(bl), c_int(-9)
        a.f(f, buf, byref(c_int(bl)), byref(nc))
        s = buf.value.decode()
        shape = [x.split(":")[0] for x in s.split("\n")] if f == "fvsgetbuildinfo" else bool(re.match(r".+ \(.+\)$", s))
        p("version", f, int(nc.value == len(s)), "ok" if shape in (True, ["Version", "Org", "Remote", "Branch", "Commit", "Date"]) else shape)
        small = create_string_buffer(b"?" * 8, 8)
        a.f(f, small, byref(c_int(5)), byref(nc))
        p("version", f, "small", nc.value, clean(small.raw[5:]))


def main() -> None:
    lib, script = sys.argv[1], Path(sys.argv[2])
    run(Api(str(Path(lib).resolve())), script.read_text().splitlines(), sys.stdout)


if __name__ == "__main__":
    main()
