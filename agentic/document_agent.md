
Rencana menambahkan kemampuan agent, dari analitik agent menjadi 'analitic & document agent'


Decoument agent Cara kerja intinya :


Ekstraksi: ambil teks dari tiap file — PDF (teks langsung atau OCR kalau hasil scan), Word, Excel.
Pengayaan metadata: nama file saja sering tidak cukup deskriptif, jadi tiap file perlu metadata — kategori, unit/alat terkait, judul resmi prosedur, nomor revisi, tanggal berlaku.
Index pencarian: ubah teks jadi embedding (vektor makna) + simpan di vector store, supaya pertanyaan bebas bahasa ("keperluan saya mau isolasi energi sebelum kerja di ketinggian, mana formnya?") bisa dicocokkan ke dokumen walau kata-katanya tidak identik.
Retrieval + jawaban: saat ada pertanyaan, sistem cari top-N dokumen paling mirip, lalu agent (LLM lokal) merangkum/menunjuk file + path/link-nya ke pengguna.

Ini pola RAG (Retrieval-Augmented Generation) yang standar untuk use case "tanya lalu ambil dokumen", bukan "tanya lalu hitung angka".

Prototype 3 hari (ringan, lokal, tanpa infrastruktur baru)

Hari 1 — Inventarisasi & ekstraksi teks

Kumpulkan semua file prosedur & form (PDF + Word + Excel) ke satu folder kerja.
Build skrip ekstraksi:
PDF teks → pdfplumber / PyPDF2
PDF hasil scan (banyak prosedur pabrik begini) → OCR dengan Tesseract (via pytesseract)
Word → python-docx
Excel (form berbasis sel) → openpyxl, ambil label/teks sel + nama sheet
Hasil: tabel katalog sederhana (nama file, path, jenis dokumen, isi teks hasil ekstraksi, jumlah halaman).
Penting: untuk form yang isinya cuma field kosong tanpa narasi (misal form checklist), teks ekstraksi akan tipis — di sinilah metadata manual (judul, kategori, kata kunci) jadi krusial, bukan hanya teks mentah.

Hari 2 — Chunking, embedding, index

Pecah teks panjang jadi potongan (chunk) ~300–500 kata per potongan, supaya pencarian presisi ke bagian relevan, bukan seluruh dokumen.
Generate embedding pakai model embedding lokal via Ollama (nomic-embed-text atau mxbai-embed-large — ringan, jalan di CPU, cocok dengan setup Ollama yang sudah ada).
Simpan ke vector store ringan untuk prototype: ChromaDB atau SQLite + sqlite-vec — keduanya embedded, tidak butuh server terpisah, gampang dibongkar-pasang dalam 3 hari.
Tambahkan juga pencarian kata kunci sederhana (BM25 / full-text search) sebagai pelengkap, karena nama form/nomor dokumen sering harus match persis, bukan "mirip makna".

Hari 3 — Hubungkan ke agent & uji

Alur: pertanyaan user → embed query → cari top-5 kandidat (gabungan vector + keyword) → serahkan ke Qwen3:1.7b dengan konteks "berikut kandidat dokumen, pilih yang paling relevan dan sebutkan nama file + lokasinya" → agent balas dengan nama file, path, dan ringkasan singkat kenapa itu relevan.
Uji dengan 10–15 pertanyaan realistis (pakai bahasa orang lapangan, bukan judul resmi dokumen) untuk cek recall.
Perbaiki metadata/kategori untuk dokumen yang sering gagal ditemukan.

Output prototype: tool pencarian lokal (CLI atau chat sederhana) yang bisa dites internal, murni untuk membuktikan konsep — belum untuk produksi.

Idealnya untuk jangka panjang

Beberapa hal dari prototype di atas tidak aman kalau langsung dipakai produksi untuk dokumen prosedur — risiko terbesarnya adalah agent menyarankan revisi prosedur yang sudah kedaluwarsa. Jadi untuk jangka panjang:

Perlakukan dokumen sebagai sumber data baru di lakehouse, konsisten dengan pola Bronze/Silver/Gold yang sudah disepakati di project plan:
Bronze: salinan file asli + metadata asal (nama file, waktu ingest, lokasi sumber).
Silver: teks terekstraksi (dengan OCR tervalidasi), ter-chunk, dideduplikasi, dan dipetakan ke metadata resmi — nomor dokumen, judul, kategori, unit/section terkait, nomor revisi, tanggal berlaku, status (aktif/kedaluwarsa), pemilik/approver.
Gold: index pencarian terkurasi — hanya dokumen versi aktif yang diindeks untuk retrieval; versi lama tetap disimpan untuk audit tapi ditandai non-aktif dan tidak disarankan ke pengguna.
Tata kelola versi & kedaluwarsa (document control): saat revisi baru diunggah, versi lama otomatis non-aktif dari index pencarian — ini wajib untuk dokumen prosedur keselamatan/kerja, karena menyarankan form/SOP yang sudah tidak berlaku adalah risiko kepatuhan, bukan sekadar masalah UX.
Vector store produksi yang mendukung hybrid search (vector + keyword) dan reranking — misalnya pgvector, Qdrant, atau Azure AI Search kalau nanti opsi cloud dievaluasi; tapi untuk on-prem, pgvector di atas PostgreSQL cukup matang dan ringan dioperasikan.
Lineage & jawaban yang bisa ditelusuri — selaras dengan prinsip yang sudah ditetapkan untuk Gold data lain: setiap jawaban agent menyertakan nama file, nomor revisi, dan tanggal berlaku, bukan cuma "ini filenya" tanpa konteks versi.
Kontrol akses: sebagian prosedur/form mungkin terbatas (misal terkait keselamatan kritis atau rahasia operasional) — index dan retrieval harus menghormati hak akses pengguna, bukan expose semua dokumen ke semua orang.
Feedback loop: log pertanyaan dan dokumen yang akhirnya dibuka/dipakai pengguna, untuk terus memperbaiki relevansi pencarian dari waktu ke waktu — terutama karena istilah yang dipakai orang lapangan sering beda dari judul resmi dokumen.
Proses pengajuan dokumen baru/revisi terintegrasi dengan alur persetujuan (mirip proses persetujuan definisi KPI yang sudah dirancang) — supaya index selalu mencerminkan dokumen yang sudah disahkan, bukan draft.