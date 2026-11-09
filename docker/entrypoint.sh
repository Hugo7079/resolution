#!/bin/sh
# ─────────────────────────────────────────────────────────────
# 容器進入點（Cloud Run Job）
#
#   job      跑一次完整流程，exit code 決定 Cloud Run 上是綠是紅（預設）
#   sh       開 shell 或執行 sh -c "..."，除錯用
#
# 流程跟原本的 GitHub Actions 一樣，只是「存回 repo」換成「存回 bucket」：
#   1. 還原：bucket 的 pool.json → output/，bucket 的 data/ → web/data/（docker/state_sync.py）
#   2. 跑 pipeline
#        0 = 正常            → 部署、存回、回 0
#        2 = 缺「今日一件」  → 照樣部署、存回，再回 2（job 標紅，看得見）
#        其他 = 失敗          → 不部署、不存回（寧可停在昨天，也不推空白上線）
#   3. 部署 Firebase Hosting（resolution-0000）
#   4. 存回 bucket
#
# 環境變數：
#   RES_STATE_BUCKET     存作品池與當日檔的 bucket 名稱（沒設就跳過還原與存回，本機測試用）
#   RES_SECRETS_FILE     KEY=VALUE 金鑰檔（預設 /secrets/resolution.env，不存在就略過）
#   RES_FIREBASE_PROJECT 部署目標（預設 resolution-0000）
#   RES_DATE / RES_DAYS  等同原本手動觸發的 date / days 參數，留空 = 照排程預設
#   RES_SKIP_DEPLOY      1 = 不部署（本機測試用）
# ─────────────────────────────────────────────────────────────
set -eu

MODE="${1:-job}"
[ "$#" -gt 0 ] && shift || true

APP=/app
FIREBASE_PROJECT="${RES_FIREBASE_PROJECT:-resolution-0000}"

log() { echo "[resolution] $(date '+%Y-%m-%d %H:%M:%S %Z') $*"; }

# 金鑰檔：一行一個 KEY=VALUE，# 開頭是註解。值不要加引號（會被當成值的一部分）。
SECRETS_FILE="${RES_SECRETS_FILE:-/secrets/resolution.env}"
if [ -f "$SECRETS_FILE" ]; then
  n=0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    export "$line"
    n=$((n + 1))
  done < "$SECRETS_FILE"
  log "已從 ${SECRETS_FILE} 載入 ${n} 個金鑰"
fi

restore_state() {
  if [ -z "${RES_STATE_BUCKET:-}" ]; then
    log "沒設 RES_STATE_BUCKET，跳過還原（只用 image 內建的資料）"
    return 0
  fi
  # 拉失敗會讓整個 job 失敗（set -e）：不能拿空的作品池去跑
  python3 /usr/local/lib/state_sync.py pull
}

save_state() {
  if [ -z "${RES_STATE_BUCKET:-}" ]; then
    return 0
  fi
  # 存回失敗不擋整個 job（跟原本 commit 那步的 continue-on-error 一樣），但要看得見
  python3 /usr/local/lib/state_sync.py push \
    || log "錯誤：存回 bucket 失敗，明天的作品池會少掉今天的變動"
}

deploy_hosting() {
  if [ "${RES_SKIP_DEPLOY:-0}" = "1" ]; then
    log "RES_SKIP_DEPLOY=1，不部署"
    return 0
  fi
  log "部署 Firebase Hosting（${FIREBASE_PROJECT}）"
  # 沒有登入檔也沒有金鑰：firebase-tools 會用 Cloud Run job 的 service account
  # （Application Default Credentials）。權限設定見 deploy/README.md。
  cd "$APP"
  firebase deploy --only hosting --project "$FIREBASE_PROJECT" --non-interactive \
    --message "Cloud Run $(date '+%Y-%m-%d')"
}

run_job() {
  restore_state

  set --
  [ -n "${RES_DATE:-}" ] && set -- "$@" --date "$RES_DATE"
  [ -n "${RES_DAYS:-}" ] && set -- "$@" --days "$RES_DAYS"

  log "開始執行 pipeline $*"
  set +e
  python3 "$APP/src/pipeline.py" "$@"
  code=$?
  set -e

  if [ "$code" != "0" ] && [ "$code" != "2" ]; then
    log "pipeline 失敗（exit=${code}），不部署、不存回"
    exit "$code"
  fi

  deploy_hosting
  save_state

  if [ "$code" = "2" ]; then
    reason="$(cat "$APP/output/last_failure.txt" 2>/dev/null || echo '原因未記錄')"
    log "當日檔已發布，但今天沒有「今日一件」—— ${reason}"
    if [ -s "$APP/output/last_failure_detail.md" ]; then
      log "每個候選倒在哪裡："
      cat "$APP/output/last_failure_detail.md"
    fi
    exit 2
  fi
  log "完成"
}

case "$MODE" in
  job)
    run_job
    ;;
  sh|bash|shell)
    if [ "$#" -gt 0 ]; then
      exec /bin/sh "$@"
    fi
    exec /bin/sh
    ;;
  *)
    exec "$MODE" "$@"
    ;;
esac
