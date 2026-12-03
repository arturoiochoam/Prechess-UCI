# Prechess UCI 0.9.9.17.41-FIX

## Introduction

Prechess is a chess engine written in Ada. Originally developed around 2001–2002 as a graphical Windows application (`prechess.adb` with `adagraph2000.dll`), it relied on a custom three-ply heuristic search cascade ('prechess2.adb'). In version 0.7.9, the program was converted into a standard text-based Universal Chess Interface (UCI) engine (`prechess_uci.adb`) compatible with all chess GUIs, adding side-to-move orientation handling so the engine plays both White and Black pieces.

Development from version 0.7.9 through version 0.9.9.17.41-FIX added complete FIDE rule validation, a legal move generator with perft baselines, draw detection, tournament time controls, and a multi-bucket transposition table. Outer layers added tapered piece-square tables, static exchange evaluation, and an auxiliary alpha-beta verification search (`tactical_search.adb`) breaking positional ties while preserving the original playing character. All modern extensions operate at the root or as post-search verification, leaving the internal legacy cascade intact.

Because the legacy search cascade relies on unpruned nested procedural loops, deep tactical calculation is structurally bound by its three-ply horizon. Technical descriptions of each successive release, including tactical vetoes, protocol adjustments, and test suites, are documented in the changelog section below.

> **Authorship**
> - **José Lauro Strapasson** — original *Prechess 0.7.8*: the legacy engine
>   and its search cascade, preserved from 0.7.9 onward.
> - **Arthur Matheus** — changes and fixes after 0.7.8 (UCI front end, FIDE rules,
>   time management, legal move fixes, Ada 2022 representation/I/O/SEE/evaluation hardening, and additive verification search).

## License

Released under the MIT License — see `distribution/license.txt` (also `license.txt` inside the release archive) for the full text.
Copyright (c) 2026 José Lauro Strapasson & Arthur Matheus.

## Changelog

### v0.9.9.17.41-FIX (consolidated release, v0.9.9.17.10-FIX–v0.9.9.17.41-FIX)
Subsequent unofficial versions by Arthur Matheus.

Added
- **Stage-7 alpha-beta verifier & root arbitration (`src/tactical_search.ads/.adb`, `src/prechess_uci.adb`, `src/search_integration.ads/.adb`):** iterative-deepening negamax verifier with quiescence search, null-move pruning, and late move reductions; Step 0 diagnostic labels on all 76 `Choose_Root_Correction` call sites; and Step 0b central legacy-keep guard (`Should_Keep_Legacy_Over_Correction`, `Is_Root_Correction_Exempt`, and `Except_Sq` double-attack exclusion in `Has_Opponent_Double_Attack`).
- **Typed UCI protocol, protected I/O & asynchronous worker (`src/uci_protocol.ads/.adb`, `src/uci_output.ads/.adb`, `src/prechess_uci.adb`):** separated line normalization, command classification (`Command_Kind`), typed error states (`Parse_Error_Code`, `Parse_Error`), structured `Setoption_Parse_Result` / `Position_Parse_Result` / `UCI_Go_Parameters` records, and search lifecycle tracking (`Search_Lifecycle_State`, `Generation_ID`) from engine state mutation; single-owner protected output package (`Output_Gate`, `Put_Line_Sync`, `Flush_Sync`, `Is_Pipe_Broken`) safely handling broken-pipe `Ada.IO_Exceptions`; asynchronous `Search_Worker` (4 MiB stack) supporting `stop`, `isready`, `ponderhit`, `debug on|off`, `register`, `go nodes`, `go searchmoves`, and `go mate`; and UCI options `Verify_Depth` (default 8, `0..20`), `Verify_Margin` (default 25, `0..300`), `Hash` (default 128 MB, `1..4096`), `Clear Hash` (button), and `Move Overhead` (default 30 ms, `10..500`).
- **64-bit time management & stop-state machine (`src/time_management.ads/.adb`):** 64-bit monotonic time types (`Milliseconds`, `Nonnegative_Milliseconds`), saturating arithmetic (`Saturating_Add`, `Saturating_Subtract`, `Saturating_Multiply`, `Clamp`), explicit `Go_Time_Input` presence flags, `Time_Budget` postcondition invariant (`0 <= Soft_Limit_Ms <= Hard_Limit_Ms <= Maximum_Search_Time_Ms`), six-mode classification (`Sudden_Death`, `Sudden_Death_With_Increment`, `Moves_In_Time`, `Time_Per_Move`, `Infinite_Search`, `Untimed_Limit`), explicit `Stop_Reason_Type` state machine inside protected `Stop_State`, `Adjusted_Soft_Limit_Ms` stability/complexity scaler (`50%..200%`), `Should_Start_Next_Iteration` cost predictor, and deterministic `Fake_Clock` test hooks.
- **Board representation, invariants & Ada 2022 contracts (`src/pvalidade.ads/.adb`, `src/move_validation.ads/.adb`, `src/search_integration.ads/.adb`, `src/tactical_search.ads/.adb`, `src/pprechess2.ads`):** non-mutating position snapshot/round-trip API preserving the 1D mailbox layout (`Position_Type`, `Capture_Position`, `Restore_Position`, `Serialize_FEN`, `Deserialize_FEN`, `Equal_Position_Semantic`, `Equal_Position_Structural`, `Is_Valid_Position (Position, Deep)`), constrained Ada 2022 subtypes (`Pvalidade.Is_Valid_Piece`, `Move_Validation.Square_Index`, `Optional_Square`, `Rank_Index`, `File_Index`, `Castling_Mask`, `Is_Valid_Piece_Code`, `Is_Valid_Board_State`), and postcondition contracts on `Search_Integration.Raw_Piece_Value_Cp` (`>= 0`), `Pprechess2.Material_Value` (`0 | 100 | 320 | 330 | 500 | 900`), `Search_Integration.Evaluate`, `Search_Integration.Material_Score_Cp`, and `Tactical_Search.Evaluate_White` (`-(Mate_Threshold - 1) .. (Mate_Threshold - 1)`), backed by `-(Mate_Threshold - 100) .. (Mate_Threshold - 100)` return clamps.
- **FIDE draw rules & startup CPU guard (`src/search_integration.adb`, `src/avx2_guard.c`):** FIDE Article 9.6 fivefold repetition and 75-move rules alongside dead-position checks (including same-colour multi-bishop endgames such as `KBB vs KB`), and CPUID/XGETBV startup guard (`avx2`, `bmi`, `bmi2`, `fma`, `popcnt`) for the AVX2 executable.
- **Build manifest & test suites (`prechess.gpr`, `src/test/`, `test/test_positions.py`):** standalone GPRbuild manifest supporting `debug`, `universal`, `avx2`, and `native` scenarios with `-gnat2022`; 68 checked Ada unit suites under `src/test/` (from `test_v0991717_suite.adb` through `test_v0991740_see_eval.adb` covering tactical verification, 64-bit time controls, deterministic parser fuzzing, representation invariants, I/O/option bounds, brute-force SEE parity, and four-way White/Black colour-swap evaluation symmetry); interactive Python protocol suites (`src/test/test_uci_protocol_v0991734.py`–`test_uci_protocol_v0991740.py`); and a 24-ID unanimous-pass `G-battery` gate in `test/test_positions.py`.

