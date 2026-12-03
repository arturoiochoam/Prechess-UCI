-------------------------------------------------------------------------------
--  Unit Suite 68: SEE & Evaluation Function Ada 2022 Audit Suite
--  Target: Prechess UCI 0.9.9.17.40-FIX
-------------------------------------------------------------------------------
with Ada.Text_IO;
with Eval_Terms;
with Move_Gen;
with Move_Validation;
with Pprechess2;
with Pvalidade;
with Search_Integration;
with Tactical_Search;
with UCI_Protocol;

procedure Test_V0991740_See_Eval is
   Passed : Natural := 0;
   Failed : Natural := 0;

   procedure Check (Name : String; Cond : Boolean) is
   begin
      if Cond then
         Passed := Passed + 1;
      else
         Failed := Failed + 1;
         Ada.Text_IO.Put_Line ("FAIL: " & Name);
      end if;
   end Check;

   function Sq (Rank, File : Integer) return Integer is
     ((Rank - 1) * 8 + File);

   function Load_FEN (FEN : String) return Boolean is
      Dummy_White : Boolean := True;
   begin
      Search_Integration.Reset_Game;
      return Search_Integration.Try_Parse_FEN
        (FEN, Dummy_White, Check_Opponent_In_Check => False);
   end Load_FEN;

   --  Independent brute-force legal capture-sequence solver on target square
   --  `Target_Sq` for comparison against Search_Integration.See_Gain
   --  (standing pat allowed after root move, capped at depth 6, using
   --   Move_Gen legal move generator with Promote_To = Q=20).
   function BF_Cont (Side_White : Boolean; Target_Sq : Integer; Depth : Natural) return Integer is
      List : Move_Gen.Move_List;
      Snap : Search_Integration.Position_Type;
      Best : Integer := 0;
      Gain : Integer;
      Val  : Integer;
   begin
      if Depth > 6 then
         return 0;
      end if;
      Move_Gen.Generate_Legal_Moves (Side_White, List);
      for I in 1 .. List.N loop
         if List.V (I).To = Target_Sq
           and then (List.V (I).Promo = 0 or else List.V (I).Promo = 20)
         then
            declare
               Victim : constant Integer := Pvalidade.Tabuleiro (Target_Sq);
            begin
               if Victim /= 0 then
                  Gain := Search_Integration.Raw_Piece_Value_Cp (abs Victim);
                  if List.V (I).Promo = 20 then
                     Gain := Gain + 800;
                  end if;
                  Snap := Search_Integration.Capture_Position (Side_White);
                  Move_Gen.Make_Move
                    (List.V (I).From, List.V (I).To, List.V (I).Promo, Side_White);
                  Val := Gain - BF_Cont (not Side_White, Target_Sq, Depth + 1);
                  Search_Integration.Restore_Position (Snap);
                  if Val > Best then
                     Best := Val;
                  end if;
               end if;
            end;
         end if;
      end loop;
      return Best;
   end BF_Cont;

   function Brute_Force_SEE
     (White_Captures : Boolean;
      From_Sq        : Integer;
      To_Sq          : Integer;
      Promo          : Integer := 0) return Integer
   is
      List  : Move_Gen.Move_List;
      Snap  : Search_Integration.Position_Type;
      Found : Boolean := False;
      Init  : Integer := 0;
      Reply : Integer := 0;
      Vic   : Integer;
      Moved : Integer;
   begin
      Move_Gen.Generate_Legal_Moves (White_Captures, List);
      for I in 1 .. List.N loop
         if List.V (I).From = From_Sq
           and then List.V (I).To = To_Sq
           and then List.V (I).Promo = Promo
         then
            Found := True;
            exit;
         end if;
      end loop;
      if not Found then
         return 0;
      end if;

      Moved := Pvalidade.Tabuleiro (From_Sq);
      Vic   := Pvalidade.Tabuleiro (To_Sq);
      if Vic = 0 and then abs Moved = 1
        and then Move_Validation.File_Of (From_Sq) /= Move_Validation.File_Of (To_Sq)
      then
         Init := 100; -- en passant capture
      elsif Vic = 0 then
         return 0;    -- quiet move
      else
         Init := Search_Integration.Raw_Piece_Value_Cp (abs Vic);
      end if;

      if Promo = 20 then
         Init := Init + 800;
      end if;

      Snap := Search_Integration.Capture_Position (White_Captures);
      Move_Gen.Make_Move (From_Sq, To_Sq, Promo, White_Captures);
      Reply := BF_Cont (not White_Captures, To_Sq, 1);
      Search_Integration.Restore_Position (Snap);
      return Init - Reply;
   end Brute_Force_SEE;

   procedure Check_SEE_Parity
     (Label          : String;
      FEN            : String;
      White_Captures : Boolean;
      From_Sq        : Integer;
      To_Sq          : Integer;
      Expected       : Integer;
      Promo          : Integer := 0)
   is
      Before, After : Search_Integration.Position_Type;
      S_Eng, S_BF   : Integer;
      Loaded        : Boolean;
   begin
      Loaded := Load_FEN (FEN);
      Check (Label & " (FEN loaded)", Loaded);
      Before := Search_Integration.Capture_Position (White_Captures);
      S_Eng  := Search_Integration.See_Gain (White_Captures, From_Sq, To_Sq);
      S_BF   := Brute_Force_SEE (White_Captures, From_Sq, To_Sq, Promo);
      After  := Search_Integration.Capture_Position (White_Captures);
      Check (Label & " exact value", S_Eng = Expected);
      Check (Label & " matches brute-force SEE", S_Eng = S_BF);
      Check (Label & " preserves position invariants",
             Search_Integration.Equal_Position_Structural (Before, After));
   end Check_SEE_Parity;

   procedure Check_Symmetry (Label, FEN_A, FEN_B : String) is
      Ok_A, Ok_B   : Boolean;
      E1_A, E1_B   : Integer;
      E2_A, E2_B   : Integer;
      EP_A, EP_B   : Integer;
      ED_A, ED_B   : Integer;
      ER_A, ER_B   : Integer;
      EK_A, EK_B   : Integer;
      PS_A, PS_B   : Integer;
      Before, After : Search_Integration.Position_Type;
   begin
      Ok_A := Load_FEN (FEN_A);
      Before := Search_Integration.Capture_Position (True);
      E1_A := Search_Integration.Evaluate;
      E2_A := Tactical_Search.Evaluate_White;
      EP_A := Eval_Terms.Passed_Pawns;
      ED_A := Eval_Terms.Doubled_Isolated_Pawns;
      ER_A := Eval_Terms.Rook_Files;
      EK_A := Eval_Terms.King_Safety;
      PS_A := Pprechess2.Positional_Sum (White_Relative => True);
      After := Search_Integration.Capture_Position (True);
      Check (Label & " A loaded & non-mutating",
             Ok_A and then Search_Integration.Equal_Position_Structural (Before, After));

      Ok_B := Load_FEN (FEN_B);
      E1_B := Search_Integration.Evaluate;
      E2_B := Tactical_Search.Evaluate_White;
      EP_B := Eval_Terms.Passed_Pawns;
      ED_B := Eval_Terms.Doubled_Isolated_Pawns;
      ER_B := Eval_Terms.Rook_Files;
      EK_B := Eval_Terms.King_Safety;
      PS_B := Pprechess2.Positional_Sum (White_Relative => True);
      Check (Label & " B loaded", Ok_B);
      Check (Label & " Search_Integration.Evaluate symmetric", E1_A = -E1_B);
      Check (Label & " Tactical_Search.Evaluate_White symmetric", E2_A = -E2_B);
      Check (Label & " Eval_Terms.Passed_Pawns symmetric", EP_A = -EP_B);
      Check (Label & " Eval_Terms.Doubled_Isolated_Pawns symmetric", ED_A = -ED_B);
      Check (Label & " Eval_Terms.Rook_Files symmetric", ER_A = -ER_B);
      Check (Label & " Eval_Terms.King_Safety symmetric", EK_A = -EK_B);
      Check (Label & " Positional_Sum symmetric", PS_A = -PS_B);
   end Check_Symmetry;

