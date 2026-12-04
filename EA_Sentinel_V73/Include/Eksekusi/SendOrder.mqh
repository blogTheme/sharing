//+------------------------------------------------------------------+
//| Eksekusi/SendOrder.mqh - STEP 71.10 (1 FILE = 1 FUNGSI)          |
//| SATU-SATUNYA pengirim order pasar baru (tidak ada pengirim        |
//| kedua): SendMarketOrder dipindah VERBATIM dari EA.                |
//| WAJIB sebelum OrderSend (urutan tidak berubah):                   |
//|  1. Lot dari LotCalculator (CalculateLotSTBAYU01 di loop entry    |
//|     pipeline - lot <= 0 tidak pernah sampai sini);                |
//|  2. MarginGuardCek (MarginGuard.mqh 71.4) -> MARGIN_BLOK;         |
//|  3. SL awal = CalcInitialSL (ExitManager audited), cfg.slPips =   |
//|     60 pips SATU SUMBER (fallback jika SL kelas kosong);          |
//|  4. TP dari CalcInitialTP: TP 0 = RUNNER (SATU SUMBER).           |
//| magic = cfg.magic, deviasi = cfg.deviasiEntryPoin - SATU SUMBER,  |
//| tidak ada magic/deviasi tebakan. Filling dari broker (69.20) +    |
//| fallback 10030 (70.16) tidak diubah. Log via FaktaCatat (Log      |
//| file) - tidak mencatat sendiri di tempat lain.                   |
//+------------------------------------------------------------------+
#ifndef SENDORDER_MQH_710
#define SENDORDER_MQH_710

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>
#include <ExitManager.mqh>

//--- STEP 70.4: delay eksekusi order (ms) - rata-rata 10 order terakhir
#define STBAYU01_DELAY_SAMPEL 10
uint g_delayBuf[STBAYU01_DELAY_SAMPEL];
int g_delayN = 0;
int g_delayIdx = 0;
int g_delayMsAvg = 0;
//--- V73: ticket order terakhir yang SUKSES (0 = gagal) - kunci antrian
//--- konteks jurnal per order (multi-pair, lihat PendingOrderSimpan)
ulong g_lastOrderTicket = 0;

