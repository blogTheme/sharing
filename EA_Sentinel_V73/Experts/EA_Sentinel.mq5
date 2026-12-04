//+------------------------------------------------------------------+
//| EA_Sentinel.mq5 — STEP 69.2: URUTAN OnTick STBAYU01 (a-h, tidak  |
//| dibalik):                                                        |
//| a KILL SWITCH (poll /api/kill tiap 5 detik; KILLED -> return)    |
//| b Heartbeat kalau waktunya (isKilled, equity, balance, floating, |
//|   magic 1101 — dari StrategyConfig)                              |
//| c NewsGate: BLACKOUT +-30 menit (blackoutMinutes config) =       |
//|   batalkan ENTRY BARU, exit tetap jalan; log NEWSGATE_BLACKOUT   |
//| d ExitManager: Step Trailing 51 pips (stepPips), Fakeout Cut     |
//|   (cooldown), TP 0 = RUNNER, SL max 60 pips (slPips), Daily Hard |
//|   Stop 3% (dailyMaxLossPercent)                                  |
//| e RiskManager: max 4 posisi, DHS internal 2.6% + pagar luar      |
//|   3.0% (dailyHardStopOuter), risk 0.65% (riskPercent) — 69.11    |
//|   (riskPercent); biaya tetap+overnight+Rabu masuk hitungan;      |
//|   langgar -> tolak entry, log RISK_BLOCK                         |
//| f STBAYU01Entry: EMA 50/200, RSI 14 (BUY 50-70, SELL 30-49),     |
//|   Volume 1.5x avg 20, RR min 1:1.5, Buffer 3 pips, Cooldown      |
//|   1 bar setelah Fakeout Cut (semua dari StrategyConfig)          |
//| g LotCalculator: MIN(risk, margin, daily), floor ke              |
//|   VOLUME_STEP, biaya masuk risiko efektif; < MinLot -> SKIP,     |
//|   log LOT_SKIP                                                   |
//| h SymbolResolver: pair tidak ada di broker -> SKIP, log          |
//|   PAIR_TIDAK_ADA, EA TIDAK stop; suffix dideteksi dari           |
//|   Symbol + SymbolsTotal (tanpa hardcode suffix)                  |
//| Semua angka dari StrategyConfig (SATU SUMBER): magic 1101,       |
//| maks 4 posisi, daily internal 2.6% / luar 3.0%, SL 60 pips,      |
//| risk 0.65%, step 51 (STEP 69.11), buffer 3, vol 1.5x/avg 20,     |
//| buffer 3, volume 1.5x/avg 20, RR 1.5, blackout 30, biaya 3/1/3.  |
//| Specs (PipSize, StopLevel, FreezeLevel, MinLot, MaxLot, StepLot, |
//| Contract, TickValue, TickSize, spread) dari SymbolInfo +         |
//| Ask/Bid asli (resolver 67.2) — bukan angka tetap.                |
//| STEP 69.0/69.1: kill switch + AKTIFKAN LAGI dipertahankan;       |
//| strategi lama diarsip (69.1) — wire STBAYU01 saja.               |
//| Heartbeat/log ke NEXT; kalau NEXT OFF -> autopilot tetap jalan   |
//| pakai config lokal (fallback lokal, sesuai spec).                |
//| STEP 69.8: heartbeat kirim goodPairs (saran pair ASLI, dihitung  |
//| dari modul yang SAMA dengan a-h; kosong = array [], bukan contoh |
//| jurnal trade kirim resultR (profit/risiko asli, satuan R) dan    |
//| newsAtEntry ("TIDAK ADA BERITA" bila tidak ada berita).          |
//+------------------------------------------------------------------+
#property copyright "STBAYU01"
#property version   "2.15"
#property strict

#include <Strategies/StrategyConfig.mqh>   // 67.1
#include <SymbolResolver.mqh>              // 67.2 (root — suffix hasil deteksi)
#include <LotCalculator.mqh>               // 67.3
#include <MarginGuard.mqh> // 71.4: validasi margin riil + stops level
#include <SafeMode.mqh> // 71.5: SAFE_MODE HANYA heartbeat gagal 3x
#include <STBAYU01Entry.mqh>               // 67.5
#include <Setup/StrukturSR.mqh> // 71.6: S/R 50-bar + tipe Breakout/Bounce (Jalur A)
#include <Setup/TrenFilter.mqh> // 71.6: arah tren EMA50 vs EMA200
#include <Setup/PullbackTrend.mqh> // 71.6: Jalur B Trend Pullback (dual-setup)
#include <ExitManager.mqh>                 // 67.6
#include <RiskManager.mqh>                 // 67.7
#include <NewsGate.mqh>                    // 67.8
#include <Sentinel/CurrencyConverter.mqh>  // FIX 67.2 (early return + inverse suffix + fallback 1.0)
#include <Simbol/AkunDeteksi.mqh> // STEP 71.2: tipe akun CENT/STANDARD dari data broker (tanpa hitung lot)

//--- jembatan: SymbolHelper (dep CurrencyConverter) memanggil
//--- AutoFixSymbol -> diarahkan ke resolver baru 67.2 (satu sumber)
string AutoFixSymbol(const string base)
  {
   return ResolveSymbol(base);
  }

//--- input EA
input string NEXT_URL      = "http://127.0.0.1:3000"; // NEXT API
input string EA_API_TOKEN  = "";                      // kosong = AUTO dari EA_TOKEN.txt
input bool   AUTOPILOT     = true;                    // Autopilot ON/OFF
input int TESTER_MODE_KELAS = 0; // TESTER 70.14+70.19: 0=Semua(127); 1 Forex; 2 Metal; 4 Crypto; 8 Stock; 16 Energi; 32 Indeks; 64 Lainnya; kombinasi; 31=Semua lama; 127=Semua

//--- state
STBAYU01Config g_cfg;
string   g_base            = "";
string   g_symbol          = "";
datetime g_lastBarTime     = 0;
double   g_dayStartEquity  = 0.0;
long     g_dayStamp        = 0;

datetime g_lastFakeoutTime = 0;
int      g_hbFail          = 0;
string   g_token           = "";
//--- STEP 69.15: MODE TESTER — EA trade pakai config lokal SAJA,
//--- tanpa heartbeat/kill/command/jurnal ke NEXT (tester trade tanpa NEXT)
bool g_isTester = false;
//--- STEP 22.8: command KILL/START dari tombol KILL SWITCH Next.
//--- g_cmdSeq = seq terakhir yang sudah dilihat; -1 = belum kalibrasi
//--- (poll pertama hanya majukan seq — command lama tidak dieksekusi).
//--- g_statusOverride = "" (normal) | "KILLED" (kill switch ditekan).
long     g_cmdSeq          = -1;
string   g_statusOverride  = "";
//--- STEP 22.8 (spec user): kill status di-poll dari /api/kill tiap 5s
bool     g_killSwitchActive = false;
datetime g_lastKillCheck    = 0;
datetime g_lastExcludeVersiCek = 0; // 70.24: throttle cek versi exclude 10 detik
int      g_pollTick        = 0;
datetime g_lastFakeoutPrint= 0;
datetime g_lastPairWarn    = 0; // throttle log PAIR_TIDAK_ADA (STEP 69.0)
datetime g_lastHbSent      = 0; // throttle heartbeat 1 detik (STEP 69.2: langkah b)
//--- STEP 69.11: flag tutup darurat — loss harian mencapai INTERNAL
//--- (dailyMaxLossPercent dari config) -> semua posisi ditutup serentak
//--- (CloseAllEmergency), entry baru ditutup SAMPAI HARI BARU atau
//--- AKTIFKAN LAGI (kalau KILL SWITCH aktif). Direset saat rollover hari.
bool     g_emergencyStopSampaiHariBaru = false;
//--- STEP 69.2: estimasi malam menginap utk BIAYA rencana entry.
//--- TP 0 = Runner (nyaris pasti menginap >= 1 malam) -> konservatif.
//--- Bukan jadwal hardcode: Rabu (triple swap) dihitung dari
//--- TimeCurrent() runtime, bukan angka hari tulis tangan.
//--- STEP 70.23A audit (Bug 5B): entry = jumlahMalam 0 — trade yang
//--- tutup di hari yang sama tidak bayar swap; worst case menginap
//--- (1 malam) tetap dipakai AUDIT biaya, bukan di rencana entry.
#define EST_MALAM_RENCANA 0

//--- STEP 69.8: cache goodPairs utk heartbeat (dihitung 1x per bar
//--- dari sinyal asli; heartbeat tiap 1 detik kirim cache ini).
//--- "[]" = tidak ada pair yang lolos (jujur, bukan pair contoh).
string   g_goodPairsJson   = "[]";

//--- STEP 21.0: data jurnal per posisi (ring kecil, dipakai saat close)
//--- riskUsd = riskPercent% x equity SAAT ENTRY; newsAtEntry = label
//--- dari NewsAtEntryLabel (NewsGate). Tanpa angka karangan.
#define STBAYU01_MAX_TRACK 16
long     g_trkPos[STBAYU01_MAX_TRACK];     // position id (ticket order)
double   g_trkRisk[STBAYU01_MAX_TRACK];    // risiko USD saat entry
double   g_trkSL[STBAYU01_MAX_TRACK];      // SL awal saat entry
string   g_trkNews[STBAYU01_MAX_TRACK];    // "IMPACT|Judul" / "NONE"
datetime g_trkTime[STBAYU01_MAX_TRACK];    // waktu entry
int      g_trkHead = 0;
//--- pending utk order berikutnya (diisi OnTick sebelum OrderSend)
double   g_pendingRiskUsd = 0.0;
string   g_pendingNews    = "NONE";
//--- V73: risiko USD per 1.0 lot (dari OrderCalcProfit entry->SL) dan SL
//--- awal order yang sedang dikirim. Risiko jurnal = riskPerLot x volume
//--- deal IN yang BENAR-BENAR terisi (partial fill ikut terhitung benar).
double   g_pendingRiskPerLot = 0.0;
double   g_pendingSL         = 0.0;
//--- V73 MULTI-PAIR: konteks jurnal PER ORDER (kunci = ticket order).
//--- OnTradeTransaction baru diproses SETELAH loop entry selesai; bila 1
//--- bar mengirim order beberapa pair, variabel g_pending* hanya berisi
//--- pair TERAKHIR -> risiko/SL/berita pair lain salah. Antrian ini
//--- mencocokkan deal ke order aslinya lewat DEAL_ORDER.
#define V73_PND_MAX 32
ulong    g_pndOrder[V73_PND_MAX];
double   g_pndRiskPerLot[V73_PND_MAX];
double   g_pndRiskUsd[V73_PND_MAX];
double   g_pndSL[V73_PND_MAX];
string   g_pndNews[V73_PND_MAX];
int      g_pndHead = 0;

//--- STEP 69.13: PAIR DINAMIS — kandidat hasil scan SEMUA pair broker
//--- (ScanPairKandidat, SymbolResolver); bukan lagi 3 pair config.
//--- pairsBase hanya CONTOH AWAL (kurs/label), bukan batas trade.
#define STBAYU01_MAX_KANDIDAT 256 // 70.19: scan dua tahap - kelas kecil (forex/metal/crypto/energi/indeks/lainnya) dulu, saham sesudahnya; top 4 aktif tetap dari skor
string   g_kandidat[STBAYU01_MAX_KANDIDAT]; // pair BASE tanpa suffix
int      g_kandidatN = 0;                   // jumlah kandidat lolos saring
int      g_pairsScanned = 0;                // jumlah simbol yang diperiksa
//--- STEP 71.4: status sizing lot per kandidat (dipakai ulang dari
//--- LotCalculator 67.3 — SATU rumus; statusnya utk Heartbeat agar
//--- NEXT tampil MODAL_KURANG dgn alasan, bukan dipaksa entry)
#define STBAYU01_MAX_LOTSTATUS 64
string g_lotStatusBase71[STBAYU01_MAX_LOTSTATUS]; // pair BASE
string g_lotStatusNama71[STBAYU01_MAX_LOTSTATUS]; // LOT_OK/MODAL_KURANG/...
string g_lotStatusAlasan71[STBAYU01_MAX_LOTSTATUS]; // alasan jelas
int g_lotStatusN71 = 0;

void LotStatusReset71()
  {
   g_lotStatusN71 = 0;
  }

void LotStatusTambah71(string base71, string nama71, string alasan71)
  {
   for(int i71 = 0; i71 < g_lotStatusN71; i71++)
      if(g_lotStatusBase71[i71] == base71)
        {
         g_lotStatusNama71[i71] = nama71;
         g_lotStatusAlasan71[i71] = alasan71;
         return;
        }
   if(g_lotStatusN71 < STBAYU01_MAX_LOTSTATUS)
     {
      g_lotStatusBase71[g_lotStatusN71] = base71;
      g_lotStatusNama71[g_lotStatusN71] = nama71;
      g_lotStatusAlasan71[g_lotStatusN71] = alasan71;
      g_lotStatusN71++;
     }
  }
datetime g_fakeoutPair[STBAYU01_MAX_KANDIDAT]; // cooldown fakeout PER PAIR
//--- STEP 70.12: level fakeout + arah trap per pair (cooldown
//--- 3 bar berakhir lebih awal bila tutup bar keluar level)
double g_fakeoutLevel[STBAYU01_MAX_KANDIDAT];
bool g_fakeoutTrapBuy[STBAYU01_MAX_KANDIDAT];
//--- cari index kandidat (-1 = tidak ada)
int KandidatIndex(string base)
  {
   for(int i = 0; i < g_kandidatN; i++)
      if(g_kandidat[i] == base)
         return i;
   return -1;
  }
//--- cooldown fakeout PER PAIR (dipakai CheckSTBAYU01Entry)
datetime FakeoutFor(string base)
  {
   int i = KandidatIndex(base);
   return (i >= 0) ? g_fakeoutPair[i] : 0;
  }
void SetFakeout(string base, datetime t, double level = 0.0, bool trapBuy = false)
  {
   int i = KandidatIndex(base);
   if(i >= 0)
     {
      g_fakeoutPair[i] = t;
      g_fakeoutLevel[i] = level;
      g_fakeoutTrapBuy[i] = trapBuy;
     }
  }
double FakeoutLevelFor(string base)
  {
   int i = KandidatIndex(base);
   return (i >= 0) ? g_fakeoutLevel[i] : 0.0;
  }
bool FakeoutTrapBuyFor(string base)
  {
   int i = KandidatIndex(base);
   return (i >= 0) ? g_fakeoutTrapBuy[i] : false;
  }
  
//--- STEP 70.13 (INFOSAYA): STATE SPIKE TAJAM PER PAIR
string g_spBase[STBAYU01_MAX_KANDIDAT];
int g_spN = 0;
int g_spJedaBar[STBAYU01_MAX_KANDIDAT]; // sisa bar jeda entry (spike, 3 bar)
datetime g_spJamSampai[STBAYU01_MAX_KANDIDAT]; // jeda 1 jam (slippage/spread spike)
bool g_spLotHalf[STBAYU01_MAX_KANDIDAT]; // lot trade berikutnya pair itu -50%
datetime g_spGapSampai[STBAYU01_MAX_KANDIDAT]; // gap Senin: jeda entry 30 menit
bool g_spJedaPrinted[STBAYU01_MAX_KANDIDAT]; // log SPIKE_JEDA 1x per kejadian
bool g_spTundaNews[STBAYU01_MAX_KANDIDAT]; // spike saat blackout -> 3 bar SETELAH blackout
//--- status spike terakhir (kirim heartbeat NEXT - data asli)
string g_spLastPair = "";
string g_spLastKet = "";
datetime g_spLastJam = 0;
//--- buffer korelasi spike USD (window 5 menit, 70.13 poin 7)
datetime g_usdSpkJam[8];
int g_usdSpkDir[8];
int g_usdSpkN = 0;

void SpLastSet(const string base, const string ket)
  {
   g_spLastPair = base;
   g_spLastKet = ket;
   g_spLastJam = TimeCurrent();
  }

int SpIdxEnsure(const string base)
  {
   for(int i = 0; i < g_spN; i++)
      if(g_spBase[i] == base)
         return i;
   if(g_spN < STBAYU01_MAX_KANDIDAT)
     {
      g_spBase[g_spN] = base;
      g_spN++;
      return g_spN - 1;
     }
   return -1;
  }

//--- sisa bar jeda berkurang tiap bar baru
void SpBarBaru()
  {
   for(int i = 0; i < g_spN; i++)
      if(g_spJedaBar[i] > 0)
         g_spJedaBar[i]--;
  }

//--- deteksi spike SEMUA kandidat 1x per bar (70.13):
//--- tolak entry pair yang spike 3 bar; pair lain tetap jalan;
//--- spike saat blackout NewsGate -> jeda mulai SETELAH blackout;
//--- gap Senin > 60 pips forex / 10 USD gold -> jeda 30 menit;
//--- >= 2 pair searah USD dalam 5 menit -> jeda 3 bar pair USD.
//--- STEP 70.23 Tahap 5: BADAI PER PAIR (lihat blok di bawah)
bool     g_badaiUsdAktif = false;
int      g_badaiUsdSpikeN = 0;
bool     g_safeModeBadai = false;
datetime g_safeModeHari = 0;
string   g_sp5mPair[16];
datetime g_sp5mJam[16];
int      g_sp5mN = 0;
datetime g_newsHighJam[8];
int      g_newsHighN = 0;
bool     g_newsBlackoutLama = false;
//--- STEP 71.7: hasil NewsTingkatTerapkan per bar (NewsGateTingkat.mqh)
bool g_newsBlok71 = false;
double g_newsFaktorLot71 = 1.0;
string g_newsKet71 = "";

