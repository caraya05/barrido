import SwiftUI
import AppKit

// MARK: - Modelo

struct AppInstalada: Identifiable, Hashable {
    let url: URL
    let nombre: String
    let bundleID: String?
    let version: String?
    var id: URL { url }
}

struct Resto: Identifiable, Hashable {
    let url: URL
    let tipo: String
    var tamano: Int64
    let necesitaAdmin: Bool
    var marcado = true
    var id: URL { url }
}

@MainActor
final class Modelo: ObservableObject {
    @Published var apps: [AppInstalada] = []
    @Published var busqueda = ""
    @Published var elegidaID: URL?
    @Published var restos: [Resto] = []
    @Published var tamanoApp: Int64 = 0
    @Published var buscando = false
    @Published var cargandoLista = true
    @Published var vista: Herramienta?
    @Published var caches: [Cache] = []
    @Published var buscandoCaches = false
    @Published var limpiezas: [Limpieza] = []
    @Published var midiendoLimpiezas = false
    @Published var limpiando: String?
    @Published var yaMirado = Set<Herramienta>()
    @Published var huerfanos: [Huerfano] = []
    @Published var buscandoHuerfanos = false
    @Published var dormidas: [AppDormida] = []
    @Published var buscandoDormidas = false
    @Published var mesesSinUso = 6
    @Published var grandes: [Grande] = []
    @Published var descargas: [Grande] = []
    @Published var buscandoGrandes = false
    @Published var minimoGrande: Int64 = 500_000_000
    @Published var diasDescargas = 90

    var elegida: AppInstalada? { apps.first { $0.url == elegidaID } }

    var filtradas: [AppInstalada] {
        let q = busqueda.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        return apps.filter { $0.nombre.localizedCaseInsensitiveContains(q) }
    }

    var totalMarcado: Int64 { tamanoApp + restos.filter(\.marcado).reduce(0) { $0 + $1.tamano } }

    func cargarApps() {
        cargandoLista = true
        Task.detached(priority: .userInitiated) {
            let lista = Modelo.listarApps()
            await MainActor.run {
                let m = Modelo.compartido
                m.apps = lista
                m.cargandoLista = false
            }
        }
    }

    static let compartido = Modelo()

    nonisolated static func leerApp(_ url: URL) -> AppInstalada? {
        guard url.pathExtension == "app" else { return nil }
        let b = Bundle(url: url)
        let bid = b?.bundleIdentifier
        if let bid, bid.hasPrefix("com.apple.") { return nil }   // Las de Apple están protegidas por macOS.
        let nombre = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
        let version = b?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return AppInstalada(url: url, nombre: nombre, bundleID: bid, version: version)
    }

