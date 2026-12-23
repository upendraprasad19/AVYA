"""AS5c-1: how often, and how soon, the swap-away card is raised.

A lift is planned n days a week for two years; each time the user swaps it out
with probability p, else does it. hist: 'none', or 'done' = a year of doing it
every time before that. Rule: swap days >= 3 and swap days > k * done days in
the trailing window (days). Prints: ever raised in two years, median week of
the first raise. Seed fixed; 2000 runs a cell.
"""
import random, statistics
random.seed(20261223)
RUNS = 2000


def run(n, p, hist, window, k):
    days = []  # (day, swapped)
    if hist == 'done':
        days = [(-7 * w + 3 * i, False) for w in range(52, 0, -1) for i in range(n)]
    lo = s = d = 0
    for _, sw in days:
        d += 1
    for w in range(104):
        for i in range(n):
            t = 7 * w + 3 * i
            sw = random.random() < p
            days.append((t, sw))
            s, d = s + sw, d + (not sw)
            while days[lo][0] <= t - window:
                s, d = s - days[lo][1], d - (not days[lo][1])
                lo += 1
            if s >= 3 and s > k * d:
                return w
    return None


for window in (84, 182, 365):
    for k in (1, 2):
        print(f'== window {window}, more than {k} x done')
        for hist in ('none', 'done'):
            for n in (1, 2):
                cells = []
                for p in (0.1, 0.2, 0.33, 0.5, 0.8):
                    r = [run(n, p, hist, window, k) for _ in range(RUNS)]
                    hit = [x for x in r if x is not None]
                    med = f'{statistics.median(hit):.0f}' if hit else '-'
                    cells.append(f'p={p}: {100 * len(hit) / RUNS:.1f}% wk {med}')
                print(f'  {n}/week, history {hist}: ' + ' | '.join(cells))
