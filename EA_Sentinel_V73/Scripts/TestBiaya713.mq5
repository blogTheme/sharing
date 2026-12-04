//+------------------------------------------------------------------+
//| TestBiaya713.mq5 — STEP 71.3 (PROTOKOL VERIFIKASI BIAYA)         |
//| Urutan WAJIB: TAMPILKAN DULU akun — Broker, Nomor Akun, Tipe,    |
//| Mata Uang, Balance, Leverage aktual (reuse AkunDeteksi 71.2).    |
//| Lalu uji BIAYA_ASLI di 3 pair dari 3 KELAS BERBEDA (dipilih dari  |
//| DATA broker — kelas pertama yang tradeable FULL):                 |
//|  - spread rata-20 aktual (satu pintu BiayaSpreadRata20Pips)      |
//|  - komisi deal history + STATUS JUJUR (Menunggu/Gratis/Ada)      |
//|  - swap Long & Short terpisah: pips + USD per 1.0 lot (mode-aware)|
//|  - total BIAYA_ASLI = CalcTotalBiayaPips satu pintu (pips + USD) |
//|  - raw broker values dicetak utk dibandingkan manual             |
//| Triple swap hanya di total dgn menginap>0 & hari Rabu (aggregator|
//| memisahkan; entry intraday = nol swap).                           |
//| Output: Print log + file Common\Files\STBAYU01_TEST_713.txt.      |
//| Tanpa Sleep, tanpa order.                                         |
//+------------------------------------------------------------------+
#property strict
#property script_show_inputs

#include <Simbol/NormalisasiSimbol.mqh>
#include <Simbol/KlasifikasiSimbol.mqh>
#include <Simbol/AkunDeteksi.mqh>
//--- jembatan: SymbolHelper (dep CurrencyConverter via BiayaSwap) memanggil
//--- AutoFixSymbol yang di EA arahkan ke resolver 67.2 — di skrip uji
//--- definisikan sebelum BiayaAggregator (identik dgn jembatan EA).
#include <SymbolResolver.mqh>
string AutoFixSymbol(const string base) { return ResolveSymbol(base); }
#include <Biaya/BiayaAggregator.mqh> // SATU PINTU biaya (include 3 file)

//--- pilih 1 simbol tradeable FULL per kelas (dari data broker)
string SimbolKelasPertama(const int kelasTarget)
  {
   int total = SymbolsTotal(false);
   for(int i = 0; i < total; i++)
     {
      string s = SymbolName(i, false);
      string base = SimbolBersih(s);
      if(StringLen(base) < 2)
         continue;
      long tm = SymbolInfoInteger(s, SYMBOL_TRADE_MODE);
      if(tm != SYMBOL_TRADE_MODE_FULL)
         continue; // hanya FULL (tradeable)
      int kelas = KelasDariBrokerData(base, s);
      if(kelas == 0)
         kelas = KelasDariNama(base);
      if(kelas == kelasTarget)
         return s;
     }
   return "";
  }

