"""UserEnvSpawner: each user server runs from the environment its name chooses.

- The default server runs the basic environment, the one JupyterHub itself
  runs from. Users can't change it, so it always works.
- A named server <name> (JupyterHub's named servers) runs from
  ~/.jupyter-envs/<name>, the user's own environment. Its first start copies
  the basic environment there, working as the user. One process copies it to
  <name>.partial and renames that when complete, so an interrupted copy is
  never used, and a slow copy still completes if JupyterHub stops waiting.
  While <name>.partial exists, the server refuses to start. (JupyterHub only
  accepts server names of lowercase letters, digits and hyphens, so <name>
  is always a plain folder name.)

User servers run with umask 002: new files are group-writable, so members of
the shared group can edit each other's work in shared folders.

Why code: JupyterHub's LocalProcessSpawner runs every server with one
command, and no maintained spawner gives each named server its own
environment made at first use (ProfilesSpawner offers a fixed list chosen by
the admin). This subclass only overrides LocalProcessSpawner's public
methods (start, get_env, make_preexec_fn) and calls the originals.
"""

import asyncio
import os
import pwd
import sys

from jupyterhub.spawner import LocalProcessSpawner
from traitlets import Integer, Unicode


class UserEnvSpawner(LocalProcessSpawner):
    basic_env = Unicode(
        sys.prefix,
        config=True,
        help="Environment of the default server. Default: the one JupyterHub runs from.",
    )
    envs_dir = Unicode(
        ".jupyter-envs",
        config=True,
        help="Folder, in each user's home, that holds the environments of named servers.",
    )
    umask = Integer(0o002, config=True, help="umask of user servers.")

    def env_dir(self):
        """The environment this server runs from."""
        if not self.name:
            return self.basic_env
        home = pwd.getpwnam(self.user.name).pw_dir
        return os.path.join(home, self.envs_dir, self.name)

    def make_preexec_fn(self, name):
        become_user = super().make_preexec_fn(name)
        umask = self.umask

        def preexec():
            become_user()
            os.umask(umask)

        return preexec

    async def copy_basic_env(self, env_dir):
        """Copy the basic environment to env_dir, as the user."""
        partial = f"{env_dir}.partial"
        if os.path.lexists(partial):
            raise RuntimeError(
                f"{partial} exists: the environment is still being copied, or a copy was interrupted. "
                f"Wait a minute and start again. If this stays, no copy is running: delete {partial}."
            )
        process = await asyncio.create_subprocess_exec(
            # mkdir of the partial folder fails if another start got there first.
            "sh", "-c", 'mkdir -p "${3%/*}" && mkdir "$2" && cp -R "$1/." "$2" && mv -T "$2" "$3"',
            "sh", self.basic_env, partial, env_dir,
            preexec_fn=self.make_preexec_fn(self.user.name),
            # Not the hub's environment, which holds the login secrets.
            env={"PATH": os.defpath, "HOME": pwd.getpwnam(self.user.name).pw_dir},
        )
        if await process.wait() != 0:
            raise RuntimeError(f"Could not copy the basic environment to {env_dir} (see the hub's log).")
        self.log.info("Created %s from the basic environment", env_dir)

    async def start(self):
        env_dir = self.env_dir()
        if not os.path.lexists(env_dir):
            await self.copy_basic_env(env_dir)
        self.cmd = [os.path.join(env_dir, "bin", "jupyterhub-singleuser")]
        return await super().start()

    def get_env(self):
        env = super().get_env()
        # The environment's tools (jupyter, marimo) come last on PATH, so a
        # venv the user activates comes first.
        env["PATH"] = f"{env.get('PATH') or os.defpath}:{os.path.join(self.env_dir(), 'bin')}"
        return env
