"""
Comprehensive UCI protocol conformance suite for Prechess UCI 0.9.9.17.35-FIX.
Run: python src/test_uci_protocol_v0991735.py <path-to-exe>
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
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )


def send(proc, cmd):
    proc.stdin.write(cmd + "\n")
    proc.stdin.flush()


def read_until(proc, pred, timeout=5.0):
    lines = []
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout:
        line = proc.stdout.readline()
        if line:
            s = line.strip()
            lines.append(s)
            if pred(s):
                return lines, True
        else:
            if proc.poll() is not None:
                break
            time.sleep(0.005)
    return lines, False


def main():
    exe = sys.argv[1] if len(sys.argv) > 1 else r"distribution\prechess-0.9.9.17.35-win64-universal.exe"
    print(f"=== UCI Protocol Verification: {exe} ===")

    # 1. Handshake & options
    p = spawn(exe)
    send(p, "uci")
    lines, ok = read_until(p, lambda s: s == "uciok")
    assert ok, f"Did not receive uciok: {lines}"
    assert any(s == "id name Prechess UCI 0.9.9.17.35-FIX" for s in lines), lines
    assert any(
        s == "id author Strapasson Jose Lauro, Legacy 0.7.8 & Arthur Matheus, subsequent unofficial fixes"
        for s in lines
    ), lines
    assert not any(s.startswith("id version") for s in lines), f"Non-standard id version present: {lines}"
    assert any(s == "option name Clear Hash type button" for s in lines), lines
    assert any(s == "option name Move Overhead type spin default 30 min 10 max 500" for s in lines), lines
    assert not any(s.startswith("option name Ponder ") for s in lines), f"Ponder must not be advertised: {lines}"
    print("PASS: uci handshake & advertised options compliant")

    # 2. Boot directly into go without prior position -> must know startpos
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok
    send(p, "go depth 3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "))
    assert ok
    bm = lines[-1].split()[1]
    b = chess.Board()
    assert chess.Move.from_uci(bm) in b.legal_moves, f"Illegal opening move on boot: {bm}"
    print(f"PASS: startup board initialized to startpos ({bm})")

    # 3. Unknown leading tokens, debug on/off, register, tabs & multi-spaces
    send(p, "  \t joho   debug   on \t")
    lines, ok = read_until(p, lambda s: "debug mode enabled" in s)
    assert ok, f"joho debug on failed: {lines}"
    send(p, "debug off")
    send(p, "register later")
    send(p, "register name Tester code 1234-5678")
    send(p, "position\t\tstartpos   \tmoves\te2e4\t e7e5")
    send(p, "go\tdepth\t3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "))
    assert ok
    bm = lines[-1].split()[1]
    b = chess.Board()
    b.push_uci("e2e4")
    b.push_uci("e7e5")
    assert chess.Move.from_uci(bm) in b.legal_moves, f"Illegal move after tabbed position: {bm}"
    print(f"PASS: unknown leading tokens, debug, register, and tab/multi-space parsing ({bm})")

    # 4. Empty moves tail after FEN, uppercase promo char, and invalid negative go perft
    send(p, "position fen 4k3/P7/8/8/8/8/8/4K3 w - - 0 1 moves")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok
    send(p, "position fen 4k3/P7/8/8/8/8/8/4K3 w - - 0 1 moves a7a8Q")
    send(p, "go depth 2")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "))
    assert ok
    bm_blk = lines[-1].split()[1]
    b_promo = chess.Board("4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
    b_promo.push_uci("a7a8q")
    assert chess.Move.from_uci(bm_blk) in b_promo.legal_moves, f"Uppercase promo/empty moves failed: {bm_blk}"
    send(p, "go perft -2")
    lines, ok = read_until(p, lambda s: "perft depth invalid" in s, timeout=2.0)
    assert ok, f"go perft -2 should fail cleanly: {lines}"
    print(f"PASS: FEN trailing moves, uppercase promo, and negative perft guard ({bm_blk})")

    # 5. Overlong line (> 65536 chars) drained safely without corrupting next command
    send(p, ("bogus " * 12000) + "extra")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok", timeout=5.0)
    assert ok, f"Failed isready after overlong line: {lines}"
    assert any("truncated overlong input line" in s for s in lines), lines
    print("PASS: overlong line drained cleanly")

    # 6. Case-insensitive setoption, Clear Hash, Move Overhead
    send(p, "SEToption NAME Hash VALUE 32")
    send(p, "setoption Name Clear Hash")
    send(p, "setoption name Move Overhead value 100")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok
    print("PASS: setoption Hash / Clear Hash / Move Overhead")

    # 7. go ponder + stop & go ponder + ponderhit + idle ponderhit
    send(p, "ponderhit")
    send(p, "isready")
    lines, ok = read_until(p, lambda s: s == "readyok")
    assert ok

    send(p, "position startpos")
    send(p, "go ponder")
    time.sleep(0.25)
    send(p, "stop")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok, f"go ponder + stop failed: {lines}"
    assert " ponder " not in lines[-1], f"Unexpected ponder suffix: {lines[-1]}"
    print(f"PASS: go ponder + stop ({lines[-1]})")

    send(p, "go ponder")
    time.sleep(0.25)
    send(p, "ponderhit")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok, f"go ponder + ponderhit failed: {lines}"
    assert " ponder " not in lines[-1], f"Unexpected ponder suffix: {lines[-1]}"
    print(f"PASS: go ponder + ponderhit ({lines[-1]})")

    # 8. go searchmoves
    send(p, "position startpos")
    send(p, "go depth 4 searchmoves a2a3 h2h3")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=5.0)
    assert ok
    bm = lines[-1].split()[1]
    assert bm in ("a2a3", "h2h3"), f"searchmoves ignored, got {bm}"
    print(f"PASS: go searchmoves respected ({bm})")

    # 9. Anti-flagging & zero/long tournament clock handling
    t0 = time.monotonic()
    send(p, "go wtime 100 btime 60000 winc 2000 binc 0")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    dt_ms = (time.monotonic() - t0) * 1000.0
    assert ok and dt_ms < 250.0, f"Flag risk under wtime 100 winc 2000: took {dt_ms:.1f}ms"
    print(f"PASS: anti-flagging wtime 100 winc 2000 finished in {dt_ms:.1f} ms")

    t0 = time.monotonic()
    send(p, "go movetime 0")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    dt_ms = (time.monotonic() - t0) * 1000.0
    assert ok and dt_ms < 250.0, f"go movetime 0 blocked: {lines}"
    print(f"PASS: go movetime 0 finished in {dt_ms:.1f} ms")

    t0 = time.monotonic()
    send(p, "go wtime 0 btime 0")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=2.0)
    dt_ms = (time.monotonic() - t0) * 1000.0
    assert ok and dt_ms < 250.0, f"go wtime 0 btime 0 treated as infinite: {lines}"
    print(f"PASS: go wtime 0 btime 0 finished in {dt_ms:.1f} ms")

    # Long tournament wtime 3600000 movestogo 60 should NOT collapse to 1ms (stop verifies active search)
    send(p, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p, "go wtime 3600000 btime 3600000 movestogo 60")
    time.sleep(0.15)
    send(p, "stop")
    lines, ok = read_until(p, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok, f"go movestogo 60 failed: {lines}"
    print(f"PASS: tournament movestogo 60 responsive to stop ({lines[-1]})")

    send(p, "quit")
    rc = p.wait(timeout=3.0)
    assert rc == 0, f"Non-zero exit code on quit: {rc}"

    # 10. Prompt quit while a long timed search is running
    p2 = spawn(exe)
    send(p2, "uci")
    read_until(p2, lambda s: s == "uciok")
    send(p2, "position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    send(p2, "go movetime 10000")
    time.sleep(0.15)
    t0 = time.monotonic()
    send(p2, "quit")
    rc = p2.wait(timeout=2.0)
    dt_ms = (time.monotonic() - t0) * 1000.0
    assert rc == 0 and dt_ms < 1000.0, f"quit blocked during movetime: {dt_ms:.1f}ms rc={rc}"
    print(f"PASS: prompt quit during timed search ({dt_ms:.1f} ms)")

    # 11. F1: Stage-7 runs at short blitz clock (wtime 2000 btime 2000 winc 50 binc 50)
    p3 = spawn(exe)
    send(p3, "uci")
    read_until(p3, lambda s: s == "uciok")
    send(p3, "position fen r1bq1rk1/pp1np1bp/2p1P1p1/6B1/2P3n1/2N2N2/PP4PP/R2QKB1R b KQ - 0 13")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go wtime 2000 btime 2000 winc 50 binc 50")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=3.0)
    assert ok and any(s.startswith("info depth 1 ") for s in lines), (
        f"Stage 7 did not run at 2s+50ms: {lines}"
    )
    print(f"PASS: Stage-7 ran at 2s+50ms ({lines[-1]})")

    # 12. F2: Bounded trap veto overrides proven >=200 cp refutation (S2_p131 + mirror)
    send(p3, "ucinewgame")
    send(p3, "position fen 8/7b/3BNbk1/1P1P2Pp/q5r1/1Q6/5K2/1R6 b - - 10 66")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go movetime 1500")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=4.0)
    bm = lines[-1].split()[1] if ok else ""
    assert ok and bm == "a4e4", f"F2 S2_p131 failed: expected a4e4, got {bm} ({lines})"

    send(p3, "ucinewgame")
    send(p3, "position fen 1r6/5k2/1q6/Q5R1/1p1p2pP/3bnBK1/7B/8 w - - 10 66")
    send(p3, "isready")
    read_until(p3, lambda s: s == "readyok")
    send(p3, "go movetime 1500")
    lines, ok = read_until(p3, lambda s: s.startswith("bestmove "), timeout=4.0)
    bm_m = lines[-1].split()[1] if ok else ""
    assert ok and bm_m == "a5e5", f"F2 S2_p131 mirror failed: expected a5e5, got {bm_m} ({lines})"
    print(f"PASS: F2 bounded trap veto overrides blunder ({bm}, mirror {bm_m})")
    send(p3, "quit")
    rc3 = p3.wait(timeout=3.0)
    assert rc3 == 0, f"Non-zero exit on p3 quit: {rc3}"

    print("TEST_UCI_PROTOCOL_V0991735: ALL PASS")


if __name__ == "__main__":
    main()
