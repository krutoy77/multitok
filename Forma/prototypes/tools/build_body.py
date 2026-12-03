"""Збирає з базової моделі MakeHuman (CC0) і морфів компактний body.json для Three.js.

Використання: python3 -I build_body.py <base.obj> <targets_dir> <out.json>
"""
import base64
import json
import os
import struct
import sys

base_path, targets_dir, out_path = sys.argv[1], sys.argv[2], sys.argv[3]

verts = []
body_faces = []
group = None
with open(base_path) as fh:
    for line in fh:
        if line.startswith('v '):
            _, x, y, z = line.split()[:4]
            verts.append((float(x), float(y), float(z)))
        elif line.startswith('g '):
            group = line.split()[1]
        elif line.startswith('f ') and group == 'body':
            idx = [int(p.split('/')[0]) - 1 for p in line.split()[1:]]
            body_faces.append(idx)

used = sorted({i for f in body_faces for i in f})
remap = {old: new for new, old in enumerate(used)}
tris = []
for f in body_faces:
    f = [remap[i] for i in f]
    tris.append((f[0], f[1], f[2]))
    if len(f) == 4:
        tris.append((f[0], f[2], f[3]))

# одиниці MakeHuman — дециметри; переводимо в метри, стопи на y = 0, центр по x/z
pos = [verts[i] for i in used]
min_y = min(p[1] for p in pos)
cx = sum(p[0] for p in pos) / len(pos)
cz = sum(p[2] for p in pos) / len(pos)
pos = [((x - cx) * 0.1, (y - min_y) * 0.1, (z - cz) * 0.1) for x, y, z in pos]
height = max(p[1] for p in pos)

def b64(fmt, values):
    return base64.b64encode(struct.pack('<%d%s' % (len(values), fmt), *values)).decode()

SCALE = 1e-5  # метрів на одиницю int16
targets = {}
for name in sorted(os.listdir(targets_dir)):
    if not name.endswith('.target'):
        continue
    ids, deltas = [], []
    with open(os.path.join(targets_dir, name)) as fh:
        for line in fh:
            if line.startswith('#') or not line.strip():
                continue
            parts = line.split()
            old = int(parts[0])
            if old not in remap:
                continue
            ids.append(remap[old])
            for v in parts[1:4]:
                q = round(float(v) * 0.1 / SCALE)
                deltas.append(max(-32767, min(32767, q)))
    if ids:
        targets[name[:-7]] = {'i': b64('H', ids), 'd': b64('h', deltas)}

out = {
    'license': 'Base mesh and targets: MakeHuman (makehumancommunity.org), CC0 1.0',
    'count': len(pos),
    'height': round(height, 4),
    'scale': SCALE,
    'pos': b64('f', [c for p in pos for c in p]),
    'idx': b64('H', [i for t in tris for i in t]),
    'targets': targets,
}
with open(out_path, 'w') as fh:
    json.dump(out, fh, separators=(',', ':'))
print('vertices', len(pos), 'triangles', len(tris), 'height m', round(height, 3), 'targets', len(targets),
      'size MB', round(os.path.getsize(out_path) / 1e6, 2))
xs = [p[0] for p in pos]
zs = [p[2] for p in pos]
print('x range', round(min(xs), 3), round(max(xs), 3), 'z range', round(min(zs), 3), round(max(zs), 3))

# ---------- Розмітка: зони м'язів, волосся, шорти, рельєф пресу, очі ----------
import math
N = len(pos)
nrm = [[0.0, 0.0, 0.0] for _ in range(N)]
for a, b, c in tris:
    ax, ay, az = pos[a]; bx, by, bz = pos[b]; cx_, cy_, cz_ = pos[c]
    ux, uy, uz = bx - ax, by - ay, bz - az
    vx, vy, vz = cx_ - ax, cy_ - ay, cz_ - az
    nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
    for i in (a, b, c):
        nrm[i][0] += nx; nrm[i][1] += ny; nrm[i][2] += nz
for n_ in nrm:
    l = math.sqrt(n_[0] ** 2 + n_[1] ** 2 + n_[2] ** 2) or 1
    n_[0] /= l; n_[1] /= l; n_[2] /= l
# нормалі мають дивитися назовні (перевірка на грудях)
front = max(range(N), key=lambda i: pos[i][2] if 1.1 < pos[i][1] < 1.2 and abs(pos[i][0]) < 0.05 else -9)
flip = -1 if nrm[front][2] < 0 else 1

H = height
def seg_dist(p, a, b):
    ax, ay = a; bx, by = b; px, py = p
    dx, dy = bx - ax, by - ay
    t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy)), t

