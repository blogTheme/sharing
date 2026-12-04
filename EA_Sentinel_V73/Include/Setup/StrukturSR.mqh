//+------------------------------------------------------------------+
//| Setup/StrukturSR.mqh — STEP 71.6 (1 FILE = 1 FUNGSI)             |
//| SATU-SATUNYA deteksi STRUKTUR PASAR (Jalur A):                   |
//|   1. StrukturSRBaca  — S/R dari window 50 bar shift 2 (VERBATIM  |
//|      dari EA 70.x); window & shift dari StrategyConfig (SATU     |
//|      SUMBER — dulu angka 50/2 tulis tangan di EA, kini config).  |
//|   2. StrukturSRTipe  — nama pola struktur Jalur A: Breakout      |
//|      atau Bounce/Rejection (VERBATIM dari pola goodJson EA).     |
//| HANYA struktur. TIDAK hitung tren (TrenFilter.mqh), TIDAK        |
//| pullback (PullbackTrend.mqh), TIDAK skor/lot/biaya/SL.           |
//| Klasifikasi Breakout/Bounce penuh tetap di CheckSTBAYU01Entry    |
//| (audited 71.1) — file ini SATU SUMBER hitungan S/R + penamaan.   |
//+------------------------------------------------------------------+
#ifndef STRUKTUR_SR_MQH_716
#define STRUKTUR_SR_MQH_716

#include <Strategies/StrategyConfig.mqh>

//+------------------------------------------------------------------+
//| Baca S/R pair ini dari DATA HARGA broker (window cfg.srWindow,   |
//| shift cfg.srShift). return false bila data belum siap (jujur).   |
//+------------------------------------------------------------------+
bool StrukturSRBaca(const string symbol, const ENUM_TIMEFRAMES tf,
                    const STBAYU01Config &cfg,
                    double &resistance, double &support)
  {
   resistance = 0.0;
   support = 0.0;
   if(StringLen(symbol) == 0)
      return false;
   int hh = iHighest(symbol, tf, MODE_HIGH, cfg.srWindow, cfg.srShift);
   int ll = iLowest(symbol, tf, MODE_LOW, cfg.srWindow, cfg.srShift);
   if(hh < 0 || ll < 0)
      return false; // data bar belum cukup — jujur, bukan 0 karangan
   resistance = iHigh(symbol, tf, hh);
   support = iLow(symbol, tf, ll);
   return true;
  }

//+------------------------------------------------------------------+
//| Nama pola struktur Jalur A (VERBATIM dari pola goodJson EA):     |
//| BUY : tutup di atas resistance = BREAKOUT RESISTANCE; selain itu |
//|       BOUNCE SUPPORT.                                            |
//| SELL: tutup di bawah support = BREAKOUT SUPPORT; selain itu      |
//|       REJECTION RESISTANCE.                                      |
//+------------------------------------------------------------------+
string StrukturSRTipe(const bool isBuy, const double close1,
                      const double resistance, const double support)
  {
   if(isBuy)
      return (close1 > resistance) ? "BREAKOUT RESISTANCE" : "BOUNCE SUPPORT";
   return (close1 < support) ? "BREAKOUT SUPPORT" : "REJECTION RESISTANCE";
  }

#endif // STRUKTUR_SR_MQH_716
