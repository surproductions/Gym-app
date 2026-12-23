#!/usr/bin/env python3
"""Builds FigureBody.bin, the athlete shown in the exercise animations.

The body comes from MakeHuman's base mesh, shape targets and skeleton weights, all released under CC0 1.0 (free to
use for anything). This script shapes an athletic adult from them, smooths the skin, makes the shorts, shoes, socks
and hair, merges the skeleton down to the bones the app moves, marks which muscle each patch of skin belongs to, and
packs it all into one small file.

    python3 build_body.py <makehuman checkout>/makehuman/data FigureBody.bin
"""
import json, os, struct, sys
import numpy as np

DATA = sys.argv[1].rstrip('/') + '/'
OUT = sys.argv[2]

# ---------------------------------------------------------------- the bones the app moves

BONES = [('pelvis', None), ('spine1', 'pelvis'), ('spine2', 'spine1'), ('spine3', 'spine2'), ('spine4', 'spine3'),
         ('neck1', 'spine4'), ('neck2', 'neck1'), ('head', 'neck2')]
FINGERS = ['thumb', 'index', 'middle', 'ring', 'little']
for s in 'LR':
    BONES += [(f'clavicle.{s}', 'spine4'), (f'shoulder.{s}', f'clavicle.{s}'), (f'upperArm1.{s}', f'shoulder.{s}'),
              (f'upperArm2.{s}', f'upperArm1.{s}'), (f'foreArm1.{s}', f'upperArm2.{s}'), (f'foreArm2.{s}', f'foreArm1.{s}'),
              (f'hand.{s}', f'foreArm2.{s}')]
    for f in FINGERS:
        BONES += [(f'{f}1.{s}', f'hand.{s}'), (f'{f}2.{s}', f'{f}1.{s}'), (f'{f}3.{s}', f'{f}2.{s}')]
    BONES += [(f'thigh1.{s}', 'pelvis'), (f'thigh2.{s}', f'thigh1.{s}'), (f'shin1.{s}', f'thigh2.{s}'),
              (f'shin2.{s}', f'shin1.{s}'), (f'foot.{s}', f'shin2.{s}'), (f'toes.{s}', f'foot.{s}')]
INDEX = {n: i for i, (n, _) in enumerate(BONES)}

# Where each of MakeHuman's bones goes; anything not listed follows its parent (the face goes with the head).
SOURCE = {'root': 'pelvis', 'spine05': 'pelvis', 'spine04': 'spine1', 'spine03': 'spine2', 'spine02': 'spine3',
          'spine01': 'spine4', 'neck01': 'neck1', 'neck02': 'neck1', 'neck03': 'neck2', 'head': 'head'}
for s in 'LR':
    SOURCE.update({f'pelvis.{s}': 'pelvis', f'clavicle.{s}': f'clavicle.{s}', f'shoulder01.{s}': f'shoulder.{s}',
                   f'upperarm01.{s}': f'upperArm1.{s}', f'upperarm02.{s}': f'upperArm2.{s}',
                   f'lowerarm01.{s}': f'foreArm1.{s}', f'lowerarm02.{s}': f'foreArm2.{s}', f'wrist.{s}': f'hand.{s}',
                   f'upperleg01.{s}': f'thigh1.{s}', f'upperleg02.{s}': f'thigh2.{s}', f'lowerleg01.{s}': f'shin1.{s}',
                   f'lowerleg02.{s}': f'shin2.{s}', f'foot.{s}': f'foot.{s}'})
    for i, f in enumerate(FINGERS):
        for k in (1, 2, 3):
            SOURCE[f'finger{i + 1}-{k}.{s}'] = f'{f}{k}.{s}'
    for t in range(1, 6):
        SOURCE[f'toe{t}-1.{s}'] = f'toes.{s}'

SKIN, SHORTS, SHOE, SOLE, HAIR, EYE, SOCK = range(7)
MUSCLES = ['chest', 'back', 'shoulders', 'biceps', 'triceps', 'quads', 'hamstrings', 'glutes', 'core', 'forearms', 'calves']

# ---------------------------------------------------------------- MakeHuman's data


def load_obj():
    v, groups, g = [], {}, None
    for line in open(DATA + '3dobjs/base.obj'):
        p = line.split()
        if not p: continue
        if p[0] == 'v': v.append([float(x) for x in p[1:4]])
        elif p[0] == 'g': g = groups.setdefault(p[1], [])
        elif p[0] == 'f': g.append([int(x.split('/')[0]) - 1 for x in p[1:]])
    return np.array(v), groups


def morph(v, name, w):
    for line in open(DATA + 'targets/' + name + '.target'):
        if line[0] == '#' or not line.strip(): continue
        p = line.split()
        v[int(p[0])] += np.array([float(x) for x in p[1:4]]) * w


def athlete():
    """An athletic adult, in centimetres, standing on y = 0. x is the figure's left, y up, z forward."""
    v, g = load_obj()
    for e in ('african', 'asian', 'caucasian'): morph(v, f'macrodetails/{e}-male-young', 1 / 3)
    for w, k in (('averageweight', .84), ('minweight', .16)):
        morph(v, f'macrodetails/universal-male-young-maxmuscle-{w}', k)
        morph(v, f'macrodetails/proportions/male-young-maxmuscle-{w}-idealproportions', k * .7)
    shape = {'torso/torso-muscle-pectoral-incr': .5, 'torso/torso-muscle-dorsi-incr': .5, 'torso/torso-vshape-incr': .25,
             'stomach/stomach-tone-incr': .8, 'measure/measure-upperarm-length-incr': .35,
             'measure/measure-lowerarm-length-decr': .15, 'measure/measure-neck-circ-incr': .1}
    for s in 'lr':
        shape.update({f'armslegs/{s}-upperarm-muscle-incr': .5, f'armslegs/{s}-upperarm-shoulder-muscle-incr': .5,
                      f'armslegs/{s}-lowerarm-muscle-incr': .4, f'armslegs/{s}-upperleg-muscle-incr': .45,
                      f'armslegs/{s}-lowerleg-muscle-incr': .45})
    for k, w in shape.items(): morph(v, k, w)
    v *= 10
    body = np.unique(np.array(g['body']))
    v[:, 1] -= v[body, 1].min()
    return v, g