Improved
- **Root arbitration & verifier evaluation (`src/tactical_search.adb`):** overrides legacy selections when proven alpha-beta moves score at least `Verify_Margin` (default 25 cp, tuned via two-TC G-SPRT across `25/50/75/100/125`, bounded at `Natural'Min (1, Margin_Cp)` when a legal promotion exists); added symmetric `-Pass(7)/2` penalties on attacked 7th/2nd-rank passed-pawn stop squares, symmetric uncastled central-file king-safety penalties against enemy queens (`-80/+80` cp for lost castling rights and `-110/+110` cp without friendly pawns on the king file), root-latched `Needs_Attack_Evaluation` (slider pseudo-mobility, king-ring pressure, `+80/-80` cp bishop-pair bonus when the opponent lacks minors) and `Needs_Development` (home-square minors `-38/+38` cp, `c`-file knight blocking an unmoved c-pawn `-32/+32` cp, missing outside h-pawn shelter `-55/+55` cp, active queen-present bishop mobility), plus queenless bishop/rook `Mobility`.
- **Move generation, hashing, TT & evaluation performance (`src/move_gen.adb`, `src/move_validation.adb`, `src/eval_terms.adb`, `src/pprechess2.adb`, `src/tt_table.adb`, `src/tactical_search.adb`, `src/search_integration.adb`):** replaced `Move_Gen` `64x64` `Validade` scans with direct geometric offset/ray generation and king-alignment check-probe bypassing; walked only intervening ray squares (`<= 6`) in `Is_Ray_Clear`; hoisted game phase, interpolated weights, and per-file pawn ranks in `Eval_Terms` and `Pprechess2.Positional_Sum` (removing ~31+ redundant 64-square scans per call); adopted O(1) incremental Zobrist updates and a compact 16-byte power-of-two table in `Tactical_Search`, bitmasked lookup and single-pass 4-bucket `Store_TT` in `TT_Table`, stand-pat-first quiescence with `May_Give_Check` and in-check static-eval skip, irreversible-move history-scan pruning (`Cur_Half_Move < Ply`), and in-place 32-pair symmetric rank-swap `Flip_Board`.
- **Countdown time polling & panic mode (`src/tactical_search.adb`, `src/prechess_uci.adb`):** scaled `Tactical_Search.Tick` check intervals by regime (`256` panic, `512` emergency, `2048` normal, `4096` long > 10 s); panic mode (`Max_Search_Ms < 200 ms` with `< 500 ms` increment) caps hard allocation to `5..20 ms` (`<= Max_Search_Ms`) and bypasses the un-aborted legacy cascade via an immediate legal fallback move plus bounded panic verification.
- **Ada 2022 conformance, deterministic initialization & unified I/O (`src/prechess_uci.adb`, `src/uci_protocol.adb`, `src/uci_output.adb`, `src/eval_terms.adb`, `src/pvalidade.ads`, `src/move_gen.ads`, `src/bch_hash.ads`):** removed Annex J.5 `ASCII.HT`/`ASCII.CR` references via `Ada.Characters.Latin_1`, adopted `-gnat2022` array aggregate `[...]` syntax, explicitly initialized `Pvalidade.Tabuleiro`, `Move_Gen.Move_Rec`, and `Eval_Terms.Rook_Files` (`W_Rook_Sq`/`B_Rook_Sq := [others => 0]`) for strict `-gnatVa`, widened `Serialize_FEN` output to `String (1 .. 160)`, constrained `Move_Gen.Make_Move` promotion (`0 | 3 | 4 | 7 | 20`) and `BCH_Hash` castling-mask (`0 .. 15`) preconditions, consolidated all stdout emissions (`prechess_uci`, `search_integration`, `move_gen`, `tt_table`, `tactical_search`, `pprechess2`) onto `UCI_Output.Put_Line_Sync` (retaining `Search_Integration.Put_Line_Sync` as a forwarding API), normalized tabs, stripped unknown leading tokens, drained lines past 65,536 characters, trimmed `'Image` leading spaces in `board`/`moves`, guarded `Search_Worker.Shutdown` behind `if not Search_Worker'Terminated`, caught stdin `Ada.IO_Exceptions`, and added `Debug_Mode` logging on rejected malformed `setoption` commands and `Verify` exception fallbacks.
- **CPU guard, build profiles, layout & packaging (`src/avx2_guard.c`, `distribution/build_uci.bat`, `prechess.gpr`, `distribution/README.md`):** upgraded `avx2_guard.c` to `constructor(101)` with `<unistd.h>` / `_exit(1)` and dual `stdout`/`stderr` UCI `info string ERROR:` output; organized engine sources in `src/`, all test suites in `src/test/`, license in `distribution/license.txt`, and build script in `distribution/build_uci.bat`; isolated all compiler, binder, and PGO intermediates inside `compilation\` subdirectories; built three standalone Windows x64 executables (`universal`, `FIX-win64-AVX2`, `FIX-win64-native-pgo`) with whole-partition LTO (`-flto=auto -flto-partition=one`), GCC loop/IPA/vector optimizations, synchronized PGO training (`pgo_driver.py`), and `-ffast-math` excluded across all builds; updated engine identification (`0.9.9.17.41-FIX`), live `ada_unit_suites_passed` (`68`) reporting, zip packaging, and consolidated protocol/option documentation in `distribution/README.md`.

Tested
- **Checked Ada 2022 unit & GPRbuild verification:** two-pass validation under `-gnat2022 -gnata -gnatVa -gnato -fstack-check -gnatW8 -gnatwa -O0` across all 68 checked Ada suites (`src/test/test_v0991717_suite.adb`–`test_v0991740_see_eval.adb` plus SEE, evaluation, PST, endgame, time, protocol, representation, and I/O suites), plus `gprbuild -P prechess.gpr` (`debug`, `avx2`, `native`) with zero warnings on new code.
- **Interactive protocol, Perft & release binary matrix:** full `cmd /c distribution\build_uci.bat` clean rebuild and interactive Python suites (`test_uci_protocol_v0991734.py`–`test_uci_protocol_v0991740.py`) across all three Windows x64 release binaries (`universal`, `FIX-win64-AVX2`, `FIX-win64-native-pgo`) verifying `0.9.9.17.41-FIX` identity, all 12 options (full min/max/default sweeps, 14-char `setoption name` safety), 64-bit clocks (`5,000,000,000 ms`), 595 time-boundary sweeps, timed `go ponder`/`ponderhit`, rapid search restarts, abrupt stdin EOF during active search, strict FEN rollback, mate/evaluation perspective signs, F1/F2 preservation, and exact Perft counts (`Startpos D4 = 197,281`, `D5 = 4,865,609`; `Kiwipete D3 = 97,862`, `D4 = 4,085,603`).
- **Tactical & strength benchmarks:** `test/test_positions.py` (`24/24` stored unanimous IDs passed), `G-mirror`, Step 3 unified-eval prototype benchmark and clean reversion per §8.6 gating (`short` 500 games `217/67/216`, `+0.7 Elo`; `long` 40 games `14/7/19`, `-43.7±103.4 Elo`), and Step 4 two-TC `G-SPRT` `Verify_Margin` sweep (`25/50/75/100/125`) confirming `Verify_Margin = 25` over `100` on unseen openings (`200` short games `103/25/72`, `+54.3±37.8 Elo`, `LLR=+0.72`; `60` long games `48/5/7`, `+290.2±97.5 Elo`, `LLR=+1.67`, lifting `G-battery` from `24/33` to `27/33` with `0` baseline losses).

Fixed
- **SEE legality, evaluation mate-band clamping & Black mate perspective (`src/search_integration.adb`, `src/tactical_search.adb`, `src/prechess_uci.adb`):** added `Move_Validation.Is_In_Check (White_Captures)` after `Apply_Trial` on non-en-passant root captures in `See_Gain` so pinned capturers and illegal king captures unwind and return `0` (updating `src/test/test_v09917_see.adb` `[2/7]` to a legal orthogonal pin); clamped `Search_Integration.Evaluate` and `Tactical_Search.Evaluate_White` returns to `-30900 .. 30900` (`-(Mate_Threshold - 100) .. (Mate_Threshold - 100)`) safely outside reserved mate scores (`>= 31000`); and initialized `Search_Is_Mirrored := False` and `Report_For_Black := not Is_White_To_Move` at `Compute_Best_Move` entry so Stage-0 mate-in-1 and Panic early exits report correct side-to-move scores for Black.
- **Board corruption, EP mate escape & search/TT invariants (`src/search_integration.adb`, `src/tactical_search.adb`, `src/move_validation.adb`, `src/tt_table.adb`):** saved the moving piece code before `Apply_Trial` in `Best_Trapped_Infiltrated_Queen_Strike` (Case A) so `Undo_Trial` cannot delete the piece; updated `Move_Validation.En_Passant_Sq` and cleared EP victims via `(Rank_Of(From_Sq), File_Of(To_Sq))` in `Move_Delivers_Checkmate`; enforced FIDE checkmate-before-draw precedence, `Min_Rep_Ply` null-move repetition blocking, depth-1 50-move draw checks (`Cur_Half_Move >= 100` at `Ply > 0`) before `Quiesce`, equal-score tie preservation when `Margin_Cp = 0`, `Verify_Result.PV` initialization, and discarding partial depth iterations on `stop`; removed hardcoded `Rxb6` and Step 2 non-king exact-square patches; guarded `Tactical_Search` against `null` TT dereference or repeated OOM retries with 1 MB `TT_Table` OOM fallback and 64-bit `Effective_Depth`; fixed `Rook_Files` `1..64` bounds, `Set_PV_Move` `Ply < Max_PV_Depth`, and `Update_Rights_After_Move` King flag; and preserved historical 0.9.9.17 bishop-pair, king-safety, rescue-check, phantom-EP, and bounds fixes.
- **Stage-7 blitz starvation (`F1`) & trap-stage veto bound (`F2`) (`src/prechess_uci.adb`, `src/time_management.ads/.adb`):** lowered `Min_Reserve_Alloc_Ms` to `60 ms` (from 400 ms), `Min_Verify_Remaining_Ms` to `20 ms` (from 40 ms), and sub-second Stage-7 budget share to `80%`, paired with `Ensure_Verify_Budget`, initial `isready` verifier TT commitment, and blitz (`<= 250 ms`) lazy `Cost_Of` evaluation so Stage-7 runs reliably at `2 s + 50 ms`; overrode `Chose_Trap` corrections when `Tactical_Search.Verify` proves a `>= Trap_Override_Cp (200)` cp refutation or mate (`<= -Mate_Threshold`).
- **Time management, 64-bit `go` parsing & timed `ponderhit` (`src/time_management.ads/.adb`, `src/prechess_uci.adb`, `src/tactical_search.adb`):** capped increment-heavy budgets (`winc > wtime`) below remaining time minus overhead using integer `Time_Span` / 64-bit arithmetic; bounded tournament overhead subtraction when `Moves_To_Go >= 50`; distinguished explicit `0`-time commands from omitted parameters; enforced combined `go depth` + timed limits together; prevented `Restore_Time_Slice` from clearing `User_Aborted`; replaced `Allocated_Ms > 3_000_000` checks with `Current_Control in Infinite | Fixed_Depth`; replaced 32-bit `Integer` `go` parsing with 64-bit `Try_Parse_Milliseconds` rejecting malformed tokens and clamping negatives to `0`; and preserved timed/depth ponder limits so `ponderhit` transitions cleanly via `Activate_Ponderhit` and refreshes `Current_Budget` per depth inside `Verify`.
- **Strict FEN parsing, rollback & state validation (`src/search_integration.adb`, `src/move_validation.adb`, `src/prechess_uci.adb`):** made `Deserialize_FEN` and `Is_Valid_Position` non-mutating and exception-safe, removed the silent `Full_Mv := 1` fallback, tracked `Current_Full_Move_Number` across all position operations, rejected consecutive spaces in FEN Field 3, pawns on ranks 1/8, adjacent kings (in both `Try_Parse_FEN` and `Is_Valid_Board_State (Deep => True)`), and Ada underscores/signs in FEN counters, trimmed `HT`/`CR`/`LF`, hardened constrained fields with `'Valid` checks and `Repetition_Count_After` `Is_EP` validation, added uppercase promotion support (`Q/R/B/N`) in `Make_Move_UCI`, and added transactional snapshot rollback on invalid FEN or rejected move tokens in `Handle_Position` / `Replay_Moves`.
- **UCI protocol parsing, concurrency & shutdown safety (`src/uci_protocol.ads/.adb`, `src/uci_output.adb`, `src/prechess_uci.adb`, `src/search_integration.ads`, `src/avx2_guard.c`):** fixed the 14-char `"setoption name"` `Constraint_Error` slice check (`Low_Cmd'Length >= 15`), trailing-whitespace command classification (`"  UCI  "`), `"position ... moves"` empty-tail parsing, `go perft -2` accidental search launch (`Perft_Requested`), and unmatched `go searchmoves` fallback (`Pending_Searchmoves_Empty` -> `bestmove 0000`); replaced exception-driven `'Value` parsing with strict decimal/64-bit parsers and clamped all six heuristic spin options to advertised min/max ranges; initialized `Tabuleiro` to `startpos` at startup, removed `id version`, cleared both tables on `Clear Hash`/`ucinewgame`, and updated UCI handshake advertisement to `id name Prechess UCI 0.9.9.17.41-FIX` and `id author Strapasson Jose Lauro, Legacy 0.7.8 & Arthur Matheus, subsequent unofficial fixes`; added `Generation_ID`-fenced `Search_Worker` output, broken-pipe shutdown deadlock protection and exception fences in `Output_Gate`/`Search_Worker`, immediate search cancellation and deadlock-free shutdown on `quit`/EOF/abnormal exit, and `with Atomic, Volatile` visibility on `Trace_Root_Decisions`, `Debug_Mode`, and `Last_Verify_Used`.

