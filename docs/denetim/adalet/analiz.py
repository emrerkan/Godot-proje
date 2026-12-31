import json, sys, math, random, heapq, itertools, os, collections
D = os.path.dirname(os.path.abspath(__file__))
MAPS = ["maze_v3","embassy_v3","quantum_v3","desert_v3","desert_v3_1","forest_v3","forest_v3_1","hospital_v3","subway_v3","warehouse_v3","port_v3"]
TEAMS = ["Mavi","Kirmizi","Yesil","Sari"]
R2 = math.sqrt(2)
VIS_SPEED = 8.0   # Visioner taban hizi (Player.CHARACTER_STATS)
DOOR_MIN, CARD_MIN, CARD_DOOR, CARD_SPACING = 25.0, 15.0, 22.0, 15.0
NDRAW = 20000

def walk_time(d, speed=VIS_SPEED):
    """WALK 0.455x, RUN 0.83x; 4 sn kosu, sonra 0.6 gecikme + 2 sn dolum (0.4 kilit) yuruyus, 1.6 sn kosu ..."""
    run, walk = speed*0.83, speed*0.455
    t, seg_t, seg_v = 0.0, 4.0, run
    while True:
        s = seg_t*seg_v
        if d <= s: return t + d/seg_v
        d -= s; t += seg_t
        if seg_v == run: seg_t, seg_v = 2.6, walk
        else: seg_t, seg_v = 1.6, run

class Grid:
    def __init__(s, m, jump=False):
        s.w, s.h, s.cell = m["w"], m["h"], m["cell"]; s.o = m["origin"]
        wall = m["wall"][:]
        hs = m["heights"]; nb = m["nav_block"] or [0]*len(wall); sw = m["scanwall"]
        if jump:  # yalniz NAV_STEP_MAX yuzunden kapali hucreleri ac, 1.2 m'ye kadar basamak gecilir
            wall = [1 if (nb[i] or sw[i]) else 0 for i in range(len(wall))]
            # kaya engelleri: nav'da kapali ama basamak kuraliyla aciklanamayan hucreler kapali kalir
            for i,v in enumerate(m["wall"]):
                if v and not wall[i] and not s._step_blocked(hs, nb, i): wall[i] = 1
        s.wall = wall; s.hs = hs; s.jump = jump
    def _step_blocked(s, hs, nb, i):
        x, z = i % s.w, i // s.w
        for dx,dz in ((1,0),(-1,0),(0,1),(0,-1)):
            nx,nz = x+dx, z+dz
            if 0<=nx<s.w and 0<=nz<s.h:
                j = nz*s.w+nx
                if not nb[j] and hs[i]-hs[j] > 0.75: return True
        return False
    def idx(s, px, pz):
        x = min(max(int(math.floor((px-s.o[0])/s.cell)),0), s.w-1)
        z = min(max(int(math.floor((pz-s.o[1])/s.cell)),0), s.h-1)
        return x, z
    def nearest_open(s, px, pz, comp=None):
        x, z = s.idx(px, pz)
        ok = lambda i: not s.wall[i] and (comp is None or i in comp)
        if ok(z*s.w+x): return z*s.w+x
        for r in range(1, 13):
            best = None
            for dz in range(-r, r+1):
                for dx in range(-r, r+1):
                    if max(abs(dx),abs(dz)) != r: continue
                    nx,nz = x+dx, z+dz
                    if 0<=nx<s.w and 0<=nz<s.h and ok(nz*s.w+nx):
                        d = dx*dx+dz*dz
                        if best is None or d < best[0]: best = (d, nz*s.w+nx)
            if best: return best[1]
        return None
    def dijkstra(s, src):
        dist = [math.inf]*(s.w*s.h); dist[src] = 0.0; q = [(0.0, src)]
        W, H, wall = s.w, s.h, s.wall
        while q:
            d, i = heapq.heappop(q)
            if d > dist[i]: continue
            x, z = i % W, i // W
            for dx,dz,c in ((1,0,1),(-1,0,1),(0,1,1),(0,-1,1),(1,1,R2),(1,-1,R2),(-1,1,R2),(-1,-1,R2)):
                nx,nz = x+dx, z+dz
                if not (0<=nx<W and 0<=nz<H): continue
                j = nz*W+nx
                if wall[j]: continue
                if dx and dz and (wall[z*W+nx] or wall[nz*W+x]): continue
                nd = d + c*s.cell
                if nd < dist[j]: dist[j] = nd; heapq.heappush(q, (nd, j))
        return dist
    def main_component(s, seeds):
        best = set()
        seen = set()
        for sd in seeds:
            if sd in seen: continue
            dd = s.dijkstra(sd)
            comp = {i for i,v in enumerate(dd) if v < math.inf}
            seen |= comp
            if len(comp) > len(best): best = comp
        return best

