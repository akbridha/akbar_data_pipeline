#!/usr/bin/env python3
"""
pdf_extractor.py
================

Utilitas umum untuk mengekstrak TEKS, TABEL, dan METADATA dari satu atau
banyak file PDF sekaligus -- termasuk file PDF hasil SCAN (tanpa lapisan
teks) dan file yang diberi nama ".pdf" tapi sebenarnya bukan PDF asli.

Dua kondisi ini ditemukan saat skrip diuji terhadap contoh dokumen nyata
(form, INK, SOP) di proyek ini, sehingga ditangani secara eksplisit:

1. PDF hasil SCAN / foto (tidak ada lapisan teks sama sekali)
   -> otomatis di-OCR per halaman memakai Tesseract (default bahasa:
      Indonesia + Inggris). Bisa dimatikan dengan --no-ocr.

2. File ".pdf" yang isinya sebenarnya teks biasa (bukan PDF biner asli --
   dicek dari 5 byte pertama file, PDF asli selalu diawali "%PDF-")
   -> dibaca langsung sebagai teks apa adanya dan tetap dihasilkan file
      "_text.txt", alih-alih dianggap error. Statusnya ditandai
      "non_pdf_text_passthrough" di ringkasan.

Cara pakai
----------
    python pdf_extractor.py <input> [opsi]

    <input>  : path ke satu file .pdf, ATAU path ke folder berisi banyak file .pdf

Opsi utama
----------
    -o, --output DIR       Folder output (default: pdf_extracted)
    --no-text               Lewati ekstraksi teks
    --no-tables             Lewati ekstraksi tabel
    --no-metadata           Lewati ekstraksi metadata
    --no-ocr                Matikan OCR untuk halaman tanpa teks (lebih cepat,
                             tapi halaman hasil scan akan kosong)
    --ocr-lang KODE         Bahasa Tesseract, default "ind+eng"
    --ocr-dpi N             Resolusi render halaman untuk OCR, default 300
    --ocr-min-chars N       Ambang jumlah karakter: di bawah ini halaman
                             dianggap "tanpa teks" dan akan di-OCR (default 20)

Contoh
------
    # Satu file
    python pdf_extractor.py laporan.pdf -o hasil_ekstraksi

    # Semua PDF dalam satu folder, OCR dimatikan
    python pdf_extractor.py ./folder_pdf -o hasil_ekstraksi --no-ocr

Output (per file "nama.pdf", sesuai opsi aktif)
------------------------------------------------
    nama_text.txt           -> teks penuh, dipisah per halaman. Halaman yang
                                teksnya didapat lewat OCR ditandai "(OCR)".
    nama_table{n}_p{p}.csv  -> setiap tabel yang terdeteksi lewat lapisan PDF
                                asli (OCR tidak menghasilkan tabel terstruktur)
    nama_metadata.json      -> metadata dokumen (judul, penulis, jumlah
                                halaman, dst.)

Juga dihasilkan extraction_summary.json di folder output: ringkasan status
tiap file (ok / non_pdf_text_passthrough / error), halaman mana saja yang
di-OCR, dan pesan error bila ada -- berguna sebagai jejak (lineage) sederhana
bila skrip ini dipakai di dalam pipeline ETL.

Dependensi
----------
    Wajib   : pip install pdfplumber pypdf --break-system-packages
    Untuk OCR (opsional tapi direkomendasikan untuk dokumen hasil scan):
              pip install pytesseract pdf2image pillow --break-system-packages
              + aplikasi sistem: tesseract-ocr, tesseract-ocr-ind, poppler-utils
              (mis. apt-get install -y tesseract-ocr tesseract-ocr-ind poppler-utils)
"""

import argparse
import csv
import json
import logging
import sys
from datetime import datetime, timezone
from pathlib import Path

try:
    import pdfplumber
except ImportError:
    pdfplumber = None

try:
    from pypdf import PdfReader
except ImportError:
    PdfReader = None

try:
    import pytesseract
    from pdf2image import convert_from_path
    OCR_AVAILABLE = True
except ImportError:
    OCR_AVAILABLE = False


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger("pdf_extractor")

