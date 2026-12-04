//+------------------------------------------------------------------+
//| Filter/BadaiSpike.mqh — STEP 71.7 (1 FILE = 1 FUNGSI)            |
//| SATU-SATUNYA pengelola BADAI PER PAIR (bukan per kelas) +        |
//| EARLY RELEASE. State & fungsi dipindah VERBATIM dari EA          |
//| (70.15/70.23 Tahap 5 — spike tetap dideteksi detektor lama       |
//| SpDeteksiSemua di EA, yang memanggil BadaiPairMulai di sini).    |
//| BARU 71.7 — BadaiEarlyReleaseCek: setelah minimal 1 bar berlalu  |
//| pasca spike, kunci dibuka lebih awal (sebelum 1 jam selesai)     |
//| bila spread <= spreadNormalKali x rata20 DAN range bar terakhir  |
//| < rangeNormalAtr x ATR14. Ambang SATU SUMBER (StrategyConfig).   |
//| Badai punya jalur sendiri — TIDAK dicampur SAFE_MODE (SafeMode.  |
//| mqh) — hanya dibaca utk status JSON.                             |
//+------------------------------------------------------------------+
#ifndef BADAI_SPIKE_MQH_717
#define BADAI_SPIKE_MQH_717

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>
#include <STBAYU01Entry.mqh> // SpreadRata20BarPips (satu sumber spread rata)
#include <SafeMode.mqh> // status JSON saja (badai & SAFE_MODE jalur terpisah)

string   g_badaiLotPair[32];
bool     g_badaiLotHalf[32];
string   g_badaiLogPair[32];
datetime g_badaiLogJam[32];
string   g_bAtrSym[32];
int      g_bAtrHan[32];

int BadaiAtrSlot(string base)
  {
   for(int i = 0; i < 32; i++)
      if(g_bAtrSym[i] == base)
         return i;
   for(int k = 0; k < 32; k++)
      if(StringLen(g_bAtrSym[k]) == 0)
        {
         g_bAtrSym[k] = base;
         g_bAtrHan[k] = iATR(ResolveSymbol(base), PERIOD_H1, 14);
         return k;
        }
   return -1;
  }

double BadaiAtrH1(string base)
  {
   int s = BadaiAtrSlot(base);
   if(s < 0 || g_bAtrHan[s] == INVALID_HANDLE)
      return 0.0;
   double buf[1];
   if(CopyBuffer(g_bAtrHan[s], 0, 0, 1, buf) < 1)
      return 0.0;
   return buf[0];
  }







void BadaiLotSet(string base)
  {
   for(int i = 0; i < 32; i++)
      if(g_badaiLotPair[i] == base)
         return;
   for(int k = 0; k < 32; k++)
      if(StringLen(g_badaiLotPair[k]) == 0)
        {
         g_badaiLotPair[k] = base;
         g_badaiLotHalf[k] = true;
         return;
        }
  }

bool BadaiLotAmbil(string base)
  {
   for(int i = 0; i < 32; i++)
      if(g_badaiLotPair[i] == base)
        {
         g_badaiLotPair[i] = "";
         bool h = g_badaiLotHalf[i];
         g_badaiLotHalf[i] = false;
         return h;
        }
   return false;
  }

//--- STEP 70.23 Tahap 5: BADAI PER PAIR (bukan per kelas).
//--- Pair X spike 3x dalam 1 jam -> kunci pair X itu saja 1 jam.
//--- Pair Y tidak spike = tidak dikunci, walaupun satu kelas dgn X.
//--- 3 pair bersamaan spike 5 menit -> kunci pair-pair ITU saja.
//--- Badai USD: pair-pair USD yang spike itu saja (arah benar),
//--- bukan semua pair USD. Posisi lama tetap dijaga (ratchet 70.11
//--- + kunci spike 70.13); yang ditolak hanya entry baru pair
//--- terkunci. Lot trade pertama pasca badai pair itu -50%.
//--- News HIGH tetap lewat NewsGate per pair (HIGH 60 menit) —
//--- bukan kunci kelas.
struct BadaiPair
  {
   bool aktif;
   string base;
   datetime jamMulai;
   int jumlahSpike;
   string alasan;
   datetime lastSpikeJam;
   datetime spikeJam[8];
   int spikeN;
   datetime jamSelesai; // 71.7: waktu kunci benar-benar dibuka (auto / early release)
  };
