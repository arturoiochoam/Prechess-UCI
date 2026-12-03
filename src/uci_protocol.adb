-------------------------------------------------------------------------------
--  PRECHESS UCI - TYPED ADA 2022 UCI PROTOCOL PARSER & LIFECYCLE BODY
--
--  Module:        UCI_Protocol
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Standard:      GNAT FSF GCC (-gnat2022)
-------------------------------------------------------------------------------

with Ada.Characters.Handling;
with Ada.Characters.Latin_1;
with Ada.Strings.Fixed;

package body UCI_Protocol is

   function Is_Control_Or_Space (C : Character) return Boolean is
      Pos : constant Natural := Character'Pos (C);
   begin
      return Pos <= 32 or else C = Ada.Characters.Latin_1.DEL;
   end Is_Control_Or_Space;

   function Make_Error
     (Code : Parse_Error_Code;
      Msg  : String) return Parse_Error
   is
      R : Parse_Error;
      L : constant Error_Length := Error_Length'Min (Error_Msg_Max, Msg'Length);
   begin
      R.Code           := Code;
      R.Message_Length := L;
      if L > 0 then
         R.Message (1 .. L) := Msg (Msg'First .. Msg'First + L - 1);
      end if;
      return R;
   end Make_Error;

   function Error_Text (Err : Parse_Error) return String is
   begin
      return Err.Message (1 .. Err.Message_Length);
   end Error_Text;

   function Normalize_Line (S : String) return String is
      Buf      : String (1 .. S'Length) := [others => ' '];
      Len      : Natural := 0;
      In_Space : Boolean := True;
   begin
      for Ch of S loop
         if Is_Control_Or_Space (Ch) then
            if not In_Space then
               Len := Len + 1;
               Buf (Len) := ' ';
               In_Space := True;
            end if;
         else
            Len := Len + 1;
            Buf (Len) := Ch;
            In_Space := False;
         end if;
      end loop;
      if Len > 0 and then Buf (Len) = ' ' then
         Len := Len - 1;
      end if;
      return Buf (1 .. Len);
   end Normalize_Line;

   function Is_Known_Command_Token (Tok : String) return Boolean is
      Low : constant String := Ada.Characters.Handling.To_Lower (Tok);
   begin
      return Low = "uci" or else Low = "debug" or else Low = "isready"
        or else Low = "setoption" or else Low = "register"
        or else Low = "ucinewgame" or else Low = "position"
        or else Low = "go" or else Low = "stop" or else Low = "ponderhit"
        or else Low = "quit" or else Low = "board"
        or else Low = "moves" or else Low = "help";
   end Is_Known_Command_Token;

   function First_Token_Lower (Cmd : String) return String is
      Start_Pos : constant Integer :=
        Ada.Strings.Fixed.Index_Non_Blank (Cmd);
      End_Pos   : Integer;
   begin
      if Start_Pos = 0 then
         return "";
      end if;
      End_Pos := Ada.Strings.Fixed.Index (Cmd (Start_Pos .. Cmd'Last), " ");
      if End_Pos = 0 then
         End_Pos := Cmd'Last;
      else
         End_Pos := End_Pos - 1;
      end if;
      return Ada.Characters.Handling.To_Lower (Cmd (Start_Pos .. End_Pos));
   end First_Token_Lower;

   function Classify_Command (Cmd : String) return Command_Kind is
      First_Tok : constant String := First_Token_Lower (Cmd);
      Norm_Full : constant String :=
        Ada.Strings.Fixed.Trim (Ada.Characters.Handling.To_Lower (Cmd), Ada.Strings.Both);
   begin
      if First_Tok = "" then
         return Cmd_Empty;
      elsif First_Tok = "uci" and then Norm_Full = "uci" then
         return Cmd_UCI;
      elsif First_Tok = "debug" then
         if Norm_Full = "debug on" then
            return Cmd_Debug_On;
         elsif Norm_Full = "debug off" then
            return Cmd_Debug_Off;
         else
            return Cmd_Unknown;
         end if;
      elsif First_Tok = "register" then
         return Cmd_Register;
      elsif First_Tok = "isready" then
         return Cmd_IsReady;
      elsif First_Tok = "ucinewgame" then
         return Cmd_UCINewGame;
      elsif First_Tok = "setoption" then
         return Cmd_SetOption;
      elsif First_Tok = "position" then
         return Cmd_Position;
      elsif First_Tok = "go" then
         return Cmd_Go;
      elsif First_Tok = "ponderhit" and then Norm_Full = "ponderhit" then
         return Cmd_PonderHit;
      elsif First_Tok = "stop" then
         return Cmd_Stop;
      elsif First_Tok = "quit" then
         return Cmd_Quit;
      elsif First_Tok = "board" then
         return Cmd_Board;
      elsif First_Tok = "moves" then
         return Cmd_Moves;
      elsif First_Tok = "help" then
         return Cmd_Help;
      else
         return Cmd_Unknown;
      end if;
   end Classify_Command;

   function Strip_Unknown_Leading_Tokens (Cmd : String) return String is
      Pos     : Integer := Cmd'First;
      End_Tok : Integer;
   begin
      while Pos <= Cmd'Last loop
         while Pos <= Cmd'Last and then Cmd (Pos) = ' ' loop
            Pos := Pos + 1;
         end loop;
         exit when Pos > Cmd'Last;
         End_Tok := Ada.Strings.Fixed.Index (Cmd (Pos .. Cmd'Last), " ");
         if End_Tok = 0 then
            End_Tok := Cmd'Last;
         else
            End_Tok := End_Tok - 1;
         end if;
         if Is_Known_Command_Token (Cmd (Pos .. End_Tok)) then
            --  Preserve exact suffix case (critical for FEN / file paths),
            --  canonicalizing only the leading command token lowercase if needed.
            declare
               Tok_Low : constant String :=
                 Ada.Characters.Handling.To_Lower (Cmd (Pos .. End_Tok));
            begin
               if End_Tok = Cmd'Last then
                  return Tok_Low;
               else
                  return Ada.Strings.Fixed.Trim
                    (Tok_Low & Cmd (End_Tok + 1 .. Cmd'Last), Ada.Strings.Right);
               end if;
            end;
         end if;
         Pos := End_Tok + 2;
      end loop;
      return "";
   end Strip_Unknown_Leading_Tokens;

   --  Core overflow-safe signed decimal parser over 64-bit Long_Long_Integer
   --  with explicit digit checks and zero exception propagation.
   function Try_Parse_Decimal_LL
     (S          : String;
      Min_Val    : Long_Long_Integer;
      Max_Val    : Long_Long_Integer;
      Saturate   : Boolean;
      Value      : out Long_Long_Integer;
      Overflowed : out Boolean) return Boolean
   is
      T         : constant String := Ada.Strings.Fixed.Trim (S, Ada.Strings.Both);
      Idx       : Integer := T'First;
      Neg       : Boolean := False;
      Acc       : Long_Long_Integer := 0;
      Limit     : Long_Long_Integer;
      Cutoff    : Long_Long_Integer;
      Cut_Rem   : Long_Long_Integer;
      Digit     : Long_Long_Integer;
   begin
      Value      := 0;
      Overflowed := False;
      if T'Length = 0 then
         return False;
      end if;

      if T (Idx) = '-' then
         Neg := True;
         Idx := Idx + 1;
      elsif T (Idx) = '+' then
         Idx := Idx + 1;
      end if;

      if Idx > T'Last then
         return False;
      end if;

      for K in Idx .. T'Last loop
         if T (K) not in '0' .. '9' then
            return False;
         end if;
      end loop;

      --  Accumulate in negative domain so Long_Long_Integer'First never overflows.
      Limit   := (if Neg then Min_Val else -Max_Val);
      Cutoff  := Limit / 10;
      Cut_Rem := -(Limit rem 10);

      for K in Idx .. T'Last loop
         Digit := Long_Long_Integer (Character'Pos (T (K)) - Character'Pos ('0'));
         if Acc < Cutoff or else (Acc = Cutoff and then Digit > Cut_Rem) then
            Overflowed := True;
            if Saturate then
               Value := (if Neg then Min_Val else Max_Val);
               return True;
            else
               Value := 0;
               return False;
            end if;
         end if;
         Acc := Acc * 10 - Digit;
      end loop;

      if Neg then
         if Acc < Min_Val then
            Overflowed := True;
            if Saturate then
               Value := Min_Val;
               return True;
            end if;
            Value := 0;
            return False;
         end if;
         Value := Acc;
      else
         --  -Acc is safe because Limit >= -Max_Val >= Long_Long_Integer'First + 1
         --  when Max_Val <= Long_Long_Integer'Last.
         if -Acc > Max_Val then
            Overflowed := True;
            if Saturate then
               Value := Max_Val;
               return True;
            end if;
            Value := 0;
            return False;
         end if;
         Value := -Acc;
      end if;
      return True;
   end Try_Parse_Decimal_LL;

   function Try_Parse_Integer_Strict
     (S     : String;
      Value : out Integer) return Boolean
   is
      Tmp : Long_Long_Integer;
      Ov  : Boolean;
   begin
      if Try_Parse_Decimal_LL
        (S,
         Min_Val    => Long_Long_Integer (Integer'First),
         Max_Val    => Long_Long_Integer (Integer'Last),
         Saturate   => False,
         Value      => Tmp,
         Overflowed => Ov)
      then
         Value := Integer (Tmp);
         return True;
      end if;
      Value := 0;
      return False;
   end Try_Parse_Integer_Strict;

   function Try_Parse_Ms_Strict
     (S          : String;
      Value      : out Time_Management.Milliseconds;
      Overflowed : out Boolean) return Boolean
   is
      Tmp : Long_Long_Integer;
   begin
      if Try_Parse_Decimal_LL
        (S,
         Min_Val    => Long_Long_Integer (Time_Management.Milliseconds'First),
         Max_Val    => Long_Long_Integer (Time_Management.Milliseconds'Last),
         Saturate   => True,
         Value      => Tmp,
         Overflowed => Overflowed)
      then
         Value := Time_Management.Milliseconds (Tmp);
         return True;
      end if;
      Value := 0;
      return False;
   end Try_Parse_Ms_Strict;

   function Try_Parse_Nodes_Strict
     (S     : String;
      Value : out Long_Long_Integer) return Boolean
   is
      Tmp : Long_Long_Integer;
      Ov  : Boolean;
   begin
      if Try_Parse_Decimal_LL
        (S,
         Min_Val    => 0,
         Max_Val    => Long_Long_Integer'Last,
         Saturate   => False,
         Value      => Tmp,
         Overflowed => Ov)
        and then Tmp > 0
      then
         Value := Tmp;
         return True;
      end if;
      Value := 0;
      return False;
   end Try_Parse_Nodes_Strict;

   function Parse_Setoption (Cmd : String) return Setoption_Parse_Result is
      Res       : Setoption_Parse_Result;
      Low_Cmd   : constant String := Ada.Characters.Handling.To_Lower (Cmd);
      Name_Pos  : Integer := 0;
      Value_Pos : Integer := 0;
      NS, NE    : Integer;
      VS, VE    : Integer;
   begin
      --  Match " name " after "setoption" so substring "name" cannot misfire.
      if Low_Cmd'Length >= 10
        and then Low_Cmd (Low_Cmd'First .. Low_Cmd'First + 9) = "setoption "
      then
         if Low_Cmd'Length >= 15
           and then Low_Cmd (Low_Cmd'First + 10 .. Low_Cmd'First + 14) = "name "
         then
            Name_Pos := Low_Cmd'First + 10;
         else
            Name_Pos := Ada.Strings.Fixed.Index (Low_Cmd, " name ");
            if Name_Pos > 0 then
               Name_Pos := Name_Pos + 1;
            end if;
         end if;
      end if;

      if Name_Pos = 0 or else Name_Pos + 5 > Cmd'Last then
         return Res;
      end if;

      Value_Pos := Ada.Strings.Fixed.Index
        (Low_Cmd (Name_Pos + 5 .. Low_Cmd'Last), " value ");

      NS := Name_Pos + 5;
      NE := (if Value_Pos > 0 then Value_Pos - 1 else Cmd'Last);
      while NS <= NE and then Cmd (NS) = ' ' loop
         NS := NS + 1;
      end loop;
      while NE >= NS and then Cmd (NE) = ' ' loop
         NE := NE - 1;
      end loop;

      if NS > NE then
         return Res;
      end if;

      Res.Valid      := True;
      Res.Name_Start := NS;
      Res.Name_End   := NE;

      if Value_Pos > 0 then
         Res.Has_Value := True;
         VS := Value_Pos + 7;
         VE := Cmd'Last;
         while VS <= VE and then Cmd (VS) = ' ' loop
            VS := VS + 1;
         end loop;
         while VE >= VS and then Cmd (VE) = ' ' loop
            VE := VE - 1;
         end loop;
         if VS <= VE then
            Res.Value_Start := VS;
            Res.Value_End   := VE;
         end if;
      end if;

      return Res;
   end Parse_Setoption;

   function Parse_Position (Cmd : String) return Position_Parse_Result is
      Res       : Position_Parse_Result;
      Low_Cmd   : constant String := Ada.Characters.Handling.To_Lower (Cmd);
      Moves_Idx : Integer := 0;
   begin
      if Low_Cmd = "position startpos"
        or else (Low_Cmd'Length > 18
                 and then Low_Cmd (Low_Cmd'First .. Low_Cmd'First + 17) = "position startpos ")
      then
         Res.Mode := Pos_Startpos;
         Moves_Idx := Ada.Strings.Fixed.Index (Low_Cmd, " moves ");
         if Moves_Idx > 0 then
            Res.Has_Moves   := True;
            Res.Moves_Start := Moves_Idx + 7;
            Res.Moves_End   := Cmd'Last;
         elsif Low_Cmd'Length >= 6
           and then Low_Cmd (Low_Cmd'Last - 5 .. Low_Cmd'Last) = " moves"
         then
            Res.Has_Moves   := True;
            Res.Moves_Start := Cmd'Last + 1;
            Res.Moves_End   := Cmd'Last;
         end if;
         return Res;
      end if;

      if Low_Cmd'Length > 13
        and then Low_Cmd (Low_Cmd'First .. Low_Cmd'First + 12) = "position fen "
      then
         declare
            Fen_Start : constant Integer := Cmd'First + 13;
         begin
            Moves_Idx := Ada.Strings.Fixed.Index
              (Low_Cmd (Fen_Start .. Low_Cmd'Last), " moves ");
            if Moves_Idx > 0 then
               Res.Mode        := Pos_FEN;
               Res.FEN_Start   := Fen_Start;
               Res.FEN_End     := Moves_Idx - 1;
               Res.Has_Moves   := True;
               Res.Moves_Start := Moves_Idx + 7;
               Res.Moves_End   := Cmd'Last;
            elsif Low_Cmd'Length >= Fen_Start + 5
              and then Low_Cmd (Low_Cmd'Last - 5 .. Low_Cmd'Last) = " moves"
            then
               Res.Mode        := Pos_FEN;
               Res.FEN_Start   := Fen_Start;
               Res.FEN_End     := Low_Cmd'Last - 6;
               Res.Has_Moves   := True;
               Res.Moves_Start := Cmd'Last + 1;
               Res.Moves_End   := Cmd'Last;
            else
               Res.Mode      := Pos_FEN;
               Res.FEN_Start := Fen_Start;
               Res.FEN_End   := Cmd'Last;
            end if;
            while Res.FEN_End >= Res.FEN_Start and then Cmd (Res.FEN_End) = ' ' loop
               Res.FEN_End := Res.FEN_End - 1;
            end loop;
            if Res.FEN_Start > Res.FEN_End then
               Res.Mode := Pos_Invalid;
            end if;
         end;
      end if;
      return Res;
   end Parse_Position;

   function Is_UCI_Go_Keyword (Lower_Tok : String) return Boolean is
   begin
      return Lower_Tok = "wtime" or else Lower_Tok = "btime"
        or else Lower_Tok = "winc" or else Lower_Tok = "binc"
        or else Lower_Tok = "movestogo" or else Lower_Tok = "movetime"
        or else Lower_Tok = "depth" or else Lower_Tok = "nodes"
        or else Lower_Tok = "mate" or else Lower_Tok = "infinite"
        or else Lower_Tok = "ponder" or else Lower_Tok = "perft"
        or else Lower_Tok = "searchmoves";
   end Is_UCI_Go_Keyword;

   procedure Parse_Go
     (Cmd      : String;
      Is_White : Boolean;
      Result   : out UCI_Go_Parameters)
   is
      Pos : Integer := Cmd'First;

      function Next_Token (Tok_Start, Tok_End : out Integer) return Boolean is
      begin
         Tok_Start := Ada.Strings.Fixed.Index_Non_Blank (Cmd (Pos .. Cmd'Last));
         if Tok_Start = 0 then
            Tok_End := 0;
            return False;
         end if;
         Tok_End := Ada.Strings.Fixed.Index (Cmd (Tok_Start .. Cmd'Last), " ");
         if Tok_End = 0 then
            Tok_End := Cmd'Last;
            Pos := Cmd'Last + 1;
         else
            Pos := Tok_End + 1;
            Tok_End := Tok_End - 1;
         end if;
         return True;
      end Next_Token;

      procedure Record_Err (Code : Parse_Error_Code; Msg : String) is
      begin
         Result.Bad_Token_Count := Result.Bad_Token_Count + 1;
         if Result.First_Error.Code = No_Error then
            Result.First_Error := Make_Error (Code, Msg);
         end if;
      end Record_Err;

      TS, TE : Integer;
   begin
      Result := (Time_Input => (Is_White => Is_White, others => <>), others => <>);

      if Next_Token (TS, TE) then
         if Ada.Characters.Handling.To_Lower (Cmd (TS .. TE)) /= "go" then
            Pos := Cmd'First;
         end if;
      end if;

      while Next_Token (TS, TE) loop
         declare
            Tok : constant String := Ada.Characters.Handling.To_Lower (Cmd (TS .. TE));
            VS, VE : Integer;
            Tmp_Ms : Time_Management.Milliseconds;
            Ov     : Boolean;
            Tmp_I  : Integer;
            Tmp_N  : Long_Long_Integer;
         begin
            if Tok = "wtime" or else Tok = "btime"
              or else Tok = "winc" or else Tok = "binc"
              or else Tok = "movetime"
            then
               if Next_Token (VS, VE) then
                  if Try_Parse_Ms_Strict (Cmd (VS .. VE), Tmp_Ms, Ov) then
                     declare
                        Safe_Ms : constant Time_Management.Milliseconds :=
                          Time_Management.Milliseconds'Max (0, Tmp_Ms);
                     begin
                        if Tok = "wtime" then
                           Result.Time_Input.WTime       := Safe_Ms;
                           Result.Time_Input.WTime_Given := True;
                           Result.Time_Input.Clock_Given := True;
                        elsif Tok = "btime" then
                           Result.Time_Input.BTime       := Safe_Ms;
                           Result.Time_Input.BTime_Given := True;
                           Result.Time_Input.Clock_Given := True;
                        elsif Tok = "winc" then
                           Result.Time_Input.WInc       := Safe_Ms;
                           Result.Time_Input.WInc_Given := True;
                        elsif Tok = "binc" then
                           Result.Time_Input.BInc       := Safe_Ms;
                           Result.Time_Input.BInc_Given := True;
                        else
                           Result.Time_Input.Move_Time       := Safe_Ms;
                           Result.Time_Input.Move_Time_Given := True;
                        end if;
                     end;
                  else
                     Record_Err (Invalid_Number, "go " & Tok & " ignored: " & Cmd (VS .. VE));
                  end if;
               else
                  Record_Err (Missing_Value, "go " & Tok & " missing value");
               end if;
            elsif Tok = "movestogo" then
               if Next_Token (VS, VE) then
                  if Try_Parse_Integer_Strict (Cmd (VS .. VE), Tmp_I) then
                     if Tmp_I > 0 then
                        Result.Time_Input.Moves_To_Go       := Tmp_I;
                        Result.Time_Input.Moves_To_Go_Given := True;
                     end if;
                  else
                     Record_Err (Invalid_Number, "go movestogo ignored: " & Cmd (VS .. VE));
                  end if;
               else
                  Record_Err (Missing_Value, "go movestogo missing value");
               end if;
            elsif Tok = "depth" then
               if Next_Token (VS, VE) then
                  if Try_Parse_Integer_Strict (Cmd (VS .. VE), Tmp_I) then
                     if Tmp_I > 0 then
                        Result.Time_Input.Depth       := Tmp_I;
                        Result.Time_Input.Depth_Given := True;
                     end if;
                  else
                     Record_Err (Invalid_Number, "go depth ignored: " & Cmd (VS .. VE));
                  end if;
               else
                  Record_Err (Missing_Value, "go depth missing value");
               end if;
            elsif Tok = "nodes" then
               if Next_Token (VS, VE) then
                  if Try_Parse_Nodes_Strict (Cmd (VS .. VE), Tmp_N) then
                     Result.Nodes_Limit            := Tmp_N;
                     Result.Time_Input.Nodes       := Tmp_N;
                     Result.Time_Input.Nodes_Given := True;
                  else
                     Record_Err (Invalid_Number, "go nodes ignored: " & Cmd (VS .. VE));
                  end if;
               else
                  Record_Err (Missing_Value, "go nodes missing value");
               end if;
            elsif Tok = "mate" then
               if Next_Token (VS, VE) then
                  if Try_Parse_Integer_Strict (Cmd (VS .. VE), Tmp_I) then
                     Result.Mate_Target := Natural'Max (0, Tmp_I);
                  else
                     Record_Err (Invalid_Number, "go mate ignored: " & Cmd (VS .. VE));
                  end if;
               else
                  Record_Err (Missing_Value, "go mate missing value");
               end if;
            elsif Tok = "perft" then
               Result.Perft_Requested := True;
               if Next_Token (VS, VE) then
                  if Try_Parse_Integer_Strict (Cmd (VS .. VE), Tmp_I) then
                     Result.Perft_Depth := Tmp_I;
                  else
                     Result.Perft_Depth := -1;
                     Record_Err (Invalid_Number, "go perft ignored: " & Cmd (VS .. VE));
                  end if;
               else
                  Result.Perft_Depth := -1;
                  Record_Err (Missing_Value, "go perft missing value");
               end if;
            elsif Tok = "infinite" then
               Result.Infinite            := True;
               Result.Time_Input.Infinite := True;
            elsif Tok = "ponder" then
               Result.Ponder            := True;
               Result.Time_Input.Ponder := True;
            elsif Tok = "searchmoves" then
               Result.Searchmoves_Requested := True;
               Result.Searchmoves_Start     := Pos;
               Result.Searchmoves_End       := Pos - 1;
               declare
                  Saved_Pos : Integer;
               begin
                  loop
                     Saved_Pos := Pos;
                     exit when not Next_Token (VS, VE);
                     if Is_UCI_Go_Keyword
                       (Ada.Characters.Handling.To_Lower (Cmd (VS .. VE)))
                     then
                        Pos := Saved_Pos;
                        exit;
                     end if;
                     if Result.Searchmoves_Start > Result.Searchmoves_End then
                        Result.Searchmoves_Start := VS;
                     end if;
                     Result.Searchmoves_End := VE;
                  end loop;
               end;
            end if;
         end;
      end loop;
   end Parse_Go;

end UCI_Protocol;
