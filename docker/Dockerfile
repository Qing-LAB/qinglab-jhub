# syntax=docker/dockerfile:1
#
# qinglab-jhub: a JupyterHub research server with university login (OIDC or CAS).
#
# The image holds software only. Homes, shared data, the user list and the
# hub's state are mounted from the host (see compose.yaml), so rebuilding or
# replacing the image never touches user data.
#
# The versions of the main components are pinned here; change them on
# purpose. Their dependencies are resolved at each build, so every build is
# tested before it goes live (docs/operations.md).

# CUDA base: keep its version at or below what the host driver supports
# (nvidia-smi shows "CUDA Version"); newer images refuse to start.
ARG CUDA_IMAGE=nvidia/cuda:13.2.1-devel-ubuntu24.04
# configurable-http-proxy 5.x needs Node 22+; Ubuntu 24.04 ships Node 18.
ARG NODE_IMAGE=node:22.23.5-bookworm-slim
ARG UV_IMAGE=ghcr.io/astral-sh/uv:0.13.13
# Miniforge: conda and mamba, set to the conda-forge channel.
ARG MINIFORGE_IMAGE=condaforge/miniforge3:26.9.4-2

FROM ${NODE_IMAGE} AS proxy
ARG CHP_VERSION=5.4.0
RUN npm install -g "configurable-http-proxy@${CHP_VERSION}" && npm cache clean --force

FROM ${UV_IMAGE} AS uv

FROM ${MINIFORGE_IMAGE} AS conda

FROM ${CUDA_IMAGE}

ARG JUPYTERHUB_VERSION=6.3.0
ARG JUPYTERLAB_VERSION=4.7.0
ARG SERVER_PROXY_VERSION=4.6.1
ARG MARIMO_VERSION=0.26.1
ARG MARIMO_EXT_VERSION=0.5.1
ARG IPYKERNEL_VERSION=7.4.0
# JupyterHub's official OAuth/OIDC login package.
ARG OAUTHENTICATOR_VERSION=17.6.0
# CAS client library, used only when JHUB_AUTH=cas.
ARG PYTHON_CAS_VERSION=1.7.2
# Build backend that packages hub/qinglab_jhub (hub/pyproject.toml).
ARG SETUPTOOLS_VERSION=84.2.1

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    HUB_VENV=/opt/jupyterhub/venv

# Ubuntu 24.04 images ship a user "ubuntu" with uid 1000, which would clash
# with real accounts from users.txt.
RUN userdel --remove ubuntu 2>/dev/null || true; groupdel ubuntu 2>/dev/null || true

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget git git-lfs openssh-client rsync \
        build-essential cmake pkg-config gfortran \
        python3 python3-dev python3-venv python-is-python3 \
        vim nano less htop tmux screen tree zip unzip bzip2 xz-utils file \
        tzdata procps iproute2 \
    && rm -rf /var/lib/apt/lists/*

# Node and the JupyterHub proxy, from the stage above.
COPY --from=proxy /usr/local/bin/node /usr/local/bin/node
COPY --from=proxy /usr/local/lib/node_modules/configurable-http-proxy \
                  /usr/local/lib/node_modules/configurable-http-proxy
RUN ln -s /usr/local/lib/node_modules/configurable-http-proxy/bin/configurable-http-proxy \
          /usr/local/bin/configurable-http-proxy

# uv for everyone: users install their own Python versions and venvs in their homes.
COPY --from=uv /uv /uvx /usr/local/bin/

# conda and mamba for everyone, owned by root. Users' environments and
# downloads go to ~/.conda: conda goes there by itself when it can't write
# /opt/conda, mamba only when the settings name it. conda's own hook gives
# login shells (terminals) the conda and mamba commands and conda activate.
# conda-forge is Miniforge's only channel. The channel name "defaults" keeps
# its meaning, Anaconda's repository: pointing it at conda-forge would make
# conda write "defaults" into the environment files users export.
COPY --from=conda /opt/conda /opt/conda
RUN ln -s /opt/conda/etc/profile.d/conda.sh /etc/profile.d/conda.sh \
 && /opt/conda/bin/conda config --system --add envs_dirs '~/.conda/envs' \
 && /opt/conda/bin/conda config --system --add pkgs_dirs '~/.conda/pkgs'

# The hub's software and the basic JupyterLab environment, in one venv. It is
# relocatable: a user's named server runs from a copy of it in their home,
# ~/.jupyter-envs/<name>, which they can extend (hub/qinglab_jhub/spawner.py).
RUN uv venv --relocatable --python /usr/bin/python3 "$HUB_VENV" \
    && uv pip install --python "$HUB_VENV/bin/python" --no-cache \
        "jupyterhub==${JUPYTERHUB_VERSION}" \
        "oauthenticator==${OAUTHENTICATOR_VERSION}" \
        "python-cas==${PYTHON_CAS_VERSION}" \
        "jupyterlab==${JUPYTERLAB_VERSION}" \
        "jupyter-server-proxy==${SERVER_PROXY_VERSION}" \
        "marimo==${MARIMO_VERSION}" \
        "marimo-jupyter-extension==${MARIMO_EXT_VERSION}" \
        "ipykernel==${IPYKERNEL_VERSION}"

# JupyterHub runs alembic by name to upgrade its database after an update
# (docs/operations.md, "Update the software"); the venv's bin is not on PATH,
# on purpose, since user servers inherit PATH.
RUN ln -s "$HUB_VENV/bin/alembic" /usr/local/bin/alembic

# qinglab-jhub's JupyterHub plugins (hub/qinglab_jhub), installed as a package,
# built with the pinned build backend.
RUN --mount=type=bind,source=hub,target=/src,rw --mount=type=tmpfs,target=/tmp \
    echo "setuptools==${SETUPTOOLS_VERSION}" > /tmp/build-constraints.txt \
    && uv pip install --python "$HUB_VENV/bin/python" --no-cache --no-deps \
        --build-constraints /tmp/build-constraints.txt /src

# New homes get the link ~/shared -> /mnt/shared (useradd copies /etc/skel).
# /mnt/shared is SHARED_DIR in hub/qinglab_jhub/__init__.py.
RUN ln -s /mnt/shared /etc/skel/shared

COPY hub/jupyterhub_config.py /opt/jupyterhub/
COPY docker/jupyter_server_config.py /etc/jupyter/jupyter_server_config.py

EXPOSE 8000
# JupyterHub answers /hub/health: HTTPS with a certificate, else HTTP.
HEALTHCHECK --interval=1m --timeout=10s --start-period=1m \
    CMD curl -fsk https://localhost:8000/hub/health || curl -fs http://localhost:8000/hub/health || exit 1
# qinglab-jhub-start prepares the container (hub/qinglab_jhub/start.py), then
# runs the command.
ENTRYPOINT ["/opt/jupyterhub/venv/bin/qinglab-jhub-start"]
CMD ["/opt/jupyterhub/venv/bin/jupyterhub", "-f", "/opt/jupyterhub/jupyterhub_config.py"]
