//
//  Round-trip tests for Stash's libarchive wrapper.
//
//  Deliberately not an XCTest bundle: Core/ has no UI dependency, so the whole
//  suite compiles into one binary that runs in a second and can be pointed at a
//  throwaway directory. `scripts/run-tests.sh` builds and runs it.
//
//  Run with a stripped PATH — several checks exist to catch libarchive silently
//  shelling out to a Homebrew binary instead of using its compiled-in codecs.
//

import Foundation

setvbuf(stdout, nil, _IONBF, 0)

// Minimal harness that exercises Core/ without any UI.
var failures = 0
var checks = 0

func check(_ label: String, _ condition: @autoclosure () -> Bool) {
    checks += 1
    if condition() { print("  ok   \(label)") }
    else { print("  FAIL \(label)"); failures += 1 }
}

func expectThrows<E: Error & Equatable>(_ label: String, _ expected: E, _ body: () throws -> Void) {
    checks += 1
    do {
        try body()
        print("  FAIL \(label) — hata bekleniyordu, olmadı")
        failures += 1
    } catch let error as E where error == expected {
        print("  ok   \(label)")
    } catch {
        print("  FAIL \(label) — beklenen \(expected), gelen \(error)")
        failures += 1
    }
}

let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let source = root.appendingPathComponent("kaynak")
let out = root.appendingPathComponent("cikti")
try? fm.removeItem(at: source); try? fm.removeItem(at: out)
try fm.createDirectory(at: source.appendingPathComponent("alt/derin"), withIntermediateDirectories: true)
try fm.createDirectory(at: out, withIntermediateDirectories: true)

// Turkish filenames and a large-ish file to make compression measurable.
try "merhaba dünya".write(to: source.appendingPathComponent("günlük.txt"), atomically: true, encoding: .utf8)
try String(repeating: "sıkıştırılabilir veri ", count: 5000)
    .write(to: source.appendingPathComponent("alt/büyük.txt"), atomically: true, encoding: .utf8)
try "derinlerde".write(to: source.appendingPathComponent("alt/derin/iğne.txt"), atomically: true, encoding: .utf8)

print("\n[1] ZIP oluştur ve listele")
let zip = root.appendingPathComponent("test.zip")
try ArchiveWriter.create(sources: [source], destination: zip, format: .zip, level: .maximum)
let zipList = try ArchiveReader.list(url: zip)
check("dosya sayısı 3", zipList.fileCount == 3)
check("biçim ZIP", zipList.formatName.contains("ZIP"))
check("şifreli değil", !zipList.isEncrypted)
check("türkçe ad korundu", zipList.entries.contains { $0.path.hasSuffix("günlük.txt") })
check("iç içe yol korundu", zipList.entries.contains { $0.path.hasSuffix("alt/derin/iğne.txt") })
// Regression: entry names were once built by subtracting character counts from
// two URLs that disagreed about the /private prefix, producing "kaynak//kaynak/…".
check("girdi adlarında çift eğik çizgi yok", zipList.entries.allSatisfy { !$0.path.contains("//") })
check("her girdi kökten başlıyor", zipList.entries.allSatisfy { $0.path == "kaynak" || $0.path.hasPrefix("kaynak/") })
check("girdi adları mutlak yol değil", zipList.entries.allSatisfy { !$0.path.hasPrefix("/") })
let zipSize = try fm.attributesOfItem(atPath: zip.path)[.size] as! Int
check("sıkıştırma işe yaradı", Int64(zipSize) < zipList.totalUncompressedSize / 2)

print("\n[2] Ağaç yapısı")
let tree = ArchiveNode.tree(from: zipList.entries)
check("kökte tek klasör", tree.children.count == 1 && tree.children[0].name == "kaynak")
check("klasör boyutu toplandı", tree.children[0].size == zipList.totalUncompressedSize)
var leafCount = 0
var walk = [tree]
while let node = walk.popLast() {
    if !node.isDirectory { leafCount += 1 }
    walk.append(contentsOf: node.children)
}
check("yaprak sayısı", leafCount == 3)

