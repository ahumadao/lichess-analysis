"""Dibuja tableros SVG a partir de secuencias de jugadas (SAN).

Uso:  python tablero.py <entrada.tsv> <salida.json> [tamaño_px]

Cada línea de la entrada es:  jugadas<TAB>orientacion
  jugadas      jugadas en SAN separadas por espacio, p. ej. "e4 e5 Nf3 Nc6"
  orientacion  "white" o "black" (desde qué lado se ve el tablero)

Escribe un JSON con una lista de SVG (texto), en el mismo orden. La última
jugada queda marcada. Si una secuencia no es legal, devuelve "" en su lugar.
"""
import json
import sys

import chess
import chess.svg

COLORES = {
    "square light": "#f0d9b5",
    "square dark": "#b58863",
    "square light lastmove": "#cdd26a",
    "square dark lastmove": "#aaa23a",
}


def dibujar(jugadas, orientacion, tam):
    tablero = chess.Board()
    ultima = None
    try:
        for san in jugadas.split():
            ultima = tablero.push_san(san)
    except ValueError:
        return ""
    return chess.svg.board(
        tablero,
        orientation=chess.BLACK if orientacion == "black" else chess.WHITE,
        lastmove=ultima,
        size=tam,
        coordinates=True,
        colors=COLORES,
    )


def main():
    entrada, salida = sys.argv[1], sys.argv[2]
    tam = int(sys.argv[3]) if len(sys.argv) > 3 else 220
    svgs = []
    with open(entrada, encoding="utf-8") as f:
        for linea in f:
            linea = linea.rstrip("\n")
            if not linea:
                continue
            jugadas, _, orientacion = linea.partition("\t")
            svgs.append(dibujar(jugadas, orientacion or "white", tam))
    with open(salida, "w", encoding="utf-8") as f:
        json.dump(svgs, f)


if __name__ == "__main__":
    main()