### v0.7.9.9 (consolidated release, v0.7.9.1–v0.7.9.9)
Subsequent unofficial version by Arthur Matheus.

Added
- Full legal move generator in `src/move_gen.ads/.adb` supporting castling, en passant, and pawn promotions with perft divide validation.
- Standard draw rule enforcement covering fifty-move limits, threefold repetition, and insufficient material dead positions.
- Multi-bucket transposition table layout in `src/tt_table.ads/.adb` with 4 buckets per cluster and depth-preferred replacement.
- Dual-phase tapered PeSTO piece-square tables in `src/eval_terms.ads/.adb` providing positional tie-breaks across game phases.
- Deep material safety verification chain (`Jogada_Perde_Profunda`) extended up to ply 16 in `src/pprechess2.adb`.
- Root opening-blunder filter and positional safety rules screening known early tactical traps.

Improved
- Move validation speed: verified candidate move legality through direct generation rather than trial execution.
- Move selection among equal material candidates: broke heuristic ties using positional piece placement and central control bonuses.
- Transposition table hit rates: reduced hash collision overwrites through multi-bucket clustering and occupancy tracking (`hashfull`).
- Code modernised across all packages for Ada 2022 language standard compliance.
- Build pipeline reliability: integrated compiler diagnostic checks, automated regression scripts, and clean warnings under `-gnatwa`.

