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

   type Apply_Result is (Applied, Already_Applied, Page_Full);

   procedure Apply (P : in out Leaf_Page; E : Log_Entry;
                    Result : out Apply_Result)
     with Post =>
       (case Result is
          when Already_Applied => P = P'Old and E.LSN <= P'Old.Page_LSN,
          when Page_Full       => P = P'Old and not Has_Room_For (P'Old, E.Key),
          when Applied         => P.Page_LSN = E.LSN and Contains (P, E.Key));

   procedure Find (P : Leaf_Page; Key : Unsigned_32;
                   Found : out Boolean; Value : out Unsigned_32)
     with Post => Found = Contains (P, Key);

   function Encode (P : Leaf_Page) return Page_Bytes;

   --  Valid is False if the bytes are not an intact page (e.g. torn write).
   procedure Decode (B : Page_Bytes; P : out Leaf_Page; Valid : out Boolean);

end Ledger.Page;
