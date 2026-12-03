# Prechess UCI 0.9.9.17.41-FIX

Prechess is an Ada 2022 chess engine combining a preserved three-ply search cascade with FIDE rule validation, UCI handling, and alpha-beta verification.

## Introduction

Originally developed around 2001–2002 as a graphical Windows application (`prechess.adb` with `adagraph2000.dll`), Prechess relied on a custom three-ply heuristic search cascade (`pprechess2.adb`). Version 0.7.9 converted the program into a text-based Universal Chess Interface (UCI) engine (`prechess_uci.adb`). It also added side-to-move orientation handling for White and Black.

Development from 0.7.9 through 0.9.9.17.41-FIX added FIDE rule validation, legal move generation, perft baselines, draw detection, tournament clocks, and a multi-bucket transposition table. Outer layers added tapered piece-square tables, static exchange evaluation (SEE), and an auxiliary alpha-beta verification search (`tactical_search.adb`). All post-0.7.8 extensions operate at the root or as post-search verification, leaving the internal legacy cascade intact.

Because the legacy search cascade relies on unpruned nested procedural loops, deep tactical calculation is bound by its three-ply horizon. Technical details of each release, including tactical vetoes, protocol adjustments, and test suites, appear in the changelog below.

Authorship:

- José Lauro Strapasson wrote the original *Prechess 0.7.8* engine and its search cascade, preserved from 0.7.9 onward
- Arthur Matheus wrote the post-0.7.8 extensions, including the UCI front end, FIDE rules, time management, legal move fixes, Ada 2022 hardening, and verification search

## License

Released under the MIT License — see `distribution/license.txt` (also `license.txt` inside the release archive) for the full text.
Copyright (c) 2026 José Lauro Strapasson and Arthur Matheus.

## Changelog

The sections below document each Prechess release from the 0.7.8 baseline through 0.9.9.17.41-FIX.

### v0.9.9.17.41-FIX (consolidated release, v0.9.9.17.10-FIX–v0.9.9.17.41-FIX)

Subsequent unofficial versions by Arthur Matheus.

Added:

- Stage-7 iterative-deepening negamax verifier (`src/tactical_search.ads/.adb`) with quiescence search, null-move pruning, and late move reductions
- Root arbitration diagnostic labels (`Step 0`) across all 76 `Choose_Root_Correction` call sites and `Step 0b` legacy-keep guards (`Should_Keep_Legacy_Over_Correction`, `Is_Root_Correction_Exempt`, and `Except_Sq` in `Has_Opponent_Double_Attack`)
- Typed UCI parser (`src/uci_protocol.ads/.adb`) separating line normalisation, `Command_Kind`, `Parse_Error`, structured parameter records, and `Search_Lifecycle_State` / `Generation_ID` tracking from engine state mutation
- Single-owner protected I/O package (`src/uci_output.ads/.adb`) with `Output_Gate`, `Put_Line_Sync`, `Flush_Sync`, and broken-pipe `Ada.IO_Exceptions` handling
- Asynchronous `Search_Worker` (4 MiB task stack) processing `stop`, `isready`, `ponderhit`, `debug on|off`, `register`, `go nodes`, `go searchmoves`, and `go mate`
- UCI options add `Verify_Depth` (`0..20`), `Verify_Margin` (`0..300`), `Hash` (`1..4096` MB), `Clear Hash`, and `Move Overhead` (`10..500` ms)
- 64-bit monotonic time management (`src/time_management.ads/.adb`) with `Saturating_Add`, `Saturating_Subtract`, `Saturating_Multiply`, `Clamp`, explicit `Go_Time_Input` flags, and `Time_Budget` postcondition invariants
- Six-mode time classification (`Sudden_Death`, `Sudden_Death_With_Increment`, `Moves_In_Time`, `Time_Per_Move`, `Infinite_Search`, `Untimed_Limit`), protected `Stop_State`, `Adjusted_Soft_Limit_Ms` (`50%..200%`), `Should_Start_Next_Iteration`, and `Fake_Clock` test hooks
- Non-mutating position snapshot and FEN round-trip API (`Position_Type`, `Capture_Position`, `Restore_Position`, `Serialize_FEN`, `Deserialize_FEN`, `Equal_Position_Semantic`, `Equal_Position_Structural`, `Is_Valid_Position`)
- Constrained Ada 2022 subtypes (`Is_Valid_Piece`, `Square_Index`, `Optional_Square`, `Rank_Index`, `File_Index`, `Castling_Mask`, `Is_Valid_Piece_Code`, `Is_Valid_Board_State`) and evaluation postconditions clamped to `-(Mate_Threshold - 100) .. (Mate_Threshold - 100)`
- FIDE Article 9.6 fivefold repetition and 75-move rules alongside dead-position checks (including same-colour multi-bishop endgames such as `KBB vs KB`) in `src/search_integration.adb`
- CPUID and XGETBV startup guard (`src/avx2_guard.c`) checking `avx2`, `bmi`, `bmi2`, `fma`, and `popcnt` before running the AVX2 executable
- Standalone GPRbuild manifest (`prechess.gpr`), 69 Ada unit tests (`test_draw_rules.adb` through `test_v0991741_quiescence_ada22.adb`), Python UCI suites (`test_uci_protocol_v0991734.py`–`test_uci_protocol_v0991741.py`), and `G-battery` gate (`test/test_positions.py`)

Improved:

- Root arbitration in `src/tactical_search.adb` overrides legacy moves when alpha-beta gains at least `Verify_Margin` (default `25` cp, or `Natural'Min (1, Margin_Cp)` with legal promotions)
- Verifier evaluation adds symmetric `-Pass(7)/2` stop-square penalties, uncastled king-file penalties (`-80/+80` cp and `-110/+110` cp without own pawns), `Needs_Attack_Evaluation`, `Needs_Development`, and queenless bishop/rook `Mobility`
- `Move_Gen` replaces `64x64` `Validade` scans with geometric offset/ray generation, aligned-king check-probe bypassing, and `<= 6`-square `Is_Ray_Clear` ray walks
- `Eval_Terms` and `Pprechess2.Positional_Sum` hoist game phase, interpolated weights, and per-file pawn ranks, removing ~31+ redundant 64-square scans per call
- `Tactical_Search` adopts O(1) incremental Zobrist updates, a 16-byte power-of-two table, stand-pat-first quiescence with `May_Give_Check`, irreversible-move history-scan pruning, and in-place `Flip_Board`
- `TT_Table` uses bitmasked lookup and single-pass 4-bucket `Store_TT`
- `Tactical_Search.Tick` scales polling intervals by regime (`256` panic, `512` emergency, `2048` normal, `4096` long above `10` s)
- Panic mode (`Max_Search_Ms < 200` ms with `< 500` ms increment) caps allocation at `5..20` ms (`<= Max_Search_Ms`) and skips the un-aborted legacy cascade
- Ada 2022 updates remove Annex J.5 references, use `[...]` aggregates, initialise board/move arrays, widen `Serialize_FEN` to `160` characters, and constrain `Make_Move` and `Hash` preconditions
- All stdout output routes through `UCI_Output.Put_Line_Sync`, normalising tabs, draining lines past `65,536` bytes, trimming `'Image` spaces, guarding `Search_Worker.Shutdown`, and catching stdin `Ada.IO_Exceptions`
- `src/avx2_guard.c` uses `constructor(101)`, `<unistd.h>` / `_exit(1)`, and dual `stdout`/`stderr` UCI error lines
- `distribution/build_uci.bat` builds three Windows x64 LTO binaries (`universal`, `AVX2`, `native-pgo` without `-ffast-math`), reports live test counts (`69`), and packages the ZIP