Tested
- Perft verification up to depth 5 across standard benchmark positions (initial position and Kiwipete).
- Unit test suites (`test_draw_rules.adb`, `test_tt_multibucket.adb`, `test_pst_tapered.adb`, `test_hashfull.adb`) passing with zero failures.
- 33-position legacy expected-move battery evaluation verifying move stability against baseline Prechess 0.7.8.

Fixed
- Illegal moves generated in check evasion, absolute pins, and pawn promotion positions.
- Missing draw claims on threefold repetition and fifty-move rule thresholds.
- Early game piece blunders and aimless piece shuffling when material balance remained unchanged.
- Premature overwriting of deep search results in transposition table buffers.
- Late endgame piece misplacement caused by static opening-biased square preferences.

### v0.7.9
Subsequent unofficial version by Arthur Matheus.

Added
- Standard text-based UCI protocol interface in src/prechess_uci.adb.
- FEN position parser and move history tracker in src/search_integration.adb.
- Time management module (src/time_management.adb) supporting fixed movetime, wtime/btime, and increment.

Improved
- Platform independence: converted graphical Windows-only executable to standard console application.
- Architecture: wrapped legacy pprechess2.adb search core with clean modular interfaces.

Tested
- UCI protocol compliance testing with standard GUI front ends (Arena, Cutechess).
- Unit test suite src/test_uci_replay.adb passing.

Fixed
- Single-colour limitation where the legacy engine only played as Black: added board symmetry inversion and colour orientation handling so Prechess plays correctly as both White and Black.
- Time forfeit issues present in legacy xboard interface.
- Move parsing and formatting errors on standard UCI GUIs.

### v0.7.8 (legacy baseline)
Release by original author José Lauro Strapasso.

Added
- Core search and evaluation in `src/pprechess2.adb` implementing a fixed, non-recursive three-ply lookahead over from/to square pairs driven by heuristic evaluation.
- Move-shape validation logic in `src/pvalidade.adb` covering basic piece movements.

Improved
- Graphical presentation and engine communication through Adagraph2000 Windows GUI and rudimentary xboard protocol integration.
- Board coordinate mapping and piece representation for basic engine execution.

Tested
- Baseline engine execution under Windows GUI and xboard environments.
- Basic move generation and lookahead search validation from the opening position.

Fixed
- Baseline legacy release preserving original historical search logic and evaluation routines.
- Move legality checking for pseudo-legal piece advances within the legacy three-ply search structure.

## Architecture after v0.7.8 and why the legacy search was kept

Prechess v0.7.9 through v0.9.9.17.41-FIX kept `src/pprechess2.adb` (the legacy 3-ply trial search and fixed-priority decision cascade) as the core move selector. Replacing that core would discard the original v0.7.8 playing style and introduce unverified changes across legacy heuristics.

Outer modules in `src/` wrap the legacy cascade without altering its internal tiers:

- `src/prechess_uci.adb` runs the UCI loop, `Search_Worker` task, `Search_Control`, and root arbitration pipeline (Stages 0 to 7).
- `src/move_validation.adb` tracks castling rights, en-passant squares, attacked squares, check detection, and FIDE castling legality.
- `src/move_gen.adb` generates strictly legal moves and runs `Perft` and `Perft_Divide`.
- `src/search_integration.adb` handles FEN parsing, Zobrist history, draw detection, static exchange evaluation (`See_Gain`), and root correction helpers.
- `src/tactical_search.adb` runs the Stage-7 iterative-deepening alpha-beta verifier.
- `src/time_management.adb`, `src/tt_table.adb`, and `src/hash.adb` manage 64-bit clocks, the shared multi-bucket transposition table, and Zobrist keys.

All new behaviour operates at the root or as a tie-break, leaving internal cascade decisions unchanged. Castling, en passant, forced-mate vetoes, and Stage-7 verification run at the root, while tapered piece-square tables break ties left open by the cascade.

### Architectural defect and project conclusion

Preserving `src/pprechess2.adb` as the primary move selector sets a ceiling on playing strength. Its unpruned three-ply procedural structure causes exponential node growth if search depth increases. Root heuristics, positional tie-breaks, static exchange checks, and the Stage-7 verifier reduce tactical errors, yet deep oversights persist. Active development has ended because further progress requires replacing the legacy cascade with an alpha-beta negamax search.

