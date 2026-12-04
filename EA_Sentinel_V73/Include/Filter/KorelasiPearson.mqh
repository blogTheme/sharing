//+------------------------------------------------------------------+
//| Filter/KorelasiPearson.mqh — STEP 71.7 (1 FILE = 1 FUNGSI)       |
//| SATU-SATUNYA pengganti korelasi lama (70.12 arah-USD sederhana   |
//| dihapus dari EA). Korelasi Pearson harga close antara kandidat   |
//| dan SETIAP posisi terbuka Magic-nya, window corrBarsWindow bar   |
//| (dalam rentang 20..50 bar, SATU SUMBER di StrategyConfig).       |
//| Keputusan:                                                       |
//|  - r > corrBlokir (0.75)              -> BLOK entry kandidat     |
//|  - r >= corrModeratMin (0.40)         -> boleh, lot dipotong     |
//|     corrLotFaktor (50%) dengan label CORR_LOT_50                |
//|  - r < 0.40                           -> boleh penuh             |
//|  - posisi BERLAWANAN arah USD         -> dilewati = natural      |
//|     hedge, korelasi tinggi sekalipun tetap boleh penuh           |
//| Fungsi utama KorelasiFaktor: kembalikan 0.0 = BLOK, atau faktor  |
//| lot (1.0 penuh / corrLotFaktor). Hanya korelasi — tidak ada      |
//| skor, tidak ada berita.                                          |
//+------------------------------------------------------------------+
#ifndef KORELASI_PEARSON_MQH_717
#define KORELASI_PEARSON_MQH_717

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>

double KorelasiPearson(const string symA, const string symB, const int bars)
  {
   double a[], b[];
   int na = CopyClose(symA, PERIOD_CURRENT, 0, bars, a);
   int nb = CopyClose(symB, PERIOD_CURRENT, 0, bars, b);
   if(na != bars || nb != bars || na <= 2)
      return EMPTY_VALUE; // data belum siap — pemanggil memutus jujur
   double sa = 0.0, sb = 0.0;
   for(int i = 1; i < bars; i++)
     {
      sa += a[i];
      sb += b[i];
     }
   double ma = sa / (bars - 1);
   double mb = sb / (bars - 1);
   double kov = 0.0, varA = 0.0, varB = 0.0;
   for(int i = 1; i < bars; i++)
     {
      double da = a[i] - ma;
      double db = b[i] - mb;
      kov += da * db;
      varA += da * da;
      varB += db * db;
     }
   if(varA <= 0.0 || varB <= 0.0)
      return EMPTY_VALUE;
   return kov / MathSqrt(varA * varB);
  }

double KorelasiFaktor(const string symbol, const string base, const bool isBuy,
                      const STBAYU01Config &cfg, string &ket)
  {
   ket = "";
   int worstIdx = -1;
   double worstFaktor = 1.0;
   string worstKet = "";
   for(int kp = PositionsTotal() - 1; kp >= 0; kp--)
     {
      ulong tk = PositionGetTicket(kp);
      if(tk == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != cfg.magic)
         continue;
      string symK = PositionGetString(POSITION_SYMBOL);
      string baseK = BaseDariSimbol(symK);
      bool buyK = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      int usdK = ArahUSD(baseK, buyK);
      //--- berlawanan arah USD = natural hedge: dilewati (boleh penuh),
      //--- korelasi tinggi sekalipun (71.7). Arah sama / netral dinilai.
      int usdBaru = ArahUSD(base, isBuy);
      if(usdK != 0 && usdBaru != 0 && usdK == -usdBaru)
         continue;
      if(baseK == base)
         continue; // pair sama sudah dicegah aturan 1 posisi per pair
      double r = KorelasiPearson(symbol, symK, cfg.corrBarsWindow);
      if(r == EMPTY_VALUE)
        {
         //--- data belum siap: jangan blok tanpa bukti — jujur di log
         if(worstIdx < 0)
           {
            worstIdx = kp;
            worstFaktor = 1.0;
            worstKet = "CORR_DATA_BELUM_SIAP";
           }
         continue;
        }
      if(r > cfg.corrBlokir)
        {
         ket = "CORR_BLOK r=" + DoubleToString(r, 2) + " vs " + baseK +
               " (>" + DoubleToString(cfg.corrBlokir, 2) + ")";
         return 0.0; // korelasi terlalu tinggi — blok entry kandidat
        }
      if(r >= cfg.corrModeratMin && cfg.corrLotFaktor < worstFaktor)
        {
         worstFaktor = cfg.corrLotFaktor;
         worstKet = "CORR_LOT_50 r=" + DoubleToString(r, 2) + " vs " + baseK +
                    " (" + DoubleToString(cfg.corrModeratMin, 2) + ".." +
                    DoubleToString(cfg.corrBlokir, 2) + ")";
        }
     }
   ket = worstKet;
   return worstFaktor;
  }

#endif // KORELASI_PEARSON_MQH_717
