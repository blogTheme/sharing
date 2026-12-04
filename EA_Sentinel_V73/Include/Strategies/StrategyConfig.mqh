//+------------------------------------------------------------------+
//| StrategyConfig.mqh                                               |
//| SATU SUMBER MQL5 dari strategy.config.ts (NEXT) — STEP 67.1      |
//| 1 FILE = 1 FUNGSI: config saja. Tanpa logika lot/entry/exit.     |
//| Mirror 100% dari STRATEGY (src/lib/config/strategy.config.ts).   |
//+------------------------------------------------------------------+
#ifndef STRATEGY_CONFIG_MQH
#define STRATEGY_CONFIG_MQH

//--- STEP 71.2 (peta atomik 71.1 disetujui): simbol dipakai ulang
//--- dari file atomik (anti-duplikat D1) - SATU implementasi:
#include <Simbol/NormalisasiSimbol.mqh>
#include <Simbol/KlasifikasiSimbol.mqh>

//--- STEP 21.0: versi strategi SATU SUMBER (field heartbeat eaVersion
//--- diambil dari sini, bukan angka tulis di pengirim heartbeat)
const string STBAYU01_VERSION = "Guard-Safe v2.1";

//--- struct config STBAYU01 Guard-Safe v2.1 (mirror STRATEGY di TS)
struct STBAYU01Config
  {
   string            id;
   string            name;
   int               magic;
   bool              enabled;
   int               maxOpenTrades;
   double            slPips;
   double            riskPercent;
   double            dailyMaxLossPercent;   // STEP 69.11: INTERNAL (tutup darurat)
   double            dailyHardStopOuter;    // STEP 69.11: pagar LUAR (history)
   string            pairsMode;             // STEP 69.13: "AUTO" = EA scan semua pair broker
   string            pairsExclude;          // STEP 69.13: CSV pair yang dilarang (kosong = tidak ada)
   int               maxPairsScan;          // STEP 69.13: 0 = scan SEMUA pair broker
   double            takeProfitPips;
   double biayaTetapPips;  // TIDAK DIPAKAI 70.10 (nilai 0, mirror)
   double biayaMenginapPips;  // TIDAK DIPAKAI 70.10 (nilai 0, mirror)
   double biayaRabuPips;  // TIDAK DIPAKAI 70.10 (nilai 0, mirror)
   double            stepPips;
   double            bufferPips;
   double kunciBreakevenPips;                       // STEP 70.7B zona 15-20 pips untung (pakai 15)
   double            volumeMultiplier;
   int               volumeAvgPeriod;
   int               emaFast;
   int               emaSlow;
   int               rsiPeriod;
   double            rsiBuyMin;
   double            rsiBuyMax;
   double            rsiSellMin;
   double            rsiSellMax;
   double            rrMin;
   //--- STEP 71.6: Dual-Setup (Jalur A struktur / Jalur B pullback)
   int    srWindow;           // window S/R (50 bar)
   int    srShift;            // shift S/R (2 - bar yang tutup + 1)
   double adxPullbackMin;     // Jalur B hanya aktif ADX di atas ini (28)
   int    emaPullbackFast;    // EMA zona pullback (20)
   double emaSpreadAtrMin;    // EMA50/200 melebar sehat (x ATR14)
   int    atrPeriod;          // periode ATR (14)
   double rejectionWickRatio; // candle penolakan: wick >= body x ini
   //--- STEP 71.7: FILTER (BADAI EARLY RELEASE + NEWS MEDIUM + KORELASI)
   int badaiEarlyBarMin; // Early Release badai: minimal bar pasca spike (1)
   double spreadNormalKali; // Early Release: spread <= ini x rata20 (1.3)
   double rangeNormalAtr; // Early Release: range bar < ini x ATR14 (1.0)
   double newsMediumLotFaktor; // News MEDIUM: lot dipotong jadi ini (0.5)
   double corrBlokir; // korelasi Pearson > ini = blok (0.75)
   double corrModeratMin; // korelasi >= ini = moderat (0.40)
   double corrLotFaktor; // korelasi moderat: lot x ini (0.5, CORR_LOT_50)
   int corrBarsWindow; // window Pearson (bar, dalam rentang 20..50) (30)
   double skorTop4Ambang; // skor minimum Top-4 aktif utk entry (50.0)
   //--- STEP 71.9: SL RATCHET / SHADOW / TRAILING (SATU SUMBER)
   double kunciTahap2Pips; // kunci modal tahap 2: untung tutup bar >= ini (25.0)
   double tanggaPertamaPips; // tangga trailing pertama: untung >= ini (25.0)
   double slKoreksiToleransiPips; // toleransi SL tidak-wajar (10.0)
   double spikeSearahPips; // kunci spike searah: profit >= ini (40.0)
   int spikeSearahDetik; // kunci spike searah: maks detik sejak entry (300)
   //--- STEP 71.10: EKSEKUSI (SATU SUMBER - magic dari cfg.magic)
   int deviasiEntryPoin; // slippage maks order entry (poin broker) (10)
   int deviasiTutupPoin; // slippage maks order tutup (poin broker) (20)
   int faktaBlokThrottleDetik; // throttle log blok per pair+alasan (900)
   double            maxSpreadPips;
   int               cooldownBars;
   int               blackoutMinutes;
   string            pairsBase[3];      // DASAR SAJA, tanpa suffix (suffix = AUTO_FROM_BROKER)
   string            leverage;          // AUTO_FROM_BROKER (runtime: AccountInfoInteger ACCOUNT_LEVERAGE)
   string            minLot;            // AUTO_FROM_BROKER (runtime: SymbolInfoDouble SYMBOL_VOLUME_MIN)
   string            accountType;       // AUTO_STANDARD_CENT (runtime: TICK_VALUE + VOLUME_STEP)
   string            suffix;            // AUTO_FROM_BROKER (runtime: Symbol aktif + SymbolsTotal)
  };

