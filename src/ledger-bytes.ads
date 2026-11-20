with Interfaces; use Interfaces;

--  Byte-level helpers shared by the log-record and page formats.
--  All integers on disk are 32-bit unsigned, little-endian.
package Ledger.Bytes with SPARK_Mode is

   type Byte_Array is array (Positive range <>) of Unsigned_8;

   --  Read the 4 bytes starting at At_Index as one Unsigned_32.
   --  Written as an expression function so GNATprove can see the formula
   --  (needed to prove Put_U32's postcondition).
   --  "B'Length >= 4" comes first so that "B'Last - 3" cannot overflow:
   --  for an empty array, B'Last may be any Integer.
   function Get_U32 (B : Byte_Array; At_Index : Positive) return Unsigned_32
   is (Unsigned_32 (B (At_Index))
       or Shift_Left (Unsigned_32 (B (At_Index + 1)), 8)
       or Shift_Left (Unsigned_32 (B (At_Index + 2)), 16)
       or Shift_Left (Unsigned_32 (B (At_Index + 3)), 24))
     with Pre => B'Length >= 4
                 and then At_Index >= B'First
                 and then At_Index <= B'Last - 3;

   --  Write V into the 4 bytes starting at At_Index; nothing else changes.
   procedure Put_U32
     (B : in out Byte_Array; At_Index : Positive; V : Unsigned_32)
     with Pre  => B'Length >= 4
                  and then At_Index >= B'First
                  and then At_Index <= B'Last - 3,
          Post => Get_U32 (B, At_Index) = V
                  and then (for all I in B'Range =>
                              (if I < At_Index or else I > At_Index + 3
                               then B (I) = B'Old (I)));

   --  Adler-32 checksum (algorithm as described in RFC 1950).
   function Adler32 (B : Byte_Array) return Unsigned_32;

end Ledger.Bytes;
