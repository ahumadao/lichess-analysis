# lichess-analysis

Análisis de mis propias partidas de Lichess en R: descarga el historial vía la API pública, arma una tabla ordenada y calcula en qué aperturas, ritmos y horarios rindo mejor o peor **respecto a lo esperado por ELO**, cómo pierdo y si "tilteo" después de una derrota.

## Requisitos

```r
install.packages(c("tidyverse", "httr2", "jsonlite"))
```

(`lubridate` viene con `tidyverse`.)

## Cómo usarlo

1. El script viene configurado para mi cuenta:

   ```r
   usuario <- "ahumada-oliva"
   ```

   Para analizar otra cuenta, cambia esa línea al inicio de `analisis_lichess.R`.

2. **(Opcional) Token para descargar más rápido.** Sin token Lichess entrega ~20 partidas/seg (3000 partidas ≈ 2–3 min). Crea un token personal en <https://lichess.org/account/oauth/token> (no necesita ningún permiso) y defínelo como variable de entorno antes de abrir R:

   ```powershell
   [Environment]::SetEnvironmentVariable("LICHESS_TOKEN", "lip_xxxxx", "User")
   ```

   o agrégalo a `~/.Renviron` como `LICHESS_TOKEN=lip_xxxxx`. El script lo usa automáticamente si existe.

3. Ejecuta desde la carpeta del proyecto:

   ```powershell
   Rscript analisis_lichess.R
   ```

   o con `source("analisis_lichess.R")` en RStudio (con el directorio de trabajo en esta carpeta).

La primera ejecución descarga y guarda las partidas en `datos/partidas_<usuario>.rds`; las siguientes usan ese caché. Para volver a descargar (p. ej. tras jugar más), pon `refrescar <- TRUE`. Otros parámetros al inicio: `max_partidas` (3000 por defecto) y `zona_horaria` (`America/Santiago`).

Solo se consideran partidas **rated** de ajedrez **estándar** (sin variantes).

## Informe completo (Quarto)

`informe_lichess.qmd` genera un informe HTML con todo lo anterior y además: evolución del ELO, rendimiento según la fuerza del rival, blancas contra negras, primeras jugadas, sesiones y cansancio, cómo terminan las partidas, rivales repetidos, uso del reloj y apuro de tiempo, errores por fase y según el reloj, precisión y partidas ganadas que se escaparon (con enlace a Lichess).

```
quarto render informe_lichess.qmd
```

Genera `informe_lichess.html` (un solo archivo, se abre en el navegador). Descarga las partidas con jugadas, relojes y análisis del motor, y las guarda en `datos/partidas_completas_<usuario>.rds`; se vuelven a descargar si esa caché tiene más de un día (`dias_cache`). Los parámetros están en el primer bloque de código.

Al inicio del informe hay dos botones para **descargar las partidas en PGN** como `.txt` (también quedan en `salida/`):

- `pgn_para_claude_<usuario>.txt`: las `partidas_para_claude` partidas más recientes (200 por defecto), solo con encabezados, jugadas y los signos `?`/`?!`/`??`, sin relojes ni variantes del motor. Está pensado para subirlo a claude.ai y pedirle que analice tus partidas.
- `pgn_completo_<usuario>.txt`: todas las partidas con relojes, evaluaciones, comentarios y variantes sugeridas, para importarlo en un estudio de Lichess, ChessBase o SCID.

El informe parte con **Qué entrenar**: una lista de prioridades calculada a partir de tus datos (piezas colgadas, mates no vistos, reloj, conversión de ventajas, fase más débil, tilt, sesiones largas, peor apertura), cada una con enlaces a los puzzles de Lichess del tema. Se calcula con tus últimas 60 partidas (`partidas_recientes`), se ordena por cuántos puntos te cuesta cada problema y compara cada dato con tus partidas anteriores. Además incluye: **¿Estás mejorando?** (errores por partida a lo largo del tiempo), **tipos de error**, **errores que repites en la apertura**, **cuánto piensas antes de equivocarte**, **conversión de ventajas** y **partidas para revisar** (la jugada que más te costó en cada derrota reciente, con enlace directo a esa posición).

Al final del informe está **Tus últimas 10 partidas**: una tabla con fecha, jugadores, resultado, apertura, ritmo, enlace a Lichess y el PGN de cada partida, con los relojes de cada jugada y el análisis del motor (el de Lichess si existe; si no, el de Stockfish, que `anotar.py` agrega al PGN como `[%eval]` y signos `?!`/`?`/`??` con la mejor jugada). Las 10 partidas también se descargan juntas como `ultimas_10_<usuario>.txt`.

### Análisis con Stockfish

Lichess solo trae evaluaciones de las partidas en que pediste el análisis. `motor.py` analiza **todas** las demás con Stockfish (profundidad 12) y clasifica cada error (pieza colgada, pieza gratis no capturada, mate no visto, caer en mate). El informe lo ejecuta solo si encuentra Python con el paquete `chess` y Stockfish (en el `PATH` o en `STOCKFISH_PATH`); si no, usa solo el análisis de Lichess. Los resultados se acumulan en `datos/motor_<usuario>.csv` y cada ejecución analiza como máximo `MOTOR_MAX_NUEVAS` partidas nuevas (300 por defecto).

