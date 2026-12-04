//+------------------------------------------------------------------+
//| Simbol/SemestaSimbol.mqh — STEP 71.2 (1 FILE 1 FUNGSI)           |
//| SATU-SATUNYA pembangun SEMESTA pair: daftar dari DATA BROKER     |
//| (SymbolsTotal), lalu FILTER STATUS — bukan daftar pair manual:   |
//|   EXCLUDE (dari user) -> KELAS_OFF (mode kelas) -> TRADE_MODE    |
//|   non-FULL -> FENCE per pair -> POSISI sudah ada -> COOLDOWN.    |
//| TIDAK menghitung skor (skor = modul SkorPair, file lain) dan     |
//| TIDAK menghitung lot.                                            |
//| Filter dinamis (fence/posisi/cooldown) milik runtime pemanggil:  |
//| dikirim lewat pointer fungsi (NULL = filter itu dilewati, jujur  |
//| di hasil). Dedupe per base: simbol NON-DISABLED dipilih lebih    |
//| dulu (70.18).                                                    |
//+------------------------------------------------------------------+
#ifndef SIMBOL_SEMESTA_MQH
#define SIMBOL_SEMESTA_MQH

#include <Strategies/StrategyConfig.mqh>
//  ^ SATU SUMBER: PairExclude + TradeModePair + ModeKelasAktif +
//    KelasDariPair (cache) — dipakai ulang, TIDAK ditulis ulang.

#define SEMESTA_OK            0
#define SEMESTA_EXCLUDE       1
#define SEMESTA_KELAS_OFF     2
#define SEMESTA_TM_BUKAN_FULL 3
#define SEMESTA_FENCE         4
#define SEMESTA_POSISI_ADA    5
#define SEMESTA_COOLDOWN      6

struct SemesterItem
  {
   string base;    // EURUSD (suffix sudah bersih)
   string simbol;  // nama broker (EURUSD.m)
   int kelas;      // KELAS_*
   int tm;         // SYMBOL_TRADE_MODE
   int status;     // SEMESTA_*
  };

struct SemesterHasil
  {
   SemesterItem item[1024];
   int jumlah;             // base unik masuk semesta
   int jumlahSimbolBroker; // SymbolsTotal(false) — semua simbol
   int jumlahTerpetakan;   // simbol yang berhasil dipetakan ke base
   int perKelas[7];        // [0..6] = idx KelasKeIdx (dari simbol perwakilan)
   int perStatus[7];
   string tmSampel;        // info jujur nama trade mode non-FULL
  };

typedef bool (*SemesterCekPair)(const string base);

//--- Nama status utk log/heartbeat (jujur)
string SemesterStatusNama(const int s)
  {
   if(s == SEMESTA_OK)            return "OK";
   if(s == SEMESTA_EXCLUDE)       return "EXCLUDE";
   if(s == SEMESTA_KELAS_OFF)     return "KELAS_OFF";
   if(s == SEMESTA_TM_BUKAN_FULL) return "TRADE_MODE_BUKAN_FULL";
   if(s == SEMESTA_FENCE)         return "FENCE_PAIR";
   if(s == SEMESTA_POSISI_ADA)    return "POSISI_ADA";
   if(s == SEMESTA_COOLDOWN)      return "COOLDOWN";
   return "TIDAK_DIKENAL";
  }

