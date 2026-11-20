package body Ledger.Page with SPARK_Mode is

   Page_Magic  : constant Unsigned_32 := 16#3150_474C#;  --  bytes "LGP1"
   Checksum_At : constant := Page_Size - 3;

   --  Byte position of slot I's key; its value follows 4 bytes later.
   function Slot_Offset (I : Slot_Index) return Positive is (13 + (I - 1) * 8);

   procedure Apply (P : in out Leaf_Page; E : Log_Entry;
                    Result : out Apply_Result) is
   begin
      if E.LSN <= P.Page_LSN then
         Result := Already_Applied;
         return;
      end if;

      --  Key already present: overwrite its value.
      for I in 1 .. P.Count loop
         if P.Slots (I).Key = E.Key then
            P.Slots (I).Value := E.Value;
            P.Page_LSN := E.LSN;
            Result := Applied;
            return;
         end if;
         pragma Loop_Invariant (P = P'Loop_Entry);
         pragma Loop_Invariant (for all J in 1 .. I => P.Slots (J).Key /= E.Key);
      end loop;

      if P.Count = Capacity then
         Result := Page_Full;
         return;
      end if;

      P.Count := P.Count + 1;
      P.Slots (P.Count) := (Key => E.Key, Value => E.Value);
      P.Page_LSN := E.LSN;
      Result := Applied;
   end Apply;

   procedure Find (P : Leaf_Page; Key : Unsigned_32;
                   Found : out Boolean; Value : out Unsigned_32) is
   begin
      Found := False;
      Value := 0;
      for I in 1 .. P.Count loop
         if P.Slots (I).Key = Key then
            Found := True;
            Value := P.Slots (I).Value;
            return;
         end if;
         pragma Loop_Invariant (for all J in 1 .. I => P.Slots (J).Key /= Key);
      end loop;
   end Find;

   function Encode (P : Leaf_Page) return Page_Bytes is
      B : Page_Bytes := (others => 0);
   begin
      Put_U32 (B, 1, Page_Magic);
      Put_U32 (B, 5, P.Page_LSN);
      Put_U32 (B, 9, Unsigned_32 (P.Count));
      for I in Slot_Index loop
         Put_U32 (B, Slot_Offset (I),     P.Slots (I).Key);
         Put_U32 (B, Slot_Offset (I) + 4, P.Slots (I).Value);
      end loop;
      Put_U32 (B, Checksum_At, Adler32 (B (1 .. Checksum_At - 1)));
      return B;
   end Encode;

   procedure Decode (B : Page_Bytes; P : out Leaf_Page; Valid : out Boolean) is
      Raw_Count : Unsigned_32;
   begin
      P     := Empty_Page;
      Valid := False;

      if Get_U32 (B, 1) /= Page_Magic then
         return;
      end if;
      if Get_U32 (B, Checksum_At) /= Adler32 (B (1 .. Checksum_At - 1)) then
         return;
      end if;
      Raw_Count := Get_U32 (B, 9);
      if Raw_Count > Capacity then
         return;
      end if;

      P.Page_LSN := Get_U32 (B, 5);
      P.Count    := Slot_Count (Raw_Count);
      for I in Slot_Index loop
         P.Slots (I) := (Key   => Get_U32 (B, Slot_Offset (I)),
                         Value => Get_U32 (B, Slot_Offset (I) + 4));
      end loop;
      Valid := True;
   end Decode;

end Ledger.Page;