    nonisolated static func listarApps() -> [AppInstalada] {
        let fm = FileManager.default
        let raices = [URL(fileURLWithPath: "/Applications"),
                      fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        var vistas = Set<URL>()
        var res: [AppInstalada] = []
        for raiz in raices {
            guard let items = try? fm.contentsOfDirectory(at: raiz, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
            for u in items {
                if u.pathExtension == "app" {
                    if let a = leerApp(u), vistas.insert(u).inserted { res.append(a) }
                } else if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          let sub = try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil) {
                    // Apps dentro de carpetas (p. ej. /Applications/Utilities o "Adobe …")
                    for s in sub where s.pathExtension == "app" {
                        if let a = leerApp(s), vistas.insert(s).inserted { res.append(a) }
                    }
                }
            }
        }
        return res.sorted { $0.nombre.localizedCaseInsensitiveCompare($1.nombre) == .orderedAscending }
    }

    func analizar() {
        restos = []
        tamanoApp = 0
        guard let app = elegida else { return }
        buscando = true
        Task.detached(priority: .userInitiated) {
            let t = tamanoDe(app.url)
            let r = Modelo.buscarRestos(app)
            await MainActor.run {
                let m = Modelo.compartido
                guard m.elegidaID == app.url else { return }
                m.tamanoApp = t
                m.restos = r
                m.buscando = false
            }
        }
    }

    /// Busca, sin adivinar: solo coincidencias exactas con el identificador o el nombre de la app.
    nonisolated static func buscarRestos(_ app: AppInstalada) -> [Resto] {
        let fm = FileManager.default
        let lib = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let sistema = URL(fileURLWithPath: "/Library")
        let lugares: [(URL, String, Bool)] = [
            (lib.appendingPathComponent("Application Support"), "Datos de la app", false),
            (lib.appendingPathComponent("Caches"), "Caché", false),
            (lib.appendingPathComponent("Preferences"), "Preferencias", false),
            (lib.appendingPathComponent("Preferences/ByHost"), "Preferencias", false),
            (lib.appendingPathComponent("Containers"), "Contenedor", false),
            (lib.appendingPathComponent("Group Containers"), "Contenedor compartido", false),
            (lib.appendingPathComponent("Saved Application State"), "Estado guardado", false),
            (lib.appendingPathComponent("Logs"), "Registros", false),
            (lib.appendingPathComponent("HTTPStorages"), "Datos web", false),
            (lib.appendingPathComponent("WebKit"), "Datos web", false),
            (lib.appendingPathComponent("Cookies"), "Cookies", false),
            (lib.appendingPathComponent("LaunchAgents"), "Arranque automático", false),
            (lib.appendingPathComponent("Application Scripts"), "Scripts", false),
            (sistema.appendingPathComponent("Application Support"), "Datos del sistema", true),
            (sistema.appendingPathComponent("Caches"), "Caché del sistema", true),
            (sistema.appendingPathComponent("Preferences"), "Preferencias del sistema", true),
            (sistema.appendingPathComponent("LaunchAgents"), "Arranque automático", true),
            (sistema.appendingPathComponent("LaunchDaemons"), "Servicio en segundo plano", true),
            (sistema.appendingPathComponent("PrivilegedHelperTools"), "Ayudante con permisos", true),
        ]
        let ids = idsPropios(app)
        let nombre = app.nombre.lowercased()
        var res: [Resto] = []
        var vistas = Set<URL>()
        for (dir, tipo, admin) in lugares {
            guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            let esByHost = dir.lastPathComponent == "ByHost"
            for item in items {
                let n = item.lowercased()
                var coincide = false
                for id in ids where id.count >= 5 {
                    // Coincidencia exacta: com.empresa.app, .plist, .savedState, .binarycookies
                    if [id, id + ".plist", id + ".savedstate", id + ".binarycookies", "group." + id].contains(n) {
                        coincide = true
                    }
                    // EQUIPO.com.empresa.app (contenedores compartidos / scripts): el prefijo no lleva puntos
                    if n.hasSuffix("." + id), !n.dropLast(id.count + 1).contains(".") { coincide = true }
                    // ByHost: com.empresa.app.<UUID>.plist
                    if esByHost, n.hasPrefix(id + "."), n.hasSuffix(".plist"),
                       !n.dropFirst(id.count + 1).dropLast(6).contains(".") { coincide = true }
                    if coincide { break }
                }
                if !coincide && nombre.count >= 3 {
                    coincide = n == nombre || n == nombre + ".plist"
                }
                guard coincide else { continue }
                let u = dir.appendingPathComponent(item)
                guard vistas.insert(u).inserted else { continue }
                res.append(Resto(url: u, tipo: tipo, tamano: tamanoDe(u), necesitaAdmin: admin))
            }
        }
        return res.sorted { $0.tamano > $1.tamano }
    }

    /// Identificador de la app y de sus complementos internos (extensiones, ayudantes, servicios).
    nonisolated static func idsPropios(_ app: AppInstalada) -> Set<String> {
        var ids = Set<String>()
        if let b = app.bundleID { ids.insert(b.lowercased()) }
        let fm = FileManager.default
        for sub in ["Contents/PlugIns", "Contents/Library/LoginItems", "Contents/XPCServices",
                    "Contents/Library/LaunchServices", "Contents/Frameworks", "Contents/Helpers", "Contents/Extensions"] {
            let d = app.url.appendingPathComponent(sub)
            for item in (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
            where ["appex", "app", "xpc", "systemextension"].contains(item.pathExtension) {
                if let id = Bundle(url: item)?.bundleIdentifier?.lowercased() { ids.insert(id) }
            }
        }
        return ids
    }

    func desinstalar() {
        guard let app = elegida else { return }
        let marcados = restos.filter(\.marcado)
        let total = tamanoTexto(totalMarcado)
        let texto = "Se moverán a la Papelera la app y \(marcados.count) archivo(s) relacionado(s) (\(total)).\n\nPodrás recuperarlo todo desde la Papelera mientras no la vacíes."
        guard confirmar("¿Desinstalar «\(app.nombre)»?", texto, boton: "Mover a la Papelera", peligroso: true) else { return }

        if let bid = app.bundleID {
            let abiertas = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            if !abiertas.isEmpty {
                guard confirmar("«\(app.nombre)» está abierta", "Hay que cerrarla antes de desinstalarla.", boton: "Cerrar la app") else { return }
                abiertas.forEach { $0.terminate() }
                Thread.sleep(forTimeInterval: 1.5)
            }
        }

        let urls = [app.url] + marcados.map(\.url)
        NSWorkspace.shared.recycle(urls) { movidos, _ in
            let pendientes = urls.filter { movidos[$0] == nil }
            // Lo que macOS no deja mover a Barrido (apps instaladas como administrador, contenedores
            // protegidos, carpetas del sistema) se lo pasamos al Finder: él pide la contraseña si hace falta.
            Task.detached(priority: .userInitiated) {
                let error = pendientes.isEmpty ? nil : papeleraConFinder(pendientes)
                let fm = FileManager.default
                let fallidos = pendientes.filter { fm.fileExists(atPath: $0.path) }
                await MainActor.run {
                    let m = Modelo.compartido
                    informar(app: app, urls: urls, fallidos: fallidos, total: total, error: error)
                    if !FileManager.default.fileExists(atPath: app.url.path) {
                        m.apps.removeAll { $0.url == app.url }
                        m.elegidaID = nil
                        m.restos = []
                    } else {
                        m.analizar()
                    }
                }
            }
        }
    }

    func soltar(_ urls: [URL]) {
        guard let u = urls.first(where: { $0.pathExtension == "app" }) else { return }
        if let a = Modelo.leerApp(u) {
            if !apps.contains(a) { apps.append(a) }
            elegidaID = a.url
        } else {
            avisar("No se puede desinstalar", "Las apps de Apple vienen con macOS y están protegidas.")
        }
    }
}

/// Cuenta cómo fue la desinstalación, en palabras claras, y qué hacer con lo que quedó.
@MainActor
func informar(app: AppInstalada, urls: [URL], fallidos: [URL], total: String, error: String?) {
    let appQuitada = !fallidos.contains(app.url)
    if fallidos.isEmpty {
        avisar("«\(app.nombre)» desinstalada", "Se movieron \(urls.count) elementos a la Papelera (\(total)).")
        return
    }
    if error?.contains("Cancelaste") == true || error?.contains("permiso para usar el Finder") == true {
        avisar(appQuitada ? "«\(app.nombre)» desinstalada, pero quedaron archivos" : "No se pudo desinstalar «\(app.nombre)»",
               "\(error!) Vuelve a intentarlo. El permiso para usar el Finder está en Ajustes del Sistema › Privacidad y seguridad › Automatización.")
        return
    }
    let lista = fallidos.prefix(6).map { "• " + rutaCorta($0) }.joined(separator: "\n")
    let protegidos = fallidos.contains { $0.path.contains("/Library/Containers/") || $0.path.contains("/Library/Group Containers/") }
    let a = NSAlert()
    a.messageText = appQuitada ? "«\(app.nombre)» desinstalada, pero quedaron archivos" : "No se pudo desinstalar «\(app.nombre)»"
    if protegidos {
        a.informativeText = "macOS protege los datos de las apps (sus contenedores) y no dejó moverlos:\n\(lista)\n\nPara que Barrido pueda borrarlos, actívalo en Ajustes del Sistema › Privacidad y seguridad › Acceso total al disco y vuelve a intentarlo. Ocupan poco: también puedes dejarlos."
        a.addButton(withTitle: "Abrir Acceso total al disco")
        a.addButton(withTitle: "Ahora no")
        if a.runModal() == .alertFirstButtonReturn,
           let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(u)
        }
    } else {
        a.informativeText = "macOS no dejó moverlos a la Papelera:\n\(lista)\n\nPuedes intentarlo desde el Finder."
        a.addButton(withTitle: "Mostrar en el Finder")
        a.addButton(withTitle: "Aceptar")
        if a.runModal() == .alertFirstButtonReturn { mostrarEnFinder(fallidos) }
    }
}

/// Mueve a la Papelera con el Finder. Devuelve el error, si lo hubo.
nonisolated func papeleraConFinder(_ urls: [URL]) -> String? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    // Las rutas van como argumentos, nunca dentro del texto del script.
    p.arguments = ["-e", """
        on run rutas
            set lista to {}
            repeat with r in rutas
                set end of lista to (POSIX file (r as text))
            end repeat
            with timeout of 600 seconds
                tell application "Finder" to delete lista
            end timeout
        end run
        """] + urls.map(\.path)
    let err = Pipe()
    p.standardError = err
    p.standardOutput = FileHandle.nullDevice
    do { try p.run() } catch { return error.localizedDescription }
    p.waitUntilExit()
    guard p.terminationStatus != 0 else { return nil }
    let texto = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    if texto.contains("-128") { return "Cancelaste la contraseña." }
    if texto.contains("-1743") { return "Barrido no tiene permiso para usar el Finder." }
    return texto.trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - Vistas

struct VistaPrincipal: View {
    @EnvironmentObject var m: Modelo
    @StateObject private var soltando = Caja(false)

