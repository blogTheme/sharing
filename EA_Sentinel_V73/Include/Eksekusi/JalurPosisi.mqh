//+------------------------------------------------------------------+
//| Eksekusi/JalurPosisi.mqh - STEP 718 (1 FILE = 1 FUNGSI)          |
//| Catatan JALUR (A = S/R, B = Pullback) per tiket posisi — dari    |
//| mana entry diambil (keputusan Pipeline saat entry, bukan tebakan |
//| NEXT). Digunakan heartbeat positions[]. Tanpa tiket = "" (null). |
//+------------------------------------------------------------------+
#ifndef JALURPOSISI_MQH_718
#define JALURPOSISI_MQH_718

ulong  g_jalurTicket[32];
string g_jalurKode[32];
int    g_jalurN = 0;

void JalurPosisiSimpan(const ulong ticket, const string kode)
  {
   if(ticket == 0)
      return;
   for(int i = 0; i < g_jalurN; i++)
      if(g_jalurTicket[i] == ticket)
        {
         g_jalurKode[i] = kode;
         return;
        }
   if(g_jalurN >= 32)
      return;
   g_jalurTicket[g_jalurN] = ticket;
   g_jalurKode[g_jalurN]   = kode;
   g_jalurN++;
  }

//--- ambil kode jalur tiket; posisi sudah tutup = buang entri, ""
string JalurPosisiAmbil(const ulong ticket)
  {
   for(int i = 0; i < g_jalurN; i++)
      if(g_jalurTicket[i] == ticket)
        {
         if(!PositionSelectByTicket(ticket))
           {
            for(int k = i; k < g_jalurN - 1; k++)
              {
               g_jalurTicket[k] = g_jalurTicket[k + 1];
               g_jalurKode[k]   = g_jalurKode[k + 1];
              }
            g_jalurN--;
            return "";
           }
         return g_jalurKode[i];
        }
   return "";
  }

#endif // JALURPOSISI_MQH_718
