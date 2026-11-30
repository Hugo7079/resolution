# 每日任務搬到 Google Cloud Run Jobs

完整說明（架構、費用、第一次設定、常用操作）在 AInews repo 的 `deploy/README.md`，
兩個專案放在同一個 Google Cloud 專案，計費帳戶用既有的「Firebase Payment」。

本 repo 要做的：

```bash
# 1. 金鑰（d8ai gateway、Cloudflare）
cp deploy/resolution.env.example deploy/resolution.env
bash deploy/secrets.sh

# 2. 一次性：把 repo 裡的作品池與歷史當日檔放進 bucket
bash deploy/seed_state.sh

# 3. 部署 job 與排程（之後改程式就再跑）
bash deploy/deploy.sh
```

`deploy/config.env` 要跟 AInews repo 的一模一樣。

## 跟 GitHub Actions 版的差別

- 作品池（`output/pool.json`）與當日檔（`web/data/`）不再 commit 回 repo，
  改存在 `gs://<專案>-resolution-state`，由 `docker/state_sync.py` 開跑前拉、跑完推。
  repo 裡的這兩樣停在 2026-11-06，之後以 bucket 為準。
  要拿回本機看：`gcloud storage cp -r gs://d8-daily-jobs-resolution-state/data/* web/data/`
- Firebase Hosting 由 job 最後一步部署，不用金鑰（job 的 service account 已被授權）。
- exit code 規則不變：2 = 缺今日一件，照樣部署，但 job 標紅。