BadaiPair g_badaiPair[64];
int g_badaiPairN = 0;

int BadaiPairIdx(const string base)
  {
   for(int i = 0; i < g_badaiPairN; i++)
      if(g_badaiPair[i].base == base)
         return i;
   return -1;
  }

void BadaiPairMulai(const string base, const string alasan, const int spikeHit)
  {
   if(StringLen(base) == 0)
      return;
   int idx = BadaiPairIdx(base);
   if(idx < 0)
     {
      if(g_badaiPairN >= 64)
         return;
      idx = g_badaiPairN++;
      g_badaiPair[idx].base = base;
      g_badaiPair[idx].spikeN = 0;
     }
   if(g_badaiPair[idx].aktif)
      return;
   g_badaiPair[idx].aktif = true;
   g_badaiPair[idx].jamMulai = TimeCurrent();
   g_badaiPair[idx].jumlahSpike = spikeHit;
   g_badaiPair[idx].alasan = alasan;
   g_badaiPair[idx].lastSpikeJam = TimeCurrent();
   Print("BADAI_TERDETEKSI pair=", base,
         " jamMulai=", TimeToString(g_badaiPair[idx].jamMulai, TIME_DATE|TIME_SECONDS),
         " jumlahSpike=", IntegerToString(spikeHit), " alasan=", alasan,
         " - entry baru PAIR ini ditolak 1 jam (pair lain di kelas yang",
         " sama tetap boleh entry), posisi lama tetap dijaga",
         " (ratchet 70.11 + kunci spike 70.13 tetap jalan) (70.15)",
         " - badai per pair, bukan per kelas (70.23)");
  }

//--- STEP 70.23A: AUDIT BIAYA ASLI SEMUA PAIR (bukan AUS200 saja).
//--- 4 tanda error per pair:
//---   A: swapLong/swapShort = 0 tapi pips-nya bukan 0
//---   B: komisiPerLot = 0 tapi pips-nya bukan 0
//---   C: totalBiayaPips > 100 padahal spreadRata < 10 & komisi kecil
//---   D: swap dua-duanya 0 tapi total != spread + komisi
//--- Hasil dikirim ke NEXT (heartbeat auditBiaya) - kartu Audit Biaya.
string g_auditBiayaJson = "";

//--- STEP 70.24 (permintaan user): SATU FUNGSI BUILDER JSON rekap per
//--- kelas — jangan copy-paste per blok lagi (3x bug koma/quote sudah
//--- terjadi: excludeList, pairSupport lotKali, infoCKelas). Semua
//--- rekap kelas (scan/lewat/error/TM/C) lewat fungsi ini.
string KelasJsonBuat(const int &arr[])
{
   string s = "{";
   for(int k = 0; k < 7; k++)
     {
      if(k > 0)
         s += ",";
      s += StringFormat("\"%s\":%d", KelasNamaIdx(k), arr[k]);
     }
   return s + "}";
}