Tested:

- Two-pass Ada 2022 checks (`-gnat2022 -gnata -gnatVa -gnato -fstack-check -gnatW8 -gnatwa -O0`) passed all 69 suites and `gprbuild -P prechess.gpr` with zero warnings
- Full `distribution\build_uci.bat` rebuild and `test_uci_protocol_v0991734.py`–`test_uci_protocol_v0991741.py` passed across all three release binaries (`universal`, `FIX-win64-AVX2`, `FIX-win64-native-pgo`)
- Protocol tests verified `0.9.9.17.41-FIX` identity, 12 options, `5,000,000,000` ms clocks, 595 time boundaries, timed `ponderhit`, stdin EOF, and FEN rollback
- Perft and sign checks verified Black/White perspective scores, Startpos `D4` (`197,281`) and `D5` (`4,865,609`), and Kiwipete `D3` (`97,862`) and `D4` (`4,085,603`)
- `test/test_positions.py` passed `24/24` IDs, and Step 4 G-SPRT confirmed `Verify_Margin = 25` over `100` (`+54.3±37.8` Elo short, lifting `G-battery` to `27/33`)

Fixed:

- `See_Gain` (`src/search_integration.adb`) checks `Move_Validation.Is_In_Check` after non-en-passant root captures so pinned capturers and illegal king captures return `0`
- `Evaluate` and `Evaluate_White` clamp scores to `-30900 .. 30900` outside reserved mate scores (`>= 31000`), and `Compute_Best_Move` initialises `Search_Is_Mirrored := False` and `Report_For_Black := not Is_White_To_Move`
- `Best_Trapped_Infiltrated_Queen_Strike` saves the moving piece before `Apply_Trial` so `Undo_Trial` cannot delete it
- `Move_Delivers_Checkmate` updates `En_Passant_Sq` and clears captured en-passant victims at `(Rank_Of(From_Sq), File_Of(To_Sq))`
- `Tactical_Search` enforces FIDE checkmate-before-draw precedence, `Min_Rep_Ply` null-move repetition blocking, depth-1 50-move checks, and `Margin_Cp = 0` tie preservation
- `Tactical_Search` initialises `Verify_Result.PV`, discards partial depths on `stop`, falls back to 1 MB on OOM, and fixes `Rook_Files`, `Set_PV_Move`, and castling-rights bounds
- Stage-7 blitz allocation (`F1`) lowers `Min_Reserve_Alloc_Ms` to `60` ms, `Min_Verify_Remaining_Ms` to `20` ms, and sub-second Stage-7 budget share to `80%`
- `Compute_Best_Move` (`F2`) overrides `Chose_Trap` moves when `Verify` proves a `>= Trap_Override_Cp (200)` cp refutation or mate (`<= -Mate_Threshold`)
- `Time_Management` caps increment-heavy budgets below remaining time minus overhead, bounds overhead at `Moves_To_Go >= 50`, and distinguishes explicit `0`-time limits
- `Time_Management` enforces combined `depth` and clock limits, parses 64-bit `go` tokens without overflow, and restarts `ponderhit` timing via `Activate_Ponderhit`
- `Try_Parse_FEN`, `Is_Valid_Board_State`, `Make_Move_UCI`, and `Handle_Position` enforce non-mutating deserialisation, full-move tracking, rank 1/8 pawn rejection, uppercase promotion suffixes, and snapshot rollback
- `UCI_Protocol` and `UCI_Output` fix the 14-character `setoption name` guard, trailing-whitespace commands, `go perft -2`, and `Pending_Searchmoves_Empty` (`bestmove 0000`)
- `Prechess_UCI` clamps option spins, clears both tables on `Clear Hash`/`ucinewgame`, adds `Generation_ID` fencing, prevents `quit`/EOF deadlocks, and marks shared flags `Atomic`/`Volatile`

### v0.7.9.9 (consolidated release, v0.7.9.1–v0.7.9.9)

Subsequent unofficial version by Arthur Matheus.

Added:

- Full legal move generator in `src/move_gen.ads/.adb` handling castling, en passant, and pawn promotions with perft divide validation
- Standard draw rule enforcement covering fifty-move limits, threefold repetition, and insufficient material dead positions
- Multi-bucket transposition table layout in `src/tt_table.ads/.adb` with 4 buckets per cluster and depth-preferred replacement
- Dual-phase tapered PeSTO piece-square tables in `src/eval_terms.ads/.adb` providing positional tie-breaks across game phases
- Deep material safety verification chain (`Jogada_Perde_Profunda`) extended up to ply 16 in `src/pprechess2.adb`
- Root opening-blunder filter and positional safety rules screening known early tactical traps

Improved:

- Move validation speed: verified candidate move legality through direct generation instead of trial execution
- Move selection among equal material candidates: broke heuristic ties using positional piece placement and central control bonuses
- Transposition table hit rates: reduced hash collision overwrites through multi-bucket clustering and occupancy tracking (`hashfull`)
- Code modernised across all packages for Ada 2022 language standard compliance
- Build pipeline checks: integrated compiler diagnostic flags, automated regression scripts, and zero warnings under `-gnatwa`

Tested:

- Perft verification up to depth 5 across standard benchmark positions (initial position and Kiwipete)
- Unit test files (`test_draw_rules.adb`, `test_tt_multibucket.adb`, `test_pst_tapered.adb`, `test_hashfull.adb`) passing with zero failures
- 33-position expected-move battery evaluation verifying move stability against baseline Prechess 0.7.8

Fixed:

