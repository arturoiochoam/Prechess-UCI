-------------------------------------------------------------------------------
--  Gate G9 / Phase 8 - core positional term bodies.  See eval_terms.ads.
-------------------------------------------------------------------------------

with Pvalidade;
with Move_Validation;
with Pprechess2;

package body Eval_Terms is

   use Pvalidade;
   use Move_Validation;

   ---------------------------------------------------------------------------
   --  Term 1 - passed pawns: rank-scaled bonus tables, indexed by the rank
   --  the pawn stands on (1 .. 8).  Ranks 1 and 8 cannot legally hold a pawn;
   --  the table entries there are 0.
   ---------------------------------------------------------------------------
   --  (Passed_MG and Passed_EG declared in Eval_Terms spec)

   function Passed_Pawns return Integer is
      Phase : constant Integer := Pprechess2.Positional_Game_Phase;
      type File_Max_Rank is array (1 .. 8) of Integer;
      Max_B_Rank : File_Max_Rank := [others => 0];
      Min_W_Rank : File_Max_Rank := [others => 9];
      W_Pass_Bonus : array (1 .. 8) of Integer;
      Total : Integer := 0;
      P, R, F : Integer;
      Lo_F, Hi_F : Integer;
      Blocked : Boolean;
   begin
      for RR in 1 .. 8 loop
         W_Pass_Bonus (RR) :=
           Pprechess2.Positional_Interpolate (Passed_MG (RR), Passed_EG (RR), Phase);
      end loop;

      for Sq in 1 .. 64 loop
         P := Tabuleiro (Sq);
         if P = 1 then
            R := Rank_Of (Sq);
            F := File_Of (Sq);
            if R < Min_W_Rank (F) then
               Min_W_Rank (F) := R;
            end if;
         elsif P = -1 then
            R := Rank_Of (Sq);
            F := File_Of (Sq);
            if R > Max_B_Rank (F) then
               Max_B_Rank (F) := R;
            end if;
         end if;
      end loop;

      for Sq in 1 .. 64 loop
         P := Tabuleiro (Sq);
         if P = 1 then
            R := Rank_Of (Sq);
            F := File_Of (Sq);
            Lo_F := Integer'Max (1, F - 1);
            Hi_F := Integer'Min (8, F + 1);
            Blocked := False;
            for FF in Lo_F .. Hi_F loop
               if Max_B_Rank (FF) > R then
                  Blocked := True;
                  exit;
               end if;
            end loop;
            if not Blocked then
               Total := Total + W_Pass_Bonus (R);
            end if;
         elsif P = -1 then
            R := Rank_Of (Sq);
            F := File_Of (Sq);
            Lo_F := Integer'Max (1, F - 1);
            Hi_F := Integer'Min (8, F + 1);
            Blocked := False;
            for FF in Lo_F .. Hi_F loop
               if Min_W_Rank (FF) < R then
                  Blocked := True;
                  exit;
               end if;
            end loop;
            if not Blocked then
               Total := Total - W_Pass_Bonus (9 - R);
            end if;
         end if;
      end loop;
      return Total;
   end Passed_Pawns;

   function Doubled_Isolated_Pawns return Integer is
      type File_Counts is array (1 .. 8) of Natural;

      Phase   : constant Integer := Pprechess2.Positional_Game_Phase;
      Iso_Val : constant Integer :=
        Pprechess2.Positional_Interpolate (Isolated_MG, Isolated_EG, Phase);
      W_Count : File_Counts := [others => 0];
      B_Count : File_Counts := [others => 0];
      Total   : Integer := 0;

      function Friendly_Neighbour (Counts : File_Counts;
                                   File   : Integer) return Boolean is
      begin
         return (File > 1 and then Counts (File - 1) > 0)
           or else (File < 8 and then Counts (File + 1) > 0);
      end Friendly_Neighbour;

   begin
      for Sq in 1 .. 64 loop
         case Tabuleiro (Sq) is
            when 1  => W_Count (File_Of (Sq)) := W_Count (File_Of (Sq)) + 1;
            when -1 => B_Count (File_Of (Sq)) := B_Count (File_Of (Sq)) + 1;
            when others => null;
         end case;
      end loop;

      for FF in 1 .. 8 loop
         if W_Count (FF) > 1 then
            Total := Total +
              Pprechess2.Positional_Interpolate
                (Doubled_MG * (W_Count (FF) - 1), Doubled_EG * (W_Count (FF) - 1), Phase);
         end if;
         if B_Count (FF) > 1 then
            Total := Total -
              Pprechess2.Positional_Interpolate
                (Doubled_MG * (B_Count (FF) - 1), Doubled_EG * (B_Count (FF) - 1), Phase);
         end if;
         if W_Count (FF) > 0 and then not Friendly_Neighbour (W_Count, FF) then
            Total := Total + Iso_Val * W_Count (FF);
         end if;
         if B_Count (FF) > 0 and then not Friendly_Neighbour (B_Count, FF) then
            Total := Total - Iso_Val * B_Count (FF);
         end if;
      end loop;

      return Total;
   end Doubled_Isolated_Pawns;

   function Rook_Files return Integer is
      type File_Pawns is array (1 .. 8) of Boolean;

      Phase         : constant Integer := Pprechess2.Positional_Game_Phase;
      Open_Val      : constant Integer :=
        Pprechess2.Positional_Interpolate (Open_MG, Open_EG, Phase);
      Semi_Open_Val : constant Integer :=
        Pprechess2.Positional_Interpolate (Semi_Open_MG, Semi_Open_EG, Phase);
      W_Pawn    : File_Pawns := [others => False];
      B_Pawn    : File_Pawns := [others => False];
      W_Rook_Sq : array (1 .. 64) of Integer := [others => 0];
      B_Rook_Sq : array (1 .. 64) of Integer := [others => 0];
      W_N       : Natural := 0;
      B_N       : Natural := 0;
      Total     : Integer := 0;
      F         : Integer;
   begin
      for Sq in 1 .. 64 loop
         case Tabuleiro (Sq) is
            when 1  => W_Pawn (File_Of (Sq)) := True;
            when -1 => B_Pawn (File_Of (Sq)) := True;
            when 7  =>
               W_N := W_N + 1;
               W_Rook_Sq (W_N) := Sq;
            when -7 =>
               B_N := B_N + 1;
               B_Rook_Sq (B_N) := Sq;
            when others => null;
         end case;
      end loop;

      for I in 1 .. W_N loop
         F := File_Of (W_Rook_Sq (I));
         if not W_Pawn (F) then
            if not B_Pawn (F) then
               Total := Total + Open_Val;
            else
               Total := Total + Semi_Open_Val;
            end if;
         end if;
      end loop;

      for I in 1 .. B_N loop
         F := File_Of (B_Rook_Sq (I));
         if not B_Pawn (F) then
            if not W_Pawn (F) then
               Total := Total - Open_Val;
            else
               Total := Total - Semi_Open_Val;
            end if;
         end if;
      end loop;

      return Total;
   end Rook_Files;

   function King_Safety return Integer is
      Phase        : constant Integer := Pprechess2.Positional_Game_Phase;
      Shield_Val   : constant Integer :=
        Pprechess2.Positional_Interpolate (Shield_MG, Shield_EG, Phase);
      Pressure_Val : constant Integer :=
        Pprechess2.Positional_Interpolate (Pressure_MG, Pressure_EG, Phase);

      function One_King (White : Boolean) return Integer is
         Ksq      : constant Integer := Find_King (White);
         Kr, Kf   : Integer;
         Shield   : Integer := 0;
         Pressure : Integer := 0;
         R, F, Pc : Integer;
      begin
         if Ksq = 0 then
            return 0;
         end if;

         Kr := Rank_Of (Ksq);
         Kf := File_Of (Ksq);

         if Shield_Val /= 0 then
            for DF in -1 .. 1 loop
               for DR in 1 .. 2 loop
                  F := Kf + DF;
                  R := (if White then Kr + DR else Kr - DR);
                  if F in 1 .. 8 and then R in 1 .. 8 then
                     Pc := Tabuleiro (Square_Of (R, F));
                     if (White and then Pc = 1) or else (not White and then Pc = -1) then
                        Shield := Shield + 1;
                     end if;
                  end if;
               end loop;
            end loop;
         end if;

         if Pressure_Val /= 0 then
            for DR in 0 .. 1 loop
               for DF in -1 .. 1 loop
                  if DR = 0 and then DF /= 0 then
                     null;
                  else
                     R := (if White then Kr + DR else Kr - DR);
                     F := Kf + DF;
                     if R in 1 .. 8 and then F in 1 .. 8
                       and then Is_Square_Attacked (Square_Of (R, F),
                                                    By_White => not White)
                     then
                        Pressure := Pressure + 1;
                     end if;
                  end if;
               end loop;
            end loop;
         end if;

         return Shield_Val * Shield - Pressure_Val * Pressure;
      end One_King;

   begin
      return One_King (True) - One_King (False);
   end King_Safety;

end Eval_Terms;