# ---------------------------------------------------------------- polygon meshes that carry skeleton weights


class Mesh:
    def __init__(self, P, W, F):
        self.P, self.W, self.F = np.asarray(P, float), np.asarray(W, float), [list(f) for f in F]

    def compact(self):
        used = np.unique(np.concatenate([np.array(f) for f in self.F])) if self.F else np.array([], int)
        m = -np.ones(len(self.P), int); m[used] = np.arange(len(used))
        return Mesh(self.P[used], self.W[used], [[int(m[i]) for i in f] for f in self.F]), used

    def normals(self):
        n = np.zeros_like(self.P)
        for f in self.F:
            for k in range(1, len(f) - 1):
                a, b, c = f[0], f[k], f[k + 1]
                x = np.cross(self.P[b] - self.P[a], self.P[c] - self.P[a])
                n[a] += x; n[b] += x; n[c] += x
        return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12)

    def subdivided(self, chosen=None):
        """One Catmull-Clark step on the chosen faces; their neighbours are re-cut to fit, so no gaps open."""
        F, P, W = self.F, self.P, self.W
        S = np.ones(len(F), bool) if chosen is None else np.asarray(chosen, bool)
        edges = {}
        for i, f in enumerate(F):
            for a, b in zip(f, f[1:] + f[:1]): edges.setdefault((min(a, b), max(a, b)), []).append(i)
        newP, newW, face_pt, edge_pt = [], [], {}, {}
        base = len(P)
        center = [P[f].mean(0) for f in F]
        for i, f in enumerate(F):
            if S[i]: face_pt[i] = base + len(newP); newP.append(center[i]); newW.append(W[f].mean(0))
        for (a, b), fs in edges.items():
            if not any(S[i] for i in fs): continue
            edge_pt[(a, b)] = base + len(newP)
            newP.append((P[a] + P[b] + center[fs[0]] + center[fs[1]]) / 4 if len(fs) == 2 else (P[a] + P[b]) / 2)
            newW.append((W[a] + W[b]) / 2)
        # Corner points move too wherever a face around them is being divided, so the old and new parts meet smoothly.
        around = {}
        for i, f in enumerate(F):
            for a in f: around.setdefault(a, []).append(i)
        rim = {a for e, fs in edges.items() if len(fs) == 1 for a in e}
        P2 = P.copy()
        mids = {}
        for (a, b) in edges:
            m = (P[a] + P[b]) / 2
            mids.setdefault(a, []).append(m); mids.setdefault(b, []).append(m)
        for a, fs in around.items():
            if a in rim or not any(S[i] for i in fs): continue
            n = len(fs); Q = np.mean([center[i] for i in fs], 0); R = np.mean(mids[a], 0)
            P2[a] = (Q + 2 * R + (n - 3) * P[a]) / n
        out, tag = [], []
        for i, f in enumerate(F):
            e = [edge_pt.get((min(a, b), max(a, b))) for a, b in zip(f, f[1:] + f[:1])]
            if S[i]:
                for k in range(len(f)): out.append([f[k], e[k], face_pt[i], e[k - 1]]); tag.append(i)
            elif any(x is not None for x in e):
                ring = []
                for k, a in enumerate(f): ring += [a] + ([e[k]] if e[k] is not None else [])
                c = base + len(newP); newP.append(center[i]); newW.append(W[f].mean(0))
                for a, b in zip(ring, ring[1:] + ring[:1]): out.append([a, b, c]); tag.append(i)
            else: out.append(f); tag.append(i)
        m = Mesh(np.vstack([P2] + ([np.array(newP)] if newP else [])), np.vstack([W] + ([np.array(newW)] if newW else [])), out)
        return m, np.array(tag)

    def split(self, field):
        """Cuts along field = 0. Returns the cut mesh and, for each face, which side it is on (True = positive)."""
        f0 = np.array(field, float); f0[np.abs(f0) < .03] = 0
        P, W, cut, out, side = list(self.P), list(self.W), {}, [], []
        def on(a, b):
            k = (min(a, b), max(a, b))
            if k not in cut:
                t = f0[a] / (f0[a] - f0[b]); cut[k] = len(P)
                P.append(self.P[a] * (1 - t) + self.P[b] * t); W.append(self.W[a] * (1 - t) + self.W[b] * t)
            return cut[k]
        for f in self.F:
            s = f0[f]
            if (s >= 0).all(): out.append(f); side.append(True); continue
            if (s <= 0).all(): out.append(f); side.append(False); continue
            pos, neg = [], []
            for a, b in zip(f, f[1:] + f[:1]):
                if f0[a] >= 0: pos.append(a)
                if f0[a] <= 0: neg.append(a)
                if f0[a] * f0[b] < 0: c = on(a, b); pos.append(c); neg.append(c)
            for poly, sd in ((pos, True), (neg, False)):
                if len(poly) >= 3: out.append(poly); side.append(sd)
        return Mesh(np.array(P), np.array(W), out), np.array(side)

    def pick(self, keep):
        return Mesh(self.P, self.W, [f for f, k in zip(self.F, keep) if k])

    def rims(self):
        """Open edges as loops, each in the direction the faces run."""
        nxt = {}
        seen = {}
        for f in self.F:
            for a, b in zip(f, f[1:] + f[:1]): seen[(a, b)] = True
        for (a, b) in seen:
            if (b, a) not in seen: nxt[a] = b
        loops = []
        while nxt:
            a = next(iter(nxt)); loop = []
            while a in nxt: loop.append(a); a = nxt.pop(a)
            if len(loop) > 2: loops.append(loop)
        return loops

    def add_ring(self, loop, P):
        """Joins an open edge to a new ring of points (a hem, a lip)."""
        base = len(self.P)
        self.P = np.vstack([self.P, P]); self.W = np.vstack([self.W, self.W[loop]])
        n = len(loop)
        for k in range(n):
            a, b = loop[k], loop[(k + 1) % n]
            self.F.append([b, a, base + k, base + (k + 1) % n])
        return list(range(base, base + n))


