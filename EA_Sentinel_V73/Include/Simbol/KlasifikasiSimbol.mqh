//+------------------------------------------------------------------+
//| Simbol/KlasifikasiSimbol.mqh — STEP 71.2 (1 FILE 1 FUNGSI)       |
//| SATU-SATUNYA klasifikasi kelas simbol (audit 71.1 peta atomik).  |
//| Klasifikasi dari DATA BROKER (SYMBOL_PATH + SECTOR_NAME +        |
//| INDUSTRY_NAME + DESCRIPTION + CURRENCY_BASE/PROFIT) — BUKAN      |
//| daftar pair manual. Aturan nama = CADANGAN TERAKHIR saja.        |
//| Fungsi dipindah VERBATIM dari StrategyConfig.mqh (70.19) tanpa   |
//| ubah perilaku; define KELAS_* ikut pindah ke sini (define kelas  |
//| adalah bagian klasifikasi). Bitmask kelas: bit 1..64 =            |
//| Forex/Metal/Crypto/Stock/Energi/Indeks/Lainnya.                  |
//+------------------------------------------------------------------+
#ifndef SIMBOL_KLASIFIKASI_MQH
#define SIMBOL_KLASIFIKASI_MQH

#define KELAS_FOREX   1
#define KELAS_METAL   2
#define KELAS_CRYPTO  4
#define KELAS_STOCK   8
#define KELAS_ENERGI  16 // STEP 70.16: minyak (OIL_NEXT, USOIL, UKOIL)
#define KELAS_INDEKS  32 // STEP 70.19: indeks (US30, US100, US500, DE40, JP225)
#define KELAS_LAINNYA 64 // STEP 70.19: simbol broker di luar 6 kelas - jangan buang

//+------------------------------------------------------------------+
//| Lapisan 1: data broker — kaya gabungan path/sector/industry +    |
//| deskripsi + currency base/profit. STEP 70.19 klasifikasi         |
//| UNIVERSAL: ganti broker (Monex/XM/lain) = baca data broker baru, |
//| tanpa perbaikan code. Return 0 = data broker tidak mengenali,    |
//| lanjut cadangan nama.                                            |
//+------------------------------------------------------------------+
int KelasDariBrokerData(const string base, const string symbol)
  {
   string pathX = SymbolInfoString(symbol, SYMBOL_PATH);
   string sekX = SymbolInfoString(symbol, SYMBOL_SECTOR_NAME);
   string indX = SymbolInfoString(symbol, SYMBOL_INDUSTRY_NAME);
   string desX = SymbolInfoString(symbol, SYMBOL_DESCRIPTION);
   StringToLower(pathX);
   StringToLower(sekX);
   StringToLower(indX);
   StringToLower(desX);
   string kaya = pathX + " " + sekX + " " + indX;
   //--- urutan kata kunci: paling spesifik dulu; saham sebelum
   //--- energi supaya "CenovusEnergy" (path Stocks) tetap STOCK
   //--- (poin 7), bukan salah masuk ENERGI.
   if(StringFind(kaya, "stock") >= 0 || StringFind(kaya, "shares") >= 0 ||
      StringFind(kaya, "equit") >= 0 || StringFind(kaya, "saham") >= 0)
      return KELAS_STOCK;
   if(StringFind(kaya, "crypto") >= 0 || StringFind(kaya, "kripto") >= 0)
      return KELAS_CRYPTO;
   if(StringFind(kaya, "indic") >= 0 || StringFind(kaya, "indeks") >= 0 ||
      StringFind(desX, "index") >= 0)
      return KELAS_INDEKS;
   if(StringFind(kaya, "metal") >= 0)
      return KELAS_METAL;
   //--- 70.21: broker macam Exness taruh metal di path "Raw/Forex/"
   //--- TANPA kata metal; deskripsi ASLI broker menyebut Gold/Silver
   //--- (dinamis dari data broker, bukan daftar pair tulis tangan)
   if(StringFind(base, "XAU") == 0 || StringFind(base, "XAG") == 0 ||
      StringFind(desX, "gold") == 0 || StringFind(desX, "silver") == 0 ||
      StringFind(desX, "platinum") >= 0 ||
      StringFind(desX, "palladium") >= 0 ||
      StringFind(desX, "copper") >= 0 || StringFind(desX, "tembaga") >= 0)
      return KELAS_METAL;
   if(StringFind(kaya, "energ") >= 0)
      return KELAS_ENERGI;
   if(StringFind(kaya, "forex") >= 0 || StringFind(kaya, " fx ") >= 0)
      return KELAS_FOREX;
   //--- forex dari data broker: nama pair = currency base + profit
   //--- simbol itu (contoh USDCNH = USD+CNH, USDTRY# = USD+TRY)
   if(SymbolInfoString(symbol, SYMBOL_CURRENCY_BASE) ==
      StringSubstr(base, 0, 3) &&
      SymbolInfoString(symbol, SYMBOL_CURRENCY_PROFIT) ==
      StringSubstr(base, 3))
      return KELAS_FOREX;
   return 0; // data broker tidak mengenali - lanjut cadangan nama
  }