- Illegal moves generated in check evasion, absolute pins, and pawn promotion positions
- Missing draw claims on threefold repetition and fifty-move rule thresholds
- Early game piece blunders and aimless piece shuffling when material balance remained unchanged
- Premature overwriting of deep search results in transposition table buffers
- Late endgame piece misplacement caused by static opening-biased square preferences

### v0.7.9

Subsequent unofficial version by Arthur Matheus.

Added:

- Standard text-based UCI protocol interface in `src/prechess_uci.adb`
- FEN position parser and move history tracker in `src/search_integration.adb`
- Time management module (`src/time_management.adb`) handling fixed movetime, `wtime`/`btime`, and increment

Improved:

- Platform independence: converted graphical Windows-only executable to standard console application
- Architecture: wrapped legacy `pprechess2.adb` search core with modular interfaces

Tested:

- UCI protocol compliance testing with standard GUI front ends (Arena, Cutechess)
- Unit test file `src/test_uci_replay.adb` passing

Fixed:

- Single-colour limitation where the 0.7.8 engine played only as Black: added board symmetry inversion and colour orientation handling for White and Black
- Time forfeit issues found in the 0.7.8 xboard interface
- Move parsing and formatting errors on standard UCI GUIs

### v0.7.8 (legacy baseline)

Release by original author José Lauro Strapasson.

Added:

- Core search and evaluation in `src/pprechess2.adb` implementing a fixed, non-recursive three-ply lookahead over from/to square pairs driven by heuristic evaluation
- Move-shape validation logic in `src/pvalidade.adb` covering basic piece movements

Improved:

- Graphical presentation and engine communication through Adagraph2000 Windows GUI and rudimentary xboard protocol integration
- Board coordinate mapping and piece representation for basic engine execution

Tested:

- Baseline engine execution under Windows GUI and xboard environments
- Basic move generation and lookahead search validation from the opening position

Fixed:

- Baseline release preserving original historical search logic and evaluation routines
- Move legality checking for pseudo-legal piece advances within the legacy three-ply search structure

## Architecture after v0.7.8 and why the legacy search was kept

Prechess v0.7.9 through v0.9.9.17.41-FIX kept `src/pprechess2.adb` (the legacy 3-ply trial search and fixed-priority decision cascade) as the core move selector. Replacing that core would discard the original v0.7.8 playing style and introduce unverified changes across legacy heuristics.

Outer modules in `src/` wrap the legacy cascade without altering its internal tiers:

- `src/prechess_uci.adb` runs the UCI loop, `Search_Worker` task, `Search_Control`, and root arbitration pipeline (Stages 0 to 7)
- `src/move_validation.adb` tracks castling rights, en-passant squares, attacked squares, check detection, and FIDE castling legality
- `src/move_gen.adb` generates strictly legal moves and runs `Perft` and `Perft_Divide`
- `src/search_integration.adb` handles FEN parsing, Zobrist history, draw detection, static exchange evaluation (`See_Gain`), and root correction helpers
- `src/tactical_search.adb` runs the Stage-7 iterative-deepening alpha-beta verifier
- `src/time_management.adb`, `src/tt_table.adb`, and `src/hash.adb` manage 64-bit clocks, the shared multi-bucket transposition table, and Zobrist keys

All new behaviour operates at the root or as a tie-break, leaving internal cascade decisions unchanged. Castling, en passant, forced-mate vetoes, and Stage-7 verification run at the root, while tapered piece-square tables break ties left open by the cascade.

### Architectural defect and project conclusion

Preserving `src/pprechess2.adb` as the primary move selector sets a ceiling on playing strength. Its unpruned three-ply procedural structure causes exponential node growth if search depth increases. Root heuristics, positional tie-breaks, static exchange checks, and the Stage-7 verifier reduce tactical errors, yet deep oversights persist. Active development has ended because further progress requires replacing the legacy cascade with an alpha-beta negamax search.

Inherited limits from Prechess 0.7.8 remain in the legacy core:

- Deep-chain over-pessimism: `Jogada_Perde_Profunda` (plies 4 to 60, ending in `Sexagesimo_Lance`) flags moves whose opponent ply-3 reply wins material, forcing lower-tier fallbacks
- Limited positional evaluation: scoring uses material, tactical threats, and tapered piece-square tie-breaks, so equal-material opening moves follow positional bias instead of opening theory
- Multi-move quiet traps: slow piece entrapments and preparatory combinations longer than three plies fall outside the legacy horizon
- Narrow forced-mate veto: root mate checks inspect only checking lines within two engine moves
- Coupled piece encoding (`P=1`, `B=3`, `N=4`, `R=7`, `Q=20`, `K=999`): `Pvalidade.Validade` and cascade comparisons equate value with piece identity, blocking scaling changes

### Board representation, invariants, and validation

Prechess stores the board in a 1D 64-element row-major mailbox array (`Pvalidade.Tabuleiro : array (1 .. 64) of Integer := [others => 0]`) from `a1 = 1` to `h8 = 64` with no sentinel border (`Square_Index` subtype `1 .. 64`). Each signed integer encodes side and piece type: `0` empty, `±1` pawn, `±3` bishop, `±4` knight, `±7` rook, `±20` queen, and `±999` king.

Derived state lives in `Move_Validation` (`White_Castling_K`, `White_Castling_Q`, `Black_Castling_K`, `Black_Castling_Q`, and `En_Passant_Sq : Optional_Square := 0`). `Search_Integration` tracks `Fifty_Move_Counter`, `Current_Full_Move_Number`, 64-bit Zobrist keys via `Hash`, and non-authoritative `Position_Type` snapshots. Under checked builds, `Move_Validation.Is_Valid_Board_State` and `Search_Integration.Is_Valid_Position` verify piece codes, king counts, castling flags, en-passant squares, non-adjacent kings, `'Valid` ranges, and Zobrist consistency.

### Move generation

`src/move_gen.adb` provides a legal move generator (`Generate_Legal_Moves`) plus `Perft` and `Perft_Divide` diagnostics running in parallel with `Pvalidade.Validade`. `Gen_Pseudo` replaces full `64x64` `Validade` scans with direct ray loops for sliders and offset tables for knights and kings. It also emits single and double pawn pushes, diagonal captures, four promotions (`Q`, `R`, `B`, `N`), en passant, and FIDE castling (`Is_Castle_Legal`).

When the mover is neither king nor en passant, `Generate_Legal_Moves` and `Perft` skip check probes if `not In_Check` and `not Squares_Aligned (King_Sq, From)`. Remaining candidates run through `Make` and `Restore` with `Move_Validation.Is_Square_Attacked` verifying king safety. `Move_Validation.Is_Ray_Clear` inspects at most six intervening squares using precalculated `Ray_Between` geometry.

