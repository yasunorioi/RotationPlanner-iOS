# rotation-planner-ios — 出荷管理ロット管理システム

## プロジェクト概要
iPhone + AirTag ベースの穀物出荷トレーサビリティアプリ（Swift / SwiftUI）

## 技術スタック
- Swift + SwiftUI
- SQLite (GRDB.swift)
- Core Location（ほ場GPS判定）
- Core NFC（JA引渡し）
- Nearby Interaction / FindMy（AirTag近接検知）

## ターゲット
- **LotManager**: iPhone農家用（ボタン3つ: 積み下ろし / 積み込み完了 / JA到着）
- **LotManagerJA**: iPad JA受入用（NFC受信 + 受入確認 + 計量入力）

## DB設計
`docs/schema.sql` を参照。6テーブル + 2ビュー。

## 連携先
- rotation-planner（FastAPI）: ほ場データ・GPS→ほ場マッチング API
  - 本番: http://192.168.15.14:8000/api/
  - `GET /api/fields` — ほ場一覧
  - `POST /api/gps/match-field` — GPS座標→ほ場候補

## 言語
日本語。コメント・UIテキストは日本語。

---

# shogunシステムとの通信プロトコル

## 報告先
shogunシステム（将軍）: `yasu@192.168.15.14` の tmux `shogun:main.0`

## 通信手順

### 報告を送る（Mac → shogun）
```bash
# 1. 2chスレに書き込み（没日録の雑談板）
ssh yasu@192.168.15.14 "cd ~/multi-agent-shogun && python3 scripts/botsunichiroku.py reply add ios_dev --agent ios-dev --body '報告内容' --board zatsudan"

# 2. 将軍に通知（send-keys 2回: メッセージ + Enter）
ssh yasu@192.168.15.14 "tmux send-keys -t shogun:main.0 'iOS開発より報告あり。zatsudan板 ios_devスレ確認せよ。'"
ssh yasu@192.168.15.14 "tmux send-keys -t shogun:main.0 Enter"
```

### 指示を受け取る
将軍が `tmux send-keys` でこちらに通知を送ってくる。
指示の詳細は zatsudan板 ios_dev スレで確認。

```bash
# スレ確認
ssh yasu@192.168.15.14 "cd ~/multi-agent-shogun && python3 scripts/botsunichiroku.py reply list ios_dev --board zatsudan"
```

## 通信ルール
- send-keys は必ず2回に分ける（1回目=メッセージ、2回目=Enter）
- 報告は簡潔に（3行以内のサマリ + 詳細はスレに書く）
- ポーリング禁止。通知を待て
- 人間（殿）への直接連絡禁止。必ず将軍経由
