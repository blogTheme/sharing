//+------------------------------------------------------------------+
//| NewsGate.mqh — STEP 67.8                                         |
//| 1 FILE = 1 FUNGSI: cek berita (BLACKOUT = BATAL entry).          |
//| Sumber 1: NEXT /api/news (highActive).                           |
//| Sumber 2 (fallback lokal, kalau NEXT OFF): kalender ekonomi      |
//| MT5 (CalendarValueHistory) HIGH impact ± blackoutMinutes.        |
//| Kalau dua-duanya tidak tersedia -> AMAN + log jujur              |
//| (di Strategy Tester kalender tidak tersedia -> AMAN, sama        |
//| dengan perilaku tester lama yang tidak punya news).              |
//| blackoutMinutes dari GetSTBAYU01Config() (bukan hardcode 30).    |
//+------------------------------------------------------------------+
#ifndef STBAYU01_NEWS_MQH
#define STBAYU01_NEWS_MQH

#include <Strategies/StrategyConfig.mqh>
#include <SymbolResolver.mqh>

struct NewsCheck
 {
   bool blackout;
   string alasan;
   //--- STEP 70.12: tingkat berita (utk log & skor NEXT)
   string tingkat; // HIGH / MEDIUM / LOW
 };

//+------------------------------------------------------------------+
//| STEP 70.4: WAKTU + SESI DARI SERVER BROKER - bukan jam VPS/WIB.  |
//| BrokerGMTOffset = TimeTradeServer() - TimeGMT(), dihitung ULANG  |
//| TIAP HARI (bukan hardcode GMT+2/GMT+3) - bila broker geser       |
//| waktu saat daylight saving, offset ikut berubah otomatis.        |
//| Sesi London / New York / Asia dihitung dari waktu server broker  |
//| dikurangi offset (jam GMT asli), bukan dari jam VPS atau WIB.    |
//+------------------------------------------------------------------+
double   g_brokerGMTOffset = 0.0;   // jam, mis. 2.0 = GMT+2
datetime g_brokerOffsetHari = 0;    // hari server saat offset terakhir dihitung

struct WaktuSesi
 {
   double   offsetJam;    // GMT+x (dari server broker)
   datetime waktuServer;  // TimeTradeServer (waktu server broker)
   datetime waktuGMT;     // server - offset
   bool     london;
   bool     newyork;
   bool     asia;
 };

//--- offset broker vs GMT (jam) - dihitung ulang tiap hari server
double BrokerGMTOffsetJam()
 {
   datetime hari = TimeTradeServer() / 86400;
   if(hari != g_brokerOffsetHari)
    {
      g_brokerOffsetHari = hari;
      g_brokerGMTOffset = (TimeTradeServer() - TimeGMT()) / 3600.0;
      Print("WAKTU_BROKER: offset broker dihitung ulang (tiap hari): GMT",
            (g_brokerGMTOffset >= 0.0 ? "+" : ""),
            DoubleToString(g_brokerGMTOffset, 1),
            " | server=", TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS),
            " | GMT=", TimeToString(TimeGMT(), TIME_DATE | TIME_SECONDS));
    }
   return g_brokerGMTOffset;
 }

//--- status sesi dari waktu server broker (jam GMT = server - offset)
WaktuSesi WaktuSesiSekarang()
 {
   WaktuSesi w;
   w.offsetJam = BrokerGMTOffsetJam();
   w.waktuServer = TimeTradeServer();
   w.waktuGMT = (datetime)((long)w.waktuServer - (long)(w.offsetJam * 3600.0));
   MqlDateTime g;
   TimeToStruct(w.waktuGMT, g);
   int menit = g.hour * 60 + g.min;
   //--- sesi standar (jam GMT): Asia 00-09, London 07-16, NY 12-21
   w.london = (menit >= 7 * 60 && menit < 16 * 60);
   w.newyork = (menit >= 12 * 60 && menit < 21 * 60);
   w.asia = (menit < 9 * 60);
   return w;
 }

//+------------------------------------------------------------------+
//| V73: baca boolean JSON "key": true/false TOLERAN spasi/newline.  |
//| Dulu hanya cocok persis "highActive":true tanpa spasi -> respons  |
//| sah "highActive": true dianggap TIDAK VALID (lanjut kalender),   |
//| dan di NewsAtEntryLabel dianggap tidak ada HIGH.                  |
//| return 1 = true, 0 = false, -1 = key tidak ada / nilai bukan bool |
//+------------------------------------------------------------------+
int NewsJsonBool(const string body, const string key)
  {
   string pola = "\"" + key + "\"";
   int p = StringFind(body, pola);
   if(p < 0)
      return -1;
   int n = StringLen(body);
   int i = p + StringLen(pola);
   while(i < n && (StringGetCharacter(body, i) == ' ' || StringGetCharacter(body, i) == '\t' ||
                   StringGetCharacter(body, i) == '\r' || StringGetCharacter(body, i) == '\n'))
      i++;
   if(i >= n || StringGetCharacter(body, i) != ':')
      return -1;
   i++;
   while(i < n && (StringGetCharacter(body, i) == ' ' || StringGetCharacter(body, i) == '\t' ||
                   StringGetCharacter(body, i) == '\r' || StringGetCharacter(body, i) == '\n'))
      i++;
   if(StringSubstr(body, i, 4) == "true")
      return 1;
   if(StringSubstr(body, i, 5) == "false")
      return 0;
   return -1;
  }

