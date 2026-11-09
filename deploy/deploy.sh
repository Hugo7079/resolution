#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# 部署 resolution 每日任務到 Cloud Run Job，並設定每天自動觸發
#
#   bash deploy/deploy.sh
#
# 改了程式（含 web/ 前端）就再跑一次：重新 build image、更新 job。
# 注意：前端改動要等下一次 job 跑完才會上線（job 最後一步才部署 Hosting），
# 急的話部署完立刻手動執行一次 job。
#
# 前提：已跑過 AInews repo 的 deploy/bootstrap.sh，以及本 repo 的
#       deploy/secrets.sh、deploy/seed_state.sh
# ─────────────────────────────────────────────────────────────
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck disable=SC1091
source deploy/config.env

JOB=resolution-daily
P=(--project "$PROJECT_ID")
SA="${JOB_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

REV=$(git rev-parse --short HEAD 2>/dev/null || echo nogit)
git diff --quiet HEAD 2>/dev/null || REV="${REV}-dirty"
IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${AR_REPO}/resolution:${REV}-$(date +%Y%m%d-%H%M%S)"

echo "== 1. build ${IMAGE}"
gcloud builds submit "${P[@]}" --region "$REGION" \
  --config deploy/cloudbuild.yaml --substitutions "_IMAGE=${IMAGE}" .

echo "== 2. 更新 Cloud Run Job ${JOB}"
# --max-retries 0：exit 2（缺今日一件）時內容已經上線，重跑只會重挑、重部署，不如讓它紅著給人看。
# --task-timeout 40m：跟原本 GitHub Actions 的上限一樣。
# 手動補跑某一天：gcloud run jobs execute resolution-daily ... --update-env-vars RES_DATE=2026-11-07
gcloud run jobs deploy "$JOB" "${P[@]}" --region "$REGION" \
  --image "$IMAGE" \
  --service-account "$SA" \
  --args job \
  --tasks 1 --max-retries 0 --task-timeout 40m \
  --cpu 1 --memory 2Gi \
  --set-env-vars "^|^RES_LLM_PROVIDER=mistral|RES_STATE_BUCKET=${STATE_BUCKET}|RES_FIREBASE_PROJECT=${RES_FIREBASE_PROJECT}|TZ=Asia/Taipei" \
  --set-secrets "/secrets/resolution.env=resolution-env:latest"

echo "== 3. 排程 ${RES_SCHEDULE}（Asia/Taipei）"
TRIGGER="${JOB}-trigger"
URI="https://run.googleapis.com/v2/projects/${PROJECT_ID}/locations/${REGION}/jobs/${JOB}:run"
ARGS=(--location "$REGION" --schedule "$RES_SCHEDULE" --time-zone "Asia/Taipei"
      --uri "$URI" --http-method POST --oauth-service-account-email "$SA")
if gcloud scheduler jobs describe "$TRIGGER" "${P[@]}" --location "$REGION" >/dev/null 2>&1; then
  gcloud scheduler jobs update http "$TRIGGER" "${P[@]}" "${ARGS[@]}"
else
  gcloud scheduler jobs create http "$TRIGGER" "${P[@]}" "${ARGS[@]}"
fi

echo
echo "完成。立刻手動跑一次："
echo "  gcloud run jobs execute ${JOB} --project ${PROJECT_ID} --region ${REGION}"
