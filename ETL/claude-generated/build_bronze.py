#!/usr/bin/env python3
"""
build_bronze.py — Bronze layer ingestion (Plant Admo Data Lakehouse)

Tanggung jawab script ini HANYA satu: memindahkan isi file Excel sumber
ke Bronze layer apa adanya (raw), lengkap dengan metadata lineage, tanpa
keputusan bisnis apa pun (tidak ada deteksi header, tidak ada pemilihan
sheet "yang penting", tidak ada type-casting). Keputusan semacam itu
didorong ke Silver layer setelah aturan transformasi disahkan
(lihat project-plan.md bagian Discovery & Approval).

Kenapa begini:
- File .xlsx dibaca LANGSUNG (lewat openpyxl), tidak dikonversi manual ke
  CSV dulu — konversi manual menambah langkah rawan error dan bisa
  menghilangkan info (nama sheet, hilangnya leading zero, dsb).
- Setiap sheet dalam workbook diingest apa adanya (semua sheet, bukan
  cuma yang "kelihatan penting") karena workbook sumber di project ini
  sangat tidak seragam (template, catatan, chart, sheet per-tanggal,
  dsb) dan memilah mana yang relevan adalah keputusan discovery/Silver,
  bukan Bronze.
- Semua nilai sel disimpan sebagai string. Ini sengaja: banyak workbook
  sumber punya header tidak di baris pertama, tanggal dicampur dengan
  angka, kolom kosong di tengah, dsb. Memaksakan tipe data di sini
  berisiko salah cast secara diam-diam. Parsing tipe yang benar adalah
  tugas Silver, setelah skema per-sumber disepakati.
- Script ini TIDAK membungkus dirinya sendiri dalam DAG/orchestrator.
  Ia adalah satu unit kerja yang bisa dipanggil oleh scheduler apa pun
  (cron, Windows Task Scheduler, Airflow task, Dagster op, dst) — pilihan
  orchestrator adalah keputusan terpisah yang belum dikunci.

Output per file sumber:
  <bronze_dir>/<source_name>/<business_period>/<nama_sheet>.parquet
  <bronze_dir>/_manifest/bronze_manifest.jsonl   (audit trail / lineage)

Contoh pemakaian:
  python build_bronze.py --input-dir ./sumber --bronze-dir ./lakehouse/bronze

Dependency: pandas, openpyxl, pyarrow
  pip install pandas openpyxl pyarrow
"""

from __future__ import annotations

import argparse
import hashlib
import json
import logging
import re
import sys
import uuid
import warnings
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

import openpyxl
import pandas as pd
from openpyxl.chartsheet.chartsheet import Chartsheet

LOG = logging.getLogger("build_bronze")

# Workbook sumber banyak memakai fitur Excel yang tidak didukung penuh oleh
# openpyxl (mis. conditional formatting tertentu). Ini tidak memengaruhi
# data sel yang dibaca, hanya noise di log, jadi diredam secara spesifik
# (bukan blanket-suppress semua UserWarning).
warnings.filterwarnings(
    "ignore",
    message="Conditional Formatting extension is not supported",
    category=UserWarning,
)


# ---------------------------------------------------------------------------
# 1. Pengenalan sumber dari nama file
#
#    Dasar pola nama file di bawah diambil dari file yang sudah dibagikan
#    di project ini. Belum ada file baru yang muncul -> jatuh ke
#    "unknown_<nama_file>" (tetap diingest, hanya diberi warning) supaya
#    pipeline tidak berhenti total hanya karena ada satu file yang polanya
#    belum dikenali.
# ---------------------------------------------------------------------------

INDONESIAN_MONTHS = {
    "januari": "01", "februari": "02", "maret": "03", "april": "04",
    "mei": "05", "juni": "06", "juli": "07", "agustus": "08",
    "september": "09", "oktober": "10", "november": "11", "desember": "12",
}

SOURCE_PATTERNS: list[tuple[re.Pattern, str]] = [
    (re.compile(r"^\d{1,2}_+Population_Prime_Mover_(?P<month>[A-Za-z]+)_(?P<year>\d{4})$", re.I),
     "population_prime_mover"),
    (re.compile(r"^(?P<yyyymm>\d{6})_HM_Monitoring$", re.I), "hm_monitoring"),
    (re.compile(r"^(?P<yyyymm>\d{6})_Dailly_Planning_PM$", re.I), "daily_planning_pm"),
    (re.compile(r"^(?P<yyyymm>\d{6})_BACKLOG$", re.I), "backlog"),
    (re.compile(r"^(?P<yyyymmdd>\d{8})_Daily_Breakdown_Reconsile_Plant$", re.I), "daily_breakdown_reconcile_plant"),
]