//--- STEP 70.8 (akar kunci bocor diperbaiki): order dikirim ke
//--- SIMBOL PAIR SINYAL (dulu selalu g_symbol = simbol chart, sehingga
//--- sinyal pair lain jadi entry EURUSD -> EURUSD menumpuk 4 di live).
bool SendMarketOrder(string baseOrder, string symOrder, bool isBuy, double lot, double sl)
 {
   MqlTradeRequest rq;
   MqlTradeResult  rs;
   ZeroMemory(rq);
   ZeroMemory(rs);
   rq.action    = TRADE_ACTION_DEAL;
   rq.symbol    = symOrder;
   rq.volume    = lot;
   rq.type      = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   rq.price     = isBuy ? SymbolInfoDouble(symOrder, SYMBOL_ASK)
                        : SymbolInfoDouble(symOrder, SYMBOL_BID);
   rq.sl        = sl;
   rq.tp        = CalcInitialTP(baseOrder, isBuy, rq.price, sl); // 0 = Runner
   rq.deviation = g_cfg.deviasiEntryPoin; // 71.10: SATU SUMBER (dulu 10 tulis tangan)
   rq.magic     = g_cfg.magic;
   //--- STEP 69.20: filling DARI BROKER (SYMBOL_FILLING_MODE) — bukan
   //--- hardcode IOC yang menyebabkan retcode 10030 di simbol Monex
   rq.type_filling = PilihFillingMode(symOrder);
   rq.comment = "STBAYU01";
   //--- STEP 71.4: MARGIN GUARD sebelum OrderSend — margin riil dari
   //--- OrderCalcMargin (bawaan MT5, leverage 1:30..1:1000/UNLIMITED
   //--- otomatis), Margin Level aman, stops level broker (cegah 10016).
   HasilMargin hm71;
   if(!MarginGuardCek(symOrder, isBuy, lot, rq.sl, rq.tp, hm71))
     {
      Print("MARGIN_BLOK_", baseOrder, ": ", hm71.alasan,
            " marginButuh=", DoubleToString(hm71.marginButuh, 2),
            " marginBebas=", DoubleToString(hm71.marginBebas, 2),
            " levelJaminan=", DoubleToString(hm71.levelJaminan, 1), "%");
      FaktaCatatBlok(baseOrder, "MARGIN_BLOK " + hm71.alasan,
                   g_cfg.faktaBlokThrottleDetik); // 71.10: log jujur
      LotStatusTambah71(baseOrder, "MARGIN_BLOK",
                        hm71.alasan + " (marginButuh " +
                        DoubleToString(hm71.marginButuh, 2) + ", bebas " +
                        DoubleToString(hm71.marginBebas, 2) + ")");
      return false;
     }
   //--- STEP 70.15: spread saat minta (pips, dari tick broker)
   double sprMintaP = 0.0;
   double pipOrd15 = GetPipSize(symOrder);
   if(pipOrd15 > 0.0)
     {
      double askM = SymbolInfoDouble(symOrder, SYMBOL_ASK);
      double bidM = SymbolInfoDouble(symOrder, SYMBOL_BID);
      sprMintaP = (askM - bidM) / pipOrd15;
     }
   //--- STEP 70.16: fallback filling utk simbol yang broker tolak
   //--- retcode 10030 (contoh OIL_NEXT: deklarasi filling broker 0 ->
   //--- 69.20 pilih RETURN -> tester/broker menolak). Percobaan PERTAMA
   //--- tetap hasil PilihFillingMode 69.20 (tidak diubah); kalau broker
   //--- menolak 10030, coba mode filling lain. Pair yang filling-nya
   //--- sudah cocok tidak berubah perilaku.
   ENUM_ORDER_TYPE_FILLING fillAlt[3];
   fillAlt[0] = rq.type_filling;
   fillAlt[1] = (fillAlt[0] == ORDER_FILLING_FOK) ? ORDER_FILLING_IOC :
                (fillAlt[0] == ORDER_FILLING_IOC) ? ORDER_FILLING_RETURN :
                ORDER_FILLING_FOK;
   fillAlt[2] = (fillAlt[1] == ORDER_FILLING_FOK) ? ORDER_FILLING_IOC :
                (fillAlt[1] == ORDER_FILLING_IOC) ? ORDER_FILLING_RETURN :
                ORDER_FILLING_FOK;
   bool ok = false;
   int delayMs = 0;
   g_lastOrderTicket = 0;
   for(int fc2 = 0; fc2 < 3 && !ok; fc2++)
     {
      rq.type_filling = fillAlt[fc2];
      //--- STEP 70.4: ukur delay eksekusi order (ms, GetTickCount)
      uint delayT0 = GetTickCount();
      ok = OrderSend(rq, rs);
      delayMs += int(GetTickCount() - delayT0);
      if(fc2 == 0)
        {
         g_delayBuf[g_delayIdx] = int(GetTickCount() - delayT0);
         g_delayIdx = (g_delayIdx + 1) % STBAYU01_DELAY_SAMPEL;
         if(g_delayN < STBAYU01_DELAY_SAMPEL)
            g_delayN++;
        }
      //--- V72 P0: partial fill adalah eksekusi valid parsial.
      //--- Jangan retry mode filling setelah sebagian volume sudah terisi.
      if(ok && rs.retcode != TRADE_RETCODE_DONE &&
         rs.retcode != TRADE_RETCODE_PLACED &&
         rs.retcode != TRADE_RETCODE_DONE_PARTIAL)
         ok = false;
      if(ok && rs.retcode == TRADE_RETCODE_DONE_PARTIAL)
         Print("V72_PARTIAL_FILL ", baseOrder, " deal=", (string)rs.deal,
               " filledVolume=", DoubleToString(rs.volume, 2),
               " requestedVolume=", DoubleToString(lot, 2));
      if(!ok && rs.retcode != TRADE_RETCODE_INVALID_FILL)
         break; // gagal selain filling - mode lain tidak akan membantu
      if(!ok && fc2 < 2)
         Print("FILLING_COBA_", baseOrder, ": mode ",
               FillingNama(fillAlt[fc2]), " ditolak retcode=",
               IntegerToString((int)rs.retcode), " - coba ",
               FillingNama(fillAlt[fc2 + 1]), " (70.16)");
     }
   if(ok && rq.type_filling != fillAlt[0])
      Print("FILLING_10030_RESOLVED_", baseOrder, ": order sukses dgn mode ",
            FillingNama(rq.type_filling), " (fallback 70.16)");
   long delaySum = 0;
   for(int di = 0; di < g_delayN; di++)
     delaySum += g_delayBuf[di];
   g_delayMsAvg = int(delaySum / g_delayN);
   if(ok && (rs.retcode == TRADE_RETCODE_DONE || rs.retcode == TRADE_RETCODE_PLACED ||
             rs.retcode == TRADE_RETCODE_DONE_PARTIAL))
     {
      g_lastOrderTicket = rs.order; // V73: ticket ORDER (bukan position ID)
      Print("STBAYU01 ORDER OK ", (isBuy ? "BUY" : "SELL"), " lot=", DoubleToString(lot, 2),
            " entry~", DoubleToString(rq.price, 5), " SL=", DoubleToString(sl, 5),
            " TP=", DoubleToString(rq.tp, 1), " magic=", g_cfg.magic);
      //--- STEP 21.0: catat data jurnal posisi ini (risiko USD saat
      //--- entry + label berita saat entry) utk dipakai saat close
      //--- V72: tracking posisi dilakukan dari OnTradeTransaction
      //--- memakai DEAL_POSITION_ID yang otoritatif; rs.order adalah
      //--- order ticket dan tidak boleh diperlakukan sebagai position ID.
      //--- STEP 70.10: slippage eksekusi NYATA (bukan ditebak):
      //--- selisih harga minta vs harga deal (rs.price) dalam pips
      double slipAbs = (rs.price > 0.0)
                       ? MathAbs(rs.price - rq.price) : 0.0;
      double pipOrd = GetPipSize(symOrder);
      if(pipOrd > 0.0)
         BiayaSetSlippage(baseOrder, slipAbs / pipOrd);
      //--- STEP 70.15: log eksekusi (fakta) + deteksi pola
      double sprFillP = 0.0;
      if(pipOrd15 > 0.0)
        {
         double askF = SymbolInfoDouble(symOrder, SYMBOL_ASK);
         double bidF = SymbolInfoDouble(symOrder, SYMBOL_BID);
         sprFillP = (askF - bidF) / pipOrd15;
        }
      double slipPips15 = (pipOrd > 0.0) ? slipAbs / pipOrd : 0.0;
      FaktaCatat(symOrder, baseOrder, (isBuy ? "BUY" : "SELL"),
                 rq.price, rs.price, sprMintaP, sprFillP,
                 delayMs, rs.retcode, "", "ENTRY");
      string polaEx = FaktaPolaCek(baseOrder, slipPips15, sprMintaP,
                                   SpreadRata20BarPips(symOrder, pipOrd15),
                                   rs.retcode);
      if(StringLen(polaEx) > 0)
         Print(polaEx);
      if(StringLen(polaEx) > 0)
         FaktaPolaCatat(baseOrder, polaEx);
     }
   else
     {
      Print("STBAYU01 ORDER GAGAL retcode=", rs.retcode,
            " lot=", DoubleToString(lot, 2),
            " filling=", FillingNama(rq.type_filling));
      //--- STEP 70.15: fakta order gagal + pola retcode sama
      FaktaCatat(symOrder, baseOrder, (isBuy ? "BUY" : "SELL"),
                 rq.price, 0.0, sprMintaP, 0.0, delayMs, rs.retcode,
                 "ORDER GAGAL filling=" + FillingNama(rq.type_filling),
                 "GAGAL");
      string polaGagal = FaktaPolaCek(baseOrder, 0.0, 0.0, 0.0, rs.retcode);
      if(StringLen(polaGagal) > 0)
         Print(polaGagal);
      if(StringLen(polaGagal) > 0)
         FaktaPolaCatat(baseOrder, polaGagal);
     }
   return ok;
  }

#endif // SENDORDER_MQH_710
