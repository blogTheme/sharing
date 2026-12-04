//+------------------------------------------------------------------+
//| Filter/NewsGateTingkat.mqh — STEP 71.7 (1 FILE = 1 FUNGSI)       |
//| SATU-SATUNYA penerap TINGKAT berita pada ENTRY. Deteksi berita   |
//| tetap NewsGate.mqh yang lolos audit (CheckSTBAYU01News +         |
//| blackout HIGH) — file ini TIDAK mendeteksi, hanya menerjemahkan  |
//| tingkat jadi aksi:                                               |
//|  - HIGH   -> blok entry (blackout, perilaku lama dipertahankan)  |
//|  - MEDIUM -> entry boleh, lot dipotong newsMediumLotFaktor       |
//|  - LOW    -> entry boleh, lot penuh, warning log saja            |
//| Tidak ada skor, tidak ada korelasi. Ambang SATU SUMBER di        |
//| StrategyConfig (newsMediumLotFaktor).                            |
//+------------------------------------------------------------------+
#ifndef NEWSGATE_TINGKAT_MQH_717
#define NEWSGATE_TINGKAT_MQH_717

#include <Strategies/StrategyConfig.mqh>
#include <NewsGate.mqh> // struct NewsCheck + CheckSTBAYU01News (audited)

void NewsTingkatTerapkan(const NewsCheck &news, const STBAYU01Config &cfg,
                         bool &blokEntry, double &faktorLot, string &ket)
  {
   blokEntry = false;
   faktorLot = 1.0;
   ket = "";
   //--- FIX OP: dulu "!news.blackout && HIGH" = tidak pernah terjadi
   if(news.tingkat == "HIGH")
     {
      blokEntry = true;
      ket = "NEWS_HIGH_BLOK";
      return;
     }
   if(news.tingkat == "MEDIUM")
     {
      faktorLot = cfg.newsMediumLotFaktor;
      ket = "NEWS_MEDIUM_LOT_" + DoubleToString(cfg.newsMediumLotFaktor * 100.0, 0);
      return;
     }
   if(news.tingkat == "LOW")
      ket = "NEWS_LOW_WARNING";
  }

#endif // NEWSGATE_TINGKAT_MQH_717
