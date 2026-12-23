**Status**: Planning — draft untuk ditinjau; belum disetujui
**Created**: 2026-12-22
**Mode**: Draft

## 1. Project Overview

**Project Name**: Plant Admo Data Lakehouse

**Objective**: Membangun pipeline ETL dan lakehouse on-premises sebagai fondasi data yang tervalidasi untuk analitik dan konsumsi read-only oleh LLM/analytical agent. Cloud bersifat opsional untuk fase berikutnya, bukan prasyarat fase awal.

**Scope**:
- Menginventarisasi dan mengintegrasikan sumber data yang disepakati, membangun alur Bronze/Silver/Gold, validasi kualitas, lineage, dan publikasi Gold.
- Membangun Gold pilot yang kecil dan mencakup tiga pertanyaan: penyebab penurunan PA pada bulan berjalan; komponen/spare-part dengan indikasi kualitas menurun; serta aktivitas replace dibanding repair terbanyak.
- Menyiapkan akses read-only bagi konsumen LLM/analytical agent. Sistem ini tidak membangun chat, agent, atau antarmuka tanya-jawab.

**Out of Scope**:
- Implementasi chat/LLM/agent, keputusan otomatis, atau penetapan akar penyebab secara otomatis.
- Pemilihan produk, platform, konektor, format tabel, skema rinci, dan kredensial sebelum discovery dan persetujuan arsitektur.
- Migrasi ke cloud sebagai bagian wajib fase awal.

## 2. Requirements & Constraints

- **Deployment**: Lakehouse on-premises wajib untuk fase awal. Desain tidak mengunci produk atau vendor. Cloud hanya opsi evolusi setelah kebutuhan, keamanan, dan kelayakannya dinilai.
- **Sumber potensial**: File Excel, SQL, dan web app internal on-premises. Belum ada inventaris sumber/tabel, pemilik, volume, mekanisme akses, kredensial, maupun persetujuan akses yang terkonfirmasi.
- **Refresh**: Dua kali sehari. Target pertama pukul 06:00; target kedua pada sore hari tetapi jamnya belum ditentukan. Zona waktu, SLA penyelesaian, kalender operasional, dan batas keterlambatan perlu disahkan.
- **Keterlambatan sumber**: Jika sumber terlambat atau validasi wajib gagal, tunda publikasi dan pertahankan Gold terakhir yang berhasil dipublikasikan. Jangan mengganti Gold dengan hasil parsial tanpa penanda status yang jelas.
- **Histori awal**: Sekitar satu tahun; cakupan, kualitas, dan kelengkapan historis harus diverifikasi per sumber.
- **Arsitektur data**: Medallion Bronze/Silver/Gold. Model dimensional/star schema merupakan arah konseptual, bukan skema yang telah diputuskan.
- **Identitas aset**: Nomor unit harus konsisten lintas sumber. Hierarki/section yang dipertimbangkan mencakup prime mover, trailer/vessel, dan tyre; definisi relasi serta kardinalitas wajib divalidasi sebelum dimodelkan.
- **KPI**: Rumus, grain, periode, unit ukur, aturan pengecualian, dan sumber kebenaran untuk PA, MTTR, MTBF, serta KPI lain harus disahkan administrator dan unit head.
- **Persetujuan KPI**: Catat siapa yang mengajukan/menyetujui, kapan, status persetujuan, versi definisi, dan action/keputusan terkait; perubahan definisi harus dapat diaudit.
- **Lineage**: Simpan lineage teknis sumber → transformasi → aset Gold. Jawaban konsumen harus menyertakan sekurangnya nama sumber/file dan konteks periode data yang digunakan.
- **Interpretasi analitik/LLM**: Hipotesis boleh ditampilkan hanya dengan label yang jelas sebagai hipotesis dan tautan ke bukti/data pendukung. Jangan menyajikan dugaan kausalitas sebagai fakta.
- **Konsumen**: Akses terhadap Gold bersifat read-only; mekanisme autentikasi/otorisasi dan batas akses masih harus ditentukan melalui discovery.

## 3. High-Level Architecture

**Logical flow**:

1. **Source discovery and controlled ingestion** — inventarisasi sumber yang diizinkan, pemilik, cakupan historis, metode akses, jadwal kesiapan, dan klasifikasi data. Ingesti hanya menggunakan akses yang disetujui.
2. **Bronze** — simpan salinan/representasi sumber beserta metadata asal, nama sumber/file, waktu ingesti, periode bisnis, status, dan identitas batch. Pertahankan keterlacakan terhadap data asal; kebijakan retensi dan format belum diputuskan.
3. **Silver** — validasi skema dan kualitas, normalisasi nomor unit/timestamp/kode, deduplikasi sesuai aturan yang disahkan, serta pemetaan hierarki aset setelah definisi dan kardinalitas divalidasi. Catat kegagalan dan karantina sesuai kebijakan yang akan disetujui.
4. **Gold** — bentuk himpunan data pilot terkurasi dengan definisi KPI berversi dan disetujui, konteks periode, status freshness/publikasi, serta lineage. Jaga cakupan sekecil yang diperlukan untuk tiga pertanyaan pilot.
5. **Read-only consumption** — sediakan jalur konsumsi Gold yang terkontrol bagi alat analitik dan LLM/analytical agent. Kontrak konsumsi harus memungkinkan konsumen mengambil periode, freshness/status, definisi KPI, dan lineage untuk mendukung jawaban.

