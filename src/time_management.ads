-------------------------------------------------------------------------------
--  PRECHESS UCI - TIME CONTROL & SEARCH BUDGET MANAGEMENT
--
--  Module:        Time_Management
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Standard:      GNAT FSF GCC (-gnat2022)
--  Author:        Arthur Matheus (UCI Time Management Layer)
--  Date:          2026
--
--  ARCHITECTURAL OVERVIEW:
--  `Time_Management` implements monotonic, 64-bit integer time control for
--  Prechess UCI across all four standard chess time-control categories:
--    1. Sudden Death (`wtime`/`btime`, no increment, no `movestogo`)
--    2. Sudden Death with Increment (`wtime`/`btime` + `winc`/`binc`)
--    3. X Moves in Y Time (`wtime`/`btime` + positive `movestogo`, multistage)
--    4. Fixed Time per Move (`movetime`)
--  plus `Infinite_Search` (`go infinite` / `go ponder`) and `Untimed_Limit`
--  (`go depth` / `go nodes` without clock fields).
--
--  INVARIANT (enforced by Ada 2022 postconditions):
--    0 <= Soft_Limit_Ms <= Hard_Limit_Ms <= Maximum_Search_Time_Ms
--
--  SYNCHRONIZATION:
--  Stop transitions are serialized through the bounded `Stop_State` protected
--  object and mirrored to `Search_Aborted` (Atomic, Volatile) for fast-path
--  worker polling without holding a protected lock during search.
-------------------------------------------------------------------------------

with Ada.Real_Time; use Ada.Real_Time;

