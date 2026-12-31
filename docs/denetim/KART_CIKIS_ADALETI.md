# Kart ve çıkış yeri adaleti

Tarih: 31 Aralık 2026. Yalnız ölçüm ve öneri; oyunun kodu değişmedi.

**Sonuç:** Bugünkü kura tek bir maçta çok adaletsiz. Karta en uzak takım, en yakın takımdan ortalama 42–62 m fazla yürüyor, yani karta yaklaşık 9–13 saniye geç varıyor. Çok sayıda maçta avantaj takımlar arasında aşağı yukarı eşit dağılıyor, ama oyuncu bunu değil o maçı hisseder.

Kodda takım doğma noktasına çok yakın kartları eleyen bir süzgeç var, fakat takımlar arasındaki farka hiç bakmıyor.

## Bugün ve önerilen kural

En uzak ve en yakın takımın yürüdüğü yol arasındaki ortalama fark, metre: bugün → önerilen kural.

| Harita | 1 kart, 4 takım | 1 kart, 2 takım | 3 kart, 4 takım | 3 kart, 2 takım |
|---|---|---|---|---|
| maze_v3 | 55 → 11 | 31 → 4 | 53 → 10 | 29 → 3 |
| embassy_v3 | 50 → 12 | 30 → 6 | 43 → 11 | 24 → 2 |
| quantum_v3 | 46 → 15 | 27 → 3 | 42 → 8 | 24 → 3 |
| desert_v3 | 56 → **25** | 32 → 12 | 50 → 8 | 27 → 3 |
| desert_v3_1 | 55 → **28** | 30 → 6 | 46 → 7 | 25 → 3 |
| forest_v3 | 44 → 17 | 26 → 7 | 41 → 10 | 23 → 2 |
| forest_v3_1 | 53 → **28** | 29 → 6 | 45 → 7 | 25 → 3 |
| hospital_v3 | 42 → 16 | 24 → 3 | 30 → 4 | 17 → 2 |
| subway_v3 | 51 → 17 | 29 → 4 | 36 → 4 | 20 → 3 |
| warehouse_v3 | 48 → 13 | 28 → 3 | 37 → 7 | 21 → 2 |
| port_v3 | 62 → **28** | 35 → 6 | 52 → 10 | 29 → 4 |

5 metre yaklaşık 1 saniyedir. Kalın yazılanlar kuralla da yeterince düzelmiyor.

## Önerilen kural

Host maç başında, yalnız oynayan takımların doğma yerlerinden gerçek yürüme yolunu hesaplar. Takımlar arası farkı en küçük olan en az 24 kart–çıkış yerleşimini ayırır ve aralarından rastgele seçer. En yakın takımın kim olacağını da her maç kurayla değiştirir.

## Kuralın eksikleri

- **Tek kartta çeşit azalır:** 18 kart yerinden 3–6 tanesi kalır. Oyuncular bu yerleri ezberler. Bu yüzden haritalara yeni kart noktası eklemek gerekir.
- **4 takımda tek kart:** Doğma yerleri haritanın dört köşesinde olduğu için herkese eşit tek bölge haritanın ortası.
- **Çıkış:** 4 takıma da eşit uzaklıkta çıkış neredeyse hiçbir haritada yok. Kartın yeri dengelenir, çıkış bir takıma yakın kalabilir.

## Eklenmesi önerilen kart noktaları (x, z)

| Harita | Noktalar | 1 kart, 4 takım farkı |
|---|---|---|
| desert_v3 | (0.5, 0.5) (0.5, -6.5) (-0.5, 6.5) | 25 → 5 m |
| desert_v3_1 | (-0.5, 0.5) (-6.5, 0.5) (-0.5, -5.5) (5.5, 0.5) | 28 → 7 m |
| forest_v3 | (0.5, 0.5) (0.5, -5.5) (-0.5, 6.5) | 17 → 7 m |
| forest_v3_1 | (-0.9, 0.3) ve çevresi, 2–3 nokta daha gerekli | 28 → 21 m |
| port_v3 | (0.5, 1.5) (0.5, -4.5), daha fazlası gerekli | 28 → 15 m |
| maze_v3 | (0.5, 0.5) (0.5, -5.5) (6.5, 0.5) | 11 → 7 m |
| embassy_v3 | (0.5, 4.5) (-0.5, -4.5) | 12 → 7 m |
| quantum_v3 | (1.5, 1.5) (-0.5, 7.5) (-0.5, -6.5) | 15 → 8 m |
| subway_v3 | (0.5, 2.5) (0.5, -3.5) (0.5, 8.5) (0.5, -9.5) | 17 → 4 m |
| hospital_v3 | (0.5, -6.5) (-0.5, 6.5) (±6.5, 0) (0.5, ±13.5) | 16 → 11 m |
| warehouse_v3 | orta bölgede kazanç yok | 13 → 13 m |

## Nasıl ölçüldü

11 haritanın hepsi açılıp yürünebilir alanı çıkarıldı, yollar bunun üzerinde hesaplandı. Bugünkü kura harita ve kart sayısı başına 20.000 kez tekrarlandı. Saniyeler yükseltmesiz Visioner hızıyla, koşu dayanıklılığı hesaba katılarak bulundu.

Hesaba katılmayanlar: çatışma, zıplama, 3 kartta takımın bölünmesi. Önerilen noktalar haritada boş ve düz görünüyor, ama gözle bakılmadı. Betikler ve tam sayılar: `docs/denetim/adalet/`.
