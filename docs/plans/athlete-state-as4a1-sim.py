# AS4a-1, the rule as the plan (v4) states it, on simulated users. python3 athlete-state-as4a1-sim.py [users a row]
import math, random, statistics as st, sys
med = st.median

def user(seed, ld, wd, under=.1, skip=.05, noise=.7, fsd=.10, cyc=False, water=1.0, miss=.1, half=.05, pace=.005,
         days=84, weekend=0.0, weekdays_only=False, fast=(), step=None, act=None, drift=0.0, off=0.0, hide=False, vary=.15, small=False):
    """One user: f = the formula's burn, the weekday of day 0 (0 = Monday); lists by day: weigh-ins, logged food days, the logged calories that hold the weight."""
    r = random.Random(seed); g = lambda: r.gauss(0, 1)
    male = (not cyc) and r.random() < .5
    w = 65 + r.random() * 35 if male else 52 + r.random() * 33
    if small: male, w = False, 45 + r.random() * 12
    bmr = 10 * w + 6.25 * (172 if male else 159) - 140 + (5 if male else -161) - 50
    f = bmr * (1.2 if small else 1.55) - 100
    target = max(1500 if male else 1200, f - w * pace * 1100)
    b0 = f * (1 + off + fsd * g()); w0 = w; adh = .05 * g(); uf = under * (.6 + .8 * r.random())
    ph = r.random() * 6.283; per = r.uniform(25, 33)
    A = water * (.5 + r.random()) * (f - target) / 500; tau = r.uniform(4, 8); start = r.randrange(7)
    ins, food, hold = [None] * days, [None] * days, [0.0] * days
    for d in range(days):
        wk = (d + start) % 7; sat = wk >= 5
        logs = (not sat) if weekdays_only else r.random() < ld / 7
        i = target * (1 + adh + (0 if logs else skip) + (weekend if sat else 0) + vary * g())
        if wk in fast: i = target * .3
        i = max(400, i); b = (b0 + 22 * (w - w0)) * (1 - drift * d / days) * (act[1] if act and d >= act[0] else 1)
        if logs and not (hide and i > 1.15 * target):
            lk = i * (1 - uf) * (1 if r.random() > miss else 1 - r.choice([.25, .33, .33]))
            if r.random() < half: lk = i * (1 - uf) * r.uniform(.3, .45)
            food[d] = (lk, sat)
        w += (i - b) / 7700
        if r.random() < wd / 7:
            ins[d] = round(w - A * (1 - math.exp(-d / tau)) + (.6 * math.sin(6.283 * d / per + ph) if cyc else 0)
                           + (step[1] if step and d >= step[0] else 0) + noise * g(), 1)
        hold[d] = b * (1 - uf)
    return f, start, ins, food, hold

def read(ins, food, d, windows=(56, 42, 28)):
    """'more' | 'fast' | 'unfit' | (kcal, error, days)"""
    fast = False
    for n in windows:
        s, h = d - n + 1, n // 2
        a = [(x, ins[x]) for x in range(max(0, s), max(0, s + h)) if ins[x]]
        b = [(x, ins[x]) for x in range(max(0, s + h), d + 1) if ins[x]]
        fa = [food[x] for x in range(max(0, s), max(0, s + h)) if food[x]]
        fb = [food[x] for x in range(max(0, s + h), d) if food[x]]
        lo = fa + fb; we = [k for k, sat in lo if sat]; wd = [k for k, sat in lo if not sat]
        if min(len(a), len(b)) < 4 or min(len(fa), len(fb)) < 6 or len(lo) < 14 or len(we) < 2 or len(wd) < 2 or d - b[-1][0] > 7: continue
        ca, cb = med([x for x, _ in a]), med([x for x, _ in b]); gap = cb - ca
        if gap < 10: continue
        ma, mb = med([k for _, k in a]), med([k for _, k in b]); rate = (mb - ma) / gap
        if abs(rate) * 7 > .015 * mb: fast = True; continue
        kcal = (5 * st.mean(wd) + 2 * st.mean(we)) / 7 - rate * 7700
        sc = lambda v, c, m: sum((k - (m + rate * (x - c))) ** 2 for x, k in v) / (len(v) - 1)
        ew = 1.25 * math.sqrt(sc(a, ca, ma) / len(a) + sc(b, cb, mb) / len(b)) / gap * 7700
        pooled = (sum((k - st.mean(wd)) ** 2 for k in wd) + sum((k - st.mean(we)) ** 2 for k in we)) / (len(lo) - 2)
        ef = math.sqrt(pooled * ((5 / 7) ** 2 / len(wd) + (2 / 7) ** 2 / len(we)))
        err = math.sqrt(ew ** 2 + ef ** 2 + (kcal * .12 * (14 / gap) ** 1.5) ** 2)
        # a day under half of the middle one is a low day or an unfinished one: the range spans both readings
        cut = .5 * med([k for k, _ in lo]); full = lambda v: st.mean([k for k in v if k >= cut] or v)
        up = (5 * (full(wd) - st.mean(wd)) + 2 * (full(we) - st.mean(we))) / 7 / 2
        kcal, err = kcal + up, err + up
        if kcal + max(err, .10 * kcal) < 800 or kcal > 6000: return 'unfit'
        if err > kcal / 3: continue
        return kcal, err, n
    return 'fast' if fast else 'more'

