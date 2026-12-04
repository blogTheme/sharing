//+------------------------------------------------------------------+
//| RiskManager.mqh — STEP 67.7                                      |
//| 1 FILE = 1 FUNGSI: cek risk saja (boleh / tidak boleh buka       |
//| posisi baru). TANPA hitung lot, TANPA cek entry, TANPA SL/TP.    |
//| Semua angka dari GetSTBAYU01Config() (satu sumber 67.1):         |
//| maxOpenTrades, dailyMaxLossPercent, magic. biayaTetapPips,  |
//| biayaMenginapPips, biayaRabuPips TIDAK DIPAKAI lagi (70.10). |
//| Hitung jumlah posisi = tugas CALLER (kirim angka posisi dengan   |
//| Magic == cfg.magic sebagai parameter) — file ini murni.          |
//+------------------------------------------------------------------+
#ifndef STBAYU01_RISK_MQH
#define STBAYU01_RISK_MQH

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>

//+------------------------------------------------------------------+
//| STEP 71.3: BIAYA_ASLI DIPECAH 4 FILE ATOMIK (peta 71.1):
//|   Biaya/BiayaSpread.mqh     = baca spread rata-20 per pair
//|   Biaya/BiayaKomisi.mqh     = komisi deal history + 3 status jujur
//|   Biaya/BiayaSwap.mqh       = konversi swap Long/Short per mode
//|   Biaya/BiayaAggregator.mqh = SATU PINTU CalcTotalBiayaPips + paket
//| Fungsi dipindah VERBATIM — rumus tidak berubah 1 angka pun.
#include <Biaya/BiayaAggregator.mqh> // sudah menginclude 3 file biaya

struct RiskCheck
  {
   bool              bolehBuka;
   string            alasanTolak;
   double            sisaBudgetHarian;
   double            totalBiayaPips;
   double            totalRisikoPctTerbuka; // STEP 69.11: total risiko posisi terbuka
  };
