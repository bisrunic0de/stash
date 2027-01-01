# Stash

macOS için arşiv yöneticisi. WinRAR'ın Mac'te eksik olan yanını hedefler: arşivi
**açmadan içinde gezinme**, tek dosya çıkarma, var olan arşive ekleme/silme ve
Finder sağ tık entegrasyonu.

## Ne yapar

| | Durum |
|---|---|
| ZIP, 7z, TAR(.gz/.xz/.bz2/.zst), CAB, ISO, CPIO, LHA, XAR okuma | ✅ |
| **RAR / RAR5 okuma** | ✅ |
| ZIP, 7z, TAR.GZ, TAR.XZ, TAR.ZST oluşturma | ✅ |
| ZIP AES-256 şifreleme (yazma) | ✅ |
| 7z / RAR5 şifreli arşiv **açma** | ✅ |
| Arşiv içinde gezinme, arama, tek dosya çıkarma | ✅ |
| Arşive dosya ekleme / silme | ✅ (yeniden yazarak) |
| Bütünlük sınama (test) | ✅ |
| **Arşivden Finder'a sürükle-bırak** | ✅ |
| Uygulama ikonu + markalama | ✅ |
| Finder sağ tık menüsü | ✅ |
| **RAR oluşturma** | ❌ — bkz. aşağısı |
| 7z şifreli **yazma** | ❌ — libarchive desteklemiyor, ZIP AES-256 kullanın |
| Parçalı (multi-volume) arşiv | ❌ — henüz |

### RAR neden oluşturulamıyor?

RAR sıkıştırma algoritması RARLAB'in tescilli mülkü. `unrar` kaynak kodunun
lisansı açıkça "bu koddan RAR sıkıştırıcı türetilemez" diyor. Bu yüzden WinRAR
dışında hiçbir program RAR üretmez — Keka, BetterZip, 7-Zip dahil. Stash RAR
**açar**, üretmek için ZIP (AES-256) veya 7z kullanır.

## Kurulum

```bash
brew install xcodegen
make
```

`make` sırayla xz, zstd, lz4 ve libarchive'ı kaynaktan statik derler,
`Stash.xcodeproj`'u üretir ve uygulamayı derler. `make run` çalıştırır,
`make test` testleri koşar. İlk `make` birkaç dakika sürer; sonrakiler derlenmiş
kitaplıkları yeniden kullanır.

### Sıkıştırıcılar neden kaynaktan derleniyor

macOS; zlib, bzip2, iconv ve libxml2'yi başlıklarıyla birlikte gönderiyor, ama
**liblzma (xz), libzstd ve liblz4 için başlık dosyası yok.** Bunlar olmadan
libarchive o biçimleri sessizce devre dışı bırakıyor ve çalışma anında dışarıdan
`xz` komutunu çağırmaya çalışıyor — normal bir kullanıcının Mac'inde o komut yok.

Önceden bu kitaplıklar Homebrew'dan hazır kopyalanıyordu. Sorun şu ki Homebrew
onları **kurulu olduğu makinenin** macOS sürümüne göre derliyor: macOS 26
çalışan bir Mac'te liblzma ve libzstd asgari 26.0 ile işaretleniyor, oysa
uygulama Info.plist'te macOS 14.0 desteklediğini söylüyor. Bağlayıcı yüzlerce
uyarı veriyor ve ortaya, sistem gereksinimi kimsenin doğrulamadığı bir ikili
çıkıyor — hata yalnızca başka birinin eski Mac'inde görünür.

Artık üçü de tek bir dağıtım hedefiyle kaynaktan derleniyor ve betik sonunda
her kitaplığı denetliyor:

```
Dağıtım hedefi denetimi (beklenen 14.0):
  ✓ libarchive.a → 14.0
  ✓ liblz4.a → 14.0
  ✓ liblzma.a → 14.0
  ✓ libzstd.a → 14.0
```

Biri tutmazsa `make` durur. Bitmiş uygulamanın Homebrew'a hiçbir bağımlılığı
kalmıyor:

```bash
otool -L Stash.app/Contents/MacOS/Stash   # /opt/homebrew göremezsiniz
```

Derleme, proje dizini boşluk içerse bile çalışır: autotools ve libtool boşluklu
yoldan derleyemediği için her şey boşluksuz geçici bir dizinde derlenip
`Vendor/` içine kopyalanıyor.

## Test

```bash
make test
```

`Core/`'un tamamını gerçek arşivler üzerinde sınayan 45 kontrol: her biçimde
gidiş-dönüş, AES-256 şifreleme, yanlış/eksik parola, arşiv düzenleme, bozuk
arşiv yakalama ve path traversal savunması. Testler bilerek `TMPDIR` altında
(yani `/var -> /private/var` sembolik bağının ardında) ve Homebrew `PATH`'ten
çıkarılmış olarak koşuyor — iki gerçek hata tam olarak oradan çıktı.

## Mimari

