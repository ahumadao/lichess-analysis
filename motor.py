"""Analiza con Stockfish las partidas de un PGN y clasifica cada error.

Uso:  python motor.py <pgn_entrada> <csv_salida> [max_partidas_nuevas] [profundidad]

Guarda una fila por media jugada en el CSV. Las partidas ya analizadas (las que
ya están en el CSV) se saltan, así que se puede ejecutar cada vez sin repetir
trabajo. Necesita `pip install chess` y Stockfish: en el PATH o en la variable
de entorno STOCKFISH_PATH.

Columnas:
  id, ply      partida y número de media jugada (1 = primera jugada de blancas)
  ev           evaluación tras la jugada, en centipeones desde las blancas
               (mate = ±1000, igual que en el informe)
  mate         jugadas hasta el mate tras la jugada (desde las blancas), o vacío
  juicio       Inaccuracy / Mistake / Blunder según la caída de probabilidad
               de ganar, con los mismos umbrales que usa Lichess
  mejor        la mejor jugada según el motor (SAN), si no era la jugada hecha
  motivo       tipo de error, solo para errores y errores graves:
                 mate_no_visto  tenías mate forzado y no lo jugaste
                 cae_en_mate    tras tu jugada el rival tiene mate forzado
                 pieza_colgada  la mejor respuesta del rival gana una pieza
                 pieza_gratis   la mejor jugada era capturar una pieza
                 otro           cualquier otro error (posicional, táctica, etc.)
"""
import csv
import math
import os
import shutil
import sys

import chess
import chess.engine
import chess.pgn

VALOR = {chess.PAWN: 1, chess.KNIGHT: 3, chess.BISHOP: 3, chess.ROOK: 5, chess.QUEEN: 9}
COLUMNAS = ["id", "ply", "ev", "mate", "juicio", "mejor", "motivo"]


def prob_ganar(cp):
    """Lo que Lichess llama 'winning chances', entre -1 y 1."""
    return 2 / (1 + math.exp(-0.00368208 * cp)) - 1


def centipeones(score):
    """Score desde las blancas -> centipeones acotados (mate = ±1000)."""
    mate = score.mate()
    if mate is not None:
        return 1000 if mate > 0 else -1000
    return max(-1000, min(1000, score.score()))


def captura_pieza(board, move):
    """True si la jugada captura un caballo, alfil, torre o dama."""
    if move is None or not board.is_capture(move):
        return False
    pieza = board.piece_at(move.to_square)
    return pieza is not None and VALOR.get(pieza.piece_type, 0) >= 3


def juicio(caida):
    if caida >= 0.3:
        return "Blunder"
    if caida >= 0.2:
        return "Mistake"
    if caida >= 0.1:
        return "Inaccuracy"
    return ""


def analizar(partida, motor, limite):
    board = partida.board()
    jugadas = list(partida.mainline_moves())
    # Una evaluación por posición: la inicial y la que queda tras cada jugada.
    infos = []
    for i in range(len(jugadas) + 1):
        if board.is_game_over():
            infos.append({"score": None, "pv": []})
        else:
            info = motor.analyse(board, limite)
            infos.append({"score": info["score"].white(), "pv": info.get("pv", [])})
        if i < len(jugadas):
            board.push(jugadas[i])

    filas = []
    board = partida.board()
    for i, jugada in enumerate(jugadas):
        mueve_blancas = board.turn == chess.WHITE
        signo = 1 if mueve_blancas else -1
        antes, despues = infos[i], infos[i + 1]
        mejor = antes["pv"][0] if antes["pv"] else None
        mejor_san = board.san(mejor) if mejor is not None and mejor != jugada else ""
        jugada_cap_mejor = captura_pieza(board, mejor)
        mate_antes = antes["score"].mate() if antes["score"] else None

        board.push(jugada)

        if despues["score"] is None:            # la partida terminó con esta jugada
            if board.is_checkmate():
                ev_despues, mate_despues = 1000 * signo, 0
            else:
                ev_despues, mate_despues = 0, None
        else:
            ev_despues = centipeones(despues["score"])
            mate_despues = despues["score"].mate()

        j, motivo = "", ""
        if antes["score"] is not None:
            caida = signo * (prob_ganar(centipeones(antes["score"])) - prob_ganar(ev_despues))
            j = juicio(caida)
            if j in ("Mistake", "Blunder"):
                respuesta = despues["pv"][0] if despues["pv"] else None
                tenia_mate = mate_antes is not None and mate_antes * signo > 0
                sigue_mate = mate_despues is not None and mate_despues * signo > 0
                recibe_mate = mate_despues is not None and mate_despues * signo < 0
                if tenia_mate and not sigue_mate:
                    motivo = "mate_no_visto"
                elif recibe_mate:
                    motivo = "cae_en_mate"
                elif captura_pieza(board, respuesta):
                    motivo = "pieza_colgada"
                elif jugada_cap_mejor:
                    motivo = "pieza_gratis"
                else:
                    motivo = "otro"

        filas.append({
            "ply": i + 1,
            "ev": ev_despues,
            "mate": "" if mate_despues is None else mate_despues,
            "juicio": j,
            "mejor": mejor_san if j else "",
            "motivo": motivo,
        })
    return filas


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    pgn_entrada, csv_salida = sys.argv[1], sys.argv[2]
    max_nuevas = int(sys.argv[3]) if len(sys.argv) > 3 else 300
    profundidad = int(sys.argv[4]) if len(sys.argv) > 4 else 12

    ruta_motor = os.environ.get("STOCKFISH_PATH") or shutil.which("stockfish")
    if not ruta_motor:
        sys.exit("No se encontró Stockfish (instálalo o define STOCKFISH_PATH).")

    hechas = set()
    if os.path.exists(csv_salida):
        with open(csv_salida, newline="", encoding="utf-8") as f:
            hechas = {fila["id"] for fila in csv.DictReader(f)}

    nuevo = not os.path.exists(csv_salida)
    analizadas = 0
    with chess.engine.SimpleEngine.popen_uci(ruta_motor) as motor, \
            open(pgn_entrada, encoding="utf-8") as pgn, \
            open(csv_salida, "a", newline="", encoding="utf-8") as salida:
        motor.configure({"Threads": max(1, (os.cpu_count() or 2)), "Hash": 128})
        limite = chess.engine.Limit(depth=profundidad)
        escritor = csv.DictWriter(salida, fieldnames=COLUMNAS)
        if nuevo:
            escritor.writeheader()
        while analizadas < max_nuevas:
            partida = chess.pgn.read_game(pgn)
            if partida is None:
                break
            id_partida = partida.headers.get("GameId") or \
                partida.headers.get("Site", "").rstrip("/").split("/")[-1]
            if not id_partida or id_partida in hechas:
                continue
            if partida.headers.get("Variant", "Standard") != "Standard":
                continue
            for fila in analizar(partida, motor, limite):
                escritor.writerow({"id": id_partida, **fila})
            salida.flush()
            hechas.add(id_partida)
            analizadas += 1
            print(f"\r{analizadas} partidas analizadas", end="", file=sys.stderr)
    print(f"\nListo: {analizadas} partidas nuevas.", file=sys.stderr)


if __name__ == "__main__":
    main()
