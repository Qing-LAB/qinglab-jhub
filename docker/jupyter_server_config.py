# System-wide Jupyter server settings for every user.
c = get_config()  # noqa: F821

# Kernels talk to the user's server over Unix sockets in the user's private
# runtime folder. The default, local TCP ports, can be reached by every
# account in this shared container, and a kernel's output could be read there.
c.KernelManager.transport = "ipc"
