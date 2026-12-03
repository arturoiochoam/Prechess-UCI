-------------------------------------------------------------------------------
--  PRECHESS UCI - V0.9.9.17.38-FIX BOARD & POSITION REPRESENTATION SUITE
--
--  Unit:          Test_V0991738_Representation
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Covers:        REPRESENTATION-ADA2022.md §§4-16
-------------------------------------------------------------------------------

with Ada.Characters.Latin_1;
with Ada.Text_IO;             use Ada.Text_IO;
with Move_Gen;
with Move_Validation;
with Pvalidade;
with Search_Integration;
with Tactical_Search;
with Time_Management;
with TT_Types;                use TT_Types;

procedure Test_V0991738_Representation is
   use type Pvalidade.Board_Array;
   Failures : Natural := 0;

   procedure Check (Label : String; Condition : Boolean) is
   begin
      if Condition then
         Put_Line ("PASS: " & Label);
      else
         Put_Line ("FAIL: " & Label);
         Failures := Failures + 1;
      end if;
   end Check;

   Startpos_FEN : constant String :=
     "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";
   Kiwipete_FEN : constant String :=
     "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1";

   function Sq (F, R : Character) return Integer is
     (Move_Validation.Square_Of
        (Character'Pos (R) - Character'Pos ('1') + 1,
         Character'Pos (F) - Character'Pos ('a') + 1));