def relax(P, F, steps, amount=.5, fixed=()):
    """Evens out bumps: every point moves toward the middle of its neighbours."""
    nb = {}
    for f in F:
        for a, b in zip(f, f[1:] + f[:1]): nb.setdefault(a, set()).add(b); nb.setdefault(b, set()).add(a)
    ids = [i for i in nb if i not in set(fixed)]
    for _ in range(steps):
        Q = P.copy()
        for i in ids: Q[i] = P[i] * (1 - amount) + np.mean(P[list(nb[i])], 0) * amount
        P = Q
    return P


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def unit(v):
    return v / (np.linalg.norm(v, axis=-1, keepdims=True) + 1e-12)


# ---------------------------------------------------------------- build

v, groups = athlete()
rig = json.load(open(DATA + 'rigs/default.mhskel'))
raw = json.load(open(DATA + 'rigs/default_weights.mhw'))['weights']
J = {k: v[np.array(x)].mean(0) for k, x in rig['joints'].items() if not k.endswith('plane')}
bone_head = lambda b: J[rig['bones'][b]['head']]
bone_tail = lambda b: J[rig['bones'][b]['tail']]


def home(b):
    while b not in SOURCE: b = rig['bones'][b]['parent']
    return SOURCE[b]


W = np.zeros((len(v), len(BONES)))
for b, rows in raw.items():
    r = np.array(rows); np.add.at(W[:, INDEX[home(b)]], r[:, 0].astype(int), r[:, 1])
W /= W.sum(1, keepdims=True) + 1e-12

first = {}
for b, t in SOURCE.items(): first.setdefault(t, b)
joint = np.array([bone_head(first[n]) for n, _ in BONES])
joint[INDEX['pelvis']] = (bone_head('upperleg01.L') + bone_head('upperleg01.R')) / 2
for s in 'LR':
    joint[INDEX[f'toes.{s}']] = np.mean([bone_head(f'toe{t}-1.{s}') for t in range(1, 6)], 0) * [1, .45, 1]
at = lambda n: joint[INDEX[n]]
tip = {}
for s in 'LR':
    for i, f in enumerate(FINGERS): tip[f'{f}.{s}'] = bone_tail(f'finger{i + 1}-3.{s}')
    tip[f'toe.{s}'] = bone_tail(f'toe2-2.{s}')
tip['head'] = bone_tail('head')

limb = lambda names, m: m.W[:, [INDEX[f'{n}.{s}'] for n in names for s in 'LR']].sum(1)

body = Mesh(v, W, groups['body']).compact()[0]
# The inside of the mouth is never seen.
is_head = body.W[:, INDEX['head']] > .5

# Smooth the torso, arms and legs (the face, hands and feet are detailed enough already).
fine = limb(['hand'] + [f'{f}{k}' for f in FINGERS for k in (1, 2, 3)], body) + limb(['foot', 'toes'], body) + body.W[:, INDEX['head']]
body, _ = body.subdivided([body.W[f].sum() and fine[f].min() < .45 for f in body.F])

parts = []        # (mesh, material, tint, shorts/shoe normals split off)

# ---- shorts, from the clothing guide that comes with the base mesh
WAIST, HEM = 100.5, 71.5
hip, knee = at('thigh1.L'), at('shin1.L')
leg_axis = unit(knee - hip)
tights = Mesh(v, W, groups['helper-tights']).compact()[0]
low = tights.P[:, 1] < 112
tights = tights.pick([tights.P[f, 1].max() < 112 and tights.P[f, 1].min() > 55 and
                      tights.W[f][:, [INDEX[n] for n in INDEX if n.startswith(('hand', 'foreArm', 'index', 'middle', 'ring', 'little', 'thumb'))]].sum() < .1
                      for f in tights.F]).compact()[0].subdivided()[0].subdivided()[0]


def along(P):
    """Distance down the leg from the hip, measured along whichever leg the point is nearer."""
    Q = P * [1, 1, 1]; Q = np.column_stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]])
    return (Q - hip) @ leg_axis


hem_at = (hip[1] - HEM) / -leg_axis[1]
tights, side = tights.split(WAIST + .05 * tights.P[:, 2] - tights.P[:, 1]); tights = tights.pick(side)
tights, side = tights.split(hem_at - along(tights.P)); tights = tights.pick(side).compact()[0]


def flatten(m, where, steps):
    """Evens out creases where `where` is above zero (1 = freely, 0 = not at all)."""
    e = np.array(sorted({(min(a, b), max(a, b)) for f in m.F for a, b in zip(f, f[1:] + f[:1])}))
    for _ in range(steps):
        t, c = m.P.copy(), np.ones(len(m.P))
        for a, b in ((e[:, 0], e[:, 1]), (e[:, 1], e[:, 0])): np.add.at(t, a, m.P[b]); np.add.at(c, a, 1)
        m.P = m.P + (t / c[:, None] - m.P) * where[:, None]


