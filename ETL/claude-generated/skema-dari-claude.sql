/* =====================================================================
   PLANT ADMO DATA LAKEHOUSE — BRONZE / SILVER / GOLD DDL  (DRAFT v0.1)
   =====================================================================
   STATUS: DRAFT untuk ditinjau. Dibuat dari isi 10 file sample yang
   sudah dibagikan (lihat requirements.json & project-plan.md):
     - 2 dari 12 rencana file "Population Prime Mover" (Juni & Desember 2026)
     - 2 bulan file "HM Monitoring" (2026-11, 2026-12)
     - 2 bulan file "Dailly Planning PM" (2026-11, 2026-12)
     - 2 bulan file "BACKLOG" (2026-11, 2026-12)
     - 2 file "Daily Breakdown Reconsile Plant" (2024-10-19, 2024-10-31)

   INI BUKAN SKEMA PRODUKSI YANG DISAHKAN. Sesuai project-plan.md Bab 8,
   hal-hal berikut MASIH TERBUKA dan TIDAK diasumsikan selesai oleh
   script ini:
     - Inventaris sumber lengkap & persetujuan pemilik data
     - Formula/definisi KPI (PA, MTTR, MTBF, dll) belum disahkan admin & unit head
     - Konsistensi nomor unit lintas sumber belum divalidasi
     - Relasi/hierarki prime mover - trailer/vessel - tyre belum divalidasi
     - Jadwal refresh, zona waktu, SLA, retensi, klasifikasi & akses belum disahkan
     - Mesin/platform database on-prem belum dipilih

   Ditulis dalam dialek PostgreSQL (portable ke mesin SQL lain seperti
   DuckDB) HANYA untuk kemudahan baca & validasi sintaks — TIDAK mengunci
   pilihan vendor/mesin.

   KONVENSI:
     - unit_code  : nomor unit apa adanya dari sumber (contoh 'HT140-0182').
                    Prefix (HT/ST/DT/WT/JK/LB/FT) TAMPAK menunjukkan
                    kategori alat, tetapi ini BELUM divalidasi -> jangan
                    dipakai untuk menyimpulkan hierarki aset.
     - Setiap tabel Bronze & Silver & Gold punya kolom lineage agar
       jawaban ke konsumen bisa menyebut sumber/file & periode data,
       sesuai project-plan.md Bab 3 & 7.
   ===================================================================== */

CREATE SCHEMA IF NOT EXISTS bronze;
CREATE SCHEMA IF NOT EXISTS silver;
CREATE SCHEMA IF NOT EXISTS gold;

/* =====================================================================
   LAPISAN BRONZE
   Satu tabel per sheet sumber yang relevan untuk 3 pertanyaan pilot.
   Tipe data dibuat longgar (TEXT untuk field yang formatnya tidak selalu
   konsisten di sumber) supaya ingest tidak gagal karena data kotor;
   pembersihan & tipe tegas dilakukan di Silver.

   Sheet yang SENGAJA TIDAK dimodelkan di Bronze pada draft ini (bukan
   berarti tidak berguna, hanya di luar scope pilot 3 pertanyaan):
     Population Prime Mover : Plan Produksi 2026, Summary Monthly,
         Summary Yearly, Sheet1/Sheet2/Sheet4 (pivot bantu), Time Frame
     HM Monitoring : HM Manual (pivot tidak terstruktur), PS Priority,
         Formulasi HM, Don't Edit, Std WH, HELPPP, Sheet1
     Dailly Planning PM : Trial, For Copy, Oil TM VolvoR2, Program
         Tambahan, PCR, FU CONMON, Chasis Number, CONMON FU, 000,
         Midlife, Clutch Cyl, FH16-4 (Manual T M), FILTER TM, CSA UNIT
     BACKLOG : Copy (subset dari 'List All Backlog'), VLOOKUP,
         daily '01'..'30' (hampir seluruh isinya overlap dengan
         'List All Backlog' + 'Part NN'; disimpan sebagai bronze.
         backlog_daily_tracking agar tidak hilang, tapi JANGAN dipakai
         sebagai sumber utama fakta backlog di Silver)
     Daily Breakdown Reconsile Plant : Breakdown/ON GOING/FINISH
         (merupakan snapshot/filter manual dari sheet 'Shift' menurut
         sheet NOTE; berpotensi duplikat -> disimpan di bronze untuk
         rekonsiliasi saja, BUKAN sumber utama fact breakdown di Silver)
   ===================================================================== */

-- ---------------------------------------------------------------------
-- Grup sumber: "Population Prime Mover" (file bulanan)
-- ---------------------------------------------------------------------

-- Sheet "IH08": ekstrak master equipment dari SAP. Ini kandidat paling
-- bersih untuk master unit (dim_unit di Silver/Gold).
CREATE TABLE bronze.equipment_master_ih08 (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'IH08',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    company_code          TEXT,
    equipment              TEXT,              -- = unit_code, contoh 'HT140-0035'
    sort_field             TEXT,
    description            TEXT,
    asset                   TEXT,
    equip_category          TEXT,              -- 'A' (prime mover?), 'C' (jocky?) - belum divalidasi
    object_type             TEXT,              -- 'HT','JK','DT', dst - belum divalidasi
    planner_group           TEXT,
    cost_center             TEXT,
    main_workctr            TEXT,
    maint_plant             TEXT,
    system_status           TEXT,
    user_status             TEXT,
    functional_loc          TEXT,
    model_number            TEXT,
    manufacturer            TEXT,
    manuf_part_no           TEXT,
    manuf_serial_no         TEXT,
    size_dimension          TEXT,
    work_center              TEXT,
    owner                   TEXT,
    superord_equip           TEXT,
    inventory_no             TEXT,
    start_up_date            DATE,
    acquisition_value         NUMERIC,
    acquisition_date          DATE,
    position_desc             TEXT,
    vendor_wrty_start          DATE,
    vendor_wrty_end            DATE,
    object_number               TEXT,
    loc_acc_assmt                TEXT,
    wbs_element                   TEXT,
    co_area                        TEXT,
    ts_created_by                  TEXT,
    ts_created_on                   DATE,
    ts_changed_by                    TEXT,
    ts_changed_on                     DATE,
    valid_from                         DATE,
    valid_to                            DATE,
    status_code                          TEXT,  -- contoh 'READY FOR RETIREMENT', 'IN OPERATION'
    status_desc                           TEXT,  -- contoh 'SCRAP', 'READY FOR USE'
    user_status_code2                      TEXT,  -- kolom 'IDWP'/'RFU' dsb pada header asli
    user_status_desc2                       TEXT
);
COMMENT ON TABLE bronze.equipment_master_ih08 IS
  'Raw copy sheet IH08 pada file Population Prime Mover bulanan (ekstrak SAP equipment master).';

