# AS4a-4, the card's rule on simulated users who accept every card in full. python3 athlete-state-as4a4-sim.py [users a row] [weeks]
# [percent all cards together may go; 20 without it, and in the cases of the fixture]
# The reading is the one of AS4a-1: athlete-state-as4a1-sim.py, beside this file.
import importlib.util, math, os, random, statistics as st, sys
_p = next(p for p in (os.path.join(os.path.dirname(os.path.abspath(__file__)), 'athlete-state-as4a1-sim.py'),
                      'athlete-state-as4a1-sim.py') if os.path.exists(p))
_s = importlib.util.spec_from_file_location('as4a1', _p); A = importlib.util.module_from_spec(_s); _s.loader.exec_module(A)
med = st.median
FAR = int(sys.argv[3]) / 100 if len(sys.argv) > 3 else .2

def parts(ins, food, d, n):
    """Of the window that answered: the weekly change, and what the low days add to the middle."""
    s, h = d - n + 1, n // 2
    a = [(x, ins[x]) for x in range(max(0, s), max(0, s + h)) if ins[x]]; b = [(x, ins[x]) for x in range(max(0, s + h), d + 1) if ins[x]]
    rate = (med([k for _, k in b]) - med([k for _, k in a])) / (med([x for x, _ in b]) - med([x for x, _ in a])) * 7
    lo = [food[x] for x in range(max(0, s), d) if food[x]]; we = [k for k, sat in lo if sat]; wd = [k for k, sat in lo if not sat]
    cut = .5 * med([k for k, _ in lo]); full = lambda v: st.mean([k for k in v if k >= cut] or v)
    return rate, (5 * (full(wd) - st.mean(wd)) + 2 * (full(we) - st.mean(we))) / 7 / 2

def whole(x): return math.copysign(math.floor(abs(x) + .5), x)

def step(f, c, target, floor, delta, kcal, err, up, rate, thin=False, last=None, z=(1.7, 2.5), margin=.1, cap=.10, say=.05):
    """The rule of the app (burn_proposal.dart): the new correction, or None.
    f = the formula's burn, c = the correction in force, delta = the pace's kcal a day, kcal and err = the reading, up = what its low
    days add to it, rate = kg a week, thin = weekends hardly logged, last = the last four weeks: None, 'fast' or their kcal."""
    b = f * (1 + c); lo, hi = kcal - up, kcal
    if lo <= b <= hi: return None
    x = hi if hi < b else lo
    e, s = x / f - 1, err / f; d = e - c
    if abs(d) < max(.05, (z[1] if d > 0 and e > 0 else z[0]) * s): return None
    plan = (target - b) * 7 / 7700
    if (d < 0 and not rate > plan + margin) or (d > 0 and not rate < plan - margin): return None
    if d < 0 and (thin or lo + rate * 1100 < floor): return None
    if last is not None and not (d > 0 and c < 0):
        if last == 'fast' or (last > b - say * f if d < 0 else last < b + say * f): return None
    k = max(-cap, min(cap, d * .01 / (.01 + s * s))); far = max(FAR, whole(abs(c) * 100) / 100); new = max(-far, min(far, whole((c + k) * 100) / 100))
    if c * d < 0: new = min(0, new) if c < 0 else max(0, new)
    t = max(floor, f * (1 + new) + delta)
    return new if (whole(t) - whole(target)) * (1 if d > 0 else -1) >= 50 else None

