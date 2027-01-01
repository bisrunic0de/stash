# Stash

macOS için arşiv yöneticisi. WinRAR'ın Mac'te eksik olan yanını hedefler: arşivi
**açmadan içinde gezinme**, tek dosya çıkarma, var olan arşive ekleme/silme ve
Finder sağ tık entegrasyonu.

Arayüz Türkçe ve İngilizce; dili uygulamanın içinden değiştirebilirsiniz.

## Ne yapar

| | |
|---|---|
| Arşivi açmadan içinde gezinme, arama, tek dosya çıkarma | ✅ |
| **RAR / RAR5 okuma** | ✅ |
| ZIP, 7z, TAR(.gz/.xz/.bz2/.zst), CAB, ISO, CPIO, LHA, XAR okuma | ✅ |
| ZIP, 7z, TAR, TAR.GZ, TAR.XZ, TAR.ZST oluşturma | ✅ |
| ZIP AES-256 şifreleme · şifreli 7z/RAR5 **açma** | ✅ |
| Şifreli arşivde **dosya adlarını da gizleme** | ✅ — bkz. aşağısı |
| Arşive dosya ekleme / silme | ✅ (arşivi yeniden yazarak) |
| **Arşivden Finder'a sürükle-bırak**, çoklu seçim dahil | ✅ |
| Finder'dan arşive sürükleyip bırakma, klasörün içine | ✅ |
| Bütünlük sınama | ✅ |
| **RAR oluşturma** | ❌ — bkz. aşağısı |
| 7z şifreli **yazma** | ❌ — libarchive desteklemiyor |
| Parçalı (multi-volume) arşiv | ❌ |

## Kurulum

Henüz yayınlanmış bir sürüm yok. Kaynaktan derlemek için:

```bash
brew install xcodegen
make
make run
```

İlk `make` birkaç dakika sürer: xz, zstd, lz4 ve libarchive kaynaktan statik
derlenir. Sonraki derlemeler bunları yeniden kullanır.

## RAR neden oluşturulamıyor?

RAR sıkıştırma algoritması RARLAB'in tescilli mülkü. `unrar` kaynak kodunun
lisansı açıkça "bu koddan RAR sıkıştırıcı türetilemez" diyor. Bu yüzden WinRAR
dışında hiçbir program RAR üretmez — Keka, BetterZip, 7-Zip dahil. Stash RAR
**açar**, üretmek için ZIP (AES-256) veya 7z kullanır.

## Şifreleme: içerik ve dosya adları ayrı şeyler

ZIP'in AES-256 şifrelemesi **içeriği** korur ama **dosya adlarını ve
boyutlarını korumaz**. Parolayı bilmeyen biri arşivi açamaz, ama içinde
`maas-bordrosu.pdf` olduğunu görebilir. Bu ZIP biçiminin kendi özelliği, bir
eksiklik değil — ve çoğu araç bunu söylemez.

Bunu önemseyenler için sıkıştırma ekranında **"Dosya adlarını da gizle"**
seçeneği var: her şey tek bir iç arşive sarılıp o şifrelenir, dışarıdan tek bir
anlamsız ad görünür. Bedeli kutunun altında yazıyor — o arşivde "içinde
gezinme" ve tek dosya çıkarma çalışmaz, çünkü sarmalayıcının içeriğine ancak
baştan sona okuyarak ulaşılır. Stash kendi ürettiği böyle bir arşivi açarken
katmanı kendisi soyar, siz sarmalayıcıyı görmezsiniz.

## Güvenlik

Çıkarma sırasında `ARCHIVE_EXTRACT_SECURE_NODOTDOT` ve `SECURE_SYMLINKS`
etkin; ayrıca her giriş yolu hedef klasörün içinde kalıyor mu diye ayrıca
doğrulanıyor. Bu, WinRAR'ın CVE-2018-20250 açığının sınıfı olan path traversal
saldırısını engelliyor.

Var olan bir dosyanın üzerine hiçbir zaman sorulmadan yazılmaz: çakışmada
**üzerine yaz / atla / ikisini de tut** seçenekleri sunulur, ve bir işleyici
verilmediğinde varsayılan davranış veri kaybettirmeyen seçenektir.

Parolalar yalnızca bellekte tutulur; Keychain'e veya diske yazılmaz.

---

# Geliştirme

```bash
make          # kitaplıkları derle, projeyi üret, uygulamayı derle
make run      # çalıştır
make test     # testler + çeviri bütünlüğü
make dmg      # dağıtım paketi (imzasız da çalışır)
```

## Test

`make test` üç şey koşar:

- **84 çekirdek kontrolü** — her biçimde gidiş-dönüş, AES-256, yanlış/eksik
  parola, arşiv düzenleme, bozuk arşiv yakalama, path traversal savunması,
  çakışma politikaları, 5000 kat iç içe klasör.
- **20 model kontrolü** — sarmalayıcı arşivi şeffaf açma ve çoklu sürükleme;
  bunlar `Core/`'un erişemediği katmanda yaşıyor.
- **Çeviri bütünlüğü** — 134 metnin tamamının İngilizce karşılığı var mı, ve
  koda gömülü kalmış Türkçe metin var mı.

Testler bilerek `TMPDIR` altında (yani `/var -> /private/var` sembolik bağının
ardında) ve Homebrew `PATH`'ten çıkarılmış olarak koşuyor — birkaç gerçek hata
tam olarak oradan çıktı.

Her push'ta GitHub Actions aynı üçünü ve eşzamanlılık uyarı sayısını denetler.

## Mimari

```
Stash/
├── Core/          libarchive sarmalayıcısı — UI'dan tamamen bağımsız
│   ├── ArchiveReader.swift    listeleme, çıkarma, sınama
│   ├── ArchiveWriter.swift    oluşturma, ekleme, silme
│   ├── ArchiveFormat.swift    biçim ve sıkıştırma seviyeleri
│   └── ArchiveScratch.swift   süreç başına geçici alan
├── Model/         görünüm modelleri, ağaç yapısı, komut protokolü
├── UI/            SwiftUI görünümleri + AppKit dosya listesi
└── WindowManager  arşiv başına bir pencere

StashFinder/        Finder sağ tık eklentisi (sandbox'lı, iş yapmaz, komut iletir)
Vendor/libarchive/  kaynaktan derlenen statik kitaplıklar (git'e girmez)
docs/               mühendislik raporları
```

`Core` içindeki hiçbir dosya SwiftUI'a bağlı değil; komut satırı aracı ya da
test hedefi olarak da kullanılabilir.

Dosya listesi SwiftUI `Table` değil `NSTableView`: bir SwiftUI tablosunda
sürükleme oturumu tek öğe taşıyabiliyor, oysa arşivden birkaç dosyayı birlikte
çekebilmek bu uygulamanın ana hareketlerinden biri.

## Sıkıştırıcılar neden kaynaktan derleniyor

macOS; zlib, bzip2, iconv ve libxml2'yi başlıklarıyla birlikte gönderiyor, ama
**liblzma (xz), libzstd ve liblz4 için başlık dosyası yok.** Bunlar olmadan
libarchive o biçimleri sessizce devre dışı bırakıyor ve çalışma anında dışarıdan
`xz` komutunu çağırmaya çalışıyor — normal bir kullanıcının Mac'inde o komut yok.

Eskiden bu kitaplıklar Homebrew'dan hazır kopyalanıyordu. Sorun şu ki Homebrew
onları **kurulu olduğu makinenin** macOS sürümüne göre derliyor: macOS 26
çalışan bir Mac'te liblzma asgari 26.0 ile işaretleniyor, oysa uygulama macOS
14.0 desteklediğini söylüyor. Ortaya, sistem gereksinimi kimsenin doğrulamadığı
bir ikili çıkıyor — hata yalnızca başka birinin eski Mac'inde görünür.

Artık üçü de tek bir dağıtım hedefiyle kaynaktan derleniyor ve betik sonunda her
kitaplığı denetliyor; biri tutmazsa `make` durur. Bitmiş uygulamanın Homebrew'a
hiçbir bağımlılığı kalmıyor:

```bash
otool -L Stash.app/Contents/MacOS/Stash   # /opt/homebrew göremezsiniz
```

Derleme, proje dizini boşluk içerse bile çalışır: autotools boşluklu yoldan
derleyemediği için her şey boşluksuz geçici bir dizinde derlenip kopyalanıyor.

## Dağıtım

Doğrudan indirme hedefleniyor (Developer ID + notarization), App Store değil:
Stash'in geniş dosya erişimi ve Finder eklentisi sandbox'a sokulmayı
gerektirirdi. Uygulama sandbox'sız, hardened runtime açık ve hiçbir hardened
runtime istisnası kullanmıyor.

libarchive BSD-2-Clause lisanslı ve RAR okuyucuları bağımsız yazılmış, yani
lisans açısından engel yok.

## Mühendislik geçmişi

`docs/` altında dört rapor var: bir denetim, onarımı, ürünleşme turu ve tam bir
sağlamlaştırma denetimi. Hangi hatanın neden çıktığı ve nasıl kapatıldığı orada
yazılı — bu README'de değil, çünkü burası ürünü anlatıyor.
