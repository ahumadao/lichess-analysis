# lichess-analysis

Análisis de mis propias partidas de Lichess en R: descarga el historial vía la API pública, arma una tabla ordenada y calcula en qué aperturas, ritmos y horarios rindo mejor o peor **respecto a lo esperado por ELO**, cómo pierdo y si "tilteo" después de una derrota.

## Requisitos

```r
install.packages(c("tidyverse", "httr2", "jsonlite"))
```

(`lubridate` viene con `tidyverse`.)

## Cómo usarlo

1. Abre `analisis_lichess.R` y cambia la línea

   ```r
   usuario <- "TU_USUARIO"
   ```

   por tu nombre de usuario de Lichess. Si lo dejas así, el script se detiene con un aviso.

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

## Qué significa cada resultado

Concepto clave: **`esperado`** es la puntuación que la fórmula ELO predice según la diferencia de rating (vs. alguien de igual ELO = 0,5; vs. alguien 200 puntos más fuerte ≈ 0,24). **`sobre_esp`** = puntos obtenidos − esperado. Si es positivo, rindes *mejor* de lo que tu rating predice; si es negativo, peor. Es más justo que el % de victorias, porque no castiga jugar contra rivales más fuertes.

Cada tabla resumen tiene: `n` (partidas), `pct_puntos` (puntos promedio: 1 victoria, 0,5 tablas, 0 derrota) y `sobre_esp` (promedio de puntos sobre lo esperado).

| Objeto | Qué responde |
|---|---|
| `por_apertura` | Rendimiento por **familia de apertura** y color (p. ej. "Sicilian Defense" agrupa todas sus variantes). Solo aperturas con ≥15 partidas; ordenado de peor a mejor. Arriba están las que conviene estudiar o dejar de jugar. |
| `por_ritmo` | Rendimiento por ritmo: bullet, blitz, rapid, classical, correspondence. |
| `por_hora` | Rendimiento por franja horaria (hora de Chile): madrugada 0–5 h, mañana 6–11 h, tarde 12–17 h, noche 18–21 h, "tarde-noche" 22–23 h. |
| `como_pierdo` | De las derrotas, en cada ritmo, qué % fue por `mate`, `resign` (abandono), `outoftime` (tiempo), etc. Muchas derrotas por tiempo = problema de gestión del reloj. |
| `tilt` | Rendimiento en la partida **siguiente** a una victoria, tablas o derrota. Si después de `derrota` el `sobre_esp` cae claramente, hay tilt: conviene parar tras perder. |
| Gráfico | Barras de `sobre_esp` por apertura, separado por blancas/negras. Verde = rindes sobre lo esperado, rojo = bajo lo esperado; `n=` es el número de partidas. Se guarda en `salida/rendimiento_por_apertura.png`. |

### Cómo leer los números con cautela

- Con 15–30 partidas, diferencias de ±3–5 % pueden ser ruido. Fíjate en aperturas con `n` alto y diferencias grandes.
- `tilt` compara con la partida inmediatamente anterior aunque haya sido días antes, así que mide "después de perder" en general, no solo dentro de una misma sesión.
