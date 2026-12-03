#!/usr/bin/env python3
"""
Interactive UCI Protocol, Robustness, Fuzz & Time Suite for Prechess v0.9.9.17.37-FIX.
Covers formal UCI specification requirements + protocol_ada.md validation matrix:
  - Exact 0.9.9.17.37-FIX identity and 12 advertised options (no duplicates)
  - Formal transcript (uci -> isready -> setoption Hash -> ucinewgame -> position -> go)
  - Case-insensitive commands & unknown-leading-token handling + FEN case preservation
  - Transactional rollback on rejected move inside `position ... moves ...` and invalid FEN
  - Exact 65536-byte line boundary, overlong (>65536) line draining, NUL/control bytes
  - Strict integer rejection (underscores `1_000`), heuristic spin clamping, bad tokens
  - 64-bit clocks, negative clamp, `go searchmoves` empty/fallback/panic invariants
  - `go ponder` (bare + timed) + `ponderhit`, `stop`, `isready` during search, `quit`
  - 100-line deterministic fuzz stream via pipe without crash or unauthorized stdout
  - F1 (Stage-7 at 2s+50ms) and F2 (bounded trap veto S2_p131 + mirror)
"""
import random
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


def main():
    exe = sys.argv[1] if len(sys.argv) > 1 else r"distribution\prechess-0.9.9.17.37-FIX-win64-universal.exe"
    print(f"Testing interactive UCI protocol + robustness on: {exe}")

    p = spawn(exe)

    # 1. Exact v0.9.9.17.37-FIX identity & unique option names
    send(p, "uci")
    lines, ok = read_until(p, lambda s: s == "uciok")
    assert ok, f"uciok missing: {lines}"
    assert "id name Prechess UCI 0.9.9.17.37-FIX" in lines, lines
    assert (
        "id author Strapasson Jose Lauro, Legacy 0.7.8 & Arthur Matheus, subsequent unofficial fixes"
        in lines
    ), lines
    opts = [s for s in lines if s.startswith("option name ")]
    opt_names = [s.split(" type ")[0][len("option name "):].lower() for s in opts]
    assert len(opt_names) == 12 and len(set(opt_names)) == 12, f"Duplicate/missing opts: {opts}"
    print("PASS: exact 0.9.9.17.37-FIX identity and 12 unique options before uciok")

    # 2. Formal transcript: setoption -> isready -> ucinewgame -> position -> go depth 4
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok
    send(p, "setoption name Hash value 64")
    send(p, "setoption name Hash value 1_000")  # strict parser rejects Ada underscores
    send(p, "setoption name Mobility_Weight value 9999")  # safely clamped
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok
    assert any("ignored malformed Hash value: 1_000" in s for s in lines), lines
    send(p, "ucinewgame")
    send(p, "position startpos moves e2e4 e7e5")
    send(p, "go depth 4")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=8.0)
    assert ok
    bm = lines[-1].split()[1]
    b = chess.Board()
    b.push_uci("e2e4")
    b.push_uci("e7e5")
    assert chess.Move.from_uci(bm) in b.legal_moves, bm
    print(f"PASS: formal UCI transcript + strict option parsing ({bm})")

    # 3. Transactional position rollback on bad move & invalid FEN + mixed case keywords
    custom_fen = "4k3/8/8/8/8/8/4P3/4K3 w - - 0 1"
    send(p, f"position FEN {custom_fen}")
    send(p, "position startpos moves e2e4 e2e5")  # second move illegal -> full rollback!
    send(p, "moves")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok
    assert any("rejected move 'e2e5'" in s for s in lines), lines
    # Legal moves line must reflect custom_fen (king + e2 pawn = 7 moves), NOT startpos!
    moves_line = [s for s in lines if s.startswith("Legal moves (")][-1]
    assert "e2e4" in moves_line and "e2e3" in moves_line and "b1c3" not in moves_line, moves_line
    send(p, "position fen bad_fen_string")
    send(p, "moves")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok and any("invalid FEN rejected" in s for s in lines)
    moves_line2 = [s for s in lines if s.startswith("Legal moves (")][-1]
    assert "e2e4" in moves_line2 and "b1c3" not in moves_line2, moves_line2
    print("PASS: transactional rollback on failed moves/FEN keeps prior position intact")

    # 4. Line boundary (exact 65536 and > 65536 drained) + mixed-case leading tokens + debug on
    send(p, "joho DEBUG on")
    send(p, "debug joho on")
    send(p, "position\tstartpos\tmoves\te2e4\te7e5")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok and any("debug mode enabled" in s for s in lines), lines
    send(p, "debug off")

    exact_line = "bogus " * 10922 + "x" * 4  # 65536 chars exactly
    assert len(exact_line) == 65536
    send(p, exact_line)
    send(p, ("bogus " * 12000) + "extra")  # > 65536 chars
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok", timeout=5.0)
    assert ok and any("truncated overlong input line" in s for s in lines), lines
    print("PASS: exact 65536 and >65536 line limits + debug/leading token rules")

    # 5. Searchmoves invariants: empty-match returns 0000; zero-budget obeys searchmoves!
    send(p, "position startpos")
    send(p, "go searchmoves z9z9")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    assert ok and lines[-1] == "bestmove 0000", lines
    send(p, "go wtime 0 btime 0 searchmoves d2d4")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    assert ok and lines[-1] == "bestmove d2d4", f"Zero-budget ignored searchmoves: {lines}"
    send(p, "go depth 4 searchmoves a2a3 h2h3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and lines[-1].split()[1] in ("a2a3", "h2h3"), lines
    print("PASS: go searchmoves empty/zero-budget fallback and depth bounds verified")

    # 6. 64-bit clocks, negative clamping, malformed tokens, ponder + ponderhit, stop latency
    send(p, "go wtime 5000000000 btime 5000000000 movestogo 40")
    time.sleep(0.12)
    t_s0 = time.monotonic()
    send(p, "stop")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and (time.monotonic() - t_s0) * 1000.0 < 350.0, lines

    send(p, "go wtime -50 btime 5000")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    assert ok

    send(p, "go ponder")
    time.sleep(0.15)
    send(p, "ponderhit")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and " ponder " not in lines[-1]

    send(p, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p, "go ponder wtime 2500 btime 2500 winc 50 binc 50")
    time.sleep(0.15)
    t_ph0 = time.monotonic()
    send(p, "ponderhit")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and (time.monotonic() - t_ph0) * 1000.0 < 1500.0, lines
    print("PASS: 64-bit clock, negative clamp, bare/timed ponderhit verified")

    # 7. Concurrent commands during active search + isready non-blocking + fuzz resilience
    send(p, "position startpos")
    send(p, "go infinite")
    time.sleep(0.08)
    send(p, "isready")
    lines_ir, ok_ir = read_until(p, lambda s: s == "readyok", timeout=2.0)
    assert ok_ir, f"isready blocked during go infinite: {lines_ir}"
    send(p, "position startpos moves d2d4")
    send(p, "setoption name Hash value 16")
    send(p, "ucinewgame")
    send(p, "go depth 2")
    send(p, "board")
    send(p, "moves")
    time.sleep(0.08)
    send(p, "stop")
    send(p, "stop")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok
    ign = sum(1 for s in lines if "info string command ignored: search active" in s)
    assert ign >= 5 and any("search already in progress" in s for s in lines), lines
    print(f"PASS: isready non-blocking & active-search guards verified ({ign} guarded)")

    rng = random.Random(20261129)
    alphabet = "abcdefgh0123456789 \t-+_/!?;:=[]()xyz"
    for _ in range(100):
        ln = "".join(rng.choice(alphabet) for _ in range(rng.randint(1, 140)))
        if ln.strip().lower().startswith(("go", "quit")):
            ln = "fuzz_" + ln
        send(p, ln)
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok", timeout=5.0)
    assert ok, f"Engine died/hung after fuzz stream: {lines}"
    bad_stdout = [s for s in lines if s != "readyok" and not s.startswith("info string ")]
    assert not bad_stdout, f"Unauthorized stdout on fuzz stream: {bad_stdout}"
    print("PASS: 100-line deterministic pipe fuzz stream cleanly ignored")

    send(p, "quit")
    assert p.wait(timeout=3.0) == 0

    # 8. Prompt quit during timed search + F1 & F2 preservation
    p2 = spawn(exe)
    send(p2, "uci")
    read_until(p2, lambda s: s == "uciok")
    send(p2, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p2, "go movetime 10000")
    time.sleep(0.12)
    t_q0 = time.monotonic()
    send(p2, "quit")
    rc2 = p2.wait(timeout=2.0)
    assert rc2 == 0 and (time.monotonic() - t_q0) * 1000.0 < 500.0

    p3 = spawn(exe)
    send(p3, "uci")
    read_until(p3, lambda s: s == "uciok")
    send(p3, "position fen r1bq1rk1/pp1np1bp/2p1P1p1/6B1/2P3n1/2N2N2/PP4PP/R2QKB1R b KQ - 0 13")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go wtime 2000 btime 2000 winc 50 binc 50")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and any(s.startswith("info depth 1 ") for s in lines)

    send(p3, "ucinewgame")
    send(p3, "position fen 8/7b/3BNbk1/1P1P2Pp/q5r1/1Q6/5K2/1R6 b - - 10 66")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go movetime 1500")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=4.0)
    assert ok and lines[-1].split()[1] == "a4e4", lines

    send(p3, "ucinewgame")
    send(p3, "position fen 1r6/5k2/1q6/Q5R1/1p1p2pP/3bnBK1/7B/8 w - - 10 66")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go movetime 1500")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=4.0)
    assert ok and lines[-1].split()[1] == "a5e5", lines
    send(p3, "quit")
    assert p3.wait(timeout=3.0) == 0

    print("TEST_UCI_PROTOCOL_V0991737: ALL PASS")


if __name__ == "__main__":
    main()
