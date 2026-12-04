//+------------------------------------------------------------------+
//| ExitManager.mqh — STEP 67.6                                      |
//| 1 FILE = 1 FUNGSI: kelola EXIT saja.                             |
//| TANPA buka posisi, TANPA hitung lot, TANPA cek entry.            |
//| Fungsi di sini HANYA MENGHITUNG dan MENGEMBALIKAN nilai —         |
//| caller (wire 67.9) yang OrderModify/OrderSend.                   |
//| Semua angka dari GetSTBAYU01Config() (satu sumber 67.1):         |
//| slPips, takeProfitPips, stepPips, bufferPips. StopLevel/         |
//| FreezeLevel/Digits dari SymbolInfo (resolver 67.2).              |
//| TP 0 = Runner: exit lewat SL + Step Trailing, bukan TP order.    |
//| RR 1:1.5 (cfg.rrMin) hanya validasi jarak S/R di Entry (67.5).   |
//+------------------------------------------------------------------+
#ifndef STBAYU01_EXIT_MQH
#define STBAYU01_EXIT_MQH

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>

//+------------------------------------------------------------------+
//| 1. CalcInitialSL — SL awal = entry -/+ slPips*pipSize.           |
//| Kalau terlalu dekat StopLevel -> return 0 (JANGAN dipaksa).      |
//+------------------------------------------------------------------+
double CalcInitialSL(string base, bool isBuy, double entryPrice,
                    double slPipsPakai = 0.0)
  {
   string symbol = ResolveSymbol(base);
   if(symbol == "")
      return 0.0;

   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   SymbolSpecs specs = GetSymbolSpecs(symbol);
   double pipSize = GetPipSize(symbol);

   if(entryPrice <= 0.0 || pipSize <= 0.0)
      return 0.0;

   //--- STEP 70.12: SL ATR per pair (slPipsPakai dari RiskManager
   //--- SLAwalPips); 0 = fallback config (slPips lama)
   double slPipsEfektif = (slPipsPakai > 0.0) ? slPipsPakai : cfg.slPips;
   double slDistance = slPipsEfektif * pipSize;

   //--- Cek StopLevel: SL minimal (StopLevel + buffer) pips dari entry
   //--- FIX OP: StopLevel broker dalam POINTS (bukan pips) - dulu
   //--- dikali pipSize = 10x terlalu besar di simbol 3/5 digit
   double minDistance = specs.StopLevel * specs.Point + cfg.bufferPips * pipSize;
   if(slDistance < minDistance)
     {
      Print("SL_TOO_CLOSE_STOPLEVEL: base=", base,
            " slPips=", DoubleToString(slPipsEfektif, 1),
            " minDistancePips=", DoubleToString(minDistance / pipSize, 1));
      return 0.0;
     }

   double sl = isBuy ? (entryPrice - slDistance) : (entryPrice + slDistance);
   return NormalizeDouble(sl, specs.Digits);
  }

//+------------------------------------------------------------------+
//| 2. CalcInitialTP — takeProfitPips == 0 = TIDAK ADA TP order.     |
//| TP 0 = Runner: exit lewat SL + UpdateStepTrailing di bawah,      |
//| bukan lewat TP. RR 1:1.5 (cfg.rrMin) hanya dipakai validasi      |
//| jarak S/R di Entry (67.5) — BUKAN untuk pasang TP order.         |
//| Kalau config takeProfitPips diubah != 0, baru TP dihitung:       |
//|   TP = entry +/- takeProfitPips * pipSize                        |
//+------------------------------------------------------------------+
double CalcInitialTP(string base, bool isBuy, double entryPrice, double slPrice)
  {
   string symbol = ResolveSymbol(base);
   if(symbol == "")
      return 0.0;

   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   SymbolSpecs specs = GetSymbolSpecs(symbol);
   double pipSize = GetPipSize(symbol);

   //--- STBAYU01: TP 0 = Runner -> TIDAK ada TP order
   if(cfg.takeProfitPips == 0.0)
      return 0.0;

   if(entryPrice <= 0.0 || pipSize <= 0.0)
      return 0.0;
   double tpDistance = cfg.takeProfitPips * pipSize;
   double tp = isBuy ? (entryPrice + tpDistance) : (entryPrice - tpDistance);
   return NormalizeDouble(tp, specs.Digits);
  }

//+------------------------------------------------------------------+
//| 3. UpdateStepTrailing — trailing per step cfg.stepPips pips.     |
//| steps = floor(profitPips / stepPips);                            |
//| newSL = entry +/- ((steps-1)*stepPips + bufferPips) * pipSize    |
//| Contoh BUY (step 51, buffer 3): profit 51 -> BEP+3; 102 -> +54;  |
//| 153 -> +105.                                                     |
//| Cek FreezeLevel + arah SL (BUY naik / SELL turun).               |
//| TIDAK OrderModify di sini — hanya return nilai SL baru.          |
//+------------------------------------------------------------------+
double UpdateStepTrailing(string base, bool isBuy, double entryPrice,
                          double currentSL, double currentPrice)
  {
   string symbol = ResolveSymbol(base);
   if(symbol == "")
      return currentSL;

   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   SymbolSpecs specs = GetSymbolSpecs(symbol);
   double pipSize = GetPipSize(symbol);

   if(entryPrice <= 0.0 || currentPrice <= 0.0 || pipSize <= 0.0)
      return currentSL;

   //--- profit dalam pips (arah sesuai BUY/SELL)
   double profitPips = isBuy
                       ? (currentPrice - entryPrice) / pipSize
                       : (entryPrice - currentPrice) / pipSize;

   //--- belum mencapai 1 step penuh -> SL tetap
   if(profitPips < cfg.stepPips)
      return currentSL;

   //--- jumlah step yang sudah lolos
   //--- epsilon 1e-8 utk hilangkan noise floating point
   //--- (102/51 bisa jadi 101.99999... -> floor salah jadi 1 step)
   double steps = MathFloor((profitPips + 1e-8) / cfg.stepPips);

   //--- SL baru: lock profit per step + buffer
   double lockPips = (steps - 1.0) * cfg.stepPips + cfg.bufferPips;
   double newSL = isBuy
                  ? entryPrice + lockPips * pipSize
                  : entryPrice - lockPips * pipSize;

   //--- Cek FreezeLevel: jarak newSL ke harga saat ini
   double freezeDistance = specs.FreezeLevel * specs.Point; // FIX: points, bukan pips
   if(freezeDistance > 0.0)
     {
      double gap = isBuy ? (currentPrice - newSL) : (newSL - currentPrice);
      if(gap <= freezeDistance)
         return currentSL;
     }

   //--- Cek arah: BUY SL hanya naik, SELL SL hanya turun
   if(isBuy && newSL <= currentSL)
      return currentSL;
   if(!isBuy && newSL >= currentSL)
      return currentSL;

   return NormalizeDouble(newSL, specs.Digits);
  }

