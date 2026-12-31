import json, math, random
from analiz import *
from ek import rule_D
out={}
for name in MAPS:
    path=os.path.join(D,name+".json")
    s=Map(name); g=s.g
    fields=[[g.dijkstra(i) for i in s.si[t]] for t in range(4)]
    allsp=[p for t in s.spawns for p in t]
    cand=[]
    for i in s.comp:
        x,z=i%g.w,i//g.w
        if not (1<=x<g.w-1 and 1<=z<g.h-1): continue
        nb=[(z+dz)*g.w+x+dx for dx in (-1,0,1) for dz in (-1,0,1)]
        if any(g.wall[j] for j in nb) or max(abs(g.hs[j]-g.hs[i]) for j in nb)>0.3: continue
        v=[sum(f[i] for f in fields[t])/len(fields[t]) for t in range(4)]
        px,pz=g.o[0]+x+0.5,g.o[1]+z+0.5
        if min(math.hypot(px-p[0],pz-p[2]) for p in allsp)<CARD_MIN: continue
        cand.append((max(v)-min(v),px,pz,g.hs[i]))
    cand.sort()
    lim = 10.0 if sum(c[0]<=10 for c in cand)>=20 else 18.0
    zone=[c for c in cand if c[0]<=lim]
    picks=[]
    for c in zone:
        if all(math.hypot(c[1]-p[1],c[2]-p[2])>=6 for p in picks): picks.append(c)
        if len(picks)>=6: break
    xs=[c[1] for c in zone]; zs=[c[2] for c in zone]
    # yeni noktalarla deneme (yalniz kart)
    base=json.load(open(path))
    m=dict(base); m["cards"]=base["cards"]+[[p[1],p[3],p[2],f"Yeni{k}"] for k,p in enumerate(picks)]
    json.dump(m,open(os.path.join(D,"_tmp_yeni.json"),"w"))
    s2=Map("_tmp_yeni")
    res={}
    for n in (1,3):
        allpl=s2.placements(n)
        pool,dr=rule_D(s2,n,(0,1,2,3),allpl,random.Random(3),tol=8.0)
        a=new_acc(); stats(s2,dr,(0,1,2,3),a); f=fin(a)
        res[n]={"kart":f["kart"]["m"],"rota":f["rota"]["m"],"fav":f["rota"]["fav"],"pool":len(pool),"cards":len({c for p in pool for c in p[1]}),"doors":len({p[0] for p in pool})}
    out[name]={"lim":lim,"zone_x":[min(xs),max(xs)],"zone_z":[min(zs),max(zs)],"points":[(round(p[1],1),round(p[2],1),round(p[0],1)) for p in picks],"after":res}
    print(name, out[name]["zone_x"], out[name]["zone_z"], "lim",lim, "\n   noktalar(x,z,fark)",out[name]["points"])
    for n in (1,3):
        r=res[n]; print(f"   {n}k4t sonrasi: kart d{r['kart']:.1f} rota d{r['rota']:.1f} fav {'/'.join(str(round(v)) for v in r['fav'])} havuz {r['pool']} kart {r['cards']} kapi {r['doors']}")
os.remove(os.path.join(D,"_tmp_yeni.json"))
json.dump(out,open(os.path.join(D,"sonuc_yeni.json"),"w"),indent=1)
