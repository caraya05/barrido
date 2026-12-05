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

<p align="center">
  <a href="https://github.com/caraya05/barrido/releases/latest"><img src="https://img.shields.io/github/v/release/caraya05/barrido?label=versi%C3%B3n&color=orange" alt="Versión"></a>
  <a href="https://github.com/caraya05/barrido/releases"><img src="https://img.shields.io/github/downloads/caraya05/barrido/total?label=descargas" alt="Descargas"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple" alt="macOS 26 o posterior">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licencia-MIT-blue" alt="Licencia MIT"></a>
</p>

<p align="center">
  <img src="docs/ventana.png" width="820" alt="Barrido mostrando una app y los archivos que deja escondidos">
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
- **Limpiar cachés** (botón de la barra de arriba): ve qué cachés ocupan más espacio, de mayor a menor, y bórralas. Las apps las vuelven a crear cuando las necesitan.
- **Restos de apps borradas**: lo que dejaron en la Biblioteca apps que ya no están en el Mac (porque las borraste arrastrándolas a la Papelera). Solo aparece lo que lleva el identificador de una app que no está instalada, de una empresa de la que no tienes ninguna otra app, y que nada ha tocado en la última semana. Viene todo sin marcar: revisas y eliges.
- **Apps que no usas**: las que no abres desde hace 3, 6 o 12 meses, con lo que ocupan. Un botón te lleva a desinstalarlas con todos sus restos.
- **Archivos grandes**: las descargas viejas que no has abierto en meses y los archivos enormes de tu carpeta personal, de mayor a menor.
- **Limpiezas de apps**, en la misma pantalla de las cachés: deja que la propia herramienta borre lo que sobra y todo sigue funcionando. Docker (caché de compilación, imágenes y contenedores sin usar, volúmenes sin usar), npm, pnpm y Homebrew.

<p align="center">
  <img src="docs/sin-usar.png" width="720" alt="Barrido mostrando las apps que no se abren desde hace meses">
</p>

## Hecho con cuidado

- **Todo va a la Papelera**, nunca se borra directamente: si te arrepientes, lo recuperas.
- **Solo coincidencias exactas** con el identificador de la app (y de sus extensiones internas). Si no está seguro de que algo es de esa app, **no lo marca**. Por eso puede dejar alguna carpeta con un nombre distinto; mejor eso que borrar algo de otra app.
- **Las apps de Apple no aparecen**: vienen con macOS y están protegidas.
- Lo que está en la carpeta del sistema se marca con 🔒: el Finder te pedirá tu contraseña.
- **Apps instaladas como administrador** (por ejemplo, desde un instalador .pkg) o datos protegidos: si macOS no deja moverlos a Barrido, se los pasa al **Finder**, que te pide la contraseña. La primera vez macOS te preguntará si Barrido puede usar el Finder: di que sí. Los contenedores de las apps de la App Store solo se pueden borrar si le das a Barrido **Acceso total al disco** (Barrido te lleva a ese ajuste).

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

## Preguntas frecuentes

- **¿Por qué macOS dice que no puede comprobar la app?** Porque no está firmada con una cuenta de desarrollador de pago de Apple (cuesta 99 $ al año). El código está aquí, a la vista. Ábrela una vez con «Abrir igualmente» (ver arriba) y no vuelve a preguntar.
- **¿Cómo la actualizo?** Descarga la versión nueva y reemplaza la app en **Aplicaciones**. Tus datos y ajustes se conservan.
- **¿Cómo la desinstalo?** Ciérrala y arrástrala a la Papelera.
- **¿Puede borrar algo que no debe?** Barrido solo marca archivos cuyo nombre coincide exactamente con el identificador de la app, y todo va a la Papelera. Revisa la lista antes de pulsar **Desinstalar** y desmarca lo que quieras conservar.
- **¿Y las apps de la App Store?** También se pueden desinstalar; macOS puede pedirte tu contraseña.

## Compilar desde el código

```bash
xcode-select --install
git clone https://github.com/caraya05/barrido.git
cd barrido
./compilar.sh
open build/Barrido.app
```

Al subir cambios a `main`, GitHub compila la app y, si la versión de `Info.plist` es nueva, publica esa versión con el `.zip` listo para descargar ([`publicar.yml`](.github/workflows/publicar.yml)). Si activas el hook con `git config core.hooksPath .githooks`, cada `git push` además la compila e instala en `/Applications`.

## Más apps de la misma familia

Todas gratis, de código abierto y sin enviar nada a internet.

| | | |
|---|---|---|
| <img src="https://raw.githubusercontent.com/caraya05/faro/main/docs/icono.png" width="40" alt=""> | [**Faro**](https://github.com/caraya05/faro) | Avisos a pantalla completa que no se te escapan. |
| <img src="https://raw.githubusercontent.com/caraya05/transforma/main/docs/icono.png" width="40" alt=""> | [**Transforma**](https://github.com/caraya05/transforma) | Convierte fotos, vídeos y audio arrastrando y soltando. |
| <img src="https://raw.githubusercontent.com/caraya05/folio/main/docs/icono.png" width="40" alt=""> | [**Folio**](https://github.com/caraya05/folio) | Une, ordena, firma y comprime PDFs. |
| <img src="https://raw.githubusercontent.com/caraya05/burbuja/main/docs/icono.png" width="40" alt=""> | [**Burbuja**](https://github.com/caraya05/burbuja) | Graba tu pantalla con tu cámara en una burbuja. |
| <img src="https://raw.githubusercontent.com/caraya05/pulso/main/docs/icono.png" width="40" alt=""> | [**Pulso**](https://github.com/caraya05/pulso) | CPU, memoria y red en la barra de menús, y qué app frena tu Mac. |

## Desarrollador

<table>
  <tr>
    <td><img src="docs/desarrollador.png" width="72" alt="caraya05"></td>
    <td>
      <b>Creado por <a href="https://github.com/caraya05">caraya05</a></b><br>
      Apps nativas para Mac, gratuitas, de código abierto y sin rastreo.
    </td>
  </tr>
</table>

## Licencia

[MIT](LICENSE).

---

<details>
<summary><b>English</b></summary>

**Barrido** fully uninstalls Mac apps: it finds the leftovers they keep in your Library (caches, preferences, containers, saved state, logs, launch agents…) using exact bundle-ID matches only, shows their size, and moves everything to the **Trash** (never deletes permanently). It also finds leftovers of apps you already deleted, apps you haven't opened in months (with their size), old downloads and huge files, and cleans caches. Apple apps are excluded. No network, no tracking. macOS 26+, universal. [Download](https://github.com/caraya05/barrido/releases/latest/download/Barrido.zip). MIT license.

</details>
