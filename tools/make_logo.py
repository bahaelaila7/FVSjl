# Writes the logo: docs/public/{icon,logo,logo-dark}.svg. Letters are strokes, so no font is needed.
import math,sys
out=sys.argv[1]
def tree(x,base,h,col,n=3):
    """a conifer: n tiers with soft corners on a short trunk"""
    w=h*0.50; tr=h*0.10; top=base-h; H=h-tr; s=''
    s+=f'<rect x="{x-h*0.035:.2f}" y="{base-tr-1:.2f}" width="{h*0.07:.2f}" height="{tr+1:.2f}" rx="{h*0.02:.2f}"/>'
    for i in range(n):
        a=top+H*(0.0 if i==0 else 0.235*i+0.0); b=top+H*(0.42+0.29*i); hw=w/2*(0.52+0.24*i)
        r=h*0.022
        s+=f'<path d="M{x:.2f} {a:.2f}L{x+hw:.2f} {b:.2f}Q{x:.2f} {b+h*0.055:.2f} {x-hw:.2f} {b:.2f}Z" stroke-width="{2*r:.2f}"/>'
    return f'<g fill="{col}" stroke="{col}" stroke-linejoin="round">{s}</g>'.replace('<rect ','<rect stroke="none" ')
def mark():
    s='<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1f5c40"/><stop offset="1" stop-color="#113726"/></linearGradient><clipPath id="c"><rect width="64" height="64" rx="15"/></clipPath></defs>'
    s+='<g clip-path="url(#c)"><rect width="64" height="64" fill="url(#g)"/>'
    for r,o in ((6,.30),(9.5,.30),(14.5,.26),(18,.24),(23.5,.21),(27,.18),(33,.16),(39.5,.13),(44,.11),(51,.09)): s+=f'<circle cx="43.5" cy="21" r="{r}" fill="none" stroke="#d8f0b8" stroke-opacity="{o}" stroke-width="1"/>'
    s+=f'<path d="M0 53.5Q32 48.5 64 53.5V64H0Z" fill="#0b2a1c"/>'
    s+=tree(12.5,53.6,14,'#c9e77f')+tree(25,52.6,25,'#7fd19a')+tree(43.5,53,40,'#3fae77')+'</g>'
    return s
open(out+'/icon.svg','w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" role="img" aria-label="FVSjl">{mark()}</svg>\n')
def word(ink,acc,sub):
    # x-height letters between y=14 (cap) and y=46 (base)
    p=[]; k=f'fill="none" stroke="{ink}" stroke-width="6.4" stroke-linecap="round" stroke-linejoin="round"'
    p.append(f'<path {k} d="M83 46V17H101M83 31.5H98"/>')                    # F
    p.append(f'<path {k} d="M110 17L122 46L134 17"/>')                       # V
    p.append(f'<path {k} d="M161.5 21.5C159 18 155.500 16.8 152.500 16.8C147 16.8 143.500 19.800 143.500 23.800C143.500 28.300 147 30 152.500 31.300C158.500 32.700 162.500 34.600 162.500 39C162.500 43.300 158.500 46.200 152.800 46.200C148.300 46.200 144.700 44.400 142.500 41"/>') # S
    a=k.replace(ink,acc)
    p.append(f'<path {a} d="M179 27V48.500C179 53 176.500 55.200 171.800 55"/><path {a} d="M193 15V41.500C193 44.700 194.600 46.200 197.500 46"/>') # j l
    p.append(f'<path fill="{sub}" d="M179 19.500C174.800 17.500 174.300 12.500 180.500 8.500C184.800 12.500 184 18 179 19.500Z"/>')  # the dot of the j is a leaf
    return ''.join(p)
for n,ink,acc,leaf in (('logo','#17382a','#2c8f5f','#8dbb2c'),('logo-dark','#eef6ef','#6fd3a0','#c9e77f')):
    open(f'{out}/{n}.svg','w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 206 64" role="img" aria-label="FVSjl">{mark()}{word(ink,acc,leaf)}</svg>\n')
