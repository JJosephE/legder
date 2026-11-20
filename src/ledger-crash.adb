with Ada.Text_IO;
with GNAT.OS_Lib;

package body Ledger.Crash with SPARK_Mode => Off is

   Armed_Crash : Crash_Point := No_Crash;
   Armed_Pause : Crash_Point := No_Crash;

   procedure Arm (Crash_At, Pause_At : Crash_Point) is
   begin
      Armed_Crash := Crash_At;
      Armed_Pause := Pause_At;
   end Arm;

   function Is_Armed (Point : Crash_Point) return Boolean is
     (Point /= No_Crash and then (Point = Armed_Crash or else Point = Armed_Pause));

   procedure Reached (Point : Crash_Point) is
   begin
      if Point = No_Crash then
         return;
      end if;
      if Point = Armed_Pause then
         Ada.Text_IO.Put_Line ("PAUSED AT CP" & Integer'Image (Integer (Point)) (2 .. 2));
         Ada.Text_IO.Flush;
         delay 60.0;
         GNAT.OS_Lib.OS_Exit (Not_Killed_Code);
      end if;
      if Point = Armed_Crash then
         GNAT.OS_Lib.OS_Exit (Crash_Exit_Code);
      end if;
   end Reached;

end Ledger.Crash;
