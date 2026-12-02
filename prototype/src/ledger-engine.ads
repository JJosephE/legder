with Interfaces; use Interfaces;

--  Write-ahead log + recovery + the commands insert, delete and get.
--  Every command first runs recovery, so the state it sees is always the
--  recovered one. Files live in the current directory.
package Ledger.Engine with SPARK_Mode => Off is

   Log_File_Name  : constant String := "ledger.wal";
   Page_File_Name : constant String := "ledger.page";

   Engine_Error : exception;   --  state that recovery cannot explain

   type Page_State is (Page_Ok, Page_New, Page_Rebuilt);

   type Recovery_Report is record
      Valid_Records   : Natural;     --  intact records found in the log
      Applied         : Natural;     --  of those, newly applied to the page
      Truncated_Bytes : Natural;     --  torn tail removed from the log
      Page            : Page_State;  --  Rebuilt = page file was corrupt
   end record;

   procedure Recover (Report : out Recovery_Report);

   type Insert_Result is (Inserted, No_Room);

   procedure Insert (Key, Value : Unsigned_32; Result : out Insert_Result);

   --  Deleting a key that is not there is refused and not logged.
   type Delete_Result is (Deleted, Not_Present);

   procedure Delete (Key : Unsigned_32; Result : out Delete_Result);

   procedure Get (Key : Unsigned_32; Found : out Boolean;
                  Value : out Unsigned_32);

end Ledger.Engine;
