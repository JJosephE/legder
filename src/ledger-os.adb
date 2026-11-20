with GNAT.OS_Lib;  use GNAT.OS_Lib;
with Interfaces.C; use Interfaces.C;

package body Ledger.OS with SPARK_Mode => Off is

   --  Microsoft C runtime: flush a descriptor's data to disk / set its size.
   function C_Commit (FD : int) return int
     with Import, Convention => C, External_Name => "_commit";
   function C_Chsize (FD : int; Size : long) return int
     with Import, Convention => C, External_Name => "_chsize";

   function FD_Of (H : Handle) return File_Descriptor is (File_Descriptor (H));

   function Open (Name : String) return Handle is
      FD : File_Descriptor := Open_Read_Write (Name, Binary);
   begin
      if FD = Invalid_FD then
         FD := Create_File (Name, Binary);   --  creates it (write-only)
         if FD = Invalid_FD then
            raise IO_Error with "cannot create " & Name;
         end if;
         Close (FD);
         FD := Open_Read_Write (Name, Binary);
      end if;
      if FD = Invalid_FD then
         raise IO_Error with "cannot open " & Name;
      end if;
      return Handle (FD);
   end Open;

   function Size (H : Handle) return Natural is
     (Natural (File_Length (FD_Of (H))));

   procedure Read_At (H : Handle; Offset : Natural;
                      Buf : out Byte_Array; Got : out Natural) is
      N : Integer;
   begin
      Buf := (others => 0);
      Got := 0;
      Lseek (FD_Of (H), Long_Integer (Offset), Seek_Set);
      while Got < Buf'Length loop
         N := Read (FD_Of (H), Buf (Buf'First + Got)'Address, Buf'Length - Got);
         if N < 0 then
            raise IO_Error with "read failed";
         end if;
         exit when N = 0;                    --  end of file
         Got := Got + N;
      end loop;
   end Read_At;

   procedure Write_At (H : Handle; Offset : Natural; Buf : Byte_Array) is
      Done : Natural := 0;
      N    : Integer;
   begin
      Lseek (FD_Of (H), Long_Integer (Offset), Seek_Set);
      while Done < Buf'Length loop
         N := Write (FD_Of (H), Buf (Buf'First + Done)'Address, Buf'Length - Done);
         if N <= 0 then
            raise IO_Error with "write failed";
         end if;
         Done := Done + N;
      end loop;
   end Write_At;

   procedure Commit (H : Handle) is
   begin
      if C_Commit (int (H)) /= 0 then
         raise IO_Error with "_commit failed";
      end if;
   end Commit;

   procedure Truncate (H : Handle; New_Size : Natural) is
   begin
      if C_Chsize (int (H), long (New_Size)) /= 0 then
         raise IO_Error with "_chsize failed";
      end if;
   end Truncate;

   procedure Close (H : Handle) is
   begin
      Close (FD_Of (H));
   end Close;

end Ledger.OS;
