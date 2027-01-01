//
//  Model and table checks that Core/'s round-trip suite cannot reach.
//
//  Two things live above Core and are easy to break silently: stepping inside a
//  name-hiding wrapper (ArchiveDocument, @MainActor), and dragging several rows
//  out at once (ArchiveTable's file promises). Both are driven here the way a
//  window would drive them.
//
//  Run by scripts/run-tests.sh, after the Core suite.
//

import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments[1])

var fails = 0
func check(_ label: String, _ ok: Bool) {
    print(ok ? "  ok   \(label)" : "  FAIL \(label)")
    if !ok { fails += 1 }
}

// Sahne 1: adları gizlenmiş, şifreli arşiv.
let secretSource = root.appendingPathComponent("veri")
try fm.createDirectory(at: secretSource.appendingPathComponent("alt"), withIntermediateDirectories: true)
try "çok gizli".write(to: secretSource.appendingPathComponent("maaş-bordrosu.txt"),
                      atomically: true, encoding: .utf8)
try "ikinci".write(to: secretSource.appendingPathComponent("alt/sözleşme.txt"),
                   atomically: true, encoding: .utf8)
let hiddenArchive = root.appendingPathComponent("gizli.zip")
try ArchiveWriter.create(sources: [secretSource], destination: hiddenArchive,
                         format: .zip, password: "parola123", hidesFileNames: true)