print("\n[3] Tamamını çıkar ve içerik karşılaştır")
let extracted = out.appendingPathComponent("tam")
try ArchiveReader.extract(url: zip, to: extracted)
let recovered = try String(contentsOf: extracted.appendingPathComponent("kaynak/günlük.txt"), encoding: .utf8)
check("içerik birebir aynı", recovered == "merhaba dünya")
check("derin dosya çıktı", fm.fileExists(atPath: extracted.appendingPathComponent("kaynak/alt/derin/iğne.txt").path))

print("\n[4] Seçmeli çıkarma")
let partial = out.appendingPathComponent("kismi")
let count = try ArchiveReader.extract(url: zip, paths: ["kaynak/alt/derin"], to: partial)
check("sadece seçilen çıktı", count == 2)  // klasör + dosya
check("iğne var", fm.fileExists(atPath: partial.appendingPathComponent("kaynak/alt/derin/iğne.txt").path))
check("günlük yok", !fm.fileExists(atPath: partial.appendingPathComponent("kaynak/günlük.txt").path))

print("\n[5] AES-256 şifreli ZIP")
let secure = root.appendingPathComponent("gizli.zip")
try ArchiveWriter.create(sources: [source], destination: secure,
                         format: .zip, level: .normal, password: "parola123")
let secureList = try ArchiveReader.list(url: secure, password: "parola123")
check("şifreli olarak işaretlendi", secureList.isEncrypted)
check("parolayla listelenebiliyor", secureList.fileCount == 3)
expectThrows("yanlış parola reddedildi", ArchiveError.wrongPassword) {
    try ArchiveReader.extract(url: secure, to: out.appendingPathComponent("kotu"), password: "yanlış")
}
expectThrows("parolasız reddedildi", ArchiveError.passwordRequired) {
    try ArchiveReader.extract(url: secure, to: out.appendingPathComponent("bos"))
}
let opened = out.appendingPathComponent("acildi")
try ArchiveReader.extract(url: secure, to: opened, password: "parola123")
check("doğru parolayla açıldı",
      (try? String(contentsOf: opened.appendingPathComponent("kaynak/günlük.txt"), encoding: .utf8)) == "merhaba dünya")

print("\n[6] 7z")
let sevenZip = root.appendingPathComponent("test.7z")
try ArchiveWriter.create(sources: [source], destination: sevenZip, format: .sevenZip, level: .maximum)
let sevenList = try ArchiveReader.list(url: sevenZip)
check("7z listelendi", sevenList.fileCount == 3)
check("biçim 7-Zip", sevenList.formatName.lowercased().contains("7-zip"))
let sevenSize = try fm.attributesOfItem(atPath: sevenZip.path)[.size] as! Int
check("7z, zip'ten küçük", sevenSize < zipSize)

print("\n[7] TAR.GZ, TAR.XZ, TAR.ZST")
for format in [ArchiveFormat.tarGz, .tarXz, .tarZst] {
    let url = root.appendingPathComponent("test.\(format.fileExtension)")
    try ArchiveWriter.create(sources: [source], destination: url, format: format)
    let listing = try ArchiveReader.list(url: url)
    let onDisk = try fm.attributesOfItem(atPath: url.path)[.size] as! Int
    check("\(format.displayName) okundu", listing.fileCount == 3)
    check("\(format.displayName) filtresi tanındı", !listing.filterNames.isEmpty)
    // The bug this catches: a missing compressor makes libarchive quietly emit a
    // plain tar with the right extension.
    check("\(format.displayName) gerçekten sıkıştırdı",
          Int64(onDisk) < listing.totalUncompressedSize / 2)
    let round = out.appendingPathComponent("tur-\(format.rawValue)")
    try ArchiveReader.extract(url: url, to: round)
    check("\(format.displayName) geri açıldı",
          (try? String(contentsOf: round.appendingPathComponent("kaynak/günlük.txt"), encoding: .utf8)) == "merhaba dünya")
}

