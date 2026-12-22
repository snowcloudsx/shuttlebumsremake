# raw.npz -> bunny.npz + tex.jpg (see edit.py)
import sys
import numpy as np
from PIL import Image
o=sys.argv[1]; z=np.load(o+'/raw.npz'); P,N,U,J,W,I,comp,weld=[z[k].copy() for k in ('P','N','U','J','W','I','comp','weld')]
TEE,THONG,BODY,HEAD=3000,7737,7622,3114; HEM=87.5; AX=-1.5
J[J==37]=4; J[J==57]=4                       # no bones of their own for the chest: it's part of the chest
raw=P.copy()
# the front of the tee: softer folds (they came to two points)
tf=np.unique(I[comp[I[:,0]]==TEE]); nb={}
for t in I[comp[I[:,0]]==TEE]:
    for a in t: nb.setdefault(weld[a],set()).update(weld[t])
wp={weld[i]:P[i].copy() for i in tf}; soft={w:np.clip((p[2]-6)/5,0,1)*np.clip((p[1]-98.5)/3,0,1)*np.clip((113-p[1])/3,0,1) for w,p in wp.items()}
ar={w:1e-6 for w in wp}
for t in I[comp[I[:,0]]==TEE]:
    q=np.linalg.norm(np.cross(P[t[1]]-P[t[0]],P[t[2]]-P[t[0]]))/6
    for a in t: ar[weld[a]]+=q
ks=[w for w in wp if wp[w][2]>2]; X=np.array([wp[w] for w in ks]); A=np.array([ar[w] for w in ks])     # (evened out over 4 cm, by area: the mesh is dense at the points)
for w in list(wp):
    if soft[w]>0:
        g=A*np.exp(-((X[:,:2]-wp[w][:2])**2).sum(1)/(2*3.6**2)); wp[w]=np.array([wp[w][0],wp[w][1],wp[w][2]*(1-soft[w])+(g*X[:,2]).sum()/g.sum()*soft[w]])
wn={w:np.zeros(3) for w in wp}
for t in I[comp[I[:,0]]==TEE]:
    g=np.cross(wp[weld[t[1]]]-wp[weld[t[0]]],wp[weld[t[2]]]-wp[weld[t[0]]])
    for a in t: wn[weld[a]]+=g
for i in tf:
    w=weld[i]; k=soft[w]; P[i]=wp[w]; v=N[i]*(1-k)+wn[w]/max(np.linalg.norm(wn[w]),1e-9)*k; N[i]=v/np.linalg.norm(v)
# the tee's lower edge
T=I[comp[I[:,0]]==TEE]; e={}
for t in T:
    for a,b in ((0,1),(1,2),(2,0)):
        k=(weld[t[a]],weld[t[b]]); e[k]=(t[a],t[b])
bd={k[0]:(k[1],v) for k,v in e.items() if (k[1],k[0]) not in e}; loops=[]; seen=set()
for s in bd:
    if s in seen: continue
    L=[]; c=s
    while c not in seen and c in bd: seen.add(c); L.append(bd[c][1][0]); c=bd[c][0]
    loops.append(L)
for L in loops: print('edge',len(L),'mean',P[L].mean(0).round(1),'y',P[L,1].min().round(1),P[L,1].max().round(1))
hem=min(loops,key=lambda L:P[L,1].mean()+abs(P[L,0].mean())*5); k0=int(np.argmin(P[hem,2])); hem=hem[k0:]+hem[:k0]; hem=hem+hem[:1]; H=P[hem]
sh=np.unique(I[comp[I[:,0]]==4572]); P[sh]+=N[sh]*.35        # (the shorts: the body came through them at the side)
th=np.arctan2(H[:,0],H[:,2]-AX); rh=np.hypot(H[:,0],H[:,2]-AX)
bm=(comp==BODY)&(P[:,1]>80)&(P[:,1]<112)&(np.abs(P[:,0])<16)&(np.isin(J[np.arange(len(J)),W.argmax(1)],[1,2,3,4])); B=P[bm]; bt=np.arctan2(B[:,0],B[:,2]-AX); br=np.hypot(B[:,0],B[:,2]-AX)
def rb(t,y):                                  # how far out the body is there
    d=((np.angle(np.exp(1j*(bt-t))))*12)**2+(B[:,1]-y)**2; k=np.argsort(d)[:5]; w=1/(d[k]+.05); return (br[k]*w).sum()/w.sum()
