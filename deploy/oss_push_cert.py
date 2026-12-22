#!/usr/bin/env python3
"""把 acme.sh 签发/续期后的证书推送到 OSS Bucket 的自定义域名（证书托管）。

用法（由 acme.sh 的 --reloadcmd 调用，也可手动执行）：
    /opt/cici-english/server/.venv/bin/python /opt/cici-english/deploy/oss_push_cert.py \
        dl.cicilongkou.cn /root/.acme.sh/dl.cicilongkou.cn/fullchain.cer \
        /root/.acme.sh/dl.cicilongkou.cn/dl.cicilongkou.cn.key

AccessKey 读取 /opt/cici-english/server/.env（需要该 RAM 用户有 Bucket CNAME 管理权限）。
"""

from __future__ import annotations

import sys
from pathlib import Path

import oss2
from dotenv import dotenv_values
from oss2.models import CertInfo, PutBucketCnameRequest

ENV_FILE = Path("/opt/cici-english/server/.env")


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(__doc__)
        return 2
    domain, cert_path, key_path = argv[1], Path(argv[2]), Path(argv[3])
    env = dotenv_values(ENV_FILE)
    auth = oss2.AuthV4(env["OSS_ACCESS_KEY_ID"], env["OSS_ACCESS_KEY_SECRET"])
    bucket = oss2.Bucket(
        auth,
        env.get("OSS_ENDPOINT", "https://oss-cn-qingdao.aliyuncs.com"),
        env["OSS_BUCKET"],
        region=env.get("OSS_REGION", "cn-qingdao"),
    )
    cert = CertInfo(
        certificate=cert_path.read_text(encoding="utf-8"),
        private_key=key_path.read_text(encoding="utf-8"),
        force=True,
    )
    bucket.put_bucket_cname(PutBucketCnameRequest(domain, cert))
    print(f"OSS 域名证书已更新: {domain}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
