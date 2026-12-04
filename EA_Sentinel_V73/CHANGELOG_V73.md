# EA Sentinel V73 — Review & Perbaikan atas V72

**Tujuan EA (dikonfirmasi user):** entry di SEMUA pair kandidat broker, dalam batasan yang ada, aman, dan semua guard tetap aktif. Penguncian ke XAUUSD **tidak** dipakai.

## Ringkasan review V72
Klaim di `CHANGELOG_V72.md` dicocokkan dengan kodenya. Beberapa klaim ternyata **belum ada di kode**,
dan ada bug di urutan rollover harian yang dapat memicu tutup darurat palsu.

| # | Klaim / area V72 | Temuan | Status V73 |
|---|---|---|---|
| 1 | P1 #6 "Hanya base XAUUSD yang boleh melewati loop entry" | Klaim changelog V72 tidak ada di kode, dan **bertentangan dengan tujuan EA** (semua pair). | Klaim dibatalkan; multi-pair Top-4 dipertahankan |
| 2 | P0 #2 "Status stop harian disimpan saat pagar internal terpicu" | **Tidak ada.** `g_emergencyStopSampaiHariBaru = true` tanpa `DailyStateSimpan()`; restart setelah pagar kena = stop hilang, entry jalan lagi. | Diperbaiki |
| 3 | Urutan rollover harian (Pipeline) | Cek pagar harian jalan **sebelum** rollover. Tick pertama hari baru membandingkan equity dengan baseline **kemarin** → rugi kemarin bisa memicu `CloseAllEmergency()` di hari baru. Komentar kode sendiri bilang rollover harus duluan. | Diperbaiki |
| 4 | Kill switch "AKTIFKAN LAGI" | Stop dilepas di memori tapi tidak disimpan → restart memulihkan stop=ON lagi. | Diperbaiki |
| 5 | Baseline saat `OnInit` | Bila `TimeCurrent()` = 0 (terminal baru start), baseline disimpan dengan stamp 0; tick pertama dianggap "hari baru" → baseline ditimpa & emergency stop tersimpan dilepas. | Diperbaiki (sinkron ditunda ke tick) |
| 6 | Ganti akun di `OnTimer` | Selalu reset baseline; tidak mencoba memulihkan state akun tujuan (kembali ke akun yang sudah kena stop hari ini = stop hilang). | Diperbaiki |
| 7 | Key Global Variable | `(int)ACCOUNT_LOGIN` memotong login > 2.147.483.647. | Diperbaiki |
| 8 | P0 #5 NewsGate — parsing API | Hanya cocok persis `"highActive":true` tanpa spasi. JSON sah `"highActive": true` dianggap tidak valid (EA lanjut ke kalender), dan di `NewsAtEntryLabel` dianggap tidak ada HIGH. | Diperbaiki (parser toleran spasi) |
| 9 | Konteks jurnal multi-pair | `OnTradeTransaction` diproses setelah loop entry selesai. Bila 1 bar mengirim order untuk beberapa pair, semua posisi memakai risiko/SL/berita pair **terakhir**. | Diperbaiki (antrian per ticket order via `DEAL_ORDER`) |
| 10 | NewsGate — log tester | "kalender tidak tersedia di tester" dicetak tiap bar walau kalender sukses dicek. | Diperbaiki (label jujur, log maks 1x/hari) |
| 11 | Jurnal risiko (resultR) | Risiko = 0,65% × equity walau lot dipotong faktor korelasi/spike/badai/news → resultR terlalu kecil. Partial fill multi-deal tidak menambah risiko. SL jurnal selalu 0. | Diperbaiki |
| 12 | Jurnal lot/entry | Hanya deal IN pertama yang dipakai; partial fill multi-deal = lot & entry salah. | Diperbaiki (total volume, harga rata-rata tertimbang) |
| 13 | ID trade jurnal | `(int)posId`, `(int)trans.deal` memotong ID > 2^31 → ID duplikat/salah. | Diperbaiki |
| — | P0 #3 Partial fill di `SendOrder.mqh` | Logika benar (DONE_PARTIAL = sukses, tidak retry filling). | Tidak diubah |
| — | P0 #4 `DEAL_POSITION_ID` | Benar secara konsep; disempurnakan di #11–#13. | — |
| — | `CalendarValueHistory >= 0` | Benar: fungsi mengembalikan jumlah nilai atau -1. | Tidak diubah |
| — | Risk 0,65% | `g_cfg.riskPercent = 0.65` hanya kosmetik: `LotCalculator`/`RiskManager` membaca `GetSTBAYU01Config()` langsung, yang memang sudah 0,65. Hasil akhir tetap 0,65%. | Tidak diubah (catatan) |

## Detail perubahan

