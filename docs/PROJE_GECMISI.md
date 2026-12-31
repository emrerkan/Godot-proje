# TacticalDark — Proje Geçmişi ve Çalışma Notları (AI devir dosyası)

> **Yeni bir Claude/AI oturumu için:** Bu dosya, önceki sohbetlerde (Ekim 2026) alınan kararları, kullanıcının
> tercihlerini ve çalışma yöntemini taşır. Kod haritası → [../CLAUDE.md](../CLAUDE.md), teknik doküman →
> [../DOKUMANTASYON.md](../DOKUMANTASYON.md), oyun tasarımı → [../OYUN_TASARIM_DOKUMANI.md](../OYUN_TASARIM_DOKUMANI.md).
> Burada yazanlar o anki durumdur; koda dair iddiaları kullanmadan önce koddan doğrula.

---

## 1. Kullanıcı ve çalışma tercihleri

- Kullanıcı **Türkçe** yazar, cevaplar **Türkçe** olmalı.
- Oyunu Godot editöründe kendisi açıp test eder. Editör genelde **açıktır** (bkz. §4.1).
- İstekler genellikle oynanış hissi odaklıdır ("modern olsun", "gerçek hayattaki gibi"). Kullanıcı tasarım kararlarını
  bize bırakır ama sonucu görünce düzeltme ister. Belirsiz oynanış kararlarında (ör. uydunun neyi göstereceği)
  **önce sor**, sonra uygula.
- Geri dönüş örnekleri (kalıcı tercih olarak değerlendir):
  - Oda ayarları panel olarak değil, **sağ üstte ⚙ butonu → küçük modal, bulanık arka plan** olsun.
  - Ayar değişiklikleri **anında uygulanmasın**; taslak → **KAYDET / Kapat** düğmeleri.
  - Karakter seçiminde kamera **yakın** olsun (omuz/yüz görünsün).
  - Bacaklar hareket yönüne dönsün, nişan fareyi takip etsin (geri yürüyünce geri dönmesin).
  - Oyun içi sohbet sadece maç mesajlarını göstersin ve **~4.5 sn sonra sönsün**.
  - Uydu: tüm oyuncuları gösterir, kart/kapıyı GÖSTERMEZ; kart birinin üzerindeyse taşıyıcıyı işaretler.
- Lisansı belirsiz/ticari paketlerden (ör. Unreal "pak" build içinden) asset **çıkarmayı reddettik**. Kullanıcı bunun
  yerine kendi indirdiği Survivalist modelini ve Mixamo animasyonlarını ekledi.

## 2. Kronolojik özellik geçmişi (ne yapıldı)

1. **UI yenileme:** CharacterSelect → MainMenu (oda listesi, nick, oda kur, kodla katıl) → Lobby → HUD. Ortak tema `UITheme`
   (el feneri sarısı vurgu, koyu lacivert yüzeyler).
2. **Kodla katılırken çökme:** Geçersiz oda kodu ENet'e adres olarak gidiyordu → `NetworkManager.is_valid_address` kontrolü.
3. **Sohbet:** lobi + oyun içi, HERKES/TAKIM kanalları, sistem mesajları. **Crosshair** eklendi.
4. **Harita:** `asset model/Maze.obj` labirent olarak entegre edildi (`tools/maze_*.py`). Kart/kapı yalnızca yakına gelince görünür (`ProximityReveal`).
5. **Karakter modeli:** "Military Survivalist" FBX + doku paketi, karaktere göre kıyafet (`SurvivalistModel.OUTFITS`).
   Önceki "skinli karakterler" denemesi kullanıcı isteğiyle geri alındı.
6. **Animasyonlar:** UE Basic Demo Animations (Idle/Walk/Run/CrouchWalk/Death) + Mixamo tüfek klipleri, UE iskeletine bake
   (`tools/build_anim_library.gd`, `tools/retarget_lib.gd`). Üst gövde katmanı, omurga dönüşü, eldeki tüfek.
   Tüfek gövdenin solunda duruyordu (Mixamo AimIdle pozu) → namlu sapmasını ölçüp omurgaya geri besleyen düzeltme.
7. **Hareket:** varsayılan yürüyüş, Shift koşu (dayanıklılık), Ctrl çömelme (en fazla 3 sn, mermiler üstünden geçer).
   Dururken çömelme animasyonu için ayrı `CrouchIdle` klibi.
8. **Özel güçler:** labirent köşelerinde 5–10 sn ömürlü; Bomba, Sağlık, Uydu, Takım uydusu; tek slot, Q ile kullanma.
   Test modu F1–F5.
9. **Duvar lambaları:** sabit / titreyen / ölmekte olan lambalar, ışık huzmesi shader'ı.
10. **Oda sistemi:** host migration (host çıksa da oyun sürer), oda ayarları (harita, 2v2v2v2–5v5v5v5, şifre ekle/kaldır),
    kompakt takım kartları, ana menüde oda durumu/format/harita çipleri, ⚙ modal + taslak mantığı.
11. **Menü/lobi 3D arka planı:** ızgara zemin, fener ve tüfekle devriye gezen 5 asker, fareyi takip eden fener (`MenuBackground3D`).
12. **Dokümanlar:** `DOKUMANTASYON.md` (eski 2D sürümden baştan yazıldı) + `OYUN_TASARIM_DOKUMANI.md` (karakter/harita tasarımcıları için brif).
13. **Efektler + flaş bombası:** sağlıkta yeşil vinyet ve yeşil karakter parıltısı; hasarda miktara göre kırmızı vinyet ve
    herkesin gördüğü kırmızı parıltı; bombada yakınlığa göre kamera sarsıntısı; yeni **Flaş bombası** (hasarsız, görüş
    hattı ve bakış yönüne göre beyaz ekran, atanı ve takımını da etkiler). Test tuşu F6.
    *Not: derleme ve flaş sinyali headless test edildi; oyun içi görsel testi kullanıcı yapacak.*

14. **Host çıkınca hata:** migration sırasında peer null iken `is_host()` → "No multiplayer peer" hatası; `is_host()` artık peer yoksa false.
15. **Başlangıç gücü:** maç başında bir kez karaktere göre güç (Tank/Runner Bomba, Visioner Uydu, Sniper Flaş, Medic Sağlık).
    Medic sağlığı nişan aldığı yaralı takım arkadaşına da verebilir (diğerleri sadece kendine).
