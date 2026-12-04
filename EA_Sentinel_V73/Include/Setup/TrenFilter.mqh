//+------------------------------------------------------------------+
//| Setup/TrenFilter.mqh — STEP 71.6 (1 FILE = 1 FUNGSI)             |
//| SATU-SATUNYA penilai ARAH TREN MAKRO: EMA 50 dibanding EMA 200.  |
//| Nilai EMA dari E67GetHandles (STBAYU01Entry) — SATU sumber       |
//| handle EMA (cfg.emaFast=50 / cfg.emaSlow=200 dari StrategyConfig |
//| SATU SUMBER). TIDAK ada iMA kedua = tidak ada filter EMA kedua.  |
//| return: +1 = tren naik (EMA50 > EMA200), -1 = tren turun,        |
//| 0 = data belum siap / datar (EMAsama).                           |
//| HANYA tren. TIDAK deteksi struktur S/R (StrukturSR.mqh), TIDAK   |
//| pullback (PullbackTrend.mqh).                                    |
//+------------------------------------------------------------------+
#ifndef TREN_FILTER_MQH_716
#define TREN_FILTER_MQH_716

#include <Strategies/StrategyConfig.mqh>
#include <STBAYU01Entry.mqh> // E67GetHandles + E67Value (satu sumber EMA)

int TrenArahBaca(const string symbol, const ENUM_TIMEFRAMES tf,
                 const STBAYU01Config &cfg,
                 double &emaFast, double &emaSlow)
  {
   emaFast = 0.0;
   emaSlow = 0.0;
   if(StringLen(symbol) == 0)
      return 0;
   int hFast, hSlow, hRsi, hAdx;
   E67GetHandles(symbol, tf, cfg, hFast, hSlow, hRsi, hAdx);
   emaFast = E67Value(hFast);
   emaSlow = E67Value(hSlow);
   if(emaFast == 0.0 || emaSlow == 0.0)
      return 0; // data EMA belum siap — jujur, bukan tebak arah
   if(emaFast > emaSlow)
      return 1;
   if(emaFast < emaSlow)
      return -1;
   return 0; // datar (EMAsama) — bukan sinyal
  }

#endif // TREN_FILTER_MQH_716
