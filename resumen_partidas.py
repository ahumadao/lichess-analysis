"""Escribe una línea compacta por partida de un PGN: encabezado y, por jugada,
la jugada (con ?!, ? o ??), el reloj tras la jugada y la evaluación del motor.

Uso:  python resumen_partidas.py <pgn_entrada>

Sirve para revisar las últimas partidas en los avisos de GitHub Actions.
Formato de cada jugada:  12... Qd5?? (3:58 -4.2 mejor Nf6)
"""
import re
import sys

import chess.pgn

SIGNO = {1: "!", 2: "?", 3: "!!", 4: "??", 5: "!?", 6: "?!"}


def texto(nodo):
    if hasattr(nodo, "comments"):
        return " ".join(nodo.comments)
    return nodo.comment or ""


def reloj(seg):
    if seg is None:
        return ""
    seg = int(round(seg))
    return f"{seg // 60}:{seg % 60:02d}"


def evaluacion(nodo):
    ev = nodo.eval()
    if ev is None:
        return ""
    ev = ev.white()
    if ev.is_mate():
        return f"#{ev.mate()}"
    return f"{ev.score() / 100:+.1f}"


def main():
    with open(sys.argv[1], encoding="utf-8") as pgn:
        while True:
            partida = chess.pgn.read_game(pgn)
            if partida is None:
                break
            h = partida.headers
            cab = (f"{h.get('Site', '').rstrip('/').split('/')[-1]} {h.get('UTCDate', h.get('Date', ''))} "
                   f"{h.get('White')}({h.get('WhiteElo')}) vs {h.get('Black')}({h.get('BlackElo')}) "
                   f"{h.get('Result')} {h.get('TimeControl')} {h.get('Termination', '')} | "
                   f"{h.get('ECO', '')} {h.get('Opening', '')} ||")
            jugadas = []
            for ply, nodo in enumerate(partida.mainline(), start=1):
                num = f"{(ply + 1) // 2}." if ply % 2 == 1 else f"{ply // 2}..."
                san = nodo.san() + "".join(SIGNO.get(n, "") for n in sorted(nodo.nags))
                extra = " ".join(x for x in (reloj(nodo.clock()), evaluacion(nodo)) if x)
                m = re.search(r"(\S+) was best|Mejor era (\S+?)\.?(?:\s|$)", texto(nodo))
                if m and nodo.nags:
                    extra += f" mejor {m.group(1) or m.group(2)}"
                jugadas.append(f"{num} {san}" + (f" ({extra})" if extra else ""))
            print(cab, " ".join(jugadas))


if __name__ == "__main__":
    main()