def xz(a,b): return math.hypot(a[0]-b[0], a[2]-b[2])

def fair(points, spawns, mind):
    allsp = [p for t in spawns for p in t]
    out, best_d, best = [], -1.0, []
    for i,p in enumerate(points):
        d = min(xz(p,s) for s in allsp)
        if d >= mind: out.append(i)
        if d > best_d+0.5: best_d, best = d, [i]
        elif abs(d-best_d) <= 0.5: best.append(i)
    return out if out else best

def filter_door(cand, cards, door, need):
    if len(cand) <= need: return cand
    min_pool = min(len(cand), max(need*2, 4)); dist = CARD_DOOR
    while dist >= 6.0:
        out = [i for i in cand if xz(cards[i], door) >= dist]
        if len(out) >= min_pool: return out
        dist *= 0.75
    return cand

def pick(pool_in, cards, n, rng):
    pool = pool_in[:]; rng.shuffle(pool); ch = []; sp = CARD_SPACING
    while len(ch) < n and sp >= 1.0 and len(ch) < len(pool):
        for p in pool:
            if len(ch) >= n: break
            if p not in ch and all(xz(cards[p], cards[c]) >= sp for c in ch): ch.append(p)
        sp *= 0.7
    i = 0
    while len(ch) < n: ch.append(pool[i % len(pool)]); i += 1
    return tuple(sorted(ch))

