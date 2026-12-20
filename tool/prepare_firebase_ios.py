"""Normalize Codemagic Firebase client configuration without logging values."""
import base64
import json
import os
import plistlib
import sys
from pathlib import Path

KEYS = {
    "FIREBASE_PROJECT_ID": "PROJECT_ID",
    "FIREBASE_MESSAGING_SENDER_ID": "GCM_SENDER_ID",
    "FIREBASE_STORAGE_BUCKET": "STORAGE_BUCKET",
    "FIREBASE_IOS_API_KEY": "API_KEY",
    "FIREBASE_IOS_APP_ID": "GOOGLE_APP_ID",
    "FIREBASE_IOS_BUNDLE_ID": "BUNDLE_ID",
}


def parse(raw):
    for _ in range(4):
        raw = raw.strip().removeprefix("\ufeff").strip()
        if raw.startswith("SMARTCLOTHES_IOS_CONFIG="):
            raw = raw.partition("=")[2]
            continue
        if raw.startswith("'") and raw.endswith("'"):
            raw = raw[1:-1]
            continue
        if raw.startswith(("{", '"')):
            obj = json.loads(raw)
            if isinstance(obj, str):
                raw = obj
                continue
            return obj
        if raw.startswith("<"):
            return plistlib.loads(raw.encode())
        if raw.startswith("FIREBASE_"):
            return dict(line.strip().split("=", 1) for line in raw.splitlines()
                        if line.strip() and not line.strip().startswith("#"))
        decoded = base64.b64decode("".join(raw.split()), validate=True)
        if decoded.startswith(b"bplist"):
            return plistlib.loads(decoded)
        raw = decoded.decode("utf-8-sig")
    raise ValueError()


def normalize(raw, bundle):
    try:
        obj = parse(raw)
        if not isinstance(obj, dict):
            raise ValueError()
    except Exception:
        sys.exit("HATA: SMARTCLOTHES_IOS_CONFIG okunamadı. JSON veya iOS GoogleService-Info.plist içeriğini kullanın.")
    result = {}
    for key, alias in KEYS.items():
        value = obj.get(key, obj.get(alias))
        if not isinstance(value, (str, int)) or isinstance(value, bool):
            sys.exit("HATA: eksik veya geçersiz alan: " + key)
        value = str(value).strip().strip("\"'").strip()
        if not value or any(c.isspace() for c in value):
            sys.exit("HATA: boş veya geçersiz alan: " + key)
        result[key] = value
    if result["FIREBASE_IOS_BUNDLE_ID"] != bundle:
        sys.exit("HATA: Firebase iOS bundle kimliği eşleşmiyor.")
    if result["FIREBASE_PROJECT_ID"] != "smartclothes-db3e6":
        sys.exit("HATA: Firebase proje kimliği eşleşmiyor.")
    if not result["FIREBASE_IOS_APP_ID"].startswith(
            "1:" + result["FIREBASE_MESSAGING_SENDER_ID"] + ":ios:"):
        sys.exit("HATA: iOS uygulama kimliği ve gönderen kimliği eşleşmiyor.")
    return result


if __name__ == "__main__":
    config = normalize(os.environ.get("SMARTCLOTHES_IOS_CONFIG", ""), os.environ["BUNDLE_ID"])
    os.umask(0o077)
    Path("firebase.env.json").write_text(json.dumps(config), encoding="utf-8")
    print("Firebase iOS yapılandırması tamam.")
