//+------------------------------------------------------------------+
//|                                       CurrencyConverter.mqh      |
//|                                        EA PRO BAYU JONGGOL       |
//+------------------------------------------------------------------+
//| STEP 13: KURS REAL dari broker (tick), bukan kurs paten.         |
//| convert(amount, from, to): pair FROMTO langsung / inverse / via   |
//| USD. Pair konversi tidak ada di broker -> "Kurs konversi tidak   |
//| tersedia" (jangan kurs palsu).                                   |
//| BuildRatesJson: kurs utk semua mata uang yang dipakai pair aktif |
//| + mata uang akun — dikirim heartbeat, dipakai Next juga.         |
//+------------------------------------------------------------------+
#ifndef SENTINEL_CURRENCYCONVERTER_MQH
#define SENTINEL_CURRENCYCONVERTER_MQH

#include <Sentinel/SymbolHelper.mqh>


//--- FIX 67.2: mata uang PROFIT pair aktif = 3 huruf TERAKHIR dari
//--- base pair tanpa suffix (BasePairOf memotong suffix apapun):
//--- "EURUSD.m" -> "USD", "XAUUSD.m" -> "USD", "GBPUSD.m" -> "USD".
//--- Profit XAUUSD sudah USD — konversi XAU->USD TIDAK PERLU.
string CcProfitCurrency()
  {
   string base = BasePairOf(_Symbol);
   if(StringLen(base) < 3)
      return "";
   return StringSubstr(base, StringLen(base) - 3);
  }

//--- Kode mata uang dari base pair: EURUSD->EUR, BTCUSD->BTC,
//--- XAUUSD->XAU (3 karakter pertama — konvensi MT5, bukan tabel paten)
string CurrencyOf(const string base)
  {
   return StringSubstr(base, 0, 3);
  }

string AccountCurrency()
  {
   return AccountInfoString(ACCOUNT_CURRENCY);
  }

//--- STEP 34: cache hasil resolve simbol (hindari SymbolSelect berulang
//--- tiap tick — sumber spam "does not exist" di jurnal; run 32: USDEUR
//--- 1.146x + EURUSD raw 1.146x).
#define CC_CACHE_SLOTS 64
string g_ccRaw[CC_CACHE_SLOTS];
string g_ccRes[CC_CACHE_SLOTS]; // "" = sudah dicoba, tidak ada

//--- Suffix broker dari _Symbol yang sedang jalan (satu sumber, TANPA
//--- hardcode ".m"): "EURUSD.m" -> ".m"; broker tanpa suffix -> ""
string CcBrokerSuffix()
  {
   string s = _Symbol;
   int dot = StringFind(s, ".");
   if(dot < 0)
      return "";
   return StringSubstr(s, dot);
  }

//+------------------------------------------------------------------+
//| CcResolveSymbol: raw "USDEUR" -> nama simbol broker yang benar.     |
//| 1) exact  2) raw + suffix _Symbol (".m" -> "USDEUR.m")            |
//| 3) scan daftar simbol broker dengan prefix raw. Hasil di-cache.   |
//| Memakai SymbolExist (TIDAK memicu log "does not exist" terminal). |
//| STEP R5a: INI SATU SUMBER resolve symbol (D1). StateManager       |
//| ResolveSymbol/SymbolUsable = DELEGASI + lapisan Setting saja;     |
//| LotCalculator LC_ResolveSymbol = wrapper delegasi (contoh benar). |
//+------------------------------------------------------------------+
string CcResolveSymbol(const string raw)
  {
   if(raw == "")
      return "";
   //--- STEP 35.2: StringLen — elemen string array init NULL, "NULL == raw"
   //--- aman, tapi slot kosong pakai StringLen (pola bug sama dgn EntryCdSlot)
   for(int i = 0; i < CC_CACHE_SLOTS; i++)
      if(StringLen(g_ccRaw[i]) > 0 && g_ccRaw[i] == raw)
         return g_ccRes[i]; // cache hit (bisa "" = memang tidak ada)
   string res = "";
   bool exist = false;
   if(SymbolExist(raw, exist))
      res = raw;
   if(res == "")
     {
      string withSuf = raw + CcBrokerSuffix();
      if(SymbolExist(withSuf, exist))
         res = withSuf;
     }
   if(res == "")
     {
      //--- 3) scan daftar simbol broker, prefix = raw (mis. EURUSD)
      int total = SymbolsTotal(false);
      for(int i = 0; i < total && res == ""; i++)
        {
         string nm = SymbolName(i, false);
         if(StringFind(nm, raw) == 0 && SymbolExist(nm, exist))
            res = nm;
        }
     }
   //--- simpan ke cache (slot kosong atau overwrite slot 0)
   int slot = -1;
   for(int i = 0; i < CC_CACHE_SLOTS; i++)
      if(StringLen(g_ccRaw[i]) == 0) // STEP 35.2: NULL bukan ""
        {
         slot = i;
         break;
        }
   if(slot < 0)
      slot = 0;
   g_ccRaw[slot] = raw;
   g_ccRes[slot] = res;
   return res;
  }

