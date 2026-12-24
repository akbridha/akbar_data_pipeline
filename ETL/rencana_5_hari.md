Hari 1 — Fondasi: crosswalk unit & kerangka proyek
Buat struktur proyek: etl/, config/schema_map.py, tests/, satu file plant.duckdb.
Bangun dim_unit: gabungkan Populasi Unit, IH08 (Population Prime Mover) sebagai sumber utama identitas unit; buat kolom unit_id kanonik + kolom alias (cn_unit, cn_ellipse, no_unit, equipment_reference) supaya semua loader berikutnya tinggal lookup ke satu tabel ini.
Tulis fungsi generik di etl/common.py: read_sheet(path, sheet, header_row), melt_wide_dates(df, id_cols, date_cols) (untuk kolom tanggal yang melebar ke samping seperti di HM Manual/Populasi Unit), quarantine(df, mask, reason).
Selesai hari ini bila: dim_unit ter-load (~754–768 baris), dan sebuah unit test memverifikasi tiap ID dari ketiga penamaan berbeda bisa di-resolve ke unit_id yang sama.
Hari 2 — Tabel master/dimensi (risiko rendah, dasar untuk semua fact)
Load Comp. → dim_component_hierarchy (Sub Comp Code → Level 1/2/3 → Section).
Load Object_Part → dim_part_code (14.715 baris, load sekali sebagai referensi statis, tidak perlu update rutin).
Transformasi Populasi Unit: melt kolom Jan–Des 2026 yang melebar jadi fact_unit_status_monthly(unit_id, month, status).
Selesai hari ini bila: query SELECT status, COUNT(*) FROM fact_unit_status_monthly GROUP BY status menghasilkan angka yang masuk akal (bukan NULL massal), dan join ke dim_unit tidak menyisakan baris orphan.
Hari 3 — Tabel transaksional operasional
Tulis loader generik sheet-bernomor, pakai untuk BACKLOG dan Daily Planning PM sekaligus → hasilkan fact_backlog_daily dan fact_pm_daily dengan kolom snapshot_date tersimpul dari nama file+sheet.
Load HM Manual (lewati 3 baris header campuran, offset ke baris 5) → melt jadi fact_hm_daily(unit_id, date, hm_value).
Union FU CONMON + CONMON FU (buang kolom FORMULA yang rusak) → fact_conmon_finding.
Load List All Backlog master, tandai dengan source_period='archive_2023' — jangan digabung begitu saja dengan fact_backlog_daily yang source_period='live_2026' tanpa kolom pembeda ini.
Selesai hari ini bila: assertion otomatis cocok dengan angka yang sudah saya verifikasi manual (mis. REPLACE=4458, REPAIR=3123 di arsip 2023; ~9.061 baris bertanggal valid) — ini jadi regression test, bukan cuma eyeball sekali.
Hari 4 — Breakdown Reconcile (append-only) + lapisan QA
Bronze: simpan tiap file Breakdown Reconcile sebagai partisi snapshot_date terpisah di DuckDB — tidak pernah overwrite.
Silver: fact_breakdown_event hasil dedup lintas snapshot pakai key (NOTIFICATION, unit_id, START_BD); isi durasi_menit dari kolom DURASI kalau ada, kalau tidak hitung dari END_BD - START_BD.
Join ke dim_component_hierarchy lewat BD COMP/SUB COMPONENT untuk dapat Section/Level 1-3.
Tulis satu fungsi QA generik (null-key count, duplicate-id count, tanggal di luar rentang wajar) yang dijalankan setelah tiap load, hasilnya masuk ke dq_log.
Selesai hari ini bila: jalankan loader terhadap kedua file contoh (19 & 31 Okt 2024) berurutan, dan baris yang overlap (sama-sama ON GOING di kedua file) tidak terhitung dua kali di fact_breakdown_event.
Hari 5 — Gold, orkestrasi, dokumentasi
Tulis 3 Gold view untuk 3 pertanyaan pilot, pakai fact_breakdown_event kalau periode datanya tersedia, fallback ke fact_unit_status_monthly kalau tidak — dengan flag eksplisit periode mana yang dipakai di tiap jawaban (jangan diam-diam dicampur).
Satukan semua loader ke run_etl.py — urutan dimensi dulu baru fakta, idempoten (aman dijalankan ulang tanpa duplikasi, pakai delete-by-partition sebelum insert).
Tulis data dictionary 1 halaman: sumber → sheet → tabel tujuan → asumsi/karantina yang diambil.
Smoke test akhir: hapus plant.duckdb, jalankan run_etl.py dari nol, pastikan tidak ada error dan row count sesuai ekspektasi tiap tabel.