//--- SATU fungsi config: return struct mirror dari strategy.config.ts
void GetSTBAYU01Config(STBAYU01Config &out)
  {
   out.id                   = "STBAYU01";
   out.name                 = "STBAYU01 " + STBAYU01_VERSION + " WAJIB";
   out.magic                = 1101;
   out.enabled              = true;
   out.maxOpenTrades        = 4;
   out.slPips               = 60;
   //--- STEP 69.11 ANTI BOCOR (mirror strategy.config.ts):
   //--- 4 x 0.65% = 2.6% internal; pagar luar 3.0% (buffer 0.4%)
   out.riskPercent          = 0.65;
   out.dailyMaxLossPercent  = 2.6;
   out.dailyHardStopOuter   = 3.0;
   out.takeProfitPips       = 0;
   out.biayaTetapPips = 0;
   //--- STEP 70.10: biaya tetap TIDAK DIPAKAI lagi (0) - Biaya
   //--- Asli broker dari RiskManager (70.3) satu-satunya sumber
   out.biayaMenginapPips = 0;
   out.biayaRabuPips = 0;
   out.stepPips             = 51;
   out.bufferPips           = 3;
   out.kunciBreakevenPips = 15;
   out.volumeMultiplier     = 1.5;
   out.volumeAvgPeriod      = 20;
   out.emaFast              = 50;
   out.emaSlow              = 200;
   out.rsiPeriod            = 14;
   out.rsiBuyMin            = 50;
   out.rsiBuyMax            = 70;
   out.rsiSellMin           = 30;
   out.rsiSellMax           = 49;
   out.rrMin                = 1.5;
   out.srWindow = 50;
   out.srShift = 2;
   out.adxPullbackMin = 28.0;
   out.emaPullbackFast = 20;
   out.emaSpreadAtrMin = 0.5;
   out.atrPeriod = 14;
   out.rejectionWickRatio = 1.0;
   //--- STEP 71.7: FILTER (SATU SUMBER - jangan salin angka ke file lain)
   out.badaiEarlyBarMin = 1;
   out.spreadNormalKali = 1.3;
   out.rangeNormalAtr = 1.0;
   out.newsMediumLotFaktor = 0.5;
   out.corrBlokir = 0.75;
   out.corrModeratMin = 0.40;
   out.corrLotFaktor = 0.5;
   out.corrBarsWindow = 30; // rentang sah 20..50 bar (71.7)
   out.skorTop4Ambang = 50.0; // STEP 71.8: satu sumber ambang skor Top-4
   //--- STEP 71.9: SL/Shadow/Trailing SATU SUMBER
   out.kunciTahap2Pips = 25.0;
   out.tanggaPertamaPips = 25.0;
   out.slKoreksiToleransiPips = 10.0;
   out.spikeSearahPips = 40.0;
   out.spikeSearahDetik = 300;
   //--- STEP 71.10: eksekusi SATU SUMBER
   out.deviasiEntryPoin = 10;
   out.deviasiTutupPoin = 20;
   out.faktaBlokThrottleDetik = 900;
   out.maxSpreadPips        = 3;
   out.cooldownBars = 3; // STEP 70.12: cooldown fakeout 3 bar (atau keluar level fakeout)
   out.blackoutMinutes      = 30;
   //--- STEP 69.13: pairsBase = CONTOH AWAL saja (kurs/label), BUKAN
   //--- batas trade. Pair trade = kandidat hasil scan broker (AUTO).
   out.pairsBase[0]         = "EURUSD";
   out.pairsBase[1]         = "GBPUSD";
   out.pairsBase[2]         = "XAUUSD";
   out.pairsMode            = "AUTO";   // EA tentukan sendiri pair bagus
   out.pairsExclude         = "";       // kosong = semua pair broker boleh di-scan
   out.maxPairsScan         = 0;        // 0 = scan semua pair broker
   out.leverage             = "AUTO_FROM_BROKER";
   out.minLot               = "AUTO_FROM_BROKER";
   out.accountType          = "AUTO_STANDARD_CENT";
   out.suffix               = "AUTO_FROM_BROKER";
  }