//+------------------------------------------------------------------+
//| CheckSTBAYU01News                                                |
//+------------------------------------------------------------------+
NewsCheck CheckSTBAYU01News(string base, string nextApiUrl)
  {
   NewsCheck n;
   n.blackout = false;
   n.alasan = "";
   n.tingkat = "";

   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   int win = cfg.blackoutMinutes;

   string symbol = ResolveSymbol(base);
   if(symbol == "")
     {
      n.alasan = "PAIR_TIDAK_ADA";
      return n;
     }

   //--- 1) NEXT /api/news: "highActive":true = dalam window BLACKOUT
   if(StringLen(nextApiUrl) > 0)
     {
      char post[];
      char result[];
      string resultHeaders;
      int res = WebRequest("GET", nextApiUrl + "/api/news", "", 5000, post, result, resultHeaders);
      if(res == 200)
        {
         string body = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
         int highV73 = NewsJsonBool(body, "highActive");
         if(highV73 == 1)
           {
            n.blackout = true;
            n.tingkat = "HIGH";
            n.alasan = "NEWS_BLACKOUT_HIGH_NEXT";
            return n;
           }
         //--- V72 P0: respons HTTP 200 tanpa field highActive true/false
         //--- bukan bukti aman; anggap sumber tidak valid dan lanjut fallback.
         if(highV73 == 0)
           {
            n.alasan = "NEWS_NEXT_VALID_NO_BLACKOUT";
            return n;
           }
         Print("V72_NEWS_API_INVALID: field highActive tidak ditemukan/valid; gunakan kalender fallback");
        }
      //--- NEXT tidak dijawab (Node OFF) -> lanjut fallback lokal
     }

      //--- 2) Fallback lokal TINGKAT (STEP 70.12): HIGH 60 menit
   //--- sebelum & 60 sesudah; MEDIUM 30/30; LOW 15/15. Waktu dari
   //--- server broker (TimeTradeServer - 70.4, bukan TimeLocal).
   //--- currency pair = 3 huruf pertama + 3 huruf terakhir base
   string cur1 = StringSubstr(base, 0, 3);
   string cur2 = StringSubstr(base, StringLen(base) - 3);
   datetime now = TimeTradeServer();

   string curs[2];
   curs[0] = cur1;
   curs[1] = cur2;
   //--- urutan cek: HIGH window 60 -> MEDIUM 30 -> LOW 15
   bool calendarAvailableV72 = false;
   int winTingkat[3];
   winTingkat[0] = 60; // HIGH (menggantikan 30 menit rata lama)
   winTingkat[1] = 30; // MEDIUM
   winTingkat[2] = 15; // LOW
   ENUM_CALENDAR_EVENT_IMPORTANCE impTingkat[3];
   impTingkat[0] = CALENDAR_IMPORTANCE_HIGH;
   impTingkat[1] = CALENDAR_IMPORTANCE_MODERATE;
   impTingkat[2] = CALENDAR_IMPORTANCE_LOW;
   string namaTingkat[3];
   namaTingkat[0] = "HIGH";
   namaTingkat[1] = "MEDIUM";
   namaTingkat[2] = "LOW";
   for(int t = 0; t < 3; t++)
     {
      datetime from = now - winTingkat[t] * 60;
      datetime to = now + winTingkat[t] * 60;
      for(int c = 0; c < 2; c++)
        {
         MqlCalendarValue vals[];
         int calendarCountV72 = CalendarValueHistory(vals, from, to, NULL, curs[c]);
         if(calendarCountV72 >= 0)
           {
            calendarAvailableV72 = true; // 0 event = query sukses, bukan error
            for(int i2 = 0; i2 < ArraySize(vals); i2++)
              {
               MqlCalendarEvent ev;
               if(!CalendarEventById(vals[i2].event_id, ev))
                  continue;
               if(ev.importance != impTingkat[t])
                  continue;
               //--- FIX OP: hanya HIGH = blackout (blok entry). MEDIUM =
               //--- lot dipotong, LOW = warning (NewsGateTingkat). Dulu
               //--- MEDIUM/LOW ikut blackout -> semua entry diblok.
               n.blackout = (t == 0);
               n.tingkat = namaTingkat[t];
               n.alasan = (t == 0 ? "NEWS_BLACKOUT_" : "NEWS_") +
                          namaTingkat[t] + ":" + ev.name;
               return n;
              }
           }
        }
     }

   //--- V72 P0: fail-closed untuk live bila NEXT dan kalender tidak
   //--- dapat memverifikasi kondisi berita. Tester dibebaskan karena
   //--- kalender ekonomi MT5 umumnya tidak tersedia di Strategy Tester.
   if(!g_isTester && !calendarAvailableV72)
     {
      n.blackout = true;
      n.tingkat = "UNKNOWN";
      n.alasan = "NEWS_UNVERIFIED_FAIL_CLOSED";
      Print("V72_NEWS_FAIL_CLOSED: ", base,
            " entry baru diblokir karena sumber berita tidak dapat diverifikasi");
      return n;
     }
   n.blackout = false;
   //--- V73: label & log bypass HANYA bila kalender memang tidak tersedia;
   //--- dulu tiap bar tester mencetak "kalender tidak tersedia" walau
   //--- kalender sukses dicek (log menyesatkan + spam per bar).
   if(calendarAvailableV72)
      n.alasan = "NEWS_CALENDAR_CHECKED_NO_HIGH";
   else
     {
      n.alasan = "NEWS_TESTER_CALENDAR_BYPASS";
      static datetime s_lastBypassLog = 0;
      if(TimeCurrent() - s_lastBypassLog >= 86400)
        {
         s_lastBypassLog = TimeCurrent();
         Print("V72_NEWS_TESTER_BYPASS: ", base, " kalender tidak tersedia di tester");
        }
     }
   return n;
  }

