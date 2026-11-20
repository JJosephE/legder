with Interfaces;   use Interfaces;
with Ledger.Bytes; use Ledger.Bytes;

--  One write-ahead-log record. Fixed size, so record N always starts at
--  byte offset (N - 1) * Record_Size in the log file.
--
--  On-disk layout (1-based byte positions):
--     1 ..  4  magic "LGR1"
--     5 ..  8  LSN (log sequence number: 1, 2, 3, ...)
--     9        operation code (1 = insert, 2 = delete)
--    10 .. 12  reserved, must be 0
--    13 .. 16  key
--    17 .. 20  value (always 0 for delete)
--    21 .. 24  Adler-32 checksum of bytes 1 .. 20
package Ledger.Log_Record with SPARK_Mode is

   Record_Size : constant := 24;
   subtype Record_Bytes is Byte_Array (1 .. Record_Size);

   --  Lookup is read-only, so it is never logged.
   type Op_Code is (Op_Insert, Op_Delete);

   type Log_Entry is record
      LSN   : Unsigned_32;
      Op    : Op_Code;
      Key   : Unsigned_32;
      Value : Unsigned_32;
   end record;

   function Encode (E : Log_Entry) return Record_Bytes;

   --  Valid is False for anything that is not a complete, intact record
   --  (wrong magic, bad checksum, unknown op, LSN 0). E is then meaningless.
   procedure Decode (B : Record_Bytes; E : out Log_Entry; Valid : out Boolean);

end Ledger.Log_Record;