print("\n[8] Arşivi düzenle: ekle / sil")
let editable = root.appendingPathComponent("duzenlenebilir.zip")
try ArchiveWriter.create(sources: [source], destination: editable, format: .zip)
let extra = root.appendingPathComponent("eklenen.txt")
try "sonradan eklendi".write(to: extra, atomically: true, encoding: .utf8)
try ArchiveWriter.add(sources: [extra], to: editable)
let afterAdd = try ArchiveReader.list(url: editable)
check("ekleme sonrası 4 dosya", afterAdd.fileCount == 4)
try ArchiveWriter.remove(paths: ["kaynak/alt/derin/iğne.txt"], from: editable)
let afterRemove = try ArchiveReader.list(url: editable)
check("silme sonrası 3 dosya", afterRemove.fileCount == 3)
check("silinen gerçekten yok", !afterRemove.entries.contains { $0.path.hasSuffix("iğne.txt") })
check("diğerleri duruyor", afterRemove.entries.contains { $0.path.hasSuffix("eklenen.txt") })

print("\n[9] Bütünlük sınama")
try ArchiveReader.test(url: zip)
check("sağlam arşiv geçti", true)
let corrupted = root.appendingPathComponent("bozuk.zip")
try fm.copyItem(at: zip, to: corrupted)
let handle = try FileHandle(forUpdating: corrupted)
try handle.seek(toOffset: 200)
handle.write(Data(repeating: 0xFF, count: 400))
try handle.close()
checks += 1
do {
    try ArchiveReader.test(url: corrupted)
    print("  FAIL bozuk arşiv fark edilmedi"); failures += 1
} catch {
    print("  ok   bozuk arşiv yakalandı")
}

print("\n[10] Path traversal (zip-slip) savunması")
let evil = root.appendingPathComponent("kotucu.zip")
check("kötücül arşiv hazır", fm.fileExists(atPath: evil.path))
if fm.fileExists(atPath: evil.path) {
    let target = out.appendingPathComponent("guvenli")
    checks += 1
    do {
        try ArchiveReader.extract(url: evil, to: target)
        // libarchive may skip the entry instead of failing; either is safe as
        // long as nothing lands outside the destination.
        let escaped = out.appendingPathComponent("KACTI.txt")
        if fm.fileExists(atPath: escaped.path) {
            print("  FAIL dosya hedef klasörün dışına çıktı"); failures += 1
        } else {
            print("  ok   dışarı kaçış engellendi")
        }
    } catch {
        print("  ok   dışarı kaçış engellendi (\(error))")
    }
}

print("\n[11] Çakışma: aynı klasöre ikinci kez çıkarma")
let twice = out.appendingPathComponent("ikikez")
try ArchiveReader.extract(url: zip, to: twice)
let daily = twice.appendingPathComponent("kaynak/günlük.txt")
try "elle değiştirildi".write(to: daily, atomically: true, encoding: .utf8)

// Regression: safeDestination standardised the target, and `standardizedFileURL`
// drops the /private prefix as soon as the path exists. Under TMPDIR that turned
// every second pass into "unsafe path" — a security guard rejecting a legitimate
// extraction. The first extraction here always passed; only this one caught it.
checks += 1
do {
    try ArchiveReader.extract(url: zip, to: twice)     // varsayılan: ikisini de tut
    print("  ok   ikinci çıkarma reddedilmedi")
} catch {
    print("  FAIL ikinci çıkarma reddedildi — \(error)"); failures += 1
}
check("çakışmada var olan dosya korundu",
      (try? String(contentsOf: daily, encoding: .utf8)) == "elle değiştirildi")
check("çakışan kopya 'günlük 2.txt' olarak yazıldı",
      fm.fileExists(atPath: twice.appendingPathComponent("kaynak/günlük 2.txt").path))

