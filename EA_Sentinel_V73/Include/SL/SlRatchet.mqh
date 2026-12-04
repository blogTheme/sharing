//+------------------------------------------------------------------+
//| SL/SlRatchet.mqh - STEP 71.9 (1 FILE = 1 FUNGSI)                 |
//| SATU-SATUNYA penjaga SL RATCHET (70.11, dulu 4 guard inline di    |
//| EA diganti panggilan ini - tidak ada ratchet kedua):              |
//|  - BUY : SL hanya boleh NAIK, tidak pernah turun;                 |
//|  - SELL: SL hanya boleh TURUN, tidak pernah naik;                 |
//|  - SL belum ada (curSL<=0): kandidat sah asal > 0;                |
//|  - kandidat lebih buruk -> TOLAK, SL tetap di titik terbaik.      |
//| SL awal (risiko awal cfg.slPips = 60 pips SATU SUMBER) tetap      |
//| dihitung CalcInitialSL (ExitManager.mqh audited - dipakai ulang,  |
//| tidak diubah). SL yang sudah di profit dan tersentuh ditutup      |
//| sebagai TAKE_PROFIT_LOCK (70.11, OnTradeTransaction) - bukan      |
//| Stop Loss.                                                        |
//+------------------------------------------------------------------+
#ifndef SLRATCHET_MQH_719
#define SLRATCHET_MQH_719

bool SlRatchetOk(const bool isBuy, const double slBaru, const double curSL)
  {
   if(slBaru <= 0.0)
      return false; // tidak ada kandidat SL
   if(curSL <= 0.0)
      return true;  // SL awal belum terpasang -> kandidat pertama sah
   return isBuy ? (slBaru > curSL) : (slBaru < curSL);
  }

#endif // SLRATCHET_MQH_719