//+------------------------------------------------------------------+
//| Bangun semesta — dipanggil dari EA (runtime punya fence/posisi/  |
//| cooldown) atau dari skrip uji (kirim NULL utk filter runtime).   |
//| Urutan filter = urutan murah dulu: exclude/class/mode dari data  |
//| broker + config, filter runtime terakhir.                       |
//+------------------------------------------------------------------+
void SemesterBangun(SemesterHasil &out,
                    SemesterCekPair fenceFn = NULL,
                    SemesterCekPair posisiFn = NULL,
                    SemesterCekPair cooldownFn = NULL)
  {
   SemesterItem kosong;
   kosong.base = ""; kosong.simbol = ""; kosong.kelas = 0;
   kosong.tm = 0; kosong.status = SEMESTA_OK;
   for(int i = 0; i < 1024; i++)
      out.item[i] = kosong;
   for(int k = 0; k < 7; k++) { out.perKelas[k] = 0; out.perStatus[k] = 0; }
   out.jumlah = 0;
   out.jumlahTerpetakan = 0;
   out.tmSampel = "";

   int total = SymbolsTotal(false);
   out.jumlahSimbolBroker = total;

   //--- kumpulkan base unik + perwakilan simbol (prefer non-DISABLED)
   string baseArr[];      // base unik
   string simArr[];       // simbol perwakilan
   int nBase = 0;
   for(int i2 = 0; i2 < total; i2++)
     {
      string sim = SymbolName(i2, false);
      string base = SimbolBersih(sim);
      if(StringLen(base) < 1)
         continue; // nama kosong saja — bukan simbol
      //--- catatan: ticker STOCK 1-2 huruf (BA, KO, V) VALID —
      //--- jangan difilter panjang; klasifikasi dari data broker
      int ada = -1;
      for(int b = 0; b < nBase; b++)
         if(baseArr[b] == base) { ada = b; break; }
      if(ada < 0)
        {
         if(nBase >= 1024)
            continue;
         ArrayResize(baseArr, nBase + 1);
         ArrayResize(simArr, nBase + 1);
         baseArr[nBase] = base;
         simArr[nBase] = sim;
         nBase++;
        }
      else
        {
         //--- perwakilan: simbol non-DISABLED menang atas DISABLED
         long tmLama = SymbolInfoInteger(simArr[ada], SYMBOL_TRADE_MODE);
         long tmBaru = SymbolInfoInteger(sim, SYMBOL_TRADE_MODE);
         if(tmLama == SYMBOL_TRADE_MODE_DISABLED &&
            tmBaru != SYMBOL_TRADE_MODE_DISABLED)
            simArr[ada] = sim;
        }
      out.jumlahTerpetakan++;
     }

   //--- filter status per base
   for(int b2 = 0; b2 < nBase; b2++)
     {
      if(out.jumlah >= 1024)
         break;
      string base = baseArr[b2];
      string sim = simArr[b2];
      int kelas = KelasDariPair(base);
      int tm = (int)SymbolInfoInteger(sim, SYMBOL_TRADE_MODE);
      int status = SEMESTA_OK;

      if(PairExclude(base))
         status = SEMESTA_EXCLUDE;
      else if(!ModeKelasAktif(kelas))
         status = SEMESTA_KELAS_OFF;
      else if(tm != SYMBOL_TRADE_MODE_FULL)
         status = SEMESTA_TM_BUKAN_FULL;
      else if(fenceFn != NULL && fenceFn(base))
         status = SEMESTA_FENCE;
      else if(posisiFn != NULL && posisiFn(base))
         status = SEMESTA_POSISI_ADA;
      else if(cooldownFn != NULL && cooldownFn(base))
         status = SEMESTA_COOLDOWN;

      int kIdx = KelasKeIdx(kelas);
      out.item[out.jumlah].base = base;
      out.item[out.jumlah].simbol = sim;
      out.item[out.jumlah].kelas = kelas;
      out.item[out.jumlah].tm = tm;
      out.item[out.jumlah].status = status;
      out.jumlah++;
      out.perStatus[status]++;
      if(kIdx >= 0 && kIdx < 7 && status == SEMESTA_OK)
         out.perKelas[kIdx]++;
      if(status == SEMESTA_TM_BUKAN_FULL && StringLen(out.tmSampel) < 120)
         out.tmSampel += (StringLen(out.tmSampel) > 0 ? "," : "") +
                         base + ":" + TradeModeNama(tm);
     }
  }

#endif // SIMBOL_SEMESTA_MQH
