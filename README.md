<p align="center">
  <img src="docs/icono.png" width="128" alt="Icono de Barrido">
</p>

<h1 align="center">Barrido</h1>

<p align="center">
  <b>Desinstala apps del todo.</b><br>
  La app y los archivos que deja escondidos en tu Mac, a la Papelera en un clic.
</p>

<p align="center">
  <a href="https://github.com/caraya05/barrido/releases/latest/download/Barrido.zip"><b>⬇︎ Descargar Barrido para Mac</b></a>
  · macOS 26 o posterior · Apple silicon e Intel · Gratis y de código abierto
</p>

---

## El problema

Cuando arrastras una app a la Papelera, sus **cachés, preferencias y datos** se quedan en la Biblioteca. A veces son gigas: la caché de una app de música puede pasar de 4 GB. Barrido los encuentra y los quita junto con la app.

Alternativa gratuita a AppCleaner y a la función de desinstalar de CleanMyMac.

## Qué hace

- Lista tus apps (con buscador) o deja que **arrastres una** a la ventana.
- Encuentra sus restos en la Biblioteca: datos de la app, caché, preferencias, contenedores, estado guardado, registros, datos web, cookies, arranque automático y ayudantes del sistema.
- Muestra **cuánto ocupa cada cosa** y cuánto vas a liberar; puedes desmarcar lo que quieras conservar.
- Si la app está abierta, te ofrece cerrarla antes.

## Hecho con cuidado

- **Todo va a la Papelera**, nunca se borra directamente: si te arrepientes, lo recuperas.
- **Solo coincidencias exactas** con el identificador de la app (y de sus extensiones internas). Si no está seguro de que algo es de esa app, **no lo marca**. Por eso puede dejar alguna carpeta con un nombre distinto; mejor eso que borrar algo de otra app.
- **Las apps de Apple no aparecen**: vienen con macOS y están protegidas.
- Lo que está en la carpeta del sistema se marca con 🔒: macOS te pedirá tu contraseña.

## Instalación

1. [Descarga **Barrido.zip**](https://github.com/caraya05/barrido/releases/latest/download/Barrido.zip) y ábrelo.
2. Arrastra **Barrido** a **Aplicaciones**.
3. **La primera vez**, macOS dirá que no puede comprobar la app (no está firmada con una cuenta de pago de Apple). Ve a **Ajustes del Sistema › Privacidad y seguridad** y pulsa **«Abrir igualmente»**. O en el Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Barrido.app
   ```

## Permisos y privacidad

- Para mover a la Papelera otras apps y sus datos, macOS puede pedirte permiso de **Gestión de apps** o acceso a **datos de otras apps**. Es normal: es lo que te protege de programas que tocan tus apps sin avisar.
- **Nada sale de tu Mac**: sin internet, sin cuentas, sin estadísticas.

## Compilar desde el código

```bash
xcode-select --install
git clone https://github.com/caraya05/barrido.git
cd barrido
./compilar.sh
open build/Barrido.app
```

## Más apps de la misma familia

| | |
|---|---|
| [**Faro**](https://github.com/caraya05/faro) | Recordatorios a pantalla completa que no se te escapan. |
| [**Transforma**](https://github.com/caraya05/transforma) | Convierte fotos, vídeos y audio arrastrando y soltando. |
| [**Folio**](https://github.com/caraya05/folio) | Une, ordena, firma y comprime PDFs. |
| [**Burbuja**](https://github.com/caraya05/burbuja) | Graba tu pantalla con tu cámara en una burbuja. |

## Licencia

[MIT](LICENSE).

---

<details>
<summary><b>English</b></summary>

**Barrido** fully uninstalls Mac apps: it finds the leftovers they keep in your Library (caches, preferences, containers, saved state, logs, launch agents…) using exact bundle-ID matches only, shows their size, and moves everything to the **Trash** (never deletes permanently). Apple apps are excluded. No network, no tracking. macOS 26+, universal. [Download](https://github.com/caraya05/barrido/releases/latest/download/Barrido.zip). MIT license.

</details>
