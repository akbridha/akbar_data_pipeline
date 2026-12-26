#!/usr/bin/env python3
"""
pdf_extractor.py
================

Utilitas umum untuk mengekstrak TEKS, TABEL, dan METADATA dari satu atau
banyak file PDF sekaligus.

Cara pakai
----------
    python pdf_extractor.py <input> [-o OUTPUT_DIR] [--no-text] [--no-tables] [--no-metadata]

    <input>  : path ke satu file .pdf, ATAU path ke folder berisi banyak file .pdf

Contoh
------
    # Satu file
    python pdf_extractor.py laporan.pdf -o hasil_ekstraksi

    # Semua PDF dalam satu folder, tanpa ekstraksi metadata
    python pdf_extractor.py ./folder_pdf -o hasil_ekstraksi --no-metadata

Output
------
Untuk tiap file "nama.pdf" yang diproses, akan dihasilkan (sesuai opsi aktif):
    nama_text.txt           -> teks penuh, dipisah per halaman
    nama_table{n}_p{p}.csv  -> setiap tabel yang terdeteksi (n = urutan tabel,
                                p = nomor halaman asal)
    nama_metadata.json      -> metadata dokumen (judul, penulis, jumlah halaman, dst.)

Juga akan dibuat extraction_summary.json di folder output, berisi ringkasan
status (berhasil/gagal) untuk setiap file yang diproses -- berguna sebagai
jejak (lineage) sederhana bila skrip ini dipakai di dalam pipeline ETL.

Dependensi
----------
    pip install pdfplumber pypdf --break-system-packages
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


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger("pdf_extractor")


def find_pdf_files(input_path: Path) -> list[Path]:
    """Mengembalikan daftar file PDF dari sebuah file tunggal atau folder."""
    if input_path.is_file():
        if input_path.suffix.lower() != ".pdf":
            raise ValueError(f"{input_path} bukan file PDF (.pdf).")
        return [input_path]
    if input_path.is_dir():
        files = sorted(input_path.glob("*.pdf"))
        if not files:
            raise FileNotFoundError(f"Tidak ada file .pdf di dalam folder: {input_path}")
        return files
    raise FileNotFoundError(f"Path tidak ditemukan: {input_path}")


def extract_text(pdf_path: Path, output_dir: Path) -> Path:
    """Mengekstrak teks dari semua halaman, dipisah dengan penanda halaman."""
    out_file = output_dir / f"{pdf_path.stem}_text.txt"
    parts = []
    with pdfplumber.open(pdf_path) as pdf:
        for page_num, page in enumerate(pdf.pages, start=1):
            text = page.extract_text() or ""
            parts.append(f"--- Halaman {page_num} ---")
            parts.append(text)
    out_file.write_text("\n".join(parts), encoding="utf-8")
    logger.info("Teks disimpan -> %s", out_file.name)
    return out_file


def extract_tables(pdf_path: Path, output_dir: Path) -> list[Path]:
    """Mengekstrak setiap tabel yang terdeteksi per halaman menjadi file CSV terpisah."""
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


def process_pdf(pdf_path: Path, output_dir: Path, do_text: bool, do_tables: bool, do_metadata: bool) -> dict:
    """Memproses satu file PDF dan mengembalikan ringkasan hasil/errornya."""
    result = {
        "source_file": str(pdf_path),
        "status": "ok",
        "text_file": None,
        "table_files": [],
        "metadata_file": None,
        "error": None,
    }
    try:
        if do_text:
            result["text_file"] = str(extract_text(pdf_path, output_dir))
        if do_tables:
            result["table_files"] = [str(p) for p in extract_tables(pdf_path, output_dir)]
        if do_metadata:
            result["metadata_file"] = str(extract_metadata(pdf_path, output_dir))
    except Exception as exc:  # noqa: BLE001 - kita ingin menangkap semua error per file
        logger.error("Gagal memproses %s: %s", pdf_path.name, exc)
        result["status"] = "error"
        result["error"] = str(exc)
    return result


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Ekstraksi teks, tabel, dan metadata dari satu atau banyak file PDF."
    )
    parser.add_argument("input", help="File .pdf tunggal, atau folder berisi banyak file .pdf")
    parser.add_argument("-o", "--output", default="pdf_extracted", help="Folder output (default: pdf_extracted)")
    parser.add_argument("--no-text", action="store_true", help="Lewati ekstraksi teks")
    parser.add_argument("--no-tables", action="store_true", help="Lewati ekstraksi tabel")
    parser.add_argument("--no-metadata", action="store_true", help="Lewati ekstraksi metadata")
    args = parser.parse_args()

    if pdfplumber is None:
        logger.error("Library 'pdfplumber' belum terpasang. Jalankan: pip install pdfplumber")
        sys.exit(1)
    if PdfReader is None and not args.no_metadata:
        logger.error("Library 'pypdf' belum terpasang. Jalankan: pip install pypdf (atau pakai --no-metadata)")
        sys.exit(1)

    input_path = Path(args.input)
    output_dir = Path(args.output)
    output_dir.mkdir(parents=True, exist_ok=True)

    try:
        pdf_files = find_pdf_files(input_path)
    except (FileNotFoundError, ValueError) as exc:
        logger.error(str(exc))
        sys.exit(1)

    logger.info("Ditemukan %d file PDF untuk diproses.", len(pdf_files))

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
            )
        )

    summary_file = output_dir / "extraction_summary.json"
    summary_file.write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")

    ok = sum(1 for r in summary if r["status"] == "ok")
    failed = len(summary) - ok
    logger.info(
        "Selesai. Berhasil: %d, Gagal: %d. Ringkasan: %s, Folder output: %s",
        ok, failed, summary_file.name, output_dir.resolve(),
    )

    if failed:
        sys.exit(2)


if __name__ == "__main__":
    main()