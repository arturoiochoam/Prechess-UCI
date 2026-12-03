#!/usr/bin/env python3
"""
Interactive SEE, Evaluation Perspective, Options, and Protocol Suite for
Prechess UCI 0.9.9.17.40-FIX.
"""
import subprocess
import sys
import time
import chess


def spawn(exe):
    return subprocess.Popen(
        [exe],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )


def send(p, cmd):
    assert p.stdin is not None
    p.stdin.write(cmd + "\n")
    p.stdin.flush()


def read_until(p, pred, timeout=5.0):
    lines = []
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout:
        line = p.stdout.readline()
        if not line:
            break
        s = line.strip()
        if s:
            lines.append(s)
            if pred(s):
                return lines, True
    return lines, False


def parse_cp(lines):
    for ln in reversed(lines):
        toks = ln.split()
        if "score" in toks:
            idx = toks.index("score")
            if idx + 2 < len(toks) and toks[idx + 1] == "cp":
                return int(toks[idx + 2])
    return None


def main():
    exe = sys.argv[1] if len(sys.argv) > 1 else r"distribution\prechess-0.9.9.17.40-FIX-win64-universal.exe"
    print(f"Testing interactive SEE/Evaluation/UCI suite on: {exe}")

    p = spawn(exe)

    # 1. Version identity & 12 options
    send(p, "uci")
    lines, ok = read_until(p, lambda s: s == "uciok")
    assert ok, f"uciok missing: {lines}"
    assert "id name Prechess UCI 0.9.9.17.40-FIX" in lines, lines
    opts = [s for s in lines if s.startswith("option name ")]
    opt_names = [s.split(" type ")[0][len("option name "):].lower() for s in opts]
    assert len(opt_names) == 12 and len(set(opt_names)) == 12, opts
    print("PASS: exact 0.9.9.17.40-FIX identity and 12 options")

    # 2. Perspective sign & mate reporting verification
    send(p, "position fen 6k1/5ppp/8/8/8/8/8/4R1K1 w - - 0 1")
    send(p, "go depth 3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and lines[-1] == "bestmove e1e8" and any("score mate 1" in s for s in lines), lines

    send(p, "position fen 4r1k1/8/8/8/8/8/5PPP/6K1 b - - 0 1")
    send(p, "go depth 3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and lines[-1] == "bestmove e8e1" and any("score mate 1" in s for s in lines), lines

    # White up Queen positive score, Black up Queen (from Black POV) positive score
    send(p, "position fen rnb1kbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
    send(p, "go depth 2")
    lines_w, ok_w = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok_w and (parse_cp(lines_w) or 0) >= 500, lines_w

    send(p, "position fen rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNB1KBNR b KQkq - 0 1")
    send(p, "go depth 2")
    lines_b, ok_b = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok_b and (parse_cp(lines_b) or 0) >= 500, lines_b
    print("PASS: mate-in-1 and side-to-move score perspective parity")

    # 3. Wrong-rook-pawn stalemate & legal theoretical draw handling
    send(p, "position fen 8/8/8/8/8/k7/p7/K7 w - - 0 1")
    send(p, "go depth 2")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and lines[-1] == "bestmove 0000", lines

    draw_fen = "8/8/8/8/8/1k6/p7/1K6 w - - 0 1"
    send(p, f"position fen {draw_fen}")
    send(p, "go depth 2")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and chess.Move.from_uci(lines[-1].split()[1]) in chess.Board(draw_fen).legal_moves, lines
    print("PASS: wrong-rook-pawn stalemate and live legal draw handling")

    # 4. Option edge safety (14-char setoption name) + Startpos & Kiwipete Perft integrity
    send(p, "setoption name")
    send(p, "setoption name Hash value 64")
    send(p, "position startpos")
    send(p, "go perft 4")
    lines, ok = read_until(p, lambda s: s.startswith("perft 4 "), timeout=5.0)
    assert ok and lines[-1] == "perft 4 197281", lines

    send(p, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p, "go perft 3")
    lines, ok = read_until(p, lambda s: s.startswith("perft 3 "), timeout=5.0)
    assert ok and lines[-1] == "perft 3 97862", lines
    print("PASS: Startpos D4=197281, Kiwipete D3=97862, and 14-char setoption guard")

    # 5. F1 blitz + F2 trap veto preservation
    send(p, "position fen r1bq1rk1/pp1np1bp/2p1P1p1/6B1/2P3n1/2N2N2/PP4PP/R2QKB1R b KQ - 0 13")
    send(p, "isready")
    read_until(p, lambda s: s == "readyok")
    send(p, "go wtime 2000 btime 2000 winc 50 binc 50")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    if "debug" in exe.lower():
        assert ok and any(s.startswith("info depth ") for s in lines), lines
    else:
        assert ok and any(s.startswith("info depth 1 ") for s in lines), lines

    send(p, "ucinewgame")
    send(p, "position fen 8/7b/3BNbk1/1P1P2Pp/q5r1/1Q6/5K2/1R6 b - - 10 66")
    send(p, "isready")
    read_until(p, lambda s: s == "readyok")
    send(p, "go movetime 1500")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=4.0)
    assert ok and lines[-1].split()[1] == "a4e4", lines

    send(p, "ucinewgame")
    send(p, "position fen 1r6/5k2/1q6/Q5R1/1p1p2pP/3bnBK1/7B/8 w - - 10 66")
    send(p, "isready")
    read_until(p, lambda s: s == "readyok")
    send(p, "go movetime 1500")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=4.0)
    assert ok and lines[-1].split()[1] == "a5e5", lines

    send(p, "quit")
    assert p.wait(timeout=3.0) == 0
    print("TEST_UCI_PROTOCOL_V0991740: ALL PASS")


if __name__ == "__main__":
    main()
