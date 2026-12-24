Ya — hanya cukup untuk uji coba **skala kecil**, bukan untuk agen analitik serba guna. Saya membuka semua 8 berkas untuk memeriksanya (bukan hanya nama berkasnya), dan inilah isi sebenarnya dari berkas-berkas tersebut.

## Apa yang sebenarnya ada di 8 file Anda

**Daftar armada/aset** (`12__Population_Prime_Mover_Desember_2026.xlsx`, `6__..._Juni_2026.xlsx`)
- `Populasi Unit`: ~754–768 unit, masing-masing dengan **status Operasi/Siaga/Pindah untuk setiap bulan tahun 2026 yang sudah disusun dalam kolom** (Jan→Des). Itu adalah matriks status setahun penuh yang tersembunyi di dalam file yang tampak seperti “snapshot” — benar-benar berguna sebagai proksi PA bulanan.
- `IH08`: Master peralatan SAP — lokasi fungsional, kode kerusakan (`BDMI`/`BDMJ` = kerusakan kecil/besar, `IDWP`, `RDFU`), tanggal garansi. Cocok untuk tabel `dim_unit`.
- `Replacement`, `Summary Operate`: pelacakan penggantian tingkat unit dan jumlah populasi bulanan berdasarkan model.

**Pemantauan HM (jam-meter)** (`202611/202612_HM_Monitoring.xlsx`)
- `HM Manual`: jam operasional **harian** per unit untuk bulan tersebut (file Desember), lebar 154 kolom. Ini adalah data yang paling mendekati catatan pemanfaatan harian yang sebenarnya.
- `Scheduled`: terlihat usang — kolom tanggalnya hanya mencakup Oktober–November **2024**, belum diperbarui untuk periode saat ini. Jangan menggunakannya sebagai dasar tanpa memeriksa terlebih dahulu dengan pemilik file.
- `Service Monitoring`, `PS Priority`: tanggal servis terakhir/berikutnya, tanda penyimpangan — berguna untuk kepatuhan PM, bukan PA secara langsung.

**Pemantauan kondisi** (`202611/202612_Dailly_Planning_PM.xlsx`)
- `FU CONMON` + `CONMON FU`: 2.726 + 1.055 baris temuan tingkat komponen (unit, komponen, pembacaan HM, tindakan, insinyur, tanggal), mencakup periode **Jan 2025 → Des 2026**. Ini adalah sumber terbaik Anda untuk mengetahui “komponen mana yang menunjukkan penurunan kualitas” — riwayat berkelanjutan selama hampir 2 tahun. Satu hal yang perlu diperhatikan: kolom `FORMULA` penuh dengan kesalahan `#REF!` — abaikan kolom tersebut, sisanya masih utuh.
- `PCR`, `Oil TM Volvo`, `Midlife`, `Clutch Cyl`: sub-log khusus komponen, skema yang tidak konsisten.

**Backlog / pesanan kerja** (`202611/202612_BACKLOG.xlsx`)
- `Daftar Seluruh Backlog`: Saya memeriksa kolom `Action` secara langsung — **REPLACE: 4.458, REPAIR: 3.123**, ditambah RE-CHECK, INSTALL, TIGHTENING, dll. (dengan beberapa kesalahan ketik seperti “REPALACA”). Inilah tepatnya yang dibutuhkan oleh pertanyaan uji coba “replace vs repair”. Masalahnya: tanggal pada tab ini hanya mencakup periode **Jan–Agustus 2023** — tampaknya seperti referensi historis yang beku, bukan data real-time, dan saat ini terdapat 10.002 baris (mendekati batas praktis Excel untuk tampilan yang difilter, sebaiknya periksa kembali apakah data tidak terpotong secara diam-diam).
- Lembar harian `‘01’…'30'`: pelacakan usia backlog bulan ini per unit per hari (Nov/Des 2026) — skema yang berbeda dari daftar utama, jadi Anda memerlukan dua parser, bukan satu.

