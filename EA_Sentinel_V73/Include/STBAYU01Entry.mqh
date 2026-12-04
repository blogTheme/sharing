//+------------------------------------------------------------------+
//| STBAYU01Entry.mqh — STEP 67.5 + RUMUS STRATEGI v2 (STEP 70.12)    |
//| 1 FILE = 1 FUNGSI: cek sinyal entry + SKOR entry. TANPA lot,     |
//| TANPA buka posisi.                                               |
//| v2 (70.12) perubahan vs v1:                                      |
//|  - RSI ARAH: BUY bila RSI > 50 (tolak > 80 DAN bar balik turun),  |
//|    SELL bila RSI < 50 (tolak < 20 DAN bar balik naik). Kotak     |
//|    lama 50-70/30-49 (lubang 49-50) DIHAPUS.                      |
//|  - ADX 14 filter: < 20 = RANGING (skip entry trend), > 25 =      |
//|    trend penuh, 20-25 = boleh tapi skor minus. EMA tetap,        |
//|    tidak jalan sendiri tanpa ADX.                                |
//|  - Volume = SKOR, bukan penolak keras: 1.5x avg20 = 100,         |
//|    1.3-1.5x = 70, < 1.3x = 40 (tetap boleh entry bila EMA/RSI/   |
//|    ADX/struktur bagus). CATATAN: volume forex = TICK VOLUME,     |
//|    bukan volume lot asli — beda broker beda tick volume.         |
//|  - Spread RELATIF per pair: tolak bila spread > 2x rata-rata     |
//|    spread 20 BAR pair itu; batas atas 3 pips (maxSpreadPips      |
//|    config) tetap untuk EURUSD; XAUUSD/GBPJPY/crypto ikut rata    |
//|    pair itu (spread 5 pips tidak ditolak bila rata memang 5).    |
//|  - Cooldown fakeout: cfg.cooldownBars (= 3 bar v2) ATAU selesai  |
//|    lebih awal bila tutup bar sudah keluar level fakeout.         |
//|  - Skor entry (0-100) dikirim ke NEXT utk tampil (70.12).        |
//+------------------------------------------------------------------+
#ifndef STBAYU01_ENTRY_MQH
#define STBAYU01_ENTRY_MQH

#include <Strategies/StrategyConfig.mqh>
#include <Filter/TrapWick.mqh> // 71.7: SATU detektor trap wick
#include <SymbolResolver.mqh>
#include <RiskManager.mqh> // SLAwalPips (SL ATR per pair 70.12) utk RR

struct EntrySignal
  {
   bool isBuy;
   bool isSell;
   bool isJadi;
   string alasanBatal;
   double resistance;
   double support;
   double entryPrice;
  };

//--- STEP 70.12: SKOR ENTRY TERAKHIR (info tampil NEXT via heartbeat)
//--- diisi tiap evaluasi entry, menyimpan evaluasi terakhir
struct EntrySkorInfo
  {
   string base;
   double skor;      // 0-100
   double adx;       // ADX 14
   double rsi;       // RSI 14
   double volRatio;  // tick volume / avg20
   double volSkor;   // 100/70/40
   double spreadNow; // pips
   double spreadRata;// rata 20 bar (pips)
   string status;    // JADI / alasan tolak / FILTER
  };
EntrySkorInfo g_skorLast;
void SkorSet(const string base, const double skor, const double adx,
             const double rsi, const double volRatio, const double volSkor,
             const double spreadNow, const double spreadRata,
             const string status)
  {
   g_skorLast.base = base;
   g_skorLast.skor = skor;
   g_skorLast.adx = adx;
   g_skorLast.rsi = rsi;
   g_skorLast.volRatio = volRatio;
   g_skorLast.volSkor = volSkor;
   g_skorLast.spreadNow = spreadNow;
   g_skorLast.spreadRata = spreadRata;
   g_skorLast.status = status;
  }

//+------------------------------------------------------------------+
//| STEP 69.18: STATISTIK SPREAD Tester — hanya MENGHITUNG & MELAPOR, |
//| TIDAK mengubah rumus spread/threshold. Diisi tiap evaluasi Entry |
//| di Tester; dicetak 1 baris "SPREAD STAT" di akhir test (OnDeinit).|
//+------------------------------------------------------------------+
int g_spStatN = 0;
double g_spStatSum = 0.0;
double g_spStatMin = 0.0;
double g_spStatMax = 0.0;
int g_spStatLolos = 0;
int g_spStatTolak = 0;