-- Sheet "Populasi Unit": status bulanan per unit (lebar: 1 kolom/bulan).
-- Disimpan APA ADANYA (lebar) di Bronze; akan di-UNPIVOT di Silver.
CREATE TABLE bronze.population_unit_status (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Populasi Unit',
    src_business_period   DATE NOT NULL,       -- bulan terbit file ini
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    help_text              TEXT,
    no_urut                 INTEGER,
    area                      TEXT,
    cn_sap                     TEXT,            -- = unit_code
    call_sign                   TEXT,
    model                         TEXT,
    plan_dispose                   TEXT,
    status_jan                      TEXT,
    status_feb                       TEXT,
    status_mar                        TEXT,
    status_apr                         TEXT,
    status_mei                          TEXT,
    status_jun                           TEXT,
    status_jul                            TEXT,
    status_agu                             TEXT,
    status_sep                              TEXT,
    status_okt                               TEXT,
    status_nov                                TEXT,
    status_des                                 TEXT,
    status_sap                                  TEXT,
    draft_edi                                    TEXT,
    range_hm                                      TEXT,
    delivery_date                                  DATE,
    hm_unit_update                                  NUMERIC
);
COMMENT ON TABLE bronze.population_unit_status IS
  'Raw copy sheet Populasi Unit: status Operate/Standby/Move/dll per unit per bulan kalender (format lebar, 1 kolom/bulan) dalam satu file bulanan.';

-- Sheet "Replacement"
CREATE TABLE bronze.unit_replacement (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Replacement',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                INTEGER,
    cn_unit                  TEXT,
    alih_fungsi_unit           TEXT,
    replacement_no              INTEGER,
    code_number                   TEXT,
    loc                            TEXT,
    site                            TEXT,
    batch_desc                       TEXT,
    section                           TEXT,
    serial_number                      TEXT,
    egi                                 TEXT,
    class                                 TEXT,
    progress                              TEXT,
    status                                 TEXT,
    foto_flag                               BOOLEAN,
    eta_ps                                   DATE,
    date_foto                                 DATE,
    status_sap                                 TEXT
);
COMMENT ON TABLE bronze.unit_replacement IS
  'Raw copy sheet Replacement: unit yang diajukan/alih fungsi diganti unit baru.';

-- Sheet "Rekonsil Eq"
CREATE TABLE bronze.unit_accident_reconcile (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Rekonsil Eq',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                INTEGER,
    equipment                TEXT,
    lokasi                     TEXT,
    accident_date                DATE,
    remark                         TEXT,
    eta_rfu                         DATE,
    progress                         TEXT,
    cn_unit                           TEXT,
    model                              TEXT
);
COMMENT ON TABLE bronze.unit_accident_reconcile IS
  'Raw copy sheet Rekonsil Eq: unit yang sedang accident/RFU, dengan ETA ready-for-use.';

-- Sheet "Summary Format HO" (ringkasan populasi, untuk rekonsiliasi)
CREATE TABLE bronze.population_summary_ho (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Summary Format HO',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    site                    TEXT,
    equipment                 TEXT,
    cn_unit_count               INTEGER,
    operate_count                 INTEGER,
    standby_count                   INTEGER,
    standby_no_icc_count              INTEGER,
    accident_count                      INTEGER,
    breakdown_count                       INTEGER,
    alih_fungsi_count                       INTEGER,
    dispose_count                             INTEGER,
    total_count                                 INTEGER
);
COMMENT ON TABLE bronze.population_summary_ho IS
  'Raw copy sheet Summary Format HO: ringkasan populasi per model/status, untuk cek-silang terhadap population_unit_status.';

-- Sheet "Pop ICC"
CREATE TABLE bronze.population_icc (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Pop ICC',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    cn_sap                 TEXT,
    cn_short                 TEXT,
    unit_set                   TEXT,
    remark_status                TEXT,
    area                           TEXT,
    no_urut                          INTEGER,
    unit_code                         TEXT,
    replace_ke_unit_ev                  TEXT,
    receipt_date                          DATE,
    vin                                     TEXT,
    status                                   TEXT,
    update_remark                             TEXT,
    remark                                     TEXT
);
COMMENT ON TABLE bronze.population_icc IS
  'Raw copy sheet Pop ICC: populasi & histori replace untuk unit kategori ICC (mis. fuel trailer).';

-- ---------------------------------------------------------------------
-- Grup sumber: "HM Monitoring" (file bulanan)
-- ---------------------------------------------------------------------

-- Sheet "IK17": log pembacaan HM (hour meter) dari SAP - sumber paling bersih.
CREATE TABLE bronze.hm_reading_ik17 (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'IK17',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    equipment               TEXT,              -- = unit_code
    measuring_point           TEXT,
    meas_document               TEXT,
    meas_tot_ctr_rdg              NUMERIC,
    meas_reading                   NUMERIC,
    reading_difference                NUMERIC,
    charact_unit                        TEXT,   -- contoh 'h'
    reading_date                          DATE,
    measurement_time                       TEXT,
    created_on                              DATE,
    created_time                             TEXT,
    sap_order_no                              TEXT,
    created_by                                 TEXT,
    hm_manual                                   NUMERIC,
    deviasi_hm_manual_vs_ik17                     NUMERIC
);
COMMENT ON TABLE bronze.hm_reading_ik17 IS
  'Raw copy sheet IK17: histori pembacaan HM resmi (SAP) per unit, dengan nilai HM manual & deviasinya.';

-- Sheet "Service Monitoring"
CREATE TABLE bronze.service_monitoring (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Service Monitoring',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    brand                     TEXT,
    model                       TEXT,
    cn_unit                       TEXT,
    last_service_i                  NUMERIC,
    last_service_ii                   NUMERIC,
    last_service_iii                    NUMERIC,
    last_service_iv                       NUMERIC,
    last_service_last                       NUMERIC,
    last_service_final                        NUMERIC,
    next_hm_ps                                  NUMERIC,
    status_unit                                  TEXT,    -- contoh 'WT','DISPOSE','BD'
    next_service_date                              DATE,
    hm_today                                        NUMERIC,
    deviasi_hm                                       NUMERIC,
    cn_unit_2                                         TEXT,
    hm_2                                                NUMERIC,
    ps_type                                              TEXT,
    dev                                                   NUMERIC,
    status_unit_last_service                               TEXT,
    cek_deviasi_ps                                           TEXT,
    status_unit_2                                              TEXT,
    csa                                                         TEXT,
    ws                                                           TEXT,
    icc                                                           TEXT
);
COMMENT ON TABLE bronze.service_monitoring IS
  'Raw copy sheet Service Monitoring: status jadwal periodic service (PS) per unit terhadap HM hari ini.';

-- Sheet "Scheduled": target jumlah PS per workshop per tanggal (ringan, referensi)
CREATE TABLE bronze.hm_schedule_target (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Scheduled',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    workshop_code           TEXT,
    ps_type                    INTEGER,          -- 250/500/1000/2000 dst
    schedule_date                DATE,
    scheduled_count                 INTEGER
);
COMMENT ON TABLE bronze.hm_schedule_target IS
  'Raw copy sheet Scheduled: target jumlah PS per jenis & workshop per tanggal (di-unpivot dari kolom tanggal lebar).';

-- ---------------------------------------------------------------------
-- Grup sumber: "Dailly Planning PM" (file bulanan, sheet harian '01'..'31')
-- ---------------------------------------------------------------------