void BarisBiaya(const string label, const string symbol, const string base)
  {
   Print("=== ", label, " (", base, " = ", symbol, ") ===");
   //--- raw broker (utk dibandingkan manual):
   SymbolSpecs sp = GetSymbolSpecs(symbol);
   double pipValue = (sp.TickSize > 0.0)
                     ? sp.TickValue * (GetPipSize(symbol) / sp.TickSize) : 0.0;
   long mode = SymbolInfoInteger(symbol, SYMBOL_SWAP_MODE);
   string modeNama = (mode == SYMBOL_SWAP_MODE_DISABLED) ? "DISABLED" :
                     (mode == SYMBOL_SWAP_MODE_POINTS) ? "POINTS" :
                     (mode == SYMBOL_SWAP_MODE_CURRENCY_SYMBOL) ? "CURRENCY_SYMBOL" :
                     (mode == SYMBOL_SWAP_MODE_CURRENCY_MARGIN) ? "CURRENCY_MARGIN" :
                     (mode == SYMBOL_SWAP_MODE_CURRENCY_DEPOSIT) ? "CURRENCY_DEPOSIT" :
                     (mode == SYMBOL_SWAP_MODE_INTEREST_CURRENT) ? "INTEREST" :
                     (mode == SYMBOL_SWAP_MODE_INTEREST_OPEN) ? "INTEREST_OPEN" :
                     "?";
   Print("RAW: digits=", sp.Digits, " point=", DoubleToString(sp.Point, 8),
         " tickValue=", DoubleToString(sp.TickValue, 6),
         " tickSize=", DoubleToString(sp.TickSize, 8),
         " contract=", DoubleToString(sp.Contract, 2),
         " pipSize=", DoubleToString(GetPipSize(symbol), 8),
         " pipValuePips=", DoubleToString(pipValue, 4),
         " swapMode=", modeNama, " (", mode, ")");
   Print("RAW: swapLong=", DoubleToString(SymbolInfoDouble(symbol, SYMBOL_SWAP_LONG), 2),
         " swapShort=", DoubleToString(SymbolInfoDouble(symbol, SYMBOL_SWAP_SHORT), 2));

   //--- spread: sampel pertama + baca rata (jujur: 1 sampel = quote saat
   //--- ini; rata-20 penuh terbentuk oleh heartbeat EA yang jalan)
   double spSekarang = BiayaSpreadSampelPips(symbol, true);
   double spreadRata = BiayaSpreadRata20Pips(symbol);
   Print("SPREAD: sampel=", DoubleToString(spSekarang, 2),
         " rata(20 bar)=",
         (g_biayaPairN[BiayaPairSlot(symbol)] < BIAYA_SPREAD_SAMPEL
            ? DoubleToString(spreadRata, 2) + " (" + IntegerToString(g_biayaPairN[BiayaPairSlot(symbol)]) + "/20 sampel — belum penuh)"
            : DoubleToString(spreadRata, 2)));

   //--- komisi: deal history + status jujur
   double komPips = BiayaKomisiPips(symbol);
   Print("KOMISI: perLot=", DoubleToString(g_biayaKomisiPerLot, 2),
         " pips=", DoubleToString(komPips, 2),
         " status=", g_komisiSumberTerakhir, " (", KomisiStatusNama(g_komisiSumberTerakhir), ")");

   //--- swap: pips + USD per 1.0 lot PER SISI (Long != Short)
   double usdL = 0.0, usdS = 0.0;
   string ketL = "", ketS = "";
   BiayaSwapBacaUsdSisi(symbol, usdL, usdS, ketL, ketS);
   BiayaSwapPips(symbol); // isi g_biayaSwap*Pips (pips per sisi)
   Print("SWAP LONG : pips=", DoubleToString(g_biayaSwapLongPips, 2),
         " USD/lot=", DoubleToString(usdL, 2), " [", ketL, "]");
   Print("SWAP SHORT: pips=", DoubleToString(g_biayaSwapShortPips, 2),
         " USD/lot=", DoubleToString(usdS, 2), " [", ketS, "]");

   //--- total satu pintu: entry intraday (malam=0) vs menginap 1 malam
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   bool isRabu = (dt.day_of_week == 3);
   double totalIntraday = CalcTotalBiayaPips(0, 0, false, base);
   double totalMalam = CalcTotalBiayaPips(0, 1, isRabu, base);
   double usdIntraday = (pipValue > 0) ? totalIntraday * pipValue : 0.0;
   double usdMalam = (pipValue > 0) ? totalMalam * pipValue : 0.0;
   Print("TOTAL (satu pintu CalcTotalBiayaPips):");
   Print("  ENTRY (intraday, malam=0): ", DoubleToString(totalIntraday, 2),
         " pips = ", DoubleToString(usdIntraday, 2), " USD (Rabu NOL swap)");
   Print("  MENGINAP 1 malam: ", DoubleToString(totalMalam, 2),
         " pips = ", DoubleToString(usdMalam, 2), " USD",
         (isRabu ? " (HARI RABU = triple swap dihitung)" : " (bukan Rabu — triple tidak dihitung)"));
  }

void OnStart()
  {
   //--- 1) AKUN DULU (protokol)
   AkunDeteksiInfo ak;
   AkunDeteksiJalankan(ak);
   Print("AKUN: broker=", ak.broker,
         " | login=", ak.login,
         " | tipe=", ak.tipeNama, " (", ak.tipeAsal, ")",
         " | mataUang=", ak.mataUang,
         " | balance=", DoubleToString(ak.balance, 2),
         " | equity=", DoubleToString(ak.equity, 2),
         " | leverage=1:", ak.leverage,
         " | server=", ak.server);

   //--- 2) 3 pair dari 3 kelas berbeda (dari data broker)
   string symForex = SimbolKelasPertama(KELAS_FOREX);
   string symMetal = SimbolKelasPertama(KELAS_METAL);
   string symEnergi = SimbolKelasPertama(KELAS_ENERGI);
   if(symForex != "")
      BarisBiaya("KELAS FOREX", symForex, SimbolBersih(symForex));
   if(symMetal != "")
      BarisBiaya("KELAS METAL", symMetal, SimbolBersih(symMetal));
   if(symEnergi != "")
      BarisBiaya("KELAS ENERGI", symEnergi, SimbolBersih(symEnergi));

   //--- 3) file laporan kecil
   int h = FileOpen("STBAYU01_TEST_713.txt",
                    FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, "AKUN: " + ak.broker + " login=" +
                         IntegerToString(ak.login) + " tipe=" + ak.tipeNama +
                         " " + ak.mataUang + " bal=" +
                         DoubleToString(ak.balance, 2) + " lev=1:" +
                         IntegerToString(ak.leverage) + "\r\n");
      FileWriteString(h, "forex=" + symForex + " metal=" + symMetal +
                         " energi=" + symEnergi + "\r\n");
      FileClose(h);
      Print("LAPORAN_DITULIS: Common\\Files\\STBAYU01_TEST_713.txt");
     }
  }