PDF_MAGIC = b"%PDF-"


def find_pdf_files(input_path: Path) -> list[Path]:
    """Mengembalikan daftar file berakhiran .pdf dari sebuah file tunggal atau folder.

    Catatan: file dicari berdasarkan EKSTENSI ".pdf", bukan isi filenya --
    karena di proyek ini ditemukan file ".pdf" yang isinya teks biasa.
    Pengecekan apakah isinya benar-benar PDF biner dilakukan di is_real_pdf().
    """
    if input_path.is_file():
        if input_path.suffix.lower() != ".pdf":
            raise ValueError(f"{input_path} bukan file berekstensi .pdf.")
        return [input_path]
    if input_path.is_dir():
        files = sorted(input_path.glob("*.pdf"))
        if not files:
            raise FileNotFoundError(f"Tidak ada file .pdf di dalam folder: {input_path}")
        return files
    raise FileNotFoundError(f"Path tidak ditemukan: {input_path}")


def is_real_pdf(pdf_path: Path) -> bool:
    """PDF asli selalu diawali byte '%PDF-'. Dipakai untuk mendeteksi file
    yang diberi ekstensi .pdf padahal isinya teks biasa / format lain."""
    try:
        with pdf_path.open("rb") as f:
            return f.read(len(PDF_MAGIC)) == PDF_MAGIC
    except OSError:
        return False


def handle_non_pdf_passthrough(pdf_path: Path, output_dir: Path) -> dict:
    """Menangani file ber-ekstensi .pdf yang ternyata bukan PDF biner asli:
    coba baca sebagai teks apa adanya dan simpan sebagai *_text.txt, supaya
    isinya tetap bisa dipakai alih-alih hanya dicatat sebagai error."""
    result = {
        "source_file": str(pdf_path),
        "status": "non_pdf_text_passthrough",
        "text_file": None,
        "table_files": [],
        "metadata_file": None,
        "ocr_pages": [],
        "error": None,
    }
    try:
        raw = pdf_path.read_bytes()
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        try:
            text = raw.decode("latin-1")
        except Exception as exc:  # noqa: BLE001
            result["status"] = "error"
            result["error"] = f"File bukan PDF biner asli, dan juga gagal dibaca sebagai teks: {exc}"
            logger.error("%s: %s", pdf_path.name, result["error"])
            return result
    out_file = output_dir / f"{pdf_path.stem}_text.txt"
    out_file.write_text(text, encoding="utf-8")
    result["text_file"] = str(out_file)
    logger.warning(
        "%s bukan PDF biner asli (tidak diawali '%%PDF-'). Isinya diperlakukan "
        "sebagai teks biasa dan disalin ke %s.",
        pdf_path.name, out_file.name,
    )
    return result


def ocr_page(pdf_path: Path, page_num: int, lang: str, dpi: int) -> str:
    """Me-render satu halaman PDF menjadi gambar lalu menjalankan OCR di atasnya.
    Dipakai hanya untuk halaman yang tidak punya lapisan teks (hasil scan/foto)."""
    images = convert_from_path(str(pdf_path), dpi=dpi, first_page=page_num, last_page=page_num)
    if not images:
        return ""
    return pytesseract.image_to_string(images[0], lang=lang)


