//+------------------------------------------------------------------+
//| FenceGuard.mqh — STEP 71.5 (1 FILE = 1 FUNGSI)                   |
//| SATU-SATUNYA penjaga PAGAR BERLAPIS (internal 2.6% + outer 3.0% +|
//| per pair 3.0%). Ambang SATU SUMBER dari StrategyConfig (g_cfg) — |
//| TIDAK ada angka pagar tulis tangan di file lain.                 |
//|   - internal (dailyMaxLossPercent 2.6): FenceHarianCek kode 1 ->  |
//|     EA tutup serentak (CloseAllEmergency), lalu tanpa entry baru |
//|     sampai hari baru / AKTIFKAN LAGI                             |
//|   - outer (dailyHardStopOuter 3.0): FenceHarianCek kode 2 ->     |
//|     tanpa entry baru (pagar luar); RiskManager CanOpenNewTrade   |
//|     tetap sumber gating entry (71.3 murni risk, dipakai ulang)   |
//|   - per pair (dailyHardStopOuter 3.0): FencePerPairCek hanya     |
//|     mengunci + menutup PAIR ITU SAJA; pair lain tetap bisa entry |
//|     (FencePerPairEntryBoleh di gate entry). Posisi lama pair     |
//|     lain TIDAK disentuh.                                         |
//| Blok pagar per pair dipindah VERBATIM dari EA_Sentinel (70.8).   |
//| TIDAK menghitung biaya (Biaya 71.3), lot (LotCalculator 71.4),   |
//| skor, badai, SL/trailing (ExitManager), heartbeat (EA).          |
//+------------------------------------------------------------------+
#ifndef FENCE_GUARD_MQH_715
#define FENCE_GUARD_MQH_715

//+------------------------------------------------------------------+
//| STEP 70.8 - PAGAR RISIKO PER PAIR (3.0% dari ekuitas awal hari).  |
//| Risiko pair hari ini = rugi terealisasi pair hari ini (net, dari  |
//| history deals + OnTradeTransaction, Biaya Asli sudah terhitung di |
//| profit deal) + rugi mengambang posisi aktif pair + risiko trade   |
//| baru (riskPercent). Kena 3.0% = tutup posisi pair itu saja        |
//| (market), kunci pair sampai ganti hari, pair lain tetap jalan.    |
//| Reset harian tiap ganti hari waktu server broker (dayStamp).      |
#define STBAYU01_MAX_PAGAR 64
struct PagarPair
  {
   string base;
   double realizedNet; // USD: sum profit+swap+komisi deal close pair ini hari ini
   bool   lockPenuh;   // pagar 3.0% kena -> kunci sampai ganti hari
  };
PagarPair g_pagar[STBAYU01_MAX_PAGAR];
int g_pagarN = 0;

int PagarIdx(string base)
  {
   for(int i = 0; i < g_pagarN; i++)
      if(g_pagar[i].base == base)
         return i;
   if(g_pagarN < STBAYU01_MAX_PAGAR)
     {
      g_pagar[g_pagarN].base = base;
      g_pagar[g_pagarN].realizedNet = 0.0;
      g_pagar[g_pagarN].lockPenuh = false;
      g_pagarN++;
      return g_pagarN - 1;
     }
   return -1;
  }

//--- rugi mengambang pair = sum min(0, POSITION_PROFIT) posisi aktif
//--- pair itu (ruginya saja; floating positif tidak menambah budget)
double PagarFloatingLoss(string base)
  {
   double rugi = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
         continue;
      if(BaseDariSimbol(PositionGetString(POSITION_SYMBOL)) != base)
         continue;
      double pf = PositionGetDouble(POSITION_PROFIT);
      if(pf < 0.0)
         rugi += -pf;
     }
   return rugi;
  }

