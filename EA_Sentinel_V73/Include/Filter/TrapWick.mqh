//+------------------------------------------------------------------+
//| Filter/TrapWick.mqh — STEP 71.7 (1 FILE = 1 FUNGSI)              |
//| SATU-SATUNYA deteksi TRAP WICK: wick saja tanpa body sebagai     |
//| jebakan. Semantik VERBATIM dari CheckSTBAYU01Entry (audited):    |
//|  - BUY: high bar-1 menembus resistance TAPI close kembali di     |
//|    bawahnya (penembusan hanya wick, body tidak menutup luar)     |
//|    -> BULL_TRAP_WICK_ONLY.                                       |
//|  - SELL: low bar-1 menembus support TAPI close kembali di        |
//|    atasnya -> BEAR_TRAP_WICK_ONLY.                               |
//| Level resistance/support dipakai dari struktur (StrukturSRBaca   |
//| di sisi pemanggil) — file ini HANYA menilai wick. Tidak ada      |
//| deteksi spike atau berita di sini (spike = SpDeteksiSemua di     |
//| EA/BadaiSpike.mqh; berita = NewsGate.mqh + NewsGateTingkat.mqh). |
//| Tidak ada ambang angka — murni struktur harga (zero hardcode).   |
//+------------------------------------------------------------------+
#ifndef TRAPWICK_MQH_717
#define TRAPWICK_MQH_717

bool TrapWickCek(const bool isBuy, const double high1, const double low1,
                 const double close1, const double resistance,
                 const double support, string &ket)
  {
   if(isBuy)
     {
      if(high1 > resistance && close1 <= resistance)
        {
         ket = "BULL_TRAP_WICK_ONLY";
         return true;
        }
      return false;
     }
   if(low1 < support && close1 >= support)
     {
      ket = "BEAR_TRAP_WICK_ONLY";
      return true;
     }
   return false;
  }

#endif // TRAPWICK_MQH_717
