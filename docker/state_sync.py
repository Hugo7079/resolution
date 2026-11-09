"""
作品池與歷史當日檔 ↔ Cloud Storage bucket
=========================================

GitHub Actions 時代是把 web/data/ 與 output/pool.json commit 回 repo，
隔天乾淨的機器 checkout 下來就有。Cloud Run Job 沒有 repo 可 commit，
改成每次開跑前從 bucket 拉下來、跑完推回去。

  python3 state_sync.py pull   bucket → 本機（拉失敗就整個 job 失敗，
                               不能拿空的作品池去跑、再把空池推回去蓋掉好的）
  python3 state_sync.py push   本機 → bucket（只傳內容有變的檔）

bucket 版面：
  gs://<RES_STATE_BUCKET>/pool.json
  gs://<RES_STATE_BUCKET>/data/YYYY-MM-DD.json ...

不用 Cloud Run 的 bucket 掛載（gcsfuse）：非 root 使用者的寫入權限與
「沒有目錄佔位物件時 data/ 看不見」都要另外調參數，直接呼叫 API 比較單純。
google-cloud-storage 是 firebase-admin 的相依套件，不用另外裝。
"""

from __future__ import annotations

import base64
import hashlib
import os
import sys
from pathlib import Path

from google.cloud import storage

APP = Path(os.getenv("RES_APP_DIR", "/app"))
POOL = APP / "output" / "pool.json"
DATA = APP / "web" / "data"


def _md5_b64(path: Path) -> str:
    return base64.b64encode(hashlib.md5(path.read_bytes()).digest()).decode()


def _bucket() -> storage.Bucket:
    name = os.environ["RES_STATE_BUCKET"]
    return storage.Client().bucket(name)


def pull() -> None:
    bucket = _bucket()

    pool = bucket.blob("pool.json")
    if pool.exists():
        POOL.parent.mkdir(parents=True, exist_ok=True)
        pool.download_to_filename(POOL)
        print(f"[state] 已還原作品池（{POOL.stat().st_size} bytes）")
    else:
        print("[state] 警告：bucket 裡沒有 pool.json，今天會從空的作品池開始")

    DATA.mkdir(parents=True, exist_ok=True)
    n = 0
    for blob in bucket.client.list_blobs(bucket, prefix="data/"):
        name = blob.name[len("data/"):]
        if not name or "/" in name:
            continue
        blob.download_to_filename(DATA / name)
        n += 1
    print(f"[state] 已還原當日檔 {n} 個")


def push() -> None:
    bucket = _bucket()
    remote = {b.name: b.md5_hash for b in bucket.client.list_blobs(bucket)}

    files = [(POOL, "pool.json")] if POOL.exists() else []
    files += [(p, f"data/{p.name}") for p in sorted(DATA.glob("*.json"))]

    sent = 0
    for local, key in files:
        if remote.get(key) == _md5_b64(local):
            continue
        bucket.blob(key).upload_from_filename(local, content_type="application/json")
        sent += 1
    print(f"[state] 已存回 bucket：{sent} 個檔有變動（共 {len(files)} 個）")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "pull":
        pull()
    elif cmd == "push":
        push()
    else:
        sys.exit("用法：state_sync.py pull|push")