//+------------------------------------------------------------------+
//| 4. CloseAllEmergency — STEP 69.11: penutup darurat SERENTAK.     |
//| Dipanggil saat daily loss mencapai batas INTERNAL dari config    |
//| (dailyMaxLossPercent = 2.6) — JANGAN tunggu pagar luar 3.0       |
//| (dailyHardStopOuter; buffer 0.4% utk slippage + komisi saat 4    |
//| posisi ditutup serentak).                                        |
//| Urutan tutup: floating loss TERBESAR dulu (profit paling         |
//| negatif); floating sama -> lot terbesar dulu.                    |
//| Semua posisi dikirim dgn OrderSendAsync dalam SIKLUS TICK yang   |
//| sama — TIDAK menunggu respons server satu per satu (hasil close  |
//| datang via OnTradeTransaction -> jurnal tetap tercatat).         |
//| Satu-satunya fungsi di ExitManager yang mengirim order (spec     |
//| STEP 69.11). Log EMERGENCY_CLOSE_ALL setelah semua terkirim.     |
//+------------------------------------------------------------------+
#define STBAYU01_MAX_CLOSE 32

void CloseAllEmergency()
  {
   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);

   long   tk[STBAYU01_MAX_CLOSE];
   double pf[STBAYU01_MAX_CLOSE];
   double lt[STBAYU01_MAX_CLOSE];
   int    n = 0;

   //--- 1) kumpulkan posisi Magic config (data real, semua pair)
   for(int i = PositionsTotal() - 1; i >= 0 && n < STBAYU01_MAX_CLOSE; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != cfg.magic)
         continue;
      tk[n] = (long)ticket;
      pf[n] = PositionGetDouble(POSITION_PROFIT);
      lt[n] = PositionGetDouble(POSITION_VOLUME);
      n++;
     }
   if(n == 0)
     {
      Print("EMERGENCY_CLOSE_ALL: tidak ada posisi terbuka (loss harian sudah di batas internal)");
      return;
     }

   //--- 2) urutkan: loss terbesar dulu; floating sama -> lot terbesar
   for(int a = 0; a < n - 1; a++)
     {
      int best = a;
      for(int b = a + 1; b < n; b++)
        {
         bool ambil = (pf[b] < pf[best]) ||
                      (pf[b] == pf[best] && lt[b] > lt[best]);
         if(ambil)
            best = b;
        }
      if(best != a)
        {
         long   tl = tk[a]; tk[a] = tk[best]; tk[best] = tl;
         double t1 = pf[a]; pf[a] = pf[best]; pf[best] = t1;
         double t2 = lt[a]; lt[a] = lt[best]; lt[best] = t2;
        }
     }

   //--- 3) tutup SERENTAK: OrderSendAsync per posisi dalam satu siklus
   //---    tick, TANPA menunggu respons server satu per satu
   int terkirim = 0;
   for(int k = 0; k < n; k++)
     {
      if(!PositionSelectByTicket((ulong)tk[k]))
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      MqlTradeRequest rq;
      MqlTradeResult  rs;
      ZeroMemory(rq);
      ZeroMemory(rs);
      rq.action       = TRADE_ACTION_DEAL;
      rq.position     = (ulong)tk[k];
      rq.symbol       = sym;
      rq.volume       = PositionGetDouble(POSITION_VOLUME);
      rq.type         = isBuy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      rq.price        = isBuy ? SymbolInfoDouble(sym, SYMBOL_BID)
                              : SymbolInfoDouble(sym, SYMBOL_ASK);
      rq.deviation = cfg.deviasiTutupPoin; // 71.10: SATU SUMBER (dulu 20 tulis tangan)
      rq.magic        = cfg.magic;
      //--- STEP 69.20: filling dari broker (tanpa hardcode IOC)
      rq.type_filling = PilihFillingMode(sym);
      if(OrderSendAsync(rq, rs))
         terkirim++;
      else
         Print("EMERGENCY_CLOSE_ALL GAGAL kirim #", tk[k], " retcode=", rs.retcode);
     }

   Print("EMERGENCY_CLOSE_ALL: ", terkirim, "/", n,
         " posisi dikirim serentak (OrderSendAsync, terbesar dulu)",
         " — tanpa entry baru sampai hari baru / AKTIFKAN LAGI");
  }

#endif // STBAYU01_EXIT_MQH
//+------------------------------------------------------------------+