```
Stash/
├── Core/          libarchive sarmalayıcısı — UI'dan tamamen bağımsız
│   ├── ArchiveReader.swift    listeleme, çıkarma, sınama
│   ├── ArchiveWriter.swift    oluşturma, ekleme, silme
│   ├── ArchiveFormat.swift    biçim ve sıkıştırma seviyeleri
│   └── ArchiveError.swift     libarchive hatalarının tiplenmiş hali
├── Model/         görünüm modelleri, ağaç yapısı, komut protokolü
├── UI/            SwiftUI görünümleri
└── WindowManager  AppKit pencere yönetimi (arşiv başına bir pencere)

StashFinder/        Finder sağ tık eklentisi (sandbox'lı, iş yapmaz, komut iletir)
Vendor/libarchive/ statik derlenmiş libarchive (git'e girmez)
```

`Core` içindeki hiçbir dosya SwiftUI'a bağlı değil; komut satırı aracı ya da
test hedefi olarak da kullanılabilir.

### Finder eklentisi nasıl konuşuyor

Eklenti sandbox'lı ve Finder tarafından istediği zaman öldürülüyor, bu yüzden
arşivleme işini kendisi yapmıyor. Seçimi ana uygulamaya iletiyor:

- Uygulama **çalışıyorsa** → distributed notification
- **Çalışmıyorsa** → `--stash-action` başlatma argümanları

İkisi birlikte, bildirimin dinleyici olmadan gönderilmesi yarışını ortadan
kaldırıyor.

### Geliştirirken çıkan üç hata

Kayda değer, çünkü üçü de sessizce yanlış sonuç üretiyordu:

1. **Türkçe dosya adı TAR yazarken çökertiyordu.** libarchive dosya adlarını C
   locale üzerinden çeviriyor; `setlocale` çağrılmamış bir süreçte locale "C"
   oluyor, çeviri `NULL` dönüyor ve pax yazıcısı onu `strlen`'e veriyor.
   Çözüm: `ArchiveEnvironment` ilk arşiv açılışında locale'i ayarlıyor.

2. **Arşiv içindeki yollar bozuluyordu.** `FileManager.enumerator` alt dosyaları
   kanonik (`/private/var/…`) biçimde döndürürken kök klasörün yolu `/var/…`
   kalıyordu; göreli yolu karakter çıkararak hesaplamak her adı sekiz karakter
   kaydırıp `kaynak//kaynak/dosya.txt` gibi girdiler üretiyordu.

3. **Sıkıştırıcı eksikse sessizce sıkıştırmıyordu.** libarchive, xz derlenmemişse
   `ARCHIVE_WARN` döndürüp düz tar yazmaya devam ediyor — uzantısı `.tar.xz`,
   içeriği sıkıştırılmamış. Artık dönüş değeri denetleniyor ve hata veriliyor.

### Güvenlik

Çıkarma sırasında `ARCHIVE_EXTRACT_SECURE_NODOTDOT` ve `SECURE_SYMLINKS`
etkin; ayrıca her giriş yolu hedef klasörün içinde kalıyor mu diye ayrıca
doğrulanıyor. Bu, WinRAR'ın CVE-2018-20250 açığının sınıfı olan path traversal
saldırısını engelliyor. Parolalar yalnızca bellekte tutuluyor, Keychain'e veya
diske yazılmıyor.

## Sandbox / App Store

Geliştirme derlemesi sandbox'sız. App Store'a göndermek isterseniz:

1. `Stash/Stash.entitlements` içinde `app-sandbox`'ı `true` yapın
2. Kullanıcının seçtiği klasörlere erişimi security-scoped bookmark ile saklayın
3. Ad-hoc imza yerine gerçek Developer ID / dağıtım sertifikası kullanın

libarchive BSD-2-Clause lisanslı ve RAR okuyucuları bağımsız yazılmış, yani
lisans açısından engel yok.

## Piyasaya çıkış durumu (market-ready checklist)

Yapılanlar:
- [x] Ürün adı: **Stash**, tüm bundle ID / modül / arayüz referansları
- [x] Uygulama ikonu (macOS şablonu, 16→1024 tüm boyutlar)
- [x] Arşiv yöneticisi çekirdeği (gez, çıkar, ekle, sil, sına)
- [x] Arşivden Finder'a sürükle-bırak (lazy extraction)
- [x] AES-256 şifreli ZIP, şifreli 7z/RAR açma
- [x] Finder sağ tık eklentisi
- [x] Kendi kendine yeten derleme (Homebrew'a runtime bağımlılığı yok)
- [x] 45 çekirdek testi

Piyasa öncesi kalanlar:
- [ ] **İngilizce yerelleştirme** (şu an arayüz Türkçe; App Store için gerekli)
- [ ] **Developer ID imzası + notarization** (Apple Developer hesabı gerekir — 99$/yıl)
- [ ] Çıkarırken dosya çakışması sorma (üzerine yaz / atla / ikisini de tut)
- [ ] Çoklu seçimi birlikte sürükleme
- [ ] (opsiyonel, WinRAR imzası) parçalı arşiv, onarım kaydı
- [ ] Gizlilik politikası + App Store metinleri/ekran görüntüleri

### Notarization neden şart

macOS, imzasız/notarize edilmemiş uygulamayı "geliştirici doğrulanamadı" diye
engeller; kullanıcı sağ tık → Aç ile zorlamak zorunda kalır. Gerçek dağıtım için:
Apple Developer hesabı → Developer ID sertifikası → `codesign` → `notarytool` →
`stapler`. Bu adımlar senin Apple kimliğini gerektirir, bu yüzden kod tarafı
hazır olsa da bu adımı birlikte, senin hesabınla yapmamız gerekir.
