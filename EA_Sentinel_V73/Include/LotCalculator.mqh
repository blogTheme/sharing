//+------------------------------------------------------------------+
//| LotCalculator.mqh — STEP 67.3                                    |
//| 1 FILE = 1 FUNGSI: hitung lot saja.                              |
//| FLEKSIBEL MODAL + LEVERAGE: modal $10..$10000, leverage apa      |
//| saja dibaca dari ACCOUNT_LEVERAGE (tanpa hardcode).              |
//| Lot = MIN(Lot Risiko, Lot Margin, Lot Daily), floor ke           |
//| SYMBOL_VOLUME_STEP. Lot < MinLot -> return 0 + log SKIP          |
//| (TIDAK dipaksa entry). Standard/Cent/Micro otomatis dari         |
//| TICK_VALUE + VOLUME_STEP broker — tanpa "if Cent" manual.        |
//| Angka risiko/SL/daily dari GetSTBAYU01Config() (satu sumber).    |
//+------------------------------------------------------------------+
#ifndef LOT_CALCULATOR_MQH_673
#define LOT_CALCULATOR_MQH_673

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>

//--- buffer margin (satu-satunya konstanta di file ini, bernama)
#define MARGIN_SAFETY 0.80

//--- STEP 71.4: STATUS hasil hitung terakhir (pola g_biayaKomisiSumber).
//--- Rumus TIDAK berubah — statusnya supaya pemanggil (EA) bisa
//--- membedakan MODAL_KURANG (lot < MinLot -> JANGAN dipaksa entry,
//--- alasan dikirim ke Heartbeat) dari blok lain (daily habis / data).
#define LOT_OK            0
#define LOT_MODAL_KURANG  1
#define LOT_DAILY_HABIS   2
#define LOT_DATA_TIDAK_ADA 3
#define LOT_PAIR_TIDAK_ADA 4
int    g_lotStatusTerakhir = LOT_DATA_TIDAK_ADA;
string g_lotAlasanTerakhir = "Belum ada hitung lot"; // jujur, bukan 0

//--- nama status (satu tempat, dipakai log + heartbeat)
string LotStatusNama(int status)
  {
   if(status == LOT_OK)
      return "OK";
   if(status == LOT_MODAL_KURANG)
      return "MODAL_KURANG";
   if(status == LOT_DAILY_HABIS)
      return "DAILY_HABIS";
   if(status == LOT_PAIR_TIDAK_ADA)
      return "PAIR_TIDAK_ADA";
   return "DATA_TIDAK_ADA";
  }

//+------------------------------------------------------------------+
//| Hitung digit desimal dari StepLot (0.01 -> 2, 0.001 -> 3)        |
//+------------------------------------------------------------------+
int LotDigitsFromStep(double step)
  {
   int    digits = 0;
   double s      = step;
   while(digits < 8 && s > 0.0 && MathAbs(s - MathRound(s)) > 1e-9)
     {
      s *= 10.0;
      digits++;
     }
   return digits;
  }

