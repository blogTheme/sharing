//+------------------------------------------------------------------+
//| MarginGuard.mqh — STEP 71.4 (1 FILE = 1 FUNGSI)                  |
//| SATU-SATUNYA penjaga margin sebelum order (di EA_Sentinel):      |
//|   1. Validasi margin RIIL lewat fungsi kalkulasi margin BAWAAN   |
//|      MetaTrader (OrderCalcMargin) — semua mode kalkulasi broker  |
//|      (FOREX/CFD/FUTURES/leverage simbol khusus) dihitung MT5     |
//|      sendiri; leverage akun 1:30 / 1:100 / 1:1000 / UNLIMITED    |
//|      otomatis menyesuaikan (leverage di dalam OrderCalcMargin).  |
//|      TIDAK ADA rumus margin sendiri = tidak bisa meleset.        |
//|   2. Jaga Margin Level aman: margin baru TIDAK BOLEH membuat     |
//|      Margin Level turun di bawah LEVEL_MARGIN_MINIMUM_AKUN       |
//|      (batas dari ACCOUNT_MARGIN_SO_* broker — bukan angka        |
//|      tulis tangan). Stop Out broker yang ditiru = aman.          |
//|   3. Patuhi stops level broker (SYMBOL_TRADE_STOPS_LEVEL +       |
//|      FREEZE_LEVEL) agar SL/TP tidak ditolak retcode 10016:       |
//|      jarak SL & TP dari harga harus >= jarak minimum broker.     |
//| TIDAK menghitung lot (LotCalculator.mqh), TIDAK hitung biaya     |
//| (Biaya/BiayaAggregator.mqh), TIDAK kirim order (EA).             |
//+------------------------------------------------------------------+
#ifndef MARGIN_GUARD_MQH_714
#define MARGIN_GUARD_MQH_714

#include <SymbolResolver.mqh> // GetSymbolSpecs + GetPipSize (data broker)

//--- hasil pemeriksaan (dipakai pemanggil untuk log + alasan blok)
struct HasilMargin
  {
   bool     lolos;
   string   alasan;
   double   marginButuh;    // margin 1 order (OrderCalcMargin, USD akun)
   double   marginBebas;    // margin free sekarang
   double   levelJaminan;   // margin level % kalau order dijalankan
   double   levelMinBroker; // stop out % dari broker (jujur, bisa 0)
   int      stopLevel;      // stops level broker (points)
   int      freezeLevel;    // freeze level broker (points)
  };

//+------------------------------------------------------------------+
//| Pemeriksaan penuh SATU order sebelum OrderSend.                  |
//| arahBuy=true BUY (margin di ASK), false SELL (margin di BID).    |
//| sl/tp = harga SL & TP AKTUAL yang akan dikirim (0 = tanpa);      |
//| jaraknya diperiksa terhadap stops level broker (10016).          |
//+------------------------------------------------------------------+
bool MarginGuardCek(const string symbol, const bool arahBuy,
                    const double lot, const double sl, const double tp,
                    HasilMargin &h)
  {
   h.lolos = false;
   h.alasan = "";
   h.marginButuh = 0.0;
   h.marginBebas = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   h.levelJaminan = 0.0;
   h.levelMinBroker = 0.0;
   h.stopLevel = 0;
   h.freezeLevel = 0;

   //--- lot harus sah dulu (floor step di LotCalculator)
   if(lot <= 0.0)
     {
      h.alasan = "LOT_NOL";
      return false;
     }

   //--- ===== 1. MARGIN RIIL dari fungsi BAWAAN MetaTrader =====
   double harga = arahBuy ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                          : SymbolInfoDouble(symbol, SYMBOL_BID);
   ENUM_ORDER_TYPE tipe = arahBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double margin = 0.0;
   if(harga <= 0.0 ||
      !OrderCalcMargin(tipe, symbol, lot, harga, margin))
     {
      //--- broker menolak kalkulasi (simbol tidak tradeable / data
      //--- belum siap) -> jujur blok, bukan lewatkan
      h.alasan = "MARGIN_TIDAK_TERHITUNG_BROKER";
      Print("MARGIN_GUARD: OrderCalcMargin gagal ", symbol,
            " lot=", DoubleToString(lot, 2), " — order diblok");
      return false;
     }
   h.marginButuh = margin;

   //--- ===== 2. Jaga Margin Level aman =====
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double marginPakai = AccountInfoDouble(ACCOUNT_MARGIN);
   double marginBaru = marginPakai + margin;
   //--- ambil level stop out TERENDAH yang di-set broker (margin call
   //--- atau stop out, mana yang lebih tinggi = ambil stop out utk
   //--- aman; broker bisa tidak set -> 0 = tidak dipakai, bukan tebak)
   double soCall = AccountInfoDouble(ACCOUNT_MARGIN_SO_CALL);
   double soSo = AccountInfoDouble(ACCOUNT_MARGIN_SO_SO);
   double levelMin = MathMax(soCall, soSo);
   h.levelMinBroker = levelMin;
   double levelBaru = (marginBaru > 0.0) ? (equity / marginBaru) * 100.0
                                         : 0.0;
   h.levelJaminan = levelBaru;
   if(margin > h.marginBebas)
     {
      h.alasan = "MARGIN_KURANG";
      Print("MARGIN_GUARD: ", symbol, " butuh margin ",
            DoubleToString(margin, 2), " > margin bebas ",
            DoubleToString(h.marginBebas, 2), " — order diblok");
      return false;
     }
   if(levelMin > 0.0 && levelBaru < levelMin)
     {
      h.alasan = "LEVEL_JAMINAN_BAHAYA";
      Print("MARGIN_GUARD: ", symbol, " margin level hasil order ",
            DoubleToString(levelBaru, 1), "% < stop out broker ",
            DoubleToString(levelMin, 1), "% — order diblok");
      return false;
     }

   //--- ===== 3. Patuhi stops level broker (retcode 10016) =====
   h.stopLevel = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   h.freezeLevel = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   int jarakMin = MathMax(h.stopLevel, h.freezeLevel);
   if(jarakMin > 0)
     {
      SymbolSpecs specs = GetSymbolSpecs(symbol);
      if(specs.Point <= 0.0)
        {
         h.alasan = "DATA_POINT_TIDAK_ADA";
         return false;
        }
      double jarakMinHarga = jarakMin * specs.Point;
      //--- SL aktual: jarak dari harga >= jarak minimum broker
      if(sl > 0.0 && MathAbs(harga - sl) < jarakMinHarga - 1e-10)
        {
         h.alasan = "SL_TERLALU_DEKAT_STOPLEVEL";
         Print("MARGIN_GUARD: ", symbol, " SL ", DoubleToString(sl, specs.Digits),
               " terlalu dekat harga (stops level ", jarakMin,
               " points) — order diblok (cegah 10016)");
         return false;
        }
      //--- TP aktual: jarak dari harga >= jarak minimum broker
      if(tp > 0.0 && MathAbs(tp - harga) < jarakMinHarga - 1e-10)
        {
         h.alasan = "TP_TERLALU_DEKAT_STOPLEVEL";
         Print("MARGIN_GUARD: ", symbol, " TP ", DoubleToString(tp, specs.Digits),
               " terlalu dekat harga (stops level ", jarakMin,
               " points) — order diblok (cegah 10016)");
         return false;
        }
     }

   h.lolos = true;
   return true;
  }

#endif // MARGIN_GUARD_MQH_714