# The guide has a deep crease in the seam between the legs; plain shorts are smooth there.
x, y = np.abs(tights.P[:, 0]), tights.P[:, 1]
flatten(tights, (1 - smooth(x, 3.2, 6.5)) * smooth(y, 78, 81.5) * (1 - smooth(y, 86.5, 93)), 140)
n = tights.normals()
t = np.clip((tights.P[:, 1] - HEM) / (WAIST - HEM), 0, 1)
loose = .25 + 1.15 * (1 - smooth(t, 0, .75))
tights.P += n * loose[:, None]
for loop in tights.rims():
    ring = tights.P[loop]; c = ring.mean(0)
    if c[1] > 90:
        a = tights.add_ring(loop, ring + unit(c - ring) * .7 + [0, .15, 0]); tights.add_ring(a, ring + unit(c - ring) * 1.6 + [0, -1.2, 0])
    else:
        a = tights.add_ring(loop, ring + unit(c - ring) * .7 + leg_axis * [np.sign(c[0]), 1, 1] * .12)
        tights.add_ring(a, ring + unit(c - ring) * 2.6 - leg_axis * [np.sign(c[0]), 1, 1] * 1.0)
shorts = tights


def ease(m, steps, keep=None):
    """Spreads the skeleton weights over neighbouring points, so cloth and skin fold gradually instead of tearing."""
    e = np.array(sorted({(min(a, b), max(a, b)) for f in m.F for a, b in zip(f, f[1:] + f[:1])}))
    w0, w = m.W, m.W.copy()
    for _ in range(steps):
        t, c = w.copy(), np.ones(len(w))
        for a, b in ((e[:, 0], e[:, 1]), (e[:, 1], e[:, 0])): np.add.at(t, a, w[b]); np.add.at(c, a, 1)
        w = t / c[:, None]
        if keep is not None: w = w * (1 - keep[:, None]) + w0 * keep[:, None]
    m.W = w


THIGHS = [INDEX[f'{n}.{c}'] for n in ('thigh1', 'thigh2') for c in 'LR']


def hold_waist(m, lo, hi):
    """Above the hips nothing follows the legs: the waistband and the belly stay with the pelvis."""
    k = smooth(m.P[:, 1], lo, hi)
    give = m.W[:, THIGHS] * k[:, None]
    m.W[:, THIGHS] -= give; m.W[:, INDEX['pelvis']] += give.sum(1)


def hang_shorts(m):
    """How the shorts follow the body: the waistband with the pelvis, the hems with the thighs, and an even change in
    between all the way round, so a deep squat folds the cloth instead of tearing it at the middle seam."""
    x, y = m.P[:, 0], m.P[:, 1]
    k = 1 - smooth(y + .10 * m.P[:, 2], 82.5, 99.5)
    # Below the seam each leg is on its own.
    wide = .25 + 3.4 * smooth(y, 81.5, 86.5)
    left = smooth(x / wide, -1, 1)
    own = m.W[:, THIGHS]; lower = own[:, 2:].sum(1) / (own.sum(1) + 1e-9)
    for c, share in (('L', left), ('R', 1 - left)):
        m.W[:, INDEX[f'thigh1.{c}']] = k * share * (1 - lower); m.W[:, INDEX[f'thigh2.{c}']] = k * share * lower
    rest = [i for i in range(len(BONES)) if i not in THIGHS]
    r = m.W[:, rest]; r[:, 0] += 1e-6
    m.W[:, rest] = r / r.sum(1, keepdims=True) * (1 - k)[:, None]


def free_neck(m):
    """Beside the neck the skin follows the collarbone and shoulder blade, not the arm: raising the arms lifts it
    evenly instead of dragging it down."""
    for c, sgn in (('L', 1), ('R', -1)):
        j = at(f'upperArm1.{c}'); x, top = m.P[:, 0] * sgn, smooth(m.P[:, 1], j[1] - 9, j[1] - 1)
        give = (1 - smooth(x, abs(j[0]) - 9.5, abs(j[0]) + 3.5)) * top
        for n in ('upperArm1', 'upperArm2'):
            w = m.W[:, INDEX[f'{n}.{c}']] * give
            m.W[:, INDEX[f'{n}.{c}']] -= w; m.W[:, INDEX[f'shoulder.{c}']] += w * .7; m.W[:, INDEX[f'clavicle.{c}']] += w * .3


free_neck(body)
near = smooth(body.P[:, 1], 134, 140) * (1 - smooth(body.P[:, 1], 149, 153)) * smooth(np.abs(body.P[:, 0]), 5, 9) * (1 - smooth(np.abs(body.P[:, 0]), 25, 29))
ease(body, 5, 1 - near)
hang_shorts(shorts)
ease(shorts, 8)
hold_waist(shorts, 91, 98.5)
hold_waist(body, 91, 98.5)

# The skin under the shorts is left out, so it can never show through them.
hidden = np.minimum(WAIST - 3.0 - body.P[:, 1], (hem_at - 3.2) - along(body.P))
torso_leg = limb(['hand', 'foreArm1', 'foreArm2'] + [f'{f}{k}' for f in FINGERS for k in (1, 2, 3)], body) < .5
body = body.pick([not (hidden[f].min() > 0 and torso_leg[f].all()) for f in body.F]).compact()[0]

# ---- shoes, modelled around the foot
ankle, ball = at('foot.L'), at('toes.L')
fwd = unit((ball - ankle) * [1, 0, 1]); out = np.array([fwd[2], 0, -fwd[0]])
foot = body.P[(body.P[:, 0] > 0) & (body.P[:, 1] < 11)]
fu, fw, fh = (foot - ankle) @ fwd, (foot - ankle) @ out, foot[:, 1]
SOLE_H = 2.4                                            # how far the shoe lifts the foot off the floor
u0, u1 = fu.min() - .9, fu.max() + 1.1
us = np.linspace(0, 1, 27)
us = u0 + (u1 - u0) * (us + .055 * np.sin(2 * np.pi * us) * -1)


def slices(lo, hi, h0, h1, fn, pad=1.3):
    vals = []
    for u in us:
        m = (np.abs(fu - np.clip(u, fu.min() + 1.0, fu.max() - 1.0)) < pad) & (fh >= h0) & (fh <= h1)
        vals.append(fn(m))
    a = np.array(vals, float)
    for _ in range(3): a = np.concatenate([[a[0]], (a[:-2] + 2 * a[1:-1] + a[2:]) / 4, [a[-1]]])
    return a


