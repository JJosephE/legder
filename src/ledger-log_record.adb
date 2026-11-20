package body Ledger.Log_Record with SPARK_Mode is

   Magic       : constant Unsigned_32 := 16#3152_474C#;  --  bytes "LGR1"
   Insert_Code : constant Unsigned_8  := 1;
   Delete_Code : constant Unsigned_8  := 2;
   Checksum_At : constant := 21;

   function Encode (E : Log_Entry) return Record_Bytes is
      B : Record_Bytes := (others => 0);
   begin
      Put_U32 (B, 1, Magic);
      Put_U32 (B, 5, E.LSN);
      case E.Op is
         when Op_Insert => B (9) := Insert_Code;
         when Op_Delete => B (9) := Delete_Code;
      end case;
      Put_U32 (B, 13, E.Key);
      Put_U32 (B, 17, E.Value);
      Put_U32 (B, Checksum_At, Adler32 (B (1 .. Checksum_At - 1)));
      return B;
   end Encode;

   procedure Decode (B : Record_Bytes; E : out Log_Entry; Valid : out Boolean)
   is
      Op : Op_Code;
   begin
      E     := (LSN => 0, Op => Op_Insert, Key => 0, Value => 0);
      Valid := False;

      if Get_U32 (B, 1) /= Magic then
         return;
      end if;
      if Get_U32 (B, Checksum_At) /= Adler32 (B (1 .. Checksum_At - 1)) then
         return;
      end if;
      if B (10) /= 0 or else B (11) /= 0 or else B (12) /= 0 then
         return;
      end if;
      if B (9) = Insert_Code then
         Op := Op_Insert;
      elsif B (9) = Delete_Code then
         Op := Op_Delete;
      else
         return;   --  unknown operation code
      end if;

      E := (LSN   => Get_U32 (B, 5),
            Op    => Op,
            Key   => Get_U32 (B, 13),
            Value => Get_U32 (B, 17));
      Valid := E.LSN /= 0;
   end Decode;

end Ledger.Log_Record;