R=6; nv=[P,];nn=[N];nu=[U];nj=[J];nw=[W]; base=len(P); m=len(hem); bi=np.where(bm)[0]; rings=[]
prof=np.zeros((R+1,m))
for k in range(R+1):
    f=k/R
    for i in range(m):
        y=H[i,1]+(HEM-H[i,1])*f; end=rb(th[i],HEM)+1.1; r=rh[i]+(end-rh[i])*(f**1.25); prof[k,i]=max(r,rb(th[i],y)+.8) if k else rh[i]
for k in range(1,R+1):                       # (even round the body, no dents)
    q=prof[k]; prof[k]=np.maximum((np.concatenate([q[-2:-1],q[:-1]])+q*2+np.concatenate([q[1:],q[1:2]]))/4,[rb(th[i],H[i,1]+(HEM-H[i,1])*k/R)+.6 for i in range(m)])
for k in range(R+2):
    kk=min(k,R); f=kk/R; y=H[:,1]+(HEM-H[:,1])*f; r=prof[kk]-(0.9 if k>R else 0); y=y+(.3 if k>R else 0)
    q=np.stack([np.sin(th)*r,y,np.cos(th)*r+AX],1)
    if k==0: q=H.copy()
    jj=np.zeros((m,4),int); ww=np.zeros((m,4),np.float32)
    for i in range(m):
        near=bi[np.argmin(((P[bi]-q[i])**2).sum(1))]; acc={}
        for a,b in zip(J[hem[i]],W[hem[i]]): acc[a]=acc.get(a,0)+b*(1-f)
        for a,b in zip(J[near],W[near]): acc[a]=acc.get(a,0)+b*f
        s=sorted(acc.items(),key=lambda x:-x[1])[:4]; t=sum(x[1] for x in s)
        for c,(a,b) in enumerate(s): jj[i,c]=a; ww[i,c]=b/t
    ang=np.unwrap(th); a01=(ang-ang[0])/(ang[-1]-ang[0]); c=np.stack([(778+129*a01)/1024,np.full(m,(958+56*min(k/R,1.0))/1024)],1)
    nv.append(q);nn.append(np.zeros((m,3)));nu.append(c);nj.append(jj);nw.append(ww); rings.append(np.arange(m)+base+k*m)
P,N,U,J,W=[np.concatenate(x) for x in (nv,nn,nu,nj,nw)]; F=[]
for k in range(R+1):
    a,b=rings[k],rings[k+1]
    for i in range(m-1):
        i2=i+1; F+=[[a[i2],a[i],b[i]],[a[i2],b[i],b[i2]]]
F=np.array(F); fn=np.cross(P[F[:,1]]-P[F[:,0]],P[F[:,2]]-P[F[:,0]]); out=(fn*(P[F].mean(1)-[0,95,AX])).sum(1)
print('faces out',(out>0).mean())
if (out>0).mean()<.5: F=F[:,[0,2,1]]; fn=-fn
nn=np.zeros_like(P)
for k in range(3): np.add.at(nn,F[:,k],fn)
nn/=np.maximum(np.linalg.norm(nn,axis=1,keepdims=True),1e-9); N[base:]=nn[base:]
for k in range(R+2): N[rings[k][0]]=N[rings[k][-1]]=(N[rings[k][0]]+N[rings[k][-1]])/2
rad=np.stack([np.sin(th),np.zeros(m),np.cos(th)],1)
tv=np.where((comp[:base]==TEE)&(P[:base,1]<102.5))[0]                # the old edge rolled under: turned out, so there's no line
for i in tv:
    k=np.argmin(((H-P[i])**2).sum(1)); g=np.clip((102.5-P[i,1])/3.5,0,1); q=N[rings[0][k]]*.5+rad[k]*.5; v=N[i]*(1-g)+q*g; N[i]=v/np.linalg.norm(v)
N[rings[0]]=N[hem]; r1=rings[1]; N[r1]=N[r1]*.6+N[hem]*.4
N[base:]/=np.maximum(np.linalg.norm(N[base:],axis=1,keepdims=True),1e-9)
np.savez(o+'/hem.npz',uv=U[hem],a=np.unwrap(th))
comp=np.concatenate([comp,np.full(len(P)-base,TEE)])
# off: the strap, and the body where the tee covers it
tee=P[(comp==TEE)]; tt=np.arctan2(tee[:,0],tee[:,2]-AX); tr=np.hypot(tee[:,0],tee[:,2]-AX); hid=np.zeros(len(P),bool)
for i in np.where((comp==BODY)&(P[:,1]>HEM+1.6)&(P[:,1]<113.5)&(np.abs(P[:,0])<15))[0]:
    if not np.isin(J[i,W[i].argmax()],[1,2,3,4,18,38]): continue
    t=np.arctan2(P[i,0],P[i,2]-AX); d=(np.angle(np.exp(1j*(tt-t)))*12)**2+(tee[:,1]-P[i,1])**2; k=np.argsort(d)[:3]
    hid[i]=P[i,2]>-2 or d[k[0]]<9 and np.hypot(P[i,0],P[i,2]-AX)<tr[k].max()+1.5
