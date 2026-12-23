# Using the research server

Open the hub's address and log in on the usual university login page, with
your usual university account. You get JupyterLab, starting in your home
folder (see "Your JupyterLab environments" below for choosing what it runs).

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
    only you, or the shared folder's owner (one of the hub's admins), can
    rename or delete a top-level folder you created. A file placed directly
    at the top can be edited only by you; the shared folder's owner's own
    files there can be edited by everyone.
  - Inside a shared folder, everyone can edit and delete files.
  - To let others read a folder but not change it:
    `chmod -R g+rX,g-w <folder>` (repeat after you add files).

## Your JupyterLab environments

You choose which environment your JupyterLab runs from, in the Hub Control
Panel (in JupyterLab: File → Hub Control Panel).

- **Default server ("Start My Server"): the basic environment.** The
  server's standard JupyterLab, with marimo and its launcher,
  jupyter-server-proxy and ipykernel. Nobody can change it, so it always
  works, and it is updated with the server. Logging in starts this one.
- **Named servers: your own environments.** Under "Named Servers", type a
  name, for example `mylab`, and click "Add New Server". JupyterHub makes the
  server's name from what you type (lowercase letters, digits and `-`); the
  server's address `/user/<you>/mylab/` and its folder use that name. Its
  first start copies the basic environment to `~/.jupyter-envs/mylab`, and
  from then on it is yours to change. You can have several, and run them
  next to the default server.

### Add packages to your own environment

In a terminal, in any of your servers (File → New → Terminal):

```bash
uv pip install --python ~/.jupyter-envs/mylab/bin/python <package>
```

Then restart that server so JupyterLab loads it: in the Hub Control Panel,
"Stop" it, then "Start" it. JupyterLab extensions, other tools and newer
JupyterLab versions are all added this way.

Each server's built-in "Python 3" kernel runs from that server's
environment, so what you add to `mylab` is also available in its "Python 3"
kernel. Keep packages for your projects in project environments (next
section), so a project can't break your JupyterLab.

### Build an environment yourself (optional)

Instead of starting from a copy, you can build one before its first start,
for example with another Python version. It needs `jupyterhub` at the
server's version, and `jupyterlab`:

```bash
uv venv ~/.jupyter-envs/fresh --python 3.13 --managed-python
uv pip install --python ~/.jupyter-envs/fresh/bin/python \
    "jupyterhub==$(/opt/jupyterhub/venv/bin/jupyterhub --version)" jupyterlab ipykernel
```

Then add a named server called `fresh`.

### If one breaks

Start your default server, open a terminal, and repair the environment with
`uv pip`. Or put it aside and start over:

```bash
mv ~/.jupyter-envs/mylab ~/.jupyter-envs/mylab-old
```

The next start of `mylab` makes a fresh copy of the basic environment.
While the first start of `mylab` copies the basic environment, the copy is
`~/.jupyter-envs/mylab.partial`, and `mylab` refuses to start again until
the copy is done. If the copy was interrupted or failed (the hub restarted
during it, or your home ran out of space), the message stays: free space if
needed, delete `~/.jupyter-envs/mylab.partial`, then start `mylab` again.

### Remove one

"Delete" in the Hub Control Panel removes the server, not its folder. Delete
the folder when you no longer need it: `rm -r ~/.jupyter-envs/mylab`.

### After a server update

The default server has the new versions right away. Your own environments
keep theirs. To move one to the new basic environment, put it aside as above,
start it again, and re-add your packages. When the administrator announces
a new Python version in the image, do this for each of them: copies of the
old basic environment no longer start.

## Your own Python environments

Install what you need for your projects in environments in your home, with
`uv` or `conda`; both are on the server. They keep working after server
updates, and nobody else's installs affect them. uv installs packages from
PyPI, the Python Package Index, into Python virtual environments (venvs).
conda installs packages from conda-forge, which also has software that
isn't Python, such as C libraries, compilers and R. Notebooks and marimo use
both kinds the same way.

Run the commands below in a JupyterLab terminal.

### How notebooks and marimo find an environment

JupyterLab doesn't search for environments. It lists *kernels*: small files
in `~/.local/share/jupyter/kernels/`, each naming the Python program to
start. Making an environment usable in notebooks means registering it once,
which writes that file. marimo offers the same list (see "marimo" below).

### Create an environment with uv and use it in notebooks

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

### Create an environment with conda and use it in notebooks

```bash
# 1. Create it, with ipykernel (needed for notebooks). It goes to
#    ~/.conda/envs/mycondaproj, with its own Python.
conda create -y -n mycondaproj python=3.12 ipykernel numpy pandas matplotlib

# 2. Register it as a kernel, once.
~/.conda/envs/mycondaproj/bin/python -m ipykernel install --user --name mycondaproj --display-name "Python (mycondaproj)"
```

Reload the JupyterLab page: "Python (mycondaproj)" appears, as above. In a
terminal, `conda activate mycondaproj` makes it the environment that
`python` runs, until `conda deactivate`. Users can't change the server's
own conda (Miniforge), so environments and downloads go to `~/.conda`.
`mamba`, a faster tool, creates environments and installs packages the
same way (`mamba create`, `mamba install`) and puts them there too;
activate them with `conda activate`. conda gets packages from conda-forge. A command or environment file that names the channel
`defaults` gets them from Anaconda's repository instead, which has its own
licence terms: in an environment file from elsewhere, replace `defaults`
with `conda-forge` before you use it.

Notebooks don't run conda's activation scripts. If a package's
documentation says to activate its environment before use, give the kernel
the variables that activation sets: register it again with
`--env <NAME> <value>` added, once per variable.

