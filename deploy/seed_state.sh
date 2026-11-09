#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# 一次性：把目前 repo 裡的作品池與歷史當日檔放進狀態 bucket
#
#   bash deploy/seed_state.sh
#
# GitHub 時代這兩樣是 commit 在 repo 裡的（最後一次是 2026-11-06 的當日檔）。
# 搬到 Cloud Run 之後改存在 bucket，第一次跑 job 前要先把它們放上去，
# 不然 job 會從空的作品池開始、網站上的歷史當日檔也會不見。
#
# bucket 裡已經有 pool.json 就拒絕執行，避免拿 repo 的舊版蓋掉 job 跑出來的新版。
# ─────────────────────────────────────────────────────────────
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck disable=SC1091
source deploy/config.env

B="gs://${STATE_BUCKET}"
if gcloud storage ls "${B}/pool.json" >/dev/null 2>&1; then
  echo "${B}/pool.json 已經存在，不覆蓋。真的要重灌請先手動刪掉它。" >&2
  exit 1
fi

gcloud storage cp output/pool.json "${B}/pool.json"
gcloud storage cp web/data/*.json "${B}/data/"
echo "已放入 ${B}：pool.json 與 $(ls web/data/*.json | wc -l | tr -d ' ') 個當日檔"
