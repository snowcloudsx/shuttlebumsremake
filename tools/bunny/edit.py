# bunny_furry_commission.glb -> bunny.npz + tex.jpg: the tee made longer, the strap and everything under the clothes taken off
import json,struct,sys,io
import numpy as np
from PIL import Image
src,out=sys.argv[1:3]
d=open(src,'rb').read(); n=struct.unpack('<I',d[12:16])[0]; j=json.loads(d[20:20+n]); bn=d[28+n:]
def acc(i):
    a=j['accessors'][i]; v=j['bufferViews'][a['bufferView']]; c={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
    t={5126:np.float32,5125:np.uint32,5123:np.uint16,5121:np.uint8}[a['componentType']]; o=v.get('byteOffset',0)+a.get('byteOffset',0); st=v.get('byteStride',0); sz=np.dtype(t).itemsize*c
    if st and st!=sz: return np.stack([np.frombuffer(bn,t,c,o+k*st) for k in range(a['count'])])
    return np.frombuffer(bn,t,a['count']*c,o).reshape(a['count'],c)
P,N,U,J,W,I=[],[],[],[],[],[]; off=0
for me in j['meshes']:
    p=me['primitives'][0]; a=p['attributes']; P.append(acc(a['POSITION'])); N.append(acc(a['NORMAL'])); U.append(acc(a['TEXCOORD_0'])); J.append(acc(a['JOINTS_0']).astype(int)); W.append(acc(a['WEIGHTS_0'])); I.append(acc(p['indices']).reshape(-1,3).astype(int)+off); off+=len(P[-1])
P,N,U,J,W,I=[np.concatenate(x).copy() for x in (P,N,U,J,W,I)]
# connected pieces (welded by position)
_,weld=np.unique(np.round(P,3),axis=0,return_inverse=True); weld=weld.ravel(); par=np.arange(weld.max()+1)
def find(a):
    while par[a]!=a: par[a]=par[par[a]]; a=par[a]
    return a
for t in I:
    a,b,c=(find(weld[k]) for k in t); par[b]=a; par[find(c)]=a
comp=np.array([find(w) for w in weld]); names=[x['name'] if 'name' in x else '' for x in j['nodes']]
im=Image.open(io.BytesIO(bn[j['bufferViews'][j['images'][0]['bufferView']].get('byteOffset',0):][:j['bufferViews'][j['images'][0]['bufferView']]['byteLength']])).convert('RGB'); tx=np.asarray(im).copy(); S=tx.shape[0]
for c in np.unique(comp):
    m=comp==c; print('piece',c,'verts',m.sum(),'y',P[m,1].min().round(1),P[m,1].max().round(1),'x',P[m,0].min().round(1),P[m,0].max().round(1),'z',P[m,2].min().round(1),P[m,2].max().round(1),'uv',U[m].min(0).round(2),U[m].max(0).round(2),'col',tx[(np.clip(U[m,1]%1,0,.999)*S).astype(int),(np.clip(U[m,0]%1,0,.999)*S).astype(int)].mean(0).round())
np.savez(out+'/raw.npz',P=P,N=N,U=U,J=J,W=W,I=I,comp=comp,weld=weld)