try ArchiveReader.extract(url: zip, to: twice, onConflict: { _ in .skip })
check("atla seçildiğinde dosya değişmedi",
      (try? String(contentsOf: daily, encoding: .utf8)) == "elle değiştirildi")

try ArchiveReader.extract(url: zip, to: twice, onConflict: { _ in .overwrite })
check("üzerine yaz seçildiğinde arşivdeki içerik geldi",
      (try? String(contentsOf: daily, encoding: .utf8)) == "merhaba dünya")

print("\n[12] Şifreleyemeyen biçime parola verilmesi")
let noEncrypt7z = root.appendingPathComponent("olmaz.7z")
expectThrows("7z parolayı sessizce yutmuyor", ArchiveError.encryptionUnsupported("7z")) {
    try ArchiveWriter.create(sources: [source], destination: noEncrypt7z,
                             format: .sevenZip, password: "parola123")
}
expectThrows("TAR.GZ parolayı sessizce yutmuyor", ArchiveError.encryptionUnsupported("TAR.GZ")) {
    try ArchiveWriter.create(sources: [source], destination: root.appendingPathComponent("olmaz.tar.gz"),
                             format: .tarGz, password: "parola123")
}
check("reddedilen çağrı yarım dosya bırakmadı", !fm.fileExists(atPath: noEncrypt7z.path))

print("\n[13] Şifreli arşivi düzenlemek şifreyi düşürmüyor")
let editSecure = root.appendingPathComponent("duzenli-gizli.zip")
try ArchiveWriter.create(sources: [source], destination: editSecure, format: .zip, password: "parola123")
try ArchiveWriter.add(sources: [extra], to: editSecure, password: "parola123")
let secureAfter = try ArchiveReader.list(url: editSecure, password: "parola123")
check("düzenleme sonrası hâlâ şifreli", secureAfter.isEncrypted)
check("düzenleme sonrası dosya eklendi", secureAfter.fileCount == 4)
expectThrows("düzenlenmiş arşiv parolasız açılamıyor", ArchiveError.passwordRequired) {
    try ArchiveReader.extract(url: editSecure, to: out.appendingPathComponent("gizli-sonrasi"))
}

print("\n[14] Boş seçim sessizce başarılı sayılmıyor")
expectThrows("boş seçimle çıkarma reddedildi", ArchiveError.emptySelection) {
    try ArchiveReader.extract(url: zip, paths: [], to: out.appendingPathComponent("bosecim"))
}

print("\n[15] Adları gizleyen şifreli arşiv")
let hidden = root.appendingPathComponent("adlar-gizli.zip")
try ArchiveWriter.create(sources: [source], destination: hidden, format: .zip,
                         level: .normal, password: "parola123", hidesFileNames: true)

let outside = try ArchiveReader.list(url: hidden)
check("dışarıdan tek girdi görünüyor", outside.entries.filter { !$0.isDirectory }.count == 1)
check("görünen ad nötr", outside.entries.contains { $0.path == ArchiveWriter.hiddenContentsName })
check("gerçek dosya adları sızmıyor", !outside.entries.contains { $0.path.contains("günlük") })
check("şifreli olarak işaretli", outside.isEncrypted)
expectThrows("parolasız açılamıyor", ArchiveError.passwordRequired) {
    try ArchiveReader.extract(url: hidden, to: out.appendingPathComponent("gizli-dis"))
}

let stage = out.appendingPathComponent("gizli-ic")
try ArchiveReader.extract(url: hidden, to: stage, password: "parola123")
let innerList = try ArchiveReader.list(url: stage.appendingPathComponent(ArchiveWriter.hiddenContentsName))
check("içeride gerçek dosyalar duruyor", innerList.fileCount == 3)
check("türkçe adlar korunmuş", innerList.entries.contains { $0.path.hasSuffix("günlük.txt") })
check("iç içe yol korunmuş", innerList.entries.contains { $0.path.hasSuffix("alt/derin/iğne.txt") })