Inherited limits from Prechess 0.7.8 remain in the legacy core:

- Deep-chain over-pessimism: `Jogada_Perde_Profunda` (plies 4 to 60, ending in `Sexagesimo_Lance`) flags any move whose opponent ply-3 branch wins material. That over-pessimism pushes open positions into lower cascade tiers without tie-breaks.
- Limited positional evaluation: scoring uses material, tactical threats, and tapered piece-square tie-breaks, so equal-material opening moves follow positional bias instead of opening theory.
- Multi-move quiet traps: slow piece entrapments and preparatory combinations longer than three plies fall outside the legacy horizon.
- Narrow forced-mate veto: root mate checks inspect only checking lines within two engine moves.
- Coupled piece encoding (`P=1`, `B=3`, `N=4`, `R=7`, `Q=20`, `K=999`): `Pvalidade.Validade`, material totals, and cascade comparisons equate value with piece identity. Any scaling change requires rewriting the core while preserving `P < B < N < R < Q < K`.

### Board representation, invariants, and validation

Prechess stores the board in a 1D 64-element row-major mailbox array (`Pvalidade.Tabuleiro : array (1 .. 64) of Integer := [others => 0]`) from `a1 = 1` to `h8 = 64` with no sentinel border (`Square_Index` subtype `1 .. 64`). Each signed integer encodes side and piece type: `0` empty, `±1` pawn, `±3` bishop, `±4` knight, `±7` rook, `±20` queen, and `±999` king.

Derived state lives in `Move_Validation` (`White_Castling_K`, `White_Castling_Q`, `Black_Castling_K`, `Black_Castling_Q`, and `En_Passant_Sq : Optional_Square := 0`). `Search_Integration` tracks `Fifty_Move_Counter`, `Current_Full_Move_Number`, 64-bit Zobrist keys via `Hash`, and non-authoritative `Position_Type` snapshots. Under checked builds, `Move_Validation.Is_Valid_Board_State` and `Search_Integration.Is_Valid_Position` verify piece codes, king counts, castling flags, en-passant squares, non-adjacent kings, `'Valid` ranges, and Zobrist consistency.

### Move generation

`src/move_gen.adb` provides a legal move generator (`Generate_Legal_Moves`) plus `Perft` and `Perft_Divide` diagnostics running in parallel with `Pvalidade.Validade`. `Gen_Pseudo` replaces full `64x64` `Validade` scans with direct ray loops for sliders and offset tables for knights and kings. It also emits single and double pawn pushes, diagonal captures, four promotions (`Q`, `R`, `B`, `N`), en passant, and FIDE castling (`Is_Castle_Legal`).

When the mover is neither king nor en passant, `Generate_Legal_Moves` and `Perft` skip check probes if `not In_Check` and `not Squares_Aligned (King_Sq, From)`. Remaining candidates run through `Make` and `Restore` with `Move_Validation.Is_Square_Attacked` verifying king safety. `Move_Validation.Is_Ray_Clear` inspects at most six intervening squares using precalculated `Ray_Between` geometry.

### Search

Root move selection runs an eight-stage pipeline (`Compute_Best_Move` in `src/prechess_uci.adb`). Before searching, the engine constructs a legal fallback from `Root_Candidates` or a matching `TT_Table` hit and runs `Search_Integration.Is_Draw` (threefold, fivefold, 50-move, 75-move, and dead positions).

Stages 0 to 6 run `Pprechess2`, `Choose_Root_Correction` (gated by `Should_Keep_Legacy_Over_Correction`), castling, en passant, forced-mate vetoes, and `See_Gain` filters.

Stage 7 (`Tactical_Search.Verify`, active when `Verify_Depth > 0`, default `8`) runs iterative-deepening fail-soft principal variation search (`PVS`). For `Requested_Depth = 0`, Stage 7 deepens to `max(Verify_Depth, 12)` when `Remaining >= 2000` ms. It also deepens to `12` when `Own_Eval >= 600` cp and `Budget >= 800` ms. Unbounded searches raise the cap to `20`.

`Verify` overrides the legacy choice only when another legal move gains at least `Verify_Margin` (default `25` cp, or `min(1, Verify_Margin)` with legal promotions). Overriding a `Chose_Trap` move requires a `>= 200` cp (`Trap_Override_Cp`) margin or a proven mate. `Tactical_Search.Search` uses check extensions, null-move pruning (`Depth >= 3` with `Min_Rep_Ply`), late-move reductions, two killers per ply, and MVV-LVA ordering.

`Quiesce` tests stand-pat before generating captures, applies `+200` cp delta pruning, and appends quiet checks (`May_Give_Check`) for the first two plies (`Q_Check_Plies = 2`). Repetition and 50-move checks run before `Quiesce` so drawn horizon nodes score `0`. In panic mode (`Is_Panic_Mode`), `Compute_Best_Move` skips the un-aborted legacy cascade and returns a legal fallback or a bounded shallow `Verify` move.

### Hash tables

`Hash` computes 64-bit Zobrist basis keys at elaboration using SplitMix64 across piece-square pairs, side to move, 4-bit castling rights (`0 .. 15`), and legal en-passant squares (`0 .. 64`). Prechess keeps two independent transposition tables so legacy static scores never overwrite alpha-beta bounds:

- Shared `TT_Table` (`1 .. 4096` MiB, default `128` MiB) stores a power-of-two array of 4-bucket clusters indexed by `(Key and Cluster_Mask) * 4`. `Store_TT` refreshes matching keys on deeper or newer entries, fills empty slots, or evicts the lowest `Effective_Depth = Depth - 4 * (Generation_Now - Entry.Generation)`.
- Private `Tactical_Search` table stores compact 16-byte (`128`-bit, `8`-byte aligned) `TT_Entry` records (`Default_TT_Size = 2**18` entries), resizing lazily on `Clear_TT` after `Set_Hash_MB`. Each entry packs `Key`, 16-bit `Score`, 16-bit `Best_Code`, `Generation`, `Depth`, and `Flag`.

Both `TT_Table.Allocate` and `Tactical_Search.Apply_Hash_Resize` free the prior array before allocating the replacement to avoid double peak memory use. On `Storage_Error`, `TT_Table.Allocate` falls back to `1` MiB (`Min_Size_MB`) and disables (`0` MiB) only if `1` MiB also fails. Under the same fault, `Tactical_Search` reverts to its `2**18`-entry default or disables (`0`) if that fails. Both tables report active-generation `hashfull` per-mille occupancy.

### Time management

Time allocation and stop synchronization run in `src/time_management.ads`, `src/time_management.adb`, `src/prechess_uci.adb`, and `src/tactical_search.adb`.

#### Clock, range, and architecture