wide_out = slices(0, 0, 0, 5.5, lambda m: fw[m].max()) + .55
wide_in = slices(0, 0, 0, 5.5, lambda m: fw[m].min()) - .55
top = slices(0, 0, 0, 10.5, lambda m: fh[m].max()) + .7
# The collar around the ankle: a little lower at the sides' middle, higher at the heel tab.
collar = 8.2 + .9 * smooth(us, -1, -6) - .35 * np.exp(-((us - .5) / 2.5) ** 2)
top = np.where(us < 5.5, np.minimum(top, collar + 1.6 * smooth(us, 1.5, 5.5)), top)
for _ in range(2): top = np.concatenate([[top[0]], (top[:-2] + 2 * top[1:-1] + top[2:]) / 4, [top[-1]]])
# Rounded heel and toe, seen from above.
s = (us - u0) / (u1 - u0)
round_ = np.sqrt(np.clip(1 - np.clip((.16 - s) / .16, 0, 1) ** 2.2, 0, 1)) * np.sqrt(np.clip(1 - np.clip((s - .74) / .26, 0, 1) ** 2.3, 0, 1))
mid = (wide_out + wide_in) / 2 * (1 - 0) 
half = (wide_out - wide_in) / 2 * np.maximum(round_, .02)
spring = 1.1 * smooth(us, ball_u := float((ball - ankle) @ fwd), u1 + 1) ** 1.4       # the toe curves up off the floor
K = 25
upper_P, upper_F = [], []
for i, u in enumerate(us):
    th = np.linspace(0, np.pi, K)
    h_top = max(1.2, (top[i] - .2)) * (.35 + .65 * min(1, round_[i] ** .55))
    narrow = smooth(np.array(u), 6, 1) * .30                       # the sides lean in toward the ankle
    for a in th:
        c, z = np.cos(a), np.sin(a)
        cx = np.sign(c) * abs(c) ** .72; zz = z ** .78
        w_ = mid[i] + half[i] * cx * (1 - narrow * zz ** 2)
        upper_P.append([u, w_, .1 + h_top * zz + spring[i]])
for i in range(len(us) - 1):
    for k in range(K - 1):
        a, b = i * K + k, i * K + k + 1
        upper_F.append([a, b, b + K, a + K])
RINGS = [(0.0, .80), (-.12, .94), (-.02, 1.0), (.10, 1.0), (.16, .985)]
sole_P, sole_F = [], []
# The sole: the outline of the shoe pushed out a little, with softened edges.
outline = [(us[i], mid[i] + half[i]) for i in range(len(us))] + [(us[i], mid[i] - half[i]) for i in range(len(us) - 1, -1, -1)]
outline = np.array(outline); center = np.array([outline[:, 0].mean(), 0])
d = np.roll(outline, -1, 0) - np.roll(outline, 1, 0); nrm = unit(np.column_stack([d[:, 1], -d[:, 0]]))
if ((outline - center) * nrm).sum() < 0: nrm = -nrm
levels = [(-SOLE_H + .0, -.35), (-SOLE_H + .18, .15), (-SOLE_H + .7, .42), (-.5, .5), (.75, .38), (1.05, .12), (1.05, -.7)]
N = len(outline)
for h, o in levels:
    for (u, w_), (nu, nw) in zip(outline, nrm):
        sole_P.append([u + nu * o, w_ + nw * o, h + float(np.interp(u, us, spring))])
for r in range(len(levels) - 1):
    for k in range(N):
        a, b = r * N + k, r * N + (k + 1) % N
        sole_F.append([a, b, b + N, a + N])
bottom = len(sole_P); sole_P.append([outline[:, 0].mean(), outline[:, 1].mean(), -SOLE_H])
for k in range(N): sole_F.append([(k + 1) % N, k, bottom])


def shoe_part(P, F, sideways):
    P = np.array(P); world = ankle * [1, 0, 1] + P[:, :1] * fwd + P[:, 1:2] * out + P[:, 2:3] * [0, 1, 0]
    w = np.zeros((len(P), len(BONES))); b = smooth(P[:, 0], ball_u - 2.6, ball_u + 2.0)
    w[:, INDEX['foot.L']] = 1 - b; w[:, INDEX['toes.L']] = b
    m = Mesh(world, w, F)
    # Faces must look outward.
    n = m.normals(); c = world.mean(0)
    if ((world - c) * n).sum() < 0: m.F = [f[::-1] for f in m.F]
    r = Mesh(world * [-1, 1, 1], w.copy(), [f[::-1] for f in m.F])
    r.W[:, INDEX['foot.R']], r.W[:, INDEX['toes.R']] = w[:, INDEX['foot.L']], w[:, INDEX['toes.L']]
    r.W[:, INDEX['foot.L']] = 0; r.W[:, INDEX['toes.L']] = 0
    return m, r


# The foot inside the shoe is left out; the ankle keeps its skin and gets a sock.
inside = 6.2 + .0 * body.P[:, 0]
is_foot = limb(['foot', 'toes', 'shin2'], body) > .5
body, side = body.split(np.where(is_foot[:], body.P[:, 1] - 5.6, 50)); body = body.pick(side).compact()[0]
is_foot = limb(['foot', 'toes', 'shin2'], body) > .5
body, side = body.split(np.where(is_foot, 12.6 - body.P[:, 1], -50)); sock = body.pick(side).compact()[0]; body = body.pick(~side).compact()[0]
sock.P += sock.normals() * .28
for loop in sock.rims():
    ring = sock.P[loop]; c = ring.mean(0)
    if c[1] > 10: sock.add_ring(loop, ring + unit((c - ring) * [1, 0, 1]) * .6 + [0, -.1, 0])