region = []
hair = []
for i, (x, y, z) in enumerate(pos):
    ax_ = abs(x)
    d, t = seg_dist((ax_, y), (0.19, 1.37), (0.44, 0.97))
    is_arm = d < 0.075 and ax_ > 0.165 and y < 1.40
    r = 0
    if y > 1.405 and not is_arm:
        r = 0
    elif is_arm:
        r = 3 if t < 0.2 else 4
    elif y < 0.80:
        r = 5
    elif y < 0.96:
        r = 6 if z < -0.085 else (5 if y < 0.86 else 7)
    elif z > -0.06:
        r = 1 if y > 1.115 else 7
        if ax_ > 0.15 and y > 1.30:
            r = 3
    else:
        r = 2
        if ax_ > 0.15 and y > 1.30:
            r = 3
    region.append(r)
    # коротке волосся: маківка, потилиця, боки над вухами
    hz = (y > 1.612) or (y > 1.515 and z < -0.105) or (y > 1.572 and ax_ > 0.058 and z < -0.035)
    hair.append(1 if hz and not is_arm else 0)

# шорти (трикутники між серединою стегна й лінією нижче пупка, без кистей)
skin_tris, shorts_tris = [], []
for t_ in tris:
    cy = sum(pos[i][1] for i in t_) / 3
    cxa = abs(sum(pos[i][0] for i in t_) / 3)
    (shorts_tris if 0.715 < cy < 0.945 and cxa < 0.235 else skin_tris).append(t_)

# рельєф: прес (6 кубиків), нижній край грудних, «V» внизу живота
def gauss(v, s):
    return math.exp(-(v / s) ** 2)
abs_ids, abs_vals = [], []
for i, (x, y, z) in enumerate(pos):
    nz = nrm[i][2] * flip
    if region[i] not in (1, 7) or nz < 0.25 or abs(x) > 0.16:
        continue
    u = abs(x)
    g = 0.0
    if 0.93 < y < 1.115 and u < 0.105:
        g = max(g, gauss(u, 0.007))                               # біла лінія
        for yy in (1.005, 1.048, 1.088):                           # перетинки
            g = max(g, gauss(y - yy, 0.0065) * (1 if u < 0.085 else 0.3))
        g = max(g, gauss(u - 0.088, 0.009) * (1 if y > 0.96 else 0.5))   # бічні краї
        g *= 0.65 + 0.35 * min(1, (y - 0.93) / 0.06)
    if 1.10 < y < 1.165 and u < 0.155:                             # нижній край грудних
        edge = 1.128 + 0.00015 * (u * 100) ** 2 * 0.25
        g = max(g, gauss(y - edge, 0.008) * min(1, u / 0.02))
    if 0.86 < y < 0.97 and 0.04 < u < 0.15:                        # «V»-лінії
        line = 0.97 - (u - 0.04) * 0.85
        g = max(g, gauss(y - line, 0.007) * 0.8)
    if g > 0.02:
        abs_ids.append(i)
        abs_vals.append(max(-127, min(127, round(-g * 127))))

# очі: центри суглобів joint-l-eye / joint-r-eye і вершини краю очниці навколо
eye_groups = {'joint-l-eye': [], 'joint-r-eye': []}
group = None
with open(base_path) as fh:
    for line in fh:
        if line.startswith('g '):
            group = line.split()[1]
        elif line.startswith('f ') and group in eye_groups:
            eye_groups[group] += [int(p.split('/')[0]) - 1 for p in line.split()[1:]]
eyes = []
for gname in ('joint-l-eye', 'joint-r-eye'):
    ids = set(eye_groups[gname])
    ex = sum(verts[i][0] for i in ids) / len(ids); ey = sum(verts[i][1] for i in ids) / len(ids); ez = sum(verts[i][2] for i in ids) / len(ids)
    c = ((ex - cx) * 0.1, (ey - min_y) * 0.1, (ez - cz) * 0.1)
    rim = [i for i, p in enumerate(pos) if math.dist(p, c) < 0.02]
    eyes.append({'c': [round(v, 4) for v in c], 'rim': rim})

out.update({
    'idxSkin': b64('H', [i for t_ in skin_tris for i in t_]),
    'idxShorts': b64('H', [i for t_ in shorts_tris for i in t_]),
    'region': base64.b64encode(bytes(region)).decode(),
    'hair': base64.b64encode(bytes(hair)).decode(),
    'absIds': b64('H', abs_ids),
    'absVals': b64('b', abs_vals),
    'eyes': eyes,
})
del out['idx']
with open(out_path, 'w') as fh:
    json.dump(out, fh, separators=(',', ':'))
from collections import Counter
print('regions', sorted(Counter(region).items()), 'hair', sum(hair), 'shorts tris', len(shorts_tris), 'abs verts', len(abs_ids),
      'eyes', [(e['c'], len(e['rim'])) for e in eyes], 'size MB', round(os.path.getsize(out_path) / 1e6, 2))