**Publication and refresh control**:
- Jalankan dua siklus terjadwal per hari setelah target sore dan dependensi sumber dikonfirmasi.
- Publikasikan satu snapshot Gold hanya setelah seluruh sumber/validasi wajib untuk siklus tersebut memenuhi kriteria. Pertahankan snapshot Gold terakhir yang valid jika input terlambat atau gagal; rekam kegagalan, status freshness, dan periode yang masih tersedia.
- Publikasi harus konsisten secara transaksional pada tingkat konsumsi: konsumen melihat versi Gold terakhir yang berhasil, bukan campuran data lama dan baru tanpa penanda.
- Backfill histori satu tahun dan mekanisme pemulihan/replay ditentukan setelah inventaris sumber, volume, dan aturan historisasi diketahui.

**Technical lineage and evidence**:
- Setiap proses/batch mencatat identitas sumber, file/tabel atau objek sumber yang relevan, waktu ingesti, versi transformasi/definisi, pemeriksaan kualitas, dan aset Gold yang dihasilkan.
- Metadata yang diteruskan ke konsumen sekurangnya mencakup sumber/file dan periode data; tambahkan versi publikasi dan freshness/status agar konteks jawaban dapat diperiksa.
- Untuk insight, bedakan fakta terukur dari interpretasi/hipotesis dan hubungkan klaim dengan data pendukung yang dapat ditelusuri. Kausalitas memerlukan validasi manusia dan bukti yang memadai.

**Technology decisions**: Belum ditetapkan. Pilihan produk, cloud, konektor, scheduler/orchestrator, mesin penyimpanan/kueri, format file/tabel, dan pola deployment menunggu discovery sumber, batasan on-prem, kapasitas tim, keamanan, dan evaluasi teknis.

## 4. Data Domains & Pilot Outputs

**Pilot domains**:
- **Availability/PA**: data yang dibutuhkan untuk menjelaskan perubahan PA pada bulan berjalan, dengan definisi dan denominator yang disahkan.
- **Component condition**: indikator komponen/spare-part dengan sinyal kualitas menurun, termasuk ambang, periode pembanding, dan keterbatasan bukti yang harus disepakati.
- **Maintenance action**: perbandingan frekuensi replace dan repair serta definisi unit hitung, kategori tindakan, dan periode.

**Conceptual entities only**:
- Aset/unit dan identitas nomor unit yang konsisten.
- Hubungan aset/section untuk prime mover, trailer/vessel, dan tyre, menunggu validasi makna bisnis, kardinalitas, perubahan dari waktu ke waktu, serta aturan identitas.
- Peristiwa/observasi operasional dan perawatan yang diperlukan untuk tiga pertanyaan pilot.
- Definisi KPI berversi, persetujuan, lineage, periode, status validasi, serta status publikasi.

Grain, fact/dimension tables, key, skema fisik, strategi historisasi, dan pemetaan sumber-ke-entitas belum ditentukan. Jangan menyimpulkan sebab-akibat dari korelasi atau indikator semata.

## 5. Discovery, Delivery & Acceptance

**Phase 1 — Discovery and approval**:
- Inventarisasi sumber/tabel/file, pemilik, akses yang diizinkan, sensitivitas, volume, histori, kualitas, jadwal kesiapan, serta batasan jaringan/on-prem.
- Validasi nomor unit dan relasi prime mover/trailer-vessel/tyre dengan pemilik data.
- Sahkan definisi dan rumus KPI oleh administrator dan unit head, termasuk jejak persetujuan (siapa, kapan, status/action), versi, periode, grain, pengecualian, dan ambang.
- Sepakati jam refresh sore, zona waktu, SLA, kebijakan keterlambatan, aturan kualitas, retensi, akses read-only, dan prosedur audit/approval.
- Hasilkan rancangan teknis terperinci hanya setelah evidence discovery tersedia dan keputusan terkait disetujui.

**Phase 2 — Build and validate pilot**:
- Implementasikan alur Bronze/Silver/Gold untuk sumber dan atribut yang disetujui; rekam lineage, hasil validasi, dan status publikasi.
- Bangun data Gold minimum untuk tiga pertanyaan pilot serta mekanisme publikasi atomik/fallback ke snapshot terakhir yang valid.
- Uji rekonsiliasi, kualitas, konsistensi identitas aset, histori, kegagalan/penundaan sumber, dan akses konsumen read-only.

**Phase 3 — Pilot review**:
- Tinjau hasil dan bukti dengan pemilik bisnis/admin/unit head; dokumentasikan batasan, koreksi, definisi yang disetujui, dan keputusan perluasan.
- Perluasan domain atau evaluasi opsi cloud memerlukan keputusan terpisah.