void SPStatCatat(const double spreadPips, const double maxSpreadPips)
  {
   if(g_spStatN == 0)
     {
      g_spStatMin = spreadPips;
      g_spStatMax = spreadPips;
     }
   else
     {
      if(spreadPips < g_spStatMin)
         g_spStatMin = spreadPips;
      if(spreadPips > g_spStatMax)
         g_spStatMax = spreadPips;
     }
   g_spStatSum += spreadPips;
   g_spStatN++;
   if(spreadPips <= maxSpreadPips)
      g_spStatLolos++;
   else
      g_spStatTolak++;
  }

void SPStatCetak()
  {
   if(g_spStatN == 0)
      return;
   Print("SPREAD STAT: evaluasi=", g_spStatN,
         ", rata-rata=", DoubleToString(g_spStatSum / g_spStatN, 2), " pips",
         ", min=", DoubleToString(g_spStatMin, 2),
         ", max=", DoubleToString(g_spStatMax, 2),
         ", di bawah 3 pips: ", g_spStatLolos,
         ", di atas 3 pips: ", g_spStatTolak);
  }

//+------------------------------------------------------------------+
//| STEP 69.19: STATISTIK VOLUME Tester — hanya MENGHITUNG & MELAPOR. |
//+------------------------------------------------------------------+
int g_volStatN = 0;
double g_volStatSum = 0.0;
double g_volStatMin = 0.0;
double g_volStatMax = 0.0;
int g_volStatAtas15 = 0;
int g_volStatBawah15 = 0;
int g_volStatAtas12 = 0;
int g_volStatAtas10 = 0;

void VolStatCatat(const double ratio)
  {
   if(g_volStatN == 0)
     {
      g_volStatMin = ratio;
      g_volStatMax = ratio;
     }
   else
     {
      if(ratio < g_volStatMin)
         g_volStatMin = ratio;
      if(ratio > g_volStatMax)
         g_volStatMax = ratio;
     }
   g_volStatSum += ratio;
   g_volStatN++;
   if(ratio >= 1.5)
      g_volStatAtas15++;
   else
      g_volStatBawah15++;
   if(ratio >= 1.2)
      g_volStatAtas12++;
   if(ratio >= 1.0)
      g_volStatAtas10++;
  }

void VolStatCetak()
  {
   if(g_volStatN == 0)
      return;
   Print("VOL STAT: evaluasi=", g_volStatN,
         ", rata-rata=", DoubleToString(g_volStatSum / g_volStatN, 3),
         ", min=", DoubleToString(g_volStatMin, 3),
         ", max=", DoubleToString(g_volStatMax, 3),
         ", di atas 1.5: ", g_volStatAtas15,
         ", di bawah 1.5: ", g_volStatBawah15,
         ", di atas 1.2: ", g_volStatAtas12,
         ", di atas 1.0: ", g_volStatAtas10);
  }

//+------------------------------------------------------------------+
//| Cache handle indikator (MQL5: iMA/iRSI/iADX = handle + CopyBuffer)|
//+------------------------------------------------------------------+
#define E67_HANDLE_SLOTS 96
struct EntryHandleCache
  {
   string sym;
   ENUM_TIMEFRAMES tf;
   int hFast;
   int hSlow;
   int hRsi;
   int hAdx; // STEP 70.12: ADX 14
  };
EntryHandleCache g_e67Cache[E67_HANDLE_SLOTS];
int g_e67CacheN = 0;