void AuditBiayaJalankan()
  {
   int cntK[7];
   int errK[7];
   int totalAll = 0;
   int errAll = 0;
   for(int k = 0; k < 7; k++)
     {
      cntK[k] = 0;
      errK[k] = 0;
     }
   MqlDateTime dtA;
   TimeToStruct(TimeCurrent(), dtA);
   bool rabuA = (dtA.day_of_week == 3);
   string errs = "[";
   int errN = 0;
   //--- STEP 70.24 (keputusan user): pair non-FULL (TM) BUKAN error.
   //--- CLOSEONLY/DISABLED = info dari broker, bukan kesalahan konversi
   //--- atau data hilang. Kalau TM dihitung error, audit selamanya
   //--- ADA_ERROR di akun mana pun (puluhan pair TRY dsb.) - error
   //--- beneran malah tidak kelihatan. TM masuk daftar info TERPISAH:
   //--- status tetap NORMAL, UI tampil di kotak kuning sendiri.
   int tmAll = 0;
   int tmK[7];
   string tmPair = "[";
   int tmN = 0;
   for(int tk = 0; tk < 7; tk++)
      tmK[tk] = 0;
   //--- STEP 70.24 lanjutan (keputusan user): tanda C = WARNING, bukan
   //--- error. C = swap asli broker memang mahal (terbukti dari data,
   //--- bukan salah konversi) — kalau C = ADA_ERROR, audit selamanya
   //--- ADA_ERROR (3 pair itu selalu mahal) & error beneran tidak
   //--- kelihatan. C masuk info terpisah; status 3 level:
   //--- NORMAL / ADA_WARNING (cuma C/TM) / ADA_ERROR (error beneran).
   int cAll = 0;
   int cK[7];
   string cPair = "[";
   int cN = 0;
   for(int ck0 = 0; ck0 < 7; ck0++)
      cK[ck0] = 0;
   //--- STEP 70.23A audit: LEWAT = pair kandidat yang TIDAK teraudit
   //--- (simbol tidak resolve - broker disable / tidak ada). Jangan
   //--- anggap NORMAL tanpa bukti: lewat dihitung & dilaporkan.
   int lewatN = 0;
   int lewatPerKelas[7];
   for(int lk = 0; lk < 7; lk++)
      lewatPerKelas[lk] = 0;
   string lewatPair = "[";
   for(int kIdx = 0; kIdx < 7; kIdx++)
     {
      int nPair = g_klsPairN21[kIdx];
      for(int i = 0; i < nPair; i++)
        {
         string base = g_klsPair21[kIdx][i];
         //--- STEP 70.24: excluded pair = NOL scan di audit juga —
         //--- tidak hitung biaya/skor/spike-nya (NEXT tampilkan dari
         //--- daftar exclude itu sendiri, bukan dari audit EA)
         if(PairExclude(base))
            continue;
         string symbol = ResolveSymbol(base);
         if(StringLen(symbol) == 0)
           {
            lewatN++;
            lewatPerKelas[kIdx]++;
            if(lewatN <= 20)
              {
               if(lewatN > 1)
                  lewatPair += ",";
               lewatPair += "{\"p\":\"" + base + "\",\"kelas\":\"" +
                            KelasNamaIdx(kIdx) + "\"}";
              }
            continue;
           }
         cntK[kIdx]++;
         totalAll++;
         //--- konversi BIAYA ASLI (rumus baru mode-aware per simbol)
         //--- STEP 70.23A audit (catatan 2): komponen pakai RETURN per
         //--- pair dari fungsi biaya (bukan global debug); global
         //--- g_biayaSpreadSah di-set oleh BiayaSpreadRata20Pips untuk
         //--- simbol ini (dipanggil di dalam CalcTotalBiayaPips)
         //--- STEP 70.24: TM = INFO terpisah, BUKAN error (keputusan
         //--- user). Masuk daftar infoTm; biaya pair ini tidak diaudit
         //--- (tidak bisa di-trade); errorN tidak naik.
         int tmA = TradeModePair(symbol);
         if(tmA != SYMBOL_TRADE_MODE_FULL)
           {
            tmAll++;
            tmK[kIdx]++;
            if(tmN < 20)
              {
               if(tmN > 0)
                  tmPair += ",";
               tmPair += "{\"p\":\"" + base + "\",\"kelas\":\"" + KelasNamaIdx(kIdx) +
                         "\",\"tradeMode\":" + IntegerToString(tmA) +
                         ",\"ket\":\"" + TradeModeNama(tmA) + "\"}";
               tmN++;
              }
            continue;
           }
         double spr = BiayaSpreadRata20Pips(symbol); // return per pair
         double komUsd = BiayaKomisiPips(symbol);    // return per pair
         double komPips = g_biayaKomisiPips;         // hasil BiayaKomisiPips simbol ini
         BiayaSwapPips(symbol);                      // isi sisi utk simbol INI
         double swL = g_biayaSwapLong;               // di-set BiayaSwapPips simbol ini
         double swS = g_biayaSwapShort;
         double swLp = g_biayaSwapLongPips;
         double swSp = g_biayaSwapShortPips;
         bool tandaE = !g_biayaSpreadSah; // simbol ini (pemanggilan terakhir)
         //--- STEP 70.23A: spread tak sah (bid/ask 0) dicatat terpisah,
         //--- itu data menunggu (pasar tutup), bukan error konversi
         double totalPips = CalcTotalBiayaPips(0, 1, rabuA, base); // audit: sisi termahal
         bool tandaA = (swL == 0.0 && MathAbs(swLp) > 0.0001) ||
                       (swS == 0.0 && MathAbs(swSp) > 0.0001);
         bool tandaB = (komUsd == 0.0 && MathAbs(komPips) > 0.0001);
         bool tandaC = (totalPips > 100.0 && spr < 10.0 && komUsd <= 10.0);
         bool tandaD = (swL == 0.0 && swS == 0.0 &&
                        MathAbs(totalPips - (spr + komPips)) > 0.01);
         //--- STEP 70.24 lanjutan (keputusan user): error beneran =
         //--- konversi salah / data hilang / gate rusak (A/B/D);
         //--- tanda C = WARNING (biaya menginap mahal swap asli broker,
         //--- terbukti dari data) -> info terpisah, bukan ADA_ERROR.
         bool errBnr = (tandaA || tandaB || tandaD);
         if((errBnr || tandaC) && !tandaE)
           {
            if(errBnr)
              {
               errK[kIdx]++;
               errAll++;
               if(errN < 64)
                 {
                  if(errN > 0)
                     errs += ",";
                  errs += "{\"p\":\"" + base + "\",\"kelas\":\"" + KelasNamaIdx(kIdx) +
                          "\",\"spreadRata\":" + DoubleToString(spr, 2) +
                          ",\"komisiPips\":" + DoubleToString(komPips, 2) +
                          ",\"komisiSumber\":" + IntegerToString(g_komisiSumberTerakhir) +
                          ",\"swapLongPips\":" + DoubleToString(swLp, 2) +
                          ",\"swapShortPips\":" + DoubleToString(swSp, 2) +
                          ",\"totalPips\":" + DoubleToString(totalPips, 2) +
                          ",\"tanda\": [" +
                          (tandaA ? "\"A\"" : "") +
                          (tandaB ? (tandaA ? ",\"B\"" : "\"B\"") : "") +
                          (tandaD ? (tandaA || tandaB ? ",\"D\"" : "\"D\"") : "") +
                          (tandaC ? (tandaA || tandaB || tandaD ? ",\"C\"" : "\"C\"") : "") +
                          "]}";
                  errN++;
                 }
              }
            else
              {
               cAll++;
               cK[kIdx]++;
               if(cN < 20)
                 {
                  if(cN > 0)
                     cPair += ",";
                  cPair += "{\"p\":\"" + base + "\",\"kelas\":\"" + KelasNamaIdx(kIdx) +
                           "\",\"totalPips\":" + DoubleToString(totalPips, 2) +
                           ",\"ket\":\"biaya menginap mahal (swap asli broker)\"}";
                  cN++;
                 }
              }
           }
        }
     }
   errs += "]";
   //--- daftar lewat (maks 20) + jumlah + per kelas
   lewatPair += "]";
   string lewatKelas = KelasJsonBuat(lewatPerKelas);
   string counts = KelasJsonBuat(cntK);
   string errKs = KelasJsonBuat(errK);
   //--- STEP 70.24: rekap info TM per kelas
   string tmKelasJson = KelasJsonBuat(tmK);
   tmPair += "]";
   //--- STEP 70.24: rekap info tanda C (WARNING) per kelas
   string cKelasJson = KelasJsonBuat(cK);
   cPair += "]";
   g_auditBiayaJson = "{\"jam\":\"" + TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS) +
                       "\",\"scan\":" + counts +
                       ",\"errorPerKelas\":" + errKs +
                       ",\"total\":" + IntegerToString(totalAll) +
                       ",\"lewat\":" + lewatKelas +
                       ",\"lewatN\":" + IntegerToString(lewatN) +
                       ",\"lewatPair\":" + lewatPair +
                       //--- STEP 70.24: info trade mode TERPISAH dari error
                       ",\"infoTmN\":" + IntegerToString(tmAll) +
                       ",\"infoTmKelas\":" + tmKelasJson +
                       ",\"infoTmPair\":" + tmPair +
                       //--- STEP 70.24: tanda C = WARNING (info terpisah)
                       ",\"infoCN\":" + IntegerToString(cAll) +
                       ",\"infoCKelas\":" + cKelasJson +
                       ",\"infoCPair\":" + cPair +
                       ",\"errorN\":" + IntegerToString(errAll) +
                       //--- status 3 level (keputusan user): ADA_ERROR hanya
                       //--- error beneran (A/B/D); C + TM = ADA_WARNING
                       ",\"status\":\"" +
                       (errAll > 0 ? "ADA_ERROR"
                       : (tmAll > 0 || cAll > 0) ? "ADA_WARNING"
                       : "NORMAL") + "\"" +
                       ",\"errors\":" + errs + "}";
   Print("AUDIT_BIAYA: ", IntegerToString(totalAll), " pair diperiksa, ",
         IntegerToString(lewatN), " pair lewat (simbol tidak resolve)",
         " (tanda A/B/C/D) - ", IntegerToString(errAll), " pair kena tanda",
         (errAll > 0 ? " - ADA_ERROR (70.24)"
         : (cAll > 0 ? " - ADA_WARNING (biaya mahal C: " + IntegerToString(cAll) + " pair)"
         : " - NORMAL (70.23A)")));
  }

