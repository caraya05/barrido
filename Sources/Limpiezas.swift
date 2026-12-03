import SwiftUI
import AppKit

/// Una limpieza que hace la propia herramienta de una app (Docker, npm…): borra lo que no hace falta
/// y la app sigue funcionando igual; lo que necesite lo vuelve a descargar o crear.
struct Limpieza: Identifiable {
    let id: String
    let nombre: String
    let detalle: String
    let app: URL?                // para el icono
    let simbolo: String
    var tamano: Int64?           // nil: no se sabe cuánto ocupa
    var hasta = false            // el tamaño es un máximo (se borra solo lo que no se usa)
    var disponible = true
    var aviso: String? = nil     // se muestra al confirmar
    let comandos: [[String]]     // programa (ruta completa) y argumentos
}

private let rutasHerramientas = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin",
                                 "/Applications/Docker.app/Contents/Resources/bin"]

nonisolated func herramienta(_ nombre: String) -> String? {
    rutasHerramientas.map { $0 + "/" + nombre }.first { FileManager.default.isExecutableFile(atPath: $0) }
}

/// Ejecuta un programa y devuelve su código de salida y lo que escribió.
@discardableResult
nonisolated func ejecutar(_ comando: [String]) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: comando[0])
    p.arguments = Array(comando.dropFirst())
    var entorno = ProcessInfo.processInfo.environment
    entorno["PATH"] = (rutasHerramientas + [entorno["PATH"] ?? ""]).joined(separator: ":")
    p.environment = entorno
    p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    let salida = Pipe()
    p.standardOutput = salida
    p.standardError = salida
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    let datos = salida.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: datos, as: UTF8.self))
}

/// Las herramientas a veces escriben avisos antes del resultado: nos quedamos con la última línea.
nonisolated func ultimaLinea(_ s: String) -> String {
    s.split(separator: "\n").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
}