under=(comp[I[:,0]]==BODY)&(P[I].mean(1)[:,2]>-2)&(P[I].min(1)[:,1]>HEM+1.0)&(P[I].mean(1)[:,1]<112.5)&(np.abs(P[I].mean(1)[:,0])<17)&np.isin(J[I[:,0],W[I[:,0]].argmax(1)],[1,2,3,4,18,38])
keep=(comp[I[:,0]]!=THONG)&~hid[I].all(1)&~under; print('tris',len(I),'off',(~keep).sum(),'on',len(F)); I=np.concatenate([I[keep],F])
# the texture: nothing painted on the body that the clothes used to cover
im=Image.open(sys.argv[2]).convert('RGB') if len(sys.argv)>2 else None
# the shorts: evened out behind, and their legs longer (the riding pose pulls them up)
SH=4572; sv=np.unique(I[comp[I[:,0]]==SH]); ar={}
for t in I[comp[I[:,0]]==SH]:
    q=np.linalg.norm(np.cross(P[t[1]]-P[t[0]],P[t[2]]-P[t[0]]))/6
    for a in t: ar[a]=ar.get(a,1e-6)+q
bk=np.array([i for i in sv if P[i,2]<-1]); A=np.array([ar[i] for i in bk]); X=P[bk].copy(); newz={}
for i in bk:
    g=A*np.exp(-((X[:,:2]-P[i,:2])**2).sum(1)/(2*3.4**2)); m1=(g*X[:,2]).sum()/g.sum(); k=np.clip((-4-P[i,2])/4,0,1)*np.clip((7.5-abs(P[i,0]))/3,0,1); newz[i]=P[i,2]+min(m1-1.2-P[i,2],0)*k
for i,v in newz.items(): P[i,2]=v
wn={}
for t in I[comp[I[:,0]]==SH]:
    g=np.cross(P[t[1]]-P[t[0]],P[t[2]]-P[t[0]])
    for a in t: wn[tuple(np.round(P[a],2))]=wn.get(tuple(np.round(P[a],2)),0)+g
for i in sv:
    v=wn[tuple(np.round(P[i],2))]; N[i]=v/max(np.linalg.norm(v),1e-9)
w2={i:tuple(np.round(P[i],2)) for i in sv}; e={}
for t in I[comp[I[:,0]]==SH]:
    for a,b in ((0,1),(1,2),(2,0)): e[(w2[t[a]],w2[t[b]])]=(t[a],t[b])
bd={k[0]:(k[1],v) for k,v in e.items() if (k[1],k[0]) not in e}; legs=[]; seen=set()
for s0 in bd:
    L=[]; c=s0
    while c not in seen and c in bd: seen.add(c); L.append(bd[c][1][0]); c=bd[c][0]
    if len(L)>5: print('shorts edge',len(L),P[L].mean(0).round(1),P[L,1].min().round(1),P[L,1].max().round(1)); legs.append(L)
