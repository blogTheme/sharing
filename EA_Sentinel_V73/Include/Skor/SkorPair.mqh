//+------------------------------------------------------------------+
//| Skor/SkorPair.mqh — STEP 71.8 (1 FILE = 1 FUNGSI)                |
//| SATU-SATUNYA penghitung skor kandidat pair (skor 0-100 per bar,  |
//| urut skor desc — bukan urutan broker). State & fungsi dipindah   |
//| VERBATIM dari EA (70.14/70.23B). SkorSet (STBAYU01Entry.mqh)     |
//| tetap satu-satunya pencatat skor evaluasi entry yang lolos       |
//| audit — file ini TIDAK membuat penghitung skor kedua, TIDAK      |
//| menambah filter, TIDAK menghitung lot, TIDAK mengeksekusi entry. |
//| Ambang skor (skorTop4Ambang) & batas Top-4 (maxOpenTrades) dari  |
//| StrategyConfig = SATU SUMBER (zero hardcode).                    |
//+------------------------------------------------------------------+
#ifndef SKORPAIR_MQH_718
#define SKORPAIR_MQH_718

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>
#include <STBAYU01Entry.mqh> // SpreadRata20BarPips + STBAYU01_MAX_KANDIDAT

//--- STEP 70.14: SKOR PAIR 0-100 per kandidat per bar (top 4 aktif)
struct SkorPairInfo
  {
   string base;
   int kelas;
   double skor;
   double adx;
   double rsi;
   double volRatio;
   double spNow;
   double spRata;
   double atrPips;
  };
SkorPairInfo g_skorList[STBAYU01_MAX_KANDIDAT];
int g_skorN = 0;
bool g_top4SkorLolos = false; // skor tertinggi >= 50
string g_skorPairJson = "[]"; // heartbeat (top 8)