Production builds read `Ada.Real_Time.Clock`, while `Use_Fake_Clock`, `Set_Fake_Clock_Ms`, and `Advance_Fake_Clock_Ms` drive deterministic unit tests. Internal time uses 64-bit signed `Milliseconds` and `Nonnegative_Milliseconds` (`0 .. 9_223_372_036_854_775_807` ms) with `Saturating_Add`, `Saturating_Subtract`, `Saturating_Multiply`, and `Clamp`.

`Handle_Go` parses 64-bit parameters into `Go_Time_Input`, and `Compute_Budget` produces `Time_Budget` satisfying `0 <= Soft_Limit_Ms <= Hard_Limit_Ms <= Maximum_Search_Time_Ms`. `Start_Search_64` arms `Stop_State`, `Search_Worker` runs `Compute_Best_Move` and `Tactical_Search.Verify`, and `Tick` polls `Check_Time` before `Execute_Search` emits `bestmove`.

#### Supported UCI time controls and precedence

`Time_Management` classifies every search into one of six `Time_Control_Kind` modes in strict precedence order:

1. `go infinite` or `go ponder` (`Infinite_Search`, `Unbounded = True`).
2. `go movetime` (`Time_Per_Move`).
3. Clock controls (`wtime` or `btime` for the side to move): `Moves_In_Time` when `movestogo > 0`, `Sudden_Death_With_Increment` when increment exceeds `0`, or `Sudden_Death`.
4. `go depth N` or `go nodes N` (`Untimed_Limit`).
5. Bare `go` (`Infinite_Search`).

When depth or node limits pair with timed controls, search stops when the first limit expires. Safety reserve equals `max(50 ms, Remaining_Time * 0.5%)`, `Move Overhead` defaults to `30` ms (`10..500` ms), and `Maximum_Search_Time` equals `max(0, Remaining_Time - Reserve - Move_Overhead)`.

- Sudden death divides `Maximum_Search_Time` by `Default_Estimated_Moves_Left` (`30`) and caps `Soft_Limit_Ms` and `Hard_Limit_Ms` at `Maximum_Search_Time / 4`.
- Sudden death with increment adds `70%` (`Default_Increment_Usage_Pct`) of side-to-move increment, clamping `Soft_Limit_Ms <= 80%` of `Maximum_Search_Time` and `Hard_Limit_Ms <= Maximum_Search_Time`.
- Moves to go divides `Maximum_Search_Time` by `movestogo` scaled to `85%` (`95%` when `movestogo = 1`), clamping `Hard_Limit_Ms <= min(Maximum_Search_Time, 80% * Remaining_Time)`.
- Fixed move time (`go movetime N`) sets `Maximum_Search_Time = Hard_Limit_Ms = max(0, N - Move_Overhead - 20 ms)` (`Fixed_Movetime_Safety_Margin_Ms = 20`). `Soft_Limit_Ms` equals `90%` of `Maximum_Search_Time` when `Maximum_Search_Time >= 100` ms, or `Maximum_Search_Time` below `100` ms.

#### Limits, modes, checks, stops, and ponder

`Adjusted_Soft_Limit_Ms` scales `Soft_Limit_Ms` from `50%` to `200%` (capped at `Hard_Limit_Ms`, bypassed for `Time_Per_Move` and `Panic_Mode`) using best-move stability, score swings, and single-move roots. Before depth `D > 1`, `Should_Start_Next_Iteration` compares elapsed time and estimated cost against the adjusted soft limit. `Tactical_Search.Verify` commits only completed depth iterations and discards partial iterations when `Aborted` becomes `True`.

Emergency mode triggers when `Rem_Ms < 20 * Normal_Target` and `Inc < Target / 2`. It also triggers when `Rem_Ms < 2000`, `movestogo >= 3`, and `Inc < 200`. It scales the normal target to `75%` and polls every `512` nodes.

Panic mode triggers when `Max_Search_Ms < 200` ms with `Inc < 500` ms, or when `Rem_Ms < 2000`, `Max_Search_Ms < 500`, and `Inc < 500`. It caps hard allocation to `5..20` ms (`<= Max_Search_Ms`), skips the legacy cascade, and returns a fallback immediately when `Hard_Limit_Ms = 0`.

Countdown (`Tick`) polls every `256` nodes in panic mode and `512` in emergency mode or when `Hard_Ms <= 200`. Normal searches poll every `2048` nodes, and searches above `10` s poll every `4096`. Protected `Stop_State` records `Stop_Reason_Type` (`No_Stop`, `Soft_Limit_Reached`, `Hard_Limit_Reached`, `Node_Limit_Reached`, `External_Stop`, `New_Position`, `New_Search`, `Quit_Requested`, `Internal_Error`) and mirrors `Abort` to `Search_Aborted` (`Atomic`, `Volatile`). `Restore_Time_Slice` preserves external stop, quit, and node-limit aborts.

`go ponder` runs unbounded (`Unbounded = True`). When timed or bounded parameters accompany `go ponder`, `Search_Control.Clear_Ponder` calls `Time_Management.Activate_Ponderhit` on `ponderhit` without aborting. That call restarts elapsed timing from `ponderhit` arrival and refreshes `Verify` budgets on the next depth, whereas bare `go ponder` stops and prints `bestmove`.

### Protocol support and UCI options

Protocol parsing, output serialization, and lifecycle arbitration run in `src/uci_protocol.ads/.adb`, `src/uci_output.ads/.adb`, and `src/prechess_uci.adb`.

#### Protocol classification

Prechess supports UCI (2006 specification) over single-line ASCII standard input and output. All output passes through protected `UCI_Output.Put_Line_Sync` (with `Search_Integration.Put_Line_Sync` forwarding to the same gate). `Strip_Unknown_Leading_Tokens` removes unrecognized initial tokens, and lines exceeding `65_536` bytes are bounded and drained. Control characters are stripped, and strict decimal parsers reject malformed tokens (`1_000`, `1e3`, trailing text) without raising `Constraint_Error`.

XBoard / CECP is not supported (`NOT APPLICABLE`). Archived 2001–2002 GUI and xboard code stays in `legacy/prechess.adb` and is excluded from `prechess.gpr` and `distribution/build_uci.bat`.

#### UCI handshake and advertised options

Sending `uci` emits engine identity and all 12 unique options before `uciok`:

```text
id name Prechess UCI 0.9.9.17.41-FIX
id author Strapasson Jose Lauro, Legacy 0.7.8 & Arthur Matheus, subsequent unofficial fixes
option name Hash type spin default 128 min 1 max 4096
option name Clear Hash type button
option name Move Overhead type spin default 30 min 10 max 500
option name Castle_Bonus type spin default 80 min 0 max 300
option name Development_Bonus type spin default 40 min 0 max 200
option name Queen_Tempo_Penalty type spin default 60 min 0 max 300
option name Central_Pawn_Bonus type spin default 50 min 0 max 250
option name Defended_Piece_Bonus type spin default 25 min 0 max 150
option name Mobility_Weight type spin default 10 min 0 max 100
option name Trace_Root_Decisions type check default false
option name Verify_Depth type spin default 8 min 0 max 20
option name Verify_Margin type spin default 25 min 0 max 300
uciok
```

