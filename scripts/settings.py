#!/usr/bin/env python3
"""Print the hub's settings as Docker Compose resolves them, as shell code.

    eval "$(scripts/settings.py [env-file])"        (default: .env)

Compose is the only reader of the env file and of the defaults in
compose.yaml. The other scripts take their values from here instead of
reading .env themselves. Values are quoted for the shell.
"""

import json
import shlex
import subprocess
import sys
from urllib.parse import urlsplit

env_file = sys.argv[1] if len(sys.argv) > 1 else ".env"
result = subprocess.run(
    ["docker", "compose", "--env-file", env_file, "config", "--format", "json"],
    capture_output=True,
    text=True,
)
if result.returncode != 0:
    sys.exit(f"docker compose --env-file {env_file} config failed:\n{result.stderr.strip()}")

model = json.loads(result.stdout)
hub = model["services"]["hub"]
env = hub.get("environment") or {}
mounts = {v["target"]: v["source"] for v in hub.get("volumes", []) if v.get("type") == "bind"}
port = hub["ports"][0]
public_url = env.get("JHUB_PUBLIC_URL") or ""
devices = hub.get("deploy", {}).get("resources", {}).get("reservations", {}).get("devices")

settings = {
    "COMPOSE_PROJECT_NAME": model["name"],
    "JHUB_IMAGE": hub["image"],
    "JHUB_AUTH": env.get("JHUB_AUTH", ""),
    "JHUB_BIND_IP": port.get("host_ip", "0.0.0.0"),
    "JHUB_PORT": port["published"],
    "JHUB_PUBLIC_URL": public_url,
    # The host name browsers use: from the public address, else the certificate's name.
    "JHUB_HOST": urlsplit(public_url).hostname or env.get("TLS_CERT_NAME") or "localhost",
    "TLS_CERT_NAME": env.get("TLS_CERT_NAME") or "",
    # Empty unless compose.tls.yaml is in COMPOSE_FILE.
    "LETSENCRYPT_DIR": mounts.get("/etc/letsencrypt", ""),
    "JHUB_HOME_DIR": mounts["/home"],
    "JHUB_SHARED_DIR": mounts["/mnt/shared"],
    "JHUB_SITE_DIR": mounts["/srv/jhub"],
    "JHUB_SHARED_GROUP": env.get("JHUB_SHARED_GROUP", ""),
    "JHUB_SHARED_GID": env.get("JHUB_SHARED_GID", ""),
    # "yes" if compose.gpu.yaml is in COMPOSE_FILE.
    "JHUB_GPU": "yes" if devices else "",
    "JHUB_TEST_PASSWORD": env.get("JHUB_TEST_PASSWORD") or "",
    "JHUB_TEST_ADMIN_PASSWORD": env.get("JHUB_TEST_ADMIN_PASSWORD") or "",
}
for name, value in settings.items():
    print(f"{name}={shlex.quote(str(value))}")
