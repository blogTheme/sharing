//+------------------------------------------------------------------+
//| Log/FaktaEksekusi.mqh - STEP 71.10 (1 FILE = 1 FUNGSI)           |
//| SATU-SATUNYA log eksekusi: FaktaCatat (entry/gagal/tutup),        |
//| FaktaEksekusiJson (heartbeat logEksekusi), deteksi pola 70.15 -   |
//| dipindah VERBATIM dari RiskManager. BARU 71.10: FaktaCatatBlok    |
//| - setiap PERCOBAAN ENTRY YANG DIBLOK dicatat dgn alasan JUJUR     |
//| (MODAL_KURANG, MARGIN_BLOK, PAGAR, BADAI, KORELASI, SPIKE, RISK), |
//| bukan hanya OK/GAGAL. Throttle per pair+alasan dgn                 |
//| faktaBlokThrottleDetik (SATU SUMBER StrategyConfig) supaya        |
//| ring 20 entri tidak di-spam alasan yang sama tiap bar.            |
//| File ini HANYA mencatat - tidak mengirim order, tidak memutus.    |
//+------------------------------------------------------------------+
#ifndef FAKTAEKSEKUSI_MQH_710
#define FAKTAEKSEKUSI_MQH_710

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>

#define STBAYU01_FAKTA_MAKS 20
#define STBAYU01_POLA_PAIR 32
struct FaktaEksekusi
  {
   datetime jam;
   string pair;
   string arah;
   double hargaMinta;
   double hargaFill;
   double slipPips;
   double slipUsd;
   double sprMintaPips;
   double sprFillPips;
   int tungguMs;
   uint retcode;
   string fakta;
   string alasan;
   bool perluPerhatian;
  };
FaktaEksekusi g_fakta[STBAYU01_FAKTA_MAKS];
int g_faktaN = 0;
int g_faktaHead = 0;
int g_blokHariIni = 0; // 718.3: jumlah blok hari ini (laporan)
long g_blokHariStamp = 0;

//--- nilai 1 pip utk 1.0 lot dalam USD (dari broker, bukan tebakan)
double FaktaPipValueUsd(string symbol)
  {
   double tickVal = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0)
      return 0.0;
   return tickVal * (GetPipSize(symbol) / tickSize);
  }

void FaktaCatat(string symbol, string base, string arah,
                double hargaMinta, double hargaFill,
                double sprMintaPips, double sprFillPips,
                int tungguMs, uint retcode, string alasan,
                string ketTambahan)
  {
   double pip = GetPipSize(symbol);
   double slipPips = 0.0;
   if(hargaFill > 0.0 && hargaMinta > 0.0 && pip > 0.0)
      slipPips = MathAbs(hargaFill - hargaMinta) / pip;
   double slipUsd = slipPips * FaktaPipValueUsd(symbol);
   string fakta = "";
   if(slipPips > 0.0)
      fakta += "SLIPPAGE_" + DoubleToString(slipPips, 1) + "PIPS ";
   else
      fakta += "SLIPPAGE_0 ";
   if(sprMintaPips > 0.0)
      fakta += "SPREAD_" + DoubleToString(sprMintaPips, 1) + "PIPS ";
   fakta += "RETCODE_" + IntegerToString((int)retcode);
   if(StringLen(ketTambahan) > 0)
      fakta += " " + ketTambahan;
   FaktaEksekusi f;
   f.jam = TimeCurrent();
   f.pair = base;
   f.arah = arah;
   f.hargaMinta = hargaMinta;
   f.hargaFill = hargaFill;
   f.slipPips = slipPips;
   f.slipUsd = slipUsd;
   f.sprMintaPips = sprMintaPips;
   f.sprFillPips = sprFillPips;
   f.tungguMs = tungguMs;
   f.retcode = retcode;
   f.fakta = fakta;
   f.alasan = alasan;
   f.perluPerhatian = (slipPips > 10.0);
   g_fakta[g_faktaHead] = f;
   g_faktaHead = (g_faktaHead + 1) % STBAYU01_FAKTA_MAKS;
   if(g_faktaN < STBAYU01_FAKTA_MAKS)
      g_faktaN++;
   //--- jurnal EA: fakta eksekusi (tanpa kata curang)
   Print("EKSEKUSI ", base, " ", (StringLen(arah) > 0 ? arah : "-"),
         " minta=", DoubleToString(hargaMinta, 5),
         " fill=", DoubleToString(hargaFill, 5),
         " slip=", DoubleToString(slipPips, 1), " pips (",
         DoubleToString(slipUsd, 2), " USD)",
         " sprMinta=", DoubleToString(sprMintaPips, 1),
         " sprFill=", DoubleToString(sprFillPips, 1),
         " tunggu=", IntegerToString(tungguMs), " ms",
         " retcode=", IntegerToString((int)retcode),
         (StringLen(alasan) > 0 ? " alasan=" + alasan : ""),
         " [", fakta, "]",
         (f.perluPerhatian ? " PERLU_PERHATIAN" : ""));
  }

