# the texture's background filled with the colour of the nearest piece (it showed as light lines at the seams)
import sys
import numpy as np
from PIL import Image
o=sys.argv[1]; z=np.load(o+'/bunny.npz'); U,I=z['U'],z['I']; S=2048; t=np.asarray(Image.open(o+'/bunny.png').convert('RGB')).astype(np.float32).copy(); m=np.zeros((S,S),bool)
for a,b,c in U[I]*S-0.5:
    x0,x1=int(max(min(a[0],b[0],c[0]),0)),int(min(max(a[0],b[0],c[0])+1,S-1)); y0,y1=int(max(min(a[1],b[1],c[1]),0)),int(min(max(a[1],b[1],c[1])+1,S-1)); den=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
    if abs(den)<1e-9: continue
    gx,gy=np.meshgrid(np.arange(x0,x1+1),np.arange(y0,y1+1)); p=((b[1]-c[1])*(gx-c[0])+(c[0]-b[0])*(gy-c[1]))/den; q=((c[1]-a[1])*(gx-c[0])+(a[0]-c[0])*(gy-c[1]))/den; m[y0:y1+1,x0:x1+1]|=(p>=0)&(q>=0)&(p+q<=1)
e=m.copy()                                   # (the pieces' own rims are already mixed with the background: 3 px in)
for _ in range(3): e=e&np.roll(e,1,0)&np.roll(e,-1,0)&np.roll(e,1,1)&np.roll(e,-1,1)
k=e.astype(np.float32); t*=k[...,None]
for _ in range(40):
    s=np.zeros_like(t); n=np.zeros_like(k)
    for d in ((1,0),(-1,0),(1,1),(-1,1)): s+=np.roll(t,d[0],d[1]); n+=np.roll(k,d[0],d[1])
    g=(k==0)&(n>0); t[g]=s[g]/n[g][:,None]; k[g]=1
t[k==0]=(190,140,105); Image.fromarray(t.clip(0,255).astype(np.uint8)).save(o+'/bunny.png'); print('pieces cover %.2f'%m.mean())
