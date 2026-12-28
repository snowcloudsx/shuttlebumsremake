"""Bake the two four-panel OBJs to a fold atlas and a reduced spring graph.
Run from project root, then run Godot --headless -s tools/bake_fabric.gd.
"""
from pathlib import Path
from math import atan2, tau, floor, hypot
from collections import Counter
import json

W,H = 192,128
# front/back share the same circumference. The limbs get separate charts.
charts = 5
atlas = [0.] * (charts*W*H)
weights = [0.] * len(atlas)
links = Counter()

def clamp(v,a,b):
    return min(b,max(a,v))

def chart(p, pants):
    x,y,z = p
    if pants:
        # Straighten the splayed legs and remove the forward bend at the knees.
        t = clamp((.34-y)/.78,0,1)
        return 3+int(x>0), abs(x)-(.117+.133*t), z+.047*t, t
    if abs(x)>.249 and y>.025:
        t = clamp((abs(x)-.25)/.51,0,1)
        return 1+int(x>0), y-.155, z-.012*t, t
    return 0,x,z,clamp((.255-y)/.62,0,1)

def bake(name):
    verts,faces = [],[]
    for line in Path('assets_src/garments/'+name+'.obj').read_text().splitlines():
        bits=line.split()
        if bits[:1]==['v']:
            verts.append(tuple(map(float,bits[1:4])))
        if bits[:1]==['f']:
            faces.append(tuple(int(s.split('/')[0])-1 for s in bits[1:]))
    ring=[set() for _ in verts]
    for a,b,c in faces:
        for i,j in [(a,b),(b,c),(c,a)]:
            ring[i].add(j)
            ring[j].add(i)
    # Use connected panels to distinguish shoulder triangles from the sleeves.
    panel={}
    for i in range(len(verts)):
        if i in panel: continue
        chunk={i}
        todo=[i]
        while todo:
            for j in ring[todo.pop()]:
                if j not in chunk:
                    chunk.add(j)
                    todo.append(j)
        mean=sum(verts[j][0] for j in chunk)/len(chunk)
        for j in chunk: panel[j]=mean
    coords=[]
    for i,p in enumerate(verts):
        k,x,z,t=chart(p,name=='pants')
        if name=='longsleeve' and abs(panel[i])<.1:
            k,x,z,t=0,p[0],p[2],clamp((.255-p[1])/.62,0,1)
        if name=='pants': k=3+int(panel[i]>0)
        coords.append((k,(atan2(x,z)/tau)%1,t,hypot(x,z)))
    # Subtract a low-pass surface along the actual triangle edges. This keeps
    # gathered fabric and creases while discarding the source's overall cut.
    smooth=[c[3] for c in coords]
    for _ in range(9):
        smooth=[.35*smooth[i]+.65*sum(smooth[j] for j in r)/len(r) if r else smooth[i] for i,r in enumerate(ring)]
    fold=[clamp((v[3]-smooth[i])/.012,-1,1) for i,v in enumerate(coords)]
    def node(i):
        k,u,t,_=coords[i]
        return k*64+round(t*7)*8+round(u*8)%8
    for i,r in enumerate(ring):
        for j in r:
            a,b=sorted((node(i),node(j)))
            if i>=j or a==b or a//64!=b//64: continue
            if abs(a//8-b//8)<=1 and (b-a)%8 in (0,1,7):
                links[a,b]+=1
    # Rasterize triangle heights, unwrapping faces crossing the angular seam.
    for face in faces:
        a,b,c=face
        k,u,_,_=coords[a]
        def xy(i):
            _,v,t,_=coords[i]
            return (u+(v-u+.5)%1-.5)*W,t*(H-1)
        x,y=xy(a); bx,by=xy(b); cx,cy=xy(c)
        dx,dy=bx-x,by-y
        ex,ey=cx-x,cy-y
        det=dx*ey-dy*ex
        if abs(det)<.001 or max(abs(dx),abs(ex))>.26*W: continue
        for row in range(floor(min(y,by,cy)),floor(max(y,by,cy))+1):
            for col in range(floor(min(x,bx,cx)),floor(max(x,bx,cx))+1):
                s=((col-x)*ey-(row-y)*ex)/det
                t=((row-y)*dx-(col-x)*dy)/det
                if s<0 or t<0 or s+t>1: continue
                q=(k*H+row)*W+col%W
                atlas[q]+=fold[a]*(1-s-t)+fold[b]*s+fold[c]*t
                weights[q]+=1
    print(name,len(verts),len(faces))
for obj in ['longsleeve','pants']: bake(obj)
# Small gaps at the panel joins are filled from their neighbours.
for _ in range(6):
    out=atlas.copy()
    for i,w in enumerate(weights):
        if w: continue
        near=[i-W,i+W,i-i%W+(i+1)%W,i-i%W+(i-1)%W]
        near=[j for j in near if j//(W*H)==i//(W*H) and weights[j]]
        if near: out[i]=sum(atlas[j]/weights[j] for j in near)/len(near)
    atlas=out
    weights=[w or float(v!=0) for w,v in zip(weights,atlas)]
# Stitch rings across panel boundaries even where the OBJ has split vertices.
for i in range(320):
    links[tuple(sorted((i,i-i%8+(i+1)%8)))]+=1
    if i%64<56: links[i,i+8]+=1
dest=Path('build/cloth_bake')
dest.mkdir(exist_ok=True, parents=True)
(dest/'cloth_height.raw').write_bytes(bytes(round(127.5+127.5*v/max(1,w)) for w,v in zip(weights,atlas)))
(dest/'cloth_links.json').write_text(json.dumps([[a,b,min(n,12)] for (a,b),n in sorted(links.items())]))
print(len(links),'springs')
