# The installer window, read by dmgbuild from scripts/mac-dmg.sh. The icon positions have
# to match the glows and the wake drawn in background.swift.
app = defines["app"]  # noqa: F821 - dmgbuild provides `defines`
name = defines["name"]  # noqa: F821
icon = defines["volicon"]  # noqa: F821
background = defines["background"]  # noqa: F821 - the @2x file beside it is picked up too

format = "ULFO"
filesystem = "APFS"
files = [(app, name)]
symlinks = {"Applications": "/Applications"}

# 400 pt of picture under macOS's 32 pt title bar. The tab, path and status bars follow the
# viewer's own Finder settings whatever is set here.
window_rect = ((200, 160), (660, 432))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 128
text_size = 13
icon_locations = {name: (165, 185), "Applications": (495, 185)}
