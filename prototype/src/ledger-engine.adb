with Ledger.Log_Record; use Ledger.Log_Record;
with Ledger.Page;       use Ledger.Page;
with Ledger.OS;
with Ledger.Crash;

package body Ledger.Engine with SPARK_Mode => Off is

   --  Recovery (redo only):
   --   1. Load the page. If it is missing or fails its checksum, start from
   --      the empty page: the whole log is kept, so it can be rebuilt.
   --   2. Read log records in order. Stop at the first one that is short,
   --      corrupt, or out of LSN sequence: that and everything after it is
   --      an unfinished write from a crash.
   --   3. Apply each intact record; Apply skips ones the page already has.
   --   4. Cut the unfinished tail off the log, so new records append cleanly.
   --   5. Write the page back if it changed.
   procedure Open_And_Recover (Current  : out Leaf_Page;
                               Last_LSN : out Unsigned_32;
                               Report   : out Recovery_Report) is
      Log      : constant OS.Handle := OS.Open (Log_File_Name);
      Pg       : constant OS.Handle := OS.Open (Page_File_Name);
      Log_Size : constant Natural   := OS.Size (Log);
      Page_Buf : Page_Bytes;
      Rec_Buf  : Record_Bytes;
      Got      : Natural;
      Valid    : Boolean;
      E        : Log_Entry;
      R        : Apply_Result;
      Offset   : Natural := 0;
      Changed  : Boolean := False;
   begin
      Report := (Valid_Records => 0, Applied => 0, Truncated_Bytes => 0,
                 Page => Page_Ok);

      --  1. page
      OS.Read_At (Pg, 0, Page_Buf, Got);
      Valid := False;
      if Got = Page_Size then
         Page.Decode (Page_Buf, Current, Valid);
      end if;
      if not Valid then
         Current     := Empty_Page;
         Changed     := True;
         Report.Page := (if Got = 0 then Page_New else Page_Rebuilt);
      end if;

      --  2 + 3. log
      Last_LSN := 0;
      while Offset + Record_Size <= Log_Size loop
         OS.Read_At (Log, Offset, Rec_Buf, Got);
         exit when Got /= Record_Size;
         Log_Record.Decode (Rec_Buf, E, Valid);
         exit when not Valid or else E.LSN /= Last_LSN + 1;

         Page.Apply (Current, E, R);
         case R is
            when Applied =>
               Report.Applied := Report.Applied + 1;
               Changed := True;
            when Already_Applied =>
               null;
            when Page_Full =>
               raise Engine_Error with "logged insert does not fit the page";
            --  A logged delete is always Applied (see Ledger.Page.Apply).
         end case;

         Last_LSN := E.LSN;
         Report.Valid_Records := Report.Valid_Records + 1;
         Offset := Offset + Record_Size;
      end loop;

      --  The page is only written after its log record is on disk, so a
      --  page newer than the log means that rule was broken.
      if Current.Page_LSN > Last_LSN then
         raise Engine_Error with "page is ahead of the log";
      end if;

      --  4. torn tail
      if Log_Size > Offset then
         OS.Truncate (Log, Offset);
         OS.Commit (Log);
         Report.Truncated_Bytes := Log_Size - Offset;
      end if;

      --  5. page
      if Changed then
         OS.Write_At (Pg, 0, Page.Encode (Current));
         OS.Commit (Pg);
      end if;

      OS.Close (Log);
      OS.Close (Pg);
   end Open_And_Recover;

   procedure Recover (Report : out Recovery_Report) is
      Current  : Leaf_Page;
      Last_LSN : Unsigned_32;
   begin
      Open_And_Recover (Current, Last_LSN, Report);
   end Recover;

   --  Shared by insert and delete: append the log record, force the log to
   --  disk, then update the page and force it to disk. The page is never
   --  written before its log record is on disk (write-ahead rule).
   --  The numbered Crash.Reached calls are the crash points in
   --  docs/CRASH_POINTS.md, so both operations have the same five.
   procedure Log_Then_Apply (Current  : in out Leaf_Page;
                             Last_LSN : Unsigned_32;
                             Op       : Op_Code;
                             Key      : Unsigned_32;
                             Value    : Unsigned_32) is
      E : Log_Entry;
      R : Apply_Result;
   begin
      if Last_LSN = Unsigned_32'Last then
         raise Engine_Error with "log sequence numbers exhausted";
      end if;

      E := (LSN => Last_LSN + 1, Op => Op, Key => Key, Value => Value);

      declare
         Log    : constant OS.Handle    := OS.Open (Log_File_Name);
         Bytes  : constant Record_Bytes := Log_Record.Encode (E);
         Offset : constant Natural      := OS.Size (Log);
      begin
         Crash.Reached (1);                         --  CP1
         if Crash.Is_Armed (2) then
            OS.Write_At (Log, Offset, Bytes (1 .. Record_Size / 2));
            Crash.Reached (2);                      --  CP2 (half a record)
         end if;
         OS.Write_At (Log, Offset, Bytes);
         Crash.Reached (3);                         --  CP3
         OS.Commit (Log);
         OS.Close (Log);
      end;
      Crash.Reached (4);                            --  CP4

      Page.Apply (Current, E, R);
      if R /= Applied then
         raise Engine_Error with "page refused a checked operation";
      end if;
      declare
         Pg : constant OS.Handle := OS.Open (Page_File_Name);
      begin
         OS.Write_At (Pg, 0, Page.Encode (Current));
         OS.Commit (Pg);
         OS.Close (Pg);
      end;
      Crash.Reached (5);                            --  CP5
   end Log_Then_Apply;

   procedure Insert (Key, Value : Unsigned_32; Result : out Insert_Result) is
      Current  : Leaf_Page;
      Last_LSN : Unsigned_32;
      Report   : Recovery_Report;
   begin
      Open_And_Recover (Current, Last_LSN, Report);

      if not Has_Room_For (Current, Key) then
         Result := No_Room;          --  refuse before anything is logged
         return;
      end if;

      Log_Then_Apply (Current, Last_LSN, Op_Insert, Key, Value);
      Result := Inserted;
   end Insert;

   procedure Delete (Key : Unsigned_32; Result : out Delete_Result) is
      Current  : Leaf_Page;
      Last_LSN : Unsigned_32;
      Report   : Recovery_Report;
   begin
      Open_And_Recover (Current, Last_LSN, Report);

      if not Contains (Current, Key) then
         Result := Not_Present;      --  nothing to delete, nothing logged
         return;
      end if;

      Log_Then_Apply (Current, Last_LSN, Op_Delete, Key, 0);
      Result := Deleted;
   end Delete;

   procedure Get (Key : Unsigned_32; Found : out Boolean;
                  Value : out Unsigned_32) is
      Current  : Leaf_Page;
      Last_LSN : Unsigned_32;
      Report   : Recovery_Report;
   begin
      Open_And_Recover (Current, Last_LSN, Report);
      Page.Find (Current, Key, Found, Value);
   end Get;

end Ledger.Engine;
