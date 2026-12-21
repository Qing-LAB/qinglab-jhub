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

The system Python is kept minimal on purpose. Install what you need in your
home with `uv`. That keeps your environments working after server updates.

```bash
# A Python version of your own (lives in your home, independent of the server)
uv python install 3.12

# A project environment
uv venv ~/envs/myproj --python 3.12
source ~/envs/myproj/bin/activate
uv pip install numpy torch ipykernel

# Make it a notebook kernel
python -m ipykernel install --user --name myproj --display-name "Python (myproj)"
```

Reload JupyterLab. "Python (myproj)" then appears in the launcher.

## GPU

Run `nvidia-smi` in a terminal. The GPU is shared with other users, so
check whether someone else's job is using it.

## marimo

Open marimo from the JupyterLab launcher. For notebooks that need their own
packages, marimo's sandbox mode uses `uv` to keep each notebook's packages
separate (see marimo's documentation).

## TensorBoard and other web apps

Start the app on a port from a terminal, then open it through the hub at
`/user/<you>/proxy/<port>/`, which keeps it behind your login. For example:

```bash
tensorboard --logdir runs --port 6006
# then open https://<hub address>/user/<you>/proxy/6006/
```

## Long jobs

Use `tmux` so a job survives closing the browser. Jobs still stop when the
administrator restarts the server, which they announce beforehand.