void E67GetHandles(const string symbol, const ENUM_TIMEFRAMES tf,
                   const STBAYU01Config &cfg, int &hFast, int &hSlow,
                   int &hRsi, int &hAdx)
  {
   for(int i = 0; i < g_e67CacheN; i++)
      if(g_e67Cache[i].sym == symbol && g_e67Cache[i].tf == tf)
        {
         hFast = g_e67Cache[i].hFast;
         hSlow = g_e67Cache[i].hSlow;
         hRsi = g_e67Cache[i].hRsi;
         hAdx = g_e67Cache[i].hAdx;
         return;
        }
   hFast = iMA(symbol, tf, cfg.emaFast, 0, MODE_EMA, PRICE_CLOSE);
   hSlow = iMA(symbol, tf, cfg.emaSlow, 0, MODE_EMA, PRICE_CLOSE);
   hRsi = iRSI(symbol, tf, cfg.rsiPeriod, PRICE_CLOSE);
   hAdx = iADX(symbol, tf, 14); // STEP 70.12: ADX 14
   if(g_e67CacheN < E67_HANDLE_SLOTS)
     {
      g_e67Cache[g_e67CacheN].sym = symbol;
      g_e67Cache[g_e67CacheN].tf = tf;
      g_e67Cache[g_e67CacheN].hFast = hFast;
      g_e67Cache[g_e67CacheN].hSlow = hSlow;
      g_e67Cache[g_e67CacheN].hRsi = hRsi;
      g_e67Cache[g_e67CacheN].hAdx = hAdx;
      g_e67CacheN++;
     }
  }

//+------------------------------------------------------------------+
//| Nilai indikator shift 1 (bar yang baru tutup) via CopyBuffer     |
//+------------------------------------------------------------------+
double E67Value(const int handle)
  {
   double buf[1];
   if(handle == INVALID_HANDLE)
      return 0.0;
   if(CopyBuffer(handle, 0, 1, 1, buf) != 1)
      return 0.0;
   return buf[0];
  }

//+------------------------------------------------------------------+
//| Helper: buat signal BATAL                                        |
//+------------------------------------------------------------------+
EntrySignal EntryBatal(const double resistance, const double support, const string alasan)
  {
   EntrySignal s;
   s.isBuy = false;
   s.isSell = false;
   s.isJadi = false;
   s.alasanBatal = alasan;
   s.resistance = resistance;
   s.support = support;
   s.entryPrice = 0.0;
   return s;
  }

//+------------------------------------------------------------------+
//| SPREAD RELATIF (70.12): rata-rata spread 20 BAR (iSpread, poin   |
//| -> pips). Tolak bila spread sekarang > 2x rata pair itu. Batas   |
//| atas 3 pips (cfg.maxSpreadPips) TETAP untuk EURUSD saja; pair    |
//| lain ikut rata pair itu (XAUUSD spread 5 pips tidak ditolak      |
//| bila rata memang 5 pips).                                        |
//+------------------------------------------------------------------+
double SpreadRata20BarPips(const string symbol, const double pipSize)
  {
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(point <= 0.0 || pipSize <= 0.0)
      return 0.0;
   double sum = 0.0;
   int n = 0;
   for(int i = 2; i <= 21; i++) // 20 bar TUTUP (shift 2..21)
     {
      long sp = iSpread(symbol, PERIOD_CURRENT, i);
      if(sp < 0)
         continue;
      sum += (double)sp * point / pipSize; // poin -> pips
      n++;
     }
   return (n > 0) ? sum / n : 0.0;
  }

//+------------------------------------------------------------------+
//| STEP 70.13 (INFOSAYA): DETEKSI SPIKE TAJAM. Definisi spike:  |
//| 1) range bar M15 > 2x ATR14 (ATR dari broker); 2) gerak 1    |
//| menit > 30 pips forex / > 5.0 USD XAUUSD; 3) spread sekarang |
//| > 2x spread rata 20 bar DAN > 5 pips. PipSize dari STEP 70.1,|
//| spread rata dari STEP 70.12 (rumus TIDAK diubah, dipakai).   |
//| arahUsd: arah gerak vs USD (+1 = USD naik, -1 = USD turun,   |
//| 0 = bukan pair USD) - dari nama pair, bukan data eksternal.  |
//+------------------------------------------------------------------+
struct SpikeInfo
  {
   bool jadi;
   string ket;
   int arahUsd;
   double nilai; // pips
  };
struct SpAtrSlot
  {
   string sym;
   int h;
  };
SpAtrSlot g_spAtr[32];
int g_spAtrN = 0;

