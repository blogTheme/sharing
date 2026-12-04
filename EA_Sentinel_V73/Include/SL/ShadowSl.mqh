//+------------------------------------------------------------------+
//| SL/ShadowSl.mqh - STEP 71.9 (1 FILE = 1 FUNGSI)                  |
//| SATU-SATUNYA SL BAYANGAN: state per ticket + sinkron + kirim SL   |
//| ke broker - dipindah VERBATIM dari EA (70.7B). Evaluasi HANYA     |
//| per TUTUP BAR (ShadowBarTutupSiap): bar belum tutup = tanpa       |
//| aksi (anti salah stop). TIDAK mengeksekusi SL ratchet real-time   |
//| (satu-satunya pengecualian tunggu-bar: spike searah 70.13, di     |
//| EA, lewat jalur ShadowKirimSL yang sama).                         |
//+------------------------------------------------------------------+
#ifndef SHADOWSL_MQH_719
#define SHADOWSL_MQH_719

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>

//| STEP 70.7B - SL BAYANGAN (ANTI SALAH STOP), AI kerjakan lewat     |
//| code: SL TIDAK dipindah per tick lagi. Urutan:                    |
//| 1. SL keras slPips (60) tetap di broker dari entry (CalcInitialSL |
//|    di jalur entry - tidak diubah).                                |
//| 2. TAHAP KUNCI MODAL: setelah untung >= kunciBreakevenPips (zona  |
//|    15-20, config) dan bar TUTUP di atas harga buka (BUY; SELL     |
//|    kebalikan), SL dikirim ke breakeven + Biaya Asli (spread rata  |
//|    20 + komisi broker; STEP 70.3) - BUKAN ke harga sekarang.      |
//| 3. TAHAP TRAILING: setelah kunci modal, kandidat SL berikutnya    |
//|    dihitung dari Step 51 + Buffer 3 (UpdateStepTrailing rumus     |
//|    TIDAK diubah) - disimpan sbg SL BAYANGAN, baru dikirim ke      |
//|    broker SETELAH 1 bar TUTUP di atas level itu. Harga cuma       |
//|    sentuh lalu balik sebelum tutup bar = bayangan batal, SL       |
//|    asli tidak berubah (anti salah stop).                          |
//| 4. Keputusan pakai harga TUTUP BAR, bukan tick; spread melebar    |
//|    tidak jadi alasan pindah. SL asli hanya NAIK ke arah profit,   |
//|    tidak pernah turun.                                            |
//| State per ticket (tidak persist antar restart - dibangun ulang:   |
//| SL asli yang sudah >= breakeven+biaya dianggap kunci modal selesai).
struct ShadowSLState
  {
   ulong ticket;
   bool breakevenDone;
   //--- STEP 70.12: kunci modal bertahap + trailing tangga
   int beStage; // 0=belum, 1=tahap1 (0.5x biaya), 2=tahap2 (biaya penuh)
   bool tangga1Done; // tangga pertama 25 pips sudah terkirim
   double shadowSL;
   datetime barSelesai;
  };
ShadowSLState g_shadowSL[32];
int g_shadowSLn = 0;

int ShadowCari(ulong ticket)
  {
   for(int i = 0; i < g_shadowSLn; i++)
      if(g_shadowSL[i].ticket == ticket)
         return i;
   return -1;
  }

//--- sinkron array dgn posisi live: TAMBAH posisi baru (belumlah
//--- tercatat) dan BUANG yang sudah tutup / bukan Magic config
void ShadowSinkron()
  {
   //--- buang yang sudah tutup / bukan Magic
   for(int k = g_shadowSLn - 1; k >= 0; k--)
      if(!PositionSelectByTicket(g_shadowSL[k].ticket) ||
         PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
        {
         for(int m = k; m < g_shadowSLn - 1; m++)
            g_shadowSL[m] = g_shadowSL[m + 1];
         g_shadowSLn--;
        }
   //--- tambah posisi Magic yang belum tercatat (entry baru)
   for(int i = PositionsTotal() - 1; i >= 0 && g_shadowSLn < 32; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != g_cfg.magic)
         continue;
      if(ShadowCari(ticket) < 0)
        {
         g_shadowSL[g_shadowSLn].ticket = ticket;
         g_shadowSL[g_shadowSLn].breakevenDone = false;
         g_shadowSL[g_shadowSLn].beStage = 0;
         g_shadowSL[g_shadowSLn].tangga1Done = false;
         g_shadowSL[g_shadowSLn].shadowSL = 0.0;
         g_shadowSL[g_shadowSLn].barSelesai = 0;
         g_shadowSLn++;
        }
     }
  }

//--- kirim SL baru ke broker (hanya dari jalur konfirmasi tutup bar)
bool ShadowKirimSL(ulong ticket, string sym, double slBaru)
  {
   if(!PositionSelectByTicket(ticket))
      return false;
   MqlTradeRequest rq;
   MqlTradeResult rs;
   ZeroMemory(rq);
   ZeroMemory(rs);
   rq.action = TRADE_ACTION_SLTP;
   rq.position = ticket;
   rq.symbol = sym;
   rq.sl = slBaru;
   rq.tp = PositionGetDouble(POSITION_TP);
   if(!OrderSend(rq, rs))
     {
      Print("SL BAYANGAN GAGAL kirim #", ticket, " retcode=", rs.retcode);
      //--- STEP 70.15: fakta order SL gagal (retcode ke logEksekusi)
      FaktaCatat(sym, BaseDariSimbol(sym), "", 0.0, 0.0, 0.0, 0.0, 0,
                 rs.retcode, "SL BAYANGAN GAGAL", "SLTP_GAGAL");
      return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Gerbang TUTUP BAR (71.9): return true SEKALI per bar baru yang    |
//| sudah tutup - evaluasi bayangan hanya boleh lewat gerbang ini.    |
//+------------------------------------------------------------------+
bool ShadowBarTutupSiap(const int si, const string sym)
  {
   datetime bt0 = iTime(sym, PERIOD_CURRENT, 0);
   if(bt0 == 0)
      return false;
   if(g_shadowSL[si].barSelesai == 0)
     {
      g_shadowSL[si].barSelesai = bt0; // bar pertama = hanya catat
      return false;
     }
   if(bt0 == g_shadowSL[si].barSelesai)
      return false; // bar belum tutup - tanpa aksi (anti salah stop)
   g_shadowSL[si].barSelesai = bt0;
   return true;
  }

#endif // SHADOWSL_MQH_719