-- Konsolidasi seluruh sheet harian "DAILY PLAN PERIODIC SERVICE"
CREATE TABLE bronze.daily_ps_plan_actual (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL,         -- nama sheet harian, contoh '14'
    src_business_period   DATE NOT NULL,
    plan_date              DATE NOT NULL,         -- tanggal yang direpresentasikan sheet ini
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    cn_unit                    TEXT,
    hm_plan                      NUMERIC,
    ps_type                        NUMERIC,
    start_time                       TEXT,
    est_service_hours                   NUMERIC,
    est_backlog_hours                     NUMERIC,
    workshop_code                           TEXT,
    actual_hm                                 NUMERIC,
    service_start_time                          TEXT,
    service_finish_time                           TEXT,
    service_lead_time                               TEXT,
    backlog_repair_start_time                         TEXT,
    backlog_repair_finish_time                          TEXT,
    backlog_repair_lead_time                              TEXT,
    total_time_hours                                        NUMERIC,
    mechanic_count                                            INTEGER,
    junior_mechanic_count                                       INTEGER,
    man_hours                                                     NUMERIC,
    remark                                                         TEXT,
    reschedule_reason_what                                           TEXT,
    reschedule_reason_why                                              TEXT,
    dev_by_hm_actual                                                     NUMERIC,
    akurasi_per_day                                                        TEXT
);
COMMENT ON TABLE bronze.daily_ps_plan_actual IS
  'Raw copy seluruh sheet harian (DAILY PLAN PERIODIC SERVICE) pada file Dailly Planning PM bulanan; satu baris = satu unit yang dijadwalkan PS pada plan_date.';

-- Sheet "Oil TM Volvo"
CREATE TABLE bronze.oil_tm_volvo (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Oil TM Volvo',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    unit_use_vgo               TEXT,
    install_date                 DATE,
    type_ps                        NUMERIC,
    hm_install                       NUMERIC,
    next_replace_oil_hm                NUMERIC,
    hm_today                             NUMERIC,
    remark                                 TEXT
);
COMMENT ON TABLE bronze.oil_tm_volvo IS
  'Raw copy sheet Oil TM Volvo: jadwal/histori ganti oli transmisi per unit.';

-- Sheet "Conmon Daily": condition monitoring findings (oil analysis dsb)
CREATE TABLE bronze.conmon_daily (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Conmon Daily',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    unit_code                TEXT,
    code_pap                   TEXT,               -- contoh 'PAP'
    component_text                TEXT,              -- contoh 'DIFFERENTIAL REAR','ENGINE'
    measured_value_raw              TEXT,              -- angka dengan satuan/format bebas dari sumber
    finding_description                TEXT,
    recommended_action                   TEXT,
    combined_description                   TEXT        -- gabungan finding + action, apa adanya dari sumber
);
COMMENT ON TABLE bronze.conmon_daily IS
  'Raw copy sheet Conmon Daily: temuan condition monitoring (mis. analisa oli) per unit & komponen. Sumber utama untuk indikasi kualitas komponen menurun.';

-- Sheet "OSW"
CREATE TABLE bronze.osw_tracking (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'OSW',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    allocated_unit            TEXT,
    mo_number                   TEXT,
    mo_desc                       TEXT,
    instruksi_lokasi                TEXT,
    part_number_ordered               TEXT,
    status_flag                         TEXT,       -- contoh 'DONE'
    cn_unit                               TEXT,
    hm                                      NUMERIC,
    ps_type                                  NUMERIC
);
COMMENT ON TABLE bronze.osw_tracking IS
  'Raw copy sheet OSW: status permintaan spare part (Order Spare part Waiting) per unit.';

-- ---------------------------------------------------------------------
-- Grup sumber: "BACKLOG" (file bulanan)
-- ---------------------------------------------------------------------

-- Sheet "List All Backlog": fact utama backlog & aksi replace/repair.
CREATE TABLE bronze.backlog_master (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'List All Backlog',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    equipment_reference        TEXT,              -- = unit_code
    last_service_date             DATE,
    no_urut_2                       INTEGER,
    equipment_reference_2              TEXT,
    next_1                               TEXT,
    next_2                                 TEXT,
    tanggal_pi                               DATE,
    no_unit_wo                                 TEXT,  -- nomor WO/MO terkait
    hm_km                                        NUMERIC,
    problem_text                                   TEXT,
    position_text                                    TEXT,
    part_desc                                          TEXT,
    part_number                                          TEXT,
    action_raw                                             TEXT,  -- contoh 'REPLACE','REPAIR','RE-CHECK'
    qty                                                      NUMERIC,
    job_est_days                                              NUMERIC,
    est_day_to_execute                                          DATE,
    mechanic_name                                                 TEXT,
    gl_name                                                         TEXT,
    wo_create_no                                                      TEXT,
    status_mo                                                           TEXT,
    workflow_notes_raw                                                    TEXT   -- gabungan kolom status/tanggal workflow lain yang tidak konsisten antar baris
);
COMMENT ON TABLE bronze.backlog_master IS
  'Raw copy sheet List All Backlog: satu baris = satu temuan/backlog part per unit, dengan jenis aksi (REPLACE/REPAIR/RE-CHECK/dll). Sumber utama untuk pilot Q2 (komponen/part indikasi kualitas menurun) & Q3 (replace vs repair).';

-- Sheet "Copy"
CREATE TABLE bronze.backlog_pitstop (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Copy',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    cn_unit                    TEXT,
    wo_backlog                   TEXT,
    description_backlog             TEXT,
    raised_date                       DATE,
    status_mo                           TEXT,
    estimasi_hours                        NUMERIC
);
COMMENT ON TABLE bronze.backlog_pitstop IS
  'Raw copy sheet Copy: ringkasan backlog aktual per pitstop.';

-- Sheet "IR Create"
CREATE TABLE bronze.ir_create (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'IR Create',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    cn_unit                    TEXT,
    wo_backlog                   TEXT,
    description_backlog             TEXT,
    raised_date                       DATE,
    item_name                           TEXT,
    part_number                           TEXT,
    qty                                      NUMERIC,
    status_mo                                 TEXT,
    wr_number                                   TEXT,
    estimasi_hours                                NUMERIC
);
COMMENT ON TABLE bronze.ir_create IS
  'Raw copy sheet IR Create: permintaan item/part (Issue Request) terkait suatu backlog.';

-- Sheet "Part 01".."Part 30": pick-list part harian (digabung, ditandai sheet asal)
CREATE TABLE bronze.parts_picklist (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL,          -- contoh 'Part 05'
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    cn_unit                    TEXT,
    mo_backlog                   TEXT,
    description_backlog             TEXT,
    raised_date                       TEXT,       -- sumber campur TIME/DATE -> disimpan TEXT di bronze
    item_name                           TEXT,
    part_number                           TEXT,
    qty                                      NUMERIC,
    stock_qty_raw                             TEXT, -- sumber kadang '#N/A'
    workshop_code                               TEXT,
    recounsile_flag                               TEXT,
    no_backlog                                      TEXT,
    cek_mo                                            TEXT,
    work_ctr                                            TEXT,
    id_stok                                               TEXT,
    last_ps                                                 TEXT
);
COMMENT ON TABLE bronze.parts_picklist IS
  'Raw copy gabungan seluruh sheet Part 01..30: daftar part yang diambil/dipakai untuk backlog pada hari tsb, termasuk saldo stok saat itu.';