def extract_text(
    pdf_path: Path,
    output_dir: Path,
    use_ocr: bool,
    ocr_lang: str,
    ocr_dpi: int,
    ocr_min_chars: int,
) -> tuple[Path, list[int]]:
    """Mengekstrak teks dari semua halaman. Halaman yang lapisan teksnya
    kosong/sangat sedikit (indikasi hasil scan) akan di-OCR jika use_ocr=True.
    Mengembalikan path file teks dan daftar nomor halaman yang di-OCR."""
    out_file = output_dir / f"{pdf_path.stem}_text.txt"
    parts = []
    ocr_pages = []
    with pdfplumber.open(pdf_path) as pdf:
        for page_num, page in enumerate(pdf.pages, start=1):
            text = (page.extract_text() or "").strip()
            if len(text) < ocr_min_chars and use_ocr:
                if not OCR_AVAILABLE:
                    logger.warning(
                        "Halaman %d di %s tampak tanpa teks (kemungkinan hasil scan), "
                        "tapi library OCR (pytesseract/pdf2image) belum terpasang.",
                        page_num, pdf_path.name,
                    )
                else:
                    try:
                        ocr_text = ocr_page(pdf_path, page_num, ocr_lang, ocr_dpi).strip()
                        if ocr_text:
                            text = ocr_text
                            ocr_pages.append(page_num)
                    except Exception as exc:  # noqa: BLE001
                        logger.warning("OCR gagal di halaman %d (%s): %s", page_num, pdf_path.name, exc)
            marker = f"--- Halaman {page_num}{' (OCR)' if page_num in ocr_pages else ''} ---"
            parts.append(marker)
            parts.append(text)
    out_file.write_text("\n".join(parts), encoding="utf-8")
    if ocr_pages:
        logger.info("Teks disimpan -> %s (halaman %s via OCR)", out_file.name, ocr_pages)
    else:
        logger.info("Teks disimpan -> %s", out_file.name)
    return out_file, ocr_pages


def extract_tables(pdf_path: Path, output_dir: Path) -> list[Path]:
    """Mengekstrak tabel per halaman dari lapisan PDF asli menjadi CSV terpisah.
    Catatan: ini hanya berfungsi untuk tabel yang terdeteksi dari struktur PDF
    asli -- halaman hasil OCR tidak menghasilkan tabel terstruktur."""
    saved_files = []
    with pdfplumber.open(pdf_path) as pdf:
        table_index = 0
        for page_num, page in enumerate(pdf.pages, start=1):
            for table in page.extract_tables():
                if not table:
                    continue
                table_index += 1
                out_file = output_dir / f"{pdf_path.stem}_table{table_index}_p{page_num}.csv"
                with out_file.open("w", newline="", encoding="utf-8") as f:
                    csv.writer(f).writerows(table)
                saved_files.append(out_file)
                logger.info("Tabel disimpan -> %s", out_file.name)
    if not saved_files:
        logger.info("Tidak ada tabel terdeteksi di %s", pdf_path.name)
    return saved_files


def extract_metadata(pdf_path: Path, output_dir: Path) -> Path:
    """Mengekstrak metadata dokumen (judul, penulis, jumlah halaman, dll.) ke JSON."""
    reader = PdfReader(str(pdf_path))
    meta = reader.metadata or {}
    data = {
        "source_file": pdf_path.name,
        "page_count": len(reader.pages),
        "title": meta.title if meta else None,
        "author": meta.author if meta else None,
        "subject": meta.subject if meta else None,
        "creator": meta.creator if meta else None,
        "extracted_at_utc": datetime.now(timezone.utc).isoformat(),
    }
    out_file = output_dir / f"{pdf_path.stem}_metadata.json"
    out_file.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")
    logger.info("Metadata disimpan -> %s", out_file.name)
    return out_file


