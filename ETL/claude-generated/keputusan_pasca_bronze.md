A. Pemetaan sheet → entitas pilot (paling mendesak)
Setiap sumber punya banyak sheet yang sifatnya campur aduk — data transaksi, ringkasan hasil olahan Excel, template kosong, catatan, scratch pad. Contoh konkret yang perlu diputuskan:

BACKLOG: "List All Backlog" vs. 30 sheet bernomor 01–30 vs. Part 01–Part 30 vs. VLOOKUP/TEMPLATE STOCK/Copy — mana yang jadi sumber data, mana yang view/turunan yang boleh diabaikan?
Dailly Planning PM: sheet harian 01–31 vs. Trial/Oil TM Volvo/For Copy/PCR/Midlife/000 dll — mana data operasional, mana scratch?
HM Monitoring: Scheduled, Service Monitoring kemungkinan data inti; Don't Edit, HELPPP, Std WH kemungkinan referensi/scratch.
Daily Breakdown Reconcile: Breakdown, Comp., Shift, Object_Part kemungkinan transaksional; NOTE, ON GOING, FINISH kemungkinan status/catatan.

Sesuai guardrail di project-plan ("jaga cakupan sekecil mungkin untuk 3 pertanyaan pilot"), ini tidak perlu diputuskan untuk SEMUA sheet — cukup yang relevan ke: penyebab perubahan PA, indikasi komponen menurun, dan replace vs repair.

B. Arti "periode" di tiap file
Saat saya intip sheet Scheduled di HM Monitoring bulan November, kolom tanggalnya justru membentang dari awal Oktober sampai akhir November — artinya nama file 202611 kemungkinan bukan "data bulan November saja" tapi "snapshot yang diambil/dibuat di November, isinya rolling window". Perlu dipastikan: apakah tiap file itu snapshot kumulatif/rolling, atau benar represntasi satu bulan kalender? Ini menentukan cara partisi Silver/Gold (append vs. overwrite vs. dedup berdasarkan window tumpang tindih).

C. Identitas nomor unit lintas sumber
Tiap sumber pakai nama kolom berbeda untuk hal yang sepertinya sama: CN SAP, Call Sign (Population Prime Mover), Equipment Reference (BACKLOG), HT140-xxxx/DT020-xxxx (format kode unit di Daily Breakdown). Perlu disahkan: kolom mana yang jadi key kanonik, dan apakah format/prefix-nya ("HT140-0096A" vs "DT020-0183") bisa langsung di-join apa adanya atau butuh normalisasi.

D. Header & orientasi per sheet yang terpilih di langkah A
Baris header tidak konsisten (kadang baris 1, kadang baris 2, kadang ada judul/merge di atasnya). Khusus sheet Scheduled malah wide-format (tanggal jadi nama kolom) — perlu diputuskan apakah di-pivot ke long-format saat Silver. Ini baru bisa dikerjakan setelah sheet di poin A ditentukan (tidak perlu dikerjakan untuk sheet yang nanti diabaikan).

E. Definisi & persetujuan KPI (govern, bukan teknis)
Rumus PA, ambang "indikasi kualitas menurun" untuk komponen, serta definisi hitung "replace" vs "repair" — ini wajib disahkan admin/unit head sesuai project-plan, bukan keputusan teknis yang bisa saya/Anda putuskan sendiri. Tanpa ini, Silver bisa dibangun tapi Gold tidak bisa diklaim benar.

F. Aturan data gagal/tidak lengkap
Kalau satu sheet yang dipilih di poin A ternyata kosong/strukturnya berubah di bulan berikutnya (sangat mungkin, mengingat jumlah sheet tiap bulan saja sudah beda — November BACKLOG 73 sheet, Desember 57 sheet) — apakah pipeline tetap lanjut pakai yang ada (partial) atau berhenti dan tunggu konfirmasi?

Saran urutan pengerjaan: A → C → B, baru D, sambil E jalan paralel ke admin/unit head (karena butuh waktu approval), dan F disepakati sebagai kebijakan umum sekali di awal. Mau saya bantu buatkan daftar sheet konkret per file (hasil inspeksi tadi) sebagai lembar kerja untuk poin A, supaya tinggal dicentang mana yang relevan?