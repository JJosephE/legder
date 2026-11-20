package body Ledger.Bytes with SPARK_Mode is

   --  Get_U32 is an expression function in the spec (ledger-bytes.ads).

   procedure Put_U32
     (B : in out Byte_Array; At_Index : Positive; V : Unsigned_32) is
   begin
      B (At_Index)     := Unsigned_8 (V and 16#FF#);
      B (At_Index + 1) := Unsigned_8 (Shift_Right (V, 8) and 16#FF#);
      B (At_Index + 2) := Unsigned_8 (Shift_Right (V, 16) and 16#FF#);
      B (At_Index + 3) := Unsigned_8 (Shift_Right (V, 24) and 16#FF#);
   end Put_U32;

   function Adler32 (B : Byte_Array) return Unsigned_32 is
      Modulus : constant Unsigned_32 := 65_521;
      A : Unsigned_32 := 1;   --  running sum of bytes
      S : Unsigned_32 := 0;   --  running sum of A values
   begin
      for I in B'Range loop
         A := (A + Unsigned_32 (B (I))) mod Modulus;
         S := (S + A) mod Modulus;
         pragma Loop_Invariant (A < Modulus and S < Modulus);
      end loop;
      return S * 65_536 + A;
   end Adler32;

end Ledger.Bytes;