string KelasNamaIdx(int k)
  {
   if(k == 0)
      return "FOREX";
   if(k == 1)
      return "METAL";
   if(k == 2)
      return "CRYPTO";
   if(k == 4)
      return "ENERGI";
   if(k == 5)
      return "INDEKS"; // 70.19
   if(k == 6)
      return "LAINNYA"; // 70.19
   return "STOCK";
  }

#include <Filter/BadaiSpike.mqh> // 71.7: BADAI per pair + EARLY RELEASE (badai pindah file)
#include <Filter/NewsGateTingkat.mqh> // 71.7: HIGH blok / MEDIUM potong lot / LOW warning
#include <Filter/KorelasiPearson.mqh> // 71.7: korelasi Pearson vs posisi terbuka
#include <SL/SlRatchet.mqh> // 71.9: SATU penjaga ratchet SL (BUY naik/SELL turun saja)
#include <SL/ShadowSl.mqh> // 71.9: SL bayangan satu sumber + gerbang tutup bar
#include <Exit/TrailingExit.mqh> // 71.9: kunci modal + trailing RUNNER per tutup bar


void SpDeteksiSemua(const bool blackout)
  {
   if(!blackout)
     {
      for(int i = 0; i < g_spN; i++)
         if(g_spTundaNews[i])
           {
            g_spTundaNews[i] = false;
            g_spJedaBar[i] = 3;
            g_spJedaPrinted[i] = false;
            Print("SPIKE_JEDA_3BAR_", g_spBase[i],
                  ": jeda 3 bar mulai SETELAH blackout NewsGate selesai (70.13 + 70.12)");
           }
     }
   MqlDateTime dtn;
   TimeToStruct(TimeCurrent(), dtn);
   for(int ci = 0; ci < g_kandidatN; ci++)
     {
      string base = g_kandidat[ci];
      string symbol = ResolveSymbol(base);
      if(symbol == "")
         continue;
      int si = SpIdxEnsure(base);
      if(si < 0)
         continue;
      //--- GAP SENIN (poin 6): gap bar pertama Senin vs tutup Jumat
      if(dtn.day_of_week == 1)
        {
         double clFri = iClose(symbol, PERIOD_CURRENT, 1);
         double opMon = iOpen(symbol, PERIOD_CURRENT, 0);
         double pipG = GetPipSize(symbol);
         if(clFri > 0.0 && opMon > 0.0 && pipG > 0.0)
           {
            double gapPips = MathAbs(opMon - clFri) / pipG;
            double batasGap = (base == "XAUUSD") ? 10.0 / pipG : 60.0;
            if(gapPips > batasGap && TimeCurrent() >= g_spGapSampai[si])
              {
               g_spGapSampai[si] = TimeCurrent() + 1800; // 30 menit pertama
               Print("GAP_SENIN_", base, ": gap ",
                     DoubleToString(gapPips, 1), " pips > ",
                     DoubleToString(batasGap, 1),
                     " pips - jeda entry 30 menit pertama, SL kena gap dicatat GAP_SL (70.13)");
               SpLastSet(base, "GAP_SENIN");
              }
           }
        }
      else
         g_spGapSampai[si] = 0; // di luar Senin: gap dianggap selesai
      //--- deteksi spike bar ini (70.13 poin 1)
      SpikeInfo sp = SpikeCekPair(base, symbol);
      if(!sp.jadi)
         continue;
      BadaiSpikeTambah(base); // STEP 70.15: spike dihitung utk badai
      //--- korelasi spike USD (poin 7) - hanya FOREX & METAL lawan
      //--- USD; stock & crypto tidak ikut korelasi USD (70.14)
      int kelasSp = KelasDariPair(base);
      if(sp.arahUsd != 0 &&
         (kelasSp == KELAS_FOREX || kelasSp == KELAS_METAL))
        {
         datetime nowT = TimeCurrent();
         int cnt = 0;
         for(int j = 0; j < 8; j++)
            if(g_usdSpkJam[j] > 0 && nowT - g_usdSpkJam[j] <= 300 &&
               g_usdSpkDir[j] == sp.arahUsd)
               cnt++;
         if(g_usdSpkN < 8)
           {
            g_usdSpkJam[g_usdSpkN] = nowT;
            g_usdSpkDir[g_usdSpkN] = sp.arahUsd;
            g_usdSpkN++;
           }
         else
           {
            int oldest = 0;
            for(int j2 = 1; j2 < 8; j2++)
               if(g_usdSpkJam[j2] < g_usdSpkJam[oldest])
                  oldest = j2;
            g_usdSpkJam[oldest] = nowT;
            g_usdSpkDir[oldest] = sp.arahUsd;
           }
         // STEP 70.23: pair-pair USD yang spike sudah dikunci satu-satu
         if(cnt >= 1) // spike ini + minimal 1 lain searah USD dlm 5 menit
           {
            for(int k2 = 0; k2 < g_kandidatN; k2++)
              {
               int kK = KelasDariPair(g_kandidat[k2]);
               if(kK != KELAS_FOREX && kK != KELAS_METAL)
                  continue; // stock & crypto tidak lawan USD (70.14)
               if(ArahUSD(g_kandidat[k2], true) == 0)
                  continue;
               int siK = SpIdxEnsure(g_kandidat[k2]);
               if(siK < 0)
                  continue;
               if(blackout)
                  g_spTundaNews[siK] = true;
               else
                  g_spJedaBar[siK] = 3;
               g_spJedaPrinted[siK] = false;
              }
            Print("KORELASI_SPIKE_USD: ", cnt + 1,
                  " pair bergerak searah USD dalam 5 menit (arah USD ",
                  (sp.arahUsd > 0 ? "NAIK" : "TURUN"),
                  ") - jeda entry 3 bar semua pair USD, posisi jalan tidak ditambah (70.13)");
            SpLastSet("USD", "KORELASI_SPIKE_USD arah USD " +
                      (sp.arahUsd > 0 ? "NAIK" : "TURUN"));
           }
        }
      //--- jeda 3 bar pair ini (atau tunda bila NewsGate blackout)
      if(blackout)
         g_spTundaNews[si] = true;
      else
        {
         g_spJedaBar[si] = 3;
         g_spJedaPrinted[si] = false;
         Print("SPIKE_TERDETEKTUS_", base, ": ", sp.ket,
               " - entry pair ini dijeda 3 bar (SPIKE_JEDA_3BAR_", base,
               "), pair lain tetap jalan (70.13)");
         SpLastSet(base, "SPIKE: " + sp.ket);
        }
     }
  }

int g_kelasCount[7]; // 70.19: 0 forex 1 metal 2 crypto 3 stock 4 energi 5 indeks 6 lainnya

//--- STEP 70.20: CEK AKUN - akun bisa ganti di tengah jalan
//--- (terminal sama, chart tetap terbuka) atau antar restart EA;
//--- state akun disimpan di file (MQL5/Files) agar log AKUN_BERUBAH
//--- tetap benar setelah EA restart. Data akun lama TIDAK dipakai
//--- untuk akun baru: scan ulang dari data broker baru.
long g_akunLogin20 = 0;
string g_akunBroker20 = "";
string g_akunServer20 = "";

//--- STEP 71.2: deteksi tipe akun DARI DATA BROKER (1x per init /
//--- saat AKUN_BERUBAH — BUKAN per heartbeat; probe loop simbol).
//--- Lot TIDAK dihitung di sini (LotCalculator tetap satu sumber).
AkunDeteksiInfo g_akunDet71;
string g_akunTipeNama71 = "";
string g_akunTipeAsal71 = "";

//--- STEP 70.21: exclude/PAIRSUPPORT tampilan heartbeat + daftar
//--- pair per kelas (diisi MuatKandidat dari data broker asli)
string g_pairKelasJson21 = "{}";
//--- STEP 70.24: log throttle EXCLUDE 1x/jam per pair (bukan tiap bar
//--- = spam; lapor hanya pas daftar exclude BERUBAH)
void ExLogThrottle(const string base)
  {
   int idx = -1;
   for(int i = 0; i < g_tmLogN; i++)
      if(g_tmLogBase[i] == base)
        {
         idx = i;
         break;
        }
   if(idx < 0 && g_tmLogN < 256)
     {
      g_tmLogBase[g_tmLogN] = base;
      idx = g_tmLogN;
      g_tmLogN++;
     }
   if(idx < 0)
      return;
   if(TimeCurrent() - g_tmLogT[idx] >= 3600)
     {
      g_tmLogT[idx] = TimeCurrent();
      Print("EXCLUDE_SKIP_", base, ": ada di daftar exclude user — gate pertama,",
            " nol scan (tidak resolve, tidak trade mode, tidak biaya,",
            " tidak skor/spike/badai) - NEXT tampil sebagai EXCLUDED (70.24)");
     }
  }
//--- STEP 70.24: cache log throttle trade-mode per pair (1x/jam per
//--- pair — jangan spam; sama polanya dgn exclude 70.21)
string g_tmLogBase[256];
datetime g_tmLogT[256];
int g_tmLogN = 0;
void TMLogThrottle(const string base, const string symbol, const int tm)
  {
   int idx = -1;
   for(int i = 0; i < g_tmLogN; i++)
      if(g_tmLogBase[i] == base)
        {
         idx = i;
         break;
        }
   if(idx < 0 && g_tmLogN < 256)
     {
      g_tmLogBase[g_tmLogN] = base;
      idx = g_tmLogN;
      g_tmLogN++;
     }
   if(idx < 0)
      return;
   if(TimeCurrent() - g_tmLogT[idx] >= 3600)
     {
      g_tmLogT[idx] = TimeCurrent();
      Print("TRADE_MODE_", base, ": ", TradeModeNama(tm),
            " (", symbol, " — data broker, bukan daftar nama) —",
            " entry baru ditahan, posisi lama tetap dikelola (70.24)");
     }
  }
string g_klsPair21[7][1600];
int g_klsPairN21[7];
//--- STEP 70.21b: kirim SEMUA pair + data broker ke NEXT sekali per
//--- akun (jalan pertama kali di akun baru; ganti akun = kirim ulang
//--- dan file NEXT aktif ditimpa dengan data broker baru; file akun
//--- lama tetap disimpan di NEXT, tidak dihapus otomatis).
bool g_pairsInfoSent21 = false;
string g_pairsInfoAkun21 = "";

//--- bersihkan teks broker untuk JSON (backslash/quote/baris baru)
string BersihJson21(const string s)
  {
   string r = s;
   StringReplace(r, "\"", "'");
   StringReplace(r, "\\", "/");
   StringReplace(r, "\n", " ");
   StringReplace(r, "\r", " ");
   return r;
  }

void KirimPairsInfo21()
  {
   //--- STEP 70.21 (revisi): data pair dikirim PER KELAS (7 POST kecil)
   //--- supaya tidak ada satu file terlalu berat & NEXT tidak salah
   //--- membaca keterangan pair; file NEXT per kelas:
   //--- pairs_<Broker>_<Login>_<Kelas>.json (dinamis, tanpa hardcode)
   for(int kK21 = 0; kK21 < 7; kK21++)
     {
      string js21 = "[";
      int n21 = 0;
      int tot21 = SymbolsTotal(false);
      for(int i21 = 0; i21 < tot21; i21++)
        {
         string sim21 = SymbolName(i21, false);
         if(StringLen(sim21) == 0)
            continue;
         string base21 = PotongSuffixSimbol(sim21);
         base21 = AliasBase(base21);
         int kelas21 = KelasDariPair(base21);
         if(kelas21 <= 0)
            continue; // tidak terjadi: PAIR_TIDAK_DIKENAL harus 0
         if(KelasKeIdx(kelas21) != kK21)
            continue; // bukan kelas yang sedang dikirim
         string desc21 = BersihJson21(SymbolInfoString(sim21, SYMBOL_DESCRIPTION));
         string path21 = BersihJson21(SymbolInfoString(sim21, SYMBOL_PATH));
         string cb21 = SymbolInfoString(sim21, SYMBOL_CURRENCY_BASE);
         string cp21 = SymbolInfoString(sim21, SYMBOL_CURRENCY_PROFIT);
         double tv21 = SymbolInfoDouble(sim21, SYMBOL_TRADE_TICK_VALUE);
         double vmin21 = SymbolInfoDouble(sim21, SYMBOL_VOLUME_MIN);
         double vmax21 = SymbolInfoDouble(sim21, SYMBOL_VOLUME_MAX);
         double sp21 = GetSpreadPips(sim21);
         if(n21 > 0)
            js21 += ",";
         js21 += "{\"nama\":\"" + sim21 + "\"," +
                 "\"base\":\"" + base21 + "\"," +
                 "\"deskripsi\":\"" + desc21 + "\"," +
                 "\"path\":\"" + path21 + "\"," +
                 "\"currBase\":\"" + cb21 + "\"," +
                 "\"currProfit\":\"" + cp21 + "\"," +
                 "\"tickValue\":" + DoubleToString(tv21, 6) + "," +
                 "\"lotMin\":" + DoubleToString(vmin21, 2) + "," +
                 "\"lotMaks\":" + DoubleToString(vmax21, 2) + "," +
                 "\"spreadPips\":" + DoubleToString(sp21, 2) + "}";
         n21++;
        }
      if(n21 == 0)
         continue; // kelas tidak didukung broker ini = tidak ada file
      js21 += "]";
      char pd21[], rd21[];
      string rh21;
      string body21 = "{\"pairsKelas\":\"" + KelasNamaIdx(kK21) + "\"," +
                      "\"pairsInfo\":" + js21 + "," +
                      "\"pairsAkun\":\"" +
                      BersihJson21(AccountInfoString(ACCOUNT_COMPANY)) + "_" +
                      IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "\"," +
                      "\"infoAkun\":{" +
                      "\"broker\":\"" + BersihJson21(AccountInfoString(ACCOUNT_COMPANY)) + "\"," +
                      "\"login\":" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "," +
                      "\"server\":\"" + BersihJson21(AccountInfoString(ACCOUNT_SERVER)) + "\"," +
                      "\"currency\":\"" + AccountInfoString(ACCOUNT_CURRENCY) + "\"," +
                      "\"tipeAkun\":\"" + g_akunTipeNama71 + "\"}";
      StringToCharArray(body21, pd21, 0, StringLen(body21));
      ResetLastError();
      int st21 = WebRequest("POST", NEXT_URL + "/api/heartbeat",
                            "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\nConnection: close\r\n",
                            15000, pd21, rd21, rh21);
      Print("PAIRS_KIRIM kelas ", KelasNamaIdx(kK21), ": ", IntegerToString(n21),
            " pair (status ", IntegerToString(st21), ") - file per kelas (70.21)");
     }
  }

bool AkunBacaFile(string &broker20, long &login20, string &server20)
 {
  broker20 = "";
  login20 = 0;
  server20 = "";
  int h = FileOpen(STBAYU01_AKUN_FILE, FILE_TXT | FILE_READ);
  if(h == INVALID_HANDLE)
    return false;
  broker20 = FileReadString(h);
  login20 = StringToInteger(FileReadString(h));
  server20 = FileReadString(h);
  FileClose(h);
  return (login20 > 0);
 }

void AkunSimpanFile()
 {
  int h = FileOpen(STBAYU01_AKUN_FILE, FILE_TXT | FILE_WRITE);
  if(h == INVALID_HANDLE)
    return;
  FileWrite(h, g_akunBroker20);
  FileWrite(h, IntegerToString(g_akunLogin20));
  FileWrite(h, g_akunServer20);
  FileClose(h);
 }
datetime g_lastSkorLog = 0;
//--- pair tidak dikenal: log 1x per pair (scan per bar)
string g_tdkKenal[32];
int g_tdkKenalN = 0;
void TdkKenalLog(const string base)
  {
   for(int i = 0; i < g_tdkKenalN; i++)
      if(g_tdkKenal[i] == base)
         return;
   if(g_tdkKenalN < 32)
      g_tdkKenal[g_tdkKenalN++] = base;
   Print("PAIR_TIDAK_DIKENAL: ", base,
         " - nama pair di MT5 adalah ", base,
         " (label PAIR_TIDAK_DIKENAL bukan bagian nama pair);"
         " kelas aset tidak dikenali dari nama pair - ditolak (70.14)");
  }

//--- cache handle indikator per simbol (ADX/RSI/EMA2/ATR, chart TF)
struct IndSlot
  {
   string sym;
   int hAdx;
   int hRsi;
   int hEmaF;
   int hEmaS;
   int hAtr;
  };
IndSlot g_ind[512]; // 70.19: kandidat universal bisa 256 - handle ADX/RSI/EMA/ATR untuk SEMUA kandidat (dulu 32 -> kandidat ke-33+ tanpa skor)
int g_indN = 0;
void IndSemuaBuang()
  {
   //--- STEP 70.23 Tahap 4: handle indikator dibangun SEKALI, dipakai
   //--- lagi, dan dibuang kalau pair sudah tidak dipakai (akun ganti)
   for(int i = 0; i < g_indN; i++)
     {
      if(g_ind[i].hAdx > 0)
         IndicatorRelease(g_ind[i].hAdx);
      if(g_ind[i].hRsi > 0)
         IndicatorRelease(g_ind[i].hRsi);
      if(g_ind[i].hEmaF > 0)
         IndicatorRelease(g_ind[i].hEmaF);
      if(g_ind[i].hEmaS > 0)
         IndicatorRelease(g_ind[i].hEmaS);
      if(g_ind[i].hAtr > 0)
         IndicatorRelease(g_ind[i].hAtr);
      g_ind[i].sym = "";
     }
   g_indN = 0;
  }