### Install more packages later

With uv, in a terminal, either name the environment:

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

With conda, in a terminal: `conda install -n mycondaproj scipy`. From a
notebook running on that environment: `%conda install scipy`, if
`conda create` made it (for one `mamba create` made, install from a
terminal).

Restart the kernel (Kernel → Restart) if you upgraded a package the notebook
had already imported.

Two things that don't work the way you might expect in notebooks:

- `%pip install` fails with "No module named pip", because uv environments
  have no pip. Use the `uv pip` line above. (If you prefer `%pip`, create the
  environment with `uv venv --seed ...`, which adds pip.)
- `!python` in a notebook cell runs the server's system Python
  (`/usr/bin/python`), not your environment's, and there is no `pip`
  command. Use `{sys.executable}` as above.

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
conda env export -n mycondaproj > ~/mycondaproj.yml
conda env create -n new -f ~/mycondaproj.yml

jupyter kernelspec list              # the kernels you can choose
jupyter kernelspec remove myproj     # remove a kernel entry
rm -r ~/envs/myproj                  # remove a uv environment itself
conda env remove -n mycondaproj      # remove a conda environment itself
conda clean --all                    # free conda's download cache, ~/.conda/pkgs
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

A conda environment carries its own Python:

```bash
conda create -y -p /mnt/shared/envs/lab-conda python=3.12 ipykernel numpy
```

Then each person registers it for themselves, once (the second line for the
conda one):

```bash
/mnt/shared/envs/lab/bin/python -m ipykernel install --user --name lab --display-name "Python (lab)"
/mnt/shared/envs/lab-conda/bin/python -m ipykernel install --user --name lab-conda --display-name "Python (lab-conda)"
```

Like everything in the shared folder, anyone in the group can change its
packages. Agree on who maintains it.

## GPU

Run `nvidia-smi` in a terminal. The GPU is shared with other users, so
check whether someone else's job is using it.

## marimo

In the JupyterLab launcher, "New marimo Notebook" asks which Python
environment the new notebook runs in, from the kernels JupyterLab lists, so
an environment registered as above appears. Choose one of your own: in this
list, "Python 3 (ipykernel)" means the system's Python, where marimo can't
install packages. To change it later, right-click the notebook's `.py` file
and choose "Change Python Environment". The choice is saved in the notebook
file's header. A notebook created inside the marimo editor ("Open marimo
Editor") runs in marimo's sandbox instead (below).

Install marimo into each environment you choose there, at the server's
version, and again after each server update. In a terminal where no
environment is active (so that `marimo` is the server's), for a uv or a
conda environment alike:

```bash
uv pip install --python ~/envs/myproj/bin/python "marimo==$(marimo --version)"
```

Without it, marimo refuses an environment whose Python version differs from
the server's, and runs the others with the server's packages ahead of the
environment's own.

For notebooks that need their own packages, marimo's sandbox mode uses `uv`
to keep each notebook's packages separate (see marimo's documentation).

## TensorBoard and other web apps

Start the app on a port from a terminal, from the environment it is
installed in, then open it through the hub at `/user/<you>/proxy/<port>/`.
For example, with TensorBoard installed in `~/envs/myproj`:

```bash
~/envs/myproj/bin/tensorboard --logdir runs --port 6006
# then open https://<hub address>/user/<you>/proxy/6006/
```

From outside the server, only you and the hub's admins can open that
address. Other accounts on the server can still reach the port directly, so
don't serve private data from an app that has no password of its own.

## Privacy on a shared server

- Your home is private: other users can't read it. The hub's admins can
  open your servers, and so your files, from the hub's admin page, as an
  administrator can on any shared machine.
- Other users can see the commands you run (for example with `ps`),
  including everything typed after the command name. Never put a password
  or token on a command line; keep it in a file in your home instead.
- Ports you open can be reached by other accounts on the server (see above).

## Files from the older hub

If this hub replaced an older one, your files from it are in
`/mnt/old/home/<you>`, and the old shared folder is in `/mnt/old/shared`.
Both are read-only: nothing there can be changed or lost. Copy what you
still need, in a terminal. Copy a folder into `~/shared` only if it isn't
there yet: if someone already copied it, work in their copy (copying again
would replace their newer files with the old ones).

- **Your own work**: into your home, as it was.
  `cp -a /mnt/old/home/$USER/<folder> ~/`
- **Work for the group**: into the shared folder, where others can edit it.
  Use `cp -r`, not `cp -a`, so the copy joins the shared group, then make it
  group-writable:
  `cp -r /mnt/old/shared/<folder> ~/shared/ && chmod -R g+rwX ~/shared/<folder>`
  (or copy from your old home).
- **Data everyone should read but only you change**: the same copy, then
  read-only for the group:
  `cp -r <old folder> ~/shared/ && chmod -R g+rX,g-w ~/shared/<folder>`
- **Environments, caches and settings** (`.local`, `.cache`, `.conda`,
  `.jupyter`, old venvs): don't copy them. They were built for the old
  server; build new environments instead (above).

If `cp` says it can't open some files, only the old group, or only their
owner, could read them: run the `chmod` part on its own, and ask the
administrator about those files (docs/migration.md, step 6).

What you copy belongs to you. For data too large to copy, ask the
administrator, who can move it on the server instead. The old files stay
available until the administrator announces that `/mnt/old` goes away.

## Long jobs

Use `tmux` so a job survives closing the browser. Jobs still stop when the
administrator restarts the server, which they announce beforehand.
