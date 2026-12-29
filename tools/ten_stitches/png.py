import zlib,struct,numpy as np
def save(path,a):
    a=(np.clip(a,0,1)*255).astype('uint8') if a.dtype!=np.uint8 else a
    if a.ndim==2: a=np.stack([a]*3,-1)
    h,w,_=a.shape
    raw=b''.join(b'\0'+a[y].tobytes() for y in range(h))
    c=lambda t,d: struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
    open(path,'wb').write(b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+c(b'IDAT',zlib.compress(raw,6))+c(b'IEND',b''))
