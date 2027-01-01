# Tanıtım metinleri — Stash

Doğrudan indirme için hazırlanmış hazır metinler. Her biri kopyalanıp
kullanılacak şekilde yazıldı; uzunluklar indirme sitelerinin alışıldık
sınırlarına göre.

Bir kural: buradaki hiçbir cümle uygulamanın yapmadığı bir şeyi söylemiyor.
Kısıtlar da aynı sayfada, saklanmadan.

---

## Türkçe

### Slogan (40 karaktere kadar)

> Arşivi açmadan içinde gez.

Alternatifler:
> Mac'te arşivler nihayet klasör gibi.
> Aç, gez, tek dosyayı al.

### Tek cümle (80 karaktere kadar)

> macOS için arşiv yöneticisi: arşivi açmadan içinde gezin, tek dosya çıkarın.

### Kısa açıklama (2–3 cümle)

> Stash, arşivi bir kutu değil klasör gibi görür. Çift tıklayın, içinde gezinin,
> aradığınız tek dosyayı Masaüstü'ne sürükleyin — arşivin tamamını açmadan.
> RAR dahil her şeyi okur, ZIP'i AES-256 ile şifreler.

### Uzun açıklama

> Mac'te bir arşivi açmanın tek yolu onu tamamen çıkarmaktır. İçinde tek bir
> dosya aradığınızda bile. Stash bunu değiştirir.
>
> Arşivi çift tıklayın ve Finder'daymış gibi içinde gezinin: klasörlere girin,
> arama yapın, boyutlara bakın. Aradığınızı bulunca sürükleyip Masaüstü'ne
> bırakın — yalnızca o dosya çıkarılır, diğerlerine dokunulmaz. Var olan bir
> arşive dosya ekleyebilir, içinden dosya silebilirsiniz.
>
> RAR ve RAR5 dahil okuyabildiği her biçimi açar; ZIP, 7z ve tar ailesini
> oluşturur. Şifreleme için ZIP AES-256 kullanır ve isterseniz dosya adlarını
> da gizler — çoğu aracın söylemediği şeyi söyler: sıradan bir şifreli ZIP'te
> dosya adları herkese görünür.
>
> Finder sağ tık menüsüne yerleşir. İnternete hiç bağlanmaz, hiçbir veri
> toplamaz, hesap istemez.

### Özellikler

- Arşivi açmadan içinde gezinme, arama ve tek dosya çıkarma
- Arşivden Finder'a sürükle-bırak, çoklu seçim dahil
- RAR ve RAR5 okuma; ZIP, 7z, TAR, TAR.GZ, TAR.XZ, TAR.ZST oluşturma
- ZIP AES-256 şifreleme, isteğe bağlı dosya adı gizleme
- Şifreli 7z ve RAR5 arşivlerini açma
- Var olan arşive ekleme ve arşivden silme
- Finder sağ tık menüsü
- Arşiv bütünlüğü sınama
- Türkçe ve İngilizce; dil uygulama içinden değiştirilebilir
- İnternet bağlantısı yok, telemetri yok, hesap yok

### Yapamadıkları

Bunları sitede gizlemeyin — kullanıcı indirdikten sonra öğrenirse güven kaybı
olur, baştan bilirse tercih olur.

- **RAR oluşturamaz.** Algoritma RARLAB'in tescilli mülkü ve lisansı türetmeyi
  yasaklıyor; WinRAR dışında hiçbir program RAR üretmez.
- **Şifreli 7z yazamaz.** Kullandığı kitaplık bunu desteklemiyor. Şifreleme
  için ZIP AES-256 var.
- **Parçalı (multi-volume) arşiv desteği yok.**

### Sistem gereksinimi

macOS 14.0 (Sonoma) veya üstü · Apple Silicon ve Intel (evrensel ikili)

Uygulama imzasız dağıtılıyor: ilk açılışta Sistem Ayarları → Gizlilik ve
Güvenlik'ten bir kez izin vermek gerekiyor. Tek seferlik.

### Anahtar kelimeler

arşiv, zip, rar, 7z, tar, aç, sıkıştır, şifrele, arşiv yöneticisi, winrar, keka

---

## English

### Tagline (up to 40 characters)

> Walk inside an archive.

Alternatives:
> Archives that behave like folders.
> Open it, walk in, take one file.

### One line (up to 80 characters)

> A macOS archive manager: browse inside an archive, take one file out.

### Short description (2–3 sentences)

> Stash treats an archive as a folder rather than a box. Double-click it, walk
> around inside, drag the one file you want to your Desktop — without unpacking
> the rest. It reads everything including RAR, and encrypts ZIP with AES-256.

### Long description

> On a Mac, the only way into an archive is to unpack all of it. Even when you
> want one file. Stash changes that.
>
> Double-click an archive and move around inside it the way you would in
> Finder: open folders, search, check sizes. Found it? Drag it to your Desktop —
> only that file is extracted, the rest is untouched. You can add files to an
> existing archive and delete files from one.
>
> It opens every format it can read, RAR and RAR5 included, and creates ZIP, 7z
> and the tar family. For encryption it uses ZIP AES-256 and can hide the file
> names as well — saying out loud what most tools leave out: in an ordinary
> encrypted ZIP, the file names are visible to everyone.
>
> It adds itself to Finder's context menu. It never connects to the internet,
> collects nothing, and asks for no account.

### Features

- Browse, search and extract single files without unpacking the archive
- Drag out to Finder, multiple selection included
- Reads RAR and RAR5; creates ZIP, 7z, TAR, TAR.GZ, TAR.XZ, TAR.ZST
- ZIP AES-256 encryption, with optional file-name hiding
- Opens encrypted 7z and RAR5 archives
- Add to and delete from existing archives
- Finder context menu
- Archive integrity check
- Turkish and English, switchable inside the app
- No network, no telemetry, no account

### What it cannot do

Do not bury these. A user who finds out after downloading loses trust; one who
knows upfront makes a choice.

- **Cannot create RAR.** The algorithm is RARLAB's property and its licence
  forbids deriving a compressor; no program but WinRAR makes RAR files.
- **Cannot write encrypted 7z.** The underlying library has no support for it.
  ZIP AES-256 is there for encryption.
- **No multi-volume archives.**

### System requirement

macOS 14.0 (Sonoma) or later · Apple Silicon and Intel (universal binary)

The app ships unsigned: the first launch needs a one-time approval in System
Settings → Privacy & Security. Once only.

### Keywords

archive, zip, rar, 7z, tar, unarchiver, compress, encrypt, archive manager
