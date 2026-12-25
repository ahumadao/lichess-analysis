"""Anota con el análisis de Stockfish (motor.py) las partidas de un PGN que no
traen el análisis de Lichess.

Uso:  python anotar.py <pgn_entrada> <csv_motor> <pgn_salida> [profundidad]

- Si una partida ya trae evaluaciones de Lichess ([%eval ...]), se copia igual.
- Si no, y el CSV de motor.py tiene sus jugadas, a cada jugada se le agrega la
  evaluación ([%eval ...]) y, a las imprecisiones y errores, el signo ?!, ? o ??
  con la mejor jugada según el motor. Los relojes ([%clk ...]) se mantienen.
- Si no hay análisis de ninguno de los dos, la partida se copia igual.
"""
import csv
import sys

import chess
import chess.engine
import chess.pgn

NAG = {"Inaccuracy": chess.pgn.NAG_DUBIOUS_MOVE,
       "Mistake": chess.pgn.NAG_MISTAKE,
       "Blunder": chess.pgn.NAG_BLUNDER}
NOMBRE = {"Inaccuracy": "Imprecisión", "Mistake": "Error", "Blunder": "Error grave"}


def comentarios(nodo):
    """Lista de comentarios del nodo (python-chess 2.x usa una lista; 1.x, un texto)."""
    if hasattr(nodo, "comments"):
        return list(nodo.comments)
    return [nodo.comment] if nodo.comment else []


def fijar_comentarios(nodo, textos):
    texto = " ".join(t.strip() for t in textos if t and t.strip())
    if hasattr(nodo, "comments"):
        nodo.comments = [texto] if texto else []
    else:
        nodo.comment = texto


def id_partida(partida):
    return partida.headers.get("GameId") or \
        partida.headers.get("Site", "").rstrip("/").split("/")[-1]


def tiene_eval_lichess(partida):
    return any("%eval" in c for nodo in partida.mainline() for c in comentarios(nodo))


def leer_motor(ruta):
    filas = {}
    try:
        with open(ruta, newline="", encoding="utf-8") as f:
            for fila in csv.DictReader(f):
                filas.setdefault(fila["id"], {})[int(fila["ply"])] = fila
    except FileNotFoundError:
        pass
    return filas


def anotar(partida, filas, profundidad):
    for ply, nodo in enumerate(partida.mainline(), start=1):
        fila = filas.get(ply)
        if fila is None:
            continue
        textos = [c for c in comentarios(nodo) if "%eval" not in c]
        mate = fila.get("mate") or ""
        if mate not in ("", "0"):
            score = chess.engine.Mate(int(mate))
        elif mate == "" and fila.get("ev"):
            score = chess.engine.Cp(int(float(fila["ev"])))
        else:
            score = None                        # mate en el tablero: no hay evaluación
        juicio = fila.get("juicio") or ""
        if juicio in NAG:
            nodo.nags.add(NAG[juicio])
            mejor = fila.get("mejor") or ""
            textos.append(NOMBRE[juicio] + (f". Mejor era {mejor}." if mejor else "."))
        fijar_comentarios(nodo, textos)
        if score is not None:
            nodo.set_eval(chess.engine.PovScore(score, chess.WHITE), depth=profundidad)
            # set_eval agrega un comentario aparte: se juntan en uno solo
            fijar_comentarios(nodo, comentarios(nodo))
    partida.headers["Annotator"] = f"Stockfish (profundidad {profundidad}, motor.py)"


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    pgn_entrada, csv_motor, pgn_salida = sys.argv[1:4]
    profundidad = int(sys.argv[4]) if len(sys.argv) > 4 else 12
    motor = leer_motor(csv_motor)
    salida = []
    with open(pgn_entrada, encoding="utf-8") as pgn:
        while True:
            partida = chess.pgn.read_game(pgn)
            if partida is None:
                break
            filas = motor.get(id_partida(partida))
            if filas and not tiene_eval_lichess(partida):
                anotar(partida, filas, profundidad)
            exportar = chess.pgn.StringExporter(headers=True, variations=True, comments=True)
            salida.append(partida.accept(exportar))
    with open(pgn_salida, "w", encoding="utf-8") as f:
        f.write("\n\n".join(salida) + "\n")


if __name__ == "__main__":
    main()