int IndIdx(const string symbol)
  {
   for(int i = 0; i < g_indN; i++)
      if(g_ind[i].sym == symbol)
         return i;
   if(g_indN >= 512) // 70.19: ikut kapasitas baru
      return -1;
   STBAYU01Config c;
   GetSTBAYU01Config(c);
   g_ind[g_indN].sym = symbol;
   g_ind[g_indN].hAdx = iADX(symbol, PERIOD_CURRENT, 14);
   g_ind[g_indN].hRsi = iRSI(symbol, PERIOD_CURRENT, c.rsiPeriod, PRICE_CLOSE);
   g_ind[g_indN].hEmaF = iMA(symbol, PERIOD_CURRENT, c.emaFast, 0, MODE_EMA, PRICE_CLOSE);
   g_ind[g_indN].hEmaS = iMA(symbol, PERIOD_CURRENT, c.emaSlow, 0, MODE_EMA, PRICE_CLOSE);
   g_ind[g_indN].hAtr = iATR(symbol, PERIOD_CURRENT, 14);
   g_indN++;
   return g_indN - 1;
  }

//--- rasio tick volume bar 1 vs rata 20 bar (shift 2..21)
double VolRatioBar(const string symbol)
  {
   long v1 = iVolume(symbol, PERIOD_CURRENT, 1);
   if(v1 <= 0)
      return 0.0;
   double sum = 0.0;
   int n = 0;
   for(int i = 2; i <= 21; i++)
     {
      long v = iVolume(symbol, PERIOD_CURRENT, i);
      if(v <= 0)
         continue;
      sum += (double)v;
      n++;
     }
   if(n == 0)
      return 0.0;
   return (double)v1 / (sum / n);
  }

//--- SL ATR PER KELAS (70.14 poin 3): 1.5 x ATR14 (70.12) dengan
//--- clamp per kelas dari StrategyConfig. ATR belum siap = 0 ->
//--- caller fallback (CalcInitialSL fallback cfg.slPips).
double SLAwalPipsKelas(const string base)
  {
   string symbol = ResolveSymbol(base);
   if(symbol == "")
      return 0.0;
   double pip = GetPipSize(symbol);
   if(pip <= 0.0)
      return 0.0;
   int ii = IndIdx(symbol);
   if(ii < 0)
      return SLAwalPips(base); // fallback 70.12 (ATR tidak siap)
   double buf1[1];
   if(CopyBuffer(g_ind[ii].hAtr, 0, 1, 1, buf1) != 1)
      return SLAwalPips(base); // fallback 70.12
   double atrPips = buf1[0] / pip;
   int kelas = KelasDariPair(base);
   double mn = SLClampMinPips(kelas);
   double mx = SLClampMaksPips(kelas);
   //--- STEP 70.21: PAIRSUPPORT - override clamp utk pair tsb (di
   //--- atas rumus kelas; rumus kelas tidak diubah)
   PairSupportClampSL(base, kelas, mn, mx);
   double slPips = 1.5 * atrPips;
   if(slPips < mn)
      slPips = mn;
   if(slPips > mx)
      slPips = mx;
   //--- log bukti SL per kelas (1x per pair)
   static string lastLogK = "";
   if(lastLogK != base)
     {
      lastLogK = base;
      Print("SL_ATR_KELAS ", base, ": kelas ", KelasNama(kelas),
            " ATR=", DoubleToString(atrPips, 1), " pips x 1.5 = ",
            DoubleToString(1.5 * atrPips, 1), " -> clamp [",
            DoubleToString(mn, 0), "..", DoubleToString(mx, 0), "] = ",
            DoubleToString(slPips, 1), " pips");
     }
   return slPips;
  }

//--- STEP 70.14 poin 4: SKOR PAIR 0-100 per bar, top 4 aktif
//--- bobot: ADX 40, RSI arah 20, volume 15, spread relatif 15,
//--- volatilitas ATR 10. Tie = spread lebih kecil menang.
#include <Skor/SkorPair.mqh> // 71.8: SATU penghitung skor pair (dipindah VERBATIM) + AntrianTop4
#include <Skor/AntrianTop4.mqh> // 71.8: antrian Top-4 urut skor (pagar/badai/korelasi/posisi filter)
//--- STEP 70.12: arah posisi terhadap USD (sederhana, dari nama
//--- pair, BUKAN data eksternal). +1 = long USD, -1 = short USD,
//--- 0 = tidak melibatkan USD. XXXUSD: BUY = short USD; USDXXX:
//--- BUY = long USD.
int ArahUSD(string base, bool isBuy)
  {
   int len = StringLen(base);
   if(len < 6)
      return 0;
   string akhir = StringSubstr(base, len - 3);
   string awal = StringSubstr(base, 0, 3);
   if(akhir == "USD")
      return isBuy ? -1 : 1;
   if(awal == "USD")
      return isBuy ? 1 : -1;
   return 0;
  }
//--- muat kandidat: scan broker, pertahankan fakeout lama per pair
void MuatKandidat()
  {
   string baru[STBAYU01_MAX_KANDIDAT];
   int nb = 0, scanned = 0;
   ScanPairKandidat(baru, nb, scanned);
   //--- STEP 70.14: KELAS + MODE BEBAS - hanya kelas yang dipilih
   //--- user di Setting EA NEXT yang discan; pair tidak dikenali
   //--- ditolak dgn log PAIR_TIDAK_DIKENAL (1x per pair); dedupe
   //--- suffix (EURUSD.m dan EURUSD = satu pair).
   string baru2[STBAYU01_MAX_KANDIDAT];
   int nb2 = 0;
   int exclLewat21 = 0; // 70.21: hitung pair exclude dilewati
   for(int i = 0; i < nb; i++)
     {
      //--- STEP 70.18: normalisasi base scan satu sumber
      //--- (defensive: resolver sudah potong, ini jaga base
      //--- bersih '.'/'#' sebelum kelas/mode/dedupe)
      baru[i] = PotongSuffixSimbol(baru[i]);
      int kelas = KelasDariPair(baru[i]);
      if(kelas == 0)
        {
         TdkKenalLog(baru[i]);
         continue;
        }
      if(!ModeKelasAktif(kelas))
         continue; // kelas tidak dipilih user - tidak discan
      //--- STEP 70.21: pair di-exclude user (BASE tanpa suffix) -
      //--- tidak discan/di-trade, tetap tampil di NEXT status EXCLUDE
      if(PairExclude(baru[i]))
        {
         exclLewat21++;
         continue;
        }
      bool ada = false;
      for(int j = 0; j < nb2; j++)
         if(baru2[j] == baru[i])
           {
            ada = true;
            break;
           }
      if(ada)
         continue;
      baru2[nb2] = baru[i];
      nb2++;
     }
   //--- simpan fakeout lama per base (state tidak hilang saat rescan)
   datetime lama[STBAYU01_MAX_KANDIDAT];
   for(int i2 = 0; i2 < nb2; i2++)
      lama[i2] = (FakeoutFor(baru2[i2]));
   for(int i3 = 0; i3 < nb2; i3++)
     {
      g_kandidat[i3] = baru2[i3];
      g_fakeoutPair[i3] = lama[i3];
     }
   g_kandidatN = nb2;
   if(exclLewat21 > 0)
      Print("EXCLUDE_LEWAT: ", IntegerToString(exclLewat21),
            " pair di-exclude user tidak discan (70.21)");
   g_pairsScanned = scanned;
   //--- jumlah pair broker per kelas (70.14): dihitung dari SEMUA
   //--- symbol broker (sebelum filter spread & mode) supaya angka
   //--- ini benar2 kemampuan broker; kelas yang tidak ada di
   //--- broker tampil 0 = broker tidak support, bukan menunggu.
   //--- Suffix dipotong (EURUSD.m -> EURUSD) + alias 70.2, dedupe
   //--- per base sama seperti SymbolResolver (file asli tetap).
   //--- STEP 70.19: DIKLEWATI di tester - hitung kelas memanggil
   //--- SymbolsTotal untuk 1650 simbol -> badai sync history ke
   //--- server broker -> throttled -> sync tick simbol test ikut
   //--- gagal (rates base receive error). Di tester angka ini
   //--- tidak dipakai (heartbeat tidak dikirim ke NEXT).
   if(g_isTester)
      return;
   g_kelasCount[0] = 0;
   g_kelasCount[1] = 0;
   g_kelasCount[2] = 0;
   g_kelasCount[3] = 0;
   g_kelasCount[4] = 0; // 70.16: energi
   g_kelasCount[5] = 0; // 70.19: indeks
   g_kelasCount[6] = 0; // 70.19: lainnya
   g_kelasCount[5] = 0; // 70.19: indeks
   g_kelasCount[6] = 0; // 70.19: lainnya
   for(int z21 = 0; z21 < 7; z21++)
      g_klsPairN21[z21] = 0;
   int totSim = SymbolsTotal(false);
   string baseHit[2048]; // 70.19: total base broker bisa >512 (XM 1650 simbol)
   int nHit = 0;
   for(int i4 = 0; i4 < totSim && nHit < 2048; i4++)
     {
      string sim = SymbolName(i4, false);
      if(StringLen(sim) == 0)
         continue;
      //--- STEP 70.18: potongan suffix satu sumber ('.'/'#')
      string base = PotongSuffixSimbol(sim);
      base = AliasBase(base);
      if(StringLen(base) < 3)
         continue;
      //--- dedupe per base (suffix ganda / alias sama)
      bool hitungDobel = false;
      for(int j4 = 0; j4 < nHit; j4++)
        {
         if(baseHit[j4] == base)
           {
            hitungDobel = true;
            break;
           }
        }
      if(hitungDobel)
         continue;
      int ki2 = KelasKeIdx(KelasDariPair(base));
      if(ki2 < 0)
         continue;
      baseHit[nHit] = base;
      nHit++;
      g_kelasCount[ki2]++;
      if(g_klsPairN21[ki2] < 1600)
         g_klsPair21[ki2][g_klsPairN21[ki2]++] = base;
     }
   //--- STEP 70.21 (revisi): daftar pair TIDAK dikirim lewat
   //--- heartbeat (jangan satu berkas terlalu berat) — KirimPairs
   //--- Info21 mengirim per kelas, file NEXT per kelas juga.
  }


//+------------------------------------------------------------------+
//| Baca token dari Common\Files\EA_TOKEN.txt (AUTO, tanpa ketik)    |
//+------------------------------------------------------------------+
//--- V72 P0: persistensi baseline risiko harian lintas restart terminal/EA.
//--- Global Variables terminal di-scope ke login + magic; baseline hanya
//--- dipulihkan bila tanggal server broker masih sama.
//--- V73: login dipakai utuh (long) - cast (int) memotong login > 2^31.
string DailyStateKey(const string suffix)
  {
   return "SNT72_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) +
          "_" + IntegerToString(g_cfg.magic) + "_" + suffix;
  }
void DailyStateSimpan()
  {
   //--- V73: login 0 = terminal belum terhubung -> jangan tulis key palsu
   //--- tester: GV tester terpisah & sementara -> tidak perlu disimpan
   if(g_isTester || AccountInfoInteger(ACCOUNT_LOGIN) <= 0)
      return;
   GlobalVariableSet(DailyStateKey("STAMP"), (double)g_dayStamp);
   GlobalVariableSet(DailyStateKey("EQUITY"), g_dayStartEquity);
   GlobalVariableSet(DailyStateKey("STOP"), g_emergencyStopSampaiHariBaru ? 1.0 : 0.0);
   GlobalVariablesFlush();
  }
bool DailyStatePulihkan(const long stamp)
  {
   if(g_isTester || AccountInfoInteger(ACCOUNT_LOGIN) <= 0)
      return false;
   string ks = DailyStateKey("STAMP");
   string ke = DailyStateKey("EQUITY");
   if(!GlobalVariableCheck(ks) || !GlobalVariableCheck(ke))
      return false;
   long savedStamp = (long)GlobalVariableGet(ks);
   double savedEquity = GlobalVariableGet(ke);
   if(savedStamp != stamp || savedEquity <= 0.0)
      return false;
   g_dayStamp = savedStamp;
   g_dayStartEquity = savedEquity;
   string kstop = DailyStateKey("STOP");
   g_emergencyStopSampaiHariBaru = (GlobalVariableCheck(kstop) && GlobalVariableGet(kstop) > 0.5);
   return true;
  }

//--- V73: simpan konteks jurnal order yang BARU terkirim (per ticket order)
void PendingOrderSimpan(const ulong orderTicket)
  {
   if(orderTicket == 0)
      return;
   g_pndOrder[g_pndHead]      = orderTicket;
   g_pndRiskPerLot[g_pndHead] = g_pendingRiskPerLot;
   g_pndRiskUsd[g_pndHead]    = g_pendingRiskUsd;
   g_pndSL[g_pndHead]         = g_pendingSL;
   g_pndNews[g_pndHead]       = g_pendingNews;
   g_pndHead = (g_pndHead + 1) % V73_PND_MAX;
  }
int PendingOrderCari(const ulong orderTicket)
  {
   if(orderTicket == 0)
      return -1;
   for(int i = 0; i < V73_PND_MAX; i++)
      if(g_pndOrder[i] == orderTicket)
         return i;
   return -1;
  }

//--- V73: SATU titik sinkron baseline harian (OnInit, rollover Pipeline,
//--- ganti akun OnTimer). Urutan: (1) waktu server belum ada -> tunda;
//--- (2) state hari ini tersimpan utk akun ini -> PULIHKAN (termasuk
//--- emergency stop); (3) selain itu baseline baru + simpan.
//--- return true bila hari/akun benar-benar berganti (bukan restore).
bool DailyStateSinkron(const string asal)
  {
   long stamp = (long)TimeCurrent() / 86400;
   if(stamp <= 0)
      return false; // belum ada waktu server (terminal baru start) - tunda ke tick
   if(DailyStatePulihkan(stamp))
     {
      Print("V73_DAILY_STATE[", asal, "]: baseline dipulihkan equity=",
            DoubleToString(g_dayStartEquity, 2),
            " emergencyStop=", (g_emergencyStopSampaiHariBaru ? "ON" : "OFF"));
      return false;
     }
   bool stopLama = g_emergencyStopSampaiHariBaru;
   g_dayStamp = stamp;
   g_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   g_emergencyStopSampaiHariBaru = false;
   if(stopLama)
      Print("EMERGENCY_STOP LEWAT: hari baru - entry boleh jalan lagi");
   DailyStateSimpan();
   Print("V73_DAILY_STATE[", asal, "]: baseline baru equity=",
         DoubleToString(g_dayStartEquity, 2));
   return true;
  }


