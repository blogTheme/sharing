//+------------------------------------------------------------------+
//| TestSemesta712.mq5 — STEP 71.2 (PROTOKOL VERIFIKASI ADAPTER)     |
//| Urutan WAJIB (keputusan user): TAMPILKAN DULU akun — Broker,     |
//| Nomor Akun, Tipe CENT/STANDARD/RAW, Mata Uang, Balance, Leverage |
//| aktual — BARU tes semesta simbol. Ini BUKAN backtest penuh;      |
//| hanya verifikasi adapter di akun yang sedang login.              |
//|                                                                  |
//| Yang diuji (acceptance 71.2):                                    |
//|  1. Jumlah semesta pair == jumlah simbol broker (tidak ada       |
//|     simbol yang gagal dipetakan ke base).                        |
//|  2. Tidak ada PAIR_TIDAK_DIKENAL karena suffix (LAINNYA dari     |
//|     data broker dihitung & dilist jujur).                        |
//|  3. Pair tanpa suffix & dengan suffix apa pun dikenali.          |
//|  4. Akun terdeteksi CENT/STANDARD tanpa input manual.            |
//|  5. Hanya 1 pemotong suffix aktif (SimbolBersih — wrapper        |
//|     PotongSuffixSimbol & BasePairOf hasilnya SAMA).              |
//| Output: Print log (Experts tab) + file Common\Files\             |
//| STBAYU01_TEST_712.txt. Tanpa Sleep, tanpa order.                 |
//+------------------------------------------------------------------+
#property strict
#property script_show_inputs

#include <Simbol/NormalisasiSimbol.mqh>
#include <Simbol/KlasifikasiSimbol.mqh>
#include <Simbol/AkunDeteksi.mqh>
#include <Simbol/SemestaSimbol.mqh>

