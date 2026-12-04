//+------------------------------------------------------------------+
//| Biaya/BiayaAggregator.mqh — STEP 71.3 (1 FILE 1 FUNGSI)          |
//| SATU-SATUNYA AGREGATOR BIAYA = CalcTotalBiayaPips (70.3, satu    |
//| pintu, dipertahankan VERBATIM). Rumus biaya HANYA di file ini:   |
//|   biaya = spreadRata20 + komisiPips - jumlahMalam * swapArah      |
//|   (+ 2x biaya swap bila menginap melewati tengah malam RABU =     |
//|    TRIPLE SWAP; intraday jumlahMalam=0 = NOL swap, bukan 2x)      |
//| TANDA satu pintu: hasil positif = kita bayar, negatif = kita      |
//| dibayar. Konversi tanda CASH->BIAYA hanya di sini.                |
//| Bukan bagian file ini: baca spread (BiayaSpread), komisi          |
//| (BiayaKomisi), konversi swap (BiayaSwap), lot, skor.              |
//| Juga: slippage eksekusi nyata per pair (dicatat EA dari           |
//| OrderSend, bukan tebakan) + PAKET JSON per pair utk heartbeat     |
//| (NEXT TIDAK menghitung ulang — tampil apa adanya; komponen        |
//| Biaya Entry dan Biaya Menginap DIPISAH).                          |
//+------------------------------------------------------------------+
#ifndef BIAYA_AGGREGATOR_MQH
#define BIAYA_AGGREGATOR_MQH

#include <SymbolResolver.mqh> // ResolveSymbol + GetSymbolSpecs + GetPipSize
#include <Strategies/StrategyConfig.mqh> // TradeModePair (data broker)
#include <Biaya/BiayaSpread.mqh>
#include <Biaya/BiayaKomisi.mqh>
#include <Biaya/BiayaSwap.mqh>

//--- STEP 70.10: slippage eksekusi NYATA per pair (selisih harga
//--- minta vs harga dapat saat OrderSend; dicatat EA, bukan
//--- ditebak). Belum pernah order pair itu = 0 + "belum ada data".
string g_biayaSlipSym[BIAYA_PAIR_MAKS];
double g_biayaSlipPips[BIAYA_PAIR_MAKS];
bool g_biayaSlipAda[BIAYA_PAIR_MAKS];

void BiayaSetSlippage(string base, double pips)
  {
   for(int i = 0; i < BIAYA_PAIR_MAKS; i++)
      if(g_biayaSlipSym[i] == base)
        {
         g_biayaSlipPips[i] = pips;
         g_biayaSlipAda[i] = true;
         return;
        }
   for(int k = 0; k < BIAYA_PAIR_MAKS; k++)
      if(StringLen(g_biayaSlipSym[k]) == 0)
        {
         g_biayaSlipSym[k] = base;
         g_biayaSlipPips[k] = pips;
         g_biayaSlipAda[k] = true;
         return;
        }
   g_biayaSlipPips[0] = pips; // rotasi slot 0 bila penuh
   g_biayaSlipAda[0] = true;
  }

double BiayaSlippagePips(string base, string &ket)
  {
   for(int i = 0; i < BIAYA_PAIR_MAKS; i++)
      if(g_biayaSlipSym[i] == base)
        {
         if(!g_biayaSlipAda[i])
           {
            ket = "belum ada data order";
            return 0.0;
           }
         ket = "dari OrderSend terakhir";
         return g_biayaSlipPips[i];
        }
   ket = "belum ada data order";
   return 0.0;
  }