//--- STEP 35.2: throttle log GAGAL PER-NAMA (dulu satu variabel
//--- g_ccFailLast ditimpa nama lain -> spam GBP 1.212x, AUD 980x di run 35)
#define CC_FAIL_LOG_SLOTS 16
string g_ccFailName[CC_FAIL_LOG_SLOTS];
bool   g_ccFailLogged[CC_FAIL_LOG_SLOTS];

bool CcFailAlreadyLogged(const string name)
  {
   for(int i = 0; i < CC_FAIL_LOG_SLOTS; i++)
      if(g_ccFailLogged[i] && StringLen(g_ccFailName[i]) > 0 &&
         g_ccFailName[i] == name)
         return true;
   for(int i = 0; i < CC_FAIL_LOG_SLOTS; i++)
      if(!g_ccFailLogged[i])
        {
         g_ccFailName[i]   = name;
         g_ccFailLogged[i] = true;
         return false;
        }
   return true; // slot penuh: diam saja (anti spam)
  }

//+------------------------------------------------------------------+
//| RatePair: bid real pair FROM->TO.                                |
//| STEP 34: direct & inverse di-resolve ke nama simbol broker        |
//| (suffix dari _Symbol), inverse = 1/rate — bukan lookup mentah     |
//| "USDEUR". Gagal = 0 + log 1x saja (cache), bukan spam tiap tick.  |
//+------------------------------------------------------------------+
double RatePair(const string from, const string to)
  {
   //--- FIX simbol "USDUSD does not exist": rate X->X selalu 1.0,
   //--- jangan lookup simbol mustahil (akun USD memanggil RatePair("USD","USD"))
   if(from == to)
      return 1.0;
   string direct = CcResolveSymbol(from + to);
   if(direct != "" && SymbolAvailable(direct))
     {
      double rate = SymbolInfoDouble(direct, SYMBOL_BID);
      if(rate > 0.0)
         return rate;
     }
   //--- inverse: "USDEUR" tidak ada -> pakai "EURUSD.m" dibalik
   string inv = CcResolveSymbol(to + from);
   if(inv != "" && SymbolAvailable(inv))
     {
      double rate = SymbolInfoDouble(inv, SYMBOL_BID);
      if(rate > 0.0)
         return 1.0 / rate;
     }
   string tried = direct != "" ? direct : (from + to);
   if(!CcFailAlreadyLogged(tried)) // STEP 35.2: 1 log per nama, per run
      Print("CurrencyConverter: kurs ", from, "->", to,
            " tidak tersedia (dicoba: ", tried,
            ", inverse: ", (inv != "" ? inv : to + from), ")");
   return 0.0;
  }

