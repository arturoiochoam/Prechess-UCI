-------------------------------------------------------------------------------
--  PRECHESS UCI - SYNCHRONIZED SINGLE-OWNER PROTOCOL OUTPUT GATE BODY
--
--  Module:        UCI_Output
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Standard:      GNAT FSF GCC (-gnat2022)
-------------------------------------------------------------------------------

with Ada.IO_Exceptions;
with Ada.Text_IO;

package body UCI_Output is

   protected Output_Gate is
      procedure Write_Line (Msg : String; Flush_After : Boolean := True);
      procedure Flush_Stdout;
      function Broken return Boolean;
   private
      Pipe_Broken : Boolean := False;
   end Output_Gate;

   protected body Output_Gate is
      procedure Write_Line (Msg : String; Flush_After : Boolean := True) is
      begin
         if Pipe_Broken then
            return;
         end if;
         Ada.Text_IO.Put_Line (Msg);
         if Flush_After then
            Ada.Text_IO.Flush (Ada.Text_IO.Standard_Output);
         end if;
      exception
         when Ada.IO_Exceptions.Use_Error
            | Ada.IO_Exceptions.Device_Error
            | Ada.IO_Exceptions.Status_Error
            | Ada.IO_Exceptions.End_Error =>
            Pipe_Broken := True;
      end Write_Line;

      procedure Flush_Stdout is
      begin
         if Pipe_Broken then
            return;
         end if;
         Ada.Text_IO.Flush (Ada.Text_IO.Standard_Output);
      exception
         when Ada.IO_Exceptions.Use_Error
            | Ada.IO_Exceptions.Device_Error
            | Ada.IO_Exceptions.Status_Error
            | Ada.IO_Exceptions.End_Error =>
            Pipe_Broken := True;
      end Flush_Stdout;

      function Broken return Boolean is (Pipe_Broken);
   end Output_Gate;

   procedure Put_Line_Sync (Msg : String; Flush_After : Boolean := True) is
   begin
      Output_Gate.Write_Line (Msg, Flush_After => Flush_After);
   end Put_Line_Sync;

   procedure Flush_Sync is
   begin
      Output_Gate.Flush_Stdout;
   end Flush_Sync;

   function Is_Pipe_Broken return Boolean is
   begin
      return Output_Gate.Broken;
   end Is_Pipe_Broken;

end UCI_Output;
