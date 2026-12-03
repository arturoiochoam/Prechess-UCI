-------------------------------------------------------------------------------
--  PRECHESS UCI - SYNCHRONIZED SINGLE-OWNER PROTOCOL OUTPUT GATE
--
--  Module:        UCI_Output
--  Language:      Ada 2022 (ISO/IEC 8652:2023)
--  Standard:      GNAT FSF GCC (-gnat2022)
--
--  PURPOSE:
--  Provides a single protected channel (`Output_Gate`) for all UCI protocol
--  and diagnostic output written to Standard_Output. Centralizes flushing and
--  protects search workers and shutdown paths against broken-pipe I/O
--  exceptions (`Use_Error`, `Device_Error`, `Status_Error`, `End_Error`) so
--  an unexpected GUI pipe close cannot raise out of protected output actions
--  or deadlock worker termination.
-------------------------------------------------------------------------------

package UCI_Output is

   procedure Put_Line_Sync (Msg : String; Flush_After : Boolean := True);
   procedure Flush_Sync;
   function Is_Pipe_Broken return Boolean;

end UCI_Output;
