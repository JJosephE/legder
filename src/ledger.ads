--  Root of the Ledger storage engine. Children:
--    Ledger.Bytes       (SPARK) little-endian integers + Adler-32 checksum
--    Ledger.Log_Record  (SPARK) one write-ahead-log record (insert or
--                               delete), fixed 24 bytes
--    Ledger.Page        (SPARK) the single leaf page (future B-tree node)
--    Ledger.OS          (not SPARK) raw file I/O and "force to disk"
--    Ledger.Crash       (not SPARK) crash-point injection for tests
--    Ledger.Engine      (not SPARK) recovery, insert, delete, get
package Ledger with SPARK_Mode is
end Ledger;
