"""Draw the first three transactions from rising-edge samples."""
from pathlib import Path
import csv

rows = list(csv.DictReader(Path("build/sample.csv").read_text().splitlines()))[:13]
out = ['<svg xmlns="http://www.w3.org/2000/svg" width="918" height="395" viewBox="0 0 918 395">',
       '<title>Sv32 two reads, translation hit and permission fault</title>',
       '<rect width="918" height="395" rx="14" fill="#10283e"/>']
def label(x, y, msg, color="#e7f1fa", size=15):
    out.append(f'<text x="{x}" y="{y}" font-family="monospace" font-size="{size}" fill="{color}">{msg}</text>')

label(20,33,"Sv32  /  RISING EDGE SAMPLES","#88e4d4",18)
for i, r in enumerate(rows):
    x = 143 + 58*i
    color = "#1f405c" if i<6 else "#145052" if i<9 else "#493344"
    out.append(f'<rect x="{x}" y="50" width="57" height="295" fill="{color}"/>')
for j, key in enumerate(rows[0]):
    y = 74 + 32*j
    label(16,y,key)
    for i, r in enumerate(rows):
        x = 143 + 58*i
        if key == "cycle":
            label(x+20,y,r[key])
        elif key in ("cause","hit"):
            label(x+20,y,str(int(r[key],16)) if r["resp_valid"]=="1" else "–")
        else:
            high = y-15
            low = y+1
            old = high if rows[max(i-1,0)][key]=="1" else low
            new = high if r[key]=="1" else low
            out.append(f'<path d="M{x} {old} V{new} h58" fill="none" stroke="#92e7d7" stroke-width="2"/>')
label(150,375,"Flush + two-level walk")
label(506,375,"TLB hit")
label(685,375,"Load page fault","#ffc1ac")
Path("build/wave.svg").write_text("\n".join(out+["</svg>"])+"\n")
