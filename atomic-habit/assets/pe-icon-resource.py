"""Build a PE/COFF resource object for a local multi-resolution .ico."""
import struct as S, pathlib, sys
P=lambda fmt,*args:S.pack('<'+fmt,*args)
ico=pathlib.Path(sys.argv[1]).read_bytes()
_,kind,count=S.unpack_from('<3H',ico); assert kind==1 and count>=1
entries=[]; group=P('3H',0,1,count)
for i in range(count):
 w,h,c,z,planes,bits,size,offset=S.unpack_from('<4B2H2I',ico,6+i*16)
 raw=ico[offset:offset+size]; assert len(raw)==size
 entries.append((i+1,raw));group+=P('4B2HIH',w,h,c,z,planes,bits,size,i+1)
tree={3:{i:{1033:data} for i,data in entries},14:{1:{1033:group}}}
s1=bytearray();s2=bytearray();relocs=[];symbols=[]
def reserve(n): off=len(s1);s1.extend(b'\0'*n);return off
def node(t):
 keys=sorted(t);off=reserve(16+8*len(keys));s1[off:off+16]=P('IIHHHH',0,0,0,0,0,len(keys))
 for i,k in enumerate(keys):
  child=t[k]
  if isinstance(child,dict): v=0x80000000|node(child)
  else:
   v=reserve(16);pos=len(s2);s2.extend(child);s2.extend(b'\0'*((-len(s2))%4));s1[v:v+16]=P('4I',0,len(child),0,0);relocs.append((v,pos))
  s1[off+16+i*8:off+24+i*8]=P('2I',k,v)
 return off
assert node(tree)==0
while len(s1)%4:s1.append(0)
# Two section symbols with auxiliary entries, then relocation target symbols.
def sym(name,value,sec,aux=0):return name.encode().ljust(8,b'\0')+P('IhHBB',value,sec,0,3,aux)
def aux(size,nrel):return P('IHHIhBBH',size,nrel,0,0,0,0,0,0)
syms=sym('.rsrc$01',0,1,1)+aux(len(s1),len(relocs))+sym('.rsrc$02',0,2,1)+aux(len(s2),0)
rdata=b''
for i,(offset,dataoff) in enumerate(relocs):
 syms+=sym('$R%06d'%i,dataoff,2);rdata+=P('IIH',offset,4+i,3)
base=20+2*40;off1=base;roff=off1+len(s1);off2=(roff+len(rdata)+3)&~3;symoff=off2+len(s2)
head=P('HHIIIHH',0x8664,2,0,symoff,4+len(relocs),0,0)
def section(name,size,off,rel,nrel):
 return name.encode().ljust(8,b'\0')+P('IIIIIIHHI',0,0,size,off,rel,0,nrel,0,0x40300040)
out=head+section('.rsrc$01',len(s1),off1,roff,len(relocs))+section('.rsrc$02',len(s2),off2,0,0)+s1+rdata+b'\0'*(off2-roff-len(rdata))+s2+syms+P('I',4)
pathlib.Path(sys.argv[2]).write_bytes(out)