SpikeInfo SpikeCekPair(const string base, const string symbol)
  {
   SpikeInfo r;
   r.jadi = false;
   r.ket = "";
   r.arahUsd = 0;
   r.nilai = 0.0;
   double pip = GetPipSize(symbol);
   if(pip <= 0.0)
      return r;
   //--- 1) range bar M15 > 2x ATR14 (ATR M15 dari broker)
   double atrPips = 0.0;
   int h = INVALID_HANDLE;
   for(int i = 0; i < g_spAtrN; i++)
      if(g_spAtr[i].sym == symbol)
        {
         h = g_spAtr[i].h;
         break;
        }
   if(h == INVALID_HANDLE)
     {
      h = iATR(symbol, PERIOD_M15, 14);
      if(h != INVALID_HANDLE && g_spAtrN < 32)
        {
         g_spAtr[g_spAtrN].sym = symbol;
         g_spAtr[g_spAtrN].h = h;
         g_spAtrN++;
        }
     }
   double buf[1];
   if(h != INVALID_HANDLE && CopyBuffer(h, 0, 1, 1, buf) == 1)
      atrPips = buf[0] / pip;
   double hi1 = iHigh(symbol, PERIOD_M15, 1);
   double lo1 = iLow(symbol, PERIOD_M15, 1);
   double rangePips = (hi1 - lo1) / pip;
   if(atrPips > 0.0 && rangePips > 2.0 * atrPips)
     {
      r.jadi = true;
      r.ket = "RANGE_BAR_M15_" + DoubleToString(rangePips, 1) +
              "PIPS>2xATR14(" + DoubleToString(2.0 * atrPips, 1) + ")";
      r.nilai = rangePips;
     }
   //--- 2) gerak 1 menit: > 30 pips forex / > 5.0 USD XAUUSD
   double oM1 = iOpen(symbol, PERIOD_M1, 1);
   double cM1 = iClose(symbol, PERIOD_M1, 1);
   double gerakM1 = (oM1 > 0.0 && cM1 > 0.0)
                    ? MathAbs(cM1 - oM1) / pip : 0.0;
   //--- STEP 70.14: batas spike M1 PER KELAS (satu sumber di
   //--- StrategyConfig): forex 30 pips, metal 5.0 dolar, crypto &
   //--- stock 2x ATR M1. Nilai forex/metal TETAP sama dgn 70.13.
   double batasM1 = BatasSpikeM1Pips(base, pip, symbol);
   if(gerakM1 > batasM1)
     {
      r.jadi = true;
      r.ket = (StringLen(r.ket) > 0 ? r.ket + " + " : "") +
              "GERAK_M1_" + DoubleToString(gerakM1, 1) + "PIPS";
      r.nilai = MathMax(r.nilai, gerakM1);
     }
   //--- arah USD spike: dari gerak 1 menit (bila ada), bila tidak
   //--- dari arah bar M15
   double arahHarga = (gerakM1 > 0.0)
                      ? (cM1 - oM1)
                      : (iClose(symbol, PERIOD_CURRENT, 1) -
                         iOpen(symbol, PERIOD_CURRENT, 1));
   int lenB = StringLen(base);
   if(lenB >= 6 && arahHarga != 0.0)
     {
      if(StringSubstr(base, lenB - 3) == "USD")
         r.arahUsd = (arahHarga > 0.0) ? -1 : 1;
      else if(StringSubstr(base, 0, 3) == "USD")
         r.arahUsd = (arahHarga > 0.0) ? 1 : -1;
     }
   //--- 3) spread spike: > 2x rata 20 bar DAN > 5 pips
   double spNow = GetSpreadPips(symbol);
   double spRata = SpreadRata20BarPips(symbol, pip);
   if(spRata > 0.0 && spNow > 2.0 * spRata && spNow > 5.0)
     {
      r.jadi = true;
      r.ket = (StringLen(r.ket) > 0 ? r.ket + " + " : "") +
              "SPREAD_" + DoubleToString(spNow, 1) + "PIPS>2xRATA(" +
              DoubleToString(spRata, 1) + ")";
      r.nilai = MathMax(r.nilai, spNow);
     }
   return r;
  }

//--- skor tolak entry saat spike (tampil di NEXT, bukan karangan)
void SkorSpikeSet(const string base, const string ket)
  {
   SkorSet(base, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, "SPIKE:" + ket);
  }