### FIDE rules, draw rules, insufficient material, and legal moves

FIDE move legality, special rules, draw detection, and dead-position checks run across `src/move_validation.adb`, `src/move_gen.adb`, `src/search_integration.adb`, `src/prechess_uci.adb`, and `src/tactical_search.adb`. `src/pvalidade.adb` (`Validade`) validates only basic piece-movement geometry and deliberately omits castling, en passant, promotions, and king safety.

#### Legal moves, check detection, and board validation

`Move_Gen.Generate_Legal_Moves` tests pseudo-legal candidates via `Make`, `Restore`, and `Move_Validation.Is_Square_Attacked` so no move leaves the mover's king in check. At the root, `Compute_Best_Move` (`src/prechess_uci.adb`) runs an `L2` legality assertion against `Root_Candidates` and falls back to a verified legal move on mismatch.

`Search_Integration.Try_Parse_FEN` rejects pawns on ranks 1 or 8, consecutive spaces in Field 3, adjacent kings, missing or duplicate kings, non-decimal counters, and invalid en-passant squares. `Move_Validation.Is_Valid_Board_State (Deep => True)` also checks pawn counts (`<= 8`), side piece counts (`<= 16`), and castling-right matches on home squares.

During `Handle_Position` and `Replay_Moves`, `Search_Integration.Make_Move_UCI` checks turn colour, piece geometry, castling, en passant, promotions, and post-move `Is_In_Check`. Any invalid FEN string or rejected move token invokes `Rollback_Position` through `Capture_Position` and `Restore_Position` without mutating engine state.

#### Castling

`Move_Validation.Is_Castle_Legal` enforces all FIDE castling conditions before `Move_Gen.Gen_Pseudo`, `Make_Move_UCI`, or root castling logic permits a castle:

- The side to move holds the matching `White_Castling_K`, `White_Castling_Q`, `Black_Castling_K`, or `Black_Castling_Q` flag
- The king occupies `e1` or `e8`, and the chosen rook occupies its home corner (`h1`/`a1` or `h8`/`a8`)
- Transit squares are empty (`f1`/`g1` or `d1`/`c1`/`b1` for White; rank-8 equivalents for Black)
- `Is_Square_Attacked` is false on the king square, crossed square (`f1`/`d1` or `f8`/`d8`), and destination (`g1`/`c1` or `g8`/`c8`), even if `b1`/`b8` is attacked

When castling executes, the king hops two files and `Apply_Castle_Rook_Move` moves the rook to `f1`/`d1` (or `f8`/`d8`). `Update_Rights_After_Move` clears both rights when a king moves, or the matching right when a rook leaves or falls on its home square.

Because `Validade` omits castling, `Best_Castle` and `Compute_Best_Move` (Stages 2a, 4, and `Try_Special_Move_Only`) evaluate legal castling at the root. `Apply_Raw` and `Apply_Scratch` mirror rook hops and rights updates in scratch lines.

#### En passant

Double pawn pushes in `Make_Move_UCI`, `Apply_Scratch`, `Move_Gen.Make`, and `Tactical_Search.Apply_Move` set `Move_Validation.En_Passant_Sq` to the skipped square on rank 3 (White) or rank 6 (Black). Every other move resets `En_Passant_Sq` to `0`.

`Search_Integration.Has_Legal_En_Passant_Capture` checks for an adjacent same-side pawn on rank 5 (White) or rank 4 (Black) and verifies `not Move_Validation.Is_In_Check` after executing the capture. This check excludes horizontal rank pins and other self-checks. `Hash_Ep_For_Repetition` includes `En_Passant_Sq` in `Hash.Compute_Hash` only when `Has_Legal_En_Passant_Capture` returns true, preserving FIDE repetition equivalence.

`Search_Integration.En_Passant_Candidate` feeds Stage 4 and `Try_Special_Move_Only` at the root when `Validade` omits the capture. En-passant execution in `Make_Move_UCI`, `Apply_Raw`, `Move_Gen.Make`, `Move_Delivers_Checkmate`, or `See_Gain` clears the bypassed pawn at `(Rank_Of (From), File_Of (To))`. It also resets the half-move clock to `0`.

#### Promotions and underpromotions

`Move_Gen.Gen_Pseudo`, full-width `Tactical_Search.Gen` (`Captures_Only => False`), and `Make_Move_UCI` encode four promotion pieces: queen (`20`/`q`), rook (`7`/`r`), bishop (`3`/`b`), and knight (`4`/`n`). `Make_Move_UCI` accepts lowercase and uppercase suffixes, rejecting five-character tokens on non-promotions and missing suffixes on last-rank pawn moves.

At the root, the legacy cascade (`pprechess2.adb`) and `Compute_Best_Move`'s helper `Promo_Of` select `20` (queen) automatically for any pawn reaching rank 1 or 8. `pprechess2.Check_Promotion_Threat` also flags opponent and engine promotion threats inside `Analize2` (ply 2).

Stage 7 (`Tactical_Search.Verify`) handles underpromotions during search:

- Full-width search (`Captures_Only => False`) generates all four promotion choices (`20`, `7`, `4`, `3`), whereas quiescence (`Captures_Only => True`) generates queen promotions only
- When a root promotion exists, `Verify` narrows the override margin to `Natural'Min (1, Margin_Cp)` so underpromotions bypass `Verify_Margin`
- When `Verify` replaces the root choice, `Compute_Best_Move` preserves `R.Best.Promo` instead of overwriting it with `Promo_Of`

`Apply_Raw`, `Apply_Scratch`, `Move_Gen.Make`, and `Make_Move_UCI` place the signed promoted piece on the destination square and restore the pawn on unmake.

#### Draw rules

`Search_Integration.Is_Draw` checks five FIDE draws in order: fivefold repetition (`>= 5`), 75-move (`>= 150`), threefold (`>= 3`), 50-move (`>= 100`), and insufficient material. Under FIDE Article 5.2.1, checkmate ends the game immediately on the board. Each repetition and move-count predicate returns `False` when `Is_Current_Position_Checkmate` is true.

`Current_Repetition_Count` scans `History` only across `Integer'Max (1, History_Count - Fifty_Move_Counter) .. History_Count`, because positions before the last pawn move or capture cannot recur. In `Handle_Go`, a root draw prints `info string position is drawn under FIDE rules (repetition, 50-move or dead position); playing on`. The engine still searches when legal moves exist.

