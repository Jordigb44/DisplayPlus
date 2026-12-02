# Display+

Utilidad nativa de macOS para controlar monitores, inspirada en [BetterDisplay](https://github.com/waydabber/BetterDisplay). Vive en la barra de menús (y opcionalmente en el Dock) y ofrece una ventana principal con controles por pantalla.

> Estado: aplicación funcional, sin dependencias externas. El control por hardware (DDC/CI) depende de que macOS exponga el servicio de transporte del monitor; cuando no lo hace, Display+ usa atenuación por software.

## Requisitos

- macOS 14 Sonoma o posterior (probado en macOS 27.2.1, Apple Silicon).
- Xcode / Swift 6 para compilar.
- No requiere permisos de Accesibilidad ni de Grabación de pantalla.

## Compilar y ejecutar

```bash
./build.sh              # compila en release y crea build/Display+.app
./build.sh release --run
```

También puedes abrir el bundle generado:

```bash
open "build/Display+.app"
```

Al arrancar aparece un icono `display` en la barra de menús. **Clic izquierdo** abre un menú nativo desplegable, organizado como el de BetterDisplay: una sección plegable por pantalla (con **Principal/Duplicada/En negro**), slider de **Brillo (Combinado)** y, si el monitor los soporta, **Contraste** y **Volumen (hardware)**, seguido de **Resolución** y **Más opciones** (modo de visualización, frecuencia, color, ajustes de imagen, fuente de entrada, duplicación, rotación, perfil de color y gestión de la pantalla). Debajo aparecen **Presets**, **Todos los monitores** y **Herramientas**, y al final **Ajustes**, **Acerca de** y **Salir**. **Clic derecho** abre el menú rápido de BetterDisplay (conectar/reiniciar/redetectar pantallas, modo oscuro, Night Shift, True Tone, actualizaciones, consola, reiniciar y salir) y **⌥ clic** abre directamente los ajustes. Con varias pantallas conectadas el control unificado está activado por defecto.

La app también puede mostrarse en el **Dock**, activado por defecto. Al hacer clic en su icono se abre la ventana principal, y su menú contextual del Dock permite subir/bajar brillo, atenuar, poner la pantalla en negro, alternar el control unificado, aplicar presets, dormir las pantallas o activar el inicio de sesión sin abrir el menú de la barra de menús. Esta opción se puede desactivar en **Ajustes → General → Barra de menús y Dock**; los atajos globales siguen funcionando en cualquiera de los dos modos.

Para un informe rápido por consola:

```bash
"build/Display+.app/Contents/MacOS/DisplayPlus" --diagnostics
```

## Funciones

### Pantallas y modos

- Enumeración de todas las pantallas en línea, incluidas las integradas y las externas.
- Lista de resoluciones y frecuencias de refresco disponibles por pantalla.
- Detección y etiquetado de modos HiDPI cuando el monitor/macOS los ofrece.
- Cambio de modo mediante `CGConfigureDisplayWithDisplayMode`, con reintento por sesión si la configuración permanente falla.
- Recuperación automática del estado tras reconectar pantallas o despertar el equipo.
- **Renombrado de pantallas**: desde el menú de la barra (**Gestionar pantalla → Renombrar pantalla…**), desde el submenú **Pantalla principal**, desde la ventana flotante del panel de control o desde la **ventana principal** (**Renombrar pantalla…** en la tarjeta de brillo y color). Los nombres personalizados persisten y reemplazan a los detectados por macOS.

### Interfaz de la ventana principal

- La ventana principal se organiza en **pestañas**: **Brillo y color**, **Resolución y frecuencia**, **Atenuación y confort**, **Organización** y **DDC/CI**, junto al header siempre visible con nombre, badges (Integrada/Externa/Principal/Duplicada) y brillo actual.
- Tarjetas con esquinas redondeadas, sombras suaves y fondo de control que se adaptan al tema claro/oscuro del sistema.
- Acciones rápidas por tarjeta: aplicar, restablecer, volver a leer, renombrar y abrir ajustes de macOS.

### Brillo, contraste y volumen

Display+ elige el mejor mecanismo disponible para cada pantalla:

1. **DDC/CI por hardware** (`IOAVService` + I²C) para brillo, contraste, volumen y entrada de vídeo. Actúa en el propio monitor y funciona aunque no haya señal de vídeo.
2. **DisplayServices** (API privada de macOS) para pantallas integradas o compatibles.
3. **Software**: atenuación mediante una capa negra click-through sobre la pantalla.

La ventana principal muestra qué mecanismo está activo. En la pestaña **DDC/CI** puedes asignar manualmente una pantalla a un servicio detectado si la asociación automática falla. La asignación se guarda por fabricante/modelo/número de serie, no por el ID efímero de CoreGraphics.

### Confort visual

- **Atenuar pantalla**: capa negra hasta el 95 %, sin afectar al resto del sistema.
- **Temperatura cálida**: filtra el azul mediante tablas gamma, con restauración de las tablas originales al volver a 0 % o al salir.
- **Apagar visualmente la pantalla**: opción de pantalla en negro para concentrarse o evitar distracciones.
- Los valores de atenuación, temperatura y brillo por software se restauran al iniciar (configurable).

### Organización

- Hacer principal cualquier pantalla.
- Duplicar una pantalla en la principal y dejar de duplicar.
- Acceso directo a los ajustes de pantallas de macOS.

### Presets

- Guarda resolución, brillo, contraste, volumen, entrada, atenuación, temperatura y estado de pantalla en negro para todas las pantallas conectadas.
- Aplicación con un clic desde la ventana principal, el menú de la barra o los ajustes.
- Importación y exportación en JSON.
- Los presets se guardan en `~/Library/Application Support/Display+/presets.json`.

### Barra de menús y atajos

- Menú nativo desplegable que sigue la estructura de BetterDisplay: una sección plegable por pantalla con encabezado y estado **Principal**, **Duplicada** o **En negro**. El estado de plegado se recuerda por pantalla y al hacer clic en el encabezado el menú se vuelve a abrir ya plegado o desplegado. Con varias pantallas hay además **Contraer/Expandir todos los controles** para reducir el menú de un vistazo.
- **Brillo (Combinado)** con el valor actual y el mecanismo activo (DDC, Sistema o Software); **Contraste** y **Volumen (hardware)** cuando el monitor los soporta.
- **Resolución** con el modo actual como valor y submenús por tamaño y frecuencia, marcando el modo activo.
- **Asignar como pantalla principal** directamente en la sección de cada pantalla y en el submenú **Pantalla principal** (también disponible en el menú contextual del Dock), con confirmación por HUD. La pantalla principal actual aparece marcada y no se puede volver a asignar; las pantallas duplicadas deben dejar de duplicarse antes.
- **Más opciones** por pantalla: modo de visualización, frecuencia de actualización, modo de color, ajustes de imagen (brillo, contraste, atenuación y temperatura cálida), fuente de entrada por DDC/CI, duplicación/organización, rotación (con aviso si no está disponible), **Perfil de Color** por ColorSync, identificación, pantalla en negro, reinicialización, **Impedir reposo si está conectada** y restablecimiento.
- **Perfil de Color** permite elegir cualquier perfil ICC instalado (incluidos los calibrados por el usuario), ver el perfil actual, restaurar el de fábrica y abrir ColorSync Utility.
- **Gestionar pantalla** (dentro de **Más opciones**) por pantalla: *Configurar pantalla…*, *Renombrar pantalla…*, *Identificar visualmente*, *Copiar información de la pantalla*, *Pantalla en negro*, *Impedir reposo si está conectada*, reinicialización y restablecimiento.
- **Renombrar pantallas**: desde el menú de la barra, dentro de **Gestionar pantalla** de cada pantalla, o con el submenú **Pantalla principal**. El nombre personalizado se guarda y se usa en el menú, el HUD y la app. Sin renombrar, se usen los nombres detectados por macOS (p. ej. `PHL 243V7`).
- **Herramientas** con *Pantallas y pantallas virtuales*, *Mover pantallas*, *Ventana de filtro de vídeo* (panel de control flotante), *Colores del Sistema*, actualizaciones, consola, preferencias de Dock/icono/atajos y acceso a los ajustes de macOS.
- Clic derecho para el **menú rápido de BetterDisplay**: ajustes, conectar todas las pantallas, reiniciar pantallas externas, redetectar, modo oscuro, Night Shift, True Tone, buscar actualizaciones, mostrar consola, reiniciar y salir. Night Shift, True Tone y el modo oscuro usan los servicios del sistema y se deshabilitan con un aviso si no están disponibles.
- Niveles rápidos de brillo (0/25/50/75/100 %) para cada pantalla y para todas a la vez.
- **Identificar pantallas**: muestra durante unos segundos un número grande y el nombre sobre cada monitor para saber cuál es cuál.
- Bloque **Todos los monitores** con sliders globales, niveles rápidos, control unificado, negro, restablecer e identificación.
- El icono cambia a `display.slash` cuando todas las pantallas están en negro y el tooltip muestra el nombre y el brillo actuales.
- Icono de la barra con **temperatura de color** según el brillo de la pantalla principal (azul frío → naranja cálido), con `display.slash` si todas están en negro.
- HUD flotante al cambiar el brillo con atajos, con nombre de pantalla, porcentaje, acción (subir/bajar/ajustar) y mecanismo activo; el icono se calienta con el valor.
- Panel de control flotante con sección **Apariencia** rápida (modo oscuro, Night Shift, True Tone).
- Ajustes con pestañas (**General**, **DDC/CI**, **Atajos**, **Presets**, **Diagnóstico**) y tarjetas por sección.
- Control unificado de todas las pantallas activado por defecto; al mover una pantalla se ajustan las demás.
- Icono opcional en el Dock, activado por defecto, con menú contextual de acciones rápidas para controlar la app sin abrir la barra de menús.
- Panel de control flotante opcional desde **Herramientas → Panel de control…**.
- Porcentaje de brillo opcional junto al icono.
- **Acerca de Display+** y **Copiar información de la pantalla** en el menú.
- Atajos globales personalizables desde **Ajustes → Atajos**. Los valores predeterminados son:

| Atajo | Acción |
| --- | --- |
| ⌃⌥↑ | Subir brillo de la pantalla bajo el puntero |
| ⌃⌥↓ | Bajar brillo |
| ⌃⌥→ | Subir temperatura cálida |
| ⌃⌥← | Bajar temperatura cálida |
| ⌃⌥0 | Brillo al 100 % |
| ⌃⌥W | Temperatura cálida al 40 % / neutra |
| ⌃⌥D | Atenuar / restaurar |
| ⌃⌥B | Pantalla en negro |
| ⌃⌥R | Restablecer la pantalla actual |
| ⌃⌥A | Activar/desactivar el control unificado |
| ⌃⌥1…9 | Aplicar el preset 1…9 |
| ⌃⌥P | Abrir la ventana de Display+ |
| ⌃⌥, | Abrir los ajustes |

Cada atajo se puede cambiar pulsando el lápiz junto a su acción. En la hoja de grabación, pulsa la combinación nueva y guarda. Debe incluir ⌃, ⌥ o ⌘; si ya está asignada a otra acción, Display+ lo avisa. El botón de restablecer recupera el valor predeterminado.

### Ajustes

- Abrir al iniciar sesión mediante `SMAppService`.
- Mostrar la ventana principal al arrancar.
- Mostrar u ocultar el icono en el Dock y el porcentaje de brillo junto al icono de la barra de menús.
- Activar/desactivar DDC, atajos y restauración de software.
- Personalizar cada atajo global con un grabador de combinaciones y restablecer los valores predeterminados.
- Controlar todos los monitores a la vez (brillo, atenuación, temperatura y negro).
- Asignación manual de servicios DDC.
- Diagnóstico copiable con IDs, claves, modos, servicios DDC y capacidades.

## Limitaciones conocidas

BetterDisplay implementa funciones que van más allá de las APIs públicas de macOS. Display+ no incluye (por ahora):

- **Pantallas virtuales** para crear resoluciones HiDPI en monitores que no las ofrecen.
- **XDR / HDR headroom** y control avanzado de luminancia en pantallas Apple XDR.
- **Calibración guiada**: se pueden aplicar perfiles ICC existentes, pero no crear una calibración nueva desde la app.
- **Rotación desde la app**: el menú muestra la opción y remite a los Ajustes de pantalla de macOS, porque macOS 27 no expone una API pública estable para rotar monitores externos.
- **Detección DDC en todos los adaptadores**: macOS 27 expone `DCPAVServiceProxy` solo en algunas rutas. En el equipo de desarrollo (dos Philips 243V7/243S7) no aparece ningún servicio DDC y `DisplayServices` devuelve error para brillo; por eso el brillo se controla por software.
- Control DDC en Intel Macs antiguos, que usa rutas distintas (`IODisplayConnect`) no implementadas aquí.
- Escalado por GPU más allá de lo que ofrece CoreGraphics.

La app muestra el estado real en lugar de fingir que el hardware responde: si una escritura DDC falla, cae a software y lo indica.

## Tutorial

Guía rápida completa en [`docs/tutorial.md`](docs/tutorial.md).

Resumen:

1. Compila (`./build.sh release`) o descarga el **`.dmg`** desde [GitHub Releases](https://github.com/Jordigb44/DisplayPlus/releases).
2. Al arrancar aparece el icono `display` en la barra de menús.
3. **Clic izquierdo**: menú de pantallas con sliders, resolución, **Más opciones**, presets, herramientas.
4. **Clic derecho**: menú rápido (conexión, apariencia, actualizaciones, consola…).
5. **⌥ clic**: ajustes.

## Estructura del proyecto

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
    Views/               # Interfaz SwiftUI (incluye HotKeyRecorderSheet)
```

## Solución de problemas

- **No aparece el icono**: abre el bundle con `open "build/Display+.app"` (no solo el binario). El icono es un `NSStatusItem` nativo; si la barra está llena u ocultas iconos con apps tipo Hidden Bar, puede quedar fuera de vista. Comprueba también que no haya otra copia de Display+ en ejecución.
- **El menú no se despliega**: prueba clic izquierdo sobre el icono; el clic derecho abre el menú rápido. Si el icono está oculto por la barra, usa los atajos globales o el Dock.
- **El brillo no cambia en el monitor**: revisa la pestaña DDC/CI. Si no hay servicios, el control es por software (capa de atenuación visible como oscurecimiento).
- **La pantalla se queda atenuada**: pulsa ⌃⌥D o cierra la app; las capas se eliminan al salir.
- **Color raro tras usar temperatura cálida**: vuelve a 0 % o reinicia la app; también puedes restaurar el perfil de color en Ajustes del Sistema → Pantallas.
- **El inicio automático falla**: macOS puede pedir mover la app a `/Applications`; el error se muestra en Ajustes → General.

## Licencia

Display+ está licenciado bajo **Creative Commons Atribución-NoComercial 4.0 Internacional (CC BY-NC 4.0)**.

- ✅ **Puedes** usar, modificar y distribuir el software.
- ❌ **No comercial**: está prohibida cualquier uso con fines comerciales.
- ✅ **Atribución obligatoria**: al usar o redistribuir, debes nombrar a **Jordi Guix** como autor y mantener el aviso de licencia.

Ver el texto completo en el archivo [LICENSE](LICENSE).

> Nota: las APIs privadas utilizadas (`DisplayServices`, `IOAVService`, `CoreDisplay`) no forman parte del SDK público y pueden cambiar o dejar de funcionar en futuras versiones de macOS.
