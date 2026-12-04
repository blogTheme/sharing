//+------------------------------------------------------------------+
//|                                            SymbolHelper.mqh      |
//|                                        EA PRO BAYU JONGGOL       |
//+------------------------------------------------------------------+
//| STEP 13 -> STEP 71.2: SPEK SIMBOL dari broker (digit/point/|
//| tick/contract/normalize/available). Potong suffix (BasePairOf)|
//| + deteksi suffix broker PINDAH ke Simbol/NormalisasiSimbol.mqh|
//| (D1 71.2: KANON SimbolBersih - satu implementasi, wrapper di |
//| sana); file ini tinggal include dan pakai ulang.             |
//+------------------------------------------------------------------+
#ifndef SENTINEL_SYMBOLHELPER_MQH
#define SENTINEL_SYMBOLHELPER_MQH

#include <Simbol/NormalisasiSimbol.mqh> // D1 71.2: KANON suffix

//--- D1 71.2: g_symbolSuffix* + BasePairOf + SuffixDetectBroker +
//--- InitSymbolSuffix pindah verbatim ke Simbol/NormalisasiSimbol.mqh
//--- (include di bawah); file ini pakai ulang lewat include.

//+------------------------------------------------------------------+
//| SymbolAvailable: simbol ada + tradeable di broker?               |
//+------------------------------------------------------------------+
bool SymbolAvailable(const string symbol)
  {
   if(symbol == "")
      return false;
   //--- STEP 25.9: SymbolSelect(symbol, true) = PASTIKAN simbol
   //--- TERPILIH di Market Watch. Dulu parameter false = HAPUS dari
   //--- Market Watch: di tester simbol chart tak bisa dihapus ->
   //--- "tidak tersedia" -> EURUSD.m tak pernah jadi kandidat scan
   //--- (0 trade); simbol lain justru ikut dihapus (perilaku terbalik).
   if(!SymbolSelect(symbol, true))
      return false;
   long tradeMode = SymbolInfoInteger(symbol, SYMBOL_TRADE_MODE);
   return tradeMode != SYMBOL_TRADE_MODE_DISABLED;
  }