//+------------------------------------------------------------------+
//| CheckSTBAYU01Entry v2 — urutan: cooldown -> spread relatif ->    |
//| EMA+ADX -> RSI arah -> volume SKOR -> pola candle -> RR.         |
//| lastFakeoutLevel/lastFakeoutTrapBuy: cooldown selesai lebih awal |
//| bila tutup bar sudah KELUAR level fakeout (70.12 poin 7).        |
//+------------------------------------------------------------------+
EntrySignal CheckSTBAYU01Entry(string base, ENUM_TIMEFRAMES tf, double resistance,
                               double support, datetime lastFakeoutBarTime,
                               double lastFakeoutLevel, bool lastFakeoutTrapBuy)
  {
   string symbol = ResolveSymbol(base);
   if(symbol == "")
      return EntryBatal(resistance, support, "PAIR_TIDAK_ADA");

   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   double pipSize = GetPipSize(symbol);

   //--- 0. SPREAD RELATIF (70.12): 2x rata 20 bar; batas 3 pips EURUSD
   double spreadPips = GetSpreadPips(symbol);
   double spreadRata = SpreadRata20BarPips(symbol, pipSize);
   double batasRelatif = 2.0 * spreadRata;
   bool spreadLolos = true;
   if(spreadRata > 0.0 && spreadPips > batasRelatif)
      spreadLolos = false;
   if(base == "EURUSD" && spreadPips > cfg.maxSpreadPips)
      spreadLolos = false; // batas atas 3 pips tetap untuk EURUSD
   if(spreadPips < 0.0)
      spreadLolos = false;
   SkorSet(base, 0.0, 0.0, 0.0, 0.0, 0.0, spreadPips, spreadRata,
           spreadLolos ? "FILTER:spread ok" : "FILTER:SPREAD relatif");
   SPStatCatat(spreadPips, cfg.maxSpreadPips);
   if(!spreadLolos)
      return EntryBatal(resistance, support,
                        "SPREAD_RELATIF_" + DoubleToString(spreadPips, 1) +
                        ">" + DoubleToString(batasRelatif, 1) + "PIPS");

   //--- 1. COOLDOWN FAKEOUT v2: 3 bar (cfg.cooldownBars) ATAU selesai
   //--- lebih awal bila tutup bar KELUAR level fakeout (BUY trap =
   //--- keluar = close di ATAS level; SELL trap = close di BAWAH level)
   if(lastFakeoutBarTime != 0)
     {
      long barSejak = (long)((TimeCurrent() - lastFakeoutBarTime) / PeriodSeconds(tf));
      double close0 = iClose(symbol, tf, 1);
      bool keluarLevel =
         (lastFakeoutTrapBuy && lastFakeoutLevel > 0.0 && close0 > lastFakeoutLevel) ||
         (!lastFakeoutTrapBuy && lastFakeoutLevel > 0.0 && close0 < lastFakeoutLevel);
      if(barSejak < cfg.cooldownBars && !keluarLevel)
         return EntryBatal(resistance, support,
                           "COOLDOWN_FAKEOUT_" + IntegerToString((int)cfg.cooldownBars) + "BAR");
     }

   //--- 2. EMA + ADX (bar 1 yang baru tutup)
   int hFast, hSlow, hRsi, hAdx;
   E67GetHandles(symbol, tf, cfg, hFast, hSlow, hRsi, hAdx);
   double emaFast = E67Value(hFast);
   double emaSlow = E67Value(hSlow);
   double adx = E67Value(hAdx);
   if(emaFast == 0.0 || emaSlow == 0.0 || adx == 0.0)
      return EntryBatal(resistance, support, "EMA_TIDAK_ADA");

   //--- 3. RSI (ada/tidak) dibaca lebih dulu utk skor ADX skip
   double rsi = E67Value(hRsi);
   if(rsi == 0.0)
      return EntryBatal(resistance, support, "RSI_TIDAK_ADA");

   //--- 4. ADX FILTER RANGING (70.12): < 20 = RANGING, skip entry
   //--- trend; > 25 = trend penuh; 20-25 = boleh, skor minus.
   //--- 70.23B: ambang ADX PER KELAS dari data (keputusan user):
   //--- CRYPTO median M15 lebih rendah dari FOREX (bedah Nov 2026:
   //--- BTCJPY median 13.1 vs XAUUSD 17.9). Ambang = median kelas +
   //--- 2.1 (selisih XAUUSD 20 - 17.9) = 15.2 -> 15 CRYPTO; kelas
   //--- lain tetap 20 (bukan p40 = 10, koreksi user: terlalu
   //--- longgar, XAUUSD ambang 20 = sekitar p55-60).
   int kelasAdx = KelasDariPair(PotongSuffixSimbol(symbol));
   double adxMin = (kelasAdx == KELAS_CRYPTO) ? 15.0 : 20.0;
   string adxKat = (adx >= 25.0) ? "TREND"
                 : (adx >= adxMin) ? "Lemah(" + DoubleToString(adxMin, 0) + "-25)"
                 : "RANGING";
   if(adx < adxMin)
     {
      SkorSet(base, 0.0, adx, rsi, 0.0, 0.0, spreadPips, spreadRata,
              "FILTER:ADX " + adxKat);
      return EntryBatal(resistance, support,
                        "RANGING_ADX_" + DoubleToString(adx, 1));
     }

   //--- 5. VOLUME SKOR (70.12): tick volume bar 1 vs avg20 bar
   //--- (shift 2..21). 1.5x = skor 100; 1.3-1.5x = 70; < 1.3x = 40.
   //--- CATATAN: volume forex = TICK VOLUME (bukan lot asli); beda
   //--- broker beda tick volume — makanya jadi skor, bukan penolak.
   long volNow = iVolume(symbol, tf, 1);
   double volAvg = 0.0;
   for(int i = 2; i <= cfg.volumeAvgPeriod + 1; i++)
      volAvg += (double)iVolume(symbol, tf, i);
   volAvg /= (double)cfg.volumeAvgPeriod;
   double volRatio = (volAvg > 0.0) ? (double)volNow / volAvg : 0.0;
   VolStatCatat(volRatio);
   double volSkor = (volRatio >= 1.5) ? 100.0 : (volRatio >= 1.3) ? 70.0 : 40.0;

   //--- SL ATR pair ini (70.12) utk cek RR (RR 1.5 tetap syarat entry,
   //--- BUKAN TP — TP tetap 0 Runner tanpa partial)
   double slPipsRR = SLAwalPips(base);
   if(slPipsRR <= 0.0)
      slPipsRR = cfg.slPips;

   //--- 6. CANDLE BAR 1 (bar yang baru tutup)
   double open1 = iOpen(symbol, tf, 1);
   double close1 = iClose(symbol, tf, 1);
   double high1 = iHigh(symbol, tf, 1);
   double low1 = iLow(symbol, tf, 1);

   double open2 = iOpen(symbol, tf, 2);
   double close2 = iClose(symbol, tf, 2);
   double body = MathAbs(close1 - open1);
   double upperWick = high1 - MathMax(open1, close1);
   double lowerWick = MathMin(open1, close1) - low1;

   //--- skor komponen (ADX 40 / RSI 30 / volume 30)
   double skorAdx = (adx >= 25.0) ? 40.0 : 25.0; // 20-25 = minus
   double skorVol = volSkor * 0.30; // 30/21/12
   double skorRsi = 0.0;

   if(emaFast > emaSlow)
     {
      //================= KANDIDAT BUY (trend naik) =================
      bool breakout = (close1 > resistance && body > upperWick);
      string ketTrapBuy71 = "";
      if(!breakout && TrapWickCek(true, high1, low1, close1, resistance,
                                 support, ketTrapBuy71))
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:BULL_TRAP");
         return EntryBatal(resistance, support, ketTrapBuy71);
        }
      bool bounce = false;
      if(!breakout)
        {
         bool nearSup = (low1 <= support + cfg.bufferPips * pipSize);
         bool engulf = (close1 > open1 && close1 > open2 && open1 < close2);
         bool hammer = (lowerWick > body * 2.0 && upperWick < body * 0.5 && close1 > open1);
         bounce = (nearSup && (engulf || hammer));
        }
      if(!breakout && !bounce)
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:pola");
         return EntryBatal(resistance, support, "TIDAK_ADA_POLA_BUY");
        }
      //--- RSI ARAH v2: BUY bila RSI > 50. Tolak HANYA bila RSI > 80
      //--- DAN tutup bar mulai balik turun (close < open). Kotak lama
      //--- (tolak > 70; lubang 49-50) DIHAPUS.
      if(rsi <= 50.0)
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:RSI arah");
         return EntryBatal(resistance, support, "RSI_ARAH_BUY_" + DoubleToString(rsi, 1));
        }
      bool balikTurun = (close1 < open1);
      if(rsi > 80.0 && balikTurun)
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:RSI overbought balik");
         return EntryBatal(resistance, support, "RSI_80_BALIK_TURUN");
        }
      skorRsi = 30.0 - MathMin(20.0, MathMax(0.0, rsi - 80.0) * 2.0);
      if(skorRsi < 10.0)
         skorRsi = 10.0;
      //--- RR 1.5 syarat entry (SL = SL ATR pair, bukan 60 mentah)
      if(resistance > 0.0 && resistance > close1)
        {
         double rr = ((resistance - close1) / pipSize) / slPipsRR;
         if(rr < cfg.rrMin)
           {
            SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                    spreadRata, "FILTER:RR");
            return EntryBatal(resistance, support,
                              "JARAK_SR_KURANG_" + DoubleToString(cfg.rrMin, 1) + "R");
           }
        }
      double skorTotal = skorAdx + skorRsi + skorVol;
      SkorSet(base, skorTotal, adx, rsi, volRatio, volSkor, spreadPips,
              spreadRata, "JADI BUY");
      EntrySignal ok;
      ok.isBuy = true;
      ok.isSell = false;
      ok.isJadi = true;
      ok.alasanBatal = "";
      ok.resistance = resistance;
      ok.support = support;
      ok.entryPrice = close1;
      return ok;
     }
   if(emaFast < emaSlow)
     {
      //================= KANDIDAT SELL (trend turun) ================
      bool breakout = (close1 < support && body > lowerWick);
      string ketTrapSell71 = "";
      if(!breakout && TrapWickCek(false, high1, low1, close1, resistance,
                                  support, ketTrapSell71))
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:BEAR_TRAP");
         return EntryBatal(resistance, support, ketTrapSell71);
        }
      bool rejection = false;
      if(!breakout)
        {
         bool nearRes = (high1 >= resistance - cfg.bufferPips * pipSize);
         bool engulf = (close1 < open1 && close1 < open2 && open1 > close2);
         bool star = (upperWick > body * 2.0 && lowerWick < body * 0.5 && close1 < open1);
         rejection = (nearRes && (engulf || star));
        }
      if(!breakout && !rejection)
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:pola");
         return EntryBatal(resistance, support, "TIDAK_ADA_POLA_SELL");
        }
      //--- RSI ARAH v2: SELL bila RSI < 50. Tolak HANYA bila RSI < 20
      //--- DAN tutup bar mulai balik naik (close > open).
      if(rsi >= 50.0)
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:RSI arah");
         return EntryBatal(resistance, support, "RSI_ARAH_SELL_" + DoubleToString(rsi, 1));
        }
      bool balikNaik = (close1 > open1);
      if(rsi < 20.0 && balikNaik)
        {
         SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                 spreadRata, "FILTER:RSI oversold balik");
         return EntryBatal(resistance, support, "RSI_20_BALIK_NAIK");
        }
      skorRsi = 30.0 - MathMin(20.0, MathMax(0.0, 20.0 - rsi) * 2.0);
      if(skorRsi < 10.0)
         skorRsi = 10.0;
      if(support > 0.0 && support < close1)
        {
         double rr = ((close1 - support) / pipSize) / slPipsRR;
         if(rr < cfg.rrMin)
           {
            SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips,
                    spreadRata, "FILTER:RR");
            return EntryBatal(resistance, support,
                              "JARAK_SR_KURANG_" + DoubleToString(cfg.rrMin, 1) + "R");
           }
        }
      double skorTotal = skorAdx + skorRsi + skorVol;
      SkorSet(base, skorTotal, adx, rsi, volRatio, volSkor, spreadPips,
              spreadRata, "JADI SELL");
      EntrySignal ok;
      ok.isBuy = false;
      ok.isSell = true;
      ok.isJadi = true;
      ok.alasanBatal = "";
      ok.resistance = resistance;
      ok.support = support;
      ok.entryPrice = close1;
      return ok;
     }
   //--- emaFast == emaSlow
   SkorSet(base, 0.0, adx, rsi, volRatio, volSkor, spreadPips, spreadRata,
           "FILTER:EMA flat");
   return EntryBatal(resistance, support, "EMA_FLAT_TIDAK_ADA_TREND");
  }

#endif // STBAYU01_ENTRY_MQH
//+------------------------------------------------------------------+