bool BadaiPairAktif(const string base)
  {
   int idx = BadaiPairIdx(base);
   return (idx >= 0 && g_badaiPair[idx].aktif);
  }

void BadaiSpikeTambah(const string base)
  {
   //--- catat spike PER PAIR; 3 spike pair ini dalam 1 jam ->
   //--- badai pair ini saja (70.23 Tahap 5)
   if(StringLen(base) == 0)
      return;
   int idx = BadaiPairIdx(base);
   if(idx < 0)
     {
      if(g_badaiPairN >= 64)
         return;
      idx = g_badaiPairN++;
      g_badaiPair[idx].base = base;
      g_badaiPair[idx].aktif = false;
      g_badaiPair[idx].jamMulai = 0;
      g_badaiPair[idx].jumlahSpike = 0;
      g_badaiPair[idx].spikeN = 0;
     }
   datetime now = TimeCurrent();
   if(g_badaiPair[idx].spikeN < 8)
      g_badaiPair[idx].spikeJam[g_badaiPair[idx].spikeN] = now;
   else
     {
      int oldest = 0;
      for(int i = 1; i < 8; i++)
         if(g_badaiPair[idx].spikeJam[i] < g_badaiPair[idx].spikeJam[oldest])
            oldest = i;
      g_badaiPair[idx].spikeJam[oldest] = now;
     }
   if(g_badaiPair[idx].spikeN < 8)
      g_badaiPair[idx].spikeN++;
   int hitJam = 0;
   for(int j = 0; j < 8; j++)
      if(g_badaiPair[idx].spikeJam[j] > 0 && now - g_badaiPair[idx].spikeJam[j] <= 3600)
         hitJam++;
   if(!g_badaiPair[idx].aktif && hitJam >= 3)
      BadaiPairMulai(base, "SPIKE_3_JAM (" + IntegerToString(hitJam) +
                     " spike pair ini dalam 1 jam)", hitJam);
   if(g_badaiPair[idx].aktif)
     {
      g_badaiPair[idx].lastSpikeJam = now;
      g_badaiPair[idx].jumlahSpike++;
     }
   //--- cincin 5 menit (utk aturan 3 pair bersamaan, per daftar pair)
   int ridx = g_sp5mN % 16;
   g_sp5mPair[ridx] = base;
   g_sp5mJam[ridx] = now;
   g_sp5mN++;
  }