-- Sheet "TEMPLATE STOCK"
CREATE TABLE bronze.spare_part_stock (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'TEMPLATE STOCK',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    id_part_area            TEXT,                  -- gabungan part_number+area, formula sumber
    part_number                TEXT,
    item_desc                    TEXT,
    qty_stock                      NUMERIC,
    area_code                        TEXT,
    batch_code                         TEXT
);
COMMENT ON TABLE bronze.spare_part_stock IS
  'Raw copy sheet TEMPLATE STOCK: saldo stok spare part per area pada tanggal/periode file.';

-- Sheet harian '01'..'30' pada file BACKLOG: disimpan ringkas + payload
-- mentah karena strukturnya sangat lebar/berulang (kolom tracking
-- status per hari kalender). JANGAN pakai tabel ini sebagai sumber
-- utama fact backlog di Silver -- gunakan backlog_master.
CREATE TABLE bronze.backlog_daily_tracking (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL,           -- contoh '14'
    src_business_period   DATE NOT NULL,
    tracking_date           DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    cn_unit                    TEXT,
    mo_number                    TEXT,
    description_backlog             TEXT,
    raised_date                       TEXT,
    status_mo                           TEXT,
    estimasi_hours                        NUMERIC,
    posisi_part                             TEXT,
    plan_repair_date                          DATE,
    plan_area                                   TEXT,
    unit_service_desc                             TEXT,
    last_service_date                               DATE,
    est_hours                                         NUMERIC,
    wo_number                                           TEXT,
    raw_payload                                           TEXT  -- sisa kolom tracking harian (40+ kolom status "1..40<unit>") digabung sebagai teks mentah
);
COMMENT ON TABLE bronze.backlog_daily_tracking IS
  'Raw copy ringkas sheet harian 01..30 pada file BACKLOG; kolom tracking harian yang sangat lebar digabung ke raw_payload. Disimpan untuk rekonsiliasi, bukan sumber utama.';

-- ---------------------------------------------------------------------
-- Grup sumber: "Daily Breakdown Reconsile Plant" (snapshot per tanggal)
-- ---------------------------------------------------------------------

-- Sheet "Comp.": dimensi klasifikasi komponen breakdown.
CREATE TABLE bronze.component_code_dim (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Comp.',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    sub_component_code       TEXT,
    component_level_3           TEXT,
    component_level_2             TEXT,
    component_level_1               TEXT,
    section_text                      TEXT        -- 'PRIME MOVER' / 'TRAILER' / 'VESSEL' - belum divalidasi relasinya ke unit
);
COMMENT ON TABLE bronze.component_code_dim IS
  'Raw copy sheet Comp.: hierarki klasifikasi komponen prime mover & trailer/vessel.';

-- Sheet "Object_Part": dimensi klasifikasi object/part (katalog SAP 4 level).
CREATE TABLE bronze.object_part_code_dim (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Object_Part',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    code_group_l1            TEXT,
    desc_l1                    TEXT,
    code_group_l2                TEXT,
    desc_l2                        TEXT,
    code_group_l3                    TEXT,
    desc_l3                            TEXT,
    code_group_l4                        TEXT,
    desc_l4                                TEXT
);
COMMENT ON TABLE bronze.object_part_code_dim IS
  'Raw copy sheet Object_Part: katalog klasifikasi object/part 4 level (mis. ENGINE > AIR INTAKE & EXHAUST SYSTEM > ...).';

-- Sheet "Shift": fact utama breakdown event (per kejadian, per shift).
CREATE TABLE bronze.breakdown_shift_event (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Shift',
    src_business_period   DATE NOT NULL,          -- tanggal snapshot file (file ini per-tanggal, bukan bulanan)
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    no_urut                 INTEGER,
    cn_unit_suffix             TEXT,              -- di sumber kadang hanya angka suffix unit, bukan unit_code penuh
    hm                            NUMERIC,
    bd_code                         TEXT,
    wr_number                        TEXT,
    bd_comp                             TEXT,
    start_time_raw                       TEXT,
    stop_time_raw                          TEXT,
    durasi_raw                               TEXT,
    cn_ellipse                                 TEXT,  -- = unit_code lengkap, contoh 'HT140-0182'
    bd_part                                      TEXT,
    description_text                               TEXT,
    rev_description                                  TEXT,
    location_text                                      TEXT,
    position_text                                        TEXT,
    remarks                                                TEXT,
    new_pm                                                   TEXT,
    setting_trailer                                            TEXT,  -- = unit trailer terkait, contoh 'ST140-0216'
    new_trailer                                                  TEXT,
    start_date                                                     DATE,
    stop_date                                                        DATE,
    total_hari                                                         NUMERIC,
    bd_type                                                              TEXT, -- 'SCHEDULE'/'UNSCHEDULE'
    progress_status                                                        TEXT, -- 'FINISH'/'ON GOING'
    task_description                                                         TEXT,
    sub_component                                                              TEXT,
    est_rfu                                                                      TIMESTAMP,
    setting_unit                                                                   TEXT,
    work_location                                                                    TEXT,
    sambung_potong                                                                     TEXT,
    category_text                                                                        TEXT,
    start_bd                                                                              TIMESTAMP,
    end_bd                                                                                  TIMESTAMP,
    est_rfu_2                                                                                 TIMESTAMP,
    status_component_code                                                                       TEXT,
    status_notification                                                                            TEXT,
    status_outbound                                                                                  TEXT,
    notification_no                                                                                    TEXT
);
COMMENT ON TABLE bronze.breakdown_shift_event IS
  'Raw copy sheet Shift: event breakdown/schedule per unit per kejadian (grain paling rinci). Sumber utama untuk pilot Q1 (penyebab penurunan PA) & konteks Q2.';

-- Sheet "OUTBOUND" / "OUTS_OUTBOUND": link notifikasi SAP -> maintenance order & PIC
CREATE TABLE bronze.breakdown_outbound (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL,          -- 'OUTBOUND' atau 'OUTS_OUTBOUND'
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    notification_no          TEXT,
    cn_unit                     TEXT,
    cn_ellipse_trailer            TEXT,
    description_text                TEXT,
    rev_description                   TEXT,
    maintenance_order_no                TEXT,
    pic_set_in_jms                        TEXT,
    time_outbound                           TIMESTAMP
);
COMMENT ON TABLE bronze.breakdown_outbound IS
  'Raw copy sheet OUTBOUND/OUTS_OUTBOUND: pemetaan notifikasi SAP ke maintenance order (MO) & penanggung jawab (PIC).';