//+------------------------------------------------------------------+
//| Lapisan 1b: mata uang utk kelas FOREX (rumus 70.14 poin 2)       |
//+------------------------------------------------------------------+
bool KursKenal(const string c)
  {
   return c == "USD" || c == "EUR" || c == "GBP" || c == "JPY" ||
          c == "AUD" || c == "NZD" || c == "CHF" || c == "CAD";
  }

//--- prefix crypto umum broker (BTCUSD, ETHUSD, dan kawan-kawan)
bool CryptoKenal(const string pre)
  {
   return pre == "BTC" || pre == "ETH" || pre == "XRP" || pre == "LTC" ||
          pre == "BCH" || pre == "ADA" || pre == "SOL" || pre == "DOT" ||
          pre == "DOGE" || pre == "LINK" || pre == "BNB" || pre == "TRX" ||
          pre == "XLM" || pre == "NEO" || pre == "AVAX" || pre == "ETC" ||
          pre == "ATOM" || pre == "FIL" || pre == "UNI" || pre == "DASH" ||
          pre == "ZEC" || pre == "MATIC" || pre == "HBAR" || pre == "ALGO" ||
          pre == "EOS" || pre == "BSV" || pre == "XTZ" || pre == "SHIB" ||
          pre == "PEPE" || pre == "ICP" || pre == "FTM" || pre == "APT" ||
          pre == "ARB" || pre == "SUI" || pre == "TON" || pre == "NEAR" ||
          pre == "AAVE" || pre == "INJ" || pre == "RUNE";
  }

//+------------------------------------------------------------------+
//| Lapisan 2: cadangan terakhir — aturan NAMA (poin 1, dipakai      |
//| bila data broker tidak mengenali). 0 = tidak ketemu di sini.     |
//+------------------------------------------------------------------+
int KelasDariNama(const string base)
  {
   int len = StringLen(base);
   if(len < 3)
      return 0;
   string p3 = StringSubstr(base, 0, 3);
   if(p3 == "XAU" || p3 == "XAG" || p3 == "XPT" || p3 == "XPD")
      return KELAS_METAL;
   if(StringFind(base, "OIL") >= 0 || StringFind(base, "NGAS") >= 0 ||
      base == "WTI" || base == "BRENT" || base == "CLS10" ||
      StringFind(base, "CLS") == 0 || base == "NG")
      return KELAS_ENERGI;
   if(len >= 6 && StringSubstr(base, len - 3) == "USD")
     {
      if(CryptoKenal(StringSubstr(base, 0, len - 3)))
         return KELAS_CRYPTO;
     }
   if(len == 6 &&
      KursKenal(StringSubstr(base, 0, 3)) &&
      KursKenal(StringSubstr(base, 3)))
      return KELAS_FOREX; // dua-duanya mata uang (poin 3, incl USDEUR)
   return 0;
  }

#endif // SIMBOL_KLASIFIKASI_MQH