/// «3.308GB (7%)» → bytes.
nonisolated func bytesDocker(_ s: String) -> Int64 {
    let t = s.split(separator: " ").first.map(String.init) ?? ""
    let numero = Double(t.prefix { "0123456789.".contains($0) }) ?? 0
    let unidad = t.drop { "0123456789.".contains($0) }.uppercased()
    let m: Double = ["B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12][unidad] ?? 1
    return Int64(numero * m)
}

extension Modelo {
    nonisolated static func listarLimpiezas() -> [Limpieza] {
        let fm = FileManager.default
        let casa = fm.homeDirectoryForCurrentUser
        var res: [Limpieza] = []

        if let docker = herramienta("docker") {
            let app = URL(fileURLWithPath: "/Applications/Docker.app")
            let (ok, texto) = ejecutar([docker, "system", "df", "--format", "{{.Type}}\t{{.Size}}\t{{.Reclaimable}}\t{{.Active}}"])
            var filas: [String: (tam: Int64, libre: Int64, activos: Int)] = [:]
            for linea in texto.split(separator: "\n") {
                let c = linea.split(separator: "\t").map(String.init)
                guard c.count == 4 else { continue }
                filas[c[0]] = (bytesDocker(c[1]), bytesDocker(c[2]), Int(c[3]) ?? 0)
            }
            let abierto = ok == 0 && !filas.isEmpty
            let cache = filas["Build Cache"]
            res.append(Limpieza(
                id: "docker.cache", nombre: "Docker: caché de compilación",
                detalle: abierto ? "Capas guardadas de «docker build». Las próximas compilaciones tardarán algo más la primera vez."
                                 : "Abre Docker para ver cuánto se puede limpiar.",
                app: app, simbolo: "shippingbox",
                tamano: cache.map { $0.activos == 0 ? $0.tam : $0.libre }, disponible: abierto,
                comandos: [[docker, "builder", "prune", "-af"]]))
            let imagenes = filas["Images"], contenedores = filas["Containers"]
            res.append(Limpieza(
                id: "docker.imagenes", nombre: "Docker: imágenes y contenedores sin usar",
                detalle: abierto ? "Imágenes que ningún contenedor usa y contenedores detenidos. Si vuelves a necesitar una imagen, se descarga otra vez."
                                 : "Abre Docker para ver cuánto se puede limpiar.",
                app: app, simbolo: "shippingbox",
                tamano: abierto ? (imagenes?.libre ?? 0) + (contenedores?.libre ?? 0) : nil, disponible: abierto,
                aviso: "Se borrarán los contenedores detenidos y las imágenes que no usa ningún contenedor.",
                comandos: [[docker, "container", "prune", "-f"], [docker, "image", "prune", "-af"]]))
            let volumenes = filas["Local Volumes"]
            res.append(Limpieza(
                id: "docker.volumenes", nombre: "Docker: volúmenes sin usar",
                detalle: abierto ? "⚠︎ Pueden tener datos que quieras conservar, como bases de datos de proyectos que ahora no están en marcha."
                                 : "Abre Docker para ver cuánto se puede limpiar.",
                app: app, simbolo: "externaldrive",
                tamano: volumenes?.libre, disponible: abierto,
                aviso: "Los volúmenes guardan datos (por ejemplo, bases de datos). Los que no usa ningún contenedor ahora se borrarán para siempre: no van a la Papelera.",
                comandos: [[docker, "volume", "prune", "-af"]]))
        }

        if let npm = herramienta("npm") {
            let dir = casa.appendingPathComponent(".npm/_cacache")
            if fm.fileExists(atPath: dir.path) {
                res.append(Limpieza(id: "npm", nombre: "npm: caché de paquetes",
                                    detalle: "Copias de paquetes ya descargados. Se vuelven a descargar al instalar.",
                                    app: nil, simbolo: "shippingbox.circle", tamano: tamanoDe(dir),
                                    comandos: [[npm, "cache", "clean", "--force"]]))
            }
        }

        if let pnpm = herramienta("pnpm") {
            let (ok, ruta) = ejecutar([pnpm, "store", "path"])
            let dir = URL(fileURLWithPath: ultimaLinea(ruta))
            if ok == 0, fm.fileExists(atPath: dir.path) {
                res.append(Limpieza(id: "pnpm", nombre: "pnpm: paquetes que ningún proyecto usa",
                                    detalle: "Borra del almacén de pnpm solo lo que ya no usa ningún proyecto.",
                                    app: nil, simbolo: "shippingbox.circle", tamano: tamanoDe(dir), hasta: true,
                                    comandos: [[pnpm, "store", "prune"]]))
            }
        }

        if let brew = herramienta("brew") {
            let (_, ruta) = ejecutar([brew, "--cache"])
            let dir = URL(fileURLWithPath: ultimaLinea(ruta))
            res.append(Limpieza(id: "brew", nombre: "Homebrew: descargas y versiones antiguas",
                                detalle: "Instaladores ya usados y versiones viejas de lo que tienes instalado.",
                                app: nil, simbolo: "mug", tamano: tamanoDe(dir), hasta: true,
                                comandos: [[brew, "cleanup", "--prune=all", "-s"]]))
        }

        if fm.fileExists(atPath: casa.appendingPathComponent("Library/Developer/CoreSimulator/Devices").path) {
            let (_, texto) = ejecutar(["/usr/bin/xcrun", "simctl", "list", "devices", "unavailable"])
            let n = texto.split(separator: "\n").filter { $0.contains("(unavailable") }.count
            if n > 0 {
                res.append(Limpieza(id: "simuladores", nombre: "Xcode: simuladores que ya no sirven",
                                    detalle: "\(n) simulador(es) de versiones de iOS que ya no tienes instaladas.",
                                    app: nil, simbolo: "iphone", tamano: nil,
                                    comandos: [["/usr/bin/xcrun", "simctl", "delete", "unavailable"]]))
            }
        }
        return res
    }

    func medirLimpiezas() {
        midiendoLimpiezas = true
        Task.detached(priority: .userInitiated) {
            let l = Modelo.listarLimpiezas()
            await MainActor.run {
                let m = Modelo.compartido
                m.limpiezas = l
                m.midiendoLimpiezas = false
            }
        }
    }

    func limpiar(_ l: Limpieza) {
        let cuanto = l.tamano.map { (l.hasta ? "hasta " : "") + tamanoTexto($0) } ?? "lo que sobre"
        var texto = "\(l.detalle)\n\nSe liberará \(cuanto)."
        if let aviso = l.aviso { texto += "\n\n" + aviso }
        texto += "\n\nEsto no pasa por la Papelera."
        guard confirmar("¿\(l.nombre)?", texto, boton: "Limpiar", peligroso: l.aviso != nil) else { return }
        limpiando = l.id
        Task.detached(priority: .userInitiated) {
            var error: String?
            for c in l.comandos {
                let (codigo, salida) = ejecutar(c)
                if codigo != 0 { error = salida.split(separator: "\n").suffix(3).joined(separator: "\n"); break }
            }
            let fallo = error
            let nuevas = Modelo.listarLimpiezas()
            await MainActor.run {
                let m = Modelo.compartido
                let antes = l.tamano ?? 0
                let despues = nuevas.first { $0.id == l.id }?.tamano ?? 0
                m.limpiezas = nuevas
                m.limpiando = nil
                if let fallo {
                    avisar("No se pudo limpiar", fallo)
                } else {
                    avisar("Listo", antes > despues ? "Se liberaron \(tamanoTexto(antes - despues))." : "Limpieza terminada.")
                }
            }
        }
    }
}

struct FilaLimpieza: View {
    let l: Limpieza
    @EnvironmentObject var m: Modelo

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let app = l.app, FileManager.default.fileExists(atPath: app.path) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable()
                } else {
                    Image(systemName: l.simbolo).resizable().scaledToFit().foregroundStyle(.tint).padding(2)
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(l.nombre).font(.body.weight(.medium))
                Text(l.detalle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let t = l.tamano {
                Text((l.hasta ? "hasta " : "") + tamanoTexto(t)).monospacedDigit()
                    .foregroundStyle(t >= 1_000_000_000 ? .orange : .secondary)
            }
            if m.limpiando == l.id {
                ProgressView().controlSize(.small).frame(width: 60)
            } else {
                Button("Limpiar") { m.limpiar(l) }
                    .controlSize(.small)
                    .disabled(!l.disponible || m.limpiando != nil || l.tamano == 0)
                    .frame(width: 60)
            }
        }
        .opacity(l.disponible ? 1 : 0.6)
    }
}

/// Si Barrido tiene «Acceso total al disco» (hace falta para borrar los contenedores de otras apps).
nonisolated func tieneAccesoTotal() -> Bool {
    FileManager.default.isReadableFile(atPath: "/Library/Application Support/com.apple.TCC/TCC.db")
}

func abrirAccesoTotal() {
    if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
        NSWorkspace.shared.open(u)
    }
}