At `Ply > 0`, `Tactical_Search.Search` returns `0` when `Cur_Half_Move >= 100` (after checkmate checks) or on a repetition match above `Min_Rep_Ply`. Separately from FIDE repetition history, `pprechess2.adb` keeps `Contagem_Empate` and `Perigo_Empate` for root cascade tie-breaking.

#### Insufficient material

`Search_Integration.Is_Insufficient_Material` implements FIDE Article 5.2.2 dead-position checks. It returns `True` only when no pawns, rooks, or queens remain and no helpmate exists:

- `K vs K` (no knights and no bishops)
- Single `KN vs K` (zero bishops and `White_Knights + Black_Knights = 1`)
- Kings with one or more bishops strictly on squares of the same colour (`not (Seen_Color_0 and Seen_Color_1)`), including same-colour `KBB vs KB`

Combinations permitting a legal helpmate (`KNN vs K`, `KN vs KN`, `KBN vs K`, and opposite-colour `KB vs KB`) return `False`. Separately, `Search_Integration.Endgame_Is_Draw` flags drawn `a`- or `h`-file rook-pawn endgames when the lone defending king holds the promotion corner or adjacent square.

### Search

Root move selection runs an eight-stage pipeline (`Compute_Best_Move` in `src/prechess_uci.adb`). Before searching, the engine builds a legal fallback from `Root_Candidates` or a matching `TT_Table` hit and runs `Search_Integration.Is_Draw`.

Stages 0 to 6 run `Pprechess2`, `Choose_Root_Correction` (gated by `Should_Keep_Legacy_Over_Correction`), castling, en passant, forced-mate vetoes, and `See_Gain` filters.

Stage 7 (`Tactical_Search.Verify`, active when `Verify_Depth > 0`, default `8`) runs iterative-deepening fail-soft principal variation search (`PVS`). For `Requested_Depth = 0`, Stage 7 deepens to `max(Verify_Depth, 12)` when `Remaining >= 2000` ms. It also deepens to `12` when `Own_Eval >= 600` cp and `Budget >= 800` ms, while unbounded searches raise the cap to `20`.

`Verify` overrides the legacy choice only when another legal move gains at least `Verify_Margin` (default `25` cp, or `min(1, Verify_Margin)` with legal promotions). Overriding a `Chose_Trap` move requires a `>= 200` cp (`Trap_Override_Cp`) margin or a proven mate. `Tactical_Search.Search` uses check extensions, null-move pruning (`Depth >= 3` with `Min_Rep_Ply`), late-move reductions, two killers per ply, and MVV-LVA ordering.

`Quiesce` tests stand-pat before generating captures, applies `+200` cp delta pruning, and appends quiet checks (`May_Give_Check`) for the first two plies (`Q_Check_Plies = 2`). Repetition and 50-move checks run before `Quiesce` so drawn horizon nodes score `0`. In panic mode (`Is_Panic_Mode`), `Compute_Best_Move` skips the un-aborted legacy cascade and returns a legal fallback or a bounded shallow `Verify` move.

### Hash tables

`Hash` computes 64-bit Zobrist basis keys at elaboration using SplitMix64 across piece-square pairs, side to move, 4-bit castling rights (`0 .. 15`), and legal en-passant squares (`0 .. 64`). Prechess keeps two independent transposition tables so legacy static scores never overwrite alpha-beta bounds:

- Shared `TT_Table` (`1 .. 4096` MiB, default `128` MiB) stores 4-bucket clusters indexed by `(Key and Cluster_Mask) * 4`, replacing by `Effective_Depth`
- Private `Tactical_Search` TT stores 16-byte aligned entries (`Default_TT_Size = 2**18`), resizing lazily on `Clear_TT` to pack `Key`, `Score`, `Best_Code`, `Generation`, `Depth`, and `Flag`

Both `TT_Table.Allocate` and `Tactical_Search.Apply_Hash_Resize` free the prior array before allocating the replacement to avoid double peak memory use. On `Storage_Error`, `TT_Table.Allocate` falls back to `1` MiB (`Min_Size_MB`) and disables (`0` MiB) only if `1` MiB also fails. Under the same fault, `Tactical_Search` reverts to its `2**18`-entry default or disables (`0`) if that fails. Both tables report active-generation `hashfull` per-mille occupancy.

### Time management

Time allocation and stop synchronisation run in `src/time_management.ads`, `src/time_management.adb`, `src/prechess_uci.adb`, and `src/tactical_search.adb`.

#### Clock, range, and architecture

Production builds read `Ada.Real_Time.Clock`, while `Use_Fake_Clock`, `Set_Fake_Clock_Ms`, and `Advance_Fake_Clock_Ms` drive deterministic unit tests. Internal time uses 64-bit signed `Milliseconds` and `Nonnegative_Milliseconds` (`0 .. 9_223_372_036_854_775_807` ms) with `Saturating_Add`, `Saturating_Subtract`, `Saturating_Multiply`, and `Clamp`.

`Handle_Go` parses 64-bit parameters into `Go_Time_Input`, and `Compute_Budget` produces `Time_Budget` satisfying `0 <= Soft_Limit_Ms <= Hard_Limit_Ms <= Maximum_Search_Time_Ms`. `Start_Search_64` arms `Stop_State`, `Search_Worker` runs `Compute_Best_Move` and `Tactical_Search.Verify`, and `Tick` polls `Check_Time` before `Execute_Search` emits `bestmove`.

#### Supported UCI time controls and precedence

`Time_Management` classifies every search into one of six `Time_Control_Kind` modes in strict precedence order:

1. `go infinite` or `go ponder` (`Infinite_Search`, `Unbounded = True`)
2. `go movetime` (`Time_Per_Move`)
3. Clock controls (`wtime` or `btime`): `Moves_In_Time` when `movestogo > 0`, `Sudden_Death_With_Increment` when increment exceeds `0`, or `Sudden_Death`
4. `go depth N` or `go nodes N` (`Untimed_Limit`)
5. Bare `go` (`Infinite_Search`)

When depth or node limits pair with timed controls, search stops when the first limit expires. Safety reserve equals `max(50 ms, Remaining_Time * 0.5%)`, `Move Overhead` defaults to `30` ms (`10..500` ms), and `Maximum_Search_Time` equals `max(0, Remaining_Time - Reserve - Move_Overhead)`:

