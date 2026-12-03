-------------------------------------------------------------------------------
--  PRECHESS UCI - CLAUDE F1/F2 BLITZ VERIFIER & TRAP BOUND REGRESSION SUITE
--
--  Unit:          Test_V0991734_Claude
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Date:          2026
-------------------------------------------------------------------------------

with Ada.Text_IO; use Ada.Text_IO;
with Move_Gen;
with Move_Validation;
with Search_Integration;
with Tactical_Search;
with Time_Management;

procedure Test_V0991734_Claude is
   Failures   : Natural := 0;
   White_Move : Boolean := True;

   S2_P131_FEN : constant String :=
     "8/7b/3BNbk1/1P1P2Pp/q5r1/1Q6/5K2/1R6 b - - 10 66";
   S2_P131_Mirror_FEN : constant String :=
     "1r6/5k2/1q6/Q5R1/1p1p2pP/3bnBK1/7B/8 w - - 10 66";

   function Sq (File_Ch, Rank_Ch : Character) return Integer is
      F : constant Integer := Character'Pos (File_Ch) - Character'Pos ('a') + 1;
      R : constant Integer := Character'Pos (Rank_Ch) - Character'Pos ('1') + 1;
   begin
      return Move_Validation.Square_Of (R, F);
   end Sq;

   procedure Check (Label : String; Condition : Boolean) is
   begin
      if Condition then
         Put_Line ("PASS: " & Label);
      else
         Put_Line ("FAIL: " & Label);
         Failures := Failures + 1;
      end if;
   end Check;

   R : Tactical_Search.Verify_Result;
   Full_Alloc : Integer;
begin
   Put_Line ("=== Claude Suite: F1 Time-Slice & F2 Bounded Trap Refutation ===");
   Tactical_Search.Set_Hash_MB (128);

   --  F1: Verify Time_Management slice reservation & restoration at 2s+50ms (~76 ms)
   Time_Management.Start_Search (2000, 2000, 50, 50, 0, 0, 0, False, False);
   Full_Alloc := Time_Management.Allocated_Ms;
   Check ("2s+50ms allocation >= 60 ms Min_Reserve_Alloc_Ms (actual=" &
          Integer'Image (Full_Alloc) & ")",
          Full_Alloc >= 60 and then Full_Alloc < 400);
   Time_Management.Reserve_Time_Slice (Full_Alloc / 2);
   Check ("Half-slice reserved leaves Allocated_Ms < Full_Alloc",
          Time_Management.Allocated_Ms = Full_Alloc / 2);
   Time_Management.Restore_Time_Slice;
   Check ("Restored Allocated_Ms leaves >= 20 ms remaining for Stage 7",
          Time_Management.Allocated_Ms = Full_Alloc
          and then Time_Management.Allocated_Ms - Time_Management.Elapsed_Ms >= 20);

   --  F2: S2_p131 trap choice (a4a7) proven >= 200 cp worse than a4e4 (+ mirror)
   Search_Integration.Reset_Game;
   Check ("Parse S2_P131_FEN",
          Search_Integration.Try_Parse_FEN (S2_P131_FEN, White_Move));
   Tactical_Search.Clear_TT;
   Time_Management.Start_Search (0, 0, 0, 0, 0, 0, 8, False, False);
   R := Tactical_Search.Verify
     (White_To_Move => False,
      Chosen_From   => Sq ('a', '4'),
      Chosen_To     => Sq ('a', '7'),
      Chosen_Promo  => 0,
      Budget_Ms     => 20000,
      Max_Depth     => 8);
   Check ("S2_p131 d8 replaces a4a7 with a4e4 by >= 200 cp (best=" &
          Move_Gen.Move_To_UCI (R.Best) & " gap=" &
          Integer'Image (R.Best_Score - R.Chosen_Score) & ")",
          R.Valid and then R.Replaced
          and then Move_Gen.Move_To_UCI (R.Best) = "a4e4"
          and then R.Best_Score - R.Chosen_Score >= 200);

   Search_Integration.Reset_Game;
   Check ("Parse S2_P131_Mirror_FEN",
          Search_Integration.Try_Parse_FEN (S2_P131_Mirror_FEN, White_Move));
   Tactical_Search.Clear_TT;
   Time_Management.Start_Search (0, 0, 0, 0, 0, 0, 8, True, False);
   R := Tactical_Search.Verify
     (White_To_Move => True,
      Chosen_From   => Sq ('a', '5'),
      Chosen_To     => Sq ('a', '2'),
      Chosen_Promo  => 0,
      Budget_Ms     => 20000,
      Max_Depth     => 8);
   Check ("S2_p131 mirror d8 replaces a5a2 with a5e5 by >= 200 cp (best=" &
          Move_Gen.Move_To_UCI (R.Best) & " gap=" &
          Integer'Image (R.Best_Score - R.Chosen_Score) & ")",
          R.Valid and then R.Replaced
          and then Move_Gen.Move_To_UCI (R.Best) = "a5e5"
          and then R.Best_Score - R.Chosen_Score >= 200);

   if Failures > 0 then
      Put_Line ("TEST_V0991734_CLAUDE: FAIL (" & Natural'Image (Failures) & " failures)");
      raise Program_Error with "test_v0991734_claude failed";
   end if;

   Put_Line ("TEST_V0991734_CLAUDE: PASS");
end Test_V0991734_Claude;
