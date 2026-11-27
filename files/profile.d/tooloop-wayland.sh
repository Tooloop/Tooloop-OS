# Tooloop wayland session environment.
# Sourced for every login shell (SSH and local console, any user).
# Points XDG_RUNTIME_DIR at the tooloop user's runtime dir — that is where
# the wayland session (labwc) lives, so root shells can drive it, too.
# WAYLAND_DISPLAY is only set when the socket actually exists, so shells
# before the graphical session (or during install) stay unaffected.

TOOLOOP_RUNTIME_DIR="/run/user/$(id -u tooloop)"
if [ -d "$TOOLOOP_RUNTIME_DIR" ]; then
  export XDG_RUNTIME_DIR="$TOOLOOP_RUNTIME_DIR"
fi

if [ -S "$XDG_RUNTIME_DIR/wayland-0" ]; then
  export WAYLAND_DISPLAY=wayland-0
fi
