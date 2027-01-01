# Ekran görüntüsü çekim listesi — Stash

Bu listeyi senin çekmen gerekiyor: bu Mac'te ekran kaydı iznim yok, yani
uygulamayı göremiyorum.

Altı görüntü yeterli. Sırası önemli — ilki en çok bakılanı, sonuncusu en az.

## Hazırlık

```bash
make run
```

**Her çekimden önce:**

- Pencereyi **1440 × 900** civarına getir. Retina'da 2880 × 1800 PNG çıkar, bu
  her yerde yeterli.
- Masaüstünü temizle, kişisel dosya adı görünmesin.
- Açık arşiv gerçekçi görünsün: "deneme1.txt" değil, bir projeye ya da
  fotoğraf klasörüne benzesin.
- Aydınlık tema. Karanlık tema çekeceksen aynı altı kareyi ikinci kez çek, yarı
  yarıya karıştırma.

**Çekim:** `⇧⌘4` sonra `Boşluk`, pencereye tıkla. Gölgeli, şeffaf arka planlı
PNG çıkar.

## Kareler

### 1 — Arşivin içinde gezinme *(ana görsel)*

Ürünün tamamı bu karede. İçinde klasörler olan bir arşiv aç, bir alt klasöre
gir ki breadcrumb dolu görünsün. Birkaç satır seçili olsun.

Görünmesi gerekenler: breadcrumb, dolu dosya listesi, dört sütun, alt çubuktaki
dosya sayısı ve kazanç oranı.

### 2 — Arşivden Finder'a sürükleme

Ürünü ayıran hareket bu. Üç dosya seç, Masaüstü'ne doğru sürüklemeye başla ve
**bırakmadan** çek. Sürüklenen dosyaların hayaleti görünsün.

Zor kare; birkaç deneme gerekebilir. Olmazsa atla — 1 ve 3 daha önemli.

### 3 — Şifreleme ve dosya adı gizleme

Sıkıştırma ekranını aç, parolayı etkinleştir, **"Dosya adlarını da gizle"**
anahtarını aç. Altındaki açıklama metni okunur olsun.

Bu kare, rakiplerin söylemediği şeyi söylediğimiz yer.

### 4 — Finder sağ tık menüsü

Finder'da bir arşive sağ tıkla, Stash maddeleri görünsün. Menü açıkken çek
(`⇧⌘4` + `Boşluk` menüyü kapatabilir; o zaman tüm ekranı `⇧⌘3` ile alıp kırp).

### 5 — Şifreli arşiv

Kilit rozetli satırların olduğu bir arşiv, alt çubukta "Şifreli" etiketi. Adları
gizlenmiş bir arşiv açarsan "Adlar gizli" etiketi de görünür — o daha iyi.

### 6 — İngilizce arayüz

Dili İngilizce yap, 1. kareyi tekrarla. İngilizce sayfa için gerekli.

## Çekimden sonra

Dosyaları `docs/ekran-goruntuleri/` altına şu adlarla koy:

```
01-gezinme.png      01-browse.png
02-surukleme.png    02-drag.png
03-sifreleme.png    03-encryption.png
04-finder.png       04-finder.png
05-sifreli.png      05-encrypted.png
```

Bana haber ver; sayfada nasıl kullanılacağını ve hangi açıklama metninin
altına geleceğini yazarım.

## Dikkat

- **Sürüm numarası görünmesin.** 0.1.0 yazan bir kare, 1.0 çıktığında yalan
  olur.
- **Kendi dosya adların görünmesin.** Ekran görüntüleri kalıcıdır.
- Pencere başlığındaki arşiv adı da bir kişisel veridir; nötr bir ad kullan.
