//+------------------------------------------------------------------+
//| Biaya/BiayaSwap.mqh — STEP 71.3 (1 FILE 1 FUNGSI)                |
//| SATU-SATUNYA pengonversi SWAP Long & Short per mode swap broker: |
//|   - ke pips per sisi (dipakai agregator) — VERBATIM dari          |
//|     RiskManager.mqh 70.23A (akar bug AUS200: mode POINTS bukan    |
//|     uang; tanda dipertahankan; INTEREST/REOPEN = 0 bukan tebakan).|
//|   - ke USD per 1.0 lot PER SISI (baru, dari data):                |
//|       CURRENCY_DEPOSIT/MARGIN = sudah mata uang akun -> apa adanya|
//|       CURRENCY_SYMBOL        = mata uang quote -> konversi ke mata |
//|         uang akun via kurs REAL broker (CurrencyConverter         |
//|         ConvertRate); kurs tidak ada -> 0 + catatan (jujur)       |
//|       POINTS                 = point * nilaiPointPerLot (tick      |
//|         value/size simbol sendiri)                                |
//|       INTEREST/REOPEN        = 0 + catatan (bukan menebak)        |
//| HANYA swap. TIDAK spread, TIDAK komisi, TIDAK gabung.             |
//| Triple Swap DIPISAHKAN ke agregator (hanya dihitung bila posisi   |
//| menginap melewati Rabu — bukan di entry intraday).                |
//+------------------------------------------------------------------+
#ifndef BIAYA_SWAP_MQH
#define BIAYA_SWAP_MQH

#include <SymbolResolver.mqh> // GetPipSize + GetSymbolSpecs
#include <Sentinel/CurrencyConverter.mqh> // ConvertRate — kurs REAL broker

double g_biayaSwapPips = 0.0;
double g_biayaSwapLong = 0.0;
double g_biayaSwapShort = 0.0;
double g_biayaSwapLongPips = 0.0; // STEP 70.23A: pips per sisi
double g_biayaSwapShortPips = 0.0;

//--- STEP 70.23A: swap broker -> pips PER SISI, ikut SYMBOL_SWAP_MODE
//--- AKAR BUG AUS200 (lama): swap dianggap UANG lalu dibagi pipValue
//--- simbol -> Exness kirim swap dalam POINTS (mode_swap=1) sehingga
//--- 196.5 points dibaca USD dan jadi 2965 pips palsu.
//--- Rumus baru (audit Bug 1+2):
//--- mode POINTS: di MQL5 nilai = 1 (SYMBOL_SWAP_MODE_POINTS),
//--- 0 = SYMBOL_SWAP_MODE_DISABLED (tidak ada swap). Jadi cabang
//--- POINTS = 1, UANG = 2/3/4 — bukan 0/1 konvensi MQL4.
//--- mode POINTS : pips = swap * SYMBOL_POINT / PipSize
//--- mode uang : pips = swap / nilaiPip SIMBOL ITU
//--- (nilaiPip dari tick value & tick size simbol sendiri - bukan
//--- tick value FOREX; data broker asli per simbol/kelas)
//--- input 0 -> output 0 (swap 0 = 0 pips)
//--- TANDA DIPERTAHANKAN (Bug 2): swap negatif = kita bayar (biaya),
//--- positif = kita dibayar (mengurangi biaya total); dulu MathAbs
//--- memaksa semua jadi biaya - swap profit salah hitung.
//--- INTEREST/REOPEN (5/6/7/8): bukan pips -> 0, jangan menebak.
//--- Kelas tidak dibedakan dengan angka tetap: semua dari data simbol.
double BiayaSwapSisiPips(const double swap, const ENUM_SYMBOL_SWAP_MODE mode,
                         const double pipSize, const double pipValue,
                         const double point)
  {
   if(swap == 0.0)
      return 0.0; // tanda A: 0 harus 0 pips
   if(mode == SYMBOL_SWAP_MODE_POINTS) // = 1 di MQL5 (BUKAN 0!)
      return swap * point / pipSize;
   if(mode == SYMBOL_SWAP_MODE_CURRENCY_SYMBOL ||
      mode == SYMBOL_SWAP_MODE_CURRENCY_MARGIN ||
      mode == SYMBOL_SWAP_MODE_CURRENCY_DEPOSIT)
     {
      if(pipValue > 0.0)
         return swap / pipValue; // mode uang: pakai nilai pip simbol
      return 0.0; // data pip tidak ada -> 0, bukan menebak
     }
   return 0.0; // mode lain (INTEREST/REOPEN) belum ada rumusnya
  }