//--- 1. CalcTotalBiayaPips - STEP 70.3: BIAYA ASLI BROKER, bukan
//--- biaya tetap 3 pips.
//--- Simbol = _Symbol (pair chart / pair yang di-test). Bila broker
//--- tidak menyediakan komisi/swap, nilainya 0 - bukan 3 pips tetap.
//--- STEP 70.23A audit Bug 3: ARAH posisi ikut dipakai.
//--- arah: 0 = sisi termahal (belum tahu arah: audit/cekKelas/plan),
//--- +1 = BUY (pakai swapLongPips), -1 = SELL (pakai swapShortPips).
//--- Swap BERTANDA: positif = kita dibayar (mengurangi total).
double CalcTotalBiayaPips(int arah, int jumlahMalam, bool isRabu, string base = "")
  {
   string symbol = (base == "") ? _Symbol : ResolveSymbol(base);
   double swapArah = BiayaSwapPips(symbol); // arah 0 = termahal bertanda
   if(arah > 0)
      swapArah = g_biayaSwapLongPips;
   else if(arah < 0)
      swapArah = g_biayaSwapShortPips;
   //--- TANDA BIAYA (audit Kode 5): total dlm satuan BIAYA
   //--- (positif = kita bayar). swapCash/komisiCash negatif = bayar ->
   //--- biaya = -(cash): komisi -7 USD/lot = +biaya, swap profit
   //--- positif = -biaya (mengurangi). Konversi di sini, bukan di
   //--- pemanggil, supaya konvensi satu pintu.
   double komisiPipsCash = BiayaKomisiPips(symbol);
   double biaya = BiayaSpreadRata20Pips(symbol) - komisiPipsCash -
                  jumlahMalam * swapArah;
   //--- Bug 5B (audit): triple swap Rabu hanya kalau posisi MENGINAP
   //--- melewati tengah malam Rabu. jumlahMalam=0 (intraday, tutup
   //--- hari sama) = 0 swap, bukan 2x swap.
   if(isRabu && jumlahMalam > 0)
      biaya += 2.0 * (-swapArah);
   //--- log breakdown (throttle per MENIT: 7 pair cekKelas dipanggil
   //--- tiap heartbeat 2 detik — tanpa throttle log banjir & EA terasa
   //--- lambat; static lastPrinted per pair tidak bisa karena satu
   //--- static dipakai semua pair, selalu beda)
   static string lastJamMenit = "";
   string jamSekarang = TimeToString(TimeCurrent(), TIME_MINUTES);
   if(jamSekarang != lastJamMenit)
     {
      //--- STEP 70.23A: pips per sisi (0 swap = 0 pips), bukan satu
      //--- angka gabungan — audit tanda A terlihat langsung di log
      Print("BIAYA_ASLI ", (base == "" ? _Symbol : base), ": spreadRata=", DoubleToString(g_biayaSpreadRata, 2),
            " komisiPerLot=", DoubleToString(g_biayaKomisiPerLot, 2),
            " (", DoubleToString(g_biayaKomisiPips, 2), " pips)",
            " swapLong=", DoubleToString(g_biayaSwapLong, 2),
            " (", DoubleToString(g_biayaSwapLongPips, 2), " pips)",
            " swapShort=", DoubleToString(g_biayaSwapShort, 2),
            " (", DoubleToString(g_biayaSwapShortPips, 2), " pips)",
            " malam=", jumlahMalam, " rabu=", (isRabu ? "ya" : "tidak"),
            " totalBiayaPips=", DoubleToString(biaya, 2),
            " (biaya: positif=kita bayar, negatif=kita dibayar)");
      lastJamMenit = jamSekarang;
     }
   return biaya;
  }