# ---- short hair, grown from the scalp
hc = np.array([0, 163.5, 4.5])


def hairline(P):
    """Above zero inside the hair. The line runs across the forehead, down in front of the ears, around them and along
    the nape."""
    a = np.degrees(np.arctan2(np.abs(P[:, 0]), P[:, 2] - 3.5))
    y = np.interp(a, [0, 14, 30, 44, 54, 62, 70, 82, 97, 112, 126, 140, 160, 180],
                  [169.8, 169.7, 169.2, 167.6, 165.0, 162.0, 160.4, 160.2, 159.4, 157.8, 156.2, 154.8, 153.8, 153.6])
    ear = (np.hypot((P[:, 2] - 4.5) / 2.75, (P[:, 1] - 160.4) / 3.7) - 1) * 3
    return np.where(np.abs(P[:, 0]) > 5, np.minimum(P[:, 1] - y, ear), P[:, 1] - y)


scalp = body.pick([body.W[f][:, [INDEX['head'], INDEX['neck2'], INDEX['neck1']]].sum(1).min() > .3 and
                   hairline(body.P[f]).max() > -1.5 for f in body.F]).compact()[0].subdivided()[0]
scalp, side = scalp.split(hairline(scalp.P)); scalp = scalp.pick(side).compact()[0]
scalp.P = relax(scalp.P, scalp.F, 5, .5, {i for l in scalp.rims() for i in l})
n = scalp.normals(); h = hairline(scalp.P); y = scalp.P[:, 1]
top_ = smooth(y, 163, 173); front = smooth(scalp.P[:, 2], 6, 14) * smooth(y, 167, 171)
thick = smooth(h, -.2, 1.6) * (.42 + 1.05 * top_ + .55 * front) + .06
scalp.P += n * thick[:, None]
hair = scalp

# ---- eyes
eyes = Mesh(v, W, groups['helper-l-eye'] + groups['helper-r-eye']).compact()[0]

shoes, soles = shoe_part(upper_P, upper_F, True), shoe_part(sole_P, sole_F, True)

# Everything stands on the soles.
LIFT = SOLE_H
for m in [body, sock, shorts, hair, eyes, *shoes, *soles]: m.P = m.P + [0, LIFT, 0]
joint = joint + [0, LIFT, 0]
for k in tip: tip[k] = tip[k] + [0, LIFT, 0]

# ---------------------------------------------------------------- which muscle each patch of skin belongs to


def limb_frame(a, b, bend):
    """Along the limb, toward its front (the side it bends to for an arm), and outward."""
    ax = unit(b - a); f = unit(bend - ax * (bend @ ax)); o = unit(np.cross(f, ax))
    return a, ax, np.linalg.norm(b - a), f, o


def band(P, frame, spans, center, width, soft=14):
    """1 inside a strip that runs down a limb: `center` and `width` are angles around it (0 = front, 90 = outside),
    given at the fractions of the limb's length in `spans`."""
    a, ax, L, f, o = frame
    d = P - a; t = d @ ax / L; r = d - (d @ ax)[:, None] * ax
    ang = np.degrees(np.arctan2(r @ o, r @ f))
    c, w = np.interp(t, spans, center), np.interp(t, spans, width)
    off = np.abs((ang - c + 180) % 360 - 180)
    return smooth(w - off, -soft / 2, soft / 2) * smooth(t, spans[0] - .035, spans[0] + .035) * (1 - smooth(t, spans[-1] - .035, spans[-1] + .035))


def inside_poly(x, y, poly, soft=1.0):
    poly = np.array(poly, float); n = len(poly); d = np.full(len(x), 1e9); inside = np.zeros(len(x), bool)
    for i in range(n):
        a, b = poly[i], poly[(i + 1) % n]; e = b - a
        t = np.clip(((x - a[0]) * e[0] + (y - a[1]) * e[1]) / (e @ e), 0, 1)
        d = np.minimum(d, np.hypot(x - a[0] - t * e[0], y - a[1] - t * e[1]))
        c = (a[1] > y) != (b[1] > y)
        inside ^= c & (x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1] + 1e-12) + a[0])
    return smooth(np.where(inside, d, -d), -soft / 2, soft / 2)


