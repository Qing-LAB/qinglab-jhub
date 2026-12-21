# Using the research server

Open the hub's address and log in on the usual university login page, with
your usual university account. You get JupyterLab,
starting in your home folder.

## Your files

JupyterLab, marimo and terminals open in your home folder, and JupyterLab's
file browser stays inside it. What you can read or change anywhere is decided
by file permissions: other people's homes are private, the shared folder is
shared.

- `~` (`/home/<you>`): your home. It survives every server update.
- `~/shared`: a link to the shared folder `/mnt/shared`, shared with your
  collaborators. Files and folders you create there are writable by the
  group, so others can edit them. If your home has no such link, create it
  once in a terminal: `ln -s /mnt/shared ~/shared`.
  - Work in folders. Anyone can create a folder at the top of `/mnt/shared`;
    only you, or the admin, can rename or delete a top-level folder you
    created. A file placed directly at the top can be edited only by you.
  - Inside a shared folder, everyone can edit and delete files.
  - To let others read a folder but not change it: `chmod -R g-w <folder>`
    (repeat after you add files).

## Your own Python environments

Install what you need in environments in your home, with `uv` (already on
the server). They keep working after server updates, and nobody else's
installs affect them. The built-in "Python 3" kernel belongs to the server:
use it for quick work, but you can't install packages into it.

Run the commands below in a JupyterLab terminal (File → New → Terminal).

### How notebooks find an environment

JupyterLab doesn't search for environments. It lists *kernels*: small files
in `~/.local/share/jupyter/kernels/`, each naming the Python program to
start. Making an environment usable in notebooks means registering it once,
which writes that file.

### Create an environment and use it in notebooks

```bash
# 1. Create it. --managed-python uses a Python that uv keeps in your home
#    (downloaded the first time), so server updates can't change it.
uv venv ~/envs/myproj --python 3.12 --managed-python

# 2. Install packages, including ipykernel (needed for notebooks).
uv pip install --python ~/envs/myproj/bin/python ipykernel numpy pandas matplotlib

# 3. Register it as a kernel, once.
~/envs/myproj/bin/python -m ipykernel install --user --name myproj --display-name "Python (myproj)"
```

Reload the JupyterLab page. "Python (myproj)" appears in the launcher, and
in an open notebook under Kernel → Change Kernel. A notebook remembers its
kernel, so it reopens with the same environment.

### Install more packages later

In a terminal, either name the environment:

```bash
uv pip install --python ~/envs/myproj/bin/python scipy
```

or activate it first (it stays active in that terminal until `deactivate`):

```bash
source ~/envs/myproj/bin/activate
uv pip install scipy
python my_script.py        # runs with this environment
```

From a notebook running on that environment:

```python
import sys
!uv pip install --python {sys.executable} scipy
```

Restart the kernel (Kernel → Restart) if you upgraded a package the notebook
had already imported.

Two things that don't work the way you might expect in notebooks:

- `%pip install` fails with "No module named pip", because uv environments
  have no pip. Use the `uv pip` line above. (If you prefer `%pip`, create the
  environment with `uv venv --seed ...`, which adds pip.)
- `!python` and `!pip` in a notebook cell run the server's programs, not your
  environment's. Use `{sys.executable}` as above.

### GPU packages

The PyTorch packages from the default index include the CUDA libraries they
need:

```bash
uv pip install --python ~/envs/myproj/bin/python torch
~/envs/myproj/bin/python -c "import torch; print(torch.cuda.is_available())"   # True
```

### Keep a record, list, remove

```bash
# Record exact versions, to rebuild the environment later or elsewhere
uv pip freeze --python ~/envs/myproj/bin/python > ~/envs/myproj-requirements.txt
uv pip install --python ~/envs/new/bin/python -r ~/envs/myproj-requirements.txt

jupyter kernelspec list              # the kernels you can choose
jupyter kernelspec remove myproj     # remove a kernel entry
rm -r ~/envs/myproj                  # remove the environment itself
```

Remove both the kernel entry and the environment. An entry whose
environment is gone stays in the launcher and fails to start.

### One environment for the whole group

To have everyone use the same packages, put the environment, and the Python
it runs on, in the shared folder. A Python kept in your home would not work
for others, because they can't read your home.

```bash
export UV_PYTHON_INSTALL_DIR=/mnt/shared/envs/python UV_LINK_MODE=copy
uv venv /mnt/shared/envs/lab --python 3.12 --managed-python
uv pip install --python /mnt/shared/envs/lab/bin/python ipykernel numpy
```

Then each person registers it for themselves, once:

```bash
/mnt/shared/envs/lab/bin/python -m ipykernel install --user --name lab --display-name "Python (lab)"
```

Like everything in the shared folder, anyone in the group can change its
packages. Agree on who maintains it.

## GPU

Run `nvidia-smi` in a terminal. The GPU is shared with other users, so
check whether someone else's job is using it.

## marimo

Open marimo from the JupyterLab launcher. For notebooks that need their own
packages, marimo's sandbox mode uses `uv` to keep each notebook's packages
separate (see marimo's documentation).

## TensorBoard and other web apps

Start the app on a port from a terminal, then open it through the hub at
`/user/<you>/proxy/<port>/`. For example:

```bash
tensorboard --logdir runs --port 6006
# then open https://<hub address>/user/<you>/proxy/6006/
```

From outside the server, only you can open that address. Other accounts on
the server can still reach the port directly, so don't serve private data
from an app that has no password of its own.

## Privacy on a shared server

- Your home is private: other users can't read it.
- Other users can see the commands you run (for example with `ps`),
  including everything typed after the command name. Never put a password
  or token on a command line; keep it in a file in your home instead.
- Ports you open can be reached by other accounts on the server (see above).

## Long jobs

Use `tmux` so a job survives closing the browser. Jobs still stop when the
administrator restarts the server, which they announce beforehand.