begin
   --  1. Version label consistency check
   declare
      Ver : constant String := UCI_Protocol.Engine_Version_Label;
   begin
      Check ("Version label non-empty and matches Engine_ID_Name",
             Ver'Length > 0 and then UCI_Protocol.Engine_ID_Name = "Prechess UCI " & Ver);
   end;

   --  2. Bug SEE-01 regression: pinned root capture & illegal King capture -> 0
   Check_SEE_Parity
     ("BUG-SEE-01 pinned Knight cannot win undefended pawn",
      "4r2k/8/8/8/3p4/8/4N3/4K3 w - - 0 1",
      True, Sq (2, 5), Sq (4, 4), Expected => 0);
   Check_SEE_Parity
     ("BUG-SEE-01 King cannot capture defended pawn",
      "4k3/8/3p4/4p3/4K3/8/8/8 w - - 0 1",
      True, Sq (4, 5), Sq (5, 5), Expected => 0);
   Check_SEE_Parity
     ("Legal King capture of undefended pawn wins +100",
      "4k3/8/8/4p3/4K3/8/8/8 w - - 0 1",
      True, Sq (4, 5), Sq (5, 5), Expected => 100);

   --  3. Brute-force SEE differential suite across tricky exchange structures
   Check_SEE_Parity
     ("Undefended Queen capture",
      "4k3/8/8/3q4/8/8/3Q4/4K3 w - - 0 1",
      True, Sq (2, 4), Sq (5, 4), Expected => 900);
   Check_SEE_Parity
     ("Equal pawn exchange",
      "4k3/8/3p4/4p3/3P4/8/8/4K3 w - - 0 1",
      True, Sq (4, 4), Sq (5, 5), Expected => 0);
   Check_SEE_Parity
     ("X-ray battery unblocking Rd2xd7 backed by Rd1",
      "3r3k/3n4/8/8/8/8/3R4/3R2K1 w - - 0 1",
      True, Sq (2, 4), Sq (7, 4), Expected => 320);
   Check_SEE_Parity
     ("Stand-pat cutoff Bc4xd5 vs Qd8+Qd1",
      "3q3k/8/8/3p4/2B5/8/8/3Q2K1 w - - 0 1",
      True, Sq (4, 3), Sq (5, 4), Expected => 100);
   Check_SEE_Parity
     ("En passant capture with opponent pawn recapture",
      "6k1/2p5/8/3pP3/8/8/8/6K1 w - d6 0 1",
      True, Sq (5, 5), Sq (6, 4), Expected => 0);
   Check_SEE_Parity
     ("En passant illegal horizontal pin exposure",
      "6k1/8/8/r2pP2K/8/8/8/8 w - d6 0 1",
      True, Sq (5, 5), Sq (6, 4), Expected => 0);
   Check_SEE_Parity
     ("Seventh-rank pawn capture promotion g7xh8=Q",
      "4k2r/6P1/8/8/8/8/8/4K3 w - - 0 1",
      True, Sq (7, 7), Sq (8, 8), Expected => 1300, Promo => 20);
   Check_SEE_Parity
     ("Quiet e2-e4 advance returns 0",
      "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
      True, Sq (2, 5), Sq (4, 5), Expected => 0);
   Check_SEE_Parity
     ("Losing Queen takes defended Knight (-580)",
      "4k3/8/3p4/4n3/8/8/4Q3/4K3 w - - 0 1",
      True, Sq (2, 5), Sq (5, 5), Expected => -580);

   --  4. Mate-band isolation contract on extreme synthetic material (18 Queens)
   declare
      Dummy : Boolean;
   begin
      Check ("Extreme 18-Queen synthetic FEN loaded",
             Load_FEN ("QQQQkQQQ/QQQQQQQQ/QQ4QQ/8/8/8/8/4K3 w - - 0 1"));
      Dummy := Search_Integration.Evaluate in
        -(Search_Integration.Mate_Threshold - 1) .. (Search_Integration.Mate_Threshold - 1);
      Check ("Search_Integration.Evaluate stays inside reserved mate threshold", Dummy);
      Dummy := Tactical_Search.Evaluate_White in
        -(Tactical_Search.Mate_Threshold - 1) .. (Tactical_Search.Mate_Threshold - 1);
      Check ("Tactical_Search.Evaluate_White stays inside reserved mate threshold", Dummy);
   end;

   --  5. White/Black colour-swap & reflection symmetry across both evaluators
   Check_Symmetry
     ("Startpos symmetry",
      "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
      "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR b KQkq - 0 1");
   Check_Symmetry
     ("Asymmetric passers + doubled/isolated pawns",
      "6k1/5p1p/8/3P4/2P5/4PP2/8/6K1 w - - 0 1",
      "6k1/8/4pp2/2p5/3p4/8/5P1P/6K1 b - - 0 1");
   Check_Symmetry
     ("Open & semi-open rook files + bishop pair",
      "3rr1k1/2p2ppp/8/8/8/2B1B3/5PPP/3R1RK1 w - - 0 1",
      "3r1rk1/5ppp/2b1b3/8/8/8/2P2PPP/3RR1K1 b - - 0 1");
   Check_Symmetry
     ("Knight outpost + uncastled king pressure",
      "r2q1rk1/ppp2ppp/8/3N4/3p4/8/PPP2PPP/R2Q1RK1 w - - 0 1",
      "r2q1rk1/ppp2ppp/8/3P4/3n4/8/PPP2PPP/R2Q1RK1 b - - 0 1");

   --  6. Repeated deterministic evaluation on identical position
   declare
      Ok : constant Boolean :=
        Load_FEN ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1");
      E1_1, E1_2, E2_1, E2_2 : Integer;
   begin
      E1_1 := Search_Integration.Evaluate;
      E1_2 := Search_Integration.Evaluate;
      E2_1 := Tactical_Search.Evaluate_White;
      E2_2 := Tactical_Search.Evaluate_White;
      Check ("Kiwipete deterministic repeated eval",
             Ok and then E1_1 = E1_2 and then E2_1 = E2_2);
   end;

   --  7. Max_Opponent_See and Max_Opponent_See_After state invariance
   declare
      Ok     : constant Boolean :=
        Load_FEN ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1");
      Before : constant Search_Integration.Position_Type :=
        Search_Integration.Capture_Position (True);
      M1     : constant Integer := Search_Integration.Max_Opponent_See (True);
      M2     : constant Integer :=
        Search_Integration.Max_Opponent_See_After (True, Sq (1, 5), Sq (1, 7));
      After  : constant Search_Integration.Position_Type :=
        Search_Integration.Capture_Position (True);
   begin
      Check ("Max_Opponent_See / After bounded and non-mutating",
             Ok and then M1 >= 0 and then M2 >= 0
             and then Search_Integration.Equal_Position_Structural (Before, After));
   end;

   Ada.Text_IO.Put_Line
     ("Passed:" & Natural'Image (Passed) & ", Failed:" & Natural'Image (Failed));
   if Failed = 0 then
      Ada.Text_IO.Put_Line ("TEST_V0991740_SEE_EVAL: ALL PASS");
   else
      Ada.Text_IO.Put_Line ("TEST_V0991740_SEE_EVAL: FAIL");
   end if;
end Test_V0991740_See_Eval;
