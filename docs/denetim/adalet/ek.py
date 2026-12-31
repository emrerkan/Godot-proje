import json, math, random, itertools, collections
from analiz import *

def rule_D(s, n, T, allpl, rng, tol=10.0, minpool=24):
    ranked = sorted((score(s,p,T), p) for p in allpl)
    lim = ranked[0][0] + tol
    pool = [p for sc,p in ranked if sc <= lim]
    if len(pool) < minpool: pool = diverse(ranked, minpool, n)
    groups = {t: [] for t in T}
    for p in pool:
        route = s.metrics(*p)[1]
        groups[min(T, key=lambda t: route[t])].append(p)
    g = [v for v in groups.values() if v]
    return pool, [rng.choice(rng.choice(g)) for _ in range(600)]

def main():
    out = {}
    for name in MAPS:
        s = Map(name); o = out[name] = {}
        allsp = [p for t in s.spawns for p in t]
        print("\n==", name)
        for n in (1,3):
            allpl = s.placements(n)
            for players in (4,2):
                sets = [(0,1,2,3)] if players == 4 else PAIRS
                acc = new_acc(); cnt=[]; worst=0
                for T in sets:
                    pool, dr = rule_D(s, n, T, allpl, random.Random(3))
                    stats(s, dr, T, acc); cnt.append(len(pool))
                f = fin(acc); o[f"{n}k{players}t"] = f; o[f"{n}k{players}t"]["placements"] = min(cnt)
                print(f"D {n}k{players}t n>={min(cnt)} kart d{f['kart']['m']:.0f}m >1.5 {f['kart']['r15']:.0f}% | rota d{f['rota']['m']:.0f}m {f['rota']['sec']:.1f}s >1.5 {f['rota']['r15']:.0f}% >2 {f['rota']['r2']:.0f}% | cikis d{f['cikis']['m']:.0f}m >2 {f['cikis']['r2']:.0f}% | fav " + "/".join(str(round(x)) for x in f['rota']['fav']))
        # tek tek noktalarin farki
        def sp(tab, k, T): a=[tab[t][k] for t in T]; return max(a)-min(a)
        T4=(0,1,2,3)
        cs = sorted((round(sp(s.sc,c,T4)), s.cards[c][3]) for c in s.card_fair)
        ds = sorted((round(sp(s.sd,k,T4)), s.doors[k][3]) for k in s.door_fair)
        print(" 4t kart farklari", [c[0] for c in cs])
        print(" 4t cikis farklari", [c[0] for c in ds])
        print(" spawn merkezleri", [[round(sum(p[0] for p in t)/len(t)), round(sum(p[2] for p in t)/len(t))] for t in s.spawns])
        pairs_ok = {f"{a}{b}": (sum(sp(s.sc,c,(a,b))<=8 for c in s.card_fair), sum(sp(s.sd,k,(a,b))<=8 for k in s.door_fair)) for a,b in PAIRS}
        print(" cift basina <=8m (kart,cikis)", pairs_ok)
        good_c = sum(x[0]<=10 for x in cs); good_d = sum(x[0]<=10 for x in ds)
        print(f" 4t <=10m: kart {good_c}, cikis {good_d}")
        o["4t_card_spreads"]=cs; o["4t_door_spreads"]=ds; o["pairs_ok"]=pairs_ok
        # yeni nokta aramasi: 4 takima esit yuruyus, acik hucre (cevresi 3x3 bos)
        g = s.g
        fields = [[g.dijkstra(i) for i in s.si[t]] for t in range(4)]
        cand = []
        for i in s.comp:
            x,z = i%g.w, i//g.w
            if not (1<=x<g.w-1 and 1<=z<g.h-1): continue
            if any(g.wall[(z+dz)*g.w+x+dx] for dx in (-1,0,1) for dz in (-1,0,1)): continue
            if max(abs(g.hs[(z+dz)*g.w+x+dx]-g.hs[i]) for dx in (-1,0,1) for dz in (-1,0,1)) > 0.3: continue
            v = [sum(f[i] for f in fields[t])/len(fields[t]) for t in range(4)]
            px,pz = g.o[0]+x+0.5, g.o[1]+z+0.5
            md = min(math.hypot(px-p[0], pz-p[2]) for p in allsp)
            if md < CARD_MIN: continue
            cand.append((max(v)-min(v), round(px,1), round(pz,1), round(md), [round(a) for a in v], round(g.hs[i],1)))
        cand.sort()
        picks = []
        for c in cand:
            if c[0] > 10: break
            if all(math.hypot(c[1]-p[1], c[2]-p[2]) >= 15 for p in picks+[(0,q[0],q[2]) for q in []]) and \
               all(math.hypot(c[1]-s.cards[k][0], c[2]-s.cards[k][2]) >= 6 for k in range(len(s.cards))):
                picks.append(c)
            if len(picks) >= 8: break
        n10 = sum(c[0]<=10 for c in cand)
        print(f" acik hucrelerde 4t farki<=10m: {n10} hucre ({100*n10/max(1,len(cand)):.1f}%), en iyi {cand[0][0]:.1f}")
        print(" oneriler (fark, x, z, spawn'a en yakin kus ucusu, yol M/K/Y/S, zemin y):")
        for p in picks: print("   ", (round(p[0],1),)+p[1:])
        o["new_points"]=picks; o["cells10"]=n10
    json.dump(out, open("sonuc_ek.json","w"), indent=1)
if __name__ == '__main__':
    main()