//+------------------------------------------------------------------+
//| NewsAtEntryLabel — STEP 21.0 (field jurnal, BUKAN perubahan       |
//| logika blackout). Dipanggil 1x SAAT ENTRY valid. Baca sumber      |
//| yang SAMA dengan NewsGate: /api/news (nonblocking blacklist)     |
//| lalu kalender MT5. Return: "IMPACT|Judul" atau "NONE".           |
//| Tidak dipakai untuk memutus entry — hanya dicatat.               |
//+------------------------------------------------------------------+
string NewsAtEntryLabel(string base)
  {
   string cur1 = StringSubstr(base, 0, 3);
   string cur2 = StringSubstr(base, StringLen(base) - 3);

   //--- 1) Coba /api/news (sumber yang sama dengan NewsGate). Bila
   //---    event HIGH sedang aktif (blackout window) -> HIGH|judul.
   string cookie, headers;
   int timeout = 2000;
   char post[], result[];
   int res = WebRequest("GET", NEXT_URL + "/api/news", "Content-Type: application/json\r\n",
                        timeout, post, result, headers);
   if(res == 200)
     {
      string body = CharArrayToString(result, 0, ArraySize(result), CP_UTF8);
      //--- field "highActive":true dari NewsGate -> berita HIGH aktif
      int p = StringFind(body, "\"highActive\""); // V73: posisi key
      if(NewsJsonBool(body, "highActive") == 1)
        {
         //--- ambil judul event berikutnya ("title":"...") terdekat
         int t = StringFind(body, "\"title\":\"", p);
         if(t < 0)
            t = StringFind(body, "\"title\":\"", 0);
         if(t >= 0)
           {
            int s = t + StringLen("\"title\":\"");
            int e = StringFind(body, "\"", s);
            if(e > s)
               return "HIGH|" + StringSubstr(body, s, e - s);
           }
         return "HIGH";
        }
      //--- /api/news hidup tapi tidak ada HIGH aktif -> sekitar win
      //--- bawah tetap dicek via kalender (MEDIUM/LOW juga dilaporkan)
     }

   //--- 2) Fallback kalender MT5 ± blackoutMinutes: event terdekat
   //---    HIGH/MEDIUM/LOW untuk currency pair (judul asli kalender).
   STBAYU01Config cfg;
   GetSTBAYU01Config(cfg);
   int win = cfg.blackoutMinutes;
   datetime now = TimeTradeServer();
   datetime from = now - win * 60;
   datetime to = now + win * 60;
   string curs[2];
   curs[0] = cur1;
   curs[1] = cur2;
   for(int c = 0; c < 2; c++)
     {
      MqlCalendarValue vals[];
      if(CalendarValueHistory(vals, from, to, NULL, curs[c]) > 0) // V73: int (-1 = error)
        {
         for(int i = 0; i < ArraySize(vals); i++)
           {
            MqlCalendarEvent ev;
            if(!CalendarEventById(vals[i].event_id, ev))
               continue;
            string imp = "NONE";
            if(ev.importance == CALENDAR_IMPORTANCE_HIGH)
               imp = "HIGH";
            else if(ev.importance == CALENDAR_IMPORTANCE_MODERATE)
               imp = "MEDIUM";
            else if(ev.importance == CALENDAR_IMPORTANCE_LOW)
               imp = "LOW";
            if(imp == "NONE")
               continue;
            return imp + "|" + ev.name;
           }
        }
     }

   //--- 3) Tidak ada berita -> NONE (jujur, bukan judul karangan)
   return "NONE";
  }

#endif // STBAYU01_NEWS_MQH
//+------------------------------------------------------------------+
