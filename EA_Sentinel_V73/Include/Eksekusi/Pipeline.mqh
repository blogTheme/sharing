//+------------------------------------------------------------------+
//| Eksekusi/Pipeline.mqh - STEP 71.10 (1 FILE = 1 FUNGSI)           |
//| SATU-SATUNYA orkestrasi urutan a-h OnTick (69.2) - dipindah       |
//| VERBATIM dari OnTick; urutan TIDAK diubah, TIDAK dipecah, TIDAK   |
//| diduplikat. OnTick hanya memanggil PipelineJalankan().            |
//| Pipeline HANYA memanggil fungsi lain (kill poll, NewsGate,        |
//| ManagePositions, RiskManager, HitungSkorPair, AntrianTop4Buat,    |
//| CheckSTBAYU01Entry, KorelasiFaktor, CalculateLotSTBAYU01,         |
//| SendMarketOrder) - TIDAK menghitung skor, filter, atau SL         |
//| sendiri.                                                          |
//+------------------------------------------------------------------+
#ifndef PIPELINE_MQH_710
#define PIPELINE_MQH_710

#include <Strategies/StrategyConfig.mqh>

//--- FIX OP: lot x faktor -> FLOOR ke VOLUME_STEP; < MinLot = 0 (skip)
double LotFaktorFloor71(const string symbol, const double volume)
  {
   double step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   double minV = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxV = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0.0 || volume <= 0.0)
      return 0.0;
   double v = MathFloor(volume / step + 1e-9) * step;
   v = NormalizeDouble(v, LotDigitsFromStep(step));
   if(minV > 0.0 && v < minV - 1e-12)
      return 0.0;
   if(maxV > 0.0 && v > maxV)
      v = maxV;
   return v;
  }

