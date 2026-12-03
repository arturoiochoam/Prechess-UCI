-------------------------------------------------------------------------------
--  Unit Suite 67: Threading Visibility, Synchronized I/O, and Options Audit
--  Target: Prechess UCI 0.9.9.17.39-FIX
-------------------------------------------------------------------------------
with Ada.Text_IO;
with Search_Integration;
with Tactical_Search;
with Time_Management;
with TT_Table;
with UCI_Output;
with UCI_Protocol;

procedure Test_V0991739_IO_Options is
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

   use type UCI_Protocol.Position_Mode;

   function Identity_Str (S : String) return String is
      Buf : String (S'Range) := S;
   begin
      return Buf;
   end Identity_Str;

   Ver_Lbl : constant String := Identity_Str (UCI_Protocol.Engine_Version_Label);
   Id_Name : constant String := Identity_Str (UCI_Protocol.Engine_ID_Name);
begin
   --  1. Version identity check
   Check ("Engine_Version_Label is non-empty",
          Ver_Lbl'Length > 0);
   Check ("Engine_ID_Name matches Prechess UCI & Engine_Version_Label",
          Id_Name = "Prechess UCI " & Ver_Lbl);

   --  2. Synchronized single-owner output gate (UCI_Output + Search_Integration)
   Check ("Initial output pipe not broken", not UCI_Output.Is_Pipe_Broken);
   UCI_Output.Put_Line_Sync ("info string [v39] output gate sync ok");
   UCI_Output.Flush_Sync;
   Search_Integration.Put_Line_Sync ("info string [v39] integration sync ok");
   Check ("Output pipe still intact after flushed sync", not UCI_Output.Is_Pipe_Broken);

   --  3. Reproducer & boundary tests for UCI_Protocol.Parse_Setoption
   --     Bug U-2: 14-char "setoption name" previously raised Constraint_Error!
   declare
      R14 : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption ("setoption name");
      R15 : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption ("setoption name ");
      R09 : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption ("setoption");
      R10 : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption ("setoption ");
      S_CH : constant String := "setoption name Clear Hash";
      S_MO : constant String := "setoption name Move Overhead value 250";
      S_VD : constant String := "setoption name Verify_Depth value 12";
      RCH : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption (S_CH);
      RHV : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption ("setoption name Hash value");
      RMO : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption (S_MO);
      RVD : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption (S_VD);
      RNV : constant UCI_Protocol.Setoption_Parse_Result :=
        UCI_Protocol.Parse_Setoption ("setoption name Hash");
   begin
      Check ("14-char 'setoption name' returns Valid=False without Constraint_Error", not R14.Valid);
      Check ("15-char 'setoption name ' returns Valid=False", not R15.Valid);
      Check ("'setoption' returns Valid=False", not R09.Valid);
      Check ("'setoption ' returns Valid=False", not R10.Valid);
      Check ("'setoption name Clear Hash' valid without value",
             RCH.Valid and then not RCH.Has_Value
             and then S_CH (RCH.Name_Start .. RCH.Name_End) = "Clear Hash");
      Check ("'setoption name Hash value' valid with empty Opt_Value",
             RHV.Valid and then not RHV.Has_Value);
      Check ("'setoption name Move Overhead value 250' parses name and value",
             RMO.Valid and then RMO.Has_Value
             and then S_MO (RMO.Name_Start .. RMO.Name_End) = "Move Overhead"
             and then S_MO (RMO.Value_Start .. RMO.Value_End) = "250");
      Check ("'setoption name Verify_Depth value 12' parses name and value",
             RVD.Valid and then RVD.Has_Value
             and then S_VD (RVD.Name_Start .. RVD.Name_End) = "Verify_Depth"
             and then S_VD (RVD.Value_Start .. RVD.Value_End) = "12");
      Check ("'setoption name Hash' missing value yields Has_Value=False",
             RNV.Valid and then not RNV.Has_Value);
   end;

   --  4. Parse_Position short/edge inputs (no index violations)
   Check ("'position' -> Pos_Invalid",
          UCI_Protocol.Parse_Position ("position").Mode = UCI_Protocol.Pos_Invalid);
   Check ("'position fen' -> Pos_Invalid",
          UCI_Protocol.Parse_Position ("position fen").Mode = UCI_Protocol.Pos_Invalid);
   Check ("'position fen ' -> Pos_Invalid",
          UCI_Protocol.Parse_Position ("position fen ").Mode = UCI_Protocol.Pos_Invalid);
   Check ("'position fen x moves' -> Pos_FEN empty moves",
          UCI_Protocol.Parse_Position ("position fen x moves").Mode = UCI_Protocol.Pos_FEN
          and then UCI_Protocol.Parse_Position ("position fen x moves").Has_Moves);

   --  5. Atomic cross-task visibility option toggle & trace path
   Search_Integration.Trace_Root_Decisions := False;
   Check ("Trace_Root_Decisions default False", not Search_Integration.Trace_Root_Decisions);
   Search_Integration.Trace_Root_Decisions := True;
   Check ("Trace_Root_Decisions True", Search_Integration.Trace_Root_Decisions);
   Search_Integration.Trace_Decision ("Test_Stage", 13, 29, 0, "audit");
   Search_Integration.Trace_Root_Decisions := False;

   --  6. Heuristic options & Time_Management option bounds
   Search_Integration.Set_Heuristic_Option ("castle_bonus", 120);
   Search_Integration.Set_Heuristic_Option ("development_bonus", 60);
   Search_Integration.Set_Heuristic_Option ("queen_tempo_penalty", 90);
   Search_Integration.Set_Heuristic_Option ("central_pawn_bonus", 75);
   Search_Integration.Set_Heuristic_Option ("defended_piece_bonus", 40);
   Search_Integration.Set_Heuristic_Option ("mobility_weight", 20);
   --  Restore defaults
   Search_Integration.Set_Heuristic_Option ("castle_bonus", 80);
   Search_Integration.Set_Heuristic_Option ("development_bonus", 40);
   Search_Integration.Set_Heuristic_Option ("queen_tempo_penalty", 60);
   Search_Integration.Set_Heuristic_Option ("central_pawn_bonus", 50);
   Search_Integration.Set_Heuristic_Option ("defended_piece_bonus", 25);
   Search_Integration.Set_Heuristic_Option ("mobility_weight", 10);

   Time_Management.Set_Move_Overhead (-50);
   Check ("Move Overhead clamps below min to 10",
          Time_Management.Move_Overhead = Time_Management.Min_Move_Overhead_Ms);
   Time_Management.Set_Move_Overhead (99_999);
   Check ("Move Overhead clamps above max to 500",
          Time_Management.Move_Overhead = Time_Management.Max_Move_Overhead_Ms);
   Time_Management.Set_Move_Overhead (Time_Management.Default_Move_Overhead_Ms);
   Check ("Move Overhead restores default 30", Time_Management.Move_Overhead = 30);

   --  7. TT_Table + Tactical_Search hash sizing/clear safety
   TT_Table.Init_TT (4);
   Check ("TT_Table initialized to 4 MB", TT_Table.Current_Size_MB = 4);
   Tactical_Search.Set_Hash_MB (4);
   Tactical_Search.Clear_TT;
   Check ("Tactical_Search resized cleanly without 0 entries",
          Tactical_Search.Current_Hash_Entries > 0);
   TT_Table.Resize_TT (1);
   Check ("TT_Table resized to Min 1 MB", TT_Table.Current_Size_MB = 1);
   TT_Table.Resize_TT (0);
   Check ("TT_Table clamps 0 MB to 1 MB", TT_Table.Current_Size_MB = 1);

   --  8. Strict numeric parser rejection of malformed values
   declare
      V : Integer := 42;
      L : Long_Long_Integer := 42;
      O : Boolean := False;
      M : Time_Management.Milliseconds := 42;
   begin
      Check ("Integer rejects underscore 1_000",
             not UCI_Protocol.Try_Parse_Integer_Strict ("1_000", V) and then V = 0);
      Check ("Integer rejects overflow 99999999999",
             not UCI_Protocol.Try_Parse_Integer_Strict ("99999999999", V));
      Check ("Nodes rejects 0",
             not UCI_Protocol.Try_Parse_Nodes_Strict ("0", L));
      Check ("Ms saturates huge token cleanly",
             UCI_Protocol.Try_Parse_Ms_Strict ("999999999999999999999999", M, O) and then O);
   end;

   Ada.Text_IO.Put_Line
     ("Passed:" & Natural'Image (Passed) & ", Failed:" & Natural'Image (Failed));
   if Failed = 0 then
      Ada.Text_IO.Put_Line ("TEST_V0991739_IO_OPTIONS: ALL PASS");
   else
      Ada.Text_IO.Put_Line ("TEST_V0991739_IO_OPTIONS: FAIL");
   end if;
end Test_V0991739_IO_Options;