void BadaiNewsHigh()
  {
   //--- news HIGH: NewsGate per pair sudah jeda entry pair terkait
   //--- (HIGH 60 menit, aturan anti bocor tetap). Fungsi ini hanya
   //--- catat + log, BUKAN kunci kelas (70.23 Tahap 5).
   if(g_newsHighN < 8)
      g_newsHighJam[g_newsHighN] = TimeCurrent();
   else
     {
      int oldest = 0;
      for(int i = 1; i < 8; i++)
         if(g_newsHighJam[i] < g_newsHighJam[oldest])
            oldest = i;
      g_newsHighJam[oldest] = TimeCurrent();
     }
   if(g_newsHighN < 100)
      g_newsHighN++;
   Print("BADAI_NEWS_HIGH: berita HIGH tercatat - jeda entry lewat",
         " NewsGate per pair (HIGH 60 menit), bukan kunci kelas (70.23)");
  }

void BadaiLogJeda(string base, string ket)
  {
   int slot = -1;
   for(int i = 0; i < 32; i++)
      if(g_badaiLogPair[i] == base)
        {
         slot = i;
         break;
        }
   if(slot < 0)
      for(int k = 0; k < 32; k++)
         if(StringLen(g_badaiLogPair[k]) == 0)
           {
            slot = k;
            break;
           }
   if(slot < 0)
      slot = 0;
   g_badaiLogPair[slot] = base;
   datetime now = TimeCurrent();
   if(now - g_badaiLogJam[slot] < 60)
      return;
   g_badaiLogJam[slot] = now;
   Print(ket, ": entry baru ditolak - mode badai aktif, posisi lama",
         " tetap dijaga dengan ratchet 70.11 + kunci spike 70.13 (70.15)");
  }

