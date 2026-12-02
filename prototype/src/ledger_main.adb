--  Command-line driver. Exit codes:
--    0 ok   2 usage or engine error   3 page full
--    99 injected crash (--crash-at)   98 pause not killed (--pause-at)
--
--    ledger insert <key> <value> [--crash-at=N] [--pause-at=N]
--    ledger delete <key> [--crash-at=N] [--pause-at=N]
--                            prints "DELETED" or "NOT FOUND" (not logged)
--    ledger get <key>        prints "FOUND <value>" or "NOT FOUND"
--    ledger recover          prints a recovery report
with Ada.Command_Line;  use Ada.Command_Line;
with Ada.Text_IO;       use Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Exceptions;
with Ada.Characters.Handling;
with Interfaces;        use Interfaces;
with Ledger.Engine;     use Ledger.Engine;
with Ledger.Crash;      use Ledger.Crash;
with Ledger.OS;

procedure Ledger_Main is

   Usage_Error : exception;

   function Img (N : Integer) return String is
     (Ada.Strings.Fixed.Trim (Integer'Image (N), Ada.Strings.Left));

   function Img (V : Unsigned_32) return String is
     (Ada.Strings.Fixed.Trim (Unsigned_32'Image (V), Ada.Strings.Left));

   function To_U32 (S : String) return Unsigned_32 is
   begin
      return Unsigned_32'Value (S);
   exception
      when Constraint_Error => raise Usage_Error with "not a number: " & S;
   end To_U32;

   --  Returns the point named by "--<Name>=N" in A, or No_Crash.
   function Option (A, Name : String) return Crash_Point is
      Prefix : constant String := "--" & Name & "=";
   begin
      if A'Length > Prefix'Length
        and then A (A'First .. A'First + Prefix'Length - 1) = Prefix
      then
         return Crash_Point'Value (A (A'First + Prefix'Length .. A'Last));
      end if;
      return No_Crash;
   exception
      when Constraint_Error => raise Usage_Error with "bad crash point: " & A;
   end Option;

   --  Reads --crash-at=N / --pause-at=N from argument First onwards and arms
   --  the crash hook. Used by the commands that write (insert, delete).
   procedure Arm_From_Options (First : Positive) is
      Crash_At, Pause_At : Crash_Point := No_Crash;
   begin
      for I in First .. Argument_Count loop
         if Option (Argument (I), "crash-at") /= No_Crash then
            Crash_At := Option (Argument (I), "crash-at");
         elsif Option (Argument (I), "pause-at") /= No_Crash then
            Pause_At := Option (Argument (I), "pause-at");
         else
            raise Usage_Error with "unknown option: " & Argument (I);
         end if;
      end loop;
      Arm (Crash_At, Pause_At);
   end Arm_From_Options;

   procedure Do_Insert is
      Result : Insert_Result;
   begin
      if Argument_Count < 3 then
         raise Usage_Error with "insert needs <key> <value>";
      end if;
      Arm_From_Options (4);
      Insert (To_U32 (Argument (2)), To_U32 (Argument (3)), Result);
      case Result is
         when Inserted => Put_Line ("OK");
         when No_Room  => Put_Line ("PAGE FULL"); Set_Exit_Status (3);
      end case;
   end Do_Insert;

   procedure Do_Delete is
      Result : Delete_Result;
   begin
      if Argument_Count < 2 then
         raise Usage_Error with "delete needs <key>";
      end if;
      Arm_From_Options (3);
      Delete (To_U32 (Argument (2)), Result);
      case Result is
         when Deleted     => Put_Line ("DELETED");
         when Not_Present => Put_Line ("NOT FOUND");
      end case;
   end Do_Delete;

   procedure Do_Get is
      Found : Boolean;
      Value : Unsigned_32;
   begin
      if Argument_Count /= 2 then
         raise Usage_Error with "get needs <key>";
      end if;
      Get (To_U32 (Argument (2)), Found, Value);
      Put_Line (if Found then "FOUND " & Img (Value) else "NOT FOUND");
   end Do_Get;

   procedure Do_Recover is
      R : Recovery_Report;
   begin
      Recover (R);
      Put_Line ("RECOVERED records=" & Img (R.Valid_Records)
                & " applied=" & Img (R.Applied)
                & " truncated_bytes=" & Img (R.Truncated_Bytes)
                & " page=" & Ada.Characters.Handling.To_Lower
                               (Page_State'Image (R.Page)));
   end Do_Recover;

begin
   if Argument_Count = 0 then
      raise Usage_Error with "no command";
   elsif Argument (1) = "insert" then
      Do_Insert;
   elsif Argument (1) = "delete" then
      Do_Delete;
   elsif Argument (1) = "get" then
      Do_Get;
   elsif Argument (1) = "recover" then
      Do_Recover;
   else
      raise Usage_Error with "unknown command: " & Argument (1);
   end if;
exception
   when E : Usage_Error =>
      Put_Line (Standard_Error, "usage error: " & Ada.Exceptions.Exception_Message (E));
      Put_Line (Standard_Error,
        "usage: ledger insert <key> <value> [--crash-at=N] [--pause-at=N]"
        & " | delete <key> [--crash-at=N] [--pause-at=N]"
        & " | get <key> | recover");
      Set_Exit_Status (2);
   when E : Engine_Error | Ledger.OS.IO_Error =>
      Put_Line (Standard_Error, "ERROR: " & Ada.Exceptions.Exception_Message (E));
      Set_Exit_Status (2);
end Ledger_Main;
