import SwiftUI
import AppKit

/// Una carpeta de caché: datos que una app guarda para ir más rápido y que vuelve a crear si faltan.
struct Cache: Identifiable, Hashable {
    let url: URL
    let nombre: String
    let detalle: String
    let icono: URL?          // app a la que pertenece, para mostrar su icono
    let tamano: Int64
    var marcado = false
    var id: URL { url }
}

extension Modelo {
    func abrirCaches() {
        elegidaID = nil
        viendoCaches = true
        if caches.isEmpty && !buscandoCaches { buscarCaches() }
        if limpiezas.isEmpty && !midiendoLimpiezas { medirLimpiezas() }
    }

    func buscarCaches() {
        buscandoCaches = true
        caches = []
        Task.detached(priority: .userInitiated) {
            let lista = Modelo.listarCaches()
            await MainActor.run {
                let m = Modelo.compartido
                m.caches = lista
                m.buscandoCaches = false
            }
        }
    }

    nonisolated static func listarCaches() -> [Cache] {
        let fm = FileManager.default
        let casa = fm.homeDirectoryForCurrentUser
        var carpetas: [(URL, String?)] = []
        let raiz = casa.appendingPathComponent("Library/Caches")
        for u in (try? fm.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil)) ?? [] {
            carpetas.append((u, nil))
        }
        // Cachés de herramientas de programación que suelen crecer mucho.
        for (ruta, nombre) in [("Library/Developer/Xcode/DerivedData", "Xcode: compilaciones"),
                               ("Library/Developer/CoreSimulator/Caches", "Simuladores: caché")] {
            let u = casa.appendingPathComponent(ruta)
            if fm.fileExists(atPath: u.path) { carpetas.append((u, nombre)) }
        }
        var tamanos = [Int64](repeating: 0, count: carpetas.count)
        tamanos.withUnsafeMutableBufferPointer { t in
            nonisolated(unsafe) let buf = t
            DispatchQueue.concurrentPerform(iterations: carpetas.count) { i in
                buf[i] = tamanoDe(carpetas[i].0)
            }
        }
        var res: [Cache] = []
        for (i, (u, nombreFijo)) in carpetas.enumerated() where tamanos[i] >= 1_000_000 {
            let carpeta = u.lastPathComponent
            var nombre = nombreFijo ?? carpeta
            var app: URL?
            if nombreFijo == nil, carpeta.contains("."),
               let a = NSWorkspace.shared.urlForApplication(withBundleIdentifier: carpeta) {
                app = a
                nombre = FileManager.default.displayName(atPath: a.path).replacingOccurrences(of: ".app", with: "")
            }
            res.append(Cache(url: u, nombre: nombre, detalle: rutaCorta(u), icono: app, tamano: tamanos[i]))
        }
        return res.sorted { $0.tamano > $1.tamano }
    }

    var totalCachesMarcado: Int64 { caches.filter(\.marcado).reduce(0) { $0 + $1.tamano } }

    func borrarCaches() {
        let elegidas = caches.filter(\.marcado)
        guard !elegidas.isEmpty else { return }
        let total = tamanoTexto(totalCachesMarcado)
        let texto = "Se moverán a la Papelera \(elegidas.count) caché(s) (\(total)). Las apps las vuelven a crear cuando las necesitan, así que no pierdes nada: como mucho, tardarán un poco más la primera vez.\n\nEl espacio se libera al vaciar la Papelera."
        guard confirmar("¿Borrar las cachés elegidas?", texto, boton: "Mover a la Papelera", peligroso: true) else { return }
        let urls = elegidas.map(\.url)
        NSWorkspace.shared.recycle(urls) { movidos, _ in
            let pendientes = urls.filter { movidos[$0] == nil }
            Task.detached(priority: .userInitiated) {
                let error = pendientes.isEmpty ? nil : papeleraConFinder(pendientes)
                let fallidos = pendientes.filter { FileManager.default.fileExists(atPath: $0.path) }
                await MainActor.run {
                    if fallidos.isEmpty {
                        avisar("Cachés borradas", "Se movieron \(urls.count) cachés a la Papelera (\(total)). Vacía la Papelera para recuperar el espacio.")
                    } else {
                        let lista = fallidos.prefix(6).map { "• " + rutaCorta($0) }.joined(separator: "\n")
                        avisar("Algunas cachés no se pudieron mover", "\(lista)\n\n\(error ?? "")")
                    }
                    Modelo.compartido.buscarCaches()
                }
            }
        }
    }
}

