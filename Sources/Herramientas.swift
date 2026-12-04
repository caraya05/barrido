import SwiftUI
import AppKit
import CoreServices

/// Lo que se ve a la derecha cuando no hay una app elegida.
enum Herramienta: Hashable { case caches, restos, sinUsar, grandes }

/// Un sitio de la Biblioteca donde quedó algo.
struct Sitio: Hashable {
    let url: URL
    let tipo: String
    let tamano: Int64
}

/// Archivos de una app que ya no está en el Mac (agrupados por su identificador).
struct Huerfano: Identifiable, Hashable {
    let id: String
    var sitios: [Sitio]
    var marcado = false
    var tamano: Int64 { sitios.reduce(0) { $0 + $1.tamano } }
    /// «com.empresa.app» → «Empresa»
    var nombre: String {
        let p = id.split(separator: ".")
        return p.count > 1 ? String(p[1]).capitalized : id
    }
}

/// Una app que no se abre desde hace tiempo.
struct AppDormida: Identifiable, Hashable {
    let app: AppInstalada
    let ultimoUso: Date?
    let anadida: Date?
    var tamano: Int64 = 0
    var id: URL { app.url }
}

/// Un archivo grande o una descarga vieja.
struct Grande: Identifiable, Hashable {
    let url: URL
    var tamano: Int64
    let fecha: Date?
    var marcado = false
    var id: URL { url }
}

extension Modelo {
    func abrir(_ h: Herramienta) {
        elegidaID = nil
        if h == .caches { abrirCaches(); return }
        vista = h
        guard !yaMirado.contains(h) else { return }
        switch h {
        case .restos: buscarHuerfanos()
        case .sinUsar: buscarDormidas()
        case .grandes: buscarGrandes()
        case .caches: break
        }
    }

    // MARK: Restos de apps borradas

    func buscarHuerfanos() {
        yaMirado.insert(.restos)
        buscandoHuerfanos = true
        huerfanos = []
        Task.detached(priority: .userInitiated) {
            let r = Modelo.listarHuerfanos()
            await MainActor.run {
                let m = Modelo.compartido
                m.huerfanos = r
                m.buscandoHuerfanos = false
            }
        }
    }

    var totalHuerfanosMarcado: Int64 { huerfanos.filter(\.marcado).reduce(0) { $0 + $1.tamano } }

    /// Solo cuenta como resto lo que lleva el identificador de una app (com.empresa.app) que no está
    /// en ningún sitio del Mac, ni ninguna otra app de la misma empresa, ni se ha usado esta semana.
    nonisolated static func listarHuerfanos() -> [Huerfano] {
        let fm = FileManager.default
        let lib = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")

        // Todo lo que sigue instalado o en marcha.
        var enUso = Set<String>()
        for a in listarApps() { enUso.formUnion(idsPropios(a)) }
        enUso.formUnion(idsDeSpotlight())
        for a in NSWorkspace.shared.runningApplications {
            if let b = a.bundleIdentifier { enUso.insert(b.lowercased()) }
        }
        for dir in ["/Library/LaunchAgents", "/Library/LaunchDaemons", lib.appendingPathComponent("LaunchAgents").path] {
            for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".plist") {
                let u = URL(fileURLWithPath: dir).appendingPathComponent(f)
                if !agenteRoto(u) { enUso.insert(String(f.dropLast(6)).lowercased()) }
            }
        }
        let empresas = Set(enUso.compactMap(empresa))
        // Piezas del sistema y de herramientas de programación que no son apps (impresión, Swift, Java…).
        let componentes = ["org.cups", "org.swift", "org.llvm", "org.python", "org.gnu", "org.graalvm", "org.openjdk",
                           "org.springframework", "com.oracle.java", "org.nodejs", "io.branch", "org.gradle",
                           "org.apache", "org.eclipse", "com.docker.cli", "org.homebrew", "sh.brew"]

