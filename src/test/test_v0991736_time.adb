-------------------------------------------------------------------------------
--  PRECHESS UCI - V0.9.9.17.36 EXHAUSTIVE TIME MANAGEMENT TEST SUITE
--
--  Unit:          Test_V0991736_Time
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Compiler:      GNAT FSF GCC (-gnat2022)
--  Date:          2026
--
--  COVERAGE MATRIX:
--  1. 64-bit saturating arithmetic & invariant helpers (no overflow / wrap)
--  2. Input model: omitted vs explicit 0 vs negative vs 64-bit > 2^31-1 ms
--  3. Exhaustive invariant sweep across extreme edge cases:
--       0 <= Soft_Limit_Ms <= Hard_Limit_Ms <= Maximum_Search_Time_Ms
--  4. All 4 chess time-control families + Infinite_Search + Untimed_Limit
--  5. Complexity / stability scaling & Iteration-cost predictor
--  6. Emergency & Panic modes (low remaining clock with/without increment)
--  7. Fake-clock deterministic deadline & cooperative stop interruptions
--     (including mid-Verify hard timeout preserving board, TT, & legal move,
--      plus ponderhit transitioning cleanly into bounded budget)
-------------------------------------------------------------------------------

with Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;
with Move_Gen;
with Pvalidade;
with Search_Integration;
with Tactical_Search;
with Time_Management; use Time_Management;

procedure Test_V0991736_Time is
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

   function Make_Input
     (Is_White : Boolean := True) return Go_Time_Input
   is
      R : Go_Time_Input;
   begin
      R.Is_White := Is_White;
      return R;
   end Make_Input;

   procedure Verify_Budget_Invariants
     (Label : String;
      In_P  : Go_Time_Input;
      B     : out Time_Budget)
   is
   begin
      B := Compute_Budget (In_P);
      Check
        (Label & " [0 <= Soft <= Hard <= Max]",
         B.Soft_Limit_Ms <= B.Hard_Limit_Ms
           and then B.Hard_Limit_Ms <= B.Maximum_Search_Time_Ms);
   end Verify_Budget_Invariants;

   B : Time_Budget;