def process_pdf(
    pdf_path: Path,
    output_dir: Path,
    do_text: bool,
    do_tables: bool,
    do_metadata: bool,
    use_ocr: bool,
    ocr_lang: str,
    ocr_dpi: int,
    ocr_min_chars: int,
) -> dict:
    """Memproses satu file dan mengembalikan ringkasan hasil/errornya.

    Jika file tidak diawali '%PDF-' (bukan PDF biner asli meski ekstensinya
    .pdf), file langsung diperlakukan sebagai teks biasa (lihat
    handle_non_pdf_passthrough) tanpa mencoba pdfplumber/pypdf sama sekali."""
    if not is_real_pdf(pdf_path):
        return handle_non_pdf_passthrough(pdf_path, output_dir)

    result = {
        "source_file": str(pdf_path),
        "status": "ok",
        "text_file": None,
        "table_files": [],
        "metadata_file": None,
        "ocr_pages": [],
        "error": None,
    }
    try:
        if do_text:
            text_file, ocr_pages = extract_text(
                pdf_path, output_dir, use_ocr, ocr_lang, ocr_dpi, ocr_min_chars
            )
            result["text_file"] = str(text_file)
            result["ocr_pages"] = ocr_pages
        if do_tables:
            result["table_files"] = [str(p) for p in extract_tables(pdf_path, output_dir)]
        if do_metadata:
            result["metadata_file"] = str(extract_metadata(pdf_path, output_dir))
    except Exception as exc:  # noqa: BLE001 - tangkap semua error per file agar file lain tetap diproses
        logger.error("Gagal memproses %s: %s", pdf_path.name, exc)
        result["status"] = "error"
        result["error"] = str(exc)
    return result


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Ekstraksi teks, tabel, dan metadata dari satu atau banyak file PDF "
                    "(termasuk PDF hasil scan via OCR, dan file .pdf yang ternyata teks biasa)."
    )
    parser.add_argument("input", help="File .pdf tunggal, atau folder berisi banyak file .pdf")
    parser.add_argument("-o", "--output", default="pdf_extracted", help="Folder output (default: pdf_extracted)")
    parser.add_argument("--no-text", action="store_true", help="Lewati ekstraksi teks")
    parser.add_argument("--no-tables", action="store_true", help="Lewati ekstraksi tabel")
    parser.add_argument("--no-metadata", action="store_true", help="Lewati ekstraksi metadata")
    parser.add_argument("--no-ocr", action="store_true", help="Matikan OCR untuk halaman tanpa teks (hasil scan)")
    parser.add_argument("--ocr-lang", default="ind+eng", help="Kode bahasa Tesseract (default: ind+eng)")
    parser.add_argument("--ocr-dpi", type=int, default=300, help="Resolusi render halaman untuk OCR (default: 300)")
    parser.add_argument(
        "--ocr-min-chars", type=int, default=20,
        help="Ambang karakter: di bawah ini halaman dianggap tanpa teks dan di-OCR (default: 20)",
    )
    args = parser.parse_args()

    if pdfplumber is None:
        logger.error("Library 'pdfplumber' belum terpasang. Jalankan: pip install pdfplumber")
        sys.exit(1)
    if PdfReader is None and not args.no_metadata:
        logger.error("Library 'pypdf' belum terpasang. Jalankan: pip install pypdf (atau pakai --no-metadata)")
        sys.exit(1)
    if not args.no_ocr and not OCR_AVAILABLE:
        logger.warning(
            "Library OCR (pytesseract/pdf2image) belum terpasang -- halaman hasil scan "
            "akan tetap kosong. Jalankan: pip install pytesseract pdf2image pillow, "
            "serta pastikan 'tesseract-ocr' dan 'poppler-utils' terpasang di sistem."
        )

    input_path = Path(args.input)
    output_dir = Path(args.output)
    output_dir.mkdir(parents=True, exist_ok=True)

    try:
        pdf_files = find_pdf_files(input_path)
    except (FileNotFoundError, ValueError) as exc:
        logger.error(str(exc))
        sys.exit(1)

    logger.info("Ditemukan %d file .pdf untuk diproses.", len(pdf_files))

    summary = []
    for pdf_file in pdf_files:
        logger.info("Memproses: %s", pdf_file.name)
        summary.append(
            process_pdf(
                pdf_file,
                output_dir,
                do_text=not args.no_text,
                do_tables=not args.no_tables,
                do_metadata=not args.no_metadata,
                use_ocr=not args.no_ocr,
                ocr_lang=args.ocr_lang,
                ocr_dpi=args.ocr_dpi,
                ocr_min_chars=args.ocr_min_chars,
            )
        )

    summary_file = output_dir / "extraction_summary.json"
    summary_file.write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")

    ok = sum(1 for r in summary if r["status"] == "ok")
    passthrough = sum(1 for r in summary if r["status"] == "non_pdf_text_passthrough")
    failed = sum(1 for r in summary if r["status"] == "error")
    logger.info(
        "Selesai. Berhasil (PDF asli): %d, Passthrough (bukan PDF asli): %d, Gagal: %d. "
        "Ringkasan: %s, Folder output: %s",
        ok, passthrough, failed, summary_file.name, output_dir.resolve(),
    )

    if failed:
        sys.exit(2)


if __name__ == "__main__":
    main()