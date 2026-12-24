Kemampuan agent — jika data sudah lengkap seperti yang direncanakan

Menjawab 3 pertanyaan pilot secara langsung:

Penyebab perubahan PA bulan berjalan (dari fact_unit_status_monthly + fact_breakdown_event begitu periode breakdown-nya menyatu dengan periode operasional)
Komponen/spare-part dengan indikasi kualitas menurun (gabungan fact_conmon_finding + frekuensi breakdown per dim_component_hierarchy)
Perbandingan frekuensi replace vs repair (dari fact_backlog_action, sudah terverifikasi: REPLACE/REPAIR adalah dua nilai dominan di kolom Action)

KPI riil, bukan proxy — begitu Breakdown Reconcile lengkap dan ter-append-only:

PA per unit/model/periode, terpisah downtime terjadwal vs tidak terjadwal
MTTR riil per unit/model/section/workshop (dari DURASI/START BD–END BD)
MTBF per unit (syarat: arsip harian breakdown lengkap tanpa bolong)
Lead time RFU (selisih estimasi vs konfirmasi lapangan)

Analisis dimensi tambahan:

Per komponen/section (pakai hierarki Comp.)
Per workshop/lokasi (WS 35B, WS 65, dst.)
Tren populasi/status fleet bulanan sepanjang tahun (begitu 12 file Population Prime Mover lengkap, bukan cuma 2)
Korelasi lintas sumber: unit/komponen yang sering breakdown vs yang sering masuk conmon vs yang sering direplace — tiga sudut pandang saling memvalidasi

Perilaku jawaban:

Setiap jawaban menyertakan sumber file/tabel dan periode data yang dipakai (lineage)
Hipotesis/interpretasi selalu dilabel terpisah dari fakta terukur
Qwen3:1.7b berperan sebagai router natural-language ke sekumpulan fungsi tool tetap, lalu merangkai hasil numerik jadi jawaban bahasa natural
Batasannya

Batasan cakupan pertanyaan

Hanya menjawab pola pertanyaan yang tool-nya memang dibangun — bukan text-to-SQL bebas. Pertanyaan di luar 3 pola pilot (plus perluasan Breakdown Reconcile) tidak terjawab, dan parafrase yang jauh berisiko salah routing karena model kecil.

Batasan data

Tiga "era" data berbeda perlu disatukan dulu: arsip Backlog 2023, Breakdown Reconcile 2024 (2 contoh: Mei–Okt), dan operasional HM/Backlog/Conmon 2026 — selama periodenya belum tumpang tindih, korelasi lintas sumber untuk window waktu yang sama belum bisa dilakukan penuh.
Breakdown Reconcile adalah snapshot kerja harian, bukan arsip permanen — MTBF jangka panjang hanya seakurat kelengkapan arsip harian yang benar-benar disimpan (append-only), bukan sekadar file terbaru.
Kesegaran data bergantung siklus ETL manual, bukan real-time; kalau sumber belum di-refresh, jawaban ikut basi tanpa alert otomatis.

Batasan kualitas & tata kelola

Definisi KPI (PA/MTTR/MTBF, ambang "kualitas menurun") berstatus draft/asumsi, belum disahkan admin & unit head.
Proses sumber bersifat manual (copy-paste dari My MCR, input Excel manual) — typo, duplikat, kolom kosong (#REF!, Action salah ketik) tetap berisiko sampai dikarantina/divalidasi.
Relasi hierarki aset (prime mover–trailer/vessel–tyre) belum divalidasi — agent tidak boleh mengasumsikannya.
Unit ID berbeda penamaan di tiap sumber (CN Unit/CN ELLIPSE/No Unit/Equipment Reference) — kalau crosswalk di Hari 1 tidak solid, join bisa silent-fail (unit "tidak ketemu" tanpa error nyata).

Batasan sistem & akses

Read-only, tidak bisa membuat/mengubah work order atau data sumber.
Tidak ada klaim kausalitas — hanya korelasi/hipotesis berlabel.
Tidak ada autentikasi/otorisasi, tidak ada audit trail formal — ini pilot single-user, bukan sistem multi-pengguna.
Satu file DuckDB lokal, satu plant — tidak dirancang untuk skala multi-plant atau multi-pengguna bersamaan tanpa perubahan arsitektur.

Singkatnya: begitu data lengkap sesuai rencana, agent berubah dari "demo proxy status bulanan" jadi analisis PA/MTTR/MTBF berbasis event riil dengan lineage dan label hipotesis — tapi tetap seorang analis junior yang hanya bisa menjawab pertanyaan yang sudah diajari, bukan generalis yang bisa improvisasi bebas, dan setiap angka yang dikeluarkan masih berstatus draft sampai disahkan manusia.