def life(seed, weeks, ld=5, wd=3, under=.1, skip=.05, noise=.7, fsd=.10, cyc=False, water=1.0, miss=.1, half=.05, pace=.005,
         weekend=0.0, fast=(), jump=None, act=None, off=0.0, small=False, vary=.15, adh_sd=.05, accept=True, back=14, hide=False, fade=0.0, say=.05, **_):
    r = random.Random(seed); g = lambda: r.gauss(0, 1); days = weeks * 7
    male = (not cyc) and r.random() < .5
    w = 65 + r.random() * 35 if male else 52 + r.random() * 33
    if small: male, w = False, 45 + r.random() * 12
    ht, floor = (172 if male else 159), (1500 if male else 1200)
    fo = lambda w: (10 * w + 6.25 * ht - 140 + (5 if male else -161) - 50) * (1.2 if small else 1.55) - 100
    f0 = fo(w); b0 = f0 * (1 + off + fsd * g()); w0 = w; adh = adh_sd * g(); uf = under * (.6 + .8 * r.random())
    ph, per, tau, start = r.random() * 6.283, r.uniform(25, 33), r.uniform(4, 8), r.randrange(7); amp = water * (.5 + r.random())
    c = 0.0; aim = lambda: max(floor, fo(w) * (1 + c) - w * pace * 1100); target = aim()
    ins, food = [None] * days, [None] * days; fluid = 0.0; cards = []; last = -99; lowered = False; err0 = []; err1 = []
    for d in range(days):
        wk = (d + start) % 7; sat = wk >= 5; logs = r.random() < ld / 7
        i = max(400, target * (1 + adh + (0 if logs else skip) + (weekend if sat else 0) + vary * g()))
        if wk in fast: i = target * .3
        b = (b0 + 22 * (w - w0)) * (act[1] if act and d >= act[0] else 1)
        ufd = min(.8, uf + fade * d / days)
        if logs and not (hide and i > 1.15 * target):
            lk = i * (1 - ufd) * (1 if r.random() > miss else 1 - r.choice([.25, .33, .33]))
            if r.random() < half: lk = i * (1 - ufd) * r.uniform(.3, .45)
            food[d] = (lk, sat)
        w += (i - b) / 7700
        fluid += (amp * (b - i) / 500 - fluid) / tau  # water follows the size of the deficit
        if r.random() < wd / 7:
            ins[d] = round(w - fluid + (.6 * math.sin(6.283 * d / per + ph) if cyc else 0) + (jump[1] if jump and d >= jump[0] else 0) + noise * g(), 1)
        true = b * (1 - ufd) / fo(w) - 1
        if d >= 55: err0.append(abs(true)); err1.append(abs(true - c))
        if d % 7 == 6: target = aim()
        if d - last < (back if lowered else 28): continue
        q = A.week(ins, food, start, d)
        if isinstance(q, str): continue
        md = d if A.read(ins, food, d) == q else d - (d + start) % 7
        rate, up = parts(ins, food, md, q[2])
        ds = range(max(0, md - q[2] + 1), md); logged = lambda end: st.mean([bool(food[x]) for x in ds if ((x + start) % 7 >= 5) == end])
        m = A.read(ins, food, md, (28,)) if q[2] > 28 else 'more'
        new = step(fo(w), c, target, floor, -w * pace * 1100, q[0], q[1], up, rate,
                   thin=logged(True) < .5 * logged(False), last=m if m == 'fast' else None if isinstance(m, str) else m[0], say=say)
        if new is None: continue
        home = abs(new) < abs(c) and new * c >= 0  # N5: back toward the formula
        if d - last < 28 and not home: continue
        cards.append((d + 1, c, new, true)); last = d; lowered = not home
        if accept: c = new; target = aim()
    return cards, st.mean(err0), st.mean(err1), true0(b0, uf, f0, off)

def true0(b0, uf, f0, off): return b0 * (1 - uf) / f0 - 1

ROWS = {'logs 7, weighs 7': dict(ld=7, wd=7, noise=.6), 'logs 5, weighs 3': {}, '  with a cycle': dict(cyc=True, noise=.6), 'logs 4, weighs 2': dict(ld=4, wd=2),
 'logs 3, weighs 1': dict(ld=3, wd=1), 'logs everything': dict(under=0, miss=0, half=0), 'fastest pace': dict(pace=.0075, water=1.5), 'slow pace': dict(pace=.0025),
 'maintains, +20% weekends': dict(pace=0, weekend=.2), 'gains': dict(pace=-.0025), 'one day in three half logged': dict(half=.3), 'two fast days a week': dict(ld=6, fast=(1, 4)),
 'logs 60% of the food': dict(under=.4), 'formula 20% high': dict(off=-.2), 'formula 20% low': dict(off=.2), 'formula right for all': dict(fsd=0, under=0, miss=0, half=0),
 'women of 45 to 57 kg, desk job': dict(small=True), 'creatine, +1.5 kg day 40': dict(jump=(40, 1.5)), 'starts low carb on day 40, -2.5 kg water': dict(jump=(40, -2.5)), 'moves 15% less from day 60': dict(act=(60, .85)), 'does not keep to the target': dict(adh_sd=.2),
 'leaves the big days out, formula right': dict(hide=True, weekend=.3, fsd=0, under=0, miss=0, half=0), 'leaves the big days out': dict(hide=True, weekend=.3),
 'logs less and less (-25 points), formula right': dict(fade=.25, fsd=0, under=0, miss=0, half=0), 'logs less and less (-25 points)': dict(fade=.25)}