//+------------------------------------------------------------------+
//| STEP 70.14: MULTI ASET & MODE BEBAS (SATU SUMBER mode/kelas). |
//| Kelas aset dikenali dari nama pair broker (alias 70.2 sudah   |
//| GOLD->XAUUSD / SILVER->XAGUSD). Mode = bitmap kelas yang       |
//| dipilih user di Setting EA NEXT, diterima EA via command.      |
//+------------------------------------------------------------------+
//--- KELAS_* 1..64 pindah ke Simbol/KlasifikasiSimbol.mqh (71.2)
#define MODE_SEMUA_KELAS 127 // 70.19: 7 kelas (Forex+Metal+Crypto+Stock+Energi+Indeks+Lainnya)
#define MODE_SEMUA_TANPA_LAINNYA 63 // 6 kelas tanpa LAINNYA; 127 hanya kalau user centang LAINNYA sendiri
#define MODE_DEFAULT_LIVE 59 // 70.24 (keputusan user): 63 - CRYPTO(4). Edge CRYPTO negatif di backtest isolasi (BTCUSD PF 0.98 Jul-Okt, 0.33 Nov) - default OFF di LIVE, user bisa ON manual di NEXT. Tester tetap bisa 127 (riset CRYPTO jalan).
#define STBAYU01_AKUN_FILE "STBAYU01_AKUN.txt" // STEP 70.20: file state akun (broker/login/server) di MQL5/Files
//--- STEP 70.21: EXCLUDE PAIR - user exclude pair mana pun di kelas
//--- mana pun; disimpan sebagai BASE (tanpa suffix) supaya tetap
//--- jalan saat ganti akun/broker (memory wajib: potong akhiran
//--- apa pun, dedupe per base = 1 pair). Default kosong = semua
//--- pair di kelas aktif jalan; pair exclude tetap tampil di NEXT
//--- dengan status EXCLUDE, tidak di-trade, tidak dibuang.
#define STBAYU01_EXCLUDE_FILE "STBAYU01_EXCLUDE.txt"
#define STBAYU01_EXCLUDE_MAKS 128
string g_excludePair[STBAYU01_EXCLUDE_MAKS];
int g_excludeN = 0;

bool PairExclude(const string base)
  {
   for(int i = 0; i < g_excludeN; i++)
      if(g_excludePair[i] == base)
         return true;
   return false;
  }