// Sahne 2: sürükleme için sıradan bir arşiv.
let plainSource = root.appendingPathComponent("duz")
try fm.createDirectory(at: plainSource.appendingPathComponent("alt"), withIntermediateDirectories: true)
try "bir".write(to: plainSource.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
try "iki".write(to: plainSource.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
try "üç".write(to: plainSource.appendingPathComponent("alt/c.txt"), atomically: true, encoding: .utf8)
let plainArchive = root.appendingPathComponent("duz.zip")
try ArchiveWriter.create(sources: [plainSource], destination: plainArchive, format: .zip)

@MainActor
func wrapperChecks() async {
    let document = ArchiveDocument(url: hiddenArchive)
    document.password = "parola123"
    await document.load()

    check("belge açıldı", document.state == .ready)
    check("sarmalayıcı olarak tanındı", document.isWrapped)
    check("düzenleme kapalı", !document.canEdit)

    let names = document.visibleChildren.map(\.name)
    check("sarmalayıcı değil gerçek içerik gösteriliyor", names == ["veri"])
    check("archive.tar.gz kullanıcıya gösterilmiyor",
          !names.contains(ArchiveWriter.hiddenContentsName))
    check("şifreli olarak raporlanıyor", document.listing?.isEncrypted == true)
    check("içerideki dosyalar sayılıyor", document.listing?.fileCount == 2)

    do {
        let target = root.appendingPathComponent("cikan")
        try await document.extract(to: target, onlySelection: false)
        let text = try? String(contentsOf: target.appendingPathComponent("veri/maaş-bordrosu.txt"),
                               encoding: .utf8)
        check("içeriden çıkarma çalışıyor", text == "çok gizli")
    } catch {
        check("içeriden çıkarma çalışıyor — \(error)", false)
    }

    do {
        try await document.addFiles([plainArchive])
        check("düzenleme reddedilmeli", false)
    } catch ArchiveError.readOnlyArchive {
        check("düzenleme reddedildi", true)
    } catch {
        check("düzenleme reddedilmeli — beklenmeyen: \(error)", false)
    }
}

@MainActor
func dragChecks() async {
    let document = ArchiveDocument(url: plainArchive)
    await document.load()
    guard let rootNode = document.visibleChildren.first else {
        check("kök klasör bulundu", false)
        return
    }
    document.open(rootNode)

    let rows = document.visibleChildren
    check("üç satır listelendi", rows.count == 3)

    let reporter = DragReporter()
    reporter.attach(to: document)
    let table = ArchiveTable(nodes: rows,
                             contentVersion: document.rowsVersion,
                             selection: .constant(Set(rows.map(\.id))),
                             showsFullPath: false,
                             archiveURL: document.contentURL,
                             password: document.contentPassword,
                             canEdit: true,
                             onOpen: { _ in }, onExtract: {}, onDelete: {},
                             onDropFiles: { _, _ in },
                             dragReporter: reporter)
    let coordinator = ArchiveTable.Coordinator(table)
    let nsTable = NSTableView()

    check("satır sayısı tabloya yansıyor", coordinator.numberOfRows(in: nsTable) == rows.count)

    // Asıl iddia: seçili her satır kendi dosya sözünü verir. SwiftUI tablosunda
    // bir sürükleme oturumu tek öğe taşıyabildiği için bu sınıf değiştirildi.
    var providers: [NSFilePromiseProvider] = []
    for row in 0..<rows.count {
        if let writer = coordinator.tableView(nsTable, pasteboardWriterForRow: row)
            as? NSFilePromiseProvider {
            providers.append(writer)
        }
    }
    check("üç satır için üç dosya sözü üretildi", providers.count == 3)

    let names = providers.map { coordinator.filePromiseProvider($0, fileNameForType: "") }
    check("söz verilen adlar doğru", Set(names) == Set(["a.txt", "b.txt", "alt"]))

    // Sözleri yerine getir — bırakma anında olan tam olarak bu.
    let drop = root.appendingPathComponent("masaustu")
    try? fm.createDirectory(at: drop, withIntermediateDirectories: true)
    for (provider, name) in zip(providers, names) {
        let target = drop.appendingPathComponent(name)
        var failure: Error?
        var finished = false
        coordinator.filePromiseProvider(provider, writePromiseTo: target) { error in
            failure = error
            finished = true
        }
        check("\(name) bırakıldı", finished && failure == nil && fm.fileExists(atPath: target.path))
    }
    check("dosya içeriği doğru",
          (try? String(contentsOf: drop.appendingPathComponent("a.txt"), encoding: .utf8)) == "bir")
    check("klasör alt ağacıyla birlikte geldi",
          fm.fileExists(atPath: drop.appendingPathComponent("alt/c.txt").path))
}

@MainActor
func dropChecks() async {
    let archive = root.appendingPathComponent("birakma.zip")
    try? fm.copyItem(at: plainArchive, to: archive)

    let document = ArchiveDocument(url: archive)
    await document.load()
    guard let rootNode = document.visibleChildren.first else {
        check("kök klasör bulundu", false)
        return
    }
    document.open(rootNode)

    guard let folder = document.visibleChildren.first(where: { $0.isDirectory }) else {
        check("hedef klasör bulundu", false)
        return
    }

    // Bir satırın üstüne bırakmak, dosyayı o klasörün içine koymalı. AppKit'in
    // sürükleme bağlantısı gözle doğrulanıyor; buradaki, hedefin doğru
    // hesaplandığı — asıl yanlış gidebilecek yer bu.
    let dropped = root.appendingPathComponent("birakilan.txt")
    try? "bırakıldı".write(to: dropped, atomically: true, encoding: .utf8)
    do {
        try await document.addFiles([dropped], into: folder)
        let listing = try ArchiveReader.list(url: archive)
        check("dosya bırakılan klasörün içine gitti",
              listing.entries.contains { $0.path == "\(folder.path)/birakilan.txt" })
        check("kökte kopyası oluşmadı",
              !listing.entries.contains { $0.path == "birakilan.txt" })
    } catch {
        check("klasöre bırakma çalışıyor — \(error)", false)
    }
}

@MainActor
func run() async {
    print("── sarmalayıcıyı şeffaf açma")
    await wrapperChecks()
    print("\n── çoklu sürükleme")
    await dragChecks()
    print("\n── klasör üstüne bırakma")
    await dropChecks()
    print(fails == 0 ? "\nmodel katmanı: tamam" : "\n\(fails) BAŞARISIZ")
    exit(fails == 0 ? 0 : 1)
}

Task { await run() }
RunLoop.main.run()