expectThrows("parolasız gizleme reddedildi", ArchiveError.passwordRequired) {
    try ArchiveWriter.create(sources: [source], destination: root.appendingPathComponent("olmaz-gizli.zip"),
                             format: .zip, hidesFileNames: true)
}
expectThrows("7z ile gizleme reddedildi", ArchiveError.encryptionUnsupported("7z")) {
    try ArchiveWriter.create(sources: [source], destination: root.appendingPathComponent("olmaz-gizli.7z"),
                             format: .sevenZip, password: "parola123", hidesFileNames: true)
}

print("\n[16] İlerleme, fazladan geçiş olmadan ölçülüyor")
var samples: [(done: Int64, total: Int64)] = []
try ArchiveReader.extract(url: zip, to: out.appendingPathComponent("ilerleme"),
                          progress: { p in samples.append((p.completedUnits, p.totalUnits)) })
let zipOnDisk = Int64(try fm.attributesOfItem(atPath: zip.path)[.size] as! Int)
check("ilerleme raporlandı", !samples.isEmpty)
// Toplam artık girdilerin açılmış boyutu değil, arşiv dosyasının kendi boyutu:
// bunu öğrenmek için arşivi ikinci kez okumak gerekmiyor.
check("toplam, arşiv dosyasının boyutu", samples.allSatisfy { $0.total == zipOnDisk })
let pairs = Swift.zip(samples, samples.dropFirst())
check("ilerleme geri gitmiyor", pairs.allSatisfy { $0.done <= $1.done })
check("sonunda tamamlanıyor", samples.last?.done == zipOnDisk)

print("\n[17] Düzenleme arşivi sessizce şişirmiyor")
// Hiçbir biçim yazıldığı sıkıştırma seviyesini kaydetmez, o yüzden geri
// kazanılamaz. Varsayılan "normal"di ve "en iyi" ile üretilmiş arşivleri her
// düzenlemede büyütüyordu; artık varsayılan en iyi.
func sizeOf(_ url: URL) throws -> Int64 {
    Int64(try fm.attributesOfItem(atPath: url.path)[.size] as! Int)
}
let bestCopy = root.appendingPathComponent("duzen-eniyi.zip")
let storeCopy = root.appendingPathComponent("duzen-saklama.zip")
let defaultCopy = root.appendingPathComponent("duzen-varsayilan.zip")
for url in [bestCopy, storeCopy, defaultCopy] {
    try? fm.removeItem(at: url)
    try fm.copyItem(at: zip, to: url)
}
try ArchiveWriter.add(sources: [extra], to: bestCopy, level: .maximum)
try ArchiveWriter.add(sources: [extra], to: storeCopy, level: .store)
try ArchiveWriter.add(sources: [extra], to: defaultCopy)
let bestSize = try sizeOf(bestCopy)
let storeSize = try sizeOf(storeCopy)
let defaultSize = try sizeOf(defaultCopy)
check("seviye gerçekten uygulanıyor", bestSize < storeSize)
check("varsayılan artık en iyi seviye", defaultSize == bestSize)
let afterEdit = try ArchiveReader.list(url: defaultCopy)
check("düzenleme sonrası içerik duruyor", afterEdit.fileCount == 4)

print("\n[18] Düz TAR artık düzenlenebiliyor")
let plainTar = root.appendingPathComponent("duz.tar")
try ArchiveWriter.create(sources: [source], destination: plainTar, format: .tar)
let tarList = try ArchiveReader.list(url: plainTar)
check("TAR oluşturuldu", tarList.fileCount == 3)
let plainTarSize = try sizeOf(plainTar)
check("TAR sıkıştırmasız", plainTarSize > tarList.totalUncompressedSize)
try ArchiveWriter.add(sources: [extra], to: plainTar)
let tarAfter = try ArchiveReader.list(url: plainTar)
check("TAR'a ekleme çalıştı", tarAfter.fileCount == 4)
try ArchiveWriter.remove(paths: ["kaynak/günlük.txt"], from: plainTar)
let tarRemoved = try ArchiveReader.list(url: plainTar)
check("TAR'dan silme çalıştı", tarRemoved.fileCount == 3)
check("silinen gerçekten yok", !tarRemoved.entries.contains { $0.path.hasSuffix("günlük.txt") })