void PipelineJalankan()
  {
   //================= a. KILL SWITCH =================
   //--- poll /api/kill tiap 5 detik (spec user, sudah lolos uji)
   //--- STEP 69.15: Tester = tanpa kill switch dari NEXT (skip blok a,
   //--- alur b-h tetap jalan — EA trade tanpa NEXT)
   if(!g_isTester && TimeCurrent() - g_lastKillCheck >= 5)
     {
      bool wasKilled = g_killSwitchActive;
      g_killSwitchActive = FetchKillStatusFromNext();
      g_lastKillCheck = TimeCurrent();

      //--- Momen AKTIFKAN LAGI diterima EA (kill switch yang lolos)
      if(wasKilled && !g_killSwitchActive)
        {
         g_statusOverride = ""; // status heartbeat normal lagi
         //--- STEP 69.11: AKTIFKAN LAGI melepas juga stop darurat
         g_emergencyStopSampaiHariBaru = false;
         DailyStateSimpan(); // V73: tanpa ini restart memulihkan stop=ON lagi
         Print("KILL CLEARED - AKTIFKAN LAGI dari NEXT, autopilot jalan lagi");
         Comment("STBAYU01 AKTIF - Autopilot jalan lagi");
        }
     }

   //--- STEP 70.24: cek VERSI exclude (murah — 1 angka, throttle 10
   //--- detik, INDEPENDEN dari bar baru supaya live chart H1 tidak
   //--- nunggu 1 jam). Versi beda = baca full daftar SEKALI + scan
   //--- ulang kandidat. Full read hanya saat start + saat berubah.
   if(TimeCurrent() - g_lastExcludeVersiCek >= 10)
     {
      g_lastExcludeVersiCek = TimeCurrent();
      if(ExcludeVersiCek())
        {
         g_kandidatN = 0; // paksa scan ulang dgn exclude baru
         MuatKandidat(); // langsung scan ulang, jangan tunggu bar baru
        }
     }

   //--- KILLED: exit posisi terbuka TETAP dikelola (perilaku kill
   //--- switch yang sudah lolos — kill = stop ENTRY BARU, bukan
   //--- menelantarkan posisi), lalu berhenti dan return.
   if(g_killSwitchActive || g_statusOverride == "KILLED")
     {
      ManagePositions();
      g_goodPairsJson = "[]"; // STEP 69.8: KILLED = tidak ada saran
      Comment("STBAYU01 KILLED - Autopilot berhenti. Klik AKTIFKAN LAGI di NEXT.");
      return;
     }

   //--- STEP 71.5: SAFE_MODE KONEKSI (HANYA heartbeat gagal 3x
   //--- berturut-turut, SafeMode.mqh) — entry baru berhenti, POSISI
   //--- LAMA TETAP dikelola (ManagePositions tetap dipanggil).
   if(SafeModeHbAktif())
     {
      ManagePositions();
      g_goodPairsJson = "[]";
      Comment("STBAYU01 SAFE_MODE - Heartbeat ke NEXT gagal 3x. Posisi lama tetap dikelola.");
      return;
     }

   //--- STEP 71.5 (b. HEARTBEAT): kirim Heartbeat pindah ke loop OnTimer
//--- (1-3 detik, tetap jalan walau pasar sepi/tick jarang) — OnTick
//--- kini HANYA real-time: pagar berlapis + SL Ratchet. OnTick &
//--- OnTimer tidak saling duplikat; urutan a-h tetap satu tempat.

   //--- [infrastruktur] guard simbol: iTime/indikator butuh simbol
   //--- valid. Pair tidak ada = SKIP + log PAIR_TIDAK_ADA (throttle
   //--- 60 detik), EA TIDAK stop. Cek final h tetap jalan di bawah.
   if(g_symbol == "")
     {
      if(TimeCurrent() - g_lastPairWarn >= 60)
        {
         Print("PAIR_TIDAK_ADA: ", g_base,
               " — tidak entry pair ini, EA tetap jalan (lanjut pair berikutnya)");
         g_lastPairWarn = TimeCurrent();
        }
      return;
     }

   //--- [infrastruktur] evaluasi entry 1x per bar (sinyal tidak
   //--- dihitung ulang dalam bar yang sama)
   datetime bt = iTime(g_symbol, PERIOD_CURRENT, 0);
   bool isNewBar = (bt != 0 && bt != g_lastBarTime);

   //================= c. NEWSGATE =================
   //--- BLACKOUT +-30 menit (blackoutMinutes config) = batalkan
   //--- ENTRY BARU; exit tetap jalan (langkah d di bawah tetap
   //--- dieksekusi walau blackout).
   bool newsBlackout = false;
   if(isNewBar)
     {
      g_lastBarTime = bt;
      //--- STEP 69.13: refresh kandidat 1x per bar (scan SEMUA pair
      //--- broker lewat SymbolResolver; fakeout per pair dipertahankan)
      MuatKandidat();
   AuditBiayaJalankan(); // STEP 70.23A: audit semua pair setelah scan
      SpBarBaru(); // STEP 70.13: sisa bar jeda spike berkurang
      NewsCheck news = CheckSTBAYU01News(g_base, NEXT_URL);
      if(news.blackout)
        {
         newsBlackout = true;
         //--- blackout = global (highActive) -> tidak ada pair bagus
         g_goodPairsJson = "[]";
         Print("NEWSGATE_BLACKOUT (tingkat ", news.tingkat, "): ", news.alasan,
               " — entry baru dibatalkan semua pair, exit tetap jalan (NewsGate)");
        }
     SpDeteksiSemua(newsBlackout); // STEP 70.13: deteksi spike 1x per bar
     //--- STEP 70.15: berita HIGH utk badai (edge: 1 event per blackout)
     if(newsBlackout)
       {
        if(news.tingkat == "HIGH" && !g_newsBlackoutLama)
           BadaiNewsHigh();
        g_newsBlackoutLama = true;
       }
     else
        g_newsBlackoutLama = false;
     BadaiEvalPerBar(); // STEP 70.15: deteksi/evaluasi badai 1x per bar
     NewsTingkatTerapkan(news, g_cfg, g_newsBlok71, g_newsFaktorLot71, g_newsKet71);
     if(g_newsBlok71 && !newsBlackout)
        {
         newsBlackout = true;
         Print("NEWS_HIGH_BLOK_71: HIGH terdeteksi - entry blok (NewsGateTingkat)");
        }
     if(g_newsFaktorLot71 < 1.0)
        Print("NEWS_MEDIUM_71: lot entry bar ini dipotong ",
              DoubleToString(g_newsFaktorLot71 * 100.0, 0), "% (NewsGateTingkat)");
     if(g_newsKet71 == "NEWS_LOW_WARNING")
        Print("NEWS_LOW_71: berita Low - warning saja, entry tetap boleh (NewsGateTingkat)");
     BadaiEarlyReleaseCek(g_cfg); // 71.7: rilis dini bila spread & range normal
     }

   //================= d. EXITMANAGER =================
   //--- posisi terbuka dikelola PER TICK: Step Trailing 51 pips
   //--- (stepPips), Fakeout Cut (cooldown 1 bar), TP 0 = RUNNER,
   //--- SL max 60 pips (slPips), Daily Hard Stop 3%
   //--- (dailyMaxLossPercent) — semuanya dari StrategyConfig.
   ManagePositions();

   //--- V73: ROLLOVER HARIAN DIPINDAH KE SINI - SEBELUM cek pagar.
   //--- Dulu cek pagar jalan duluan: tick pertama hari baru membandingkan
   //--- equity dgn baseline KEMARIN -> rugi kemarin bisa memicu
   //--- CloseAllEmergency palsu di hari baru. Komentar lama sudah
   //--- menyatakan "rollover HARUS sebelum cek emergency" tapi kodenya
   //--- terbalik. Sinkron juga menangani baseline yang tertunda saat
   //--- OnInit (TimeCurrent belum tersedia) dan memulihkan state tersimpan.
   long dayStamp = (long)TimeCurrent() / 86400;
   if(dayStamp > 0 && dayStamp != g_dayStamp)
     {
      bool hariBaruNyata = (g_dayStamp > 0); // 0 = init tertunda, bukan ganti hari
      bool baselineBaru = DailyStateSinkron("Rollover");
      if(hariBaruNyata && baselineBaru)
        {
         //--- STEP 70.8 + 71.5: ganti hari (waktu server broker) -> reset
         //--- pagar per pair SATU tempat di FenceGuard
         FenceGantiHari();
         //--- STEP 70.15: SAFE_MODE badai dilepas ganti hari
         if(g_safeModeBadai)
           {
            g_safeModeBadai = false;
            Print("SAFE_MODE_BADAI LEWAT: ganti hari - entry boleh jalan lagi (70.15)");
           }
        }
     }

   //--- STEP 69.11: TITIK DARURAT — dipanggil per tick setelah
   //--- ExitManager (d) / zona RiskManager (e), SEBELUM Entry (f).
   //--- Urutan a-h TIDAK berubah; hanya pemanggilan darurat ini
   //--- ditambahkan. Loss harian >= INTERNAL (config) -> tutup
   //--- serentak sekali, lalu tanpa entry baru sampai hari baru /
   //--- AKTIFKAN LAGI. JANGAN tunggu pagar luar 3.0 baru tutup.
   if(g_dayStartEquity > 0.0 && !g_emergencyStopSampaiHariBaru)
     {
      //--- STEP 71.5: keputusan pagar berlapis SATU tempat (FenceGuard):
      //--- internal 2.6 (kode 1 -> tutup darurat) / outer 3.0 (kode 2).
      string fenceAlasan = "";
      int kodeFence = FenceHarianCek(g_dayStartEquity,
                                     AccountInfoDouble(ACCOUNT_EQUITY),
                                     g_cfg, fenceAlasan);
      if(kodeFence > 0)
        {
         g_emergencyStopSampaiHariBaru = true;
         //--- V73: SIMPAN segera (klaim V72 tapi belum ada di kode) -
         //--- restart terminal setelah ini tetap memblokir entry hari ini.
         DailyStateSimpan();
         Print("TUTUP_DARURAT dipicu (", fenceAlasan,
               ") — CloseAllEmergency");
         CloseAllEmergency();
         return; // tidak ada entry baru
        }
     }
   //--- (V73: rollover harian sudah dijalankan di atas, sebelum cek pagar)
   if(g_emergencyStopSampaiHariBaru)
      return; // STEP 69.11: tanpa entry baru sampai hari baru / AKTIFKAN LAGI

   //--- blackout: exit SUDAH jalan di atas -> entry baru dibatalkan
   if(newsBlackout)
      return;

   //--- [infrastruktur] bukan bar baru -> tidak ada evaluasi entry
   if(!isNewBar)
      return;

   //--- STEP 70.10: biaya rencana = BIAYA ASLI broker (bukan 3 pips
   //--- tetap / 1 pip per malam / 3 pips Rabu - sudah tidak dipakai).
   //--- Hari Rabu triple dari HARI waktu server broker (70.4).
   MqlDateTime dtNow;
   TimeToStruct(TimeCurrent(), dtNow);
   bool isRabuRencana = (dtNow.day_of_week == 3);

   //================= e. RISKMANAGER =================
   //--- cek: max 4 posisi (maxOpenTrades), daily hard stop 3%
   //--- (dailyMaxLossPercent), budget harian. Risk 0.65%/trade
   //--- (riskPercent) dipatuhi lewat sizing LotCalculator (g).
   //--- Biaya rencana ikut dihitung (totalBiayaPips).
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double dailyLossSoFar = MathMax(0.0, g_dayStartEquity - eq);
   RiskCheck risk = CanOpenNewTrade(g_dayStartEquity, eq, CountMagicPositions(),
                                    EST_MALAM_RENCANA, isRabuRencana);
   //--- STEP 70.14: skor pair per bar -> top 4 aktif / sisanya cadangan
   //--- (dihitung setiap bar, sebelum cek risiko, agar skorPair live
   //--- tetap tampil saat posisi penuh)
   HitungSkorPair();
   AntrianTop4Buat(g_dayStartEquity, g_cfg); // 71.8: antrian Top-4 urut skor (pagar/badai/korelasi/posisi filter)
   if(!risk.bolehBuka)
     {
      Print("RISK_BLOCK: ", risk.alasanTolak,
            " (RiskManager — maxOpen=", g_cfg.maxOpenTrades,
            ", daily%=", DoubleToString(g_cfg.dailyMaxLossPercent, 0),
            ", biayaRencanaPips=", DoubleToString(risk.totalBiayaPips, 1), ")");
      FaktaCatatBlok("SEMUA", "RISK " + risk.alasanTolak, g_cfg.faktaBlokThrottleDetik); // 71.10
      //--- risk memblokir SEMUA pair -> tidak ada pair bagus saat ini
      g_goodPairsJson = "[]";
      return;
     }

   //================= f. STBAYU01ENTRY — SEMUA PAIR KANDIDAT (69.13) ==
   //--- syarat SAMA untuk tiap pair kandidat (semua dari
   //--- StrategyConfig): EMA 50/200 (emaFast/emaSlow), RSI 14 (rsiPeriod)
   //--- BUY 50-70 / SELL 30-49, Volume 1.5x avg 20 (volumeMultiplier/
   //--- volumeAvgPeriod), RR min 1:1.5 (rrMin), Buffer 3 pips
   //--- (bufferPips), Cooldown 1 bar setelah Fakeout Cut (cooldownBars,
   //--- PER PAIR). Maks 4 posisi = gabungan SEMUA pair (step e di atas).
   double biayaRencanaPips = CalcTotalBiayaPips(0, EST_MALAM_RENCANA, isRabuRencana); // arah belum tahu
   string goodJson = "";
   int goodN = 0;

     for(int ci = 0; ci < g_antrianUrutN71; ci++)
     {
      string base = g_antrianUrut71[ci]; // 71.8: antrian dulu (skor tertinggi), sisanya urutan kandidat

      //--- STEP 70.24 (keputusan user): EXCLUDE = GATE PERTAMA, sebelum
      //--- SEMUA gate lain. Begitu dapat nama pair: kalau ada di daftar
      //--- exclude -> continue, TIDAK lanjut ke apa pun: tidak resolve
      //--- simbol, tidak cek trade mode, tidak hitung biaya, tidak
      //--- skor, tidak spike, tidak badai, tidak audit. NOL scan.
      //--- NEXT tetap tampilkan pair itu sebagai EXCLUDED (dari daftar
      //--- exclude itu sendiri), bukan hilang. Log throttle 1x/jam per
      //--- pair (bukan tiap bar = spam).
      if(PairExclude(base))
        {
         ExLogThrottle(base);
         continue;
        }

      //--- STEP 70.23B (keputusan): di Strategy Tester entry hanya pair
      //--- chart (isolasi backtest — angka report jujur 1 pair).
      //--- LIVE tetap multi-pair Top 4 seperti biasa, tidak diubah.
      if((bool)MQLInfoInteger(MQL_TESTER) && base != g_base)
         continue;

      //--- h. SYMBOLRESOLVER: pair harus ada di broker saat evaluasi
      //--- (suffix hasil deteksi; tanpa hardcode suffix)
      string symbol = ResolveSymbol(base);
      if(symbol == "")
         continue;

      //--- STEP 70.24 (keputusan user): TRADE MODE dari DATA broker -
      //--- cek SEBELUM kirim order. Dulu 352 attempt BTCJPY dibuang ke
      //--- server dan gagal [Only position closing is allowed] karena
      //--- EA tidak tahu simbol CLOSEONLY. FULL = jalan seperti biasa.
      //--- CLOSEONLY/LONGONLY/SHORTONLY = TIDAK buka posisi baru, tapi
      //--- posisi lama TETAP dikelola di ManagePositions (loop terpisah:
      //--- trailing, ratchet SL, tutup sebelum tengah malam). DISABLED =
      //--- skip total (tidak ada posisi yang bisa ada).
      int tmP = TradeModePair(symbol);
      if(tmP != SYMBOL_TRADE_MODE_FULL)
        {
         TMLogThrottle(base, symbol, tmP);
         continue; // entry baru ditahan; kelola posisi lama tetap jalan
        }

      //--- STEP 71.6: S/R SATU SUMBER (Setup/StrukturSR.mqh):
      //--- window/shift dari StrategyConfig (dulu 50/2 tulis tangan)
      double resistance = 0.0, support = 0.0;
      StrukturSRBaca(symbol, PERIOD_CURRENT, g_cfg, resistance, support);

      //--- STEP 70.14: hanya TOP 4 skor; sisanya CADANGAN (tidak
      //--- dibuka sampai skornya naik ke top 4). Skor < 50 = entry
      //--- baru ditahan, posisi lama tetap dijaga.
      //--- FIX OP: gate pakai ANTRIAN Top-4 yang sudah disaring (posisi
      //--- aktif / pagar / badai / korelasi), bukan skor mentah. Dulu
      //--- pair top-4 yang sudah punya posisi memakan slot sehingga pair
      //--- peringkat 5+ tidak pernah dievaluasi. Tester: pair chart aktif.
      if(!(AntrianAda(base) || (g_isTester && base == g_base)))
         continue; // cadangan
      double skorPairB = SkorDari(base);
      if(skorPairB < g_cfg.skorTop4Ambang) // 71.8: ambang SATU SUMBER
        {
         if(base == g_base && TimeCurrent() - g_lastSkorLog >= 300)
           {
            g_lastSkorLog = TimeCurrent();
            Print("SKOR_RENDAH_", base, ": skor ",
                  DoubleToString(skorPairB, 1),
                     " < ambang - entry baru ditahan, posisi lama tetap dijaga (70.14/71.8)");
           }
         continue;
        }
      //--- STEP 70.13 (INFOSAYA): JEDA SPIKE - tolak entry pair itu
      //--- SAJA (3 bar spike / 1 jam slippage-spread spike / 30 menit
      //--- gap Senin); pair lain tetap jalan. Jangan entry di puncak
      //--- spike BUY / dasar spike SELL.
      int spIdxE = SpIdxEnsure(base);
      datetime nowE = TimeCurrent();
      if(spIdxE >= 0)
        {
         if(g_spJedaBar[spIdxE] > 0)
           {
            if(!g_spJedaPrinted[spIdxE])
              {
               g_spJedaPrinted[spIdxE] = true;
               SkorSpikeSet(base, "jeda 3 bar - entry ditolak saat spike");
               Print("SPIKE_JEDA_3BAR_", base, ": entry ditolak, sisa ",
                     IntegerToString(g_spJedaBar[spIdxE]),
                     " bar (spike tajam; pair lain tetap jalan) (70.13)");
            FaktaCatatBlok(base, "SPIKE_JEDA_3BAR", g_cfg.faktaBlokThrottleDetik); // 71.10
              }
            continue;
           }
         if(nowE < g_spJamSampai[spIdxE])
           {
            SkorSpikeSet(base, "jeda 1 jam - entry ditolak (spike berlawanan / spread spike)");
            Print("SPIKE_JEDA_1JAM_", base,
                  ": entry ditolak (jeda 1 jam spike berlawanan / spread spike) (70.13)");
            FaktaCatatBlok(base, "SPIKE_JEDA_1JAM", g_cfg.faktaBlokThrottleDetik); // 71.10
            continue;
           }
         if(nowE < g_spGapSampai[spIdxE])
           {
            SkorSpikeSet(base, "gap Senin - entry ditolak 30 menit pertama");
            FaktaCatatBlok(base, "SPIKE_GAP_SENIN", g_cfg.faktaBlokThrottleDetik); // 71.10
            Print("SPIKE_GAP_SENIN_", base,
                  ": entry ditolak 30 menit pertama setelah gap Senin (70.13)");
            continue;
           }
        }
      //--- STEP 70.15: BADAI - entry baru kelas pair ini ditolak
      //--- selama 1 jam (posisi lama tetap dijaga); badai USD menjeda
      //--- semua pair lawan USD; SAFE_MODE (DD hari > 2.0% saat
      //--- badai) tanpa entry sampai ganti hari
      string badaiKet = "";
      if(BadaiTolakEntry(base, badaiKet))
        {
         SkorSpikeSet(base, "mode badai - entry ditolak sementara (70.15)");
         BadaiLogJeda(base, badaiKet);
         FaktaCatatBlok(base, "BADAI " + badaiKet, g_cfg.faktaBlokThrottleDetik); // 71.10
         continue;
        }
      EntrySignal sig = CheckSTBAYU01Entry(base, PERIOD_CURRENT,
                                           resistance, support,
                                           FakeoutFor(base),
                                           FakeoutLevelFor(base),
                                           FakeoutTrapBuyFor(base));
      //--- STEP 71.6: DUAL-SETUP — Jalur A (struktur S/R) gagal ->
      //--- coba Jalur B (Trend Pullback) di PullbackTrend.mqh;
      //--- Jalur B HANYA aktif bila tren kuat (ADX > config 28 +
      //--- EMA50/200 melebar sehat); log terpisah JALUR_A/JALUR_B.
      string jalur71 = "JALUR_A"; string ketB71 = ""; // 71.6: scope utk alasanSetup
      if(!sig.isJadi)
        {
         //--- FIX OP: alasan Jalur A disimpan (dulu ditimpa Jalur B ->
         //--- cooldown fakeout tidak pernah terpasang). Jalur B TIDAK
         //--- dicoba bila A gagal karena spread relatif, cooldown, trap
         //--- wick, atau pair tidak ada (B tidak punya filter itu).
         string alasanA = sig.alasanBatal;
         bool bolehB = (StringFind(alasanA, "SPREAD_RELATIF") != 0 &&
                        StringFind(alasanA, "COOLDOWN_FAKEOUT") != 0 &&
                        StringFind(alasanA, "TRAP_WICK_ONLY") < 0 &&
                        alasanA != "PAIR_TIDAK_ADA");
         EntrySignal sigB = sig;
         if(bolehB && PullbackJalurB(symbol, base, PERIOD_CURRENT, g_cfg,
                                     FakeoutFor(base), sigB, ketB71))
           {
            sig = sigB;
            jalur71 = "JALUR_B";
            Print("JALUR_B_" + base + ": " + ketB71);
           }
         else
           {
            sig.isJadi = false;
            sig.alasanBatal = alasanA; // alasan A tetap utuh
            if(base == g_base)
               Print("JALUR_B_TOLAK_" + base + ": " +
                     (bolehB ? ketB71 : "tidak dicoba") +
                     " — Jalur A juga tidak jadi: ", alasanA);
           }
        }
      else if(base == g_base)
         Print("JALUR_A_" + base + ": sinyal struktur sah");
      if(!sig.isJadi)
        {
         //--- log BATAL hanya utk pair chart (throttle log, bukan spam)
         if(base == g_base)
            Print("STBAYU01 BATAL ", sig.alasanBatal, " (Entry ", base, ")");
         //--- STEP 70.12: Fakeout Cut -> cooldown 3 bar per pair
         //--- (atau lebih awal bila tutup bar keluar level fakeout).
         //--- BULL trap: level = resistance (keluar = close di atas);
         //--- BEAR trap: level = support (keluar = close di bawah).
         if(sig.alasanBatal == "BULL_TRAP_WICK_ONLY")
            SetFakeout(base, bt, resistance, true);
         else if(sig.alasanBatal == "BEAR_TRAP_WICK_ONLY")
            SetFakeout(base, bt, support, false);
         continue;
        }

      //--- e. RISKMANAGER per entry: maks 4 posisi GABUNGAN semua pair,
      //--- DHS internal, total risiko — posisi bertambah saat loop jalan
      RiskCheck risk = CanOpenNewTrade(g_dayStartEquity, eq,
                                       CountMagicPositions(),
                                       EST_MALAM_RENCANA, isRabuRencana, base);
      if(!risk.bolehBuka)
         continue;

      //--- STEP 70.8: PAGAR RISIKO PER PAIR - risiko pair hari ini =
      //--- rugi terealisasi + rugi mengambang (+ risiko trade baru di
      //--- perbandingan sisa). Sisa < riskPercent ATAU pair terkunci
      //--- pagar -> tolak entry pair ini SAJA; pair lain tetap jalan
      //--- (asal akun belum kena pagar global 2.6% / 3.0%).
      //--- STEP 71.5: gate pagar per pair SATU tempat (FenceGuard):
      //--- pair terkunci / sisa < riskPercent -> tolak PAIR INI SAJA.
      //--- FIX OP: dulu tanpa kurung kurawal -> continue SELALU jalan,
      //--- semua kode di bawah (lot, korelasi, SendMarketOrder) mati.
      if(!FencePerPairEntryBoleh(base, g_dayStartEquity, g_cfg))
        {
         FaktaCatatBlok(base, "PAGAR", g_cfg.faktaBlokThrottleDetik); // 71.10: log jujur
         continue;
        }

      //--- STEP 70.6: KUNCI PER PAIR - 1 pair maks 1 posisi aktif
      //--- (BUY/SELL sama, Magic 1101 saja). Runner tetap hitung 1 ->
      //--- pair tetap terkunci sampai runner tutup. Total tetap maks 4
      //--- (langkah e) tapi harus 4 pair beda, bukan 4x pair yang sama.
      int posisiPair = PosisiBaseCount(base);
      if(posisiPair >= 1)
      {
       Print("PAIR_SIBUK_", base, ": ", posisiPair,
             " posisi aktif - entry baru ditolak (kunci per pair 70.6)");
       continue;
      }
      //--- g. LOTCALCULATOR: lot = MIN(risk, margin, daily), floor ke
      //--- VOLUME_STEP, biaya rencana di risiko efektif;
      //--- lot < MinLot -> SKIP + log LOT_SKIP (dari calculator)
      //--- STEP 70.10: biaya rencana = Biaya Asli pair ini (bukan biaya
      //--- pair chart) supaya lot per pair pakai biaya pair itu
      //--- STEP 70.23B (keputusan audit): LOT pakai malam=1 — antisipasi
      //--- posisi ternyata menginap; biaya menginap masuk penyebut lot
      //--- (lot lebih kecil & konservatif). Entry guard tetap malam=0
      //--- (intraday boleh). Trade tutup hari sama = lot sedikit lebih
      //--- kecil dari optimal, tidak apa - lebih aman.
      double biayaPairPips = CalcTotalBiayaPips(sig.isBuy ? 1 : -1, 1,
                                             isRabuRencana, base);
      double lot = CalculateLotSTBAYU01(base, SLAwalPipsKelas(base), g_dayStartEquity,
                                        dailyLossSoFar, biayaPairPips);
      if(lot <= 0.0)
        {
         //--- STEP 71.4: MODAL_KURANG dll — alasan dari LotCalculator
         //--- dikirim ke Heartbeat (NEXT tampil, JANGAN dipaksa entry)
         LotStatusTambah71(base, LotStatusNama(g_lotStatusTerakhir),
                           g_lotAlasanTerakhir);
         FaktaCatatBlok(base, LotStatusNama(g_lotStatusTerakhir) + " " +
                            g_lotAlasanTerakhir, g_cfg.faktaBlokThrottleDetik); // 71.10: MODAL_KURANG dll jujur
         continue;
        }
      LotStatusTambah71(base, "OK",
                        "lot " + DoubleToString(lot, 2) + " siap (risiko 0.65% x equity)");

      //--- lolos SEMUA cek -> goodPairs (pair base TANPA suffix, arah
      //--- + alasan dari sinyal asli; bukan pair contoh)
      double close1 = iClose(symbol, PERIOD_CURRENT, 1);
      //--- STEP 71.6: nama pola struktur SATU SUMBER (StrukturSR.mqh)
      string pola = StrukturSRTipe(sig.isBuy, close1, resistance, support);
      string alasanSetup = (jalur71 == "JALUR_B")
                            ? "JALUR_B: " + ketB71
                            : "JALUR_A: " + pola;
      string alasan = alasanSetup; // STEP 71.6: label JALUR_A/JALUR_B satu tempat
      if(goodN > 0)
         goodJson += ",";
      goodJson += "{\"symbolDisplay\":\"" + base + "\"";
      goodJson += ",\"direction\":\"" + (sig.isBuy ? "BUY" : "SELL") + "\"";
      goodJson += ",\"checks\":{\"ema\":true,\"rsi\":true,\"volume\":true,\"sr\":true,\"news\":true}";
      goodJson += ",\"alasan\":\"" + alasan + "\"}";
      goodN++;

      //--- order (autopilot OFF = evaluasi tetap, order tidak)
      if(!AUTOPILOT)
         continue;
      //--- cek final SymbolResolver saat order (pair bisa hilang di
      //--- tengah sesi) -> SKIP + log PAIR_TIDAK_ADA, EA TIDAK stop
      string symFinal = ResolveSymbol(base);
      if(symFinal == "" || symFinal != symbol)
        {
         if(TimeCurrent() - g_lastPairWarn >= 60)
           {
            Print("PAIR_TIDAK_ADA: ", base,
                  " — entry di-skip, EA tetap jalan (SymbolResolver)");
            g_lastPairWarn = TimeCurrent();
           }
         continue;
        }
      //--- OrderSend + SL awal (ExitManager 67.6; SL = slPips config)
      //--- STEP 70.12: SL ATR per pair (1.5 x ATR 14, clamp 30-80
      //--- forex / maks 120 XAUUSD) - bukan 60 pips mentah
      double slPipsAtr = SLAwalPipsKelas(base); // 70.14: SL ATR per kelas
      //--- FIX OP: SL dihitung dari harga EKSEKUSI sekarang (Ask BUY /
      //--- Bid SELL), bukan close bar sinyal - jarak SL nyata = jarak
      //--- yang dipakai LotCalculator (risiko 0.65% tidak melebar).
      double hargaEksekusi = sig.isBuy ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                                       : SymbolInfoDouble(symbol, SYMBOL_BID);
      if(hargaEksekusi <= 0.0)
         hargaEksekusi = sig.entryPrice;
      double sl = CalcInitialSL(base, sig.isBuy, hargaEksekusi, slPipsAtr);
      if(sl <= 0.0)
        {
         Print("STBAYU01 BATAL SL tidak valid (StopLevel) ", base);
         continue;
        }
      //--- STEP 21.0: data jurnal order ini — risiko USD = riskPercent% x
      //--- equity SAAT ENTRY (spec), berita saat entry dari NewsGate.
//--- STEP 71.7: KORELASI PEARSON (Filter/KorelasiPearson.mqh) —
//--- menggantikan korelasi arah-USD sederhana (70.12): r > 0.75 blok,
//--- 0.40..0.75 lot CORR_LOT_50, berlawanan USD = natural hedge penuh.
      string ketCorr71 = "";
      double faktorKorelasi = KorelasiFaktor(symbol, base, sig.isBuy, g_cfg, ketCorr71);
      if(faktorKorelasi <= 0.0)
        {
         Print("CORR_BLOK_", base, ": ", ketCorr71, " (71.7)");
         FaktaCatatBlok(base, "KORELASI " + ketCorr71, g_cfg.faktaBlokThrottleDetik); // 71.10
         continue;
        }
      if(faktorKorelasi < 1.0)
         Print("CORR_LOT_50_", base, ": ", ketCorr71, " (71.7)");
      g_pendingNews    = NewsAtEntryLabel(base);
      //--- STEP 70.13: lot trade berikutnya pair itu -50% (spike
      //--- berlawanan: slippage > 10 pips / spread spike sebelumnya)
      double faktorSpike = 1.0;
      int spIdxL = SpIdxEnsure(base);
      if(spIdxL >= 0 && g_spLotHalf[spIdxL])
        {
         faktorSpike = 0.5;
         g_spLotHalf[spIdxL] = false; // sekali pakai
         Print("SPIKE_LOT_50_", base, ": lot trade berikutnya dipotong 50% (70.13)");
        }
      //--- STEP 70.15: lot -50% utk 1 trade pertama per pair pasca badai
      double faktorBadai = 1.0;
      if(BadaiLotAmbil(base))
        {
         faktorBadai = 0.5;
         Print("BADAI_LOT_50_", base,
               ": trade pertama pasca badai, lot dipotong 50% (70.15)");
        }
      //--- 71.7: faktor news MEDIUM (NewsGateTingkat) ikut rantai faktor
      //--- FIX OP: lot hasil faktor di-FLOOR ke step (dulu dibulatkan ke
      //--- terdekat + dinaikkan ke MinLot -> potongan 50% tidak berlaku
      //--- di 0.01 dan 0.015 jadi 0.02 = risiko > 0.65%). Di bawah
      //--- MinLot = SKIP (sesuai aturan LotCalculator: jangan paksa).
      double lotKorelasi = LotFaktorFloor71(symFinal,
                                lot * faktorKorelasi * faktorSpike * faktorBadai * g_newsFaktorLot71);
      if(lotKorelasi <= 0.0)
        {
         //--- flag sekali-pakai dikembalikan (belum ada trade)
         if(faktorSpike < 1.0 && spIdxL >= 0)
            g_spLotHalf[spIdxL] = true;
         if(faktorBadai < 1.0)
            BadaiLotSet(base);
         string alasanLot71 = "lot setelah faktor (korelasi/spike/badai/news) < lot minimum broker";
         Print("LOT_SKIP_FAKTOR_", base, ": ", alasanLot71);
         LotStatusTambah71(base, "MODAL_KURANG", alasanLot71);
         FaktaCatatBlok(base, "LOT_SKIP_FAKTOR", g_cfg.faktaBlokThrottleDetik);
         continue;
        }
      //--- V73: konteks jurnal dari LOT AKHIR (setelah faktor korelasi/
      //--- spike/badai/news) dan jarak SL nyata. Dulu risiko = 0.65% x
      //--- equity walau lot dipotong 50% -> resultR jurnal terlalu kecil.
      double rugiSl1Lot = 0.0;
      g_pendingSL = sl;
      g_pendingRiskPerLot = 0.0;
      if(OrderCalcProfit(sig.isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, symFinal,
                         1.0, hargaEksekusi, sl, rugiSl1Lot) && rugiSl1Lot < 0.0)
         g_pendingRiskPerLot = -rugiSl1Lot;
      g_pendingRiskUsd = (g_pendingRiskPerLot > 0.0)
                         ? g_pendingRiskPerLot * lotKorelasi
                         : eq * g_cfg.riskPercent / 100.0; // fallback lama
      //--- STEP 718: SendMarketOrder SEKALI + catat JALUR (A=S/R,
      //--- B=Pullback) utk posisi baru (dari keputusan jalur71 saat
      //--- entry ini, bukan tebakan NEXT)
      if(SendMarketOrder(base, symbol, sig.isBuy, lotKorelasi, sl))
        {
         PendingOrderSimpan(g_lastOrderTicket); // V73: konteks jurnal per order
         ulong tiketBaru71 = 0;
         for(int jp71 = PositionsTotal() - 1; jp71 >= 0; jp71--)
           {
            ulong tk71 = PositionGetTicket(jp71);
            if(tk71 == 0 || tk71 <= tiketBaru71)
               continue;
            if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
               continue;
            if(PositionGetString(POSITION_SYMBOL) != symbol)
               continue;
            tiketBaru71 = tk71;
           }
         if(tiketBaru71 > 0)
            JalurPosisiSimpan(tiketBaru71, (jalur71 == "JALUR_B" ? "B" : "A"));
        }
     }

   //--- goodPairs dari hasil loop PASAR (bukan daftar tetap):
   //--- kosong = array kosong, BUKAN pair contoh (STEP 69.8/69.13)
   g_goodPairsJson = (goodN > 0) ? "[" + goodJson + "]" : "[]";
  }

//+------------------------------------------------------------------+
//| STEP 21.0: pengirim jurnal — trade live/demo yang SUDAH CLOSE     |
//| dikirim ke /api/trades dgn field baru resultR & newsAtEntry.      |
//| resultR = profit USD / risiko USD saat entry; risiko 0/tidak     |
//| ketemu -> null (bukan 0). Trade lama TIDAK diisi ulang.          |
//+------------------------------------------------------------------+
int FindTrkIndex(long posId)
  {
   for(int i = 0; i < STBAYU01_MAX_TRACK; i++)
      if(g_trkPos[i] == posId)
         return i;
   return -1;
  }

#endif // PIPELINE_MQH_710
