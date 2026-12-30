#!/usr/bin/env python3
"""Upload an APK or an ad hoc IPA to Firebase App Distribution and send it to a tester group.

Usage: firebase_distribute.py FILE VERSION
Environment: FIREBASE_SERVICE_ACCOUNT (the key JSON), FIREBASE_APP_ID, FIREBASE_GROUP (default testers).
"""
import json
import os
import sys
import time

from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

apk, version = sys.argv[1], sys.argv[2]
content_type = "application/vnd.android.package-archive" if apk.endswith(".apk") else "application/octet-stream"
app_id = os.environ["FIREBASE_APP_ID"]
group = os.environ.get("FIREBASE_GROUP", "testers")
number = app_id.split(":")[1]
info = json.loads(os.environ["FIREBASE_SERVICE_ACCOUNT"])
creds = service_account.Credentials.from_service_account_info(
    info, scopes=["https://www.googleapis.com/auth/cloud-platform"])
s = AuthorizedSession(creds)
base = "https://firebaseappdistribution.googleapis.com"

r = s.post(
    f"{base}/upload/v1/projects/{number}/apps/{app_id}/releases:upload",
    data=open(apk, "rb"),
    headers={
        "X-Goog-Upload-Protocol": "raw",
        "X-Goog-Upload-File-Name": os.path.basename(apk),
        "Content-Type": content_type,
    },
)
r.raise_for_status()
op = r.json()["name"]
for _ in range(60):
    o = s.get(f"{base}/v1/{op}").json()
    if o.get("done"):
        break
    time.sleep(5)
else:
    sys.exit("Firebase did not finish processing the upload")
if "error" in o:
    sys.exit(f"Firebase rejected the upload: {o['error']}")
release = o["response"]["release"]["name"]
print("Firebase release", release, o["response"]["result"])

s.patch(f"{base}/v1/{release}?updateMask=releaseNotes.text",
        json={"releaseNotes": {"text": f"Version {version}"}}).raise_for_status()
s.post(f"{base}/v1/{release}:distribute", json={"groupAliases": [group]}).raise_for_status()
print("Sent to group", group)