//--- daftar dipisah koma; tiap item dipotong suffixnya (satu sumber)
void ExcludeAturUlang(const string daftar)
  {
   g_excludeN = 0;
   int mulai = 0;
   int len = StringLen(daftar);
   for(int i = 0; i <= len; i++)
     {
      if(i == len || StringGetCharacter(daftar, i) == ',')
        {
         string item = StringSubstr(daftar, mulai, i - mulai);
         StringTrimLeft(item);
         StringTrimRight(item);
         //--- STEP 70.23A: bersihkan sisa backslash/quote/CR/LF — sisa
         //--- era command rusak membuat JSON heartbeat tidak valid
         StringReplace(item, "\\", "");
         StringReplace(item, "\"", "");
         StringReplace(item, "\r", "");
         StringReplace(item, "\n", "");
         StringTrimLeft(item);
         StringTrimRight(item);
         if(StringLen(item) > 0 && g_excludeN < STBAYU01_EXCLUDE_MAKS)
           {
            string baseEx = PotongSuffixSimbol(item);
            //--- cek duplikat per base: EURUSD, EURUSD, EURUSD = 1 slot
            bool sudahAda = false;
            for(int d = 0; d < g_excludeN; d++)
               if(g_excludePair[d] == baseEx)
                 {
                  sudahAda = true;
                  break;
                 }
            if(!sudahAda)
               g_excludePair[g_excludeN++] = baseEx;
           }
         mulai = i + 1;
        }
     }
  }

