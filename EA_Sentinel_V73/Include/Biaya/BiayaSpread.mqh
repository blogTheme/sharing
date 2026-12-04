//+------------------------------------------------------------------+
//| Biaya/BiayaSpread.mqh — STEP 71.3 (1 FILE 1 FUNGSI)              |
//| SATU-SATUNYA pembaca SPREAD rata-rata 20 bar aktual per pair.    |
//| HANYA spread. TIDAK menghitung komisi (BiayaKomisi.mqh), TIDAK    |
//| menghitung swap (BiayaSwap.mqh), TIDAK menggabung (BiayaAgg).    |
//| Fungsi dipindah VERBATIM dari RiskManager.mqh (70.10/70.23A)     |
//| tanpa ubah rumus: sampel ASK-BID 1x/detik per pair (throttle),   |
//| buffer per pair (BIAYA_PAIR_MAKS slot, penuh -> slot -1 jujur),  |
//| sampel tidak sah (ask<bid/0) DIBUANG — akar bug US30 500.692.    |
//| Nilai rata bisa 0 = belum ada sampel (jangan karangan).          |
//+------------------------------------------------------------------+
#ifndef BIAYA_SPREAD_MQH
#define BIAYA_SPREAD_MQH

#include <SymbolResolver.mqh> // GetPipSize — dari broker, bukan tebakan

#define BIAYA_SPREAD_SAMPEL 20
#define BIAYA_PAIR_MAKS 8
//--- STEP 70.10: buffer spread PER PAIR (dulu 1 slot global - simbol
//--- baru mereset sampel). Rumus rata-20 SAMA (70.3 tidak diubah).
double g_biayaPairBuf[BIAYA_PAIR_MAKS][BIAYA_SPREAD_SAMPEL];
string g_biayaPairSym[BIAYA_PAIR_MAKS];
int g_biayaPairN[BIAYA_PAIR_MAKS];
int g_biayaPairIdx[BIAYA_PAIR_MAKS];
double g_biayaSpreadRata = 0.0; // rata simbol terakhir dipanggil (log)

//--- slot buffer per simbol (rotasi slot 0 bila penuh)
int BiayaPairSlot(string symbol)
  {
   for(int i = 0; i < BIAYA_PAIR_MAKS; i++)
      if(g_biayaPairSym[i] == symbol)
         return i;
   for(int k = 0; k < BIAYA_PAIR_MAKS; k++)
      if(StringLen(g_biayaPairSym[k]) == 0)
        {
         g_biayaPairSym[k] = symbol;
         g_biayaPairN[k] = 0;
         g_biayaPairIdx[k] = 0;
         return k;
        }
   return -1; // STEP 70.23A audit: penuh -> -1 (BUKAN 0). Dulu slot 0
              // dipaksa dipakai semua pair baru — buffer 2 pair beda
              // tercampur saat audit 1650 pair.
  }

//--- rata-rata spread 20 sampel terakhir simbol ini (pips) - PER PAIR
bool g_biayaSpreadSah = false; // STEP 70.23A: ada sampel spread sah?
datetime g_biayaSampelJam[BIAYA_PAIR_MAKS]; // audit Bug 5A: throttle sampel 1x/detik per pair

//--- STEP 70.23A audit (Bug 5A): SAMPLING dipisah dari PEMBACAAN.
//--- Sampling 1x per detik per pair (heartbeat 1-2 detik = cukup);
//--- CalcTotalBiayaPips bisa dipanggil berkali-kali 1 tick (audit,
//--- lot, entry) — yang sering itu hanya BACA rata-rata, tidak
//--- menambah sampel kembar dari tick yang sama ke buffer.
//--- SAMPEL eksplisit: tulis 1 sampel quote sekarang (throttle 1x/dtk)
double BiayaSpreadSampelPips(string symbol, bool paksa)
  {
   if(!SymbolInfoInteger(symbol, SYMBOL_SELECT))
      SymbolSelect(symbol, true); // simbol terpilih tidak dipanggil lagi
   double pipSize = GetPipSize(symbol);
   if(pipSize <= 0.0)
      return 0.0;
   int s = BiayaPairSlot(symbol);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   bool sah = (ask > 0.0 && bid > 0.0 && ask >= bid);
   g_biayaSpreadSah = sah; // debug simbol terakhir
   if(!sah)
      return (s >= 0) ? BiayaSpreadRata20Pips(symbol) : 0.0;
   double sp = (ask - bid) / pipSize;
   if(s < 0) // slot penuh: tanpa buffer, nilai = quote saat ini
     {
      g_biayaSpreadRata = sp;
      return sp;
     }
   datetime sekarang = TimeCurrent();
   if(paksa || g_biayaSampelJam[s] != sekarang)
     {
      g_biayaSampelJam[s] = sekarang;
      g_biayaPairBuf[s][g_biayaPairIdx[s]] = sp;
      g_biayaPairIdx[s] = (g_biayaPairIdx[s] + 1) % BIAYA_SPREAD_SAMPEL;
      if(g_biayaPairN[s] < BIAYA_SPREAD_SAMPEL)
         g_biayaPairN[s]++;
     }
   double sum = 0.0;
   for(int i = 0; i < g_biayaPairN[s]; i++)
      sum += g_biayaPairBuf[s][i];
   g_biayaSpreadRata = (g_biayaPairN[s] > 0) ? sum / g_biayaPairN[s] : sp;
   return g_biayaSpreadRata;
  }

//--- SAMPEL ringan utk pemanggil reguler (cekKelas/audit): throttle 1x/dtk
double BiayaSpreadSampelPips(string symbol)
  {
   return BiayaSpreadSampelPips(symbol, false);
  }

//--- BACA: rata-rata TANPA menambah sampel baru; buffer kosong & quote
//--- sah -> ambil 1 sampel pertama; quote tidak sah -> rata lama / 0
double BiayaSpreadRata20Pips(string symbol)
  {
   double pipSize = GetPipSize(symbol);
   if(pipSize <= 0.0)
      return 0.0;
   int s = BiayaPairSlot(symbol);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   bool sah = (ask > 0.0 && bid > 0.0 && ask >= bid);
   //--- tidak sah: sampel dibuang (akar bug US30 500.692 pips)
   if(!sah)
     {
      g_biayaSpreadSah = (s >= 0 && g_biayaPairN[s] > 0); // debug
      return g_biayaSpreadRata; // rata lama pair ini (slot -1 -> 0)
     }
   if(s < 0) // slot penuh: tanpa buffer, nilai = quote saat ini
     {
      g_biayaSpreadRata = (ask - bid) / pipSize;
      g_biayaSpreadSah = true;
      return g_biayaSpreadRata;
     }
   if(g_biayaPairN[s] == 0 || g_biayaSampelJam[s] != TimeCurrent())
      return BiayaSpreadSampelPips(symbol); // auto-sampel (throttle 1x/dtk)
   double sum = 0.0;
   for(int i = 0; i < g_biayaPairN[s]; i++)
      sum += g_biayaPairBuf[s][i];
   g_biayaSpreadRata = sum / g_biayaPairN[s];
   g_biayaSpreadSah = true;
   return g_biayaSpreadRata;
  }

#endif // BIAYA_SPREAD_MQH
