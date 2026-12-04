//+------------------------------------------------------------------+
//| Biaya/BiayaKomisi.mqh — STEP 71.3 (1 FILE 1 FUNGSI)              |
//| SATU-SATUNYA pembaca KOMISI RIIL dari deal history. HANYA         |
//| komisi. TIDAK menghitung spread (BiayaSpread.mqh), TIDAK swap,    |
//| TIDAK menggabung.                                                 |
//| 3 STATUS JUJUR (g_komisiSumberTerakhir):                          |
//|   0 = belum ada deal utk simbol ini -> "Menunggu data komisi"     |
//|   1 = ada deal & komisi 0            -> "Gratis TERBUKTI"         |
//|   2 = ada deal & komisi ada          -> "Ada komisi"              |
//| DILARANG menulis komisi 0 / Gratis sebelum ada deal nyata.        |
//| Fungsi dipindah VERBATIM dari RiskManager.mqh (70.23A Kode 4):    |
//| MQL5 tidak punya properti komisi per simbol (SYMBOL_COMMISSION    |
//| dihapus dari API) — komisi nyata = DEAL_COMMISSION per deal,      |
//| akumulasi + volume per simbol, komisiPerLot = total/volume.       |
//| Refresh history throttle 10 menit (HistorySelect mahal).          |
//+------------------------------------------------------------------+
#ifndef BIAYA_KOMISI_MQH
#define BIAYA_KOMISI_MQH

#include <SymbolResolver.mqh> // GetPipSize + GetSymbolSpecs

#define KOMISI_CACHE_MAKS 64
string g_komisiSym[KOMISI_CACHE_MAKS];
double g_komisiPerLot[KOMISI_CACHE_MAKS];
int g_komisiCacheN = 0;
datetime g_komisiRefreshJam = 0;
int g_komisiSumberTerakhir = 0; // status komisi simbol terakhir
//--- hasil terakhir utk paket JSON (set BiayaKomisiPips)
double g_biayaKomisiPips = 0.0;
double g_biayaKomisiPerLot = 0.0;

void KomisiRefresh()
  {
   datetime sekarang = TimeCurrent();
   if(g_komisiRefreshJam != 0 && sekarang - g_komisiRefreshJam < 600)
      return; // throttle 10 menit: HistorySelect mahal, bukan tiap pair
   g_komisiRefreshJam = sekarang;
   string symBaru[KOMISI_CACHE_MAKS];
   double komisiBaru[KOMISI_CACHE_MAKS];
   double volBaru[KOMISI_CACHE_MAKS];
   int nBaru = 0;
   if(HistorySelect(0, sekarang + 60))
     {
      int tot = HistoryDealsTotal();
      for(int i = 0; i < tot; i++)
        {
         ulong tiket = HistoryDealGetTicket(i);
         if(tiket == 0)
            continue;
         double volD = HistoryDealGetDouble(tiket, DEAL_VOLUME);
         double komD = HistoryDealGetDouble(tiket, DEAL_COMMISSION);
         if(volD <= 0.0 && komD == 0.0)
            continue;
         string symD = HistoryDealGetString(tiket, DEAL_SYMBOL);
         if(StringLen(symD) == 0)
            continue;
         int idx = -1;
         for(int k = 0; k < nBaru; k++)
            if(symBaru[k] == symD)
              {
               idx = k;
               break;
              }
         if(idx < 0 && nBaru < KOMISI_CACHE_MAKS)
           {
            idx = nBaru++;
            symBaru[idx] = symD;
            komisiBaru[idx] = 0.0;
            volBaru[idx] = 0.0;
           }
         if(idx >= 0)
           {
            komisiBaru[idx] += komD;
            volBaru[idx] += volD;
           }
        }
     }
   g_komisiCacheN = 0;
   for(int k2 = 0; k2 < nBaru; k2++)
     {
      g_komisiSym[g_komisiCacheN] = symBaru[k2];
      g_komisiPerLot[g_komisiCacheN] = (volBaru[k2] > 0.0)
                                       ? komisiBaru[k2] / volBaru[k2] : 0.0;
      g_komisiCacheN++;
     }
  }

int KomisiCariSlot(string symbol)
  {
   for(int i = 0; i < g_komisiCacheN; i++)
      if(g_komisiSym[i] == symbol)
         return i;
   return -1;
  }

double BiayaKomisiPips(string symbol)
  {
   KomisiRefresh(); // throttle 10 menit di dalam
   g_biayaKomisiPerLot = 0.0;
   g_biayaKomisiPips = 0.0;
   g_komisiSumberTerakhir = 0; // 0 = belum ada deal utk simbol ini
   int idx = KomisiCariSlot(symbol);
   if(idx < 0)
      return 0.0; // belum ada deal -> Menunggu data komisi (BUKAN Gratis)
   double perLot = g_komisiPerLot[idx];
   g_biayaKomisiPerLot = perLot;
   if(MathAbs(perLot) < 0.000001)
     {
      g_komisiSumberTerakhir = 1; // ada deal, komisi 0 -> Gratis TERBUKTI
      return 0.0;
     }
   g_komisiSumberTerakhir = 2; // ada komisi
   double pipSize = GetPipSize(symbol);
   SymbolSpecs sp = GetSymbolSpecs(symbol);
   double pipValue = (sp.TickSize > 0.0)
                     ? sp.TickValue * (pipSize / sp.TickSize) : 0.0;
   if(pipValue <= 0.0)
      return 0.0; // data pip tidak ada -> 0, bukan menebak
   g_biayaKomisiPips = perLot / pipValue;
   return g_biayaKomisiPips;
  }

//--- Nama status jujur (paket JSON + log) — SATU tempat, bukan tebak
string KomisiStatusNama(int sumber)
  {
   if(sumber == 1)
      return "Gratis terbukti";
   if(sumber == 2)
      return "Ada komisi";
   return "Menunggu data";
  }

#endif // BIAYA_KOMISI_MQH
