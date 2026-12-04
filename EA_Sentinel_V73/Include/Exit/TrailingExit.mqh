//+------------------------------------------------------------------+
//| Exit/TrailingExit.mqh - STEP 71.9 (1 FILE = 1 Fungsi evaluasi)    |
//| SATU-SATUNYA evaluasi TRAILING + KUNCI MODAL per tutup bar -      |
//| dipindah VERBATIM dari ManagePositions (70.12/70.7B):             |
//|  - TAHAP kunci modal bertahap: kunciBreakevenPips -> 0.5x biaya;  |
//|    kunciTahap2Pips -> biaya penuh (SATU SUMBER, dulu 25 tulis     |
//|    tangan);                                                       |
//|  - TAHAP trailing: tangga pertama (cfg.tanggaPertamaPips) 3 pips  |
//|    di belakang tutup bar, lalu rumus 51 lama (UpdateStepTrailing  |
//|    ExitManager audited - dipakai ulang, rumus TIDAK diubah);      |
//|  - Biaya = SATU PINTU CalcTotalBiayaPips (spread rata20 + komisi  |
//|    + swap menginap) - level kunci modal menyeluruh biaya asli;    |
//|  - TP 0 = RUNNER (cfg.takeProfitPips SATU SUMBER): TP standar     |
//|    tidak dipasang; trade berjalan RUNNER + trailing ratchet -     |
//|    TIDAK ada hard stop: SL ratchet satu arah (SlRatchetOk).       |
//| Eksekusi TIDAK dibuat baru: kirim SL lewat ShadowKirimSL          |
//| (ShadowSl.mqh, jalur lama). Tidak ada skor/filter/lot di sini.    |
//+------------------------------------------------------------------+
#ifndef TRAILINGEXIT_MQH_719
#define TRAILINGEXIT_MQH_719

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>
#include <ExitManager.mqh> // UpdateStepTrailing audited (rumus 51 lama)
#include <SL/SlRatchet.mqh> // 71.9: SATU ratchet
#include <SL/ShadowSl.mqh> // jalur kirim SL lama

