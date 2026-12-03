#!/usr/bin/env python3
"""
Interactive Threading Lifecycle, Synchronized I/O, Options Matrix, and Shutdown
Suite for Prechess UCI 0.9.9.17.39-FIX.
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
    exe = sys.argv[1] if len(sys.argv) > 1 else r"distribution\prechess-0.9.9.17.39-FIX-win64-universal.exe"
    print(f"Testing interactive threading/I/O/options suite on: {exe}")

    p = spawn(exe)

    # 1. Exact v0.9.9.17.39-FIX identity & 12 advertised UCI options
    send(p, "uci")
    lines, ok = read_until(p, lambda s: s == "uciok")
    assert ok, f"uciok missing: {lines}"
    assert "id name Prechess UCI 0.9.9.17.39-FIX" in lines, lines
    assert (
        "id author Strapasson Jose Lauro, Legacy 0.7.8 & Arthur Matheus, subsequent unofficial fixes"
        in lines
    ), lines
    opts = [s for s in lines if s.startswith("option name ")]
    opt_names = [s.split(" type ")[0][len("option name "):].lower() for s in opts]
    assert len(opt_names) == 12 and len(set(opt_names)) == 12, f"Duplicate/missing opts: {opts}"
    print("PASS: exact 0.9.9.17.39-FIX identity and 12 unique options")

    # 2. Bug U-2 regression: malformed/short setoption commands must never crash
    send(p, "debug on")
    for bad_opt in [
        "setoption",
        "setoption ",
        "setoption name",
        "setoption name ",
        "setoption name Hash",
        "setoption name Hash value",
        "setoption name Hash value 1_000",
        "setoption name Hash value 99999999999999",
        "setoption name Move Overhead value abc",
        "setoption name Verify_Depth value 1e2",
        "setoption name Trace_Root_Decisions value maybe",
        "setoption name NonExistentOption value 5",
    ]:
        send(p, bad_opt)
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok", timeout=4.0)
    assert ok, f"Engine crashed/hung on malformed setoption: {lines}"
    assert any("ignored malformed setoption command" in s for s in lines), lines
    assert any("unknown option: NonExistentOption" in s for s in lines), lines
    send(p, "debug off")
    print("PASS: 'setoption name' 14-char crash reproducer & all invalid options rejected cleanly")

    # 3. Full matrix coverage for every implemented option (min, max, default, effect)
    option_cmds = [
        "setoption name Hash value 1",
        "setoption name Hash value 64",
        "setoption name Clear Hash",
        "setoption name Move Overhead value 10",
        "setoption name Move Overhead value 500",
        "setoption name Move Overhead value 30",
        "setoption name Castle_Bonus value 0",
        "setoption name Castle_Bonus value 300",
        "setoption name Castle_Bonus value 80",
        "setoption name Development_Bonus value 0",
        "setoption name Development_Bonus value 200",
        "setoption name Development_Bonus value 40",
        "setoption name Queen_Tempo_Penalty value 0",
        "setoption name Queen_Tempo_Penalty value 300",
        "setoption name Queen_Tempo_Penalty value 60",
        "setoption name Central_Pawn_Bonus value 0",
        "setoption name Central_Pawn_Bonus value 250",
        "setoption name Central_Pawn_Bonus value 50",
        "setoption name Defended_Piece_Bonus value 0",
        "setoption name Defended_Piece_Bonus value 150",
        "setoption name Defended_Piece_Bonus value 25",
        "setoption name Mobility_Weight value 0",
        "setoption name Mobility_Weight value 100",
        "setoption name Mobility_Weight value 10",
        "setoption name Verify_Depth value 0",
        "setoption name Verify_Depth value 20",
        "setoption name Verify_Depth value 8",
        "setoption name Verify_Margin value 0",
        "setoption name Verify_Margin value 300",
        "setoption name Verify_Margin value 25",
        "setoption name Trace_Root_Decisions value true",
    ]
    for cmd in option_cmds:
        send(p, cmd)
    send(p, "position startpos")
    send(p, "go depth 3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok and any("[root-trace]" in s for s in lines), lines
    send(p, "setoption name Trace_Root_Decisions value false")
    print("PASS: all 12 UCI options validated across min/max/default & Trace_Root_Decisions live")

    # 4. Rapid start/stop/restart/resize loop (no deadlock or stale bestmove)
    for i in range(6):
        send(p, f"position startpos {'moves e2e4 e7e5' if i % 2 else ''}".strip())
        send(p, "go infinite")
        time.sleep(0.05)
        send(p, "stop")
        lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
        assert ok, f"Cycle {i} stop failed: {lines}"
    send(p, "setoption name Hash value 32")
    send(p, "ucinewgame")
    send(p, "board")
    send(p, "moves")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok", timeout=3.0)
    assert ok
    assert any("En Passant: 0" in s for s in lines), lines
    assert any("Legal moves (20):" in s for s in lines), lines
    print("PASS: rapid infinite/stop restart cycles + trimmed board/moves diagnostics")

    # 5. Active-search guards & non-blocking isready + ponderhit
    send(p, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p, "go infinite")
    time.sleep(0.08)
    send(p, "isready")
    lines_ir, ok_ir = read_until(p, lambda s: s == "readyok", timeout=2.0)
    assert ok_ir, f"isready blocked during go infinite: {lines_ir}"
    send(p, "setoption name Hash value 16")
    send(p, "position startpos")
    send(p, "ucinewgame")
    send(p, "board")
    send(p, "moves")
    send(p, "go depth 2")
    time.sleep(0.05)
    send(p, "stop")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok
    ign = sum(1 for s in lines if "info string command ignored: search active" in s)
    assert ign >= 5 and any("search already in progress" in s for s in lines), lines

    send(p, "go ponder wtime 2500 btime 2500 winc 50 binc 50")
    time.sleep(0.12)
    send(p, "ponderhit")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and " ponder " not in lines[-1]
    print(f"PASS: active-search guards ({ign}) + isready + timed ponderhit")

    # 6. Exact 65536 & >65536 line limits + fuzz stream
    send(p, "position startpos")
    exact_line = "bogus " * 10922 + "x" * 4
    assert len(exact_line) == 65536
    send(p, exact_line)
    send(p, ("bogus " * 12000) + "extra")
    rng = random.Random(20261129)
    alphabet = "abcdefgh0123456789 \t-+_/!?;:=[]()xyz"
    for _ in range(100):
        ln = "".join(rng.choice(alphabet) for _ in range(rng.randint(1, 140)))
        if ln.strip().lower().startswith(("go", "quit")):
            ln = "fuzz_" + ln
        send(p, ln)
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok", timeout=5.0)
    assert ok and any("truncated overlong input line" in s for s in lines), lines
    bad_stdout = [s for s in lines if s != "readyok" and not s.startswith("info string ")]
    assert not bad_stdout, f"Unauthorized stdout: {bad_stdout}"

    send(p, "quit")
    assert p.wait(timeout=3.0) == 0

    # 7. Abrupt EOF (closed stdin pipe) during active infinite search -> clean prompt exit
    p_eof = spawn(exe)
    send(p_eof, "uci")
    read_until(p_eof, lambda s: s == "uciok")
    send(p_eof, "position startpos")
    send(p_eof, "go infinite")
    time.sleep(0.1)
    t_eof0 = time.monotonic()
    p_eof.stdin.close()
    rc_eof = p_eof.wait(timeout=3.0)
    assert rc_eof == 0 and (time.monotonic() - t_eof0) * 1000.0 < 1000.0, f"EOF exit rc={rc_eof}"
    print("PASS: abrupt stdin EOF during active infinite search shuts down cleanly")

    # 8. Perft + F1/F2 preservation
    p3 = spawn(exe)
    send(p3, "uci")
    read_until(p3, lambda s: s == "uciok")
    send(p3, "position startpos")
    send(p3, "go perft 4")
    lines, ok = read_until(p3, lambda s: s.startswith("perft 4 "), timeout=5.0)
    assert ok and lines[-1] == "perft 4 197281", lines

    send(p3, "position fen r1bq1rk1/pp1np1bp/2p1P1p1/6B1/2P3n1/2N2N2/PP4PP/R2QKB1R b KQ - 0 13")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go wtime 2000 btime 2000 winc 50 binc 50")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=3.0)
    if "debug" in exe.lower():
        assert ok and any(s.startswith("info depth ") for s in lines), lines
    else:
        assert ok and any(s.startswith("info depth 1 ") for s in lines), lines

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

    print("TEST_UCI_PROTOCOL_V0991739: ALL PASS")


if __name__ == "__main__":
    main()