legs=[L for L in legs if abs(P[L,0].mean())>3]; assert len(legs)==2,len(legs)
LOW=50.5; hipb={-1:59,1:63}; add=[]
for L in legs:
    sd=1 if P[L,0].mean()>0 else -1; L=L+L[:1]; H=P[L]; m=len(L); cx,cz=sd*10.2,-.6; th=np.arctan2(H[:,0]-cx,H[:,2]-cz); ang=np.unwrap(th); base=len(P); R=7
    bi=np.where((comp==BODY)&(P[:,1]>LOW-5)&(P[:,1]<84)&(P[:,0]*sd>-.5)&(np.abs(P[:,0])<24))[0]; B=P[bi]; bt=np.arctan2(B[:,0]-cx,B[:,2]-cz); br=np.hypot(B[:,0]-cx,B[:,2]-cz)
    def rl(t,y):
        d=((np.angle(np.exp(1j*(bt-t))))*11)**2+((B[:,1]-y))**2; k=np.argsort(d)[:4]; w=1/(d[k]+.05); return max((br[k]*w).sum()/w.sum(),br[k[0]])
    rh=np.hypot(H[:,0]-cx,H[:,2]-cz); pr=np.zeros((R+1,m))
    for k in range(R+1):
        for i in range(m): pr[k,i]=rh[i] if k==0 else max(rl(th[i],H[i,1]+(LOW-H[i,1])*k/R)+1.0+1.1*k/R,(rh[i]*(1-k/R)))
    for k in range(1,R+1):
        q=pr[k]; q2=(np.concatenate([q[-2:-1],q[:-1]])+q*2+np.concatenate([q[1:],q[1:2]]))/4; pr[k]=np.maximum(q2,q-.35)
    rg=[]
    for k in range(R+2):
        kk=min(k,R); f=kk/R; r=pr[kk]-(.8 if k>R else 0); q=np.stack([cx+np.sin(th)*r,H[:,1]+(LOW-H[:,1])*f+(.3 if k>R else 0),cz+np.cos(th)*r],1)
        if k==0: q=H.copy()
        q[:,0]=np.where(q[:,0]*sd<.15,.15*sd,q[:,0]) if k else q[:,0]
        jj=np.zeros((m,4),int); ww=np.zeros((m,4),np.float32)
        for i in range(m):
            n1=bi[np.argmin(((B-q[i])**2).sum(1))]; acc={}
            for a,b in zip(J[L[i]],W[L[i]]): acc[a]=acc.get(a,0)+b*(1-f)
            for a,b in zip(J[n1],W[n1]): acc[a]=acc.get(a,0)+b*f
            s4=sorted(acc.items(),key=lambda x:-x[1])[:4]; tt=sum(x[1] for x in s4)
            for c,(a,b) in enumerate(s4): jj[i,c]=a; ww[i,c]=b/tt
        a01=(ang-ang[0])/(ang[-1]-ang[0]); uv=np.stack([(778+129*(.42+.16*np.abs(2*a01-1)))/1024,np.full(m,(985+29*min(k/R,1.0))/1024)],1)
        rg.append(np.arange(m)+len(P)); P=np.concatenate([P,q]); N=np.concatenate([N,np.zeros((m,3))]); U=np.concatenate([U,uv]); J=np.concatenate([J,jj]); W=np.concatenate([W,ww]); comp=np.concatenate([comp,np.full(m,SH)])
    F=np.array([x for k in range(R+1) for i in range(m-1) for x in ([rg[k][i+1],rg[k][i],rg[k+1][i]],[rg[k][i+1],rg[k+1][i],rg[k+1][i+1]])]); fn=np.cross(P[F[:,1]]-P[F[:,0]],P[F[:,2]]-P[F[:,0]]); c=P[F].mean(1)
    if ((fn*(c-np.stack([np.full(len(c),cx),c[:,1],np.full(len(c),cz)],1))).sum(1)>0).mean()<.5: F=F[:,[0,2,1]]; fn=-fn
    for k in range(3): np.add.at(N,F[:,k],fn)
    for g in rg: N[g[0]]=N[g[-1]]=(N[g[0]]+N[g[-1]])/2
    N[base:]/=np.maximum(np.linalg.norm(N[base:],axis=1,keepdims=True),1e-9)
    e0=N[L]*.4+N[rg[1]]*.6; e0/=np.linalg.norm(e0,axis=1,keepdims=True); N[L]=e0; N[rg[0]]=e0; I=np.concatenate([I,F])
gone=(comp[I[:,0]]==BODY)&(P[I][:,:,1].max(1)<75.8)&(P[I][:,:,1].min(1)>LOW+1.0)&(np.abs(P[I][:,:,0]).max(1)<25); print('under the shorts, off',gone.sum()); I=I[~gone]
used=np.unique(I); mp=np.full(len(P),-1); mp[used]=np.arange(len(used)); P,N,U,J,W,comp=[x[used] for x in (P,N,U,J,W,comp)]; I=mp[I]
c=P[I].mean(1); left=(comp[I[:,0]]==BODY)&(c[:,2]>1)&(c[:,1]>HEM+4.5)&(c[:,1]<112)&(np.abs(c[:,0])<14); assert left.sum()==0,('body left under the tee',left.sum())
np.savez(o+'/bunny.npz',P=P,N=N,U=U,J=J,W=W,I=I,comp=comp); print('verts',len(P),'tris',len(I))