//--- JSON heartbeat logEksekusi (maks 20 entri terakhir, urut waktu)
string FaktaEksekusiJson()
  {
   string j = "[";
   int mulai = (g_faktaN == STBAYU01_FAKTA_MAKS) ? g_faktaHead : 0;
   for(int k = 0; k < g_faktaN; k++)
     {
      int idx = (mulai + k) % STBAYU01_FAKTA_MAKS;
      FaktaEksekusi f = g_fakta[idx];
      if(k > 0)
         j += ",";
      j += "{\"jam\":\"" + TimeToString(f.jam, TIME_DATE|TIME_MINUTES|TIME_SECONDS) + "\"";
      j += ",\"pair\":\"" + f.pair + "\"";
      j += ",\"arah\":\"" + f.arah + "\"";
      j += ",\"hargaMinta\":" + DoubleToString(f.hargaMinta, 5);
      j += ",\"hargaFill\":" + DoubleToString(f.hargaFill, 5);
      j += ",\"slipPips\":" + DoubleToString(f.slipPips, 2);
      j += ",\"slipUsd\":" + DoubleToString(f.slipUsd, 2);
      j += ",\"sprMintaPips\":" + DoubleToString(f.sprMintaPips, 2);
      j += ",\"sprFillPips\":" + DoubleToString(f.sprFillPips, 2);
      j += ",\"tungguMs\":" + IntegerToString(f.tungguMs);
      j += ",\"retcode\":" + IntegerToString((int)f.retcode);
      j += ",\"fakta\":\"" + f.fakta + "\"";
      j += ",\"alasan\":\"" + f.alasan + "\"";
      j += ",\"perluPerhatian\":" + (f.perluPerhatian ? "true" : "false");
      j += "}";
     }
   j += "]";
   return j;
  }

//--- STEP 70.15: DETEKSI POLA (bukan satu kejadian). Dalam 1 hari:
//--- 3x slippage > 10 pips, ATAU 3x spread entry > 2x rata, ATAU
//--- 3x retcode tolak yang SAMA -> POLA_EKSEKUSI_<PAIR> (hitungan
//--- + contoh jam). Info untuk user nilai sendiri, BUKAN larangan.
string g_polaPair[STBAYU01_POLA_PAIR];
int g_polaSlip[STBAYU01_POLA_PAIR];
int g_polaSpr[STBAYU01_POLA_PAIR];
uint g_polaRet[STBAYU01_POLA_PAIR];
int g_polaRetN[STBAYU01_POLA_PAIR];
string g_polaJam[STBAYU01_POLA_PAIR];
bool g_polaLogHari[STBAYU01_POLA_PAIR];
datetime g_polaHari = 0;

void FaktaHariBaru()
  {
   for(int i = 0; i < STBAYU01_POLA_PAIR; i++)
     {
      g_polaSlip[i] = 0;
      g_polaSpr[i] = 0;
      g_polaRetN[i] = 0;
      g_polaRet[i] = 0;
      g_polaJam[i] = "";
      g_polaLogHari[i] = false;
     }
  }

string FaktaPolaCek(string base, double slipPips, double sprPips,
                    double sprRataPips, uint retcode)
  {
   datetime hariNow = TimeCurrent() - (TimeCurrent() % 86400);
   if(hariNow != g_polaHari)
     {
      g_polaHari = hariNow;
      FaktaHariBaru();
     }
   int slot = -1;
   for(int i = 0; i < STBAYU01_POLA_PAIR; i++)
      if(g_polaPair[i] == base)
        {
         slot = i;
         break;
        }
   if(slot < 0)
      for(int k = 0; k < STBAYU01_POLA_PAIR; k++)
         if(StringLen(g_polaPair[k]) == 0)
           {
            slot = k;
            break;
           }
   if(slot < 0)
      slot = 0;
   g_polaPair[slot] = base;
   string jamBaru = TimeToString(TimeCurrent(), TIME_MINUTES);
   g_polaJam[slot] = (StringLen(g_polaJam[slot]) > 0
                      ? g_polaJam[slot] + "," + jamBaru : jamBaru);
   if(slipPips > 10.0)
      g_polaSlip[slot]++;
   if(sprRataPips > 0.0 && sprPips > 2.0 * sprRataPips)
      g_polaSpr[slot]++;
   if(retcode != 10009)
     {
      if(retcode != g_polaRet[slot] || g_polaRetN[slot] == 0)
        {
         g_polaRet[slot] = retcode;
         g_polaRetN[slot] = 1;
        }
      else
         g_polaRetN[slot]++;
     }
   bool pSlip = (g_polaSlip[slot] >= 3);
   bool pSpr = (g_polaSpr[slot] >= 3);
   bool pRet = (g_polaRetN[slot] >= 3);
   if(!(pSlip || pSpr || pRet))
      return "";
   if(g_polaLogHari[slot])
      return "";
   g_polaLogHari[slot] = true;
   string pola = "POLA_EKSEKUSI_" + base + ": ";
   if(pSlip)
      pola += IntegerToString(g_polaSlip[slot]) + "x SLIPPAGE>10PIPS ";
   if(pSpr)
      pola += IntegerToString(g_polaSpr[slot]) + "x SPREAD>2xRATA ";
   if(pRet)
      pola += IntegerToString(g_polaRetN[slot]) + "x RETCODE_" +
              IntegerToString((int)g_polaRet[slot]) + " ";
   pola += "(jam: " + g_polaJam[slot] + ") - info eksekusi, keputusan di user (70.15)";
   //--- reset counter biar pola berikutnya di hari yang sama bisa
   //--- terpicu lagi (hitungan tetap jujur dari nol)
   g_polaSlip[slot] = 0;
   g_polaSpr[slot] = 0;
   g_polaRetN[slot] = 0;
   g_polaJam[slot] = "";
   return pola;
  }