def identify_source(filename: str) -> tuple[str, str]:
    """Kembalikan (source_name, business_period) dari nama file.

    business_period dinormalisasi ke 'YYYY-MM' atau 'YYYY-MM-DD'.
    File yang polanya tidak dikenali tetap diingest di bawah
    'unknown_<stem>' / period 'unknown' (bukan di-skip), supaya tidak ada
    data yang diam-diam hilang hanya karena nama file berubah.
    """
    stem = Path(filename).stem
    for pattern, source_name in SOURCE_PATTERNS:
        m = pattern.match(stem)
        if not m:
            continue
        gd = m.groupdict()
        if "month" in gd and "year" in gd:
            month_num = INDONESIAN_MONTHS.get(gd["month"].lower())
            period = f"{gd['year']}-{month_num}" if month_num else f"{gd['year']}-unknown"
        elif "yyyymm" in gd:
            period = f"{gd['yyyymm'][:4]}-{gd['yyyymm'][4:6]}"
        elif "yyyymmdd" in gd:
            v = gd["yyyymmdd"]
            period = f"{v[:4]}-{v[4:6]}-{v[6:8]}"
        else:  # pragma: no cover - semua pola di atas punya salah satu group
            period = "unknown"
        return source_name, period

    LOG.warning("Pola nama file tidak dikenali (akan tetap diingest sebagai 'unknown'): %s", filename)
    fallback_name = re.sub(r"[^a-zA-Z0-9]+", "_", stem).strip("_").lower()
    return f"unknown_{fallback_name}", "unknown"


# ---------------------------------------------------------------------------
# 2. Pembacaan sheet mentah
# ---------------------------------------------------------------------------

def excel_col_letter(idx0: int) -> str:
    """Index kolom 0-based -> huruf kolom Excel (0 -> 'A', 26 -> 'AA')."""
    idx = idx0 + 1
    letters = ""
    while idx > 0:
        idx, rem = divmod(idx - 1, 26)
        letters = chr(65 + rem) + letters
    return letters


def sheet_to_raw_dataframe(ws) -> pd.DataFrame:
    """Baca satu worksheet apa adanya, tanpa asumsi baris header.

    Semua nilai dikonversi ke string ("" untuk sel kosong) supaya tidak
    ada type-casting diam-diam di tahap Bronze. Nomor baris Excel asli
    disimpan di _bronze_row_number untuk ketertelusuran (lineage).
    """
    rows = list(ws.iter_rows(values_only=True))
    if not rows:
        return pd.DataFrame()

    max_cols = max(len(r) for r in rows)
    col_names = [excel_col_letter(i) for i in range(max_cols)]

    records = []
    for row_idx, row in enumerate(rows, start=1):
        padded = list(row) + [None] * (max_cols - len(row))
        record = {"_bronze_row_number": row_idx}
        for col_name, value in zip(col_names, padded):
            record[col_name] = "" if value is None else str(value)
        records.append(record)
    return pd.DataFrame.from_records(records)


def sanitize_name(name: str) -> str:
    cleaned = re.sub(r"[^\w\-]+", "_", name.strip())
    return cleaned.strip("_").lower() or "sheet"


def sha256_file(path: Path, chunk_size: int = 1 << 20) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(chunk_size), b""):
            h.update(chunk)
    return h.hexdigest()


# ---------------------------------------------------------------------------
# 3. Hasil per-sheet / per-file + manifest (audit trail / lineage)
# ---------------------------------------------------------------------------

@dataclass
class SheetResult:
    sheet_name: str
    status: str  # "ok" | "empty" | "error"
    n_rows: int = 0
    n_cols: int = 0
    output_path: Optional[str] = None
    error: Optional[str] = None


@dataclass
class FileResult:
    source_file: str
    source_name: str
    business_period: str
    file_hash: str
    batch_id: str
    ingested_at: str
    status: str = "ok"  # "ok" | "partial" | "error"
    sheets: list = field(default_factory=list)


def ingest_file(path: Path, bronze_root: Path, batch_id: str, ingested_at: str) -> FileResult:
    source_name, business_period = identify_source(path.name)
    result = FileResult(
        source_file=path.name,
        source_name=source_name,
        business_period=business_period,
        file_hash=sha256_file(path),
        batch_id=batch_id,
        ingested_at=ingested_at,
    )

    try:
        wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
    except Exception as e:
        LOG.error("Gagal membuka workbook %s: %s", path.name, e)
        result.status = "error"
        result.sheets.append(SheetResult(sheet_name="<workbook>", status="error", error=str(e)))
        return result

    out_dir = bronze_root / source_name / business_period
    out_dir.mkdir(parents=True, exist_ok=True)

    any_error = False
    for sheet_name in wb.sheetnames:
        ws = wb[sheet_name]
        if isinstance(ws, Chartsheet):
            # Chart sheet tidak punya data tabular (bukan kegagalan, memang
            # tidak ada sel untuk dibaca) -> ditandai "empty", bukan "error".
            result.sheets.append(SheetResult(sheet_name=sheet_name, status="empty", error="chartsheet, tidak ada data tabular"))
            continue
        try:
            df = sheet_to_raw_dataframe(ws)
            if df.empty:
                result.sheets.append(SheetResult(sheet_name=sheet_name, status="empty"))
                continue

            # Metadata lineage — wajib ikut tiap baris, bukan cuma di manifest,
            # supaya setiap baris data tetap bisa ditelusuri ke sumbernya
            # walau file Parquet-nya dipindah/digabung di proses berikutnya.
            df.insert(0, "_bronze_source_file", path.name)
            df.insert(1, "_bronze_source_name", source_name)
            df.insert(2, "_bronze_sheet_name", sheet_name)
            df.insert(3, "_bronze_business_period", business_period)
            df.insert(4, "_bronze_batch_id", batch_id)
            df.insert(5, "_bronze_ingested_at", ingested_at)
            df.insert(6, "_bronze_file_hash", result.file_hash)

            out_file = out_dir / f"{sanitize_name(sheet_name)}.parquet"
            df.to_parquet(out_file, engine="pyarrow", index=False)

            result.sheets.append(SheetResult(
                sheet_name=sheet_name, status="ok",
                n_rows=len(df), n_cols=len(df.columns),
                output_path=str(out_file),
            ))
        except Exception as e:
            any_error = True
            LOG.error("Gagal memproses sheet '%s' di %s: %s", sheet_name, path.name, e)
            result.sheets.append(SheetResult(sheet_name=sheet_name, status="error", error=str(e)))

    wb.close()
    result.status = "partial" if any_error else "ok"
    return result


