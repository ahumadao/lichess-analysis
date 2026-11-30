# Partidas contra un rival en particular
# Requiere: install.packages(c("tidyverse", "httr2", "jsonlite"))
#
# Uso:
#   Rscript vs_rival.R nombre-del-rival
#   (o cambia `rival` abajo y haz source("vs_rival.R") desde RStudio)
#
# Descarga TODAS las partidas entre `usuario` y `rival` (rated y casuales,
# cualquier ritmo y variante) con todo lo que entrega la API de Lichess:
# jugadas, relojes, evaluaciones del motor, precisión, apertura, fases de la
# partida y anotaciones ("Blunder", "Mistake"...). Guarda:
#   salida/vs_<rival>.pgn       -> para abrir en Lichess Study, ChessBase, SCID, etc.
#   datos/vs_<rival>.rds        -> la respuesta JSON completa (caché)
#   salida/vs_<rival>.csv       -> tabla resumen, una fila por partida

library(tidyverse)
library(httr2)
library(jsonlite)
library(lubridate)

usuario      <- "ahumada-oliva"
rival        <- "NINA_2025"                 # <- o pásalo como argumento en la línea de comandos
refrescar    <- TRUE               # FALSE = usar la caché si existe
zona_horaria <- "America/Santiago"

args <- commandArgs(trailingOnly = TRUE)
if (length(args) >= 1) rival <- args[1]
if (!nzchar(rival)) {
  stop("Indica el rival: Rscript vs_rival.R nombre-del-rival (o define `rival` en el script).")
}

dir.create("datos",  showWarnings = FALSE)
dir.create("salida", showWarnings = FALSE)
base        <- paste0("vs_", str_to_lower(rival))
archivo_rds <- file.path("datos",  paste0(base, ".rds"))
archivo_pgn <- file.path("salida", paste0(base, ".pgn"))
archivo_csv <- file.path("salida", paste0(base, ".csv"))

# 1. Descarga ----------------------------------------------------------------
# Se pide ndjson con pgnInJson = true: así una sola descarga trae los datos
# estructurados (para el análisis) y el PGN completo de cada partida.

descargar_vs <- function(usuario, rival) {
  req <- request("https://lichess.org/api/games/user") %>%
    req_url_path_append(usuario) %>%
    req_url_query(
      vs        = rival,
      moves     = "true",
      pgnInJson = "true",
      tags      = "true",
      clocks    = "true",   # tiempo restante en cada jugada  [%clk]
      evals     = "true",   # evaluación del motor            [%eval] (si la partida fue analizada)
      accuracy  = "true",   # precisión por jugador
      opening   = "true",
      division  = "true",   # dónde empieza el medio juego y el final
      literate  = "true",   # comentarios tipo "Blunder. Best move was..."
      lastFen   = "true"
    ) %>%
    req_headers(Accept = "application/x-ndjson") %>%
    req_user_agent("lichess-analysis (R script personal)") %>%
    req_retry(
      max_tries    = 3,
      is_transient = function(resp) resp_status(resp) == 429,
      after        = function(resp) 60
    ) %>%
    req_timeout(900)

  token <- Sys.getenv("LICHESS_TOKEN")
  if (nzchar(token)) req <- req_auth_bearer_token(req, token)

  message("Descargando partidas de ", usuario, " vs ", rival, "...")

  req %>%
    req_perform() %>%
    resp_body_string() %>%
    str_split("\n") %>%
    pluck(1) %>%
    discard(~ .x == "") %>%
    map(~ fromJSON(.x, simplifyVector = FALSE))
}

if (!refrescar && file.exists(archivo_rds)) {
  message("Usando caché: ", archivo_rds)
  partidas_raw <- read_rds(archivo_rds)
} else {
  partidas_raw <- descargar_vs(usuario, rival)
  write_rds(partidas_raw, archivo_rds)
}

if (length(partidas_raw) == 0) {
  stop("No hay partidas entre '", usuario, "' y '", rival, "' (revisa el nombre del rival).")
}
message(length(partidas_raw), " partidas encontradas.")

# 2. PGN ----------------------------------------------------------------------

pgns <- map_chr(partidas_raw, ~ pluck(.x, "pgn", .default = "")) %>% str_trim()
write_lines(paste0(pgns[nzchar(pgns)], "\n"), archivo_pgn)
message("PGN guardado en ", archivo_pgn)