//--- total risiko pair hari ini (persen dari ekuitas awal hari)
double PagarTotalPct(string base, double dayStartEquity)
  {
   int idx = PagarIdx(base);
   if(idx < 0)
      return 0.0;
   double rugiRealized = (g_pagar[idx].realizedNet < 0.0)
                         ? -g_pagar[idx].realizedNet : 0.0;
   double rugiFloating = PagarFloatingLoss(base);
   if(dayStartEquity <= 0.0)
      return 0.0;
   return (rugiRealized + rugiFloating) / dayStartEquity * 100.0;
  }

//+------------------------------------------------------------------+
//| STEP 70.17: BACKFILL JURNAL dari history deal MT5 (live saja).    |
//| Deal OUT/INOUT/OUT_BY dgn posisi ber-Magic 1101 dikirim ke NEXT   |
//| /api/trades (dedupe by id "live-<pos>-<deal>"). Honest: resultR   |
//| null (risiko saat entry tidak tersimpan), news BACKFILL HISTORY. |
//+------------------------------------------------------------------+
void JurnalBackfillHistory()
  {
   datetime dari = TimeCurrent() - 30 * 86400;
   if(!HistorySelect(dari, TimeCurrent() + 60))
      return;
   int total = HistoryDealsTotal();
   if(total <= 0)
     {
      Print("JURNAL BACKFILL: history kosong 30 hari - tidak ada yang dikirim");
      return;
     }
   //--- pass 1: magic entry per POSITION_ID (deal OUT bisa ber-magic
   //--- 0 bila posisi ditutup dari luar EA - pasangan entry tetap EA)
   int posN = 0;
   long posIdA[];
   long posMagicA[];
   for(int i = 0; i < total; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN)
         continue;
      long pid = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      long mg = HistoryDealGetInteger(tk, DEAL_MAGIC);
      if(mg != g_cfg.magic)
         continue;
      bool ada = false;
      for(int k = 0; k < posN; k++)
         if(posIdA[k] == pid)
           {
            ada = true;
            break;
           }
      if(ada)
         continue;
      ArrayResize(posIdA, posN + 1);
      ArrayResize(posMagicA, posN + 1);
      posIdA[posN] = pid;
      posMagicA[posN] = mg;
      posN++;
     }
   //--- pass 2: deal close dari posisi EA -> kirim jurnal
   int kirimN = 0;
   for(int i = 0; i < total; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      ENUM_DEAL_ENTRY ent = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(ent != DEAL_ENTRY_OUT && ent != DEAL_ENTRY_INOUT && ent != DEAL_ENTRY_OUT_BY)
         continue;
      long pid = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      long mg = 0;
      bool milikEA = false;
      for(int k = 0; k < posN; k++)
         if(posIdA[k] == pid)
           {
            mg = posMagicA[k];
            milikEA = true;
            break;
           }
      if(!milikEA)
         continue;
      string sym = HistoryDealGetString(tk, DEAL_SYMBOL);
      double profit = HistoryDealGetDouble(tk, DEAL_PROFIT);
      ENUM_DEAL_TYPE tp2 = (ENUM_DEAL_TYPE)HistoryDealGetInteger(tk, DEAL_TYPE);
      bool isBuy = (tp2 == DEAL_TYPE_SELL); // deal SELL = tutup BUY
      //--- entry deal = deal IN pertama posisi ini
      double entryP = 0.0;
      datetime entryT = 0;
      if(HistorySelectByPosition(pid))
        {
         for(int k = 0; k < HistoryDealsTotal(); k++)
           {
            ulong ek = HistoryDealGetTicket(k);
            if(ek == 0)
               continue;
            if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(ek, DEAL_ENTRY) == DEAL_ENTRY_IN)
              {
               entryP = HistoryDealGetDouble(ek, DEAL_PRICE);
               entryT = (datetime)HistoryDealGetInteger(ek, DEAL_TIME);
               break;
              }
           }
        }
      HistorySelect(dari, TimeCurrent() + 60);
      string tid = "live-" + IntegerToString((int)pid) + "-" +
                   IntegerToString((int)tk);
      string json = "{";
      json += "\"id\":\"" + tid + "\"";
      json += ",\"time\":\"" + TimeToString((datetime)HistoryDealGetInteger(tk, DEAL_TIME), TIME_DATE | TIME_SECONDS) + "\"";
      json += ",\"pair\":\"" + sym + "\"";
      json += ",\"strategyId\":\"STBAYU01\"";
      json += ",\"direction\":\"" + (isBuy ? "BUY" : "SELL") + "\"";
      json += ",\"lot\":" + DoubleToString(HistoryDealGetDouble(tk, DEAL_VOLUME), 2);
      json += ",\"entry\":" + DoubleToString(entryP, 5);
      json += ",\"sl\":0";
      json += ",\"tp\":0";
      json += ",\"exit\":" + DoubleToString(HistoryDealGetDouble(tk, DEAL_PRICE), 5);
      json += ",\"profit\":" + DoubleToString(profit, 2);
      json += ",\"commission\":" + DoubleToString(HistoryDealGetDouble(tk, DEAL_COMMISSION), 2);
      json += ",\"swap\":" + DoubleToString(HistoryDealGetDouble(tk, DEAL_SWAP), 2);
      json += ",\"reasonEntry\":\"STBAYU01 ENTRY Magic " + IntegerToString(g_cfg.magic) + " (backfill history)\"";
      json += ",\"reasonExit\":\"BACKFILL HISTORY\"";
      json += ",\"resultR\":null";
      json += ",\"newsAtEntry\":\"BACKFILL HISTORY\"";
      json += "}";
      char post[];
      StringToCharArray(json, post, 0, StringLen(json));
      char r3[];
      string h3;
      int res = WebRequest("POST", NEXT_URL + "/api/trades",
                           "Content-Type: application/json\r\nx-api-key: " + g_token + "\r\n",
                           3000, post, r3, h3);
      kirimN++;
      Print("JURNAL BACKFILL kirim #", tk, " ", sym, " profit=",
            DoubleToString(profit, 2), " -> HTTP ", res);
     }
   Print("JURNAL BACKFILL selesai: ", kirimN, " trade dari ", total, " deal dikirim ke NEXT (dedupe aman)");
  }
