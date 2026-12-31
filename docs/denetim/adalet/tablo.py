import json, random
from analiz import *
from ek import rule_D
a=json.load(open(os.path.join(D,"sonuc.json"))); b=json.load(open(os.path.join(D,"sonuc_ek.json")))
L=["harita;mod;kural;yerlesim;farkli_kart;farkli_cikis;kart_yakin;kart_uzak;kart_fark_m;kart_fark_s;kart_>1.5;kart_>2;rota_yakin;rota_uzak;rota_fark_m;rota_fark_s;rota_>1.5;rota_>2;cikis_fark_m;en_yakin_M/K/Y/S"]
for name in MAPS:
    s=Map(name)
    for n in (1,3):
        allpl=s.placements(n)
        for pl in (4,2):
            key=f"{n}k{pl}t"
            sets=[(0,1,2,3)] if pl==4 else PAIRS
            pools=[rule_D(s,n,T,allpl,random.Random(3))[0] for T in sets]
            nc=min(len({c for p in P for c in p[1]}) for P in pools); nd=min(len({p[0] for p in P}) for P in pools)
            today=s.draws_today(n)
            for rl,x,cnt,c,dd in (("bugun",a[name]["modes"][key]["today"],a[name]["modes"][key]["today"]["placements"],len({c for p in today for c in p[1]}),len({p[0] for p in today})),("D",b[name][key],b[name][key]["placements"],nc,nd)):
                k,r,e=x["kart"],x["rota"],x["cikis"]
                L.append(";".join(str(v) for v in [name,key,rl,cnt,c,dd]+[round(k['near']),round(k['far']),round(k['m']),round(k['sec'],1),round(k['r15']),round(k['r2']),round(r['near']),round(r['far']),round(r['m']),round(r['sec'],1),round(r['r15']),round(r['r2']),round(e['m'])]+["/".join(str(round(f)) for f in r['fav'])]))
open(os.path.join(D,"tablo.csv"),"w").write("\n".join(L))
for l in L:
    f=l.split(";")
    print(f[0],f[1],f[2],"n",f[3],"kart/cikis",f[4],f[5],"| kart",f[8],f[9]+"s",f[10]+"/"+f[11],"| rota",f[14],f[15]+"s",f[16]+"/"+f[17],"| cikis",f[18],"|",f[19])
