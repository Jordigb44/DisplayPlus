<div align="center">

<img src="https://raw.githubusercontent.com/Jordigb44/DisplayPlus/main/docs/images/logo.png" width="150" alt="Display+">

# **Display+**

**Control de monitores desde la barra de menús para macOS**

[![License: CC BY-NC 4.0](https://img.shields.io/badge/License-CC_BY--NC_4.0-lightgrey.svg)](License)
[![Platform](https://img.shields.io/badge/Platform-macOS-000000?logo=apple&logoColor=white)](https://developer.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-orange.svg)](https://www.swift.org/)
![macOS](https://img.shields.io/badge/macOS-14%2B-999999?logo=apple&logoColor=white)

*Utilidad nativa de macOS para controlar brillo, contraste, resolución, presets, apariencia y organización de tus monitores desde la barra de menús — inspirada en [BetterDisplay](https://github.com/waydabber/BetterDisplay).*

[Releases](https://github.com/Jordigb44/DisplayPlus/releases) · [Web](https://jordigb44.github.io/DisplayPlus/) · [Tutorial](docs/tutorial.md) · [Reportar un problema](https://github.com/Jordigb44/DisplayPlus/issues)

</div>

---

## ✨ Características

### Monitoreo y control

- **Menú nativo desplegable** (clic izquierdo) con estructura estilo **BetterDisplay**: una sección plegable por pantalla con estado **Principal / Duplicada / En negro**, sliders de **Brillo (Combinado)**, **Contraste** y **Volumen (hardware)** cuando el monitor los soporta, **Resolución** con submenús por tamaño y frecuencia, y **Más opciones** (modo de visualización, frecuencia, modo de color, ajustes de imagen, fuente de entrada, duplicación, rotación, perfil de color, etc.).
- **Menú rápido** (clic derecho) con acciones de conexión, apariencia, actualizaciones, consola, reinicio y salida.
- **Control unificado** de todas las pantallas o control por pantalla; al mover una pantalla se ajustan las demás.
- **Presets** con guardar, aplicar, importar y exportar combinaciones de configuración.

### Interfaz de usuario

- **Ventana principal** con header persistente y tarjetas por tema (Brillo, Resolución, Confort, Organización, DDC/CI).
- **Renombrado de pantallas** desde el menú, sidebar, ventana principal o panel flotante.
- **HUD flotante** con nombre, valor, acción y mecanismo activo.
- Icono de barra que muestra el estado de la pantalla principal (principal, duplicada, en negro, sin señal).
- **Panel de control flotante** con secciones rápidas.
- **Ajustes** con pestañas (**General**, **DDC/CI**, **Atajos**, **Presets**, **Diagnóstico**).

### Confort y organización

- Atenuación por software, temperatura cálida (gamma), pantalla en negro.
- Identificación visual de pantallas (números y nombres).
- Asignar pantalla principal, duplicar, mover.

---

## 📦 Instalación

### Desde el bundle

```bash
open "build/Display+.app"
```

### Desde GitHub Releases

Descarga el último **`.dmg`** desde [Releases](https://github.com/Jordigb44/DisplayPlus/releases).

### Compilar desde el código

```bash
./build.sh              # compila en release y crea build/Display+.app
./build.sh release --run
```

### Requisitos

- macOS 14 o posterior (probado en macOS 27.2.1, Apple Silicon).
- Swift 6 para compilar.
- No requiere permisos de Accesibilidad ni de Grabación de pantalla.

---

## 🚀 Uso rápido

1. Al arrancar aparece el icono `display` en la barra de menús.
2. **Clic izquierdo** → menú de pantallas con sliders, resolución, **Más opciones**, presets, herramientas.
3. **Clic derecho** → menú rápido (conexión, apariencia, actualizaciones, consola…).
4. **⌥ clic** → ajustes.

Guía completa: [`docs/tutorial.md`](docs/tutorial.md).

---

## 🖥️ Control por línea de comandos (CLI)

Display+ se puede controlar completamente desde la terminal sin abrir la interfaz gráfica. Cuando se le pasan argumentos, la app ejecuta la acción y termina inmediatamente.

```bash
# Desde el bundle compilado
./build/Display+.app/Contents/MacOS/DisplayPlus <comando> [argumentos]

# Desde /Applications (tras instalar)
/Applications/Display+.app/Contents/MacOS/DisplayPlus <comando> [argumentos]
```

### Comandos disponibles

| Comando | Descripción |
| --- | --- |
| `--status`, `-s` | Mostrar estado de todas las pantallas |
| `--list-displays`, `-l` | Listar pantallas detectadas con su ID |
| `--set-brightness <pantalla> <0..1>` | Ajustar brillo de una pantalla |
| `--set-all-brightness <0..1>` | Ajustar brillo de todas las pantallas |
| `--ajustar-brillo <pantalla> <delta>` | Ajustar brillo relativo (p. ej. `-0.10`) |
| `--ajustar-todo-el-brillo <delta>` | Ajustar brillo relativo en todas |
| `--brillo-mas <pantalla>` | Subir brillo 10 % en una pantalla |
| `--brillo-menos <pantalla>` | Bajar brillo 10 % en una pantalla |
| `--todo-el-brillo-mas` | Subir brillo 10 % en todas las pantallas |
| `--todo-el-brillo-menos` | Bajar brillo 10 % en todas las pantallas |
| `--set-dimming <pantalla> <0..1>` | Ajustar atenuación de una pantalla |
| `--set-all-dimming <0..1>` | Ajustar atenuación de todas las pantallas |
| `--toggle-blackout <pantalla>` | Alternar pantalla en negro |
| `--set-all-blackout <true\|false>` | Todas las pantallas en negro |
| `--set-as-main <pantalla>` | Asignar pantalla principal |
| `--refresh` | Volver a detectar pantallas |
| `--sleep` | Dormir pantallas |
| `--diagnostics` | Mostrar diagnóstico completo |
| `--help`, `-h` | Mostrar esta ayuda |

La `<pantalla>` puede ser el nombre detectado (p. ej. `PHL 243V7`) o su ID numérico de CoreGraphics (p. ej. `44`).

Los comandos que cambian el brillo muestran durante 2 segundos un OSD con el nivel actual, centrado en la parte inferior de la pantalla y por encima del Dock.

Con Display+ abierta, los comandos se aplican en milisegundos. Si ejecutas varios seguidos, se encolan y se aplican todos en orden (no se pierde ninguno).

### Ejemplos

```bash
# Ver estado de todas las pantallas
/Applications/Display+.app/Contents/MacOS/DisplayPlus --status

# Bajar brillo a 50% en una pantalla específica
/Applications/Display+.app/Contents/MacOS/DisplayPlus --set-brightness "PHL 243V7" 0.5

# Subir brillo al 80% en todas las pantallas
/Applications/Display+.app/Contents/MacOS/DisplayPlus --set-all-brightness 0.8

# Bajar brillo 10% en una pantalla específica
/Applications/Display+.app/Contents/MacOS/DisplayPlus --brillo-menos "PHL 243V7"

# Bajar brillo 10% en todas las pantallas
/Applications/Display+.app/Contents/MacOS/DisplayPlus --todo-el-brillo-menos

# Subir brillo 10% en todas las pantallas
/Applications/Display+.app/Contents/MacOS/DisplayPlus --todo-el-brillo-mas

# Asignar una pantalla como principal
/Applications/Display+.app/Contents/MacOS/DisplayPlus --set-as-main 44

# Dormir todas las pantallas
/Applications/Display+.app/Contents/MacOS/DisplayPlus --sleep
```

## ⚙️ Configuración

- **Ajustes** con pestañas: General, DDC/CI, Atajos, Presets, Diagnóstico.
- **Atajos globales** personalizables (subir/bajar brillo, atenuar, temperatura, negro, presets…).
- **Mantén pulsado** el atajo de subir/bajar brillo para ajustarlo de forma continua. También funciona con botones de OpenLogi configurados como `HoldShortcut`.
- **Control unificado** de todas las pantallas activado por defecto.

---

## 🚧 Limitaciones conocidas

BetterDisplay implementa funciones que van más allá de las APIs públicas de macOS. Display+ no incluye (por ahora):

- **Pantallas virtuales**, **XDR / HDR headroom**, **calibración guiada**, **rotación** desde la app, **detección DDC en todos los adaptadores** y control DDC en Intel Macs.
- El control por hardware (DDC/CI) depende de que macOS exponga el servicio de transporte del monitor; cuando no lo hace, Display+ usa atenuación por software.

---

## 🧑‍💻 Autor

- **Jordi Guix** — [www.jordiguix.es](https://www.jordiguix.es)
- Repositorio: [github.com/Jordigb44/DisplayPlus](https://github.com/Jordigb44/DisplayPlus)

---

## 📄 Licencia

Display+ está licenciado bajo **Creative Commons Atribución-NoComercial 4.0 Internacional (CC BY-NC 4.0)**.

- ✅ **Puedes** usar, modificar y distribuir el software.
- ❌ **No comercial**: está prohibida cualquier uso con fines comerciales.
- ✅ **Atribución obligatoria**: al usar o redistribuir, debes nombrar a **Jordi Guix** como autor y mantener el aviso de licencia.

Ver el texto completo en el archivo [LICENSE](LICENSE). La versión en línea está en: https://github.com/Jordigb44/DisplayPlus/blob/main/LICENSE

> Nota: las APIs privadas utilizadas (`DisplayServices`, `IOAVService`, `CoreDisplay`) no forman parte del SDK público y pueden cambiar o dejar de funcionar en futuras versiones de macOS.

---

## 📁 Estructura del proyecto

```
Package.swift
build.sh
Resources/
  Info.plist
  AppIcon.icns
Sources/
  CDisplayShim/          # Puente C: IOAVService, DDC, DisplayServices, CoreDisplay
  DisplayPlus/
    DisplayPlusApp.swift # Punto de entrada AppKit + AppDelegate
    AppDelegate.swift    # Ventanas, menús, atajos
    StatusMenuController.swift # Icono de la barra y menú nativo desplegable
    SystemAppearance.swift # Modo oscuro, Night Shift y True Tone
    ColorProfileController.swift # Perfiles ICC por ColorSync
    DisplayIdentifier.swift # Números y nombres sobre cada pantalla
    DisplayManager.swift # Estado, refresco, modos, organización, presets
    DisplayState.swift   # Modelo observable por pantalla
    DisplayModes.swift   # Modos CoreGraphics y brillo de sistema
    DDC.swift            # Protocolo DDC/CI y descubrimiento de servicios
    DDCEngine.swift      # Cola serializada de I²C
    DimController.swift  # Capas de atenuación
    GammaController.swift# Temperatura de color
    Persistence.swift    # Ajustes, sesión y presets
    HotKeyManager.swift  # Atajos Carbon y combinaciones personalizadas
    HotKeyHUD.swift      # HUD flotante de brillo
    CLIController.swift  # Control por línea de comandos
    Views/               # Interfaz SwiftUI (incluye HotKeyRecorderSheet)
docs/
  index.html            # Web del proyecto
  tutorial.md           # Tutorial de uso
  images/logo.png       # Logo
```

---

## 🛠 Solución de problemas

- **No aparece el icono**: abre el bundle con `open "build/Display+.app"` (no solo el binario). El icono es un `NSStatusItem` nativo; si la barra está llena u ocultas iconos con apps tipo Hidden Bar, puede quedar fuera de vista. Comprueba también que no haya otra copia de Display+ en ejecución.
- **El menú no se despliega**: prueba clic izquierdo sobre el icono; el clic derecho abre el menú rápido. Si el icono está oculto por la barra, usa los atajos globales o el Dock.
- **El brillo no cambia en el monitor**: revisa la pestaña DDC/CI. Si no hay servicios, el control es por software (capa de atenuación visible como oscurecimiento).
- **La pantalla se queda atenuada**: pulsa ⌃⌥D o cierra la app; las capas se eliminan al salir.
- **Color raro tras usar temperatura cálida**: vuelve a 0 % o reinicia la app; también puedes restaurar el perfil de color en Ajustes del Sistema → Pantallas.
- **El inicio automático falla**: macOS puede pedir mover la app a `/Applications`; el error se muestra en Ajustes → General.