//+------------------------------------------------------------------+
//| 2. IsDailyStopHit                                                |
//| lossHarian >= dayStartEquity * dailyMaxLossPercent/100 -> true   |
//| dayStartEquity <= 0 -> false (belum ada data, jangan blokir)     |
//+------------------------------------------------------------------+
bool IsDailyStopHit(double dayStartEquity, double currentEquity)
  {
   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   if(dayStartEquity <= 0.0)
      return false;
   double lossHarian  = dayStartEquity - currentEquity;
   double budgetHarian = dayStartEquity * cfg.dailyMaxLossPercent / 100.0;
   if(lossHarian >= budgetHarian)
     {
      Print("DAILY_STOP_HIT: loss=", DoubleToString(lossHarian, 2),
            " budget=", DoubleToString(budgetHarian, 2));
      return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
//| STEP 70.12 - SL ATR PER PAIR (satu sumber SL & lot di file ini).  |
//| SL = 1.5 x ATR 14 (timeframe entry, ATR dari broker — bukan       |
//| tebakan), dibatasi: forex tidak kurang 30 pips & tidak lebih      |
//| 80 pips; XAUUSD maks 120 pips (1 pip = 0.1 -> 120 pips = 12.0     |
//| dolar). Pakai PipSize STEP 70.1. Lot dihitung dari SL ATR +       |
//| Biaya Asli per pair (70.10) — bukan SL 60 pips mentah.            |
//+------------------------------------------------------------------+
#define SL_ATR_PERIODE 14
#define SL_ATR_KALI 1.5
#define SL_ATR_MIN_FOREX 30.0  // pips (batas bawah semua pair)
#define SL_ATR_MAX_FOREX 80.0  // pips (batas atas forex)
#define SL_ATR_MAX_GOLD 120.0  // pips (batas atas XAUUSD; 1 pip = 0.1)
#define SL_ATR_SLOT_MAKS 32

struct SLAtrHandle
  {
   string sym;
   ENUM_TIMEFRAMES tf;
   int h;
  };
SLAtrHandle g_slAtr[SL_ATR_SLOT_MAKS];
int g_slAtrN = 0;

//--- SL awal dalam PIPS per pair (ATR 14 x 1.5, clamp sesuai aset)
double SLATRPips(string base, ENUM_TIMEFRAMES tf)
  {
   string symbol = ResolveSymbol(base);
   if(symbol == "")
      return 0.0;
   double pipSize = GetPipSize(symbol);
   if(pipSize <= 0.0)
      return 0.0;
   //--- handle ATR per (simbol, tf) - cache
   int h = INVALID_HANDLE;
   for(int i = 0; i < g_slAtrN; i++)
      if(g_slAtr[i].sym == symbol && g_slAtr[i].tf == tf)
        {
         h = g_slAtr[i].h;
         break;
        }
   if(h == INVALID_HANDLE)
     {
      h = iATR(symbol, tf, SL_ATR_PERIODE);
      if(h == INVALID_HANDLE)
         return 0.0;
      if(g_slAtrN < SL_ATR_SLOT_MAKS)
        {
         g_slAtr[g_slAtrN].sym = symbol;
         g_slAtr[g_slAtrN].tf = tf;
         g_slAtr[g_slAtrN].h = h;
         g_slAtrN++;
        }
     }
   double buf[1];
   if(CopyBuffer(h, 0, 1, 1, buf) != 1)
      return 0.0; // ATR belum siap -> caller fallback config
   double atrPips = buf[0] / pipSize;
   double slPips = SL_ATR_KALI * atrPips;
   //--- clamp per aset (alias 70.2: base sudah XAUUSD, bukan GOLD)
   double maks = (base == "XAUUSD") ? SL_ATR_MAX_GOLD : SL_ATR_MAX_FOREX;
   if(slPips < SL_ATR_MIN_FOREX)
      slPips = SL_ATR_MIN_FOREX;
   if(slPips > maks)
      slPips = maks;
   //--- log SL ATR (throttle per base - bukti verifikasi 70.12)
   static string lastLog = "";
   if(lastLog != base)
     {
      lastLog = base;
      Print("SL_ATR ", base, ": ATR=", DoubleToString(atrPips, 1),
            " pips x 1.5 = ", DoubleToString(SL_ATR_KALI * atrPips, 1),
            " -> clamp [30..", DoubleToString(maks, 0), "] = ",
            DoubleToString(slPips, 1), " pips");
     }
   return slPips;
  }

//--- SL awal per pair utk caller EA (lot & CalcInitialSL)
double SLAwalPips(string base)
  {
   return SLATRPips(base, PERIOD_CURRENT);
  }

//+------------------------------------------------------------------+
//| 3. CanOpenNewTrade — urutan tolak:                               |
//| a) posisi Magic cfg.magic >= maxOpenTrades -> MAKS_PENUH         |
//| b) daily stop hit -> DAILY_STOP_HIT                              |
//| c) sisa budget <= 0 -> DAILY_STOP_HABIS                          |
//| lolos semua -> bolehBuka=true, sisaBudget + totalBiaya terisi    |
//+------------------------------------------------------------------+
RiskCheck CanOpenNewTrade(double dayStartEquity, double currentEquity,
                          int openPositionsMagic1101, int jumlahMalamRencana, bool isRabu,
                       string base = "")
  {
   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   RiskCheck r;
   r.bolehBuka = false;
   r.alasanTolak = "";
   r.sisaBudgetHarian = 0.0;
   r.totalBiayaPips = 0.0;
   r.totalRisikoPctTerbuka = 0.0;

   //--- STEP 69.11 (paling dulu): pagar LUAR — daily loss sudah
   //--- mencapai dailyHardStopOuter (3.0 dari config) -> log
   //--- DAILY_HARD_STOP, tanpa entry baru sampai hari baru.
   if(dayStartEquity > 0.0)
     {
      double lossLuar = dayStartEquity - currentEquity;
      double budgetLuar = dayStartEquity * cfg.dailyHardStopOuter / 100.0;
      if(lossLuar >= budgetLuar)
        {
         Print("DAILY_HARD_STOP: loss=", DoubleToString(lossLuar, 2),
               " >= pagar luar ", DoubleToString(budgetLuar, 2),
               " (", DoubleToString(cfg.dailyHardStopOuter, 1),
               "%) — tanpa entry sampai hari baru");
         r.alasanTolak = "DAILY_HARD_STOP_" +
                         DoubleToString(cfg.dailyHardStopOuter, 1) + "PCT";
         return r;
        }
     }

   //--- a) batas posisi (HANYA Magic cfg.magic — angka dari caller)
   if(openPositionsMagic1101 >= cfg.maxOpenTrades)
     {
      r.alasanTolak = "MAKS_" + IntegerToString(cfg.maxOpenTrades) + "_POSISI_PENUH";
      return r;
     }

   //--- STEP 69.11: total risiko posisi terbuka (risk BARU dari config;
   //--- 4 x 0.65% = 2.6% = internal) -> tolak entry baru (RISK_BLOCK
   //--- ditulis caller) bila sudah mencapai batas internal
   double totalRisikoPct = openPositionsMagic1101 * cfg.riskPercent;
   r.totalRisikoPctTerbuka = totalRisikoPct;
   if(totalRisikoPct >= cfg.dailyMaxLossPercent)
     {
      r.alasanTolak = "TOTAL_RISIKO_" + DoubleToString(totalRisikoPct, 2) +
                      "PCT_MIN_" + DoubleToString(cfg.dailyMaxLossPercent, 2) + "PCT";
      return r;
     }

   //--- b) daily hard stop
   if(IsDailyStopHit(dayStartEquity, currentEquity))
     {
      r.alasanTolak = "DAILY_STOP_" + DoubleToString(cfg.dailyMaxLossPercent, 0) + "PCT_HIT";
      return r;
     }

   //--- c) sisa budget harian
   double budgetHarian  = dayStartEquity * cfg.dailyMaxLossPercent / 100.0;
   double lossHarian    = dayStartEquity - currentEquity;
   double sisaBudget    = budgetHarian - lossHarian;
   if(sisaBudget <= 0.0)
     {
      r.alasanTolak = "DAILY_STOP_HABIS";
      return r;
     }

   //--- d) lolos semua -> isi struct
   r.bolehBuka = true;
   r.alasanTolak = "";
   r.sisaBudgetHarian = sisaBudget;
   r.totalBiayaPips = CalcTotalBiayaPips(0, jumlahMalamRencana, isRabu, base); // arah belum tahu
   return r;
  }

//+------------------------------------------------------------------+
//| STEP 70.15 - LOGGING EKSEKUSI: FAKTA SAJA, BUKAN TUDUHAN        |
//| Per order: jam server broker, pair, arah, harga minta, harga   |
//| fill, slippage pips + USD, spread saat minta & saat fill,      |
//| waktu tunggu ms, retcode, alasan tolak. Kata "curang" tidak    |
//| pernah ditulis; hanya token fakta: SLIPPAGE_12PIPS,            |
//| SPREAD_8PIPS, RETCODE_10030. Slip > 10 pips = Perlu Perhatian. |
//+------------------------------------------------------------------+
#include <Log/FaktaEksekusi.mqh> // 71.10: log eksekusi SATU tempat (dipindah VERBATIM) + FaktaCatatBlok
#endif // STBAYU01_RISK_MQH
//+------------------------------------------------------------------+
