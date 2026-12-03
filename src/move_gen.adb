-------------------------------------------------------------------------------
--  PRECHESS UCI - LEGAL MOVE GENERATOR & PERFT VERIFICATION ENGINE
--
--  Module:        Move_Gen (Body)
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Standard:      GNAT Community / FSF GCC (-gnat2022)
--  Author:        Arthur Matheus (Perft & Legal Move Engine)
--  Date:          2026
-------------------------------------------------------------------------------

with Pvalidade;        use Pvalidade;
with Move_Validation;
with UCI_Output;
with Ada.Strings;      use Ada.Strings;
with Ada.Strings.Fixed;

package body Move_Gen is

   function Move_To_UCI (M : Move_Rec) return String is
   begin
      if M.From not in 1 .. 64 or else M.To not in 1 .. 64 then
         return "0000";
      end if;
      declare
         F_File : constant Character :=
           Character'Val (Character'Pos ('a') + Move_Validation.File_Of (M.From) - 1);
         F_Rank : constant Character :=
           Character'Val (Character'Pos ('1') + Move_Validation.Rank_Of (M.From) - 1);
         T_File : constant Character :=
           Character'Val (Character'Pos ('a') + Move_Validation.File_Of (M.To) - 1);
         T_Rank : constant Character :=
           Character'Val (Character'Pos ('1') + Move_Validation.Rank_Of (M.To) - 1);
         P : constant String :=
           (case M.Promo is
               when 20 => "q", when 7 => "r", when 3 => "b", when 4 => "n",
               when others => "");
      begin
         return F_File & F_Rank & T_File & T_Rank & P;
      end;
   end Move_To_UCI;

   ----------------------------------------------------------------------------
   procedure Append (L : in out Move_List; F, T, P : Integer) is
   begin
      if L.N < Max_Moves then
         L.N := L.N + 1;
         L.V (L.N) := (From => F, To => T, Promo => P);
      end if;
   end Append;

   function Own (Piece : Integer; White : Boolean) return Boolean is
     (Piece /= 0
       and then ((White and then Piece > 0)
                  or else (not White and then Piece < 0)));

   type Delta_Pair is record DR, DF : Integer; end record;
   type Delta_List is array (Positive range <>) of Delta_Pair;
   Knight_D : constant Delta_List :=
     [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)];
   King_D   : constant Delta_List :=
     [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)];
   Diag_D   : constant Delta_List := [(1, 1), (1, -1), (-1, 1), (-1, -1)];
   Ortho_D  : constant Delta_List := [(1, 0), (-1, 0), (0, 1), (0, -1)];

   function Squares_Aligned (A, B : Integer) return Boolean
     with Inline;

   function Squares_Aligned (A, B : Integer) return Boolean is
      use Move_Validation;
      DR : constant Integer := Rank_Of (A) - Rank_Of (B);
      DF : constant Integer := File_Of (A) - File_Of (B);
   begin
      return DR = 0 or else DF = 0 or else abs DR = abs DF;
   end Squares_Aligned;

   ----------------------------------------------------------------------------
   --  PSEUDO-LEGAL MOVE GENERATION (DIRECT GEOMETRIC OFFSETS)
   ----------------------------------------------------------------------------
   --  Scans the mailbox board and emits all pseudo-legal moves via direct
   --  geometric offsets and ray walks (replacing the 64x64 Validade probe).
   ----------------------------------------------------------------------------
   procedure Gen_Pseudo (White : Boolean; L : in out Move_List) is
      use Move_Validation;
      Sign   : constant Integer := (if White then 1 else -1);
      Last   : constant Integer := (if White then 8 else 1);
      Start  : constant Integer := (if White then 2 else 7);
      EP     : constant Integer := En_Passant_Sq;
      K_From : constant Integer := (if White then 5 else 61);
      Piece  : Integer;
      R, F   : Integer;

      procedure Add_Pawn (A, B : Integer; Is_Promo : Boolean) is
      begin
         if Is_Promo then
            Append (L, A, B, 20);
            Append (L, A, B, 7);
            Append (L, A, B, 4);
            Append (L, A, B, 3);
         else
            Append (L, A, B, 0);
         end if;
      end Add_Pawn;

      procedure Gen_Steps (Sq, SR, SF : Integer; D : Delta_List) is
         R2, F2, T, TP : Integer;
      begin
         for I in D'Range loop
            R2 := SR + D (I).DR;
            F2 := SF + D (I).DF;
            if R2 in 1 .. 8 and then F2 in 1 .. 8 then
               T  := (R2 - 1) * 8 + F2;
               TP := Tabuleiro (T);
               if TP = 0 or else not Own (TP, White) then
                  Append (L, Sq, T, 0);
               end if;
            end if;
         end loop;
      end Gen_Steps;

      procedure Gen_Slides (Sq, SR, SF : Integer; D : Delta_List) is
         R2, F2, T, TP : Integer;
      begin
         for I in D'Range loop
            R2 := SR + D (I).DR;
            F2 := SF + D (I).DF;
            while R2 in 1 .. 8 and then F2 in 1 .. 8 loop
               T  := (R2 - 1) * 8 + F2;
               TP := Tabuleiro (T);
               if TP = 0 then
                  Append (L, Sq, T, 0);
               else
                  if not Own (TP, White) then
                     Append (L, Sq, T, 0);
                  end if;
                  exit;
               end if;
               R2 := R2 + D (I).DR;
               F2 := F2 + D (I).DF;
            end loop;
         end loop;
      end Gen_Slides;

      Piece_Start : Natural;
      K_Sort      : Move_Rec;
      J_Sort      : Natural;
   begin
      L.N := 0;
      for A in 1 .. 64 loop
         Piece := Tabuleiro (A);
         if Own (Piece, White) then
            Piece_Start := L.N;
            R := Rank_Of (A);
            F := File_Of (A);
            case abs Piece is
               when 1 =>
                  if R + Sign in 1 .. 8 then
                     declare
                        T : Integer := A + 8 * Sign;
                     begin
                        if Tabuleiro (T) = 0 then
                           Add_Pawn (A, T, R + Sign = Last);
                           if R = Start and then Tabuleiro (T + 8 * Sign) = 0 then
                              Append (L, A, T + 8 * Sign, 0);
                           end if;
                        end if;
                        for DF in -1 .. 1 loop
                           if DF /= 0 and then F + DF in 1 .. 8 then
                              T := A + 8 * Sign + DF;
                              if Tabuleiro (T) /= 0 and then not Own (Tabuleiro (T), White) then
                                 Add_Pawn (A, T, R + Sign = Last);
                              elsif EP /= 0 and then T = EP
                                and then Tabuleiro (T) = 0
                                and then R = (if White then 5 else 4)
                                and then Tabuleiro (T - 8 * Sign) = -Sign
                              then
                                 Append (L, A, T, 0);
                              end if;
                           end if;
                        end loop;
                     end;
                  end if;
               when 4 =>
                  Gen_Steps (A, R, F, Knight_D);
               when 3 =>
                  Gen_Slides (A, R, F, Diag_D);
               when 7 =>
                  Gen_Slides (A, R, F, Ortho_D);
               when 20 =>
                  Gen_Slides (A, R, F, Diag_D);
                  Gen_Slides (A, R, F, Ortho_D);
               when 999 =>
                  Gen_Steps (A, R, F, King_D);
                  if A = K_From then
                     if Is_Castle_Legal (White, Kingside => True) then
                        Append (L, K_From, (if White then 7 else 63), 0);
                     end if;
                     if Is_Castle_Legal (White, Kingside => False) then
                        Append (L, K_From, (if White then 3 else 59), 0);
                     end if;
                  end if;
               when others =>
                  null;
            end case;
            --  Restore canonical ascending To-square order per origin piece so
            --  root tie-breaking in Generate_Legal_Moves matches 1..64 scan.
            for I in Piece_Start + 2 .. L.N loop
               K_Sort := L.V (I);
               J_Sort := I - 1;
               while J_Sort >= Piece_Start + 1 and then L.V (J_Sort).To > K_Sort.To loop
                  L.V (J_Sort + 1) := L.V (J_Sort);
                  J_Sort := J_Sort - 1;
               end loop;
               L.V (J_Sort + 1) := K_Sort;
            end loop;
         end if;
      end loop;
   end Gen_Pseudo;

   ----------------------------------------------------------------------------
   --  COPY-MAKE RESTORATION STACK RECORD
   ----------------------------------------------------------------------------
   subtype Board_Copy is Pvalidade.Board_Array;
   type Saved is record
      Bd             : Board_Copy;
      WK, WQ, BK, BQ : Boolean;
      EP             : Integer;
   end record;

   procedure Save (S : out Saved) is
      use Move_Validation;
   begin
      S.Bd := Tabuleiro;   --  whole-array (block) copy
      S.WK := White_Castling_K;
      S.WQ := White_Castling_Q;
      S.BK := Black_Castling_K;
      S.BQ := Black_Castling_Q;
      S.EP := En_Passant_Sq;
   end Save;

   procedure Restore (S : Saved) is
      use Move_Validation;
   begin
      Tabuleiro := S.Bd;   --  whole-array (block) copy
      White_Castling_K := S.WK;
      White_Castling_Q := S.WQ;
      Black_Castling_K := S.BK;
      Black_Castling_Q := S.BQ;
      En_Passant_Sq    := S.EP;
   end Restore;

   ----------------------------------------------------------------------------
   --  MOVE EXECUTION (MAKE)
   ----------------------------------------------------------------------------
   procedure Make (F, T, Promo : Integer; White : Boolean) is
      use Move_Validation;
      Piece     : constant Integer := Tabuleiro (F);
      Abs_Piece : constant Integer := abs Piece;
      Sign      : constant Integer := (if White then 1 else -1);
      OldEP     : constant Integer := En_Passant_Sq;
   begin
      -- Handle En-Passant capture removal
      if Abs_Piece = 1 and then OldEP /= 0 and then T = OldEP
        and then Tabuleiro (T) = 0
        and then abs (File_Of (T) - File_Of (F)) = 1
      then
         Tabuleiro ((if White then T - 8 else T + 8)) := 0;
      end if;

      -- Handle Promotion replacement
      if Abs_Piece = 1 and then Promo /= 0
        and then (Rank_Of (T) = 1 or else Rank_Of (T) = 8)
      then
         Tabuleiro (T) := Sign * Promo;
      else
         Tabuleiro (T) := Piece;
      end if;
      Tabuleiro (F) := 0;

      -- Handle King Castling Rook jump
      if Abs_Piece = 999
        and then abs (File_Of (T) - File_Of (F)) = 2
      then
         Apply_Castle_Rook_Move
           (White_To_Move => White,
            Kingside      => File_Of (T) > File_Of (F));
      end if;

      -- Update Castling Rights
      Update_Rights_After_Move (F, T, Piece);

      -- Update En-Passant Target Square
      if Abs_Piece = 1 and then abs (T - F) = 16 then
         En_Passant_Sq := (F + T) / 2;
      else
         En_Passant_Sq := 0;
      end if;
   end Make;

   procedure Make_Move (F, T, Promo : Integer; White : Boolean) is
   begin
      pragma Assert
        (Move_Validation.Is_Valid_Board_State (Deep => False, Require_Kings => False));
      Make (F, T, Promo, White);
      pragma Assert
        (Move_Validation.Is_Valid_Board_State (Deep => False, Require_Kings => False));
   end Make_Move;

   ----------------------------------------------------------------------------
   --  LEGAL MOVE GENERATION
   ----------------------------------------------------------------------------
   procedure Generate_Legal_Moves
     (White_To_Move : Boolean;
      List          : out Move_List)
   is
      Pseudo   : Move_List;
      S        : Saved;
      King_Sq  : constant Integer := Move_Validation.Find_King (White_To_Move);
      In_Check : constant Boolean :=
        (King_Sq /= 0
         and then Move_Validation.Is_Square_Attacked
                    (King_Sq, By_White => not White_To_Move));
      Old_EP   : constant Integer := Move_Validation.En_Passant_Sq;
      Mover    : Integer;
      Is_EP    : Boolean;
      K_Check  : Integer;
      Is_Legal : Boolean;
   begin
      pragma Assert (Move_Validation.Is_Valid_Board_State (Deep => False));
      List.N := 0;
      Gen_Pseudo (White_To_Move, Pseudo);
      for I in 1 .. Pseudo.N loop
         Mover := Tabuleiro (Pseudo.V (I).From);
         Is_EP := abs Mover = 1
           and then Old_EP /= 0
           and then Pseudo.V (I).To = Old_EP
           and then Tabuleiro (Pseudo.V (I).To) = 0
           and then Move_Validation.File_Of (Pseudo.V (I).From)
                    /= Move_Validation.File_Of (Pseudo.V (I).To);

         if not In_Check
           and then King_Sq /= 0
           and then abs Mover /= 999
           and then not Is_EP
           and then not Squares_Aligned (King_Sq, Pseudo.V (I).From)
         then
            Append (List, Pseudo.V (I).From, Pseudo.V (I).To, Pseudo.V (I).Promo);
         else
            Save (S);
            Make (Pseudo.V (I).From, Pseudo.V (I).To, Pseudo.V (I).Promo, White_To_Move);
            if King_Sq = 0 then
               Is_Legal := True;
            else
               K_Check := (if abs Mover = 999 then Pseudo.V (I).To else King_Sq);
               Is_Legal := not Move_Validation.Is_Square_Attacked
                 (K_Check, By_White => not White_To_Move);
            end if;
            if Is_Legal then
               Append (List, Pseudo.V (I).From, Pseudo.V (I).To, Pseudo.V (I).Promo);
            end if;
            Restore (S);
         end if;
      end loop;
   end Generate_Legal_Moves;

   ----------------------------------------------------------------------------
   --  RECURSIVE PERFT ENGINE
   ----------------------------------------------------------------------------
   function Perft (Depth : Natural; White_To_Move : Boolean)
      return Long_Long_Integer
   is
      L        : Move_List;
      S        : Saved;
      Total    : Long_Long_Integer := 0;
      King_Sq  : Integer;
      In_Check : Boolean;
      Old_EP   : Integer;
      Mover    : Integer;
      Is_EP    : Boolean;
      K_Check  : Integer;
      Is_Legal : Boolean;
   begin
      pragma Assert (Move_Validation.Is_Valid_Board_State (Deep => False));
      if Depth = 0 then
         return 1;
      end if;
      King_Sq  := Move_Validation.Find_King (White_To_Move);
      In_Check := King_Sq /= 0
        and then Move_Validation.Is_Square_Attacked
                   (King_Sq, By_White => not White_To_Move);
      Old_EP   := Move_Validation.En_Passant_Sq;
      Gen_Pseudo (White_To_Move, L);
      for I in 1 .. L.N loop
         Mover := Tabuleiro (L.V (I).From);
         Is_EP := abs Mover = 1
           and then Old_EP /= 0
           and then L.V (I).To = Old_EP
           and then Tabuleiro (L.V (I).To) = 0
           and then Move_Validation.File_Of (L.V (I).From)
                    /= Move_Validation.File_Of (L.V (I).To);

         Save (S);
         Make (L.V (I).From, L.V (I).To, L.V (I).Promo, White_To_Move);
         if not In_Check
           and then King_Sq /= 0
           and then abs Mover /= 999
           and then not Is_EP
           and then not Squares_Aligned (King_Sq, L.V (I).From)
         then
            Is_Legal := True;
         elsif King_Sq = 0 then
            Is_Legal := True;
         else
            K_Check := (if abs Mover = 999 then L.V (I).To else King_Sq);
            Is_Legal := not Move_Validation.Is_Square_Attacked
              (K_Check, By_White => not White_To_Move);
         end if;
         if Is_Legal then
            Total := Total + Perft (Depth - 1, not White_To_Move);
         end if;
         Restore (S);
      end loop;
      return Total;
   end Perft;

   ----------------------------------------------------------------------------
   --  UCI STRING CONVERSION & DIVIDE FORMATTER
   ----------------------------------------------------------------------------
   function Img (N : Long_Long_Integer) return String is
     (Ada.Strings.Fixed.Trim (N'Image, Both));

   procedure Perft_Divide (Depth : Positive; White_To_Move : Boolean) is
      L     : Move_List;
      S     : Saved;
      Total : Long_Long_Integer := 0;
      Sub   : Long_Long_Integer;
   begin
      pragma Assert (Move_Validation.Is_Valid_Board_State (Deep => False));
      Gen_Pseudo (White_To_Move, L);
      for I in 1 .. L.N loop
         Save (S);
         Make (L.V (I).From, L.V (I).To, L.V (I).Promo, White_To_Move);
         if not Move_Validation.Is_In_Check (White_To_Move) then
            if Depth = 1 then
               Sub := 1;
            else
               Sub := Perft (Depth - 1, not White_To_Move);
            end if;
            Total := Total + Sub;
            UCI_Output.Put_Line_Sync
              (Move_To_UCI (L.V (I)) & " " & Img (Sub));
         end if;
         Restore (S);
      end loop;
      UCI_Output.Put_Line_Sync
        ("perft " & Ada.Strings.Fixed.Trim (Depth'Image, Both) & " " & Img (Total));
      pragma Assert (Move_Validation.Is_Valid_Board_State (Deep => False));
   end Perft_Divide;

end Move_Gen;
