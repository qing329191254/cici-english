import json
import os
import urllib.request

BASE = "http://127.0.0.1/api/v1"
DOCX = "/tmp/luke-import/26秋鲁科版三上单词正序答案（单词表）.docx"


def main() -> None:
    req = urllib.request.Request(
        f"{BASE}/auth/login",
        data=json.dumps({"username": "admin", "password": os.environ["ADMIN_PASSWORD"]}).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req) as resp:
        token = json.load(resp)["access_token"]

    boundary = "----ciciBoundary7MA4YWxkTrZu0gW"
    with open(DOCX, "rb") as f:
        file_bytes = f.read()
    body = (
        (
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="format"\r\n\r\n'
            "word_list\r\n"
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="file"; filename="word.docx"\r\n'
            "Content-Type: application/octet-stream\r\n\r\n"
        ).encode()
        + file_bytes
        + f"\r\n--{boundary}--\r\n".encode()
    )
    req2 = urllib.request.Request(
        f"{BASE}/admin/books/import/preview",
        data=body,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
        },
        method="POST",
    )
    with urllib.request.urlopen(req2) as resp:
        data = json.load(resp)
    print(
        data["suggested_title"],
        data["entry_count"],
        data["unit_count"],
        data["conflict_unit_count"],
    )


if __name__ == "__main__":
    main()
