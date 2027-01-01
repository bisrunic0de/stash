# Gizlilik Politikası — Stash

**Son güncelleme:** 1 Ocak 2027 · Sürüm 1.0

## Kısası

Stash hiçbir veri toplamaz, hiçbir yere bir şey göndermez ve internete hiç
bağlanmaz. Hesap açmanız gerekmez, çünkü hesap diye bir şey yoktur.

Bu bir niyet beyanı değil, kodun doğrulanabilir bir özelliği: uygulama ağ
işlevi içeren hiçbir sistem çerçevesine bağlanmıyor. Kendiniz bakabilirsiniz:

```bash
otool -L /Applications/Stash.app/Contents/MacOS/Stash
```

Listede `Network`, `CFNetwork` veya benzeri bir çerçeve göremezsiniz. Kaynak
kodunda da `URLSession` dahil hiçbir ağ çağrısı yoktur.

Analitik, çökme raporlama, reklam kimliği ve üçüncü taraf SDK de yoktur.

## Stash'in dokunduğu şeyler

Veri toplamamak, hiçbir şey yazmamak demek değil. Açık olalım — bir arşiv
yöneticisi doğası gereği dosyalarınızla çalışır. Yazdığı her şey şunlar:

| Ne | Nerede | Ne zaman silinir |
|---|---|---|
| Çıkardığınız dosyalar, oluşturduğunuz arşivler | Sizin seçtiğiniz yere | Siz silersiniz |
| Geçici çalışma alanı | `$TMPDIR/Stash-Scratch/<süreç no>/` | Uygulama kapanınca, ve her açılışta eski kalıntılar |
| Açtığınız arşivlerin listesi | macOS'un "Son Kullanılanlar" kaydı | Finder → Son Kullanılanları Temizle |
| Arayüz dili tercihiniz | Uygulamanın kendi ayarları | Uygulamayı silince |

Başka hiçbir şey yazılmaz.

### Geçici alan hakkında

İki durumda Stash diske geçici dosya yazar: bir dosyayı arşivden Finder'a
sürüklediğinizde, ve adları gizlenmiş bir arşivi açtığınızda. İkincisi önemli —
o dosya **şifresi çözülmüş** halde diskte durur, çünkü içinde gezinebilmek için
başka yolu yoktur.

Bu yüzden geçici alan süreç başına ayrılmıştır, pencere kapanınca silinir,
uygulama çıkarken kendi klasörünü temizler ve her açılışta eski kalıntıları
süpürür. Yine de bilmeniz gereken bir şey: bilgisayarınız o sırada çökerse
klasör bir sonraki açılışa kadar diskte kalabilir.

### Parolalar

Arşiv parolaları **yalnızca bellekte** tutulur. Keychain'e yazılmaz, diske
yazılmaz, hiçbir yere kaydedilmez. Pencereyi kapattığınızda parola gider.

Bunun sonucu: parolanızı unutursanız Stash size yardım edemez, çünkü
hatırlamıyor. Şifreli bir arşiv oluştururken bu uyarı ekranda yazılıdır.

### Şifrelemenin koruduğu ve korumadığı

ZIP'in AES-256 şifrelemesi dosyaların **içeriğini** korur, **adlarını ve
boyutlarını korumaz**. Parolayı bilmeyen biri arşivi açamaz ama içinde
`maas-bordrosu.pdf` olduğunu görebilir. Bu ZIP biçiminin kendi davranışıdır.

Adların da gizlenmesini isterseniz sıkıştırma ekranındaki **"Dosya adlarını da
gizle"** seçeneğini kullanın.

## İzinler

macOS, Masaüstü, Belgeler, İndirilenler, takılı diskler ve ağ sürücüleri için
izin ister. Stash bu izinleri yalnızca sizin gösterdiğiniz arşivi okumak ve
sizin seçtiğiniz yere çıkarmak için kullanır. İzin kutusunda her birinin
gerekçesi yazılıdır.

Finder sağ tık eklentisi sandbox içinde çalışır ve hiçbir iş yapmaz: yalnızca
seçtiğiniz dosyaların listesini ana uygulamaya iletir.

## Çocuklar

Stash çocuklara yönelik değildir ve kimseden yaş, ad, e-posta dahil hiçbir
kişisel bilgi istemez.

## Bu politika değişirse

Değişiklikler bu sayfada yayımlanır ve üstteki tarih güncellenir. Veri
toplamaya başlamak gibi esaslı bir değişiklik olursa, uygulama içinde
bildirilir — sessizce yapılmaz.

## İletişim

Soru veya itirazlarınız için: *(iletişim adresi eklenecek)*

---

# Privacy Policy — Stash

**Last updated:** 1 January 2027 · Version 1.0

## Short version

Stash collects nothing, sends nothing anywhere, and never connects to the
internet. There is no account to create, because there are no accounts.

This is not a statement of intent but a verifiable property of the code: the
app links against no system framework that provides networking. Check for
yourself:

```bash
otool -L /Applications/Stash.app/Contents/MacOS/Stash
```

You will not find `Network`, `CFNetwork` or anything like them. The source
contains no networking calls, `URLSession` included.

There is no analytics, no crash reporting, no advertising identifier and no
third-party SDK.

## What Stash touches

Collecting nothing is not the same as writing nothing — an archive manager
works with your files by definition. Everything it writes:

| What | Where | When it goes |
|---|---|---|
| Files you extract, archives you create | Wherever you chose | When you delete them |
| Temporary workspace | `$TMPDIR/Stash-Scratch/<pid>/` | When the app quits, and leftovers at every launch |
| The archives you opened | macOS's Recent Items | Finder → Clear Recent Items |
| Your interface language | The app's own preferences | When you delete the app |

Nothing else is written.

### About the temporary workspace

Stash writes temporary files in two cases: when you drag a file out of an
archive, and when you open an archive whose names are hidden. The second one
matters — that file sits on disk **decrypted**, because there is no other way
to browse inside it.

So the workspace is per-process, removed when the window closes, cleaned when
the app quits, and swept at every launch. One thing to know anyway: if your
computer crashes at that moment, the folder can survive until the next launch.

### Passwords

Archive passwords are held **in memory only**. They are never written to the
Keychain, never written to disk, never saved anywhere. Close the window and
the password is gone.

The consequence: if you forget your password, Stash cannot help, because it
does not remember it. That warning is on screen while you create an encrypted
archive.

### What encryption does and does not protect

ZIP's AES-256 protects the **contents** of files, not their **names or sizes**.
Someone without the password cannot open the archive, but can see that
`payslip.pdf` is in it. That is ZIP's own behaviour.

If you want the names hidden too, use **"Hide the file names too"** on the
compression screen.

## Permissions

macOS asks for permission for your Desktop, Documents, Downloads, attached
disks and network volumes. Stash uses them only to read the archive you point
it at and to extract where you choose. Each prompt states its reason.

The Finder context-menu extension runs sandboxed and does no work of its own:
it only passes the list of files you selected to the main app.

## Children

Stash is not directed at children and asks no one for personal information of
any kind, including age, name or email.

## If this policy changes

Changes are published on this page and the date above is updated. A material
change — starting to collect data, for instance — would be announced inside
the app, not made quietly.

## Contact

For questions or objections: *(contact address to be added)*