void ExcludeSimpanFile()
  {
   //--- STEP 70.24 (temuan backtest isolasi EURUSD excluded): file di
   //--- MQL5/Files terminal TIDAK terlihat oleh agent tester (sandbox
   //--- beda) - exclude diam-diam tidak jalan di backtest (EURUSD
   //--- excluded tetap 17 trade). FILE_COMMON = folder Common yang
   //--- SHARED live + tester - satu file untuk keduanya.
   int h = FileOpen(STBAYU01_EXCLUDE_FILE, FILE_TXT | FILE_WRITE | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   for(int i2 = 0; i2 < g_excludeN; i2++)
      FileWrite(h, g_excludePair[i2]);
   FileClose(h);
  }

bool ExcludeBacaFile()
  {
   g_excludeN = 0;
   if(!FileIsExist(STBAYU01_EXCLUDE_FILE, FILE_COMMON))
      return false;
   int h = FileOpen(STBAYU01_EXCLUDE_FILE, FILE_TXT | FILE_READ | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return false;
   while(!FileIsEnding(h) && g_excludeN < STBAYU01_EXCLUDE_MAKS)
     {
      string b = FileReadString(h);
      StringTrimLeft(b);
      StringTrimRight(b);
      if(StringLen(b) == 0)
         continue;
      //--- STEP 70.24: format file 2 macam — EA simpan 1 base per
      //--- baris, NEXT simpan dipisah koma (satu baris). Baca DUA-DUA:
      //--- pecah koma per baris juga.
      int mulai = 0;
      int len = StringLen(b);
      for(int k = 0; k <= len; k++)
        {
         if(k == len || StringGetCharacter(b, k) == ',')
           {
            string item = StringSubstr(b, mulai, k - mulai);
            StringTrimLeft(item);
            StringTrimRight(item);
            mulai = k + 1;
            if(StringLen(item) > 0 && g_excludeN < STBAYU01_EXCLUDE_MAKS)
               g_excludePair[g_excludeN++] = PotongSuffixSimbol(item);
           }
        }
     }
   FileClose(h);
   return (g_excludeN > 0);
  }

//--- STEP 70.21: PAIRSUPPORT - pair yang rumusnya SUDAH ketemu yang
//--- pas, dengan parameter sendiri per pair (SL clamp, band ATR,
//--- lot kali). BUKAN daftar nama tetap: bisa nambah dari NEXT.
//--- LAINNYA = penampungan sementara (default OFF); pair di LAINNYA
//--- yang rumusnya pas pindah ke sini dengan parameter terbukti.
#define STBAYU01_PAIRSUPPORT_FILE "STBAYU01_PAIRSUPPORT.txt"
#define STBAYU01_PAIRSUPPORT_MAKS 32
struct PairSupportParam
  {
   string base;
   int    slMinPips;
   int    slMaksPips;
   int    atrMinPips;
   int    atrMaksPips;
   double lotKali;
  };
PairSupportParam g_pairSupport[STBAYU01_PAIRSUPPORT_MAKS];
int g_pairSupportN = 0;

int PairSupportIdx(const string base)
  {
   for(int i = 0; i < g_pairSupportN; i++)
      if(g_pairSupport[i].base == base)
         return i;
   return -1;
  }

bool PairSupportCari(const string base, PairSupportParam &out)
  {
   int i = PairSupportIdx(base);
   if(i < 0)
      return false;
   out = g_pairSupport[i];
   return true;
  }

//--- tambah/ubah parameter pair; base dipotong suffixnya (satu sumber)
bool PairSupportTambah(const string baseRaw, int slMn, int slMx, int atrMn, int atrMx, double lotK)
  {
   string base = PotongSuffixSimbol(baseRaw);
   if(StringLen(base) < 3)
      return false;
   int i = PairSupportIdx(base);
   if(i < 0)
     {
      if(g_pairSupportN >= STBAYU01_PAIRSUPPORT_MAKS)
         return false;
      i = g_pairSupportN++;
     }
   g_pairSupport[i].base = base;
   g_pairSupport[i].slMinPips = slMn;
   g_pairSupport[i].slMaksPips = slMx;
   g_pairSupport[i].atrMinPips = atrMn;
   g_pairSupport[i].atrMaksPips = atrMx;
   g_pairSupport[i].lotKali = (lotK > 0.0) ? lotK : 1.0;
   return true;
  }

void PairSupportSimpanFile()
  {
   //--- STEP 70.24: sama dgn exclude — FILE_COMMON agar konsisten
   //--- live & tester (agent tester tidak melihat MQL5/Files terminal)
   int h = FileOpen(STBAYU01_PAIRSUPPORT_FILE, FILE_TXT | FILE_WRITE | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   for(int i2 = 0; i2 < g_pairSupportN; i2++)
      FileWrite(h, g_pairSupport[i2].base + "|" +
                   IntegerToString(g_pairSupport[i2].slMinPips) + "|" +
                   IntegerToString(g_pairSupport[i2].slMaksPips) + "|" +
                   IntegerToString(g_pairSupport[i2].atrMinPips) + "|" +
                   IntegerToString(g_pairSupport[i2].atrMaksPips) + "|" +
                   DoubleToString(g_pairSupport[i2].lotKali, 2));
   FileClose(h);
  }

bool PairSupportMuatFile()
  {
   g_pairSupportN = 0;
   if(!FileIsExist(STBAYU01_PAIRSUPPORT_FILE, FILE_COMMON))
      return false;
   int h = FileOpen(STBAYU01_PAIRSUPPORT_FILE, FILE_TXT | FILE_READ | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return false;
   while(!FileIsEnding(h) && g_pairSupportN < STBAYU01_PAIRSUPPORT_MAKS)
     {
      string b = FileReadString(h);
      if(StringLen(b) == 0)
         continue;
      //--- potong 6 bagian dgn pemisah |
      string p21[6];
      int n21 = 0, mul21 = 0;
      for(int c21 = 0; c21 <= StringLen(b); c21++)
        {
         if(c21 == StringLen(b) || StringGetCharacter(b, c21) == '|')
           {
            if(n21 < 6)
               p21[n21] = StringSubstr(b, mul21, c21 - mul21);
            n21++;
            mul21 = c21 + 1;
           }
        }
      if(n21 >= 6)
         PairSupportTambah(p21[0], (int)StringToInteger(p21[1]),
                           (int)StringToInteger(p21[2]),
                           (int)StringToInteger(p21[3]),
                           (int)StringToInteger(p21[4]),
                           StringToDouble(p21[5]));
     }
   FileClose(h);
   return (g_pairSupportN > 0);
  }

//--- override clamp SL & band ATR utk pair PAIRSUPPORT (di atas
//--- rumus kelas; rumus kelas tidak diubah - hanya pair di daftar
//--- ini yang memakai parameter sendiri)
void PairSupportClampSL(const string base, const int kelas, double &mn, double &mx)
  {
   PairSupportParam ps21;
   if(!PairSupportCari(base, ps21))
      return;
   mn = ps21.slMinPips;
   mx = ps21.slMaksPips;
  }

void PairSupportBandATR(const string base, const int kelas, double &mn, double &mx)
  {
   PairSupportParam ps21;
   if(!PairSupportCari(base, ps21))
      return;
   mn = ps21.atrMinPips;
   mx = ps21.atrMaksPips;
  }

int g_modeKelas = MODE_DEFAULT_LIVE; // 70.24: 59 - CRYPTO default OFF di live (edge belum terbukti), user bisa ON via NEXT

bool ModeKelasAktif(const int kelas)
  {
   return (g_modeKelas & kelas) != 0;
  }

string ModeKelasNama(const int mode)
  {
   if(mode == MODE_SEMUA_KELAS)
      return "SEMUA"; // 70.19: 7 kelas (127)
   if(mode == MODE_SEMUA_TANPA_LAINNYA)
      return "SEMUA (tanpa LAINNYA)"; // MEMORY WAJIB: default 63
   if(mode == 31)
      return "SEMUA LAMA (5 kelas)"; // 70.19: mode lama tetap jalan
   if(mode == KELAS_FOREX)
      return "FOREX SAJA";
   if(mode == KELAS_METAL)
      return "METAL SAJA";
   if(mode == KELAS_CRYPTO)
      return "CRYPTO SAJA";
   if(mode == KELAS_STOCK)
      return "STOCK SAJA";
   if(mode == KELAS_ENERGI)
      return "ENERGI SAJA";
   if(mode == KELAS_INDEKS)
      return "INDEKS SAJA";
   if(mode == KELAS_LAINNYA)
      return "LAINNYA SAJA";
   return "KOMBINASI (0x" + IntegerToString(mode, 16) + ")";
  }

void SetModeKelas(const int mode, const bool dariNext)
  {
   int lama = g_modeKelas;
   g_modeKelas = mode;
   if(mode != lama)
      Print("MODE_KELAS baru: ", ModeKelasNama(mode), " (0x",
            IntegerToString(mode, 16), ")",
            (dariNext ? " - dari Setting EA NEXT (70.14)" : " - default"),
            ", kandidat lama dibuang, scan ulang bar berikutnya");
  }

//--- STEP 71.2 D1: POTONG SUFFIX = SATU SUMBER di
//--- Simbol/NormalisasiSimbol.mqh (KANON SimbolBersih, separator
//--- terkanan '.' atau '#', tanpa suffix = nama apa adanya).
//--- PotongSuffixSimbol di sini kini WRAPPER ke sana, tanpa
//--- logika sendiri. KursKenal/CryptoKenal/KelasDariBrokerData/
//--- KelasDariNama dipindah verbatim ke
//--- Simbol/KlasifikasiSimbol.mqh (71.2).
//--- KelasDariPair: cari simbol broker utk base (suffix 70.18
//--- dipotong), klasifikasi universal + CACHE (hitung 1x per base)
//--- STEP 70.20: cache kelas dipindah dari static lokal ke global
//--- file ini (satu sumber sama, perilaku sama) supaya bisa di-reset
//--- saat akun berganti (AKUN_BERUBAH) tanpa ubah rumus klasifikasi
string klsCacheBase20[512];
int klsCacheKelas20[512];
int klsCacheN20 = 0;
void KelasCacheReset()
  {
   klsCacheN20 = 0;
  }

int KelasDariPair(const string base)
  {
   for(int i = 0; i < klsCacheN20; i++)
      if(klsCacheBase20[i] == base)
         return klsCacheKelas20[i];
   int k = 0;
   int tot = SymbolsTotal(false);
   string sim = "";
   for(int i2 = 0; i2 < tot; i2++)
     {
      string s = SymbolName(i2, false);
      if(PotongSuffixSimbol(s) != base)
         continue;
      //--- prefer simbol aktif (70.18: exact bisa disable broker)
      if((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(s, SYMBOL_TRADE_MODE) !=
         SYMBOL_TRADE_MODE_DISABLED)
        {
         sim = s;
         break;
        }
      if(StringLen(sim) == 0)
         sim = s; // fallback simbol pertama
     }
   if(StringLen(sim) > 0)
      k = KelasDariBrokerData(base, sim);
   if(k == 0)
      k = KelasDariNama(base);
   if(k == 0)
      k = KELAS_LAINNYA; // poin 9: jangan buang - LAINNYA
   if(klsCacheN20 < 512)
     {
      klsCacheBase20[klsCacheN20] = base;
      klsCacheKelas20[klsCacheN20] = k;
      klsCacheN20++;
     }
   return k;
  }

//--- CLAMP SL ATR PER KELAS (70.14 poin 3, di atas SL ATR 70.12:
//--- 1.5 x ATR14 tetap, hanya batas clamp yang per kelas)
string KelasNama(const int kelas)
  {
   if(kelas == KELAS_FOREX)
      return "FOREX";
   if(kelas == KELAS_METAL)
      return "METAL";
   if(kelas == KELAS_CRYPTO)
      return "CRYPTO";
   if(kelas == KELAS_STOCK)
      return "STOCK";
   if(kelas == KELAS_ENERGI)
      return "ENERGI";
   if(kelas == KELAS_INDEKS)
      return "INDEKS";
   if(kelas == KELAS_LAINNYA)
      return "LAINNYA";
   return "TIDAK_DIKENAL";
  }

//--- index utk count heartbeat: 0 forex, 1 metal, 2 crypto, 3 stock
int KelasKeIdx(const int kelas)
  {
   if(kelas == KELAS_FOREX)
      return 0;
   if(kelas == KELAS_METAL)
      return 1;
   if(kelas == KELAS_CRYPTO)
      return 2;
   if(kelas == KELAS_STOCK)
      return 3;
   if(kelas == KELAS_ENERGI)
      return 4; // STEP 70.16: energi
   if(kelas == KELAS_INDEKS)
      return 5; // STEP 70.19: indeks
   if(kelas == KELAS_LAINNYA)
      return 6; // STEP 70.19: lainnya
   return -1;
  }

double SLClampMinPips(const int kelas)
  {
   if(kelas == KELAS_CRYPTO)
      return 50.0;
   if(kelas == KELAS_ENERGI)
      return 50.0; // 70.16: minyak volatil - clamp bawah 50 pips
   return 30.0; // forex, metal, stock
  }

double SLClampMaksPips(const int kelas)
  {
   if(kelas == KELAS_CRYPTO)
      return 200.0;
   if(kelas == KELAS_STOCK)
      return 100.0;
   if(kelas == KELAS_ENERGI)
      return 150.0; // 70.16: minyak volatil - clamp atas 150 pips
   if(kelas == KELAS_METAL)
      return 120.0; // 1 pip = 0.1 -> 120 pips = 12.0 dolar
   if(kelas == KELAS_INDEKS)
      return 300.0; // 70.19: indeks bergerak lebar (pip = point)
   if(kelas == KELAS_LAINNYA)
      return 200.0; // 70.19: lainnya (pip broker)
   return 80.0; // forex
  }

//--- band ATR normal utk skor volatilitas (70.14 poin 4, pips,
//--- ATR 14 bar chart TF dari broker; di luar band = skor 0)
double ATRSkorMinPips(const int kelas)
  {
   if(kelas == KELAS_CRYPTO)
      return 100.0;
   if(kelas == KELAS_METAL)
      return 20.0;
   if(kelas == KELAS_ENERGI)
      return 20.0; // 70.16: band ATR skor energi
   if(kelas == KELAS_STOCK)
      return 10.0;
   if(kelas == KELAS_INDEKS)
      return 10.0; // 70.19: band ATR skor indeks
   if(kelas == KELAS_LAINNYA)
      return 5.0; // 70.19: band ATR skor lainnya
   return 5.0; // forex
  }

double ATRSkorMaksPips(const int kelas)
  {
   if(kelas == KELAS_CRYPTO)
      return 5000.0;
   if(kelas == KELAS_METAL)
      return 400.0;
   if(kelas == KELAS_ENERGI)
      return 500.0; // 70.16: band ATR skor energi
   if(kelas == KELAS_STOCK)
      return 200.0;
   if(kelas == KELAS_INDEKS)
      return 400.0; // 70.19: band ATR skor indeks
   if(kelas == KELAS_LAINNYA)
      return 500.0; // 70.19: band ATR skor lainnya
   return 80.0; // forex
  }

//--- STEP 70.24 (keputusan user): TRADE MODE dari DATA broker - BUKAN
//--- daftar nama pair. Kalau besok broker ganti BTCUSD jadi CLOSEONLY,
//--- EA langsung tahu dari data ini. Nilai: 0=DISABLED, 1=LONGONLY,
//--- 2=SHORTONLY, 3=CLOSEONLY, 4=FULL.
int TradeModePair(const string symbol)
  {
   if(StringLen(symbol) == 0)
      return 0;
   return (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_MODE);
  }

//--- STEP 70.24 (keputusan user): HOT RELOAD exclude via file VERSI.
//--- Dulu exclude hanya dibaca saat start + saat NEXT kirim command —
//--- kalau command tidak sampai (EA offline), exclude baru tidak jalan
//--- sampai restart. Sekarang: file VERSI = 1 angka di FILE_COMMON;
//--- EA cek tiap bar (murah, 1 FileRead angka). Versi beda = baca full
//--- daftar SEKALI. Versi sama = tidak baca apa-apa (nol biaya).
//--- CATATAN JSON (user): builder JSON di EA jangan copy-paste per
//--- blok lagi — bikin 1 fungsi builder, biar tidak kena bug koma
//--- tiap tambah field (3x bug koma/quote sudah diperbaiki).
string g_excludeVerFile = "STBAYU01_EXCLUDE_VER.txt";
int g_excludeVersiTerakhir = -1; // -1 = belum pernah baca (start)
bool ExcludeVersiCek()
  {
   if(!FileIsExist(g_excludeVerFile, FILE_COMMON))
      return false; // file versi belum ada = tidak ada update
   int h = FileOpen(g_excludeVerFile, FILE_READ | FILE_COMMON | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return false;
   string sv = FileReadString(h);
   StringTrimLeft(sv);
   int v = (int)StringToInteger(sv);
   FileClose(h);
   if(v <= 0)
      return false;
   if(v == g_excludeVersiTerakhir)
      return false; // versi sama = tidak ada yang baru
   //--- versi BEDA = baca full daftar SEKALI
   int versiLama = g_excludeVersiTerakhir;
   g_excludeVersiTerakhir = v;
   if(ExcludeBacaFile())
      Print("EXCLUDE_MUAT_VERSI: ", IntegerToString(g_excludeN),
            " pair di-exclude user, versi ", IntegerToString(v),
            (versiLama < 0 ? " (start)" : " (BERUBAH dari versi " +
             IntegerToString(versiLama) + " — hot reload tanpa restart)"),
            " (70.24)");
   return true;
  }

//--- nama status utk log/heartbeat/audit - jujur, jangan disembunyikan
string TradeModeNama(const int tm)
  {
   if(tm == SYMBOL_TRADE_MODE_DISABLED)
      return "DISABLED - tidak bisa trade";
   if(tm == SYMBOL_TRADE_MODE_CLOSEONLY)
      return "CLOSEONLY - hanya tutup, tidak bisa buka baru";
   if(tm == SYMBOL_TRADE_MODE_LONGONLY)
      return "LONGONLY - hanya BUY";
   if(tm == SYMBOL_TRADE_MODE_SHORTONLY)
      return "SHORTONLY - hanya SELL";
   return "FULL";
  }

//--- batas spike M1 per kelas (70.13 poin 7 + 70.14): forex 30 pips,
//--- metal 5.0 dolar (5.0/pip pips), crypto & stock 2x ATR M1.
double BatasSpikeM1Pips(const string base, const double pip,
                        const string symbol)
  {
   int kelas = KelasDariPair(base);
   if(kelas == KELAS_METAL)
      return 5.0 / pip; // 5.0 dolar
   if(kelas == KELAS_CRYPTO || kelas == KELAS_STOCK ||
      kelas == KELAS_ENERGI || kelas == KELAS_INDEKS ||
      kelas == KELAS_LAINNYA)
     {
      //--- 2x ATR M1 (70.16: energi juga; ATR dari broker, cache handle)
      static string cSym[16];
      static int cH[16];
      static int cN = 0;
      int h = INVALID_HANDLE;
      for(int i = 0; i < cN; i++)
         if(cSym[i] == symbol)
           {
            h = cH[i];
            break;
           }
      if(h == INVALID_HANDLE)
        {
         h = iATR(symbol, PERIOD_M1, 14);
         if(h == INVALID_HANDLE)
            return 0.0; // ATR M1 belum siap -> spike M1 tidak dipicu
         if(cN < 16)
           {
            cSym[cN] = symbol;
            cH[cN] = h;
            cN++;
           }
       }
      double buf1[1];
      if(CopyBuffer(h, 0, 1, 1, buf1) != 1 || pip <= 0.0)
         return 0.0;
      return 2.0 * buf1[0] / pip;
     }
   return 30.0; // forex: 30 pips (rumus 70.13 tetap)
  }

#endif // STRATEGY_CONFIG_MQH
//+------------------------------------------------------------------+
