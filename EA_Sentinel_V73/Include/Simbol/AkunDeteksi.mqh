//+------------------------------------------------------------------+
//| Simbol/AkunDeteksi.mqh — STEP 71.2 (1 FILE 1 FUNGSI)             |
//| SATU-SATUNYA detektor tipe akun DARI DATA BROKER:                |
//|  - tipe CENT atau STANDARD (Raw tampil sbg Standard + catatan    |
//|    dari suffix/label broker — tak bisa dibedakan angka).         |
//|  - mata uang akun, leverage, balance, equity.                    |
//|  - TIDAK menghitung lot (lot = LotCalculator, file lain).        |
//| Bekerja akun Cent modal 10 dolar sampai Standard besar — semua   |
//| nilai dari AccountInfo + SymbolInfo, bukan angka tebakan.        |
//|                                                                  |
//| Cara deteksi (2 lapis, dari data):                               |
//|  1. LABEL MATA UANG broker: kode akhiran C ("USC" = US cent,     |
//|     pola label broker cent; ISO 4217 aktif tidak ada kode        |
//|     berakhiran C).                                               |
//|  2. PROBE RASIO TICK dari simbol forex sah yang mata uang        |
//|     QUOTEnya = mata uang akun (kurs quote->akun = 1, tanpa       |
//|     konversi): rasio = TICK_VALUE / (TICK_SIZE * CONTRACT_SIZE). |
//|     STANDARD = 1.0; CENT = ~100 (kontrak unit nyata, mata uang   |
//|     dalam sen). Semua dari SymbolInfo, bukan referensi pair.     |
//+------------------------------------------------------------------+
#ifndef SIMBOL_AKUNDETEKSI_MQH
#define SIMBOL_AKUNDETEKSI_MQH

#include "NormalisasiSimbol.mqh" // suffix broker terdeteksi (.raw = catatan)

#define AKUN_TIPE_STANDARD 0
#define AKUN_TIPE_CENT     1

struct AkunDeteksiInfo
  {
   string broker;      // ACCOUNT_COMPANY
   string server;      // ACCOUNT_SERVER
   long   login;       // ACCOUNT_LOGIN
   int    tipe;        // AKUN_TIPE_* (Raw tampil Standard + catatan)
   string tipeNama;    // "STANDARD" / "CENT"
   string tipeAsal;    // dari mana: label mata uang / rasio tick / default
   string mataUang;    // ACCOUNT_CURRENCY
   double balance;     // ACCOUNT_BALANCE
   double equity;      // ACCOUNT_EQUITY
   int    leverage;    // ACCOUNT_LEVERAGE
   string simbolProbe; // simbol forex dipakai probe ("" bila tak ada)
   double rasioProbe;  // hasil probe (0 bila tidak ada simbol sah)
   string catatan;     // jujur: mis. suffix .raw, probe gagal
  };

//--- Lapisan 1: label mata uang broker menandai cent
bool AkunMataUangTandaCent(const string cur)
  {
   string u = cur;
   StringToUpper(u);
   if(StringFind(u, "CENT") >= 0)
      return true;
   //--- pola label broker: 3 huruf berakhiran C ("USC", "EUC").
   //--- ISO 4217 aktif tidak punya kode berakhiran C.
   int len = StringLen(u);
   if(len == 3 && StringGetCharacter(u, 2) == 'C')
     {
      ushort a = StringGetCharacter(u, 0);
      ushort b = StringGetCharacter(u, 1);
      if((a >= 'A' && a <= 'Z') && (b >= 'A' && b <= 'Z'))
         return true;
     }
   return false;
  }