    var body: some View {
        NavigationSplitView {
            List(m.filtradas, selection: $m.elegidaID) { a in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: a.url.path))
                        .resizable().frame(width: 28, height: 28)
                    Text(a.nombre).lineLimit(1)
                }
                .tag(a.url)
            }
            .overlay { if m.cargandoLista { ProgressView() } }
            .searchable(text: $m.busqueda, placement: .sidebar, prompt: "Buscar app")
            .navigationSplitViewColumnWidth(min: 230, ideal: 260)
        } detail: {
            Group {
                if let h = m.vista {
                    switch h {
                    case .caches: VistaCaches()
                    case .restos: VistaHuerfanos()
                    case .sinUsar: VistaSinUsar()
                    case .grandes: VistaGrandes()
                    }
                } else if let app = m.elegida {
                    Detalle(app: app)
                } else {
                    ZonaSoltar(icono: "sparkles", titulo: "Elige una app para desinstalar",
                               detalle: "Selecciónala en la lista o arrástrala aquí desde el Finder.\nBarrido encontrará también los archivos que deja escondidos.",
                               activa: soltando.valor)
                        .padding(40)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in m.soltar(urls); return true } isTargeted: { soltando.valor = $0 }
        }
        .frame(minWidth: 820, minHeight: 540)
        .tint(Color(red: 0.12, green: 0.65, blue: 0.48))
        .containerBackground(.ultraThinMaterial, for: .window)
        .onChange(of: m.elegidaID) { _, nueva in
            if nueva != nil { m.vista = nil }
            m.analizar()
        }
        .toolbar {
            Button { m.abrirCaches() } label: { Label("Limpiar cachés", systemImage: "bubbles.and.sparkles") }
                .help("Ver qué cachés ocupan más espacio y borrarlas")
            Button { m.abrir(.restos) } label: { Label("Restos de apps borradas", systemImage: "archivebox") }
                .help("Archivos que dejaron apps que ya no están en el Mac")
            Button { m.abrir(.sinUsar) } label: { Label("Apps que no usas", systemImage: "moon.zzz") }
                .help("Apps que no abres desde hace meses, con lo que ocupan")
            Button { m.abrir(.grandes) } label: { Label("Archivos grandes", systemImage: "externaldrive") }
                .help("Archivos enormes y descargas viejas que quizá ya no necesitas")
            Button { m.cargarApps() } label: { Label("Actualizar lista", systemImage: "arrow.clockwise") }
        }
    }
}