        let lugares: [(String, String)] = [
            ("Application Support", "Datos de la app"), ("Caches", "Caché"), ("Preferences", "Preferencias"),
            ("Preferences/ByHost", "Preferencias"), ("Containers", "Contenedor"),
            ("Group Containers", "Contenedor compartido"), ("Saved Application State", "Estado guardado"),
            ("Logs", "Registros"), ("HTTPStorages", "Datos web"), ("WebKit", "Datos web"),
            ("Cookies", "Cookies"), ("Application Scripts", "Scripts"), ("LaunchAgents", "Arranque automático"),
        ]
        let haceUnaSemana = Date().addingTimeInterval(-7 * 86400)
        var porID: [String: [(URL, String)]] = [:]
        var recientes = Set<String>()
        var consultados: [String: Bool] = [:]
        for (sub, tipo) in lugares {
            let dir = lib.appendingPathComponent(sub)
            guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for item in items {
                guard let original = identificador(de: item, byHost: sub.hasSuffix("ByHost")) else { continue }
                let id = original.lowercased()
                if id.hasPrefix("com.apple.") || enUso.contains(id) { continue }
                if componentes.contains(where: { id == $0 || id.hasPrefix($0 + ".") }) { continue }
                if let e = empresa(id), empresas.contains(e) { continue }
                if enUso.contains(where: { id.hasPrefix($0 + ".") || $0.hasPrefix(id + ".") }) { continue }
                // Por si macOS conoce la app en otro sitio (otro disco, carpeta rara…).
                if consultados[id] == nil {
                    consultados[id] = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: original)
                        .contains { !$0.path.contains("/.Trash/") }
                }
                if consultados[id] == true { continue }
                let u = dir.appendingPathComponent(item)
                if sub == "LaunchAgents" && !agenteRoto(u) { continue }
                if let f = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                   f > haceUnaSemana {
                    recientes.insert(id)   // algo lo sigue usando
                }
                porID[id, default: []].append((u, tipo))
            }
        }
        for id in recientes { porID[id] = nil }

        let todos = porID.flatMap { id, l in l.map { (id, $0.0, $0.1) } }
        var tamanos = [Int64](repeating: 0, count: todos.count)
        tamanos.withUnsafeMutableBufferPointer { t in
            nonisolated(unsafe) let buf = t
            DispatchQueue.concurrentPerform(iterations: todos.count) { i in buf[i] = tamanoDe(todos[i].1) }
        }
        var res: [String: Huerfano] = [:]
        for (i, (id, u, tipo)) in todos.enumerated() {
            res[id, default: Huerfano(id: id, sitios: [])].sitios.append(Sitio(url: u, tipo: tipo, tamano: tamanos[i]))
        }
        return res.values
            .map { var h = $0; h.sitios.sort { $0.tamano > $1.tamano }; return h }
            .sorted { $0.tamano != $1.tamano ? $0.tamano > $1.tamano : $0.id < $1.id }
    }

    /// «com.empresa.app.plist», «UBF8T346G9.com.empresa.app», «group.com.empresa.app»… → «com.empresa.app».
    nonisolated static func identificador(de item: String, byHost: Bool) -> String? {
        var n = item
        for suf in [".plist", ".savedstate", ".binarycookies"] where n.lowercased().hasSuffix(suf) {
            n = String(n.dropLast(suf.count))
            break
        }
        // ByHost: com.empresa.app.<identificador del Mac>
        if byHost, let r = n.range(of: ".", options: .backwards) {
            let ultimo = n[r.upperBound...]
            if ultimo.count >= 8, ultimo.allSatisfy({ $0.isHexDigit || $0 == "-" }) { n = String(n[..<r.lowerBound]) }
        }
        if n.lowercased().hasPrefix("group.") { n = String(n.dropFirst(6)) }
        var partes = n.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        // Prefijo de equipo del desarrollador: 10 letras mayúsculas y números.
        if partes.count > 1, let p = partes.first, p.count == 10, p.allSatisfy({ ($0.isUppercase || $0.isNumber) && $0.isASCII }) {
            partes.removeFirst()
        }
        let dominios: Set<String> = ["com", "org", "net", "io", "app", "co", "me", "dev", "de", "uk", "fr", "es", "it",
                                     "nl", "ch", "se", "at", "be", "eu", "jp", "cn", "ru", "ca", "us", "info", "tv",
                                     "ai", "sh", "cc", "so", "pro", "is", "fm", "ly", "im", "to"]
        guard partes.count >= 3, dominios.contains(partes[0].lowercased()),
              partes.allSatisfy({ !$0.isEmpty && !$0.contains(" ") }) else { return nil }
        return partes.joined(separator: ".")
    }

    /// «com.empresa.loquesea» → «com.empresa». En dominios compartidos por muchos (io.github…) hace falta uno más.
    nonisolated static func empresa(_ id: String) -> String? {
        let p = id.split(separator: ".").map(String.init)
        guard p.count >= 2 else { return nil }
        let dos = p[0] + "." + p[1]
        let compartidos: Set<String> = ["io.github", "com.github", "com.gitlab", "io.gitlab", "net.sourceforge",
                                        "com.googlecode", "org.gnu", "com.todesktop", "com.electron",
                                        "org.sparkle-project", "com.example", "org.example"]
        if compartidos.contains(dos) { return p.count >= 3 ? dos + "." + p[2] : nil }
        return dos
    }

    /// Identificadores de todo lo que Spotlight conoce (apps en cualquier carpeta, paneles, complementos…).
    nonisolated static func idsDeSpotlight() -> Set<String> {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = ["-attr", "kMDItemCFBundleIdentifier", "kMDItemCFBundleIdentifier == \"*\""]
        let salida = Pipe()
        p.standardOutput = salida
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let datos = salida.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var ids = Set<String>()
        for linea in String(decoding: datos, as: UTF8.self).split(separator: "\n") {
            guard let r = linea.range(of: "kMDItemCFBundleIdentifier = ", options: .backwards) else { continue }
            let id = linea[r.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
            if !id.isEmpty, id != "(null)", !linea.contains("/.Trash/") { ids.insert(id) }
        }
        return ids
    }

    /// Un agente de arranque cuyo programa ya no existe.
    nonisolated static func agenteRoto(_ u: URL) -> Bool {
        guard let d = NSDictionary(contentsOf: u) else { return false }
        let programa = (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first
        guard let programa, programa.hasPrefix("/") else { return false }
        return !FileManager.default.fileExists(atPath: programa)
    }

    func borrarHuerfanos() {
        let elegidos = huerfanos.filter(\.marcado)
        guard !elegidos.isEmpty else { return }
        let total = tamanoTexto(totalHuerfanosMarcado)
        let texto = "Se moverán a la Papelera los archivos de \(elegidos.count) app(s) que ya no están en el Mac (\(total)).\n\nSi alguno resulta ser de algo que usas, podrás sacarlo de la Papelera."
        guard confirmar("¿Borrar los restos elegidos?", texto, boton: "Mover a la Papelera", peligroso: true) else { return }
        moverAPapelera(elegidos.flatMap { $0.sitios.map(\.url) }, que: "Restos borrados", total: total) {
            Modelo.compartido.buscarHuerfanos()
        }
    }

    // MARK: Apps que no usas

    func buscarDormidas() {
        yaMirado.insert(.sinUsar)
        buscandoDormidas = true
        dormidas = []
        let meses = mesesSinUso
        Task.detached(priority: .userInitiated) {
            let r = Modelo.listarDormidas(meses: meses)
            await MainActor.run {
                let m = Modelo.compartido
                guard m.mesesSinUso == meses else { return }
                m.dormidas = r
                m.buscandoDormidas = false
            }
        }
    }

    nonisolated static func listarDormidas(meses: Int) -> [AppDormida] {
        let limite = Calendar.current.date(byAdding: .month, value: -meses, to: Date()) ?? Date()
        let abiertas = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.standardizedFileURL })
        var res: [AppDormida] = []
        for a in listarApps() where !abiertas.contains(a.url.standardizedFileURL) {
            let item = MDItemCreateWithURL(nil, a.url as CFURL)
            let uso = item.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            let anadida = item.flatMap { MDItemCopyAttribute($0, kMDItemDateAdded) as? Date }
                ?? (try? a.url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
            guard let ref = uso ?? anadida, ref < limite else { continue }
            res.append(AppDormida(app: a, ultimoUso: uso, anadida: anadida))
        }
        res.withUnsafeMutableBufferPointer { t in
            nonisolated(unsafe) let buf = t
            DispatchQueue.concurrentPerform(iterations: buf.count) { i in buf[i].tamano = tamanoDe(buf[i].app.url) }
        }
        return res.sorted { $0.tamano > $1.tamano }
    }

    // MARK: Archivos grandes y descargas viejas

    func buscarGrandes() {
        yaMirado.insert(.grandes)
        buscandoGrandes = true
        grandes = []
        descargas = []
        let (minimo, dias) = (minimoGrande, diasDescargas)
        Task.detached(priority: .userInitiated) {
            let r = Modelo.listarGrandes(minimo: minimo, dias: dias)
            await MainActor.run {
                let m = Modelo.compartido
                guard m.minimoGrande == minimo, m.diasDescargas == dias else { return }
                m.descargas = r.descargas
                m.grandes = r.grandes
                m.buscandoGrandes = false
            }
        }
    }

    var totalGrandesMarcado: Int64 {
        (descargas + grandes).filter(\.marcado).reduce(0) { $0 + $1.tamano }
    }

    nonisolated static func listarGrandes(minimo: Int64, dias: Int, casa: URL = FileManager.default.homeDirectoryForCurrentUser)
        -> (descargas: [Grande], grandes: [Grande]) {
        let fm = FileManager.default

        // Descargas que no se abren (ni llegaron) desde hace `dias` días.
        let limite = Date().addingTimeInterval(-Double(dias) * 86400)
        let carpetaDescargas = casa.appendingPathComponent("Downloads").resolvingSymlinksInPath()
        let clavesD: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey]
        var descargas: [Grande] = []
        for u in (try? fm.contentsOfDirectory(at: carpetaDescargas, includingPropertiesForKeys: clavesD, options: [.skipsHiddenFiles])) ?? [] {
            let v = try? u.resourceValues(forKeys: Set(clavesD))
            let uso = MDItemCreateWithURL(nil, u as CFURL).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            guard let fecha = [v?.addedToDirectoryDate, uso].compactMap({ $0 }).max() ?? v?.contentModificationDate,
                  fecha < limite else { continue }
            descargas.append(Grande(url: u, tamano: 0, fecha: fecha))
        }
        descargas.withUnsafeMutableBufferPointer { t in
            nonisolated(unsafe) let buf = t
            DispatchQueue.concurrentPerform(iterations: buf.count) { i in buf[i].tamano = tamanoDe(buf[i].url) }
        }
        descargas = descargas.filter { $0.tamano > 0 }.sorted { $0.tamano > $1.tamano }
        let rutasDescargas = descargas.map { $0.url.resolvingSymlinksInPath().path + "/" }

        // Archivos enormes en tu carpeta personal (sin entrar en la Biblioteca ni dentro de apps y paquetes).
        let claves: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey]
        var grandes: [Grande] = []
        let raices = ((try? fm.contentsOfDirectory(at: casa, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { !["Library", "Applications"].contains($0.lastPathComponent) }
        for raiz in raices {
            let r = raiz.resolvingSymlinksInPath()
            var archivos: [URL] = []
            if (try? r.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                archivos = [r]
            } else if let e = fm.enumerator(at: r, includingPropertiesForKeys: claves,
                                            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) {
                for case let f as URL in e { archivos.append(f) }
            }
            for f in archivos {
                guard let v = try? f.resourceValues(forKeys: Set(claves)), v.isRegularFile == true else { continue }
                let t = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                guard t >= minimo else { continue }
                let ruta = f.resolvingSymlinksInPath().path + "/"
                if rutasDescargas.contains(where: { ruta.hasPrefix($0) }) { continue }   // ya sale en Descargas
                grandes.append(Grande(url: f, tamano: t, fecha: v.contentModificationDate))
            }
        }
        return (descargas, grandes.sorted { $0.tamano > $1.tamano })
    }

    func borrarGrandes() {
        let elegidos = (descargas + grandes).filter(\.marcado)
        guard !elegidos.isEmpty else { return }
        let total = tamanoTexto(totalGrandesMarcado)
        let lista = elegidos.prefix(5).map { "• " + $0.url.lastPathComponent }.joined(separator: "\n")
            + (elegidos.count > 5 ? "\n• y \(elegidos.count - 5) más" : "")
        let texto = "Se moverán a la Papelera \(elegidos.count) elemento(s) (\(total)):\n\(lista)\n\nPodrás recuperarlos desde la Papelera mientras no la vacíes."
        guard confirmar("¿Mover a la Papelera?", texto, boton: "Mover a la Papelera", peligroso: true) else { return }
        moverAPapelera(elegidos.map(\.url), que: "Archivos en la Papelera", total: total) {
            let m = Modelo.compartido
            let fm = FileManager.default
            m.descargas.removeAll { !fm.fileExists(atPath: $0.url.path) }
            m.grandes.removeAll { !fm.fileExists(atPath: $0.url.path) }
        }
    }
}

/// Mueve a la Papelera (con el Finder para lo que macOS no deja mover) y cuenta cómo fue.
@MainActor
func moverAPapelera(_ urls: [URL], que: String, total: String, alTerminar: @escaping @MainActor () -> Void) {
    NSWorkspace.shared.recycle(urls) { movidos, _ in
        let pendientes = urls.filter { movidos[$0] == nil }
        Task.detached(priority: .userInitiated) {
            let error = pendientes.isEmpty ? nil : papeleraConFinder(pendientes)
            let fallidos = pendientes.filter { FileManager.default.fileExists(atPath: $0.path) }
            await MainActor.run {
                if fallidos.isEmpty {
                    avisar(que, "Se movieron \(urls.count) elemento(s) a la Papelera (\(total)). Vacía la Papelera para recuperar el espacio.")
                } else {
                    let lista = fallidos.prefix(6).map { "• " + rutaCorta($0) }.joined(separator: "\n")
                    let protegidos = fallidos.contains { $0.path.contains("/Library/Containers/") || $0.path.contains("/Library/Group Containers/") }
                    avisar("Algunos no se pudieron mover", "\(lista)\n\n" + (protegidos
                        ? "macOS protege los contenedores de las apps: para borrarlos, activa Barrido en Ajustes del Sistema › Privacidad y seguridad › Acceso total al disco."
                        : (error ?? "")))
                }
                alTerminar()
            }
        }
    }
}

func fechaRelativa(_ d: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "es")
    f.unitsStyle = .full
    return f.localizedString(for: d, relativeTo: Date())
}

