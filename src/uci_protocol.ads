-------------------------------------------------------------------------------
--  PRECHESS UCI - TYPED ADA 2022 UCI PROTOCOL PARSER & LIFECYCLE SPECIFICATION
--
--  Module:        UCI_Protocol
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Standard:      GNAT FSF GCC (-gnat2022)
--  Author:        Arthur Matheus (UCI Protocol & Robustness Layer)
--  Date:          2026
--
--  PURPOSE:
--  Separates bounded line normalization, strict character-validated decimal
--  parsing, discriminated UCI command/error models, and search lifecycle
--  state from engine mutation and console I/O so every protocol boundary is
--  unit-testable and immune to unhandled Constraint_Error or partial state
--  mutation.
-------------------------------------------------------------------------------

with Time_Management;

package UCI_Protocol is

   Engine_Version_Label : constant String := "0.9.9.17.41-FIX";
   Engine_ID_Name       : constant String := "Prechess UCI 0.9.9.17.41-FIX";
   Engine_ID_Author     : constant String :=
     "Strapasson Jose Lauro, Legacy 0.7.8 & Arthur Matheus, subsequent unofficial fixes";

   Line_Max      : constant := 65_536;
   Error_Msg_Max : constant := 192;

   subtype Line_Index    is Positive range 1 .. Line_Max;
   subtype Error_Length  is Natural range 0 .. Error_Msg_Max;
   subtype Error_Message is String (1 .. Error_Msg_Max);

   type Parse_Error_Code is
     (No_Error,
      Empty_Command,
      Missing_Value,
      Invalid_Number,
      Out_Of_Range,
      Invalid_Move,
      Invalid_FEN,
      Conflicting_Arguments,
      Line_Too_Long);

   type Parse_Error is record
      Code           : Parse_Error_Code := No_Error;
      Message        : Error_Message    := [others => ' '];
      Message_Length : Error_Length     := 0;
   end record;

   function Make_Error
     (Code : Parse_Error_Code;
      Msg  : String) return Parse_Error
     with Post => Make_Error'Result.Code = Code;

   function Error_Text (Err : Parse_Error) return String
     with Post => Error_Text'Result'Length = Err.Message_Length;

   type Command_Kind is
     (Cmd_Unknown,
      Cmd_Empty,
      Cmd_UCI,
      Cmd_Debug_On,
      Cmd_Debug_Off,
      Cmd_Register,
      Cmd_IsReady,
      Cmd_UCINewGame,
      Cmd_SetOption,
      Cmd_Position,
      Cmd_Go,
      Cmd_PonderHit,
      Cmd_Stop,
      Cmd_Quit,
      Cmd_Board,
      Cmd_Moves,
      Cmd_Help);

   type Search_Lifecycle_State is
     (State_Idle,
      State_Starting,
      State_Searching,
      State_Pondering,
      State_Stop_Requested,
      State_Synchronizing,
      State_Result_Published);

   subtype Generation_ID is Long_Long_Integer range 0 .. Long_Long_Integer'Last;

   type UCI_Go_Parameters is record
      Time_Input            : Time_Management.Go_Time_Input;
      Nodes_Limit           : Long_Long_Integer := 0;
      Mate_Target           : Natural           := 0;
      Perft_Requested       : Boolean           := False;
      Perft_Depth           : Integer           := 0;
      Infinite              : Boolean           := False;
      Ponder                : Boolean           := False;
      Searchmoves_Requested : Boolean           := False;
      Searchmoves_Start     : Natural           := 1;
      Searchmoves_End       : Natural           := 0;
      Bad_Token_Count       : Natural           := 0;
      First_Error           : Parse_Error;
   end record;

   type Setoption_Parse_Result is record
      Valid       : Boolean := False;
      Name_Start  : Natural := 1;
      Name_End    : Natural := 0;
      Has_Value   : Boolean := False;
      Value_Start : Natural := 1;
      Value_End   : Natural := 0;
   end record;

   type Position_Mode is (Pos_Invalid, Pos_Startpos, Pos_FEN);

   type Position_Parse_Result is record
      Mode        : Position_Mode := Pos_Invalid;
      FEN_Start   : Natural       := 1;
      FEN_End     : Natural       := 0;
      Has_Moves   : Boolean       := False;
      Moves_Start : Natural       := 1;
      Moves_End   : Natural       := 0;
   end record;

   --  Collapses ASCII whitespace (space, HT, CR, LF) and control bytes
   --  (NUL .. US, DEL) into single spaces, trimmed at both ends.
   function Normalize_Line (S : String) return String
     with Post => Normalize_Line'Result'Length <= S'Length;

   function Is_Known_Command_Token (Tok : String) return Boolean;
   function Classify_Command (Cmd : String) return Command_Kind;
   function Strip_Unknown_Leading_Tokens (Cmd : String) return String
     with Post => Strip_Unknown_Leading_Tokens'Result'Length <= Cmd'Length;

   --  Strict character-validated decimal parsers (never raise Constraint_Error,
   --  reject Ada underscores/exponents/whitespace).
   function Try_Parse_Integer_Strict
     (S     : String;
      Value : out Integer) return Boolean;

   function Try_Parse_Ms_Strict
     (S          : String;
      Value      : out Time_Management.Milliseconds;
      Overflowed : out Boolean) return Boolean;

   function Try_Parse_Nodes_Strict
     (S     : String;
      Value : out Long_Long_Integer) return Boolean;

   function Parse_Setoption (Cmd : String) return Setoption_Parse_Result;
   function Parse_Position  (Cmd : String) return Position_Parse_Result;

   procedure Parse_Go
     (Cmd      : String;
      Is_White : Boolean;
      Result   : out UCI_Go_Parameters);

   function Is_UCI_Go_Keyword (Lower_Tok : String) return Boolean;

end UCI_Protocol;
