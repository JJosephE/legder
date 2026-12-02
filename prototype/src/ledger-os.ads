with Ledger.Bytes; use Ledger.Bytes;

--  Thin, non-SPARK file layer. Uses unbuffered file descriptors from
--  GNAT.OS_Lib (part of the GNAT runtime) so a write is handed to the OS
--  immediately, plus two Windows C-runtime calls: _commit (force to disk)
--  and _chsize (truncate). Windows-only for now; see docs/DECISIONS.md D6.
package Ledger.OS with SPARK_Mode => Off is

   IO_Error : exception;

   type Handle is private;

   --  Open for read/write, creating an empty file if it does not exist.
   function Open (Name : String) return Handle;
   function Size (H : Handle) return Natural;

   --  Reads up to Buf'Length bytes at Offset; Got < Buf'Length near the end.
   procedure Read_At (H : Handle; Offset : Natural;
                      Buf : out Byte_Array; Got : out Natural);
   procedure Write_At (H : Handle; Offset : Natural; Buf : Byte_Array);

   procedure Commit (H : Handle);                       --  force to disk
   procedure Truncate (H : Handle; New_Size : Natural);
   procedure Close (H : Handle);

private
   type Handle is new Integer;   --  a GNAT.OS_Lib.File_Descriptor
end Ledger.OS;
