//+------------------------------------------------------------------+
//| SymbolResolver.mqh — STEP 67.2                                   |
//| 1 FILE = 1 FUNGSI: resolve simbol broker + specs dari broker.    |
//| FLEKSIBEL BROKER + SUFFIX: suffix hasil DETEKSI dari             |
//| SymbolName/SymbolsTotal, TANPA daftar suffix manual di kode.     |
//| PipSize dari SYMBOL_DIGITS + SYMBOL_POINT (tanpa hardcode).      |
//+------------------------------------------------------------------+
#ifndef SYMBOL_RESOLVER_MQH_672
#define SYMBOL_RESOLVER_MQH_672

#include <Strategies/StrategyConfig.mqh>

//--- Specs simbol — SEMUA dari SymbolInfo, tanpa hardcode
struct SymbolSpecs
  {
   int               StopLevel;      // SYMBOL_TRADE_STOPS_LEVEL
   int               FreezeLevel;    // SYMBOL_TRADE_FREEZE_LEVEL
   double            MinLot;         // SYMBOL_VOLUME_MIN
   double            MaxLot;         // SYMBOL_VOLUME_MAX
   double            StepLot;        // SYMBOL_VOLUME_STEP
   double            Contract;       // SYMBOL_TRADE_CONTRACT_SIZE
   double            TickValue;      // SYMBOL_TRADE_TICK_VALUE
   double            TickSize;       // SYMBOL_TRADE_TICK_SIZE
   int               Digits;         // SYMBOL_DIGITS
   double            Point;          // SYMBOL_POINT
  };

//+------------------------------------------------------------------+
//| 1. ResolveSymbol — base dari pairsBase ("EURUSD","GBPUSD",...)   |
//| Exact match utama; kalau tidak ada, kandidat pertama yang        |
//| diawali base + sisa (suffix hasil deteksi) <= 10 karakter.       |
//| Tidak ketemu: log PAIR_TIDAK_ADA, return "" — TIDAK error,       |
//| TIDAK stop EA. Caller yang SKIP pair itu.                        |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 1b. AliasBase — STEP 70.2: tabel alias SATU SUMBER dgn NEXT      |
//| (symbol.config.ts ALIAS_BASE). Diterapkan pada BASE TANPA        |
//| suffix; varian dengan suffix manapun (.m/.c/.pro/...) otomatis   |
//| karena suffix dipotong dulu:                                     |
//|   GOLD   -> XAUUSD   |  GOLD.m / GOLD.c / GOLD.pro -> XAUUSD     |
//|   XAUUSD.c / XAUUSD.pro -> XAUUSD (identity)                     |
//|   SILVER -> XAGUSD   |  SILVER.m -> XAGUSD | XAGUSD.c -> XAGUSD |
//| Tidak ada alias lain di step ini (hanya emas + perak).           |
//| Deteksi suffix yang sudah ada TIDAK diubah — alias di atasnya.   |
//+------------------------------------------------------------------+
string AliasBase(string base)
  {
   if(base == "GOLD")
      return "XAUUSD";
   if(base == "SILVER")
      return "XAGUSD";
   return base;
  }

//--- FIX OP: alias BALIK (XAUUSD -> GOLD, XAGUSD -> SILVER). Dulu
//--- alias hanya satu arah: broker yang cuma punya "GOLD" membuat
//--- kandidat XAUUSD tidak pernah resolve -> emas tidak pernah entry.
string AliasBalik(const string base)
  {
   if(base == "XAUUSD")
      return "GOLD";
   if(base == "XAGUSD")
      return "SILVER";
   return "";
  }

string ResolveSymbol(string base)
  {
   if(StringLen(base) <= 0)
      return "";
   //--- STEP 70.2: potong suffix dulu, lalu terapkan tabel alias
   //--- STEP 70.18: potongan suffix SATU SUMBER (PotongSuffix-
   //--- Simbol) - '.m' Monex maupun '#' XM, tanpa suffix apa
   //--- adanya. Tabel alias 70.2 TIDAK diubah.
   base = AliasBase(PotongSuffixSimbol(base));
   string hasil = CariSimbolBroker(base);
   if(StringLen(hasil) == 0)
     {
      string balik = AliasBalik(base);
      if(StringLen(balik) > 0)
         hasil = CariSimbolBroker(balik);
     }
   if(StringLen(hasil) == 0)
      Print("PAIR_TIDAK_ADA: ", base);
   return hasil;
  }

