# Om — Guía de uso del logo

## 1. El logo
- **Idea:** una calavera de perfil hecha solo con las letras del nombre. La **O** es el cráneo, su hueco es el **ojo** y la **m** es la **mandíbula**.
- **Estilo:** formas tipo burbuja, contorno negro grueso de sticker, verde lima y una inclinación de −6° que le da actitud.
- **Versiones:**
  - símbolo: uso principal en ícono, favicon y avatar
  - horizontal: web, README y cabeceras
  - apilado: stickers, merch y formatos cuadrados
  - wordmark solo: cuando el símbolo ya aparece cerca
- **Tres acabados por versión:**
  - degradado (por defecto): `om-*.svg`
  - color plano (impresión y tamaños chicos): `om-*-flat.svg`
  - un solo color (sellos, grabado, bordado, vinilo de corte): `om-*-line.svg` y sus derivados en `variants/`

## 2. Espacio de respeto
Deja libre alrededor del logo como mínimo **1 × el diámetro del ojo** en todos los lados. La medida crece y se achica con el logo.

## 3. Tamaño mínimo
| Versión | Pantalla | Impresión |
|---|---|---|
| Símbolo | 16 px. Por debajo de 48 px usa `om-symbol-small.svg` o `web/favicon.*` | 8 mm |
| Horizontal | 120 px de ancho | 30 mm de ancho |
| Apilado | 72 px de ancho | 18 mm de ancho |

## 4. Color
| Nombre | HEX | RGB | CMYK (aprox.) | Pantone (aprox.) |
|---|---|---|---|---|
| **Lima** (principal, plano) | `#9BEB46` | 155 235 70 | 40 0 85 0 | 375 C |
| Verde (inicio del degradado) | `#2FD158` | 47 209 88 | 70 0 80 0 | 7480 C |
| Lima claro (final del degradado) | `#D7FF3C` | 215 255 60 | 18 0 85 0 | 380 C |
| **Tinta** | `#141414` | 20 20 20 | 0 0 0 100 | Black 6 C |
| Hueso (fondo claro sugerido) | `#F4F1E8` | 244 241 232 | 3 4 8 0 | — |

El degradado va de abajo a la izquierda (verde) a arriba a la derecha (lima claro) y es **uno solo para toda la marca**: cráneo y m comparten el mismo barrido. Las equivalencias CMYK y Pantone son aproximadas: confírmalas con una guía física antes de imprimir.

**Fondos aprobados:**
- color (degradado o plano) sobre blanco, hueso o tinta
- un color en tinta sobre fondos claros
- un color en blanco sobre fondos oscuros
- un color en lima sobre tinta

**Sobre fotos:** usa la versión blanca o la tinta en una zona tranquila, o el símbolo dentro del tile oscuro del ícono de app.

**Accesibilidad:** el lima sobre blanco tiene poco contraste. Por eso el contorno negro forma parte del logo: nunca lo quites en fondos claros, y no uses el lima para textos sobre blanco.

## 5. Tipografía
- El wordmark "Om" está **dibujado a medida**, con la misma construcción que el símbolo. No es una fuente: no lo reescribas con un teclado.
- Tipografías sugeridas para títulos y textos de la interfaz (licencia OFL, gratuitas, también para uso comercial):
  - títulos: **Fredoka** SemiBold
  - texto: **Inter**
  - código y terminal: **JetBrains Mono**
  - alternativa web: `system-ui, sans-serif`

## 6. Qué no hacer
- No estirar, aplastar ni enderezar la inclinación.
- No separar la m de la O ni cambiar el largo de las patas.
- No pasar a un color la versión de capas: se vuelve una mancha. Para un color usa siempre `*-line.svg` o `variants/`.
- No quitar el contorno negro en fondos claros.
- No agregar sombras, brillos, otros degradados ni colores fuera de la paleta.
- No reacomodar ni cambiar la proporción entre símbolo y wordmark en los lockups.

## 7. Archivos
```
om/
├── svg/        masters vectoriales: symbol, wordmark, horizontal, stacked (degradado, -flat, -line)
│               + om-symbol-small (versión para tamaños chicos)
├── variants/   un color: -black, -white, -mono-9beb46
├── png/        PNG transparentes a 512, 1200 y 2400 px de ancho
├── web/        favicon.ico/.svg, favicon 16/32/48, apple-touch-icon, icon-192/512, maskable,
│               site.webmanifest y head-snippet.html (pega el contenido en el <head>)
├── board/      presentación con mockups (om-presentacion.html y slides/*.png)
└── guia-de-marca.md
```
Fuente editable: `ommo/kit_src/build_kit.py` regenera todos los SVG (geometría exacta, sin trazos ni transformaciones).

## 8. Pendiente
- **Búsqueda de marca registrada** para "Om" antes de usarlo comercialmente. Es un nombre corto y muy usado: conviene una búsqueda profesional.
- Masters para imprenta (PDF/EPS en CMYK): se pueden generar a partir de los SVG con Inkscape o Illustrator.