### `Experts/EA_Sentinel.mq5`
- `DailyStateKey`: login dipakai sebagai `long` utuh.
- `DailyStateSimpan` / `DailyStatePulihkan`: tidak menulis/membaca bila login = 0 atau di Strategy Tester.
- **Baru** `DailyStateSinkron(asal)`: satu titik sinkron baseline untuk `OnInit`, rollover, dan ganti akun.
  Waktu server belum ada → tunda; state hari ini tersimpan → pulihkan; selain itu → baseline baru + simpan.
- `OnInit`: memakai `DailyStateSinkron("OnInit")`.
- `OnTimer` (ganti akun): memakai `DailyStateSinkron("GantiAkun")` sehingga state akun tujuan dipulihkan.
- Global baru `g_pendingRiskPerLot`, `g_pendingSL`, dan antrian konteks per order `g_pnd*` + `PendingOrderSimpan` / `PendingOrderCari`.
- `OnTradeTransaction`: risiko tracker = risiko/lot × volume deal IN; deal IN lanjutan pada posisi yang sama
  menambah risiko; SL awal dicatat; lot/entry jurnal dari total semua deal IN; ID tanpa cast `int`.

### `Include/Eksekusi/Pipeline.mqh`
- **Rollover harian dipindah sebelum cek pagar harian.** `FenceGantiHari()` dan pelepasan SAFE_MODE badai
  hanya pada pergantian hari yang nyata (bukan saat restore/init tertunda).
- Pagar internal kena → `DailyStateSimpan()` sebelum `CloseAllEmergency()`.
- Kill switch AKTIFKAN LAGI → `DailyStateSimpan()`.
- Risiko jurnal dihitung dari `OrderCalcProfit(1 lot, harga eksekusi → SL)` × lot akhir; fallback ke rumus lama bila gagal.
- Setelah order sukses: `PendingOrderSimpan(ticket order)` agar konteks jurnal tiap pair tidak tertukar.
- Alur multi-pair (exclude → trade mode → antrian Top-4 → skor → spike → badai → sinyal → risk → pagar pair → kunci 1 posisi/pair → lot → korelasi) **tidak diubah**.

### `Include/NewsGate.mqh`
- **Baru** `NewsJsonBool()`: parser `"key": true/false` toleran spasi/tab/newline.
- `CheckSTBAYU01News`: memakai parser baru; body didekode UTF-8.
- Label `NEWS_CALENDAR_CHECKED_NO_HIGH` dipakai juga di tester bila kalender tersedia; log bypass hanya bila tidak tersedia, maks 1x/hari.
- `NewsAtEntryLabel`: memakai parser baru; cek `CalendarValueHistory(...) > 0` (sebelumnya -1 diperlakukan true).

### `Include/Eksekusi/SendOrder.mqh`
- Global baru `g_lastOrderTicket` (ticket order sukses terakhir; 0 bila gagal). Logika kirim/partial fill tidak diubah.

## Yang tetap BELUM diklaim selesai
- **Belum dikompilasi** — lingkungan ini tidak punya MetaEditor. Pemeriksaan yang dilakukan hanya keseimbangan kurung/kurawal (sama dengan versi asli) dan review manual.
- Belum ada Strategy Tester / forward test.
- `DEAL_ENTRY_INOUT` (reversal akun netting) tidak dicatat sebagai entry tracker — EA tidak membuka posisi berlawanan, tapi perlu diperhatikan bila dipakai di akun netting bersama EA/manual lain dengan magic sama.
- NewsGate global memakai mata uang pair **chart** (`g_base`) untuk fallback kalender; pair lain dengan mata uang berbeda tidak dicek berita HIGH-nya sendiri (perilaku asli dipertahankan, lihat catatan guard).
- Bila NEXT menjawab `highActive:false`, tingkat MEDIUM/LOW dari kalender tidak dicek (perilaku V72 dipertahankan).
- Tidak menjamin profit; jangan langsung live.

## Rencana verifikasi tambahan (selain daftar V72)
1. Compile: 0 error; tinjau warning baru.
2. Turunkan sementara `dailyMaxLossPercent` di demo → picu pagar → **restart terminal** → log harus `V73_DAILY_STATE[OnInit]: ... emergencyStop=ON` dan entry tetap diblok.
3. Biarkan rugi hari ini di bawah pagar, tunggu ganti hari server: tick pertama hari baru **tidak boleh** memicu `TUTUP_DARURAT`.
4. Restart terminal saat offline (TimeCurrent belum ada) → setelah tersambung, baseline harus dipulihkan, bukan baru.
5. Kill switch → AKTIFKAN LAGI → restart → stop harus OFF.
6. Satu bar dengan entry 2+ pair: jurnal tiap posisi harus berisi SL & risiko pair itu sendiri.
7. API news dengan `"highActive": true` (dengan spasi) → harus blackout.
8. Jurnal: trade dengan lot dipotong 50% → `resultR` konsisten dengan jarak SL nyata.
