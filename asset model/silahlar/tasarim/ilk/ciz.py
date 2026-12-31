import subprocess,sys,os
from concurrent.futures import ThreadPoolExecutor
DEF='''<defs>
<filter id="b" x="-5%" y="-5%" width="110%" height="110%" color-interpolation-filters="sRGB"><feGaussianBlur in="SourceAlpha" stdDeviation="7" result="h"/>
<feDiffuseLighting in="h" surfaceScale="7" diffuseConstant="1.05" lighting-color="#fff" result="d"><feDistantLight azimuth="262" elevation="58"/></feDiffuseLighting>
<feSpecularLighting in="h" surfaceScale="6" specularConstant=".35" specularExponent="16" lighting-color="#fff" result="s"><feDistantLight azimuth="262" elevation="50"/></feSpecularLighting>
<feComposite in="SourceGraphic" in2="d" operator="arithmetic" k1="1.12" result="l"/><feComposite in="l" in2="s" operator="arithmetic" k2="1" k3=".55" result="m"/>
<feComposite in="m" in2="SourceAlpha" operator="in"/></filter>
<filter id="n" x="-5%" y="-5%" width="110%" height="110%" color-interpolation-filters="sRGB"><feGaussianBlur in="SourceAlpha" stdDeviation="2.2" result="h"/>
<feDiffuseLighting in="h" surfaceScale="3" diffuseConstant="1.1" lighting-color="#fff" result="d"><feDistantLight azimuth="262" elevation="58"/></feDiffuseLighting>
<feComposite in="SourceGraphic" in2="d" operator="arithmetic" k1="1.1" result="l"/><feComposite in="l" in2="SourceAlpha" operator="in"/></filter></defs>'''
o=[]
def poly(pts,c,r=10,f='b',holes=()):
    # köşeleri yuvarlatılmış çokgen
    def path(p,r):
        n=len(p);d=''
        for i in range(n):
            a,b,q=p[i-1],p[i],p[(i+1)%n]
            la=max(1e-6,((a[0]-b[0])**2+(a[1]-b[1])**2)**.5);lq=max(1e-6,((q[0]-b[0])**2+(q[1]-b[1])**2)**.5)
            k=min(r,la/2,lq/2)
            s=(b[0]+(a[0]-b[0])*k/la,b[1]+(a[1]-b[1])*k/la);e=(b[0]+(q[0]-b[0])*k/lq,b[1]+(q[1]-b[1])*k/lq)
            d+=('M' if i==0 else 'L')+f'{s[0]:.1f} {s[1]:.1f}Q{b[0]} {b[1]} {e[0]:.1f} {e[1]:.1f}'
        return d+'Z'
    d=path(pts,r)+''.join(path(h,hr) for h,hr in holes)
    o.append(f'<path d="{d}" fill="{c}" fill-rule="evenodd" stroke="#17191b" stroke-width="2.5" filter="url(#{f})"/>')
