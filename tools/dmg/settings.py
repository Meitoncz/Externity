# dmgbuild settings for the disk image (tools/release.sh, run from the repository root).
import os

app = defines["app"]  # noqa: F821 (dmgbuild passes -D app=...)
files = [app]
symlinks = {"Applications": "/Applications"}
background = "tools/dmg/background.tiff"
format = "UDZO"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
window_rect = ((200, 200), (660, 428))
default_view = "icon-view"
icon_size = 128
text_size = 13
icon_locations = {os.path.basename(app): (174, 200), "Applications": (486, 200)}