class Map:
    def __init__(s, name, jump=False):
        m = json.load(open(os.path.join(D, name+".json")))
        s.name, s.m = name, m
        s.g = g = Grid(m, jump)
        s.spawns, s.cards, s.doors = m["spawns"], m["cards"], m["doors"]
        comp = g.main_component([g.nearest_open(t[0][0], t[0][2]) for t in s.spawns])
        s.comp = comp; s.snap_max = 0.0
        def snap(p):
            i = g.nearest_open(p[0], p[2], comp)
            cx = g.o[0]+(i%g.w+0.5)*g.cell; cz = g.o[1]+(i//g.w+0.5)*g.cell
            s.snap_max = max(s.snap_max, math.hypot(cx-p[0], cz-p[2]))
            return i
        s.ci = [snap(p) for p in s.cards]; s.di = [snap(p) for p in s.doors]
        si = [[snap(p) for p in t] for t in s.spawns]
        cf = {i: g.dijkstra(c) for i,c in enumerate(s.ci)}
        df = {i: g.dijkstra(c) for i,c in enumerate(s.di)}
        s.cf, s.df = cf, df
        s.sc = [[sum(cf[c][i] for i in si[t])/len(si[t]) for c in range(len(s.cards))] for t in range(4)]
        s.sd = [[sum(df[k][i] for i in si[t])/len(si[t]) for k in range(len(s.doors))] for t in range(4)]
        s.cd = [[df[k][s.ci[c]] for k in range(len(s.doors))] for c in range(len(s.cards))]
        s.cc = [[cf[a][s.ci[b]] for b in range(len(s.cards))] for a in range(len(s.cards))]
        s.si = si
        s.card_fair = fair(s.cards, s.spawns, CARD_MIN)
        s.door_fair = fair(s.doors, s.spawns, DOOR_MIN)
        s._route = {}
    def metrics(s, door, cs):
        """takim basina (spawn->kart, spawn->kart(lar)->cikis, spawn->cikis)"""
        key = (door, cs)
        r = s._route.get(key)
        if r is None:
            first, route, ex = [], [], []
            for t in range(4):
                first.append(sum(s.sc[t][c] for c in cs)/len(cs))
                best = math.inf
                for perm in itertools.permutations(cs):
                    d = s.sc[t][perm[0]] + sum(s.cc[a][b] for a,b in zip(perm, perm[1:])) + s.cd[perm[-1]][door]
                    best = min(best, d)
                route.append(best); ex.append(s.sd[t][door])
            r = s._route[key] = (first, route, ex)
        return r
    # --- bugunku cekilis
    def draws_today(s, n, N=NDRAW, seed=1):
        rng = random.Random(seed); out = []
        for _ in range(N):
            door = rng.choice(s.door_fair)
            pool = filter_door(s.card_fair, s.cards, s.doors[door], n)
            out.append((door, pick(pool, s.cards, n, rng)))
        return out
    # --- tum yerlesimler (kural adaylari: bugunku filtreleri gecen noktalar)
    def placements(s, n):
        out = []
        for door in s.door_fair:
            pool = filter_door(s.card_fair, s.cards, s.doors[door], n)
            sp = CARD_SPACING
            while True:
                combos = [c for c in itertools.combinations(sorted(pool), n)
                          if all(xz(s.cards[a], s.cards[b]) >= sp for a,b in itertools.combinations(c,2))]
                if combos or sp < 1: break
                sp *= 0.7
            out += [(door,c) for c in combos]
        return out

def spread(v, teams):
    a = [v[t] for t in teams]; return max(a)-min(a), max(a)/max(min(a),1.0)

def score(s, pl, teams):
    first, route, ex = s.metrics(*pl)
    # metre: rota farki (asil) + ilk kart farki + cikisa uzaklik farkinin yarisi
    return spread(route, teams)[0] + spread(first, teams)[0] + 0.5*spread(ex, teams)[0]

def diverse(ranked, k, n):
    """en iyiden basla; ayni kapi en cok ceil(k/3), ayni kart en cok ceil(k*n/3) kez"""
    md, mc = math.ceil(k/3), math.ceil(k*n/3)
    dc, cc, out = collections.Counter(), collections.Counter(), []
    for sc_, pl in ranked:
        if dc[pl[0]] >= md or any(cc[c] >= mc for c in pl[1]): continue
        out.append(pl); dc[pl[0]] += 1; cc.update(pl[1])
        if len(out) >= k: break
    return out

def rule_pool(s, n, teams, rule, all_pl):
    ranked = sorted((score(s,p,teams), p) for p in all_pl)
    if rule == "A8": return diverse(ranked, 8, n)
    if rule == "B12": return diverse(ranked, 12, n)
    if rule == "C":   # esik: en iyi + 8 m icindekiler, en az 10 farkli
        lim = ranked[0][0] + 8.0
        within = [p for sc_,p in ranked if sc_ <= lim]
        if len(within) >= 10: return within
        return diverse(ranked, 10, n)
    raise ValueError(rule)

def stats(s, draws, teams, acc):
    for pl in draws:
        first, route, ex = s.metrics(*pl)
        for name, v in (("kart", first), ("rota", route), ("cikis", ex)):
            a = [v[t] for t in teams]; lo, hi = min(a), max(a)
            x = acc[name]
            x["n"] += 1; x["near"] += lo; x["far"] += hi; x["m"] += hi-lo
            x["sec"] += walk_time(hi) - walk_time(lo)
            x["r15"] += hi > 1.5*lo; x["r2"] += hi > 2*lo
            win = [t for t in teams if v[t] <= lo+1.0]
            for t in win: x["fav"][t] += 1.0/len(win)
            for t in teams: x["sum"][t] += v[t]; x["cnt"][t] += 1

def new_acc():
    return {k: {"n":0,"near":0,"far":0,"m":0,"sec":0,"r15":0,"r2":0,"fav":[0]*4,"sum":[0]*4,"cnt":[0]*4} for k in ("kart","rota","cikis")}

def fin(acc):
    out = {}
    for k,x in acc.items():
        n = x["n"]
        out[k] = {"near":x["near"]/n, "far":x["far"]/n, "m":x["m"]/n, "sec":x["sec"]/n,
                  "r15":100*x["r15"]/n, "r2":100*x["r2"]/n, "fav":[100*f/n for f in x["fav"]],
                  "mean":[x["sum"][t]/x["cnt"][t] if x["cnt"][t] else 0 for t in range(4)]}
    return out

PAIRS = list(itertools.combinations(range(4),2))
RULES = ["A8","B12","C"]

def analyse(name, jump=False, rules=RULES):
    s = Map(name, jump)
    res = {"map": name, "n_cards": len(s.cards), "n_doors": len(s.doors), "card_fair": len(s.card_fair), "door_fair": len(s.door_fair),
           "snap_max": s.snap_max, "mean_spawn_card": [sum(s.sc[t])/len(s.sc[t]) for t in range(4)], "modes": {}}
    for n in (1,3):
        today = s.draws_today(n)
        allpl = s.placements(n)
        for players in (4,2):
            sets = [(0,1,2,3)] if players == 4 else PAIRS
            key = f"{n}k{players}t"; md = res["modes"][key] = {}
            acc = new_acc(); per = {}
            for T in sets:
                stats(s, today[::len(sets)], T, acc)
                if players == 2:
                    a = new_acc(); stats(s, today, T, a); per[f"{T[0]}{T[1]}"] = fin(a)["rota"]["m"]
            md["today"] = fin(acc); md["today"]["placements"] = len(set(today)); md["today"]["pairs"] = per
            for rule in rules:
                acc = new_acc(); per = {}; used = set(); cnts = []; dmin=99; cmin=99
                for T in sets:
                    pool = rule_pool(s, n, T, rule, allpl)
                    stats(s, pool*1, T, acc) if len(sets)==1 else stats(s, [pool[i % len(pool)] for i in range(max(len(pool),600))], T, acc)
                    used |= set(pool); cnts.append(len(pool))
                    dmin = min(dmin, len({p[0] for p in pool})); cmin = min(cmin, len({c for p in pool for c in p[1]}))
                    if players == 2:
                        a = new_acc(); stats(s, pool, T, a); per[f"{T[0]}{T[1]}"] = fin(a)["rota"]["m"]
                md[rule] = fin(acc); md[rule].update({"placements": min(cnts), "doors_min": dmin, "cards_min": cmin, "pairs": per})
    return s, res

if __name__ == "__main__":
    out = {}
    for name in MAPS:
        s, r = analyse(name)
        _, rj = analyse(name, jump=True, rules=[])
        r["jump"] = {k: v["today"] for k,v in rj["modes"].items()}
        out[name] = r
        t = r["modes"]["1k4t"]
        print(f"\n== {name}: kart {r['n_cards']}->{r['card_fair']}  cikis {r['n_doors']}->{r['door_fair']}  snap<={r['snap_max']:.1f}m  ort.spawn-kart " + "/".join(f"{v:.0f}" for v in r["mean_spawn_card"]))
        for key, md in r["modes"].items():
            for rule in ["today"]+RULES:
                x = md[rule]
                print(f"{key} {rule:5s} n={x['placements']:4d} | " + " | ".join(
                    f"{k} {x[k]['near']:.0f}-{x[k]['far']:.0f} d{x[k]['m']:.0f}m {x[k]['sec']:.1f}s >1.5 {x[k]['r15']:.0f}% >2 {x[k]['r2']:.0f}% fav " + "/".join(f"{f:.0f}" for f in x[k]['fav'])
                    for k in ("kart","rota","cikis")))
            j = r["jump"][key]
            print(f"{key} zipla | kart d{j['kart']['m']:.0f}m rota d{j['rota']['m']:.0f}m")
            if key.endswith("2t"):
                print("   cift rota farki today", {k:round(v) for k,v in md['today']['pairs'].items()}, "C", {k:round(v) for k,v in md['C']['pairs'].items()})
    json.dump(out, open(os.path.join(D,"sonuc.json"),"w"), indent=1)