begin
   Put_Line ("================================================================");
   Put_Line ("  Prechess 0.9.9.17.36 - Exhaustive Time Management Suite       ");
   Put_Line ("================================================================");

   ---------------------------------------------------------------------------
   --  1. 64-bit saturating arithmetic & reserve formula
   ---------------------------------------------------------------------------
   Check ("Saturating_Add(Max, 100) = Milliseconds'Last",
          Saturating_Add (Milliseconds'Last, 100) = Milliseconds'Last);
   Check ("Saturating_Subtract(10, 50) = 0",
          Saturating_Subtract (10, 50) = 0);
   Check ("Saturating_Multiply(Max/2, 5) = Milliseconds'Last",
          Saturating_Multiply (Milliseconds'Last / 2, 5) = Milliseconds'Last);
   Check ("Saturating_Multiply(0, 999) = 0",
          Saturating_Multiply (0, 999) = 0);
   Check ("Clamp(500, 10, 100) = 100", Clamp (500, 10, 100) = 100);
   Check ("Compute_Safety_Reserve_Ms(0) = 50",
          Compute_Safety_Reserve_Ms (0) = 50);
   Check ("Compute_Safety_Reserve_Ms(10_000) = 50",
          Compute_Safety_Reserve_Ms (10_000) = 50);
   Check ("Compute_Safety_Reserve_Ms(100_000) = 500 (0.5%)",
          Compute_Safety_Reserve_Ms (100_000) = 500);
   Check ("Compute_Safety_Reserve_Ms(5_000_000_000) = 25_000_000",
          Compute_Safety_Reserve_Ms (5_000_000_000) = 25_000_000);

   ---------------------------------------------------------------------------
   --  2. Input distinction: omitted vs 0 vs negative vs 64-bit > 2^31-1 ms
   ---------------------------------------------------------------------------
   Set_Move_Overhead (Default_Move_Overhead_Ms);
   Set_Increment_Usage_Pct (Default_Increment_Usage_Pct);
   Set_MTG_Conservation_Pct (Default_MTG_Conservation_Pct);

   Verify_Budget_Invariants ("Bare go (omitted all limits)", Make_Input, B);
   Check ("Bare go selects Infinite_Search & Unbounded",
          B.Control_Kind = Infinite_Search and then B.Unbounded);

   declare
      In_0 : Go_Time_Input := Make_Input;
   begin
      In_0.WTime := 0;
      In_0.WTime_Given := True;
      In_0.Clock_Given := True;
      Verify_Budget_Invariants ("Explicit wtime 0", In_0, B);
      Check ("Explicit wtime 0 is NOT unbounded (Max = 0)",
             (not B.Unbounded) and then B.Hard_Limit_Ms = 0);
   end;

   declare
      In_Neg : Go_Time_Input := Make_Input;
   begin
      In_Neg.Move_Time := -500;
      In_Neg.Move_Time_Given := True;
      Verify_Budget_Invariants ("Negative movetime -500", In_Neg, B);
      Check ("Negative movetime clamps safely to 0",
             (not B.Unbounded) and then B.Maximum_Search_Time_Ms = 0);
   end;

   declare
      In_64 : Go_Time_Input := Make_Input;
   begin
      In_64.WTime := 5_000_000_000;
      In_64.WTime_Given := True;
      In_64.Clock_Given := True;
      In_64.Moves_To_Go := 40;
      In_64.Moves_To_Go_Given := True;
      Verify_Budget_Invariants ("64-bit wtime 5e9 + mtg 40", In_64, B);
      Check ("64-bit budget stays bounded and > Integer'Last / 100",
             B.Soft_Limit_Ms > 50_000_000
               and then B.Hard_Limit_Ms > B.Soft_Limit_Ms);
   end;

   ---------------------------------------------------------------------------
   --  3. Exhaustive boundary invariant sweep
   ---------------------------------------------------------------------------
   declare
      type Ms_Array is array (Positive range <>) of Milliseconds;
      Times : constant Ms_Array :=
        [0, 1, 10, 49, 50, 51, 80, 100, 150, 200, 500, 1_000,
         5_000, 60_000, 3_600_000, 5_000_000_000, Milliseconds'Last];
      Incs  : constant Ms_Array := [0, 50, 500, 3_000, 30_000];
      type Mtg_Array is array (Positive range <>) of Integer;
      Mtgs  : constant Mtg_Array := [-1, 0, 1, 2, 10, 40, 100];
      Sweep_Count : Natural := 0;
      Sweep_Ok    : Boolean := True;
   begin
      for Ti in Times'Range loop
         for Ii in Incs'Range loop
            for Mi in Mtgs'Range loop
               declare
                  In_S : Go_Time_Input := Make_Input;
                  B_S  : Time_Budget;
               begin
                  In_S.WTime := Times (Ti);
                  In_S.WTime_Given := True;
                  In_S.Clock_Given := True;
                  In_S.WInc := Incs (Ii);
                  In_S.WInc_Given := Incs (Ii) > 0;
                  In_S.Moves_To_Go := Mtgs (Mi);
                  In_S.Moves_To_Go_Given := Mtgs (Mi) > 0;
                  B_S := Compute_Budget (In_S);
                  Sweep_Count := Sweep_Count + 1;
                  if not (B_S.Soft_Limit_Ms <= B_S.Hard_Limit_Ms
                          and then B_S.Hard_Limit_Ms <= B_S.Maximum_Search_Time_Ms
                          and then not B_S.Unbounded)
                  then
                     Sweep_Ok := False;
                  end if;
               end;
            end loop;
         end loop;
      end loop;
      Check ("Boundary invariant sweep (" & Natural'Image (Sweep_Count) & " combos)",
             Sweep_Ok and then Sweep_Count = 595);
   end;

   ---------------------------------------------------------------------------
   --  4. All 4 chess time-control categories + multistage + fixed movetime
   ---------------------------------------------------------------------------
   --  Sudden death: 5m (300s), 15m (900s), 60m (3600s)
   declare
      SD5, SD15, SD60 : Time_Budget;
      In_SD : Go_Time_Input := Make_Input;
   begin
      In_SD.WTime_Given := True;
      In_SD.Clock_Given := True;
      In_SD.WTime := 300_000;
      Verify_Budget_Invariants ("Sudden Death 5m", In_SD, SD5);
      In_SD.WTime := 900_000;
      Verify_Budget_Invariants ("Sudden Death 15m", In_SD, SD15);
      In_SD.WTime := 3_600_000;
      Verify_Budget_Invariants ("Sudden Death 60m", In_SD, SD60);
      Check ("Sudden Death monotonic scaling (5m < 15m < 60m)",
             SD5.Control_Kind = Sudden_Death
               and then SD5.Soft_Limit_Ms < SD15.Soft_Limit_Ms
               and then SD15.Soft_Limit_Ms < SD60.Soft_Limit_Ms);
   end;

   --  Increment controls: 3+2, 3+3, 5+5, 20+30, 1+3 (1000+3000), 1+0 (1000+0)
   declare
      B_3_2, B_Low_Inc, B_Low_NoInc : Time_Budget;
      In_Inc : Go_Time_Input := Make_Input;
   begin
      In_Inc.WTime_Given := True;
      In_Inc.Clock_Given := True;
      In_Inc.WInc_Given  := True;

      In_Inc.WTime := 180_000; In_Inc.WInc := 2_000;
      Verify_Budget_Invariants ("Fischer 3+2", In_Inc, B_3_2);

      In_Inc.WTime := 1_000; In_Inc.WInc := 3_000;
      Verify_Budget_Invariants ("Low clock + huge inc (1000+3000)", In_Inc, B_Low_Inc);

      In_Inc.WTime := 1_000; In_Inc.WInc := 0;
      Verify_Budget_Invariants ("Low clock no inc (1000+0)", In_Inc, B_Low_NoInc);

      Check ("1000+3000 never exceeds Max_Search_Time (920 ms) and > 1000+0",
             B_Low_Inc.Control_Kind = Sudden_Death_With_Increment
               and then B_Low_Inc.Hard_Limit_Ms <= 920
               and then B_Low_Inc.Hard_Limit_Ms > B_Low_NoInc.Hard_Limit_Ms
               and then not B_Low_Inc.Panic_Mode);
   end;

   --  Moves in time: 40/120m -> 20/60m -> SD 30m, plus mtg 10, 2, 1
   declare
      B_M40, B_M10, B_M2, B_M1 : Time_Budget;
      In_M : Go_Time_Input := Make_Input;
   begin
      In_M.WTime_Given := True;
      In_M.Clock_Given := True;
      In_M.Moves_To_Go_Given := True;
      In_M.WTime := 60_000;

      In_M.Moves_To_Go := 40;
      Verify_Budget_Invariants ("Moves_In_Time mtg=40", In_M, B_M40);
      In_M.Moves_To_Go := 10;
      Verify_Budget_Invariants ("Moves_In_Time mtg=10", In_M, B_M10);
      In_M.Moves_To_Go := 2;
      Verify_Budget_Invariants ("Moves_In_Time mtg=2", In_M, B_M2);
      In_M.Moves_To_Go := 1;
      Verify_Budget_Invariants ("Moves_In_Time mtg=1", In_M, B_M1);

      Check ("Moves_In_Time increases as MTG shrinks (40 < 10 < 2 < 1)",
             B_M40.Control_Kind = Moves_In_Time
               and then B_M40.Soft_Limit_Ms < B_M10.Soft_Limit_Ms
               and then B_M10.Soft_Limit_Ms < B_M2.Soft_Limit_Ms
               and then B_M2.Soft_Limit_Ms < B_M1.Soft_Limit_Ms
               and then B_M1.Hard_Limit_Ms <= 48_000);
   end;

   --  Fixed movetime: 100, 1000, 5000
   declare
      B_100, B_1000, B_5000 : Time_Budget;
      In_MT : Go_Time_Input := Make_Input;
   begin
      In_MT.Move_Time_Given := True;
      In_MT.Move_Time := 100;
      Verify_Budget_Invariants ("Movetime 100", In_MT, B_100);
      In_MT.Move_Time := 1_000;
      Verify_Budget_Invariants ("Movetime 1000", In_MT, B_1000);
      In_MT.Move_Time := 5_000;
      Verify_Budget_Invariants ("Movetime 5000", In_MT, B_5000);

      Check ("Fixed movetime equals Movetime - Overhead(30) - Safety(20)",
             B_100.Hard_Limit_Ms = 50
               and then B_1000.Hard_Limit_Ms = 950
               and then B_5000.Hard_Limit_Ms = 4_950);
   end;

   --  Priority hierarchy: movetime overrides wtime+depth; depth+wtime preserves depth
   declare
      In_Combo : Go_Time_Input := Make_Input;
   begin
      In_Combo.WTime := 60_000;
      In_Combo.WTime_Given := True;
      In_Combo.Clock_Given := True;
      In_Combo.Move_Time := 500;
      In_Combo.Move_Time_Given := True;
      In_Combo.Depth := 10;
      In_Combo.Depth_Given := True;
      Start_Search_64 (In_Combo);
      Check ("Combined movetime + wtime + depth uses Time_Per_Move & Requested_Depth=10",
             Current_Control = Time_Per_Move
               and then Requested_Depth = 10
               and then Hard_Limit_Ms = 450);
   end;

   ---------------------------------------------------------------------------
   --  5. Complexity / stability scaling & Iteration-cost predictor
   ---------------------------------------------------------------------------
   declare
      In_Clk : Go_Time_Input := Make_Input;
      Soft_Stable, Soft_Unstable, Soft_Single : Nonnegative_Milliseconds;
   begin
      In_Clk.WTime := 60_000;
      In_Clk.WTime_Given := True;
      In_Clk.Clock_Given := True;
      B := Compute_Budget (In_Clk);

      Soft_Stable := Adjusted_Soft_Limit_Ms
        (Budget => B, Completed_Depth => 8, Stable_Iterations => 4,
         Best_Move_Changed => False, Score_Delta_Cp => 5);
      Soft_Unstable := Adjusted_Soft_Limit_Ms
        (Budget => B, Completed_Depth => 8, Stable_Iterations => 0,
         Best_Move_Changed => True, Score_Delta_Cp => 120);
      Soft_Single := Adjusted_Soft_Limit_Ms
        (Budget => B, Completed_Depth => 4, Stable_Iterations => 2,
         Best_Move_Changed => False, Score_Delta_Cp => 0,
         Single_Competitive_Root => True);

      Check ("Stability shrinks soft limit vs unstable tactical swing (<= Hard)",
             Soft_Single < Soft_Stable
               and then Soft_Stable < B.Soft_Limit_Ms
               and then Soft_Unstable > B.Soft_Limit_Ms
               and then Soft_Unstable <= B.Hard_Limit_Ms);

      Check ("Predictor allows depth 1..2 with headroom",
             Should_Start_Next_Iteration
               (Elapsed_Ms => 100, Prev_Iter_Ms => 30, Cur_Iter_Ms => 50,
                Effective_Soft_Ms => 2_000, Hard_Limit_Ms => 3_000,
                Completed_Depth => 2, Emergency_Mode => False));
      Check ("Predictor blocks when Elapsed >= Effective_Soft after depth 3",
             not Should_Start_Next_Iteration
               (Elapsed_Ms => 2_050, Prev_Iter_Ms => 300, Cur_Iter_Ms => 500,
                Effective_Soft_Ms => 2_000, Hard_Limit_Ms => 3_000,
                Completed_Depth => 4, Emergency_Mode => False));
      Check ("Predictor blocks when predicted next iter exceeds Hard_Limit",
             not Should_Start_Next_Iteration
               (Elapsed_Ms => 1_800, Prev_Iter_Ms => 500, Cur_Iter_Ms => 900,
                Effective_Soft_Ms => 2_500, Hard_Limit_Ms => 3_000,
                Completed_Depth => 5, Emergency_Mode => False));
   end;

   ---------------------------------------------------------------------------
   --  6. Emergency & Panic modes
   ---------------------------------------------------------------------------
   declare
      In_Em, In_Pan : Go_Time_Input := Make_Input;
      B_Em, B_Pan : Time_Budget;
   begin
      In_Em.WTime := 1_500; In_Em.WTime_Given := True; In_Em.Clock_Given := True;
      In_Em.Moves_To_Go := 5; In_Em.Moves_To_Go_Given := True;
      Verify_Budget_Invariants ("Emergency 1500ms / 5 moves", In_Em, B_Em);
      Check ("Emergency triggers on low MTG clock & disables Panic",
             B_Em.Emergency_Mode and then (not B_Em.Panic_Mode)
               and then B_Em.Check_Interval_Nodes = Emergency_Check_Interval_Nodes);

      In_Pan.WTime := 150; In_Pan.WTime_Given := True; In_Pan.Clock_Given := True;
      Verify_Budget_Invariants ("Panic 150ms sudden death", In_Pan, B_Pan);
      Check ("Panic triggers below 200ms usable & caps Hard <= 20ms",
             B_Pan.Panic_Mode and then B_Pan.Hard_Limit_Ms <= 20
               and then B_Pan.Check_Interval_Nodes = Panic_Check_Interval_Nodes);
   end;

   ---------------------------------------------------------------------------
   --  7. Fake-clock deterministic interruptions & legal fallback
   ---------------------------------------------------------------------------
   begin
      Use_Fake_Clock (10_000);
      Check ("Fake clock active", Is_Fake_Clock_Active);

      --  7a. Elapsed_Milliseconds immune to negative jump
      declare
         T1 : constant Timestamp := Now;
         T2 : Timestamp;
      begin
         Set_Fake_Clock_Ms (9_500);
         T2 := Now;
         Check ("Negative fake-clock jump saturates elapsed to 0",
                Elapsed_Milliseconds (T1, T2) = 0);
         Set_Fake_Clock_Ms (10_250);
         T2 := Now;
         Check ("Forward fake-clock advance computes exact 250 ms",
                Elapsed_Milliseconds (T1, T2) = 250);
      end;

      --  7b. Advance fake clock past hard limit trips Search_Aborted via Check_Time
      declare
         In_T : Go_Time_Input := Make_Input;
      begin
         Set_Fake_Clock_Ms (20_000);
         In_T.Move_Time := 500; --  Hard = 450 ms
         In_T.Move_Time_Given := True;
         Start_Search_64 (In_T);
         Check ("Not aborted at t=20_000", not Search_Aborted);
         Advance_Fake_Clock_Ms (449);
         Check_Time;
         Check ("Not aborted at +449 ms (< 450 ms)", not Search_Aborted);
         Advance_Fake_Clock_Ms (1);
         Check_Time;
         Check ("Aborted cleanly at +450 ms (= Hard_Limit_Ms)",
                Search_Aborted and then Current_Stop_Reason = Hard_Limit_Reached);
      end;

      --  7c. Ponderhit resets elapsed deadline timer cleanly from ponderhit instant
      declare
         In_P : Go_Time_Input := Make_Input;
      begin
         Set_Fake_Clock_Ms (30_000);
         In_P.WTime := 5_000;
         In_P.WTime_Given := True;
         In_P.Clock_Given := True;
         In_P.Ponder := True;
         Start_Search_64 (In_P);
         Check ("Ponder starts Unbounded", Current_Budget.Unbounded);
         Advance_Fake_Clock_Ms (10_000);
         In_P.Ponder := False;
         Activate_Ponderhit (In_P);
         Check ("Ponderhit resets elapsed to 0 & activates bounded budget",
                (not Current_Budget.Unbounded)
                  and then (not Search_Aborted)
                  and then Elapsed_Ms_64 = 0);
      end;

      --  7d. Pre-expired fake budget in Tactical_Search.Verify preserves board & returns Valid=False
      Search_Integration.Reset_Game;
      declare
         use type Pvalidade.Board_Array;
         W_Turn   : Boolean := True;
         Parsed   : constant Boolean := Search_Integration.Try_Parse_FEN
           ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", W_Turn);
         Before_B : constant Pvalidade.Board_Array := Pvalidade.Tabuleiro;
         L        : Move_Gen.Move_List;
         R        : Tactical_Search.Verify_Result;
         In_Zero  : Go_Time_Input := Make_Input (W_Turn);
      begin
         Check ("Startpos FEN loaded for fake-clock Verify test", Parsed);
         Move_Gen.Generate_Legal_Moves (W_Turn, L);
         Set_Fake_Clock_Ms (50_000);
         In_Zero.Move_Time := 10;
         In_Zero.Move_Time_Given := True;
         Start_Search_64 (In_Zero); --  Hard_Limit_Ms = 0
         R := Tactical_Search.Verify
           (White_To_Move => True,
            Chosen_From   => L.V (1).From,
            Chosen_To     => L.V (1).To,
            Chosen_Promo  => L.V (1).Promo,
            Budget_Ms     => 0,
            Max_Depth     => 4,
            Margin_Cp     => 25);
         Check ("Zero-budget Verify exits without board mutation & returns Valid=False",
                (not R.Valid) and then Pvalidade.Tabuleiro = Before_B);
      end;

      --  7e. Check_Time invariant restoration even on Stop
      Request_Stop (External_Stop);
      Check ("Request_Stop(External_Stop) sets Search_Aborted and reason",
             Search_Aborted and then Current_Stop_Reason = External_Stop);
      Request_Stop (New_Search);
      Check ("Protected state records New_Search reason cleanly",
             Search_Aborted and then Current_Stop_Reason = New_Search);

      Use_Real_Clock;
   exception
      when others =>
         Use_Real_Clock;
         raise;
   end;

   New_Line;
   if Failures = 0 then
      Put_Line ("TEST_V0991736_TIME: ALL PASS");
   else
      Put_Line ("TEST_V0991736_TIME: FAILURES =" & Natural'Image (Failures));
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Test_V0991736_Time;
