# Gizlilik Politikası — Stash

**Son güncelleme:** 1 Ocak 2027 · Sürüm 1.1

## Kısası

Stash hiçbir veri toplamaz, hiçbir yere bir şey göndermez ve internete hiç
bağlanmaz. Hesap açmanız gerekmez, çünkü hesap diye bir şey yoktur.

Bu bir niyet beyanı değil, kodun doğrulanabilir bir özelliği. İki komutla
kendiniz bakabilirsiniz:

```bash
otool -L /Applications/Stash.app/Contents/MacOS/Stash
nm -u  /Applications/Stash.app/Contents/MacOS/Stash | grep -ci URLSession
```

Birincisinde `Network` veya `CFNetwork` göremezsiniz; ikincisi **0** döner —
uygulama tek bir ağ sembolü bile kullanmıyor. Kaynak kodunda da `URLSession`
dahil hiçbir ağ çağrısı yoktur.

Dürüst olmak gerekirse: `Foundation` bağlı ve Foundation `URLSession`'ı
*içerir*. Yani "ağ içeren hiçbir çerçeve bağlı değil" demek teknik olarak
yanlış olurdu. Doğru olan şu: o yetenek hiç çağrılmıyor, ve ikinci komut bunu
gösteriyor.

Analitik, çökme raporlama, reklam kimliği ve üçüncü taraf SDK de yoktur.

## Stash'in dokunduğu şeyler

Veri toplamamak, hiçbir şey yazmamak demek değil. Açık olalım — bir arşiv
yöneticisi doğası gereği dosyalarınızla çalışır. Yazdığı her şey şunlar:

| Ne | Nerede | Ne zaman silinir |
|---|---|---|
| Çıkardığınız dosyalar, oluşturduğunuz arşivler | Sizin seçtiğiniz yere | Siz silersiniz |
| Geçici çalışma alanı | `$TMPDIR/Stash-Scratch/<süreç no>/` | Uygulama kapanınca, ve her açılışta eski kalıntılar |
| Arayüz dili tercihiniz | `~/Library/Preferences/com.mfk.Stash.plist` | Aşağıdaki komutla |
| **Arşiv seçerken son gittiğiniz klasör** | Aynı dosya, `NSOSPLastRootDirectory` | Aynı komutla |
| Dosya seçme penceresinin boyutu | Aynı dosya | Aynı komutla |
| Açtığınız arşivlerin listesi | Yalnızca çalışırken, bellekte | Dosya → Son Kullanılanlar → Menüyü Temizle |

Başka hiçbir şey yazılmaz.

Son iki satır açıklama istiyor, çünkü ikisi de ilk bakışta beklenmez.

**Son gittiğiniz klasör.** Dosya seçme penceresini macOS yönetiyor ve en son
hangi klasöre gittiğinizi kendi kendine ayar dosyasına yazıyor — Stash'in bir
kararı değil, ama sonuçta diskte duran ve dosyalarınız hakkında bir şey söyleyen
bir kayıt. Bu yüzden listede. Ayar dosyasının tamamını silmek için:

```bash
defaults delete com.mfk.Stash
```

Uygulamayı çöpe atmak bu dosyayı silmez; macOS hiçbir uygulamanın ayarlarını
silmez. Tamamen temizlemek istiyorsanız yukarıdaki komut gerekiyor.

**Açtığınız arşivlerin listesi.** Uygulama açtığınız her arşivi macOS'un "son
belgeler" kaydına bildiriyor ve bunu Dosya → Son Kullanılanlar menüsünde
görüyorsunuz. Ölçtüğümüz kadarıyla bu kayıt **diske düşmüyor**: bir arşiv açıp
`~/Library` altında o dosyanın adını arattığımızda hiçbir şey bulamadık,
`sharedfilelist` kayıtlarında da Stash görünmüyor. Yani liste uygulama kapanınca
gidiyor. Yine de menüden temizleyebilmeniz için **Menüyü Temizle** var — çünkü
göremediğiniz ve silemediğiniz bir geçmiş tutmak, hiçbir şey saklamadığını
söyleyen bir programa yakışmaz.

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