def muscles(m, clothes=False):
    P = m.P - [0, LIFT, 0]; Q = np.column_stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]]); n = m.normals()
    base = lambda name: at(name) - [0, LIFT, 0]
    out_ = np.zeros((len(P), len(MUSCLES))); put = lambda name, w: out_.__setitem__((slice(None), MUSCLES.index(name)), np.maximum(out_[:, MUSCLES.index(name)], w))
    x, y, nz = Q[:, 0], Q[:, 1], n[:, 2]
    arm = limb(['upperArm1', 'upperArm2'], m); fore = limb(['foreArm1', 'foreArm2'], m); hand_ = limb(['hand'], m)
    thigh = limb(['thigh1', 'thigh2'], m); shin = limb(['shin1', 'shin2'], m); head_ = m.W[:, [INDEX['head'], INDEX['neck2']]].sum(1)
    S, E, H_ = base('upperArm1.L'), base('foreArm1.L'), base('hand.L')
    ua = limb_frame(S, E, H_ - E); fa = limb_frame(E, H_, E - S)
    th = limb_frame(base('thigh1.L'), base('shin1.L'), np.array([.09, 0, 1.0])); sh = limb_frame(base('shin1.L'), base('foot.L'), np.array([.09, 0, 1.0]))
    armish = smooth(arm + fore, .25, .6)
    put('biceps', band(Q, ua, [.30, .42, .62, .82, 1.0], [-14, -10, -6, -4, 0], [22, 46, 54, 46, 26]) * armish)
    put('triceps', band(Q, ua, [.12, .30, .55, .75, .97], [195, 188, 184, 182, 180], [30, 62, 72, 58, 30]) * armish)
    a, ax, L, f, o = ua; d = Q - a; t = d @ ax / L
    delt = band(Q, ua, [-.9, -.05, .12, .30, .44, .56], [84, 84, 86, 88, 88, 88], [180, 118, 104, 74, 42, 10], 12)
    groove = smooth(x - np.interp(y, [128, 132, 136, 139.5, 143, 147], [23.5, 21.3, 18.0, 15.2, 13.8, 13.0]), -.7, .9)
    back_edge = smooth(x - np.interp(y, [130, 134, 138, 142, 146], [21.0, 18.5, 16.2, 14.2, 13.0]), -.7, .9)
    put('shoulders', delt * np.where(nz > 0, groove, back_edge) * (1 - head_) * smooth(y, 121, 124))
    put('forearms', band(Q, fa, [.04, .3, .6, .90], [0] * 4, [200] * 4) * smooth(fore, .3, .7) * (1 - .35 * smooth((Q - fa[0]) @ fa[1] / fa[2], .55, .9)))
    torso = 1 - np.clip(arm * .0 + fore + hand_ + shin + head_, 0, 1)
    put('chest', inside_poly(x, y, [(.35, 137.6), (7, 139.4), (14.6, 139.8), (17.6, 136.6), (20.8, 132.2), (20.6, 129.8), (17.8, 126.0),
                                    (14.2, 123.4), (9.4, 122.3), (5.0, 123.0), (.35, 126.2)], 1.3) * smooth(nz, .02, .25) * torso)
    lat_wrap = np.interp(y, [104, 112, 118, 128, 133, 140], [-.25, .05, .38, .42, .1, -.05])
    put('back', inside_poly(x, y, [(-.5, 151.5), (4.6, 150.2), (7.8, 147.0), (13.2, 145.2), (15.2, 140.6), (17.2, 136.4), (19.6, 132.4), (22.5, 130.0), (22.0, 124),
                                   (19.0, 118.2), (15.6, 113.6), (10.6, 108.4), (5.0, 104.6), (-.5, 103.4)], 1.3) * (1 - smooth(nz, lat_wrap - .12, lat_wrap + .12)) * torso)
    front_ = smooth(nz, -.35, -.05)
    put('core', inside_poly(x, y, [(-.5, 121.6), (4.4, 122.4), (7.8, 120.8), (8.2, 113), (7.8, 104), (6.2, 95), (3.2, 89), (-.5, 88)], 1.1) * smooth(nz, .1, .3) * torso)
    put('core', .78 * inside_poly(x, y, [(8.6, 120.4), (12.0, 121.6), (15.8, 118.4), (17.0, 113.4), (17.0, 104), (16, 99), (11, 95.4), (7.2, 93.6), (8.4, 104), (8.9, 113)], 1.1) * front_ * torso)
    put('glutes', inside_poly(x, y, [(.2, 98.5), (5.5, 102.2), (11.5, 102.4), (17.5, 98.2), (19.6, 91), (18.6, 85.4), (12.5, 81.6), (6.0, 81.2), (1.4, 83.6)], 1.6) * (1 - smooth(nz, .02, .3)) * torso)
    legs = smooth(thigh, .3, .65)
    put('quads', band(Q, th, [.13, .30, .52, .74, .90, .97], [12, 10, 6, 0, -2, 0], [30, 66, 80, 80, 62, 30]) * legs)
    put('hamstrings', band(Q, th, [.26, .40, .62, .84, 1.0], [180, 180, 180, 180, 180], [56, 64, 62, 54, 34]) * smooth(thigh + shin, .3, .65))
    put('calves', band(Q, sh, [.05, .18, .36, .55, .72], [180] * 5, [56, 92, 94, 74, 30]) * smooth(shin, .4, .7))
    if clothes: out_[:, MUSCLES.index('core')] = 0
    # Neighbours share an edge rather than overlap.
    for a_, b_ in (('shoulders', 'chest'), ('shoulders', 'back'), ('shoulders', 'biceps'), ('shoulders', 'triceps'), ('glutes', 'hamstrings')):
        i, k = MUSCLES.index(a_), MUSCLES.index(b_); out_[:, k] = np.minimum(out_[:, k], 1 - out_[:, i])
    return out_


# ---------------------------------------------------------------- pack

verts = {k: [] for k in ('P', 'N', 'W', 'M', 'mat', 'tint', 'cavity')}
tris, ranges, base = [], [], 0


def cavity(m):
    """How hollow the surface is around each point (0.5 = flat): deepens the lines between muscles."""
    n = m.normals(); s = np.zeros(len(m.P)); c = np.zeros(len(m.P)); seen = set()
    for f in m.F:
        for a, b in zip(f, f[1:] + f[:1]):
            if (min(a, b), max(a, b)) in seen: continue
            seen.add((min(a, b), max(a, b))); e = m.P[b] - m.P[a]; L = np.linalg.norm(e) + 1e-9
            s[a] += e @ n[a] / L; c[a] += 1; s[b] += -(e @ n[b]) / L; c[b] += 1
    return np.clip(.5 + s / np.maximum(c, 1) * 1.6, 0, 1)


def spread(m, x, steps=3):
    """Softens the edges of each muscle's area over the neighbouring points. The app draws a clean line where the
    amount crosses one half, so the edge doesn't follow the triangles."""
    e = np.array(sorted({(min(a, b), max(a, b)) for f in m.F for a, b in zip(f, f[1:] + f[:1])}))
    for _ in range(steps):
        t, c = x.copy(), np.ones(len(x))
        for a, b in ((e[:, 0], e[:, 1]), (e[:, 1], e[:, 0])): np.add.at(t, a, x[b]); np.add.at(c, a, 1)
        x = t / c[:, None]
    return x