//+------------------------------------------------------------------+
//| STEP 70.8: muat history kunci per pair dari history deal MT5       |
//+------------------------------------------------------------------+
void PagarMuatHistory()
  {
   g_pagarN = 0;
   datetime mulai = (datetime)((long)TimeCurrent() / 86400 * 86400);
   if(!HistorySelect(mulai, TimeCurrent() + 60))
      return;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0)
         continue;
      if(HistoryDealGetInteger(d, DEAL_MAGIC) != g_cfg.magic)
         continue;
      long entryT = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entryT != DEAL_ENTRY_OUT && entryT != DEAL_ENTRY_OUT_BY)
         continue;
      string b = BaseDariSimbol(HistoryDealGetString(d, DEAL_SYMBOL));
      int idx = PagarIdx(b);
      if(idx < 0)
         continue;
      g_pagar[idx].realizedNet +=
         HistoryDealGetDouble(d, DEAL_PROFIT) +
         HistoryDealGetDouble(d, DEAL_SWAP) +
         HistoryDealGetDouble(d, DEAL_COMMISSION);
     }
   Print("PAGAR_PAIR: realized hari ini dimuat ulang dari history (",
         g_pagarN, " pair) - reset harian otomatis tiap ganti hari server");
  }

//+------------------------------------------------------------------+
//| FenceGantiHari — reset pagar per pair di ganti hari server       |
//| (VERBATIM dari blok rollover EA 70.8; dipanggil EA saat ganti    |
//| hari — pagar luar/darurat tetap EA karena flag akun global).     |
//+------------------------------------------------------------------+
void FenceGantiHari()
  {
   if(g_pagarN > 0)
     {
      g_pagarN = 0;
      Print("PAGAR_PAIR RESET HARIAN: rugi terealisasi per pair nol ",
            "lagi, kunci pagar dibuka (ganti hari server)");
     }
  }

