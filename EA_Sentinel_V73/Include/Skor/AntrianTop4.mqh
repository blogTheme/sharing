//+------------------------------------------------------------------+
//| Skor/AntrianTop4.mqh — STEP 71.8 (1 FILE = 1 FUNGSI)             |
//| SATU-SATUNYA antrian Top-4 kandidat terbaik:                      |
//|  - hanya 4 slot = maxOpenTrades (SATU SUMBER, sama dengan guard   |
//|    posisi RiskManager -> posisi ke-5 tidak akan dibuka);          |
//|  - urutan dari SKOR TERTINGGI (g_skorList sudah urut desc),       |
//|    BUKAN urutan broker;                                           |
//|  - tidak ada duplikat pair di antrian;                            |
//|  - pair dengan posisi aktif (1 pair 1 posisi, 70.6), terkunci     |
//|    pagar (FenceGuard 71.5), badai (BadaiSpike 71.7), atau         |
//|    korelasi (KorelasiPearson 71.7, worst-case dua arah karena     |
//|    arah entry belum diketahui saat antrian dibuat) TIDAK masuk;   |
//|  - antrian HANYA mengatur siapa + urutan siapa dievaluasi dulu    |
//|    di loop entry — SEMUA guard lama tetap dijalankan ulang di     |
//|    loop entry (pagar/badai/korelasi/spike/risk/lot). File ini     |
//|    TIDAK mengeksekusi entry, TIDAK menghitung lot, TIDAK SL.      |
//+------------------------------------------------------------------+
#ifndef ANTRIANTOP4_MQH_718
#define ANTRIANTOP4_MQH_718

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>
#include <Skor/SkorPair.mqh> // satu sumber skor + urutan
#include <Filter/KorelasiPearson.mqh> // 71.7: korelasi (dipanggil, bukan diubah)
#include <Filter/BadaiSpike.mqh> // 71.7: kunci badai per pair
#include <FenceGuard.mqh> // 71.5: pagar per pair

struct AntrianTop4Item
  {
   string base;
   double skor;
  };
AntrianTop4Item g_antrian71[STBAYU01_MAX_KANDIDAT];
int g_antrianN71 = 0;
string g_antrianJson71 = "[]"; // heartbeat NEXT (antrian + yang ditolak)
//--- urutan iterasi loop entry 71.8: anggota antrian dulu (skor
//--- tertinggi di atas), sisanya urutan kandidat lama (tetap dievaluasi
//--- utk skor/StateFakeout, entry tetap lewat semua guard)
string g_antrianUrut71[STBAYU01_MAX_KANDIDAT];
int g_antrianUrutN71 = 0;

bool AntrianAda(const string base)
  {
   for(int i = 0; i < g_antrianN71; i++)
      if(g_antrian71[i].base == base)
         return true;
   return false;
  }

void AntrianTop4Buat(const double dayStartEquity, const STBAYU01Config &cfg)
  {
   g_antrianN71 = 0;
   g_antrianUrutN71 = 0;
   string logS = "ANTRIAN_TOP4: ";
   int logN = 0;
   string jsonM = "[";
   int jsonN = 0;
   string tolakS = "";
   int tolakN = 0;
   //--- g_skorList SUDAH urut skor desc (SkorPair.mqh) — antrian
   //--- mengikuti skor, bukan urutan broker
   for(int i = 0; i < g_skorN && g_antrianN71 < cfg.maxOpenTrades; i++)
     {
      string baseA = g_skorList[i].base;
      //--- tidak ada duplikat pair di antrian
      if(AntrianAda(baseA))
         continue;
      string symA = ResolveSymbol(baseA);
      if(symA == "")
         continue;
      //--- 1 pair 1 posisi (70.6): pair yang sudah punya posisi tidak
      //--- masuk antrian (runner tetap dikelola ExitManager)
      if(PosisiBaseCount(baseA) >= 1)
        {
         tolakS += (tolakN > 0 ? ", " : "") + baseA + " (SUDAH_ADA_POSISI)";
         tolakN++;
         continue;
        }
      //--- pagar per pair (71.5): pair terkunci tidak masuk antrian
      if(!FencePerPairEntryBoleh(baseA, dayStartEquity, cfg))
        {
         tolakS += (tolakN > 0 ? ", " : "") + baseA + " (PAGAR)";
         tolakN++;
         continue;
        }
      //--- badai per pair (71.7): pair terkunci tidak masuk antrian
      if(BadaiPairAktif(baseA))
        {
         tolakS += (tolakN > 0 ? ", " : "") + baseA + " (BADAI)";
         tolakN++;
         continue;
        }
      //--- korelasi (71.7): arah entry belum diketahui saat antrian
      //--- dibuat -> kunci pair-level = kedua arah diblok. Korelasi
      //--- moderat TETAP masuk antrian (potong lot diterapkan di
      //--- loop entry dgn arah sebenarnya; natural hedge tetap hidup)
      string ketK71 = "";
      double fK71 = KorelasiFaktor(symA, baseA, true, cfg, ketK71);
      if(fK71 > 0.0)
        {
         ketK71 = "";
         fK71 = KorelasiFaktor(symA, baseA, false, cfg, ketK71);
        }
      if(fK71 <= 0.0)
        {
         tolakS += (tolakN > 0 ? ", " : "") + baseA + " (KORELASI)";
         tolakN++;
         continue;
        }
      g_antrian71[g_antrianN71].base = baseA;
      g_antrian71[g_antrianN71].skor = g_skorList[i].skor;
      g_antrianN71++;
      logS += (logN > 0 ? " | " : "") + IntegerToString(g_antrianN71) + ") " +
              baseA + " " + DoubleToString(g_skorList[i].skor, 1);
      logN++;
      if(jsonN > 0)
         jsonM += ",";
      jsonM += "{\"p\":\"" + baseA + "\",\"skor\":" +
               DoubleToString(g_skorList[i].skor, 1) + "}";
      jsonN++;
     }
   //--- urutan iterasi loop entry: antrian dulu, sisanya urutan lama
   for(int q = 0; q < g_antrianN71 && g_antrianUrutN71 < STBAYU01_MAX_KANDIDAT; q++)
      g_antrianUrut71[g_antrianUrutN71++] = g_antrian71[q].base;
   for(int k = 0; k < g_kandidatN && g_antrianUrutN71 < STBAYU01_MAX_KANDIDAT; k++)
     {
      bool sudah = false;
      for(int u = 0; u < g_antrianUrutN71; u++)
         if(g_antrianUrut71[u] == g_kandidat[k])
           {
            sudah = true;
            break;
           }
      if(!sudah)
         g_antrianUrut71[g_antrianUrutN71++] = g_kandidat[k];
     }
   if(tolakN > 0)
      logS += " | ditolak: " + tolakS;
   if(g_antrianN71 > 0 || tolakN > 0)
      Print(logS, " (71.8)");
   g_antrianJson71 = "{\"antrian\":" + (jsonN > 0 ? jsonM + "]" : "[]") +
                     ",\"maksPosisi\":" + IntegerToString(cfg.maxOpenTrades) +
                     ",\"ditolak\":" + (tolakN > 0 ?
                        "[\"" + tolakS + "\"]" : "[]") + "}";
  }

#endif // ANTRIANTOP4_MQH_718
