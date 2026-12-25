import re,sys
src=open(sys.argv[1],'rb').read().decode('latin-1').replace('\r\n','\n')
out=[]
for line in src.split('\n'):
    m=re.match(r'^(\s+)CALL (BM[A-Z]+) *\((SINDX,IYR[^)]*|IYR)\)(.*)$',line)
    if m and not line.startswith(('c','C','*')):
        ind,name,args,rest=m.groups()
        tagname=name if name!='BMMORT' else ('BMMORTF' if '.FALSE.' in args else 'BMMORTS')
        if args.startswith('SINDX'):
            pre=f"{ind}CALL BMSDMP('PRE_{tagname}',SINDX,IYR)"; pst=f"{ind}CALL BMSDMP('PST_{tagname}',SINDX,IYR)"
        else:
            pre=f"{ind}CALL BMSDML('PRE_{tagname}',IYR)"; pst=f"{ind}CALL BMSDML('PST_{tagname}',IYR)"
        # IF(...) one-line form handled below
        out+= [pre,line,pst]; continue
    m2=re.match(r'^(\s+)IF \((.*)\) CALL (BM[A-Z]+)\((SINDX,IYR)\)(.*)$',line)
    if m2:
        ind,cond,name,args,rest=m2.groups()
        out+=[f"{ind}IF ({cond}) THEN",f"{ind}  CALL BMSDMP('PRE_{name}',SINDX,IYR)",f"{ind}  CALL {name}({args})",
              f"{ind}  CALL BMSDMP('PST_{name}',SINDX,IYR)",f"{ind}ENDIF"]; continue
    out.append(line)
# the one two-line IF ... CALL (bmdrv.f:170-171 BMIPS)
txt='\n'.join(out)
import re as _re
txt=_re.sub(r"\n(\s+)IF \(\(PBSPEC \.EQ\. 3\) \.OR\. \(IPSON\)\)\s*\n\s+>\s+CALL BMIPS \(SINDX,IYR\)",
            lambda m: f"\n{m.group(1)}IF ((PBSPEC .EQ. 3) .OR. (IPSON)) THEN\n{m.group(1)}  CALL BMSDMP('PRE_BMIPS',SINDX,IYR)\n"
                      f"{m.group(1)}  CALL BMIPS (SINDX,IYR)\n{m.group(1)}  CALL BMSDMP('PST_BMIPS',SINDX,IYR)\n{m.group(1)}ENDIF", txt)
assert 'PST_BMIPS' in txt
open(sys.argv[2],'w').write(txt)
