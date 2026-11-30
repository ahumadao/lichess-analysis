# Análisis de partidas propias en Lichess
# Requiere: install.packages(c("tidyverse", "httr2", "jsonlite"))
#
# Uso:
#   1. Cambia `usuario` abajo por tu nombre de usuario de Lichess.
#   2. (Opcional) Define la variable de entorno LICHESS_TOKEN con un token
#      personal (lichess.org/account/oauth/token, sin permisos especiales)
#      para descargar más rápido.
#   3. Ejecuta:  Rscript analisis_lichess.R   (o source() desde RStudio)

library(tidyverse)
library(httr2)
library(jsonlite)
library(lubridate)

usuario <- "ahumada-oliva"   # <- cambia esto para analizar otra cuenta

max_partidas <- 3000
refrescar    <- FALSE     # TRUE = volver a descargar aunque exista caché
zona_horaria <- "America/Santiago"
min_partidas_apertura <- 5   # mínimo de partidas por apertura y color para incluirla

if (!nzchar(usuario)) {
  stop("Define `usuario` al inicio del script con un nombre de usuario de Lichess.")
}

dir.create("datos",  showWarnings = FALSE)
dir.create("salida", showWarnings = FALSE)
archivo_cache <- file.path("datos", paste0("partidas_", str_to_lower(usuario), ".rds"))

# 1. Descarga ----------------------------------------------------------------
# Sin token: ~20 partidas/seg. Con token personal va más rápido (y aún más
# si el token es del mismo usuario cuyas partidas se descargan).
# 3000 partidas sin jugadas son unos pocos MB: cabe sin problema en memoria,
# así que req_perform() (que espera a que termine el stream ndjson) basta.
# Se guarda en caché para no volver a descargar en cada ejecución.

descargar_partidas <- function(usuario, max_partidas) {
  req <- request("https://lichess.org/api/games/user") %>%
    req_url_path_append(usuario) %>%
    req_url_query(
      max     = max_partidas,
      rated   = "true",
      opening = "true",
      moves   = "false"
    ) %>%
    req_headers(Accept = "application/x-ndjson") %>%
    req_user_agent("lichess-analysis (R script personal)") %>%
    # Lichess pide esperar 60 s tras un 429 (rate limit)
    req_retry(
      max_tries    = 3,
      is_transient = function(resp) resp_status(resp) == 429,
      after        = function(resp) 60
    ) %>%
    req_timeout(900)

  token <- Sys.getenv("LICHESS_TOKEN")
  if (nzchar(token)) req <- req_auth_bearer_token(req, token)

  message("Descargando hasta ", max_partidas, " partidas de ", usuario,
          if (nzchar(token)) " (con token)" else " (sin token, puede tardar unos minutos)", "...")

  req %>%
    req_perform() %>%
    resp_body_string() %>%
    str_split("\n") %>%
    pluck(1) %>%
    discard(~ .x == "") %>%
    map(~ fromJSON(.x, simplifyVector = FALSE))
}

if (!refrescar && file.exists(archivo_cache)) {
  message("Usando caché: ", archivo_cache, " (pon refrescar <- TRUE para volver a descargar)")
  partidas_raw <- read_rds(archivo_cache)
} else {
  partidas_raw <- descargar_partidas(usuario, max_partidas)
  write_rds(partidas_raw, archivo_cache)
}

if (length(partidas_raw) == 0) {
  stop("No se encontraron partidas rated para '", usuario, "'.")
}
message(length(partidas_raw), " partidas descargadas.")

# 2. Tabla ordenada ------------------------------------------------------------
# pluck(..., .default = X) devuelve X si cualquier nivel de la ruta no existe
# (p. ej. un rival sin objeto `user`), así que no falla con cuentas cerradas,
# anónimas o la IA.