- Sudden death divides `Maximum_Search_Time` by `Default_Estimated_Moves_Left` (`30`) and caps `Soft_Limit_Ms` and `Hard_Limit_Ms` at `Maximum_Search_Time / 4`
- Sudden death with increment adds `70%` (`Default_Increment_Usage_Pct`) of side-to-move increment, clamping `Soft_Limit_Ms <= 80%` and `Hard_Limit_Ms <= 100%` of `Maximum_Search_Time`
- Moves to go divides `Maximum_Search_Time` by `movestogo` scaled to `85%` (`95%` when `movestogo = 1`), clamping `Hard_Limit_Ms <= min(Maximum_Search_Time, 80% * Remaining_Time)`
- Fixed move time (`go movetime N`) sets `Hard_Limit_Ms = max(0, N - Move_Overhead - 20 ms)` and `Soft_Limit_Ms` to `90%` (`100%` below `100` ms)

#### Limits, modes, checks, stops, and ponder

`Adjusted_Soft_Limit_Ms` scales `Soft_Limit_Ms` from `50%` to `200%` (capped at `Hard_Limit_Ms`, bypassed for `Time_Per_Move` and `Panic_Mode`) using best-move stability, score swings, and single-move roots. Before depth `D > 1`, `Should_Start_Next_Iteration` compares elapsed time and estimated cost against the adjusted soft limit. `Tactical_Search.Verify` commits only completed depth iterations and discards partial iterations when `Aborted` becomes `True`.

Emergency mode triggers when `Rem_Ms < 20 * Normal_Target` and `Inc < Target / 2`. It also triggers when `Rem_Ms < 2000`, `movestogo >= 3`, and `Inc < 200`. It scales the normal target to `75%` and polls every `512` nodes.

Panic mode triggers when `Max_Search_Ms < 200` ms with `Inc < 500` ms, or when `Rem_Ms < 2000`, `Max_Search_Ms < 500`, and `Inc < 500`. It caps hard allocation to `5..20` ms (`<= Max_Search_Ms`), skips the legacy cascade, and returns a fallback immediately when `Hard_Limit_Ms = 0`.

Countdown (`Tick`) polls every `256` nodes in panic mode and `512` in emergency mode or when `Hard_Ms <= 200`. Normal searches poll every `2048` nodes, and searches above `10` s poll every `4096`. Protected `Stop_State` records `Stop_Reason_Type` (`No_Stop`, `Soft_Limit_Reached`, `Hard_Limit_Reached`, `Node_Limit_Reached`, `External_Stop`, `New_Position`, `New_Search`, `Quit_Requested`, `Internal_Error`) and mirrors `Abort` to `Search_Aborted` (`Atomic`, `Volatile`). `Restore_Time_Slice` preserves external stop, quit, and node-limit aborts.

`go ponder` runs unbounded (`Unbounded = True`). When timed or bounded parameters accompany `go ponder`, `Search_Control.Clear_Ponder` calls `Time_Management.Activate_Ponderhit` on `ponderhit` without aborting. That call restarts elapsed timing from `ponderhit` arrival and refreshes `Verify` budgets on the next depth, whereas bare `go ponder` stops and prints `bestmove`.

### Protocol compliance and UCI options

Protocol parsing, output serialisation, and lifecycle arbitration run in `src/uci_protocol.ads/.adb`, `src/uci_output.ads/.adb`, and `src/prechess_uci.adb`.

#### Protocol classification

Prechess implements UCI (2006 specification) over single-line ASCII standard input and output. All output passes through protected `UCI_Output.Put_Line_Sync` (with `Search_Integration.Put_Line_Sync` forwarding to the same gate). `Strip_Unknown_Leading_Tokens` removes unrecognised initial tokens, and lines exceeding `65_536` bytes are bounded and drained. Control characters are stripped, and strict decimal parsers reject malformed tokens (`1_000`, `1e3`, trailing text) without raising `Constraint_Error`.

XBoard / CECP is not implemented (`NOT APPLICABLE`). Archived 2001–2002 GUI and xboard code stays in `legacy/prechess.adb` and is excluded from `prechess.gpr` and `distribution/build_uci.bat`.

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

#### UCI command and option matrix

Table 1 lists every UCI command, diagnostic extension, and intentionally unimplemented feature in the active engine.

Table 1: Active UCI commands, diagnostic extensions, and unimplemented entries.

| Command or option | Status | Behaviour and bounds |
|---|---|---|
| `uci` | SUPPORTED | Emits `id name`, `id author`, 12 options, and `uciok`; permitted during active search. |
| `debug on` / `off` | SUPPORTED | Toggles verbose UCI diagnostics, including received-command echo and unknown-option notices. |
| `isready` | SUPPORTED | Commits deferred verifier TT allocation between searches; responds `readyok` immediately during search. |
| `setoption name ... value ...` | SUPPORTED | Case-insensitive matching (`Hash` `1..4096` MiB, `Clear Hash`, `Move Overhead` `10..500` ms, six heuristic spins clamped to advertised min/max, `Trace_Root_Decisions`, `Verify_Depth` `0..20`, `Verify_Margin` `0..300`); ignored with notice during search. |
| `register` | ACKNOWLEDGED | Accepted without blocking (no copy protection). |
| `ucinewgame` | SUPPORTED | Clears both transposition tables and resets root state to `startpos` (ignored during search). |
| `position startpos \| fen ... [moves ...]` | SUPPORTED | Case-sensitive FEN parser with FIDE legality checks and transactional rollback on invalid input; ignored during search. |
| `go` | SUPPORTED | Handles `wtime`, `btime`, `winc`, `binc`, `movestogo`, `movetime`, `depth`, `nodes`, `mate`, `infinite`, `ponder`, `searchmoves`, and `perft`. |
| `stop` | SUPPORTED | Aborts active search via protected `Stop_State` (`Generation_ID` fenced) and outputs `bestmove`. |
| `ponderhit` | SUPPORTED | Switches timed `go ponder` to timed search via `Activate_Ponderhit`, or stops bare `go ponder`. |
| `quit` / EOF | SUPPORTED | Cancels active search, shuts down `Search_Worker`, and exits without hanging. |
| `board`, `moves`, `help` | SUPPORTED (extension) | Non-standard interactive diagnostics routed through `Put_Line_Sync`. |
| `Ponder`, `Threads`, `MultiPV`, `UCI_*` | NOT IMPLEMENTED | Omitted from `uci` options (`NOT APPLICABLE`); single-worker engine (`Threads = 1`), `bestmove` omits `ponder`. |
| Config files, CLI flags, env vars, logs, books, EGTB, NNUE | NOT IMPLEMENTED | Deliberately absent (`NOT APPLICABLE`); runtime configuration arrives via UCI `setoption`. |

Searches run asynchronously inside `Search_Worker` (4 MiB task stack) under `Search_Control` with per-search `Generation_ID` fencing and `Search_Lifecycle_State` tracking. Commands such as `uci`, `isready`, `stop`, `ponderhit`, and `quit` respond during search. State-mutating commands (`position`, `setoption`, `ucinewgame`, `board`, and `moves`) print `info string command ignored: search active` while searching. Setting `Verify_Depth` to `0` runs only the legacy cascade pipeline.

