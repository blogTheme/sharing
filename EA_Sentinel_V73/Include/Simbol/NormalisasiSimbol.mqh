//+------------------------------------------------------------------+
//| Simbol/NormalisasiSimbol.mqh — STEP 71.2 (1 FILE 1 FUNGSI)       |
//| SATU-SATUNYA pemotong suffix di seluruh sistem (D1 audit 71.1).  |
//| Aturan UMUM dari nama broker, BUKAN daftar suffix manual:        |
//|  - potong setelah TITIK atau PAGAR TERAKIRAN (.m .raw .pro .cent |
//|    .ecn .std .classic dan varian lain — semua sama).             |
//|  - tanpa titik/pagar = BUKAN error, nama broker dipakai apa      |
//|    adanya (return input).                                        |
//|  - bekerja 4 digit & 5 digit (suffix tidak lihat digit).         |
//| Pemakai lama (PotongSuffixSimbol di StrategyConfig, BasePairOf   |
//| di SymbolHelper) kini WRAPPER ke SimbolBersih — satu             |
//| implementasi, tidak berebut (D1). Fungsi deteksi suffix broker   |
//| dipindah VERBATIM dari SymbolHelper.mqh (13).                    |
//+------------------------------------------------------------------+
#ifndef SIMBOL_NORMALISASI_MQH
#define SIMBOL_NORMALISASI_MQH

//--- Suffix terdeteksi broker (disimpan; kirim heartbeat utk Next)
string g_symbolSuffixDetected = "";
bool g_symbolSuffixScanned = false;

//+------------------------------------------------------------------+
//| SimbolBersih — KANON D1: "EURUSD.m"->"EURUSD"; "XAUUSD#Z"->      |
//| "XAUUSD"; "BTCUSD.raw"->"BTCUSD"; "EURUSD"->"EURUSD" (tanpa      |
//| suffix OK, bukan error). Ambil sisi sebelum titik/pagar TERKANAN |
//| (pembanding terpisah supaya titik dalam nama terpotong benar).   |
//+------------------------------------------------------------------+
string SimbolBersih(const string sim)
  {
   int dDot = -1;
   int dPagar = -1;
   for(int d = StringLen(sim) - 1; d >= 0; d--)
     {
      ushort ch = StringGetCharacter(sim, d);
      if(ch == '.' && dDot < 0)
         dDot = d;
      if(ch == '#' && dPagar < 0)
         dPagar = d;
     }
   int dCut = (dDot > dPagar) ? dDot : dPagar; // terkanan
   if(dCut > 0)
      return StringSubstr(sim, 0, dCut);
   return sim; // tanpa suffix: nama broker apa adanya
  }

//--- SuffixOf: sisa setelah titik/pagar terkanan ("" bila tanpa)
string SuffixOf(const string sim)
  {
   int len = StringLen(sim);
   for(int d = len - 1; d >= 0; d--)
     {
      ushort ch = StringGetCharacter(sim, d);
      if(ch == '.' || ch == '#')
         return (d + 1 < len) ? StringSubstr(sim, d + 1) : "";
     }
   return "";
  }

//+------------------------------------------------------------------+
//| SuffixDetectBroker (pindah VERBATIM dari SymbolHelper.mqh):      |
//| scan daftar simbol broker (SymbolsTotal), cari simbol berawalan  |
//| base pair aktif lalu ambil suffix setelah base. Suffix mayoritas |
//| disimpan -> AutoFixSymbol + heartbeat. Broker ganti suffix ->    |
//| ikut otomatis (tanpa daftar manual).                             |
//+------------------------------------------------------------------+
bool SuffixDetectBroker(const string &bases[], string &outSuffix)
  {
   outSuffix = "";
   int counts[]; // paralel dgn suffixes
   string suffixes[];
   int total = SymbolsTotal(false);
   for(int i = 0; i < total; i++)
     {
      string name = SymbolName(i, false);
      int len = StringLen(name);
      for(int b = 0; b < ArraySize(bases); b++)
        {
         int blen = StringLen(bases[b]);
         if(blen == 0 || StringFind(name, bases[b]) != 0)
            continue;
         if(len <= blen)
            break; // simbol = base persis (tanpa suffix)
         string suffix = StringSubstr(name, blen);
         if(StringGetCharacter(suffix, 0) != '.')
            break; // bukan suffix (mis. EURUSDFIX) — jangan dihitung
         //--- hitung suffix ini
         int idx = -1;
         for(int k = 0; k < ArraySize(suffixes); k++)
            if(suffixes[k] == suffix) { idx = k; break; }
         if(idx < 0)
           {
            int n = ArraySize(suffixes);
            ArrayResize(suffixes, n + 1);
            ArrayResize(counts, n + 1);
            suffixes[n] = suffix;
            counts[n] = 0;
            idx = n;
           }
         counts[idx]++;
         break; // satu simbol cukup utk satu base
        }
     }
   int bestIdx = -1;
   int bestN = 0;
   for(int k = 0; k < ArraySize(suffixes); k++)
     {
      if(counts[k] > bestN)
        {
         bestN = counts[k];
         bestIdx = k;
        }
     }
   if(bestIdx >= 0)
     {
      outSuffix = suffixes[bestIdx];
      return true;
     }
   return false;
  }

//--- Jalankan deteksi sekali (dipanggil OnInit); simpan global
void InitSymbolSuffix(const string &bases[])
  {
   string s = "";
   if(SuffixDetectBroker(bases, s))
     {
      if(s != g_symbolSuffixDetected)
         Print("NormalisasiSimbol: suffix broker terdeteksi \"", s,
               "\" (", ArraySize(bases), " base di-scan)");
      g_symbolSuffixDetected = s;
     }
  else
     Print("NormalisasiSimbol: suffix broker tidak terdeteksi (broker tanpa suffix?)");
   g_symbolSuffixScanned = true;
  }

//+------------------------------------------------------------------+
//| WRAPPER kompatibilitas D1 — panggil KANON, tanpa logika sendiri. |
//+------------------------------------------------------------------+
string PotongSuffixSimbol(const string sim) { return SimbolBersih(sim); }
string BasePairOf(const string sim)         { return SimbolBersih(sim); }

#endif // SIMBOL_NORMALISASI_MQH