string ReadTokenFile()
  {
   //--- nama file token yang dipakai sistem (Common\Files)
   string fn = "sentinel_token.txt";
   if(!FileIsExist(fn, FILE_COMMON))
      fn = "EA_TOKEN.txt";
   int h = FileOpen(fn, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE)
      return "";
   string t = FileReadString(h);
   FileClose(h);
   StringTrimLeft(t);
   StringTrimRight(t);
   return t;
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   GetSTBAYU01Config(g_cfg);
   //--- V72: profil XAUUSD mempertahankan risiko yang diminta user.
   g_cfg.riskPercent = 0.65;
   //--- STEP 69.15: deteksi Tester SEKALI di awal
   g_isTester = ((int)MQLInfoInteger(MQL_TESTER) != 0 ||
                 (int)MQLInfoInteger(MQL_OPTIMIZATION) != 0);
   g_base   = _Symbol;
 //--- STEP 70.20: CEK AKUN DULU SEBELUM JALAN APA PUN - baca
 //--- ACCOUNT_INFO asli (bukan ingatan, bukan report lama), lalu
 //--- bandingkan dengan state akun sebelumnya (file). Akun beda =
 //--- AKUN_BERUBAH (bukan error): kandidat/kelasCount/biaya/skor
 //--- dihitung ulang dari data broker baru (MuatKandidat jalan
 //--- tiap init di bawah).
 g_akunLogin20 = AccountInfoInteger(ACCOUNT_LOGIN);
 g_akunBroker20 = AccountInfoString(ACCOUNT_COMPANY);
 g_akunServer20 = AccountInfoString(ACCOUNT_SERVER);
 long loginLama20 = 0;
 string brokerLama20 = "", serverLama20 = "";
 if(!g_isTester && AkunBacaFile(brokerLama20, loginLama20, serverLama20) &&
    loginLama20 > 0 && loginLama20 != g_akunLogin20)
   Print("AKUN_BERUBAH dari [", brokerLama20, " ", loginLama20,
         "] ke [", g_akunBroker20, " ", g_akunLogin20,
         "] - scan ulang semua simbol broker baru; kelasCount, biaya, skor dihitung ulang dari data broker baru");
 Print("AKUN_CEK: broker=", g_akunBroker20, " login=", g_akunLogin20,
       " server=", g_akunServer20,
       " currency=", AccountInfoString(ACCOUNT_CURRENCY),
       " balance=", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
       " symbol=", _Symbol);
 //--- STEP 71.2: deteksi tipe akun (CENT/STANDARD) dari data broker
 AkunDeteksiJalankan(g_akunDet71);
 g_akunTipeNama71 = g_akunDet71.tipeNama;
 g_akunTipeAsal71 = g_akunDet71.tipeAsal;
 Print("AKUN_TIPE: ", g_akunTipeNama71, " (", g_akunTipeAsal71,
       ") probe=", g_akunDet71.simbolProbe,
       " rasio=", DoubleToString(g_akunDet71.rasioProbe, 4),
       " balance=", DoubleToString(g_akunDet71.balance, 2),
       " leverage=1:", g_akunDet71.leverage,
       (StringLen(g_akunDet71.catatan) > 0
          ? " catatan=" + g_akunDet71.catatan
          : ""));
 if(!g_isTester)
   AkunSimpanFile();
   //--- base pair DASAR dari simbol chart (suffix broker dipotong
   //--- dengan cara yang sama: ambil sisi sebelum titik terakhir)
   //--- FIX OP: base chart pakai potongan SATU SUMBER ('.'/'#' + alias
   //--- GOLD->XAUUSD) - dulu hanya '.', chart GOLD / EURUSD# tidak
   //--- pernah cocok dgn kandidat -> tester tidak pernah entry.
   g_base = BaseDariSimbol(_Symbol);

   g_symbol = ResolveSymbol(g_base);
   if(g_symbol == "")
     {
      Print("PAIR_TIDAK_ADA: ", g_base, " — EA tetap jalan (tidak stop), tidak entry pair ini");
     }

   g_token = (StringLen(EA_API_TOKEN) > 0) ? EA_API_TOKEN : ReadTokenFile();
   //--- STEP 70.21: muat exclude pair & PAIRSUPPORT (bertahan antar
   //--- restart & antar akun - disimpan BASE tanpa suffix).
   //--- STEP 70.24 (temuan backtest): dulu exclude DILAYAPKAN di
   //--- tester (!g_isTester) - pair yang di-exclude user tetap trade
   //--- di backtest (EURUSD excluded tetap 17 trade). Sekarang tester
   //--- membaca file yg sama dari FILE_COMMON - exclude konsisten
   //--- live & tester (keputusan user: exclude = tidak entry di
   //--- mana pun, termasuk backtest).
   if(ExcludeBacaFile())
     {
      Print("EXCLUDE_MUAT: ", IntegerToString(g_excludeN),
            " pair di-exclude user (70.21)");
      //--- 70.24: selaraskan versi awal supaya cek per bar tidak
      //--- membaca ulang daftar yang sama persis
      g_excludeVersiTerakhir = 0;
      if(FileIsExist(g_excludeVerFile, FILE_COMMON))
        {
         int hV = FileOpen(g_excludeVerFile, FILE_READ | FILE_COMMON | FILE_TXT | FILE_ANSI);
         if(hV != INVALID_HANDLE)
           {
            string sv = FileReadString(hV);
            StringTrimLeft(sv);
            g_excludeVersiTerakhir = (int)StringToInteger(sv);
            FileClose(hV);
           }
        }
     }
   if(!g_isTester && PairSupportMuatFile())
      Print("PAIRSUPPORT_MUAT: ", IntegerToString(g_pairSupportN),
            " pair dengan parameter sendiri (70.21)");
   Print("Token: AUTO dari file EA_TOKEN.txt (",
         (StringLen(g_token) > 4 ? "****" + StringSubstr(g_token, StringLen(g_token) - 4) : g_token),
         ") - Terisi otomatis");

   //--- V73: bila TimeCurrent() belum ada (0), sinkron ditunda ke tick
   //--- pertama (Pipeline) - TIDAK membuat baseline palsu stamp 0.
   DailyStateSinkron("OnInit");
   //--- STEP 70.8: pagar per pair - rugi terealisasi hari ini dimuat
   //--- dari history (EA restart tidak menganggap hari ini kosong)
   PagarMuatHistory();
   //--- STEP 70.14: mode kelas - default SEMUA; di tester bisa
   //--- dipilih lewat input TESTER_MODE_KELAS (mode bebas)
   if(g_isTester && TESTER_MODE_KELAS > 0)
      SetModeKelas(TESTER_MODE_KELAS, false);
   Print("MODE KELAS: ", ModeKelasNama(g_modeKelas), " (0x",
         IntegerToString(g_modeKelas, 16), ") (70.14)");
   //--- STEP 70.17: CEK CONFIG sebelum backtest & live (protokol
   //--- cek wajib: jalan sekali dgn config benar; deposit 0 / mode
   //--- di luar 1..31 = config salah, backtest TIDAK dijalankan)
   double cekDep = AccountInfoDouble(ACCOUNT_BALANCE);
   int cekLev = (int)AccountInfoInteger(ACCOUNT_LEVERAGE);
   Print("CEK_CONFIG: deposit=", DoubleToString(cekDep, 2),
         " leverage=1:", cekLev,
         " symbol=", _Symbol,
         " period=", EnumToString((ENUM_TIMEFRAMES)Period()),
         " modeKelas=", g_modeKelas, " (", ModeKelasNama(g_modeKelas), ")",
         " risk=", DoubleToString(g_cfg.riskPercent, 2), "%",
         " daily=", DoubleToString(g_cfg.dailyMaxLossPercent, 2), "%",
         " luar=", DoubleToString(g_cfg.dailyHardStopOuter, 2), "%",
         " pagarPair=", DoubleToString(g_cfg.dailyHardStopOuter, 2), "%",
         " maxOpen=", g_cfg.maxOpenTrades,
         " tp=0-Runner",
         (g_isTester ? " mode=BACKTEST" : " mode=LIVE"));
   if(g_isTester && cekDep <= 0.0)
     {
      Print("CEK_CONFIG_SALAH: deposit <= 0 - backtest tidak dijalankan,",
            " betulkan config dulu (70.17)");
      return INIT_FAILED;
     }
   if(g_modeKelas < 1 || g_modeKelas > 127)
     {
      Print("CEK_CONFIG_SALAH: modeKelas di luar 1..127 - betulkan (70.19)");
      return INIT_FAILED;
     }

   Print("STBAYU01 Guard-Safe v2.1 started — Magic ", g_cfg.magic,
         ", symbol=", g_symbol, ", maxOpen=", g_cfg.maxOpenTrades,
         ", slPips=", DoubleToString(g_cfg.slPips, 0),
         ", risk%=", DoubleToString(g_cfg.riskPercent, 2),
         ", autopilot=", (AUTOPILOT ? "ON" : "OFF"),
         ", NEXT=", NEXT_URL);
   //--- STEP 70.8: log mode Tester - jumlah kandidat ASLI (bukan teks "1")
   if(g_isTester)
      Print("TESTER MODE — kandidat ", g_kandidatN, " (", g_base,
            "), Magic 1101, risk ", DoubleToString(g_cfg.riskPercent, 2),
            "%, leverage 1:", (long)AccountInfoInteger(ACCOUNT_LEVERAGE),
            ", pair di-test: ", g_symbol);
//--- STEP 70.6: kunci per pair dibangun dari posisi AKTIF yang
//--- sudah ada (scan), bukan diasumsikan kosong
//--- STEP 70.17: JURNAL = history utk laporan - trade close yang
//--- tidak lewat OnTradeTransaction (restart NEXT, tutup manual
//--- dari MT5, dsb.) dibackfill dari history MT5 saat EA start.
//--- Dedupe by id di NEXT membuat kirim dua kali aman.
if(!g_isTester)
   JurnalBackfillHistory();
EventSetTimer(1);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   //--- STEP 69.18/69.19: statistik spread + volume Tester — 1 baris masing2
   if(g_isTester)
     {
      SPStatCetak();
      VolStatCetak();
     }
   EventKillTimer();
   Print("STBAYU01 stopped. reason=", reason);
 //--- STEP 70.20: reason=4 / reason=6 BUKAN EA error - tulis jelas
 if(reason == REASON_CHARTCLOSE)
   Print("AKUN_INFO: EA berhenti karena CHART DITUTUP (reason=4 REASON_CHARTCLOSE) - bukan EA error, bukan broker error; EA ditempel lagi di chart akun yang sedang jalan tanpa ubah code");
 else if(reason == REASON_ACCOUNT)
   Print("AKUN_INFO: EA berhenti karena AKUN DIGANTI (reason=6 REASON_ACCOUNT) - bukan EA error; saat EA jalan lagi di akun baru, AKUN_BERUBAH tercatat dan scan ulang simbol broker baru jalan otomatis");
  }
//+------------------------------------------------------------------+
//| Jumlah posisi dengan Magic == cfg.magic (1101) — HANYA magic ini |
//+------------------------------------------------------------------+
int CountMagicPositions()
  {
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      string s = PositionGetSymbol(i);
      if(s == "")
         continue;
      if(PositionGetInteger(POSITION_MAGIC) == g_cfg.magic)
         cnt++;
     }
   return cnt;
  }

//+------------------------------------------------------------------+
//| STEP 70.6: KUNCI PER PAIR - 1 pair maks 1 posisi aktif (BUY atau |
//| SELL sama), Magic 1101 SAJA (bukan posisi manual user / EA lain).|
//| Base = simbol broker dipotong suffix + alias 70.2, jadi          |
//| EURUSD.m / EURUSD.c / EURUSD.pro semua = EURUSD; GOLD = XAUUSD.  |
//| Total tetap maks 4 posisi (RiskManager e) tapi harus 4 pair beda.|
//+------------------------------------------------------------------+
#define STBAYU01_MAX_PAIR_KUNCI 64
string g_kunciBase[STBAYU01_MAX_PAIR_KUNCI];
int g_kunciN = 0;

string BaseDariSimbol(string sym)
{
 //--- STEP 70.18: potongan suffix SATU SUMBER (PotongSuffixSimbol,
 //--- StrategyConfig): '.' Monex maupun '#' XM; tanpa suffix apa
 //--- adanya. Alias 70.2 tetap di atasnya, TIDAK diubah.
 return AliasBase(PotongSuffixSimbol(sym));
}

//--- jumlah posisi AKTIF Magic cfg.magic pada base ini (live scan
//--- tiap panggilan: kunci langsung bebas kalau posisi ditutup manual
//--- dari MT5 atau NEXT; entry baru tetap tunggu sinyal bar berikut)
int PosisiBaseCount(string base)
{
 int cnt = 0;
 for(int i = PositionsTotal() - 1; i >= 0; i--)
 {
  string s2 = PositionGetSymbol(i);
  if(s2 == "")
     continue;
  if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
     continue;
  if(BaseDariSimbol(s2) == base)
     cnt++;
 }
 return cnt;
}

//--- OnInit: bangun ulang kunci per pair dari scan posisi aktif yang
//--- SUDAH ada (restart EA tidak menganggap kosong hanya karena EA
//--- baru nyala). Runner tetap hitung 1 -> pair tetap terkunci.
void BangunKunciDariScan()
{
 g_kunciN = 0;
 for(int i = PositionsTotal() - 1; i >= 0; i--)
 {
  string s2 = PositionGetSymbol(i);
  if(s2 == "")
     continue;
  if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
     continue;
  string b = BaseDariSimbol(s2);
  bool ada = false;
  for(int k = 0; k < g_kunciN; k++)
     if(g_kunciBase[k] == b)
     {
      ada = true;
      break;
     }
  if(!ada && g_kunciN < STBAYU01_MAX_PAIR_KUNCI)
  {
   g_kunciBase[g_kunciN] = b;
   g_kunciN++;
  }
 }
 string daftar = "";
 for(int k2 = 0; k2 < g_kunciN; k2++)
    daftar += (k2 > 0 ? ", " : "") + g_kunciBase[k2];
 Print("KUNCI_PAIR: bangun ulang dari scan posisi aktif Magic ",
       g_cfg.magic, " -> ",
       (g_kunciN > 0 ? daftar : "tidak ada (kosong)"));
}

//--- JSON posisi per pair utk heartbeat: {"EURUSD":1,"XAUUSD":1}
//+------------------------------------------------------------------+
//| STEP 71.5: PAGAR BERLAPIS DIPECAH 1 FILE (FenceGuard.mqh):
//| struct+data+fungsi pagar per pair (70.8) dipindah VERBATIM;
//| keputusan internal 2.6 / outer 3.0 / per pair 3.0 SATU tempat.
#include <FenceGuard.mqh>

//--- tutup semua posisi Magic pada satu base dengan market (pagar
//--- pair 3.0% kena) - pair LAIN tidak disentuh
void TutupPair(string base)
  {
   int terkirim = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
         continue;
      if(BaseDariSimbol(PositionGetString(POSITION_SYMBOL)) != base)
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      MqlTradeRequest rq;
      MqlTradeResult rs;
      ZeroMemory(rq);
      ZeroMemory(rs);
      rq.action = TRADE_ACTION_DEAL;
      rq.position = ticket;
      rq.symbol = sym;
      rq.volume = PositionGetDouble(POSITION_VOLUME);
      rq.type = isBuy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      rq.price = isBuy ? SymbolInfoDouble(sym, SYMBOL_BID)
                       : SymbolInfoDouble(sym, SYMBOL_ASK);
      rq.deviation = g_cfg.deviasiTutupPoin; // 71.10: SATU SUMBER (dulu 20 tulis tangan)
      rq.magic = g_cfg.magic;
      rq.type_filling = PilihFillingMode(sym);
      //--- STEP 70.15: spread saat minta (pips) + log eksekusi close
      double pipC = GetPipSize(sym);
      double sprMintaC = 0.0;
      if(pipC > 0.0)
        {
         double askC = SymbolInfoDouble(sym, SYMBOL_ASK);
         double bidC = SymbolInfoDouble(sym, SYMBOL_BID);
         sprMintaC = (askC - bidC) / pipC;
        }
      uint t0C = GetTickCount();
      bool okC = OrderSend(rq, rs);
      int tungguC = int(GetTickCount() - t0C);
      if(okC)
         terkirim++;
      else
         Print("PAGAR_PAIR GAGAL kirim #", ticket, " retcode=", rs.retcode);
      FaktaCatat(sym, base, (isBuy ? "SELL" : "BUY"), rq.price, rs.price,
                 sprMintaC, 0.0, tungguC, rs.retcode,
                 (okC ? "PAGAR_PAIR tutup posisi" : "PAGAR_PAIR GAGAL"),
                 "PAGAR_CLOSE");
     }
   Print("PAGAR_PAIR tutup ", base, ": ", terkirim,
         " posisi ditutup market (kunci sampai ganti hari)");
  }

string PosisiPerPairJson()
{
 string bases[STBAYU01_MAX_PAIR_KUNCI];
 int cnts[STBAYU01_MAX_PAIR_KUNCI];
 int n = 0;
 for(int i = PositionsTotal() - 1; i >= 0; i--)
 {
  string s2 = PositionGetSymbol(i);
  if(s2 == "")
     continue;
  if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
     continue;
  string b = BaseDariSimbol(s2);
  int idx = -1;
  for(int k = 0; k < n; k++)
     if(bases[k] == b)
     {
      idx = k;
      break;
     }
  if(idx < 0 && n < STBAYU01_MAX_PAIR_KUNCI)
  {
   bases[n] = b;
   cnts[n] = 0;
   idx = n;
   n++;
  }
  if(idx >= 0)
     cnts[idx]++;
 }
 string json = "{";
 for(int k2 = 0; k2 < n; k2++)
 {
  if(k2 > 0)
     json += ",";
  json += "\"" + bases[k2] + "\":" + IntegerToString(cnts[k2]);
 }
 json += "}";
 return json;
}


