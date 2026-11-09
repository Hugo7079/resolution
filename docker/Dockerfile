# ─────────────────────────────────────────────────────────────
# 解析度 Resolution — Cloud Run Job 用的執行環境
#
# 一次 job 做完 GitHub Actions 原本那四步：
#   從 bucket 拿回作品池與歷史當日檔 → 跑 pipeline → 存回 bucket → 部署 Firebase Hosting
# 細節見 docker/entrypoint.sh 與 deploy/README.md。
#
# 本機試 build（在專案根目錄）：
#   docker build -f docker/Dockerfile -t resolution:local .
# ─────────────────────────────────────────────────────────────
FROM python:3.12-slim-bookworm

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    TZ=Asia/Taipei

WORKDIR /app

RUN apt-get update \
 && apt-get install -y --no-install-recommends tzdata ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# 部署 Firebase Hosting 需要 firebase-tools（Node）。
# 只從官方 node image 拿 node 執行檔與 npm，不覆蓋 python image 的 /usr/local。
COPY --from=node:22-bookworm-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=node:22-bookworm-slim /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
# 釘 15.34.0：15.34.1 起部署前會先查 serviceusage，service account 沒有
# 「Service Usage Consumer」角色就 403（2026-10-22 在 GitHub Actions 上踩過）。
# deploy/README.md 已經替 job 的 service account 加了這個角色，要升級可以再評估。
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && npm install -g --no-fund --no-audit firebase-tools@15.34.0 \
 && npm cache clean --force \
 && firebase --version

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY src/ ./src/
COPY scripts/ ./scripts/
COPY web/ ./web/
COPY firebase.json .firebaserc ./
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY docker/state_sync.py /usr/local/lib/state_sync.py

RUN chmod +x /usr/local/bin/entrypoint.sh && mkdir -p /app/output

# 不用 root 跑。HOME 要可寫：firebase-tools 會在家目錄寫設定檔。
RUN groupadd -g 10001 resolution \
 && useradd -u 10001 -g 10001 -m -s /usr/sbin/nologin resolution \
 && chown -R resolution:resolution /app
USER resolution:resolution

# 金鑰一律不打包進 image：由 Cloud Run 把 Secret Manager 掛成檔案
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["job"]
