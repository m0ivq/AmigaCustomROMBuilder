"""Generate an original 68000 Kickstart coldstart/VBlank ROM probe."""
import struct
from pathlib import Path
p = bytearray()
labels = {}
rels = []
branches = []
def w(*xs): p.extend(struct.pack(">"+"H"*len(xs),*xs))
def l(*xs): p.extend(struct.pack(">"+"I"*len(xs),*xs))
def label(s): labels[s] = len(p)
def ptr(s):
    rels.append((len(p),s)); l(0)
def br(op,s):
    branches.append((len(p),s)); w(op)
def reg(value,addr):
    w(0x33fc,value); l(addr)       # move.w #value,abs.l

w(0x70ff,0x4e75)                     # not a standalone CLI command
label("resident")
w(0x4afc)
ptr("resident"); ptr("end")
p.extend(bytes([1,1,0,10]))          # coldstart, v1, NT_UNKNOWN, priority 10
ptr("name"); ptr("id"); ptr("init")
label("name"); p.extend(b"ExtendedROMProbe\0")
label("id"); p.extend(b"ExtendedROMProbe 1.0 (VBlank diagnostic)\r\n\0")
if len(p)%2: p.append(0)

label("init")
w(0x701a)                            # moveq #26,d0
w(0x223c); l(0x00010001)             # MEMF_PUBLIC | MEMF_CLEAR
w(0x4eae,0xff3a)                     # jsr AllocMem(a6)
w(0x4a80)                            # tst.l d0
br(0x6700,"return")
w(0x2240)                            # movea.l d0,a1
w(0x137c,2,8)                       # interrupt node type
w(0x237c); ptr("name"); w(10)         # Node.ln_Name
w(0x41e9,22)                        # lea 22(a1),a0
w(0x2348,14)                        # move.l a0,14(a1) is_Data
w(0x30bc,600)                       # move.w #600,(a0)
w(0x237c); ptr("vblank"); w(18)       # is_Code
w(0x7005,0x4eae,0xff58)              # AddIntServer(INTB_VERTB, a1)
label("return")
w(0x7000,0x4e75)                     # return NULL; NT_UNKNOWN, no library

label("vblank")
w(0x5351)                            # subq.w #1,(a1)
br(0x6700,"trigger")
w(0x7000,0x4e75)                     # continue other VBL servers (Z set)
label("trigger")
reg(0x7fff,0xdff09a)                 # disable custom interrupts
reg(0x7fff,0xdff096)                 # disable DMA, incl copper & bitplanes
reg(0x0200,0xdff100)                 # zero bitplanes, color output
reg(0x0000,0xdff106)                 # AGA bank zero, border not blanked
label("stripe")
w(0x3039); l(0xdff006)               # move.w VHPOSR,d0
w(0x0800,0x000c)                     # btst #12,d0   (vertical bit 4)
br(0x6700,"cyan")
reg(0x0f0f,0xdff180)                 # magenta
br(0x6000,"stripe")
label("cyan")
reg(0x00ff,0xdff180)                 # cyan
br(0x6000,"stripe")
while len(p)%4: p.append(0)
label("end")
for at,s in rels: struct.pack_into(">I",p,at,labels[s])
for at,s in branches:
    d = labels[s] - (at+2)
    assert -128 <= d <=127 and d not in (0,-1)
    p[at+1] = d&255

def longs(*nums): return struct.pack(">"+"I"*len(nums),*nums)
n = len(p)//4
blob = longs(0x3f3,0,1,0,0,n,0x3e9,n)+p+longs(0x3ec,len(rels),0,*(o for o,s in rels),0,0x3f2)
out = Path(__file__).resolve().with_name("ExtendedROMProbe.hunk")
out.write_bytes(blob)
# Independent structure checks at a sample mapped extended-bank address.
assert struct.unpack_from(">8I",blob)==(0x3f3,0,1,0,0,n,0x3e9,n)
b=bytearray(blob[32:32+n*4]); cursor=32+n*4
magic,count,target=struct.unpack_from(">3I",blob,cursor)
assert (magic,count,target)==(0x3ec,7,0)
base=0xe00100
for off in struct.unpack_from(">"+str(count)+"I",blob,cursor+12):
    val=struct.unpack_from(">I",b,off)[0]
    assert val<=len(b) and off%2==0
    struct.pack_into(">I",b,off,base+val)
assert struct.unpack_from(">HII",b,4)==(0x4afc,base+4,base+len(b))
assert struct.unpack_from(">I",b,26)[0]==base+labels["init"]
assert blob[-8:]==longs(0,0x3f2)
print(out, len(blob), "bytes; resident",len(p),"bytes")
print(labels, rels)