bool BadaiTolakEntry(string base, string &ketLog)
  {
   //--- 70.23 Tahap 5: badai PER PAIR — pair yang spike saja, bukan
   //--- kelasnya, bukan semua pair USD. Pair lain tetap boleh entry.
   if(BadaiPairAktif(base))
     {
      ketLog = "BADAI_JEDA_" + base;
      return true;
     }
   if(g_safeModeBadai)
     {
      ketLog = "SAFE_MODE_BADAI_" + base;
      return true;
     }
   return false;
  }

void BadaiEvalPerBar()
  {
   datetime now = TimeCurrent();
   //--- pemicu 2: ATR bar H1 > 3x ATR14 H1 -> badai PAIR itu saja

//--- STEP 71.4: reset status lot per bar evaluasi
LotStatusReset71();
   for(int ci = 0; ci < g_kandidatN; ci++)
     {
      string base = g_kandidat[ci];
      string symbol = ResolveSymbol(base);
      if(symbol == "")
         continue;
      if(BadaiPairAktif(base))
         continue;
      double pipA = GetPipSize(symbol);
      double h1 = iHigh(symbol, PERIOD_H1, 0);
      double l1 = iLow(symbol, PERIOD_H1, 0);
      if(pipA <= 0.0 || h1 <= 0.0 || l1 <= 0.0)
         continue;
      double atrH1 = BadaiAtrH1(base);
      if(atrH1 <= 0.0)
         continue;
      double rangePips = (h1 - l1) / pipA;
      double atrPips = atrH1 / pipA;
      if(rangePips > 3.0 * atrPips)
         BadaiPairMulai(base,
                        "ATR_H1>3xATR14 (" + base + ": " +
                        DoubleToString(rangePips, 1) + " pips vs ATR14 " +
                        DoubleToString(atrPips, 1) + " pips)", 0);
     }
   //--- pemicu 3: 3 pair atau lebih spike bersamaan dalam 5 menit ->
   //--- kunci pair-pair ITU saja (bukan kelas, bukan semua USD)
   int n5m = 0;
   string pairs5m[16];
   for(int i3 = 0; i3 < 16 && i3 < g_sp5mN; i3++)
      if(StringLen(g_sp5mPair[i3]) > 0 && now - g_sp5mJam[i3] <= 300)
        {
         bool ada = false;
         for(int x = 0; x < n5m; x++)
            if(pairs5m[x] == g_sp5mPair[i3])
              {
               ada = true;
               break;
              }
         if(!ada)
           {
            pairs5m[n5m] = g_sp5mPair[i3];
            n5m++;
           }
        }
   if(n5m >= 3)
      for(int y = 0; y < n5m; y++)
         if(!BadaiPairAktif(pairs5m[y]))
            BadaiPairMulai(pairs5m[y],
                           "PAIR_SPIKE_5MENIT (" + IntegerToString(n5m) +
                           " pair bersamaan dalam 5 menit - pair-pair itu saja)",
                           0);
   //--- pemicu news HIGH: NewsGate per pair (HIGH 60 menit) — bukan
   //--- kunci kelas (70.23 Tahap 5)
   //--- SAFE_MODE: DD hari > 2.0% saat ada badai pair (pagar tetap)
   if(!g_safeModeBadai && g_dayStartEquity > 0.0)
     {
      bool badaiAda = false;
      for(int p2 = 0; p2 < g_badaiPairN; p2++)
         if(g_badaiPair[p2].aktif)
            badaiAda = true;
      double ddHari = MathMax(0.0, (g_dayStartEquity -
                             AccountInfoDouble(ACCOUNT_EQUITY)) /
                             g_dayStartEquity * 100.0);
      if(badaiAda && ddHari > 2.0)
        {
         g_safeModeBadai = true;
         g_safeModeHari = now - (now % 86400);
         Print("SAFE_MODE_BADAI: drawdown hari ",
               DoubleToString(ddHari, 2), "% > 2.0% saat badai - tanpa",
               " entry baru sampai ganti hari, posisi lama tetap dijaga (70.15)");
        }
     }
   //--- selesai: 1 jam tanpa spike baru -> BADAI_SELESAI pair itu,
   //--- lot trade pertama pasca badai PAIR itu -50%
   for(int p3 = 0; p3 < g_badaiPairN; p3++)
     {
      if(!g_badaiPair[p3].aktif)
         continue;
      if(now - g_badaiPair[p3].jamMulai < 3600)
         continue;
      if(now - g_badaiPair[p3].lastSpikeJam < 3600)
         continue;
      int durasiMenit = int((now - g_badaiPair[p3].jamMulai) / 60);
      Print("BADAI_SELESAI pair=", g_badaiPair[p3].base,
            " durasi=", IntegerToString(durasiMenit), " menit",
            " jumlahSpike=", IntegerToString(g_badaiPair[p3].jumlahSpike),
            " alasanAwal=", g_badaiPair[p3].alasan,
            " - mode badai pair selesai otomatis, lot trade pertama",
            " pair ini -50% (70.15)");
      g_badaiPair[p3].aktif = false;
      g_badaiPair[p3].jamSelesai = now; // 71.7: catat rilis aktual
      BadaiLotSet(g_badaiPair[p3].base);
     }
  }