void TrailingExitEvalBar(const ulong ticket, const string sym, const bool isBuy,
                         const double entry, const double curSL, const int si,
                         const double close1, const double biayaBE,
                         const STBAYU01Config &cfg)
  {
   SymbolSpecs specs = GetSymbolSpecs(sym);
   double pipSize = GetPipSize(sym);
   if(pipSize <= 0.0)
      return;
   //--- level BE menyeluruh biaya (SATU PINTU 71.9: dipakai dgn arah posisi)
   double beLevel = isBuy ? entry + biayaBE * pipSize
                          : entry - biayaBE * pipSize;
      //--- TAHAP 1: KUNCI MODAL BERTAHAP (STEP 70.12):
      //--- Tahap 1 di tutup bar untung 15 pips -> SL = entry +/-
      //--- 0.5 x Biaya Asli; Tahap 2 di tutup bar untung 25 pips
      //--- -> SL = entry +/- Biaya Asli. Bayangan dulu, SL asli
      //--- setelah bar tutup (70.7B). RatchetOk 70.11 tetap.
      if(g_shadowSL[si].beStage < 2)
        {
         double profitPips = isBuy ? (close1 - entry) / pipSize
                                   : (entry - close1) / pipSize;
         bool tutupDiAtasBuka = isBuy ? (close1 > entry) : (close1 < entry);
         //--- target tahap ini: 1 = 0.5 x biaya (di 15 pips),
         //--- 2 = biaya penuh (di 25 pips)
         int targetStage = 0;
         double beLevelTarget = 0.0;
         string labelStage = "";
         if(profitPips >= cfg.kunciTahap2Pips && g_shadowSL[si].beStage < 2) // 71.9: SATU SUMBER
           {
            targetStage = 2;
            beLevelTarget = beLevel;
            labelStage = "tahap2";
           }
         else if(profitPips >= g_cfg.kunciBreakevenPips &&
                 g_shadowSL[si].beStage < 1)
           {
            targetStage = 1;
            beLevelTarget = isBuy ? entry + 0.5 * biayaBE * pipSize
                                  : entry - 0.5 * biayaBE * pipSize;
            labelStage = "tahap1(0.5x biaya)";
           }
         if(targetStage > 0 && tutupDiAtasBuka)
           {
            double slBaru = NormalizeDouble(beLevelTarget, specs.Digits);
            //--- STEP 70.11 RATCHET SATU ARAH (wajib, tidak boleh
            //--- dilanggar): BUY kandidat SL baru harus LEBIH BESAR
            //--- dari SL asli sekarang; SELL harus LEBIH KECIL.
            //--- Kandidat lebih buruk = TOLAK, pakai SL lama.
            bool RatchetOk = SlRatchetOk(isBuy, slBaru, curSL); // 71.9: SATU ratchet
            Print("SL BAYANGAN (kunci modal ", labelStage, ") ",
                  (isBuy ? "BUY" : "SELL"),
                  " #", ticket, " entry=", DoubleToString(entry, 5),
                  " tutupBar=", DoubleToString(close1, 5),
                  " untung=", DoubleToString(profitPips, 1), " pips",
                  " biayaAsli=", DoubleToString(biayaBE, 2),
                  " bayangan=", DoubleToString(slBaru, 5));
            if(RatchetOk && ShadowKirimSL(ticket, sym, slBaru))
              {
               g_shadowSL[si].beStage = targetStage;
               g_shadowSL[si].breakevenDone = (targetStage >= 2);
               g_shadowSL[si].shadowSL = 0.0;
               Print("SL BAYANGAN TERKIRIM (kunci modal ", labelStage,
                     ") #", ticket,
                     " SL asli -> ", DoubleToString(slBaru, 5));
              }
           }
         return; // trailing baru mulai SETELAH kunci modal tahap 2
        }

      //--- TAHAP 2: TRAILING BERTAHAP (STEP 70.12): tangga pertama
      //--- 25 pips (SL = 3 pips di belakang tutup bar BUY / di atas
      //--- tutup bar SELL), lalu rumus 51 lama (Step 51 + Buffer 3,
      //--- rumus TIDAK diubah). Guard RatchetOk 70.11 tetap.
      double profitPipsTrail = isBuy ? (close1 - entry) / pipSize
                                     : (entry - close1) / pipSize;
      double kandidat = 0.0;
      bool tanggaPertama = false;
      if(!g_shadowSL[si].tangga1Done &&
         profitPipsTrail >= cfg.tanggaPertamaPips && profitPipsTrail < cfg.stepPips) // 71.9: SATU SUMBER
        {
         //--- tangga pertama: 3 pips di belakang harga tutup bar
         kandidat = isBuy ? (close1 - g_cfg.bufferPips * pipSize)
                          : (close1 + g_cfg.bufferPips * pipSize);
         kandidat = NormalizeDouble(kandidat, specs.Digits);
         tanggaPertama = true;
        }
      else
         kandidat = UpdateStepTrailing(sym, isBuy, entry, curSL, close1);
      if(kandidat <= 0.0 || kandidat == curSL)
         return;
      //--- konfirmasi: bar tutup di ATAS level bayangan (BUY; SELL kebalikan)
      bool konfirmasi = isBuy ? (close1 >= kandidat) : (close1 <= kandidat);
      //--- STEP 70.11 RATCHET SATU ARAH (wajib, tidak boleh
      //--- dilanggar): SL terakhir = PAGAR PROFIT, bukan SL rugi.
      //--- SL terbaik = tertinggi pernah dicapai (BUY) / terendah
      //--- (SELL); SL tidak pernah mundur, jadi SL asli sekarang
      //--- ADALAH titik ekstrem itu. Guard: BUY kandidat harus LEBIH
      //--- BESAR dari SL asli sekarang; SELL LEBIH KECIL. Kandidat
      //--- lebih buruk = TOLAK kandidat, SL tetap diam di titik
      //--- tertinggi/terendah. Harga naik-turun = SL tetap tangga.
      bool RatchetOk = SlRatchetOk(isBuy, kandidat, curSL); // 71.9: SATU ratchet
      Print("SL BAYANGAN (trailing) ", (isBuy ? "BUY" : "SELL"), " #", ticket,
            " tutupBar=", DoubleToString(close1, 5),
            " bayangan=", DoubleToString(kandidat, 5),
            " SL asli sekarang=", DoubleToString(curSL, 5),
            " konfirmasi=", (konfirmasi ? "ya" : "belum"));
      if(konfirmasi && RatchetOk && ShadowKirimSL(ticket, sym, kandidat))
        {
         if(tanggaPertama)
            g_shadowSL[si].tangga1Done = true;
         Print("SL BAYANGAN TERKIRIM (trailing",
               (tanggaPertama ? " tangga1 25p" : ""), ") #", ticket,
               " SL asli -> ", DoubleToString(kandidat, 5),
               (tanggaPertama ? " (buffer 3 pips di belakang tutup bar, 1 arah)"
                              : " (step 51+buffer 3 pips, 1 arah)")); 
        }
  }

#endif // TRAILINGEXIT_MQH_719