double BiayaSwapPips(string symbol)
  {
   double pipSize = GetPipSize(symbol);
   SymbolSpecs sp = GetSymbolSpecs(symbol);
   double pipValue = (sp.TickSize > 0.0)
                     ? sp.TickValue * (pipSize / sp.TickSize) : 0.0;
   ENUM_SYMBOL_SWAP_MODE mode =
      (ENUM_SYMBOL_SWAP_MODE)SymbolInfoInteger(symbol, SYMBOL_SWAP_MODE);
   g_biayaSwapLong = SymbolInfoDouble(symbol, SYMBOL_SWAP_LONG);
   g_biayaSwapShort = SymbolInfoDouble(symbol, SYMBOL_SWAP_SHORT);
   g_biayaSwapLongPips = BiayaSwapSisiPips(g_biayaSwapLong, mode, pipSize,
                                           pipValue, sp.Point);
   g_biayaSwapShortPips = BiayaSwapSisiPips(g_biayaSwapShort, mode, pipSize,
                                            pipValue, sp.Point);
   //--- Bug 3 (audit): worst harus BERTANDA per sisi, bukan max(abs) —
   //--- dulu UKOIL BUY 0 dipaksa 13.21 (ambil short) & XCUUSD SELL 0.21
   //--- dipaksa 32.88 (ambil long). Pemanggil yang tahu arah pakai
   //--- swapLongPips/swapShortPips lewat CalcTotalBiayaPips(arah, ...).
   //--- TANDA BIAYA (audit tanda): swapCash negatif = kita bayar.
   //--- g_biayaSwapPips disimpan CASH (jujur); BIAYA = -(cash). Sisi
   //--- termahal = nilai bertanda TERKECIL (paling negatif = biaya
   //--- terbesar); kalau kedua sisi positif (kita dibayar), min =
   //--- profit terkecil = biaya terbesar. max(abs) salah arah.
   g_biayaSwapPips = MathMin(g_biayaSwapLongPips, g_biayaSwapShortPips);
   return g_biayaSwapPips;
  }

//+------------------------------------------------------------------+
//| USD per 1.0 lot SATU SISI — mode-aware, semua dari data broker.  |
//| swap = nilai mentah SYMBOL_SWAP_LONG/SHORT. Return 0 = tidak      |
//| terkonversi (catatan di ket — jujur, bukan 0 karangan).          |
//+------------------------------------------------------------------+
double BiayaSwapSisiUsd(const double swap, const ENUM_SYMBOL_SWAP_MODE mode,
                        const string symbol, string &ket)
  {
   ket = "";
   if(swap == 0.0)
     {
      ket = "swap 0";
      return 0.0;
     }
   SymbolSpecs sp = GetSymbolSpecs(symbol);
   if(mode == SYMBOL_SWAP_MODE_CURRENCY_DEPOSIT ||
      mode == SYMBOL_SWAP_MODE_CURRENCY_MARGIN)
     {
      //--- nilai sudah dalam mata uang deposit/margin akun = USD akun
      ket = "mode deposit/margin (mata uang akun)";
      return swap;
     }
   if(mode == SYMBOL_SWAP_MODE_CURRENCY_SYMBOL)
     {
      //--- nilai dalam mata uang quote simbol -> kurs REAL broker
      string curQuote = SymbolInfoString(symbol, SYMBOL_CURRENCY_PROFIT);
      string curAkun = AccountInfoString(ACCOUNT_CURRENCY);
      if(curQuote == curAkun)
        {
         ket = "mode mata uang simbol (= mata uang akun)";
         return swap;
        }
      double kurs = ConvertRate(curQuote, curAkun);
      if(kurs <= 0.0)
        {
         ket = "kurs " + curQuote + "->" + curAkun + " belum ada dari broker";
         return 0.0;
        }
      ket = "mode mata uang simbol, kurs real " + curQuote + "->" + curAkun;
      return swap * kurs;
     }
   if(mode == SYMBOL_SWAP_MODE_POINTS)
     {
      //--- nilai dalam POINT -> USD per lot = point * nilaiPointPerLot
      if(sp.TickSize > 0.0 && sp.TickValue > 0.0)
        {
         ket = "mode points, nilai point dari tick simbol";
         return swap * (sp.TickValue / sp.TickSize) * sp.Point;
        }
      ket = "tick data tidak ada";
      return 0.0;
     }
   if(mode == SYMBOL_SWAP_MODE_DISABLED)
     {
      //--- mode 0 = broker tidak menerapkan swap (XM kirim nilai mentah
      //--- tapi mode DISABLED) — jujur: 0 + catatan, bukan tebak
      ket = "swap mode DISABLED (broker tidak terapkan swap)";
      return 0.0;
     }
   ket = "mode swap INTEREST/REOPEN — belum ada konversi (jujur)";
   return 0.0;
  }

//--- Baca swap Long & Short SEKALI jadi: USD per 1.0 lot per sisi.
//--- Long dan Short TIDAK PERNAH tertukar (dipanggil terpisah).
void BiayaSwapBacaUsdSisi(const string symbol, double &usdLong,
                          double &usdShort, string &ketLong,
                          string &ketShort)
  {
   ENUM_SYMBOL_SWAP_MODE mode =
      (ENUM_SYMBOL_SWAP_MODE)SymbolInfoInteger(symbol, SYMBOL_SWAP_MODE);
   double swapLong = SymbolInfoDouble(symbol, SYMBOL_SWAP_LONG);
   double swapShort = SymbolInfoDouble(symbol, SYMBOL_SWAP_SHORT);
   usdLong = BiayaSwapSisiUsd(swapLong, mode, symbol, ketLong);
   usdShort = BiayaSwapSisiUsd(swapShort, mode, symbol, ketShort);
  }

#endif // BIAYA_SWAP_MQH