string BadaiStatusJson()
  {
   bool aktifAny = g_safeModeBadai;
   datetime jamMulai = 0;
   int spikeN = 0;
   string alasan = "";
   string pairList = "[";
   int pairN = 0;
   for(int p = 0; p < g_badaiPairN; p++)
     {
      if(!g_badaiPair[p].aktif)
         continue;
      aktifAny = true;
      if(pairN > 0)
         pairList += ",";
      pairList += "{\"p\":\"" + g_badaiPair[p].base + "\",\"jamMulai\":\"" +
                  TimeToString(g_badaiPair[p].jamMulai, TIME_DATE|TIME_SECONDS) +
                  "\",\"jumlahSpike\":" + IntegerToString(g_badaiPair[p].jumlahSpike) +
                  ",\"alasan\":\"" + g_badaiPair[p].alasan + "\",\"jamSelesai\":\"" +
                  TimeToString((g_badaiPair[p].jamSelesai > 0 ?
                                g_badaiPair[p].jamSelesai :
                                g_badaiPair[p].jamMulai + 3600), TIME_DATE|TIME_SECONDS) +
                  // 71.7: jamSelesai aktual bila early release / auto release sudah tercatat
                  "\"}";
      pairN++;
      if(jamMulai == 0 || g_badaiPair[p].jamMulai > jamMulai)
        {
         jamMulai = g_badaiPair[p].jamMulai;
         spikeN = g_badaiPair[p].jumlahSpike;
         alasan = g_badaiPair[p].alasan;
        }
     }
   pairList += "]";
   string j = "{\"aktif\":" + (aktifAny ? "true" : "false");
   j += ",\"jamMulai\":\"" +
        (jamMulai > 0 ? TimeToString(jamMulai, TIME_DATE|TIME_SECONDS) : "") + "\"";
   j += ",\"jumlahSpike\":" + IntegerToString(spikeN);
   j += ",\"alasan\":\"" + alasan + "\"";
   j += ",\"pair\":" + pairList;
   j += ",\"usd\":" + (aktifAny ? "true" : "false"); // arah USD ada di alasan per pair
   //--- STEP 71.5: safeMode = badai (70.15) ATAU koneksi heartbeat
   //--- gagal 3x (SafeMode.mqh) — NEXT tampil apa adanya
   j += ",\"safeMode\":" + ((g_safeModeBadai || SafeModeHbAktif()) ? "true" : "false");
   j += ",\"safeModeKoneksi\":" + (SafeModeHbAktif() ? "true" : "false");
   j += ",\"safeModeAlasan\":\"" + SafeModeHbAlasan() + "\"";
   j += "}";
   return j;
  }

