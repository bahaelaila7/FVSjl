#!/usr/bin/env python3
"""Goldens of test_plant_midcycle.jl: planting inside a 10-year cycle, one run per case with the reference programs.
Usage: gen.py <folder with FVS<variant>_up programs> <empty work folder>. Writes goldens.txt beside this script."""
import os, subprocess, sys
CASES = {  # species of the first and second PLANT
    'ec': (2, 10), 'bm': (3, 10), 'so': (3, 10), 'ws': (2, 41), 'sn': (13, 27), 'ca': (5, 9), 'nc': (3, 8), 'wc': (5, 16),
    'cr': (3, 11), 'pn': (5, 16), 'oc': (5, 9), 'op': (5, 16), 'ls': (3, 5), 'ne': (3, 5), 'cs': (3, 5), 'ie': (3, 10),
    'em': (3, 10), 'ci': (3, 10), 'kt': (3, 10), 'tt': (3, 7), 'ut': (3, 10), 'ak': (5, 9), 'bc': (3, 10)}
# ESTAB date, date of the first PLANT, date of the second (c: the later planting is written first)
DATES = {'a': (1992, 1992, 1992), 'b': (1990, 1990, 1993), 'c': (1992, 1996, 1994), 'd': (2001, 2003, 2004)}
ALL = ('sn', 'em', 'ec')          # the others: a and c


def key(sp, dates):
    (a, b), (e, p, q) = sp, dates
    return (f"NOTRIPLE\nNOAUTOES\nECHOSUM\nNOTREES\nINVYEAR         1990\nTIMEINT           0        10\n"
            f"ESTAB         {e:6d}\nPLANT         {p:6d}{a:10d}       400\nPLANT         {q:6d}{b:10d}       400\nEND\n"
            f"NUMCYCLE           5\nPROCESS\nSTOP\n")


if __name__ == '__main__':
    prog, work = sys.argv[1:3]
    here = os.path.dirname(os.path.abspath(__file__))
    out = open(os.path.join(here, 'goldens.txt'), 'w')
    for v, sp in CASES.items():
        for c in 'abcd' if v in ALL else 'ac':
            k = key(sp, DATES[c])
            open(f'{work}/{v}{c}.key', 'w').write(k)
            subprocess.run(['bash', '-c', f'ulimit -c 0; timeout 60 {prog}/FVS{v}_up --keywordfile={v}{c}.key'],
                           cwd=work, capture_output=True)
            rows = [l.strip() for l in open(f'{work}/{v}{c}.sum') if l.strip() and not l.startswith('-999')]
            out.write(f'== {v} {c}\n{k}-- sum\n' + '\n'.join(rows) + '\n')
