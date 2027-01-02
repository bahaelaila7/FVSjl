#!/usr/bin/env python3
"""alloc.py <folder> [total] [least]: how many cases each variant gets in a step of ten blocks, a multiple of 10. Every variant gets the same least number; the rest goes, one by one, to the variant whose next stand is farthest from all stands taken there
(column 4 of order_<V>.tsv, the same scale in all variants). A stand is taken a second time, with other cards, only when a variant has no new one left. Writes alloc.tsv beside this program."""
import sys,csv,sqlite3,heapq,os
sys.dont_write_bytecode=True; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from neighbours import POOL as FROM
D=sys.argv[1]+'/'; total=int(sys.argv[2]) if len(sys.argv)>2 else 210000; least=int(sys.argv[3]) if len(sys.argv)>3 else 6000
INV='AK BM CA CI CR CS EC EM IE LS NC NE PN SN SO TT UT WC WS'.split()
c=sqlite3.connect(f'file:{D}features.db?mode=ro',uri=True); O={}; B={}
for v in INV: O[v]=[(r[1],9. if r[2].startswith('cover') else float(r[3])) for r in csv.reader(open(D+f'order_{v}.tsv'),delimiter='\t')]; B[v]=[r[0] for r in csv.reader(open(D+f'bare_{v}.tsv'),delimiter='\t')]
for v,w in FROM.items():
    s={x for x, in c.execute(f'select STAND_CN from S where {w}')}; src=dict(KT=['IE'],BC=['IE'],OC=['CA','NC'],OP=['PN','WC'],ON=['LS'])[v]
    O[v]=sorted((x for u in src for x in O[u] if x[0] in s),key=lambda x:-x[1]); B[v]=[x for u in src for x in B[u] if x in s]
trees={v:c.execute(f"select count(*) from S where {FROM.get(v) or chr(86)+'ARIANT='+chr(39)+v+chr(39)} and live+dead>0").fetchone()[0] for v in O}
n={v:least for v in O}; left=total-least*len(O); new={v:least-len(B[v]) for v in O}
# first the stands that cover each forest, habitat, ecoregion, leading species and size, site species, plot design, pattern of missing fields and damage code twice (value 9), then by distance
mono={}
for v,l in O.items():
    m=9.; q=[]
    for x,d in l: m=min(m,d); q.append(m)
    mono[v]=q
h=[(-mono[v][new[v]],v) for v in O if new[v]<len(O[v])]; heapq.heapify(h); last=None
while left and h:
    d,v=heapq.heappop(h); last=-d; n[v]+=1; new[v]+=1; left-=1
    if new[v]<len(O[v]): heapq.heappush(h,(-mono[v][new[v]],v))
m={v:x//10*10 for v,x in n.items()}                                                            # the ten blocks are equal: the variants with the largest remainders get the cases left over
for v in sorted(n,key=lambda v:(-(n[v]%10),v))[:(sum(n.values())-sum(m.values()))//10]: m[v]+=10
n=m; T=os.path.dirname(os.path.abspath(__file__))+'/alloc.tsv'; f=open(T,'w'); print('variant','stands_with_trees','cases',sep='\t',file=f)
for v in sorted(O): print(v,trees[v],n[v],sep='\t',file=f)
f.close(); print(open(T).read()); print('sum',sum(n.values()),'left',left,'distance at which the filling ends',last)
