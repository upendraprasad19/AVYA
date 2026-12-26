# AS5c-2: how often the "one set fewer" card is raised. Per SET: on each trained
# day every planned set of a muscle is left out with chance r (the last sets of
# a lift; a lift with nothing done does not count). Four muscles on their own
# weekdays, attendance 0.85, 52 weeks. The bar, over 35 days: the muscle was
# trained on `days` days, at least `share` of its planned sets were left out, and
# that share is at least `lead` times the share of the other muscles together.
# Seeded. Run: python3 docs/plans/athlete-state-as5c2-sim.py
import random, statistics
DAYS = {1: [(0,), (1,), (3,), (4,)], 2: [(0, 3), (1, 4), (0, 3), (1, 4)]}

def left_out(sets, lifts, r):
    out = plan = 0
    for _ in range(lifts):
        done = sum(random.random() >= r for _ in range(sets))
        if done:
            plan += sets
            out += sets - done
    return out, plan

def run(per_week, rate, others, days, share, lead, n=1500):
    hit, first = 0, []
    for _ in range(n):
        logs = [[], [], [], []]
        for d in range(364):
            came = random.random() < 0.85
            for m, wd in enumerate(DAYS[per_week]):
                if came and d % 7 in wd:
                    logs[m].append((d, *left_out(3, 3 if per_week == 1 else 2,
                                                 rate if m == 0 else others)))
            w = [[x for x in l if d - x[0] < 35] for l in logs]
            o, p = sum(x[1] for x in w[0]), sum(x[2] for x in w[0])
            oo = sum(x[1] for l in w[1:] for x in l)
            op = sum(x[2] for l in w[1:] for x in l)
            if (sum(1 for x in w[0] if x[2]) >= days and p and o >= share * p
                    and (not op or o / p >= lead * oo / op)):
                hit += 1
                first.append(d // 7 + 1)
                break
    med = f"wk {statistics.median(first):g}" if first else "-"
    return f"{100 * hit / n:5.1f}% {med}"

if __name__ == '__main__':
    random.seed(20261223)
    for days, share, lead in [(4, .25, 2), (4, .30, 2)]:
        print(f"trained {days} days, {share:.0%} left out, {lead}x the others")
        for pw in (1, 2):
            for others in ('same', .05):
                print(f"  {pw} a week, others {others}:", " | ".join(
                    f"r={r}: {run(pw, r, r if others == 'same' else others, days, share, lead)}"
                    for r in (.05, .1, .15, .2, .3, .4)))