**Acceptance criteria**:
- Gold pilot mencakup ketiga pertanyaan yang disepakati dan hanya menggunakan sumber yang aksesnya disetujui.
- Rumus/definisi KPI yang dipakai tercatat berversi dan memiliki jejak persetujuan admin dan unit head, termasuk siapa, kapan, status/action.
- Nomor unit konsisten menurut aturan yang telah divalidasi; relasi prime mover, trailer/vessel, dan tyre tidak diasumsikan sebelum kardinalitas dan definisinya disahkan.
- Setiap aset Gold memiliki lineage teknis yang dapat ditelusuri ke sumber dan transformasi. Konsumen menerima minimal nama sumber/file dan konteks periode.
- Konsumen LLM/analytical agent dapat membaca Gold tanpa hak tulis. Insight membedakan fakta dan hipotesis serta menyediakan rujukan data pendukung; kausalitas tidak disajikan sebagai fakta tanpa validasi.
- Dua siklus refresh harian dapat dijalankan pada jadwal yang telah disetujui. Jika sumber terlambat atau validasi gagal, snapshot Gold valid sebelumnya tetap tersedia, publikasi parsial tidak menggantikannya, dan status/freshness kegagalan terlihat.
- Histori sekitar satu tahun dimuat sejauh tersedia dan lolos validasi; cakupan yang tidak tersedia atau bermasalah dicatat secara eksplisit, tidak diasumsikan lengkap.
- Gold pilot tetap terbatas pada kebutuhan yang disepakati dan lulus review bisnis serta kualitas sebelum dinyatakan siap konsumsi.

## 6. Design System & UI

**UI Scope**: Tidak ada antarmuka pengguna, chat, atau agent yang dibangun dalam scope ETL/lakehouse ini.

**Component Library**: Tidak berlaku — tidak ada UI dalam scope.

## 7. Security, Access & Audit

- Terapkan prinsip least privilege pada akses sumber, penyimpanan per lapisan, operasi pipeline, dan konsumen; konsumen pilot hanya memperoleh akses read-only ke Gold yang disetujui.
- Akses sumber, penyimpanan kredensial/rahasia, identitas workload, enkripsi, segmentasi jaringan, klasifikasi/retensi, dan pengelolaan akun harus mengikuti kebijakan on-prem organisasi yang akan dikonfirmasi; detail produk dan mekanisme belum dipilih.
- Catat audit akses dan perubahan terhadap konfigurasi pipeline, aturan kualitas, definisi KPI, persetujuan, publikasi Gold, serta status batch. Tetapkan pemilik, retensi, dan prosedur review audit pada discovery.
- Akses produksi memerlukan approval pemilik data/admin yang berwenang. Jangan menaruh kredensial di file plan, kode, atau data lineage.
- Persetujuan KPI merupakan kontrol tata kelola yang wajib, terpisah dari persetujuan akses teknis dan harus dapat ditelusuri.

## 8. Risks, Unknowns & Decisions

**Risks**:
- Sumber, skema, pemilik, akses, dan cakupan satu tahun belum dipetakan; integrasi atau historisasi dapat tertunda atau tidak lengkap.
- Definisi PA/MTTR/MTBF dan metrik pilot belum disahkan; perbedaan rumus dapat menghasilkan kesimpulan yang tidak sebanding.
- Identitas nomor unit dan kardinalitas hierarki aset belum tervalidasi; join yang salah dapat menggandakan atau salah mengaitkan data.
- Keterlambatan sumber, kualitas buruk, atau jadwal sore yang belum ditetapkan dapat menunda refresh dan membuat data Gold tidak mutakhir.
- Volume, retensi, kapasitas infrastruktur on-prem, kebutuhan pemulihan, serta kemampuan tim belum diketahui sehingga estimasi biaya/kapasitas dan pilihan teknologi belum dapat dibuat.
- Konsumen LLM dapat melebih-lebihkan hubungan sebab-akibat. Label hipotesis, bukti terhubung, batasan data, dan review manusia diperlukan.
- Kebijakan keamanan, klasifikasi, approval akses, audit, dan aturan pemakaian data internal belum dikonfirmasi.

**Open decisions**:
- Inventaris, pemilik, izin, metode koneksi, tabel/file, jadwal kesiapan, volume, dan cakupan historis untuk setiap sumber.
- Definisi operasional KPI dan indikator penurunan kualitas; persetujuan admin/unit head serta proses perubahan definisi.
- Jam refresh kedua, zona waktu, SLA, keterlambatan maksimum, kalender, dan kriteria validasi/publikasi.
- Definisi nomor unit dan hierarki aset termasuk relasi prime mover, trailer/vessel, tyre.
- Klasifikasi dan retensi data, kebijakan audit, mekanisme autentikasi/otorisasi, approval akses, dan batas konsumsi read-only.
- Arsitektur fisik on-prem, konektor, produk, skema, format, orkestrasi, kapasitas, monitoring, backup/recovery, dan apakah opsi cloud akan dievaluasi setelah pilot.

**Planning guardrail**: Jangan mengunci pilihan teknologi atau menganggap sumber, KPI, akses, historisasi, maupun relasi aset telah tervalidasi sampai discovery dan persetujuan pemilik yang relevan selesai.
