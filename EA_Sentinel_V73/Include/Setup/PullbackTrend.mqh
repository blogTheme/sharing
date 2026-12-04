//+------------------------------------------------------------------+
//| Setup/PullbackTrend.mqh — STEP 71.6 (1 FILE = 1 FUNGSI)          |
//| SATU-SATUNYA deteksi JALUR B = TREND PULLBACK (dual-setup):      |
//|   1. Tren kuat: ADX di atas cfg.adxPullbackMin (28 — SATU        |
//|      SUMBER config) DAN arah tren dari TrenArahBaca (EMA50 vs    |
//|      EMA200 — satu sumber) DAN EMA50/200 "melebar sehat":        |
//|      jarak kedua EMA >= cfg.emaSpreadAtrMin x ATR14 (data).      |
//|   2. Koreksi ke zona EMA 20 (cfg.emaPullbackFast) atau EMA 50    |
//|      (cfg.emaFast): BUY = low bar menembus zona dari atas;       |
//|      SELL = high bar menyentuh zona dari bawah (bufferPips cfg). |
//|   3. Candle penolakan SEARAH tren: BUY = bullish (close>open)    |
//|      dgn wick bawah >= body x cfg.rejectionWickRatio ATAU        |
//|      engulfing bullish; SELL = cermin. Semua dari data harga.    |
//| JALUR B TIDAK AKTIF bila tren tidak kuat (ADX lemah / EMA        |
//| sempit) — return false + alasan jujur.                           |
//| TIDAK deteksi S/R 50 bar (StrukturSR.mqh). Fakeout cooldown      |
//| memakai state yang sama dgn Jalur A (param dari EA).             |
//+------------------------------------------------------------------+
#ifndef PULLBACK_TREND_MQH_716
#define PULLBACK_TREND_MQH_716

#include <Strategies/StrategyConfig.mqh>
#include <STBAYU01Entry.mqh> // E67GetHandles/E67Value + SpreadRata20BarPips
#include <Setup/TrenFilter.mqh>

//--- cache handle ATR + EMA20 (satu per simbol/tf — hindari leak)
#define PB_HANDLE_SLOTS 96
struct PBHandle
  {
   string sym;
   ENUM_TIMEFRAMES tf;
   int hAtr;
   int hEmaZone;
  };
PBHandle g_pbCache[PB_HANDLE_SLOTS];
int g_pbCacheN = 0;

bool PBHandles(const string symbol, const ENUM_TIMEFRAMES tf,
               const STBAYU01Config &cfg, int &hAtr, int &hEmaZone)
  {
   hAtr = INVALID_HANDLE;
   hEmaZone = INVALID_HANDLE;
   for(int i = 0; i < g_pbCacheN; i++)
      if(g_pbCache[i].sym == symbol && g_pbCache[i].tf == tf)
        {
         hAtr = g_pbCache[i].hAtr;
         hEmaZone = g_pbCache[i].hEmaZone;
         return (hAtr != INVALID_HANDLE && hEmaZone != INVALID_HANDLE);
        }
   if(g_pbCacheN >= PB_HANDLE_SLOTS)
      return false;
   hAtr = iATR(symbol, tf, cfg.atrPeriod);
   hEmaZone = iMA(symbol, tf, cfg.emaPullbackFast, 0, MODE_EMA, PRICE_CLOSE);
   if(hAtr == INVALID_HANDLE || hEmaZone == INVALID_HANDLE)
      return false;
   g_pbCache[g_pbCacheN].sym = symbol;
   g_pbCache[g_pbCacheN].tf = tf;
   g_pbCache[g_pbCacheN].hAtr = hAtr;
   g_pbCache[g_pbCacheN].hEmaZone = hEmaZone;
   g_pbCacheN++;
   return true;
  }