begin
   Put_Line ("====================================================================");
   Put_Line ("  Prechess 0.9.9.17.38-FIX - Ada 2022 Representation Audit Suite");
   Put_Line ("====================================================================");

   --  1. Cold startup / default initialization & Reset_Game idempotence
   declare
      All_Valid_Cold : Boolean := True;
      Pos_Empty      : Search_Integration.Position_Type;
   begin
      for S in Pvalidade.Square loop
         if not Pvalidade.Is_Valid_Piece (Pvalidade.Tabuleiro (S)) then
            All_Valid_Cold := False;
         end if;
      end loop;
      Check ("Cold-startup Tabuleiro initialized to valid piece codes", All_Valid_Cold);
      Check ("Default Position_Type initialized cleanly (Fast=False without kings)",
             Pos_Empty.En_Passant_Sq = 0
             and then Pos_Empty.Half_Move_Clock = 0
             and then Pos_Empty.Full_Move_Number = 1
             and then not Search_Integration.Is_Valid_Position (Pos_Empty, Deep => False));
   end;

   --  2. Coordinate boundary & involution checks
   declare
      Coord_Ok : Boolean := True;
   begin
      if Move_Validation.Rank_Of (1) /= 1 or else Move_Validation.File_Of (1) /= 1
        or else Move_Validation.Rank_Of (64) /= 8 or else Move_Validation.File_Of (64) /= 8
        or else Move_Validation.Square_Of (1, 1) /= 1
        or else Move_Validation.Square_Of (8, 8) /= 64
      then
         Coord_Ok := False;
      end if;
      for S in 1 .. 64 loop
         if Move_Validation.Mirror_Square (Move_Validation.Mirror_Square (S)) /= S
           or else Move_Validation.Square_Of
                     (Move_Validation.Rank_Of (S), Move_Validation.File_Of (S)) /= S
         then
            Coord_Ok := False;
         end if;
      end loop;
      Check ("Coordinate conversions 1..64 and Mirror_Square involution exact", Coord_Ok);
   end;

   --  3. Repeated Reset -> Startpos -> Move -> Reset idempotence & Copy independence
   declare
      W1, W2 : Boolean := False;
      P_Init, P_Copy, P_After : Search_Integration.Position_Type;
   begin
      for Cycle in 1 .. 3 loop
         Search_Integration.Reset_Game;
         Check ("Reset/Startpos cycle" & Integer'Image (Cycle),
                Search_Integration.Try_Parse_FEN (Startpos_FEN, W1) and then W1);
         if Cycle = 1 then
            P_Init := Search_Integration.Capture_Position (W1);
         else
            P_Copy := Search_Integration.Capture_Position (W1);
            Check ("Repeated Startpos idempotent cycle" & Integer'Image (Cycle),
                   Search_Integration.Equal_Position_Structural (P_Init, P_Copy));
         end if;
      end loop;

      P_Copy := Search_Integration.Capture_Position (True);
      P_Copy.Board (Sq ('e', '2')) := 0;
      P_Copy.Board (Sq ('e', '4')) := 1;
      P_After := Search_Integration.Capture_Position (True);
      Check ("Mutating copied Position_Type does not alter global position",
             Pvalidade.Tabuleiro (Sq ('e', '2')) = 1
             and then Pvalidade.Tabuleiro (Sq ('e', '4')) = 0
             and then Search_Integration.Equal_Position_Structural (P_Init, P_After));

      Search_Integration.Make_Move_UCI ("e2e4", True, W2);
      Check ("Make_Move_UCI e2e4 applied", W2);
      Search_Integration.Restore_Position (P_Init);
      Check ("Restore_Position restores Startpos cleanly",
             Search_Integration.Equal_Position_Structural
               (P_Init, Search_Integration.Capture_Position (True)));
   end;

   --  4. Exhaustive FEN validation + CRLF + non-mutating Deserialize_FEN + Round-Trip
   declare
      Live_Before, Live_After, Tmp : Search_Integration.Position_Type;
      HC_Before, HC_After          : Integer;
      H1_Before, H1_After          : Hash_Key;
      Applied                      : Boolean;
      CRLF_FEN : constant String :=
        "  " & Kiwipete_FEN & Ada.Characters.Latin_1.HT
        & Ada.Characters.Latin_1.CR & Ada.Characters.Latin_1.LF;
      Bad_List_Ok : Boolean := True;

      procedure Must_Reject (Label, Bad_FEN : String) is
         P_Out : Search_Integration.Position_Type;
      begin
         if Search_Integration.Deserialize_FEN (Bad_FEN, P_Out) then
            Put_Line ("  unexpectedly accepted invalid FEN [" & Label & "]: " & Bad_FEN);
            Bad_List_Ok := False;
         end if;
      end Must_Reject;
   begin
      Search_Integration.Reset_Game;
      Applied := True;
      Applied := Search_Integration.Try_Parse_FEN (Startpos_FEN, Applied);
      Check ("Live Startpos parsed before moves", Applied);
      Search_Integration.Make_Move_UCI ("e2e4", True, Applied);
      Check ("Live 1.e4 applied", Applied);
      Search_Integration.Make_Move_UCI ("e7e5", False, Applied);
      Check ("Live 1...e5 applied", Applied);
      Live_Before := Search_Integration.Capture_Position (True);
      HC_Before   := Search_Integration.History_Count;
      H1_Before   := Search_Integration.History (1);

      Check ("Live Full_Move_Number incremented to 2 after 1.e4 e5",
             Live_Before.Full_Move_Number = 2);

      Check ("Deserialize_FEN accepts CRLF/tab/space wrapped Kiwipete",
             Search_Integration.Deserialize_FEN (CRLF_FEN, Tmp)
             and then Search_Integration.Is_Valid_Position (Tmp, Deep => True)
             and then Search_Integration.Serialize_FEN (Tmp) = Kiwipete_FEN);

      --  Full_Move_Number preserved in round-trip
      Check ("FEN -> Position -> FEN -> Position preserves Full_Move_Number=42",
             Search_Integration.Deserialize_FEN ("4k3/8/8/8/8/8/8/4K3 b - - 17 42", Tmp)
             and then Tmp.Half_Move_Clock = 17
             and then Tmp.Full_Move_Number = 42
             and then Search_Integration.Serialize_FEN (Tmp)
                      = "4k3/8/8/8/8/8/8/4K3 b - - 17 42");

      --  Verify 18 classes of invalid FEN are rejected cleanly
      Must_Reject ("empty", "");
      Must_Reject ("whitespace", "   ");
      Must_Reject ("7 ranks", "4k3/8/8/8/8/8/4K3 w - - 0 1");
      Must_Reject ("9 ranks", "4k3/8/8/8/8/8/8/8/4K3 w - - 0 1");
      Must_Reject ("7 files", "3k3/8/8/8/8/8/8/4K3 w - - 0 1");
      Must_Reject ("digit 9", "4k3/9/8/8/8/8/8/4K3 w - - 0 1");
      Must_Reject ("bad piece", "4k3/8/8/3X4/8/8/8/4K3 w - - 0 1");
      Must_Reject ("missing W king", "4k3/8/8/8/8/8/8/8 w - - 0 1");
      Must_Reject ("duplicate B king", "3kk3/8/8/8/8/8/8/4K3 w - - 0 1");
      Must_Reject ("adjacent kings", "4k3/4K3/8/8/8/8/8/8 w - - 0 1");
      Must_Reject ("white pawn rank 8", "P3k3/8/8/8/8/8/8/4K3 w - - 0 1");
      Must_Reject ("black pawn rank 1", "4k3/8/8/8/8/8/8/4K2p w - - 0 1");
      Must_Reject ("bad side", "4k3/8/8/8/8/8/8/4K3 x - - 0 1");
      Must_Reject ("dup castle", "r3k2r/8/8/8/8/8/8/R3K2R w KK - 0 1");
      Must_Reject ("double space castle", "4k3/8/8/8/8/8/8/4K3 w  - 0 1");
      Must_Reject ("bad ep rank", "4k3/8/8/8/8/8/8/4K3 w - e9 0 1");
      Must_Reject ("missing fullmove", "4k3/8/8/8/8/8/8/4K3 w - - 0");
      Must_Reject ("underscore halfmove", "4k3/8/8/8/8/8/8/4K3 w - - 1_0 1");
      Must_Reject ("plus fullmove", "4k3/8/8/8/8/8/8/4K3 w - - 0 +1");
      Must_Reject ("zero fullmove", "4k3/8/8/8/8/8/8/4K3 w - - 0 0");
      Must_Reject ("overflow halfmove", "4k3/8/8/8/8/8/8/4K3 w - - 9999999999999 1");
      Must_Reject ("extra token", "4k3/8/8/8/8/8/8/4K3 w - - 0 1 extra");
      Must_Reject ("opp in check", "4k3/4Q3/8/8/8/8/8/4K3 w - - 0 1");
      Must_Reject ("non-ASCII", "4k3/8/8/8/8/8/8/4K3 w - - 0 1" & Character'Val (233));
      Check ("All 24 invalid FEN cases rejected safely", Bad_List_Ok);

      Live_After := Search_Integration.Capture_Position (True);
      HC_After   := Search_Integration.History_Count;
      H1_After   := Search_Integration.History (1);
      Check ("Deserialize_FEN never mutates live board or history",
             Search_Integration.Equal_Position_Structural (Live_Before, Live_After)
             and then HC_Before = HC_After and then H1_Before = H1_After);
   end;

   --  5. Deep validator, adjacent king, castling/promotion/rook-capture & semantic EP equality
   declare
      P1, P2, P3 : Search_Integration.Position_Type;
      Ok         : Boolean;
   begin
      --  Pinned horizontal EP capture should normalize to equal semantic EP hash/identity
      Ok := Search_Integration.Deserialize_FEN
        ("4k3/8/8/r2pP2K/8/8/8/8 w - d6 0 1", P1);
      Check ("Pinned horizontal EP FEN loads & validates Deep",
             Ok and then Search_Integration.Is_Valid_Position (P1, Deep => True));
      Ok := Search_Integration.Deserialize_FEN
        ("4k3/8/8/r2pP2K/8/8/8/8 w - - 0 1", P2);
      Check ("Semantic equality normalizes illegal EP to '-'",
             Ok and then P1.Position_Key = P2.Position_Key
             and then Search_Integration.Equal_Position_Semantic (P1, P2)
             and then not Search_Integration.Equal_Position_Structural (P1, P2));

      --  Rook capture clears castling rights cleanly
      Ok := Search_Integration.Deserialize_FEN
        ("r3k2r/8/8/8/8/8/1B6/4K3 w kq - 0 1", P3);
      Check ("Castling setup loaded", Ok);
      Search_Integration.Restore_Position (P3);
      Search_Integration.Make_Move_UCI ("b2h8", True, Ok);
      Check ("Bxh8 clears black kingside castling right while keeping queenside",
             Ok and then not Move_Validation.Black_Castling_K
             and then Move_Validation.Black_Castling_Q
             and then Search_Integration.Is_Valid_Position
                        (Search_Integration.Capture_Position (False), Deep => True));

      --  All 4 promotion & underpromotion types (Q, R, B, N) + capture promotion
      for Pr of String'("qrbn") loop
         Ok := Search_Integration.Deserialize_FEN
           ("k5r1/5P2/8/8/8/8/8/4K3 w - - 0 1", P3);
         if Ok then
            Search_Integration.Restore_Position (P3);
            Search_Integration.Make_Move_UCI ("f7g8" & Pr, True, Ok);
         end if;
         Check ("Capture under/promotion f7g8" & Pr & " succeeds cleanly",
                Ok and then Search_Integration.Is_Valid_Position
                           (Search_Integration.Capture_Position (False), Deep => True));
      end loop;
   end;

   --  6. Flip_Board symmetry involution & dead position / repetition rules
   declare
      P_Before, P_Mid, P_After : Search_Integration.Position_Type;
      Ok : Boolean;
   begin
      Ok := Search_Integration.Deserialize_FEN (Kiwipete_FEN, P_Before);
      Search_Integration.Restore_Position (P_Before);
      Search_Integration.Flip_Board;
      P_Mid := Search_Integration.Capture_Position (False);
      Search_Integration.Flip_Board;
      P_After := Search_Integration.Capture_Position (True);
      Check ("In-place Flip_Board twice restores Kiwipete board bit-for-bit",
             Ok and then P_Mid.Board /= P_Before.Board
             and then P_After.Board = P_Before.Board);

      --  Dead positions: KBB same-color dead vs opposite-color live
      Ok := Search_Integration.Deserialize_FEN ("4k3/8/8/8/8/8/2B1B3/4K3 w - - 0 1", P_Mid);
      Search_Integration.Restore_Position (P_Mid);
      Check ("Same-color KBB vs K recognized as dead position",
             Ok and then Search_Integration.Is_Insufficient_Material);

      Ok := Search_Integration.Deserialize_FEN ("4k3/8/8/8/8/8/2BB4/4K3 w - - 0 1", P_Mid);
      Search_Integration.Restore_Position (P_Mid);
      Check ("Opposite-color KBB vs K recognized as playable (not dead)",
             Ok and then not Search_Integration.Is_Insufficient_Material);
   end;

   --  7. Null-move & aborted Verify must never corrupt History or Board
   declare
      P_Root, P_Post : Search_Integration.Position_Type;
      HC_Root        : Integer;
      V_Res          : Tactical_Search.Verify_Result;
      Ok             : Boolean;
   begin
      Search_Integration.Reset_Game;
      Ok := True;
      Ok := Search_Integration.Try_Parse_FEN (Kiwipete_FEN, Ok);
      Check ("Verify root FEN loaded", Ok);
      P_Root := Search_Integration.Capture_Position (True);
      HC_Root := Search_Integration.History_Count;
      Time_Management.Start_Search
        (WTime => 0, BTime => 0, WInc => 0, BInc => 0,
         Moves_To_Go => 0, Move_Time => 5, Depth => 0,
         Is_White => True, Infinite => False, Move_Time_Given => True);
      V_Res := Tactical_Search.Verify
        (White_To_Move => True, Chosen_From => Sq ('e', '2'),
         Chosen_To => Sq ('a', '6'), Chosen_Promo => 0,
         Budget_Ms => 5, Max_Depth => 10);
      Time_Management.Restore_Time_Slice;
      P_Post := Search_Integration.Capture_Position (True);
      Check ("Tactical_Search.Verify (with NMP) restores board & History cleanly",
             V_Res.Nodes >= 0
             and then Search_Integration.Equal_Position_Structural (P_Root, P_Post)
             and then Search_Integration.History_Count = HC_Root);
   end;

   --  8. Representation layout verification (§5)
   Check ("TT_Types.Hash_Key is 64-bit, TT_Entry size positive",
          TT_Types.Hash_Key'Size = 64
          and then TT_Types.TT_Entry'Size > 0
          and then TT_Types.TT_Entry'Alignment >= 4);

   --  9. 100-ply randomized legal game sequence forward validation & full unwind
   declare
      Rng   : Hash_Key := 16#51F0202611290001#;
      Stack : array (0 .. 100) of Search_Integration.Position_Type;
      Turn  : Boolean;
      Depth : Natural := 0;
      List  : Move_Gen.Move_List;
      Ok    : Boolean;
      All_Ok : Boolean := True;
      Choice : Positive;
   begin
      Search_Integration.Reset_Game;
      Ok := Search_Integration.Deserialize_FEN (Kiwipete_FEN, Stack (0));
      Search_Integration.Restore_Position (Stack (0));
      Turn := Stack (0).White_To_Move;
      for Ply in 1 .. 100 loop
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
            All_Ok := False;
         end if;
      end loop;
      for Ply in reverse 0 .. Depth loop
         Search_Integration.Restore_Position (Stack (Ply));
         if not Search_Integration.Equal_Position_Structural
                  (Stack (Ply), Search_Integration.Capture_Position (Stack (Ply).White_To_Move))
         then
            All_Ok := False;
         end if;
      end loop;
      Check ("100-ply randomized Kiwipete forward+unwind preserves invariants"
             & Integer'Image (Depth) & " plies",
             Ok and then Depth >= 40 and then All_Ok);
   end;

   --  10. Full Required Perft Matrix (§16: Startpos D1..D5, Kiwipete D1..D4)
   declare
      procedure Perft_Assert (Label, FEN : String; D : Natural; Expected : Long_Long_Integer) is
         P, After : Search_Integration.Position_Type;
         N        : Long_Long_Integer;
         Ok       : constant Boolean := Search_Integration.Deserialize_FEN (FEN, P);
      begin
         if not Ok then
            Check (Label & " parse", False);
            return;
         end if;
         Search_Integration.Restore_Position (P);
         N := Move_Gen.Perft (D, P.White_To_Move);
         After := Search_Integration.Capture_Position (P.White_To_Move);
         Check (Label & " D" & Natural'Image (D) & " =" & Long_Long_Integer'Image (N),
                N = Expected and then Search_Integration.Equal_Position_Structural (P, After));
      end Perft_Assert;
   begin
      Perft_Assert ("Startpos", Startpos_FEN, 1, 20);
      Perft_Assert ("Startpos", Startpos_FEN, 2, 400);
      Perft_Assert ("Startpos", Startpos_FEN, 3, 8_902);
      Perft_Assert ("Startpos", Startpos_FEN, 4, 197_281);
      Perft_Assert ("Startpos", Startpos_FEN, 5, 4_865_609);

      Perft_Assert ("Kiwipete", Kiwipete_FEN, 1, 48);
      Perft_Assert ("Kiwipete", Kiwipete_FEN, 2, 2_039);
      Perft_Assert ("Kiwipete", Kiwipete_FEN, 3, 97_862);
      Perft_Assert ("Kiwipete", Kiwipete_FEN, 4, 4_085_603);
   end;

   if Failures = 0 then
      Put_Line ("TEST_V0991738_REPRESENTATION: ALL PASS");
   else
      Put_Line ("TEST_V0991738_REPRESENTATION: FAILED (" & Natural'Image (Failures) & " failures)");
      raise Program_Error;
   end if;
end Test_V0991738_Representation;