//+------------------------------------------------------------------+
//| Kelola posisi Magic 1101: trailing per tick (ExitManager 67.6)   |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Kelola posisi Magic 1101: SL bayangan + kunci modal + trailing    |
//| per TUTUP BAR (STEP 70.7B, anti salah stop). Dipanggil per tick   |
//| seperti dulu; evaluasi sendiri hanya 1x per bar per posisi.       |
//+------------------------------------------------------------------+
void ManagePositions()
  {
   ShadowSinkron();
   //--- STEP 70.8: pagar per pair per TICK - total pair tembus 3.0%
   //--- -> tutup posisi pair itu saja (market), kunci sampai ganti
   //--- hari; posisi pair lain tidak disentuh
   for(int pg = 0; pg < g_pagarN; pg++)
     {
      if(g_pagar[pg].lockPenuh)
         continue;
      string basePg = g_pagar[pg].base;
      //--- STEP 71.5: keputusan per pair 3.0% SATU tempat (FenceGuard);
      //--- FenceGuard memutuskan, ManagePositions mengeksekusi close.
      //--- Pair LAIN tidak disentuh; posisi lama tetap dikelola di bawah.
      if(FencePerPairCek(basePg, g_dayStartEquity, g_cfg))
         TutupPair(basePg);
     }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      int si = ShadowCari(ticket);
      if(si < 0 || g_shadowSLn >= 32)
         continue;
      SymbolSpecs specs = GetSymbolSpecs(sym);
      double pipSize = GetPipSize(sym);
      if(pipSize <= 0.0)
         continue;

      //--- STEP 71.5: blok tutup tengah malam pindah ke LoopWatchdog.mqh
      //--- (TutupMalamJadwal) — dieksekusi loop OnTimer, bukan per tick.
      //--- Fallback tester: OnTimer tidak jalan di tester (69.15) ->
      //--- jadwal tetap dieksekusi dari loop tick bila g_isTester.
      if(g_isTester)
         TutupMalamJadwal();

      //--- restart-safe: SL asli sudah >= breakeven+biaya = kunci modal
      //--- sudah jalan (SL hanya naik, tidak pernah turun)
      //--- STEP 71.9: biaya SATU PINTU (BiayaAggregator) - spread rata20 +
      //--- komisi + swap menginap (menginap=1) masuk kunci modal & BE
      MqlDateTime dtBE71; TimeToStruct(TimeCurrent(), dtBE71);
      double biayaBE = CalcTotalBiayaPips(isBuy ? 1 : -1, 1,
                                          (dtBE71.day_of_week == 3),
                                          BaseDariSimbol(sym));
      double beLevel = isBuy ? entry + biayaBE * pipSize
                             : entry - biayaBE * pipSize;
      //--- STEP 70.12: tahap kunci modal tersimpan & infer restart
      if(g_shadowSL[si].beStage == 0 && curSL > 0.0)
         g_shadowSL[si].beStage =
            (isBuy ? (curSL >= beLevel - pipSize * 0.5)
                   : (curSL <= beLevel + pipSize * 0.5)) ? 2 : 0;
      if(g_shadowSL[si].beStage == 1 && curSL > 0.0)
        {
         //--- tahap1 terkirim; cek tahap2 dari SL (ratchet: tahap2
         //--- selalu lebih baik dari tahap1, arah sama)
         double beHalf = isBuy ? entry + 0.5 * biayaBE * pipSize
                               : entry - 0.5 * biayaBE * pipSize;
         bool sudahTahap2 = isBuy ? (curSL >= beLevel - pipSize * 0.5)
                                  : (curSL <= beLevel + pipSize * 0.5);
         if(sudahTahap2)
            g_shadowSL[si].beStage = 2;
         //--- (selain itu tetap tahap1 - tidak ada aksi)
        }
      g_shadowSL[si].breakevenDone = (g_shadowSL[si].beStage >= 2);

      //--- bayangan utk tampil NEXT: kandidat berikutnya dari harga
      //--- sekarang (hanya INFO; pengiriman tetap tunggu tutup bar)
      if(g_shadowSL[si].breakevenDone)
         g_shadowSL[si].shadowSL =
            UpdateStepTrailing(sym, isBuy, entry, curSL,
                               isBuy ? SymbolInfoDouble(sym, SYMBOL_BID)
                                     : SymbolInfoDouble(sym, SYMBOL_ASK));
      else
         g_shadowSL[si].shadowSL =
            (isBuy ? entry + biayaBE * pipSize
                   : entry - biayaBE * pipSize);

      //--- STEP 70.13 (INFOSAYA): SPIKE SEARAH - SATU-SATUNYA
      //--- PENGECUALIAN tunggu tutup bar. BUY naik tajam > 40 pips
      //--- dalam 5 menit dari entry (SELL cermin): SL langsung ke
      //--- entry + Biaya Asli + 50% profit spike (BUY) / entry -
      //--- Biaya Asli - 50% profit spike (SELL), lewat SL bayangan
      //--- (70.7B) lalu langsung ke broker TANPA tunggu tutup bar.
      //--- Guard RatchetOk 70.11 tetap (SL hanya 1 arah). Profit
      //--- spike < 40 pips / > 5 menit = aturan tutup bar biasa.
      double bidSpike = SymbolInfoDouble(sym, SYMBOL_BID);
      double askSpike = SymbolInfoDouble(sym, SYMBOL_ASK);
      double profitSpike = isBuy ? (bidSpike - entry) / pipSize
                                 : (entry - askSpike) / pipSize;
      datetime tEntry = (datetime)PositionGetInteger(POSITION_TIME);
      if(profitSpike >= g_cfg.spikeSearahPips && TimeCurrent() - tEntry <= g_cfg.spikeSearahDetik) // 71.9: SATU SUMBER
        {
         string baseS = BaseDariSimbol(sym);
         double biayaPairS = CalcTotalBiayaPips(0, 0, false, baseS);
         double kunciPips = biayaPairS + 0.5 * profitSpike;
         double slTgtS = NormalizeDouble(isBuy
                                         ? entry + kunciPips * pipSize
                                         : entry - kunciPips * pipSize,
                                         specs.Digits);
         bool RatchetOkSpike = SlRatchetOk(isBuy, slTgtS, curSL); // 71.9: SATU ratchet
         if(RatchetOkSpike && ShadowKirimSL(ticket, sym, slTgtS))
           {
            g_shadowSL[si].shadowSL = slTgtS;
            Print("KUNCI_SPIKE_SEARAH ", (isBuy ? "BUY" : "SELL"),
                  " #", ticket, " entry=", DoubleToString(entry, 5),
                  " profitSpike=", DoubleToString(profitSpike, 1),
                  " pips dalam 5 menit biayaAsli=",
                  DoubleToString(biayaPairS, 2), " - SL langsung -> ",
                  DoubleToString(slTgtS, 5),
                  " (entry+biaya+50% profit spike, tanpa tunggu tutup bar) (70.13)");
            SpLastSet(baseS, "KUNCI_SPIKE_SEARAH " + (isBuy ? "BUY" : "SELL"));
           }
        }
      //--- STEP 71.9: gerbang TUTUP BAR SATU SUMBER (SL/ShadowSl.mqh):
      //--- evaluasi bayangan hanya 1x per bar tutup (anti salah stop).
      if(!ShadowBarTutupSiap(si, sym))
         continue;
      double close1 = iClose(sym, PERIOD_CURRENT, 1); // harga tutup bar
      if(close1 <= 0.0)
         continue;

      //--- STEP 70.9: KOREKSI SL TIDAK WAJAR (cermin BUY/SELL) -
      //--- jarak SL dari entry harus <= slPips (60) + toleransi stop
      //--- level. SELL dengan SL 1.55205 saat entry 1.08 (jarak ~4675
      //--- pips) = warisan posisi lama (order binary lama utk pair
      //--- salah simbol, SL dihitung dari harga pair lain). EA
      //--- memperbaiki lewat SL anti salah stop: bayangan = SL awal
      //--- yang benar (CalcInitialSL), dikirim SETELAH 1 bar tutup.
      //--- batas wajar = SL TIDAK BOLEH melampaui SL keras: SELL wajar
      //--- di [harga..entry+60pips] (SL di atas entry+60 = tidak wajar,
      //--- contoh warisan 1.55205); BUY wajar di [entry-60pips..harga].
      //--- SL hasil trailing (SELL di bawah entry / BUY di atas entry)
      //--- = WAJAR (SL ikut profit, jarak dari entry boleh > 60).
      //--- toleransi +10 pips: SL diset dari harga SINYAL (slippage
      //--- fill beberapa pips wajar); yang ditangkap hanya SL nyata
      //--- tidak wajar (contoh warisan 1.55205 = jarak ribuan pips)
      double slJarakMaks = (g_cfg.slPips + g_cfg.slKoreksiToleransiPips) * pipSize; // 71.9: SATU SUMBER
      bool slTidakWajar =
         (curSL <= 0.0) ||
         (isBuy ? (curSL < entry - slJarakMaks)
                : (curSL > entry + slJarakMaks));
      if(slTidakWajar)
        {
         //--- koreksi pakai SL ATR pair (70.12)
         double slBenar = CalcInitialSL(BaseDariSimbol(sym), isBuy, entry,
                                        SLAwalPipsKelas(BaseDariSimbol(sym)));
         if(slBenar > 0.0)
           {
            //--- STEP 70.11 ratchet juga utk koreksi: SL asli tidak
            //--- pernah ditarik mundur (BUY naik saja / SELL turun saja)
            bool RatchetOkKoreksi = SlRatchetOk(isBuy, slBenar, curSL); // 71.9: SATU ratchet
            Print("SL TIDAK WAJAR ", (isBuy ? "BUY" : "SELL"), " #", ticket,
                  " entry=", DoubleToString(entry, 5),
                  " SL lama=", (curSL > 0.0 ? DoubleToString(curSL, 5) : "kosong"),
                  " - bayangan koreksi=",
                  DoubleToString(slBenar, 5), " menunggu tutup bar");
            g_shadowSL[si].shadowSL = slBenar;
            if(RatchetOkKoreksi && ShadowKirimSL(ticket, sym, slBenar))
               Print("SL BAYANGAN TERKIRIM (koreksi) #", ticket,
                     " SL asli -> ", DoubleToString(slBenar, 5),
                     " (SL awal yang benar: entry ",
                     (isBuy ? "- 60 pips" : "+ 60 pips"), ")");
           }
         continue; // koreksi dulu; kunci modal/trailing jalan bar berikut
  }
      //--- STEP 71.9: kunci modal + trailing RUNNER dievaluasi SATU
      //--- tempat (Exit/TrailingExit.mqh); kirim SL tetap jalur lama
      //--- (ShadowKirimSL) - tidak ada jalur eksekusi baru.
      TrailingExitEvalBar(ticket, sym, isBuy, entry, curSL, si, close1,
                          biayaBE, g_cfg);
     }
        }

//+------------------------------------------------------------------+
//| Heartbeat ke NEXT (1 detik). Gagal = counter naik, fallback      |
//| lokal (autopilot tetap jalan pakai config lokal).                |
//+------------------------------------------------------------------+
void SendHeartbeat()
  {
   //--- STEP 69.15: Tester = tanpa heartbeat ke NEXT (EA trade tanpa NEXT)
   if(g_isTester)
      return;
   //--- STEP 69.2: "kalau waktunya" — maks 1x per detik (OnTimer 1s
   //--- dan OnTick langkah b sama-sama memanggil; throttle dedupe)
   if(TimeCurrent() == g_lastHbSent)
      return;
   g_lastHbSent = TimeCurrent();

   string bases[3];
   for(int i = 0; i < 3 && i < ArraySize(g_cfg.pairsBase); i++)
      bases[i] = g_cfg.pairsBase[i];
   string rates = BuildRatesJson(bases);

   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double fl  = eq - bal;
 //--- STEP 717.15: margin level utk dashboard (pass-through murni);
 //--- margin 0 (tak ada posisi) = ACCOUNT_MARGIN_LEVEL tak bermakna
 //--- -> kirim null agar UI tetap jujur "Menunggu data broker dari EA"
 double margin = AccountInfoDouble(ACCOUNT_MARGIN);
 double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
 long leverage = AccountInfoInteger(ACCOUNT_LEVERAGE);
 double marginLevel = (margin > 0.0) ? AccountInfoDouble(ACCOUNT_MARGIN_LEVEL) : 0.0;
   int    open = CountMagicPositions();
   double ddToday = (g_dayStartEquity > 0.0)
                    ? MathMax(0.0, (g_dayStartEquity - eq) / g_dayStartEquity * 100.0) : 0.0;
   //--- STEP 718.3: LAPORAN HARI INI dari akun EA (history deal
   //--- hari ini + floating) - NEXT hanya menampilkan, dilarang hitung
   datetime awalHari718 = (datetime)(g_dayStamp * 86400);
   double profitHari718 = 0.0;
   int tradeHari718 = 0, menangHari718 = 0, kalahHari718 = 0;
   if(HistorySelect(awalHari718, TimeCurrent()))
     {
      int totalDeal718 = HistoryDealsTotal();
      for(int hd718 = 0; hd718 < totalDeal718; hd718++)
        {
         ulong tiketDeal718 = HistoryDealGetTicket(hd718);
         if(tiketDeal718 == 0)
            continue;
         if((long)HistoryDealGetInteger(tiketDeal718, DEAL_MAGIC) != g_cfg.magic)
            continue;
         long entry718 = HistoryDealGetInteger(tiketDeal718, DEAL_ENTRY);
         if(entry718 != DEAL_ENTRY_OUT && entry718 != DEAL_ENTRY_OUT_BY)
            continue;
         double p718 = HistoryDealGetDouble(tiketDeal718, DEAL_PROFIT)
                     + HistoryDealGetDouble(tiketDeal718, DEAL_SWAP)
                     + HistoryDealGetDouble(tiketDeal718, DEAL_COMMISSION);
         profitHari718 += p718;
         tradeHari718++;
         if(p718 > 0.0)
            menangHari718++;
         else if(p718 < 0.0)
            kalahHari718++;
        }
     }
   double winrateHari718 = (tradeHari718 > 0)
                           ? (double)menangHari718 * 100.0 / (double)tradeHari718
                           : 0.0;
   string tgl718 = TimeToString(TimeCurrent(), TIME_DATE);
   StringReplace(tgl718, ".", "-");

   string status = (g_statusOverride != "")
                   ? g_statusOverride
                   : (open > 0 ? "IN_TRADE" : "SCANNING");
   //--- STEP 21.0: field akun/terminal ASLI dari fungsi MQL5 (bukan angka
   //--- tulis) — mt5Login (ACCOUNT_LOGIN), terminalConnected
   //--- (TERMINAL_CONNECTED), eaVersion (SATU SUMBER StrategyConfig),
   //--- mt5Build (TERMINAL_BUILD), ping/pingLast (TERMINAL_PING_LAST ms).
   long    login            = AccountInfoInteger(ACCOUNT_LOGIN);
   bool    termConnected    = TerminalInfoInteger(TERMINAL_CONNECTED) != 0;
   long    build            = TerminalInfoInteger(TERMINAL_BUILD);
   long    pingTerminalMs   = TerminalInfoInteger(TERMINAL_PING_LAST);
   string json = "{";
   json += "\"token\":\"" + g_token + "\"";
   json += ",\"time\":\"" + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + "\"";
   json += ",\"status\":\"" + status + "\"";
   json += ",\"isKilled\":" + (g_killSwitchActive ? "true" : "false"); // STEP 69.0
   json += ",\"balance\":" + DoubleToString(bal, 2);
   json += ",\"equity\":" + DoubleToString(eq, 2);
   json += ",\"floating\":" + DoubleToString(fl, 2);
 json += ",\"marginLevel\":" + (marginLevel > 0.0 ? DoubleToString(marginLevel, 2) : "null");
 json += ",\"margin\":" + DoubleToString(margin, 2);
 json += ",\"freeMargin\":" + DoubleToString(freeMargin, 2);
 json += ",\"leverage\":" + IntegerToString((int)leverage);
   json += ",\"drawdownToday\":" + DoubleToString(ddToday, 2);
   json += ",\"drawdownWeekly\":0";
   json += ",\"mt5Login\":\"" + IntegerToString(login) + "\"";
   json += ",\"terminalConnected\":" + (termConnected ? "true" : "false");
   json += ",\"eaVersion\":\"" + STBAYU01_VERSION + "\"";
   json += ",\"mt5Build\":" + IntegerToString(build);
   json += ",\"ping\":" + IntegerToString(pingTerminalMs);
   json += ",\"pingLast\":" + IntegerToString(pingTerminalMs);
   //--- STEP 70.4: waktu + eksekusi resolver (offset & sesi dari
   //--- NewsGate via waktu server broker; filling dari broker)
   WaktuSesi ws = WaktuSesiSekarang();
   json += ",\"waktuServer\":\"" + TimeToString(ws.waktuServer, TIME_DATE | TIME_SECONDS) + "\"";
   json += ",\"gmtOffset\":" + DoubleToString(ws.offsetJam, 1);
   json += ",\"sesiLondon\":" + (ws.london ? "true" : "false");
   json += ",\"sesiNewYork\":" + (ws.newyork ? "true" : "false");
   json += ",\"sesiAsia\":" + (ws.asia ? "true" : "false");
 json += ",\"session\":{\"asia\":" + (ws.asia ? "true" : "false") +
             ",\"london\":" + (ws.london ? "true" : "false") +
             ",\"newYork\":" + (ws.newyork ? "true" : "false") + "}";
   json += ",\"fillingMode\":\"" + FillingNama(PilihFillingMode(g_symbol)) + "\"";
   json += ",\"orderDelayMs\":" + IntegerToString(g_delayMsAvg);
   json += ",\"strategyId\":\"STBAYU01\",\"magic\":" + IntegerToString(g_cfg.magic);
   json += ",\"autopilot\":" + (AUTOPILOT ? "true" : "false");
   json += ",\"rates\":" + rates;
   json += ",\"goodPairs\":" + g_goodPairsJson; // STEP 69.8
   //--- STEP 69.13: jumlah pair kandidat hasil scan broker (data asli)
   json += ",\"kandidatCount\":" + IntegerToString(g_kandidatN);
   json += ",\"pairsScanned\":" + IntegerToString(g_pairsScanned);
   string kplist = "";
   for(int k = 0; k < g_kandidatN; k++)
     {
      if(k > 0)
         kplist += ",";
      kplist += "\"" + g_kandidat[k] + "\"";
     }
   json += ",\"kandidatPairs\":[" + kplist + "]";
   //--- STEP 70.18: INFO AKUN (data asli akun yang dipakai EA,
   //--- bukan tebakan): broker, login, currency, dan status
   //--- suffix (Suffix # / Suffix .m / Tanpa Suffix) dari
   //--- simbol chart vs potongan satu sumber.
   string akunSfxNama = "Tanpa Suffix";
   string akunSfxStr = "";
   string simChart = _Symbol;
   string baseChart = PotongSuffixSimbol(simChart);
   if(StringLen(simChart) > StringLen(baseChart))
     {
      akunSfxStr = StringSubstr(simChart, StringLen(baseChart));
      akunSfxNama = "Suffix " + akunSfxStr;
     }
   json += ",\"infoAkun\":{" +
           "\"broker\":\"" + AccountInfoString(ACCOUNT_COMPANY) + "\"," +
           "\"login\":\"" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "\"," +
         //--- STEP 70.20: server + balance akun yang sedang jalan
         "\"server\":\"" + AccountInfoString(ACCOUNT_SERVER) + "\"," +
         "\"balance\":" + DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2) + "," +
           "\"currency\":\"" + AccountInfoString(ACCOUNT_CURRENCY) + "\"," +
           "\"symbol\":\"" + simChart + "\"," +
           "\"suffix\":\"" + akunSfxStr + "\"," +
           "\"suffixNama\":\"" + akunSfxNama + "\"," +
           "\"tipeAkun\":\"" + g_akunTipeNama71 + "\"," +
           "\"tipeAsal\":\"" + BersihJson21(g_akunTipeAsal71) + "\"}";
   //--- STEP 70.12: SKOR ENTRY TERAKHIR + status filter (info
   //--- tampil NEXT) - dari evaluasi entry terakhir, bukan karangan
   json += ",\"skorEntry\":{" +
           "\"p\":\"" + g_skorLast.base + "\"," +
           "\"skor\":" + DoubleToString(g_skorLast.skor, 1) +
           ",\"adx\":" + DoubleToString(g_skorLast.adx, 1) +
           ",\"rsi\":" + DoubleToString(g_skorLast.rsi, 1) +
           ",\"volRatio\":" + DoubleToString(g_skorLast.volRatio, 2) +
           ",\"volSkor\":" + DoubleToString(g_skorLast.volSkor, 0) +
           ",\"spreadNow\":" + DoubleToString(g_skorLast.spreadNow, 2) +
           ",\"spreadRata\":" + DoubleToString(g_skorLast.spreadRata, 2) +
           ",\"status\":\"" + g_skorLast.status + "\"}";
   //--- STEP 70.13: status spike terakhir (info NEXT, data asli)
   json += ",\"statusSpike\":{" +
           "\"p\":\"" + g_spLastPair + "\"," +
           "\"ket\":\"" + g_spLastKet + "\"," +
           "\"jam\":\"" +
           (g_spLastJam > 0
              ? TimeToString(g_spLastJam, TIME_DATE | TIME_SECONDS) : "") +
           "\"}";
   //--- STEP 70.14: mode + jumlah kelas + skor pair top 8 (top 4 aktif)
   json += ",\"modeKelas\":" + IntegerToString(g_modeKelas) +
           ",\"modeKelasNama\":\"" + ModeKelasNama(g_modeKelas) + "\"";
   json += ",\"kelasCount\":{\"FOREX\":" + IntegerToString(g_kelasCount[0]) +
           ",\"METAL\":" + IntegerToString(g_kelasCount[1]) +
           ",\"CRYPTO\":" + IntegerToString(g_kelasCount[2]) +
           ",\"STOCK\":" + IntegerToString(g_kelasCount[3]) +
           ",\"ENERGI\":" + IntegerToString(g_kelasCount[4]) +
           ",\"INDEKS\":" + IntegerToString(g_kelasCount[5]) +
           ",\"LAINNYA\":" + IntegerToString(g_kelasCount[6]) + "}";
   //--- STEP 70.21: exclude list + PAIRSUPPORT + daftar pair/kelas
   string exJson21 = "[";
   for(int ex21 = 0; ex21 < g_excludeN; ex21++)
     {
      if(ex21 > 0)
         exJson21 += ",";
      exJson21 += "\"" + g_excludePair[ex21] + "\"";
     }
   exJson21 += "]";
   json += ",\"excludeList\":" + exJson21;
   string psJson21 = "[";
   for(int ps21 = 0; ps21 < g_pairSupportN; ps21++)
     {
      if(ps21 > 0)
         psJson21 += ",";
      psJson21 += "{\"p\":\"" + g_pairSupport[ps21].base + "\"," +
                  "\"slMin\":" + IntegerToString(g_pairSupport[ps21].slMinPips) + "," +
                  "\"slMaks\":" + IntegerToString(g_pairSupport[ps21].slMaksPips) + "," +
                  "\"atrMin\":" + IntegerToString(g_pairSupport[ps21].atrMinPips) + "," +
                  "\"atrMaks\":" + IntegerToString(g_pairSupport[ps21].atrMaksPips) + "," +
                  "\"lotKali\":" + DoubleToString(g_pairSupport[ps21].lotKali, 2) + "}";
     }
   psJson21 += "]";
   json += ",\"pairSupport\":" + psJson21;
   json += ",\"skorPair\":" + g_skorPairJson;
   //--- STEP 71.8: antrian Top-4 (urut skor) + yang ditolak (pagar/badai/korelasi/posisi)
   json += ",\"antrianTop4\":" + g_antrianJson71;
   //--- STEP 70.15: log eksekusi (fakta, maks 20 entri) + status badai
   json += ",\"logEksekusi\":" + FaktaEksekusiJson();
   json += ",\"statusBadai\":" + BadaiStatusJson();
   //--- STEP 718.3: laporan hari ini (closed + floating, trade,
   //--- menang/kalah/winrate, drawdown, jumlah BLOK - dari EA)
   json += ",\"laporanHariIni\":{" +
           "\"tanggal\":\"" + tgl718 + "\"," +
           "\"profitHariIni\":" + DoubleToString(profitHari718 + fl, 2) + "," +
           "\"floating\":" + DoubleToString(fl, 2) + "," +
           "\"jumlahTrade\":" + IntegerToString(tradeHari718) + "," +
           "\"menang\":" + IntegerToString(menangHari718) + "," +
           "\"kalah\":" + IntegerToString(kalahHari718) + "," +
           "\"winrate\":" + DoubleToString(winrateHari718, 1) + "," +
           "\"drawdownHariIni\":" + DoubleToString(ddToday, 2) + "," +
           "\"jumlahBlok\":" + IntegerToString(g_blokHariIni) + "}";
   //--- STEP 70.23A: audit Biaya Asli semua pair (kartu Audit Biaya)
   json += ",\"auditBiaya\":" +
           (StringLen(g_auditBiayaJson) > 0 ? g_auditBiayaJson : "{}");
