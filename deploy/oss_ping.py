from app.core import oss

print("configured", oss.is_configured())
if not oss.is_configured():
    raise SystemExit("OSS keys empty")

key = oss.object_key("healthcheck", "ping.txt")
oss.upload_bytes(key, b"cici-oss-ok", content_type="text/plain")
print("upload_ok", key)
print("OSS_OK")