```powershell
pip install chess
$env:STOCKFISH_PATH = "C:\ruta\a\stockfish.exe"
quarto render informe_lichess.qmd
```

Para las secciones de error se usa el análisis de Lichess cuando existe y el de Stockfish local para el resto. La precisión (%) solo la calcula Lichess. Las partidas con **ELO provisional** (las primeras de la cuenta) no cuentan para las comparaciones con el ELO esperado.

## Publicación automática en GitHub Pages

`.github/workflows/informe.yml` regenera el informe **una vez al día** (10:17 UTC, 07:17 en Chile) (y en cada push) en GitHub Actions: descarga las partidas, analiza las nuevas con Stockfish y publica el HTML en GitHub Pages, junto con los dos archivos PGN. El análisis de Stockfish se guarda en la caché de Actions para no repetirlo.

Configuración (una sola vez):

1. Sube el repositorio a GitHub (público, para que Pages sea gratis).
2. En **Settings → Pages → Build and deployment → Source**, elige **GitHub Actions**.
3. (Opcional) En **Settings → Secrets and variables → Actions**, crea el secreto `LICHESS_TOKEN` con tu token de Lichess.
4. En la pestaña **Actions**, ejecuta *Publicar informe* con **Run workflow** para la primera publicación. La primera vez tarda más (~20–30 min), porque Stockfish analiza todo el historial.

El informe queda en `https://<tu-usuario>.github.io/lichess-analysis/`. GitHub desactiva los workflows programados después de 60 días sin actividad en el repositorio; si pasa, se reactiva con un clic en la pestaña Actions.

## Partidas contra un rival en particular

```powershell
Rscript vs_rival.R nombre-del-rival
```

Descarga **todas** las partidas entre tú y ese rival (rated y casuales, cualquier ritmo y variante) con todo lo que entrega la API: jugadas, relojes, evaluaciones del motor, precisión, apertura, fases y anotaciones de errores. Genera:

- `salida/vs_<rival>.pgn`: el PGN completo, para importarlo en un estudio de Lichess, ChessBase, SCID, etc.
- `salida/vs_<rival>.csv`: una fila por partida (resultado, apertura, precisión, blunders, enlace).
- `datos/vs_<rival>.rds`: la respuesta JSON completa.

Y muestra en consola el marcador, el rendimiento por ritmo y color, las aperturas, cómo terminan las partidas y la precisión media (solo para las partidas con análisis del motor).

## Qué significa cada resultado

Concepto clave: **`esperado`** es la puntuación que la fórmula ELO predice según la diferencia de rating (vs. alguien de igual ELO = 0,5; vs. alguien 200 puntos más fuerte ≈ 0,24). **`sobre_esp`** = puntos obtenidos − esperado. Si es positivo, rindes *mejor* de lo que tu rating predice; si es negativo, peor. Es más justo que el % de victorias, porque no castiga jugar contra rivales más fuertes.

Cada tabla resumen tiene: `n` (partidas), `pct_puntos` (puntos promedio: 1 victoria, 0,5 tablas, 0 derrota) y `sobre_esp` (promedio de puntos sobre lo esperado).

| Objeto | Qué responde |
|---|---|
| `por_apertura` | Rendimiento por **familia de apertura** y color (p. ej. "Sicilian Defense" agrupa todas sus variantes). Solo aperturas con al menos `min_partidas_apertura` partidas (5 por defecto); ordenado de peor a mejor. Arriba están las que conviene estudiar o dejar de jugar. |
| `por_ritmo` | Rendimiento por ritmo: bullet, blitz, rapid, classical, correspondence. |
| `por_hora` | Rendimiento por franja horaria (hora de Chile): madrugada 0–5 h, mañana 6–11 h, tarde 12–17 h, noche 18–21 h, "tarde-noche" 22–23 h. |
| `como_pierdo` | De las derrotas, en cada ritmo, qué % fue por `mate`, `resign` (abandono), `outoftime` (tiempo), etc. Muchas derrotas por tiempo = problema de gestión del reloj. |
| `tilt` | Rendimiento en la partida **siguiente** a una victoria, tablas o derrota. Si después de `derrota` el `sobre_esp` cae claramente, hay tilt: conviene parar tras perder. |
| Gráfico | Barras de `sobre_esp` por apertura, separado por blancas/negras. Verde = rindes sobre lo esperado, rojo = bajo lo esperado; `n=` es el número de partidas. Se guarda en `salida/rendimiento_por_apertura.png`. |

### Cómo leer los números con cautela

- Con pocas partidas (5–30) incluso diferencias de ±10 % pueden ser ruido. Fíjate en aperturas con `n` alto y diferencias grandes.
- `tilt` compara con la partida inmediatamente anterior aunque haya sido días antes, así que mide "después de perder" en general, no solo dentro de una misma sesión.
