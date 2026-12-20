"""Generate transactions, page memory responses and independent Sv32 expectations."""
from random import Random
from pathlib import Path
import sys

capacity = int(sys.argv[1])
vectors = []
cache = []
ROOT = 0x300001
TABLE = 0x20000f
VA = 0x408035a0
PTR = TABLE * 1024 + 1
RW = 0x345678 * 1024 + 0xc7
BIG = 0xabc000 * 1024 + 0xcb

def run(v=VA, root=PTR, child=RW, op=1, mode=1, asid=1, su=0, mx=0,
        bare=False, error=0, flush=False):
    if flush:
        cache.clear()
    satp = (not bare) * 2**31 + asid * 2**22 + ROOT
    reads = []
    fault = (12,13,15)[op]
    pa = cause = hit = 0
    if bare or mode == 3:
        pa = v
    else:
        for tag, owner, size, p in cache:
            if tag == v // size and owner in (asid, None):
                hit = 1
                break
        else:
            glob = False
            table = ROOT
            for depth, p in enumerate((root, child), 1):
                size = 2**(32-10*depth)
                reads.append((table*4096 + (v//size % 1024)*4, p))
                if error == depth:
                    cause = (1,5,7)[op]
                    break
                glob |= bool(p & 32)
                if not p & 1 or (p & 6) == 4:
                    cause = fault
                    break
                if p & 10:
                    if (p//1024 * 4096) % size:
                        cause = fault
                    break
                if depth == 2 or p & 0xd0:
                    cause = fault
                    break
                table = p//1024
        if not cause:
            user = bool(p & 16)
            permitted = (bool(p & 8), bool(p & 2 or (mx and p & 8)), bool(p & 4 and p & 128))[op]
            if mode == 0:
                permitted &= user
            elif user:
                permitted &= bool(su and op != 0)
            if permitted and p & 64:
                pa = p//1024 * 4096 + v%size
                if not hit:
                    cache.append((v//size,None if glob else asid,size,p))
                    if len(cache)>capacity:
                        cache.pop(0)
            else:
                cause = fault
    assert error <= len(reads)
    values = [int(flush),v,satp,op,mode,su,mx,len(reads),error]
    for address, word in reads + [(0,0)]*(2-len(reads)):
        values.extend((address,word))
    vectors.append(values+[hit,pa,cause])

# Directed hit, privilege recheck, ASID switch, stale mapping and invalidation.
run(flush=True)
run(v=VA+4)
run(mode=0)
run(asid=2, child=RW-1024)
run(asid=2, child=RW-2048)
run(asid=2, child=RW-2048, flush=True)
run(root=BIG, op=0, flush=True)
run(v=VA+0x200000, root=BIG)
run(root=BIG+1024, flush=True)
run(root=PTR|32, flush=True)
run(asid=511)
run(child=RW|32, flush=True)
run(asid=0)
run(child=0x59, op=0, mode=0, flush=True)
run(op=1, mode=0)
run(op=1, mode=0, mx=1)
run(op=0, su=1)
run(op=1, su=1, mx=1)
run(child=RW & ~128, flush=True)
run(op=2)
run(bare=True)
run(mode=3)
for op in range(3):
    for err in (1,2):
        run(op=op, error=err, flush=True)
    for p in (0,5,PTR|16,PTR|64,PTR|128):
        run(root=p, op=op, flush=True)
    for p in (0,1,5, RW & ~64, RW & ~128):
        run(child=p, op=op, flush=True)
for i in range(capacity+1):
    run(v=VA+4096*i, child=RW+1024*i, flush=i==0)
run()
# Every low PTE byte at both levels and for each access type.
for op in range(3):
    for flags in range(256):
        run(root=(BIG & ~255)|flags, op=op, flush=True)
        run(child=(RW & ~255)|flags, op=op, flush=True)
for seed in (17, 739, 2027, 65537):
    r = Random(seed)
    for _ in range(512):
        v = r.getrandbits(32)
        p = r.getrandbits(22)*1024 + r.choice([0xc7,0xdb,0x49,0x53,0xff,r.randrange(256)])
        big = r.randrange(2)
        args = dict(v=v, root=p & ~0xffc00 if big else PTR, child=p,
                    op=r.randrange(3), mode=r.randrange(2), su=r.randrange(2),
                    mx=r.randrange(2), asid=r.randrange(512))
        run(**args, flush=True)
        args.update(op=r.randrange(3), mode=r.randrange(2), v=v^0x777)
        run(**args)
# Fixed eight-page working set. The end of each trace reuses the same pages.
for i in range(256):
    index = i % 8
    run(v=VA+4096*index, child=RW+1024*index, flush=i==0)
Path('build/vectors.txt').write_text(''.join(' '.join(f'{x:x}' for x in row)+'\n' for row in vectors))