def append_manifest(manifest_path: Path, result: FileResult) -> None:
    record = {
        "batch_id": result.batch_id,
        "ingested_at": result.ingested_at,
        "source_file": result.source_file,
        "source_name": result.source_name,
        "business_period": result.business_period,
        "file_hash": result.file_hash,
        "status": result.status,
        "sheets": [
            {
                "sheet_name": s.sheet_name, "status": s.status,
                "n_rows": s.n_rows, "n_cols": s.n_cols,
                "output_path": s.output_path, "error": s.error,
            }
            for s in result.sheets
        ],
    }
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    with open(manifest_path, "a", encoding="utf-8") as f:
        f.write(json.dumps(record, ensure_ascii=False) + "\n")


def already_ingested_ok(manifest_path: Path, file_hash: str) -> bool:
    """True jika file_hash yang sama pernah sukses (status ok) sebelumnya.

    Ini pengecekan idempotensi paling dasar berbasis manifest; cukup untuk
    menghindari ingest ulang file yang isinya sama persis. Kebijakan
    retry/backfill yang lebih lengkap menunggu discovery (lihat
    project-plan.md bagian Risks & Open Decisions).
    """
    if not manifest_path.exists():
        return False
    with open(manifest_path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            if rec.get("file_hash") == file_hash and rec.get("status") == "ok":
                return True
    return False


# ---------------------------------------------------------------------------
# 4. CLI
# ---------------------------------------------------------------------------

def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--input-dir", required=True, type=Path, help="Folder berisi file .xlsx sumber")
    parser.add_argument("--bronze-dir", required=True, type=Path, help="Folder root Bronze layer (output)")
    parser.add_argument("--pattern", default="*.xlsx", help="Glob pattern file sumber (default: *.xlsx)")
    parser.add_argument("--force", action="store_true", help="Ingest ulang walau file_hash sudah pernah sukses")
    parser.add_argument("--log-level", default="INFO")
    args = parser.parse_args(argv)

    logging.basicConfig(level=args.log_level, format="%(asctime)s %(levelname)s %(name)s: %(message)s")

    input_files = sorted(args.input_dir.glob(args.pattern))
    if not input_files:
        LOG.warning("Tidak ada file ditemukan di %s dengan pola %s", args.input_dir, args.pattern)
        return 0

    batch_id = str(uuid.uuid4())
    ingested_at = datetime.now(timezone.utc).isoformat()
    manifest_path = args.bronze_dir / "_manifest" / "bronze_manifest.jsonl"

    counts = {"ok": 0, "partial": 0, "error": 0, "skipped": 0}

    for path in input_files:
        file_hash = sha256_file(path)
        if not args.force and already_ingested_ok(manifest_path, file_hash):
            LOG.info("Lewati %s (hash sama sudah pernah berhasil diingest)", path.name)
            counts["skipped"] += 1
            continue

        LOG.info("Ingest %s ...", path.name)
        result = ingest_file(path, args.bronze_dir, batch_id, ingested_at)
        append_manifest(manifest_path, result)
        counts[result.status] = counts.get(result.status, 0) + 1

        n_ok = sum(1 for s in result.sheets if s.status == "ok")
        n_err = sum(1 for s in result.sheets if s.status == "error")
        LOG.info("Selesai %s -> status=%s, sheet_ok=%d, sheet_error=%d",
                  path.name, result.status, n_ok, n_err)

    LOG.info(
        "Batch %s selesai: ok=%d partial=%d error=%d skipped=%d (total file=%d). Manifest: %s",
        batch_id, counts["ok"], counts["partial"], counts["error"], counts["skipped"],
        len(input_files), manifest_path,
    )

    return 1 if counts["error"] else 0


if __name__ == "__main__":
    sys.exit(main())