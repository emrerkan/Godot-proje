# Silah ve bıçak tasarım tarifleri

Resim aracına İngilizce metin yapıştırılır, çıkan resim Tripo'da modele çevrilir.
Seçilen resimler: `asset model/silahlar/tasarim/` (oyun paketine girmez).

## Durum (31 Aralık 2026)
İlk tasarımlar hazır, kullanıcının seçimi bekleniyor. Medic, kullanıcının ChatGPT hesabıyla Codex üzerinden üretildi. Diğer beşini OpenAI güvenlik sistemi reddetti; onlar kodla çizildi (`tasarim/ciz.py`), aşağıdaki tariflerin çizimidir.

## Kullanım (başka araçta yeniden üretmek istenirse)
1. Her tarif tek başına yeterlidir: kod kutusunun tamamını kopyala, tek seferde bir silah üret.
2. Her silahtan 3-4 resim üret, en iyisini seç. Görüntü oranı yatay (16:9 ya da 3:2).
3. Resimde şunlardan biri varsa kullanma: yazı, logo, el, ikinci silah, kesik uç, eğik ya da perspektifli duruş, tanıdık gerçek bir silaha çok benzeyen şekil.

## 1. Tank: ağır makineli
Oyunda 1,00 m. Kalın ve kutu gibi; tepeden bakınca yandaki şarjör kutusundan tanınır.
```
Original fictional heavy support machine gun for a video game, invented design, not based on any real firearm. Bulky squared receiver with thick bolted armor plates, short wide barrel with a perforated heat shield and a blocky rectangular muzzle, large angular ammunition drum box mounted under the receiver, solid compact stock, clearly separate pistol grip, horizontal front hand guard. Matte black and dark gunmetal, worn steel edges, one small dull amber stripe on the ammo box. Grounded near-future military style, realistic materials. Single object, exact side view facing right, perfectly horizontal, full weapon visible from stock to muzzle, centered, plain light gray background, even soft studio lighting, no shadows. No text, no logo, no markings, no hands, no people, no bipod, no sling, no loose parts.
```

## 2. Visioner: elektronik tüfek
Oyunda 0,84 m. Kolundaki turkuaz ekranla uyumlu.
```
Original fictional compact electronic assault rifle for a video game, invented design, not based on any real firearm. Slim angular receiver with smooth faceted panels, integrated low sensor housing along the top instead of a classic sight, short barrel enclosed in a slotted square shroud, straight short magazine in front of the trigger, skeletal angular stock, clearly separate pistol grip, flat front hand guard. Matte olive drab and dark graphite, one thin turquoise status light on the sensor housing. Grounded near-future military style, realistic materials. Single object, exact side view facing right, perfectly horizontal, full weapon visible from stock to muzzle, centered, plain light gray background, even soft studio lighting, no shadows. No text, no logo, no markings, no hands, no people, no carry handle, no sling, no loose parts.
```

## 3. Runner: hafif makineli
Oyunda 0,78 m, en kısa silah.
```
Original fictional lightweight submachine gun for a video game, invented design, not based on any real firearm. Very compact wedge-shaped body that tapers toward the front, short barrel with a small octagonal muzzle, long slim magazine angled slightly forward in front of the trigger, thin folding-style stock shown extended, clearly separate pistol grip, short front hand guard with a downward finger stop. Light gray polymer panels over a matte black frame, small worn scratches. Grounded near-future military style, realistic materials. Single object, exact side view facing right, perfectly horizontal, full weapon visible from stock to muzzle, centered, plain light gray background, even soft studio lighting, no shadows. No text, no logo, no markings, no hands, no people, no curved magazine, no sling, no loose parts.
```

## 4. Sniper: uzun menzilli tüfek
Oyunda 1,00 m. Uzun, ince namlu ve büyük dürbün.
```
Original fictional long range precision rifle for a video game, invented design, not based on any real firearm. Long slender profile, long thick barrel with flat machined sides and a wide angular muzzle brake, slim chassis with rectangular cutouts, large boxy rangefinder scope with a square front lens hood, short bolt handle on the side, small flush magazine, adjustable cheek rest on a narrow stock, clearly separate pistol grip, long flat front hand guard. Desert tan and faded brown with dark steel barrel, sand worn edges. Grounded near-future military style, realistic materials. Single object, exact side view facing right, perfectly horizontal, full weapon visible from stock to muzzle, centered, plain light gray background, even soft studio lighting, no shadows. No text, no logo, no markings, no hands, no people, no bipod, no thumbhole stock, no sling, no cloth wrap, no loose parts.
```

## 5. Medic: yarı otomatik tüfek
Oyunda 0,88 m. Mavi eldiven ve gri-mavi üniformayla uyumlu.
```
Original fictional semi-automatic field rifle for a video game, invented design, not based on any real firearm. Clean rounded receiver with soft chamfered edges, medium length barrel with a smooth cylindrical shroud, short straight magazine in front of the trigger, low compact rectangular sight, solid rounded stock with one oval opening, clearly separate pistol grip, smooth rounded front hand guard. Slate blue gray polymer and dark gray metal, one pale blue band around the hand guard. Grounded near-future military style, realistic materials. Single object, exact side view facing right, perfectly horizontal, full weapon visible from stock to muzzle, centered, plain light gray background, even soft studio lighting, no shadows. No text, no logo, no cross symbol, no markings, no hands, no people, no carry handle, no sling, no loose parts.
```

## 6. Bıçak (bütün karakterler)
Oyunda 0,30 m.
```
Original fictional tactical combat knife for a video game, invented design, not based on any real product. Wide single-edged blade with an angular clipped tip and one shallow straight groove, short simple guard, thick ergonomic handle with diagonal grip ridges, flat steel pommel. Dark gray coated blade with a bright sharpened edge, matte black handle. Grounded near-future military style, realistic materials. Single object, exact side view with the tip pointing right, perfectly horizontal, full knife visible, centered, plain light gray background, even soft studio lighting, no shadows. No text, no logo, no markings, no hands, no blood, no sheath, no serrations, no loose parts.
```

## Tripo
- Resimden modele (image to 3D), tek obje, dokulu (PBR). Rig ve animasyon yok.
- Üretmeden önce görünürlük **Private** olsun: herkese açık yapılan ücretli model başkalarınca kişisel amaçla indirilebilir.
- Üçgen sayısı seçilebiliyorsa silahta 20-30 bin, bıçakta 5-10 bin.
- GLB indir, `asset model/silahlar/kaynak/` içine koy: `tank_v2.glb`, `visioner_v2.glb`, `runner_v2.glb`, `sniper_v2.glb`, `medic_v2.glb`, `bicak_v2.glb`.
- Kanıt: üyelik faturası, model sayfasında üretim tarihi ve Private ayarının ekran görüntüsü.