partidas <- partidas_raw %>%
  map(~ tibble(
    id          = pluck(.x, "id"),
    variante    = pluck(.x, "variant", .default = NA_character_),
    ritmo       = pluck(.x, "speed", .default = NA_character_),
    fecha       = pluck(.x, "createdAt", .default = NA_real_),
    estado      = pluck(.x, "status", .default = NA_character_),
    ganador     = pluck(.x, "winner", .default = "empate"),
    blancas     = pluck(.x, "players", "white", "user", "name", .default = NA_character_),
    negras      = pluck(.x, "players", "black", "user", "name", .default = NA_character_),
    elo_blancas = pluck(.x, "players", "white", "rating", .default = NA_integer_),
    elo_negras  = pluck(.x, "players", "black", "rating", .default = NA_integer_),
    eco         = pluck(.x, "opening", "eco", .default = NA_character_),
    apertura    = pluck(.x, "opening", "name", .default = NA_character_)
  )) %>%
  list_rbind() %>%
  # Solo ajedrez estándar: las variantes (Chess960, Crazyhouse...) tienen su
  # propio ELO y no tienen aperturas comparables.
  filter(variante == "standard") %>%
  mutate(
    fecha     = as_datetime(fecha / 1000, tz = zona_horaria),
    # Se identifica el color mirando ambos lados: si el rival no tiene nombre
    # (NA), comparar solo `blancas` dejaba `color` en NA y se perdía la partida.
    color     = case_when(
      str_to_lower(blancas) == str_to_lower(usuario) ~ "white",
      str_to_lower(negras)  == str_to_lower(usuario) ~ "black",
      TRUE                                           ~ NA_character_
    ),
    mi_elo    = if_else(color == "white", elo_blancas, elo_negras),
    elo_rival = if_else(color == "white", elo_negras, elo_blancas),
    resultado = case_when(
      ganador == "empate" ~ "empate",
      ganador == color    ~ "victoria",
      TRUE                ~ "derrota"
    ),
    puntos    = case_when(resultado == "victoria" ~ 1, resultado == "empate" ~ 0.5, TRUE ~ 0),
    esperado  = 1 / (1 + 10^((elo_rival - mi_elo) / 400)),
    sobre_esp = puntos - esperado,
    # "Sicilian Defense: Najdorf Variation" -> "Sicilian Defense"
    familia   = str_remove(apertura, ":.*$"),
    hora      = hour(fecha)
  ) %>%
  filter(!is.na(color), !is.na(mi_elo), !is.na(elo_rival))

message(nrow(partidas), " partidas válidas para el análisis.")

# 3. Análisis ----------------------------------------------------------------

resumir <- . %>%
  summarise(
    n          = n(),
    pct_puntos = mean(puntos),
    sobre_esp  = mean(sobre_esp),
    .groups    = "drop"
  )

por_apertura <- partidas %>%
  filter(!is.na(familia)) %>%
  group_by(color, familia) %>%
  resumir() %>%
  filter(n >= min_partidas_apertura) %>%
  arrange(sobre_esp)

por_ritmo <- partidas %>%
  group_by(ritmo) %>%
  resumir()

por_hora <- partidas %>%
  mutate(franja = cut(hora, breaks = c(-1, 5, 11, 17, 21, 23),
                      labels = c("madrugada", "mañana", "tarde", "noche", "tarde-noche"))) %>%
  group_by(franja) %>%
  resumir()

como_pierdo <- partidas %>%
  filter(resultado == "derrota") %>%
  count(ritmo, estado) %>%
  group_by(ritmo) %>%
  mutate(pct = n / sum(n)) %>%
  ungroup() %>%
  arrange(ritmo, desc(pct))

tilt <- partidas %>%
  arrange(fecha) %>%
  mutate(anterior = lag(resultado)) %>%
  filter(!is.na(anterior)) %>%
  group_by(anterior) %>%
  resumir()

# print() explícito para que se vean también con source()
print(por_apertura, n = 30)
print(por_ritmo)
print(por_hora)
print(como_pierdo, n = 30)
print(tilt)

# 4. Gráfico ----------------------------------------------------------------
# Se ordena dentro de cada panel (color) por separado: con un solo
# fct_reorder global, una apertura jugada con ambos colores quedaba con un
# único orden compartido y las barras no salían ordenadas en cada panel.

if (nrow(por_apertura) == 0) {
  message("Ninguna apertura tiene al menos ", min_partidas_apertura,
          " partidas con un mismo color: no se genera el gráfico. ",
          "Baja `min_partidas_apertura` o descarga más partidas.")
} else {
  grafico <- por_apertura %>%
    mutate(eje = fct_reorder(paste(familia, color, sep = "___"), sobre_esp)) %>%
    ggplot(aes(x = sobre_esp, y = eje, fill = sobre_esp > 0)) +
    geom_col() +
    geom_text(aes(label = paste0("n=", n),
                  hjust = if_else(sobre_esp > 0, -0.1, 1.1)),
              size = 3) +
    facet_wrap(~ color, scales = "free_y") +
    scale_y_discrete(labels = ~ str_remove(.x, "___.*$")) +
    scale_fill_manual(values = c(`TRUE` = "#2a9d8f", `FALSE` = "#e76f51"), guide = "none") +
    scale_x_continuous(labels = scales::percent, expand = expansion(mult = 0.2)) +
    labs(
      x = "Puntos sobre lo esperado por ELO",
      y = NULL,
      title = paste0("Rendimiento por apertura (mín. ", min_partidas_apertura, " partidas)")
    ) +
    theme_minimal()

  print(grafico)
  ggsave(file.path("salida", "rendimiento_por_apertura.png"), grafico,
         width = 11, height = 7, dpi = 150, bg = "white")
  message("Gráfico guardado en salida/rendimiento_por_apertura.png")
}
