# EA Sentinel XAU V72 — Laporan Perubahan

## Basis
- Sumber: `MQL5 (fix OP).zip` yang diunggah pengguna.
- Struktur dan strategi asli dipertahankan; perubahan dibuat pada salinan versi baru.
- Target entry versi ini dikunci ke base symbol `XAUUSD` (SymbolResolver tetap menangani suffix/alias broker).
- Risiko transaksi dipaksa ke `0.65%` saat inisialisasi.

## Perubahan yang diterapkan

### P0 — Proteksi modal dan eksekusi
1. **Daily baseline persisten** (`Experts/EA_Sentinel.mq5`)
   - Simpan tanggal server, equity awal hari, dan emergency-stop menggunakan Terminal Global Variables.
   - Kunci state berdasarkan login akun dan magic EA.
   - Saat restart pada hari server yang sama, baseline dan status emergency dipulihkan.
   - Saat hari berganti, baseline baru dibuat dan disimpan.
   - Saat akun berubah, baseline akun baru dibuat ulang.

2. **Emergency stop persisten** (`Experts/EA_Sentinel.mq5`, `Include/Eksekusi/Pipeline.mqh`)
   - Status stop harian disimpan saat pagar internal terpicu.
   - Status dibersihkan pada rollover hari server, kemudian state baru disimpan.

3. **Partial fill** (`Include/Eksekusi/SendOrder.mqh`)
   - `TRADE_RETCODE_DONE_PARTIAL` diperlakukan sebagai eksekusi parsial yang valid.
   - Tidak dilakukan percobaan filling alternatif setelah partial fill diterima.
   - Log mencatat volume terisi dan volume permintaan.

4. **Position ID dari deal aktual** (`Experts/EA_Sentinel.mq5`, `Include/Eksekusi/SendOrder.mqh`)
   - Menghapus asumsi bahwa `rs.order` adalah position ID.
   - Tracker entry diisi dari `DEAL_POSITION_ID` pada `OnTradeTransaction`.
   - Duplicate tracker untuk position ID yang sama dicegah.

5. **News gate fail-closed** (`Include/NewsGate.mqh`)
   - HTTP 200 tanpa field `highActive:true/false` dianggap respons tidak valid dan diteruskan ke kalender fallback.
   - `highActive:false` adalah respons API valid yang menyatakan tidak ada blackout aktif.
   - Kalender dianggap tersedia bila `CalendarValueHistory` mengembalikan nilai >= 0, termasuk hasil 0 event.
   - Bila API tidak valid/tidak tersedia dan kalender tidak dapat diakses pada akun live, entry baru diblokir.
   - Strategy Tester tetap memiliki bypass berita eksplisit karena kalender MT5 dapat tidak tersedia di tester.

### P1 yang disiapkan dalam versi ini
6. **Penguncian target XAUUSD** (`Include/Eksekusi/Pipeline.mqh`)
   - Hanya base `XAUUSD` yang boleh melewati loop entry.
   - Posisi yang sudah ada pada simbol lain tetap dikelola oleh ExitManager; tidak ada entry baru pada pair lain.

7. **Risk 0,65%** (`Experts/EA_Sentinel.mq5`)
   - Nilai risiko dikunci pada `0.65` setelah config dimuat.

## Hal yang belum diklaim selesai
- Belum dilakukan kompilasi MetaEditor karena lingkungan ini tidak menyediakan compiler MetaTrader 5.
- Belum dilakukan Strategy Tester atau forward test broker.
- Penanganan partial fill dan tracking perlu diverifikasi di akun demo, terutama mode netting/hedging dan eksekusi asynchronous broker.
- `g_pendingRiskUsd` dan `g_pendingNews` adalah konteks order yang sedang dikirim; uji multi-deal partial fill diperlukan untuk memastikan jurnal setiap posisi sesuai.
- Perubahan ini tidak menjamin profit dan tidak boleh langsung dipakai pada akun live sebelum semua tes lulus.

## Daftar file yang diubah
- `Experts/EA_Sentinel.mq5`
- `Include/Eksekusi/SendOrder.mqh`
- `Include/Eksekusi/Pipeline.mqh`
- `Include/NewsGate.mqh`

## Rencana verifikasi wajib
1. Compile di MetaEditor; target 0 error dan tinjau semua warning baru.
2. Uji restart terminal/EA di tengah hari: `g_dayStartEquity`, `g_dayStamp`, dan emergency-stop harus pulih sama.
3. Uji pergantian hari server: baseline berubah sekali dan stop harian dilepas.
4. Uji trigger loss 2.6%, restart, lalu pastikan entry tetap diblokir sampai hari baru.
5. Uji `DONE`, `PLACED`, `DONE_PARTIAL`, `INVALID_FILL`, reject, dan timeout; pastikan tidak ada duplicate order.
6. Uji `DEAL_POSITION_ID` untuk entry/partial exit/full exit pada akun netting dan hedging.
7. Uji API news: `highActive:true`, `false`, field hilang, JSON rusak, HTTP error, timeout.
8. Uji kalender: ada event HIGH, tidak ada event (return 0), dan kalender error (return -1).
9. Pastikan entry hanya XAUUSD/XAUUSD dengan suffix atau alias yang di-resolve; pair lain tidak boleh menerima entry baru.
10. Backtest real ticks dan forward test demo minimal 4–8 minggu sebelum pertimbangan live.