print("\n[19] Derin iç içe arşiv yığını taşırmıyor")
// Ağaç kurulumu özyinelemeliyken binlerce kat iç içe klasör uygulamayı
// çökertirdi — ve derinliğe arşivi yazan karar verir, biz değil.
var deepEntries: [ArchiveEntryInfo] = []
var deepPath = ""
for i in 0..<5000 {
    deepPath = deepPath.isEmpty ? "k0" : "\(deepPath)/k\(i)"
    deepEntries.append(ArchiveEntryInfo(path: deepPath, isDirectory: true, isSymlink: false,
                                        size: 0, modificationDate: nil, isEncrypted: false))
}
deepEntries.append(ArchiveEntryInfo(path: "\(deepPath)/son.txt", isDirectory: false, isSymlink: false,
                                    size: 42, modificationDate: nil, isEncrypted: false))
let deepTree = ArchiveNode.tree(from: deepEntries)
check("5000 kat derinlik işlendi", deepTree.children.count == 1)
check("boyut en dipten köke toplandı", deepTree.children[0].size == 42)

print("\n[20] Geçici klasör süpürmesi kendi oturumuna dokunmuyor")
let mine = try ArchiveScratch.makeDirectory()
try "veri".write(to: mine.appendingPathComponent("x.txt"), atomically: true, encoding: .utf8)
// Ölü bir sürece ait gibi görünen bir oturum klasörü bırak.
let stale = ArchiveScratch.root.appendingPathComponent("999999", isDirectory: true)
try fm.createDirectory(at: stale, withIntermediateDirectories: true)
ArchiveScratch.clear()
check("çalışan oturumun klasörü duruyor", fm.fileExists(atPath: mine.path))
check("ölü oturumun klasörü silindi", !fm.fileExists(atPath: stale.path))
ArchiveScratch.clearSession()
check("clearSession kendi klasörünü siliyor", !fm.fileExists(atPath: mine.path))

print("\n[21] Finder komutu URL olarak gidip geri dönüyor")
// Eklenti ile uygulama arasındaki tek bağ bu kodlama; bozulursa sağ tık
// menüsünün tamamı sessizce çalışmaz olur.
for action in [StashCommand.Action.compress, .compressEncrypted, .extractHere, .open] {
    let original = StashCommand(action: action, paths: [
        "/tmp/sıradan.zip",
        "/tmp/boşluklu ad.zip",
        "/tmp/soru?işareti&ve=eşittir.zip",
        "/tmp/çok/derin/yol/arşiv.tar.gz",
    ])
    guard let url = original.url else {
        check("\(action.rawValue): URL üretildi", false); continue
    }
    guard let decoded = StashCommand(url: url) else {
        check("\(action.rawValue): URL çözüldü", false); continue
    }
    check("\(action.rawValue): gidiş-dönüş bozulmadı", decoded == original)
}
check("şema doğru", StashCommand(action: .open, paths: ["/a"]).url?.scheme == "stash")
check("eylem host'ta", StashCommand(action: .extractHere, paths: ["/a"]).url?.host == "extractHere")
check("yabancı şema reddedildi",
      StashCommand(url: URL(string: "http://compress?path=/a")!) == nil)
check("bilinmeyen eylem reddedildi",
      StashCommand(url: URL(string: "stash://formatla?path=/a")!) == nil)

print("\n\(checks - failures)/\(checks) test geçti")
exit(failures == 0 ? 0 : 1)