//--- POLA_EKSEKUSI masuk ring logEksekusi (tampil di NEXT sebagai
//--- info; keputusan ganti broker ada di user, bukan larangan EA)
void FaktaPolaCatat(string base, string pola)
  {
   FaktaEksekusi f;
   f.jam = TimeCurrent();
   f.pair = base;
   f.arah = "";
   f.hargaMinta = 0.0;
   f.hargaFill = 0.0;
   f.slipPips = 0.0;
   f.slipUsd = 0.0;
   f.sprMintaPips = 0.0;
   f.sprFillPips = 0.0;
   f.tungguMs = 0;
   f.retcode = 0;
   f.fakta = pola;
   f.alasan = "deteksi pola eksekusi (info)";
   f.perluPerhatian = true;
   g_fakta[g_faktaHead] = f;
   g_faktaHead = (g_faktaHead + 1) % STBAYU01_FAKTA_MAKS;
   if(g_faktaN < STBAYU01_FAKTA_MAKS)
      g_faktaN++;
  }

//--- 71.10: throttle blok per pair+alasan (hindari spam ring 20)
string g_faktaBlokPair[64];
string g_faktaBlokKet[64];
datetime g_faktaBlokJam[64];
int g_faktaBlokN = 0;

void FaktaCatatBlokTulis(const string base, const string alasan)
  {
   //--- STEP 718.3: hitung jumlah BLOK hari ini utk heartbeat
   //--- laporanHariIni (reset otomatis saat ganti hari server)
   long stamp718 = (long)TimeCurrent() / 86400;
   if(stamp718 != g_blokHariStamp)
     {
      g_blokHariStamp = stamp718;
      g_blokHariIni = 0;
     }
   g_blokHariIni++;
   FaktaEksekusi f;
   f.jam = TimeCurrent();
   f.pair = base;
   f.arah = "BLOK";
   f.hargaMinta = 0.0;
   f.hargaFill = 0.0;
   f.slipPips = 0.0;
   f.slipUsd = 0.0;
   f.sprMintaPips = 0.0;
   f.sprFillPips = 0.0;
   f.tungguMs = 0;
   f.retcode = 0;
   f.fakta = "BLOK_" + alasan;
   f.alasan = alasan;
   f.perluPerhatian = false;
   g_fakta[g_faktaHead] = f;
   g_faktaHead = (g_faktaHead + 1) % STBAYU01_FAKTA_MAKS;
   if(g_faktaN < STBAYU01_FAKTA_MAKS)
      g_faktaN++;
   Print("EKSEKUSI_BLOK ", base, ": ", alasan, " (71.10 logEksekusi)");
  }

void FaktaCatatBlok(const string base, const string alasan, const int throttleDetik)
  {
   datetime now = TimeCurrent();
   for(int i = 0; i < g_faktaBlokN; i++)
      if(g_faktaBlokPair[i] == base && g_faktaBlokKet[i] == alasan)
        {
         if(now - g_faktaBlokJam[i] < throttleDetik)
            return; // alasan sama - jangan spam ring
         g_faktaBlokJam[i] = now;
         FaktaCatatBlokTulis(base, alasan);
         return;
        }
   int slot = -1;
   for(int k = 0; k < 64; k++)
      if(StringLen(g_faktaBlokPair[k]) == 0)
        { slot = k; break; }
   if(slot < 0)
      slot = 0;
   g_faktaBlokPair[slot] = base;
   g_faktaBlokKet[slot] = alasan;
   g_faktaBlokJam[slot] = now;
   if(g_faktaBlokN < 64)
      g_faktaBlokN++;
   FaktaCatatBlokTulis(base, alasan);
  }

#endif // FAKTAEKSEKUSI_MQH_710
