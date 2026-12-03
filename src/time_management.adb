-------------------------------------------------------------------------------
--  PRECHESS UCI - TIME CONTROL & SEARCH BUDGET MANAGEMENT
--
--  Module:        Time_Management (Body)
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Standard:      GNAT FSF GCC (-gnat2022)
--  Author:        Arthur Matheus (UCI Time Management Layer)
--  Date:          2026
-------------------------------------------------------------------------------

with TT_Types;

package body Time_Management is

   ----------------------------------------------------------------------------
   --  CONFIGURABLE PARAMETERS & INTERNAL STATE
   ----------------------------------------------------------------------------
   Move_Overhead_Ms       : Integer       := Default_Move_Overhead_Ms;
   Inc_Usage_Pct          : Percent_Range := Default_Increment_Usage_Pct;
   MTG_Conserv_Pct        : Percent_Range := Default_MTG_Conservation_Pct;

   --  Fake-clock state for deterministic unit testing (off in production).
   Fake_Clock_Enabled     : Boolean                  := False with Atomic, Volatile;
   Fake_Clock_Current_Ms  : Nonnegative_Milliseconds := 0;

   --  Active search timestamp & budget (protected from partial updates).
   Search_Start_Stamp     : Timestamp   := (Real_Instant => Clock,
                                            Fake_Ms      => 0,
                                            Is_Fake      => False);
   Active_Budget          : Time_Budget := (others => <>);
   Active_Hard_Limit_Ms   : Nonnegative_Milliseconds :=
     Nonnegative_Milliseconds'Last;
   Search_Start_Nodes     : Long_Long_Integer := 0;

   --  Saved bounded budget while a Stage-7 verification time slice is reserved.
   Slice_Active           : Boolean := False;
   Slice_Expired          : Boolean := False;
   Saved_Time_Allocated   : Time_Span := Time_Span_Last;
   Saved_Allocated_Budget : Integer := Integer'Last;
   Saved_Hard_Limit_Ms    : Nonnegative_Milliseconds :=
     Nonnegative_Milliseconds'Last;

   ----------------------------------------------------------------------------
   --  PROTECTED STOP STATE (BOUNDED O(1), NO BLOCKING OR I/O)
   ----------------------------------------------------------------------------
   protected Stop_State is
      procedure Reset;
      procedure Signal (Reason : Stop_Reason_Type; Is_User : Boolean);
      procedure Clear_Slice_Abort;
      function Reason return Stop_Reason_Type;
      function Is_Aborted return Boolean;
      function Is_User_Aborted return Boolean;
   private
      Current_Reason : Stop_Reason_Type := No_Stop;
      Aborted_Flag   : Boolean          := False;
      User_Flag      : Boolean          := False;
   end Stop_State;

   protected body Stop_State is
      procedure Reset is
      begin
         Current_Reason := No_Stop;
         Aborted_Flag   := False;
         User_Flag      := False;
         Search_Aborted := False;
      end Reset;

      procedure Signal (Reason : Stop_Reason_Type; Is_User : Boolean) is
      begin
         if Is_User then
            User_Flag := True;
            --  External/quit/error reasons supersede internal soft/hard reasons.
            Current_Reason := Reason;
         elsif not Aborted_Flag then
            Current_Reason := Reason;
         end if;
         Aborted_Flag   := True;
         Search_Aborted := True;
      end Signal;

      procedure Clear_Slice_Abort is
      begin
         if not User_Flag then
            Current_Reason := No_Stop;
            Aborted_Flag   := False;
            Search_Aborted := False;
         end if;
      end Clear_Slice_Abort;

      function Reason return Stop_Reason_Type is (Current_Reason);
      function Is_Aborted return Boolean is (Aborted_Flag);
      function Is_User_Aborted return Boolean is (User_Flag);
   end Stop_State;

   ----------------------------------------------------------------------------
   --  SAFE SATURATING 64-BIT ARITHMETIC
   ----------------------------------------------------------------------------
   function Saturating_Add
     (Left, Right : Nonnegative_Milliseconds) return Nonnegative_Milliseconds
   is
   begin
      if Right > Nonnegative_Milliseconds'Last - Left then
         return Nonnegative_Milliseconds'Last;
      end if;
      return Left + Right;
   end Saturating_Add;

   function Saturating_Subtract
     (Left, Right : Nonnegative_Milliseconds) return Nonnegative_Milliseconds
   is
   begin
      if Right >= Left then
         return 0;
      end if;
      return Left - Right;
   end Saturating_Subtract;

   function Saturating_Multiply
     (Value      : Nonnegative_Milliseconds;
      Multiplier : Natural) return Nonnegative_Milliseconds
   is
      M : constant Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds (Multiplier);
   begin
      if Value = 0 or else M = 0 then
         return 0;
      end if;
      if Value > Nonnegative_Milliseconds'Last / M then
         return Nonnegative_Milliseconds'Last;
      end if;
      return Value * M;
   end Saturating_Multiply;

   function Clamp
     (Value, Minimum, Maximum : Nonnegative_Milliseconds)
      return Nonnegative_Milliseconds
   is
   begin
      if Value < Minimum then
         return Minimum;
      elsif Value > Maximum then
         return Maximum;
      else
         return Value;
      end if;
   end Clamp;

   --  Overflow-free fixed-point scaling: floor(Value * Numerator / Denominator).
   function Scale_Ratio
     (Value       : Nonnegative_Milliseconds;
      Numerator   : Natural;
      Denominator : Positive) return Nonnegative_Milliseconds
   is
      D : constant Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds (Denominator);
      Q : constant Nonnegative_Milliseconds := Value / D;
      R : constant Nonnegative_Milliseconds := Value mod D;
      Part_Q : constant Nonnegative_Milliseconds :=
        Saturating_Multiply (Q, Numerator);
      Part_R : constant Nonnegative_Milliseconds :=
        Saturating_Multiply (R, Numerator) / D;
   begin
      return Saturating_Add (Part_Q, Part_R);
   end Scale_Ratio;

   function To_Int_Ms (Ms : Nonnegative_Milliseconds) return Integer is
   begin
      if Ms >= Nonnegative_Milliseconds (Integer'Last) then
         return Integer'Last;
      end if;
      return Integer (Ms);
   end To_Int_Ms;

   function To_Time_Span (Ms : Nonnegative_Milliseconds) return Time_Span is
      --  Ada.Real_Time.Milliseconds accepts Integer; cap safely at Integer'Last
      --  (~24.8 days), using Time_Span_Last for larger budgets.
   begin
      if Ms >= Nonnegative_Milliseconds (Integer'Last) then
         return Time_Span_Last;
      end if;
      return Ada.Real_Time.Milliseconds (Integer (Ms));
   end To_Time_Span;

   ----------------------------------------------------------------------------
   --  MONOTONIC CLOCK & FAKE-CLOCK ABSTRACTION
   ----------------------------------------------------------------------------
   function Now return Timestamp is
   begin
      if Fake_Clock_Enabled then
         return (Real_Instant => Time_First,
                 Fake_Ms      => Fake_Clock_Current_Ms,
                 Is_Fake      => True);
      else
         return (Real_Instant => Clock,
                 Fake_Ms      => 0,
                 Is_Fake      => False);
      end if;
   end Now;

   function Elapsed_Milliseconds
     (Start_Time : Timestamp;
      End_Time   : Timestamp) return Nonnegative_Milliseconds
   is
   begin
      if Start_Time.Is_Fake and then End_Time.Is_Fake then
         return Saturating_Subtract (End_Time.Fake_Ms, Start_Time.Fake_Ms);
      elsif (not Start_Time.Is_Fake) and then (not End_Time.Is_Fake) then
         declare
            Span : constant Time_Span := End_Time.Real_Instant - Start_Time.Real_Instant;
            One_Ms : constant Time_Span := Ada.Real_Time.Milliseconds (1);
         begin
            if Span <= Time_Span_Zero then
               return 0;
            end if;
            --  Convert Time_Span to 64-bit milliseconds without 32-bit overflow.
            declare
               Whole_Sec : constant Long_Long_Integer :=
                 Long_Long_Integer (Span / Seconds (1));
               Rem_Span  : constant Time_Span := Span - Seconds (1) * Integer (
                 Long_Long_Integer'Min (Whole_Sec, Long_Long_Integer (Integer'Last)));
            begin
               if Whole_Sec >= Long_Long_Integer (Integer'Last) then
                  return Saturating_Multiply
                    (Nonnegative_Milliseconds (Whole_Sec), 1000);
               else
                  return Saturating_Add
                    (Saturating_Multiply (Nonnegative_Milliseconds (Whole_Sec), 1000),
                     Nonnegative_Milliseconds (Integer'Max (0, Rem_Span / One_Ms)));
               end if;
            end;
         end;
      else
         return 0;
      end if;
   end Elapsed_Milliseconds;

   procedure Use_Real_Clock is
   begin
      Fake_Clock_Enabled := False;
   end Use_Real_Clock;

   procedure Use_Fake_Clock (Initial_Ms : Nonnegative_Milliseconds := 0) is
   begin
      Fake_Clock_Current_Ms := Initial_Ms;
      Fake_Clock_Enabled    := True;
   end Use_Fake_Clock;

   procedure Set_Fake_Clock_Ms (Now_Ms : Nonnegative_Milliseconds) is
   begin
      Fake_Clock_Current_Ms := Now_Ms;
   end Set_Fake_Clock_Ms;

   procedure Advance_Fake_Clock_Ms (Delta_Ms : Nonnegative_Milliseconds) is
   begin
      Fake_Clock_Current_Ms := Saturating_Add (Fake_Clock_Current_Ms, Delta_Ms);
   end Advance_Fake_Clock_Ms;

   function Is_Fake_Clock_Active return Boolean is (Fake_Clock_Enabled);

   ----------------------------------------------------------------------------
   --  SAFETY RESERVE & OVERHEAD HELPERS
   ----------------------------------------------------------------------------
   function Effective_Overhead_Ms (Time_Left_Ms : Long_Long_Integer) return Long_Long_Integer is
     (Long_Long_Integer'Max (Long_Long_Integer (Move_Overhead_Ms),
                             Long_Long_Integer'Max (0, Time_Left_Ms) / 50));

   function Compute_Safety_Reserve_Ms
     (Remaining_Time_Ms : Nonnegative_Milliseconds) return Nonnegative_Milliseconds
   is
      --  Safety_Reserve = max(50 ms, Remaining_Time * 0.5%)
      Half_Percent : constant Nonnegative_Milliseconds :=
        Scale_Ratio (Remaining_Time_Ms, 5, 1000);
   begin
      return Nonnegative_Milliseconds'Max (Min_Safety_Reserve_Ms, Half_Percent);
   end Compute_Safety_Reserve_Ms;

   procedure Set_Move_Overhead (Ms : Integer) is
   begin
      if Ms < Min_Move_Overhead_Ms then
         Move_Overhead_Ms := Min_Move_Overhead_Ms;
      elsif Ms > Max_Move_Overhead_Ms then
         Move_Overhead_Ms := Max_Move_Overhead_Ms;
      else
         Move_Overhead_Ms := Ms;
      end if;
   end Set_Move_Overhead;

   function Move_Overhead return Integer is (Move_Overhead_Ms);

   procedure Set_Increment_Usage_Pct (Pct : Percent_Range) is
   begin
      Inc_Usage_Pct := Pct;
   end Set_Increment_Usage_Pct;

   function Increment_Usage_Pct return Percent_Range is (Inc_Usage_Pct);

   procedure Set_MTG_Conservation_Pct (Pct : Percent_Range) is
   begin
      MTG_Conserv_Pct := Pct;
   end Set_MTG_Conservation_Pct;

   function MTG_Conservation_Pct return Percent_Range is (MTG_Conserv_Pct);

   ----------------------------------------------------------------------------
   --  PURE 15-STEP BUDGET COMPUTATION
   ----------------------------------------------------------------------------
   function Compute_Budget (Input : Go_Time_Input) return Time_Budget is
      B        : Time_Budget;
      Overhead : constant Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds (Move_Overhead_Ms);

      --  Step 1: Select applicable clock for side to move.
      Raw_Rem  : constant Milliseconds :=
        (if Input.Is_White then Input.WTime else Input.BTime);
      Raw_Inc  : constant Milliseconds :=
        (if Input.Is_White then Input.WInc else Input.BInc);
      Side_Given : constant Boolean :=
        (if Input.Is_White then Input.WTime_Given else Input.BTime_Given);

      --  Step 2: Validate and normalize all external values.
      Rem_Ms : constant Nonnegative_Milliseconds :=
        (if Raw_Rem > 0 then Nonnegative_Milliseconds (Raw_Rem) else 0);
      Inc_Ms : constant Nonnegative_Milliseconds :=
        (if Raw_Inc > 0 then Nonnegative_Milliseconds (Raw_Inc) else 0);
      MT_Ms  : constant Nonnegative_Milliseconds :=
        (if Input.Move_Time > 0 then Nonnegative_Milliseconds (Input.Move_Time) else 0);
      MTG    : constant Natural :=
        (if Input.Moves_To_Go > 0 then Natural (Input.Moves_To_Go) else 0);
      Est_Moves : constant Estimated_Moves_Range :=
        (if Input.Estimated_Moves_Left < Estimated_Moves_Range'First
         then Estimated_Moves_Range'First
         elsif Input.Estimated_Moves_Left > Estimated_Moves_Range'Last
         then Estimated_Moves_Range'Last
         else Input.Estimated_Moves_Left);
   begin
      B.Move_Overhead_Ms  := Overhead;
      B.Remaining_Time_Ms := Rem_Ms;
      B.Increment_Ms      := Inc_Ms;
      B.Moves_To_Go       := MTG;

      --  Step 3: Classify time control (strict UCI precedence).
      if Input.Infinite or else Input.Ponder then
         B.Control_Kind           := Infinite_Search;
         B.Legacy_Control         := Infinite;
         B.Unbounded              := True;
         B.Maximum_Search_Time_Ms := Nonnegative_Milliseconds'Last;
         B.Base_Time_Ms           := Nonnegative_Milliseconds'Last;
         B.Soft_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Hard_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Check_Interval_Nodes   := Normal_Check_Interval_Nodes;
         return B;
      end if;

      --  Fixed Time per Move (`go movetime N`): overrides clock fields.
      if Input.Move_Time_Given or else Input.Move_Time > 0 then
         declare
            Margin    : constant Nonnegative_Milliseconds :=
              Fixed_Movetime_Safety_Margin_Ms;
            Deduction : constant Nonnegative_Milliseconds :=
              Saturating_Add (Overhead, Margin);
            Max_Ms    : constant Nonnegative_Milliseconds :=
              Saturating_Subtract (MT_Ms, Deduction);
            Soft_Ms   : Nonnegative_Milliseconds;
         begin
            B.Control_Kind           := Time_Per_Move;
            B.Legacy_Control         := Time_Per_Move;
            B.Unbounded              := False;
            B.Remaining_Time_Ms      := MT_Ms;
            B.Safety_Reserve_Ms      := Margin;
            B.Maximum_Search_Time_Ms := Max_Ms;
            B.Base_Time_Ms           := Max_Ms;
            --  Unused movetime does not carry forward; soft limit sits at 90%
            --  so iterative deepening avoids launching a doomed final ply.
            if Max_Ms < 100 then
               Soft_Ms := Max_Ms;
            else
               Soft_Ms := Scale_Ratio (Max_Ms, 90, 100);
            end if;
            B.Soft_Limit_Ms        := Clamp (Soft_Ms, 0, Max_Ms);
            B.Hard_Limit_Ms        := Max_Ms;
            B.Panic_Mode           := Max_Ms < Default_Panic_Threshold_Ms;
            B.Emergency_Mode       := Max_Ms < 500;
            if B.Panic_Mode then
               B.Check_Interval_Nodes := Panic_Check_Interval_Nodes;
            elsif B.Emergency_Mode then
               B.Check_Interval_Nodes := Emergency_Check_Interval_Nodes;
            elsif Max_Ms > 10_000 then
               B.Check_Interval_Nodes := Long_Time_Check_Interval_Nodes;
            else
               B.Check_Interval_Nodes := Normal_Check_Interval_Nodes;
            end if;
            return B;
         end;
      end if;

      --  Clock controls (Sudden Death, Sudden Death + Increment, Moves in Time)
      if Input.Clock_Given
        or else Side_Given
        or else Input.WTime > 0
        or else Input.BTime > 0
        or else Input.WInc > 0
        or else Input.BInc > 0
      then
         declare
            --  Step 4: Calculate safety reserve = max(50 ms, 0.5% of clock).
            Reserve_Ms    : constant Nonnegative_Milliseconds :=
              Compute_Safety_Reserve_Ms (Rem_Ms);
            --  Step 5 & 6: Subtract safety reserve & move overhead.
            Total_Deduction : constant Nonnegative_Milliseconds :=
              Saturating_Add (Reserve_Ms, Overhead);
            Max_Search_Ms : constant Nonnegative_Milliseconds :=
              Saturating_Subtract (Rem_Ms, Total_Deduction);

            Base_Ms       : Nonnegative_Milliseconds := 0;
            Inc_Contrib   : Nonnegative_Milliseconds := 0;
            Normal_Target : Nonnegative_Milliseconds := 0;
            Mode_Cap_Ms   : Nonnegative_Milliseconds := 0;
            Soft_Ms       : Nonnegative_Milliseconds := 0;
            Hard_Ms       : Nonnegative_Milliseconds := 0;
         begin
            B.Unbounded              := False;
            B.Safety_Reserve_Ms      := Reserve_Ms;
            B.Maximum_Search_Time_Ms := Max_Search_Ms;

            if MTG > 0 then
               B.Control_Kind   := Moves_In_Time;
               B.Legacy_Control := Tournament;
            elsif Inc_Ms > 0 then
               B.Control_Kind   := Sudden_Death_With_Increment;
               B.Legacy_Control := All_In;
            else
               B.Control_Kind   := Sudden_Death;
               B.Legacy_Control := All_In;
            end if;

            --  Zero usable time: immediate fallback move, zero flag risk.
            if Max_Search_Ms = 0 then
               B.Base_Time_Ms         := 0;
               B.Soft_Limit_Ms        := 0;
               B.Hard_Limit_Ms        := 0;
               B.Emergency_Mode       := True;
               B.Panic_Mode           := True;
               B.Check_Interval_Nodes := Panic_Check_Interval_Nodes;
               return B;
            end if;

            --  Step 7 & 9: Calculate base time & moves-to-go conservation.
            if B.Control_Kind = Moves_In_Time then
               declare
                  Raw_Avg : constant Nonnegative_Milliseconds :=
                    Max_Search_Ms / Nonnegative_Milliseconds (MTG);
               begin
                  if MTG = 1 then
                     --  Final move before next control: allow up to 95% of
                     --  usable time (still bounded by 80% clock cap below).
                     Base_Ms := Scale_Ratio (Raw_Avg, 95, 100);
                  else
                     Base_Ms := Scale_Ratio (Raw_Avg, MTG_Conserv_Pct, 100);
                  end if;
               end;
            else
               Base_Ms := Max_Search_Ms / Nonnegative_Milliseconds (Est_Moves);
            end if;

            --  Step 8: Apply increment contribution (fixed-point 70% default).
            if Inc_Ms > 0 then
               Inc_Contrib := Scale_Ratio (Inc_Ms, Inc_Usage_Pct, 100);
            end if;

            Normal_Target := Saturating_Add (Base_Ms, Inc_Contrib);
            B.Base_Time_Ms := Base_Ms;

            --  Emergency mode check using pre-reduction Normal_Target (§14).
            declare
               Expected_Move : constant Nonnegative_Milliseconds :=
                 Nonnegative_Milliseconds'Max (1, Normal_Target);
               Twenty_Moves  : constant Nonnegative_Milliseconds :=
                 Saturating_Multiply (Expected_Move, 20);
            begin
               if B.Control_Kind = Moves_In_Time then
                  B.Emergency_Mode :=
                    Rem_Ms < 2000 and then MTG >= 3 and then Inc_Ms < 200;
               else
                  B.Emergency_Mode :=
                    Rem_Ms < Twenty_Moves and then Inc_Ms < Expected_Move / 2;
               end if;
            end;

            --  Panic mode check (§15): do NOT trigger solely on Rem_Ms < 2000
            --  when increment sustains normal allocation.
            B.Panic_Mode :=
              (Max_Search_Ms < Default_Panic_Threshold_Ms
               and then Inc_Ms < 500)
              or else (Rem_Ms < 2000
                       and then Inc_Ms < 500
                       and then Max_Search_Ms < 500);

            --  Step 12 & 13: Calculate Soft and Hard limits with mode ceilings.
            if B.Panic_Mode then
               --  Panic allocation: 5..20 ms, strictly <= Maximum_Search_Time.
               declare
                  Panic_Cap : constant Nonnegative_Milliseconds :=
                    Nonnegative_Milliseconds'Min (20, Max_Search_Ms);
                  Panic_Raw : constant Nonnegative_Milliseconds :=
                    Max_Search_Ms / 10;
               begin
                  if Panic_Cap < 5 then
                     Soft_Ms := Panic_Cap;
                     Hard_Ms := Panic_Cap;
                  else
                     Soft_Ms := Clamp (Panic_Raw, 5, Panic_Cap);
                     Hard_Ms := Clamp
                       (Saturating_Add (Soft_Ms, Soft_Ms / 2), Soft_Ms, Panic_Cap);
                  end if;
               end;
            else
               declare
                  Target_Ms : Nonnegative_Milliseconds := Normal_Target;
               begin
                  if B.Emergency_Mode then
                     Target_Ms := Scale_Ratio (Target_Ms, 75, 100);
                  end if;

                  case B.Control_Kind is
                     when Sudden_Death =>
                        Mode_Cap_Ms := Nonnegative_Milliseconds'Min
                          (Max_Search_Ms, Max_Search_Ms / 4);
                        Soft_Ms := Clamp (Target_Ms, 0, Mode_Cap_Ms);
                        Hard_Ms := Clamp
                          (Saturating_Add (Soft_Ms, Soft_Ms / 2), Soft_Ms, Mode_Cap_Ms);

                     when Sudden_Death_With_Increment =>
                        --  Never spend uncredited increment: cap strictly at Max_Search_Ms.
                        --  Soft stays at most 80% of Max_Search_Ms so a low clock with
                        --  large increment searches deeply without risking a deadline overrun.
                        Mode_Cap_Ms := Nonnegative_Milliseconds'Min
                          (Max_Search_Ms,
                           Saturating_Add (Max_Search_Ms / 4, Inc_Ms));
                        declare
                           Soft_Cap : constant Nonnegative_Milliseconds :=
                             Nonnegative_Milliseconds'Min
                               (Mode_Cap_Ms, Scale_Ratio (Max_Search_Ms, 80, 100));
                        begin
                           Soft_Ms := Clamp (Target_Ms, 0, Soft_Cap);
                           Hard_Ms := Clamp
                             (Saturating_Add (Soft_Ms, Soft_Ms / 2),
                              Soft_Ms, Mode_Cap_Ms);
                        end;

                     when Moves_In_Time =>
                        Mode_Cap_Ms := Nonnegative_Milliseconds'Min
                          (Max_Search_Ms, Scale_Ratio (Rem_Ms, 80, 100));
                        Soft_Ms := Clamp (Target_Ms, 0, Mode_Cap_Ms);
                        Hard_Ms := Clamp
                          (Saturating_Add (Soft_Ms, Soft_Ms / 2), Soft_Ms, Mode_Cap_Ms);

                     when others =>
                        Soft_Ms := 0;
                        Hard_Ms := 0;
                  end case;
               end;
            end if;

            --  Step 14 & 15: Clamp both against Maximum_Search_Time_Ms.
            Hard_Ms := Nonnegative_Milliseconds'Min (Hard_Ms, Max_Search_Ms);
            Soft_Ms := Nonnegative_Milliseconds'Min (Soft_Ms, Hard_Ms);

            B.Soft_Limit_Ms := Soft_Ms;
            B.Hard_Limit_Ms := Hard_Ms;

            if B.Panic_Mode then
               B.Check_Interval_Nodes := Panic_Check_Interval_Nodes;
            elsif B.Emergency_Mode or else Hard_Ms <= 200 then
               B.Check_Interval_Nodes := Emergency_Check_Interval_Nodes;
            elsif Hard_Ms > 10_000 then
               B.Check_Interval_Nodes := Long_Time_Check_Interval_Nodes;
            else
               B.Check_Interval_Nodes := Normal_Check_Interval_Nodes;
            end if;
            return B;
         end;
      end if;

      --  Untimed limits (`go depth N` / `go nodes N` without clock) or bare `go`.
      if Input.Depth > 0 or else Input.Depth_Given then
         B.Control_Kind           := Untimed_Limit;
         B.Legacy_Control         := Fixed_Depth;
         B.Unbounded              := True;
         B.Maximum_Search_Time_Ms := Nonnegative_Milliseconds'Last;
         B.Base_Time_Ms           := Nonnegative_Milliseconds'Last;
         B.Soft_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Hard_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Check_Interval_Nodes   := Normal_Check_Interval_Nodes;
         return B;
      elsif Input.Nodes > 0 or else Input.Nodes_Given then
         B.Control_Kind           := Untimed_Limit;
         B.Legacy_Control         := Infinite;
         B.Unbounded              := True;
         B.Maximum_Search_Time_Ms := Nonnegative_Milliseconds'Last;
         B.Base_Time_Ms           := Nonnegative_Milliseconds'Last;
         B.Soft_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Hard_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Check_Interval_Nodes   := Normal_Check_Interval_Nodes;
         return B;
      else
         B.Control_Kind           := Infinite_Search;
         B.Legacy_Control         := Infinite;
         B.Unbounded              := True;
         B.Maximum_Search_Time_Ms := Nonnegative_Milliseconds'Last;
         B.Base_Time_Ms           := Nonnegative_Milliseconds'Last;
         B.Soft_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Hard_Limit_Ms          := Nonnegative_Milliseconds'Last;
         B.Check_Interval_Nodes   := Normal_Check_Interval_Nodes;
         return B;
      end if;
   end Compute_Budget;

   ----------------------------------------------------------------------------
   --  COMPLEXITY & STABILITY SOFT-LIMIT ADJUSTMENT (§12)
   ----------------------------------------------------------------------------
   function Adjusted_Soft_Limit_Ms
     (Budget                  : Time_Budget;
      Completed_Depth         : Natural;
      Stable_Iterations       : Natural;
      Best_Move_Changed       : Boolean;
      Score_Delta_Cp          : Natural;
      Single_Competitive_Root : Boolean := False)
      return Nonnegative_Milliseconds
   is
      Factor_Pct : Natural := 100;
      Adjusted   : Nonnegative_Milliseconds;
   begin
      if Budget.Unbounded or else Budget.Soft_Limit_Ms = 0 then
         return Nonnegative_Milliseconds'Min
           (Budget.Soft_Limit_Ms, Budget.Hard_Limit_Ms);
      end if;

      --  Fixed time per move does not bank saved time; keep full soft target.
      if Budget.Control_Kind = Time_Per_Move then
         return Budget.Soft_Limit_Ms;
      end if;

      if Budget.Panic_Mode then
         return Budget.Soft_Limit_Ms;
      end if;

      --  Step 10 & 11: Complexity and best-move stability scaling (50%..200%).
      if Best_Move_Changed and then Score_Delta_Cp >= 100 then
         Factor_Pct := 175;   --  Highly unstable tactical swing
      elsif Best_Move_Changed or else Score_Delta_Cp >= 60 then
         Factor_Pct := 140;   --  Complex / shifting best move
      elsif Single_Competitive_Root and then Completed_Depth >= 4 then
         Factor_Pct := 60;    --  Forced / easy single-move position
      elsif Completed_Depth >= 4 and then Stable_Iterations >= 3
        and then Score_Delta_Cp <= 20
      then
         Factor_Pct := 75;    --  Stable best move & score for >= 3 plies
      end if;

      if Budget.Emergency_Mode and then Factor_Pct > 100 then
         Factor_Pct := 100;   --  Never extend soft limit in emergency mode
      end if;

      Adjusted := Scale_Ratio (Budget.Soft_Limit_Ms, Factor_Pct, 100);
      return Clamp (Adjusted, 0,
                    Nonnegative_Milliseconds'Min
                      (Budget.Hard_Limit_Ms, Budget.Maximum_Search_Time_Ms));
   end Adjusted_Soft_Limit_Ms;

   ----------------------------------------------------------------------------
   --  ADVISORY ITERATION-COST PREDICTION (§13)
   ----------------------------------------------------------------------------
   function Should_Start_Next_Iteration
     (Elapsed_Ms        : Nonnegative_Milliseconds;
      Prev_Iter_Ms      : Nonnegative_Milliseconds;
      Cur_Iter_Ms       : Nonnegative_Milliseconds;
      Effective_Soft_Ms : Nonnegative_Milliseconds;
      Hard_Limit_Ms     : Nonnegative_Milliseconds;
      Completed_Depth   : Natural;
      Emergency_Mode    : Boolean := False) return Boolean
   is
      Growth_Num  : Natural;
      Predicted   : Nonnegative_Milliseconds;
      Projected   : Nonnegative_Milliseconds;
   begin
      if Elapsed_Ms >= Hard_Limit_Ms then
         return False;
      end if;
      if Completed_Depth >= 1 and then Elapsed_Ms >= Effective_Soft_Ms then
         return False;
      end if;
      --  Wait until at least 2 iterations have measurable history.
      if Completed_Depth < 2 or else Cur_Iter_Ms = 0 then
         return True;
      end if;

      --  Conservative fixed-point growth ratio (1.5x to 5.0x, scaled by 100).
      if Prev_Iter_Ms = 0 then
         Growth_Num := 250;   --  2.5x default when prior iteration was < 1 ms
      else
         declare
            Raw_Ratio : constant Nonnegative_Milliseconds :=
              Scale_Ratio (Cur_Iter_Ms, 100, Positive (
                Nonnegative_Milliseconds'Min (Prev_Iter_Ms,
                  Nonnegative_Milliseconds (Positive'Last))));
         begin
            if Raw_Ratio < 150 then
               Growth_Num := 150;
            elsif Raw_Ratio > 500 then
               Growth_Num := 500;
            else
               Growth_Num := Natural (Raw_Ratio);
            end if;
         end;
      end if;

      if Emergency_Mode and then Growth_Num < 250 then
         Growth_Num := 250;
      end if;

      Predicted := Scale_Ratio (Cur_Iter_Ms, Growth_Num, 100);
      Projected := Saturating_Add (Elapsed_Ms, Predicted);
      if Projected >= Hard_Limit_Ms then
         return False;
      end if;
      --  In emergency mode, also stop if projected completion exceeds soft limit.
      if Emergency_Mode and then Projected > Effective_Soft_Ms then
         return False;
      end if;
      return True;
   end Should_Start_Next_Iteration;

   ----------------------------------------------------------------------------
   --  NODE LIMIT CONTROLS
   ----------------------------------------------------------------------------
   procedure Set_Node_Limit (Limit : Long_Long_Integer) is
   begin
      if Limit < 0 then
         Nodes_Limit := 0;
      else
         Nodes_Limit := Limit;
      end if;
   end Set_Node_Limit;

   function Node_Limit_Reached return Boolean is
   begin
      if Nodes_Limit > 0
        and then (TT_Types.Nodes_Searched - Search_Start_Nodes) >= Nodes_Limit
      then
         return True;
      else
         return False;
      end if;
   end Node_Limit_Reached;

   ----------------------------------------------------------------------------
   --  SEARCH INITIALIZATION & PONDERHIT TRANSITION
   ----------------------------------------------------------------------------
   procedure Apply_Budget (B : Time_Budget; Depth : Integer; Nodes : Long_Long_Integer) is
   begin
      Active_Budget        := B;
      Active_Hard_Limit_Ms := B.Hard_Limit_Ms;
      Current_Control      := B.Legacy_Control;
      Requested_Depth      := (if Depth > 0 then Depth else 0);
      Nodes_Limit          := (if Nodes > 0 then Nodes else 0);
      if B.Unbounded then
         Allocated_Budget_Ms := Integer'Last;
         Time_Allocated      := Time_Span_Last;
      else
         Allocated_Budget_Ms := To_Int_Ms (B.Hard_Limit_Ms);
         Time_Allocated      := To_Time_Span (B.Hard_Limit_Ms);
      end if;
   end Apply_Budget;

   procedure Start_Search_64 (Input : Go_Time_Input) is
      B : constant Time_Budget := Compute_Budget (Input);
   begin
      Stop_State.Reset;
      Slice_Active       := False;
      Slice_Expired      := False;
      Search_Start_Stamp := Now;
      Search_Start_Time  :=
        (if Search_Start_Stamp.Is_Fake then Clock else Search_Start_Stamp.Real_Instant);
      Search_Start_Nodes := TT_Types.Nodes_Searched;
      Apply_Budget (B, Input.Depth, Input.Nodes);
   end Start_Search_64;

   procedure Start_Search
     (WTime, BTime, WInc, BInc, Moves_To_Go, Move_Time, Depth : Integer;
      Is_White        : Boolean;
      Infinite        : Boolean;
      Nodes           : Long_Long_Integer := 0;
      Move_Time_Given : Boolean := False;
      Clock_Given     : Boolean := False)
   is
      Input : Go_Time_Input;
   begin
      Input.WTime             := Milliseconds (WTime);
      Input.WTime_Given       := Clock_Given and then Is_White;
      Input.BTime             := Milliseconds (BTime);
      Input.BTime_Given       := Clock_Given and then (not Is_White);
      Input.WInc              := Milliseconds (WInc);
      Input.WInc_Given        := WInc > 0;
      Input.BInc              := Milliseconds (BInc);
      Input.BInc_Given        := BInc > 0;
      Input.Moves_To_Go       := Moves_To_Go;
      Input.Moves_To_Go_Given := Moves_To_Go > 0;
      Input.Move_Time         := Milliseconds (Move_Time);
      Input.Move_Time_Given   := Move_Time_Given or else Move_Time > 0;
      Input.Depth             := Depth;
      Input.Depth_Given       := Depth > 0;
      Input.Nodes             := Nodes;
      Input.Nodes_Given       := Nodes > 0;
      Input.Is_White          := Is_White;
      Input.Infinite          := Infinite;
      Input.Clock_Given       := Clock_Given;
      Start_Search_64 (Input);
   end Start_Search;

   procedure Activate_Ponderhit (Pending_Input : Go_Time_Input) is
      Fresh : Go_Time_Input := Pending_Input;
      B     : Time_Budget;
   begin
      Fresh.Ponder   := False;
      Fresh.Infinite := False;
      B := Compute_Budget (Fresh);
      --  Start the move clock NOW at ponderhit so elapsed ponder time is
      --  never double-counted against the move's real clock allocation.
      Search_Start_Stamp := Now;
      Search_Start_Time  :=
        (if Search_Start_Stamp.Is_Fake then Clock else Search_Start_Stamp.Real_Instant);
      Slice_Active  := False;
      Slice_Expired := False;
      Apply_Budget (B, Fresh.Depth, Fresh.Nodes);
   end Activate_Ponderhit;

   ----------------------------------------------------------------------------
   --  PERIODIC POLLING & ABORT
   ----------------------------------------------------------------------------
   procedure Check_Time is
   begin
      if Search_Aborted then
         return;
      end if;
      if Node_Limit_Reached then
         Stop_State.Signal (Node_Limit_Reached, Is_User => True);
         return;
      end if;
      if Active_Budget.Unbounded then
         return;
      end if;
      if Elapsed_Ms_64 >= Active_Hard_Limit_Ms then
         if Slice_Active then
            Slice_Expired := True;
            Stop_State.Signal (Soft_Limit_Reached, Is_User => False);
         else
            Stop_State.Signal (Hard_Limit_Reached, Is_User => False);
         end if;
      end if;
   end Check_Time;

   procedure Request_Stop (Reason : Stop_Reason_Type) is
      Is_User : constant Boolean :=
        Reason in External_Stop | New_Position | New_Search
                | Quit_Requested | Internal_Error | Node_Limit_Reached;
   begin
      if Reason /= No_Stop then
         Stop_State.Signal (Reason, Is_User => Is_User);
      end if;
   end Request_Stop;

   procedure Stop_Search is
   begin
      Stop_State.Signal (External_Stop, Is_User => True);
   end Stop_Search;

   function Current_Stop_Reason return Stop_Reason_Type is
   begin
      return Stop_State.Reason;
   end Current_Stop_Reason;

   ----------------------------------------------------------------------------
   --  ELAPSED DURATION & BUDGET QUERIES
   ----------------------------------------------------------------------------
   function Elapsed_Ms_64 return Nonnegative_Milliseconds is
   begin
      return Elapsed_Milliseconds (Search_Start_Stamp, Now);
   end Elapsed_Ms_64;

   function Elapsed_Ms return Integer is
   begin
      return To_Int_Ms (Elapsed_Ms_64);
   end Elapsed_Ms;

   function Allocated_Ms return Integer is
   begin
      return Allocated_Budget_Ms;
   end Allocated_Ms;

   function Current_Budget return Time_Budget is (Active_Budget);

   function Soft_Limit_Ms return Nonnegative_Milliseconds is
     (Active_Budget.Soft_Limit_Ms);

   function Hard_Limit_Ms return Nonnegative_Milliseconds is
     (Active_Hard_Limit_Ms);

   function Maximum_Search_Time_Ms return Nonnegative_Milliseconds is
     (Active_Budget.Maximum_Search_Time_Ms);

   function Is_Emergency_Mode return Boolean is
     (Active_Budget.Emergency_Mode);

   function Is_Panic_Mode return Boolean is
     (Active_Budget.Panic_Mode);

   function Recommended_Check_Interval return Positive is
      Base : Positive := Active_Budget.Check_Interval_Nodes;
   begin
      if Nodes_Limit > 0 and then Nodes_Limit < Long_Long_Integer (Base) then
         declare
            Small : constant Long_Long_Integer :=
              Long_Long_Integer'Max (1, Nodes_Limit / 4);
         begin
            Base := Positive (Small);
         end;
      end if;
      return Base;
   end Recommended_Check_Interval;

   procedure Reserve_Time_Slice (Reserve_Ms : Integer) is
      Cascade_Ms : Nonnegative_Milliseconds;
   begin
      if Slice_Active
        or else Reserve_Ms <= 0
        or else Active_Budget.Unbounded
        or else Allocated_Budget_Ms = Integer'Last
      then
         return;
      end if;
      Slice_Active           := True;
      Saved_Time_Allocated   := Time_Allocated;
      Saved_Allocated_Budget := Allocated_Budget_Ms;
      Saved_Hard_Limit_Ms    := Active_Hard_Limit_Ms;

      Cascade_Ms := Saturating_Subtract
        (Active_Hard_Limit_Ms, Nonnegative_Milliseconds (Reserve_Ms));
      if Cascade_Ms < 1 and then Active_Hard_Limit_Ms >= 1 then
         Cascade_Ms := 1;
      end if;
      Active_Hard_Limit_Ms := Cascade_Ms;
      Allocated_Budget_Ms  := To_Int_Ms (Cascade_Ms);
      Time_Allocated       := To_Time_Span (Cascade_Ms);
   end Reserve_Time_Slice;

   procedure Restore_Time_Slice is
   begin
      if not Slice_Active then
         return;
      end if;
      Time_Allocated       := Saved_Time_Allocated;
      Allocated_Budget_Ms  := Saved_Allocated_Budget;
      Active_Hard_Limit_Ms := Saved_Hard_Limit_Ms;
      Slice_Active         := False;
      if Slice_Expired then
         Stop_State.Clear_Slice_Abort;
         Slice_Expired := False;
      end if;
   end Restore_Time_Slice;

   procedure Ensure_Verify_Budget (Budget_Ms : Positive) is
      Elapsed   : constant Nonnegative_Milliseconds := Elapsed_Ms_64;
      Requested : constant Nonnegative_Milliseconds :=
        Saturating_Add (Elapsed, Nonnegative_Milliseconds (Budget_Ms));
      --  Strict invariant: NEVER extend past Maximum_Search_Time_Ms so safety
      --  reserve and move overhead are always preserved.
      Capped    : constant Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds'Min
          (Requested, Active_Budget.Maximum_Search_Time_Ms);
   begin
      if Stop_State.Is_User_Aborted
        or else Node_Limit_Reached
        or else Active_Budget.Unbounded
        or else Current_Control not in All_In | Tournament
      then
         return;
      end if;
      if Capped <= Elapsed then
         return;
      end if;
      if Capped > Active_Hard_Limit_Ms then
         Active_Hard_Limit_Ms        := Capped;
         Active_Budget.Hard_Limit_Ms := Capped;
         Allocated_Budget_Ms         := To_Int_Ms (Capped);
         Time_Allocated              := To_Time_Span (Capped);
      end if;
      Stop_State.Clear_Slice_Abort;
   end Ensure_Verify_Budget;

   function Allow_PV_Probe return Boolean is
   begin
      if Search_Aborted or else Active_Budget.Panic_Mode then
         return False;
      end if;

      if Active_Budget.Unbounded then
         return True;
      end if;

      if Active_Hard_Limit_Ms = 0 then
         return False;
      end if;

      --  Cosmetic PV probes run only within the first 12.5% of the hard limit.
      return Saturating_Multiply (Elapsed_Ms_64, 8) <= Active_Hard_Limit_Ms;
   end Allow_PV_Probe;

end Time_Management;