//+------------------------------------------------------------------+
//| FenceHarianCek — pagar berlapis HARIAN dari ekuitas awal hari.   |
//| return: 0 = aman; 1 = INTERNAL kena (2.6 -> EA tutup darurat);   |
//| 2 = OUTER kena (3.0 -> tanpa entry baru; defensif, normalnya     |
//| internal menutup dulu karena 2.6 < 3.0). Rumus loss % SATU.      |
//+------------------------------------------------------------------+
int FenceHarianCek(double dayStartEquity, double equity,
                   const STBAYU01Config &cfg, string &alasan)
  {
   alasan = "";
   if(dayStartEquity <= 0.0)
      return 0; // belum ada data ekuitas awal — jangan menebak
   double lossPct = MathMax(0.0, (dayStartEquity - equity) /
                                  dayStartEquity * 100.0);
   if(lossPct >= cfg.dailyMaxLossPercent)
     {
      alasan = "INTERNAL_" + DoubleToString(cfg.dailyMaxLossPercent, 2) +
               "PCT loss=" + DoubleToString(lossPct, 2) + "%";
      return 1;
     }
   if(lossPct >= cfg.dailyHardStopOuter)
     {
      alasan = "OUTER_" + DoubleToString(cfg.dailyHardStopOuter, 2) +
               "PCT loss=" + DoubleToString(lossPct, 2) + "%";
      return 2;
     }
   return 0;
  }

//+------------------------------------------------------------------+
//| FencePerPairCek — per pair 3.0% kena: kunci + sinyal tutup PAIR   |
//| ITU SAJA. return true = kena pagar (EA menjalankan TutupPair);   |
//| false = aman. Pemanggil (ManagePositions per tick) yang mengek-  |
//| kusi close, FenceGuard hanya memutuskan (SATU penjaga pagar).    |
//+------------------------------------------------------------------+
bool FencePerPairCek(const string base, const double dayStartEquity,
                     const STBAYU01Config &cfg)
  {
   int idx = PagarIdx(base);
   if(idx < 0)
      return false; // pair belum pernah trade hari ini — aman
   if(g_pagar[idx].lockPenuh)
      return false; // sudah terkunci (posisi sudah ditutup kemarin)
   double pct = PagarTotalPct(base, dayStartEquity);
   if(pct >= cfg.dailyHardStopOuter && PagarFloatingLoss(base) > 0.0)
     {
      g_pagar[idx].lockPenuh = true;
      Print("PAIR_RISK_3PCT_", base, ": total ",
            DoubleToString(pct, 2), "% >= ",
            DoubleToString(cfg.dailyHardStopOuter, 1),
            "% (ekuitas awal hari ",
            DoubleToString(dayStartEquity, 2),
            ") - tutup posisi pair ini, kunci sampai ganti hari");
      return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
//| FencePerPairEntryBoleh — gate entry per pair (VERBATIM dari loop |
//| entry EA 70.8): pair terkunci ATAU sisa pagar < riskPercent ->   |
//| tolak entry PAIR INI SAJA; pair lain tetap jalan.                |
//+------------------------------------------------------------------+
bool FencePerPairEntryBoleh(const string base, const double dayStartEquity,
                            const STBAYU01Config &cfg)
  {
   int pagarIdx = PagarIdx(base);
   double pagarTotalPct = PagarTotalPct(base, dayStartEquity);
   double pagarSisaPct = cfg.dailyHardStopOuter - pagarTotalPct;
   if((pagarIdx >= 0 && g_pagar[pagarIdx].lockPenuh) ||
      pagarSisaPct < cfg.riskPercent)
     {
      Print("PAIR_RISK_PENUH_", base, ": terpakai ",
            DoubleToString(pagarTotalPct, 2), "% dari ",
            DoubleToString(cfg.dailyHardStopOuter, 1), "%, sisa ",
            DoubleToString(pagarSisaPct, 2), "% < risiko ",
            DoubleToString(cfg.riskPercent, 2),
            "% - entry pair ini ditolak (pagar per pair 70.8)");
      return false;
     }
   return true;
  }

#endif // FENCE_GUARD_MQH_715