-- Sheet "Sheet1" pada file breakdown: roster GL (group leader) - dimensi kecil opsional
CREATE TABLE bronze.gl_roster (
    bronze_id            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    src_file_name         TEXT NOT NULL,
    src_sheet_name        TEXT NOT NULL DEFAULT 'Sheet1',
    src_business_period   DATE NOT NULL,
    batch_id              TEXT NOT NULL,
    ingested_at           TIMESTAMP NOT NULL DEFAULT now(),
    src_row_no            INTEGER,

    nrp                      TEXT,
    staff_name                 TEXT,
    status_gl                    TEXT
);
COMMENT ON TABLE bronze.gl_roster IS
  'Raw copy sheet Sheet1 pada file breakdown: daftar NRP & nama group leader / status GL.';


/* =====================================================================
   LAPISAN SILVER
   Tabel dibersihkan, diberi tipe tegas, de-duplikasi, kolom lineage
   diringkas jadi source_files[] & dq_status/dq_notes untuk karantina.
   unit_code dipakai sbg kunci alami tanpa mengasumsikan hierarki.
   ===================================================================== */

-- Master unit terkonformasi: gabungan equipment_master_ih08 (utama) +
-- population_unit_status (pelengkap area/model saat IH08 kosong).
-- Hierarki prime mover/trailer/tyre SENGAJA tidak dimodelkan di sini.
CREATE TABLE silver.unit (
    unit_code              TEXT PRIMARY KEY,
    call_sign                TEXT,
    model                      TEXT,
    manufacturer                 TEXT,
    object_type                    TEXT,       -- apa adanya dari IH08, belum jadi dasar hierarki resmi
    equip_category                   TEXT,
    cost_center                        TEXT,
    main_workctr                         TEXT,
    maint_plant                            TEXT,
    area                                      TEXT,
    status_code                                TEXT,
    status_desc                                  TEXT,
    start_up_date                                  DATE,
    valid_from                                       DATE,
    valid_to                                           DATE,
    is_current                                           BOOLEAN NOT NULL DEFAULT TRUE,
    dq_status                                              TEXT NOT NULL DEFAULT 'PASS',  -- PASS/WARN/FAIL
    dq_notes                                                 TEXT,
    source_files                                               TEXT[],                    -- daftar src_file_name kontributor
    silver_loaded_at                                             TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.unit IS
  'Dimensi unit terkonformasi (natural key = unit_code). Sumber utama bronze.equipment_master_ih08; dilengkapi bronze.population_unit_status bila atribut kosong. Relasi antar jenis unit (prime mover/trailer/tyre) belum divalidasi -> tidak dimodelkan sbg FK di sini.';

-- Status bulanan unit (hasil UNPIVOT dari population_unit_status)
CREATE TABLE silver.unit_status_monthly (
    unit_code               TEXT NOT NULL REFERENCES silver.unit(unit_code),
    business_period           DATE NOT NULL,     -- awal bulan
    status_code                 TEXT NOT NULL,    -- OPERATE/STANDBY/MOVE/ACCIDENT/BREAKDOWN/ALIH_FUNGSI/DISPOSE/OTHER
    status_raw                    TEXT,            -- nilai asli dari sumber sebelum standarisasi
    dq_status                       TEXT NOT NULL DEFAULT 'PASS',
    source_file                       TEXT,
    silver_loaded_at                   TIMESTAMP NOT NULL DEFAULT now(),
    PRIMARY KEY (unit_code, business_period)
);
COMMENT ON TABLE silver.unit_status_monthly IS
  'Satu baris = status unit pada satu bulan kalender (hasil unpivot kolom bulan di bronze.population_unit_status). Input populasi untuk analisis PA.';

-- Dimensi komponen (dari component_code_dim)
CREATE TABLE silver.component (
    sub_component_code       TEXT PRIMARY KEY,
    component_level_3           TEXT,
    component_level_2             TEXT,
    component_level_1               TEXT,
    section_text                      TEXT,
    dq_status                           TEXT NOT NULL DEFAULT 'PASS',
    silver_loaded_at                      TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.component IS
  'Dimensi klasifikasi komponen breakdown, dari bronze.component_code_dim.';

-- Dimensi object/part (dari object_part_code_dim)
CREATE TABLE silver.object_part (
    object_part_code         TEXT PRIMARY KEY,   -- = code_group_l4 (level paling rinci)
    desc_l4                     TEXT,
    code_group_l3                 TEXT,
    desc_l3                         TEXT,
    code_group_l2                     TEXT,
    desc_l2                             TEXT,
    code_group_l1                         TEXT,
    desc_l1                                 TEXT,
    dq_status                                 TEXT NOT NULL DEFAULT 'PASS',
    silver_loaded_at                            TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.object_part IS
  'Dimensi klasifikasi object/part 4 level, dari bronze.object_part_code_dim.';

-- Dimensi part (nomor part yang benar-benar muncul di backlog/picklist)
CREATE TABLE silver.part (
    part_number               TEXT PRIMARY KEY,
    item_name_example            TEXT,           -- contoh nama item yang pernah terpakai utk part ini
    object_part_code               TEXT REFERENCES silver.object_part(object_part_code),  -- NULLABLE: pemetaan part->object_part belum divalidasi
    first_seen_date                  DATE,
    dq_status                          TEXT NOT NULL DEFAULT 'PASS',
    silver_loaded_at                     TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.part IS
  'Daftar distinct part_number yang teramati di backlog_master/parts_picklist/ir_create. Pemetaan ke object_part bersifat opsional & belum divalidasi.';

-- Fact breakdown event (dibersihkan dari breakdown_shift_event)
CREATE TABLE silver.breakdown_event (
    event_id                 BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_code                   TEXT NOT NULL REFERENCES silver.unit(unit_code),
    trailer_unit_code             TEXT,          -- dari setting_trailer/new_trailer, BELUM divalidasi relasinya thd unit_code
    notification_no                 TEXT,
    bd_code                            TEXT,
    bd_part_text                         TEXT,
    sub_component_code                     TEXT REFERENCES silver.component(sub_component_code), -- NULLABLE, pemetaan teks->kode belum pasti
    description_text                         TEXT,
    bd_type                                    TEXT,  -- 'SCHEDULE'/'UNSCHEDULE'
    category_text                                TEXT,
    progress_status                                TEXT,  -- 'FINISH'/'ON GOING'
    work_location                                    TEXT,
    start_ts                                           TIMESTAMP,
    end_ts                                               TIMESTAMP,
    duration_hours                                         NUMERIC,  -- = extract(epoch from end_ts-start_ts)/3600, null bila end_ts null (masih ON GOING)
    business_period                                          DATE NOT NULL,  -- tanggal snapshot file sumber
    dq_status                                                  TEXT NOT NULL DEFAULT 'PASS',
    dq_notes                                                     TEXT,
    source_file                                                    TEXT,
    silver_loaded_at                                                 TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.breakdown_event IS
  'Event breakdown/schedule per unit, dibersihkan dari bronze.breakdown_shift_event. duration_hours dihitung hanya bila end_ts terisi (event sudah FINISH).';

-- Fact aksi maintenance/backlog (replace/repair/re-check)
CREATE TABLE silver.backlog_action (
    action_id                 BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_code                    TEXT NOT NULL REFERENCES silver.unit(unit_code),
    part_number                     TEXT REFERENCES silver.part(part_number),  -- NULLABLE, part tidak selalu tercatat (mis. RE-CHECK)
    problem_text                      TEXT,
    action_type                         TEXT NOT NULL,   -- standarisasi: REPLACE/REPAIR/RE-CHECK/OTHER (lihat catatan mapping di komentar)
    action_type_raw                       TEXT,            -- nilai asli dari sumber
    qty                                     NUMERIC,
    raised_date                               DATE,
    job_est_hours                               NUMERIC,
    work_order_no                                 TEXT,
    status_mo                                       TEXT,
    mechanic_name                                     TEXT,
    gl_name                                             TEXT,
    business_period                                       DATE NOT NULL,
    dq_status                                               TEXT NOT NULL DEFAULT 'PASS',
    dq_notes                                                  TEXT,
    source_file                                                 TEXT,
    silver_loaded_at                                              TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.backlog_action IS
  'Satu baris = satu temuan/backlog part per unit dengan jenis aksi, dibersihkan dari bronze.backlog_master. action_type: pemetaan action_type_raw ke REPLACE/REPAIR/RE-CHECK/OTHER perlu disepakati bersama tim plant (daftar nilai mentah yang teramati belum tentu lengkap).';

-- Fact condition monitoring finding
CREATE TABLE silver.condition_monitoring_finding (
    finding_id                BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_code                    TEXT NOT NULL REFERENCES silver.unit(unit_code),
    component_text                 TEXT,          -- teks bebas dari sumber, belum dipetakan ke silver.component
    measured_value_raw               TEXT,
    finding_description                 TEXT,
    recommended_action                    TEXT,
    business_period                         DATE NOT NULL,
    dq_status                                 TEXT NOT NULL DEFAULT 'PASS',
    source_file                                 TEXT,
    silver_loaded_at                              TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.condition_monitoring_finding IS
  'Temuan condition monitoring (oil analysis dsb) per unit & komponen, dibersihkan dari bronze.conmon_daily.';

-- Fact eksekusi periodic service (plan vs actual)
CREATE TABLE silver.ps_service_execution (
    execution_id               BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_code                     TEXT NOT NULL REFERENCES silver.unit(unit_code),
    plan_date                       DATE NOT NULL,
    ps_type                           NUMERIC,
    hm_plan                             NUMERIC,
    workshop_code                         TEXT,
    actual_hm                               NUMERIC,
    service_start_ts                          TIMESTAMP,
    service_finish_ts                           TIMESTAMP,
    backlog_repair_start_ts                       TIMESTAMP,
    backlog_repair_finish_ts                        TIMESTAMP,
    total_time_hours                                  NUMERIC,
    mechanic_count                                      INTEGER,
    junior_mechanic_count                                 INTEGER,
    man_hours                                               NUMERIC,
    remark                                                    TEXT,
    reschedule_reason                                           TEXT,
    dev_by_hm_actual                                              NUMERIC,
    business_period                                                 DATE NOT NULL,
    dq_status                                                         TEXT NOT NULL DEFAULT 'PASS',
    source_file                                                         TEXT,
    silver_loaded_at                                                      TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.ps_service_execution IS
  'Rencana vs aktual pelaksanaan periodic service per unit per hari, dibersihkan dari bronze.daily_ps_plan_actual.';

-- Fact pembacaan HM
CREATE TABLE silver.hm_reading (
    reading_id                BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_code                    TEXT NOT NULL REFERENCES silver.unit(unit_code),
    measuring_point                 TEXT,
    meas_reading                      NUMERIC,
    reading_difference                   NUMERIC,
    reading_unit                           TEXT,
    reading_date                             DATE NOT NULL,
    hm_manual                                  NUMERIC,
    deviation                                    NUMERIC,
    business_period                                DATE NOT NULL,
    dq_status                                        TEXT NOT NULL DEFAULT 'PASS',
    source_file                                        TEXT,
    silver_loaded_at                                     TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.hm_reading IS
  'Histori pembacaan HM per unit, dibersihkan dari bronze.hm_reading_ik17.';

-- Fact stok spare part
CREATE TABLE silver.spare_part_stock (
    stock_id                 BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    part_number                 TEXT NOT NULL REFERENCES silver.part(part_number),
    area_code                     TEXT,
    batch_code                      TEXT,
    qty_stock                         NUMERIC,
    snapshot_date                       DATE NOT NULL,
    business_period                       DATE NOT NULL,
    dq_status                              TEXT NOT NULL DEFAULT 'PASS',
    source_file                              TEXT,
    silver_loaded_at                           TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE silver.spare_part_stock IS
  'Snapshot saldo stok spare part per area, dibersihkan dari bronze.spare_part_stock.';


/* =====================================================================
   LAPISAN GOLD
   Star schema untuk 3 pertanyaan pilot + tabel tata kelola KPI,
   publikasi, lineage, dan hipotesis-vs-fakta (persyaratan
   project-plan.md Bab 2, 3, 5, 7).
   ===================================================================== */

-- ---------------------------------------------------------------------
-- Dimensi
-- ---------------------------------------------------------------------

CREATE TABLE gold.dim_date (
    date_key                INTEGER PRIMARY KEY,    -- format yyyymmdd
    full_date                 DATE NOT NULL,
    year_number                  INTEGER NOT NULL,
    quarter_number                 INTEGER NOT NULL,
    month_number                     INTEGER NOT NULL,
    month_name                         TEXT NOT NULL,
    day_number                           INTEGER NOT NULL,
    day_of_week_name                       TEXT NOT NULL,
    is_weekend                               BOOLEAN NOT NULL
);
COMMENT ON TABLE gold.dim_date IS 'Dimensi kalender standar.';

CREATE TABLE gold.dim_unit (
    unit_key                 BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_code                   TEXT NOT NULL,        -- natural key, lihat silver.unit
    call_sign                     TEXT,
    model                           TEXT,
    manufacturer                     TEXT,
    object_type                        TEXT,
    equip_category                       TEXT,
    cost_center                            TEXT,
    area                                      TEXT,
    status_code                                TEXT,
    valid_from                                   DATE NOT NULL,
    valid_to                                       DATE,          -- NULL = masih berlaku (SCD2)
    is_current                                       BOOLEAN NOT NULL DEFAULT TRUE
);
COMMENT ON TABLE gold.dim_unit IS
  'Dimensi unit (SCD2 draft) dari silver.unit. Hierarki prime mover/trailer/tyre belum dimodelkan di sini -> lihat gold.bridge_unit_pairing_candidate.';
-- Catatan: idealnya ada unique constraint "satu unit_code hanya boleh
-- punya satu baris is_current=TRUE" (partial unique index). Ini
-- didukung di PostgreSQL (CREATE UNIQUE INDEX ... WHERE is_current)
-- tetapi tidak di semua mesin -> diterapkan sesuai mesin yang dipilih,
-- atau divalidasi di langkah transformasi Silver->Gold.

-- Kandidat pasangan unit (mis. prime mover <-> trailer/vessel) yang
-- TERLIHAT di data (CN ELLIPSE <-> SETTING TRAILER) tetapi relasinya
-- BELUM divalidasi pemilik data -> disimpan terpisah, bukan FK di dim_unit.
CREATE TABLE gold.bridge_unit_pairing_candidate (
    pairing_id                BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    primary_unit_code            TEXT NOT NULL,
    paired_unit_code               TEXT NOT NULL,
    observed_from_business_period    DATE NOT NULL,
    observed_to_business_period        DATE,
    is_validated                         BOOLEAN NOT NULL DEFAULT FALSE,
    validated_by                           TEXT,
    validated_at                             TIMESTAMP
);
COMMENT ON TABLE gold.bridge_unit_pairing_candidate IS
  'Kandidat relasi antar unit (mis. prime mover-trailer) yang teramati di breakdown events. is_validated harus TRUE (disahkan pemilik data) sebelum dipakai sbg dasar hierarki resmi, sesuai project-plan.md.';

CREATE TABLE gold.dim_component (
    component_key             BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    sub_component_code            TEXT NOT NULL UNIQUE,
    component_level_3                TEXT,
    component_level_2                  TEXT,
    component_level_1                    TEXT,
    section_text                           TEXT
);
COMMENT ON TABLE gold.dim_component IS 'Dimensi komponen dari silver.component.';

CREATE TABLE gold.dim_part (
    part_key                  BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    part_number                   TEXT NOT NULL UNIQUE,
    item_name_example                TEXT,
    object_part_code                   TEXT
);
COMMENT ON TABLE gold.dim_part IS 'Dimensi part dari silver.part.';

-- ---------------------------------------------------------------------
-- Tata kelola KPI, publikasi & lineage (wajib menurut project-plan.md)
-- ---------------------------------------------------------------------

CREATE TABLE gold.kpi_definition (
    kpi_definition_key         BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    kpi_code                      TEXT NOT NULL,          -- contoh 'PA','MTTR','MTBF'
    kpi_name                        TEXT NOT NULL,
    version_number                    INTEGER NOT NULL,
    formula_description                 TEXT NOT NULL,
    numerator_description                 TEXT,
    denominator_description                 TEXT,
    grain_description                         TEXT,       -- contoh 'per unit per hari'
    period_type                                 TEXT,       -- contoh 'DAILY','MONTHLY'
    unit_of_measure                               TEXT,
    exclusion_rules                                 TEXT,
    effective_from                                    DATE NOT NULL,
    effective_to                                        DATE,
    is_current                                            BOOLEAN NOT NULL DEFAULT TRUE,
    created_at                                              TIMESTAMP NOT NULL DEFAULT now(),
    UNIQUE (kpi_code, version_number)
);
COMMENT ON TABLE gold.kpi_definition IS
  'Definisi KPI berversi (PA/MTTR/MTBF/dll). Baris baru = versi baru; tidak menimpa definisi lama, agar bisa diaudit. Formula di sini masih DRAFT sampai ada baris gold.kpi_approval berstatus APPROVED.';

CREATE TABLE gold.kpi_approval (
    kpi_approval_key           BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    kpi_definition_key             BIGINT NOT NULL REFERENCES gold.kpi_definition(kpi_definition_key),
    submitted_by                     TEXT NOT NULL,
    submitted_at                       TIMESTAMP NOT NULL DEFAULT now(),
    approver_name                        TEXT,
    approver_role                          TEXT CHECK (approver_role IN ('ADMINISTRATOR','UNIT_HEAD')),
    approval_status                          TEXT NOT NULL DEFAULT 'PENDING'
                                                   CHECK (approval_status IN ('PENDING','APPROVED','REJECTED','SUPERSEDED')),
    approval_date                              DATE,
    decision_notes                               TEXT
);
COMMENT ON TABLE gold.kpi_approval IS
  'Jejak persetujuan tiap versi definisi KPI oleh administrator & unit head (siapa, kapan, status/action), sesuai acceptance criteria project-plan.md.';

CREATE TABLE gold.publication_log (
    publication_key            BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    business_period                DATE NOT NULL,
    refresh_cycle                    TEXT NOT NULL,        -- contoh 'PAGI_06_00','SORE' - jam sore msh belum disahkan
    publish_timestamp                  TIMESTAMP NOT NULL DEFAULT now(),
    status                                TEXT NOT NULL CHECK (status IN ('SUCCESS','PARTIAL_SOURCE_LATE','FAILED')),
    fallback_publication_key               BIGINT REFERENCES gold.publication_log(publication_key),  -- snapshot Gold valid terakhir yang dipertahankan bila status != SUCCESS
    notes                                     TEXT
);
COMMENT ON TABLE gold.publication_log IS
  'Log tiap siklus publikasi Gold. Bila status bukan SUCCESS, fallback_publication_key menunjuk snapshot sukses terakhir yang tetap disajikan ke konsumen (lihat project-plan.md Bab 3: Publication and refresh control).';

CREATE TABLE gold.data_lineage (
    lineage_key                BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    gold_table_name                TEXT NOT NULL,
    gold_row_business_key             TEXT NOT NULL,       -- contoh unit_code, atau event_id sbg teks
    source_system                       TEXT NOT NULL,      -- contoh 'excel_daily_breakdown_reconcile'
    source_file                           TEXT NOT NULL,
    source_sheet                            TEXT NOT NULL,
    source_business_period                    DATE NOT NULL,
    batch_id                                    TEXT NOT NULL,
    transform_version                             TEXT,
    loaded_at                                       TIMESTAMP NOT NULL DEFAULT now()
);
COMMENT ON TABLE gold.data_lineage IS
  'Registry lineage lintas tabel Gold (pelengkap kolom lineage yang sudah menempel langsung di tiap fact table).';

CREATE TABLE gold.insight_hypothesis (
    hypothesis_key              BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    business_period                 DATE NOT NULL,
    topic                             TEXT NOT NULL CHECK (topic IN ('PA_DECLINE','COMPONENT_QUALITY','REPLACE_VS_REPAIR','OTHER')),
    statement_text                      TEXT NOT NULL,
    is_hypothesis                         BOOLEAN NOT NULL DEFAULT TRUE,
    supporting_fact_refs                    TEXT[] NOT NULL,   -- contoh array referensi 'gold.fact_breakdown_event:12345'
    generated_by                              TEXT NOT NULL,    -- id model/agent LLM yang menghasilkan
    generated_at                                TIMESTAMP NOT NULL DEFAULT now(),
    human_reviewed                                BOOLEAN NOT NULL DEFAULT FALSE,
    reviewed_by                                     TEXT,
    reviewed_at                                       TIMESTAMP,
    review_decision                                     TEXT
);
COMMENT ON TABLE gold.insight_hypothesis IS
  'Tempat menyimpan hipotesis/insight yang dihasilkan LLM/analytical agent, SELALU berlabel is_hypothesis=TRUE dan tertaut ke fact pendukung (supporting_fact_refs). Tidak pernah dipakai untuk menyatakan sebab-akibat sebagai fakta tanpa human_reviewed=TRUE, sesuai project-plan.md Bab 2 & 8.';

-- ---------------------------------------------------------------------
-- Fact tables
-- ---------------------------------------------------------------------

-- Pilot Q1 (penyebab penurunan PA): populasi status per bulan
CREATE TABLE gold.fact_unit_status_monthly (
    fact_key                   BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_key                      BIGINT NOT NULL REFERENCES gold.dim_unit(unit_key),
    date_key                        INTEGER NOT NULL REFERENCES gold.dim_date(date_key),  -- tanggal 1 pada bulan tsb
    status_code                       TEXT NOT NULL,
    business_period                     DATE NOT NULL,
    publication_key                       BIGINT NOT NULL REFERENCES gold.publication_log(publication_key),
    source_file                             TEXT NOT NULL,
    source_business_period                    DATE NOT NULL
);
COMMENT ON TABLE gold.fact_unit_status_monthly IS
  'Status populasi unit per bulan (Operate/Standby/Breakdown/dll). Grain: 1 baris per unit per bulan. Input utama untuk denominator/komponen populasi pada analisis PA.';

-- Pilot Q1 (penyebab penurunan PA) & konteks Q2: event breakdown
CREATE TABLE gold.fact_breakdown_event (
    fact_key                   BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_key                      BIGINT NOT NULL REFERENCES gold.dim_unit(unit_key),
    component_key                   BIGINT REFERENCES gold.dim_component(component_key),  -- NULLABLE: pemetaan teks komponen -> kode belum pasti utk semua baris
    notification_no                   TEXT,
    bd_type                              TEXT NOT NULL,     -- 'SCHEDULE'/'UNSCHEDULE'
    category_text                          TEXT,
    progress_status                          TEXT NOT NULL, -- 'FINISH'/'ON GOING'
    work_location                              TEXT,
    start_date_key                               INTEGER REFERENCES gold.dim_date(date_key),
    start_ts                                       TIMESTAMP,
    end_ts                                           TIMESTAMP,
    duration_hours                                     NUMERIC,
    description_text                                     TEXT,
    business_period                                        DATE NOT NULL,     -- tanggal snapshot sumber
    publication_key                                          BIGINT NOT NULL REFERENCES gold.publication_log(publication_key),
    source_file                                                TEXT NOT NULL,
    source_business_period                                       DATE NOT NULL
);
COMMENT ON TABLE gold.fact_breakdown_event IS
  'Grain: 1 baris per kejadian breakdown/schedule. Agregasi duration_hours per bulan x komponen x bd_type = input penyebab penurunan PA (bukan kesimpulan sebab-akibat final -> lihat gold.insight_hypothesis).';

-- Pilot Q2 (indikasi kualitas komponen/part menurun)
CREATE TABLE gold.fact_condition_monitoring_finding (
    fact_key                   BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_key                      BIGINT NOT NULL REFERENCES gold.dim_unit(unit_key),
    component_text                  TEXT,           -- belum dipetakan ke dim_component (teks bebas dr Conmon Daily)
    measured_value_raw                TEXT,
    finding_description                  TEXT,
    recommended_action                     TEXT,
    business_period                          DATE NOT NULL,
    publication_key                            BIGINT NOT NULL REFERENCES gold.publication_log(publication_key),
    source_file                                  TEXT NOT NULL,
    source_business_period                         DATE NOT NULL
);
COMMENT ON TABLE gold.fact_condition_monitoring_finding IS
  'Grain: 1 baris per temuan condition monitoring (mis. oil analysis). Dipakai bersama fact_maintenance_action untuk menghitung frekuensi temuan per komponen/part per periode sbg sinyal kualitas menurun.';

-- Pilot Q2 & Q3 (replace vs repair, indikasi kualitas part)
CREATE TABLE gold.fact_maintenance_action (
    fact_key                   BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_key                      BIGINT NOT NULL REFERENCES gold.dim_unit(unit_key),
    part_key                        BIGINT REFERENCES gold.dim_part(part_key),         -- NULLABLE
    component_key                     BIGINT REFERENCES gold.dim_component(component_key),  -- NULLABLE, pemetaan part->komponen belum divalidasi
    action_type                         TEXT NOT NULL CHECK (action_type IN ('REPLACE','REPAIR','RE-CHECK','OTHER')),
    problem_text                          TEXT,
    qty                                     NUMERIC,
    raised_date_key                          INTEGER REFERENCES gold.dim_date(date_key),
    job_est_hours                              NUMERIC,
    work_order_no                                TEXT,
    status_mo                                      TEXT,
    business_period                                  DATE NOT NULL,
    publication_key                                    BIGINT NOT NULL REFERENCES gold.publication_log(publication_key),
    source_file                                          TEXT NOT NULL,
    source_business_period                                 DATE NOT NULL
);
COMMENT ON TABLE gold.fact_maintenance_action IS
  'Grain: 1 baris per temuan/backlog part dengan jenis aksi. Jawaban langsung untuk pilot Q3 (hitung/qty REPLACE vs REPAIR per periode/unit/komponen) dan input untuk Q2.';

-- Pendukung (tidak wajib utk 3 pertanyaan pilot, tapi menambah konteks
-- yang sudah tersedia di data & murah untuk disertakan)
CREATE TABLE gold.fact_ps_service_execution (
    fact_key                   BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_key                      BIGINT NOT NULL REFERENCES gold.dim_unit(unit_key),
    plan_date_key                   INTEGER NOT NULL REFERENCES gold.dim_date(date_key),
    ps_type                            NUMERIC,
    hm_plan                              NUMERIC,
    actual_hm                              NUMERIC,
    total_time_hours                         NUMERIC,
    man_hours                                  NUMERIC,
    reschedule_reason                            TEXT,
    business_period                                DATE NOT NULL,
    publication_key                                  BIGINT NOT NULL REFERENCES gold.publication_log(publication_key),
    source_file                                        TEXT NOT NULL,
    source_business_period                               DATE NOT NULL
);
COMMENT ON TABLE gold.fact_ps_service_execution IS
  'Grain: 1 baris per unit per rencana PS harian. Konteks tambahan (jam henti terjadwal) untuk analisis PA, di luar 3 pertanyaan pilot inti.';

CREATE TABLE gold.fact_hm_reading (
    fact_key                   BIGINT PRIMARY KEY, -- surrogate key: isi via SEQUENCE/IDENTITY/AUTO_INCREMENT sesuai mesin yang dipilih
    unit_key                      BIGINT NOT NULL REFERENCES gold.dim_unit(unit_key),
    reading_date_key                 INTEGER NOT NULL REFERENCES gold.dim_date(date_key),
    meas_reading                       NUMERIC,
    hm_manual                            NUMERIC,
    deviation                              NUMERIC,
    business_period                          DATE NOT NULL,
    publication_key                            BIGINT NOT NULL REFERENCES gold.publication_log(publication_key),
    source_file                                  TEXT NOT NULL,
    source_business_period                         DATE NOT NULL
);
COMMENT ON TABLE gold.fact_hm_reading IS
  'Grain: 1 baris per pembacaan HM per unit. Konteks tambahan (jam operasi) di luar 3 pertanyaan pilot inti.';