//+------------------------------------------------------------------+
//| EARLY RELEASE (71.7): per pair aktif — minimal badaiEarlyBarMin  |
//| bar berlalu, spread kembali normal, range bar menyusut -> buka.  |
//+------------------------------------------------------------------+
void BadaiEarlyReleaseCek(const STBAYU01Config &cfg)
  {
   for(int i = 0; i < g_badaiPairN; i++)
     {
      if(!g_badaiPair[i].aktif)
         continue;
      string baseE = g_badaiPair[i].base;
      string symE = ResolveSymbol(baseE);
      if(symE == "")
         continue;
      long barSejak = (long)((TimeCurrent() - g_badaiPair[i].jamMulai) /
                             PeriodSeconds(PERIOD_CURRENT));
      if(barSejak < (long)cfg.badaiEarlyBarMin)
         continue; // belum minimal 1 bar pasca spike
      double pipE = GetPipSize(symE);
      if(pipE <= 0.0)
         continue;
      double sprE = GetSpreadPips(symE);
      double rataE = SpreadRata20BarPips(symE, pipE);
      if(rataE <= 0.0)
         continue; // rata belum terbentuk - jangan rilis dini (jujur)
      if(sprE > cfg.spreadNormalKali * rataE)
         continue; // spread belum normal
      double atrE = BadaiAtrH1(baseE);
      if(atrE <= 0.0)
         continue; // ATR belum siap - jangan rilis dini (jujur)
      double hi1 = iHigh(symE, PERIOD_H1, 1);
      double lo1 = iLow(symE, PERIOD_H1, 1);
      double rangeBar = hi1 - lo1;
      if(rangeBar >= cfg.rangeNormalAtr * atrE)
         continue; // range belum menyusut
      g_badaiPair[i].aktif = false;
      g_badaiPair[i].jamSelesai = TimeCurrent();
      Print("BADAI_EARLY_RELEASE_", baseE, ": bar sejak spike=", barSejak,
            " (>= ", cfg.badaiEarlyBarMin, "), spread ",
            DoubleToString(sprE, 2), " <= ",
            DoubleToString(cfg.spreadNormalKali, 1), "x rata ",
            DoubleToString(rataE, 2), ", range bar ",
            DoubleToString(rangeBar / pipE, 1), " pips < ",
            DoubleToString(cfg.rangeNormalAtr, 1), "x ATR14 (",
            DoubleToString(atrE / pipE, 1), " pips) - kunci dibuka lebih",
            " awal sebelum 1 jam selesai (71.7)");
     }
  }

#endif // BADAI_SPIKE_MQH_717
