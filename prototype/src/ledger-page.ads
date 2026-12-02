with Interfaces;        use Interfaces;
with Ledger.Bytes;      use Ledger.Bytes;
with Ledger.Log_Record; use Ledger.Log_Record;

--  The single leaf page used in slice 1. It will become a B-tree leaf node.
--  Slice-1 simplification: slots are unsorted and searched linearly.
--
--  Page_LSN is the LSN of the last log record applied to this page. Replay
--  skips any record with LSN <= Page_LSN, so recovery can run any number of
--  times without applying an operation twice.
--
--  On-disk layout (1-based): 1..4 magic "LGP1", 5..8 Page_LSN, 9..12 Count,
--  13.. Capacity slots of (key, value) 8 bytes each, last 4 bytes Adler-32
--  checksum of everything before it.
package Ledger.Page with SPARK_Mode is

   Capacity : constant := 32;
   subtype Slot_Count is Natural range 0 .. Capacity;
   subtype Slot_Index is Positive range 1 .. Capacity;

   type Slot is record
      Key   : Unsigned_32;
      Value : Unsigned_32;
   end record;
   type Slot_Array is array (Slot_Index) of Slot;

   type Leaf_Page is record
      Page_LSN : Unsigned_32;
      Count    : Slot_Count;   --  slots 1 .. Count are in use
      Slots    : Slot_Array;
   end record;

   Empty_Page : constant Leaf_Page :=
     (Page_LSN => 0, Count => 0, Slots => (others => (Key => 0, Value => 0)));

   Page_Size : constant := 12 + 8 * Capacity + 4;   --  272 bytes
   subtype Page_Bytes is Byte_Array (1 .. Page_Size);

   function Contains (P : Leaf_Page; Key : Unsigned_32) return Boolean is
     (for some I in 1 .. P.Count => P.Slots (I).Key = Key);

   --  An insert of Key fits if Key is already there (overwrite) or a slot
   --  is free.
   function Has_Room_For (P : Leaf_Page; Key : Unsigned_32) return Boolean is
     (Contains (P, Key) or else P.Count < Capacity);

   --  Page invariant: no key appears in two used slots. Apply keeps it,
   --  and Decode rejects a page that breaks it. It is what makes "after a
   --  delete the key is gone" provable: there is no second copy left behind.
   function Unique_Keys (P : Leaf_Page) return Boolean is
     (for all I in 1 .. P.Count =>
        (for all J in I + 1 .. P.Count => P.Slots (I).Key /= P.Slots (J).Key));

   type Apply_Result is (Applied, Already_Applied, Page_Full);

   --  Insert: overwrite the key's value, or add it in a free slot.
   --  Delete: remove the key; deleting a key that is not there changes only
   --  Page_LSN (the engine never logs such a delete, but replay is safe).
   procedure Apply (P : in out Leaf_Page; E : Log_Entry;
                    Result : out Apply_Result)
     with Pre  => Unique_Keys (P),
          Post => Unique_Keys (P)
            and then
              (case Result is
                 when Already_Applied =>
                    P = P'Old and E.LSN <= P'Old.Page_LSN,
                 when Page_Full =>
                    P = P'Old and E.Op = Op_Insert
                    and not Has_Room_For (P'Old, E.Key),
                 when Applied =>
                    P.Page_LSN = E.LSN
                    and (case E.Op is
                           when Op_Insert => Contains (P, E.Key),
                           when Op_Delete => not Contains (P, E.Key)));

   procedure Find (P : Leaf_Page; Key : Unsigned_32;
                   Found : out Boolean; Value : out Unsigned_32)
     with Post => Found = Contains (P, Key);

   function Encode (P : Leaf_Page) return Page_Bytes;

   --  Valid is False if the bytes are not an intact page (e.g. torn write,
   --  or a key stored twice).
   procedure Decode (B : Page_Bytes; P : out Leaf_Page; Valid : out Boolean)
     with Post => Unique_Keys (P);

end Ledger.Page;