//+------------------------------------------------------------------+
//| Fungsi utama: lot STBAYU01                                       |
//| base      = pair DASAR ("EURUSD"/"GBPUSD"/"XAUUSD", tanpa suffix)|
//| slPips    = SL dalam pips (dari config, tidak diubah di sini)    |
//| dayStartEquity = equity awal hari (budget dailyMaxLossPercent)   |
//| dailyLossSoFar = loss harian yang sudah terpakai                 |
//| biayaPips = biaya total rencana (RiskManager CalcTotalBiayaPips) |
//|   STEP 69.2: biaya (tetap + menginap + Rabu) dihitung ke risiko  |
//|   efektif -> lot lebih kecil (konservatif). Default 0 = perilaku |
//|   lama utk pemanggil lama.                                       |
//+------------------------------------------------------------------+
double CalculateLotSTBAYU01(string base, double slPips, double dayStartEquity,
                            double dailyLossSoFar, double biayaPips = 0.0)
  {
   //--- reset status tiap hitung (jujur: tidak ada angka lama menggantung)
   g_lotStatusTerakhir = LOT_DATA_TIDAK_ADA;
   g_lotAlasanTerakhir = "DATA_TIDAK_ADA";

   //--- resolve simbol broker (suffix hasil deteksi, tanpa hardcode)
   string symbol = ResolveSymbol(base);
   if(symbol == "")
     {
      Print("PAIR_TIDAK_ADA: ", base);
      g_lotStatusTerakhir = LOT_PAIR_TIDAK_ADA;
      g_lotAlasanTerakhir = "PAIR_TIDAK_ADA";
      return 0.0;
     }

   //--- config SATU SUMBER + specs + pipSize dari resolver 67.2
   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   SymbolSpecs specs = GetSymbolSpecs(symbol);
   double pipSize = GetPipSize(symbol);

   //--- data REAL akun & broker (tanpa hardcode leverage)
   double leverage = (double)AccountInfoInteger(ACCOUNT_LEVERAGE);
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double price    = SymbolInfoDouble(symbol, SYMBOL_ASK);

   if(price <= 0.0 || specs.TickSize <= 0.0 || pipSize <= 0.0 ||
      slPips <= 0.0 || specs.StepLot <= 0.0)
      return 0.0; // status tetap DATA_TIDAK_ADA (di atas)

   //--- PipValue per 1 lot (EURUSD.m: tickValue 1.0 x pipSize/tickSize
   //--- = 1.0 x 10 = 10 — hasil hitung, bukan angka tulis tangan)
   double pipValuePerLot = specs.TickValue * (pipSize / specs.TickSize);
   if(pipValuePerLot <= 0.0)
      return 0.0; // status tetap DATA_TIDAK_ADA (di atas)

   //--- Risiko efektif = SL + biaya rencana (STEP 69.2: biaya masuk
   //--- hitungan, bukan komentar — SL 60 pips + biaya -> budget risk
   //--- harus menutup SL DAN biaya)
   //--- STEP 70.23A audit: di jalur LOT saja biaya di-flokan ke 0 —
   //--- biaya negatif (swap profit) tidak boleh mengecilkan penyebut
   //--- dan membesarkan lot (melanggar Risk Guard 0.65%); profit
   //--- swap tidak pasti (trade bisa tutup di hari sama) dan bisa
   //--- berubah besok. Untuk TAMPIL/AUDIT biaya tetap bertanda.
   double efektifPips = slPips + MathMax(biayaPips, 0.0);
   if(efektifPips <= 0.0)
      return 0.0;

   //--- 1. Lot Risiko: riskPercent% dari equity / (risiko efektif x PipValue)
   double lotRisiko = (equity * cfg.riskPercent / 100.0) / (efektifPips * pipValuePerLot);

   //--- 2. Lot Margin: equity x MARGIN_SAFETY / MarginPerLot
   double lotMargin = 0.0;
   if(leverage > 0.0)
     {
      double marginPerLot = (specs.Contract * price) / leverage;
      if(marginPerLot > 0.0)
         lotMargin = (equity * MARGIN_SAFETY) / marginPerLot;
     }

   //--- 3. Lot Daily: sisa budget harian / (slPips x PipValue)
   double budgetHarian   = dayStartEquity * cfg.dailyMaxLossPercent / 100.0;
   double sisaBudget     = budgetHarian - dailyLossSoFar;
   if(sisaBudget <= 0.0)
     {
      Print("DAILY_STOP_HABIS: base=", base, " sisaBudget=", DoubleToString(sisaBudget, 2));
      g_lotStatusTerakhir = LOT_DAILY_HABIS;
      g_lotAlasanTerakhir = "DAILY_STOP_HABIS sisa=" +
                            DoubleToString(sisaBudget, 2);
      return 0.0;
     }
   double lotDaily = sisaBudget / (efektifPips * pipValuePerLot);

   double lotRaw = MathMin(MathMin(lotRisiko, lotMargin), lotDaily);
   if(lotRaw <= 0.0)
      return 0.0;

   //--- Floor ke SYMBOL_VOLUME_STEP + normalisasi (digit dari StepLot)
   double lot = MathFloor(lotRaw / specs.StepLot) * specs.StepLot;
   lot = NormalizeDouble(lot, LotDigitsFromStep(specs.StepLot));

   //--- Batas broker: lot < MinLot -> SKIP (JANGAN paksa MinLot)
   //--- STEP 71.4: status MODAL_KURANG — equity belum cukup utk lot
   //--- minimum broker; JANGAN dipaksa 0.01; alasan lengkap utk
   //--- Heartbeat (NEXT tampil apa adanya).
   if(lot < specs.MinLot)
     {
      //--- STEP 69.2: label log LOT_SKIP (spec) — isi info tetap lengkap
      Print("LOT_SKIP: base=", base, " lotHitung=", DoubleToString(lot, 8),
            " < MinLot=", DoubleToString(specs.MinLot, 2),
            " equity=", DoubleToString(equity, 2),
            " leverage=", (int)leverage,
            " risikoEfektifPips=", DoubleToString(efektifPips, 1));
      g_lotStatusTerakhir = LOT_MODAL_KURANG;
      g_lotAlasanTerakhir = "lot hitung " + DoubleToString(lot, 4) +
                            " < lot minimum broker " +
                            DoubleToString(specs.MinLot, 2) +
                            " (equity " + DoubleToString(equity, 2) +
                            " " + AccountInfoString(ACCOUNT_CURRENCY) +
                            ", risiko efektif " +
                            DoubleToString(efektifPips, 1) + " pips x " +
                            DoubleToString(pipValuePerLot, 2) +
                            "/lot) — modal kurang untuk lot minimum";
      return 0.0;
     }
   if(lot > specs.MaxLot)
      lot = specs.MaxLot;

   //--- STEP 71.4: status OK (lot sah untuk entry)
   g_lotStatusTerakhir = LOT_OK;
   g_lotAlasanTerakhir = "lot " + DoubleToString(lot, 2);
   return lot;
  }

#endif // LOT_CALCULATOR_MQH_673
//+------------------------------------------------------------------+
