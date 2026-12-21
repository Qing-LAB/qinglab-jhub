# System-wide Jupyter server settings for every user.
c = get_config()  # noqa: F821

# Terminals start a login shell, so ~/.profile and ~/.bashrc are read.
c.ServerApp.terminado_settings = {"shell_command": ["/bin/bash", "-l"]}
