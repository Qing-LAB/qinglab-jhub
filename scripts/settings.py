#!/usr/bin/env python3
"""Print the hub's settings as Docker Compose resolves them, as shell code.

    eval "$(scripts/settings.py [env-file])"        (default: .env)

Compose is the only reader of the env file and of the defaults in
compose.yaml; it refuses a missing env file. The other scripts take their
values from here instead of reading .env themselves. The paths inside the
container come from the qinglab_jhub package, like everywhere else, and are
printed under the package's names. Values are quoted for the shell.
"""

import json
import os
import shlex
import subprocess
import sys
from urllib.parse import urlsplit

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, "hub"))
sys.dont_write_bytecode = True  # leave no __pycache__ in the repository
import qinglab_jhub  # noqa: E402
from qinglab_jhub import CERT_DIR, HOME_ROOT, SHARED_DIR, SITE_DIR  # noqa: E402

env_file = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(REPO, ".env"))
result = subprocess.run(
    ["docker", "compose", "--env-file", env_file, "config", "--format", "json"],
    cwd=REPO,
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
    "JHUB_BIND_IP": port["host_ip"],
    "JHUB_PORT": port["published"],
    # The host name the scripts connect to: from the public address, else the
    # certificate's name, else (a plain-HTTP test instance) localhost.
    "JHUB_HOST": urlsplit(public_url).hostname or env.get("TLS_CERT_NAME") or "localhost",
    "TLS_CERT_NAME": env.get("TLS_CERT_NAME") or "",
    # Empty unless compose.tls.yaml is in COMPOSE_FILE.
    "LETSENCRYPT_DIR": mounts.get(CERT_DIR, ""),
    "JHUB_HOME_DIR": mounts[HOME_ROOT],
    "JHUB_SHARED_DIR": mounts[SHARED_DIR],
    "JHUB_SITE_DIR": mounts[SITE_DIR],
    "JHUB_SHARED_GROUP": env.get("JHUB_SHARED_GROUP", ""),
    "JHUB_SHARED_GID": env.get("JHUB_SHARED_GID", ""),
    # "yes" if compose.gpu.yaml is in COMPOSE_FILE.
    "JHUB_GPU": "yes" if devices else "",
    "JHUB_TEST_PASSWORD": env.get("JHUB_TEST_PASSWORD") or "",
    "JHUB_TEST_ADMIN_PASSWORD": env.get("JHUB_TEST_ADMIN_PASSWORD") or "",
}
# Paths inside the container.
for name in ("HOME_ROOT", "SHARED_DIR", "SITE_DIR", "USERS_FILE", "HOME_MARKER", "SHARED_MARKER", "PROXY_PID_FILE"):
    settings[name] = getattr(qinglab_jhub, name)
for name, value in settings.items():
    print(f"{name}={shlex.quote(str(value))}")
