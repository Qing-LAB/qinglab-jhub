"""UserEnvSpawner: each user server runs from the environment its name chooses.

- The default server runs the basic environment, the one JupyterHub itself
  runs from. Users can't change it, so it always works.
- A named server <name> (JupyterHub's named servers) runs from
  ~/.jupyter-envs/<name>, the user's own environment. Its first start copies
  the basic environment there, working as the user. One process copies it to
  <name>.partial and renames that when complete, so an interrupted copy is
  never used, and a slow copy still completes if JupyterHub stops waiting.
  While <name>.partial exists, the server refuses to start and says why.
  (JupyterHub only accepts server names of lowercase letters, digits and
  hyphens, so <name> is always a plain folder name.)

Why code: JupyterHub's LocalProcessSpawner runs every server with one
command, and no maintained spawner gives each named server its own
environment made at first use (ProfilesSpawner offers a fixed list chosen by
the admin). This subclass only overrides LocalProcessSpawner's public
methods start and get_env, and calls the originals. Refusals are
JupyterHub's SpawnException, whose message reaches the person.
"""

import asyncio
import os
import pwd
import sys

from jupyterhub.spawner import LocalProcessSpawner, SpawnException


class UserEnvSpawner(LocalProcessSpawner):
    # The default server's environment: the one JupyterHub runs from.
    basic_env = sys.prefix
    # The folder, in each home, of the named servers' environments.
    envs_dir = ".jupyter-envs"

    def server_env_dir(self):
        """The environment this server runs from."""
        if not self.name:
            return self.basic_env
        home = pwd.getpwnam(self.user.name).pw_dir
        return os.path.join(home, self.envs_dir, self.name)

    async def copy_basic_env(self, env_dir):
        """Copy the basic environment to env_dir, as the user."""
        partial = f"{env_dir}.partial"
        if os.path.lexists(partial):
            raise SpawnException(
                f"{partial} exists: the environment is being copied, or an earlier copy stopped. If you "
                "started this server in the last few minutes, wait and start again. Otherwise delete "
                f"{partial}, then start again (user guide, \"If one breaks\").",
                reason="env-copy",
            )
        process = await asyncio.create_subprocess_exec(
            # mkdir, not mkdir -p, for the partial folder: two copies never share one.
            "sh", "-c", 'mkdir -p "${3%/*}" && mkdir "$2" && cp -R "$1/." "$2" && mv -T "$2" "$3"',
            "sh", self.basic_env, partial, env_dir,
            preexec_fn=self.make_preexec_fn(self.user.name),
            # Not the hub's environment, which holds the login secrets.
            env={"PATH": os.defpath, "HOME": pwd.getpwnam(self.user.name).pw_dir},
        )
        if await process.wait() != 0:
            raise SpawnException(
                f"Could not copy the basic environment to {env_dir}, for example because your home is "
                f"full. Free space in your home, delete {partial} if it exists, then start again (user "
                "guide, \"If one breaks\"). The hub's log has the details for the administrator.",
                reason="env-copy",
            )
        self.log.info("Created %s from the basic environment", env_dir)

    async def start(self):
        env_dir = self.server_env_dir()
        if not os.path.lexists(env_dir):
            await self.copy_basic_env(env_dir)
        self.cmd = [os.path.join(env_dir, "bin", "jupyterhub-singleuser")]
        return await super().start()

    def get_env(self):
        env = super().get_env()
        # The environment's tools (jupyter, marimo) come last on PATH, so a
        # venv the user activates comes first.
        env["PATH"] = f"{env['PATH']}:{os.path.join(self.server_env_dir(), 'bin')}"
        return env
