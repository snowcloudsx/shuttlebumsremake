# bunny.npz -> bunny.bin: turned to face -z, in metres, on the game's own bones (rider_bunny.gd)
import json,struct,sys
import numpy as np
o,src=sys.argv[1:3]; K=0.0115
d=open(src,'rb').read(); n=struct.unpack('<I',d[12:16])[0]; j=json.loads(d[20:20+n]); bn=d[28+n:]; s=j['skins'][0]; a=j['accessors'][s['inverseBindMatrices']]; v=j['bufferViews'][a['bufferView']]
ib=np.frombuffer(bn,np.float32,a['count']*16,v.get('byteOffset',0)+a.get('byteOffset',0)).reshape(-1,4,4).transpose(0,2,1)
C=np.array([-K,K,-K]); jp=np.array([np.linalg.inv(m)[:3,3] for m in ib])*C; jn=[j['nodes'][x]['name'] for x in s['joints']]
import re
nm=[re.sub(r'_\d+$','',x) for x in jn]; at={x:jp[k] for k,x in enumerate(nm)}
def unit(x): return x/np.linalg.norm(x)
def frame(y,x):                               # columns x, y, z
    y=unit(y); x=unit(x-y*np.dot(x,y)); return np.stack([x,y,np.cross(x,y)],1)
B=[]; idx={}                                 # [name, parent, frame, origin]
def bone(name,par,b,p,*src):
    idx.update({q:len(B) for q in src}); B.append((name,-1 if par is None else [x[0] for x in B].index(par),b,p))
E=np.eye(3)
for q,w in (('pelvis','Root_M'),('spine1','Spine1_M'),('spine2','Spine2_M'),('chest','Chest_M'),('neck','Neck_M'),('head','Head_M')): bone(q,None,E,at[w],w)
idx['_rootJoint']=0; idx['FaceJoint_M']=idx['EyeJoint_R']=idx['EyeJoint_L']=5; idx['Breast_R']=idx['Breast_L']=3
def twist(b,ang): c,si=np.cos(ang),np.sin(ang); return b@np.array([[c,0,si],[0,1,0],[-si,0,c]])
for S,l in (('L','l'),('R','r')):
    sh,el,wr=at['Shoulder_'+S],at['Elbow_'+S],at['Wrist_'+S]; mid,ind,pin=(at[f+'Finger1_'+S] for f in ('Middle','Index','Pinky')); X=np.array([1.,0,0])
    bone('scap_'+l,None,frame(sh-at['Scapula_'+S],np.array([0,0,1.])),at['Scapula_'+S],'Scapula_'+S)
    ua=frame(el-sh,X); fa=frame(wr-el,X); across=(pin-ind) if S=='R' else (ind-pin); ha=frame(mid-wr,across)
    q=fa.T@ha; tw=np.arctan2(q[0,2]-q[2,0],q[0,0]+q[2,2]); print(l,'hand is turned',np.degrees(tw).round(1),'from the forearm')
    bone('ua_'+l,None,ua,sh,'Shoulder_'+S); bone('fa_'+l,None,twist(fa,tw*.5),el,'Elbow_'+S); bone('hand_'+l,None,ha,wr,'Wrist_'+S)
    hp,kn,an,to=(at[f+'_'+S] for f in ('Hip','Knee','Ankle','Toes'))
    bone('th_'+l,None,frame(kn-hp,-X),hp,'Hip_'+S); bone('sh_'+l,None,frame(an-kn,-X),kn,'Knee_'+S); bone('foot_'+l,None,E,an,'Ankle_'+S); bone('toes_'+l,'foot_'+l,E,to,'Toes_'+S)
    for f in ('Thumb','Index','Middle','Ring','Pinky'):
        p=[at['%sFinger%d_%s'%(f,k,S)] for k in (1,2,3)]; par='hand_'+l
        for k in range(3): dr=p[k+1]-p[k] if k<2 else p[2]-p[1]; q='%s%d_%s'%(f.lower(),k+1,l); bone(q,par,frame(dr,ha[:,0]),p[k],'%sFinger%d_%s'%(f,k+1,S)); par=q
    p=[at['Ear%d_%s'%(k,S)] for k in (1,2,3,4)]; par='head'
    for k in range(4): dr=p[k+1]-p[k] if k<3 else p[3]-p[2]; q='ear%d_%s'%(k+1,l); bone(q,par,frame(dr,X),p[k],'Ear%d_%s'%(k+1,S)); par=q
bone('tail','pelvis',frame(np.array([0,.45,.89]),X),at['Tail1_M'],'Tail1_M')
z=np.load(o+'/bunny.npz'); P,N,U,J,W,I,comp=[z[k] for k in ('P','N','U','J','W','I','comp')]; P=P*C; N=N*np.array([-1,1,-1]); mp=np.array([idx[x] for x in nm]); J2=mp[J]
# two weights on one bone now: added up
for i in range(len(J2)):
    u,inv=np.unique(J2[i],return_inverse=True)
    if len(u)<4: w=np.zeros(4); g=np.zeros(4,int); np.add.at(w,inv,W[i]); g[:len(u)]=u; J2[i]=g; W[i]=w
W=W/W.sum(1,keepdims=True); hb=[k for k,b in enumerate(B) if b[0]=='head' or b[0].startswith('ear')]; onh=(np.isin(J2,hb)*W).sum(1)>.5; th=onh[I].all(1)
print('head tris',th.sum(),'rest',(~th).sum(),'size',P.min(0).round(3),P.max(0).round(3))
hdr={'bones':[[b[0],b[1],[float(x) for x in b[2].T.ravel()]+[float(x) for x in b[3]]] for b in B],'surf':[]}; blob=b''
for m in (~th,th):
    t=I[m][:,[0,2,1]]; u=np.unique(t); r=np.zeros(len(P),int); r[u]=np.arange(len(u)); hdr['surf'].append([len(u),t.size]); blob+=P[u].astype('<f4').tobytes()+N[u].astype('<f4').tobytes()+U[u].astype('<f4').tobytes()+J2[u].astype('<i4').tobytes()+W[u].astype('<f4').tobytes()+r[t].astype('<i4').tobytes()
h=json.dumps(hdr).encode(); open(o+'/bunny.bin','wb').write(struct.pack('<I',len(h))+h+blob); print('bones',len(B))