//--- contoh pemakai kelas simbol perwakilan (dipakai bila KELAS chart)
void OnStart()
  {
   //--- 1) AKUN DULU (protokol user) — dari data broker, bukan input
   AkunDeteksiInfo ak;
   AkunDeteksiJalankan(ak);
   string judul = "AKUN: broker=" + ak.broker +
                  " | login=" + IntegerToString(ak.login) +
                  " | tipe=" + ak.tipeNama +
                  " (" + ak.tipeAsal + ")" +
                  " | mataUang=" + ak.mataUang +
                  " | balance=" + DoubleToString(ak.balance, 2) +
                  " | equity=" + DoubleToString(ak.equity, 2) +
                  " | leverage=1:" + IntegerToString(ak.leverage) +
                  " | server=" + ak.server;
   Print(judul);
   Print("AKUN_PROBE: simbol=", ak.simbolProbe,
         " rasio=", DoubleToString(ak.rasioProbe, 4),
         (StringLen(ak.catatan) > 0 ? " catatan=" + ak.catatan : ""));

   //--- 2) UJI SATU PEMOTONG (D1): kanon vs 2 wrapper = sama semua
   int bedaWrapper = 0;
   int total = SymbolsTotal(false);
   int dgnSuffix = 0, tanpaSuffix = 0;
   string contohSuffix = "";
   for(int i = 0; i < total; i++)
     {
      string s = SymbolName(i, false);
      if(SimbolBersih(s) != PotongSuffixSimbol(s) ||
         SimbolBersih(s) != BasePairOf(s))
         bedaWrapper++;
      if(StringLen(SuffixOf(s)) > 0)
        {
         dgnSuffix++;
         if(StringLen(contohSuffix) < 80)
            contohSuffix += (StringLen(contohSuffix) > 0 ? "," : "") +
                            s + "->" + SimbolBersih(s);
        }
      else
         tanpaSuffix++;
     }
   Print("SUFFIX_SATU: bedaKanonVsWrapper=", bedaWrapper,
         " (harus 0) | dgnSuffix=", dgnSuffix,
         " tanpaSuffix=", tanpaSuffix);
   Print("SUFFIX_CONTOH: ", contohSuffix);

   //--- 3) SEMESTA: dari data broker + filter status
   //--- filter runtime NULL (skrip tidak punya state fence/cooldown
   //--- EA — dilaporkan jujur; posisi = cek posisi live chart ini)
   SemesterHasil hasil;
   SemesterBangun(hasil, NULL, NULL, NULL);

   int kelasLainnya = 0;
   string contohLainnya = "";
   string perKelasTxt = "";
   int kelasUrut[7];
   kelasUrut[0] = KELAS_FOREX;
   kelasUrut[1] = KELAS_METAL;
   kelasUrut[2] = KELAS_CRYPTO;
   kelasUrut[3] = KELAS_STOCK;
   kelasUrut[4] = KELAS_ENERGI;
   kelasUrut[5] = KELAS_INDEKS;
   kelasUrut[6] = KELAS_LAINNYA;
   for(int k = 0; k < 7; k++)
     {
      int kIdx = KelasKeIdx(kelasUrut[k]);
      perKelasTxt += (k > 0 ? "," : "") + KelasNama(kelasUrut[k]) + ":" +
                     IntegerToString(kIdx >= 0 ? hasil.perKelas[kIdx] : 0);
     }
   for(int j = 0; j < hasil.jumlah; j++)
     {
      if(hasil.item[j].kelas == KELAS_LAINNYA)
        {
         kelasLainnya++;
         if(StringLen(contohLainnya) < 100)
            contohLainnya += (StringLen(contohLainnya) > 0 ? "," : "") +
                             hasil.item[j].base;
        }
     }
   string perStatusTxt = "";
   for(int st = 0; st <= 6; st++)
      perStatusTxt += (st > 0 ? "," : "") + SemesterStatusNama(st) + ":" +
                      IntegerToString(hasil.perStatus[st]);

   Print("SEMESTA: jumlahSimbolBroker=", hasil.jumlahSimbolBroker,
         " | jumlahBaseUnik=", hasil.jumlah,
         " | terpetakan=", hasil.jumlahTerpetakan,
         " (harus == jumlahSimbolBroker)");
   Print("SEMESTA_PER_KELAS(OK saja): ", perKelasTxt);
   Print("SEMESTA_PER_STATUS: ", perStatusTxt);
   Print("SEMESTA_TM_NONFULL: ", hasil.tmSampel);
   Print("KELAS_LAINNYA: ", kelasLainnya,
         (kelasLainnya > 0 ? " contoh: " + contohLainnya
                           : " (tidak ada - semua base dikenali)"));

   //--- 4) VERDICT acceptance
   bool lulusSemesta = (hasil.jumlahTerpetakan == hasil.jumlahSimbolBroker);
   Print("VERDICT_71.2: SEMESTA_SESUAI_BROKER=",
         (lulusSemesta ? "YA" : "TIDAK"),
         " | SATU_PEMOTONG_SUFFIX=",
         (bedaWrapper == 0 ? "YA" : "TIDAK"),
         " | AKUN_TERDETEKSI=", ak.tipeNama);

   //--- 5) file laporan kecil (dibaca user/NEXT kalau perlu)
   int h = FileOpen("STBAYU01_TEST_712.txt",
                    FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, judul + "\r\n");
      FileWriteString(h, "SEMESTA: simbol=" + IntegerToString(hasil.jumlahSimbolBroker) +
                         " base=" + IntegerToString(hasil.jumlah) +
                         " terpetakan=" + IntegerToString(hasil.jumlahTerpetakan) +
                         " lainnya=" + IntegerToString(kelasLainnya) + "\r\n");
      FileWriteString(h, "PER_KELAS: " + perKelasTxt + "\r\n");
      FileWriteString(h, "PER_STATUS: " + perStatusTxt + "\r\n");
      FileWriteString(h, "VERDICT: semesta=" + (lulusSemesta ? "YA" : "TIDAK") +
                         " satuPemotong=" + (bedaWrapper == 0 ? "YA" : "TIDAK") + "\r\n");
      FileClose(h);
      Print("LAPORAN_DITULIS: Common\\Files\\STBAYU01_TEST_712.txt");
     }
  }