//--- cari simbol broker utk nama base (TANPA alias) - logika lama
string CariSimbolBroker(string base)
  {
   int total = SymbolsTotal(false);
   //--- Pass 1: exact match. STEP 70.18: kalau simbol exact ADA
   //--- tapi broker DISABLE (mis. EURUSD trade_mode=0 di XM
   //--- Global), jangan langsung dipakai - ingat sebagai
   //--- fallback, lalu cari varian base+suffix yang AKTIF
   //--- (EURUSD#). EA tetap trade harga broker simbol sendiri.
   string exactSim = "";
   bool exactDisable = false;
   for(int i = 0; i < total; i++)
     {
      string s = SymbolName(i, false);
      if(s == base)
        {
         exactSim = s;
         exactDisable =
            ((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(s, SYMBOL_TRADE_MODE) ==
             SYMBOL_TRADE_MODE_DISABLED);
         break;
        }
     }
   if(StringLen(exactSim) > 0 && !exactDisable)
      return exactSim;
   //--- Pass 2: kandidat pertama = base + suffix hasil deteksi
   //--- (<=10). STEP 70.18: pilih yang BISA ditrade dulu; exact
   //--- disabled dipakai hanya bila tidak ada varian aktif.
   string pass2Sim = "";
   for(int i = 0; i < total; i++)
     {
      string s = SymbolName(i, false);
      if(StringFind(s, base) == 0)
        {
         int sisa = StringLen(s) - StringLen(base);
         if(sisa > 0 && sisa <= 10)
           {
            if(StringLen(pass2Sim) == 0)
               pass2Sim = s; // kandidat pertama (fallback)
            if((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(s, SYMBOL_TRADE_MODE) !=
               SYMBOL_TRADE_MODE_DISABLED)
               return s; // varian aktif dulu (70.18)
           }
        }
     }
   if(StringLen(exactSim) > 0)
      return exactSim; // tidak ada varian aktif - exact saja
   if(StringLen(pass2Sim) > 0)
      return pass2Sim; // exact tidak ada - varian pertama
   return "";
  }

//+------------------------------------------------------------------+
//| 2. GetPipSize — dari SYMBOL_DIGITS + SYMBOL_POINT                |
//| 3/5 digit: point*10; selain itu: point.                          |
//| EURUSD 5 digit -> 0.0001 | EURUSD 4 digit -> 0.0001              |
//| XAUUSD 2 digit -> 0.01   | XAUUSD 3 digit -> 0.01                |
//+------------------------------------------------------------------+
double GetPipSize(string symbol)
  {
   int    digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double point  = SymbolInfoDouble(symbol, SYMBOL_POINT);
   //--- STEP 69.17: digits 2/3/5 -> point*10
   //--- XAUUSD digits 2 -> pip 0.1 (SL 60 pips = $6.00, spread $0.20 = 2 pips)
   //--- JPY digits 3 tetap pip 0.01 | EURUSD digits 5 tetap 0.0001
   double pip = point;
   if(digits == 2 || digits == 3 || digits == 5)
      pip = point * 10.0;
   //--- STEP 70.23A audit (keputusan): CRYPTO SAJA pip dari HARGA,
   //--- bukan dari digits — SL 60 pips = 0.6% harga, bukan 60 point
   //--- mentah (BTCJPY 60 JPY = 0.00068% harga = SL kena 1 detik).
   //--- pip = max(point*10, harga*0.0001); harga dari SYMBOL_ASK
   //--- broker (fallback bid; tidak ada data -> aturan digits biasa,
   //--- jangan menebak). Kelas dari DATA BROKER (KelasDariPair),
   //--- bukan daftar nama: FOREX/METAL/ENERGI/INDEKS/STOCK/LAINNYA
   //--- tetap rumus digits.
   int kelasPip = KelasDariPair(PotongSuffixSimbol(symbol));
   if(kelasPip == KELAS_CRYPTO)
     {
      double hargaAsk = SymbolInfoDouble(symbol, SYMBOL_ASK);
      if(hargaAsk <= 0.0)
         hargaAsk = SymbolInfoDouble(symbol, SYMBOL_BID);
      if(hargaAsk > 0.0)
         pip = MathMax(pip, hargaAsk * 0.0001);
     }
   return pip;
  }

//+------------------------------------------------------------------+
//| 3. GetSpreadPips — spread REAL broker (Ask-Bid) / PipSize.       |
//| Perbandingan batas dilakukan CALLER dengan                       |
//| GetSTBAYU01Config().maxSpreadPips dari StrategyConfig.mqh        |
//| (satu sumber) — TIDAK ada angka spread di file ini.              |
//+------------------------------------------------------------------+
double GetSpreadPips(string symbol)
  {
   //--- STEP 70.23A: pastikan simbol terpilih (spread 0 palsu kalau
   //--- simbol tidak ada datanya di MarketWatch)
   if(!SymbolInfoInteger(symbol, SYMBOL_SELECT))
      SymbolSelect(symbol, true);
   double pip = GetPipSize(symbol);
   if(pip <= 0.0)
      return -1.0;
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   //--- STEP 70.23A: bid/ask <= 0 = quote belum sah (bukan spread 0)
   if(ask <= 0.0 || bid <= 0.0)
      return -1.0;
   return (ask - bid) / pip;
  }

//+------------------------------------------------------------------+
//| 4. GetSymbolSpecs — semua dari SymbolInfo, tanpa hardcode        |
//+------------------------------------------------------------------+
SymbolSpecs GetSymbolSpecs(string symbol)
  {
   SymbolSpecs sp;
   sp.StopLevel   = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   sp.FreezeLevel = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   sp.MinLot      = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   sp.MaxLot      = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   sp.StepLot     = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   sp.Contract    = SymbolInfoDouble(symbol, SYMBOL_TRADE_CONTRACT_SIZE);
   sp.TickValue   = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   sp.TickSize    = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   sp.Digits      = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   sp.Point       = SymbolInfoDouble(symbol, SYMBOL_POINT);
   return sp;
  }

//+------------------------------------------------------------------+
//| 5. IsPairAvailable — true bila base ada di broker ini            |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 7. PilihFillingMode — STEP 69.20: filling DARI BROKER, TANPA     |
//| hardcode IOC. Prioritas: FOK -> IOC -> RETURN (fallback RETURN   |
//| bila simbol tidak mendeklarasikan FOK/IOC).                      |
//+------------------------------------------------------------------+
ENUM_ORDER_TYPE_FILLING PilihFillingMode(string symbol)
  {
   long mode = SymbolInfoInteger(symbol, SYMBOL_FILLING_MODE);
   if((mode & SYMBOL_FILLING_FOK) != 0)
      return ORDER_FILLING_FOK;
   if((mode & SYMBOL_FILLING_IOC) != 0)
      return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
  }

//--- nama filling utk log (alasan asli, bukan karangan)
string FillingNama(ENUM_ORDER_TYPE_FILLING f)
  {
   if(f == ORDER_FILLING_FOK)
      return "FOK";
   if(f == ORDER_FILLING_IOC)
      return "IOC";
   if(f == ORDER_FILLING_RETURN)
      return "RETURN";
   return "UNKNOWN";
  }

bool IsPairAvailable(string base)
  {
   return (ResolveSymbol(base) != "");
  }

//+------------------------------------------------------------------+
//| 6. ScanPairKandidat — STEP 69.13: AUTO DISCOVERY semua pair      |
//| broker lewat SymbolsTotal(false) + SymbolName(i,false) — BUKAN   |
//| hanya 3 pair config. Saring simbol yang tidak bisa ditrade:      |
//|  - spread (Ask-Bid)/PipSize > cfg.maxSpreadPips -> tolak         |
//|  - SYMBOL_TRADE_TICK_VALUE <= 0 -> tolak                         |
//|  - tidak ada di Market Watch dan tidak bisa diaktifkan -> tolak  |
//| Suffix tetap hasil deteksi (base = potong sebelum titik akhir);  |
//| TIDAK ada suffix hardcode. Pair lain dengan base sama (suffix    |
//| ganda) hanya diambil yang pertama.                               |
//| out[]   : pair BASE tanpa suffix (kandidat, bukan goodPairs —    |
//|           goodPairs baru dihitung setelah Entry di EA).          |
//| scanned : jumlah simbol yang diperiksa.                          |
//+------------------------------------------------------------------+
void ScanPairKandidat(string &out[], int &n, int &scanned)
  {
   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   n = 0;
   scanned = 0;

   //--- STEP 69.15: MODE TESTER — JANGAN pakai SymbolsTotal (di tester
   //--- filter Market Watch/TickValue menghasilkan 0). Kandidat
   //--- langsung 1: simbol yang sedang di-test (XAUUSD.m -> XAUUSD).
   if((int)MQLInfoInteger(MQL_TESTER) != 0 ||
      (int)MQLInfoInteger(MQL_OPTIMIZATION) != 0)
     {
      if(ArraySize(out) < 1)
         return;
      string symT = _Symbol;
      if(StringLen(symT) == 0)
         return;
      scanned = 1;
      //--- base = potong suffix (sebelum titik terakhir, deteksi otomatis)
      //--- STEP 70.18: potongan suffix satu sumber ('.'/'#')
      string baseT = PotongSuffixSimbol(symT);
      //--- STEP 70.2: alias GOLD->XAUUSD / SILVER->XAGUSD (satu sumber)
      baseT = AliasBase(baseT);
      out[0] = baseT;
      n = 1;
      //--- STEP 70.8: tester multi pair - kandidat tester ditambah
      //--- pairsBase config (+ simbol test) supaya kunci per pair &
      //--- pagar per pair bisa diuji multi pair di tester. Tetap
      //--- TANPA scan SymbolsTotal (di tester hasilnya 0).
      for(int kT = 0; kT < ArraySize(cfg.pairsBase) && n < ArraySize(out); kT++)
        {
         string bK = cfg.pairsBase[kT];
         if(StringLen(bK) == 0)
            continue;
         bool adaK = false;
         for(int k2 = 0; k2 < n; k2++)
            if(out[k2] == bK)
              {
               adaK = true;
               break;
              }
         if(!adaK)
           {
            out[n] = bK;
            n++;
           }
        }
      return;
     }

   int maks = ArraySize(out);
   //--- maxPairsScan dari config: 0 = scan semua (tanpa batas jumlah)
   int cap = (cfg.maxPairsScan > 0) ? MathMin(cfg.maxPairsScan, maks) : maks;

   //--- daftar exclude dari config (CSV, kosong = tidak ada)
   string exs[64];
   int exN = 0;
   if(StringLen(cfg.pairsExclude) > 0)
     {
      string src = cfg.pairsExclude;
      int pos = 0;
      while(exN < 64 && pos <= StringLen(src))
        {
         int koma = StringFind(src, ",", pos);
         string satu = (koma < 0) ? StringSubstr(src, pos)
                                  : StringSubstr(src, pos, koma - pos);
         StringTrimLeft(satu);
         StringTrimRight(satu);
         if(StringLen(satu) > 0)
           {
            exs[exN] = satu;
            exN++;
           }
         if(koma < 0) break;
         pos = koma + 1;
        }
     }

   int total = SymbolsTotal(false);
   //--- STEP 70.19: SCAN DUA TAHAP. Urutan simbol broker bisa
   //--- memaksa satu kelas besar (contoh XM: 1370 saham) menelan
   //--- seluruh slot kandidat sebelum indeks/energi/crypto
   //--- tercapai. Tahap A = kelas BUKAN stock, tahap B = stock.
   //--- Kelas dari DATA BROKER (KelasDariPair 70.19, cache).
   for(int pass = 0; pass < 2 && n < cap; pass++)
   for(int i = 0; i < total && n < cap; i++)
     {
      string sym = SymbolName(i, false);
      if(StringLen(sym) == 0)
         continue;
      scanned++;

      //--- base = potong suffix - STEP 70.18 satu sumber
      //--- ('.m' Monex maupun '#' XM); tanpa suffix apa adanya
      string base = PotongSuffixSimbol(sym);
      //--- STEP 70.2: alias GOLD->XAUUSD / SILVER->XAGUSD (satu sumber)
      base = AliasBase(base);
      if(StringLen(base) < 3)
         continue;

      //--- STEP 70.19: pembagian dua tahap berdasar kelas data broker
      int kelasS = KelasDariPair(base);
      bool kelasStock = (kelasS == KELAS_STOCK);
      if(pass == 0 && kelasStock)
         continue; // tahap A: kelas kecil dulu
      if(pass == 1 && !kelasStock)
         continue; // tahap B: stock sesudahnya

      //--- dedup: base yang sama (suffix ganda) hanya pertama
      bool dup = false;
      for(int k = 0; k < n; k++)
        {
         if(out[k] == base)
           {
            dup = true;
            break;
           }
        }
      if(dup)
         continue;

      //--- exclude dari config (kosong = tidak ada yang dilarang)
      for(int k = 0; k < exN; k++)
        {
         if(base == exs[k])
           {
            dup = true;
            break;
           }
        }
      if(dup)
         continue;

      //--- harus ada di Market Watch & bisa diaktifkan
      if((int)SymbolInfoInteger(sym, SYMBOL_SELECT) == 0)
        {
         if(!SymbolSelect(sym, true))
            continue;
        }

      //--- TickValue wajib ada (simbol tidak bisa ditrade -> tolak)
      SymbolSpecs sp = GetSymbolSpecs(sym);
      if(sp.TickValue <= 0.0 || sp.TickSize <= 0.0 || sp.Point <= 0.0)
         continue;

      //--- spread > maxSpreadPips (config, 3 pips) -> tolak
      double spreadPips = GetSpreadPips(sym);
      if(spreadPips < 0.0 || spreadPips > cfg.maxSpreadPips)
         continue;

      out[n] = base;
      n++;
     }
  }

#endif // SYMBOL_RESOLVER_MQH_672
//+------------------------------------------------------------------+