//--- STEP 70.6: posisi aktif per pair (base dgn alias) utk tampil
//--- kunci per pair di NEXT (info, bukan larangan)
json += ",\"posisiPerPair\":" + PosisiPerPairJson();
//--- STEP 70.7B: SL asli (di broker) + SL bayangan (menunggu tutup
//--- bar) per posisi Magic 1101 - info real utk tampil NEXT. Bukan
//--- dummy; tanpa posisi = array kosong (NEXT tampil "Belum ada").
string slList = "[";
int slN = 0;
for(int i = PositionsTotal() - 1; i >= 0 && slN < 32; i--)
  {
   ulong ticket = PositionGetTicket(i);
   if(ticket == 0)
      continue;
   if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
      continue;
   string symSL = PositionGetString(POSITION_SYMBOL);
   bool isBuySL = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double entrySL = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSLSL = PositionGetDouble(POSITION_SL);
   double pipSL = GetPipSize(symSL);
   if(pipSL <= 0.0)
      continue;
   double biayaSL = BiayaSpreadRata20Pips(symSL) + BiayaKomisiPips(symSL);
   double beLvl = isBuySL ? entrySL + biayaSL * pipSL
                          : entrySL - biayaSL * pipSL;
   int siSL = ShadowCari(ticket);
   double shadow = (siSL >= 0) ? g_shadowSL[siSL].shadowSL : 0.0;
   bool beDone = (siSL >= 0) ? g_shadowSL[siSL].breakevenDone
                             : (isBuySL ? (curSLSL >= beLvl - pipSL * 0.5)
                                        : (curSLSL <= beLvl + pipSL * 0.5));
   //--- bayangan utk tampil: kandidat berikutnya (trailing dulu bila
   //--- kunci modal selesai; kalau belum = level breakeven+biaya)
   if(shadow <= 0.0)
      shadow = beLvl;
   if(shadow > 0.0)
     {
      string baseSL = BaseDariSimbol(symSL);
      if(slN > 0)
         slList += ",";
      slList += "{\"t\":" + IntegerToString((long)ticket) +
                ",\"p\":\"" + baseSL + "\"," +
                "\"sl\":" + DoubleToString(curSLSL, 5) +
                ",\"ss\":" + DoubleToString(shadow, 5) +
                ",\"be\":" + (beDone ? "true" : "false") +
                ",\"d\":\"" + (isBuySL ? "BUY" : "SELL") + "\"," +
                "\"pl\":" + (beDone ? "true" : "false") +
                ",\"bePips\":" + DoubleToString(beDone ?
                  MathMax(0.0, (isBuySL ? (curSLSL - entrySL)
                                        : (entrySL - curSLSL)) / pipSL) : 0.0, 1) +
                "}";
      
slN++;
     }
  }
slList += "]";
json += ",\"posisiSL\":" + slList;

//--- STEP 70.10: PAKET BIAYA LENGKAP PER PAIR dari RiskManager
//--- (BiayaPaketPairJson) - NEXT hanya menampilkan, tidak hitung
//--- ulang. Semua pair kandidat (data broker asli per pair).
string biayaList = "[";
bool biayaPertama = true;
for(int bc = 0; bc < g_kandidatN && bc < 32; bc++)
  {
   string bj = BiayaPaketPairJson(g_kandidat[bc]);
   if(bj == "")
      continue;
   if(!biayaPertama)
      biayaList += ",";
   biayaList += bj;
   biayaPertama = false;
  }
biayaList += "]";
json += ",\"biayaPerPair\":" + biayaList;

//--- STEP 71.3 (hutang 71.2): symbolInfo + digits DARI DATA BROKER
//--- (SymbolSpecs) utk semua kandidat — NEXT pakai ini agar batas
//--- PAIR_MAX_SPREAD terisi otomatis dari digits broker (bukan
//--- manual, bukan 3 pips karangan). Pair tanpa data sah dilepas.
string siList = "{";
bool siPertama = true;
for(int sc71 = 0; sc71 < g_kandidatN && sc71 < 32; sc71++)
  {
   string baseS = g_kandidat[sc71];
   string symS = ResolveSymbol(baseS);
   if(symS == "")
      continue; // jujur: tidak ada di broker -> dilepas
   SymbolSpecs spS = GetSymbolSpecs(symS);
   double pipS = GetPipSize(symS);
   if(pipS <= 0.0 || spS.Point <= 0.0 || spS.Digits <= 0)
      continue; // data tidak sah -> jangan kirim palsu
   if(!siPertama)
      siList += ",";
   siList += "\"" + baseS + "\":{\"base\":\"" + baseS +
             "\",\"symbol\":\"" + symS +
             "\",\"digits\":" + IntegerToString(spS.Digits) +
             ",\"point\":" + DoubleToString(spS.Point, 12) +
             ",\"tickSize\":" + DoubleToString(spS.TickSize, 12) +
             ",\"tickValue\":" + DoubleToString(spS.TickValue, 6) +
             ",\"contractSize\":" + DoubleToString(spS.Contract, 2) +
             ",\"pipSize\":" + DoubleToString(pipS, 12) +
             ",\"available\":" +
             (TradeModePair(symS) != SYMBOL_TRADE_MODE_DISABLED
                ? "true" : "false") + "}";
   siPertama = false;
  }
siList += "}";
json += ",\"symbolInfo\":" + siList;

//--- STEP 71.4: status sizing lot per kandidat (dari LotCalculator
//--- 67.3 + MarginGuard) — NEXT tampil apa adanya; kosong/belum ada
//--- evaluasi = Menunggu data broker (BUKAN 0).
string lotStatusList = "[";
for(int ls71 = 0; ls71 < g_lotStatusN71 && ls71 < STBAYU01_MAX_LOTSTATUS; ls71++)
  {
   if(ls71 > 0)
      lotStatusList += ",";
   string al71 = g_lotStatusAlasan71[ls71];
   StringReplace(al71, "\\", "/"); // JSON escape: backslash dulu
   StringReplace(al71, "\"", "'"); // lalu tanda kutip -> apostrof
   lotStatusList += "{\"p\":\"" + g_lotStatusBase71[ls71] +
                    "\",\"status\":\"" + g_lotStatusNama71[ls71] +
                    "\",\"alasan\":\"" + al71 + "\"}";
  }
lotStatusList += "]";
json += ",\"lotStatus\":" + lotStatusList;

//--- STEP 70.20: CEK PER KELAS minimal 1 pair - kandidat, skor
//--- (rincian ADX/RSI/vol/spread/ATR), harga broker, Biaya Asli dan
//--- status semuanya dari EA/broker asli, bukan dummy. Kelas tanpa
//--- kandidat di mode ini tidak tampil = jujur tidak dites di mode
//--- itu; kelasCount tetap menunjukkan kemampuan broker.
string ck20 = "[";
bool ckFirst20 = true;
MqlDateTime dtCk20;
TimeToStruct(TimeCurrent(), dtCk20);
bool ckRabu20 = (dtCk20.day_of_week == 3);
int kelasCk20List[7] = {KELAS_FOREX, KELAS_METAL, KELAS_CRYPTO, KELAS_STOCK,
                       KELAS_ENERGI, KELAS_INDEKS, KELAS_LAINNYA};
for(int kIdx20 = 0; kIdx20 < 7; kIdx20++)
 {
  int kelasCk20 = kelasCk20List[kIdx20];
  int ciCek20 = -1;
  for(int si20 = 0; si20 < g_skorN; si20++)
    if(g_skorList[si20].kelas == kelasCk20)
     {
      ciCek20 = si20;
      break;
     }
  if(ciCek20 < 0)
    continue;
  string baseCk20 = g_skorList[ciCek20].base;
  string symCek20 = ResolveSymbol(baseCk20);
  string status20 = "MENUNGGU";
  double harga20 = 0.0;
  double biaya20 = 0.0;
  if(symCek20 != "")
   {
    int tm20 = (int)SymbolInfoInteger(symCek20, SYMBOL_TRADE_MODE);
    if(tm20 == SYMBOL_TRADE_MODE_DISABLED ||
       tm20 == SYMBOL_TRADE_MODE_CLOSEONLY)
      status20 = "DISABLE";
    else if(GetSpreadPips(symCek20) > g_cfg.maxSpreadPips)
      status20 = "CADANGAN";
    else if(tm20 == SYMBOL_TRADE_MODE_LONGONLY ||
            tm20 == SYMBOL_TRADE_MODE_SHORTONLY)
      status20 = "CADANGAN";
    else
      status20 = "AKTIF";
    harga20 = SymbolInfoDouble(symCek20, SYMBOL_ASK);
    biaya20 = CalcTotalBiayaPips(0, 1, ckRabu20, baseCk20); // cekKelas: termahal
   }
  if(!ckFirst20)
    ck20 += ","; // koma antar item cekKelas (70.20 fix builder)
  ck20 += "{\"kelas\":\"" + KelasNama(kelasCk20) + "\",\"p\":\"" + baseCk20 + "\"";
  ck20 += ",\"harga\":" + DoubleToString(harga20, 5);
  ck20 += ",\"spread\":" + DoubleToString(g_skorList[ciCek20].spNow, 2);
  ck20 += ",\"biayaPips\":" + DoubleToString(biaya20, 2);
  ck20 += ",\"komisiSumber\":" + IntegerToString(g_komisiSumberTerakhir); // 0 belum deal, 1 gratis terbukti, 2 ada komisi
  ck20 += ",\"skor\":" + DoubleToString(g_skorList[ciCek20].skor, 1);
  ck20 += ",\"adx\":" + DoubleToString(g_skorList[ciCek20].adx, 1);
  ck20 += ",\"rsi\":" + DoubleToString(g_skorList[ciCek20].rsi, 1);
  ck20 += ",\"vol\":" + DoubleToString(g_skorList[ciCek20].volRatio, 2);
  ck20 += ",\"atr\":" + DoubleToString(g_skorList[ciCek20].atrPips, 1);
  ck20 += ",\"status\":\"" + status20 + "\"}";
  ckFirst20 = false;
 }
ck20 += "]";
json += ",\"cekKelas\":" + ck20;