def box(x,y,w,h,c,r=8,f='b'): poly([(x,y),(x+w,y),(x+w,y+h),(x,y+h)],c,r,f)
def slot(x,y,w,h,c='#1b1d1f',r=6): o.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{c}" stroke="#0e0f10" stroke-width="2"/><path d="M{x+r} {y+h+1.5}h{w-2*r}" stroke="#fff" stroke-opacity=".22" stroke-width="2"/>')
def line(*p,w=2.5): o.append('<polyline points="'+' '.join(f'{a},{b}' for a,b in p)+f'" fill="none" stroke="#111315" stroke-opacity=".75" stroke-width="{w}"/>'+'<polyline points="'+' '.join(f'{a},{b+2.5}' for a,b in p)+'" fill="none" stroke="#fff" stroke-opacity=".13" stroke-width="2"/>')
def bolt(x,y,r=8): o.append(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#3a3d40" stroke="#131516" stroke-width="2.5"/><path d="M{x-r*.5} {y}h{r}" stroke="#131516" stroke-width="2.5"/>')
def trigger(x,y,c='#2e3133',w=120,h=72):
    poly([(x,y-8),(x+w,y-8),(x+w,y+h*.7),(x+w-22,y+h),(x+26,y+h),(x,y+h*.6)],c,16,'n',[([(x+13,y+2),(x+w-13,y+2),(x+w-13,y+h*.62),(x+w-28,y+h-13),(x+32,y+h-13),(x+13,y+h*.5)],10)])
    o.append(f'<path d="M{x+42} {y}q16 26 4 {h*.66}q22 -14 16 -{h*.66}z" fill="#24272a" stroke="#101112" stroke-width="2"/>')
def grip(x,y,c='#2f3235',w=84,h=190,s=44):
    poly([(x,y),(x+w+16,y),(x+w-4,y+48),(x+w-s,y+h),(x-s-4,y+h-14),(x+4,y+60)],c,14)
    for i in range(6): line((x-6-i*6,y+74+i*17),(x+w-22-i*6,y+80+i*17),w=3)
B='#33373b';G='#53585d';K='#26292c'
def tank():
    box(1240,424,60,70,G,6)
    poly([(840,384),(1250,384),(1262,398),(1262,512),(1250,526),(840,526)],'#4a4f54',8)
    for r in range(2):
        for i in range(8): slot(872+i*46+r*20,404+r*56,30,34,r=8)
    poly([(1290,392),(1440,392),(1462,412),(1462,504),(1440,524),(1290,524)],B,8)
    for i in range(3): slot(1322+i*42,412,22,92,r=4)
    poly([(850,512),(1170,512),(1140,582),(880,582)],K,10)
    for i in range(6): line((912+i*40,530),(904+i*40,568),w=4)
    poly([(70,410),(250,396),(430,396),(430,520),(330,540),(110,640),(70,640)],B,16)
    box(44,400,42,250,K,12); line((120,440),(380,425)); line((130,600),(330,515))
    grip(400,520)
    trigger(490,528)
    poly([(400,350),(850,350),(884,382),(884,530),(400,530),(376,500),(376,380)],'#3d4246',10)
    poly([(430,372),(610,372),(628,390),(628,440),(430,440)],G,8); poly([(650,372),(846,372),(860,388),(860,508),(650,508)],G,8)
    for x,y in [(448,388),(608,424),(448,424),(670,392),(840,392),(670,488),(840,488)]: bolt(x,y,7)
    slot(690,410,130,40,r=8); line((400,480),(640,480))
    poly([(620,530),(880,530),(900,556),(900,740),(868,770),(640,770),(608,740),(608,548)],'#3b4043',12)
    poly([(640,566),(868,566),(868,734),(850,748),(658,748),(640,734)],'#4b5155',10); o.append('<rect x="640" y="640" width="228" height="22" fill="#b5822f" filter="url(#n)"/>')
    for i in range(3): line((700+i*54,672),(700+i*54,732),w=4)
    poly([(470,318),(800,318),(816,352),(454,352)],K,6)
    for i in range(9): slot(490+i*35,324,16,16,r=3)
def visioner():
    O='#5b614a';D='#34383a'
    box(1200,440,180,34,G,6); box(1372,428,74,58,D,8)
    for i in range(2): slot(1388+i*26,438,12,38,r=3)
    poly([(820,398),(1190,404),(1222,424),(1222,494),(1190,514),(820,520)],D,8)
    for i in range(6): poly([(880+i*52,426),(912+i*52,426),(900+i*52,492),(868+i*52,492)],'#17191a',5,'n')
    poly([(840,500),(1140,500),(1110,552),(870,552)],O,10)
    poly([(60,392),(130,384),(450,400),(450,440),(240,452),(130,600),(60,620)],D,12,'b',[([(112,424),(210,434),(118,552),(104,550)],10)])
    box(40,384,34,244,K,10)
    grip(420,510,D); trigger(508,516,D)
    poly([(400,392),(470,362),(820,362),(862,398),(862,512),(640,532),(410,522),(384,490),(384,410)],O,10)
    poly([(480,384),(780,384),(816,414),(740,446),(500,446),(464,416)],'#6b7158',8); slot(600,462,150,34,r=6)
    line((640,532),(680,450),(850,450)); bolt(430,480,7); bolt(800,480,7)
    poly([(650,528),(772,522),(772,690),(756,712),(664,712),(650,696)],D,8); [line((676,560+i*38),(746,560+i*38),w=4) for i in range(4)]
    poly([(500,330),(560,296),(850,296),(906,330),(906,366),(500,366)],D,8)
    poly([(850,306),(898,334),(898,356),(850,356)],'#14272b',5,'n')
    o.append('<rect x="600" y="322" width="190" height="10" rx="5" fill="#37e0d2"/><rect x="600" y="322" width="190" height="10" rx="5" fill="none" stroke="#0f5f5a" stroke-width="2"/>')
def runner():
    L='#a9aeb2';D='#2b2e31'
    box(1150,436,110,38,G,6); poly([(1240,428),(1256,418),(1330,418),(1346,434),(1346,476),(1330,492),(1256,492),(1240,482)],D,6)
    for i in range(2): slot(1262+i*34,434,18,42,r=4)
    poly([(170,396),(440,396),(440,424),(218,424),(218,560),(250,600),(196,600),(170,566)],D,10); box(146,384,36,230,K,10)
    grip(470,520,D); trigger(558,526,D)
    poly([(690,520),(800,520),(860,790),(850,806),(760,806),(748,792)],D,10)
    for i in range(5): line((722+i*11,570+i*44),(806+i*11,566+i*44),w=4)
    poly([(420,384),(480,344),(820,350),(1170,412),(1170,494),(960,520),(850,536),(440,530),(420,500)],D,12)
    poly([(462,392),(500,366),(810,370),(1040,412),(1010,440),(830,444),(800,470),(470,470)],L,12)
    poly([(480,486),(660,486),(680,516),(480,516)],L,6,'n')
    poly([(880,460),(1130,436),(1146,478),(960,504),(890,508)],L,10)
    poly([(890,510),(1090,490),(1070,540),(1010,548),(1002,600),(966,600),(950,550),(900,548)],D,10)
    slot(600,398,170,34,r=8); bolt(500,444,7); bolt(1100,460,6)
    poly([(560,322),(760,322),(776,352),(544,350)],K,6); box(570,300,34,30,K,5,'n'); box(716,300,34,30,K,5,'n')
    for a in [(520,380,560,384),(880,404,930,412),(690,456,740,458)]: o.append(f'<path d="M{a[0]} {a[1]}L{a[2]} {a[3]}" stroke="#6d7276" stroke-width="2"/>')
def sniper():
    T='#a88f68';D='#33373a'
    poly([(820,424),(1370,430),(1370,470),(820,476)],D,5); line((840,440),(1360,444)); 
    poly([(1360,414),(1470,404),(1486,418),(1486,482),(1470,496),(1360,486)],D,6)
    for i in range(3): poly([(1384+i*32,420),(1400+i*32,420),(1392+i*32,480),(1376+i*32,480)],'#141617',3,'n')
    poly([(56,420),(300,420),(420,440),(420,500),(270,520),(120,600),(56,600)],T,14,'b',[([(120,466),(280,466),(300,482),(240,500),(140,548),(120,540)],10)])
    box(34,408,34,204,K,10); poly([(140,388),(320,388),(336,424),(126,424)],D,10)
    grip(420,506,'#7d6a4c'); trigger(508,512,D)
    poly([(390,424),(470,404),(860,404),(1120,420),(1140,440),(1130,500),(860,520),(720,520),(400,520),(380,490)],T,12)
    for i in range(4): poly([(880+i*62,446),(920+i*62,446),(908+i*62,484),(868+i*62,484)],'#2a251c',6,'n')
    slot(610,424,170,30,r=8); poly([(560,446),(590,446),(604,500),(590,520),(570,514),(574,494)],G,8,'n')
    poly([(690,516),(800,516),(792,574),(700,574)],D,8); line((480,484),(840,484)); bolt(450,470,7); bolt(830,470,7)
    box(560,366,44,44,D,5); box(780,366,44,44,D,5)
    poly([(470,296),(500,282),(700,282),(720,268),(900,268),(930,280),(930,372),(900,382),(720,382),(700,370),(500,370),(470,356)],D,8)
    poly([(900,262),(972,250),(972,398),(900,390)],K,6); box(640,254,54,32,G,6,'n'); box(520,300,150,46,'#454a4d',8); line((740,300),(880,300)); line((740,350),(880,350))
def bicak():
    poly([(600,440),(1180,440),(1330,470),(1440,560),(1300,600),(1180,612),(600,612)],'#4c5257',6)
    poly([(600,574),(1180,572),(1310,556),(1440,560),(1300,600),(1180,612),(600,612)],'#c9ced2',4,'n')
    poly([(660,476),(1130,476),(1170,492),(1130,506),(660,506)],'#34393d',8,'n')
    poly([(566,402),(606,402),(618,430),(618,628),(598,664),(566,664)],G,10)
    poly([(150,446),(300,430),(440,444),(570,436),(570,618),(440,612),(300,634),(150,612)],'#25282a',22)
    for i in range(8): line((214+i*42,600),(250+i*42,458),w=6)
    poly([(84,440),(156,432),(156,626),(84,616)],G,10); bolt(120,528,12)
HEAD='<!doctype html><style>*{margin:0}body{background:#d5d6d7}</style>'
def main():
    jobs=[]
    for fn in (tank,visioner,runner,sniper,bicak):
        o.clear();fn();n=fn.__name__
        open(n+'.html','w').write(HEAD+f'<svg width="1536" height="1024" viewBox="0 0 1536 1024">{DEF}{"".join(o)}</svg>')
        jobs.append(n)
    cwd=os.getcwd()
    def shot(n): subprocess.run([r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe','--headless=new','--disable-gpu','--hide-scrollbars','--window-size=1536,1024',f'--user-data-dir={cwd}\\prof_{n}',f'--screenshot={cwd}\\{n}.png','file:///'+(cwd+'/'+n+'.html').replace('\\','/').replace(' ','%20')],capture_output=True,timeout=50)
    list(ThreadPoolExecutor(3).map(shot,jobs))
    h=HEAD+'<div style="display:grid;grid-template-columns:repeat(2,768px)">'+''.join(f'<img src="{n}.png" width="768">' for n in ['tank','visioner','runner','sniper','medic/medic','bicak'])+'</div>'
    open('hepsi.html','w').write(h)
    subprocess.run([r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe','--headless=new','--disable-gpu','--hide-scrollbars','--window-size=1536,1536',f'--user-data-dir={cwd}\\prof_h',f'--screenshot={cwd}\\hepsi.png','file:///'+(cwd+'/hepsi.html').replace('\\','/').replace(' ','%20')],capture_output=True,timeout=50)
main()
