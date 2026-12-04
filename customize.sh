#!/bin/bash
# Runs inside the remix filesystem (as root): makes the desktop look like macOS.
set -e
export DEBIAN_FRONTEND=noninteractive

# --- Rebrand ---
sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="MyRemix 1.0 (based on Ubuntu)"/' /etc/os-release

# --- Download open-source macOS-style themes (vinceliuice's WhiteSur) ---
cd /tmp
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-gtk-theme.git
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-icon-theme.git
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-cursors.git
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-wallpapers.git

# GTK + GNOME Shell theme (light and dark)
( cd WhiteSur-gtk-theme && ./install.sh -d /usr/share/themes -c Light -c Dark -i simple -P smaller ) \
  || ( cd WhiteSur-gtk-theme && ./install.sh -d /usr/share/themes -c Light -c Dark )
# Icons
( cd WhiteSur-icon-theme && ./install.sh -d /usr/share/icons )
# Cursors
( cd WhiteSur-cursors && ./install.sh || true )
[ -d /usr/share/icons/WhiteSur-cursors ] || cp -r WhiteSur-cursors/dist /usr/share/icons/WhiteSur-cursors || true

# Menu bar: Unite puts the app name/menu in the top bar like macOS (best effort)
git clone --depth=1 https://github.com/hardpixel/unite-shell.git /usr/share/gnome-shell/extensions/unite@hardpixel.eu || true

# Wallpaper: prefer one named Monterey/Big Sur, else first image found
mkdir -p /usr/share/backgrounds/whitesur
WALL=$(find WhiteSur-wallpapers -type f \( -iname '*monterey*' -o -iname '*big-sur*' -o -iname '*bigsur*' \) \( -iname '*.jpg' -o -iname '*.png' \) | sort | head -1)
[ -n "$WALL" ] || WALL=$(find WhiteSur-wallpapers -type f \( -iname '*.jpg' -o -iname '*.png' \) | sort | head -1)
cp "$WALL" /usr/share/backgrounds/whitesur/wallpaper.${WALL##*.}
WALLFILE=/usr/share/backgrounds/whitesur/wallpaper.${WALL##*.}

# Login screen: apply WhiteSur to GDM with the same wallpaper (best effort)
( cd WhiteSur-gtk-theme && ./tweaks.sh -g -b "$WALLFILE" ) || echo "GDM theme step failed, skipping"

# --- Default desktop settings for every user (dconf system database) ---
mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user

cat > /etc/dconf/db/local.d/00-macos <<DCONF
[org/gnome/desktop/interface]
gtk-theme='WhiteSur-Dark'
icon-theme='WhiteSur-dark'
cursor-theme='WhiteSur-cursors'
font-name='Inter 10'
color-scheme='prefer-dark'
enable-hot-corners=true
clock-show-date=true
clock-show-weekday=true
show-battery-percentage=true

[org/gnome/desktop/wm/preferences]
button-layout='close,minimize,maximize:'
titlebar-font='Inter Bold 10'

[org/gnome/desktop/background]
picture-uri='file://$WALLFILE'
picture-uri-dark='file://$WALLFILE'
picture-options='zoom'

[org/gnome/shell]
enabled-extensions=['ubuntu-dock@ubuntu.com','ubuntu-appindicators@ubuntu.com','user-theme@gnome-shell-extensions.gcampax.github.com','unite@hardpixel.eu']
disable-extension-version-validation=true
favorite-apps=['org.gnome.Nautilus.desktop','firefox_firefox.desktop','org.gnome.Terminal.desktop','org.gnome.Settings.desktop','vlc.desktop','gimp.desktop']

[org/gnome/shell/extensions/user-theme]
name='WhiteSur-Dark'

[org/gnome/shell/extensions/dash-to-dock]
dock-position='BOTTOM'
extend-height=false
dock-fixed=false
dash-max-icon-size=56
transparency-mode='FIXED'
background-opacity=0.45
show-trash=false
DCONF
dconf update

# --- Cleanup ---
rm -rf /tmp/WhiteSur-*