package Time_Management is

   ----------------------------------------------------------------------------
   --  STRONG 64-BIT TIME TYPES & SAFE ARITHMETIC
   ----------------------------------------------------------------------------
   type Milliseconds is range
     -9_223_372_036_854_775_808 .. 9_223_372_036_854_775_807;

   subtype Nonnegative_Milliseconds is
     Milliseconds range 0 .. Milliseconds'Last;

   subtype Estimated_Moves_Range is Positive range 10 .. 50;
   subtype Percent_Range is Natural range 0 .. 100;

   Default_Estimated_Moves_Left     : constant Estimated_Moves_Range := 30;
   Default_Increment_Usage_Pct      : constant Percent_Range := 70;
   Default_MTG_Conservation_Pct     : constant Percent_Range := 85;
   Min_Safety_Reserve_Ms            : constant Nonnegative_Milliseconds := 50;
   Fixed_Movetime_Safety_Margin_Ms  : constant Nonnegative_Milliseconds := 20;
   Default_Panic_Threshold_Ms       : constant Nonnegative_Milliseconds := 200;

   --  Node check intervals (countdown-based in search hot loops).
   Panic_Check_Interval_Nodes       : constant Positive := 256;
   Emergency_Check_Interval_Nodes   : constant Positive := 512;
   Normal_Check_Interval_Nodes      : constant Positive := 2048;
   Long_Time_Check_Interval_Nodes   : constant Positive := 4096;

   function Saturating_Add
     (Left, Right : Nonnegative_Milliseconds) return Nonnegative_Milliseconds
     with Inline,
          Post => Saturating_Add'Result >= Left
                  and then Saturating_Add'Result >= Right;

   function Saturating_Subtract
     (Left, Right : Nonnegative_Milliseconds) return Nonnegative_Milliseconds
     with Inline,
          Post => Saturating_Subtract'Result <= Left;

   function Saturating_Multiply
     (Value      : Nonnegative_Milliseconds;
      Multiplier : Natural) return Nonnegative_Milliseconds
     with Inline,
          Post => (if Multiplier = 0 or else Value = 0
                   then Saturating_Multiply'Result = 0
                   else Saturating_Multiply'Result >= Value);

   function Clamp
     (Value, Minimum, Maximum : Nonnegative_Milliseconds)
      return Nonnegative_Milliseconds
     with Inline,
          Pre  => Minimum <= Maximum,
          Post => Clamp'Result >= Minimum and then Clamp'Result <= Maximum;

   ----------------------------------------------------------------------------
   --  MONOTONIC CLOCK ABSTRACTION & DETERMINISTIC FAKE-CLOCK HOOKS
   ----------------------------------------------------------------------------
   type Timestamp is record
      Real_Instant : Time := Time_First;
      Fake_Ms      : Nonnegative_Milliseconds := 0;
      Is_Fake      : Boolean := False;
   end record;

   function Now return Timestamp;

   function Elapsed_Milliseconds
     (Start_Time : Timestamp;
      End_Time   : Timestamp) return Nonnegative_Milliseconds;

   --  Deterministic test-clock controls (production always uses real clock).
   procedure Use_Real_Clock;
   procedure Use_Fake_Clock (Initial_Ms : Nonnegative_Milliseconds := 0);
   procedure Set_Fake_Clock_Ms (Now_Ms : Nonnegative_Milliseconds);
   procedure Advance_Fake_Clock_Ms (Delta_Ms : Nonnegative_Milliseconds);
   function Is_Fake_Clock_Active return Boolean with Inline;

   ----------------------------------------------------------------------------
   --  TIME CONTROL MODALITIES & STOP REASONS
   ----------------------------------------------------------------------------
   --  Legacy 5-value enum retained for compatibility with existing callers/tests.
   type Time_Control_Type is
     (Fixed_Depth,
      Time_Per_Move,
      Tournament,
      All_In,
      Infinite);

   --  Full 6-category classification per time-management specification.
   type Time_Control_Kind is
     (Sudden_Death,
      Sudden_Death_With_Increment,
      Moves_In_Time,
      Time_Per_Move,
      Infinite_Search,
      Untimed_Limit);

   type Stop_Reason_Type is
     (No_Stop,
      Soft_Limit_Reached,
      Hard_Limit_Reached,
      Node_Limit_Reached,
      External_Stop,
      New_Position,
      New_Search,
      Quit_Requested,
      Internal_Error);

   ----------------------------------------------------------------------------
   --  EXPLICIT UCI INPUT & COMPUTED BUDGET MODELS
   ----------------------------------------------------------------------------
   type Go_Time_Input is record
      WTime                : Milliseconds := 0;
      WTime_Given          : Boolean := False;
      BTime                : Milliseconds := 0;
      BTime_Given          : Boolean := False;
      WInc                 : Milliseconds := 0;
      WInc_Given           : Boolean := False;
      BInc                 : Milliseconds := 0;
      BInc_Given           : Boolean := False;
      Moves_To_Go          : Integer := 0;
      Moves_To_Go_Given    : Boolean := False;
      Move_Time            : Milliseconds := 0;
      Move_Time_Given      : Boolean := False;
      Depth                : Integer := 0;
      Depth_Given          : Boolean := False;
      Nodes                : Long_Long_Integer := 0;
      Nodes_Given          : Boolean := False;
      Is_White             : Boolean := True;
      Infinite             : Boolean := False;
      Ponder               : Boolean := False;
      Clock_Given          : Boolean := False;
      Estimated_Moves_Left : Positive := Default_Estimated_Moves_Left;
   end record;

   type Time_Budget is record
      Control_Kind           : Time_Control_Kind := Infinite_Search;
      Legacy_Control         : Time_Control_Type := Infinite;
      Unbounded              : Boolean := True;
      Remaining_Time_Ms      : Nonnegative_Milliseconds := 0;
      Increment_Ms           : Nonnegative_Milliseconds := 0;
      Moves_To_Go            : Natural := 0;
      Safety_Reserve_Ms      : Nonnegative_Milliseconds := 0;
      Move_Overhead_Ms       : Nonnegative_Milliseconds := 30;
      Maximum_Search_Time_Ms : Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds'Last;
      Base_Time_Ms           : Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds'Last;
      Soft_Limit_Ms          : Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds'Last;
      Hard_Limit_Ms          : Nonnegative_Milliseconds :=
        Nonnegative_Milliseconds'Last;
      Emergency_Mode         : Boolean := False;
      Panic_Mode             : Boolean := False;
      Check_Interval_Nodes   : Positive := Normal_Check_Interval_Nodes;
   end record;

   --  Pure, deterministic 15-step budget computation with invariant postcondition.
   function Compute_Budget (Input : Go_Time_Input) return Time_Budget
     with Post =>
       Compute_Budget'Result.Soft_Limit_Ms
         <= Compute_Budget'Result.Hard_Limit_Ms
       and then Compute_Budget'Result.Hard_Limit_Ms
         <= Compute_Budget'Result.Maximum_Search_Time_Ms;

   --  Adjusts the soft limit based on best-move stability and position
   --  complexity (fixed-point percentage factor in 50..200), always clamped
   --  strictly within [0, Hard_Limit_Ms <= Maximum_Search_Time_Ms].
   function Adjusted_Soft_Limit_Ms
     (Budget                 : Time_Budget;
      Completed_Depth        : Natural;
      Stable_Iterations      : Natural;
      Best_Move_Changed      : Boolean;
      Score_Delta_Cp         : Natural;
      Single_Competitive_Root : Boolean := False)
      return Nonnegative_Milliseconds
     with Post =>
       Adjusted_Soft_Limit_Ms'Result <= Budget.Hard_Limit_Ms
       and then Adjusted_Soft_Limit_Ms'Result <= Budget.Maximum_Search_Time_Ms;

   --  Advisory iteration-cost predictor: returns False when starting the next
   --  iteration is unlikely to finish before Hard_Limit_Ms or Soft_Limit_Ms.
   function Should_Start_Next_Iteration
     (Elapsed_Ms          : Nonnegative_Milliseconds;
      Prev_Iter_Ms        : Nonnegative_Milliseconds;
      Cur_Iter_Ms         : Nonnegative_Milliseconds;
      Effective_Soft_Ms   : Nonnegative_Milliseconds;
      Hard_Limit_Ms       : Nonnegative_Milliseconds;
      Completed_Depth     : Natural;
      Emergency_Mode      : Boolean := False) return Boolean;

   ----------------------------------------------------------------------------
   --  PUBLIC STATE (RETAINED FOR BACKWARD COMPATIBILITY)
   ----------------------------------------------------------------------------
   Search_Start_Time   : Time := Clock;
   Time_Allocated      : Time_Span := Time_Span_Last;
   Allocated_Budget_Ms : Integer := Integer'Last;
   Current_Control     : Time_Control_Type := Infinite;

   --  Requested depth specified by `go depth N` (0 if unbounded).
   Requested_Depth     : Integer := 0;

   --  Explicit node limit specified by `go nodes N` (0 if unbounded).
   Nodes_Limit         : Long_Long_Integer := 0;

   --  Fast-path cooperative abort flag mirrored from protected `Stop_State`.
   Search_Aborted      : Boolean := False with Atomic, Volatile;

   ----------------------------------------------------------------------------
   --  SEARCH LIFECYCLE MANAGEMENT
   ----------------------------------------------------------------------------
   --  Full 64-bit initialization using explicit `Go_Time_Input`.
   procedure Start_Search_64 (Input : Go_Time_Input);

   --  Backward-compatible 32-bit entry point delegating to `Start_Search_64`.
   procedure Start_Search
     (WTime, BTime, WInc, BInc, Moves_To_Go, Move_Time, Depth : Integer;
      Is_White        : Boolean;
      Infinite        : Boolean;
      Nodes           : Long_Long_Integer := 0;
      Move_Time_Given : Boolean := False;
      Clock_Given     : Boolean := False);

   --  Clean transition from `go ponder` to normal timed search on `ponderhit`
   --  without double-counting elapsed ponder time.
   procedure Activate_Ponderhit (Pending_Input : Go_Time_Input);

   --  Sets explicit node evaluation limit.
   procedure Set_Node_Limit (Limit : Long_Long_Integer) with Inline;

   --  Returns True if node evaluation budget has been exhausted.
   function Node_Limit_Reached return Boolean with Inline;

   --  Periodic hard-deadline / node-limit check invoked during search.
   procedure Check_Time;

   --  Requests search termination with an explicit stop reason.
   procedure Request_Stop (Reason : Stop_Reason_Type);

   --  Explicitly forces immediate search termination upon UCI `stop`.
   procedure Stop_Search;

   --  Returns the current stop reason from the protected stop state.
   function Current_Stop_Reason return Stop_Reason_Type;

   ----------------------------------------------------------------------------
   --  TELEMETRY & BUDGET QUERIES
   ----------------------------------------------------------------------------
   --  Returns 64-bit nonnegative milliseconds elapsed since search start.
   function Elapsed_Ms_64 return Nonnegative_Milliseconds;

   --  Returns 32-bit saturating milliseconds elapsed since search start.
   function Elapsed_Ms return Integer;

   --  Returns active hard-limit milliseconds (32-bit saturating for callers).
   function Allocated_Ms return Integer with Inline;

   --  Returns the active computed budget record.
   function Current_Budget return Time_Budget;

   function Soft_Limit_Ms return Nonnegative_Milliseconds with Inline;
   function Hard_Limit_Ms return Nonnegative_Milliseconds with Inline;
   function Maximum_Search_Time_Ms return Nonnegative_Milliseconds with Inline;
   function Is_Emergency_Mode return Boolean with Inline;
   function Is_Panic_Mode return Boolean with Inline;
   function Recommended_Check_Interval return Positive with Inline;

   --  Temporarily reserves part of a bounded move budget for Stage-7 verifier.
   procedure Reserve_Time_Slice (Reserve_Ms : Integer);
   procedure Restore_Time_Slice;

   --  Grants at least Budget_Ms of remaining shared deadline for Stage-7
   --  verification on clock games, strictly clamped to Maximum_Search_Time_Ms.
   --  Never overrides External_Stop, Quit_Requested, or Node_Limit_Reached.
   procedure Ensure_Verify_Budget (Budget_Ms : Positive);

   --  Legacy dynamic overhead helper (retained for compatibility tests).
   function Effective_Overhead_Ms (Time_Left_Ms : Long_Long_Integer) return Long_Long_Integer;

   --  Safety reserve formula: max(50 ms, Remaining_Time * 0.5%).
   function Compute_Safety_Reserve_Ms
     (Remaining_Time_Ms : Nonnegative_Milliseconds) return Nonnegative_Milliseconds
     with Post => Compute_Safety_Reserve_Ms'Result >= Min_Safety_Reserve_Ms;

   --  Minimum defined floor for bullet scrambles (when Maximum_Search_Time allows).
   Scramble_Budget_Floor : constant Long_Long_Integer := 20;

   --  Configurable UCI `Move Overhead` bounds and current margin (ms).
   Min_Move_Overhead_Ms     : constant := 10;
   Max_Move_Overhead_Ms     : constant := 500;
   Default_Move_Overhead_Ms : constant := 30;
   procedure Set_Move_Overhead (Ms : Integer);
   function Move_Overhead return Integer with Inline;

   --  Configurable tuning factors (fixed-point percentages).
   procedure Set_Increment_Usage_Pct (Pct : Percent_Range);
   function Increment_Usage_Pct return Percent_Range with Inline;
   procedure Set_MTG_Conservation_Pct (Pct : Percent_Range);
   function MTG_Conservation_Pct return Percent_Range with Inline;

   --  Evaluates whether executing another cosmetic PV probe is permitted.
   function Allow_PV_Probe return Boolean;

end Time_Management;