//--- STEP 70.8: pagar per pair utk tampil NEXT (info real, bukan
//--- dummy): pair dgn posisi aktif ATAU realized != 0 ATAU terkunci.
string pagarList = "[";
int pagarCnt = 0;
{
 string pairList[128];
 int pairListN = 0;
 for(int i = PositionsTotal() - 1; i >= 0 && pairListN < 128; i--)
  {
   ulong ticket = PositionGetTicket(i);
   if(ticket == 0)
      continue;
   if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
      continue;
   string b2 = BaseDariSimbol(PositionGetString(POSITION_SYMBOL));
   bool ada = false;
   for(int k = 0; k < pairListN; k++)
      if(pairList[k] == b2)
        {
         ada = true;
         break;
        }
   if(!ada)
     {
      pairList[pairListN] = b2;
      pairListN++;
     }
  }
 for(int k2 = 0; k2 < g_pagarN && pairListN < 128; k2++)
  {
   bool ada2 = false;
   for(int k3 = 0; k3 < pairListN; k3++)
      if(pairList[k3] == g_pagar[k2].base)
        {
         ada2 = true;
         break;
        }
   if(!ada2 && (g_pagar[k2].realizedNet != 0.0 || g_pagar[k2].lockPenuh))
     {
      pairList[pairListN] = g_pagar[k2].base;
      pairListN++;
     }
  }
 for(int k4 = 0; k4 < pairListN; k4++)
  {
   string b3 = pairList[k4];
   int idxP = PagarIdx(b3);
   if(idxP < 0)
      continue;
   double rReal = (g_pagar[idxP].realizedNet < 0.0)
                  ? -g_pagar[idxP].realizedNet : 0.0;
   double rFloat = PagarFloatingLoss(b3);
   double totPct = (g_dayStartEquity > 0.0)
                   ? (rReal + rFloat) / g_dayStartEquity * 100.0 : 0.0;
   double sisaPct = g_cfg.dailyHardStopOuter - totPct;
   if(pagarCnt > 0)
      pagarList += ",";
   pagarList += "{\"p\":\"" + b3 + "\"," +
                "\"r\":" + DoubleToString(rReal / (g_dayStartEquity > 0.0 ? g_dayStartEquity : 1.0) * 100.0, 3) +
                ",\"f\":" + DoubleToString(rFloat / (g_dayStartEquity > 0.0 ? g_dayStartEquity : 1.0) * 100.0, 3) +
                ",\"t\":" + DoubleToString(totPct, 3) +
                ",\"s\":" + DoubleToString(sisaPct, 3) +
                ",\"lock\":" + (g_pagar[idxP].lockPenuh ? "true" : "false") + "}";
   pagarCnt++;
  }
}
pagarList += "]";
json += ",\"pagarPerPair\":" + pagarList;
//--- STEP 70.7 lanjut: detail posisi REAL utk Transaksi Berjalan
//--- di NEXT (pair base, arah, lot, entry, SL, TP, profit, waktu buka).
//--- undefined tidak relevan: array selalu dikirim (kosong = []).
string posList = "[";
int posN = 0;
for(int i = PositionsTotal() - 1; i >= 0 && posN < 32; i--)
  {
   ulong ticket = PositionGetTicket(i);
   if(ticket == 0)
      continue;
   if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
      continue;
   string symP = PositionGetString(POSITION_SYMBOL);
   bool isBuyP = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   //--- STEP 718: field dashboard dari state EA (bukan hitungan NEXT)
   int siP718 = ShadowCari(ticket);
   double shadowP718 = (siP718 >= 0) ? g_shadowSL[siP718].shadowSL : 0.0;
   int kunciP718 = (siP718 >= 0) ? g_shadowSL[siP718].beStage : 0;
   //--- jalur A/B dari catatan Pipeline saat entry (null bila tak ada)
   string jalurP718 = JalurPosisiAmbil(ticket);
   //--- trailing = ambang TrailingExit EA (15 tahap kunci 1, 25 tahap 2)
   double trailP718 = (kunciP718 >= 2) ? g_cfg.kunciTahap2Pips
                                       : g_cfg.kunciBreakevenPips;
   //--- takeProfitLock = level kunci modal (entry +/- biaya entry)
   double biayaP718 = BiayaSpreadRata20Pips(symP) + BiayaKomisiPips(symP);
   double pipP718 = GetPipSize(symP);
   double entryP718 = PositionGetDouble(POSITION_PRICE_OPEN);
   double tpLockP718 = (pipP718 > 0.0)
                        ? (isBuyP ? entryP718 + biayaP718 * pipP718
                                  : entryP718 - biayaP718 * pipP718)
                        : 0.0;
   if(posN > 0)
      posList += ",";
   posList += "{\"pair\":\"" + BaseDariSimbol(symP) + "\"," +
              "\"strategyId\":\"" + g_cfg.id + "\"," +
              "\"direction\":\"" + (isBuyP ? "BUY" : "SELL") + "\"," +
              "\"lot\":" + DoubleToString(PositionGetDouble(POSITION_VOLUME), 2) +
              ",\"entry\":" + DoubleToString(PositionGetDouble(POSITION_PRICE_OPEN), 5) +
              ",\"sl\":" + DoubleToString(PositionGetDouble(POSITION_SL), 5) +
              ",\"tp\":" + DoubleToString(PositionGetDouble(POSITION_TP), 5) +
              ",\"profit\":" + DoubleToString(PositionGetDouble(POSITION_PROFIT), 2) +
              ",\"ot\":" + IntegerToString((long)PositionGetInteger(POSITION_TIME)) +
              ",\"arah\":\"" + (isBuyP ? "BUY" : "SELL") + "\"," +
              "\"slRatchet\":" + DoubleToString(PositionGetDouble(POSITION_SL), 5) +
              ",\"shadowSl\":" + (shadowP718 > 0.0 ? DoubleToString(shadowP718, 5) : "null") +
              ",\"trailing\":" + DoubleToString(trailP718, 1) +
              ",\"jalur\":" + (StringLen(jalurP718) > 0
                                 ? "\"" + jalurP718 + "\"" : "null") + // FIX: dulu "\\"" (JSON rusak)
              ",\"takeProfitLock\":" + (tpLockP718 > 0.0
                                 ? DoubleToString(tpLockP718, 5) : "null") +
              "}";
   posN++;
  }
posList += "]";
json += ",\"positions\":" + posList;   json += "}";

   char post[];
   StringToCharArray(json, post, 0, StringLen(json));
   char result[];
   string rh;
   ResetLastError();
   int res = WebRequest("POST", NEXT_URL + "/api/heartbeat",
                        "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\n",
                        5000, post, result, rh);
   if(res == 200 || res == 401)
     {
      if(res == 401)
        {
         if(g_hbFail == 0)
            Print("Heartbeat 401 - TOKEN SALAH (token: ",
                  (StringLen(g_token) > 4 ? "****" + StringSubstr(g_token, StringLen(g_token) - 4) : g_token),
                  ")");
         g_hbFail++;
         SafeModeHbCatat(false); // 401 = kirim gagal (token)
         return;
        }
      if(g_hbFail >= 3)
         Print("Heartbeat OK lagi - fallback lokal selesai");
      g_hbFail = 0;
      SafeModeHbCatat(true); // STEP 71.5: koneksi OK -> SAFE_MODE lepas
     }
   else
     {
      g_hbFail++;
      if(g_hbFail == 1)
         Print("NEXT tidak merespon, WebRequest res=", res,
               " err=", GetLastError());
      if(g_hbFail == 3)
         Print("NEXT tidak merespon (fallback lokal aktif — autopilot tetap pakai config lokal)");
      SafeModeHbCatat(false); // STEP 71.5: gagal -> counter SAFE_MODE
     }
  }

//+------------------------------------------------------------------+
//| STEP 22.8 (SPEC USER): FetchKillStatusFromNext — GET /api/kill    |
//| -> true bila isKilled, false bila hidup; gagal = nilai terakhir.  |
//+------------------------------------------------------------------+
bool FetchKillStatusFromNext()
  {
   char postData[];
   char resultData[];
   string resultHeaders;
   ResetLastError();
   int res = WebRequest("GET", NEXT_URL + "/api/kill",
                        "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\nConnection: close\r\n",
                        2000, postData, resultData, resultHeaders);
   if(res == -1)
      return g_killSwitchActive;

   string text = CharArrayToString(resultData);
   if(StringFind(text, "\"isKilled\":true") >= 0)
      return true;
   if(StringFind(text, "\"isKilled\":false") >= 0)
      return false;
   return g_killSwitchActive;
  }

//+------------------------------------------------------------------+
//| STEP 22.8: FetchKillState — GET /api/kill -> latch KILLED bila    |
//| killActive true (kill bertahan restart EA & NEXT; hanya START      |
//| manual dari tombol BATALKAN KILL yang melepasnya).                 |
//+------------------------------------------------------------------+
void FetchKillState()
  {
   if(MQLInfoInteger(MQL_TESTER))
      return;

   char data[];
   ArrayResize(data, 0);
   char result[];
   string rh;
   ResetLastError();
   int res = WebRequest("GET", NEXT_URL + "/api/kill",
                        "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\nConnection: close\r\n",
                        5000, data, result, rh);
   if(res != 200)
      return;

   string text = CharArrayToString(result);
   if(StringFind(text, "\"isKilled\":true") >= 0 && g_statusOverride != "KILLED")
     {
      g_statusOverride = "KILLED";
      Print("Kill latch aktif dari server - EA tetap KILLED (manual START untuk hidup)");
     }
  }

//+------------------------------------------------------------------+
//| STEP 22.8: AckCommand — POST /api/commands/ack per commandId      |
//+------------------------------------------------------------------+
void AckCommand(const string id)
  {
   string json = "{\"commandId\":\"" + id + "\"}";
   char post[];
   StringToCharArray(json, post, 0, StringLen(json));
   char result[];
   string rh;
   ResetLastError();
   WebRequest("POST", NEXT_URL + "/api/commands/ack",
              "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\n",
              5000, post, result, rh);
  }

//+------------------------------------------------------------------+
//| STEP 22.8: PollKillStart — GET /api/commands?since=<seq>, eksekusi|
//| HANYA KILL (state KILLED) dan START/RESUME (state normal).        |
//| Poll pertama = kalibrasi: seq maju ke terbaru, tidak ada eksekusi |
//| (command lama tidak boleh membunuh EA saat attach).               |
//+------------------------------------------------------------------+
void PollKillStart()
  {
   if(MQLInfoInteger(MQL_TESTER))
      return;

   string url = StringFormat("%s/api/commands?since=%d", NEXT_URL, g_cmdSeq);
   char data[];
   ArrayResize(data, 0);
   char result[];
   string rh;
   ResetLastError();
   int res = WebRequest("GET", url,
                        "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\nConnection: close\r\n",
                        5000, data, result, rh);
   if(res != 200)
      return;

   string text = CharArrayToString(result);

   //--- STEP 22.8: saat attach (kalibrasi), baca kill latch dari server —
   //--- kill yang dulu ditekan tetap berlaku (tidak hidup sendiri walau
   //--- EA/NEXT restart); lepas hanya lewat START manual (BATALKAN KILL)
   if(g_cmdSeq == -1)
      FetchKillState();

   bool calibrating = (g_cmdSeq == -1);
   int cursor = 0;
   while(true)
     {
      int start = StringFind(text, "{\"id\":", cursor);
      if(start < 0)
         break;

      //--- cari akhir objek (scan kedalaman, sadar string & escape)
      int end = StringLen(text) - 1;
      int depth = 0;
      bool inStr = false;
      for(int ci = start; ci < StringLen(text); ci++)
        {
         ushort cc = StringGetCharacter(text, ci);
         if(inStr)
           {
            if(cc == 92) { ci++; continue; }
            if(cc == '"') inStr = false;
            continue;
           }
         if(cc == '"') inStr = true;
         else if(cc == '{') depth++;
         else if(cc == '}')
           {
            depth--;
            if(depth == 0) { end = ci; break; }
           }
        }
      cursor = end + 1;
      string obj = StringSubstr(text, start, end - start + 1);

      //--- seq (angka)
      long seq = -1;
      int pSeq = StringFind(obj, "\"seq\":");
      if(pSeq >= 0)
        {
         string num = "";
         for(int k = pSeq + 6; k < StringLen(obj); k++)
           {
            ushort c = StringGetCharacter(obj, k);
            if(c >= '0' && c <= '9') num += CharToString((uchar)c);
            else if(StringLen(num) > 0) break;
           }
         if(num != "") seq = StringToInteger(num);
        }
      if(seq > g_cmdSeq) g_cmdSeq = seq;

      //--- kalibrasi: hanya majukan seq, tidak eksekusi apa pun
      if(calibrating)
         continue;

      //--- type (string)
      string type = "";
      int pType = StringFind(obj, "\"type\":\"");
      if(pType >= 0)
        {
         int ts = pType + 8;
         int te = StringFind(obj, "\"", ts);
         if(te > ts) type = StringSubstr(obj, ts, te - ts);
        }
      //--- id (string)
      string id = "";
      int pId = StringFind(obj, "\"id\":\"");
      if(pId >= 0)
        {
         int i1 = pId + 6;
         int i2 = StringFind(obj, "\"", i1);
         if(i2 > i1) id = StringSubstr(obj, i1, i2 - i1);
        }

      if(type == "KILL")
        {
         if(g_statusOverride != "KILLED")
           {
            g_statusOverride = "KILLED";
            Print("Command KILL dieksekusi - EA berhenti entry (state KILLED)");
           }
         if(id != "") AckCommand(id);
        }
      else if(type == "START" || type == "RESUME")
        {
         if(g_statusOverride == "KILLED")
           {
            g_statusOverride = "";
            Print("Command START dieksekusi - EA hidup lagi (state normal)");
           }
         if(id != "") AckCommand(id);
        }
      else if(type == "UPDATE_CONFIG")
        {
         //--- STEP 70.14: MODE KELAS dari Setting EA NEXT (hot reload,
         //--- user pilih mode, EA baca dari command; tanpa restart)
         //--- cari "MODE_KELAS" polos: payload di dalam obj berbentuk
         //--- \"MODE_KELAS\":2 (ada backslash sebelum quote) sehingga
         //--- pencarian dgn \": tidak match; scan digit pertama setelah
         //--- kata kunci (karakter non-digit dilewati)
         int pMode = StringFind(obj, "MODE_KELAS");

         if(pMode >= 0)
           {
            int mMode = 0;
            bool adaMode = false;
            for(int k3 = pMode + 8; k3 < StringLen(obj); k3++)
              {
               ushort ccM = StringGetCharacter(obj, k3);
               if(ccM >= '0' && ccM <= '9')
                 {
                  mMode = mMode * 10 + (int)(ccM - '0');
                  adaMode = true;
                 }
               else if(adaMode)
                  break;
              }
if(adaMode && mMode >= 1 && mMode <= 127) // 70.19: 7 kelas, Semua 127, 31 = Semua lama
              {
               SetModeKelas(mMode, true);
               g_kandidatN = 0; // kandidat lama dibuang, scan ulang
              }
           }
         //--- STEP 70.21: EXCLUDE_PAIR = daftar base dipisah koma
         //--- payload bisa JSON biasa atau escaped (\"EXCLUDE_PAIR\"):
         //--- lompat : dan \ sebelum cari quote pembuka nilai
         int pEx21 = StringFind(obj, "EXCLUDE_PAIR");
         if(pEx21 >= 0)
           {
            //--- payload JSON bisa biasa ("key":"val") atau escaped
            //(\"key\":\"val\"): urutan quote setelah key selalu
            //[penutup key, pembuka nilai, penutup nilai] -> pakai
            //--- quote ke-2 dan ke-3 (berlaku dua-duanya)
            int q0A21 = StringFind(obj, "\"", pEx21 + 12);
            int qA21 = (q0A21 >= 0) ? StringFind(obj, "\"", q0A21 + 1) : -1;
            int qB21 = (qA21 >= 0) ? StringFind(obj, "\"", qA21 + 1) : -1;
            if(qB21 > qA21)
              {
               string lst21 = StringSubstr(obj, qA21 + 1, qB21 - qA21 - 1);
               ExcludeAturUlang(lst21);
               ExcludeSimpanFile();
               g_kandidatN = 0; // scan ulang dengan exclude baru
               Print("EXCLUDE_PAIR dari NEXT: ", lst21,
                     " (", IntegerToString(g_excludeN), " pair) - scan ulang (70.21)");
              }
           }
         //--- STEP 70.21: PAIRSUPPORT_ADD base|slMin|slMaks|atrMin|atrMaks|lotKali
         int pPS21 = StringFind(obj, "PAIRSUPPORT_ADD");
         if(pPS21 >= 0)
           {
                        int q0C21 = StringFind(obj, "\"", pPS21 + 15);
            int qC21 = (q0C21 >= 0) ? StringFind(obj, "\"", q0C21 + 1) : -1;
            int qD21 = (qC21 >= 0) ? StringFind(obj, "\"", qC21 + 1) : -1;
            if(qD21 > qC21)
              {
               string ps21 = StringSubstr(obj, qC21 + 1, qD21 - qC21 - 1);
               string p21[6];
               int n21 = 0, mul21 = 0;
               for(int c21 = 0; c21 <= StringLen(ps21); c21++)
                 {
                  if(c21 == StringLen(ps21) || StringGetCharacter(ps21, c21) == '|')
                    {
                     if(n21 < 6)
                        p21[n21] = StringSubstr(ps21, mul21, c21 - mul21);
                     n21++;
                     mul21 = c21 + 1;
                    }
                 }
               if(n21 >= 6)
                 {
                  if(PairSupportTambah(p21[0], (int)StringToInteger(p21[1]),
                                       (int)StringToInteger(p21[2]),
                                       (int)StringToInteger(p21[3]),
                                       (int)StringToInteger(p21[4]),
                                       StringToDouble(p21[5])))
                    {
                     PairSupportSimpanFile();
                     Print("PAIRSUPPORT: ", p21[0],
                           " pindah dari LAINNYA - parameter sendiri (70.21)");
                    }
                 }
              }
           }
         if(id != "")
            AckCommand(id);
        }
      else
        {
         //--- perintah lain tidak didukung EA ini: ack agar tidak menumpuk
         if(id != "") AckCommand(id);
        }
     }
  }

