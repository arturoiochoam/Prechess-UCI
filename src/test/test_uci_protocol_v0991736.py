#!/usr/bin/env python3
"""
Interactive UCI Protocol & Time-Management Verification Suite for Prechess v0.9.9.17.36-FIX.
Covers:
  - Exact UCI identity advertisement (0.9.9.17.36-FIX & author line)
  - 64-bit clock parsing (> 2^31-1 ms), negative/non-numeric token safety
  - go ponder + stop, bare go ponder + ponderhit, timed go ponder + ponderhit
  - stop / repeated stop responsiveness, prompt quit under long timed search
  - Combined depth + movetime/clock limits, wtime 0, movetime 0, anti-flagging
  - Zero deadline overruns across movetime & bullet scramble budgets
  - Preserved F1 (Stage-7 on 2s+50ms) and F2 (bounded trap veto S2_p131 + mirror)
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


def main():
    exe = sys.argv[1] if len(sys.argv) > 1 else r"distribution\prechess-0.9.9.17.36-win64-universal.exe"
    print(f"Testing interactive UCI protocol + time mgmt on: {exe}")

    p = spawn(exe)

    # 1. Exact v0.9.9.17.36-FIX identity & Move Overhead option bounds
    send(p, "uci")
    lines, ok = read_until(p, lambda s: s == "uciok")
    assert ok, f"uciok missing: {lines}"
    assert "id name Prechess UCI 0.9.9.17.36-FIX" in lines, lines
    assert (
        "id author Strapasson Jose Lauro, Legacy 0.7.8 & Arthur Matheus, subsequent unofficial fixes"
        in lines
    ), lines
    assert any("name Move Overhead type spin default 30 min 10 max 500" in s for s in lines), lines
    print("PASS: exact 0.9.9.17.36-FIX UCI identity and options")

    # 2. Unknown commands & active search guards
    send(p, "foobar")
    send(p, "debug on")
    send(p, "register later")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok
    send(p, "position\tstartpos\tmoves\te2e4\te7e5")
    send(p, "go\tdepth\t3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "))
    assert ok
    bm = lines[-1].split()[1]
    b = chess.Board()
    b.push_uci("e2e4")
    b.push_uci("e7e5")
    assert chess.Move.from_uci(bm) in b.legal_moves, bm
    print(f"PASS: tab/multi-space + unknown leading tokens ({bm})")

    # 3. 64-bit clock (> 2^31-1 ms), negative & non-numeric go tokens
    send(p, "position startpos")
    send(p, "go wtime 5000000000 btime 5000000000 movestogo 40")
    time.sleep(0.15)
    t_stop0 = time.monotonic()
    send(p, "stop")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    stop_ms = (time.monotonic() - t_stop0) * 1000.0
    assert ok and stop_ms < 400.0, f"64-bit stop failed ({stop_ms:.1f}ms): {lines}"
    bm64 = lines[-1].split()[1]
    assert chess.Move.from_uci(bm64) in chess.Board().legal_moves, bm64
    print(f"PASS: 64-bit clock (5,000,000,000 ms) parsed & stopped in {stop_ms:.1f} ms")

    send(p, "go movetime abc depth 2")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=4.0)
    assert ok and any("go movetime ignored: abc" in s for s in lines), lines
    print("PASS: malformed movetime rejected cleanly without breaking depth 2")

    t0 = time.monotonic()
    send(p, "go wtime -50 btime 5000")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    dt_ms = (time.monotonic() - t0) * 1000.0
    assert ok and dt_ms < 250.0, f"Negative wtime -50 blocked ({dt_ms:.1f}ms): {lines}"
    print(f"PASS: negative wtime -50 clamps safely to zero-budget fallback in {dt_ms:.1f} ms")

    # 4. go ponder tests: idle ponderhit, go ponder + stop, bare ponderhit, timed ponderhit
    send(p, "ponderhit")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok

    send(p, "position startpos")
    send(p, "go ponder")
    time.sleep(0.20)
    send(p, "stop")
    send(p, "stop")  # repeated stop must remain harmless
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and " ponder " not in lines[-1], lines
    print(f"PASS: go ponder + repeated stop ({lines[-1]})")

    send(p, "go ponder")
    time.sleep(0.20)
    send(p, "ponderhit")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and " ponder " not in lines[-1], lines
    print(f"PASS: bare go ponder + ponderhit ({lines[-1]})")

    send(p, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p, "go ponder wtime 3000 btime 3000 winc 50 binc 50")
    time.sleep(0.15)
    t_ph0 = time.monotonic()
    send(p, "ponderhit")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    ph_ms = (time.monotonic() - t_ph0) * 1000.0
    assert ok and ph_ms < 1500.0, f"Timed ponderhit took {ph_ms:.1f}ms: {lines}"
    print(f"PASS: timed go ponder + ponderhit finished cleanly in {ph_ms:.1f} ms ({lines[-1]})")

    # 5. Fixed movetime & scramble deadline compliance (no overruns)
    for mt_ms, ceil_ms in [(100, 260.0), (300, 480.0)]:
        send(p, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
        t0 = time.monotonic()
        send(p, f"go movetime {mt_ms}")
        lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
        el_ms = (time.monotonic() - t0) * 1000.0
        assert ok and el_ms <= ceil_ms, f"movetime {mt_ms} overran ({el_ms:.1f} ms > {ceil_ms})"
        print(f"PASS: go movetime {mt_ms} completed in {el_ms:.1f} ms ({lines[-1]})")

    t0 = time.monotonic()
    send(p, "go wtime 100 btime 60000 winc 2000 binc 0")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    el_ms = (time.monotonic() - t0) * 1000.0
    assert ok and el_ms < 260.0, f"Panic anti-flag overrun ({el_ms:.1f}ms): {lines}"
    print(f"PASS: panic anti-flagging wtime 100 winc 2000 completed in {el_ms:.1f} ms")

    t0 = time.monotonic()
    send(p, "go movetime 0")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    el_ms = (time.monotonic() - t0) * 1000.0
    assert ok and el_ms < 250.0, lines
    print(f"PASS: go movetime 0 completed in {el_ms:.1f} ms")

    t0 = time.monotonic()
    send(p, "go wtime 0 btime 0")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    el_ms = (time.monotonic() - t0) * 1000.0
    assert ok and el_ms < 250.0, lines
    print(f"PASS: go wtime 0 btime 0 completed in {el_ms:.1f} ms")

    # 6. Commands during active search + prompt quit
    send(p, "position startpos")
    send(p, "go infinite")
    time.sleep(0.08)
    send(p, "board")
    send(p, "moves")
    time.sleep(0.08)
    t_s0 = time.monotonic()
    send(p, "stop")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    s_ms = (time.monotonic() - t_s0) * 1000.0
    assert ok and s_ms < 250.0, f"go infinite stop latency {s_ms:.1f}ms: {lines}"
    ignored_cnt = sum(1 for s in lines if "info string command ignored: search active" in s)
    assert ignored_cnt >= 2, lines
    print(f"PASS: active search ignored board/moves & stopped in {s_ms:.1f} ms")

    send(p, "quit")
    rc = p.wait(timeout=3.0)
    assert rc == 0, rc

    # Prompt quit during long movetime search
    p2 = spawn(exe)
    send(p2, "uci")
    read_until(p2, lambda s: s == "uciok")
    send(p2, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p2, "go movetime 10000")
    time.sleep(0.12)
    t0 = time.monotonic()
    send(p2, "quit")
    rc2 = p2.wait(timeout=2.0)
    q_ms = (time.monotonic() - t0) * 1000.0
    assert rc2 == 0 and q_ms < 500.0, f"Prompt quit took {q_ms:.1f}ms rc={rc2}"
    print(f"PASS: prompt quit during 10s search ({q_ms:.1f} ms)")

    # 7. F1 (Stage-7 runs at 2s+50ms) and F2 (trap veto S2_p131 + mirror)
    p3 = spawn(exe)
    send(p3, "uci")
    read_until(p3, lambda s: s == "uciok")
    send(p3, "position fen r1bq1rk1/pp1np1bp/2p1P1p1/6B1/2P3n1/2N2N2/PP4PP/R2QKB1R b KQ - 0 13")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go wtime 2000 btime 2000 winc 50 binc 50")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and any(s.startswith("info depth 1 ") for s in lines), lines
    print(f"PASS: F1 Stage-7 ran on 2s+50ms ({lines[-1]})")

    send(p3, "ucinewgame")
    send(p3, "position fen 8/7b/3BNbk1/1P1P2Pp/q5r1/1Q6/5K2/1R6 b - - 10 66")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go movetime 1500")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=4.0)
    bm = lines[-1].split()[1] if ok else ""
    assert ok and bm == "a4e4", f"F2 S2_p131 expected a4e4, got {bm}"

    send(p3, "ucinewgame")
    send(p3, "position fen 1r6/5k2/1q6/Q5R1/1p1p2pP/3bnBK1/7B/8 w - - 10 66")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go movetime 1500")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=4.0)
    bm_m = lines[-1].split()[1] if ok else ""
    assert ok and bm_m == "a5e5", f"F2 mirror expected a5e5, got {bm_m}"
    print(f"PASS: F2 trap veto verified ({bm} / {bm_m})")

    send(p3, "quit")
    rc3 = p3.wait(timeout=3.0)
    assert rc3 == 0
    print("TEST_UCI_PROTOCOL_V0991736: ALL PASS")


if __name__ == "__main__":
    main()