# 3. Tabla ----------------------------------------------------------------------

lado <- function(g, color, ...) pluck(g, "players", color, ..., .default = NA)

partidas <- partidas_raw %>%
  map(~ tibble(
    id             = .x$id,
    fecha          = as_datetime(pluck(.x, "createdAt", .default = NA_real_) / 1000, tz = zona_horaria),
    rated          = pluck(.x, "rated", .default = NA),
    variante       = pluck(.x, "variant", .default = NA_character_),
    ritmo          = pluck(.x, "speed", .default = NA_character_),
    estado         = pluck(.x, "status", .default = NA_character_),
    ganador        = pluck(.x, "winner", .default = "empate"),
    blancas        = lado(.x, "white", "user", "name"),
    negras         = lado(.x, "black", "user", "name"),
    elo_blancas    = lado(.x, "white", "rating"),
    elo_negras     = lado(.x, "black", "rating"),
    prec_blancas   = lado(.x, "white", "analysis", "accuracy"),
    prec_negras    = lado(.x, "black", "analysis", "accuracy"),
    blunders_bl    = lado(.x, "white", "analysis", "blunder"),
    blunders_ne    = lado(.x, "black", "analysis", "blunder"),
    eco            = pluck(.x, "opening", "eco", .default = NA_character_),
    apertura       = pluck(.x, "opening", "name", .default = NA_character_),
    n_jugadas      = ceiling(length(str_split_1(pluck(.x, "moves", .default = ""), " ")) / 2)
  )) %>%
  list_rbind() %>%
  mutate(
    color     = if_else(str_to_lower(blancas) == str_to_lower(usuario), "white", "black"),
    resultado = case_when(
      ganador == "empate" ~ "empate",
      ganador == color    ~ "victoria",
      TRUE                ~ "derrota"
    ),
    puntos        = case_when(resultado == "victoria" ~ 1, resultado == "empate" ~ 0.5, TRUE ~ 0),
    mi_precision  = if_else(color == "white", prec_blancas, prec_negras),
    su_precision  = if_else(color == "white", prec_negras,  prec_blancas),
    mis_blunders  = if_else(color == "white", blunders_bl, blunders_ne),
    sus_blunders  = if_else(color == "white", blunders_ne, blunders_bl),
    familia       = str_remove(apertura, ":.*$"),
    url           = paste0("https://lichess.org/", id, if_else(color == "black", "/black", ""))
  ) %>%
  select(fecha, rated, variante, ritmo, color, resultado, puntos, estado,
         elo_blancas, elo_negras, apertura, familia, eco, n_jugadas,
         mi_precision, su_precision, mis_blunders, sus_blunders, url) %>%
  arrange(desc(fecha))

write_csv(partidas, archivo_csv)
message("Tabla guardada en ", archivo_csv)

# 4. Resumen ------------------------------------------------------------------

marcador <- partidas %>%
  summarise(n = n(),
            victorias = sum(resultado == "victoria"),
            empates   = sum(resultado == "empate"),
            derrotas  = sum(resultado == "derrota"),
            pct_puntos = mean(puntos))

por_ritmo_color <- partidas %>%
  group_by(ritmo, color) %>%
  summarise(n = n(), pct_puntos = mean(puntos), .groups = "drop")

por_apertura <- partidas %>%
  group_by(color, familia) %>%
  summarise(n = n(), pct_puntos = mean(puntos), .groups = "drop") %>%
  arrange(desc(n))

como_termina <- partidas %>% count(resultado, estado, sort = TRUE)

precision <- partidas %>%
  filter(!is.na(mi_precision)) %>%
  summarise(n_analizadas = n(),
            mi_precision = mean(mi_precision), su_precision = mean(su_precision),
            mis_blunders = mean(mis_blunders), sus_blunders = mean(sus_blunders))

cat("\n== ", usuario, " vs ", rival, " ==\n", sep = "")
print(marcador)
print(por_ritmo_color)
print(por_apertura, n = 30)
print(como_termina)
if (precision$n_analizadas > 0) print(precision) else
  message("Ninguna partida tiene análisis del motor: pídelo en Lichess para ver precisión y errores.")
print(partidas %>% select(fecha, ritmo, color, resultado, apertura, url), n = 20)