16. **XP / yükseltme sistemi (kalıcı profil):** Kullanıcı kararı: **kalıcı** (oyun Steam'de yayınlanacak, oyuncu profili olacak),
    yükseltmeler **karakter başına** (Sniper'ın hızı ≠ Tank'ın hızı), **ölünce korunur**. Uygulama: `scenes/profile/PlayerProfile.gd`
    (yerel `user://profile.cfg`), XP maç içinde yerel kazanılır (`GameManager.gain_xp`), ana menüde sol alttaki operatör kartında
    **PROFİL** butonu → bulanık arka planlı pencere (`UpgradePage.gd`). İlk sürümde oda sekmelerinin yanında "GELİŞTİR" sekmesiydi;
    kullanıcı: "orası oda arayıp oyun oynadığımız yer" → sekmelerden çıkarıldı, adı PROFİL oldu. karakter seçimi yükseltilmiş değerleri gösterir, oyun sonu ekranı kazanılan XP'yi gösterir.
    Ayrıntı ve bekleyen fikirler → §5.

17. **Profil konumu:** sekmeden çıkarıldı → sol alttaki operatör kartında PROFİL butonu + modal. Karakter seçiminde seviye rozeti (SV n, n/25).
18. **UI görsel kimlik yenilemesi "Sodyum & Gece Operasyonu"** ([SANAT_KITABI.md](SANAT_KITABI.md)): soğuk lacivert → grafit zemin,
    sodyum kehribarı vurgu, fosfor bilgi rengi, pah kırılmış köşeler, köşe braketleri, mono sayılar, takım sembolleri (●▲■◆),
    menü katmanına tarama çizgisi + gren. Kullanıcı `.claude/` içine bir "Claude Code Game Studios" şablonundan agent/rule/skill
    indirdi (İngilizce); Türkçe okuma kopyaları `docs/claude_turkce/` altında. Bu şablonun pek çok dosyası projede olmayan
    yapılara (`design/gdd/`, `production/`, `project.yaml`, diğer agent'lar) bağlı — bkz. `docs/claude_turkce/README.md`.

19. **Tam ekran ölçekleme:** project.godot'da stretch kapalıydı → UI tam ekranda küçük kalıp aralar açılıyordu. `UITheme._apply_scaling`
    kodla canvas_items + expand, taban 1152×648 (editör açık olduğundan project.godot yerine kod; #42'de 1920×1080'e geçildi).
    Kullanıcı: **asıl hedef ekran 1920×1080.** 3D kısımlar (menü arka planı, karakter önizlemeleri) mantıksal boyutta çizilip
    büyütüldüğü için bulanıktı → `SharpViewport.gd` ile gerçek pikselde. Karakter seçimi 648 yüksekliğe sığmıyordu (690) → sıkılaştırıldı.
    Hâlâ "bulanık" denince: kesirli ölçek (×1.67) → root `snap_2d_transforms/vertices_to_pixel`, font `HINTING_NORMAL` +
    `SUBPIXEL_POSITIONING_DISABLED` (UITheme._make_crisp), SharpViewport `TEXTURE_FILTER_NEAREST` (3D önizleme bilinear
    yeniden örnekleniyordu — en belirgin iyileşme bu). Kullanıcının ekranı 1920×1200, Windows ölçeği %100.
    Sonraki iyileştirme önerisi: sentetik kalın (embolden) yerine gerçek kalın font dosyaları (OFL lisanslı, ör. Barlow/Rajdhani).

20. **Başlangıç gücü anında + bildirimsiz:** 2 sn bekleme kaldırıldı — her peer `players` listesinden yerel hesaplar (RPC yok),
    "alındı" bandı gösterilmez ("direkt onlarda doğsun").
21. **Kapı kilidi:** kartı kapıya getirmek artık anında kazandırmaz. Kapı etrafında 3 m çember; taşıyıcı içinde 5 sn kalmalı,
    çıkarsa/ölürse sıfırlanır. Herkesin HUD'ında ilerleme çubuğu (rakiplere DURDUR uyarısı). Test: sahte taşıyıcıyla
    dışarı 0 / içeri 2 sn %40 / çıkınca 0 / toplam 5 sn → oyun biter.
    Fikir (uygulanmadı): rakip çemberdeyse kilit durur ("kontestli bölge"); ilerleme sıfırlanmak yerine yavaşça geri azalır.

22. **Test F7:** kart + kapı konumunu göster (minimap + 3D, sadece yerel, test modunda).
23. **"Yenile" odaları göstermiyordu:** aynı PC'de iki pencere → UDP 7778'i ilk pencere tutuyordu, diğerinin bind'ı sessizce
    başarısızdı; Yenile sadece listeyi yeniden çiziyordu. Çözüm: 7778-7781 port havuzu (host hepsine yayın yapar), başarısız
    bind tekrar denenir, Yenile dinlemeyi baştan kurar + görsel geri bildirim. Test: 2 dinleyici 7778/7779, ikisi de odayı gördü.

24. **UI v2 "Sis & Cam" (BF1 referansı):** kullanıcı kararları — vurgu "beyaz ana, kehribar az"; tüm ekranlar; **font şimdilik
    aynı, sonra düşünülecek (NOT ET)**. Saydam cam paneller, beyaz kenar/braket, beyaz sekmeler, cam düğmeler, küçük pah.
    Sis: ana menü/lobi (hacimsel sis + süzülen duman katmanı) + karakter seçimi duman katmanı; oyun içi **SİS BOMBASI** gücü
    (kullanıcı: "oyun içerisinde sis özel güç olarak alabilelim"). SANAT_KITABI.md v2'ye güncellendi.

25. **Sis bombası oyunu kasıp oyuncuyu attı:** aşırı overdraw (110 piksel-başı-ışıklı yarı saydam puf + proximity fade) +
    ilk kullanımda doku üretimi. Düzeltme: 34 büyük puf, köşe başı ışık, fade yok, doku önceden; ENet timeout 15-30 s.
    Ölçüm (1920×1080, 4 fener + 6 lamba): dumansız 178, 1 bulut 160, 2 bulut 141 FPS. Yeni görsel efektlerde iGPU'yu düşün,
    FPS'i `scratchpad` benzeri bir ölçüm betiğiyle doğrula.

26. **"F8'e basınca oyun kapandı":** çökme değil — Godot 4.4+ oyunu editörün içinde (Game sekmesi) çalıştırıyor ve **F8 = editörün
    "projeyi durdur" kısayolu**. Önceki "sis atınca oyundan attı" da büyük ihtimalle buydu. Test tuşları rakamlara taşındı
    (1-8). KURAL: oyun içi tuşlara F1/F5/F6/F7/F8 (ve F9-F12 debugger) atama.

27. **Sis bombası CS:GO tarzı:** kullanıcı "kare kare görünüyor, daha gerçekçi ve şiddetli olsun" → parçacıklar yerine hacimsel
    sis (FogVolume): opak, kenarsız, fener içinde saçılır; yarıçap 6 m, 15 sn. Hacimsel sis sadece duman varken açık.
    Detay sınırı: Godot froxel çözünürlüğü (project setting `rendering/environment/volumetric_fog/volume_size`, varsayılan 64) —
    artırılırsa daha kabarık kenar ama daha pahalı.

28. **İki pencereyle ana menüde ~1 dk sonra donma:** menü 3D arka planı pahalıydı (1080p iGPU tek pencere 73 FPS; arka plan
    kapalı 589). İki pencere = GPU tam yük + ısınma (ölçümler de ısındıkça düşüyor). Düzeltme: arka plan `RENDER_SCALE` 0.6
    (bilinear; FSR/FXAA bu GPU'da daha pahalı çıktı), MSAA kapalı, menüde hacimsel sis kapalı (`FOG_DENSITY` 0), asker fener
    gölgeleri kapalı, MenuOverlay fbm 4→3 oktav + 2. katman tek oktav, **odakta olmayan pencere 30 FPS** (NetworkManager
    `_notification`). Sonuç: tam menü ~73 → ~160 FPS (soğukken). Not: FPS ölçümlerini GPU soğukken ve art arda karşılaştırarak yap.

29. **Ayarlar ekranı:** GRAFİK (kalite profili, ekran modu, çözünürlük, VSync, FPS sınırı, 3D çözünürlük ölçeği, kenar
    yumuşatma, gölgeler, menü 3D arka planı, arayüz ölçeği), KONTROLLER (fare hassasiyeti — sanal nişangahla gerçekten
    çalışır, ekran sarsıntısı, tuş listesi), SES (4 kanal; oyunda henüz ses yok), OYUN (FPS göster). Ana menü + ESC menüsü.
    Bekleyen: tuş atama, renk körü modu, ses dosyaları.

30. **4 yeni harita** (Elçilik Kompleksi 3v3, Yeraltı Kuantum Labirenti 5v5, Çöl Kargo Uçağı Enkazı 5v5, Gece Orman Radar Üssü 4v4)
    — `ImportedMap.gd`. Kullanıcı kararları: takım boyutu haritanın ÜST SINIRI; otomatik duvar lambaları; yakındaki ağaç
    saydamlaşır; kapı tabelaları hepsi aynı (ipucu vermez). Rehberle farklar: WallLamps/PowerupPoints boş (üretiliyor),
    Harita 1/3'te kart kaidesi/kapı tabelası YOK (rehber var diyor), Pad_Team çarpışma almalı, 12 örnek kart modeli gizlenmeli.
    Bekleyen: haritalara özel ortam (glow ile neon parlaması, renk tonu), minimap kare haritalarda hafif basık (200×148 sabit).

31. **Yerden hafif yüksek zemine çıkamama** (Elçilik, Yeraltı, Orman): oyuncu çarpışması kutuydu → kapsül + basamak çıkma
    (0.42 m'ye kadar; 0.75 m kütük engel kalır). Test: 0.15/0.30/0.40 geçti, 0.75 durdu. **Çöl'de kapı sarı spawn dibinde**:
    spawn'a 25 m'den yakın kapı adayları elenir → Çöl'de kenar ortaları (0,±50) (±58,0).

32. **Kart/kapı görünürlüğü:** daha yakında belirir — kart 8→3 m (eski 12→5), kapı 10→4 m (eski 16→7); **kapıyı SADECE kart
    taşıyan görür** (`Door.DOOR_CARRIER_ONLY` — kullanıcı: "not et, sonra değiştirebiliriz"; false = herkes yaklaşınca görür).
    Test 7 yine gösterir. Sağlık efekti belirginleşti (yeşil vinyet 0.7, ~1.5 sn + yükselen yeşil ✚ işaretleri).
    Yeraltı Kuantum: haritanın kendi neon/plazma malzemeleri `emission_scale` 0.35, otomatik lamba `lamp_scale` 0.4
    (bloom/glow değildi — ortamda glow kapalı; parlaklık emissive malzemelerden geliyordu).

33. Kuantum ışıkları ikinci kez kısıldı (emission 0.18, lamba sayısı 0.2, lamba gücü 0.6 — "fenere ihtiyaç yok gibi").
    **Mermiler duvardan geçiyordu** (tunneling: karede 0.5–1.3 m, duvar 0.2–0.3 m) → ışın taraması; **Sniper duvar deler**
    (kullanıcı: "sniper dışında"). **Görüş engeli:** karakteri kameradan saklayan duvar/bina/ağaç saydamlaşır — sadece
    saklarken (kullanıcı: "karakter gözükmüyorsa olsun, ağaçta da aynı mantık"). Labirent'te yok (tek mesh).

34. **4 yeni harita daha** (rehber güncellendi): Karantina Hastanesi 2v2, Yeraltı Metro İstasyonu 3v3, Lojistik Depo Labirenti 4v4,
    Gece Konteyner Limanı 5v5 — yapı rehberle aynı, genel ImportedMap kurulumu yetti. Kullanıcı kararları: **Metro ray çukuruna
    (0.85 m) inilebilir, tırmanılabilir** (`pit_climb`); **Liman suyuna girilmez** (rıhtım kenarı görünmez duvar, mermi geçer).
    Bulunan hata: yükseklik taraması hücre merkezine tek ışın atıyordu → ince duvarlar (tam sayı koordinatta) minimapte/lamba
    yerleşiminde YOKTU → kutu süpürme (kurulum ~2× uzadı, 1.2-3.6 s). Liman suyunun emission'ı gece haritasını aydınlatıyordu → 0.15.
    Rehberin "kart noktalarına ışık ekle" önerisi UYGULANMADI (kartın yerini ele verir, yakınlıkla görünme kuralına aykırı).
    Spawn platformları (`Pad_Team*`, parlak takım rengi disk) tüm yeni haritalarda var, dokunulmadı.

35. **Liman suyundan dünyanın dışına düşme** (kullanıcı oyunda yaşadı): bordalama rampalarının yanındaki kısmi hücreler "zemin var"
    sayılıyordu → 0.5 m alt hücre kapatma + su güvenlik zemini + düşen oyuncu spawn'a ışınlanır (504 kenar testinde 50 → 0 sızıntı).
    **Zıplama** (kullanıcı `anims/Jump.fbx` ekledi, "normal özelliklerden biri olsun, yüksek yerlerde kullanırız"): Space, tüm
    karakterler, ~1.15 m + kenara tutunma, koşu dayanıklılığından %20. Kararlar benim (sorulmadı): tepe yüksekliği, dayanıklılık
    bedeli, havadan ateş serbest (namlu yükseldiği için alçak hedefin üstünden geçebilir), havada çömelme bağışıklığı yok.
    Duran oyuncu da koşarak-zıplama klibini oynatır (UE kütüphanesindeki yerinde "Jump" kalkış öncesi çömelmeli, fiziğe uymuyordu).

36. Zıplama "çok yavaş yükselip alçalıyor" → havada yerçekimi 24 (eskiden 9.8), aynı yükseklik ~0.6 sn. **Yüksek kenarlara zıplamadan
    çıkılamaz** (kullanıcı): Metro/Liman `pit_climb` kaldırıldı, otomatik basamak 0.42 m. Kapı kilidi: yerdeki dolan yay kaldırıldı,
    taşıyıcının ekranında karakterin üstünde dolan bar (takım/rakip üst paneli görmeye devam eder).
37. Kapı görseli: "kalın dikdörtgenler yerine ince yuvarlak çizgi, O gibi" → çember kesintisiz ve ince (~4 cm), iç dolgu yok,
    gri kapı kutusu çizilmiyor. Yerde sadece çember + üstte "KAPI" yazısı ve ışık kaldı.
38. Kullanıcı: "çıkış noktası olduğunu anlayabilmem lazım, kapı mantıksızsa başka bir şey koy" → kapı yerine **tahliye noktası**:
    çember + yukarı akan 3 ok + 7 m ışık sütunu + "▲ ÇIKIŞ" etiketi (eskisi 32 px'te okunmuyordu); yeşil → kilitte kehribar.
    Görünürlük kuralı aynı (sadece taşıyıcı, 10 m'den belirir).
39. **Takım bölgesi işaretleri kaldırıldı** (kullanıcı: "oyuncular öğrenince taktiksel olarak durabilir"): `Pad_Team*` gizli +
    çarpışmasız (Elçilik/Çöl'de zaten yoktu). **Yükleme ekranları:** açılış, karakter seçimi, harita (+migration) — LoadingScreen.gd;
    açılış donması ana menünün ana iş parçacığında yüklenmesiydi → iş parçacığı; harita GLB'si + tarama da artık kareler arasında.
    **Dil:** Türkçe + İngilizce, varsayılan sistem dili, Ayarlar → OYUN → Dil (~340 anahtar; anlık değişir). Bilerek Türkçe kalanlar:
    rastgele çağrı adları (oyuncu adı), "Türkçe" seçeneği; varsayılan oda adı kuranın dilinde oluşur. Ses yok → çevrilecek ses de yok.
40. Yükleme ekranı görselleştirildi (kullanıcı: "TACTICAL DARK yazısı da olsun, düz yükleniyor olmasın; ipucu mantığı güzel"):
    logo + karanlıkta tarayan fener konisi (ızgara/toz açığa çıkar) + ince duman + yüzde + dönen ipucu paneli.
41. **Yükleme bekleme (CS tarzı)** (kullanıcı: "kimisinin cihazı hızlı kimisinin yavaş; herkes girince başlasın, en fazla 2 dk,
    girmeyenleri atalım"): maç herkes haritayı yükleyince AYNI ANDA başlar, perdede "n/N oyuncu hazır · en fazla m:ss";
    120 s dolunca yüklenemeyen menüye atılır (sebep ana menüde yazar, sohbete sistem mesajı), maç kalanlarla başlar.
    Kararlar: host bağlantıyı kendisi kesmez (Godot ENet: kibar kesme donmuş peer'da paket hatası spamı, zorla kesme
    SceneMultiplayer'ı habersiz bırakıp "Invalid target peer" hatası) — atılan client kendisi çıkar, donmuşu ENet zaman aşımı düşürür.
    Host migration'daki yeniden yüklemede bekleme yok. 2 süreçle doğrulandı (client 8 s donma → bekledi; elle zaman aşımı → atıldı).
    **Isınma** (kullanıcı: "yüklenenler gelene kadar haritada oynayabilsin"): perde yüklenince kalkar, oyuncu dolaşır/zıplar/ateş eder,
    HASAR YOK (seçilen varsayılan — istenirse hasarlı ısınma + anında respawn eklenebilir), kart/kapı/güç yok, hedef çipinde
    "ISINMA · n/N OYUNCU HAZIR · süre". Herkes gelince herkes kendi spawn'ına ışınlanır (can/mermi dolu) ve maç başlar.
42. **Ölçek tabanı 1920×1080 + BF1 ana menü** (2026-11-02). Kullanıcı kuralı: **ölçekleme referansı HEP 1920×1080**.
    `UITheme.BASE_RESOLUTION` 1152×648 → 1920×1080; tüm UI piksel değerleri ×5/3 (1 px çizgiler 1 kaldı, 3D/Label3D değerleri
    dokunulmadı). Görünüm aynı, 1080p'de ölçek ×1.0 → yazılar keskin. Ana menü: kullanıcı "açılışta dev panel boğucu" dedi →
    sağ üstte `OYNA | PROFİL | AYARLAR` (PROFİL operatör kartından buraya taşındı — kullanıcı onayı), OYNA alt menüsü
    (ODALAR / ODA KUR / KOD İLE KATIL), maddeye gelince "fenerle tutma" (2D leke + toz shader + 3D menü feneri maddeye kilitlenir),
    tıklayınca ekranı kaplamayan bulanık arka planlı panel. Profil penceresi önceden de ekrana sığmıyordu (~1140 px) → başlık
    satırı kaldırıldı, ✕ ekran köşesine (~1040 px). Doğrulama: önce/sonra ekran görüntüleri (menü, lobi, karakter seçimi, ayarlar,
    profil). HUD oyunda görsel olarak kontrol EDİLMEDİ (değerler ×5/3, kullanıcı oyunda bakmalı).
43. **Sesler (ilk sürüm, 2026-11-03)** — kullanıcı: "sesleri sen oluştur". Dosya/lisans yok: `Sfx.gd` hepsini kodla sentezler
    (atış ×4 silah tipi, şarjör çıkar/tak/kurma, 4 adım + iniş, fırlatma, bıçak, patlama, flaş + kulak çınlaması, sis, menü
    hover/tık/panel, kart çanı/uyarısı, kilit bipleri, maç sonu). Kararlar: adım sesleri uzak oyuncularda da duyulur (karanlıkta
    düşmanı sesinden bulmak), çömelme neredeyse sessiz; kapı kilidi bipleri KONUMSUZ (kapı sadece taşıyıcıya görünüyor — ses yerini
    ele vermesin); 3D dinleyici kamera değil oyuncunun kafası (kamera 18 m uzakta). Derleme + menü akışı doğrulandı; maç içi
    sesler oyunda DİNLENMEDİ — ayar gerekirse `_synth` içindeki katman değerleri / `STEP_VOLUME_DB`.
44. **Sesler v2 — gerçek CC0 kayıtlar** (kullanıcı: "sesler hiç olmamış; adım çok sert, mermi aynı, menü tıkı silah gibi — ufak tık
    yeter; zıplama/çömelme/taklada nefes önemli; bomba çok kaba"). Karar (kullanıcı seçti): CC0 kayıt indir. `audio/sfx/` (45 dosya,
    2.3 MB, CREDITS.md): Free Firearm Sound Library (her karaktere ayrı gerçek silah, 2-4 varyant), Kenney beton/halı adım, Kenney
    arayüz tık/tik, OGA nefes (tek kayıttan 3 nefes), OGA patlama + bang. Sentez sadece bip/çan/çınlama/sis. Nefes: zıplama, çömelmeye
    geçiş, takla. Ses seviyeleri düşürüldü (adım -10/-16/-24, menü tık -8, hover -14, patlama -4). Kayıt bulunamayan/zayıf: nefes tek
    kaynaktan 3 varyant (biraz gürültülü kayıt), flaş için havai fişek "bang"leri. Oyunda DİNLENMEDİ.
45. **Sesler v3** (kullanıcı: "nefesi değiştir, menü tıkı balon gibi"). Kullanıcı kendi kayıtlarını bıraktı: `fener-acma-kapama.mp3`
    (menü tıkı), `yurume-ses.mp3` (4 adım → MP3 çerçeve sınırından `walk_1..4.mp3`; ffmpeg yok — çerçeve yan bilgisi global_gain
    ile zarf çıkarıldı), `ziplama-ses.mp3`. Nefes → Owlish Media CC0 `breath-male` (temiz kayıt): takla `breath_hard`, çömelme
    `breath_soft`; zıplamada sadece kullanıcının kaydı. Çömelme adımı → Owlish yumuşak adımlar. Kullanıcının önerdiği soundsnap.com
    çömelme sesi EKLENMEDİ: Soundsnap ücretli abonelik + kendi lisansı (indirme hesap ister, dağıtım/yeniden yayın şartları var) —
    kullanıcı kendi hesabıyla indirirse `audio/sfx`'e bırakıp `step_soft`'a bağlanabilir.
46. **Yükseltme ekranı yenilemesi (2026-11-04)** — kullanıcı: "bar bar seviye yerine tek bar, yüzdelik dolsun ama '%10-20 yükseltildi'
    yazmayalım; güçlerin ne kadar verdiğini net söylemeyelim (15 can değil %15 can); Call of Duty'deki gibi sade renk ve özel çizim
    ikonlar (emoji değil)". Kararlar: ikon/palet kapsamı **sadece yükseltme ekranı** (diğer ekranlar sonra); özet kartı yüzde
    (`PlayerProfile.stat_percent`); satırda sadece etki metni (`stat_effect_text`, örn. "%15 can artar"), ilerleme metni yok;
    güç detayı `PowerTrees.change_text` (mutlak sayı yok). Stat başına TEK bar; kehribar sadece birincil eylem + XP. Yeni
    `scenes/ui/IconSet.gd` (kodla çizilen vektör ikonlar). Kalıcı kural: yükseltme/güç değerleri oyuncuya mutlak sayı gösterilmez.
    Orkestra ile yapıldı: UX spec (`docs/ux/upgrade-page.md`) → sanat spec (`SANAT_KITABI.md` "İkon dili v1") → uygulama → /ux-review → düzeltme.

47. **Üç yeni yerden-alınan güç (2026-11-05)** — kullanıcı: görünmezlik, tek mermili özel silah, tuzak çözücü; "hiçbiri geliştirme olmayacak" (PowerTrees'e dokunulmadı, değerler sabit).
    Kararlar: **Görünmezlik** 6 sn; rakip hiç göremez, kendi takımı + kendisi yarı saydam titreşim görür; ateş (normal/özel) veya bıçak ANINDA bozar; adım sesi duyulur; rakip minimapinde (uydu dahil) yok.
    **Özel silah** Q ile hazırlanır (lazer nişan), sol tık TEK atış, hazırken Q = vazgeç (güç slotta kalır); hasar 999, menzil 1000 m, duvardan geçer, ÇÖMELME KORUMAZ, takım arkadaşından geçer, ilk rakipte durur.
    **Tuzak çözücü** sadece tuzaktayken Q → 3 sn kendi kendine çözme (arkadaş kurtarması 4 sn), tuzakta değilken Q kullanılmaz + uyarı. Doğma ağırlıkları 10 / 5 / 10 (INVIS / SPECIAL_GUN / TRAP_BREAKER).
    Test tuşları 4 / - / =. Orkestra ile: UX spec (`docs/ux/new-powers.md`) → shader/3D (`InvisibilityShimmer`, `SpecialGunFx`) → Player/Weapon/Bullet → PowerupManager → HUD/Crosshair/Minimap → rutin. Ayrıntı CLAUDE.md "YENİ GÜÇLER".
    Sonradan kullanıcı: lazer sadece kendisine görünsün + nişangahla aynı çizgi (mermi de nişana), tuzak çözücü tuzak dışında "boşa" atılabilsin, glif ✂ → ⊘ (emojiye düşüyordu), görünmezlik bitişinde rakip de mor→normal geçişini görsün.
48. **Oda kuralları (2026-11-05/06, 4 aşamada)** — kullanıcı: kart sayısı, kartsız süreli mod, özellik aç/kapa, sadece bıçak. Ayarlar `NetworkManager.room_settings`
    (`win_mode`, `card_count`, `match_minutes`, `powers`, `weapon_mode`), hem ODA KUR'da hem Lobby ⚙ ODA AYARLARI'nda (taslak), oda listesi çipleri.
    Kararlar: **ÖZEL GÜÇ** (ad kullanıcıdan; "Özellikler" değil) CheckButton anahtarı; kapalıysa yerde güç + başlangıç gücü + Q yok.
    **KARTSIZ** 3-30 dk, en çok öldüren takım kazanır, eşitlikte **BERABERLİK** (ani ölüm reddedildi — basit tutuldu). **SADECE BIÇAK** koşu +%15, bıçak beklemesi 0.6 sn,
    sol tık bıçak, üst gövde Idle (ayrı bıçak klibi yok); özel güç bıçakta da açılabilir (kullanıcı) ama ÖZEL SİLAH doğmaz; arkadan bıçaklamada ekranda "arkadan" yazmaz (XP bonusu kalır).
    **ÇOKLU KART** 1-3: tek çıkış, takım N kartın hepsini AYNI ANDA taşır, bir oyuncu çok kart taşıyabilir, ölünce kartlar halka şeklinde ayrı düşer (kullanıcı: "üst üste binmesin").
    **Reddedilen alternatifler (kullanıcı: "diğerlerini de not et")**: (a) kart başına ayrı çıkış + takım biriktirir — ortak kart havuzunda kilitlenme (A 2, B 1 teslim → kimse 3'e ulaşamaz),
    çözmek için kart yeniden doğurma gibi ek kural gerekirdi; (b) tek çıkış + teslimde biriktirme — aynı kilitlenme; (c) oyuncu başı 1 kart — 2 kişilik takımda 3 kart imkansız olurdu.
    Maliyet: aşamalı, az ajan + Sonnet ile ~0.9M ajan token'ı (haftalık kullanım %10'dan başladı). `ui-programmer` ajan tipi Şef'in aktardığı onayı kabul etmiyor → UI işi general-purpose ajana.
49. **İstatistik sekmesi (2026-11-06)** — kullanıcı kararları: "vurmak" = **öldürmek**, isabet tutulmaz; her karakter için **kazanma oranı**; yer = PROFİL penceresinde **İSTATİSTİK** sekmesi;
    **önce yerel**, backend hazır olunca depolama değişir (`MatchStats.gd` tek nokta, doğrulanmamış sayılar Steam'e taşınmaz). Karakter başına en az 5 maç şartı (az veride "yeterli veri yok" yerine analiz boş kalır).
    **Erken çıkış yenilgi sayılır, galibiyet değil** (`abandoned`: maç sayılır, kazanılmaz). Sohbet geçmişi YALNIZCA şikâyette tutulur (DB planı; aydınlatma metnine maç istatistikleri + şikâyet kaydı eklenecek).
    Toplamlar maç listesinden ayrı (son 100) → eski maçlar silinince düşmez. Bilinen sınırlar: pencereyi kapatma / host kopması maçı kaydetmeyebilir (return_to_menu çalışmaz);
    host migration'da kayıt isimle eşleşir (peer id değişir).
50. **Botlar (2026-11-13)** — host Lobby'de boş takım slotuna "+ BOT" ile bot ekler (✕ çıkarır). Kullanıcı kararları: kapsam = temel savaş (yürü, nişan, ateş, şarjör)
    + kart al/kapıya taşı + ölünce yeniden doğ; **güç/bomba/bıçak KULLANMAZ**; tek sabit zorluk (orta); karakter = takımdaki boş karakterlerden rastgele (insanlar seçtikten sonra);
    **host migration'da botlar SİLİNİR**. Botlar ağda sahte oyuncu, SADECE host simüle eder (BotBrain → `Player.set_bot_input`), diğer peer'lar normal uzak oyuncu görür.
    İlke: tüm değişiklikler "bot ise" dalı → botsuz maç birebir eski yol. Bot id = `BOT_ID_BASE` (2e9) + n (negatif değil: `<0` kodda "yok" sentineli);
    bot id'sine `rpc_id` atılmaz, bot düğümünün yetkisi 1. Orkestra ile 6 paralel workbench (network / gameflow / player / bot-AI / world / UI) + test.
    Test `tools/test_bots.gd` (A botlu maç + B botsuz regresyon, ikisi PASS). Bilinen sınırlar: SADECE BIÇAK modunda botlar saldıramaz; ENet peer id'si
    2e9 üstü çıkabilir (~%7) → bot kontrolü HER ZAMAN `is_bot()` (kayıttaki bayrak), ham id karşılaştırması değil; botlar zıplamaz (0.75 m üstü basamak ızgarada kapalı).
51. **Bot ayarı + TAB tablosu + v3 performans (2026-11-13)** — kullanıcı bulguları: botlar çok güçlü; kartı/kapıyı yerlerini biliyormuş gibi çok çabuk buluyor; bıçak modunda saldıramıyor; çömelme/zıplama yok;
    5v5v5v5'te TAB tüm oyuncuları göstermiyor (kutu ekran ortasında, üst/alt %30, sol/sağ %20 boşluklu olmalı); v3 haritalarda ani droplar. Orkestra ile 3 paralel workbench (bot / HUD / perf).
    **Bot:** tepki 0.7 sn, yavaş nişan + büyük hata (ilk görüşte ×1.9), kart 7 m'den görülür; ~4 dk sonra yaklaşık bölge ipucu, ~6,5 dk sonra kesin konum (kapı dahil, artık kartla bile bilinmez);
    bıçak: kök neden `is_local` kapısı + host `_request_stab`'ın gönderen=`peer_id` kontrolü (bot id'si 2e9+n → hep ret) — bot için gönderen 1; çömelme/zıplama seyrek, takla yok. Test `-- KAB` PASS;
    çömelme/zıplama/süre eşikleri otomatik doğrulanmadı, değerler elle oynanıp ayarlanacak (BotBrain başındaki sabitler).
    **TAB:** anchor'lı sabit kutu, 2×2 takım ızgarası, kompakt satırlar, taşarsa kaydırma (20 oyunculu pencereli testte sığdı).
    **Performans:** asıl hitch ilk karedeki shader/pipeline derlemesiydi → `ImportedMap._prewarm_render`; ayrıca v3 decal/ot/serpinti gölgesi kapatıldı + mesafe kırpma, görüş engeli taraması/WallLamps 30 Hz.
    Doku import'u zaten VRAM sıkıştırmalıydı (değişmedi). AÇIK: oyuncu başına gölgeli fener + Halo (20 oyuncuda en olası kalan drop), çift yüzlü malzemeler / decal birleştirme (asset işi), 20 bot host yükü ölçümü.
52. **Vuruş hissi + kovan + hareket efektleri (2026-11-17)** — kullanıcı testi: "vurdum mu vurmadım mı anlamıyorum", mermiler silahtan çıktığı belli olsun (kovan), bıçak hamlesi/takla/inişe hafif efekt.
    Kararlar (kullanıcı onayladı): kan belirgin ama abartısız; namlu alevi EKLENDİ (karanlıkta ateş = konum ele verir, fener kuralıyla tutarlı); isabet işareti HOST ONAYLI
    (`Player._send_hit_confirm` → `_hit_confirm_rpc` sadece vurana; çömelme/ısınma reddi yanlış işaret vermez); hasar SAYISI YOK (mutlak sayı gösterme kuralı); sesler Kenney CC0.
    Modüller `scenes/fx/` (statik, preload, headless'ta hiçbir şey yapmaz, `prewarm(rig)` → `ImportedMap._prewarm_render`): `BloodFx` (sprey + `splat` yer lekesi; Bullet her peer'da,
    bıçak/bomba `_sync_health` yolu, `recent()` çift kanı önler; ölümde kan gölü), `ShellCasing` (RigidBody3D havuzu 60, maske 1, 5 sn; HandRifle "Eject" marker; Sniper 0.45 sn gecikmeli;
    ekran testinde 1.8x abartı 2-3 px kalıyordu → ~3x), `MuzzleFlash` (namlu altına tek düğüm, en fazla 6 ışık), `DustFx` (land/lunge/flip_start/flip_end). CameraController `punch(dir, m)` / `dip(0..1)`
    (sadece yerel, `camera_shake` ayarıyla çarpılır). Crosshair `show_hit(killed)` (beyaz ✕ / öldürmede büyük kırmızı), HUD `hit_marker`/`kill_confirm` sesi; kurban `flesh_hit` 3D sesi.
    Orkestra: 4 paralel ajan (kan+işaret / kovan+alev / toz+kamera / ses), Player.gd + prewarm bağlantısı ana oturumda. Test: `test_bots ABK` PASS + pencereli ekran görüntüsü (Depo).
    Tuzak: `get_meta(k, null)` varsayılan null iken anahtar yoksa Godot HATA basar → `has_meta` kullan. AÇIK: tozun 39 m'den okunurluğu ve seslerin kulakla ayarı kullanıcı testinde.
    **Kullanıcı testi 2:** "toz görünmüyor" — HATA: DustFx yayıcıyı sahneye ekleyip SONRA `global_position` veriyordu → CPUParticles3D hiç çizilmiyordu (proje fizik
    interpolasyonu açık; düz yeşil test yayıcısı da aynı şekilde görünmedi). Çözüm: önce konumlanmış Node3D taşıyıcı, sonra yayıcı (BloodFx'in yolu). Ayrıca toz ×2 boy, α 0.7, emisyon 0.35.
    Kamera vuruşları "tam ayarda bile fark edilmiyor" → ~3x (hamle 1.0 m, takla 0.8 m itme + 0.6 çökme, iniş 0.9 + kısa `add_trauma` 0.18; `DIP_MAX` 2.0, `KICK_MAX` 2.6).
    Öldürme sesi Kenney Interface `bong_001` (metal "çank" yerine). KillNotice: daha aşağı (`BOTTOM_OFFSET` 175) + arkasında kodla çizilen süzülen duman (fbm shader,
    açılarak büyür, sönerken dağılır; düz karartı şeridi kaldırıldı) — kullanıcı: sade ikon fark edilmeden geçiyordu.
    **Kullanıcı testi 3:** "sis efektleri hiç olmamış, duman değil" (toz + KillNotice ikisi de). Kullanıcının araştırma notu: GPUParticles3D, one shot, explosiveness 1, 8-10 parçacık,
    ParticleProcessMaterial, QuadMesh, alpha, per-pixel lit, billboard, gölge kapalı, restart(). → `DustEmitter.gd` (DustFx SİLİNDİ): oyuncu başına hazır 4 yayıcı, gürültü shader'ı
    (kenar aşınması, yaşla incelen tutamlar, soft particle, fener ışığına duyarlı + 0.06 emisyon tabanı), parçacıklar ~2-2.8 m birbirine binerek tek bulut; zıplama başına da toz eklendi.
    **Kullanıcı testi 4 (2026-11-18):** efekt kalabalık → toz `AMOUNT` 10→7, alfa 0.75/0.5→0.55/0.36. KillNotice: daha aşağı (`BOTTOM_OFFSET` 110), duman yana DAĞILMAZ —
    bildirim alanının (panel dikdörtgeni) ALT kenarından doğup dikey süzülür, alanın üstünü en fazla `SMOKE_TOP_OVERSHOOT` 22 px geçer; 18 tutam 2 sn'ye yayılarak çıkar (sürekli süzülme).
    **Kullanıcı notu 5 (2026-11-18):** gri fotogerçekçi duman neon/karanlık tarza uymuyordu ve sönüktü. Kullanıcı kararları: kıvılcım + kare efekti, ışık her ölümde herkese, süre ~1.5 sn. Yapılan: `KillNotice.gd` yeniden yazıldı (additive kırmızı/bordo kıvılcım çizgileri + titreyen kareler, okunurluk lekesi, toplam ~1.65 sn), yeni `scenes/fx/DeathFlash.gd` (`Player._apply_death` → gölgesiz kırmızı OmniLight, prewarm ImportedMap'te). AÇIK: parçacıklar ince/seyrek bırakıldı, dolgunluk `STREAK_COUNT` 12 / `SQUARE_COUNT` 7 ile ayarlanır; ışığın 39 m kameradan okunurluğu oyunda test edilmedi (`ENERGY_PEAK`/`RANGE`). Orkestra: 2 paralel ajan.
    (Önceki) KillNotice: düz fbm oval yerine 3 katman (koyu arka / kömür orta dışa patlayan / açık gri ön tutamlar) gürültü dokulu duman tutamları. İki ajan paralel, ikisi de pencereli ekran görüntüsüyle doğrulandı.

- **PROFİL ekranı yeniden tasarımı (2026-12-20):** kullanıcı eski pencereyi "yavan, enerjisiz" buldu. İlk HTML önerileri "ütopik, ayrı dünya" diye reddedildi; ikinci turda
    "ana menü çizgisi" seçildi (`UI-Design/profil_tasarim_*.html` — silinmeyecek). Kararlar: yönlendirme düğmesi yok ("Sıradaki", "Maça gir"); Genel Bakış'ta harcanabilir / bekleyen ödül / toplam XP yazmaz.
    Kod: `UpgradePage.gd` baştan yazıldı, yeni `ProfileStage3D.gd` + `ProfileKit.gd`, MainMenu'de tam ekran bölüm. `QuestPage/QuestTreeCanvas/StatsPage.gd` ekranda kullanılmıyor (dosyalar duruyor, testler ilk ikisini örnekliyor).
    Test yöntemi: `APPDATA` geçici klasöre yönlendirilir + `-- --offline` → gerçek profil ve sunucu etkilenmez.

- **ODA KUR + ODALAR yatay kart (2026-12-22):** kullanıcı iki ekranı "çok dikey" buldu, ODAYI KUR aşağıda kalıyordu. Üç HTML önerisinden (A yatay kart / B tam ekran / C cümleyle kur) iki ekran için de A seçildi.
    Açılır filtre listeleri ve harita çekmecesi kaldırıldı, hepsi hep açık. Kod özeti CLAUDE.md "MainMenu.gd".
    2026-12-23: kullanıcı isteğiyle lobideki ODA AYARLARI penceresi de aynı düzene geçti (açılır listeler → `SegmentPicker.gd`).

- **Arayüz seçimleri + yeni skor tablosu (2026-12-23):** kullanıcı `UI-Design/arayuz_once_sonra_ve_skor_tablosu.html` önce/sonra sayfasından "Arayüz: 2, 4, 7, 10 | Takım tablosu: C | Bireysel tablo: C" seçti.
  Yapılan: takım arkadaşı adları dik (2), kural yazısı maç başında 6 sn (4), maç sonu başlığı = sonuç + arkada HUD yok (7), karakter seçiminde mutlak sayı yok (10), `Scoreboard.gd` (takım: yatay şeritler, bireysel: ilk beş + kendi satırın).
  SEÇİLMEDİ (sormadan yapma): vuruş yönü yayı (1), beyaz nişangah (3), sönük göstergeler (5), minimap parlaklığı (6), ufak artıklar (8), koyu flaş (9).

- **Tepe lambaları (2026-12-24):** dönen ışık düz küreydi ve çatının 12-13 cm üstünde havada duruyordu. Kullanıcı `UI-Design/tepe_lambasi_tasarimlari.html` içinden C'yi seçti (ambulans çubuğu + forklift kafesli lamba). Çöl/Orman yanıp sönen küreler de direk ikaz lambası oldu (`_beacon`; kuyruk tepesi, kule tepesi, radar ayağında konsol). Duvar lambaları için 5 tasarım `UI-Design/duvar_lambasi_tasarimlari.html` — ONAY BEKLİYOR, uygulanmadı.

- **Süreli maç üst skor göstergesi (2026-12-24):** kullanıcı süreli maçta skorun hep görünmesini istedi; `UI-Design/ust_skor_cubugu_tasarimlari.html` içinden önce D + A dedi, sonra **takımlı B (eğik şerit) + herkes tek D (sol üst liste)** olarak değiştirdi.
  Yalnız ilk üç; kendisi ilk üçte değilse gösterilmez. Eski "KALAN SÜRE" çipi ve "LİDER … SEN" yazısı kalktı. Kod: `scenes/ui/TimedScoreBar.gd`.

- **Öldüreni izleme (2026-12-24):** kullanıcı ölünce yeniden doğana kadar öldüreni izlemek istedi. 0.6 sn ceset, sonra öldüren (doğuş süresi 3 sn aynı). Görünmez öldürenin yeri gösterilmez. Ayrıntı CLAUDE.md CameraController.

- **Namlu duvardan çıkmıyor (2026-12-24):** rapordaki madde uygulandı. Duvara dayalıyken namlu 65-100 cm duvarın içindeydi; artık en fazla 12 cm geri çekilip 75°'ye kadar aşağı eğiliyor (0,1 sn iniş, 0,18 sn kalkış). Sadece görsel, mermi eskisi gibi çıkar. Sniper duvar arkasından ateş ederken de silah inik görünür.

### Görsel/his paketi (2026-12-22)
Kullanıcı görsel tasarım raporundan 15 madde seçti, hepsi kodlandı (`docs/denetim/GORSEL_TASARIM_RAPORU.html`, "Yapılanlar"; kod özeti CLAUDE.md "Vuruş/hareket efektleri").
- Düzelen hata: host ekranında isabet parıltısı/sesi/sarsılması hiç oynamıyordu.
- SEÇİLMEDİ, sormadan uygulama: soğuk fener rengi, 87 dokunun mipmap'le yeniden içe aktarımı, beyaz nişangah, isim etiketi, ekranda vurulma yönü yayı.
- Denenmedi: iki bilgisayarlı oyun, gerçek host migration, tepme/sarsıntı hissi, bıçak modu/takla/özel silah/görünmezlik ile yeni animasyonlar; eski sürümle toplam FPS karşılaştırması yok.
- `test_bots.gd` D senaryosu şansa bağlı kalabiliyor (botlar 15 sn'de karşılaşmazsa); tekrar çalıştır.
- Kullanıcı artifact istemiyor: raporlar yerel HTML.
- Sonradan istendi ve yapıldı: rapordaki "Harita harita" listesinin tamamı (`MapMoments.gd`) + dash tozu. Kullanıcı kararı: doku kaynaması KALSIN (hoşuna gitti), yağmur/ıslak rıhtım şimdilik YOK.
- Kullanıcının bulduğu hatalar düzeldi: takım seçmeden başlayınca nesnenin içinde doğma, Metro/Hastane'de çakışan zeminler.
- `test_bots.gd` karakter seçimi sınırı 20 sn; bilgisayar yavaşken Labirent çarpışma kurulumu (~19 sn, tek kare) bunu aşıp testi düşürebiliyor.

### Nişangah özelleştirme (2026-12-24)
- Kullanıcı nişangahı (renk dahil) oyuncunun düzenlemesini istedi → HTML örnek onaylandı (`UI-Design/nisangah_ayarlari.html`), AYARLAR'a NİŞANGAH sekmesi eklendi.
- Sonra sadeleştirildi (kullanıcı): önizlemede nişangah ortada sabit, silah/durum düğmeleri ve serbest renk seçici kaldırıldı, 12 hazır renk.
- Onaylanan kararlar: saçılma göstergesi kapatılabilir; bıçak modunda yalnız renk değişir; özel silah nişangahı hep kırmızı kalır. Teknik ayrıntı: CLAUDE.md "Ayarlar".

### Çıkış terminali (2026-12-25)
- Kullanıcı: kapıda "bomba kuruyormuş gibi" animasyon + cepten kart çıkarma + E tuşu istedi; klibi (Mixamo Working On Device) kendisi indirdi, tasarımı ve ön izlemeyi onayladı
  (`UI-Design/cikis_terminali_tasarimi.html`). Mixamo'da uygun "cepten çıkarma" klibi bulamadı → hareket kodla (IK).
- Kararlar: tam kilit yerine "hareket/ateş iptal eder ve sıfırlar"; kart sayısı toplam süreyi değiştirmez; kartlar dağınıksa hepsi çemberde, E'ye TEK kişi basar (diğerleri korur).
- Botlar rakip görmezken terminali kullanır, görünce ateş eder (işlem iptal), tehlike geçince baştan başlar.

### Yazı susturma + yeni TAB tablosu (2026-12-30)
- Sesli sohbet planlanırken (docs/SESLI_SOHBET_PLANI.md) kullanıcı susturmanın yazışmayı da kapsamasını istedi. Maçta "TAB'a basınca fare açılsın, düğmeler tabloda olsun" fikri kullanıcınındır;
  lobide satırın üzerine gelince düğme belirir (`UI-Design/susturma_lobi_ve_tab_tablosu.html`).
- Ölüm maçı tablosu 20 kişinin hepsini gösterir; "20 oyuncu içinde 12. sıradasın" gibi bilgi yazılmaz (kullanıcı).
- Susturulan kişiye bildirilmez; Steam'de geri açılana kadar, LAN'da oda boyunca sürer.

### Sesli sohbet, LAN + Steam (2026-12-30)
- Kullanıcı kararları: C'ye basılı tutarak konuşma; takım (takımsızlar kendi arasında), ölüm maçında herkes; ölü dinler ama konuşamaz; konuşan sınırı ve otomatik kısma yok; izin oyuna başlarken sorulur; mikrofon odaya girince açılır.
- Mikrofon neden odaya girerken açılıyor: açma çağrısı oyunu ~0,3 sn donduruyor (ölçüldü), ilk C'de açılsa maç içinde takılırdı.
- Maç bitince ölü de konuşabilir (artık doğma yok).
- Steam yolu yazıldı (Steam Voice), yalnız sahte Steam nesnesiyle test edildi; gerçek deneme iki PC + iki hesap ister.
- AÇIK: GodotSteam 4.24 kaynağında `unreliable_ordered` RELIABLE gidiyor → `Player._broadcast_state` Steam'de paket kaybında takılabilir. Çözüm önerisi: `unreliable` + kendi sıra numarası (kullanıcıya soruldu).
- Yapılmadı: mikrofon testi düğmesi, karakter seçiminde konuşan göstergesi, 20 kişi + paket kaybı yük testi.

### Küçük hata paketi (2026-12-31)
- Biten maç istatistik/görevlere yazılmıyordu (`match_live` önce kapanıyordu) → düzeldi. İkinci maç eski skor/kırık objeyle açılabiliyordu → her peer'da sıfırlanır.
- Karakter seçimi 40 sn (kullanıcı); seçmeyene takımında boş karakter otomatik verilir. ODADAN AYRIL düğmesi eklendi.
- ESC menüsünde tıklama ateş etmez; çıkış çemberinde çömelen kart taşıyıcısı vurulur; takımsız `/t` herkese gitmez; isabet ve ölüm sesi eklendi; eksik İngilizce metinler tamamlandı.
- **Doğma koruması BİLEREK böyle (kullanıcı):** yeni doğan birkaç saniye ölümsüzdür ve ateş edebilir. Hata sanıp değiştirme.
- Işık hassasiyeti ayarı sonra konuşulacak (oyunun karanlık teması korunmalı). Büyük işlerin planı: `docs/denetim/PLAN_BUYUK_ISLER.md`, kart/çıkış ölçümü: `docs/denetim/KART_CIKIS_ADALETI.md`.

### Hoş geldin ekranı KALDIRILDI (2026-12-30)
Kullanıcı isteği: açılıştaki "TEKRAR HOŞ GELDİN" diyaloğu ve 3D karakteri kullanılmayacak. Silinen: `scenes/ui/WelcomeBack.gd`, `asset model/hosgeldin-ekrani/`, çevirileri. Oyun doğrudan ana menüye açılır.

## 3. Açık işler / fikirler (kullanıcı henüz istemedi, önerildi)

- Flaşın sadece düşmanları etkilemesi istenirse: `PowerupManager._on_bomb_exploded` içine takım kontrolü (tek satır).
- Lobide paneller arka planı çoğunlukla kapatıyor; istenirse paneller daha saydam yapılabilir.
- `scenes/ui/MenuBackdrop.gdshader` artık kullanılmıyor, silinebilir.
- Tasarım dokümanındaki **[ÖNERİ]**ler kesin değil: poligon limitleri, Medic iyileştirme yeteneği, takım şeridinin parlaması, yeni haritalar.
- Henüz yok: ses, karaktere özel modeller/silahlar, ikinci harita, internet üzerinden oyun (NAT/relay).

## 4. Çalışma yöntemi ve tuzaklar

### 4.1 `project.godot`'yu elle düzenleme
Editör açıkken `project.godot`'ya autoload eklemek işe yaramadı: editör dosyayı sadece açılışta okuyor ve kaydederken
kendi kopyasını geri yazıyor. Sonuç "Identifier UITheme not declared" hatası oldu.
→ Yeni autoload yerine **`class_name` + statik fonksiyon** ya da `preload` kullan. Şart ise kullanıcıdan editörü
kapatmasını veya Project Settings'ten kendisinin eklemesini iste.

### 4.2 Komut satırından test (Windows)
- Eski makinede Godot 4.7: `C:\Users\Emre Erkan\Downloads\Godot\Godot.exe` (PATH'te değil). **Yeni sistemde yol farklı olabilir.**
- Gerçek projede SceneTree test betiği çalıştırma: `Godot.exe --headless --path . --script <mutlak yol>.gd`
  - Bu betiklerde autoload adları derleme anında yok → `get_root().get_node("NetworkManager")` kullan. `multiplayer` yerine
    `get_multiplayer()`; kurulumu `call_deferred` ile ertele; `_process` içinde `await` yok.
  - `--check-only` autoload'lu betiklerde yanlış hata verir; derleme kontrolü için betik içinden `load(path).can_instantiate()`.
  - Headless'te kareler çok hızlı akar; zamana bağlı testlerde `await create_timer(t).timeout` kullan.
- Ekran görüntüsü için `--headless`'ı kaldır, birkaç kare sonra `get_root().get_texture().get_image().save_png(...)`.
- Yeni `class_name` betikleri editör yeniden tarayana kadar global cache'te yok → `preload` et.
- Ağ / host migration testi: 3 süreç (host + 2 client, 127.0.0.1), çıktılar `-RedirectStandardOutput` ile.
  Aynı makinedeki süreçler arasında UDP yayın keşfi çalışmıyor; migration bu yüzden doğrudan peer IP'si kullanıyor.
- Asset denemelerini kullanıcının açık editörünü bozmamak için ayrı bir geçici projede yap.

### 4.3 Godot tuzakları (bu projede yaşandı)
`CLAUDE.md` sonundaki listeye ek olarak:
- `set_anchors_preset` ofsetleri koruyabilir, Control boyutu 0 kalır → `set_anchors_and_offsets_preset`.
- Birden fazla SubViewport önizlemesinde `own_world_3d = true`, yoksa hepsi aynı dünyayı paylaşır.
- Container'lar çocukların scale'ini sıfırlar.
- `AnimationPlayer.speed_scale = 0` geçişi de dondurur.
- Kamera physics interpolation açık: dönüşü `_physics_process`'te değiştir.
- `Button.set_pressed_no_signal` ButtonGroup'taki diğer butonları kapatmıyor — sekmeleri kodla değiştirirken hepsini elle ayarla.

## 5. XP / profil sistemi — kurallar ve FİKİR HAVUZU (kullanıcı: "bu fikirleri daima not et")

### 5.1 Şu an uygulanan (Ekim 2026)
- **Tek XP havuzu**, oyuncu hangi karaktere harcayacağını seçer. **Yükseltmeler karakter başına.**
- 5 stat × en fazla 5 seviye (karakter başı 25 yükseltme): Can +%5, Hız +%3, Hasar +%4, Silah (şarjör %4 hızlı, atış aralığı %3 kısa),
  Dayanıklılık (koşu/çömelme süresi) +%10 — seviye başına.
- **Fiyat:** `150 × 1.18 ^ (o karakterin aldığı yükseltme sayısı)`, 5'e yuvarlı → 150, 175, 210, 245, … 785 (11.), 7965 (25.).
  Bir karakteri fullemek ~51.400 XP. (İlk önerideki 1.45 büyüme kalıcı sistem için fazla sertti; kalıcıya göre 1.18'e çekildi.)
- **XP kazanımı:** kill 100, bıçakla kill toplam 200 / arkadan 300 (kullanıcı, 2026-12-24; SADECE BIÇAK modunda 140/180), kart taşıyıcısı kill +150, kart alma 150, kart taşırken 10 sn'de 25, hayatta 15 sn'de 10,
  Medic takım arkadaşı iyileştirme 75, güç toplama 25, maç bitirme 100, zafer +300. Ölünce XP/yükseltme kaybı YOK.
  Bot bulunan maçta hepsi zorluğa göre kısılır: kolay %25, orta %40, zor %60 (kullanıcı, 2026-12-24; `GameManager.BOT_XP_MULT`); görev ödülleri tam.
- **Senkron:** karakter seçilince seviyeler `NetworkManager.players[peer]["upgrades"]` ile herkese gider (host `sanitize` ile 0–5'e kırpar),
  `Player.initialize` çarpanları uygular → can/hasar her peer'da aynı. Host migration'da da taşınır.

### 5.2 Bekleyen fikirler (henüz uygulanmadı)
- **Ölüm cezası seçeneği:** ölünce maç içi kazanılan XP'nin bir kısmı gider ya da seri (streak) bonusu sıfırlanır. (Kullanıcı: "şu anlık ölünce korunsun".)
- **Maç içi geçici yükseltmeler:** kalıcı sistemin üstüne, maç içinde B tuşuyla açılan küçük bir yükseltme paneli (o maça özel, maç bitince sıfırlanır).
  Önerilen formül: toplam yükseltme sayısıyla `150 × 1.45^n`.
- **Ek yükseltme türleri:** güç slotu +1, fener menzili/açısı, başlangıç gücü süresi, respawn süresi kısalması, ayak sesi azaltma (ses gelince).
- **Karaktere özel yükseltmeler / yetenek ağacı:** Medic iyileştirme miktarı/menzili, Sniper dürbün, Tank zırh, Runner dash, Visioner uydu süresi.
- **Profil seviyesi ödülleri:** rozet, isim rengi, karakter kıyafet renkleri (kozmetik, denge bozmaz).
- **Dengeleme:** maks yükseltilmiş oyuncu yeni oyuncuya karşı ~+%25 can / +%20 hasar avantajlı → eşleştirme (matchmaking) ya da odada
  "yükseltmesiz mod" ayarı düşünülmeli.
- **Steam'e geçiş (ÖNEMLİ):** profil şu an yerel dosya → elle değiştirilebilir (hile). Steam sürümünde Steam Cloud / Steam Stats veya
  sunucu tarafı doğrulama; XP kazanımı da host/sunucu onaylı olmalı. Depolama kodu tek yerde (`PlayerProfile.load_profile/save`).

### 5.3 Profil: KARAKTER GELİŞİMİ + GÜÇ GELİŞİMİ sekmeleri, ağaç görünümü (Ekim 2026 — UYGULANDI, kod: `scenes/profile/PowerTrees.gd`)
**Son kararlar (kullanıcı, 31 Ekim):** hesap geneli · her ağaçta B3 TEK düğüm (seçim mekaniği yok) · Bomba B3 = Anlık Fitil ·
Sağlık temel 60→**35**, kök 40, A: Yenilenme (+10 can/4 s) → Güçlü Sargı 45, B: Uzak Tedavi (Medic 8 m) → Acil Müdahale (<%30 canda ×1.5)
→ Grup Şifası (2.5 m'deki takıma iyileştirmenin %20'si) · Uydu: tek uydu (tüm takımların oyuncuları), ağaç sadece süre 8→9.5→11→12.5 ·
Flaş B3 = takıma körlük ×0.5 · Sis temel 15→**10**, kök 11, A geniş 6.8 m → 13 s, B hızlı duman → atış 14.5 → Radar Örtüsü ·
Tuzak B dalı tetik alanı: Geniş Çene 1.1 → Kamuflaj → Dev Çene 1.3. Kesin değerler PowerTrees.TREES'te (aşağıdaki liste ilk taslaktır).
- Profil penceresi iki sekme: **KARAKTER GELİŞİMİ** (mevcut 5 stat × 5 seviye, 5 yatay zincir olarak çizilir — veri/fiyat değişmez)
  ve **GÜÇ GELİŞİMİ**. Ağaç soldan sağa büyür (pencere 1000×640, yükseklik kısıtlı), sağda sabit detay paneli (eski→yeni değer, fiyat, AÇ).
- Güç yükseltmeleri **HESAP GENELİ** (kullanıcı kararı — güçler karaktere ait değil, herkes toplayabiliyor).
- **Her güç kendi ağacında ilerler** (kullanıcı: "bütün özel güçler kendi hedefinde ilerlesin") — fiyat sayacı ağaç başına.
  Öneri formül `300 × 1.4^(o ağaçta alınan düğüm)` → 300/420/590/825/1155/1615, ağaç ~4.900 XP. XP havuzu tek (karakterle ortak).
- İskelet: Kök → A dalı (A1, A2) + B dalı (B1, B2, B3). Kullanıcı her ağaç için B3'ü tek seçenekle belirledi:
  - **Bomba:** kök kısa fitil 1.2→1.0, A yarıçap 4→4.6 / kenar hasarı %35→%45, B atış 12→14.5 / hızlı uçuş. B3: (açık soru, bkz aşağı).
    Merkez hasarı bilerek ARTMIYOR (karakter HASAR stat'ıyla üst üste biner).
  - **Sağlık:** başlangıç iyileştirmesi (60) çok yüksek bulundu → düşürülecek, A/B yeniden düzenlenecek; **B3 = yakındaki takım arkadaşlarına %20**.
  - **Uydu:** oyunda TEK uydu kalacak (UYDU + TAKIM UYDUSU birleşir), takımlardaki oyuncuları gösterir. Ağaç sadece SÜRE artırır.
  - **Flaş:** kök fitil 0.8→0.65, A yarıçap 11→12.5 / körlük ×1.15, B kendine körlük ×0.6 / atış 14.5. **B3 = takım arkadaşlarına körlük ×0.5.**
    Flaş atanı ASLA tamamen bağışık olmaz (bedel tasarımın parçası).
  - **Sis:** 15-17 s çok uzun bulundu → kısaltılacak. **B3 = sis içindekiler uydu haritasında görünmez.**
  - **Tuzak:** kök hasar 12→14/sn, A 16/sn / kurtarma 4→5 s, **B dalı = tetik alanı geniş** (0.9→1.1) + zor fark edilir (5→4 / 2→1.5 m).
- Senkron: `players[peer]["powers"]` (register_player ile), host `sanitize_powers` (ön koşul zinciri, bilinmeyen anahtar). Host etkileri
  atanın verisinden; yerel görseller (flaş körlüğü, sis boyutu) için değerler `_bomb_rpc`'ye `mods` olarak eklenir (her peer aynı sayı).
- "Yükseltmesiz mod" oda ayarı eklenirse güç ağaçlarını da kapatmalı.

#### 5.3.1 Not edilen YENİ MEKANİK fikirleri (⚠ — yeni ağ alanı/mekanik ister, şimdilik YAPILMADI)
- **Çift şarj (Bomba "Çift Bomba", Tuzak "İkinci Tuzak"):** envanter tek slot → slota şarj sayısı alanı (`inventory[peer] = {type, charges}`),
  `_set_item_rpc` şarj parametresi, HUD slotunda "×2". Kullanınca şarj düşer, 0'da slot boşalır. İkisi aynı altyapıyı paylaşır.
- **Bomba "Anlık Fitil":** fitil toplam 0.7 s — yere düşer düşmez patlar, kaçma payı neredeyse yok (sert; dikkatli dengelenmeli).
- **Sağlık "Taşma Kalkanı":** maksimum canı aşan iyileştirme geçici kalkana (en fazla 20) dönüşür → Player'a `shield` değeri + senkron,
  `take_damage` önce kalkandan düşer, HUD can çubuğunda ayrı renk. Süreyle erir (ör. 8 s).
- **Sağlık "Adrenalin":** iyileştirilen 3 s +%15 hız → Player'a süreli hız çarpanı (buff) + uzak peer'lara senkron (hareket zaten konumla gelir,
  sadece animasyon hızı için gerekli). Genel bir "buff" sistemi ileride başka güçlere de yarar.
- **Sis "Çift Bulut":** 4.5 m'lik 2 bulut — FogVolume maliyeti nedeniyle performans testi şart (1 bulut ~-%15 FPS ölçüldü).
- **Uydu ek fikirleri (tek uydu kararından önce önerilmişti):** kart izi (taşıyıcı işareti +3 s), sessiz tarama (rakip uyarısı 2 s gecikir),
  düşük canlı düşman kırmızı, kapı YÖN oku (konum değil), son konumların soluk kalması. Kullanıcı şimdilik sadece süreyi seçti.
- **Flaş "Sessiz Flaş":** uçuş görseli rakiplere gizli (Bomb.gd yerel). **Tuzak "Alarm":** yakalananın konumu 4 s kendi takımının haritasında.
- **Runner "Dash":** kısa atılma (yeni hareket mekaniği, bıçak hamlesi altyapısı benzer).

#### 5.3.2 KARAKTER UZMANLIĞI (kullanıcı: "pek anlamadım, yapma ama detaylı not et")
**Ne:** Karakter ağacının en sağındaki özel düğüm. 5 stat zinciri "her karakterde aynı" sayısal artışlar; uzmanlık ise o karaktere
ÖZEL bir davranış ekler — karakterin rolünü belirginleştirir (Medic daha iyi destek, Sniper daha iyi keşif...).
**Nasıl açılır:** o karakterde toplam **10 stat yükseltmesi** alındıktan sonra açılabilir hale gelir (önce temel gelişim, sonra uzmanlaşma).
**Seçim:** her karakterde **2 seçenek, sadece BİRİ** alınır (oyun tarzı kararı). Değiştirmek ucuz (ör. 100 XP) — deneme cezalandırılmasın.
**Fiyat:** sabit **2.000 XP**; stat fiyatının üstel sayacına GİRMEZ (yoksa sonraki stat yükseltmeleri pahalanırdı, mevcut oyuncuların fiyatı kayardı).
**Seçenekler (öneri):**
| Karakter | Seçenek 1 | Seçenek 2 |
|---|---|---|
| Medic | Sağlık gücünün takım arkadaşı menzili 6→8 m | Takım arkadaşını iyileştirince ek +15 can |
| Sniper | Dürbün: kamera fareye doğru kayar (uzağı görür) | (belirlenecek — "duvar delmede hasar kaybı" önerisi geçersiz: kodda kayıp yok) |
| Tank | Patlama (bomba/tuzak) hasarı −%15 | Önden bıçak hasarı −%20 (arkadan bıçak yine öldürür) |
| Runner | Dash ⚠ (yeni mekanik) | Koşu dayanıklılığı %30 daha hızlı dolar |
| Visioner | Uydu süresi +2 s | Ölünce katilin konumu 3 s takımın haritasında |
**Veri/geçiş:** profil dosyasına `specialization[karakter] = "1"/"2"/""` anahtarı eklenir; mevcut `upgrades` ve fiyatlar değişmez, iade gerekmez.
Ağda `players[peer]["spec"]` ile gider, host doğrular (10 yükseltme şartı + geçerli seçenek).
**Durum:** YAPILMADI — kullanıcı onayı bekliyor.