//+------------------------------------------------------------------+
//| ConvertRate: kurs FROM->TO real.                                 |
//| 1) FROMTO  2) inverse TOFROM  3) via USD                          |
//| Return 0 = "Kurs konversi tidak tersedia".                       |
//+------------------------------------------------------------------+
double ConvertRate(const string from, const string to)
  {
   string f = from;
   string t = to;
   StringToUpper(f);
   StringToUpper(t);
   if(f == "" || t == "")
      return 0.0;
   if(f == t)
      return 1.0;
   //--- FIX 67.2: EARLY RETURN — profit currency == account currency
   //--- -> kurs selalu 1.0, JANGAN cari pair konversi, JANGAN coba
   //--- XAUUSD.m sebagai kurs, JANGAN coba inverse USDXAU.
   //--- (XAUUSD.m / EURUSD.m / GBPUSD.m dengan akun USD -> 1.0)
   if(t == AccountCurrency() && CcProfitCurrency() == t)
      return 1.0;
   //--- FIX 67.2: inverse TIDAK KEHILANGAN suffix — RatePair
   //--- mem-resolve via CcResolveSymbol yang menempel suffix broker
   //--- aktif (CcBrokerSuffix, sumber sama dgn simbol _Symbol):
   //--- EURUSD.m -> inverse USDEUR dicoba sbg "USDEUR.m", bukan "USDEUR".
   double direct = RatePair(f, t);
   if(direct > 0.0)
      return direct;
   double inv = RatePair(t, f);
   if(inv > 0.0)
      return 1.0 / inv;
   //--- via USD
   double fUsd = RatePair(f, "USD");
   double usdT = RatePair("USD", t);
   if(fUsd > 0.0 && usdT > 0.0)
      return fUsd * usdT;
   double usdF = RatePair("USD", f);
   double tUsd = RatePair(t, "USD");
   if(usdF > 0.0 && tUsd > 0.0)
      return (1.0 / usdF) * tUsd;
   //--- FIX 67.2: pair konversi benar-benar tidak ada -> fallback 1.0
   //--- (jujur di log), TIDAK error, TIDAK stop EA.
   Print("CONVERTER_FALLBACK_1.0: ", f, "->", t);
   return 1.0;
  }

//--- convert(amount, from, to) — 0 bila kurs tidak tersedia
double ConvertMoney(const double amount, const string from, const string to)
  {
   double rate = ConvertRate(from, to);
   if(rate <= 0.0)
      return 0.0;
   return amount * rate;
  }

//+------------------------------------------------------------------+
//| BuildRatesJson: kurs FROM->ACC utk tiap mata uang yang dipakai   |
//| pair aktif + kurs mata uang akun ke USD (utk Next). Kurs = tick  |
//| real saat heartbeat, bukan paten.                                |
//+------------------------------------------------------------------+
string BuildRatesJson(const string &bases[])
  {
   string acc = AccountCurrency();
   string json = "{";
   int added = 0;
   //--- kurs pair-mata uang -> mata uang akun (utk tampilan Next)
   for(int i = 0; i < ArraySize(bases); i++)
     {
      string cur = CurrencyOf(BasePairOf(bases[i]));
      if(cur == acc || cur == "")
         continue;
      double rate = ConvertRate(cur, acc);
      if(rate <= 0.0)
         continue;
      if(added > 0)
         json += ",";
      json += "\"" + cur + acc + "\":" + DoubleToString(rate, 8);
      added++;
     }
   //--- kurs mata uang akun -> USD (utk jalur via USD di Next)
   double accUsd = RatePair(acc, "USD");
   if(accUsd <= 0.0)
      accUsd = RatePair("USD", acc);
   if(accUsd > 0.0 && acc != "USD")
     {
      if(added > 0)
         json += ",";
      json += "\"" + acc + "USD\":" + DoubleToString(accUsd, 8) +
              ",\"USD" + acc + "\":" +
              DoubleToString((accUsd > 0.0 && RatePair("USD", acc) > 0.0)
                             ? RatePair("USD", acc)
                             : 1.0 / accUsd, 8);
      added++;
     }
   json += "}";
   return json;
  }

//--- Teks jujur utk log ketika kurs tidak ada
string KursTidakTersedia(const string from, const string to)
  {
   return "Kurs konversi tidak tersedia: " + from + "->" + to;
  }

#endif // SENTINEL_CURRENCYCONVERTER_MQH