#include <LoopWatchdog.mqh> // 71.5: jadwal tutup tengah malam (loop OnTimer)

void OnTimer()
  {
   //--- STEP 69.15: Tester = tanpa poll kill/heartbeat ke NEXT
   if(g_isTester)
      return;
  //--- STEP 70.20: cek akun TIAP TIMER - user bisa ganti akun di
  //--- terminal yang sama (chart tetap terbuka, EA tetap jalan).
  //--- Kalau login berubah: log AKUN_BERUBAH + buang semua data
  //--- akun lama + scan ulang simbol broker baru, TANPA ubah code,
  //--- TANPA user tangan.
  long akunSekarang20 = AccountInfoInteger(ACCOUNT_LOGIN);
  if(g_akunLogin20 > 0 && akunSekarang20 != g_akunLogin20)
   {
    string brokerBaru20 = AccountInfoString(ACCOUNT_COMPANY);
    string serverBaru20 = AccountInfoString(ACCOUNT_SERVER);
    Print("AKUN_BERUBAH dari [", g_akunBroker20, " ", g_akunLogin20,
          "] ke [", brokerBaru20, " ", akunSekarang20,
          "] - scan ulang semua simbol broker baru; kelasCount, biaya, skor dihitung ulang dari data broker baru");
    g_akunLogin20 = akunSekarang20;
    g_akunBroker20 = brokerBaru20;
 //--- STEP 71.2: tipe akun dihitung ulang dari data broker baru
 AkunDeteksiJalankan(g_akunDet71);
 g_akunTipeNama71 = g_akunDet71.tipeNama;
 g_akunTipeAsal71 = g_akunDet71.tipeAsal;
    g_akunServer20 = serverBaru20;
    AkunSimpanFile();
    g_pairsInfoSent21 = false; // akun baru = kirim ulang pairs info
    //--- buang semua state akun lama (tiket posisi & history akun
    //--- lama tidak berlaku di akun baru)
    KelasCacheReset();
    IndSemuaBuang(); // handle pair akun lama dibuang (70.23 Tahap 4)
    g_kandidatN = 0;
    g_skorN = 0;
    g_spN = 0;
    g_shadowSLn = 0;
    g_pagarN = 0;
    PagarMuatHistory();
    //--- V73: akun baru -> pulihkan state hari ini milik akun itu bila
    //--- ada (mis. kembali ke akun yang sudah kena stop darurat hari ini);
    //--- kalau tidak ada, baseline baru. Dulu selalu reset -> stop hilang.
    g_dayStamp = 0;
    g_dayStartEquity = 0.0;
    g_emergencyStopSampaiHariBaru = false;
    DailyStateSinkron("GantiAkun");
    for(int kR20 = 0; kR20 < 7; kR20++)
      g_kelasCount[kR20] = 0;
    MuatKandidat();
   AuditBiayaJalankan(); // STEP 70.23A: audit semua pair setelah scan
   }
   //--- STEP 70.21b: kirim semua pair + data broker ke NEXT sekali
   //--- per akun (jalan pertama kali di akun baru / ganti akun)
   if(!g_pairsInfoSent21)
     {
      string marker21 = AccountInfoString(ACCOUNT_COMPANY) + "_" +
                        IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN));
      if(marker21 != g_pairsInfoAkun21)
        {
         g_pairsInfoAkun21 = marker21;
         g_pairsInfoSent21 = true;
         KirimPairsInfo21();
        }
     }
   //--- poll command tiap 2 detik (1 WebRequest ekstra per 2s, ringan)
   g_pollTick++;
   if(g_pollTick % 2 == 0)
      PollKillStart();
   SendHeartbeat();
   //--- STEP 71.5 (loop OnTimer): jadwal tutup sebelum tengah malam
   //--- (70.23B dipindah VERBATIM dari ManagePositions ke LoopWatchdog)
   TutupMalamJadwal();
  }

//+------------------------------------------------------------------+
//| Kirim order market + SL dari ExitManager (67.6). TP 0 = Runner.  |
//+------------------------------------------------------------------+
#include <Eksekusi/JalurPosisi.mqh> // 718: jalur A/B per tiket utk heartbeat positions[]
#include <Eksekusi/SendOrder.mqh> // 71.10: SATU pengirim order (MarginGuard + LotCalculator wajib)
#include <Eksekusi/Pipeline.mqh> // 71.10: orkestrasi a-h SATU tempat

//+------------------------------------------------------------------+
//| OnTick — URUTAN WAJIB STEP 69.2 (a-h, tidak boleh dibalik)       |
//+------------------------------------------------------------------+
void OnTick()
  {
   //--- STEP 71.10: urutan a-h SATU tempat (Eksekusi/Pipeline.mqh) -
   //--- OnTick hanya menjalankan pipeline; tidak ada logika duplikat.
   PipelineJalankan();
  }

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != g_cfg.magic)
      return;
  {
   //--- STEP 70.8: update realized per pair (profit+swap+komisi deal
   //--- close) - rugi terealisasi pair terpakai pagar per pair
   long entryD = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entryD == DEAL_ENTRY_OUT || entryD == DEAL_ENTRY_OUT_BY)
     {
      string bD = BaseDariSimbol(HistoryDealGetString(trans.deal, DEAL_SYMBOL));
      int idxD = PagarIdx(bD);
      if(idxD >= 0)
         g_pagar[idxD].realizedNet +=
            HistoryDealGetDouble(trans.deal, DEAL_PROFIT) +
            HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
            HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
     }
  }
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   long posId = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   //--- V72 P0: catat identitas posisi dari deal aktual, bukan rs.order.
   //--- Dipanggil juga untuk partial fill; beberapa deal IN dapat merujuk
   //--- posisi yang sama sehingga hindari duplikasi tracker.
   //--- V73: risiko = riskPerLot x volume deal IN yang terisi; deal IN
   //--- berikutnya utk posisi yang sama (partial fill multi-deal) MENAMBAH
   //--- risiko tracker yang ada, bukan diabaikan / dibuat ganda.
   if(entry == DEAL_ENTRY_IN && posId > 0)
     {
      double volIn = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
      //--- konteks dari order ASLI deal ini; fallback ke g_pending* (lama)
      int piV73 = PendingOrderCari((ulong)HistoryDealGetInteger(trans.deal, DEAL_ORDER));
      double rplIn  = (piV73 >= 0) ? g_pndRiskPerLot[piV73] : g_pendingRiskPerLot;
      double rUsdIn = (piV73 >= 0) ? g_pndRiskUsd[piV73]    : g_pendingRiskUsd;
      double slIn   = (piV73 >= 0) ? g_pndSL[piV73]         : g_pendingSL;
      string nwIn   = (piV73 >= 0) ? g_pndNews[piV73]       : g_pendingNews;
      double riskIn = (rplIn > 0.0) ? rplIn * volIn : rUsdIn;
      int tiIn = FindTrkIndex(posId);
      if(tiIn < 0)
        {
         g_trkPos[g_trkHead]  = posId;
         g_trkRisk[g_trkHead] = riskIn;
         g_trkSL[g_trkHead]   = slIn; // SL awal order (jurnal)
         g_trkNews[g_trkHead] = nwIn;
         g_trkTime[g_trkHead] = TimeCurrent();
         g_trkHead = (g_trkHead + 1) % STBAYU01_MAX_TRACK;
        }
      else if(rplIn > 0.0)
         g_trkRisk[tiIn] += riskIn;
     }
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;

   int ti = FindTrkIndex(posId);

   string sym = HistoryDealGetString(trans.deal, DEAL_SYMBOL);
   double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT)
                 + HistoryDealGetDouble(trans.deal, DEAL_SWAP)
                 + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double exitPrice = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double vol = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   bool dealBuy = HistoryDealGetInteger(trans.deal, DEAL_TYPE) == DEAL_TYPE_BUY;
   bool isBuy = !dealBuy;   // deal penutup arahnya kebalikan posisi

   //--- harga entry dari deal IN posisi ini (riwayat asli, bukan karangan)
   //--- V73: partial fill bisa > 1 deal IN -> lot = total volume IN,
   //--- entry = harga rata-rata tertimbang volume (dulu deal IN pertama).
   double entryPrice = 0.0;
   double lot = vol;
   if(HistorySelectByPosition(posId))
     {
      int total = HistoryDealsTotal();
      double volSum = 0.0, pxVol = 0.0;
      for(int i = 0; i < total; i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0)
            continue;
         if(HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN)
           {
            double vIn = HistoryDealGetDouble(d, DEAL_VOLUME);
            volSum += vIn;
            pxVol  += HistoryDealGetDouble(d, DEAL_PRICE) * vIn;
           }
        }
      if(volSum > 0.0)
        {
         entryPrice = pxVol / volSum;
         lot = volSum;
        }
     }

   //--- alasan exit ASLI dari deal (bukan karangan)
   string reasonExit = "CLOSE";
   long rsn = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   if(rsn == DEAL_REASON_SL)
      reasonExit = "SL";
   else if(rsn == DEAL_REASON_TP)
      reasonExit = "TP";
   else if(rsn == DEAL_REASON_CLIENT || rsn == DEAL_REASON_MOBILE || rsn == DEAL_REASON_WEB)
      reasonExit = "MANUAL";
   else if(rsn == DEAL_REASON_EXPERT)
      reasonExit = "EXPERT";
   //--- STEP 70.11: SL terakhir = PAGAR PROFIT (ratchet satu arah).
   //--- Close kena SL dengan profit > 0 = TAKE PROFIT (profit lock
   //--- kena), BUKAN loss. Catat profit pips + profit USD di jurnal.
   double profitPipsClose = 0.0;
   bool profitLockKena = false;
   if(rsn == DEAL_REASON_SL && profit > 0.0 && entryPrice > 0.0)
     {
      reasonExit = "TAKE_PROFIT_LOCK";
      profitLockKena = true;
      double pipC = GetPipSize(sym);
      if(pipC > 0.0)
         profitPipsClose = isBuy ? (exitPrice - entryPrice) / pipC
                                 : (entryPrice - exitPrice) / pipC;
     }

   //--- STEP 70.13: SPIKE BERLAWANAN / SPREAD SPIKE / GAP SL -
   //--- deteksi dari deal close ASLI (reason SL), dipisah dari
   //--- loss tren biasa di jurnal. SL rencana TIDAK diubah lebih
   //--- lebar (SL ATR 70.12 tetap dipakai trade berikutnya).
   if(rsn == DEAL_REASON_SL)
     {
      string baseX = BaseDariSimbol(sym);
      double pipX = GetPipSize(sym);
      double slRencana = 0.0;
      if(HistoryOrderSelect(trans.order))
         slRencana = HistoryOrderGetDouble(trans.order, ORDER_SL);
      double slipPips = (pipX > 0.0 && slRencana > 0.0)
                        ? MathAbs(exitPrice - slRencana) / pipX : 0.0;
      double tickSz = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      double tickVal = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
      double slipUsd = (tickSz > 0.0 && tickVal > 0.0)
                       ? MathAbs(exitPrice - slRencana) / tickSz * tickVal * vol
                       : 0.0;
      double spreadX = (pipX > 0.0)
                       ? (SymbolInfoDouble(sym, SYMBOL_ASK) -
                          SymbolInfoDouble(sym, SYMBOL_BID)) / pipX : 0.0;
      double spreadRataX = (pipX > 0.0) ? SpreadRata20BarPips(sym, pipX) : 0.0;
      datetime jamX = (datetime)HistoryDealGetInteger(trans.deal, DEAL_TIME);
      int shX = (pipX > 0.0) ? iBarShift(sym, PERIOD_M1, jamX) : -1;
      double lowX = (shX >= 0) ? iLow(sym, PERIOD_M1, shX) : exitPrice;
      double highX = (shX >= 0) ? iHigh(sym, PERIOD_M1, shX) : exitPrice;
      bool bidSentuhSL = isBuy ? (lowX <= slRencana) : (highX >= slRencana);
      int siX = SpIdxEnsure(baseX);
      if(slipPips > 10.0)
        {
         Print("SPIKE_SLIPPAGE_", baseX, ": SL kena fill=",
               DoubleToString(exitPrice, 5), " SL rencana=",
               DoubleToString(slRencana, 5), " slippage=",
               DoubleToString(slipPips, 1), " pips (",
               DoubleToString(slipUsd, 2), " USD) jam=",
               TimeToString(jamX, TIME_DATE | TIME_SECONDS),
               " - jeda trading pair ini 1 jam, lot berikutnya -50%, SL ATR tetap (70.13)");
         if(siX >= 0)
           {
            g_spJamSampai[siX] = TimeCurrent() + 3600;
            g_spLotHalf[siX] = true;
           }
         SpLastSet(baseX, "SPIKE_SLIPPAGE " + DoubleToString(slipPips, 1) + " pips");
         reasonExit = "SPIKE_SLIPPAGE";
        }
      else if(!bidSentuhSL && slRencana > 0.0 && pipX > 0.0 &&
              (spreadX > 5.0 ||
               (spreadRataX > 0.0 && spreadX > 2.0 * spreadRataX)))
        {
         Print("SPREAD_SPIKE_SL_", baseX, ": SL kena karena spread (bid bar tidak menyentuh SL) spread=",
               DoubleToString(spreadX, 1), " pips bid=",
               DoubleToString(SymbolInfoDouble(sym, SYMBOL_BID), 5),
               " ask=", DoubleToString(SymbolInfoDouble(sym, SYMBOL_ASK), 5),
               " jam=", TimeToString(jamX, TIME_DATE | TIME_SECONDS),
               " - jeda entry pair ini 1 jam, jurnal dipisah dari loss tren (70.13)");
         if(siX >= 0)
            g_spJamSampai[siX] = TimeCurrent() + 3600;
         SpLastSet(baseX, "SPREAD_SPIKE_SL " + DoubleToString(spreadX, 1) + " pips");
         reasonExit = "SPREAD_SPIKE_SL";
        }
      else if(siX >= 0 && TimeCurrent() < g_spGapSampai[siX])
        {
         Print("GAP_SL_", baseX, ": SL kena dalam 30 menit pertama setelah gap Senin - dicatat GAP_SL, bukan loss tren biasa (70.13)");
         SpLastSet(baseX, "GAP_SL");
         reasonExit = "GAP_SL";
        }
     }
   //--- resultR: profit / risiko USD saat entry; 0/tidak ketemu -> null
   double riskUsd = (ti >= 0) ? g_trkRisk[ti] : 0.0;
   string resultRJson = "null";
   if(riskUsd > 0.0)
      resultRJson = DoubleToString(profit / riskUsd, 4);
   string newsJson = (ti >= 0) ? g_trkNews[ti] : "NONE";
   //--- STEP 69.8: label jujur saat tidak ada berita (bukan NONE/kosong)
   if(newsJson == "NONE" || StringLen(newsJson) == 0)
      newsJson = "TIDAK ADA BERITA";

   //--- V73: tanpa cast (int) - ID posisi/deal bisa > 2^31 (ID terpotong/duplikat)
   string tid = "live-" + IntegerToString(posId) + "-" +
                IntegerToString((long)trans.deal);
   string json = "{";
   json += "\"id\":\"" + tid + "\"";
   json += ",\"time\":\"" + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + "\"";
   json += ",\"pair\":\"" + sym + "\"";
   json += ",\"strategyId\":\"STBAYU01\"";
   json += ",\"direction\":\"" + (isBuy ? "BUY" : "SELL") + "\"";
   json += ",\"lot\":" + DoubleToString(lot, 2);
   json += ",\"entry\":" + DoubleToString(entryPrice, 5);
   json += ",\"sl\":" + DoubleToString((ti >= 0) ? g_trkSL[ti] : 0.0, 5);
   json += ",\"tp\":0";
   json += ",\"exit\":" + DoubleToString(exitPrice, 5);
   json += ",\"profit\":" + DoubleToString(profit, 2);
   json += ",\"commission\":" + DoubleToString(HistoryDealGetDouble(trans.deal, DEAL_COMMISSION), 2);
   json += ",\"swap\":" + DoubleToString(HistoryDealGetDouble(trans.deal, DEAL_SWAP), 2);
   json += ",\"reasonEntry\":\"STBAYU01 ENTRY Magic " + IntegerToString(g_cfg.magic) + "\"";
   json += ",\"reasonExit\":\"" + reasonExit + "\"";
   json += ",\"resultR\":" + resultRJson;
   json += ",\"profitLock\":" + (profitLockKena ? "true" : "false");
   json += ",\"profitLockPips\":" + DoubleToString(profitPipsClose, 1);
   json += ",\"profitLockUsd\":" + DoubleToString(profit, 2);
   json += ",\"newsAtEntry\":\"" + newsJson + "\"";
   json += "}";

   //--- STEP 69.15: Tester = tanpa kirim jurnal ke NEXT (trade tester
   //--- TIDAK masuk Jurnal live — hasil tester di-parse NEXT dari .htm)
   if(g_isTester)
      return;
   char post[];
   StringToCharArray(json, post, 0, StringLen(json));
   char r2[];
   string h2;
   int res = WebRequest("POST", NEXT_URL + "/api/trades",
                        "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\n",
                        5000, post, r2, h2);
   Print("STBAYU01 JURNAL kirim trade close #", posId,
         " profit=", DoubleToString(profit, 2),
         " resultR=", resultRJson,
         " newsAtEntry=", newsJson,
         " -> HTTP ", res);
  }
//+------------------------------------------------------------------+