//--- STEP 70.10 - PAKET BIAYA LENGKAP PER PAIR (untuk heartbeat NEXT).
//--- NEXT tidak menghitung ulang - NEXT hanya menampilkan paket ini
//--- apa adanya. Per pair: spread rata-20 (pips), komisi per lot (USD
//--- + pips + STATUS JUJUR), swap Long/Short (USD/lot + pips PER
//--- SISI, Long dan Short tidak tertukar), BIAYA ENTRY (spread+komisi)
//--- dipisah BIAYA MENGINAP 1 malam (pips), Biaya Rabu = swap asli x3
//--- (BUKAN 3 pips tetap), Total Biaya Asli (pips + USD, 1 malam +
//--- Rabu aktual), jumlah malam, flag Rabu dari HARI waktu server
//--- broker (70.4, bukan TimeLocal), jam data diambil. Komisi 0 =
//--- broker tidak menyediakan (bukan 3 pips).
string BiayaPaketPairJson(string base)
  {
   string symbol = ResolveSymbol(base);
   if(symbol == "")
      return "";
   double pipSize = GetPipSize(symbol);
   if(pipSize <= 0.0)
      return "";
   SymbolSpecs specs = GetSymbolSpecs(symbol);
   double pipValue = (specs.TickSize > 0.0)
                     ? specs.TickValue * (pipSize / specs.TickSize) : 0.0;

   //--- Rabu triple dari HARI waktu server broker (70.4 - bukan TimeLocal)
   MqlDateTime dtP;
   TimeToStruct(TimeCurrent(), dtP);
   bool isRabu = (dtP.day_of_week == 3);
   //--- STEP 70.10: SATU-SATUNYA hitung biaya = CalcTotalBiayaPips
   //--- (fungsi 70.3); komponen dibaca dari variabel yang di-set
   //--- fungsi-fungsi biaya saat CalcTotalBiayaPips jalan.
   int malam = 1; // malam ini (rencana menginap 1 malam)
   double totalPips = CalcTotalBiayaPips(0, malam, isRabu, base); // termahal
   double spreadPips = g_biayaSpreadRata;
   double komisiUsd = g_biayaKomisiPerLot; // 0 + status = jujur, bukan 0 karangan
   double komisiPips = g_biayaKomisiPips;
   int komisiSumber = g_komisiSumberTerakhir;
   //--- STEP 71.3: swap per sisi ke USD per 1.0 lot (mode-aware) —
   //--- Long & Short dipanggil terpisah, tidak tertukar.
   double swapUsdLong = 0.0, swapUsdShort = 0.0;
   string ketLong = "", ketShort = "";
   BiayaSwapBacaUsdSisi(symbol, swapUsdLong, swapUsdShort, ketLong, ketShort);
   double swapLongUsd = g_biayaSwapLong;
   double swapShortUsd = g_biayaSwapShort;
   //--- TANDA BIAYA (audit): swapLong/ShortPips & komisiPips = CASH
   //--- (jujur: negatif = kita bayar); menginapPips & totalPips =
   //--- BIAYA (positif = bayar) dari CalcTotalBiayaPips satu pintu
   double menginapPips = -g_biayaSwapPips; // sisi termahal, biaya
   //--- STEP 70.23A: pips per sisi dari konversi mode-aware (bukan
   //--- uang dibagi pipValueFOREX — akar bug AUS200)
   double swapLongPips = g_biayaSwapLongPips;
   double swapShortPips = g_biayaSwapShortPips;
   double rabuPips = menginapPips * 3.0; // Biaya Rabu = swap asli x 3
   //--- STEP 71.3: BIAYA ENTRY dipisah BIAYA MENGINAP (eksplisit)
   double entryPips = spreadPips - komisiPips; // komisi cash negatif = biaya
   double totalUsd = (pipValue > 0.0) ? totalPips * pipValue : 0.0;

   string slipKet = "";
   double slipPips = BiayaSlippagePips(base, slipKet);
   string jam = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS);
   string j = "{";
   j += "\"p\":\"" + base + "\"";
   j += ",\"spreadPips\":" + DoubleToString(spreadPips, 2);
   j += ",\"komisiUsd\":" + DoubleToString(komisiUsd, 2);
   j += ",\"komisiPips\":" + DoubleToString(komisiPips, 2);
   //--- STEP 70.23A audit: sumber komisi (0 = belum ada deal ->
   //--- "Menunggu data komisi", 1 = Gratis TERBUKTI dari deal,
   //--- 2 = ada komisi) — NEXT wajib pakai ini, bukan tebak dari 0
   j += ",\"komisiSumber\":" + IntegerToString(komisiSumber);
   j += ",\"komisiStatus\":\"" + KomisiStatusNama(komisiSumber) + "\"";
   j += ",\"swapLongUsd\":" + DoubleToString(swapLongUsd, 2);
   j += ",\"swapLongPips\":" + DoubleToString(swapLongPips, 2);
   j += ",\"swapShortUsd\":" + DoubleToString(swapShortUsd, 2);
   j += ",\"swapShortPips\":" + DoubleToString(swapShortPips, 2);
   //--- STEP 71.3: USD per 1.0 lot per sisi (mode-aware, Long != Short)
   j += ",\"swapLongUsdLot\":" + DoubleToString(swapUsdLong, 2);
   j += ",\"swapShortUsdLot\":" + DoubleToString(swapUsdShort, 2);
   //--- STEP 71.3: BIAYA ENTRY vs BIAYA MENGINAP DIPISAH
   j += ",\"entryPips\":" + DoubleToString(entryPips, 2);
   j += ",\"menginapPips\":" + DoubleToString(menginapPips, 2);
   j += ",\"rabuPips\":" + DoubleToString(rabuPips, 2);
   j += ",\"totalPips\":" + DoubleToString(totalPips, 2);
   j += ",\"totalUsd\":" + DoubleToString(totalUsd, 2);
   j += ",\"malam\":" + IntegerToString(malam);
   j += ",\"rabu\":" + (isRabu ? "true" : "false");
   j += ",\"jam\":\"" + jam + "\"";
   j += ",\"slippagePips\":" + DoubleToString(slipPips, 2);
   j += ",\"slippageKet\":\"" + slipKet + "\"";
   //--- STEP 70.24: trade mode dari data broker (4=FULL, 3=CLOSEONLY,
   //--- 0=DISABLED) - NEXT tampilkan status jujur, jangan sembunyikan
   j += ",\"tradeMode\":" + IntegerToString(TradeModePair(symbol));
   j += "}";
   return j;
  }

#endif // BIAYA_AGGREGATOR_MQH