struct Detalle: View {
    let app: AppInstalada
    @EnvironmentObject var m: Modelo

    var body: some View {
        VStack(spacing: 0) {
            List {
                HStack(spacing: 16) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                        .resizable().frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.nombre).font(.system(size: 26, weight: .bold, design: .rounded))
                        Text([app.version.map { "Versión \($0)" }, app.bundleID].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)

                Section("La app") {
                    FilaArchivo(icono: "app.fill", tipo: "Aplicación", url: app.url,
                                tamano: m.buscando ? nil : m.tamanoApp, admin: false, marcado: .constant(true), fija: true)
                }

                Section {
                    if m.buscando {
                        HStack { ProgressView().controlSize(.small); Text("Buscando archivos relacionados…").foregroundStyle(.secondary) }
                    } else if m.restos.isEmpty {
                        Label("No deja archivos en la Biblioteca", systemImage: "checkmark.seal")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach($m.restos) { $r in
                            FilaArchivo(icono: r.necesitaAdmin ? "lock.fill" : "doc.fill", tipo: r.tipo, url: r.url,
                                        tamano: r.tamano, admin: r.necesitaAdmin, marcado: $r.marcado, fija: false)
                        }
                    }
                } header: {
                    Text("Archivos que deja escondidos")
                } footer: {
                    if m.restos.contains(where: { $0.marcado && $0.url.path.contains("/Library/Containers/") }) && !tieneAccesoTotal() {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("macOS protege los contenedores de las apps: para borrarlos, Barrido necesita Acceso total al disco. Actívalo, cierra Barrido y vuelve a abrirlo.")
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Abrir Acceso total al disco") { abrirAccesoTotal() }.buttonStyle(.link)
                        }
                        .foregroundStyle(.orange)
                    }
                    if m.restos.contains(where: \.necesitaAdmin) {
                        Text("Los marcados con candado están en la carpeta del sistema: el Finder te pedirá tu contraseña.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Liberarás \(tamanoTexto(m.totalMarcado))").font(.headline)
                    Text("Todo va a la Papelera: puedes recuperarlo si te arrepientes.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) { m.desinstalar() } label: {
                    Label("Desinstalar", systemImage: "trash").padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .controlSize(.large)
                .disabled(m.buscando)
            }
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(12)
        }
    }
}

struct FilaArchivo: View {
    let icono: String
    let tipo: String
    let url: URL
    let tamano: Int64?
    let admin: Bool
    @Binding var marcado: Bool
    let fija: Bool

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $marcado).labelsHidden().disabled(fija)
            Image(systemName: icono).foregroundStyle(admin ? .orange : .secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(tipo).font(.body.weight(.medium))
                Text(rutaCorta(url)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let tamano { Text(tamanoTexto(tamano)).monospacedDigit().foregroundStyle(.secondary) }
            Button { mostrarEnFinder([url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Mostrar en el Finder")
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct BarridoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var modelo = Modelo.compartido

    var body: some Scene {
        Window("Barrido", id: "principal") {
            VistaPrincipal()
                .environmentObject(modelo)
                .onAppear { if modelo.apps.isEmpty { modelo.cargarApps() } }
        }
        .defaultSize(width: 920, height: 620)
        .commands { ComandosAcercaDe() }
    }
}