#### Supported UCI command and option matrix

Table 1: Supported UCI commands, diagnostic extensions, and unimplemented entries in the active engine.

| Command or option | Status | Behaviour and bounds |
|---|---|---|
| `uci` | SUPPORTED | Emits `id name`, `id author`, 12 options, and `uciok`; safe during active search. |
| `debug on` / `off` | SUPPORTED | Toggles verbose UCI diagnostics, including received-command echo and unknown-option notices. |
| `isready` | SUPPORTED | Commits deferred verifier TT allocation between searches; responds `readyok` immediately during search. |
| `setoption name ... value ...` | SUPPORTED | Case-insensitive matching (`Hash` `1..4096` MiB, `Clear Hash`, `Move Overhead` `10..500` ms, six heuristic spins clamped to advertised min/max, `Trace_Root_Decisions`, `Verify_Depth` `0..20`, `Verify_Margin` `0..300`); ignored with notice during search. |
| `register` | ACKNOWLEDGED | Accepted without blocking (no copy protection). |
| `ucinewgame` | SUPPORTED | Clears both transposition tables and resets root state to `startpos` (ignored during search). |
| `position startpos \| fen ... [moves ...]` | SUPPORTED | Case-sensitive FEN parser with FIDE legality checks and transactional rollback on invalid input; ignored during search. |
| `go` | SUPPORTED | Supports `wtime`, `btime`, `winc`, `binc`, `movestogo`, `movetime`, `depth`, `nodes`, `mate`, `infinite`, `ponder`, `searchmoves`, and `perft`. |
| `stop` | SUPPORTED | Aborts active search via protected `Stop_State` (`Generation_ID` fenced) and outputs `bestmove`. |
| `ponderhit` | SUPPORTED | Switches timed `go ponder` to timed search via `Activate_Ponderhit`, or stops bare `go ponder`. |
| `quit` / EOF | SUPPORTED | Cancels active search, shuts down `Search_Worker`, and exits cleanly. |
| `board`, `moves`, `help` | SUPPORTED (extension) | Non-standard interactive diagnostics routed through `Put_Line_Sync`. |
| `Ponder`, `Threads`, `MultiPV`, `UCI_*` | NOT IMPLEMENTED | Omitted from `uci` options (`NOT APPLICABLE`); single-worker engine (`Threads = 1`), `bestmove` omits `ponder`. |
| Config files, CLI flags, env vars, logs, books, EGTB, NNUE | NOT IMPLEMENTED | Deliberately absent (`NOT APPLICABLE`); runtime configuration arrives via UCI `setoption`. |

Searches run asynchronously inside `Search_Worker` (4 MiB stack) under `Search_Control` with per-search `Generation_ID` fencing and `Search_Lifecycle_State` tracking. Commands such as `uci`, `isready`, `stop`, `ponderhit`, and `quit` respond during search. State-mutating commands (`position`, `setoption`, `ucinewgame`, `board`, and `moves`) print `info string command ignored: search active` while searching. Setting `Verify_Depth` to `0` runs only the legacy cascade pipeline.

## Build, testing, and distribution

Building and testing require Windows x64, GNAT 16.1.0 (Ada 2022 / ISO/IEC 8652:2023), GPRbuild 26.0, and Python 3 with `python-chess`. `distribution\build_uci.bat` auto-detects GNAT from Alire or MSYS2, and all release flags exclude `-ffast-math`.

- Run a checked debug build: `gprbuild -P prechess.gpr -XVARIANT=debug` (`-O0 -g -gnat2022 -gnata -gnatVa -gnato -fstack-check -gnatW8 -gnatwa`).
- Run the release build and gate: `cmd /c distribution\build_uci.bat`. The script compiles three variants and runs 69 Ada unit suites (`-gnat2022 -gnata -gnatVa -gnato -gnatW8 -O0`). It tests all binaries via `src\test\test_uci_protocol_v0991741.py` and runs `test\test_positions.py` when found. It then writes `language_conformance.json` and checksums, and creates the ZIP.
- Run the protocol gate manually: `python src\test\test_uci_protocol_v0991741.py distribution\prechess-0.9.9.17.41-FIX-win64-universal.exe`.
- Run Perft checks manually: pipe `uci`, `isready`, `position startpos`, `go perft <1..6>`, and `quit` into any executable.