//--- Digit/point/tick/contract dari broker (SATU SUMBER)
int DigitsOf(const string symbol)
  {
   return (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
  }

double PointOf(const string symbol)
  {
   return SymbolInfoDouble(symbol, SYMBOL_POINT);
  }

double TickSizeOf(const string symbol)
  {
   double v = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(v <= 0.0)
      v = PointOf(symbol); // fallback aman per simbol (bukan hardcode)
   return v;
  }

double TickValueOf(const string symbol)
  {
   return SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
  }

double ContractSizeOf(const string symbol)
  {
   return SymbolInfoDouble(symbol, SYMBOL_TRADE_CONTRACT_SIZE);
  }

//+------------------------------------------------------------------+
//| NormalizePrice: harga disesuaikan digits + tick size broker.     |
//| EURUSD (5 digit, tick 0.00001) beda dgn XAUUSD (2 digit, tick    |
//| 0.01) — JANGAN samakan.                                          |
//+------------------------------------------------------------------+
double NormalizePrice(const string symbol, const double price)
  {
   int digits = DigitsOf(symbol);
   double tick = TickSizeOf(symbol);
   double p = NormalizeDouble(price, digits);
   if(tick > 0.0)
     {
      double aligned = MathRound(p / tick) * tick;
      p = NormalizeDouble(aligned, digits);
     }
   return p;
  }

//+------------------------------------------------------------------+
//| VolumeNormalize: lot sesuai SYMBOL_VOLUME_STEP/MIN/MAX broker.   |
//| (dulu NormalizeDouble(volume, 2) — crypto step 0.001 bisa salah) |
//+------------------------------------------------------------------+
double VolumeNormalize(const string symbol, double volume)
  {
   double step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   double minV = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxV = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   if(step > 0.0)
      volume = MathFloor(volume / step + 0.5) * step;
   if(minV > 0.0 && volume < minV)
      volume = minV;
   if(maxV > 0.0 && volume > maxV)
      volume = maxV;
   return volume;
  }

//+------------------------------------------------------------------+
//| SymbolHelperBuildSymbolInfo: JSON symbolInfo semua base pair     |
//| aktif utk heartbeat (digits/point/tick/contract dari broker).    |
//+------------------------------------------------------------------+
string SymbolHelperBuildSymbolInfo(const string &bases[])
  {
   string json = "{";
   int total = ArraySize(bases);
   int added = 0;
   for(int i = 0; i < total; i++)
     {
      string base = bases[i];
      string sym = AutoFixSymbol(base);
      if(!SymbolAvailable(sym))
         continue;
      if(added > 0)
         json += ",";
      json += "\"" + sym + "\":{\"base\":\"" + base + "\"" +
              ",\"digits\":" + IntegerToString(DigitsOf(sym)) +
              ",\"point\":" + DoubleToString(PointOf(sym), 8) +
              ",\"tickSize\":" + DoubleToString(TickSizeOf(sym), 8) +
              ",\"tickValue\":" + DoubleToString(TickValueOf(sym), 5) +
              ",\"contractSize\":" + DoubleToString(ContractSizeOf(sym), 2) +
              ",\"available\":true}";
      added++;
     }
   json += "}";
   return json;
  }

//+------------------------------------------------------------------+
//| STEP 15: SpreadPointsOf — spread REAL dari broker (SYMBOL_SPREAD,|
//| poin) — bukan angka yang diketik.                                |
//+------------------------------------------------------------------+
long SpreadPointsOf(const string symbol)
  {
   return SymbolInfoInteger(symbol, SYMBOL_SPREAD);
  }

//+------------------------------------------------------------------+
//| STEP 15: AtrPctH1Of — ATR H1 REAL (iATR broker) sebagai % harga, |
//| cache 60 detik per symbol (iATR tiap heartbeat 28 pair = boros). |
//| Return -1.0 = data belum tersedia (bukan 0 palsu).               |
//+------------------------------------------------------------------+
#define SYMBOLHELPER_ATR_CACHE_SEC 60

double AtrPctH1Of(const string symbol)
  {
   static string cacheSym[];
   static double cacheVal[];
   static uint   cacheMs[];
   static int    cacheN = 0;

   uint nowMs = GetTickCount();
   for(int i = 0; i < cacheN; i++)
      if(cacheSym[i] == symbol)
        {
         if(cacheMs[i] != 0 &&
            nowMs - cacheMs[i] < SYMBOLHELPER_ATR_CACHE_SEC * 1000)
            return cacheVal[i];
         break;
        }

   int handle = iATR(symbol, PERIOD_H1, 14);
   if(handle == INVALID_HANDLE)
      return -1.0;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(handle, 0, 0, 2, buf) < 2)
     {
      IndicatorRelease(handle);
      return -1.0;
     }
   IndicatorRelease(handle);

   double atr = buf[1];
   double price = SymbolInfoDouble(symbol, SYMBOL_BID);
   if(price <= 0.0 || atr <= 0.0)
      return -1.0;
   double pct = (atr / price) * 100.0;

   bool found = false;
   for(int i = 0; i < cacheN; i++)
      if(cacheSym[i] == symbol)
        {
         cacheVal[i] = pct;
         cacheMs[i] = nowMs;
         found = true;
         break;
        }
   if(!found)
     {
      int n = cacheN + 1;
      ArrayResize(cacheSym, n);
      ArrayResize(cacheVal, n);
      ArrayResize(cacheMs, n);
      cacheSym[cacheN] = symbol;
      cacheVal[cacheN] = pct;
      cacheMs[cacheN] = nowMs;
      cacheN = n;
     }
   return pct;
  }

//+------------------------------------------------------------------+
//| SymbolHelperBuildSpreadAtr: JSON spread (poin) + ATR H1 (%)      |
//| per simbol resolved — data REAL broker utk skor pair di Next.    |
//| {"spreads":{"EURUSD.m":12},"atrPctH1":{"EURUSD.m":0.051}}        |
//+------------------------------------------------------------------+
string SymbolHelperBuildSpreadAtr(const string &bases[])
  {
   string spreads = "{";
   string atrs = "{";
   int total = ArraySize(bases);
   int added = 0;
   for(int i = 0; i < total; i++)
     {
      string sym = AutoFixSymbol(bases[i]);
      if(!SymbolAvailable(sym))
         continue;
      if(added > 0)
        {
         spreads += ",";
         atrs += ",";
        }
      spreads += "\"" + sym + "\":" +
                 IntegerToString((int)SpreadPointsOf(sym));
      double atrPct = AtrPctH1Of(sym);
      atrs += "\"" + sym + "\":" +
              (atrPct >= 0.0 ? DoubleToString(atrPct, 4) : "null");
      added++;
     }
   spreads += "}";
   atrs += "}";
   return "{\"spreads\":" + spreads + ",\"atrPctH1\":" + atrs + "}";
  }

#endif // SENTINEL_SYMBOLHELPER_MQH
