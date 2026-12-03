-------------------------------------------------------------------------------
--  PRECHESS UCI - V0.9.9.17.35 COMPREHENSIVE CODE-REVIEW & VALIDATION SUITE
--
--  Unit:          Test_V0991735_Review
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Date:          2026
-------------------------------------------------------------------------------

with Ada.Command_Line;
with Ada.Text_IO;        use Ada.Text_IO;
with Hash;
with Eval_Terms;
with Move_Gen;
with Move_Validation;
with Pvalidade;
with Search_Integration;
with Tactical_Search;
with Time_Management;
with TT_Table;
with TT_Types;           use TT_Types;

procedure Test_V0991735_Review is
   use type Pvalidade.Board_Array;
   use type Move_Gen.Move_Rec;
   Failures   : Natural := 0;
   White_Move : Boolean := True;

   procedure Check (Label : String; Condition : Boolean) is
   begin
      if Condition then
         Put_Line ("PASS: " & Label);
      else
         Put_Line ("FAIL: " & Label);
         Failures := Failures + 1;
      end if;
   end Check;

   function Sq (File_Ch, Rank_Ch : Character) return Integer is
     (Move_Validation.Square_Of
        (Character'Pos (Rank_Ch) - Character'Pos ('1') + 1,
         Character'Pos (File_Ch) - Character'Pos ('a') + 1));

   function Same_Position (A, B : Search_Integration.Position_Type) return Boolean is
   begin
      return A.Board = B.Board
        and then A.White_To_Move = B.White_To_Move
        and then A.White_Castling_K = B.White_Castling_K
        and then A.White_Castling_Q = B.White_Castling_Q
        and then A.Black_Castling_K = B.Black_Castling_K
        and then A.Black_Castling_Q = B.Black_Castling_Q
        and then A.En_Passant_Sq = B.En_Passant_Sq
        and then A.Half_Move_Clock = B.Half_Move_Clock
        and then A.Full_Move_Number = B.Full_Move_Number
        and then A.Position_Key = B.Position_Key;
   end Same_Position;

   procedure Test_Round_Trip (Label, FEN : String) is
      P1, P2 : Search_Integration.Position_Type;
      Ok1    : Boolean;
      Ok2    : Boolean;
   begin
      Ok1 := Search_Integration.Deserialize_FEN (FEN, P1);
      Check (Label & " deserialize", Ok1);
      if Ok1 then
         Check (Label & " Is_Valid_Position (Deep)",
                Search_Integration.Is_Valid_Position (P1, Deep => True));
         declare
            Ser : constant String := Search_Integration.Serialize_FEN (P1);
         begin
            Ok2 := Search_Integration.Deserialize_FEN (Ser, P2);
            Check (Label & " serialize/deserialize round-trip (" & Ser & ")",
                   Ok2 and then Same_Position (P1, P2));
         end;
      end if;
   end Test_Round_Trip;

   procedure Test_Make_Unmake_And_Hash (Label, FEN : String) is
      P0, P1, P2 : Search_Integration.Position_Type;
      List       : Move_Gen.Move_List;
      Ok_Load    : constant Boolean := Search_Integration.Deserialize_FEN (FEN, P0);
      All_Ok     : Boolean := Ok_Load;
   begin
      if not Ok_Load then
         Check (Label & " load", False);
         return;
      end if;
      Search_Integration.Restore_Position (P0);
      Move_Gen.Generate_Legal_Moves (P0.White_To_Move, List);
      for I in 1 .. List.N loop
         declare
            M           : Move_Gen.Move_Rec renames List.V (I);
            Recomp_Key  : Hash_Key;
            Ep_Legal    : Integer;
         begin
            Search_Integration.Restore_Position (P0);
            Move_Gen.Make_Move (M.From, M.To, M.Promo, P0.White_To_Move);
            P1 := Search_Integration.Capture_Position (not P0.White_To_Move);
            if not Search_Integration.Is_Valid_Position (P1, Deep => True) then
               Put_Line ("  make invalid on move " & Move_Gen.Move_To_UCI (M));
               All_Ok := False;
            end if;
            Ep_Legal :=
              (if Move_Validation.En_Passant_Sq /= 0
                 and then Search_Integration.Has_Legal_En_Passant_Capture
                            (not P0.White_To_Move, Move_Validation.En_Passant_Sq)
               then Move_Validation.En_Passant_Sq else 0);
            Recomp_Key := Hash.Compute_Hash
              (White_To_Move   => not P0.White_To_Move,
               Ep_Square       => Ep_Legal,
               Castling_Rights => Move_Validation.Castling_Rights_Bits);
            if P1.Position_Key /= Recomp_Key then
               Put_Line ("  hash mismatch on move " & Move_Gen.Move_To_UCI (M));
               All_Ok := False;
            end if;
            Search_Integration.Restore_Position (P0);
            P2 := Search_Integration.Capture_Position (P0.White_To_Move);
            if not Same_Position (P0, P2) then
               Put_Line ("  unmake restore mismatch on move " & Move_Gen.Move_To_UCI (M));
               All_Ok := False;
            end if;
         end;
      end loop;
      Check (Label & " make/unmake & hash invariant across"
             & Integer'Image (List.N) & " legal moves",
             All_Ok and then List.N > 0);
   end Test_Make_Unmake_And_Hash;