// MARK: - Vistas

/// Cabecera grande de cada herramienta.
struct Cabecera: View {
    let icono: String
    let titulo: String
    let texto: String

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icono)
                .font(.system(size: 44)).foregroundStyle(.tint).frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(titulo).font(.system(size: 26, weight: .bold, design: .rounded))
                Text(texto).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
    }
}

/// Barra de abajo: cuánto se libera y el botón de borrar.
struct BarraPapelera: View {
    let total: Int64
    let ocupado: Bool
    let recargar: () -> Void
    let borrar: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Liberarás \(tamanoTexto(total))").font(.headline)
                Text("Van a la Papelera: puedes recuperarlos si te arrepientes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: recargar) { Image(systemName: "arrow.clockwise") }
                .help("Volver a buscar")
                .disabled(ocupado)
            Button(role: .destructive, action: borrar) {
                Label("Mover a la Papelera", systemImage: "trash").padding(.horizontal, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(ocupado || total == 0)
        }
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(12)
    }
}

struct Buscando: View {
    let texto: String
    var body: some View {
        HStack { ProgressView().controlSize(.small); Text(texto).foregroundStyle(.secondary) }
    }
}

struct VistaHuerfanos: View {
    @EnvironmentObject var m: Modelo

    var body: some View {
        VStack(spacing: 0) {
            List {
                Cabecera(icono: "archivebox.fill", titulo: "Restos de apps borradas",
                         texto: m.buscandoHuerfanos ? "Buscando…" :
                            "Archivos que dejaron en la Biblioteca apps que ya no están en el Mac: \(tamanoTexto(m.huerfanos.reduce(0) { $0 + $1.tamano })) en total.")
                Section {
                    if m.buscandoHuerfanos {
                        Buscando(texto: "Comparando la Biblioteca con las apps instaladas…")
                    } else if m.huerfanos.isEmpty {
                        Label("No hay restos de apps borradas", systemImage: "checkmark.seal").foregroundStyle(.secondary)
                    } else {
                        ForEach($m.huerfanos) { $h in FilaHuerfano(h: $h) }
                    }
                } header: {
                    HStack {
                        Text("De mayor a menor")
                        Spacer()
                        if !m.huerfanos.isEmpty {
                            let todos = m.huerfanos.allSatisfy(\.marcado)
                            Button(todos ? "Desmarcar todos" : "Marcar todos") {
                                for i in m.huerfanos.indices { m.huerfanos[i].marcado = !todos }
                            }
                            .buttonStyle(.link).font(.caption)
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Barrido solo muestra lo que lleva el nombre de una app que no está instalada, de una empresa de la que no tienes ninguna otra app, y que nada ha tocado en la última semana. Aun así, revisa la lista: si reconoces algo que usas, déjalo sin marcar.")
                            .fixedSize(horizontal: false, vertical: true)
                        if m.huerfanos.contains(where: { $0.marcado && $0.sitios.contains { $0.url.path.contains("/Library/Containers/") } }) && !tieneAccesoTotal() {
                            Button("Para borrar contenedores hace falta Acceso total al disco") { abrirAccesoTotal() }
                                .buttonStyle(.link).foregroundStyle(.orange)
                        }
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)

            BarraPapelera(total: m.totalHuerfanosMarcado, ocupado: m.buscandoHuerfanos,
                          recargar: { m.buscarHuerfanos() }, borrar: { m.borrarHuerfanos() })
        }
    }
}

struct FilaHuerfano: View {
    @Binding var h: Huerfano

    var body: some View {
        DisclosureGroup {
            ForEach(h.sitios, id: \.self) { s in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.tipo).font(.callout)
                        Text(rutaCorta(s.url)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(tamanoTexto(s.tamano)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    Button { mostrarEnFinder([s.url]) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless)
                        .help("Mostrar en el Finder")
                }
                .padding(.leading, 4)
            }
        } label: {
            HStack(spacing: 12) {
                Toggle("", isOn: $h.marcado).labelsHidden()
                Image(systemName: "shippingbox").foregroundStyle(.secondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.nombre).font(.body.weight(.medium)).lineLimit(1)
                    Text("\(h.id) · \(h.sitios.count == 1 ? h.sitios[0].tipo.lowercased() : "\(h.sitios.count) sitios")")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Text(tamanoTexto(h.tamano)).monospacedDigit()
                    .foregroundStyle(h.tamano >= 500_000_000 ? .orange : .secondary)
            }
        }
    }
}

struct VistaSinUsar: View {
    @EnvironmentObject var m: Modelo

    var body: some View {
        List {
            Cabecera(icono: "moon.zzz.fill", titulo: "Apps que no usas",
                     texto: m.buscandoDormidas ? "Buscando…" :
                        m.dormidas.isEmpty ? "Usas todas tus apps." :
                        "\(m.dormidas.count) app(s) sin abrir en más de \(m.mesesSinUso) meses ocupan \(tamanoTexto(m.dormidas.reduce(0) { $0 + $1.tamano })).")
            Picker("Sin abrir desde hace más de", selection: $m.mesesSinUso) {
                Text("3 meses").tag(3)
                Text("6 meses").tag(6)
                Text("1 año").tag(12)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            .onChange(of: m.mesesSinUso) { _, _ in m.buscarDormidas() }

            Section {
                if m.buscandoDormidas {
                    Buscando(texto: "Mirando cuándo abriste cada app…")
                } else if m.dormidas.isEmpty {
                    Label("Ninguna app lleva tanto tiempo sin abrirse", systemImage: "checkmark.seal").foregroundStyle(.secondary)
                } else {
                    ForEach(m.dormidas) { d in FilaDormida(d: d) }
                }
            } header: {
                Text("De mayor a menor")
            } footer: {
                Text("La fecha la apunta macOS cada vez que abres una app. «Desinstalar» te lleva a la app con todos los archivos que deja escondidos, para que lo revises antes.")
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
    }
}

struct FilaDormida: View {
    let d: AppDormida
    @EnvironmentObject var m: Modelo

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: d.app.url.path)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.app.nombre).font(.body.weight(.medium)).lineLimit(1)
                Group {
                    if let u = d.ultimoUso {
                        Text("Abierta por última vez \(fechaRelativa(u))")
                    } else if let a = d.anadida {
                        Text("Nunca abierta desde que llegó, \(fechaRelativa(a))")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(tamanoTexto(d.tamano)).monospacedDigit()
                .foregroundStyle(d.tamano >= 1_000_000_000 ? .orange : .secondary)
            Button("Desinstalar…") {
                if !m.apps.contains(where: { $0.url == d.app.url }) { m.apps.append(d.app) }
                m.elegidaID = d.app.url
            }
        }
    }
}

struct VistaGrandes: View {
    @EnvironmentObject var m: Modelo

    var body: some View {
        VStack(spacing: 0) {
            List {
                Cabecera(icono: "externaldrive.fill", titulo: "Archivos grandes",
                         texto: m.buscandoGrandes ? "Buscando en tu carpeta personal…" :
                            "Descargas viejas y archivos enormes que quizá ya no necesitas.")

                Section {
                    Picker("En Descargas sin abrir desde hace más de", selection: $m.diasDescargas) {
                        Text("1 mes").tag(30)
                        Text("3 meses").tag(90)
                        Text("1 año").tag(365)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: m.diasDescargas) { _, _ in m.buscarGrandes() }
                    if m.buscandoGrandes {
                        Buscando(texto: "Mirando la carpeta Descargas…")
                    } else if m.descargas.isEmpty {
                        Label("No hay descargas viejas", systemImage: "checkmark.seal").foregroundStyle(.secondary)
                    } else {
                        ForEach($m.descargas) { $g in FilaGrande(g: $g) }
                    }
                } header: {
                    HStack {
                        Text("Descargas viejas")
                        Spacer()
                        if !m.descargas.isEmpty {
                            let todas = m.descargas.allSatisfy(\.marcado)
                            Button(todas ? "Desmarcar todas" : "Marcar todas") {
                                for i in m.descargas.indices { m.descargas[i].marcado = !todas }
                            }
                            .buttonStyle(.link).font(.caption)
                        }
                    }
                }

                Section {
                    Picker("Que ocupen más de", selection: $m.minimoGrande) {
                        Text("100 MB").tag(Int64(100_000_000))
                        Text("500 MB").tag(Int64(500_000_000))
                        Text("1 GB").tag(Int64(1_000_000_000))
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: m.minimoGrande) { _, _ in m.buscarGrandes() }
                    if m.buscandoGrandes {
                        Buscando(texto: "Buscando archivos enormes…")
                    } else if m.grandes.isEmpty {
                        Label("No hay archivos tan grandes", systemImage: "checkmark.seal").foregroundStyle(.secondary)
                    } else {
                        ForEach($m.grandes) { $g in FilaGrande(g: $g) }
                    }
                } header: {
                    Text("Archivos enormes en tu carpeta personal")
                } footer: {
                    Text("Barrido busca fuera de la Biblioteca y sin entrar en apps ni bibliotecas de Fotos. macOS puede pedirte permiso para mirar Escritorio, Documentos o Descargas: Barrido solo lee los tamaños y no envía nada.")
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)

            BarraPapelera(total: m.totalGrandesMarcado, ocupado: m.buscandoGrandes,
                          recargar: { m.buscarGrandes() }, borrar: { m.borrarGrandes() })
        }
    }
}

struct FilaGrande: View {
    @Binding var g: Grande

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $g.marcado).labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: g.url.path)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(g.url.lastPathComponent).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Text(rutaCorta(g.url.deletingLastPathComponent()) + (g.fecha.map { " · " + fechaRelativa($0) } ?? ""))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(tamanoTexto(g.tamano)).monospacedDigit()
                .foregroundStyle(g.tamano >= 1_000_000_000 ? .orange : .secondary)
            Button { mostrarEnFinder([g.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Mostrar en el Finder")
        }
    }
}