//--- Lapisan 2: probe rasio tick dari 1 simbol forex sah yang
//--- mata uang QUOTEnya = mata uang akun (nilai sudah dalam mata
//--- uang akun — tanpa konversi kurs, tanpa angka referensi).
bool AkunProbeForex(string &simDipakai, double &rasio)
  {
   simDipakai = "";
   rasio = 0.0;
   string curAkun = AccountInfoString(ACCOUNT_CURRENCY);
   int total = SymbolsTotal(false);
   for(int i = 0; i < total; i++)
     {
      string s = SymbolName(i, false);
      if(StringLen(s) < 6)
         continue;
      //--- hanya mode kalkulasi FOREX (data broker, bukan daftar nama)
      long calc = SymbolInfoInteger(s, SYMBOL_TRADE_CALC_MODE);
      if(calc != SYMBOL_CALC_MODE_FOREX)
         continue;
      if(SymbolInfoString(s, SYMBOL_CURRENCY_PROFIT) != curAkun)
         continue; // kurs tidak 1 -> rasio tercemar konversi
      long tm = SymbolInfoInteger(s, SYMBOL_TRADE_MODE);
      if(tm == SYMBOL_TRADE_MODE_DISABLED)
         continue;
      double kontrak = SymbolInfoDouble(s, SYMBOL_TRADE_CONTRACT_SIZE);
      double ukTick = SymbolInfoDouble(s, SYMBOL_TRADE_TICK_SIZE);
      double nilaiTick = SymbolInfoDouble(s, SYMBOL_TRADE_TICK_VALUE);
      if(kontrak <= 0.0 || ukTick <= 0.0 || nilaiTick <= 0.0)
         continue;
      rasio = nilaiTick / (ukTick * kontrak);
      simDipakai = s;
      return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
//| Deteksi lengkap — SATU fungsi output struct.                     |
//+------------------------------------------------------------------+
void AkunDeteksiJalankan(AkunDeteksiInfo &a)
  {
   a.broker = AccountInfoString(ACCOUNT_COMPANY);
   a.server = AccountInfoString(ACCOUNT_SERVER);
   a.login = AccountInfoInteger(ACCOUNT_LOGIN);
   a.mataUang = AccountInfoString(ACCOUNT_CURRENCY);
   a.balance = AccountInfoDouble(ACCOUNT_BALANCE);
   a.equity = AccountInfoDouble(ACCOUNT_EQUITY);
   a.leverage = (int)AccountInfoInteger(ACCOUNT_LEVERAGE);
   a.simbolProbe = "";
   a.rasioProbe = 0.0;
   a.catatan = "";

   string sim = "";
   double rasio = 0.0;
   bool probeOk = AkunProbeForex(sim, rasio);
   a.simbolProbe = sim;
   a.rasioProbe = rasio;

   bool labelCent = AkunMataUangTandaCent(a.mataUang);
   if(labelCent)
     {
      a.tipe = AKUN_TIPE_CENT;
      a.tipeNama = "CENT";
      a.tipeAsal = "label mata uang broker (" + a.mataUang + ")";
      if(probeOk && MathAbs(rasio - 1.0) < 0.5)
         a.catatan = "label cent tapi rasio tick ~1 - periksa broker";
     }
   else if(probeOk)
     {
      //--- band klasifikasi rasio (aturan deteksi, bukan angka trade):
      //--- dekat 1.0 = STANDARD; dekat 100 = mata uang akun dlm sen.
      if(MathAbs(MathLog10(rasio)) < 0.5)
        {
         a.tipe = AKUN_TIPE_STANDARD;
         a.tipeNama = "STANDARD";
         a.tipeAsal = "rasio tick " + DoubleToString(rasio, 2) +
                      " via " + sim;
        }
      else if(MathAbs(MathLog10(rasio) - 2.0) < 0.6)
        {
         a.tipe = AKUN_TIPE_CENT;
         a.tipeNama = "CENT";
         a.tipeAsal = "rasio tick " + DoubleToString(rasio, 2) +
                      " (mata uang sen) via " + sim;
        }
      else
        {
         a.tipe = AKUN_TIPE_STANDARD;
         a.tipeNama = "STANDARD";
         a.tipeAsal = "default (rasio " + DoubleToString(rasio, 2) +
                      " di luar band, dipilih Standard)";
         a.catatan = "rasio tak biasa - tampil Standard, lot tetap aman (dari TICK_VALUE)";
        }
     }
   else
     {
      a.tipe = AKUN_TIPE_STANDARD;
      a.tipeNama = "STANDARD";
      a.tipeAsal = "default (tidak ada simbol forex sah utk probe)";
      a.catatan = "probe gagal - lot tetap aman karena dihitung dari TICK_VALUE";
     }
   //--- catatan Raw: suffix broker ".raw" = spread raw (label broker),
   //--- tipe tetap Standard (beda hanya spread/komisi, bukan unit)
   if(g_symbolSuffixScanned && g_symbolSuffixDetected == ".raw")
      a.catatan = (StringLen(a.catatan) > 0 ? a.catatan + "; " : "") +
                  "suffix broker .raw (spread raw, tipe unit tetap Standard)";
  }

//--- Nama tipe utk log/heartbeat
string AkunTipeNama(const AkunDeteksiInfo &a)
  {
   return a.tipeNama;
  }

#endif // SIMBOL_AKUNDETEKSI_MQH