Finder sağ tık eklentisi sandbox içinde çalışır ve dosyalarınızı okumaz.
Yaptığı iki şey var: menüyü hangi klasörlerde göstereceğini bilmek için takılı
disklerin listesini alır, ve siz bir komut seçtiğinizde seçtiğiniz dosyaların
yollarını ana uygulamaya iletir. Dosyaların içeriğine hiç bakmaz.

## Çocuklar

Stash çocuklara yönelik değildir ve kimseden yaş, ad, e-posta dahil hiçbir
kişisel bilgi istemez.

## Bu politika değişirse

Değişiklikler bu sayfada yayımlanır ve üstteki tarih güncellenir. Veri
toplamaya başlamak gibi esaslı bir değişiklik olursa, uygulama içinde
bildirilir — sessizce yapılmaz.

## İletişim

Soru, itiraz veya hata bildirimi için GitHub'daki sorun takibini kullanın:

<https://github.com/bisrunic0de/stash/issues>

Kaynak kodun tamamı aynı adreste. Yukarıdaki iddiaların hiçbirine inanmak
zorunda değilsiniz — komutları çalıştırabilir, kodu okuyabilir, uygulamayı
kendiniz derleyebilirsiniz.

---

# Privacy Policy — Stash

**Last updated:** 1 January 2027 · Version 1.1

## Short version

Stash collects nothing, sends nothing anywhere, and never connects to the
internet. There is no account to create, because there are no accounts.

This is not a statement of intent but a verifiable property of the code. Two
commands let you check it yourself:

```bash
otool -L /Applications/Stash.app/Contents/MacOS/Stash
nm -u  /Applications/Stash.app/Contents/MacOS/Stash | grep -ci URLSession
```

The first shows no `Network` and no `CFNetwork`; the second returns **0** — the
app does not use a single networking symbol. The source contains no networking
calls, `URLSession` included.

To be straight with you: `Foundation` is linked, and Foundation *contains*
`URLSession`. Saying "no framework that provides networking is linked" would
therefore be technically false. What is true is that the capability is never
called, and the second command shows it.

There is no analytics, no crash reporting, no advertising identifier and no
third-party SDK.

## What Stash touches

Collecting nothing is not the same as writing nothing — an archive manager
works with your files by definition. Everything it writes:

| What | Where | When it goes |
|---|---|---|
| Files you extract, archives you create | Wherever you chose | When you delete them |
| Temporary workspace | `$TMPDIR/Stash-Scratch/<pid>/` | When the app quits, and leftovers at every launch |
| Your interface language | `~/Library/Preferences/com.mfk.Stash.plist` | With the command below |
| **The last folder you browsed to** | Same file, `NSOSPLastRootDirectory` | Same command |
| The size of the file-picker window | Same file | Same command |
| The archives you opened | In memory, only while running | File → Open Recent → Clear Menu |

Nothing else is written.

The last two rows need explaining, because neither is obvious.

**The last folder you browsed to.** macOS runs the file picker and writes the
folder you last navigated to into the preferences file by itself — not a
decision Stash made, but a record that ends up on disk and says something about
your files all the same. That is why it is listed. To delete the whole
preferences file:

```bash
defaults delete com.mfk.Stash
```

Dragging the app to the Trash does not delete that file; macOS never deletes
any app's preferences. If you want it gone, the command above is what does it.

**The archives you opened.** The app reports every archive you open to macOS's
recent-documents list, which is what you see under File → Open Recent. As far
as we measured, that record **never reaches disk**: after opening an archive we
searched `~/Library` for its filename and found nothing, and Stash does not
appear in the `sharedfilelist` records either. So the list goes when the app
quits. **Clear Menu** exists anyway, because keeping a history you can neither
see nor erase does not belong in an app that says it keeps nothing.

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

The Finder context-menu extension runs sandboxed and does not read your files.
It does two things: it asks for the list of mounted disks, so it knows where to
offer the menu, and when you pick a command it passes the paths of the files you
selected to the main app. It never looks inside them.

## Children

Stash is not directed at children and asks no one for personal information of
any kind, including age, name or email.

## If this policy changes

Changes are published on this page and the date above is updated. A material
change — starting to collect data, for instance — would be announced inside
the app, not made quietly.

## Contact

For questions, objections or bug reports, use the issue tracker on GitHub:

<https://github.com/bisrunic0de/stash/issues>

The full source is at the same address. You do not have to take any of the
claims above on trust — you can run the commands, read the code, and build the
app yourself.
