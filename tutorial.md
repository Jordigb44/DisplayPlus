# Tutorial de Display+

Guía rápida para usar **Display+**, la utilidad nativa de macOS para controlar tus monitores desde la barra de menús.

## Requisitos

- macOS 14 o superior.
- Una o más pantallas conectadas (las integradas y/o externas).

## Primeros pasos

1. **Compila o descarga** la app:
   - Desde el repositorio: `./build.sh release` y luego `open "build/Display+.app"`.
   - O descarga el último **`.dmg`** desde las [versiones de GitHub Releases](https://github.com/Jordigb44/DisplayPlus/releases).

2. **Al arrancar** aparece un icono `display` en la barra de menús.

3. **Clic izquierdo** abre el **menú de pantallas** (estilo BetterDisplay):
   - Una sección plegable por pantalla con el estado **Principal**, **Duplicada** o **En negro**.
   - Slider **Brillo (Combinado)** y, si el monitor lo soporta, **Contraste** y **Volumen (hardware)**.
   - **Resolución** con el modo actual y submenús por tamaño/frecuencia.
   - **Más opciones**: modo de visualización, frecuencia, modo de color, ajustes de imagen, fuente de entrada, duplicar, rotar, perfil de color, etc.
   - **Presets**, **Todos los monitores**, **Herramientas**, **Ajustes…**, **Acerca de Display+** y **Salir**.

4. **Clic derecho** abre el **menú rápido**:
   - Conectar/redetectar pantallas, modo oscuro, Night Shift, True Tone, actualizaciones, consola, reiniciar y salir.

5. **⌥ clic** sobre el icono abre directamente los ajustes.

## Funciones principales

- **Brillo, contraste y atenuación** por pantalla o control unificado.
- **Presets**: guardar y aplicar combinaciones de brillo/modo/arranque.
- **Atajos globales** configurables (subir/bajar brillo, ajustar atenuación, etc.).
- **Renombrar pantallas** desde el menú (**Gestionar pantalla → Renombrar pantalla…**) o desde la ventana principal.
- **Perfil de color** por ColorSync: elegir, ver y restaurar perfiles ICC.
- **Identificar pantallas**: números y nombres sobre cada monitor.

## Solución de problemas

- Si el brillo no cambia: comprueba que `DisplayServices` pueda escribir (en algunos monitores externos el control es por software).
- Copia el diagnóstico desde **Herramientas → Copiar diagnóstico** y compártelo al reportar un fallo.

## Créditos

Creado por **Jordi Guix**. Web: [www.jordiguix.es](https://www.jordiguix.es).
