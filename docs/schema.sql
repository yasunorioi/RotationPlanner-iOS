-- ============================================================
-- 出荷管理ロット管理システム DB スキーマ
-- iPhone + AirTag ベースの穀物出荷トレーサビリティ
-- ============================================================
-- 設計前提:
--   - ロット = ダンプトラック1台分
--   - 同一荷主のほ場は1ロットに混載OK（異荷主は混入事故）
--   - ほ場特定: オペレータiPhone GPS → rotation-planner gps_matcher
--   - トラック特定: AirTag UUID
--   - JA引渡し: NFCタッチ（iPhone → iPad）
--   - rotation-planner とは別DB。field_id は値として保存（FK制約なし）
-- ============================================================

PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

-- ------------------------------------------------------------
-- 荷主（農家・地主）
-- rotation-planner に owner 概念が入るまでの暫定管理
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS owners (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    name        TEXT    NOT NULL,               -- 「田中農場」等
    code        TEXT    UNIQUE,                 -- 短縮コード（T001等）
    phone       TEXT,
    notes       TEXT,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime')),
    updated_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))
);

-- ------------------------------------------------------------
-- トラック（ダンプ）
-- AirTag UUID で物理的に紐付け
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS trucks (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    name        TEXT    NOT NULL,               -- 「ダンプ3号」等
    airtag_uuid TEXT    UNIQUE,                 -- AirTag の UUID
    capacity_kg REAL,                           -- 最大積載量(kg)
    notes       TEXT,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime')),
    updated_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))
);

-- ------------------------------------------------------------
-- ロット
-- ライフサイクル: draft → confirmed → delivered
--   draft:     積み下ろし中（ほ場追加可能）
--   confirmed: 積み込み完了（トラック出発）
--   delivered: JA引渡し完了（NFCタッチ）
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lots (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    owner_id    INTEGER NOT NULL REFERENCES owners(id),
    truck_id    INTEGER NOT NULL REFERENCES trucks(id),
    crop_type   TEXT,                           -- 「秋まき小麦」「うるち米」等
    crop_year   INTEGER,                        -- 収穫年度
    status      TEXT    NOT NULL DEFAULT 'draft'
                        CHECK (status IN ('draft', 'confirmed', 'delivered', 'cancelled')),
    confirmed_at TEXT,                          -- 積み込み完了時刻
    delivered_at TEXT,                          -- JA引渡し時刻
    weight_kg   REAL,                           -- 計量値(kg) JA計量後に記入
    moisture_pct REAL,                          -- 水分率(%) JA計測後に記入
    notes       TEXT,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime')),
    updated_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))
);

CREATE INDEX idx_lots_owner   ON lots(owner_id);
CREATE INDEX idx_lots_status  ON lots(status);
CREATE INDEX idx_lots_crop_year ON lots(crop_year);

-- ------------------------------------------------------------
-- ロット×ほ場（どのほ場の穀物がこのロットに入っているか）
-- field_id, field_code は rotation-planner の値を冗長保存
-- rotation-planner が落ちていてもロット台帳として単独で読める
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lot_fields (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    lot_id      INTEGER NOT NULL REFERENCES lots(id) ON DELETE CASCADE,
    field_id    INTEGER,                        -- rotation-planner fields.id
    field_code  TEXT,                           -- rotation-planner fields.field_code（F001等）
    field_name  TEXT,                           -- 表示用（「本田3番」等）
    area_ha     REAL,                           -- ほ場面積（参考値）
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime')),
    UNIQUE(lot_id, field_id)
);

CREATE INDEX idx_lot_fields_lot   ON lot_fields(lot_id);
CREATE INDEX idx_lot_fields_field ON lot_fields(field_id);

-- ------------------------------------------------------------
-- イベントログ（全操作の時系列記録）
-- イベントソーシング: ロットの全ライフサイクルを追跡可能
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lot_events (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    lot_id      INTEGER NOT NULL REFERENCES lots(id) ON DELETE CASCADE,
    event_type  TEXT    NOT NULL
                        CHECK (event_type IN (
                            'created',          -- ロット作成（最初の積み下ろし時に自動生成）
                            'unload',           -- コンバイン→ダンプ積み下ろし
                            'load_complete',    -- 積み込み完了（トラック出発）
                            'nfc_handoff',      -- JA引渡し（NFCタッチ）
                            'weight_recorded',  -- 計量値記録
                            'cancelled'         -- キャンセル
                        )),
    operator_id INTEGER,                        -- 操作した人（将来: users テーブル参照）
    lat         REAL,                           -- GPS緯度
    lon         REAL,                           -- GPS経度
    field_id    INTEGER,                        -- GPS→gps_matcherで自動判定（unload時）
    field_code  TEXT,                           -- 同上
    truck_id    INTEGER REFERENCES trucks(id),
    -- NFC引渡し用
    receiver_terminal_id INTEGER REFERENCES ja_terminals(id),
    nfc_session_id TEXT,                        -- NFCタッチのユニークID
    -- 計量用
    weight_kg   REAL,
    moisture_pct REAL,
    -- 汎用
    notes       TEXT,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))
);

CREATE INDEX idx_lot_events_lot  ON lot_events(lot_id);
CREATE INDEX idx_lot_events_type ON lot_events(event_type);
CREATE INDEX idx_lot_events_time ON lot_events(created_at);

-- ------------------------------------------------------------
-- JA受入端末（iPad）
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ja_terminals (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    name        TEXT    NOT NULL,               -- 「○○JA 第1受入口」
    location    TEXT,                           -- 設置場所
    device_id   TEXT    UNIQUE,                 -- iPad のデバイスID
    is_active   INTEGER NOT NULL DEFAULT 1,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime')),
    updated_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))
);

-- ------------------------------------------------------------
-- ビュー: ロット一覧（よく使うJOIN）
-- ------------------------------------------------------------
CREATE VIEW IF NOT EXISTS v_lot_summary AS
SELECT
    l.id            AS lot_id,
    l.status,
    l.crop_type,
    l.crop_year,
    o.name          AS owner_name,
    o.code          AS owner_code,
    t.name          AS truck_name,
    l.weight_kg,
    l.moisture_pct,
    l.confirmed_at,
    l.delivered_at,
    l.created_at,
    GROUP_CONCAT(lf.field_code, ', ') AS field_codes,
    COUNT(lf.id)    AS field_count
FROM lots l
JOIN owners o ON o.id = l.owner_id
JOIN trucks t ON t.id = l.truck_id
LEFT JOIN lot_fields lf ON lf.lot_id = l.id
GROUP BY l.id;

-- ------------------------------------------------------------
-- ビュー: 本日のロットイベント
-- ------------------------------------------------------------
CREATE VIEW IF NOT EXISTS v_today_events AS
SELECT
    e.*,
    l.status        AS lot_status,
    o.name          AS owner_name,
    t.name          AS truck_name
FROM lot_events e
JOIN lots l ON l.id = e.lot_id
JOIN owners o ON o.id = l.owner_id
LEFT JOIN trucks t ON t.id = e.truck_id
WHERE date(e.created_at) = date('now', 'localtime');