struct VistaCaches: View {
    @EnvironmentObject var m: Modelo

    var body: some View {
        VStack(spacing: 0) {
            List {
                HStack(spacing: 16) {
                    Image(systemName: "bubbles.and.sparkles.fill")
                        .font(.system(size: 44)).foregroundStyle(.tint).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Limpiar cachés").font(.system(size: 26, weight: .bold, design: .rounded))
                        Text(m.buscandoCaches ? "Midiendo…" :
                             "Ocupan \(tamanoTexto(m.caches.reduce(0) { $0 + $1.tamano })) en total. Las apps las vuelven a crear si faltan.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)

                Section {
                    if m.midiendoLimpiezas && m.limpiezas.isEmpty {
                        HStack { ProgressView().controlSize(.small); Text("Mirando Docker, npm, Homebrew…").foregroundStyle(.secondary) }
                    } else if m.limpiezas.isEmpty {
                        Label("No hay herramientas que limpiar", systemImage: "checkmark.seal").foregroundStyle(.secondary)
                    } else {
                        ForEach(m.limpiezas) { FilaLimpieza(l: $0) }
                    }
                } header: {
                    Text("Limpiezas de apps")
                } footer: {
                    Text("Las hace la propia herramienta de cada app: borra solo lo que no hace falta y todo sigue funcionando.")
                        .foregroundStyle(.secondary)
                }

                Section {
                    if m.buscandoCaches {
                        HStack { ProgressView().controlSize(.small); Text("Midiendo las cachés…").foregroundStyle(.secondary) }
                    } else if m.caches.isEmpty {
                        Label("No hay cachés grandes", systemImage: "checkmark.seal").foregroundStyle(.secondary)
                    } else {
                        ForEach($m.caches) { $c in FilaCache(c: $c) }
                    }
                } header: {
                    HStack {
                        Text("De mayor a menor")
                        Spacer()
                        if !m.caches.isEmpty {
                            Button("Marcar las de más de 500 MB") {
                                for i in m.caches.indices { m.caches[i].marcado = m.caches[i].tamano >= 500_000_000 }
                            }
                            .buttonStyle(.link).font(.caption)
                        }
                    }
                } footer: {
                    Text("Consejo: cierra las apps antes de borrar su caché.").foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Liberarás \(tamanoTexto(m.totalCachesMarcado))").font(.headline)
                    Text("Van a la Papelera: el espacio se libera al vaciarla.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { m.buscarCaches(); m.medirLimpiezas() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Volver a medir")
                    .disabled(m.buscandoCaches)
                Button(role: .destructive) { m.borrarCaches() } label: {
                    Label("Borrar cachés", systemImage: "trash").padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .controlSize(.large)
                .disabled(m.buscandoCaches || m.totalCachesMarcado == 0)
            }
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(12)
        }
    }
}

struct FilaCache: View {
    @Binding var c: Cache

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $c.marcado).labelsHidden()
            Group {
                if let app = c.icono {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable()
                } else {
                    Image(systemName: "folder.fill").resizable().scaledToFit().foregroundStyle(.secondary).padding(3)
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.nombre).font(.body.weight(.medium)).lineLimit(1)
                Text(c.detalle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(tamanoTexto(c.tamano)).monospacedDigit()
                .foregroundStyle(c.tamano >= 1_000_000_000 ? .orange : .secondary)
            Button { mostrarEnFinder([c.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Mostrar en el Finder")
        }
    }
}