begin
   Put_Line ("================================================================");
   Put_Line ("  Prechess 0.9.9.17.35 Code Review Validation & Regression Suite");
   Put_Line ("================================================================");

   --  9.1 Position round-trip tests
   Test_Round_Trip ("Startpos", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1");
   Test_Round_Trip ("Minimal kings", "4k3/8/8/8/8/8/8/4K3 w - - 0 1");
   Test_Round_Trip ("Castling Kq", "r3k2r/8/8/8/8/8/8/R3K2R b Kq - 4 12");
   Test_Round_Trip ("Castling Qk", "r3k2r/8/8/8/8/8/8/R3K2R w Qk - 0 7");
   Test_Round_Trip ("Valid EP", "rnbqkbnr/pppp1ppp/8/4pP2/8/8/PPPPP1PP/RNBQKBNR w KQkq e6 0 3");
   Test_Round_Trip ("Promotion/pin/check", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1");
   Test_Round_Trip ("High halfmove 149", "4k3/8/8/8/8/8/R7/4K3 b - - 149 95");

   --  5 Validator negative checks (must NOT mutate caller Position)
   declare
      Bad : Search_Integration.Position_Type;
      Ok  : Boolean;
   begin
      Ok := Search_Integration.Deserialize_FEN
        ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", Bad);
      Check ("Baseline pos valid", Ok and then Search_Integration.Is_Valid_Position (Bad, Deep => True));

      -- Corrupt key -> Deep rejects, Fast still True
      Bad.Position_Key := Bad.Position_Key xor 16#1234#;
      Check ("Deep validator rejects wrong Zobrist key",
             Search_Integration.Is_Valid_Position (Bad, Deep => False)
             and then not Search_Integration.Is_Valid_Position (Bad, Deep => True));

      -- Corrupt board pawn on rank 8
      Ok := Search_Integration.Deserialize_FEN
        ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", Bad);
      Bad.Board (64) := 1; -- White pawn on h8
      Check ("Deep validator rejects pawn on rank 8",
             not Search_Integration.Is_Valid_Position (Bad, Deep => True));

      -- Invalid piece code 42 -> Fast rejects
      Bad.Board (64) := 42;
      Check ("Fast validator rejects invalid piece code 42",
             not Search_Integration.Is_Valid_Position (Bad, Deep => False));

      -- Phantom castling rights without rook
      Ok := Search_Integration.Deserialize_FEN ("4k3/8/8/8/8/8/8/4K3 w KQ - 0 1", Bad);
      Check ("Deserialize phantom castling returns Deep=False",
             Ok and then Search_Integration.Is_Valid_Position (Bad, Deep => False)
             and then not Search_Integration.Is_Valid_Position (Bad, Deep => True));

      -- Missing king
      Bad.Board (5) := 0;
      Check ("Fast validator rejects missing White king",
             not Search_Integration.Is_Valid_Position (Bad, Deep => False));
   end;

   --  9.2 & 9.4 Make/unmake identity + incremental/recomputed Zobrist key parity
   Test_Make_Unmake_And_Hash ("Startpos", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1");
   Test_Make_Unmake_And_Hash ("Kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1");
   Test_Make_Unmake_And_Hash ("Promo/Underpromo", "n1n5/PPPk4/8/8/8/8/4Kppp/5N1N b - - 0 1");
   Test_Make_Unmake_And_Hash ("EP Discovered Pin", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1");

   --  9.3 Extended Perft suite
   declare
      procedure Perft_Check (Name, FEN : String; D : Natural; Expected : Long_Long_Integer) is
         P, After : Search_Integration.Position_Type;
         N        : Long_Long_Integer;
      begin
         if Search_Integration.Deserialize_FEN (FEN, P) then
            Search_Integration.Restore_Position (P);
            N := Move_Gen.Perft (D, P.White_To_Move);
            After := Search_Integration.Capture_Position (P.White_To_Move);
            After.Full_Move_Number := P.Full_Move_Number;
            Check (Name & " perft(" & Natural'Image (D) & ") ="
                   & Long_Long_Integer'Image (N),
                   N = Expected and then Same_Position (P, After));
         else
            Check (Name & " parse", False);
         end if;
      end Perft_Check;
   begin
      Perft_Check ("Startpos", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", 4, 197_281);
      Perft_Check ("Kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97_862);
      Perft_Check ("Pos3 EP", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 4, 43_238);
      Perft_Check ("Pos4 Promo", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9_467);
      Perft_Check ("Pos5 Edwards", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62_379);
      --  Pinned horizontal EP capture must be illegal: 1...d5 2.dxe6+ avoids exposed check only if legal
      Perft_Check ("Horizontal EP pin", "8/3p4/8/K2P3r/8/8/8/4k3 b - - 0 1", 2, 87);
   end;

   --  9.5 Deterministic randomized move-sequence stress test (3 seeds x 20 plies)
   declare
      Seeds : constant array (1 .. 3) of Hash_Key :=
        [16#123456789ABCDEF1#, 16#CAFEBABE1337BEEF#, 16#0F0E0D0C0B0A0908#];
      function Stress_FEN (Idx : Positive) return String is
        (case Idx is
            when 1 => "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
            when 2 => "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
            when others => "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1");
   begin
      for S_Idx in 1 .. 3 loop
         declare
            Rng    : Hash_Key := Seeds (S_Idx);
            Stack  : array (0 .. 20) of Search_Integration.Position_Type;
            Depth  : Natural := 0;
            Turn   : Boolean;
            List   : Move_Gen.Move_List;
            Ok_All : Boolean := True;
            Choice : Positive;
         begin
            if Search_Integration.Deserialize_FEN (Stress_FEN (S_Idx), Stack (0)) then
               Search_Integration.Restore_Position (Stack (0));
               Turn := Stack (0).White_To_Move;
               for Ply in 1 .. 20 loop
                  Move_Gen.Generate_Legal_Moves (Turn, List);
                  exit when List.N = 0;
                  Rng := Rng * 6364136223846793005 + 1442695040888963407;
                  Choice := Integer ((Rng / Hash_Key'(2**32)) mod Hash_Key (List.N)) + 1;
                  Move_Gen.Make_Move
                    (List.V (Choice).From, List.V (Choice).To, List.V (Choice).Promo, Turn);
                  Turn := not Turn;
                  Depth := Ply;
                  Stack (Ply) := Search_Integration.Capture_Position (Turn);
                  if not Search_Integration.Is_Valid_Position (Stack (Ply), Deep => True) then
                     Ok_All := False;
                  end if;
               end loop;
               for Ply in reverse 0 .. Depth - 1 loop
                  Search_Integration.Restore_Position (Stack (Ply));
                  if not Same_Position (Stack (Ply), Search_Integration.Capture_Position (Stack (Ply).White_To_Move))
                    or else not Search_Integration.Is_Valid_Position (Stack (Ply), Deep => True)
                  then
                     Ok_All := False;
                  end if;
               end loop;
               Check ("Random stress seed" & Integer'Image (S_Idx) & " (" & Integer'Image (Depth) & " plies + unwind)",
                      Ok_All and then Same_Position (Stack (0), Search_Integration.Capture_Position (Stack (0).White_To_Move)));
            else
               Check ("Random stress load", False);
            end if;
         end;
      end loop;
   end;

   --  Fix C1: Best_Trapped_Infiltrated_Queen_Strike Case A must NOT delete attacker
   declare
      Found : Boolean;
      F_Sq, T_Sq : Integer;
      Before_Board : Pvalidade.Board_Array;
   begin
      Search_Integration.Reset_Game;
      Check ("Load C1 Kd2/Nc3/Pe2/Qf2/Bb4/Ra4 FEN",
             Search_Integration.Try_Parse_FEN
               ("4k3/8/8/8/Rb6/2N5/3KPq2/8 w - - 0 1", White_Move));
      Before_Board := Pvalidade.Tabuleiro;
      Search_Integration.Best_Trapped_Infiltrated_Queen_Strike (True, Found, F_Sq, T_Sq);
      Check ("C1 Best_Trapped_Infiltrated_Queen_Strike finds Rxb4 and preserves board",
             Found and then F_Sq = Sq ('a', '4') and then T_Sq = Sq ('b', '4')
             and then Pvalidade.Tabuleiro = Before_Board);

      -- Also verify Case A when Capture is ILLEGAL (Qf2 checks Kd2) leaves Ra4 intact!
      Search_Integration.Reset_Game;
      Check ("Load C1 illegal-capture FEN",
             Search_Integration.Try_Parse_FEN
               ("4k3/8/8/8/Rb6/2N5/3K1q2/8 w - - 0 1", White_Move));
      Before_Board := Pvalidade.Tabuleiro;
      Search_Integration.Best_Trapped_Infiltrated_Queen_Strike (True, Found, F_Sq, T_Sq);
      Check ("C1 illegal Rxb4 leaves Ra4 untouched (not deleted)",
             (not Found) and then Pvalidade.Tabuleiro = Before_Board);
   end;

   --  Fix C2: Time Management tournament Moves_To_Go >= 50, movetime 0, wtime 0, stop/slice race
   declare
      use type Time_Management.Time_Control_Type;
   begin
      Time_Management.Start_Search
        (WTime => 3_600_000, BTime => 3_600_000, WInc => 0, BInc => 0,
         Moves_To_Go => 60, Move_Time => 0, Depth => 0,
         Is_White => True, Infinite => False, Clock_Given => True);
      Check ("C2 Tournament Moves_To_Go=60 avoids 1ms collapse (>= 25s)",
             Time_Management.Current_Control = Time_Management.Tournament
             and then Time_Management.Allocated_Ms >= 25_000);

      Time_Management.Start_Search
        (0, 0, 0, 0, 0, 0, 0, True, False, Move_Time_Given => True);
      Check ("C2 Explicit movetime 0 allocates safe 0ms Time_Per_Move budget",
             Time_Management.Current_Control = Time_Management.Time_Per_Move
             and then Time_Management.Allocated_Ms = 0);

      Time_Management.Start_Search
        (0, 0, 0, 0, 0, 0, 0, True, False, Clock_Given => True);
      Check ("C2 Explicit wtime 0 btime 0 allocates safe 0ms All_In budget",
             Time_Management.Current_Control = Time_Management.All_In
             and then Time_Management.Allocated_Ms = 0);

      Time_Management.Start_Search (0, 0, 0, 0, 0, 100, 0, True, False);
      Time_Management.Reserve_Time_Slice (50);
      Time_Management.Stop_Search;
      Time_Management.Restore_Time_Slice;
      Check ("C2 Stop_Search survives Restore_Time_Slice without race wipeout",
             Time_Management.Search_Aborted);
   end;

   --  Fix C3: Move_Delivers_Checkmate handles check with ONLY legal EP escape
   declare
      Deliv : Boolean;
   begin
      Search_Integration.Reset_Game;
      Check ("Load C3 EP-only escape FEN",
             Search_Integration.Try_Parse_FEN
               ("4Q3/8/pp6/k7/2p5/2N5/1P6/1R1K4 w - - 0 1", White_Move));
      Deliv := Search_Integration.Move_Delivers_Checkmate
        (White_To_Move => True, From_Sq => Sq ('b', '2'), To_Sq => Sq ('b', '4'), Promo => 0);
      Check ("C3 Move_Delivers_Checkmate updates EP (c4xb3 escapes -> False)", not Deliv);
   end;

   --  Fix C4 & C5: TT_Table Effective_Depth large generation diff & Eval_Terms >= 18 rooks
   declare
      Ent : TT_Entry;
   begin
      TT_Table.Resize_TT (1);
      Ent := (Occupied => True, Key => 12345, Depth => 5, Score => 10, Flag => Exact,
              Best => (1, 2, 0), Generation => 1);
      TT_Table.Store_TT (12345, 5, 10, Exact, (1, 2, 0));
      Check ("C4 TT_Table stores & probes cleanly", TT_Table.Probe_TT (12345, Ent) and then Ent.Depth = 5);

      Pvalidade.Tabuleiro := [others => 0];
      Pvalidade.Tabuleiro (5)  := 999;
      Pvalidade.Tabuleiro (61) := -999;
      for S in 9 .. 26 loop
         Pvalidade.Tabuleiro (S) := 7; -- 18 White rooks
      end loop;
      declare
         Dummy_Score : constant Integer := Eval_Terms.Rook_Files;
      begin
         Check ("C5 Eval_Terms.Rook_Files handles >16 rooks without Constraint_Error",
                Dummy_Score >= 0);
      end;
   end;

   --  Fix C8 & 9.6 Search regression (depth-1 50-move, state restoration, legal PV, determinism)
   declare
      P_Before, P_After : Search_Integration.Position_Type;
      R1, R2            : Tactical_Search.Verify_Result;
      List              : Move_Gen.Move_List;
      PV_Legal          : Boolean := False;
   begin
      Check ("Load 99-ply FEN",
             Search_Integration.Deserialize_FEN ("4k3/8/8/Q7/8/8/8/4K3 w - - 99 60", P_Before));
      Search_Integration.Restore_Position (P_Before);
      Tactical_Search.Clear_TT;
      Time_Management.Start_Search (0, 0, 0, 0, 0, 0, 1, True, False);
      R1 := Tactical_Search.Verify (True, Sq ('a', '5'), Sq ('a', '6'), 0, 2000, Max_Depth => 1);
      Check ("C8 Depth-1 Search detects 50-move draw (=0 cp)",
             R1.Valid and then R1.Chosen_Score = 0);

      -- Determinism & state restoration on Kiwipete depth 4
      Check ("Load Kiwipete",
             Search_Integration.Deserialize_FEN
               ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", P_Before));
      Search_Integration.Restore_Position (P_Before);
      Tactical_Search.Clear_TT;
      Time_Management.Start_Search (0, 0, 0, 0, 0, 0, 4, True, False);
      R1 := Tactical_Search.Verify (True, Sq ('d', '5'), Sq ('e', '6'), 0, 10_000, Max_Depth => 4);
      P_After := Search_Integration.Capture_Position (True);

      Search_Integration.Restore_Position (P_Before);
      Tactical_Search.Clear_TT;
      Time_Management.Start_Search (0, 0, 0, 0, 0, 0, 4, True, False);
      R2 := Tactical_Search.Verify (True, Sq ('d', '5'), Sq ('e', '6'), 0, 10_000, Max_Depth => 4);

      Move_Gen.Generate_Legal_Moves (True, List);
      for I in 1 .. List.N loop
         if List.V (I) = R1.Best then
            PV_Legal := True;
            exit;
         end if;
      end loop;

      Check ("9.6 Verify restores exact board/flags/hash",
             Same_Position (P_Before, P_After));
      Check ("9.6 Verify single-thread fixed depth deterministic",
             R1.Valid and then R2.Valid
             and then R1.Best = R2.Best and then R1.Best_Score = R2.Best_Score);
      Check ("9.6 Verify returned move is strictly legal", PV_Legal);
   end;

   New_Line;
   if Failures = 0 then
      Put_Line ("TEST_V0991735_REVIEW: ALL PASS");
   else
      Put_Line ("TEST_V0991735_REVIEW: FAIL (" & Natural'Image (Failures) & ")");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Test_V0991735_Review;
