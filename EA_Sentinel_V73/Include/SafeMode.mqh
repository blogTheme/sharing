//+------------------------------------------------------------------+
//| SafeMode.mqh — STEP 71.5 (1 FILE = 1 FUNGSI)                     |
//| SATU-SATUNYA penjaga SAFE_MODE KONEKSI: SAFE_MODE aktif HANYA    |
//| kalau Heartbeat ke NEXT gagal 3 kali berturut-turut.             |
//| Saat SAFE_MODE: EA berhenti buka posisi baru; posisi lama tetap  |
//| dikelola (ManagePositions tetap jalan — dipaksa pemanggil).      |
//| DILARANG mengaktifkan SAFE_MODE karena alasan lain (badai punya  |
//| jalannya sendiri: g_safeModeBadai di EA, 70.15 — bukan file ini).|
//| Counter gagal sendiri (tidak bergantung global EA) — dicatat     |
//| dari hasil kirim Heartbeat (SendHeartbeat memanggil Catat).      |
//+------------------------------------------------------------------+
#ifndef SAFE_MODE_MQH_715
#define SAFE_MODE_MQH_715

int g_safeModeHbUrut71 = 0;  // gagal berturut-turut
bool g_safeModeHb71 = false; // SAFE_MODE koneksi aktif?
string g_safeModeHbAlasan71 = "Belum ada data koneksi"; // jujur, bukan 0

//--- dipanggil SendHeartbeat setelah tiap percobaan kirim
void SafeModeHbCatat(const bool kirimSukses)
  {
   if(kirimSukses)
     {
      if(g_safeModeHb71)
         Print("SAFE_MODE_HB LEWAT: heartbeat OK lagi - entry baru boleh jalan, posisi lama tetap dikelola selama SAFE_MODE");
      if(g_safeModeHbUrut71 > 0 || g_safeModeHb71)
        {
         g_safeModeHbUrut71 = 0;
         g_safeModeHb71 = false;
         g_safeModeHbAlasan71 = "heartbeat OK";
        }
      return;
     }
   g_safeModeHbUrut71++;
   if(g_safeModeHbUrut71 >= 3 && !g_safeModeHb71)
     {
      g_safeModeHb71 = true;
      g_safeModeHbAlasan71 = "Heartbeat gagal 3x berturut-turut ke NEXT";
      Print("SAFE_MODE_HB: heartbeat gagal 3x berturut - entry baru ",
            "berhenti, posisi lama tetap dikelola (71.5)");
     }
  }

bool SafeModeHbAktif()
  {
   return g_safeModeHb71;
  }

string SafeModeHbAlasan()
  {
   return g_safeModeHbAlasan71;
  }

#endif // SAFE_MODE_MQH_715