### Kesenjangan yang Jelas
Anda memiliki **status sepanjang tahun 2026** (file populasi), **~2 tahun temuan komponen** (conmon), tetapi bukti backlog “penggantian vs perbaikan” terbagi antara **arsip lama tahun 2023** dan **2 bulan terkini**, tanpa data yang menghubungkan periode 2024–2025 dalam data yang Anda berikan kepada saya. Itu cukup untuk menjawab 3 pertanyaan percontohan yang sudah ditentukan cakupannya dalam `project-plan.md` Anda (perubahan PA bulan ini, penurunan komponen, frekuensi “mengganti vs memperbaiki”) — tetapi belum cukup untuk agen umum yang bisa “ditanya apa saja tentang sejarah”. Anggap ini sebagai bukti konsep atas potongan data yang telah dikurasi, bukan pemuatan gudang data secara penuh.

## Gudang data vs. data lakehouse — perbedaan sebenarnya bagi Anda

- **Data warehouse**: tabel terstruktur, biasanya SQL, skema ditentukan di awal, dioptimalkan untuk laporan/KPI yang sudah diketahui. Skema bintang klasik (tabel fakta + dimensi).
- **Data lakehouse**: file mentah (seringkali Parquet) yang disimpan di penyimpanan murah (berkas `project-plan.md` Anda sudah menyebutkan Azure Blob Storage sebagai opsi akhir) yang diorganisir dalam lapisan Bronze/Silver/Gold, dengan mesin kueri di atasnya. Dirancang untuk skalabilitas, berbagai pengguna yang heterogen, dan fleksibilitas skema.

Untuk **situasi Anda saat ini** — satu pabrik, ~30 MB data Excel mentah, 3 pertanyaan uji coba tetap, model lokal sebesar 1,7 miliar, dan tenggat waktu 5 hari — lakehouse lengkap (penyimpanan objek + lapisan medallion + orkestrasi) merupakan solusi yang berlebihan. Saya merekomendasikan:

**Bangun satu gudang analitik lokal di DuckDB** (mesin SQL tanpa server yang hanya berupa file, mirip SQLite tetapi berformat kolom dan cepat untuk analisis). Anda tetap menggunakan *penamaan Bronze/Silver/Gold* dari rencana Anda semata-mata sebagai konvensi logis — Bronze = dataframe pandas mentah, Silver = tabel yang telah dibersihkan, Gold = beberapa tampilan KPI yang di-query oleh agen Anda — tetapi semuanya merupakan satu berkas `.duckdb` di disk, tanpa penyimpanan blob, tanpa Spark, dan tidak perlu melakukan provisioning apa pun. Jika proyek ini nantinya berkembang (lebih banyak pabrik, lebih banyak konsumen, membutuhkan penyimpanan objek yang sesungguhnya), Anda dapat memigrasikan logika Bronze/Silver/Gold yang sama ke dalam lakehouse yang sesungguhnya tanpa perlu mengulang pekerjaan pemodelan. Hal ini tidak bertentangan dengan `project-plan.md` Anda — di sana secara eksplisit disebutkan bahwa pilihan teknologi bersifat terbuka dan cloud bersifat opsional untuk fase pertama.



## Rencana 5 hari: agen analitik minimal (Qwen3:1.7b + Ollama)

Satu catatan arsitektur di awal: **Qwen3:1.7b berukuran kecil** — jangan mengandalkannya untuk menulis SQL terbuka terhadap skema yang luas; model ini akan “menghalusinasi” kolom. Sebaliknya, jadikan LLM sebagai **pengalih (router) untuk beberapa fungsi Python/SQL tetap** (panggilan alat), bukan sebagai pembuat SQL bebas bentuk. Itulah perbedaan antara uji coba 5 hari yang andal dan yang tidak stabil.