def cases(n=400, seed=4):
    """Readings of random people and what the rule answers: test/fixtures/burn_card_cases.json, asked of the app's rule too."""
    r = random.Random(seed); out = []
    while len(out) < n:
        male = r.random() < .5; w = round(r.uniform(62, 105) if male else r.uniform(52, 90), 1); cm = r.randint(165, 185) if male else r.randint(150, 172)
        w = max(w, round(.002 * cm * cm, 1))  # a body mass index of 20: who may be asked is not the question here
        goal, sign = r.choice([('lose_fat', -1), ('lose_fat', -1), ('general_fitness', 0), ('build_muscle', 1)]); pace = r.choice(['slow', 'balanced', 'aggressive'])
        f = whole(10 * w + 6.25 * cm - 5 * 26 + (5 if male else -161) - 50) * 1.55 - 100; floor = 1500 if male else 1200
        pct = r.choice([0, 0, -15, -8, -3, 4, 10, 18]); b = f * (1 + pct / 100); delta = sign * w * {'slow': .0025, 'balanced': .005, 'aggressive': .0075}[pace] * 1100
        target = whole(max(floor, b + delta)); tdee = whole(b); plan = (target - tdee) * 7 / 7700
        err = r.uniform(.02, .12) * f; kcal = tdee + r.choice([-1, 1]) * r.uniform(.03, .30) * f; up = r.choice([0, 0, r.uniform(0, .06) * f])
        rate = plan + r.uniform(-.5, .5) if r.random() < .3 else plan + (.1 + r.uniform(0, .5)) * (1 if kcal < tdee else -1)
        thin = r.random() < .1; last = r.choice([None, None, None, 'fast', kcal + r.uniform(-.1, .1) * f, kcal + r.uniform(-.1, .1) * f])
        kcal, err, up, rate = round(kcal, 1), round(err, 1), round(up, 1), round(rate, 3); last = round(last, 1) if isinstance(last, float) else last
        new = step(f, tdee / f - 1 if pct else 0, target, floor, delta, kcal, err, up, rate, thin, last)
        if new is None and sum(o['answer'] is None for o in out) > n / 2: continue
        out.append(dict(male=male, kg=w, cm=cm, goal=goal, pace=pace, pct=pct, kcal=kcal, error=err, low_days=up, rate=rate, thin=thin, last=last, answer=None if new is None else int(whole(new * 100))))
    return out

if __name__ == '__main__' and sys.argv[1:] == ['cases']:
    import json; print('[\n' + ',\n'.join(json.dumps(c) for c in cases()) + '\n]')
elif __name__ == '__main__':
    N = int(sys.argv[1]) if len(sys.argv) > 1 else 100; W = int(sys.argv[2]) if len(sys.argv) > 2 else 26
    print(f'{N} users a row, {W} weeks, every card accepted | first card by week 4/6/8/12/{W} (all) | the same, off by 15%+ | cards a user, turned round | first card the wrong way | distance to the burn from week 8: formula, with cards | the correction at the end: middle, lowest, highest')
    for name, k in ROWS.items():
        first = []; far = []; n = []; turn = wrong = 0; e0 = []; e1 = []; end = []
        for u in range(N):
            cards, a, b, t0 = life(u * 7 + 13, W, **k)
            fd = cards[0][0] if cards else 999; first.append(fd); n.append(len(cards)); e0.append(a); e1.append(b); end.append(cards[-1][2] if cards else 0)
            if abs(t0) >= .15: far.append(fd)
            if cards: wrong += (cards[0][2] < 0) != (cards[0][3] < 0)
            turn += any((y[2] - y[1]) * (x[2] - x[1]) < 0 for x, y in zip(cards, cards[1:]))
        by = lambda v: '/'.join(f'{100*sum(x <= 7*w for x in v)/max(1, len(v)):.0f}' for w in (4, 6, 8, 12, W)) + '%'
        print(f'{name} | {by(first)} | {by(far)} of {len(far)} | {st.mean(n):.1f}, {100*turn/N:.0f}% | {wrong} of {sum(x < 999 for x in first)} | {100*st.mean(e0):.0f}%, {100*st.mean(e1):.0f}% | {100*med(end):+.0f}, {100*min(end):+.0f}, {100*max(end):+.0f}%', flush=True)