void HitungSkorPair()
  {
   g_skorN = 0;
   g_top4SkorLolos = false;
   for(int ci = 0; ci < g_kandidatN; ci++)
     {
      string base = g_kandidat[ci];
      string symbol = ResolveSymbol(base);
      if(symbol == "")
         continue;
      //--- STEP 70.21: pair exclude tidak masuk skor/top4
      if(PairExclude(base))
         continue;
      double pip = GetPipSize(symbol);
      if(pip <= 0.0)
         continue;
      int ii = IndIdx(symbol);
      if(ii < 0)
         continue;
      double adx = 0.0, rsi = 0.0, emaF = 0.0, emaS = 0.0, atr = 0.0;
      double b1[1];
      if(CopyBuffer(g_ind[ii].hAdx, 0, 1, 1, b1) == 1)
         adx = b1[0];
      if(CopyBuffer(g_ind[ii].hRsi, 0, 1, 1, b1) == 1)
         rsi = b1[0];
      if(CopyBuffer(g_ind[ii].hEmaF, 0, 1, 1, b1) == 1)
         emaF = b1[0];
      if(CopyBuffer(g_ind[ii].hEmaS, 0, 1, 1, b1) == 1)
         emaS = b1[0];
      if(CopyBuffer(g_ind[ii].hAtr, 0, 1, 1, b1) == 1)
         atr = b1[0] / pip;
      double volRatio = VolRatioBar(symbol);
      double spNow = GetSpreadPips(symbol);
      double spRata = SpreadRata20BarPips(symbol, pip);
      int kelas = KelasDariPair(base);
      //--- komponen skor
      //--- 70.23B (keputusan user): sAdx KONSISTEN dgn gate entry
      //--- per kelas - CRYPTO ambang ADX 15 (median kelas + 2.1,
      //--- dgn koreksi user: proporsional dgn XAUUSD 20/17.9), jadi
      //--- skor ADX CRYPTO >= 15 -> 60, < 15 -> 0. Kelas lain tetap
      //--- 25 -> 100, 20 -> 60, < 20 -> 0 (TIDAK diubah).
      int kelasSkor = KelasDariPair(base);
      double ambangSkorAdx = (kelasSkor == KELAS_CRYPTO) ? 15.0 : 20.0;
      double sAdx = (adx > 25.0) ? 100.0 : (adx >= ambangSkorAdx) ? 60.0 : 0.0;
      bool bullish = (emaF > emaS);
      double sRsi = ((rsi > 50.0) == bullish) ? 100.0 : 0.0;
      double sVol = (volRatio >= 1.5) ? 100.0
                    : (volRatio >= 1.3) ? 70.0 : 40.0; // skor v2 70.12
      double sSp = 0.0;
      if(spRata > 0.0)
         sSp = MathMax(0.0, MathMin(100.0,
              100.0 - (spNow - spRata) / spRata * 100.0));
   //--- STEP 70.21: PAIRSUPPORT - override band ATR utk pair tsb
   double atrMn21 = ATRSkorMinPips(kelas);
   double atrMx21 = ATRSkorMaksPips(kelas);
   PairSupportBandATR(base, kelas, atrMn21, atrMx21);
   double sAtr = (atr >= atrMn21 && atr <= atrMx21) ? 100.0 : 0.0;
      double skor = 0.40 * sAdx + 0.20 * sRsi + 0.15 * sVol +
                    0.15 * sSp + 0.10 * sAtr;
      if(g_skorN < STBAYU01_MAX_KANDIDAT)
        {
         g_skorList[g_skorN].base = base;
         g_skorList[g_skorN].kelas = kelas;
         g_skorList[g_skorN].skor = skor;
         g_skorList[g_skorN].adx = adx;
         g_skorList[g_skorN].rsi = rsi;
         g_skorList[g_skorN].volRatio = volRatio;
         g_skorList[g_skorN].spNow = spNow;
         g_skorList[g_skorN].spRata = spRata;
         g_skorList[g_skorN].atrPips = atr;
         g_skorN++;
        }
     }
   //--- urut skor desc; tie = spread lebih kecil menang (poin 4)
   for(int i = 1; i < g_skorN; i++)
     {
      SkorPairInfo x = g_skorList[i];
      int j = i - 1;
      while(j >= 0 && (g_skorList[j].skor < x.skor ||
            (g_skorList[j].skor == x.skor && g_skorList[j].spNow > x.spNow)))
        {
         g_skorList[j + 1] = g_skorList[j];
         j--;
        }
      g_skorList[j + 1] = x;
     }
   if(g_skorN > 0)
   g_top4SkorLolos = (g_skorList[0].skor >= g_cfg.skorTop4Ambang); // 71.8: ambang SATU SUMBER
   //--- log bukti top 4 per bar (1 baris)
   if(g_skorN > 0)
     {
      string s = "SKOR_TOP4 (" + ModeKelasNama(g_modeKelas) + "): ";
   int nTop = MathMin(g_cfg.maxOpenTrades, g_skorN); // 71.8: batas SATU SUMBER
      for(int i2 = 0; i2 < nTop; i2++)
        {
         if(i2 > 0)
            s += " | ";
         s += IntegerToString(i2 + 1) + ") " + g_skorList[i2].base +
              " " + DoubleToString(g_skorList[i2].skor, 1) +
              " (ADX" + DoubleToString(g_skorList[i2].adx, 0) +
              " RSI" + DoubleToString(g_skorList[i2].rsi, 0) +
              " Vol" + DoubleToString(g_skorList[i2].volRatio, 2) +
              " Spr" + DoubleToString(g_skorList[i2].spNow, 1) + "/" +
              DoubleToString(g_skorList[i2].spRata, 1) +
              " ATR" + DoubleToString(g_skorList[i2].atrPips, 0) + ")";
        }
      Print(s);
     }
   //--- JSON heartbeat (top 8; aktif = top 4)
   string js = "[";
   for(int i3 = 0; i3 < g_skorN && i3 < 8; i3++)
     {
      if(i3 > 0)
         js += ",";
      js += "{\"p\":\"" + g_skorList[i3].base + "\"";
      js += ",\"kelas\":\"" + KelasNama(g_skorList[i3].kelas) + "\"";
      js += ",\"skor\":" + DoubleToString(g_skorList[i3].skor, 1);
      js += ",\"adx\":" + DoubleToString(g_skorList[i3].adx, 1);
      js += ",\"rsi\":" + DoubleToString(g_skorList[i3].rsi, 1);
      js += ",\"vol\":" + DoubleToString(g_skorList[i3].volRatio, 2);
      js += ",\"spread\":" + DoubleToString(g_skorList[i3].spNow, 2);
      js += ",\"spreadRata\":" + DoubleToString(g_skorList[i3].spRata, 2);
      js += ",\"atr\":" + DoubleToString(g_skorList[i3].atrPips, 1);
   js += ",\"aktif\":" + (i3 < g_cfg.maxOpenTrades ? "true" : "false") + "}"; // 71.8: SATU SUMBER
     }
   g_skorPairJson = (g_skorN > 0) ? js + "]" : "[]";
  }

bool Top4Aktif(const string base)
  {
   //--- 70.23B isolasi tester: chart pair SELALU aktif. Di Tester,
   //--- pair lain tidak di-trade tapi ikut membuang sinyal chart
   //--- pair lewat peringkat global - itu salah utk pengukuran
   //--- per pair murni. LIVE tetap Top 4, TIDAK diubah (catatan
   //--- jujur user: angka isolasi jadi sedikit lebih optimis dari
   //--- live; isolasi = bukti gate per pair jalan, bukan prediksi
   //--- live - prediksi live lewat run portfolio).
   if(g_isTester && base == g_base)
      return true;
   int nTop = MathMin(g_cfg.maxOpenTrades, g_skorN); // 71.8: batas SATU SUMBER
   for(int i = 0; i < nTop; i++)
      if(g_skorList[i].base == base)
         return true;
   return false;
  }

double SkorDari(const string base)
  {
   for(int i = 0; i < g_skorN; i++)
      if(g_skorList[i].base == base)
         return g_skorList[i].skor;
   return 0.0;
  }

#endif // SKORPAIR_MQH_718
