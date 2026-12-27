import os

app_path = defines["app"]
app_name = os.path.basename(app_path)
bg_path = defines.get("background", "Resources/dmg-background.tiff")
icon_path = defines.get("icon", "Resources/AppIcon.icns")

format = "UDZO"
compression_level = 9
size = None

files = [app_path]
symlinks = {"Applications": "/Applications"}

if os.path.exists(icon_path):
    icon = icon_path

if os.path.exists(bg_path):
    background = bg_path

# Window matches the 600x380 Retina background canvas.
window_rect = ((200, 200), (600, 380))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 112
text_size = 14
icon_locations = {
    app_name: (165, 185),
    "Applications": (435, 185),
}
