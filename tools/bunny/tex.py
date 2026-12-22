import json,struct,sys,io
import numpy as np
from PIL import Image,ImageFilter
d=open(sys.argv[1],'rb').read(); n=struct.unpack('<I',d[12:16])[0]; j=json.loads(d[20:20+n]); bn=d[28+n:]; v=j['bufferViews'][j['images'][0]['bufferView']]
t=np.asarray(Image.open(io.BytesIO(bn[v.get('byteOffset',0):][:v['byteLength']])).convert('RGB').resize((2048,2048),Image.LANCZOS)).astype(float).copy()
yy,xx=np.mgrid[0:2048,0:2048]
for x,y in ((214,173),(174,241)):
    r=np.hypot(xx-x*2,yy-y*2); ring=(r>32)&(r<40); k=np.clip((36-r)/12,0,1)[...,None]; t=t*(1-k)+t[ring].mean(0)*k
# the strap's own patch: plain
q=t[1600:1910,1200:2000]; m=(q[...,2]>q[...,1]+25)&(q[...,2]>q[...,0]-5); q[m]=(198,146,106)
# the longer part of the tee: its own patch, from the colours along the old edge, and the old edge's dark line off
z=np.load(sys.argv[2]+'/hem.npz'); uv,an=z['uv']*2048,z['a']; tee0=t.copy(); mid=np.array([1720,1310.]); smp=[]
for p in uv:
    q=p+(mid-p)*.10; x,y=int(q[0]),int(q[1]); smp.append(t[y-14:y+15,x-14:x+15].reshape(-1,3).mean(0))
smp=np.array(smp); L=smp.mean(1); aa=(an-an[0])/(an[-1]-an[0]); u=np.linspace(0,1,2*129+13); l=np.interp(u,aa,L); g=np.exp(-.5*(np.arange(-40,41)/16.)**2); g/=g.sum(); l=np.convolve(np.concatenate([l[-41:-1],l,l[1:41]]),g,'valid')[:len(u)]
v=np.linspace(0,1,2*56+12)[:,None]; fold=3.5*np.sin(u*2*np.pi*9)*v+2.5*np.sin(u*2*np.pi*14+1)*v; b=l*(1-v)+(l*.35+226*.65)*v+fold; b=b-26*np.clip((v-.93)/.07,0,1)*(v<.985); b=np.repeat(b[...,None],3,2)*np.array([.995,.99,1.0]); x0,y0=778*2-6,958*2-6; t[y0:y0+b.shape[0],x0:x0+b.shape[1]]=b
seg=np.concatenate([uv[i]+(uv[i+1]-uv[i])*np.linspace(0,1,8)[:,None] for i in range(len(uv)-1) if np.hypot(*(uv[i+1]-uv[i]))<80]); own=np.concatenate([i+np.linspace(0,1,8) for i in range(len(uv)-1) if np.hypot(*(uv[i+1]-uv[i]))<80]); box=(slice(960,1640),slice(1400,2048)); q=np.stack([xx[box].ravel(),yy[box].ravel()],1).astype(np.float32); d2=np.full(len(q),1e9,np.float32); ix=np.zeros(len(q),int)
for c in range(0,len(seg),40):
    w=((q[:,None]-seg[None,c:c+40].astype(np.float32))**2).sum(2); a=w.argmin(1); m=w[np.arange(len(q)),a]; b2=m<d2; d2[b2]=m[b2]; ix[b2]=a[b2]+c
d2=np.sqrt(d2); k=np.clip((60-d2)/54,0,1); k=(k*k*(3-2*k)).reshape(680,-1)[...,None]; lum=np.interp(np.interp(own[ix],np.arange(len(aa)),aa),np.linspace(0,1,len(l)),l).reshape(680,-1)[...,None]*np.array([.995,.99,1.0]); t[box]=t[box]*(1-k)+lum*k
# the front's painted folds, softer (not the heart)
fr=(slice(1010,1200),slice(1560,1890)); b=np.asarray(Image.fromarray(t.clip(0,255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(20))).astype(float); hx,hy=xx[fr],yy[fr]
k=np.zeros(hx.shape)
for x,y in ((1642,1100),(1802,1100)): k=np.maximum(k,np.clip((62-np.hypot(hx-x,hy-y))/34,0,1))
pink=(t[fr][...,0]-t[fr][...,1])>18; k[pink]=0; t[fr]=t[fr]*(1-k[...,None])+np.array([232,231,233.])*k[...,None]*.6+b[fr]*k[...,None]*.4
# the shorts: one even cloth (their old edge was painted dark)
bx=(slice(930,1710),slice(960,1530)); q=t[bx]; g=(np.abs(q[...,0]-q[...,1])<14)&(np.abs(q[...,1]-q[...,2])<14); lum=q.mean(2); even=208+(lum-205)*.18; q[g]=np.clip(even[g],190,222)[:,None]*np.array([.995,.99,1.0])
Image.fromarray(t.clip(0,255).astype(np.uint8)).save(sys.argv[2]+'/bunny.png'); print('ok')