## Build, testing, and distribution

Building and testing require Windows x64, GNAT 16.1.0 (Ada 2022 / ISO/IEC 8652:2023), GPRbuild 26.0, and Python 3 with `python-chess`. `distribution\build_uci.bat` auto-detects GNAT from Alire or MSYS2, and all release flags exclude `-ffast-math`.

Common build and verification commands:

- Run a checked debug build: `gprbuild -P prechess.gpr -XVARIANT=debug` (`-O0 -g -gnat2022 -gnata -gnatVa -gnato -fstack-check -gnatW8 -gnatwa`)
- Run the full release build and gate: `cmd /c distribution\build_uci.bat`
- Run the protocol gate manually: `python src\test\test_uci_protocol_v0991741.py distribution\prechess-0.9.9.17.41-FIX-win64-universal.exe`
- Run Perft checks manually: pipe `uci`, `isready`, `position startpos`, `go perft <1..6>`, and `quit` into any executable

Running `cmd /c distribution\build_uci.bat` builds three release variants and passes 69 Ada unit tests. It then runs `src\test\test_uci_protocol_v0991741.py` (and `test\test_positions.py` if found), writes `language_conformance.json` and SHA-256 checksums, and creates the ZIP.

Compiler objects, binder files (`b~prechess_uci.adb`, `b~prechess_uci.ads`), `.gcda` profiles, `language_conformance.json`, `prechess-0.9.9.17.41-FIX-build.log`, and `prechess-0.9.9.17.41-FIX-checksums.txt` stay inside `compilation\`. Release deliverables stay in `distribution\`:

- `distribution\prechess-0.9.9.17.41-FIX-win64-universal.exe`: portable x86-64 (`-march=x86-64 -mtune=generic`, LTO, no PGO) for any Windows x64 CPU
- `distribution\prechess-0.9.9.17.41-FIX-win64-AVX2.exe`: x86-64-v3 build (`-march=x86-64-v3 -mavx2 -mbmi -mbmi2 -mfma -mpopcnt -mtune=haswell`, `SUPER_OPT`, LTO, no PGO) linked with baseline `src\avx2_guard.c`
- `distribution\prechess-0.9.9.17.41-FIX-win64-native-pgo.exe`: host-tuned two-pass PGO (`-march=native -mtune=native`, `SUPER_OPT`, LTO, `-fprofile-generate`, `pgo_train.uci`, `-fprofile-use -fprofile-correction`)
- `distribution\prechess-0.9.9.17.41-FIX-win64.zip`: release archive containing the three executables, `README.md`, `license.txt`, `language_conformance.json`, all 29 files in `src\`, and all 79 test files in `src\test\`

CPU compatibility warning: `prechess-0.9.9.17.41-FIX-win64-native-pgo.exe` uses `-march=native` host instructions and faults on incompatible CPUs. Run `universal` or `AVX2` on other machines.

## Unsupported protocols and engine features

The active Prechess UCI 0.9.9.17.41-FIX engine limits its protocol, pondering, evaluation, and endgame subsystems to classic UCI search and handcrafted Ada rules.

### XBoard and CECP

Prechess implements only the UCI (2006) standard over single-line ASCII standard input and output in `src/prechess_uci.adb` and `src/uci_protocol.adb`. The active binaries contain no XBoard, WinBoard, or Chess Engine Communication Protocol (CECP) parser or state machine. Commands such as `xboard`, `protover`, `force`, `usermove`, `ping`, `memory`, `cores`, `analyze`, and `result` are absent from `src/`. Archived 2001–2002 GUI and WinBoard code remains isolated in `legacy/prechess.adb` and `src/papresentacao.ads` (`Winboard` flag) and is excluded from `prechess.gpr` and `distribution/build_uci.bat`.

### Ponder ON

Prechess does not support permanent brain (`Ponder ON`) for background thinking on the opponent's clock. `Report_Uci_Options` in `src/prechess_uci.adb` omits `option name Ponder type check`, so UCI GUIs cannot enable pondering. `Handle_Setoption` treats `Ponder` as an unknown option, and `Execute_Search` emits `bestmove <move>` (or `bestmove 0000`) without a `ponder <move>` prediction token. While `Ponder ON` is unsupported, `UCI_Protocol`, `Search_Control`, and `Time_Management` accept explicit `go ponder` followed by `stop` or `ponderhit` (`Activate_Ponderhit`) without hanging.

### NNUE

Prechess includes no Efficiently Updatable Neural Network (NNUE) evaluator, incremental feature accumulator, `.nnue` weight loader, or `EvalFile` / `Use NNUE` UCI options. Evaluation in `src/pprechess2.adb`, `src/eval_terms.adb`, `src/search_integration.adb`, and `src/tactical_search.adb` relies exclusively on classical handcrafted terms. Those terms comprise signed piece values, tapered PeSTO piece-square tables, guard-network and mobility scores, king-safety checks, and passed-pawn bonuses.

### Endgame tablebases

Prechess has no endgame tablebase (EGTB) probing for Syzygy (`.rtbw` or `.rtbz`), Nalimov, Gaviota, or Scorpio bitbases. The `uci` handshake exposes no `SyzygyPath`, `SyzygyProbeDepth`, `SyzygyProbeLimit`, or `Syzygy50MoveRule` options. Endgame play relies on algorithmic checks in `src/search_integration.adb` and `src/eval_terms.adb`, including `Is_Insufficient_Material`, `Endgame_Is_Draw`, `Side_Endgame_Bonus_Cp`, and `Best_Endgame_Passed_Pawn_Advance`. Although a Stage 5 comment in `src/search_integration.ads` mentions tablebases, the code uses built-in endgame heuristics without external tablebase files.

## Source files (detailed)

The active engine comprises 29 files in `src\` (14 `.ads`, 14 `.adb`, `avx2_guard.c`), `prechess.gpr`, `distribution\build_uci.bat`, archived `legacy\prechess.adb`, and 79 test files in `src\test\`.

### Legacy engine (0.7.8-era, preserved)

The files below hold the original three-ply cascade and archived interface stubs:

- `src\pprechess2.ads` / `src\pprechess2.adb`: fixed-priority decision cascade, 3-ply trial search, plies 4 to 60 safety chain (`Jogada_Perde_Profunda`), and tapered PeSTO piece-square tables
- `legacy\prechess.adb`: archived 2001–2002 graphical and xboard entry point (excluded from builds)
- `src\papresentacao.ads` / `src\papresentacao.adb`: retained Adagraph2000 interface stubs

### Move generation and validation

These modules implement the mailbox board, FIDE rule checks, and legal move generation:

- `src\pvalidade.ads` / `src\pvalidade.adb`: legacy pseudo-legal shape checker (`Validade`) and global board array (`Tabuleiro`)
- `src\move_gen.ads` / `src\move_gen.adb`: parallel legal move generator (`Generate_Legal_Moves`), `Perft`, and `Perft_Divide`
- `src\move_validation.ads` / `src\move_validation.adb`: castling rights, en-passant tracking, attack and check detection, castling legality, and `Ray_Between` geometry

### Search integration and UCI front end

These packages run root arbitration, protocol parsing, evaluation, verification search, and time management:

- `src\uci_output.ads` / `src\uci_output.adb`: single-owner protected `Output_Gate` serialising `Standard_Output` with flush and broken-pipe containment
- `src\uci_protocol.ads` / `src\uci_protocol.adb`: bounded line normaliser, Latin-1 whitespace handling, strict parsers, `Command_Kind` / `Parse_Error`, and `Generation_ID` / `Search_Lifecycle_State`
- `src\prechess_uci.adb`: main UCI driver, `Search_Worker` task, `Search_Control`, Stage 0–7 arbitration, diagnostics (`board`, `moves`, `help`), and option clamping
- `src\search_integration.ads` / `src\search_integration.adb`: FEN parser, `Position_Type` snapshot API, Zobrist history, FIDE draw rules, `See_Gain`, and root correction helpers
- `src\eval_terms.ads` / `src\eval_terms.adb`: endgame king-corner evaluation, guard network, and hoisted pawn-file and mobility helpers
- `src\tactical_search.ads` / `src\tactical_search.adb`: Stage-7 iterative-deepening alpha-beta verifier (`Verify`, `Search`, `Quiesce`, 16-byte TT, NMP, LMR, killers, `searchmoves`, `mate`)
- `src\time_management.ads` / `src\time_management.adb`: 64-bit monotonic clock handling, 6-mode `Compute_Budget`, `Move Overhead`, soft/hard scaling, emergency/panic modes, `Stop_State`, `ponderhit`, and fake-clock hooks
- `prechess.gpr`, `distribution\build_uci.bat`, `src\avx2_guard.c`: GPRbuild manifest (`universal`, `avx2`, `native`, `debug`), 3-variant and PGO release script, and pre-AVX2 CPUID/XGETBV guard

### Transposition table and hashing

Hashing and transposition storage live in these three modules:

- `src\tt_types.ads`: shared `Hash_Key`, `Score_Type`, `TT_Flag`, `Move_Type`, `TT_Entry`, and `Nodes_Searched` definitions
- `src\tt_table.ads` / `src\tt_table.adb`: 4-bucket-per-cluster power-of-two transposition table with `Effective_Depth` aging and `Hash_Full_Permille` tracking
- `src\hash.ads` / `src\hash.adb`: 64-bit SplitMix64 Zobrist keys for pieces, side to move, castling rights, and en-passant squares

### Unit and protocol test files (`src\test\`)

`distribution\build_uci.bat` compiles and passes 69 Ada unit tests (`test_draw_rules.adb` through `test_v0991741_quiescence_ada22.adb`) and runs `test_uci_protocol_v0991741.py` across all three release binaries:

- `test_v0991741_quiescence_ada22.adb` and `test_uci_protocol_v0991741.py`: Ada 2022 `No_Obsolescent_Features` audit, sacrificial checking-capture quiescence, double-check evasion, Startpos/Kiwipete Perft, F1/F2 preservation, and `0.9.9.17.41-FIX` identity
- `test_v0991740_see_eval.adb` and `test_uci_protocol_v0991740.py`: `See_Gain` pin legality, brute-force SEE parity, 18-Queen mate clamping, four-way colour-swap symmetry, and wrong-rook-pawn draw zones
- `test_v0991739_io_options.adb` and `test_uci_protocol_v0991739.py`: single-owner `UCI_Output`, 14-char `setoption name` guard, option bounds, active-search blocking, and abrupt stdin EOF shutdown
- `test_v0991738_representation.adb` and `test_uci_protocol_v0991738.py`: Ada 2022 representation invariants, FEN 6-field round-trips, non-mutating deserialisation, 100-ply unwind, and Startpos D1..D5 / Kiwipete D1..D4 Perft
- `test_v0991737_protocol.adb` and `test_uci_protocol_v0991737.py`: bounded normalisation, strict 64-bit parsing, 500-iteration deterministic parser fuzzing, >65,536-byte drain, `ponderhit`, `stop`, and `quit`
- `test_v0991736_time.adb` and `test_uci_protocol_v0991736.py`: 64-bit saturating arithmetic, 595 time-boundary sweeps, stability scaling, emergency/panic modes, `5e9` ms clocks, and fake-clock interruption
- `test_v0991735_review.adb` and `test_uci_protocol_v0991735.py`: serialise/deserialise round-trips, Fast/Deep `Is_Valid_Position`, 6-position Perft, and 3-seed random unwind
- `test_v0991734_suite.adb`, `test_v0991734_fixes.adb`, `test_v0991734_step0b.adb`, `test_v0991734_step1.adb`, `test_v0991734_step2.adb`, `test_v0991734_gpt.adb`, `test_v0991734_2f.adb`, `test_v0991734_claude.adb`, and `test_uci_protocol_v0991734.py`: Stage-7 margin tuning, root-guard exemptions, F1/F2 preservation, and colour-mirror regressions
- `test_v0991717_suite.adb` through `test_v0991733_suite.adb` (17 files) and `test_v099172_suite.adb` through `test_v099177_tactical.adb` (5 files): verifier perft, tactical refutations, endgame conversion, and pruning invariants
- `test_v099171_*.adb` (11 files), `test_v09917_*.adb` (8 files), `test_v09917_uci_interactive.py`, and `test_prechess_uc.py`: SEE, en passant, trapped-piece rescue, outpost, fork, hygiene, TT key, and interactive UCI tests
- `test_v09913_features.adb` through `test_v09916_eval.adb` (4 files): search heuristics and evaluation checks
- `test_draw_rules.adb`, `test_special_moves.adb`, `test_tt_multibucket.adb`, `test_endgame.adb`, `test_hashfull.adb`, `test_pst_tapered.adb`, `test_uci_replay.adb`, `test_time_management.adb`, and `test_diagnostics_and_eval.adb`: FIDE draws, special moves, TT, tapered PeSTO, replay rollback, and time-control boundaries