Compiler objects, binder files (`b~prechess_uci.adb`, `b~prechess_uci.ads`), `.gcda` profiles, `language_conformance.json`, `prechess-0.9.9.17.41-FIX-build.log`, and `prechess-0.9.9.17.41-FIX-checksums.txt` stay inside `compilation\`. Release deliverables stay in `distribution\`:

- `distribution\prechess-0.9.9.17.41-FIX-win64-universal.exe`: portable x86-64 (`-march=x86-64 -mtune=generic`, LTO, no PGO) for any Windows x64 CPU.
- `distribution\prechess-0.9.9.17.41-FIX-win64-AVX2.exe`: x86-64-v3 optimized build (`-march=x86-64-v3 -mavx2 -mbmi -mbmi2 -mfma -mpopcnt -mtune=haswell`, `SUPER_OPT`, LTO, no PGO) linked with baseline `src\avx2_guard.c`.

CPU compatibility warning: `prechess-0.9.9.17.41-FIX-win64-native-pgo.exe` uses `-march=native` host instructions and faults on incompatible CPUs. Run `universal` or `AVX2` on other machines.

- `distribution\prechess-0.9.9.17.41-FIX-win64-native-pgo.exe`: host-tuned two-pass PGO (`-march=native -mtune=native`, `SUPER_OPT`, LTO, `-fprofile-generate`, `pgo_train.uci`, `-fprofile-use -fprofile-correction`).
- `distribution\prechess-0.9.9.17.41-FIX-win64.zip`: release archive containing the three executables, `README.md`, `license.txt`, `language_conformance.json`, all 29 files in `src\`, and all 79 test files in `src\test\`.

## Source files (detailed)

The active engine comprises 29 files in `src\` (14 `.ads`, 14 `.adb`, `avx2_guard.c`), `prechess.gpr`, `distribution\build_uci.bat`, archived `legacy\prechess.adb`, and 79 test files in `src\test\`.

### Legacy engine (0.7.8-era, preserved)

- `src\pprechess2.ads` / `src\pprechess2.adb`: fixed-priority decision cascade, 3-ply trial search, plies 4 to 60 safety chain (`Jogada_Perde_Profunda`), and tapered PeSTO piece-square tables.
- `legacy\prechess.adb`: archived 2001–2002 graphical and xboard entry point (excluded from builds).
- `src\papresentacao.ads` / `src\papresentacao.adb`: retained Adagraph2000 interface stubs.

### Move generation and validation

- `src\pvalidade.ads` / `src\pvalidade.adb`: legacy pseudo-legal shape checker (`Validade`) and global board array (`Tabuleiro`).
- `src\move_gen.ads` / `src\move_gen.adb`: parallel legal move generator (`Generate_Legal_Moves`), `Perft`, and `Perft_Divide`.
- `src\move_validation.ads` / `src\move_validation.adb`: castling rights, en-passant tracking, attack and check detection, castling legality, and `Ray_Between` geometry.

### Search integration and UCI front end

- `src\uci_output.ads` / `src\uci_output.adb`: single-owner protected `Output_Gate` serializing `Standard_Output` with flush and broken-pipe containment.
- `src\uci_protocol.ads` / `src\uci_protocol.adb`: bounded line normalizer, Latin-1 whitespace handling, strict parsers, `Command_Kind` / `Parse_Error`, and `Generation_ID` / `Search_Lifecycle_State`.
- `src\prechess_uci.adb`: main UCI driver, `Search_Worker` task, `Search_Control`, Stage 0–7 arbitration, diagnostics (`board`, `moves`, `help`), and option clamping.
- `src\search_integration.ads` / `src\search_integration.adb`: FEN parser, `Position_Type` snapshot API, Zobrist history, FIDE draw rules, `See_Gain`, and root correction helpers.
- `src\eval_terms.ads` / `src\eval_terms.adb`: endgame king-corner evaluation, guard network, and hoisted pawn-file and mobility helpers.
- `src\tactical_search.ads` / `src\tactical_search.adb`: Stage-7 iterative-deepening alpha-beta verifier (`Verify`, `Search`, `Quiesce`, 16-byte TT, NMP, LMR, killers, `searchmoves`, `mate`).
- `src\time_management.ads` / `src\time_management.adb`: 64-bit monotonic clock handling, 6-mode `Compute_Budget`, `Move Overhead`, soft/hard scaling, emergency/panic modes, `Stop_State`, `ponderhit`, and fake-clock hooks.
- `prechess.gpr`, `distribution\build_uci.bat`, `src\avx2_guard.c`: GPRbuild manifest (`universal`, `avx2`, `native`, `debug`), 3-variant and PGO release script, and pre-AVX2 CPUID/XGETBV guard.

### Transposition table and hashing

- `src\tt_types.ads`: shared `Hash_Key`, `Score_Type`, `TT_Flag`, `Move_Type`, `TT_Entry`, and `Nodes_Searched` definitions.
- `src\tt_table.ads` / `src\tt_table.adb`: 4-bucket-per-cluster power-of-two transposition table with `Effective_Depth` aging and `Hash_Full_Permille` tracking.
- `src\hash.ads` / `src\hash.adb`: 64-bit SplitMix64 Zobrist keys for pieces, side to move, castling rights, and en-passant squares.

### Unit and protocol test suites (`src\test\`)

`distribution\build_uci.bat` compiles and passes 69 Ada unit suites (`test_draw_rules.adb` through `test_v0991741_quiescence_ada22.adb`) and runs `test_uci_protocol_v0991741.py` across all three release binaries:

- `test_v0991741_quiescence_ada22.adb` and `test_uci_protocol_v0991741.py`: Ada 2022 `No_Obsolescent_Features` audit, sacrificial checking-capture quiescence, double-check evasion, Startpos/Kiwipete Perft, F1/F2 preservation, and `0.9.9.17.41-FIX` identity.
- `test_v0991740_see_eval.adb` and `test_uci_protocol_v0991740.py`: `See_Gain` pin legality, brute-force SEE parity, 18-Queen mate clamping, four-way colour-swap symmetry, and wrong-rook-pawn draw zones.
- `test_v0991739_io_options.adb` and `test_uci_protocol_v0991739.py`: single-owner `UCI_Output`, 14-char `setoption name` guard, option bounds, active-search blocking, and abrupt stdin EOF shutdown.
- `test_v0991738_representation.adb` and `test_uci_protocol_v0991738.py`: Ada 2022 representation invariants, FEN 6-field round-trips, non-mutating deserialization, 100-ply unwind, and Startpos D1..D5 / Kiwipete D1..D4 Perft.
- `test_v0991737_protocol.adb` and `test_uci_protocol_v0991737.py`: bounded normalization, strict 64-bit parsing, 500-iteration deterministic parser fuzzing, >65,536-byte drain, `ponderhit`, `stop`, and `quit`.
- `test_v0991736_time.adb` and `test_uci_protocol_v0991736.py`: 64-bit saturating arithmetic, 595 time-boundary sweeps, stability scaling, emergency/panic modes, `5e9` ms clocks, and fake-clock interruption.
- `test_v0991735_review.adb` and `test_uci_protocol_v0991735.py`: serialize/deserialize round-trips, Fast/Deep `Is_Valid_Position`, 6-position Perft, and 3-seed random unwind.
- `test_v0991734_suite.adb`, `test_v0991734_fixes.adb`, `test_v0991734_step0b.adb`, `test_v0991734_step1.adb`, `test_v0991734_step2.adb`, `test_v0991734_gpt.adb`, `test_v0991734_2f.adb`, `test_v0991734_claude.adb`, and `test_uci_protocol_v0991734.py`: Stage-7 margin tuning, root-guard exemptions, F1/F2 preservation, and colour-mirror regressions.
- `test_v0991717_suite.adb` through `test_v0991733_suite.adb` (17 suites) and `test_v099172_suite.adb` through `test_v099177_tactical.adb` (5 suites): verifier perft, tactical refutations, endgame conversion, and pruning invariants.
- `test_v099171_*.adb` (11 suites), `test_v09917_*.adb` (8 suites), `test_v09917_uci_interactive.py`, and `test_prechess_uc.py`: SEE, en passant, trapped-piece rescue, outpost, fork, hygiene, TT key, and interactive UCI tests.
- `test_v09913_features.adb` through `test_v09916_eval.adb` (4 suites) and core suites (`test_draw_rules.adb`, `test_special_moves.adb`, `test_tt_multibucket.adb`, `test_endgame.adb`, `test_hashfull.adb`, `test_pst_tapered.adb`, `test_uci_replay.adb`, `test_time_management.adb`, `test_diagnostics_and_eval.adb`): FIDE draws, special moves, multi-bucket TT, tapered PeSTO, replay rollback, and time-control boundaries.
