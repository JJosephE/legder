--  Crash-point injection for tests (numbered list in docs/CRASH_POINTS.md).
--  `--crash-at=N` : the process exits immediately at point N, exit code 99.
--                   No Ada finalization runs; files are unbuffered, so what
--                   reached the OS is exactly what a kill would leave.
--  `--pause-at=N` : prints "PAUSED AT CP<N>" and waits 60 s so the test
--                   script can kill the process from outside (exit 98 if
--                   nobody does).
package Ledger.Crash with SPARK_Mode => Off is

   type Crash_Point is range 0 .. 5;
   No_Crash : constant Crash_Point := 0;

   Crash_Exit_Code  : constant := 99;
   Not_Killed_Code  : constant := 98;

   procedure Arm (Crash_At, Pause_At : Crash_Point);
   function Is_Armed (Point : Crash_Point) return Boolean;
   procedure Reached (Point : Crash_Point);

end Ledger.Crash;