def week(ins, food, start, d):
    """The reading of this Monday while there is one, else today's."""
    m = d - (d + start) % 7
    if m >= 0:
        r = read(ins, food, m)
        if not isinstance(r, str): return r
    return read(ins, food, d)

def shown(k, e):
    h = max(e, .10 * k); return round((k - h) / 100) * 100, round((k + h) / 100) * 100

ROWS = {
 'logs 7, weighs 7': dict(ld=7, wd=7, noise=.6), 'logs 5, weighs 3': dict(ld=5, wd=3), '  with a cycle': dict(ld=5, wd=3, cyc=True, noise=.6),
 'logs 4, weighs 2': dict(ld=4, wd=2), 'logs 3, weighs 1': dict(ld=3, wd=1), 'fastest pace': dict(ld=5, wd=3, pace=.0075, water=1.5),
 'maintains, +20% weekends': dict(ld=5, wd=3, pace=0, weekend=.2), '  logs weekdays only': dict(ld=5, wd=3, pace=0, weekend=.2, weekdays_only=True),
 'gains': dict(ld=5, wd=3, pace=-.0025), 'one day in seven half logged': dict(ld=5, wd=3, half=.15), 'one in three half logged': dict(ld=5, wd=3, half=.30), 'one fast day a week': dict(ld=6, wd=3, fast=(1,)), 'two fast days a week': dict(ld=6, wd=3, fast=(1, 4)),
 'logs 60% of the food': dict(ld=5, wd=3, under=.4), 'does not log big days': dict(ld=6, wd=3, hide=True), 'formula 20% high': dict(ld=5, wd=3, off=-.2), 'women of 45 to 57 kg, desk job': dict(ld=5, wd=3, small=True),
 'creatine, +1.5 kg day 40': dict(ld=5, wd=3, step=(40, 1.5)), 'moves 15% less from day 42': dict(ld=5, wd=3, act=(42, .85)), 'burn falls 10% in 12 weeks': dict(ld=5, wd=3, drift=.1)}

if __name__ == '__main__':
    N = int(sys.argv[1]) if len(sys.argv) > 1 else 600
    print('user | first range day: middle, one in ten later | half-width shown, holds, centre off | day 56: half-width, holds, off | no number at day 56: more/fast/unfit | an end moves 100+, 300+ (share of days)')
    for name, k in ROWS.items():
        first, F, L, none, moves = [], [], [], {'more': 0, 'fast': 0, 'unfit': 0}, []
        for u in range(N):
            f, start, ins, food, hold = user(u * 7 + 13, **k); fd = None; last = None
            for d in range(13, 56):
                r = week(ins, food, start, d)
                if isinstance(r, str): last = None; continue
                lo, hi = shown(*r[:2])
                if fd is None: fd = d + 1; F.append(((hi - lo) / 2 / r[0], lo <= hold[d] <= hi, r[0] / hold[d] - 1))
                if last: moves.append(max(abs(lo - last[0]), abs(hi - last[1])))
                last = (lo, hi)
            if isinstance(r, str): none[r] += 1
            else: lo, hi = shown(*r[:2]); L.append(((hi - lo) / 2 / r[0], lo <= hold[55] <= hi, r[0] / hold[55] - 1))
            first.append(fd or 999)
        q = lambda p: (lambda x: 'after 56' if x == 999 else x)(sorted(first)[int(p * N)])
        c = lambda v: f'±{100*med([x[0] for x in v]):.0f}% {100*st.mean([x[1] for x in v]):.0f}% {100*st.mean([x[2] for x in v]):+.0f}%' if v else '-'
        mv = lambda t: f'{100*sum(x >= t for x in moves)/len(moves):.0f}%' if moves else '-'
        print(f'{name} | {q(.5)}, {q(.9)} | {c(F)} | {c(L)} | ' + '/'.join(f'{100*none[x]/N:.0f}' for x in ('more', 'fast', 'unfit')) + f' | {mv(100)}, {mv(300)}', flush=True)