def add(m, mat, tint=None, marks=None):
    global base
    m = m.compact()[0]; n = m.normals(); N = len(m.P)
    verts['P'].append(m.P); verts['N'].append(n); verts['W'].append(m.W)
    verts['M'].append(spread(m, marks(m)) if marks else np.zeros((N, len(MUSCLES))))
    verts['mat'].append(np.full(N, mat)); verts['tint'].append(tint(m) if tint else np.zeros(N)); verts['cavity'].append(cavity(m))
    start = len(tris)
    for f in m.F:
        if len(f) == 4:
            # Cut each quad along its shorter diagonal: smoother shading.
            a, b, c, d_ = f
            if np.linalg.norm(m.P[a] - m.P[c]) <= np.linalg.norm(m.P[b] - m.P[d_]): t2 = [(a, b, c), (a, c, d_)]
            else: t2 = [(a, b, d_), (b, c, d_)]
        else: t2 = [(f[0], f[k], f[k + 1]) for k in range(1, len(f) - 1)]
        for t_ in t2:
            if len(set(t_)) == 3: tris.append([i + base for i in t_])
    ranges.append((mat, start, len(tris) - start)); base += N


def brows(m):
    P = m.P - [0, LIFT, 0]; x, y = np.abs(P[:, 0]), P[:, 1]
    line = np.interp(x, [1.2, 3.4, 5.2], [163.5, 164.4, 163.7]); w = np.interp(x, [1.0, 1.6, 3.6, 5.6], [.0, .42, .34, .05])
    return .8 * smooth(w - np.abs(y - line), -.18, .18) * (m.N_ if hasattr(m, 'N_') else 1) * (P[:, 2] > 9) * (x > .9) * (x < 5.7)


def iris(m):
    P = m.P; out_ = np.zeros(len(P))
    for sgn in (1, -1):
        k = np.sign(P[:, 0]) == sgn; c = P[k].mean(0); d_ = P[k] - c; r = np.linalg.norm(d_, axis=1).mean()
        ang = np.degrees(np.arccos(np.clip(d_[:, 2] / r, -1, 1))); out_[k] = 1 - smooth(ang, 24, 34)
    return out_


add(body, SKIN, brows, muscles)
add(sock, SOCK)
add(shorts, SHORTS, None, lambda m: muscles(m, True))
for m in shoes: add(m, SHOE)
for m in soles: add(m, SOLE)
add(hair, HAIR)
add(eyes, EYE, iris)

P, Nn, Wt, M = (np.vstack(verts[k]) for k in ('P', 'N', 'W', 'M'))
mat, tint, cav = (np.concatenate(verts[k]) for k in ('mat', 'tint', 'cavity'))
tris = np.array(tris)
order = np.argsort(-Wt, 1)[:, :4]
w4 = np.take_along_axis(Wt, order, 1); w4 /= w4.sum(1, keepdims=True)
w8 = np.round(w4 * 255).astype(int); w8[:, 0] += 255 - w8.sum(1)
assert len(P) < 65536, len(P)
SCALE = 128.0                                                # positions are stored as sixteen-bit fractions of ±128 cm
P16 = np.clip(np.round((P - [0, 90, 0]) / SCALE * 32767), -32767, 32767).astype('<i2')
N16 = np.round(Nn * 32767).astype('<i2')


def stretch(P):
    """Where the skin pulls straight instead of keeping its distance from the joint when the arm goes up: the armpit,
    and the chest and back muscles that run into the arm."""
    k = np.zeros(len(P))
    for s, sgn in (('L', 1), ('R', -1)):
        c = at(f'upperArm1.{s}'); arm = unit(at(f'foreArm1.{s}') - c); d = np.array([-sgn * .6, -.8, 0]); d = unit(d - arm * (d @ arm))
        k = np.maximum(k, smooth((P - c) @ d, -1.5, 5) * (P[:, 0] * sgn > 0))
        # The top of the shoulder folds in the same way against the neck.
        k = np.maximum(k, smooth(P[:, 0] * sgn, 7, 11) * (1 - smooth(P[:, 0] * sgn, 19, 25)) * smooth(P[:, 1], 134, 140))
    return k


pull = np.round(stretch(P) * 255).astype(int) * (mat == SKIN)
extra = np.column_stack([np.round(cav * 32767).astype('<i2'), (mat + pull * 16).astype('<i2')])
M8 = np.round(np.column_stack([M, tint]) * 255).astype('u1')
vert = np.zeros(len(P), dtype=[('p', '<i2', 3), ('cavity', '<i2'), ('n', '<i2', 3), ('mat', '<i2'), ('b', 'u1', 4), ('w', 'u1', 4), ('m', 'u1', 12)])
vert['p'], vert['cavity'], vert['n'], vert['mat'], vert['b'], vert['w'], vert['m'] = P16, extra[:, 0], N16, extra[:, 1], order, w8, M8
tips = [tip[f'{f}.{s}'] for s in 'LR' for f in FINGERS] + [tip['toe.L'], tip['toe.R'], tip['head']]
parent = [-1 if p is None else INDEX[p] for _, p in BONES]
with open(OUT, 'wb') as fo:
    fo.write(b'GFB1' + struct.pack('<5I', len(BONES), len(tips), len(P), len(tris) * 3, 0))
    fo.write(np.array(parent, '<i4').tobytes()); fo.write(joint.astype('<f4').tobytes()); fo.write(np.array(tips).astype('<f4').tobytes())
    fo.write(vert.tobytes()); fo.write(tris.astype('<u2').tobytes())
print(f'{len(P)} points, {len(tris)} triangles, {len(BONES)} bones, {os.path.getsize(OUT)} bytes')
for m_, s_, n_ in ranges: print('  part', m_, 'triangles', n_)
if len(sys.argv) > 3:                                        # a plain copy for looking at
    np.savez(sys.argv[3], P=P, N=Nn, W=Wt, M=M, mat=mat, tint=tint, cav=cav, tris=tris, joint=joint, tips=np.array(tips), names=[n for n, _ in BONES])
