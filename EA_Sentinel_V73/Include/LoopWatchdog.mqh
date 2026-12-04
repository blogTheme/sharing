//+------------------------------------------------------------------+
//| LoopWatchdog.mqh — STEP 71.5 (1 FILE = 1 FUNGSI)                 |
//| Pemisah siklus eksekusi 3 LOOP (tugas TIDAK saling duplikat):    |
//|   OnTick  = real-time milidetik: pagar equity harian + pagar per |
//|             pair + eksekusi SL Ratchet (ManagePositions).        |
//|   OnTimer = 1-3 detik: kirim Heartbeat, cek gagal koneksi utk    |
//|             SAFE_MODE (SafeMode.mqh), jadwal tutup sebelum       |
//|             tengah malam (TutupMalamJadwal di file ini).         |
//|   OnBar   = pergantian candle (isNewBar di OnTick): Shadow SL    |
//|             (evaluasi per tutup bar di ManagePositions) + pindai |
//|             kandidat Top-4 (MuatKandidat + HitungSkorPair).      |
//| Urutan a-h tetap SATU tempat (OnTick EA = orkestrasi a-h) — file |
//| ini HANYA memindahkan jadwal tutup tengah malam dari Manage      |
//| Positions ke loop OnTimer (VERBATIM 70.23B).                     |
//| Fallback TESTER: OnTimer tidak jalan di tester -> OnTick memang- |
//| gil TutupMalamJadwal hanya bila g_isTester (throttle 1x/menit    |
//| internal membuat panggilan dobel aman — tidak duplikat eksekusi).|
//+------------------------------------------------------------------+
#ifndef LOOP_WATCHDOG_MQH_715
#define LOOP_WATCHDOG_MQH_715

void TutupMalamJadwal()
  {
   for(int iM = PositionsTotal() - 1; iM >= 0; iM--)
     {
      ulong ticket = PositionGetTicket(iM);
      if(ticket == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      int si = ShadowCari(ticket);
      if(si < 0 || g_shadowSLn >= 32)
         continue;

      //--- STEP 70.23B (keputusan audit): posisi TIDAK UNTUNG jangan
      //--- menginap bayar swap mahal. 1 jam sebelum tengah malam server:
      //--- floating < biaya swap 1 malam (arah posisi) -> tutup SEBELUM
      //--- tengah malam. Kecuali trend masih kuat (ADX >= 25, ambang
      //--- sama dgn skor) -> boleh menginap, profit trend nutup swap.
      //--- Throttle 1x per menit per posisi (slot bayangan SL).
      static datetime malamCek23[32];
      MqlDateTime dtM23;
      TimeToStruct(TimeCurrent(), dtM23);
      datetime menit23 = TimeCurrent() - (TimeCurrent() % 60); // 1x/menit
      if(dtM23.hour == 23 && malamCek23[si] != menit23)
        {
         malamCek23[si] = menit23;
         double swapLotM23 = SymbolInfoDouble(sym, isBuy ? SYMBOL_SWAP_LONG
                                                          : SYMBOL_SWAP_SHORT);
         double biayaSwapUSD = MathMax(0.0, -swapLotM23) *
                               PositionGetDouble(POSITION_VOLUME);
         if(biayaSwapUSD > 0.0)
           {
            double floatingM23 = PositionGetDouble(POSITION_PROFIT) +
                                 PositionGetDouble(POSITION_SWAP);
            string baseM23 = BaseDariSimbol(sym);
            double adxM23 = 0.0;
            for(int skM23 = 0; skM23 < g_skorN; skM23++)
               if(g_skorList[skM23].base == baseM23)
                 {
                  adxM23 = g_skorList[skM23].adx;
                  break;
                 }
            bool trendKuat = (adxM23 >= 25.0);
            if(floatingM23 < biayaSwapUSD && !trendKuat)
              {
               Print("SWAP_MALAM_TUTUP_", baseM23, ": floating ",
                     DoubleToString(floatingM23, 2), " < biaya swap 1 malam ",
                     DoubleToString(biayaSwapUSD, 2), " USD (ADX ",
                     DoubleToString(adxM23, 1), ") - tutup sebelum tengah",
                     " malam, jangan bayar swap mahal (70.23B)");
               TutupPair(baseM23);
               return; // satu tutup per panggilan — throttle 1x/menit lanjut
              }
           }
        }
     }
  }

#endif // LOOP_WATCHDOG_MQH_715