//+------------------------------------------------------------------+
//| Deteksi Jalur B. return true + sig terisi bila sinyal pullback   |
//| sah. ket = alasan (untuk log JALUR_B). Tren tidak kuat -> false. |
//+------------------------------------------------------------------+
bool PullbackJalurB(const string symbol, const string base,
                    const ENUM_TIMEFRAMES tf, const STBAYU01Config &cfg,
                    const datetime lastFakeoutBarTime,
                    EntrySignal &sig, string &ket)
  {
   ket = "";
   if(StringLen(symbol) == 0)
     {
      ket = "PAIR_TIDAK_ADA";
      return false;
     }
   double pipSize = GetPipSize(symbol);
   if(pipSize <= 0.0)
     {
      ket = "DATA_PIP_TIDAK_ADA";
      return false;
     }

   //--- 0. FAKEOUT COOLDOWN (state yang sama dgn Jalur A — anti duplikat
   //--- logika state, hanya kondisi pintu yang sama)
   if(lastFakeoutBarTime != 0)
     {
      long barSejak = (long)((TimeCurrent() - lastFakeoutBarTime) /
                             PeriodSeconds(tf));
      double closeK = iClose(symbol, tf, 1);
      if(barSejak < cfg.cooldownBars)
        {
         ket = "COOLDOWN_FAKEOUT_" + IntegerToString((int)cfg.cooldownBars) + "BAR";
         return false;
        }
     }

   //--- 1. TREN KUAT: ADX > ambang (SATU SUMBER config 28)
   int hFast, hSlow, hRsi, hAdx;
   E67GetHandles(symbol, tf, cfg, hFast, hSlow, hRsi, hAdx);
   double emaFast = E67Value(hFast);   // EMA 50
   double emaSlow = E67Value(hSlow);   // EMA 200
   double adx = E67Value(hAdx);
   if(emaFast == 0.0 || emaSlow == 0.0 || adx == 0.0)
     {
      ket = "DATA_EMA_ADX_TIDAK_ADA";
      return false;
     }
   if(adx <= cfg.adxPullbackMin)
     {
      ket = "TREN_TIDAK_KUAT_ADX_" + DoubleToString(adx, 1) + "<=" +
            DoubleToString(cfg.adxPullbackMin, 0);
      return false; // TIDAK ADA sinyal pullback saat tren lemah
     }
   int arah = TrenArahBaca(symbol, tf, cfg, emaFast, emaSlow);
   if(arah == 0)
     {
      ket = "TREN_DATAR_EMA50_EMA200";
      return false;
     }

   //--- 2. EMA50/200 MELEBAR SEHAT: jarak >= emaSpreadAtrMin x ATR14
   int hAtr = INVALID_HANDLE, hEmaZone = INVALID_HANDLE;
   if(!PBHandles(symbol, tf, cfg, hAtr, hEmaZone))
     {
      ket = "HANDLE_ATR_EMA20_TIDAK_SIAP";
      return false;
     }
   double bufA[1];
   if(CopyBuffer(hAtr, 0, 1, 1, bufA) != 1 || bufA[0] <= 0.0)
     {
      ket = "DATA_ATR_TIDAK_ADA";
      return false;
     }
   double atr14 = bufA[0];
   double jarakEma = MathAbs(emaFast - emaSlow);
   if(jarakEma < cfg.emaSpreadAtrMin * atr14)
     {
      ket = "EMA_MELEBAR_KURANG_" + DoubleToString(jarakEma / atr14, 2) +
            "ATR<" + DoubleToString(cfg.emaSpreadAtrMin, 2) + "ATR";
      return false;
     }

   //--- 3. KOOREKSI ke zona EMA20 / EMA50 (bufferPips dari config)
   double bufZ[1];
   if(CopyBuffer(hEmaZone, 0, 1, 1, bufZ) != 1)
     {
      ket = "DATA_EMA20_TIDAK_ADA";
      return false;
     }
   double emaZone = bufZ[0]; // EMA 20
   double buffer = cfg.bufferPips * pipSize;

   //--- 4. CANDLE PENOLAKAN SEARAH TREN (bar 1 tutup; matematika harga)
   double open1 = iOpen(symbol, tf, 1);
   double close1 = iClose(symbol, tf, 1);
   double high1 = iHigh(symbol, tf, 1);
   double low1 = iLow(symbol, tf, 1);
   double open2 = iOpen(symbol, tf, 2);
   double close2 = iClose(symbol, tf, 2);
   double body = MathAbs(close1 - open1);
   double upperWick = high1 - MathMax(open1, close1);
   double lowerWick = MathMin(open1, close1) - low1;

   EntrySignal ok;
   ok.isBuy = false;
   ok.isSell = false;
   ok.isJadi = false;
   ok.alasanBatal = ket;
   ok.resistance = 0.0;
   ok.support = 0.0;
   ok.entryPrice = close1;
   sig = ok;

   if(arah > 0)
     {
      //--- TREN NAIK: koreksi = low menyentuh zona EMA20/EMA50 dari atas
      bool koreksi = (low1 <= emaZone + buffer) || (low1 <= emaFast + buffer);
      if(!koreksi)
        {
         ket = "BELUM_KOREKSI_KE_EMA" +
               IntegerToString(cfg.emaPullbackFast) + "/" +
               IntegerToString(cfg.emaFast);
         return false;
        }
      //--- penolakan bullish: pin bar (wick bawah >= body x rasio) ATAU
      //--- engulfing bullish — semua dari harga, bukan tebakan pola
      bool pinBar = (body > 0.0 && lowerWick >= body * cfg.rejectionWickRatio &&
                     close1 > open1);
      bool engulf = (close1 > open1 && close1 > open2 && open1 < close2);
      if(!pinBar && !engulf)
        {
         ket = "BELUM_CANDLE_PENOLAKAN_BULL";
         return false;
        }
      sig.isBuy = true;
      sig.isJadi = true;
      sig.entryPrice = close1;
      ket = "TREND PULLBACK: ADX " + DoubleToString(adx, 1) +
            ", EMA50/200 melebar " + DoubleToString(jarakEma / atr14, 2) +
            " ATR, koreksi ke EMA" + IntegerToString(cfg.emaPullbackFast) +
            "/" + IntegerToString(cfg.emaFast) +
            ", candle penolakan bullish";
      return true;
     }

   //--- TREN TURUN: koreksi = high menyentuh zona dari bawah
   bool koreksiS = (high1 >= emaZone - buffer) || (high1 >= emaFast - buffer);
   if(!koreksiS)
     {
      ket = "BELUM_KOREKSI_KE_EMA" +
            IntegerToString(cfg.emaPullbackFast) + "/" +
            IntegerToString(cfg.emaFast);
      return false;
     }
   //--- penolakan bearish: pin bar atas ATAU engulfing bearish
   bool pinS = (body > 0.0 && upperWick >= body * cfg.rejectionWickRatio &&
                close1 < open1);
   bool engulfS = (close1 < open1 && close1 < open2 && open1 > close2);
   if(!pinS && !engulfS)
     {
      ket = "BELUM_CANDLE_PENOLAKAN_BEAR";
      return false;
     }
   sig.isSell = true;
   sig.isJadi = true;
   sig.entryPrice = close1;
   ket = "TREND PULLBACK: ADX " + DoubleToString(adx, 1) +
         ", EMA50/200 melebar " + DoubleToString(jarakEma / atr14, 2) +
         " ATR, koreksi ke EMA" + IntegerToString(cfg.emaPullbackFast) +
         "/" + IntegerToString(cfg.emaFast) +
         ", candle penolakan bearish";
   return true;
  }

#endif // PULLBACK_TREND_MQH_716