**Hari 1 — Penyaringan & pembekuan skema**
- Tentukan bahwa 3 pertanyaan target adalah persis seperti yang ada di `project-plan.md` (perubahan PA, penurunan komponen, penggantian vs perbaikan) — jangan tambahkan yang ke-4.
- Tulis kamus data 1 halaman: untuk masing-masing dari 8 file, lembar/kolom mana yang dipetakan ke tabel target mana (`dim_unit`, `fact_status_monthly`, `fact_hm_daily`, `fact_conmon_finding`, `fact_backlog_action`).
- Tandai masalah yang diketahui dalam dokumen: lembar `Scheduled` terlihat usang, kolom `FORMULA` di conmon rusak, tab master backlog berhenti pada Agustus 2023.
- Instal Ollama, `ollama pull qwen3:1.7b`, pastikan Ollama berjalan dan merespons.

**Hari 2 — ETL ke DuckDB**
- Satu skrip Python per jenis sumber data (pandas/openpyxl), masing-masing menulis tabel yang sudah dibersihkan ke dalam satu berkas `plant.duckdb`:
  - `dim_unit` dari `Populasi Unit` + `IH08`
  - `fact_status_monthly` dari kolom status Januari–Desember 2026
  - `fact_hm_daily` dari `HM Manual`
  - `fact_conmon_finding` dari `FU CONMON` + `CONMON FU` (lewati kolom `FORMULA`)
  - `fact_backlog_action` dari `List All Backlog` + lembar harian, dengan bendera `source_period` agar baris arsip 2023 dan baris aktif 2026 tidak digabungkan tanpa pemberitahuan
- Pemeriksaan validitas: jumlah baris di DuckDB sesuai dengan yang saya temukan di atas (misalnya ~9.061 baris backlog dengan tanggal valid).

**Hari ke-3 — Lapisan KPI (sebagai tampilan, diberi label jelas sebagai draf)**
- Tulis 3 tampilan SQL, masing-masing untuk satu pertanyaan uji coba, dengan rumus didokumentasikan secara langsung sebagai komentar dan diberi tag “ASUMSI – BELUM DISAHKAN” (draf, belum disetujui) sesuai aturan tata kelola rencana Anda — karena persetujuan dari admin/kepala unit tidak akan terjadi dalam 5 hari.
- Lakukan pemeriksaan acak terhadap hasil setiap tampilan dengan membandingkannya menggunakan filter manual di Excel untuk 2–3 unit, sehingga Anda yakin dengan angka-angka tersebut sebelum agen mengolahnya.

**Hari ke-4 — Mengintegrasikan agen**
- Tentukan 3–4 fungsi alat Python (mis. `get_pa_trend(month)`, `get_component_risk()`, `get_replace_vs_repair(period)`) yang hanya menjalankan tampilan data Hari ke-3 dan mengembalikan hasil terstruktur.
- Bangun loop sederhana: pertanyaan pengguna → Qwen3:1.7b memilih fungsi + argumen (uji apakah pemanggilan fungsi pada versi Ollama Anda berfungsi dengan andal untuk model 1.7B — ini adalah bagian yang paling mungkin memerlukan router kata kunci cadangan jika tingkat keandalannya rendah) → fungsi dijalankan → model mengubah hasil terstruktur menjadi jawaban singkat dalam bahasa alami.
- Setiap jawaban harus menyertakan tabel/file sumber dan periode (persyaratan jejak data dalam rencana Anda), serta harus menandai segala hal di luar angka mentah sebagai hipotesis, bukan fakta.

**Hari 5 — Uji, perbaiki, selesaikan**
- Jalankan ketiga pertanyaan uji coba secara end-to-end, masing-masing dengan beberapa variasi kalimat.
- Perbaiki bug prompt/parsing yang tak terhindarkan dari model kecil.
- Tulis README singkat: apa saja yang tercakup, apa saja yang secara eksplisit di luar cakupan (segala hal yang terkait dengan backlog sebelum tahun 2025, segala hal di luar 3 pertanyaan tersebut), serta hal-hal yang masih terbuka dan memerlukan persetujuan admin/kepala unit sebelum ini menjadi lebih dari sekadar demo.



Translated with DeepL.com (free version)