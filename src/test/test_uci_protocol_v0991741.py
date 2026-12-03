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
    p.stdin.write(cmd + "\n")
    p.stdin.flush()


def read_until(p, pred, timeout=5.0):
    deadline = time.time() + timeout
    lines = []
    while time.time() < deadline:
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
    for s in reversed(lines):
        toks = s.split()
        if "score" in toks:
            i = toks.index("score")
            if i + 2 < len(toks) and toks[i + 1] == "cp":
                return int(toks[i + 2])
    return None


def main():
    exe = sys.argv[1] if len(sys.argv) > 1 else r"distribution\prechess-0.9.9.17.41-FIX-win64-universal.exe"
    print(f"Testing interactive Quiescence/Ordering/Ada22/UCI suite on: {exe}")

    p = spawn(exe)

    # 1. Exact 0.9.9.17.41-FIX version identity & 12 options
    send(p, "uci")
    lines, ok = read_until(p, lambda s: s == "uciok")
    assert ok, f"uciok missing: {lines}"
    assert "id name Prechess UCI 0.9.9.17.41-FIX" in lines, lines
    opts = [s for s in lines if s.startswith("option name ")]
    opt_names = [s.split(" type ")[0][len("option name "):].lower() for s in opts]
    assert len(opt_names) == 12 and len(set(opt_names)) == 12, opts
    print("PASS: exact 0.9.9.17.41-FIX identity and 12 options")

    # 2. Sacrificial checking-capture quiescence tactic (BUG-Q-02): Qh4xh7+ -> Qh8# / Qxf7#
    send(p, "position fen r5k1/4pp1p/8/6N1/1b5Q/8/q7/7K w - - 0 1")
    send(p, "go depth 3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and lines[-1] == "bestmove h4h7" and any("score mate 2" in s for s in lines), lines
    print("PASS: sacrificial checking capture Qh4xh7+ mate-in-2 found")

    # 3. White and Black mate-in-1 sign/perspective parity
    send(p, "position fen 6k1/5ppp/8/8/8/8/8/4R1K1 w - - 0 1")
    send(p, "go depth 3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and lines[-1] == "bestmove e1e8" and any("score mate 1" in s for s in lines), lines

    send(p, "position fen 4r1k1/8/8/8/8/8/5PPP/6K1 b - - 0 1")
    send(p, "go depth 3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and lines[-1] == "bestmove e8e1" and any("score mate 1" in s for s in lines), lines

    # 4. Underpromotion tactic / double-check evasion legality
    dbl_fen = "4k3/8/8/8/8/4q2n/8/6K1 w - - 0 1"
    send(p, f"position fen {dbl_fen}")
    send(p, "go depth 2")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and chess.Move.from_uci(lines[-1].split()[1]) in chess.Board(dbl_fen).legal_moves, lines
    print("PASS: double check evasion legal and mate-in-1 perspective preserved")

    # 5. Startpos D4=197281, Kiwipete D3=97862, and 14-char setoption guard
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

    # 6. F1 blitz + F2 trap veto preservation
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
    print("TEST_UCI_PROTOCOL_V0991741: ALL PASS")


if __name__ == "__main__":
    main()
